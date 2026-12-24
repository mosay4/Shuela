// Owner round 24-12: push, refused payment, methods without currencies, delayed certificates, fast uploads.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createPublicKey, verify } from 'node:crypto';
import { existsSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { world, call, student, admin, course, paymentMethod, subscribe, watch, answers, receiptForm, HOUR, DAY, type World } from '../helpers.ts';
import { createApp } from '../../src/app.ts';
import { kick, type PushMessage, type PushResult } from '../../src/services/push.ts';
import { publicKeyJwk } from '../../src/services/certificates.ts';
import { cleanScreen, cleanSpeech, readNext } from '../../src/services/video_reader.ts';
import { startsFast } from '../../src/services/uploads.ts';

function phone(w: World, answer: () => PushResult = () => 'sent') {
  const got: PushMessage[] = [];
  w.deps.push = { ready: () => true, async send(m) { got.push(m); return answer(); } };
  return got;
}
const reg = (w: World, token: string, t: string, path = '/api/v1/me/push-token') => call(w, 'POST', path, { token, body: { token: t.padEnd(24, 'x'), platform: 'android' } });
const J = (r: { json: any }) => r.json;

async function base(w: World) { const a = await admin(w); const co = await course(w, a); const m = await paymentMethod(w, a); const s = await student(w); return { a, co, m, s }; }

test('a refused receipt reaches the phone at once, shows on home, and the course can be bought again', async () => {
  const w = await world(); const { a, co, m, s } = await base(w); const got = phone(w);
  assert.equal(J(await reg(w, s.token, 'student-phone')).push, true);
  await reg(w, a, 'admin-phone', '/api/v1/admin/push-token');
  const o = J(await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency: 'YER', methodId: m } })).order;
  await call(w, 'POST', `/api/v1/orders/${o.id}/receipt`, { token: s.token, form: receiptForm() });
  await kick(w.deps);
  assert.deepEqual(got.map((x) => [x.token.slice(0, 11), x.data.link]), [['admin-phone', `orders/${o.id}`]]);
  assert.equal((await call(w, 'POST', `/api/v1/admin/orders/${o.id}/reject`, { token: a, body: {} })).status, 200);
  await kick(w.deps);
  assert.match(got[1].token, /^student-phone/);
  assert.equal(got[1].title, 'تم رفض عملية الدفع');
  assert.equal(got[1].data.link, `course_details:${co.id}`);
  let home = J(await call(w, 'GET', '/api/v1/me/home', { token: s.token }));
  assert.deepEqual([home.orders.length, home.rejected.length, home.rejected[0].courseId], [0, 1, co.id]);
  assert.equal(J(await call(w, 'GET', `/api/v1/courses/${co.id}`, { token: s.token })).personal.state, 'none');
  await subscribe(w, s, a, co.id, m);
  home = J(await call(w, 'GET', '/api/v1/me/home', { token: s.token }));
  assert.equal(home.rejected.length, 0);
});

test('push: signed-out phones stop, dead tokens are removed, a failed send is retried, once per event', async () => {
  const w = await world(); const { a, s } = await base(w); let reply: PushResult = 'retry'; const got = phone(w, () => reply);
  await reg(w, s.token, 'phone-one');
  const send = () => call(w, 'POST', `/api/v1/admin/students/${s.id}/notify`, { token: a, body: { title: 'مرحبًا', body: 'نص' } });
  await send(); await kick(w.deps);
  assert.equal(got.length, 1);
  reply = 'sent'; w.clock.advance(11_000); await w.app.tick();
  assert.equal(got.length, 2); assert.equal(got[0].data.id, got[1].data.id);
  w.clock.advance(HOUR); await w.app.tick(); assert.equal(got.length, 2);
  reply = 'gone'; await send(); await kick(w.deps);
  assert.equal((await w.db.all('SELECT 1 FROM push_tokens')).length, 0);
  reply = 'sent'; await reg(w, s.token, 'phone-two'); await call(w, 'POST', '/api/v1/auth/logout', { token: s.token });
  await send(); await kick(w.deps); assert.equal(got.length, 3, 'nothing after signing out');
  assert.equal((await reg(w, s.token, 'phone-two')).status, 401);
});

