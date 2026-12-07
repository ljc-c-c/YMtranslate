// Settings pages. Simple pages are data (cards of rows), so the search index reads the same
// definitions the pages are drawn from. Larger pages live in pages-extra.js.
/* global YM, YMLanguages, YMSettings, YMPagesExtra */
(function () {
  const { h, t } = YM;
  const X = () => window.YMSettings;
  const S = () => YM.state.settings;

  const langOptions = (withAuto = false) => YMLanguages.list.filter((l) => withAuto || l.id !== 'auto').map((l) => ({ value: l.id, label: YM.langName(l.id), badge: () => YM.langBadge(l.id) }));
  const opts = (pairs) => pairs.map(([value, key]) => ({ value, label: t(key) }));

  // ------------------------------------------------------------ data pages
  const DATA = {
    query: [
      { title: 'setting.general.auto_query.header', rows: [
        { type: 'toggle', key: 'autoQuerySelectedText', glyph: 'autoQuerySelected', tint: 'peach', title: 'auto_query_selected_text' },
        { type: 'toggle', key: 'autoQueryOCRText', glyph: 'autoQueryOCR', tint: 'green', title: 'auto_query_ocr_text' },
        { type: 'toggle', key: 'autoQueryPastedText', glyph: 'autoQueryPasted', tint: 'blue', title: 'auto_query_pasted_text' },
        { type: 'toggle', key: 'autoQueryWhenTextChanged', glyph: 'autoQueryTyping', tint: 'purple', title: 'auto_query_when_text_changed' },
      ] },
      { title: 'setting.query.card.voice', rows: [
        { type: 'toggle', key: 'autoPlayAudio', glyph: 'autoPlay', tint: 'pink', title: 'setting.general.voice.auto_play_word_audio' },
        { type: 'picker', key: 'englishPronunciation', glyph: 'pronunciation', tint: 'indigo', title: 'setting.general.voice.english_pronunciation', options: () => [{ value: 'us', label: t('american_pronunciation') === 'american_pronunciation' ? '美音' : t('american_pronunciation') }, { value: 'uk', label: t('british_pronunciation') === 'british_pronunciation' ? '英音' : t('british_pronunciation') }] },
      ] },
      { title: 'setting.general.input.header', rows: [
        { type: 'toggle', key: 'clearInput', glyph: 'clearInput', tint: 'red', title: 'clear_input_when_translating' },
        { type: 'toggle', key: 'keepPrevResultWhenEmpty', glyph: 'keepResult', tint: 'slate', title: 'keep_prev_result_when_selected_text_is_empty' },
        { type: 'toggle', key: 'selectQueryTextWhenWindowActivate', glyph: 'selectOnActivate', tint: 'teal', title: 'select_query_text_when_window_activate' },
      ] },
      { title: 'setting.general.auto_copy.header', rows: [
        { type: 'toggle', key: 'autoCopySelectedText', glyph: 'autoCopySelected', tint: 'blue', title: 'auto_copy_selected_text' },
        { type: 'toggle', key: 'autoCopyOCRText', glyph: 'autoCopyOCR', tint: 'green', title: 'auto_copy_ocr_text' },
        { type: 'toggle', key: 'autoCopyFirstTranslatedText', glyph: 'autoCopyResult', tint: 'amber', title: 'auto_copy_first_translated_text' },
      ] },
      { title: 'setting.advance.header.query_text_processing', footer: 'setting.advance.footer.query_text_processing_desc', rows: [
        { type: 'toggle', key: 'replaceNewlineWithSpace', glyph: 'newline', tint: 'blue', title: 'setting.advance.automatically_replace_newline_with_space' },
        { type: 'toggle', key: 'automaticallyRemoveCodeCommentSymbols', glyph: 'codeComment', tint: 'teal', title: 'setting.advance.automatically_remove_code_comment_symbols' },
        { type: 'toggle', key: 'automaticWordSegmentation', glyph: 'splitWords', tint: 'purple', title: 'setting.advance.automatically_split_words' },
      ] },
    ],
    selection: [
      { title: 'setting.advance.mouse_select_query.header', rows: [
        { type: 'toggle', key: 'autoShowQueryIcon', glyph: 'queryIcon', tint: 'purple', title: 'setting.advance.auto_show_query_icon' },
        { type: 'toggle', key: 'clickQuery', glyph: 'clickQuery', tint: 'green', title: 'setting.advance.click_icon_query_info' },
        { type: 'picker', key: 'queryIconExcludedLanguage', glyph: 'excludedLanguage', tint: 'indigo', title: 'setting.advance.auto_show_query_icon.condition.language', options: () => langOptions(false) },
        { type: 'stepper', key: 'queryIconMinTextLength', glyph: 'textLength', tint: 'cyan', title: 'setting.advance.auto_show_query_icon.condition.min_length', subtitle: 'setting.advance.auto_show_query_icon.condition.desc', min: 0, max: 50 },
      ] },
      { title: 'setting.advance.header.text_selection_and_replacement', rows: [
        { type: 'toggle', key: 'enableForceGetSelectedText', glyph: 'forceGetText', tint: 'blue', title: 'setting.advance.enable_force_get_selected_text', subtitle: 'setting.advance.enable_force_get_selected_text_desc' },
        { type: 'toggle', key: 'preferUIAutomation', glyph: 'appleScript', tint: 'peach', title: 'win.selection.uia.title', subtitle: 'win.selection.uia.subtitle' },
        { type: 'toggle', key: 'enableCompatibilityReplace', glyph: 'compatReplace', tint: 'purple', title: 'setting.advance.enable_compatibility_replace', subtitle: 'setting.advance.enable_compatibility_replace_desc' },
        { type: 'toggle', key: 'autoSelectAllTextFieldText', glyph: 'selectAll', tint: 'red', title: 'setting.advance.auto_select_all_text_field_text', subtitle: 'setting.advance.auto_select_all_text_field_text_desc' },
      ] },
    ],
    ocr: [
      { title: 'setting.ocr.card.recognition', rows: [
        { type: 'toggle', key: 'enableYoudaoOCR', glyph: 'youdaoOCR', tint: 'red', title: 'setting.advance.enable_youdao_ocr', subtitle: 'setting.advance.enable_youdao_ocr_desc' },
        { type: 'toggle', key: 'enableOCRTextNormalization', glyph: 'ocrNormalize', tint: 'blue', title: 'setting.advance.enable_ocr_text_normalization', subtitle: 'setting.advance.enable_ocr_text_normalization_desc' },
        { type: 'ocrLanguage', key: 'ocrLanguage', glyph: 'globe', tint: 'teal', title: 'win.ocr.lang.title', subtitle: 'win.ocr.lang.subtitle' },
      ] },
      { title: 'setting.ocr.card.interface', rows: [
        { type: 'toggle', key: 'showOCRMenuItems', glyph: 'ocrMenu', tint: 'peach', title: 'setting.advance.show_ocr_menu_items', subtitle: 'setting.advance.show_ocr_menu_items_desc' },
        { type: 'toggle', key: 'isScreenshotTipLayerHidden', glyph: 'tipLayer', tint: 'amber', title: 'setting.advance.hide_screenshot_tip_layer', subtitle: 'setting.advance.hide_screenshot_tip_layer_desc' },
        { type: 'link', glyph: 'textScan', tint: 'blue', title: 'setting.ocr.services_link', to: ['service', null, 'ocr'] },
        { type: 'openOCR', glyph: 'scOCRWindow', tint: 'teal', title: 'win.ocr.preview.title', channel: 'ocr-preview:open' },
        { type: 'openOCR', glyph: 'pageOCR', tint: 'indigo', title: 'ocr_history.title', channel: 'ocr-history:open' },
      ] },
    ],
    window: [
      { title: 'setting.window.card.types', rows: [
        { type: 'picker', key: 'mouseSelectTranslateWindowType', glyph: 'mouseWindow', tint: 'blue', title: 'setting.advance.window.mouse_select_translate_window_type', options: () => opts([['mini', 'mini_window'], ['fixed', 'fixed_window'], ['main', 'main_window']]) },
        { type: 'picker', key: 'shortcutSelectTranslateWindowType', glyph: 'keyboardWindow', tint: 'green', title: 'setting.advance.window.shortcut_select_translate_window_type', options: () => opts([['mini', 'mini_window'], ['fixed', 'fixed_window'], ['main', 'main_window']]) },
      ] },
      { title: 'setting.window.card.position', rows: [
        { type: 'picker', key: 'fixedWindowPosition', glyph: 'fixedPosition', tint: 'peach', title: 'setting.advance.window.fixed_window_position', options: () => opts([['right', 'fixed_window_position_right'], ['mouse', 'fixed_window_position_mouse'], ['center', 'fixed_window_position_center'], ['former', 'fixed_window_position_former']]) },
        { type: 'picker', key: 'miniWindowPosition', glyph: 'miniPosition', tint: 'purple', title: 'setting.advance.window.mini_window_position', options: () => opts([['mouse', 'fixed_window_position_mouse'], ['center', 'fixed_window_position_center'], ['former', 'fixed_window_position_former']]) },
        { type: 'toggle', key: 'ocrWindowFollowsMouse', glyph: 'followMouse', tint: 'teal', title: 'setting.advance.window.ocr_window_follows_mouse', subtitle: 'setting.advance.window.ocr_window_follows_mouse_desc' },
      ] },
      { title: 'setting.window.card.behavior', rows: [
        { type: 'toggle', key: 'pinWindowWhenDisplayed', glyph: 'pinWindow', tint: 'red', title: 'setting.advance.pin_window_when_showing' },
        { type: 'toggle', key: 'pinnedWindowFadesOnHover', glyph: 'fadeHover', tint: 'indigo', title: 'setting.advance.window.pinned_window_fades_on_hover', subtitle: 'setting.advance.window.pinned_window_fades_on_hover_desc' },
        { type: 'toggle', key: 'hideMainWindow', glyph: 'hideMain', tint: 'slate', title: 'setting.advance.hide_main_window' },
        { type: 'picker', key: 'maxWindowHeightPercentage', glyph: 'maxHeight', tint: 'cyan', title: 'setting.advance.window.max_height_percentage', options: () => [0.5, 0.6, 0.7, 0.8, 0.9, 1].map((v) => ({ value: v, label: `${Math.round(v * 100)}%` })) },
      ] },
      { title: 'setting.general.quick_link.header', rows: [
        { type: 'toggle', key: 'showGoogleQuickLink', glyph: 'linkGoogle', tint: 'blue', title: 'show_google_quick_link' },
        { type: 'toggle', key: 'showEudicQuickLink', glyph: 'linkEudic', tint: 'indigo', title: 'show_eudic_quick_link' },
        { type: 'toggle', key: 'showBingDictQuickLink', glyph: 'linkDictionary', tint: 'cocoa', title: 'win.link.bing' },
        { type: 'toggle', key: 'showQuickActionButton', glyph: 'linkSettings', tint: 'slate', title: 'show_setting_quick_link' },
      ] },
    ],
    privacy: [
      { title: 'privacy_statement', rows: [{ type: 'text', key: 'privacy_statement_content' }] },
      { title: 'setting.privacy.card.data', rows: [
        { type: 'toggle', key: 'localAutoSave', glyph: 'localSave', tint: 'blue', title: 'setting.privacy.local_auto_save', subtitle: 'setting.privacy.local_auto_save.description' },
      ] },
    ],
    advanced: [
      { title: 'setting.advanced.card.experimental', rows: [
        { type: 'toggle', key: 'enableBetaFeature', glyph: 'beta', tint: 'blue', title: 'setting.advance.enable_beta_feature' },
      ] },
      { title: 'setting.advance.header.http_server', rows: [
        { type: 'toggle', key: 'enableHTTPServer', glyph: 'httpServer', tint: 'green', title: 'setting.advance.enable_http_server' },
        { type: 'port', key: 'httpPort', glyph: 'httpPort', tint: 'teal', title: 'setting.advance.http_port', subtitle: 'setting.advance.http_port_desc' },
      ] },
    ],
  };

  const TOGGLE_KEYS = (page) => DATA[page].flatMap((c) => c.rows).filter((r) => r.type === 'toggle').map((r) => r.key);

  function buildRow(spec) {
    const x = X();
    switch (spec.type) {
      case 'toggle': return x.toggleRow(spec);
      case 'picker': return x.pickerRow({ ...spec, options: spec.options() });
      case 'link': return x.row({ glyph: spec.glyph, tint: spec.tint, title: t(spec.title), control: h('span', { text: '›', style: { fontSize: '18px', color: 'var(--text-3)' } }), onTap: () => x.go(...spec.to) });
      case 'text': return h('div', { class: 'row-block', style: { whiteSpace: 'pre-wrap', fontSize: '12px', lineHeight: '1.6', color: 'var(--text-2)', userSelect: 'text' }, text: t(spec.key) });
      case 'stepper': {
        const input = h('input', { class: 'field small', type: 'number', min: spec.min, max: spec.max, value: S()[spec.key] });
        input.addEventListener('change', async () => {
          const v = Math.max(spec.min, Math.min(spec.max, Number(input.value) || 0));
          input.value = v;
          await YM.setSetting(spec.key, v);
          x.feedback('updated', t(spec.title));
        });
        return x.row({ glyph: spec.glyph, tint: spec.tint, title: t(spec.title), subtitle: spec.subtitle ? t(spec.subtitle) : null, control: input });
      }
      case 'port': {
        const input = h('input', { class: 'field small', type: 'number', min: 1024, max: 65535, value: S()[spec.key] });
        input.addEventListener('change', async () => { await YM.setSetting(spec.key, Number(input.value) || 8080); x.feedback('updated', t(spec.title)); });
        return x.row({ glyph: spec.glyph, tint: spec.tint, title: t(spec.title), subtitle: t(spec.subtitle), control: input });
      }
      case 'openOCR':
        return x.row({ glyph: spec.glyph, tint: spec.tint, title: t(spec.title),
          onTap: () => window.ym.invoke(spec.channel), control: h('span', { text: '›' }) });
      case 'ocrLanguage': {
        const p = x.picker([{ value: 'auto', label: t('auto_detect') === 'auto_detect' ? '自动（跟随系统语言）' : t('auto_detect') }], S().ocrLanguage, async (v) => { await YM.setSetting('ocrLanguage', v); x.feedback('updated', t(spec.title)); });
        window.ym.invoke('ocr:languages').then((list) => p.setOptions([{ value: 'auto', label: '自动（跟随系统语言）' }, ...list.map((l) => ({ value: l.tag, label: l.name }))]));
        return x.row({ glyph: spec.glyph, tint: spec.tint, title: t(spec.title), subtitle: t(spec.subtitle), control: p });
      }
      default: return null;
    }
  }

  function dataPage(pageId, ctx) {
    const x = X();
    const cards = DATA[pageId].map((c, i) => x.card({ title: c.title, footer: c.footer, order: i + 1, rows: c.rows.map(buildRow) }));
    const keys = TOGGLE_KEYS(pageId);
    const accessory = keys.length > 1 ? x.enabledChip(keys, YMSettings.PAGES[pageId].tint) : null;
    return x.page(pageId, accessory, ...cards);
  }

  // ------------------------------------------------------------ general
  function appearancePreview(kind) {
    const mk = (bg, line, bar) => h('div', { class: 'inner', style: { background: bg } },
      h('div', { style: { position: 'absolute', left: '6px', top: '5px', display: 'flex', gap: '2px' } }, ...['#ff5f57', '#febc2e', '#28c840'].map((c) => h('i', { style: { width: '4px', height: '4px', borderRadius: '2px', background: c } }))),
      h('div', { style: { position: 'absolute', left: '7px', right: '9px', top: '15px', height: '3px', borderRadius: '2px', background: line } }),
      h('div', { style: { position: 'absolute', left: '7px', right: '18px', top: '22px', height: '3px', borderRadius: '2px', background: line } }),
      h('div', { style: { position: 'absolute', left: '7px', width: '26px', top: '30px', height: '3px', borderRadius: '2px', background: bar } }));
    if (kind === 'light') return mk('#f2f2f4', '#cfcfd4', '#0a74f0');
    if (kind === 'dark') return mk('#2a292c', '#5a595e', '#0a84ff');
    const wrap = h('div', { class: 'inner' });
    const l = mk('#f2f2f4', '#cfcfd4', '#0a74f0');
    const d = mk('#2a292c', '#5a595e', '#0a84ff');
    d.style.clipPath = 'inset(0 0 0 50%)';
    wrap.append(l, d);
    return wrap;
  }

  function themePreview(kind) {
    if (kind === 'mangaInk') {
      return h('div', { class: 'inner', style: { background: '#f4efe2' } },
        h('div', { style: { position: 'absolute', left: '8px', top: '8px', right: '12px', bottom: '10px', borderRadius: '5px', background: '#fffdf6', border: '1.5px solid #121212', boxShadow: '2px 2px 0 #121212' } }),
        h('div', { style: { position: 'absolute', left: '13px', top: '15px', width: '26px', height: '3px', background: '#121212', borderRadius: '2px' } }),
        h('div', { style: { position: 'absolute', left: '13px', top: '22px', width: '18px', height: '3px', background: '#ff4a24', borderRadius: '2px' } }));
    }
    return h('div', { class: 'inner', style: { background: 'linear-gradient(#f5f5f7, #ebebef)' } },
      h('div', { style: { position: 'absolute', left: '8px', top: '8px', right: '12px', bottom: '10px', borderRadius: '6px', background: '#fff', boxShadow: '0 1px 3px rgba(0,0,0,.12)' } }),
      h('div', { style: { position: 'absolute', left: '13px', top: '15px', width: '26px', height: '3px', background: '#c9c9ce', borderRadius: '2px' } }),
      h('div', { style: { position: 'absolute', left: '13px', top: '22px', width: '18px', height: '3px', background: '#0a74f0', borderRadius: '2px' } }));
  }

  function choiceTiles(items, value, onPick) {
    const wrap = h('div', { class: 'choice-tiles' });
    const els = items.map((it) => {
      const el = h('button', { class: `choice${it.value === value ? ' selected' : ''}` }, h('div', { class: 'preview' }, it.preview()), h('span', { class: 'label', text: it.label }));
      el.addEventListener('click', (e) => {
        e.stopPropagation();
        if (it.value === value) return;
        value = it.value;
        els.forEach((x2, i) => x2.classList.toggle('selected', items[i].value === value));
        onPick(value);
      });
      return el;
    });
    wrap.append(...els);
    return wrap;
  }

  function generalPage() {
    const x = X();
    const detect = x.pickerRow({ key: 'languageDetectOptimize', glyph: 'detectLanguage', tint: 'purple', title: 'setting.general.language.language_detect_optimize', options: opts([['none', 'language_detect_optimize_none'], ['baidu', 'language_detect_optimize_baidu'], ['google', 'language_detect_optimize_google']]) });
    const first = x.pickerRow({ key: 'firstLanguage', glyph: 'firstLanguage', tint: 'blue', title: 'setting.general.language.first_language', options: langOptions(false) });
    const second = x.pickerRow({ key: 'secondLanguage', glyph: 'secondLanguage', tint: 'peach', title: 'setting.general.language.second_language', options: langOptions(false) });

    const ui = x.pickerRow({ key: 'uiLanguage', glyph: 'globe', tint: 'blue', title: 'setting.general.language', options: [{ value: 'zh', label: '简体中文' }, { value: 'en', label: 'English' }] });
    const appearance = x.row({ glyph: 'appearance', tint: 'indigo', title: t('setting.general.appearance.light_dark_appearance'), control: choiceTiles([
      { value: 'system', label: t('appearanceType_followSystem'), preview: () => appearancePreview('system') },
      { value: 'light', label: t('appearanceType_light'), preview: () => appearancePreview('light') },
      { value: 'dark', label: t('appearanceType_dark'), preview: () => appearancePreview('dark') },
    ], S().appearance, (v) => { YM.setSetting('appearance', v); x.feedback('updated', t('setting.general.appearance.light_dark_appearance')); }) });
    const theme = x.row({ glyph: 'preview', tint: 'peach', title: t('setting.general.appearance.theme'), subtitle: t('setting.general.appearance.theme.subtitle'), control: choiceTiles([
      { value: 'standard', label: t('appTheme_classic'), preview: () => themePreview('standard') },
      { value: 'mangaInk', label: t('appTheme_mangaInk'), preview: () => themePreview('mangaInk') },
    ], S().appTheme, (v) => { YM.setSetting('appTheme', v); x.feedback('updated', t('setting.general.appearance.theme')); }) });
    const md = x.toggleRow({ key: 'enableMarkdownRendering', glyph: 'markdown', tint: 'teal', title: 'setting.general.display.enable_markdown_rendering', subtitle: 'setting.general.display.enable_markdown_rendering.description' });

    const slider = h('input', { class: 'slider', type: 'range', min: 0, max: 4, step: 1, value: S().fontSizeIndex });
    const preview = h('div', { style: { textAlign: 'center', padding: '6px 14px 16px', fontSize: `${14 * [0.9, 1, 1.1, 1.2, 1.35][S().fontSizeIndex]}px`, transition: 'font-size .25s var(--spring-spring)' }, text: t('setting.general.font.preview_sample') });
    slider.addEventListener('input', () => { preview.style.fontSize = `${14 * [0.9, 1, 1.1, 1.2, 1.35][slider.value]}px`; });
    slider.addEventListener('change', () => { YM.setSetting('fontSizeIndex', Number(slider.value)); x.feedback('updated', t('setting.general.font.font_size.label')); });
    const fontRow = x.row({ glyph: 'fontSize', tint: 'peach', title: t('setting.general.font.font_size.label'), control: h('div', { class: 'slider-row' }, h('span', { text: t('small') }), h('div', {}, slider, h('div', { class: 'ticks' }, h('i'), h('i'), h('i'), h('i'), h('i'))), h('span', { text: t('large'), style: { fontSize: '17px' } })) });

    const launch = x.toggleRow({ key: 'launchAtStartup', glyph: 'launch', tint: 'green', title: 'win.startup' });
    const autoUpdate = x.toggleRow({ key: 'autoCheckUpdates', glyph: 'autoUpdate', tint: 'blue', title: 'update.auto_check', subtitle: 'update.auto_check.subtitle' });
    const hideTray = x.toggleRow({ key: 'hideMenuBarIcon', glyph: 'menuBarHide', tint: 'red', title: 'win.tray.hide', subtitle: null, onChange: async (v) => {
      if (v && !S().shortcuts.inputTranslate && !S().shortcuts.selectTranslate) { x.feedback('shortcutConflict', '', t('refuse_hide_menu_bar_icon_msg').split('\n')[0]); }
      await YM.setSetting('hideMenuBarIcon', v);
    } });
    const trayIcon = x.pickerRow({ key: 'menuBarIcon', glyph: 'menuBarIcon', tint: 'slate', title: 'win.tray.icon', options: [{ value: 'rounded', label: '圆角' }, { value: 'square', label: '方形' }] });

    return x.page('general', null,
      x.card({ title: 'setting.general.query_language.header', order: 1, rows: [first, second, detect] }),
      x.card({ title: 'setting.general.card.interface', order: 2, rows: [ui, appearance, theme, md] }),
      x.card({ title: 'setting.general.font.header', footer: 'hints_keyboard_shortcuts_font_size', order: 3, rows: [h('div', {}, fontRow, preview)] }),
      x.card({ title: 'setting.general.card.system', order: 4, rows: [launch, autoUpdate, hideTray, trayIcon] }));
  }

  // ------------------------------------------------------------ registry
  const pages = {
    general: generalPage,
    query: (c) => dataPage('query', c),
    selection: (c) => dataPage('selection', c),
    ocr: (c) => dataPage('ocr', c),
    window: (c) => dataPage('window', c),
    privacy: (c) => dataPage('privacy', c),
    advanced: (c) => dataPage('advanced', c),
  };

  function buildIndex(add, PAGES) {
    for (const [id, p] of Object.entries(PAGES)) add(id, t(p.titleKey), p.glyph, { isPage: true });
    for (const [id, cards] of Object.entries(DATA)) {
      for (const c of cards) for (const r of c.rows) if (r.title) add(id, t(r.title), r.glyph);
    }
    const general = [['setting.general.language.first_language', 'firstLanguage'], ['setting.general.language.second_language', 'secondLanguage'], ['setting.general.language.language_detect_optimize', 'detectLanguage'], ['setting.general.language', 'globe'], ['setting.general.appearance.light_dark_appearance', 'appearance'], ['setting.general.appearance.theme', 'preview'], ['setting.general.display.enable_markdown_rendering', 'markdown'], ['setting.general.font.font_size.label', 'fontSize'], ['win.startup', 'launch'], ['update.auto_check', 'autoUpdate'], ['win.tray.hide', 'menuBarHide'], ['win.tray.icon', 'menuBarIcon']];
    for (const [k, g] of general) add('general', t(k), g);
    window.YMPagesExtra?.buildIndex(add);
  }

  window.YMPages = new Proxy(pages, {
    get(target, prop) {
      if (prop === 'buildIndex') return buildIndex;
      return target[prop] || window.YMPagesExtra?.[prop];
    },
  });
  window.YMPageHelpers = { langOptions, opts, choiceTiles };
})();
