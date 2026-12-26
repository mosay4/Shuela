// Student-facing catalog. The public catalog is computed once per revision and served with an
// ETag (thousands of students → mostly 304s). Personal data comes from separate, uncached endpoints.
import type { Ctx, Deps } from '../context.ts';
import { forbidden, notFound } from '../lib/http.ts';
import { makeSignedToken, readSignedToken } from '../lib/crypto.ts';
import { nameComplete } from '../lib/validate.ts';
import { parse } from './audit.ts';
import { publishedConfig, rules, loadCatalog } from './config.ts';
import { subscriptionState, subscriptionsForUser, DAY } from './entitlement.ts';
import { examState } from './exam.ts';
import { farouqPhoto, farouqPopup } from './farouq.ts';
import { serveFile } from './files.ts';
import { signal } from './live.ts';
import { homeTools, toolCards } from './tools.ts';

export async function catalogRev(deps: Deps) {
  return (await deps.db.get<{ value: number }>("SELECT value FROM counters WHERE name = 'catalog_rev'"))?.value ?? 0;
}

export async function bumpCatalog(deps: Deps) {
  await deps.db.run("INSERT INTO counters(name,value) VALUES ('catalog_rev',1) ON CONFLICT(name) DO UPDATE SET value = value + 1");
  signal(deps, 'catalog');
}

const cache = new Map<string, { at: number; etag: string; body: any }>();
export function clearCatalogCache() { cache.clear(); }

async function beneficiaries(deps: Deps, courseId: string, adjust: number) {
  const r = await deps.db.get<{ n: number }>('SELECT COUNT(DISTINCT user_id) n FROM subscriptions WHERE course_id = ?', [courseId]);
  const a = await deps.db.get<{ n: number }>('SELECT COALESCE(SUM(delta),0) n FROM beneficiary_adjustments WHERE course_id = ?', [courseId]);
  return Math.max(0, (r?.n ?? 0) + (a?.n ?? 0) + adjust);
}

export async function courseSummary(deps: Deps, c: any) {
  const stats = await deps.db.get<any>(
    `SELECT COUNT(*) AS lessons, COALESCE(SUM(l.duration_sec),0) AS secs FROM lessons l JOIN sections s ON s.id = l.section_id
     WHERE l.course_id = ? AND l.deleted_at IS NULL AND s.deleted_at IS NULL`, [c.id]);
  const prices = await deps.db.all<any>('SELECT currency, price_minor, compare_minor, renew_minor FROM course_prices WHERE course_id = ?', [c.id]);
  const inst = c.instructor_id ? await deps.db.get<any>('SELECT name_ar, name_en, photo_file FROM instructors WHERE id = ?', [c.instructor_id]) : null;
  const rating = await deps.db.get<any>("SELECT AVG(stars) avg, COUNT(*) n FROM reviews WHERE course_id = ? AND status = 'visible'", [c.id]);
  return {
    id: c.id, categoryId: c.category_id, title: { ar: c.title_ar, en: c.title_en }, summary: { ar: c.summary_ar, en: c.summary_en }, card: { ar: c.card_ar, en: c.card_en }, displayCurrency: c.display_currency,
    level: c.level, cover: c.cover_file, icon: c.icon,
    instructor: inst ? { name: { ar: inst.name_ar, en: inst.name_en }, photo: inst.photo_file } : null,
    lessons: stats.lessons, totalSec: stats.secs,
    beneficiaries: await beneficiaries(deps, c.id, c.beneficiaries_adjust),
    prices: Object.fromEntries(prices.map((p) => [p.currency, { price: p.price_minor, compare: p.compare_minor, renew: p.renew_minor,
      discountPct: p.compare_minor && p.compare_minor > p.price_minor ? Math.round(((p.compare_minor - p.price_minor) / p.compare_minor) * 100) : 0 }])),
    rating: { avg: rating.avg ? Math.round(rating.avg * 10) / 10 : null, count: rating.n },
  };
}

