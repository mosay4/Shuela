// Student & admin identity, sessions, single-device binding, email codes, Google sign-in.
import type { Ctx, AuthUser, AuthAdmin } from '../context.ts';
import { ApiError, bad, conflict, forbidden, notFound, unauthorized } from '../lib/http.ts';
import { newId, newToken, sha256, hashPassword, verifyPassword, sixDigits, randomCode, makeSignedToken, readSignedToken } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { limit } from './ratelimit.ts';
import { auditStmt, audit, parse } from './audit.ts';
import { notifyAdmins, notifyUser } from './notify.ts';

const CODE_TTL = 10 * 60_000;
const CODE_MAX_ATTEMPTS = 5;
const SEEN_THROTTLE = 5 * 60_000;

export interface DeviceInfo { fingerprint: string; legacy: string | null; model: string | null; platform: string | null }

export function readDevice(body: any): DeviceInfo {
  const d = body?.device ?? {};
  const fp = v.str(d.fingerprint, 'device.fingerprint', { min: 16, max: 128 });
  // `legacyFingerprint` is the random id older app versions kept in secure storage; accepted once to
  // recognise the same phone and move its binding to the phone's permanent id.
  const old = v.optStr(d.legacyFingerprint, 'device.legacyFingerprint', 128);
  return { fingerprint: sha256('dev:' + fp), legacy: old && old.length >= 16 && old !== fp ? sha256('dev:' + old) : null, model: v.optStr(d.model, 'device.model', 80), platform: v.optStr(d.platform, 'device.platform', 20) };
}

async function setting<T>(c: Ctx, key: string, def: T): Promise<T> {
  const r = await c.deps.db.get<{ value: string }>('SELECT value FROM settings WHERE key = ?', [key]);
  return r ? parse<T>(r.value, def) : def;
}

/** Email verification is enforced only once a real mail provider is configured (spec: no fake sends). */
/** Pre-launch test mode: accounts open without email verification even when mail is configured.
 *  Turned off (unset SHUELA_SKIP_VERIFICATION) as the last step before the public launch. */
export const verificationSkipped = () => (globalThis as any).process?.env?.SHUELA_SKIP_VERIFICATION === '1';

export async function emailVerificationRequired(c: Ctx) {
  if (verificationSkipped()) return false;
  const mail = await setting<any>(c, 'mail', null);
  return !!(mail?.enabled && mail.apiKey);
}

async function issueCode(c: Ctx, email: string, purpose: 'verify' | 'reset') {
  const now = c.deps.clock.now();
  limit(`code:${purpose}:${email}`, 5, 60 * 60_000, now);
  const last = await c.deps.db.get<{ created_at: number }>('SELECT created_at FROM email_codes WHERE email = ? AND purpose = ? ORDER BY created_at DESC LIMIT 1', [email, purpose]);
  if (last && now - last.created_at < 60_000) throw new ApiError(429, 'code_cooldown', 'انتظر دقيقة قبل طلب رمز جديد');
  const code = sixDigits();
  await c.deps.db.batch([
    { sql: 'UPDATE email_codes SET consumed_at = ? WHERE email = ? AND purpose = ? AND consumed_at IS NULL', params: [now, email, purpose] },
    { sql: 'INSERT INTO email_codes(id,email,purpose,code_hash,expires_at,created_at) VALUES (?,?,?,?,?,?)', params: [newId(), email, purpose, sha256(code + email), now + CODE_TTL, now] },
  ]);
  const subject = purpose === 'verify' ? 'رمز تأكيد البريد — مؤسسة شعلة التعليمية' : 'رمز استعادة كلمة المرور — مؤسسة شعلة التعليمية';
  await c.deps.mail.send({ to: email, subject, body: `رمزك هو: ${code}\nصالح لمدة 10 دقائق. إذا لم تطلب هذا الرمز فتجاهل الرسالة.` });
}

