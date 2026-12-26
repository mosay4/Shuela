// Test harness: in-memory SQLite, controllable clock, memory storage, fake AI provider.
import { resolve, dirname } from 'node:path';
import { generateKeyPairSync } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { NodeSqliteDb, migrate } from '../src/db/db.ts';
import { MemoryStorage } from '../src/lib/storage.ts';
import { OutboxMail } from '../src/services/mail.ts';
import { TestClock, type Deps } from '../src/context.ts';
import { createApp } from '../src/app.ts';
import { createAdmin } from '../src/services/auth.ts';
import { resetLimits } from '../src/services/ratelimit.ts';
import { clearCatalogCache } from '../src/services/catalog.ts';
import type { AiProviderFactory, ChatRequest } from '../src/services/ai.ts';

const HERE = dirname(fileURLToPath(import.meta.url));
export const HOUR = 3_600_000;
export const DAY = 24 * HOUR;

const CERT_KEY = generateKeyPairSync('ec', { namedCurve: 'P-256' }).privateKey.export({ type: 'pkcs8', format: 'pem' }) as string;

export interface World { deps: Deps; clock: TestClock; db: NodeSqliteDb; app: ReturnType<typeof createApp>; aiCalls: ChatRequest[]; storage: MemoryStorage }

export async function world(): Promise<World> {
  resetLimits();
  clearCatalogCache();
  const db = new NodeSqliteDb(':memory:');
  await migrate(db);
  const clock = new TestClock();
  const storage = new MemoryStorage();
  const aiCalls: ChatRequest[] = [];
  const ai: AiProviderFactory = (s) => (s.enabled && s.apiKey ? { name: 'fake', async chat(r) { aiCalls.push(r); return { text: `رد تجريبي (${r.messages.length})`, tokensIn: 100, tokensOut: 50, costMicros: 1200 }; } } : null);
  const deps: Deps = {
    db, clock, storage, mail: new OutboxMail(db, () => clock.now()), ai,
    cfg: { env: 'test', publicBaseUrl: 'https://test.shuela', mediaSecret: 'test-secret', certBaseUrl: 'https://cert.test/c/', certKeyPem: CERT_KEY, toolsKey: 'test-tools-key', uploadMaxImage: 8 << 20, uploadMaxFile: 25 << 20, uploadMaxVideo: 50 << 20, catalogPath: resolve(HERE, '../../contracts/ui_catalog.json') },
  };
  const app = createApp(deps, { storageRoot: '/tmp/shuela-test-none' });
  return { deps, clock, db, app, aiCalls, storage };
}

export async function call(w: World, method: string, path: string, opts: { token?: string; body?: unknown; form?: FormData; headers?: Record<string, string>; ip?: string } = {}) {
  const headers: Record<string, string> = { ...(opts.headers ?? {}) };
  if (opts.token) headers.authorization = `Bearer ${opts.token}`;
  let body: BodyInit | undefined;
  if (opts.form) body = opts.form;
  else if (opts.body !== undefined) { body = JSON.stringify(opts.body); headers['content-type'] = 'application/json'; }
  const res = await w.app.fetch(new Request(`https://test.shuela${path}`, { method, headers, body }), opts.ip ?? '10.0.0.1');
  const text = await res.text();
  let json: any = null;
  try { json = text ? JSON.parse(text) : null; } catch { json = text; }
  return { status: res.status, json, headers: res.headers };
}

export const device = (n = 1) => ({ fingerprint: `device-fingerprint-${n}-xxxxxxxx`, model: `Phone ${n}`, platform: 'android' });

let userSeq = 0;
export async function student(w: World, n?: number) {
  const i = n ?? ++userSeq;
  const r = await call(w, 'POST', '/api/v1/auth/register', { body: {
    fullName: `طالب رقم ${i} محمد علي`, email: `s${i}@example.com`, whatsapp: '777000' + String(i).padStart(3, '0'), countryCode: '+967',
    password: 'Passw0rd!x', passwordConfirm: 'Passw0rd!x', acceptTerms: true, device: device(i) } });
  if (r.status !== 200) throw new Error('register failed ' + JSON.stringify(r.json));
  const u = await w.db.get<any>('SELECT id FROM users WHERE email = ?', [`s${i}@example.com`]);
  return { token: r.json.token as string, id: u.id as string, email: `s${i}@example.com`, n: i };
}

export async function admin(w: World, username = 'owner') {
  await createAdmin(w.deps, username, username, 'Adm1nPass!', 'owner');
  const r = await call(w, 'POST', '/api/v1/admin/auth/login', { body: { username, password: 'Adm1nPass!' } });
  return r.json.token as string;
}

