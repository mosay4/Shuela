// Subscriptions: server time is the only reference. Activation is idempotent per source
// (UNIQUE(source, source_id) on entitlement_events), so retries never double-activate.
import type { Deps } from '../context.ts';
import type { Stmt } from '../db/db.ts';
import { newId } from '../lib/crypto.ts';
import { parse } from './audit.ts';

export const DAY = 86_400_000;

export interface EntitlementPolicy { days: number; rulesVersion: number }

export type SubState = 'none' | 'pending' | 'active' | 'expired' | 'suspended';

export async function subscriptionState(deps: Deps, userId: string, courseId: string) {
  const s = await deps.db.get<any>('SELECT * FROM subscriptions WHERE user_id = ? AND course_id = ?', [userId, courseId]);
  const now = deps.clock.now();
  if (!s) {
    const pending = await deps.db.get("SELECT id FROM orders WHERE user_id = ? AND course_id = ? AND status IN ('pending_review','reupload_requested') LIMIT 1", [userId, courseId]);
    return { state: (pending ? 'pending' : 'none') as SubState, sub: null };
  }
  if (s.suspended_at) return { state: 'suspended' as SubState, sub: s };
  return { state: (s.ends_at > now && s.starts_at <= now ? 'active' : 'expired') as SubState, sub: s };
}

export async function isActive(deps: Deps, userId: string, courseId: string) {
  return (await subscriptionState(deps, userId, courseId)).state === 'active';
}

/** Has the current exam cycle been exhausted without passing? (renewal then grants new attempts) */
async function cycleExhausted(deps: Deps, userId: string, courseId: string, cycle: number, attempts: number) {
  const rows = await deps.db.all<any>('SELECT passed, status FROM exam_attempts WHERE user_id = ? AND course_id = ? AND cycle = ?', [userId, courseId, cycle]);
  const failed = rows.filter((r) => r.status === 'submitted' && r.passed === 0).length;
  return failed >= attempts && !rows.some((r) => r.passed === 1);
}

/**
 * Builds the statements that activate or extend a subscription. Returns null if this source
 * was already applied. Extension while active adds days to the end; after expiry a new
 * period starts now.
 */
export async function activationStmts(deps: Deps, p: {
  userId: string; courseId: string; days: number; source: string; sourceId: string; actor: string | null; policy: object; renewal: boolean; examAttempts: number;
}): Promise<Stmt[] | null> {
  if (await deps.db.get('SELECT 1 FROM entitlement_events WHERE source = ? AND source_id = ?', [p.source, p.sourceId])) return null;
  const now = deps.clock.now();
  const s = await deps.db.get<any>('SELECT * FROM subscriptions WHERE user_id = ? AND course_id = ?', [p.userId, p.courseId]);
  const ms = p.days * DAY;
  const stmts: Stmt[] = [];
  let subId: string, starts: number, ends: number;
  if (!s) {
    subId = newId(); starts = now; ends = now + ms;
    stmts.push({ sql: 'INSERT INTO subscriptions(id,user_id,course_id,starts_at,ends_at,cycle,policy,created_at,updated_at) VALUES (?,?,?,?,?,1,?,?,?)',
      params: [subId, p.userId, p.courseId, starts, ends, JSON.stringify(p.policy), now, now] });
  } else {
    subId = s.id;
    const active = s.ends_at > now;
    starts = active ? s.starts_at : now;
    ends = (active ? s.ends_at : now) + ms;
    const bump = (await cycleExhausted(deps, p.userId, p.courseId, s.cycle, p.examAttempts)) ? 1 : 0;
    stmts.push({
      sql: "UPDATE subscriptions SET starts_at = ?, ends_at = ?, cycle = cycle + ?, policy = ?, suspended_at = NULL, suspend_reason = NULL, reminded = CASE WHEN ? THEN reminded ELSE '[]' END, updated_at = ? WHERE id = ? AND updated_at = ?",
      params: [starts, ends, bump, JSON.stringify(p.policy), active ? 1 : 0, now, subId, s.updated_at],
    });
  }
  // Guarded insert: only recorded if our subscription write actually landed (optimistic check).
  stmts.push({
    sql: `INSERT INTO entitlement_events(id,subscription_id,source,source_id,days,starts_at,ends_at,actor,created_at)
          SELECT ?,?,?,?,?,?,?,?,? WHERE EXISTS (SELECT 1 FROM subscriptions WHERE id = ? AND ends_at = ? AND updated_at = ?)`,
    params: [newId(), subId, p.source, p.sourceId, p.days, starts, ends, p.actor, now, subId, ends, now],
  });
  return stmts;
}

/** Applies an activation plus extra idempotent statements; retries on concurrent subscription edits. */
export async function applyActivation(deps: Deps, p: Parameters<typeof activationStmts>[1], extra: Stmt[] = []): Promise<'applied' | 'already'> {
  for (let i = 0; i < 4; i++) {
    const stmts = await activationStmts(deps, p);
    if (!stmts) return 'already';
    try { await deps.db.batch([...stmts, ...extra]); } catch (e) { if (String(e).includes('UNIQUE') && i < 3) continue; throw e; }
    if (await deps.db.get('SELECT 1 FROM entitlement_events WHERE source = ? AND source_id = ?', [p.source, p.sourceId])) return 'applied';
  }
  throw new Error('activation contention');
}

export async function subscriptionsForUser(deps: Deps, userId: string) {
  const now = deps.clock.now();
  const subs = await deps.db.all<any>('SELECT * FROM subscriptions WHERE user_id = ?', [userId]);
  return subs.map((s) => ({
    courseId: s.course_id, startsAt: s.starts_at, endsAt: s.ends_at, cycle: s.cycle,
    state: s.suspended_at ? 'suspended' : s.ends_at > now ? 'active' : 'expired',
    policy: parse(s.policy, {}),
  }));
}
