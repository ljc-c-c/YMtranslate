const { BrowserWindow, nativeImage, ipcMain, dialog, clipboard, screen } = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');

const limits = [50, 100, 200, 500];
const methods = new Set(['snipTranslate', 'silentScreenshotOCR', 'pasteboardOCR', 'screenshotOCR']);

function createOCRHistory({ store, renderer, preload, icon, translate, t, glass }) {
  const file = store.ocrHistory;
  const dir = path.join(store.dir, 'ocr-history-images');
  if (!Array.isArray(file.data)) file.data = [];
  let window;

  function imagePath(id) {
    return /^[a-f0-9-]{36}$/i.test(id || '') ? path.join(dir, id + '.jpg') : null;
  }

  function removeImage(id) {
    const name = imagePath(id);
    if (name) fs.rm(name, { force: true }, () => {});
  }

  function changed() {
    file.save();
    if (window && !window.isDestroyed()) window.webContents.send('ocr-history:changed');
  }

  function prune() {
    if (!limits.includes(store.get('ocrHistoryLimit'))) return;
    const removed = file.data.splice(store.get('ocrHistoryLimit'));
    for (const record of removed) removeImage(record.id);
  }

  function record(result, png, source, foreground) {
    if (!result?.text?.trim() || !methods.has(source)) return;
    const id = randomUUID();
    let hasImage = false;
    try {
      const image = nativeImage.createFromBuffer(png);
      const { width, height } = image.getSize();
      const scale = Math.min(1, 1200 / Math.max(width, height));
      const thumbnail = scale === 1 ? image : image.resize({
        width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)),
      });
      if (!thumbnail.isEmpty()) {
        fs.mkdirSync(dir, { recursive: true });
        // Written in the background; the record says so only once the file is there.
        fs.promises.writeFile(imagePath(id), thumbnail.toJPEG(80)).then(() => {
          const saved = file.data.find((r) => r.id === id);
          if (saved) { saved.hasImage = true; changed(); }
        }, () => {});
      }
    } catch {}
    const app = foreground?.exe && !/^ymtranslate$/i.test(foreground.exe) ? foreground.name : '';
    file.data.unshift({ id, date: Date.now(), text: result.text.trim(), language: result.lang,
      source, app, hasImage });
    prune();
    changed();
  }

  function show() {
    if (window && !window.isDestroyed()) {
      if (window.isMinimized()) window.restore();
      window.show();
      window.focus();
      return;
    }
    const area = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
    window = new BrowserWindow({
      width: Math.min(area.width, 1060), height: Math.min(area.height, 690),
      minWidth: Math.min(area.width, 750), minHeight: Math.min(area.height, 450),
      show: false, title: t('ocr_history.title'), icon, ...glass(),
      webPreferences: { preload, contextIsolation: true, sandbox: true },
    });
    window.loadFile(path.join(renderer, 'ocr-history', 'index.html'));
    window.once('ready-to-show', () => window.show());
    window.on('closed', () => { window = null; });
  }

  function handle(name, callback) {
    ipcMain.handle(`ocr-history:${name}`, (event, data) => {
      if (event.sender !== window?.webContents) return null;
      return callback(data);
    });
  }
  handle('list', () => ({ records: file.data, limit: store.get('ocrHistoryLimit') }));
  handle('image', async id => {
    if (!file.data.some(r => r.id === id && r.hasImage)) return '';
    try { return 'data:image/jpeg;base64,' + (await fs.promises.readFile(imagePath(id))).toString('base64'); } catch { return ''; }
  });
  handle('copy', id => {
    const item = file.data.find(r => r.id === id);
    if (item) clipboard.writeText(item.text);
  });
  handle('translate', id => {
    const item = file.data.find(r => r.id === id);
    if (item) translate(item);
  });
  handle('delete', id => {
    if (!file.data.some(r => r.id === id)) return;
    file.data = file.data.filter(r => r.id !== id);
    removeImage(id);
    changed();
  });
  handle('limit', limit => {
    if (!limits.includes(limit)) return;
    store.set('ocrHistoryLimit', limit);
    prune();
    changed();
  });
  handle('clear', async () => {
    const answer = await dialog.showMessageBox(window, {
      type: 'warning', buttons: [t('ocr_history.cancel'), t('ocr_history.clear_all')],
      defaultId: 0, cancelId: 0, message: t('ocr_history.clear_confirm'),
    });
    if (answer.response !== 1) return;
    for (const item of file.data) removeImage(item.id);
    file.data = [];
    changed();
  });

  return { record, show };
}

module.exports = { createOCRHistory };
