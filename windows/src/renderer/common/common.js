// Shared helpers for every window: strings, theme, glyph tiles, springs, popup menus.
/* global YMI18n, YMLanguages */
(function () {
  const ym = window.ym;
  const state = { info: null, settings: {}, theme: {} };

  // ---------------------------------------------------------------- springs
  // SwiftUI .spring(response:dampingFraction:) sampled into a CSS linear() easing.
  function springEasing(response, damping) {
    const w0 = (2 * Math.PI) / response;
    const zeta = Math.min(damping, 0.999);
    const wd = w0 * Math.sqrt(1 - zeta * zeta);
    const x = (time) => 1 - Math.exp(-zeta * w0 * time) * (Math.cos(wd * time) + ((zeta * w0) / wd) * Math.sin(wd * time));
    let duration = 0;
    for (let tt = 0; tt < 4; tt += 0.01) {
      if (Math.exp(-zeta * w0 * tt) < 0.002) { duration = tt; break; }
    }
    duration = duration || 1.2;
    const steps = 40;
    const pts = [];
    for (let i = 0; i <= steps; i += 1) pts.push(+x((duration * i) / steps).toFixed(4));
    pts[steps] = 1;
    return { easing: `linear(${pts.join(', ')})`, duration: Math.round(duration * 1000) };
  }
  const supportsLinear = CSS.supports('transition-timing-function', 'linear(0, 1)');
  const SPRING = {
    spring: springEasing(0.34, 0.76),
    bounce: springEasing(0.26, 0.5),
    header: springEasing(0.45, 0.58),
    entrance: springEasing(0.42, 0.84),
    empty: springEasing(0.5, 0.55),
  };
  function spring(name) {
    const s = SPRING[name];
    return supportsLinear ? s : { easing: 'cubic-bezier(0.2, 0.9, 0.3, 1.2)', duration: Math.min(s.duration, 500) };
  }
  for (const [k, v] of Object.entries(SPRING)) {
    document.documentElement.style.setProperty(`--spring-${k}`, supportsLinear ? v.easing : 'cubic-bezier(0.2, 0.9, 0.3, 1.2)');
    document.documentElement.style.setProperty(`--spring-${k}-ms`, `${v.duration}ms`);
  }
  document.documentElement.style.setProperty('--spring-menu', supportsLinear ? springEasing(0.24, 0.72).easing : 'cubic-bezier(0.2, 0.9, 0.3, 1.15)');

  function animate(el, keyframes, name = 'spring', extra = {}) {
    const s = spring(name);
    return el.animate(keyframes, { duration: s.duration, easing: s.easing, fill: 'both', ...extra });
  }

  // ---------------------------------------------------------------- strings & theme
  const t = (...a) => YMI18n.t(...a);

  function applyTheme(theme) {
    state.theme = theme;
    const root = document.documentElement;
    root.classList.toggle('dark', Boolean(theme.dark));
    root.classList.toggle('manga', theme.theme === 'mangaInk');
    root.classList.toggle('system-glass', Boolean(theme.systemGlass));
    root.style.setProperty('--font-scale', theme.fontScale || 1);
    root.lang = theme.uiLanguage === 'en' ? 'en' : 'zh-CN';
    if (theme.uiLanguage) YMI18n.setLanguage(theme.uiLanguage);
  }

  async function init() {
    const info = await ym.invoke('app:info');
    state.info = info;
    state.settings = info.settings;
    YMI18n.setStrings(info.strings);
    applyTheme(info.theme);
    ym.on('theme:changed', (th) => { applyTheme(th); document.dispatchEvent(new CustomEvent('ym-theme', { detail: th })); });
    ym.on('settings:changed', ({ key, value }) => { state.settings[key] = value; document.dispatchEvent(new CustomEvent('ym-setting', { detail: { key, value } })); });
    return info;
  }

  async function setSetting(key, value) {
    state.settings[key] = value;
    await ym.invoke('settings:set', key, value);
  }

  // ---------------------------------------------------------------- DOM helpers
  function h(tag, attrs = {}, ...children) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v == null || v === false) continue;
      if (k === 'class') el.className = v;
      else if (k === 'style' && typeof v === 'object') { for (const [sk, sv] of Object.entries(v)) { if (sk.startsWith('--')) el.style.setProperty(sk, sv); else el.style[sk] = sv; } }
      else if (k.startsWith('on') && typeof v === 'function') el.addEventListener(k.slice(2).toLowerCase(), v);
      else if (k === 'html') el.innerHTML = v;
      else if (k === 'text') el.textContent = v;
      else el.setAttribute(k, v === true ? '' : v);
    }
    for (const c of children.flat(Infinity)) {
      if (c == null || c === false) continue;
      el.append(c instanceof Node ? c : document.createTextNode(String(c)));
    }
    return el;
  }

  const ASSETS = '../../../assets';
  function glyph(name, cls = '') {
    const el = h('span', { class: `glyph ${cls}` });
    el.style.setProperty('--g', `url("${ASSETS}/glyph/sg-${name}.svg")`);
    return el;
  }

  const TINTS = {
    blue: ['#46B0FF', '#0A74F0'], purple: ['#A684FF', '#6B3FE4'], amber: ['#FFC64F', '#EE9408'], peach: ['#FFB47C', '#EE7A36'],
    pink: ['#FF95AE', '#EA5681'], teal: ['#45D6C4', '#0E9F90'], green: ['#66D67C', '#25A346'], cocoa: ['#B98970', '#7A4A33'],
    slate: ['#9DA7B8', '#636D81'], red: ['#FF857A', '#E4433C'], cyan: ['#55CCF4', '#1492C8'], indigo: ['#8791FF', '#4B53DD'],
  };

  // Gradient tile holding a glyph; goes gray when inactive and pops when it becomes active.
  function tile(name, tint = 'blue', size = 30, active = true) {
    const [a, b] = TINTS[tint] || TINTS.blue;
    const el = h('span', { class: `tile${size >= 40 ? ' big' : ''}${active ? '' : ' inactive'}` },
      h('span', { class: 'shadow' }), h('span', { class: 'off' }), h('span', { class: 'bg' }), glyph(name));
    el.style.setProperty('--s', `${size}px`);
    el.style.setProperty('--t1', a);
    el.style.setProperty('--t2', b);
    el.setActive = (on) => {
      const was = !el.classList.contains('inactive');
      el.classList.toggle('inactive', !on);
      if (on && !was) {
        animate(el, [{ transform: 'scale(1)' }, { transform: 'scale(1.16)' }], 'bounce', { fill: 'none' }).finished.then(() => {
          animate(el, [{ transform: 'scale(1.16)' }, { transform: 'scale(1)' }], 'spring', { fill: 'none' });
        }).catch(() => {});
      }
    };
    return el;
  }

  function serviceIcon(desc, size = 20) {
    const src = desc.iconPath ? `file:///${String(desc.iconPath).replace(/\\/g, '/')}` : `${ASSETS}/service-icon/${desc.icon || 'CustomOpenAI'}.png`;
    return h('img', { class: 'service-icon', src, width: size, height: size, draggable: 'false', alt: '' });
  }

  function langBadge(id) {
    const l = YMLanguages.byId[id];
    return h('span', { class: 'lang-badge', text: l ? l.badge : '?' });
  }

  function langName(id) {
    return YMLanguages.name(id, YMI18n.getLanguage());
  }

  // ---------------------------------------------------------------- popup menu
  let openMenu = null;
  function closeMenu(immediate) {
    if (!openMenu) return;
    const m = openMenu;
    openMenu = null;
    document.removeEventListener('keydown', m.onKey, true);
    document.removeEventListener('mousedown', m.onDown, true);
    if (immediate) { m.el.remove(); return; }
    m.el.classList.add('closing');
    setTimeout(() => m.el.remove(), 140);
  }

  // items: [{ label, value, checked, hint, badge(Node), header, separator, disabled }]
  function popupMenu(anchor, items, onPick, { align = 'left', minWidth } = {}) {
    closeMenu(true);
    const el = h('div', { class: 'ym-menu', role: 'menu' });
    const rows = [];
    for (const it of items) {
      if (it.separator) { el.append(h('div', { class: 'sep' })); continue; }
      if (it.header) { el.append(h('div', { class: 'header', text: it.header })); continue; }
      const row = h('div', { class: 'item', role: 'menuitemradio', 'aria-checked': it.checked ? 'true' : 'false' },
        h('span', { class: 'check', text: it.checked ? '✓' : '' }), it.badge || null, h('span', { class: 'label', text: it.label }), it.hint ? h('span', { class: 'hint', text: it.hint }) : null);
      if (it.disabled) row.style.opacity = '0.4';
      row.addEventListener('mouseenter', () => setActive(rows.indexOf(row)));
      row.addEventListener('click', (e) => { e.stopPropagation(); if (!it.disabled) pick(row, it); });
      rows.push(row);
      el.append(row);
    }
    let active = items.filter((i) => !i.separator && !i.header).findIndex((i) => i.checked);
    function setActive(i) {
      rows.forEach((r, j) => r.classList.toggle('active', j === i));
      active = i;
      rows[i]?.scrollIntoView({ block: 'nearest' });
    }
    function pick(row, it) {
      row.classList.add('flash');
      setTimeout(() => { closeMenu(); onPick(it.value, it); }, 160);
    }
    document.body.append(el);
    if (minWidth) el.style.minWidth = `${minWidth}px`;
    const r = anchor.getBoundingClientRect();
    const mw = el.offsetWidth;
    const mh = el.offsetHeight;
    let x = align === 'right' ? r.right - mw : r.left;
    let y = r.bottom + 4;
    let origin = align === 'right' ? 'top right' : 'top left';
    if (y + mh > window.innerHeight - 6) { y = Math.max(6, r.top - mh - 4); origin = origin.replace('top', 'bottom'); }
    x = Math.max(6, Math.min(x, window.innerWidth - mw - 6));
    el.style.left = `${x}px`;
    el.style.top = `${y}px`;
    el.style.setProperty('--origin', origin);
    if (active >= 0) setActive(active);
    const onKey = (e) => {
      if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); closeMenu(); }
      else if (e.key === 'ArrowDown') { e.preventDefault(); setActive(Math.min(rows.length - 1, active + 1)); }
      else if (e.key === 'ArrowUp') { e.preventDefault(); setActive(Math.max(0, active - 1)); }
      else if (e.key === 'Enter' && active >= 0) {
        e.preventDefault();
        const it = items.filter((i) => !i.separator && !i.header)[active];
        pick(rows[active], it);
      }
    };
    const onDown = (e) => { if (!el.contains(e.target)) closeMenu(); };
    document.addEventListener('keydown', onKey, true);
    setTimeout(() => document.addEventListener('mousedown', onDown, true), 0);
    openMenu = { el, onKey, onDown };
    return el;
  }

  // ---------------------------------------------------------------- accelerators
  // Converts a KeyboardEvent to an Electron accelerator string ("Ctrl+Shift+K").
  // Converts a key event (DOM KeyboardEvent or Electron input) to an Electron accelerator
  // ("Ctrl+Shift+K"). Uses the physical key code, so an active IME or keyboard layout
  // ("Process", dead keys) does not change the result.
  const CODE_NAMES = {
    Space: 'Space', Enter: 'Enter', NumpadEnter: 'Enter', Tab: 'Tab', Escape: 'Esc', Backspace: 'Backspace', Delete: 'Delete', Insert: 'Insert',
    Home: 'Home', End: 'End', PageUp: 'PageUp', PageDown: 'PageDown', ArrowUp: 'Up', ArrowDown: 'Down', ArrowLeft: 'Left', ArrowRight: 'Right',
    Equal: '=', Minus: '-', Comma: ',', Period: '.', Slash: '/', Semicolon: ';', Quote: "'", BracketLeft: '[', BracketRight: ']', Backslash: '\\', Backquote: '`',
    NumpadAdd: 'numadd', NumpadSubtract: 'numsub', NumpadMultiply: 'nummult', NumpadDivide: 'numdiv', NumpadDecimal: 'numdec',
    PrintScreen: 'PrintScreen', Pause: 'Pause', ScrollLock: 'Scrolllock', CapsLock: 'Capslock', NumLock: 'Numlock',
  };
  function eventAccelerator(e) {
    const code = e.code || '';
    if (/^(Control|Shift|Alt|Meta|OS)(Left|Right)?$/.test(code) || ['Control', 'Shift', 'Alt', 'Meta', 'AltGraph'].includes(e.key)) return null;
    let k = null;
    if (/^Key[A-Z]$/.test(code)) k = code.slice(3);
    else if (/^Digit\d$/.test(code)) k = code.slice(5);
    else if (/^Numpad\d$/.test(code)) k = `num${code.slice(6)}`;
    else if (/^F\d{1,2}$/.test(code)) k = code;
    else if (CODE_NAMES[code]) k = CODE_NAMES[code];
    else if (e.key && e.key.length === 1 && e.key !== ' ') k = e.key.toUpperCase();
    if (!k) return null;
    const parts = [];
    if (e.ctrlKey) parts.push('Ctrl');
    if (e.altKey) parts.push('Alt');
    if (e.shiftKey) parts.push('Shift');
    if (e.metaKey) parts.push('Super');
    parts.push(k);
    return parts.join('+');
  }

  function normalizeAccelerator(acc) {
    return String(acc || '').replace(/CommandOrControl|CmdOrCtrl|Control/gi, 'Ctrl').replace(/Return/gi, 'Enter').replace(/Option/gi, 'Alt');
  }

  function prettyAccelerator(acc) {
    return normalizeAccelerator(acc).split('+').map((k) => ({ Ctrl: 'Ctrl', Alt: 'Alt', Shift: 'Shift', Super: 'Win', Enter: '↵', Up: '↑', Down: '↓', Left: '←', Right: '→', numadd: 'Num +', numsub: 'Num −', nummult: 'Num ×', numdiv: 'Num ÷', numdec: 'Num .', Esc: 'Esc' }[k] || (/^num\d$/.test(k) ? `Num ${k.slice(3)}` : k)));
  }

  window.YM = { state, init, t, h, glyph, tile, serviceIcon, langBadge, langName, popupMenu, closeMenu, animate, spring, setSetting, eventAccelerator, normalizeAccelerator, prettyAccelerator, TINTS, ASSETS };
})();
