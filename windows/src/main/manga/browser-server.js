const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const HOST = '127.0.0.1';
const PORT = 17683;
const LIMIT = 12 * 1024 * 1024;
const actions = new Set(['preferences', 'index', 'analyze', 'translate', 'choices', 'choose', 'autoTurn']);

function createBrowserServer({ dataDir, extensionDir, request }) {
  const keyFile = path.join(dataDir, 'chrome-manga.key');
  let key;
  try {
    const saved = fs.readFileSync(keyFile, 'utf8').trim();
    if (/^[a-f0-9]{64}$/.test(saved)) key = saved;
  } catch {}
  const { key: publicKey } = require(path.join(extensionDir, 'manifest.json'));
  const id = crypto.createHash('sha256').update(Buffer.from(publicKey, 'base64')).digest('hex')
    .slice(0, 32).replace(/[a-f0-9]/g, digit => String.fromCharCode(97 + parseInt(digit, 16)));
  // Chrome and Edge give the same unpacked extension the same ID (from the manifest key).
  const origins = new Set([`chrome-extension://${id}`, `extension://${id}`]);
  let listener;
  let concurrent = 0;
  let lastActive = 0;
  let pending = 0;

  async function handle(req, res) {
    const send = (code, data) => {
      res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(data));
    };
    const origin = req.headers.origin;
    if (req.headers.host !== `${HOST}:${PORT}` || req.url !== '/manga' || !origins.has(origin)) {
      return send(403, { error: 'Invalid extension origin' });
    }
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
    if (req.method === 'OPTIONS') {
      res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
      res.setHeader('Access-Control-Allow-Methods', 'POST');
      res.writeHead(204).end();
      return;
    }
    const token = req.headers.authorization?.match(/^Bearer ([a-f0-9]{64})$/)?.[1];
    if (req.method !== 'POST' || !key || !token || !crypto.timingSafeEqual(Buffer.from(token), Buffer.from(key))) {
      return send(403, { error: 'Invalid YMtranslate connection key' });
    }
    if (concurrent >= 24) return send(429, { error: 'Manga translation is busy' });

    let size = 0;
    const chunks = [];
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 58000);
    res.on('close', () => controller.abort());
    concurrent += 1;
    try {
      for await (const chunk of req) {
        size += chunk.length;
        if (size > LIMIT) return send(413, { error: 'Manga image is too large' });
        chunks.push(chunk);
      }
      const { action, args } = JSON.parse(Buffer.concat(chunks, size).toString('utf8'));
      if (action === 'activity') {
        lastActive = Date.now();
        const open = pending > lastActive;
        pending = 0;
        return send(200, open);
      }
      if (!actions.has(action)) return send(400, { error: 'Unknown manga request' });
      const result = await request(action, args, controller.signal);
      if (!res.destroyed) send(200, result);
    } catch (error) {
      if (!res.destroyed) send(400, { error: error.message });
    } finally {
      clearTimeout(timeout);
      concurrent -= 1;
    }
  }

  async function start() {
    if (!key || listener) return;
    const server = http.createServer(handle);
    listener = server;
    try {
      await new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(PORT, HOST, resolve);
      });
    } catch (error) {
      listener = undefined;
      throw error;
    }
  }

  return {
    start,
    stop() { listener?.close(); listener?.closeAllConnections(); listener = undefined; },
    trigger() {
      if (!listener?.listening || Date.now() - lastActive > 2500) return false;
      pending = Date.now() + 1800;
      return true;
    },
    async pair() {
      if (!key) {
        key = crypto.randomBytes(32).toString('hex');
        fs.mkdirSync(dataDir, { recursive: true });
        fs.writeFileSync(keyFile, key, { mode: 0o600 });
      }
      await start();
      return key;
    },
  };
}

module.exports = { createBrowserServer };
