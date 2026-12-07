// Bob-format plugins (.bobplugin = zip with info.json + main.js), run in a Node `vm` sandbox
// that implements the same runtime API as the Mac app ($http, $data, $option, $file, ...).
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const AdmZip = require('adm-zip');
const L = require('../shared/languages');
const { QueryError } = require('./services/http');

const BOB_CODES = { 'Simplified-Chinese': 'zh-Hans', 'Traditional-Chinese': 'zh-Hant', 'Classical-Chinese': 'wyw', 'Brazilian-Portuguese': 'pt' };
const toBob = (id) => (id === 'auto' ? 'auto' : BOB_CODES[id] || L.byId[id]?.code || 'en');
const fromBob = (code) => {
  const rev = Object.entries(BOB_CODES).find(([, v]) => v === code);
  return rev ? rev[0] : L.fromCode(code)?.id;
};

class BobData {
  constructor(buf) { this.buf = Buffer.from(buf || []); }
  get length() { return this.buf.length; }
  toUTF8() { try { return new TextDecoder('utf-8', { fatal: true }).decode(this.buf); } catch { return undefined; } }
  toBase64() { return this.buf.toString('base64'); }
  toHex() { return this.buf.toString('hex'); }
  toByteArray() { return [...this.buf]; }
  subData(s, e) { return new BobData(this.buf.subarray(s, e)); }
  appendData(d) { this.buf = Buffer.concat([this.buf, d.buf]); return this; }
  readUInt8(i) { return this.buf[i]; }
  writeUInt8(v, i) { this.buf[i] = v; }
}

const $data = {
  fromUTF8: (s) => new BobData(Buffer.from(String(s), 'utf8')),
  fromBase64: (s) => new BobData(Buffer.from(String(s).replace(/^data:[^,]+,/, ''), 'base64')),
  fromHex: (s) => new BobData(Buffer.from(String(s), 'hex')),
  fromByteArray: (a) => new BobData(Buffer.from(a)),
  fromData: (d) => new BobData(d.buf),
  isData: (d) => d instanceof BobData,
};

function encodeBody(method, header, body, url) {
  const h = { ...header };
  const ct = Object.entries(h).find(([k]) => k.toLowerCase() === 'content-type')?.[1] || '';
  if (body == null) return { url, h, payload: undefined };
  if (['GET', 'HEAD', 'DELETE'].includes(method) && typeof body === 'object' && !(body instanceof BobData)) {
    const u = new URL(url);
    for (const [k, v] of Object.entries(body)) u.searchParams.set(k, typeof v === 'object' ? JSON.stringify(v) : v);
    return { url: u.toString(), h, payload: undefined };
  }
  if (body instanceof BobData) return { url, h, payload: body.buf };
  if (typeof body === 'string') return { url, h, payload: body };
  if (ct.includes('json') || !ct) {
    if (!ct) h['Content-Type'] = 'application/json';
    return { url, h, payload: JSON.stringify(body) };
  }
  return { url, h, payload: new URLSearchParams(body).toString() };
}

function makeHttp(log) {
  async function request(opts) {
    const method = (opts.method || 'GET').toUpperCase();
    const ctrl = new AbortController();
    opts.cancelSignal?.listen?.(() => ctrl.abort());
    const timer = setTimeout(() => ctrl.abort(), (opts.timeout || 60) * 1000);
    let { url, h, payload } = encodeBody(method, opts.header || {}, opts.body, opts.url);
    if (opts.files?.length) {
      const form = new FormData();
      for (const f of opts.files) form.append(f.name, new Blob([f.data.buf], { type: f['content-type'] }), f.filename);
      if (opts.body && typeof opts.body === 'object') for (const [k, v] of Object.entries(opts.body)) form.append(k, v);
      payload = form;
      for (const k of Object.keys(h)) if (k.toLowerCase() === 'content-type') delete h[k];
    }
    let resp;
    try {
      const res = await fetch(url, { method, headers: h, body: payload, signal: ctrl.signal });
      const buf = Buffer.from(await res.arrayBuffer());
      const mime = res.headers.get('content-type') || '';
      const raw = new BobData(buf);
      let data = raw;
      const text = raw.toUTF8();
      if (text !== undefined) { try { data = JSON.parse(text); } catch { data = text; } }
      resp = { data, rawData: raw, response: { statusCode: res.status, headers: Object.fromEntries(res.headers), MIMEType: mime, url: res.url } };
    } catch (e) {
      resp = { error: { message: e.message }, response: { statusCode: 0, headers: {} } };
    } finally {
      clearTimeout(timer);
    }
    if (opts.handler) { try { opts.handler(resp); } catch (e) { log.error(e.stack || e.message); } }
    return resp;
  }

  async function streamRequest(opts) {
    const method = (opts.method || 'POST').toUpperCase();
    const ctrl = new AbortController();
    opts.cancelSignal?.listen?.(() => ctrl.abort());
    const { url, h, payload } = encodeBody(method, opts.header || {}, opts.body, opts.url);
    let response = { statusCode: 0, headers: {} };
    let error;
    try {
      const res = await fetch(url, { method, headers: h, body: payload, signal: ctrl.signal });
      response = { statusCode: res.status, headers: Object.fromEntries(res.headers), url: res.url };
      const reader = res.body.getReader();
      const decoder = new TextDecoder();
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        try { opts.streamHandler?.({ text: decoder.decode(value, { stream: true }), rawData: new BobData(value) }); } catch (e) { log.error(e.message); }
      }
    } catch (e) { error = { message: e.message }; }
    try { opts.handler?.({ response, error }); } catch (e) { log.error(e.message); }
  }

  return {
    request, streamRequest,
    get: (o) => request({ ...o, method: 'GET' }),
    post: (o) => request({ ...o, method: 'POST' }),
  };
}

