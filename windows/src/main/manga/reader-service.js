const { nativeImage } = require('electron');
const localOCR = require('../localOCR');
const ocr = require('../ocr');
const models = require('../models');
const services = require('../services');
const detect = require('./detect');

const MAX_IMAGE_BYTES = 8 * 1024 * 1024;
const MAX_PIXELS = 16_000_000;
const chapterPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const partPattern = /^[a-z0-9_.-]+$/i;
const labelKeys = {
  locate: 'mangadex.translation.button_translate',
  autoTurn: 'mangadex.translation.auto_page_turn',
  ahead: 'mangadex.translation.pretranslation_progress',
  aheadWaiting: 'mangadex.translation.pretranslation_waiting',
  ocrModel: 'mangadex.translation.ocr_model',
  translationModel: 'mangadex.translation.translation_model',
  restore: 'mangadex.translation.button_restore',
  original: 'mangadex.review.show_original',
  cached: 'mangadex.review.show_cached_translation',
  add: 'mangadex.review.translate_region',
  retry: 'mangadex.review.retry_region',
  edit: 'mangadex.review.adjust_region',
  adjust: 'mangadex.review.adjust_hint',
  submit: 'mangadex.review.submit_regions',
  undo: 'mangadex.review.undo_region',
  cancel: 'cancel',
  cancelTranslation: 'mangadex.review.cancel_translation',
  close: 'mangadex.review.close',
  scanning: 'mangadex.review.scanning',
  translating: 'mangadex.review.translating',
  draw: 'mangadex.review.draw',
  dockDragHint: 'mangadex.review.dock_drag_hint',
  dockAutoHide: 'mangadex.review.dock_auto_hide',
  noImages: 'mangadex.translation.no_images',
  noBubbles: 'mangadex.translation.no_bubbles',
  translationFailed: 'mangadex.translation.service_failed',
  rateLimited: 'win.manga.reader.rate_limit',
  restored: 'mangadex.translation.restored',
  finished: 'mangadex.review.finished',
};
const shortLabelKeys = {
  autoTurn: 'win.manga.reader.auto_turn',
  ocrModel: 'win.manga.reader.ocr',
  translationModel: 'win.manga.reader.translator',
  ahead: 'win.manga.reader.ahead',
  aheadWaiting: 'win.manga.reader.ahead_waiting',
  restore: 'win.manga.reader.restore',
  submit: 'win.manga.reader.submit',
  cancelTranslation: 'win.manga.reader.stop',
  scanning: 'win.manga.reader.scanning',
  translating: 'win.manga.reader.translating',
};

function rect(area) {
  const { x, y, width, height } = area || {};
  if (![x, y, width, height].every(Number.isFinite) || x < 0 || y < 0 ||
      width <= 0 || height <= 0 || x + width > 1.001 || y + height > 1.001) return null;
  return { x, y, w: Math.min(width, 1 - x), h: Math.min(height, 1 - y) };
}

function area({ x, y, w, h }) { return { x, y, width: w, height: h }; }

function selection(region) {
  const masks = [region.textArea, ...region.masks];
  const left = Math.min(...masks.map(r => r.x));
  const top = Math.min(...masks.map(r => r.y));
  const right = Math.max(...masks.map(r => r.x + r.w));
  const bottom = Math.max(...masks.map(r => r.y + r.h));
  return { x: left, y: top, width: right - left, height: bottom - top };
}

