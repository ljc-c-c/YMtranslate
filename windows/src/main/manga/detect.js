// Manga page analysis, ported from the Mac app (Feature/MangaDex):
//   ComicTextDetector.swift  → text blocks (ONNX, 1024² input, "blk" output, NMS)
//   BubblePop.swift          → white speech-bubble segmentation (ONNX, float16 768×1024)
//   MangaBubbleDetector.swift→ bubble regions, interior strips, connected-bubble splitting
//   MangaTextDetector.swift  → regions outside bubbles, lettering isolation, OCR crops
//   MangaTextEraser.swift    → paper patch over the letters (pyramid fill) + band shape
// Images are { data: BGRA bytes, width, height }. Rects are { x, y, w, h }; region geometry is
// normalised to the page (0..1) like the Mac app.
const path = require('path');

let ort = null;
let modelDir = null;
let comic = null;
let bubble = null;
function setModelDir(dir) { modelDir = dir; }
function runtime() { if (!ort) ort = require('../ort').load(); return ort; }
let idleTimer = null;
async function models() {
  const o = runtime();
  // Released after a few idle minutes, like the OCR sessions (about 150 MB while loaded).
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => release(), 3 * 60 * 1000);
  const opts = { executionProviders: ['cpu'], logSeverityLevel: 3, enableCpuMemArena: false };
  // Promises, so pages analysed at the same time share one load (see localOCR.sessions).
  if (!comic) comic = o.InferenceSession.create(path.join(modelDir, 'ComicTextDetector.onnx'), opts).catch((e) => { comic = null; throw e; });
  if (!bubble) bubble = o.InferenceSession.create(path.join(modelDir, 'BubblePop.onnx'), opts).catch((e) => { bubble = null; throw e; });
  const [c, b] = await Promise.all([comic, bubble]);
  return { comic: c, bubble: b };
}
// Clear the references first: a call arriving while the old sessions are being freed must load
// new ones, not get a released session.
async function release() {
  const old = [comic, bubble];
  comic = null; bubble = null;
  for (const pending of old) {
    try { await (await pending)?.release?.(); } catch {}
  }
}

// ------------------------------------------------------------------ rect helpers
const R = (x, y, w, h) => ({ x, y, w, h });
const maxX = (r) => r.x + r.w;
const maxY = (r) => r.y + r.h;
const midX = (r) => r.x + r.w / 2;
const midY = (r) => r.y + r.h / 2;
const isEmpty = (r) => !r || r.w <= 0 || r.h <= 0;
function inter(a, b) { const x = Math.max(a.x, b.x); const y = Math.max(a.y, b.y); const w = Math.min(maxX(a), maxX(b)) - x; const h = Math.min(maxY(a), maxY(b)) - y; return w > 0 && h > 0 ? R(x, y, w, h) : R(x, y, 0, 0); }
function union(a, b) { if (!a || isEmpty(a)) return { ...b }; if (!b || isEmpty(b)) return { ...a }; const x = Math.min(a.x, b.x); const y = Math.min(a.y, b.y); return R(x, y, Math.max(maxX(a), maxX(b)) - x, Math.max(maxY(a), maxY(b)) - y); }
const intersects = (a, b) => !isEmpty(inter(a, b));
const contains = (a, b) => b.x >= a.x && b.y >= a.y && maxX(b) <= maxX(a) + 1e-9 && maxY(b) <= maxY(a) + 1e-9;
const containsPt = (r, px, py) => px >= r.x && py >= r.y && px < maxX(r) && py < maxY(r);
const inset = (r, dx, dy) => R(r.x + dx, r.y + dy, r.w - 2 * dx, r.h - 2 * dy);
const integral = (r) => { const x = Math.floor(r.x); const y = Math.floor(r.y); return R(x, y, Math.ceil(maxX(r)) - x, Math.ceil(maxY(r)) - y); };
const area = (r) => (isEmpty(r) ? 0 : r.w * r.h);

// ------------------------------------------------------------------ image helpers
function grayscale(img, w = img.width, h = img.height) {
  const out = new Uint8Array(w * h);
  const sx = img.width / w; const sy = img.height / h;
  for (let y = 0; y < h; y += 1) {
    const y0 = Math.floor(y * sy); const y1 = Math.max(y0 + 1, Math.floor((y + 1) * sy));
    for (let x = 0; x < w; x += 1) {
      const x0 = Math.floor(x * sx); const x1 = Math.max(x0 + 1, Math.floor((x + 1) * sx));
      let sum = 0; let n = 0;
      for (let yy = y0; yy < Math.min(y1, img.height); yy += 1) {
        for (let xx = x0; xx < Math.min(x1, img.width); xx += 1) {
          const i = (yy * img.width + xx) * 4;
          sum += (img.data[i + 2] * 299 + img.data[i + 1] * 587 + img.data[i] * 114) / 1000; n += 1;
        }
      }
      out[y * w + x] = n ? sum / n : 255;
    }
  }
  return out;
}

function cropBGRA(img, r) {
  const b = integral(inter(r, R(0, 0, img.width, img.height)));
  const data = new Uint8Array(b.w * b.h * 4);
  for (let y = 0; y < b.h; y += 1) data.set(img.data.subarray(((b.y + y) * img.width + b.x) * 4, ((b.y + y) * img.width + b.x + b.w) * 4), y * b.w * 4);
  return { data, width: b.w, height: b.h };
}

function grayToBGRA(gray, w, h) {
  const out = new Uint8Array(w * h * 4);
  for (let i = 0; i < w * h; i += 1) { out[i * 4] = out[i * 4 + 1] = out[i * 4 + 2] = gray[i]; out[i * 4 + 3] = 255; }
  return { data: out, width: w, height: h };
}

// Scales up small crops (≥320 px long side, up to 4×) and pads with 12 px of white (preparedOCRImage).
function preparedOCRImage(img, preferredScale) {
  const scale = preferredScale || Math.max(1, Math.min(4, 320 / Math.max(img.width, img.height)));
  const w = Math.round(img.width * scale); const h = Math.round(img.height * scale);
  const pad = 12;
  const g = grayscale(img, img.width, img.height);
  const out = new Uint8Array((w + pad * 2) * (h + pad * 2)).fill(255);
  for (let y = 0; y < h; y += 1) {
    const fy = Math.min(img.height - 1, Math.max(0, (y + 0.5) / scale - 0.5));
    const y0 = Math.floor(fy); const y1 = Math.min(img.height - 1, y0 + 1); const wy = fy - y0;
    for (let x = 0; x < w; x += 1) {
      const fx = Math.min(img.width - 1, Math.max(0, (x + 0.5) / scale - 0.5));
      const x0 = Math.floor(fx); const x1 = Math.min(img.width - 1, x0 + 1); const wx = fx - x0;
      const v = (g[y0 * img.width + x0] * (1 - wx) + g[y0 * img.width + x1] * wx) * (1 - wy) + (g[y1 * img.width + x0] * (1 - wx) + g[y1 * img.width + x1] * wx) * wy;
      out[(y + pad) * (w + pad * 2) + x + pad] = v;
    }
  }
  return grayToBGRA(out, w + pad * 2, h + pad * 2);
}

// ------------------------------------------------------------------ float16
const f32 = new Float32Array(1); const u32 = new Uint32Array(f32.buffer);
function toHalf(v) {
  f32[0] = v; const x = u32[0];
  const sign = (x >>> 16) & 0x8000; let exp = ((x >>> 23) & 0xff) - 127 + 15; let mant = x & 0x7fffff;
  if (exp <= 0) { if (exp < -10) return sign; mant = (mant | 0x800000) >> (1 - exp); return sign | ((mant + 0x1000) >> 13); }
  if (exp >= 31) return sign | 0x7c00;
  const h = sign | (exp << 10) | ((mant + 0x1000) >> 13);
  return h;
}
function fromHalf(h) {
  const s = h & 0x8000 ? -1 : 1; const e = (h >> 10) & 0x1f; const m = h & 0x3ff;
  if (e === 0) return s * 2 ** -14 * (m / 1024);
  if (e === 31) return m ? NaN : s * Infinity;
  return s * 2 ** (e - 15) * (1 + m / 1024);
}

// ------------------------------------------------------------------ ComicTextDetector
async function comicBlocks(session, img) {
  const o = runtime();
  const size = 1024;
  const scale = size / Math.max(img.width, img.height);
  const w = Math.max(1, Math.round(img.width * scale)); const h = Math.max(1, Math.round(img.height * scale));
  const { resize } = require('../localOCR');
  const small = resize(img, w, h);
  const count = size * size;
  const t = new Float32Array(count * 3);
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const s = (y * w + x) * 4; const d = y * size + x;
      t[d] = small.data[s + 2] / 255; t[count + d] = small.data[s + 1] / 255; t[2 * count + d] = small.data[s] / 255;
    }
  }
  const out = (await session.run({ images: new o.Tensor('float32', t, [1, 3, size, size]) })).blk;
  if (!out || out.dims[1] !== 64512 || out.dims[2] !== 7) throw new Error('unexpected ComicTextDetector output');
  const rows = out.data;
  const sx = img.width / w; const sy = img.height / h;
  const page = R(0, 0, img.width, img.height);
  const cands = [];
  for (let i = 0; i < rows.length; i += 7) {
    const score = rows[i + 4] * Math.max(rows[i + 5], rows[i + 6]);
    if (!(score >= 0.07) || !Number.isFinite(score)) continue;
    const bw = rows[i + 2] * sx; const bh = rows[i + 3] * sy;
    const box = inter(R(rows[i] * sx - bw / 2, rows[i + 1] * sy - bh / 2, bw, bh), page);
    if (box.w < 4 || box.h < 4) continue;
    cands.push({ box, score });
  }
  cands.sort((a, b) => b.score - a.score);
  const iou = (a, b) => { const c = area(inter(a, b)); return c / (area(a) + area(b) - c); };
  const selected = [];
  for (const { box } of cands) if (!selected.some((s) => iou(s, box) > 0.35)) selected.push(box);
  return selected;
}

// ------------------------------------------------------------------ BubblePop
async function bubbleMask(session, img) {
  const o = runtime();
  const IW = 768; const IH = 1024;
  const scale = Math.min(IW / img.width, IH / img.height);
  const w = Math.max(1, Math.round(img.width * scale)); const h = Math.max(1, Math.round(img.height * scale));
  const ox = Math.floor((IW - w) / 2); const oy = Math.floor((IH - h) / 2);
  const gray = grayscale(img, w, h);
  // Native Float16Array when the runtime has it (onnxruntime-node expects it); raw halves otherwise.
  const F16 = null; // see ort.js: float16 tensors carry raw halves in a Uint16Array
  const white = (1 - 0.449) / 0.226;
  const input = F16 ? new F16(IW * IH).fill(white) : new Uint16Array(IW * IH).fill(toHalf(white));
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const v = (gray[y * w + x] / 255 - 0.449) / 0.226;
      input[(y + oy) * IW + ox + x] = F16 ? v : toHalf(v);
    }
  }
  const result = await session.run({ image: new o.Tensor('float16', input, [1, IH, IW, 1]) });
  const out = result[session.outputNames[0]];
  if (!out || out.dims[1] !== IH || out.dims[2] !== IW || out.dims[3] !== 3) throw new Error('unexpected BubblePop output');
  const raw = out.data instanceof Uint16Array ? out.data : null;
  const val = (i) => (raw ? fromHalf(raw[i]) : out.data[i]);
  const sig = (v) => 1 / (1 + Math.exp(-v));
  const scores = new Float32Array(w * h);
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const i = ((y + oy) * IW + ox + x) * 3;
      const m = val(i);
      if (m < 0) continue;
      scores[y * w + x] = (sig(m) + sig(val(i + 2))) / 2;
    }
  }
  return { width: w, height: h, grayscale: gray, scores };
}

