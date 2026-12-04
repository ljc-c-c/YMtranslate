## 2026-12-04 | 任务：生成可公开发布的 DMG

**Links:** [README 截图](2026-12-04-readme-screenshots.md)

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

把 DMG 放到 GitHub Release。

### 变更

- `scripts/build-ymtranslate.sh` 新增 `--dmg`：在 `build/` 生成 `YMtranslate-<版本>.dmg`，使用临时签名，不包含开发证书中的姓名或邮箱；签名前先移除旧签名（Xcode 的 linker-signed 签名与 ONNX Runtime 带时间戳的签名都会让重新签名失败）。
- 构建时用 `-file-prefix-map`/`-ffile-prefix-map` 把主目录映射为 `~`，并去掉 CocoaPods 框架符号表中的构建路径；打包后检查二进制中是否仍有主目录路径。
- 日志函数的 `file` 默认值由 `#file` 改为 `#fileID`，日志只记录 `模块/文件名`，不再把源码绝对路径编进二进制。

### 设计意图

公开发布的安装包不应带有构建者的用户名、证书姓名或邮箱；开发证书在其他电脑上本就不受信任，改用临时签名不影响下载者，首次打开说明已写在 README。

### 验证

- `scripts/build-ymtranslate.sh --dmg` 完整运行通过，`hdiutil verify` 通过。
- 挂载 DMG 检查：签名有效（adhoc，无 TeamIdentifier），整个应用包中没有用户名或邮箱字符串，包含 `LICENSE` 和 ONNX Runtime 许可证，版本 1.1.0。
- 从 DMG 复制出的应用（改用独立 bundle ID）可正常启动。

### 受影响文件

- `scripts/build-ymtranslate.sh`、`Easydict/objc/MMKit/Log/MMLog.swift`

### 后续事项

- 应用未经苹果公证，下载后需按 README 说明首次打开。
