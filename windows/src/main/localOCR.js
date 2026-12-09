// On-device OCR, "通用模式" of the Mac app: PP-OCRv6 small recognition with ONNX Runtime.
// The Mac app finds text lines with Apple Vision; Windows has no Vision, so lines come from the
// PP-OCRv5 mobile detection model (DB). Recognition matches LocalOCREngine.swift: height 48,
// BGR normalised to [-1, 1], padded to ≥ 320 px, CTC decode with inference.yml's character_dict.
const fs = require('fs');
const path = require('path');

let ort = null;
let detSession = null;
let recSession = null;
let characters = null;
let modelDir = null;

function setModelDir(dir) { modelDir = dir; }

function runtime() {
  if (!ort) ort = require('./ort').load();
  return ort;
}

async function sessions() {
  const o = runtime();
  const opts = { executionProviders: ['cpu'], graphOptimizationLevel: 'all', logSeverityLevel: 3, enableCpuMemArena: false };
  // Sessions are kept as promises: concurrent first calls (several manga bubbles at once) share
  // one load instead of each creating a session and leaking all but one.
  if (!detSession) detSession = o.InferenceSession.create(path.join(modelDir, 'det.onnx'), opts).catch((e) => { detSession = null; throw e; });
  if (!recSession) recSession = o.InferenceSession.create(path.join(modelDir, 'rec.onnx'), opts).catch((e) => { recSession = null; throw e; });
  if (!characters) characters = parseCharacterDict(fs.readFileSync(path.join(modelDir, 'rec.yml'), 'utf8'));
  const [det, rec] = await Promise.all([detSession, recSession]);
  return { det, rec };
}

// Releases the sessions (about 60 MB) after a while without use, like the Mac app reclaims memory.
let idleTimer = null;
function touch() {
  clearTimeout(idleTimer);
  idleTimer = setTimeout(async () => {
    const d = detSession; const r = recSession; const m = mangaSession;
    detSession = null; recSession = null; mangaSession = null;
    for (const pending of [d, r, m]) {
      try { await (await pending)?.release?.(); } catch {}
    }
  }, 3 * 60 * 1000);
}

function yamlScalar(raw) {
  if (raw.length >= 2 && raw[0] === "'" && raw[raw.length - 1] === "'") return raw.slice(1, -1).replace(/''/g, "'");
  if (raw.length >= 2 && raw[0] === '"' && raw[raw.length - 1] === '"') { try { return JSON.parse(raw); } catch { return raw.slice(1, -1); } }
  return raw;
}

// `PostProcess.character_dict` from inference.yml (same parser as the Mac app).
function parseCharacterDict(text) {
  const out = [];
  let inDict = false;
  for (const line of text.split('\n')) {
    if (!inDict) { inDict = line.trim() === 'character_dict:'; continue; }
    if (!line.startsWith('  - ')) break;
    out.push(yamlScalar(line.slice(4)));
  }
  if (!out.length) throw new Error('inference.yml has no character_dict');
  return out;
}

// ------------------------------------------------------------------ image helpers (BGRA buffers)
// img: { data: Buffer|Uint8Array (BGRA), width, height }

function crop(img, x, y, w, h) {
  x = Math.max(0, Math.floor(x)); y = Math.max(0, Math.floor(y));
  w = Math.min(img.width - x, Math.ceil(w)); h = Math.min(img.height - y, Math.ceil(h));
  const data = new Uint8Array(w * h * 4);
  for (let row = 0; row < h; row += 1) {
    const src = ((y + row) * img.width + x) * 4;
    data.set(img.data.subarray(src, src + w * 4), row * w * 4);
  }
  return { data, width: w, height: h };
}

// 90° counter-clockwise, so top-to-bottom (vertical) text reads left to right.
function rotateCCW(img) {
  const { width: w, height: h } = img;
  const data = new Uint8Array(w * h * 4);
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const src = (y * w + x) * 4;
      const nx = y; const ny = w - 1 - x;
      const dst = (ny * h + nx) * 4;
      data[dst] = img.data[src]; data[dst + 1] = img.data[src + 1]; data[dst + 2] = img.data[src + 2]; data[dst + 3] = 255;
    }
  }
  return { data, width: h, height: w };
}