async function consumeCode(c: Ctx, email: string, purpose: string, code: string) {
  const now = c.deps.clock.now();
  const row = await c.deps.db.get<any>('SELECT * FROM email_codes WHERE email = ? AND purpose = ? AND consumed_at IS NULL ORDER BY created_at DESC LIMIT 1', [email, purpose]);
  if (!row || row.expires_at < now) throw bad('code_expired', 'انتهت صلاحية الرمز، اطلب رمزًا جديدًا');
  if (row.attempts >= CODE_MAX_ATTEMPTS) throw bad('code_locked', 'تجاوزت عدد المحاولات، اطلب رمزًا جديدًا');
  if (row.code_hash !== sha256(code + email)) {
    await c.deps.db.run('UPDATE email_codes SET attempts = attempts + 1 WHERE id = ?', [row.id]);
    throw bad('code_invalid', 'الرمز غير صحيح');
  }
  const r = await c.deps.db.run('UPDATE email_codes SET consumed_at = ? WHERE id = ? AND consumed_at IS NULL', [now, row.id]);
  if (!r.changes) throw bad('code_expired', 'انتهت صلاحية الرمز');
}

async function uniquePublicId(c: Ctx) {
  for (let i = 0; i < 8; i++) {
    const id = 'S' + randomCode(7);
    if (!(await c.deps.db.get('SELECT 1 FROM users WHERE public_id = ?', [id]))) return id;
  }
  throw new Error('public id space exhausted');
}

async function createSession(c: Ctx, userId: string, deviceId: string) {
  const token = newToken();
  const now = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: 'INSERT INTO sessions(token_hash,user_id,device_id,created_at,last_seen_at) VALUES (?,?,?,?,?)', params: [sha256(token), userId, deviceId, now, now] },
    { sql: 'UPDATE users SET last_seen_at = ? WHERE id = ?', params: [now, userId] },
  ]);
  return token;
}

function assertNotBanned(c: Ctx, u: any) {
  if (u.status === 'banned' && (u.ban_until === null || u.ban_until > c.deps.clock.now())) {
    throw forbidden('account_banned', u.ban_reason ? `تم إيقاف الحساب: ${u.ban_reason}` : 'تم إيقاف الحساب، تواصل مع الدعم الفني',
      { until: u.ban_until });
  }
}

const TICKET_TTL = 24 * 60 * 60_000;

/** The bound row was made with the old random id: keep the row, store the permanent id. */
async function upgradeFingerprint(c: Ctx, cur: any, dev: DeviceInfo) {
  const clash = await c.deps.db.get<any>('SELECT id FROM devices WHERE user_id = ? AND fingerprint = ?', [cur.user_id, dev.fingerprint]);
  const drop = clash ? [{ sql: 'UPDATE devices SET fingerprint = ? WHERE id = ?', params: [`${dev.fingerprint}:old:${clash.id}`, clash.id] }] : [];
  await c.deps.db.batch([...drop, { sql: 'UPDATE devices SET fingerprint = ?, model = COALESCE(?, model), platform = COALESCE(?, platform) WHERE id = ?', params: [dev.fingerprint, dev.model, dev.platform, cur.id] }]);
}

/** Signed-in phones report their permanent id once, so a reinstall later is still "the same phone". */
export async function syncDevice(c: Ctx, body: any) {
  const dev = readDevice(body);
  const cur = await c.deps.db.get<any>('SELECT * FROM devices WHERE id = ?', [c.user!.deviceId]);
  if (cur && cur.fingerprint !== dev.fingerprint && dev.legacy && cur.fingerprint === dev.legacy) await upgradeFingerprint(c, cur, dev);
  return { ok: true };
}

/**
 * Binds or checks the device after identity is proven. One device per account, kept after logout.
 * A different device gets a short-lived ticket to file a device-change request.
 */