/** Public catalog: config, categories, courses, banners. ETag-able, identical for every student. */
export async function catalog(c: Ctx) {
  const rev = await catalogRev(c.deps);
  const cfg = await publishedConfig(c.deps);
  const r = await rules(c.deps);
  const ttl = r['beneficiaries.refreshMinutes'] * 60_000;
  const key = `${rev}:${cfg.version}`;
  const now = c.deps.clock.now();
  let hit = cache.get('catalog');
  if (!hit || hit.etag.split('|')[0] !== key || now - hit.at > ttl) {
    const courses = await c.deps.db.all<any>("SELECT * FROM courses WHERE status = 'published' AND deleted_at IS NULL ORDER BY sort, created_at");
    const cats = await c.deps.db.all<any>('SELECT id, name_ar, name_en FROM categories WHERE hidden = 0 AND deleted_at IS NULL ORDER BY sort, created_at');
    const banners = await c.deps.db.all<any>('SELECT id, image_file, title, target, duration_ms, aspect FROM banners WHERE active = 1 AND deleted_at IS NULL ORDER BY sort');
    const summaries = [];
    for (const co of courses) summaries.push(await courseSummary(c.deps, co));
    const body = {
      configVersion: cfg.version, config: cfg.doc, rules: r, farouqPhoto: await farouqPhoto(c.deps), farouqPopup: await farouqPopup(c.deps),
      categories: cats.map((x) => ({ id: x.id, name: { ar: x.name_ar, en: x.name_en } })),
      courses: summaries, tools: await toolCards(c.deps),
      banners: banners.map((b) => ({ id: b.id, image: b.image_file, title: b.title, target: b.target, durationMs: b.duration_ms, aspect: b.aspect })),
      serverTime: now,
    };
    hit = { at: now, etag: `${key}|${now}`, body };
    cache.set('catalog', hit);
  }
  const etag = `"c-${hit.etag.replace('|', '-')}"`;
  return { etag, body: { ...hit.body, serverTime: now } };
}

/** Personal home data — never cached publicly. */
export async function meHome(c: Ctx) {
  const uid = c.user!.id;
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE id = ?', [uid]);
  const subs = await subscriptionsForUser(c.deps, uid);
  const pending = await c.deps.db.all<any>("SELECT id, course_id AS courseId, status, number FROM orders WHERE user_id = ? AND status IN ('awaiting_receipt','pending_review','reupload_requested') AND updated_at > ? ORDER BY updated_at DESC",
    [uid, c.deps.clock.now() - 30 * DAY]);
  // A refused payment: shown on the home page while it is the last word on that course.
  const rejected = await c.deps.db.all<any>(`SELECT o.id, o.course_id AS courseId, o.number, o.decision_reason AS reason, o.updated_at AS at FROM orders o WHERE o.user_id = ? AND o.status = 'rejected' AND o.updated_at > ?
    AND NOT EXISTS (SELECT 1 FROM orders x WHERE x.user_id = o.user_id AND x.course_id = o.course_id AND x.number > o.number AND x.status != 'cancelled')
    AND NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = o.user_id AND s.course_id = o.course_id AND s.updated_at > o.updated_at) ORDER BY o.updated_at DESC`, [uid, c.deps.clock.now() - 14 * DAY]);
  const last = await c.deps.db.all<any>('SELECT course_id AS courseId, lesson_id AS lessonId, position, updated_at AS updatedAt FROM last_watch WHERE user_id = ? ORDER BY updated_at DESC', [uid]);
  const fills: Record<string, number> = {};
  const thr = (await rules(c.deps))['completion.thresholdPct'] / 100;
  for (const s of subs) {
    const row = await c.deps.db.get<any>(
      `SELECT COUNT(*) total, SUM(CASE WHEN p.watched_sec >= l.duration_sec * ? AND l.duration_sec > 0 THEN 1 ELSE 0 END) done
       FROM lessons l LEFT JOIN progress p ON p.lesson_id = l.id AND p.user_id = ? AND p.video_version = l.video_version
       WHERE l.course_id = ? AND l.deleted_at IS NULL AND l.video_kind != 'none'`, [thr, uid, s.courseId]);
    fills[s.courseId] = row.total ? (row.done ?? 0) / row.total : 0;
  }
  const unread = await c.deps.db.get<{ n: number }>('SELECT COUNT(*) n FROM notifications WHERE user_id = ? AND read_at IS NULL', [uid]);
  const support = await c.deps.db.get<{ n: number }>('SELECT COALESCE(SUM(unread_user),0) n FROM support_threads WHERE user_id = ?', [uid]);
  return {
    ...(await homeTools(c.deps, uid)),
    me: {
      id: u.id, publicId: u.public_id, fullName: u.full_name, email: u.email, emailVerified: !!u.email_verified, whatsapp: u.whatsapp, countryCode: u.country_code,
      avatar: u.avatar_file, nameConfirmed: !!u.name_confirmed_at, nameLocked: !!u.name_locked, lang: u.lang, createdAt: u.created_at,
      profileIncomplete: !u.whatsapp || !nameComplete(u.full_name),
    },
    subscriptions: subs.map((s) => ({ ...s, fill: fills[s.courseId] ?? 0, policy: undefined })),
    orders: pending, rejected, lastWatch: last, unreadNotifications: unread?.n ?? 0, unreadSupport: support?.n ?? 0, serverTime: c.deps.clock.now(),
  };
}