// Bilinear resample; with an area pre-average when shrinking a lot, so thin strokes survive.
function resize(img, nw, nh) {
  const { width: w, height: h, data } = img;
  const out = new Uint8Array(nw * nh * 4);
  const sx = w / nw; const sy = h / nh;
  if (sx > 2 || sy > 2) {
    for (let y = 0; y < nh; y += 1) {
      const y0 = Math.floor(y * sy); const y1 = Math.max(y0 + 1, Math.floor((y + 1) * sy));
      for (let x = 0; x < nw; x += 1) {
        const x0 = Math.floor(x * sx); const x1 = Math.max(x0 + 1, Math.floor((x + 1) * sx));
        let b = 0; let g = 0; let r = 0; let n = 0;
        for (let yy = y0; yy < Math.min(y1, h); yy += 1) {
          for (let xx = x0; xx < Math.min(x1, w); xx += 1) { const i = (yy * w + xx) * 4; b += data[i]; g += data[i + 1]; r += data[i + 2]; n += 1; }
        }
        const o = (y * nw + x) * 4;
        out[o] = b / n; out[o + 1] = g / n; out[o + 2] = r / n; out[o + 3] = 255;
      }
    }
    return { data: out, width: nw, height: nh };
  }
  for (let y = 0; y < nh; y += 1) {
    const fy = Math.min(h - 1, Math.max(0, (y + 0.5) * sy - 0.5));
    const y0 = Math.floor(fy); const y1 = Math.min(h - 1, y0 + 1); const wy = fy - y0;
    for (let x = 0; x < nw; x += 1) {
      const fx = Math.min(w - 1, Math.max(0, (x + 0.5) * sx - 0.5));
      const x0 = Math.floor(fx); const x1 = Math.min(w - 1, x0 + 1); const wx = fx - x0;
      const o = (y * nw + x) * 4;
      for (let c = 0; c < 3; c += 1) {
        const a = data[(y0 * w + x0) * 4 + c] * (1 - wx) + data[(y0 * w + x1) * 4 + c] * wx;
        const b = data[(y1 * w + x0) * 4 + c] * (1 - wx) + data[(y1 * w + x1) * 4 + c] * wx;
        out[o + c] = a * (1 - wy) + b * wy;
      }
      out[o + 3] = 255;
    }
  }
  return { data: out, width: nw, height: nh };
}

// Median colour of the outer pixels, used to pad small images before detection.
function borderColor(img) {
  const ch = [[], [], []];
  const add = (x, y) => { const i = (y * img.width + x) * 4; ch[0].push(img.data[i]); ch[1].push(img.data[i + 1]); ch[2].push(img.data[i + 2]); };
  for (let x = 0; x < img.width; x += 1) { add(x, 0); add(x, img.height - 1); }
  for (let y = 0; y < img.height; y += 1) { add(0, y); add(img.width - 1, y); }
  return ch.map((v) => { v.sort((a, b) => a - b); return v[v.length >> 1] || 255; });
}

function pad(img, p) {
  const [b, g, r] = borderColor(img);
  const w = img.width + p * 2; const h = img.height + p * 2;
  const data = new Uint8Array(w * h * 4);
  for (let i = 0; i < w * h; i += 1) { data[i * 4] = b; data[i * 4 + 1] = g; data[i * 4 + 2] = r; data[i * 4 + 3] = 255; }
  for (let y = 0; y < img.height; y += 1) data.set(img.data.subarray(y * img.width * 4, (y + 1) * img.width * 4), ((y + p) * w + p) * 4);
  return { data, width: w, height: h };
}

// ------------------------------------------------------------------ detection (DB)
// Whole pages are scanned near native size (small images still enlarged to 960 px): shrunk to
// 960 px, the lettering of a 2000 px page is too small and whole lines go missing.
const PAGE_LONG_SIDE = 2000;
const DET = { longSide: 960, thresh: 0.3, boxThresh: 0.6, unclip: 1.5, mean: [0.485, 0.456, 0.406], std: [0.229, 0.224, 0.225] };

