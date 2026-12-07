// Translation APIs that need the user's own key: Baidu, Volcano, NiuTrans, Caiyun, Alibaba.
const crypto = require('crypto');
const L = require('../../shared/languages');
const { QueryError, getJSON, md5, sha256, hmac } = require('./http');

function need(settings, ...keys) {
  for (const k of keys) if (!settings[k]) throw new QueryError('noKey', '请先在「设置 › 服务」中填写密钥');
}

function mapped(lang, map, fallbackToCode = true) {
  if (map[lang]) return map[lang];
  return fallbackToCode ? L.byId[lang]?.code : undefined;
}

// ---------------------------------------------------------------- Baidu
const BAIDU = { auto: 'auto', 'Simplified-Chinese': 'zh', 'Traditional-Chinese': 'cht', 'Classical-Chinese': 'wyw', Japanese: 'jp', Korean: 'kor', French: 'fra', Spanish: 'spa', Arabic: 'ara', Vietnamese: 'vie', Swedish: 'swe', Romanian: 'rom', Danish: 'dan', Finnish: 'fin', Bulgarian: 'bul', Estonian: 'est', Slovenian: 'slo' };
const baidu = {
  id: 'Baidu', titleKey: 'baidu_translate', icon: 'Baidu', needsKey: true,
  config: [
    { key: 'appId', type: 'text', titleKey: 'service.configuration.baidu.app_id.title' },
    { key: 'apiKey', type: 'secret', titleKey: 'service.configuration.baidu.secret_key.title' },
  ],
  link: (text) => `https://fanyi.baidu.com/#auto/zh/${encodeURIComponent(text)}`,
  async translate({ text, from, to, signal, settings }) {
    need(settings, 'appId', 'apiKey');
    const salt = String(Date.now());
    const sign = md5(settings.appId + text + salt + settings.apiKey);
    const data = await getJSON('https://fanyi-api.baidu.com/api/trans/vip/translate', {
      method: 'POST', signal,
      form: { q: text, from: mapped(from, BAIDU), to: mapped(to, BAIDU), appid: settings.appId, salt, sign },
    });
    if (data.error_code) throw new QueryError('api', `百度翻译错误 ${data.error_code}: ${data.error_msg}`);
    const rev = Object.fromEntries(Object.entries(BAIDU).map(([k, v]) => [v, k]));
    return { translation: data.trans_result.map((r) => r.dst).join('\n'), detectedFrom: rev[data.from] || L.fromCode(data.from)?.id };
  },
};

// ---------------------------------------------------------------- Caiyun
const CAIYUN = { auto: 'auto', 'Simplified-Chinese': 'zh', 'Traditional-Chinese': 'zh-Hant' };
const caiyun = {
  id: 'Caiyun', titleKey: 'caiyun_translate', icon: 'Caiyun', needsKey: true,
  config: [{ key: 'apiKey', type: 'secret', titleKey: 'service.configuration.caiyun.token.title' }],
  link: () => 'https://fanyi.caiyunapp.com/',
  async translate({ text, from, to, signal, settings }) {
    need(settings, 'apiKey');
    const data = await getJSON('https://api.interpreter.caiyunai.com/v1/translator', {
      method: 'POST', signal, headers: { 'X-Authorization': `token ${settings.apiKey}` },
      json: { source: text.split('\n'), trans_type: `${mapped(from, CAIYUN)}2${mapped(to, CAIYUN)}`, request_id: 'ymtranslate', detect: true, media: 'text' },
    });
    if (!data.target) throw new QueryError('api', `彩云小译：${data.message || '请求失败'}`);
    return { translation: data.target.join('\n') };
  },
};

// ---------------------------------------------------------------- NiuTrans
const NIU = { auto: 'auto', 'Simplified-Chinese': 'zh', 'Traditional-Chinese': 'cht' };
const niutrans = {
  id: 'NiuTrans', titleKey: 'niuTrans_translate', icon: 'NiuTrans', needsKey: true,
  config: [{ key: 'apiKey', type: 'secret', titleKey: 'service.configuration.niutrans.api_key.title' }],
  link: () => 'https://niutrans.com/trans',
  async translate({ text, from, to, signal, settings }) {
    need(settings, 'apiKey');
    const data = await getJSON('https://api.niutrans.com/NiuTransServer/translation', {
      method: 'POST', signal, json: { from: mapped(from, NIU), to: mapped(to, NIU), apikey: settings.apiKey, src_text: text },
    });
    if (data.error_code) throw new QueryError('api', `小牛翻译 ${data.error_code}: ${data.error_msg}`);
    return { translation: data.tgt_text };
  },
};

