// AI translation services. Most speak the OpenAI chat-completions protocol; Claude uses the
// Anthropic Messages API. All of them stream, and share the prompt modes of the Mac app.
const crypto = require('crypto');
const L = require('../../shared/languages');

// The Mac app's built-in keys (EncryptedSecretKeys.plist), decrypted the same way as
// String+EncryptAES.swift: AES-128-CBC, key = iv = first 16 hex chars of sha256("Easydict").
function builtInSecret(name) {
  try {
    const enc = require('./builtin-keys.json')[name];
    if (!enc) return '';
    const key = Buffer.from(crypto.createHash('sha256').update('Easydict').digest('hex').slice(0, 16));
    const d = crypto.createDecipheriv('aes-128-cbc', key, key);
    return Buffer.concat([d.update(Buffer.from(enc, 'base64')), d.final()]).toString('utf8');
  } catch {
    return '';
  }
}
const { QueryError, request, readSSE, errorMessage } = require('./http');

const PROMPTS = {
  translation: [
    { id: 'default', titleKey: 'prompt_mode.default.title', systemPrompt: "You are a fluent translator. Translate the user's text into the requested target language. Match the original register and tone (natural and colloquial for comments or social posts, smooth and readable for articles), and handle idioms, slang, and proper nouns accurately. Output only the translation with no quotes or explanations." },
    { id: 'manga', titleKey: 'prompt_mode.manga.title', systemPrompt: 'You are a manga translator. Translate the comic dialogue into natural, colloquial speech suitable for speech bubbles in the requested target language. Infer and repair minor OCR line-break or recognition artifacts from context, localize SFX concisely, and preserve character tone and emotion. If the input contains only symbols, punctuation, ellipses, numbers, or unrecognizable/garbled text with nothing meaningful to translate, do not explain, apologize, or comment—reply with nothing (leave your response empty, or "-" if a placeholder is required). Output only the translation with no quotes or notes.' },
    { id: 'academic', titleKey: 'prompt_mode.academic.title', systemPrompt: 'You are an academic translator. Translate the text into formal, precise academic prose in the requested target language. Preserve technical terminology, mathematical notation, citations, and logical rigor without over-paraphrasing. Output only the translation with no quotes or commentary.' },
  ],
  polishing: [
    { id: 'daily', titleKey: 'prompt_mode.daily.title', systemPrompt: "You are a text polishing editor. Rewrite the user's text in its original language so it reads naturally, clearly, and smoothly for everyday communication. Fix grammar and awkward phrasing using plain, accessible wording while preserving the original meaning and tone. Output only the polished text with no quotes or notes." },
    { id: 'academic', titleKey: 'prompt_mode.academic.title', systemPrompt: "You are an academic writing editor. Polish the user's text in its original language into formal, precise, and coherent academic prose. Improve grammar, conciseness, and logical flow while preserving original meaning, technical terms, and citations. Output only the polished text with no quotes or notes." },
  ],
  summary: [
    { id: 'default', titleKey: 'prompt_mode.default.title', systemPrompt: "You summarize the user's text in the requested language. Capture the main points and key details accurately using simple, everyday words—avoid obscure or overly difficult vocabulary. Keep it concise and direct, with no personal opinions, preamble, or quotes. Output only the summary." },
  ],
  explain: [
    { id: 'concise', titleKey: 'prompt_mode.concise.title', systemPrompt: 'You explain what the given text, term, code, error, slang, or concept is in the requested language. Use simple, everyday words and avoid obscure or overly technical vocabulary. Give a direct, easy-to-understand explanation in 2–4 short sentences covering what it is and what it does. Output only the explanation with no preamble or quotes.' },
    { id: 'detailed', titleKey: 'prompt_mode.detailed.title', systemPrompt: 'You explain what the given text, term, code, error, slang, or concept is in the requested language. Use plain, everyday language and avoid overly advanced or obscure words (if a technical term is needed, explain it simply). Clearly cover what it is, key facts or how it works, common context, and a brief example or practical tip when helpful. Stay well-organized and direct. Output only the explanation with no preamble or quotes.' },
  ],
};

const DEFAULT_ACTIVE = { translation: 'default', polishing: 'daily', summary: 'default', explain: 'concise' };

