// Larger settings pages: services, shortcuts, plugins, favorites, vocabulary, disabled apps, manga, about.
/* global YM, YMLanguages, YMSettings, YMPageHelpers */
(function () {
  const { h, t } = YM;
  const X = () => window.YMSettings;
  const S = () => YM.state.settings;
  const inv = (...a) => window.ym.invoke(...a);

  // ============================================================ services
  const WINDOW_TYPES = [['mini', 'mini_window', 'scMiniWindow', 'purple'], ['fixed', 'fixed_window', 'fixedPosition', 'peach'], ['main', 'main_window', 'pageWindow', 'teal']];

  function servicePage(ctx) {
    const x = X();
    let sub = ctx.route.sub || 'translation';
    const head = h('div', { class: 'svc-head' });
    const body = h('div', { class: 'svc-body' });
    const wrap = h('div', { class: 'page full svc-wrap' }, head, body);
    const seg = x.segmented([
      { value: 'translation', title: t('service_page.translation'), glyph: 'translate', tint: 'blue' },
      { value: 'ocr', title: t('service_page.ocr'), glyph: 'textScan', tint: 'green' },
      { value: 'tts', title: t('service_page.tts'), glyph: 'speech', tint: 'purple' },
    ], sub, (v) => { sub = v; draw(); });
    head.append(x.header('service', seg));
    function draw() {
      body.style.animation = 'none';
      void body.offsetWidth;
      body.style.animation = '';
      body.replaceChildren(sub === 'translation' ? translationServices() : sub === 'ocr' ? ocrServices() : ttsServices());
    }
    draw();
    return wrap;
  }

  function translationServices() {
    const x = X();
    let windowType = 'fixed';
    let items = [];
    let selected = null;
    const listEl = h('div', { class: 'svc-list' });
    const detail = h('div', { class: 'svc-detail' });
    const left = h('div', { class: 'svc-left' });
    const typeSeg = x.segmented(WINDOW_TYPES.map(([v, k, g, tint]) => ({ value: v, title: t(k), tint })), windowType, (v) => { windowType = v; selected = null; load(); }, { fill: true });
    const addBtn = x.pill(t('win.service.add'), (e) => addMenu(e.currentTarget), { compact: true, icon: '+' });
    const removeBtn = x.pill(t('win.service.remove'), () => remove(), { compact: true, role: 'destructive', icon: '−' });
    left.append(typeSeg, listEl, h('div', { class: 'svc-controls' }, addBtn, removeBtn));
    const root = h('div', { style: { display: 'flex', flex: '1', minHeight: '0' } }, left, detail);

    async function load() {
      items = await inv('services:list', windowType);
      if (!selected || (selected !== '__window' && !items.find((i) => i.id === selected))) selected = '__window';
      renderList();
      renderDetail();
    }

    function save() {
      return inv('services:setList', windowType, items.map((i) => ({ id: i.id, enabled: i.enabled })));
    }

    let dragId = null;
    function renderList() {
      removeBtn.disabled = items.length <= 1 || !selected || selected === '__window';
      const config = h('div', { class: `svc-item${selected === '__window' ? ' selected' : ''}` }, YM.tile('pageWindow', 'teal', 20), h('div', { class: 'name', text: t('setting.service.window_configuration') }));
      config.addEventListener('click', () => { selected = '__window'; renderList(); renderDetail(); });
      listEl.replaceChildren(config, ...items.map((it) => {
        const s = x.sw(it.enabled, async (v) => { it.enabled = v; await save(); x.feedback(v ? 'enabled' : 'disabled', it.name); });
        const el = h('div', { class: `svc-item${it.id === selected ? ' selected' : ''}`, draggable: 'true' },
          YM.serviceIcon(it, 20),
          h('div', { class: 'name' }, h('div', { text: it.name }), it.model ? h('div', { class: 'sub', text: it.model }) : null),
          it.needsKey && !it.hasKey ? h('span', { class: 'warn', title: 'API Key' }) : null, s);
        el.addEventListener('click', () => { selected = it.id; renderList(); renderDetail(); });
        el.addEventListener('dragstart', (e) => { dragId = it.id; el.classList.add('dragging'); e.dataTransfer.effectAllowed = 'move'; });
        el.addEventListener('dragend', () => { el.classList.remove('dragging'); listEl.querySelectorAll('.drop-before').forEach((n) => n.classList.remove('drop-before')); });
        el.addEventListener('dragover', (e) => { e.preventDefault(); listEl.querySelectorAll('.drop-before').forEach((n) => n.classList.remove('drop-before')); el.classList.add('drop-before'); });
        el.addEventListener('drop', async (e) => {
          e.preventDefault();
          const from = items.findIndex((i) => i.id === dragId);
          const [moved] = items.splice(from, 1);
          items.splice(items.findIndex((i) => i.id === it.id), 0, moved);
          await save();
          renderList();
          x.feedback('updated', moved.name);
        });
        return el;
      }));
    }

    async function addMenu(anchor) {
      const avail = await inv('services:available', windowType);
      const groups = [
        ['service_page.badge.online', avail.filter((s) => !s.isAI && !s.isPlugin)],
        ['AI', avail.filter((s) => s.isAI && !s.isTool)],
        [t('polishing_service') === 'polishing_service' ? 'AI 工具' : 'AI', avail.filter((s) => s.isTool)],
        ['service_page.badge.plugin', avail.filter((s) => s.isPlugin)],
      ];
      const menu = [];
      for (const [title, list] of groups) {
        if (!list.length) continue;
        menu.push({ header: t(title) });
        for (const s of list) menu.push({ label: s.name, value: s.id, badge: YM.serviceIcon(s, 16) });
      }
      YM.popupMenu(anchor, menu, async (id) => {
        const desc = avail.find((s) => s.id === id);
        const newId = desc.allowsMultiple ? `${id}#${crypto.randomUUID()}` : id;
        const fresh = await inv('services:describe', newId);
        items.push({ ...(fresh || desc), id: newId, enabled: true });
        await save();
        selected = newId;
        await load();
        x.feedback('added', desc.name);
      });
    }

    async function remove() {
      if (!selected || items.length <= 1) return;
      const it = items.find((i) => i.id === selected);
      const idx = listEl.children[items.indexOf(it)];
      idx?.classList.add('leaving');
      await new Promise((r) => setTimeout(r, 200));
      items = items.filter((i) => i.id !== selected);
      selected = null;
      await save();
      await load();
      x.feedback('removed', it.name);
    }

    async function renderDetail() {
      if (selected === '__window') { detail.replaceChildren(windowConfigCard(windowType)); return; }
      const it = items.find((i) => i.id === selected);
      if (!it) { detail.replaceChildren(); return; }
      const desc = await inv('services:describe', it.id);
      detail.replaceChildren(...serviceDetail(desc, () => load()));
    }

    load();
    window.ym.on('services:changed', () => {});
    return root;
  }

  function windowConfigCard(windowType) {
    const x = X();
    const cfg = () => ({ ...(S().windowConfig || {}) });
    const toggle = (key, glyphName, tint, title) => x.toggleRow({ glyph: glyphName, tint, title, value: cfg()[windowType]?.[key] !== false, onChange: (v) => YM.setSetting('windowConfig', { ...cfg(), [windowType]: { ...cfg()[windowType], [key]: v } }) });
    return x.card({ title: 'setting.service.window_configuration', order: 1, rows: [
      toggle('showInput', 'scInputTranslate', 'blue', 'setting.service.show_input_text_field'),
      toggle('showLangBar', 'scToggleLang', 'purple', 'setting.service.show_select_language_bar'),
    ] });
  }

  // Codex: local CLI, or the managed component with ChatGPT sign-in.
  function codexAccountRow(desc) {
    const x = X();
    const box = h('div', { class: 'row-block', style: { display: 'flex', flexDirection: 'column', gap: '8px' } });
    async function draw() {
      if ((desc.settings.accessMode || 'localCLI') !== 'managed') {
        const found = await inv('agents:detect', 'codex', desc.settings.binaryPath);
        box.replaceChildren(h('div', { class: 'sub', style: { fontSize: '12px', color: found ? 'var(--text-2)' : '#e4433c' }, text: found ? `✓ ${found}` : t('service.codex_cli.not_installed') === 'service.codex_cli.not_installed' ? '未检测到 Codex CLI（npm install -g @openai/codex），或改用 ChatGPT 登录' : t('service.codex_cli.not_installed') }));
        return;
      }
      const st = await inv('codex:status');
      const line = (text, color) => h('div', { style: { fontSize: '12px', color: color || 'var(--text-2)' }, text });
      const btns = h('div', { style: { display: 'flex', gap: '8px', flexWrap: 'wrap' } });
      const items = [line(t('service.codex_cli.managed.description'))];
      if (st.progress != null) {
        items.push(line(`${t('service.codex_cli.component.downloading')} ${Math.round(st.progress * 100)}%`));
        btns.append(x.pill(t('service.codex_cli.managed.cancel'), () => inv('codex:cancelInstall'), { compact: true }));
      } else if (!st.installed) {
        items.push(line(t('service.codex_cli.component.missing')));
        btns.append(x.pill(t('service.codex_cli.component.download'), () => inv('codex:install').catch((e) => x.feedback('shortcutConflict', '', String(e.message).split(': ').pop())), { role: 'primary', compact: true }));
      } else if (st.authorizing) {
        items.push(line(t('service.codex_cli.managed.status.authorizing')));
        btns.append(x.pill(t('service.codex_cli.managed.reopen_browser'), () => inv('codex:login'), { compact: true }), x.pill(t('service.codex_cli.managed.cancel'), () => inv('codex:cancelLogin'), { compact: true }));
      } else if (st.loggedIn) {
        items.push(line('✓ ChatGPT', '#25A346'));
        btns.append(x.pill(t('service.codex_cli.managed.logout'), () => inv('codex:logout'), { compact: true, role: 'destructive' }));
      } else {
        btns.append(x.pill(t('service.codex_cli.managed.login'), () => inv('codex:login'), { role: 'primary', compact: true }));
      }
      btns.append(x.pill(t('service.codex_cli.managed.refresh'), draw, { compact: true }));
      box.replaceChildren(...items, btns);
    }
    draw();
    const off = window.ym.on('codex:changed', () => (box.isConnected ? draw() : off()));
    return box;
  }

  function mdictFilesRow(desc, onChanged) {
    const x = X();
    const box = h('div', { class: 'row-block', style: { display: 'flex', flexDirection: 'column', gap: '6px' } });
    async function save(list) {
      await inv('services:setSettings', desc.id, { dictionaries: list });
      desc.settings.dictionaries = list;
      draw();
      onChanged?.();
    }
    async function draw() {
      const files = desc.settings.dictionaries || [];
      const infos = await inv('mdict:inspect', files);
      const rows = infos.map((d) => {
        const del = h('button', { class: 'icon-btn', text: '✕', style: { opacity: 1 } });
        del.addEventListener('click', () => save(files.filter((f) => f !== d.path)));
        return h('div', { class: 'list-row', style: { padding: '6px 4px' } }, YM.serviceIcon({ icon: 'MDict' }, 22), h('div', { class: 'main' }, h('div', { class: 't', text: d.title || d.path.split(/[\\/]/).pop() }), h('div', { class: 's', text: d.error ? d.error : `${d.entries} 词条${d.mdd ? ` · ${d.mdd} MDD` : ''} · ${d.path}` })), del);
      });
      box.replaceChildren(...rows, h('div', {}, x.pill('添加 .mdx 词典…', async () => {
        const picked = await inv('mdict:choose');
        if (!picked) return;
        const ok = picked.filter((p) => !p.error).map((p) => p.path);
        picked.filter((p) => p.error).forEach((p) => x.feedback('shortcutConflict', p.path.split(/[\\/]/).pop(), p.error));
        if (ok.length) { await save([...new Set([...files, ...ok])]); x.feedback('added', t('service.mdict.name')); }
      }, { compact: true, icon: '+' })), h('div', { class: 'sub', style: { fontSize: '11px', color: 'var(--text-2)' }, text: '同目录下同名的 .mdd 资源文件（图片、样式、发音）会自动加载。' }));
    }
    draw();
    return box;
  }

  function serviceDetail(desc, onChanged) {
    const x = X();
    const out = [];
    const name = h('div', { class: 'name', text: desc.name, title: t('win.service.rename') });
    const startRename = () => {
      name.contentEditable = 'true';
      name.focus();
      document.getSelection().selectAllChildren(name);
    };
    name.addEventListener('dblclick', startRename);
    name.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); name.blur(); } if (e.key === 'Escape') { name.textContent = desc.name; name.blur(); } });
    name.addEventListener('blur', async () => {
      if (name.contentEditable !== 'true') return;
      name.contentEditable = 'false';
      const v = name.textContent.trim();
      await inv('services:setSettings', desc.id, { name: v === desc.defaultName ? '' : v });
      name.textContent = v || desc.defaultName;
      x.feedback('updated', v || desc.defaultName);
      onChanged();
    });
    const pencil = h('button', { class: 'pencil', text: '✎', onclick: startRename });
    out.push(h('div', { class: 'head' }, YM.serviceIcon(desc, 40), name, pencil));

    if (desc.riskKey) out.push(h('div', { class: 'card-footer', style: { padding: '0 2px', color: '#c25700' }, text: `⚠︎ ${t(desc.riskKey)}` }));
    const fields = [];
    for (const f of desc.config || []) {
      if (f.type === 'codexAccount') fields.push(codexAccountRow(desc));
      else if (f.type === 'mdictFiles') fields.push(mdictFilesRow(desc, onChanged));
      else fields.push(fieldRow(desc, f, onChanged));
    }
    if (fields.length) out.push(x.card({ title: 'service.configuration.title', order: 1, rows: fields }));

    if (desc.isAI) out.push(promptModesCard(desc.scope));
    if (desc.type === 'MDict') { /* dictionary: no prompt modes */ }

    const validate = x.pill(t('win.service.validate'), async () => {
      validate.disabled = true;
      try {
        const r = await inv('services:validate', desc.id);
        x.feedback('enabled', t('win.service.validate.ok'), r.translation ? `“${r.translation.slice(0, 30)}”` : '');
      } catch (e) {
        x.feedback('shortcutConflict', '', String(e.message || e).replace(/^Error invoking remote method '[^']+': (Error: )?/, ''));
      } finally { validate.disabled = false; }
    }, { role: 'primary' });
    out.push(h('div', { style: { display: 'flex', gap: '8px' } }, validate));
    return out;
  }

  function fieldRow(desc, f, onChanged) {
    const x = X();
    const settings = desc.settings || {};
    const isPluginOpt = f.key.startsWith('options.');
    const current = isPluginOpt ? settings.options?.[f.key.slice(8)] ?? f.default ?? '' : settings[f.key] ?? f.default ?? '';
    const label = f.titleText || (YM.t(f.titleKey) === f.titleKey ? fallbackLabel(f.key) : YM.t(f.titleKey));
    const persist = async (v) => {
      if (isPluginOpt) await inv('plugins:setOptions', desc.id.slice(10), { [f.key.slice(8)]: v });
      else await inv('services:setSettings', desc.id, { [f.key]: v });
      x.feedback('updated', label);
      onChanged?.();
    };
    let control;
    if (f.type === 'select') {
      control = x.picker(f.options.map(([v, k]) => ({ value: v, label: YM.t(k) === k ? k : YM.t(k) })), current || f.options[0][0], persist);
    } else if (f.type === 'model') {
      const models = desc.models?.length ? desc.models : f.options || [];
      const opts2 = [...new Set([current, ...models].filter(Boolean))].map((m) => ({ value: m, label: m }));
      control = h('div', { style: { display: 'flex', gap: '6px' } });
      const input = h('input', { class: 'field', value: current || models[0] || '', placeholder: models[0] || '', spellcheck: 'false' });
      input.addEventListener('change', () => persist(input.value.trim()));
      const pk = h('button', { class: 'pill compact', text: '▾' });
      pk.addEventListener('click', () => YM.popupMenu(pk, opts2.map((o) => ({ ...o, checked: o.value === input.value })), (v) => { input.value = v; persist(v); }, { align: 'right' }));
      control.append(input, pk);
    } else if (f.type === 'backend') {
      control = x.picker([{ value: '', label: '—' }], current, persist);
      inv('services:aiList').then((list) => control.setOptions([{ value: '', label: '自动选择已配置的 AI 服务' }, ...list.map((s) => ({ value: s.id, label: s.name }))]));
    } else {
      const input = h('input', { class: 'field', type: f.type === 'secret' ? 'password' : 'text', value: current, placeholder: f.placeholder || desc.defaultEndpoint || '', spellcheck: 'false', autocomplete: 'off' });
      input.addEventListener('change', () => persist(input.value.trim()));
      control = f.type === 'secret' ? h('div', { class: 'secret' }, input, h('button', { class: 'eye', text: '👁', onclick: () => { input.type = input.type === 'password' ? 'text' : 'password'; } })) : input;
    }
    return h('div', { class: 'form-row' }, h('label', { text: label }), control);
  }

  function fallbackLabel(key) {
    return { apiKey: 'API Key', endpoint: 'API Endpoint', model: 'Model', models: 'Models', appId: 'App ID', accessKeyId: 'Access Key ID', translationMode: '翻译方式' }[key] || key;
  }

  function promptModesCard(scope) {
    const x = X();
    const titleKey = { translation: 'prompt_mode.section.title', polishing: 'prompt_mode.polishing.title', summary: 'prompt_mode.summary.title', explain: 'prompt_mode.explain.title' }[scope];
    const footKey = { translation: 'prompt_mode.section.footnote', polishing: 'prompt_mode.polishing.footnote', summary: 'prompt_mode.summary.footnote', explain: 'prompt_mode.explain.footnote' }[scope];
    const holder = h('div', {});
    const block = x.card({ title: titleKey, footer: footKey, order: 2, rows: [holder] });
    async function draw() {
      const { modes, active, defaults } = await inv('prompts:get', scope);
      const label = (m) => (m.name?.trim() ? m.name : m.titleKey ? t(m.titleKey) : t('prompt_mode.custom.untitled'));
      const rows = [];
      const seg = x.segmented(modes.map((m) => ({ value: m.id, title: label(m), tint: 'peach' })), active, async (v) => { await inv('prompts:setActive', scope, v); x.feedback('updated', t(titleKey)); draw(); });
      rows.push(h('div', { class: 'row-block', style: { overflowX: 'auto' } }, seg));
      const cur = modes.find((m) => m.id === active) || modes[0];
      const nameInput = h('input', { class: 'field', value: cur.name || '', placeholder: label(cur) });
      const sys = h('textarea', { class: 'field', rows: 5 });
      sys.value = cur.systemPrompt || '';
      const user = h('textarea', { class: 'field', rows: 2, placeholder: t({ translation: 'prompt_mode.field.user_prompt.placeholder', polishing: 'prompt_mode.polishing.user_prompt.placeholder', summary: 'prompt_mode.summary.user_prompt.placeholder', explain: 'prompt_mode.explain.user_prompt.placeholder' }[scope]) });
      user.value = cur.userPrompt || '';
      const persist = async () => {
        const next = modes.map((m) => (m.id === cur.id ? { ...m, name: nameInput.value.trim(), systemPrompt: sys.value, userPrompt: user.value } : m));
        await inv('prompts:setModes', scope, next);
        x.feedback('updated', label(cur));
      };
      [nameInput, sys, user].forEach((el) => el.addEventListener('change', persist));
      const isBuiltIn = defaults.some((d) => d.id === cur.id);
      const actions = h('div', { style: { display: 'flex', gap: '8px', flexWrap: 'wrap' } },
        x.pill(t('prompt_mode.action.add'), async () => {
          const id = crypto.randomUUID();
          const next = [...modes, { id, name: t('prompt_mode.custom.new_name_format', modes.length - defaults.length + 1), systemPrompt: defaults[0].systemPrompt, userPrompt: '' }];
          await inv('prompts:setModes', scope, next);
          await inv('prompts:setActive', scope, id);
          x.feedback('added', t('prompt_mode.custom.untitled'));
          draw();
        }, { compact: true, icon: '+' }),
        isBuiltIn ? x.pill(t('prompt_mode.action.reset'), async () => {
          const d = defaults.find((m) => m.id === cur.id);
          await inv('prompts:setModes', scope, modes.map((m) => (m.id === cur.id ? { ...d } : m)));
          x.feedback('updated', label(cur));
          draw();
        }, { compact: true }) : x.pill(t('prompt_mode.action.delete'), async () => {
          await inv('prompts:setModes', scope, modes.filter((m) => m.id !== cur.id));
          await inv('prompts:setActive', scope, defaults[0].id);
          x.feedback('removed', label(cur));
          draw();
        }, { compact: true, role: 'destructive' }));
      rows.push(h('div', { class: 'form-row' }, h('label', { text: t('prompt_mode.field.name') }), nameInput));
      rows.push(h('div', { class: 'form-row' }, h('label', { text: 'System Prompt' }), sys));
      rows.push(h('div', { class: 'form-row' }, h('label', { text: t('prompt_mode.field.user_prompt') }), user));
      rows.push(h('div', { class: 'row-block' }, actions));
      holder.replaceChildren(...rows);
    }
    draw();
    return block;
  }

  function radioRow({ icon, title, subtitle, selected, onPick }) {
    const x = X();
    const dot = h('span', { style: { width: '18px', height: '18px', borderRadius: '50%', flex: 'none', boxShadow: selected ? 'inset 0 0 0 5.5px var(--accent)' : 'inset 0 0 0 1.5px var(--text-3)', background: 'var(--paper)', transition: 'box-shadow .3s var(--spring-spring)' } });
    const r = x.row({ title, subtitle, control: dot, onTap: onPick });
    if (icon) r.prepend(icon);
    return r;
  }

  // OCRVisionModelSheet: an OpenAI-compatible vision model registered only for OCR.
  async function visionSheet(id, onDone) {
    const x = X();
    const isNew = !id;
    const cur = isNew ? {} : (await inv('ocr:profile', id)) || {};
    const field = (key, label, attrs = {}) => {
      const input = h('input', { class: 'field', value: cur[key] ?? '', spellcheck: 'false', autocomplete: 'off', ...attrs });
      return [input, h('div', { class: 'form-row' }, h('label', { text: label }), input)];
    };
    const [name, nameRow] = field('name', t('service_page.ocr.vision.name'), { placeholder: t('service_page.ocr.vision.default_name') });
    const [endpoint, endpointRow] = field('endpoint', t('service_page.tts.endpoint'), { placeholder: 'https://api.siliconflow.cn/v1/chat/completions' });
    const [apiKey, keyRow] = field('apiKey', t('service_page.tts.api_key'), { type: 'password' });
    const [model, modelRow] = field('model', t('service_page.tts.model'), { placeholder: 'Qwen/Qwen2.5-VL-72B-Instruct' });
    const canSave = () => {
      try { const u = new URL(endpoint.value.trim()); if (!['http:', 'https:'].includes(u.protocol) || !u.hostname) return false; } catch { return false; }
      const m = model.value.trim();
      return Boolean(m) && !m.includes(',');
    };
    const close = () => { back.classList.add('closing'); setTimeout(() => back.remove(), 180); document.removeEventListener('keydown', onKey, true); };
    const save = async () => {
      if (!canSave()) return;
      try {
        const p = await inv('ocr:saveProfile', { id, name: name.value, endpoint: endpoint.value, apiKey: apiKey.value, model: model.value });
        x.feedback(isNew ? 'added' : 'updated', p.name);
        close();
        onDone?.();
      } catch (e) { x.feedback('shortcutConflict', '', String(e.message).replace(/^Error invoking remote method '[^']+': (Error: )?/, '')); }
    };
    const saveBtn = x.pill(t(isNew ? 'service_page.add.confirm' : 'service_page.ocr.vision.save'), save, { role: 'primary' });
    const sync = () => { saveBtn.disabled = !canSave(); };
    [endpoint, model].forEach((i) => i.addEventListener('input', sync));
    sync();
    const del = isNew ? null : x.pill(t('common.delete'), async () => {
      if (!confirm(t('service_page.ocr.vision.delete_confirm'))) return;
      await inv('ocr:deleteProfile', id);
      x.feedback('removed', cur.name || t('service_page.ocr.vision.default_name'));
      close();
      onDone?.();
    }, { role: 'destructive' });
    const sheet = h('div', { class: 'sheet', role: 'dialog', 'aria-modal': 'true' },
      x.card({ title: isNew ? 'service_page.ocr.add_vision' : 'service_page.ocr.vision.edit', footer: 'service_page.ocr.vision.hint', rows: [nameRow, endpointRow, keyRow, modelRow] }),
      h('div', { class: 'sheet-actions' }, del, h('span', { style: { flex: '1' } }), x.pill(t('ocr_history.cancel'), close), saveBtn));
    const back = h('div', { class: 'sheet-backdrop' }, sheet);
    back.addEventListener('mousedown', (e) => { if (e.target === back) close(); });
    const onKey = (e) => {
      if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); }
      else if (e.key === 'Enter' && e.target.tagName === 'INPUT') { e.preventDefault(); save(); }
    };
    document.addEventListener('keydown', onKey, true);
    document.body.append(back);
    (isNew ? endpoint : name).focus();
  }

  function ocrServices() {
    const x = X();
    const wrap = h('div', { class: 'page', style: { paddingTop: '20px', width: '100%' } });
    const fmtSize = (n) => (n >= 1e6 ? `${(n / 1048576).toFixed(1)} MB` : `${Math.round(n / 1024)} KB`);
    async function draw() {
      const list = await inv('ocr:services');
      const localModels = await inv('models:list');
      const subtitleOf = (s) => (s.subtitleKey ? t(s.subtitleKey) : s.id === 'windows' ? '系统自带识别，需要 Windows 10/11 对应语言的 OCR 组件' : s.id === 'youdao' ? '在线识别，图片会发送给有道' : s.custom ? t('service_page.badge.online') : t('service_page.badge.plugin'));
      const rows = list.filter((s) => s.usable).map((s) => {
        const r = radioRow({
          icon: s.glyph ? YM.tile(s.glyph, s.model === 'manga' ? 'peach' : 'green', 28) : s.custom ? YM.tile('preview', 'purple', 28) : YM.serviceIcon({ icon: s.icon, iconPath: s.iconFile }, 28), title: s.name, subtitle: subtitleOf(s),
          selected: S().ocrService === s.id,
          onPick: async () => { await inv('ocr:select', s.id); x.feedback('updated', s.name); draw(); },
        });
        if (s.custom) {
          // The pencil sits before the radio dot, as on the Mac.
          const edit = h('button', { class: 'icon-btn', title: t('service_page.ocr.vision.edit'), 'aria-label': t('service_page.ocr.vision.edit'), text: '✎' });
          edit.addEventListener('click', (e) => { e.stopPropagation(); visionSheet(s.id.slice('CustomOCR#'.length), draw); });
          r.lastElementChild?.before(edit);
        }
        return r;
      });
      const addVision = h('div', { class: 'row-block' }, x.pill(t('service_page.ocr.add_vision'), () => visionSheet(null, draw), { compact: true, icon: '+' }));
      // Local models: the general model ships with the app; the manga model downloads on demand.
      const modelRows = localModels.map((m) => {
        const ctl = h('div', { style: { display: 'flex', gap: '6px', alignItems: 'center' } });
        if (m.bundled) ctl.append(h('span', { class: 'chip', style: { '--t2': '#25A346' } }, h('span', { class: 'dot' }), h('span', { text: `内置 · ${fmtSize(m.size)}` })));
        else if (m.progress != null) {
          ctl.append(h('span', { style: { fontSize: '12px', color: 'var(--text-2)', fontVariantNumeric: 'tabular-nums' }, text: `${Math.round(m.progress * 100)}%` }), x.pill(t('local_ocr.cancel'), () => inv('models:cancel', m.id), { compact: true }));
        } else if (m.downloaded) {
          ctl.append(h('span', { class: 'chip', style: { '--t2': '#25A346' } }, h('span', { class: 'dot' }), h('span', { text: t('local_ocr.downloaded') })),
            x.pill(t('local_ocr.delete'), async () => { if (!confirm(`${t('local_ocr.delete.confirm', t(m.titleKey))}\n${t('local_ocr.delete.message')}`)) return; await inv('models:delete', m.id); x.feedback('removed', t(m.titleKey)); }, { compact: true, role: 'destructive' }));
        } else {
          ctl.append(x.pill(t('local_ocr.download', fmtSize(m.size)), () => inv('models:download', m.id), { compact: true, role: 'primary', tint: 'green' }));
        }
        const r = x.row({ glyph: m.id === 'manga' ? 'booksInfo' : 'textScan', tint: m.id === 'manga' ? 'peach' : 'green', title: t(m.titleKey), subtitle: m.failed ? `✕ ${m.failed}` : t(m.subtitleKey), control: ctl });
        return r;
      });
      // Query window quick switch: two or more checked services show the "识别：" chip.
      const switcher = new Set(S().ocrSwitcherServiceIDs || []);
      const switchRows = list.filter((s) => s.usable && !String(s.id).startsWith('BobPlugin#')).map((s) => {
        const box = h('input', { type: 'checkbox', style: { width: '16px', height: '16px', accentColor: 'var(--accent)' } });
        box.checked = switcher.has(s.id);
        box.addEventListener('change', async () => {
          const next = new Set(S().ocrSwitcherServiceIDs || []);
          if (box.checked) next.add(s.id); else next.delete(s.id);
          await YM.setSetting('ocrSwitcherServiceIDs', [...next]);
          x.feedback('updated', t('local_ocr.switcher.header'));
        });
        const r = x.row({ title: s.name, subtitle: S().ocrService === s.id ? t('local_ocr.switcher.current') : null, control: box, onTap: (e) => { if (e.target !== box) box.click(); } });
        return r;
      });
      const ocrCard = x.card({ title: 'service_page.ocr.header', footer: 'setting.advance.ocr_service.description', order: 0, rows: [...rows, addVision] });
      ocrCard.querySelector('.card-footer')?.append(h('div', { style: { marginTop: '4px' }, text: t('service_page.ocr.custom_hint') }));
      wrap.replaceChildren(
        ocrCard,
        x.card({ title: 'local_ocr.section.header', footer: 'local_ocr.section.footer', order: 1, rows: modelRows }),
        x.card({ title: 'local_ocr.switcher.header', footer: 'local_ocr.switcher.footer', order: 2, rows: switchRows }));
      requestAnimationFrame(() => wrap.classList.add('no-anim'));
    }
    draw();
    const off = window.ym.on('models:changed', () => (wrap.isConnected ? draw() : off()));
    return h('div', { style: { flex: '1', overflowY: 'auto' } }, wrap);
  }

  function ttsServices() {
    const x = X();
    const wrap = h('div', { class: 'page', style: { paddingTop: '20px', width: '100%' } });
    async function draw() {
      const list = await inv('tts:services');
      const profiles = await inv('tts:profiles');
      const iconFor = (s) => (s.custom ? YM.tile('speech', 'purple', 28) : YM.serviceIcon({ icon: s.id === 'system' ? 'Microsoft' : s.id === 'youdao' ? 'Youdao' : s.id === 'google' ? 'Google' : 'BobPlugin' }, 28));
      const rows = list.map((s) => radioRow({
        icon: iconFor(s), title: s.name, subtitle: s.id.startsWith('BobPlugin#') ? t('service_page.tts.plugin_hint', s.name) : null,
        selected: S().ttsService === s.id,
        onPick: async () => { await YM.setSetting('ttsService', s.id); x.feedback('updated', s.name); draw(); },
      }));
      const voices = speechSynthesis.getVoices();
      const voice = x.pickerRow({ key: 'ttsVoice', glyph: 'speech', tint: 'purple', title: 'service_page.tts.voice', options: [{ value: '', label: '自动（按语言选择）' }, ...voices.map((v) => ({ value: v.voiceURI, label: `${v.name} (${v.lang})` }))] });
      const rate = x.pickerRow({ key: 'ttsRate', glyph: 'autoPlay', tint: 'pink', title: 'service_page.tts.speed', options: [0.75, 0.9, 1, 1.15, 1.3, 1.5].map((v) => ({ value: v, label: `${v}×` })) });
      const youdaoWord = x.toggleRow({ key: 'preferYoudaoTTSForEnglishWord', glyph: 'youdaoVoice', tint: 'red', title: 'setting.advance.prefer_youdao_tts_for_english_word', subtitle: 'setting.advance.prefer_youdao_tts_for_english_word_desc' });
      const previewText = h('input', { class: 'field', value: t('service_page.tts.preview_default_text') });
      const play = x.pill(t('service_page.tts.preview'), () => window.YMTTS.speak(previewText.value, 'Simplified-Chinese'), { role: 'primary', icon: '▶' });

      // Custom OpenAI-compatible TTS profiles (CustomTTSService).
      const saveProfiles = (next) => inv('tts:saveProfiles', next);
      const profileBlocks = profiles.map((p, i) => {
        const field = (key, label, attrs = {}) => {
          const input = h('input', { class: 'field', value: p[key] ?? '', spellcheck: 'false', autocomplete: 'off', ...attrs });
          input.addEventListener('change', async () => {
            const cur = await inv('tts:profiles');
            await saveProfiles(cur.map((q) => (q.id === p.id ? { ...q, [key]: key === 'speed' ? Number(input.value) || 1 : input.value.trim() } : q)));
            x.feedback('updated', label);
          });
          return h('div', { class: 'form-row' }, h('label', { text: label }), input);
        };
        const testBtn = x.pill(t('service_page.tts.preview'), async () => {
          testBtn.disabled = true;
          try { const url = await inv('tts:custom', p.id, previewText.value, { useCache: false }); new Audio(url).play(); x.feedback('enabled', t('service_page.tts.preview_ok')); }
          catch (e) { x.feedback('shortcutConflict', '', String(e.message).replace(/^Error invoking remote method '[^']+': (Error: )?/, '').slice(0, 120)); }
          finally { testBtn.disabled = false; }
        }, { compact: true, icon: '▶' });
        const del = x.pill(t('service_page.tts.delete_custom'), async () => {
          const cur = await inv('tts:profiles');
          await saveProfiles(cur.filter((q) => q.id !== p.id));
          if (S().ttsService === `CustomTTS#${p.id}`) await YM.setSetting('ttsService', 'system');
          x.feedback('removed', p.name || t('custom_tts.name'));
          draw();
        }, { compact: true, role: 'destructive' });
        return h('div', { style: { borderTop: i ? '1px solid var(--divider)' : '0', paddingTop: '4px' } },
          field('name', t('service_page.ocr.vision.name'), { placeholder: t('service_page.tts.profile_name', i + 1) }),
          field('endpoint', t('service_page.tts.endpoint'), { placeholder: 'https://api.openai.com/v1/audio/speech' }),
          field('apiKey', t('service_page.tts.api_key'), { type: 'password', placeholder: t('service_page.tts.api_key_prompt') }),
          field('model', t('service_page.tts.model'), { placeholder: 'gpt-4o-mini-tts' }),
          field('voice', t('service_page.tts.voice'), { placeholder: 'alloy' }),
          field('speed', t('service_page.tts.speed'), { type: 'number', step: '0.05', min: '0.25', max: '4' }),
          h('div', { class: 'row-block', style: { display: 'flex', gap: '8px' } }, testBtn, del));
      });
      const addBtn = x.pill(t('service_page.tts.add_custom'), async () => { await inv('tts:newProfile'); x.feedback('added', t('custom_tts.name')); draw(); }, { compact: true, icon: '+' });

      wrap.replaceChildren(
        x.card({ title: 'service_page.tts.header', order: 0, rows }),
        x.card({ title: 'service_page.tts.custom_header', footer: 'service_page.tts.custom_hint', order: 1, rows: [...profileBlocks, h('div', { class: 'row-block' }, addBtn)] }),
        x.card({ title: 'service_page.tts.custom_section', order: 2, rows: [voice, rate, youdaoWord, h('div', { class: 'form-row' }, h('label', { text: t('service_page.tts.preview_text') }), h('div', { style: { display: 'flex', gap: '8px' } }, previewText, play))] }));
      requestAnimationFrame(() => wrap.classList.add('no-anim'));
    }
    draw();
    speechSynthesis.onvoiceschanged = () => wrap.isConnected && draw();
    return h('div', { style: { flex: '1', overflowY: 'auto' } }, wrap);
  }

  // ============================================================ shortcuts
  const SCOPES = {
    translate: { titleKey: 'setting.shortcut.scope.translate', hint: 'setting.shortcut.scope.global_hint', glyph: 'translate', tint: 'blue', groups: [
      { titleKey: 'setting.shortcut.group.lookup', tint: 'blue', actions: ['selectTranslate', 'inputTranslate', 'snipTranslate', 'mangaTranslation', 'pasteboardTranslate', 'showMiniWindow', 'toggleAutoSelectText'] },
      { titleKey: 'setting.shortcut.group.replace', tint: 'purple', actions: ['translateAndReplace', 'polishAndReplace'] },
    ] },
    ocr: { titleKey: 'setting.shortcut.scope.ocr', hint: 'setting.shortcut.scope.global_hint', glyph: 'textScan', tint: 'green', groups: [
      { titleKey: 'setting.shortcut.group.ocr', tint: 'green', actions: ['screenshotOCR', 'silentScreenshotOCR', 'pasteboardOCR', 'showOCRWindow'] },
    ] },
    inApp: { titleKey: 'setting.shortcut.scope.in_app', hint: 'setting.shortcut.scope.in_app_hint', glyph: 'pageWindow', tint: 'purple', groups: [
      { titleKey: 'setting.shortcut.group.editing', tint: 'peach', actions: ['focus', 'clearInput', 'clearAll', 'copy', 'copyFirstResult'] },
      { titleKey: 'setting.shortcut.group.control', tint: 'teal', actions: ['play', 'retry', 'toggle', 'pin', 'hide', 'increaseFontSize', 'decreaseFontSize'] },
      { titleKey: 'setting.shortcut.group.open_in', tint: 'indigo', actions: ['google', 'eudic', 'bingDict'] },
    ] },
  };
  const ACTION = {
    inputTranslate: ['menu_input_translate', 'scInputTranslate'], snipTranslate: ['menu_screenshot_Translate', 'scSnipTranslate'], mangaTranslation: ['setting.manga.title', 'booksInfo'],
    selectTranslate: ['menu_selectWord_Translate', 'scSelectTranslate'], toggleAutoSelectText: ['shortcut_toggle_auto_select_text', 'queryIcon'], showMiniWindow: ['menu_show_mini_window', 'scMiniWindow'],
    pasteboardTranslate: ['menu_pasteboard_translate', 'scPasteTranslate'], polishAndReplace: ['menu_polish_and_replace', 'scPolishReplace'], translateAndReplace: ['menu_translate_and_replace', 'scTranslateReplace'],
    silentScreenshotOCR: ['menu_silent_screenshot_OCR', 'scSilentOCR'], screenshotOCR: ['menu_screenshot_OCR', 'scScreenshotOCR'], pasteboardOCR: ['menu_pasteboard_OCR', 'scPasteOCR'], showOCRWindow: ['menu_show_ocr_window', 'scOCRWindow'],
    clearInput: ['shortcut_clear_input', 'clearInput'], clearAll: ['shortcut_clear_all', 'scClearAll'], copy: ['shortcut_copy', 'scCopy'], copyFirstResult: ['shortcut_copy_first_translated_text', 'scCopyResult'],
    focus: ['shortcut_focus', 'scFocus'], play: ['shortcut_play', 'scPlay'], retry: ['retry', 'scRetry'], toggle: ['toggle_languages', 'scToggleLang'], pin: ['pin', 'pinWindow'], hide: ['hide', 'hideMain'],
    increaseFontSize: ['shortcut_increase_font', 'scFontUp'], decreaseFontSize: ['shortcut_decrease_font', 'scFontDown'], google: ['open_in_google', 'linkGoogle'], eudic: ['open_in_eudic', 'linkEudic'], bingDict: ['win.open_in_bing', 'linkDictionary'],
  };
  const ALL_ACTIONS = Object.values(SCOPES).flatMap((s) => s.groups.flatMap((g) => g.actions));
  const GLOBAL = [...SCOPES.translate.groups, ...SCOPES.ocr.groups].flatMap((g) => g.actions);

  function shortcutPage(ctx) {
    const x = X();
    let scope = ctx.route.sub || 'translate';
    const assigned = () => ALL_ACTIONS.filter((a) => S().shortcuts[a]).length;
    const summary = x.chip(t('setting.shortcut.summary', assigned(), ALL_ACTIONS.length), 'indigo');
    const holder = h('div', { style: { display: 'flex', flexDirection: 'column', gap: '20px' } });
    const pg = x.page('shortcut', summary, holder);
    function draw() {
      const seg = x.segmented(Object.entries(SCOPES).map(([id, s]) => {
        const acts = s.groups.flatMap((g) => g.actions);
        return { value: id, title: t(s.titleKey), glyph: s.glyph, tint: s.tint, badge: `${acts.filter((a) => S().shortcuts[a]).length}/${acts.length}` };
      }), scope, (v) => { scope = v; draw(); }, { fill: true });
      const hint = h('div', { style: { display: 'flex', gap: '6px', fontSize: '11.5px', color: 'var(--text-2)', paddingLeft: '6px' } }, h('span', { text: '💡' }), h('span', { text: t(SCOPES[scope].hint) }));
      const top = h('div', { class: 'card-block', style: { gap: '10px' } }, seg, hint);
      const cards = SCOPES[scope].groups.map((g, i) => x.card({ title: g.titleKey, order: i + 1, rows: g.actions.map((a) => recorderRow(a, g.tint, () => { summary.update(t('setting.shortcut.summary', assigned(), ALL_ACTIONS.length)); draw(); })) }));
      holder.replaceChildren(top, ...cards);
    }
    draw();
    return pg;
  }

  function recorderRow(action, tint, onChange) {
    const x = X();
    const [titleKey, glyphName] = ACTION[action];
    const box = h('button', { class: 'keycap-box' });
    let recording = false;
    const render = () => {
      const acc = S().shortcuts[action];
      box.classList.toggle('recording', recording);
      if (recording) { box.replaceChildren(h('span', { class: 'placeholder', text: t('setting.shortcut.recorder.recording') })); return; }
      if (!acc) { box.replaceChildren(h('span', { class: 'placeholder', text: t('setting.shortcut.recorder.placeholder') })); return; }
      const clear = h('span', { class: 'x', text: '✕', title: t('setting.shortcut.recorder.clear') });
      clear.addEventListener('click', async (e) => { e.stopPropagation(); await saveAcc(''); x.feedback('shortcutCleared', t(titleKey)); });
      box.replaceChildren(...YM.prettyAccelerator(acc).map((k) => h('span', { class: 'keycap', text: k })), clear);
    };
    async function saveAcc(acc) {
      await YM.setSetting('shortcuts', { ...S().shortcuts, [action]: acc });
      render();
      r.tile?.setActive(Boolean(acc));
      onChange();
    }
    let offKey = null;
    const onKey = async (e) => {
      e.preventDefault?.();
      e.stopPropagation?.();
      if (!recording) return;
      const plain = !e.ctrlKey && !e.altKey && !e.shiftKey && !e.metaKey;
      if (plain && (e.code === 'Escape' || e.key === 'Escape')) { stop(); return; }
      if (plain && (e.code === 'Backspace' || e.code === 'Delete' || e.key === 'Backspace' || e.key === 'Delete')) { stop(); await saveAcc(''); x.feedback('shortcutCleared', t(titleKey)); return; }
      const acc = YM.eventAccelerator(e);
      if (!acc) return;
      const isGlobal = GLOBAL.includes(action);
      if (isGlobal && !/Ctrl|Alt|Super/.test(acc) && !/^F\d+$/.test(acc)) return; // global keys need a modifier
      const conflict = Object.entries(S().shortcuts).find(([k, v]) => v && k !== action && YM.normalizeAccelerator(v) === acc && (GLOBAL.includes(k) || GLOBAL.includes(action) || true));
      stop();
      if (conflict) { x.feedback('shortcutConflict', t(ACTION[conflict[0]]?.[0] || conflict[0])); return; }
      await saveAcc(acc);
      const failed = await inv('shortcuts:register');
      if (failed?.includes(action)) { x.feedback('shortcutConflict', t(titleKey), '已被其他程序占用'); return; }
      x.feedback('shortcutSaved', t(titleKey));
    };
    function stop() {
      if (!recording) return;
      recording = false;
      document.removeEventListener('keydown', onKey, true);
      offKey?.();
      offKey = null;
      inv('shortcuts:stopRecording');
      render();
    }
    box.addEventListener('click', (e) => {
      e.stopPropagation();
      if (recording) { stop(); return; }
      document.querySelectorAll('.keycap-box.recording').forEach((b) => b.click());
      recording = true;
      // Keys arrive from the main process (before-input-event), ahead of menus and global shortcuts;
      // the DOM listener covers environments without that bridge.
      inv('shortcuts:startRecording');
      offKey = window.ym.on('shortcuts:key', onKey);
      document.addEventListener('keydown', onKey, true);
      render();
    });
    box.addEventListener('blur', () => setTimeout(() => recording && !box.matches(':focus') && stop(), 0));
    render();
    const r = x.row({ glyph: glyphName, tint, title: t(titleKey), active: Boolean(S().shortcuts[action]), control: box });
    return r;
  }

  // ============================================================ plugins
  function pluginsPage() {
    const x = X();
    const listHolder = h('div', {});
    const install = x.pill(t('plugin.install'), async () => { try { const info = await inv('plugins:install'); if (info) { x.feedback('added', info.name); draw(); } } catch (e) { x.feedback('shortcutConflict', t('plugin.install.failed'), e.message); } }, { role: 'primary', tint: 'pink', icon: '+' });
    const pg = x.page('plugins', install, listHolder);
    pg.classList.add('drop-zone');
    pg.addEventListener('dragover', (e) => { e.preventDefault(); pg.classList.add('over'); });
    pg.addEventListener('dragleave', () => pg.classList.remove('over'));
    pg.addEventListener('drop', async (e) => {
      e.preventDefault();
      pg.classList.remove('over');
      for (const f of e.dataTransfer.files) {
        try { const info = await inv('plugins:install', window.ym.pathForFile(f)); x.feedback('added', t('plugin.install.success', info.name)); } catch (err) { x.feedback('shortcutConflict', t('plugin.install.failed'), err.message); }
      }
      draw();
    });
    async function draw() {
      const list = await inv('plugins:list');
      if (!list.length) {
        listHolder.replaceChildren(x.card({ order: 1, rows: [x.emptyState({ glyph: 'pagePlugins', tint: 'pink', title: t('win.plugin.empty'), message: t('plugin.page.footer') })] }));
        return;
      }
      const rows = list.map((p) => pluginRow(p, draw));
      listHolder.replaceChildren(x.card({ title: 'plugin.page.installed', footer: 'plugin.page.footer', order: 1, rows }));
    }
    draw();
    return pg;
  }

  function pluginRow(p, redraw) {
    const x = X();
    const icon = YM.serviceIcon({ icon: 'BobPlugin', iconPath: p.iconFile }, 30);
    icon.style.borderRadius = '8px';
    const cat = { translate: t('service_page.translation'), ocr: t('service_page.ocr'), tts: t('service_page.tts') }[p.category] || p.category;
    const opts = h('div', { style: { display: 'none', paddingBottom: '8px' } });
    const toggle = x.pill(t('plugin.detail.options'), () => { opts.style.display = opts.style.display === 'none' ? '' : 'none'; }, { compact: true });
    const validate = x.pill(t('plugin.validate'), async () => {
      try { await inv('services:validate', `BobPlugin#${p.identifier}`); x.feedback('enabled', t('plugin.validate.ok')); } catch (e) { x.feedback('shortcutConflict', t('plugin.validate.failed'), String(e.message).split(': ').pop()); }
    }, { compact: true });
    const remove = x.pill(t('plugin.uninstall'), async () => {
      if (!confirm(t('plugin.uninstall.confirm', p.name))) return;
      await inv('plugins:uninstall', p.identifier);
      x.feedback('removed', p.name);
      redraw();
    }, { compact: true, role: 'destructive' });
    for (const o of p.options) {
      const desc = { id: `BobPlugin#${p.identifier}`, settings: { options: p.values } };
      opts.append(fieldRow(desc, { key: `options.${o.identifier}`, type: o.type === 'menu' ? 'select' : o.textConfig?.type === 'secure' ? 'secret' : 'text', titleText: o.title, placeholder: o.textConfig?.placeholderText, options: (o.menuValues || []).map((m) => [m.value, m.title]), default: o.defaultValue }));
    }
    const head = h('div', { class: 'list-row' }, icon, h('div', { class: 'main' }, h('div', { class: 't', text: `${p.name}` }), h('div', { class: 's', text: `${cat} · v${p.version || '1.0'}${p.author ? ` · ${p.author}` : ''}` })),
      h('div', { style: { display: 'flex', gap: '6px' } }, p.options.length ? toggle : null, validate, remove));
    return h('div', {}, head, opts);
  }

  // ============================================================ favorites / history
  function favoritesPage() {
    const x = X();
    let tab = 'favorites';
    let query = '';
    const listHolder = h('div', {});
    const searchInput = h('input', { class: 'field', placeholder: t('setting.favorites.search'), style: { width: '180px' } });
    searchInput.addEventListener('input', () => { query = searchInput.value.trim().toLowerCase(); draw(); });
    const seg = x.segmented([{ value: 'favorites', title: t('favorites.tab'), glyph: 'pageFavorites', tint: 'amber' }, { value: 'history', title: t('history.tab'), glyph: 'history', tint: 'blue' }], tab, (v) => { tab = v; draw(); });
    const pg = x.page('favorites', h('div', { style: { display: 'flex', gap: '8px', alignItems: 'center' } }, searchInput), h('div', { class: 'card-block', style: { alignItems: 'flex-start' } }, seg), listHolder);
    async function draw() {
      const all = await inv(tab === 'favorites' ? 'favorites:list' : 'history:list');
      const list = all.filter((r) => !query || r.text.toLowerCase().includes(query) || (r.results || []).some((x2) => String(x2.translation || '').toLowerCase().includes(query)));
      const actions = h('div', { style: { display: 'flex', gap: '8px' } },
        x.pill(t(tab === 'favorites' ? 'favorites.export' : 'history.export'), () => inv('export:file', { name: `${tab}.json`, content: JSON.stringify(all, null, 2) }), { compact: true }),
        tab === 'history' ? x.pill(t('history.clear') === 'history.clear' ? '清空历史' : t('history.clear'), async () => { if (confirm(t('history.clear_confirm'))) { await inv('history:clear'); x.feedback('removed', t('history.tab')); draw(); } }, { compact: true, role: 'destructive' }) : null);
      if (!list.length) {
        listHolder.replaceChildren(x.card({ order: 1, rows: [x.emptyState({ glyph: tab === 'favorites' ? 'pageFavorites' : 'history', tint: tab === 'favorites' ? 'amber' : 'blue', title: query ? t('setting.favorites.no_match') : t(tab === 'favorites' ? 'favorites.empty' : 'history.empty') })] }));
        return;
      }
      const rows = list.slice(0, 300).map((r) => {
        const first = (r.results || []).find((x2) => x2.translation);
        const del = h('button', { class: 'icon-btn', text: '✕' });
        const el = h('div', { class: 'list-row' }, h('div', { class: 'main' }, h('div', { class: 't', text: r.text }), h('div', { class: 's', text: first ? `${first.service}：${first.translation}` : new Date(r.time).toLocaleString() })), h('span', { style: { fontSize: '10.5px', color: 'var(--text-3)' }, text: new Date(r.time).toLocaleDateString() }), tab === 'favorites' ? del : null);
        del.addEventListener('click', async () => { el.classList.add('leaving'); await inv('favorites:remove', r.text); setTimeout(draw, 220); });
        el.addEventListener('dblclick', () => inv('clipboard:write', r.text).then(() => x.feedback('updated', r.text.slice(0, 20), '已复制')));
        return el;
      });
      listHolder.replaceChildren(x.card({ order: 1, rows }), h('div', { style: { marginTop: '10px' } }, actions));
    }
    draw();
    return pg;
  }

  // ============================================================ vocabulary
  function vocabularyPage() {
    const x = X();
    const pathLabel = h('span', { class: 'mono', style: { color: 'var(--text-2)', maxWidth: '300px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' } });
    inv('vocab:defaultPath').then((p) => { pathLabel.textContent = p; });
    const choose = x.pill(t('setting.advance.vocabulary_notebook_choose_directory'), async () => { const p = await inv('vocab:choose'); if (p) { pathLabel.textContent = p; x.feedback('updated', t('win.vocab.path')); } }, { compact: true });
    const notebook = x.card({ title: 'setting.advance.header.vocabulary_notebook', order: 1, rows: [
      x.toggleRow({ key: 'enableVocabularyNotebook', glyph: 'notebook', tint: 'cocoa', title: 'setting.advance.vocabulary_notebook', subtitle: 'setting.advance.vocabulary_notebook_desc' }),
      x.row({ glyph: 'folder', tint: 'amber', title: t('setting.advance.vocabulary_notebook_directory'), control: h('div', { style: { display: 'flex', gap: '8px', alignItems: 'center' } }, pathLabel, choose) }),
    ] });
    const field = (key, glyphName, tint, title, desc) => {
      const input = h('input', { class: 'field', value: S()[key] || '', style: { width: '240px' } });
      input.addEventListener('change', async () => { await YM.setSetting(key, input.value.trim()); x.feedback('updated', t(title)); });
      return x.row({ glyph: glyphName, tint, title: t(title), subtitle: desc ? t(desc) : null, control: input });
    };
    // Anki Connect with field mapping templates (AnkiConnectClient.swift).
    const VARS = ['Word', 'FullResult', 'Phonetic', 'Definition', 'Translation', 'DictionaryText', 'DictionaryHTML', 'Exchange', 'Related', 'Etymology'];
    const VAR_KEYS = { Word: 'word', FullResult: 'full_result', Phonetic: 'phonetic', Definition: 'definition', Translation: 'translation', DictionaryText: 'dictionary_text', DictionaryHTML: 'dictionary_html', Exchange: 'exchange', Related: 'related', Etymology: 'etymology' };
    const currentMappings = () => (S().ankiFieldMappings?.length ? S().ankiFieldMappings : [{ id: 'front', ankiField: S().ankiFrontField || 'Front', template: '{Word}' }, { id: 'back', ankiField: S().ankiBackField || 'Back', template: '{FullResult}' }]);
    const mapHolder = h('div', {});
    const status = h('span', { style: { fontSize: '11.5px', color: 'var(--text-2)' } });
    async function saveMappings(list) { await YM.setSetting('ankiFieldMappings', list); drawMappings(); }
    function drawMappings() {
      const list = currentMappings();
      mapHolder.replaceChildren(...list.map((m, i) => {
        const fieldInput = h('input', { class: 'field', value: m.ankiField, placeholder: 'Front', style: { width: '130px' } });
        const tpl = h('input', { class: 'field', value: m.template, placeholder: t('setting.advance.anki_template_placeholder') });
        const commit = () => saveMappings(currentMappings().map((q, j) => (j === i ? { ...q, ankiField: fieldInput.value.trim(), template: tpl.value } : q)));
        fieldInput.addEventListener('change', commit);
        tpl.addEventListener('change', commit);
        const insert = h('button', { class: 'pill compact', text: '{ }', title: t('setting.advance.anki_insert_variable') });
        insert.addEventListener('click', () => YM.popupMenu(insert, VARS.map((v) => ({ value: v, label: t(`anki.easydict_field.${VAR_KEYS[v]}`), hint: `{${v}}` })), (v) => {
          const pos = tpl.selectionStart ?? tpl.value.length;
          tpl.value = `${tpl.value.slice(0, pos)}{${v}}${tpl.value.slice(pos)}`;
          commit();
        }, { align: 'right' }));
        const del = h('button', { class: 'icon-btn', text: '✕', title: t('setting.advance.anki_remove_mapping'), style: { opacity: 1 } });
        del.addEventListener('click', () => saveMappings(currentMappings().filter((_, j) => j !== i)));
        return h('div', { style: { display: 'flex', gap: '6px', alignItems: 'center', padding: '6px 14px' } }, fieldInput, h('span', { text: '←', style: { color: 'var(--text-3)' } }), tpl, insert, del);
      }), h('div', { class: 'row-block', style: { display: 'flex', gap: '8px', flexWrap: 'wrap', alignItems: 'center' } },
        x.pill(t('setting.advance.anki_add_mapping'), () => saveMappings([...currentMappings(), { id: crypto.randomUUID(), ankiField: '', template: '' }]), { compact: true, icon: '+' }),
        x.pill(t('setting.advance.anki_fetch_fields'), async () => {
          try {
            const fields = await inv('anki:fields', S().ankiModel);
            if (!fields?.length) throw new Error(t('anki.connect.insufficient_fields'));
            await saveMappings([{ id: 'front', ankiField: fields[0], template: '{Word}' }, ...(fields[1] ? [{ id: 'back', ankiField: fields[1], template: '{FullResult}' }] : [])]);
            status.textContent = `✓ ${fields.join(', ')}`;
            x.feedback('enabled', t('anki.connect.fields_loaded'));
          } catch (e) { status.textContent = `✕ ${String(e.message).split(': ').pop()}`; x.feedback('shortcutConflict', t('anki.connect.disabled')); }
        }, { compact: true }), status));
    }
    drawMappings();

    // Preview: query a word and show what each Anki field will receive.
    const previewWord = h('input', { class: 'field', placeholder: t('setting.advance.anki_preview_word_prompt'), value: 'good', style: { width: '140px' } });
    const previewOut = h('div', { class: 'row-block', style: { display: 'none', fontSize: '12px', lineHeight: '1.5', userSelect: 'text' } });
    const previewBtn = x.pill(t('setting.advance.anki_preview_query'), async () => {
      if (!previewWord.value.trim()) { x.feedback('shortcutConflict', '', t('anki.connect.preview_empty_word')); return; }
      previewBtn.disabled = true;
      try {
        const r = await inv('anki:preview', previewWord.value.trim(), S().ankiPreviewService);
        previewOut.style.display = '';
        previewOut.replaceChildren(h('div', { class: 'card-title', style: { padding: 0, marginBottom: '4px' }, text: t('setting.advance.anki_preview_rendered_fields') }),
          ...Object.entries(r.fields).map(([k, v]) => h('div', { style: { marginBottom: '6px' } }, h('b', { text: `${k}：` }), h('span', { class: 'mono', text: v || t('setting.advance.anki_preview_empty') }))));
      } catch (e) { x.feedback('shortcutConflict', '', String(e.message).split(': ').pop()); }
      finally { previewBtn.disabled = false; }
    }, { compact: true, role: 'primary' });
    const anki = x.card({ title: 'setting.advance.header.anki_connect', order: 2, rows: [
      x.toggleRow({ key: 'enableAnki', glyph: 'anki', tint: 'blue', title: 'setting.advance.enable_anki_connect' }),
      field('ankiEndpoint', 'endpoint', 'teal', 'setting.advance.anki_endpoint', 'setting.advance.anki_endpoint_desc'),
      field('ankiDeck', 'deck', 'purple', 'setting.advance.anki_deck'),
      field('ankiModel', 'cardModel', 'indigo', 'setting.advance.anki_model'),
      h('div', {}, x.row({ glyph: 'fieldMapping', tint: 'peach', title: t('setting.advance.anki_field_mapping'), subtitle: t('setting.advance.anki_field_mapping_desc') }), mapHolder),
      h('div', {}, x.row({ glyph: 'preview', tint: 'green', title: t('setting.advance.anki_preview'), subtitle: t('setting.advance.anki_preview_desc'), control: h('div', { style: { display: 'flex', gap: '6px' } }, previewWord, previewBtn) }), previewOut),
    ] });
    return x.page('vocabulary', null, notebook, anki);
  }

  // ============================================================ disabled apps
  function disabledPage() {
    const x = X();
    const holder = h('div', {});
    const add = x.pill(t('setting.disabled.add_app'), async (e) => {
      const anchor = e.currentTarget;
      const running = await inv('disabled:running');
      const items = [{ header: t('win.disabled.add_running') }, ...running.map((a) => ({ label: a.name, value: a.exe, hint: `${a.exe}.exe` })), { separator: true }, { label: `${t('win.disabled.exe')}…`, value: '__manual' }];
      YM.popupMenu(anchor, items, async (v) => {
        let exe = v;
        let name = running.find((a) => a.exe === v)?.name || v;
        if (v === '__manual') { exe = (prompt(t('win.disabled.exe')) || '').replace(/\.exe$/i, '').trim(); name = exe; }
        if (!exe) return;
        const list = S().disabledApps.filter((a) => a.exe.toLowerCase() !== exe.toLowerCase());
        await YM.setSetting('disabledApps', [...list, { exe, name }]);
        x.feedback('added', name);
        draw();
      }, { align: 'right' });
    }, { role: 'primary', tint: 'red', icon: '+' });
    const pg = x.page('disabledApps', add, holder);
    function draw() {
      const list = S().disabledApps;
      if (!list.length) {
        holder.replaceChildren(x.card({ title: 'disabled_title', order: 1, rows: [x.emptyState({ glyph: 'pageDisabled', tint: 'red', title: t('setting.disabled.empty'), message: t('disabled_title') })] }));
        return;
      }
      holder.replaceChildren(x.card({ footer: 'disabled_title', order: 1, rows: list.map((a) => {
        const del = h('button', { class: 'icon-btn', text: '✕', title: t('setting.disabled.remove_app') });
        const el = h('div', { class: 'list-row' }, YM.tile('pageDisabled', 'red', 26), h('div', { class: 'main' }, h('div', { class: 't', text: a.name }), h('div', { class: 's', text: `${a.exe}.exe` })), del);
        del.addEventListener('click', async () => { el.classList.add('leaving'); await YM.setSetting('disabledApps', S().disabledApps.filter((b) => b.exe !== a.exe)); x.feedback('removed', a.name); setTimeout(draw, 220); });
        return el;
      }) }));
    }
    draw();
    return pg;
  }

  // ============================================================ manga
  function mangaPage() {
    const x = X();
    const m = () => S().manga;
    const setM = async (patch, title) => { await YM.setSetting('manga', { ...m(), ...patch }); if (title) x.feedback('updated', t(title)); };
    const holder = h('div', { style: { display: 'flex', flexDirection: 'column', gap: '20px' } });
    const pg = x.page('mangaTranslation', null, holder);
    async function draw() {
      const list = await inv('services:list', 'fixed');
      const serviceOpts = list.map((s) => ({ value: s.id, label: s.name, badge: () => YM.serviceIcon(s, 16) }));
      const prompts = await inv('prompts:get', 'translation');
      const mangaModel = (await inv('models:list')).find((mm) => mm.id === 'manga');
      const visionModels = (await inv('ocr:services')).filter((s) => s.custom);
      const rows = [
        x.pickerRow({ glyph: 'textScan', tint: 'green', title: 'setting.manga.ocr', subtitle: mangaModel?.downloaded ? 'local_ocr.manga.language_guidance' : 'local_ocr.general.subtitle', value: m().ocrID, options: [{ value: 'general', label: t('local_ocr.general.title') }, ...(mangaModel?.downloaded ? [{ value: 'manga', label: t('local_ocr.manga.title') }] : []), { value: 'windows', label: t('ocr.service.windows') }, ...visionModels.map((s) => ({ value: s.id, label: s.name }))], onChange: (v) => setM({ ocrID: v }) }),
        x.pickerRow({ glyph: 'translate', tint: 'blue', title: 'setting.manga.service', value: m().serviceID, options: serviceOpts, onChange: (v) => setM({ serviceID: v, readerModel: '' }) }),
        x.pickerRow({ glyph: 'translate', tint: 'indigo', title: 'setting.manga.secondary_service', subtitle: 'setting.manga.secondary_service_description', value: m().secondaryID, options: [{ value: '', label: t('setting.manga.secondary_none') }, ...serviceOpts], onChange: (v) => setM({ secondaryID: v }) }),
        x.pickerRow({ glyph: 'deck', tint: 'teal', title: 'setting.manga.concurrency', subtitle: 'setting.manga.concurrency_description', value: m().concurrency, options: [1, 2, 3, 4, 6, 8].map((v) => ({ value: v, label: String(v) })), onChange: (v) => setM({ concurrency: Number(v) }) }),
        x.pickerRow({ glyph: 'booksInfo', tint: 'blue', title: 'setting.manga.pretranslation_pages', subtitle: 'setting.manga.pretranslation_description', value: m().prefetchPages, options: [0, 1, 2, 3, 5].map((v) => ({ value: v, label: String(v) })), onChange: (v) => setM({ prefetchPages: Number(v) }) }),
        x.pickerRow({ glyph: 'pageQuery', tint: 'purple', title: 'setting.manga.prompt', value: m().promptID, options: prompts.modes.map((p) => ({ value: p.id, label: p.name || t(p.titleKey || 'prompt_mode.custom.untitled') })), onChange: (v) => setM({ promptID: v }) }),
      ];
      const domains = h('div', { class: 'row-block', style: { display: 'flex', flexWrap: 'wrap', gap: '6px' } });
      const input = h('input', {
        class: 'field', placeholder: 'example.com', 'aria-label': t('setting.manga.websites.domain'),
        style: { width: '160px', height: '26px' },
      });
      async function addDomain() {
        const text = input.value.trim();
        let hostname;
        try {
          hostname = new URL(/^https?:\/\//i.test(text) ? text : `https://${text}`).hostname;
        } catch {
          if (text) x.feedback('error', t('win.manga.websites.invalid'));
          return;
        }
        if (!hostname) return;
        await setM({ domains: [...new Set([...m().domains, hostname])] });
        input.value = '';
        x.feedback('added', hostname);
        renderDomains();
        input.focus();
      }
      const add = x.pill(t('win.manga.websites.add'), addDomain, { compact: true });
      input.addEventListener('keydown', (event) => {
        if (event.key !== 'Enter' || event.isComposing) return;
        event.preventDefault();
        addDomain();
      });
      const renderDomains = () => {
        domains.replaceChildren(...m().domains.map((domain) => x.pill(`${domain}  ✕`, async () => {
          await setM({ domains: m().domains.filter((saved) => saved !== domain) }, 'setting.manga.websites.remove');
          renderDomains();
        }, { compact: true })), input, add);
      };
      renderDomains();
      const extension = h('div', { class: 'row-block' },
        h('p', { text: t('win.manga.chrome.instructions') }),
        h('div', { style: { display: 'flex', flexWrap: 'wrap', gap: '6px', marginBottom: '6px' } },
          ...[['chrome', 'win.manga.chrome.open_chrome'], ['edge', 'win.manga.chrome.open_edge']].map(([browser, key]) =>
            x.pill(t(key), async () => { if (!(await inv('manga:browser:extensions', browser))) x.feedback('error', t('win.manga.chrome.open_failed')); }, { compact: true }))),
        x.pill(t('win.manga.chrome.folder'), () => inv('manga:chrome:folder'), { compact: true }),
        ' ',
        x.pill(t('win.manga.chrome.pair'), async () => {
          try {
            if (await inv('manga:chrome:pair')) x.feedback('updated', t('win.manga.chrome.copied'));
          } catch (error) {
            x.feedback('error', error.message);
          }
        }, { compact: true }));
      // First-run steps; folds away once read, and stays folded.
      const tutorialSteps = h('ol', { class: 'tutorial-steps' }, ...[1, 2, 3, 4, 5].map((n) => h('li', {}, h('span', { class: 'num', text: String(n) }), h('span', { text: t(`win.manga.tutorial.step${n}`) }))));
      const chevron = h('span', { class: 'tutorial-chevron', text: '›' });
      const tutorialRow = x.row({ glyph: 'tipLayer', tint: 'peach', title: t('setting.manga.tutorial.subtitle'), control: chevron, onTap: () => {
        const collapsed = !tutorial.classList.contains('collapsed');
        tutorial.classList.toggle('collapsed', collapsed);
        localStorage.setItem('mangaTutorialCollapsed', collapsed ? '1' : '');
      } });
      const tutorial = h('div', { class: `tutorial${localStorage.getItem('mangaTutorialCollapsed') ? ' collapsed' : ''}` }, tutorialRow, h('div', { class: 'tutorial-body' }, h('div', {}, h('div', { class: 'divider' }), tutorialSteps)));
      holder.replaceChildren(
        x.card({ title: 'setting.manga.tutorial.title', order: 0, rows: [tutorial] }),
        x.card({ title: 'setting.manga.websites.title', footer: 'win.manga.websites.footer', order: 1, rows: [
          x.toggleRow({ glyph: 'globe', tint: 'blue', title: 'win.manga.websites.enabled', value: m().enabled, onChange: (v) => setM({ enabled: v }) }),
          domains,
        ] }),
        x.card({ title: 'win.manga.chrome.title', order: 2, rows: [extension] }),
        x.card({ order: 3, rows }));
    }
    draw();
    return pg;
  }

  // ============================================================ about
  function aboutPage() {
    const x = X();
    const hero = h('div', { class: 'about-hero' }, h('img', { src: `${YM.ASSETS}/app-icon.png`, alt: '' }), h('div', { class: 'n', text: 'YMtranslate' }), h('div', { class: 'v', text: `v${YM.state.info.version} · ${t('win.about.platform')}` }), h('div', { style: { fontSize: '13px' }, text: t('setting.about.tagline') }));
    const link = (title, url, g, tint) => x.row({ glyph: g, tint, title, control: h('span', { text: '↗', style: { color: 'var(--text-3)' } }), onTap: () => inv('shell:open', url) });
    const updateRow = x.row({ glyph: 'checkUpdate', tint: 'green', title: t('update.check_now'), subtitle: `v${YM.state.info.version}`, control: h('span', { text: '↻', style: { color: 'var(--text-3)' } }), onTap: () => inv('update:check') });
    // Same switch as in General: checks once a day, asks before installing.
    const autoUpdate = x.toggleRow({ key: 'autoCheckUpdates', glyph: 'autoUpdate', tint: 'blue', title: 'update.auto_check', subtitle: 'update.auto_check.subtitle' });
    return x.page('about', null, x.card({ order: 1, rows: [hero] }), x.card({ order: 2, footer: 'setting.about.license_notice', rows: [
      updateRow,
      autoUpdate,
      link(t('setting.about.license'), 'https://www.gnu.org/licenses/gpl-3.0.html', 'statement', 'slate'),
      link(t('setting.about.acknowledgements'), 'https://github.com/tisfeng/Easydict', 'pageFavorites', 'amber'),
      x.row({ glyph: 'folder', tint: 'blue', title: '数据文件夹', control: h('span', { text: '↗', style: { color: 'var(--text-3)' } }), onTap: () => inv('app:openUserData') }),
    ] }));
  }

  function buildIndex(add) {
    add('service', t('service_page.translation'), 'translate', { sub: 'translation' });
    add('service', t('service_page.ocr'), 'textScan', { sub: 'ocr' });
    add('service', t('service_page.tts'), 'speech', { sub: 'tts' });
    for (const [a, [k, g]] of Object.entries(ACTION)) add('shortcut', t(k), g, { sub: Object.entries(SCOPES).find(([, s]) => s.groups.some((gr) => gr.actions.includes(a)))?.[0] });
    add('favorites', t('history.tab'), 'history');
    add('vocabulary', t('setting.advance.vocabulary_notebook'), 'notebook');
    add('vocabulary', t('setting.advance.enable_anki_connect'), 'anki');
    add('mangaTranslation', t('setting.manga.ocr'), 'textScan');
    add('mangaTranslation', t('setting.manga.service'), 'translate');
    add('mangaTranslation', t('setting.manga.concurrency'), 'deck');
    add('mangaTranslation', t('setting.manga.websites.title'), 'globe');
    add('plugins', t('plugin.install'), 'pagePlugins');
    add('about', t('update.check_now'), 'checkUpdate');
  }

  window.YMPagesExtra = { service: servicePage, shortcut: shortcutPage, plugins: pluginsPage, favorites: favoritesPage, vocabulary: vocabularyPage, disabledApps: disabledPage, mangaTranslation: mangaPage, about: aboutPage, buildIndex };
})();
