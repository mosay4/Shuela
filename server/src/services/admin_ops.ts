// Admin operations: dashboard, students, orders, requests, coupons, payment methods, banners,
// finance (per currency, never summed without a documented rate), settings, audit, backups.
import type { Ctx } from '../context.ts';
import { bad, notFound } from '../lib/http.ts';
import { newId } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { audit, auditStmt, parse } from './audit.ts';
import { bumpCatalog } from './catalog.ts';
import { duplicateReceipts, orderView } from './orders.ts';
import { notifyUser } from './notify.ts';
import { createAdmin } from './auth.ts';
import { cleanPopup, farouqPopup } from './farouq.ts';

const DAY = 86_400_000;
const now = (c: Ctx) => c.deps.clock.now();
const startOfDay = (t: number) => { const d = new Date(t); d.setUTCHours(0, 0, 0, 0); return d.getTime(); };

export async function dashboard(c: Ctx) {
  const t = now(c);
  const day0 = startOfDay(t), month0 = (() => { const d = new Date(t); return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1); })();
  const one = async (sql: string, p: any[] = []) => (await c.deps.db.get<any>(sql, p))?.n ?? 0;
  const revenue = async (from: number) => c.deps.db.all("SELECT currency, SUM(amount_minor) AS amount FROM ledger WHERE kind IN ('payment','cash') AND occurred_at >= ? GROUP BY currency", [from]);
  const growth = await c.deps.db.all('SELECT (created_at / ?) AS d, COUNT(*) AS n FROM users WHERE created_at > ? GROUP BY d ORDER BY d', [DAY, t - 30 * DAY]);
  const daily = await c.deps.db.all("SELECT (occurred_at / ?) AS d, currency, SUM(amount_minor) AS amount FROM ledger WHERE kind IN ('payment','cash') AND occurred_at > ? GROUP BY d, currency ORDER BY d", [DAY, t - 30 * DAY]);
  const top = await c.deps.db.all(`SELECT c.id, c.title_ar AS title, COUNT(e.id) AS sales FROM entitlement_events e JOIN subscriptions s ON s.id = e.subscription_id JOIN courses c ON c.id = s.course_id
    WHERE e.source = 'order' AND e.created_at > ? GROUP BY c.id ORDER BY sales DESC LIMIT 5`, [t - 30 * DAY]);
  const recentPayments = await c.deps.db.all(`SELECT l.id, l.currency, l.amount_minor AS amount, l.occurred_at AS at, u.full_name AS name, COALESCE(c.title_ar, t.title_ar) AS course
    FROM ledger l LEFT JOIN users u ON u.id = l.user_id LEFT JOIN courses c ON c.id = l.course_id LEFT JOIN tools t ON t.id = l.tool_id WHERE l.kind IN ('payment','cash') ORDER BY l.occurred_at DESC LIMIT 8`);
  const activity = await c.deps.db.all('SELECT a.action, a.entity, a.entity_id AS entityId, a.actor_type AS actorType, a.created_at AS at, ad.display_name AS admin FROM audit_log a LEFT JOIN admins ad ON ad.id = a.actor_id WHERE a.actor_type = \'admin\' ORDER BY a.created_at DESC LIMIT 10');
  const farouqCost = await one('SELECT COALESCE(SUM(cost_micros),0) n FROM farouq_messages WHERE created_at >= ?', [month0]);
  return {
    students: await one('SELECT COUNT(*) n FROM users'),
    onlineNow: await one('SELECT COUNT(DISTINCT user_id) n FROM sessions WHERE last_seen_at > ? AND revoked_at IS NULL', [t - 10 * 60_000]),
    activeSubs: await one('SELECT COUNT(*) n FROM subscriptions WHERE ends_at > ? AND suspended_at IS NULL', [t]),
    expiredSubs: await one('SELECT COUNT(*) n FROM subscriptions WHERE ends_at <= ?', [t]),
    courses: await one("SELECT COUNT(*) n FROM courses WHERE deleted_at IS NULL AND status = 'published'"),
    revenueToday: await revenue(day0), revenueMonth: await revenue(month0),
    pendingOrders: await one("SELECT (SELECT COUNT(*) FROM orders WHERE status = 'pending_review') + (SELECT COUNT(*) FROM tool_orders WHERE status = 'pending_review') n"),
    pendingDevices: await one("SELECT COUNT(*) n FROM device_requests WHERE status = 'pending' AND escalated = 1"),
    pendingExams: await one("SELECT COUNT(*) n FROM exam_attempts WHERE status = 'submitted' AND published_at IS NULL"),
    pendingNames: await one("SELECT COUNT(*) n FROM name_requests WHERE status = 'pending'"),
    certificates: await one("SELECT COUNT(*) n FROM certificates WHERE status = 'valid'"),
    passed: await one('SELECT COUNT(DISTINCT user_id || course_id) n FROM exam_attempts WHERE passed = 1 AND published_at IS NOT NULL'),
    farouqCostMonthUsd: farouqCost / 1_000_000,
    unreadSupport: await one('SELECT COALESCE(SUM(unread_admin),0) n FROM support_threads'),
    charts: { growth, daily, top }, recentPayments, activity,
  };
}

