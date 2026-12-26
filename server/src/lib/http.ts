// HTTP primitives: typed API errors, JSON responses, a tiny pattern router.

export class ApiError extends Error {
  status: number;
  code: string;
  details?: unknown;
  constructor(status: number, code: string, message?: string, details?: unknown) {
    super(message ?? code);
    this.status = status;
    this.code = code;
    this.details = details;
  }
}

export const bad = (code: string, msg?: string, details?: unknown) => new ApiError(400, code, msg, details);
export const unauthorized = (code = 'unauthorized', msg?: string) => new ApiError(401, code, msg);
export const forbidden = (code = 'forbidden', msg?: string, details?: unknown) => new ApiError(403, code, msg, details);
export const notFound = (code = 'not_found', msg?: string) => new ApiError(404, code, msg);
export const conflict = (code: string, msg?: string, details?: unknown) => new ApiError(409, code, msg, details);
export const tooMany = (code = 'rate_limited', msg?: string) => new ApiError(429, code, msg);

const SECURITY_HEADERS: Record<string, string> = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
  'x-frame-options': 'DENY',
};

export function json(data: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...SECURITY_HEADERS, ...headers },
  });
}

export function errorResponse(e: unknown): Response {
  if (e instanceof ApiError) {
    return json({ error: { code: e.code, message: e.message, details: e.details } }, e.status);
  }
  // The phone's connection dropped mid-request: nobody is waiting for an answer, and uploads resume.
  if (e instanceof Error && (e.message === 'aborted' || (e as any).code === 'ECONNRESET')) return json({ error: { code: 'aborted' } }, 400);
  console.error('[unhandled]', e);
  return json({ error: { code: 'internal', message: 'خطأ داخلي، حاول مرة أخرى' } }, 500);
}

export type Handler<C> = (c: C) => Promise<unknown> | unknown;

interface Route<C> { method: string; parts: string[]; handler: Handler<C>; }

export class Router<C> {
  private routes: Route<C>[] = [];
  add(method: string, path: string, handler: Handler<C>) {
    this.routes.push({ method, parts: path.split('/').filter(Boolean), handler });
    return this;
  }
  get(p: string, h: Handler<C>) { return this.add('GET', p, h); }
  post(p: string, h: Handler<C>) { return this.add('POST', p, h); }
  put(p: string, h: Handler<C>) { return this.add('PUT', p, h); }
  patch(p: string, h: Handler<C>) { return this.add('PATCH', p, h); }
  delete(p: string, h: Handler<C>) { return this.add('DELETE', p, h); }

  match(method: string, pathname: string): { handler: Handler<C>; params: Record<string, string> } | 'method' | null {
    const segs = pathname.split('/').filter(Boolean);
    let methodMismatch = false;
    for (const r of this.routes) {
      if (r.parts.length !== segs.length) continue;
      const params: Record<string, string> = {};
      let ok = true;
      for (let i = 0; i < segs.length; i++) {
        const p = r.parts[i];
        if (p.startsWith(':')) params[p.slice(1)] = decodeURIComponent(segs[i]);
        else if (p !== segs[i]) { ok = false; break; }
      }
      if (!ok) continue;
      if (r.method !== method && !(method === 'HEAD' && r.method === 'GET')) { methodMismatch = true; continue; }
      return { handler: r.handler, params };
    }
    return methodMismatch ? 'method' : null;
  }
}

/** Reads a JSON body with a size cap. */
export async function readJson<T = any>(req: Request, max = 256 * 1024): Promise<T> {
  const len = Number(req.headers.get('content-length') ?? '0');
  if (len > max) throw bad('body_too_large');
  const text = await req.text();
  if (text.length > max) throw bad('body_too_large');
  if (!text) return {} as T;
  try { return JSON.parse(text) as T; } catch { throw bad('invalid_json'); }
}
