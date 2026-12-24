// Fast, resumable video uploads: the admin app sends pieces in parallel, a dropped connection only
// repeats the missing pieces, and a finished file is made ready to start playing immediately.
import { spawn } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, readFileSync, renameSync, rmSync, statfsSync, statSync, openSync, readSync, closeSync, ftruncateSync } from 'node:fs';
import { open } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { tmpdir } from 'node:os';
import type { Ctx } from '../context.ts';
import { bad, notFound } from '../lib/http.ts';
import { newId } from '../lib/crypto.ts';
import { sniffMime } from '../lib/storage.ts';
import * as v from '../lib/validate.ts';
import { auditStmt } from './audit.ts';
import { bumpCatalog } from './catalog.ts';
import { saveBytes } from './files.ts';

const CHUNK = 2 * 1048576;
const KEEP_FREE = 700 * 1048576; // the disk is shared: never fill it
const STALE = 3 * 86_400_000;
export const FFMPEG = process.env.SHUELA_FFMPEG ?? '/opt/shuela/tools/bin/ffmpeg';

/** Runs a helper program; resolves with its output, never throws. */
export function run(cmd: string, args: string[], timeoutMs: number, env: Record<string, string> = {}): Promise<{ code: number; out: string; err: string }> {
  return new Promise((done) => {
    let out = '', err = '';
    const p = spawn(cmd, args, { env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
    const t = setTimeout(() => p.kill('SIGKILL'), timeoutMs);
    p.stdout.on('data', (d) => { if (out.length < 4_000_000) out += d; });
    p.stderr.on('data', (d) => { err = (err + d).slice(-20_000); });
    p.on('error', () => { clearTimeout(t); done({ code: -1, out, err }); });
    p.on('close', (code) => { clearTimeout(t); done({ code: code ?? -1, out, err }); });
  });
}

const partOf = (root: string, id: string) => join(root, 'video', 'incoming', `${id}.part`);

async function session(c: Ctx, id: string) {
  const s = await c.deps.db.get<any>('SELECT * FROM upload_sessions WHERE id = ?', [id]);
  if (!s) throw notFound('upload_not_found', 'انتهت عملية الرفع، ابدأ من جديد');
  return s;
}
const received = async (c: Ctx, id: string) => (await c.deps.db.all<any>('SELECT idx FROM upload_chunks WHERE session_id = ? ORDER BY idx', [id])).map((x) => x.idx as number);

export async function begin(c: Ctx, lessonId: string, b: any, root: string) {
  if (!(await c.deps.db.get('SELECT 1 FROM lessons WHERE id = ?', [lessonId]))) throw notFound();
  const max = c.deps.cfg.uploadMaxVideo;
  const size = v.int(b.size, 'size', { min: 12 });
  if (size > max) throw bad('file_too_large', `حجم الفيديو أكبر من المسموح (${Math.round(max / 1048576)} ميجابايت)`);
  const dir = join(root, 'video', 'incoming');
  mkdirSync(dir, { recursive: true });
  for (const old of await c.deps.db.all<any>('SELECT id FROM upload_sessions WHERE created_at < ? OR lesson_id = ?', [c.deps.clock.now() - STALE, lessonId])) await drop(c, old.id, root);
  const fs = statfsSync(dir);
  if (fs.bavail * fs.bsize < size * 2 + KEEP_FREE) throw bad('disk_full', 'مساحة التخزين على الخادم لا تكفي لهذا الفيديو');
  const id = newId();
  closeSync(openSync(partOf(root, id), 'w'));
  const fd = openSync(partOf(root, id), 'r+'); ftruncateSync(fd, size); closeSync(fd);
  await c.deps.db.run('INSERT INTO upload_sessions(id,admin_id,lesson_id,size,chunk_size,reset_progress,created_at) VALUES (?,?,?,?,?,?,?)', [id, c.admin!.id, lessonId, size, CHUNK, v.bool(b.resetProgress) ? 1 : 0, c.deps.clock.now()]);
  return { id, chunkSize: CHUNK, received: [] };
}

export async function status(c: Ctx, id: string) {
  const s = await session(c, id);
  return { id, chunkSize: s.chunk_size, size: s.size, received: await received(c, id) };
}

export async function putChunk(c: Ctx, id: string, idx: number, root: string) {
  const s = await session(c, id);
  const count = Math.ceil(s.size / s.chunk_size);
  if (!Number.isInteger(idx) || idx < 0 || idx >= count) throw bad('chunk_invalid');
  const want = idx === count - 1 ? s.size - idx * s.chunk_size : s.chunk_size;
  if (Number(c.req.headers.get('content-length') ?? want) !== want) throw bad('chunk_size');
  const bytes = new Uint8Array(await c.req.arrayBuffer());
  if (bytes.length !== want) throw bad('chunk_size');
  const f = await open(partOf(root, id), 'r+');
  try { await f.write(bytes, 0, bytes.length, idx * s.chunk_size); } finally { await f.close(); }
  await c.deps.db.run('INSERT INTO upload_chunks(session_id,idx) VALUES (?,?) ON CONFLICT DO NOTHING', [id, idx]);
  return { ok: true };
}

async function drop(c: Ctx, id: string, root: string) {
  rmSync(partOf(root, id), { force: true });
  await c.deps.db.batch([{ sql: 'DELETE FROM upload_chunks WHERE session_id = ?', params: [id] }, { sql: 'DELETE FROM upload_sessions WHERE id = ?', params: [id] }]);
}
export async function cancel(c: Ctx, id: string, root: string) { await session(c, id); await drop(c, id, root); return { ok: true }; }

export async function finish(c: Ctx, id: string, root: string) {
  const s = await session(c, id);
  const count = Math.ceil(s.size / s.chunk_size);
  const have = await received(c, id);
  if (have.length !== count) return { done: false, received: have };
  const res = await attachVideo(c, s.lesson_id, partOf(root, id), root, { reset: !!s.reset_progress, duration: 0 });
  await drop(c, id, root);
  return { done: true, ...res };
}

/** An MP4 whose index sits at the end only starts after a full download; true = already fine. */
export function startsFast(file: string) {
  const fd = openSync(file, 'r');
  try {
    const size = statSync(file).size, h = Buffer.alloc(16);
    for (let at = 0, n = 0; at + 8 <= size && n < 64; n++) {
      readSync(fd, h, 0, 16, at);
      const type = h.toString('latin1', 4, 8);
      if (type === 'moov') return true;
      if (type === 'mdat') return false;
      let len = h.readUInt32BE(0);
      if (len === 1) len = Number(h.readBigUInt64BE(8));
      if (len < 8) return true;
      at += len;
    }
    return true;
  } finally { closeSync(fd); }
}

/** Checks, prepares and attaches an uploaded video, then queues it for Farouq to learn. */
export async function attachVideo(c: Ctx, lessonId: string, tmp: string, root: string, o: { reset: boolean; duration: number }) {
  const head = Buffer.alloc(16);
  const fd = openSync(tmp, 'r'); readSync(fd, head, 0, 16, 0); closeSync(fd);
  const mime = sniffMime(new Uint8Array(head));
  if (mime !== 'video/mp4' && mime !== 'video/webm') { rmSync(tmp, { force: true }); throw bad('file_type', 'صيغة الفيديو يجب أن تكون MP4 أو WEBM'); }
  const id = newId();
  const key = `video/${id.slice(0, 2)}/${id}`;
  const dest = join(root, key);
  mkdirSync(dirname(dest), { recursive: true });
  let duration = Math.floor(o.duration);
  if (existsSync(FFMPEG)) {
    if (mime === 'video/mp4' && !startsFast(tmp)) {
      const r = await run(FFMPEG, ['-v', 'error', '-y', '-i', tmp, '-map', '0:v:0', '-map', '0:a?', '-c', 'copy', '-movflags', '+faststart', '-f', 'mp4', dest + '.fast'], 10 * 60_000);
      if (r.code === 0 && statSync(dest + '.fast').size > 0) { rmSync(tmp, { force: true }); renameSync(dest + '.fast', dest); }
      else rmSync(dest + '.fast', { force: true });
    }
    const m = /Duration: (\d+):(\d+):(\d+)/.exec((await run(FFMPEG, ['-hide_banner', '-i', existsSync(dest) ? dest : tmp], 60_000)).err);
    if (m) duration = Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]);
  }
  if (!existsSync(dest)) renameSync(tmp, dest);
  const hash = createHash('sha256');
  for await (const part of createReadStream(dest)) hash.update(part as Buffer);
  const size = statSync(dest).size, t = c.deps.clock.now();
  await c.deps.db.batch([
    { sql: 'INSERT INTO files(id,kind,storage_key,mime,size,sha256,is_public,owner_type,owner_id,created_at) VALUES (?,?,?,?,?,?,0,?,?,?)', params: [id, 'video', key, mime, size, hash.digest('hex'), 'lesson', lessonId, t] },
    { sql: `UPDATE lessons SET video_kind = 'file', video_ref = ?, video_version = video_version + ?, duration_sec = CASE WHEN ? > 0 THEN ? ELSE duration_sec END, auto_transcript = '', analysis_status = 'queued', analysis_note = NULL, updated_at = ? WHERE id = ?`,
      params: [id, o.reset ? 1 : 0, duration, duration, t, lessonId] },
    auditStmt(c, 'lesson.video', 'lesson', lessonId, { file: id, size, resetProgress: o.reset }),
  ]);
  await bumpCatalog(c.deps);
  return { fileId: id, size, durationSec: duration };
}