test('a broadcast reaches every student phone once', async () => {
  const w = await world(); const { a, s } = await base(w); const s2 = await student(w); const got = phone(w);
  await reg(w, s.token, 'one'); await reg(w, s2.token, 'two');
  await call(w, 'POST', '/api/v1/admin/broadcasts', { token: a, body: { title: 'عرض', body: 'خصم اليوم', audience: { type: 'all' } } });
  await w.app.tick(); await kick(w.deps); await w.app.tick(); await kick(w.deps);
  assert.deepEqual(got.map((x) => x.token.slice(0, 3)).sort(), ['one', 'two']);
});

test('methods stay the same for every currency; one without transfer details cannot be used; bad Firebase files are refused', async () => {
  const w = await world(); const { a, co, s } = await base(w);
  const id = J(await call(w, 'POST', '/api/v1/admin/payment-methods', { token: a, body: { nameAr: 'شبكة محلية', kind: 'network', logos: ['najm', 'emtiaz'], account: '777', active: true } })).id;
  const list = J(await call(w, 'GET', '/api/v1/payment-methods')).items;
  const net = list.find((x: any) => x.id === id);
  assert.deepEqual([net.kind, net.logos, net.ready], ['network', ['najm', 'emtiaz'], true]);
  for (const currency of ['USD', 'YER']) assert.equal((await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency, methodId: id } })).status, 200);
  assert.equal(J(await call(w, 'POST', '/api/v1/admin/payment-methods', { token: a, body: { nameAr: 'بلا بيانات', active: true } })).error.code, 'method_incomplete');
  assert.equal(J(await call(w, 'POST', '/api/v1/admin/firebase-file', { token: a, body: { client: [{ oauth_client: [] }] } })).error.code, 'google_not_enabled');
  const g = await call(w, 'POST', '/api/v1/admin/firebase-file', { token: a, body: { client: [{ oauth_client: [{ client_id: 'and.apps', client_type: 1 }, { client_id: 'web.apps', client_type: 3 }] }] } });
  assert.equal(J(g).kind, 'google');
  const cfg = J(await call(w, 'GET', '/api/v1/auth/config'));
  assert.deepEqual([cfg.googleEnabled, cfg.googleServerClientId], [true, 'web.apps']);
});

async function examOf(w: World, a: string, courseId: string, n: number) {
  for (let i = 0; i < n; i++) await call(w, 'POST', `/api/v1/admin/courses/${courseId}/exam/questions`, { token: a, body: { kind: 'mcq', textAr: `س${i}`, choices: [{ id: 'a', ar: '1' }, { id: 'b', ar: '2' }, { id: 'c', ar: '3' }].slice(0, 2 + (i % 2)), correct: 'b' } });
  return call(w, 'POST', `/api/v1/admin/courses/${courseId}/exam/publish`, { token: a });
}

