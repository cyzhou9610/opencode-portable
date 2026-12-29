# OpenCode Desktop 2.6.7 Windows 便携版 — 验收测试计划

日期：2026-12-29
对应计划：`docs/dev/PLAN-2.6.7.md`
验收方式：reviewer 必须新开会话，亲自读变更 diff/源码并实跑命令，不接受 developer 口头结论。

## 0. 环境基线（测试前记录）

- 原版 Desktop：`C:\Users\cyzhou\AppData\Local\Programs\ai.opencode.desktop`（2.4.2 Electron），运行中，服务 `127.0.0.1:28894`。
- 原版协议注册表：`HKCU\Software\Classes\opencode\shell\open\command` 默认值应为原版 `OpenCode.exe "%1"`。
- 记录原版关键文件 hash（`OpenCode.exe`、`resources\app.asar`）、原版 `~/.config/opencode/opencode.json` hash、28894 `/api/info` 返回版本 2.4.2。
- 记录 `%APPDATA%`/`%LOCALAPPDATA%`/`~` 下 opencode/rune 相关目录列表及 mtime；记录 HKCU `Software\Classes\opencode*`、`Software\Classes\AppUserModelId`、`Uninstall`、`Notifications\Settings` 等与 opencode/rune 相关项的基线。
- 记录 2.5.1 备份目录、486 会话源 DB 计数。

## 1. 文件/版本/校验

- `OpenCode-Portable` 顶层含：`OpenCodeStart.exe`、`OpenCode-Desktop.exe`、`OpenCode-Desktop.dll`、`opencode-cli.exe`、`opencode-cli.version`、`i18n/`、`notification-icon.png`、`LICENSE`、`THIRD_PARTY_NOTICES.md`、`README.md`、`VERSIONS.md`、`SHA256SUMS.txt`、`Restart-OpenCode.bat`、`Stop-OpenCode.bat`、`tools/`（含 `Stop-Portable.ps1`、`Restart-Portable.ps1`、`Update-Portable.ps1`、`Entry-Message.ps1` 等）、`docs/`、`data/`。
- 三 bat 入口（`install.bat`、`Restart-OpenCode.bat`、`Stop-OpenCode.bat`）均为**纯 ASCII、无 BOM、无 `chcp`、CRLF**（所有字节 < 0x80，首行 `@echo off`）；中文消息来自 `tools\Entry-Message.ps1`（UTF-8 with BOM PowerShell）；`Restart-OpenCode.bat`/`Stop-OpenCode.bat` 各自 3 处副本逐字节一致。
- 不得存在 2.5.1 Electron 残留（`resources/app.asar`、`locales/`、`chrome_*.pak`、`*.dll` 的 Electron 文件等）。
- `opencode-cli.version` == `2.6.7`；`OpenCode-Desktop.dll` FileVersion/ProductVersion == 2.6.7；`OpenCode-Desktop.exe --version` == `opencode-rune 2.6.7 (stable)` 与 `opencode-cli.exe --version` 输出 `opencode v2.6.7` 仅作为**启动后运行时验证**（由测试者运行 app exe）；`install.bat`/`Make-Portable.ps1`/`Update-Portable.ps1` 初始化/升级构建阶段**不执行任何安装器或 app exe**。
- 官方桌面 ZIP（`opencode-desktop-win-x64-v2.6.7.zip`）SHA256 `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8` / size 209,019,258 正确；`SHA256SUMS.txt` 自检 0 bad（排除 data/backup）；`VERSIONS.md` 含 `Source archive`（名称/URL/SHA256/size）字段且数值与实物一致（launcher/exe/dll/cli hashes/size）。
- `OpenCode-Desktop.exe` / `OpenCode-Desktop.dll` 与官方桌面 ZIP 解压结果（`build\opencode-2.6.7-stage`）的 `opencode-desktop.exe` / `opencode-desktop.dll` 字节一致（仅改名）。
- `opencode-cli.exe` 与官方桌面 ZIP 解压结果字节一致。

## 2. 启动与 UI（官方原版）