// True when `target` is `base` or inside it. A plain startsWith let "plugins/a" match
// "plugins/ab/…", and "$sandbox/../.." was not checked at all.
function inside(base, target) {
  const rel = path.relative(base, target);
  return rel === '' || (!rel.startsWith('..') && !path.isAbsolute(rel));
}

function makeSignal() {
  const fns = [];
  return { listen: (fn) => fns.push(fn), send: (v) => fns.splice(0).forEach((fn) => fn(v)) };
}

class PluginManager {
  constructor(store) {
    this.store = store;
    this.dir = path.join(store.dir, 'plugins');
    fs.mkdirSync(this.dir, { recursive: true });
    this.cache = new Map();
    this.plugins = [];
    this.reload();
  }

  reload() {
    this.cache.clear();
    this.plugins = [];
    for (const name of fs.readdirSync(this.dir)) {
      const folder = path.join(this.dir, name);
      try {
        const info = JSON.parse(fs.readFileSync(path.join(folder, 'info.json'), 'utf8'));
        const iconFile = ['icon.png', 'icon.jpg'].map((f) => path.join(folder, f)).find((f) => fs.existsSync(f));
        this.plugins.push({ info, folder, iconFile });
      } catch {}
    }
  }

  install(file) {
    const zip = new AdmZip(file);
    const entries = zip.getEntries();
    const infoEntry = entries.find((e) => /(^|\/)info\.json$/.test(e.entryName) && e.entryName.split('/').length <= 2);
    if (!infoEntry) throw new Error('插件缺少 info.json');
    const prefix = infoEntry.entryName.replace(/info\.json$/, '');
    const info = JSON.parse(infoEntry.getData().toString('utf8'));
    if (!info.identifier) throw new Error('info.json 缺少 identifier');
    const folder = path.join(this.dir, info.identifier.replace(/[^\w.-]/g, '_'));
    fs.rmSync(folder, { recursive: true, force: true });
    fs.mkdirSync(folder, { recursive: true });
    for (const e of entries) {
      if (e.isDirectory || !e.entryName.startsWith(prefix)) continue;
      const rel = e.entryName.slice(prefix.length);
      const target = path.join(folder, rel);
      if (!inside(folder, target)) continue; // zip-slip guard
      fs.mkdirSync(path.dirname(target), { recursive: true });
      fs.writeFileSync(target, e.getData());
    }
    this.reload();
    return info;
  }

  uninstall(identifier) {
    const p = this.plugins.find((x) => x.info.identifier === identifier);
    if (!p) return;
    fs.rmSync(p.folder, { recursive: true, force: true });
    fs.rmSync(path.join(this.store.dir, 'plugin-sandbox', identifier), { recursive: true, force: true });
    for (const w of ['mini', 'fixed', 'main']) {
      const list = this.store.get('services')[w].filter((e) => e.id !== `BobPlugin#${identifier}`);
      this.store.set('services', { ...this.store.get('services'), [w]: list });
    }
    this.reload();
  }

  options(identifier) {
    const p = this.plugins.find((x) => x.info.identifier === identifier);
    const saved = this.store.serviceSettings(`BobPlugin#${identifier}`).options || {};
    const out = {};
    for (const o of p?.info.options || []) out[o.identifier] = saved[o.identifier] ?? o.defaultValue ?? '';
    return out;
  }

