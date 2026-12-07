// Verified downloads (SHA-256 + size), with progress. Used for the local OCR models and the
// managed Codex component, mirroring LocalOCRModelStore / CodexComponentManager on the Mac.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const active = new Map(); // id -> AbortController

// Progress goes to the settings page at most every 150 ms: per chunk it was thousands of
// redraws (and status queries) for one download.
const PROGRESS_EVERY_MS = 150;
// A connection that sends nothing for this long is given up instead of hanging at n %.
const STALL_MS = 60 * 1000;

async function downloadFile({ url, dest, sha256, size }, onProgress, signal) {
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  const tmp = `${dest}.part`;
  const ctrl = new AbortController();
  const onAbort = () => ctrl.abort(signal.reason);
  if (signal?.aborted) ctrl.abort(signal.reason);
  else signal?.addEventListener('abort', onAbort, { once: true });
  let stalled = false;
  let stallTimer;
  const armStall = () => {
    clearTimeout(stallTimer);
    stallTimer = setTimeout(() => { stalled = true; ctrl.abort(); }, STALL_MS);
  };
  armStall();
  let out;
  try {
    const res = await fetch(url, { signal: ctrl.signal, redirect: 'follow' });
    if (!res.ok) throw new Error(`HTTP ${res.status}: ${path.basename(dest)}`);
    const total = Number(res.headers.get('content-length')) || size || 0;
    const hash = crypto.createHash('sha256');
    out = fs.createWriteStream(tmp);
    // A write error (disk full, file locked) is emitted as an event: without a listener it
    // crashes the app. Remember it and stop reading instead.
    let writeError = null;
    out.on('error', (err) => { writeError = err; ctrl.abort(); });
    let received = 0;
    let lastReport = 0;
    const reader = res.body.getReader();
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      armStall();
      hash.update(value);
      received += value.length;
      if (!out.write(value)) {
        await new Promise((resolve) => { out.once('drain', resolve); out.once('error', resolve); });
      }
      if (writeError) throw writeError;
      const now = Date.now();
      if (now - lastReport >= PROGRESS_EVERY_MS) { lastReport = now; onProgress?.(received, total); }
    }
    onProgress?.(received, total);
    await new Promise((resolve, reject) => out.end((err) => (err || writeError ? reject(err || writeError) : resolve())));
    const digest = hash.digest('hex');
    if (sha256 && digest !== sha256) throw new Error('下载的文件已损坏（校验失败），请重试。');
    fs.renameSync(tmp, dest);
  } catch (err) {
    out?.destroy();
    fs.rmSync(tmp, { force: true });
    if (stalled) throw new Error('下载超时：网络长时间没有响应，请重试。');
    throw err;
  } finally {
    clearTimeout(stallTimer);
    signal?.removeEventListener('abort', onAbort);
  }
}

// files: [{ url, dest, sha256, size }]; progress reported as a 0..1 fraction over all files.
async function downloadAll(id, files, onProgress) {
  if (active.has(id)) throw new Error('正在下载');
  const ctrl = new AbortController();
  active.set(id, ctrl);
  const totalSize = files.reduce((a, f) => a + (f.size || 0), 0) || 1;
  let done = 0;
  try {
    for (const f of files) {
      if (fs.existsSync(f.dest) && f.sha256 && sha256File(f.dest) === f.sha256) { done += f.size || 0; continue; }
      await downloadFile(f, (r) => onProgress?.(Math.min(1, (done + r) / totalSize)), ctrl.signal);
      done += f.size || 0;
    }
    onProgress?.(1);
  } finally {
    active.delete(id);
  }
}

function cancel(id) {
  active.get(id)?.abort();
}

function sha256File(file) {
  const hash = crypto.createHash('sha256');
  const fd = fs.openSync(file, 'r');
  const buf = Buffer.alloc(1 << 20);
  try {
    let n;
    while ((n = fs.readSync(fd, buf, 0, buf.length, null)) > 0) hash.update(buf.subarray(0, n));
  } finally {
    fs.closeSync(fd);
  }
  return hash.digest('hex');
}

module.exports = { downloadAll, cancel, sha256File, isActive: (id) => active.has(id) };
