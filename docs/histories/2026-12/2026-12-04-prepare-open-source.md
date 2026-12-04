## 2026-12-04 | 任务：为开源发布整理仓库

**Links:** None

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

准备把基于 Easydict 修改的 YMtranslate 开源：按 GPL-3.0 补齐要求，去掉原作者的凭据（保留内置 AI 的地址和密钥），清理原项目专属内容。

### 变更

- 凭据：`EncryptedSecretKeys.plist` 删除小牛 Key、彩云 Token、Sentry DSN，保留内置 AI；小牛和彩云改为必须使用用户自己的 Key。
- 工程：bundle ID 改为 `com.ymtranslate.app`（调试版 `.debug`、测试 `.tests`），清除原作者的签名团队 ID；`Easydict.xcconfig` 默认临时签名，可用未跟踪的 `Easydict.local.xcconfig` 覆盖。
- GPL-3.0：版权行同时署名 tisfeng 与 YMtranslate contributors；“关于”页显示“基于 Easydict 修改、GPL-3.0、无担保”并可打开随应用分发的 `LICENSE`；致谢加入 ONNX Runtime 与 Dark Reader。
- 构建：打包脚本移入 `scripts/build-ymtranslate.sh`（相对路径、`--no-install`、`ORT_DIR`），把 ONNX Runtime 的许可证放入 `ThirdPartyLicenses/onnxruntime` 并随应用分发，改名步骤跳过署名字符串。
- 文档：重写中英文 README（与 Easydict 的区别、构建方法、许可证与致谢链）。
- 清理：删除 `release-easydict` Skill、`docs/releases`、`changelog/`、`appcast.xml`、赞助名单和 star 通知工作流；issue 模板去掉原仓库链接；`.gitignore` 忽略 `vendor/`、`*.profraw` 和本地 xcconfig。

### 设计意图

只保留对 YMtranslate 有用的内容，GPL 要求的署名与法律声明放在应用和 README 两处；原作者的统计、更新和发布设施全部移除，内置 AI 按用户决定继续使用原作者服务。

### 验证

- `scripts/build-ymtranslate.sh --no-install` 构建、打包和签名通过；产物包含 `LICENSE`、ONNX Runtime 许可证，bundle ID 与版权正确，署名文案未被改名，密钥文件只剩内置 AI 两项。
- “关于”页的新文案未做界面截图验证。
- `git diff --check` 通过。

### 受影响文件

- `Easydict/Swift/Feature/DefaultAPIKeys/*`、`Easydict/Swift/Service/{NiuTrans,Caiyun}/*`、`Easydict/Swift/Service/Model/QueryServiceFactory.swift`
- `Easydict.xcodeproj/project.pbxproj`、`Easydict.xcconfig`、`Easydict/App/{Info,Info-debug}.plist`、`Easydict/App/{InfoPlist,Localizable}.xcstrings`
- `Easydict/Swift/View/SettingView/Tabs/TabView/{AboutSettingsPage,AboutTab}.swift`、`Easydict/Swift/View/AcknowListView/AcknowListView.swift`
- `scripts/build-ymtranslate.sh`、`ThirdPartyLicenses/onnxruntime/*`、`README.md`、`README_ZH.md`、`.gitignore`
- `.github/ISSUE_TEMPLATE/*`、`docs/agents/skills.md`、`docs/design-docs/application-architecture.md`；已删除的发布相关文件

### 后续事项

- 提交记录中的作者邮箱需要用户决定是否改写；B 站翻译预设接口需用户确认可公开使用。
- `origin` 仍指向原仓库，推送前需改为自己的仓库（建议在 GitHub 上 Fork 原项目）。
