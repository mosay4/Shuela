// Phone push through Firebase Cloud Messaging (HTTP v1). Every in-app notification also becomes a
// row in push_outbox; it is sent at once and retried by the job loop, so nothing is lost when the
// network or Firebase is briefly unavailable. Without the owner's service-account key nothing is queued.
import { createSign } from 'node:crypto';
import { existsSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs';
import type { Ctx, Deps } from '../context.ts';
import { bad } from '../lib/http.ts';
import { newId } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';

export interface PushMessage { token: string; title: string; body: string; image?: string | null; data: Record<string, string> }
export type PushResult = 'sent' | 'gone' | 'retry' | 'rejected';
export interface PushSender { ready(): boolean; send(m: PushMessage): Promise<PushResult>; install?(key: any): void; project?(): string | null }

const CHANNEL = 'shuela_v2';
/** Kenney «Interface Sounds» confirmation_002 (CC0), bundled in both apps. */
const SOUND = 'shuela_notify';
const MAX_AGE = 24 * 3_600_000;

export class FcmSender implements PushSender {
  private file: string;
  private key: any = null;
  private stamp = -1;
  private access: { token: string; until: number } | null = null;
  private minting: Promise<string> | null = null;
  constructor(file: string) { this.file = file; }

  /** The key file may be dropped in at any time: it is picked up without a restart. */
  private load() {
    const at = existsSync(this.file) ? statSync(this.file).mtimeMs : 0;
    if (at !== this.stamp) {
      this.stamp = at; this.access = null; this.key = null;
      try { const k = at ? JSON.parse(readFileSync(this.file, 'utf8')) : null; if (validKey(k)) this.key = k; } catch { /* unreadable → stays off */ }
    }
    return this.key;
  }
  ready() { return !!this.load(); }
  project() { return this.load()?.project_id ?? null; }
  install(key: any) {
    writeFileSync(this.file + '.new', JSON.stringify(key), { mode: 0o600 });
    renameSync(this.file + '.new', this.file);
    this.stamp = -1;
  }

  private async token(): Promise<string> {
    if (this.access && this.access.until > Date.now()) return this.access.token;
    this.minting ??= (async () => {
      const k = this.load();
      const now = Math.floor(Date.now() / 1000);
      const b64 = (x: object) => Buffer.from(JSON.stringify(x)).toString('base64url');
      const head = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({ iss: k.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })}`;
      const jwt = `${head}.${createSign('RSA-SHA256').update(head).sign(k.private_key, 'base64url')}`;
      const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', signal: AbortSignal.timeout(15_000), body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }) });
      if (!r.ok) throw new Error(`fcm auth ${r.status}`);
      const j: any = await r.json();
      this.access = { token: j.access_token, until: Date.now() + (j.expires_in - 120) * 1000 };
      return j.access_token as string;
    })().finally(() => { this.minting = null; });
    return this.minting;
  }

  async send(m: PushMessage): Promise<PushResult> {
    try {
      const auth = await this.token();
      const r = await fetch(`https://fcm.googleapis.com/v1/projects/${this.key.project_id}/messages:send`, {
        method: 'POST', signal: AbortSignal.timeout(15_000), headers: { authorization: `Bearer ${auth}`, 'content-type': 'application/json' },
        body: JSON.stringify({ message: {
          token: m.token, data: m.data, notification: { title: m.title, body: m.body },
          android: { priority: 'HIGH', ttl: '86400s', notification: { channel_id: CHANNEL, sound: SOUND, tag: m.data.id, notification_priority: 'PRIORITY_HIGH' } },
          apns: { headers: { 'apns-priority': '10' }, payload: { aps: { sound: `${SOUND}.wav` } } },
        } }),
      });
      if (r.ok) return 'sent';
      const text = await r.text();
      if (r.status === 404 || /UNREGISTERED|SENDER_ID_MISMATCH/.test(text)) return 'gone';
      if (r.status === 400) { console.error('[shuela] push rejected', text.slice(0, 200)); return /registration token/i.test(text) ? 'gone' : 'rejected'; }
      return 'retry';
    } catch (e) { console.error('[shuela] push', String((e as Error).message).slice(0, 160)); return 'retry'; }
  }
}

const validKey = (k: any) => k?.type === 'service_account' && typeof k.private_key === 'string' && typeof k.client_email === 'string' && typeof k.project_id === 'string';

/** Registers the phone of the signed-in student or administrator. */
export async function registerToken(c: Ctx, body: any) {
  const token = v.str(body.token, 'token', { min: 20, max: 4096 });
  const t = c.deps.clock.now();
  const [owner, id, hash] = c.admin ? ['admin', c.admin.id, c.admin.tokenHash] : ['user', c.user!.id, c.user!.tokenHash];
  await c.deps.db.run(`INSERT INTO push_tokens(token,owner,owner_id,session_hash,platform,created_at,updated_at) VALUES (?,?,?,?,?,?,?)
    ON CONFLICT(token) DO UPDATE SET owner = excluded.owner, owner_id = excluded.owner_id, session_hash = excluded.session_hash, updated_at = excluded.updated_at`,
    [token, owner, id, hash, v.oneOf(body.platform, 'platform', ['android', 'ios', 'web'] as const, 'android'), t, t]);
  return { ok: true, push: !!c.deps.push?.ready() };
}