- 通过 `OpenCodeStart.exe` 启动（不是直接跑 exe）；10–25s 内出现原生窗口，标题 `OpenCode`，中文 UI，无控制台窗口，无错误弹窗。
- 截图证据（窗口可见、界面元素正常）。
- 版本检查（启动后运行时验证，非构建/升级阶段）：`opencode-cli.exe --version` / DLL / `opencode-cli.version` == 2.6.7；`/api/info` 返回 `version: 2.6.7` 且 `pid` 为当前 root 下 CLI。（`install.bat`/`Make-Portable.ps1`/`Update-Portable.ps1` 不执行安装器或任何 app exe。）
- 启动日志 `data\logs\launcher.log` 记录 root/port/env/pid，无错误。

## 3. 数据落点（全部在便携目录）

- 启动后检查 root 下生成：
  - `data\data\opencode\opencode.db`（+ wal/shm）、`log\opencode.log`
  - `data\config\opencode\service.json`（port+password）
  - `data\state\opencode\service.json`（注册 id/version/url/pid/password）
  - `data\rune\data\rune-opencode\opencode.sqlite`、`cli\<ver>-x64-<fp>\opencode-cli.exe`、`renderer-boot` 等
  - `data\home\AppData\Local\...`（GPU 缓存等）、`data\tmp\...`（Bun 临时）
  - 若有空闲运行，浏览器引擎在 `data\rune\state\co.anomaly.opencode\browser-engine`。
- 对比测试前后真实用户目录：`%APPDATA%`、`%LOCALAPPDATA%`、`%USERPROFILE%\.config|.local\share|.local\state|.cache` 下 opencode/rune/anomaly 目录无新增、无 mtime 变化（原版自身写入噪声单独说明，用路径归因）。
- 不写真实 `data\home` 之外的 `%TEMP%`（便携进程临时文件在 `data\tmp`）。

## 4. 原版 2.4.2 保护与注册表/快捷方式

- 原版 exe/asar/config hash 与基线一致；原版 28894 仍监听且 `/api/info` 版本 2.4.2；原版进程未被停止。
- `HKCU\Software\Classes\opencode\shell\open\command` 仍指向原版安装路径；`HKCU\Software\Classes\opencode-local` 等无新增；无新增 `AppUserModelId`/Uninstall/Notifications 相关键（对比前后快照）。
- 开始菜单/桌面快捷方式无新增 OpenCode/rune 项；桌面原有 `OpenCode.lnk` 保持原样。
- 便携版启动/停止/更新过程中不得出现 `opencode://` 重新注册。

## 5. 历史数据迁移（2.5.1 → 2.6.7）

- 交付 `OpenCode-Portable\data\data\opencode\opencode.db` 中：`session_v2` == 486、`session_message` == 68,320、`session_part` == 134,308（或明确记录 2.6.7 migration 后变化）；`migration` 行数 ≥ 80；`PRAGMA integrity_check` == ok。
- `data\config\opencode` 含原 `opencode.json`、`agents/`、`skills/`（与 2.5.1 备份一致）。
- `/api/session`（Basic Auth）返回数据，分页可取到历史会话；首条可为原置顶 `ses_dd8af...`；抽查大会话/小会话存在。
- UI 打开会话列表/打开一个旧会话可见内容（或至少 API 读会话消息成功）；新建会话并发送一条消息返回预期（如 `PORTABLE_OK`；若需网络/模型可用性失败，如实记录原因并用 API/本地 session 验证替代）。
- 重启（`Restart-OpenCode.bat` 运行中保存退出再启动，或 Stop → 再 Start）后历史会话仍在、计数不变、新增会话仍在。

## 6. 端口隔离 / 多副本 / 路径

- 单副本：便携服务监听端口 ∈ [28895, 28995]，≠ 28894；原版 28894 不受影响。
- 多副本：复制整个便携目录到第二路径（如 `build\test-2.6.7-copy\OpenCode-Portable` 或带中文/空格路径），同时启动两个副本：
  - 各自端口不同（均 ≠ 28894），两套 `service.json`/配置互不串连；各自 `/api/info` 的 pid 属于各自 root；
  - 停止其中一个副本不影响另一个（Stop-Portable 路径过滤）；
  - 若有独立数据，副本 B 会话数/DB 与 A 独立。
