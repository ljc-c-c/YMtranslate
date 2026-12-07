<div align="center">
  <img src="./docs/images/icon.png" width="128" alt="YMtranslate">
  <h1>YMtranslate</h1>
  <p>A simple dictionary and translation app for macOS, with offline OCR models</p>
  <p>
    <a href="https://github.com/ljc-c-c/YMtranslate/releases"><img src="https://img.shields.io/github/v/release/ljc-c-c/YMtranslate?label=download" alt="Release"></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="GPL-3.0"></a>
    <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13+">
    <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-555" alt="Apple Silicon">
    <img src="https://img.shields.io/badge/iOS-17%2B-black?logo=apple" alt="iOS 17+">
    <img src="https://img.shields.io/badge/Windows-10%2F11-0078D4?logo=windows" alt="Windows 10/11">
  </p>
  <p>English &nbsp;|&nbsp; <a href="./README_ZH.md">中文</a></p>
</div>

<p align="center">
  <img src="./docs/images/translate-light.png" width="380" alt="Translation window (light)">
  &nbsp;
  <img src="./docs/images/translate-dark.png" width="380" alt="Translation window (dark)">
</p>

YMtranslate is modified from [Easydict](https://github.com/tisfeng/Easydict). Select text, press a shortcut or take a screenshot,
and see results from several dictionaries, translators and AI services at once, such as Bilibili Translate (Index-Translate) and
Youdao in the screenshots above.

## ✨ Highlights

### Manga web translation (new in 1.4.0)

Reading MangaDex or another manga site in Chrome, YMtranslate translates the speech bubbles and puts the text back in place:

- **Bubbles found on your Mac**: Comic Text Detector finds the lettering and BubblePop the balloon shapes; the chosen OCR (General,
  Manga or Apple) reads each one and your translation service translates it. The translation is laid out to the balloon's outline,
  over the original lettering painted out with the page's own background.
- **Translate after page turn + pages ahead**: the next page is translated as you turn to it, and the following pages are
  translated in advance, so they are ready when you get there.
- **Fast**: bubbles of a page go out in grouped requests, several at once, optionally shared with a second "parallel" service.
- **Fixable**: retranslate a single bubble, adjust its box, or draw boxes by hand for text the detector missed.
- Pick the OCR, translation service and prompt in **Settings → Manga Translation**, and list the sites that show the toolbar
  automatically. Chrome needs **View → Developer → Allow JavaScript from Apple Events** the first time.

### iPhone / iPad app (new in 1.4.0)

The same manga translation on your phone: the app opens MangaDex in its own browser and uses the same detectors, OCR models,
translation services and prompts as the Mac app, with every model running on the device.

- Full screen like MangaDex added to the Home Screen; a Safari-style bar appears when you scroll back up or long-press, and hides
  itself again.
- Tap a translated bubble for Show original / Retranslate / Adjust box; taps elsewhere turn the page as usual.
- Bilibili Translate works out of the box with no key; add any OpenAI-compatible API, with its key kept in the Keychain.
- See Installation below; the source is in [`iOS/`](./iOS).

### Offline OCR models that read better than the system OCR

Besides the built-in Apple OCR, YMtranslate can download local OCR models from settings. They run fully offline, so screenshots
never leave your Mac:

- **Manga mode** reads Japanese manga dialogue, including vertical text. The system OCR often scrambles vertical Japanese and speech
  bubbles; manga mode reads whole lines correctly, which makes screenshot translation of raw manga practical.
- **General mode** is based on PaddleOCR PP-OCRv5 and reads Chinese, Japanese, English and more, holding up better than the system
  OCR on busy backgrounds and small text.

Click **OCR: Manga ▾** at the bottom of the translation window to switch between System, Manga and General at any time.

<p align="center">
  <img src="./docs/images/settings-ocr.png" width="760" alt="Local OCR models">
</p>
<p align="center">
  <img src="./docs/images/ocr-modes.png" width="160" alt="OCR mode switcher">
</p>

### More

- **Apple-style interface**: redesigned settings and translation windows with system materials, SF Symbols and lightly animated menus.
- **Bilibili Translate preset**: the Bilibili Index-Translate model is built in and works without an API key, including for text in screenshots.
- **Plugins**: compatible with Bob-format translation, OCR and speech plugins (`.bobplugin`).
- **Service management**: rename any service; custom TTS, editable scene prompts and quick model switching in result headers.
- **Privacy**: no crash reporting, usage analytics or auto-update; no network connections while idle.
- **Lighter**: smooth settings navigation, memory released when windows close, fewer resident threads.

<p align="center">
  <img src="./docs/images/settings-general.png" width="760" alt="Settings window">
</p>

## 📦 Installation

1. Download the latest `YMtranslate-x.y.z.dmg` from [Releases](https://github.com/ljc-c-c/YMtranslate/releases), open it and drag
   YMtranslate into Applications.
2. The app is not notarized by Apple. If macOS says it cannot verify the developer on first launch, click **Open Anyway** in
   **System Settings → Privacy & Security**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/YMtranslate.app
   ```
3. When asked, grant Accessibility (selection translation) and Screen Recording (screenshot OCR) in **System Settings → Privacy & Security**.

Requires macOS 13.0 or later; release builds are Apple Silicon only.

The app checks for updates automatically (turn it off in **Settings → General**), or choose **Check for Updates…** in the menu bar.

### Windows

Download `YMtranslate-x.y.z-x64.exe` (Intel/AMD) or `YMtranslate-x.y.z-arm64.exe` (Snapdragon and other Arm devices) from
[Releases](https://github.com/ljc-c-c/YMtranslate/releases) and install it; a portable `.zip` is also available. Runs on Windows 10/11;
the installed version updates itself. Manga web translation uses the bundled extension in Chrome or Edge; see
**Settings → Manga Translation → How to use**.

### iPhone / iPad

Download `YMtranslate-iOS-x.y.z-unsigned.ipa` from [Releases](https://github.com/ljc-c-c/YMtranslate/releases). It is unsigned: sign it with your
own Apple ID when installing, for example with Sideloadly or AltStore. Apps signed with a free Apple ID must be re-signed after
7 days. Runs on iPhone and iPad with iOS 17 or later.

## ⌨️ Usage

| Action | Default shortcut | Description |
| --- | --- | --- |
| Input translation | `⌥ A` | Open the window, type, press Return |
| Selection translation | `⌥ D` | Select text and press the shortcut, or hover the query icon |
| Screenshot translation | `⌥ S` | Select a screen area to recognize and translate |
| Silent screenshot OCR | `⌥ ⇧ S` | Select an area; the recognized text goes to the clipboard |

## 🛠 Building from source

Requires Xcode 26 or later. CocoaPods dependencies are checked in under `Pods/`; Swift packages are fetched on the first build.

```bash
bash scripts/build-ymtranslate.sh              # build, package, sign and install to /Applications
bash scripts/build-ymtranslate.sh --no-install # build and package only; prints the app path
```

Local OCR models need ONNX Runtime 1.32.0: download `Microsoft.ML.OnnxRuntime` 1.32.0 from NuGet and unzip it to
`vendor/onnxruntime-1.32.0` in the repository root (git-ignored), or point `ORT_DIR` at it. Without it the app still builds,
but local OCR models are unavailable.

The script signs with the first valid Apple Development certificate in your keychain and falls back to ad-hoc signing. To sign
with your own team in Xcode, create an untracked `Easydict.local.xcconfig` containing `DEVELOPMENT_TEAM = <your team ID>`.

The iOS app lives in [`iOS/`](./iOS):

```bash
cd iOS
scripts/bootstrap.sh       # fetch ONNX Runtime and the OCR models, copy the detectors, generate the project with xcodegen
scripts/build-ipa.sh       # build the unsigned build/YMtranslate-x.y.z.ipa
```

The Windows app (Electron) lives in [`windows/`](./windows); see its README:

```bash
cd windows
npm install
npm start                  # run in development
npm run dist               # build the x64 installer; npm run dist:arm64 for Arm
```

More guides are in [`docs/user-docs`](./docs/user-docs/en/GUIDE.md). They come from Easydict; "Easydict" there means this app, and
the URL scheme is now `ymtranslate://`.

## 📄 License and acknowledgements

YMtranslate is modified from [Easydict](https://github.com/tisfeng/Easydict) (© 2023-2025 tisfeng) and, like the original, is
released under the [GPL-3.0](./LICENSE) license, without any warranty. You may use, modify and distribute it, provided you keep the
license and copyright notices and publish your modified source under the same license.

- [Easydict](https://github.com/tisfeng/Easydict): the project this one is based on.
- Easydict was inspired by [saladict](https://github.com/crimx/ext-saladict) and [Bob](https://github.com/ripperhe/Bob),
  and its first version was built on [Bob (GPL-3.0)](https://github.com/1xiaocainiao/Bob).
- Screenshot capture is based on [Capture-Screen-For-Multi-Screens-On-Mac](https://github.com/isee15/Capture-Screen-For-Multi-Screens-On-Mac)
  by [isee15](https://github.com/isee15).
- Mouse selection was inspired by [PopClip](https://pilotmoon.com/popclip/).
- Manga web translation finds text with [Comic Text Detector](https://github.com/dmMaze/comic-text-detector) (GPL-3.0) and
  balloons with BubblePop (Apache-2.0); both models ship with the app, with their notices in
  [`Easydict/Swift/Feature/MangaDex/`](./Easydict/Swift/Feature/MangaDex).
- The Mac app downloads its local OCR models in the app rather than bundling them (the iOS package includes the same models): general mode uses [PaddleOCR PP-OCRv5](https://github.com/PaddlePaddle/PaddleOCR)
  (Apache-2.0), manga mode uses manga-ocr-charspot-small (**CC BY-NC-SA 4.0, non-commercial use only**). Inference runs on
  [ONNX Runtime](https://github.com/microsoft/onnxruntime) (MIT); see [`ThirdPartyLicenses/onnxruntime`](./ThirdPartyLicenses/onnxruntime).
- Other third-party licenses are listed in the app under About → Acknowledgements.

Names and icons of the translation services belong to their respective owners.
