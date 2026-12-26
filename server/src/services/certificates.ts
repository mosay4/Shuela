// Certificates: one per passing attempt (UNIQUE attempt_id), random non-sequential verification code,
// admin re-issue / revoke with reason and preserved original score, public verification page.
import type { Ctx, Deps } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { bad, notFound } from '../lib/http.ts';
import { newId, randomCode } from '../lib/crypto.ts';
import { createPrivateKey, createPublicKey, sign as signRaw } from 'node:crypto';
import * as v from '../lib/validate.ts';
import { auditStmt, parse } from './audit.ts';
import { notifyAdmins, notifyUser } from './notify.ts';
import { releaseNow } from './exam.ts';
import { rules } from './config.ts';

export async function issueCertificateStmts(deps: Deps, attempt: any, actor: string | null): Promise<Stmt[]> {
  const u = await deps.db.get<any>('SELECT full_name FROM users WHERE id = ?', [attempt.user_id]);
  const course = await deps.db.get<any>('SELECT title_ar, title_en FROM courses WHERE id = ?', [attempt.course_id]);
  const now = deps.clock.now();
  const year = new Date(now).getUTCFullYear();
  return [
    { sql: `INSERT INTO certificates(id,code,serial,user_id,course_id,attempt_id,holder_name,course_title_ar,course_title_en,score_pct,original_score_pct,issued_at,created_by,updated_at)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(attempt_id) DO NOTHING`,
      params: [newId(), randomCode(10), `SH-${year}-${randomCode(6, '0123456789')}`, attempt.user_id, attempt.course_id, attempt.id, u.full_name, course.title_ar, course.title_en, attempt.score_pct, attempt.score_pct, now, actor, now] },
    { sql: 'UPDATE users SET name_locked = 1 WHERE id = ?', params: [attempt.user_id] },
  ];
}

/** Durable job: hands the certificate over when its time comes (once per passing attempt). */
export async function issueDue(deps: Deps, attemptId: string, actor: string | null = null, holder?: string) {
  const a = await deps.db.get<any>('SELECT * FROM exam_attempts WHERE id = ?', [attemptId]);
  if (!a || !a.passed || !a.published_at) return null;
  const stmts = await issueCertificateStmts(deps, a, actor);
  if (holder) stmts.push({ sql: 'UPDATE certificates SET holder_name = ? WHERE attempt_id = ? AND issued_at = ?', params: [holder, attemptId, deps.clock.now()] });
  const res = await deps.db.batch(stmts);
  const cert = await deps.db.get<any>('SELECT code, holder_name, course_title_ar FROM certificates WHERE attempt_id = ?', [attemptId]);
  if (res[0].changes) {
    await notifyUser(deps, a.user_id, 'certificate', 'تم تسليم شهادتك 🎓', 'عزيزي لقد تم تسليم شهادتك متمنين لك كامل التوفيق والنجاح', `certificate:${cert.code}`, `cert:${attemptId}`);
    await notifyAdmins(deps, 'certificate', 'تم تسليم شهادة', `${cert.holder_name} — ${cert.course_title_ar}`, 'certificates');
  }
  return cert?.code ?? null;
}

/** Everyone who passed, with the state of the certificate: sent, or on its way at a known time. */
export async function passedStudents(c: Ctx) {
  const q = (c.url.searchParams.get('q') ?? '').trim();
  const delay = (await rules(c.deps))['exam.certDelayHours'] * 3_600_000;
  const rows = await c.deps.db.all<any>(`SELECT a.id AS attemptId, a.score_pct AS scorePct, a.submitted_at AS submittedAt, a.published_at AS publishedAt, a.result_available_at AS resultAt, a.certificate_due_at AS dueAt,
      u.id AS userId, u.full_name AS name, u.public_id AS publicId, co.title_ar AS course, ce.code, ce.serial, ce.holder_name AS holder, ce.status, ce.issued_at AS issuedAt
    FROM exam_attempts a JOIN users u ON u.id = a.user_id JOIN courses co ON co.id = a.course_id LEFT JOIN certificates ce ON ce.attempt_id = a.id
    WHERE a.status = 'submitted' AND a.passed = 1 AND (? = '' OR u.full_name LIKE ? OR ce.holder_name LIKE ? OR u.public_id = ? OR ce.serial LIKE ?) ORDER BY ce.code IS NOT NULL, a.submitted_at DESC LIMIT 300`,
    [q, `%${q}%`, `%${q}%`, q.toUpperCase(), `%${q}%`]);
  return Promise.all(rows.map(async (r) => ({ ...r, dueAt: r.code ? null : r.dueAt ?? r.resultAt + delay, verifyUrl: r.code ? await verifyLink(c.deps, { code: r.code, holder_name: r.holder, issued_at: r.issuedAt, course_title_ar: r.course }) : null })));
}

