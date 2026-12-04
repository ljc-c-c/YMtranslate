## 2026-12-04 | 任务：移除与原 Easydict 项目相关的上报、更新和链接

**Links:** None

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

删除 Sentry 崩溃上报、Firebase 统计、Sparkle 自动更新与更新源、GitHub Release 新版本检查、菜单中的版本号和反馈入口、关于页的 GitHub 与贡献者链接，并修改残留的 Easydict 名称。

### 变更

- 从工程中移除 Sentry、Firebase Analytics、Sparkle 三个 Swift Package、`GoogleService-Info.plist`、Sentry 符号上传构建阶段，以及 `AnalyticsService`、`GitHubReleaseFetcher`。
- 删除所有统计事件调用、隐私页的崩溃日志/统计开关、通用页的更新卡片、菜单栏的版本号/检查更新/反馈、主菜单的检查更新与反馈；隐私声明改为说明不收集、不联网检查更新。
- 移除 `SUFeedURL`、`SUPublicEDKey` 等 Sparkle 配置和 `EZUpdatesDisabled` 开关；打包脚本改为清理旧的统计与更新偏好。
- 关于页去掉 GitHub 与贡献者链接，保留致谢和版权声明（GPL-3.0 要求保留原版权）。
- URL Scheme 改为 `ymtranslate://`（调试版 `ymtranslated://`），修复输入框中 `writeKeyValue` 等命令只认 `easydict://` 的问题；Codex 客户端标识、Anki 标签、错误域、导出文件名等对外可见名称改为 YMtranslate；删除未使用的原版 bundle ID 检查。
- `MyConfiguration` 初始化时显式创建 `GlobalContext`，保留原先经由 Sparkle 更新器在启动时建立流式服务监听的时机。

### 设计意图

只删除会联系原作者服务或指向原项目的功能，本地崩溃日志（MMCrash）保留。截图位置、词典缓存目录、Codex 工作目录、内置密钥解密种子和苹果翻译快捷指令名等内部键名保持不变，避免丢失已有数据或破坏功能。

### 验证

- Release 构建、打包和安装通过；产物中不再包含 Sentry、Firebase、Sparkle 框架和 GoogleService 配置，`Package.resolved` 已移除相关依赖。
- 安装版启动后空闲时无网络连接，旧的统计/更新偏好已清除，AppleScript 权限说明显示 YMtranslate。
- `git diff --check` 通过。

### 受影响文件

- `Easydict.xcodeproj/project.pbxproj`、`Easydict.xcworkspace/xcshareddata/swiftpm/Package.resolved`
- `Easydict/App/EasydictApp.swift`、`Easydict/App/Info.plist`、`Easydict/App/Info-debug.plist`、`Easydict/App/Localizable.xcstrings`
- `Easydict/Swift/View/MenuItemView.swift`、`Easydict/Swift/View/MenuView/MainMenuCommand.swift`
- `Easydict/Swift/View/SettingView/**`（通用、隐私、关于、搜索、图标）
- `Easydict/Swift/Feature/Configuration/*`、`Easydict/Swift/Utility/GlobalContext.swift`、`Easydict/Swift/Utility/Constants/AppConstants.swift`
- `Easydict/objc/**`（统计调用、URL Scheme）
- 已删除：`AnalyticsService.swift`、`GitHubReleaseFetcher.swift`、`GoogleService-Info.plist`

### 后续事项

- 内置 AI（`api.izual.me`）以及小牛、彩云的内置 Key 仍使用原作者的服务或账号，本次未处理。
- 旧的 `easydict://` 链接（如 PopClip 动作）需改为 `ymtranslate://`。