// ------------------------------------------------------------------ WhiteRegions
class WhiteRegions {
  constructor(img, mask) {
    const scale = Math.min(1, 1600 / Math.max(img.width, img.height));
    const cols = mask ? mask.width : Math.max(1, Math.floor(img.width * scale));
    const rows = mask ? mask.height : Math.max(1, Math.floor(img.height * scale));
    const count = cols * rows;
    const pixels = mask ? mask.grayscale : grayscale(img, cols, rows);
    const member = (i) => (mask ? mask.scores[i] > 0 : pixels[i] >= 235);
    const labels = new Int32Array(count);
    const regions = new Map();
    const queue = new Int32Array(count);
    for (let start = 0; start < count; start += 1) {
      if (!member(start) || labels[start]) continue;
      const label = start + 1;
      labels[start] = label;
      let qn = 0; queue[qn++] = start;
      let qi = 0; let left = cols; let right = 0; let top = rows; let bottom = 0;
      while (qi < qn) {
        const p = queue[qi++]; const x = p % cols; const y = (p / cols) | 0;
        if (x < left) left = x; if (x > right) right = x; if (y < top) top = y; if (y > bottom) bottom = y;
        const visit = (q) => { if (member(q) && !labels[q]) { labels[q] = label; queue[qn++] = q; } };
        if (x > 0) visit(p - 1); if (x + 1 < cols) visit(p + 1); if (y > 0) visit(p - cols); if (y + 1 < rows) visit(p + cols);
      }
      const w = right - left + 1; const h = bottom - top + 1;
      if (mask) {
        if (w < 12 || h < 12 || qn < 60) continue;
        let score = 0; let white = 0;
        for (let k = 0; k < qn; k += 1) { score += mask.scores[queue[k]]; if (pixels[queue[k]] >= 225) white += 1; }
        if (score / qn < 0.6 || white * 2 < qn) continue;
        regions.set(label, R(left, top, w, h));
      } else if (left > 0 && top > 0 && right + 1 < cols && bottom + 1 < rows && w >= 16 && h >= 16 && w <= cols / 2 && h <= rows / 2 && w * h <= count / 6 && qn * 2 >= w * h) {
        regions.set(label, R(left, top, w, h));
      }
    }
    Object.assign(this, { cols, rows, labels, regions, pixels });
  }

  get width() { return this.cols; }
  get height() { return this.rows; }
  regionIDs() { return [...this.regions.keys()]; }
  normalized(r) { return R(r.x / this.cols, r.y / this.rows, r.w / this.cols, r.h / this.rows); }
  pixelRect(r) { return inter(integral(R(r.x * this.cols, r.y * this.rows, r.w * this.cols, r.h * this.rows)), R(0, 0, this.cols, this.rows)); }

  // Two texts side by side whose rows the line detector joined into one box (a caption beside a
  // balloon, two joined balloons): cut the boxes at the gutter between them, an x where every box
  // crossing it has a run of white columns. Null when there is no such gutter.
  splitAtGutter(boxes) {
    const heights = boxes.filter((b) => b.w > b.h).map((b) => b.h).sort((a, b) => a - b);
    if (boxes.length < 2 || !heights.length) return null;
    const lineHeight = heights[heights.length >> 1];
    const runs = boxes.map((b) => this.whiteColumns(b, Math.max(3, lineHeight * 0.35)));
    const span = boxes.reduce((a, b) => union(a, b), null);
    const runAt = (i, x) => runs[i].find(([lo, hi]) => lo <= x && x <= hi);
    const row = (i) => boxes[i].h <= lineHeight * 1.6;
    // The best x: the most boxes crossed, every one white there, then the widest gap. Failing that,
    // only single rows have to be white: a block or a box over two rows is cut with them.
    const better = (a, b) => { for (let k = 0; k < a.length; k += 1) if (a[k] !== b[k]) return a[k] > b[k]; return false; };
    const pick = (counts) => {
      let found = null;
      for (let x = span.x + lineHeight; x < maxX(span) - lineHeight; x += 1) {
        const crossing = boxes.map((b, i) => i).filter((i) => counts(i) && boxes[i].x < x && maxX(boxes[i]) > x);
        if (crossing.length < 2 || !crossing.every((i) => runAt(i, x))) continue;
        const open = boxes.map((b, i) => runAt(i, x)).filter(Boolean);
        const score = [crossing.length, open.length, Math.max(0, ...open.map(([lo, hi]) => hi - lo))];
        if (!found || better(score, found.score)) found = { x, score };
      }
      return found;
    };
    // One row joining two columns (staggered texts in one balloon: "I DON'T / REMEMBER LUCKY. /
    // MOM AT"): a cut through its gap, where no other line crosses and whole lines stand on both sides.
    const joinedRow = () => {
      let found = null;
      // A line ending a few pixels past the cut does not cross it.
      const slack = lineHeight * 0.3;
      boxes.forEach((b, i) => {
        if (!row(i)) return;
        for (const [lo, hi] of runs[i]) {
          const x = (lo + hi) / 2;
          if (boxes.some((o, j) => j !== i && o.x < x - slack && maxX(o) > x + slack)) continue;
          const leftSide = boxes.filter((o) => maxX(o) <= x + slack); const rightSide = boxes.filter((o) => o.x >= x - slack);
          // Whole lines on both sides; or, when one side is a single line ("OH RIGHT,"), a row on two
          // baselines (taller than a line: two texts' rows offset) or a gap far wider than a word
          // space, with lines beside it.
          const oneSided = (b.h >= lineHeight * 1.3 || hi - lo >= lineHeight * 0.85) && Math.max(leftSide.length, rightSide.length) >= 2;
          if (!(leftSide.length >= 2 && rightSide.length >= 2) && !oneSided) continue;
          // Each side a text of its own, a few letters wide.
          const leftWidth = [...leftSide, R(b.x, b.y, lo - b.x, 1)].reduce((a, r) => union(a, r), null).w;
          const rightWidth = [...rightSide, R(hi, b.y, maxX(b) - hi, 1)].reduce((a, r) => union(a, r), null).w;
          if (leftWidth < lineHeight * 2.5 || rightWidth < lineHeight * 2.5) continue;
          if (hi - lo > (found?.score[2] ?? 0)) found = { x, score: [1, 1, hi - lo] };
        }
      });
      return found;
    };
    const crossed = pick(() => true) || pick(row);
    const best = crossed || joinedRow();
    if (!best) return null;
    const cut = best.x;
    // A real gutter opens wide somewhere; aligned word spaces stay narrow...
    const widest = Math.max(0, ...boxes.map((b, i) => runAt(i, cut)).filter(Boolean).map(([lo, hi]) => hi - lo));
    // ...and wider than a word space in the rows it cuts: the gaps after aligned words in one
    // balloon stay under half a line, while lineHeight can be small from a neighbour's tiny lettering.
    const cutHeights = boxes.filter((b) => b.x < cut && maxX(b) > cut && b.w > b.h).map((b) => b.h).sort((a, b) => a - b);
    const cutRows = cutHeights.filter((h) => h <= cutHeights[0] * 2);
    // (A joined row is as tall as the two rows it joins, offset: measure it by the line height.)
    const cutRow = cutRows.length ? cutRows[cutRows.length >> 1] : lineHeight;
    const rowHeight = !crossed || cutRow >= lineHeight * 1.2 ? lineHeight : cutRow;
    // ...and open in every row it cuts well inside: centred lines can line their word spaces up in a
    // column, but one of them stays narrow. (A row the cut only trims near its end is no witness.)
    const rowRuns = boxes.map((b, i) => (b.w > b.h && b.h <= cutRow * 1.6 && cut - b.x >= lineHeight && maxX(b) - cut >= lineHeight ? runAt(i, cut) : null)).filter(Boolean).map(([lo, hi]) => hi - lo);
    if (widest < lineHeight * 0.6 || widest < rowHeight * 0.55 || (rowRuns.length ? Math.min(...rowRuns) : rowHeight) < rowHeight * 0.45) return null;
    // A cut that only trims rows near their ends takes first words off one text ("W- / BE / ON").
    if (!rowRuns.length && crossed) return null;
    // Letters on the cut in rows no line covers (only a block does) are a line the detector missed,
    // running across: tiny lettering's word spaces, lined up, pass for a gutter ("AGGRES- / SIVE GUYS").
    const lines = boxes.filter((b) => b.w > b.h && b.h <= lineHeight * 1.6);
    for (const block of boxes) {
      if (!(block.x < cut && maxX(block) > cut) || lines.includes(block)) continue;
      let inked = 0;
      for (let y = Math.floor(block.y); y < block.y + block.h; y += 1) {
        if (!lines.some((l) => l.y <= y && l.y + l.h > y) && this.inkShare(R(cut - 1, y, 3, 1)) > 0) inked += 1;
      }
      if (inked >= Math.max(2, lineHeight * 0.3)) return null;
    }
    const left = []; const right = [];
    for (let i = 0; i < boxes.length; i += 1) {
      const b = boxes[i];
      // (A line ending a few pixels past the cut is on its side.)
      if (maxX(b) <= cut + lineHeight * 0.3) { left.push(b); continue; }
      if (b.x >= cut - lineHeight * 0.3) { right.push(b); continue; }
      const run = runAt(i, cut) || (row(i) ? null : [cut, cut]);
      if (!run) return null;
      left.push(R(b.x, b.y, run[0] - b.x, b.h));
      right.push(R(run[1], b.y, maxX(b) - run[1], b.h));
    }
    // Each side a text of its own, a few letters wide: not just first words aligned down one text.
    const wide = (side) => side.reduce((a, b) => union(a, b), null).w >= lineHeight * 2.5;
    return wide(left) && wide(right) ? [left, right] : null;
  }

  // The part of the pixels in `rect` that are ink.
  inkShare(rect) {
    const left = Math.max(0, Math.floor(rect.x)); const right = Math.min(this.cols, Math.ceil(maxX(rect)));
    const top = Math.max(0, Math.floor(rect.y)); const bottom = Math.min(this.rows, Math.ceil(maxY(rect)));
    if (left >= right || top >= bottom) return 0;
    let ink = 0;
    for (let y = top; y < bottom; y += 1) for (let x = left; x < right; x += 1) if (this.pixels[y * this.cols + x] < 128) ink += 1;
    return ink / ((right - left) * (bottom - top));
  }

