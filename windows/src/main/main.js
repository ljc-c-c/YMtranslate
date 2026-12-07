// YMtranslate for Windows — main process.
// Windows mirror the Mac app: mini / fixed (side) / main query windows, the settings window,
// the selection pop button and the screenshot overlay.
const { app, BrowserWindow, Tray, Menu, ipcMain, globalShortcut, screen, clipboard, nativeImage, nativeTheme, shell, dialog, desktopCapturer } = require('electron');
const path = require('path');
const fs = require('fs');
const os = require('os');
const { Store } = require('./store');
const i18n = require('../shared/i18n');
const L = require('../shared/languages');
const services = require('./services');
const { helper, isWin, ocrLanguages } = require('./native');
const { Selection } = require('./selection');
const ocr = require('./ocr');
const { PluginManager } = require('./plugins');
const vocabulary = require('./vocabulary');
const updater = require('./updater');
const localOCR = require('./localOCR');
const models = require('./models');
const tts = require('./tts');
const ipcExtra = require('./ipc-extra');
const mangaDetect = require('./manga/detect');
const { createReaderService } = require('./manga/reader-service');
const { createBrowserServer } = require('./manga/browser-server');
const { createOCRPreview } = require('./ocr-preview');
const { createOCRHistory } = require('./ocr-history');

if (process.env.YM_USER_DATA) app.setPath('userData', process.env.YM_USER_DATA);
if (!app.requestSingleInstanceLock()) {
  app.quit();
  process.exit(0);
}
app.setAppUserModelId('com.ymtranslate.app');

const ROOT = path.join(__dirname, '..', '..');
const RENDERER = path.join(__dirname, '..', 'renderer');
const PRELOAD = path.join(__dirname, '..', 'preload.js');
const ICON = path.join(ROOT, 'assets', 'app-icon.png');
const MANGA_EXTENSION = path.join(app.isPackaged ? process.resourcesPath : ROOT, 'manga-extension');

let store;
let plugins;
let selection;
let tray = null;
const windows = { mini: null, fixed: null, main: null };
let settingsWin = null;
let popWin = null;
let toastWin = null;
let mangaBrowser;
let ocrPreview;
let ocrHistory;
const snipWins = new Set();
let lastForeground = null;
let lastQuery = { text: '', from: 'auto', to: 'auto' };
let autoSelectEnabled = true;

const t = (...a) => i18n.t(...a);

// ------------------------------------------------------------------ theming
function effectiveDark() {
  const a = store.get('appearance');
  return a === 'dark' || (a === 'system' && nativeTheme.shouldUseDarkColors);
}

function windowBackground() {
  const dark = effectiveDark();
  if (store.get('appTheme') === 'mangaInk') return dark ? '#151412' : '#F4EFE2';
  return dark ? '#2B2A2C' : '#ECECEE';
}

function applyAppearance() {
  const a = store.get('appearance');
  nativeTheme.themeSource = a === 'system' ? 'system' : a;
}

function canUseSystemGlass() {
  return isWin && Number(os.release().split('.')[2]) >= 22621 && store.get('appTheme') !== 'mangaInk';
}

function glass(backgroundColor, material) {
  return canUseSystemGlass()
    ? { backgroundColor: '#00000000', backgroundMaterial: material }
    : { backgroundColor };
}

function applyGlass(win, fallback, material) {
  const options = glass(fallback, material);
  win.setBackgroundColor(options.backgroundColor);
  win.setBackgroundMaterial?.(options.backgroundMaterial || 'none');
}

function broadcast(channel, payload) {
  for (const w of BrowserWindow.getAllWindows()) {
    if (!w.isDestroyed()) w.webContents.send(channel, payload);
  }
}

function themePayload() {
  return { dark: effectiveDark(), theme: store.get('appTheme'), fontScale: [0.9, 1, 1.1, 1.2, 1.35][store.get('fontSizeIndex')] || 1, uiLanguage: store.get('uiLanguage'), systemGlass: canUseSystemGlass() };
}

// ------------------------------------------------------------------ query windows
const QUERY_WIDTH = 360;

// Hidden windows give their renderer process back after a while (each costs ~60-80 MB);
// they are rebuilt on next use. Visible or pinned windows are never released.
function releaseWhenHidden(win, ms) {
  const arm = () => {
    clearTimeout(win.ymReleaseTimer);
    win.ymReleaseTimer = setTimeout(() => {
      if (!win.isDestroyed() && !win.isVisible() && !win.ymPinned) win.destroy();
    }, ms);
  };
  win.on('hide', arm);
  win.on('show', () => clearTimeout(win.ymReleaseTimer));
  win.on('closed', () => clearTimeout(win.ymReleaseTimer));
}

// A rebuilt query window shows in ~0.2-0.5 s; a kept one costs ~100-160 MB while hidden.
const QUERY_RELEASE_MS = Number(!app.isPackaged && process.env.YM_QUERY_RELEASE_MS) || 2 * 60 * 1000;
const POPUP_RELEASE_MS = 60 * 1000;

