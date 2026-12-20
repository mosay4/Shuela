import { test } from 'node:test';
import assert from 'node:assert/strict';
import { world, call, student, admin, course, paymentMethod, subscribe, watch, publishExam, answers, DAY, HOUR } from '../helpers.ts';

async function enableFarouq(w: any, a: string) {
  await call(w, 'PUT', '/api/v1/admin/settings/farouq', { token: a, body: { value: { enabled: true, kind: 'anthropic', model: 'test-model', apiKey: 'sk-test-secret-1234' } } });
}

test('Farouq is disabled honestly until the owner configures a provider; the key is never returned', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'مرحبا' } })).json.error.code, 'farouq_disabled');
  await enableFarouq(w, a);
  const got = await call(w, 'GET', '/api/v1/admin/settings/farouq', { token: a });
  assert.equal(got.json.value.apiKey, '••••1234');
  // Saving the masked value keeps the real key.
  await call(w, 'PUT', '/api/v1/admin/settings/farouq', { token: a, body: { value: { apiKey: '••••1234', model: 'test-model-2' } } });
  const raw = await w.db.get<any>("SELECT value FROM settings WHERE key = 'farouq'");
  assert.equal(JSON.parse(raw.value).apiKey, 'sk-test-secret-1234');
  const r = await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'كيف أحدد جمهوري؟', context: { lessonId: co.lessons[0], second: 95 } } });
  assert.equal(r.status, 200);
  assert.match(w.aiCalls[0].system, /تحليل الجمهور/, 'transcript of the paused moment retrieved');
});

test('conversations are isolated per student and per course; expired course chat is hidden but kept', async () => {
  const w = await world();
  const a = await admin(w);
  await enableFarouq(w, a);
  const c1 = await course(w, a), c2 = await course(w, a);
  const m = await paymentMethod(w, a);
  const s1 = await student(w), s2 = await student(w);
  await subscribe(w, s1, a, c1.id, m);
  await subscribe(w, s2, a, c1.id, m);
  await call(w, 'POST', `/api/v1/farouq/${c1.id}/messages`, { token: s1.token, body: { text: 'سري للطالب الأول' } });
  const other = await call(w, 'GET', `/api/v1/farouq/${c1.id}/messages`, { token: s2.token });
  assert.equal(other.json.items.length, 0);
  assert.equal((await call(w, 'GET', `/api/v1/farouq/${c2.id}/messages`, { token: s1.token })).json.error.code, 'farouq_not_subscribed');
  w.clock.advance(31 * DAY);
  assert.equal((await call(w, 'GET', `/api/v1/farouq/${c1.id}/messages`, { token: s1.token })).json.error.code, 'farouq_expired');
  await subscribe(w, s1, a, c1.id, m);
  assert.equal((await call(w, 'GET', `/api/v1/farouq/${c1.id}/messages`, { token: s1.token })).json.items.length, 2);
});

test('acceptance: two courses, exam open → Farouq blocked everywhere, frozen draft unblocks the other course, renewal re-locks until submit', async () => {
  const w = await world();
  const a = await admin(w);
  await enableFarouq(w, a);
  const c1 = await course(w, a), c2 = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, c1.id, m);
  w.clock.advance(10 * DAY);
  await subscribe(w, s, a, c2.id, m);
  await publishExam(w, a, c1.id);
  for (const l of c1.lessons) await watch(w, s.token, l, 0, 600);
  const at = await call(w, 'POST', `/api/v1/exam/${c1.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  // Leaves without submitting (app closed and reopened = same server state).
  for (const c of [c1.id, c2.id]) assert.equal((await call(w, 'POST', `/api/v1/farouq/${c}/messages`, { token: s.token, body: { text: 'سؤال' } })).json.error.code, 'farouq_exam_in_progress');
  // c1 expires (c2 still active): draft frozen, Farouq works in c2 only.
  const sub1 = await w.db.get<any>('SELECT ends_at FROM subscriptions WHERE course_id = ?', [c1.id]);
  w.clock.set(sub1.ends_at + HOUR);
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${c2.id}/messages`, { token: s.token, body: { text: 'سؤال' } })).status, 200);
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${c1.id}/messages`, { token: s.token, body: { text: 'سؤال' } })).json.error.code, 'farouq_expired');
  await subscribe(w, s, a, c1.id, m);
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${c2.id}/messages`, { token: s.token, body: { text: 'سؤال' } })).json.error.code, 'farouq_exam_in_progress');
  await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 20) } });
  // Back immediately after submission, without waiting for the result.
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${c2.id}/messages`, { token: s.token, body: { text: 'سؤال' } })).status, 200);
});

test('deleting memory is real and is not rebuilt from older history (also from a new device)', async () => {
  const w = await world();
  const a = await admin(w);
  await enableFarouq(w, a);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'أجد صعوبة في الإعلانات الممولة' } });
  assert.match((await w.db.get<any>('SELECT summary FROM farouq_memory'))!.summary, /الإعلانات/);
  await call(w, 'DELETE', `/api/v1/farouq/${co.id}/memory`, { token: s.token });
  assert.equal((await w.db.get<any>('SELECT summary FROM farouq_memory'))!.summary, '');
  w.clock.advance(60_000);
  await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'سؤال جديد' } });
  const mem = (await w.db.get<any>('SELECT summary FROM farouq_memory'))!.summary;
  assert.doesNotMatch(mem, /الإعلانات/);
  assert.doesNotMatch(w.aiCalls.at(-1)!.system, /الإعلانات الممولة/);
  // History still visible (memory ≠ history), until the student deletes it too.
  assert.equal((await call(w, 'GET', `/api/v1/farouq/${co.id}/messages`, { token: s.token })).json.items.length, 4);
  await call(w, 'DELETE', `/api/v1/farouq/${co.id}/messages`, { token: s.token });
  assert.equal((await call(w, 'GET', `/api/v1/farouq/${co.id}/messages`, { token: s.token })).json.items.length, 0);
});

test('daily limit is enforced with a clear message', async () => {
  const w = await world();
  const a = await admin(w);
  await enableFarouq(w, a);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  const d = await call(w, 'GET', '/api/v1/admin/control/draft', { token: a });
  const sv = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a, body: { revision: d.json.revision, data: { rules: { 'farouq.dailyMessages': 1 } } } });
  await call(w, 'POST', '/api/v1/admin/control/publish', { token: a, body: { revision: sv.json.revision } });
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'أ' } })).status, 200);
  assert.equal((await call(w, 'POST', `/api/v1/farouq/${co.id}/messages`, { token: s.token, body: { text: 'ب' } })).json.error.code, 'farouq_limit');
});