export async function badges(c: Ctx) {
  const one = async (sql: string) => (await c.deps.db.get<any>(sql))?.n ?? 0;
  return {
    orders: await one("SELECT (SELECT COUNT(*) FROM orders WHERE status = 'pending_review') + (SELECT COUNT(*) FROM tool_orders WHERE status = 'pending_review') n"),
    requests: await one("SELECT (SELECT COUNT(*) FROM device_requests WHERE status = 'pending' AND escalated = 1) + (SELECT COUNT(*) FROM name_requests WHERE status = 'pending') + (SELECT COUNT(*) FROM tool_requests WHERE status = 'pending') n"),
    support: await one('SELECT COALESCE(SUM(unread_admin),0) n FROM support_threads'),
    exams: await one("SELECT COUNT(*) n FROM exam_attempts WHERE status = 'submitted' AND published_at IS NULL"),
    notifications: await one(`SELECT COUNT(*) n FROM admin_notifications WHERE created_at > ${now(c) - DAY}`),
  };
}

export async function adminFeed(c: Ctx) {
  return c.deps.db.all('SELECT id, kind, title, body, link, created_at AS createdAt FROM admin_notifications ORDER BY created_at DESC LIMIT 60');
}

// ── Orders ──
export async function listOrders(c: Ctx) {
  const status = c.url.searchParams.get('status') ?? 'pending_review';
  const q = (c.url.searchParams.get('q') ?? '').trim();
  const type = c.url.searchParams.get('type') ?? 'all'; // course | tool | all
  const part = (table: string, join: string, kind: string, type: string) => `SELECT o.id, o.number, o.status, o.currency, o.final_minor AS amount, ${kind} AS kind, '${type}' AS type, o.created_at AS createdAt, o.updated_at AS updatedAt,
      u.full_name AS name, u.public_id AS publicId, i.title_ar AS course,
      CASE WHEN o.receipt_sha256 IS NULL THEN 0 ELSE (SELECT COUNT(*) FROM orders x WHERE x.receipt_sha256 = o.receipt_sha256 AND x.id != o.id) + (SELECT COUNT(*) FROM tool_orders x WHERE x.receipt_sha256 = o.receipt_sha256 AND x.id != o.id) END AS duplicates
    FROM ${table} o JOIN users u ON u.id = o.user_id JOIN ${join}
    WHERE (? = 'all' OR o.status = ?) AND (? = '' OR u.full_name LIKE ? OR u.email LIKE ? OR CAST(o.number AS TEXT) = ? OR u.public_id = ?)`;
  const parts = [...(type !== 'tool' ? [part('orders', 'courses i ON i.id = o.course_id', 'o.kind', 'course')] : []), ...(type !== 'course' ? [part('tool_orders', 'tools i ON i.id = o.tool_id', "'tool'", 'tool')] : [])];
  const p = [status, status, q, `%${q}%`, `%${q}%`, q, q];
  return c.deps.db.all<any>(`${parts.join(' UNION ALL ')} ORDER BY updatedAt DESC LIMIT 200`, parts.flatMap(() => p));
}

export async function getOrder(c: Ctx, id: string) {
  const o = await orderView(c.deps, id);
  if (!o) throw notFound();
  const raw = await c.deps.db.get<any>('SELECT o.receipt_file, o.user_id, o.decided_by, o.decided_at, a.display_name AS decidedByName FROM orders o LEFT JOIN admins a ON a.id = o.decided_by WHERE o.id = ?', [id]);
  const history = await c.deps.db.all("SELECT action, actor_id AS actorId, data, created_at AS at FROM audit_log WHERE entity = 'order' AND entity_id = ? ORDER BY created_at", [id]);
  return { ...o, receiptFile: raw.receipt_file, userId: raw.user_id, decidedBy: raw.decidedByName, decidedAt: raw.decided_at, duplicates: await duplicateReceipts(c.deps, id), history };
}

