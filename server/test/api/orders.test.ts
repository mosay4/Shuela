import { test } from 'node:test';
import assert from 'node:assert/strict';
import { world, call, student, admin, course, paymentMethod, receiptForm, subscribe, DAY } from '../helpers.ts';

test('two admins approving the same receipt at once → one subscription, one ledger entry', async () => {
  const w = await world();
  const a1 = await admin(w, 'admin1'), a2 = await admin(w, 'admin2');
  const co = await course(w, a1);
  const m = await paymentMethod(w, a1);
  const s = await student(w);
  const o = await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency: 'USD', methodId: m } });
  await call(w, 'POST', `/api/v1/orders/${o.json.order.id}/receipt`, { token: s.token, form: receiptForm() });
  const [r1, r2] = await Promise.all([
    call(w, 'POST', `/api/v1/admin/orders/${o.json.order.id}/approve`, { token: a1 }),
    call(w, 'POST', `/api/v1/admin/orders/${o.json.order.id}/approve`, { token: a2 }),
  ]);
  assert.deepEqual([r1.status, r2.status].sort(), [200, 409]);
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM subscriptions'))!.n, 1);
  assert.equal((await w.db.get<any>("SELECT COUNT(*) n FROM ledger WHERE kind = 'payment'"))!.n, 1);
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM entitlement_events'))!.n, 1);
  const sub = await w.db.get<any>('SELECT * FROM subscriptions');
  assert.equal(sub.ends_at - sub.starts_at, 30 * DAY);
  const notes = await call(w, 'GET', '/api/v1/notifications', { token: s.token });
  assert.equal(notes.json.items.filter((n: any) => n.kind === 'subscription').length, 1);
});

test('price is computed by the server and frozen in the order snapshot', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  const o = await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency: 'USD', methodId: m, finalMinor: 1 } });
  assert.equal(o.json.order.finalMinor, 4000);
  assert.equal(o.json.order.snapshot.method.account, '0000-TEST');
  await call(w, 'PUT', `/api/v1/admin/courses/${co.id}/prices`, { token: a, body: { prices: [{ currency: 'USD', price: 9000, renew: 9000 }] } });
  const again = await call(w, 'GET', `/api/v1/orders/${o.json.order.id}`, { token: s.token });
  assert.equal(again.json.order.finalMinor, 4000);
});

test('reject with reason, re-upload on the same order, pending state shown in my courses', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  const o = await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency: 'USD', methodId: m } });
  const id = o.json.order.id;
  await call(w, 'POST', `/api/v1/orders/${id}/receipt`, { token: s.token, form: receiptForm() });
  const home = await call(w, 'GET', '/api/v1/me/home', { token: s.token });
  assert.equal(home.json.orders[0].status, 'pending_review');
  const st = await call(w, 'GET', `/api/v1/courses/${co.id}`, { token: s.token });
  assert.equal(st.json.personal.state, 'pending');
  assert.equal((await call(w, 'POST', `/api/v1/admin/orders/${id}/reupload`, { token: a, body: { note: 'الصورة غير واضحة' } })).json.order.status, 'reupload_requested');
  assert.equal((await call(w, 'POST', `/api/v1/orders/${id}/receipt`, { token: s.token, form: receiptForm() })).json.order.status, 'pending_review');
  const rej = await call(w, 'POST', `/api/v1/admin/orders/${id}/reject`, { token: a, body: { reason: 'المبلغ غير مطابق' } });
  assert.equal(rej.json.order.status, 'rejected');
  assert.equal((await call(w, 'POST', `/api/v1/admin/orders/${id}/approve`, { token: a })).status, 409);
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM subscriptions'))!.n, 0);
});

test('only images are accepted as receipts and duplicates are flagged', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s1 = await student(w), s2 = await student(w);
  const pdf = new FormData();
  pdf.append('file', new Blob([new TextEncoder().encode('%PDF-1.4 fake pdf content')]), 'r.pdf');
  const o1 = await call(w, 'POST', '/api/v1/orders', { token: s1.token, body: { courseId: co.id, currency: 'USD', methodId: m } });
  assert.equal((await call(w, 'POST', `/api/v1/orders/${o1.json.order.id}/receipt`, { token: s1.token, form: pdf })).json.error.code, 'file_type');
  const same = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
  await call(w, 'POST', `/api/v1/orders/${o1.json.order.id}/receipt`, { token: s1.token, form: receiptForm(same) });
  const o2 = await call(w, 'POST', '/api/v1/orders', { token: s2.token, body: { courseId: co.id, currency: 'USD', methodId: m } });
  await call(w, 'POST', `/api/v1/orders/${o2.json.order.id}/receipt`, { token: s2.token, form: receiptForm(same) });
  const detail = await call(w, 'GET', `/api/v1/admin/orders/${o2.json.order.id}`, { token: a });
  assert.equal(detail.json.duplicates.length, 1);
});