/** The administration sends a certificate now, with the name exactly as typed. */
export async function issueNow(c: Ctx, attemptId: string, body: any) {
  const a = await c.deps.db.get<any>("SELECT * FROM exam_attempts WHERE id = ? AND status = 'submitted'", [attemptId]);
  if (!a) throw notFound('attempt_not_found');
  if (!a.passed) throw bad('not_passed', 'تُسلَّم الشهادة لمن اجتاز الاختبار فقط');
  if (await c.deps.db.get('SELECT 1 FROM certificates WHERE attempt_id = ?', [attemptId])) throw bad('already_issued', 'تم تسليم هذه الشهادة من قبل');
  const holder = body?.holderName ? v.fullName(body.holderName) : undefined;
  if (!a.published_at) await releaseNow(c, attemptId); // a certificate never arrives before its result
  const code = await issueDue(c.deps, attemptId, c.admin!.id, holder);
  await c.deps.db.batch([auditStmt(c, 'certificate.issue', 'certificate', code, { attemptId, holder })]);
  return { code };
}

/** What the QR opens: a signed, self-contained link the public page checks without contacting this server. */
export async function verifyLink(deps: Deps, r: { code: string; holder_name: string; issued_at: number; course_title_ar: string }) {
  const s = await deps.db.get<{ value: string }>("SELECT value FROM settings WHERE key = 'cert_site'");
  const base = parse<any>(s?.value, null)?.url ?? deps.cfg.certBaseUrl;
  const day = new Date(r.issued_at + 3 * 3_600_000).toISOString().slice(0, 10).replace(/-/g, '');
  const pack = (...f: string[]) => Buffer.from(['1', r.code, day, r.holder_name, ...f].join('\n'), 'utf8').toString('base64url');
  // The course's name goes along when the QR stays easy to read; otherwise the page points to the certificate itself.
  const full = pack(r.course_title_ar.trim()), payload = base.length + full.length + 90 < 330 ? full : pack();
  const sig = signRaw('sha256', Buffer.from(payload), { key: createPrivateKey(deps.cfg.certKeyPem), dsaEncoding: 'ieee-p1363' }).toString('base64url');
  return `${base}?k=${payload}.${sig}`;
}
export const publicKeyJwk = (pem: string) => createPublicKey(createPrivateKey(pem)).export({ format: 'jwk' });

export function certView(r: any) {
  return { code: r.code, serial: r.serial, holderName: r.holder_name, courseId: r.course_id, courseTitle: { ar: r.course_title_ar, en: r.course_title_en }, scorePct: r.score_pct, issuedAt: r.issued_at, status: r.status };
}

export async function myCertificates(c: Ctx) {
  const rows = await c.deps.db.all<any>('SELECT * FROM certificates WHERE user_id = ? ORDER BY issued_at DESC', [c.user!.id]);
  return { items: rows.map(certView) };
}

/** The design and where the name and QR go. No design uploaded → the app uses the bundled one. */
export async function templateFor(deps: Deps, courseId: string) {
  const t = (await deps.db.get<any>('SELECT * FROM cert_templates WHERE scope = ?', [courseId])) ?? (await deps.db.get<any>("SELECT * FROM cert_templates WHERE scope = 'default'"));
  return t ? { imageFile: t.image_file, layout: parse(t.layout, null) } : { imageFile: null, layout: null };
}

export async function certificateDetail(c: Ctx, code: string) {
  const r = await c.deps.db.get<any>('SELECT * FROM certificates WHERE code = ? AND user_id = ?', [code, c.user!.id]);
  if (!r) throw notFound('certificate_not_found');
  return { certificate: certView(r), template: await templateFor(c.deps, r.course_id), verifyUrl: await verifyLink(c.deps, r) };
}