// ── Requests ──
export async function deviceRequests(c: Ctx) {
  const status = c.url.searchParams.get('status') ?? 'pending';
  return c.deps.db.all(`SELECT r.id, r.status, r.reason, r.new_model AS newModel, r.new_platform AS newPlatform, r.created_at AS createdAt, r.decided_at AS decidedAt, r.decision_note AS note,
      u.id AS userId, u.full_name AS name, u.public_id AS publicId, u.email, u.whatsapp, d.model AS oldModel, d.bound_at AS oldBoundAt
    FROM device_requests r JOIN users u ON u.id = r.user_id LEFT JOIN devices d ON d.id = r.old_device_id
    WHERE r.escalated = 1 AND (? = 'all' OR r.status = ?) ORDER BY r.created_at DESC LIMIT 200`, [status, status]);
}

export async function nameRequests(c: Ctx) {
  const status = c.url.searchParams.get('status') ?? 'pending';
  return c.deps.db.all(`SELECT r.id, r.status, r.old_name AS oldName, r.new_name AS newName, r.reason, r.created_at AS createdAt, u.id AS userId, u.public_id AS publicId
    FROM name_requests r JOIN users u ON u.id = r.user_id WHERE (? = 'all' OR r.status = ?) ORDER BY r.created_at DESC LIMIT 200`, [status, status]);
}

export async function decideNameRequest(c: Ctx, id: string, b: any) {
  const approve = v.bool(b.approve);
  const note = v.optStr(b.note, 'note', 300);
  const r = await c.deps.db.get<any>('SELECT * FROM name_requests WHERE id = ?', [id]);
  if (!r) throw notFound();
  const claim = await c.deps.db.run("UPDATE name_requests SET status = ?, decided_by = ?, decided_at = ?, decision_note = ? WHERE id = ? AND status = 'pending'", [approve ? 'approved' : 'rejected', c.admin!.id, now(c), note, id]);
  if (!claim.changes) throw bad('already_decided', 'تم حسم الطلب مسبقًا');
  if (approve) await c.deps.db.run('UPDATE users SET full_name = ? WHERE id = ?', [r.new_name, r.user_id]);
  await audit(c, approve ? 'name.approve' : 'name.reject', 'user', r.user_id, { from: r.old_name, to: r.new_name, note });
  await notifyUser(c.deps, r.user_id, 'account', approve ? 'تم تصحيح اسمك' : 'طلب تصحيح الاسم', approve ? 'يمكن للإدارة الآن إعادة إصدار شهادتك بالاسم الجديد' : (note ?? 'لم تتم الموافقة على الطلب'), null);
  return { ok: true };
}

// ── Students ──
export async function listStudents(c: Ctx) {
  const q = (c.url.searchParams.get('q') ?? '').trim();
  const filter = c.url.searchParams.get('filter') ?? 'all';
  const t = now(c);
  const cond = filter === 'active' ? 'AND EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = u.id AND s.ends_at > ?)' : filter === 'banned' ? "AND u.status = 'banned' AND ? > 0" : filter === 'expired' ? 'AND EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = u.id) AND NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = u.id AND s.ends_at > ?)' : 'AND ? > 0';
  return c.deps.db.all(`SELECT u.id, u.public_id AS publicId, u.full_name AS name, u.email, u.whatsapp, u.country_code AS countryCode, u.status, u.created_at AS createdAt, u.last_seen_at AS lastSeenAt, u.avatar_file AS avatar,
      (SELECT COUNT(*) FROM subscriptions s WHERE s.user_id = u.id AND s.ends_at > ${t}) AS activeCourses
    FROM users u WHERE (? = '' OR u.full_name LIKE ? OR u.email LIKE ? OR u.whatsapp LIKE ? OR u.public_id = ?) ${cond}
    ORDER BY u.created_at DESC LIMIT 300`, [q, `%${q}%`, `%${q}%`, `%${q}%`, q.toUpperCase(), t]);
}