function createQueryWindow(type) {
  const work = screen.getPrimaryDisplay().workArea;
  const frame = store.get('windowFrames')[type];
  const win = new BrowserWindow({
    width: frame?.width || (type === 'main' ? 380 : QUERY_WIDTH),
    height: frame?.height || (type === 'main' ? 560 : 420),
    minWidth: 300,
    minHeight: 160,
    x: frame?.x,
    y: frame?.y,
    show: false,
    frame: false,
    resizable: true,
    maximizable: type === 'main',
    minimizable: type === 'main',
    skipTaskbar: type !== 'main',
    alwaysOnTop: false,
    ...glass(windowBackground(), 'acrylic'),
    roundedCorners: true,
    icon: ICON,
    title: 'YMtranslate',
    webPreferences: { preload: PRELOAD, contextIsolation: true, nodeIntegration: false, spellcheck: false },
  });
  win.loadFile(path.join(RENDERER, 'query', 'index.html'), { query: { type } });
  win.ymType = type;
  win.ymPinned = false;
  win.on('blur', () => {
    if (type !== 'main' && !win.ymPinned && !win.webContents.isDevToolsOpened()) {
      setTimeout(() => { if (!win.isDestroyed() && !win.isFocused() && !win.ymPinned) win.hide(); }, 80);
    }
  });
  const remember = () => {
    if (win.isDestroyed()) return;
    store.set('windowFrames', { ...store.get('windowFrames'), [type]: win.getBounds() });
  };
  win.on('moved', remember);
  win.on('resized', remember);
  releaseWhenHidden(win, QUERY_RELEASE_MS);
  win.on('close', (e) => {
    if (!app.ymQuitting) { e.preventDefault(); win.hide(); }
  });
  if (frame?.x == null) win.setPosition(Math.round(work.x + (work.width - win.getBounds().width) / 2), Math.round(work.y + work.height * 0.2));
  return win;
}

function queryWindow(type) {
  if (!windows[type] || windows[type].isDestroyed()) windows[type] = createQueryWindow(type);
  return windows[type];
}

function positionWindow(win, type, { atPoint, ocrRect } = {}) {
  const cursor = atPoint || screen.getCursorScreenPoint();
  const display = screen.getDisplayNearestPoint(cursor);
  const work = display.workArea;
  const b = win.getBounds();
  let x = b.x;
  let y = b.y;
  const pos = type === 'fixed' ? store.get('fixedWindowPosition') : type === 'mini' ? store.get('miniWindowPosition') : 'former';
  if (ocrRect && store.get('ocrWindowFollowsMouse')) {
    x = ocrRect.x + ocrRect.width + 12;
    if (x + b.width > work.x + work.width) x = ocrRect.x - b.width - 12;
    y = ocrRect.y;
  } else if (pos === 'mouse') {
    x = cursor.x + 12;
    y = cursor.y + 16;
  } else if (pos === 'right') {
    x = work.x + work.width - b.width - 8;
    y = work.y + 8;
    win.setSize(b.width, Math.round(work.height - 16));
  } else if (pos === 'center') {
    x = work.x + (work.width - b.width) / 2;
    y = work.y + work.height * 0.18;
  }
  x = Math.max(work.x, Math.min(x, work.x + work.width - b.width));
  y = Math.max(work.y, Math.min(y, work.y + work.height - Math.min(b.height, work.height)));
  win.setPosition(Math.round(x), Math.round(y));
}

async function showQuery(type, { text = '', autoQuery = false, action = 'input', ocrRect, atPoint, selectAll } = {}) {
  hidePop();
  for (const other of ['mini', 'fixed']) {
    if (other !== type && windows[other] && !windows[other].isDestroyed() && !windows[other].ymPinned && windows[other].isVisible()) windows[other].hide();
  }
  const win = queryWindow(type);
  if (!win.isVisible()) positionWindow(win, type, { ocrRect, atPoint });
  const pinned = store.get('pinWindowWhenDisplayed');
  if (pinned && !win.ymPinned) setPinned(win, true);
  const payload = { text, autoQuery, action, selectAll: selectAll ?? store.get('selectQueryTextWhenWindowActivate') };
  const deliver = () => win.webContents.send('query:set', payload);
  if (win.webContents.isLoading()) {
    // Freshly built window (not kept warm any more): show it once its first frame is ready.
    await new Promise((resolve) => {
      const t0 = setTimeout(resolve, 1500);
      win.webContents.once('did-finish-load', () => { clearTimeout(t0); resolve(); });
    });
  }
  deliver();
  win.show();
  win.focus();
  return win;
}

function setPinned(win, pinned) {
  win.ymPinned = pinned;
  win.setAlwaysOnTop(pinned, 'floating');
  win.webContents.send('query:pinned', pinned);
}

function activeQueryWindow() {
  return BrowserWindow.getFocusedWindow()?.ymType ? BrowserWindow.getFocusedWindow() : Object.values(windows).find((w) => w && !w.isDestroyed() && w.isVisible());
}

// ------------------------------------------------------------------ settings window
function settingsBackground() {
  const dark = effectiveDark();
  const manga = store.get('appTheme') === 'mangaInk';
  return manga ? (dark ? '#1B1A17' : '#ECE5D5') : dark ? '#262528' : '#F0EFF2';
}

function openSettings(page) {
  if (settingsWin && !settingsWin.isDestroyed()) {
    if (settingsWin.isMinimized()) settingsWin.restore();
    settingsWin.show();
    settingsWin.focus();
    if (page) settingsWin.webContents.send('settings:open', page);
    return;
  }
  settingsWin = new BrowserWindow({
    width: 1080,
    height: 720,
    minWidth: 1020,
    minHeight: 640,
    show: false,
    title: 'YMtranslate 设置',
    icon: ICON,
    ...glass(settingsBackground(), 'mica'),
    titleBarStyle: 'hidden',
    titleBarOverlay: titleBarOverlay(),
    webPreferences: { preload: PRELOAD, contextIsolation: true, nodeIntegration: false, spellcheck: false },
  });
  settingsWin.loadFile(path.join(RENDERER, 'settings', 'index.html'), { query: page ? { page } : {} });
  settingsWin.once('ready-to-show', () => settingsWin.show());
  settingsWin.on('closed', () => { settingsWin = null; });
}

function titleBarOverlay() {
  const dark = effectiveDark();
  const manga = store.get('appTheme') === 'mangaInk';
  return { color: '#00000000', symbolColor: manga ? (dark ? '#F0EAE0' : '#121212') : dark ? '#EDEDED' : '#3A3A3C', height: 38 };
}

