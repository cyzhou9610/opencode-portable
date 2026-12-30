# dist — 发布资产 / 离线制作包

**用户优先使用仓库根目录的 [`install.bat`](../README.md)**：双击即可自动下载官方 2.6.7
桌面 ZIP 并直接解压生成 `OpenCode-Portable\`（**只初始化，不启动；不运行安装器/任何 exe**）；初始化完成后双击根目录
`Restart-OpenCode.bat` 启动（未运行直接启动；运行中先保存退出再启动），停止用根目录
`Stop-OpenCode.bat`。本目录的 zip 是离线/手动制作入口或 Release 资产。

## OpenCodePortableMaker.zip（OpenCode Desktop 2.6.7）

- 离线/手动制作器：解压后运行
  `powershell -NoProfile -ExecutionPolicy Bypass -File Make-Portable.ps1`
  （无参数会自动下载并校验官方 2.6.7 桌面 ZIP；`-NoLaunch` 只生成不启动）。
- 纯 PowerShell + 官方桌面 ZIP（.NET 直接解压），**无需 7-Zip、Node.js、Python 或 Go**；
  **不运行安装器/安装包 exe，也不执行解压出的任何 exe**（修复无安装权限机器上的初始化）；
  2.6 没有 Electron/`app.asar`，不需要补丁。
- 无参数会自动下载并校验官方 2.6.7 桌面 ZIP
  （`opencode-desktop-win-x64-v2.6.7.zip`，209,019,258 bytes，SHA256
  `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`）；
  也支持 `-Zip`、`-OutputDir`、`-Version`、`-DataFrom`、`-Force`、`-NoLaunch`。
- 大小：2,290,777 bytes；SHA256：`4645E24040DF02E6B0F804A65C2FE4AD6C865B5BB1F29506562A86F63B7D28B6`
- 内容（zip 根目录，16 entries）：
  - `Make-Portable.ps1`
  - `payload\OpenCodeStart.exe`（2.6.7 便携启动器，Go windowsgui）
  - `payload\README.md`、`payload\Restart-OpenCode.bat`、`payload\Stop-OpenCode.bat`
  - `payload\tools\*`（Stop/Restart/Update/Entry-Message PowerShell 脚本、migrate/backup
    Python 工具；不含 `patch-asar.js`、`__pycache__`、7-Zip）
  - `payload\docs\*`（README、MIGRATION、BACKUP 等）
  - 入口 bat 为纯 ASCII（无 BOM、无 `chcp`）；中文提示由 `payload\tools\Entry-Message.ps1`
    （UTF-8 with BOM PowerShell）输出，默认 CP936 控制台显示正常。
- 根 `install.bat`（只初始化，不启动）每次都会确保 maker zip 存在（`dist\OpenCodePortableMaker.zip` 缺失时从 GitHub raw 下载）并强制解压刷新 `_maker\`（避免复用旧版残留脚本；旧版多余文件如旧的 `init.bat` 不再被调用）；启动/重启用根 `Restart-OpenCode.bat`
  （或 `OpenCode-Portable\OpenCodeStart.exe`），停止用根 `Stop-OpenCode.bat`。
- 详细说明：[根 README](../README.md)、[便携包 README](../build/portable-README.md)、
  [文档索引](../docs/README.md)、[maker 源码](../maker/Make-Portable.ps1)。

## 完整便携包（2.6.7）

完整的 2.6.7 便携目录（官方 2.6.7 程序 + 迁移后的 486 会话数据 + 支持文件，约 1.7 GB）
**不提交普通 git**。它保存在本地 `OpenCode-Portable\`（可用根目录 `build.ps1` 重建），
或作为 GitHub Release 资产单独上传；仓库只提交源码、脚本、文档和上面的
`OpenCodePortableMaker.zip`（约 2.2 MB）。

若发布 Release：

1. 打开 `https://github.com/cyzhou9610/opencode-portable/releases/new`
2. Tag：`v2.6.7`
3. Title：`OpenCode Portable 2.6.7 (Windows x64)`
4. 上传完整便携包 zip（如本地生成）和/或 `OpenCodePortableMaker.zip`
5. Publish release

完整包解压后双击 `Restart-OpenCode.bat`（或 `OpenCodeStart.exe`）启动，停止用
`Stop-OpenCode.bat`（必须经便携启动器启动，详见
[便携包 README](../build/portable-README.md)）。
