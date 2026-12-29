# OpenCode Desktop 2.6.7 Windows 绿色便携版 — 实施计划

日期：2026-12-29
目标版本：OpenCode Desktop **v2.6.7（当前最新，官方 win-x64 安装包）**
源码固定点：`anomalyco/opencode` tag `v2.6.7`，commit `e78283a2217c8c7501c5b45a4687ab1781f8e8c2`
上游构建方式：`packages/desktop/apps/desktop`（Rust 原生应用）+ `opencode-cli.exe`（Bun 编译的引擎 sidecar）+ `apps/installer`（Rust 安装器，内嵌 `.tar.zst` payload）

## 1. 目标与验收

在 2.5.1 便携版的基础上，交付 2.6.7 的绿色便携版：

- 官方原版 UI / 功能（2.6 已从 Electron 改为官方 Rust 原生桌面程序，不是自写客户端）。
- 配置、auth、会话数据库、缓存、插件、Skills、日志、Electron 迁移种子、桌面应用状态全部落在便携目录内。
- 不写真实 AppData / 用户主目录 opencode 目录、不写注册表、不建快捷方式、不改系统环境变量、不需要管理员权限。
- 不影响本机已安装的原版 OpenCode Desktop 2.4.2 及其 28894 服务与数据（禁止停止/修改）。
- 最终入口收敛为三 bat：根 `install.bat` 只初始化（不启动）、`Restart-OpenCode.bat` 只启动/重启（未运行直接启动；运行中先保存并优雅退出再启动）、`Stop-OpenCode.bat` 只停止；便携目录含 `OpenCodeStart.exe`、`Restart-OpenCode.bat`、`Stop-OpenCode.bat`、`tools\Stop-Portable.ps1`、`tools\Restart-Portable.ps1`、`tools\Update-Portable.ps1`；升级用仓库根 `install.bat -Force` 或 `tools\Update-Portable.ps1`（无 `Update-OpenCode.bat`）。
- 迁移原有 2.5.1 便携数据（486 个历史会话、账号/模型配置）后，2.6.7 可正常打开使用，重启持久。
- 支持中文/空格路径、不同盘符、整目录复制、多副本隔离。
- 仓库记录版本/校验/测试报告；为 2.5.1 打 tag `v2.5.1`（已完成），2.6.7 完成后打 tag `v2.6.7` 并 push。

## 2. 现状侦察结论（已实际检查）

### 2.1 上游 2.6.7 发布物

| 项目 | 实际值 |
| --- | --- |
| 最新版本 | 2.6.7（releaseDate 2026-12-22T10:03:19Z） |
| 官方桌面 ZIP URL | `https://opencode.ai/files/bin/2.6.7/opencode-desktop-win-x64.zip` |
| 桌面 ZIP SHA256 | `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8` |
| 桌面 ZIP 大小 | 209,019,258 bytes（133 文件，解压与 `build\opencode-2.6.7-stage` 逐字节一致） |
| GitHub tag commit | `e78283a2217c8c7501c5b45a4687ab1781f8e8c2` |
| 官方安装包（旧方案，不执行） | 自研 Rust 安装器 `opencode-desktop-win-x64-v2.6.7.exe`（166,459,784 bytes / `A1C01F9824289EAB1DBF34ABCF0BAF4C96D2BFCCA121EB4F81AE53109B0C120C`）；2.6.7 制作/升级不再运行它 |

**2.6 架构变化（重要）**：

- 不再是 Electron：官方桌面 ZIP / 安装目录包含：
  - `opencode-desktop.exe`（thin loader，343,432 bytes，FileVersion 为 1.1.1）
  - `opencode-desktop.dll`（真正的 2.6.7 应用，167,098,248 bytes，FileVersion 2.6.7）
  - `opencode-cli.exe`（官方 Bun 编译 CLI/sidecar，273,401,224 bytes，`opencode v2.6.7`）
  - `opencode-cli.version`（内容 `2.6.7`）
  - `i18n/`（多语言）、`notification-icon.png`、`LICENSE`、`THIRD_PARTY_NOTICES.md`
