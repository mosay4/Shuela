import { test } from 'node:test';
import assert from 'node:assert/strict';
import { world, call, student, admin, device } from '../helpers.ts';

test('register → session; login on the same device works after logout', async () => {
  const w = await world();
  const s = await student(w, 1);
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 200);
  await call(w, 'POST', '/api/v1/auth/logout', { token: s.token });
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 401);
  const again = await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(1) } });
  assert.equal(again.status, 200);
});

test('a second device is blocked even after logout, until the admin approves the transfer', async () => {
  const w = await world();
  const a = await admin(w);
  const s = await student(w, 2);
  await call(w, 'POST', '/api/v1/auth/logout', { token: s.token });
  const other = await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(99) } });
  assert.equal(other.status, 403);
  assert.equal(other.json.error.code, 'device_conflict');
  const req = await call(w, 'POST', '/api/v1/auth/device-request', { body: { ticket: other.json.error.details.ticket, reason: 'تعطل الهاتف القديم' } });
  assert.equal(req.status, 200);
  const list = await call(w, 'GET', '/api/v1/admin/requests/devices', { token: a });
  assert.equal(list.json.length, 1);
  assert.equal(list.json[0].reason, 'تعطل الهاتف القديم');
  // Old device logs back in meanwhile — fine until approval.
  const oldDev = await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(2) } });
  assert.equal(oldDev.status, 200);
  const ok = await call(w, 'POST', `/api/v1/admin/requests/devices/${req.json.requestId}`, { token: a, body: { approve: true } });
  assert.equal(ok.status, 200);
  // Double approval by the second admin is refused.
  assert.equal((await call(w, 'POST', `/api/v1/admin/requests/devices/${req.json.requestId}`, { token: a, body: { approve: true } })).status, 409);
  // Old sessions are closed, new device can log in, old one is now blocked.
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: oldDev.json.token })).status, 401);
  assert.equal((await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(99) } })).status, 200);
  assert.equal((await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(2) } })).json.error.code, 'device_conflict');
});

test('two students never share data', async () => {
  const w = await world();
  const s1 = await student(w, 3), s2 = await student(w, 4);
  const h1 = await call(w, 'GET', '/api/v1/me/home', { token: s1.token });
  const h2 = await call(w, 'GET', '/api/v1/me/home', { token: s2.token });
  assert.notEqual(h1.json.me.id, h2.json.me.id);
  assert.equal(h1.json.me.email, s1.email);
});

test('password reset ends all sessions but keeps the device binding', async () => {
  const w = await world();
  const s = await student(w, 5);
  assert.equal((await call(w, 'POST', '/api/v1/auth/forgot', { body: { email: s.email } })).status, 200);
  const mail = await w.db.get<any>('SELECT body FROM mail_outbox WHERE to_email = ? ORDER BY created_at DESC', [s.email]);
  const code = /(\d{6})/.exec(mail.body)![1];
  assert.equal((await call(w, 'POST', '/api/v1/auth/reset', { body: { email: s.email, code: '000000' === code ? '111111' : '000000', newPassword: 'NewPass123' } })).status, 400);
  assert.equal((await call(w, 'POST', '/api/v1/auth/reset', { body: { email: s.email, code, newPassword: 'NewPass123' } })).status, 200);
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 401);
  assert.equal((await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'NewPass123', device: device(77) } })).json.error.code, 'device_conflict');
  assert.equal((await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'NewPass123', device: device(5) } })).status, 200);
});

test('codes are single use and lock after too many attempts', async () => {
  const w = await world();
  const s = await student(w, 6);
  await call(w, 'POST', '/api/v1/auth/forgot', { body: { email: s.email } });
  for (let i = 0; i < 5; i++) await call(w, 'POST', '/api/v1/auth/reset', { body: { email: s.email, code: '12345' + i, newPassword: 'NewPass123' } });
  const mail = await w.db.get<any>('SELECT body FROM mail_outbox WHERE to_email = ? ORDER BY created_at DESC', [s.email]);
  const r = await call(w, 'POST', '/api/v1/auth/reset', { body: { email: s.email, code: /(\d{6})/.exec(mail.body)![1], newPassword: 'NewPass123' } });
  assert.equal(r.json.error.code, 'code_locked');
});