export async function studentProfile(c: Ctx, id: string) {
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE id = ?', [id]);
  if (!u) throw notFound();
  const t = now(c);
  const device = u.bound_device_id ? await c.deps.db.get('SELECT model, platform, bound_at AS boundAt FROM devices WHERE id = ?', [u.bound_device_id]) : null;
  const subs = await c.deps.db.all<any>('SELECT s.*, c.title_ar AS title FROM subscriptions s JOIN courses c ON c.id = s.course_id WHERE s.user_id = ?', [id]);
  const courses = [];
  for (const s of subs) {
    const lessons = await c.deps.db.all(`SELECT l.id, l.title_ar AS title, l.duration_sec AS duration, COALESCE(p.watched_sec,0) AS watched, p.completed_at AS completedAt, p.updated_at AS updatedAt,
        CASE WHEN l.duration_sec > 0 THEN ROUND(COALESCE(p.watched_sec,0) * 100.0 / l.duration_sec, 1) ELSE 0 END AS pct
      FROM lessons l LEFT JOIN progress p ON p.lesson_id = l.id AND p.user_id = ? WHERE l.course_id = ? AND l.deleted_at IS NULL ORDER BY l.sort`, [id, s.course_id]);
    const attempts = await c.deps.db.all('SELECT id, cycle, attempt_no AS attemptNo, status, submitted_at AS submittedAt, score_pct AS scorePct, passed, published_at AS publishedAt, result_available_at AS availableAt FROM exam_attempts WHERE user_id = ? AND course_id = ? ORDER BY created_at', [id, s.course_id]);
    courses.push({ courseId: s.course_id, title: s.title, startsAt: s.starts_at, endsAt: s.ends_at, cycle: s.cycle, state: s.suspended_at ? 'suspended' : s.ends_at > t ? 'active' : 'expired', suspendReason: s.suspend_reason, lessons, attempts });
  }
  const orders = await c.deps.db.all('SELECT id, number, status, currency, final_minor AS amount, created_at AS createdAt FROM orders WHERE user_id = ? ORDER BY created_at DESC', [id]);
  const certs = await c.deps.db.all('SELECT code, serial, course_title_ar AS course, score_pct AS scorePct, status, issued_at AS issuedAt FROM certificates WHERE user_id = ? ORDER BY issued_at DESC', [id]);
  const farouq = await c.deps.db.get<any>('SELECT COUNT(*) messages, COALESCE(SUM(cost_micros),0) cost FROM farouq_messages WHERE user_id = ?', [id]);
  return {
    id: u.id, publicId: u.public_id, name: u.full_name, email: u.email, emailVerified: !!u.email_verified, whatsapp: u.whatsapp, countryCode: u.country_code, avatar: u.avatar_file,
    status: u.status, banReason: u.ban_reason, banUntil: u.ban_until, createdAt: u.created_at, lastSeenAt: u.last_seen_at, nameLocked: !!u.name_locked, notes: u.admin_notes,
    device, courses, orders, certificates: certs, farouq: { messages: farouq.messages, costUsd: farouq.cost / 1_000_000 },
  };
}

export async function updateStudent(c: Ctx, id: string, b: any) {
  const sets: string[] = [], params: any[] = [];
  if (b.fullName !== undefined) { sets.push('full_name = ?'); params.push(v.fullName(b.fullName)); }
  if (b.whatsapp !== undefined) { sets.push('whatsapp = ?'); params.push(v.phone(b.whatsapp)); }
  if (b.notes !== undefined) { sets.push('admin_notes = ?'); params.push(v.optStr(b.notes, 'notes', 4000)); }
  if (!sets.length) throw bad('nothing_to_update');
  await c.deps.db.batch([{ sql: `UPDATE users SET ${sets.join(', ')} WHERE id = ?`, params: [...params, id] }, auditStmt(c, 'student.update', 'user', id, Object.keys(b))]);
  return { ok: true };
}

export async function banStudent(c: Ctx, id: string, b: any) {
  const ban = v.bool(b.ban, true);
  const reason = ban ? v.optStr(b.reason, 'reason', 300) ?? 'قرار إداري' : null;
  const until = ban && b.days ? now(c) + v.int(b.days, 'days', { min: 1, max: 3650 }) * DAY : null;
  const stmts = [{ sql: 'UPDATE users SET status = ?, ban_reason = ?, ban_until = ? WHERE id = ?', params: [ban ? 'banned' : 'active', reason, until, id] as any[] }, auditStmt(c, ban ? 'student.ban' : 'student.unban', 'user', id, { reason, until })];
  if (ban) stmts.push({ sql: "UPDATE sessions SET revoked_at = ?, revoke_reason = 'banned' WHERE user_id = ? AND revoked_at IS NULL", params: [now(c), id] });
  await c.deps.db.batch(stmts);
  return { ok: true };
}

export async function messageStudent(c: Ctx, id: string, b: any) {
  const title = v.str(b.title, 'title', { max: 120 }), body = v.str(b.body, 'body', { max: 1000 });
  await notifyUser(c.deps, id, 'admin', title, body, v.optStr(b.link, 'link', 200));
  await audit(c, 'student.notify', 'user', id, { title });
  return { ok: true };
}