  // Runs of columns inside `box` with no ink, away from its ends. A stroke at most three columns
  // wide between white columns counts as white: a balloon's outline running through the gutter.
  whiteColumns(box, minWidth) {
    const left = Math.max(0, Math.floor(box.x)); const right = Math.min(this.cols, Math.ceil(maxX(box)));
    const top = Math.max(0, Math.floor(box.y)); const bottom = Math.min(this.rows, Math.ceil(maxY(box)));
    if (left >= right || top >= bottom) return [];
    const ink = [];
    for (let x = left; x < right; x += 1) {
      let dark = false;
      for (let y = top; y < bottom && !dark; y += 1) dark = this.pixels[y * this.cols + x] < 128;
      ink.push(dark);
    }
    for (let i = 0; i < ink.length;) {
      if (!ink[i]) { i += 1; continue; }
      let end = i;
      while (end < ink.length && ink[end]) end += 1;
      if (end - i <= 3 && i > 0 && end < ink.length) for (let k = i; k < end; k += 1) ink[k] = false;
      i = end;
    }
    const found = [];
    for (let i = 0; i < ink.length;) {
      if (ink[i]) { i += 1; continue; }
      let end = i;
      while (end < ink.length && !ink[end]) end += 1;
      if (i > 0 && end < ink.length && end - i >= minWidth) found.push([left + i, left + end]);
      i = end;
    }
    return found;
  }

  hasInk(strips) {
    let dark = 0;
    for (const s of strips) for (let y = Math.floor(s.y); y < Math.floor(maxY(s)); y += 1) for (let x = Math.floor(s.x); x < Math.floor(maxX(s)); x += 1) if (this.pixels[y * this.cols + x] < 180 && (dark += 1) >= 8) return true;
    return false;
  }

  // Runs of rows holding ink inside the strips, each as the box of its dark pixels.
  inkBands(strips) {
    const bands = [];
    let current = null;
    const rows = [];
    for (const st of strips) for (let y = Math.floor(st.y); y < Math.floor(maxY(st)); y += 1) rows.push([y, st]);
    rows.sort((a, b) => a[0] - b[0]);
    for (const [y, st] of rows) {
      let dark = 0; let left = Infinity; let right = -Infinity;
      for (let x = Math.floor(st.x); x < Math.floor(maxX(st)); x += 1) {
        if (this.pixels[y * this.cols + x] < 128) { dark += 1; left = Math.min(left, x); right = Math.max(right, x + 1); }
      }
      if (dark >= 2) {
        const box = R(left, y, right - left, 1);
        if (current && y > maxY(current)) { bands.push(current); current = null; }
        current = current ? union(current, box) : box;
      } else if (current) { bands.push(current); current = null; }
    }
    if (current) bands.push(current);
    return bands;
  }

  inside(region, label, top, bottom, margin) {
    const firstRow = Math.ceil(top); const lastRow = Math.floor(bottom);
    if (firstRow < Math.floor(region.y) || lastRow > Math.floor(maxY(region)) || firstRow >= lastRow) return null;
    let left = Math.floor(region.x); let right = Math.floor(maxX(region));
    for (let y = firstRow; y < lastRow; y += 1) {
      const base = y * this.cols;
      let first = -1; let last = -1;
      for (let x = Math.floor(region.x); x < Math.floor(maxX(region)); x += 1) if (this.labels[base + x] === label) { if (first < 0) first = x; last = x; }
      if (first < 0) return null;
      left = Math.max(left, first + margin);
      right = Math.min(right, last + 1 - margin);
    }
    return right > left ? R(left, firstRow, right - left, lastRow - firstRow) : null;
  }

  interiorStrips(label) {
    const region = this.regions.get(label);
    if (!region) return [];
    const top = Math.floor(region.y) + 2; const bottom = Math.floor(maxY(region)) - 2;
    const step = Math.max(1, Math.ceil(region.h / 32));
    const out = [];
    for (let row = top; row < bottom; row += step) { const s = this.inside(region, label, row, Math.min(row + step, bottom), 3); if (s) out.push(s); }
    return out;
  }

  regionAround(box) {
    const votes = new Map();
    for (let r = 0; r <= 4; r += 1) {
      for (let c = 0; c <= 4; c += 1) {
        const x = Math.min(this.cols - 1, Math.floor(box.x + (box.w * c) / 4)); const y = Math.min(this.rows - 1, Math.floor(box.y + (box.h * r) / 4));
        const label = this.labels[y * this.cols + x];
        const region = this.regions.get(label);
        if (!region || !contains(inset(region, 1, 1), box)) continue;
        votes.set(label, (votes.get(label) || 0) + 1);
      }
    }
    let best = null;
    for (const [k, v] of votes) if (!best || v > best[1]) best = [k, v];
    return best && best[1] >= 9 ? best[0] : null;
  }

  maskAround(letters, label) {
    const region = this.regions.get(label);
    if (!region) return null;
    for (const p of [3, 2, 1, 0]) {
      const box = integral(inset(letters, -p, -p));
      const interior = this.inside(region, label, box.y, maxY(box), 1);
      if (interior && contains(interior, box)) return box;
    }
    return null;
  }

  // stripsOnly: one piece of a split bubble. Its bounding box can reach into the neighbouring
  // balloon, so only rectangles inside its own strips count.
  textArea(label, strips = [], clip = null, stripsOnly = false) {
    const full = this.regions.get(label);
    if (!full) return null;
    const region = clip ? inter(full, clip) : full;
    if (isEmpty(region)) return null;
    const margin = Math.max(2, Math.floor(Math.min(region.w, region.h) * 0.06));
    let best = null;
    for (const f of stripsOnly ? [] : [0.13, 0.19, 0.25]) {
      const c = this.inside(region, label, region.y + region.h * f, maxY(region) - region.h * f, margin);
      if (c && (!best || area(c) > area(best))) best = c;
    }
    for (let s = 0; s < strips.length; s += 1) {
      const first = strips[s];
      let left = first.x; let right = maxX(first); let bottom = first.y;
      for (let k = s; k < strips.length; k += 1) {
        const strip = strips[k];
        if (strip.y !== bottom) break;
        left = Math.max(left, strip.x); right = Math.min(right, maxX(strip));
        if (left >= right) break;
        bottom = maxY(strip);
        const w = right - left - margin; const h = bottom - first.y - margin;
        if (w < region.w * 0.25 || h < region.h * 0.22 || w * h <= (best ? area(best) : 0)) continue;
        best = R(left + margin / 2, first.y + margin / 2, w, h);
      }
    }
    return best;
  }
}

// ------------------------------------------------------------------ OCR crops
function textCrop(img, masks) {
  const rects = masks.map((m) => integral(R(m.x * img.width, m.y * img.height, m.w * img.width, m.h * img.height)));
  const bounds = rects.reduce((a, r) => union(a, r), null);
  if (!bounds || isEmpty(bounds)) return null;
  const out = new Uint8Array(bounds.w * bounds.h * 4).fill(255);
  for (const r of rects) {
    const c = inter(r, R(0, 0, img.width, img.height));
    for (let y = c.y; y < maxY(c); y += 1) {
      const src = (y * img.width + c.x) * 4;
      out.set(img.data.subarray(src, src + c.w * 4), ((y - bounds.y) * bounds.w + (c.x - bounds.x)) * 4);
    }
  }
  return { data: out, width: bounds.w, height: bounds.h };
}

// Drops connected ink that is too large to be lettering, such as a panel border crossing a caption.
function isolateInk(img, lineHeight) {
  const w = img.width; const h = img.height;
  const px = grayscale(img);
  const ink = new Uint8Array(w * h);
  for (let i = 0; i < w * h; i += 1) ink[i] = px[i] < 76 ? 1 : 0;
  const clean = new Uint8Array(w * h).fill(255);
  const comp = [];
  let any = false;
  for (let start = 0; start < w * h; start += 1) {
    if (!ink[start]) continue;
    comp.length = 0; comp.push(start); ink[start] = 0;
    let l = w; let r = 0; let t = h; let b = 0;
    for (let i = 0; i < comp.length; i += 1) {
      const p = comp[i]; const x = p % w; const y = (p / w) | 0;
      if (x < l) l = x; if (x > r) r = x; if (y < t) t = y; if (y > b) b = y;
      for (let ny = Math.max(0, y - 1); ny <= Math.min(h - 1, y + 1); ny += 1) for (let nx = Math.max(0, x - 1); nx <= Math.min(w - 1, x + 1); nx += 1) { const q = ny * w + nx; if (ink[q]) { ink[q] = 0; comp.push(q); } }
    }
    const span = r - l + 1; const ih = b - t + 1;
    if (!(ih >= lineHeight * 0.055 && ih <= lineHeight * 0.73 && span >= 2 && span <= lineHeight * 1.13 && (ih < lineHeight * 0.2 || span >= ih * 0.11) && comp.length >= lineHeight * lineHeight * 0.002)) continue;
    for (const p of comp) clean[p] = px[p];
    any = true;
  }
  return any ? grayToBGRA(clean, w, h) : null;
}

function region(img, { area: ar, masks, ocrMasks, fallbackMasks, usesPaperOverlay = false, limitsPaperToMasks = false, kind = 'bubble' }) {
  const crop = textCrop(img, ocrMasks || masks);
  if (!crop) return null;
  const fallback = fallbackMasks ? textCrop(img, fallbackMasks) || crop : crop;
  return { crop: preparedOCRImage(crop), fallbackCrop: fallback, textArea: ar, masks, kind, usesPaperOverlay, limitsPaperToMasks };
}

function lettering(part, blocks, lineBoxes) {
  const owns = (b) => containsPt(part, midX(b), midY(b));
  const seeds = blocks.filter(owns);
  const lines = lineBoxes.filter((l) => owns(l) && seeds.some((s) => Math.min(maxX(s), maxX(l)) - Math.max(s.x, l.x) >= Math.min(s.w, l.w) * 0.4));
  return lines.map((l) => inter(integral(inset(l, -4, -4)), part)).filter((r) => !isEmpty(r));
}

function splitBubble(strips, blocks, lines = []) {
  if (blocks.length < 2 || !strips.length) return [];
  // Missed lines in the middle of a balloon must not leave a gap to cut through.
  const bridged = boxesInside(strips, lines);
  const bounds = strips.reduce((a, s) => union(a, s), null);
  const crossing = blocks.filter((b) => !isEmpty(b) && intersects(b, bounds) && area(inter(b, bounds)) >= area(b) * 0.3);
  const contained = crossing.filter((b) => strips.reduce((a, s) => a + area(inter(b, s)), 0) >= area(b) * 0.45);
  if (!contained.length || crossing.length < 2) return [];
  const cands = contained.length >= 2 ? contained : crossing;
  const minGap = Math.max(8, Math.min(bounds.w, bounds.h) * 0.085);
  let best = null;
  for (const horizontal of [true, false]) {
    const lead = (r) => (horizontal ? r.x : r.y); const trail = (r) => (horizontal ? maxX(r) : maxY(r));
    // Horizontal lines fill holes between stacked text; vertical columns between columns.
    const sorted = [...cands, ...bridged.filter((l) => (l.h >= l.w * 1.5) === horizontal)].sort((a, b) => lead(a) - lead(b));
    let end = trail(sorted[0]);
    for (const b of sorted.slice(1)) {
      const gap = lead(b) - end;
      const dist = gap / (horizontal ? bounds.w : bounds.h);
      if (gap >= minGap && dist > (best ? best.rel : 0)) best = { horizontal, middle: (end + lead(b)) / 2, rel: dist };
      end = Math.max(end, trail(b));
    }
  }
  if (!best) return [];
  const before = Math.floor(best.middle) - 1; const after = Math.ceil(best.middle) + 1;
  const parts = best.horizontal
    ? [R(bounds.x, bounds.y, before - bounds.x, bounds.h), R(after, bounds.y, maxX(bounds) - after, bounds.h)]
    : [R(bounds.x, bounds.y, bounds.w, before - bounds.y), R(bounds.x, after, bounds.w, maxY(bounds) - after)];
  return parts.filter((p) => contained.some((c) => containsPt(p, midX(c), midY(c))));
}

