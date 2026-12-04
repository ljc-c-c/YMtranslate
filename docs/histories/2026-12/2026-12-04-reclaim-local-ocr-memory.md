## 2026-12-04 | 任务：回收本地 OCR 推理内存

**Links:** [执行计划](../../exec-plans/completed/2026-12/2026-12-04-reclaim-local-ocr-memory.md)

### 执行上下文

- **Agent Name:** `Codex`
- **Model:** `GPT-6`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

将已验证的 ONNX 内存回收加入本地 OCR，签名安装替换旧版，用同一张图对比整应用内存、识别速度和识别结果。

### 变更

- 本地 OCR 的 ONNX 桥接为每次推理启用 CPU arena 回收，并在推理返回后释放该次运行选项。
- 以既有 Apple Development 签名打包 Release，备份并替换本机的 YMtranslate 安装包。

### 设计意图

推理后归还 CPU arena 的闲置缓冲区，维持常用模型的会话供下一次识别复用。运行选项创建或配置失败时仍按默认参数执行识别。

### 验证

- Apple Silicon Release 构建、应用签名和既有签名身份校验通过。
- 对照使用仓库的 `EasydictTests/Resources/OCRImages/ocr-ja-text-1.png`，通过整应用本机回环 OCR 接口测试。每个模型首次识别一次，连续识别五次。连续识别耗时取后五次中位数，物理内存在每阶段等待 12 秒后采样五次取中位数。
- 空闲物理内存由 70.94 MiB 变为 70.21 MiB。通用 OCR 后由 125.08 MiB 降至 106.02 MiB，切换到漫画 OCR 后由 264.18 MiB 降至 151.38 MiB。采样未发现可归属的独立辅助进程。
- 通用 OCR 首次请求由 667.4 ms 变为 636.9 ms，连续请求由 505.1 ms 变为 506.0 ms。漫画 OCR 首次请求由 269.1 ms 变为 276.0 ms，连续请求由 105.5 ms 变为 141.2 ms。
- 同一模式在每次请求的识别语言和文本一致。对应模式的新旧输出经 UTF-8 哈希校验一致。
- 核对了安装和备份包的可执行文件指纹、启动路径及测试偏好恢复。`git diff --check` 通过。

### 受影响文件

- `Easydict/objc/Service/LocalOCR/EZOnnxSession.m`

### 后续事项

- None