// ------------------------------------------------------------------ pop button (query icon)
// Runs on every key press and scroll anywhere while the selection hook is on: skip the native
// call unless the button is actually showing.
function hidePop() {
  if (popWin && !popWin.isDestroyed() && popWin.isVisible()) popWin.hide();
}

function showPop(point, text) {
  if (!popWin || popWin.isDestroyed()) {
    popWin = new BrowserWindow({
      width: 40, height: 40, show: false, frame: false, transparent: true, resizable: false, skipTaskbar: true,
      alwaysOnTop: true, focusable: false, hasShadow: false,
      webPreferences: { preload: PRELOAD, contextIsolation: true },
    });
    releaseWhenHidden(popWin, POPUP_RELEASE_MS);
    popWin.setAlwaysOnTop(true, 'screen-saver');
    popWin.loadFile(path.join(RENDERER, 'popbutton', 'index.html'));
  }
  popWin.ymText = text;
  popWin.ymPoint = point;
  popWin.setPosition(Math.round(point.x + 8), Math.round(point.y + 12));
  popWin.showInactive();
  // A rebuilt button (released after a minute hidden) is still loading: a message sent now is
  // lost, and it would hover-query with "click to query" on and ignore the theme.
  const win = popWin;
  const send = () => { if (!win.isDestroyed()) win.webContents.send('pop:show', { clickQuery: store.get('clickQuery'), ...themePayload() }); };
  if (win.webContents.isLoading()) win.webContents.once('did-finish-load', send);
  else send();
}

async function onSelectionGesture(point) {
  if (!autoSelectEnabled || !store.get('autoShowQueryIcon')) return;
  await new Promise((r) => setTimeout(r, 120));
  const fg = await helper.foreground();
  if (/ymtranslate|electron/i.test(fg.exe)) return;
  if (store.get('disabledApps').some((a) => a.exe && a.exe.toLowerCase() === String(fg.exe).toLowerCase())) return;
  lastForeground = fg;
  const text = await selection.getSelectedText();
  if (!text) return;
  // Same rule as the Mac app: enough characters, and not in the excluded language.
  const min = Math.max(0, Math.min(50, Number(store.get('queryIconMinTextLength')) || 0));
  if ([...text].length < min) return;
  if (L.detect(text) === store.get('queryIconExcludedLanguage')) return;
  if (store.get('autoCopySelectedText')) clipboard.writeText(text);
  showPop(point, text);
}

// ------------------------------------------------------------------ toast
function toast(message) {
  if (!toastWin || toastWin.isDestroyed()) {
    toastWin = new BrowserWindow({
      width: 420, height: 64, show: false, frame: false, transparent: true, resizable: false, skipTaskbar: true,
      alwaysOnTop: true, focusable: false, hasShadow: false, webPreferences: { preload: PRELOAD, contextIsolation: true },
    });
    releaseWhenHidden(toastWin, POPUP_RELEASE_MS);
    toastWin.setIgnoreMouseEvents(true);
    toastWin.loadFile(path.join(RENDERER, 'popbutton', 'toast.html'));
  }
  const work = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  toastWin.setPosition(Math.round(work.x + (work.width - 420) / 2), Math.round(work.y + work.height - 120));
  const send = () => { toastWin.showInactive(); toastWin.webContents.send('toast:show', { message, ...themePayload() }); };
  if (toastWin.webContents.isLoading()) toastWin.webContents.once('did-finish-load', send);
  else send();
  clearTimeout(toastWin.ymTimer);
  toastWin.ymTimer = setTimeout(() => toastWin && !toastWin.isDestroyed() && toastWin.hide(), 2200);
}

// ------------------------------------------------------------------ actions (shortcuts / tray)
async function selectTranslate(source = 'shortcut') {
  lastForeground = await helper.foreground();
  const text = await selection.getSelectedText({ force: true });
  const type = source === 'mouse' ? store.get('mouseSelectTranslateWindowType') : store.get('shortcutSelectTranslateWindowType');
  if (text && store.get('autoCopySelectedText')) clipboard.writeText(text);
  return showQuery(type, { text, autoQuery: Boolean(text) && store.get('autoQuerySelectedText'), action: 'select' });
}

function inputTranslate() {
  return showQuery(store.get('shortcutSelectTranslateWindowType') === 'main' ? 'main' : 'fixed', { text: '', action: 'input', selectAll: true });
}

function pasteboardTranslate() {
  const image = clipboard.readImage();
  if (!image.isEmpty()) {
    return handleOCRImage(image.toPNG(), 'snipTranslate', undefined, undefined, 'pasteboardOCR');
  }
  const text = clipboard.readText().trim();
  return showQuery(store.get('shortcutSelectTranslateWindowType'), { text, autoQuery: Boolean(text), action: 'paste' });
}

async function replaceWith(scope) {
  lastForeground = await helper.foreground();
  const text = await selection.selectAllIfEmpty();
  if (!text) { toast(t('no_selected_text') === 'no_selected_text' ? '没有选中文本' : t('no_selected_text')); return; }
  const id = scope === 'polish' ? 'Polishing' : firstEnabledService();
  toast(scope === 'polish' ? t('menu_polish_and_replace') : t('menu_translate_and_replace'));
  try {
    const r = await services.translateOnce(store, id, text);
    if (lastForeground?.hwnd) await helper.call('focus', { hwnd: lastForeground.hwnd }).catch(() => {});
    await selection.replaceSelectedText(r.translation);
  } catch (e) {
    toast(e.message);
  }
}

function firstEnabledService() {
  const list = store.get('services').fixed.filter((e) => e.enabled).map((e) => e.id);
  return list.find((id) => services.serviceOf(id)?.isAI && !services.serviceOf(id)?.isTool) || list[0] || 'Google';
}

