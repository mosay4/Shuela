// The store: tools and skills sold like courses (same receipts and approval), delivered as an encrypted
// copy that belongs to one person on one phone. See tool_pack.ts for how the copy is protected.
import type { Ctx, Deps } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { bad, conflict, forbidden, notFound } from '../lib/http.ts';
import { newId, randomCode } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { audit, auditStmt, parse } from './audit.ts';
import { bumpCatalog } from './catalog.ts';
import { saveUpload } from './files.ts';
import { notifyAdmins, notifyUser } from './notify.ts';
import { limit } from './ratelimit.ts';
import { randomBytes } from 'node:crypto';
import { CODE_TTL, buildCopy, makeCode, seal, serverShare, unseal } from './tool_pack.ts';

const now = (c: Ctx) => c.deps.clock.now();
const MAX_TOTAL = 60 * 1048576;   // files of one tool together: a copy is built in memory
const STRIKES = 3;
export const isToolOrder = (id: string) => id.startsWith('tool_') && id.length > 16;

// ── What students see ──

async function pricesOf(deps: Deps, id: string) {
  const rows = await deps.db.all<any>('SELECT currency, price_minor, compare_minor FROM tool_prices WHERE tool_id = ?', [id]);
  return Object.fromEntries(rows.map((p) => [p.currency, { price: p.price_minor, compare: p.compare_minor,
    discountPct: p.compare_minor > p.price_minor ? Math.round(((p.compare_minor - p.price_minor) / p.compare_minor) * 100) : 0 }]));
}
async function card(deps: Deps, t: any) {
  return { id: t.id, kind: t.kind, title: { ar: t.title_ar, en: t.title_en }, card: { ar: t.card_ar, en: t.card_en }, cover: t.cover_file, hasDemo: !!t.demo_file, seats: t.seats, displayCurrency: t.display_currency, prices: await pricesOf(deps, t.id) };
}

/** Part of the public catalog: every published tool. */
export async function toolCards(deps: Deps) {
  const rows = await deps.db.all<any>("SELECT * FROM tools WHERE status = 'published' AND deleted_at IS NULL ORDER BY sort, created_at");
  return Promise.all(rows.map((t) => card(deps, t)));
}

export async function toolDetail(c: Ctx, id: string) {
  const t = await c.deps.db.get<any>("SELECT * FROM tools WHERE id = ? AND status = 'published' AND deleted_at IS NULL", [id]);
  if (!t) throw notFound('tool_not_found', 'الأداة غير متاحة');
  const mine = c.user ? await c.deps.db.get<any>('SELECT id, status FROM tool_licenses WHERE tool_id = ? AND user_id = ? AND status != ? ORDER BY created_at DESC', [id, c.user.id, 'revoked']) : null;
  const order = c.user ? await c.deps.db.get<any>("SELECT id, number, status, decision_reason AS reason FROM tool_orders WHERE tool_id = ? AND user_id = ? AND status IN ('pending_review','reupload_requested') ORDER BY created_at DESC", [id, c.user.id]) : null;
  return { ...(await card(c.deps, t)), summary: { ar: t.summary_ar, en: t.summary_en }, features: parse(t.features, []), gallery: parse(t.gallery, []), demo: t.demo_file, license: mine ?? null, order: order ?? null };
}

/** For the home page: what is owned and what is waiting. */
export async function homeTools(deps: Deps, userId: string) {
  return {
    ownedTools: (await deps.db.all<any>("SELECT DISTINCT tool_id AS id FROM tool_licenses WHERE user_id = ? AND status != 'revoked'", [userId])).map((x) => x.id),
    toolOrders: await deps.db.all<any>("SELECT id, tool_id AS toolId, number, status, decision_reason AS reason FROM tool_orders WHERE user_id = ? AND status IN ('pending_review','reupload_requested') ORDER BY updated_at DESC", [userId]),
  };
}

// ── Buying ──

export async function createToolOrder(c: Ctx, id: string, b: any) {
  const t = await c.deps.db.get<any>("SELECT * FROM tools WHERE id = ? AND status = 'published' AND deleted_at IS NULL", [id]);
  if (!t) throw notFound('tool_not_found', 'الأداة غير متاحة');
  const uid = c.user!.id, at = now(c);
  if (await c.deps.db.get("SELECT 1 FROM tool_licenses WHERE tool_id = ? AND user_id = ? AND status != 'revoked'", [id, uid])) throw conflict('tool_owned', 'هذه الأداة لديك بالفعل، تجدها في «أدواتي»');
  if (await c.deps.db.get("SELECT 1 FROM tool_orders WHERE tool_id = ? AND user_id = ? AND status IN ('pending_review','reupload_requested')", [id, uid])) throw conflict('order_pending', 'لديك طلب قيد المراجعة لهذه الأداة');
  const currency = v.oneOf(b.currency, 'currency', v.CURRENCIES);
  const price = await c.deps.db.get<any>('SELECT * FROM tool_prices WHERE tool_id = ? AND currency = ?', [id, currency]);
  if (!price) throw bad('currency_unavailable', 'السعر غير متاح بهذه العملة');
  const free = price.price_minor === 0;
  const method = free ? null : await c.deps.db.get<any>('SELECT * FROM payment_methods WHERE id = ? AND active = 1 AND deleted_at IS NULL', [v.str(b.methodId, 'methodId', { max: 40 })]);
  if (!free && !method?.account) throw bad('method_unavailable', 'طريقة الدفع غير متاحة الآن');
  const u = await c.deps.db.get<any>('SELECT full_name, whatsapp, country_code, email FROM users WHERE id = ?', [uid]);
  const number = (await c.deps.db.get<{ value: number }>("INSERT INTO counters(name,value) VALUES ('order', 1001) ON CONFLICT(name) DO UPDATE SET value = value + 1 RETURNING value"))!.value;
  const oid = `tool_${newId()}`;
  const snapshot = {
    courseTitle: { ar: t.title_ar, en: t.title_en }, tool: { kind: t.kind, seats: t.seats },
    student: { name: u.full_name, whatsapp: u.whatsapp, countryCode: u.country_code, email: u.email },
    method: method ? { id: method.id, name: { ar: method.name_ar, en: method.name_en }, beneficiary: method.beneficiary, account: method.account } : null,
  };
  await c.deps.db.batch([
    { sql: "UPDATE tool_orders SET status = 'cancelled', updated_at = ? WHERE user_id = ? AND tool_id = ? AND status = 'awaiting_receipt'", params: [at, uid, id] },
    { sql: 'INSERT INTO tool_orders(id,number,user_id,tool_id,currency,final_minor,method_id,status,snapshot,device_id,decided_at,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
      params: [oid, number, uid, id, currency, price.price_minor, method?.id ?? null, free ? 'approved' : 'awaiting_receipt', JSON.stringify(snapshot), c.user!.deviceId, free ? at : null, at, at] },
    auditStmt(c, 'tool_order.create', 'tool_order', oid, { number, final: price.price_minor, currency }),
  ]);
  if (free) await applyToolOrder(c.deps, oid);
  return { order: await toolOrderView(c.deps, oid), activated: free };
}