  // Loads (and caches) a plugin's main.js in a fresh sandbox.
  load(identifier) {
    if (this.cache.has(identifier)) return this.cache.get(identifier);
    const p = this.plugins.find((x) => x.info.identifier === identifier);
    if (!p) throw new QueryError('parameter', '插件不存在');
    // The plugin stays loaded for the whole session: keep only its recent log lines.
    const logs = [];
    const push = (...a) => { logs.push(a.join(' ')); if (logs.length > 200) logs.splice(0, logs.length - 200); };
    const log = { info: push, error: push };
    const sandboxDir = path.join(this.store.dir, 'plugin-sandbox', identifier);
    const resolveFile = (f) => {
      const s = String(f);
      if (s.startsWith('$sandbox')) {
        const abs = path.join(sandboxDir, s.slice(8));
        if (!inside(sandboxDir, abs)) throw new Error('path refused');
        fs.mkdirSync(sandboxDir, { recursive: true });
        return { abs, writable: true };
      }
      const abs = path.join(p.folder, s);
      if (!inside(p.folder, abs)) throw new Error('path refused');
      return { abs, writable: false };
    };
    const $file = {
      read: (f) => { try { return new BobData(fs.readFileSync(resolveFile(f).abs)); } catch { return undefined; } },
      write: ({ path: f, data }) => { const r = resolveFile(f); if (!r.writable) return false; fs.mkdirSync(path.dirname(r.abs), { recursive: true }); fs.writeFileSync(r.abs, data.buf || String(data)); return true; },
      delete: (f) => { const r = resolveFile(f); if (!r.writable) return false; fs.rmSync(r.abs, { recursive: true, force: true }); return true; },
      list: (f) => { try { return fs.readdirSync(resolveFile(f).abs); } catch { return []; } },
      exists: (f) => fs.existsSync(resolveFile(f).abs),
      isDirectory: (f) => { try { return fs.statSync(resolveFile(f).abs).isDirectory(); } catch { return false; } },
      mkdir: (f) => { const r = resolveFile(f); if (!r.writable) return false; fs.mkdirSync(r.abs, { recursive: true }); return true; },
      copy: ({ src, dst }) => { const d = resolveFile(dst); if (!d.writable) return false; fs.cpSync(resolveFile(src).abs, d.abs, { recursive: true }); return true; },
      move: ({ src, dst }) => { const s = resolveFile(src); const d = resolveFile(dst); if (!s.writable || !d.writable) return false; fs.renameSync(s.abs, d.abs); return true; },
    };
    const self = this;
    const context = {
      console: { log: log.info, error: log.error, warn: log.info, info: log.info },
      $log: log, $data, $file, $info: p.info,
      get $option() { return self.options(identifier); },
      $http: makeHttp(log),
      $signal: { new: makeSignal },
      $timer: { schedule: ({ interval, repeats, handler }) => { const id = (repeats ? setInterval : setTimeout)(handler, interval * 1000); return { invalidate: () => clearInterval(id) }; } },
      $websocket: {
        new: ({ url }) => {
          let ws; const h = {};
          return {
            listenOpen: (f) => { h.open = f; }, listenReceiveString: (f) => { h.str = f; }, listenReceiveData: (f) => { h.data = f; },
            listenError: (f) => { h.err = f; }, listenClose: (f) => { h.close = f; },
            open() { ws = new WebSocket(url); ws.binaryType = 'arraybuffer'; ws.onopen = () => h.open?.(); ws.onmessage = (m) => (typeof m.data === 'string' ? h.str?.(m.data) : h.data?.(new BobData(Buffer.from(m.data)))); ws.onerror = (e) => h.err?.({ message: e.message }); ws.onclose = (e) => h.close?.(e.code, e.reason); },
            sendString: (s) => ws?.send(s), sendData: (d) => ws?.send(d.buf), close: () => ws?.close(),
            get readyState() { return ws?.readyState ?? 0; },
          };
        },
      },
      setTimeout, clearTimeout, setInterval, clearInterval, TextEncoder, TextDecoder,
      atob: (s) => Buffer.from(s, 'base64').toString('binary'), btoa: (s) => Buffer.from(s, 'binary').toString('base64'),
      URL, URLSearchParams, Promise, JSON, Math, Date,
    };
    context.module = { exports: {} };
    context.exports = context.module.exports;
    context.require = (rel) => {
      const abs = path.join(p.folder, rel.endsWith('.js') ? rel : `${rel}.js`);
      if (!inside(p.folder, abs)) throw new Error('require outside plugin refused');
      const mod = { exports: {} };
      vm.runInContext(`(function(module, exports){${fs.readFileSync(abs, 'utf8')}\n})`, sandbox, { filename: abs })(mod, mod.exports);
      return mod.exports;
    };
    const sandbox = vm.createContext(context);
    vm.runInContext(fs.readFileSync(path.join(p.folder, 'main.js'), 'utf8'), sandbox, { filename: path.join(p.folder, 'main.js'), timeout: 5000 });
    const api = {};
    for (const fn of ['translate', 'ocr', 'tts', 'supportLanguages', 'pluginTimeoutInterval', 'pluginValidate']) {
      api[fn] = typeof sandbox[fn] === 'function' ? sandbox[fn] : sandbox.module.exports?.[fn];
    }
    const loaded = { api, info: p.info, logs };
    this.cache.set(identifier, loaded);
    return loaded;
  }