test('registration needs a name of two parts or more, password, terms and duplicates', async () => {
  const w = await world();
  const base = { fullName: 'أحمد محمد علي صالح', email: 'x@example.com', whatsapp: '777123456', countryCode: '+967', password: 'Passw0rd1', acceptTerms: true, device: device(50) };
  assert.equal((await call(w, 'POST', '/api/v1/auth/register', { body: { ...base, fullName: 'أحمد' } })).json.error.code, 'name_two_parts');
  assert.equal((await call(w, 'POST', '/api/v1/auth/register', { body: { ...base, fullName: 'محمد أ' } })).json.error.code, 'name_two_parts');
  const two = await call(w, 'POST', '/api/v1/auth/register', { body: { ...base, fullName: 'خالد سعيد', email: 'two@example.com', device: device(52) } });
  assert.equal(two.status, 200);
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: two.json.token })).json.me.profileIncomplete, false);
  assert.equal((await call(w, 'POST', '/api/v1/auth/register', { body: { ...base, password: 'short' } })).json.error.code, 'field_too_short');
  assert.equal((await call(w, 'POST', '/api/v1/auth/register', { body: { ...base, acceptTerms: false } })).json.error.code, 'terms_required');
  assert.equal((await call(w, 'POST', '/api/v1/auth/register', { body: base })).status, 200);
  assert.equal((await call(w, 'POST', '/api/v1/auth/register', { body: { ...base, device: device(51) } })).json.error.code, 'email_taken');
});

test('banned students are signed out and blocked; admin sessions have no device limit', async () => {
  const w = await world();
  const a = await admin(w);
  const s = await student(w, 7);
  await call(w, 'POST', `/api/v1/admin/students/${s.id}/ban`, { token: a, body: { ban: true, reason: 'مخالفة الشروط', days: 3 } });
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 401);
  assert.equal((await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(7) } })).json.error.code, 'account_banned');
  const second = await call(w, 'POST', '/api/v1/admin/auth/login', { body: { username: 'owner', password: 'Adm1nPass!' } });
  assert.equal(second.status, 200);
  assert.equal((await call(w, 'GET', '/api/v1/admin/me', { token: a })).status, 200);
});

test('student tokens cannot reach admin routes', async () => {
  const w = await world();
  const s = await student(w, 8);
  assert.equal((await call(w, 'GET', '/api/v1/admin/dashboard', { token: s.token })).status, 401);
});

test('Google sign-in is refused until configured (no fake success)', async () => {
  const w = await world();
  const r = await call(w, 'POST', '/api/v1/auth/google', { body: { idToken: 'x', device: device(9) } });
  assert.equal(r.status, 503);
  assert.equal(r.json.error.code, 'google_disabled');
});

test('pre-launch test mode opens accounts without verification even when mail is configured', async () => {
  const w = await world();
  const a = await admin(w);
  await call(w, 'PUT', '/api/v1/admin/settings/mail', { token: a, body: { value: { enabled: true, apiKey: 'k', from: 'x@example.com' } } });
  const body = (i: number) => ({ fullName: `طالب تجربة ${i} محمد علي`, email: `t${i}@example.com`, whatsapp: '777100' + i, countryCode: '+967', password: 'Passw0rd!x', passwordConfirm: 'Passw0rd!x', acceptTerms: true, device: device(500 + i) });
  const strict = await call(w, 'POST', '/api/v1/auth/register', { body: body(1) });
  assert.equal(strict.json.verificationRequired, true);
  process.env.SHUELA_SKIP_VERIFICATION = '1';
  try {
    const open = await call(w, 'POST', '/api/v1/auth/register', { body: body(2) });
    assert.equal(open.status, 200);
    assert.equal(open.json.verificationRequired, false);
    assert.ok(open.json.token);
    assert.equal((await call(w, 'GET', '/api/v1/auth/config')).json.emailVerification, false);
  } finally { delete process.env.SHUELA_SKIP_VERIFICATION; }
});

const loginOn = (w: any, s: any, d: any) => call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: d } });