- 官方 CDN 直接提供桌面包 ZIP（`opencode-desktop-win-x64-v2.6.7.zip`，133 文件），可用 .NET `ZipFile` 直接解压；update feed `https://opencode.ai/update/api/latest/desktop/opencode` 的 `metadata.targets["windows-x64"]` 给出 url/size/sha256。制作/升级**不执行安装器/安装包 exe，也不执行解压出的任何 exe**（修复受限机器无法运行安装器的问题）。
- `opencode-desktop.exe` 是 thin loader：**加载与自己同路径、扩展名为 `.dll` 的文件**。因此改名时必须把 `opencode-desktop.exe` 和 `opencode-desktop.dll` 同步改为 `OpenCode-Desktop.exe` / `OpenCode-Desktop.dll`（已实测改名后可正常启动）。
- 2.6 应用仍使用 `opencode-cli.exe serve --service` 作为本地服务（Bun CLI，数据库仍是 `opencode.db`，与 2.5.1 数据同源），服务端口由 CLI 配置 `service.json` 控制。

### 2.2 2.6 的官方便携/隔离钩子（源码 + 实测）

- `RUNE_DIRS_ROOT=<root>`（官方源码 `rune-core/src/dirs.rs`）把所有应用目录移到：
  `<root>/{config,data,cache,state,logs}/<app-id>` 和 `<root>/downloads`。
  Windows 上 `<app-id>` 为 `rune-opencode`；browser/office engine 为同级 `<root>/state/co.anomaly.opencode` 等。
- 桌面应用自己的数据库：`<RUNE_DIRS_ROOT>/data/rune-opencode/opencode.sqlite`（界面状态/窗口/标签/草稿等）。
- CLI 引擎（会话数据库/auth/config/skills）路径来自 XDG 环境变量：
  `XDG_DATA_HOME/opencode/opencode.db`、`XDG_CONFIG_HOME/opencode`（或 `OPENCODE_CONFIG_DIR`）、`XDG_CACHE_HOME/opencode`、`XDG_STATE_HOME/opencode/service.json`。
- CLI 服务配置（端口）：`<OPENCODE_CONFIG_DIR>/service.json`；注册文件：`<XDG_STATE_HOME>/opencode/service.json`。
- `RUNE_DIRS_ROOT` 下自动禁用更新器（官方源码 `features/updater` 判断），不会自动更新；`settle_identity`/`repair_scheme` 对未安装/rooted 运行不写注册表。
- 实测使用下面环境变量启动 2.6.7（临时目录）：
  - `RUNE_DIRS_ROOT=<data>/rune`
  - `XDG_DATA_HOME=<data>/data`、`XDG_CONFIG_HOME=<data>/config`、`XDG_CACHE_HOME=<data>/cache`、`XDG_STATE_HOME=<data>/state`
  - `OPENCODE_CONFIG_DIR=<data>/config/opencode`
  - `USERPROFILE`/`HOME`=`<data>/home`；`APPDATA`=`<data>/home/AppData/Roaming`；`LOCALAPPDATA`=`<data>/home/AppData/Local`
  - `TEMP`/`TMP`/`TMPDIR`=`<data>/tmp`
  - 预写 `data/config/opencode/service.json` = `{"port": 28990}`
  结果：
  - UI 正常显示（中文界面），窗口标题 `OpenCode`；
  - sidecar 监听 28990（未占用原版 28894），服务注册写入 `data/state/opencode/service.json`；
  - 所有写入都在便携目录（含 GPU 缓存 `data/home/AppData/Local/...`、Bun 临时文件 `data/tmp/...`、浏览器引擎 `data/rune/state/co.anomaly.opencode/browser-engine`）；
  - 真实 `%APPDATA%`/`%LOCALAPPDATA%`/`~/.config|.local|.cache` 均无新目录/无 mtime 变化；注册表无变化，原版 `opencode://` 仍指向原版 2.4.2；
  - OpenCode 服务 `opencode-cli.exe service stop` 在携带同样环境变量时可正常停止服务（耗时约 6.5s，Desktop 仍在运行时会自动重启它，所以 Stop 脚本仍必须先停 Desktop）。