async function bindOrReject(c: Ctx, u: any, dev: DeviceInfo): Promise<string> {
  const now = c.deps.clock.now();
  if (u.bound_device_id) {
    const cur = await c.deps.db.get<any>('SELECT * FROM devices WHERE id = ?', [u.bound_device_id]);
    if (cur && cur.fingerprint === dev.fingerprint) return cur.id;
    if (cur && dev.legacy && cur.fingerprint === dev.legacy) { await upgradeFingerprint(c, cur, dev); return cur.id; }
    const ticket = makeSignedToken(c.deps.cfg.mediaSecret, { t: 'dev', u: u.id, fp: dev.fingerprint, m: dev.model, p: dev.platform, exp: now + TICKET_TTL });
    const pending = await c.deps.db.get('SELECT id FROM device_requests WHERE user_id = ? AND status = ?', [u.id, 'pending']);
    throw forbidden('device_conflict', 'حسابك مفعّل على هاتف آخر. أرسل طلب النقل ووافق عليه من هاتفك القديم', { ticket, pendingRequest: !!pending, currentModel: cur?.model ?? null });
  }
  const existing = await c.deps.db.get<any>('SELECT id FROM devices WHERE user_id = ? AND fingerprint = ?', [u.id, dev.fingerprint]);
  const deviceId = existing?.id ?? newId();
  await c.deps.db.batch([
    existing
      ? { sql: 'UPDATE devices SET unbound_at = NULL, bound_at = ?, model = ?, platform = ? WHERE id = ?', params: [now, dev.model, dev.platform, deviceId] }
      : { sql: 'INSERT INTO devices(id,user_id,fingerprint,model,platform,bound_at) VALUES (?,?,?,?,?,?)', params: [deviceId, u.id, dev.fingerprint, dev.model, dev.platform, now] },
    { sql: 'UPDATE users SET bound_device_id = ? WHERE id = ? AND bound_device_id IS NULL', params: [deviceId, u.id] },
  ]);
  const check = await c.deps.db.get<any>('SELECT bound_device_id FROM users WHERE id = ?', [u.id]);
  if (check.bound_device_id !== deviceId) return bindOrReject(c, { ...u, bound_device_id: check.bound_device_id }, dev);
  return deviceId;
}

export async function register(c: Ctx, body: any) {
  const now = c.deps.clock.now();
  limit(`register:${c.ip}`, 10, 60 * 60_000, now);
  const fullName = v.fullName(body.fullName);
  const email = v.email(body.email);
  const whatsapp = v.phone(body.whatsapp);
  const countryCode = v.str(body.countryCode, 'countryCode', { max: 6 }).replace(/[^\d+]/g, '');
  const pw = v.password(body.password);
  if (body.passwordConfirm !== undefined && body.passwordConfirm !== body.password) throw bad('passwords_mismatch', 'كلمتا المرور غير متطابقتين');
  if (body.acceptTerms !== true) throw bad('terms_required', 'يجب الموافقة على الشروط وسياسة الخصوصية');
  const dev = readDevice(body);
  if (await c.deps.db.get('SELECT 1 FROM users WHERE email = ?', [email])) throw conflict('email_taken', 'هذا البريد مسجّل مسبقًا. سجّل الدخول أو استعد كلمة المرور');
  const id = newId();
  const publicId = await uniquePublicId(c);
  const hash = await hashPassword(pw);
  await c.deps.db.batch([
    { sql: 'INSERT INTO users(id,public_id,full_name,email,whatsapp,country_code,password_hash,created_at,lang) VALUES (?,?,?,?,?,?,?,?,?)',
      params: [id, publicId, fullName, email, whatsapp, countryCode, hash, now, c.lang] },
    auditStmt(c, 'user.register', 'user', id),
  ]);
  if (await emailVerificationRequired(c)) {
    await issueCode(c, email, 'verify');
    return { verificationRequired: true, email };
  }
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE id = ?', [id]);
  const deviceId = await bindOrReject(c, u, dev);
  return { verificationRequired: false, token: await createSession(c, id, deviceId) };
}

export async function verifyEmail(c: Ctx, body: any) {
  const email = v.email(body.email);
  const code = v.str(body.code, 'code', { min: 6, max: 6 });
  limit(`verify:${c.ip}`, 30, 60 * 60_000, c.deps.clock.now());
  await consumeCode(c, email, 'verify', code);
  await c.deps.db.run('UPDATE users SET email_verified = 1 WHERE email = ?', [email]);
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE email = ?', [email]);
  if (!u) throw notFound();
  assertNotBanned(c, u);
  const deviceId = await bindOrReject(c, u, readDevice(body));
  return { token: await createSession(c, u.id, deviceId) };
}

export async function resendCode(c: Ctx, body: any) {
  const email = v.email(body.email);
  const purpose = v.oneOf(body.purpose, 'purpose', ['verify', 'reset'] as const, 'verify');
  const u = await c.deps.db.get<any>('SELECT email_verified FROM users WHERE email = ?', [email]);
  if (u && (purpose === 'reset' || !u.email_verified)) await issueCode(c, email, purpose);
  return { ok: true }; // never reveal whether the email exists
}

