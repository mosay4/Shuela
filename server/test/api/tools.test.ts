// Store: buying a tool, its encrypted copy opened for real with Python, one phone, one place per code.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { execFile } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { admin, call, course, device, paymentMethod, receiptForm, student, subscribe, world, DAY, type World } from '../helpers.ts';
import { addToolFile } from '../../src/services/tools.ts';

const exec = promisify(execFile);
const SECRET = 'محتوى المهارة السري: خطوات الموشن';

async function tool(w: World, a: string, o: any = {}) {
  const id = (await call(w, 'POST', '/api/v1/admin/tools', { token: a, body: { titleAr: 'مهارة الموشن جرافيك', cardAr: 'فيديو موشن من صوتك', features: ['قوالب'], ...o } })).json.id as string;
  await call(w, 'PUT', `/api/v1/admin/tools/${id}/prices`, { token: a, body: { prices: [{ currency: 'USD', price: o.price ?? 1500, compare: 3000 }], displayCurrency: 'USD' } });
  if (o.kind !== 'service') await addToolFile({ deps: w.deps, ip: '', admin: { id: 'x' } } as any, id, 'SKILL.md', Buffer.from(SECRET));
  const p = await call(w, 'PUT', `/api/v1/admin/tools/${id}/status`, { token: a, body: { status: 'published' } });
  assert.equal(p.status, 200, JSON.stringify(p.json));
  return id;
}
async function buy(w: World, s: { token: string }, a: string, id: string, m: string, body: any = {}) {
  const o = await call(w, 'POST', `/api/v1/tools/${id}/orders`, { token: s.token, body: { currency: 'USD', methodId: m } });
  assert.equal(o.status, 200, JSON.stringify(o.json));
  assert.equal((await call(w, 'POST', `/api/v1/orders/${o.json.order.id}/receipt`, { token: s.token, form: receiptForm() })).status, 200);
  const ap = await call(w, 'POST', `/api/v1/admin/orders/${o.json.order.id}/approve`, { token: a, body });
  assert.equal(ap.status, 200, JSON.stringify(ap.json));
  return o.json.order.id as string;
}
const mine = async (w: World, s: { token: string }) => (await call(w, 'GET', '/api/v1/me/tools', { token: s.token })).json.items as any[];
const code = async (w: World, s: { token: string }, id: string) => call(w, 'POST', `/api/v1/me/tools/${id}/code`, { token: s.token });
async function file(w: World, s: { token: string }, id: string) {
  return w.app.fetch(new Request(`https://test.shuela/api/v1/me/tools/${id}/file`, { headers: { authorization: `Bearer ${s.token}` } }));
}
async function unpack(bytes: Uint8Array) {
  const dir = mkdtempSync(join(tmpdir(), 'shuela-test-'));
  writeFileSync(join(dir, 'a.zip'), bytes);
  await exec('python3', ['-I', '-m', 'zipfile', '-e', join(dir, 'a.zip'), dir]);
  const folder = (await exec('ls', [dir])).stdout.split('\n').find((x) => x.startsWith('shuela-'))!;
  return { dir, folder: join(dir, folder) };
}
async function open(folder: string, c: string, home: string) {
  mkdirSync(home, { recursive: true });
  try { const r = await exec('python3', [join(folder, 'open.py'), c], { env: { ...process.env, HOME: home, TMPDIR: home, no_proxy: '*' } }); return { ok: true, out: r.stdout }; }
  catch (e: any) { return { ok: false, out: String(e.stdout) + String(e.stderr) }; }
}
/** The app behind a real port, so open.py talks to it as it will in life. */
async function listen(w: World) {
  const srv = createServer(async (req, res) => {
    const parts: Buffer[] = []; for await (const x of req) parts.push(x as Buffer);
    const r = await w.app.fetch(new Request(`http://x${req.url}`, { method: req.method, headers: req.headers as any, body: parts.length ? Buffer.concat(parts) : undefined }));
    res.writeHead(r.status, { 'content-type': 'application/json' }).end(await r.text());
  });
  await new Promise<void>((d) => srv.listen(0, '127.0.0.1', d));
  w.deps.cfg.publicBaseUrl = `http://127.0.0.1:${(srv.address() as any).port}`;
  return () => new Promise((d) => srv.close(d));
}

