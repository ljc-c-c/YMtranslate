<div align="center">
  <img src="./docs/images/icon.png" width="128" alt="YMtranslate">
  <h1>YMtranslate</h1>
  <p>简洁好用的 macOS 词典与翻译工具，支持离线 OCR 模型</p>
  <p>
    <a href="https://github.com/ljc-c-c/YMtranslate/releases"><img src="https://img.shields.io/github/v/release/ljc-c-c/YMtranslate?label=%E4%B8%8B%E8%BD%BD" alt="Release"></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="GPL-3.0"></a>
    <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13+">
    <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-555" alt="Apple Silicon">
  </p>
  <p><a href="./README.md">English</a> &nbsp;|&nbsp; 中文</p>
</div>

<p align="center">
  <img src="./docs/images/translate-light.png" width="380" alt="翻译窗口（浅色）">
  &nbsp;
  <img src="./docs/images/translate-dark.png" width="380" alt="翻译窗口（深色）">
</p>

YMtranslate 基于 [Easydict](https://github.com/tisfeng/Easydict) 修改。选中文字、按快捷键或截图，就能同时看到多个词典、
翻译和 AI 服务的结果，比如上图里的哔哩哔哩翻译（Index-Translate）和有道词典。

在 [Mac 版功能演示](./功能演示/README.md) 查看日漫翻译前后对照、OCR 工作流和界面截图。

社区友链：[LINUX DO](https://linux.do/)。

## ✨ 亮点

### 离线 OCR 模型：比系统 OCR 认得更准

除了系统自带的 Apple OCR，YMtranslate 可以在设置里一键下载本地 OCR 模型，完全离线运行，截图不会上传：

- **漫画模式**：专门识别日文漫画对白，支持竖排文字。系统 OCR 对竖排日文和漫画气泡常常识别错乱，漫画模式能把整句对白准确读出来，适合看生肉漫画时截图翻译。
- **通用模式**：基于 PaddleOCR PP-OCRv5，支持中、日、英等多种文字，复杂背景和小字号下的识别效果比系统 OCR 更稳定。

在翻译窗口底部点 **识别：漫画 ▾**，可以随时在 系统 / 漫画 / 通用 三种模式之间切换。

<p align="center">
  <img src="./docs/images/settings-ocr.png" width="760" alt="本地 OCR 模型">
</p>
<p align="center">
  <img src="./docs/images/ocr-modes.png" width="160" alt="OCR 模式切换">
</p>

### 更多

- **苹果风格的新界面**：设置窗口和翻译窗口重新设计，使用系统材质和 SF Symbols，弹出菜单带轻量动画。
- **哔哩哔哩翻译预设**：内置 B 站 Index-Translate 模型，免 Key 可用，也支持截图里的文字翻译。
- **插件**：兼容 Bob 格式的翻译、OCR 和语音插件（`.bobplugin`）。
- **服务管理**：所有服务都能改名；支持自定义 TTS、可编辑的场景提示词，结果栏可快速切换模型。
- **隐私**：没有崩溃上报、使用统计和自动更新，后台空闲时不联网。
- **更省资源**：设置窗口切换流畅，关闭后释放内存，常驻线程更少。

<p align="center">
  <img src="./docs/images/settings-general.png" width="760" alt="设置窗口">
</p>

## 📦 下载安装

1. 在 [Releases](https://github.com/ljc-c-c/YMtranslate/releases) 下载最新的 `YMtranslate-x.y.z.dmg`，打开后把 YMtranslate 拖进“应用程序”。
2. 应用没有经过苹果公证，第一次打开时如果提示“无法验证开发者”，到 **系统设置 → 隐私与安全性** 点 **仍要打开**，或在终端运行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/YMtranslate.app
   ```
3. 按提示在 **系统设置 → 隐私与安全性** 中授予“辅助功能”（划词）和“屏幕录制”（截图 OCR）权限。

支持 macOS 13.0 及以上，安装包仅包含 Apple Silicon（M 系列芯片）版本。

## ⌨️ 使用方式

| 方式 | 默认快捷键 | 说明 |
| --- | --- | --- |
| 输入翻译 | `⌥ A` | 打开窗口输入文字后回车翻译 |
| 划词翻译 | `⌥ D` | 选中文字后按快捷键，或鼠标悬停查询图标 |
| 截图翻译 | `⌥ S` | 框选屏幕区域，识别文字后翻译 |
| 静默截图 OCR | `⌥ ⇧ S` | 框选区域，识别结果直接复制到剪贴板 |

## 🛠 从源码构建

需要 Xcode 26 或更高版本。CocoaPods 依赖已包含在 `Pods/` 中，Swift 包会在首次构建时自动下载。

```bash
bash scripts/build-ymtranslate.sh              # 构建、打包、签名并安装到 /Applications
bash scripts/build-ymtranslate.sh --no-install # 只构建和打包，输出产物路径
```

本地 OCR 模型需要 ONNX Runtime 1.32.0：从 NuGet 下载 `Microsoft.ML.OnnxRuntime` 1.32.0，解压到仓库根目录的
`vendor/onnxruntime-1.32.0`（已被 git 忽略），或用环境变量 `ORT_DIR` 指定位置。没有它也能构建，只是本地 OCR 模型不可用。

脚本默认使用钥匙串里第一个有效的 Apple Development 证书签名，找不到时使用临时签名。在 Xcode 中用自己的开发团队签名时，
可新建不受版本控制的 `Easydict.local.xcconfig`，写入 `DEVELOPMENT_TEAM = 你的团队 ID`。

更多使用说明见 [`docs/user-docs`](./docs/user-docs/zh/GUIDE.md)，这些文档来自 Easydict，其中的“Easydict”即本应用，
URL Scheme 已改为 `ymtranslate://`。

## 📄 许可证与致谢

YMtranslate 基于 [Easydict](https://github.com/tisfeng/Easydict)（© 2023-2025 tisfeng）修改，与原项目一样按 [GPL-3.0](./LICENSE)
协议发布，不提供任何担保。你可以自由使用、修改和分发，但必须保留许可证和版权声明，并以相同协议公开修改后的源代码。

- [Easydict](https://github.com/tisfeng/Easydict)：本项目的原项目。
- Easydict 的灵感来自 [saladict](https://github.com/crimx/ext-saladict) 和 [Bob](https://github.com/ripperhe/Bob)，
  初始版本基于 [Bob (GPL-3.0)](https://github.com/1xiaocainiao/Bob) 开发。
- 截图功能基于 [isee15](https://github.com/isee15) 的
  [Capture-Screen-For-Multi-Screens-On-Mac](https://github.com/isee15/Capture-Screen-For-Multi-Screens-On-Mac)。
- 鼠标划词功能参考了 [PopClip](https://pilotmoon.com/popclip/)。
- 本地 OCR 模型由用户在应用内下载，不随应用分发：通用模式为 [PaddleOCR PP-OCRv5](https://github.com/PaddlePaddle/PaddleOCR)（Apache-2.0），
  漫画模式为 manga-ocr-charspot-small（**CC BY-NC-SA 4.0，仅限非商业用途**）。推理使用 [ONNX Runtime](https://github.com/microsoft/onnxruntime)（MIT），
  许可证见 [`ThirdPartyLicenses/onnxruntime`](./ThirdPartyLicenses/onnxruntime)。
- 其他第三方组件的许可证见应用内“关于 → 致谢”。

各翻译服务的名称和图标归其所有者所有。
