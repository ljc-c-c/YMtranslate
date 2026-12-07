/* global chrome */
const form = document.getElementById('pair');
const open = document.getElementById('open');
const status = document.getElementById('status');
let currentOrigin;

async function send(message) {
  const result = await chrome.runtime.sendMessage(message);
  if (!result?.ok) throw new Error(result?.error || '无法连接 YMtranslate');
  return result.data;
}

function connected(preferences) {
  form.hidden = true;
  const hostname = currentOrigin ? new URL(currentOrigin).hostname : '';
  const configured = preferences.enabled && preferences.domains.some(domain =>
    hostname === domain || hostname.endsWith('.' + domain));
  open.hidden = !configured;
  if (!preferences.enabled || !preferences.domains.length) {
    status.textContent = '已连接。请在 YMtranslate 的「设置 → 漫画翻译」启用并添加网站。';
  } else if (!currentOrigin) {
    status.textContent = '已连接。请在浏览器中打开已配置的漫画网页。';
  } else if (!configured) {
    status.textContent = '已连接。请先在 YMtranslate 的「设置 → 漫画翻译」添加当前网站。';
  } else {
    status.textContent = '已连接 YMtranslate';
  }
}

chrome.tabs.query({ active: true, currentWindow: true }).then(([tab]) => {
  if (tab?.url && /^https?:/.test(tab.url)) currentOrigin = new URL(tab.url).origin;
  return send({ type: 'status' });
}).then(connected).catch(() => {});

const pairButton = form.querySelector('button');
form.addEventListener('submit', async event => {
  event.preventDefault();
  if (pairButton.disabled) return;
  pairButton.disabled = true;
  status.textContent = '正在连接 YMtranslate…';
  try {
    const preferences = await send({ type: 'pair', key: document.getElementById('key').value.trim() });
    connected(preferences);
  } catch (error) {
    status.textContent = error.message;
  } finally {
    pairButton.disabled = false;
  }
});

open.addEventListener('click', async () => {
  if (!currentOrigin) return;
  try {
    if (!await chrome.permissions.request({ origins: [`${currentOrigin}/*`] })) return;
    await send({ type: 'setup-site' });
    window.close();
  } catch (error) { status.textContent = error.message; }
});