test('buying: receipt, approval, notification, ledger, one licence', async () => {
  const w = await world(), a = await admin(w), m = await paymentMethod(w, a), s = await student(w), id = await tool(w, a);
  const cat = (await call(w, 'GET', '/api/v1/catalog')).json.tools;
  assert.equal(cat[0].id, id); assert.equal(cat[0].prices.USD.discountPct, 50);
  const oid = await buy(w, s, a, id, m);
  const notes = (await call(w, 'GET', '/api/v1/notifications', { token: s.token })).json.items;
  assert.ok(notes.some((n: any) => n.title === 'تم شراء الأداة بنجاح' && n.link === 'my_tools'));
  assert.equal((await w.db.get<any>("SELECT COUNT(*) n FROM ledger WHERE source = 'tool_order' AND amount_minor = 1500"))!.n, 1);
  assert.equal((await call(w, 'POST', `/api/v1/admin/orders/${oid}/approve`, { token: a })).status, 409);
  assert.equal((await mine(w, s)).length, 1);
  assert.equal((await call(w, 'POST', `/api/v1/tools/${id}/orders`, { token: s.token, body: { currency: 'USD', methodId: m } })).json.error.code, 'tool_owned');
  // Courses and tools share one approvals list.
  const co = await course(w, a); await subscribe(w, s, a, co.id, m);
  const list = (await call(w, 'GET', '/api/v1/admin/orders?status=approved', { token: a })).json;
  assert.deepEqual(new Set(list.map((x: any) => x.type)), new Set(['course', 'tool']));
  assert.equal((await call(w, 'GET', '/api/v1/admin/finance', { token: a })).json.byTool.length, 1);
  const csv = await w.app.fetch(new Request('https://test.shuela/api/v1/admin/finance/ledger.csv', { headers: { authorization: `Bearer ${a}` } }));
  assert.match(await csv.text(), /مهارة الموشن/);
});

