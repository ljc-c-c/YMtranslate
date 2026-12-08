// Settings window shell: sidebar, search, page scaffold, shared row/controls and the toast.
/* global YM, YMLanguages, YMPages */
(function () {
  const { h, t, tile, glyph } = YM;

  const PAGES = {
    general: { titleKey: 'setting_general', subtitleKey: 'setting.page.general.subtitle', glyph: 'pageGeneral', tint: 'slate' },
    service: { titleKey: 'service', subtitleKey: 'setting.page.service.subtitle', glyph: 'pageService', tint: 'blue' },
    plugins: { titleKey: 'plugin.page.title', subtitleKey: 'setting.page.plugins.subtitle', glyph: 'pagePlugins', tint: 'pink' },
    shortcut: { titleKey: 'shortcut', subtitleKey: 'setting.page.shortcut.subtitle', glyph: 'pageShortcut', tint: 'indigo' },
    query: { titleKey: 'setting.sidebar.query', subtitleKey: 'setting.page.query.subtitle', glyph: 'pageQuery', tint: 'peach' },
    selection: { titleKey: 'setting.sidebar.selection', subtitleKey: 'setting.page.selection.subtitle', glyph: 'pageSelection', tint: 'purple' },
    ocr: { titleKey: 'setting.sidebar.ocr', subtitleKey: 'setting.page.ocr.subtitle', glyph: 'pageOCR', tint: 'green' },
    mangaTranslation: { titleKey: 'setting.manga.title', subtitleKey: 'setting.manga.subtitle', glyph: 'booksInfo', tint: 'indigo' },
    window: { titleKey: 'setting.sidebar.window', subtitleKey: 'setting.page.window.subtitle', glyph: 'pageWindow', tint: 'teal' },
    favorites: { titleKey: 'win.page.favorites', subtitleKey: 'setting.page.favorites.subtitle', glyph: 'pageFavorites', tint: 'amber' },
    disabledApps: { titleKey: 'disabled_app_list', subtitleKey: 'setting.page.disabled_apps.subtitle', glyph: 'pageDisabled', tint: 'red' },
    privacy: { titleKey: 'privacy', subtitleKey: 'setting.page.privacy.subtitle', glyph: 'pagePrivacy', tint: 'cyan' },
    about: { titleKey: 'setting.about', subtitleKey: 'setting.page.about.subtitle', glyph: 'pageAbout', tint: 'peach' },
  };
  const GROUPS = [
    { titleKey: 'setting.sidebar.group.basics', pages: ['general', 'service', 'plugins', 'shortcut'] },
    { titleKey: 'setting.sidebar.group.interaction', pages: ['query', 'selection', 'ocr', 'mangaTranslation', 'window'] },
    { titleKey: 'setting.sidebar.group.content', pages: ['favorites', 'disabledApps', 'privacy'] },
    { titleKey: 'setting.sidebar.group.more', pages: ['about'] },
  ];

  const route = { page: 'general', focus: null, revision: 0 };
  const S = () => YM.state.settings;

  // ---------------------------------------------------------------- toast
  const FEEDBACK = {
    enabled: ['✓', 'green', 'setting.feedback.enabled'], disabled: ['−', 'slate', 'setting.feedback.disabled'],
    updated: ['✓', 'blue', 'setting.feedback.updated'], added: ['✓', 'green', 'setting.feedback.added'],
    removed: ['✕', 'red', 'setting.feedback.removed'], shortcutSaved: ['✓', 'green', 'setting.feedback.shortcut_saved'],
    shortcutCleared: ['✕', 'slate', 'setting.feedback.shortcut_cleared'], shortcutConflict: ['!', 'red', 'setting.feedback.shortcut_conflict'],
    error: ['!', 'red', null],
  };
  let toastTimer;
  function feedback(kind, title, message) {
    const layer = document.querySelector('.toast-layer');
    const [sym, tint, msgKey] = FEEDBACK[kind] || FEEDBACK.updated;
    const [a, b] = YM.TINTS[tint];
    const ic = h('span', { class: 'ic', text: sym });
    ic.style.setProperty('--t1', a);
    ic.style.setProperty('--t2', b);
    const el = h('div', { class: 'toast' }, ic, title ? h('span', { class: 'ttl', text: title }) : null, (message || msgKey) ? h('span', { class: 'msg', text: message || t(msgKey) }) : null);
    layer.replaceChildren(el);
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { el.classList.add('out'); setTimeout(() => el.remove(), 200); }, 1800);
  }

  // ---------------------------------------------------------------- controls
  function sw(on, onChange) {
    const el = h('button', { class: `switch${on ? ' on' : ''}`, role: 'switch', 'aria-checked': String(on) });
    el.addEventListener('click', (e) => { e.stopPropagation(); el.set(!el.classList.contains('on'), true); });
    el.set = (v, user) => {
      el.classList.toggle('on', v);
      el.setAttribute('aria-checked', String(v));
      if (user) onChange(v);
    };
    return el;
  }

  const CHEV = '<svg viewBox="0 0 9 11"><path d="M1.5 4 4.5 1.2 7.5 4M1.5 7 4.5 9.8 7.5 7" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  // options: [{ value, label, badge? }]
  function picker(options, value, onChange, { minWidth } = {}) {
    const valueEl = h('span', { class: 'value' });
    const chev = h('span', { class: 'chev' });
    chev.innerHTML = CHEV; // static markup
    const el = h('button', { class: 'picker' }, valueEl, chev);
    let current = value;
    const render = () => {
      const opt = options.find((o) => String(o.value) === String(current)) || options[0];
      valueEl.replaceChildren(opt?.badge ? opt.badge() : '', h('span', { text: opt ? opt.label : String(current ?? '') }));
    };
    render();
    el.addEventListener('click', (e) => {
      e.stopPropagation();
      YM.popupMenu(el, options.map((o) => (o.separator ? o : { label: o.label, value: o.value, checked: String(o.value) === String(current), badge: o.badge ? o.badge() : null, hint: o.hint })), (v) => {
        if (String(v) === String(current)) return;
        current = v;
        render();
        onChange(v);
      }, { align: 'right', minWidth: minWidth || el.offsetWidth });
    });
    el.setValue = (v) => { current = v; render(); };
    el.setOptions = (o) => { options = o; render(); };
    return el;
  }

  function segmented(segments, value, onChange, { fill = false } = {}) {
    const el = h('div', { class: `seg${fill ? ' fill' : ''}` });
    const buttons = segments.map((s) => {
      const [a, b] = YM.TINTS[s.tint || 'blue'];
      const btn = h('button', { class: s.value === value ? 'selected' : '' }, s.glyph ? glyph(s.glyph) : null, h('span', { text: s.title }), s.badge != null ? h('span', { class: 'badge', text: s.badge }) : null);
      btn.style.setProperty('--t1', a);
      btn.style.setProperty('--t2', b);
      btn.addEventListener('click', () => {
        if (s.value === value) return;
        value = s.value;
        buttons.forEach((x, i) => x.classList.toggle('selected', segments[i].value === value));
        onChange(value);
      });
      return btn;
    });
    el.append(...buttons);
    return el;
  }

  // A text button from the shared .btn component (docs/design-docs/ui-standard.md §4): compact is
  // the S size, otherwise M. Roles map to the standard variants; colors come from the theme (the
  // old per-button tint gradients are gone), so `tint` is accepted and ignored.
  // `help`: the full description shown on hover when the label is the short verb (ui-standard §4.4).
  function pill(title, onClick, { role = 'secondary', compact = false, icon, help } = {}) {
    const variant = { primary: ' primary', tinted: ' tinted', destructive: ' destructive', plain: ' plain' }[role] || '';
    const el = h('button', { class: `btn${compact ? ' s' : ''}${variant}`, title: help || null }, icon ? h('span', { text: icon }) : null, h('span', { text: title }));
    el.addEventListener('click', (e) => { e.stopPropagation(); onClick(e); });
    return el;
  }

  function chip(text, tint = 'blue') {
    const [a, b] = YM.TINTS[tint];
    const el = h('span', { class: 'chip' }, h('span', { class: 'dot' }), h('span', { class: 'num', text }));
    el.style.setProperty('--t1', a);
    el.style.setProperty('--t2', b);
    el.update = (txt) => { const n = h('span', { class: 'num', text: txt }); el.lastChild.replaceWith(n); };
    return el;
  }

  // ---------------------------------------------------------------- rows & cards
  function row({ glyph: g, tint = 'blue', title, subtitle, active = true, control, onTap, disabled, block }) {
    const tl = g ? tile(g, tint, 30, active && !disabled) : null;
    const el = h('div', { class: `row${onTap ? ' tappable' : ''}${disabled ? ' disabled' : ''}`, 'data-glyph': g || '' },
      tl, h('div', { class: 'texts' }, h('div', { class: 'title', text: title }), subtitle ? h('div', { class: 'sub', text: subtitle }) : null),
      h('div', { class: 'spacer' }), control || null);
    if (onTap) el.addEventListener('click', onTap);
    el.tile = tl;
    if (block) return h('div', {}, el, block);
    return el;
  }

  function toggleRow({ key, glyph: g, tint, title, subtitle, invert = false, onChange, value }) {
    const get = () => (value !== undefined ? value : invert ? !S()[key] : Boolean(S()[key]));
    let on = get();
    let r;
    const s = sw(on, async (v) => {
      on = v;
      r.tile?.setActive(v);
      if (onChange) await onChange(v);
      else await YM.setSetting(key, invert ? !v : v);
      feedback(v ? 'enabled' : 'disabled', t(title));
    });
    r = row({ glyph: g, tint, title: t(title), subtitle: subtitle ? t(subtitle) : null, active: on, control: s, onTap: () => s.click() });
    return r;
  }

  function pickerRow({ key, glyph: g, tint, title, subtitle, options, onChange, value, minWidth }) {
    const p = picker(options, value !== undefined ? value : S()[key], async (v) => {
      if (onChange) await onChange(v);
      else await YM.setSetting(key, v);
      feedback('updated', t(title));
    }, { minWidth });
    return row({ glyph: g, tint, title: t(title), subtitle: subtitle ? t(subtitle) : null, control: p });
  }

  function card({ title, footer, order = 0, rows: items }) {
    const body = h('div', { class: 'rows' });
    items.filter(Boolean).forEach((r, i) => {
      if (i > 0) body.append(h('div', { class: 'divider' }));
      body.append(r);
    });
    const block = h('section', { class: 'card-block' },
      title ? h('div', { class: 'card-title', text: t(title) }) : null,
      h('div', { class: 'card' }, h('div', { class: 'halftone' }), body),
      footer ? h('div', { class: 'card-footer', text: t(footer) }) : null);
    block.style.setProperty('--order', order);
    return block;
  }

  function header(pageId, accessory) {
    const p = PAGES[pageId];
    const tl = tile(p.glyph, p.tint, 48);
    tl.style.setProperty('--tint-shadow', `${YM.TINTS[p.tint][1]}59`);
    return h('div', { class: 'page-header' }, tl,
      h('div', { class: 'titles' }, h('h1', { text: t(p.titleKey) }), h('div', { class: 'subtitle', text: t(p.subtitleKey) })),
      accessory ? h('div', { class: 'accessory' }, accessory) : null);
  }

  function emptyState({ glyph: g, tint = 'slate', title, message, actions }) {
    const tl = tile(g, tint, 64);
    tl.style.setProperty('--tint-shadow', `${YM.TINTS[tint][1]}59`);
    return h('div', { class: 'empty-state' }, tl, h('div', { class: 'title', text: title }), message ? h('div', { class: 'msg', text: message }) : null, actions || null);
  }

  function enabledChip(keys, tint) {
    const count = () => keys.filter((k) => (k.startsWith('!') ? !S()[k.slice(1)] : S()[k])).length;
    const c = chip(t('setting.header.enabled_count', count()), tint);
    // Pages are rebuilt on every visit: a chip that left the page drops its listener, instead
    // of every old copy updating on each setting change.
    const onSet = () => {
      if (!c.isConnected) { document.removeEventListener('ym-setting', onSet); return; }
      c.update(t('setting.header.enabled_count', count()));
    };
    document.addEventListener('ym-setting', onSet);
    return c;
  }

  // ---------------------------------------------------------------- sidebar & search
  const index = [];
  function pinyinInitials(str) {
    // Initial letters of Chinese characters via zh collation boundaries (no dictionary needed).
    const bounds = '阿八嚓哒妸发旮哈讥咔垃痳拏噢妑七呥扨它穵夕丫帀';
    const letters = 'ABCDEFGHJKLMNOPQRSTWXYZ';
    const coll = new Intl.Collator('zh-Hans-CN-u-co-pinyin');
    let out = '';
    for (const ch of str) {
      if (/[一-鿿]/.test(ch)) {
        let letter = '';
        for (let i = bounds.length - 1; i >= 0; i -= 1) {
          if (coll.compare(ch, bounds[i]) >= 0) { letter = letters[i]; break; }
        }
        out += letter.toLowerCase();
      } else if (/[a-z0-9]/i.test(ch)) out += ch.toLowerCase();
    }
    return out;
  }

  function addIndex(page, title, glyphName, extra = {}) {
    if (!title) return;
    index.push({ page, title, glyph: glyphName, initials: pinyinInitials(title), lower: title.toLowerCase(), ...extra });
  }

  function search(q) {
    const s = q.trim().toLowerCase().replace(/\s+/g, '');
    if (!s) return [];
    return index.filter((e) => e.lower.replace(/\s+/g, '').includes(s) || e.initials.includes(s)).slice(0, 40);
  }

  function renderSidebar() {
    const side = document.querySelector('.sidebar');
    const icon = h('img', { src: `${YM.ASSETS}/app-icon.png`, alt: '' });
    const brand = h('div', { class: 'brand' }, icon, h('div', {}, h('div', { class: 'name', text: 'YMtranslate' }), h('div', { class: 'ver', text: `v${YM.state.info.version}` })));
    const input = h('input', { placeholder: t('setting.search.placeholder'), spellcheck: 'false' });
    const mag = glyph('search', 'glyph-mag');
    const box = h('div', { class: 'search' }, mag, input);
    const nav = h('nav', { class: 'nav' });
    const results = h('div', { class: 'results', style: { display: 'none' } });
    side.replaceChildren(brand, box, nav, results);

    for (const g of GROUPS) {
      const grp = h('div', { class: 'group' }, h('div', { class: 'group-title', text: t(g.titleKey) }));
      for (const id of g.pages) {
        const p = PAGES[id];
        const r = h('button', { class: `nav-row${route.page === id ? ' selected' : ''}`, 'data-page': id }, tile(p.glyph, p.tint, 23), h('span', { text: t(p.titleKey) }));
        r.addEventListener('click', () => go(id));
        grp.append(r);
      }
      nav.append(grp);
    }

    let clear = null;
    input.addEventListener('focus', () => box.classList.add('focused'));
    input.addEventListener('blur', () => box.classList.remove('focused'));
    input.addEventListener('input', () => {
      const q = input.value;
      if (q && !clear) { clear = h('button', { class: 'clear', text: '✕' }); clear.addEventListener('click', () => { input.value = ''; input.dispatchEvent(new Event('input')); }); box.append(clear); }
      if (!q && clear) { clear.remove(); clear = null; }
      nav.style.display = q ? 'none' : '';
      results.style.display = q ? '' : 'none';
      if (!q) return;
      const m = search(q);
      if (!m.length) { results.replaceChildren(emptyState({ glyph: 'search', title: t('setting.search.empty') })); return; }
      results.replaceChildren(...m.map((e) => {
        const p = PAGES[e.page];
        const r = h('button', { class: 'result-row' }, tile(e.glyph || p.glyph, p.tint, 23), h('div', { style: { textAlign: 'left' } }, h('div', { class: 'title', text: e.title }), e.isPage ? null : h('div', { class: 'page', text: t(p.titleKey) })));
        r.addEventListener('click', () => { input.value = ''; input.dispatchEvent(new Event('input')); go(e.page, e.isPage ? null : e.glyph, e.sub); });
        return r;
      }));
    });
    input.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') { input.value = ''; input.dispatchEvent(new Event('input')); }
      if (e.key === 'Enter') results.querySelector('.result-row')?.click();
    });
    document.addEventListener('keydown', (e) => {
      if (e.ctrlKey && e.key.toLowerCase() === 'f' && !document.querySelector('.keycap-box.recording')) { e.preventDefault(); input.focus(); }
    });
  }

  // ---------------------------------------------------------------- routing
  let cleanup = [];
  function go(page, focus = null, sub = null) {
    route.page = page;
    route.focus = focus;
    route.sub = sub;
    route.revision += 1;
    document.querySelectorAll('.nav-row').forEach((r) => r.classList.toggle('selected', r.dataset.page === page));
    document.querySelector(`.nav-row[data-page="${page}"]`)?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
    renderPage();
  }

  function renderPage() {
    cleanup.forEach((fn) => fn());
    cleanup = [];
    const detail = document.querySelector('.detail');
    const p = PAGES[route.page];
    const wash = YM.TINTS[p.tint][1];
    const bg = h('div', { class: 'page-bg' }, h('div', { class: 'wash' }), h('div', { class: 'halftone' }));
    bg.style.setProperty('--wash', document.documentElement.classList.contains('manga') ? `${wash}${document.documentElement.classList.contains('dark') ? '1a' : '11'}` : `${wash}1f`);
    const scroller = h('div', { class: 'scroller' });
    const builder = YMPages[route.page];
    const ctx = { route, onCleanup: (fn) => cleanup.push(fn), rerender: renderPage, go };
    const content = builder(ctx);
    if (content.classList.contains('full')) scroller.style.overflow = 'hidden';
    scroller.append(content);
    detail.replaceChildren(bg, scroller, h('div', { class: 'drag-strip' }), h('div', { class: 'toast-layer' }));
    if (route.focus) {
      setTimeout(() => {
        const target = detail.querySelector(`.row[data-glyph="${route.focus}"]`);
        if (target) {
          target.scrollIntoView({ block: 'center', behavior: 'smooth' });
          target.classList.add('focus');
          setTimeout(() => target.classList.remove('focus'), 2200);
        }
      }, 200);
    }
  }

  function page(pageId, accessory, ...blocks) {
    return h('div', { class: 'page' }, header(pageId, accessory), ...blocks);
  }

  // ---------------------------------------------------------------- start
  async function start() {
    await YM.init();
    document.title = `YMtranslate ${t('setting_general') === '通用' ? '设置' : 'Settings'}`;
    const params = new URLSearchParams(location.search);
    if (params.get('page') && PAGES[params.get('page')]) route.page = params.get('page');
    YMPages.buildIndex(addIndex, PAGES);
    renderSidebar();
    renderPage();
    window.ym.on('settings:open', (p) => PAGES[p] && go(p));
    document.addEventListener('ym-theme', () => { renderSidebar(); renderPage(); });
    document.addEventListener('ym-setting', (e) => { if (e.detail.key === 'uiLanguage') { index.length = 0; YMPages.buildIndex(addIndex, PAGES); } });
  }

  window.YMSettings = { PAGES, feedback, sw, picker, segmented, pill, chip, row, toggleRow, pickerRow, card, header, page, emptyState, enabledChip, S, go: (...a) => go(...a) };
  document.addEventListener('DOMContentLoaded', start);
})();
