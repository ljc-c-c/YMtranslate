// Language detection for "auto" queries. Local script-based detection by default; with
// 「语种识别」 set to Baidu or Google (as on the Mac), ask that service first and fall back to the
// local result when it is slow or fails.
const L = require('../../shared/languages');
const { request } = require('./http');

const TIMEOUT_MS = 2500;
const SAMPLE_CHARS = 300;

// Baidu's own language codes, mapped to standard ones.
const BAIDU_CODES = {
  zh: 'zh-CN', cht: 'zh-TW', en: 'en', jp: 'ja', kor: 'ko', fra: 'fr', spa: 'es', th: 'th', ara: 'ar',
  ru: 'ru', pt: 'pt', de: 'de', it: 'it', el: 'el', nl: 'nl', pl: 'pl', bul: 'bg', est: 'et', dan: 'da',
  fin: 'fi', cs: 'cs', rom: 'ro', slo: 'sl', swe: 'sv', hu: 'hu', vie: 'vi',
};

function idFor(code) {
  if (!code) return null;
  if (code === 'zh' || code === 'zh-Hans') return 'Simplified-Chinese';
  return L.fromCode(code)?.id || null;
}

async function baidu(text, signal) {
  const res = await request('https://fanyi.baidu.com/langdetect', { method: 'POST', form: { query: text }, signal, timeout: TIMEOUT_MS });
  const data = await res.json();
  return data?.error === 0 ? idFor(BAIDU_CODES[data.lan] || data.lan) : null;
}

async function google(text, signal) {
  const params = new URLSearchParams({ client: 'gtx', sl: 'auto', tl: 'en', dt: 't', dj: '1', ie: 'UTF-8', oe: 'UTF-8' });
  const res = await request(`https://translate.googleapis.com/translate_a/single?${params}`, {
    method: 'POST', form: { q: text }, signal, timeout: TIMEOUT_MS,
  });
  const data = await res.json();
  return idFor(data?.src);
}

async function detectLanguage(store, text, signal) {
  const local = L.detect(text);
  const mode = store.get('languageDetectOptimize');
  if (mode !== 'baidu' && mode !== 'google') return local;
  const sample = String(text || '').trim().slice(0, SAMPLE_CHARS);
  if (!sample) return local;
  try {
    return (await (mode === 'baidu' ? baidu(sample, signal) : google(sample, signal))) || local;
  } catch {
    return local;
  }
}

module.exports = { detectLanguage };