### 2.3 2.5.1 → 2.6.7 数据迁移（实测成功）

- 2.5.1 便携数据：`data/data/opencode/opencode.db`（998,195,200 bytes；`session_v2`=486、`session_message`=68,320、`session_part`=134,308、`migration`=75 行），`data/config/opencode`（opencode.json、agents、skills）。
- 用上述环境变量 + 复制 2.5.1 的 `data/data` 与 `data/config` 启动 2.6.7：
  - UI 正常，配置里的模型/供应商可见；
  - CLI 自动执行 5 个新 migration（`migration` 75→80 行，新增 `session_asset`/`workspace`/`worktree`/`blob_ref_v2` 等表）；
  - `session_v2` 仍 486、`session_message` 68,320、`session_part` 134,308；
  - `GET /api/session`（Basic Auth）返回会话分页数据（首条即 2.5.1 排到最前的 `ses_dd8af...`）。
- 2.6 桌面首次启动还会从 `RUNE_DIRS_ROOT/config/ai.opencode.desktop` 只读导入 Electron 2.5.1 的 UI 状态（drafts/settings/tabs 等）；2.5.1 便携数据若有 `data/desktop`，可复制到该路径作为种子（可选）。
- 2.6 首次启动会把 bundled `opencode-cli.exe` 复制到 `<RUNE_DIRS_ROOT>/data/rune-opencode/cli/<version>-<arch>-<fingerprint>/`（约 273MB），并在空闲时后台下载浏览器引擎（本机实测约 800MB，落在 `<RUNE_DIRS_ROOT>/state/co.anomaly.opencode/browser-engine`）。

### 2.4 原版保护基线

- 本机原版 Desktop 仍是 Electron 2.4.2（`C:\Users\cyzhou\AppData\Local\Programs\ai.opencode.desktop`），正在运行，服务监听 `127.0.0.1:28894`；原版协议注册表 `HKCU\Software\Classes\opencode\shell\open\command` 指向原版 `OpenCode.exe "%1"`（测试不得改动）。
- 原版数据 `~/.local/share/opencode/opencode.db` 因当前会话运行会自然变化，须与便携写入区分（不要用其整体 mtime 作为唯一判据）。

## 3. 2.6.7 便携版方案

### 3.1 目录布局

```
OpenCode-Portable/
├─ OpenCodeStart.exe            # Go 便携启动器（windowsgui）
├─ OpenCode-Desktop.exe         # 官方 thin loader 改名
├─ OpenCode-Desktop.dll         # 官方 2.6.7 应用库改名
├─ opencode-cli.exe             # 官方 bundled CLI/sidecar（不改名）
├─ opencode-cli.version         # 2.6.7
├─ i18n/                        # 官方多语言
├─ notification-icon.png
├─ LICENSE / THIRD_PARTY_NOTICES.md
├─ README.md / VERSIONS.md / SHA256SUMS.txt
├─ Restart-OpenCode.bat / Stop-OpenCode.bat
├─ tools/                       # Stop-Portable.ps1 / Restart-Portable.ps1 / Update-Portable.ps1 / migrate.py / backup_*.py
├─ docs/
├─ backup/
└─ data/
   ├─ data/opencode/            # XDG_DATA_HOME：opencode.db、auth.json、log、repos、snapshot…
   ├─ config/opencode/          # XDG_CONFIG_HOME：opencode.json、agents、skills、service.json(端口/密码)
   ├─ cache/                    # XDG_CACHE_HOME
   ├─ state/opencode/service.json  # 服务注册
   ├─ logs/launcher.log
   ├─ tmp/                      # TEMP/TMP/TMPDIR（Bun 临时文件）
   ├─ home/                     # 便携 USERPROFILE/HOME/APPDATA/LOCALAPPDATA（含 GPU 缓存）
   └─ rune/                     # RUNE_DIRS_ROOT
      ├─ config/rune-opencode/  # 应用设置
      ├─ config/ai.opencode.desktop/  # 可选：2.5.1 Electron 种子
      ├─ data/rune-opencode/    # opencode.sqlite、CLI 暂存、日志等
      ├─ cache/ state/ logs/ downloads/
      └─ state/co.anomaly.opencode/   # 浏览器/office 引擎（按需下载）
```