// Joined balloons (two bubbles whose outlines touch, side by side or staggered) are one white
// region. Group the text blocks inside it (blocks closer than a small gap belong together), then
// give every interior pixel to the nearest group, so the boundary runs through the neck between
// the balloons even when no straight cut separates their text.
function rectGap(a, b) {
  const dx = Math.max(0, Math.max(a.x, b.x) - Math.min(maxX(a), maxX(b)));
  const dy = Math.max(0, Math.max(a.y, b.y) - Math.min(maxY(a), maxY(b)));
  return Math.hypot(dx, dy);
}
function pointGap(x, y, r) {
  return Math.hypot(Math.max(0, r.x - x, x - maxX(r)), Math.max(0, r.y - y, y - maxY(r)));
}
// Text boxes mostly inside this balloon's interior.
function boxesInside(strips, boxes) {
  const bounds = strips.reduce((a, st) => union(a, st), null);
  return boxes.filter((b) => !isEmpty(b) && area(inter(b, bounds)) >= area(b) * 0.3 &&
    strips.reduce((a, st) => a + area(inter(b, st)), 0) >= area(b) * 0.45);
}

// `lines` (the line detector's boxes) only bridge: the comic text detector can miss lines in the
// middle of one balloon ("THIS KIND … …?"), and the hole left must not split it in two.
// With the line pitch known, two horizontal lines link when their centres are under two pitches
// apart: line boxes carry detector padding (much more on some detectors), so edges mislead.
function bridges(a, b, pitch = null) {
  const across = Math.min(maxX(a), maxX(b)) - Math.max(a.x, b.x);
  const along = Math.min(maxY(a), maxY(b)) - Math.max(a.y, b.y);
  const tall = (r) => r.h >= r.w * 1.5;
  if (!tall(a) && !tall(b)) {
    if (across < Math.min(a.w, b.w) * 0.4) return false;
    return pitch == null ? -along <= Math.min(a.h, b.h) : Math.abs(midY(a) - midY(b)) <= pitch * 1.8;
  }
  return tall(a) && tall(b) && along >= Math.min(a.h, b.h) * 0.4 && -across <= Math.min(a.w, b.w);
}

// Rows of ink in the piece above, below or between its lines that no detected line covers: the line
// detector can miss a short line ("IDEA!", "THE JOB?"), which would then be cut from the OCR crop and
// left showing under the translation. Only a line's reach counts: further ink (a neighbour's
// outline, speed lines) is not this piece's lettering.
function missedLines(letters, g, raster, lines) {
  if (!letters.length) return [];
  const heights = letters.map((l) => l.h).sort((a, b) => a - b);
  const lineHeight = heights[heights.length >> 1];
  const text = letters.reduce((a, r) => union(a, r), null);
  const reach = inset(text, -lineHeight * 0.5, -lineHeight * 1.3);
  const near = g.strips.map((st) => inter(st, reach)).filter((r) => !isEmpty(r));
  // The rows each read line takes (its box carries 4 px of padding).
  const rows = letters.map((l) => [l.y + 4, maxY(l) - 4]);
  return raster.inkBands(near).map((band) => {
    // A missed line stands apart from the lines read, past a gap of white rows (above, below or
    // between them: a small page loses lines in the middle too); ink running on into the lettering
    // (a burst balloon's rays, the outline) is not a line of its own.
    if (rows.some(([a, b]) => Math.min(b, maxY(band)) - Math.max(a, band.y) > 0) || band.h < lineHeight * 0.3) return null;
    const piece = band;
    // A line of lettering sits in the text's column and is no wider than it by much; the rays of a
    // burst balloon or speed lines run the piece's whole width.
    if (piece.w > text.w * 1.5 || Math.min(maxX(piece), maxX(text)) - Math.max(piece.x, text.x) < piece.w * 0.5) return null;
    // Ink on a detected line is someone's read lettering (a neighbour's, past the seam), not a miss.
    if (lines.some((l) => area(inter(l, piece)) >= Math.min(area(l), area(piece)) * 0.15)) return null;
    return inter(inset(piece, -4, -4), g.part);
  }).filter((r) => r && !isEmpty(r));
}

// A line the detector joined across two pieces' text (a caption beside a balloon) is cut where the
// other piece's text begins on its rows, so neither piece reads the other's words.
function trimToNeighbours(line, g, groups) {
  let left = line.x; let right = maxX(line);
  // Which side a neighbour is on: against this piece's own boxes on the line, not the line's
  // middle, since a joined row can reach far past the neighbour.
  const anchor = g.blocks.filter((b) => !isEmpty(inter(b, line))).reduce((a, b) => union(a, b), null);
  const middle = anchor ? midX(anchor) : line.x + line.w / 2;
  for (const other of groups) {
    if (other === g) continue;
    for (const b of other.blocks) {
      if (Math.min(maxY(b), maxY(line)) - Math.max(b.y, line.y) <= 0) continue;
      if (area(inter(b, line)) >= area(line) * 0.8) continue;
      if (b.x + b.w / 2 < middle) left = Math.max(left, maxX(b));
      else right = Math.min(right, b.x);
    }
  }
  return right - left >= 4 ? R(left, line.y, right - left, line.h) : null;
}

// Line pitch: from each horizontal line to the next one below it in the same column (median).
function linePitch(lines) {
  const flat = lines.filter((l) => l.w > l.h);
  const pitches = flat.map((l) => {
    const below = flat.filter((m) => midY(m) > midY(l) + Math.min(l.h, m.h) * 0.5
      && Math.min(maxX(l), maxX(m)) - Math.max(l.x, m.x) >= Math.min(l.w, m.w) * 0.4);
    return below.length ? Math.min(...below.map((m) => midY(m) - midY(l))) : null;
  }).filter((d) => d != null).sort((a, b) => a - b);
  return pitches.length ? pitches[pitches.length >> 1] : null;
}

// Seeds for splitting one white region, as groups of boxes (one group per balloon):
// - two or more comic-detector blocks: grouped by the column rules, line boxes bridging holes;
// - one block (a whole page scanned at once often gives one block for neighbouring balloons):
//   the line boxes stacked into columns, kept only as two groups offset side by side or staggered
//   (stacked text is one balloon, or the straight cut's job).
function splitSeeds(strips, blocks, lines) {
  let found = boxesInside(strips, blocks);
  const extra = boxesInside(strips, lines);
  // Lines of one balloon stack in a column, so horizontal blocks that overlap across and sit within
  // about a line (between their nearest text lines) stay together; vertical
  // blocks do the same side by side. Blocks that largely overlap stay together too. Mere nearness
  // does not count: on a whole page the text of two balloons can be a few pixels apart, and two
  // caption boxes of horizontal text standing side by side are not columns of one balloon. Balloons
  // stacked straight above each other are left to the straight cut.
  // Rows of text: a box over twice the usual height (the line detector can join a row with a
  // bracket or the next row) would throw the pitch and the distances off.
  const heights = extra.filter((l) => l.w > l.h).map((l) => l.h).sort((a, b) => a - b);
  const rowLines = heights.length ? extra.filter((l) => l.h <= heights[heights.length >> 1] * 1.6) : [];
  const pitch = linePitch(rowLines);
  const horizontal = (box) => {
    const hits = extra.filter((l) => area(inter(l, box)) > 0);
    return hits.length ? hits.filter((l) => l.w > l.h).length * 2 >= hits.length : box.w >= box.h;
  };
  const together = (a, b) => {
    if (area(inter(a, b)) >= Math.min(area(a), area(b)) * 0.3) return true;
    const across = Math.min(maxX(a), maxX(b)) - Math.max(a.x, b.x);
    const along = Math.min(maxY(a), maxY(b)) - Math.max(a.y, b.y);
    const flat = horizontal(a);
    if (flat !== horizontal(b)) return false;
    if (flat) {
      if (across < Math.min(a.w, b.w) * 0.4) return false;
      // The distance between the nearest lines of the two blocks, in line pitches: next lines of one
      // balloon are one pitch apart, a missed line makes two, and a block's own margin varies.
      const upper = rowLines.filter((l) => area(inter(l, a)) > 0);
      const lower = rowLines.filter((l) => area(inter(l, b)) > 0);
      if (pitch == null || !upper.length || !lower.length) return -along <= Math.min(a.h, b.h) * 1.2;
      const distance = Math.min(...upper.flatMap((t) => lower.map((l) => Math.abs(midY(l) - midY(t)))));
      return distance <= pitch * 1.8;
    }
    return along >= Math.min(a.h, b.h) * 0.4 && -across <= Math.min(a.w, b.w) * 1.5;
  };
  // A whole-page scan can also return one block wrapping the text of two balloons beside the blocks
  // of each: a block covering two blocks that are not together is that wrapper, and is dropped.
  found = found.filter((outer) => {
    const covered = found.filter((b) => b !== outer && area(inter(b, outer)) >= area(b) * 0.4 && area(outer) >= area(b) * 1.5);
    return !covered.some((a, i) => covered.some((b, j) => j > i && !together(a, b)));
  });
  const inside = [...found, ...extra];
  const group = inside.map((_, i) => i);
  const find = (i) => (group[i] === i ? i : (group[i] = find(group[i])));
  // The line boxes alone, for when the blocks give one group: a box spanning two rows (the line
  // detector sometimes returns one) would glue the columns.
  const byLines = () => {
    if (extra.length < 2) return [];
    const all = extra.map((l) => l.h).sort((a, b) => a - b);
    const rows = extra.filter((l) => l.h <= all[all.length >> 1] * 1.6);
    return rows.length < 2 ? [] : lineSeeds(rows, strips);
  };
  if (found.length < 2) return byLines();
  for (let i = 0; i < found.length; i += 1) {
    for (let j = i + 1; j < found.length; j += 1) if (together(found[i], found[j])) group[find(i)] = find(j);
  }
  // Bridging lines link only in the reading direction: a horizontal line to what is above or below
  // it, a vertical column to the columns beside it. A line overlapping the text of two groups (the
  // line detector can join a row across side-by-side balloons) is left out; one sitting in the gap
  // between them is exactly what bridges a hole.
  const roots0 = found.map((_, i) => find(i));
  const usable = extra.map((line) => new Set(found.flatMap((b, j) => (!isEmpty(inter(line, b)) ? [roots0[j]] : []))).size < 2);
  extra.forEach((line, k) => {
    if (!usable[k]) return;
    const i = found.length + k;
    // A line joins a block it overlaps; one in a gap reaches the block through the block's own lines
    // (by edges only when the block has none).
    found.forEach((b, j) => {
      const own = extra.some((l) => !isEmpty(inter(l, b)));
      if (!isEmpty(inter(line, b)) || (!own && bridges(line, b))) group[find(i)] = find(j);
    });
    extra.forEach((other, m) => { if (m !== k && usable[m] && bridges(line, other, pitch)) group[find(i)] = find(found.length + m); });
  });
  // Groups are seeded by detected blocks; a group of bridging lines alone does not count.
  // One group can still be two balloons when one block wraps both (beside a block of one of them).
  const roots = [...new Set(found.map((_, i) => find(i)))];
  if (roots.length < 2) return byLines();
  return roots.map((root) => inside.filter((_, i) => (i < found.length || usable[i - found.length]) && find(i) === root));
}

