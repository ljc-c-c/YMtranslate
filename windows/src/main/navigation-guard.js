const { shell } = require('electron');

// Every window loads one of the app's own pages, and each has `ym.invoke` (settings with API keys
// included). A link or HTML file dropped on a window would otherwise replace the page with one from
// anywhere, still holding that bridge, so windows never navigate away or open windows of their own;
// a web link asked for in a new window opens in the browser instead.
function guardNavigation(contents) {
  contents.on('will-navigate', (event) => event.preventDefault());
  contents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/i.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });
}

module.exports = { guardNavigation };
