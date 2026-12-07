(function () {
  const t = document.getElementById('t');
  window.ym.on('toast:show', ({ message, dark, theme }) => {
    document.documentElement.classList.toggle('dark', Boolean(dark));
    document.documentElement.classList.toggle('manga', theme === 'mangaInk');
    document.getElementById('m').textContent = message;
    t.classList.remove('show');
    void t.offsetWidth;
    t.classList.add('show');
  });
})();
