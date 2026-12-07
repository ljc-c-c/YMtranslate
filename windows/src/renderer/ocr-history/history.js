/* global YM */
(async () => {
  const { h, t } = YM;
  const byId = id => document.getElementById(id);
  const invoke = (action, data) => window.ym.invoke(`ocr-history:${action}`, data);
  const sources = {
    snipTranslate: 'ocr_history.source.snip_translate', silentScreenshotOCR: 'ocr_history.source.silent_ocr',
    pasteboardOCR: 'ocr_history.source.pasteboard_ocr', screenshotOCR: 'ocr_history.source.screenshot_ocr',
  };
  let records = [];
  let selected;
  const search = byId('search');
  const filter = byId('filter');

  async function render() {
    const query = search.value.trim().toLowerCase();
    const visible = records.filter(record => (!filter.value || record.source === filter.value) &&
      (!query || record.text.toLowerCase().includes(query) || record.app?.toLowerCase().includes(query)));
    if (!visible.some(record => record.id === selected)) selected = visible[0]?.id;
    const item = visible.find(record => record.id === selected);
    byId('records').replaceChildren(...visible.map(record => h('button', {
      class: `record${record.id === selected ? ' selected' : ''}`, type: 'button',
      onclick: () => { selected = record.id; render(); },
    }, h('span', { text: record.text }), h('small', {
      text: [t(sources[record.source]), new Date(record.date).toLocaleString()].join(' · '),
    }))));
    byId('metadata').textContent = item
      ? [t(sources[item.source]), item.app, item.language, new Date(item.date).toLocaleString()].filter(Boolean).join(' · ')
      : '';
    byId('text').textContent = item?.text || t(records.length ? 'ocr_history.no_match' : 'ocr_history.empty');
    for (const action of ['copy', 'translate', 'delete']) byId(action).disabled = !item;
    const picture = document.querySelector('figure');
    picture.hidden = true;
    if (item?.hasImage) {
      const data = await invoke('image', item.id);
      if (item.id !== selected) return;
      if (data) { byId('image').src = data; picture.hidden = false; }
    }
  }

  async function reload() {
    const result = await invoke('list');
    records = result.records;
    byId('limit').value = result.limit;
    await render();
  }

  await YM.init();
  for (const [id, key] of Object.entries({
    title: 'title', copy: 'copy', translate: 'translate_again', delete: 'delete', clear: 'clear_all',
  })) byId(id).textContent = t(`ocr_history.${key}`);
  search.placeholder = t('ocr_history.search_placeholder');
  byId('limit').setAttribute('aria-label', t('ocr_history.keep_limit_menu'));
  byId('limit').append(...[50, 100, 200, 500].map(value => h('option', { value, text: String(value) })));
  filter.append(h('option', { value: '', text: t('ocr_history.all_sources') }), ...Object.entries(sources)
    .map(([value, key]) => h('option', { value, text: t(key) })));
  search.addEventListener('input', render);
  filter.addEventListener('change', render);
  byId('limit').addEventListener('change', event => invoke('limit', Number(event.target.value)));
  for (const action of ['copy', 'translate', 'delete', 'clear']) {
    byId(action).addEventListener('click', () => invoke(action, selected));
  }
  window.ym.on('ocr-history:changed', reload);
  await reload();
})();
