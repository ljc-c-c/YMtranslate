// Text to speech: Windows voices (speechSynthesis), Youdao and Google audio, or a TTS plugin.
/* global YM, YMLanguages */
(function () {
  let audio = null;
  let onEnd = null;

  function stop() {
    speechSynthesis.cancel();
    if (audio) { audio.pause(); audio = null; }
    onEnd?.();
    onEnd = null;
  }

  function playURL(url) {
    return new Promise((resolve, reject) => {
      audio = new Audio(url);
      audio.onended = () => { resolve(); onEnd?.(); onEnd = null; };
      audio.onerror = () => reject(new Error('audio failed'));
      audio.play().catch(reject);
    });
  }

  function systemSpeak(text, lang) {
    return new Promise((resolve) => {
      const s = YM.state.settings;
      const u = new SpeechSynthesisUtterance(text);
      const code = YMLanguages.byId[lang]?.code || 'en';
      u.lang = code;
      u.rate = Number(s.ttsRate) || 1;
      const voices = speechSynthesis.getVoices();
      const chosen = (s.ttsVoice && voices.find((v) => v.voiceURI === s.ttsVoice && v.lang.toLowerCase().startsWith(code.split('-')[0]))) || voices.find((v) => v.lang.toLowerCase() === code.toLowerCase()) || voices.find((v) => v.lang.toLowerCase().startsWith(code.split('-')[0].toLowerCase()));
      if (chosen) u.voice = chosen;
      u.onend = () => { resolve(); onEnd?.(); onEnd = null; };
      u.onerror = () => resolve();
      speechSynthesis.speak(u);
    });
  }

  // audioURL: an explicit pronunciation URL (e.g. Youdao US/UK) takes priority.
  async function speak(text, lang = 'auto', { audioURL, done } = {}) {
    stop();
    onEnd = done || null;
    if (!text) return;
    const l = lang === 'auto' ? YMLanguages.detect(text) : lang;
    const s = YM.state.settings;
    const code = YMLanguages.byId[l]?.code || 'en';
    try {
      if (audioURL) return await playURL(audioURL);
      const isEnglishWord = l === 'English' && /^[a-zA-Z' -]{1,40}$/.test(text.trim());
      if (isEnglishWord && s.preferYoudaoTTSForEnglishWord) {
        return await playURL(`https://dict.youdao.com/dictvoice?audio=${encodeURIComponent(text.trim())}&type=${s.englishPronunciation === 'uk' ? 1 : 2}`);
      }
      const service = s.ttsService || 'system';
      if (service.startsWith('BobPlugin#')) return await playURL(await window.ym.invoke('tts:plugin', service, text, l));
      if (service.startsWith('CustomTTS#')) return await playURL(await window.ym.invoke('tts:custom', service, text));
      if (service === 'youdao') return await playURL(`https://dict.youdao.com/dictvoice?audio=${encodeURIComponent(text.slice(0, 500))}&le=${code.split('-')[0]}`);
      if (service === 'google') return await playURL(`https://translate.google.com/translate_tts?ie=UTF-8&client=tw-ob&tl=${encodeURIComponent(code)}&q=${encodeURIComponent(text.slice(0, 200))}`);
      return await systemSpeak(text, l);
    } catch {
      return systemSpeak(text, l);
    }
  }

  window.YMTTS = { speak, stop, isPlaying: () => speechSynthesis.speaking || Boolean(audio && !audio.paused) };
})();
