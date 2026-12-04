//
//  Copyright © 2026 izual. All rights reserved.
//

import Foundation

// MARK: - BobPluginPrelude

/// JavaScript that recreates the Bob plugin API (`$http`, `$data`, `$file`, `$websocket`, ...)
/// on top of the small native bridge `__native` installed by `BobPluginRuntime`.
/// Native work is identified by string ids and answered through `__dispatch` / `__wsEvent`,
/// so native code never retains JavaScript objects across threads.
enum BobPluginPrelude {
    // MARK: Internal

    static let source = coreSource + ioSource

    // MARK: Private

    /// Callbacks, encodings, `$data`, web compatibility, logging, timers and `$signal`.
    private static let coreSource = #"""
    (function (global) {
      'use strict';
      var N = global.__native;

      // MARK: Callbacks

      var callbacks = {};
      var nextId = 1;
      function newId() { return String(nextId++); }
      function register(fn) { var id = newId(); callbacks[id] = fn; return id; }
      global.__dispatch = function (id, payload, keep) {
        var fn = callbacks[id];
        if (!fn) { return; }
        if (!keep) { delete callbacks[id]; }
        try { fn(payload); } catch (e) { N.log('error', 'Callback error: ' + describe(e)); }
      };
      function describe(e) { return e && e.stack ? (e.message + '\n' + e.stack) : String(e); }

      // MARK: Base64 / UTF-8

      var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
      var B64MAP = new Int16Array(256);
      for (var bi = 0; bi < 256; bi++) { B64MAP[bi] = -1; }
      for (var bj = 0; bj < B64.length; bj++) { B64MAP[B64.charCodeAt(bj)] = bj; }
      B64MAP[45] = 62; B64MAP[95] = 63; // URL-safe '-' and '_'

      function bytesToBase64(bytes) {
        var out = [], i = 0, n = bytes.length, chunk = [];
        for (; i + 2 < n; i += 3) {
          var v = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
          chunk.push(B64[v >> 18], B64[(v >> 12) & 63], B64[(v >> 6) & 63], B64[v & 63]);
          if (chunk.length > 16380) { out.push(chunk.join('')); chunk = []; }
        }
        if (i < n) {
          var rest = n - i;
          var w = (bytes[i] << 16) | (rest > 1 ? bytes[i + 1] << 8 : 0);
          chunk.push(B64[w >> 18], B64[(w >> 12) & 63], rest > 1 ? B64[(w >> 6) & 63] : '=', '=');
        }
        out.push(chunk.join(''));
        return out.join('');
      }

      function base64ToBytes(str) {
        str = String(str || '');
        var clean = [];
        for (var i = 0; i < str.length; i++) {
          var c = str.charCodeAt(i);
          if (c < 256 && B64MAP[c] >= 0) { clean.push(B64MAP[c]); }
        }
        var n = clean.length, len = Math.floor(n * 3 / 4);
        var bytes = new Uint8Array(len), p = 0;
        for (var j = 0; j < n; j += 4) {
          var a = clean[j], b = clean[j + 1], c2 = clean[j + 2], d = clean[j + 3];
          var v = (a << 18) | ((b || 0) << 12) | ((c2 || 0) << 6) | (d || 0);
          if (p < len) { bytes[p++] = (v >> 16) & 255; }
          if (j + 2 < n && p < len) { bytes[p++] = (v >> 8) & 255; }
          if (j + 3 < n && p < len) { bytes[p++] = v & 255; }
        }
        return p === len ? bytes : bytes.subarray(0, p);
      }

      function utf8Encode(str) {
        str = String(str);
        var out = [];
        for (var i = 0; i < str.length; i++) {
          var c = str.charCodeAt(i);
          if (c >= 0xD800 && c <= 0xDBFF && i + 1 < str.length) {
            var d = str.charCodeAt(i + 1);
            if (d >= 0xDC00 && d <= 0xDFFF) { c = 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00); i++; }
          }
          if (c < 0x80) { out.push(c); }
          else if (c < 0x800) { out.push(0xC0 | (c >> 6), 0x80 | (c & 63)); }
          else if (c < 0x10000) { out.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63)); }
          else { out.push(0xF0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63)); }
        }
        return new Uint8Array(out);
      }

      /// Decodes UTF-8; returns undefined for invalid input when `strict`, else uses U+FFFD.
      function utf8Decode(bytes, strict) {
        var units = [], parts = [], i = 0, n = bytes.length;
        function push(cp) {
          if (cp > 0xFFFF) { cp -= 0x10000; units.push(0xD800 + (cp >> 10), 0xDC00 + (cp & 1023)); }
          else { units.push(cp); }
          if (units.length > 8000) { parts.push(String.fromCharCode.apply(null, units)); units = []; }
        }
        while (i < n) {
          var b = bytes[i], need = 0, cp = 0, min = 0;
          if (b < 0x80) { push(b); i++; continue; }
          else if ((b & 0xE0) === 0xC0) { need = 1; cp = b & 31; min = 0x80; }
          else if ((b & 0xF0) === 0xE0) { need = 2; cp = b & 15; min = 0x800; }
          else if ((b & 0xF8) === 0xF0) { need = 3; cp = b & 7; min = 0x10000; }
          else { if (strict) { return undefined; } push(0xFFFD); i++; continue; }
          if (i + need >= n) { if (strict) { return undefined; } push(0xFFFD); break; }
          var ok = true;
          for (var k = 1; k <= need; k++) {
            var nb = bytes[i + k];
            if (nb === undefined || (nb & 0xC0) !== 0x80) { ok = false; break; }
            cp = (cp << 6) | (nb & 63);
          }
          if (!ok || cp < min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
            if (strict) { return undefined; }
            push(0xFFFD); i++; continue;
          }
          push(cp); i += need + 1;
        }
        parts.push(String.fromCharCode.apply(null, units));
        return parts.join('');
      }

      /// Length of the longest prefix that does not end inside a UTF-8 sequence (for streams).
      function completeUTF8Length(bytes) {
        var n = bytes.length, back = Math.min(3, n);
        for (var i = 1; i <= back; i++) {
          var b = bytes[n - i];
          if ((b & 0xC0) === 0x80) { continue; }
          var need = (b & 0xE0) === 0xC0 ? 2 : (b & 0xF0) === 0xE0 ? 3 : (b & 0xF8) === 0xF0 ? 4 : 1;
          return need > i ? n - i : n;
        }
        return n;
      }

      function toBytes(input) {
        if (input instanceof BobData) { return input._b; }
        if (input instanceof Uint8Array) { return input; }
        if (input instanceof ArrayBuffer) { return new Uint8Array(input); }
        if (ArrayBuffer.isView && ArrayBuffer.isView(input)) {
          return new Uint8Array(input.buffer, input.byteOffset, input.byteLength);
        }
        if (Array.isArray(input)) { return new Uint8Array(input); }
        return utf8Encode(input === undefined || input === null ? '' : String(input));
      }

      // MARK: $data

      function BobData(bytes) { this._b = bytes || new Uint8Array(0); }
      Object.defineProperty(BobData.prototype, 'length', { get: function () { return this._b.length; } });
      BobData.prototype.toUTF8 = function () { return utf8Decode(this._b, true); };
      BobData.prototype.toHex = function (upper) {
        var s = '';
        for (var i = 0; i < this._b.length; i++) { s += (this._b[i] < 16 ? '0' : '') + this._b[i].toString(16); }
        return upper ? s.toUpperCase() : s;
      };
      BobData.prototype.toBase64 = function () { return bytesToBase64(this._b); };
      BobData.prototype.toByteArray = function () { return Array.prototype.slice.call(this._b); };
      BobData.prototype.readUInt8 = function (index) { return this._b[index]; };
      BobData.prototype.writeUInt8 = function (value, index) { this._b[index] = value & 255; };
      BobData.prototype.subData = function (start, end) { return new BobData(this._b.slice(start, end)); };
      BobData.prototype.appendData = function (data) {
        var other = toBytes(data), merged = new Uint8Array(this._b.length + other.length);
        merged.set(this._b, 0); merged.set(other, this._b.length);
        this._b = merged;
        return this;
      };
      BobData.prototype.toJSON = function () { return this.toBase64(); };

      var $data = {
        fromUTF8: function (str) { return new BobData(utf8Encode(str)); },
        fromHex: function (hex) {
          hex = String(hex).replace(/[^0-9a-fA-F]/g, '');
          var bytes = new Uint8Array(hex.length >> 1);
          for (var i = 0; i < bytes.length; i++) { bytes[i] = parseInt(hex.substr(i * 2, 2), 16); }
          return new BobData(bytes);
        },
        fromBase64: function (b64) { return new BobData(base64ToBytes(b64)); },
        fromByteArray: function (arr) { return new BobData(new Uint8Array(toBytes(arr))); },
        fromData: function (data) { return new BobData(new Uint8Array(toBytes(data))); },
        isData: function (obj) { return obj instanceof BobData; }
      };
      global.$data = $data;

      // MARK: Web compatibility

      if (typeof global.TextEncoder === 'undefined') {
        global.TextEncoder = function () { this.encoding = 'utf-8'; };
        global.TextEncoder.prototype.encode = function (str) { return utf8Encode(str === undefined ? '' : str); };
      }
      if (typeof global.TextDecoder === 'undefined') {
        global.TextDecoder = function (label) { this.encoding = label || 'utf-8'; };
        global.TextDecoder.prototype.decode = function (input) {
          return input === undefined ? '' : utf8Decode(toBytes(input), false);
        };
      }
      if (typeof global.btoa === 'undefined') {
        global.btoa = function (binary) {
          binary = String(binary);
          var bytes = new Uint8Array(binary.length);
          for (var i = 0; i < binary.length; i++) { bytes[i] = binary.charCodeAt(i) & 255; }
          return bytesToBase64(bytes);
        };
      }
      if (typeof global.atob === 'undefined') {
        global.atob = function (b64) {
          var bytes = base64ToBytes(b64), s = [];
          for (var i = 0; i < bytes.length; i++) { s.push(String.fromCharCode(bytes[i])); }
          return s.join('');
        };
      }

      // MARK: Logging

      function logArgs(level) {
        return function () {
          var parts = [];
          for (var i = 0; i < arguments.length; i++) {
            var a = arguments[i];
            if (typeof a === 'string') { parts.push(a); }
            else { try { parts.push(JSON.stringify(a)); } catch (e) { parts.push(String(a)); } }
          }
          N.log(level, parts.join(' '));
        };
      }
      global.$log = { info: logArgs('info'), error: logArgs('error'), warn: logArgs('warn'), debug: logArgs('debug') };
      global.console = {
        log: logArgs('info'), info: logArgs('info'), warn: logArgs('warn'), error: logArgs('error'), debug: logArgs('debug')
      };

      // MARK: Timers

      global.setTimeout = function (fn, ms) {
        var args = Array.prototype.slice.call(arguments, 2);
        var id = register(function () { fn.apply(null, args); });
        N.setTimer(id, Number(ms) || 0, false);
        return Number(id);
      };
      global.setInterval = function (fn, ms) {
        var args = Array.prototype.slice.call(arguments, 2);
        var id = register(function () { fn.apply(null, args); });
        N.setTimer(id, Math.max(Number(ms) || 0, 1), true);
        return Number(id);
      };
      global.clearTimeout = global.clearInterval = function (id) {
        if (id === undefined || id === null) { return; }
        delete callbacks[String(id)];
        N.clearTimer(String(id));
      };
      global.$timer = {
        schedule: function (o) {
          var ms = (Number(o && o.interval) || 0) * 1000;
          return o && o.repeats ? global.setInterval(o.handler, ms) : global.setTimeout(o.handler, ms);
        },
        invalidate: function (id) { global.clearTimeout(id); }
      };

      // MARK: $signal

      function Signal() { this._listeners = []; }
      Signal.prototype.listen = function (fn) { if (typeof fn === 'function') { this._listeners.push(fn); } };
      Signal.prototype.removeListener = Signal.prototype.unlisten = function (fn) {
        this._listeners = this._listeners.filter(function (l) { return l !== fn; });
      };
      Signal.prototype.send = function (data) {
        this._listeners.slice().forEach(function (l) { try { l(data); } catch (e) { N.log('error', describe(e)); } });
      };
      global.$signal = { new: function () { return new Signal(); } };

    """#
}

extension BobPluginPrelude {
    /// `$http`, `$file`, `$websocket`, CommonJS `require` and the invocation entry points.
    fileprivate static let ioSource = #"""
      // MARK: $http

      function headerValue(header, name) {
        var lower = name.toLowerCase();
        for (var k in header) { if (k.toLowerCase() === lower) { return String(header[k]); } }
        return undefined;
      }
      function encodeForm(obj) {
        var parts = [];
        for (var k in obj) {
          var v = obj[k];
          if (v === undefined || v === null) { continue; }
          if (typeof v === 'object') { v = JSON.stringify(v); }
          parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(v)));
        }
        return parts.join('&');
      }
      function buildRequest(o) {
        var method = String(o.method || 'GET').toUpperCase();
        var url = String(o.url || '');
        var header = {};
        for (var hk in (o.header || {})) { header[hk] = String(o.header[hk]); }
        var req = { method: method, header: header, timeout: Number(o.timeout) || 60 };
        var body = o.body;
        if (o.files && o.files.length) {
          req.files = o.files.map(function (f) {
            return {
              name: String(f.name || 'file'),
              filename: String(f.filename || f.name || 'file'),
              contentType: String(f['content-type'] || f.contentType || 'application/octet-stream'),
              base64: bytesToBase64(toBytes(f.data))
            };
          });
          req.fields = {};
          if (body && typeof body === 'object' && !(body instanceof BobData)) {
            for (var fk in body) { req.fields[fk] = typeof body[fk] === 'object' ? JSON.stringify(body[fk]) : String(body[fk]); }
          }
        } else if (body !== undefined && body !== null) {
          if (body instanceof BobData) {
            req.bodyBase64 = body.toBase64();
          } else if (typeof body === 'string') {
            req.bodyText = body;
          } else if (method === 'GET' || method === 'HEAD' || method === 'DELETE') {
            var query = encodeForm(body);
            if (query) { url += (url.indexOf('?') >= 0 ? '&' : '?') + query; }
          } else {
            var contentType = headerValue(header, 'content-type');
            if (contentType && contentType.indexOf('json') >= 0) {
              req.bodyText = JSON.stringify(body);
            } else {
              if (!contentType) { header['Content-Type'] = 'application/x-www-form-urlencoded'; }
              req.bodyText = encodeForm(body);
            }
          }
        }
        req.url = url;
        return req;
      }
      function makeResponse(r, withBody) {
        var resp = {
          response: {
            url: r.url, MIMEType: r.mime, expectedContentLength: r.expectedLength,
            textEncodingName: r.encoding, suggestedFilename: r.suggestedFilename,
            statusCode: r.statusCode, headers: r.headers || {}
          }
        };
        if (r.error) {
          resp.error = {
            message: r.error, debugMessage: r.error, localizedDescription: r.error,
            code: r.errorCode, domain: r.errorDomain
          };
        }
        if (withBody && r.bodyBase64 !== undefined && r.bodyBase64 !== null) {
          var raw = $data.fromBase64(r.bodyBase64);
          resp.rawData = raw;
          var text = raw.toUTF8();
          if (text === undefined) { resp.data = raw; }
          else { try { resp.data = JSON.parse(text); } catch (e) { resp.data = text; } }
        }
        return resp;
      }
      function request(o) {
        o = o || {};
        var req = buildRequest(o);
        var promise = new Promise(function (resolve) {
          var id = register(function (r) { resolve(makeResponse(r, true)); });
          if (o.cancelSignal && o.cancelSignal.listen) { o.cancelSignal.listen(function () { N.httpCancel(id); }); }
          N.http(id, JSON.stringify(req), false);
        });
        if (typeof o.handler === 'function') {
          promise.then(function (resp) { o.handler(resp); });
        }
        return promise;
      }
      function streamRequest(o) {
        o = o || {};
        var req = buildRequest(o);
        var pending = new Uint8Array(0);
        return new Promise(function (resolve) {
          var id = newId();
          callbacks[id] = function (event) {
            if (event.type === 'chunk') {
              var incoming = base64ToBytes(event.base64);
              var merged = new Uint8Array(pending.length + incoming.length);
              merged.set(pending, 0); merged.set(incoming, pending.length);
              var cut = completeUTF8Length(merged);
              var text = utf8Decode(merged.subarray(0, cut), false);
              pending = merged.slice(cut);
              if (typeof o.streamHandler === 'function') {
                try { o.streamHandler({ text: text, rawData: new BobData(incoming) }); }
                catch (e) { N.log('error', 'streamHandler error: ' + describe(e)); }
              }
              return;
            }
            delete callbacks[id];
            var resp = makeResponse(event, false);
            if (typeof o.handler === 'function') {
              try { o.handler(resp); } catch (e) { N.log('error', 'handler error: ' + describe(e)); }
            }
            resolve(resp);
          };
          if (o.cancelSignal && o.cancelSignal.listen) { o.cancelSignal.listen(function () { N.httpCancel(id); }); }
          N.http(id, JSON.stringify(req), true);
        });
      }
      global.$http = {
        request: request,
        get: function (o) { o = o || {}; o.method = 'GET'; return request(o); },
        post: function (o) { o = o || {}; o.method = 'POST'; return request(o); },
        streamRequest: streamRequest
      };

      // MARK: $file

      function fileOp(op, args) {
        var r = JSON.parse(N.file(op, JSON.stringify(args)));
        if (r.error) { N.log('error', '$file.' + op + ': ' + r.error); }
        return r.value;
      }
      global.$file = {
        read: function (path) {
          var b = fileOp('read', { path: path });
          return b === undefined || b === null ? undefined : $data.fromBase64(b);
        },
        write: function (o) { return fileOp('write', { path: o.path, base64: bytesToBase64(toBytes(o.data)) }) === true; },
        delete: function (path) { return fileOp('delete', { path: path }) === true; },
        list: function (path) { return fileOp('list', { path: path }) || []; },
        copy: function (o) { return fileOp('copy', { src: o.src, dst: o.dst }) === true; },
        move: function (o) { return fileOp('move', { src: o.src, dst: o.dst }) === true; },
        mkdir: function (path) { return fileOp('mkdir', { path: path }) === true; },
        exists: function (path) { return fileOp('exists', { path: path }) === true; },
        isDirectory: function (path) { return fileOp('isDirectory', { path: path }) === true; }
      };

      // MARK: $websocket

      var sockets = {};
      function Socket(id) { this._id = id; this.readyState = 0; this._l = {}; }
      Socket.prototype.open = function () { N.wsOpen(this._id); };
      Socket.prototype.close = function (o) { this.readyState = 2; N.wsClose(this._id, Number(o && o.code) || 1000); };
      Socket.prototype.sendString = function (s) { N.wsSendString(this._id, String(s)); };
      Socket.prototype.sendData = function (d) { N.wsSendData(this._id, bytesToBase64(toBytes(d))); };
      Socket.prototype.ping = function () { N.wsPing(this._id); };
      Socket.prototype.pong = function () {};
      ['Open', 'Close', 'Error', 'ReceiveString', 'ReceiveData', 'ReceivePing', 'ReceivePong'].forEach(function (name) {
        Socket.prototype['listen' + name] = function (fn) { this._l[name] = fn; };
      });
      function fire(socket, name, args) {
        var fn = socket._l[name];
        if (typeof fn !== 'function') { return; }
        try { fn.apply(null, args); } catch (e) { N.log('error', 'websocket ' + name + ' error: ' + describe(e)); }
      }
      global.__wsEvent = function (id, type, payload) {
        var s = sockets[id];
        if (!s) { return; }
        if (type === 'open') { s.readyState = 1; fire(s, 'Open', [s]); }
        else if (type === 'string') { fire(s, 'ReceiveString', [s, payload]); }
        else if (type === 'data') { fire(s, 'ReceiveData', [s, $data.fromBase64(payload)]); }
        else if (type === 'pong') { fire(s, 'ReceivePong', [s, $data.fromUTF8('')]); }
        else if (type === 'error') { fire(s, 'Error', [s, { code: -1, message: String(payload), type: 'error' }]); }
        else if (type === 'close') {
          s.readyState = 3;
          fire(s, 'Close', [s, payload && payload.code, payload && payload.reason]);
          delete sockets[id];
        }
      };
      global.$websocket = {
        new: function (o) {
          o = o || {};
          var id = newId(), s = new Socket(id);
          sockets[id] = s;
          var header = {};
          for (var hk in (o.header || {})) { header[hk] = String(o.header[hk]); }
          N.wsCreate(id, JSON.stringify({
            url: String(o.url || ''), header: header, timeout: Number(o.timeoutInterval) || 60,
            allowSelfSigned: !!o.allowSelfSignedSSLCertificates
          }));
          return s;
        }
      };

      // MARK: CommonJS

      var moduleCache = {};
      function resolveModule(base, request) {
        request = String(request);
        if (request.charAt(0) !== '.' && request.charAt(0) !== '/') {
          throw new Error("Module '" + request + "' is not available; bundle it into the plugin.");
        }
        var parts = request.charAt(0) === '/' ? [] : base.split('/').slice(0, -1);
        request.split('/').forEach(function (p) {
          if (p === '' || p === '.') { return; }
          if (p === '..') { parts.pop(); } else { parts.push(p); }
        });
        return parts.join('/');
      }
      function makeRequire(base) {
        return function (request) {
          var path = resolveModule(base, request);
          var candidates = /\.(js|json)$/.test(path) ? [path] : [path + '.js', path + '.json', path + '/index.js'];
          for (var i = 0; i < candidates.length; i++) {
            var p = candidates[i];
            if (moduleCache[p]) { return moduleCache[p].exports; }
            var src = N.readPluginFile(p);
            if (src === null || src === undefined) { continue; }
            var module = { exports: {} };
            moduleCache[p] = module;
            if (/\.json$/.test(p)) { module.exports = JSON.parse(src); }
            else {
              var fn = new Function('module', 'exports', 'require', src + '\n//# sourceURL=' + p);
              fn.call(module.exports, module, module.exports, makeRequire(p));
            }
            return module.exports;
          }
          throw new Error("Cannot find module '" + request + "'");
        };
      }
      global.require = makeRequire('main.js');
      global.module = { exports: {} };
      global.exports = global.module.exports;

      // MARK: Setup and invocation

      global.__setup = function (info, options) {
        global.$info = info || {};
        global.$option = options || {};
      };

      function findFunction(name) {
        if (typeof global[name] === 'function') { return global[name]; }
        var m = global.module && global.module.exports;
        if (m && typeof m[name] === 'function') { return m[name]; }
        if (global.exports && typeof global.exports[name] === 'function') { return global.exports[name]; }
        return null;
      }
      global.__has = function (name) { return !!findFunction(name); };
      global.__callSync = function (name) {
        var fn = findFunction(name);
        if (!fn) { return null; }
        var value = fn();
        return value === undefined ? null : JSON.stringify(value);
      };

      var cancelSignals = {};
      global.__invoke = function (callId, name, queryJSON) {
        var fn = findFunction(name);
        var done = false;
        function complete(res) {
          if (done) { return; }
          done = true;
          delete cancelSignals[callId];
          var out;
          try { out = JSON.stringify(res === undefined ? null : res); }
          catch (e) { out = JSON.stringify({ error: { type: 'unknown', message: 'Result is not serializable: ' + e } }); }
          N.complete(callId, out);
        }
        if (!fn) { complete({ error: { type: 'notFound', message: 'The plugin does not implement ' + name + '().' } }); return; }
        var query = queryJSON ? JSON.parse(queryJSON) : {};
        if (query.__imageBase64 !== undefined) { query.image = $data.fromBase64(query.__imageBase64); delete query.__imageBase64; }
        query.cancelSignal = new Signal();
        cancelSignals[callId] = query.cancelSignal;
        query.onCompletion = complete;
        query.onStream = function (res) {
          try { N.stream(callId, JSON.stringify(res)); } catch (e) { N.log('error', 'onStream error: ' + describe(e)); }
        };
        try {
          if (name === 'pluginValidate') { fn(complete); } else { fn(query, complete); }
        } catch (e) {
          complete({ error: { type: 'unknown', message: String(e && e.message || e), addition: e && e.stack } });
        }
      };
      global.__cancel = function (callId) {
        var signal = cancelSignals[callId];
        delete cancelSignals[callId];
        if (signal) { signal.send(); }
      };
    })(this);
    """#
}