/** Certificate design: a PDF (its first page becomes a sharp picture) or an image. */
export async function certificateDesign(c: Ctx) {
  const form = await c.req.formData().catch(() => null);
  const f = form?.get('file');
  if (!f || typeof f === 'string') throw bad('file_required', 'اختر ملف الشهادة');
  if (f.size > c.deps.cfg.uploadMaxFile) throw bad('file_too_large', 'حجم الملف كبير جدًا');
  let bytes = new Uint8Array(await f.arrayBuffer());
  let mime = sniffMime(bytes);
  if (mime === 'application/pdf') {
    const base = join(tmpdir(), `shuela-cert-${newId()}`);
    const { writeFileSync } = await import('node:fs');
    writeFileSync(base + '.pdf', bytes, { mode: 0o600 });
    const r = await run('pdftoppm', ['-f', '1', '-l', '1', '-singlefile', '-scale-to', '2400', '-jpeg', '-jpegopt', 'quality=92', base + '.pdf', base], 60_000);
    const ok = r.code === 0 && existsSync(base + '.jpg');
    if (ok) { bytes = new Uint8Array(readFileSync(base + '.jpg')); mime = 'image/jpeg'; }
    rmSync(base + '.pdf', { force: true }); rmSync(base + '.jpg', { force: true });
    if (!ok) throw bad('pdf_unreadable', 'تعذّر فتح ملف PDF');
  }
  if (!mime || !['image/jpeg', 'image/png', 'image/webp'].includes(mime)) throw bad('file_type', 'ارفع الشهادة بصيغة PDF أو صورة');
  return { fileId: (await saveBytes(c, bytes, { kind: 'cert_template', mime, isPublic: true })).id };
}
