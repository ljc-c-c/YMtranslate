## 2026-12-04 | 任务：按苹果系统应用风格重新设计翻译窗口

**Links:** None

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

重新设计翻译界面，参考 iOS 27 液态玻璃但以苹果系统自带应用的简约风格为准，不要渐变和装饰性效果，注意性能；保留动画并为以后新增按钮留出位置。过程中补充：输入框下的识别按钮要有按钮外观、语言栏留白过多、弹出菜单不用系统样式并加动画、模型名去掉中转站的 `/` 前缀，以及服务无法重命名。

### 变更

- 新增 `EZGlassStyle`：卡片为“系统设置”式分组框（淡底色、发丝边框、圆角 10），语言栏为透明平铺行；图标按钮用 SF Symbols、次要文字色和小圆角悬停底；识别语言、OCR 模式、模型名为带浅底的菜单按钮并以 ▾ 结尾。
- 输入框与结果卡底部的按钮改为 `NSStackView` 工具栏，新增按钮只需加入栈，隐藏按钮自动收起。
- 标题栏钉子、快捷操作、谷歌/苹果词典/欧路词典快捷链接改为单色 SF Symbols，去掉彩色应用图标。
- 新增 `PopupMenu`（`EZPopupMenu`）：替换识别模式、识别语言、源/目标语言和模型选择的系统菜单；从按钮处放大淡入，选中项闪烁后收起，支持滚动、方向键、回车和 Esc，减少动态效果时仅淡入淡出。
- 模型名只显示最后一个 `/` 之后的部分，完整名称保留在悬停提示和模型菜单中。
- 所有服务可在设置的服务详情顶部改名（铅笔或双击，空名恢复默认），自定义 OpenAI 与原名称字段同步；服务列表、结果卡标题统一使用 `displayName`。
- 修复：服务表单在每次输入后被重建导致失去焦点（因此无法改名）；SF Symbol 的对齐边距让按钮高于约束；深色模式切换时部分图标与文字颜色停留在浅色；`setAnimatedHidden:NO` 无法重新显示已隐藏视图。
- 结果内容、输入框与词典网页背景改为透明；语言栏行高 35 → 28。

### 设计意图

只用静态 Core Animation 图层和系统材质，不为每张卡片增加模糊视图，空闲时没有任何动画；颜色以系统动态色为主，强调色只用于钉住和播放状态，避免装饰性的渐变、描边和发光。

### 验证

- Release 构建与打包通过；用临时注入的截图钩子在独立 bundle ID 的副本中截取浅色、深色翻译窗口和识别语言菜单（钩子已移除）。
- 翻译窗口打开时空闲 CPU 0.0%，无 Core Animation 提交，内存约 66 MB。
- 预览版交由用户试用。改名、识别模式/源目标语言/模型菜单的点击与键盘交互未由 Agent 在界面上实测。
- `git diff --check` 通过。

### 受影响文件

- `Easydict/objc/ViewController/View/CommonView/EZGlassStyle.{h,m}`、`Easydict/Swift/View/PopupMenu.swift`（新增）
- `Easydict/objc/ViewController/View/{QueryView,ResultView,WordResultView,TextView,Titlebar,EZLabel,LoadingAnimationView,CustomButton}/**`
- `Easydict/objc/ViewController/Cell/EZSelectLanguageCell.m`、`Easydict/objc/ViewController/Window/BaseQueryWindow/EZBaseQueryViewController.m`
- `Easydict/Swift/Service/Model/{QueryService,QueryServiceFactory}.swift`、`Easydict/Swift/View/SettingView/Tabs/TabView/ServiceTab.swift`
- `Easydict/Swift/Feature/Markdown/{MarkdownLabel,MarkdownToggleButton}.swift`、词典 HTML 渲染器
- `Easydict/App/{EZConst.h,PrefixHeader.pch,Easydict-Bridging-Header.h,Localizable.xcstrings}`、`Easydict.xcodeproj/project.pbxproj`

### 后续事项

- 标题栏快捷操作菜单仍为系统菜单。
- 新版本尚未安装到 `/Applications`，当前为预览版。