export async function login(c: Ctx, body: any) {
  const now = c.deps.clock.now();
  const email = v.email(body.email);
  const pw = v.str(body.password, 'password', { max: 128, trim: false });
  limit(`login:${c.ip}`, 30, 15 * 60_000, now);
  limit(`login:${email}`, 8, 15 * 60_000, now);
  const dev = readDevice(body);
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE email = ?', [email]);
  if (!u || !(await verifyPassword(pw, u.password_hash))) throw unauthorized('invalid_credentials', 'البريد أو كلمة المرور غير صحيحة');
  assertNotBanned(c, u);
  if (!u.email_verified && (await emailVerificationRequired(c))) {
    await issueCode(c, email, 'verify').catch(() => {});
    throw forbidden('email_unverified', 'أكّد بريدك الإلكتروني أولًا. أرسلنا لك رمزًا جديدًا', { email });
  }
  const deviceId = await bindOrReject(c, u, dev);
  return { token: await createSession(c, u.id, deviceId) };
}

async function verifyGoogleToken(c: Ctx, idToken: string) {
  const g = await setting<any>(c, 'google', null);
  if (!g?.enabled || !Array.isArray(g.clientIds) || !g.clientIds.length) throw new ApiError(503, 'google_disabled', 'الدخول عبر Google غير مفعّل بعد');
  const r = await fetch('https://oauth2.googleapis.com/tokeninfo?id_token=' + encodeURIComponent(idToken));
  if (!r.ok) throw unauthorized('google_invalid', 'تعذّر التحقق من حساب Google');
  const info: any = await r.json();
  if (!g.clientIds.includes(info.aud) || !['accounts.google.com', 'https://accounts.google.com'].includes(info.iss)) throw unauthorized('google_invalid', 'تعذّر التحقق من حساب Google');
  if (Number(info.exp) * 1000 < c.deps.clock.now()) throw unauthorized('google_expired', 'انتهت صلاحية تسجيل Google');
  if (info.email_verified !== 'true' && info.email_verified !== true) throw unauthorized('google_unverified', 'بريد Google غير مؤكد');
  return { sub: String(info.sub), email: String(info.email).toLowerCase(), name: String(info.name ?? '') };
}

export async function google(c: Ctx, body: any, verifier = verifyGoogleToken) {
  limit(`google:${c.ip}`, 30, 15 * 60_000, c.deps.clock.now());
  const g = await verifier(c, v.str(body.idToken, 'idToken', { max: 4096 }));
  const dev = readDevice(body);
  let u = await c.deps.db.get<any>('SELECT * FROM users WHERE google_sub = ?', [g.sub]);
  if (!u) {
    const byEmail = await c.deps.db.get<any>('SELECT * FROM users WHERE email = ?', [g.email]);
    if (byEmail) {
      // Never merge on email alone: the owner of the existing account must prove it with its password.
      if (!body.linkPassword) throw conflict('link_required', 'يوجد حساب بهذا البريد. أدخل كلمة مروره لربطه بحساب Google', { email: g.email });
      limit(`login:${g.email}`, 8, 15 * 60_000, c.deps.clock.now());
      if (!(await verifyPassword(String(body.linkPassword), byEmail.password_hash))) throw unauthorized('invalid_credentials', 'كلمة المرور غير صحيحة');
      await c.deps.db.batch([
        { sql: 'UPDATE users SET google_sub = ?, email_verified = 1 WHERE id = ? AND google_sub IS NULL', params: [g.sub, byEmail.id] },
        auditStmt(c, 'user.link_google', 'user', byEmail.id),
      ]);
      u = { ...byEmail, google_sub: g.sub };
    } else {
      const id = newId();
      await c.deps.db.batch([
        { sql: 'INSERT INTO users(id,public_id,full_name,email,email_verified,google_sub,created_at,lang) VALUES (?,?,?,?,1,?,?,?)',
          params: [id, await uniquePublicId(c), g.name || g.email.split('@')[0], g.email, g.sub, c.deps.clock.now(), c.lang] },
        auditStmt(c, 'user.register_google', 'user', id),
      ]);
      u = await c.deps.db.get<any>('SELECT * FROM users WHERE id = ?', [id]);
    }
  }
  assertNotBanned(c, u);
  const deviceId = await bindOrReject(c, u, dev);
  const token = await createSession(c, u.id, deviceId);
  return { token, profileIncomplete: !u.whatsapp || !v.nameComplete(u.full_name) };
}

