## 2026-12-04 | 任务：README 加入图标、软件截图和 OCR 模型介绍

**Links:** [为开源整理仓库](2026-12-04-prepare-open-source.md)

### 执行上下文

- **Agent Name:** `Claude Code`
- **Model:** `claude-opus-5-5`
- **Environment:** `macOS 15.7.5 / Xcode 26.3 (17C529)`

### 用户请求

把 README 做得更好看，加上应用图标和软件截图；截图使用用户自己的配置，以展示哔哩哔哩翻译和本地 OCR 模型，并重点介绍漫画模式、通用模式比系统 OCR 更好。

### 变更

- 新增 `docs/images/`：应用图标、浅色/深色翻译窗口、OCR 模式菜单、设置通用页和本地 OCR 模型页截图。
- 重写中英文 README：居中图标与徽章、截图、离线 OCR 模型亮点、DMG 安装与首次打开说明、快捷键表、构建方法、许可证与致谢；注明漫画模型为 CC BY-NC-SA 4.0、仅限非商业用途。

### 设计意图

截图在使用用户配置副本（独立 bundle ID、去掉被限流的内置 AI、只读链接已下载的 OCR 模型）的临时构建中由应用自身截取，截图钩子不进入仓库。

### 验证

- 逐张检查截图内容；默认快捷键与 `ShortcutManager+Default.swift` 一致，版本号 1.1.0 与工程一致。
- `git diff --check` 通过。

### 受影响文件

- `README.md`、`README_ZH.md`、`docs/images/*`

### 后续事项

- 发布 v1.1.0 的 DMG 到 GitHub Releases。
