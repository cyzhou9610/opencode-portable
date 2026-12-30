# OpenCode Desktop 2.6.7 Windows 便携版 — 验收测试报告

日期：2026-12-29
对应计划：`docs/dev/PLAN-2.6.7.md`、`docs/dev/TEST_PLAN-2.6.7.md`
最终交付：`D:\code\opencode-portable\OpenCode-Portable`（另有 `F:\OpenCode-Portable` 2.6.7 副本）

## 1. 验收结论

**PASS（无阻塞项）**。两轮独立 reviewer 验收 + 总控最终核验均通过。

- 第一轮 reviewer 结论：**PASS**（全量验收，无阻塞项；提出 8 条低风险/文档建议）。
- 按建议修复后，第二轮由**新 reviewer 会话**独立复验：**PASS**（无阻塞项；剩 3 条纯文案/外观级建议）。
- 总控最终核验：D:/F: 双盘、原版 2.4.2 保护、基线 hash/注册表/协议/28894 服务全部一致。
- 最新追加 `service.json` 字段保留修复（远程访问/配对与密码重启不丢）已通过 `go test` 与 scratch 副本实测，见第 5 节末条。
- 2026-12-30 插件/扩展数据补齐修复（`pet-status`、历史附件、browse 配对数据、`-DataFrom`/`migrate.py` 插件路径）已由全新 reviewer 会话独立验收 **PASS**（无阻塞项），见第 7 节；最新最终产物值以第 7.4 节为准。

## 2. 最终产物关键值

