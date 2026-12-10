/* global YMInstallMangaReader */
globalThis.YMStartMangaReader = function startReader({ request, fetchImage }) {
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  const route = () => location.pathname + location.search + location.hash;
  const newToken = () => [...crypto.getRandomValues(new Uint8Array(16))].map(byte => byte.toString(16).padStart(2, '0')).join('');
  const hostMatches = (host, domain) => host === domain || host.endsWith('.' + domain);
  const chapter = () => /^(?:www\.)?mangadex\.org$/.test(location.hostname)
    ? location.pathname.match(/^\/chapter\/([\da-f-]{36})(?:\/|$)/i)?.[1]?.toLowerCase()
    : undefined;

  let preferences;
  let lastRefresh = 0;
  let lastActive = 0;
  let disposed = false;
  let opening = false;
  let foreground;
  let background;
  let languageChanged = false;
  let menuAction;
  let selectedAutoTurn;
  let timer;

  function bridge() { return globalThis.__ymMangaDex; }
  function labels() { return { ...preferences.labels, route: route() }; }

  function status(text) {
    bridge()?.status({ text, transient: true, route: route() });
  }

  async function readJob(token, active) {
    for (let attempt = 0; attempt < 32 && active(); attempt += 1) {
      const data = bridge()?.pages(token);
      if (data?.state === 'ready') return data.pages;
      if (data?.state !== 'pending') break;
      await wait(160);
    }
    return [];
  }

  async function pageData(page, token) {
    if (page.mangaDexPage) return { chapter: chapter(), number: page.mangaDexPage, cropPixels: true };
    if (page.chunks > 0 && page.chunks <= 24) {
      let data = '';
      for (let part = 0; part < page.chunks; part += 1) data += bridge().chunk({ token, index: page.index, part });
      return { data };
    }
    const source = new URL(page.source, location.href);
    if (fetchImage && source.protocol === 'https:') {
      try {
        return { data: await fetchImage(source.href), cropPixels: true };
      } catch {
        // Another site's image: the app downloads it below.
      }
    }
    if (/^https?:$/.test(source.protocol)) return { url: source.href, cropPixels: true };
    return {};
  }

  async function translatePages(action) {
    const reader = bridge();
    const manual = action === 'manual';
    const pretranslation = action === 'pretranslate';
    const token = newToken();
    const active = () => reader === bridge() && (pretranslation ? reader.pretranslationActive(token) : reader.captureState(token) === 'active');
    const opts = preferences;
    let pause = false;
    try {
      const { state, series = '' } = reader.begin({ token, route: route(), manual, automatic: action === 'auto', pretranslation });
      if (state !== 'started') {
        if (!pretranslation && ['noImages', 'noBubbles', 'restored'].includes(state)) status(opts.labels[state]);
        return;
      }
      const pages = await readJob(token, active);
      if (!pages.length) {
        if (active()) throw new Error(opts.labels.noImages);
        return;
      }
      const regions = [];
      const emptyPages = [];
      let scanned = 0;
      for (const page of pages) {
        if (!active()) return;
        try {
          const source = await pageData(page, token);
          if (!source.data && !source.chapter) continue;
          const found = await request('analyze', {
            ...source, crop: page.crop, owned: page.owned, retry: page.retry, manual,
          });
          if (!found.length && !manual) emptyPages.push(page.index);
          for (const item of found) {
            regions.push({ ...item, id: String(manual ? page.index : regions.length),
              page: page.index, order: regions.length });
          }
        } catch (error) {
          pause = true;
          if (manual && active()) throw error;
        } finally {
          scanned += 1;
          if (active()) reader.progress({ token, text: opts.labels.short?.scanning || opts.labels.scanning, completed: scanned, total: pages.length });
        }
      }
      if (!active()) return;
      const preview = regions.map(({ id, page, selection, area, masks }) => ({ id, page, area: selection, layout: area, masks }));
      if (reader.presentLocated({ token, emptyPages, regions: preview }) !== 'translating') return;
      const finished = new Set();
      const namesAsked = new Set();
      const skipped = new Set();
      const inFlight = new Set();
      let next = 0;
      let translated = 0;
      let translationFailed = false;
      let failureMessage = '';
      const limit = Math.min(regions.length, opts.concurrency * (opts.secondary ? 2 : 1));
      function report(overlay) {
        reader.progress({
          token, text: opts.labels.short?.translating || opts.labels.translating, completed: finished.size, total: regions.length,
          activeRegions: [...inFlight], finishedRegions: [...finished], skippedRegions: [...skipped], overlay,
        });
      }
      await Promise.all(Array.from({ length: limit }, async (_, worker) => {
        while (next < regions.length && active()) {
          const region = regions[next++];
          inFlight.add(region.id);
          report();
          let translation;
          try {
            // The page's first request (of more than a word or two) shows the whole page and lists its
            // names for the glossary; the others show the bubbles around theirs, three on each side.
            const page = regions.filter((r) => r.page === region.page && (r === region || r.text));
            const at = page.indexOf(region);
            const words = region.text ? region.text.split(/\s+/).filter(Boolean).length : 0;
            const names = words > 2 && !namesAsked.has(region.page) && Boolean(namesAsked.add(region.page));
            const context = names ? page.filter((r) => r !== region).map((r) => r.text)
              : [...page.slice(Math.max(0, at - 3), at), ...page.slice(at + 1, at + 4)].map((r) => r.text);
            if (region.text) translation = await request('translate', {
              text: region.text, lane: opts.secondary && worker % 2 ? 'secondary' : 'main', series, names, context,
            });
          } catch (error) {
            pause = true;
            translationFailed = true;
            // The first reason, already in words the user can act on (rate limit, key, network).
            failureMessage ||= error.message || '';
          }
          if (!active()) return;
          inFlight.delete(region.id);
          finished.add(region.id);
          if (!translation || translation === '-') {
            skipped.add(region.id);
            report();
          } else {
            translated += 1;
            const { id, page, order, area, masks, patch, shape } = region;
            report({ id, page, order, area, masks, patch, shape, text: translation });
          }
        }
      }));
      if (!active()) return;
      if (translated) reader.completeTranslation(token);
      if (!pretranslation) {
        // Some bubbles failed: say why (even when others were translated), so the user can fix it.
        if (failureMessage) status(failureMessage);
        else if (translated) {
          // Say which language the page was read as, so a wrong guess can be set in the OCR menu.
          const language = opts.labels.finishedLanguage ? await request('pageLanguage').catch(() => '') : '';
          status(language ? opts.labels.finishedLanguage.replace('{0}', language) : opts.labels.finished);
        }
        else status(translationFailed && opts.labels.translationFailed ? opts.labels.translationFailed : opts.labels.noBubbles);
      }
    } catch (error) {
      pause = true;
      if (!pretranslation && active()) status(error.message || opts.labels.noImages);
    } finally {
      if (reader === bridge()) {
        const cancelled = pretranslation ? !reader.pretranslationActive(token) : reader.captureState(token) === 'cancelled';
        reader.finish({ token, cancelled, pause });
      }
    }
  }

  async function tick() {
    if (disposed) return;
    try {
      if (!preferences || Date.now() - lastRefresh > 2500) {
        preferences = await request('preferences');
        lastRefresh = Date.now();
      }
      const allowed = preferences.enabled && preferences.domains.some(domain => hostMatches(location.hostname, domain));
      if (!allowed) {
        bridge()?.dispose();
        opening = false;
        selectedAutoTurn = undefined;
        return;
      }

      if (!bridge()) {
        YMInstallMangaReader({ origin: location.origin, route: route() });
        bridge()?.showReader(labels());
        selectedAutoTurn = bridge()?.autoTurnState();
      }
      const reader = bridge();
      if (!reader) return;
      if (document.hasFocus() && !document.hidden && Date.now() - lastActive > 700) {
        lastActive = Date.now();
        if (await request('activity')) opening = true;
      }
      const action = reader.readerActionV5(labels());
      const autoTurn = reader.autoTurnState();
      if (autoTurn !== selectedAutoTurn) {
        selectedAutoTurn = autoTurn;
        await request('autoTurn', { value: autoTurn });
        preferences.labels.autoTurnDefault = autoTurn;
      }
      if (languageChanged && !foreground) {
        languageChanged = false;
        if (reader.forgetTranslations?.() === 'forgotten') opening = true;
      }
      if (action === 'loadMangaDexPages') {
        const id = chapter();
        if (id) request('index', { chapter: id }).then(index => reader.setMangaDexPages(index)).catch(() => {});
      } else if (action === 'chooseModel') {
        const key = reader.takeModelChoice(menuAction?.token);
        const chosen = menuAction && key && key !== 'null' ? await request('choose', { action: menuAction.action, key }) : false;
        menuAction = undefined;
        // A new source language: every kept translation was read in the old one. Drop them and
        // translate the visible pages again (once a translation still running has ended).
        if (chosen === 'language') languageChanged = true;
      } else if (action === 'selectOCR' || action === 'selectTranslator') {
        menuAction = { action, token: newToken() };
        const items = await request('choices', { action });
        const words = preferences?.labels || {};
        if (reader === bridge()) reader.showModelMenu({ ...menuAction, items, search: { placeholder: words.sourceSearch, empty: words.sourceSearchEmpty } });
      } else if (action === 'pretranslate' && !background) {
        background = translatePages(action).finally(() => { background = null; });
      } else if (!foreground && (opening || ['begin', 'auto', 'manual'].includes(action))) {
        opening = false;
        foreground = translatePages(['auto', 'manual'].includes(action) ? action : 'begin').finally(() => { foreground = null; });
      }
    } catch {
      // The desktop app can be restarted or the extension can still be waiting to be connected.
      lastRefresh = Date.now();
    } finally {
      if (!disposed) timer = setTimeout(tick, preferences ? 240 : 2000);
    }
  }

  tick();
  return {
    open() { opening = true; },
    stop() {
      disposed = true;
      clearTimeout(timer);
      bridge()?.dispose();
    },
  };
};
