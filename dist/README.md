# dist — 发布资产 / 离线制作包

**用户优先使用仓库根目录的 [`install.bat`](../README.md)**：双击即可自动下载官方 2.6.7
安装包、生成 `OpenCode-Portable\` 并启动。本目录的 zip 是离线/手动制作入口或 Release 资产。

## OpenCodePortableMaker.zip（OpenCode Desktop 2.6.7）

- 离线/手动制作器：解压后双击 **`init.bat`**（`Make-Portable.bat` 是兼容别名）。
- 纯 PowerShell + 官方安装包（`--stage --dir` 解包），**无需 7-Zip、Node.js、Python 或 Go**；
  2.6 没有 Electron/`app.asar`，不需要补丁。
- 无参数会自动下载并校验官方 2.6.7 安装包
  （SHA256 `A1C01F9824289EAB1DBF34ABCF0BAF4C96D2BFCCA121EB4F81AE53109B0C120C`）；
  也支持 `-Installer`、`-OutputDir`、`-Version`、`-DataFrom`、`-Force`、`-NoLaunch`。
- 大小：2,286,412 bytes；SHA256：`182FDD09600D9552C9BD1C2969F8F469CA1A909847C7C5CC0F0171595AD33F15`
- 内容（zip 根目录）：
  - `init.bat`、`Make-Portable.bat`、`Make-Portable.ps1`
  - `payload\OpenCodeStart.exe`（2.6.7 便携启动器，Go windowsgui）
  - `payload\README.md`、`payload\Stop-OpenCode.bat`、`payload\Update-OpenCode.bat`
  - `payload\tools\*`（Stop/Update PowerShell 脚本、migrate/backup Python 工具；不含
    `patch-asar.js`、`__pycache__`、7-Zip）
  - `payload\docs\*`（README、MIGRATION、BACKUP 等）
- 根 `install.bat` 在 `dist\OpenCodePortableMaker.zip` 缺失时会从 GitHub raw 下载它。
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

完整包解压后双击 `OpenCodeStart.exe` 启动（必须经它启动，详见
[便携包 README](../build/portable-README.md)）。
