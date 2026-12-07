// Development only: when YM_DEV_CAPTURE=<folder> is set, render the main windows and save
// screenshots there, then quit. Used to check the UI without clicking through it.
const fs = require('fs');
const path = require('path');
const { app, BrowserWindow } = require('electron');

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

async function shot(win, dir, name) {
  const img = await win.webContents.capturePage();
  fs.writeFileSync(path.join(dir, `${name}.png`), img.toPNG());
}

module.exports = async function devCapture({ store, openSettings, showQuery }) {
  const dir = process.env.YM_DEV_CAPTURE;
  fs.mkdirSync(dir, { recursive: true });
  const errors = [];
  app.on('web-contents-created', (_e, wc) => wc.on('console-message', (ev) => { if ((ev.level === 'error' || ev.level === 3)) errors.push(`${wc.getURL().split('/').slice(-2).join('/')}: ${ev.message}`); }));
  for (const w of BrowserWindow.getAllWindows()) w.webContents.on('console-message', (ev) => { if (ev.level === 'error' || ev.level === 3) errors.push(`${w.webContents.getURL().split('/').slice(-2).join('/')}: ${ev.message}`); });
  const pages = (process.env.YM_DEV_PAGES || 'general,service,shortcut,query,window,about').split(',');
  const themes = (process.env.YM_DEV_THEMES || 'standard:light,mangaInk:light').split(',');
  try {
    if (process.env.YM_DEV_SHORTCUT) {
      // Shortcut recorder check: injected key events must be recorded, not handled by menus.
      openSettings('shortcut');
      await wait(2500);
      const sw = BrowserWindow.getAllWindows().find((w) => w.webContents.getURL().includes('/settings/'));
      const wc = sw.webContents;
      await wc.executeJavaScript('window.__loaded = true');
      const press = async (keyCode, modifiers) => {
        wc.sendInputEvent({ type: 'keyDown', keyCode, modifiers });
        wc.sendInputEvent({ type: 'keyUp', keyCode, modifiers });
        await wait(700);
      };
      const boxes = "document.querySelectorAll('.keycap-box')";
      const log = [];
      const sc = () => store.get('shortcuts');
      await wc.executeJavaScript(`${boxes}[0].click()`); await wait(400);
      await press('Q', ['alt']);
      log.push(`selectTranslate after Alt+Q: ${sc().selectTranslate}`);
      await wc.executeJavaScript(`${boxes}[1].click()`); await wait(400);
      await press('Y', ['control', 'shift']);
      log.push(`inputTranslate after Ctrl+Shift+Y: ${sc().inputTranslate}`);
      await wc.executeJavaScript(`${boxes}[2].click()`); await wait(400);
      await press('F', ['alt', 'shift']);
      log.push(`snipTranslate after Alt+Shift+F: ${sc().snipTranslate}`);
      await wc.executeJavaScript(`${boxes}[3].click()`); await wait(400);
      await press('Backspace', []);
      log.push(`mangaTranslation after Backspace: "${sc().mangaTranslation}"`);
      log.push(`page survived (no reload): ${await wc.executeJavaScript('window.__loaded === true')}`);
      log.push(`keycaps row0: ${await wc.executeJavaScript(`${boxes}[0].innerText.replace(/\\s+/g, ' ')`)}`);
      log.push(`services (fixed): ${store.get('services').fixed.map((e) => e.id).join(',')}`);
      log.push(`manga service: ${store.get('manga').serviceID}; migrations: ${store.get('migrations')}`);
      fs.writeFileSync(path.join(dir, 'shortcut-test.txt'), log.join('\n'));
      await shot(sw, dir, 'shortcut-page');
      themes.length = 0;
    }
    for (const th of themes) {
      const [theme, appearance] = th.split(':');
      store.set('appTheme', theme);
      store.set('appearance', appearance);
      await wait(400);
      openSettings('general');
      await wait(1500);
      const win = BrowserWindow.getAllWindows().find((w) => w.getTitle().includes('设置') || w.webContents.getURL().includes('settings'));
      for (const p of pages) {
        const [pg, tab] = p.split('#');
        win.webContents.send('settings:open', pg);
        await wait(900);
        if (tab) { await win.webContents.executeJavaScript(`document.querySelectorAll('.svc-head .seg button')[${Number(tab)}]?.click()`); }
        await wait(tab ? 900 : 400);
        await shot(win, dir, `settings-${theme}-${appearance}-${p}`);
        // YM_DEV_EVAL_<page>: script run on that page, then a second shot (e.g. open a sheet).
        const evalScript = process.env[`YM_DEV_EVAL_${pg}`];
        if (evalScript) {
          await win.webContents.executeJavaScript(evalScript);
          await wait(900);
          await shot(win, dir, `settings-${theme}-${appearance}-${p}-eval`);
        }
      }
      win.close();
      await wait(300);
      const q = await showQuery('fixed', { text: process.env.YM_DEV_TEXT || 'Simplicity is the ultimate sophistication.', autoQuery: true });
      await wait(6000);
      fs.writeFileSync(path.join(dir, `query-${theme}-${appearance}.txt`), await q.webContents.executeJavaScript("document.querySelector('.results').innerText + '\\n---\\n' + [...document.querySelectorAll('.loading')].map(l => l.style.display).join(',')"));
      await shot(q, dir, `query-${theme}-${appearance}`);
      const q2 = await showQuery('fixed', { text: 'good', autoQuery: true });
      await wait(4500);
      await shot(q2, dir, `query-word-${theme}-${appearance}`);
      q2.hide();
    }
  } catch (e) {
    fs.writeFileSync(path.join(dir, 'error.txt'), String(e.stack || e));
  }
  fs.writeFileSync(path.join(dir, 'console-errors.txt'), errors.join('\n') || 'none');
  app.ymQuitting = true;
  app.quit();
};