// ── Coupons, payment methods, banners ──
export async function listCoupons(c: Ctx) {
  return c.deps.db.all(`SELECT cp.*, (SELECT COUNT(*) FROM coupon_redemptions r WHERE r.coupon_id = cp.id AND r.status = 'used') AS used,
      (SELECT COALESCE(SUM(discount_minor),0) FROM coupon_redemptions r WHERE r.coupon_id = cp.id AND r.status = 'used') AS discountTotal FROM coupons cp ORDER BY created_at DESC`);
}
export async function saveCoupon(c: Ctx, id: string | null, b: any) {
  const kind = v.oneOf(b.kind, 'kind', ['percent', 'fixed'] as const);
  const value = v.int(b.value, 'value', { min: 0, max: kind === 'percent' ? 100 : 1e12 });
  const currency = kind === 'fixed' ? v.oneOf(b.currency, 'currency', v.CURRENCIES) : null;
  const code = v.str(b.code, 'code', { min: 3, max: 32 }).toUpperCase().replace(/\s/g, '');
  const f = [code, kind, value, currency, v.optStr(b.courseId, 'courseId', 40), v.optStr(b.userId, 'userId', 40), b.startsAt ? v.int(b.startsAt, 'startsAt') : null, b.endsAt ? v.int(b.endsAt, 'endsAt') : null,
    b.maxUses ? v.int(b.maxUses, 'maxUses', { min: 1 }) : null, v.int(b.maxPerUser ?? 1, 'maxPerUser', { min: 1, max: 100 }), v.bool(b.stackable) ? 1 : 0, v.bool(b.active, true) ? 1 : 0];
  try {
    if (id) await c.deps.db.run('UPDATE coupons SET code=?, kind=?, value=?, currency=?, course_id=?, user_id=?, starts_at=?, ends_at=?, max_uses=?, max_per_user=?, stackable=?, active=? WHERE id = ?', [...f, id]);
    else { id = newId(); await c.deps.db.run('INSERT INTO coupons(code,kind,value,currency,course_id,user_id,starts_at,ends_at,max_uses,max_per_user,stackable,active,id,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', [...f, id, c.admin!.id, now(c)]); }
  } catch (e) { if (String(e).includes('UNIQUE')) throw bad('code_taken', 'رمز الكوبون مستخدم'); throw e; }
  await audit(c, 'coupon.save', 'coupon', id, { code, kind, value });
  return { id };
}

export async function listMethods(c: Ctx, studentView = false) {
  const rows = await c.deps.db.all<any>(`SELECT * FROM payment_methods WHERE deleted_at IS NULL ${studentView ? 'AND active = 1' : ''} ORDER BY sort, created_at`);
  return rows.map((m) => ({ id: m.id, name: { ar: m.name_ar, en: m.name_en }, kind: m.kind, logos: parse(m.logos, []), ready: !!m.account, beneficiary: m.beneficiary, account: m.account, currencies: parse(m.currencies, []), instructions: { ar: m.instructions_ar, en: m.instructions_en }, active: !!m.active, sort: m.sort }));
}
export async function saveMethod(c: Ctx, id: string | null, b: any) {
  const currencies = Array.isArray(b.currencies) ? b.currencies.map((x: any) => v.oneOf(x, 'currency', v.CURRENCIES)) : [...v.CURRENCIES];
  const kind = v.oneOf(b.kind, 'kind', ['bank', 'network', 'international'] as const, 'bank');
  const logos = Array.isArray(b.logos) ? b.logos.slice(0, 12).map((x: any) => v.str(x, 'logo', { max: 40 })) : null;
  const f = [v.str(b.nameAr, 'nameAr', { max: 80 }), v.optStr(b.nameEn, 'nameEn', 80) ?? '', v.optStr(b.beneficiary, 'beneficiary', 120) ?? '', v.optStr(b.account, 'account', 120) ?? '',
    JSON.stringify(currencies), v.optStr(b.instructionsAr, 'instructionsAr', 2000) ?? '', v.optStr(b.instructionsEn, 'instructionsEn', 2000) ?? '', v.bool(b.active) ? 1 : 0, kind];
  if (v.bool(b.active) && !f[3]) throw bad('method_incomplete', 'أضف رقم الحساب أو بيانات التحويل أولًا');
  if (id) await c.deps.db.run('UPDATE payment_methods SET name_ar=?, name_en=?, beneficiary=?, account=?, currencies=?, instructions_ar=?, instructions_en=?, active=?, kind=?, logos=COALESCE(?, logos) WHERE id = ?', [...f, logos && JSON.stringify(logos), id]);
  else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM payment_methods');
    await c.deps.db.run('INSERT INTO payment_methods(name_ar,name_en,beneficiary,account,currencies,instructions_ar,instructions_en,active,kind,logos,id,sort,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)', [...f, JSON.stringify(logos ?? []), id, (max?.m ?? 0) + 1, now(c)]);
  }
  await audit(c, 'payment_method.save', 'payment_method', id, { name: f[0], active: f[7] });
  return { id };
}

