// Human support chat, independent of Farouq. Guests and device-blocked users get a limited
// thread bound to a private guest token — no account data is revealed to them.
import type { Ctx } from '../context.ts';
import { bad, forbidden, notFound } from '../lib/http.ts';
import { newId, newToken, sha256 } from '../lib/crypto.ts';
import * as v from '../lib/validate.ts';
import { notifyAdmins, notifyUser } from './notify.ts';
import { saveUpload } from './files.ts';
import { limit } from './ratelimit.ts';

async function threadFor(c: Ctx, create: boolean, orderId: string | null = null) {
  const t = await c.deps.db.get<any>("SELECT * FROM support_threads WHERE user_id = ? ORDER BY last_message_at DESC LIMIT 1", [c.user!.id]);
  if (t || !create) return t;
  const id = newId();
  const now = c.deps.clock.now();
  await c.deps.db.run('INSERT INTO support_threads(id,user_id,order_id,last_message_at,created_at) VALUES (?,?,?,?,?)', [id, c.user!.id, orderId, now, now]);
  return c.deps.db.get<any>('SELECT * FROM support_threads WHERE id = ?', [id]);
}

async function messagesOf(c: Ctx, threadId: string) {
  return c.deps.db.all('SELECT id, sender, body, image_file AS imageFile, created_at AS createdAt FROM support_messages WHERE thread_id = ? ORDER BY created_at DESC LIMIT 100', [threadId])
    .then((r) => r.reverse());
}

export async function myThread(c: Ctx) {
  const t = await threadFor(c, false);
  if (!t) return { thread: null, messages: [] };
  await c.deps.db.run('UPDATE support_threads SET unread_user = 0 WHERE id = ?', [t.id]);
  return { thread: { id: t.id, status: t.status }, messages: await messagesOf(c, t.id) };
}

async function post(c: Ctx, t: any, sender: 'user' | 'admin', body: string, imageFile: string | null) {
  const now = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: 'INSERT INTO support_messages(id,thread_id,sender,admin_id,body,image_file,created_at) VALUES (?,?,?,?,?,?,?)', params: [newId(), t.id, sender, c.admin?.id ?? null, body, imageFile, now] },
    { sql: `UPDATE support_threads SET last_message_at = ?, status = 'open', unread_admin = unread_admin + ?, unread_user = unread_user + ? WHERE id = ?`, params: [now, sender === 'user' ? 1 : 0, sender === 'admin' ? 1 : 0, t.id] },
  ]);
}

export async function userSend(c: Ctx) {
  limit(`support:${c.user!.id}`, 30, 10 * 60_000, c.deps.clock.now());
  const ct = c.req.headers.get('content-type') ?? '';
  let text = '', imageFile: string | null = null, orderId: string | null = null;
  if (ct.includes('multipart/form-data')) {
    const f = await saveUpload(c, { kind: 'support', images: true, ownerType: 'user', ownerId: c.user!.id });
    imageFile = f.id;
  } else {
    const b: any = await c.req.json().catch(() => ({}));
    text = v.str(b.text, 'text', { max: 2000 });
    orderId = v.optStr(b.orderId, 'orderId', 40);
  }
  const t = await threadFor(c, true, orderId);
  if (orderId && !t.order_id) await c.deps.db.run('UPDATE support_threads SET order_id = ? WHERE id = ?', [orderId, t.id]);
  await post(c, t, 'user', text, imageFile);
  await notifyAdmins(c.deps, 'support', `رسالة دعم من ${c.user!.fullName}`, text ? text.slice(0, 100) : '📷 صورة', `support/${t.id}`);
  return { ok: true, messages: await messagesOf(c, t.id) };
}

// Guests: a thread token returned once, stored on the device.
export async function guestStart(c: Ctx, body: any) {
  limit(`gsupport:${c.ip}`, 5, 60 * 60_000, c.deps.clock.now());
  const name = v.str(body.name, 'name', { max: 80 });
  const contact = v.str(body.contact, 'contact', { max: 120 });
  const text = v.str(body.text, 'text', { max: 2000 });
  const token = newToken();
  const id = newId();
  const now = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: 'INSERT INTO support_threads(id,guest_name,guest_contact,guest_token_hash,last_message_at,created_at,unread_admin) VALUES (?,?,?,?,?,?,1)', params: [id, name, contact, sha256(token), now, now] },
    { sql: 'INSERT INTO support_messages(id,thread_id,sender,body,created_at) VALUES (?,?,?,?,?)', params: [newId(), id, 'user', text, now] },
  ]);
  await notifyAdmins(c.deps, 'support', `رسالة زائر: ${name}`, text.slice(0, 100), `support/${id}`);
  return { guestToken: token, threadId: id };
}

