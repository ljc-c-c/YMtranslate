// In-app updates for Windows through electron-updater, reading latest.yml from the latest GitHub
// release of YMtranslate (the same releases the Mac app's Sparkle appcast lives in).
// Installed copies download, verify (SHA-512 from latest.yml) and install on restart; the
// portable zip only learns that a new version exists and opens the release page.
const { app, dialog, shell, BrowserWindow } = require('electron');
const fs = require('fs');
const path = require('path');

const RELEASES_URL = 'https://github.com/ljc-c-c/YMtranslate/releases/latest';
const CHECK_INTERVAL = 24 * 60 * 60 * 1000;
const FIRST_CHECK_DELAY = 30 * 1000;
// Timers stop counting while the PC sleeps, so a 24 h interval could stretch over days on a
// laptop. Wake up hourly and compare wall-clock time instead.
const TICK = 60 * 60 * 1000;
let lastCheck = 0;

let store;
let t;
let toast;
let updater = null;
let timer = null;
let busy = false;
let downloaded = null;

// NSIS installs put the uninstaller next to the executable; the portable zip has none.
function isInstalled() {
  const dir = path.dirname(app.getPath('exe'));
  try { return fs.readdirSync(dir).some((f) => /^Uninstall .*\.exe$/i.test(f)); } catch { return false; }
}

function load() {
  if (updater || !app.isPackaged || process.platform !== 'win32') return updater;
  ({ autoUpdater: updater } = require('electron-updater'));
  updater.autoDownload = false;
  updater.autoInstallOnAppQuit = true;
  updater.allowPrerelease = false;
  updater.logger = null;
  updater.on('download-progress', (p) => broadcast({ state: 'downloading', percent: Math.round(p.percent || 0) }));
  return updater;
}

function broadcast(status) {
  for (const w of BrowserWindow.getAllWindows()) if (!w.isDestroyed()) w.webContents.send('update:status', status);
}

function notesText(info) {
  const n = info.releaseNotes;
  const text = Array.isArray(n) ? n.map((x) => x.note).join('\n') : String(n || '');
  return text.replace(/<[^>]+>/g, '').replace(/\n{3,}/g, '\n\n').trim().slice(0, 1200);
}

async function ask(options) {
  const parent = BrowserWindow.getFocusedWindow();
  const r = parent ? await dialog.showMessageBox(parent, options) : await dialog.showMessageBox(options);
  return r.response;
}

// interactive: started from a menu or button, so also say "up to date" and report errors.
async function check({ interactive = false } = {}) {
  if (busy) return;
  if (!app.isPackaged || process.platform !== 'win32') {
    if (interactive) await ask({ type: 'info', message: t('update.dev_build'), buttons: [t('ok')] });
    return;
  }
  if (downloaded) { await offerRestart(downloaded); return; }
  busy = true;
  lastCheck = Date.now();
  broadcast({ state: 'checking' });
  try {
    const u = load();
    const result = await u.checkForUpdates();
    const info = result?.updateInfo;
    const newer = result?.isUpdateAvailable ?? (info && info.version !== app.getVersion());
    if (!info || !newer) {
      broadcast({ state: 'latest' });
      if (interactive) await ask({ type: 'info', message: t('update.latest_title'), detail: t('update.latest_detail', app.getVersion()), buttons: [t('ok')] });
      return;
    }
    broadcast({ state: 'available', version: info.version });
    if (!interactive && store.get('skippedUpdateVersion') === info.version) return;
    const installed = isInstalled();
    const choice = await ask({
      type: 'info',
      title: 'YMtranslate',
      message: t('update.available_title', info.version),
      detail: `${t('update.available_detail', app.getVersion())}\n\n${notesText(info)}`.trim(),
      buttons: [installed ? t('update.install') : t('update.open_release'), t('update.later'), t('update.skip')],
      defaultId: 0,
      cancelId: 1,
    });
    if (choice === 2) { store.set('skippedUpdateVersion', info.version); return; }
    if (choice !== 0) return;
    if (!installed) { shell.openExternal(RELEASES_URL); return; }
    toast?.(t('update.downloading'));
    await u.downloadUpdate();
    downloaded = info;
    broadcast({ state: 'downloaded', version: info.version });
    await offerRestart(info);
  } catch (err) {
    broadcast({ state: 'error', message: err.message });
    if (interactive) await ask({ type: 'warning', message: t('update.error_title'), detail: String(err.message || err).split('\n')[0], buttons: [t('ok')] });
  } finally {
    busy = false;
  }
}

async function offerRestart(info) {
  const choice = await ask({ type: 'info', message: t('update.ready_title', info.version), detail: t('update.ready_detail'), buttons: [t('update.restart_now'), t('update.later')], defaultId: 0, cancelId: 1 });
  if (choice === 0) {
    app.ymQuitting = true;
    setImmediate(() => updater.quitAndInstall(false, true));
  }
}

function schedule() {
  clearTimeout(timer);
  clearInterval(timer);
  if (!store.get('autoCheckUpdates')) return;
  timer = setTimeout(() => {
    if (Date.now() - lastCheck >= CHECK_INTERVAL) check();
    timer = setInterval(() => { if (Date.now() - lastCheck >= CHECK_INTERVAL) check(); }, TICK);
  }, FIRST_CHECK_DELAY);
}

function init(ctx) {
  ({ store, t, toast } = ctx);
  schedule();
  store.on('change', (key) => { if (key === 'autoCheckUpdates') schedule(); });
}

module.exports = { init, check, isInstalled, RELEASES_URL };