function imageData(buf, crop) {
  const image = nativeImage.createFromBuffer(buf);
  const size = image.getSize();
  if (!size.width || !size.height || size.width * size.height > MAX_PIXELS) {
    throw new Error('Manga image is empty or too large');
  }
  if (crop && !rect(crop)) throw new Error('Invalid image selection');
  const box = crop && rect(crop);
  const cropped = box ? image.crop({
    x: Math.floor(box.x * size.width), y: Math.floor(box.y * size.height),
    width: Math.max(1, Math.floor(box.w * size.width)), height: Math.max(1, Math.floor(box.h * size.height)),
  }) : image;
  const { width, height } = cropped.getSize();
  // Large pages are scaled down; small ones (a data-saver page, 700 px wide) are scaled up, as the
  // detectors' pixel thresholds are tuned on pages about 2000 px tall. Regions are in unit coordinates.
  const long = Math.max(width, height);
  // Only a whole page is scaled up: a small crop (a strip, one balloon) does not gain from it.
  const page = long >= 600 && Math.min(width, height) >= 500;
  const scale = long > 1900 ? 1900 / long : long < 1600 && page ? Math.min(3, 1900 / long) : 1;
  const resized = scale === 1 ? cropped : cropped.resize({
    width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)), quality: 'best',
  });
  return { ...resized.getSize(), data: resized.toBitmap() };
}

async function readBytes(response, limit) {
  if (!response.ok) throw new Error(`Image service HTTP ${response.status}`);
  const chunks = [];
  let bytes = 0;
  for await (const chunk of response.body) {
    bytes += chunk.length;
    if (bytes > limit) throw new Error('Manga response is too large');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, bytes);
}

function part(value) {
  return typeof value === 'string' && partPattern.test(value) && value !== '.' && value !== '..';
}

function allowedImageSource(url) {
  return url.protocol === 'https:' && !url.port && !url.username && !url.password &&
    /(^|\.)(mangadex\.org|mangadex\.network)$/.test(url.hostname);
}

