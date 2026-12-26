// In-app notifications (always delivered — independent of phone push, spec §08) + admin feed.
// Each one is also pushed to the phone (push.ts).
import type { Deps, Ctx } from '../context.ts';
import { newId } from '../lib/crypto.ts';
import { bad, notFound } from '../lib/http.ts';
import * as v from '../lib/validate.ts';
import { auditStmt } from './audit.ts';
import { queuePush } from './push.ts';
import { signal } from './live.ts';

export async function notifyUser(deps: Deps, userId: string, kind: string, title: string, body: string, link: string | null, dedupeKey?: string, imageFile?: string | null, broadcastId?: string) {
  const id = newId();
  const r = await deps.db.run(
    'INSERT INTO notifications(id,user_id,kind,title,body,link,image_file,broadcast_id,dedupe_key,created_at) VALUES (?,?,?,?,?,?,?,?,?,?) ON CONFLICT(dedupe_key) DO NOTHING',
    [id, userId, kind, title, body, link, imageFile ?? null, broadcastId ?? null, dedupeKey ?? null, deps.clock.now()]);
  if (r.changes) signal(deps, `user:${userId}`);
  if (r.changes) await queuePush(deps, 'user', userId, { id, title, body, link, image: imageFile });
}

export async function notifyAdmins(deps: Deps, kind: string, title: string, body: string, link: string | null) {
  const id = newId();
  await deps.db.run('INSERT INTO admin_notifications(id,kind,title,body,link,created_at) VALUES (?,?,?,?,?,?)', [id, kind, title, body, link, deps.clock.now()]);
  signal(deps, 'admin');
  await queuePush(deps, 'admin', null, { id, title, body, link });
}

export async function listForUser(c: Ctx) {
  const before = Number(c.url.searchParams.get('before') ?? '0') || Number.MAX_SAFE_INTEGER;
  const items = await c.deps.db.all(
    'SELECT id, kind, title, body, link, image_file AS imageFile, created_at AS createdAt, read_at AS readAt FROM notifications WHERE user_id = ? AND created_at < ? ORDER BY created_at DESC LIMIT 40',
    [c.user!.id, before]);
  const unread = await c.deps.db.get<{ n: number }>('SELECT COUNT(*) n FROM notifications WHERE user_id = ? AND read_at IS NULL', [c.user!.id]);
  return { items, unread: unread?.n ?? 0 };
}

export async function markRead(c: Ctx, ids: string[] | 'all') {
  const now = c.deps.clock.now();
  if (ids === 'all') await c.deps.db.run('UPDATE notifications SET read_at = ? WHERE user_id = ? AND read_at IS NULL', [now, c.user!.id]);
  else for (const id of ids.slice(0, 100)) await c.deps.db.run('UPDATE notifications SET read_at = ? WHERE id = ? AND user_id = ? AND read_at IS NULL', [now, id, c.user!.id]);
  return { ok: true };
}

// ── Broadcasts (admin) ──
export type Audience = { type: 'all' } | { type: 'course'; courseId: string; status?: 'active' | 'expired' | 'any' } | { type: 'users'; userIds: string[] } | { type: 'status'; status: 'active_any' | 'expired_any' | 'never_subscribed' };

export function audienceSql(a: Audience, now: number): { sql: string; params: any[] } {
  switch (a.type) {
    case 'all': return { sql: "SELECT id FROM users WHERE status = 'active'", params: [] };
    case 'course': {
      const st = a.status ?? 'any';
      const cond = st === 'active' ? 'AND s.ends_at > ? AND s.suspended_at IS NULL' : st === 'expired' ? 'AND s.ends_at <= ?' : 'AND ? IS NOT NULL';
      return { sql: `SELECT DISTINCT s.user_id AS id FROM subscriptions s WHERE s.course_id = ? ${cond}`, params: [a.courseId, now] };
    }
    case 'users': return { sql: `SELECT id FROM users WHERE id IN (${a.userIds.map(() => '?').join(',') || "''"})`, params: a.userIds };
    case 'status':
      if (a.status === 'active_any') return { sql: 'SELECT DISTINCT user_id AS id FROM subscriptions WHERE ends_at > ? AND suspended_at IS NULL', params: [now] };
      if (a.status === 'expired_any') return { sql: 'SELECT DISTINCT user_id AS id FROM subscriptions s WHERE ends_at <= ? AND NOT EXISTS (SELECT 1 FROM subscriptions x WHERE x.user_id = s.user_id AND x.ends_at > ?)', params: [now, now] };
      return { sql: "SELECT id FROM users u WHERE status = 'active' AND NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = u.id)", params: [] };
  }
}

export function parseAudience(x: any): Audience {
  const type = v.oneOf(x?.type, 'audience.type', ['all', 'course', 'users', 'status'] as const);
  if (type === 'course') return { type, courseId: v.str(x.courseId, 'courseId'), status: v.oneOf(x.status, 'status', ['active', 'expired', 'any'] as const, 'any') };
  if (type === 'users') {
    if (!Array.isArray(x.userIds) || !x.userIds.length || x.userIds.length > 5000) throw bad('audience_invalid', 'حدد الطلاب');
    return { type, userIds: x.userIds.map(String) };
  }
  if (type === 'status') return { type, status: v.oneOf(x.status, 'status', ['active_any', 'expired_any', 'never_subscribed'] as const) };
  return { type: 'all' };
}

export async function previewAudience(c: Ctx, a: Audience) {
  const q = audienceSql(a, c.deps.clock.now());
  const r = await c.deps.db.get<{ n: number }>(`SELECT COUNT(*) n FROM (${q.sql})`, q.params);
  return { count: r?.n ?? 0 };
}

