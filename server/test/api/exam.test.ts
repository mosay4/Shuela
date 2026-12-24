import { test } from 'node:test';
import assert from 'node:assert/strict';
import { world, call, student, admin, course, paymentMethod, subscribe, watch, publishExam, answers, HOUR, DAY, type World } from '../helpers.ts';

async function ready(w: World, opts: { lessons?: number } = {}) {
  const a = await admin(w);
  const co = await course(w, a, { lessons: opts.lessons ?? 2 });
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  assert.equal((await publishExam(w, a, co.id)).status, 200);
  return { a, co, m, s };
}
const watchAll = async (w: World, token: string, lessons: string[]) => { for (const l of lessons) await watch(w, token, l, 0, 600); };

test('skipping to the end or repeating a part does not unlock; under a quarter keeps it locked; a quarter of every video unlocks', async () => {
  const w = await world();
  const { s, co } = await ready(w);
  const [l1, l2] = co.lessons;
  await call(w, 'POST', `/api/v1/lessons/${l1}/play`, { token: s.token });
  w.clock.advance(20_000);
  await call(w, 'POST', '/api/v1/progress/sync', { token: s.token, body: { items: [{ lessonId: l1, ranges: [[0, 600]], position: 600, duration: 600 }] } });
  for (let i = 0; i < 5; i++) await watch(w, s.token, l2, 0, 60);
  assert.equal((await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token })).json.state, 'locked');
  await watch(w, s.token, l1, 0, 150); // exactly 25%
  await watch(w, s.token, l2, 0, 144); // 24%
  let st = await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token });
  assert.deepEqual([st.json.state, st.json.reason], ['locked', 'lessons']);
  const learn = await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s.token });
  assert.equal(JSON.stringify(learn.json).includes('watched_sec'), false, 'no raw numbers for students');
  await watch(w, s.token, l2, 144, 150); // 25%
  st = await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token });
  assert.equal(st.json.state, 'ready');
});

test('attempt layout is frozen on resume; double start returns the same attempt; answers never carry the key', async () => {
  const w = await world();
  const { s, co } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  assert.equal((await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: {} })).json.error.code, 'name_confirmation_required');
  const a1 = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  const a2 = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: {} });
  assert.equal(a1.json.id, a2.json.id);
  assert.equal(a1.json.total, 25);
  assert.equal(JSON.stringify(a1.json).includes('correct'), false);
  const resumed = await call(w, 'GET', `/api/v1/attempts/${a1.json.id}`, { token: s.token });
  assert.deepEqual(resumed.json.questions.map((q: any) => [q.id, q.choices.map((c: any) => c.id)]), a1.json.questions.map((q: any) => [q.id, q.choices.map((c: any) => c.id)]));
});

test('17 correct fails, result hidden until exactly 24h (even via verify), then visible once; retake keeps the same questions', async () => {
  const w = await world();
  const { s, co, a } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  const ans = await answers(w, at.json.id, 17);
  const sub = await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: ans } });
  assert.equal(sub.json.alreadySubmitted, false);
  const resend = await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: ans } });
  assert.equal(resend.json.alreadySubmitted, true);
  const row = await w.db.get<any>('SELECT * FROM exam_attempts WHERE id = ?', [at.json.id]);
  assert.equal(row.score_pct, 68);
  assert.equal(row.result_available_at, row.submitted_at + 24 * HOUR);
  w.clock.advance(24 * HOUR - 1000);
  await w.app.tick();
  const early = await call(w, 'GET', `/api/v1/attempts/${at.json.id}/result`, { token: s.token });
  assert.equal(early.json.published, false);
  assert.equal(early.json.scorePct, undefined);
  assert.equal((await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token })).json.state, 'awaiting_result');
  assert.equal((await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: {} })).status, 403);
  w.clock.advance(1000);
  await w.app.tick();
  const res = await call(w, 'GET', `/api/v1/attempts/${at.json.id}/result`, { token: s.token });
  assert.deepEqual([res.json.published, res.json.passed, res.json.scorePct, res.json.canRetake], [true, false, 68, true]);
  assert.equal(res.json.review.length, 25);
  assert.ok(res.json.review.every((q: any) => q.correct));
  const notes = (await call(w, 'GET', '/api/v1/notifications', { token: s.token })).json.items.filter((n: any) => n.kind === 'result');
  assert.equal(notes.length, 1);
  const retake = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: {} });
  assert.equal(retake.json.attemptNo, 2);
  assert.deepEqual(retake.json.questions.map((q: any) => q.id).sort(), at.json.questions.map((q: any) => q.id).sort());
  void a;
});

