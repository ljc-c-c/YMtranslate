// Screenshot overlay: shows a frozen capture of this display; drag to select, Esc / right-click cancels.
/* global YM */
(function () {
  const shot = document.getElementById('shot');
  const sel = document.getElementById('sel');
  const size = document.getElementById('size');
  const tip = document.getElementById('tip');
  const mag = document.getElementById('mag');
  const ctx = shot.getContext('2d');
  const mctx = mag.getContext('2d');
  let img = null;
  let scale = 1;
  let start = null;
  let rect = null;

  window.ym.on('snip:image', ({ dataURL, scale: s, hideTip, dark, theme, uiLanguage }) => {
    YM.init().catch(() => {});
    document.documentElement.classList.toggle('dark', dark);
    document.documentElement.classList.toggle('manga', theme === 'mangaInk');
    scale = s || 1;
    img = new Image();
    img.onload = () => {
      shot.width = img.width;
      shot.height = img.height;
      ctx.drawImage(img, 0, 0);
    };
    img.src = dataURL;
    if (hideTip) tip.remove();
    else tip.textContent = uiLanguage === 'en' ? 'Drag to select an area · Esc to cancel' : '拖动鼠标选择识别区域 · 按 Esc 取消';
  });

  function update(e) {
    const x1 = Math.min(start.x, e.clientX);
    const y1 = Math.min(start.y, e.clientY);
    const w = Math.abs(e.clientX - start.x);
    const hgt = Math.abs(e.clientY - start.y);
    rect = { x: x1, y: y1, width: w, height: hgt };
    Object.assign(sel.style, { display: 'block', left: `${x1}px`, top: `${y1}px`, width: `${w}px`, height: `${hgt}px` });
    Object.assign(size.style, { display: 'block', left: `${x1}px`, top: `${Math.max(0, y1 - 22)}px` });
    size.textContent = `${Math.round(w * scale)} × ${Math.round(hgt * scale)}`;
  }

  function magnify(e) {
    if (!img) return;
    mag.style.display = 'block';
    mag.style.left = `${Math.min(window.innerWidth - 130, e.clientX + 18)}px`;
    mag.style.top = `${Math.min(window.innerHeight - 130, e.clientY + 18)}px`;
    mctx.imageSmoothingEnabled = false;
    mctx.clearRect(0, 0, 120, 120);
    mctx.drawImage(img, e.clientX * scale - 15, e.clientY * scale - 15, 30, 30, 0, 0, 120, 120);
    mctx.strokeStyle = 'rgba(10,132,255,.9)';
    mctx.beginPath();
    mctx.moveTo(60, 0); mctx.lineTo(60, 120); mctx.moveTo(0, 60); mctx.lineTo(120, 60);
    mctx.stroke();
  }

  window.addEventListener('mousedown', (e) => {
    if (e.button === 2) { window.ym.invoke('snip:cancel'); return; }
    start = { x: e.clientX, y: e.clientY };
    tip.style.display = 'none';
  });
  window.addEventListener('mousemove', (e) => { magnify(e); if (start) update(e); });
  window.addEventListener('mouseup', () => {
    if (!start) return;
    start = null;
    if (!rect || rect.width < 4 || rect.height < 4) { sel.style.display = 'none'; size.style.display = 'none'; return; }
    const c = document.createElement('canvas');
    c.width = Math.round(rect.width * scale);
    c.height = Math.round(rect.height * scale);
    c.getContext('2d').drawImage(img, rect.x * scale, rect.y * scale, c.width, c.height, 0, 0, c.width, c.height);
    window.ym.invoke('snip:done', { png: c.toDataURL('image/png'), rect });
  });
  window.addEventListener('keydown', (e) => { if (e.key === 'Escape') window.ym.invoke('snip:cancel'); });
  window.addEventListener('contextmenu', (e) => e.preventDefault());
})();
