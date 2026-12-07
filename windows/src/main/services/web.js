// Services that need no API key: Google, Bing, DeepL (web) and Youdao (dictionary + web translate).
const crypto = require('crypto');
const L = require('../../shared/languages');
const { QueryError, request, getJSON, md5, uuid } = require('./http');

function code(lang, map = {}) {
  if (lang === 'auto') return map.auto ?? 'auto';
  if (map[lang]) return map[lang];
  return L.byId[lang]?.code;
}

// ---------------------------------------------------------------- Google
const google = {
  id: 'Google',
  titleKey: 'google_translate',
  icon: 'Google',
  needsKey: false,
  link: (text, from, to) => `https://translate.google.com/?sl=${code(from, { auto: 'auto' })}&tl=${code(to)}&text=${encodeURIComponent(text)}&op=translate`,
  async translate({ text, from, to, signal }) {
    const sl = code(from, { auto: 'auto', Hebrew: 'iw', Filipino: 'tl' });
    const tl = code(to, { Hebrew: 'iw', Filipino: 'tl', 'Classical-Chinese': 'zh-TW' });
    const params = new URLSearchParams({ client: 'gtx', sl, tl, dj: '1', hl: 'zh-CN', ie: 'UTF-8', oe: 'UTF-8' });
    for (const dt of ['t', 'bd', 'rm', 'ex', 'ld', 'md', 'qca', 'rw', 'ss', 'at']) params.append('dt', dt);
    const body = new URLSearchParams({ q: text });
    const data = await getJSON(`https://translate.googleapis.com/translate_a/single?${params}`, {
      method: 'POST', body: body.toString(), headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, signal,
    });
    const sentences = data.sentences || [];
    const translation = sentences.map((s) => s.trans || '').join('');
    const translit = sentences.map((s) => s.src_translit).filter(Boolean).join(' ');
    const result = { translation, detectedFrom: L.fromCode(data.src)?.id };
    if (translit) result.phonetics = [{ label: '', text: translit, lang: from }];
    if (Array.isArray(data.dict) && data.dict.length) {
      result.explains = data.dict.map((d) => ({ part: d.pos, means: (d.terms || []).slice(0, 8) }));
    }
    return result;
  },
};

// ---------------------------------------------------------------- Bing
const bingState = { host: 'www.bing.com', IG: '', IID: '', key: '', token: '', expires: 0, cookie: '' };