  call(identifier, fn, query, timeoutSec) {
    const { api } = this.load(identifier);
    if (typeof api[fn] !== 'function') return Promise.reject(new QueryError('parameter', `插件不支持 ${fn}`));
    const limit = (timeoutSec || Number(api.pluginTimeoutInterval?.()) || 60) * 1000;
    return new Promise((resolve, reject) => {
      let done = false;
      const finish = (res) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        if (res?.error) reject(new QueryError(res.error.type === 'secretKey' ? 'noKey' : 'api', res.error.message || '插件出错'));
        else resolve(res?.result);
      };
      const timer = setTimeout(() => finish({ error: { message: '插件超时' } }), limit);
      try {
        if (fn === 'pluginValidate') api[fn](finish);
        else api[fn]({ ...query, onCompletion: finish }, finish);
      } catch (e) { finish({ error: { message: e.message } }); }
    });
  }

  // Translate plugins exposed as services ("BobPlugin#identifier").
  translateServices() {
    return this.plugins.filter((p) => p.info.category === 'translate').map((p) => this.asService(p));
  }

  asService(p) {
    const self = this;
    const id = `BobPlugin#${p.info.identifier}`;
    return {
      id, titleText: p.info.name, icon: 'BobPlugin', iconPath: p.iconFile, isPlugin: true, needsKey: false,
      config: (p.info.options || []).map((o) => ({ key: `options.${o.identifier}`, type: o.type === 'menu' ? 'select' : (o.textConfig?.type === 'secure' ? 'secret' : 'text'), titleText: o.title, placeholder: o.textConfig?.placeholderText || '', options: (o.menuValues || []).map((m) => [m.value, m.title]), default: o.defaultValue })),
      async translate({ text, from, to, signal, onStream }) {
        const cancelSignal = makeSignal();
        signal?.addEventListener('abort', () => cancelSignal.send());
        const result = await self.call(p.info.identifier, 'translate', {
          text, originalText: text, from: toBob(from), to: toBob(to), detectFrom: toBob(from), detectTo: toBob(to), cancelSignal,
          onStream: (r) => onStream?.((r?.result?.toParagraphs || []).join('\n') || r?.result?.content?.text || ''),
        });
        const translation = result?.toParagraphs?.join('\n') || result?.content?.text || '';
        const dict = result?.toDict;
        const out = { translation, detectedFrom: fromBob(result?.from) };
        if (dict) {
          out.phonetics = (dict.phonetics || []).map((ph) => ({ label: ph.type === 'us' ? '美' : ph.type === 'uk' ? '英' : '', text: ph.value }));
          out.explains = dict.parts || [];
          out.forms = (dict.exchanges || []).map((e) => ({ name: e.name, value: (e.words || []).join(', ') }));
        }
        return out;
      },
    };
  }

  async ocr(identifier, png) {
    const r = await this.call(identifier, 'ocr', { image: new BobData(png), from: 'auto', detectFrom: 'auto' });
    const texts = r?.texts || r?.regionInfos?.flatMap((ri) => ri.paragraphInfos.flatMap((pi) => pi.texts)) || [];
    return { text: texts.map((t) => t.text).join('\n'), lang: fromBob(r?.from) };
  }

  async tts(identifier, text, lang) {
    const r = await this.call(identifier, 'tts', { text, lang: toBob(lang) });
    return r?.type === 'url' ? r.value : `data:audio/mpeg;base64,${r?.value || ''}`;
  }

  describe() {
    return this.plugins.map((p) => ({ ...p.info, iconFile: p.iconFile, options: p.info.options || [], values: this.options(p.info.identifier) }));
  }
}

module.exports = { PluginManager };
