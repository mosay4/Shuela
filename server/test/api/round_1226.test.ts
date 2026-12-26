import test from 'node:test';
import assert from 'node:assert/strict';
import { admin, call, course, student, world, DAY, HOUR } from '../helpers.ts';

test('live: waits, then answers the moment something changes', async () => {
  const w = await world(), a = await admin(w), s = await student(w);
  const first = (await call(w, 'GET', '/api/v1/live', { token: s.token })).json;
  assert.ok(first.catalog && first.mine);
  const wait = call(w, 'GET', `/api/v1/live?since=${first.cursor}`, { token: s.token });
  let done = false; wait.then(() => { done = true; });
  await new Promise((r) => setTimeout(r, 40)); assert.equal(done, false);
  await call(w, 'POST', '/api/v1/admin/courses', { token: a, body: { titleAr: 'دورة' } });
  const r = (await wait).json;
  assert.ok(r.catalog && !r.mine);
  const wait2 = call(w, 'GET', `/api/v1/live?since=${r.cursor}`, { token: s.token });
  await call(w, 'POST', `/api/v1/admin/students/${s.id}/notify`, { token: a, body: { title: 'مرحبًا', body: 'رسالة' } });
  assert.ok((await wait2).json.mine);
});

test('repeating message: every period once, one catch-up after an outage, stops when switched off', async () => {
  const w = await world(), a = await admin(w), s = await student(w);
  const body = { title: 'تابع دروسك', body: 'خصص 10 دقائق اليوم', audience: { type: 'all' }, everyDays: 1, nextAt: w.clock.now() + HOUR };
  const id = (await call(w, 'POST', '/api/v1/admin/auto-messages', { token: a, body })).json.id;
  const n = async () => (await w.db.get<any>("SELECT COUNT(*) n FROM notifications WHERE user_id = ? AND title = 'تابع دروسك'", [s.id]))!.n;
  await w.app.tick(); assert.equal(await n(), 0);
  w.clock.advance(HOUR); await w.app.tick(); await w.app.tick(); assert.equal(await n(), 1);
  w.clock.advance(DAY); await w.app.tick(); assert.equal(await n(), 2);
  w.clock.advance(5 * DAY); await w.app.tick(); await w.app.tick(); assert.equal(await n(), 3);
  const cur = (await call(w, 'GET', '/api/v1/admin/auto-messages', { token: a })).json[0];
  assert.equal((cur.nextAt - body.nextAt) % DAY, 0, 'keeps its hour');
  await call(w, 'PUT', `/api/v1/admin/auto-messages/${id}`, { token: a, body: { ...body, nextAt: cur.nextAt, active: false } });
  w.clock.advance(3 * DAY); await w.app.tick(); assert.equal(await n(), 3);
});

test('a message to everyone leaves at once', async () => {
  const w = await world(), a = await admin(w), s = await student(w);
  await call(w, 'POST', '/api/v1/admin/broadcasts', { token: a, body: { title: 'الآن', body: 'نص', audience: { type: 'all' } } });
  assert.ok((await call(w, 'GET', '/api/v1/notifications', { token: s.token })).json.items.some((x: any) => x.title === 'الآن'));
});

test('Farouq can be kept out of a video, and what he stored can be read', async () => {
  const w = await world(), a = await admin(w), co = await course(w, a), l = co.lessons[0];
  await w.db.run("UPDATE lessons SET auto_transcript = '[00:05] كلام', analysis_status = 'done' WHERE id = ?", [l]);
  assert.match((await call(w, 'GET', `/api/v1/admin/lessons/${l}/knowledge`, { token: a })).json.text, /كلام/);
  await call(w, 'PUT', `/api/v1/admin/lessons/${l}/farouq`, { token: a, body: { on: false } });
  const off = (await w.db.get<any>('SELECT * FROM lessons WHERE id = ?', [l]))!;
  assert.deepEqual([off.farouq_on, off.analysis_status, off.auto_transcript], [0, 'none', '']);
  await call(w, 'PUT', `/api/v1/admin/lessons/${l}/farouq`, { token: a, body: { on: true } });
  assert.equal((await w.db.get<any>('SELECT analysis_status s FROM lessons WHERE id = ?', [l]))!.s, 'queued');
});