// Interior width (in strips) on row y.
function widthAt(strips, y) {
  return strips.reduce((a, st) => a + (st.y <= y && y < maxY(st) ? st.w : 0), 0);
}

// Two text groups stacked in one column are two balloons when they sit apart (not next lines)
// and the white region narrows between them: one tall balloon is widest mid-way.
function stackedApart(upper, lower, strips, pitch, distance) {
  if (upper.y > lower.y) [upper, lower] = [lower, upper];
  if (pitch == null || distance <= pitch * 1.8 || !strips.length) return false;
  const widest = (from, to) => {
    let best = 0;
    for (let y = Math.floor(from); y < to; y += 1) best = Math.max(best, widthAt(strips, y));
    return best;
  };
  let neck = Infinity;
  for (let y = Math.floor(maxY(upper)); y < lower.y; y += 1) neck = Math.min(neck, widthAt(strips, y));
  return neck < Math.min(widest(upper.y, maxY(upper)), widest(lower.y, maxY(lower))) * 0.8;
}

// Line boxes stacked into columns: groups offset side by side or staggered, or stacked apart with a
// neck between them (strips given), or nothing.
function lineSeeds(rows, strips = []) {
  const group = rows.map((_, i) => i);
  const find = (i) => (group[i] === i ? i : (group[i] = find(group[i])));
  const pitch = linePitch(rows);
  rows.forEach((line, k) => rows.forEach((other, m) => { if (m > k && bridges(line, other, pitch)) group[find(k)] = find(m); }));
  const byRoot = new Map();
  rows.forEach((line, k) => {
    const root = find(k);
    if (!byRoot.has(root)) byRoot.set(root, []);
    byRoot.get(root).push(line);
  });
  // Groups sharing a column belong together even across a gap (a skipped or missed line), unless
  // they are stacked apart.
  let groups = [...byRoot.values()];
  const apart = (g1, g2, b1, b2) => stackedApart(b1, b2, strips, pitch,
    Math.min(...g1.flatMap((t) => g2.map((l) => Math.abs(midY(l) - midY(t))))));
  for (let merged = true; merged;) {
    merged = false;
    const boxes = groups.map((g) => g.reduce((a, l) => union(a, l), null));
    outer: for (let i = 0; i < groups.length; i += 1) {
      for (let j = i + 1; j < groups.length; j += 1) {
        const across = Math.min(maxX(boxes[i]), maxX(boxes[j])) - Math.max(boxes[i].x, boxes[j].x);
        // One column: overlapping and centred alike (line boxes are padded, so overlap alone misleads).
        const narrow = Math.min(boxes[i].w, boxes[j].w);
        const shift = Math.abs(boxes[i].x + boxes[i].w / 2 - boxes[j].x - boxes[j].w / 2);
        if (across >= narrow * 0.4 && shift <= narrow * 0.3 && !apart(groups[i], groups[j], boxes[i], boxes[j])) {
          groups[i] = [...groups[i], ...groups[j]];
          groups.splice(j, 1);
          merged = true;
          break outer;
        }
      }
    }
  }
  const total = rows.reduce((a, l) => a + area(l), 0);
  const seeds = groups.filter((g) => g.reduce((a, l) => a + area(l), 0) >= total * 0.12);
  if (seeds.length < 2) return [];
  // A chain of balloons (two, three...) top to bottom: each next one offset from the one before (or
  // stacked apart with a neck between).
  seeds.sort((g1, g2) => Math.min(...g1.map((l) => l.y)) - Math.min(...g2.map((l) => l.y)));
  const boxes = seeds.map((g) => g.reduce((a, l) => union(a, l), null));
  for (let i = 1; i < seeds.length; i += 1) {
    const b1 = boxes[i - 1]; const b2 = boxes[i];
    const across = Math.min(maxX(b1), maxX(b2)) - Math.max(b1.x, b2.x);
    // Offset: overlapping little, or centred apart (the groups are already more than a line apart).
    const narrow = Math.min(b1.w, b2.w);
    const shift = Math.abs(b1.x + b1.w / 2 - b2.x - b2.w / 2);
    if (!(across < narrow * 0.5 || shift > narrow * 0.3 || apart(seeds[i - 1], seeds[i], b1, b2))) return [];
  }
  return seeds;
}

// Gives every interior pixel to the nearest seed group, so the boundary runs through the neck
// between joined balloons even where no straight cut separates their text.

// `minShare`: the least part of the interior each piece must own; a gutter cut has its text to vouch
// for it, and that text can sit mostly off the white region (a caption on the art).
function seededSplit(strips, seeds, minShare = 0.12) {
  if (!strips.length || seeds.length < 2) return [];
  const groups = seeds.map((blocks) => ({ blocks, strips: [] }));
  const nearest = (x, y) => {
    let best = 0; let bestGap = Infinity;
    groups.forEach((g, k) => {
      const d = Math.min(...g.blocks.map((b) => pointGap(x, y, b)));
      if (d < bestGap) { bestGap = d; best = k; }
    });
    return best;
  };
  for (const st of strips) {
    const y = st.y + st.h / 2;
    let runStart = st.x; let owner = nearest(st.x + 0.5, y);
    for (let x = st.x + 1; x <= maxX(st); x += 1) {
      const next = x < maxX(st) ? nearest(x + 0.5, y) : -1;
      if (next === owner) continue;
      // A one-pixel seam on each side keeps the two sets of masks from painting over each other.
      const left = runStart === st.x ? runStart : runStart + 1;
      const right = x === maxX(st) ? x : x - 1;
      if (right > left) groups[owner].strips.push(R(left, st.y, right - left, st.h));
      runStart = x; owner = next;
    }
  }
  const total = strips.reduce((a, st) => a + area(st), 0);
  // A piece of real text can own little of the interior: a caption mostly on the art beside the
  // balloon, or text squeezed into a narrow end of it. Such a piece (text at least a quarter of the
  // largest piece's, mostly off the region or with room for its text) only has to be more than a
  // sliver; a stray mark ("!?") still needs its share.
  const text = groups.map((g) => g.blocks.reduce((a, b) => a + area(b), 0));
  const largest = Math.max(...text);
  const small = (g, k) => {
    const owned = g.strips.reduce((a, st) => a + area(st), 0);
    const inside = g.blocks.reduce((a, b) => a + strips.reduce((c, st) => c + area(inter(b, st)), 0), 0);
    const real = text[k] > 0 && (inside < text[k] * 0.5 || (text[k] >= largest * 0.25 && owned >= inside * 1.5));
    return owned < total * (real ? 0.02 : minShare);
  };
  if (groups.some((g, k) => !g.strips.length || small(g, k))) return [];
  // The strips stop a few pixels inside the outline; let line boxes keep their padding.
  return groups.map((g) => ({ ...g, nearest, part: inset(g.strips.reduce((a, st) => union(a, st), null), -6, -6) }));
}

// MangaBubbleDetector.bubbles
// The translation's room stays near the lettering: the white around a caption box missed by the
// segmentation can be a whole panel's ground, joining it to the balloons across the panel.
function roomNear(layout, lettering) {
  if (!lettering.length) return layout;
  const core = lettering.reduce((a, r) => union(a, r), null);
  const reach = Math.max(core.w, core.h) * 0.5;
  const room = inter(layout, inset(core, -reach, -reach));
  return isEmpty(room) ? layout : room;
}