async function bingConfig(signal) {
  if (bingState.token && Date.now() < bingState.expires) return bingState;
  const res = await request('https://www.bing.com/translator', { signal, headers: { 'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8' } });
  const html = await res.text();
  const finalHost = new URL(res.url).host;
  const ig = html.match(/IG:"([^"]+)"/)?.[1];
  const iid = html.match(/data-iid="([^"]+)"/)?.[1] || 'translator.5028';
  const abuse = html.match(/params_AbusePreventionHelper\s*=\s*\[([^\]]+)\]/)?.[1];
  if (!ig || !abuse) throw new QueryError('api', '无法获取 Bing 翻译凭据');
  const [key, token, interval] = abuse.split(',').map((s) => s.replace(/"/g, '').trim());
  const setCookie = res.headers.getSetCookie?.() || [];
  Object.assign(bingState, {
    host: finalHost, IG: ig, IID: iid, key, token,
    expires: Number(key) + Number(interval || 3600000) - 60000,
    cookie: setCookie.map((c) => c.split(';')[0]).join('; '),
  });
  if (!(bingState.expires > Date.now())) bingState.expires = Date.now() + 10 * 60 * 1000;
  return bingState;
}

const BING_MAP = { auto: 'auto-detect', 'Simplified-Chinese': 'zh-Hans', 'Traditional-Chinese': 'zh-Hant', 'Classical-Chinese': 'lzh', Norwegian: 'nb', Filipino: 'fil', 'Brazilian-Portuguese': 'pt', Portuguese: 'pt-PT', Serbian: 'sr-Cyrl', Mongolian: 'mn-Cyrl', Hebrew: 'he' };

const bing = {
  id: 'Bing',
  titleKey: 'bing_translate',
  icon: 'Bing',
  needsKey: false,
  link: (text, from, to) => `https://www.bing.com/translator?text=${encodeURIComponent(text)}&from=${code(from, BING_MAP)}&to=${code(to, BING_MAP)}`,
  async translate({ text, from, to, signal }) {
    let cfg = await bingConfig(signal);
    const call = async () => {
      const url = `https://${cfg.host}/ttranslatev3?isVertical=1&IG=${cfg.IG}&IID=${cfg.IID}`;
      return request(url, {
        method: 'POST', signal,
        headers: { Cookie: cfg.cookie, Referer: `https://${cfg.host}/translator`, Origin: `https://${cfg.host}` },
        form: { fromLang: code(from, BING_MAP), to: code(to, BING_MAP), text, token: cfg.token, key: cfg.key, tryFetchingGenderDebiasedTranslations: 'true' },
      });
    };
    let res = await call();
    let body = await res.text();
    if (!res.ok || !body.trim().startsWith('[')) {
      bingState.token = '';
      cfg = await bingConfig(signal);
      res = await call();
      body = await res.text();
    }
    let data;
    try { data = JSON.parse(body); } catch { throw new QueryError('api', `Bing: ${body.slice(0, 200)}`); }
    if (!Array.isArray(data)) throw new QueryError('api', `Bing: ${data.errorMessage || data.statusCode || '请求失败'}`);
    const item = data[0];
    const translation = (item.translations || []).map((t) => t.text).join('\n');
    return { translation, detectedFrom: L.fromCode(item.detectedLanguage?.language)?.id };
  },
};

// ---------------------------------------------------------------- DeepL
const deeplIds = { instance: uuid(), session: uuid() };
const DEEPL_MAP = { 'Simplified-Chinese': 'zh-Hans', 'Traditional-Chinese': 'zh-Hant', 'Brazilian-Portuguese': 'pt-BR', Portuguese: 'pt-PT', Norwegian: 'nb' };

const deepl = {
  id: 'DeepL',
  titleKey: 'deepL_translate',
  icon: 'DeepL',
  needsKey: false,
  config: [
    { key: 'translationMode', type: 'select', titleKey: 'service.configuration.deepl.translation.header', options: [['webFirst', 'web_first'], ['authKeyFirst', 'authKey_first']], default: 'webFirst' },
    { key: 'apiKey', type: 'secret', titleKey: 'service.configuration.deepl.auth_key.title', placeholder: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx:fx' },
    { key: 'endpoint', type: 'text', titleKey: 'service.configuration.deepl.endpoint.title', placeholder: 'https://api-free.deepl.com/v2/translate' },
  ],
  link: (text, from, to) => `https://www.deepl.com/translator#${(code(from, DEEPL_MAP) || 'auto').toLowerCase()}/${(code(to, DEEPL_MAP) || 'en').toLowerCase()}/${encodeURIComponent(text)}`,
  async translate(ctx) {
    const { settings } = ctx;
    const useKeyFirst = settings.translationMode === 'authKeyFirst' && settings.apiKey;
    if (useKeyFirst) {
      try { return await deeplOfficial(ctx); } catch (e) { if (e.type === 'cancelled') throw e; return deeplWeb(ctx); }
    }
    try { return await deeplWeb(ctx); } catch (e) {
      if (e.type === 'cancelled' || !settings.apiKey) throw e;
      return deeplOfficial(ctx);
    }
  },
};

async function deeplWeb({ text, from, to, signal }) {
  const appVersion = '26.52';
  const src = from === 'auto' ? undefined : (code(from, DEEPL_MAP) || '').toLowerCase().replace('zh-hans', 'zh-Hans').replace('zh-hant', 'zh-Hant');
  let tgt = code(to, DEEPL_MAP);
  if (tgt === 'en') tgt = 'en-US';
  const res = await request('https://oneshot-free.www.deepl.com/v1/translate', {
    method: 'POST', signal,
    headers: {
      Authorization: 'None', 'User-Agent': `DeepL/${appVersion} CFNetwork/3826.600.41 Darwin/25.0.0`,
      'x-app-os-version': '26.0', 'x-app-instance-id': deeplIds.instance, 'x-app-session-id': deeplIds.session,
    },
    json: {
      text: [text], target_lang: tgt, ...(src ? { source_lang: src } : {}), usage_type: 'translate',
      app_information: { os: 'iOS', os_version: '26.0', app_version: appVersion, app_build: '5443737', instance_id: deeplIds.instance },
    },
  });
  const body = await res.text();
  if (!res.ok) throw new QueryError('api', `DeepL HTTP ${res.status}${res.status === 429 ? '（请求过于频繁）' : ''}`);
  const data = JSON.parse(body);
  const t = data.translations?.[0];
  if (!t) throw new QueryError('api', 'DeepL 没有返回结果');
  return { translation: t.text, detectedFrom: L.fromCode(t.detected_source_language)?.id };
}

async function deeplOfficial({ text, from, to, signal, settings }) {
  const key = settings.apiKey;
  if (!key) throw new QueryError('noKey', '请先填写 DeepL Auth Key');
  const host = key.endsWith(':fx') ? 'https://api-free.deepl.com' : 'https://api.deepl.com';
  const url = settings.endpoint || `${host}/v2/translate`;
  let tgt = (code(to, DEEPL_MAP) || '').toUpperCase();
  if (tgt === 'EN') tgt = 'EN-US';
  if (tgt === 'ZH-HANS') tgt = 'ZH-HANS';
  const data = await getJSON(url, {
    method: 'POST', signal, headers: { Authorization: `DeepL-Auth-Key ${key}` },
    json: { text: [text], target_lang: tgt, ...(from === 'auto' ? {} : { source_lang: (code(from, DEEPL_MAP) || '').split('-')[0].toUpperCase() }) },
  });
  const t = data.translations?.[0];
  return { translation: t?.text || '', detectedFrom: L.fromCode(t?.detected_source_language)?.id };
}

// ---------------------------------------------------------------- Youdao
const YOUDAO_MAP = { auto: 'auto', 'Simplified-Chinese': 'zh-CHS', 'Traditional-Chinese': 'zh-CHT', 'Classical-Chinese': 'zh-CHS' };
const YOUDAO_HEADERS = { Referer: 'https://fanyi.youdao.com', Cookie: 'OUTFOX_SEARCH_USER_ID=1796239350@10.110.96.157;' };
const YD = { client: 'fanyideskweb', product: 'webfanyi', appVersion: '1.0.0', vendor: 'web', pointParam: 'client,mysticTime,product', keyfrom: 'fanyi.web', defaultKey: 'asdjnjfenknafdfsdfsd' };
let youdaoKeyCache = null;

function ydSign(ts, key) {
  return md5(`client=${YD.client}&mysticTime=${ts}&product=${YD.product}&key=${key}`);
}

function ydParams(extra) {
  return { client: YD.client, product: YD.product, appVersion: YD.appVersion, vendor: YD.vendor, pointParam: YD.pointParam, keyfrom: YD.keyfrom, keyid: '', sign: '', mysticTime: '', ...extra };
}

async function youdaoKey(signal) {
  if (youdaoKeyCache && Date.now() - youdaoKeyCache.time < 30 * 60 * 1000) return youdaoKeyCache.data;
  const ts = String(Date.now());
  const qs = new URLSearchParams(ydParams({ keyid: 'webfanyi-key-getter', sign: ydSign(ts, YD.defaultKey), mysticTime: ts }));
  const data = await getJSON(`https://dict.youdao.com/webtranslate/key?${qs}`, { headers: YOUDAO_HEADERS, signal });
  if (!data?.data?.secretKey) throw new QueryError('api', '无法获取有道翻译密钥');
  youdaoKeyCache = { time: Date.now(), data: data.data };
  return data.data;
}

function ydDecrypt(text, aesKey, aesIv) {
  const key = crypto.createHash('md5').update(aesKey).digest();
  const iv = crypto.createHash('md5').update(aesIv).digest();
  const decipher = crypto.createDecipheriv('aes-128-cbc', key, iv);
  const buf = Buffer.from(text.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
  return Buffer.concat([decipher.update(buf), decipher.final()]).toString('utf8');
}

function youdaoDictLanguage(from, to) {
  const supported = { English: 'en', Japanese: 'ja', French: 'fr', Korean: 'ko' };
  let foreign;
  if (L.isChinese(from)) foreign = supported[to];
  else if (L.isChinese(to)) foreign = supported[from];
  return foreign || null;
}

function isWordLike(text) {
  const t = text.trim();
  if (!t || t.length > 40 || /\n/.test(t)) return false;
  if (/^[一-鿿]{1,6}$/.test(t)) return true;
  return t.split(/\s+/).length <= 3 && !/[.!?。！？]$/.test(t);
}

async function youdaoDict({ text, from, to, signal }) {
  const le = youdaoDictLanguage(from, to);
  if (!le || !isWordLike(text)) return null;
  const ww = `${text}webdict`;
  const time = [...ww].length % 10;
  const salt = md5(ww);
  const sign = md5(`web${text}${time}Mk6hqtUp33DGGtoS63tTJbMUYjRrG1Lu${salt}`);
  const data = await getJSON('https://dict.youdao.com/jsonapi_s?doctype=json&jsonversion=4', {
    method: 'POST', signal, headers: YOUDAO_HEADERS,
    form: { q: text, le, client: 'web', t: String(time), sign, keyfrom: 'webdict' },
  });
  const result = { isWord: true };
  const ec = data.ec?.word;
  if (ec) {
    const phonetics = [];
    if (ec.ukphone) phonetics.push({ label: '英', text: ec.ukphone, audio: ec.ukspeech ? `https://dict.youdao.com/dictvoice?audio=${ec.ukspeech}` : `https://dict.youdao.com/dictvoice?audio=${encodeURIComponent(text)}&type=1` });
    if (ec.usphone) phonetics.push({ label: '美', text: ec.usphone, audio: ec.usspeech ? `https://dict.youdao.com/dictvoice?audio=${ec.usspeech}` : `https://dict.youdao.com/dictvoice?audio=${encodeURIComponent(text)}&type=2` });
    result.phonetics = phonetics;
    result.explains = (ec.trs || []).map((t) => ({ part: t.pos || '', means: [t.tran || t.tr?.[0]?.l?.i?.[0] || ''] })).filter((e) => e.means[0]);
    result.forms = (ec.wfs || []).map((w) => ({ name: w.wf?.name, value: w.wf?.value })).filter((w) => w.name);
    result.examTypes = ec.exam_type || data.ec?.exam_type || [];
  }
  const ce = data.ce?.word;
  if (!ec && ce) {
    const trs = (ce.trs || []).map((t) => ({ part: t.pos || '', means: [t['#text'] || t.text || t.tr?.[0]?.l?.i?.map?.((i) => (typeof i === 'string' ? i : i['#text'])).join('') || ''] })).filter((e) => e.means[0]);
    result.explains = trs;
    if (ce.phone) result.phonetics = [{ label: '拼', text: ce.phone }];
  }
  const newhh = data.newhh?.dataList?.[0];
  if (!ec && !ce && newhh?.sense) {
    result.explains = newhh.sense.map((s) => ({ part: s.cat || '', means: [s.def?.join?.('；') || ''] }));
  }
  const web = data.web_trans?.['web-translation']?.[0]?.trans;
  if (web?.length) result.webTrans = web.slice(0, 4).map((w) => w.value);
  const simpleTrans = data.simple?.word?.[0];
  if (!result.explains?.length && !web?.length && !simpleTrans) return null;
  result.translation = result.explains?.[0]?.means?.[0]?.split(/[；;，,]/)[0] || result.webTrans?.[0] || '';
  return result;
}

async function youdaoTranslate({ text, from, to, signal }) {
  const key = await youdaoKey(signal);
  const ts = String(Date.now());
  const form = ydParams({ i: text, from: code(from, YOUDAO_MAP), to: to === 'auto' ? '' : code(to, YOUDAO_MAP), dictResult: 'false', keyid: 'webfanyi', sign: ydSign(ts, key.secretKey), mysticTime: ts });
  const res = await request('https://dict.youdao.com/webtranslate', { method: 'POST', signal, headers: YOUDAO_HEADERS, form });
  const body = await res.text();
  let data;
  try { data = JSON.parse(ydDecrypt(body, key.aesKey, key.aesIv)); } catch {
    youdaoKeyCache = null;
    throw new QueryError('api', '有道翻译响应解析失败');
  }
  if (data.code !== 0) throw new QueryError('api', `有道翻译错误：${data.code}`);
  const translation = (data.translateResult || []).map((g) => g.map((x) => x.tgt).join('')).join('\n');
  const [srcLang] = String(data.type || '').split('2');
  return { translation, detectedFrom: L.fromCode(srcLang === 'zh-CHS' ? 'zh-CN' : srcLang)?.id };
}

const youdao = {
  id: 'Youdao',
  titleKey: 'youdao_dict',
  icon: 'Youdao',
  needsKey: false,
  link: (text) => `https://www.youdao.com/result?word=${encodeURIComponent(text)}&lang=en`,
  async translate(ctx) {
    const dict = await youdaoDict(ctx).catch((e) => { if (e.type === 'cancelled') throw e; return null; });
    if (dict) return dict;
    return youdaoTranslate(ctx);
  },
};

module.exports = { google, bing, deepl, youdao, isWordLike, YOUDAO_HEADERS };