function promptModes(store, scope) {
  const custom = store.get('promptModes')?.[scope];
  return Array.isArray(custom) && custom.length ? custom : PROMPTS[scope];
}

function activePrompt(store, scope) {
  const modes = promptModes(store, scope);
  const id = store.get('activePromptModes')?.[scope] || DEFAULT_ACTIVE[scope];
  return modes.find((m) => m.id === id) || modes[0];
}

function userMessage(scope, text, from, to) {
  const fromName = from === 'auto' ? 'the detected language' : L.byId[from]?.en || from;
  const toName = L.byId[to]?.en || to;
  switch (scope) {
    case 'polishing': return `Polish the following text:\n\n${text}`;
    case 'summary': return `Summarize the following text in ${toName}:\n\n${text}`;
    case 'explain': return `Explain the following in ${toName}:\n\n${text}`;
    default: return `Translate the following ${fromName} text into ${toName}:\n\n${text}`;
  }
}

function shortModel(model) {
  return String(model || '').split('/').pop();
}

// OpenAI-compatible chat completions with streaming.
// The chat completions URL of an OpenAI-compatible endpoint written in full or as its base: one ending at
// its API version (https://host/v1, /v4, /v1beta/openai) or at the host gets /chat/completions added, a
// /models URL becomes the chat one, and any other path stays as written (the same rule as the Mac app).
function chatCompletionsURL(endpoint) {
  let url;
  try { url = new URL(String(endpoint).trim()); } catch { return endpoint; }
  const parts = url.pathname.split('/').filter(Boolean);
  const last = (parts[parts.length - 1] || '').toLowerCase();
  if (!parts.length) parts.push('v1');
  else if (last === 'models') parts.pop();
  else if (last !== 'openai' && !/^v\d+[a-z]*\d*$/.test(last)) return endpoint;
  url.pathname = '/' + [...parts, 'chat', 'completions'].join('/');
  return url.href;
}

async function openAIChat({ endpoint, apiKey, model, messages, signal, onStream, extraHeaders = {}, temperature }) {
  endpoint = chatCompletionsURL(endpoint);
  const headers = { Accept: 'text/event-stream', ...extraHeaders };
  // Bilibili's official Index-Translate host expects its client identifier, as on the Mac.
  try { if (new URL(endpoint).host === 'index-translate.bilibili.com') headers['User-Agent'] = 'Index-Translate-Client/1.0'; } catch {}
  if (apiKey) headers.Authorization = `Bearer ${apiKey}`;
  const res = await request(endpoint, { method: 'POST', signal, headers, json: { model, messages, stream: true, ...(temperature != null ? { temperature } : {}) }, timeout: 120000 });
  if (!res.ok) throw new QueryError('api', `HTTP ${res.status}: ${errorMessage(await res.text())}`);
  const type = res.headers.get('content-type') || '';
  if (!type.includes('event-stream')) {
    const data = await res.json();
    const content = data.choices?.[0]?.message?.content || '';
    onStream?.(content);
    return content;
  }
  let full = '';
  await readSSE(res, (data) => {
    try {
      const j = JSON.parse(data);
      if (j.error) throw new QueryError('api', j.error.message || JSON.stringify(j.error));
      const delta = j.choices?.[0]?.delta?.content || '';
      if (delta) { full += delta; onStream?.(full); }
    } catch (e) { if (e instanceof QueryError) throw e; }
  });
  return full;
}

async function claudeChat({ endpoint, apiKey, model, system, messages, signal, onStream }) {
  const res = await request(endpoint, {
    method: 'POST', signal, timeout: 120000,
    headers: { 'x-api-key': apiKey, 'anthropic-version': '2023-06-01', Accept: 'text/event-stream' },
    json: { model, system, messages, max_tokens: 4096, stream: true },
  });
  if (!res.ok) throw new QueryError('api', `HTTP ${res.status}: ${errorMessage(await res.text())}`);
  let full = '';
  await readSSE(res, (data) => {
    try {
      const j = JSON.parse(data);
      if (j.type === 'error') throw new QueryError('api', j.error?.message || 'Claude error');
      if (j.type === 'content_block_delta' && j.delta?.text) { full += j.delta.text; onStream?.(full); }
    } catch (e) { if (e instanceof QueryError) throw e; }
  });
  return full;
}

