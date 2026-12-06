<div align="center">
  <img src="./docs/images/icon.png" width="128" alt="YMtranslate">
  <h1>YMtranslate</h1>
  <p>A simple dictionary and translation app for macOS, with offline OCR models</p>
  <p>
    <a href="https://github.com/ljc-c-c/YMtranslate/releases"><img src="https://img.shields.io/github/v/release/ljc-c-c/YMtranslate?label=download" alt="Release"></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="GPL-3.0"></a>
    <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13+">
    <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-555" alt="Apple Silicon">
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

See the [macOS feature demos](./功能演示/README.md) for screenshots and recordings.

Community link · [LINUX DO](https://linux.do/).

## ✨ Highlights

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
- Local OCR models are downloaded in the app, not bundled: general mode uses [PaddleOCR PP-OCRv5](https://github.com/PaddlePaddle/PaddleOCR)
  (Apache-2.0), manga mode uses manga-ocr-charspot-small (**CC BY-NC-SA 4.0, non-commercial use only**). Inference runs on
  [ONNX Runtime](https://github.com/microsoft/onnxruntime) (MIT); see [`ThirdPartyLicenses/onnxruntime`](./ThirdPartyLicenses/onnxruntime).
- Other third-party licenses are listed in the app under About → Acknowledgements.

Names and icons of the translation services belong to their respective owners.
