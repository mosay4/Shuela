// Durable job runner: rows in `jobs` survive restarts; handlers are idempotent; a lease prevents
// two workers running the same job; overdue jobs are recovered after any outage.
import type { Deps } from '../context.ts';
import { newId } from '../lib/crypto.ts';
import { publishResult } from './exam.ts';
import { issueDue } from './certificates.ts';
import { kick } from './push.ts';
import { runAuto, runBroadcast, notifyUser } from './notify.ts';
import { applyApprovedOrder } from './orders.ts';
import { rules } from './config.ts';
import { applyToolOrder } from './tools.ts';
import { bumpCatalog } from './catalog.ts';

const LEASE_MS = 60_000;
const HOUR = 3_600_000;

const handlers: Record<string, (deps: Deps, payload: any) => Promise<void>> = {
  publish_result: (d, p) => publishResult(d, p.attemptId),
  issue_certificate: (d, p) => issueDue(d, p.attemptId),
  broadcast: (d, p) => runBroadcast(d, p.id),
};

export async function runDueJobs(deps: Deps, max = 50) {
  const now = deps.clock.now();
  const due = await deps.db.all<any>("SELECT * FROM jobs WHERE status IN ('pending','running') AND run_at <= ? AND (locked_until IS NULL OR locked_until < ?) ORDER BY run_at LIMIT ?", [now, now, max]);
  let done = 0;
  for (const j of due) {
    const lease = await deps.db.run("UPDATE jobs SET status = 'running', locked_until = ?, attempts = attempts + 1 WHERE id = ? AND (locked_until IS NULL OR locked_until < ?) AND status IN ('pending','running')", [now + LEASE_MS, j.id, now]);
    if (!lease.changes) continue;
    try {
      const h = handlers[j.kind];
      if (!h) throw new Error(`unknown job ${j.kind}`);
      await h(deps, JSON.parse(j.payload));
      await deps.db.run("UPDATE jobs SET status = 'done', done_at = ?, locked_until = NULL WHERE id = ?", [deps.clock.now(), j.id]);
      done++;
    } catch (e) {
      const backoff = Math.min(30 * 60_000, 2 ** Math.min(j.attempts, 10) * 1000);
      await deps.db.run("UPDATE jobs SET status = ?, last_error = ?, run_at = ?, locked_until = NULL WHERE id = ?",
        [j.attempts >= 20 ? 'failed' : 'pending', String((e as Error).message).slice(0, 300), deps.clock.now() + backoff, j.id]);
    }
  }
  return done;
}

/** Periodic sweeps: reminders before expiry, reconciliation of approvals, scheduled config. */
export async function sweep(deps: Deps) {
  const now = deps.clock.now();
  await kick(deps); // pushes that could not leave at the first try
  // 1) Approved orders whose follow-up did not complete (crash between claim and apply).
  const orphans = await deps.db.all<any>("SELECT o.id FROM orders o WHERE o.status = 'approved' AND NOT EXISTS (SELECT 1 FROM entitlement_events e WHERE e.source = 'order' AND e.source_id = o.id) LIMIT 50");
  for (const o of orphans) await applyApprovedOrder(deps, o.id, null);
  for (const o of await deps.db.all<any>("SELECT id FROM tool_orders o WHERE status = 'approved' AND NOT EXISTS (SELECT 1 FROM tool_licenses l WHERE l.order_id = o.id) LIMIT 50")) await applyToolOrder(deps, o.id);
  await runAuto(deps);
  // 2) Expiry reminders (3 days, 24 hours, at expiry) — each sent once per period.
  const r = await rules(deps);
  const marks: number[] = [...(r['subscription.remindHours'] as number[]), 0];
  const subs = await deps.db.all<any>('SELECT s.*, c.title_ar FROM subscriptions s JOIN courses c ON c.id = s.course_id WHERE s.ends_at > ? AND s.ends_at < ? AND s.suspended_at IS NULL',
    [now - HOUR, now + Math.max(...marks) * HOUR + HOUR]);
  for (const s of subs) {
    const sent: string[] = JSON.parse(s.reminded);
    for (const h of marks) {
      const key = `${s.ends_at}:${h}`;
      if (sent.includes(key) || now < s.ends_at - h * HOUR) continue;
      const title = h === 0 ? 'انتهى اشتراكك' : h >= 48 ? `اشتراكك ينتهي خلال ${Math.round(h / 24)} أيام` : 'اشتراكك ينتهي خلال 24 ساعة';
      await notifyUser(deps, s.user_id, 'expiry', title, `دورة «${s.title_ar}» — جدّد للاستمرار`, `course:${s.course_id}`, `exp:${s.id}:${key}`);
      sent.push(key);
      await deps.db.run('UPDATE subscriptions SET reminded = ? WHERE id = ?', [JSON.stringify(sent), s.id]);
    }
  }
  // 3) Scheduled config versions become published.
  await deps.db.run("UPDATE config_versions SET status = 'published', published_at = ? WHERE status = 'scheduled' AND publish_at <= ?", [now, now]);
  // 4) Scheduled course publication.
  const live = await deps.db.run("UPDATE courses SET status = 'published', publish_at = NULL, updated_at = ? WHERE status = 'draft' AND publish_at IS NOT NULL AND publish_at <= ? AND deleted_at IS NULL", [now, now]);
  if (live.changes) await bumpCatalog(deps);
}

export async function enqueue(deps: Deps, kind: string, dedupeKey: string, runAt: number, payload: object) {
  await deps.db.run('INSERT INTO jobs(id,kind,dedupe_key,run_at,payload,created_at) VALUES (?,?,?,?,?,?) ON CONFLICT(dedupe_key) DO NOTHING', [newId(), kind, dedupeKey, runAt, JSON.stringify(payload), deps.clock.now()]);
}