export async function queuePush(deps: Deps, owner: 'user' | 'admin', ownerId: string | null, n: { id: string; title: string; body: string; link: string | null; image?: string | null }) {
  if (!deps.push?.ready()) return;
  const t = deps.clock.now();
  await deps.db.run('INSERT INTO push_outbox(id,owner,owner_id,note_id,title,body,link,image_file,next_at,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
    [newId(), owner, ownerId, n.id, n.title, n.body, n.link, n.image ?? null, t, t]);
  kick(deps);
}

const flushing = new WeakMap<Deps, Promise<void>>();
const again = new WeakSet<Deps>();
/** Starts sending now without holding the request that caused the notification. */
export function kick(deps: Deps): Promise<void> {
  const cur = flushing.get(deps);
  if (cur) { again.add(deps); return cur; }
  const run = (async () => { do { again.delete(deps); await flush(deps); } while (again.has(deps)); })()
    .catch((e) => console.error('[shuela] push flush', e)).finally(() => flushing.delete(deps));
  flushing.set(deps, run);
  return run;
}

async function flush(deps: Deps) {
  const push = deps.push;
  if (!push?.ready()) return;
  for (;;) {
    const now = deps.clock.now();
    const due = await deps.db.all<any>('SELECT * FROM push_outbox WHERE next_at <= ? ORDER BY created_at LIMIT 40', [now]);
    if (!due.length) return;
    await Promise.all(due.map(async (n) => {
      const tokens = n.owner === 'user'
        ? await deps.db.all<any>('SELECT p.token FROM push_tokens p JOIN sessions s ON s.token_hash = p.session_hash AND s.revoked_at IS NULL WHERE p.owner = ? AND p.owner_id = ?', ['user', n.owner_id])
        : await deps.db.all<any>("SELECT p.token FROM push_tokens p JOIN admin_sessions s ON s.token_hash = p.session_hash AND s.revoked_at IS NULL WHERE p.owner = 'admin' AND (? IS NULL OR p.owner_id = ?)", [n.owner_id, n.owner_id]);
      let retry = false;
      for (const { token } of tokens) {
        const r = await push.send({ token, title: n.title, body: n.body, data: { id: n.note_id, link: n.link ?? '' } });
        if (r === 'gone') await deps.db.run('DELETE FROM push_tokens WHERE token = ?', [token]);
        if (r === 'retry') retry = true;
      }
      // A repeated send carries the same tag, so a phone that already has it shows it once.
      if (!retry || now - n.created_at > MAX_AGE || n.attempts >= 12) await deps.db.run('DELETE FROM push_outbox WHERE id = ?', [n.id]);
      else await deps.db.run('UPDATE push_outbox SET attempts = attempts + 1, next_at = ? WHERE id = ?', [now + Math.min(30 * 60_000, 10_000 * 2 ** n.attempts), n.id]);
    }));
  }
}

export async function pushStatus(c: Ctx) {
  const n = async (o: string) => (await c.deps.db.get<any>('SELECT COUNT(*) n FROM push_tokens WHERE owner = ?', [o]))?.n ?? 0;
  const g = await c.deps.db.get<{ value: string }>("SELECT value FROM settings WHERE key = 'google'");
  return { ready: !!c.deps.push?.ready(), project: c.deps.push?.project?.() ?? null, students: await n('user'), admins: await n('admin'), google: !!(g && JSON.parse(g.value)?.enabled) };
}

/** Sends one real notification to the administrator's own phone. */
export async function testPush(c: Ctx) {
  if (!c.deps.push?.ready()) throw bad('push_off', 'أضف مفتاح Firebase أولًا');
  const tokens = await c.deps.db.all<any>("SELECT token FROM push_tokens WHERE owner = 'admin' AND owner_id = ?", [c.admin!.id]);
  if (!tokens.length) throw bad('no_phone', 'افتح تطبيق الإدارة على هاتفك واسمح بالإشعارات أولًا');
  const res = await Promise.all(tokens.map((t) => c.deps.push!.send({ token: t.token, title: 'إشعار تجريبي من شعلة', body: 'الإشعارات تعمل على هاتفك', data: { id: newId(), link: '' } })));
  if (!res.includes('sent')) throw bad('push_failed', 'لم يقبل Firebase الإرسال، تحقق من المفتاح');
  return { ok: true, sent: res.filter((x) => x === 'sent').length };
}

/** One upload for both Firebase files: the service-account key (push) or google-services.json (Google sign-in). */
export async function installFirebaseFile(c: Ctx, json: any) {
  if (validKey(json)) {
    if (!c.deps.push?.install) throw bad('push_unavailable');
    c.deps.push.install(json);
    return { kind: 'push', project: json.project_id };
  }
  if (Array.isArray(json?.client)) {
    const clients = json.client.flatMap((x: any) => [...(x.oauth_client ?? []), ...(x.services?.appinvite_service?.other_platform_oauth_client ?? [])]);
    const web = clients.find((x: any) => x.client_type === 3)?.client_id;
    if (!web) throw bad('google_not_enabled', 'هذا الملف لا يحتوي على تسجيل Google. فعّل Google من Firebase ثم نزّل الملف من جديد');
    const value = { enabled: true, serverClientId: web, clientIds: [...new Set(clients.map((x: any) => String(x.client_id)))] };
    await c.deps.db.run("INSERT INTO settings(key,value,updated_by,updated_at) VALUES ('google',?,?,?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_by = excluded.updated_by, updated_at = excluded.updated_at", [JSON.stringify(value), c.admin!.id, c.deps.clock.now()]);
    return { kind: 'google', project: json.project_info?.project_id ?? null };
  }
  throw bad('firebase_file', 'هذا ليس ملفًا من Firebase');
}
