## 2026-12-03 | 任务：重新设计设置窗口并更换应用图标

**Links:** 无

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-sonnet-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3`

### 用户请求

在不改变功能的前提下重新设计设置界面（排版、动画与反馈、各功能图标、快捷键页），注意性能与内存；
应用图标换成用户提供的猫咪翻译图标；随后要求把语言菜单里的国旗换成其他图标。

### 变更

- 新增 `View/SettingView/Design/`：配色与动效、双色调矢量图标、反馈提示、卡片与行组件、
  带拼音搜索的侧栏、语言字块图标。
- 设置页按功能重排；快捷键页分为划词翻译、截图识别、应用内三组，录制框改为键帽样式
  （子类化 KeyHolder 的 `RecordView`，录制与冲突校验逻辑不变）。
- 应用图标改用 `AppIcon-YM`；关于页与划词弹出按钮的位图按实际显示尺寸重新生成。
- 新增 68 个 7 语言文案键值；移除被替换的两个快捷键分区视图。

### 设计意图

只替换设置窗口的呈现层，沿用原有 `Defaults` 键、通知、确认弹窗和服务列表逻辑。
动画均为一次性触发，空闲时不运行。查询窗口的语言选择器仍使用原有国旗。

### 验证

- Debug 与 Release 构建通过（`build-ymtranslate.sh` 的编译参数，未安装）。
- 手动检查：在临时测试副本中逐页渲染截图，覆盖开关提示、快捷键录制与冲突弹窗、分组切换、
  拼音搜索跳转、深色模式；空闲 CPU 为 0%。
- 分组切换时曾因 `matchedGeometryEffect` 触发 AppKit 约束循环异常而崩溃，移除后按相同步骤
  连续切换不再复现。
- 未运行单元测试；VoiceOver、非中文界面排版、服务详情配置页和 Anki 设置弹窗未逐项实测。

### 受影响文件

- `Easydict/Swift/View/SettingView/`
- `Easydict/Swift/Feature/Shortcut/`
- `Easydict/Swift/View/AdvancedTabItemView.swift`
- `Easydict/App/Assets.xcassets/`
- `Easydict/App/Localizable.xcstrings`
- `Easydict.xcodeproj/project.pbxproj`

### 后续事项

- 查询窗口语言选择器如需同样使用语言字块，需另行改动。
