## 2026-12-04 | 任务：保留钉住的 OCR 翻译浮窗与语种结果

**Links:** None

### 执行上下文

- **Agent Name:** `Codex`
- **Model:** `GPT-6`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

排查语种识别失效。翻译浮窗钉住时，再次截图 OCR 应继续在同一位置使用该窗口。

### 变更

- OCR 截图和剪贴板图片优先复用可见的钉住浮窗，跳过重新定位和展示。
- 在线语种优化服务未返回有效语种时，保留系统检测结果。关闭 OCR 后自动翻译时也更新语种。

### 设计意图

重复 OCR 只更新钉住窗口的内容。日志曾记录百度返回自动检测，占用了已识别的语种，在线结果有效时才接管系统结果。

### 验证

- 仓库外的独立验证覆盖六种语种回退分支、四种 OCR 窗口选择和取消分支，全部通过。
- 对比系统与通用模型的离线识别，两者都识别了中性的英文、日文样例，并在一次本机截图上得出相同语种。
- 现有 OCR 与查询定向测试通过。现有 Apple 语种检测中三处加泰罗尼亚语断言仍失败，与本次变更前的结果一致。
- `git diff --check` 通过。

### 受影响文件

- `Easydict/Swift/Model/DetectManager.swift`
- `Easydict/objc/ViewController/Window/BaseQueryWindow/EZBaseQueryViewController.m`
- `Easydict/objc/ViewController/Window/WindowManager/EZWindowManager.m`

### 后续事项

- 桌面自动化未能派发全局截图快捷键，钉住后重复截图的实际界面操作尚待复核。
