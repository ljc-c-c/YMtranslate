// Languages shared by the main process and the windows. IDs match the Mac app's EZLanguage values,
// so settings exported from the Mac version keep their meaning.
(function (root, factory) {
  const value = factory();
  if (typeof module === 'object' && module.exports) module.exports = value;
  else root.YMLanguages = value;
})(typeof self !== 'undefined' ? self : this, function () {
  // [id, iso code, 中文名, English name, flag, badge]
  const rows = [
    ['auto', 'auto', '自动检测', 'Auto Detect', '🌐', 'A'],
    ['Simplified-Chinese', 'zh-CN', '简体中文', 'Simplified Chinese', '🇨🇳', '简'],
    ['Traditional-Chinese', 'zh-TW', '繁体中文', 'Traditional Chinese', '🇭🇰', '繁'],
    ['Classical-Chinese', 'lzh', '文言文', 'Classical Chinese', '📜', '文'],
    ['English', 'en', '英语', 'English', '🇬🇧', 'En'],
    ['Japanese', 'ja', '日语', 'Japanese', '🇯🇵', '日'],
    ['Korean', 'ko', '韩语', 'Korean', '🇰🇷', '한'],
    ['French', 'fr', '法语', 'French', '🇫🇷', 'Fr'],
    ['Spanish', 'es', '西班牙语', 'Spanish', '🇪🇸', 'Es'],
    ['Catalan', 'ca', '加泰罗尼亚语', 'Catalan', '🇦🇩', 'Ca'],
    ['Portuguese', 'pt', '葡萄牙语', 'Portuguese', '🇵🇹', 'Pt'],
    ['Brazilian-Portuguese', 'pt-BR', '巴西葡萄牙语', 'Brazilian Portuguese', '🇧🇷', 'Br'],
    ['Italian', 'it', '意大利语', 'Italian', '🇮🇹', 'It'],
    ['German', 'de', '德语', 'German', '🇩🇪', 'De'],
    ['Russian', 'ru', '俄语', 'Russian', '🇷🇺', 'Ru'],
    ['Arabic', 'ar', '阿拉伯语', 'Arabic', '🇸🇦', 'Ar'],
    ['Swedish', 'sv', '瑞典语', 'Swedish', '🇸🇪', 'Sv'],
    ['Romanian', 'ro', '罗马尼亚语', 'Romanian', '🇷🇴', 'Ro'],
    ['Thai', 'th', '泰语', 'Thai', '🇹🇭', 'Th'],
    ['Slovak', 'sk', '斯洛伐克语', 'Slovak', '🇸🇰', 'Sk'],
    ['Dutch', 'nl', '荷兰语', 'Dutch', '🇳🇱', 'Nl'],
    ['Hungarian', 'hu', '匈牙利语', 'Hungarian', '🇭🇺', 'Hu'],
    ['Greek', 'el', '希腊语', 'Greek', '🇬🇷', 'El'],
    ['Danish', 'da', '丹麦语', 'Danish', '🇩🇰', 'Da'],
    ['Finnish', 'fi', '芬兰语', 'Finnish', '🇫🇮', 'Fi'],
    ['Polish', 'pl', '波兰语', 'Polish', '🇵🇱', 'Pl'],
    ['Czech', 'cs', '捷克语', 'Czech', '🇨🇿', 'Cs'],
    ['Turkish', 'tr', '土耳其语', 'Turkish', '🇹🇷', 'Tr'],
    ['Lithuanian', 'lt', '立陶宛语', 'Lithuanian', '🇱🇹', 'Lt'],
    ['Latvian', 'lv', '拉脱维亚语', 'Latvian', '🇱🇻', 'Lv'],
    ['Ukrainian', 'uk', '乌克兰语', 'Ukrainian', '🇺🇦', 'Uk'],
    ['Bulgarian', 'bg', '保加利亚语', 'Bulgarian', '🇧🇬', 'Bg'],
    ['Indonesian', 'id', '印尼语', 'Indonesian', '🇮🇩', 'Id'],
    ['Malay', 'ms', '马来语', 'Malay', '🇲🇾', 'Ms'],
    ['Slovenian', 'sl', '斯洛文尼亚语', 'Slovenian', '🇸🇮', 'Sl'],
    ['Estonian', 'et', '爱沙尼亚语', 'Estonian', '🇪🇪', 'Et'],
    ['Vietnamese', 'vi', '越南语', 'Vietnamese', '🇻🇳', 'Vi'],
    ['Persian', 'fa', '波斯语', 'Persian', '🇮🇷', 'Fa'],
    ['Hindi', 'hi', '印地语', 'Hindi', '🇮🇳', 'Hi'],
    ['Telugu', 'te', '泰卢固语', 'Telugu', '🇮🇳', 'Te'],
    ['Tamil', 'ta', '泰米尔语', 'Tamil', '🇮🇳', 'Ta'],
    ['Urdu', 'ur', '乌尔都语', 'Urdu', '🇵🇰', 'Ur'],
    ['Filipino', 'tl', '菲律宾语', 'Filipino', '🇵🇭', 'Tl'],
    ['Khmer', 'km', '高棉语', 'Khmer', '🇰🇭', 'Km'],
    ['Lao', 'lo', '老挝语', 'Lao', '🇱🇦', 'Lo'],
    ['Bengali', 'bn', '孟加拉语', 'Bengali', '🇧🇩', 'Bn'],
    ['Burmese', 'my', '缅甸语', 'Burmese', '🇲🇲', 'My'],
    ['Norwegian', 'no', '挪威语', 'Norwegian', '🇳🇴', 'No'],
    ['Serbian', 'sr', '塞尔维亚语', 'Serbian', '🇷🇸', 'Sr'],
    ['Croatian', 'hr', '克罗地亚语', 'Croatian', '🇭🇷', 'Hr'],
    ['Mongolian', 'mn', '蒙古语', 'Mongolian', '🇲🇳', 'Mn'],
    ['Hebrew', 'he', '希伯来语', 'Hebrew', '🇮🇱', 'He'],
    ['Georgian', 'ka', '格鲁吉亚语', 'Georgian', '🇬🇪', 'Ka'],
    ['Uyghur', 'ug', '维吾尔语', 'Uyghur', '🇨🇳', 'Ug'],
  ];
  const list = rows.map(([id, code, zh, en, flag, badge]) => ({ id, code, zh, en, flag, badge }));
  const byId = Object.fromEntries(list.map((l) => [l.id, l]));
  const byCode = {};
  for (const l of list) byCode[l.code.toLowerCase()] = l;
  Object.assign(byCode, { zh: byId['Simplified-Chinese'], 'zh-hans': byId['Simplified-Chinese'], 'zh-hant': byId['Traditional-Chinese'], 'zh-tw': byId['Traditional-Chinese'], 'zh-hk': byId['Traditional-Chinese'], iw: byId.Hebrew, nb: byId.Norwegian, fil: byId.Filipino });

  function isChinese(id) {
    return id === 'Simplified-Chinese' || id === 'Traditional-Chinese' || id === 'Classical-Chinese';
  }

  function name(id, uiLang) {
    const l = byId[id];
    if (!l) return id;
    return uiLang === 'en' ? l.en : l.zh;
  }

  function fromCode(code) {
    if (!code) return null;
    const c = String(code).toLowerCase();
    return byCode[c] || byCode[c.split('-')[0]] || null;
  }

  // Script-based detection used when no service reports the language. Mirrors the Mac app's
  // quick checks (Chinese / Japanese kana / Hangul / Cyrillic / Arabic / Thai / Latin).
  function detect(text) {
    const s = String(text || '').trim();
    if (!s) return 'auto';
    const count = (re) => (s.match(re) || []).length;
    const kana = count(/[぀-ヿ]/g);
    const han = count(/[一-鿿]/g);
    const hangul = count(/[가-힯]/g);
    const cyr = count(/[Ѐ-ӿ]/g);
    const arabic = count(/[؀-ۿ]/g);
    const thai = count(/[฀-๿]/g);
    const greek = count(/[Ͱ-Ͽ]/g);
    const hebrew = count(/[֐-׿]/g);
    const latin = count(/[A-Za-z]/g);
    const total = kana + han + hangul + cyr + arabic + thai + greek + hebrew + latin || 1;
    if (kana > 0 && kana / total > 0.05) return 'Japanese';
    if (hangul / total > 0.3) return 'Korean';
    if (han / total > 0.3) {
      // Traditional-only characters hint at Traditional Chinese.
      const trad = count(/[們這來時會說對學國過還進與當開關無點發體區後麼]/g);
      const simp = count(/[们这来时会说对学国过还进与当开关无点发体区后么]/g);
      return trad > simp ? 'Traditional-Chinese' : 'Simplified-Chinese';
    }
    if (cyr / total > 0.3) return /[іїєґ]/i.test(s) ? 'Ukrainian' : 'Russian';
    if (arabic / total > 0.3) return /[پچژگ]/.test(s) ? 'Persian' : 'Arabic';
    if (thai / total > 0.3) return 'Thai';
    if (greek / total > 0.3) return 'Greek';
    if (hebrew / total > 0.3) return 'Hebrew';
    if (latin / total > 0.3) {
      if (/[äöüß]/i.test(s) && /\b(und|der|die|das|ist|nicht)\b/i.test(s)) return 'German';
      if (/[àâçéèêëîïôûùüÿœ]/i.test(s) && /\b(le|la|les|est|et|une|des)\b/i.test(s)) return 'French';
      if (/[ñ¿¡]/i.test(s) || /\b(el|los|las|que|por|para|está)\b/i.test(s)) return 'Spanish';
      if (/[ãõ]/i.test(s) || /\b(não|você|uma|com)\b/i.test(s)) return 'Portuguese';
      if (/\b(il|della|che|sono|gli|perché)\b/i.test(s)) return 'Italian';
      if (/[ăâîșț]/i.test(s)) return 'Romanian';
      if (/[ąćęłńóśźż]/i.test(s)) return 'Polish';
      if (/[ěščřžýáíéůú]/i.test(s)) return 'Czech';
      if (/[ğış]/i.test(s)) return 'Turkish';
      if (/[ơưđ]|[ạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]/i.test(s)) return 'Vietnamese';
      return 'English';
    }
    return 'English';
  }

  // The Mac app picks the target from the first/second language: text in the first language goes
  // to the second, anything else to the first.
  function autoTarget(from, first, second) {
    if (from === first || (isChinese(from) && isChinese(first))) return second;
    return first;
  }

  return { list, byId, fromCode, isChinese, name, detect, autoTarget };
});