async function detect(det, img, ratio = DET.longSide / Math.max(img.width, img.height)) {
  const o = runtime();
  const rw = Math.max(32, Math.round((img.width * ratio) / 32) * 32);
  const rh = Math.max(32, Math.round((img.height * ratio) / 32) * 32);
  const small = resize(img, rw, rh);
  const plane = rw * rh;
  const input = new Float32Array(plane * 3);
  // BGR order with ImageNet mean/std applied per channel in that order, as PaddleOCR does.
  for (let i = 0; i < plane; i += 1) {
    for (let c = 0; c < 3; c += 1) input[c * plane + i] = (small.data[i * 4 + c] / 255 - DET.mean[c]) / DET.std[c];
  }
  const feeds = { [det.inputNames[0]]: new o.Tensor('float32', input, [1, 3, rh, rw]) };
  const out = (await det.run(feeds))[det.outputNames[0]];
  const [, , oh, ow] = out.dims;
  const prob = out.data;
  const seen = new Uint8Array(oh * ow);
  const boxes = [];
  const stack = new Int32Array(oh * ow);
  for (let start = 0; start < oh * ow; start += 1) {
    if (seen[start] || prob[start] <= DET.thresh) continue;
    let top = 0; let minX = ow; let minY = oh; let maxX = 0; let maxY = 0; let sum = 0; let count = 0;
    stack[top++] = start; seen[start] = 1;
    while (top) {
      const p = stack[--top];
      const x = p % ow; const y = (p / ow) | 0;
      sum += prob[p]; count += 1;
      if (x < minX) minX = x; if (x > maxX) maxX = x; if (y < minY) minY = y; if (y > maxY) maxY = y;
      const nb = [p - 1, p + 1, p - ow, p + ow];
      if (x === 0) nb[0] = -1; if (x === ow - 1) nb[1] = -1;
      for (const q of nb) if (q >= 0 && q < oh * ow && !seen[q] && prob[q] > DET.thresh) { seen[q] = 1; stack[top++] = q; }
    }
    const w = maxX - minX + 1; const h = maxY - minY + 1;
    if (Math.min(w, h) < 3 || sum / count < DET.boxThresh) continue;
    // Unclip: grow the shrunk text kernel back by area * ratio / perimeter.
    const d = (w * h * DET.unclip) / (2 * (w + h));
    const sxr = img.width / ow; const syr = img.height / oh;
    const x1 = Math.max(0, (minX - d) * sxr); const y1 = Math.max(0, (minY - d) * syr);
    const x2 = Math.min(img.width, (maxX + 1 + d) * sxr); const y2 = Math.min(img.height, (maxY + 1 + d) * syr);
    boxes.push({ x: x1, y: y1, w: x2 - x1, h: y2 - y1 });
  }
  return boxes;
}