/** Same shape as a course order, so both apps show them with the same screens. */
export async function toolOrderView(deps: Deps, id: string) {
  const o = await deps.db.get<any>('SELECT * FROM tool_orders WHERE id = ?', [id]);
  if (!o) return null;
  return { id: o.id, number: o.number, toolId: o.tool_id, kind: 'tool', currency: o.currency, baseMinor: o.final_minor, discountMinor: 0, finalMinor: o.final_minor, status: o.status,
    hasReceipt: !!o.receipt_file, decisionReason: o.decision_reason, snapshot: parse(o.snapshot, {}), createdAt: o.created_at, updatedAt: o.updated_at };
}
export async function ownToolOrder(c: Ctx, id: string) {
  if (!(await c.deps.db.get('SELECT 1 FROM tool_orders WHERE id = ? AND user_id = ?', [id, c.user!.id]))) throw notFound('order_not_found', 'الطلب غير موجود');
  return { order: await toolOrderView(c.deps, id) };
}

export async function toolReceipt(c: Ctx, id: string) {
  const o = await c.deps.db.get<any>('SELECT * FROM tool_orders WHERE id = ? AND user_id = ?', [id, c.user!.id]);
  if (!o) throw notFound('order_not_found', 'الطلب غير موجود');
  if (!['awaiting_receipt', 'reupload_requested'].includes(o.status)) throw conflict('order_not_awaiting', 'لا يمكن رفع سند لهذا الطلب');
  const f = await saveUpload(c, { kind: 'receipt', field: 'file', images: true, ownerType: 'tool_order', ownerId: id });
  const r = await c.deps.db.run("UPDATE tool_orders SET receipt_file = ?, receipt_sha256 = ?, status = 'pending_review', updated_at = ? WHERE id = ? AND status IN ('awaiting_receipt','reupload_requested')", [f.id, f.sha256, now(c), id]);
  if (!r.changes) throw conflict('order_not_awaiting', 'لا يمكن رفع سند لهذا الطلب');
  await audit(c, 'tool_order.receipt', 'tool_order', id);
  const snap = parse<any>(o.snapshot, {});
  await notifyAdmins(c.deps, 'order', `سند دفع أداة #${o.number}`, `${snap.student?.name ?? ''} — ${snap.courseTitle?.ar ?? ''} — ${(o.final_minor / 100).toFixed(2)} ${o.currency}`, `orders/${id}`);
  return { order: await toolOrderView(c.deps, id) };
}

// ── Decisions ──

export async function approveToolOrder(c: Ctx, id: string, b: any) {
  const o = await c.deps.db.get<any>('SELECT o.status, t.kind FROM tool_orders o JOIN tools t ON t.id = o.tool_id WHERE o.id = ?', [id]);
  if (!o) throw notFound('order_not_found', 'الطلب غير موجود');
  const delivery = v.optStr(b.delivery, 'delivery', 4000);
  if (o.kind === 'service' && !delivery) throw bad('delivery_required', 'اكتب بيانات الاشتراك التي ستصل للطالب');
  const at = now(c);
  const claim = await c.deps.db.run("UPDATE tool_orders SET status = 'approved', delivery = ?, decided_by = ?, decided_at = ?, updated_at = ? WHERE id = ? AND status = 'pending_review'", [delivery && seal(c.deps.cfg.toolsKey, Buffer.from(delivery)).toString('base64'), c.admin!.id, at, at, id]);
  if (!claim.changes) throw conflict('already_decided', o.status === 'approved' ? 'تم اعتماد هذا الطلب مسبقًا' : 'لا يمكن اعتماد الطلب في حالته الحالية', { status: o.status });
  await applyToolOrder(c.deps, id);
  await audit(c, 'tool_order.approve', 'tool_order', id);
  return { order: await toolOrderView(c.deps, id) };
}

const newKey = (deps: Deps) => seal(deps.cfg.toolsKey, randomBytes(16)).toString('base64');
const keyOf = (deps: Deps, l: any) => unseal(deps.cfg.toolsKey, Buffer.from(l.key_enc, 'base64'));
const newSerial = () => `SHU-${randomCode(4)}-${randomCode(4)}`;