export async function forgot(c: Ctx, body: any) {
  const email = v.email(body.email);
  limit(`forgot:${c.ip}`, 10, 60 * 60_000, c.deps.clock.now());
  const u = await c.deps.db.get('SELECT id FROM users WHERE email = ?', [email]);
  if (u) await issueCode(c, email, 'reset').catch((e) => { if (!(e instanceof ApiError)) throw e; });
  return { ok: true };
}

/** Reset ends every session but keeps the device binding (spec §03.3). */
export async function resetPassword(c: Ctx, body: any) {
  const email = v.email(body.email);
  const code = v.str(body.code, 'code', { min: 6, max: 6 });
  const pw = v.password(body.newPassword);
  await consumeCode(c, email, 'reset', code);
  const u = await c.deps.db.get<any>('SELECT id FROM users WHERE email = ?', [email]);
  if (!u) throw notFound();
  const now = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: 'UPDATE users SET password_hash = ?, email_verified = 1 WHERE id = ?', params: [await hashPassword(pw), u.id] },
    { sql: "UPDATE sessions SET revoked_at = ?, revoke_reason = 'password_reset' WHERE user_id = ? AND revoked_at IS NULL", params: [now, u.id] },
    auditStmt(c, 'user.password_reset', 'user', u.id),
  ]);
  return { ok: true };
}

export async function logout(c: Ctx) {
  await c.deps.db.run("UPDATE sessions SET revoked_at = ?, revoke_reason = 'logout' WHERE token_hash = ?", [c.deps.clock.now(), c.user!.tokenHash]);
  return { ok: true };
}

function readTicket(c: Ctx, body: any) {
  const t = readSignedToken<any>(c.deps.cfg.mediaSecret, v.str(body.ticket, 'ticket', { max: 2048 }));
  if (!t || t.t !== 'dev' || t.exp < c.deps.clock.now()) throw unauthorized('ticket_expired', 'انتهت صلاحية الطلب، سجّل الدخول من جديد');
  return t as { u: string; fp: string; m: string | null; p: string | null; exp: number };
}

const pendingFor = (c: Ctx, userId: string) => c.deps.db.get<any>("SELECT * FROM device_requests WHERE user_id = ? AND status = 'pending'", [userId]);
const cancelStmt = (c: Ctx, id: string) => ({ sql: "UPDATE device_requests SET status = 'cancelled', decided_at = ? WHERE id = ? AND status = 'pending'", params: [c.deps.clock.now(), id] });

/** New phone → old phone. The administration is not involved. Repeating it just refreshes the request. */
export async function requestTransfer(c: Ctx, body: any) {
  const t = readTicket(c, body);
  const now = c.deps.clock.now();
  limit(`transfer:${t.u}`, 12, 60 * 60_000, now);
  const u = await c.deps.db.get<any>('SELECT id, bound_device_id FROM users WHERE id = ?', [t.u]);
  if (!u) throw notFound();
  const pending = await pendingFor(c, u.id);
  if (pending?.new_fingerprint === t.fp) {
    await c.deps.db.run('UPDATE device_requests SET created_at = ? WHERE id = ?', [now, pending.id]);
    return { ok: true, requestId: pending.id };
  }
  const id = newId();
  await c.deps.db.batch([
    ...(pending ? [cancelStmt(c, pending.id)] : []),
    { sql: 'INSERT INTO device_requests(id,user_id,old_device_id,new_fingerprint,new_model,new_platform,reason,escalated,created_at) VALUES (?,?,?,?,?,?,?,0,?)',
      params: [id, u.id, u.bound_device_id, t.fp, t.m, t.p, 'نقل من الهاتف القديم', now] },
    auditStmt(c, 'device.transfer_request', 'user', u.id, { requestId: id }),
  ]);
  await notifyUser(c.deps, u.id, 'device', 'طلب نقل حسابك', `${t.m ?? 'هاتف جديد'} يطلب نقل الحساب إليه. وافق أو ارفض من هنا`, 'transfer', `transfer:${id}`);
  return { ok: true, requestId: id };
}