### 3.2 启动器（Go，`PortableLauncher/`）

- 定位 root（自身 exe 目录，支持中文/空格/相对/UNC）。
- 创建必要目录（data、logs、data/data、config/opencode、cache、state、home/AppData/...、tmp、rune 等）。
- 构造子进程环境（仅子进程，不写父进程/系统）：
  - 清理可能从其它 OpenCode 会话继承的冲突变量（`OPENCODE_*`、`RUNE_*`、`XDG_*`），再设置下列覆盖；
  - `RUNE_DIRS_ROOT=<root>\data\rune`
  - `XDG_DATA_HOME=<root>\data\data`、`XDG_CONFIG_HOME=<root>\data\config`、`XDG_CACHE_HOME=<root>\data\cache`、`XDG_STATE_HOME=<root>\data\state`
  - `OPENCODE_CONFIG_DIR=<root>\data\config\opencode`
  - `USERPROFILE=<root>\data\home`、`HOME=<root>\data\home`
  - `APPDATA=<root>\data\home\AppData\Roaming`、`LOCALAPPDATA=<root>\data\home\AppData\Local`
  - `TEMP/TMP/TMPDIR=<root>\data\tmp`
  - `OPENCODE_DISABLE_AUTOUPDATE=1`（附加保护；官方 RUNE_DIRS_ROOT 已禁用更新）
- 服务端口（28895–28995，避开原版 28894）：
  - 读取 `<data>\state\opencode\service.json`（注册）与 `<data>\config\opencode\service.json`（端口配置）；
  - 仅当 PID 存活且可执行文件路径在本 root 下、`/api/info`（Basic auth = opencode:<password>）返回 200 且 `version == opencode-cli.version` 且 `pid` 匹配时复用该端口；
  - 否则：如本 root 无存活 Desktop/CLI 进程，则把旧注册重命名 `service.json.stale-<时间>`，找空闲端口并写 `<data>\config\opencode\service.json`（只含 `{"port":N}`，避免复用别的安装的密码/remote）；如已有存活实例则不改写配置（交给官方单实例机制）；
  - 进程检查匹配 `opencode-desktop.exe`（含改名 `OpenCode-Desktop.exe`，Windows 进程名 `OpenCode-Desktop`）与 `opencode-cli.exe`（含 `data\rune\data\rune-opencode\cli\...` 暂存副本），严格限制在 root 路径下。
- 启动 `<root>\OpenCode-Desktop.exe` 透传参数；不等待退出；失败写 `data\logs\launcher.log` 并 MessageBox。
- 不再写 Electron 的 `data\desktop\opencode.settings`；2.6 首次启动 UI 已实测无需该文件。

### 3.3 停止脚本（`tools/Stop-Portable.ps1` / `Stop-OpenCode.bat`）

- 根目录识别兼容 2.6（`OpenCode-Desktop.exe`/`OpenCode-Desktop.dll`/`opencode-cli.exe`）。
- 只处理可执行路径在当前 root 下的：
  - Desktop 进程名：`OpenCode-Desktop`（兼容 `opencode-desktop`）
  - CLI 进程名：`opencode-cli`
- 先优雅停止 Desktop（`CloseMainWindow`；首次退出的“后台保持运行”提示通过 UI Automation 仅针对该 PID 点击 `background-notice-quit`；超时才回退 `Stop-Process -Force`），再执行 `opencode-cli.exe service stop`（带完整 2.6 环境变量，超时 15s，best effort；CLI 路径改为 `<root>\opencode-cli.exe`，兼容旧 `resources\opencode-cli.exe`），再有界清理残余 CLI 进程；输出 JSON（含 `stop_details`/`graceful`/`force_fallback`）与 `-WhatIf`。
- 不全局按进程名杀，不碰原版 2.4.2。

### 3.4 升级脚本（`tools/Update-Portable.ps1`；仓库根 `install.bat -Force` 刷新）