// Screenshot overlay: one window per display showing a frozen capture of that screen.
async function startSnip(mode) {
  if (snipWins.size) return;
  hidePop();
  const foreground = helper.foreground();
  const displays = screen.getAllDisplays();
  let sources = [];
  try {
    const maxW = Math.max(...displays.map((d) => d.size.width * d.scaleFactor));
    const maxH = Math.max(...displays.map((d) => d.size.height * d.scaleFactor));
    sources = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: { width: maxW, height: maxH } });
  } catch (e) {
    toast(`截图失败：${e.message}`);
    return;
  }
  for (const d of displays) {
    const src = sources.find((s) => String(s.display_id) === String(d.id)) || sources[displays.indexOf(d)];
    if (!src) continue;
    const win = new BrowserWindow({
      x: d.bounds.x, y: d.bounds.y, width: d.bounds.width, height: d.bounds.height,
      frame: false, transparent: false, resizable: false, movable: false, skipTaskbar: true, alwaysOnTop: true,
      fullscreenable: false, enableLargerThanScreen: true, show: false, backgroundColor: '#000000',
      webPreferences: { preload: PRELOAD, contextIsolation: true },
    });
    win.setAlwaysOnTop(true, 'screen-saver');
    win.ymDisplay = d;
    win.ymMode = mode;
    win.ymForeground = foreground;
    win.loadFile(path.join(RENDERER, 'snip', 'index.html'));
    win.webContents.once('did-finish-load', () => {
      win.webContents.send('snip:image', { dataURL: src.thumbnail.toDataURL(), scale: d.scaleFactor, hideTip: store.get('isScreenshotTipLayerHidden'), ...themePayload() });
      win.show();
      win.focus();
    });
    win.on('closed', () => snipWins.delete(win));
    snipWins.add(win);
  }
}

function closeSnips() {
  for (const w of snipWins) if (!w.isDestroyed()) w.close();
  snipWins.clear();
}

// Recognizes a screenshot into a query window and remembers it, so the OCR mode switcher in that
// window can read the same image again with another engine.
async function recognizeImage(win, png, autoQuery) {
  win.ymLastOCR = { png, autoQuery };
  win.webContents.send('query:ocr-start');
  try {
    const r = await recognize(png);
    if (store.get('autoCopyOCRText')) clipboard.writeText(r.text);
    win.webContents.send('query:set', { text: r.text, autoQuery: autoQuery && store.get('autoQueryOCRText'), action: 'ocr', from: r.lang });
    return r;
  } catch (e) {
    win.webContents.send('query:ocr-error', e.message);
  }
}

async function handleOCRImage(png, mode, rect, foreground, source = mode) {
  if (mode === 'screenshotOCR') return ocrPreview.preview(png, source, foreground);
  if (mode === 'snipTranslate') {
    const type = store.get('shortcutSelectTranslateWindowType');
    const win = await showQuery(type, { text: '', action: 'ocr', ocrRect: rect });
    const result = await recognizeImage(win, png, true);
    if (result) ocrHistory.record(result, png, source, foreground);
    return;
  }
  // Silent OCR: copy the text and say so.
  try {
    const r = await recognize(png);
    ocrHistory.record(r, png, source, foreground);
    clipboard.writeText(r.text);
    toast(t('win.ocr.copied'));
  } catch (e) {
    toast(e.message);
  }
}

async function recognize(png) {
  const which = store.get('ocrService');
  if (which.startsWith('BobPlugin#')) return plugins.ocr(which.slice(10), png);
  return ocr.recognize(store, png);
}

function toggleAutoSelect() {
  autoSelectEnabled = !autoSelectEnabled;
  toast(t(autoSelectEnabled ? 'shortcut_auto_select_text.on' : 'shortcut_auto_select_text.off'));
}

const ACTIONS = {
  inputTranslate,
  snipTranslate: () => startSnip('snipTranslate'),
  selectTranslate: () => selectTranslate('shortcut'),
  showMiniWindow: () => showQuery('mini', { text: '', action: 'input' }),
  silentScreenshotOCR: () => startSnip('silentScreenshotOCR'),
  screenshotOCR: () => startSnip('screenshotOCR'),
  pasteboardTranslate,
  pasteboardOCR: () => ocrPreview.paste(),
  showOCRWindow: () => ocrPreview.show(),
  toggleAutoSelectText: toggleAutoSelect,
  translateAndReplace: () => replaceWith('translate'),
  polishAndReplace: () => replaceWith('polish'),
  mangaTranslation: () => translateManga(),
};
const GLOBAL_ACTIONS = Object.keys(ACTIONS);

function registerShortcuts() {
  globalShortcut.unregisterAll();
  const map = store.get('shortcuts');
  const failed = [];
  for (const name of GLOBAL_ACTIONS) {
    const acc = map[name];
    if (!acc) continue;
    try {
      if (!globalShortcut.register(acc, () => ACTIONS[name]())) failed.push(name);
    } catch { failed.push(name); }
  }
  return failed;
}

// ------------------------------------------------------------------ tray
function buildTrayMenu() {
  const showOCR = store.get('showOCRMenuItems');
  const acc = store.get('shortcuts');
  const item = (key, action, extra = {}) => ({ label: t(key), click: () => ACTIONS[action](), accelerator: acc[action] || undefined, registerAccelerator: false, ...extra });
  const template = [
    item('menu_input_translate', 'inputTranslate'),
    item('menu_screenshot_Translate', 'snipTranslate'),
    item('menu_selectWord_Translate', 'selectTranslate'),
    item('menu_show_mini_window', 'showMiniWindow'),
    item('menu_pasteboard_translate', 'pasteboardTranslate'),
    { type: 'separator' },
    ...(showOCR ? [item('menu_silent_screenshot_OCR', 'silentScreenshotOCR'), item('menu_screenshot_OCR', 'screenshotOCR'), item('menu_pasteboard_OCR', 'pasteboardOCR'), item('win.ocr.preview.title', 'showOCRWindow'), { label: t('ocr_history.title'), click: () => ocrHistory.show() }, { type: 'separator' }] : []),
    item('setting.manga.title', 'mangaTranslation'),
    { type: 'separator' },
    { label: `${t('setting.about') === 'setting.about' ? '设置' : t('Settings') === 'Settings' ? '设置…' : t('Settings')}`, click: () => openSettings() },
    { label: t('update.check_now_menu'), click: () => updater.check({ interactive: true }) },
    { label: t('win.quit'), click: () => { app.ymQuitting = true; app.quit(); } },
  ];
  return Menu.buildFromTemplate(template);
}

