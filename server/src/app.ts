// Platform-neutral application: fetch(Request) → Response. Used by the Node server, tests, and
// (later) a Cloudflare Worker entry with the D1/R2 adapters.
import type { Ctx, Deps } from './context.ts';
import { errorResponse, json } from './lib/http.ts';
import { buildRouter } from './routes.ts';
import { catalogRev } from './services/catalog.ts';
import { signal } from './services/live.ts';
import { runDueJobs, sweep } from './services/jobs.ts';

export interface AppOptions { storageRoot: string; backup?: () => Promise<{ file: string; size: number }>; listBackups?: () => unknown[]; corsOrigins?: string[] }

export function createApp(deps: Deps, opts: AppOptions) {
  const router = buildRouter(opts);
  async function fetch(req: Request, ip = '0.0.0.0'): Promise<Response> {
    const url = new URL(req.url);
    const origin = req.headers.get('origin');
    const cors: Record<string, string> = {};
    if (origin && (opts.corsOrigins ?? []).includes(origin)) {
      Object.assign(cors, { 'access-control-allow-origin': origin, 'access-control-allow-headers': 'authorization, content-type, x-admin, x-guest-token, accept-language, if-none-match', 'access-control-allow-methods': 'GET, POST, PUT, PATCH, DELETE', 'access-control-max-age': '600', vary: 'origin' });
    }
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
    const m = router.match(req.method, url.pathname);
    let res: Response;
    if (!m) res = json({ error: { code: 'not_found', message: 'غير موجود' } }, 404);
    else if (m === 'method') res = json({ error: { code: 'method_not_allowed' } }, 405);
    else {
      const lang = (req.headers.get('accept-language') ?? 'ar').startsWith('en') ? 'en' : 'ar';
      const c: Ctx = { req, url, params: m.params, ip, deps, lang };
      try {
        const out = await m.handler(c);
        res = out instanceof Response ? out : json(out ?? { ok: true });
      } catch (e) {
        res = errorResponse(e);
      }
    }
    if (Object.keys(cors).length) {
      const h = new Headers(res.headers);
      for (const [k, v] of Object.entries(cors)) h.set(k, v);
      res = new Response(res.body, { status: res.status, statusText: res.statusText, headers: h });
    }
    return res;
  }
  // The video worker is another process: its changes to the catalog are noticed here.
  let seen = -1;
  async function tick() {
    const rev = await catalogRev(deps);
    if (seen >= 0 && rev !== seen) signal(deps, 'catalog');
    seen = rev;
    await sweep(deps);
    return runDueJobs(deps);
  }
  return { fetch, tick };
}
