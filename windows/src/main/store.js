// Settings and local data, kept as JSON files in the user data folder.
// Keys mirror the Mac app's Defaults keys so both versions read the same way.
const { app } = require('electron');
const fs = require('fs');
const path = require('path');
const { EventEmitter } = require('events');

// Same default list as the Mac app (LocalStorage.defaultServiceTypeIDs), plus Google and Bing.
// Bilibili translation (keyless, Index-Translate) first, then the Mac app's defaults plus Google and Bing.
const DEFAULT_SERVICES = ['BilibiliTranslate', 'Youdao', 'Google', 'Bing'];
// Earlier default lists, for the migrations below.
const DEFAULT_SERVICES_1_5_0 = ['BilibiliTranslate', 'Youdao', 'DeepL', 'BuiltInAI', 'Google', 'Bing'];

const defaults = {
  // General
  firstLanguage: 'Simplified-Chinese',
  secondLanguage: 'English',
  languageDetectOptimize: 'none', // none | baidu | google
  uiLanguage: 'zh', // zh | en
  appearance: 'system', // system | light | dark
  appTheme: 'standard', // standard | mangaInk
  enableMarkdownRendering: true,
  fontSizeIndex: 1, // 0..4 → 0.9 .. 1.4
  launchAtStartup: false,
  autoCheckUpdates: true,
  skippedUpdateVersion: '',
  hideMenuBarIcon: false,

  // Query
  autoQuerySelectedText: true,
  autoQueryOCRText: true,
  autoQueryPastedText: false,
  autoQueryWhenTextChanged: false,
  autoPlayAudio: false,
  clearInput: false,
  keepPrevResultWhenEmpty: true,
  selectQueryTextWhenWindowActivate: false,
  autoCopySelectedText: false,
  autoCopyOCRText: false,
  autoCopyFirstTranslatedText: false,
  replaceNewlineWithSpace: false,
  englishPronunciation: 'us',
  preferYoudaoTTSForEnglishWord: true,
  automaticallyRemoveCodeCommentSymbols: true,
  automaticWordSegmentation: true,

  // Selection
  autoShowQueryIcon: true,
  clickQuery: false,
  queryIconExcludedLanguage: 'Simplified-Chinese',
  queryIconMinTextLength: 0,
  enableForceGetSelectedText: true,
  preferUIAutomation: true,
  enableCompatibilityReplace: false,
  autoSelectAllTextFieldText: false,

  // OCR
  enableYoudaoOCR: true,
  showOCRMenuItems: true,
  isScreenshotTipLayerHidden: false,
  enableOCRTextNormalization: true,
  ocrService: 'localGeneral', // localGeneral | localManga | youdao | CustomOCR#id | BobPlugin#id
  // OpenAI-compatible vision models added for OCR only: { id, name, endpoint, apiKey, model }.
  customOCRProfiles: [],
  ocrHistoryLimit: 100,
  ocrSwitcherServiceIDs: [],
  previousPromptModeBeforeMangaOCR: 'default',

  // Window
  mouseSelectTranslateWindowType: 'mini', // mini | fixed | main
  shortcutSelectTranslateWindowType: 'fixed',
  fixedWindowPosition: 'right', // right | mouse | center | former
  miniWindowPosition: 'mouse', // mouse | center | former
  ocrWindowFollowsMouse: true,
  pinWindowWhenDisplayed: false,
  pinnedWindowFadesOnHover: true,
  hideMainWindow: true,
  showGoogleQuickLink: true,
  showEudicQuickLink: false,
  showBingDictQuickLink: false,
  showQuickActionButton: true,
  maxWindowHeightPercentage: 0.8,



  // Manga
  manga: {
    enabled: false,
    ocrID: 'general',
    serviceID: 'BilibiliTranslate',
    secondaryID: '',
    concurrency: 3,
    prefetchPages: 2,
    autoTurn: false,
    readerModel: '',
    promptID: 'manga',
    domains: [],
  },

  // TTS
  ttsService: 'system', // system | youdao | bing | google
  ttsVoice: '',
  ttsRate: 1,
  customTTSProfiles: [],

  // Window configuration (setting.service.window_configuration), per query window.
  windowConfig: {
    mini: { showInput: true, showLangBar: true },
    fixed: { showInput: true, showLangBar: true },
    main: { showInput: true, showLangBar: true },
  },

  // Services per window (ordered); each entry is { id, enabled }.
  services: {
    // Only Bilibili translation is on by default; the others are listed so they can be turned on.
    mini: DEFAULT_SERVICES.map((id) => ({ id, enabled: id === 'BilibiliTranslate' })),
    fixed: DEFAULT_SERVICES.map((id) => ({ id, enabled: id === 'BilibiliTranslate' })),
    main: DEFAULT_SERVICES.map((id) => ({ id, enabled: id === 'BilibiliTranslate' })),
  },
  // Per-service options: apiKey, endpoint, model, models, name, translationMode, ...
  serviceSettings: {},

  // Shortcuts (Electron accelerator strings). Option on Mac becomes Alt here.
  shortcuts: {
    // Ctrl+Alt, not Alt alone: Alt+D (address bar), Alt+F (File menu), Alt+A (WeChat screenshot)
    // are taken system-wide. Ctrl+Alt+A is QQ's screenshot key, so input translation uses E.
    inputTranslate: 'Ctrl+Alt+E',
    snipTranslate: 'Ctrl+Alt+S',
    selectTranslate: 'Ctrl+Alt+D',
    showMiniWindow: 'Ctrl+Alt+M',
    silentScreenshotOCR: 'Ctrl+Alt+Shift+S',
    mangaTranslation: '',
    pasteboardTranslate: '',
    toggleAutoSelectText: '',
    translateAndReplace: '',
    polishAndReplace: '',
    screenshotOCR: '',
    pasteboardOCR: '',
    showOCRWindow: '',
    focus: 'Ctrl+I',
    clearInput: 'Ctrl+K',
    clearAll: 'Ctrl+Shift+K',
    copy: 'Ctrl+Shift+C',
    copyFirstResult: 'Ctrl+Shift+J',
    play: 'Ctrl+S',
    retry: 'Ctrl+R',
    toggle: 'Ctrl+T',
    pin: 'Ctrl+P',
    hide: 'Ctrl+Y',
    increaseFontSize: 'Ctrl+=',
    decreaseFontSize: 'Ctrl+-',
    google: 'Ctrl+Enter',
    eudic: 'Ctrl+Shift+Enter',
    bingDict: '',
  },

  disabledApps: [], // [{ name, exe }]
  promptModes: {},
  activePromptModes: {},
  installedPlugins: [], // managed by plugins.js

  // Window memory
  windowFrames: {},
};