/** Follow-up of an approval: the licence, the money and the news. Safe to run again after a crash. */
export async function applyToolOrder(deps: Deps, id: string) {
  const o = await deps.db.get<any>('SELECT o.*, t.title_ar, t.kind AS tool_kind FROM tool_orders o JOIN tools t ON t.id = o.tool_id WHERE o.id = ?', [id]);
  if (!o || o.status !== 'approved') return;
  const at = deps.clock.now();
  const stmts: Stmt[] = [{ sql: 'INSERT INTO tool_licenses(id,serial,tool_id,order_id,user_id,key_enc,device_id,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?) ON CONFLICT(order_id,user_id) DO NOTHING',
    params: [newId(), newSerial(), o.tool_id, id, o.user_id, newKey(deps), o.device_id, at, at] }];
  if (o.final_minor > 0) stmts.push({ sql: 'INSERT INTO ledger(id,kind,source,source_id,user_id,tool_id,currency,amount_minor,method_id,occurred_at,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(source,source_id) DO NOTHING',
    params: [newId(), 'payment', 'tool_order', id, o.user_id, o.tool_id, o.currency, o.final_minor, o.method_id, o.decided_at ?? at, o.decided_by, at] });
  await deps.db.batch(stmts);
  await notifyUser(deps, o.user_id, 'tool', 'تم شراء الأداة بنجاح', `«${o.title_ar}» ${o.tool_kind === 'service' ? 'جاهزة، افتح «أدواتي» لترى بياناتها' : 'جاهزة للتنزيل في «أدواتي»'}`, 'my_tools', `tool:${id}`);
}

export async function rejectToolOrder(c: Ctx, id: string, b: any) {
  const reason = v.optStr(b.reason, 'reason', 500) ?? 'لم نتمكن من تأكيد عملية الدفع', at = now(c);
  const r = await c.deps.db.run("UPDATE tool_orders SET status = 'rejected', decided_by = ?, decided_at = ?, decision_reason = ?, updated_at = ? WHERE id = ? AND status IN ('pending_review','reupload_requested')", [c.admin!.id, at, reason, at, id]);
  if (!r.changes) throw conflict('already_decided', 'تم حسم هذا الطلب مسبقًا');
  await audit(c, 'tool_order.reject', 'tool_order', id, { reason });
  const o = await c.deps.db.get<any>('SELECT o.user_id, o.tool_id, t.title_ar FROM tool_orders o JOIN tools t ON t.id = o.tool_id WHERE o.id = ?', [id]);
  await notifyUser(c.deps, o.user_id, 'order', 'تم رفض عملية الدفع', `«${o.title_ar}»: ${reason}. يمكنك الشراء من جديد`, `tool:${o.tool_id}`, `trej:${id}`);
  return { order: await toolOrderView(c.deps, id) };
}

export async function reuploadToolOrder(c: Ctx, id: string, b: any) {
  const note = v.optStr(b.note, 'note', 500) ?? 'صورة السند غير واضحة', at = now(c);
  const r = await c.deps.db.run("UPDATE tool_orders SET status = 'reupload_requested', decision_reason = ?, decided_by = ?, updated_at = ? WHERE id = ? AND status = 'pending_review'", [note, c.admin!.id, at, id]);
  if (!r.changes) throw conflict('already_decided', 'لا يمكن طلب إعادة الرفع لهذا الطلب');
  await audit(c, 'tool_order.reupload', 'tool_order', id, { note });
  const o = await c.deps.db.get<any>('SELECT user_id, tool_id, number FROM tool_orders WHERE id = ?', [id]);
  await notifyUser(c.deps, o.user_id, 'order', `أعد رفع سند الطلب #${o.number}`, note, `tool:${o.tool_id}`, `treup:${id}:${at}`);
  return { order: await toolOrderView(c.deps, id) };
}

export async function toolOrderForAdmin(c: Ctx, id: string) {
  const o = await toolOrderView(c.deps, id);
  if (!o) throw notFound();
  const raw = await c.deps.db.get<any>('SELECT o.*, a.display_name AS decidedByName, t.kind AS tool_kind FROM tool_orders o JOIN tools t ON t.id = o.tool_id LEFT JOIN admins a ON a.id = o.decided_by WHERE o.id = ?', [id]);
  const duplicates = raw.receipt_sha256 ? await c.deps.db.all('SELECT id, number, status, user_id AS userId FROM tool_orders WHERE receipt_sha256 = ? AND id != ? UNION ALL SELECT id, number, status, user_id FROM orders WHERE receipt_sha256 = ?', [raw.receipt_sha256, id, raw.receipt_sha256]) : [];
  return { ...o, toolKind: raw.tool_kind, receiptFile: raw.receipt_file, userId: raw.user_id, decidedBy: raw.decidedByName, decidedAt: raw.decided_at, delivery: raw.delivery ? unseal(c.deps.cfg.toolsKey, Buffer.from(raw.delivery, 'base64')).toString() : null, duplicates, history: [] };
}

// ── The student's own tools ──

