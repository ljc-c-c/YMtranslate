<div align="center">
  <h3>YMtranslate</h3>
  <p>A simple dictionary and translation app for macOS, modified from <a href="https://github.com/tisfeng/Easydict">Easydict</a></p>
  <p>English &nbsp;|&nbsp; <a href="./README_ZH.md">中文</a></p>
</div>

## About

YMtranslate is a modified version of [tisfeng/Easydict](https://github.com/tisfeng/Easydict). It keeps
Easydict's word lookup, input translation, selection translation and OCR screenshot translation, queries
several dictionary, translation and AI services at once, and adds the changes below.

## What's different from Easydict

- **Redesigned interface**: the settings and translation windows follow the style of Apple's own apps,
  with system materials, SF Symbols and lightly animated pop-up menus.
- **Plugins**: installs Bob-format translation, OCR and speech plugins (`.bobplugin`).
- **Local OCR models**: downloadable offline OCR models (including manga text) and an OCR history.
- **Service management**: every service can be renamed; custom TTS and editable scene prompts.
- **Privacy**: no crash reporting, usage analytics or auto-update; the app makes no network
  connections while idle.
- **Performance**: smoother settings navigation, memory released when windows close, fewer threads.

## Features

- Automatic language detection; input, mouse-selection and shortcut-selection translation
- OCR screenshot translation and silent screenshot OCR
- Apple Dictionary, Apple Translation and MDict dictionaries
- OpenAI-compatible services, Gemini, Claude, DeepSeek, Ollama, DeepL, Google, Bing, Youdao and more
- Several text-to-speech services

## Installation

Download a build from the Releases page of this repository, or build from source as below. The app
supports macOS 13.0 or later; published builds are Apple Silicon only.

## Building from source

Requires Xcode 26 or later. CocoaPods dependencies are checked in under `Pods/`; Swift packages are
fetched on the first build.

```bash
bash scripts/build-ymtranslate.sh              # build, package, sign and install to /Applications
bash scripts/build-ymtranslate.sh --no-install # build and package only; prints the app path
```

Local OCR models need ONNX Runtime 1.32.0: download `Microsoft.ML.OnnxRuntime` 1.32.0 from NuGet and
unzip it to `vendor/onnxruntime-1.32.0` in the repository root (git-ignored), or point `ORT_DIR` at it.
Without it the app still builds, but local OCR models are unavailable.

The script signs with the first valid Apple Development certificate in your keychain and falls back to
ad-hoc signing. To sign with your own team in Xcode, create an untracked `Easydict.local.xcconfig`
containing `DEVELOPMENT_TEAM = <your team ID>`.

## Documentation

The guides in [`docs/user-docs`](./docs/user-docs/en/GUIDE.md) come from Easydict and mostly still apply;
"Easydict" there means this app. The URL scheme is now `ymtranslate://`.

## License and acknowledgements

YMtranslate is modified from [Easydict](https://github.com/tisfeng/Easydict) (© 2023-2025 tisfeng) and, like
the original, is released under the [GPL-3.0](./LICENSE) license, without any warranty. You may use, modify
and distribute it, provided you keep the license and copyright notices and publish your modified source
under the same license.

- [Easydict](https://github.com/tisfeng/Easydict): the project this one is based on.
- Easydict was inspired by [saladict](https://github.com/crimx/ext-saladict) and [Bob](https://github.com/ripperhe/Bob),
  and its first version was built on [Bob (GPL-3.0)](https://github.com/1xiaocainiao/Bob).
- Screenshot capture is based on [Capture-Screen-For-Multi-Screens-On-Mac](https://github.com/isee15/Capture-Screen-For-Multi-Screens-On-Mac)
  by [isee15](https://github.com/isee15).
- Mouse selection was inspired by [PopClip](https://pilotmoon.com/popclip/).
- Third-party licenses are listed in the app under About → Acknowledgements; the ONNX Runtime license is in
  [`ThirdPartyLicenses/onnxruntime`](./ThirdPartyLicenses/onnxruntime).

Names and icons of the translation services belong to their respective owners.
