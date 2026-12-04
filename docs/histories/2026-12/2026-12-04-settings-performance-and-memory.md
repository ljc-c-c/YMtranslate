## 2026-12-04 | 任务：设置窗口切页卡顿、Dock 图标与内存优化

**Links:** None

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

设置侧边栏在“服务”和“插件”之间来回点击会卡；应用内存偏大；打开设置窗口时 Dock 应显示应用，关闭后再消失，并释放设置窗口占用的内存。

### 变更

- 服务页的翻译服务列表与详情改用 `HStack` + 固定宽度列表，替代每次进入都会创建 AppKit 分栏控制器的 `HSplitView`。
- 侧边栏选择在下一轮 run loop 再切换页面，避免在表格的点击回调里重建详情列。
- `SettingView` 拆成窗口外壳和 `SettingContentView`：窗口关闭时卸载全部页面并调用 `malloc_zone_pressure_relief` 归还空闲页，再次打开时重建。
- 新增 `AppActivationPolicy`（`EZAppActivationPolicy`）统一管理 Dock 图标：设置窗口或主窗口显示时为 regular，否则为 accessory；`EZWindowManager` 改为调用它。
- HTTP 服务关闭时不再创建 `VaporServer`，也不再把 SwiftNIO 安装为全局并发执行器，省掉常驻的 NIO 线程组。
- 将 1024–1648 px 的服务图标（千帆、TokenHub、Apple 词典等 8 个）缩到 128 px。

### 设计意图

卡顿来自页面创建与布局：采样显示主线程大部分时间花在 `HSplitView` 的分栏控制器创建与多次尺寸协商上。设置内容在窗口关闭后仍由 `Settings` 场景常驻，因此在外壳里按窗口可见性挂载内容；Dock 状态集中到一个策略对象，避免“隐藏主窗口”选项和设置窗口互相覆盖。

### 验证

- Release 构建与 `build-ymtranslate.sh` 打包安装通过。
- 临时注入的页面切换测试（在应用内向侧边栏发送鼠标事件，30 次，间隔 150 ms）：每次切换额外主线程耗时由 7–280 ms 降到 2–13 ms（首次进入服务页 49–72 ms）；测试代码已移除。
- 设置打开时 `lsappinfo` 显示 `Foreground`，关闭后为 `UIElement`。
- 内存：设置打开约 72–80 MB、关闭后约 64 MB；线程数由 25 降到 6–7（之前设置关闭后内容不释放，约 72–90 MB）。
- `git diff --check` 通过。

### 受影响文件

- `Easydict/Swift/View/SettingView/SettingView.swift`
- `Easydict/Swift/View/SettingView/Design/SettingSidebar.swift`
- `Easydict/Swift/View/SettingView/Tabs/TabView/ServiceTab.swift`
- `Easydict/Swift/Feature/HTTPServer/Vapor/VaporServer.swift`
- `Easydict/Swift/Feature/Configuration/MyConfiguration.swift`
- `Easydict/objc/ViewController/Window/WindowManager/EZWindowManager.m`
- `Easydict/App/Assets.xcassets/service-icon/*`、`Easydict/App/Assets.xcassets/titlebar/google_icon.imageset/google_icon.png`

### 后续事项

- 服务列表列宽固定为 290 pt，不再可拖动调整。
- 关闭设置后窗口回到“通用”页（内容按需重建）。
