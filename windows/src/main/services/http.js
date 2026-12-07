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
  const fire = () => ctrl.abort(new QueryError('timeout', '请求超时'));
  let timer = setTimeout(fire, ms);
  const onAbort = () => ctrl.abort(signal.reason);
  if (signal) {
    if (signal.aborted) ctrl.abort(signal.reason);
    else signal.addEventListener('abort', onAbort, { once: true });
  }
  return {
    signal: ctrl.signal,
    // Streams: each chunk starts the wait again, so only a stalled connection times out.
    bump: () => { clearTimeout(timer); timer = setTimeout(fire, ms); },
    done: () => { clearTimeout(timer); signal?.removeEventListener('abort', onAbort); },
  };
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
  // The deadline used to end when the headers arrived, so a body that stalled afterwards kept
  // the result spinning forever. It now lasts until the body is read: readSSE and getJSON end
  // it; other callers' timers simply expire (aborting a finished request does nothing).
  try {
    const res = await fetch(url, { method, headers: h, body: payload, signal: linked.signal });
    res.ymLinked = linked;
    return res;
  } catch (err) {
    linked.done();
    throw abortError(linked.signal) || new QueryError('api', `网络错误：${err.message}`);
  }
}

function abortError(signal) {
  if (!signal?.aborted) return null;
  const reason = signal.reason;
  return reason instanceof QueryError ? reason : new QueryError('cancelled', '已取消');
}

// Reads the whole body, turning a timeout or cancel while reading into a QueryError.
async function readText(res) {
  try {
    return await res.text();
  } catch (err) {
    throw abortError(res.ymLinked?.signal) || new QueryError('api', `网络错误：${err.message}`);
  } finally {
    res.ymLinked?.done();
  }
}

async function getJSON(url, opts) {
  const res = await request(url, opts);
  const text = await readText(res);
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
  try {
    await readEvents(res, onEvent);
  } catch (err) {
    throw abortError(res.ymLinked?.signal) || err;
  } finally {
    res.ymLinked?.done();
  }
}

async function readEvents(res, onEvent) {
  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '';
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    res.ymLinked?.bump();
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

module.exports = { UA, QueryError, request, getJSON, readSSE, readText, errorMessage, md5, sha256, hmac, uuid };
