# OpenCode Desktop Portable (Windows x64)

官方 OpenCode Desktop **2.6.7**（Rust 原生桌面应用）的绿色便携版：数据全部在程序目录内，
不安装、不需要管理员权限、不写注册表/系统环境变量。
仓库根目录只有一个入口：**`install.bat`**。

## 一分钟上手

1. 下载本仓库（或 Release 源码包），保持目录完整。
2. **双击根目录 `install.bat`**。
3. 首次运行会自动下载官方 2.6.7 安装包、用 `maker\Make-Portable.ps1` 生成
   `OpenCode-Portable\`，完成后自动打开（只想生成不启动可加 `-NoLaunch`）。
   官方安装包用 `--stage --dir` 解包；maker 不需要 7-Zip、Node.js、Python 或 Go。
4. 以后启动：`OpenCode-Portable\OpenCodeStart.exe`（**必须经它启动**）。
5. 关闭/移动目录前：先运行 `OpenCode-Portable\Stop-OpenCode.bat`；
   升级程序文件：运行 `OpenCode-Portable\Update-OpenCode.bat`。

如果 `OpenCode-Portable\OpenCodeStart.exe` 已存在，双击 `install.bat`（不带参数）会直接启动，
不会重新生成。带参数（如 `-DataFrom`、`-Installer`、`-NoLaunch`、`-Force`、`-PortableDir`）
时才重新走制作流程。

## 已有旧便携数据（2.5.1 / 2.6）

```bat
install.bat -DataFrom D:\旧路径\OpenCode-Portable
```

会把旧目录的 `data\config` + `data\data` 复制到新便携目录（保留 486 个历史会话/配置），
2.5.1 的 `data\desktop` 可作为 2.6 UI 状态种子，2.6 的 `data\rune` 应用数据也会迁移
（跳过约 273 MB 的 `cli` 暂存目录）。目标 `OpenCode-Portable` 已存在时追加 `-Force`，
现有 `data` 会先备份到 `backup\maker-<时间戳>\data`。

交付的 `OpenCode-Portable` 数据库已迁移到 2.6.7 schema（80 个 migration），历史
会话/消息/part 计数不变；若从 2.5.1 `-DataFrom` 源全新制作（源库 75 个 migration），
首次用 2.6.7 启动会自动应用 75→80 的 migration。详见
[便携包 README](build/portable-README.md) 与 [迁移说明](docs/MIGRATION.md)。

## 只有原版 OpenCode 2.4.2

先生成便携版，再运行迁移（默认源为当前用户 HOME；在仓库根运行需指定便携目标）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable
```

详见 [迁移说明](docs/MIGRATION.md) 与 [备份说明](docs/BACKUP.md)。迁移只读原版数据库，
不会写原版数据。

## 卸载

直接删除整个 `OpenCode-Portable\` 文件夹即可；不会影响已安装的原版 OpenCode。

## 开发 / 构建

- **完整重建**：[`build.ps1`](build.ps1) 先编译 Go 启动器
  （`build\OpenCodeStart-2.6.7.exe`，需要 Go），再调用
  [`maker\Make-Portable.ps1`](maker/Make-Portable.ps1) 打包（只需 PowerShell +
  官方安装包，**无需 7z/Node/asar**）。支持 `-PortableDir`、`-DataFrom`、`-Force`、
  `-Installer`、`-Launch`。
- **自动制作器**（纯 PowerShell + 官方安装包，无需 7-Zip/Node/Go/Python）：
  [`maker\`](maker/Make-Portable.ps1)，入口 `maker\init.bat`；离线 zip 在
  [`dist\OpenCodePortableMaker.zip`](dist/README.md)（`install.bat` 在本地缺失时会从
  GitHub raw 下载）。
- **启动器源码**：[`PortableLauncher\`](PortableLauncher/README.md)（Go，windowsgui）。
- **版本与校验**：[`VERSIONS.md`](VERSIONS.md)。
- **文档索引**：[`docs\README.md`](docs/README.md)；开发/验收记录在
  [`docs\dev\`](docs/dev)。
- **第三方声明**：[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)（官方 2.6.7）。

2.6.7 架构要点：官方 Rust 原生应用（`OpenCode-Desktop.exe` 加载
`OpenCode-Desktop.dll`，由官方 `opencode-desktop.exe` / `opencode-desktop.dll` 改名）
+ `opencode-cli.exe` sidecar；数据通过官方 `RUNE_DIRS_ROOT`、XDG 变量、便携
profile 和 `TEMP` 重定向到 `OpenCode-Portable\data\`；启动器选择 28895–28995 端口
（避开原版 28894）；没有 Electron、`app.asar` 或 14 字节补丁，也不需要 7-Zip。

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