async function ratingBreakdown(deps: Deps, courseId: string) {
  const rows = await deps.db.all<any>("SELECT stars, COUNT(*) n FROM reviews WHERE course_id = ? AND status = 'visible' GROUP BY stars", [courseId]);
  return [5, 4, 3, 2, 1].map((s) => ({ stars: s, count: rows.find((r) => r.stars === s)?.n ?? 0 }));
}

async function sectionsWithLessons(deps: Deps, courseId: string, includeHidden = false) {
  const sections = await deps.db.all<any>(`SELECT * FROM sections WHERE course_id = ? ${includeHidden ? '' : 'AND deleted_at IS NULL'} ORDER BY sort, created_at`, [courseId]);
  const lessons = await deps.db.all<any>(`SELECT * FROM lessons WHERE course_id = ? ${includeHidden ? '' : 'AND deleted_at IS NULL'} ORDER BY sort, created_at`, [courseId]);
  return sections.map((s) => ({ s, lessons: lessons.filter((l) => l.section_id === s.id) }));
}

export async function courseDetail(c: Ctx, id: string, allowDraft = false) {
  const co = await c.deps.db.get<any>(`SELECT * FROM courses WHERE id = ? AND deleted_at IS NULL ${allowDraft ? '' : "AND status = 'published'"}`, [id]);
  if (!co) throw notFound('course_not_found', 'الدورة غير متاحة');
  const base = await courseSummary(c.deps, co);
  const tree = await sectionsWithLessons(c.deps, id);
  const reviews = await c.deps.db.all<any>(
    "SELECT r.id, r.stars, r.body, r.reply, r.created_at AS createdAt, u.full_name AS name FROM reviews r JOIN users u ON u.id = r.user_id WHERE r.course_id = ? AND r.status = 'visible' ORDER BY r.created_at DESC LIMIT 30", [id]);
  const inst = co.instructor_id ? await c.deps.db.get<any>('SELECT * FROM instructors WHERE id = ?', [co.instructor_id]) : null;
  let personal = null;
  if (c.user) {
    const st = await subscriptionState(c.deps, c.user.id, id);
    const mine = await c.deps.db.get<any>('SELECT stars, body FROM reviews WHERE course_id = ? AND user_id = ?', [id, c.user.id]);
    personal = { state: st.state, startsAt: st.sub?.starts_at ?? null, endsAt: st.sub?.ends_at ?? null, canReview: !!st.sub, myReview: mine ?? null };
  }
  const r = await rules(c.deps);
  return {
    ...base,
    outcomes: parse(co.outcomes, []), features: parse(co.features, []),
    durationDays: co.duration_days ?? r['subscription.defaultDays'],
    instructor: inst ? { name: { ar: inst.name_ar, en: inst.name_en }, bio: { ar: inst.bio_ar, en: inst.bio_en }, photo: inst.photo_file } : null,
    sections: tree.map(({ s, lessons }) => ({
      id: s.id, title: { ar: s.title_ar, en: s.title_en },
      lessons: lessons.map((l) => ({ id: l.id, title: { ar: l.title_ar, en: l.title_en }, short: { ar: l.short_ar, en: l.short_en }, thumb: l.thumb_file, durationSec: l.duration_sec })),
    })),
    ratingBreakdown: await ratingBreakdown(c.deps, id),
    reviews: reviews.map((x) => ({ ...x, name: x.name.split(' ')[0] })), personal,
  };
}

