<div align="center">
  <img src="./docs/images/icon.png" width="128" alt="YMtranslate">
  <h1>YMtranslate</h1>
  <p>A simple dictionary and translation app for macOS, Windows and iOS, with offline OCR models</p>
  <p>
    <a href="https://github.com/ljc-c-c/YMtranslate/releases"><img src="https://img.shields.io/github/v/release/ljc-c-c/YMtranslate?label=download" alt="Release"></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="GPL-3.0"></a>
    <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13+">
    <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-555" alt="Apple Silicon">
    <img src="https://img.shields.io/badge/Windows-10%2F11-0078D4?logo=windows" alt="Windows 10/11">
    <img src="https://img.shields.io/badge/iOS-17%2B-black?logo=apple" alt="iOS 17+">
  </p>
  <p><a href="#下载">下载</a> &nbsp;|&nbsp; <a href="#mac-版功能演示">功能演示</a> &nbsp;|&nbsp; <a href="./README_ZH.md">中文说明</a></p>
</div>

<p align="center">
  <img src="./docs/images/translate-light.png" width="380" alt="Translation window (light)">
  &nbsp;
  <img src="./docs/images/translate-dark.png" width="380" alt="Translation window (dark)">
</p>

## 下载

在 [Releases](https://github.com/ljc-c-c/YMtranslate/releases) 下载最新版本：

| 平台 | 文件 | 说明 |
| :--- | :--- | :--- |
| macOS 13+（Apple Silicon） | `YMtranslate-x.y.z.dmg` | 未经公证，首次打开在 **系统设置 → 隐私与安全性** 点 **仍要打开** |
| Windows 10/11 | `YMtranslate-x.y.z-x64.exe` / `-arm64.exe` | Intel/AMD 选 x64，骁龙等 Arm 设备选 arm64；也有免安装的 `.zip` |
| iPhone / iPad（iOS 17+） | `YMtranslate-iOS-x.y.z-unsigned.ipa` | 未签名，需要自己签名安装（如全能签、轻松签、Sideloadly、AltStore） |

Mac 与 Windows 版会自动检查更新（可在 **设置 → 关于** 关闭）。

iOS 用全能签 / 轻松签的话，可以订阅软件源，有新版会在源里显示更新：在 **App Store → 软件源 → +** 里添加

```
https://raw.githubusercontent.com/ljc-c-c/YMtranslate/dev/iOS/source.json
```

国内访问不稳定时可换成 `https://cdn.jsdelivr.net/gh/ljc-c-c/YMtranslate@dev/iOS/source.json`（有几个小时的缓存）。

漫画网页翻译支持 Chrome 和 Edge，设置步骤见应用内 **设置 → 漫画翻译 → 使用教程**。源码：Mac 在仓库根目录，Windows 在 [`windows/`](./windows)，iOS 在 [`iOS/`](./iOS)；更多构建说明见 [中文说明](./README_ZH.md)。

## Mac 版功能演示

输入文字、选中一段文本或框选屏幕区域，都可以用 YMtranslate 翻译。在 Chrome 或 Edge 里阅读漫画时，还可以直接在原页面看气泡译文。

## 日漫识别与翻译

| 翻译前 | 翻译后 |
| :---: | :---: |
| ![日文原版漫画页面](./功能演示/日漫翻译前.png) | ![同一漫画页面的中文气泡译文](./功能演示/日漫翻译后.png) |

本地日漫 OCR 针对日文漫画对白做了适配，支持竖排文字。翻译网页漫画时，YMtranslate 会定位对白区域、识别文字，再把译文按气泡形状排回原处。遇到漏掉的对白，可以手动框选补翻，也可以调整单个气泡的识别框后重译。

### 实际翻译速度

动图保留了原录屏的播放时长，展示从扫描气泡到译文陆续出现的过程。实际耗时随页面内容和所选翻译服务变化。

![实际录屏中的气泡检测和译文显示过程](./功能演示/实际翻译速度.gif)

[查看原始 MP4](./功能演示/实际翻译速度.mp4)

### 漫画翻译设置

打开 **设置 → 漫画翻译**，可以选择 OCR、翻译服务和提示词，也可以设置并行模型、同时翻译数量和预翻译页数。开启自动显示并添加常用漫画网站的域名后，工具栏会出现在支持的阅读页上。首次使用时，在 Chrome 或 Edge 的 **查看 → 开发者** 菜单中开启 **允许 Apple 事件中的 JavaScript**。

![漫画 OCR、并行模型、预翻译和网站域名设置](./功能演示/漫画翻译功能.png)

## 自定义 API、OCR 与 TTS

### 自定义翻译 API

在 **设置 → 服务 → 文本翻译** 中添加 OpenAI 兼容服务，填写 API 地址、模型 ID，以及服务所需的 API Key。侧悬浮窗口、迷你窗口和主窗口可以分别选择服务，也可以按用途设置翻译模式和提示词。

![翻译服务、模型选择和提示词设置](./功能演示/可自定义api.png)

### 自定义 OCR

在 **设置 → 服务 → 文本识别** 中，可以切换 Apple OCR、本地通用 OCR 和本地日漫 OCR。也可以添加支持图片输入的 OpenAI 兼容视觉模型，用于截图和剪贴板图片的文字识别。

![本地 OCR 模型与自定义视觉模型设置](./功能演示/可自定义api%20ocr.png)

### 自定义 TTS

在 **设置 → 服务 → 语音合成** 中，可以选择内置朗读服务，也可以添加兼容 OpenAI `/v1/audio/speech` 的接口，指定朗读用的模型和音色。

![内置语音合成服务及自定义 TTS 入口](./功能演示/可自定义tts模型.png)

## 截图翻译与 OCR 复制

### 截图翻译

按默认快捷键 `⌥ S` 后框选屏幕区域，YMtranslate 会识别截图中的文字，并在翻译窗口显示原文与译文。

![框选屏幕区域并打开截图翻译结果](./功能演示/ocr翻译.gif)

### OCR 复制

按默认快捷键 `⌥ ⇧ S` 后框选文字，静默 OCR 会将识别结果复制到剪贴板，可以直接粘贴到文档或输入框。

![框选屏幕文字并将识别结果粘贴到编辑器](./功能演示/ocr复制.gif)

## OCR 历史记录

可以按关键词搜索识别记录，或按来源筛选。打开一条记录可以查看原图预览、识别文本、来源应用和识别时间，也可以复制文字或重新翻译。

![OCR 历史记录的搜索、原图预览和重新翻译操作](./功能演示/ocr历史记录.png)

## 主题

在 **设置 → 通用 → 主题风格** 中，可以切换 **经典原生** 和 **漫画墨绘**。主题同步应用到设置、查询窗口和漫画工具栏，也可以独立选择跟随系统、浅色或深色外观。

| 经典原生 | 漫画墨绘 |
| :---: | :---: |
| ![经典原生主题](./功能演示/主题1.png) | ![漫画墨绘主题](./功能演示/主题2.png) |

## 致谢

YMtranslate 基于 [Easydict](https://github.com/tisfeng/Easydict) 开发。感谢 Easydict 的作者和贡献者。

## 社区友链

[LINUX DO](https://linux.do/)
