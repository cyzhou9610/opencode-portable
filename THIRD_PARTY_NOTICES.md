# Third-party notices

本项目打包的是 **OpenCode Desktop 2.5.1** 官方 Windows 发行版资源。官方项目与桌面包声明 MIT 许可：

- 项目：`anomalyco/opencode`
- 版本：`v2.5.1` / commit `d98c6c183c72d0f9aa66108721b2a27c04936df2`
- 许可：MIT（见官方仓库 `LICENSE`；安装包内也包含 Electron/Chromium 等第三方许可文件）

本项目新增内容：

- `PortableLauncher/`：独立 Go 启动器，MIT。
- `build.ps1`、`build/patch-asar.js`、`tools/`、`docs/`、`tests/`：本项目脚本/文档，MIT。

参考但未复制代码：

- `NixaVulpi/PortableLauncher`（MIT）：仅参考其“启动前设置环境变量”的思路；本启动器为独立 Go 实现，未复制其 C 代码。

构建工具：

- 7-Zip（LGPL）用于解包官方 NSIS 安装包；仅作为构建/升级工具，不包含在本 git 仓库中（`build/tools` 被 .gitignore 忽略）。
- Go、Node.js 仅用于构建/升级；便携版运行不需要它们。

官方 `OpenCode-Desktop.exe`、`resources/app.asar`、`opencode-cli.exe` 等资源按官方许可随便携包分发；`app.asar` 仅做一处 14 字节等长补丁（协议注册开关），详见 `VERSIONS.md`。
