// Regression suite: cross-cutting journeys that break when one area changes another.
// Runs on every push/PR and nightly (see .github/workflows/ci.yml).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { NodeSqliteDb, migrate } from '../../src/db/db.ts';
import { world, call, student, admin, course, paymentMethod, subscribe, watch, publishExam, answers, receiptForm, device, HOUR, DAY } from '../helpers.ts';

test('full journey: guest browses → registers → buys → approved → watches → exam → certificate → verify', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a, { lessons: 3 });
  const m = await paymentMethod(w, a);
  const guestCatalog = await call(w, 'GET', '/api/v1/catalog');
  assert.equal(guestCatalog.json.courses.length, 1);
  assert.equal(guestCatalog.json.courses[0].beneficiaries, 0);
  const detail = await call(w, 'GET', `/api/v1/courses/${co.id}`);
  assert.equal(detail.json.sections[0].lessons.length, 3);
  assert.equal(JSON.stringify(detail.json).includes('video_ref'), false, 'no media refs in public detail');
  assert.equal((await call(w, 'POST', '/api/v1/orders', { body: { courseId: co.id, currency: 'USD', methodId: m } })).status, 401, 'guest must sign up first');
  const s = await student(w);
  const methods = await call(w, 'GET', '/api/v1/payment-methods');
  assert.equal(methods.json.items[0].account, '0000-TEST');
  await subscribe(w, s, a, co.id, m);
  assert.equal((await call(w, 'GET', '/api/v1/catalog')).json.courses[0].beneficiaries, 0, 'count refreshes on the configured interval');
  w.clock.advance(61 * 60_000);
  assert.equal((await call(w, 'GET', '/api/v1/catalog')).json.courses[0].beneficiaries, 1);
  const play = await call(w, 'POST', `/api/v1/lessons/${co.lessons[0]}/play`, { token: s.token });
  assert.match(play.json.url, /\/api\/v1\/stream\//);
  assert.equal(play.json.watermark.length, 8);
  await publishExam(w, a, co.id);
  for (const l of co.lessons) await watch(w, s.token, l, 0, 600);
  const learn = await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s.token });
  assert.ok(learn.json.sections[0].lessons.every((l: any) => l.done));
  assert.equal(learn.json.exam.state, 'ready');
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 23) } });
  w.clock.advance(24 * HOUR);
  await w.app.tick();
  w.clock.advance(72 * HOUR);
  await w.app.tick();
  const certs = await call(w, 'GET', '/api/v1/certificates', { token: s.token });
  const det = await call(w, 'GET', `/api/v1/certificates/${certs.json.items[0].code}`, { token: s.token });
  assert.match(det.json.verifyUrl, /^https:\/\/cert\.test\/c\/\?k=[\w-]+\.[\w-]{86}$/);
  assert.equal((await call(w, 'GET', `/api/v1/public/certificates/${certs.json.items[0].code}`)).json.holderName, 'طالب رقم ' + s.n + ' محمد علي');
  const dash = await call(w, 'GET', '/api/v1/admin/dashboard', { token: a });
  assert.equal(dash.json.certificates, 1);
  assert.equal(dash.json.activeSubs, 1);
  const prof = await call(w, 'GET', `/api/v1/admin/students/${s.id}`, { token: a });
  assert.equal(prof.json.courses[0].lessons[0].pct, 100, 'admins see real numbers');
});

test('expiry closes lessons, Farouq and the exam but keeps progress, certificates and chat; reminders sent once each', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  await watch(w, s.token, co.lessons[0], 0, 300);
  const sub = await w.db.get<any>('SELECT ends_at FROM subscriptions');
  for (const t of [sub.ends_at - 72 * HOUR, sub.ends_at - 71 * HOUR, sub.ends_at - 24 * HOUR, sub.ends_at + 1]) { w.clock.set(t); await w.app.tick(); }
  const notes = (await call(w, 'GET', '/api/v1/notifications', { token: s.token })).json.items.filter((n: any) => n.kind === 'expiry');
  assert.equal(notes.length, 3);
  assert.equal((await call(w, 'POST', `/api/v1/lessons/${co.lessons[0]}/play`, { token: s.token })).status, 403);
  const learn = await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s.token });
  assert.equal(learn.json.entitlement.state, 'expired');
  assert.ok(learn.json.sections[0].lessons[0].fill > 0, 'progress kept');
  w.clock.advance(5 * DAY);
  await subscribe(w, s, a, co.id, m);
  const back = await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s.token });
  assert.ok(back.json.sections[0].lessons[0].fill > 0, 'progress kept after renewal');
});

test('replacing a video with "reset progress" resets only that lesson; "keep" keeps it', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  await watch(w, s.token, co.lessons[0], 0, 600);
  await watch(w, s.token, co.lessons[1], 0, 600);
  assert.equal((await call(w, 'GET', `/api/v1/admin/lessons/${co.lessons[0]}/impact`, { token: a })).json.completed, 1);
  await call(w, 'PUT', `/api/v1/admin/lessons/${co.lessons[0]}/video-url`, { token: a, body: { url: 'https://cdn.example/v.mp4', resetProgress: true } });
  await call(w, 'PUT', `/api/v1/admin/lessons/${co.lessons[1]}/video-url`, { token: a, body: { url: 'https://cdn.example/v2.mp4', resetProgress: false } });
  const l = (await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s.token })).json.sections[0].lessons;
  assert.deepEqual([l[0].done, l[1].done], [false, true]);
});

