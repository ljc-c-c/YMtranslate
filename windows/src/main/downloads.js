// Verified downloads (SHA-256 + size), with progress. Used for the local OCR models and the
// managed Codex component, mirroring LocalOCRModelStore / CodexComponentManager on the Mac.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const active = new Map(); // id -> AbortController

async function downloadFile({ url, dest, sha256, size }, onProgress, signal) {
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  const tmp = `${dest}.part`;
  const res = await fetch(url, { signal, redirect: 'follow' });
  if (!res.ok) throw new Error(`HTTP ${res.status}: ${path.basename(dest)}`);
  const total = Number(res.headers.get('content-length')) || size || 0;
  const hash = crypto.createHash('sha256');
  const out = fs.createWriteStream(tmp);
  let received = 0;
  try {
    const reader = res.body.getReader();
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      hash.update(value);
      received += value.length;
      if (!out.write(value)) await new Promise((r) => out.once('drain', r));
      onProgress?.(received, total);
    }
    await new Promise((resolve, reject) => out.end((err) => (err ? reject(err) : resolve())));
  } catch (err) {
    out.destroy();
    fs.rmSync(tmp, { force: true });
    throw err;
  }
  const digest = hash.digest('hex');
  if (sha256 && digest !== sha256) {
    fs.rmSync(tmp, { force: true });
    throw new Error('下载的文件已损坏（校验失败），请重试。');
  }
  fs.renameSync(tmp, dest);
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
