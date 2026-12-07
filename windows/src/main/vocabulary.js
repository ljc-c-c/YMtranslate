// Vocabulary notebook (JSON Lines file) and AnkiConnect, as in the Mac app.
const fs = require('fs');
const path = require('path');
const { app } = require('electron');

function notebookPath(store) {
  return store.get('vocabularyNotebookPath') || path.join(app.getPath('documents'), 'YMtranslate', 'vocabulary.jsonl');
}

function append(store, record) {
  if (!store.get('enableVocabularyNotebook') || !record?.text) return;
  const file = notebookPath(store);
  // The notebook may sit on a drive that is gone; that must not fail recording the query.
  try { fs.mkdirSync(path.dirname(file), { recursive: true }); } catch { return; }
  const line = JSON.stringify({
    text: record.text, from: record.from, to: record.to,
    results: (record.results || []).map((r) => ({ service: r.service, translation: r.translation })),
    time: new Date().toISOString(),
  });
  fs.appendFile(file, `${line}\n`, () => {});
}

// ------------------------------------------------------------------ Anki field mapping (AnkiConnectClient.swift)
const FIELDS = ['Word', 'FullResult', 'Phonetic', 'Definition', 'Translation', 'DictionaryText', 'DictionaryHTML', 'Exchange', 'Related', 'Etymology'];
const FIELD_KEYS = { Word: 'anki.easydict_field.word', FullResult: 'anki.easydict_field.full_result', Phonetic: 'anki.easydict_field.phonetic', Definition: 'anki.easydict_field.definition', Translation: 'anki.easydict_field.translation', DictionaryText: 'anki.easydict_field.dictionary_text', DictionaryHTML: 'anki.easydict_field.dictionary_html', Exchange: 'anki.easydict_field.exchange', Related: 'anki.easydict_field.related', Etymology: 'anki.easydict_field.etymology' };

function defaultMappings(fields = [], front = 'Front', back = 'Back') {
  const list = fields.map((f) => String(f).trim()).filter(Boolean);
  return [
    { id: 'front', ankiField: list[0] || front, template: '{Word}' },
    { id: 'back', ankiField: list[1] || back, template: '{FullResult}' },
  ].slice(0, list.length === 1 ? 1 : 2);
}

function mappings(store) {
  const saved = store.get('ankiFieldMappings');
  return Array.isArray(saved) && saved.length ? saved : defaultMappings([], store.get('ankiFrontField'), store.get('ankiBackField'));
}

const stripHTML = (h) => String(h || '').replace(/<style[\s\S]*?<\/style>/gi, '').replace(/<br\s*\/?>/gi, '\n').replace(/<\/(p|div|li|h\d)>/gi, '\n').replace(/<[^>]+>/g, '').replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&').replace(/\n{3,}/g, '\n\n').trim();

// result: { text, translation, phonetics, explains, forms, webTrans, dictHTML }
function fieldValues(r) {
  const phonetic = (r.phonetics || []).map((p) => `${p.label ? `${p.label} ` : ''}${p.text.startsWith('/') ? p.text : `/${p.text}/`}`).join('  ');
  const definition = (r.explains || []).map((e) => `${e.part ? `${e.part} ` : ''}${(e.means || []).join('；')}`).join('\n');
  const dictionaryHTML = (r.dictHTML || []).map((d) => d.html).join('<hr>');
  const exchange = (r.forms || []).map((f) => `${f.name} ${f.value}`).join('; ');
  const related = (r.webTrans || []).join('；');
  const translation = String(r.translation || '').trim();
  const dictionaryText = definition || stripHTML(dictionaryHTML);
  const full = [phonetic, definition || stripHTML(dictionaryHTML), definition ? '' : translation].filter(Boolean).join('\n') || translation;
  return { Word: r.text || '', FullResult: full, Phonetic: phonetic, Definition: definition, Translation: translation, DictionaryText: dictionaryText, DictionaryHTML: dictionaryHTML, Exchange: exchange, Related: related, Etymology: r.etymology || '' };
}

const escapeHTML = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\n/g, '<br>');

function render(template, values) {
  return String(template).replace(/\{([^{}]+)\}/g, (m, name) => {
    const field = FIELDS.find((f) => f.toLowerCase() === name.trim().toLowerCase());
    if (!field) return m;
    const v = values[field] || '';
    return field === 'DictionaryHTML' ? v : escapeHTML(v);
  }).trim();
}

function renderFields(store, values) {
  const out = {};
  for (const m of mappings(store)) if (m.ankiField?.trim()) out[m.ankiField.trim()] = render(m.template, values);
  return out;
}

// The "添加到 Anki" button on a result card.
async function addAnkiResult(store, { text, result }) {
  if (!store.get('enableAnki')) throw new Error('Anki Connect 未启用');
  const fields = renderFields(store, fieldValues({ text, ...result }));
  if (!Object.values(fields).some(Boolean)) throw new Error('Anki 设置不完整');
  const deck = store.get('ankiDeck');
  await anki(store, 'createDeck', { deck });
  return anki(store, 'addNote', { note: { deckName: deck, modelName: store.get('ankiModel'), fields, options: { allowDuplicate: false }, tags: ['YMtranslate'] } });
}

async function anki(store, action, params = {}) {
  const res = await fetch(store.get('ankiEndpoint') || 'http://127.0.0.1:8765', {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ action, version: 6, params }),
  });
  const data = await res.json();
  if (data.error) throw new Error(data.error);
  return data.result;
}

async function addAnki(store, record) {
  const back = (record.results || []).filter((r) => r.translation).map((r) => `<b>${r.service}</b>: ${String(r.translation).replace(/\n/g, '<br>')}`).join('<br>');
  const deck = store.get('ankiDeck');
  await anki(store, 'createDeck', { deck });
  return anki(store, 'addNote', {
    note: {
      deckName: deck, modelName: store.get('ankiModel'),
      fields: { [store.get('ankiFrontField')]: record.text, [store.get('ankiBackField')]: back },
      options: { allowDuplicate: false }, tags: ['YMtranslate'],
    },
  });
}

module.exports = { notebookPath, append, anki, addAnki, addAnkiResult, fieldValues, renderFields, render, mappings, defaultMappings, FIELDS, FIELD_KEYS };
