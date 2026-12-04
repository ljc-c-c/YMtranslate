## 2026-12-04 | 任务：修复项目缺陷并降低运行内存

**Links:** [执行计划](../../exec-plans/completed/2026-12/2026-12-04-project-bug-and-memory-audit.md)

### 执行上下文

- **Agent Name:** `Codex`
- **Model:** `GPT-6`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

分工审查项目，逐项修复确认的缺陷，并测量和减少可避免的运行内存开销。

### 变更

- Bob 插件译文只在当前查询代数写入共享结果。运行超时对插件发出取消信号并终止已绑定信号的请求。
- 本地 OCR 下载在校验返回后重新检查取消，旧任务的进度回调也不能覆盖重试状态。系统或本地运行库不满足要求时停用本地模型及下载，已选的模型回退到 Apple OCR。
- 查询语言菜单按当前屏幕的可用高度布局，短屏仍可滚动。外部 URL 查询用本次操作选择位置。语言按钮按需建立菜单项。
- 语音播放器释放默认服务的循环引用，按完整服务标识缓存。停止播放或开始新请求后，旧的异步回调不再启动音频。
- HTTP 服务按最新偏好串行启停，释放已停止的实例。
- 区域截图复制到选区大小的独立位图。本地 OCR 仅强持有最近使用的引擎，通用模型直接读取输出概率。禁用、移除或重新导入词典时清除 MDict 缓存及旧载入任务。
- 结果折叠测试按实际表头高度断言，覆盖当前查询窗口布局。

### 设计意图

正在识别的请求保留自己的 ONNX 引擎。模型切换只改变后续请求复用的对象。字典停用或更改时，晚到的载入结果通过任务标识作废。截图优先用原色彩空间与像素格式复制，并保留原裁剪作为兼容回退。

### 验证

- 当前安装版主进程单次 `footprint` 采样约 72 MiB，记录时应用状态未作为对照条件控制。
- 5K Display P3 合成图的裁剪像素逐一对比相同。选区存活期间持有的像素存储由 58,982,400 B 降至 210,144 B。
- 使用真实通用和漫画模型按同顺序识别合成图片，两种策略的输出逐字一致。独立 OCR 进程切换完成后的物理内存约少 96–103 MiB。宽行解码另省约 28 MiB 的临时概率数组。
- JavaScriptCore 的离线探针验证了超时和主动取消分别通知插件、终止在途请求，正常成功维持原行为。
- 真实 MDict 样本验证了停用时释放词典、重新启用后并发查询复用一个读取器。五个 AppKit 几何探针验证了弹出菜单在可用屏幕范围内布局。
- HTTP 状态机离线验证覆盖启动中关闭、关闭中重启、启动失败后的资源释放与偏好复位。
- ONNX 桥接离线验证覆盖运行库存在、缺失和路径为目录的情况。预检未载入 ONNX，首次创建真实模型会话时才载入。
- Apple Silicon Debug 构建及 9 组 71 项定向测试通过。使用打包脚本相同的 YMtranslate 图标覆盖，并临时排除使用较新 `Test.cancel` 的 `CombinedOCRTranslationTests.swift` 与 `CodexFormulaImageTests.swift`。构建和测试参数未写入工程。
- 本次 Debug 界面中的 Apple OCR 保持可选，缺少 ONNX 运行库时本地模型下载按钮停用。测试实例已退出。
- `git diff --check` 和变更 Swift 文件的 SwiftFormat lint 通过。
- `bash -n` 验证打包脚本，`node --check` 验证示例插件。

### 受影响文件

- `Easydict/Swift/Feature/Plugin/BobPluginService.swift`、`Easydict/Swift/Feature/Plugin/BobPluginRuntime.swift`
- `Easydict/Swift/Feature/LocalOCR/` 下的引擎、模型存储和服务
- `Easydict/objc/Service/LocalOCR/EZOnnxSession.h`、`Easydict/objc/Service/LocalOCR/EZOnnxSession.m`、`Easydict/Swift/View/SettingView/Tabs/TabView/OCRServicePage.swift`
- `Easydict/Swift/Feature/Screenshot/Screenshot/NSScreen+Extention.swift`
- `Easydict/Swift/Service/Dictionary/MDict/MDictManager.swift`
- `Easydict/Swift/View/PopupMenu.swift`、`Easydict/objc/ViewController/View/CustomButton/LanguageButton/` 下的两个语言按钮及 `Easydict/objc/ViewController/Window/WindowManager/EZWindowManager.m`
- `Easydict/objc/Service/AudioPlayer/EZAudioPlayer.m`
- `Easydict/Swift/Feature/HTTPServer/Vapor/VaporServer.swift`、`Easydict/Swift/Feature/Configuration/MyConfiguration.swift`
- `EasydictTests/Feature/Query/ReverseTranslationTests.swift`

### 后续事项

- 为隐藏查询窗口的字典 WebView 释放工作准备关闭、恢复和重渲染对照，以核对保留上次结果的行为。
- 整应用同场景内存、实际短屏菜单或 URL 查询交互、外部服务和 macOS 13 未实测。安装版仍是审查前的版本。