// The detector can split a line at spaces or punctuation; merge pieces of the same line (Mac rule).
function mergeLines(boxes) {
  // A lone narrow glyph ("I", "A") set apart from the rest of its line is taller than wide, but no
  // taller than the line beside it on its row: a word of that line, not a vertical column (read
  // turned, it came out as noise and was dropped).
  const flat = boxes.filter((l) => l.h <= l.w * 1.5);
  // ...or alone on its row ("I" / "DIDN'T"), but the height of the lines around it.
  const flatHeights = flat.map((l) => l.h).sort((a, b) => a - b);
  const lineHeight = flatHeights.length >= 2 ? flatHeights[flatHeights.length >> 1] : 0;
  const glyph = (b) => (lineHeight > 0 && b.h <= lineHeight * 1.4 && b.h >= lineHeight * 0.6) || flat.some((l) => {
    const overlap = Math.min(l.y + l.h, b.y + b.h) - Math.max(l.y, b.y);
    const gap = Math.max(l.x, b.x) - Math.min(l.x + l.w, b.x + b.w);
    return b.h <= l.h * 1.4 && overlap >= Math.min(l.h, b.h) * 0.6 && gap <= l.h * 2;
  });
  const tall = (l) => l.h > l.w * 1.5 && !glyph(l);
  const lines = [];
  for (const b of [...boxes].sort((a, c) => a.x - c.x)) {
    if (tall(b)) { lines.push({ ...b }); continue; }
    const idx = lines.findIndex((l) => {
      if (tall(l)) return false;
      const minH = Math.min(l.h, b.h);
      const overlap = Math.min(l.y + l.h, b.y + b.h) - Math.max(l.y, b.y);
      return overlap >= minH * 0.6 && b.x - (l.x + l.w) <= minH * 2;
    });
    if (idx >= 0) {
      const l = lines[idx];
      const x2 = Math.max(l.x + l.w, b.x + b.w); const y2 = Math.max(l.y + l.h, b.y + b.h);
      l.x = Math.min(l.x, b.x); l.y = Math.min(l.y, b.y); l.w = x2 - l.x; l.h = y2 - l.y;
    } else lines.push({ ...b });
  }
  const vertical = lines.filter(tall);
  const horizontal = lines.filter((l) => !tall(l));
  // Vertical text (manga, Japanese books): columns right to left.
  if (vertical.length > horizontal.length) {
    return lines.sort((a, b) => (tall(a) && tall(b) ? b.x - a.x : rowOrder(a, b)));
  }
  return [...orderedBlock(horizontal, 0), ...vertical.sort((a, b) => b.x - a.x)];
}

const isVertical = (l) => l.h > l.w * 1.5;
const mid = (l) => l.y + l.h / 2;
function rowOrder(a, b) {
  return Math.abs(mid(a) - mid(b)) < Math.min(a.h, b.h) / 2 ? a.x - b.x : mid(a) - mid(b);
}

// Reading order of horizontal lines (same rules as the Mac app). A clear vertical gutter (a sidebar
// beside content, newspaper columns) is read one column at a time, unless the two sides line up row
// by row like labels and their values; large vertical gaps split the page into sections first.
function orderedBlock(lines, depth) {
  if (lines.length <= 2 || depth >= 8) return [...lines].sort(rowOrder);
  const heights = lines.map((l) => l.h).sort((a, b) => a - b);
  const lineHeight = heights[heights.length >> 1];
  const spans = [];
  for (const l of [...lines].sort((a, b) => a.x - b.x)) {
    const last = spans[spans.length - 1];
    if (last && l.x <= last.end) last.end = Math.max(last.end, l.x + l.w);
    else spans.push({ start: l.x, end: l.x + l.w });
  }
  // Each wide enough gap, widest first: the widest may only set off a few right-aligned values.
  const gutters = spans.slice(1).map((s, i) => ({ start: spans[i].end, end: s.start }))
    .filter((g) => g.end - g.start >= lineHeight * 2)
    .sort((a, b) => (b.end - b.start) - (a.end - a.start));
  for (const g of gutters) {
    const left = lines.filter((l) => l.x + l.w <= g.start);
    const right = lines.filter((l) => l.x >= g.end);
    if (isColumnSplit(left, right)) return [...orderedBlock(left, depth + 1), ...orderedBlock(right, depth + 1)];
  }
  // Sections: split where the vertical gap between lines is clearly larger than line spacing.
  const bands = [];
  let bottom = -Infinity;
  for (const l of [...lines].sort((a, b) => a.y - b.y)) {
    if (!bands.length || l.y - bottom >= lineHeight * 1.2) bands.push([l]);
    else bands[bands.length - 1].push(l);
    bottom = Math.max(bottom, l.y + l.h);
  }
  if (bands.length > 1) return bands.flatMap((b) => orderedBlock(b, depth + 1));
  return [...lines].sort(rowOrder);
}

// Columns, not a label/value table: each side has 3+ lines and they do not share centre lines (a
// label and its value do; separate columns only meet by chance), or both sides are prose.
function isColumnSplit(left, right) {
  if (left.length < 3 || right.length < 3) return false;
  const [fewer, more] = left.length <= right.length ? [left, right] : [right, left];
  const aligned = fewer.filter((l) => more.some((m) => Math.abs(mid(m) - mid(l)) < Math.min(m.h, l.h) / 4)).length;
  if (aligned / fewer.length < 0.7) return true;
  const prose = (side) => {
    const widths = side.map((l) => l.w).sort((a, b) => a - b);
    return side.length >= 3 && widths[widths.length >> 1] >= widths[widths.length - 1] * 0.75;
  };
  return prose(left) && prose(right);
}

