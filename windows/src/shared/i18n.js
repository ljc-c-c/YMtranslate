// Localized strings: the Mac app's String Catalog (zh / en) plus Windows-only keys.
(function (root, factory) {
  const value = factory(typeof require === 'function' ? require : null);
  if (typeof module === 'object' && module.exports) module.exports = value;
  else root.YMI18n = value;
})(typeof self !== 'undefined' ? self : this, function (req) {
  let base = {};
  if (req) {
    try { base = req('./strings.json'); } catch { base = {}; }
  }

  const win = {
    // Mac wording that does not hold on Windows.
    'hints_keyboard_shortcuts_font_size': { zh: '支持在翻译窗口通过快捷键 Ctrl +/- 修改字体大小', en: 'Font size can be changed with Ctrl +/- in the translation windows.' },
    'setting.advance.show_ocr_menu_items_desc': { zh: '在托盘菜单中显示 OCR 相关的菜单项（截图 OCR、剪贴板 OCR、OCR 窗口）。', en: 'Show OCR items in the tray menu (Screenshot OCR, Clipboard OCR, OCR window).' },
    'setting.advance.click_icon_query_info': { zh: '点击划词查询图标时才查询', en: 'Query only when the query icon is clicked' },
    'disabled_title': { zh: '在“禁止名单”中的应用里划词，不会弹出查询图标。', en: 'Selecting text in these apps does not show the query icon.' },
    'win.disabled.empty_hint': { zh: '点上方「添加」，选择不想弹出划词图标的应用。', en: 'Click Add above to choose apps where the query icon should not appear.' },
    'win.page.favorites': { zh: '收藏与历史', en: 'Favorites & History' },
    'service.configuration.title': { zh: '服务配置', en: 'Configuration' },
    'setting.general.card.system': { zh: '启动与托盘', en: 'Startup & Tray' },
    'setting.page.general.subtitle': { zh: '语言、外观、启动方式和托盘图标', en: 'Languages, appearance, startup and the tray icon' },
    'win.ocr.preview.title': { zh: '文字识别预览', en: 'OCR Preview' },
    'win.ocr.preview.image': { zh: '原图与识别框', en: 'Image and bounding boxes' },
    'win.ocr.preview.regions': { zh: '识别区域', en: 'Recognized regions' },
    'win.ocr.preview.text': { zh: '合并文本', en: 'All merged text' },
    'win.ocr.preview.snip': { zh: '截图', en: 'Take screenshot' },
    'win.ocr.preview.paste': { zh: '粘贴图片', en: 'Paste image' },
    'win.ocr.preview.empty': { zh: '截图或粘贴图片开始识别。', en: 'Take a screenshot or paste an image to recognize text.' },
    'win.ocr.preview.working': { zh: '正在识别文字…', en: 'Recognizing text…' },
    'win.ocr.preview.noClipboard': { zh: '剪贴板里没有图片', en: 'The clipboard has no image' },
    'setting.manga.tutorial.title': { zh: '使用教程', en: 'How to use' },
    'setting.manga.tutorial.subtitle': { zh: '第一次用漫画翻译？按下面几步设置即可。', en: 'New to manga translation? Follow these steps.' },
    'win.manga.tutorial.step1': { zh: '安装扩展：点下方「Chrome」或「Edge」按钮打开扩展页，打开「开发者模式」，选择「加载已解压的扩展程序」（Edge 中为「加载解压缩的扩展」），选中「打开目录」打开的那个文件夹。', en: 'Install the extension: click Chrome or Edge below to open its extensions page, turn on Developer mode, choose Load unpacked and select the folder that Folder opens.' },
    'win.manga.tutorial.step2': { zh: '连接 YMtranslate：点「配对」复制连接码，在浏览器工具栏点 YMtranslate 扩展图标（可先在拼图图标里固定），粘贴连接码后点「连接 YMtranslate」。', en: 'Connect YMtranslate: click Pair to copy the connection key, open the YMtranslate extension from the browser toolbar (pin it from the puzzle icon), paste the key and click Connect.' },
    'win.manga.tutorial.step3': { zh: '添加网站：在「漫画网站域名」中打开开关并添加漫画网站。打开漫画页后，在扩展里点「在当前网站启用并翻译」，并允许访问这个网站。', en: 'Add websites: turn on the switch in Manga websites and add the site. On a manga page, click Enable and translate on this site in the extension and allow access.' },
    'win.manga.tutorial.step4': { zh: '开始翻译：以后打开这些网站的阅读页会自动出现工具栏，点「翻译」即可；也可以在浏览器里按「漫画翻译」快捷键（在「快捷键」页设置）。', en: 'Translate: reading pages on those sites now show the toolbar; click Translate, or press the manga translation shortcut in the browser (set it on the Shortcuts page).' },
    'win.manga.tutorial.step5': { zh: '选择识别并修正：日文漫画建议在「服务 → 文本识别」下载「日漫模式」本地模型，翻译默认用哔哩哔哩翻译。漏掉的气泡用「补框翻译」，识别框不准用「调整识别框」，不满意可「重新翻译这个气泡」。', en: 'Pick OCR and fix results: for Japanese manga download the local Manga model in Services → OCR; translation uses Bilibili by default. Draw a box for missed bubbles, adjust boxes that are off and retranslate bubbles you don’t like.' },
    'win.manga.chrome.title': { zh: 'Chrome / Edge 扩展', en: 'Chrome / Edge extension' },
    'win.manga.chrome.instructions': { zh: '在 Chrome（chrome://extensions）或 Edge（edge://extensions）的扩展页开启「开发者模式」，选择「加载已解压的扩展程序」（Edge 中为「加载解压缩的扩展」）并指定下方文件夹。打开扩展，粘贴连接码。', en: 'Open chrome://extensions (Chrome) or edge://extensions (Edge), turn on Developer mode, choose Load unpacked and select the folder below. Then open the extension and paste the connection key.' },
    'win.manga.chrome.open_chrome': { zh: '打开 Chrome 扩展页', en: 'Open Chrome extensions' },
    'win.manga.chrome.open_edge': { zh: '打开 Edge 扩展页', en: 'Open Edge extensions' },
    'win.manga.chrome.open_failed': { zh: '没有找到这个浏览器，请手动打开扩展页', en: 'Browser not found. Open its extensions page manually.' },
    'win.manga.chrome.folder': { zh: '打开扩展文件夹', en: 'Open extension folder' },
    'win.manga.chrome.pair': { zh: '复制连接码', en: 'Copy connection key' },
    // Short button labels (ui-standard §4.4); the full wording above stays as the tooltip.
    'win.manga.chrome.chrome_short': { zh: 'Chrome', en: 'Chrome' },
    'win.manga.chrome.edge_short': { zh: 'Edge', en: 'Edge' },
    'win.manga.chrome.folder_short': { zh: '打开目录', en: 'Folder' },
    'win.manga.chrome.pair_short': { zh: '配对', en: 'Pair' },
    'win.manga.chrome.copied': { zh: '已复制连接码', en: 'Connection key copied' },
    'win.manga.chrome.configure': { zh: '请在「设置 → 漫画翻译」启用并添加网站。', en: 'Enable manga translation and add a website in Settings.' },
    'win.manga.chrome.active_page': { zh: '请在已配对的 Chrome 或 Edge 中打开已配置的漫画网页。', en: 'Open a configured manga page in paired Chrome or Edge.' },
    'win.manga.reader.auto_turn': { zh: '翻页翻译', en: 'On page turn' },
    'win.manga.reader.ocr': { zh: 'OCR', en: 'OCR' },
    'win.manga.reader.translator': { zh: '翻译模型', en: 'Translator' },
    'win.manga.reader.ahead': { zh: '已预译', en: 'Ready ahead' },
    'win.manga.reader.ahead_waiting': { zh: '正在找下一页', en: 'Finding pages…' },
    'win.manga.reader.restore': { zh: '原文', en: 'Original' },
    'win.manga.reader.submit': { zh: '翻译选框', en: 'Translate boxes' },
    'win.manga.reader.stop': { zh: '停止', en: 'Stop' },
    'win.manga.reader.scanning': { zh: '定位文字…', en: 'Scanning…' },
    'win.manga.reader.translating': { zh: '翻译中…', en: 'Translating…' },
    'win.manga.reader.rate_limit': { zh: '翻译服务提示请求太频繁（429）。请在「漫画翻译」设置里调低「同时翻译数量」，或稍后再试。', en: 'The translator is rate-limiting requests (429). Lower “Simultaneous translations” in Manga Translation settings, or try again later.' },
    'win.manga.reader.rejected': { zh: '翻译服务拒绝了请求：API 密钥无效、已过期，或额度用完。请检查该服务的密钥和余额。', en: 'The translator refused the request: the API key is invalid or expired, or the quota is used up. Check the key and balance.' },
    'win.manga.reader.network': { zh: '连不上翻译服务（网络中断或超时）。请检查网络或代理后重试。', en: "Couldn't reach the translator (offline or timed out). Check your network or proxy and try again." },
    'win.manga.reader.failed_reason': { zh: '当前翻译服务未能翻译漫画文字：{0}', en: 'The translator could not translate this text: {0}' },
    'ocr.service.ai_vision': { zh: 'AI 视觉模型', en: 'AI Vision Model' },
    'service.ai_tool.backend.title': { zh: '驱动模型', en: 'Powered by' },
    'win.selection.uia.title': { zh: '优先使用 UI 自动化取词', en: 'Prefer UI Automation' },
    'win.selection.uia.subtitle': { zh: '优先通过 Windows UI 自动化读取选中文字，不占用剪贴板；读取失败时再模拟 Ctrl+C。', en: 'Read the selection through Windows UI Automation first, without touching the clipboard; fall back to Ctrl+C.' },
    'win.link.bing': { zh: '显示必应词典快捷图标', en: 'Show Bing Dictionary quick link' },
    'win.open_in_bing': { zh: '在必应词典中打开', en: 'Open in Bing Dictionary' },
    'win.tray.tooltip': { zh: 'YMtranslate 🍃', en: 'YMtranslate 🍃' },
    'win.startup': { zh: '开机自启动', en: 'Launch at login' },
    'win.tray.hide': { zh: '隐藏托盘图标', en: 'Hide tray icon' },
    'win.tray.hide.subtitle': { zh: '隐藏后，再次打开 YMtranslate 程序即可回到设置。', en: 'To get back to Settings, open YMtranslate again.' },
    'win.ocr.lang.title': { zh: '识别语言', en: 'Recognition language' },
    'win.ocr.lang.subtitle': { zh: '需要在 Windows「设置 › 时间和语言」中安装对应语言包。', en: 'Install the language pack in Windows Settings › Time & language.' },
    'win.ocr.vision.title': { zh: '视觉模型使用的服务', en: 'Service for the vision model' },
    'win.manga.websites.enabled': { zh: '启用 Chrome / Edge 漫画翻译', en: 'Enable manga translation in Chrome / Edge' },
    'win.manga.websites.add': { zh: '添加域名', en: 'Add domain' },
    'win.manga.websites.invalid': { zh: '请输入有效的域名或网址。', en: 'Enter a valid domain or URL.' },
    'win.ocr.copied': { zh: '已复制识别结果', en: 'Recognized text copied' },
    'win.disabled.add_running': { zh: '从正在运行的应用添加', en: 'Add a running app' },
    'win.disabled.exe': { zh: '可执行文件名，例如 WINWORD', en: 'Process name, e.g. WINWORD' },
    'win.prompt.mode': { zh: '提示词模式', en: 'Prompt mode' },
    'win.history.empty': { zh: '还没有查询记录', en: 'No queries yet' },
    'win.favorites.empty': { zh: '还没有收藏', en: 'No favorites yet' },
    'win.export': { zh: '导出', en: 'Export' },
    'win.plugin.install': { zh: '安装插件…', en: 'Install plugin…' },
    'win.plugin.empty': { zh: '还没有安装插件', en: 'No plugins installed' },
    'win.plugin.empty.message': { zh: '把 .bobplugin 文件拖进来，或点击「安装插件」。', en: 'Drop a .bobplugin file here, or click Install plugin.' },
    'win.ocr.history': { zh: 'OCR 窗口', en: 'OCR Window' },
    'win.about.platform': { zh: 'Windows 版', en: 'for Windows' },
    'win.service.add': { zh: '添加服务', en: 'Add Service' },
    'win.service.remove': { zh: '移除', en: 'Remove' },
    'win.service.validate': { zh: '验证', en: 'Validate' },
    'win.service.validate.ok': { zh: '验证通过', en: 'Looks good' },
    'win.service.rename': { zh: '双击可重命名', en: 'Double-click to rename' },
    'win.quit': { zh: '退出', en: 'Quit' },
    'update.check_now_menu': { zh: '检查更新…', en: 'Check for Updates…' },
    'update.check_now': { zh: '检查更新', en: 'Check for Updates' },
    'update.auto_check': { zh: '自动检查更新', en: 'Check for updates automatically' },
    'update.auto_check.subtitle': { zh: '每天从 GitHub 读取一次最新版本信息，不发送任何个人或查询数据。', en: 'Once a day, reads the latest release on GitHub. Nothing about you or your queries is sent.' },
    'update.dev_build': { zh: '开发版本不检查更新。', en: 'Development builds do not check for updates.' },
    'update.latest_title': { zh: '已是最新版本', en: 'You’re up to date' },
    'update.latest_detail': { zh: 'YMtranslate {0} 是目前的最新版本。', en: 'YMtranslate {0} is the latest version.' },
    'update.available_title': { zh: 'YMtranslate {0} 已发布', en: 'YMtranslate {0} is available' },
    'update.available_detail': { zh: '你现在使用的是 {0}。', en: 'You have {0}.' },
    'update.install': { zh: '下载并安装', en: 'Download and Install' },
    'update.open_release': { zh: '打开下载页', en: 'Open Download Page' },
    'update.later': { zh: '稍后', en: 'Later' },
    'update.skip': { zh: '跳过此版本', en: 'Skip This Version' },
    'update.downloading': { zh: '正在后台下载更新…', en: 'Downloading the update…' },
    'update.ready_title': { zh: 'YMtranslate {0} 已下载', en: 'YMtranslate {0} is ready' },
    'update.ready_detail': { zh: '重新启动后完成安装；也可以稍后，退出应用时自动安装。', en: 'Restart to finish installing, or it installs when you quit.' },
    'update.restart_now': { zh: '立即重启', en: 'Restart Now' },
    'update.error_title': { zh: '检查更新失败', en: 'Could not check for updates' },
    'privacy_statement_content': { zh: 'YMtranslate 不收集崩溃日志和使用统计。你查询的文字只会发送给你启用的服务。\n\n查询历史和 OCR 历史只保存在这台电脑上，可以在对应页面清空。\n\n开启「自动检查更新」时，应用每天从 GitHub 读取一次最新版本信息，不发送任何个人数据或查询内容；可在「通用」中关闭。\n\nYMtranslate 是开源软件，如果你感兴趣，可以查看代码。', en: 'YMtranslate does not collect crash logs or usage analytics. The text you look up is sent only to the services you enable.\n\nQuery history and OCR history are stored only on this computer and can be cleared on their pages.\n\nIf "Check for updates automatically" is on, the app reads the latest release information from GitHub once a day; no personal data or query text is sent. You can turn it off in General.\n\nYMtranslate is open source software; if you are interested, you can check the code.' },
    'win.manga.websites.footer': { zh: '启用后，浏览器扩展会在你添加的网站及其子域名上显示翻译工具栏。', en: 'The browser extension shows the translation toolbar on domains you add and their subdomains.' },
  };

  let lang = 'zh';
  function setLanguage(l) { lang = l === 'en' ? 'en' : 'zh'; }
  function getLanguage() { return lang; }
  function setStrings(s) { base = s || {}; }

  function lookup(key) {
    const entry = win[key] || base[key];
    if (!entry) return null;
    return entry[lang] ?? entry.zh ?? key;
  }

  // t('key', a, b) fills {0} {1}. Keys with SwiftUI interpolation (`… %lld`) are found by prefix.
  function t(key, ...args) {
    let s = lookup(key);
    if (s == null) {
      const k = Object.keys(base).find((x) => x.startsWith(`${key} %`));
      s = k ? lookup(k) : key;
    }
    return String(s).replace(/\{(\d)\}/g, (_, i) => (args[i] ?? ''));
  }

  return { t, setLanguage, getLanguage, setStrings, has: (k) => Boolean(win[k] || base[k]) };
});
