/* global chrome */
const endpoint = 'http://127.0.0.1:17683/manga';
const files = ['reader.js', 'controller.js', 'content.js'];

async function readerRequest(action, args) {
  const { pairKey } = await chrome.storage.local.get('pairKey');
  if (!pairKey) throw new Error('Pair this extension with YMtranslate first');
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: { Authorization: `Bearer ${pairKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ action, args }),
    redirect: 'error',
    signal: AbortSignal.timeout(60000),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || 'YMtranslate is offline');
  return data;
}

async function browserImage({ url: raw }, sender) {
  const source = new URL(raw);
  const origin = new URL(sender.url);
  if (source.protocol !== 'https:' || source.port || source.username || source.password ||
      !(source.origin === origin.origin || ['.mangadex.org', '.mangadex.network'].some(suffix => source.hostname.endsWith(suffix)))) {
    throw new Error('The browser cannot read the original manga image');
  }
  if (!await chrome.permissions.contains({ origins: [`${source.origin}/*`] })) {
    throw new Error('Allow access to the image website first');
  }
  const response = await fetch(source, { credentials: 'omit', redirect: 'error', signal: AbortSignal.timeout(12000) });
  if (!response.ok || !/^image\/(png|jpe?g|webp|gif)(?:;|$)/i.test(response.headers.get('content-type') || '')) {
    throw new Error('Manga image could not be loaded');
  }
  const reader = response.body.getReader();
  const chunks = [];
  let count = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      count += value.length;
      if (count > 8 * 1024 * 1024) throw new Error('Manga image is too large');
      chunks.push(value);
    }
  } finally {
    await reader.cancel();
  }
  const bytes = new Uint8Array(await new Blob(chunks).arrayBuffer());
  return bytes.toBase64();
}

async function onMangaHost(sender) {
  if (sender.frameId !== 0 || !sender.tab || !sender.url) return false;
  const url = new URL(sender.url);
  if (!['http:', 'https:'].includes(url.protocol)) return false;
  const config = await getPreferences();
  return config.enabled && configuredHost(config, url.hostname);
}

function configuredHost(config, hostname) {
  return config.domains.some(host => hostname === host || hostname.endsWith('.' + host));
}

let cachedPreferences;
let expires = 0;
async function getPreferences() {
  if (Date.now() >= expires) {
    cachedPreferences = await readerRequest('preferences');
    expires = Date.now() + 2000;
  }
  return cachedPreferences;
}

async function configuredPage(tab) {
  if (!tab?.id || !tab.url) throw new Error('Open a manga page in the browser first');
  const url = new URL(tab.url);
  if (!['http:', 'https:'].includes(url.protocol)) throw new Error('Open a manga page in the browser first');
  const config = await getPreferences();
  if (!config.enabled) throw new Error('请先在 YMtranslate 的「设置 → 漫画翻译」中启用。');
  if (!configuredHost(config, url.hostname)) throw new Error('请先在 YMtranslate 的「设置 → 漫画翻译」中添加此网站。');
  return url;
}

async function injectReader(tab) {
  await chrome.scripting.executeScript({ target: { tabId: tab.id }, files });
  await chrome.tabs.sendMessage(tab.id, 'open-reader');
}

async function receive(message, sender) {
  if (message.type === 'reader') {
    if (message.action === 'preferences' && sender.tab && sender.frameId === 0) return getPreferences();
    if (!await onMangaHost(sender)) throw new Error('This website is not authorized for manga translation');
    if (message.action === 'browserImage') return browserImage(message.args, sender);
    // The app downloads an image the browser could not read with the tab's site as referer, set here and
    // not by the page.
    if (message.action === 'analyze' && message.args?.url) {
      message.args = { ...message.args, referer: `${new URL(sender.url).origin}/` };
    }
    const result = await readerRequest(message.action, message.args);
    if (message.action === 'choose' || message.action === 'autoTurn') expires = 0;
    return result;
  }
  if (sender.url !== chrome.runtime.getURL('setup.html')) throw new Error('Invalid extension request');
  if (message.type === 'pair') {
    if (!/^[a-f0-9]{64}$/.test(message.key || '')) throw new Error('Enter the connection key shown in YMtranslate');
    await chrome.storage.local.set({ pairKey: message.key });
    expires = 0;
    try { return await getPreferences(); } catch (error) {
      await chrome.storage.local.remove('pairKey');
      throw error;
    }
  }
  if (message.type === 'setup-site') {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const { origin } = await configuredPage(tab);
    if (!await chrome.permissions.contains({ origins: [`${origin}/*`] })) throw new Error('Grant permission for this website first');
    const id = 'reader-' + [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(origin)))]
      .slice(0, 8).map(byte => byte.toString(16).padStart(2, '0')).join('');
    if (!(await chrome.scripting.getRegisteredContentScripts({ ids: [id] })).length) {
      await chrome.scripting.registerContentScripts([{ id, matches: [`${origin}/*`], js: files }]);
    }
    await injectReader(tab);
    return true;
  }
  if (message.type === 'status') return getPreferences();
  throw new Error('Unknown extension request');
}

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  receive(message, sender).then(data => reply({ ok: true, data }), error => reply({ ok: false, error: error.message }));
  return true;
});
chrome.commands.onCommand.addListener((command, tab) => {
  if (command === 'translate-page') configuredPage(tab).then(() => injectReader(tab)).catch(() => {});
});
