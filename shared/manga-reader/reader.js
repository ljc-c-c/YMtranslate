//! The one source of the manga reader that runs in the page, for the Mac app, the Windows browser
//! extension and the iOS app. `node shared/manga-reader/generate.mjs` writes each app's copy; lines
//! between `//#if <platform>` … `//#endif` go to those platforms only, and `//!` lines to none.
//#if windows
// Ported from YMtranslate macOS MangaDexReader.js (GPL-3.0).
 globalThis.YMInstallMangaReader = (scope => {
//#else
(scope => {
//#endif
    const pageRoute = () => location.pathname + location.search + location.hash;
    const onPage = () => location.origin === scope.origin && pageRoute() === scope.route;
    if (!onPage()) return 'wrongPage';
    const styleID = 'ym-reader-style-@STYLE_HASH@';
    const previousReader = window.__ymMangaDex;
    if (previousReader?.styleID === styleID && previousReader.document?.origin === scope.origin &&
        previousReader.document?.route === scope.route) return 'ready';
    if (previousReader?.styleID?.startsWith('ym-reader-style-') && typeof previousReader.dispose === 'function') {
        previousReader.dispose();
    } else if (location.hostname === 'mangadex.org' && previousReader?.styleID?.startsWith('ym-reader-style-')) {
        // Clear controls from earlier MangaDex-only previews in an already open chapter.
        const token = 'replace-reader';
        previousReader.begin?.({token, route: location.pathname});
        previousReader.finish?.(token);
        document.getElementById('ym-reader-tools')?.remove();
        document.getElementById('ymtranslate-reader-button')?.remove();
        document.getElementById(previousReader.styleID)?.remove();
    }

    const chunkSize = 192_000;
    const pageTurnDelay = 350;
    const unitArea = {x: 0, y: 0, width: 1, height: 1};
    const mangaDexChapter = location.protocol === 'https:' && /^(?:www\.)?mangadex\.org$/.test(location.hostname)
        ? /^\/chapter\/([\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12})(?:\/|$)/i
            .exec(location.pathname)?.[1]?.toLowerCase()
        : undefined;
    let capture;
    // Background pretranslation runs in its own slot, alongside work on the visible pages.
    let background;
    let autoTurnRestored = false;
    let layer;
    let hovered;
    // Every translated bubble shows its retranslate / adjust buttons (touch screens have no hover).
    let fixingBubbles = false;
    let fadingLayer;
    let notice;
    let noticeTimer;
    let toolbar;
    const dockStorageKey = 'ym-reader-dock-pos-v1';
//#if ios
    // iPhone/iPad: the phone layer (MangaReaderMobile.js) places the card; no desktop dock dragging,
    // edge snapping or auto-hide, which misfire under a finger.
    let dockPos = null;
//#else
    let dockPos;
//#endif
    let dockHovered = false;
    let dockDragging = false;
    let dockHideTimer;
    let dockSnapHint;
    let modelMenu;
    let modelChoice;
    let labels;
    let currentTheme = 'manga-ink';
    let currentAppearance = 'system';
    let pendingClick;
    let stylesheet;
    let sessionOpen = false;
    let automaticToolbar = false;
    let autoTranslate = false;
    let pageTurn;
    let mangaDexIndex;
    let deferredMangaDexIndex;
    let nextMangaDexIndexRequest = 0;
//#if ios
    let dismissed = false;
//#endif
    let cacheObserver;
    let readyMode = 'locate';
    let canSupplement = false;
    let nextInlineImage = 0;
    const pageRegions = new Map();
    const translatedSections = new Set();
    const reviewedSections = new Set();
    const automaticallyAttempted = new Set();
    const cancelledSections = new Set();
    const cancelledTokens = new Set();
    let cancelledPendingManual = false;
    const pretranslationAttempted = new Set();
    // Failed background pages: retried after the reader moves on, a few times at most.
    const pretranslationFailures = new Map();
    const pretranslationRetries = 3;
    // Pages per background job. Translation slots stay busy across pages, and each page is saved, in
    // reading order, as soon as all of its bubbles are back.
    const pretranslationBatch = 3;
    const originalPages = new Set();
    const inlineImages = new WeakMap();
    const lifecycle = new AbortController();

    const sourceOf = image => image.currentSrc || image.src;
    const current = request => onPage() && request?.route === scope.route;
    const attached = page => page.mangaDexPage ? Boolean(mangaDexIndex?.files[page.mangaDexPage - 1]) :
        page.image.isConnected && page.image.src === page.src &&
        page.image.srcset === page.srcset && sourceOf(page.image) === page.source &&
        (page.fingerprint === undefined || canvasFingerprint(page.image) === page.fingerprint);

    const mangaDexKey = number => `mangadex:${mangaDexChapter}:${number}`;

    // Canvas viewers (Bilibili Manga) draw each page on a <canvas>. One the page can read stands in for an
    // image, known by a fingerprint of what it shows, so a page redrawn in place counts as a new page.
    // A fingerprint is '' for a blank canvas and null for one the page may not read (another site's images).
    function canvasFingerprint(canvas) {
        try {
            const probe = document.createElement('canvas');
            probe.width = probe.height = 12;
            const context = probe.getContext('2d', {willReadFrequently: true});
            context.drawImage(canvas, 0, 0, 12, 12);
            const data = context.getImageData(0, 0, 12, 12).data;
            let hash = 2166136261, low = 255, high = 0;
            for (let index = 0; index < data.length; index += 4) {
                const tone = (data[index] * 3 + data[index + 1] * 6 + data[index + 2]) / 10;
                low = Math.min(low, tone);
                high = Math.max(high, tone);
                hash = Math.imul(hash ^ data[index] ^ (data[index + 1] << 8) ^ (data[index + 2] << 16), 16777619);
            }
            return high - low < 8 ? '' : (hash >>> 0).toString(36);
        } catch {
            return null;
        }
    }

    function canvasPage(canvas) {
        if (!('naturalWidth' in canvas)) {
            const fields = {naturalWidth: () => canvas.width, naturalHeight: () => canvas.height, complete: () => true,
                currentSrc: () => '', src: () => '', srcset: () => '', alt: () => ''};
            for (const [name, get] of Object.entries(fields)) Object.defineProperty(canvas, name, {get, configurable: true});
        }
        return canvas;
    }

    function mangaDexPageNumber(image) {
        if (!mangaDexChapter) return 0;
        const source = sourceOf(image);
        if (mangaDexIndex && /^https?:/.test(source)) {
            const filename = new URL(source).pathname.split('/').pop();
            const number = mangaDexIndex.numbers.get(filename);
            if (number) return number;
        }
        // The reader shows blob images; their alt is the chapter file name, which starts with the page number.
        const fromFile = /^(\d{1,4})-[0-9a-f]{16,}/i.exec(image.alt.trim())?.[1];
        if (fromFile) return Number(fromFile);
        return pageNumber(image);
    }

    function currentReaderPages() {
        const images = currentImages();
        const routePage = mangaDexChapter && images.length === 1
            ? Number(location.pathname.split('/')[3] || new URLSearchParams(location.search).get('page') || 1)
            : 0;
        return images.map(image => readerPage(image, routePage));
    }

    function readerPage(image, routePage = 0) {
        const source = sourceOf(image);
        const chapterPage = mangaDexPageNumber(image) || routePage;
        if (chapterPage > 0 && Number.isSafeInteger(chapterPage)) {
            return {image, source, src: image.src, srcset: image.srcset,
                key: mangaDexKey(chapterPage), number: chapterPage};
        }
        let identity = source;
        const fingerprint = image instanceof HTMLCanvasElement ? canvasFingerprint(image) : undefined;
        if (fingerprint) identity = `canvas:${fingerprint}`;
        // ZebraCk uses a stable page number even when the reader re-creates the image URL.
        const hasNumberedPages = location.hostname === 'zebrack-comic.shueisha.co.jp' || /^(?:blob|data):/.test(source);
        const number = hasNumberedPages && /^page[\s_-]*(\d+)$/i.exec(image.alt.trim())?.[1];
        if (number) {
            identity = `numbered-page:${number}`;
        } else if (source.startsWith('data:')) {
            // Keep anonymous inline images identifiable without retaining their bytes in the cache.
            const previous = inlineImages.get(image);
            const currentInline = previous?.source === source ? previous : {source, id: ++nextInlineImage};
            inlineImages.set(image, currentInline);
            identity = `inline-image:${currentInline.id}`;
        }
        const key = `${image.naturalWidth}x${image.naturalHeight}:${identity}`;
        return {image, source, src: image.src, srcset: image.srcset, key, number: pageNumber(image), fingerprint};
    }

    function visibleBounds(image, rect = image.getBoundingClientRect()) {
        if (rect.width < 140 || rect.height < 180 || getComputedStyle(image).visibility !== 'visible') return null;
        let left = Math.max(rect.left, 0), top = Math.max(rect.top, 0);
        let right = Math.min(rect.right, innerWidth), bottom = Math.min(rect.bottom, innerHeight);
        for (let parent = image.parentElement; parent && parent !== document.body; parent = parent.parentElement) {
            const style = getComputedStyle(parent);
            if (style.overflowX === 'visible' && style.overflowY === 'visible') continue;
            const frame = parent.getBoundingClientRect();
            const x = frame.left + parent.clientLeft, y = frame.top + parent.clientTop;
            if (style.overflowX !== 'visible') {
                left = Math.max(left, x);
                right = Math.min(right, x + parent.clientWidth);
            }
            if (style.overflowY !== 'visible') {
                top = Math.max(top, y);
                bottom = Math.min(bottom, y + parent.clientHeight);
            }
        }
        if (right - left < 60 || bottom - top < 55) return null;
        return {left, top, right, bottom, area: (right - left) * (bottom - top)};
    }

    function shareSpread(a, b) {
        const horizontalOverlap = Math.min(a.right, b.right) - Math.max(a.left, b.left);
        const verticalOverlap = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top);
        return horizontalOverlap <= 0.10 * Math.min(a.width, b.width) &&
            verticalOverlap >= 0.50 * Math.min(a.height, b.height);
    }

    function currentImages() {
        const mangaDexChapter = location.hostname === 'mangadex.org' && location.pathname.startsWith('/chapter/');
        const candidates = [...document.images].filter(image =>
            image.complete && image.naturalWidth >= (mangaDexChapter ? 360 : 240) &&
            image.naturalHeight >= (mangaDexChapter ? 400 : 240)
        ).map(image => {
            const rect = image.getBoundingClientRect();
            return {image, rect, area: visibleBounds(image, rect)?.area ?? 0,
                readerImage: mangaDexChapter &&
                    (/^page\s*\d/i.test(image.alt) || /^blob:|\/data(?:-saver)?\//.test(sourceOf(image)))};
        }).filter(candidate => candidate.area > 0);
        if (!mangaDexChapter) {
            // A page drawn on canvas: read it when the page may, and never take a smaller picture beside an
            // unreadable one (a thumbnail next to a protected viewer) for the page.
            let unreadable = 0;
            for (const canvas of document.querySelectorAll('canvas')) {
                if (canvas.width < 240 || canvas.height < 240) continue;
                const rect = canvas.getBoundingClientRect();
                const area = visibleBounds(canvas, rect)?.area ?? 0;
                if (!area) continue;
                const fingerprint = canvasFingerprint(canvas);
                if (fingerprint === null) unreadable = Math.max(unreadable, area);
                else if (fingerprint) candidates.push({image: canvasPage(canvas), rect, area, readerImage: false});
            }
            if (unreadable && candidates.every(candidate => candidate.area < unreadable)) return [];
        }
        const ranked = candidates.sort((a, b) => Number(b.readerImage) - Number(a.readerImage) || b.area - a.area);
        const [first, ...others] = ranked;
        if (!first) return [];
        const partner = others.find(candidate => candidate.readerImage === first.readerImage &&
            candidate.area >= first.area * 0.10 && shareSpread(first.rect, candidate.rect));
        if (partner) return [first.image, partner.image];
        const stacked = others.filter(candidate => {
            const rect = candidate.rect;
            const main = first.rect;
            const overlap = Math.min(rect.right, main.right) - Math.max(rect.left, main.left);
            const vertical = Math.min(rect.bottom, main.bottom) - Math.max(rect.top, main.top);
            return overlap >= 0.7 * Math.max(rect.width, main.width) &&
                vertical <= 0.05 * Math.min(rect.height, main.height);
        });
        return [first, ...stacked].map(candidate => candidate.image);
    }

    function stripCount(page) {
        const image = page.image;
        if (image.naturalHeight <= 2500 || image.naturalHeight / image.naturalWidth < 2.4) return 1;
        return Math.ceil(image.naturalHeight / Math.min(1700, image.naturalWidth * 1.35));
    }

    function pageSections(page, first, last) {
        const count = stripCount(page);
        if (count === 1) {
            return [{...page, section: page.key}];
        }
        const step = 1 / count;
        const sections = [];
        for (let index = first; index < Math.min(count, last); index++) {
            const top = index * step;
            const bottom = (index + 1) * step;
            const start = Math.max(0, top - 0.18 * step);
            const end = Math.min(1, bottom + 0.18 * step);
            const area = {x: 0, y: start, width: 1, height: end - start};
            const owned = {x: 0, y: (top - start) / area.height, width: 1, height: step / area.height};
            sections.push({...page, section: `${page.key}:strip:${index}`, strip: index, area, owned});
        }
        return sections;
    }

    function visibleSections(page) {
        if (page.number && mangaDexChapter && translatedSections.has(page.key)) return [{...page, section: page.key}];
        const count = stripCount(page);
        if (count === 1) return pageSections(page, 0, 1);
        const rect = paintedRect(page.image);
        const bounds = visibleBounds(page.image);
        if (!bounds) return [];
        const first = Math.max(0, Math.floor((bounds.top - rect.top) / rect.height * count));
        const last = Math.ceil((bounds.bottom - rect.top) / rect.height * count);
        return pageSections(page, first, last);
    }

    function isReadingPage(request) {
        if (request.pretranslation) {
            if (!current(request) || !autoTranslate || document.hidden || !request.pages.every(attached)) return false;
            return pretranslationStillUseful(request);
        }
        const readingPages = request.readingPages ?? request.pages;
        if (!current(request) || !readingPages.every(attached)) return false;
        const [primary] = currentImages();
        return readingPages.some(page => page.image === primary);
    }

    function updateReaderButton() {
        if (!toolbar) return;
        const phase = current(capture) && !capture.pretranslation ? capture.phase : undefined;
        const visibleBg = !phase ? visibleBackgroundTargets() : [];
        const isOpen = toolbar.root.matches(':popover-open');
        if (!sessionOpen && isOpen) toolbar.root.hidePopover();
        if (toolbar.root.hidden === sessionOpen) toolbar.root.hidden = !sessionOpen;
        if (!sessionOpen) return;

        const drawing = phase === 'drawing';
        const working = Boolean((phase && !drawing) || visibleBg.length);
        const activePhase = phase ?? (visibleBg.length ? background.phase : undefined);
        const mode = drawing ? 'submit' : activePhase === 'scanning' ? 'scanning' : working ? 'translating' : readyMode;
        if (toolbar.primary.dataset.mode !== mode) {
            toolbar.primary.dataset.mode = mode;
            toolbar.icon.replaceChildren(icon(mode));
        }
//#if windows
        labelControl(toolbar.primary, toolbar.label, mode);
//#else
        if (toolbar.label.textContent !== labels[mode]) toolbar.label.textContent = labels[mode];
//#endif
        toolbar.primary.dataset.busy = String(working);
        toolbar.primary.disabled = working || Boolean(pendingClick) || (drawing && !capture.items.length);
        toolbar.primary.hidden = working;
        toolbar.add.hidden = drawing || working || !canSupplement;
        const translatedHere = !drawing && !working && canSupplement && readyMode !== 'locate' &&
            Boolean(layer?.targets.size);
        toolbar.redo.hidden = !translatedHere;
        toolbar.redo.disabled = Boolean(pendingClick);
        toolbar.fix.hidden = !translatedHere;
        toolbar.fix.setAttribute('aria-pressed', String(fixingBubbles));
        toolbar.add.disabled = Boolean(pendingClick);
        toolbar.cancel.hidden = !drawing && !working;
        toolbar.undo.hidden = !drawing || Boolean(capture.replacementID) || !capture.items.length;
        const undoText = labels.undo || '撤销';
        if (toolbar.undo.title !== undoText) {
            toolbar.undo.title = undoText;
            toolbar.undo.setAttribute('aria-label', undoText);
        }
        toolbar.cancel.dataset.mode = drawing ? 'cancel' : 'stop';
//#if windows
        labelControl(toolbar.cancel, toolbar.cancelLabel, drawing || !labels.cancelTranslation ? 'cancel' : 'cancelTranslation');
        // While drawing, 取消 is an icon beside ↶ and the page-turn switch steps aside, so the row stays
        // as narrow as before.
        const cancelText = toolbar.cancelLabel.textContent;
        if (toolbar.cancel.getAttribute('aria-label') !== cancelText) toolbar.cancel.setAttribute('aria-label', cancelText);
//#elif ios
        const cancelText = drawing ? labels.cancel : (labels.cancelTranslation || labels.cancel);
        if (toolbar.cancelLabel.textContent !== cancelText) toolbar.cancelLabel.textContent = cancelText;
        // The page-turn switch steps aside while drawing boxes.
//#else
        const cancelText = drawing ? labels.cancel : (labels.cancelTranslation || labels.cancel);
        if (toolbar.cancelLabel.textContent !== cancelText) toolbar.cancelLabel.textContent = cancelText;
        // While drawing, 取消 is an icon beside ↶ and the page-turn switch steps aside, so the row stays
        // as narrow as before.
        if (toolbar.cancel.title !== cancelText) {
            toolbar.cancel.title = cancelText;
            toolbar.cancel.setAttribute('aria-label', cancelText);
        }
//#endif
        toolbar.autoTurn.parentElement.hidden = drawing;
        toolbar.close.hidden = automaticToolbar || working;
        toolbar.autoTurn.checked = autoTranslate;
        toolbar.models.hidden = Boolean(activePhase);
        if (modelMenu && toolbar.models.hidden) closeModelMenu(false);
        updateAheadStatus(activePhase);
        toolbar.ocrModel.disabled = toolbar.translationModel.disabled = Boolean(pendingClick);
        toolbar.detail.hidden = !activePhase;
        toolbar.root.dataset.phase = drawing ? 'drawing' : working ? 'working' : 'idle';
        if (layer) {
            layer.node.toggleAttribute('data-drawing', drawing && !capture.replacementID);
            layer.node.toggleAttribute('data-fixing', fixingBubbles && !drawing && !working);
            const replacementID = capture?.replacementID;
            if (layer.replacementID !== replacementID) {
                layer.replacementID = replacementID;
                for (const target of layer.targets.values()) {
                    target.group.toggleAttribute('data-adjusting', target.bubble.id === replacementID);
                }
            }
        }
        if (drawing) {
            const hint = capture.replacementID ? labels.adjust : labels.draw;
            if (toolbar.message.textContent !== hint) toolbar.message.textContent = hint;
            setCount(!capture.replacementID && capture.items.length ? String(capture.items.length) : '');
            toolbar.meter.hidden = true;
        } else if (phase) {
            const progress = capture.progress;
//#if windows
            const message = progress?.text || shortLabel(phase === 'scanning' ? 'scanning' : 'translating');
//#else
            const message = progress?.text || (phase === 'scanning' ? labels.scanning : labels.translating);
//#endif
            if (toolbar.message.textContent !== message) toolbar.message.textContent = message;
            setCount(progress?.total ? `${progress.completed}/${progress.total}` : '');
            toolbar.meter.hidden = false;
            const ratio = progress?.total ? progress.completed / progress.total : 0;
            toolbar.bar.style.width = `${Math.max(0, Math.min(1, ratio)) * 100}%`;
            toolbar.meter.classList.toggle('ym-waiting', ratio === 0);
        } else if (visibleBg.length) {
            const indices = new Set(visibleBg.map(target => target.index));
            const own = background.phase === 'translating' && background.located
                ? background.located.filter(region => indices.has(region.page))
                : [];
            const completed = own.filter(region => background.finished?.has(region.id)).length;
            const total = own.length;
            const message = background.phase === 'scanning'
//#if windows
                ? shortLabel('scanning')
                : (background.progress?.text || shortLabel('translating'));
//#else
                ? labels.scanning
                : (background.progress?.text || labels.translating);
//#endif
            if (toolbar.message.textContent !== message) toolbar.message.textContent = message;
            setCount(total ? `${completed}/${total}` : '');
            toolbar.meter.hidden = false;
            const ratio = total ? completed / total : 0;
            toolbar.bar.style.width = `${Math.max(0, Math.min(1, ratio)) * 100}%`;
            toolbar.meter.classList.toggle('ym-waiting', ratio === 0);
        }
        if (!isOpen) {
            toolbar.root.showPopover();
            applyDockPosition(true);
        } else {
            applyDockPosition();
        }
        if (drawing) showDock();
        else if (canDockAutoHide() && toolbar.root.dataset.peek !== 'hidden') scheduleDockHide(320);
    }

    const svgNS = 'http://www.w3.org/2000/svg';
    const icons = {
        locate: [['path', {d: 'M4 8.5V5.5A1.5 1.5 0 0 1 5.5 4h3M15.5 4h3A1.5 1.5 0 0 1 20 5.5v3M20 15.5v3a1.5 1.5 0 0 1-1.5 1.5h-3M8.5 20h-3A1.5 1.5 0 0 1 4 18.5v-3'}],
            ['path', {d: 'M7.5 12h9', class: 'ym-icon-beam'}]],
        restore: [['path', {d: 'M9 14.5 4 9.5l5-5M4.5 9.5h10a5.5 5.5 0 0 1 0 11H11'}]],
        cached: [['path', {d: 'M2 12S6 6 12 6s10 6 10 6-4 6-10 6S2 12 2 12Z'}],
            ['circle', {cx: 12, cy: 12, r: 2.5}]],
        retry: [['path', {d: 'M20 8.5v-4m0 4h-4m4 0a8 8 0 1 0 0 6'}]],
        edit: [['path', {d: 'M4 8V4h4m8 0h4v4m0 8v4h-4m-8 0H4v-4M8 16l1-4 6-6 3 3-6 6z'}]],
        add: [['path', {d: 'M12 5v14M5 12h14'}]],
        submit: [['path', {d: 'm5 12 5 5 9-10'}]],
        cancel: [['path', {d: 'M6.5 6.5l11 11M17.5 6.5l-11 11'}]],
        undo: [['path', {d: 'M9 14.5 4 9.5l5-5M4.5 9.5h10a5.5 5.5 0 0 1 0 11H11'}]]
    };

    function icon(name) {
        if (!icons[name]) {
            const spinner = document.createElement('span');
            spinner.className = 'ym-spinner';
            return spinner;
        }
        const svg = document.createElementNS(svgNS, 'svg');
        svg.setAttribute('viewBox', '0 0 24 24');
        svg.setAttribute('aria-hidden', 'true');
        for (const [tag, attributes] of icons[name]) {
            const shape = document.createElementNS(svgNS, tag);
            for (const [key, value] of Object.entries(attributes)) shape.setAttribute(key, String(value));
            svg.append(shape);
        }
        return svg;
    }

    function setCount(text) {
        const node = toolbar.count;
        if (node.textContent === text) return;
        node.textContent = text;
        node.classList.remove('ym-bump');
        void node.offsetWidth;
        node.classList.add('ym-bump');
    }

    function ensureStyles() {
        if (stylesheet) return;
        stylesheet = new CSSStyleSheet();
        stylesheet.replaceSync(`
#ym-reader-tools, .ym-reader-preview, .ym-reader-layer, .ym-reader-notice, .ym-model-menu, .ym-dock-snap-hint {
    --ym-ink: #121212; --ym-paper: #fffdf6; --ym-tone: #ece6d6; --ym-accent: #ff4a24;
    --ym-accent-soft: #ff8a6b; --ym-manual: #2a63ff; --ym-done: #13a36b;
    --ym-spring: cubic-bezier(.2, 1.45, .4, 1); --ym-out: cubic-bezier(.22, 1, .36, 1);
    font-family: ui-rounded, "SF Pro Rounded", system-ui, -apple-system, "PingFang SC", sans-serif;
}
#ym-reader-tools [hidden], #ym-reader-tools[hidden] { display: none !important; }

/* Floating dock: a paper panel inked like a manga frame. */
#ym-reader-tools {
//#if windows
    position: fixed; inset: auto 22px 22px auto; margin: 0; width: min(304px, calc(100vw - 34px));
//#else
    position: fixed; inset: auto 22px 22px auto; margin: 0; width: max-content; max-width: calc(100vw - 24px);
//#endif
    box-sizing: border-box; color: var(--ym-ink); background: var(--ym-paper);
    border: 2px solid var(--ym-ink); border-radius: 16px; padding: 8px;
    box-shadow: 5px 5px 0 var(--ym-ink);
    display: flex; flex-direction: column; align-items: stretch; gap: 8px;
    font-size: 13px; line-height: 1.35; isolation: isolate; overflow: hidden;
    touch-action: none; user-select: none; cursor: grab;
    animation: ym-dock-in .5s var(--ym-spring) both;
    transition: box-shadow .25s var(--ym-out), transform .24s var(--ym-out), border-radius .2s ease, border-color .18s ease;
}
#ym-reader-tools[data-placed="true"] { animation: none; }
#ym-reader-tools[data-dragging="true"] {
    cursor: grabbing !important; animation: none !important; transition: box-shadow .15s ease, border-color .15s ease !important;
}
#ym-reader-tools[data-snap-preview] {
    border-color: var(--ym-accent);
    box-shadow: 5px 5px 0 var(--ym-accent);
}
#ym-reader-tools::backdrop { pointer-events: none; }
#ym-reader-tools::before {
    content: ""; position: absolute; z-index: -1; right: -6px; top: -6px; width: 120px; height: 70px;
    background: radial-gradient(circle, #12121226 1.1px, transparent 1.5px) 0 0 / 6px 6px;
    -webkit-mask-image: radial-gradient(ellipse at 100% 0, #000 10%, transparent 70%);
    mask-image: radial-gradient(ellipse at 100% 0, #000 10%, transparent 70%);
    pointer-events: none;
}
#ym-reader-tools[data-phase="working"] { box-shadow: 5px 5px 0 var(--ym-accent); }
#ym-reader-tools[data-phase="drawing"] { box-shadow: 5px 5px 0 var(--ym-manual); }
#ym-reader-tools .ym-drag-grip {
    position: relative; display: flex; align-items: center; justify-content: center;
    min-height: 14px; margin: -3px 0 -3px; cursor: grab; flex: none;
}
#ym-reader-tools .ym-drag-grip::before {
    content: ""; width: 34px; height: 3.5px; border-radius: 99px; background: #12121238;
    transition: background-color .16s ease, width .16s var(--ym-out);
}
#ym-reader-tools .ym-drag-grip:hover::before, #ym-reader-tools[data-dragging="true"] .ym-drag-grip::before {
    background: #12121280; width: 44px;
}

#ym-reader-tools > :not(.ym-edge-tab) { transition: opacity .16s ease; }

/* Docked to browser border: flush edge and auto-hide to an unmistakable pull-tab until hovered. */
#ym-reader-tools[data-edge="right"] {
    border-top-right-radius: 0; border-bottom-right-radius: 0; border-right: 0;
    box-shadow: -4px 4px 0 var(--ym-ink);
}
#ym-reader-tools[data-edge="left"] {
    border-top-left-radius: 0; border-bottom-left-radius: 0; border-left: 0;
    box-shadow: 4px 4px 0 var(--ym-ink);
}
#ym-reader-tools[data-edge="top"] {
    border-top-left-radius: 0; border-top-right-radius: 0; border-top: 0;
    box-shadow: 0 5px 0 var(--ym-ink);
}
#ym-reader-tools[data-edge="bottom"] {
    border-bottom-left-radius: 0; border-bottom-right-radius: 0; border-bottom: 0;
    box-shadow: 0 -4px 0 var(--ym-ink);
}
#ym-reader-tools[data-edge="right"][data-phase="working"] { box-shadow: -4px 4px 0 var(--ym-accent); }
#ym-reader-tools[data-edge="left"][data-phase="working"] { box-shadow: 4px 4px 0 var(--ym-accent); }
#ym-reader-tools[data-edge="top"][data-phase="working"] { box-shadow: 0 5px 0 var(--ym-accent); }
#ym-reader-tools[data-edge="bottom"][data-phase="working"] { box-shadow: 0 -4px 0 var(--ym-accent); }
#ym-reader-tools[data-edge="right"][data-phase="drawing"] { box-shadow: -4px 4px 0 var(--ym-manual); }
#ym-reader-tools[data-edge="left"][data-phase="drawing"] { box-shadow: 4px 4px 0 var(--ym-manual); }
#ym-reader-tools[data-edge="top"][data-phase="drawing"] { box-shadow: 0 5px 0 var(--ym-manual); }
#ym-reader-tools[data-edge="bottom"][data-phase="drawing"] { box-shadow: 0 -4px 0 var(--ym-manual); }

#ym-reader-tools[data-edge="right"][data-peek="hidden"] { transform: translateX(calc(100% - 28px)); cursor: pointer; }
#ym-reader-tools[data-edge="left"][data-peek="hidden"] { transform: translateX(calc(-100% + 28px)); cursor: pointer; }
#ym-reader-tools[data-edge="top"][data-peek="hidden"] { transform: translateY(calc(-100% + 28px)); cursor: pointer; }
#ym-reader-tools[data-edge="bottom"][data-peek="hidden"] { transform: translateY(calc(100% - 28px)); cursor: pointer; }
#ym-reader-tools[data-peek="hidden"] > :not(.ym-edge-tab) { opacity: 0; pointer-events: none; }

/* Pull-tab revealed inside the 28px visible edge strip when collapsed. */
#ym-reader-tools .ym-edge-tab {
    position: absolute; z-index: 4; pointer-events: none; opacity: 0;
    display: flex; align-items: center; justify-content: center; gap: 6px;
    color: var(--ym-ink); transition: opacity .18s ease;
}
#ym-reader-tools[data-peek="hidden"] .ym-edge-tab { opacity: 1; }
#ym-reader-tools[data-edge="right"] .ym-edge-tab { inset: 0 auto 0 0; width: 28px; flex-direction: column; }
#ym-reader-tools[data-edge="left"] .ym-edge-tab { inset: 0 0 0 auto; width: 28px; flex-direction: column; }
#ym-reader-tools[data-edge="top"] .ym-edge-tab { inset: auto 0 0 0; height: 28px; flex-direction: row; }
#ym-reader-tools[data-edge="bottom"] .ym-edge-tab { inset: 0 0 auto 0; height: 28px; flex-direction: row; }
#ym-reader-tools .ym-edge-tab svg {
    width: 15px; height: 15px; fill: none; stroke: currentColor; stroke-width: 2.6;
    stroke-linecap: round; stroke-linejoin: round;
}
#ym-reader-tools[data-edge="right"] .ym-edge-tab svg { transform: rotate(180deg); }
#ym-reader-tools[data-edge="top"] .ym-edge-tab svg { transform: rotate(90deg); }
#ym-reader-tools[data-edge="bottom"] .ym-edge-tab svg { transform: rotate(-90deg); }
#ym-reader-tools .ym-edge-dot {
    width: 7px; height: 7px; border-radius: 50%; background: var(--ym-ink); opacity: .55; flex: none;
    transition: background-color .2s ease, opacity .2s ease;
}
#ym-reader-tools[data-phase="working"] .ym-edge-dot {
    background: var(--ym-accent); opacity: 1; animation: ym-edge-pulse 1.1s ease-in-out infinite;
}
#ym-reader-tools[data-phase="drawing"] .ym-edge-dot { background: var(--ym-manual); opacity: 1; }
@keyframes ym-edge-pulse { 50% { transform: scale(1.35); opacity: .6; } }

/* Live edge snap preview shown while dragging near a browser border. */
.ym-dock-snap-hint {
    position: fixed; inset: auto; margin: 0; padding: 0; border: 0; background: transparent;
    pointer-events: none; overflow: visible; z-index: 1009;
    display: flex; align-items: center; justify-content: center;
    animation: ym-rise .16s var(--ym-out) both;
}
.ym-dock-snap-hint::backdrop { pointer-events: none; }
.ym-dock-snap-hint .ym-snap-rail {
    position: absolute; inset: 0; box-sizing: border-box;
    background: color-mix(in srgb, var(--ym-accent) 16%, var(--ym-paper));
    border: 2px dashed var(--ym-accent);
}
.ym-dock-snap-hint[data-side="right"] .ym-snap-rail { border-right: 0; border-radius: 14px 0 0 14px; }
.ym-dock-snap-hint[data-side="left"] .ym-snap-rail { border-left: 0; border-radius: 0 14px 14px 0; }
.ym-dock-snap-hint[data-side="top"] .ym-snap-rail { border-top: 0; border-radius: 0 0 14px 14px; }
.ym-dock-snap-hint[data-side="bottom"] .ym-snap-rail { border-bottom: 0; border-radius: 14px 14px 0 0; }
.ym-dock-snap-hint .ym-snap-pill {
    position: relative; display: inline-flex; align-items: center; gap: 6px;
    padding: 6px 12px; white-space: nowrap;
    font: 800 12px/1.2 ui-rounded, "SF Pro Rounded", system-ui, -apple-system, "PingFang SC", sans-serif;
    color: var(--ym-ink); background: var(--ym-paper);
    border: 2px solid var(--ym-ink); border-radius: 999px; box-shadow: 3px 3px 0 var(--ym-accent);
}
.ym-dock-snap-hint[data-side="right"] .ym-snap-pill { transform: translateX(calc(-50% - 20px)); }
.ym-dock-snap-hint[data-side="left"] .ym-snap-pill { transform: translateX(calc(50% + 20px)); }
.ym-dock-snap-hint[data-side="top"] .ym-snap-pill { transform: translateY(calc(50% + 18px)); }
.ym-dock-snap-hint[data-side="bottom"] .ym-snap-pill { transform: translateY(calc(-50% - 18px)); }
.ym-dock-snap-hint .ym-snap-pill svg {
    width: 13px; height: 13px; flex: none; fill: none; stroke: var(--ym-accent); stroke-width: 2.6;
    stroke-linecap: round; stroke-linejoin: round;
}
.ym-dock-snap-hint[data-side="left"] .ym-snap-pill svg { transform: rotate(180deg); }
.ym-dock-snap-hint[data-side="top"] .ym-snap-pill svg { transform: rotate(-90deg); }
.ym-dock-snap-hint[data-side="bottom"] .ym-snap-pill svg { transform: rotate(90deg); }

//#if windows
#ym-reader-tools .ym-actions { display: flex; gap: 6px; align-items: center; justify-content: flex-end; flex-wrap: wrap; }
//#else
#ym-reader-tools .ym-actions { display: flex; gap: 6px; align-items: center; justify-content: flex-end; flex-wrap: nowrap; }
//#endif
#ym-reader-tools .ym-model-actions {
    display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); grid-auto-flow: column; gap: 6px;
    align-items: center; padding-block-end: 7px; border-block-end: 1px solid var(--ym-tone);
}
#ym-reader-tools .ym-model-actions button:not(.ym-secondary) {
    min-width: 0; height: auto; padding: 6px 7px; white-space: normal; line-height: 1.2;
    font-weight: 700; border-width: 1px; border-radius: 7px; box-shadow: none; /* ui-standard: allow model picker uses the input radius */
}
#ym-reader-tools .ym-model-actions button:not(.ym-secondary)::after {
    content: ""; flex: none; width: 5px; height: 5px; margin-block-start: -2px;
    border: solid currentColor; border-width: 0 1.5px 1.5px 0; transform: rotate(45deg);
}
#ym-reader-tools .ym-auto-turn {
    display: inline-flex; align-items: center; gap: 7px; min-height: 36px;
    margin-inline-end: auto; padding-inline: 3px 6px; cursor: pointer;
//#if windows
    font-size: 12px; font-weight: 700;
//#else
    font-size: 13px; font-weight: 700; white-space: nowrap;
//#endif
}
#ym-reader-tools .ym-auto-turn input {
//#if windows
    appearance: auto; flex: none; inline-size: 18px; block-size: 18px; margin: 0;
//#else
    appearance: auto; inline-size: 18px; block-size: 18px; margin: 0;
//#endif
    accent-color: var(--ym-ink); cursor: pointer;
}
#ym-reader-tools .ym-auto-turn input:focus-visible {
    outline: 2px solid var(--ym-manual); outline-offset: 3px;
}
//#if windows
#ym-reader-tools .ym-detail { display: grid; gap: 8px; padding: 3px 5px 1px; overflow-wrap: anywhere; }
//#else
#ym-reader-tools .ym-detail { display: grid; gap: 8px; padding: 3px 5px 1px; min-width: 214px; }
//#endif
#ym-reader-tools .ym-detail:not([hidden]), #ym-reader-tools .ym-actions:not([hidden]) {
    animation: ym-rise .32s var(--ym-out) both;
}
#ym-reader-tools .ym-status { display: flex; gap: 14px; align-items: center; justify-content: space-between; }
#ym-reader-tools .ym-status > span:first-child { font-weight: 700; letter-spacing: .01em; }
#ym-reader-tools .ym-count {
    display: inline-block; min-width: 1.4em; text-align: right;
    font: 900 16px/1 ui-rounded, system-ui, sans-serif; font-variant-numeric: tabular-nums;
    color: var(--ym-accent); -webkit-text-stroke: .3px var(--ym-ink);
}
#ym-reader-tools .ym-count.ym-bump { animation: ym-bump .42s var(--ym-spring); }

/* Progress: inked capsule filled with moving screentone. */
#ym-reader-tools .ym-meter {
    position: relative; height: 10px; overflow: hidden; box-sizing: border-box;
    background: var(--ym-tone); border: 2px solid var(--ym-ink); border-radius: 99px;
}
#ym-reader-tools .ym-bar {
    height: 100%; border-radius: inherit; background-color: var(--ym-accent);
    background-image: radial-gradient(circle, #ffffff70 1px, transparent 1.4px);
    background-size: 5px 5px; animation: ym-tone 1.2s linear infinite;
    transition: width .55s var(--ym-spring);
}
#ym-reader-tools .ym-waiting .ym-bar {
    width: 100% !important; border-radius: 0;
    background-image: repeating-linear-gradient(-45deg, var(--ym-accent) 0 6px, var(--ym-accent-soft) 6px 12px);
    background-size: 16.97px 16.97px; animation: ym-stripes .55s linear infinite;
}

/* Buttons: ink outlines and a hard shadow that presses in. */
#ym-reader-tools button {
    -webkit-appearance: none; appearance: none; margin: 0; box-sizing: border-box;
    display: inline-flex; align-items: center; justify-content: center; gap: 7px;
    height: 36px; padding: 0 13px 0 11px; white-space: nowrap; cursor: pointer;
    font: 800 13px/1 ui-rounded, system-ui, -apple-system, "PingFang SC", sans-serif; letter-spacing: .02em;
    color: var(--ym-ink); background: var(--ym-paper);
    border: 2px solid var(--ym-ink); border-radius: 999px; box-shadow: 2px 2px 0 var(--ym-ink);
    transition: transform .14s var(--ym-out), box-shadow .14s var(--ym-out),
        background-color .2s ease, color .2s ease;
}
#ym-reader-tools button svg {
    width: 17px; height: 17px; flex: none; fill: none; stroke: currentColor;
    stroke-width: 2.2; stroke-linecap: round; stroke-linejoin: round;
}
#ym-reader-tools button:not(:disabled):hover { transform: translate(-1px, -1px); box-shadow: 3px 3px 0 var(--ym-ink); }
#ym-reader-tools button:not(:disabled):active {
    transform: translate(2px, 2px); box-shadow: 0 0 0 var(--ym-ink); transition-duration: .05s;
}
#ym-reader-tools button:disabled { cursor: default; }
#ym-reader-tools .ym-secondary:hover { background: #fff; }
#ym-reader-tools .ym-cancel[data-mode="stop"]:not(:disabled):hover {
    color: var(--ym-paper); background: var(--ym-accent);
}
/* Icon-only buttons are 36 px circles; text buttons are 36 px capsules (ui-standard §4, size L). */
//#if ios
#ym-reader-tools .ym-redo, #ym-reader-tools .ym-fix, #ym-reader-tools .ym-close, #ym-reader-tools .ym-add { width: 36px; padding: 0; border-radius: 50%; }
#ym-reader-tools .ym-redo > span:last-child, #ym-reader-tools .ym-fix > span:last-child, #ym-reader-tools .ym-add > span:last-child { display: none; }
//#else
#ym-reader-tools .ym-redo, #ym-reader-tools .ym-fix, #ym-reader-tools .ym-close, #ym-reader-tools .ym-add, #ym-reader-tools .ym-undo,
#ym-reader-tools .ym-cancel[data-mode="cancel"] { width: 36px; padding: 0; border-radius: 50%; }
#ym-reader-tools .ym-redo > span:last-child, #ym-reader-tools .ym-fix > span:last-child, #ym-reader-tools .ym-add > span:last-child, #ym-reader-tools .ym-undo > span:last-child,
#ym-reader-tools .ym-cancel[data-mode="cancel"] > span:last-child { display: none; }
//#endif
#ym-reader-tools .ym-close > span:last-child { display: none; }

#ymtranslate-reader-button {
    color: var(--ym-paper) !important; background: var(--ym-ink) !important;
    box-shadow: 3px 3px 0 var(--ym-accent) !important; padding-right: 15px !important;
}
#ymtranslate-reader-button:not(:disabled):hover { box-shadow: 5px 5px 0 var(--ym-accent) !important; }
#ymtranslate-reader-button:not(:disabled):active { box-shadow: 0 0 0 var(--ym-accent) !important; }
#ymtranslate-reader-button[data-mode="restore"] {
    color: var(--ym-ink) !important; background: var(--ym-paper) !important; box-shadow: 3px 3px 0 var(--ym-ink) !important;
}
#ymtranslate-reader-button[data-busy="true"] { cursor: progress; }
#ymtranslate-reader-button[data-mode="locate"]:not(:disabled):hover .ym-icon-beam { animation: ym-icon-scan .9s ease-in-out infinite; }
#ymtranslate-reader-button .ym-icon { display: inline-grid; place-items: center; width: 17px; height: 17px; }
#ymtranslate-reader-button .ym-icon > * { animation: ym-icon-in .32s var(--ym-spring); }
.ym-spinner {
    width: 13px; height: 13px; box-sizing: border-box; border-radius: 50%;
    border: 2.5px solid currentColor; border-right-color: transparent;
    animation: ym-spin .7s linear infinite !important;
}

#ym-reader-tools button:focus-visible {
    outline: 3px solid var(--ym-manual); outline-offset: 3px;
}

/* Reader overlay. */
.ym-reader-preview { position: fixed; inset: 0; z-index: 1001; pointer-events: none; }
.ym-region-actions {
    position: absolute; display: flex; flex-direction: row; gap: 4px; z-index: 1;
}
.ym-region-action {
    width: 26px; height: 26px; display: grid; place-items: center;
    padding: 0; border: 1.5px solid #171717; border-radius: 7px;
    background: #fffdf6; color: #171717; box-shadow: 2px 2px #171717;
    opacity: 0; pointer-events: none; cursor: pointer;
}
#ym-reader-tools .ym-fix[aria-pressed="true"] { color: var(--ym-paper); background: var(--ym-ink); }
.ym-reader-layer[data-fixing] .ym-region-action,
.ym-reader-region[data-hover="true"] .ym-region-action, .ym-region-action:focus-visible {
    opacity: 1; pointer-events: auto;
}
.ym-region-action:hover { background: #f0ebdc; }
.ym-region-action svg {
    width: 16px; height: 16px; fill: none; stroke: currentColor; stroke-width: 2;
    stroke-linecap: round; stroke-linejoin: round;
}
.ym-region-view {
    position: absolute; z-index: 2; transform: translate(-50%, -50%);
//#if ios
    display: grid; margin: 0; padding: 5px 10px; width: max-content;
//#else
    display: block; margin: 0; padding: 5px 10px; width: max-content;
//#endif
    border: 1px solid var(--ym-ink); border-radius: 20px;
    background: var(--ym-paper); color: var(--ym-ink);
    box-shadow: 1px 2px 0 var(--ym-ink);
    font: 700 12px/1.2 ui-rounded, system-ui, sans-serif; white-space: nowrap;
    opacity: 0; pointer-events: none; cursor: pointer;
    transition: opacity .15s ease;
}
.ym-region-view[hidden] { display: none; }
//#if ios
.ym-region-view > span { grid-area: 1 / 1; }
.ym-region-view:not([data-show-original]) > :last-child,
.ym-region-view[data-show-original] > :first-child { visibility: hidden; }
//#endif
.ym-reader-region[data-hover="true"] .ym-region-view, .ym-region-view:focus-visible {
    opacity: 1; pointer-events: auto;
}
.ym-region-view:hover { background: var(--ym-tone); }
.ym-reader-region .ym-text { transition: filter .15s ease, opacity .15s ease; }
.ym-reader-region[data-hover="true"] .ym-text { filter: blur(2.5px); opacity: .55; }
.ym-reader-layer.ym-out :is(.ym-region-action, .ym-region-view),
.ym-reader-layer[data-drawing], .ym-reader-region[data-adjusting] { visibility: hidden; }
.ym-reader-surface {
    position: absolute; overflow: hidden; pointer-events: none;
    transition: background-color .3s ease, box-shadow .3s ease;
}
.ym-reader-surface.ym-scanning {
    background-color: #1212120d;
    background-image:
        linear-gradient(var(--ym-accent), var(--ym-accent)), linear-gradient(var(--ym-accent), var(--ym-accent)),
        linear-gradient(var(--ym-accent), var(--ym-accent)), linear-gradient(var(--ym-accent), var(--ym-accent)),
        linear-gradient(var(--ym-accent), var(--ym-accent)), linear-gradient(var(--ym-accent), var(--ym-accent)),
        linear-gradient(var(--ym-accent), var(--ym-accent)), linear-gradient(var(--ym-accent), var(--ym-accent));
    background-repeat: no-repeat;
    background-size: 28px 4px, 4px 28px, 28px 4px, 4px 28px, 28px 4px, 4px 28px, 28px 4px, 4px 28px;
    background-position: 0 0, 0 0, 100% 0, 100% 0, 0 100%, 0 100%, 100% 100%, 100% 100%;
    animation: ym-frame-in .45s var(--ym-spring) both;
}
.ym-reader-surface.ym-draw {
    pointer-events: auto; cursor: crosshair; touch-action: none;
    background-color: color-mix(in srgb, var(--ym-manual) 7%, transparent);
    box-shadow: inset 0 0 0 2px color-mix(in srgb, var(--ym-manual) 70%, transparent);
}
.ym-reader-scan {
    position: absolute; left: 0; right: 0; top: -110px; height: 110px;
    background: radial-gradient(circle, color-mix(in srgb, var(--ym-accent) 60%, transparent) 1.3px, transparent 1.8px) 0 0 / 7px 7px;
    border-bottom: 3px solid var(--ym-accent);
    -webkit-mask-image: linear-gradient(to bottom, transparent, #000 92%);
    mask-image: linear-gradient(to bottom, transparent, #000 92%);
    animation: ym-scan 1.7s cubic-bezier(.45, .05, .55, .95) infinite;
}
.ym-reader-box {
    --ym-c: var(--ym-accent);
    position: absolute; padding: 0; margin: 0; box-sizing: border-box; font: inherit;
    border: 2.5px solid var(--ym-c); border-radius: 9px;
    background: color-mix(in srgb, var(--ym-c) 9%, transparent);
    pointer-events: none;
    transition: opacity .22s ease, background-color .22s ease, transform .22s var(--ym-spring), border-color .22s ease;
}
.ym-reader-box[data-manual="true"] { --ym-c: var(--ym-manual); }
.ym-reader-box.ym-adjust-box { pointer-events: auto; touch-action: none; cursor: move; }
.ym-box-handle {
    position: absolute; width: 12px; height: 12px; box-sizing: border-box;
    background: var(--ym-paper); border: 2px solid var(--ym-manual); border-radius: 3px;
}
.ym-box-handle[data-corner="nw"] { top: -6px; left: -6px; cursor: nwse-resize; }
.ym-box-handle[data-corner="ne"] { top: -6px; right: -6px; cursor: nesw-resize; }
.ym-box-handle[data-corner="sw"] { bottom: -6px; left: -6px; cursor: nesw-resize; }
.ym-box-handle[data-corner="se"] { bottom: -6px; right: -6px; cursor: nwse-resize; }
.ym-reader-box[data-n]::before {
    content: attr(data-n); position: absolute; z-index: 2; left: -11px; top: -11px;
    min-width: 20px; height: 20px; padding: 0 5px; box-sizing: border-box; border-radius: 99px;
    display: grid; place-items: center;
    font: 900 11px/1 ui-rounded, system-ui, sans-serif; color: #fff; background: var(--ym-c);
    border: 2px solid var(--ym-ink); box-shadow: 1.5px 1.5px 0 var(--ym-ink);
    transition: background-color .2s ease;
}
.ym-reader-box.ym-pop { animation: ym-stamp .24s var(--ym-spring) backwards; animation-delay: min(150ms, calc(var(--ym-i, 0) * 24ms)); }
.ym-reader-box[data-state="active"] {
    border-color: transparent; border-width: 3px;
    background-color: color-mix(in srgb, var(--ym-c) 9%, transparent);
    box-shadow: none;
}
.ym-reader-box[data-state="active"]::after {
    content: ""; position: absolute; inset: -3px; padding: 3px; border-radius: 10px; pointer-events: none;
    background: repeating-linear-gradient(45deg, var(--ym-c) 0 5px, #fff 5px 10px) 0 0 / 14.14px 14.14px;
    -webkit-mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0);
    -webkit-mask-composite: xor; mask-composite: exclude;
    animation: ym-ants .5s linear infinite;
}
.ym-reader-box[data-state="done"] { opacity: .72; }
.ym-reader-box[data-state="done"]::before {
    content: "✓"; background: var(--ym-done); animation: ym-icon-in .4s var(--ym-spring);
}

/* Translation layer. */
.ym-reader-layer.ym-out { animation: ym-fade-out .28s ease forwards; }
//#if windows
.ym-reader-layer img.ym-patch {
    /* Manga sites often apply their page-image margins and sizing to every image. */
    margin: 0 !important; padding: 0 !important; border: 0 !important;
    min-width: 0 !important; min-height: 0 !important;
    max-width: none !important; max-height: none !important;
    border-radius: 0 !important; box-shadow: none !important; object-fit: fill !important;
}
//#endif
.ym-reader-layer .ym-mask.ym-in {
    animation: ym-ink-spread .16s var(--ym-out) backwards;
}
.ym-reader-layer .ym-text.ym-in {
    animation: ym-ink-write .22s var(--ym-out) backwards;
}

.ym-reader-notice {
    position: fixed; left: 50%; top: 16px; transform: translateX(-50%); z-index: 1010;
    pointer-events: none; display: flex; align-items: center; gap: 9px; max-width: 85vw; box-sizing: border-box;
    padding: 9px 16px 9px 13px; color: var(--ym-paper); background: var(--ym-ink);
    border: 2px solid var(--ym-ink); border-radius: 999px; box-shadow: 3px 3px 0 var(--ym-accent);
    font-weight: 700; font-size: 13px; line-height: 1.35;
    animation: ym-drop .45s var(--ym-spring) both;
}
.ym-reader-notice::before {
    content: ""; flex: none; width: 8px; height: 8px; border-radius: 50%; background: var(--ym-accent);
    box-shadow: 0 0 0 3px color-mix(in srgb, var(--ym-accent) 35%, transparent);
}
.ym-reader-notice.ym-out { animation: ym-lift .25s ease forwards; }

@keyframes ym-dock-in { from { opacity: 0; transform: translateY(18px) scale(.94); } }
@keyframes ym-rise { from { opacity: 0; transform: translateY(5px); } }
@keyframes ym-bump { 40% { transform: scale(1.45) rotate(-6deg); } }
@keyframes ym-tone { to { background-position: 10px 0; } }
@keyframes ym-stripes { to { background-position: 16.97px 0; } }
@keyframes ym-spin { to { transform: rotate(1turn); } }
@keyframes ym-icon-in { from { opacity: 0; transform: scale(.4) rotate(-25deg); } }
@keyframes ym-icon-scan { 50% { transform: translateY(-4px); } }
@keyframes ym-frame-in { from { background-size: 0 4px, 4px 0, 0 4px, 4px 0, 0 4px, 4px 0, 0 4px, 4px 0; opacity: 0; } }
@keyframes ym-scan { from { top: -110px; } to { top: 100%; } }
@keyframes ym-stamp {
    0% { opacity: 0; transform: scale(1.5) rotate(-4deg); }
    55% { opacity: 1; transform: scale(.94) rotate(1deg); }
    100% { transform: none; }
}
@keyframes ym-ants { to { background-position: 14.14px 0; } }
@keyframes ym-ink-spread { from { clip-path: circle(0% at 50% 50%); } to { clip-path: circle(75% at 50% 50%); } }
@keyframes ym-ink-write {
    from { opacity: 0; filter: blur(4px); clip-path: inset(0 100% 0 0); }
    to { opacity: 1; filter: blur(0); clip-path: inset(0 0 0 0); }
}
@keyframes ym-fade-out { to { opacity: 0; filter: blur(3px); } }
@keyframes ym-drop { from { opacity: 0; transform: translate(-50%, -16px) scale(.9); } }
@keyframes ym-lift { to { opacity: 0; transform: translate(-50%, -10px); } }

/* Pages ahead: one inked segment per page translated in the background. */
#ym-reader-tools .ym-ahead {
    display: grid; gap: 5px; padding: 1px 3px 7px; border-block-end: 1px solid var(--ym-tone);
    animation: ym-rise .32s var(--ym-out) both;
}
#ym-reader-tools .ym-ahead-status {
    display: flex; align-items: baseline; justify-content: space-between; gap: 10px;
    font-size: 12px; font-weight: 700; color: #121212b3;
}
#ym-reader-tools .ym-ahead-count {
    font: 900 13px/1 ui-rounded, system-ui, sans-serif; font-variant-numeric: tabular-nums; color: var(--ym-accent);
}
#ym-reader-tools .ym-ahead-track {
    position: relative; height: 10px; box-sizing: border-box; overflow: hidden;
    border: 2px solid var(--ym-ink); border-radius: 99px; background: var(--ym-tone);
    animation: ym-rise .28s var(--ym-out) both;
}
#ym-reader-tools .ym-ahead-track::before {
    content: ""; position: absolute; inset: 0; transform-origin: left center;
    transform: scaleX(var(--ym-fill, 0)); transition: transform .45s var(--ym-out);
    background: repeating-linear-gradient(-45deg, var(--ym-accent) 0 5px, var(--ym-accent-soft) 5px 10px) 0 0 / 14.14px 14.14px;
    animation: ym-ants .5s linear infinite;
}
#ym-reader-tools .ym-ahead-track[data-waiting] {
    background: repeating-linear-gradient(-45deg, var(--ym-tone) 0 6px, var(--ym-paper) 6px 12px) 0 0 / 16.97px 16.97px;
    animation: ym-stripes .7s linear infinite;
}
#ym-reader-tools .ym-ahead-track[data-waiting]::before { display: none; }
#ym-reader-tools .ym-ahead-count.ym-bump { animation: ym-bump .42s var(--ym-spring); }

/* Re-translate the adjusted box from its corner. */
.ym-box-confirm {
    position: absolute; z-index: 3; left: calc(100% + 8px); bottom: -2px; width: 30px; height: 30px;
    display: grid; place-items: center; box-sizing: border-box; border-radius: 50%; cursor: pointer;
    color: #fff; background: var(--ym-accent, #ff4a24); border: 2px solid #121212; box-shadow: 2px 2px 0 #121212;
    pointer-events: auto; animation: ym-icon-in .4s cubic-bezier(.2, 1.45, .4, 1) .1s backwards;
    transition: transform .14s cubic-bezier(.22, 1, .36, 1), box-shadow .14s cubic-bezier(.22, 1, .36, 1);
}
.ym-box-confirm svg { width: 16px; height: 16px; fill: none; stroke: currentColor; stroke-width: 3; stroke-linecap: round; stroke-linejoin: round; }
.ym-box-confirm:hover { transform: translate(-1px, -1px) scale(1.06); box-shadow: 3px 3px 0 #121212; }
.ym-box-confirm:active { transform: translate(1px, 1px); box-shadow: 0 0 0 #121212; }
.ym-box-confirm:focus-visible { outline: 3px solid #2a63ff; outline-offset: 2px; }

/* Model menu: opens above its button, inked like the dock. */
.ym-model-menu {
    position: fixed; inset: auto; margin: 0; box-sizing: border-box; min-width: 180px; max-width: min(340px, calc(100vw - 24px));
    display: flex; flex-direction: column; padding: 6px; overflow-y: auto; overscroll-behavior: contain;
    color: var(--ym-ink); background: var(--ym-paper);
    border: 2px solid var(--ym-ink); border-radius: 14px; box-shadow: 4px 4px 0 var(--ym-ink);
    font-size: 13px; line-height: 1.3; scrollbar-width: thin;
    animation: ym-menu-in .38s var(--ym-spring) both;
}
.ym-model-menu[data-side="bottom"] { animation-name: ym-menu-in-down; }
.ym-model-menu.ym-out { animation: ym-menu-out .15s ease-in forwards; pointer-events: none; }
.ym-model-menu .ym-menu-item, .ym-model-menu .ym-menu-heading {
    -webkit-appearance: none; appearance: none; margin: 0; box-sizing: border-box; width: 100%;
    display: flex; align-items: center; gap: 9px; min-height: 32px; padding: 6px 12px 6px 8px;
    font: 700 13px/1.3 ui-rounded, system-ui, -apple-system, "PingFang SC", sans-serif; text-align: start;
    color: inherit; background: transparent; border: 0; border-radius: 9px;
    animation: ym-menu-item-in .32s var(--ym-out) backwards;
    animation-delay: calc(min(var(--ym-i, 0), 10) * 22ms + 40ms);
}
.ym-model-menu .ym-menu-item {
    cursor: pointer; transition: background-color .12s ease, color .12s ease, transform .1s var(--ym-out);
}
.ym-model-menu .ym-menu-item[data-indent="true"], .ym-model-menu .ym-menu-heading[data-indent="true"] { padding-inline-start: 22px; }
.ym-model-menu .ym-menu-heading {
    min-height: 26px; padding-block: 8px 2px; font-size: 11px; font-weight: 800; letter-spacing: .04em;
    color: #12121299; cursor: default;
}
.ym-model-menu .ym-menu-heading .ym-menu-check { display: none; }
.ym-model-menu .ym-menu-title { min-width: 0; overflow-wrap: anywhere; }
.ym-model-menu .ym-menu-check {
    position: relative; flex: none; width: 16px; height: 16px; box-sizing: border-box; border-radius: 50%;
    border: 2px solid var(--ym-tone); transition: border-color .12s ease, background-color .12s ease;
}
.ym-model-menu .ym-menu-item[aria-checked="true"] .ym-menu-check {
    border-color: var(--ym-ink); background: var(--ym-accent);
    animation: ym-icon-in .4s var(--ym-spring) backwards; animation-delay: .12s;
}
.ym-model-menu .ym-menu-item[aria-checked="true"] .ym-menu-check::after {
    content: ""; position: absolute; left: 3.5px; top: 0.5px; width: 3.5px; height: 7px;
    border: solid #fff; border-width: 0 2px 2px 0; transform: rotate(45deg);
}
.ym-model-menu .ym-menu-item:hover, .ym-model-menu .ym-menu-item:focus-visible {
    outline: none; color: var(--ym-paper); background: var(--ym-ink);
}
.ym-model-menu .ym-menu-item:hover .ym-menu-check, .ym-model-menu .ym-menu-item:focus-visible .ym-menu-check {
    border-color: var(--ym-paper);
}
.ym-model-menu .ym-menu-item:active { transform: translate(1px, 1px); }
.ym-model-menu .ym-menu-rule {
    flex: none; height: 0; margin: 5px 6px; border-top: 2px dotted #12121240;
    animation: ym-menu-item-in .32s var(--ym-out) backwards;
}
.ym-model-menu [hidden] { display: none !important; }
/* A section's search field and its scrolling box: about nine rows show, the rest scroll. */
.ym-model-menu .ym-menu-search {
    -webkit-appearance: none; appearance: none; flex: none; box-sizing: border-box; width: auto; margin: 2px 6px 4px;
    padding: 6px 10px; font: 700 13px/1.3 ui-rounded, system-ui, -apple-system, "PingFang SC", sans-serif;
    color: var(--ym-ink); background: var(--ym-paper); border: 2px solid var(--ym-tone); border-radius: 9px;
    outline: none; animation: ym-menu-item-in .32s var(--ym-out) backwards;
    animation-delay: calc(min(var(--ym-i, 0), 10) * 22ms + 40ms);
}
.ym-model-menu .ym-menu-search:focus { border-color: var(--ym-ink); }
.ym-model-menu .ym-menu-search::placeholder { color: #12121266; }
.ym-model-menu .ym-menu-scroll {
    flex: none; display: flex; flex-direction: column; max-height: 288px; overflow-y: auto;
    overscroll-behavior: contain; scrollbar-width: thin;
}
.ym-model-menu .ym-menu-empty { padding: 8px 12px 8px 22px; font-size: 12px; color: #12121280; }
#ym-reader-tools .ym-model-actions button:not(.ym-secondary)[aria-expanded="true"] {
    color: var(--ym-paper); background: var(--ym-ink); border-color: var(--ym-ink);
}
#ym-reader-tools .ym-model-actions button:not(.ym-secondary)::after { transition: transform .25s var(--ym-spring); }
#ym-reader-tools .ym-model-actions button:not(.ym-secondary)[aria-expanded="true"]::after { transform: translateY(2px) rotate(225deg); }

@keyframes ym-menu-in { from { opacity: 0; transform: translateY(12px) scale(.9); } }
@keyframes ym-menu-in-down { from { opacity: 0; transform: translateY(-12px) scale(.9); } }
@keyframes ym-menu-out { to { opacity: 0; transform: translateY(6px) scale(.96); } }
@keyframes ym-menu-item-in { from { opacity: 0; transform: translateY(6px); } }
@keyframes ym-c-bump { 40% { transform: scale(1.18); } }
//#if ios
//#else
@keyframes ym-c-pulse { 50% { opacity: .45; } }
//#endif

//#if ios
/* Classic theme: macOS frosted floating panel matching Easydict/YMtranslate Settings & Query Window. */
//#else
/* Classic theme: clean native macOS frosted floating panel — solid fills, zero gradients. */
//#endif
:is(#ym-reader-tools, .ym-model-menu, .ym-reader-notice, .ym-dock-snap-hint)[data-theme="classic"] {
    color-scheme: light;
    --ym-c-font: -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", "PingFang SC", system-ui, sans-serif;
    --ym-c-spring: cubic-bezier(.22, 1.28, .36, 1);
    --ym-c-out: cubic-bezier(.22, 1, .36, 1);
//#if ios
    --ym-c-surface: rgba(242, 242, 247, 0.90);
    --ym-c-blur: blur(22px) saturate(180%);
    --ym-c-wash: rgba(10, 116, 240, 0.085);
    --ym-c-border: rgba(0, 0, 0, 0.09);
//#else
    --ym-c-surface: rgba(245, 245, 247, 0.92);
    --ym-c-blur: blur(20px) saturate(160%);
    --ym-c-border: rgba(0, 0, 0, 0.10);
//#endif
    --ym-c-divider: rgba(0, 0, 0, 0.08);
    --ym-c-text: rgba(0, 0, 0, 0.88);
//#if ios
    --ym-c-secondary: rgba(0, 0, 0, 0.55);
    --ym-c-card: rgba(255, 255, 255, 0.92);
    --ym-c-card-hover: #ffffff;
    --ym-c-control-border: rgba(0, 0, 0, 0.09);
    --ym-c-control-border-hover: rgba(0, 0, 0, 0.16);
    --ym-c-control-shadow: 0 1px 2px rgba(0, 0, 0, 0.055), 0 0.5px 1px rgba(0, 0, 0, 0.035);
    --ym-c-control-shadow-hover: 0 2px 6px rgba(0, 0, 0, 0.085), 0 1px 2px rgba(0, 0, 0, 0.045);
    --ym-c-control-shadow-active: 0 0.5px 1px rgba(0, 0, 0, 0.05);
    --ym-c-dock-shadow: 0 10px 30px rgba(0, 0, 0, 0.12), 0 2px 6px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.72);
    --ym-c-dock-shadow-drag: 0 16px 38px rgba(0, 0, 0, 0.18), 0 4px 10px rgba(0, 0, 0, 0.08), inset 0 0.5px 0 rgba(255, 255, 255, 0.76);
    --ym-c-edge-shadow-r: -8px 4px 26px rgba(0, 0, 0, 0.12), -2px 1px 6px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.72);
    --ym-c-edge-shadow-l: 8px 4px 26px rgba(0, 0, 0, 0.12), 2px 1px 6px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.72);
    --ym-c-edge-shadow-t: 0 10px 26px rgba(0, 0, 0, 0.12), 0 2px 6px rgba(0, 0, 0, 0.06);
    --ym-c-edge-shadow-b: 0 -8px 26px rgba(0, 0, 0, 0.12), 0 -2px 6px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.72);
    --ym-c-accent: #0A74F0;
    --ym-c-accent-start: #46B0FF;
    --ym-c-accent-end: #0A74F0;
    --ym-c-accent-soft: rgba(10, 116, 240, 0.12);
    --ym-c-primary-bg: linear-gradient(135deg, #46B0FF 0%, #0A74F0 100%);
    --ym-c-primary-border: rgba(255, 255, 255, 0.22);
    --ym-c-primary-shadow: 0 2px 8px rgba(10, 116, 240, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.28);
    --ym-c-primary-shadow-hover: 0 4px 12px rgba(10, 116, 240, 0.36), inset 0 0.5px 0 rgba(255, 255, 255, 0.34);
    --ym-c-primary-shadow-active: 0 1px 4px rgba(10, 116, 240, 0.22);
    --ym-c-working-border: rgba(10, 116, 240, 0.38);
    --ym-c-working-ring: rgba(10, 116, 240, 0.16);
    --ym-c-manual: #4B53DD;
    --ym-c-drawing-border: rgba(75, 83, 221, 0.42);
    --ym-c-drawing-ring: rgba(75, 83, 221, 0.16);
    --ym-c-danger: #E4433C;
    --ym-c-danger-soft: rgba(228, 67, 60, 0.12);
    --ym-c-danger-border: rgba(228, 67, 60, 0.34);
    --ym-c-focus-ring: rgba(10, 116, 240, 0.55);
//#else
    --ym-c-secondary: rgba(0, 0, 0, 0.52);
    --ym-c-card: #ffffff;
    --ym-c-card-hover: #f2f2f5;
    --ym-c-control-border: rgba(0, 0, 0, 0.11);
    --ym-c-control-border-hover: rgba(0, 0, 0, 0.18);
    --ym-c-control-shadow: 0 0.5px 1px rgba(0, 0, 0, 0.06);
    --ym-c-control-shadow-hover: 0 1px 2px rgba(0, 0, 0, 0.08);
    --ym-c-control-shadow-active: none;
    --ym-c-dock-shadow: 0 8px 24px rgba(0, 0, 0, 0.11), 0 1px 3px rgba(0, 0, 0, 0.06);
    --ym-c-dock-shadow-drag: 0 14px 32px rgba(0, 0, 0, 0.16), 0 2px 6px rgba(0, 0, 0, 0.08);
    --ym-c-edge-shadow-r: -6px 4px 20px rgba(0, 0, 0, 0.10), -1px 1px 3px rgba(0, 0, 0, 0.05);
    --ym-c-edge-shadow-l: 6px 4px 20px rgba(0, 0, 0, 0.10), 1px 1px 3px rgba(0, 0, 0, 0.05);
    --ym-c-edge-shadow-t: 0 6px 20px rgba(0, 0, 0, 0.10), 0 1px 3px rgba(0, 0, 0, 0.05);
    --ym-c-edge-shadow-b: 0 -6px 20px rgba(0, 0, 0, 0.10), 0 -1px 3px rgba(0, 0, 0, 0.05);
    --ym-c-accent: #007AFF;
    --ym-c-accent-soft: rgba(0, 122, 255, 0.11);
    --ym-c-primary-bg: #007AFF;
    --ym-c-primary-hover: #0066D6;
    --ym-c-primary-active: #0058B8;
    --ym-c-primary-border: rgba(0, 0, 0, 0.08);
    --ym-c-primary-shadow: 0 1px 2px rgba(0, 0, 0, 0.12);
    --ym-c-primary-shadow-hover: 0 1px 3px rgba(0, 0, 0, 0.16);
    --ym-c-primary-shadow-active: none;
    --ym-c-working-border: rgba(0, 122, 255, 0.36);
    --ym-c-manual: #5856D6;
    --ym-c-drawing-border: rgba(88, 86, 214, 0.40);
    --ym-c-danger: #FF3B30;
    --ym-c-danger-soft: rgba(255, 59, 48, 0.10);
    --ym-c-danger-border: rgba(255, 59, 48, 0.30);
    --ym-c-focus-ring: rgba(0, 122, 255, 0.45);
//#endif
    --ym-c-grip: rgba(0, 0, 0, 0.18);
//#if ios
    --ym-c-grip-hover: rgba(0, 0, 0, 0.36);
//#else
    --ym-c-grip-hover: rgba(0, 0, 0, 0.34);
//#endif
    --ym-c-peek: rgba(0, 0, 0, 0.32);
//#if ios
    --ym-c-track: rgba(0, 0, 0, 0.08);
    --ym-c-track-alt: rgba(0, 0, 0, 0.03);
//#else
    --ym-c-track: rgba(0, 0, 0, 0.09);
//#endif
    --ym-c-switch-off: rgba(0, 0, 0, 0.16);
    --ym-c-switch-off-hover: rgba(0, 0, 0, 0.22);
//#if ios
    --ym-c-menu-bg: rgba(242, 242, 247, 0.92);
//#else
    --ym-c-menu-bg: rgba(246, 246, 248, 0.94);
//#endif
    --ym-c-menu-border: rgba(0, 0, 0, 0.11);
//#if ios
    --ym-c-menu-shadow: 0 12px 32px rgba(0, 0, 0, 0.16), 0 2px 6px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.72);
    --ym-c-menu-hover-bg: linear-gradient(180deg, #288BFF 0%, #0A74F0 100%);
    --ym-c-notice-bg: rgba(246, 246, 250, 0.92);
    --ym-c-notice-shadow: 0 10px 28px rgba(0, 0, 0, 0.14), 0 2px 6px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.78);
//#else
    --ym-c-menu-shadow: 0 10px 26px rgba(0, 0, 0, 0.14), 0 1px 4px rgba(0, 0, 0, 0.06);
    --ym-c-menu-hover-bg: #007AFF;
    --ym-c-notice-bg: rgba(246, 246, 248, 0.94);
    --ym-c-notice-shadow: 0 8px 22px rgba(0, 0, 0, 0.12), 0 1px 4px rgba(0, 0, 0, 0.06);
//#endif
    font-family: var(--ym-c-font);
}
@media (prefers-color-scheme: dark) {
    :is(#ym-reader-tools, .ym-model-menu, .ym-reader-notice, .ym-dock-snap-hint)[data-theme="classic"]:not([data-appearance="light"]) {
        color-scheme: dark;
//#if ios
        --ym-c-surface: rgba(36, 36, 40, 0.88);
        --ym-c-blur: blur(22px) saturate(160%);
        --ym-c-wash: rgba(59, 158, 255, 0.14);
//#else
        --ym-c-surface: rgba(38, 38, 42, 0.92);
        --ym-c-blur: blur(20px) saturate(140%);
//#endif
        --ym-c-border: rgba(255, 255, 255, 0.12);
        --ym-c-divider: rgba(255, 255, 255, 0.09);
//#if ios
        --ym-c-text: rgba(255, 255, 255, 0.92);
        --ym-c-secondary: rgba(255, 255, 255, 0.58);
        --ym-c-card: rgba(255, 255, 255, 0.075);
//#else
        --ym-c-text: rgba(255, 255, 255, 0.90);
        --ym-c-secondary: rgba(255, 255, 255, 0.54);
        --ym-c-card: rgba(255, 255, 255, 0.08);
//#endif
        --ym-c-card-hover: rgba(255, 255, 255, 0.13);
        --ym-c-control-border: rgba(255, 255, 255, 0.10);
        --ym-c-control-border-hover: rgba(255, 255, 255, 0.18);
//#if ios
        --ym-c-control-shadow: 0 1px 2px rgba(0, 0, 0, 0.24), inset 0 0.5px 0 rgba(255, 255, 255, 0.06);
        --ym-c-control-shadow-hover: 0 2px 8px rgba(0, 0, 0, 0.34), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
        --ym-c-control-shadow-active: 0 0.5px 1px rgba(0, 0, 0, 0.20);
        --ym-c-dock-shadow: 0 12px 32px rgba(0, 0, 0, 0.44), 0 2px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
        --ym-c-dock-shadow-drag: 0 18px 42px rgba(0, 0, 0, 0.56), 0 4px 12px rgba(0, 0, 0, 0.34), inset 0 0.5px 0 rgba(255, 255, 255, 0.12);
        --ym-c-edge-shadow-r: -8px 4px 30px rgba(0, 0, 0, 0.44), -2px 1px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
        --ym-c-edge-shadow-l: 8px 4px 30px rgba(0, 0, 0, 0.44), 2px 1px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
        --ym-c-edge-shadow-t: 0 10px 30px rgba(0, 0, 0, 0.44), 0 2px 8px rgba(0, 0, 0, 0.28);
        --ym-c-edge-shadow-b: 0 -8px 30px rgba(0, 0, 0, 0.44), 0 -2px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
        --ym-c-accent: #3B9EFF;
        --ym-c-accent-start: #58B8FF;
        --ym-c-accent-end: #0A84FF;
        --ym-c-accent-soft: rgba(59, 158, 255, 0.18);
        --ym-c-primary-bg: linear-gradient(135deg, #3B9EFF 0%, #0A84FF 100%);
        --ym-c-primary-border: rgba(255, 255, 255, 0.18);
        --ym-c-primary-shadow: 0 2px 10px rgba(10, 132, 255, 0.36), inset 0 0.5px 0 rgba(255, 255, 255, 0.22);
        --ym-c-primary-shadow-hover: 0 4px 14px rgba(10, 132, 255, 0.46), inset 0 0.5px 0 rgba(255, 255, 255, 0.28);
        --ym-c-primary-shadow-active: 0 1px 5px rgba(10, 132, 255, 0.28);
        --ym-c-working-border: rgba(59, 158, 255, 0.48);
        --ym-c-working-ring: rgba(59, 158, 255, 0.22);
        --ym-c-manual: #8791FF;
        --ym-c-drawing-border: rgba(135, 145, 255, 0.50);
        --ym-c-drawing-ring: rgba(135, 145, 255, 0.22);
        --ym-c-danger: #FF6961;
        --ym-c-danger-soft: rgba(255, 105, 97, 0.16);
        --ym-c-danger-border: rgba(255, 105, 97, 0.38);
        --ym-c-focus-ring: rgba(59, 158, 255, 0.65);
//#else
        --ym-c-control-shadow: 0 0.5px 1px rgba(0, 0, 0, 0.22);
        --ym-c-control-shadow-hover: 0 1px 2px rgba(0, 0, 0, 0.28);
        --ym-c-control-shadow-active: none;
        --ym-c-dock-shadow: 0 10px 28px rgba(0, 0, 0, 0.42), 0 1px 4px rgba(0, 0, 0, 0.24);
        --ym-c-dock-shadow-drag: 0 16px 36px rgba(0, 0, 0, 0.52), 0 2px 8px rgba(0, 0, 0, 0.30);
        --ym-c-edge-shadow-r: -6px 4px 24px rgba(0, 0, 0, 0.40), -1px 1px 4px rgba(0, 0, 0, 0.22);
        --ym-c-edge-shadow-l: 6px 4px 24px rgba(0, 0, 0, 0.40), 1px 1px 4px rgba(0, 0, 0, 0.22);
        --ym-c-edge-shadow-t: 0 6px 24px rgba(0, 0, 0, 0.40), 0 1px 4px rgba(0, 0, 0, 0.22);
        --ym-c-edge-shadow-b: 0 -6px 24px rgba(0, 0, 0, 0.40), 0 -1px 4px rgba(0, 0, 0, 0.22);
        --ym-c-accent: #0A84FF;
        --ym-c-accent-soft: rgba(10, 132, 255, 0.18);
        --ym-c-primary-bg: #0A84FF;
        --ym-c-primary-hover: #2491FF;
        --ym-c-primary-active: #0070E0;
        --ym-c-primary-border: rgba(255, 255, 255, 0.10);
        --ym-c-primary-shadow: 0 1px 2px rgba(0, 0, 0, 0.28);
        --ym-c-primary-shadow-hover: 0 1px 3px rgba(0, 0, 0, 0.34);
        --ym-c-primary-shadow-active: none;
        --ym-c-working-border: rgba(10, 132, 255, 0.44);
        --ym-c-manual: #5E5CE6;
        --ym-c-drawing-border: rgba(94, 92, 230, 0.46);
        --ym-c-danger: #FF453A;
        --ym-c-danger-soft: rgba(255, 69, 58, 0.16);
        --ym-c-danger-border: rgba(255, 69, 58, 0.34);
        --ym-c-focus-ring: rgba(10, 132, 255, 0.55);
//#endif
        --ym-c-grip: rgba(255, 255, 255, 0.22);
//#if ios
        --ym-c-grip-hover: rgba(255, 255, 255, 0.44);
        --ym-c-peek: rgba(255, 255, 255, 0.44);
        --ym-c-track: rgba(255, 255, 255, 0.11);
        --ym-c-track-alt: rgba(255, 255, 255, 0.04);
//#else
        --ym-c-grip-hover: rgba(255, 255, 255, 0.42);
        --ym-c-peek: rgba(255, 255, 255, 0.42);
        --ym-c-track: rgba(255, 255, 255, 0.12);
//#endif
        --ym-c-switch-off: rgba(255, 255, 255, 0.20);
        --ym-c-switch-off-hover: rgba(255, 255, 255, 0.28);
//#if ios
        --ym-c-menu-bg: rgba(44, 44, 48, 0.92);
//#else
        --ym-c-menu-bg: rgba(44, 44, 48, 0.94);
//#endif
        --ym-c-menu-border: rgba(255, 255, 255, 0.13);
//#if ios
        --ym-c-menu-shadow: 0 14px 36px rgba(0, 0, 0, 0.50), 0 2px 8px rgba(0, 0, 0, 0.30), inset 0 0.5px 0 rgba(255, 255, 255, 0.10);
        --ym-c-menu-hover-bg: linear-gradient(180deg, #3294FF 0%, #0A84FF 100%);
        --ym-c-notice-bg: rgba(42, 42, 46, 0.90);
        --ym-c-notice-shadow: 0 12px 32px rgba(0, 0, 0, 0.48), 0 2px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.10);
//#else
        --ym-c-menu-shadow: 0 12px 30px rgba(0, 0, 0, 0.46), 0 1px 5px rgba(0, 0, 0, 0.26);
        --ym-c-menu-hover-bg: #0A84FF;
        --ym-c-notice-bg: rgba(42, 42, 46, 0.94);
        --ym-c-notice-shadow: 0 10px 26px rgba(0, 0, 0, 0.44), 0 1px 5px rgba(0, 0, 0, 0.24);
//#endif
    }
}
:is(#ym-reader-tools, .ym-model-menu, .ym-reader-notice, .ym-dock-snap-hint)[data-theme="classic"][data-appearance="dark"] {
    color-scheme: dark;
//#if ios
    --ym-c-surface: rgba(36, 36, 40, 0.88);
    --ym-c-blur: blur(22px) saturate(160%);
    --ym-c-wash: rgba(59, 158, 255, 0.14);
//#else
    --ym-c-surface: rgba(38, 38, 42, 0.92);
    --ym-c-blur: blur(20px) saturate(140%);
//#endif
    --ym-c-border: rgba(255, 255, 255, 0.12);
    --ym-c-divider: rgba(255, 255, 255, 0.09);
//#if ios
    --ym-c-text: rgba(255, 255, 255, 0.92);
    --ym-c-secondary: rgba(255, 255, 255, 0.58);
    --ym-c-card: rgba(255, 255, 255, 0.075);
//#else
    --ym-c-text: rgba(255, 255, 255, 0.90);
    --ym-c-secondary: rgba(255, 255, 255, 0.54);
    --ym-c-card: rgba(255, 255, 255, 0.08);
//#endif
    --ym-c-card-hover: rgba(255, 255, 255, 0.13);
    --ym-c-control-border: rgba(255, 255, 255, 0.10);
    --ym-c-control-border-hover: rgba(255, 255, 255, 0.18);
//#if ios
    --ym-c-control-shadow: 0 1px 2px rgba(0, 0, 0, 0.24), inset 0 0.5px 0 rgba(255, 255, 255, 0.06);
    --ym-c-control-shadow-hover: 0 2px 8px rgba(0, 0, 0, 0.34), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
    --ym-c-control-shadow-active: 0 0.5px 1px rgba(0, 0, 0, 0.20);
    --ym-c-dock-shadow: 0 12px 32px rgba(0, 0, 0, 0.44), 0 2px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
    --ym-c-dock-shadow-drag: 0 18px 42px rgba(0, 0, 0, 0.56), 0 4px 12px rgba(0, 0, 0, 0.34), inset 0 0.5px 0 rgba(255, 255, 255, 0.12);
    --ym-c-edge-shadow-r: -8px 4px 30px rgba(0, 0, 0, 0.44), -2px 1px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
    --ym-c-edge-shadow-l: 8px 4px 30px rgba(0, 0, 0, 0.44), 2px 1px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
    --ym-c-edge-shadow-t: 0 10px 30px rgba(0, 0, 0, 0.44), 0 2px 8px rgba(0, 0, 0, 0.28);
    --ym-c-edge-shadow-b: 0 -8px 30px rgba(0, 0, 0, 0.44), 0 -2px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.09);
    --ym-c-accent: #3B9EFF;
    --ym-c-accent-start: #58B8FF;
    --ym-c-accent-end: #0A84FF;
    --ym-c-accent-soft: rgba(59, 158, 255, 0.18);
    --ym-c-primary-bg: linear-gradient(135deg, #3B9EFF 0%, #0A84FF 100%);
    --ym-c-primary-border: rgba(255, 255, 255, 0.18);
    --ym-c-primary-shadow: 0 2px 10px rgba(10, 132, 255, 0.36), inset 0 0.5px 0 rgba(255, 255, 255, 0.22);
    --ym-c-primary-shadow-hover: 0 4px 14px rgba(10, 132, 255, 0.46), inset 0 0.5px 0 rgba(255, 255, 255, 0.28);
    --ym-c-primary-shadow-active: 0 1px 5px rgba(10, 132, 255, 0.28);
    --ym-c-working-border: rgba(59, 158, 255, 0.48);
    --ym-c-working-ring: rgba(59, 158, 255, 0.22);
    --ym-c-manual: #8791FF;
    --ym-c-drawing-border: rgba(135, 145, 255, 0.50);
    --ym-c-drawing-ring: rgba(135, 145, 255, 0.22);
    --ym-c-danger: #FF6961;
    --ym-c-danger-soft: rgba(255, 105, 97, 0.16);
    --ym-c-danger-border: rgba(255, 105, 97, 0.38);
    --ym-c-focus-ring: rgba(59, 158, 255, 0.65);
//#else
    --ym-c-control-shadow: 0 0.5px 1px rgba(0, 0, 0, 0.22);
    --ym-c-control-shadow-hover: 0 1px 2px rgba(0, 0, 0, 0.28);
    --ym-c-control-shadow-active: none;
    --ym-c-dock-shadow: 0 10px 28px rgba(0, 0, 0, 0.42), 0 1px 4px rgba(0, 0, 0, 0.24);
    --ym-c-dock-shadow-drag: 0 16px 36px rgba(0, 0, 0, 0.52), 0 2px 8px rgba(0, 0, 0, 0.30);
    --ym-c-edge-shadow-r: -6px 4px 24px rgba(0, 0, 0, 0.40), -1px 1px 4px rgba(0, 0, 0, 0.22);
    --ym-c-edge-shadow-l: 6px 4px 24px rgba(0, 0, 0, 0.40), 1px 1px 4px rgba(0, 0, 0, 0.22);
    --ym-c-edge-shadow-t: 0 6px 24px rgba(0, 0, 0, 0.40), 0 1px 4px rgba(0, 0, 0, 0.22);
    --ym-c-edge-shadow-b: 0 -6px 24px rgba(0, 0, 0, 0.40), 0 -1px 4px rgba(0, 0, 0, 0.22);
    --ym-c-accent: #0A84FF;
    --ym-c-accent-soft: rgba(10, 132, 255, 0.18);
    --ym-c-primary-bg: #0A84FF;
    --ym-c-primary-hover: #2491FF;
    --ym-c-primary-active: #0070E0;
    --ym-c-primary-border: rgba(255, 255, 255, 0.10);
    --ym-c-primary-shadow: 0 1px 2px rgba(0, 0, 0, 0.28);
    --ym-c-primary-shadow-hover: 0 1px 3px rgba(0, 0, 0, 0.34);
    --ym-c-primary-shadow-active: none;
    --ym-c-working-border: rgba(10, 132, 255, 0.44);
    --ym-c-manual: #5E5CE6;
    --ym-c-drawing-border: rgba(94, 92, 230, 0.46);
    --ym-c-danger: #FF453A;
    --ym-c-danger-soft: rgba(255, 69, 58, 0.16);
    --ym-c-danger-border: rgba(255, 69, 58, 0.34);
    --ym-c-focus-ring: rgba(10, 132, 255, 0.55);
//#endif
    --ym-c-grip: rgba(255, 255, 255, 0.22);
//#if ios
    --ym-c-grip-hover: rgba(255, 255, 255, 0.44);
    --ym-c-peek: rgba(255, 255, 255, 0.44);
    --ym-c-track: rgba(255, 255, 255, 0.11);
    --ym-c-track-alt: rgba(255, 255, 255, 0.04);
//#else
    --ym-c-grip-hover: rgba(255, 255, 255, 0.42);
    --ym-c-peek: rgba(255, 255, 255, 0.42);
    --ym-c-track: rgba(255, 255, 255, 0.12);
//#endif
    --ym-c-switch-off: rgba(255, 255, 255, 0.20);
    --ym-c-switch-off-hover: rgba(255, 255, 255, 0.28);
//#if ios
    --ym-c-menu-bg: rgba(44, 44, 48, 0.92);
//#else
    --ym-c-menu-bg: rgba(44, 44, 48, 0.94);
//#endif
    --ym-c-menu-border: rgba(255, 255, 255, 0.13);
//#if ios
    --ym-c-menu-shadow: 0 14px 36px rgba(0, 0, 0, 0.50), 0 2px 8px rgba(0, 0, 0, 0.30), inset 0 0.5px 0 rgba(255, 255, 255, 0.10);
    --ym-c-menu-hover-bg: linear-gradient(180deg, #3294FF 0%, #0A84FF 100%);
    --ym-c-notice-bg: rgba(42, 42, 46, 0.90);
    --ym-c-notice-shadow: 0 12px 32px rgba(0, 0, 0, 0.48), 0 2px 8px rgba(0, 0, 0, 0.28), inset 0 0.5px 0 rgba(255, 255, 255, 0.10);
//#else
    --ym-c-menu-shadow: 0 12px 30px rgba(0, 0, 0, 0.46), 0 1px 5px rgba(0, 0, 0, 0.26);
    --ym-c-menu-hover-bg: #0A84FF;
    --ym-c-notice-bg: rgba(42, 42, 46, 0.94);
    --ym-c-notice-shadow: 0 10px 26px rgba(0, 0, 0, 0.44), 0 1px 5px rgba(0, 0, 0, 0.24);
//#endif
}

#ym-reader-tools[data-theme="classic"] {
    color: var(--ym-c-text);
    background: var(--ym-c-surface);
    -webkit-backdrop-filter: var(--ym-c-blur);
    backdrop-filter: var(--ym-c-blur);
    border: 1px solid var(--ym-c-border);
    border-radius: 14px;
    padding: 9px;
    box-shadow: var(--ym-c-dock-shadow);
    animation: ym-dock-in .42s var(--ym-c-spring) both;
    transition: box-shadow .24s var(--ym-c-out), border-color .2s ease, transform .24s var(--ym-c-out), border-radius .2s ease, background-color .2s ease;
}
#ym-reader-tools[data-theme="classic"][data-placed="true"] { animation: none; }
#ym-reader-tools[data-theme="classic"][data-dragging="true"] {
    box-shadow: var(--ym-c-dock-shadow-drag);
}
#ym-reader-tools[data-theme="classic"][data-snap-preview] {
    border-color: var(--ym-c-working-border);
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-working-ring), var(--ym-c-dock-shadow-drag);
//#else
    box-shadow: var(--ym-c-dock-shadow-drag);
//#endif
}
#ym-reader-tools[data-theme="classic"]::before {
//#if ios
    inset: 0 0 auto 0; right: 0; top: 0; width: auto; height: 64px;
    background: linear-gradient(180deg, var(--ym-c-wash) 0%, transparent 100%);
    -webkit-mask-image: none; mask-image: none;
//#else
    display: none;
//#endif
}
#ym-reader-tools[data-theme="classic"][data-phase="working"] {
    border-color: var(--ym-c-working-border);
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-working-ring), var(--ym-c-dock-shadow);
//#else
    box-shadow: var(--ym-c-dock-shadow);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-phase="drawing"] {
    border-color: var(--ym-c-drawing-border);
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-drawing-ring), var(--ym-c-dock-shadow);
//#else
    box-shadow: var(--ym-c-dock-shadow);
//#endif
}
#ym-reader-tools[data-theme="classic"] .ym-drag-grip::before {
    background: var(--ym-c-grip);
    transition: background-color .14s ease, width .16s var(--ym-c-out);
}
#ym-reader-tools[data-theme="classic"] .ym-drag-grip:hover::before,
#ym-reader-tools[data-theme="classic"][data-dragging="true"] .ym-drag-grip::before {
    background: var(--ym-c-grip-hover); width: 44px;
}
#ym-reader-tools[data-theme="classic"] .ym-edge-tab { color: var(--ym-c-text); }
#ym-reader-tools[data-theme="classic"] .ym-edge-dot { background: var(--ym-c-peek); opacity: 1; }
#ym-reader-tools[data-theme="classic"][data-phase="working"] .ym-edge-dot {
//#if ios
    background: var(--ym-c-accent); box-shadow: 0 0 8px var(--ym-c-working-ring);
//#else
    background: var(--ym-c-accent);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-phase="drawing"] .ym-edge-dot {
//#if ios
    background: var(--ym-c-manual); box-shadow: 0 0 8px var(--ym-c-drawing-ring);
//#else
    background: var(--ym-c-manual);
//#endif
}
.ym-dock-snap-hint[data-theme="classic"] .ym-snap-rail {
    background: var(--ym-c-accent-soft);
    border: 1.5px solid var(--ym-c-working-border);
    -webkit-backdrop-filter: var(--ym-c-blur); backdrop-filter: var(--ym-c-blur);
}
.ym-dock-snap-hint[data-theme="classic"] .ym-snap-pill {
    font-family: var(--ym-c-font); font-weight: 600;
    color: var(--ym-c-text); background: var(--ym-c-surface);
    -webkit-backdrop-filter: var(--ym-c-blur); backdrop-filter: var(--ym-c-blur);
    border: 1px solid var(--ym-c-border); box-shadow: var(--ym-c-dock-shadow);
}
.ym-dock-snap-hint[data-theme="classic"] .ym-snap-pill svg { stroke: var(--ym-c-accent); }

/* Classic edge-docked & peek states. */
#ym-reader-tools[data-theme="classic"][data-edge="right"] {
    border-top-right-radius: 0; border-bottom-right-radius: 0; border-right: 0;
    box-shadow: var(--ym-c-edge-shadow-r);
}
#ym-reader-tools[data-theme="classic"][data-edge="left"] {
    border-top-left-radius: 0; border-bottom-left-radius: 0; border-left: 0;
    box-shadow: var(--ym-c-edge-shadow-l);
}
#ym-reader-tools[data-theme="classic"][data-edge="top"] {
    border-top-left-radius: 0; border-top-right-radius: 0; border-top: 0;
    box-shadow: var(--ym-c-edge-shadow-t);
}
#ym-reader-tools[data-theme="classic"][data-edge="bottom"] {
    border-bottom-left-radius: 0; border-bottom-right-radius: 0; border-bottom: 0;
    box-shadow: var(--ym-c-edge-shadow-b);
}
#ym-reader-tools[data-theme="classic"][data-edge="right"][data-phase="working"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-working-ring), var(--ym-c-edge-shadow-r);
//#else
    box-shadow: var(--ym-c-edge-shadow-r);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="left"][data-phase="working"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-working-ring), var(--ym-c-edge-shadow-l);
//#else
    box-shadow: var(--ym-c-edge-shadow-l);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="top"][data-phase="working"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-working-ring), var(--ym-c-edge-shadow-t);
//#else
    box-shadow: var(--ym-c-edge-shadow-t);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="bottom"][data-phase="working"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-working-ring), var(--ym-c-edge-shadow-b);
//#else
    box-shadow: var(--ym-c-edge-shadow-b);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="right"][data-phase="drawing"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-drawing-ring), var(--ym-c-edge-shadow-r);
//#else
    box-shadow: var(--ym-c-edge-shadow-r);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="left"][data-phase="drawing"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-drawing-ring), var(--ym-c-edge-shadow-l);
//#else
    box-shadow: var(--ym-c-edge-shadow-l);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="top"][data-phase="drawing"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-drawing-ring), var(--ym-c-edge-shadow-t);
//#else
    box-shadow: var(--ym-c-edge-shadow-t);
//#endif
}
#ym-reader-tools[data-theme="classic"][data-edge="bottom"][data-phase="drawing"] {
//#if ios
    box-shadow: 0 0 0 2px var(--ym-c-drawing-ring), var(--ym-c-edge-shadow-b);
//#else
    box-shadow: var(--ym-c-edge-shadow-b);
//#endif
}

/* Classic model pickers, auto-turn switch, and status meters. */
#ym-reader-tools[data-theme="classic"] .ym-model-actions {
    border-block-end: 1px solid var(--ym-c-divider);
}
#ym-reader-tools[data-theme="classic"] .ym-model-actions button:not(.ym-secondary) {
    font-weight: 500; line-height: 1.25; border-width: 1px; border-radius: 7px; /* ui-standard: allow model picker uses the input radius */
    padding: 6px 8px; box-shadow: var(--ym-c-control-shadow);
}
#ym-reader-tools[data-theme="classic"] .ym-model-actions button:not(.ym-secondary)::after {
    opacity: .6; border-width: 0 1.4px 1.4px 0;
    transition: transform .25s var(--ym-c-spring), opacity .14s ease;
}
#ym-reader-tools[data-theme="classic"] .ym-model-actions button:not(.ym-secondary):not(:disabled):hover::after,
#ym-reader-tools[data-theme="classic"] .ym-model-actions button:not(.ym-secondary)[aria-expanded="true"]::after {
    opacity: 1;
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn {
    font-weight: 500; color: var(--ym-c-text); gap: 8px;
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn input {
    -webkit-appearance: none; appearance: none; position: relative; flex: none;
    inline-size: 30px; block-size: 17px; border-radius: 999px; border: 0;
    background: var(--ym-c-switch-off);
    box-shadow: inset 0 0.5px 1.5px rgba(0, 0, 0, 0.14);
    transition: background-color .18s ease, box-shadow .18s ease;
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn:hover input:not(:checked) {
    background: var(--ym-c-switch-off-hover);
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn input::after {
    content: ""; position: absolute; left: 2px; top: 2px; width: 13px; height: 13px;
    border-radius: 50%; background: #ffffff;
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.24), 0 0.5px 1px rgba(0, 0, 0, 0.12);
    transition: transform .22s var(--ym-c-spring), width .14s ease;
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn input:checked {
    background: var(--ym-c-primary-bg);
    box-shadow: inset 0 0.5px 1px rgba(0, 0, 0, 0.10);
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn input:checked::after {
    transform: translateX(13px);
}
#ym-reader-tools[data-theme="classic"] .ym-auto-turn input:focus-visible {
    outline: 2.5px solid var(--ym-c-focus-ring); outline-offset: 2px;
}

#ym-reader-tools[data-theme="classic"] .ym-status > span:first-child {
    font-weight: 600; letter-spacing: 0; color: var(--ym-c-text);
}
#ym-reader-tools[data-theme="classic"] .ym-count {
    min-width: 0; padding: 3px 8px; border-radius: 999px;
    font: 600 12px/1 var(--ym-c-font); font-variant-numeric: tabular-nums;
    color: var(--ym-c-accent); background: var(--ym-c-accent-soft);
    -webkit-text-stroke: 0;
}
#ym-reader-tools[data-theme="classic"] .ym-count:empty,
#ym-reader-tools[data-theme="classic"] .ym-ahead-count:empty {
    display: none;
}
#ym-reader-tools[data-theme="classic"] .ym-count.ym-bump,
#ym-reader-tools[data-theme="classic"] .ym-ahead-count.ym-bump {
    animation: ym-c-bump .34s var(--ym-c-spring);
}
#ym-reader-tools[data-theme="classic"] .ym-meter {
    height: 6px; border: 0; border-radius: 999px;
    background: var(--ym-c-track);
    box-shadow: inset 0 0.5px 1.5px rgba(0, 0, 0, 0.08);
}
#ym-reader-tools[data-theme="classic"] .ym-bar {
    background-color: var(--ym-c-accent);
//#if ios
    background-image: linear-gradient(90deg, var(--ym-c-accent-start), var(--ym-c-accent-end));
    background-size: 100% 100%; animation: none;
//#else
    background-image: none; animation: none;
//#endif
    transition: width .42s var(--ym-c-spring);
}
#ym-reader-tools[data-theme="classic"] .ym-waiting .ym-bar {
//#if ios
    background-image: repeating-linear-gradient(-45deg, var(--ym-c-accent-start) 0 6px, var(--ym-c-accent-end) 6px 12px);
    background-size: 16.97px 16.97px; animation: ym-stripes .75s linear infinite;
//#else
    background-color: var(--ym-c-accent); background-image: none;
    animation: ym-c-pulse 1.2s ease-in-out infinite;
//#endif
}
#ym-reader-tools[data-theme="classic"] .ym-ahead {
    border-block-end: 1px solid var(--ym-c-divider);
}
#ym-reader-tools[data-theme="classic"] .ym-ahead-status {
    font-weight: 500; color: var(--ym-c-secondary);
}
#ym-reader-tools[data-theme="classic"] .ym-ahead-count {
    padding: 2px 7px; border-radius: 999px;
    font: 600 11.5px/1 var(--ym-c-font); font-variant-numeric: tabular-nums;
    color: var(--ym-c-accent); background: var(--ym-c-accent-soft);
}
#ym-reader-tools[data-theme="classic"] .ym-ahead-track {
    height: 6px; border: 0; border-radius: 999px; background: var(--ym-c-track);
}
#ym-reader-tools[data-theme="classic"] .ym-ahead-track::before {
//#if ios
    background: repeating-linear-gradient(-45deg, var(--ym-c-accent-start) 0 6px, var(--ym-c-accent-end) 6px 12px) 0 0 / 16.97px 16.97px;
    animation: ym-stripes .85s linear infinite;
//#else
    background: var(--ym-c-accent); animation: none;
//#endif
}
#ym-reader-tools[data-theme="classic"] .ym-ahead-track[data-waiting] {
//#if ios
    background: repeating-linear-gradient(-45deg, var(--ym-c-track) 0 6px, var(--ym-c-track-alt) 6px 12px) 0 0 / 16.97px 16.97px;
    animation: ym-stripes .9s linear infinite;
//#else
    background: var(--ym-c-track);
    animation: ym-c-pulse 1.2s ease-in-out infinite;
//#endif
}

//#if ios
/* Classic buttons: native macOS cards & gradient primary CTA with SettingPressButtonStyle press. */
//#else
/* Classic buttons: clean flat native macOS cards & solid accent primary CTA. */
//#endif
#ym-reader-tools[data-theme="classic"] button {
    font: 500 13px/1 var(--ym-c-font); letter-spacing: 0;
    color: var(--ym-c-text); background: var(--ym-c-card);
    border: 1px solid var(--ym-c-control-border); border-radius: 999px;
    box-shadow: var(--ym-c-control-shadow);
    transition: transform .12s var(--ym-c-out), box-shadow .16s ease,
        background-color .14s ease, border-color .14s ease, color .14s ease, filter .14s ease;
}
#ym-reader-tools[data-theme="classic"] button svg { stroke-width: 1.9; }
#ym-reader-tools[data-theme="classic"] button:not(:disabled):hover {
    transform: none;
    background: var(--ym-c-card-hover);
    border-color: var(--ym-c-control-border-hover);
    box-shadow: var(--ym-c-control-shadow-hover);
}
#ym-reader-tools[data-theme="classic"] button:not(:disabled):active {
    transform: scale(0.96);
    box-shadow: var(--ym-c-control-shadow-active);
    transition-duration: .08s;
}
#ym-reader-tools[data-theme="classic"] button:disabled { opacity: .48; }
#ym-reader-tools[data-theme="classic"] .ym-secondary:hover {
    background: var(--ym-c-card);
}
#ym-reader-tools[data-theme="classic"] .ym-secondary:not(:disabled):hover {
    background: var(--ym-c-card-hover);
}
#ym-reader-tools[data-theme="classic"] .ym-cancel[data-mode="stop"]:not(:disabled):hover {
    color: var(--ym-c-danger); background: var(--ym-c-danger-soft);
    border-color: var(--ym-c-danger-border);
}
#ym-reader-tools[data-theme="classic"] .ym-model-actions button:not(.ym-secondary)[aria-expanded="true"],
#ym-reader-tools[data-theme="classic"] .ym-model-actions button:not(.ym-secondary)[aria-expanded="true"]:not(:disabled):hover {
    color: var(--ym-c-accent); background: var(--ym-c-accent-soft);
    border-color: var(--ym-c-working-border); box-shadow: none;
}
#ym-reader-tools[data-theme="classic"] button:focus-visible {
    outline: 2.5px solid var(--ym-c-focus-ring); outline-offset: 2px;
}

#ym-reader-tools[data-theme="classic"] #ymtranslate-reader-button {
    font-weight: 600;
    color: #ffffff !important; background: var(--ym-c-primary-bg) !important;
    border-color: var(--ym-c-primary-border) !important;
    box-shadow: var(--ym-c-primary-shadow) !important;
    padding-right: 14px !important;
}
#ym-reader-tools[data-theme="classic"] #ymtranslate-reader-button:not(:disabled):hover {
//#if ios
    transform: none; filter: brightness(1.06);
//#else
    transform: none; filter: none;
    background: var(--ym-c-primary-hover) !important;
//#endif
    box-shadow: var(--ym-c-primary-shadow-hover) !important;
}
#ym-reader-tools[data-theme="classic"] #ymtranslate-reader-button:not(:disabled):active {
//#if ios
    transform: scale(0.96); filter: brightness(0.96);
//#else
    transform: scale(0.96); filter: none;
    background: var(--ym-c-primary-active) !important;
//#endif
    box-shadow: var(--ym-c-primary-shadow-active) !important;
}
#ym-reader-tools[data-theme="classic"] #ymtranslate-reader-button[data-mode="restore"] {
    font-weight: 500;
    color: var(--ym-c-text) !important; background: var(--ym-c-card) !important;
    border-color: var(--ym-c-control-border) !important;
    box-shadow: var(--ym-c-control-shadow) !important;
}
#ym-reader-tools[data-theme="classic"] #ymtranslate-reader-button[data-mode="restore"]:not(:disabled):hover {
    filter: none;
    background: var(--ym-c-card-hover) !important;
    border-color: var(--ym-c-control-border-hover) !important;
    box-shadow: var(--ym-c-control-shadow-hover) !important;
}
#ym-reader-tools[data-theme="classic"] #ymtranslate-reader-button[data-mode="restore"]:not(:disabled):active {
    filter: none; transform: scale(0.96);
    box-shadow: var(--ym-c-control-shadow-active) !important;
}

/* Classic model menu: frosted macOS popover matching preview-menu. */
.ym-model-menu[data-theme="classic"] {
    padding: 5px; color: var(--ym-c-text); background: var(--ym-c-menu-bg);
    -webkit-backdrop-filter: blur(24px) saturate(180%);
    backdrop-filter: blur(24px) saturate(180%);
    border: 1px solid var(--ym-c-menu-border); border-radius: 10px;
    box-shadow: var(--ym-c-menu-shadow);
    animation: ym-menu-in .32s var(--ym-c-spring) both;
}
.ym-model-menu[data-theme="classic"][data-side="bottom"] { animation-name: ym-menu-in-down; }
.ym-model-menu[data-theme="classic"].ym-out { animation: ym-menu-out .14s ease-in forwards; }
.ym-model-menu[data-theme="classic"] .ym-menu-item,
.ym-model-menu[data-theme="classic"] .ym-menu-heading {
    min-height: 28px; padding: 5px 10px 5px 7px; gap: 7px; border-radius: 6px;
    font: 500 13px/1.3 var(--ym-c-font);
}
.ym-model-menu[data-theme="classic"] .ym-menu-item[data-indent="true"],
.ym-model-menu[data-theme="classic"] .ym-menu-heading[data-indent="true"] {
    padding-inline-start: 22px;
}
.ym-model-menu[data-theme="classic"] .ym-menu-heading {
    min-height: 24px; padding-block: 6px 3px; font-size: 11px; font-weight: 600;
    letter-spacing: .02em; color: var(--ym-c-secondary);
}
.ym-model-menu[data-theme="classic"] .ym-menu-check {
    width: 14px; height: 14px; border: 0; border-radius: 0; background: transparent;
}
.ym-model-menu[data-theme="classic"] .ym-menu-item[aria-checked="true"] .ym-menu-check {
    border: 0; background: transparent;
    animation: ym-icon-in .32s var(--ym-c-spring) backwards; animation-delay: .08s;
}
.ym-model-menu[data-theme="classic"] .ym-menu-item[aria-checked="true"] .ym-menu-check::after {
    left: 4px; top: 1px; width: 4px; height: 8px;
    border: solid var(--ym-c-text); border-width: 0 1.8px 1.8px 0;
}
.ym-model-menu[data-theme="classic"] .ym-menu-item:hover,
.ym-model-menu[data-theme="classic"] .ym-menu-item:focus-visible {
    color: #ffffff; background: var(--ym-c-menu-hover-bg);
}
.ym-model-menu[data-theme="classic"] .ym-menu-item:hover .ym-menu-check,
.ym-model-menu[data-theme="classic"] .ym-menu-item:focus-visible .ym-menu-check {
    border-color: transparent;
}
.ym-model-menu[data-theme="classic"] .ym-menu-item[aria-checked="true"]:is(:hover, :focus-visible) .ym-menu-check::after {
    border-color: #ffffff;
}
.ym-model-menu[data-theme="classic"] .ym-menu-item:active { transform: scale(0.985); }
.ym-model-menu[data-theme="classic"] .ym-menu-rule {
    margin: 4px 8px; border-top: 1px solid var(--ym-c-divider);
}
.ym-model-menu[data-theme="classic"] .ym-menu-search {
    margin: 2px 6px 4px; padding: 5px 9px; font: 500 13px/1.3 var(--ym-c-font);
    color: var(--ym-c-text); background: var(--ym-c-card); border: 1px solid var(--ym-c-border); border-radius: 6px;
}
.ym-model-menu[data-theme="classic"] .ym-menu-search:focus { border-color: var(--ym-c-accent); box-shadow: 0 0 0 3px var(--ym-c-accent-soft); }
.ym-model-menu[data-theme="classic"] .ym-menu-search::placeholder { color: var(--ym-c-secondary); }
.ym-model-menu[data-theme="classic"] .ym-menu-scroll { max-height: 252px; }
.ym-model-menu[data-theme="classic"] .ym-menu-empty { color: var(--ym-c-secondary); }

/* Classic notice toast: frosted macOS capsule matching SettingFeedback. */
.ym-reader-notice[data-theme="classic"] {
    padding: 8px 15px 8px 11px; gap: 9px;
    color: var(--ym-c-text); background: var(--ym-c-notice-bg);
    -webkit-backdrop-filter: blur(20px) saturate(180%);
    backdrop-filter: blur(20px) saturate(180%);
    border: 1px solid var(--ym-c-border); border-radius: 999px;
    box-shadow: var(--ym-c-notice-shadow);
    font: 500 12.5px/1.35 var(--ym-c-font);
    animation: ym-drop .38s var(--ym-c-spring) both;
}
.ym-reader-notice[data-theme="classic"]::before {
//#if ios
    width: 8px; height: 8px; background: var(--ym-c-primary-bg);
    box-shadow: 0 0 0 3px var(--ym-c-accent-soft);
//#else
    width: 8px; height: 8px; background: var(--ym-c-accent);
    box-shadow: none;
//#endif
}
.ym-reader-notice[data-theme="classic"].ym-out {
    animation: ym-lift .22s ease forwards;
}

@media (prefers-reduced-motion: reduce) {
    #ym-reader-tools, #ym-reader-tools *, .ym-reader-preview *, .ym-reader-layer, .ym-reader-layer *, .ym-reader-notice,
    .ym-model-menu, .ym-model-menu * {
        animation: none !important; transition: none !important;
    }
    .ym-reader-scan { top: 0; }
}
`);
        document.adoptedStyleSheets = [...document.adoptedStyleSheets, stylesheet];
    }

    function applyThemeToNode(node) {
        if (!node) return;
        if (node.dataset.theme !== currentTheme) node.dataset.theme = currentTheme;
        if (node.dataset.appearance !== currentAppearance) node.dataset.appearance = currentAppearance;
    }

    function setTheme(options) {
        if (!options || typeof options !== 'object') return 'ignored';
        const nextTheme = options.theme === 'classic' || options.theme === 'manga-ink'
            ? options.theme
            : currentTheme;
        const nextAppearance = options.appearance === 'system' || options.appearance === 'light' || options.appearance === 'dark'
            ? options.appearance
            : currentAppearance;
        const changed = nextTheme !== currentTheme || nextAppearance !== currentAppearance;
        currentTheme = nextTheme;
        currentAppearance = nextAppearance;
        applyThemeToNode(toolbar?.root);
        applyThemeToNode(modelMenu?.node);
        applyThemeToNode(notice);
        applyThemeToNode(dockSnapHint);
        if (changed && modelMenu) placeModelMenu();
        return 'updated';
    }

    function createToolbar() {
        ensureStyles();
        const root = document.createElement('div');
        root.id = 'ym-reader-tools';
        root.setAttribute('popover', 'manual');
        root.hidden = true;
        root.dir = 'auto';
        applyThemeToNode(root);
        const detail = document.createElement('div');
        detail.className = 'ym-detail';
        const statusRow = document.createElement('div');
        statusRow.className = 'ym-status';
        statusRow.setAttribute('role', 'status');
        const message = document.createElement('span');
        const count = document.createElement('span');
        count.className = 'ym-count';
        statusRow.append(message, count);
        const meter = document.createElement('div');
        meter.className = 'ym-meter';
        meter.setAttribute('aria-hidden', 'true');
        const bar = document.createElement('div');
        bar.className = 'ym-bar';
        meter.append(bar);
        detail.append(statusRow, meter);
        const models = document.createElement('div');
        models.className = 'ym-model-actions';
        const ocrModel = modelButton('selectOCR');
        const translationModel = modelButton('selectTranslator');
        models.append(ocrModel, translationModel);
        const actions = document.createElement('div');
        actions.className = 'ym-actions';
        const button = (name, className) => {
            const node = document.createElement('button');
            node.type = 'button';
            if (className) node.className = className;
            const glyph = document.createElement('span');
            glyph.className = 'ym-icon';
            if (name) glyph.append(icon(name));
            const text = document.createElement('span');
            node.append(glyph, text);
            return {node, glyph, text};
        };
        const main = button(undefined);
        const primary = main.node;
        primary.id = 'ymtranslate-reader-button';
        const addButton = button('add', 'ym-secondary ym-add');
        const cancelButton = button('cancel', 'ym-secondary ym-cancel');
        // While drawing: take back the last box (取消 would drop all of them).
        const undoButton = button('undo', 'ym-secondary ym-undo');
        const undo = undoButton.node;
        const close = button('cancel', 'ym-secondary ym-close').node;
        const add = addButton.node;
        // A translated page: translate it afresh (new boxes, new wording), or fix bubbles one by one.
        const redo = button('retry', 'ym-secondary ym-redo').node;
        const fix = button('edit', 'ym-secondary ym-fix').node;
        const cancel = cancelButton.node;
        const autoTurnLabel = document.createElement('label');
        autoTurnLabel.className = 'ym-auto-turn';
        const autoTurn = document.createElement('input');
        autoTurn.type = 'checkbox';
        const autoTurnCaption = document.createElement('span');
        autoTurnLabel.append(autoTurn, autoTurnCaption);
        // Fix and redo sit beside the model pickers, so the panel keeps its width.
        models.append(fix, redo);
        actions.append(autoTurnLabel, primary, add, undo, cancel, close);
        const ahead = document.createElement('div');
        ahead.className = 'ym-ahead';
        ahead.hidden = true;
        const aheadStatus = document.createElement('div');
        aheadStatus.className = 'ym-ahead-status';
        const aheadLabel = document.createElement('span');
        const aheadCount = document.createElement('span');
        aheadCount.className = 'ym-ahead-count';
        aheadStatus.append(aheadLabel, aheadCount);
        const aheadTrack = document.createElement('div');
        aheadTrack.className = 'ym-ahead-track';
        aheadTrack.setAttribute('aria-hidden', 'true');
        ahead.append(aheadStatus, aheadTrack);
        const chevronSVG = () => {
            const svg = document.createElementNS(svgNS, 'svg');
            svg.setAttribute('viewBox', '0 0 24 24');
            svg.setAttribute('aria-hidden', 'true');
            const path = document.createElementNS(svgNS, 'path');
            path.setAttribute('d', 'M9 6l6 6-6 6');
            svg.append(path);
            return svg;
        };
        const grip = document.createElement('div');
        grip.className = 'ym-drag-grip';
        const edgeTab = document.createElement('div');
        edgeTab.className = 'ym-edge-tab';
        edgeTab.setAttribute('aria-hidden', 'true');
        const edgeDot = document.createElement('span');
        edgeDot.className = 'ym-edge-dot';
        edgeTab.append(chevronSVG(), edgeDot);
//#if ios
        root.append(detail, ahead, models, actions, edgeTab);
//#else
        root.append(grip, detail, ahead, models, actions, edgeTab);
//#endif
        document.body.append(root);
        // Comic readers also use pointer gestures for page turns.
        for (const type of ['pointerdown', 'pointerup']) {
            root.addEventListener(type, event => event.stopPropagation());
        }
//#if ios
//#else
        setupDockDragAndSnap(root);
//#endif

        autoTurnLabel.addEventListener('click', event => event.stopPropagation());
        autoTurn.addEventListener('change', event => {
            if (!event.isTrusted || !sessionOpen || !onPage()) return;
            interruptPretranslation();
            autoTranslate = autoTurn.checked;
            if (!autoTranslate) clearBackground();
            automaticallyAttempted.clear();
            cancelledSections.clear();
            pretranslationAttempted.clear();
            pretranslationFailures.clear();
            const {sections} = syncCachedTranslations();
            pageTurn = autoTranslate ? {key: sectionKey(sections)} : undefined;
            watchCachedTranslations();
        });
        autoTurn.addEventListener('keydown', event => {
            if (event.code === 'Space') event.stopPropagation();
        });
        primary.addEventListener('click', event => {
            if (!event.isTrusted || primary.disabled || !sessionOpen || !onPage()) return;
            event.stopPropagation();
            interruptPretranslation();
            if (capture?.phase === 'drawing') submitManualSelection(capture);
            else if (!capture) pendingClick = 'begin';
            updateReaderButton();
        });
        add.addEventListener('click', event => {
            if (!event.isTrusted || add.hidden || pendingClick) return;
            event.stopPropagation();
            interruptPretranslation();
            if (!capture) startManualSelection();
        });
        redo.addEventListener('click', event => {
            if (!event.isTrusted || redo.hidden || pendingClick || capture || !sessionOpen || !onPage()) return;
            event.stopPropagation();
            redoVisiblePages();
        });
        fix.addEventListener('click', event => {
            if (!event.isTrusted || fix.hidden || !sessionOpen || !onPage()) return;
            event.stopPropagation();
            fixingBubbles = !fixingBubbles;
            updateReaderButton();
        });
        cancel.addEventListener('click', event => {
            if (!event.isTrusted || !sessionOpen || !onPage()) return;
            event.stopPropagation();
            cancelActiveTranslation();
        });
        undo.addEventListener('click', event => {
            if (!event.isTrusted) return;
            event.stopPropagation();
            undoLastBox();
        });
        close.addEventListener('click', event => {
            if (!event.isTrusted || automaticToolbar) return;
            event.stopPropagation();
//#if ios
            dismissed = true;
            suspendReader();
//#else
            dispose();
//#endif
        });
        return {root, detail, message, count, meter, bar, primary, add, redo, fix, undo, cancel, close, autoTurn, autoTurnCaption,
            models, ocrModel, translationModel, ahead, aheadLabel, aheadCount, aheadTrack,
            grip, icon: main.glyph, label: main.text, cancelLabel: cancelButton.text};
    }

    function loadDockPosition() {
        try {
            const raw = localStorage.getItem(dockStorageKey);
            if (!raw) return undefined;
            const saved = JSON.parse(raw);
            if (!['none', 'left', 'right', 'top', 'bottom'].includes(saved?.edge)) return undefined;
            if (!Number.isFinite(saved.x) || !Number.isFinite(saved.y)) return undefined;
            return {edge: saved.edge, x: saved.x, y: saved.y};
        } catch {
            return undefined;
        }
    }

    function saveDockPosition(pos) {
        try {
            if (pos) localStorage.setItem(dockStorageKey, JSON.stringify(pos));
            else localStorage.removeItem(dockStorageKey);
        } catch {
            // Private browsing or blocked storage: keep position in memory for this page.
        }
    }

    function canDockAutoHide() {
        return Boolean(dockPos && dockPos.edge !== 'none' && !dockHovered && !dockDragging &&
            !modelMenu && capture?.phase !== 'drawing');
    }

    function showDock() {
        clearTimeout(dockHideTimer);
        if (toolbar?.root && dockPos?.edge && dockPos.edge !== 'none') {
            toolbar.root.dataset.peek = 'shown';
        }
    }

    function scheduleDockHide(delay = 320) {
        clearTimeout(dockHideTimer);
        if (!canDockAutoHide()) return;
        dockHideTimer = setTimeout(() => {
            if (toolbar?.root && canDockAutoHide()) toolbar.root.dataset.peek = 'hidden';
        }, delay);
    }

    function applyDockPosition(initial = false) {
        const root = toolbar?.root;
        if (!root || dockDragging) return;
        if (dockPos === undefined) dockPos = loadDockPosition() ?? null;
        if (!dockPos) return;
        const rect = root.getBoundingClientRect();
        const width = root.offsetWidth || rect.width;
        const height = root.offsetHeight || rect.height;
        if (!width || !height) return;
        root.dataset.placed = 'true';
        const {edge} = dockPos;
        if (edge === 'none') {
            const left = clamp(dockPos.x, 8, Math.max(8, innerWidth - width - 8));
            const top = clamp(dockPos.y, 8, Math.max(8, innerHeight - height - 8));
            Object.assign(root.style, {left: `${left}px`, top: `${top}px`, right: 'auto', bottom: 'auto'});
            delete root.dataset.edge;
            delete root.dataset.peek;
            return;
        }
        if (edge === 'right' || edge === 'left') {
            const top = clamp(dockPos.y, 12, Math.max(12, innerHeight - height - 12));
            Object.assign(root.style, {
                left: edge === 'left' ? '0px' : 'auto',
                right: edge === 'right' ? '0px' : 'auto',
                top: `${top}px`,
                bottom: 'auto'
            });
        } else {
            const left = clamp(dockPos.x, 12, Math.max(12, innerWidth - width - 12));
            Object.assign(root.style, {
                left: `${left}px`,
                right: 'auto',
                top: edge === 'top' ? '0px' : 'auto',
                bottom: edge === 'bottom' ? '0px' : 'auto'
            });
        }
        root.dataset.edge = edge;
        if (initial && canDockAutoHide()) {
            root.dataset.peek = 'hidden';
        } else if (!root.dataset.peek) {
            root.dataset.peek = canDockAutoHide() ? 'hidden' : 'shown';
        }
    }

    function updateDockSnapHint(edge, left, top, width, height) {
        if (!edge || edge === 'none') {
            if (dockSnapHint) {
                try { if (dockSnapHint.matches(':popover-open')) dockSnapHint.hidePopover(); } catch {}
                dockSnapHint.remove();
                dockSnapHint = undefined;
            }
            if (toolbar?.root) delete toolbar.root.dataset.snapPreview;
            return;
        }
        if (!dockSnapHint) {
            ensureStyles();
            const hint = document.createElement('div');
            hint.className = 'ym-dock-snap-hint';
            hint.setAttribute('popover', 'manual');
            hint.setAttribute('aria-hidden', 'true');
            applyThemeToNode(hint);
            const rail = document.createElement('div');
            rail.className = 'ym-snap-rail';
            const pill = document.createElement('div');
            pill.className = 'ym-snap-pill';
            const svg = document.createElementNS(svgNS, 'svg');
            svg.setAttribute('viewBox', '0 0 24 24');
            const arrow = document.createElementNS(svgNS, 'path');
            arrow.setAttribute('d', 'M5 12h14M13 6l6 6-6 6');
            svg.append(arrow);
            const text = document.createElement('span');
            text.textContent = labels?.dockSnapHint || '松手贴边隐藏';
            pill.append(text, svg);
            hint.append(rail, pill);
            document.body.append(hint);
            try { hint.showPopover(); } catch {}
            dockSnapHint = hint;
        }
        applyThemeToNode(dockSnapHint);
        dockSnapHint.dataset.side = edge;
        if (toolbar?.root) toolbar.root.dataset.snapPreview = edge;
        const railThickness = 28;
        if (edge === 'right' || edge === 'left') {
            const y = clamp(top, 12, Math.max(12, innerHeight - height - 12));
            Object.assign(dockSnapHint.style, {
                left: edge === 'left' ? '0px' : 'auto',
                right: edge === 'right' ? '0px' : 'auto',
                top: `${y}px`,
                bottom: 'auto',
                width: `${railThickness}px`,
                height: `${Math.max(72, height)}px`
            });
        } else {
            const x = clamp(left, 12, Math.max(12, innerWidth - width - 12));
            Object.assign(dockSnapHint.style, {
                left: `${x}px`,
                right: 'auto',
                top: edge === 'top' ? '0px' : 'auto',
                bottom: edge === 'bottom' ? '0px' : 'auto',
                width: `${Math.max(140, width)}px`,
                height: `${railThickness}px`
            });
        }
    }

    function detectSnapEdge(left, top, width, height, threshold = 32) {
        const dLeft = left;
        const dRight = innerWidth - (left + width);
        const dTop = top;
        const dBottom = innerHeight - (top + height);
        if (Math.min(dLeft, dRight) <= threshold) return dLeft <= dRight ? 'left' : 'right';
        if (Math.min(dTop, dBottom) <= threshold) return dTop <= dBottom ? 'top' : 'bottom';
        return 'none';
    }

    function setupDockDragAndSnap(root) {
        const snapThreshold = 32;
        root.addEventListener('pointerenter', () => {
            dockHovered = true;
            showDock();
        });
        root.addEventListener('pointerleave', () => {
            dockHovered = false;
            scheduleDockHide(220);
        });
        root.addEventListener('pointerdown', event => {
            if (!event.isTrusted || !event.isPrimary || event.button !== 0 || !sessionOpen || !onPage()) return;
            const target = event.target instanceof Element ? event.target : event.target?.parentElement;
            if (target?.closest('button, input, label')) return;
            const startX = event.clientX;
            const startY = event.clientY;
            const rect = root.getBoundingClientRect();
            const width = root.offsetWidth || rect.width;
            const height = root.offsetHeight || rect.height;
            // Start from the visual box (un-hidden if currently peeked).
            const baseLeft = rect.left;
            const baseTop = rect.top;
            let moved = false;
            let currentLeft = baseLeft;
            let currentTop = baseTop;
            const drag = new AbortController();
            const opts = {signal: drag.signal, capture: true};
            const finishDrag = input => {
                drag.abort();
                updateDockSnapHint('none');
                if (!moved) return;
                dockDragging = false;
                delete root.dataset.dragging;
                const edge = detectSnapEdge(currentLeft, currentTop, width, height, snapThreshold);
                dockPos = {edge, x: currentLeft, y: currentTop};
                saveDockPosition(dockPos);
                applyDockPosition();
                if (edge !== 'none') {
                    root.dataset.peek = 'shown';
                    const finalRect = root.getBoundingClientRect();
                    if (input) {
                        dockHovered = input.clientX >= finalRect.left && input.clientX <= finalRect.right &&
                            input.clientY >= finalRect.top && input.clientY <= finalRect.bottom;
                    }
                    if (!dockHovered) scheduleDockHide(260);
                }
            };
            lifecycle.signal.addEventListener('abort', () => finishDrag(), opts);
            addEventListener('pointermove', input => {
                if (!input.isTrusted || input.pointerId !== event.pointerId) return;
                const dx = input.clientX - startX;
                const dy = input.clientY - startY;
                if (!moved) {
                    if (Math.hypot(dx, dy) < 4) return;
                    moved = true;
                    dockDragging = true;
                    clearTimeout(dockHideTimer);
                    closeModelMenu(false);
                    try { root.setPointerCapture(event.pointerId); } catch {}
                    root.dataset.dragging = 'true';
                    root.dataset.placed = 'true';
                    delete root.dataset.edge;
                    delete root.dataset.peek;
                }
                input.stopPropagation();
                currentLeft = clamp(baseLeft + dx, 0, Math.max(0, innerWidth - width));
                currentTop = clamp(baseTop + dy, 0, Math.max(0, innerHeight - height));
                Object.assign(root.style, {
                    left: `${currentLeft}px`, top: `${currentTop}px`, right: 'auto', bottom: 'auto'
                });
                const previewEdge = detectSnapEdge(currentLeft, currentTop, width, height, snapThreshold);
                updateDockSnapHint(previewEdge, currentLeft, currentTop, width, height);
            }, opts);
            addEventListener('pointerup', input => {
                if (!input.isTrusted || input.pointerId !== event.pointerId) return;
                if (moved) input.stopPropagation();
                finishDrag(input);
            }, opts);
            addEventListener('pointercancel', input => {
                if (input.isTrusted && input.pointerId === event.pointerId) finishDrag();
            }, opts);
            addEventListener('blur', () => finishDrag(), {signal: drag.signal});
        });
        const dockResize = new ResizeObserver(() => applyDockPosition());
        dockResize.observe(root);
        addEventListener('resize', () => applyDockPosition(), {signal: lifecycle.signal});
        lifecycle.signal.addEventListener('abort', () => dockResize.disconnect());
    }

    function modelButton(action) {
        const button = document.createElement('button');
        button.type = 'button';
        button.setAttribute('aria-haspopup', 'menu');
        button.setAttribute('aria-expanded', 'false');
        button.addEventListener('click', event => {
            event.stopPropagation();
            if (event.isTrusted) interruptPretranslation();
            if (!event.isTrusted || capture || pendingClick || !sessionOpen || !onPage()) return;
            if (modelMenu?.anchor === button) {
                closeModelMenu();
                return;
            }
            pendingClick = action;
            updateReaderButton();
        });
        button.addEventListener('keydown', event => {
            if (event.code === 'Space' || event.code === 'Enter') event.stopPropagation();
        });
        return button;
    }

    function closeModelMenu(animated = true) {
        const menu = modelMenu;
        if (!menu) return;
        modelMenu = undefined;
        menu.controller.abort();
        menu.anchor.setAttribute('aria-expanded', 'false');
        if (animated && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
            menu.node.classList.add('ym-out');
            setTimeout(() => menu.node.remove(), 160);
        } else {
            menu.node.remove();
        }
        scheduleDockHide(320);
    }

    /// The app sends the choices; only a trusted click on one of them is handed back, with the app's token.
    function showModelMenu({token, action, items, search: searchLabels = {}}) {
        if (!onPage() || !sessionOpen || capture || !toolbar?.root.isConnected || toolbar.models.hidden) return 'stale';
        const anchor = action === 'selectOCR' ? toolbar.ocrModel : toolbar.translationModel;
        closeModelMenu(false);
        ensureStyles();
        const node = document.createElement('div');
        node.className = 'ym-model-menu';
        node.dir = 'auto';
        applyThemeToNode(node);
        // The dock lives in the top layer; a later popover opens above it.
        node.setAttribute('popover', 'manual');
        node.setAttribute('role', 'menu');
        node.setAttribute('aria-label', anchor.textContent);
        const controller = new AbortController();
        const options = {signal: controller.signal};
        const rows = [];
        // A section (the manga's language) is a scrolling box of its own, with a search field above it.
        let section = null;
        function sectionBox(name, index) {
            if (section?.name === name) return section;
            const field = document.createElement('input');
            field.className = 'ym-menu-search';
            field.type = 'search';
            field.placeholder = searchLabels.placeholder || '';
            field.setAttribute('aria-label', searchLabels.placeholder || '');
            field.spellcheck = false;
            field.autocomplete = 'off';
            field.style.setProperty('--ym-i', String(index));
            const box = document.createElement('div');
            box.className = 'ym-menu-scroll';
            box.setAttribute('role', 'group');
            const empty = document.createElement('div');
            empty.className = 'ym-menu-empty';
            empty.textContent = searchLabels.empty || '';
            empty.hidden = true;
            node.append(field, box);
            box.append(empty);
            section = {name, field, box, empty};
            field.addEventListener('input', () => {
                // Keep the box's height while searching, so the menu stays put above its button.
                if (!box.style.height) box.style.height = `${box.offsetHeight}px`;
                const query = field.value.trim().toLowerCase();
                let shown = 0;
                for (const row of box.querySelectorAll('.ym-menu-item')) {
                    row.hidden = Boolean(query) && !row.dataset.search.includes(query);
                    if (!row.hidden) shown += 1;
                }
                empty.hidden = shown > 0;
                box.scrollTop = 0;
            }, options);
            field.addEventListener('keydown', event => {
                if (event.key !== 'Enter' || !event.isTrusted) return;
                // The first language left showing (a script's click would not count as the user's).
                box.querySelector('.ym-menu-item:not([hidden])')?.ymChoose?.();
                event.preventDefault();
            }, options);
            return section;
        }
        items.forEach((item, index) => {
            if (item.separator && index > 0) {
                const rule = document.createElement('div');
                rule.className = 'ym-menu-rule';
                rule.setAttribute('role', 'separator');
                rule.style.setProperty('--ym-i', String(index));
                node.append(rule);
            }
            const row = document.createElement(item.enabled ? 'button' : 'div');
            row.className = item.enabled ? 'ym-menu-item' : 'ym-menu-heading';
            row.style.setProperty('--ym-i', String(index));
            if (item.indent) row.dataset.indent = 'true';
            const check = document.createElement('span');
            check.className = 'ym-menu-check';
            check.setAttribute('aria-hidden', 'true');
            const title = document.createElement('span');
            title.className = 'ym-menu-title';
            title.textContent = item.title;
            row.append(check, title);
            if (item.enabled) {
                row.type = 'button';
                row.tabIndex = -1;
                row.setAttribute('role', 'menuitemradio');
                row.setAttribute('aria-checked', String(Boolean(item.checked)));
                const choose = () => {
                    if (modelMenu?.node !== node || !onPage()) return;
                    modelChoice = {token, key: item.key};
                    pendingClick = 'chooseModel';
                    closeModelMenu();
                    updateReaderButton();
                };
                row.ymChoose = choose;
                row.addEventListener('click', event => {
                    event.stopPropagation();
                    if (event.isTrusted) choose();
                }, options);
                row.addEventListener('pointerenter', () => {
                    // Leave the cursor in the search field while the pointer passes over the list.
                    if (document.activeElement !== section?.field) row.focus({preventScroll: true});
                }, options);
                rows.push(row);
            }
            if (item.section) {
                const box = sectionBox(item.section, index);
                row.dataset.search = `${item.title} ${item.search || ''}`.toLowerCase();
                box.box.insertBefore(row, box.empty);
            } else {
                node.append(row);
            }
        });
        for (const type of ['pointerdown', 'pointerup', 'wheel']) {
            node.addEventListener(type, event => event.stopPropagation(), {...options, passive: true});
        }
        document.body.append(node);
        node.showPopover();
        modelMenu = {node, anchor, controller};
        showDock();
        anchor.setAttribute('aria-expanded', 'true');
        placeModelMenu();

        document.addEventListener('pointerdown', event => {
            if (!node.contains(event.target) && !anchor.contains(event.target)) closeModelMenu();
        }, {...options, capture: true});
        addEventListener('keydown', event => {
            if (event.key === 'Escape' || event.key === 'Tab') {
                closeModelMenu();
                if (event.key === 'Escape') {
                    updateReaderButton();
                    anchor.focus({preventScroll: true});
                }
            } else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
                const step = event.key === 'ArrowDown' ? 1 : -1;
                const shown = rows.filter(row => !row.hidden);
                // From the search field, down goes to the first language it left showing.
                const at = document.activeElement === section?.field
                    ? shown.indexOf(section.box.querySelector('.ym-menu-item:not([hidden])')) - step
                    : shown.indexOf(document.activeElement);
                const next = shown[(at + step + shown.length) % shown.length];
                next?.focus({preventScroll: true});
                next?.scrollIntoView({block: 'nearest'});
                event.preventDefault();
            } else if (!node.contains(document.activeElement)) {
                return;
            }
            // The reader turns pages with these keys too.
            event.stopPropagation();
        }, {...options, capture: true});
        addEventListener('resize', placeModelMenu, options);
        // The dock can settle its size after the menu opens.
        const dockSize = new ResizeObserver(() => placeModelMenu());
        dockSize.observe(toolbar.root);
        controller.signal.addEventListener('abort', () => dockSize.disconnect());
        addEventListener('scroll', placeModelMenu, {...options, passive: true, capture: true});
        const current = rows.find(row => row.getAttribute('aria-checked') === 'true') ?? rows[0];
        current?.focus({preventScroll: true});
        // Show the chosen language in its box, not the top of the list.
        if (section && section.box.contains(current)) {
            section.box.scrollTop = current.offsetTop - section.box.offsetTop - (section.box.clientHeight - current.offsetHeight) / 2;
        }
        return 'shown';
    }

    function placeModelMenu(event) {
        if (!modelMenu) return;
        const {node, anchor} = modelMenu;
        if (event?.type === 'scroll' && node.contains(event.target)) return;
        const rect = anchor.getBoundingClientRect();
        // Above the whole dock, lined up with the button.
        // Layout box, not the painted one: the dock may still be running its entrance transform.
        const dock = toolbar.root;
        const edge = {
            top: Math.min(rect.top, dock.offsetTop),
            bottom: Math.max(rect.bottom, dock.offsetTop + dock.offsetHeight)
        };
        const gap = 10;
        const margin = 12;
        node.style.minWidth = `${Math.max(180, rect.width)}px`;
        node.style.maxHeight = '';
        const height = node.offsetHeight;
        const above = edge.top - gap - margin;
        const below = innerHeight - edge.bottom - gap - margin;
        const opensUp = above >= height || above >= below;
        node.style.maxHeight = `${Math.max(120, opensUp ? above : below)}px`;
        const width = node.offsetWidth;
        const left = Math.min(Math.max(margin, rect.left), innerWidth - width - margin);
        node.style.left = `${left}px`;
        node.style.top = opensUp ? 'auto' : `${edge.bottom + gap}px`;
        node.style.bottom = opensUp ? `${innerHeight - edge.top + gap}px` : 'auto';
        node.style.right = 'auto';
        node.dataset.side = opensUp ? 'top' : 'bottom';
        node.style.transformOrigin = `${rect.left + rect.width / 2 - left}px ${opensUp ? '100%' : '0'}`;
    }

    function takeModelChoice(token) {
        const choice = modelChoice;
        modelChoice = undefined;
        return choice?.token === token ? choice.key : '';
    }

//#if windows
    function shortLabel(key) {
        return labels.short?.[key] || labels[key];
    }

    function labelControl(control, caption, key) {
        const text = shortLabel(key);
        const description = labels[key];
        if (caption.textContent !== text) caption.textContent = text;
        if (description === text) {
            control.removeAttribute('title');
        } else if (control.title !== description) {
            control.title = description;
        }
    }

//#endif
    function configureToolbar(newLabels) {
        if (!onPage() || newLabels.route !== scope.route || !document.body) return false;
        labels = newLabels;
        if (newLabels.theme !== undefined || newLabels.appearance !== undefined) {
            setTheme({theme: newLabels.theme, appearance: newLabels.appearance});
        }
        if (!toolbar?.root.isConnected) toolbar = createToolbar();
        if (!autoTurnRestored) {
            // A reload or the next chapter starts a new script; carry the switch over from the app.
            autoTurnRestored = true;
            if (labels.autoTurnDefault && !autoTranslate) {
                autoTranslate = true;
                // An empty key makes the visible page count as a fresh turn, so it translates on its own.
                pageTurn = {key: ''};
            }
        }
//#if windows
        labelControl(toolbar.ocrModel, toolbar.ocrModel, 'ocrModel');
        labelControl(toolbar.translationModel, toolbar.translationModel, 'translationModel');
        labelControl(toolbar.autoTurn.parentElement, toolbar.autoTurnCaption, 'autoTurn');
//#else
        if (toolbar.ocrModel.textContent !== labels.ocrModel) toolbar.ocrModel.textContent = labels.ocrModel;
        if (toolbar.translationModel.textContent !== labels.translationModel) {
            toolbar.translationModel.textContent = labels.translationModel;
        }
        if (toolbar.autoTurnCaption.textContent !== labels.autoTurn) toolbar.autoTurnCaption.textContent = labels.autoTurn;
//#endif
        for (const [node, text] of [[toolbar.redo, labels.redoPage || '重新翻译本页'],
            [toolbar.fix, labels.fixBubbles || '修改气泡：重新翻译或调整识别框']]) {
            if (node.title !== text) {
                node.title = text;
                node.setAttribute('aria-label', text);
            }
        }
        if (toolbar.add.title !== labels.add) {
            toolbar.add.title = labels.add;
            toolbar.add.setAttribute('aria-label', labels.add);
        }
        if (toolbar.close.title !== labels.close) {
            toolbar.close.title = labels.close;
            toolbar.close.setAttribute('aria-label', labels.close);
        }
        const dragHint = labels.dockDragHint || '拖动调整位置，贴近浏览器边缘松手可自动隐藏';
        if (toolbar.grip.title !== dragHint) toolbar.grip.title = dragHint;
        updateReaderButton();
        return true;
    }

    function showReader(newLabels) {
        if (!configureToolbar(newLabels)) return 'inactive';
//#if ios
        dismissed = false;
//#endif
        automaticToolbar = true;
        sessionOpen = true;
        watchCachedTranslations();
        syncCachedTranslations();
        updateReaderButton();
        return 'ready';
    }

    function readerAction(newLabels) {
//#if ios
        if (dismissed) return 'dismissed';
//#endif
        if (!capture && deferredMangaDexIndex) {
            setMangaDexPages(deferredMangaDexIndex);
            deferredMangaDexIndex = undefined;
        }
        if (!configureToolbar(newLabels)) return 'inactive';
        dropAbandonedJobs();
        // A canvas viewer redraws the same canvas for the next page, which changes nothing in the document.
        if ((mangaDexChapter || layer?.pages.some(page => page.fingerprint)) && !capture && sessionOpen) {
            const pages = currentReaderPages();
            // The reader can replace its image before the new source finishes decoding.
            if (pages.length && !layerMatchesPages(pages)) syncCachedTranslations(pages);
        }
        const action = pendingClick ?? (capture ? 'idle' : takePageTurn() ? 'auto' :
            // The page list request returns at once; asking first keeps the whole window of pages ahead in reach.
            takeMangaDexIndexRequest() ? 'loadMangaDexPages' : nextPretranslation() ? 'pretranslate' :
            sessionOpen ? 'ready' : 'inactive');
        pendingClick = undefined;
        return action;
    }

    function sectionKey(sections) {
        return JSON.stringify(sections.map(page => page.section).sort());
    }

    function trackPageTurn(sections) {
        if (!autoTranslate || !sections.length) return;
        const key = sectionKey(sections);
        if (pageTurn?.key !== key) pageTurn = {key, readyAt: performance.now() + pageTurnDelay};
    }

    function shouldTranslateSection(section, automatic) {
        return !translatedSections.has(section.section) && (!automatic || !automaticallyAttempted.has(section.section));
    }

    function takePageTurn() {
        if (!sessionOpen || !autoTranslate || document.hidden || !(pageTurn?.readyAt <= performance.now())) return false;
        // The observer may have seen a slide while it was still moving. Check the visible pages again before sending work.
        const {sections} = syncCachedTranslations();
        if (!sections.length || !(pageTurn?.readyAt <= performance.now())) return false;
        pageTurn.readyAt = undefined;
        pageTurn.dispatched = sections.some(page => shouldTranslateSection(page, true) && !inBackground(page));
        return pageTurn.dispatched;
    }

    function pageNumber(image) {
        const match = /^(?:page[\s_-]*(\d+)(?:\s+of\s+\d+)?|第\s*(\d+)\s*[页頁])$/i.exec(image.alt.trim());
        const number = Number(image.dataset.pageNumber || match?.[1] || match?.[2]);
        return Number.isSafeInteger(number) && number > 0 ? number : 0;
    }

    function upcomingSections(readingPages, sections, limit) {
        const numbered = readingPages.every(page => page.number > 0);
        const last = numbered
            ? readingPages.reduce((a, b) => b.number > a.number ? b : a)
            : readingPages.reduce((a, b) => a.image.compareDocumentPosition(b.image) & Node.DOCUMENT_POSITION_FOLLOWING
                ? b : a);
        const strips = sections.filter(page => page.key === last.key).map(page => page.strip).filter(Number.isInteger);
        const start = strips.length ? Math.max(...strips) + 1 : stripCount(last);
        const upcoming = start < stripCount(last) ? pageSections(last, start, start + limit) : [];
        if (upcoming.length === limit) return upcoming;

        const rect = last.image.getBoundingClientRect();
        const images = [...document.images].filter(image => !readingPages.some(page => page.image === image));
        let candidates;
        if (numbered) {
            const byNumber = new Map(images.filter(usablePageImage).map(image =>
                [mangaDexPageNumber(image) || pageNumber(image), image]));
            for (let number = last.number + 1; upcoming.length < limit; number++) {
                const image = byNumber.get(number);
                if (image) {
                    upcoming.push(...pageSections(readerPage(image), 0, limit - upcoming.length));
                } else if (mangaDexIndex?.expiresAt > performance.now() && mangaDexIndex.files[number - 1]) {
                    const key = mangaDexKey(number);
                    upcoming.push({mangaDexPage: number, key, section: key, source: '', ready: true});
                } else {
                    break;
                }
            }
            return upcoming;
        } else {
            // Unnumbered scroll readers expose their sequence as stacked images along the same column.
            candidates = images.filter(image => {
                if (!(last.image.compareDocumentPosition(image) & Node.DOCUMENT_POSITION_FOLLOWING)) return false;
                const next = image.getBoundingClientRect();
                const overlap = Math.min(rect.right, next.right) - Math.max(rect.left, next.left);
                return next.top >= rect.bottom - 8 && next.height >= 180 && overlap >= 0.75 * rect.width;
            });
        }
        for (const image of candidates) {
            if (!usablePageImage(image)) break;
            upcoming.push(...pageSections(readerPage(image), 0, limit - upcoming.length));
            if (upcoming.length === limit) break;
        }
        return upcoming;
    }

    function usablePageImage(image) {
        return image?.complete && image.naturalWidth >= 240 && image.naturalHeight >= 240;
    }

    function takeMangaDexIndexRequest() {
        const now = performance.now();
        if (!mangaDexChapter || !sessionOpen || !autoTranslate || document.hidden || !(labels?.pretranslationPages > 0) ||
            now < nextMangaDexIndexRequest || mangaDexIndex?.expiresAt > now) return false;
        const sections = currentReaderPages().flatMap(visibleSections);
        if (!sections.length || sections.some(awaitsForegroundTranslation)) return false;
        nextMangaDexIndexRequest = now + 45_000;
        return true;
    }

    function setMangaDexPages(index) {
        if (!onPage() || index.chapter !== mangaDexChapter || !index.files?.length) return 'stale';
        if (capture) {
            deferredMangaDexIndex = index;
            return 'deferred';
        }
        const previous = currentReaderPages();
        const numbers = new Map();
        for (const files of [index.files, index.dataSaver]) {
            files.forEach((name, position) => numbers.set(name, position + 1));
        }
        mangaDexIndex = {files: index.files, numbers, expiresAt: performance.now() + index.expiresAfter * 1000};
        const known = currentReaderPages();
        let rekeyed = false;
        for (const old of previous) {
            const active = known.find(page => page.image === old.image);
            if (!active || old.key === active.key) continue;
            rekeyed = true;
            const saved = pageRegions.get(old.key);
            if (saved && !pageRegions.has(active.key)) pageRegions.set(active.key, saved);
            pageRegions.delete(old.key);
            for (const states of [translatedSections, reviewedSections, originalPages, automaticallyAttempted, cancelledSections]) {
                for (const key of [...states]) {
                    if (key !== old.key && !key.startsWith(`${old.key}:strip:`)) continue;
                    states.delete(key);
                    states.add(active.key + key.slice(old.key.length));
                }
            }
        }
        if (rekeyed) clearLayer();
        syncCachedTranslations();
        return 'ready';
    }

    function nextPretranslation() {
        const limit = Math.min(10, Math.max(0, Math.floor(labels?.pretranslationPages || 0)));
        if (!limit || !sessionOpen || !autoTranslate || document.hidden || background) return;
        const readingPages = currentReaderPages();
        const sections = readingPages.flatMap(visibleSections);
        // The visible pages go first, but one that already failed must not stop the pages ahead.
        if (!sections.length || sections.some(awaitsForegroundTranslation)) return;
        const anchor = sectionKey(sections);
        const pages = upcomingSections(readingPages, sections, limit).filter(page => {
            if (translatedSections.has(page.section) || pretranslationAttempted.has(page.section) ||
                cancelledSections.has(page.section)) return false;
            const failure = pretranslationFailures.get(page.section);
            return !failure || (failure.anchor !== anchor && failure.count < pretranslationRetries);
        }).slice(0, pretranslationBatch);
        if (pages.length) return {pages, anchor};
    }

    /// A background job survives page turns while its pages are still on screen or ahead. Visible
    /// pages it does not cover, or a jump elsewhere, take priority.
    function pretranslationStillUseful(request) {
        const limit = Math.min(10, Math.floor(labels?.pretranslationPages || 0));
        if (limit <= 0) return false;
        const readingPages = currentReaderPages();
        const sections = readingPages.flatMap(visibleSections);
        // The reader may still be swapping in the next image.
        if (!sections.length) return true;
        const wanted = new Set(sections.map(page => page.section));
        for (const page of upcomingSections(readingPages, sections, limit)) wanted.add(page.section);
        return request.pages.every((page, index) => request.committed?.has(index) || wanted.has(page.section));
    }

    /// How many pages after the visible ones can be read without waiting, and one bar for the page
    /// being translated in the background.
    /// A page still being translated in the background shows the same scanning beam and running
    /// boxes as foreground work when the reader turns to it.
    function visibleBackgroundTargets(job = background) {
        if (!job || !current(job)) return [];
        const shown = currentReaderPages();
        if (!shown.length) return [];
        const visibleKeys = new Set(shown.flatMap(visibleSections).map(page => page.section));
        return job.pages.flatMap((page, index) => {
            if (job.committed?.has(index) || translatedSections.has(page.section)) return [];
            if (!visibleKeys.has(page.section)) return [];
            const visiblePage = shown.find(candidate => candidate.key === page.key);
            return visiblePage ? [{index, section: page.section, page: {...visiblePage, area: page.area}}] : [];
        });
    }

    function syncBackgroundPreview() {
        const job = background;
        const targets = job && !capture ? visibleBackgroundTargets(job) : [];
        const key = targets.map(target => target.page.key).join('|');
        if (job?.preview && (job.preview.key !== key || !targets.length)) {
            job.preview.controller.abort();
            job.preview.root.remove();
            job.preview.output?.node.remove();
            job.preview = undefined;
        }
        if (!targets.length) return;
        if (!job.preview) {
            ensureStyles();
            const root = document.createElement('div');
            root.className = 'ym-reader-preview';
            const controller = new AbortController();
            const surfaces = targets.map(() => {
                const node = document.createElement('div');
                node.className = 'ym-reader-surface';
                const beam = document.createElement('div');
                beam.className = 'ym-reader-scan';
                node.append(beam);
                root.append(node);
                return {node, beam};
            });
            document.body.append(root);
            job.preview = {key, root, controller, surfaces, boxes: new Map(), targets};
            const reposition = () => placeBackgroundPreview(job);
            addEventListener('scroll', reposition, {passive: true, capture: true, signal: controller.signal});
            addEventListener('resize', reposition, {signal: controller.signal});
        }
        const preview = job.preview;
        if (job.phase === 'translating' && job.located) {
            let order = 0;
            for (const region of job.located) {
                const target = targets.find(candidate => candidate.index === region.page);
                if (!target || preview.boxes.has(region.id)) continue;
                const node = document.createElement('div');
                node.className = 'ym-reader-box ym-pop';
                node.dataset.n = String(preview.boxes.size + 1);
                node.style.setProperty('--ym-i', String(order++));
                node.addEventListener('animationend', event => {
                    if (event.animationName === 'ym-stamp') node.classList.remove('ym-pop');
                });
                preview.root.append(node);
                preview.boxes.set(region.id, {node, region, target});
            }
            for (const [id, {node}] of preview.boxes) {
                const state = job.finished?.has(id) ? 'done' : job.active?.has(id) ? 'active' : '';
                if (node.dataset.state !== state) node.dataset.state = state;
            }
            // Show bubbles whose translation already returned while the rest of the page is still running.
            for (const bubble of job.results ?? []) {
                const target = preview.targets.find(candidate => candidate.index === bubble.page);
                if (!target || !attached(target.page)) continue;
                preview.output ??= translationLayer(preview.targets.map(candidate => candidate.page), true);
                addTranslationTarget(preview.output, target.page, bubble, true);
            }
        }
        placeBackgroundPreview(job);
    }

    function placeBackgroundPreview(job) {
        const preview = job?.preview;
        if (!preview) return;
        preview.targets.forEach((target, index) => {
            const {node, beam} = preview.surfaces[index];
            const bounds = visibleBounds(target.page.image);
            node.style.display = bounds ? 'block' : 'none';
            position(node, unitArea, pageRect(target.page));
            node.classList.toggle('ym-scanning', job.phase === 'scanning');
            beam.hidden = job.phase !== 'scanning';
        });
        for (const target of preview.output?.targets.values() ?? []) updateTranslationTarget(target);
        for (const {node, region, target} of preview.boxes.values()) {
            const targetIndex = preview.targets.indexOf(target);
            const translated = preview.output?.targets.get(translationTargetID(targetIndex, region.id))?.visible;
            const visible = visibleBounds(target.page.image) && !translated && !job.skipped?.has(region.id);
            node.style.display = visible ? 'block' : 'none';
            position(node, region.area, pageRect(target.page));
        }
    }

    function updateAheadStatus(phase = current(capture) && !capture.pretranslation ? capture.phase : undefined) {
        syncBackgroundPreview();
        if (!toolbar?.ahead) return;
        const limit = Math.min(10, Math.max(0, Math.floor(labels?.pretranslationPages || 0)));
        // Stays visible while the visible page is translated or a bubble is retried.
        const show = Boolean(limit && sessionOpen && autoTranslate && labels?.ahead);
        let pages = [];
        let sections = [];
        if (show) {
            const readingPages = currentReaderPages();
            sections = readingPages.flatMap(visibleSections);
            if (sections.length) pages = upcomingSections(readingPages, sections, limit);
        }
        toolbar.ahead.hidden = !show || !sections.length;
        if (toolbar.ahead.hidden) return;
        // Only an unbroken run counts: these are the pages that can be read in a row.
        let ready = 0;
        while (ready < pages.length && (translatedSections.has(pages[ready].section) ||
            pretranslationAttempted.has(pages[ready].section))) ready++;
        const working = Boolean(background);
        const waiting = !working && !pages.length && Boolean(mangaDexChapter) &&
            !(mangaDexIndex?.expiresAt > performance.now());
//#if windows
        const key = waiting && !ready ? 'aheadWaiting' : 'ahead';
        const fullLabel = labels[key].replace('{count}', String(ready));
        const label = shortLabel(key).replace('{count}', String(ready));
//#else
        const label = waiting && !ready ? labels.aheadWaiting : labels.ahead.replace('{count}', String(ready));
//#endif
        if (toolbar.aheadLabel.textContent !== label) toolbar.aheadLabel.textContent = label;
//#if windows
        if (toolbar.ahead.title !== fullLabel) toolbar.ahead.title = fullLabel;
//#endif
        const count = `${ready}/${limit}`;
        if (toolbar.aheadCount.textContent !== count) toolbar.aheadCount.textContent = count;
        const track = toolbar.aheadTrack;
        track.hidden = !working && !waiting;
        track.toggleAttribute('data-waiting', waiting);
        let progress = 0;
        if (working && background.located) {
            const index = background.pages.findIndex((page, at) => !background.committed?.has(at));
            const own = background.located.filter(region => region.page === index);
            progress = own.length ? own.filter(region => background.finished?.has(region.id)).length / own.length : 0;
        }
        track.style.setProperty('--ym-fill', String(working ? Math.max(.06, progress) : 0));
        if (ready > Number(toolbar.ahead.dataset.ready ?? ready)) {
            toolbar.aheadCount.classList.remove('ym-bump');
            void toolbar.aheadCount.offsetWidth;
            toolbar.aheadCount.classList.add('ym-bump');
        }
        toolbar.ahead.dataset.ready = String(ready);
    }

    function inBackground(page) {
        return Boolean(background?.pages.some((target, index) =>
            target.section === page.section && !background.committed?.has(index)));
    }

    function awaitsForegroundTranslation(page) {
        return !translatedSections.has(page.section) && !automaticallyAttempted.has(page.section) &&
            !reviewedSections.has(page.section);
    }

    function interruptPretranslation() {
        // Work on the visible pages runs beside background pretranslation; nothing to stop.
    }

    function clearBackground() {
        const job = background;
        background = undefined;
        if (job) releasePageImages(job);
        if (job?.preview) {
            job.preview.controller.abort();
            job.preview.root.remove();
            job.preview.output?.node.remove();
            job.preview = undefined;
        }
        if (job) rearmVisiblePages();
        updateReaderButton();
    }

    function rememberCancelledToken(token) {
        if (!token) return;
        cancelledTokens.add(token);
        if (cancelledTokens.size > 24) {
            cancelledTokens.delete(cancelledTokens.values().next().value);
        }
    }

    function discardPendingRegions(request) {
        if (!request?.token || !request.locations?.size) return;
        const prefix = `${request.token}:`;
        for (const page of request.pages) {
            const existing = pageRegions.get(page.key);
            if (!existing) continue;
            const kept = existing.filter(region => !(region.id.startsWith(prefix) && !region.text));
            if (kept.length !== existing.length) {
                if (kept.length) pageRegions.set(page.key, kept);
                else pageRegions.delete(page.key);
            }
        }
    }

    /// Cancels only the active translation on the current page, preserving any already-preloaded pages ahead.
    function cancelActiveTranslation() {
        if (capture?.phase === 'drawing') {
            clearCapture();
            return;
        }
        if (capture && !capture.pretranslation) {
            const cancelled = capture;
            if (cancelled.token) rememberCancelledToken(cancelled.token);
            if (cancelled.phase === 'queued') {
                if (pendingClick === 'manual') pendingClick = undefined;
                cancelledPendingManual = true;
            }
            discardPendingRegions(cancelled);
            if (!cancelled.manual) {
                for (const page of cancelled.pages) {
                    if (!page.section) continue;
                    automaticallyAttempted.add(page.section);
                    cancelledSections.add(page.section);
                }
            }
            if (pageTurn) {
                pageTurn.readyAt = undefined;
                pageTurn.dispatched = false;
            }
            clearCapture();
            syncCachedTranslations();
            return;
        }
        const visibleBg = visibleBackgroundTargets();
        if (!visibleBg.length || !background) return;
        rememberCancelledToken(background.token);
        for (const target of visibleBg) {
            automaticallyAttempted.add(target.section);
            cancelledSections.add(target.section);
        }
        if (pageTurn) {
            pageTurn.readyAt = undefined;
            pageTurn.dispatched = false;
        }
        clearBackground();
        syncCachedTranslations();
    }

    function captureState(token) {
        if (cancelledTokens.has(token)) return 'cancelled';
        if (capture?.token === token) {
            capture.touchedAt = performance.now();
            if (isReadingPage(capture)) return 'active';
        }
        return 'stale';
    }

    function requestFor(token) {
        const request = capture?.token === token ? capture : background?.token === token ? background : undefined;
        if (request) request.touchedAt = performance.now();
        return request && isReadingPage(request) ? request : undefined;
    }

    /// A job the app has stopped talking to (a lost finish call, a crashed request) must not block
    /// the reader forever.
    function dropAbandonedJobs() {
        const now = performance.now();
        if (background && now - (background.touchedAt ?? now) > 30_000) clearBackground();
        if (capture?.token && ['scanning', 'translating'].includes(capture.phase) &&
            now - (capture.touchedAt ?? now) > 45_000) {
            resetPage();
        }
    }

    function pretranslationActive(token) {
        if (background?.token === token) background.touchedAt = performance.now();
        return Boolean(background && background.token === token && isReadingPage(background));
    }

    function readerLocation() {
        const path = /^(?:www\.)?mangadex\.org$/.test(location.hostname)
            ? location.pathname.match(/^\/chapter\/[^/]+/)?.[0] ?? location.pathname
            : location.pathname;
        const query = new URLSearchParams(location.search);
        for (const key of ['page', 'p', 'layout']) query.delete(key);
        query.sort();
        return `${path}?${query}`;
    }
    const initialReader = readerLocation();
//#if ios
    (window.navigation ?? window.__ymNavigation)?.addEventListener('currententrychange', () => {
//#else
    window.navigation?.addEventListener('currententrychange', () => {
//#endif
        if (onPage()) return;
        if (location.origin !== scope.origin || readerLocation() !== initialReader) {
            dispose();
            return;
        }
        scope.route = pageRoute();
        if (pageTurn?.dispatched || pageTurn?.readyAt) {
            pageTurn.dispatched = false;
            pageTurn.readyAt = performance.now() + pageTurnDelay;
        }
        // Background work for pages ahead outlives the page turn; the app checks it is still wanted.
        if (background) background.route = scope.route;
        // Fixing bubbles is for the page it was turned on for; the next page reads clean.
        fixingBubbles = false;
        resetPage();
    }, {signal: lifecycle.signal});
    addEventListener('pagehide', dispose, {signal: lifecycle.signal});
    document.addEventListener('fullscreenchange', updateReaderButton, {signal: lifecycle.signal});
    addEventListener('pointermove', event => {
        if ((capture && !capture.pretranslation) || pendingClick || !layer) { showBubbleActions(); return; }
        if (hovered?.group.contains(event.target)) return;
        const containsPointer = target => {
            const rect = target.hit;
            return rect && event.clientX >= rect.left && event.clientX <= rect.right &&
                event.clientY >= rect.top && event.clientY <= rect.bottom;
        };
        const hoveredTarget = [...layer.targets.values()].filter(containsPointer)
            .sort((a, b) => a.hit.size - b.hit.size)[0];
        showBubbleActions(hoveredTarget);
    }, {passive: true, signal: lifecycle.signal});
    addEventListener('pointerout', event => {
        if (!event.relatedTarget) showBubbleActions();
    }, {passive: true, signal: lifecycle.signal});
    addEventListener('scroll', () => showBubbleActions(), {capture: true, passive: true, signal: lifecycle.signal});

    function imageData(image, area = unitArea) {
        const canvas = document.createElement('canvas');
        const width = Math.max(1, image.naturalWidth * area.width);
        const height = Math.max(1, image.naturalHeight * area.height);
        const scale = Math.min(1, 1900 / Math.max(width, height));
        canvas.width = Math.max(1, Math.round(width * scale));
        canvas.height = Math.max(1, Math.round(height * scale));
        const context = canvas.getContext('2d', {alpha: false});
        context.fillStyle = 'white';
        context.fillRect(0, 0, canvas.width, canvas.height);
        context.drawImage(image, image.naturalWidth * area.x, image.naturalHeight * area.y, width, height,
            0, 0, canvas.width, canvas.height);
        return canvas.toDataURL('image/jpeg', 0.83).split(',')[1];
    }

    function readPages(request) {
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 4500);
        request.imageLoads = controller;
        Promise.all(request.pages.filter(page => !page.mangaDexPage).map(page => readPage(page, controller.signal)))
            .finally(() => clearTimeout(timeout));
    }

    function releasePageImages(request) {
        request.imageLoads?.abort();
        request.imageLoads = undefined;
        request.pages.forEach(page => { delete page.data; });
    }

    async function readPage(page, signal) {
        try {
            page.data = imageData(page.image, page.area);
        } catch {
            try {
                const response = await fetch(page.source, {signal});
                if (!response.ok) return;
                const url = URL.createObjectURL(await response.blob());
                try {
                    const image = new Image();
                    image.src = url;
                    await image.decode();
                    if (!signal.aborted) page.data = imageData(image, page.area);
                } finally {
                    URL.revokeObjectURL(url);
                }
            } catch {
                // The app can read the original HTTPS image when the reader's canvas is tainted.
            }
        } finally {
            page.ready = true;
        }
    }

    function clearLayer(animated = false) {
        showBubbleActions();
        fadingLayer?.remove();
        fadingLayer = undefined;
        const node = layer?.node;
        if (animated && node && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
            fadingLayer = node;
            node.classList.add('ym-out');
            setTimeout(() => {
                node.remove();
                if (fadingLayer === node) fadingLayer = undefined;
            }, 300);
        } else {
            node?.remove();
        }
        layer = undefined;
        updateReaderButton();
    }

    // Which manga this is, for its glossary of names: MangaDex's series link, elsewhere the page title
    // without its numbers (the chapter changes, the series name does not).
    function seriesKey() {
        const link = mangaDexChapter && document.querySelector('a[href^="/title/"]')?.getAttribute('href');
        const id = link && /^\/title\/([\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12})/i.exec(link)?.[1];
        if (id) return `mangadex:${id.toLowerCase()}`;
        const title = document.title.replace(/\d+/g, '#').replace(/\s+/g, ' ').trim().slice(0, 160);
        return title ? `${location.hostname}:${title}` : '';
    }

    function begin({token, route, manual = false, automatic = false, pretranslation = false}) {
        if (!onPage() || route !== scope.route) return {state: 'stale'};
        if (pretranslation) {
            const next = nextPretranslation();
            if (!next) return {state: 'idle'};
            const {pages, anchor} = next;
            background = {token, route, phase: 'scanning', pages, anchor, pretranslation, results: [],
                touchedAt: performance.now()};
            readPages(background);
            updateReaderButton();
            return {state: 'started', series: seriesKey()};
        }
        if (manual) {
            if (capture?.phase !== 'queued' || !isReadingPage(capture)) {
                if (cancelledPendingManual) {
                    cancelledPendingManual = false;
                    return {state: 'cancelled'};
                }
                return {state: 'stale'};
            }
            cancelledPendingManual = false;
            capture.token = token;
            capture.phase = 'scanning';
            readPages(capture);
            capture.update();
            updateReaderButton();
            return {state: 'started', series: seriesKey()};
        }
        if (capture) return {state: 'idle'};
//#if ios
        dismissed = false;
//#endif
        sessionOpen = true;
        const {pages: readingPages, sections} = syncCachedTranslations();
        if (automatic && (!autoTranslate || !pageTurn?.dispatched)) return {state: 'idle'};
        if (automatic && (document.hidden || !sections.length)) {
            pageTurn.dispatched = false;
            pageTurn.readyAt = performance.now() + pageTurnDelay;
            return {state: 'idle'};
        }
        if (pageTurn) {
            pageTurn.readyAt = undefined;
            pageTurn.dispatched = false;
        }
        if (!readingPages.length) return {state: 'noImages'};
        if (!automatic && readyMode === 'restore') {
            for (const page of readingPages) {
                if (pageRegions.get(page.key)?.some(region => region.text)) originalPages.add(page.key);
            }
            clearLayer(true);
            syncCachedTranslations();
            return {state: 'restored'};
        }
        if (!automatic && readyMode === 'cached') {
            for (const page of readingPages) {
                originalPages.delete(page.key);
                for (const region of pageRegions.get(page.key) ?? []) delete region.showOriginal;
            }
            clearLayer();
            syncCachedTranslations();
            return {state: 'cached'};
        }
        // Pages the background job is already translating finish there; the reader shows its progress.
        const untranslated = sections.filter(page => shouldTranslateSection(page, automatic) && !inBackground(page));
        if (!untranslated.length) return {state: automatic || sections.some(inBackground) ? 'idle' : 'noBubbles'};
        if (!automatic) {
            for (const page of untranslated) {
                automaticallyAttempted.delete(page.section);
                cancelledSections.delete(page.section);
            }
        }
        capture = {token, route, phase: 'scanning', pages: untranslated, readingPages, automatic,
            touchedAt: performance.now()};
        updateReaderButton();
        readPages(capture);
        beginPreview(capture);
        return {state: 'started', series: seriesKey()};
    }

    function pages(token) {
        const request = requestFor(token);
        if (!request) return {state: cancelledTokens.has(token) ? 'cancelled' : 'stale'};
        if (!request.pages.every(page => page.ready)) return {state: 'pending'};
        return {state: 'ready', pages: request.pages.map((page, index) => ({
            index, source: page.source, crop: page.area, owned: page.owned, retry: page.retry,
            mangaDexPage: page.mangaDexPage,
            chunks: Math.ceil((page.data?.length || 0) / chunkSize)
        }))};
    }

    function chunk({token, index, part}) {
        const request = requestFor(token);
        const page = request?.pages[index];
        const data = page?.data;
        if (!data) return '';
        const end = (part + 1) * chunkSize;
        if (end >= data.length) delete page.data;
        return data.slice(part * chunkSize, end);
    }

    function paintedRect(image) {
        const rect = image.getBoundingClientRect();
        const style = getComputedStyle(image);
        if (style.objectFit !== 'contain' && style.objectFit !== 'scale-down' && style.objectFit !== 'cover') return rect;
        const wide = rect.width / image.naturalWidth;
        const tall = rect.height / image.naturalHeight;
        const scale = style.objectFit === 'cover' ? Math.max(wide, tall) :
            Math.min(wide, tall, style.objectFit === 'scale-down' ? 1 : Infinity);
        const width = image.naturalWidth * scale;
        const height = image.naturalHeight * scale;
        const [left, top] = style.objectPosition.split(' ').map(value => parseFloat(value));
        return {left: rect.left + (rect.width - width) * (Number.isFinite(left) ? left / 100 : 0.5),
                top: rect.top + (rect.height - height) * (Number.isFinite(top) ? top / 100 : 0.5), width, height};
    }

    function pageRect(page) {
        const rect = paintedRect(page.image);
        const area = page.area ?? unitArea;
        return {left: rect.left + area.x * rect.width, top: rect.top + area.y * rect.height,
            width: rect.width * area.width, height: rect.height * area.height};
    }

    function fit(box, width, height, preferredSize) {
        box.style.display = 'grid';
        // Scrolling moves a translation without resizing it: keep the layout already found.
        const key = `${Math.round(width)}x${Math.round(height)}:${preferredSize}`;
        if (box.ymFitKey === key) return box.ymFits;
        const fits = (box.ymShape && fitShaped(box, width, height, preferredSize)) ||
            fitPlain(box, width, height, preferredSize);
        box.ymFitKey = key;
        box.ymFits = fits;
        return fits;
    }

    function fitPlain(box, width, height, preferredSize) {
        const padding = Math.max(1, Math.min(width, height) * 0.035);
        const text = box.firstChild;
        box.style.padding = `${padding}px`;
        for (let size = Math.floor(Math.min(preferredSize, height * 0.72, width * 0.35)); size >= 7; size--) {
            text.style.fontSize = `${size}px`;
            // Compare DOM widths in the same units. scrollWidth is rounded even when the page is scaled.
            if (text.getBoundingClientRect().height <= height - 2 * padding &&
                text.scrollWidth <= text.clientWidth) return true;
        }
        return false;
    }

    function position(node, area, image) {
        Object.assign(node.style, {
            width: `${image.width * area.width}px`, height: `${image.height * area.height}px`,
            left: `${image.left + image.width * area.x}px`, top: `${image.top + image.height * area.y}px`
        });
    }

    function observePages(request, update, controller) {
        const pages = request?.pages;
        const controls = '#ym-reader-tools,.ym-reader-preview,.ym-reader-layer,.ym-reader-notice';
        const isReaderControl = node => node instanceof Element && node.closest(controls);
        const concernsPages = node => node instanceof Element && !isReaderControl(node) &&
            (!pages || pages.some(({image}) => node.contains(image)));
        let frame;
        const schedule = () => {
            if (frame === undefined) {
                frame = requestAnimationFrame(() => {
                    frame = undefined;
                    update();
                });
            }
        };
        const listener = {passive: true, capture: true, signal: controller.signal};
        addEventListener('scroll', schedule, listener);
        addEventListener('resize', schedule, listener);
        addEventListener('transitionend', event => {
            if (concernsPages(event.target)) schedule();
        }, listener);
        addEventListener('load', event => {
            if (event.target instanceof HTMLImageElement && concernsPages(event.target)) schedule();
        }, listener);
        const resize = new ResizeObserver(schedule);
        if (pages) pages.forEach(page => resize.observe(page.image));
        else resize.observe(document.body);
        const mutations = new MutationObserver(records => {
            const pageChanged = records.some(record => {
                if (isReaderControl(record.target)) return false;
                if (record.type !== 'childList') return concernsPages(record.target);
                return [...record.addedNodes, ...record.removedNodes].some(node =>
                    node instanceof Element && !isReaderControl(node));
            });
            if (pageChanged) schedule();
        });
        mutations.observe(document.body, {subtree: true, childList: true, attributes: true,
            attributeFilter: ['src', 'srcset', 'hidden', 'class', 'style']});
        controller.signal.addEventListener('abort', () => {
            resize.disconnect();
            mutations.disconnect();
            if (frame !== undefined) cancelAnimationFrame(frame);
        });
    }

    function matchesCapture(token) {
        if (capture?.token === token) capture.touchedAt = performance.now();
        return capture && capture.token === token && isReadingPage(capture);
    }

    function clearCapture() {
        const previous = capture;
        capture = undefined;
        if (previous) releasePageImages(previous);
        previous?.controller?.abort();
        previous?.root?.remove();
        previous?.output?.node.remove();
        updateReaderButton();
    }

    function resetPage() {
        pendingClick = undefined;
        modelChoice = undefined;
        closeModelMenu(false);
//#if ios
        discardPendingRegions(capture);
//#endif
        clearCapture();
        clearLayer();
        clearTimeout(noticeTimer);
        notice?.remove();
        notice = undefined;
        syncCachedTranslations();
    }

    function startManualSelection(target) {
        const {pages: readingPages} = syncCachedTranslations();
        const index = target ? readingPages.findIndex(page => page.image === target.page.image) : -1;
        if (target ? index < 0 : !canSupplement || !readingPages.length) return;
        showBubbleActions();
        const request = {route: scope.route, phase: 'drawing', pages: readingPages, readingPages,
            replacementID: target?.bubble.id};
        capture = request;
        beginPreview(request);
        if (target) {
            const item = appendRegion(request, {id: '0', page: index, area: target.bubble.selection}, true);
            enableBoxAdjustment(request, item);
            request.update();
        }
        updateReaderButton();
    }

    // Removes the box drawn last while choosing regions; the others keep their numbers.
    function undoLastBox() {
        if (capture?.phase !== 'drawing' || capture.replacementID || !capture.items.length) return;
        const item = capture.items.pop();
        item.node.remove();
        capture.update();
        updateReaderButton();
    }

    function submitManualSelection(request) {
        if (capture !== request || request.phase !== 'drawing' || !request.items.length || !isReadingPage(request)) return;
        const pages = request.items.map(item => ({
            ...request.pages[item.page], area: item.area, replaces: request.replacementID
        }));
        queueRegions(pages, request.readingPages, request.replacementID);
    }

    function beginPreview(request) {
        const root = document.createElement('div');
        root.className = 'ym-reader-preview';
        const controller = new AbortController();
        request.root = root;
        request.controller = controller;
        request.items = [];
        request.surfaces = request.pages.map((_, index) => {
            const node = document.createElement('div');
            node.className = 'ym-reader-surface';
            const beam = document.createElement('div');
            beam.className = 'ym-reader-scan';
            node.append(beam);
            root.append(node);
            node.addEventListener('pointerdown', event => startDraw(event, request, index));
            node.addEventListener('click', event => event.stopPropagation());
            return {node, beam};
        });
        request.update = () => {
            if (capture !== request) return;
            if (!isReadingPage(request)) {
                resetPage();
                return;
            }
            const drawing = request.phase === 'drawing';
            request.surfaces.forEach(({node, beam}, index) => {
                const page = request.pages[index];
                const {image} = page;
                node.style.display = visibleBounds(image) ? 'block' : 'none';
                const rect = pageRect(page);
                position(node, unitArea, rect);
                const bounds = visibleBounds(image);
                if (bounds) {
                    const top = Math.max(0, bounds.top - rect.top);
                    const right = Math.max(0, rect.left + rect.width - bounds.right);
                    const bottom = Math.max(0, rect.top + rect.height - bounds.bottom);
                    const left = Math.max(0, bounds.left - rect.left);
                    node.style.clipPath = `inset(${top}px ${right}px ${bottom}px ${left}px)`;
                }
                node.classList.toggle('ym-draw', drawing);
                node.classList.toggle('ym-scanning', request.phase === 'scanning');
                beam.hidden = request.phase !== 'scanning';
            });
            for (const target of request.output?.targets.values() ?? []) updateTranslationTarget(target);
            for (const item of request.items) {
                const page = request.pages[item.page];
                const translated = request.output?.targets.get(translationTargetID(item.page, item.id))?.visible;
                const visible = visibleBounds(page.image) && !translated && !request.skipped?.has(item.id);
                item.node.style.display = visible ? 'block' : 'none';
                position(item.node, item.area, pageRect(page));
            }
        };
        ensureStyles();
        document.body.append(root);
        addEventListener('keydown', event => {
            if (request.phase !== 'drawing' || capture !== request || !event.isTrusted) return;
            if (event.key === 'Escape') {
                event.stopPropagation();
                clearCapture();
            } else if (event.key === 'Enter' && !toolbar.root.contains(event.target) && request.items.length) {
                event.preventDefault();
                event.stopPropagation();
                submitManualSelection(request);
            }
        }, {signal: controller.signal, capture: true});
        observePages(request, request.update, controller);
        request.update();
    }

    function appendRegion(request, region, manual = false, order = 0) {
        const node = document.createElement('div');
        node.className = 'ym-reader-box ym-pop';
        node.dataset.manual = String(manual);
        node.dataset.n = String(request.items.length + 1);
        node.style.setProperty('--ym-i', String(order));
        node.addEventListener('animationend', event => {
            if (event.animationName === 'ym-stamp') node.classList.remove('ym-pop');
        });
        const item = {...region, node};
        request.items.push(item);
        request.root.append(node);
        return item;
    }

    function trackBoxDrag(event, request, node, onMove, onFinish, onCancel) {
        node.setPointerCapture(event.pointerId);
        const interaction = new AbortController();
        const options = {signal: interaction.signal, capture: true};
        const cancel = () => {
            interaction.abort();
            onCancel();
        };
        request.controller.signal.addEventListener('abort', cancel, options);
        addEventListener('blur', cancel, {signal: interaction.signal});
        addEventListener('pointercancel', input => {
            if (input.isTrusted && input.pointerId === event.pointerId) cancel();
        }, options);
        addEventListener('pointermove', input => {
            if (!input.isTrusted || input.pointerId !== event.pointerId) return;
            input.stopPropagation();
            onMove(input);
        }, options);
        addEventListener('pointerup', input => {
            if (!input.isTrusted || input.pointerId !== event.pointerId) return;
            input.stopPropagation();
            interaction.abort();
            onFinish(input);
        }, options);
    }

    const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

    function startDraw(event, request, page) {
        if (!event.isTrusted || !event.isPrimary || event.button !== 0 || request.phase !== 'drawing' ||
            request.replacementID) return;
        event.preventDefault();
        event.stopPropagation();
        const surface = request.surfaces[page].node;
        const selectedPage = request.pages[page];
        const point = input => {
            const rect = pageRect(selectedPage);
            const bounds = visibleBounds(selectedPage.image);
            if (!bounds) return null;
            const x = clamp(input.clientX, bounds.left, bounds.right);
            const y = clamp(input.clientY, bounds.top, bounds.bottom);
            return {
                x: clamp((x - rect.left) / rect.width, 0, 1),
                y: clamp((y - rect.top) / rect.height, 0, 1)
            };
        };
        const start = point(event);
        if (!start) return;
        const box = document.createElement('div');
        box.className = 'ym-reader-box';
        box.dataset.manual = 'true';
        request.root.append(box);
        const draw = input => {
            const end = point(input);
            if (!end) return null;
            const area = {
                x: Math.min(start.x, end.x), y: Math.min(start.y, end.y),
                width: Math.abs(start.x - end.x), height: Math.abs(start.y - end.y)
            };
            position(box, area, pageRect(selectedPage));
            return area;
        };
        trackBoxDrag(event, request, surface, draw, input => {
            const area = draw(input);
            const rect = pageRect(selectedPage);
            box.remove();
            if (!area || capture !== request || request.phase !== 'drawing' || !isReadingPage(request) ||
                area.width * rect.width < 8 || area.height * rect.height < 8) return;
            appendRegion(request, {id: String(request.items.length), page, area}, true);
            request.update();
            updateReaderButton();
        }, () => box.remove());
    }

    function enableBoxAdjustment(request, item) {
        const {node, page} = item;
        const selectedPage = request.pages[page];
        node.classList.add('ym-adjust-box');
        for (const corner of ['nw', 'ne', 'sw', 'se']) {
            const handle = document.createElement('span');
            handle.className = 'ym-box-handle';
            handle.dataset.corner = corner;
            handle.setAttribute('aria-hidden', 'true');
            node.append(handle);
        }
        const confirm = document.createElement('span');
        confirm.className = 'ym-box-confirm';
        confirm.setAttribute('role', 'button');
        confirm.tabIndex = 0;
        confirm.title = labels.submit;
        confirm.setAttribute('aria-label', labels.submit);
        const check = document.createElementNS(svgNS, 'svg');
        check.setAttribute('viewBox', '0 0 24 24');
        check.setAttribute('aria-hidden', 'true');
        const tick = document.createElementNS(svgNS, 'path');
        tick.setAttribute('d', 'M5 12.5l4.5 4.5L19 7.5');
        check.append(tick);
        confirm.append(check);
        node.append(confirm);
        const submit = event => {
            event.preventDefault();
            event.stopPropagation();
            if (event.isTrusted) submitManualSelection(request);
            updateReaderButton();
        };
        confirm.addEventListener('pointerdown', event => event.stopPropagation());
        confirm.addEventListener('click', submit);
        confirm.addEventListener('keydown', event => {
            if (event.key === 'Enter' || event.key === ' ') submit(event);
        });
        node.addEventListener('click', event => event.stopPropagation());
        node.addEventListener('pointerdown', event => {
            if (!event.isTrusted || !event.isPrimary || event.button !== 0 || capture !== request) return;
            event.preventDefault();
            event.stopPropagation();
            const corner = event.target.dataset.corner;
            const original = item.area;
            const initialRect = pageRect(selectedPage);
            const startX = (event.clientX - initialRect.left) / initialRect.width;
            const startY = (event.clientY - initialRect.top) / initialRect.height;
            const update = input => {
                const rect = pageRect(selectedPage);
                const dx = (input.clientX - rect.left) / rect.width - startX;
                const dy = (input.clientY - rect.top) / rect.height - startY;
                let {x, y, width, height} = original;
                if (corner) {
                    const right = x + width, bottom = y + height;
                    const minWidth = Math.min(width, 12 / rect.width);
                    const minHeight = Math.min(height, 12 / rect.height);
                    x = corner.endsWith('w') ? clamp(x + dx, 0, right - minWidth) : x;
                    y = corner.startsWith('n') ? clamp(y + dy, 0, bottom - minHeight) : y;
                    width = (corner.endsWith('e') ? clamp(right + dx, x + minWidth, 1) : right) - x;
                    height = (corner.startsWith('s') ? clamp(bottom + dy, y + minHeight, 1) : bottom) - y;
                } else {
                    x = clamp(x + dx, 0, 1 - width);
                    y = clamp(y + dy, 0, 1 - height);
                }
                item.area = {x, y, width, height};
                position(node, item.area, rect);
            };
            trackBoxDrag(event, request, event.target, update, update, () => {
                item.area = original;
                position(node, original, pageRect(selectedPage));
            });
        });
    }

    function presentLocated({token, emptyPages, regions}) {
        const request = requestFor(token);
        if (!request || request.phase !== 'scanning') return cancelledTokens.has(token) ? 'cancelled' : 'stale';
        for (const index of emptyPages) translatedSections.add(request.pages[index].section);
        request.phase = 'translating';
        request.progress = undefined;
        releasePageImages(request);
        if (request.pretranslation) {
            request.located = regions;
            updateReaderButton();
            return 'translating';
        }
        for (const region of regions) rememberRegion(capture, region);
        if (!capture.items.length) regions.forEach((region, order) => appendRegion(capture, region, false, order));
        capture.update();
        updateReaderButton();
        return 'translating';
    }

    function queueRegions(pages, readingPages, replacementID) {
        showBubbleActions();
        cancelledPendingManual = false;
        pendingClick = 'manual';
        clearCapture();
        capture = {route: scope.route, phase: 'queued', pages, readingPages, replacementID, manual: true};
        beginPreview(capture);
        pages.forEach((_, index) => appendRegion(capture, {id: String(index), page: index, area: unitArea}, true));
        capture.update();
        updateReaderButton();
    }

    // Drops the visible pages' translations and translates them again from the start: new boxes and new
    // wording, for a page whose boxes or translation came out wrong. Other pages keep theirs (and so do
    // the parts of a long strip off screen).
    function redoVisiblePages() {
        const {sections} = syncCachedTranslations();
        if (capture || pendingClick || !sections.length) return;
        for (const section of sections) {
            const span = section.area && section.owned ? {
                top: section.area.y + section.owned.y * section.area.height,
                bottom: section.area.y + (section.owned.y + section.owned.height) * section.area.height
            } : undefined;
            const kept = (pageRegions.get(section.key) ?? []).filter(region => {
                if (!span || !region.area) return false;
                const middle = region.area.y + region.area.height / 2;
                return middle < span.top || middle >= span.bottom;
            });
            if (kept.length) pageRegions.set(section.key, kept);
            else pageRegions.delete(section.key);
            originalPages.delete(section.key);
            for (const states of [translatedSections, reviewedSections, automaticallyAttempted, cancelledSections,
                pretranslationAttempted, pretranslationFailures]) {
                states.delete(section.section);
            }
        }
        fixingBubbles = false;
        clearLayer();
        syncCachedTranslations();
        pendingClick = 'begin';
        updateReaderButton();
    }

    function retryRegion(target) {
        if (capture || pendingClick || !sessionOpen || !onPage() || !target.hit || !attached(target.page)) return;
        const readingPages = currentReaderPages();
        const page = readingPages.find(page => page.image === target.page.image);
        if (!page) return;
        const region = target.bubble;
        const area = region.selection;
        const localArea = rect => ({
            x: Math.max(0, (rect.x - area.x) / area.width),
            y: Math.max(0, (rect.y - area.y) / area.height),
            width: rect.width / area.width,
            height: rect.height / area.height
        });
        queueRegions([{...page, area, replaces: region.id, retry: {
            area: localArea(region.area), masks: region.masks.map(localArea)
        }}], readingPages);
    }

    function showBubbleActions(target) {
        if (hovered === target) return;
        if (hovered) delete hovered.group.dataset.hover;
        hovered = target;
        if (hovered) hovered.group.dataset.hover = 'true';
    }

    function discardSkippedRegions(request, skipped) {
        if (!request?.token || !skipped?.size) return;
        for (const id of skipped) {
            const location = request.locations?.get(id);
            if (!location || location.saved.text || !location.saved.id.startsWith(`${request.token}:`)) continue;
            for (const page of request.pages) {
                const existing = pageRegions.get(page.key);
                if (!existing) continue;
                const kept = existing.filter(region => region !== location.saved);
                if (kept.length !== existing.length) {
                    if (kept.length) pageRegions.set(page.key, kept);
                    else pageRegions.delete(page.key);
                }
            }
            request.locations.delete(id);
        }
    }

    function progress({token, text, completed, total, activeRegions = [], finishedRegions = [], skippedRegions = [], overlay}) {
        const job = background?.token === token ? requestFor(token) : undefined;
        if (job) {
            if (overlay && job.phase === 'translating') job.results.push(overlay);
            job.progress = {text, completed, total};
            if (job.phase === 'translating' && job.located) {
                job.active = new Set(activeRegions);
                job.finished = new Set(finishedRegions);
                job.skipped = new Set(skippedRegions);
                job.pages.forEach((page, index) => {
                    if (job.committed?.has(index)) return;
                    const own = job.located.filter(region => region.page === index);
                    if (!own.length || !own.every(region => job.finished.has(region.id))) return;
                    savePretranslatedPage(job, index);
                    // The reader may already be on this page.
                    if (layer?.pages.some(shown => shown.key === page.key) ||
                        currentReaderPages().some(shown => shown.key === page.key)) {
                        clearLayer();
                        syncCachedTranslations();
                    }
                });
            }
            updateReaderButton();
            return 'ok';
        }
        if (background?.token === token) return cancelledTokens.has(token) ? 'cancelled' : 'stale';
        if (!matchesCapture(token)) {
            if (capture?.token === token) resetPage();
            return cancelledTokens.has(token) ? 'cancelled' : 'stale';
        }
        capture.progress = {text, completed, total};
        const active = new Set(activeRegions);
        const finished = new Set(finishedRegions);
        capture.skipped = new Set(skippedRegions);
        discardSkippedRegions(capture, capture.skipped);
        for (const {id, node} of capture.items) {
            node.dataset.state = active.has(id) ? 'active' : finished.has(id) ? 'done' : '';
        }
        if (overlay && capture.phase === 'translating') appendTranslation(capture, overlay);
        else if (capture.skipped.size) capture.update();
        updateReaderButton();
        return 'ok';
    }

    function revealTranslation(node) {
        node.classList.add('ym-in');
        node.addEventListener('animationend', () => node.classList.remove('ym-in'), {once: true});
    }

    function updateTranslationTarget(target) {
        const {area, box, group, masks, page, bubble, actions, viewButton} = target;
        const bounds = attached(page) && visibleBounds(page.image);
        const image = bounds && pageRect(page);
        const selection = bubble.selection ?? area;
        target.visible = false;
        target.hit = undefined;
//#if ios
        group.ymBubbleBounds = undefined;
//#endif
        if (!image) {
            group.style.display = 'none';
            return;
        }
        const left = Math.max(bounds.left, image.left + image.width * selection.x);
        const top = Math.max(bounds.top, image.top + image.height * selection.y);
        const right = Math.min(bounds.right, image.left + image.width * (selection.x + selection.width));
        const bottom = Math.min(bounds.bottom, image.top + image.height * (selection.y + selection.height));
        if (right <= left || bottom <= top) {
            group.style.display = 'none';
            return;
        }
        group.style.clipPath = `inset(${bounds.top}px ${innerWidth - bounds.right}px ${innerHeight - bounds.bottom}px ${bounds.left}px)`;
        group.style.display = 'block';
        if (actions) {
            const width = 56, height = 26;
            const actionLeft = clamp(right + 16 - width, bounds.left, bounds.right - width);
            const actionTop = clamp(top - 19, bounds.top, bounds.bottom - height);
            target.hit = {left: Math.min(left, actionLeft), top: Math.min(top, actionTop),
                right: Math.max(right, actionLeft + width), bottom: Math.max(bottom, actionTop + height),
                size: (right - left) * (bottom - top)};
            actions.style.left = `${actionLeft}px`;
            actions.style.top = `${actionTop}px`;
        }
        if (!box) return;
        position(box, area, image);
        for (const mask of masks) position(mask.node, mask.area, image);
        const pageWidth = image.width / (page.area?.width ?? 1);
        const preferredSize = Math.round(clamp(pageWidth * 0.033, 12, 23));
        target.fits = fit(box, image.width * area.width, image.height * area.height, preferredSize);
        target.visible = target.fits && !bubble.showOriginal;
        for (const mask of masks) mask.node.hidden = !target.visible;
        if (!target.visible) box.style.display = 'none';
        if (!target.fits && !actions) group.style.display = 'none';
        if (viewButton) {
            viewButton.hidden = !target.fits;
            if (!target.fits) return;
//#if ios
            // The touch shim needs the same hit area when the translation is hidden.
            group.ymBubbleBounds = {left, top, right, bottom};
            viewButton.toggleAttribute('data-show-original', Boolean(bubble.showOriginal));
//#endif
            const label = bubble.showOriginal ? labels.cached : labels.original;
//#if ios
            if (viewButton.getAttribute('aria-label') !== label) viewButton.setAttribute('aria-label', label);
            // Both labels share one grid cell, so edge clamping stays stable when the label changes.
            target.viewButtonWidth ??= viewButton.offsetWidth;
//#else
            if (viewButton.textContent !== label) {
                viewButton.textContent = label;
                // The wider label sets the clamping, so the button stays put when its label changes.
                target.viewButtonWidth = Math.max(target.viewButtonWidth ?? 0, viewButton.offsetWidth);
            }
//#endif
            const padding = Math.min(target.viewButtonWidth / 2, (bounds.right - bounds.left) / 2);
            const center = Math.min(bounds.right - padding, Math.max(bounds.left + padding, (left + right) / 2));
//#if ios
//#else
            // One spot for both labels: the middle of the balloon.
            const height = (top + bottom) / 2;
//#endif
            viewButton.style.left = `${center}px`;
//#if ios
            viewButton.style.top = `${(top + bottom) / 2}px`;
//#else
            viewButton.style.top = `${height}px`;
//#endif
        }
    }

    function translationLayer(pages, working = false) {
        fadingLayer?.remove();
        fadingLayer = undefined;
        const root = document.createElement('div');
        root.className = 'ym-reader-layer';
        Object.assign(root.style, {position: 'fixed', inset: 0, pointerEvents: 'none', zIndex: working ? 1002 : 1000});
        document.body.append(root);
        return {node: root, route: scope.route, pages, targets: new Map()};
    }

    function appendTranslation(request, bubble) {
        const page = request.pages[bubble.page];
        if (!page || !attached(page)) return;
        const saved = page.retry && request.locations?.get(bubble.id)?.saved;
        if (saved?.patch) {
            const inCrop = area => ({
                x: (area.x - page.area.x) / page.area.width, y: (area.y - page.area.y) / page.area.height,
                width: area.width / page.area.width, height: area.height / page.area.height
            });
            bubble = {
                ...bubble,
                patch: {...saved.patch, area: inCrop(saved.patch.area)},
                shape: saved.shape && {...saved.shape, area: inCrop(saved.shape.area)}
            };
        }
        request.output ??= translationLayer(request.pages, true);
        addTranslationTarget(request.output, page, bubble, true);
        request.update();
    }

    const translationTargetID = (pageIndex, regionID) => `${pageIndex}:${regionID}`;

    function addTranslationTarget(output, page, bubble, animate, showText = true) {
        const id = translationTargetID(output.pages.indexOf(page), bubble.id);
        if (output.targets.has(id)) return;
        const group = document.createElement('div');
        group.className = 'ym-reader-region';
        Object.assign(group.style, {position: 'absolute', inset: 0, zIndex: String(bubble.order ?? 0)});
        const hasText = showText && Boolean(bubble.text);
        // The lettering painted over with the page's own background keeps outlines, tails and art.
        const masks = !hasText ? [] : bubble.patch ? [(() => {
            const node = document.createElement('img');
            node.className = 'ym-mask ym-patch';
            node.alt = '';
            node.decoding = 'async';
            node.src = bubble.patch.src;
            if (animate) revealTranslation(node);
            Object.assign(node.style, {position: 'absolute', pointerEvents: 'none', userSelect: 'none'});
            group.append(node);
            return {node, area: bubble.patch.area};
        })()] : bubble.masks.map(area => {
            const node = document.createElement('div');
            node.className = 'ym-mask';
            if (animate) revealTranslation(node);
            Object.assign(node.style, {position: 'absolute', background: '#fff'});
            group.append(node);
            return {node, area};
        });
        const shape = bubble.patch ? bubble.shape : undefined;
        const target = {area: shape?.area ?? bubble.area, group, masks, page, bubble};
        if (hasText) target.box = translationText(bubble.text, shape?.rows, animate, group);
        if (!animate) {
            const actions = document.createElement('div');
            actions.className = 'ym-region-actions';
            const retry = createRegionButton('ym-region-action ym-region-retry', () => retryRegion(target));
            const edit = createRegionButton('ym-region-action ym-region-edit', () => startManualSelection(target));
            for (const [button, name] of [[retry, 'retry'], [edit, 'edit']]) {
                button.setAttribute('aria-label', labels[name]);
                button.title = labels[name];
                button.append(icon(name));
                actions.append(button);
            }
            group.append(actions);
            target.actions = actions;
            if (hasText) {
                target.viewButton = createRegionButton('ym-region-view', () => {
                    bubble.showOriginal = !bubble.showOriginal;
                    updateTranslationTarget(target);
                    showBubbleActions();
                });
//#if ios
                for (const text of [labels.original, labels.cached]) {
                    const label = document.createElement('span');
                    label.textContent = text;
                    target.viewButton.append(label);
                }
//#endif
                group.append(target.viewButton);
            }
        }
        output.node.append(group);
        output.targets.set(id, target);
        updateTranslationTarget(target);
    }

    function createRegionButton(className, activate) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = className;
        for (const type of ['pointerdown', 'pointerup', 'keydown', 'keyup']) {
            button.addEventListener(type, event => event.stopPropagation());
        }
        button.addEventListener('click', event => {
            if (!event.isTrusted) return;
            event.stopPropagation();
            interruptPretranslation();
            if (!capture && !pendingClick && sessionOpen && onPage()) activate();
        });
        return button;
    }

    function translationText(source, rows, animate, group) {
        const box = document.createElement('div');
        box.className = 'ym-text';
        if (animate) revealTranslation(box);
        const text = document.createElement('span');
        text.textContent = source;
        text.dir = 'auto';
        Object.assign(text.style, {
            display: 'block', width: '100%', fontFamily: 'system-ui, sans-serif', fontWeight: '600',
            lineHeight: '1.13', whiteSpace: 'pre-line', overflowWrap: 'anywhere', textAlign: 'center'
        });
        Object.assign(box.style, {
            position: 'absolute', display: 'grid', gridTemplateColumns: 'minmax(0, 1fr)',
            alignItems: 'center', overflow: 'hidden',
            boxSizing: 'border-box', color: '#171717'
        });
        box.append(text);
        group.append(box);
        box.ymSource = source;
        box.ymShape = rows;
        return box;
    }

    /// CJK characters one by one, other words with their trailing space.
    function textTokens(source) {
        return source.replace(/\s*\n\s*/g, ' ').match(/[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef\u3000-\u303f]|[^\s\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef\u3000-\u303f]+\s*|\s+/g) ?? [source];
    }

    /// Lays the translation out line by line inside a round balloon: each line gets the width the
    /// balloon has at its height.
    function fitShaped(box, width, height, preferredSize) {
        const rows = box.ymShape;
        const text = box.firstChild;
        const context = (fitShaped.context ??= document.createElement('canvas').getContext('2d'));
        const tokens = textTokens(box.ymSource);
        const family = getComputedStyle(text).fontFamily || 'system-ui, sans-serif';
        const closing = /^[，。！？、；：」』）】…,.!?;:]/;
        for (let size = Math.floor(Math.min(preferredSize, height * 0.5, width * 0.32)); size >= 7; size--) {
            context.font = `600 ${size}px ${family}`;
            const lineHeight = size * 1.13;
            const maxLines = Math.floor(height / lineHeight);
            for (let count = 1; count <= maxLines; count++) {
                const top = (height - count * lineHeight) / 2;
                const widths = Array.from({length: count}, (_, index) => {
                    const first = Math.max(0, Math.floor((top + index * lineHeight) / height * rows.length));
                    const last = Math.min(rows.length - 1, Math.floor((top + (index + 1) * lineHeight - 0.01) / height * rows.length));
                    let span = Infinity;
                    for (let band = first; band <= last; band++) span = Math.min(span, rows[band][1] - rows[band][0]);
                    return Math.max(0, span) * width;
                });
                const lines = [];
                let line = '';
                let at = 0;
                for (; at < tokens.length && lines.length < count; at++) {
                    const token = tokens[at];
                    const next = line + token;
                    // Closing punctuation never starts a line.
                    if (!line || context.measureText(next.trimEnd()).width <= widths[lines.length] ||
                        closing.test(token)) {
                        line = next;
                        if (context.measureText(line.trimEnd()).width > widths[lines.length] * 1.15) break;
                        continue;
                    }
                    lines.push(line.trim());
                    line = token.trimStart();
                }
                if (lines.length < count && line) lines.push(line.trim());
                const fits = at >= tokens.length && lines.length <= count &&
                    lines.every((value, index) => context.measureText(value).width <= widths[index] * 1.15);
                if (!fits) continue;
                text.textContent = lines.join('\n');
                Object.assign(text.style, {fontSize: `${size}px`, lineHeight: '1.13', whiteSpace: 'pre', overflowWrap: 'normal'});
                box.style.padding = '0px';
                return true;
            }
        }
        text.textContent = box.ymSource;
        Object.assign(text.style, {whiteSpace: 'pre-line', overflowWrap: 'anywhere'});
        return false;
    }

    function watchCachedTranslations() {
        if (!(autoTranslate || pageRegions.size || translatedSections.size || reviewedSections.size)) {
            cacheObserver?.abort();
            cacheObserver = undefined;
            return;
        }
        if (cacheObserver) return;
        cacheObserver = new AbortController();
        observePages(null, syncCachedTranslations, cacheObserver);
    }

    function layerMatchesPages(pages) {
        return current(layer) && layer.pages.length === pages.length &&
            layer.pages.every(page => attached(page) &&
                pages.some(currentPage => currentPage.image === page.image && currentPage.key === page.key));
    }

    function syncCachedTranslations(pages) {
        if (!onPage() || !sessionOpen) return {pages: [], sections: []};
        pages ??= currentReaderPages();
        const mapped = pages.filter(page => pageRegions.has(page.key));
        const successes = mapped.filter(page => pageRegions.get(page.key).some(region => region.text));
        const hasVisibleText = successes.some(page => !originalPages.has(page.key));
        const sections = pages.flatMap(visibleSections);
        canSupplement = sections.length > 0 && sections.every(page => reviewedSections.has(page.section));
        trackPageTurn(sections);
        const canTranslate = sections.some(page => shouldTranslateSection(page, false));
        readyMode = successes.length && !canTranslate ? (hasVisibleText ? 'restore' : 'cached') : 'locate';
        if (!mapped.length) {
            if (layer) clearLayer();
        } else if (layerMatchesPages(pages)) {
            for (const target of layer.targets.values()) updateTranslationTarget(target);
        } else {
            clearLayer();
            layer = translationLayer(pages);
            for (const page of mapped) {
                for (const bubble of pageRegions.get(page.key)) {
                    addTranslationTarget(layer, page, bubble, false, !originalPages.has(page.key));
                }
            }
        }
        updateReaderButton();
        return {pages, sections};
    }

    function fullImageArea(area, crop) {
        if (!crop) return area;
        return {x: crop.x + area.x * crop.width, y: crop.y + area.y * crop.height,
            width: area.width * crop.width, height: area.height * crop.height};
    }

    function overlapsRegion(a, b) {
        const width = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
        const height = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
        if (width <= 0 || height <= 0) return false;
        const overlap = width * height;
        const aSize = a.width * a.height, bSize = b.width * b.height;
        return overlap >= Math.min(aSize, bSize) * 0.75 && overlap >= Math.max(aSize, bSize) * 0.35;
    }

    function rememberRegion(request, region) {
        const page = request.pages[region.page];
        const selection = fullImageArea(region.area, page.area);
        const area = fullImageArea(region.layout ?? region.area, page.area);
        const existing = pageRegions.get(page.key) ?? [];
        request.locations ??= new Map();
        let previous;
        if (page.replaces) {
            previous = existing.find(saved => saved.id === page.replaces);
        } else if (!request.manual) {
            const claimed = new Set([...request.locations.values()].map(location => location.saved));
            previous = existing.find(saved => !claimed.has(saved) && overlapsRegion(saved.selection, selection));
        }
        const saved = previous ?? {
            id: `${request.token}:${region.id}`, selection, area,
            masks: (region.masks ?? [region.area]).map(mask => fullImageArea(mask, page.area))
        };
        request.locations.set(region.id, {saved, selection});
        if (!previous) {
            pageRegions.set(page.key, [...existing, saved]);
            request.changed = true;
        }
    }

    function completeTranslation(token) {
        if (background?.token === token) {
            const job = requestFor(token);
            if (!job || job.phase !== 'translating') return cancelledTokens.has(token) ? 'cancelled' : 'stale';
            job.pages.forEach((_, index) => savePretranslatedPage(job, index));
            recordPretranslation(job, false);
            const displayed = job.results.filter(bubble => job.locations?.has(bubble.id)).length;
            const shown = layer?.pages.some(page => job.pages.some(target => target.key === page.key)) ||
                currentReaderPages().some(page => job.pages.some(target => target.key === page.key));
            rememberFinishedCapture(job);
            clearBackground();
            if (displayed && shown) clearLayer();
            watchCachedTranslations();
            syncCachedTranslations();
            if (!displayed) return 'noFit';
            return displayed === job.results.length ? 'rendered' : 'renderedPartial';
        }
        if (!matchesCapture(token) || capture.phase !== 'translating') {
            return cancelledTokens.has(token) ? 'cancelled' : 'stale';
        }
        const targets = [...capture.output?.targets.values() ?? []];
        const rendered = targets.filter(target => target.fits !== false);
        const displayed = rendered.length;
        for (const {bubble, page} of rendered) {
            const location = capture.locations?.get(bubble.id);
            if (!location) continue;
            if (page.replaces) delete location.saved.showOriginal;
            Object.assign(location.saved, {
                selection: location.selection,
                area: fullImageArea(bubble.area, page.area),
                masks: bubble.masks.map(mask => fullImageArea(mask, page.area)),
                patch: bubble.patch && {src: bubble.patch.src, area: fullImageArea(bubble.patch.area, page.area)},
                shape: bubble.shape && {rows: bubble.shape.rows, area: fullImageArea(bubble.shape.area, page.area)},
                text: bubble.text,
                order: bubble.order
            });
            if (page.section) {
                translatedSections.add(page.section);
                reviewedSections.add(page.section);
            }
            originalPages.delete(page.key);
        }
        const changed = capture.changed || displayed > 0;
        rememberFinishedCapture(capture);
        clearCapture();
        if (changed) clearLayer();
        watchCachedTranslations();
        syncCachedTranslations();
        if (!displayed) return 'noFit';
        return displayed === targets.length ? 'rendered' : 'renderedPartial';
    }

    function status({text, transient, route}) {
        if (!onPage() || route !== scope.route) return;
        clearTimeout(noticeTimer);
        notice?.remove();
        notice = undefined;
        if (!text) return;
        ensureStyles();
        notice = document.createElement('div');
        notice.className = 'ym-reader-notice';
        notice.setAttribute('role', 'status');
        notice.textContent = text;
        applyThemeToNode(notice);
        document.body.append(notice);
        if (transient) {
            const shown = notice;
            noticeTimer = setTimeout(() => {
                shown.classList.add('ym-out');
                setTimeout(() => shown.remove(), 260);
            }, 5000);
        }
    }

    function finish(completion) {
        const token = typeof completion === 'string' ? completion : completion.token;
        if (background?.token === token) {
            if (!completion.cancelled) recordPretranslation(background, completion.pause);
            clearBackground();
            syncCachedTranslations();
        } else if (capture?.token === token) {
            const changed = capture.changed;
            rememberFinishedCapture(capture);
            clearCapture();
            if (changed) clearLayer();
            watchCachedTranslations();
            syncCachedTranslations();
        }
        updateReaderButton();
    }

    /// Saves one background page into the session cache, once.
    function savePretranslatedPage(request, index) {
        request.committed ??= new Set();
        if (request.committed.has(index)) return;
        request.committed.add(index);
        const page = request.pages[index];
        for (const region of request.located ?? []) {
            if (region.page === index && !request.skipped?.has(region.id)) rememberRegion(request, region);
        }
        for (const bubble of request.results) {
            if (bubble.page !== index) continue;
            const location = request.locations?.get(bubble.id);
            if (!location) continue;
            Object.assign(location.saved, {
                selection: location.selection,
                area: fullImageArea(bubble.area, page.area),
                masks: bubble.masks.map(mask => fullImageArea(mask, page.area)),
                patch: bubble.patch && {src: bubble.patch.src, area: fullImageArea(bubble.patch.area, page.area)},
                shape: bubble.shape && {rows: bubble.shape.rows, area: fullImageArea(bubble.shape.area, page.area)},
                text: bubble.text,
                order: bubble.order
            });
            if (page.section) {
                translatedSections.add(page.section);
                reviewedSections.add(page.section);
            }
            originalPages.delete(page.key);
        }
    }

    /// Visible pages the background did not finish are translated in the foreground again.
    function rearmVisiblePages() {
        if (!autoTranslate || !sessionOpen || !pageTurn) return;
        const sections = currentReaderPages().flatMap(visibleSections);
        if (sections.some(page => shouldTranslateSection(page, true))) {
            pageTurn.dispatched = false;
            pageTurn.readyAt = performance.now();
        }
    }

    /// Background pages without a translation are skipped for now and retried after the reader moves on.
    function recordPretranslation(request, failed) {
        // A page without a translation (a failed download, a rate limit, no readable text) is
        // retried after the reader moves on, and given up after a few tries.
        request.pages.forEach(page => {
            const section = page.section;
            if (translatedSections.has(section)) {
                pretranslationFailures.delete(section);
                return;
            }
            const count = (pretranslationFailures.get(section)?.count ?? 0) + 1;
            pretranslationFailures.set(section, {anchor: request.anchor, count});
            if (count >= pretranslationRetries) pretranslationAttempted.add(section);
        });
    }

    function rememberFinishedCapture(request) {
        if (!isReadingPage(request)) return;
        for (const {section} of request.pages) {
            if (!section) continue;
            if (request.phase === 'translating') reviewedSections.add(section);
            if (request.automatic && autoTranslate) automaticallyAttempted.add(section);
        }
    }

//#if mac
    /// Drops every translation kept for this chapter, the pages read ahead in the background too, and
    /// stops the background run: the manga's language was changed by hand, so each page is read again
    /// in that language when it is shown.
//#else
    // A new source language: every kept translation was read in the old one. Drop them all (pages
    // read ahead included) so the visible pages are translated again.
//#endif
    function forgetTranslations() {
        if (!onPage() || !sessionOpen || capture) return 'stale';
        clearBackground();
        for (const states of [pageRegions, translatedSections, reviewedSections, automaticallyAttempted,
            cancelledSections, pretranslationAttempted, pretranslationFailures, originalPages]) {
            states.clear();
        }
        clearLayer();
        syncCachedTranslations();
        return 'forgotten';
    }

    function suspendReader() {
        sessionOpen = false;
        clearBackground();
        cacheObserver?.abort();
        cacheObserver = undefined;
        resetPage();
    }

    function dispose() {
        fixingBubbles = false;
        clearTimeout(dockHideTimer);
        updateDockSnapHint('none');
        lifecycle.abort();
        suspendReader();
        pageRegions.clear();
        translatedSections.clear();
        reviewedSections.clear();
        automaticallyAttempted.clear();
        cancelledSections.clear();
        cancelledTokens.clear();
        cancelledPendingManual = false;
        pretranslationAttempted.clear();
        pretranslationFailures.clear();
        originalPages.clear();
        toolbar?.root.remove();
        if (stylesheet) {
            document.adoptedStyleSheets = document.adoptedStyleSheets.filter(sheet => sheet !== stylesheet);
        }
        if (window.__ymMangaDex === bridge) delete window.__ymMangaDex;
    }

    const bridge = {
        document: scope, styleID, readerActionV5: readerAction, showReader, begin, pages, chunk,
        presentLocated, progress, completeTranslation, captureState, pretranslationActive, setMangaDexPages,
        status, finish, suspendReader, dispose, showModelMenu, takeModelChoice, setTheme, forgetTranslations,
        autoTurnState: () => autoTranslate
    };
    window.__ymMangaDex = bridge;
    return 'ready';
//#if windows
});
//#else
})
//#endif
