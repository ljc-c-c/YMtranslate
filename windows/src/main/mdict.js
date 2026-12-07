// MDict (.mdx / .mdd) reader and dictionary service, ported from the Mac app's MDictReader:
// v1/v2 headers, zlib / LZO / stored blocks, encrypted key-block info (Encrypted & 2),
// UTF-8 / UTF-16 / GBK / Big5 text, @@@LINK redirects and MDD resources inlined as data URLs.
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const { QueryError } = require('./services/http');

// ------------------------------------------------------------------ helpers
function ripemd128(input) {
  const msg = Array.from(input);
  const bitLen = input.length * 8;
  msg.push(0x80);
  while (msg.length % 64 !== 56) msg.push(0);
  for (let i = 0; i < 8; i += 1) msg.push(Math.floor(bitLen / 2 ** (8 * i)) & 0xff);
  let h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476];
  const rol = (v, s) => ((v << s) | (v >>> (32 - s))) >>> 0;
  const F = [(x, y, z) => x ^ y ^ z, (x, y, z) => (x & y) | (~x & z), (x, y, z) => (x | ~y) ^ z, (x, y, z) => (x & z) | (y & ~z)];
  const R = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 7, 4, 13, 1, 10, 6, 15, 3, 12, 0, 9, 5, 2, 14, 11, 8, 3, 10, 14, 4, 9, 15, 8, 1, 2, 7, 0, 6, 13, 11, 5, 12, 1, 9, 11, 10, 0, 8, 12, 4, 13, 3, 7, 15, 14, 5, 6, 2];
  const RP = [5, 14, 7, 0, 9, 2, 11, 4, 13, 6, 15, 8, 1, 10, 3, 12, 6, 11, 3, 7, 0, 13, 5, 10, 14, 15, 8, 12, 4, 9, 1, 2, 15, 5, 1, 3, 7, 14, 6, 9, 11, 8, 12, 2, 10, 0, 4, 13, 8, 6, 4, 1, 3, 11, 15, 0, 5, 12, 2, 13, 9, 7, 10, 14];
  const SL = [11, 14, 15, 12, 5, 8, 7, 9, 11, 13, 14, 15, 6, 7, 9, 8, 7, 6, 8, 13, 11, 9, 7, 15, 7, 12, 15, 9, 11, 7, 13, 12, 11, 13, 6, 7, 14, 9, 13, 15, 14, 8, 13, 6, 5, 12, 7, 5, 11, 12, 14, 15, 14, 15, 9, 8, 9, 14, 5, 6, 8, 6, 5, 12];
  const SR = [8, 9, 9, 11, 13, 15, 15, 5, 7, 7, 8, 11, 14, 14, 12, 6, 9, 13, 15, 7, 12, 8, 9, 11, 7, 7, 12, 7, 6, 15, 13, 11, 9, 7, 15, 11, 8, 6, 6, 14, 12, 13, 5, 14, 13, 13, 7, 5, 15, 5, 8, 11, 14, 14, 6, 14, 6, 9, 12, 9, 12, 5, 15, 8];
  const KL = [0, 0x5a827999, 0x6ed9eba1, 0x8f1bbcdc];
  const KR = [0x50a28be6, 0x5c4dd124, 0x6d703ef3, 0];
  for (let b = 0; b < msg.length; b += 64) {
    const x = [];
    for (let i = 0; i < 16; i += 1) x.push((msg[b + i * 4] | (msg[b + i * 4 + 1] << 8) | (msg[b + i * 4 + 2] << 16) | (msg[b + i * 4 + 3] << 24)) >>> 0);
    let [a, bb, c, d] = h;
    let [aa, bp, cp, dp] = h;
    for (let r = 0; r < 4; r += 1) {
      for (let j = 0; j < 16; j += 1) {
        const i = r * 16 + j;
        const t = rol((a + F[r](bb, c, d) + x[R[i]] + KL[r]) >>> 0, SL[i]);
        a = d; d = c; c = bb; bb = t;
        const tp = rol((aa + F[3 - r](bp, cp, dp) + x[RP[i]] + KR[r]) >>> 0, SR[i]);
        aa = dp; dp = cp; cp = bp; bp = tp;
      }
    }
    h = [(h[1] + c + dp) >>> 0, (h[2] + d + aa) >>> 0, (h[3] + a + bp) >>> 0, (h[0] + bb + cp) >>> 0];
  }
  const out = Buffer.alloc(16);
  h.forEach((v, i) => out.writeUInt32LE(v, i * 4));
  return out;
}

