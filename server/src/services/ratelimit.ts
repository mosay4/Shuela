// In-memory sliding-window limiter with progressive lockout (per process; Workers would use Durable Objects).
import { tooMany } from '../lib/http.ts';

const hits = new Map<string, number[]>();
let lastSweep = 0;

export function limit(key: string, max: number, windowMs: number, now: number) {
  if (now - lastSweep > 60_000) {
    lastSweep = now;
    for (const [k, v] of hits) if (!v.length || now - v[v.length - 1] > 3_600_000) hits.delete(k);
  }
  const arr = (hits.get(key) ?? []).filter((t) => now - t < windowMs);
  if (arr.length >= max) {
    const retry = Math.ceil((windowMs - (now - arr[0])) / 1000);
    throw tooMany('rate_limited', `محاولات كثيرة، حاول بعد ${Math.max(1, Math.ceil(retry / 60))} دقيقة`);
  }
  arr.push(now);
  hits.set(key, arr);
}

export function resetLimits() { hits.clear(); }