function createReaderService(store, t) {
  const chapters = new Map();
  let analysisQueue = Promise.resolve();

  async function delivery(chapter) {
    if (!chapterPattern.test(chapter || '')) throw new Error(t(labelKeys.noImages));
    const cached = chapters.get(chapter);
    if (cached?.expires > Date.now()) return cached;
    const url = `https://api.mangadex.org/at-home/server/${chapter}?forcePort443=true`;
    const res = await fetch(url, { signal: AbortSignal.timeout(8000), redirect: 'error' });
    const response = JSON.parse((await readBytes(res, 256_000)).toString('utf8'));
    const base = new URL(response.baseUrl);
    const { hash, data, dataSaver = [] } = response.chapter || {};
    if (!allowedImageSource(base) || base.search || base.hash || !part(hash) ||
        !Array.isArray(data) || !data.length || data.length > 500 || !data.every(part) ||
        !Array.isArray(dataSaver) || !dataSaver.every(part)) throw new Error(t(labelKeys.noImages));
    const entry = { chapter, base, hash, files: data, dataSaver, expires: Date.now() + 8 * 60_000 };
    if (chapters.size >= 12) chapters.delete(chapters.keys().next().value);
    chapters.set(chapter, entry);
    return entry;
  }

  function preferences() {
    const m = store.get('manga');
    return {
      enabled: m.enabled,
      domains: m.domains.filter(domain => typeof domain === 'string')
        .map(domain => domain.trim().toLowerCase().replace(/^\*\./, '')).filter(Boolean),
      labels: {
        ...Object.fromEntries(Object.entries(labelKeys).map(([key, value]) => [key, t(value)])),
        short: Object.fromEntries(Object.entries(shortLabelKeys).map(([key, value]) => [key, t(value)])),
        theme: store.get('appTheme') === 'mangaInk' ? 'manga-ink' : 'classic',
        appearance: store.get('appearance'),
        pretranslationPages: Math.min(5, Math.max(0, Number(m.prefetchPages) || 0)),
        autoTurnDefault: Boolean(m.autoTurn),
      },
      concurrency: Math.min(8, Math.max(1, Math.floor(Number(m.concurrency) || 3))),
      secondary: Boolean(m.secondaryID && m.secondaryID !== m.serviceID),
    };
  }

  function choices(action) {
    const m = store.get('manga');
    if (action === 'selectOCR') {
      return [['general', 'local_ocr.general.title'], ...(models.isDownloaded('manga') ? [['manga', 'local_ocr.manga.title']] : [])]
        .map(([key, label]) => ({ key, title: t(label), checked: m.ocrID === key, enabled: true }))
        .concat(ocr.list(t).filter((s) => s.custom).map((s) => ({ key: s.id, title: s.name, checked: m.ocrID === s.id, enabled: true })));
    }
    const list = (store.get('services').fixed || []).map(e => services.describe(store, e.id, t))
      .filter(s => s && !s.isTool && s.type !== 'MDict');
    return list.flatMap(s => {
      const service = { key: s.id, title: s.name, enabled: true, checked: m.serviceID === s.id && !m.readerModel };
      const variants = s.isAI ? s.models.map(model => ({
        key: JSON.stringify([s.id, model]), title: model, indent: true,
        enabled: true, checked: m.serviceID === s.id && m.readerModel === model,
      })) : [];
      return [service, ...variants];
    });
  }

  async function localImage(args) {
    if (args.chapter && args.number) {
      const entry = await delivery(args.chapter);
      const file = entry.files[args.number - 1];
      if (!Number.isSafeInteger(args.number) || !file) throw new Error(t(labelKeys.noImages));
      const url = new URL(entry.base);
      url.pathname = url.pathname.replace(/\/$/, '') + '/data/' + entry.hash + '/' + file;
      const response = await fetch(url, { signal: AbortSignal.timeout(12000), redirect: 'error' });
      return imageData(await readBytes(response, MAX_IMAGE_BYTES), args.crop);
    }
    if (typeof args.data !== 'string' || args.data.length > MAX_IMAGE_BYTES * 4 / 3 || !/^[a-z0-9+/=]+$/i.test(args.data)) {
      throw new Error(t(labelKeys.noImages));
    }
    return imageData(Buffer.from(args.data, 'base64'), args.cropPixels ? args.crop : null);
  }

  async function analyze(args, signal) {
    const img = await localImage(args);
    signal?.throwIfAborted();
    const owns = rect(args.owned);
    let regions;
    if (args.manual) {
      const whole = { x: 0, y: 0, w: 1, h: 1 };
      const bounds = rect(args.retry?.area) || whole;
      const masks = (Array.isArray(args.retry?.masks) ? args.retry.masks.slice(0, 60).map(rect).filter(Boolean) : []);
      regions = [{ crop: img, textArea: bounds, masks: masks.length ? masks : [bounds],
        usesPaperOverlay: Boolean(args.retry), limitsPaperToMasks: Boolean(args.retry) }];
    } else {
      regions = await detect.regions(img, { detectLines: localOCR.detectLines });
      if (owns) regions = regions.filter(r => {
        const midX = r.textArea.x + r.textArea.w / 2;
        const midY = r.textArea.y + r.textArea.h / 2;
        return midX >= owns.x && midX <= owns.x + owns.w && midY >= owns.y && midY <= owns.y + owns.h;
      });
    }

    const mode = store.get('manga').ocrID;
    const results = [];
    for (const region of regions.slice(0, 150)) {
      signal?.throwIfAborted();
      const text = await recognizeRegion(region, mode);
      const erasure = detect.erasure(region, img);
      const patch = erasure?.patch && nativeImage.createFromBitmap(Buffer.from(erasure.patch.bgra), {
        width: erasure.patch.width, height: erasure.patch.height,
      }).toDataURL();
      results.push({
        text, selection: selection(region), area: area(region.textArea), masks: region.masks.map(area),
        patch: patch ? { src: patch, area: area(erasure.patchArea) } : undefined,
        shape: erasure?.shape ? { area: area(erasure.shape.area), rows: erasure.shape.rows } : undefined,
      });
    }
    return results;
  }

  async function recognizeRegion(region, mode) {
    try {
      let result;
      if (mode === 'manga' && models.isDownloaded('manga')) {
        result = await localOCR.recognizeManga(region.crop, models.dir('manga'));
      } else if (ocr.profileOf(mode)) {
        const { data, width, height } = region.crop;
        const png = nativeImage.createFromBitmap(Buffer.from(data), { width, height }).toPNG();
        result = await ocr.recognize(store, png, { engine: mode, allowFallback: false });
      } else {
        result = await localOCR.recognize(region.crop);
      }
      if (!result.text?.trim() && region.fallbackCrop) result = await localOCR.recognize(region.fallbackCrop);
      const text = result.text || '';
      return text.replace(/\s*\n\s*/g, /[\u3040-\u30ff]/.test(text) ? '' : ' ').trim();
    } catch {
      return '';
    }
  }

  // Why a translation request failed, in words the user can act on: a rate limit, a refused key or
  // quota, no network; otherwise the service's own message.
  function failureMessage(error) {
    const detail = String(error?.message || error || '').trim();
    const text = detail.toLowerCase();
    const has = (words) => words.some((w) => text.includes(w));
    if (has(['429', 'rate limit', 'rate_limit', 'too many requests', 'ratelimit'])) return t(labelKeys.rateLimited);
    if (has(['401', '403', 'unauthorized', 'forbidden', 'api key', 'invalid_api_key', 'quota', 'insufficient', 'balance', '余额', '额度'])) {
      return t('win.manga.reader.rejected');
    }
    if (has(['timed out', 'timeout', 'etimedout', 'econnrefused', 'econnreset', 'enotfound', 'eai_again', 'network', 'fetch failed', 'offline', '超时'])) {
      return t('win.manga.reader.network');
    }
    if (!detail) return t(labelKeys.translationFailed);
    return t('win.manga.reader.failed_reason', detail.length > 90 ? `${detail.slice(0, 90)}…` : detail);
  }

  async function translate({ text, lane }, signal) {
    if (typeof text !== 'string' || !text.trim() || text.length > 5000) return '';
    const m = store.get('manga');
    const isSecondary = lane === 'secondary' && m.secondaryID && m.secondaryID !== m.serviceID;
    const id = (isSecondary ? m.secondaryID : m.serviceID) || 'BilibiliTranslate';
    const scope = Object.create(store);
    scope.get = key => key === 'activePromptModes' && m.promptID
      ? { ...store.get(key), translation: m.promptID } : store.get(key);
    if (!isSecondary && m.readerModel) {
      scope.serviceSettings = key => key === id ? { ...store.serviceSettings(key), model: m.readerModel } : store.serviceSettings(key);
    }
    try {
      const result = await services.translateOnce(scope, id, text, 'auto', store.get('firstLanguage'), signal);
      return (result.translation || '').trim();
    } catch (error) {
      if (signal?.aborted) throw error;
      throw new Error(failureMessage(error));
    }
  }

  return async (action, args = {}, signal) => {
    switch (action) {
      case 'preferences': return preferences();
      case 'index': {
        const { chapter, files, dataSaver, expires } = await delivery(args.chapter);
        return { chapter, files, dataSaver, expiresAfter: Math.max(0, (expires - Date.now()) / 1000) };
      }
      case 'analyze': {
        const job = analysisQueue.then(() => analyze(args, signal));
        analysisQueue = job.catch(() => {});
        return job;
      }
      case 'translate': return translate(args, signal);
      case 'choices': return choices(args.action);
      case 'choose': {
        if (!choices(args.action).some(item => item.key === args.key)) return false;
        const m = store.get('manga');
        if (args.action === 'selectOCR') store.set('manga', { ...m, ocrID: args.key });
        else {
          const [serviceID, readerModel = ''] = args.key.startsWith('[') ? JSON.parse(args.key) : [args.key];
          store.set('manga', { ...m, serviceID, readerModel });
        }
        return true;
      }
      case 'autoTurn': {
        if (typeof args.value !== 'boolean') return false;
        store.set('manga', { ...store.get('manga'), autoTurn: args.value });
        return true;
      }
      default: throw new Error('Unknown manga request');
    }
  };
}

module.exports = { createReaderService, MAX_IMAGE_BYTES };
