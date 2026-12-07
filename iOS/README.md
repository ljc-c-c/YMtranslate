# YMtranslate for iPhone

在 iPhone 上看 MangaDex（以及其他漫画网站）时自动翻译漫画，和 YMtranslate for Mac 用的是同一套流程：

- **定位文字**：Comic Text Detector + BubblePop（ONNX，手机本地运行，CoreML 加速）
- **OCR**：本地 PP-OCRv5「通用」/ manga-ocr「日漫」/ Apple OCR，和 Mac 端同样的模型文件
- **翻译**：OpenAI 兼容接口（默认哔哩哔哩翻译，不需要 Key；也可以加自定义 API），漫画提示词、按页分组请求、最多 20 路并发
- **阅读器**：直接复用 Mac 端注入网页的 `MangaDexReader.js`，翻页自动翻译、预翻译、补框、重新翻译气泡都一样

界面按 MangaDex「添加到主屏幕」的样子做：网页全屏，没有固定的浏览器栏；顶部灵动岛那一条自动取网页顶部的颜色，状态栏文字随之变深或变浅，阅读页隐藏状态栏。

- **浏览器栏**像 Safari：往回（向上）滑、或长按页面时，从底部弹出一个毛玻璃胶囊（后退、前进、地址/搜索、翻译、⋯ 菜单），几秒不动或继续往下看就自动收起。地址栏里输入的不是网址时直接搜 MangaDex。
- **翻译栏**平时是右下角的小胶囊（进度和恢复原文），点开是毛玻璃卡片，5 秒不操作或滚动页面自动收回；iPad 上是居中的卡片。按钮、菜单、提示条都换成了 iOS 风格并带弹性动画，支持深色模式。
- Cookie 和网站数据会保存，会话 Cookie（比如 MangaDex 的人机验证）也会延长保存 30 天。

这些只在 `Resources/MangaReaderMobile.js/.css` 和 `Sources/App/` 里，和 Mac 共用的阅读器脚本没有改。

## 编译

```bash
brew install xcodegen      # 只需一次
xcodegen generate          # 生成 YMtranslate.xcodeproj
open YMtranslate.xcodeproj
```

在 Xcode 里选中 YMtranslate target → Signing & Capabilities → Team 选你的 Apple ID（Personal Team），连上 iPhone 后点运行。用免费 Apple ID 签名的 App 7 天后需要重新安装一次。

## 导出 IPA

```bash
scripts/build-ipa.sh       # 生成 ../YMtranslate-iOS-unsigned.ipa（未签名）
```

未签名的 IPA 需要用 Apple ID 签名后才能装到手机上（例如爱思助手、Sideloadly、AltStore）。

## 和 Mac 端同步

Mac 端改了阅读器脚本或检测代码后运行：

```bash
scripts/sync-from-mac.sh
```

## 许可

本项目改自 Easydict（GPL-3.0），见 `LICENSE`。各模型的许可见 App 内「设置 → 开源许可」。其中 manga-ocr-charspot-small 为 CC BY-NC-SA 4.0，仅限非商业用途。
