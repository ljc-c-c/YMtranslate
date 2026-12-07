// Service registry and the query runner shared by every window.
const L = require('../../shared/languages');
const { detectLanguage } = require('./detect');
const web = require('./web');
const ai = require('./ai');
const keyed = require('./keyed');
const agents = require('./agents');
const { mdictService } = require('../mdict');
const { QueryError } = require('./http');

// Order follows the Mac app's registry.
const builtIn = [mdictService, web.youdao, ...ai.services.slice(0, 6), ai.services[16], ...agents.services, ...ai.services.slice(6, 9), ai.services[9], ai.services[10], ai.services[11], ai.services[12], ai.services[13], ai.services[14], web.deepl, web.google, keyed.services[0], web.bing, keyed.services[1], keyed.services[2], keyed.services[3], keyed.services[4], ai.services[15]];
const byType = Object.fromEntries(builtIn.map((s) => [s.id, s]));

let pluginProvider = () => [];
function setPluginProvider(fn) { pluginProvider = fn; }

function parseId(id) {
  const i = id.indexOf('#');
  return i < 0 ? { type: id, uuid: '' } : { type: id.slice(0, i), uuid: id.slice(i + 1) };
}

function resolve(id) {
  const { type, uuid } = parseId(id);
  if (type === 'BobPlugin') return pluginProvider().find((p) => p.id === id) || null;
  const s = byType[type];
  return s ? { service: s, uuid } : null;
}

function serviceOf(id) {
  const r = resolve(id);
  if (!r) return null;
  return r.service || r;
}

function displayName(store, id, t) {
  const settings = store.serviceSettings(id);
  if (settings.name) return settings.name;
  const s = serviceOf(id);
  if (!s) return id;
  if (s.titleText) return s.titleText;
  return t(s.titleKey);
}

// Plain-data description of a service for the windows.
function describe(store, id, t) {
  const s = serviceOf(id);
  if (!s) return null;
  const settings = store.serviceSettings(id);
  const hasKey = !s.needsKey || Boolean(settings.apiKey);
  return {
    id,
    type: parseId(id).type,
    name: displayName(store, id, t),
    defaultName: s.titleText || t(s.titleKey),
    icon: s.icon,
    iconPath: s.iconPath,
    isAI: Boolean(s.isAI),
    isTool: Boolean(s.isTool),
    isPlugin: Boolean(s.isPlugin),
    isAgent: Boolean(s.isAgent),
    riskKey: s.riskKey || '',
    needsKey: Boolean(s.needsKey),
    hasKey,
    allowsMultiple: Boolean(s.allowsMultiple),
    scope: s.scope || 'translation',
    model: s.modelName ? s.modelName(settings) : '',
    models: s.modelList ? s.modelList(settings) : [],
    config: s.config || [],
    settings,
    defaultEndpoint: s.defaultEndpoint || '',
  };
}

function allTypes() {
  return [...builtIn.map((s) => s.id), ...pluginProvider().map((p) => p.id)];
}

const running = new Map(); // queryKey -> AbortController

// Runs every enabled service of a window for `text` and reports progress through `emit`.
async function runQuery(store, t, { windowType, queryId, text, from, to, only }, emit) {
  const prev = running.get(windowType);
  if (prev && !only) prev.abort();
  const ctrl = only && prev ? prev : new AbortController();
  if (!only) running.set(windowType, ctrl);

  const first = store.get('firstLanguage');
  const second = store.get('secondLanguage');
  const detected = from === 'auto' ? await detectLanguage(store, text, ctrl.signal) : from;
  const target = to === 'auto' ? L.autoTarget(detected, first, second) : to;
  emit('query:languages', { queryId, detected, target });

  const entries = (store.get('services')[windowType] || []).filter((e) => e.enabled && (!only || e.id === only));
  await Promise.all(entries.map(async ({ id }) => {
    const r = resolve(id);
    if (!r) return;
    const service = r.service || r;
    const settings = store.serviceSettings(id);
    let backend;
    if (service.isTool) {
      const backendId = settings.backend || firstConfiguredAI(store);
      const b = backendId && serviceOf(backendId);
      if (!b) {
        emit('query:result', { queryId, id, error: '请先在服务详情中选择驱动该功能的 AI 服务' });
        return;
      }
      backend = { service: b, settings: store.serviceSettings(backendId) };
    }
    emit('query:start', { queryId, id });
    const started = Date.now();
    let partialText;
    let streamTimer;
    try {
      const result = await service.translate({
        text, from: detected, to: target, signal: ctrl.signal, settings, store, backend,
        onStream: (partial) => {
          partialText = partial;
          if (ctrl.signal.aborted || streamTimer) return;
          streamTimer = setTimeout(() => {
            streamTimer = null;
            if (!ctrl.signal.aborted) emit('query:stream', { queryId, id, translation: partialText });
          }, 32);
        },
      });
      if (ctrl.signal.aborted) return;
      emit('query:result', { queryId, id, result, ms: Date.now() - started });
    } catch (err) {
      if (err?.type === 'cancelled' || ctrl.signal.aborted) return;
      emit('query:result', { queryId, id, error: err?.message || String(err), errorType: err?.type });
    } finally {
      clearTimeout(streamTimer);
    }
  }));
}

function cancel(windowType) {
  running.get(windowType)?.abort();
  running.delete(windowType);
}

function firstConfiguredAI(store) {
  const all = store.get('serviceSettings');
  for (const s of builtIn) {
    if (s.isAI && !s.isTool && (!s.needsKey || all[s.id]?.apiKey)) {
      if (s.id === 'CustomOpenAI' && !all[s.id]?.endpoint) continue;
      if (s.needsKey || s.id === 'BuiltInAI') return s.id;
    }
  }
  return 'BuiltInAI';
}

// Translate once with a single service, outside any window (used by HTTP server and replace).
async function translateOnce(store, id, text, from = 'auto', to = 'auto', signal) {
  const service = serviceOf(id);
  if (!service) throw new QueryError('parameter', `未知服务：${id}`);
  const detected = from === 'auto' ? await detectLanguage(store, text) : from;
  const target = to === 'auto' ? L.autoTarget(detected, store.get('firstLanguage'), store.get('secondLanguage')) : to;
  const settings = store.serviceSettings(id);
  let backend;
  if (service.isTool) {
    const b = settings.backend || firstConfiguredAI(store);
    backend = { service: serviceOf(b), settings: store.serviceSettings(b) };
  }
  return service.translate({ text, from: detected, to: target, settings, store, backend, signal });
}

module.exports = { agents, builtIn, allTypes, describe, displayName, serviceOf, resolve, parseId, runQuery, cancel, translateOnce, setPluginProvider, firstConfiguredAI, ai };