function decryptKeyInfo(buf) {
  const key = ripemd128(Buffer.concat([buf.subarray(4, 8), Buffer.from([0x95, 0x36, 0, 0])]));
  const out = Buffer.from(buf);
  let previous = 0x36;
  for (let i = 8; i < out.length; i += 1) {
    const b = buf[i];
    const t = ((b >> 4) | (b << 4)) & 0xff;
    out[i] = t ^ previous ^ ((i - 8) & 0xff) ^ key[(i - 8) % key.length];
    previous = b;
  }
  return out;
}

function lzo(input, size) {
  const out = Buffer.alloc(size);
  let ip = 0; let op = 0; let state = 0;
  const byte = () => { if (ip >= input.length) throw new Error('lzo'); return input[ip++]; };
  const u16 = () => { const v = input[ip] | (input[ip + 1] << 8); ip += 2; return v; };
  const ext = (base) => { let z = 0; while (ip < input.length && input[ip] === 0) { z += 1; ip += 1; } return z * 255 + base + byte(); };
  const lit = (n) => { input.copy(out, op, ip, ip + n); ip += n; op += n; };
  const back = (dist, len) => { for (let k = 0; k < len; k += 1) { out[op] = out[op - dist]; op += 1; } };
  let ins = byte();
  if (ins >= 22) { lit(ins - 17); state = 4; } else if (ins >= 18) { lit(ins - 17); state = ins - 17; }
  for (;;) {
    if (ip > 1 || state > 0) ins = byte();
    let m;
    if (ins >= 64) { const t = byte(); m = [(t << 3) + ((ins >> 2) & 7) + 1, (ins >> 5) + 1, ins & 3]; }
    else if (ins >= 32) { let len = (ins & 31) + 2; if (len === 2) len += ext(31); const ds = u16(); m = [(ds >> 2) + 1, len, ds & 3]; }
    else if (ins >= 16) {
      let len = (ins & 7) + 2; if (len === 2) len += ext(7);
      const ds = u16();
      const base = ((ins & 8) << 11) + (ds >> 2);
      if (base === 0) return out;
      m = [base + 0x4000, len, ds & 3];
    } else if (state === 0) { let n = ins + 3; if (n === 3) n += ext(15); lit(n); state = 4; continue; }
    else { const t = byte(); m = state === 4 ? [0x801 + (ins >> 2) + (t << 2), 3, ins & 3] : [(ins >> 2) + (t << 2) + 1, 2, ins & 3]; }
    back(m[0], m[1]);
    if (m[2] > 0) lit(m[2]);
    state = m[2];
  }
}

function decompress(block, size) {
  const type = block.readUInt32BE(0);
  const payload = block.subarray(8);
  if (type === 0) return payload;
  if (type === 0x02000000) return zlib.inflateSync(payload);
  if (type === 0x01000000) return lzo(payload, size);
  throw new Error(`unsupported compression ${type}`);
}

// ------------------------------------------------------------------ reader
class MDictReader {
  constructor(file, isMDD = false) {
    this.file = file;
    this.isMDD = isMDD;
    this.fd = fs.openSync(file, 'r');
    this.blockCache = new Map();
    this.readHeader();
    this.readKeys();
    this.readRecordInfo();
  }

  read(pos, len) {
    const b = Buffer.alloc(len);
    fs.readSync(this.fd, b, 0, len, pos);
    return b;
  }

  num(buf, off) { return this.v2 ? Number(buf.readBigUInt64BE(off)) : buf.readUInt32BE(off); }

  readHeader() {
    const len = this.read(0, 4).readUInt32BE(0);
    const text = this.read(4, len).toString('utf16le');
    const attr = (name) => (text.match(new RegExp(`${name}="([^"]*)"`)) || [])[1];
    this.version = parseFloat(attr('GeneratedByEngineVersion') || '2.0');
    this.v2 = this.version >= 2;
    this.numWidth = this.v2 ? 8 : 4;
    const enc = (attr('Encoding') || '').toLowerCase();
    this.encoding = this.isMDD ? 'utf-16le' : enc === 'gbk' || enc === 'gb2312' || enc === 'gb18030' ? 'gb18030' : enc === 'big5' ? 'big5' : enc.startsWith('utf-16') ? 'utf-16le' : 'utf-8';
    if (this.isMDD) this.encoding = 'utf-16le';
    this.encrypted = /\d/.test(attr('Encrypted') || '') ? Number(attr('Encrypted')) : (attr('Encrypted') || '').toLowerCase() === 'yes' ? 1 : 0;
    this.title = attr('Title') || path.basename(this.file, path.extname(this.file));
    this.styleSheet = attr('StyleSheet') || '';
    this.pos = 4 + len + 4;
  }