/** The licence, with the phone rule applied. `next:<old>` = an approved move waiting for the new phone. */
async function mine(c: Ctx, id: string) {
  const l = await c.deps.db.get<any>('SELECT l.*, t.kind, t.title_ar, t.slug, t.seats, t.strict, t.version FROM tool_licenses l JOIN tools t ON t.id = l.tool_id WHERE l.id = ? AND l.user_id = ?', [id, c.user!.id]);
  if (!l || l.status === 'revoked') throw notFound('license_not_found', 'الأداة غير موجودة');
  if (l.device_id.startsWith('next:') && l.device_id !== `next:${c.user!.deviceId}`) {
    l.key_enc = newKey(c.deps); // the copy on the old phone stops matching new codes
    await c.deps.db.run('UPDATE tool_licenses SET device_id = ?, key_enc = ?, updated_at = ? WHERE id = ? AND device_id = ?', [c.user!.deviceId, l.key_enc, now(c), id, l.device_id]);
    l.device_id = c.user!.deviceId;
  }
  return l;
}
const here = (c: Ctx, l: any) => l.device_id === c.user!.deviceId || l.device_id === `next:${c.user!.deviceId}`;
function usable(c: Ctx, l: any) {
  if (l.status === 'locked') throw forbidden('tool_locked', 'الأداة مقفلة. أرسل طلب فتحها من «أدواتي»');
  if (!here(c, l)) throw forbidden('tool_other_device', 'هذه الأداة مرخّصة لهاتف آخر. اطلب نقلها إلى هذا الهاتف');
}

export async function myTools(c: Ctx) {
  const ids = await c.deps.db.all<any>("SELECT id FROM tool_licenses WHERE user_id = ? AND status != 'revoked' ORDER BY created_at DESC", [c.user!.id]);
  const items = [];
  for (const { id } of ids) {
    const l = await mine(c, id);
    const t = await c.deps.db.get<any>('SELECT * FROM tools WHERE id = ?', [l.tool_id]);
    const req = await c.deps.db.get<any>('SELECT kind, status, reason, decision_note AS note, created_at AS createdAt FROM tool_requests WHERE license_id = ? ORDER BY created_at DESC', [id]);
    const o = l.kind === 'service' ? await c.deps.db.get<any>('SELECT delivery FROM tool_orders WHERE id = ?', [l.order_id]) : null;
    const members = l.parent_id ? [] : await c.deps.db.all<any>("SELECT x.id, u.full_name AS name, u.public_id AS publicId FROM tool_licenses x JOIN users u ON u.id = x.user_id WHERE x.parent_id = ? AND x.status != 'revoked' ORDER BY x.created_at", [id]);
    items.push({ id, serial: l.serial, tool: { id: t.id, kind: t.kind, title: { ar: t.title_ar, en: t.title_en }, card: { ar: t.card_ar, en: t.card_en }, cover: t.cover_file, demo: t.demo_file }, version: l.version, status: l.status, lockReason: l.lock_reason, thisDevice: here(c, l), strict: !!l.strict,
      delivery: o?.delivery && here(c, l) ? unseal(c.deps.cfg.toolsKey, Buffer.from(o.delivery, 'base64')).toString() : null, seats: l.parent_id ? 1 : l.seats, members, shared: !!l.parent_id, request: req ?? null, createdAt: l.created_at });
  }
  return { items };
}

/** This licence's own encrypted copy. */
export async function downloadCopy(c: Ctx, id: string) {
  const l = await mine(c, id);
  usable(c, l);
  if (l.kind !== 'skill') throw bad('tool_no_file', 'لا يوجد ملف لهذه الأداة');
  limit(`tool_file:${c.user!.id}`, 20, 3_600_000, now(c));
  const rows = await c.deps.db.all<any>('SELECT name, storage_key FROM tool_files WHERE tool_id = ? AND deleted_at IS NULL ORDER BY created_at', [l.tool_id]);
  const files = [];
  for (const f of rows) {
    const obj = await c.deps.storage.get(f.storage_key);
    if (!obj) throw notFound('file_not_found');
    files.push({ name: f.name, data: unseal(c.deps.cfg.toolsKey, new Uint8Array(await new Response(obj.stream() as any).arrayBuffer())) });
  }
  if (!files.length) throw notFound('file_not_found', 'ملف الأداة غير جاهز بعد');
  const t = await c.deps.db.get<any>('SELECT card_ar, summary_ar FROM tools WHERE id = ?', [l.tool_id]);
  const copy = buildCopy({ secret: c.deps.cfg.toolsKey, licenseId: l.id, serial: l.serial, key: keyOf(c.deps, l), strict: !!l.strict, api: c.deps.cfg.publicBaseUrl, ca: c.deps.cfg.caPem ?? '', slug: l.slug, title: l.title_ar, about: t.card_ar || t.summary_ar, holder: c.user!.fullName, files });
  await audit(c, 'tool.download', 'tool_license', id, { version: l.version });
  return new Response(new Uint8Array(copy), { headers: { 'content-type': 'application/zip', 'content-length': String(copy.length), 'content-disposition': `attachment; filename="shuela-${l.slug}.zip"`, 'cache-control': 'private, no-store' } });
}

/** A fresh usage code, issued only on the licence's phone. */
export async function usageCode(c: Ctx, id: string) {
  const l = await mine(c, id);
  usable(c, l);
  if (l.kind !== 'skill') throw bad('tool_no_file');
  limit(`tool_code:${id}`, 30, 24 * 3_600_000, now(c));
  const at = now(c), exp = at + CODE_TTL;
  const { code, hash } = makeCode(id, keyOf(c.deps, l), exp);
  await c.deps.db.batch([
    { sql: 'DELETE FROM tool_codes WHERE license_id = ? AND expires_at < ?', params: [id, at - 30 * CODE_TTL] },
    { sql: 'INSERT INTO tool_codes(code_hash,license_id,expires_at,created_at) VALUES (?,?,?,?)', params: [hash, id, exp, at] },
  ]);
  return { code, expiresAt: exp };
}