/** Learning view of a subscribed course: lesson states as visuals only (no numbers for students). */
export async function learn(c: Ctx, courseId: string) {
  const uid = c.user!.id;
  const st = await subscriptionState(c.deps, uid, courseId);
  if (!st.sub) throw forbidden('not_subscribed', 'اشترك في الدورة للوصول إلى الدروس');
  const co = await c.deps.db.get<any>('SELECT * FROM courses WHERE id = ? AND deleted_at IS NULL', [courseId]);
  if (!co) throw notFound('course_not_found');
  const thr = (await rules(c.deps))['completion.thresholdPct'] / 100;
  const tree = await sectionsWithLessons(c.deps, courseId);
  const prog = new Map((await c.deps.db.all<any>('SELECT * FROM progress WHERE user_id = ? AND lesson_id IN (SELECT id FROM lessons WHERE course_id = ?)', [uid, courseId])).map((p) => [p.lesson_id, p]));
  const saved = new Set((await c.deps.db.all<any>('SELECT lesson_id FROM saved_lessons WHERE user_id = ?', [uid])).map((x) => x.lesson_id));
  const atts = await c.deps.db.all<any>('SELECT a.id, a.lesson_id, a.title, a.allow_download, f.mime, f.size FROM attachments a JOIN files f ON f.id = a.file_id WHERE a.deleted_at IS NULL AND a.lesson_id IN (SELECT id FROM lessons WHERE course_id = ?) ORDER BY a.sort', [courseId]);
  const last = await c.deps.db.get<any>('SELECT lesson_id AS lessonId, position FROM last_watch WHERE user_id = ? AND course_id = ?', [uid, courseId]);
  const links = await c.deps.db.all<any>("SELECT x.lesson_id, x.tool_id FROM lesson_tools x JOIN tools t ON t.id = x.tool_id AND t.status = 'published' AND t.deleted_at IS NULL WHERE x.lesson_id IN (SELECT id FROM lessons WHERE course_id = ?) ORDER BY x.sort", [courseId]);
  const lessonView = (l: any) => {
    const p = prog.get(l.id);
    const valid = p && p.video_version === l.video_version;
    const watched = valid ? p.watched_sec : 0;
    const need = l.duration_sec * thr;
    return {
      id: l.id, title: { ar: l.title_ar, en: l.title_en }, short: { ar: l.short_ar, en: l.short_en }, description: { ar: l.description_ar, en: l.description_en },
      durationSec: l.duration_sec, thumb: l.thumb_file, hasVideo: l.video_kind !== 'none', videoVersion: l.video_version,
      fill: need > 0 ? Math.min(1, watched / need) : 0, done: !!(valid && (p.completed_at || (need > 0 && watched >= need))),
      position: valid ? p.last_position : 0, saved: saved.has(l.id),
      attachments: atts.filter((a) => a.lesson_id === l.id).map((a) => ({ id: a.id, title: a.title, download: !!a.allow_download, mime: a.mime, size: a.size })),
      tools: links.filter((x) => x.lesson_id === l.id).map((x) => x.tool_id),
    };
  };
  return {
    course: { id: co.id, title: { ar: co.title_ar, en: co.title_en }, summary: { ar: co.summary_ar, en: co.summary_en }, icon: co.icon, cover: co.cover_file },
    entitlement: { state: st.state, startsAt: st.sub.starts_at, endsAt: st.sub.ends_at, serverTime: c.deps.clock.now() },
    sections: tree.map(({ s, lessons }) => ({ id: s.id, title: { ar: s.title_ar, en: s.title_en }, lessons: lessons.map(lessonView) })),
    exam: await examState(c.deps, uid, courseId),
    myReview: (await c.deps.db.get<any>('SELECT stars, body, reply FROM reviews WHERE course_id = ? AND user_id = ?', [courseId, uid])) ?? null,
    lastWatch: last ?? null,
  };
}

const PLAY_TTL = 15 * 60_000;

