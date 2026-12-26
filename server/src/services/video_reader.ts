// Turns a lesson video into text Farouq can use: speech (whisper.cpp) + what is written on screen
// (frames → tesseract), saved as "[mm:ss] text" lines. Runs in its own low-priority service.
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, renameSync, rmSync, statfsSync, statSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { tmpdir } from 'node:os';
import type { Deps } from '../context.ts';
import { newId } from '../lib/crypto.ts';
import { bumpCatalog } from './catalog.ts';
import { indexLesson } from './farouq.ts';
import { FFMPEG, run } from './uploads.ts';

const TOOLS = process.env.SHUELA_TOOLS ?? '/opt/shuela/tools';
const WHISPER = join(TOOLS, 'bin/whisper-cli'), MODEL = join(TOOLS, 'models/ggml-small-q5_1.bin');
const PART = 300;          // seconds of sound handled at a time
const MAX_FRAMES = 360;

export interface Line { sec: number; text: string }

const stamp = (s: number) => { const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = Math.floor(s % 60); const p = (n: number) => String(n).padStart(2, '0'); return h ? `[${p(h)}:${p(m)}:${p(x)}]` : `[${p(m)}:${p(x)}]`; };

/** Phrases the speech model invents over music or silence. */
const INVENTED = /(اشترك\S* (في|ب) ?(تلك |هذه )?(ال)?(قناة|حلقة)|ترجمة نانسي|شكرا? (على|لل)? ?(ال)?مشاهدة|المترجم للقناة|subtitles? by|thank(s| you)( so much| very much)? for (watching|listening))/i;

/** Removes invented and looping lines, then joins short pieces into readable ones (~20 s). */
export function cleanSpeech(lines: Line[]): Line[] {
  const count = new Map<string, number>();
  for (const l of lines) count.set(l.text, (count.get(l.text) ?? 0) + 1);
  const out: Line[] = [];
  let prev = '';
  for (const l of lines) {
    const t = l.text.replace(/\s+/g, ' ').trim();
    if (t.length < 2 || INVENTED.test(t) || /^[[(*♪].*[\])*♪]$/.test(t) || t === prev || (count.get(l.text)! >= 4 && t.length > 8)) continue;
    prev = t;
    const last = out[out.length - 1];
    if (last && l.sec - last.sec < 20 && last.text.length + t.length < 260) last.text += ' ' + t;
    else out.push({ sec: l.sec, text: t });
  }
  return out;
}

/** Keeps a frame's text only when it says something new compared with the previous slides. */
export function cleanScreen(frames: Line[]): Line[] {
  const out: Line[] = [];
  let shown = new Set<string>();
  for (const f of frames) {
    // Real writing has whole words; noise from pictures is mostly one or two letters.
    const lines = f.text.split('\n').map((x) => x.replace(/[^\p{L}\p{N}\s.,:;%؟?!()\-+/&@،؛]/gu, ' ').replace(/\s+/g, ' ').trim()).filter((x) => (x.match(/[\p{L}\p{N}]{3,}/gu) ?? []).length >= Math.max(1, x.split(' ').length / 2));
    const words = new Set(lines.join(' ').match(/[\p{L}\p{N}]{3,}/gu) ?? []);
    if (!words.size) continue;
    const fresh = [...words].filter((w) => !shown.has(w)).length / words.size;
    shown = words;
    if (fresh > 0.4) out.push({ sec: f.sec, text: 'مكتوب على الشاشة: ' + lines.join(' | ').slice(0, 600) });
  }
  return out;
}

const nice = (cmd: string, args: string[], ms: number, env = {}) => run('nice', ['-n', '15', cmd, ...args], ms, env);