function updateTray() {
  if (store.get('hideMenuBarIcon')) {
    tray?.destroy();
    tray = null;
    return;
  }
  if (!tray) {
    tray = new Tray(nativeImage.createFromPath(path.join(ROOT, 'assets', 'tray.png')).resize({ width: 16, height: 16 }));
    tray.setToolTip(t('win.tray.tooltip'));
    tray.on('click', () => inputTranslate());
  }
  tray.setContextMenu(buildTrayMenu());
}

// ------------------------------------------------------------------ Chrome / Edge manga translation
async function translateManga() {
  if (!store.get('manga').enabled) {
    toast(t('win.manga.chrome.configure'));
    return;
  }
  const appInFront = await helper.foreground();
  if (/^(?:chrome|msedge)(?:\.exe)?$/i.test(appInFront.exe) && mangaBrowser.trigger()) return;
  toast(t('win.manga.chrome.active_page'));
}

// ------------------------------------------------------------------ IPC
function serviceListFor(type) {
  return (store.get('services')[type] || []).map((e) => ({ ...services.describe(store, e.id, t), enabled: e.enabled })).filter((s) => s.id);
}

function setupIPC() {
  ipcMain.handle('app:info', () => ({
    version: app.getVersion(), platform: process.platform, strings: require('../shared/strings.json'),
    settings: store.get(), theme: themePayload(), isWin,
  }));
  ipcMain.handle('settings:get', (_e, key) => store.get(key));
  ipcMain.handle('settings:set', (_e, key, value) => { store.set(key, value); return true; });
  ipcMain.handle('settings:patch', (_e, values) => { store.patch(values); return true; });
  ipcMain.handle('settings:reset', (_e, key) => { store.reset(key); return store.get(key); });
  ipcMain.handle('settings:open', (_e, page) => openSettings(page));

  ipcMain.handle('services:list', (_e, type) => serviceListFor(type));
  ipcMain.handle('services:available', (_e, type) => {
    const added = new Set((store.get('services')[type] || []).map((e) => e.id));
    return services.allTypes().map((id) => services.describe(store, id, t)).filter((s) => s && (s.allowsMultiple || !added.has(s.id)));
  });
  ipcMain.handle('services:describe', (_e, id) => services.describe(store, id, t));
  ipcMain.handle('services:setList', (_e, type, list) => { store.set('services', { ...store.get('services'), [type]: list }); broadcast('services:changed', type); return serviceListFor(type); });
  ipcMain.handle('services:setSettings', (_e, id, values) => { store.setServiceSettings(id, values); broadcast('services:changed'); return services.describe(store, id, t); });
  ipcMain.handle('services:validate', async (_e, id) => {
    if (id.startsWith('BobPlugin#')) { await plugins.call(id.slice(10), 'pluginValidate'); return { ok: true }; }
    const r = await services.translateOnce(store, id, 'Hello', 'English', 'Simplified-Chinese');
    return { ok: true, translation: r.translation };
  });
  ipcMain.handle('services:aiList', () => services.builtIn.filter((s) => s.isAI && !s.isTool).map((s) => ({ id: s.id, name: services.displayName(store, s.id, t) })));
  ipcMain.handle('prompts:get', (_e, scope) => ({ modes: services.ai.promptModes(store, scope), active: services.ai.activePrompt(store, scope).id, defaults: services.ai.PROMPTS[scope] }));
  ipcMain.handle('prompts:setActive', (_e, scope, id) => { store.set('activePromptModes', { ...(store.get('activePromptModes') || {}), [scope]: id }); broadcast('prompts:changed', scope); });
  ipcMain.handle('prompts:setModes', (_e, scope, modes) => { store.set('promptModes', { ...(store.get('promptModes') || {}), [scope]: modes }); broadcast('prompts:changed', scope); });

  ipcMain.handle('query:run', (e, payload) => {
    const win = BrowserWindow.fromWebContents(e.sender);
    lastQuery = payload;
    const emit = (ch, data) => { if (process.env.YM_DEBUG) console.log('[emit]', ch, JSON.stringify(data).slice(0, 160)); if (!e.sender.isDestroyed()) e.sender.send(ch, data); };
    services.runQuery(store, t, { ...payload, windowType: win?.ymType || payload.windowType }, emit)
      .catch((err) => console.warn('Query failed:', err?.message || err))
      .finally(() => emit('query:finished', { queryId: payload.queryId }));
    return true;
  });
  ipcMain.handle('query:cancel', (e) => services.cancel(BrowserWindow.fromWebContents(e.sender)?.ymType));
  ipcMain.handle('query:record', (_e, record) => {
    store.addHistory(record);
    vocabulary.append(store, record);
  });
  ipcMain.handle('query:togglePin', (e) => { const w = BrowserWindow.fromWebContents(e.sender); setPinned(w, !w.ymPinned); return w.ymPinned; });
  ipcMain.handle('query:hide', (e) => BrowserWindow.fromWebContents(e.sender)?.hide());
  ipcMain.handle('query:resize', (e, height) => {
    const w = BrowserWindow.fromWebContents(e.sender);
    if (!w || w.ymType === 'main' || (w.ymType === 'fixed' && store.get('fixedWindowPosition') === 'right')) return;
    const b = w.getBounds();
    const work = screen.getDisplayMatching(b).workArea;
    const maxH = Math.round(work.height * (store.get('maxWindowHeightPercentage') || 0.8));
    const h = Math.max(160, Math.min(Math.round(height), maxH));
    if (Math.abs(b.height - h) > 2) w.setBounds({ ...b, height: h }, false);
  });
  ipcMain.handle('query:screenshot', () => startSnip('snipTranslate'));
  ipcMain.handle('query:fade', (e, faded) => { const w = BrowserWindow.fromWebContents(e.sender); if (w && !w.isDestroyed()) w.setOpacity(faded && w.ymPinned ? 0.35 : 1); });
  ipcMain.handle('query:replace', async (e, text) => {
    const w = BrowserWindow.fromWebContents(e.sender);
    if (w && !w.ymPinned) w.hide();
    if (lastForeground?.hwnd) await helper.call('focus', { hwnd: lastForeground.hwnd }).catch(() => {});
    await new Promise((r) => setTimeout(r, 120));
    await selection.replaceSelectedText(text);
  });
  ipcMain.handle('favorites:toggle', (_e, record) => store.toggleFavorite(record));
  ipcMain.handle('favorites:list', () => store.favorites.data);
  ipcMain.handle('favorites:remove', (_e, text) => store.removeFavorite(text));
  ipcMain.handle('favorites:is', (_e, text) => store.isFavorite(text));
  ipcMain.handle('history:list', () => store.history.data);
  ipcMain.handle('history:clear', () => store.clearHistory());

  ipcMain.handle('shell:open', (_e, url) => { if (/^https?:|^eudic:|^mailto:/.test(url)) shell.openExternal(url); });
  ipcMain.handle('shell:showItem', (_e, p) => shell.showItemInFolder(p));
  ipcMain.handle('clipboard:write', (_e, text) => clipboard.writeText(text));
  ipcMain.handle('clipboard:read', () => clipboard.readText());

  ipcMain.handle('pop:click', () => {
    const text = popWin?.ymText || '';
    hidePop();
    showQuery(store.get('mouseSelectTranslateWindowType'), { text, autoQuery: true, action: 'select', atPoint: popWin?.ymPoint });
  });
  ipcMain.handle('pop:hide', () => hidePop());

  ipcMain.handle('snip:done', async (e, { png, rect }) => {
    const win = BrowserWindow.fromWebContents(e.sender);
    if (!snipWins.has(win)) return;
    const mode = win.ymMode;
    const d = win.ymDisplay;
    const foreground = win.ymForeground;
    closeSnips();
    if (!png) return;
    const buf = Buffer.from(png.replace(/^data:image\/png;base64,/, ''), 'base64');
    const screenRect = d && rect ? { x: d.bounds.x + rect.x, y: d.bounds.y + rect.y, width: rect.width, height: rect.height } : undefined;
    await handleOCRImage(buf, mode, screenRect, await foreground);
  });
  ipcMain.handle('snip:cancel', () => closeSnips());

  ipcMain.handle('update:check', () => updater.check({ interactive: true }));
  ipcMain.handle('update:info', () => ({ version: app.getVersion(), installed: updater.isInstalled(), packaged: app.isPackaged }));
  ipcMain.handle('shortcuts:register', () => registerShortcuts());
  ipcMain.handle('shortcuts:pause', () => globalShortcut.unregisterAll());
  // Recording a shortcut: take keys before menus, global shortcuts and the page see them, so
  // Alt+letter, Ctrl+R, Ctrl+W, Ctrl+= and the like reach the recorder instead of acting.
  // Closing or reloading the settings window while recording must not leave every global
  // shortcut unregistered until the next launch.
  ipcMain.handle('shortcuts:startRecording', (e) => {
    globalShortcut.unregisterAll();
    const wc = e.sender;
    if (wc.ymRecording) return;
    wc.ymRecording = true;
    const restore = () => {
      if (!wc.ymRecording) return;
      wc.ymRecording = false;
      registerShortcuts();
    };
    wc.ymRestoreShortcuts = restore;
    wc.once('destroyed', restore);
    wc.once('did-start-loading', restore);
  });
  ipcMain.handle('shortcuts:stopRecording', (e) => {
    const wc = e.sender;
    wc.ymRecording = false;
    if (wc.ymRestoreShortcuts) {
      wc.removeListener('destroyed', wc.ymRestoreShortcuts);
      wc.removeListener('did-start-loading', wc.ymRestoreShortcuts);
      wc.ymRestoreShortcuts = null;
    }
    return registerShortcuts();
  });

  ipcMain.handle('ocr:languages', () => ocrLanguages());
  ipcMain.handle('ocr-preview:open', e => {
    if (e.sender === settingsWin?.webContents) ocrPreview.show();
  });
  ipcMain.handle('ocr-history:open', e => {
    if (e.sender === settingsWin?.webContents || BrowserWindow.fromWebContents(e.sender)?.ymType) ocrHistory.show();
  });
  ipcMain.handle('ocr:services', () => [...ocr.list(t), ...plugins.plugins.filter((p) => p.info.category === 'ocr').map((p) => ({ id: `BobPlugin#${p.info.identifier}`, name: p.info.name, icon: 'BobPlugin', iconFile: p.iconFile, usable: true }))]);
  ipcMain.handle('tts:services', () => [{ id: 'system', name: t('tts.service.system') === 'tts.service.system' ? '系统语音' : t('tts.service.system') }, { id: 'youdao', name: t('youdao_dict') }, { id: 'google', name: t('google_translate') }, ...(store.get('customTTSProfiles') || []).map((p, i) => ({ id: `CustomTTS#${p.id}`, name: p.name?.trim() || `${t('custom_tts.name')}${i ? ` ${i + 1}` : ''}`, custom: true })), ...plugins.plugins.filter((p) => p.info.category === 'tts').map((p) => ({ id: `BobPlugin#${p.info.identifier}`, name: p.info.name }))]);
  ipcMain.handle('tts:plugin', (_e, id, text, lang) => plugins.tts(id.slice(10), text, lang));

  ipcMain.handle('plugins:list', () => plugins.describe());
  ipcMain.handle('plugins:install', async (e, filePath) => {
    let file = filePath;
    if (!file) {
      const r = await dialog.showOpenDialog(BrowserWindow.fromWebContents(e.sender), { filters: [{ name: 'Bob Plugin', extensions: ['bobplugin', 'zip'] }], properties: ['openFile'] });
      if (r.canceled) return null;
      [file] = r.filePaths;
    }
    const info = plugins.install(file);
    broadcast('services:changed');
    return info;
  });
  ipcMain.handle('plugins:uninstall', (_e, id) => { plugins.uninstall(id); broadcast('services:changed'); });
  ipcMain.handle('plugins:setOptions', (_e, id, values) => {
    const sid = `BobPlugin#${id}`;
    store.setServiceSettings(sid, { options: { ...(store.serviceSettings(sid).options || {}), ...values } });
    plugins.cache.delete(id);
  });

  ipcMain.handle('disabled:running', async () => {
    if (!isWin) return [];
    const { execFile } = require('child_process');
    return new Promise((resolve) => {
      execFile('powershell.exe', ['-NoProfile', '-Command', "[Console]::OutputEncoding=[Text.Encoding]::UTF8; Get-Process | Where-Object { $_.MainWindowTitle } | ForEach-Object { $d=''; try { $d=$_.MainModule.FileVersionInfo.FileDescription } catch {}; $_.ProcessName + '|' + $d }"], { windowsHide: true }, (err, out) => {
        if (err) return resolve([]);
        const seen = new Set();
        resolve(out.trim().split(/\r?\n/).map((l) => { const [exe, name] = l.split('|'); return { exe, name: name || exe }; }).filter((a) => a.exe && !seen.has(a.exe) && seen.add(a.exe)));
      });
    });
  });

  ipcMain.handle('vocab:choose', async (e) => {
    const r = await dialog.showSaveDialog(BrowserWindow.fromWebContents(e.sender), { defaultPath: 'vocabulary.jsonl', filters: [{ name: 'JSON Lines', extensions: ['jsonl'] }] });
    if (r.canceled) return null;
    store.set('vocabularyNotebookPath', r.filePath);
    return r.filePath;
  });
  ipcMain.handle('vocab:defaultPath', () => vocabulary.notebookPath(store));
  ipcMain.handle('anki:call', (_e, action, params) => vocabulary.anki(store, action, params));
  ipcMain.handle('anki:add', (_e, record) => vocabulary.addAnki(store, record));
  ipcMain.handle('export:file', async (e, { name, content }) => {
    const r = await dialog.showSaveDialog(BrowserWindow.fromWebContents(e.sender), { defaultPath: name });
    if (r.canceled) return false;
    fs.writeFileSync(r.filePath, content);
    return true;
  });

  // Manga translation setup
  ipcMain.handle('manga:chrome:pair', async event => {
    if (event.sender !== settingsWin?.webContents) return false;
    clipboard.writeText(await mangaBrowser.pair());
    return true;
  });
  ipcMain.handle('manga:chrome:folder', event => {
    if (event.sender === settingsWin?.webContents) return shell.openPath(MANGA_EXTENSION);
    return '';
  });
  // Opens chrome://extensions or edge://extensions; browsers refuse those URLs from other apps
  // through the shell, but take them as a command-line argument.
  ipcMain.handle('manga:browser:extensions', (event, browser) => {
    if (event.sender !== settingsWin?.webContents || process.platform !== 'win32') return false;
    const [exe, url] = browser === 'edge' ? ['msedge', 'edge://extensions/'] : ['chrome', 'chrome://extensions/'];
    return new Promise((resolve) => {
      const child = require('child_process').spawn('cmd.exe', ['/d', '/c', 'start', '""', exe, url], { windowsHide: true, stdio: 'ignore' });
      child.on('error', () => resolve(false));
      child.on('exit', (code) => resolve(code === 0));
    });
  });

  ipcMain.handle('window:minimize', (e) => BrowserWindow.fromWebContents(e.sender)?.minimize());
  ipcMain.handle('window:close', (e) => BrowserWindow.fromWebContents(e.sender)?.close());
  ipcMain.handle('app:quit', () => { app.ymQuitting = true; app.quit(); });
  ipcMain.handle('app:openUserData', () => shell.openPath(store.dir));
}

