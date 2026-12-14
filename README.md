# OpenCode Desktop Portable (Windows x64)

官方 OpenCode Desktop **2.5.1** 的绿色便携版：数据都在程序目录内，不安装、不需要管理员权限。
仓库根目录只有一个入口：**`install.bat`**。

## 一分钟上手

1. 下载本仓库（或 Release 源码包），保持目录完整。
2. **双击根目录 `install.bat`**。
3. 首次运行会自动下载官方安装包、生成 `OpenCode-Portable\`，完成后自动打开
   （只想生成不启动可加 `-NoLaunch`）。
4. 以后启动：`OpenCode-Portable\OpenCodeStart.exe`。
5. 关闭/移动目录前：先运行 `OpenCode-Portable\Stop-OpenCode.bat`；
   升级程序文件：运行 `OpenCode-Portable\Update-OpenCode.bat`。

如果 `OpenCode-Portable\OpenCodeStart.exe` 已存在，双击 `install.bat`（不带参数）会直接启动，
不会重新生成。带参数（如 `-DataFrom`、`-Installer`、`-NoLaunch`）时才重新走制作流程。

## 已有旧便携数据

```bat
install.bat -DataFrom D:\旧路径\OpenCode-Portable
```

会把旧目录的 `data\config` + `data\data` 复制到新便携目录（保留会话/配置），目标已有 data
会先备份到 `backup\`。如果目标 `OpenCode-Portable` 已存在，追加 `-Force`。

## 只有原版 OpenCode 2.4.2

先生成便携版，再运行迁移（默认源为当前用户 HOME，目标为 `OpenCode-Portable`）：

```powershell
python tools\migrate.py
```

详见 [迁移说明](docs/MIGRATION.md) 与 [备份说明](docs/BACKUP.md)。迁移只读原版数据库，
不会写原版数据。

## 卸载

直接删除整个 `OpenCode-Portable\` 文件夹即可；不会影响已安装的原版 OpenCode。

## 开发 / 构建

- 自动制作器（纯 PowerShell + 7z，无需 Node/Go）：[`maker\`](maker/Make-Portable.ps1)；
  入口 `maker\init.bat`。
- 从官方安装包重建完整便携目录：[`build.ps1`](build.ps1)。
- 启动器源码：[`PortableLauncher\`](PortableLauncher/README.md)。
- 版本与校验：[`VERSIONS.md`](VERSIONS.md)。
- 文档索引：[`docs\README.md`](docs/README.md)；开发/验收记录在 [`docs\dev\`](docs/dev)。
- 第三方声明：[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

## 已知限制

- U 盘运行未实测；D:/F:、中文/空格路径已实测。
- 2.5.1 预览 3,000+ parts 的旧大会话可能长时间白屏；迁移数据完整，1-part 会话已排到最前。
- 迁移的全局配置里 `mcp.servers.browse` 可能指向旧机器绝对路径；换机器后 browse MCP 可能失败，
  不影响 Desktop、模型、会话和 Skills。
- 必须通过 `OpenCodeStart.exe` 启动；直接运行 `OpenCode-Desktop.exe` 不会设置便携环境。