test('18 correct passes; the result comes at 24h and the certificate 3 days later; QR verify hidden before, valid after, revoked later', async () => {
  const w = await world();
  const { s, co, a } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 18) } });
  assert.equal((await call(w, 'GET', '/api/v1/certificates', { token: s.token })).json.items.length, 0);
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM certificates'))!.n, 0);
  w.clock.advance(24 * HOUR);
  await w.app.tick();
  await w.app.tick();
  const st = (await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token })).json;
  assert.deepEqual([st.state, st.certificateCode], ['passed', null]);
  assert.equal(JSON.stringify(st).includes('due'), false, 'no timing for the student');
  w.clock.advance(3 * DAY - 1000);
  await w.app.tick();
  assert.equal((await call(w, 'GET', '/api/v1/certificates', { token: s.token })).json.items.length, 0);
  w.clock.advance(1000);
  await w.app.tick();
  await w.db.run("UPDATE jobs SET status = 'pending', locked_until = NULL"); // simulate a job re-run after a crash
  await w.app.tick();
  const certs = (await call(w, 'GET', '/api/v1/certificates', { token: s.token })).json.items;
  assert.equal(certs.length, 1);
  assert.equal(certs[0].scorePct, 72);
  const ver = await call(w, 'GET', `/api/v1/public/certificates/${certs[0].code}`);
  assert.equal(ver.json.status, 'valid');
  assert.equal(JSON.stringify(ver.json).includes('@'), false, 'no email on public page');
  const page = await w.app.fetch(new Request(`https://test.shuela/verify/${certs[0].code}`));
  assert.match(await page.text(), /هذه الشهادة صادرة ومعتمدة من مؤسسة شعلة التعليمية/);
  await call(w, 'POST', `/api/v1/admin/certificates/${certs[0].code}/revoke`, { token: a, body: { reason: 'خطأ في البيانات' } });
  assert.equal((await call(w, 'GET', `/api/v1/public/certificates/${certs[0].code}`)).json.status, 'revoked');
  assert.equal((await call(w, 'GET', '/api/v1/public/certificates/ZZZZZZZZZZ')).json.status, 'not_found');
  // Name is locked after the first certificate.
  assert.equal((await call(w, 'PATCH', '/api/v1/me', { token: s.token, body: { fullName: 'اسم جديد كامل رباعي هنا' } })).json.error.code, 'name_locked');
});

test('submitted 2h before expiry → result still published at 24h, certificate 3 days later; lessons stay locked', async () => {
  const w = await world();
  const { s, co } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const sub = await w.db.get<any>('SELECT ends_at FROM subscriptions');
  w.clock.set(sub.ends_at - 2 * HOUR);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 25) } });
  w.clock.advance(24 * HOUR);
  await w.app.tick();
  const res = await call(w, 'GET', `/api/v1/attempts/${at.json.id}/result`, { token: s.token });
  assert.deepEqual([res.json.published, res.json.passed], [true, true]);
  w.clock.advance(3 * DAY); await w.app.tick();
  assert.ok((await call(w, 'GET', `/api/v1/attempts/${at.json.id}/result`, { token: s.token })).json.certificateCode);
  assert.equal((await call(w, 'POST', `/api/v1/lessons/${co.lessons[0]}/play`, { token: s.token })).status, 403);
});

test('two failures close the exam; renewal grants two new attempts without re-watching', async () => {
  const w = await world();
  const { s, co, a, m } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  for (let i = 0; i < 2; i++) {
    const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
    await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 5) } });
    w.clock.advance(24 * HOUR);
    await w.app.tick();
  }
  const st = await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token });
  assert.equal(st.json.state, 'failed_final');
  const last = await call(w, 'GET', `/api/v1/attempts/${st.json.attemptId}/result`, { token: s.token });
  assert.deepEqual([last.json.finalFail, last.json.canRetake, last.json.review.length], [true, false, 25]);
  w.clock.advance(40 * DAY);
  await subscribe(w, s, a, co.id, m);
  assert.equal((await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token })).json.state, 'ready');
});

test('expiry during an attempt freezes it (no answers, no attempt used); renewal resumes the same draft', async () => {
  const w = await world();
  const { s, co, a, m } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  await call(w, 'PUT', `/api/v1/attempts/${at.json.id}/answers`, { token: s.token, body: { answers: { [at.json.questions[0].id]: at.json.questions[0].choices[0].id } } });
  w.clock.advance(31 * DAY);
  assert.equal((await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token })).json.state, 'frozen');
  assert.equal((await call(w, 'PUT', `/api/v1/attempts/${at.json.id}/answers`, { token: s.token, body: { answers: {} } })).json.error.code, 'attempt_frozen');
  assert.equal((await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: {} })).json.error.code, 'attempt_frozen');
  await subscribe(w, s, a, co.id, m);
  const st = await call(w, 'GET', `/api/v1/exam/${co.id}`, { token: s.token });
  assert.deepEqual([st.json.state, st.json.attemptId], ['in_progress', at.json.id]);
  const view = await call(w, 'GET', `/api/v1/attempts/${at.json.id}`, { token: s.token });
  assert.equal(Object.keys(view.json.answers).length, 1);
});