// ------------------------------------------------------------------ settings changes
function onSettingChanged(key) {
  if (key === 'uiLanguage') i18n.setLanguage(store.get('uiLanguage'));
  if (['appearance', 'appTheme', 'fontSizeIndex', 'uiLanguage'].includes(key)) {
    applyAppearance();
    const payload = themePayload();
    broadcast('theme:changed', payload);
    for (const w of Object.values(windows)) if (w && !w.isDestroyed()) applyGlass(w, windowBackground(), 'acrylic');
    if (settingsWin && !settingsWin.isDestroyed()) {
      applyGlass(settingsWin, settingsBackground(), 'mica');
      settingsWin.setTitleBarOverlay?.(titleBarOverlay());
    }
    ocrPreview?.theme();
  }
  if (['hideMenuBarIcon', 'showOCRMenuItems', 'shortcuts', 'uiLanguage'].includes(key)) updateTray();
  if (key === 'shortcuts') registerShortcuts();
  if (key === 'launchAtStartup') app.setLoginItemSettings({ openAtLogin: Boolean(store.get('launchAtStartup')), args: ['--hidden'] });
  // The global mouse/keyboard hook only serves the query icon: stop it when the icon is off.
  if (key === 'autoShowQueryIcon') {
    if (store.get('autoShowQueryIcon')) selection.startWatching();
    else { hidePop(); selection.stopWatching(); }
  }
  broadcast('settings:changed', { key, value: store.get(key) });
}