// ---------------------------------------------------------------- Volcano (signature V4)
const VOLC = { auto: '', 'Simplified-Chinese': 'zh', 'Traditional-Chinese': 'zh-Hant', 'Classical-Chinese': 'lzh' };
const volcano = {
  id: 'Volcano', titleKey: 'volcano_translate', icon: 'Volcano', needsKey: true,
  config: [
    { key: 'accessKeyId', type: 'text', titleKey: 'service.configuration.volcano.access_key_id.title' },
    { key: 'apiKey', type: 'secret', titleKey: 'service.configuration.volcano.secret_access_key.title' },
  ],
  link: (text) => `https://translate.volcengine.com/?text=${encodeURIComponent(text)}`,
  async translate({ text, from, to, signal, settings }) {
    need(settings, 'accessKeyId', 'apiKey');
    const host = 'translate.volcengineapi.com';
    const query = 'Action=TranslateText&Version=2020-06-01';
    const body = JSON.stringify({ SourceLanguage: mapped(from, VOLC) || undefined, TargetLanguage: mapped(to, VOLC), TextList: [text] });
    const now = new Date();
    const xDate = now.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
    const shortDate = xDate.slice(0, 8);
    const payloadHash = sha256(body);
    const signedHeaders = 'content-type;host;x-content-sha256;x-date';
    const canonical = ['POST', '/', query, `content-type:application/json\nhost:${host}\nx-content-sha256:${payloadHash}\nx-date:${xDate}\n`, signedHeaders, payloadHash].join('\n');
    const scope = `${shortDate}/cn-north-1/translate/request`;
    const toSign = ['HMAC-SHA256', xDate, scope, sha256(canonical)].join('\n');
    let k = hmac('sha256', settings.apiKey, shortDate);
    k = hmac('sha256', k, 'cn-north-1');
    k = hmac('sha256', k, 'translate');
    k = hmac('sha256', k, 'request');
    const signature = hmac('sha256', k, toSign, 'hex');
    const data = await getJSON(`https://${host}/?${query}`, {
      method: 'POST', signal, body,
      headers: {
        'Content-Type': 'application/json', 'X-Date': xDate, 'X-Content-Sha256': payloadHash,
        Authorization: `HMAC-SHA256 Credential=${settings.accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
      },
    });
    const err = data.ResponseMetadata?.Error;
    if (err) throw new QueryError('api', `火山翻译：${err.Message || err.Code}`);
    const item = data.TranslationList?.[0];
    return { translation: item?.Translation || '', detectedFrom: L.fromCode(item?.DetectedSourceLanguage)?.id };
  },
};

// ---------------------------------------------------------------- Alibaba (RPC signature)
const ALI = { auto: 'auto', 'Simplified-Chinese': 'zh', 'Traditional-Chinese': 'zh-tw' };
function aliEncode(s) {
  return encodeURIComponent(s).replace(/!/g, '%21').replace(/'/g, '%27').replace(/\(/g, '%28').replace(/\)/g, '%29').replace(/\*/g, '%2A');
}
const alibaba = {
  id: 'Alibaba', titleKey: 'ali_translate', icon: 'Alibaba', needsKey: true,
  config: [
    { key: 'accessKeyId', type: 'text', titleKey: 'service.configuration.ali.access_key_id.title' },
    { key: 'apiKey', type: 'secret', titleKey: 'service.configuration.ali.access_key_secret.title' },
  ],
  link: () => 'https://translate.alibaba.com/',
  async translate({ text, from, to, signal, settings }) {
    need(settings, 'accessKeyId', 'apiKey');
    const params = {
      AccessKeyId: settings.accessKeyId, Action: 'TranslateGeneral', Format: 'JSON', FormatType: 'text', RegionId: 'cn-hangzhou',
      Scene: 'general', SignatureMethod: 'HMAC-SHA1', SignatureNonce: crypto.randomUUID(), SignatureVersion: '1.0',
      SourceLanguage: mapped(from, ALI), SourceText: text, TargetLanguage: mapped(to, ALI),
      Timestamp: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'), Version: '2018-10-12',
    };
    const sorted = Object.keys(params).sort().map((k) => `${aliEncode(k)}=${aliEncode(params[k])}`).join('&');
    const toSign = `POST&${aliEncode('/')}&${aliEncode(sorted)}`;
    const Signature = hmac('sha1', `${settings.apiKey}&`, toSign, 'base64');
    const data = await getJSON('https://mt.cn-hangzhou.aliyuncs.com/', { method: 'POST', signal, form: { ...params, Signature } });
    if (data.Code && String(data.Code) !== '200') throw new QueryError('api', `阿里翻译：${data.Message || data.Code}`);
    return { translation: data.Data?.Translated || '', detectedFrom: L.fromCode(data.Data?.DetectedLanguage)?.id };
  },
};

module.exports = { services: [baidu, volcano, niutrans, caiyun, alibaba] };