test('phone-to-phone transfer: the old phone approves, the new one is signed in by itself, the administration sees nothing', async () => {
  const w = await world();
  const a = await admin(w);
  const s = await student(w, 60);
  const conflict = await loginOn(w, s, device(61));
  assert.equal(conflict.json.error.code, 'device_conflict');
  const ticket = conflict.json.error.details.ticket;
  assert.equal((await call(w, 'POST', '/api/v1/auth/transfer/status', { body: { ticket } })).json.status, 'none');
  const r1 = await call(w, 'POST', '/api/v1/auth/transfer', { body: { ticket } });
  const r2 = await call(w, 'POST', '/api/v1/auth/transfer', { body: { ticket } });
  assert.equal(r1.json.requestId, r2.json.requestId, 'repeating refreshes the same request');
  assert.equal((await call(w, 'GET', '/api/v1/admin/requests/devices', { token: a })).json.length, 0);
  assert.equal((await call(w, 'GET', '/api/v1/admin/badges', { token: a })).json.requests, 0);
  const mine = await call(w, 'GET', '/api/v1/me/transfer', { token: s.token });
  assert.deepEqual([mine.json.request.newModel, mine.json.request.currentModel], ['Phone 61', 'Phone 60']);
  const other = await student(w, 62);
  assert.equal((await call(w, 'POST', `/api/v1/me/transfer/${r1.json.requestId}`, { token: other.token, body: { approve: true } })).status, 404, 'only its owner decides');
  assert.equal((await call(w, 'POST', '/api/v1/auth/transfer/status', { body: { ticket } })).json.status, 'pending');
  assert.equal((await call(w, 'POST', `/api/v1/me/transfer/${r1.json.requestId}`, { token: s.token, body: { approve: true } })).status, 200);
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).json.error.code, 'session_device_moved');
  const st = await call(w, 'POST', '/api/v1/auth/transfer/status', { body: { ticket } });
  assert.equal(st.json.status, 'approved');
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: st.json.token })).status, 200);
  const back = await loginOn(w, s, device(60));
  assert.equal(back.json.error.code, 'device_conflict', 'the old phone can no longer sign in');
});

test('a rejected transfer keeps the old phone; an old ticket cannot sign in after the account moves on; lost phone reaches the administration', async () => {
  const w = await world();
  const a = await admin(w);
  const s = await student(w, 63);
  const ticket = (await loginOn(w, s, device(64))).json.error.details.ticket;
  const r = await call(w, 'POST', '/api/v1/auth/transfer', { body: { ticket } });
  await call(w, 'POST', `/api/v1/me/transfer/${r.json.requestId}`, { token: s.token, body: { approve: false } });
  assert.equal((await call(w, 'POST', '/api/v1/auth/transfer/status', { body: { ticket } })).json.status, 'rejected');
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 200);
  await call(w, 'POST', '/api/v1/auth/transfer', { body: { ticket } });
  const esc = await call(w, 'POST', '/api/v1/auth/device-request', { body: { ticket, reason: 'ضاع هاتفي القديم' } });
  assert.equal(esc.status, 200);
  const list = (await call(w, 'GET', '/api/v1/admin/requests/devices', { token: a })).json;
  assert.equal(list.length, 1);
  await call(w, 'POST', `/api/v1/admin/requests/devices/${list[0].id}`, { token: a, body: { approve: true } });
  const st = await call(w, 'POST', '/api/v1/auth/transfer/status', { body: { ticket } });
  assert.ok(st.json.token, 'approval by the administration also signs the new phone in');
  await call(w, 'POST', `/api/v1/admin/students/${s.id}/unbind-device`, { token: a });
  assert.equal((await loginOn(w, s, device(65))).status, 200);
  assert.equal((await call(w, 'POST', '/api/v1/auth/transfer/status', { body: { ticket } })).json.status, 'none');
});

test('the same phone is recognised after an update and after a reinstall', async () => {
  const w = await world();
  const s = await student(w, 66); // old app version: random fingerprint
  const perm = { fingerprint: 'android:permanent-id-0066', model: 'Galaxy A54', platform: 'android' };
  assert.equal((await call(w, 'POST', '/api/v1/me/device', { token: s.token, body: { device: { ...perm, legacyFingerprint: 'someone-elses-old-id' } } })).status, 200);
  assert.equal((await loginOn(w, s, perm)).json.error.code, 'device_conflict', 'an unknown old id proves nothing');
  await call(w, 'POST', '/api/v1/me/device', { token: s.token, body: { device: { ...perm, legacyFingerprint: device(66).fingerprint } } });
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 200, 'the session stays');
  assert.equal((await loginOn(w, s, perm)).status, 200, 'reinstall: only the permanent id is left');
  w.clock.advance(400 * 24 * 3_600_000);
  assert.equal((await call(w, 'GET', '/api/v1/me/home', { token: s.token })).status, 200, 'sessions do not expire with time');
});