- 中文 + 空格路径启动成功（UI/进程/端口/数据正常）。
- 换盘符（F: 或测试盘可写路径）复制后启动成功，路径不影响功能。
- 最小 PATH（仅 `C:\Windows\System32;C:\Windows`）下通过 `OpenCodeStart.exe` 启动成功（不依赖 Node/Bun/npm/Go/Python）。
- 非管理员（当前用户）运行成功。

## 7. 启动器边界

- 首次（无注册）选择空闲端口并写 `{"port":N}` 到 `data\config\opencode\service.json`；启动后注册出现。
- 重启复用验证过的注册/端口（pid 存活、路径在 root 下、`/api/info` 验证通过）。
- 伪造/陈旧注册（错误 pid、错误密码、错误 version、过期 url）被隔离为 `service.json.stale-*` 并重新选端口；不会连接其它副本服务。
- 父环境存在 `OPENCODE_SERVER_URL`/`OPENCODE_CONFIG_DIR`/`XDG_*`/`RUNE_DIRS_ROOT` 等污染时，子进程仍使用便携路径；真实目录无写入。
- 启动器失败路径（如缺少 `OpenCode-Desktop.dll`/exe）写 `launcher.log` 并弹窗，不误杀其它 OpenCode 进程。

## 8. 停止 / 重启脚本

- 运行中执行 `Stop-OpenCode.bat`（根目录或便携目录内均可；或 `tools\Stop-Portable.ps1 -PortableRoot <root>`）：退出码 0；本 root 下 `OpenCode-Desktop.exe`/`opencode-cli.exe` 全部结束；端口释放；原版 2.4.2 进程/28894 不受影响。首次退出的后台提示由 UIA 自动点击 `background-notice-quit`（`stop_details` 为 `graceful-uia-quit`、`force_fallback=false`）；再次退出 `graceful-close`。
- `-WhatIf` 只列进程不停止（经 `Stop-OpenCode.bat -WhatIf` 透传）。
- 已停止状态下输出 `already-stopped` 且 exit 0。
- 多副本时只停指定 root。
- `Restart-OpenCode.bat`：未运行直接启动；运行中先优雅保存退出（含首次提示处理）再启动；停止失败则不启动新实例；未初始化时中文提示 exit 1；中文/空格路径与最小 PATH 正常，输出无 `not recognized`。
- **控制台编码验收**：必须在新开的默认 **CP936** 控制台（`Start-Process cmd.exe` 新控制台，内部 `chcp` 断言 936；不能用被切到 CP65001 的父控制台）重定向输出并分别按 CP936 解码，验证：无 `not recognized`/`不是内部或外部命令`、无命令回显（stdout 无 `@echo`/`if exist` 等）、已初始化/未初始化/init-done/init-failed 的 helper 中文消息可读、无 `'﻿@echo'` BOM 残留；bat 文件同时满足所有字节 < 0x80、无 BOM、CRLF。

## 9. 升级脚本（`tools\Update-Portable.ps1`；仓库根 `install.bat -Force`）

- 用本地 2.6.7 桌面 ZIP 对副本执行 `Update-Portable.ps1 -Version 2.6.7 -Zip <path> -Force`：
  - 退出码 0；`backup\program-<old>-<stamp>` 生成且含程序文件；`data` 不被修改（对比 marker/DB hash）；
  - 程序文件为 2.6.7 官方内容（改名映射正确），`OpenCodeStart.exe`/tools/docs/bats（`Restart-OpenCode.bat`、`Stop-OpenCode.bat`）保留，旧 Electron 文件（若测 2.5.1 升级场景）清理干净；
  - `SHA256SUMS.txt` 重新生成并自检通过；`VERSIONS.md` 更新为 `Source archive` 字段且根/包一致。
