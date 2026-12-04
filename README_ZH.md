<div align="center">
  <h3>YMtranslate</h3>
  <p>简洁易用的 macOS 词典与翻译工具，基于 <a href="https://github.com/tisfeng/Easydict">Easydict</a> 修改</p>
  <p><a href="./README.md">English</a> &nbsp;|&nbsp; 中文</p>
</div>

## 简介

YMtranslate 是 [tisfeng/Easydict](https://github.com/tisfeng/Easydict) 的修改版。它保留了 Easydict
的查词、输入翻译、划词翻译和 OCR 截图翻译，可以同时查询多个词典、翻译和 AI 服务，并在此基础上做了
下面这些改动。

## 与 Easydict 的主要区别

- **重新设计的界面**：设置窗口和翻译窗口按苹果系统应用的风格重做，使用系统材质和 SF Symbols，
  弹出菜单带有轻量动画。
- **插件**：支持安装 Bob 格式的翻译、OCR 和语音插件（`.bobplugin`）。
- **本地 OCR 模型**：可下载离线 OCR 模型（含漫画文字识别），并记录 OCR 历史。
- **服务管理**：所有服务都可以重命名；支持自定义 TTS、可编辑的场景提示词。
- **隐私**：去掉了崩溃上报、使用统计和自动更新，应用在后台空闲时不联网。
- **性能**：设置窗口切换更流畅，关闭窗口后释放内存，减少常驻线程。

## 功能

- 自动识别输入语言，支持输入翻译、鼠标划词、快捷键划词
- OCR 截图翻译和静默截图 OCR
- 苹果系统词典、系统翻译、MDict 词典
- OpenAI 兼容服务、Gemini、Claude、DeepSeek、Ollama、DeepL、Google、Bing、有道等服务
- 多种 TTS 语音服务

## 安装

在本仓库的 Releases 页面下载编译好的应用，或按下面的方法从源码构建。应用支持 macOS 13.0 及以上，
发布的安装包仅包含 Apple Silicon 版本。

## 从源码构建

需要 Xcode 26 或更高版本。CocoaPods 依赖已包含在 `Pods/` 中，Swift 包会在首次构建时自动下载。

```bash
bash scripts/build-ymtranslate.sh              # 构建、打包、签名并安装到 /Applications
bash scripts/build-ymtranslate.sh --no-install # 只构建和打包，输出产物路径
```

本地 OCR 模型需要 ONNX Runtime 1.32.0：从 NuGet 下载 `Microsoft.ML.OnnxRuntime` 1.32.0，
解压到仓库根目录的 `vendor/onnxruntime-1.32.0`（已被 git 忽略），或用环境变量 `ORT_DIR` 指定
位置。没有它也能构建，只是本地 OCR 模型不可用。

脚本默认使用钥匙串里第一个有效的 Apple Development 证书签名，找不到时使用临时签名。
在 Xcode 中用自己的开发团队签名时，可新建不受版本控制的 `Easydict.local.xcconfig`，
写入 `DEVELOPMENT_TEAM = 你的团队 ID`。

## 文档

[`docs/user-docs`](./docs/user-docs/zh/GUIDE.md) 中的使用指南来自 Easydict，大部分仍然适用，
其中的“Easydict”即本应用。URL Scheme 已改为 `ymtranslate://`。

## 许可证与致谢

YMtranslate 基于 [Easydict](https://github.com/tisfeng/Easydict)（© 2023-2025 tisfeng）修改，与原项目
一样按 [GPL-3.0](./LICENSE) 协议发布，不提供任何担保。你可以自由使用、修改和分发，但必须保留许可证
和版权声明，并以相同协议公开修改后的源代码。

- [Easydict](https://github.com/tisfeng/Easydict)：本项目的原项目。
- Easydict 的灵感来自 [saladict](https://github.com/crimx/ext-saladict) 和 [Bob](https://github.com/ripperhe/Bob)，
  初始版本基于 [Bob (GPL-3.0)](https://github.com/1xiaocainiao/Bob) 开发。
- 截图功能基于 [isee15](https://github.com/isee15) 的
  [Capture-Screen-For-Multi-Screens-On-Mac](https://github.com/isee15/Capture-Screen-For-Multi-Screens-On-Mac)。
- 鼠标划词功能参考了 [PopClip](https://pilotmoon.com/popclip/)。
- 第三方组件的许可证见应用内“关于 → 致谢”，ONNX Runtime 的许可证见
  [`ThirdPartyLicenses/onnxruntime`](./ThirdPartyLicenses/onnxruntime)。

各翻译服务的名称和图标归其所有者所有。
