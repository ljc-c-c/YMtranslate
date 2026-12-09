// Names and terms a manga's translations have used ("Nanami = 七海"), kept per series and target
// language so later pages, chapters and days translate them the same way, and the page-aware prompt
// that carries them to a language model and reads new ones back. Same rules as MangaGlossary.swift.
const fs = require('fs');
const path = require('path');

const LIMIT = 150;
let file = null;
let books = null;

const PAGE_RULE = 'The text holds numbered speech bubbles from one manga page, in reading order. Translate each bubble on its own, '
  + 'using the others only as context. Lines under "Page:" are the page\'s other bubbles, for context only: do not '
  + 'translate them. Lines under "Glossary:" give how this manga\'s names and terms were translated before: use those '
  + 'translations exactly. Reply with exactly one line per numbered bubble that starts with its number and a period, '
  + 'such as "1. ...". If a bubble has only symbols or unrecognizable text with nothing to translate, write only "-" '
  + 'after its number (for example, "2. -"). Then add one last line that starts with "Names:" and lists the character '
  + 'names, nicknames, places and special terms in the numbered bubbles with your translations, as '
  + '"source = translation" separated by ";", or "Names: -" if there are none. Write nothing else.';

function init(dataDir) {
  file = path.join(dataDir, 'manga-glossary.json');
  books = null;
}

function load() {
  if (books) return books;
  try { books = JSON.parse(fs.readFileSync(file, 'utf8')) || {}; } catch { books = {}; }
  return books;
}

function save() {
  if (!file) return;
  try { fs.writeFileSync(file, JSON.stringify(books)); } catch {}
}

const key = (series, target) => `${series}|${target}`;
const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// Whether `name` occurs in `text`: as a whole word for Latin names ("Al" is not in "ALL").
function mentions(text, name) {
  if (!/^[\x00-\x7f]+$/.test(name)) return text.toLowerCase().includes(name.toLowerCase());
  return new RegExp(`(?<![A-Za-z])${escape(name)}(?![A-Za-z])`, 'i').test(text);
}

// The series' entries whose source name appears in `texts` (a page's bubbles), most used first.
function entries(series, target, texts) {
  if (!series || !file) return [];
  const book = load()[key(series, target)];
  if (!book?.length) return [];
  const page = texts.join('\n');
  const now = Date.now();
  const found = [];
  for (const entry of book) {
    if (!mentions(page, entry.source)) continue;
    entry.used = now;
    found.push(entry);
    if (found.length === 40) break;
  }
  return found;
}

// Adds names the model listed; a name already in the series keeps its first translation.
function remember(pairs, series, target) {
  if (!series || !file || !pairs.length) return;
  const all = load();
  const k = key(series, target);
  let book = all[k] || [];
  const now = Date.now();
  let changed = false;
  for (const pair of pairs) {
    const existing = book.find((e) => e.source.toLowerCase() === pair.source.toLowerCase());
    if (existing) existing.used = now;
    else { book.push({ source: pair.source, target: pair.target, used: now }); changed = true; }
  }
  if (book.length > LIMIT) book = book.sort((a, b) => b.used - a.used).slice(0, LIMIT);
  all[k] = book;
  if (changed) save();
}

function clear() {
  books = {};
  try { if (file) fs.unlinkSync(file); } catch {}
}

const isEmpty = () => Object.values(load()).every((b) => !b.length);

const flat = (text) => String(text).split(/\n/).map((l) => l.trim()).filter(Boolean).join(' ');

// The request text: glossary and page context when there are any, then the numbered bubbles.
function requestText(bubbles, page, glossary) {
  const parts = [];
  if (glossary.length) parts.push(`Glossary:\n${glossary.map((e) => `${e.source} = ${e.target}`).join('\n')}`);
  if (page.length) parts.push(`Page:\n${page.map((t) => `- ${flat(t)}`).join('\n')}`);
  const numbered = bubbles.map((t, i) => `${i + 1}. ${flat(t)}`).join('\n');
  parts.push(parts.length ? `Bubbles:\n${numbered}` : numbered);
  return parts.join('\n\n');
}

const NUMBERED = /^[*#\s]*(\d{1,2})[*\s]*[.)．、:：]\s*(.*)$/;
const NAMES = /^(?:names|名字|名称|人名)\s*[:：]\s*(.*)$/i;

// "Nanami = 七海; Golden Wave = 黄金波": pairs whose source is in the bubbles and both sides short.
function parseNames(list, sources) {
  const text = sources.join('\n').toLowerCase();
  return list.split(/[;；]/).map((item) => item.split(/[=＝→]/).map((s) => s.replace(/^["'“”‘’「」*\s]+|["'“”‘’「」*\s]+$/g, '')))
    .filter((sides) => sides.length === 2 && sides[0].length >= 2 && sides[0].length <= 40
      && sides[1].length >= 1 && sides[1].length <= 40 && sides[1] !== '-' && text.includes(sides[0].toLowerCase()))
    .map(([source, target]) => ({ source, target }));
}

// The translations in order (null when a bubble is missing) and the names the reply listed.
function parseReply(reply, sources) {
  let names = [];
  const body = [];
  for (const raw of String(reply).split(/\n/)) {
    const line = raw.replace(/^[*\s]+|[*\s]+$/g, '');
    const m = NAMES.exec(line);
    if (m) names = names.concat(parseNames(m[1], sources));
    else body.push(raw);
  }
  const lines = {};
  let current = null;
  for (const raw of body) {
    const line = raw.trim();
    if (!line) continue;
    const m = NUMBERED.exec(line);
    if (m) { current = Number(m[1]); lines[current] = m[2].replace(/^[*\s]+|[*\s]+$/g, ''); } else if (current != null) lines[current] += `\n${line}`;
  }
  const count = sources.length;
  const all = Array.from({ length: count }, (_, i) => lines[i + 1]);
  if (Object.keys(lines).length === count && all.every(Boolean)) return { lines: all, names };
  // One bubble answered without its number.
  const bare = body.join('\n').trim();
  if (count === 1 && bare && !NUMBERED.test(bare)) return { lines: [bare], names };
  return { lines: null, names };
}

module.exports = { init, entries, remember, clear, isEmpty, requestText, parseReply, PAGE_RULE };