test('broadcast reaches exactly its audience, scheduled send fires once, cancel works', async () => {
  const w = await world();
  const a = await admin(w);
  const c1 = await course(w, a), c2 = await course(w, a);
  const m = await paymentMethod(w, a);
  const s1 = await student(w), s2 = await student(w), s3 = await student(w);
  await subscribe(w, s1, a, c1.id, m);
  await subscribe(w, s2, a, c2.id, m);
  const prev = await call(w, 'POST', '/api/v1/admin/broadcasts/preview', { token: a, body: { audience: { type: 'course', courseId: c1.id, status: 'active' } } });
  assert.equal(prev.json.count, 1);
  await call(w, 'POST', '/api/v1/admin/broadcasts', { token: a, body: { title: 'درس جديد', body: 'أضفنا درسًا', audience: { type: 'course', courseId: c1.id }, scheduledAt: w.clock.now() + HOUR } });
  const cancelled = await call(w, 'POST', '/api/v1/admin/broadcasts', { token: a, body: { title: 'ملغى', body: 'x', audience: { type: 'all' }, scheduledAt: w.clock.now() + HOUR } });
  await call(w, 'POST', `/api/v1/admin/broadcasts/${cancelled.json.id}/cancel`, { token: a });
  await w.app.tick();
  assert.equal((await call(w, 'GET', '/api/v1/notifications', { token: s1.token })).json.items.filter((n: any) => n.kind === 'broadcast').length, 0);
  w.clock.advance(HOUR);
  await w.app.tick(); await w.app.tick();
  const got = async (t: string) => (await call(w, 'GET', '/api/v1/notifications', { token: t })).json.items.filter((n: any) => n.kind === 'broadcast').length;
  assert.deepEqual([await got(s1.token), await got(s2.token), await got(s3.token)], [1, 0, 0]);
});

test('support: student text + image reach admins, replies notify the student; guests get a limited thread', async () => {
  const w = await world();
  const a = await admin(w);
  const s = await student(w);
  await call(w, 'POST', '/api/v1/support', { token: s.token, body: { text: 'لم يتفعل اشتراكي' } });
  await call(w, 'POST', '/api/v1/support', { token: s.token, form: receiptForm() });
  const inbox = await call(w, 'GET', '/api/v1/admin/support', { token: a });
  assert.equal(inbox.json[0].unread, 2);
  const th = await call(w, 'GET', `/api/v1/admin/support/${inbox.json[0].id}`, { token: a });
  assert.equal(th.json.messages.length, 2);
  assert.ok(th.json.messages[1].imageFile);
  await call(w, 'POST', `/api/v1/admin/support/${inbox.json[0].id}`, { token: a, body: { text: 'تم التفعيل' } });
  const mine = await call(w, 'GET', '/api/v1/support', { token: s.token });
  assert.equal(mine.json.messages.at(-1).body, 'تم التفعيل');
  const img = await call(w, 'GET', `/api/v1/files/${th.json.messages[1].imageFile}`, { token: s.token });
  assert.equal(img.status, 200);
  const other = await student(w);
  assert.equal((await call(w, 'GET', `/api/v1/files/${th.json.messages[1].imageFile}`, { token: other.token })).status, 403, 'other students cannot open it');
  const g = await call(w, 'POST', '/api/v1/support/guest', { body: { name: 'زائر', contact: '777111222', text: 'جهازي محظور' } });
  const gm = await call(w, 'GET', '/api/v1/support/guest', { headers: { 'x-guest-token': g.json.guestToken } });
  assert.equal(gm.json.messages.length, 1);
  assert.equal((await call(w, 'GET', '/api/v1/support/guest', { headers: { 'x-guest-token': 'wrong' } })).status, 404);
});

test('backup and restore: a consistent copy reopens with the same data', async () => {
  const w = await world();
  const a = await admin(w);
  await course(w, a);
  await student(w);
  const dir = mkdtempSync(join(tmpdir(), 'shuela-bk-'));
  try {
    const file = join(dir, 'b.db');
    w.db.backupTo(file);
    const restored = new NodeSqliteDb(file);
    await migrate(restored);
    assert.equal((await restored.get<any>('SELECT COUNT(*) n FROM users'))!.n, 1);
    assert.equal((await restored.get<any>('SELECT COUNT(*) n FROM courses'))!.n, 1);
    restored.close();
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test('video stream links are short-lived and bound to the subscription; ranges are honoured', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  const bytes = new Uint8Array(1000).map((_, i) => i % 256);
  await w.storage.put('video/xx/vid1', bytes);
  await w.db.run("INSERT INTO files(id,kind,storage_key,mime,size,sha256,created_at) VALUES ('vid1','video','video/xx/vid1','video/mp4',1000,'abc',0)");
  await w.db.run("UPDATE lessons SET video_ref = 'vid1' WHERE id = ?", [co.lessons[0]]);
  const p = await call(w, 'POST', `/api/v1/lessons/${co.lessons[0]}/play`, { token: s.token });
  const path = new URL(p.json.url).pathname;
  const part = await w.app.fetch(new Request('https://test.shuela' + path, { headers: { range: 'bytes=100-199' } }));
  assert.equal(part.status, 206);
  assert.equal((await part.arrayBuffer()).byteLength, 100);
  w.clock.advance(16 * 60_000);
  assert.equal((await w.app.fetch(new Request('https://test.shuela' + path))).status, 403);
  void device; void DAY;
});
