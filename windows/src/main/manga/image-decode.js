// nativeImage reads PNG and JPEG only, while manga sites also serve WebP (manhuagui), GIF and AVIF.
// Those are decoded by Chromium in a hidden window and handed on as PNG; the window closes when idle.
const { BrowserWindow, nativeImage } = require('electron');

const IDLE_MS = 60_000;
let decoder = null;
let idleTimer = null;

async function decoderWindow() {
  if (!decoder || decoder.isDestroyed()) {
    decoder = new BrowserWindow({
      show: false, width: 64, height: 64,
      webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false, spellcheck: false },
    });
    await decoder.loadURL('about:blank');
  }
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => {
    if (decoder && !decoder.isDestroyed()) decoder.destroy();
    decoder = null;
  }, IDLE_MS);
  return decoder;
}

/// The image as PNG or JPEG bytes nativeImage can read; `maxPixels` refuses an image too large to draw.
async function readableImage(buffer, maxPixels) {
  if (!nativeImage.createFromBuffer(buffer).isEmpty()) return buffer;
  const window = await decoderWindow();
  const png = await window.webContents.executeJavaScript(`(async () => {
    const bytes = Uint8Array.from(atob(${JSON.stringify(buffer.toString('base64'))}), c => c.charCodeAt(0));
    const bitmap = await createImageBitmap(new Blob([bytes]));
    if (!bitmap.width || !bitmap.height || bitmap.width * bitmap.height > ${Number(maxPixels)}) return '';
    const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
    canvas.getContext('2d').drawImage(bitmap, 0, 0);
    bitmap.close();
    const out = new Uint8Array(await (await canvas.convertToBlob({ type: 'image/png' })).arrayBuffer());
    let text = '';
    for (let i = 0; i < out.length; i += 0x8000) text += String.fromCharCode(...out.subarray(i, i + 0x8000));
    return btoa(text);
  })()`).catch(() => '');
  if (!png) throw new Error('Manga image could not be decoded');
  return Buffer.from(png, 'base64');
}

module.exports = { readableImage };
