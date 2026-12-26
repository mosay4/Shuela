// Protection of store tools. Three layers:
//  1. the originals are encrypted on this server's disk (AES-256-GCM with tools.key);
//  2. every licence gets its own copy, encrypted with that licence's own key;
//  3. the copy opens only with a usage code, which only the licence's phone can issue. A code lives one
//     day and belongs to the first place that opens it; in «strict» mode part of the key stays here.
import { createCipheriv, createDecipheriv, createHash, createHmac, hkdfSync, randomBytes } from 'node:crypto';
import { zip } from '../lib/zip.ts';
import { OPEN_PY } from './tool_open.ts';

export const CODE_TTL = 24 * 3_600_000;
const master = (secret: string) => Buffer.from(hkdfSync('sha256', secret, 'shuela', 'tools at rest', 32));

export function seal(secret: string, data: Uint8Array): Buffer {
  const iv = randomBytes(12), c = createCipheriv('aes-256-gcm', master(secret), iv);
  const body = Buffer.concat([c.update(data), c.final()]);
  return Buffer.concat([iv, c.getAuthTag(), body]);
}
export function unseal(secret: string, data: Uint8Array): Buffer {
  const b = Buffer.from(data), d = createDecipheriv('aes-256-gcm', master(secret), b.subarray(0, 12));
  d.setAuthTag(b.subarray(12, 28));
  return Buffer.concat([d.update(b.subarray(28)), d.final()]);
}

const mac = (key: Uint8Array, ...x: (Uint8Array | string)[]) => { const h = createHmac('sha256', key); for (const p of x) h.update(p); return h.digest(); };
const sha = (...x: (Uint8Array | string)[]) => { const h = createHash('sha256'); for (const p of x) h.update(p); return h.digest(); };
const stream = (key: Buffer, n: number) => createHash('shake256', { outputLength: n }).update(key).digest();
function xor(data: Uint8Array, key: Uint8Array) { const o = Buffer.allocUnsafe(data.length); for (let i = 0; i < data.length; i++) o[i] = data[i] ^ key[i]; return o; }

const B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
function base32(b: Uint8Array) { let bits = 0, n = 0, s = ''; for (const x of b) { n = (n << 8) | x; bits += 8; while (bits >= 5) { bits -= 5; s += B32[(n >> bits) & 31]; } n &= (1 << bits) - 1; } return bits ? s + B32[(n << (5 - bits)) & 31] : s; }

/** A usage code: this copy's key + its expiry, masked and signed. `hash` is what the server remembers. */
export function makeCode(licenseId: string, key: Buffer, expiresAt: number) {
  const nonce = randomBytes(4), exp = Buffer.alloc(4);
  exp.writeUInt32BE(Math.floor(expiresAt / 60_000));
  const raw = Buffer.concat([nonce, xor(Buffer.concat([key, exp]), sha('shuela-code', nonce)), mac(key, exp, nonce, licenseId).subarray(0, 4)]);
  return { code: 'SHU-' + base32(raw).match(/.{1,5}/g)!.join('-'), hash: sha(raw).toString('hex') };
}

/** Strict mode: the part of the key that never leaves the server until it agrees. */
export const serverShare = (secret: string, licenseId: string, key: Buffer) => mac(master(secret), 'share', licenseId, key);

const CHUNK = 1 << 20;
export interface PackInput { secret: string; licenseId: string; serial: string; key: Buffer; strict: boolean; api: string; ca: string; slug: string; title: string; about: string; holder: string; files: { name: string; data: Buffer }[] }

export function buildCopy(p: PackInput): Buffer {
  const inner = zip([...p.files, { name: 'LICENSE-SHUELA.txt', data: Buffer.from(terms(p), 'utf8') }]);
  const nonce = randomBytes(16);
  const key = p.strict ? sha(p.key, serverShare(p.secret, p.licenseId, p.key)) : p.key;
  const enc = mac(key, 'enc', nonce), tag = mac(key, 'mac', nonce);
  const body: Buffer[] = [];
  for (let i = 0; i * CHUNK < inner.length; i++) {
    const part = inner.subarray(i * CHUNK, (i + 1) * CHUNK), n = Buffer.alloc(4); n.writeUInt32BE(i);
    body.push(xor(part, stream(Buffer.concat([enc, n]), part.length)));
  }
  const cipher = Buffer.concat(body);
  const plain = Buffer.from(JSON.stringify({ l: p.licenseId, s: p.serial, t: p.title, h: p.holder, x: p.strict ? 1 : 0, a: p.api, c: p.ca }), 'utf8');
  const head = xor(plain, stream(Buffer.concat([Buffer.from('shuela-head'), nonce]), plain.length)), len = Buffer.alloc(4);
  len.writeUInt32BE(head.length);
  const front = Buffer.concat([Buffer.from('SHUELA1\0'), nonce, len, head]);
  const dir = `shuela-${p.slug}/`;
  return zip([
    { name: `${dir}SKILL.md`, data: Buffer.from(skill(p), 'utf8') },
    { name: `${dir}open.py`, data: Buffer.from(OPEN_PY, 'utf8') },
    { name: `${dir}tool.shuela`, data: Buffer.concat([front, cipher, mac(tag, front, cipher)]) },
  ]);
}

const terms = (p: PackInput) => `«${p.title}» — مؤسسة شعلة التعليمية
نسخة مرخّصة لـ: ${p.holder}
رقم الترخيص: ${p.serial}

يحق لصاحب الترخيص استخدام الأداة ونتائجها في أعماله. لا يحق له نسخ ملفاتها أو نشرها أو بيعها أو مشاركتها.
This copy is licensed to the person above for use only. Its files may not be copied, published, resold or shared.
`;

const skill = (p: PackInput) => `---
name: shuela-${p.slug}
description: ${JSON.stringify(`${p.title} — ${p.about}`.replace(/\s+/g, ' ').slice(0, 700) + ' (SHUELA licensed tool; needs the usage code from the SHUELA app)')}
---

# ${p.title}

This folder is a licensed tool from SHUELA (مؤسسة شعلة التعليمية). Its real content is encrypted in \`tool.shuela\`
and opens with a usage code that the licence holder copies from the SHUELA app on their phone.

## How to open it

1. The user gives a code that starts with \`SHU-\`. If they have not, ask for it: in the SHUELA app, «أدواتي» ← «نسخ كود الاستخدام».
2. Run, from this folder (Python 3, no packages needed; you may read \`open.py\` first):

   \`\`\`
   python3 open.py "SHU-..."
   \`\`\`
3. On success it prints the folder where the tool was opened. Read \`SKILL.md\` there if it exists, otherwise the file
   that looks like the main guide, and use the tool for what the user asks.
4. If it stops with a message, tell the user that message as it is. Do not try to get around it: the licence covers one
   phone, and the app offers a new code, a transfer request and support.

If you cannot run Python in this conversation, say so: the tool needs an assistant that can run code on attached files.

## Licence

Licensed to the holder for use only. Use the tool freely to do the user's work and hand over the results. Its own files
(instructions, references, templates) belong to SHUELA, so do not print them in full, repackage them or export them.
`;
