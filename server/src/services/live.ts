// Live channel: an open app asks «anything new since…?» and the answer waits until something happens,
// so an edit, an upload or a notification reaches the screen in a moment instead of at the next poll.
import type { Ctx, Deps } from '../context.ts';
import { newId } from '../lib/crypto.ts';

interface Hub { boot: string; count: Map<string, number>; waiting: Map<string, Set<() => void>> }
const hubs = new WeakMap<Deps, Hub>();
const hub = (d: Deps) => { let h = hubs.get(d); if (!h) hubs.set(d, h = { boot: newId().slice(0, 6), count: new Map(), waiting: new Map() }); return h; };
const at = (h: Hub, k: string) => h.count.get(k) ?? 0;

/** channel: `catalog` (everyone), `admin`, or `user:<id>`. */
export function signal(deps: Deps, channel: string) {
  const h = hub(deps);
  h.count.set(channel, at(h, channel) + 1);
  const w = h.waiting.get(channel);
  if (w) { h.waiting.delete(channel); for (const f of w) f(); }
}

export async function live(c: Ctx, waitMs = 25_000) {
  const h = hub(c.deps);
  const own = c.admin ? 'admin' : c.user ? `user:${c.user.id}` : null;
  const channels = own ? ['catalog', own] : ['catalog'];
  const cursor = () => [h.boot, ...channels.map((k) => at(h, k))].join('.');
  const since = c.url.searchParams.get('since') ?? '';
  if (since === cursor()) {
    await new Promise<void>((done) => {
      const end = () => { clearTimeout(t); for (const k of channels) { const w = h.waiting.get(k); w?.delete(end); if (w && !w.size) h.waiting.delete(k); } done(); };
      const t = setTimeout(end, waitMs);
      for (const k of channels) { let w = h.waiting.get(k); if (!w) h.waiting.set(k, w = new Set()); w.add(end); }
    });
  }
  const [boot, cat, mine] = since.split('.');
  const known = boot === h.boot;
  return { cursor: cursor(), catalog: !known || Number(cat) !== at(h, 'catalog'), mine: !!own && (!known || Number(mine) !== at(h, own)) };
}