function deepMerge(base, extra) {
  if (Array.isArray(base) || typeof base !== 'object' || base === null) return extra === undefined ? base : extra;
  const out = { ...base };
  for (const [k, v] of Object.entries(extra || {})) {
    out[k] = k in base && typeof base[k] === 'object' && !Array.isArray(base[k]) && base[k] !== null ? deepMerge(base[k], v) : v;
  }
  return out;
}

class JsonFile {
  // `pretty` only for settings.json, which people open by hand; history files stay compact.
  constructor(file, fallback, { pretty = false } = {}) {
    this.file = file;
    this.fallback = fallback;
    this.pretty = pretty;
    this.timer = null;
    this.dirty = false;
    try {
      this.data = JSON.parse(fs.readFileSync(file, 'utf8'));
    } catch {
      this.data = structuredClone(fallback);
    }
  }

  save() {
    this.dirty = true;
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.flush(), 150);
  }

  // A failed write (antivirus or backup holding the file, disk full) must not crash the app from
  // a timer: keep the data dirty and try again a little later.
  flush() {
    clearTimeout(this.timer);
    this.timer = null;
    if (!this.dirty) return;
    try {
      fs.mkdirSync(path.dirname(this.file), { recursive: true });
      const tmp = `${this.file}.tmp`;
      fs.writeFileSync(tmp, this.pretty ? JSON.stringify(this.data, null, 2) : JSON.stringify(this.data));
      fs.renameSync(tmp, this.file);
      this.dirty = false;
    } catch (e) {
      console.warn(`Saving ${path.basename(this.file)} failed:`, e.message);
      this.timer = setTimeout(() => this.flush(), 2000);
    }
  }
}