export async function play(c: Ctx, lessonId: string) {
  const l = await c.deps.db.get<any>('SELECT * FROM lessons WHERE id = ? AND deleted_at IS NULL', [lessonId]);
  if (!l) throw notFound('lesson_not_found');
  const st = await subscriptionState(c.deps, c.user!.id, l.course_id);
  if (st.state !== 'active') throw forbidden('subscription_inactive', st.state === 'expired' ? 'انتهى اشتراكك في هذه الدورة' : 'اشترك للوصول إلى الدروس');
  if (l.video_kind === 'none') throw notFound('no_video', 'لم يُرفع فيديو هذا الدرس بعد');
  const now = c.deps.clock.now();
  const p = await c.deps.db.get<any>('SELECT last_position, video_version FROM progress WHERE user_id = ? AND lesson_id = ?', [c.user!.id, lessonId]);
  // `ahead`: the app only prepares the link so the video starts at once when it is opened.
  if (!c.url.searchParams.has('ahead')) await c.deps.db.run(`INSERT INTO last_watch(user_id,course_id,lesson_id,position,updated_at) VALUES (?,?,?,?,?)
    ON CONFLICT(user_id,course_id) DO UPDATE SET lesson_id = excluded.lesson_id, updated_at = excluded.updated_at`, [c.user!.id, l.course_id, lessonId, p?.last_position ?? 0, now]);
  const exp = Math.min(now + PLAY_TTL, st.sub.ends_at);
  let url: string, hdUrl: string | null = null;
  if (l.video_kind === 'file') {
    const link = (f: string) => `${c.deps.cfg.publicBaseUrl}/api/v1/stream/${makeSignedToken(c.deps.cfg.mediaSecret, { t: 'v', f, u: c.user!.id, l: lessonId, exp })}`;
    // The light copy starts at once on a slow connection; the original stays one tap away.
    url = link(l.light_ref ?? l.video_ref);
    if (l.light_ref) hdUrl = link(l.video_ref);
  } else url = l.video_ref;
  return { url, hdUrl, expiresAt: exp, watermark: c.user!.publicId, resumeAt: p && p.video_version === l.video_version ? p.last_position : 0, durationSec: l.duration_sec, videoVersion: l.video_version };
}

const DOWNLOAD_TTL = 12 * 3_600_000;

/** Link used by the app to keep a lesson inside its private folder. It outlives a slow download. */
export async function download(c: Ctx, lessonId: string) {
  const l = await c.deps.db.get<any>('SELECT * FROM lessons WHERE id = ? AND deleted_at IS NULL', [lessonId]);
  if (!l) throw notFound('lesson_not_found');
  const st = await subscriptionState(c.deps, c.user!.id, l.course_id);
  if (st.state !== 'active') throw forbidden('subscription_inactive', 'اشترك للوصول إلى الدروس');
  if (l.video_kind === 'none') throw notFound('no_video', 'لم يُرفع فيديو هذا الدرس بعد');
  const ref = l.light_ref ?? l.video_ref;
  const base = { version: `${l.video_ref}`, videoVersion: l.video_version, endsAt: st.sub.ends_at, watermark: c.user!.publicId, durationSec: l.duration_sec };
  if (l.video_kind !== 'file') return { ...base, url: l.video_ref, size: null, mime: null };
  const f = await c.deps.db.get<any>('SELECT size, mime FROM files WHERE id = ?', [ref]);
  if (!f) throw notFound('no_video', 'لم يُرفع فيديو هذا الدرس بعد');
  const tok = makeSignedToken(c.deps.cfg.mediaSecret, { t: 'v', f: ref, u: c.user!.id, l: lessonId, exp: Math.min(c.deps.clock.now() + DOWNLOAD_TTL, st.sub.ends_at) });
  return { ...base, url: `${c.deps.cfg.publicBaseUrl}/api/v1/stream/${tok}`, size: f.size, mime: f.mime };
}

export async function stream(c: Ctx, token: string) {
  const t = readSignedToken<any>(c.deps.cfg.mediaSecret, token);
  if (!t || t.t !== 'v' || t.exp < c.deps.clock.now()) throw forbidden('link_expired', 'انتهت صلاحية رابط المشاهدة');
  return serveFile(c, t.f);
}

export async function attachment(c: Ctx, id: string) {
  const a = await c.deps.db.get<any>('SELECT a.*, l.course_id FROM attachments a JOIN lessons l ON l.id = a.lesson_id WHERE a.id = ? AND a.deleted_at IS NULL', [id]);
  if (!a) throw notFound();
  if (!c.admin) {
    const st = await subscriptionState(c.deps, c.user!.id, a.course_id);
    if (st.state !== 'active') throw forbidden('subscription_inactive', 'انتهى اشتراكك في هذه الدورة');
  }
  return serveFile(c, a.file_id, a.allow_download ? { download: a.title } : {});
}

export function catalogTexts(c: Ctx) { return loadCatalog(c.deps.cfg.catalogPath); }
