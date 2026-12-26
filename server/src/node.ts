// Node entry: HTTPS (or HTTP behind a proxy), static admin web app, job loop, nightly backups.
import { createServer as createHttps } from 'node:https';
import { createServer as createHttp, type IncomingMessage, type ServerResponse } from 'node:http';
import { readFileSync, writeFileSync, existsSync, mkdirSync, readdirSync, statSync, createReadStream, rmSync } from 'node:fs';
import { join, resolve, extname, dirname } from 'node:path';
import { Readable } from 'node:stream';
import { fileURLToPath } from 'node:url';
import { randomBytes, generateKeyPairSync } from 'node:crypto';
import { NodeSqliteDb, migrate } from './db/db.ts';
import { DiskStorage } from './lib/storage.ts';
import { SettingsMail } from './services/mail.ts';
import { defaultAiFactory } from './services/ai.ts';
import { systemClock, type Deps } from './context.ts';
import { createApp } from './app.ts';
import { createAdmin } from './services/auth.ts';
import { FcmSender } from './services/push.ts';

const HERE = dirname(fileURLToPath(import.meta.url));
const env = process.env;
const DATA = resolve(env.SHUELA_DATA ?? '/var/lib/shuela');
mkdirSync(DATA, { recursive: true });

function secret(name: string) {
  const p = join(DATA, name);
  if (!existsSync(p)) { mkdirSync(DATA, { recursive: true }); writeFileSync(p, randomBytes(32).toString('base64url'), { mode: 0o600 }); }
  return readFileSync(p, 'utf8').trim();
}

/** Signs certificate links; the public page holds only the matching public key. */
function certKey() {
  const p = join(DATA, 'certificate.key');
  if (!existsSync(p)) writeFileSync(p, generateKeyPairSync('ec', { namedCurve: 'P-256' }).privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 });
  return readFileSync(p, 'utf8');
}

const db = new NodeSqliteDb(join(DATA, 'shuela.db'));
await migrate(db);
const storageRoot = join(DATA, 'storage');
const deps: Deps = {
  db, clock: systemClock, storage: new DiskStorage(storageRoot), mail: new SettingsMail(db, () => Date.now()), ai: defaultAiFactory, push: new FcmSender(join(DATA, 'firebase.json')),
  cfg: {
    env: (env.SHUELA_ENV as any) ?? 'prod',
    publicBaseUrl: env.SHUELA_PUBLIC_URL ?? 'https://localhost:19443',
    mediaSecret: secret('media.secret'),
    certBaseUrl: env.SHUELA_CERT_URL ?? 'https://shuala.wuaze.com/c/', certKeyPem: certKey(),
    toolsKey: secret('tools.key'), caPem: env.SHUELA_CA && existsSync(env.SHUELA_CA) ? readFileSync(env.SHUELA_CA, 'utf8') : undefined,
    uploadMaxImage: 8 * 1048576, uploadMaxFile: 25 * 1048576, uploadMaxVideo: Number(env.SHUELA_MAX_VIDEO_MB ?? 800) * 1048576,
    catalogPath: resolve(HERE, '../../contracts/ui_catalog.json'),
  },
};

// First run: owner-provided admin accounts (never hard-coded). SHUELA_BOOTSTRAP_ADMINS="user:Display Name:password;..."
if (env.SHUELA_BOOTSTRAP_ADMINS && !(await db.get('SELECT 1 FROM admins LIMIT 1'))) {
  for (const [i, spec] of env.SHUELA_BOOTSTRAP_ADMINS.split(';').entries()) {
    const [u, name, pw] = spec.split(':');
    if (u && pw) await createAdmin(deps, u, name || u, pw, i === 0 ? 'owner' : 'admin');
  }
  console.log('[shuela] bootstrap admins created');
}

const BACKUPS = join(DATA, 'backups');
mkdirSync(BACKUPS, { recursive: true });
async function backup() {
  const file = join(BACKUPS, `shuela-${new Date().toISOString().replace(/[:.]/g, '-')}.db`);
  db.backupTo(file);
  const all = readdirSync(BACKUPS).filter((f) => f.endsWith('.db')).sort();
  for (const old of all.slice(0, Math.max(0, all.length - 14))) rmSync(join(BACKUPS, old));
  return { file: file.split('/').pop()!, size: statSync(file).size };
}
const listBackups = () => readdirSync(BACKUPS).filter((f) => f.endsWith('.db')).sort().reverse().map((f) => ({ file: f, size: statSync(join(BACKUPS, f)).size, at: statSync(join(BACKUPS, f)).mtimeMs }));

const app = createApp(deps, { storageRoot, backup, listBackups, corsOrigins: (env.SHUELA_CORS ?? '').split(',').filter(Boolean) });