/** Polled by the new phone. Once approved it is signed in directly; no second login. */
export async function transferStatus(c: Ctx, body: any) {
  const t = readTicket(c, body);
  const r = await c.deps.db.get<any>('SELECT * FROM device_requests WHERE user_id = ? AND new_fingerprint = ? ORDER BY created_at DESC, rowid DESC LIMIT 1', [t.u, t.fp]);
  if (!r) return { status: 'none' };
  if (r.status !== 'approved') return { status: r.status, note: r.decision_note ?? null };
  const u = await c.deps.db.get<any>('SELECT * FROM users WHERE id = ?', [t.u]);
  assertNotBanned(c, u);
  const d = await c.deps.db.get<any>('SELECT id, fingerprint FROM devices WHERE id = ?', [u.bound_device_id]);
  if (d?.fingerprint !== t.fp) return { status: 'none' };
  return { status: 'approved', token: await createSession(c, u.id, d.id) };
}

/** Old phone: the request waiting for its owner's answer, if any. */
export async function myTransfer(c: Ctx) {
  const r = await pendingFor(c, c.user!.id);
  if (!r || (!r.escalated && c.deps.clock.now() - r.created_at > TICKET_TTL)) return { request: null };
  const cur = await c.deps.db.get<any>('SELECT model FROM devices WHERE id = ?', [c.user!.deviceId]);
  return { request: { id: r.id, newModel: r.new_model, newPlatform: r.new_platform, currentModel: cur?.model ?? null, createdAt: r.created_at } };
}

export async function decideMyTransfer(c: Ctx, id: string, approve: boolean) {
  const r = await c.deps.db.get<any>('SELECT user_id FROM device_requests WHERE id = ?', [id]);
  if (!r || r.user_id !== c.user!.id) throw notFound();
  return decideDeviceRequest(c, id, approve, null);
}

/** Old phone lost or broken: only then does the request reach the administration. */
export async function requestDeviceChange(c: Ctx, body: any) {
  const t = readTicket(c, body);
  const reason = v.str(body.reason, 'reason', { min: 3, max: 500 });
  const u = await c.deps.db.get<any>('SELECT id, full_name, email, bound_device_id FROM users WHERE id = ?', [t.u]);
  if (!u) throw notFound();
  const pending = await pendingFor(c, u.id);
  if (pending?.escalated && pending.new_fingerprint === t.fp) throw conflict('request_pending', 'لديك طلب تغيير جهاز قيد المراجعة');
  const id = newId();
  try {
    await c.deps.db.batch([
      ...(pending ? [cancelStmt(c, pending.id)] : []),
      { sql: 'INSERT INTO device_requests(id,user_id,old_device_id,new_fingerprint,new_model,new_platform,reason,created_at) VALUES (?,?,?,?,?,?,?,?)',
        params: [id, u.id, u.bound_device_id, t.fp, t.m, t.p, reason, c.deps.clock.now()] },
      auditStmt(c, 'device.request', 'user', u.id, { requestId: id }),
    ]);
  } catch (e) {
    if (String(e).includes('UNIQUE')) throw conflict('request_pending', 'لديك طلب تغيير جهاز قيد المراجعة');
    throw e;
  }
  await notifyAdmins(c.deps, 'device_request', 'طلب تغيير جهاز', `${u.full_name} — ${reason.slice(0, 80)}`, `requests/device/${id}`);
  return { ok: true, requestId: id };
}