test('changing rules or the bank mid-attempt never changes an old attempt or its retake', async () => {
  const w = await world();
  const { s, co, a } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  // Admin publishes stricter rules and edits the bank.
  const d = await call(w, 'GET', '/api/v1/admin/control/draft', { token: a });
  const saved = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a, body: { revision: d.json.revision, data: { rules: { 'exam.passPct': 90, 'exam.resultDelayHours': 48 } } } });
  await call(w, 'POST', '/api/v1/admin/control/publish', { token: a, body: { revision: saved.json.revision } });
  const q = await w.db.get<any>('SELECT id FROM exam_questions LIMIT 1');
  await call(w, 'PUT', `/api/v1/admin/exam/questions/${q.id}`, { token: a, body: { kind: 'tf', textAr: 'سؤال معدل', correct: 't' } });
  await call(w, 'POST', `/api/v1/admin/courses/${co.id}/exam/publish`, { token: a });
  await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 18) } });
  const row = await w.db.get<any>('SELECT * FROM exam_attempts WHERE id = ?', [at.json.id]);
  assert.equal(row.passed, 1, 'graded at the frozen 70%');
  assert.equal(row.result_available_at - row.submitted_at, 24 * HOUR, 'frozen 24h delay');
});

test('a student can never publish or reveal a result by calling admin or job routes', async () => {
  const w = await world();
  const { s, co } = await ready(w);
  assert.equal((await call(w, 'POST', `/api/v1/admin/courses/${co.id}/exam/publish`, { token: s.token })).status, 401);
  assert.equal((await call(w, 'GET', `/api/v1/attempts/nonexistent/result`, { token: s.token })).status, 404);
});

test('choices keep one fixed order: true above false, then A–D as written, also for attempts that began mixed', async () => {
  const w = await world();
  const { s, co } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  const fixed = (qs: any[]) => qs.every((q) => q.choices.map((c: any) => c.id).join('') === (q.kind === 'tf' ? 'tf' : 'abcd'));
  assert.ok(fixed(at.json.questions));
  const row = await w.db.get<any>('SELECT layout FROM exam_attempts WHERE id = ?', [at.json.id]);
  await w.db.run('UPDATE exam_attempts SET layout = ? WHERE id = ?', [JSON.stringify(JSON.parse(row.layout).map((x: any) => ({ ...x, c: x.c.reverse() }))), at.json.id]);
  assert.ok(fixed((await call(w, 'GET', `/api/v1/attempts/${at.json.id}`, { token: s.token })).json.questions));
});

test('the administration sees the graded exam at once and can send it now; the student never sees a time', async () => {
  const w = await world();
  const { s, co, a } = await ready(w);
  await watchAll(w, s.token, co.lessons);
  const at = await call(w, 'POST', `/api/v1/exam/${co.id}/start`, { token: s.token, body: { nameConfirmed: true } });
  await call(w, 'POST', `/api/v1/attempts/${at.json.id}/submit`, { token: s.token, body: { answers: await answers(w, at.json.id, 22) } });
  for (const p of [`/api/v1/exam/${co.id}`, `/api/v1/attempts/${at.json.id}/result`, `/api/v1/learn/${co.id}`]) assert.equal(JSON.stringify((await call(w, 'GET', p, { token: s.token })).json).includes('availableAt'), false, p);
  assert.equal((await call(w, 'GET', '/api/v1/admin/badges', { token: a })).json.exams, 1);
  assert.equal((await call(w, 'GET', '/api/v1/admin/feed', { token: a })).json[0].link, `exams/${at.json.id}`);
  const list = (await call(w, 'GET', '/api/v1/admin/exams', { token: a })).json;
  assert.deepEqual([list.length, list[0].correct, list[0].total, list[0].passed], [1, 22, 25, 1]);
  const d = (await call(w, 'GET', `/api/v1/admin/exams/${at.json.id}`, { token: a })).json;
  assert.equal(d.review.filter((q: any) => q.answer === q.correct).length, 22);
  assert.equal((await call(w, 'POST', `/api/v1/admin/exams/${at.json.id}/release`, { token: s.token })).status, 401);
  assert.equal((await call(w, 'GET', `/api/v1/attempts/${at.json.id}/result`, { token: s.token })).json.published, false);
  assert.equal((await call(w, 'POST', `/api/v1/admin/exams/${at.json.id}/release`, { token: a })).json.alreadySent, false);
  assert.equal((await call(w, 'POST', `/api/v1/admin/exams/${at.json.id}/release`, { token: a })).json.alreadySent, true);
  const res = await call(w, 'GET', `/api/v1/attempts/${at.json.id}/result`, { token: s.token });
  assert.equal(res.json.published, true);
  assert.equal(res.json.review.length, 25);
  w.clock.advance(3 * DAY); await w.app.tick(); // the automatic job finds nothing left to do
  assert.equal((await w.db.all('SELECT 1 FROM certificates')).length, 1);
  assert.equal((await call(w, 'GET', '/api/v1/notifications', { token: s.token })).json.items.filter((n: any) => n.kind === 'result').length, 1);
  assert.equal((await call(w, 'GET', '/api/v1/admin/exams?status=sent', { token: a })).json.length, 1);
});
