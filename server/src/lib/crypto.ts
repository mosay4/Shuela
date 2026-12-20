// Ids, password hashing (scrypt), session tokens, HMAC-signed short-lived URLs.
import { randomBytes, scrypt as scryptCb, timingSafeEqual, createHash, createHmac, randomInt } from 'node:crypto';
import { promisify } from 'node:util';

const scrypt = promisify(scryptCb) as (pw: string, salt: Buffer, len: number, opts: object) => Promise<Buffer>;
const SCRYPT = { N: 16384, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };

export const newId = () => randomBytes(12).toString('base64url');
export const newToken = () => randomBytes(32).toString('base64url');
export const sha256 = (s: string | Uint8Array) => createHash('sha256').update(s).digest('hex');

const ALNUM = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I ambiguity
export function randomCode(len: number, alphabet = ALNUM) {
  let s = '';
  for (let i = 0; i < len; i++) s += alphabet[randomInt(alphabet.length)];
  return s;
}
export const sixDigits = () => String(randomInt(0, 1_000_000)).padStart(6, '0');

export async function hashPassword(pw: string): Promise<string> {
  const salt = randomBytes(16);
  const key = await scrypt(pw, salt, 32, SCRYPT);
  return `scrypt$${SCRYPT.N}$${salt.toString('base64')}$${key.toString('base64')}`;
}

export async function verifyPassword(pw: string, stored: string | null | undefined): Promise<boolean> {
  if (!stored) return false;
  const [alg, n, saltB64, keyB64] = stored.split('$');
  if (alg !== 'scrypt') return false;
  const key = Buffer.from(keyB64, 'base64');
  const got = await scrypt(pw, Buffer.from(saltB64, 'base64'), key.length, { ...SCRYPT, N: Number(n) });
  return got.length === key.length && timingSafeEqual(got, key);
}

export function safeEqual(a: string, b: string) {
  const x = Buffer.from(a), y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

export function sign(secret: string, payload: string) {
  return createHmac('sha256', secret).update(payload).digest('base64url');
}

/** token = base64url(json).sig — used for short-lived media URLs. */
export function makeSignedToken(secret: string, data: object): string {
  const body = Buffer.from(JSON.stringify(data)).toString('base64url');
  return `${body}.${sign(secret, body)}`;
}

export function readSignedToken<T>(secret: string, token: string): T | null {
  const [body, sig] = token.split('.');
  if (!body || !sig || !safeEqual(sig, sign(secret, body))) return null;
  try { return JSON.parse(Buffer.from(body, 'base64url').toString()) as T; } catch { return null; }
}