test('free exam size, submit notice, result notice, certificate by hand with the typed name and a signed QR', async () => {
  const w = await world(); const { a, co, m, s } = await base(w); const got = phone(w);
  assert.equal(J(await call(w, 'POST', `/api/v1/admin/courses/${co.id}/exam/publish`, { token: a })).error.code, 'exam_empty');
  assert.equal((await examOf(w, a, co.id, 3)).status, 200);
  assert.equal(J(await call(w, 'GET', `/api/v1/admin/courses/${co.id}/exam`, { token: a })).status.changed, false);
  await subscribe(w, s, a, co.id, m); await reg(w, s.token, 'phone');
  for (const l of co.lessons) await watch(w, s.token, l, 0, 150);
  const at = J(await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } }));
  assert.equal(at.total, 3);
  await call(w, 'POST', `/api/v1/attempts/${at.id}/submit`, { token: s.token, body: { answers: await answers(w, at.id, 3) } });
  await kick(w.deps);
  assert.match(got.at(-1)!.body, /فور الانتهاء من تصحيحها/);
  assert.match(J(await call(w, 'GET', '/api/v1/admin/feed', { token: a }))[0].title, /^نجح/);
  assert.equal((await call(w, 'PUT', '/api/v1/admin/exam-settings', { token: a, body: { certDelayHours: 48, resultDelayHours: 12 } })).status, 200);
  assert.deepEqual(J(await call(w, 'GET', '/api/v1/admin/exam-settings', { token: a })), { resultDelayHours: 12, certDelayHours: 48, passPct: 70, attempts: 2 });
  const p = J(await call(w, 'GET', '/api/v1/admin/certificate-students', { token: a }));
  assert.deepEqual([p.length, p[0].code, p[0].dueAt > w.clock.now()], [1, null, true]);
  const code = J(await call(w, 'POST', `/api/v1/admin/certificate-students/${at.id}/issue`, { token: a, body: { holderName: 'سالم أحمد الحمدي' } })).code;
  assert.ok(code); await kick(w.deps);
  assert.deepEqual(got.slice(-2).map((x) => x.data.link), [`result:${at.id}`, `certificate:${code}`]);
  assert.match(got.at(-1)!.body, /عزيزي لقد تم تسليم شهادتك متمنين لك كامل التوفيق والنجاح/);
  assert.equal((await call(w, 'POST', `/api/v1/admin/certificate-students/${at.id}/issue`, { token: a, body: {} })).status, 400);
  const d = J(await call(w, 'GET', `/api/v1/certificates/${code}`, { token: s.token }));
  assert.equal(d.certificate.holderName, 'سالم أحمد الحمدي');
  const [payload, sig] = new URL(d.verifyUrl).searchParams.get('k')!.split('.');
  assert.deepEqual(Buffer.from(payload, 'base64url').toString().split('\n').slice(1, 4), [code, '20270101', 'سالم أحمد الحمدي']);
  const key = createPublicKey({ key: publicKeyJwk(w.deps.cfg.certKeyPem) as any, format: 'jwk' });
  const ok = (x: string) => verify('sha256', Buffer.from(x), { key, dsaEncoding: 'ieee-p1363' }, Buffer.from(sig, 'base64url'));
  assert.deepEqual([ok(payload), ok(payload + 'A')], [true, false]);
  assert.ok(d.verifyUrl.length < 330, 'short enough for a readable QR');
  w.clock.advance(5 * DAY); await w.app.tick();
  assert.equal((await w.db.all('SELECT 1 FROM certificates')).length, 1);
  assert.equal(J(await call(w, 'POST', `/api/v1/admin/certificates/${code}/reissue`, { token: a, body: { holderName: 'سالم أحمد' } })).code.length, 10);
});

test('reviews: average, edit, reply and delete by the administration', async () => {
  const w = await world(); const { a, co, m, s } = await base(w); const s2 = await student(w);
  assert.equal((await call(w, 'POST', `/api/v1/courses/${co.id}/reviews`, { token: s.token, body: { stars: 5 } })).status, 403);
  await subscribe(w, s, a, co.id, m); await subscribe(w, s2, a, co.id, m);
  await call(w, 'POST', `/api/v1/courses/${co.id}/reviews`, { token: s.token, body: { stars: 5, body: 'رائعة' } });
  await call(w, 'POST', `/api/v1/courses/${co.id}/reviews`, { token: s2.token, body: { stars: 4 } });
  const d = J(await call(w, 'GET', `/api/v1/courses/${co.id}`));
  assert.deepEqual([d.rating, d.ratingBreakdown[0].count], [{ avg: 4.5, count: 2 }, 1]);
  const all = J(await call(w, 'GET', '/api/v1/admin/reviews', { token: a }));
  const r = all.find((x: any) => x.stars === 4);
  await call(w, 'PUT', `/api/v1/admin/reviews/${r.id}`, { token: a, body: { stars: 3, body: 'معدّل', reply: 'شكرًا' } });
  const again = J(await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s2.token })).myReview;
  assert.deepEqual([again.stars, again.body, again.reply], [3, 'معدّل', 'شكرًا']);
  await call(w, 'DELETE', `/api/v1/admin/reviews/${r.id}`, { token: a });
  assert.equal(J(await call(w, 'GET', `/api/v1/courses/${co.id}`)).rating.avg, 5);
});

