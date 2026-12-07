// Text recognition: local models, Windows built-in OCR (Windows.Media.Ocr), Youdao OCR, or
// OpenAI-compatible vision models added for OCR only (the Mac app's customOCRServiceIDs).
const fs = require('fs');
const os = require('os');
const path = require('path');
const { randomUUID } = require('crypto');
const L = require('../shared/languages');
const { windowsOCR } = require('./native');
const { getJSON, QueryError } = require('./services/http');
const { YOUDAO_HEADERS } = require('./services/web');
const services = require('./services');
const localOCR = require('./localOCR');
const models = require('./models');

const OCR_SERVICES = [
  { id: 'localGeneral', titleKey: 'local_ocr.general.title', shortKey: 'local_ocr.general.short', subtitleKey: 'local_ocr.general.subtitle', icon: 'Apple', glyph: 'textScan', model: 'general' },
  { id: 'localManga', titleKey: 'local_ocr.manga.title', shortKey: 'local_ocr.manga.short', subtitleKey: 'local_ocr.manga.subtitle', icon: 'Apple', glyph: 'booksInfo', model: 'manga' },
  { id: 'windows', titleKey: 'ocr.service.windows', icon: 'Microsoft' },
  { id: 'youdao', titleKey: 'youdao_dict', icon: 'Youdao' },
];

const CUSTOM_PREFIX = 'CustomOCR#';
let store = null;
function init(s) { store = s; }

// Vision models registered exclusively for OCR: { id, name, endpoint, apiKey, model }.
function profiles() { return (store?.get('customOCRProfiles') || []).filter((p) => p && p.id); }
function profileOf(id) {
  if (!String(id).startsWith(CUSTOM_PREFIX)) return null;
  return profiles().find((p) => p.id === String(id).slice(CUSTOM_PREFIX.length)) || null;
}
const profileName = (p, t) => p.name?.trim() || t('service_page.ocr.vision.default_name');

// Every OCR service in settings order: built-in engines, then the vision models.
function list(t) {
  return [
    ...OCR_SERVICES.map((s) => ({ ...s, name: t(s.titleKey), short: t(s.shortKey || s.titleKey), usable: isUsable(s.id) })),
    ...profiles().map((p) => ({ id: CUSTOM_PREFIX + p.id, name: profileName(p, t), short: profileName(p, t), icon: 'OpenAI', custom: true, usable: true })),
  ];
}

async function youdaoOCR(png) {
  const data = await getJSON('https://aidemo.youdao.com/ocrtransapi1', {
    method: 'POST', headers: YOUDAO_HEADERS, form: { imgBase: `data:image/png;base64,${png.toString('base64')}` },
  });
  const lines = (data.lines || []).map((l) => l.context).filter(Boolean);
  if (!lines.length) throw new QueryError('api', '有道 OCR 没有识别到文字');
  return { text: lines.join('\n'), lang: L.fromCode(data.lanFrom === 'zh-CHS' ? 'zh-CN' : data.lanFrom)?.id };
}

// An OpenAI-compatible chat completions endpoint that accepts image input.
async function visionOCR(profile, png) {
  if (!profile.endpoint || !profile.model) throw new QueryError('parameter', '请在「设置 › 服务 › 文本识别」中填写视觉模型的接口地址和模型 ID');
  const prompt = 'Extract all text in this image exactly as written, preserving line breaks and reading order. For manga, read speech bubbles right-to-left, top-to-bottom. Output only the text.';
  const text = await services.ai.openAIChat({
    endpoint: profile.endpoint, apiKey: profile.apiKey, model: profile.model,
    messages: [
      { role: 'system', content: 'You are an OCR engine.' },
      { role: 'user', content: [{ type: 'text', text: prompt }, { type: 'image_url', image_url: { url: `data:image/png;base64,${png.toString('base64')}` } }] },
    ],
  });
  if (!text.trim()) throw new QueryError('api', '没有识别到文字');
  return { text: text.trim(), lang: L.detect(text) };
}

// The Mac app's "通用模式": PP-OCRv5 mobile, fully offline. Returns line boxes too.
async function localGeneral(png) {
  const { nativeImage } = require('electron');
  const img = nativeImage.createFromBuffer(png);
  const { width, height } = img.getSize();
  if (!width || !height) throw new QueryError('parameter', '无法读取图片');
  const r = await localOCR.recognize({ data: img.toBitmap(), width, height });
  if (!r.text.trim()) throw new QueryError('api', '没有识别到文字');
  return { ...r, lang: L.detect(r.text) };
}

// The Mac app's "日漫模式": manga-ocr-charspot-small, Japanese only, vertical text included.
async function localManga(png) {
  if (!models.isDownloaded('manga')) throw new QueryError('parameter', '该本地模型尚未下载，请在设置的文字识别页下载。');
  const { nativeImage } = require('electron');
  const img = nativeImage.createFromBuffer(png);
  const { width, height } = img.getSize();
  const r = await localOCR.recognizeManga({ data: img.toBitmap(), width, height }, models.dir('manga'));
  if (!r.text.trim()) throw new QueryError('api', '没有识别到文字');
  return { ...r, lang: 'Japanese' };
}

// Whether an OCR service id can be used right now (DetectManager.isUsableOCRService).
function isUsable(id) {
  if (id === 'localManga') return models.isDownloaded('manga');
  if (id === 'windows') return process.platform === 'win32';
  if (String(id).startsWith(CUSTOM_PREFIX)) return Boolean(profileOf(id));
  return OCR_SERVICES.some((s) => s.id === id) || String(id).startsWith('BobPlugin#');
}

async function windowsEngine(store, png) {
  const file = path.join(os.tmpdir(), `ymtranslate-ocr-${randomUUID()}.png`);
  fs.writeFileSync(file, png);
  try {
    const r = await windowsOCR(file, store.get('ocrLanguage'));
    if (!r.text.trim()) throw new QueryError('api', '没有识别到文字');
    return { ...r, lang: L.fromCode(r.lang)?.id || L.detect(r.text) };
  } finally {
    fs.rm(file, () => {});
  }
}

// png: Buffer. Returns { text, lang, lines? }.
async function recognize(store, png, { engine = store.get('ocrService'), allowFallback = true } = {}) {
  const which = engine;
  const tryYoudao = () => youdaoOCR(png);
  try {
    if (which === 'youdao') return await tryYoudao();
    const profile = profileOf(which);
    if (profile) return await visionOCR(profile, png);
    if (which === 'localManga') return await localManga(png);
    if (which === 'localGeneral') {
      try {
        return await localGeneral(png);
      } catch (err) {
        // Model missing or nothing read: try the system engine before the online fallback.
        if (allowFallback && process.platform === 'win32') return await windowsEngine(store, png);
        throw err;
      }
    }
    return await windowsEngine(store, png);
  } catch (err) {
    // Same fallback as the Mac app: retry with Youdao OCR when the default engine fails.
    if (allowFallback && which !== 'youdao' && store.get('enableYoudaoOCR')) return tryYoudao();
    throw err;
  }
}

module.exports = { init, recognize, localGeneral, localManga, isUsable, list, profiles, profileOf, OCR_SERVICES, CUSTOM_PREFIX };
