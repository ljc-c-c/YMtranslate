// Builds a multi-size .ico (PNG-compressed entries, Windows Vista+) from PNG files.
// Usage: node scripts/make-ico.js out.ico 16.png 32.png ...
const fs = require('fs');
const [out, ...files] = process.argv.slice(2);
const images = files.map((f) => {
  const buf = fs.readFileSync(f);
  return { buf, w: buf.readUInt32BE(16), h: buf.readUInt32BE(20) };
});
const header = Buffer.alloc(6);
header.writeUInt16LE(0, 0);
header.writeUInt16LE(1, 2);
header.writeUInt16LE(images.length, 4);
let offset = 6 + 16 * images.length;
const entries = images.map(({ buf, w, h }) => {
  const e = Buffer.alloc(16);
  e.writeUInt8(w >= 256 ? 0 : w, 0);
  e.writeUInt8(h >= 256 ? 0 : h, 1);
  e.writeUInt16LE(1, 4);
  e.writeUInt16LE(32, 6);
  e.writeUInt32LE(buf.length, 8);
  e.writeUInt32LE(offset, 12);
  offset += buf.length;
  return e;
});
fs.writeFileSync(out, Buffer.concat([header, ...entries, ...images.map((i) => i.buf)]));
console.log(`wrote ${out} (${images.length} sizes)`);