async function bubbles(img, mask, lines, { splitConnected = false, detectLines } = {}) {
  let found = [];
  const W = img.width; const H = img.height;
  const normalize = (l) => R(l.x / W, l.y / H, l.w / W, l.h / H);
  const nLines = lines.map(normalize);
  if (mask) {
    const raster = new WhiteRegions(img, mask);
    const blocks = splitConnected ? nLines.map((l) => raster.pixelRect(l)) : [];
    let refined = null;
    let pageLines = null;
    for (const label of raster.regionIDs()) {
      const strips = raster.interiorStrips(label);
      if (splitConnected && !raster.hasInk(strips)) continue;
      // The line detector's boxes: they bridge lines the block detector missed, seed the split when
      // the block detector saw one block (or none) for two balloons, and give the pieces their
      // lettering masks.
      if (!refined && splitConnected) {
        pageLines = ((await detectLines?.(img)) || []).filter((l) => l.w >= 8 && l.h >= 8);
        refined = pageLines.map((l) => raster.pixelRect(normalize(l)));
      }
      let seeds = splitSeeds(strips, blocks, refined || []);
      // Lettering half off the white is free text on a panel's plain ground, not a balloon's:
      // leave it to the captions outside balloons, whose crop takes the whole block.
      const inside = (b) => strips.reduce((a, st) => a + area(inter(b, st)), 0);
      const own = blocks.reduce((best, b) => (!best || inside(b) > inside(best) ? b : best), null);
      // (A line of it running off the white, not just the block: a block can take in a word
      // outside the balloon, "Eh?" by its outline.)
      if (own && area(own) > 0) {
        const share = inside(own) / area(own);
        const straddling = (refined || []).some((l) => {
          if (!area(l) || !intersects(l, own)) return false;
          const part = inside(l) / area(l);
          return part >= 0.4 && part < 0.85;
        });
        // (One text only: a block over two joined balloons takes in the gap between them.)
        // (And every line of it starting on this white: a whole line off it is in a piece of the
        // same balloon that the mask broke away.)
        const detached = (refined || []).some((l) => area(l) > 0 && area(inter(l, own)) >= area(l) * 0.5 && inside(l) < area(l) * 0.1);
        // (A block mostly inside a bigger one is the same text: the detector can add one line's.)
        const mine = boxesInside(strips, blocks);
        const texts = mine.filter((b) => !mine.some((o) => o !== b && area(o) > area(b) && area(inter(o, b)) >= area(b) * 0.8));
        if (!seeds.length && share >= 0.3 && share < 0.8 && straddling && texts.length <= 1 && !detached) continue;
        // White halos round some letters of a caption outlined in white read as small balloons: a
        // region with under a third of its text block, and white smaller than half of it, is no
        // balloon (one holds its block, and is larger); the block is read as a caption.
        const white = strips.reduce((a, st) => a + area(st), 0);
        if (share < 0.3 && white < area(own) * 0.5) continue;
      }
      let captionCut = false;
      if (!seeds.length && pageLines && boxesInside(strips, blocks).length) {
        // Two caption-like boxes overlapping like steps: their shared rows come back joined.
        const b = strips.reduce((a, st) => union(a, st), null);
        const sx = W / raster.cols; const sy = H / raster.rows;
        const imageBox = R(b.x * sx, b.y * sy, b.w * sx, b.h * sy);
        const parts = splitCaptions(img, imageBox, pageLines, { pieces: true });
        if (parts.length === 2 && Array.isArray(parts[0])) {
          seeds = parts.map((g) => g.map((r) => raster.pixelRect(normalize(r))));
          captionCut = true;
        }
      }
      // Texts side by side whose rows came back joined: cut each group at the gutter between.
      if (!captionCut) {
        const groups = seeds.length ? seeds : [boxesInside(strips, refined || [])];
        const cut = groups.map((g) => raster.splitAtGutter(g));
        if (cut.some(Boolean)) {
          seeds = groups.flatMap((g, i) => cut[i] || [g]);
          captionCut = true;
        }
      }
      const seeded = seededSplit(strips, seeds, captionCut ? 0.04 : 0.12);
      const seededPieces = seeded.map((g) => {
        const layout = raster.textArea(label, g.strips, g.part, true);
        if (!layout) return null;
        // Lettering: lines touching this piece's seeds, cut at the piece's edge, so a row the line
        // detector joined across two captions gives each piece its own half.
        const own = (refined || []).filter((l) => g.blocks.some((b) => !isEmpty(inter(l, b))));
        // Only the strips across the line's own rows decide where it is cut; padding reaches into
        // the rows above and below, where the border can run elsewhere.
        // After a caption cut the seeds are this piece's lines, already cut at the gap between captions.
        // Each row also gives the reach of the OCR crop: the line inside the piece, up to a
        // letter past the strips, as lettering outlined in white can run onto dark ground.
        const reach = [];
        const rowHeight = own.map((l) => l.h).sort((a, b) => a - b)[own.length >> 1] || 0;
        const letters = captionCut ? g.blocks.map((r) => inter(R(r.x - 4, r.y - 4, r.w + 8, r.h + 8), g.part)).filter((r) => r.w >= 4 && r.h >= 4) : own.map((full) => {
          const l = trimToNeighbours(full, g, seeded);
          if (!l) return null;
          const core = g.strips.filter((st) => midY(st) >= l.y && midY(st) <= maxY(l)).map((st) => inter(integral(inset(l, -4, 0)), st)).filter((r) => !isEmpty(r));
          if (!core.length) return null;
          const x0 = Math.min(...core.map((r) => r.x)); const x1 = Math.max(...core.map(maxX));
          const box = inter(R(x0, l.y - 4, x1 - x0, l.h + 8), integral(inset(g.part, 0, 0)));
          if (box.w < 4 || box.h < 4) return null;
          // Only onto dark ground: past the strips on a white side lies the neighbour's text.
          const slack = l.w > l.h && l.h <= rowHeight * 1.6 ? l.h * 0.6 : 0;
          const dark = (a, b) => b - a >= 1 && raster.inkShare(R(a, l.y, b - a, l.h)) >= 0.5;
          const lower = Math.max(l.x, box.x - slack); const upper = Math.min(maxX(l), maxX(box) + slack);
          const from = dark(lower, box.x) ? lower : box.x; const to = dark(maxX(box), upper) ? upper : maxX(box);
          reach.push(union(inter(R(from, box.y, to - from, box.h), integral(inset(g.part, 0, 0))), box));
          return box;
        }).filter(Boolean);
        // Blocks away from this piece's lettering are other texts (a sound effect by the balloon),
        // with a little margin: the block detector's box can stop short of the glyphs.
        const others = [...(refined || []), ...blocks.filter((b) => !letters.some((l) => intersects(l, b))).map((b) => inset(b, -4, -4))];
        // Lines the detector missed count after a cut too: a cut piece's own seeds are only the lines read.
        const lettering = [...letters, ...missedLines(letters, g, raster, others)];
        const masks = lettering.length ? lettering : g.strips;
        // After a caption cut the OCR crop keeps only this piece's own lines: one rectangle around
        // them reaches into the neighbour's joined row.
        const ocrMasks = !lettering.length ? g.strips : captionCut ? lettering : [[...lettering, ...reach].reduce((a, r) => union(a, r), null)];
        return region(img, { area: raster.normalized(layout), masks: masks.map((m) => raster.normalized(m)), ocrMasks: ocrMasks.map((m) => raster.normalized(m)), fallbackMasks: g.strips.map((m) => raster.normalized(m)), usesPaperOverlay: true, limitsPaperToMasks: true });
      }).filter(Boolean);
      if (seededPieces.length && seededPieces.length === seeded.length) { found.push(...seededPieces); continue; }
      const sides = splitBubble(strips, blocks, refined || []);
      if (sides.length && !refined) refined = ((await detectLines?.(img)) || []).map((l) => raster.pixelRect(normalize(l)));
      const pieces = sides.map((part) => {
        const clipped = strips.map((s) => inter(s, part)).filter((r) => !isEmpty(r));
        const layout = raster.textArea(label, clipped, part);
        if (!layout) return null;
        const letters = lettering(part, blocks, refined || []);
        const masks = letters.length ? letters : clipped;
        const ocrMasks = letters.length ? [letters.reduce((a, r) => union(a, r), null)] : clipped;
        return region(img, { area: raster.normalized(layout), masks: masks.map((m) => raster.normalized(m)), ocrMasks: ocrMasks.map((m) => raster.normalized(m)), fallbackMasks: clipped.map((m) => raster.normalized(m)), usesPaperOverlay: true, limitsPaperToMasks: true });
      }).filter(Boolean);
      if (pieces.length && pieces.length === sides.length) { found.push(...pieces); continue; }
      const ar = raster.textArea(label, strips);
      if (!ar) continue;
      const b = region(img, { area: raster.normalized(ar), masks: strips.map((s) => raster.normalized(s)), usesPaperOverlay: true });
      if (b) found.push(b);
    }
  }
  const outside = nLines.filter((l) => !found.some((b) => b.masks.some((m) => intersects(m, l))));
  if (outside.length) {
    const raster = new WhiteRegions(img);
    const grouped = new Map();
    for (const l of outside) {
      const box = raster.pixelRect(l);
      if (box.w < 4 || box.h < 4) continue;
      const label = raster.regionAround(box);
      if (label == null) continue;
      if (!grouped.has(label)) grouped.set(label, []);
      grouped.get(label).push(box);
    }
    for (const [label, letters] of grouped) {
      const ar = raster.textArea(label);
      if (!ar) continue;
      const masks = letters.map((l) => raster.maskAround(l, label)).filter(Boolean).map((m) => raster.normalized(m));
      if (masks.length !== letters.length) continue;
      const b = region(img, { area: raster.normalized(roomNear(ar, letters)), masks });
      if (b) found.push(b);
    }
  }
  return found.sort((a, b) => midY(a.textArea) - midY(b.textArea));
}

function groupLines(lines) {
  const groups = [];
  for (const line of [...lines].sort((a, b) => a.y - b.y)) {
    let idx = -1;
    for (let i = groups.length - 1; i >= 0; i -= 1) {
      const prev = groups[i][groups[i].length - 1];
      const overlap = Math.min(maxX(prev), maxX(line)) - Math.max(prev.x, line.x);
      const gap = line.y - maxY(prev);
      const scale = Math.max(prev.h, line.h);
      if (overlap >= Math.min(prev.w, line.w) * 0.4 && Math.min(prev.h, line.h) >= scale * 0.35 && gap <= scale * 1.35) { idx = i; break; }
    }
    if (idx >= 0) groups[idx].push(line); else groups.push([line]);
  }
  return groups;
}

function narrationRegion(img, lines) {
  const W = img.width; const H = img.height;
  const bounds = lines.reduce((a, r) => union(a, r), null);
  const lineHeight = Math.max(...lines.map((l) => l.h));
  const heading = lines.length === 1;
  if (heading) { if (bounds.w < Math.max(W * 0.075, bounds.h * 5) || bounds.h < H * 0.009) return null; }
  else if (bounds.h > H * 0.45 || bounds.w < lineHeight * 2) return null;
  const ar = inter(integral(inset(bounds, -lineHeight * 0.24, -lineHeight * (heading ? 0.22 : 0.9))), R(0, 0, W, H));
  const raw = cropBGRA(img, ar);
  const clean = heading ? null : isolateInk(raw, lineHeight);
  const n = R(ar.x / W, ar.y / H, ar.w / W, ar.h / H);
  return { crop: preparedOCRImage(clean || raw), fallbackCrop: clean ? preparedOCRImage(raw) : null, textArea: n, masks: [n], kind: heading ? 'heading' : 'narration' };
}

// Two caption boxes that touch or overlap like steps: each one's text is centred in its own box, and
// the line detector joins the rows they share into one long line ("ACCORDING TO THE COMING OVER TO").
// The rows that belong to one caption only show where the border runs; each joined row is cut at its
// word gap nearest that border. Anything less clear-cut keeps the block whole.
function inkGaps(img, line) {
  const r = inter(integral(line), R(0, 0, img.width, img.height));
  const gaps = [];
  let start = -1;
  for (let x = r.x; x <= maxX(r); x += 1) {
    let ink = false;
    if (x < maxX(r)) {
      for (let y = r.y; y < maxY(r) && !ink; y += 1) {
        const i = (y * img.width + x) * 4;
        ink = img.data[i] * 0.114 + img.data[i + 1] * 0.587 + img.data[i + 2] * 0.299 < 110;
      }
    }
    if (!ink && x < maxX(r)) { if (start < 0) start = x; } else if (start >= 0) { gaps.push({ start, end: x }); start = -1; }
  }
  return gaps.filter((g) => g.start > r.x && g.end < maxX(r));
}

function splitCaptions(img, block, pageLines, { pieces = false } = {}) {
  const grown = inset(block, -block.h * 0.1, -block.h * 0.1);
  const lines = pageLines.filter((l) => containsPt(grown, midX(l), midY(l)));
  if (lines.length < 4) return [block];
  const widest = Math.max(...lines.map((l) => l.w));
  const joined = lines.filter((l) => l.w >= widest * 0.8);
  const single = lines.filter((l) => l.w < widest * 0.8);
  if (!joined.length || single.length < 2) return [block];
  const span = joined.reduce((a, l) => union(a, l), null);
  const left = single.filter((l) => midX(l) < midX(span));
  const right = single.filter((l) => midX(l) >= midX(span));
  if (!left.length || !right.length) return [block];
  const leftEdge = Math.max(...left.map(maxX));
  const rightEdge = Math.min(...right.map((l) => l.x));
  if (leftEdge - rightEdge > span.w * 0.15) return [block];
  const border = (leftEdge + rightEdge) / 2;
  const leftParts = [...left];
  const rightParts = [...right];
  for (const line of joined) {
    const gap = inkGaps(img, line)
      .filter((g) => g.end - g.start >= line.h * 0.25 && Math.abs((g.start + g.end) / 2 - border) <= span.w * 0.2)
      .sort((a, b) => Math.abs((a.start + a.end) / 2 - border) - Math.abs((b.start + b.end) / 2 - border))[0];
    if (!gap) return [block];
    leftParts.push(R(line.x, line.y, gap.start - line.x, line.h));
    rightParts.push(R(gap.end, line.y, maxX(line) - gap.end, line.h));
  }
  const page = R(0, 0, img.width, img.height);
  const halves = [leftParts, rightParts].map((parts) => inter(integral(parts.reduce((a, l) => union(a, l), null)), page));
  // Two captions' text barely overlaps; halves that do were not two captions.
  if (area(inter(halves[0], halves[1])) > Math.min(area(halves[0]), area(halves[1])) * 0.1) return [block];
  // Each caption's lines stand in one column (centred, or flush left or right); text stepping
  // across in a diagonal is one jagged balloon's ("EVERY-THING ELSE / IS NOTHING / LIKE YOU!").
  const column = (parts) => {
    if (parts.length < 2) return true;
    const widest = Math.max(...parts.map((l) => l.w));
    const spread = (v) => Math.max(...v) - Math.min(...v);
    return Math.min(spread(parts.map((l) => l.x)), spread(parts.map(midX)), spread(parts.map(maxX))) <= widest * 0.35;
  };
  if (!column(leftParts) || !column(rightParts)) return [block];
  // pieces: the line pieces of each caption, to seed a split along the cut itself.
  return pieces ? [leftParts, rightParts] : halves;
}

