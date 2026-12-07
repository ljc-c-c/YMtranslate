/* global chrome, YMStartMangaReader */
if (!globalThis.YMMangaReaderClient) {
  const send = async (action, args) => {
    const response = await chrome.runtime.sendMessage({ type: 'reader', action, args });
    if (!response?.ok) throw new Error(response?.error || 'YMtranslate is offline');
    return response.data;
  };
  globalThis.YMMangaReaderClient = YMStartMangaReader({
    request: send,
    fetchImage: url => send('browserImage', { url }),
  });
  chrome.runtime.onMessage.addListener((message, sender) => {
    if (sender.id === chrome.runtime.id && message === 'open-reader') globalThis.YMMangaReaderClient.open();
  });
}