/** Public lookup — only real issued records; no phone or email ever. */
export async function publicVerify(deps: Deps, code: string) {
  if (!/^[A-Z0-9]{6,16}$/.test(code)) return { status: 'not_found' as const };
  const r = await deps.db.get<any>('SELECT * FROM certificates WHERE code = ?', [code]);
  if (!r) return { status: 'not_found' as const };
  return { status: r.status as 'valid' | 'revoked', holderName: r.holder_name, courseTitle: { ar: r.course_title_ar, en: r.course_title_en }, serial: r.serial, issuedAt: r.issued_at, revokeReason: r.status === 'revoked' ? r.revoke_reason : null };
}

export async function revoke(c: Ctx, code: string, body: any) {
  const reason = v.optStr(body.reason, 'reason', 300) ?? 'ألغتها الإدارة';
  const r = await c.deps.db.run("UPDATE certificates SET status = 'revoked', revoke_reason = ?, updated_at = ? WHERE code = ? AND status = 'valid'", [reason, c.deps.clock.now(), code]);
  if (!r.changes) throw notFound('certificate_not_found');
  await c.deps.db.run(auditStmt(c, 'certificate.revoke', 'certificate', code, { reason }).sql, auditStmt(c, 'certificate.revoke', 'certificate', code, { reason }).params);
  return { ok: true };
}

/** Re-issue with corrected data: the old record is revoked, the new one references it; original score kept. */
export async function reissue(c: Ctx, code: string, body: any) {
  const old = await c.deps.db.get<any>('SELECT * FROM certificates WHERE code = ?', [code]);
  if (!old) throw notFound('certificate_not_found');
  const holder = body.holderName ? v.fullName(body.holderName) : old.holder_name;
  const reason = v.optStr(body.reason, 'reason', 300) ?? 'تصحيح الاسم';
  const now = c.deps.clock.now();
  const id = newId();
  const newCode = randomCode(10);
  await c.deps.db.batch([
    { sql: "UPDATE certificates SET status = 'revoked', revoke_reason = ?, attempt_id = NULL, updated_at = ? WHERE id = ?", params: [`أعيد إصدارها: ${reason}`, now, old.id] },
    { sql: `INSERT INTO certificates(id,code,serial,user_id,course_id,attempt_id,holder_name,course_title_ar,course_title_en,score_pct,original_score_pct,status,reissued_from,issued_at,created_by,updated_at)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,'valid',?,?,?,?)`,
      params: [id, newCode, old.serial + '-R' + randomCode(2, '0123456789'), old.user_id, old.course_id, old.attempt_id, holder, old.course_title_ar, old.course_title_en, old.score_pct, old.original_score_pct, old.id, now, c.admin!.id, now] },
    auditStmt(c, 'certificate.reissue', 'certificate', newCode, { from: code, reason, holder }),
  ]);
  await notifyUser(c.deps, old.user_id, 'certificate', 'تم تحديث شهادتك', 'أعيد إصدار شهادتك ببيانات محدثة', `certificate:${newCode}`, `reissue:${id}`);
  return { code: newCode };
}

export async function saveTemplate(c: Ctx, scope: string, body: any) {
  const layout = body.layout;
  if (!layout || typeof layout !== 'object') throw bad('layout_required');
  // Fractions of the picture: the name's box and the QR's square.
  const inside = (f: any, keys: string[]) => f && keys.every((k) => typeof f[k] === 'number' && f[k] >= 0 && f[k] <= 1);
  if (!inside(layout.name, ['x', 'y', 'w', 'h']) || layout.name.w < 0.05 || layout.name.h < 0.02) throw bad('layout_invalid', 'موضع الاسم غير صالح');
  if (!inside(layout.qr, ['x', 'y', 's']) || layout.qr.s < 0.03) throw bad('layout_invalid', 'موضع الباركود غير صالح');
  const imageFile = v.optStr(body.imageFile, 'imageFile', 64);
  await c.deps.db.batch([
    { sql: 'INSERT INTO cert_templates(scope,image_file,layout,updated_by,updated_at) VALUES (?,?,?,?,?) ON CONFLICT(scope) DO UPDATE SET image_file = excluded.image_file, layout = excluded.layout, updated_by = excluded.updated_by, updated_at = excluded.updated_at',
      params: [scope, imageFile, JSON.stringify(layout), c.admin!.id, c.deps.clock.now()] },
    auditStmt(c, 'certificate.template', 'cert_template', scope),
  ]);
  return { ok: true };
}
