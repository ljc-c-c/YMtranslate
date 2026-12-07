// Small fetch helpers shared by the services: timeouts, cancellation and SSE streaming.
const crypto = require('crypto');

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/138.0.0.0 Safari/537.36';
const TIMEOUT = 30000;

class QueryError extends Error {
  constructor(type, message) {
    super(message || type);
    this.type = type; // api | parameter | unsupportedLanguage | noKey | cancelled | timeout
  }
}

function linkedSignal(signal, ms = TIMEOUT) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(new QueryError('timeout', '请求超时')), ms);
  if (signal) {
    if (signal.aborted) ctrl.abort(signal.reason);
    else signal.addEventListener('abort', () => ctrl.abort(signal.reason), { once: true });
  }
  return { signal: ctrl.signal, done: () => clearTimeout(timer) };
}

async function request(url, { method = 'GET', headers = {}, body, form, json, signal, timeout } = {}) {
  const linked = linkedSignal(signal, timeout);
  const h = { 'User-Agent': UA, ...headers };
  let payload = body;
  if (form) {
    h['Content-Type'] = 'application/x-www-form-urlencoded';
    payload = new URLSearchParams(form).toString();
  } else if (json !== undefined) {
    h['Content-Type'] = 'application/json';
    payload = JSON.stringify(json);
  }
  try {
    const res = await fetch(url, { method, headers: h, body: payload, signal: linked.signal });
    return res;
  } catch (err) {
    if (linked.signal.aborted) {
      const reason = linked.signal.reason;
      throw reason instanceof QueryError ? reason : new QueryError('cancelled', '已取消');
    }
    throw new QueryError('api', `网络错误：${err.message}`);
  } finally {
    linked.done();
  }
}

async function getJSON(url, opts) {
  const res = await request(url, opts);
  const text = await res.text();
  if (!res.ok) throw new QueryError('api', `HTTP ${res.status}: ${errorMessage(text)}`);
  try {
    return JSON.parse(text);
  } catch {
    throw new QueryError('api', `无法解析响应：${text.slice(0, 200)}`);
  }
}

function errorMessage(text) {
  try {
    const j = JSON.parse(text);
    return j.error?.message || j.message || j.error_msg || j.msg || (typeof j.error === 'string' ? j.error : '') || text.slice(0, 300);
  } catch {
    return text.slice(0, 300);
  }
}

// Reads a Server-Sent Events body and calls onEvent(dataString) for each `data:` line.
async function readSSE(res, onEvent) {
  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '';
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    let idx;
    while ((idx = buffer.indexOf('\n')) >= 0) {
      const line = buffer.slice(0, idx).replace(/\r$/, '');
      buffer = buffer.slice(idx + 1);
      if (line.startsWith('data:')) {
        const data = line.slice(5).trim();
        if (data && data !== '[DONE]') onEvent(data);
      }
    }
  }
  const rest = buffer.trim();
  if (rest.startsWith('data:')) {
    const data = rest.slice(5).trim();
    if (data && data !== '[DONE]') onEvent(data);
  }
}

const md5 = (s) => crypto.createHash('md5').update(s).digest('hex');
const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');
const hmac = (alg, key, s, enc) => crypto.createHmac(alg, key).update(s).digest(enc);
const uuid = () => crypto.randomUUID();

module.exports = { UA, QueryError, request, getJSON, readSSE, errorMessage, md5, sha256, hmac, uuid };