> 注：最终方案已移除 `Update-OpenCode.bat`；升级/刷新使用仓库根 `install.bat -Force`（只初始化、保留 data、不启动）或直接运行 `tools\Update-Portable.ps1`。

- 默认目标版本 2.6.7；pinned 表含 2.6.7 桌面 ZIP 的 SHA256/大小；其它版本从 update feed（仅版本匹配时）或本地 `-Zip`。
- 用 .NET `ZipFile` 直接解压官方桌面 ZIP（zip-slip 校验；**不运行安装器/解压出的 exe**）；校验文件齐全、`opencode-cli.version`、DLL FileVersion/ProductVersion 与 2.6.7 pinned 程序文件 SHA256。
- 备份当前程序文件到 `backup\program-<oldver>-<stamp>`（排除 data/backup）；停止检查（运行中拒绝，不杀进程）；替换程序文件（映射 `opencode-desktop.exe`→`OpenCode-Desktop.exe`、`opencode-desktop.dll`→`OpenCode-Desktop.dll`，保留 `OpenCodeStart.exe`）；失败自动 robocopy 回滚；校验新版本后重建 `SHA256SUMS.txt`；输出 JSON。
- 处理 2.5.1 旧 Electron 文件清理：若检测到旧版 `resources/app.asar`/Electron 大文件，可在升级时清理旧程序条目（或报错让用户用 maker 建新包）。至少 2.6.x→2.6.x 升级必须实际可用。

### 3.5 构建与自动制作器

- `build.ps1`：编译 Go 启动器 → 调用 `maker\Make-Portable.ps1`（固定版本 2.6.7、本地桌面 ZIP `build\downloads\opencode-desktop-win-x64-v2.6.7.zip`、`-NoLaunch`），并可传 `-PortableDir`、`-DataFrom`、`-Force`、`-Zip`。无需 7z/Node。
- `maker\Make-Portable.ps1`：
  - 默认 `Version = 2.6.7`，pinned 桌面 ZIP SHA256/大小（2.6.7：`c5194e...d5f8` / 209019258）；支持 `-Zip`、`-OutputDir`、`-Launcher`、`-DataFrom`、`-NoLaunch`、`-Force`、`-Version`；
  - 下载/校验官方桌面 ZIP（`maker\downloads\opencode-desktop-win-x64-v<version>.zip`；无 `-Zip` 时优先复用同 hash 本地文件，否则从 pinned URL / update feed 下载）；
  - 用 .NET `ZipFile` 直接解压到唯一临时目录（zip-slip 校验；不执行安装器/任何 exe）；
  - 校验 payload（文件齐全、`opencode-cli.version`==版本、DLL FileVersion/ProductVersion==版本、2.6.7 程序文件 pinned SHA256；不执行 exe `--version`）；
  - 复制程序文件并映射改名；`i18n/` 等目录；无需 asar 补丁、无需 7z；可从 maker 移除 7z 依赖与 `patch-asar.js`（或不再引用）；
  - 复制 payload 支持文件（README、`Restart-OpenCode.bat`、`Stop-OpenCode.bat`、tools、docs、Launcher）；
  - 创建新布局 data 骨架；
  - `DataFrom` 迁移：复制 `data\config`、`data\data`；若源有 `data\desktop`（2.5.1 Electron）复制到 `data\rune\config\ai.opencode.desktop`；若源是 2.6（有 `data\rune\config`/`data\rune\data\rune-opencode`）则合并复制应用配置和 `opencode.sqlite`（跳过 `cli` 暂存大文件）；目标已有 data 时先备份到 `backup\maker-<time>\data`；`Publish-Output` 刷新程序文件时用 /MIR 排除 data/backup，避免残留旧 Electron 文件；
  - 生成 VERSIONS.md（含版本、commit、Source archive 名称/URL/SHA256/size、cli version、desktop exe/dll/cli/launcher 的 size+SHA256、说明；Notes 注明直接解压官方桌面 ZIP、不运行安装器/exe）和 SHA256SUMS.txt（排除 data/backup）并自检；
  - 默认不自动启动（根 `install.bat` 始终传 `-NoLaunch`；完成后提示双击 `Restart-OpenCode.bat` 启动）。