// ------------------------------------------------------------------ recognition
async function recognizeLine(rec, img) {
  const o = runtime();
  const H = 48;
  const ratio = img.width / Math.max(1, img.height);
  const rw = Math.min(3200, Math.max(1, Math.ceil(H * ratio)));
  const iw = Math.min(3200, Math.max(320, rw));
  const line = resize(img, rw, H);
  const plane = iw * H;
  const input = new Float32Array(plane * 3); // zero padding = mid gray after normalisation, as on the Mac
  for (let y = 0; y < H; y += 1) {
    for (let x = 0; x < rw; x += 1) {
      const s = (y * rw + x) * 4; const t = y * iw + x;
      input[t] = (line.data[s] / 255 - 0.5) / 0.5; // B
      input[plane + t] = (line.data[s + 1] / 255 - 0.5) / 0.5; // G
      input[2 * plane + t] = (line.data[s + 2] / 255 - 0.5) / 0.5; // R
    }
  }
  const out = (await rec.run({ [rec.inputNames[0]]: new o.Tensor('float32', input, [1, 3, H, iw]) }))[rec.outputNames[0]];
  const [, steps, classes] = out.dims;
  const table = ['', ...characters];
  if (classes === characters.length + 2) table.push(' ');
  let text = '';
  let prev = -1;
  let confSum = 0; let confN = 0;
  for (let s = 0; s < steps; s += 1) {
    let best = 0; let bestScore = out.data[s * classes];
    for (let c = 1; c < classes; c += 1) { const v = out.data[s * classes + c]; if (v > bestScore) { bestScore = v; best = c; } }
    if (best !== 0 && best !== prev && best < table.length) { text += table[best]; confSum += bestScore; confN += 1; }
    prev = best;
  }
  return { text, confidence: confN ? confSum / confN : 0 };
}

// img: BGRA bitmap. Returns { text, lines: [{ text, x, y, w, h }], width, height }.
async function recognize(img) {
  if (!modelDir) throw new Error('本地 OCR 模型未就绪');
  const { det, rec } = await sessions();
  touch();
  // Tight single-line crops are hard for the detector; give them some margin.
  const margin = Math.min(img.width, img.height) < 96 ? 24 : 0;
  const work = margin ? pad(img, margin) : img;
  // As PaddleOCR's pipeline does (and the Mac app): detect at the image's own size, shrunk past
  // 960 px and enlarged only below 64 px. Enlarging a small crop such as one speech bubble to 960 px
  // thickens the strokes until neighbouring lines merge; a crop that reads nothing that way gets a
  // second pass at the model's 960 px size.
  const longSide = Math.max(work.width, work.height); const shortSide = Math.min(work.width, work.height);
  const native = Math.min(1, DET.longSide / longSide) * Math.max(1, 64 / shortSide);
  const full = DET.longSide / longSide;
  let lines = await readLines(det, rec, work, native, margin);
  if (Math.abs(full - native) > 0.05) {
    // A crop that reads nothing, or leaves whole rows of ink unread (lines the native pass missed),
    // gets the 960 px pass too; the reading that covers more of the ink wins.
    // Only the columns the read lines span: an outline or tail beside them is no unread line.
    const ink = lines.length
      ? inkRows(img, Math.min(...lines.map((l) => l.x)), Math.max(...lines.map((l) => l.x + l.w)))
      : inkRows(img);
    const missed = !lines.length || unreadRun(ink, lines) >= median(lines.map((l) => l.h)) * 0.4;
    if (missed && !lines.length) {
      lines = await readLines(det, rec, work, full, margin);
    } else if (missed) {
      // Read again only the rows of ink no line covers, at the 960 px scale, and add what they hold
      // to the lines already read: re-reading the whole crop cost as much again for one line.
      const lineHeight = median(lines.map((l) => l.h));
      const padRows = Math.round(lineHeight * 0.6);
      let fresh = [];
      // Padded runs that touch are one band, read once.
      const bands = [];
      for (const [from, to] of unreadRuns(ink, lines, lineHeight * 0.4)) {
        const top = Math.max(0, from + margin - padRows); const bottom = Math.min(work.height, to + margin + padRows);
        const last = bands[bands.length - 1];
        if (last && top <= last[1]) last[1] = Math.max(last[1], bottom); else bands.push([top, bottom]);
      }
      for (const [top, bottom] of bands) {
        if (bottom <= top) continue;
        const found = await readLines(det, rec, crop(work, 0, top, work.width, bottom - top), full, margin, false);
        fresh.push(...found.map((l) => ({ ...l, y: l.y + top })));
      }
      // A band reaches into the lines read beside it: keep only lines on rows not read yet.
      // (and of two band lines on the same rows, the taller, more complete one).
      const overlaps = (a, b) => Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y) >= Math.min(a.h, b.h) * 0.5;
      const kept = [];
      for (const f of fresh.sort((a, b) => b.h - a.h)) if (!lines.some((l) => overlaps(l, f)) && !kept.some((k) => overlaps(k, f))) kept.push(f);
      fresh = kept;
      if (fresh.length) {
        const merged = [...lines];
        for (const f of fresh.sort((a, b) => (a.y + a.h / 2) - (b.y + b.h / 2))) {
          const at = merged.findIndex((l) => l.y + l.h / 2 > f.y + f.h / 2);
          merged.splice(at < 0 ? merged.length : at, 0, f);
        }
        if (coveredRows(ink, merged) > coveredRows(ink, lines)) lines = merged;
      }
    }
  }
  return finishLines(lines, img);
}