function cleanOutput(text) {
  let t = String(text || '').replace(/<think>[\s\S]*?<\/think>/g, '').trim();
  if (/^".*"$/s.test(t) && !t.slice(1, -1).includes('"')) t = t.slice(1, -1);
  return t;
}

const COMMON_FIELDS = [
  { key: 'apiKey', type: 'secret', titleKey: 'service.configuration.openai.api_key.title', placeholder: 'sk-...' },
  { key: 'endpoint', type: 'text', titleKey: 'service.configuration.openai.endpoint.title' },
  { key: 'model', type: 'model', titleKey: 'service.configuration.openai.model.title' },
  { key: 'models', type: 'text', titleKey: 'service.configuration.openai.supported_models.title', placeholder: 'model-a, model-b' },
];

function makeAIService({ id, titleKey, icon, endpoint, models, needsKey = true, protocol = 'openai', scope = 'translation', allowsMultiple = false, fields = COMMON_FIELDS, keyFree = false, builtInKey = null }) {
  return {
    id, titleKey, icon: icon || id, needsKey, isAI: true, allowsMultiple, scope,
    defaultEndpoint: endpoint,
    defaultModels: models,
    config: fields.map((f) => (f.key === 'endpoint' ? { ...f, placeholder: endpoint } : f.key === 'model' ? { ...f, options: models } : f)),
    modelName(settings) {
      return shortModel(settings.model || (settings.models ? settings.models.split(',')[0].trim() : '') || models[0]);
    },
    modelList(settings) {
      const custom = String(settings.models || '').split(',').map((s) => s.trim()).filter(Boolean);
      return custom.length ? custom : models;
    },
    async translate({ text, from, to, signal, onStream, settings, store, backend }) {
      const s = backend?.settings || settings;
      const service = backend?.service || this;
      const apiKey = s.apiKey || (service.builtInKey ? service.builtInKey() : '');
      if (service.needsKey && !apiKey && !keyFree) throw new QueryError('noKey', '请先在「设置 › 服务」中填写 API Key');
      const ep = s.endpoint || service.defaultEndpoint;
      const model = s.model || service.modelList(s)[0];
      const mode = activePrompt(store, scope);
      const user = (mode.userPrompt || '').trim()
        ? mode.userPrompt.replace(/\{text\}/g, text).replace(/\{to\}/g, L.byId[to]?.en || to).replace(/\{from\}/g, L.byId[from]?.en || from)
        : userMessage(scope, text, from, to);
      const stream = (t) => onStream?.(cleanOutput(t));
      let out;
      if ((backend?.service?.protocol || protocol) === 'claude') {
        out = await claudeChat({ endpoint: ep, apiKey, model, system: mode.systemPrompt, messages: [{ role: 'user', content: user }], signal, onStream: stream });
      } else {
        out = await openAIChat({ endpoint: ep, apiKey, model, signal, onStream: stream, messages: [{ role: 'system', content: mode.systemPrompt }, { role: 'user', content: user }] });
      }
      return { translation: cleanOutput(out), model: shortModel(model), promptMode: mode.id, promptScope: scope };
    },
    protocol,
    builtInKey,
  };
}