async function guestThread(c: Ctx) {
  const tok = c.req.headers.get('x-guest-token');
  if (!tok) throw forbidden();
  const t = await c.deps.db.get<any>('SELECT * FROM support_threads WHERE guest_token_hash = ?', [sha256(tok)]);
  if (!t) throw notFound();
  return t;
}

export async function guestMessages(c: Ctx) {
  const t = await guestThread(c);
  await c.deps.db.run('UPDATE support_threads SET unread_user = 0 WHERE id = ?', [t.id]);
  return { messages: await messagesOf(c, t.id) };
}

export async function guestSend(c: Ctx, body: any) {
  limit(`gsupport:${c.ip}`, 30, 60 * 60_000, c.deps.clock.now());
  const t = await guestThread(c);
  await post(c, t, 'user', v.str(body.text, 'text', { max: 2000 }), null);
  await notifyAdmins(c.deps, 'support', `رسالة زائر: ${t.guest_name}`, String(body.text).slice(0, 100), `support/${t.id}`);
  return { messages: await messagesOf(c, t.id) };
}

// ── Admin inbox ──
export async function inbox(c: Ctx) {
  const status = c.url.searchParams.get('status') ?? 'open';
  return c.deps.db.all(`SELECT t.id, t.user_id AS userId, COALESCE(u.full_name, t.guest_name) AS name, u.public_id AS publicId, t.guest_contact AS guestContact,
      t.order_id AS orderId, t.status, t.unread_admin AS unread, t.last_message_at AS lastMessageAt,
      (SELECT body FROM support_messages m WHERE m.thread_id = t.id ORDER BY created_at DESC LIMIT 1) AS lastBody
    FROM support_threads t LEFT JOIN users u ON u.id = t.user_id WHERE (? = 'all' OR t.status = ?) ORDER BY t.last_message_at DESC LIMIT 200`, [status, status]);
}

export async function adminThread(c: Ctx, id: string) {
  const t = await c.deps.db.get<any>('SELECT * FROM support_threads WHERE id = ?', [id]);
  if (!t) throw notFound();
  await c.deps.db.run('UPDATE support_threads SET unread_admin = 0 WHERE id = ?', [id]);
  const user = t.user_id ? await c.deps.db.get('SELECT id, public_id AS publicId, full_name AS name, whatsapp, country_code AS countryCode FROM users WHERE id = ?', [t.user_id]) : null;
  return { thread: { id: t.id, status: t.status, orderId: t.order_id, guestName: t.guest_name, guestContact: t.guest_contact }, user, messages: await messagesOf(c, id) };
}

export async function adminReply(c: Ctx, id: string) {
  const t = await c.deps.db.get<any>('SELECT * FROM support_threads WHERE id = ?', [id]);
  if (!t) throw notFound();
  const ct = c.req.headers.get('content-type') ?? '';
  let text = '', image: string | null = null;
  if (ct.includes('multipart/form-data')) image = (await saveUpload(c, { kind: 'support', images: true, ownerType: 'thread', ownerId: id })).id;
  else text = v.str(((await c.req.json().catch(() => ({}))) as any).text, 'text', { max: 4000 });
  if (!text && !image) throw bad('empty_message');
  await post(c, t, 'admin', text, image);
  if (t.user_id) await notifyUser(c.deps, t.user_id, 'support', 'رد من الدعم الفني', text ? text.slice(0, 120) : '📷 صورة', 'support');
  return adminThread(c, id);
}

export async function closeThread(c: Ctx, id: string, closed: boolean) {
  await c.deps.db.run('UPDATE support_threads SET status = ? WHERE id = ?', [closed ? 'closed' : 'open', id]);
  return { ok: true };
}