/** Called by open.py from inside the AI's workspace. The first place that opens a code keeps it. */
export async function activate(c: Ctx, b: any) {
  limit(`tool_act:${c.ip}`, 60, 600_000, now(c));
  const id = v.str(b.license, 'license', { max: 40 }), hash = v.str(b.code, 'code', { min: 64, max: 64 }), env = v.str(b.env, 'env', { min: 8, max: 64 });
  const l = await c.deps.db.get<any>('SELECT l.*, t.title_ar, t.strict FROM tool_licenses l JOIN tools t ON t.id = l.tool_id WHERE l.id = ?', [id]);
  const code = await c.deps.db.get<any>('SELECT * FROM tool_codes WHERE code_hash = ? AND license_id = ?', [hash, id]);
  if (!l || !code) throw forbidden('tool_code_invalid', 'هذا الكود غير صالح. انسخ كودًا جديدًا من تطبيق شعلة');
  if (l.status !== 'active') throw forbidden('tool_locked', 'هذه الأداة مقفلة. افتح تطبيق شعلة ثم «أدواتي» لطلب فتحها');
  if (code.expires_at < now(c)) throw forbidden('tool_code_expired', 'انتهت مدة هذا الكود. انسخ كودًا جديدًا من تطبيق شعلة');
  const claim = await c.deps.db.run('UPDATE tool_codes SET env = ?, opened_at = COALESCE(opened_at, ?) WHERE code_hash = ? AND (env IS NULL OR env = ?)', [env, now(c), hash, env]);
  if (!claim.changes) {
    await c.deps.db.run('UPDATE tool_codes SET refused = refused + 1 WHERE code_hash = ?', [hash]);
    await c.deps.db.run('UPDATE tool_licenses SET strikes = strikes + 1, updated_at = ? WHERE id = ?', [now(c), id]);
    if (l.strikes + 1 >= STRIKES) {
      const lock = await c.deps.db.run("UPDATE tool_licenses SET status = 'locked', lock_reason = 'استُخدم الكود نفسه على أكثر من جهاز', updated_at = ? WHERE id = ? AND status = 'active'", [now(c), id]);
      if (lock.changes) {
        await notifyUser(c.deps, l.user_id, 'tool', 'أُقفلت أداتك مؤقتًا', `«${l.title_ar}»: استُخدم الكود نفسه على أكثر من جهاز. يمكنك طلب فتحها من «أدواتي»`, 'my_tools');
        await notifyAdmins(c.deps, 'tool', 'أُقفلت أداة تلقائيًا', `«${l.title_ar}» — ${l.serial}: الكود نفسه على أكثر من جهاز`, 'requests/tools');
      }
    }
    throw forbidden('tool_in_use', 'هذا الكود مستخدم على جهاز أو محادثة أخرى، والأداة مرخّصة لصاحبها فقط. صاحب الأداة ينسخ كودًا جديدًا من تطبيق شعلة لكل محادثة');
  }
  return { ok: true, share: l.strict ? serverShare(c.deps.cfg.toolsKey, id, keyOf(c.deps, l)).toString('base64') : undefined };
}

/** Moving a tool to another phone, or opening a locked one: always the administration's decision. */
export async function requestTool(c: Ctx, id: string, b: any) {
  const l = await mine(c, id);
  const reason = v.str(b.reason, 'reason', { min: 3, max: 600 });
  const kind = l.status === 'locked' ? 'unlock' : 'transfer';
  if (l.device_id === `next:${c.user!.deviceId}`) throw conflict('already_allowed', 'النقل مسموح بالفعل. سجّل الدخول من هاتفك الجديد وافتح «أدواتي»');
  if (await c.deps.db.get("SELECT 1 FROM tool_requests WHERE license_id = ? AND status = 'pending'", [id])) throw conflict('request_pending', 'طلبك السابق قيد المراجعة');
  const rid = newId();
  await c.deps.db.batch([{ sql: 'INSERT INTO tool_requests(id,license_id,user_id,kind,reason,created_at) VALUES (?,?,?,?,?,?)', params: [rid, id, c.user!.id, kind, reason, now(c)] }, auditStmt(c, `tool.${kind}_request`, 'tool_license', id)]);
  await notifyAdmins(c.deps, 'tool', kind === 'unlock' ? 'طلب فتح أداة مقفلة' : 'طلب نقل أداة إلى هاتف آخر', `${c.user!.fullName} — «${l.title_ar}»: ${reason.slice(0, 100)}`, 'requests/tools');
  return { ok: true };
}

/** The buyer gives one of the purchase's seats to another student, by the number in their account. */
export async function addMember(c: Ctx, id: string, b: any) {
  const l = await mine(c, id);
  usable(c, l);
  if (l.parent_id) throw forbidden('not_buyer', 'المشاركة متاحة لمشتري الأداة فقط');
  const u = await c.deps.db.get<any>("SELECT id, full_name, bound_device_id FROM users WHERE public_id = ? AND status = 'active'", [v.str(b.publicId, 'publicId', { max: 20 }).toUpperCase()]);
  if (!u) throw notFound('student_not_found', 'لا يوجد طالب بهذا الرقم');
  if (u.id === c.user!.id) throw bad('member_self', 'هذا رقمك أنت');
  if (!u.bound_device_id) throw bad('member_no_device', 'على هذا الطالب تسجيل الدخول في التطبيق أولًا');
  if (await c.deps.db.get("SELECT 1 FROM tool_licenses WHERE tool_id = ? AND user_id = ? AND status != 'revoked'", [l.tool_id, u.id])) throw conflict('member_has_tool', 'الأداة موجودة لدى هذا الطالب');
  // A given seat stays given: a place that could be passed around would be a copy for everyone.
  const at = now(c), mid = newId();
  const r = await c.deps.db.run(`INSERT INTO tool_licenses(id,serial,tool_id,order_id,user_id,parent_id,key_enc,device_id,created_at,updated_at)
    SELECT ?,?,?,?,?,?,?,?,?,? WHERE (SELECT COUNT(*) FROM tool_licenses WHERE parent_id = ?) < ? ON CONFLICT(order_id,user_id) DO NOTHING`,
    [mid, newSerial(), l.tool_id, l.order_id, u.id, id, newKey(c.deps), u.bound_device_id, at, at, id, l.seats - 1]);
  if (!r.changes) throw conflict('seats_full', 'اكتمل عدد المشاركين في هذه الأداة');
  await audit(c, 'tool.share', 'tool_license', id, { to: u.id });
  await notifyUser(c.deps, u.id, 'tool', 'وصلتك أداة جديدة', `أضافك ${c.user!.fullName.split(' ')[0]} إلى «${l.title_ar}»، تجدها في «أدواتي»`, 'my_tools', `tshare:${mid}`);
  return { ok: true };
}