export async function createBroadcast(c: Ctx, body: any) {
  const title = v.str(body.title, 'title', { max: 120 });
  const text = v.str(body.body, 'body', { max: 1000 });
  const link = v.optStr(body.link, 'link', 200);
  const audience = parseAudience(body.audience);
  const scheduledAt = body.scheduledAt ? v.int(body.scheduledAt, 'scheduledAt') : null;
  const now = c.deps.clock.now();
  const id = newId();
  await c.deps.db.batch([
    { sql: 'INSERT INTO broadcasts(id,title,body,link,image_file,audience,scheduled_at,status,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
      params: [id, title, text, link, v.optStr(body.imageFile, 'imageFile', 64), JSON.stringify(audience), scheduledAt, 'scheduled', c.admin!.id, now] },
    { sql: "INSERT INTO jobs(id,kind,dedupe_key,run_at,payload,created_at) VALUES (?,?,?,?,?,?)", params: [newId(), 'broadcast', `broadcast:${id}`, scheduledAt ?? now, JSON.stringify({ id }), now] },
    auditStmt(c, 'broadcast.create', 'broadcast', id, { audience, scheduledAt }),
  ]);
  return { id };
}

export async function cancelBroadcast(c: Ctx, id: string) {
  const r = await c.deps.db.run("UPDATE broadcasts SET status = 'cancelled' WHERE id = ? AND status = 'scheduled'", [id]);
  if (!r.changes) throw notFound('not_cancellable', 'لا يمكن إلغاء هذا الإشعار');
  await c.deps.db.run("UPDATE jobs SET status = 'done', last_error = 'cancelled' WHERE dedupe_key = ? AND status = 'pending'", [`broadcast:${id}`]);
  return { ok: true };
}

/** Job handler: sends once (dedupe key per user+broadcast makes re-runs harmless). */
export async function runBroadcast(deps: Deps, id: string) {
  const b = await deps.db.get<any>('SELECT * FROM broadcasts WHERE id = ?', [id]);
  if (!b || b.status !== 'scheduled') return;
  const q = audienceSql(JSON.parse(b.audience), deps.clock.now());
  const users = await deps.db.all<{ id: string }>(q.sql, q.params);
  for (const u of users) await notifyUser(deps, u.id, 'broadcast', b.title, b.body, b.link, `b:${id}:${u.id}`, b.image_file, id);
  await deps.db.run("UPDATE broadcasts SET status = 'sent', sent_count = ?, sent_at = ? WHERE id = ? AND status = 'scheduled'", [users.length, deps.clock.now(), id]);
}

// ── Messages that repeat by themselves ──
const DAY = 86_400_000;
export async function listAuto(c: Ctx) {
  const rows = await c.deps.db.all<any>('SELECT id, title, body, link, image_file AS image, audience, every_days AS everyDays, next_at AS nextAt, active, sent_times AS sentTimes, last_at AS lastAt, last_count AS lastCount FROM auto_messages ORDER BY active DESC, next_at');
  return rows.map((r) => ({ ...r, audience: JSON.parse(r.audience), active: !!r.active }));
}

export async function saveAuto(c: Ctx, id: string | null, b: any) {
  const now = c.deps.clock.now();
  const every = v.int(b.everyDays, 'everyDays', { min: 1, max: 365 });
  let next = b.nextAt ? v.int(b.nextAt, 'nextAt') : now;
  if (next < now - 60_000) next += Math.ceil((now - next) / (every * DAY)) * every * DAY;
  const f = [v.str(b.title, 'title', { max: 120 }), v.str(b.body, 'body', { max: 1000 }), v.optStr(b.link, 'link', 200), v.optStr(b.image, 'image', 64), JSON.stringify(parseAudience(b.audience)), every, next, v.bool(b.active, true) ? 1 : 0];
  if (id) {
    const r = await c.deps.db.run('UPDATE auto_messages SET title=?, body=?, link=?, image_file=?, audience=?, every_days=?, next_at=?, active=? WHERE id = ?', [...f, id]);
    if (!r.changes) throw notFound();
  } else {
    id = newId();
    await c.deps.db.run('INSERT INTO auto_messages(title,body,link,image_file,audience,every_days,next_at,active,id,created_by,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)', [...f, id, c.admin!.id, now]);
  }
  await c.deps.db.batch([auditStmt(c, 'auto_message.save', 'auto_message', id, { every, active: f[7] })]);
  return { id };
}

export async function deleteAuto(c: Ctx, id: string) {
  await c.deps.db.batch([{ sql: 'DELETE FROM auto_messages WHERE id = ?', params: [id] }, auditStmt(c, 'auto_message.delete', 'auto_message', id)]);
  return { ok: true };
}

/** Sends every message whose time has come. After an outage a missed period is sent once, not many times. */
export async function runAuto(deps: Deps) {
  const now = deps.clock.now();
  for (const m of await deps.db.all<any>('SELECT * FROM auto_messages WHERE active = 1 AND next_at <= ?', [now])) {
    const step = m.every_days * DAY;
    const next = m.next_at + (Math.floor((now - m.next_at) / step) + 1) * step;
    const q = audienceSql(JSON.parse(m.audience), now);
    const users = await deps.db.all<{ id: string }>(q.sql, q.params);
    for (const u of users) await notifyUser(deps, u.id, 'broadcast', m.title, m.body, m.link, `am:${m.id}:${m.next_at}:${u.id}`, m.image_file);
    await deps.db.run('UPDATE auto_messages SET next_at = ?, sent_times = sent_times + 1, last_at = ?, last_count = ? WHERE id = ? AND next_at = ?', [next, now, users.length, m.id, m.next_at]);
  }
}