  decodeText(buf) {
    return new TextDecoder(this.encoding).decode(buf);
  }

  readKeys() {
    if (this.encrypted & 1) throw new Error('该词典的词头需要注册码，暂不支持');
    const n = this.numWidth;
    const headLen = this.v2 ? n * 5 : n * 4;
    const head = this.read(this.pos, headLen);
    let off = 0;
    const numBlocks = this.num(head, off); off += n;
    this.numEntries = this.num(head, off); off += n;
    let infoDecomp = 0;
    if (this.v2) { infoDecomp = this.num(head, off); off += n; }
    const infoSize = this.num(head, off); off += n;
    const blocksSize = this.num(head, off);
    this.pos += headLen + (this.v2 ? 4 : 0);
    let info = this.read(this.pos, infoSize);
    if (this.v2) {
      if (this.encrypted & 2) info = decryptKeyInfo(info);
      info = decompress(info, infoDecomp);
    }
    this.pos += infoSize;
    const utf16 = this.encoding === 'utf-16le';
    const unit = utf16 ? 2 : 1;
    const term = this.v2 ? unit : 0;
    const blocks = [];
    let p = 0;
    for (let i = 0; i < numBlocks; i += 1) {
      p += n; // entries in block
      const fs1 = this.v2 ? info.readUInt16BE(p) : info[p]; p += this.v2 ? 2 : 1;
      p += fs1 * unit + term;
      const ls = this.v2 ? info.readUInt16BE(p) : info[p]; p += this.v2 ? 2 : 1;
      p += ls * unit + term;
      const comp = this.num(info, p); p += n;
      const decomp = this.num(info, p); p += n;
      blocks.push({ comp, decomp });
    }
    this.keyBlocksPos = this.pos;
    this.keyBlocks = blocks;
    this.pos += blocksSize;
    this.keysLoaded = false;
  }

  loadKeys() {
    if (this.keysLoaded) return;
    const keys = [];
    const offsets = [];
    const utf16 = this.encoding === 'utf-16le';
    let pos = this.keyBlocksPos;
    for (const b of this.keyBlocks) {
      const data = decompress(this.read(pos, b.comp), b.decomp);
      pos += b.comp;
      let p = 0;
      while (p < data.length) {
        offsets.push(this.num(data, p)); p += this.numWidth;
        let end = p;
        if (utf16) { while (end + 1 < data.length && (data[end] || data[end + 1])) end += 2; }
        else { while (end < data.length && data[end]) end += 1; }
        keys.push(this.decodeText(data.subarray(p, end)));
        p = end + (utf16 ? 2 : 1);
      }
    }
    // Kept compact: offsets in a typed array, and an index entry is the record number itself
    // (an array only for the rare duplicate keys). The raw key list is not kept.
    this.offsets = Float64Array.from(offsets);
    this.index = new Map();
    keys.forEach((k, i) => {
      const norm = MDictReader.normalize(k);
      const prev = this.index.get(norm);
      if (prev === undefined) this.index.set(norm, i);
      else if (Array.isArray(prev)) prev.push(i);
      else this.index.set(norm, [prev, i]);
    });
    this.keysLoaded = true;
  }

  // Frees the key index and cached blocks; the next lookup reads them again.
  unloadKeys() {
    this.keysLoaded = false;
    this.index = null;
    this.offsets = null;
    this.blockCache.clear();
  }

  static normalize(k) {
    return String(k).trim().toLowerCase().replace(/\\/g, '/').replace(/^\/+/, '');
  }

  readRecordInfo() {
    const n = this.numWidth;
    const head = this.read(this.pos, n * 4);
    const numBlocks = this.num(head, 0);
    const infoSize = this.num(head, n * 2);
    this.pos += n * 4;
    const info = this.read(this.pos, infoSize);
    this.pos += infoSize;
    const blocks = [];
    let compPos = this.pos;
    let decompStart = 0;
    for (let i = 0; i < numBlocks; i += 1) {
      const comp = this.num(info, i * n * 2);
      const decomp = this.num(info, i * n * 2 + n);
      blocks.push({ pos: compPos, comp, decomp, start: decompStart });
      compPos += comp;
      decompStart += decomp;
    }
    this.recordBlocks = blocks;
  }