/** Approval moves the binding: old sessions end, account/progress/purchases are untouched. */
export async function decideDeviceRequest(c: Ctx, id: string, approve: boolean, note: string | null) {
  const r = await c.deps.db.get<any>('SELECT * FROM device_requests WHERE id = ?', [id]);
  if (!r) throw notFound();
  const now = c.deps.clock.now();
  const by = c.admin ? c.admin.id : `user:${c.user!.id}`; // the old phone itself, or an admin
  if (!approve) {
    const res = await c.deps.db.run("UPDATE device_requests SET status = 'rejected', decided_by = ?, decided_at = ?, decision_note = ? WHERE id = ? AND status = 'pending'", [by, now, note, id]);
    if (!res.changes) throw conflict('already_decided', 'تم حسم هذا الطلب مسبقًا');
    await audit(c, 'device.reject', 'user', r.user_id, { id, note });
    await notifyUser(c.deps, r.user_id, 'device', 'طلب تغيير الجهاز', note ? `لم تتم الموافقة على طلبك: ${note}` : 'لم تتم الموافقة على طلب تغيير الجهاز', null);
    return { ok: true };
  }
  // Atomic claim: exactly one admin decision wins; the follow-up steps are idempotent.
  const claim = await c.deps.db.run("UPDATE device_requests SET status = 'approved', decided_by = ?, decided_at = ?, decision_note = ? WHERE id = ? AND status = 'pending'", [by, now, note, id]);
  if (!claim.changes) throw conflict('already_decided', 'تم حسم هذا الطلب مسبقًا');
  await c.deps.db.batch([
    { sql: "UPDATE sessions SET revoked_at = ?, revoke_reason = 'device_moved' WHERE user_id = ? AND revoked_at IS NULL", params: [now, r.user_id] },
    { sql: 'UPDATE devices SET unbound_at = ? WHERE user_id = ? AND unbound_at IS NULL', params: [now, r.user_id] },
    { sql: 'INSERT INTO devices(id,user_id,fingerprint,model,platform,bound_at) VALUES (?,?,?,?,?,?) ON CONFLICT(user_id,fingerprint) DO UPDATE SET unbound_at = NULL, bound_at = excluded.bound_at', params: [newId(), r.user_id, r.new_fingerprint, r.new_model, r.new_platform, now] },
    { sql: 'UPDATE users SET bound_device_id = (SELECT id FROM devices WHERE user_id = ? AND fingerprint = ?) WHERE id = ?', params: [r.user_id, r.new_fingerprint, r.user_id] },
    auditStmt(c, 'device.approve', 'user', r.user_id, { id, note }),
  ]);
  await notifyUser(c.deps, r.user_id, 'device', 'تمت الموافقة على تغيير الجهاز', 'يمكنك الآن تسجيل الدخول من جهازك الجديد', null);
  return { ok: true };
}

/** Admin-initiated move/unbind: next successful login binds the new device. */
export async function unbindDevice(c: Ctx, userId: string) {
  const now = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: "UPDATE sessions SET revoked_at = ?, revoke_reason = 'admin_unbind' WHERE user_id = ? AND revoked_at IS NULL", params: [now, userId] },
    { sql: 'UPDATE devices SET unbound_at = ? WHERE user_id = ? AND unbound_at IS NULL', params: [now, userId] },
    { sql: 'UPDATE users SET bound_device_id = NULL WHERE id = ?', params: [userId] },
    auditStmt(c, 'device.unbind', 'user', userId),
  ]);
  return { ok: true };
}

// ── Request authentication ──

function bearer(c: Ctx) {
  const h = c.req.headers.get('authorization') ?? '';
  return h.startsWith('Bearer ') ? h.slice(7).trim() : null;
}

export async function authUser(c: Ctx, required = true): Promise<AuthUser | undefined> {
  const tok = bearer(c);
  if (!tok) { if (required) throw unauthorized('login_required', 'سجّل الدخول للمتابعة'); return undefined; }
  const th = sha256(tok);
  const s = await c.deps.db.get<any>(
    `SELECT s.token_hash, s.device_id, s.revoked_at, s.revoke_reason, s.last_seen_at, u.id, u.public_id, u.full_name, u.email, u.status, u.ban_until, u.ban_reason, u.bound_device_id
     FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?`, [th]);
  if (!s || s.revoked_at) {
    if (!required) return undefined;
    throw unauthorized(s?.revoke_reason === 'device_moved' ? 'session_device_moved' : 'session_expired', 'انتهت الجلسة، سجّل الدخول من جديد');
  }
  if (s.bound_device_id !== s.device_id) throw unauthorized('session_device_moved', 'تم نقل حسابك إلى جهاز آخر');
  assertNotBanned(c, s);
  const now = c.deps.clock.now();
  if (now - s.last_seen_at > SEEN_THROTTLE) {
    await c.deps.db.batch([
      { sql: 'UPDATE sessions SET last_seen_at = ? WHERE token_hash = ?', params: [now, th] },
      { sql: 'UPDATE users SET last_seen_at = ? WHERE id = ?', params: [now, s.id] },
    ]);
  }
  c.user = { id: s.id, publicId: s.public_id, fullName: s.full_name, email: s.email, deviceId: s.device_id, tokenHash: th, status: s.status };
  return c.user;
}