// ------------------------------------------------------------------ startup
// ------------------------------------------------------------------ idle memory trim (Windows)
// With every window hidden for a while, trim the working sets of all app processes (main, GPU,
// network, any kept renderer). Pages come back from standby memory when a window shows again.
const IDLE_TRIM_MS = 30 * 1000;
let idleTrimTimer = null;
function scheduleIdleTrim() {
  clearTimeout(idleTrimTimer);
  if (process.platform !== 'win32') return;
  idleTrimTimer = setTimeout(() => {
    if (BrowserWindow.getAllWindows().some((w) => !w.isDestroyed() && w.isVisible())) return;
    const api = require('./win32').load();
    if (!api?.trim) return;
    for (const m of app.getAppMetrics()) {
      try { api.trim(m.pid); } catch {}
    }
  }, IDLE_TRIM_MS);
}
app.on('browser-window-created', (_e, win) => {
  win.on('show', () => clearTimeout(idleTrimTimer));
  win.on('hide', scheduleIdleTrim);
  win.on('closed', scheduleIdleTrim);
});

app.on('web-contents-created', (_e, wc) => {
  wc.on('before-input-event', (event, input) => {
    if (!wc.ymRecording) return;
    event.preventDefault();
    if (input.type === 'keyDown') wc.send('shortcuts:key', { key: input.key, code: input.code, ctrlKey: input.control, altKey: input.alt, shiftKey: input.shift, metaKey: input.meta });
  });
});

