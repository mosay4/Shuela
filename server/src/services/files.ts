// Uploads (type/size checked by magic bytes) and file delivery with per-kind authorization.
import type { Ctx } from '../context.ts';
import { bad, forbidden, notFound } from '../lib/http.ts';
import { newId, sha256 } from '../lib/crypto.ts';
import { sniffMime } from '../lib/storage.ts';

const IMAGE = ['image/jpeg', 'image/png', 'image/webp'];
const DOCS = ['application/pdf', 'application/zip', 'application/msoffice'];
const AUDIO = ['audio/mp4', 'audio/ogg', 'audio/mpeg', 'audio/amr', 'video/mp4', 'video/webm'];

export interface SavedFile { id: string; mime: string; size: number; sha256: string }

export async function saveBytes(c: Ctx, bytes: Uint8Array, o: { kind: string; mime: string; ownerType?: string; ownerId?: string; isPublic?: boolean }): Promise<SavedFile> {
  const id = newId();
  const hash = sha256(bytes);
  const key = `${o.kind}/${id.slice(0, 2)}/${id}`;
  await c.deps.storage.put(key, bytes);
  await c.deps.db.run('INSERT INTO files(id,kind,storage_key,mime,size,sha256,is_public,owner_type,owner_id,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
    [id, o.kind, key, o.mime, bytes.length, hash, o.isPublic ? 1 : 0, o.ownerType ?? null, o.ownerId ?? null, c.deps.clock.now()]);
  return { id, mime: o.mime, size: bytes.length, sha256: hash };
}

/** multipart/form-data upload of one file field. */
export async function saveUpload(c: Ctx, o: { kind: string; field?: string; images?: boolean; docs?: boolean; audio?: boolean; video?: boolean; ownerType?: string; ownerId?: string; isPublic?: boolean }): Promise<SavedFile> {
  const max = o.video ? c.deps.cfg.uploadMaxVideo : o.images && !o.docs && !o.audio ? c.deps.cfg.uploadMaxImage : c.deps.cfg.uploadMaxFile;
  const len = Number(c.req.headers.get('content-length') ?? '0');
  if (len > max + 64 * 1024) throw bad('file_too_large', `حجم الملف أكبر من المسموح (${Math.round(max / 1048576)} ميجابايت)`);
  let form: FormData;
  try { form = await c.req.formData(); } catch { throw bad('upload_invalid', 'تعذّر قراءة الملف المرفوع'); }
  const f = form.get(o.field ?? 'file');
  if (!f || typeof f === 'string') throw bad('file_required', 'اختر ملفًا للرفع');
  if (f.size > max) throw bad('file_too_large', `حجم الملف أكبر من المسموح (${Math.round(max / 1048576)} ميجابايت)`);
  const bytes = new Uint8Array(await f.arrayBuffer());
  const mime = sniffMime(bytes);
  const allowed = [...(o.images ? IMAGE : []), ...(o.docs ? DOCS : []), ...(o.audio ? AUDIO : []), ...(o.video ? ['video/mp4', 'video/webm'] : [])];
  if (!mime || !allowed.includes(mime)) throw bad('file_type', o.images && !o.docs ? 'يُسمح برفع الصور فقط (JPG أو PNG أو WEBP)' : 'نوع الملف غير مدعوم');
  return saveBytes(c, bytes, { kind: o.kind, mime, ownerType: o.ownerType, ownerId: o.ownerId, isPublic: o.isPublic });
}

/** Serves a stored file with HTTP Range support (videos, PDFs). */
export async function serveFile(c: Ctx, fileId: string, opts: { cache?: string; download?: string } = {}): Promise<Response> {
  const f = await c.deps.db.get<any>('SELECT * FROM files WHERE id = ?', [fileId]);
  if (!f) throw notFound('file_not_found');
  const obj = await c.deps.storage.get(f.storage_key);
  if (!obj) throw notFound('file_not_found');
  const headers: Record<string, string> = {
    'content-type': f.mime === 'application/zip' || f.mime === 'application/msoffice' ? 'application/octet-stream' : f.mime,
    'accept-ranges': 'bytes',
    'cache-control': opts.cache ?? 'private, no-store',
    'x-content-type-options': 'nosniff',
    etag: `"${f.sha256.slice(0, 16)}"`,
  };
  if (opts.download) headers['content-disposition'] = `attachment; filename*=UTF-8''${encodeURIComponent(opts.download)}`;
  if (c.req.headers.get('if-none-match') === headers.etag) return new Response(null, { status: 304, headers });
  const range = c.req.headers.get('range');
  if (range) {
    const m = /bytes=(\d*)-(\d*)/.exec(range);
    if (m) {
      let start = m[1] ? Number(m[1]) : obj.size - Number(m[2]);
      let end = m[1] && m[2] ? Number(m[2]) : obj.size - 1;
      if (!m[1]) end = obj.size - 1;
      if (start >= obj.size || start < 0 || end < start) return new Response(null, { status: 416, headers: { 'content-range': `bytes */${obj.size}` } });
      end = Math.min(end, obj.size - 1);
      return new Response(c.req.method === 'HEAD' ? null : obj.stream(start, end), {
        status: 206, headers: { ...headers, 'content-range': `bytes ${start}-${end}/${obj.size}`, 'content-length': String(end - start + 1) },
      });
    }
  }
  return new Response(c.req.method === 'HEAD' ? null : obj.stream(), { status: 200, headers: { ...headers, 'content-length': String(obj.size) } });
}

export async function servePublic(c: Ctx, fileId: string) {
  const f = await c.deps.db.get<any>('SELECT is_public FROM files WHERE id = ?', [fileId]);
  if (!f || !f.is_public) throw notFound('file_not_found');
  return serveFile(c, fileId, { cache: 'public, max-age=31536000, immutable' });
}

/** Private files: receipts, avatars, support images, Farouq attachments. */
export async function servePrivate(c: Ctx, fileId: string) {
  const f = await c.deps.db.get<any>('SELECT * FROM files WHERE id = ?', [fileId]);
  if (!f) throw notFound('file_not_found');
  if (c.admin) return serveFile(c, fileId);
  const uid = c.user?.id;
  if (!uid) throw forbidden();
  let ok = false;
  if (f.kind === 'receipt') ok = !!(await c.deps.db.get('SELECT 1 FROM orders WHERE receipt_file = ? AND user_id = ? UNION SELECT 1 FROM tool_orders WHERE receipt_file = ? AND user_id = ?', [fileId, uid, fileId, uid]));
  else if (f.kind === 'avatar') ok = !!(await c.deps.db.get('SELECT 1 FROM users WHERE avatar_file = ? AND id = ?', [fileId, uid]));
  else if (f.kind === 'support') ok = !!(await c.deps.db.get('SELECT 1 FROM support_messages m JOIN support_threads t ON t.id = m.thread_id WHERE m.image_file = ? AND t.user_id = ?', [fileId, uid]));
  else if (f.kind === 'farouq') ok = f.owner_type === 'user' && f.owner_id === uid;
  else if (f.is_public) ok = true;
  if (!ok) throw forbidden();
  return serveFile(c, fileId);
}
