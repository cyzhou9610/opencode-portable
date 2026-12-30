# OpenCode Desktop Portable (Windows x64)

官方 OpenCode Desktop **2.6.7**（Rust 原生桌面应用）的绿色便携版：数据全部在程序目录内，
不安装、不需要管理员权限、不写注册表/系统环境变量。
仓库根目录有三个入口：**`install.bat`**（只初始化，不启动）、**`Restart-OpenCode.bat`**
（只启动/重启，不初始化）和 **`Stop-OpenCode.bat`**（只停止）。

## 一分钟上手

1. 下载本仓库（或 Release 源码包），保持目录完整。
2. **双击根目录 `install.bat`**：只做初始化，不会自动启动。首次运行会自动下载官方 2.6.7
   桌面 ZIP（`opencode-desktop-win-x64-v2.6.7.zip`）、用 `maker\Make-Portable.ps1` 直接解压
   生成 `OpenCode-Portable\`。**不会运行安装器/安装包 exe，也不执行解压出的任何 exe**
   （只做 SHA256/大小/文件元数据校验），没有安装权限的机器也能用；maker 不需要 7-Zip、
   Node.js、Python 或 Go。
3. 初始化完成后**双击根目录 `Restart-OpenCode.bat`** 启动；也可以在便携目录内双击
   `OpenCode-Portable\Restart-OpenCode.bat` 或直接运行 `OpenCode-Portable\OpenCodeStart.exe`
   （**必须经它启动**）。
4. 关闭/移动目录前：先退出便携版（托盘退出，或双击根目录 `Stop-OpenCode.bat` /
   `OpenCode-Portable\Stop-OpenCode.bat`，等价于 `OpenCode-Portable\tools\Stop-Portable.ps1`，
   会先优雅保存再退出）；升级程序文件：仓库根运行 `install.bat -Force`（保留数据、不启动），
   或运行 `OpenCode-Portable\tools\Update-Portable.ps1`。

三个入口职责分开：

- `install.bat`：**只初始化**（不启动）。首次生成，以及重建/迁移/升级（`-DataFrom`、`-Zip`、
  `-Force`、`-Version`、`-PortableDir` 等参数会传给 maker；`-PortableDir` 对应 maker 的
  `-OutputDir`）。如果 `OpenCode-Portable\OpenCodeStart.exe` 已存在且不带参数，只提示已初始化、
  不重复构建；需要重新生成/升级请运行 `install.bat -Force`（或 `-Version <版本> -Force`）。
- `Restart-OpenCode.bat`：**只启动/重启**（不初始化、不下载、不构建）。没有正在运行的实例时
  直接启动；已有实例运行时先保存并优雅退出（包括首次退出的“后台保持运行”提示），再重新启动，
  数据/会话/配置保留。还未初始化时会提示先双击 `install.bat` 完成初始化。仓库根和
  `OpenCode-Portable\` 内各有一份，自动定位便携目录。
- `Stop-OpenCode.bat`：**只停止**（不初始化、不启动）。优雅保存并退出（含首次退出提示处理，
  超时才回退强制停止），只处理本便携目录下的进程，不碰原版；支持透传 `-WhatIf` 等参数
  （如 `Stop-OpenCode.bat -WhatIf`），失败时 pause 并返回退出码。

## 已有旧便携数据（2.5.1 / 2.6）

```bat
install.bat -DataFrom D:\旧路径\OpenCode-Portable
```

会把旧目录的 `data\config` + `data\data` 以及存在时的 `data\cache`（npm 插件/工具缓存）
复制到新便携目录（保留 486 个历史会话/配置），2.5.1 的 `data\desktop` 可作为 2.6 UI
状态种子，2.6 的 `data\rune` 应用数据也会迁移（跳过约 273 MB 的 `cli` 暂存目录）。
复制后会对插件/扩展/附件关键路径（`config\opencode\plugins`、`plugins-override`、
`skills`、`agents`、`cli.json`，`rune` 的 plugins/plugins-override，`data\browse`、
`data\opencode\shell`、`tool-output`）输出计数并校验，缺失或文件数不一致会报错。
目标 `OpenCode-Portable` 已存在时追加 `-Force`，现有 `data` 会先备份到
`backup\maker-<时间戳>\data`。

插件/扩展位置：2.5.1/2.4.2 本地插件在 `data\config\opencode\plugins`，npm 插件在
`opencode.json` 的 `plugins`（缓存 `data\cache\opencode`），TUI 插件在 `cli.json`；
2.6.7 桌面另有 `data\config\opencode\plugins-override`、
`data\rune\data\rune-opencode\plugins`、`data\rune\config\rune-opencode\plugins-override`。
browse MCP 稳定配对数据（`browsers.json`、`browser-tokens.json`、`relay-token`）位于
`data\data\browse`。2.6.7“扩展”页的 MCP/插件/技能三栏中，健康的内置桌面插件按官方
设计隐藏，本机原版/2.5.1 无自装 server 插件，该栏为空不是迁移丢失；详见
[迁移说明](docs/MIGRATION.md)。

交付的 `OpenCode-Portable` 数据库已迁移到 2.6.7 schema（80 个 migration），历史
会话/消息/part 计数不变；若从 2.5.1 `-DataFrom` 源全新制作（源库 75 个 migration），
首次用 2.6.7 启动会自动应用 75→80 的 migration。详见
[便携包 README](build/portable-README.md) 与 [迁移说明](docs/MIGRATION.md)。

## 只有原版 OpenCode 2.4.2

先生成便携版，再运行迁移（默认源为当前用户 HOME；在仓库根运行需指定便携目标）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable
```