export async function adminLogin(c: Ctx, body: any) {
  const now = c.deps.clock.now();
  const username = v.str(body.username, 'username', { max: 64 });
  const pw = v.str(body.password, 'password', { max: 128, trim: false });
  limit(`alogin:${c.ip}`, 20, 15 * 60_000, now);
  limit(`alogin:${username.toLowerCase()}`, 6, 15 * 60_000, now);
  const a = await c.deps.db.get<any>('SELECT * FROM admins WHERE username = ?', [username]);
  if (!a || a.disabled || !(await verifyPassword(pw, a.password_hash))) throw unauthorized('invalid_credentials', 'اسم المستخدم أو كلمة المرور غير صحيحة');
  const token = newToken();
  await c.deps.db.batch([
    { sql: 'INSERT INTO admin_sessions(token_hash,admin_id,user_agent,created_at,last_seen_at) VALUES (?,?,?,?,?)', params: [sha256(token), a.id, (c.req.headers.get('user-agent') ?? '').slice(0, 200), now, now] },
    { sql: 'INSERT INTO audit_log(id,actor_type,actor_id,action,created_at) VALUES (?,?,?,?,?)', params: [newId(), 'admin', a.id, 'admin.login', now] },
  ]);
  return { token, admin: { id: a.id, username: a.username, displayName: a.display_name, role: a.role } };
}

export async function authAdmin(c: Ctx): Promise<AuthAdmin> {
  const tok = bearer(c);
  if (!tok) throw unauthorized('login_required', 'سجّل الدخول للمتابعة');
  const th = sha256(tok);
  const row = await c.deps.db.get<any>(
    'SELECT s.revoked_at, s.last_seen_at, a.* FROM admin_sessions s JOIN admins a ON a.id = s.admin_id WHERE s.token_hash = ?', [th]);
  if (!row || row.revoked_at || row.disabled) throw unauthorized('session_expired', 'انتهت الجلسة، سجّل الدخول من جديد');
  const now = c.deps.clock.now();
  if (now - row.last_seen_at > SEEN_THROTTLE) await c.deps.db.run('UPDATE admin_sessions SET last_seen_at = ? WHERE token_hash = ?', [now, th]);
  c.admin = { id: row.id, username: row.username, displayName: row.display_name, role: row.role, permissions: parse(row.permissions, []), tokenHash: th };
  return c.admin;
}

export function requirePerm(c: Ctx, perm: string) {
  if (perm === '*self') return; // any signed-in admin
  const p = c.admin?.permissions ?? [];
  if (!p.includes('*') && !p.includes(perm)) throw forbidden('permission_denied', 'لا تملك صلاحية تنفيذ هذا الإجراء');
}

export async function adminChangePassword(c: Ctx, body: any) {
  const cur = v.str(body.currentPassword, 'currentPassword', { max: 128, trim: false });
  const next = v.password(body.newPassword);
  const a = await c.deps.db.get<any>('SELECT password_hash FROM admins WHERE id = ?', [c.admin!.id]);
  if (!(await verifyPassword(cur, a.password_hash))) throw bad('invalid_current_password', 'كلمة المرور الحالية غير صحيحة');
  const now = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: 'UPDATE admins SET password_hash = ?, password_changed_at = ? WHERE id = ?', params: [await hashPassword(next), now, c.admin!.id] },
    { sql: 'UPDATE admin_sessions SET revoked_at = ? WHERE admin_id = ? AND token_hash != ? AND revoked_at IS NULL', params: [now, c.admin!.id, c.admin!.tokenHash] },
    auditStmt(c, 'admin.password_change', 'admin', c.admin!.id),
  ]);
  return { ok: true };
}

export async function createAdmin(deps: { db: any; clock: { now(): number } }, username: string, displayName: string, password: string, role = 'admin') {
  const id = newId();
  await deps.db.run('INSERT INTO admins(id,username,display_name,password_hash,role,created_at) VALUES (?,?,?,?,?,?)',
    [id, username, displayName, await hashPassword(password), role, deps.clock.now()]);
  return id;
}
