// IPC for the features ported in the second pass: local OCR models and the query window OCR
// switcher, custom TTS, Anki field mapping, window configuration, MDict, agent CLIs (Codex
// account), and the manga page pipeline (detection, OCR, erasure).
const { ipcMain, BrowserWindow, dialog, shell } = require('electron');
const path = require('path');
const fs = require('fs');
const models = require('./models');
const ocr = require('./ocr');
const tts = require('./tts');
const mdict = require('./mdict');
const vocabulary = require('./vocabulary');
const services = require('./services');

function setup({ store, broadcast, t, recognizeImage }) {
  // ---------------------------------------------------------------- local models
  let lastModelsBroadcast = 0;
  let pendingModels = null;
  const modelsChanged = () => {
    const send = () => { lastModelsBroadcast = Date.now(); pendingModels = null; broadcast('models:changed', models.describe()); };
    const wait = 300 - (Date.now() - lastModelsBroadcast);
    const settled = !models.describe().some((m) => m.progress != null);
    if (settled || wait <= 0) { clearTimeout(pendingModels); send(); } else if (!pendingModels) pendingModels = setTimeout(send, wait);
  };
  ipcMain.handle('models:list', () => models.describe());
  ipcMain.handle('models:download', (_e, id) => { models.download(id, modelsChanged); return true; });
  ipcMain.handle('models:cancel', (_e, id) => models.cancel(id));
  ipcMain.handle('models:delete', (_e, id) => {
    models.remove(id);
    if (store.get('ocrService') === 'localManga') store.set('ocrService', 'localGeneral');
    store.set('ocrSwitcherServiceIDs', (store.get('ocrSwitcherServiceIDs') || []).filter((x) => ocr.isUsable(x)));
    modelsChanged();
  });

  // ---------------------------------------------------------------- OCR switcher (query window)
  const switcherOptions = () => {
    const selected = new Set(store.get('ocrSwitcherServiceIDs') || []);
    return ocr.list(t).filter((s) => selected.has(s.id) && s.usable).map((s) => ({ id: s.id, title: s.short }));
  };
  ipcMain.handle('ocr:switcher', () => {
    const current = ocr.isUsable(store.get('ocrService')) ? store.get('ocrService') : 'localGeneral';
    const def = ocr.list(t).find((s) => s.id === current);
    return { options: switcherOptions(), current, currentTitle: def ? def.short : current };
  });
  ipcMain.handle('ocr:select', async (e, id) => {
    setOCRService(store, id);
    broadcast('ocr:switcherChanged');
    // The switcher changed the OCR service: read the last screenshot again (Mac: ocrModesDidChange).
    const win = BrowserWindow.fromWebContents(e.sender);
    if (win?.ymLastOCR) recognizeImage(win, win.ymLastOCR.png, win.ymLastOCR.autoQuery);
  });

  // ---------------------------------------------------------------- custom TTS
  ipcMain.handle('tts:profiles', () => store.get('customTTSProfiles') || []);
  // ---------------------------------------------------------------- OCR vision models
  // OCRVisionModelSheet: add, edit or delete an OpenAI-compatible vision model used only for OCR.
  ipcMain.handle('ocr:profile', (_e, id) => ocr.profiles().find((p) => p.id === id) || null);
  ipcMain.handle('ocr:saveProfile', (_e, input) => {
    const clean = (v) => String(v || '').trim();
    const endpoint = clean(input.endpoint);
    const model = clean(input.model);
    let ok = false;
    try { const u = new URL(endpoint); ok = ['http:', 'https:'].includes(u.protocol) && Boolean(u.hostname); } catch {}
    if (!ok || !model || model.includes(',')) throw new Error(t('service_page.ocr.vision.hint'));
    const list = ocr.profiles();
    const isNew = !input.id || !list.some((p) => p.id === input.id);
    const profile = { id: isNew ? require('crypto').randomUUID() : input.id, name: clean(input.name) || t('service_page.ocr.vision.default_name'), endpoint, apiKey: clean(input.apiKey), model };
    store.set('customOCRProfiles', isNew ? [...list, profile] : list.map((p) => (p.id === profile.id ? profile : p)));
    if (isNew) setOCRService(store, ocr.CUSTOM_PREFIX + profile.id);
    broadcast('ocr:switcherChanged');
    return profile;
  });
  ipcMain.handle('ocr:deleteProfile', (_e, id) => {
    const sid = ocr.CUSTOM_PREFIX + id;
    store.set('customOCRProfiles', ocr.profiles().filter((p) => p.id !== id));
    if (store.get('ocrService') === sid) setOCRService(store, 'localGeneral');
    store.set('ocrSwitcherServiceIDs', (store.get('ocrSwitcherServiceIDs') || []).filter((x) => x !== sid));
    if (store.get('manga').ocrID === sid) store.set('manga', { ...store.get('manga'), ocrID: 'general' });
    broadcast('ocr:switcherChanged');
    return true;
  });

  ipcMain.handle('tts:saveProfiles', (_e, list) => { store.set('customTTSProfiles', list); broadcast('tts:changed'); return list; });
  ipcMain.handle('tts:newProfile', () => {
    const list = store.get('customTTSProfiles') || [];
    const p = tts.newProfile(list.length + 1);
    store.set('customTTSProfiles', [...list, p]);
    broadcast('tts:changed');
    return p;
  });
  ipcMain.handle('tts:custom', (_e, id, text, opts) => {
    const pid = String(id).replace(/^CustomTTS#/, '');
    const list = store.get('customTTSProfiles') || [];
    return tts.synthesize(list.find((p) => p.id === pid) || (pid ? null : list[0]), text, opts);
  });

  // ---------------------------------------------------------------- Anki
  ipcMain.handle('anki:fields', (_e, model) => vocabulary.anki(store, 'modelFieldNames', { modelName: model || store.get('ankiModel') }));
  ipcMain.handle('anki:decks', () => vocabulary.anki(store, 'deckNames'));
  ipcMain.handle('anki:models', () => vocabulary.anki(store, 'modelNames'));
  ipcMain.handle('anki:preview', async (_e, word, serviceID) => {
    const r = await services.translateOnce(store, serviceID || 'Youdao', word);
    const values = vocabulary.fieldValues({ text: word, ...r, service: services.displayName(store, serviceID || 'Youdao', t) });
    return { values, fields: vocabulary.renderFields(store, values) };
  });
  ipcMain.handle('anki:addResult', (_e, payload) => vocabulary.addAnkiResult(store, payload));

  // ---------------------------------------------------------------- MDict
  ipcMain.handle('mdict:choose', async (e) => {
    const r = await dialog.showOpenDialog(BrowserWindow.fromWebContents(e.sender), { filters: [{ name: 'MDict', extensions: ['mdx'] }], properties: ['openFile', 'multiSelections'] });
    if (r.canceled) return null;
    const infos = [];
    for (const f of r.filePaths) { try { infos.push(mdict.inspect(f)); } catch (err) { infos.push({ path: f, error: err.message }); } }
    return infos;
  });
  ipcMain.handle('mdict:inspect', (_e, files) => (files || []).map((f) => { try { return mdict.inspect(f); } catch (err) { return { path: f, error: err.message }; } }));

  // ---------------------------------------------------------------- Codex managed component
  const codex = services.agents.codexManaged;
  const codexChanged = () => broadcast('codex:changed');
  ipcMain.handle('codex:status', () => codex.status().then((s) => ({ ...s, progress: codex.progress })));
  ipcMain.handle('codex:install', async () => { await codex.install(codexChanged); return codex.status(); });
  ipcMain.handle('codex:cancelInstall', () => require('./downloads').cancel('codex'));
  ipcMain.handle('codex:login', () => codex.login(codexChanged, (url) => shell.openExternal(url)));
  ipcMain.handle('codex:cancelLogin', () => codex.cancelLogin());
  ipcMain.handle('codex:logout', async () => { await codex.logout(); codexChanged(); });
  ipcMain.handle('agents:detect', async (_e, name, configured) => services.agents.findBinary(name, configured));


}

// Picking the manga OCR switches the AI prompt to "manga"; leaving it restores the previous one.
function setOCRService(store, id) {
  const prev = store.get('ocrService');
  store.set('ocrService', id);
  const active = { ...(store.get('activePromptModes') || {}) };
  if (id === 'localManga' && prev !== 'localManga') {
    store.set('previousPromptModeBeforeMangaOCR', active.translation || 'default');
    active.translation = 'manga';
    store.set('activePromptModes', active);
  } else if (prev === 'localManga' && id !== 'localManga') {
    active.translation = store.get('previousPromptModeBeforeMangaOCR') || 'default';
    store.set('activePromptModes', active);
  }
}

module.exports = { setup, setOCRService };
