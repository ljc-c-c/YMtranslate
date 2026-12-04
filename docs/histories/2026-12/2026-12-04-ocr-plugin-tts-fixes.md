## 2026-12-04 | 任务：修复 OCR、插件和语音回归

**Links:** [执行计划](../../exec-plans/completed/2026-12/2026-12-04-ocr-plugin-tts-fixes.md)

### 执行上下文

- **Agent Name:** `Codex`
- **Model:** `GPT-6`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

先修复并验证 OCR 隐私和自动查询两个 P1，再修复其余三个问题和 Option+C 静默截图时的光标跳动。

### 变更

- OCR 历史同时遵守任务开始时和写入时的本地自动保存设置。切换引擎仅在发起切换的窗口重新识别现有截图，并遵守自动查询设置。
- 插件安装先验证类别入口，再替换已安装版本。热更新与选项保存会淘汰早先初始化的实例和语言缓存。插件请求取消后停止等待，排队中的已取消请求跳过 JavaScript。
- 自定义语音试听始终调用所选服务。常规播放使用按配置和凭据区分的缓存。
- 截图直接裁剪选区背后的显示快照，移除收尾时等待界面刷新的延迟。静默 OCR 成功提示保留前台应用的键盘焦点和鼠标交互。

### 设计意图

- 保留手动重试以及已有 OCR 历史。让切换服务和主动重试各自遵守原有的用户意图。
- 插件检查使用暂存目录，拒绝更新时可继续使用原版本。
- 选区图像与屏幕上展示的快照一致，同时避免在还原系统指针前擦除绘制的十字光标。

### 验证

- 先运行 OCR 路由、OCR 进度和查询取消，共 16 项通过。
- 最终 Debug 构建和六个定向测试套件共 43 项通过。Xcode 26.3 的命令行构建参数暂时排除了两份使用 `Test.cancel` 的测试文件。
- 临时验证覆盖 OCR 文本及缩略图在保存开关两种状态下的行为、插件拒绝无效更新与成功更新、提前及运行中取消、语音凭据变更与试听请求、Retina 裁剪和选区边界。
- 子代理复现并验证了插件热更新、保存选项与后台初始化交错的情况，以及旧语言查询无法污染新版本缓存。
- 在本次 Debug 实例核对了隐私和 OCR 自动查询入口，并退出该实例。自动化快捷键未进入截图选区，因此没有实测光标连续性。

### 受影响文件

- `Easydict/Swift/Feature/OCR/OCRHistoryStore.swift`
- `Easydict/Swift/Service/Apple/AppleOCREngine/AppleOCREngine.swift`
- `Easydict/Swift/Feature/LocalOCR/LocalOCRModelStore.swift`
- `Easydict/objc/ViewController/View/QueryView/EZQueryView.m`
- `Easydict/objc/ViewController/Window/BaseQueryWindow/EZBaseQueryViewController.m`
- `Easydict/Swift/Feature/Plugin/`
- `Easydict/Swift/Service/CustomOpenAI/CustomTTSService.swift`
- `Easydict/Swift/View/SettingView/Tabs/TabView/TTSServicePage.swift`
- `Easydict/Swift/Feature/Screenshot/Screenshot/`
- `Easydict/objc/Libraries/CoolToast/`
- `Easydict/App/Localizable.xcstrings`

### 后续事项

- 在用户的快捷键、显示器和屏幕录制权限配置下核对光标动画。
