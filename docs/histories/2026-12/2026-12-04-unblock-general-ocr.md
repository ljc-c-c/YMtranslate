## 2026-12-04 | 任务：修复通用 OCR 卡在加载状态

**Links:** [执行计划](../../exec-plans/completed/2026-12/2026-12-04-unblock-general-ocr.md)

### 执行上下文

- **Agent Name:** `Codex`
- **Model:** `GPT-6`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

排查切换到通用 OCR 模型后持续加载，切换其他引擎也无法完成的问题。

### 变更

- 通用模型用 Vision 的文字框检测获取候选行，将文字识别交给原有 PaddleOCR 模型。相邻碎片会按行合并。
- 本地 OCR 任务接收切换和关闭触发的取消。行检测有独立超时，同一进程只保留一个正在运行的检测，整次本地识别也有期限。
- 异步超时工具使用独立的 GCD 定时与绝对截止时间，取消与完成共用一次性的结果出口。

### 设计意图

- 运行中的应用有多条通用模型任务停在 Apple Vision 的完整识别请求，导致切换到 Apple OCR 后仍等待同一框架。通用模型只依赖行几何，直接检测文字框缩短这条路径。
- 检测忙、超时或无行框时沿用整图识别。限制并发检测，避免无法及时取消的系统请求影响后续识别。

### 验证

- 在最近一张截图及中英文、日文与分栏样例上核对通用模型，并在独立进程执行 8 次通用模型取消、再调用 Apple 或漫画引擎，全部通过。
- 模拟检测阻塞 4 秒时，首个请求在约 2.23 秒使用备用路径结束，后续请求约 0.20 秒完成。
- 异步超时、OCR 路由、OCR 进度、OCR 流式输出、二维码和查询取消共 35 项通过。Xcode 26.3 的构建参数暂时排除了两份使用 `Test.cancel` 的测试文件。
- 已安装并启动正式版；签名通过，安装二进制与打包产物校验值一致。

### 受影响文件

- `Easydict/Swift/Feature/LocalOCR/LocalOCREngine.swift`
- `Easydict/Swift/Feature/LocalOCR/LocalOCRService.swift`
- `Easydict/Swift/Utility/Extensions/Task/Task+Timeout.swift`

### 后续事项

- 观察新版的实际应用日志以核对截图与模型切换的界面路径。