// Rows of the image holding dark (lettering) pixels, between columns `from` and `to`.
function inkRows(img, from = 0, to = img.width) {
  const { data, width, height } = img;
  const rows = new Uint8Array(height);
  const left = Math.max(0, Math.floor(from)); const right = Math.min(width, Math.ceil(to));
  const need = Math.max(2, Math.round((right - left) * 0.01));
  for (let y = 0; y < height; y += 1) {
    let dark = 0;
    for (let x = left, i = (y * width + left) * 4; x < right; x += 1, i += 4) {
      if (data[i] + data[i + 1] + data[i + 2] < 330 && (dark += 1) >= need) break;
    }
    rows[y] = dark >= need ? 1 : 0;
  }
  return rows;
}

function covered(rows, lines) {
  const mark = new Uint8Array(rows.length);
  for (const l of lines) for (let y = Math.max(0, Math.floor(l.y)); y < Math.min(rows.length, Math.ceil(l.y + l.h)); y += 1) mark[y] = 1;
  return mark;
}

function coveredRows(rows, lines) {
  const mark = covered(rows, lines);
  let n = 0;
  for (let y = 0; y < rows.length; y += 1) if (rows[y] && mark[y]) n += 1;
  return n;
}

// Runs of ink rows no read line covers, at least `least` rows tall: [from, to) pairs.
function unreadRuns(rows, lines, least) {
  const mark = covered(rows, lines);
  const runs = []; let start = -1;
  for (let y = 0; y <= rows.length; y += 1) {
    const unread = y < rows.length && rows[y] && !mark[y];
    if (unread && start < 0) start = y;
    if (!unread && start >= 0) { if (y - start >= least) runs.push([start, y]); start = -1; }
  }
  return runs;
}

// The tallest run of ink rows no read line covers.
function unreadRun(rows, lines) {
  const mark = covered(rows, lines);
  let best = 0; let run = 0;
  for (let y = 0; y < rows.length; y += 1) {
    run = rows[y] && !mark[y] ? run + 1 : 0;
    best = Math.max(best, run);
  }
  return best;
}

function median(values) {
  if (!values.length) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[sorted.length >> 1];
}

// English words of one or two letters, as lettering reads them alone on a line or beside a gap.
const SHORT_WORDS = new Set('I A AH AM AN AS AT BE BY DO EH GO HA HE HI HM IF IN IS IT ME MY NO OF OH OK ON OR SO TO UH UM UP US WE YA YO'.split(' '));