export async function listBanners(c: Ctx) {
  return c.deps.db.all('SELECT id, image_file AS image, title, target, sort, duration_ms AS durationMs, aspect, active, deleted_at AS deletedAt FROM banners ORDER BY deleted_at IS NOT NULL, sort');
}
export async function saveBanner(c: Ctx, id: string | null, b: any) {
  const target = v.optStr(b.target, 'target', 120);
  if (target && !/^(course|category|page|tool):[\w-]+$|^(my_courses|certificates|support|farouq|store|my_tools)$/.test(target)) throw bad('target_invalid', 'وجهة البانر غير مدعومة');
  if (target?.startsWith('course:') && !(await c.deps.db.get('SELECT 1 FROM courses WHERE id = ? AND deleted_at IS NULL', [target.slice(7)]))) throw bad('target_missing', 'الدورة المحددة غير موجودة');
  const f = [v.str(b.image, 'image', { max: 40 }), v.optStr(b.title, 'title', 120), target, v.int(b.durationMs ?? 5000, 'durationMs', { min: 1500, max: 30000 }), Number(b.aspect) >= 1.5 && Number(b.aspect) <= 6 ? Number(b.aspect) : 3.2, v.bool(b.active, true) ? 1 : 0];
  if (id) await c.deps.db.run('UPDATE banners SET image_file=?, title=?, target=?, duration_ms=?, aspect=?, active=? WHERE id = ?', [...f, id]);
  else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM banners');
    await c.deps.db.run('INSERT INTO banners(image_file,title,target,duration_ms,aspect,active,id,sort,created_at) VALUES (?,?,?,?,?,?,?,?,?)', [...f, id, (max?.m ?? 0) + 1, now(c)]);
  }
  await audit(c, 'banner.save', 'banner', id);
  await bumpCatalog(c.deps);
  return { id };
}

// ── Finance ──
export async function finance(c: Ctx) {
  const from = Number(c.url.searchParams.get('from') ?? '0') || now(c) - 30 * DAY;
  const to = Number(c.url.searchParams.get('to') ?? '0') || now(c) + 1;
  const courseId = c.url.searchParams.get('courseId') || null;
  const bucket = ({ day: DAY, week: 7 * DAY, month: 30 * DAY, year: 365 * DAY } as Record<string, number>)[c.url.searchParams.get('bucket') ?? 'day'] ?? DAY;
  const cf = courseId ? 'AND course_id = ?' : 'AND ? IS NULL';
  const base = [from, to, courseId];
  const q = (sql: string, extra: any[] = []) => c.deps.db.all(sql, [...base, ...extra]);
  const revenue = await q(`SELECT currency, kind, SUM(amount_minor) AS amount, COUNT(*) AS count FROM ledger WHERE kind IN ('payment','cash') AND occurred_at >= ? AND occurred_at < ? ${cf} GROUP BY currency, kind`);
  const series = await c.deps.db.all(`SELECT (occurred_at / ?) * ? AS t, currency, SUM(amount_minor) AS amount FROM ledger WHERE kind IN ('payment','cash') AND occurred_at >= ? AND occurred_at < ? ${cf} GROUP BY t, currency ORDER BY t`, [bucket, bucket, ...base]);
  const byCourse = await q(`SELECT l.course_id AS courseId, c.title_ar AS course, l.currency, SUM(l.amount_minor) AS amount, COUNT(*) AS count FROM ledger l JOIN courses c ON c.id = l.course_id WHERE l.kind IN ('payment','cash') AND l.occurred_at >= ? AND l.occurred_at < ? ${cf.replace('course_id', 'l.course_id')} GROUP BY l.course_id, l.currency ORDER BY amount DESC`);
  const byTool = courseId ? [] : await c.deps.db.all('SELECT l.tool_id AS toolId, t.title_ar AS tool, l.currency, SUM(l.amount_minor) AS amount, COUNT(*) AS count FROM ledger l JOIN tools t ON t.id = l.tool_id WHERE l.occurred_at >= ? AND l.occurred_at < ? GROUP BY l.tool_id, l.currency ORDER BY amount DESC', [from, to]);
  const byMethod = await q(`SELECT COALESCE(m.name_ar, 'نقدي') AS method, l.currency, SUM(l.amount_minor) AS amount FROM ledger l LEFT JOIN payment_methods m ON m.id = l.method_id WHERE l.kind IN ('payment','cash') AND l.occurred_at >= ? AND l.occurred_at < ? ${cf.replace('course_id', 'l.course_id')} GROUP BY method, l.currency`);
  const renewals = await q(`SELECT o.currency, COUNT(*) AS count, SUM(o.final_minor) AS amount FROM orders o WHERE o.kind = 'renewal' AND o.status = 'approved' AND o.decided_at >= ? AND o.decided_at < ? ${cf.replace('course_id', 'o.course_id')} GROUP BY o.currency`);
  const discounts = await q(`SELECT r.currency, SUM(r.discount_minor) AS amount, COUNT(*) AS count FROM coupon_redemptions r JOIN orders o ON o.id = r.order_id WHERE r.status = 'used' AND o.created_at >= ? AND o.created_at < ? ${cf.replace('course_id', 'o.course_id')} GROUP BY r.currency`);
  const expenses = await c.deps.db.all("SELECT currency, category, SUM(amount_minor) AS amount FROM ledger WHERE kind = 'expense' AND occurred_at >= ? AND occurred_at < ? GROUP BY currency, category", [from, to]);
  const farouqMicros = (await c.deps.db.get<any>('SELECT COALESCE(SUM(cost_micros),0) s FROM farouq_messages WHERE created_at >= ? AND created_at < ?', [from, to]))?.s ?? 0;
  const orderStates = await c.deps.db.all('SELECT status, currency, COUNT(*) AS count, SUM(final_minor) AS amount FROM orders WHERE created_at >= ? AND created_at < ? GROUP BY status, currency', [from, to]);
  const grants = await c.deps.db.all('SELECT reason_kind AS kind, COUNT(*) AS count FROM grants WHERE created_at >= ? AND created_at < ? GROUP BY reason_kind', [from, to]);
  // Net per currency = revenue − expenses of the same currency (no cross-currency sums).
  const net: Record<string, number> = {};
  for (const r of revenue as any[]) net[r.currency] = (net[r.currency] ?? 0) + r.amount;
  for (const e of expenses as any[]) net[e.currency] = (net[e.currency] ?? 0) - e.amount;
  if (farouqMicros) net['USD'] = (net['USD'] ?? 0) - Math.round(farouqMicros / 10_000);
  return { from, to, revenue, series, byCourse, byTool, byMethod, renewals, discounts, expenses, farouqCostUsd: farouqMicros / 1_000_000, orderStates, grants, net };
}

