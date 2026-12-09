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
  + 'after its number (for example, "2. -"). Write nothing else.';

// Asked of the first request of each page only, which shows the whole page: the list costs a reply as
// long again.
const NAMES_RULE = 'After the numbered lines, add one last line that starts with "Names:" and lists the character names, '
  + 'nicknames, places, organizations and named skills or items on this page (in the numbered bubbles and under '
  + '"Page:") with your translations, as "source = translation" separated by ";", or "Names: -" if there are none. '
  + 'Only proper names: no ordinary words, phrases or sentences.';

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
    // Two names, one translation ("Kaori = 菜菜美" beside "Nanami = 菜菜美"): the model mixed them up.
    else if (book.some((e) => e.target === pair.target)) continue;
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
// A name or term as lettering spells it: letters (a capital among Latin ones), spaces, "-", "'" and ".";
// not a scrap of misread text ("ori", "S★").
function isName(text) {
  const letters = text.match(/\p{L}/gu) || [];
  if (text.length < 2 || text.length > 40 || letters.length < 2 || text.split(' ').length > 4 || !/^[\p{L} \-'.’]+$/u.test(text)) return false;
  const latin = letters.filter((c) => /[A-Za-z]/.test(c));
  return !latin.length || (latin.length >= 3 && latin.some((c) => /[A-Z]/.test(c)));
}

function parseNames(list, sources) {
  const text = sources.join('\n').toLowerCase();
  const pairs = list.split(/[;；]/).map((item) => item.split(/[=＝→]/).map((s) => s.replace(/^["'“”‘’「」*\s]+|["'“”‘’「」*\s]+$/g, '')))
    .filter((sides) => sides.length === 2 && isName(sides[0])
      && sides[1].length >= 1 && sides[1].length <= 40 && sides[1] !== '-' && sides[1].toLowerCase() !== sides[0].toLowerCase()
      && text.includes(sides[0].toLowerCase()))
    .map(([source, target]) => ({ source, target }));
  // Two names given one translation in the same reply: the model mixed them up.
  return pairs.filter((p) => !pairs.some((q) => q.target === p.target && q.source.toLowerCase() !== p.source.toLowerCase()));
}

// Page context for a bubble: none for a word or two ("Nanami" on a chat screen), which the model would
// rather answer with a line of the context than translate on its own.
const contextFor = (page, bubbles) => (bubbles.join(' ').split(/\s+/).filter(Boolean).length <= 2 ? [] : page);

// The translations in order (null when a bubble is missing) and the names the reply listed.
// `known`: the text a listed name must occur in (the page the request showed).
function parseReply(reply, sources, known = sources) {
  let names = [];
  const body = [];
  for (const raw of String(reply).split(/\n/)) {
    const line = raw.replace(/^[*\s]+|[*\s]+$/g, '');
    const m = NAMES.exec(line);
    if (m) names = names.concat(parseNames(m[1], known));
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
  // One bubble answered without its number (not a reply that numbered other lines: the model
  // translated the page's context as well).
  const bare = body.join('\n').trim();
  if (count === 1 && bare && !bare.split(/\n/).some((l) => NUMBERED.test(l.trim()))) return { lines: [bare], names };
  return { lines: null, names };
}

module.exports = { init, entries, remember, clear, isEmpty, requestText, parseReply, contextFor, PAGE_RULE, NAMES_RULE };
