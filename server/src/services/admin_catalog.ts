// Admin management of the learning catalog. Soft deletes protect history; every write is audited
// and bumps the catalog revision so students' cached catalogs refresh.
import { createWriteStream, mkdirSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { Ctx } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { bad, notFound } from '../lib/http.ts';
import { newId } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { audit, auditStmt, parse } from './audit.ts';
import { bumpCatalog, courseDetail, courseSummary } from './catalog.ts';
import { saveUpload } from './files.ts';
import { indexLesson } from './farouq.ts';
import { notifyUser } from './notify.ts';
import { attachVideo } from './uploads.ts';

const now = (c: Ctx) => c.deps.clock.now();
const bilingual = (b: any, k: string, max = 200, optionalEn = true) => ({ ar: v.str(b[`${k}Ar`], `${k}Ar`, { max }), en: optionalEn ? (v.optStr(b[`${k}En`], `${k}En`, max) ?? '') : v.str(b[`${k}En`], `${k}En`, { max }) });
const items = (x: any) => (Array.isArray(x) ? x.slice(0, 30).map((i: any) => (typeof i === 'string' ? { ar: i } : i)).map((i: any) => ({ ar: v.str(i.ar, 'item', { max: 300 }), en: v.optStr(i.en, 'item', 300) ?? '' })) : []);

// ── Categories & instructors ──
export async function listCategories(c: Ctx) {
  return c.deps.db.all(`SELECT id, name_ar AS nameAr, name_en AS nameEn, sort, hidden, deleted_at AS deletedAt,
    (SELECT COUNT(*) FROM courses WHERE category_id = categories.id AND deleted_at IS NULL) AS courses FROM categories ORDER BY deleted_at IS NOT NULL, sort, created_at`);
}
export async function saveCategory(c: Ctx, id: string | null, b: any) {
  const name = bilingual(b, 'name', 60);
  const hidden = v.bool(b.hidden) ? 1 : 0;
  if (id) {
    const r = await c.deps.db.run('UPDATE categories SET name_ar = ?, name_en = ?, hidden = ? WHERE id = ?', [name.ar, name.en, hidden, id]);
    if (!r.changes) throw notFound();
  } else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM categories');
    await c.deps.db.run('INSERT INTO categories(id,name_ar,name_en,sort,hidden,created_at) VALUES (?,?,?,?,?,?)', [id, name.ar, name.en, (max?.m ?? 0) + 1, hidden, now(c)]);
  }
  await audit(c, 'category.save', 'category', id, name);
  await bumpCatalog(c.deps);
  return { id };
}

export async function setDeleted(c: Ctx, table: 'categories' | 'instructors' | 'courses' | 'sections' | 'lessons' | 'attachments' | 'banners' | 'payment_methods' | 'tools', id: string, deleted: boolean) {
  const r = await c.deps.db.run(`UPDATE ${table} SET deleted_at = ? WHERE id = ?`, [deleted ? now(c) : null, id]);
  if (!r.changes) throw notFound();
  await audit(c, `${table}.${deleted ? 'delete' : 'restore'}`, table, id);
  await bumpCatalog(c.deps);
  return { ok: true };
}