// One block over the text of two or more balloons (or boxes) offset side by side or staggered,
// outside any detected bubble: the block of each text column, or the block itself.
function splitColumns(block, pageLines) {
  const lines = pageLines.filter((l) => area(inter(l, block)) >= area(l) * 0.6);
  if (lines.length < 2) return [block];
  const all = lines.map((l) => l.h).sort((a, b) => a - b);
  const rows = lines.filter((l) => l.h <= all[all.length >> 1] * 1.6);
  const seeds = rows.length < 2 ? [] : lineSeeds(rows);
  if (seeds.length < 2) return [block];
  return seeds.map((g) => {
    const box = g.reduce((a, l) => union(a, l), null);
    const pad = Math.min(...g.map((l) => l.h)) * 0.3;
    return inter(inset(box, -pad, -pad), block);
  });
}

// MangaTextDetector.regions
async function regions(img, { detectLines: findLines } = {}) {
  const { comic: c, bubble: b } = await models();
  const W = img.width; const H = img.height;
  const page = R(0, 0, W, H);
  const norm = (r) => R(r.x / W, r.y / H, r.w / W, r.h / H);
  // The page's line scan is shared by the bubbles and the captions outside them: run it once.
  // (The scans are not run side by side: each model already uses every core.)
  let pageScan = null;
  const detectLines = findLines && ((image) => {
    if (image !== img) return findLines(image);
    pageScan ??= Promise.resolve(findLines(img)).catch(() => []);
    return pageScan;
  });
  const mask = await bubbleMask(b, img).catch(() => null);
  const blocks = await comicBlocks(c, img).catch(() => []);
  if (blocks.length) {
    const found = await bubbles(img, mask, blocks, { splitConnected: true, detectLines });
    let pageLines = null;
    const outsideBlocks = [];
    for (const block of blocks) {
      const ar = norm(block);
      // A block mostly on a bubble's lettering is that bubble's text; so is one wrapping the whole
      // lettering of a bubble (a whole-page scan can add a block around two neighbouring balloons).
      const lettering = (bb) => bb.masks.reduce((a, m) => a + area(inter(m, ar)), 0);
      const inside = found.map(lettering);
      if (inside.reduce((a, b2) => a + b2, 0) >= area(ar) * 0.4 || inside.some((l) => l >= area(ar) * 0.4)) continue;
      // Round two or more balloons' whole lettering, a block is theirs; round one, only if that lettering
      // is a good part of it: a letter or two that a piece of white panel ground read as a balloon round
      // does not make a caption beside it that balloon's text.
      const wrapped = found.filter((bb, k) => inside[k] >= bb.masks.reduce((a, m) => a + area(m), 0) * 0.6);
      if (wrapped.length >= 2 || wrapped.some((bb) => lettering(bb) >= area(ar) * 0.2)) continue;
      // Two caption boxes side by side (overlapping like steps) can come back as one block.
      if (block.w > block.h * 0.6 && block.w * block.h > W * H * 0.01) {
        if (!pageLines) pageLines = ((await detectLines?.(img)) || []).filter((l) => l.h >= 8);
        const captions = splitCaptions(img, block, pageLines);
        outsideBlocks.push(...(captions.length > 1 ? captions : splitColumns(block, pageLines)));
      } else outsideBlocks.push(block);
    }
    // One block inside another would read the same words twice (the block detector can return
    // both): keep the tighter one when the wider adds nothing but art beside a narrow box, the
    // wider one when it holds more of the text.
    const scan = pageLines || ((await detectLines?.(img)) || []).filter((l) => l.h >= 8);
    const addsText = (outer, inner) => {
      const grown = inset(inner, -inner.h * 0.1, -inner.h * 0.1);
      return scan.some((l) => containsPt(outer, midX(l), midY(l)) && !containsPt(grown, midX(l), midY(l)));
    };
    const kept = outsideBlocks.filter((block) => !outsideBlocks.some((other) => {
      if (other === block) return false;
      if (area(other) < area(block) && area(inter(other, block)) >= area(other) * 0.85) return !addsText(block, other);
      if (area(other) > area(block) && area(inter(other, block)) >= area(block) * 0.85) return addsText(other, block);
      return false;
    }));
    const outside = kept.map((block) => {
      const ar = norm(block);
      const margin = Math.min(block.w, block.h) * 0.13;
      const bounds = inter(integral(inset(block, -margin, -margin)), page);
      const raw = cropBGRA(img, bounds);
      const clean = isolateInk(raw, Math.min(block.w, block.h) * 0.25);
      const layout = norm(bounds);
      return { crop: preparedOCRImage(raw), fallbackCrop: clean ? preparedOCRImage(clean) : null, textArea: layout, masks: [layout], kind: midY(ar) > 0.93 ? 'heading' : 'narration' };
    }).filter(Boolean);
    // Lines of text the block detector missed (a caption outlined in white on screentone): two or
    // more lines in a group that no balloon or caption takes in are read as a caption of their own.
    // Such a "balloon" inside a caption the page keeps reads only a piece of the caption's words.
    const balloons = found.filter((bb) => {
      const letters = bb.masks.reduce((a, m) => a + area(m), 0);
      return !outside.some((c) => {
        const inside = bb.masks.reduce((a, m) => a + area(inter(m, c.textArea)), 0);
        return letters > 0 && inside >= letters * 0.8 && inside < area(c.textArea) * 0.2;
      });
    });
    const taken = [...balloons, ...outside].flatMap((r) => [...r.masks, r.textArea]);
    const scanned = ((await detectLines?.(img)) || []).filter((l) => l.h >= 8);
    const missed = scanned.filter((l) => !taken.some((m) => intersects(m, norm(l))));
    const recovered = groupLines(missed).filter((g) => g.length >= 2).map((g) => narrationRegion(img, g)).filter(Boolean);
    return [...balloons, ...[...outside, ...recovered].sort((a, b2) => midY(a.textArea) - midY(b2.textArea))];
  }
  const lines = (await detectLines?.(img)) || [];
  // No blocks (lettering small for the page): the lines, grouped into texts, stand in for them, so
  // joined balloons still split (single lines would split a balloon between its own lines).
  const texts = groupLines(lines).map((g) => g.reduce((a, r) => union(a, r), null));
  const found = await bubbles(img, mask, texts, { splitConnected: texts.length > 0, detectLines });
  const outsideLines = lines.filter((l) => !found.some((bb) => bb.masks.some((m) => intersects(m, norm(l)))));
  return [...found, ...groupLines(outsideLines).map((g) => narrationRegion(img, g)).filter(Boolean)];
}

// ------------------------------------------------------------------ eraser (MangaTextEraser)
function percentile(values, f) {
  if (!values.length) return 255;
  const s = Uint8Array.from(values).sort();
  return s[Math.min(s.length - 1, Math.floor((s.length - 1) * f))];
}

function dilate(mask, w, h, radius) {
  const hz = new Uint8Array(mask.length);
  for (let y = 0; y < h; y += 1) {
    let last = -1e9; const row = y * w;
    for (let x = 0; x < w; x += 1) { if (mask[row + x]) last = x; if (x - last <= radius) hz[row + x] = 1; }
    last = 1e9;
    for (let x = w - 1; x >= 0; x -= 1) { if (mask[row + x]) last = x; if (last - x <= radius) hz[row + x] = 1; }
  }
  const out = new Uint8Array(mask.length);
  for (let x = 0; x < w; x += 1) {
    let last = -1e9;
    for (let y = 0; y < h; y += 1) { if (hz[y * w + x]) last = y; if (y - last <= radius) out[y * w + x] = 1; }
    last = 1e9;
    for (let y = h - 1; y >= 0; y -= 1) { if (hz[y * w + x]) last = y; if (last - y <= radius) out[y * w + x] = 1; }
  }
  return out;
}

function pyramidFill(rgb, w, h, fill, source) {
  let hasFill = false; let hasSrc = false;
  for (let i = 0; i < w * h; i += 1) { if (fill[i]) hasFill = true; if (source[i]) hasSrc = true; }
  if (!hasFill || !hasSrc) return;
  const base = { w, h, color: new Float32Array(w * h * 3), weight: new Float32Array(w * h) };
  for (let i = 0; i < w * h; i += 1) if (source[i] && !fill[i]) { base.weight[i] = 1; for (let c = 0; c < 3; c += 1) base.color[i * 3 + c] = rgb[i * 3 + c]; }
  const levels = [base];
  for (;;) {
    const last = levels[levels.length - 1];
    if (last.w <= 1 && last.h <= 1) break;
    const nw = (last.w + 1) >> 1; const nh = (last.h + 1) >> 1;
    const next = { w: nw, h: nh, color: new Float32Array(nw * nh * 3), weight: new Float32Array(nw * nh) };
    for (let y = 0; y < last.h; y += 1) {
      for (let x = 0; x < last.w; x += 1) {
        const from = y * last.w + x; const wt = last.weight[from];
        if (wt <= 0) continue;
        const to = (y >> 1) * nw + (x >> 1);
        next.weight[to] += wt;
        for (let c = 0; c < 3; c += 1) next.color[to * 3 + c] += last.color[from * 3 + c] * wt;
      }
    }
    for (let i = 0; i < nw * nh; i += 1) if (next.weight[i] > 0) { for (let c = 0; c < 3; c += 1) next.color[i * 3 + c] /= next.weight[i]; next.weight[i] = Math.min(1, next.weight[i]); }
    levels.push(next);
  }
  for (let d = levels.length - 2; d >= 0; d -= 1) {
    const coarse = levels[d + 1]; const lv = levels[d];
    for (let y = 0; y < lv.h; y += 1) {
      for (let x = 0; x < lv.w; x += 1) {
        const i = y * lv.w + x; const wt = lv.weight[i];
        if (wt >= 1) continue;
        const p = (y >> 1) * coarse.w + (x >> 1);
        for (let c = 0; c < 3; c += 1) lv.color[i * 3 + c] = lv.color[i * 3 + c] * wt + coarse.color[p * 3 + c] * (1 - wt);
        lv.weight[i] = 1;
      }
    }
  }
  const filled = levels[0];
  for (let i = 0; i < w * h; i += 1) if (fill[i]) for (let c = 0; c < 3; c += 1) rgb[i * 3 + c] = Math.max(0, Math.min(255, Math.round(filled.color[i * 3 + c])));
}