// `whole`: read the whole image as one line when the detector finds none (not for a band re-read,
// where that line would be pieces of the lines read above and below).
async function readLines(det, rec, work, ratio, margin, whole = true) {
  let boxes = mergeLines(await detect(det, work, ratio));
  if (!boxes.length && whole) boxes = [{ x: 0, y: 0, w: work.width, h: work.height }];
  const rowHeights = boxes.filter((l) => l.h <= l.w * 1.5).map((l) => l.h).sort((a, b) => a - b);
  const rowHeight = rowHeights.length >= 2 ? rowHeights[rowHeights.length >> 1] : 0;
  const lines = [];
  for (const b of boxes) {
    const p = Math.max(2, Math.min(b.w, b.h) * 0.12);
    let piece = crop(work, b.x - p, b.y - p, b.w + p * 2, b.h + p * 2);
    if (piece.width < 2 || piece.height < 2) continue;
    if (piece.height >= piece.width * 1.5) piece = rotateCCW(piece);
    const r = await recognizeLine(rec, piece);
    // Drop icon noise: low confidence, or a short, nearly square box read as one or two glyphs.
    const t = r.text.trim();
    // A sliver of a balloon's outline or tail at the crop's edge reads as junk such as "(cid:)": a box
    // narrower than tall, touching the side, read without confidence.
    const edgeNoise = b.w < b.h && (b.x <= work.width * 0.05 || b.x + b.w >= work.width * 0.95) && r.confidence < 0.9;
    // A one- or two-letter word ("I", "A", "OK") the height of the other lines is lettering.
    // At the crop's edge only beside the next word of its row, top and bottom in line with it:
    // a sliver of the outline there reads as "I" too.
    const besideWord = boxes.some((o) => o !== b && Math.abs(o.y - b.y) <= b.h * 0.25 && Math.abs(o.y + o.h - b.y - b.h) <= b.h * 0.25
      && Math.max(o.x, b.x) - Math.min(o.x + o.w, b.x + b.w) <= b.h);
    const letters = t.replace(/^[.,!?…]+|[.,!?…]+$/g, '');
    const word = SHORT_WORDS.has(letters.toUpperCase()) && letters !== 'a' && t.length <= letters.length + 4 && rowHeight > 0 && b.h >= rowHeight * 0.6 && b.h <= rowHeight * 1.4
      && (!edgeNoise || besideWord);
    const iconLike = !word && (([...t].length <= 2 && b.w < b.h * 2.2 && r.confidence < 0.9) || edgeNoise);
    // (Read less surely, too: "I..." comes back at about 0.5.)
    if (t && r.confidence >= (word ? 0.4 : 0.6) && !iconLike) lines.push({ text: r.text.trim(), x: b.x - margin, y: b.y - margin, w: b.w, h: b.h, confidence: r.confidence });
  }
  return lines;
}

function finishLines(lines, img) {
  // Beside lines of words, a line of a few marks and no letter ("7", "1", "4 / 1") is a bubble's edge
  // or a scrap of art the recognizer read surely as digits, not text.
  const lettered = (l) => /\p{L}/u.test(l.text);
  if (lines.some(lettered)) lines = lines.filter((l) => lettered(l) || l.text.replace(/\s/g, '').length > 4);
  return { text: lines.map((l) => l.text).join('\n'), lines, width: img.width, height: img.height };
}

// ------------------------------------------------------------------ manga model (manga-ocr-charspot-small)
let mangaSession = null;
let mangaVocab = null;
let mangaDir = null;

