// Selection query icon: hovering queries right away unless "click to query" is on, as on the Mac.
(function () {
  const b = document.getElementById('b');
  let clickQuery = false;
  let hoverTimer;
  window.ym.on('pop:show', ({ clickQuery: cq, dark, theme }) => {
    clickQuery = cq;
    document.documentElement.classList.toggle('dark', Boolean(dark));
    document.documentElement.classList.toggle('manga', theme === 'mangaInk');
    b.style.animation = 'none';
    void b.offsetWidth;
    b.style.animation = '';
  });
  b.addEventListener('mouseenter', () => {
    if (clickQuery) return;
    hoverTimer = setTimeout(() => window.ym.invoke('pop:click'), 150);
  });
  b.addEventListener('mouseleave', () => clearTimeout(hoverTimer));
  b.addEventListener('click', () => window.ym.invoke('pop:click'));
})();