class Store extends EventEmitter {
  constructor() {
    super();
    const dir = app.getPath('userData');
    this.dir = dir;
    this.settingsFile = new JsonFile(path.join(dir, 'settings.json'), {}, { pretty: true });
    this.settings = deepMerge(defaults, this.settingsFile.data);
    this.migrate();
    this.history = new JsonFile(path.join(dir, 'history.json'), []);
    this.ocrHistory = new JsonFile(path.join(dir, 'ocr-history.json'), []);
    this.favorites = new JsonFile(path.join(dir, 'favorites.json'), []);
  }

  // One-time upgrades of saved settings. Earlier builds saved a service list without Bilibili
  // translation; put it first (enabled) in every window, and make it the manga service if that
  // was still the old default.
  migrate() {
    const done = new Set(this.settings.migrations || []);
    if (!done.has('bilibili-default')) {
      const services = { ...this.settings.services };
      for (const w of ['mini', 'fixed', 'main']) {
        const list = (services[w] || []).filter((e) => e.id !== 'BilibiliTranslate');
        services[w] = [{ id: 'BilibiliTranslate', enabled: true }, ...list];
      }
      this.settings.services = services;
      if (this.settings.manga?.serviceID === 'Google') this.settings.manga = { ...this.settings.manga, serviceID: 'BilibiliTranslate' };
      done.add('bilibili-default');
    }
    // 1.5.0: only Bilibili translation on by default. A window whose list is still the old
    // all-on default is switched over; lists the user changed are left alone.
    if (!done.has('bilibili-only')) {
      const services = { ...this.settings.services };
      for (const w of ['mini', 'fixed', 'main']) {
        const list = services[w] || [];
        const untouched = list.length === DEFAULT_SERVICES_1_5_0.length
          && list.every((e, i) => e.id === DEFAULT_SERVICES_1_5_0[i] && e.enabled);
        if (untouched) services[w] = list.map((e) => ({ ...e, enabled: e.id === 'BilibiliTranslate' }));
      }
      this.settings.services = services;
      if (!this.settings.manga?.serviceID) this.settings.manga = { ...this.settings.manga, serviceID: 'BilibiliTranslate' };
      done.add('bilibili-only');
    }
    // 1.5.0: "AI 视觉模型" borrowed a translation service; OCR now has its own vision models,
    // as on the Mac. Anything still pointing at the old entry goes back to the local model.
    if (!done.has('custom-ocr')) {
      if (this.settings.ocrService === 'aiVision') this.settings.ocrService = 'localGeneral';
      if (this.settings.manga?.ocrID === 'aiVision') this.settings.manga = { ...this.settings.manga, ocrID: 'general' };
      this.settings.ocrSwitcherServiceIDs = (this.settings.ocrSwitcherServiceIDs || []).filter((id) => id !== 'aiVision');
      delete this.settings.ocrVisionService;
      done.add('custom-ocr');
    }
    // 1.5.0: history is always kept (the Mac app dropped the "save locally" switch too).
    // 1.5.0: the Advanced page (beta switch, local HTTP server) is gone.
    if (!done.has('no-advanced')) {
      for (const k of ['enableBetaFeature', 'enableHTTPServer', 'httpPort']) delete this.settings[k];
      done.add('no-advanced');
    }
    // 1.5.3: DeepL and the built-in AI are no longer default services; take them out of every
    // window's list (they can still be added back from "Add service").
    if (!done.has('no-default-deepl-builtin')) {
      const services = { ...this.settings.services };
      for (const w of ['mini', 'fixed', 'main']) {
        services[w] = (services[w] || []).filter((e) => e.id !== 'DeepL' && e.id !== 'BuiltInAI');
      }
      this.settings.services = services;
      if (['DeepL', 'BuiltInAI'].includes(this.settings.manga?.serviceID)) this.settings.manga = { ...this.settings.manga, serviceID: 'BilibiliTranslate' };
      done.add('no-default-deepl-builtin');
    }
    // 1.5.3: new default global shortcuts. Only keys still on the old defaults move; any the
    // user recorded themselves stay.
    if (!done.has('ctrl-alt-shortcuts')) {
      const moves = { inputTranslate: ['Alt+A', 'Ctrl+Alt+E'], snipTranslate: ['Alt+S', 'Ctrl+Alt+S'], selectTranslate: ['Alt+D', 'Ctrl+Alt+D'], showMiniWindow: ['Alt+F', 'Ctrl+Alt+M'], silentScreenshotOCR: ['Alt+Shift+S', 'Ctrl+Alt+Shift+S'] };
      const shortcuts = { ...this.settings.shortcuts };
      const taken = new Set(Object.values(shortcuts));
      for (const [name, [from, to]] of Object.entries(moves)) {
        if (shortcuts[name] === from && !taken.has(to)) shortcuts[name] = to;
      }
      this.settings.shortcuts = shortcuts;
      done.add('ctrl-alt-shortcuts');
    }
    // 1.5.3: the Windows system OCR engine is gone; the local 通用 model takes its place.
    if (!done.has('no-system-ocr')) {
      delete this.settings.menuBarIcon; // the tray has one icon; the rounded/square choice did nothing
      if (this.settings.ocrService === 'windows') this.settings.ocrService = 'localGeneral';
      if (this.settings.manga?.ocrID === 'windows') this.settings.manga = { ...this.settings.manga, ocrID: 'general' };
      this.settings.ocrSwitcherServiceIDs = (this.settings.ocrSwitcherServiceIDs || []).filter((id) => id !== 'windows');
      delete this.settings.ocrLanguage;
      done.add('no-system-ocr');
    }
    // 1.5.2: the vocabulary notebook and Anki cards are gone.
    if (!done.has('no-vocabulary')) {
      for (const k of ['enableVocabularyNotebook', 'vocabularyNotebookPath', 'enableAnki', 'ankiEndpoint', 'ankiDeck', 'ankiModel', 'ankiFrontField', 'ankiBackField', 'ankiFieldMappings', 'ankiPreviewService']) delete this.settings[k];
      done.add('no-vocabulary');
    }
    // 1.5.3: the query window titlebar matches the Mac's (Google only among the quick links).
    // Eudic and Bing Dictionary were on by default; turn them off if both still are.
    if (!done.has('titlebar-like-mac')) {
      if (this.settings.showEudicQuickLink === true && this.settings.showBingDictQuickLink === true) {
        this.settings.showEudicQuickLink = false;
        this.settings.showBingDictQuickLink = false;
      }
      done.add('titlebar-like-mac');
    }
    if (!done.has('no-local-auto-save')) {
      delete this.settings.localAutoSave;
      done.add('no-local-auto-save');
    }
    if ((this.settings.migrations || []).length !== done.size) {
      this.settings.migrations = [...done];
      this.settingsFile.data = this.settings;
      this.settingsFile.save();
    }
  }

