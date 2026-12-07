// iPhone / iPad touch handling for the reader script, run in the page before the site's own code.
//
// 1. Page turns: MangaDexReader.js follows same-reader route changes with Chrome's Navigation API,
//    which WebKit on iOS 18 lacks. Without it a page turn looked like leaving the reader, and the
//    app reinstalled the reader and lost the pages translated ahead. `window.__ymNavigation`
//    sends the same `currententrychange` event from history changes.
// 2. Taps on the reader's own controls no longer reach the site, which turns the page on a tap.
// 3. A tap on a translated bubble shows its buttons. The first tap away dismisses them without
//    turning the page. A long press still opens the app's browser bar.
(() => {
    if (window.__ymTouch) return;
    window.__ymTouch = true;

    // ---- 1. Route changes ----
    if (!('navigation' in window) && !window.__ymNavigation) {
        const navigation = new EventTarget();
        window.__ymNavigation = navigation;
        let last = location.href;
        const changed = () => {
            if (location.href === last) return;
            last = location.href;
            navigation.dispatchEvent(new Event('currententrychange'));
        };
        for (const name of ['pushState', 'replaceState']) {
            const original = history[name];
            history[name] = function (...args) {
                const result = original.apply(this, args);
                changed();
                return result;
            };
        }
        addEventListener('popstate', changed);
        addEventListener('hashchange', changed);
    }

    // ---- 2. Keep the site away from our controls ----
    const ours = '#ym-reader-tools, .ym-model-menu, .ym-reader-notice, .ym-region-actions, .ym-region-action, .ym-region-view';
    const isOurs = target => target instanceof Element && !!target.closest(ours);
    for (const type of ['touchstart', 'touchmove', 'touchend', 'mousedown', 'mouseup']) {
        addEventListener(type, event => {
            if (isOurs(event.target)) event.stopImmediatePropagation();
        }, {capture: true, passive: true});
    }

    // ---- 3. Long press & bubble tap ----
    const holdTime = 300;
    let press;
    let swallowUntil = 0;
    let pressedTimer;

    const clearPressed = () => {
        clearTimeout(pressedTimer);
        for (const node of document.querySelectorAll('.ym-reader-region[data-ym-pressed], .ym-reader-region[data-hover]')) {
            delete node.dataset.ymPressed;
            delete node.dataset.hover;
        }
    };

    const regionAt = (x, y) => {
        const slop = 8;
        let best;
        let bestArea = Infinity;
        for (const group of document.querySelectorAll('.ym-reader-region')) {
            const rect = group.ymBubbleBounds;
            if (!rect || x < rect.left - slop || x > rect.right + slop || y < rect.top - slop || y > rect.bottom + slop) {
                continue;
            }
            const area = (rect.right - rect.left) * (rect.bottom - rect.top);
            if (area < bestArea) { best = group; bestArea = area; }
        }
        return best;
    };

    const showButtons = region => {
        clearPressed();
        region.dataset.ymPressed = 'true';
        region.dataset.hover = 'true';
        pressedTimer = setTimeout(clearPressed, 6000);
    };

    // What the end of a touch means, decided once for both its pointerup and its touchend:
    // 'consume' keeps it from the site (no page turn), 'pass' lets the site have it.
    const decide = () => {
        if (!press) return 'pass';
        if (press.decision) return press.decision;
        clearTimeout(press.timer);
        let decision = 'pass';
        if (press.fired) {
            // A long press: the app shows its browser bar.
            decision = 'consume';
        } else if (!press.moved) {
            const shown = document.querySelector('.ym-reader-region[data-ym-pressed]');
            if (press.region) {
                // A tap on a translated bubble shows (or hides) its buttons.
                if (press.region === shown) clearPressed();
                else showButtons(press.region);
                decision = 'consume';
            } else if (shown) {
                clearPressed();
                decision = 'consume';
            }
        }
        press.decision = decision;
        if (decision === 'consume') swallowUntil = performance.now() + 700;
        return decision;
    };

    addEventListener('touchstart', event => {
        if (isOurs(event.target)) return;
        clearTimeout(press?.timer);
        press = undefined;
        swallowUntil = 0;
        if (event.touches.length !== 1) return;
        const touch = event.touches[0];
        press = {
            x: touch.clientX, y: touch.clientY, fired: false, moved: false,
            region: regionAt(touch.clientX, touch.clientY),
        };
        press.timer = setTimeout(() => {
            if (press && !press.moved) press.fired = true;
        }, holdTime);
    }, {capture: true, passive: true});

    addEventListener('touchmove', event => {
        if (!press || press.moved) return;
        const touch = event.touches[0];
        if (!touch || Math.hypot(touch.clientX - press.x, touch.clientY - press.y) > 10) {
            press.moved = true;
            clearTimeout(press.timer);
        }
    }, {capture: true, passive: true});

    addEventListener('touchcancel', () => {
        clearTimeout(press?.timer);
        press = undefined;
    }, {capture: true});

    // WebKit sends pointer events alongside touch events; whichever end comes first decides.
    addEventListener('pointerup', event => {
        if (event.pointerType !== 'touch' || isOurs(event.target)) return;
        if (decide() === 'consume') event.stopImmediatePropagation();
    }, {capture: true});

    addEventListener('touchend', event => {
        if (isOurs(event.target)) return;
        if (decide() === 'consume') {
            // No click either, so the site does not turn the page.
            if (event.cancelable) event.preventDefault();
            event.stopImmediatePropagation();
        }
    }, {capture: true});

    for (const type of ['mousedown', 'mouseup', 'click']) {
        addEventListener(type, event => {
            if (performance.now() < swallowUntil && !isOurs(event.target)) {
                event.preventDefault();
                event.stopImmediatePropagation();
            }
        }, {capture: true});
    }
})();
