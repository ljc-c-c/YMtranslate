## 2026-12-04 | 任务：界面语言改为中英文切换，默认中文

**Links:** None

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

在设置里提供英文版界面的切换，默认使用中文。

### 变更

- 设置“通用 → 界面与显示 → 语言”只提供简体中文和 English（`LanguageState.LanguageType.selectable`）。
- 没有保存过选择时界面默认简体中文，不再跟随系统语言；保存过其他语言（如日语）时启动后改回简体中文，避免选择器显示无效选项。
- `String(localized:)` 取字符串时走的是 Foundation 的另一条查找路径，原有的界面语言重定向没有覆盖到，英文界面下 OCR 模式名、场景“默认”、内置服务名等仍显示中文；`LocalizedBundle` 现在也重定向这条路径。设置窗口标题同样改为跟随界面语言。
- 结果栏标题行在英文下服务名变长时，模型标签会收窄截断，不再与场景标签和展开按钮重叠。
- 版本号升为 1.2.0（build 71）。
- 构建脚本支持 `YM_DERIVED_DATA` 指定构建目录，便于在独立工作区验证。

### 设计意图

繁中、日语、西语等本地化来自 Easydict，没有覆盖 YMtranslate 新增的功能，只保留维护中的中英文；切换仍沿用原有的实时刷新机制（主 bundle 本地化重定向和语言变更通知）。

### 验证

- 在只包含本次改动的独立 git worktree 中构建，分别以英文和简体中文界面截取翻译窗口和设置窗口：英文界面下设置标题、OCR 模式、场景标签和内置服务名均为英文，标题行不再重叠；中文界面不变。
- `git diff --check` 通过。

### 受影响文件

- `Easydict/Swift/Feature/Localization/{I18nHelper,LanguageState,LocalizedBundle}.swift`
- `Easydict/Swift/View/SettingView/{SettingView,Tabs/TabView/GeneralTab}.swift`
- `Easydict/objc/ViewController/View/ResultView/EZResultView.m`
- `Easydict.xcodeproj/project.pbxproj`
- `scripts/build-ymtranslate.sh`

### 后续事项

- 代码中少量直接写死的中文（如百度、谷歌服务的部分错误提示）在英文界面下仍显示中文；用户自己改过名的服务保持其自定义名称。