export async function readVideo(input: string, onProgress: (pct: number) => Promise<void> = async () => {}): Promise<{ text: string; note: string }> {
  const dir = mkdtempSync(join(tmpdir(), 'shuela-video-'));
  try {
    const probe = (await run(FFMPEG, ['-hide_banner', '-i', input], 90_000)).err;
    const d = /Duration: (\d+):(\d+):(\d+)/.exec(probe);
    if (!d || !/Video:/.test(probe)) throw new Error('تعذّر فتح الفيديو');
    const total = Number(d[1]) * 3600 + Number(d[2]) * 60 + Number(d[3]) + 1;
    const speech: Line[] = [];
    if (/Audio:/.test(probe)) {
      for (let at = 0; at < total; at += PART) {
        const wav = join(dir, 'a.wav');
        const cut = await nice(FFMPEG, ['-v', 'error', '-y', '-ss', String(at), '-t', String(PART), '-i', input, '-vn', '-ac', '1', '-ar', '16000', '-c:a', 'pcm_s16le', wav], 10 * 60_000);
        if (cut.code !== 0) throw new Error('تعذّرت قراءة الصوت');
        const level = Number(/max_volume: (-?[\d.]+) dB/.exec((await nice(FFMPEG, ['-hide_banner', '-i', wav, '-af', 'volumedetect', '-f', 'null', '-'], 5 * 60_000)).err)?.[1] ?? -91);
        if (level > -45) {
          const w = await nice(WHISPER, ['-m', MODEL, '-l', 'auto', '-t', '1', '-mc', '0', '-sns', '-np', '-oj', '-of', join(dir, 'a'), '-f', wav], 60 * 60_000, { LD_LIBRARY_PATH: join(TOOLS, 'lib') });
          if (w.code !== 0) throw new Error('تعذّر تحليل الصوت');
          for (const s of JSON.parse(readFileSync(join(dir, 'a.json'), 'utf8')).transcription ?? []) speech.push({ sec: at + s.offsets.from / 1000, text: String(s.text).trim() });
        }
        await onProgress(Math.min(75, Math.round(((at + PART) / total) * 75)));
      }
    }
    const every = Math.max(5, Math.ceil(total / MAX_FRAMES));
    await nice(FFMPEG, ['-v', 'error', '-y', '-i', input, '-vf', `fps=1/${every},scale='min(1600,iw)':-2`, '-q:v', '3', join(dir, 'f%05d.jpg')], 30 * 60_000);
    const files = readdirSync(dir).filter((f) => f.startsWith('f')).sort();
    const frames: Line[] = [];
    for (const [i, f] of files.entries()) {
      const r = await nice('tesseract', [join(dir, f), 'stdout', '-l', 'ara+eng', '--psm', '3'], 60_000, { OMP_THREAD_LIMIT: '1' });
      if (r.code === 0) frames.push({ sec: i * every, text: r.out });
      if (i % 10 === 9) await onProgress(75 + Math.round((i / files.length) * 24));
    }
    const said = cleanSpeech(speech), seen = cleanScreen(frames);
    const all = [...said, ...seen].sort((a, b) => a.sec - b.sec);
    return { text: all.map((l) => `${stamp(l.sec)} ${l.text}`).join('\n').slice(0, 400_000), note: !all.length ? 'لا يوجد في الفيديو كلام أو نص مقروء' : !said.length ? 'النص المكتوب فقط، لا يوجد كلام واضح' : '' };
  } finally { rmSync(dir, { recursive: true, force: true }); }
}