async function mangaModel(dir) {
  const o = runtime();
  if (mangaDir !== dir) {
    // Switching models: free the old one instead of leaving it loaded until exit.
    const old = mangaSession;
    mangaSession = null; mangaVocab = null; mangaDir = dir;
    Promise.resolve(old).then((session) => session?.release?.()).catch(() => {});
  }
  if (!mangaSession) mangaSession = o.InferenceSession.create(path.join(dir, 'model.onnx'), { executionProviders: ['cpu'], logSeverityLevel: 3, enableCpuMemArena: false }).catch((e) => { mangaSession = null; throw e; });
  const session = await mangaSession;
  if (!mangaVocab) {
    const vocab = JSON.parse(fs.readFileSync(path.join(dir, 'vocab.json'), 'utf8'));
    let config = {};
    try { config = JSON.parse(fs.readFileSync(path.join(dir, 'config.json'), 'utf8')); } catch {}
    const chars = vocab.characters;
    if (!Array.isArray(chars)) throw new Error('vocab.json is invalid');
    const classCount = config.n_cls || chars.length;
    // Tate-chu-yoko glyph combinations follow the regular classes (same as the Mac app).
    const marks = ['!', '?'];
    const pairs = marks.flatMap((a) => marks.map((b) => a + b));
    const triples = marks.flatMap((a) => marks.flatMap((b) => marks.map((c) => a + b + c)));
    mangaVocab = [...chars, ...Array(Math.max(0, classCount - chars.length)).fill(''), ...pairs, ...triples];
  }
  return { session, vocab: mangaVocab };
}

// Resize (aspect kept) so the 16 px grid fits 256 cells, pad with the median border colour,
// and return raw 0-255 RGB as float32 NCHW (LocalOCREngine.mangaInput).
function mangaInput(img) {
  const cell = 16; const budget = 256;
  const w = img.width; const h = img.height;
  let low = 1e-4; let high = 1000;
  for (let i = 0; i < 60; i += 1) {
    const mid = (low + high) / 2;
    if (Math.ceil((h * mid) / 14) * Math.ceil((w * mid) / 14) <= budget) low = mid; else high = mid;
  }
  const scale = (low * cell) / 14;
  const gh = Math.ceil((h * low) / 14); const gw = Math.ceil((w * low) / 14);
  const cw = gw * cell; const ch = gh * cell;
  const rw = Math.max(1, Math.min(cw, Math.round(w * scale)));
  const rh = Math.max(1, Math.min(ch, Math.round(h * scale)));
  const small = resize(img, rw, rh);
  const [mb, mg, mr] = borderColor(small);
  const median = [mr, mg, mb];
  const plane = cw * ch;
  const t = new Float32Array(plane * 3);
  for (let c = 0; c < 3; c += 1) t.fill(median[c], c * plane, (c + 1) * plane);
  for (let y = 0; y < rh; y += 1) {
    for (let x = 0; x < rw; x += 1) {
      const s = (y * rw + x) * 4; const d = y * cw + x;
      t[d] = small.data[s + 2]; t[plane + d] = small.data[s + 1]; t[2 * plane + d] = small.data[s];
    }
  }
  return { tensor: t, width: cw, height: ch };
}

function ints(tensor) {
  return Array.from(tensor.data, (v) => Number(v));
}

// Reads Japanese manga text (vertical or horizontal) from a crop such as one speech bubble.
async function recognizeManga(img, dir) {
  const o = runtime();
  const { session, vocab } = await mangaModel(dir);
  touch();
  const input = mangaInput(img);
  const out = await session.run({ [session.inputNames[0] || 'img']: new o.Tensor('float32', input.tensor, [1, 3, input.height, input.width]) });
  const pick = (name, i) => out[name] || out[session.outputNames[i]];
  const ids = pick('ids', 2); const order = pick('order', 3);
  if (!ids || !order) throw new Error('Unexpected manga model outputs');
  const idv = ints(ids);
  const text = ints(order).map((i) => (i >= 0 && i < idv.length && idv[i] >= 0 && idv[i] < vocab.length ? vocab[idv[i]] : '')).join('');
  return { text, lines: text ? [{ text, x: 0, y: 0, w: img.width, h: img.height, confidence: 1 }] : [], width: img.width, height: img.height };
}

module.exports = { recognize, recognizeManga, setModelDir, parseCharacterDict, detectLines: async (img) => { const { det } = await sessions(); touch(); return mergeLines(await detect(det, img, Math.max(DET.longSide, Math.min(Math.max(img.width, img.height), PAGE_LONG_SIDE)) / Math.max(img.width, img.height))); }, resize, crop };
