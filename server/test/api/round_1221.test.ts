// Owner round 21-12: course cards, lesson texts, reviews, Farouq outside courses and attachments.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { world, call, student, admin, course, paymentMethod, subscribe, receiptForm } from '../helpers.ts';

const farouqOn = (w: any, a: string) => call(w, 'PUT', '/api/v1/admin/settings/farouq', { token: a, body: { value: { enabled: true, kind: 'openai', model: 'm', apiKey: 'k' } } });

test('card text, shown currency and lesson texts are set by the admin and reach the student', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const cur = (await call(w, 'GET', `/api/v1/admin/courses/${co.id}`, { token: a })).json;
  const save = await call(w, 'PUT', `/api/v1/admin/courses/${co.id}`, { token: a, body: { ...cur, cardAr: 'ابدأ حملتك الأولى', outcomes: ['فهم الجمهور'], features: [{ ar: 'شهادة' }] } });
  assert.equal(save.status, 200, 'the list may hold plain text');
  const prices = [{ currency: 'YER', price: 1300000 }, { currency: 'USD', price: 2400 }];
  assert.equal((await call(w, 'PUT', `/api/v1/admin/courses/${co.id}/prices`, { token: a, body: { prices, displayCurrency: 'SAR' } })).json.error.code, 'display_currency_no_price');
  assert.equal((await call(w, 'PUT', `/api/v1/admin/courses/${co.id}/prices`, { token: a, body: { prices, displayCurrency: 'YER' } })).status, 200);
  const l = cur.sections[0].lessons[0];
  assert.match(l.transcript, /مقدمة/, 'the editor receives the transcript, so saving never wipes it');
  assert.equal((await call(w, 'PUT', `/api/v1/admin/courses/${co.id}/lessons/${l.id}`, { token: a, body: { ...l, shortAr: 'نظرة سريعة', descriptionAr: 'تفاصيل طويلة' } })).status, 200);
  const c = (await call(w, 'GET', '/api/v1/catalog')).json.courses[0];
  assert.deepEqual([c.card.ar, c.displayCurrency], ['ابدأ حملتك الأولى', 'YER']);
  const d = (await call(w, 'GET', `/api/v1/courses/${co.id}`)).json;
  assert.deepEqual([d.outcomes[0].ar, d.sections[0].lessons[0].short.ar], ['فهم الجمهور', 'نظرة سريعة']);
});

test('reviews: subscribers only, the administration is told, replies reach the student, delete removes', async () => {
  const w = await world();
  const a = await admin(w);
  const co = await course(w, a);
  const s = await student(w);
  const post = (body: any) => call(w, 'POST', `/api/v1/courses/${co.id}/reviews`, { token: s.token, body });
  assert.equal((await post({ stars: 5 })).json.error.code, 'review_not_allowed');
  await subscribe(w, s, a, co.id, await paymentMethod(w, a));
  assert.equal((await post({ stars: 5, body: 'شرح ممتاز' })).status, 200);
  await post({ stars: 4, body: 'شرح ممتاز جدًا' });
  const feed = (await call(w, 'GET', '/api/v1/admin/feed', { token: a })).json.filter((x: any) => x.kind === 'review');
  assert.equal(feed.length, 1, 'editing does not notify again');
  const [r] = (await call(w, 'GET', `/api/v1/admin/courses/${co.id}/reviews`, { token: a })).json;
  assert.equal(r.stars, 4);
  await call(w, 'PUT', `/api/v1/admin/reviews/${r.id}`, { token: a, body: { reply: 'شكرًا لك' } });
  assert.equal((await call(w, 'GET', `/api/v1/courses/${co.id}`)).json.reviews[0].reply, 'شكرًا لك');
  assert.ok((await call(w, 'GET', '/api/v1/notifications', { token: s.token })).json.items.some((n: any) => n.kind === 'review'));
  assert.equal((await call(w, 'DELETE', `/api/v1/admin/reviews/${r.id}`, { token: a })).status, 200);
  assert.equal((await call(w, 'GET', `/api/v1/courses/${co.id}`)).json.reviews.length, 0);
});

test('Farouq answers outside courses from the real course list, with its own daily limit', async () => {
  const w = await world();
  const a = await admin(w);
  await course(w, a);
  const s = await student(w);
  await farouqOn(w, a);
  assert.equal((await call(w, 'POST', '/api/v1/farouq/general/messages', { body: { text: 'مرحبا' } })).status, 401);
  const r = await call(w, 'POST', '/api/v1/farouq/general/messages', { token: s.token, body: { text: 'بكم دورة التسويق؟', kind: 'voice' } });
  assert.equal(r.status, 200);
  assert.match(w.aiCalls[0].system, /التسويق الإلكتروني[^\n]*40 دولار/);
  const list = (await call(w, 'GET', '/api/v1/farouq/general/messages', { token: s.token })).json.items;
  assert.deepEqual(list.map((m: any) => m.kind), ['voice', 'text']);
  for (let i = 0; i < 19; i++) await call(w, 'POST', '/api/v1/farouq/general/messages', { token: s.token, body: { text: 'سؤال' } });
  assert.equal((await call(w, 'POST', '/api/v1/farouq/general/messages', { token: s.token, body: { text: 'سؤال' } })).json.error.code, 'farouq_limit');
});

test('images to Farouq: private to the sender, honest when the model cannot see, sent to a model that can', async () => {
  const w = await world();
  const a = await admin(w);
  const s = await student(w), other = await student(w);
  await farouqOn(w, a);
  const up = await call(w, 'POST', '/api/v1/farouq/general/attachments', { token: s.token, form: receiptForm() });
  assert.equal(up.status, 200);
  assert.equal((await call(w, 'GET', `/api/v1/files/${up.json.fileId}`, { token: other.token })).status, 403);
  assert.equal((await call(w, 'POST', '/api/v1/farouq/general/messages', { token: other.token, body: { attachmentFile: up.json.fileId } })).json.error.code, 'attachment_invalid');
  assert.equal((await call(w, 'POST', '/api/v1/farouq/general/messages', { token: s.token, body: { attachmentFile: up.json.fileId } })).status, 200);
  assert.match(w.aiCalls[0].system, /قل ذلك بصراحة/);
  assert.equal(w.aiCalls[0].messages.at(-1)!.images, undefined);
  await call(w, 'PUT', '/api/v1/admin/settings/farouq', { token: a, body: { value: { vision: true } } });
  await call(w, 'POST', '/api/v1/farouq/general/messages', { token: s.token, body: { text: 'ما هذا؟', attachmentFile: up.json.fileId } });
  assert.equal(w.aiCalls[1].messages.at(-1)!.images!.length, 1);
  await call(w, 'DELETE', '/api/v1/farouq/general/messages', { token: s.token });
  assert.equal((await call(w, 'GET', `/api/v1/files/${up.json.fileId}`, { token: s.token })).status, 404, 'deleting the chat deletes its pictures');
});