/** Handles one waiting lesson. Returns false when there is nothing to do. */
export async function readNext(deps: Deps, storageRoot: string, reader = readVideo): Promise<boolean> {
  const l = await deps.db.get<any>("SELECT * FROM lessons WHERE analysis_status = 'queued' AND deleted_at IS NULL AND video_kind != 'none' ORDER BY updated_at DESC LIMIT 1");
  if (!l) return false;
  const mine = 'id = ? AND video_ref = ?', key = [l.id, l.video_ref]; // a replaced video is queued again by its upload
  await deps.db.run(`UPDATE lessons SET analysis_status = 'running', analysis_note = '0' WHERE ${mine}`, key);
  try {
    let input = l.video_ref as string;
    if (l.video_kind === 'file') {
      const f = await deps.db.get<any>('SELECT storage_key FROM files WHERE id = ?', [l.video_ref]);
      if (!f) throw new Error('ملف الفيديو غير موجود');
      input = join(storageRoot, f.storage_key);
    } else if (!/^https:\/\//.test(input)) throw new Error('رابط الفيديو غير مدعوم');
    const { text, note } = await reader(input, async (p) => { await deps.db.run(`UPDATE lessons SET analysis_note = ? WHERE ${mine} AND analysis_status = 'running'`, [String(p), ...key]); });
    const r = await deps.db.run(`UPDATE lessons SET auto_transcript = ?, analysis_status = 'done', analysis_note = ?, analysis_at = ? WHERE ${mine} AND analysis_status = 'running'`, [text, note || null, deps.clock.now(), ...key]);
    if (r.changes) await indexLesson(deps, (await deps.db.get<any>('SELECT * FROM lessons WHERE id = ?', [l.id]))!);
  } catch (e) {
    await deps.db.run(`UPDATE lessons SET analysis_status = 'failed', analysis_note = ? WHERE ${mine} AND analysis_status = 'running'`, [String((e as Error).message).slice(0, 200), ...key]);
  }
  return true;
}

const LIGHT_BPS = 1_300_000;       // below this a video already starts at once on a weak connection
const KEEP_FREE = 1200 * 1048576;  // the disk is shared: lighter copies are a comfort, never a risk

/** Makes one lighter 720p copy (also for formats some phones cannot decode). False = nothing waiting. */
export async function lightenNext(deps: Deps, root: string): Promise<boolean> {
  const l = await deps.db.get<any>("SELECT l.id, l.video_ref, f.storage_key, f.size FROM lessons l JOIN files f ON f.id = l.video_ref WHERE l.light_status IN ('queued','running') AND l.video_kind = 'file' AND l.deleted_at IS NULL ORDER BY l.updated_at DESC LIMIT 1");
  if (!l) return false;
  const set = (status: string, ref: string | null = null) => deps.db.run('UPDATE lessons SET light_status = ?, light_ref = ? WHERE id = ? AND video_ref = ?', [status, ref, l.id, l.video_ref]);
  const src = join(root, l.storage_key), id = newId(), key = `video/${id.slice(0, 2)}/${id}`, dest = join(root, key);
  try {
    if (!existsSync(src)) { await set('failed'); return true; }
    const info = (await run(FFMPEG, ['-hide_banner', '-i', src], 60_000)).err;
    const d = /Duration: (\d+):(\d+):(\d+)/.exec(info), codec = /Video: (\w+)/.exec(info)?.[1];
    const secs = d ? Number(d[1]) * 3600 + Number(d[2]) * 60 + Number(d[3]) : 0;
    const plays = codec === 'h264' && !/Video: .*?yuv\w*10/.test(info);
    const disk = statfsSync(root);
    if (!codec || !secs || (plays && (l.size * 8) / secs <= LIGHT_BPS) || disk.bavail * disk.bsize < (secs * LIGHT_BPS) / 8 + KEEP_FREE) { await set('skip'); return true; }
    await set('running');
    mkdirSync(dirname(dest), { recursive: true });
    const r = await nice(FFMPEG, ['-v', 'error', '-y', '-i', src, '-map', '0:v:0', '-map', '0:a:0?', '-vf', "scale='if(gt(iw,ih),-2,min(720,iw))':'if(gt(iw,ih),min(720,ih),-2)',format=yuv420p", '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '26', '-maxrate', '1000k', '-bufsize', '2000k', '-force_key_frames', 'expr:gte(t,n_forced*3)', '-threads', '1',
      '-c:a', 'aac', '-b:a', '96k', '-ac', '2', '-movflags', '+faststart', '-f', 'mp4', dest + '.part'], 4 * 3_600_000);
    if (r.code !== 0) throw new Error(r.err.slice(-200));
    const size = statSync(dest + '.part').size;
    if (plays && size > l.size * 0.8) { rmSync(dest + '.part'); await set('skip'); return true; }
    renameSync(dest + '.part', dest);
    const hash = createHash('sha256');
    for await (const part of createReadStream(dest)) hash.update(part as Buffer);
    await deps.db.run("INSERT INTO files(id,kind,storage_key,mime,size,sha256,is_public,owner_type,owner_id,created_at) VALUES (?,'video_light',?,'video/mp4',?,?,0,'lesson',?,?)", [id, key, size, hash.digest('hex'), l.id, deps.clock.now()]);
    await set('done', id);
    await bumpCatalog(deps);
  } catch (e) {
    console.error('[shuela-video] light copy', (e as Error).message);
    rmSync(dest + '.part', { force: true });
    await set('failed');
  }
  return true;
}

/** Lighter copies nobody uses any more (their video was replaced) are made of the original: safe to drop. */
export async function dropOldCopies(deps: Deps, root: string) {
  const old = await deps.db.all<any>("SELECT id, storage_key FROM files WHERE kind = 'video_light' AND created_at < ? AND id NOT IN (SELECT light_ref FROM lessons WHERE light_ref IS NOT NULL)", [deps.clock.now() - 2 * 86_400_000]);
  for (const f of old) { rmSync(join(root, f.storage_key), { force: true }); await deps.db.run('DELETE FROM files WHERE id = ?', [f.id]); }
}