export async function course(w: World, adminToken: string, opts: { lessons?: number; durationSec?: number; prices?: any[] } = {}) {
  const co = await call(w, 'POST', '/api/v1/admin/courses', { token: adminToken, body: { titleAr: 'التسويق الإلكتروني', titleEn: 'E-marketing', level: 'beginner' } });
  const id = co.json.id;
  await call(w, 'PUT', `/api/v1/admin/courses/${id}/prices`, { token: adminToken, body: { prices: opts.prices ?? [{ currency: 'USD', price: 4000, compare: 5000, renew: 2500 }, { currency: 'YER', price: 1500000, renew: 1000000 }] } });
  const sec = await call(w, 'POST', `/api/v1/admin/courses/${id}/sections`, { token: adminToken, body: { titleAr: 'أساسيات' } });
  const lessons: string[] = [];
  for (let i = 0; i < (opts.lessons ?? 2); i++) {
    const l = await call(w, 'POST', `/api/v1/admin/courses/${id}/lessons`, { token: adminToken, body: { sectionId: sec.json.id, titleAr: `درس ${i + 1}`, durationSec: opts.durationSec ?? 600, transcript: `[00:10] مقدمة عن الجمهور المستهدف ${i}\n[01:30] تحليل الجمهور وأدواته` } });
    lessons.push(l.json.id);
    // Simulate an uploaded video file without real bytes.
    await w.db.run("UPDATE lessons SET video_kind = 'file', video_ref = 'vid' WHERE id = ?", [l.json.id]);
  }
  await call(w, 'PUT', `/api/v1/admin/courses/${id}/status`, { token: adminToken, body: { status: 'published' } });
  return { id, lessons, sectionId: sec.json.id as string };
}

export async function paymentMethod(w: World, adminToken: string) {
  const r = await call(w, 'POST', '/api/v1/admin/payment-methods', { token: adminToken, body: { nameAr: 'بنك الكريمي', nameEn: 'Kuraimi', beneficiary: 'مؤسسة اختبار', account: '0000-TEST', currencies: ['USD', 'YER', 'SAR'], active: true } });
  return r.json.id as string;
}

export function pngBytes() {
  const b = new Uint8Array(64);
  b.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  for (let i = 8; i < 64; i++) b[i] = (Math.random() * 255) | 0;
  return b;
}

export function receiptForm(bytes = pngBytes()) {
  const f = new FormData();
  f.append('file', new Blob([bytes], { type: 'image/png' }), 'receipt.png');
  return f;
}

/** Student buys and an admin approves → active subscription. */
export async function subscribe(w: World, s: { token: string }, adminToken: string, courseId: string, methodId: string) {
  const o = await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId, currency: 'USD', methodId } });
  if (o.status !== 200) throw new Error('order failed ' + JSON.stringify(o.json));
  const up = await call(w, 'POST', `/api/v1/orders/${o.json.order.id}/receipt`, { token: s.token, form: receiptForm() });
  if (up.status !== 200) throw new Error('receipt failed ' + JSON.stringify(up.json));
  const ap = await call(w, 'POST', `/api/v1/admin/orders/${o.json.order.id}/approve`, { token: adminToken });
  if (ap.status !== 200) throw new Error('approve failed ' + JSON.stringify(ap.json));
  return o.json.order.id as string;
}

/** Watches lessons for real: syncs in steps that respect wall-clock time. */
export async function watch(w: World, token: string, lessonId: string, from: number, to: number) {
  await call(w, 'POST', `/api/v1/lessons/${lessonId}/play`, { token });
  let t = from;
  while (t < to) {
    const end = Math.min(to, t + 120);
    w.clock.advance((end - t) * 1000);
    const r = await call(w, 'POST', '/api/v1/progress/sync', { token, body: { items: [{ lessonId, ranges: [[t, end]], position: end, duration: 600 }] } });
    if (r.status !== 200) throw new Error('sync failed ' + JSON.stringify(r.json));
    t = end;
  }
}

export async function publishExam(w: World, adminToken: string, courseId: string, tf = 10, mcq = 15) {
  for (let i = 0; i < tf; i++) await call(w, 'POST', `/api/v1/admin/courses/${courseId}/exam/questions`, { token: adminToken, body: { kind: 'tf', textAr: `سؤال صح وخطأ ${i}`, correct: i % 2 ? 't' : 'f' } });
  for (let i = 0; i < mcq; i++) await call(w, 'POST', `/api/v1/admin/courses/${courseId}/exam/questions`, { token: adminToken, body: { kind: 'mcq', textAr: `سؤال اختيار ${i}`, choices: [{ id: 'a', ar: 'أ' }, { id: 'b', ar: 'ب' }, { id: 'c', ar: 'ج' }, { id: 'd', ar: 'د' }], correct: 'c' } });
  return call(w, 'POST', `/api/v1/admin/courses/${courseId}/exam/publish`, { token: adminToken });
}

/** Builds an answer map with exactly `correctCount` correct answers using the server-side key. */
export async function answers(w: World, attemptId: string, correctCount: number) {
  const a = await w.db.get<any>('SELECT * FROM exam_attempts WHERE id = ?', [attemptId]);
  const ver = await w.db.get<any>('SELECT questions FROM exam_versions WHERE id = ?', [a.exam_version_id]);
  const qs: any[] = JSON.parse(ver.questions);
  const out: Record<string, string> = {};
  qs.forEach((q, i) => { out[q.id] = i < correctCount ? q.correct : q.choices.find((c: any) => c.id !== q.correct).id; });
  return out;
}