// ── Administration ──

const LATIN: Record<string, string> = { ا: 'a', أ: 'a', إ: 'i', آ: 'a', ب: 'b', ت: 't', ث: 'th', ج: 'j', ح: 'h', خ: 'kh', د: 'd', ذ: 'dh', ر: 'r', ز: 'z', س: 's', ش: 'sh', ص: 's', ض: 'd', ط: 't', ظ: 'z', ع: 'a', غ: 'gh', ف: 'f', ق: 'q', ك: 'k', ل: 'l', م: 'm', ن: 'n', ه: 'h', ة: 'a', و: 'w', ي: 'y', ى: 'a', ئ: 'y', ؤ: 'w' };
const slugOf = (s: string) => ([...s.toLowerCase()].map((x) => LATIN[x] ?? x).join('').replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 28).replace(/-+$/, '') || 'tool') + '-' + randomCode(4).toLowerCase();

export async function adminTools(c: Ctx) {
  const rows = await c.deps.db.all<any>(`SELECT t.id, t.kind, t.title_ar AS titleAr, t.cover_file AS cover, t.status, t.deleted_at AS deletedAt,
      (SELECT COUNT(*) FROM tool_orders o WHERE o.tool_id = t.id AND o.status = 'approved') AS sales, (SELECT COUNT(*) FROM tool_files f WHERE f.tool_id = t.id AND f.deleted_at IS NULL) AS files
    FROM tools t ORDER BY t.deleted_at IS NOT NULL, t.sort, t.created_at`);
  const prices = await c.deps.db.all<any>('SELECT tool_id, currency, price_minor AS price FROM tool_prices');
  return rows.map((t) => ({ ...t, prices: prices.filter((p) => p.tool_id === t.id).map(({ currency, price }) => ({ currency, price })) }));
}

export async function adminTool(c: Ctx, id: string) {
  const t = await c.deps.db.get<any>('SELECT * FROM tools WHERE id = ?', [id]);
  if (!t) throw notFound();
  return {
    id, slug: t.slug, kind: t.kind, titleAr: t.title_ar, titleEn: t.title_en, cardAr: t.card_ar, cardEn: t.card_en, summaryAr: t.summary_ar, summaryEn: t.summary_en, features: parse(t.features, []),
    cover: t.cover_file, gallery: parse(t.gallery, []), demo: t.demo_file, displayCurrency: t.display_currency, seats: t.seats, strict: !!t.strict, version: t.version, status: t.status, deletedAt: t.deleted_at,
    prices: await c.deps.db.all('SELECT currency, price_minor AS price, compare_minor AS compare FROM tool_prices WHERE tool_id = ?', [id]),
    files: await c.deps.db.all('SELECT id, name, size, created_at AS createdAt FROM tool_files WHERE tool_id = ? AND deleted_at IS NULL ORDER BY created_at', [id]),
    licenses: await c.deps.db.all(`SELECT l.id, l.serial, l.status, l.lock_reason AS lockReason, l.strikes, l.parent_id AS parentId, l.created_at AS createdAt, u.id AS userId, u.full_name AS name, u.public_id AS publicId, d.model AS device
      FROM tool_licenses l JOIN users u ON u.id = l.user_id LEFT JOIN devices d ON d.id = l.device_id WHERE l.tool_id = ? ORDER BY l.created_at DESC LIMIT 300`, [id]),
  };
}