// Static admin web (Flutter web build) under /admin/ and a tiny landing page.
const WEB = resolve(env.SHUELA_ADMIN_WEB ?? join(DATA, 'admin-web'));
const MIME: Record<string, string> = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml', '.wasm': 'application/wasm', '.ttf': 'font/ttf', '.otf': 'font/otf', '.ico': 'image/x-icon', '.txt': 'text/plain', '.webp': 'image/webp', '.frag': 'text/plain' };
function serveStatic(pathname: string, res: ServerResponse) {
  let rel = decodeURIComponent(pathname.replace(/^\/admin\/?/, ''));
  if (!rel || rel.endsWith('/')) rel += 'index.html';
  const file = resolve(WEB, rel);
  if (!file.startsWith(WEB)) { res.writeHead(403).end(); return; }
  const target = existsSync(file) && statSync(file).isFile() ? file : join(WEB, 'index.html');
  if (!existsSync(target)) { res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' }).end('لوحة الإدارة غير منشورة بعد'); return; }
  const isIndex = target.endsWith('index.html') || target.endsWith('flutter_service_worker.js') || target.endsWith('version.json');
  res.writeHead(200, { 'content-type': MIME[extname(target)] ?? 'application/octet-stream', 'cache-control': isIndex ? 'no-cache' : 'public, max-age=86400', 'x-content-type-options': 'nosniff' });
  createReadStream(target).pipe(res);
}

async function handle(req: IncomingMessage, res: ServerResponse) {
  try {
    const host = req.headers.host ?? 'localhost';
    const url = new URL(req.url ?? '/', `https://${host}`);
    if (url.pathname === '/admin' || url.pathname.startsWith('/admin/')) return serveStatic(url.pathname, res);
    if (url.pathname === '/') { res.writeHead(302, { location: '/admin/' }).end(); return; }
    // A bodyless POST (no content-length, no chunked encoding) must not get a body stream: reading it hung the request.
    const declaresBody = Number(req.headers['content-length'] ?? 0) > 0 || req.headers['transfer-encoding'] !== undefined;
    const hasBody = declaresBody && !['GET', 'HEAD', 'OPTIONS'].includes(req.method ?? 'GET');
    const request = new Request(url, {
      method: req.method, headers: req.headers as any,
      body: hasBody ? (Readable.toWeb(req) as any) : undefined, duplex: hasBody ? 'half' : undefined,
    } as RequestInit);
    const ip = (env.SHUELA_TRUST_PROXY ? String(req.headers['x-forwarded-for'] ?? '').split(',')[0].trim() : '') || req.socket.remoteAddress || '0.0.0.0';
    const out = await app.fetch(request, ip);
    const headers: Record<string, string | string[]> = {};
    out.headers.forEach((v, k) => { headers[k] = v; });
    res.writeHead(out.status, headers);
    if (!out.body || req.method === 'HEAD') { res.end(); return; }
    const nodeStream = Readable.fromWeb(out.body as any);
    nodeStream.on('error', () => res.destroy());
    req.on('close', () => nodeStream.destroy());
    nodeStream.pipe(res);
  } catch (e) {
    console.error('[shuela] request failed', e);
    if (!res.headersSent) res.writeHead(500, { 'content-type': 'application/json' });
    res.end('{"error":{"code":"internal"}}');
  }
}

const port = Number(env.SHUELA_PORT ?? 19443);
const host = env.SHUELA_HOST ?? '0.0.0.0';
const cert = env.SHUELA_TLS_CERT, key = env.SHUELA_TLS_KEY;
const server = cert && key ? createHttps({ cert: readFileSync(cert), key: readFileSync(key) }, handle) : createHttp(handle);
server.keepAliveTimeout = 65_000;
server.headersTimeout = 70_000;
server.requestTimeout = 0; // long video uploads
server.listen(port, host, () => console.log(`[shuela] listening on ${cert ? 'https' : 'http'}://${host}:${port}`));

// Job loop (results at exactly 24 h, broadcasts, reminders) — survives restarts via the jobs table.
let running = false;
setInterval(async () => {
  if (running) return;
  running = true;
  try { await app.tick(); } catch (e) { console.error('[shuela] tick', e); } finally { running = false; }
}, 5_000).unref();
setTimeout(() => app.tick().catch(() => {}), 2_000);
// Nightly backup at ~03:00 server time.
setInterval(() => { if (new Date().getHours() === 3 && new Date().getMinutes() < 1) backup().catch((e) => console.error('[shuela] backup', e)); }, 60_000).unref();

for (const sig of ['SIGTERM', 'SIGINT'] as const) process.on(sig, () => { server.close(); db.close(); process.exit(0); });