| 项目 | 值 |
| --- | --- |
| 目标版本 | 2.6.7（源码 tag `v2.6.7`，commit `e78283a2217c8c7501c5b45a4687ab1781f8e8c2`） |
| 官方桌面 ZIP（Source archive） | `opencode-desktop-win-x64-v2.6.7.zip`，209,019,258 bytes，SHA256 `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`（直接解压；不运行安装器/任何 exe） |
| `OpenCodeStart.exe` | 5,156,864 bytes，SHA256 `882839BABEA6747B6F4B2C3896DD1060E428ED86D424793FFAD513FEF13725E4` |
| `OpenCode-Desktop.exe` | 343,432 bytes，SHA256 `660FF1DA85E1B54B0520412613BDB7A7B9E60871D352DAE731DA25F560AD0283`（官方 thin loader 仅改名） |
| `OpenCode-Desktop.dll` | 167,098,248 bytes，SHA256 `416C744C9722356DEE1B3168D9825300A37ED3525D3ED06838493D57AF6A4C1D`（官方 2.6.7 仅改名） |
| `opencode-cli.exe` | 273,401,224 bytes，SHA256 `28499B3E75EACB560F2C0DDFA83426A74AA9341B5EE589416ADAF69CE6A229BB` |
| `opencode-cli.version` | `2.6.7` |
| `SHA256SUMS.txt` | 149 行，自检 0 bad（排除 data/backup/自身/pycache）；文件 SHA256 `2E3B57BC356D958CF26DBA9647082E091C68BC71F9CBB7DC11F69406DA093743`（2026-12-30 修复后最新值；修复前该轮为 `0A797218...A8220B`，见 §7.4） |
| `VERSIONS.md` | 根与便携包一致；SHA256 `FEFDD7589631B30799326C96669EEE33A9FB5CE232B5A894B8ED5951D90886D2` |
| `opencode.db` | SHA256 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`；`integrity_check=ok`；`session_v2=486`、`session_message=68,320`、`session_part=134,308`、`migration=80` |
| `dist\OpenCodePortableMaker.zip` | 2,290,777 bytes，SHA256 `4645E24040DF02E6B0F804A65C2FE4AD6C865B5BB1F29506562A86F63B7D28B6`（16 entries；2026-12-30 修复后最新值，修复前该轮为 2,302,490 bytes / `69A794A3...A0487`，见 §7.4） |
| 旧 2.5.1 备份 | `D:\code\opencode-portable\backup\OpenCode-Portable-2.5.1`；`F:\OpenCode-Portable-2.5.1` |

## 3. 第一轮独立 reviewer 验收（全量）

测试对象为最终交付包（只读）的完整副本 `build\review-2.6.7\copy1`、`copy2`（中文+空格路径）等，证据保留在 `build\review-2.6.7\evidence\`。

> 注：第 3/4 节为历史 reviewer 轮次记录，其中的 147 行 / 2,286,412 bytes / `182FDD...` / 16 entries、旧 `--stage`/安装包 exe 执行/`-Installer` 参数与旧 VERSIONS `Installer` 字段等均为当时历史值/历史做法；当前最终方案为官方桌面 ZIP 直接解压（不执行安装器/任何 exe）；2026-12-30 修复后的最新最终值见第 2 节与第 7.4 节（149 行 / 2,290,777 bytes / `4645E240...28B6` / 16 entries；`SHA256SUMS.txt` 文件 SHA `2E3B57BC...93743`）。

| 验收项 | 结果与关键证据 |
| --- | --- |
| 产物/代码完整性 | PASS：147 条 SHA 0 bad / 0 extra；官方 stage exe/dll/cli/i18n 与交付逐字节一致；`opencode-rune 2.6.7 (stable)`、`opencode v2.6.7`、DLL 2.6.7；`go test` 14 项 PASS；从源码重建 Launcher 哈希完全一致；无 Electron/asar/7z 残留 |
| 2.5.1 数据迁移 | PASS：最终 DB（只读查询）`integrity ok`、486/68,320/134,308、migration 80、新表存在；`data\config` 80 文件与 2.5.1 备份 hash 全等；data 仅 config/data，无运行期残留；旧 2.5.1 备份完整 |
| 副本启动/UI/新会话 | PASS：`OpenCodeStart.exe` 启动；窗口标题 `OpenCode`、中文 UI（截图）；`/api/info` 2.6.7、PID 属副本 root、端口 28895≠28894；数据全部落副本 root；真实 AppData/home 无新增（仅原版本会话自身噪声）；`/api/session` 分页 6 页共 486 条；历史 `ses_dd8af…` 消息可读；新建会话发 prompt 返回 `PORTABLE_OK`（succeeded）；重启后历史+新会话仍在 |
| 停止/注册表/原版保护 | PASS：Stop-Portable exit 0、0 进程、端口释放；`-WhatIf` 不停止；已停止输出 already-stopped；注册表 before/after 相同（仅 Classes\opencode，协议仍指原版）；无新快捷方式；原版 exe/asar/config hash 不变、28894 仍 2.4.2 / pid 20864 |
| 隔离/路径/最小 PATH/陈旧注册 | PASS：双副本同时运行 28895 vs 28896（副本 B 为中文+空格路径），数据/service/会话互不串；停 A 不影响 B；最小 PATH + 污染环境变量（OPENCODE_*/XDG_*/RUNE_DIRS_ROOT 指向 decoy）启动成功且 decoy 未创建；指向原版 28894 的伪造注册与指向另一副本的注册均被隔离为 `service.json.stale-*` 并重新选端口；C: 临时路径也通过；缺 exe/dll 失败路径写日志+弹窗、不误杀原版 |
| Update-Portable.ps1 | PASS：副本 `-Force` 升级 exit 0（11.3s），备份生成、data 0 变化、launcher/tools/docs 保留、SHA 147 行 0 bad；运行中拒绝 exit 1 不杀进程；已最新 up-to-date exit 0；错误安装包 exit 1；回滚注入测试（VERSIONS.md 只读）自动 rollback 后全量 manifest 与升级前一致 |
| maker zip / install.bat / build.ps1 / DataFrom | PASS：zip 16 entries 与 maker 磁盘 hash 全同；干净目录最小 PATH 跑 `init.bat -Installer <本地> -OutputDir <scratch> -NoLaunch` exit 0（12.6s）、输出 147 条 0 bad、骨架齐全；输出启动+Stop 实测通过；`install.bat` 带参/无参分支通过；`build.ps1 -PortableDir <scratch>` exit 0；`-DataFrom` 从 2.5.1 备份迁移 486/68320/134308/migration75，`-Force -DataFrom` 先备份再保持数据一致 |
| 文档/仓库/清理 | PASS：文档为 2.6.7（Electron/asar/7z 仅历史或否定句提及）；`git status` 仅预期改动；测试进程 0、原版进程集合与 hash 不变、最终包未被修改 |

第一轮提出的低风险项已修复：Update 的 VERSIONS 字段补齐、SHA 排除 pycache、启动器隔离同秒冲突与失败中止、`install.bat` 最小 PATH PowerShell 回退、`.gitignore` 允许跟踪 `maker/payload/OpenCodeStart.exe`、文档 75→80 措辞、旧测试 fixture 去 patch-asar/7z。

## 4. 第二轮全新 reviewer 复验（修复后）

| 项 | 结果与证据 |
| --- | --- |
| 启动器修复 | PASS：`go test -count=1 -v ./...` 16/16 PASS；从源码重建 5,145,600 bytes / `E507...2B88`，三处副本一致，无旧 `0E8E196C` 引用；`TestQuarantineServiceRegistrationUsesUniqueNames`、`TestPrepareServicePortQuarantineFailureReturnsError` 通过；实机副本植入陈旧注册被隔离为 `service.json.stale-20261229T083509.409070200-11008`（纳秒+PID），新端口 28895、api 2.6.7、Stop exit 0/0 进程；隔离失败路径在启动 app 前 `fatal()` |
| Update-Portable 修复 | PASS：副本含 dummy `tools\__pycache__\x.pyc`/`stray.pyc`，`-Force` exit 0（11.97s）；生成 backup 不含 data；前后 4367 文件仅 `SHA256SUMS.txt`/`VERSIONS.md` 变化 + backup 新增，data/launcher/tools/docs 全部未变；SHA 147 行 0 bad 且 pycache 条目 0；VERSIONS 与 maker 字段一致（Source commit/Installer URL/SHA/size/exe/dll/cli/launcher）；up-to-date、坏安装包、运行中拒绝、非便携根均符合预期；临时目录自动清理 |
| 最终包完整性/隔离 | PASS：顶层 17 项齐全；各哈希/大小与 VERSIONS 一致；官方 stage 字节一致；SHA 147 0 bad；VERSIONS 与根相同；data 仅 config/data、无 service.json/运行期目录；DB `integrity ok`、486/68320/134308/80、SHA `F5BE...E7261`；旧 2.5.1 备份只读校验 75 migration；无 Electron/7z/asar 残留；文档一致 |
| Maker zip/payload/repo | PASS（历史轮次当时值）：zip 2,286,412 bytes `182FDD09...D33F15` 与 dist README 一致，16 条目逐条与 maker 磁盘 hash 一致；`maker\payload\OpenCodeStart.exe` 已不被 gitignore 忽略；payload tools/docs/README 与仓库/最终包同步；`tests\t2_update_fixture.py` 改造后运行成功；`git status` 仅预期变更 + 4 个待提交新文件；无 scratch 误入 |
| 原版保护/清理 | PASS：原版 exe `D61FB68E...74313`、asar `A708A3E7...D8E4B`、7 个 OpenCode + 1 个 CLI 进程 PID 不变；协议注册表指向原版；快捷方式无新增；最终包全程只读；scratch 删除、进程 0 |

第二轮剩余非阻塞建议（纯文案/外观，不影响功能）：
1. `PortableLauncher/README.md`、`build/portable-README.md` 对隔离文件名的描述仍写 `service.json.stale-<timestamp>`，实现已是 `service.json.stale-<纳秒时间戳>-<pid>[-<suffix>]`。
2. `docs/BACKUP.md` 的 SHA256SUMS 排除清单未显式提到 `__pycache__`/`*.pyc`（`build/portable-README.md` 已写）。
3. （历史轮次建议）VERSIONS 的 `Installer` 字段现已统一为 `Source archive` / `Source archive URL` / `Source archive SHA256` / `Source archive size`，maker 与 Update-Portable 输出一致（2.6.7 均为 `opencode-desktop-win-x64-v2.6.7.zip`）。

## 5. 总控最终核验（D:/F: 双盘）

- **F: 盘实测**：旧 `F:\OpenCode-Portable`（2.5.1）移至 `F:\OpenCode-Portable-2.5.1`；新 2.6.7 复制到 `F:\OpenCode-Portable`（4365 文件）。通过 `F:\OpenCode-Portable\OpenCodeStart.exe` 启动：Desktop 进程 `F:\OpenCode-Portable\OpenCode-Desktop.exe`、CLI 进程在 `F:\OpenCode-Portable\data\rune\data\rune-opencode\cli\2.6.7-x64-28499b3e75ea\`、端口 28895、`/api/info` 2.6.7 / path F:、窗口标题 `OpenCode`；`/api/session` 首页 50 条、首条 `ses_dd8af1327ffeDkPVQ31l8CakC9`；`Stop-Portable.ps1` exit 0 / 0 残留 / 28894 原版仍监听。
- 清理 F: 运行期数据后：`data` 仅 `config`、`data`；DB SHA 仍 `F5BE...E7261`、integrity ok、486/68320/134308/migration80；`SHA256SUMS` 147 行 0 bad（F: 历史轮次当时值，本次未同步 F:；D: 当前 149 行）。
- **D: 最终包**核验未被测试改动（`OpenCodeStart.exe` 为当时值 `E507...2B88`，当前最终为 `882839BA...725E4`；DB `F5BE...E7261`、`data` 仅 config/data）。
- **原版基线**对照：`OpenCode.exe` `D61FB68E...74313`、`app.asar` `A708A3E7...D8E4B`、`~/.config/opencode/opencode.json` `5196E28B...FE10C2` 与基线一致；`HKCU\Software\Classes\opencode\shell\open\command` 仍为原版；28894 `/api/info` = 2.4.2 / pid 20864。
- 总控自验 `docs`/SHA/DB 独立脚本与 artifact hash 全部一致；无测试进程残留。
- **入口/脚本收尾（三 bat 设计，历史开发自测轮次；时长等为当时记录，当前最终值见下一条）**：根入口收敛为 `install.bat`（只初始化，始终以 `-NoLaunch` 调用 `Make-Portable.ps1`；已初始化且无参数只提示不重建）、`Restart-OpenCode.bat`（未运行直接启动；运行中先保存退出再启动）、`Stop-OpenCode.bat`（只停止，支持 `-WhatIf` 等透传）；同步到 `maker\payload` 与最终包 `OpenCode-Portable`，删除 `Update-OpenCode.bat`、`maker\init.bat`、`maker\Make-Portable.bat`、`Start-OpenCode.bat`。`tools\Stop-Portable.ps1` 增加优雅保存退出（`CloseMainWindow` → UI Automation 仅针对该 PID 点击 `background-notice-quit` → 超时才 `Stop-Process -Force`；JSON 增加 `stop_details`/`graceful`/`force_fallback`），新增 `tools\Restart-Portable.ps1`。在干净中文+空格路径 scratch 副本（最终包副本 486 会话 + 重建 zip 新包）、最小 PATH（仅 System32/Windows）下实测：`Restart-OpenCode.bat` 仓库根模式与便携根模式无运行实例时直接启动（`/api/info` 2.6.7、端口 28895、窗口 `OpenCode`、28894 仍 pid 20864）；运行中重启 exit 0（12.8–13.7s；首次退出提示经 UIA 自动点“退出” `graceful-uia-quit` 2.56s，再次退出 `graceful-close` 0.14s，`force_fallback=false`；旧 PID 全退、新 Desktop+CLI 启动；486 会话 DB `F5BE...E7261` 字节不变、integrity ok/486/68320/134308/80）；CLI-only 残留场景检测 1 进程并重启成功；`Stop-OpenCode.bat` 便携根/仓库根模式真实停止 exit 0 / 0 进程（首次 UIA 优雅、再次 `graceful-close`，`-WhatIf` 透传 exit 0 且不停止）；未初始化时三个 bat exit 1、中文提示、不建目录；已初始化无参 `install.bat` 仅提示不重建；重建 zip 全新初始化 `install.bat -Installer <本地 2.6.7> -OutputDir OpenCode-Portable` exit 0/13.4s（`_maker\Make-Portable.ps1` 解压、无 `init.bat`、不启动、包内仅 Restart/Stop bat、SHA 149 条），再 Restart/Stop 通过；`install.bat` 失败分支 exit 1。最终包：`SHA256SUMS.txt` 149 行 0 bad（文件 SHA256 `572C9B5D4EFED690D2EF89F8150EF57B6D47DD5C24788AD9D0329525769B0383`），DB `F5BE...E7261`，data 仅 config/data，`VERSIONS.md` 根与包一致且 Notes 已更新为新三 bat 文案（SHA256 `52B8906AB67D225A4E87D3FEEABA56F5A686F3A133ED4686221C3C28D8493324`），launcher/官方文件 hash 未变，`dist\OpenCodePortableMaker.zip` 2,295,761 bytes / `9453...523F` / 16 entries 与 maker payload 逐条一致。
- **reviewer 复验阻塞项修复：CP936 控制台（历史轮次；当时参数名 `-Installer` 现已被 `-Zip` 取代；当前最终值见下一条）**：上一轮 UTF-8 BOM bat 在默认 CP936 控制台仍失败（`'﻿@echo' 不是内部或外部命令`、命令回显、中文被拆行），当时只因测试控制台已被切到 CP65001 才看似正常。最终：`install.bat` + 根/payload/包 `Restart-OpenCode.bat`/`Stop-OpenCode.bat` 共 7 份 bat 全部为纯 ASCII、无 BOM、无 `chcp`、CRLF（字节均 <0x80，首行 `@echo off`；类型副本一致：install `BF33F17C...`、Restart `F8F79CFF...`、Stop `F23860D0...`）；新增 `tools\Entry-Message.ps1`（UTF-8 BOM PowerShell）输出中文 `install-already`/`not-initialized`/`init-done`/`init-failed`/`start-failed`/`stop-failed`，bat 用绝对路径 PS 回退调用，helper 缺失退回 ASCII 英文；`Restart-Portable.ps1`/`Make-Portable.ps1` 输出编码改为默认 OEM（CP936）。**在 `Start-Process cmd.exe` 新开的默认 CP936 控制台**（`chcp` 输出断言 936）+ 最小 PATH + 中文/空格 scratch，重定向输出按 CP936 解码：所有用例无 `not recognized`/`不是内部或外部命令`、无命令回显/`'﻿@echo'`、stderr 为空；已初始化 `install.bat` exit 0 三行中文完整且文件未变/0 进程；`Stop-OpenCode.bat`/`Restart-OpenCode.bat` 未初始化 exit 1 中文完整、不建目录；`install.bat` 失败分支 exit 1 且 `初始化失败（退出码 1）` 可读；重建 zip（16 entries、2,295,761 bytes、`9453E94D...523F`）全新 init exit 0/14.6s（无 `init.bat`、仅 Restart/Stop bat、含 Entry-Message.ps1、不启动、SHA 149/0 bad）；`Restart-OpenCode.bat` 无实例启动 exit 0（API 2.6.7、端口 28895、窗口 `OpenCode`）、首次提示下重启 exit 0/16.8s（旧 PID 全退、新 PID 起、API 2.6.7）；新副本首次 `Stop-OpenCode.bat` 优雅 `graceful-uia-quit` 2.68s/`force_fallback=false`/exit 0/0 进程/DB `F5BE...E7261` 不变，`-WhatIf` exit 0/`what-if`/进程保留；`-Bogus` 失败分支 exit 1 且 `停止失败（退出码 1）` 可读。最终：SHA256SUMS 149 行 0 bad（文件 `572C9B5D...0383`）、VERSIONS 根==包 `52B8...3324`、launcher `E507...2B88`、DB `F5BE...E7261` 未变、zip 16 entries 2,295,761 bytes `9453E94D...523F`（0 mismatch）。

- **官方桌面 ZIP 直接解压（受限安装机器修复，已复测）**：旧 2.6 maker/update 通过 `--stage --dir` 执行官方安装器 exe 并执行 staged `opencode-desktop.exe --version` / `opencode-cli.exe --version`，在禁止安装/运行安装器的机器上失败；2.5.1 的 7z 解包不运行安装器所以可用。最终：`maker\Make-Portable.ps1` / `tools\Update-Portable.ps1` / `build.ps1` 改为官方桌面 ZIP 直接解压（`-Zip`；2.6.7 pinned `opencode-desktop-win-x64-v2.6.7.zip` 209,019,258 bytes / `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`；其它版本用 update feed `metadata.targets["windows-x64"]` 仅版本匹配时或本地 `-Zip`），.NET `ZipFile` 解压（zip-slip 校验），只做元数据/pinned 程序 SHA256 校验，**不执行安装器/安装包 exe，也不执行解压出的任何 exe**；源码审计无 `--stage`/`prestage`/`opencode-desktop-win-x64-v2.6.7.exe`/`--version` 执行（仅保留 launcher 启动与运行时 Stop/Restart 调用）。`VERSIONS.md` 使用 `Source archive` / `Source archive URL` / `Source archive SHA256` / `Source archive size`（根==包 `52B8906AB67D225A4E87D3FEEABA56F5A686F3A133ED4686221C3C28D8493324`）。在默认 CP936 新控制台 + 最小 PATH + 中文/空格 scratch 实测：`install.bat -Zip <本地 zip> -OutputDir OpenCode-Portable` exit 0/14.8s，无命令回显/`not recognized`/stderr，无启动进程，包 149 行 0 bad（SHA256SUMS 文件 `572C9B5D4EFED690D2EF89F8150EF57B6D47DD5C24788AD9D0329525769B0383`），程序文件与官方 stage 逐字节一致（exe `660F...0283`、dll `416C...4C1D`、cli `2849...29BB`），无新 `.prestage` 目录、原版进程集合不变；无参 `install.bat -OutputDir OpenCode-Portable` 自动下载 exit 0/23.1s，`_maker\downloads` 仅 `opencode-desktop-win-x64-v2.6.7.zip`（209,019,258 bytes，无 exe），包 149/0 bad；新包 `Restart-OpenCode.bat` exit 0（API 2.6.7、端口 28895、窗口 `OpenCode`），`Stop-OpenCode.bat` 首次 `graceful-uia-quit` 2.75s/`force_fallback=false`/0 进程，DB 新建 integrity ok；最终包副本 `Update-Portable.ps1 -Version 2.6.7 -Zip <本地 zip> -Force` exit 0，VERSIONS `Source archive` 字段、SHA 149/0 bad、backup 生成、data/DB `F5BE...E7261` 与 launcher `E507...2B88` 不变、临时目录清理；`-Installer` exit 1 明确拒绝、坏 zip exit 1 `desktop ZIP SHA256 mismatch`。最终包：`SHA256SUMS.txt` 149 行 0 bad、DB `F5BE...E7261`、launcher `E507...2B88` 未变、`VERSIONS.md` 根==包 `52B8...3324`、zip 16 entries 2,295,761 bytes `9453E94DAB8A0679A74E9F0703DCF85F94CCA1BCCBCFC058F4651EF5C42C523F`（0 mismatch）；28894 原版未动。

- **feed 版本校验修复（reviewer 复检）**：`tools\Update-Portable.ps1` 的本地变量 `$targetVersion` 与参数 `$TargetVersion` 大小写不敏感同名，导致 feed 版本不匹配检查失效；已重命名为 `$feedVersion`（Make-Portable 同步改同名），3 处 `Update-Portable.ps1` 一致（SHA256 `11A30331E349199FB11010E98525C879F8925BE1C1EF8495A179BBA48356E3BD`；parse 0 errors）。scratch 副本实测：`-Version 2.6.8 -Zip <dummy/evil zip> -Force` exit 1，先警告 2.6.8 无 published SHA256/size（feed 2.6.7 != 2.6.8）后 ZIP 校验失败（非 `expected c5194e...`）；`-Version 2.6.8` 无 `-Zip` exit 1 明确错误、不下载 2.6.7、不改包；`-Version 2.6.7 -Zip <local zip> -Force` exit 0、backup 生成、data/DB `F5BE...E7261` 与 launcher `E507...2B88` 不变、VERSIONS `Source archive`、SHA 149/0 bad；`-Installer` 仍明确拒绝。最终：zip 16 entries 2,295,761 bytes / `9453E94D...523F`、SHA256SUMS 149 行 0 bad（文件 `572C9B5D...0383`）、VERSIONS `52B8...3324`、DB/launcher 未变；`tests\t2_update_fixture.py` 与 `TEST_PLAN-2.6.7.md` 文案已同步。

- **`data\config\opencode\service.json` 字段保留修复（远程访问/配对设置与密码关闭重开/重启不丢；该轮最终，后续修复后的最新最终值见 §7.4）**：旧 `PortableLauncher\main.go` 在选端口后直接写 `{"port":N}`，会清空 `remote`/`remoteAccepted`/`password` 等字段。现新增 `writeServiceConfigPort`：读取现有配置 JSON 对象，保留全部字段（`remote`/`remote.route`、`remoteAccepted`、`password`、`hostname`、`cors`、`env`、`disabled` 及未知字段）并仅更新 `port`，输出格式化 JSON+换行，同目录临时文件+重命名写入（0644）；缺失/空/坏 JSON/数组/null/标量/尾随垃圾时写 `{"port":N}`。`prepareServicePort` 在 28895–28995 内优先复用原配置中当前空闲的 `port`（测试绑定），否则 `findFreePort`；注册校验/隔离/单实例逻辑不变；日志记录保留字段/端口。`PortableLauncher\build.ps1` 的相对 `-OutputPath` 改为在 `Push-Location` 前按调用目录解析；`PortableLauncher\README.md`、`build\portable-README.md`、根 `README.md` 及 payload/最终包 README 已更新字段保留行为。单测（`go test -count=1 -v ./...` 全部 PASS）：保留全部字段含未知字段并只改 port、缺失/空/坏 JSON/数组/null/标量/尾随垃圾→纯 port、`prepareServicePort` 保留 remote/password 且优先复用原空闲端口、原端口被占用时改选新端口并保留字段。scratch 副本（最终包复制到中文+空格路径 `...\Temp\opencode\svcpersist 中文 空格\OpenCode-Portable`）实测：首次 `Restart-OpenCode.bat` 启动生成 28895+密码、`Stop-OpenCode.bat` exit 0/0 进程；注入 `remote:{"route":"testroute"}`、`remoteAccepted:true`、`env:{"PAIR_TEST":"1"}`、`cors:["http://example.test"]` 及 `disabled`/未知字段后连续两轮重启：配置/注册密码保持原值、字段逐项保留、注册 `url` 端口 28895、`/api/info` 用注册密码与配置保存密码 Basic Auth 均 200（2.6.7）、stop exit 0/0 进程；另设 `hostname:"127.0.0.1"`（合法绑定地址）启动验证 `hostname` 保留、`/api/info` 返回 `urls` 含 `http://127.0.0.1:28895` 与 remote 路由 `https://testroute....opentunnel.xyz`、API 200、stop exit 0/0 进程；`launcher.log` 记录 `preferring existing service config port=28895 (currently free)` 与 `preserved existing config fields: cors,disabled,env,hostname,password,remote,remoteAccepted,unknownField; remote=true password=true`。最终值：launcher `OpenCodeStart.exe` 5,156,864 bytes / SHA256 `882839BABEA6747B6F4B2C3896DD1060E428ED86D424793FFAD513FEF13725E4`（build/maker payload/最终包三处一致，`maker\payload\OpenCodeStart.exe` 同步）；`VERSIONS.md` 根==包 SHA256 `FEFDD7589631B30799326C96669EEE33A9FB5CE232B5A894B8ED5951D90886D2`；`SHA256SUMS.txt` 149 行 0 bad（文件 SHA256 `0A797218AB1969F85BF3345053C8583A5F83FF54C97889CCC0037F6292A8220B`）；`dist\OpenCodePortableMaker.zip` 16 entries、2,302,490 bytes、SHA256 `69A794A349BCDAA6D390F81600CBC7662D79AE5415B86488590093D41AEA0487`（条目 vs maker 磁盘 0 mismatch）；最终包 data 仅 config/data、DB `F5BE...E7261` 未变；无测试进程/scratch 残留。