  get(key) {
    return key ? this.settings[key] : this.settings;
  }

  set(key, value) {
    const old = this.settings[key];
    this.settings[key] = value;
    this.settingsFile.data = this.settings;
    this.settingsFile.save();
    if (JSON.stringify(old) !== JSON.stringify(value)) this.emit('change', key, value, old);
  }

  patch(values) {
    for (const [k, v] of Object.entries(values)) this.set(k, v);
  }

  reset(key) {
    this.set(key, structuredClone(defaults[key]));
  }

  serviceSettings(id) {
    return this.settings.serviceSettings[id] || {};
  }

  setServiceSettings(id, values) {
    const all = { ...this.settings.serviceSettings, [id]: { ...this.serviceSettings(id), ...values } };
    this.set('serviceSettings', all);
  }

  addHistory(record) {
    const list = this.history.data.filter((r) => r.text !== record.text);
    list.unshift({ ...record, time: Date.now() });
    this.history.data = list.slice(0, 500);
    this.history.save();
    this.emit('history');
  }

  clearHistory() {
    this.history.data = [];
    this.history.save();
    this.emit('history');
  }

  toggleFavorite(record) {
    const idx = this.favorites.data.findIndex((r) => r.text === record.text);
    if (idx >= 0) this.favorites.data.splice(idx, 1);
    else this.favorites.data.unshift({ ...record, time: Date.now() });
    this.favorites.save();
    this.emit('favorites');
    return idx < 0;
  }

  removeFavorite(text) {
    this.favorites.data = this.favorites.data.filter((r) => r.text !== text);
    this.favorites.save();
    this.emit('favorites');
  }

  isFavorite(text) {
    return this.favorites.data.some((r) => r.text === text);
  }

  flush() {
    this.settingsFile.flush();
    this.history.flush();
    this.ocrHistory.flush();
    this.favorites.flush();
  }
}

module.exports = { Store, defaults, DEFAULT_SERVICES };
