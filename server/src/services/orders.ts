// Checkout: server-side pricing, coupons, frozen order snapshots, receipts, review decisions, grants.
import type { Ctx, Deps } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { bad, conflict, forbidden, notFound } from '../lib/http.ts';
import { newId, sha256 } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { auditStmt, parse } from './audit.ts';
import { rules } from './config.ts';
import { applyActivation, subscriptionState } from './entitlement.ts';
import { notifyAdmins, notifyUser } from './notify.ts';
import { saveUpload } from './files.ts';
import { signal } from './live.ts';

interface Quote {
  courseId: string; currency: string; kind: 'purchase' | 'renewal';
  compareMinor: number | null; baseMinor: number; discountMinor: number; finalMinor: number;
  courseDiscountPct: number; coupon: { id: string; code: string } | null; days: number;
}

async function loadCoupon(c: Ctx, code: string, userId: string | null, courseId: string, currency: string) {
  const cp = await c.deps.db.get<any>('SELECT * FROM coupons WHERE code = ?', [code.trim()]);
  const now = c.deps.clock.now();
  const invalid = (msg: string) => bad('coupon_invalid', msg);
  if (!cp || !cp.active) throw invalid('الكوبون غير صالح');
  if (cp.starts_at && now < cp.starts_at) throw invalid('الكوبون لم يبدأ بعد');
  if (cp.ends_at && now > cp.ends_at) throw invalid('انتهت صلاحية الكوبون');
  if (cp.course_id && cp.course_id !== courseId) throw invalid('الكوبون غير مخصص لهذه الدورة');
  if (cp.user_id && cp.user_id !== userId) throw invalid('الكوبون غير مخصص لحسابك');
  if (cp.kind === 'fixed' && cp.currency !== currency) throw invalid(`الكوبون صالح بعملة ${cp.currency} فقط`);
  if (cp.max_uses) {
    const used = await c.deps.db.get<{ n: number }>("SELECT COUNT(*) n FROM coupon_redemptions WHERE coupon_id = ? AND status != 'released'", [cp.id]);
    if ((used?.n ?? 0) >= cp.max_uses) throw invalid('تم استنفاد هذا الكوبون');
  }
  if (userId && cp.max_per_user) {
    const mine = await c.deps.db.get<{ n: number }>("SELECT COUNT(*) n FROM coupon_redemptions WHERE coupon_id = ? AND user_id = ? AND status != 'released'", [cp.id, userId]);
    if ((mine?.n ?? 0) >= cp.max_per_user) throw invalid('استخدمت هذا الكوبون من قبل');
  }
  return cp;
}

function couponDiscount(cp: any, amount: number) {
  if (cp.kind === 'percent') return Math.floor((amount * Math.min(100, Math.max(0, cp.value))) / 100);
  return Math.min(amount, Math.max(0, cp.value));
}

export async function quote(c: Ctx, body: any, userId: string | null): Promise<Quote> {
  const courseId = v.str(body.courseId, 'courseId', { max: 40 });
  const currency = v.oneOf(body.currency, 'currency', v.CURRENCIES);
  const course = await c.deps.db.get<any>("SELECT id, duration_days FROM courses WHERE id = ? AND deleted_at IS NULL AND status = 'published'", [courseId]);
  if (!course) throw notFound('course_not_found', 'الدورة غير متاحة');
  const price = await c.deps.db.get<any>('SELECT * FROM course_prices WHERE course_id = ? AND currency = ?', [courseId, currency]);
  if (!price) throw bad('currency_unavailable', 'السعر غير متاح بهذه العملة');
  let kind: Quote['kind'] = 'purchase';
  if (userId) {
    const st = await subscriptionState(c.deps, userId, courseId);
    if (st.state === 'pending') throw conflict('order_pending', 'لديك طلب قيد المراجعة لهذه الدورة');
    if (st.sub) kind = 'renewal';
  }
  const base = kind === 'renewal' ? price.renew_minor : price.price_minor;
  const compare = kind === 'purchase' && price.compare_minor && price.compare_minor > base ? price.compare_minor : null;
  let discount = 0;
  let coupon: any = null;
  const code = typeof body.coupon === 'string' ? body.coupon.trim() : '';
  if (code) {
    coupon = await loadCoupon(c, code, userId, courseId, currency);
    if (compare && !coupon.stackable) {
      // Not stackable: the student gets the better of the course discount or the coupon on the original price.
      const viaCoupon = compare - couponDiscount(coupon, compare);
      discount = viaCoupon < base ? base - viaCoupon : 0;
      if (!discount) coupon = null;
    } else {
      discount = couponDiscount(coupon, base);
    }
  }
  const final = Math.max(0, base - discount); // never negative
  const r = await rules(c.deps);
  return {
    courseId, currency, kind, compareMinor: compare, baseMinor: base, discountMinor: base - final, finalMinor: final,
    courseDiscountPct: compare ? Math.round(((compare - base) / compare) * 100) : 0,
    coupon: coupon ? { id: coupon.id, code: coupon.code } : null,
    days: course.duration_days ?? r['subscription.defaultDays'],
  };
}