test('a 100% coupon activates once without a receipt and records no revenue', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const s = await student(w);
  await call(w, 'POST', '/api/v1/admin/coupons', { token: a, body: { code: 'FREE100', kind: 'percent', value: 100, stackable: true, maxPerUser: 1 } });
  const q = await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'free100' } });
  assert.equal(q.json.finalMinor, 0);
  const o = await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'FREE100' } });
  assert.equal(o.json.activated, true);
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM ledger'))!.n, 0);
  assert.equal((await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'FREE100' } })).json.error.code, 'coupon_invalid');
});

test('coupon rules: currency, course, dates, not stackable takes the better discount, never negative', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const s = await student(w);
  await call(w, 'POST', '/api/v1/admin/coupons', { token: a, body: { code: 'SAR10', kind: 'fixed', value: 1000, currency: 'SAR' } });
  assert.equal((await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'SAR10' } })).json.error.code, 'coupon_invalid');
  await call(w, 'POST', '/api/v1/admin/coupons', { token: a, body: { code: 'P10', kind: 'percent', value: 10 } });
  // compare 5000 / price 4000 (20% course discount); 10% coupon not stackable → keeps 4000
  assert.equal((await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'P10' } })).json.finalMinor, 4000);
  await call(w, 'POST', '/api/v1/admin/coupons', { token: a, body: { code: 'BIG', kind: 'fixed', value: 999999, currency: 'USD', stackable: true } });
  assert.equal((await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'BIG' } })).json.finalMinor, 0);
  await call(w, 'POST', '/api/v1/admin/coupons', { token: a, body: { code: 'LATE', kind: 'percent', value: 50, startsAt: w.clock.now() + DAY } });
  assert.equal((await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD', coupon: 'LATE' } })).json.error.code, 'coupon_invalid');
});

test('renewal: active extends from the end; expired restarts now; uses the renewal price', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  await subscribe(w, s, a, co.id, m);
  const first = await w.db.get<any>('SELECT * FROM subscriptions');
  w.clock.advance(10 * DAY);
  const q = await call(w, 'POST', '/api/v1/quote', { token: s.token, body: { courseId: co.id, currency: 'USD' } });
  assert.deepEqual([q.json.kind, q.json.finalMinor], ['renewal', 2500]);
  await subscribe(w, s, a, co.id, m);
  const ext = await w.db.get<any>('SELECT * FROM subscriptions');
  assert.equal(ext.ends_at, first.ends_at + 30 * DAY);
  w.clock.advance(80 * DAY);
  await subscribe(w, s, a, co.id, m);
  const re = await w.db.get<any>('SELECT * FROM subscriptions');
  assert.equal(re.starts_at, w.clock.now());
  assert.equal(re.ends_at, w.clock.now() + 30 * DAY);
});

test('grants: cash goes to the ledger as cash, gifts never count as revenue', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const s1 = await student(w), s2 = await student(w);
  assert.equal((await call(w, 'POST', '/api/v1/admin/grants', { token: a, body: { userId: s1.id, courseId: co.id, reasonKind: 'gift', days: 15, note: 'مسابقة' } })).status, 200);
  assert.equal((await call(w, 'POST', '/api/v1/admin/grants', { token: a, body: { userId: s2.id, courseId: co.id, reasonKind: 'cash', cashMinor: 4000, cashCurrency: 'USD' } })).status, 200);
  const fin = await call(w, 'GET', '/api/v1/admin/finance', { token: a });
  assert.deepEqual(fin.json.revenue, [{ currency: 'USD', kind: 'cash', amount: 4000, count: 1 }]);
  assert.equal((await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s1.token })).json.entitlement.state, 'active');
});

test('finance keeps currencies apart and excludes pending/rejected orders', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s1 = await student(w), s2 = await student(w);
  await subscribe(w, s1, a, co.id, m);
  const o = await call(w, 'POST', '/api/v1/orders', { token: s2.token, body: { courseId: co.id, currency: 'YER', methodId: m } });
  await call(w, 'POST', `/api/v1/orders/${o.json.order.id}/receipt`, { token: s2.token, form: receiptForm() });
  const fin = await call(w, 'GET', '/api/v1/admin/finance', { token: a });
  assert.deepEqual(fin.json.revenue.map((r: any) => [r.currency, r.amount]), [['USD', 4000]]);
  assert.equal(fin.json.net.USD, 4000);
  assert.equal(fin.json.net.YER, undefined);
  const csv = await w.app.fetch(new Request('https://test.shuela/api/v1/admin/finance/ledger.csv', { headers: { authorization: `Bearer ${a}` } }));
  assert.match(await csv.text(), /"USD","40.00"/);
});

test('crash between claim and apply is reconciled by the sweep, exactly once', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const m = await paymentMethod(w, a);
  const s = await student(w);
  const o = await call(w, 'POST', '/api/v1/orders', { token: s.token, body: { courseId: co.id, currency: 'USD', methodId: m } });
  await call(w, 'POST', `/api/v1/orders/${o.json.order.id}/receipt`, { token: s.token, form: receiptForm() });
  await w.db.run("UPDATE orders SET status = 'approved', decided_at = ? WHERE id = ?", [w.clock.now(), o.json.order.id]); // claim only
  await w.app.tick();
  await w.app.tick();
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM subscriptions'))!.n, 1);
  assert.equal((await w.db.get<any>('SELECT COUNT(*) n FROM ledger'))!.n, 1);
});
