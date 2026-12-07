// 「启用 OCR 文本格式优化」: the main rules of the Mac app's OCRTextNormalizer, applied to the text
// of every OCR engine. Links, e-mail addresses, paths and numbers are left untouched.
const CJK = '\\u3040-\\u30ff\\u3400-\\u4dbf\\u4e00-\\u9fff\\uf900-\\ufaff\\uac00-\\ud7af';
const CJK_LANGS = new Set(['Simplified-Chinese', 'Traditional-Chinese', 'Classical-Chinese', 'Japanese']);

const PROTECT = [
  /https?:\/\/[^\s]+/g,
  /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/g,
  /(?:[A-Za-z]:\\|\/)[\w.\\/-]+/g,
  /\d+(?:[.,:]\d+)+/g,
  /\.{3}/g,
];

const TO_CHINESE = { ',': '，', ';': '；', ':': '：', '?': '？', '!': '！', '(': '（', ')': '）' };
const TO_WESTERN = { '，': ',', '。': '.', '；': ';', '：': ':', '？': '?', '！': '!', '（': '(', '）': ')' };

function protect(text) {
  const saved = [];
  let out = text;
  for (const re of PROTECT) {
    out = out.replace(re, (m) => { saved.push(m); return `\u0000${saved.length - 1}\u0000`; });
  }
  return { out, restore: (s) => s.replace(/\u0000(\d+)\u0000/g, (_, i) => saved[Number(i)]) };
}

function normalizeOCRText(text, lang) {
  if (!text) return text;
  const { out, restore } = protect(String(text));
  let s = out;
  // Common OCR slips.
  s = s.replace(/´/g, "'");
  if (CJK_LANGS.has(lang)) {
    // Spaces between CJK characters are recognition artefacts.
    s = s.replace(new RegExp(`([${CJK}]) +(?=[${CJK}])`, 'g'), '$1');
    // Western punctuation next to CJK text becomes full-width; a trailing "." after CJK is "。".
    s = s.replace(new RegExp(`([${CJK}]) *([,;:?!()]) *`, 'g'), (_, c, p) => c + TO_CHINESE[p]);
    s = s.replace(new RegExp(`([${CJK}]) *\\.(?= *[${CJK}]|\\s|$) *`, 'g'), '$1。');
    s = s.replace(/ +([，。；：？！）])/g, '$1').replace(/（ +/g, '（');
  } else {
    s = s.replace(/[，。；：？！（）]/g, (p) => TO_WESTERN[p]);
    // No space before punctuation, one space after it (except at the line end).
    s = s.replace(/ +([,.;:?!)])/g, '$1');
    s = s.replace(/([,;:?!])(?=[A-Za-z])/g, '$1 ');
    s = s.replace(/\.(?=[A-Z][a-z])/g, '. ');
  }
  s = s.replace(/[ \t]{2,}/g, ' ').replace(/[ \t]+$/gm, '');
  return restore(s);
}

module.exports = { normalizeOCRText };
