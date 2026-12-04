## 2026-12-04 | 任务：将哔哩哔哩翻译内置为预设

**Links:** [执行计划](../../exec-plans/completed/2026-12/2026-12-04-bilibili-translation-preset.md)

### 执行上下文

- **Agent Name:** `Codex`
- **Model:** `GPT-6`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

检查应用空闲时的内存和后台功能，并将正在使用的哔哩哔哩自定义服务内置为预设。

### 变更

- 在服务列表注册「哔哩哔哩翻译」，默认使用哔哩哔哩官方端点和 `Index-Translate-35B-A3B`。
- 复用已有条目的服务 ID，原有窗口排序、模型和流式传输设置继续生效。
- 官方主机上的请求使用 [Index-Translate 指南](https://github.com/bilibili/Index-Translate/blob/main/docs/image_translate_zh.md) 指定的客户端标识。新配置无需填写密钥即可验证。

### 设计意图

沿用原有配置与 OpenAI 兼容传输以避免迁移设置和复制凭据。客户端标识限定于哔哩哔哩的官方主机。

### 验证

- `git diff --check`、本地化 JSON 解析、七份 Swift 源码的 SwiftFormat 检查和签名 Release 构建通过。
- 设置中核对侧悬浮窗口保留原位置、启用状态、模型和流式开关，主窗口添加列表包含同一预设。
- 官方接口流式与普通请求使用同一英文样例，均返回「苹果是红色的。」最终 Release 的隔离配置使用内置样例「曾经沧海难为水」，流式和普通测试都显示验证成功。
- 正式版已替换和启动，签名通过，安装后的执行文件与打包产物一致，上一版已备份。
- 初始空闲主进程约 147.5 MiB，已加载 ONNX Runtime。替换后冷启动且未用 OCR 时约 73.4 MiB。两次采样的 CPU 均为 0.0%，未发现 TCP 监听或已建立连接。

### 受影响文件

- `Easydict/Swift/Service/CustomOpenAI/CustomOpenAIService.swift`
- `Easydict/Swift/Service/Model/QueryService.swift`
- `Easydict/Swift/Service/Model/QueryServiceFactory.swift`
- `Easydict/Swift/Service/OpenAI/BaseOpenAIService.swift`
- `Easydict/Swift/Service/OpenAI/OpenAIStreamTransport.swift`
- `Easydict/Swift/View/SettingView/Tabs/ServiceConfigurationView/StreamConfigurationView.swift`
- `Easydict/Swift/View/SettingView/Tabs/TabView/ServiceTab.swift`
- `Easydict/App/Localizable.xcstrings`

### 后续事项

- 隔离副本的本地 HTTP 测试请求超时，最终以正常设置页分别实测两种传输。本机 HTTP 服务保持关闭。