  recordAt(i) {
    const start = this.offsets[i];
    const end = i + 1 < this.offsets.length ? this.offsets[i + 1] : this.recordBlocks.reduce((a, b) => a + b.decomp, 0);
    let lo = 0; let hi = this.recordBlocks.length - 1;
    while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (this.recordBlocks[mid].start <= start) lo = mid; else hi = mid - 1; }
    const parts = [];
    let need = end - start;
    let blockIndex = lo;
    let offsetInBlock = start - this.recordBlocks[lo].start;
    while (need > 0 && blockIndex < this.recordBlocks.length) {
      const data = this.block(blockIndex);
      const take = Math.min(need, data.length - offsetInBlock);
      parts.push(data.subarray(offsetInBlock, offsetInBlock + take));
      need -= take;
      blockIndex += 1;
      offsetInBlock = 0;
    }
    return Buffer.concat(parts);
  }

  block(i) {
    if (this.blockCache.has(i)) return this.blockCache.get(i);
    const b = this.recordBlocks[i];
    const data = decompress(this.read(b.pos, b.comp), b.decomp);
    this.blockCache.set(i, data);
    if (this.blockCache.size > 16) this.blockCache.delete(this.blockCache.keys().next().value);
    return data;
  }

  lookupRaw(key) {
    this.loadKeys();
    const hit = this.index.get(MDictReader.normalize(key));
    if (hit === undefined) return [];
    return (Array.isArray(hit) ? hit : [hit]).map((i) => this.recordAt(i));
  }

  lookup(word, depth = 0) {
    const out = [];
    for (const raw of this.lookupRaw(word)) {
      const text = this.decodeText(raw).replace(/\0+$/, '');
      const link = text.match(/^@@@LINK=([^\r\n]+)/);
      if (link && depth < 5) {
        const target = this.lookup(link[1].trim(), depth + 1);
        out.push(...(target.length ? target : [text])); // missing target: keep the marker, as on the Mac
      } else out.push(text);
    }
    return out;
  }

  close() { try { fs.closeSync(this.fd); } catch {} }
}