test('the originals and the delivered copy are unreadable; the code opens it; another place is refused, then locked', async () => {
  const w = await world(), a = await admin(w), m = await paymentMethod(w, a), s = await student(w), id = await tool(w, a);
  for (const [k, b] of w.storage.map) if (k.startsWith('tools/')) assert.ok(!Buffer.from(b).includes(Buffer.from('السري')));
  w.clock.set(Date.now()); // open.py uses the real clock
  const close = await listen(w);
  await buy(w, s, a, id, m);
  const lic = (await mine(w, s))[0].id;
  const r = await file(w, s, lic); assert.equal(r.status, 200);
  const { dir, folder } = await unpack(new Uint8Array(await r.arrayBuffer()));
  try {
    const blob = readFileSync(join(folder, 'tool.shuela'));
    assert.ok(!blob.includes(Buffer.from('السري')) && !blob.includes(Buffer.from(lic)));
    const c1 = (await code(w, s, lic)).json.code as string;
    assert.match(c1, /^SHU-[A-Z2-7-]{40,}$/);
    const good = await open(folder, c1, join(dir, 'pc1'));
    assert.ok(good.ok, good.out);
    assert.equal(readFileSync(join(/Opened in: (.+)/.exec(good.out)![1], 'SKILL.md'), 'utf8'), SECRET);
    assert.ok((await open(folder, c1, join(dir, 'pc1'))).ok, 'same place again');
    for (let i = 2; i <= 4; i++) assert.equal((await open(folder, c1, join(dir, `pc${i}`))).ok, false);
    assert.equal((await mine(w, s))[0].status, 'locked');
    assert.equal((await code(w, s, lic)).json.error.code, 'tool_locked');
    assert.equal((await open(folder, c1, join(dir, 'pc1'))).ok, false, 'locked everywhere');
    // Appeal → the administration opens it.
    await call(w, 'POST', `/api/v1/me/tools/${lic}/request`, { token: s.token, body: { reason: 'استخدمته بالخطأ مرتين' } });
    const rq = (await call(w, 'GET', '/api/v1/admin/requests/tools', { token: a })).json[0];
    assert.equal(rq.kind, 'unlock');
    await call(w, 'POST', `/api/v1/admin/requests/tools/${rq.id}`, { token: a, body: { approve: true } });
    const c2 = (await code(w, s, lic)).json.code;
    assert.ok((await open(folder, c2, join(dir, 'pc9'))).ok);
    assert.equal((await open(folder, 'SHU-' + 'A'.repeat(45), join(dir, 'pc9'))).ok, false);
    // A code of yesterday no longer opens, even with no connection.
    const { makeCode } = await import('../../src/services/tool_pack.ts');
    const { unseal } = await import('../../src/services/tool_pack.ts');
    const key = unseal('test-tools-key', Buffer.from((await w.db.get<any>('SELECT key_enc FROM tool_licenses WHERE id = ?', [lic]))!.key_enc, 'base64'));
    const old = await open(folder, makeCode(lic, key, Date.now() - DAY).code, join(dir, 'pc9'));
    assert.ok(!old.ok && old.out.includes('انتهت مدة'));
    await close();
    const c3 = (await code(w, s, lic)).json.code;
    assert.ok((await open(folder, c3, join(dir, 'pc10'))).ok, 'normal mode opens without a connection');
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test('strict tool opens only when the server agrees', async () => {
  const w = await world(), a = await admin(w), m = await paymentMethod(w, a), s = await student(w), id = await tool(w, a, { strict: true });
  w.clock.set(Date.now());
  const close = await listen(w);
  await buy(w, s, a, id, m);
  const lic = (await mine(w, s))[0].id;
  const { dir, folder } = await unpack(new Uint8Array(await (await file(w, s, lic)).arrayBuffer()));
  try {
    const c = (await code(w, s, lic)).json.code;
    assert.ok((await open(folder, c, join(dir, 'a'))).ok);
    await close();
    const off = await open(folder, c, join(dir, 'a'));
    assert.ok(!off.ok && off.out.includes('تحتاج اتصالًا'));
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test('one phone: another phone is refused until the administration approves the move', async () => {
  const w = await world(), a = await admin(w), m = await paymentMethod(w, a), s = await student(w), id = await tool(w, a);
  await buy(w, s, a, id, m);
  const lic = (await mine(w, s))[0].id;
  await call(w, 'POST', `/api/v1/admin/students/${s.id}/unbind-device`, { token: a });
  const back = await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(900) } });
  const s2 = { token: back.json.token as string };
  assert.equal((await mine(w, s2))[0].thisDevice, false);
  assert.equal((await code(w, s2, lic)).json.error.code, 'tool_other_device');
  assert.equal((await file(w, s2, lic)).status, 403);
  const ask = () => call(w, 'POST', `/api/v1/me/tools/${lic}/request`, { token: s2.token, body: { reason: 'اشتريت هاتفًا جديدًا' } });
  assert.equal((await ask()).status, 200); assert.equal((await ask()).json.error.code, 'request_pending');
  const list = () => call(w, 'GET', '/api/v1/admin/requests/tools', { token: a });
  await call(w, 'POST', `/api/v1/admin/requests/tools/${(await list()).json[0].id}`, { token: a, body: { approve: false, note: 'وضّح السبب أكثر' } });
  assert.equal((await mine(w, s2))[0].request.note, 'وضّح السبب أكثر');
  await ask();
  await call(w, 'POST', `/api/v1/admin/requests/tools/${(await list()).json[0].id}`, { token: a, body: { approve: true } });
  assert.equal((await mine(w, s2))[0].thisDevice, true);
  assert.equal((await code(w, s2, lic)).status, 200);
});

test('a move approved before changing the phone follows the student to the next one', async () => {
  const w = await world(), a = await admin(w), m = await paymentMethod(w, a), s = await student(w), id = await tool(w, a);
  await buy(w, s, a, id, m);
  const lic = (await mine(w, s))[0].id;
  await call(w, 'POST', `/api/v1/me/tools/${lic}/request`, { token: s.token, body: { reason: 'سأغيّر هاتفي' } });
  const rq = (await call(w, 'GET', '/api/v1/admin/requests/tools', { token: a })).json[0];
  await call(w, 'POST', `/api/v1/admin/requests/tools/${rq.id}`, { token: a, body: { approve: true } });
  assert.equal((await code(w, s, lic)).status, 200, 'still works here meanwhile');
  await call(w, 'POST', `/api/v1/admin/students/${s.id}/unbind-device`, { token: a });
  const t2 = (await call(w, 'POST', '/api/v1/auth/login', { body: { email: s.email, password: 'Passw0rd!x', device: device(901) } })).json.token;
  assert.equal((await code(w, { token: t2 }, lic)).status, 200);
});

test('seats, subscriptions delivered as text, tools under a lesson', async () => {
  const w = await world(), a = await admin(w), m = await paymentMethod(w, a), s = await student(w), x = await student(w), y = await student(w);
  const id = await tool(w, a, { seats: 2 });
  await buy(w, s, a, id, m);
  const lic = (await mine(w, s))[0].id;
  const pid = async (u: any) => (await w.db.get<any>('SELECT public_id p FROM users WHERE id = ?', [u.id]))!.p;
  assert.equal((await call(w, 'POST', `/api/v1/me/tools/${lic}/members`, { token: s.token, body: { publicId: await pid(x) } })).status, 200);
  assert.equal((await call(w, 'POST', `/api/v1/me/tools/${lic}/members`, { token: s.token, body: { publicId: await pid(y) } })).json.error.code, 'seats_full');
  const theirs = (await mine(w, x))[0];
  assert.ok(theirs.shared); assert.notEqual(theirs.serial, (await mine(w, s))[0].serial);
  assert.equal((await call(w, 'POST', `/api/v1/me/tools/${lic}/code`, { token: x.token })).status, 404, "not someone else's");

  const sub = await tool(w, a, { kind: 'service', titleAr: 'اشتراك Claude Pro' });
  const o = await call(w, 'POST', `/api/v1/tools/${sub}/orders`, { token: s.token, body: { currency: 'USD', methodId: m } });
  await call(w, 'POST', `/api/v1/orders/${o.json.order.id}/receipt`, { token: s.token, form: receiptForm() });
  assert.equal((await call(w, 'POST', `/api/v1/admin/orders/${o.json.order.id}/approve`, { token: a, body: {} })).json.error.code, 'delivery_required');
  await call(w, 'POST', `/api/v1/admin/orders/${o.json.order.id}/approve`, { token: a, body: { delivery: 'الحساب: a@b.c' } });
  assert.equal((await mine(w, s)).find((t) => t.tool.id === sub).delivery, 'الحساب: a@b.c');

  const co = await course(w, a); await subscribe(w, s, a, co.id, m);
  await call(w, 'PUT', `/api/v1/admin/lessons/${co.lessons[0]}/tools`, { token: a, body: { ids: [id] } });
  assert.deepEqual((await call(w, 'GET', `/api/v1/learn/${co.id}`, { token: s.token })).json.sections[0].lessons[0].tools, [id]);
});