export async function saveTool(c: Ctx, id: string | null, b: any) {
  const titleAr = v.str(b.titleAr, 'titleAr', { max: 120 });
  const features = (Array.isArray(b.features) ? b.features.slice(0, 30) : []).map((i: any) => (typeof i === 'string' ? { ar: i } : i)).map((i: any) => ({ ar: v.str(i.ar, 'item', { max: 300 }), en: v.optStr(i.en, 'item', 300) ?? '' }));
  const gallery = (Array.isArray(b.gallery) ? b.gallery.slice(0, 12) : []).map((x: any) => v.str(x, 'gallery', { max: 40 }));
  const f = [titleAr, v.optStr(b.titleEn, 'titleEn', 120) ?? '', v.optStr(b.cardAr, 'cardAr', 160) ?? '', v.optStr(b.cardEn, 'cardEn', 160) ?? '', v.optStr(b.summaryAr, 'summaryAr', 6000) ?? '', v.optStr(b.summaryEn, 'summaryEn', 6000) ?? '',
    JSON.stringify(features), v.optStr(b.cover, 'cover', 40), JSON.stringify(gallery), v.oneOf(b.kind, 'kind', ['skill', 'service'] as const, 'skill'), v.int(b.seats ?? 1, 'seats', { min: 1, max: 50 }), v.bool(b.strict) ? 1 : 0, now(c)];
  if (id) {
    const r = await c.deps.db.run('UPDATE tools SET title_ar=?, title_en=?, card_ar=?, card_en=?, summary_ar=?, summary_en=?, features=?, cover_file=?, gallery=?, kind=?, seats=?, strict=?, updated_at=? WHERE id = ?', [...f, id]);
    if (!r.changes) throw notFound();
  } else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM tools');
    await c.deps.db.run('INSERT INTO tools(title_ar,title_en,card_ar,card_en,summary_ar,summary_en,features,cover_file,gallery,kind,seats,strict,updated_at,id,slug,sort,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', [...f, id, slugOf(v.optStr(b.titleEn, 'titleEn', 120) || titleAr), (max?.m ?? 0) + 1, now(c)]);
  }
  await audit(c, 'tool.save', 'tool', id, { title: titleAr });
  await bumpCatalog(c.deps);
  return { id };
}