const openai = makeAIService({ id: 'OpenAI', titleKey: 'openai_translate', endpoint: 'https://api.openai.com/v1/chat/completions', models: ['gpt-6-luna', 'gpt-6.1-sol', 'gpt-6-astra'] });
const deepseek = makeAIService({ id: 'DeepSeek', titleKey: 'deepseek_translate', endpoint: 'https://api.deepseek.com/v1/chat/completions', models: ['deepseek-flash', 'deepseek-v4-pro'] });
const groq = makeAIService({ id: 'Groq', titleKey: 'groq_translate', endpoint: 'https://api.groq.com/openai/v1/chat/completions', models: ['openai/gpt-oss-120b', 'openai/gpt-oss-20b'] });
const zhipu = makeAIService({ id: 'Zhipu', titleKey: 'zhipu_translate', endpoint: 'https://open.bigmodel.cn/api/paas/v4/chat/completions', models: ['glm-4-flash-250414', 'glm-4.5-flash', 'glm-5.3-flash', 'glm-5.3'] });
const minimax = makeAIService({ id: 'MiniMax', titleKey: 'minimax_translate', endpoint: 'https://api.minimaxi.com/v1/chat/completions', models: ['MiniMax-M3.1-Flash', 'MiniMax-M3'] });
const tokenhub = makeAIService({ id: 'TokenHub', titleKey: 'tokenhub_translate', endpoint: 'https://tokenhub.tencentmaas.com/v1/chat/completions', models: ['hy-mt2-pro', 'hy-mt2-plus', 'hy-mt2-lite'] });
const qianfan = makeAIService({ id: 'Qianfan', titleKey: 'service.qianfan.name', endpoint: 'https://qianfan.baidubce.com/v2/chat/completions', models: ['ernie-5.1', 'ernie-5.0', 'ernie-4.5-turbo-128k'] });
const gemini = makeAIService({ id: 'Gemini', titleKey: 'gemini_translate', endpoint: 'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions', models: ['gemini-flash-lite-latest', 'gemini-flash-latest', 'gemini-pro-latest'] });
const claude = makeAIService({ id: 'Claude', titleKey: 'claude_translate', endpoint: 'https://api.anthropic.com/v1/messages', models: ['claude-sonnet-5-5', 'claude-haiku-5-5', 'claude-opus-5-5'], protocol: 'claude' });
const doubao = makeAIService({ id: 'Doubao', titleKey: 'doubao_translate', endpoint: 'https://ark.cn-beijing.volces.com/api/v3/chat/completions', models: ['doubao-seed-translation-250915'] });
const ollama = makeAIService({ id: 'Ollama', titleKey: 'ollama_translate', endpoint: 'http://localhost:11434/v1/chat/completions', models: ['qwen3:8b', 'llama3.2'], needsKey: false, keyFree: true });
const customOpenAI = makeAIService({ id: 'CustomOpenAI', titleKey: 'custom_openai', endpoint: 'https://api.openai.com/v1/chat/completions', models: ['gpt-6-luna'], allowsMultiple: true, needsKey: false, keyFree: true });
const builtInAI = makeAIService({ id: 'BuiltInAI', titleKey: 'built_in_ai', endpoint: builtInSecret('builtInAIEndpoint'), models: ['glm-4-flash-250414', 'glm-4.5-flash'], needsKey: false, keyFree: true, builtInKey: () => builtInSecret('builtInAIAPIKey'), fields: [{ key: 'model', type: 'model', titleKey: 'service.configuration.openai.model.title' }] });
const bilibili = makeAIService({ id: 'BilibiliTranslate', titleKey: 'service.bilibili_translate.name', icon: 'CustomOpenAI', endpoint: 'https://index-translate.bilibili.com/v1/chat/completions', models: ['Index-Translate-35B-A3B'], needsKey: false, keyFree: true });

// Writing tools: they run on whichever AI service the user picks as backend.
const BACKEND_FIELD = { key: 'backend', type: 'backend', titleKey: 'service.ai_tool.backend.title' };
const polishing = makeAIService({ id: 'Polishing', titleKey: 'polishing_service', endpoint: '', models: [], scope: 'polishing', needsKey: false, fields: [BACKEND_FIELD] });
const summary = makeAIService({ id: 'Summary', titleKey: 'summary_service', endpoint: '', models: [], scope: 'summary', needsKey: false, fields: [BACKEND_FIELD] });
const explain = makeAIService({ id: 'Explain', titleKey: 'explain_service', endpoint: '', models: [], scope: 'explain', needsKey: false, fields: [BACKEND_FIELD] });
for (const tool of [polishing, summary, explain]) tool.isTool = true;

module.exports = {
  PROMPTS, DEFAULT_ACTIVE, promptModes, activePrompt, openAIChat, claudeChat, shortModel,
  services: [openai, deepseek, groq, zhipu, minimax, tokenhub, qianfan, gemini, claude, ollama, polishing, summary, explain, customOpenAI, bilibili, doubao, builtInAI],
};