// ------------------------------------------------------------------ dictionary (mdx + mdd + folder resources)
const MIME = { png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', gif: 'image/gif', svg: 'image/svg+xml', webp: 'image/webp', bmp: 'image/bmp', mp3: 'audio/mpeg', wav: 'audio/wav', ogg: 'audio/ogg', spx: 'audio/ogg', css: 'text/css', ttf: 'font/ttf', otf: 'font/otf', woff: 'font/woff', woff2: 'font/woff2' };

class MDictDictionary {
  constructor(mdxPath) {
    this.mdxPath = mdxPath;
    this.mdx = new MDictReader(mdxPath);
    this.title = this.mdx.title;
    const base = mdxPath.replace(/\.mdx$/i, '');
    const dir = path.dirname(mdxPath);
    this.dir = dir;
    this.mdds = fs.readdirSync(dir).filter((f) => f.toLowerCase().startsWith(path.basename(base).toLowerCase()) && /\.mdd$/i.test(f)).map((f) => {
      try { return new MDictReader(path.join(dir, f), true); } catch { return null; }
    }).filter(Boolean);
  }

  resource(name) {
    const clean = String(name).replace(/^(file|entry|sound):\/\//, '').split('?')[0].split('#')[0];
    const local = path.join(this.dir, clean.replace(/^[\\/]+/, ''));
    const rel = path.relative(this.dir, local);
    const insideDir = rel && !rel.startsWith('..') && !path.isAbsolute(rel);
    if (insideDir && fs.existsSync(local) && fs.statSync(local).isFile()) return fs.readFileSync(local);
    for (const mdd of this.mdds) {
      const hit = mdd.lookupRaw(`\\${clean.replace(/\//g, '\\').replace(/^\\+/, '')}`)[0];
      if (hit) return hit;
    }
    return null;
  }

  dataURL(name) {
    const buf = this.resource(name);
    if (!buf) return null;
    const ext = path.extname(String(name).split('?')[0]).slice(1).toLowerCase();
    return `data:${MIME[ext] || 'application/octet-stream'};base64,${buf.toString('base64')}`;
  }

  // Inline CSS, images and audio so the definition renders inside a sandboxed frame.
  render(html) {
    let out = html;
    out = out.replace(/<link[^>]+href=["']([^"']+\.css)["'][^>]*>/gi, (m, href) => {
      const css = this.resource(href);
      return css ? `<style>${css.toString('utf8')}</style>` : '';
    });
    out = out.replace(/<script[\s\S]*?<\/script>/gi, '');
    out = out.replace(/\son\w+=("[^"]*"|'[^']*')/gi, '');
    out = out.replace(/\s(src|href)=["']((?!https?:|data:|#|javascript:)[^"']+)["']/gi, (m, attr, val) => {
      if (/^entry:\/\//i.test(val)) return ` ${attr}="#" data-entry="${val.slice(8)}"`;
      if (/^sound:\/\//i.test(val)) { const d = this.dataURL(val.slice(8)); return d ? ` href="#" data-sound="${d}"` : m; }
      if (attr.toLowerCase() === 'src') { const d = this.dataURL(val); return d ? ` src="${d}"` : m; }
      return m;
    });
    return out;
  }

  lookup(word) {
    return this.mdx.lookup(word).map((h) => this.render(h));
  }

  close() { this.mdx.close(); this.mdds.forEach((m) => m.close()); }

  unload() { this.mdx.unloadKeys(); this.mdds.forEach((m) => m.unloadKeys()); }
}

function inflections(w) {
  const s = w.toLowerCase();
  const out = [];
  if (s.endsWith('ies')) out.push(`${s.slice(0, -3)}y`);
  if (s.endsWith('es')) out.push(s.slice(0, -2));
  if (s.endsWith('s')) out.push(s.slice(0, -1));
  if (s.endsWith('ing')) { const b = s.slice(0, -3); out.push(b, `${b}e`); if (/(.)\1$/.test(b)) out.push(b.slice(0, -1)); }
  if (s.endsWith('ied')) out.push(`${s.slice(0, -3)}y`);
  if (s.endsWith('ed')) { const b = s.slice(0, -2); out.push(b, s.slice(0, -1)); if (/(.)\1$/.test(b)) out.push(b.slice(0, -1)); }
  if (s.endsWith('er')) { const b = s.slice(0, -2); out.push(b, s.slice(0, -1)); }
  if (s.endsWith('est')) { const b = s.slice(0, -3); out.push(b, s.slice(0, -2)); }
  if (s !== w) out.unshift(s);
  return [...new Set(out)].filter((x) => x.length > 1);
}

// ------------------------------------------------------------------ service
// A big dictionary's key index (mdx plus mdd resources) can take 100 MB+. Keep it while
// words are being looked up, and drop it after a while without lookups.
const open = new Map();
const IDLE_UNLOAD_MS = 10 * 60 * 1000;
let idleTimer = null;
function dictionary(file) {
  if (!open.has(file)) open.set(file, new MDictDictionary(file));
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => open.forEach((d) => d.unload()), IDLE_UNLOAD_MS);
  idleTimer.unref?.();
  return open.get(file);
}

// Dictionaries removed in Settings are closed instead of staying open until exit.
function closeUnlisted(files) {
  for (const [file, d] of open) {
    if (!files.includes(file)) { d.close(); open.delete(file); }
  }
}

function inspect(file) {
  const d = dictionary(file);
  return { path: file, title: d.title, entries: d.mdx.numEntries, mdd: d.mdds.length };
}

const mdictService = {
  id: 'MDict', titleKey: 'service.mdict.name', icon: 'MDict', needsKey: false,
  config: [{ key: 'dictionaries', type: 'mdictFiles', titleKey: 'service.mdict.name' }],
  async translate({ text, settings }) {
    const files = (settings.dictionaries || []).filter((f) => fs.existsSync(f));
    closeUnlisted(files);
    if (!files.length) throw new QueryError('noKey', '请先在「设置 › 服务 › MDict 词典」中添加 .mdx 词典文件');
    const word = text.trim();
    if (word.length > 64 || /\n/.test(word)) throw new QueryError('unsupportedType', '词典只支持查词');
    const htmls = [];
    for (const f of files) {
      try {
        const d = dictionary(f);
        let defs = d.lookup(word);
        // Like the Mac app, try common base forms when the inflected word has no entry.
        for (const base of defs.length ? [] : inflections(word)) { defs = d.lookup(base); if (defs.length) break; }
        if (defs.length) htmls.push({ title: d.title, html: defs.join('\n') });
      } catch (e) {
        htmls.push({ title: path.basename(f), html: `<p style="color:#e4433c">${String(e.message).replace(/[<>&]/g, '')}</p>` });
      }
    }
    if (!htmls.length) throw new QueryError('noResult', '词典中没有找到该词');
    return { translation: '', dictHTML: htmls };
  },
};

module.exports = { inflections, MDictReader, MDictDictionary, mdictService, inspect, ripemd128, lzo, closeAll: () => { open.forEach((d) => d.close()); open.clear(); } };
