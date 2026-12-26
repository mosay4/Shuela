// A small ZIP writer (no dependencies): enough for the files a store tool is made of.
import { crc32, deflateRawSync } from 'node:zlib';

export function zip(files: { name: string; data: Uint8Array }[], at = new Date()): Buffer {
  const parts: Buffer[] = [], central: Buffer[] = [];
  const time = (at.getHours() << 11) | (at.getMinutes() << 5) | (at.getSeconds() >> 1);
  const day = ((at.getFullYear() - 1980) << 9) | ((at.getMonth() + 1) << 5) | at.getDate();
  let offset = 0;
  for (const f of files) {
    const name = Buffer.from(f.name, 'utf8'), packed = deflateRawSync(f.data);
    const store = packed.length >= f.data.length, body = store ? Buffer.from(f.data) : packed;
    const h = Buffer.alloc(30);
    h.writeUInt32LE(0x04034b50, 0); h.writeUInt16LE(20, 4); h.writeUInt16LE(0x0800, 6); h.writeUInt16LE(store ? 0 : 8, 8);
    h.writeUInt16LE(time, 10); h.writeUInt16LE(day, 12); h.writeUInt32LE(crc32(f.data), 14); h.writeUInt32LE(body.length, 18); h.writeUInt32LE(f.data.length, 22); h.writeUInt16LE(name.length, 26);
    const e = Buffer.alloc(46);
    e.writeUInt32LE(0x02014b50, 0); e.writeUInt16LE(0x0314, 4); h.copy(e, 6, 4, 30); e.writeUInt16LE(0, 32); e.writeUInt32LE((0o100644 << 16) >>> 0, 38); e.writeUInt32LE(offset, 42);
    parts.push(h, name, body); central.push(e, name);
    offset += 30 + name.length + body.length;
  }
  const dir = Buffer.concat(central), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(files.length, 8); end.writeUInt16LE(files.length, 10); end.writeUInt32LE(dir.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, dir, end]);
}