test('video in parallel pieces: any order, resumable, exact bytes; then downloadable only by a subscriber', async () => {
  const w = await world(); const { a, co, m, s } = await base(w);
  const root = mkdtempSync(join(tmpdir(), 'shuela-t-'));
  try {
    w.app = createApp(w.deps, { storageRoot: root });
    const atom = (t: string, n: number) => { const b = Buffer.alloc(n, 7); b.writeUInt32BE(n, 0); b.write(t, 4, 'latin1'); return b; };
    const ftyp = atom('ftyp', 16); ftyp.write('isom', 8, 'latin1');
    const file = Buffer.concat([ftyp, atom('moov', 100), atom('mdat', 5_000_000)]);
    const put = (id: string, i: number, b: Buffer) => w.app.fetch(new Request(`https://test.shuela/api/v1/admin/uploads-session/${id}/${i}`, { method: 'PUT', headers: { authorization: `Bearer ${a}` }, body: new Uint8Array(b) }));
    const u = J(await call(w, 'POST', `/api/v1/admin/lessons/${co.lessons[0]}/uploads`, { token: a, body: { size: file.length } }));
    const part = (i: number) => file.subarray(i * u.chunkSize, (i + 1) * u.chunkSize);
    for (const i of [2, 0]) assert.equal((await put(u.id, i, part(i))).status, 200);
    assert.equal((await put(u.id, 1, part(1).subarray(5))).status, 400);
    assert.deepEqual(J(await call(w, 'POST', `/api/v1/admin/uploads-session/${u.id}/finish`, { token: a })), { done: false, received: [0, 2] });
    await put(u.id, 1, part(1));
    const fin = J(await call(w, 'POST', `/api/v1/admin/uploads-session/${u.id}/finish`, { token: a }));
    assert.deepEqual([fin.done, fin.size], [true, file.length]);
    const f = await w.db.get<any>('SELECT storage_key, sha256 FROM files WHERE id = ?', [fin.fileId]);
    assert.equal(f.sha256, (await import('node:crypto')).createHash('sha256').update(file).digest('hex'));
    assert.equal(startsFast(join(root, f.storage_key)), true);
    assert.equal(existsSync(join(root, 'video', 'incoming', `${u.id}.part`)), false);
    assert.equal((await call(w, 'POST', `/api/v1/lessons/${co.lessons[0]}/download`, { token: s.token })).status, 403);
    await subscribe(w, s, a, co.id, m);
    const d = J(await call(w, 'POST', `/api/v1/lessons/${co.lessons[0]}/download`, { token: s.token }));
    assert.deepEqual([d.size, d.version], [file.length, fin.fileId]);
    // Farouq learns the video, and a question about it brings the text to the model.
    await readNext(w.deps, root, async () => ({ text: '[00:05] سر النجاح هو قاعدة الثلاثين ثانية\n[00:20] مكتوب على الشاشة: خطة المحتوى', note: '' }));
    await call(w, 'PUT', '/api/v1/admin/settings/farouq', { token: a, body: { value: { enabled: true, apiKey: 'k', model: 'm', kind: 'anthropic' } } });
    await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'ما هي قاعده الثلاثين؟' } });
    assert.match(w.aiCalls.at(-1)!.system, /قاعدة الثلاثين ثانية/);
    await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'لخص لي', context: { lessonId: co.lessons[0], second: 3 } } });
    assert.match(w.aiCalls.at(-1)!.system, /مكتوب على الشاشة: خطة المحتوى/);
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('invented and repeated lines never reach Farouq; repeated slides are kept once', () => {
  const L = (xs: string[]) => xs.map((text, i) => ({ sec: i * 30, text }));
  assert.deepEqual(cleanSpeech(L(['اشتركوا في القناة', 'أهلًا بكم في الدرس', 'أهلًا بكم في الدرس', '[موسيقى]'])).map((x) => x.text), ['أهلًا بكم في الدرس']);
  assert.equal(cleanSpeech(L(Array(6).fill('وقلت لك أن تقوم بعمل'))).length, 0);
  const s = cleanScreen(L(['خطة المحتوى الأسبوعية', 'خطة المحتوى الأسبوعية', 'a . | ~ b', 'قياس النتائج والتحويل']));
  assert.deepEqual(s.map((x) => x.sec), [0, 90]);
});

test('Farouq pop-out text and timing come from the administration', async () => {
  const w = await world(); const a = await admin(w);
  assert.equal(J(await call(w, 'GET', '/api/v1/catalog')).farouqPopup.enabled, true);
  await call(w, 'PUT', '/api/v1/admin/settings/farouq_popup', { token: a, body: { value: { enabled: true, texts: ['اسألني عن الدرس'], everySec: 60, showSec: 6 } } });
  assert.deepEqual(J(await call(w, 'GET', '/api/v1/catalog')).farouqPopup, { enabled: true, texts: ['اسألني عن الدرس'], everySec: 60, showSec: 6 });
  assert.equal((await call(w, 'PUT', '/api/v1/admin/settings/farouq_popup', { token: a, body: { value: { everySec: 1 } } })).status, 400);
});
