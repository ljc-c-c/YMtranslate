// Local HTTP server with the same routes as the Mac app:
// GET /, POST /translate, POST /streamTranslate, POST /detect, POST /ocr, GET /selectedText.
const http = require('http');
const L = require('../shared/languages');
const services = require('./services');

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (c) => { data += c; if (data.length > 20 * 1024 * 1024) req.destroy(); });
    req.on('end', () => { try { resolve(data ? JSON.parse(data) : {}); } catch (e) { reject(e); } });
    req.on('error', reject);
  });
}

function langId(code) {
  if (!code) return 'auto';
  return L.byId[code] ? code : L.fromCode(code)?.id || 'auto';
}

function createServer(store, { getSelectedText, recognize }) {
  let server = null;

  async function handle(req, res) {
    const send = (status, obj) => {
      res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(obj));
    };
    try {
      const url = new URL(req.url, 'http://localhost');
      if (req.method === 'GET' && url.pathname === '/') {
        res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
        return res.end('Hello, Welcome to YMtranslate server!');
      }
      if (req.method === 'GET' && url.pathname === '/selectedText') {
        return send(200, { selectedText: await getSelectedText() });
      }
      if (req.method !== 'POST') return send(404, { error: 'Not found' });
      const body = await readBody(req);
      if (url.pathname === '/detect') {
        return send(200, { sourceLanguage: L.byId[L.detect(body.text)]?.code || 'en' });
      }
      if (url.pathname === '/ocr') {
        const png = Buffer.from(body.imageData || '', 'base64');
        const r = await recognize(png);
        return send(200, { ocrText: r.text, sourceLanguage: L.byId[r.lang]?.code || 'auto' });
      }
      if (url.pathname === '/translate') {
        const r = await services.translateOnce(store, body.serviceType || 'Google', body.text || '', langId(body.sourceLanguage), langId(body.targetLanguage));
        return send(200, { translatedText: r.translation, sourceLanguage: L.byId[r.detectedFrom || L.detect(body.text)]?.code || 'auto' });
      }
      if (url.pathname === '/streamTranslate') {
        res.writeHead(200, { 'Content-Type': 'text/event-stream; charset=utf-8', 'Cache-Control': 'no-cache', Connection: 'keep-alive' });
        const service = services.serviceOf(body.serviceType || 'OpenAI');
        if (!service) { res.write(`data: ${JSON.stringify({ error: 'unsupported service' })}\n\n`); return res.end(); }
        const from = langId(body.sourceLanguage);
        const detected = from === 'auto' ? L.detect(body.text) : from;
        const to = langId(body.targetLanguage);
        const target = to === 'auto' ? L.autoTarget(detected, store.get('firstLanguage'), store.get('secondLanguage')) : to;
        let sent = '';
        const settings = store.serviceSettings(body.serviceType);
        const result = await service.translate({
          text: body.text, from: detected, to: target, settings, store,
          onStream: (full) => { const delta = full.slice(sent.length); sent = full; if (delta) res.write(`data: ${JSON.stringify({ text: delta })}\n\n`); },
        });
        const rest = String(result.translation || '').slice(sent.length);
        if (rest) res.write(`data: ${JSON.stringify({ text: rest })}\n\n`);
        res.write('data: [DONE]\n\n');
        return res.end();
      }
      return send(404, { error: 'Not found' });
    } catch (err) {
      if (!res.headersSent) send(500, { error: err.message });
      else res.end();
    }
  }

  function start() {
    stop();
    if (!store.get('enableHTTPServer')) return;
    server = http.createServer(handle);
    server.on('error', () => { server = null; });
    server.listen(Number(store.get('httpPort')) || 8080, '127.0.0.1');
  }

  function stop() {
    server?.close();
    server = null;
  }

  return { start, stop, isRunning: () => Boolean(server?.listening) };
}

module.exports = { createServer };
