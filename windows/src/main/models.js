// Local OCR models, as in LocalOCRModelStore.swift. "General" ships inside the installer;
// the Japanese manga model is downloaded on demand from the same pinned revision as the Mac app.
const fs = require('fs');
const path = require('path');
const downloads = require('./downloads');

const MANGA_BASE = 'https://huggingface.co/muscgab/manga-ocr-charspot-small/resolve/72ca29202673880ca9c67b1c02c107535be4472b/';

const MODELS = {
  general: {
    id: 'general', serviceID: 'LocalOCR#paddle-general', titleKey: 'local_ocr.general.title', shortKey: 'local_ocr.general.short', subtitleKey: 'local_ocr.general.subtitle', bundled: true,
  },
  manga: {
    id: 'manga', serviceID: 'LocalOCR#manga', titleKey: 'local_ocr.manga.title', shortKey: 'local_ocr.manga.short', subtitleKey: 'local_ocr.manga.subtitle',
    files: [
      { name: 'model.onnx', size: 43992111, sha256: '05fb79760f8e3dbc989b61f23a34c46b511818a2166573ce7e41d994f4403843' },
      { name: 'vocab.json', size: 62244, sha256: '9f72fc7852b1432bcb61b3b94b2e4cd8abef52b01e9051550a6a3070e2b314d5' },
      { name: 'config.json', size: 645, sha256: 'fbab49bfbfee9e9fee22e74288202a7928e268e9b03de185aa9e206614b0a65c' },
    ],
  },
};

let generalDir = null;
let userDir = null;
const progress = {}; // id -> 0..1 while downloading
const failures = {}; // id -> message

function init({ bundledGeneralDir, dataDir }) {
  generalDir = bundledGeneralDir;
  userDir = path.join(dataDir, 'LocalOCRModels');
}

function dir(id) {
  return id === 'general' ? generalDir : path.join(userDir, id);
}

function isDownloaded(id) {
  const m = MODELS[id];
  if (!m) return false;
  if (m.bundled) return fs.existsSync(path.join(generalDir, 'rec.onnx'));
  return m.files.every((f) => fs.existsSync(path.join(dir(id), f.name)));
}

function totalSize(id) {
  const m = MODELS[id];
  if (m.bundled) return ['det.onnx', 'rec.onnx', 'rec.yml'].reduce((a, f) => { try { return a + fs.statSync(path.join(generalDir, f)).size; } catch { return a; } }, 0);
  return m.files.reduce((a, f) => a + f.size, 0);
}

function describe() {
  return Object.values(MODELS).map((m) => ({
    id: m.id, serviceID: m.serviceID, titleKey: m.titleKey, shortKey: m.shortKey, subtitleKey: m.subtitleKey, bundled: Boolean(m.bundled),
    downloaded: isDownloaded(m.id), progress: progress[m.id], failed: failures[m.id], size: totalSize(m.id),
  }));
}

async function download(id, onChange) {
  const m = MODELS[id];
  if (!m || m.bundled) return;
  delete failures[id];
  progress[id] = 0;
  onChange?.();
  try {
    await downloads.downloadAll(`model:${id}`, m.files.map((f) => ({ url: MANGA_BASE + f.name, dest: path.join(dir(id), f.name), sha256: f.sha256, size: f.size })), (p) => {
      progress[id] = p;
      onChange?.();
    });
  } catch (err) {
    if (err.name !== 'AbortError') failures[id] = err.message;
  } finally {
    delete progress[id];
    onChange?.();
  }
}

function cancel(id) {
  downloads.cancel(`model:${id}`);
}

function remove(id) {
  if (MODELS[id]?.bundled) return;
  fs.rmSync(dir(id), { recursive: true, force: true });
}

module.exports = { MODELS, init, dir, isDownloaded, describe, download, cancel, remove };
