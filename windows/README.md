# YMtranslate for Windows

The Windows version of YMtranslate (a modified [Easydict](https://github.com/tisfeng/Easydict), GPL-3.0).
Its UI follows the Mac app's settings and query layouts, with 15 settings pages, classic and manga ink
themes, light and dark appearances, a selection icon, screenshot OCR and toast notifications.

## Install

- `dist/YMtranslate-1.5.0-x64.exe`: installer (choose the install folder; adds desktop and Start menu shortcuts).
- `dist/YMtranslate-1.5.0-x64.zip`: portable version; unzip and run `YMtranslate.exe`.
- `dist/YMtranslate-1.5.0-arm64.exe` and `dist/YMtranslate-1.5.0-arm64.zip`: native versions for Windows on Arm.

After launch the app sits in the system tray (bottom right). Click the icon for input translation; right-click for the full menu.
The ARM64 builds carry Microsoft Visual C++ Redistributable 14.52.37029 locally for ONNX Runtime.
The ARM64 DLLs in `build/vc-runtime/arm64` come from the signed
[Microsoft Visual C++ Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist).

## Default shortcuts (change them under Settings › Shortcuts)

| Action | Shortcut |
| --- | --- |
| Input translation | Alt + A |
| Screenshot translation | Alt + S |
| Selection translation | Alt + D |
| Show mini window | Alt + F |
| Silent screenshot OCR | Alt + Shift + S |

The Mac app's Option key maps to Alt and Command maps to Ctrl.

## Features

- Translation services: Youdao Dictionary, DeepL, Google, Bing, OpenAI, DeepSeek, Groq, Zhipu, MiniMax, TokenHub, Qianfan,
  Gemini, Claude, Ollama, Doubao, Bilibili translation, custom OpenAI-compatible endpoints (multiple instances), Baidu, Volcano, NiuTrans,
  Caiyun and Alibaba; the polishing, summary and explanation tools; Bob plugins (.bobplugin, for translation, OCR and TTS).
- AI prompt modes (default / manga / academic and custom), switchable from the result card; streaming output; Markdown rendering.
- Selection translation: icon after selecting text with the mouse, hover or click to query; selection shortcut; translate and replace / polish and replace.
- OCR: by default the same on-device "General" model as the Mac app (PaddleOCR PP-OCRv5 mobile, run with ONNX Runtime,
  bundled in the installer, fully offline; Chinese, Japanese, English and more, vertical text included). Windows built-in OCR,
  Youdao OCR and AI vision models are also available. If the local model fails, it falls back to Windows OCR, then Youdao OCR.
  Screenshot / silent / clipboard OCR.
- Text to speech: Windows voices, Youdao, Google; Youdao US/UK pronunciation for English words.
- Favorites, query history, vocabulary notebook (JSONL), AnkiConnect, disabled apps, local HTTP server
  (`/translate`, `/streamTranslate`, `/detect`, `/ocr`, `/selectedText`, same routes as the Mac app).
- The Chrome extension adds a floating toolbar to manga pages on sites you configure. It detects text and
  speech bubbles locally, lays out translated text in the bubble, translates on page turn, and pretranslates upcoming
  pages. Hover over a bubble to show the original, retry the translation or adjust its bounds. Use the toolbar to
  draw an additional region. An optional second translation model shares the requests.
- Screenshot OCR and clipboard OCR can open a dedicated, pinnable preview with the source image, selectable recognition
  boxes and the merged text. Screenshot translation still opens the query window. With local saving enabled,
  OCR History keeps the original thumbnail and recognized text, with search, source filters, copy, retranslation
  and retention controls.
- Local OCR models: General is bundled; the Japanese manga model downloads from Settings › Services › Text Recognition, where the
  query window's OCR quick switch is also set up.
- Custom OpenAI-compatible TTS profiles, Anki field mapping templates, per-window input/language-bar settings, built-in AI,
  Claude Code / Codex / GitHub Copilot through their CLIs, and MDict (.mdx/.mdd) dictionaries.

## Differences from the Mac version

- Bing and other providers handle text translation. The dictionary shortcut opens Bing Dictionary, and imported
  MDict dictionaries support in-app lookup without a network connection.
- The Mac "General" OCR finds text lines with Apple Vision and reads them with PP-OCRv5. Windows has no Vision, so lines come from
  the matching PP-OCRv5 mobile detection model; the recognition model is the same file as on the Mac. In the manga reader, the
  Vision line pass is likewise replaced by this detector.
- AppleScript selection → Windows UI Automation (falls back to simulated Ctrl+C).
- Settings and OCR preview use Mica, and query windows use Acrylic in the Classic theme on Windows 11 22H2 or later.
  The Windows interface uses Segoe UI and Windows title-bar controls.
- Language flags render as letters on Windows, so language badges are used instead.
- Codex sign-in mode downloads the official Codex for Windows (pinned release, SHA-256 checked) instead of the macOS package.

## Chrome manga toolbar

1. In **Settings › Manga Translation**, enable Chrome manga translation and add the sites you want to use,
   for example `mangadex.org`. Open the extension folder from the Chrome extension section.
2. In Chrome, go to `chrome://extensions`, enable Developer mode, and choose **Load unpacked**. Select that folder.
3. Copy the connection key from YMtranslate and paste it into the Chrome extension popup. Keep YMtranslate running
   when translating in Chrome.
4. Open a manga chapter in Chrome. For a site that needs Chrome permission, choose **在当前网站启用并翻译**
   in the extension and grant access to the site.
   A Chrome shortcut can be assigned in `chrome://extensions/shortcuts`. The YMtranslate manga shortcut also
   works on an active, connected Chrome reader tab.

The extension connects to YMtranslate on the loopback interface. Its toolbar is bundled from the macOS
`MangaDexReader.js` source at `manga-extension/reader.js`. Pretranslation follows the configured page count and
uses MangaDex chapter data or upcoming images already loaded in the reader.

## Updates

Installed copies check the latest GitHub release of `ljc-c-c/YMtranslate` once a day (Settings › General ›
自动检查更新, on by default; the tray menu and About page have 检查更新…). A new version can be downloaded,
verified against the SHA-512 in `latest.yml` and installed on restart. The portable zip only shows that a
new version exists and opens the release page. The Mac app reads `appcast.xml` from the same release
through Sparkle.

Releases for both platforms are built with `scripts/release-ymtranslate.sh <version>` in the Mac repository
(see the comments there); `--publish` uploads them to GitHub.

## Development

```bash
npm install
npm start              # run (on Windows)
npm run dist           # package the x64 installer and zip
npm run dist:arm64     # package the ARM64 installer and zip
```

On macOS, `YM_USER_DATA=/tmp/ym YM_DEV_CAPTURE=/tmp/cap npx electron .` saves screenshots of every window for UI checks.
