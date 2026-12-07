// Getting and replacing the selected text in other apps, and watching mouse selections
// to show the query icon (the Mac app's "划词").
const { clipboard, nativeImage } = require('electron');
const { EventEmitter } = require('events');
const { helper, isWin } = require('./native');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function snapshotClipboard() {
  const formats = clipboard.availableFormats();
  return {
    text: clipboard.readText(),
    html: formats.includes('text/html') ? clipboard.readHTML() : '',
    rtf: formats.includes('text/rtf') ? clipboard.readRTF() : '',
    image: formats.some((f) => f.startsWith('image/')) ? clipboard.readImage() : null,
  };
}

function restoreClipboard(s) {
  const data = {};
  if (s.text) data.text = s.text;
  if (s.html) data.html = s.html;
  if (s.rtf) data.rtf = s.rtf;
  if (s.image && !s.image.isEmpty()) data.image = s.image;
  if (Object.keys(data).length) clipboard.write(data);
  else clipboard.clear();
}

async function copyViaShortcut() {
  const snapshot = snapshotClipboard();
  let seqBefore = null;
  try { seqBefore = await helper.call('clipSeq'); } catch {}
  clipboard.clear();
  await helper.call('copy').catch(() => {});
  let text = '';
  for (let i = 0; i < 12; i += 1) {
    await sleep(40);
    let seq = null;
    try { seq = await helper.call('clipSeq'); } catch {}
    text = clipboard.readText();
    if (text || (seqBefore != null && seq !== seqBefore && i > 3)) break;
  }
  restoreClipboard(snapshot);
  return text;
}

class Selection extends EventEmitter {
  constructor(store) {
    super();
    this.store = store;
    this.hook = null;
    this.down = null;
    this.lastClick = { time: 0, x: 0, y: 0, count: 0 };
  }

  // Selected text of the focused app. `force` allows the copy shortcut fallback.
  async getSelectedText({ force = this.store.get('enableForceGetSelectedText') } = {}) {
    if (!isWin) return '';
    let text = '';
    if (this.store.get('preferUIAutomation')) {
      try { text = (await helper.call('uiaSelection', {}, 1500)) || ''; } catch {}
    }
    if (!text.trim() && force) text = await copyViaShortcut();
    return text.trim();
  }

  async replaceSelectedText(newText) {
    if (!isWin) return;
    const snapshot = snapshotClipboard();
    clipboard.writeText(newText);
    await sleep(30);
    await helper.call('paste').catch(() => {});
    await sleep(this.store.get('enableCompatibilityReplace') ? 600 : 300);
    restoreClipboard(snapshot);
  }

  async selectAllIfEmpty() {
    const text = await this.getSelectedText({ force: true });
    if (text || !this.store.get('autoSelectAllTextFieldText')) return text;
    await helper.call('selectAll').catch(() => {});
    await sleep(60);
    return this.getSelectedText({ force: true });
  }

  // Global mouse hook (uiohook) to detect drag / double / triple click selections.
  startWatching() {
    if (this.hook || !isWin) return;
    let uIOhook;
    try { ({ uIOhook } = require('uiohook-napi')); } catch { return; }
    this.hook = uIOhook;
    uIOhook.on('mousedown', (e) => {
      if (e.button !== 1) return;
      this.down = { x: e.x, y: e.y, time: Date.now() };
      this.emit('mousedown', e);
    });
    uIOhook.on('mouseup', (e) => {
      if (e.button !== 1 || !this.down) return;
      const dx = e.x - this.down.x;
      const dy = e.y - this.down.y;
      const dragged = Math.hypot(dx, dy) > 6;
      const now = Date.now();
      const near = Math.hypot(e.x - this.lastClick.x, e.y - this.lastClick.y) < 6;
      this.lastClick = { time: now, x: e.x, y: e.y, count: !dragged && near && now - this.lastClick.time < 500 ? this.lastClick.count + 1 : 1 };
      if (dragged || this.lastClick.count >= 2) this.emit('selection-gesture', { x: e.x, y: e.y });
    });
    uIOhook.on('wheel', () => this.emit('scroll'));
    uIOhook.on('keydown', () => this.emit('keydown'));
    try { uIOhook.start(); } catch { this.hook = null; }
  }

  // uIOhook is one shared object: drop our listeners too, or a later start adds them twice.
  stopWatching() {
    try { this.hook?.stop(); } catch {}
    this.hook?.removeAllListeners();
    this.hook = null;
  }
}

module.exports = { Selection, snapshotClipboard, restoreClipboard, nativeImage };