export async function addExpense(c: Ctx, b: any) {
  const id = newId();
  const currency = v.oneOf(b.currency, 'currency', v.CURRENCIES);
  const amount = v.int(b.amount, 'amount', { min: 1 });
  const category = v.oneOf(b.category, 'category', ['hosting', 'farouq', 'marketing', 'salaries', 'other'] as const);
  await c.deps.db.batch([
    { sql: 'INSERT INTO ledger(id,kind,source,source_id,currency,amount_minor,category,note,occurred_at,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
      params: [id, 'expense', 'expense', id, currency, amount, category, v.optStr(b.note, 'note', 300), b.occurredAt ? v.int(b.occurredAt, 'occurredAt') : now(c), c.admin!.id, now(c)] },
    auditStmt(c, 'expense.add', 'ledger', id, { currency, amount, category }),
  ]);
  return { id };
}

export async function ledgerCsv(c: Ctx) {
  const from = Number(c.url.searchParams.get('from') ?? '0'), to = Number(c.url.searchParams.get('to') ?? '0') || now(c) + 1;
  const rows = await c.deps.db.all<any>(`SELECT l.occurred_at, l.kind, l.currency, l.amount_minor, l.category, l.note, u.full_name, u.public_id, COALESCE(c.title_ar, t.title_ar) AS title_ar, m.name_ar AS method, COALESCE(o.number, x.number) AS number
    FROM ledger l LEFT JOIN users u ON u.id = l.user_id LEFT JOIN courses c ON c.id = l.course_id LEFT JOIN payment_methods m ON m.id = l.method_id LEFT JOIN orders o ON o.id = l.source_id AND l.source = 'order' LEFT JOIN tools t ON t.id = l.tool_id LEFT JOIN tool_orders x ON x.id = l.source_id AND l.source = 'tool_order'
    WHERE l.occurred_at >= ? AND l.occurred_at < ? ORDER BY l.occurred_at`, [from, to]);
  const esc = (s: unknown) => `"${String(s ?? '').replace(/"/g, '""')}"`;
  const lines = ['التاريخ,النوع,العملة,المبلغ,التصنيف,ملاحظة,الطالب,رقم الطالب,الدورة,الوسيلة,رقم الطلب'];
  for (const r of rows) lines.push([new Date(r.occurred_at).toISOString(), r.kind, r.currency, (r.amount_minor / 100).toFixed(2), r.category, r.note, r.full_name, r.public_id, r.title_ar, r.method, r.number].map(esc).join(','));
  return new Response('\uFEFF' + lines.join('\r\n'), { headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': 'attachment; filename="shuela-ledger.csv"', 'cache-control': 'no-store' } });
}

// ── Settings (secrets are write-only) ──
const SECRET_KEYS = ['apiKey'];
export async function getSettings(c: Ctx, key: string) {
  const r = await c.deps.db.get<{ value: string; updated_at: number }>('SELECT value, updated_at FROM settings WHERE key = ?', [key]);
  const val = key === 'farouq_popup' ? await farouqPopup(c.deps) : parse<any>(r?.value, {});
  if (val && typeof val === 'object') for (const k of SECRET_KEYS) if (val[k]) val[k] = '••••' + String(val[k]).slice(-4);
  return { key, value: val, updatedAt: r?.updated_at ?? null };
}
export async function putSettings(c: Ctx, key: string, b: any) {
  if (!['farouq', 'mail', 'google', 'farouq_photo', 'farouq_popup', 'drm', 'cert_site'].includes(key)) throw bad('unknown_setting');
  const cur = parse<any>((await c.deps.db.get<{ value: string }>('SELECT value FROM settings WHERE key = ?', [key]))?.value, {});
  let next = b.value;
  if (key === 'farouq_popup') next = cleanPopup(next);
  if (key === 'cert_site' && !/^https:\/\/[^\s?#]+$/.test(String(next?.url ?? ''))) throw bad('url_https', 'يجب أن يبدأ الرابط بـ https://');
  if (next && typeof next === 'object' && !Array.isArray(next)) {
    next = { ...cur, ...next };
    for (const k of SECRET_KEYS) if (typeof b.value[k] === 'string' && b.value[k].startsWith('••••')) next[k] = cur[k];
  }
  await c.deps.db.batch([
    { sql: 'INSERT INTO settings(key,value,updated_by,updated_at) VALUES (?,?,?,?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_by = excluded.updated_by, updated_at = excluded.updated_at', params: [key, JSON.stringify(next), c.admin!.id, now(c)] },
    auditStmt(c, 'settings.update', 'settings', key, { fields: next && typeof next === 'object' ? Object.keys(next) : null }),
  ]);
  if (key === 'farouq_photo' || key === 'farouq_popup') await bumpCatalog(c.deps);
  return getSettings(c, key);
}

export async function noteFirebase(c: Ctx, kind: string) { await audit(c, 'settings.firebase', 'settings', kind); }

export async function mailOutbox(c: Ctx) {
  return c.deps.db.all('SELECT id, to_email AS toEmail, subject, body, provider, status, created_at AS createdAt FROM mail_outbox ORDER BY created_at DESC LIMIT 100');
}

export async function auditLog(c: Ctx) {
  const entity = c.url.searchParams.get('entity');
  const before = Number(c.url.searchParams.get('before') ?? '0') || Number.MAX_SAFE_INTEGER;
  return c.deps.db.all(`SELECT a.id, a.actor_type AS actorType, a.action, a.entity, a.entity_id AS entityId, a.data, a.created_at AS at, ad.display_name AS admin, u.full_name AS user
    FROM audit_log a LEFT JOIN admins ad ON ad.id = a.actor_id AND a.actor_type = 'admin' LEFT JOIN users u ON u.id = a.actor_id AND a.actor_type = 'user'
    WHERE (? IS NULL OR a.entity = ?) AND a.created_at < ? ORDER BY a.created_at DESC LIMIT 100`, [entity, entity, before]);
}

export async function listAdmins(c: Ctx) {
  return c.deps.db.all('SELECT id, username, display_name AS displayName, role, disabled, created_at AS createdAt, (SELECT MAX(last_seen_at) FROM admin_sessions s WHERE s.admin_id = admins.id) AS lastSeenAt FROM admins ORDER BY created_at');
}
export async function addAdmin(c: Ctx, b: any) {
  if (c.admin!.role !== 'owner') throw bad('owner_only', 'إضافة المسؤولين متاحة للمالك فقط');
  const username = v.str(b.username, 'username', { min: 3, max: 40 });
  const id = await createAdmin(c.deps, username, v.str(b.displayName, 'displayName', { max: 80 }), v.password(b.password), 'admin');
  await audit(c, 'admin.create', 'admin', id, { username });
  return { id };
}
