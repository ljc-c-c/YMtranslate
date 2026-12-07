/* global YM */
(async () => {
  const { h, t } = YM;
  const invoke = (name, ...args) => window.ym.invoke(`ocr-preview:${name}`, ...args);
  const byId = id => document.getElementById(id);
  const [picture, capture, stage, boxes, regions, message, text, pin] =
    ['picture', 'capture', 'stage', 'boxes', 'regions', 'message', 'text', 'pin'].map(byId);
  let data = {};
  let selected = -1;
  const panel = document.querySelector('main');
  const widths = [45, 26, 29];
  function resizePanel(index, amount) {
    const delta = Math.max(18 - widths[index], Math.min(widths[index + 1] - 18, amount));
    widths[index] += delta;
    widths[index + 1] -= delta;
    ['image', 'regions', 'text'].forEach((name, i) => panel.style.setProperty(`--${name}-width`, `${widths[i]}fr`));
  }
  Array.from(document.querySelectorAll('.split')).forEach((handle, index) => {
    let last;
    handle.addEventListener('pointerdown', event => {
      if (event.button !== 0) return;
      last = event.clientX;
      handle.setPointerCapture(event.pointerId);
    });
    handle.addEventListener('pointermove', event => {
      if (!handle.hasPointerCapture(event.pointerId)) return;
      resizePanel(index, (event.clientX - last) * 100 / panel.clientWidth);
      last = event.clientX;
    });
    handle.addEventListener('keydown', event => {
      if (!['ArrowLeft', 'ArrowRight'].includes(event.key)) return;
      event.preventDefault();
      resizePanel(index, event.key === 'ArrowLeft' ? -2 : 2);
    });
  });

  function fit() {
    if (!data.width || !data.height) return;
    const scale = Math.min((picture.clientWidth - 12) / data.width, (picture.clientHeight - 12) / data.height, 1);
    if (scale <= 0) return;
    stage.style.width = `${Math.round(data.width * scale)}px`;
    stage.style.height = `${Math.round(data.height * scale)}px`;
  }

  function select(index) {
    selected = index;
    [...boxes.children, ...regions.children].forEach(el => el.classList.toggle('selected', Number(el.dataset.index) === selected));
  }

  function render() {
    stage.hidden = !data.image;
    if (data.image && capture.src !== data.image) capture.src = data.image;
    const description = data.error || (data.pending ? t('win.ocr.preview.working') : !data.image ? t('win.ocr.preview.empty') : '');
    message.hidden = !description;
    message.textContent = description;
    text.textContent = data.text || '';
    boxes.replaceChildren();
    regions.replaceChildren();
    (data.lines || []).forEach((line, index) => {
      const label = line.text || '';
      const row = h('button', { type: 'button', class: 'line', 'data-index': index, text: label });
      row.addEventListener('click', () => select(index));
      regions.appendChild(row);
      if (![line.x, line.y, line.w, line.h].every(Number.isFinite) || line.w <= 0 || line.h <= 0) return;
      const box = h('button', { type: 'button', class: 'box', title: label, 'aria-label': label, 'data-index': index, style: {
        left: `${line.x / data.width * 100}%`, top: `${line.y / data.height * 100}%`,
        width: `${line.w / data.width * 100}%`, height: `${line.h / data.height * 100}%`,
      } });
      box.addEventListener('click', () => {
        select(index);
        row.scrollIntoView({ block: 'nearest' });
      });
      boxes.appendChild(box);
    });
    select(selected);
    fit();
  }

  function localize() {
    const names = { title: 'title', 'image-heading': 'image', 'regions-heading': 'regions',
      'text-heading': 'text', snip: 'snip', paste: 'paste' };
    for (const [id, name] of Object.entries(names)) byId(id).textContent = t(`win.ocr.preview.${name}`);
    pin.setAttribute('aria-label', t('shortcut_pin'));
    pin.title = t('shortcut_pin');
    document.body.classList.toggle('system-glass', Boolean(YM.state.theme.systemGlass));
    render();
  }

  await YM.init();
  pin.innerHTML = '<svg viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M10.2 1.8 14.2 5.8 12.9 6.4 10.6 5.6 9 8.7l.6 2.6-.5.5-2-2L3.6 13l-.6-.6 3.1-3.5-2-2 .5-.5 2.6.6 3.1-1.6-.8-2.3z"/></svg>';
  window.ym.on('ocr-preview:state', value => { data = value; selected = data.lines?.length ? 0 : -1; render(); });
  Object.assign(data, await invoke('get'));
  selected = data.lines?.length ? 0 : -1;
  pin.setAttribute('aria-pressed', Boolean(data.pinned));
  pin.addEventListener('click', async () => pin.setAttribute('aria-pressed', await invoke('pin')));
  byId('snip').addEventListener('click', () => invoke('snip'));
  byId('paste').addEventListener('click', () => invoke('paste'));
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape') window.ym.invoke('window:close');
    if (event.ctrlKey && event.key.toLowerCase() === 'v') { event.preventDefault(); invoke('paste'); }
  });
  document.addEventListener('ym-theme', localize);
  new ResizeObserver(fit).observe(picture);
  localize();
})();
