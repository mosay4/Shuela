// Student account: profile, name rules before/after first certificate, avatar, language, reviews.
import type { Ctx } from '../context.ts';
import { bad, conflict, forbidden } from '../lib/http.ts';
import { newId } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { audit, auditStmt } from './audit.ts';
import { saveUpload } from './files.ts';
import { notifyAdmins } from './notify.ts';
import { bumpCatalog } from './catalog.ts';

export async function updateMe(c: Ctx, b: any) {
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE id = ?', [c.user!.id]);
  const sets: string[] = [], params: any[] = [];
  if (b.fullName !== undefined) {
    if (u.name_locked) throw forbidden('name_locked', 'تم إصدار شهادة باسمك. لتصحيح الاسم أرسل طلبًا للإدارة');
    sets.push('full_name = ?'); params.push(v.fullName(b.fullName));
  }
  if (b.whatsapp !== undefined) { sets.push('whatsapp = ?'); params.push(v.phone(b.whatsapp)); }
  if (b.countryCode !== undefined) { sets.push('country_code = ?'); params.push(v.str(b.countryCode, 'countryCode', { max: 6 })); }
  if (b.lang !== undefined) { sets.push('lang = ?'); params.push(v.oneOf(b.lang, 'lang', ['ar', 'en'] as const)); }
  if (b.confirmName === true) { sets.push('name_confirmed_at = COALESCE(name_confirmed_at, ?)'); params.push(c.deps.clock.now()); }
  if (!sets.length) return { ok: true };
  await c.deps.db.batch([{ sql: `UPDATE users SET ${sets.join(', ')} WHERE id = ?`, params: [...params, c.user!.id] }, auditStmt(c, 'me.update', 'user', c.user!.id, Object.keys(b))]);
  return { ok: true };
}

export async function uploadAvatar(c: Ctx) {
  const f = await saveUpload(c, { kind: 'avatar', images: true, ownerType: 'user', ownerId: c.user!.id });
  await c.deps.db.run('UPDATE users SET avatar_file = ? WHERE id = ?', [f.id, c.user!.id]);
  return { avatar: f.id };
}

export async function requestNameChange(c: Ctx, b: any) {
  const u = await c.deps.db.get<any>('SELECT full_name, name_locked FROM users WHERE id = ?', [c.user!.id]);
  if (!u.name_locked) throw bad('name_editable', 'يمكنك تعديل اسمك مباشرة من الملف الشخصي');
  const newName = v.fullName(b.newName);
  if (await c.deps.db.get("SELECT 1 FROM name_requests WHERE user_id = ? AND status = 'pending'", [c.user!.id])) throw conflict('request_pending', 'لديك طلب قيد المراجعة');
  const id = newId();
  await c.deps.db.run('INSERT INTO name_requests(id,user_id,old_name,new_name,reason,created_at) VALUES (?,?,?,?,?,?)', [id, c.user!.id, u.full_name, newName, v.optStr(b.reason, 'reason', 300), c.deps.clock.now()]);
  await audit(c, 'name.request', 'user', c.user!.id, { newName });
  await notifyAdmins(c.deps, 'name_request', 'طلب تصحيح اسم', `${u.full_name} → ${newName}`, `requests/name/${id}`);
  return { ok: true };
}

/** Only students who have (or had) a subscription can review; one review per course, editable. */
export async function writeReview(c: Ctx, courseId: string, b: any) {
  if (!(await c.deps.db.get('SELECT 1 FROM subscriptions WHERE user_id = ? AND course_id = ?', [c.user!.id, courseId]))) throw forbidden('review_not_allowed', 'يمكن للمشتركين فقط كتابة مراجعة');
  const stars = v.int(b.stars, 'stars', { min: 1, max: 5 });
  const body = v.optStr(b.body, 'body', 1500) ?? '';
  const t = c.deps.clock.now();
  const before = await c.deps.db.get('SELECT 1 FROM reviews WHERE course_id = ? AND user_id = ?', [courseId, c.user!.id]);
  await c.deps.db.run(`INSERT INTO reviews(id,course_id,user_id,stars,body,created_at,updated_at) VALUES (?,?,?,?,?,?,?)
    ON CONFLICT(course_id,user_id) DO UPDATE SET stars = excluded.stars, body = excluded.body, updated_at = excluded.updated_at`, [newId(), courseId, c.user!.id, stars, body, t, t]);
  await bumpCatalog(c.deps);
  if (!before) {
    const co = await c.deps.db.get<any>('SELECT title_ar FROM courses WHERE id = ?', [courseId]);
    await notifyAdmins(c.deps, 'review', `تقييم جديد ${'★'.repeat(stars)}`, `${c.user!.fullName} — ${co?.title_ar ?? ''}${body ? `: ${body.slice(0, 80)}` : ''}`, `courses/${courseId}/reviews`);
  }
  return { ok: true };
}