`migrate.py` 默认还会把 `~/.local/share/browse` 的三个稳定配对文件复制到
`data\data\browse`（不复制 settings/state/lock/relays），并在摘要 JSON 记录
`extensions`（plugins/skills/agents 等计数）与 `browse` 结果；`config\opencode` 递归复制
（含 `plugins`、`skills`、`agents`、`cli.json`），`service*.json` 仍被排除。详见
[迁移说明](docs/MIGRATION.md) 与 [备份说明](docs/BACKUP.md)。迁移只读原版数据库，
不会写原版数据。

## 卸载

直接删除整个 `OpenCode-Portable\` 文件夹即可；不会影响已安装的原版 OpenCode。

## 开发 / 构建

- **完整重建**：[`build.ps1`](build.ps1) 先编译 Go 启动器
  （`build\OpenCodeStart-2.6.7.exe`，需要 Go），再调用
  [`maker\Make-Portable.ps1`](maker/Make-Portable.ps1) 打包（只需 PowerShell +
  官方桌面 ZIP，**无需 7z/Node/asar**；ZIP 直接解压，不执行安装器/任何 exe）。支持
  `-PortableDir`、`-DataFrom`、`-Force`、`-Zip`、`-Launch`。
- **自动制作器**（纯 PowerShell + 官方桌面 ZIP，无需 7-Zip/Node/Go/Python）：
  [`maker\Make-Portable.ps1`](maker/Make-Portable.ps1)（根 `install.bat` 每次都会确保
  [`dist\OpenCodePortableMaker.zip`](dist/README.md) 存在（缺失时从 GitHub raw 下载）并强制刷新解压到 `_maker\`，再调用
  `Make-Portable.ps1 -NoLaunch`）。
- **启动器源码**：[`PortableLauncher\`](PortableLauncher/README.md)（Go，windowsgui）。
- **版本与校验**：[`VERSIONS.md`](VERSIONS.md)。
- **文档索引**：[`docs\README.md`](docs/README.md)；开发/验收记录在
  [`docs\dev\`](docs/dev)。
- **第三方声明**：[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)（官方 2.6.7）。

2.6.7 架构要点：官方 Rust 原生应用（`OpenCode-Desktop.exe` 加载
`OpenCode-Desktop.dll`，由官方 `opencode-desktop.exe` / `opencode-desktop.dll` 改名）
+ `opencode-cli.exe` sidecar；数据通过官方 `RUNE_DIRS_ROOT`、XDG 变量、便携
profile 和 `TEMP` 重定向到 `OpenCode-Portable\data\`；启动器选择 28895–28995 端口
（避开原版 28894），更新 `data\config\opencode\service.json` 时只改 `port`，保留
`remote`/`remoteAccepted`/`password` 等字段（关闭重开/重启后远程访问与配对不丢）；
没有 Electron、`app.asar` 或 14 字节补丁，也不需要 7-Zip。

## 已知限制

- 浏览器/Office 引擎在首次空闲时按需下载（约 800 MB，落到
  `data\rune\state\co.anomaly.opencode\browser-engine`），首次使用相关功能需联网；
  首启还会把约 273 MB 的 bundled CLI 复制到
  `data\rune\data\rune-opencode\cli\<version>-x64-<fingerprint>\`。
- U 盘运行未实测；D:/F:、中文/空格路径已支持。
- 迁移的全局配置里 `mcp.servers.browse` 可能指向旧机器绝对路径；换机器后 browse MCP
  可能失败，不影响 Desktop、模型、会话和 Skills。
- 必须通过 `OpenCodeStart.exe` 启动；直接运行 `OpenCode-Desktop.exe` 不会设置便携环境。
- 非常大的历史会话（数千 parts）在 UI 中预览可能较慢；数据完整。旧 2.5.1 Electron UI
  的预览问题不适用于 2.6 原生界面。