export async function setToolPrices(c: Ctx, id: string, b: any) {
  if (!Array.isArray(b.prices)) throw bad('prices_required');
  const stmts: Stmt[] = [{ sql: 'DELETE FROM tool_prices WHERE tool_id = ?', params: [id] }];
  for (const p of b.prices) {
    const price = v.int(p.price, 'price', { min: 0 }), compare = p.compare ? v.int(p.compare, 'compare', { min: 0 }) : null;
    if (compare !== null && compare < price) throw bad('compare_lower', 'السعر قبل الخصم يجب أن يكون أكبر من السعر النهائي');
    stmts.push({ sql: 'INSERT INTO tool_prices(tool_id,currency,price_minor,compare_minor) VALUES (?,?,?,?)', params: [id, v.oneOf(p.currency, 'currency', v.CURRENCIES), price, compare] });
  }
  const cur = b.displayCurrency ? v.oneOf(b.displayCurrency, 'displayCurrency', v.CURRENCIES) : null;
  if (cur && !b.prices.some((p: any) => p.currency === cur)) throw bad('display_currency_no_price', 'اكتب سعرًا للعملة التي اخترت ظهورها');
  stmts.push({ sql: 'UPDATE tools SET display_currency = ? WHERE id = ?', params: [cur, id] }, auditStmt(c, 'tool.prices', 'tool', id, b.prices));
  await c.deps.db.batch(stmts);
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function setToolStatus(c: Ctx, id: string, b: any) {
  const status = v.oneOf(b.status, 'status', ['draft', 'published', 'hidden'] as const);
  const t = await c.deps.db.get<any>('SELECT kind, (SELECT COUNT(*) FROM tool_prices p WHERE p.tool_id = tools.id) AS prices, (SELECT COUNT(*) FROM tool_files f WHERE f.tool_id = tools.id AND f.deleted_at IS NULL) AS files FROM tools WHERE id = ?', [id]);
  if (!t) throw notFound();
  if (status === 'published' && !t.prices) throw bad('no_prices', 'حدد سعر الأداة قبل النشر');
  if (status === 'published' && t.kind === 'skill' && !t.files) throw bad('no_files', 'ارفع ملف الأداة قبل النشر');
  await c.deps.db.run('UPDATE tools SET status = ?, updated_at = ? WHERE id = ?', [status, now(c), id]);
  await audit(c, 'tool.status', 'tool', id, { status });
  await bumpCatalog(c.deps);
  return { ok: true };
}

/** Any kind of file: encrypted the moment it arrives; the plain bytes are never kept. */
export async function addToolFile(c: Ctx, toolId: string, name: string, bytes: Uint8Array) {
  if (!(await c.deps.db.get('SELECT 1 FROM tools WHERE id = ?', [toolId]))) throw notFound();
  const clean = name.replace(/[\\/\0-\x1f]/g, '_').replace(/^\.+/, '').slice(0, 120) || 'file';
  const total = (await c.deps.db.get<any>('SELECT COALESCE(SUM(size),0) n FROM tool_files WHERE tool_id = ? AND deleted_at IS NULL AND name != ?', [toolId, clean]))!.n;
  if (total + bytes.length > MAX_TOTAL) throw bad('file_too_large', `حجم ملفات الأداة أكبر من المسموح (${MAX_TOTAL / 1048576} ميجابايت)`);
  const id = newId(), key = `tools/${toolId}/${id}`;
  await c.deps.storage.put(key, seal(c.deps.cfg.toolsKey, bytes));
  await c.deps.db.batch([
    { sql: 'UPDATE tool_files SET deleted_at = ? WHERE tool_id = ? AND name = ? AND deleted_at IS NULL', params: [now(c), toolId, clean] }, // same name = a newer copy
    { sql: 'INSERT INTO tool_files(id,tool_id,name,storage_key,size,created_at) VALUES (?,?,?,?,?,?)', params: [id, toolId, clean, key, bytes.length, now(c)] },
    { sql: 'UPDATE tools SET version = version + 1, updated_at = ? WHERE id = ?', params: [now(c), toolId] },
    auditStmt(c, 'tool.file_add', 'tool', toolId, { name: clean, size: bytes.length }),
  ]);
  return { id };
}

export async function deleteToolFile(c: Ctx, fileId: string) {
  const f = await c.deps.db.get<any>('SELECT f.*, t.status, (SELECT COUNT(*) FROM tool_files x WHERE x.tool_id = f.tool_id AND x.deleted_at IS NULL) AS n FROM tool_files f JOIN tools t ON t.id = f.tool_id WHERE f.id = ? AND f.deleted_at IS NULL', [fileId]);
  if (!f) throw notFound();
  if (f.status === 'published' && f.n < 2) throw bad('last_file', 'الأداة منشورة: ارفع الملف الجديد أولًا ثم احذف القديم');
  await c.deps.db.batch([{ sql: 'UPDATE tool_files SET deleted_at = ? WHERE id = ?', params: [now(c), fileId] }, { sql: 'UPDATE tools SET version = version + 1 WHERE id = ?', params: [f.tool_id] }, auditStmt(c, 'tool.file_delete', 'tool', f.tool_id, { name: f.name })]);
  return { ok: true };
}

export async function setDemo(c: Ctx, id: string, fileId: string | null) {
  await c.deps.db.batch([{ sql: 'UPDATE tools SET demo_file = ?, updated_at = ? WHERE id = ?', params: [fileId, now(c), id] }, auditStmt(c, 'tool.demo', 'tool', id, { fileId })]);
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function setLicense(c: Ctx, id: string, b: any) {
  const status = v.oneOf(b.status, 'status', ['active', 'locked', 'revoked'] as const);
  const reason = status === 'active' ? null : v.optStr(b.reason, 'reason', 300) ?? 'قرار من الإدارة';
  const r = await c.deps.db.run('UPDATE tool_licenses SET status = ?, lock_reason = ?, strikes = 0, updated_at = ? WHERE id = ?', [status, reason, now(c), id]);
  if (!r.changes) throw notFound();
  await audit(c, `tool.license_${status}`, 'tool_license', id, { reason });
  const l = await c.deps.db.get<any>('SELECT l.user_id, t.title_ar FROM tool_licenses l JOIN tools t ON t.id = l.tool_id WHERE l.id = ?', [id]);
  await notifyUser(c.deps, l.user_id, 'tool', status === 'active' ? 'أداتك متاحة من جديد' : status === 'locked' ? 'أُقفلت أداتك' : 'أُلغي ترخيص أداتك', `«${l.title_ar}»${reason ? `: ${reason}` : ''}`, 'my_tools');
  return { ok: true };
}

export async function toolRequests(c: Ctx) {
  const status = c.url.searchParams.get('status') ?? 'pending';
  return c.deps.db.all(`SELECT r.id, r.kind, r.status, r.reason, r.decision_note AS note, r.created_at AS createdAt, l.serial, l.strikes, l.lock_reason AS lockReason, t.title_ar AS tool, u.id AS userId, u.full_name AS name, u.public_id AS publicId, d.model AS oldModel, n.model AS newModel, l.device_id = u.bound_device_id AS samePhone
    FROM tool_requests r JOIN tool_licenses l ON l.id = r.license_id JOIN tools t ON t.id = l.tool_id JOIN users u ON u.id = r.user_id LEFT JOIN devices d ON d.id = l.device_id LEFT JOIN devices n ON n.id = u.bound_device_id
    WHERE (? = 'all' OR r.status = ?) ORDER BY r.created_at DESC LIMIT 200`, [status, status]);
}

export async function decideToolRequest(c: Ctx, id: string, b: any) {
  const approve = v.bool(b.approve), note = v.optStr(b.note, 'note', 500), at = now(c);
  const r = await c.deps.db.get<any>('SELECT r.*, l.device_id, l.user_id AS holder, u.bound_device_id, t.title_ar FROM tool_requests r JOIN tool_licenses l ON l.id = r.license_id JOIN tools t ON t.id = l.tool_id JOIN users u ON u.id = l.user_id WHERE r.id = ?', [id]);
  if (!r) throw notFound();
  const claim = await c.deps.db.run("UPDATE tool_requests SET status = ?, decision_note = ?, decided_by = ?, decided_at = ? WHERE id = ? AND status = 'pending'", [approve ? 'approved' : 'rejected', note, c.admin!.id, at, id]);
  if (!claim.changes) throw conflict('already_decided', 'تم حسم هذا الطلب مسبقًا');
  let text = note ?? '';
  if (approve && r.kind === 'unlock') { await c.deps.db.run("UPDATE tool_licenses SET status = 'active', lock_reason = NULL, strikes = 0, updated_at = ? WHERE id = ?", [at, r.license_id]); text ||= 'يمكنك استخدامها الآن'; }
  if (approve && r.kind === 'transfer') {
    const moved = r.bound_device_id && r.bound_device_id !== r.device_id;
    // Already on the new phone: move now with a new key. Still on the old one: the next phone takes it.
    await c.deps.db.run('UPDATE tool_licenses SET device_id = ?, key_enc = CASE WHEN ? THEN ? ELSE key_enc END, strikes = 0, updated_at = ? WHERE id = ?', [moved ? r.bound_device_id : `next:${r.device_id}`, moved ? 1 : 0, newKey(c.deps), at, r.license_id]);
    text ||= moved ? 'نزّلها من جديد على هاتفك الحالي' : 'سجّل الدخول من هاتفك الجديد وستنتقل معك';
  }
  await audit(c, `tool.${r.kind}_${approve ? 'approve' : 'reject'}`, 'tool_license', r.license_id, { note });
  await notifyUser(c.deps, r.holder, 'tool', approve ? (r.kind === 'unlock' ? 'فُتحت أداتك' : 'تمت الموافقة على نقل أداتك') : 'رد على طلبك', `«${r.title_ar}»: ${text || 'لم تتم الموافقة على الطلب'}`, 'my_tools', `treq:${id}`);
  return { ok: true };
}
