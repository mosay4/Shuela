// Certificates: one per passing attempt (UNIQUE attempt_id), random non-sequential verification code,
// admin re-issue / revoke with reason and preserved original score, public verification page.
import type { Ctx, Deps } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { bad, notFound } from '../lib/http.ts';
import { newId, randomCode } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { auditStmt, parse } from './audit.ts';
import { notifyUser } from './notify.ts';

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

export function certView(r: any) {
  return { code: r.code, serial: r.serial, holderName: r.holder_name, courseId: r.course_id, courseTitle: { ar: r.course_title_ar, en: r.course_title_en }, scorePct: r.score_pct, issuedAt: r.issued_at, status: r.status };
}

export async function myCertificates(c: Ctx) {
  const rows = await c.deps.db.all<any>('SELECT * FROM certificates WHERE user_id = ? ORDER BY issued_at DESC', [c.user!.id]);
  return { items: rows.map(certView) };
}

/** Template + layout used by the app's PDF renderer (Arabic font embedded on device). */
export async function templateFor(deps: Deps, courseId: string) {
  const t = (await deps.db.get<any>('SELECT * FROM cert_templates WHERE scope = ?', [courseId])) ?? (await deps.db.get<any>("SELECT * FROM cert_templates WHERE scope = 'default'"));
  return t ? { imageFile: t.image_file, layout: parse(t.layout, null) } : { imageFile: null, layout: null };
}

export async function certificateDetail(c: Ctx, code: string) {
  const r = await c.deps.db.get<any>('SELECT * FROM certificates WHERE code = ? AND user_id = ?', [code, c.user!.id]);
  if (!r) throw notFound('certificate_not_found');
  return { certificate: certView(r), template: await templateFor(c.deps, r.course_id), verifyUrl: `${c.deps.cfg.publicBaseUrl}/verify/${r.code}` };
}

/** Public lookup — only real issued records; no phone or email ever. */
export async function publicVerify(deps: Deps, code: string) {
  if (!/^[A-Z0-9]{6,16}$/.test(code)) return { status: 'not_found' as const };
  const r = await deps.db.get<any>('SELECT * FROM certificates WHERE code = ?', [code]);
  if (!r) return { status: 'not_found' as const };
  return { status: r.status as 'valid' | 'revoked', holderName: r.holder_name, courseTitle: { ar: r.course_title_ar, en: r.course_title_en }, serial: r.serial, issuedAt: r.issued_at, revokeReason: r.status === 'revoked' ? r.revoke_reason : null };
}

export async function revoke(c: Ctx, code: string, body: any) {
  const reason = v.str(body.reason, 'reason', { min: 3, max: 300 });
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
  const reason = v.str(body.reason, 'reason', { min: 3, max: 300 });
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
  for (const k of ['name', 'course', 'score', 'code', 'date', 'qr']) {
    const f = layout[k];
    if (!f || typeof f.x !== 'number' || typeof f.y !== 'number' || f.x < 0 || f.x > 1 || f.y < 0 || f.y > 1) throw bad('layout_invalid', `موضع الحقل ${k} غير صالح`);
  }
  const imageFile = v.optStr(body.imageFile, 'imageFile', 64);
  await c.deps.db.batch([
    { sql: 'INSERT INTO cert_templates(scope,image_file,layout,updated_by,updated_at) VALUES (?,?,?,?,?) ON CONFLICT(scope) DO UPDATE SET image_file = excluded.image_file, layout = excluded.layout, updated_by = excluded.updated_by, updated_at = excluded.updated_at',
      params: [scope, imageFile, JSON.stringify(layout), c.admin!.id, c.deps.clock.now()] },
    auditStmt(c, 'certificate.template', 'cert_template', scope),
  ]);
  return { ok: true };
}