## 6. 未验证项 / 限制

1. **U 盘实体运行未测**：本机无可用 Removable 设备；已实测 D:、F: 不同盘符 + 中文/空格路径 + C: 临时路径。
2. 浏览器/Office 引擎首次空闲时按需下载（本机实测约 800 MB，落在 `data\rune\state\co.anomaly.opencode\browser-engine`）；交付包已清理运行期目录，首次使用浏览器类功能需联网。
3. 首次启动会把 bundled CLI 复制到 `data\rune\data\rune-opencode\cli\<ver>-x64-<fp>\`（约 273 MB）。
4. `RUNE_DIRS_ROOT` 是官方隔离/测试钩子，未来大版本可能改变；固定 2.6.7 已记录兜底。
5. `Update-Portable.ps1` 只对 2.6+ 便携根生效；2.5.1 Electron 根升级需用 `install.bat -DataFrom` / `maker\Make-Portable.ps1 -DataFrom` 新建 2.6.7 包。
6. 非常大的历史会话（数千 parts）UI 预览可能较慢，数据完整。

## 7. 插件/扩展数据补齐修复追加验证（2026-12-30）

对应计划：`docs/dev/PLAN-2.6.7-plugin-data-fix.md`。修复范围：D:/F: 交付包补齐 `pet-status` skill / 291 个历史附件 / browse 配对数据；`Make-Portable.ps1 -DataFrom` 复制 `data\cache` 并校验插件关键路径；`migrate.py` 迁移 browse 并输出 `extensions`/`browse` 摘要；文档与 maker zip/最终包同步。

### 7.1 数据对账

| 项 | 证据 |
| --- | --- |
| 交付包 D:/F: `data` | 各 **4513 文件**（修复前 4217）；`config\opencode` 82（`skills` 78 含 `pet-status` 2 文件）、`data\opencode` 4428（`snapshot` 4134 + `shell` 281 + `tool-output` 10 + `opencode.db`/`-wal`/`-shm`）、`data\browse` 3；`data` 顶层仅 `config`、`data`，无 `service.json`/`rune`/`cache`/`state`/`home`/`tmp`/`logs` |
| `pet-status`（D/F 与原版逐字节一致） | `SKILL.md` 9,592 bytes / `FB982981D58A8D6B9513F42088394A5D2E9BC4DDDC45FA314FACC1C1D54F57B7`；`scripts\pet_status.cjs` 41,230 bytes / `08D096F406F31A37BE25F98568D85F5648BEC75E238CAD18C384060E35D92A31` |
| 历史附件（来自 2.5.1 备份，逐字节一致） | `shell\` 281 文件（484,299 bytes）、`tool-output\` 10 文件（1,412,797 bytes） |
| browse 配对数据（来自原版 `~/.local/share/browse`） | `browsers.json` 124B `99CF2A4003380688DFF009703E4840FE4F55E5FF853763FE202595690B6B6AA4`；`browser-tokens.json` 281B `893C2435D8BD2D750BD31DA2CCF3494A1025544733443AB5450CD730BBA2CD0E`；`relay-token` 44B `7B6FCC397EE9D4A7D924BB85ACDF32547F9037B5621FCADDE33AF883AFC5AE95`；未复制 `browser-tokens.lock`、`relays/`、`~/.config/browse/settings.json`、`~/.local/state/browse` |
| 旧 2.5.1 备份对账 | 备份 `data` 4509 文件；除 DB/WAL/SHM 外 4506 个在新包全部存在；4505 个哈希一致；唯一差异为旧 `data\data\browse\relay-token`（`9C855B02...701E7`）被原版当前 `relay-token`（`7B6FCC39...C5AE95`）替代（按任务要求从原版复制，旧备份未改） |
| D/F 一致性 | 整包各 4663 文件，D-only=0 / F-only=0；仅既有的 `data\data\opencode\opencode.db-wal` / `-shm` 内容不同（未改动；主库哈希相同） |
| DB | D/F `opencode.db` 998,195,200 bytes / `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`；`PRAGMA integrity_check=ok`；`session_v2=486`、`session_message=68,320`、`session_part=134,308`、`migration=80`（immutable=1 只读查询，查询前后 db/wal/shm 哈希不变） |
| 备份 | `backup\pre-plugin-fix-20261230\manifest.json`（`overwritten_files=0`，受影响路径修复前均为空/不存在，未覆盖任何现有文件） |

### 7.2 `-DataFrom` 合成源实测

- 合成源 21 文件，含 `data\config\opencode\plugins\demo\{plugin.toml,plugin.json}`、`plugins-override\override.json`、`skills\pet-status\...`、`agents\developer.md`、`cli.json`、`data\cache\opencode\node_modules\x\index.js` + `package.json`、`data\data\browse\3 文件`、`data\data\opencode\{shell 2,tool-output 1,snapshot 1}`、`data\rune\data\rune-opencode\plugins\...`、`data\rune\data\rune-opencode\cli\should-not-copy.txt`、`data\rune\config\rune-opencode\plugins-override\...`、`data\desktop\seed.txt`。
- `Maker\Make-Portable.ps1 -Zip build\downloads\opencode-desktop-win-x64-v2.6.7.zip -DataFrom <synth> -OutputDir <scratch> -NoLaunch`：exit 0（13.8s），日志 `Copied data\cache ... : 2 file(s)`、`Verified data\config\opencode\plugins : 2 file(s)` / `plugins-override : 1` / `skills : 2` / `agents : 1` / `cli.json : 1` / `rune\data\rune-opencode\plugins : 1` / `rune\config\rune-opencode\plugins-override : 1` / `data\browse : 3` / `data\opencode\shell : 2` / `data\opencode\tool-output : 1`、`DataFrom verification passed: 10 path(s) checked`、`Published package self-check passed: 149 entries`。目标文件全部存在，`cli` 排除、`desktop` seed 在 2.6 源下不复制、无 `service.json`。
- 负向：删除目标 `data\data\opencode\tool-output\out.txt` 后调用提取的 `Test-DataFromPaths`，抛出 `DataFrom verification failed for data\data\opencode\tool-output : source has 1 file(s), target has 0`。
- `-Force -DataFrom`：2.5.1 式源（含 `data\desktop`、无 `rune`）首次 exit 0 且 seed 复制；再以含 `data\cache`/plugins/browse 的源 `-Force -DataFrom` exit 0，cache/插件/browse 写入、seed 保留、`backup\maker-20261230-122452\data` 生成、校验 149 条；scratch 已删除。

### 7.3 `migrate.py` 测试

- `python tests\t2_test_migrate.py` exit 0：PASS `dry-run + migration + force + schema detection`。fixture 含 `.config/opencode/plugins/demo/{plugin.toml,plugin.json}`、`plugins-override/override.json`、`skills/pet-status/{SKILL.md,scripts/pet_status.cjs}`、`cli.json`、`.local/share/browse/{browsers.json,browser-tokens.json,relay-token,browser-tokens.lock,relays/19988/tabs.json,runtime-extra.txt}`、`.config/browse/settings.json`、`.local/state/browse/runtime.json`。
- 断言：dry-run `extensions.source = {plugins:2, plugins_override:1, skills:3, agents:1, cli_json:1}`、`browse.status=planned`、`migrated_names=[browsers.json,browser-tokens.json,relay-token]`；实际迁移目标含全部插件/技能/cli 文件，目标 `data\data\browse` 3 文件哈希与源一致且无 lock/relays/runtime-extra/settings；`extensions.destination` 一致；`browse.status=migrated`；原数据备份含 `browse\browsers.json`；`--force` 预迁移备份含 `browse\browsers.json`；无 browse 源的 new-schema dry-run `browse.status=skipped`、扩展计数全 0 且 exit 0。
- 其余：`python tests\t2_test_backup_portable.py` PASS、`python tests\t2_test_wal.py` PASS。

### 7.4 打包/哈希/启动实测

- `dist\OpenCodePortableMaker.zip`：16 entries、**2,290,777 bytes**、SHA256 `4645E24040DF02E6B0F804A65C2FE4AD6C865B5BB1F29506562A86F63B7D28B6`；逐条哈希 vs `maker\` 磁盘 0 mismatch、`testzip=None`；`Expand-Archive` 到 scratch 得 16 文件且哈希一致、`Make-Portable.ps1` parse 0 errors；`dist\README.md` 已同步。
- 最终包 `SHA256SUMS.txt`：D/F 各 **149 行**、自检 **0 bad**、SHA256 `2E3B57BC356D958CF26DBA9647082E091C68BC71F9CBB7DC11F69406DA093743`（D==F）；`VERSIONS.md` 未改（根==D==F `FEFDD7589631B30799326C96669EEE33A9FB5CE232B5A894B8ED5951D90886D2`）。
- 同步哈希：`README.md`（根 `85446611EE27442C1D25A1A9C96D9904799682D9E5B1809384E8EA31A4217380`；`build\portable-README.md` = payload = D/F `ED11AF32F2BCA567CDCF4FB87BD7403FCEFCFD83C69277010365D96F65298B6E`）；`docs\MIGRATION.md` = payload = D/F `0459F93EBC7879C70223D86A2D83596BC93355D73C9D4B076F8AE427770B6F27`；`tools\migrate.py` = payload = D/F `C3BCBAB07CC08C4B4EC027DC3D9577E271BEC37264B7037D93BF64BB465BD4D9`；`maker\Make-Portable.ps1` `AEA1F67EADD256C2C3BB4553D63EC4C8FEF9369F1EFCF02A3EA6C17888ABB200`；`dist\README.md` `1369646EE94439ACB9A00E07C483A6666E44BEA791D1EFC0EDB1540AF6126391`。
- scratch 启动（`%TEMP%\opencode\plugin-fix-test\插件 修复测试\OpenCode-Portable`，已删除）：`Restart-Portable.ps1 -PortableRoot <scratch>` exit 0；`service.json` `version=2.6.7`、`url=http://127.0.0.1:28895`、`pid=3360`；`/api/info` 2.6.7；`GET /api/skill` 200、7 个技能含 `pet-status`（id `pet-status`，name `pet-status（宠物状态查询）`，content_len 4838）、`grilling`、`kicad-ai`；`data\data\opencode\log\opencode.log` 出现 2 条 `message="mcp connected" server=browse tools=26`；`Stop-Portable.ps1` exit 0（`graceful=true`、`graceful-uia-quit` 2.65s、`force_fallback=false`、`remaining=[]`、service stop exit 0），残留进程 0、DB 仍 `F5BE...E7261`，scratch 删除。
- `go test -count=1 ./...`（PortableLauncher）：exit 0，`ok opencode-portable-launcher 1.978s`。
- 原版保护：`OpenCode.exe` `D61FB68E729D17C0F84418B4E4824231864AB51334910538254F07C7F3D74313`、`resources\app.asar` `A708A3E7DC2EA844E6ACF69E15E5EE683D99D8D3B7BB255A94551CE58F7D8E4B`、`~/.config/opencode/opencode.json` `5196E28B9AEC1FCBA34D63484999ED0716EB8B3A59477F1ACEC73191E6FE10C2` 均与基线一致；`HKCU\Software\Classes\opencode\shell\open\command` 仍指向原版 `OpenCode.exe`；`127.0.0.1:28894 LISTENING pid 20864`（原版 2.4.2 CLI，7 个原版 OpenCode.exe 进程仍在）；无便携进程残留。

### 7.5 未验证 / 风险

- 真实 Chrome 浏览器 relay 重连（已迁移 `data\data\browse` 配对数据，但本机测试仅确认 browse MCP `tools=26` 连接成功，未打开真实浏览器验证已配对标签页重连）。
- U 盘实体运行（仍无可用 Removable 设备）。
- 旧 2.5.1 `data\data\browse\relay-token` 与当前原版 `relay-token` 不同，已按任务要求采用原版值；若未来原版 token 轮换，需重新从 `~/.local/share/browse` 复制或运行 `migrate.py --force`。
