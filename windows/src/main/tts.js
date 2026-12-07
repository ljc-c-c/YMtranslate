// Custom text to speech through any OpenAI-compatible /v1/audio/speech endpoint
// (CustomTTSService.swift): profiles, endpoint normalisation, mp3 cache.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const MAX_INPUT = 4000;
let cacheDir = null;

function init(dataDir) {
  cacheDir = path.join(dataDir, 'tts-cache');
}

function newProfile(index) {
  return { id: crypto.randomUUID(), name: '', endpoint: 'https://api.openai.com/v1/audio/speech', apiKey: '', model: 'gpt-4o-mini-tts', voice: 'alloy', speed: 1, index };
}

function normalizedEndpoint(value) {
  let e = String(value || '').trim().replace(/\/+$/, '');
  if (e && !e.endsWith('/audio/speech')) e += '/audio/speech';
  return e;
}

function trimCache() {
  try {
    const files = fs.readdirSync(cacheDir).map((f) => ({ f, t: fs.statSync(path.join(cacheDir, f)).mtimeMs })).sort((a, b) => b.t - a.t);
    for (const { f } of files.slice(80)) fs.rmSync(path.join(cacheDir, f), { force: true });
  } catch {}
}

// Returns a data: URL with mp3 audio.
async function synthesize(profile, text, { useCache = true } = {}) {
  if (!profile) throw new Error('这个自定义 TTS 已不存在，请在“语音合成”页重新选择。');
  const input = String(text || '').trim().slice(0, MAX_INPUT);
  if (!input) throw new Error('Text is empty');
  const endpoint = normalizedEndpoint(profile.endpoint);
  if (!/^https?:\/\//.test(endpoint)) throw new Error('接口地址无效，请填写以 http:// 或 https:// 开头的地址。');
  const model = String(profile.model || '').trim();
  const voice = String(profile.voice || '').trim();
  const speed = Math.min(4, Math.max(0.25, Number(profile.speed) || 1));
  const apiKey = String(profile.apiKey || '').trim();
  const key = crypto.createHash('sha256').update([profile.id, endpoint, model, voice, speed, apiKey, input].join('\n')).digest('hex');
  const file = path.join(cacheDir, `${key}.mp3`);
  if (useCache && fs.existsSync(file)) return `data:audio/mpeg;base64,${fs.readFileSync(file).toString('base64')}`;
  const body = { input, response_format: 'mp3' };
  if (model) body.model = model;
  if (voice) body.voice = voice;
  if (speed !== 1) body.speed = speed;
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 30000);
  // The timeout covers the audio body too, not just the headers.
  let res;
  let buf;
  try {
    res = await fetch(endpoint, { method: 'POST', signal: ctrl.signal, headers: { 'Content-Type': 'application/json', ...(apiKey ? { Authorization: `Bearer ${apiKey}` } : {}) }, body: JSON.stringify(body) });
    buf = Buffer.from(await res.arrayBuffer());
  } catch (e) {
    if (ctrl.signal.aborted) throw new Error('语音合成超时，请检查接口地址或网络。');
    throw e;
  } finally {
    clearTimeout(timer);
  }
  const type = res.headers.get('content-type') || '';
  if (!res.ok || !buf.length || type.includes('json') || type.includes('text')) {
    throw new Error(`HTTP ${res.status} ${buf.toString('utf8', 0, Math.min(300, buf.length))}`);
  }
  fs.mkdirSync(cacheDir, { recursive: true });
  fs.writeFileSync(file, buf);
  trimCache();
  return `data:audio/mpeg;base64,${buf.toString('base64')}`;
}

module.exports = { init, newProfile, normalizedEndpoint, synthesize };