app.whenReady().then(() => {
  // Windows and Linux keep Electron's default menu even when it is hidden: Alt opens it and its
  // accelerators (Ctrl+R reload, Ctrl+W close, zoom) beat in-app and recorded shortcuts.
  if (process.platform !== 'darwin') Menu.setApplicationMenu(null);
  store = new Store();
  ocr.init(store);
  const modelRoot = app.isPackaged ? path.join(process.resourcesPath, 'models') : path.join(ROOT, 'models');
  localOCR.setModelDir(path.join(modelRoot, 'ppocrv5-mobile'));
  mangaDetect.setModelDir(path.join(modelRoot, 'manga'));
  models.init({ bundledGeneralDir: path.join(modelRoot, 'ppocrv5-mobile'), dataDir: store.dir });
  tts.init(store.dir);
  services.agents.init(store.dir);
  i18n.setLanguage(store.get('uiLanguage'));
  applyAppearance();
  const mangaReader = createReaderService(store, t);
  mangaBrowser = createBrowserServer({ dataDir: store.dir, extensionDir: MANGA_EXTENSION, request: mangaReader });
  mangaBrowser.start().catch(error => console.warn('Manga browser extension:', error.message));
  ocrHistory = createOCRHistory({
    store, renderer: RENDERER, preload: PRELOAD, icon: ICON, t,
    glass: () => glass(windowBackground(), 'mica'),
    translate: item => showQuery(store.get('shortcutSelectTranslateWindowType'), {
      text: item.text, action: 'input', autoQuery: true,
    }),
  });
  ocrPreview = createOCRPreview({
    renderer: RENDERER, preload: PRELOAD, icon: ICON, t, recognize, startSnip, toast,
    onResult: (result, png, source, foreground) => {
      if (store.get('autoCopyOCRText')) clipboard.writeText(result.text);
      ocrHistory.record(result, png, source, foreground);
    },
    glass: () => glass(windowBackground(), 'mica'),
  });
  plugins = new PluginManager(store);
  services.setPluginProvider(() => plugins.translateServices());
  selection = new Selection(store);

  setupIPC();
  updater.init({ store, t, toast: (m) => toast(m) });
  ipcExtra.setup({ store, broadcast, t, recognizeImage });
  store.on('change', onSettingChanged);
  nativeTheme.on('updated', () => onSettingChanged('appearance'));

  updateTray();
  const failed = registerShortcuts();
  if (failed.length) setTimeout(() => toast(`${t('setting.feedback.shortcut_conflict')}：${failed.map((f) => store.get('shortcuts')[f]).join(', ')}`), 1500);
  selection.on('selection-gesture', (p) => onSelectionGesture(p));
  selection.on('mousedown', () => {
    if (popWin && !popWin.isDestroyed() && popWin.isVisible()) {
      const c = screen.getCursorScreenPoint();
      const b = popWin.getBounds();
      if (c.x < b.x || c.x > b.x + b.width || c.y < b.y || c.y > b.y + b.height) hidePop();
    }
  });
  selection.on('scroll', hidePop);
  selection.on('keydown', hidePop);
  if (store.get('autoShowQueryIcon')) selection.startWatching();

  // Query windows are built on first use (and released after a while hidden) instead of being
  // kept warm: two idle renderers cost about 160 MB.
  const hidden = process.argv.includes('--hidden');
  // Starting into the tray: trim once the launch work is done.
  scheduleIdleTrim();
  if (process.env.YM_DEV_CAPTURE && !app.isPackaged) { require('./devcapture')({ store, openSettings, showQuery }); return; }
  if (!store.get('hideMainWindow') && !hidden) showQuery('main');
  else if (!hidden && !store.settingsFile.data.firstLaunchDone) { openSettings(); store.set('firstLaunchDone', true); }
});

app.on('second-instance', () => openSettings());
app.on('window-all-closed', (e) => e.preventDefault());
app.on('before-quit', () => {
  app.ymQuitting = true;
  globalShortcut.unregisterAll();
  selection?.stopWatching();
  helper.stop();
  mangaBrowser?.stop();
  store?.flush();
});