function shapeOf(inside, w, h) {
  let minX = w; let minY = h; let mx = -1; let my = -1;
  for (let y = 0; y < h; y += 1) for (let x = 0; x < w; x += 1) if (inside[y * w + x]) { if (x < minX) minX = x; if (x > mx) mx = x; if (y < minY) minY = y; if (y > my) my = y; }
  if (mx - minX < 8 || my - minY < 8) return null;
  const boxW = mx - minX + 1; const cx = (minX + mx) >> 1; const bands = 20; const rows = [];
  for (let band = 0; band < bands; band += 1) {
    const top = minY + Math.floor(((my - minY + 1) * band) / bands);
    const bottom = Math.max(top + 1, minY + Math.floor(((my - minY + 1) * (band + 1)) / bands));
    let left = minX; let right = mx;
    for (let y = top; y < bottom; y += 1) {
      const row = y * w;
      if (!inside[row + cx]) { left = right; break; }
      let s = cx; let e = cx;
      while (s > minX && inside[row + s - 1]) s -= 1;
      while (e < mx && inside[row + e + 1]) e += 1;
      left = Math.max(left, s); right = Math.min(right, e);
    }
    const ins = boxW * 0.06;
    rows.push(right - left - ins * 2 > 0 ? [(left + ins - minX) / boxW, (right - ins - minX) / boxW] : [0.5, 0.5]);
  }
  return { area: R(minX, minY, boxW, my - minY + 1), rows };
}

// Returns { patch: { bgra, width, height } | null, patchArea, shape } in page-normalised units.
// Small marks just beside a line, wholly on paper (the last dot of a "…" the line detector left
// out): given to the inside so they are covered too. Anything running on past that reach or
// touching anything but the balloon's paper, like the outline, is left alone.
function strayMarks(inside, paperArea, gray, w, h, paper, lines) {
  const zone = new Uint8Array(w * h);
  for (const l of lines) {
    const r = inter(integral(R(l.x - l.h * 0.6, l.y, l.w + l.h * 1.2, l.h)), R(0, 0, w, h));
    for (let y = r.y; y < maxY(r); y += 1) for (let x = r.x; x < maxX(r); x += 1) zone[y * w + x] = 1;
  }
  const dark = (i) => gray[i] < paper - 28;
  const seen = new Uint8Array(w * h);
  const cap = Math.max(16, ...lines.map((l) => l.h * l.h * 0.25));
  for (let start = 0; start < w * h; start += 1) {
    if (!zone[start] || inside[start] || seen[start] || !dark(start)) continue;
    const comp = [start]; seen[start] = 1;
    let escapes = false;
    for (let qi = 0; qi < comp.length && !escapes; qi += 1) {
      const p = comp[qi]; const x = p % w; const y = (p / w) | 0;
      for (const [nx, ny] of [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]]) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) { escapes = true; break; }
        const q = ny * w + nx;
        if (seen[q]) continue;
        // Wholly on the balloon's paper: a fragment of the outline has the page on one side.
        if (!dark(q)) { if (!paperArea[q]) { escapes = true; break; } continue; }
        if (!zone[q] && !inside[q]) { escapes = true; break; }
        seen[q] = 1; comp.push(q);
      }
      if (comp.length > cap) escapes = true;
    }
    if (escapes) continue;
    // A dot is round and well under a letter's height; a sliver of a thin outline is long.
    let x0 = w; let y0 = h; let x1 = -1; let y1 = -1;
    for (const p of comp) { const x = p % w; const y = (p / w) | 0; x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y); }
    const cw = x1 - x0 + 1; const ch = y1 - y0 + 1;
    const lineH = Math.max(...lines.filter((l) => x0 >= l.x - l.h && x1 <= maxX(l) + l.h && y0 >= l.y - 2 && y1 <= maxY(l) + 2).map((l) => l.h), 0);
    if (!lineH || Math.max(cw, ch) > lineH * 0.4 || Math.max(cw, ch) > Math.min(cw, ch) * 2) continue;
    // Specks (screentone, a jagged outline's anti-aliasing) are a pixel or two; a printed dot is not.
    if (Math.min(cw, ch) < Math.max(3, lineH * 0.1)) continue;
    // A printed dot stands alone on clean paper: a ring 2-3 px out is white (or lettering already
    // covered). The tip of an outline or a screentone dot has more strokes or dots right beside it.
    let clean = true;
    for (let y = y0 - 3; y <= y1 + 3 && clean; y += 1) {
      for (let x = x0 - 3; x <= x1 + 3; x += 1) {
        if (x >= x0 - 1 && x <= x1 + 1 && y >= y0 - 1 && y <= y1 + 1) continue;
        if (x < 0 || y < 0 || x >= w || y >= h || (gray[y * w + x] < paper - 20 && !inside[y * w + x])) { clean = false; break; }
      }
    }
    if (!clean) continue;
    for (const p of comp) {
      const x = p % w; const y = (p / w) | 0;
      for (let dy = -3; dy <= 3; dy += 1) for (let dx = -3; dx <= 3; dx += 1) {
        const nx = x + dx; const ny = y + dy;
        if (nx >= 0 && ny >= 0 && nx < w && ny < h) inside[ny * w + nx] = 1;
      }
    }
  }
}

function erasure(reg, img) {
  if (!reg.usesPaperOverlay) return null;
  const W = img.width; const H = img.height;
  const px = (r) => R(r.x * W, r.y * H, r.w * W, r.h * H);
  const selection = px(reg.masks.reduce((a, m) => union(a, m), reg.textArea));
  const margin = Math.max(selection.w, selection.h) * 0.2 + 4;
  const bounds = inter(integral(inset(selection, -margin, -margin)), R(0, 0, W, H));
  if (bounds.w < 8 || bounds.h < 8) return null;
  const canvas = cropBGRA(img, bounds);
  const w = canvas.width; const h = canvas.height; const n = w * h;
  const gray = new Uint8Array(n);
  const rgb = new Uint8Array(n * 3);
  for (let i = 0; i < n; i += 1) {
    const b = canvas.data[i * 4]; const g = canvas.data[i * 4 + 1]; const r = canvas.data[i * 4 + 2];
    rgb[i * 3] = r; rgb[i * 3 + 1] = g; rgb[i * 3 + 2] = b;
    gray[i] = ((r * 299 + g * 587 + b * 114) / 1000) | 0;
  }
  const seeds = [];
  for (const m of reg.masks) {
    const r = inter(integral(R(px(m).x - bounds.x, px(m).y - bounds.y, px(m).w, px(m).h)), R(0, 0, w, h));
    for (let y = r.y; y < maxY(r); y += 1) for (let x = r.x; x < maxX(r); x += 1) seeds.push(y * w + x);
  }
  if (seeds.length < 16) return null;
  const paper = percentile(seeds.map((i) => gray[i]), 0.9);
  if (paper < 150) return null;
  const light = new Uint8Array(n);
  for (let i = 0; i < n; i += 1) light[i] = gray[i] >= paper - 45 ? 1 : 0;
  const paperArea = new Uint8Array(n);
  // Start the flood from seeds pulled a few pixels inward: the segmentation mask can reach over
  // the outline, and a start point outside it would leak into the page.
  const seedMask = new Uint8Array(n);
  for (const p of seeds) seedMask[p] = 1;
  const shrink = Math.max(4, Math.round(Math.min(w, h) * 0.015));
  const outsideSeeds = dilate(seedMask.map((v) => (v ? 0 : 1)), w, h, shrink);
  let queue = seeds.filter((i) => light[i] && !outsideSeeds[i]);
  if (queue.length < 16) queue = seeds.filter((i) => light[i]);
  for (const p of queue) paperArea[p] = 1;
  let leaks = false;
  for (let qi = 0; qi < queue.length; qi += 1) {
    const p = queue[qi]; const x = p % w; const y = (p / w) | 0;
    if (x === 0 || y === 0 || x === w - 1 || y === h - 1) leaks = true;
    for (const [nx, ny] of [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]]) {
      if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
      const q = ny * w + nx;
      if (light[q] && !paperArea[q]) { paperArea[q] = 1; queue.push(q); }
    }
  }
  let inside = new Uint8Array(n);
  const limits = leaks || reg.limitsPaperToMasks;
  if (limits) {
    for (const p of seeds) inside[p] = 1;
    strayMarks(inside, paperArea, gray, w, h, paper, reg.masks.map((m) => R(px(m).x - bounds.x, px(m).y - bounds.y, px(m).w, px(m).h)));
  } else {
    const outside = new Uint8Array(n);
    const border = [];
    for (let x = 0; x < w; x += 1) border.push(x, (h - 1) * w + x);
    for (let y = 0; y < h; y += 1) border.push(y * w, y * w + w - 1);
    const q = border.filter((p) => !paperArea[p]);
    for (const p of q) outside[p] = 1;
    for (let qi = 0; qi < q.length; qi += 1) {
      const p = q[qi]; const x = p % w; const y = (p / w) | 0;
      for (const [nx, ny] of [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]]) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        const nq = ny * w + nx;
        if (!paperArea[nq] && !outside[nq]) { outside[nq] = 1; q.push(nq); }
      }
    }
    inside = outside.map((v) => (v ? 0 : 1));
  }
  const letters = new Uint8Array(n);
  for (let i = 0; i < n; i += 1) letters[i] = inside[i] && gray[i] < paper - 28 ? 1 : 0;
  const fill = dilate(letters, w, h, 2).map((v, i) => (v && inside[i] ? 1 : 0));
  const source = new Uint8Array(n);
  for (let i = 0; i < n; i += 1) source[i] = inside[i] && !fill[i] && paperArea[i] ? 1 : 0;
  pyramidFill(rgb, w, h, fill, source);
  const outline = limits ? null : shapeOf(inside, w, h);
  const normalize = (r) => R((r.x + bounds.x) / W, (r.y + bounds.y) / H, r.w / W, r.h / H);
  let minX = w; let minY = h; let mx = -1; let my = -1;
  for (let i = 0; i < n; i += 1) if (fill[i]) { const x = i % w; const y = (i / w) | 0; if (x < minX) minX = x; if (x > mx) mx = x; if (y < minY) minY = y; if (y > my) my = y; }
  const shape = outline ? { area: normalize(outline.area), rows: outline.rows } : null;
  if (mx < minX) return { patch: null, patchArea: R(0, 0, 0, 0), shape };
  const pw = mx - minX + 1; const ph = my - minY + 1;
  const patch = new Uint8Array(pw * ph * 4);
  for (let y = 0; y < ph; y += 1) {
    for (let x = 0; x < pw; x += 1) {
      const from = (y + minY) * w + x + minX;
      if (!fill[from]) continue;
      const to = (y * pw + x) * 4;
      patch[to] = rgb[from * 3 + 2]; patch[to + 1] = rgb[from * 3 + 1]; patch[to + 2] = rgb[from * 3]; patch[to + 3] = 255;
    }
  }
  return { patch: { bgra: patch, width: pw, height: ph }, patchArea: normalize(R(minX, minY, pw, ph)), shape };
}

module.exports = { splitCaptions, bubbles, setModelDir, regions, erasure, release, comicBlocks, bubbleMask, models, toHalf, fromHalf };
