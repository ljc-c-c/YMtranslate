// Bridge between the windows and the main process. Exposes a small, explicit API.
const { contextBridge, ipcRenderer, webUtils } = require('electron');

const invoke = (channel, ...args) => ipcRenderer.invoke(channel, ...args);
const on = (channel, fn) => {
  const listener = (_e, payload) => fn(payload);
  ipcRenderer.on(channel, listener);
  return () => ipcRenderer.removeListener(channel, listener);
};

contextBridge.exposeInMainWorld('ym', {
  invoke,
  on,
  pathForFile: (file) => (webUtils?.getPathForFile ? webUtils.getPathForFile(file) : file.path),
});
