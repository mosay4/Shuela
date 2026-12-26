// Smaller copies of public pictures: a phone asks for the width it will show, so a 1.5 MB banner
// arrives as ~60 KB. Copies are made once and kept on disk.
import { existsSync, mkdirSync, renameSync, rmSync, statSync } from 'node:fs';
import { join } from 'node:path';
import type { Ctx } from '../context.ts';
import { newId } from '../lib/crypto.ts';
import { FFMPEG, run } from './uploads.ts';
import { servePublic } from './files.ts';

const WIDTHS = [160, 480, 960, 1440];
const making = new Map<string, Promise<boolean>>();
const pathOf = (root: string, id: string, w: number) => join(root, 'variants', String(w), `${id}.webp`);

function make(root: string, key: string, id: string, w: number): Promise<boolean> {
  const out = pathOf(root, id, w), name = `${id}:${w}`;
  if (existsSync(out)) return Promise.resolve(true);
  let p = making.get(name);
  if (!p) making.set(name, p = (async () => {
    mkdirSync(join(root, 'variants', String(w)), { recursive: true });
    const tmp = `${out}.${newId()}`;
    const r = await run(FFMPEG, ['-v', 'error', '-y', '-i', join(root, key), '-frames:v', '1', '-vf', `scale='min(${w},iw)':-2`, '-c:v', 'libwebp', '-quality', '80', '-f', 'webp', tmp], 30_000);
    if (r.code === 0 && existsSync(tmp) && statSync(tmp).size > 0) { renameSync(tmp, out); return true; }
    rmSync(tmp, { force: true });
    return false;
  })().finally(() => making.delete(name)));
  return p;
}

export async function serveImage(c: Ctx, id: string, root: string) {
  const want = Number(c.url.searchParams.get('w'));
  if (!want || !existsSync(FFMPEG)) return servePublic(c, id);
  const f = await c.deps.db.get<any>('SELECT storage_key, mime, size FROM files WHERE id = ? AND is_public = 1', [id]);
  if (!f || !f.mime.startsWith('image/') || f.size < 30_000 || !existsSync(join(root, f.storage_key))) return servePublic(c, id);
  const w = WIDTHS.find((x) => x >= want) ?? WIDTHS[WIDTHS.length - 1];
  if (!(await make(root, f.storage_key, id, w))) return servePublic(c, id);
  const obj = await c.deps.storage.get(`variants/${w}/${id}.webp`);
  // A copy larger than the original helps nobody.
  if (!obj || obj.size >= f.size) return servePublic(c, id);
  return new Response(c.req.method === 'HEAD' ? null : obj.stream(), { headers: { 'content-type': 'image/webp', 'content-length': String(obj.size), 'cache-control': 'public, max-age=31536000, immutable', 'x-content-type-options': 'nosniff' } });
}

/** Made right after an upload, so the first student does not wait for it. */
export async function prepareImage(c: Ctx, id: string, root: string) {
  if (!existsSync(FFMPEG)) return;
  const f = await c.deps.db.get<any>('SELECT storage_key FROM files WHERE id = ?', [id]);
  if (f && existsSync(join(root, f.storage_key))) for (const w of [480, 960]) await make(root, f.storage_key, id, w);
}
