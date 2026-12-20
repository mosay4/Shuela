// Watch progress: merged ranges of seconds actually watched, per video. The server never trusts a
// client percentage; credited seconds are bounded by elapsed wall time (max 2× speed).
import type { Ctx, Deps } from '../context.ts';
import { bad, forbidden, notFound } from '../lib/http.ts';
import { rules } from './config.ts';
import { parse } from './audit.ts';
import { DAY } from './entitlement.ts';

export type Range = [number, number];

export function mergeRanges(ranges: Range[]): Range[] {
  const sorted = ranges.filter((r) => r[1] > r[0]).map((r) => [r[0], r[1]] as Range).sort((a, b) => a[0] - b[0]);
  const out: Range[] = [];
  for (const r of sorted) {
    const last = out[out.length - 1];
    if (last && r[0] <= last[1] + 1) last[1] = Math.max(last[1], r[1]);
    else out.push(r);
  }
  return out;
}

export const covered = (ranges: Range[]) => ranges.reduce((s, r) => s + (r[1] - r[0]), 0);

/** Adds new ranges, crediting at most `budget` new seconds (anti-skip / anti-forgery). */
export function addRanges(existing: Range[], incoming: Range[], duration: number, budget: number): Range[] {
  let base = mergeRanges(existing);
  const before = covered(base);
  const clamped = incoming
    .map((r) => [Math.max(0, Math.floor(r[0])), Math.min(duration, Math.ceil(r[1]))] as Range)
    .filter((r) => r[1] > r[0]);
  let remaining = Math.max(0, budget);
  for (const r of clamped) {
    if (remaining <= 0) break;
    const merged = mergeRanges([...base, r]);
    const gain = covered(merged) - covered(base);
    if (gain <= remaining) { base = merged; remaining -= gain; continue; }
    // Credit only the first `remaining` new seconds of this range.
    base = mergeRanges([...base, [r[0], Math.min(r[1], r[0] + remaining)]]);
    remaining = before + budget - covered(base);
  }
  return base;
}

const SYNC_GRACE_MS = 2 * DAY; // late sync of what was watched while the subscription was active

export async function sync(c: Ctx, body: any) {
  const items = Array.isArray(body.items) ? body.items.slice(0, 50) : [];
  const now = c.deps.clock.now();
  const r = await rules(c.deps);
  const threshold = r['completion.thresholdPct'] / 100;
  const out: any[] = [];
  for (const it of items) {
    const lessonId = String(it.lessonId ?? '');
    const lesson = await c.deps.db.get<any>('SELECT id, course_id, duration_sec, video_version FROM lessons WHERE id = ? AND deleted_at IS NULL', [lessonId]);
    if (!lesson) continue;
    const sub = await c.deps.db.get<any>('SELECT ends_at, starts_at, suspended_at FROM subscriptions WHERE user_id = ? AND course_id = ?', [c.user!.id, lesson.course_id]);
    if (!sub || sub.suspended_at || now > sub.ends_at + SYNC_GRACE_MS) continue;
    let duration = lesson.duration_sec;
    const reported = Math.floor(Number(it.duration) || 0);
    if (!duration && reported > 0 && reported < 6 * 3600) {
      duration = reported;
      await c.deps.db.run('UPDATE lessons SET duration_sec = ? WHERE id = ? AND duration_sec = 0', [duration, lessonId]);
    }
    if (!duration) continue;
    const cur = await c.deps.db.get<any>('SELECT * FROM progress WHERE user_id = ? AND lesson_id = ?', [c.user!.id, lessonId]);
    const stale = cur && cur.video_version !== lesson.video_version;
    const existing: Range[] = stale ? [] : parse<Range[]>(cur?.ranges, []);
    const incoming: Range[] = (Array.isArray(it.ranges) ? it.ranges : []).slice(0, 200)
      .filter((x: any) => Array.isArray(x) && x.length === 2 && x.every((n: any) => Number.isFinite(n)));
    const lastAt = Math.max(cur?.updated_at ?? 0, (await c.deps.db.get<any>('SELECT updated_at FROM last_watch WHERE user_id = ? AND course_id = ?', [c.user!.id, lesson.course_id]))?.updated_at ?? 0);
    const elapsed = lastAt ? (now - lastAt) / 1000 : 60;
    const budget = Math.max(0, Math.round(elapsed * 2 + 15));
    const merged = addRanges(existing, incoming, duration, budget);
    const watched = covered(merged);
    const position = Math.min(duration, Math.max(0, Math.floor(Number(it.position) || 0)));
    const completedAt = cur?.completed_at && !stale ? cur.completed_at : watched >= duration * threshold ? now : null;
    await c.deps.db.batch([
      { sql: `INSERT INTO progress(user_id,lesson_id,video_version,ranges,watched_sec,duration_sec,last_position,completed_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?)
              ON CONFLICT(user_id,lesson_id) DO UPDATE SET video_version = excluded.video_version, ranges = excluded.ranges, watched_sec = excluded.watched_sec,
              duration_sec = excluded.duration_sec, last_position = excluded.last_position, completed_at = excluded.completed_at, updated_at = excluded.updated_at`,
        params: [c.user!.id, lessonId, lesson.video_version, JSON.stringify(merged), watched, duration, position, completedAt, now] },
      { sql: `INSERT INTO last_watch(user_id,course_id,lesson_id,position,updated_at) VALUES (?,?,?,?,?)
              ON CONFLICT(user_id,course_id) DO UPDATE SET lesson_id = excluded.lesson_id, position = excluded.position, updated_at = excluded.updated_at`,
        params: [c.user!.id, lesson.course_id, lessonId, position, now] },
    ]);
    out.push({ lessonId, fill: Math.min(1, watched / (duration * threshold)), done: !!completedAt, position });
  }
  return { items: out };
}

/** Exam gate: every required video lesson must reach the threshold of real watched seconds. */
export async function examGate(deps: Deps, userId: string, courseId: string) {
  const r = await rules(deps);
  const threshold = r['completion.thresholdPct'] / 100;
  const lessons = await deps.db.all<any>(
    `SELECT l.id, l.duration_sec, l.video_version, p.watched_sec, p.video_version AS pv FROM lessons l
     LEFT JOIN progress p ON p.lesson_id = l.id AND p.user_id = ?
     WHERE l.course_id = ? AND l.deleted_at IS NULL AND l.is_required = 1 AND l.video_kind != 'none'
       AND l.section_id IN (SELECT id FROM sections WHERE course_id = ? AND deleted_at IS NULL)`, [userId, courseId, courseId]);
  if (!lessons.length) return false;
  return lessons.every((l) => l.duration_sec > 0 && l.pv === l.video_version && (l.watched_sec ?? 0) >= l.duration_sec * threshold);
}

export async function toggleSaved(c: Ctx, lessonId: string, saved: boolean) {
  const l = await c.deps.db.get('SELECT 1 FROM lessons WHERE id = ? AND deleted_at IS NULL', [lessonId]);
  if (!l) throw notFound();
  if (saved) await c.deps.db.run('INSERT INTO saved_lessons(user_id,lesson_id,created_at) VALUES (?,?,?) ON CONFLICT DO NOTHING', [c.user!.id, lessonId, c.deps.clock.now()]);
  else await c.deps.db.run('DELETE FROM saved_lessons WHERE user_id = ? AND lesson_id = ?', [c.user!.id, lessonId]);
  return { saved };
}

export function assertRange(x: unknown) { if (!Array.isArray(x)) throw bad('ranges_invalid'); }
export { forbidden };
