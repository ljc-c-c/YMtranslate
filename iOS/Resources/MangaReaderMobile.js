// iPhone additions to the reader toolbar drawn by MangaDexReader.js (shared with the Mac app):
// - Folded: a compact floating capsule that can be freely dragged anywhere on screen and snapped
//   to the left or right screen edge to auto-hide into a slim unobtrusive side tab.
// - First appearance plays a subtle animated nudge + tooltip so the user immediately discovers
//   dragging and edge-docking.
// - Open: a warm frosted card across the bottom; the ✕ in its corner (or scrolling) folds it away.
(() => {
    // Every phone style hangs off html.ym-ios. Many sites rewrite <html class> (theme switches) or
    // rebuild <head>; losing either brought back the desktop dock, which drags and auto-hides under a
    // finger. Put both back whenever they go.
    const ensurePhoneStyles = () => {
        const html = document.documentElement;
        if (!html) return;
        if (!html.classList.contains('ym-ios')) html.classList.add('ym-ios');
        if (!document.getElementById('ym-ios-style')) {
            const style = document.createElement('style');
            style.id = 'ym-ios-style';
            style.textContent = __YM_MOBILE_CSS__;
            (document.head || html).append(style);
        }
    };
    ensurePhoneStyles();
    if (window.__ymMobileDock) return;
    window.__ymMobileDock = true;
    new MutationObserver(ensurePhoneStyles).observe(document.documentElement, {attributes: true, attributeFilter: ['class']});

    const posStorageKey = 'ym_ios_capsule_pos_v1';
    const hintSeenKey = 'ym_ios_drag_hint_seen_v1';
    const isZh = (navigator.language || '').toLowerCase().startsWith('zh');
    const copy = {
        fold: isZh ? '收起' : 'Fold',
        dragHint: isZh ? '可拖动 · 贴边自动隐藏' : 'Drag to move · Dock at edge',
        snapHint: isZh ? '松手贴边隐藏' : 'Release to hide at edge',
    };

    let timer;
    let openedAt = 0;
    let hintTimer;
    let dragHintEl;
    let snapHintEl;
    let edgeGuideEl;
    let hintShownThisSession = false;

    const haptic = type => {
        window.webkit?.messageHandlers?.ymApp?.postMessage({haptic: type});
    };

    const svg = path => {
        const ns = 'http://www.w3.org/2000/svg';
        const node = document.createElementNS(ns, 'svg');
        node.setAttribute('viewBox', '0 0 24 24');
        node.setAttribute('aria-hidden', 'true');
        const line = document.createElementNS(ns, 'path');
        line.setAttribute('d', path);
        node.append(line);
        return node;
    };

    const busy = root => root.dataset.phase === 'drawing' ||
        [...document.querySelectorAll('.ym-model-menu')].some(menu => menu.isConnected && !menu.hidden);

    function safeBottomPx() {
        const raw = getComputedStyle(document.documentElement).getPropertyValue('--ym-safe-bottom');
        const parsed = parseFloat(raw);
        return Number.isFinite(parsed) ? parsed : 0;
    }

    function readSavedPos() {
        try {
            const raw = localStorage.getItem(posStorageKey);
            if (!raw) return null;
            const parsed = JSON.parse(raw);
            if (parsed && typeof parsed === 'object') return parsed;
        } catch {}
        return null;
    }

    function writeSavedPos(pos) {
        try { localStorage.setItem(posStorageKey, JSON.stringify(pos)); } catch {}
    }

    function markHintLearned() {
        hintShownThisSession = true;
        try { localStorage.setItem(hintSeenKey, '1'); } catch {}
        hideDragHint();
    }

    function clampY(y, height) {
        const minY = 56;
        const maxY = Math.max(minY, window.innerHeight - safeBottomPx() - height - 16);
        return Math.min(maxY, Math.max(minY, y));
    }

    function clampX(x, width) {
        const margin = 10;
        const maxX = Math.max(margin, window.innerWidth - width - margin);
        return Math.min(maxX, Math.max(margin, x));
    }

    function applyCapsulePosition(root) {
        if (root.dataset.ymCollapsed !== 'true') {
            root.style.removeProperty('--ym-pill-x');
            root.style.removeProperty('--ym-pill-y');
            return;
        }
        const saved = readSavedPos();
        const rect = root.getBoundingClientRect();
        const width = rect.width || 112;
        const height = rect.height || 46;
        const docked = saved?.docked === 'left' || saved?.docked === 'right' ? saved.docked : '';

        if (docked) {
            root.dataset.ymDocked = docked;
        } else {
            delete root.dataset.ymDocked;
        }

        const defaultY = window.innerHeight - safeBottomPx() - height - 18;
        const y = typeof saved?.yRatio === 'number'
            ? clampY(saved.yRatio * window.innerHeight, height)
            : clampY(defaultY, height);
        const x = typeof saved?.x === 'number'
            ? clampX(saved.x, width)
            : clampX(window.innerWidth - width - 12, width);

        root.style.setProperty('--ym-pill-y', `${Math.round(y)}px`);
        if (!docked) {
            root.style.setProperty('--ym-pill-x', `${Math.round(x)}px`);
        } else {
            root.style.removeProperty('--ym-pill-x');
        }
    }

    function ensureOverlayHelpers() {
        if (!edgeGuideEl || !edgeGuideEl.isConnected) {
            edgeGuideEl = document.createElement('div');
            edgeGuideEl.id = 'ym-ios-edge-guide';
            edgeGuideEl.hidden = true;
            document.documentElement.append(edgeGuideEl);
        }
        if (!snapHintEl || !snapHintEl.isConnected) {
            snapHintEl = document.createElement('div');
            snapHintEl.id = 'ym-ios-snap-hint';
            snapHintEl.hidden = true;
            snapHintEl.textContent = copy.snapHint;
            document.documentElement.append(snapHintEl);
        }
    }

    function setSnapPreview(side, yCenter) {
        ensureOverlayHelpers();
        if (!side) {
            edgeGuideEl.hidden = true;
            delete edgeGuideEl.dataset.side;
            snapHintEl.hidden = true;
            return;
        }
        edgeGuideEl.dataset.side = side;
        edgeGuideEl.style.top = `${Math.round(clampY(yCenter - 44, 88))}px`;
        edgeGuideEl.hidden = false;

        snapHintEl.style.top = `${Math.round(Math.max(54, yCenter - 58))}px`;
        snapHintEl.dataset.side = side;
        snapHintEl.hidden = false;
    }

    function hideDragHint() {
        clearTimeout(hintTimer);
        if (dragHintEl) {
            dragHintEl.classList.add('ym-out');
            const node = dragHintEl;
            setTimeout(() => node.remove(), 220);
            dragHintEl = undefined;
        }
        const root = document.getElementById('ym-reader-tools');
        if (root) delete root.dataset.ymNudge;
    }

    function maybeShowOnboardingHint(root) {
        if (hintShownThisSession || root.dataset.ymCollapsed !== 'true' || root.dataset.ymDocked) return;
        try {
            if (localStorage.getItem(hintSeenKey) === '1') return;
        } catch {}
        hintShownThisSession = true;
        clearTimeout(hintTimer);
        hintTimer = setTimeout(() => {
            if (!root.isConnected || root.dataset.ymCollapsed !== 'true' || root.dataset.ymDocked) return;
            const rect = root.getBoundingClientRect();
            const tip = document.createElement('div');
            tip.id = 'ym-ios-drag-hint';
            tip.append(svg('M5 12h14M13 6l6 6-6 6'));
            const text = document.createElement('span');
            text.textContent = copy.dragHint;
            tip.append(text);
            document.documentElement.append(tip);
            dragHintEl = tip;

            const top = Math.max(52, rect.top - 42);
            tip.style.top = `${Math.round(top)}px`;
            root.dataset.ymNudge = 'true';

            hintTimer = setTimeout(() => hideDragHint(), 4400);
        }, 650);
    }

    function setCollapsed(root, collapsed) {
        clearTimeout(timer);
        hideDragHint();
        root.dataset.ymCollapsed = collapsed ? 'true' : 'false';
        const toggle = root.querySelector('.ym-ios-toggle');
        if (toggle) {
            toggle.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
            toggle.setAttribute('aria-label', collapsed ? 'YMtranslate' : copy.fold);
        }
        window.webkit?.messageHandlers?.ymApp?.postMessage({dock: collapsed ? 'collapsed' : 'expanded'});
        if (collapsed) {
            requestAnimationFrame(() => {
                if (!root.isConnected || root.dataset.ymCollapsed !== 'true') return;
                applyCapsulePosition(root);
                maybeShowOnboardingHint(root);
            });
        } else {
            delete root.dataset.ymDocked;
            root.style.removeProperty('--ym-pill-x');
            root.style.removeProperty('--ym-pill-y');
            openedAt = Date.now();
        }
    }

    function updateBadge(root) {
        const badge = root.querySelector('.ym-ios-badge');
        const dot = root.querySelector('.ym-ios-dock-dot');
        if (!badge) return;
        const detail = root.querySelector('.ym-detail');
        const working = detail && !detail.hidden && root.dataset.phase === 'working';
        const count = working ? root.querySelector('.ym-count')?.textContent?.trim() : '';
        const ahead = root.querySelector('.ym-ahead');
        const aheadCount = ahead && !ahead.hidden ? root.querySelector('.ym-ahead-count')?.textContent?.trim() : '';
        const text = count || aheadCount || '';
        if (badge.textContent !== text) badge.textContent = text;
        if (badge.hidden !== !text) badge.hidden = !text;
        // Writing hidden can enqueue a mutation even when its value is already true.
        const dotHidden = !(working || text);
        if (dot && dot.hidden !== dotHidden) dot.hidden = dotHidden;
    }

    function installDrag(root, signal) {
        let state = null;
        let swallowClickUntil = 0;
        const snapMargin = 34;

        root.addEventListener('click', event => {
            if (performance.now() < swallowClickUntil) {
                event.preventDefault();
                event.stopImmediatePropagation();
            }
        }, true);

        root.addEventListener('pointerdown', event => {
            if (root.dataset.ymCollapsed !== 'true') return;
            if (event.button && event.button !== 0) return;
            hideDragHint();
            const rect = root.getBoundingClientRect();
            state = {
                pointerId: event.pointerId,
                startX: event.clientX,
                startY: event.clientY,
                originX: rect.left,
                originY: rect.top,
                width: rect.width,
                height: rect.height,
                wasDocked: root.dataset.ymDocked || '',
                dragging: false,
                snap: '',
                lastX: rect.left,
                lastY: rect.top,
            };
        }, true);

        window.addEventListener('pointermove', event => {
            if (!state || event.pointerId !== state.pointerId) return;
            const dx = event.clientX - state.startX;
            const dy = event.clientY - state.startY;
            if (!state.dragging) {
                if (Math.hypot(dx, dy) < 7) return;
                state.dragging = true;
                markHintLearned();
                root.dataset.ymDragging = 'true';
                try { root.setPointerCapture(event.pointerId); } catch {}
                if (state.wasDocked) {
                    // Pulling inward undocks smoothly; moving along the edge slides vertically.
                    const pulledInward = (state.wasDocked === 'right' && dx < -18) ||
                        (state.wasDocked === 'left' && dx > 18);
                    if (pulledInward) {
                        delete root.dataset.ymDocked;
                        const freshRect = root.getBoundingClientRect();
                        state.width = freshRect.width || 112;
                        state.height = freshRect.height || 46;
                        state.originX = state.wasDocked === 'right'
                            ? window.innerWidth - state.width - 8
                            : 8;
                        state.wasDocked = '';
                    }
                }
            }
            event.preventDefault();
            event.stopPropagation();

            const nextY = clampY(state.originY + dy, state.height);
            state.lastY = nextY;
            root.style.setProperty('--ym-pill-y', `${Math.round(nextY)}px`);

            if (state.wasDocked) {
                // Still sliding along the docked edge; check if user pulls inward now.
                const pulledInward = (state.wasDocked === 'right' && dx < -26) ||
                    (state.wasDocked === 'left' && dx > 26);
                if (pulledInward) {
                    delete root.dataset.ymDocked;
                    const freshRect = root.getBoundingClientRect();
                    state.width = freshRect.width || 112;
                    state.height = freshRect.height || 46;
                    state.originX = state.wasDocked === 'right'
                        ? window.innerWidth - state.width - 12
                        : 12;
                    state.startX = event.clientX;
                    state.wasDocked = '';
                    haptic('light');
                }
                return;
            }

            const rawX = state.originX + dx;
            const clampedX = Math.min(window.innerWidth - state.width + 24, Math.max(-24, rawX));
            state.lastX = clampedX;
            root.style.setProperty('--ym-pill-x', `${Math.round(clampedX)}px`);

            let nextSnap = '';
            if (clampedX < snapMargin) nextSnap = 'left';
            else if (window.innerWidth - (clampedX + state.width) < snapMargin) nextSnap = 'right';

            if (nextSnap !== state.snap) {
                state.snap = nextSnap;
                if (nextSnap) {
                    root.dataset.ymSnapPreview = nextSnap;
                    haptic('selection');
                } else {
                    delete root.dataset.ymSnapPreview;
                }
            }
            setSnapPreview(nextSnap, nextY + state.height / 2);
        }, {capture: true, passive: false, signal});

        const finish = event => {
            if (!state || (event.pointerId !== undefined && event.pointerId !== state.pointerId)) return;
            const current = state;
            state = null;
            setSnapPreview('', 0);
            delete root.dataset.ymDragging;
            delete root.dataset.ymSnapPreview;
            try { root.releasePointerCapture(current.pointerId); } catch {}

            if (!current.dragging) return;
            swallowClickUntil = performance.now() + 400;

            if (current.wasDocked) {
                const yRatio = current.lastY / Math.max(1, window.innerHeight);
                writeSavedPos({yRatio, docked: current.wasDocked});
                return;
            }

            const yRatio = current.lastY / Math.max(1, window.innerHeight);
            if (current.snap) {
                root.dataset.ymDocked = current.snap;
                root.style.removeProperty('--ym-pill-x');
                haptic('light');
                writeSavedPos({yRatio, docked: current.snap});
            } else {
                const finalX = clampX(current.lastX, current.width);
                root.style.setProperty('--ym-pill-x', `${Math.round(finalX)}px`);
                delete root.dataset.ymDocked;
                writeSavedPos({x: finalX, yRatio, docked: ''});
            }
        };

        window.addEventListener('pointerup', finish, {capture: true, signal});
        window.addEventListener('pointercancel', finish, {capture: true, signal});
    }

    function enhance(root, signal) {
        root.dataset.ymEnhanced = 'true';

        // Sleek edge tab shown when docked to the left or right edge.
        const dockHandle = document.createElement('button');
        dockHandle.type = 'button';
        dockHandle.className = 'ym-ios-dock-handle';
        dockHandle.setAttribute('aria-label', 'YMtranslate');
        dockHandle.append(svg('M15 6l-6 6 6 6'));
        const dockDot = document.createElement('span');
        dockDot.className = 'ym-ios-dock-dot';
        dockDot.hidden = true;
        dockHandle.append(dockDot);
        dockHandle.addEventListener('click', event => {
            event.stopPropagation();
            if (!root.dataset.ymDocked) return;
            const side = root.dataset.ymDocked;
            delete root.dataset.ymDocked;
            const saved = readSavedPos();
            const yRatio = typeof saved?.yRatio === 'number' ? saved.yRatio : 0.78;
            const width = 112;
            const x = side === 'left' ? 12 : Math.max(12, window.innerWidth - width - 12);
            writeSavedPos({x, yRatio, docked: ''});
            haptic('light');
            applyCapsulePosition(root);
        });
        root.prepend(dockHandle);

        const toggle = document.createElement('button');
        toggle.type = 'button';
        toggle.className = 'ym-ios-toggle';
        toggle.setAttribute('aria-label', 'YMtranslate');
        // Folded: a chevron to open the card. Open: an ✕ in the corner to fold it again (it used to be a
        // grabber bar, which read as something to drag).
        const openIcon = svg('M6 15l6-6 6 6');
        openIcon.classList.add('ym-ios-open-icon');
        const foldIcon = svg('M7 7l10 10M17 7L7 17');
        foldIcon.classList.add('ym-ios-fold-icon');
        toggle.append(openIcon, foldIcon);
        const badge = document.createElement('span');
        badge.className = 'ym-ios-badge';
        badge.hidden = true;
        toggle.append(badge);
        toggle.addEventListener('click', event => {
            event.stopPropagation();
            setCollapsed(root, root.dataset.ymCollapsed !== 'true');
        });
        toggle.addEventListener('pointerdown', event => event.stopPropagation());
        root.prepend(toggle);

        installDrag(root, signal);

        const badgeObserver = new MutationObserver(() => updateBadge(root));
        badgeObserver.observe(root, {
            subtree: true, childList: true, characterData: true, attributes: true,
            attributeFilter: ['hidden', 'data-phase']
        });
        signal.addEventListener('abort', () => badgeObserver.disconnect(), {once: true});
        setCollapsed(root, true);
        updateBadge(root);
    }

    let activeToolbar = null;
    let toolbarLifecycle;
    let findScheduled = false;
    const find = () => {
        findScheduled = false;
        ensurePhoneStyles();
        const root = document.getElementById('ym-reader-tools');
        if (root === activeToolbar) return;
        if (toolbarLifecycle) {
            toolbarLifecycle.abort();
            toolbarLifecycle = undefined;
            clearTimeout(timer);
            hideDragHint();
            setSnapPreview('', 0);
        }
        activeToolbar = root;
        if (root) {
            toolbarLifecycle = new AbortController();
            enhance(root, toolbarLifecycle.signal);
        } else {
            window.webkit?.messageHandlers?.ymApp?.postMessage({dock: 'collapsed'});
        }
    };
    const scheduleFind = () => {
        if (findScheduled) return;
        findScheduled = true;
        requestAnimationFrame(find);
    };
    const observeRoot = () => {
        const target = document.body || document.documentElement;
        if (!target) return;
        // #ym-reader-tools is always mounted directly under document.body; avoiding subtree:true
        // eliminates thousands of redundant callbacks on heavy SPA manga sites.
        new MutationObserver(scheduleFind).observe(target, {childList: true, subtree: false});
        find();
    };
    if (document.body) {
        observeRoot();
    } else {
        document.addEventListener('DOMContentLoaded', observeRoot, {once: true});
    }

    addEventListener('resize', () => {
        const root = document.getElementById('ym-reader-tools');
        if (root && root.dataset.ymCollapsed === 'true') applyCapsulePosition(root);
    }, {passive: true});

    // Reading on: fold the open bar away once the page scrolls.
    addEventListener('scroll', () => {
        const root = document.getElementById('ym-reader-tools');
        if (!root || root.dataset.ymCollapsed !== 'false' || busy(root)) return;
        if (Date.now() - openedAt > 800) setCollapsed(root, true);
    }, {passive: true, capture: true});
})();