/** Drag-and-drop ordering: ids in their new order. */
export async function reorder(c: Ctx, table: 'categories' | 'courses' | 'sections' | 'lessons' | 'banners' | 'payment_methods' | 'attachments' | 'tools', ids: unknown) {
  if (!Array.isArray(ids) || ids.length > 500) throw bad('ids_required');
  await c.deps.db.batch([...ids.map((id, i) => ({ sql: `UPDATE ${table} SET sort = ? WHERE id = ?`, params: [i + 1, String(id)] })), auditStmt(c, `${table}.reorder`, table, null, { ids })]);
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function listInstructors(c: Ctx) {
  return c.deps.db.all('SELECT id, name_ar AS nameAr, name_en AS nameEn, bio_ar AS bioAr, bio_en AS bioEn, photo_file AS photo, deleted_at AS deletedAt FROM instructors ORDER BY deleted_at IS NOT NULL, created_at');
}
export async function saveInstructor(c: Ctx, id: string | null, b: any) {
  const name = bilingual(b, 'name', 80);
  const bioAr = v.optStr(b.bioAr, 'bioAr', 2000) ?? '', bioEn = v.optStr(b.bioEn, 'bioEn', 2000) ?? '';
  const photo = v.optStr(b.photo, 'photo', 40);
  if (id) await c.deps.db.run('UPDATE instructors SET name_ar = ?, name_en = ?, bio_ar = ?, bio_en = ?, photo_file = ? WHERE id = ?', [name.ar, name.en, bioAr, bioEn, photo, id]);
  else { id = newId(); await c.deps.db.run('INSERT INTO instructors(id,name_ar,name_en,bio_ar,bio_en,photo_file,created_at) VALUES (?,?,?,?,?,?,?)', [id, name.ar, name.en, bioAr, bioEn, photo, now(c)]); }
  await audit(c, 'instructor.save', 'instructor', id);
  await bumpCatalog(c.deps);
  return { id };
}

// ── Courses ──
export async function listCourses(c: Ctx) {
  return c.deps.db.all(`SELECT c.id, c.title_ar AS titleAr, c.title_en AS titleEn, c.status, c.publish_at AS publishAt, c.cover_file AS cover, c.sort, c.deleted_at AS deletedAt,
      c.category_id AS categoryId, c.level, c.updated_at AS updatedAt,
      (SELECT COUNT(*) FROM lessons l WHERE l.course_id = c.id AND l.deleted_at IS NULL) AS lessons,
      (SELECT COUNT(*) FROM subscriptions s WHERE s.course_id = c.id AND s.ends_at > ?) AS activeSubs,
      (SELECT COUNT(DISTINCT user_id) FROM subscriptions s WHERE s.course_id = c.id) AS beneficiaries,
      (SELECT COUNT(*) FROM reviews r WHERE r.course_id = c.id) AS reviews, (SELECT ROUND(AVG(stars), 1) FROM reviews r WHERE r.course_id = c.id AND r.status = 'visible') AS rating
    FROM courses c ORDER BY c.deleted_at IS NOT NULL, c.sort, c.created_at`, [now(c)]);
}

export async function getCourse(c: Ctx, id: string) {
  const co = await c.deps.db.get<any>('SELECT * FROM courses WHERE id = ?', [id]);
  if (!co) throw notFound();
  const prices = await c.deps.db.all('SELECT currency, price_minor AS price, compare_minor AS compare, renew_minor AS renew FROM course_prices WHERE course_id = ?', [id]);
  const sections = await c.deps.db.all<any>('SELECT id, title_ar AS titleAr, title_en AS titleEn, sort, deleted_at AS deletedAt FROM sections WHERE course_id = ? ORDER BY sort, created_at', [id]);
  const lessons = await c.deps.db.all<any>(`SELECT id, section_id AS sectionId, title_ar AS titleAr, title_en AS titleEn, description_ar AS descriptionAr, description_en AS descriptionEn,
     duration_sec AS durationSec, thumb_file AS thumb, video_kind AS videoKind, video_ref AS videoRef, video_version AS videoVersion, is_required AS isRequired, sort, deleted_at AS deletedAt,
     short_ar AS shortAr, short_en AS shortEn, transcript, length(transcript) AS transcriptChars, analysis_status AS analysis, analysis_note AS analysisNote, farouq_on AS farouqOn, light_status AS lightStatus, (SELECT json_group_array(tool_id) FROM lesson_tools t WHERE t.lesson_id = lessons.id) AS tools, length(auto_transcript) AS learnedChars,
     (SELECT COUNT(*) FROM progress p WHERE p.lesson_id = lessons.id) AS learners
     FROM lessons WHERE course_id = ? ORDER BY sort, created_at`, [id]);
  const atts = await c.deps.db.all<any>('SELECT a.id, a.lesson_id AS lessonId, a.title, a.allow_download AS allowDownload, a.deleted_at AS deletedAt, f.mime, f.size FROM attachments a JOIN files f ON f.id = a.file_id WHERE a.lesson_id IN (SELECT id FROM lessons WHERE course_id = ?) ORDER BY a.sort', [id]);
  const adj = await c.deps.db.all('SELECT id, delta, reason, import_ref AS importRef, created_by AS createdBy, created_at AS createdAt FROM beneficiary_adjustments WHERE course_id = ? ORDER BY created_at DESC', [id]);
  return {
    id: co.id, titleAr: co.title_ar, titleEn: co.title_en, summaryAr: co.summary_ar, summaryEn: co.summary_en, cardAr: co.card_ar, cardEn: co.card_en, displayCurrency: co.display_currency, outcomes: parse(co.outcomes, []), features: parse(co.features, []),
    level: co.level, cover: co.cover_file, icon: co.icon, status: co.status, publishAt: co.publish_at, categoryId: co.category_id, instructorId: co.instructor_id,
    durationDays: co.duration_days, deletedAt: co.deleted_at, prices, sections: sections.map((s) => ({ ...s, lessons: lessons.filter((l) => l.sectionId === s.id).map((l) => ({ ...l, tools: parse(l.tools, []), attachments: atts.filter((a) => a.lessonId === l.id) })) })),
    beneficiaryAdjustments: adj, beneficiaries: (await courseSummary(c.deps, co)).beneficiaries,
  };
}

export async function saveCourse(c: Ctx, id: string | null, b: any) {
  const title = bilingual(b, 'title', 120);
  const fields = [
    title.ar, title.en, v.optStr(b.summaryAr, 'summaryAr', 4000) ?? '', v.optStr(b.summaryEn, 'summaryEn', 4000) ?? '',
    JSON.stringify(items(b.outcomes)), JSON.stringify(items(b.features)),
    v.oneOf(b.level, 'level', ['beginner', 'intermediate', 'advanced'] as const, 'beginner'),
    v.optStr(b.categoryId, 'categoryId', 40), v.optStr(b.instructorId, 'instructorId', 40), v.optStr(b.cover, 'cover', 40), v.optStr(b.icon, 'icon', 40),
    b.durationDays ? v.int(b.durationDays, 'durationDays', { min: 1, max: 3650 }) : null,
    v.optStr(b.cardAr, 'cardAr', 160) ?? '', v.optStr(b.cardEn, 'cardEn', 160) ?? '',
  ];
  const t = now(c);
  if (id) {
    const r = await c.deps.db.run('UPDATE courses SET title_ar=?, title_en=?, summary_ar=?, summary_en=?, outcomes=?, features=?, level=?, category_id=?, instructor_id=?, cover_file=?, icon=?, duration_days=?, card_ar=?, card_en=?, updated_at=? WHERE id = ?', [...fields, t, id]);
    if (!r.changes) throw notFound();
  } else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM courses');
    await c.deps.db.run('INSERT INTO courses(id,title_ar,title_en,summary_ar,summary_en,outcomes,features,level,category_id,instructor_id,cover_file,icon,duration_days,card_ar,card_en,sort,status,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [id, ...fields, (max?.m ?? 0) + 1, 'draft', t, t]);
  }
  await audit(c, 'course.save', 'course', id, { title });
  await bumpCatalog(c.deps);
  return { id };
}

export async function setPrices(c: Ctx, id: string, b: any) {
  if (!Array.isArray(b.prices)) throw bad('prices_required');
  const stmts: Stmt[] = [{ sql: 'DELETE FROM course_prices WHERE course_id = ?', params: [id] }];
  for (const p of b.prices) {
    const currency = v.oneOf(p.currency, 'currency', v.CURRENCIES);
    const price = v.int(p.price, 'price', { min: 0 }), renew = v.int(p.renew ?? p.price, 'renew', { min: 0 });
    const compare = p.compare ? v.int(p.compare, 'compare', { min: 0 }) : null;
    if (compare !== null && compare < price) throw bad('compare_lower', 'السعر قبل الخصم يجب أن يكون أكبر من السعر النهائي');
    stmts.push({ sql: 'INSERT INTO course_prices(course_id,currency,price_minor,compare_minor,renew_minor) VALUES (?,?,?,?,?)', params: [id, currency, price, compare, renew] });
  }
  if (b.displayCurrency !== undefined) {
    const cur = b.displayCurrency ? v.oneOf(b.displayCurrency, 'displayCurrency', v.CURRENCIES) : null;
    if (cur && !b.prices.some((p: any) => p.currency === cur)) throw bad('display_currency_no_price', 'اكتب سعرًا للعملة التي اخترت ظهورها');
    stmts.push({ sql: 'UPDATE courses SET display_currency = ? WHERE id = ?', params: [cur, id] });
  }
  stmts.push(auditStmt(c, 'course.prices', 'course', id, b.prices));
  await c.deps.db.batch(stmts);
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function setStatus(c: Ctx, id: string, b: any) {
  const status = v.oneOf(b.status, 'status', ['draft', 'published', 'hidden', 'archived'] as const);
  const publishAt = b.publishAt ? v.int(b.publishAt, 'publishAt') : null;
  if (status === 'published') {
    const prices = await c.deps.db.get<{ n: number }>('SELECT COUNT(*) n FROM course_prices WHERE course_id = ?', [id]);
    if (!prices?.n) throw bad('no_prices', 'حدد سعر الدورة بعملة واحدة على الأقل قبل النشر');
  }
  const r = await c.deps.db.run('UPDATE courses SET status = ?, publish_at = ?, updated_at = ? WHERE id = ?', [publishAt ? 'draft' : status, publishAt, now(c), id]);
  if (!r.changes) throw notFound();
  await audit(c, 'course.status', 'course', id, { status, publishAt });
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function adjustBeneficiaries(c: Ctx, id: string, b: any) {
  const delta = v.int(b.delta, 'delta', { min: -100000, max: 100000 });
  const reason = v.str(b.reason, 'reason', { min: 3, max: 300 });
  const importRef = v.optStr(b.importRef, 'importRef', 80);
  try {
    await c.deps.db.batch([
      { sql: 'INSERT INTO beneficiary_adjustments(id,course_id,delta,reason,import_ref,created_by,created_at) VALUES (?,?,?,?,?,?,?)', params: [newId(), id, delta, reason, importRef, c.admin!.id, now(c)] },
      auditStmt(c, 'course.beneficiaries', 'course', id, { delta, reason, importRef }),
    ]);
  } catch (e) {
    if (String(e).includes('UNIQUE')) throw bad('import_duplicate', 'تم استيراد هذه الدفعة مسبقًا');
    throw e;
  }
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function preview(c: Ctx, id: string) { return courseDetail(c, id, true); }

// ── Sections & lessons ──
export async function saveSection(c: Ctx, courseId: string, id: string | null, b: any) {
  const title = bilingual(b, 'title', 160);
  if (id) await c.deps.db.run('UPDATE sections SET title_ar = ?, title_en = ? WHERE id = ? AND course_id = ?', [title.ar, title.en, id, courseId]);
  else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM sections WHERE course_id = ?', [courseId]);
    await c.deps.db.run('INSERT INTO sections(id,course_id,title_ar,title_en,sort,created_at) VALUES (?,?,?,?,?,?)', [id, courseId, title.ar, title.en, (max?.m ?? 0) + 1, now(c)]);
  }
  await audit(c, 'section.save', 'section', id);
  await bumpCatalog(c.deps);
  return { id };
}

export async function saveLesson(c: Ctx, courseId: string, id: string | null, b: any) {
  const title = bilingual(b, 'title', 160);
  const sectionId = v.str(b.sectionId, 'sectionId', { max: 40 });
  if (!(await c.deps.db.get('SELECT 1 FROM sections WHERE id = ? AND course_id = ?', [sectionId, courseId]))) throw bad('section_invalid');
  const descAr = v.optStr(b.descriptionAr, 'descriptionAr', 4000) ?? '', descEn = v.optStr(b.descriptionEn, 'descriptionEn', 4000) ?? '';
  const shortAr = v.optStr(b.shortAr, 'shortAr', 200) ?? '', shortEn = v.optStr(b.shortEn, 'shortEn', 200) ?? '';
  const duration = b.durationSec ? v.int(b.durationSec, 'durationSec', { min: 0, max: 6 * 3600 }) : 0;
  const thumb = v.optStr(b.thumb, 'thumb', 40);
  const required = v.bool(b.isRequired, true) ? 1 : 0;
  const t = now(c);
  if (id) {
    const r = await c.deps.db.run('UPDATE lessons SET section_id=?, title_ar=?, title_en=?, short_ar=?, short_en=?, description_ar=?, description_en=?, duration_sec=CASE WHEN ? > 0 THEN ? ELSE duration_sec END, thumb_file=?, is_required=?, updated_at=? WHERE id = ? AND course_id = ?',
      [sectionId, title.ar, title.en, shortAr, shortEn, descAr, descEn, duration, duration, thumb, required, t, id, courseId]);
    if (!r.changes) throw notFound();
  } else {
    id = newId();
    const max = await c.deps.db.get<{ m: number }>('SELECT COALESCE(MAX(sort),0) m FROM lessons WHERE section_id = ?', [sectionId]);
    await c.deps.db.run('INSERT INTO lessons(id,course_id,section_id,title_ar,title_en,short_ar,short_en,description_ar,description_en,duration_sec,thumb_file,is_required,sort,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [id, courseId, sectionId, title.ar, title.en, shortAr, shortEn, descAr, descEn, duration, thumb, required, (max?.m ?? 0) + 1, t, t]);
  }
  if (b.transcript !== undefined) {
    const transcript = v.optStr(b.transcript, 'transcript', 200_000) ?? '';
    await c.deps.db.run('UPDATE lessons SET transcript = ? WHERE id = ?', [transcript, id]);
  }
  const l = await c.deps.db.get<any>('SELECT * FROM lessons WHERE id = ?', [id]);
  const indexed = await indexLesson(c.deps, l);
  await audit(c, 'lesson.save', 'lesson', id, { title, indexed });
  await bumpCatalog(c.deps);
  return { id, indexedSegments: indexed };
}

/** Impact of replacing a video, shown before the admin confirms. */
export async function videoImpact(c: Ctx, lessonId: string) {
  const r = await c.deps.db.get<any>('SELECT COUNT(*) learners, SUM(CASE WHEN completed_at IS NOT NULL THEN 1 ELSE 0 END) completed FROM progress WHERE lesson_id = ?', [lessonId]);
  return { learners: r.learners ?? 0, completed: r.completed ?? 0 };
}

/** One-request upload (small files and older app versions); large ones use uploads.ts. */
export async function uploadVideo(c: Ctx, lessonId: string, storageRoot: string) {
  if (!(await c.deps.db.get('SELECT 1 FROM lessons WHERE id = ?', [lessonId]))) throw notFound();
  if (!c.req.body) throw bad('file_required');
  const tmp = join(storageRoot, 'video', 'incoming', `${newId()}.part`);
  mkdirSync(dirname(tmp), { recursive: true });
  let size = 0;
  const max = c.deps.cfg.uploadMaxVideo;
  const counter = new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, ctl) { size += chunk.length; if (size > max) ctl.error(new Error('too_large')); ctl.enqueue(chunk); },
  });
  try {
    await pipeline(Readable.fromWeb(c.req.body.pipeThrough(counter) as any), createWriteStream(tmp));
  } catch (e) {
    rmSync(tmp, { force: true });
    if (String(e).includes('too_large')) throw bad('file_too_large', `حجم الفيديو أكبر من المسموح (${Math.round(max / 1048576)} ميجابايت)`);
    throw e;
  }
  return attachVideo(c, lessonId, tmp, storageRoot, { reset: c.url.searchParams.get('resetProgress') === '1', duration: Number(c.url.searchParams.get('durationSec') ?? '0') || 0 });
}

/** Asks for a fresh reading of the video (after a failure, or to replace a poor result). */
export async function analyseAgain(c: Ctx, lessonId: string) {
  const r = await c.deps.db.run("UPDATE lessons SET analysis_status = 'queued', analysis_note = NULL, farouq_on = 1 WHERE id = ? AND video_kind != 'none' AND analysis_status != 'running'", [lessonId]);
  return { ok: r.changes > 0 };
}

/** Farouq may listen to a video or stay out of it; turning him off also removes what he had kept from it. */
export async function setFarouq(c: Ctx, lessonId: string, on: boolean) {
  const r = await c.deps.db.run(`UPDATE lessons SET farouq_on = ?, analysis_status = CASE WHEN ? = 1 AND video_kind != 'none' THEN 'queued' ELSE 'none' END, analysis_note = NULL, auto_transcript = '' WHERE id = ? AND farouq_on != ?`, [on ? 1 : 0, on ? 1 : 0, lessonId, on ? 1 : 0]);
  if (r.changes) await indexLesson(c.deps, (await c.deps.db.get<any>('SELECT * FROM lessons WHERE id = ?', [lessonId]))!);
  await audit(c, 'lesson.farouq', 'lesson', lessonId, { on });
  return { ok: true };
}

/** What Farouq stored from the video, for the administration to read. */
export async function lessonKnowledge(c: Ctx, lessonId: string) {
  const l = await c.deps.db.get<any>('SELECT title_ar AS title, auto_transcript AS text, transcript AS notes, analysis_status AS status, farouq_on AS farouqOn FROM lessons WHERE id = ?', [lessonId]);
  if (!l) throw notFound();
  return { ...l, farouqOn: !!l.farouqOn };
}

/** Tools offered under a lesson. */
export async function setLessonTools(c: Ctx, lessonId: string, ids: unknown) {
  if (!Array.isArray(ids) || ids.length > 20) throw bad('ids_required');
  await c.deps.db.batch([{ sql: 'DELETE FROM lesson_tools WHERE lesson_id = ?', params: [lessonId] },
    ...[...new Set(ids.map(String))].map((id, i) => ({ sql: 'INSERT INTO lesson_tools(lesson_id,tool_id,sort) SELECT ?, id, ? FROM tools WHERE id = ?', params: [lessonId, i, id] })),
    auditStmt(c, 'lesson.tools', 'lesson', lessonId, { ids })]);
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function setVideoUrl(c: Ctx, lessonId: string, b: any) {
  const url = v.str(b.url, 'url', { max: 1000 });
  if (!/^https:\/\//.test(url)) throw bad('url_https', 'يجب أن يبدأ الرابط بـ https://');
  const reset = v.bool(b.resetProgress);
  await c.deps.db.batch([
    { sql: "UPDATE lessons SET video_kind = 'url', video_ref = ?, video_version = video_version + ?, light_ref = NULL, light_status = 'none', auto_transcript = '', analysis_status = CASE farouq_on WHEN 1 THEN 'queued' ELSE 'none' END, analysis_note = NULL, updated_at = ? WHERE id = ?", params: [url, reset ? 1 : 0, now(c), lessonId] },
    auditStmt(c, 'lesson.video_url', 'lesson', lessonId, { resetProgress: reset }),
  ]);
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function addAttachment(c: Ctx, lessonId: string) {
  const title = v.str(c.url.searchParams.get('title'), 'title', { max: 160 });
  const allow = c.url.searchParams.get('download') === '1' ? 1 : 0;
  const f = await saveUpload(c, { kind: 'attachment', images: true, docs: true, ownerType: 'lesson', ownerId: lessonId });
  const id = newId();
  await c.deps.db.batch([
    { sql: 'INSERT INTO attachments(id,lesson_id,title,file_id,allow_download,created_at) VALUES (?,?,?,?,?,?)', params: [id, lessonId, title, f.id, allow, now(c)] },
    auditStmt(c, 'attachment.add', 'lesson', lessonId, { id, title }),
  ]);
  await bumpCatalog(c.deps);
  return { id };
}

export async function setAttachmentDownload(c: Ctx, id: string, allow: boolean) {
  await c.deps.db.run('UPDATE attachments SET allow_download = ? WHERE id = ?', [allow ? 1 : 0, id]);
  await audit(c, 'attachment.download', 'attachment', id, { allow });
  await bumpCatalog(c.deps);
  return { ok: true };
}

export async function uploadImage(c: Ctx, kind: 'cover' | 'thumb' | 'banner' | 'farouq' | 'instructor' | 'cert_template' | 'brand' | 'notification') {
  const f = await saveUpload(c, { kind, images: true, isPublic: true });
  return { fileId: f.id };
}

// ── Reviews ──
export async function listReviews(c: Ctx, courseId: string | null) {
  return c.deps.db.all('SELECT r.id, r.course_id AS courseId, co.title_ar AS course, r.stars, r.body, r.reply, r.status, r.created_at AS createdAt, u.full_name AS name, u.public_id AS publicId FROM reviews r JOIN users u ON u.id = r.user_id JOIN courses co ON co.id = r.course_id WHERE (? IS NULL OR r.course_id = ?) ORDER BY r.created_at DESC LIMIT 300', [courseId, courseId]);
}
export async function moderateReview(c: Ctx, id: string, b: any) {
  const status = b.status ? v.oneOf(b.status, 'status', ['visible', 'hidden'] as const) : null;
  const reply = b.reply !== undefined ? v.optStr(b.reply, 'reply', 1000) : undefined;
  const stars = b.stars !== undefined ? v.int(b.stars, 'stars', { min: 1, max: 5 }) : null;
  const text = b.body !== undefined ? v.optStr(b.body, 'body', 1500) ?? '' : null;
  if (!(await c.deps.db.get('SELECT 1 FROM reviews WHERE id = ?', [id]))) throw notFound();
  if (stars !== null || text !== null) await c.deps.db.run('UPDATE reviews SET stars = COALESCE(?, stars), body = COALESCE(?, body), updated_at = ? WHERE id = ?', [stars, text, now(c), id]);
  if (status) await c.deps.db.run('UPDATE reviews SET status = ?, updated_at = ? WHERE id = ?', [status, now(c), id]);
  if (reply !== undefined) await c.deps.db.run('UPDATE reviews SET reply = ?, replied_by = ?, updated_at = ? WHERE id = ?', [reply, c.admin!.id, now(c), id]);
  if (reply) {
    const r = await c.deps.db.get<any>('SELECT r.user_id, r.course_id, c.title_ar FROM reviews r JOIN courses c ON c.id = r.course_id WHERE r.id = ?', [id]);
    if (r) await notifyUser(c.deps, r.user_id, 'review', 'رد على تقييمك', `«${r.title_ar}»: ${reply.slice(0, 120)}`, `course_details:${r.course_id}`);
  }
  await audit(c, 'review.moderate', 'review', id, { status, reply, stars, text });
  await bumpCatalog(c.deps);
  return { ok: true };
}

/** Removes a review for good; the student may write a new one. */
export async function deleteReview(c: Ctx, id: string) {
  const r = await c.deps.db.get<any>('SELECT course_id, user_id, stars, body FROM reviews WHERE id = ?', [id]);
  if (!r) throw notFound();
  await c.deps.db.batch([{ sql: 'DELETE FROM reviews WHERE id = ?', params: [id] }, auditStmt(c, 'review.delete', 'review', id, r)]);
  await bumpCatalog(c.deps);
  return { ok: true };
}
