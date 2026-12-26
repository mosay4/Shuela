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
import { addToolFile, setDemo } from './tools.ts';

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

export type Target = 'lesson' | 'tool_demo' | 'tool_file';
export async function begin(c: Ctx, lessonId: string, b: any, root: string, target: Target = 'lesson') {
  if (!(await c.deps.db.get(`SELECT 1 FROM ${target === 'lesson' ? 'lessons' : 'tools'} WHERE id = ?`, [lessonId]))) throw notFound();
  const max = target === 'tool_file' ? 60 * 1048576 : c.deps.cfg.uploadMaxVideo;
  const name = target === 'tool_file' ? v.str(b.name, 'name', { max: 200 }) : null;
  if (target === 'lesson' && b.farouq !== undefined) await c.deps.db.run('UPDATE lessons SET farouq_on = ? WHERE id = ?', [v.bool(b.farouq) ? 1 : 0, lessonId]);
  const size = v.int(b.size, 'size', { min: target === 'tool_file' ? 1 : 12 });
  if (size > max) throw bad('file_too_large', `حجم الملف أكبر من المسموح (${Math.round(max / 1048576)} ميجابايت)`);
  const dir = join(root, 'video', 'incoming');
  mkdirSync(dir, { recursive: true });
  for (const old of await c.deps.db.all<any>("SELECT id FROM upload_sessions WHERE created_at < ? OR (lesson_id = ? AND target = ? AND target != 'tool_file')", [c.deps.clock.now() - STALE, lessonId, target])) await drop(c, old.id, root);
  const fs = statfsSync(dir);
  if (fs.bavail * fs.bsize < size * 2 + KEEP_FREE) throw bad('disk_full', 'مساحة التخزين على الخادم لا تكفي لهذا الفيديو');
  const id = newId();
  closeSync(openSync(partOf(root, id), 'w'));
  const fd = openSync(partOf(root, id), 'r+'); ftruncateSync(fd, size); closeSync(fd);
  await c.deps.db.run('INSERT INTO upload_sessions(id,admin_id,lesson_id,size,chunk_size,reset_progress,created_at,target,name) VALUES (?,?,?,?,?,?,?,?,?)', [id, c.admin!.id, lessonId, size, CHUNK, v.bool(b.resetProgress) ? 1 : 0, c.deps.clock.now(), target, name]);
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
  let res: object;
  if (s.target === 'tool_file') res = await addToolFile(c, s.lesson_id, s.name, readFileSync(partOf(root, id)));
  else if (s.target === 'tool_demo') { const f = await storeVideo(c, partOf(root, id), root, { kind: 'demo', isPublic: true, owner: 'tool', ownerId: s.lesson_id }); await setDemo(c, s.lesson_id, f.id); res = { fileId: f.id }; }
  else res = await attachVideo(c, s.lesson_id, partOf(root, id), root, { reset: !!s.reset_progress, duration: 0 });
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

/** Picture and sound formats every phone can play. */
const PLAYS = { video: ['h264', 'vp8', 'vp9'], audio: ['aac', 'mp3', 'opus', 'vorbis'] };

async function probe(file: string) {
  const err = (await run(FFMPEG, ['-hide_banner', '-i', file], 60_000)).err;
  const d = /Duration: (\d+):(\d+):(\d+)/.exec(err);
  return {
    seconds: d ? Number(d[1]) * 3600 + Number(d[2]) * 60 + Number(d[3]) : 0,
    video: /Stream #\S+.*?Video: (\w+)/.exec(err)?.[1] ?? null, audio: /Stream #\S+.*?Audio: (\w+)/.exec(err)?.[1] ?? null,
    deep: /Video: .*?(yuv\w*10|p010)/.test(err),
  };
}

/** Checks an uploaded video and stores it so it starts at once, with a sound track phones can play. */
export async function storeVideo(c: Ctx, tmp: string, root: string, o: { kind: string; isPublic: boolean; owner: string; ownerId: string; duration?: number }) {
  const head = Buffer.alloc(16);
  const fd = openSync(tmp, 'r'); readSync(fd, head, 0, 16, 0); closeSync(fd);
  let mime = sniffMime(new Uint8Array(head));
  const tools = existsSync(FFMPEG);
  const info = tools ? await probe(tmp) : null;
  const native = mime === 'video/mp4' || mime === 'video/webm';
  if (!native && !info?.video) { rmSync(tmp, { force: true }); throw bad('file_type', 'هذا الملف ليس فيديو يمكن تشغيله'); }
  const id = newId();
  const key = `video/${id.slice(0, 2)}/${id}`;
  const dest = join(root, key);
  mkdirSync(dirname(dest), { recursive: true });
  const badSound = !!info?.audio && !PLAYS.audio.includes(info.audio);
  if (info && (!native || badSound || (mime === 'video/mp4' && !startsFast(tmp)))) {
    // The picture is copied as it is; only an unplayable sound track is converted.
    const r = await run(FFMPEG, ['-v', 'error', '-y', '-i', tmp, '-map', '0:v:0', '-map', '0:a:0?', '-c:v', 'copy', ...(badSound || !native ? ['-c:a', 'aac', '-b:a', '128k', '-ac', '2'] : ['-c:a', 'copy']), '-movflags', '+faststart', '-f', 'mp4', dest + '.fast'], 10 * 60_000);
    if (r.code === 0 && statSync(dest + '.fast').size > 0) { rmSync(tmp, { force: true }); renameSync(dest + '.fast', dest); mime = 'video/mp4'; }
    else { rmSync(dest + '.fast', { force: true }); if (!native) { rmSync(tmp, { force: true }); throw bad('file_type', 'صيغة هذا الفيديو غير مدعومة، احفظه بصيغة MP4 ثم ارفعه'); } }
  }
  if (!existsSync(dest)) renameSync(tmp, dest);
  const hash = createHash('sha256');
  for await (const part of createReadStream(dest)) hash.update(part as Buffer);
  const size = statSync(dest).size, duration = info?.seconds || Math.floor(o.duration ?? 0);
  await c.deps.db.run('INSERT INTO files(id,kind,storage_key,mime,size,sha256,is_public,owner_type,owner_id,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)', [id, o.kind, key, mime, size, hash.digest('hex'), o.isPublic ? 1 : 0, o.owner, o.ownerId, c.deps.clock.now()]);
  return { id, size, duration, heavy: !!info?.video && (!PLAYS.video.includes(info.video) || info.deep) };
}

/** Attaches an uploaded video to its lesson; a lighter copy and Farouq's reading follow in the background. */
export async function attachVideo(c: Ctx, lessonId: string, tmp: string, root: string, o: { reset: boolean; duration: number }) {
  const f = await storeVideo(c, tmp, root, { kind: 'video', isPublic: false, owner: 'lesson', ownerId: lessonId, duration: o.duration });
  await c.deps.db.batch([
    { sql: `UPDATE lessons SET video_kind = 'file', video_ref = ?, video_version = video_version + ?, duration_sec = CASE WHEN ? > 0 THEN ? ELSE duration_sec END, light_ref = NULL, light_status = 'queued',
        auto_transcript = '', analysis_status = CASE farouq_on WHEN 1 THEN 'queued' ELSE 'none' END, analysis_note = NULL, updated_at = ? WHERE id = ?`,
      params: [f.id, o.reset ? 1 : 0, f.duration, f.duration, c.deps.clock.now(), lessonId] },
    auditStmt(c, 'lesson.video', 'lesson', lessonId, { file: f.id, size: f.size, resetProgress: o.reset }),
  ]);
  await bumpCatalog(c.deps);
  return { fileId: f.id, size: f.size, durationSec: f.duration };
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