- 运行中执行升级被拒绝（非 0），不杀进程；停止后可升级。
- 校验失败（错误 ZIP/错误 hash）或旧 `-Installer` 参数被明确拒绝且不破坏原程序；回滚路径在代码中可验证（可注入坏 ZIP 或模拟失败记录证据）。
- 用 .NET `ZipFile` 直接解压官方桌面 ZIP（zip-slip 校验）；**不执行安装器/安装包 exe，也不执行解压出的任何 exe**；不写注册表/快捷方式，不依赖 7z/Node/asar patch。
- 仓库根 `install.bat -Force`（或 `-Version <ver> -Force`）只初始化/刷新、保留 data、不自动启动；完成后用 `Restart-OpenCode.bat` 启动；无 `Update-OpenCode.bat`。

## 10. 自动制作（`install.bat` / `Make-Portable.ps1`）

- 在脱离仓库的干净临时目录（仅复制根 `install.bat`/`Restart-OpenCode.bat`/`Stop-OpenCode.bat` 与 `dist\OpenCodePortableMaker.zip`，或模拟 `install.bat` 下载流程），在最小 PATH（仅 System32/Windows，无 Node/Python/Go/7z 在 PATH）下运行 `install.bat -Zip <本地 2.6.7 zip> -OutputDir OpenCode-Portable`（或直接 `powershell -File Make-Portable.ps1 -NoLaunch`）：
  - 生成完整便携目录，含全部官方文件/支持文件/data 骨架/SHA256SUMS（`_maker\Make-Portable.ps1` 解压，无 `init.bat`）；
  - `SHA256SUMS` 自检 0 bad（149 行，含 `tools/Entry-Message.ps1`）；
  - 生成后**不**自动启动（`install.bat` 始终传 `-NoLaunch`）；再用 `Restart-OpenCode.bat` 启动、`Stop-OpenCode.bat` 停止验证；在默认 CP936 新控制台验证 helper 中文消息与无回显/无 `not recognized`。
  - **不执行任何安装器/下载或解压出的 exe**：无安装器进程/UI，无 `.prestage` 目录；无 `-Zip` 时清空 `_maker` 后只下载 `_maker\downloads\opencode-desktop-win-x64-v2.6.7.zip`（不得出现 `.exe`）。
- `maker\payload` 与仓库 tools/docs/README/bats/launcher 同步一致（hash 对比）。
- `dist\OpenCodePortableMaker.zip` 内容完整（16 entries）且与 `maker\` 一致（含 `payload\Restart-OpenCode.bat`、`payload\Stop-OpenCode.bat`、`payload\tools\Restart-Portable.ps1`、`payload\tools\Entry-Message.ps1`），大小/SHA256 记录在 `dist\README.md`；`install.bat` 逻辑（只初始化：缺 `_maker\Make-Portable.ps1` 时取 maker zip，始终 `-NoLaunch`；已初始化且无参数只提示不重建、不启动）无回归；未初始化时 `Restart-OpenCode.bat`/`Stop-OpenCode.bat` 中文提示 exit 1。
- maker 的 `-DataFrom` 从 2.5.1 便携目录迁移：data/config+data/data 复制、可选 desktop seed、备份与 -Force 更新不丢数据；从 2.6 复制（若有）也合理。
- 不依赖 7z/Node/Python 的构建流程。

## 11. 文档与仓库

- README/VERSIONS/docs 已更新到 2.6.7，不再错误声称 Electron/app.asar/14 字节补丁/7z 必需。
- 仓库 git 状态清晰：无大二进制/构建中间产物误入（dist maker zip 除外，原本允许）；2.5.1 tag `v2.5.1` 存在；2.6.7 提交并打 tag `v2.6.7` 后 push（由总控收尾）。
- 未验证项/限制如实记录（U 盘实体、首次浏览器引擎需联网下载等）。

## 12. 证据要求

- 每个测试项给出：命令、退出码、关键输出、路径/截图/JSON 摘录；区分已实测/仅源码确认/未验证。
- 新增会话 prompt 若无法走模型网络，需给出替代证据并说明。
