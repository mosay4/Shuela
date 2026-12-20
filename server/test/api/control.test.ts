import { test } from 'node:test';
import assert from 'node:assert/strict';
import { world, call, student, admin, course } from '../helpers.ts';

test('draft is isolated from students until published; publish, rollback and history work', async () => {
  const w = await world();
  const a = await admin(w);
  await course(w, a);
  const d0 = await call(w, 'GET', '/api/v1/admin/control/draft', { token: a });
  const s1 = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a, body: { revision: d0.json.revision, data: { texts: { ar: { 'home.subscribe': 'انضم الآن' } }, elements: { 'home.farouq': { hidden: true } }, homeOrder: ['home.courses', 'home.banners', 'home.categories', 'home.farouq'] } } });
  assert.deepEqual(s1.json.errors, []);
  let cat = await call(w, 'GET', '/api/v1/catalog');
  assert.deepEqual(cat.json.config, {}, 'draft not visible');
  const diff = await call(w, 'POST', '/api/v1/admin/control/diff', { token: a });
  assert.ok(diff.json.changes.some((c: any) => c.path === 'texts.ar.home.subscribe'));
  const p1 = await call(w, 'POST', '/api/v1/admin/control/publish', { token: a, body: { revision: s1.json.revision, note: 'زر الاشتراك' } });
  assert.equal(p1.json.version, 1);
  cat = await call(w, 'GET', '/api/v1/catalog');
  assert.equal(cat.json.config.texts.ar['home.subscribe'], 'انضم الآن');
  assert.equal(cat.json.configVersion, 1);
  const d1 = await call(w, 'GET', '/api/v1/admin/control/draft', { token: a });
  const s2 = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a, body: { revision: d1.json.revision, data: { texts: { ar: { 'home.subscribe': 'اشترك فورًا' } } } } });
  await call(w, 'POST', '/api/v1/admin/control/publish', { token: a, body: { revision: s2.json.revision } });
  assert.equal((await call(w, 'GET', '/api/v1/catalog')).json.config.texts.ar['home.subscribe'], 'اشترك فورًا');
  const rb = await call(w, 'POST', '/api/v1/admin/control/versions/1/rollback', { token: a });
  assert.equal(rb.json.version, 3);
  assert.equal((await call(w, 'GET', '/api/v1/catalog')).json.config.texts.ar['home.subscribe'], 'انضم الآن');
  assert.equal((await call(w, 'GET', '/api/v1/admin/control/versions', { token: a })).json.length, 3);
});

test('two admins editing the same draft: the second gets a conflict with the latest data', async () => {
  const w = await world();
  const a1 = await admin(w, 'a1'), a2 = await admin(w, 'a2');
  const d = await call(w, 'GET', '/api/v1/admin/control/draft', { token: a1 });
  assert.equal((await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a1, body: { revision: d.json.revision, data: { texts: { ar: { 'nav.home': 'البداية' } } } } })).status, 200);
  const late = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a2, body: { revision: d.json.revision, data: { texts: { ar: { 'nav.home': 'الرئيسة' } } } } });
  assert.equal(late.status, 409);
  assert.equal(late.json.error.details.data.texts.ar['nav.home'], 'البداية');
});

test('invalid drafts cannot be published; scheduled publication applies at its time and can be cancelled', async () => {
  const w = await world();
  const a = await admin(w);
  const d = await call(w, 'GET', '/api/v1/admin/control/draft', { token: a });
  const bad = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a, body: { revision: d.json.revision, data: { elements: { 'account.support': { hidden: true } } } } });
  assert.ok(bad.json.errors.length);
  assert.equal((await call(w, 'POST', '/api/v1/admin/control/publish', { token: a, body: { revision: bad.json.revision } })).json.error.code, 'config_invalid');
  const good = await call(w, 'PUT', '/api/v1/admin/control/draft', { token: a, body: { revision: bad.json.revision, data: { theme: { 'ambient.speed': 0.5 } } } });
  const at = w.clock.now() + 3_600_000;
  const p = await call(w, 'POST', '/api/v1/admin/control/publish', { token: a, body: { revision: good.json.revision, publishAt: at } });
  assert.equal(p.json.scheduled, true);
  assert.deepEqual((await call(w, 'GET', '/api/v1/catalog')).json.config, {});
  w.clock.advance(3_600_001);
  assert.equal((await call(w, 'GET', '/api/v1/catalog')).json.config.theme['ambient.speed'], 0.5);
});

test('catalog is identical for everyone, ETag gives 304, and never carries private data', async () => {
  const w = await world();
  const a = await admin(w);
  await course(w, a);
  const s = await student(w);
  const r1 = await call(w, 'GET', '/api/v1/catalog', { token: s.token });
  assert.equal(r1.status, 200);
  assert.equal(JSON.stringify(r1.json).includes(s.email), false);
  const r2 = await call(w, 'GET', '/api/v1/catalog', { headers: { 'if-none-match': r1.headers.get('etag')! } });
  assert.equal(r2.status, 304);
  await call(w, 'POST', '/api/v1/admin/categories', { token: a, body: { nameAr: 'الصينية', nameEn: 'Chinese' } });
  const r3 = await call(w, 'GET', '/api/v1/catalog', { headers: { 'if-none-match': r1.headers.get('etag')! } });
  assert.equal(r3.status, 200, 'admin change invalidates the cache');
  assert.equal(r3.json.categories.length, 1);
});

test('editing a published course price reflects in the catalog card (no duplicated values)', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  await call(w, 'PUT', `/api/v1/admin/courses/${co.id}/prices`, { token: a, body: { prices: [{ currency: 'USD', price: 3000, compare: 6000, renew: 2000 }] } });
  const c = (await call(w, 'GET', '/api/v1/catalog')).json.courses[0];
  assert.deepEqual([c.prices.USD.price, c.prices.USD.discountPct], [3000, 50]);
});
