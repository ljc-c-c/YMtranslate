const { BrowserWindow, clipboard, ipcMain, nativeImage, screen } = require('electron');
const path = require('node:path');

const RELEASE_MS = 2 * 60 * 1000;

function createOCRPreview({ renderer, preload, icon, t, recognize, startSnip, toast, onResult, glass }) {
  let window;
  let revision = 0;
  let state = {};

  function update(data) {
    state = data;
    if (window && !window.isDestroyed()) window.webContents.send('ocr-preview:state', state);
  }

  function show() {
    if (!window || window.isDestroyed()) {
      const area = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
      window = new BrowserWindow({
        x: area.x, y: area.y, width: Math.min(area.width, Math.max(920, Math.round(area.width * 0.75))),
        height: Math.min(area.height, Math.max(580, Math.round(area.height * 0.75))),
        minWidth: Math.min(area.width, 840), minHeight: Math.min(area.height, 430),
        show: false, title: t('win.ocr.preview.title'), icon, ...glass(),
        titleBarStyle: 'hidden', titleBarOverlay: { color: '#00000000', height: 44 },
        webPreferences: { preload, contextIsolation: true, sandbox: true },
      });
      const preview = window;
      preview.loadFile(path.join(renderer, 'ocr-preview', 'index.html'));
      preview.once('ready-to-show', () => preview.show());
      preview.on('blur', () => { if (!preview.isAlwaysOnTop()) preview.hide(); });
      // It hides on every blur and was then kept for good (a renderer plus a full screenshot);
      // like the query windows, give it back after a while hidden. The last result stays in
      // `state`, so reopening shows it again.
      preview.on('hide', () => {
        clearTimeout(preview.ymReleaseTimer);
        preview.ymReleaseTimer = setTimeout(() => { if (!preview.isDestroyed() && !preview.isVisible()) { preview.ymReleased = true; preview.destroy(); } }, RELEASE_MS);
      });
      preview.on('show', () => clearTimeout(preview.ymReleaseTimer));
      // Closing it cancels a recognition still running; releasing it does not.
      preview.on('closed', () => { clearTimeout(preview.ymReleaseTimer); if (!preview.ymReleased) revision += 1; if (window === preview) window = null; });
      return;
    }
    if (window.isMinimized()) window.restore();
    window.show();
    window.focus();
  }

  async function preview(png, source, app) {
    show();
    const current = ++revision;
    const original = nativeImage.createFromBuffer(png);
    const image = original.toDataURL();
    const { width, height } = original.getSize();
    update({ image, width, height, pending: true });
    try {
      const result = await recognize(png);
      if (current !== revision) return;
      onResult?.(result, png, source, app);
      update({ image, width, height, text: result.text, lines: result.lines || [], language: result.lang });
    } catch (error) {
      if (current === revision) update({ image, width, height, error: error.message });
    }
  }

  async function paste() {
    const image = clipboard.readImage();
    if (image.isEmpty()) {
      toast(t('win.ocr.preview.noClipboard'));
      return;
    }
    await preview(image.toPNG(), 'pasteboardOCR');
  }

  function handle(name, callback) {
    ipcMain.handle(`ocr-preview:${name}`, event => {
      if (event.sender !== window?.webContents) return null;
      return callback();
    });
  }

  handle('get', () => ({ ...state, pinned: window.isAlwaysOnTop() }));
  handle('pin', () => {
    const pinned = !window.isAlwaysOnTop();
    window.setAlwaysOnTop(pinned, 'floating');
    return pinned;
  });
  handle('paste', paste);
  handle('snip', () => {
    window.hide();
    return startSnip('screenshotOCR');
  });
  return { show, preview, paste, theme() {
    if (!window || window.isDestroyed()) return;
    const style = glass();
    window.setBackgroundColor(style.backgroundColor);
    window.setBackgroundMaterial?.(style.backgroundMaterial || 'none');
  } };
}

module.exports = { createOCRPreview };
