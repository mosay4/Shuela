// File storage behind an interface: local disk now, Cloudflare R2 (private bucket) later.
import { mkdirSync, createReadStream, statSync, existsSync, rmSync } from 'node:fs';
import { writeFile } from 'node:fs/promises';
import { join, dirname } from 'node:path';
import { Readable } from 'node:stream';

export interface StoredObject { size: number; stream(start?: number, end?: number): ReadableStream<Uint8Array> }

export interface Storage {
  put(key: string, data: Uint8Array): Promise<void>;
  get(key: string): Promise<StoredObject | null>;
  remove(key: string): Promise<void>;
}

export class DiskStorage implements Storage {
  private root: string;
  constructor(root: string) { this.root = root; mkdirSync(root, { recursive: true }); }
  private path(key: string) {
    if (key.includes('..')) throw new Error('bad key');
    return join(this.root, key);
  }
  async put(key: string, data: Uint8Array) {
    const p = this.path(key);
    mkdirSync(dirname(p), { recursive: true });
    await writeFile(p, data);
  }
  async get(key: string): Promise<StoredObject | null> {
    const p = this.path(key);
    if (!existsSync(p)) return null;
    const size = statSync(p).size;
    return {
      size,
      stream: (start?: number, end?: number) =>
        Readable.toWeb(createReadStream(p, { start, end })) as unknown as ReadableStream<Uint8Array>,
    };
  }
  async remove(key: string) { rmSync(this.path(key), { force: true }); }
}

export class MemoryStorage implements Storage {
  map = new Map<string, Uint8Array>();
  async put(key: string, data: Uint8Array) { this.map.set(key, data); }
  async get(key: string): Promise<StoredObject | null> {
    const d = this.map.get(key);
    if (!d) return null;
    return {
      size: d.length,
      stream: (start = 0, end = d.length - 1) => new Blob([d.slice(start, end + 1)]).stream(),
    };
  }
  async remove(key: string) { this.map.delete(key); }
}

/** Detects the real file type from magic bytes — never trust the client's mime type. */
export function sniffMime(b: Uint8Array): string | null {
  const h = (n: number) => b[n];
  if (b.length < 12) return null;
  if (h(0) === 0xff && h(1) === 0xd8 && h(2) === 0xff) return 'image/jpeg';
  if (h(0) === 0x89 && h(1) === 0x50 && h(2) === 0x4e && h(3) === 0x47) return 'image/png';
  if (h(0) === 0x52 && h(1) === 0x49 && h(2) === 0x46 && h(3) === 0x46 && h(8) === 0x57 && h(9) === 0x45 && h(10) === 0x42 && h(11) === 0x50) return 'image/webp';
  if (h(0) === 0x25 && h(1) === 0x50 && h(2) === 0x44 && h(3) === 0x46) return 'application/pdf';
  if (h(4) === 0x66 && h(5) === 0x74 && h(6) === 0x79 && h(7) === 0x70) {
    const brand = String.fromCharCode(h(8), h(9), h(10), h(11));
    if (brand.startsWith('M4A')) return 'audio/mp4';
    return 'video/mp4';
  }
  if (h(0) === 0x50 && h(1) === 0x4b && h(2) === 0x03 && h(3) === 0x04) return 'application/zip'; // docx/xlsx container
  if (h(0) === 0x1a && h(1) === 0x45 && h(2) === 0xdf && h(3) === 0xa3) return 'video/webm';
  if (h(0) === 0x4f && h(1) === 0x67 && h(2) === 0x67 && h(3) === 0x53) return 'audio/ogg';
  if (h(0) === 0x49 && h(1) === 0x44 && h(2) === 0x33) return 'audio/mpeg';
  if (h(0) === 0xd0 && h(1) === 0xcf && h(2) === 0x11 && h(3) === 0xe0) return 'application/msoffice';
  if (h(0) === 0x23 && h(1) === 0x21 && h(2) === 0x41 && h(3) === 0x4d && h(4) === 0x52) return 'audio/amr';
  return null;
}
