// Query window: input, language bar, and one card per service, streaming results as they come.
/* global YM, YMLanguages, YMTTS */
(function () {
  const { h, t } = YM;
  const ym = window.ym;
  const type = new URLSearchParams(location.search).get('type') || 'mini';
  const S = () => YM.state.settings;

  const ICONS = {
    pin: '<svg viewBox="0 0 16 16"><path d="M10.2 1.8 14.2 5.8 12.9 6.4 10.6 8.7 10.9 11.6 9.6 12.9 6.7 10 3.3 13.4 2.6 12.7 6 9.3 3.1 6.4 4.4 5.1 7.3 5.4 9.6 3.1Z" fill="currentColor"/></svg>',
    globe: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2"><circle cx="8" cy="8" r="6.3"/><path d="M1.7 8h12.6M8 1.7c-3.6 3.6-3.6 9 0 12.6M8 1.7c3.6 3.6 3.6 9 0 12.6M3 4.3h10M3 11.7h10"/></svg>',
    book: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><path d="M8 3.6C6.4 2.4 4 2.2 2 2.6v10.2c2-.4 4.4-.2 6 1 1.6-1.2 4-1.4 6-1V2.6c-2-.4-4.4-.2-6 1Z"/><path d="M8 3.6v10.2"/></svg>',
    dict: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><rect x="3" y="1.8" width="10" height="12.4" rx="1.6"/><path d="M5.6 5h4.8M5.6 7.6h4.8M5.6 10.2h3"/></svg>',
    sliders: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"><path d="M2 4.5h7M12 4.5h2M2 11.5h2M7 11.5h7"/><circle cx="10.5" cy="4.5" r="1.6"/><circle cx="5.5" cy="11.5" r="1.6"/></svg>',
    history: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round"><path d="M2.3 8a5.7 5.7 0 1 0 1.7-4"/><path d="M2 2.4v2.6h2.6M8 4.8V8l2.2 1.6"/></svg>',
    gear: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2"><circle cx="8" cy="8" r="2.2"/><path d="M8 1.5v1.6M8 12.9v1.6M14.5 8h-1.6M3.1 8H1.5M12.6 3.4l-1.1 1.1M4.5 11.5l-1.1 1.1M12.6 12.6l-1.1-1.1M4.5 4.5 3.4 3.4"/><circle cx="8" cy="8" r="4.6"/></svg>',
    speaker: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" stroke-linecap="round"><path d="M2.5 6h2.3L8 3.2v9.6L4.8 10H2.5Z"/><path class="wave" d="M10.4 5.8a3 3 0 0 1 0 4.4"/><path class="wave" d="M12.2 4a5.6 5.6 0 0 1 0 8"/></svg>',
    copy: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><rect x="5" y="5" width="8.5" height="9" rx="1.6"/><path d="M11 5V3.6A1.6 1.6 0 0 0 9.4 2H4.1a1.6 1.6 0 0 0-1.6 1.6v6.5a1.6 1.6 0 0 0 1.6 1.6H5"/></svg>',
    check: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M3 8.4 6.4 11.6 13 4.6"/></svg>',
    x: '<svg viewBox="0 0 10 10" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M2 2l6 6M8 2 2 8"/></svg>',
    chevDown: '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 4.5 6 8l3.5-3.5"/></svg>',
    swap: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 5.5h10.5L10.5 3M13.5 10.5H3L5.5 13"/></svg>',
    compass: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><circle cx="8" cy="8" r="6.2"/><path d="M10.6 5.4 9 9 5.4 10.6 7 7Z"/></svg>',
    star: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><path d="m8 2 1.8 3.8 4.1.5-3 2.8.8 4.1L8 11.2l-3.7 2 .8-4.1-3-2.8 4.1-.5Z"/></svg>',
    starFill: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="m8 2 1.8 3.8 4.1.5-3 2.8.8 4.1L8 11.2l-3.7 2 .8-4.1-3-2.8 4.1-.5Z"/></svg>',
    md: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" stroke-linecap="round"><rect x="1.5" y="3.5" width="13" height="9" rx="1.6"/><path d="M4 10.2V5.8l1.8 2 1.8-2v4.4M10.8 5.8v4.2M9.4 8.8l1.4 1.4 1.4-1.4"/></svg>',
    retry: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round"><path d="M13.3 8A5.3 5.3 0 1 1 11.6 4"/><path d="M12 1.8V4.4H9.4"/></svg>',
    replace: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 4.5h7.5a2.5 2.5 0 0 1 0 5H5"/><path d="M6.5 7.6 4.6 9.5l1.9 1.9"/><path d="M3 13h10"/></svg>',
    anki: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><rect x="2.5" y="3" width="8" height="10.5" rx="1.4" transform="rotate(-8 6.5 8.2)"/><path d="m11.2 5.4 1.1-.2 1.2 7.8-6.3 1"/><path d="m5.4 6.8.7 1.5 1.6.2-1.2 1.1.3 1.6-1.4-.8-1.4.8.3-1.6-1.2-1.1 1.6-.2Z"/></svg>',
    scan: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"><path d="M2 5V3.2C2 2.5 2.5 2 3.2 2H5M11 2h1.8c.7 0 1.2.5 1.2 1.2V5M14 11v1.8c0 .7-.5 1.2-1.2 1.2H11M5 14H3.2C2.5 14 2 13.5 2 12.8V11M5 6.2h6M5 8h6M5 9.8h4"/></svg>',
  };

  function iconBtn(name, title, onClick, cls = '') {
    const b = h('button', { class: `icon-btn ${cls}`, title });
    b.innerHTML = ICONS[name]; // static markup from the table above
    b.addEventListener('click', (e) => { e.stopPropagation(); onClick(e, b); });
    b.setIcon = (n) => { b.innerHTML = ICONS[n]; };
    return b;
  }

  // ---------------------------------------------------------------- state
  const st = { queryId: 0, from: 'auto', to: 'auto', detected: null, target: null, services: [], cards: new Map(), text: '', lastQueried: '', pinned: false, ocrLang: null, collapsed: {} };

  // ---------------------------------------------------------------- markdown (escaped first, so model output cannot inject HTML)
  function escapeHTML(s) { return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])); }
  function markdown(src) {
    const lines = escapeHTML(src).split('\n');
    let html = '';
    let list = null;
    let code = false;
    const inline = (s) => s.replace(/`([^`]+)`/g, '<code>$1</code>').replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>').replace(/(^|[^*])\*([^*\n]+)\*/g, '$1<em>$2</em>');
    for (const line of lines) {
      if (line.startsWith('```')) { if (list) { html += `</${list}>`; list = null; } html += code ? '</pre>' : '<pre>'; code = !code; continue; }
      if (code) { html += `${line}\n`; continue; }
      const ul = line.match(/^\s*[-*+]\s+(.*)/);
      const ol = line.match(/^\s*\d+[.)]\s+(.*)/);
      const hd = line.match(/^(#{1,3})\s+(.*)/);
      if (ul || ol) {
        const tag = ul ? 'ul' : 'ol';
        if (list !== tag) { if (list) html += `</${list}>`; html += `<${tag}>`; list = tag; }
        html += `<li>${inline((ul || ol)[1])}</li>`;
        continue;
      }
      if (list) { html += `</${list}>`; list = null; }
      if (hd) html += `<h${hd[1].length}>${inline(hd[2])}</h${hd[1].length}>`;
      else if (line.trim()) html += `<p>${inline(line)}</p>`;
    }
    if (list) html += `</${list}>`;
    if (code) html += '</pre>';
    return html;
  }

  // ---------------------------------------------------------------- layout
  const titlebar = h('div', { class: 'titlebar' });
  const scroll = h('div', { class: 'scroll' });
  const textarea = h('textarea', { placeholder: t('placeholder') === 'placeholder' ? '输入文本或单词…' : t('placeholder'), spellcheck: 'false' });
  const detectChip = h('button', { class: 'chip-btn', style: { display: 'none' } });
  const ocrChip = h('button', { class: 'chip-btn teal', style: { display: 'none' }, title: t('local_ocr.switcher.tooltip') });
  // OCR mode switcher (EZQueryView "识别： 通用 ▾"): shown when two or more modes are checked in settings.
  async function refreshOCRChip() {
    const sw = await ym.invoke('ocr:switcher');
    ocrChip.style.display = sw.options.length >= 2 ? '' : 'none';
    ocrChip.className = `chip-btn ${sw.current === 'localManga' ? 'orange' : 'teal'}`;
    ocrChip.replaceChildren(h('span', { text: t('local_ocr.switcher.label') }), h('b', { text: sw.currentTitle }), h('span', { class: 'tri', text: '▾' }));
    ocrChip.ymState = sw;
  }
  ocrChip.addEventListener('click', (e) => {
    e.stopPropagation();
    const sw = ocrChip.ymState;
    if (!sw) return;
    YM.popupMenu(ocrChip, sw.options.map((o) => ({ value: o.id, label: o.title, checked: o.id === sw.current })), async (id) => {
      await ym.invoke('ocr:select', id);
      refreshOCRChip();
    });
  });
  const clearBtn = h('button', { class: 'clear-btn', title: t('shortcut_clear_input') });
  clearBtn.innerHTML = ICONS.x;
  const speakBtn = iconBtn('speaker', t('shortcut_play'), (e, b) => speak(textarea.value, st.detected || 'auto', b));
  const copyBtn = iconBtn('copy', t('shortcut_copy'), (e, b) => copy(textarea.value, b));
  const ocrBtn = iconBtn('scan', t('menu_screenshot_Translate'), () => ym.invoke('query:screenshot'));
  const favBtn = iconBtn('star', t('favorites.tab'), async (e, b) => {
    const text = (st.lastQueried || textarea.value).trim();
    if (!text) return;
    const results = [...st.cards.values()].filter((c) => c.result).map((c) => ({ service: c.service.name, translation: c.result.translation }));
    const on = await ym.invoke('favorites:toggle', { text, from: st.detected, to: st.target, results });
    setFav(on);
  });
  function setFav(on) { favBtn.setIcon(on ? 'starFill' : 'star'); favBtn.style.color = on ? '#EE9408' : ''; if (on) YM.animate(favBtn, [{ transform: 'scale(1.3)' }, { transform: 'scale(1)' }], 'bounce', { fill: 'none' }); }
  async function refreshFav() { const text = (st.lastQueried || textarea.value).trim(); setFav(text ? await ym.invoke('favorites:is', text) : false); }
  const inputCard = h('div', { class: 'qcard input-card' }, textarea, h('div', { class: 'input-tools' }, speakBtn, copyBtn, favBtn, detectChip, ocrChip, h('span', { class: 'spacer' }), ocrBtn, clearBtn));
  const fromBtn = h('button', { class: 'lang-btn' });
  const toBtn = h('button', { class: 'lang-btn' });
  const swapBtn = iconBtn('swap', t('toggle_languages'), () => swapLanguages(), 'swap-btn');
  const langBar = h('div', { class: 'lang-bar' }, fromBtn, swapBtn, toBtn);
  const results = h('div', { class: 'results' });
  scroll.append(inputCard, langBar, results);

  // Window configuration (setting.service.window_configuration): input field and language bar.
  function applyWindowConfig() {
    const c = (S().windowConfig || {})[type] || {};
    inputCard.style.display = c.showInput === false ? 'none' : '';
    langBar.style.display = c.showLangBar === false ? 'none' : '';
    resizeSoon();
  }

  function buildTitlebar() {
    const s = S();
    const pin = iconBtn('pin', t('pin'), async () => { st.pinned = await ym.invoke('query:togglePin'); pin.classList.toggle('on', st.pinned); }, `pin${st.pinned ? ' on' : ''}`);
    const items = [pin, h('div', { class: 'drag' })];
    if (s.showGoogleQuickLink) items.push(iconBtn('globe', t('open_in_google'), () => openGoogle()));
    if (s.showEudicQuickLink) items.push(iconBtn('book', t('open_in_eudic'), () => openEudic()));
    if (s.showBingDictQuickLink) items.push(iconBtn('dict', t('win.open_in_bing'), () => openBing()));
    if (s.showQuickActionButton) items.push(iconBtn('sliders', t('show_setting_quick_link'), (e, b) => quickMenu(b)));
    if (s.showOCRMenuItems) items.push(iconBtn('scan', t('ocr_history.title'), () => ym.invoke('ocr-history:open')));
    items.push(iconBtn('history', t('history.tab'), (e, b) => historyMenu(b)));
    items.push(iconBtn('gear', t('setting_general') === '通用' ? '设置' : 'Settings', () => ym.invoke('settings:open')));
    titlebar.replaceChildren(...items);
  }

  function renderLangBar() {
    const det = st.detected && st.from === 'auto' ? st.detected : null;
    const fromLabel = st.from === 'auto' ? t('auto_detect') === 'auto_detect' ? '自动检测' : t('auto_detect') : YM.langName(st.from);
    const toLabel = st.to === 'auto' ? '自动选择' : YM.langName(st.to);
    const chev = () => { const c = h('span', { class: 'chev' }); c.innerHTML = ICONS.chevDown; return c; };
    fromBtn.replaceChildren(chev(), h('span', { text: fromLabel }), det ? YM.langBadge(det) : st.from !== 'auto' ? YM.langBadge(st.from) : null);
    const tgt = st.to === 'auto' ? st.target : st.to;
    toBtn.replaceChildren(chev(), h('span', { text: toLabel }), tgt ? YM.langBadge(tgt) : null);
    if (det) {
      detectChip.style.display = '';
      detectChip.replaceChildren(h('span', { text: '识别为' }), h('b', { text: YM.langName(det) }), h('span', { class: 'tri', text: '▾' }));
    } else detectChip.style.display = 'none';
    clearBtn.classList.toggle('show', Boolean(textarea.value));
  }

  function langMenu(anchor, current, withAuto, onPick) {
    const items = YMLanguages.list.filter((l) => withAuto || l.id !== 'auto').map((l) => ({ value: l.id, label: l.id === 'auto' ? (withAuto === 'target' ? '自动选择' : '自动检测') : YM.langName(l.id), checked: l.id === current, badge: YM.langBadge(l.id) }));
    YM.popupMenu(anchor, items, onPick);
  }
  fromBtn.addEventListener('click', () => langMenu(fromBtn, st.from, true, (v) => { st.from = v; renderLangBar(); requery(); }));
  toBtn.addEventListener('click', () => langMenu(toBtn, st.to, 'target', (v) => { st.to = v; renderLangBar(); requery(); }));
  detectChip.addEventListener('click', () => langMenu(detectChip, st.detected, false, (v) => { st.from = v; renderLangBar(); requery(); }));

  function swapLanguages() {
    swapBtn.classList.toggle('spin');
    const from = st.from === 'auto' ? st.detected || 'auto' : st.from;
    const to = st.to === 'auto' ? st.target || 'auto' : st.to;
    st.from = to;
    st.to = from;
    renderLangBar();
    requery();
  }

  // ---------------------------------------------------------------- text preprocessing (Mac "查询文本处理")
  function preprocess(text) {
    let s = text.trim();
    const set = S();
    if (set.automaticallyRemoveCodeCommentSymbols) s = s.replace(/^\s*(\/\/+|#+|\*+|\/\*+|\*\/|--|;+)\s?/gm, '').trim();
    if (set.replaceNewlineWithSpace) s = s.replace(/\s*\n\s*/g, ' ');
    if (set.automaticWordSegmentation && /^[A-Za-z][A-Za-z0-9]*(?:[_-][A-Za-z0-9]+)+$|^[a-z]+(?:[A-Z][a-z0-9]*)+$|^[A-Z][a-z]+(?:[A-Z][a-z0-9]*)+$/.test(s)) {
      s = s.replace(/[_-]+/g, ' ').replace(/([a-z0-9])([A-Z])/g, '$1 $2').toLowerCase();
    }
    return s;
  }

  // ---------------------------------------------------------------- services & cards
  async function loadServices() {
    st.services = (await ym.invoke('services:list', type)).filter((s) => s.enabled);
  }

  function card(service) {
    const el = h('div', { class: 'qcard result' });
    const head = h('div', { class: 'rhead' });
    const body = h('div', { class: 'rbody' });
    const tools = h('div', { class: 'rtools' });
    el.append(head, h('div', { class: 'rbody-wrap' }, h('div', { class: 'rbody-inner' }, body, tools)));
    const c = { el, head, body, tools, service, result: null, state: 'idle', mdOff: false };
    const fold = iconBtn('chevDown', '', () => setCollapsed(c, !el.classList.contains('collapsed')), 'fold small');
    const loading = h('span', { class: 'loading', style: { display: 'none' } }, h('i'), h('i'), h('i'));
    const chips = h('div', { class: 'chips' });
    head.append(YM.serviceIcon(service, 20), h('span', { class: 'name', text: service.name }), chips, h('span', { class: 'spacer' }), loading, fold);
    head.addEventListener('click', (e) => { if (e.target === head || e.target.classList.contains('name')) setCollapsed(c, !el.classList.contains('collapsed')); });
    c.loading = loading;
    c.chips = chips;
    renderChips(c);
    if (st.collapsed[service.id]) el.classList.add('collapsed');
    return c;
  }

  async function renderChips(c) {
    const s = c.service;
    const items = [];
    if (s.isAI && !s.isTool && s.model) {
      const m = h('button', { class: 'chip-btn', title: s.model }, h('b', { text: s.model.split('/').pop() }), h('span', { class: 'tri', text: '▾' }));
      m.addEventListener('click', (e) => {
        e.stopPropagation();
        YM.popupMenu(m, (s.models || []).map((x) => ({ value: x, label: x, checked: x === s.settings.model || (!s.settings.model && x === s.models[0]) })), async (v) => {
          const d = await ym.invoke('services:setSettings', s.id, { model: v });
          c.service = { ...c.service, ...d };
          renderChips(c);
          queryOne(c);
        });
      });
      items.push(m);
    }
    if (s.isAI) {
      const scope = s.scope || 'translation';
      const p = await ym.invoke('prompts:get', scope);
      const cur = p.modes.find((m) => m.id === p.active) || p.modes[0];
      const label = (m) => (m.name?.trim() ? m.name : t(m.titleKey || 'prompt_mode.custom.untitled'));
      const pc = h('button', { class: 'chip-btn orange', title: t('prompt_mode.switcher.tooltip') }, h('b', { text: label(cur) }), h('span', { class: 'tri', text: '▾' }));
      pc.addEventListener('click', (e) => {
        e.stopPropagation();
        YM.popupMenu(pc, p.modes.map((m) => ({ value: m.id, label: label(m), checked: m.id === cur.id })), async (v) => {
          await ym.invoke('prompts:setActive', scope, v);
          for (const other of st.cards.values()) if (other.service.isAI && (other.service.scope || 'translation') === scope) { renderChips(other); queryOne(other); }
        });
      });
      items.push(pc);
    }
    c.chips.replaceChildren(...items);
  }

  function setCollapsed(c, collapsed) {
    c.el.classList.toggle('collapsed', collapsed);
    st.collapsed[c.service.id] = collapsed;
    if (!collapsed && c.state === 'idle' && st.lastQueried) queryOne(c);
  }

  function renderResult(c) {
    const r = c.result;
    c.body.className = 'rbody';
    c.tools.replaceChildren();
    if (c.state === 'error') {
      c.body.classList.add('error');
      c.body.textContent = c.error;
      c.tools.append(iconBtn('retry', t('retry'), () => queryOne(c), 'small'));
      return;
    }
    if (!r) { c.body.textContent = ''; return; }
    const hasWord = r.phonetics?.length || r.explains?.length;
    if (r.dictHTML?.length) {
      c.body.replaceChildren(...r.dictHTML.map((d) => dictFrame(d)));
    } else if (hasWord) {
      c.body.replaceChildren(wordView(r));
    } else if (c.service.isAI && S().enableMarkdownRendering && !c.mdOff && c.state === 'done') {
      c.body.classList.add('md');
      c.body.innerHTML = markdown(r.translation || ''); // escaped in markdown()
    } else if (c.state === 'streaming') {
      c.streamText = document.createTextNode(r.translation || '');
      c.body.replaceChildren(c.streamText, h('span', { class: 'streaming-caret' }));
    } else {
      c.body.textContent = r.translation || '';
    }
    const main = () => c.result?.translation || (r.explains || []).map((e) => `${e.part} ${e.means.join('; ')}`).join('\n');
    c.tools.append(...[
      iconBtn('speaker', t('shortcut_play'), (e, b) => speak(main(), st.target || 'auto', b), 'small'),
      iconBtn('copy', t('shortcut_copy'), (e, b) => copy(main(), b), 'small'),
      iconBtn('compass', t('open_in_google'), () => openServiceLink(c), 'small'),
      c.service.isAI ? iconBtn('md', 'Markdown', () => { c.mdOff = !c.mdOff; renderResult(c); }, `small${c.mdOff ? '' : ' ok'}`) : null,
      iconBtn('replace', t('menu_translate_and_replace'), () => replaceText(main()), 'small'),
      S().enableAnki && (hasWord || r.dictHTML?.length) ? iconBtn('anki', t('anki.connect.add_button'), async (e, b) => {
        try {
          await ym.invoke('anki:addResult', { text: st.lastQueried, result: r });
          b.setIcon('check'); b.classList.add('ok'); b.title = t('anki.connect.added');
        } catch (err) { b.title = String(err.message).split(': ').pop(); b.style.color = '#e4433c'; }
      }, 'small') : null,
    ].filter(Boolean));
  }

  // MDict definitions render in a sandboxed frame: no scripts, styles stay inside it.
  function dictFrame(d) {
    const frame = h('iframe', { class: 'dict-frame', sandbox: 'allow-same-origin', title: d.title });
    const dark = document.documentElement.classList.contains('dark');
    frame.srcdoc = `<!DOCTYPE html><html><head><meta charset="utf-8"><style>html,body{margin:0;padding:0;font:14px 'Segoe UI','Microsoft YaHei UI',sans-serif;color:${dark ? '#eee' : '#1d1d1f'};background:transparent;overflow:hidden;word-break:break-word}img{max-width:100%}a{color:#0a74f0}</style></head><body>${d.html}</body></html>`;
    const fit = () => { try { frame.style.height = `${frame.contentDocument.documentElement.scrollHeight + 2}px`; resizeSoon(); } catch {} };
    frame.addEventListener('load', () => {
      fit();
      try {
        const doc = frame.contentDocument;
        doc.addEventListener('click', (ev) => {
          const a = ev.target.closest('a');
          if (!a) return;
          ev.preventDefault();
          if (a.dataset.entry) { textarea.value = a.dataset.entry; startQuery(a.dataset.entry); }
          else if (a.dataset.sound) new Audio(a.dataset.sound).play();
          else if (/^https?:/.test(a.href)) ym.invoke('shell:open', a.href);
        });
        new ResizeObserver(fit).observe(doc.body);
      } catch {}
    });
    return h('div', { class: 'dict-block' }, r0Title(d.title), frame);
  }
  const r0Title = (title) => h('div', { class: 'dict-title', text: title });

  function wordView(r) {
    const el = h('div', { class: 'word' });
    if (r.phonetics?.length) {
      el.append(h('div', { class: 'phonetics' }, ...r.phonetics.map((p) => h('span', { class: 'phonetic' }, p.label ? h('span', { text: p.label }) : null, h('span', { class: 'ipa', text: p.text.startsWith('/') || p.label === '拼' || !p.label ? p.text : `/${p.text}/` }), iconBtn('speaker', '', (e, b) => speak(st.lastQueried, st.detected, b, p.audio), 'small')))));
    }
    for (const ex of r.explains || []) el.append(h('div', { class: 'explain' }, h('span', { class: 'part', text: ex.part || '' }), h('span', { text: (ex.means || []).join('；') })));
    if (r.webTrans?.length) el.append(h('div', { class: 'explain' }, h('span', { class: 'part', text: '网络' }), h('span', { text: r.webTrans.join('；') })));
    if (r.forms?.length) el.append(h('div', { class: 'forms' }, ...r.forms.map((f) => h('span', {}, `${f.name} `, h('b', { text: f.value })))));
    if (r.examTypes?.length) el.append(h('div', { class: 'tags' }, ...r.examTypes.map((x) => h('span', { text: x }))));
    if (!r.explains?.length && r.translation) el.append(h('div', { text: r.translation }));
    return el;
  }

  function rebuildCards() {
    st.cards.clear();
    results.replaceChildren(...st.services.map((s) => { const c = card(s); st.cards.set(s.id, c); return c.el; }));
  }

  // ---------------------------------------------------------------- query
  function startQuery(raw) {
    const text = preprocess(raw ?? textarea.value);
    if (!text) return;
    st.queryId += 1;
    st.lastQueried = text;
    st.results = {};
    for (const c of st.cards.values()) {
      c.state = c.el.classList.contains('collapsed') ? 'idle' : 'loading';
      c.result = null;
      c.error = null;
      c.loading.style.display = c.state === 'loading' ? '' : 'none';
      c.body.textContent = '';
      c.tools.replaceChildren();
    }
    const only = [...st.cards.values()].filter((c) => c.state === 'loading').map((c) => c.service.id);
    if (only.length === st.cards.size) ym.invoke('query:run', { queryId: st.queryId, text, from: st.from, to: st.to });
    else for (const id of only) ym.invoke('query:run', { queryId: st.queryId, text, from: st.from, to: st.to, only: id });
    if (S().autoPlayAudio && /^[a-zA-Z' -]{1,40}$/.test(text) && YMLanguages.detect(text) === 'English') speak(text, 'English');
    resizeSoon();
  }

  function queryOne(c) {
    if (!st.lastQueried) return;
    c.state = 'loading';
    c.loading.style.display = '';
    c.body.textContent = '';
    ym.invoke('query:run', { queryId: st.queryId, text: st.lastQueried, from: st.from, to: st.to, only: c.service.id });
  }

  function requery() { if (st.lastQueried || textarea.value.trim()) startQuery(textarea.value || st.lastQueried); }

  ym.on('query:languages', ({ queryId, detected, target }) => {
    if (queryId !== st.queryId) return;
    st.detected = detected;
    st.target = target;
    renderLangBar();
  });
  ym.on('query:start', () => {});
  ym.on('query:stream', ({ queryId, id, translation }) => {
    const c = st.cards.get(id);
    if (!c || queryId !== st.queryId) return;
    const wasStreaming = c.state === 'streaming';
    c.state = 'streaming';
    c.result = { translation };
    if (wasStreaming) c.streamText.data = translation;
    else renderResult(c);
    resizeSoon();
  });
  let firstCopied = false;
  ym.on('query:result', ({ queryId, id, result, error }) => {
    const c = st.cards.get(id);
    if (!c || queryId !== st.queryId) return;
    c.loading.style.display = 'none';
    if (error) { c.state = 'error'; c.error = error; } else { c.state = 'done'; c.result = result; st.results[id] = result; }
    if (result?.detectedFrom && st.from === 'auto' && !st.detected) { st.detected = result.detectedFrom; renderLangBar(); }
    renderResult(c);
    if (!error && S().autoCopyFirstTranslatedText && !firstCopied && result.translation) { firstCopied = true; ym.invoke('clipboard:write', result.translation); }
    resizeSoon();
  });
  ym.on('query:finished', ({ queryId }) => {
    if (queryId !== st.queryId) return;
    firstCopied = false;
    const records = [...st.cards.values()].filter((c) => c.result).map((c) => ({ service: c.service.name, translation: c.result.translation }));
    refreshFav();
    ym.invoke('query:record', { text: st.lastQueried, from: st.detected, to: st.target, results: records });
  });

  // ---------------------------------------------------------------- actions
  async function copy(text, btn) {
    if (!text) return;
    await ym.invoke('clipboard:write', text);
    if (btn) { btn.setIcon('check'); btn.classList.add('ok'); setTimeout(() => { btn.setIcon('copy'); btn.classList.remove('ok'); }, 1100); }
  }

  function speak(text, lang, btn, audioURL) {
    if (!text) return;
    if (btn?.classList.contains('playing')) { YMTTS.stop(); return; }
    document.querySelectorAll('.icon-btn.playing').forEach((b) => b.classList.remove('playing'));
    btn?.classList.add('playing');
    YMTTS.speak(text, lang, { audioURL, done: () => btn?.classList.remove('playing') });
  }

  function openGoogle() { ym.invoke('shell:open', `https://www.google.com/search?q=${encodeURIComponent(textarea.value.trim())}`); }
  function openEudic() { ym.invoke('shell:open', `eudic://dict/${encodeURIComponent(textarea.value.trim())}`); }
  function openBing() { ym.invoke('shell:open', `https://cn.bing.com/dict/search?q=${encodeURIComponent(textarea.value.trim())}`); }
  function openServiceLink(c) {
    const q = encodeURIComponent(st.lastQueried);
    const links = {
      Google: `https://translate.google.com/?sl=auto&tl=${YMLanguages.byId[st.target]?.code || 'zh-CN'}&text=${q}&op=translate`,
      DeepL: `https://www.deepl.com/translator#auto/${(YMLanguages.byId[st.target]?.code || 'zh').split('-')[0]}/${q}`,
      Bing: `https://www.bing.com/translator?text=${q}`,
      Youdao: `https://www.youdao.com/result?word=${q}&lang=en`,
      Baidu: `https://fanyi.baidu.com/#auto/zh/${q}`,
    };
    ym.invoke('shell:open', links[c.service.type] || `https://www.google.com/search?q=${q}`);
  }
  // Hides this window, refocuses the app the text came from and pastes over its selection.
  function replaceText(text) { if (text) ym.invoke('query:replace', text); }

  function quickMenu(anchor) {
    const s = S();
    const items = [
      { value: 'autoQuerySelectedText', label: t('auto_query_selected_text'), checked: s.autoQuerySelectedText },
      { value: 'autoCopyFirstTranslatedText', label: t('auto_copy_first_translated_text'), checked: s.autoCopyFirstTranslatedText },
      { value: 'autoPlayAudio', label: t('setting.general.voice.auto_play_word_audio'), checked: s.autoPlayAudio },
      { value: 'enableMarkdownRendering', label: t('setting.general.display.enable_markdown_rendering'), checked: s.enableMarkdownRendering },
      { separator: true },
      { value: '__services', label: `${t('service')}…` },
      { value: '__settings', label: `${t('setting_general') === '通用' ? '设置' : 'Settings'}…` },
    ];
    YM.popupMenu(anchor, items, (v) => {
      if (v === '__services') ym.invoke('settings:open', 'service');
      else if (v === '__settings') ym.invoke('settings:open');
      else YM.setSetting(v, !S()[v]);
    }, { align: 'right' });
  }

  async function historyMenu(anchor) {
    const list = (await ym.invoke('history:list')).slice(0, 15);
    const items = list.length ? list.map((r) => ({ value: r.text, label: r.text.length > 36 ? `${r.text.slice(0, 36)}…` : r.text })) : [{ value: '', label: t('win.history.empty'), disabled: true }];
    YM.popupMenu(anchor, items, (v) => { if (v) { textarea.value = v; startQuery(v); } }, { align: 'right' });
  }

  // ---------------------------------------------------------------- input behaviour
  let typingTimer;
  textarea.addEventListener('input', () => {
    clearBtn.classList.toggle('show', Boolean(textarea.value));
    autoGrow();
    if (S().autoQueryWhenTextChanged) { clearTimeout(typingTimer); typingTimer = setTimeout(() => startQuery(), 700); }
  });
  textarea.addEventListener('paste', () => { if (S().autoQueryPastedText) setTimeout(() => startQuery(), 30); });
  textarea.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); startQuery(); }
  });
  clearBtn.addEventListener('click', () => clearInput());
  function autoGrow() {
    textarea.style.height = 'auto';
    textarea.style.height = `${Math.min(220, Math.max(64, textarea.scrollHeight))}px`;
    resizeSoon();
  }
  function clearInput() { textarea.value = ''; st.detected = null; renderLangBar(); autoGrow(); textarea.focus(); }
  function clearAll() {
    clearInput();
    st.lastQueried = '';
    ym.invoke('query:cancel');
    for (const c of st.cards.values()) { c.result = null; c.state = 'idle'; c.loading.style.display = 'none'; c.body.textContent = ''; c.tools.replaceChildren(); }
    resizeSoon();
  }

  // In-app shortcuts (Mac "应用内" scope).
  document.addEventListener('keydown', (e) => {
    if (document.querySelector('.ym-menu')) return;
    if (e.key === 'Escape') { if (!st.pinned) ym.invoke('query:hide'); return; }
    const acc = YM.eventAccelerator(e);
    if (!acc) return;
    const map = S().shortcuts;
    const match = Object.entries(map).find(([, v]) => v && YM.normalizeAccelerator(v) === acc);
    if (!match) {
      if (acc === 'Ctrl+,') { e.preventDefault(); ym.invoke('settings:open'); }
      return;
    }
    const [action] = match;
    const handlers = {
      focus: () => { textarea.focus(); textarea.select(); },
      clearInput, clearAll,
      copy: () => copy(textarea.value),
      copyFirstResult: () => { const first = [...st.cards.values()].find((c) => c.result?.translation); if (first) copy(first.result.translation); },
      play: () => speak(textarea.value, st.detected || 'auto', speakBtn),
      retry: () => requery(),
      toggle: () => swapLanguages(),
      pin: () => titlebar.querySelector('.pin')?.click(),
      hide: () => ym.invoke('query:hide'),
      increaseFontSize: () => YM.setSetting('fontSizeIndex', Math.min(4, (S().fontSizeIndex || 1) + 1)),
      decreaseFontSize: () => YM.setSetting('fontSizeIndex', Math.max(0, (S().fontSizeIndex || 1) - 1)),
      google: openGoogle, eudic: openEudic, bingDict: openBing,
    };
    if (handlers[action]) { e.preventDefault(); handlers[action](); }
  });

  // ---------------------------------------------------------------- sizing
  let resizeRaf;
  let lastContentHeight;
  function updateAutoSize() {
    document.body.classList.toggle('auto-height', type === 'mini' || (type === 'fixed' && S().fixedWindowPosition !== 'right'));
    lastContentHeight = undefined;
    resizeSoon();
  }

  function resizeSoon() {
    if (resizeRaf || !document.body.classList.contains('auto-height')) return;
    resizeRaf = requestAnimationFrame(() => {
      resizeRaf = null;
      if (!document.body.classList.contains('auto-height')) return;
      const contentH = titlebar.offsetHeight + [...scroll.children].reduce((a, el) => a + el.offsetHeight + 8, 0) + 12;
      if (contentH === lastContentHeight) return;
      lastContentHeight = contentH;
      ym.invoke('query:resize', contentH);
    });
  }
  new ResizeObserver(resizeSoon).observe(results);
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) updateAutoSize();
  });

  // Pinned window fades while the pointer is over it and another app is active.
  document.addEventListener('mouseenter', () => { if (st.pinned && S().pinnedWindowFadesOnHover && !document.hasFocus()) ym.invoke('query:fade', true); });
  document.addEventListener('mouseleave', () => ym.invoke('query:fade', false));
  window.addEventListener('focus', () => ym.invoke('query:fade', false));

  // ---------------------------------------------------------------- incoming
  ym.on('query:set', async ({ text, autoQuery, selectAll, from }) => {
    if (text !== undefined && (text || !S().keepPrevResultWhenEmpty || !st.lastQueried)) {
      if (text || autoQuery === false) textarea.value = text;
    }
    st.ocrLang = from || null;
    autoGrow();
    renderLangBar();
    textarea.focus();
    if (selectAll) textarea.select();
    if (autoQuery && text) startQuery(text);
    else if (!text && S().clearInput) clearAll();
  });
  ym.on('query:ocr-start', () => {
    textarea.value = '';
    results.prepend(h('div', { class: 'qcard ocr-progress' }, h('span', { class: 'loading' }, h('i'), h('i'), h('i')), h('span', { text: t('ocr_processing') === 'ocr_processing' ? '正在识别文字…' : t('ocr_processing') })));
  });
  ym.on('query:ocr-error', (msg) => { results.querySelector('.ocr-progress')?.remove(); textarea.value = ''; textarea.placeholder = msg; });
  ym.on('query:pinned', (p) => { st.pinned = p; titlebar.querySelector('.pin')?.classList.toggle('on', p); });
  ym.on('services:changed', async () => { await loadServices(); rebuildCards(); if (st.lastQueried) startQuery(st.lastQueried); });
  ym.on('prompts:changed', () => { for (const c of st.cards.values()) renderChips(c); });
  document.addEventListener('ym-setting', (e) => {
    if (/QuickLink|showQuickActionButton|showOCRMenuItems/.test(e.detail.key)) buildTitlebar();
    if (e.detail.key === 'windowConfig') applyWindowConfig();
    if (e.detail.key === 'fixedWindowPosition' || e.detail.key === 'maxWindowHeightPercentage') updateAutoSize();
    if (e.detail.key === 'ocrService' || e.detail.key === 'ocrSwitcherServiceIDs') refreshOCRChip();
  });
  document.addEventListener('ym-theme', () => { buildTitlebar(); renderLangBar(); });

  async function start() {
    await YM.init();
    document.body.append(titlebar, scroll, h('div', { class: 'window-edge' }));
    updateAutoSize();
    buildTitlebar();
    applyWindowConfig();
    refreshOCRChip();
    ym.on('models:changed', refreshOCRChip);
    ym.on('ocr:switcherChanged', refreshOCRChip);
    await loadServices();
    rebuildCards();
    renderLangBar();
    autoGrow();
    textarea.focus();
    // Keep the OCR progress card in step: it goes when text arrives.
    ym.on('query:set', () => results.querySelector('.ocr-progress')?.remove());
  }
  document.addEventListener('DOMContentLoaded', start);
})();