async function nextOrderNumber(c: Ctx) {
  const row = await c.deps.db.get<{ value: number }>(
    "INSERT INTO counters(name,value) VALUES ('order', 1001) ON CONFLICT(name) DO UPDATE SET value = value + 1 RETURNING value");
  return row!.value;
}

export async function createOrder(c: Ctx, body: any) {
  const u = await c.deps.db.get<any>('SELECT id, full_name, whatsapp, country_code, email FROM users WHERE id = ?', [c.user!.id]);
  const q = await quote(c, body, u.id);
  const methodId = q.finalMinor > 0 ? v.str(body.methodId, 'methodId', { max: 40 }) : null;
  let method: any = null;
  if (methodId) {
    method = await c.deps.db.get<any>('SELECT * FROM payment_methods WHERE id = ? AND active = 1 AND deleted_at IS NULL', [methodId]);
    // The same accounts serve every currency; the currency only changes the price.
    if (!method || !method.account) throw bad('method_unavailable', 'طريقة الدفع غير متاحة الآن');
  }
  const course = await c.deps.db.get<any>('SELECT title_ar, title_en FROM courses WHERE id = ?', [q.courseId]);
  const now = c.deps.clock.now();
  const r = await rules(c.deps);
  const policy = { days: q.days, rulesAt: now, examAttempts: r['exam.attempts'] };
  // Unpaid orders for the same course are superseded (price may have changed since).
  await c.deps.db.run("UPDATE orders SET status = 'cancelled', updated_at = ? WHERE user_id = ? AND course_id = ? AND status = 'awaiting_receipt'", [now, u.id, q.courseId]);
  await c.deps.db.run("UPDATE coupon_redemptions SET status = 'released' WHERE user_id = ? AND status = 'reserved' AND order_id IN (SELECT id FROM orders WHERE status = 'cancelled' AND user_id = ?)", [u.id, u.id]);
  const id = newId();
  const number = await nextOrderNumber(c);
  const snapshot = {
    courseTitle: { ar: course.title_ar, en: course.title_en },
    student: { name: u.full_name, whatsapp: u.whatsapp, countryCode: u.country_code, email: u.email },
    method: method ? { id: method.id, name: { ar: method.name_ar, en: method.name_en }, beneficiary: method.beneficiary, account: method.account } : null,
    pricing: q,
  };
  const free = q.finalMinor === 0;
  const stmts: Stmt[] = [
    { sql: `INSERT INTO orders(id,number,user_id,course_id,kind,currency,base_minor,discount_minor,final_minor,coupon_id,method_id,status,snapshot,policy,created_at,updated_at)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
      params: [id, number, u.id, q.courseId, q.kind, q.currency, q.baseMinor, q.discountMinor, q.finalMinor, q.coupon?.id ?? null, methodId, free ? 'approved' : 'awaiting_receipt', JSON.stringify(snapshot), JSON.stringify(policy), now, now] },
    auditStmt(c, 'order.create', 'order', id, { number, final: q.finalMinor, currency: q.currency }),
  ];
  if (q.coupon) stmts.push({ sql: 'INSERT INTO coupon_redemptions(id,coupon_id,order_id,user_id,discount_minor,currency,status,created_at) VALUES (?,?,?,?,?,?,?,?)',
    params: [newId(), q.coupon.id, id, u.id, q.discountMinor, q.currency, free ? 'used' : 'reserved', now] });
  await c.deps.db.batch(stmts);
  if (free) {
    // Full discount: eligibility already checked; activates once, no receipt, no revenue entry.
    await applyActivation(c.deps, { userId: u.id, courseId: q.courseId, days: q.days, source: 'order', sourceId: id, actor: null, policy, renewal: q.kind === 'renewal', examAttempts: policy.examAttempts });
    await notifyUser(c.deps, u.id, 'subscription', 'تم تفعيل اشتراكك', course.title_ar, `course:${q.courseId}`, `act:${id}`);
    return { order: await orderView(c.deps, id), activated: true };
  }
  return { order: await orderView(c.deps, id), activated: false };
}

export async function orderView(deps: Deps, id: string) {
  const o = await deps.db.get<any>('SELECT * FROM orders WHERE id = ?', [id]);
  if (!o) return null;
  return {
    id: o.id, number: o.number, courseId: o.course_id, kind: o.kind, currency: o.currency,
    baseMinor: o.base_minor, discountMinor: o.discount_minor, finalMinor: o.final_minor, status: o.status,
    hasReceipt: !!o.receipt_file, decisionReason: o.decision_reason, snapshot: parse(o.snapshot, {}), createdAt: o.created_at, updatedAt: o.updated_at,
  };
}

export async function uploadReceipt(c: Ctx, orderId: string) {
  const o = await c.deps.db.get<any>('SELECT * FROM orders WHERE id = ? AND user_id = ?', [orderId, c.user!.id]);
  if (!o) throw notFound('order_not_found', 'الطلب غير موجود');
  if (!['awaiting_receipt', 'reupload_requested'].includes(o.status)) throw conflict('order_not_awaiting', 'لا يمكن رفع سند لهذا الطلب');
  const f = await saveUpload(c, { kind: 'receipt', field: 'file', images: true, ownerType: 'order', ownerId: orderId, isPublic: false });
  const now = c.deps.clock.now();
  const r = await c.deps.db.run("UPDATE orders SET receipt_file = ?, receipt_sha256 = ?, status = 'pending_review', updated_at = ? WHERE id = ? AND status IN ('awaiting_receipt','reupload_requested')",
    [f.id, f.sha256, now, orderId]);
  if (!r.changes) throw conflict('order_not_awaiting', 'لا يمكن رفع سند لهذا الطلب');
  await c.deps.db.run(auditStmt(c, 'order.receipt', 'order', orderId).sql, auditStmt(c, 'order.receipt', 'order', orderId).params);
  const snap = parse<any>(o.snapshot, {});
  await notifyAdmins(c.deps, 'order', `سند دفع جديد #${o.number}`, `${snap.student?.name ?? ''} — ${snap.courseTitle?.ar ?? ''} — ${(o.final_minor / 100).toFixed(2)} ${o.currency}`, `orders/${orderId}`);
  return { order: await orderView(c.deps, orderId) };
}

// ── Admin decisions ──

export async function approveOrder(c: Ctx, id: string) {
  const now = c.deps.clock.now();
  // The one atomic conditional change that can succeed only once, whoever clicks first.
  const claim = await c.deps.db.run("UPDATE orders SET status = 'approved', decided_by = ?, decided_at = ?, updated_at = ? WHERE id = ? AND status = 'pending_review'",
    [c.admin!.id, now, now, id]);
  if (!claim.changes) {
    const o = await c.deps.db.get<any>('SELECT status, decided_by FROM orders WHERE id = ?', [id]);
    if (!o) throw notFound('order_not_found', 'الطلب غير موجود');
    throw conflict('already_decided', o.status === 'approved' ? 'تم اعتماد هذا الطلب مسبقًا' : 'لا يمكن اعتماد الطلب في حالته الحالية', { status: o.status });
  }
  await applyApprovedOrder(c.deps, id, c.admin!.id);
  await c.deps.db.run(auditStmt(c, 'order.approve', 'order', id).sql, auditStmt(c, 'order.approve', 'order', id).params);
  return { order: await orderView(c.deps, id) };
}

/** Idempotent follow-up of an approval: entitlement + ledger + coupon + notification. Safe to re-run (reconciler). */
export async function applyApprovedOrder(deps: Deps, id: string, actor: string | null) {
  const o = await deps.db.get<any>('SELECT * FROM orders WHERE id = ?', [id]);
  if (!o || o.status !== 'approved') return;
  const policy = parse<any>(o.policy, {});
  const ledger: Stmt[] = o.final_minor > 0 ? [{
    sql: 'INSERT INTO ledger(id,kind,source,source_id,user_id,course_id,currency,amount_minor,method_id,occurred_at,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(source,source_id) DO NOTHING',
    params: [newId(), 'payment', 'order', id, o.user_id, o.course_id, o.currency, o.final_minor, o.method_id, o.decided_at ?? deps.clock.now(), actor, deps.clock.now()],
  }] : [];
  ledger.push({ sql: "UPDATE coupon_redemptions SET status = 'used' WHERE order_id = ?", params: [id] });
  const res = await applyActivation(deps, {
    userId: o.user_id, courseId: o.course_id, days: policy.days ?? 30, source: 'order', sourceId: id, actor,
    policy, renewal: o.kind === 'renewal', examAttempts: policy.examAttempts ?? 2,
  }, ledger);
  if (res === 'applied') {
    const snap = parse<any>(o.snapshot, {});
    await notifyUser(deps, o.user_id, 'subscription', 'تم تفعيل اشتراكك 🎉', `أصبحت دورة «${snap.courseTitle?.ar ?? ''}» متاحة لك الآن`, `course:${o.course_id}`, `act:${id}`);
  }
}

export async function rejectOrder(c: Ctx, id: string, body: any) {
  const reason = v.optStr(body.reason, 'reason', 500) ?? 'لم نتمكن من تأكيد عملية الدفع';
  const now = c.deps.clock.now();
  const r = await c.deps.db.run("UPDATE orders SET status = 'rejected', decided_by = ?, decided_at = ?, decision_reason = ?, updated_at = ? WHERE id = ? AND status IN ('pending_review','reupload_requested')",
    [c.admin!.id, now, reason, now, id]);
  if (!r.changes) throw conflict('already_decided', 'تم حسم هذا الطلب مسبقًا');
  const o = await c.deps.db.get<any>('SELECT * FROM orders WHERE id = ?', [id]);
  await c.deps.db.batch([
    { sql: "UPDATE coupon_redemptions SET status = 'released' WHERE order_id = ?", params: [id] },
    auditStmt(c, 'order.reject', 'order', id, { reason }),
  ]);
  await notifyUser(c.deps, o.user_id, 'order', 'تم رفض عملية الدفع', `«${parse<any>(o.snapshot, {}).courseTitle?.ar ?? ''}»: ${reason}. يمكنك الاشتراك من جديد`, `course_details:${o.course_id}`, `rej:${id}`);
  return { order: await orderView(c.deps, id) };
}

export async function requestReupload(c: Ctx, id: string, body: any) {
  const note = v.optStr(body.note, 'note', 500) ?? 'صورة السند غير واضحة';
  const now = c.deps.clock.now();
  const r = await c.deps.db.run("UPDATE orders SET status = 'reupload_requested', decision_reason = ?, decided_by = ?, updated_at = ? WHERE id = ? AND status = 'pending_review'",
    [note, c.admin!.id, now, id]);
  if (!r.changes) throw conflict('already_decided', 'لا يمكن طلب إعادة الرفع لهذا الطلب');
  const o = await c.deps.db.get<any>('SELECT * FROM orders WHERE id = ?', [id]);
  await c.deps.db.run(auditStmt(c, 'order.reupload', 'order', id, { note }).sql, auditStmt(c, 'order.reupload', 'order', id, { note }).params);
  await notifyUser(c.deps, o.user_id, 'order', `أعد رفع سند الطلب #${o.number}`, note, `order:${id}`, `reup:${id}:${now}`);
  return { order: await orderView(c.deps, id) };
}

/** Manual grants: gifts, contests, compensation, scholarships, cash payments (cash goes to the ledger). */
export async function grant(c: Ctx, body: any) {
  const userId = v.str(body.userId, 'userId');
  const courseId = v.str(body.courseId, 'courseId');
  const reasonKind = v.oneOf(body.reasonKind, 'reasonKind', ['gift', 'contest', 'compensation', 'scholarship', 'cash'] as const, 'gift');
  const r = await rules(c.deps);
  const days = v.int(body.days ?? r['subscription.defaultDays'], 'days', { min: 1, max: 3650 });
  const note = v.optStr(body.note, 'note', 500);
  let cashMinor: number | null = null, cashCurrency: string | null = null;
  if (reasonKind === 'cash') {
    cashMinor = v.int(body.cashMinor, 'cashMinor', { min: 1 });
    cashCurrency = v.oneOf(body.cashCurrency, 'cashCurrency', v.CURRENCIES);
  }
  if (!(await c.deps.db.get('SELECT 1 FROM users WHERE id = ?', [userId]))) throw notFound('user_not_found');
  const course = await c.deps.db.get<any>('SELECT title_ar FROM courses WHERE id = ? AND deleted_at IS NULL', [courseId]);
  if (!course) throw notFound('course_not_found');
  const id = newId();
  const now = c.deps.clock.now();
  await c.deps.db.run('INSERT INTO grants(id,user_id,course_id,reason_kind,days,cash_minor,cash_currency,note,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
    [id, userId, courseId, reasonKind, days, cashMinor, cashCurrency, note, c.admin!.id, now]);
  const extra: Stmt[] = [auditStmt(c, 'grant.create', 'user', userId, { grantId: id, courseId, reasonKind, days, cashMinor, cashCurrency })];
  if (cashMinor) extra.push({ sql: 'INSERT INTO ledger(id,kind,source,source_id,user_id,course_id,currency,amount_minor,note,occurred_at,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(source,source_id) DO NOTHING',
    params: [newId(), 'cash', 'grant', id, userId, courseId, cashCurrency, cashMinor, note, now, c.admin!.id, now] });
  await applyActivation(c.deps, { userId, courseId, days, source: 'grant', sourceId: id, actor: c.admin!.id, policy: { days, grant: reasonKind, examAttempts: r['exam.attempts'] }, renewal: true, examAttempts: r['exam.attempts'] }, extra);
  await notifyUser(c.deps, userId, 'subscription', 'تم تفعيل اشتراكك', `أصبحت دورة «${course.title_ar}» متاحة لك`, `course:${courseId}`, `grant:${id}`);
  return { id };
}

/** Admin extension / suspension of an existing subscription. */
export async function extendSubscription(c: Ctx, userId: string, courseId: string, body: any) {
  const days = v.int(body.days, 'days', { min: 1, max: 3650 });
  const note = v.optStr(body.note, 'note', 500);
  const id = newId();
  const r = await rules(c.deps);
  await applyActivation(c.deps, { userId, courseId, days, source: 'admin_extend', sourceId: id, actor: c.admin!.id, policy: { days, extendedBy: c.admin!.id }, renewal: true, examAttempts: r['exam.attempts'] },
    [auditStmt(c, 'subscription.extend', 'user', userId, { courseId, days, note })]);
  return { ok: true };
}

export async function suspendSubscription(c: Ctx, userId: string, courseId: string, body: any) {
  const suspend = v.bool(body.suspend, true);
  const reason = suspend ? v.optStr(body.reason, 'reason', 300) : null;
  const r = await c.deps.db.run('UPDATE subscriptions SET suspended_at = ?, suspend_reason = ?, updated_at = ? WHERE user_id = ? AND course_id = ?',
    [suspend ? c.deps.clock.now() : null, reason, c.deps.clock.now(), userId, courseId]);
  if (!r.changes) throw notFound('subscription_not_found');
  await c.deps.db.run(auditStmt(c, suspend ? 'subscription.suspend' : 'subscription.resume', 'user', userId, { courseId, reason }).sql,
    auditStmt(c, suspend ? 'subscription.suspend' : 'subscription.resume', 'user', userId, { courseId, reason }).params);
  signal(c.deps, `user:${userId}`);
  return { ok: true };
}

export async function duplicateReceipts(deps: Deps, orderId: string) {
  const o = await deps.db.get<any>('SELECT receipt_sha256 FROM orders WHERE id = ?', [orderId]);
  if (!o?.receipt_sha256) return [];
  return deps.db.all('SELECT id, number, status, user_id AS userId FROM orders WHERE receipt_sha256 = ? AND id != ? UNION ALL SELECT id, number, status, user_id FROM tool_orders WHERE receipt_sha256 = ?', [o.receipt_sha256, orderId, o.receipt_sha256]);
}

export async function ensureOwnOrder(c: Ctx, id: string) {
  const o = await c.deps.db.get<any>('SELECT user_id FROM orders WHERE id = ?', [id]);
  if (!o) throw notFound('order_not_found');
  if (o.user_id !== c.user!.id) throw forbidden();
}

export { sha256 };