- `maker\payload\` 同步最新：`OpenCodeStart.exe`（新编译）、README、`Restart-OpenCode.bat`、`Stop-OpenCode.bat`、tools（Stop/Restart/Update-Portable.ps1 等）、docs；删除旧 `patch-asar.js`/7z 工具（如不再使用）。
- 重建 `dist\OpenCodePortableMaker.zip`（包含 `Make-Portable.ps1`、`payload\…`（含 Restart/Stop bat 与 tools/Restart-Portable.ps1）；无 init.bat/Make-Portable.bat；无需 tools/7z），更新 `dist/README.md` 的大小/SHA256。
- 根 `install.bat` 只初始化（每次都会确保 maker zip 存在（缺失时从 GitHub raw 下载）并强制解压刷新 `_maker`，避免复用旧版残留的 `Make-Portable.ps1`；始终以 `-NoLaunch` 调用 `Make-Portable.ps1`；已初始化且无参数只提示不重建、不启动）；启动/重启用 `Restart-OpenCode.bat`，停止用 `Stop-OpenCode.bat`；已移除 `maker\init.bat`/`Make-Portable.bat`/`Update-OpenCode.bat`。
- 入口 bat 编码（reviewer 修复）：7 份 bat（`install.bat`；根/payload/最终包 `Restart-OpenCode.bat`、`Stop-OpenCode.bat`）均为**纯 ASCII、无 BOM、无 `chcp`、CRLF**（任意代码页 cmd 都能正确解析，默认 CP936 控制台直接可用）；中文用户提示改由 `tools\Entry-Message.ps1`（UTF-8 with BOM PowerShell，使用 `Write-Host`）输出，bat 以绝对路径 PowerShell 回退调用，helper 缺失时退回 ASCII 英文提示。先前的 UTF-8 BOM bat 方案在 CP936 下第 1 行会变成 `'﻿@echo'` 且中文仍被错误解析，已废弃。

### 3.6 文档与版本记录

- 更新：根 `README.md`、`build/portable-README.md`、`VERSIONS.md`、`docs/MIGRATION.md`、`docs/BACKUP.md`、`docs/README.md`、`dist/README.md`、`PortableLauncher/README.md`。
- 移除/改写 Electron/asar/7z 相关描述；说明 2.6 的 `RUNE_DIRS_ROOT`/XDG 重定向、2.5.1→2.6.7 数据迁移、首次启动会复制 CLI 到 `data\rune\data\rune-opencode\cli` 并按需下载浏览器引擎、必须经 `OpenCodeStart.exe` 启动。
- `docs/dev/` 增加 2.6.7 的计划/测试计划/测试报告/最终报告（保留 2.5.1 历史或明确标注）。

## 4. 任务拆分与派发

- **D1（developer）**：更新 Go 启动器 + `PortableLauncher` 测试；更新 `tools/Stop-Portable.ps1`、`tools/Update-Portable.ps1`；同步 `maker/payload` 相关 bats/tools；编译新 `OpenCodeStart.exe`。用临时测试目录验证启动/端口/停止/升级（不碰原版）。
- **D2（developer）**：更新 `maker/Make-Portable.ps1`、`build.ps1`、maker payload、`dist/OpenCodePortableMaker.zip`；更新 README/VERSIONS/docs；构建 2.6.7 新便携目录（先备份旧 2.5.1 `OpenCode-Portable` 到 `backup\OpenCode-Portable-2.5.1`，用 `-DataFrom` 迁移 486 会话到新 `OpenCode-Portable`）；跑冒烟测试。
- **R1（reviewer，新会话）**：按 TEST_PLAN 独立验收（不信任 developer 汇报），亲自读 diff/源码、跑命令、截图、检查原版保护/无外部写入/无注册表变化/486 会话/多副本/中文空格路径/minimal PATH/Stop/Update/maker fresh build。
- **D3（developer）**：修复 reviewer 失败项。
- **R2（reviewer，新会话）**：复验。
- **收尾（orchestrator）**：亲自核验关键证据、写最终报告、commit + 打 tag `v2.6.7` + push。

## 5. 测试计划摘要（详见 TEST_PLAN）

1. 干净目录 + 中文/空格路径 + F: 盘副本，通过 launcher 启动；版本 2.6.7、UI 截图、窗口标题。
2. 数据落点：便携目录内生成 CLI DB/log、service 注册、rune opencode.sqlite、GPU/临时/引擎；真实 AppData/home 无新增/无修改（除原版运行噪声）。
3. 原版 2.4.2 保护：exe/asar/config hash 不变、28894 仍 2.4.2、opencode 协议注册表仍指原版、无新快捷方式/卸载项。
4. 注册表/快捷方式前后快照：HKCU Classes opencode / AppUserModelId / Uninstall / Notifications 等无新增变化。
5. 486 会话迁移：DB 计数、`/api/session`、UI 会话列表/打开小会话、新建会话 prompt 返回预期、重启后仍在。
6. 端口/service 隔离：便携端口 ∈ 28895–28995 ≠ 28894；多副本各自端口、不串连；停止脚本只停当前 root。
7. 启动器逻辑：首次选端口；重启复用；陈旧注册隔离；残留环境变量清理；`-WhatIf`；中文/空格路径。
8. Stop-OpenCode.bat 可行（停 Desktop + sidecar，断言 0 残留、原版仍在）；Update-Portable.ps1 用本地 2.6.7 桌面 ZIP `-Zip ... -Force` 升级成功且 data 不变、备份生成、VERSIONS 使用 Source archive 字段、回滚路径可验证；旧 `-Installer` 被明确拒绝。
9. maker：脱离仓库的干净目录 + 空 PATH 仅系统目录（无 Node/Python/Go）用根 `install.bat -Zip <本地 2.6.7 zip> -OutputDir <scratch>`（或 `Make-Portable.ps1 -NoLaunch`）生成新包（不自动启动）；再 `Restart-OpenCode.bat` 启动、`Stop-OpenCode.bat` 停止（Windows 自带 PowerShell/tar/robocopy 可用；不依赖 7z；制作/升级全程不执行安装器或解压出的 exe）。
10. 最小 PATH、非管理员（当前用户即非管理员）。
11. 整目录复制到新盘/新路径后可启动且数据在、端口重新分配。
12. U 盘无实体设备则如实标未验证。

## 6. 假设与风险

- 2.6 浏览器/Office 引擎首次空闲时自动下载（本机实测 ~800MB）；交付包可不含该缓存，首启需联网才可用浏览器；文档注明。
- 启动器覆盖 USERPROFILE/HOME 到便携 `data\home`，与原 2.5.1 一致，保证不写真实用户目录；代价是应用内工具/终端看到的是便携 home（可在 README 说明）。
- 2.6 的 `RUNE_DIRS_ROOT` 是官方测试/隔离钩子，未来大版本可能改变；当前固定 2.6.7 并记录兜底（改启动器 env/迁移方案）。
- 官方桌面 ZIP（209MB）解压需约 450MB 临时空间；制作/升级用 .NET `ZipFile` 直接解压，不运行安装器/任何 exe，不写注册表/快捷方式（修复受限机器无法运行安装器的问题）。若策略拦截脚本/解压需提示。
- 原版 2.4.2 正在运行并写自身 DB，原版保护测试用程序 hash、配置 hash、28894 版本、协议注册表和 DB 标识对比，不能把原 DB 自然写入算到便携版。
- 2.5.1→2.6.7 迁移后 CLI 会升级数据库 schema（新增表/迁移行），旧 2.5.1 包保留备份；迁移测试只在副本执行，确认后再复制。
- 仓库无 `gh`，完整便携包体积大不进 git；repo 只提交源码/脚本/文档/maker zip，完整包放本地 `OpenCode-Portable/`（和可选 `dist/OpenCode-Portable-2.6.7.zip`），GitHub 打 tag `v2.6.7`。用户已说不管 NAS。
