# OpenCode Desktop 2.6.7 Windows 绿色便携版 — 最终报告

日期：2026-12-29
项目目录：`D:\code\opencode-portable`
交付目录：`D:\code\opencode-portable\OpenCode-Portable`（另有 `F:\OpenCode-Portable` 2.6.7 副本）
Git 远端：`git@github.com:cyzhou9610/opencode-portable.git`
Git 标签：`v2.5.1`（前版）、`v2.6.7`（本次交付）

## 1. 目标

按用户“2.6 版本已经有了，帮我做便携版”的要求，基于官方 OpenCode Desktop **2.6.7** 制作 Windows x64 绿色便携版：

- 官方原版 UI / 功能；2.6 已改为官方 **Rust 原生桌面应用**（不再是 Electron）。
- 配置、auth、会话数据库、缓存、插件、Skills、日志、应用状态全部在便携目录内；不写真实 AppData/用户 opencode 目录、不写注册表/快捷方式、不改系统环境变量、不需要管理员权限。
- 不影响本机已安装且正在运行的原版 OpenCode 2.4.2（服务 28894）及其数据；不需要 Node/Bun/npm/Python/Go/7z 运行。
- 保留傻瓜入口：`install.bat` 只初始化（一键生成、不启动）、根 `Restart-OpenCode.bat`（未运行直接启动；运行中保存退出再启动）/ `OpenCodeStart.exe` 启动、`Stop-OpenCode.bat` 只停止（优雅保存退出）、`install.bat -Force` / `tools\Update-Portable.ps1` 升级。
- 迁移原有 2.5.1 便携数据（486 个历史会话 + 配置/auth/技能），重启持久。
- 支持中文/空格路径、不同盘符、多副本隔离、整目录复制。

## 2. 交付物

| 交付物 | 位置 |
| --- | --- |
| 2.6.7 完整便携目录（含 486 会话） | `D:\code\opencode-portable\OpenCode-Portable`；F: 副本 `F:\OpenCode-Portable` |
| 2.5.1 旧包备份 | `backup\OpenCode-Portable-2.5.1`（D:）；`F:\OpenCode-Portable-2.5.1`（F:） |
| 便携启动器 | `OpenCodeStart.exe`（Go windowsgui，源码 `PortableLauncher\`，5,156,864 bytes，SHA256 `882839BABEA6747B6F4B2C3896DD1060E428ED86D424793FFAD513FEF13725E4`） |
| 官方 2.6.7 程序 | `OpenCode-Desktop.exe`（thin loader，仅改名）、`OpenCode-Desktop.dll`（仅改名）、`opencode-cli.exe`、`opencode-cli.version`、`i18n/`、`notification-icon.png`、`LICENSE`、`THIRD_PARTY_NOTICES.md` |
| 一键制作器 | `maker\Make-Portable.ps1`（纯 PowerShell + 官方桌面 ZIP 直接解压，不运行安装器/任何 exe，无需 7z/Node/Go；根 `install.bat` 解压并调用）；发布包 `dist\OpenCodePortableMaker.zip`（2,290,777 bytes，SHA256 `4645E24040DF02E6B0F804A65C2FE4AD6C865B5BB1F29506562A86F63B7D28B6`，16 entries；2026-12-30 插件/扩展数据补齐修复后的最新最终值，见 §8） |
| 构建脚本 | `build.ps1`（编译 Go 启动器并委托 maker；支持 `-PortableDir`、`-DataFrom`、`-Force`、`-Zip`、`-Launch`） |
| 停止/重启/升级工具 | `tools\Stop-Portable.ps1`（优雅保存退出，含首次退出后台提示 UIA 处理与超时回退）、`tools\Restart-Portable.ps1`、`tools\Update-Portable.ps1` 及根/便携包内 `Stop-OpenCode.bat`、`Restart-OpenCode.bat` |
| 入口 | 仓库根三个入口：`install.bat`（只初始化：下载/解压 maker 并调用 `Make-Portable.ps1 -NoLaunch`，已初始化且无参数时只提示不重建，不启动）；`Restart-OpenCode.bat`（只启动/重启：无运行实例直接启动，运行中先优雅保存退出再启动，未初始化提示先运行 `install.bat`）；`Stop-OpenCode.bat`（只停止：优雅保存退出，支持 `-WhatIf` 等透传） |
| 文档/记录 | `README.md`、`build\portable-README.md`、`docs\MIGRATION.md`、`docs\BACKUP.md`、`docs\README.md`、`VERSIONS.md`（根与便携包一致）、`docs\dev\PLAN-2.6.7.md`、`TEST_PLAN-2.6.7.md`、`TEST_REPORT-2.6.7.md`、`FINAL_REPORT-2.6.7.md` |
| 校验和 | `OpenCode-Portable\SHA256SUMS.txt`（149 行，0 bad；不包含 data/backup） |

### 关键版本/哈希

| 项 | 值 |
| --- | --- |
| 版本 | 2.6.7（源码 commit `e78283a2217c8c7501c5b45a4687ab1781f8e8c2`） |
| 官方桌面 ZIP（Source archive） | `opencode-desktop-win-x64-v2.6.7.zip`，209,019,258 bytes，SHA256 `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`（直接解压；不运行安装器/任何 exe） |
| `OpenCode-Desktop.exe` | 343,432 bytes，SHA256 `660FF1DA85E1B54B0520412613BDB7A7B9E60871D352DAE731DA25F560AD0283` |
| `OpenCode-Desktop.dll` | 167,098,248 bytes，SHA256 `416C744C9722356DEE1B3168D9825300A37ED3525D3ED06838493D57AF6A4C1D` |
| `opencode-cli.exe` | 273,401,224 bytes，SHA256 `28499B3E75EACB560F2C0DDFA83426A74AA9341B5EE589416ADAF69CE6A229BB` |
| 迁移后 `opencode.db` | SHA256 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`；`session_v2=486`、`session_message=68,320`、`session_part=134,308`、`migration=80`、`integrity ok` |

## 3. 技术方案（2.6 适配要点）

1. **官方程序零修改（仅改名）**：2.6.7 制作/升级直接下载官方桌面 ZIP `opencode-desktop-win-x64-v2.6.7.zip`（209,019,258 bytes，SHA256 `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`），用 .NET `ZipFile` 解压到临时目录（zip-slip 校验），**不运行安装器/安装包 exe，也不执行解压出的任何 exe**（旧 `--stage --dir` 方案已移除，修复受限机器无法运行安装器的问题）。然后把 `opencode-desktop.exe` → `OpenCode-Desktop.exe`、`opencode-desktop.dll` → `OpenCode-Desktop.dll`（thin loader 按同名 `.dll` 加载，必须同步改名）；其余官方文件（`opencode-cli.exe`、`i18n/` 等）原样复制。**没有任何二进制打补丁**（2.5.1 的 asar 14 字节补丁不再存在/需要）。
2. **官方隔离钩子 + 环境重定向**：启动器只对子进程设置：
   - `RUNE_DIRS_ROOT=<root>\data\rune`（官方 `rune::dirs` 钩子：应用 `opencode.sqlite`、缓存、日志、状态、浏览器引擎等全部进入该 root）
   - `XDG_DATA_HOME=<data>\data`、`XDG_CONFIG_HOME=<data>\config`、`XDG_CACHE_HOME=<data>\cache`、`XDG_STATE_HOME=<data>\state`、`OPENCODE_CONFIG_DIR=<data>\config\opencode`（CLI 引擎的数据库/auth/config/skills/state）
   - `USERPROFILE`/`HOME`=`<data>\home`、`APPDATA`/`LOCALAPPDATA` 指向 `<data>\home\AppData\*`、`TEMP/TMP/TMPDIR=<data>\tmp`
   - `OPENCODE_DISABLE_AUTOUPDATE=1`（加上 `RUNE_DIRS_ROOT` 本身已使官方更新器休眠）
   - 启动前清除继承的 `OPENCODE*`、`RUNE*`、`XDG_*`，避免从其它 OpenCode 终端启动时被污染。
3. **服务端口隔离**：预写 `data\config\opencode\service.json` 端口于 28895–28995，避开原版 28894；注册文件在 `data\state\opencode\service.json`。仅当 PID 存活且映像路径在当前 root 下、`/api/info`（Basic Auth）返回 200 且 version/pid 匹配时才复用；否则若本 root 无存活实例，则把旧注册隔离为 `service.json.stale-<纳秒时间戳>-<pid>[-<suffix>]` 并重新选空闲端口；隔离失败则写日志+弹窗并中止启动（不把不可信注册暴露给 app）；若有存活实例则不改写配置（官方单实例接管）。
4. **停止/重启/升级**：
   - `Stop-Portable.ps1` 仅处理可执行路径在当前 root 下的 `OpenCode-Desktop`（兼容 `opencode-desktop`）与 `opencode-cli`；先优雅停止 Desktop（`CloseMainWindow`；首次退出的“后台保持运行”提示通过 UI Automation 仅针对该 PID 点击 `background-notice-quit`，超时才回退 `Stop-Process -Force`），再以完整 2.6 环境调用 `opencode-cli.exe service stop`，再有界清理；不碰原版。JSON 记录 `stop_details`/`graceful`/`force_fallback`。
   - `Restart-Portable.ps1` / `Restart-OpenCode.bat`：未运行直接启动 `OpenCodeStart.exe`；运行中在子 PowerShell 进程调用 `Stop-Portable.ps1`，确认 root 下进程全部退出后再启动，失败则不启动新实例。`Stop-OpenCode.bat`：只停止，支持参数透传（如 `-WhatIf`）。
   - `Update-Portable.ps1` 默认目标 2.6.7 / pinned 桌面 ZIP SHA256+大小；用 .NET `ZipFile` 直接解压官方桌面 ZIP（不执行安装器/任何 exe）、校验版本/文件/程序 pinned SHA256、备份当前程序到 `backup\program-<old>-<stamp>`、映射改名替换并清理旧 Electron 残留、失败自动 robocopy 回滚、重新生成 `VERSIONS.md`（`Source archive` 字段）与 `SHA256SUMS.txt`；旧 `-Installer` 参数明确拒绝并提示用 `-Zip`；不依赖 7z/Node/asar。
5. **数据迁移**：2.6.7 CLI 数据库与 2.5.1 同源（`data\data\opencode\opencode.db`），复制原 `data\config` + `data\data` 后首次启动自动应用 75→80 migration（新增 `session_asset`/`workspace`/`worktree`/`blob_ref_v2` 等表），486 会话 / 68,320 消息 / 134,308 part 全部保留；2.5.1 的 `data\desktop` 若存在可作为 Electron UI 状态种子（本次源无该目录）。交付包 DB 已迁移到 80 并已清理运行期目录。

## 4. 验证结果

完整明细见 `docs/dev/TEST_REPORT-2.6.7.md`。摘要：

> 注：以下历史 reviewer 轮次中的 147 行 / 2,286,412 bytes / `182FDD...` / 16 entries、旧 `--stage`/执行安装包 exe/`-Installer` 做法与旧 VERSIONS `Installer` 字段等均为当时历史值/历史做法；当前最终方案为官方桌面 ZIP 直接解压（不执行安装器/任何 exe）；2026-12-30 修复后的最新最终值见 §8 与 `TEST_REPORT` §7（149 行 / 2,290,777 bytes / `4645E240...28B6` / 16 entries；VERSIONS `Source archive` 字段；`SHA256SUMS.txt` 文件 SHA `2E3B57BC...93743`）。

- **独立 reviewer 第一轮（全量）**：PASS。覆盖产物完整性、官方字节一致性、486 会话迁移、副本启动/UI/截图/新会话 prompt 返回 `PORTABLE_OK`/重启持久、数据全部在便携目录、真实 AppData 无新增、注册表/快捷方式无变化、原版 2.4.2 与 28894 保护、双副本端口隔离（28895/28896）+ 中文空格路径 + 最小 PATH + 污染环境变量 + 陈旧注册隔离、Stop `-WhatIf`/already-stopped、Update `-Force`/up-to-date/运行拒绝/坏包/回滚注入、maker zip 干净目录最小 PATH 制作并启动、`install.bat` 带参无参、`build.ps1` 重建、`-DataFrom` 迁移。
- **修复后第二轮新 reviewer（复验）**：PASS。启动器单测 16/16、重建哈希一致、隔离命名与失败中止实测/单测、Update 的 VERSIONS 字段与 SHA 排除 pycache、最终包 data/DB 不变、maker zip 16 条目逐条 hash 与 payload 同步（当时值）、原版/注册表/快捷方式未变、无进程残留。
- **总控最终核验**：
  - F: 盘新副本（`F:\OpenCode-Portable`）实测启动：端口 28895、`/api/info` 2.6.7、窗口标题 `OpenCode`、`/api/session` 首页 50 条首条 `ses_dd8af...`、Stop exit 0 / 0 进程 / 28894 原版仍在；清理后 data 仅 config/data，DB `F5BE...E7261`、integrity ok、486/68320/134308/80，SHA 147 行 0 bad。
  - D: 最终包未被测试修改（当时 launcher `E507...`，当前最终为 `882839BA...725E4`；DB `F5BE...`、data 仅 config/data；入口/工具/文档收尾同步后 `SHA256SUMS.txt` 149 条 0 bad）。
  - 原版基线：`OpenCode.exe` `D61FB68E...74313`、`app.asar` `A708A3E7...D8E4B`、`opencode.json` `5196E28B...FE10C2` 与基线一致；协议注册表仍指原版；28894 `/api/info` 2.4.2 / pid 20864。
- **入口/脚本收尾调整（三 bat 设计，历史开发自测轮次；时长等为当时记录，当前最终值见下一条）**：根入口收敛为 `install.bat`（只初始化）、`Restart-OpenCode.bat`（只启动/重启）、`Stop-OpenCode.bat`（只停止）；同步到 payload 与最终包，删除 `Update-OpenCode.bat`、`maker\init.bat`、`maker\Make-Portable.bat`、`Start-OpenCode.bat`。scratch 中文+空格路径 + 最小 PATH 实测：`Restart-OpenCode.bat` 无运行实例直接启动（`/api/info` 2.6.7、端口 28895、窗口 `OpenCode`）；运行中（含首次退出后台提示 UIA 自动点“退出”、再次退出无提示）先优雅保存退出再启动，`stop_details` 为 `graceful-uia-quit`/`graceful-close`、`force_fallback=false`，旧 PID 全退、新 PID 启动、486 会话/DB `F5BE...E7261` 不变；`Stop-OpenCode.bat` 根模式与便携根模式均 exit 0 / 0 进程，`-WhatIf` 透传且不停止；未初始化提示 exit 1。重建 zip（16 entries，2,295,761 bytes，`9453...523F`）全新初始化 exit 0（不启动、无 `init.bat`），再 `Restart-OpenCode.bat` 启动、`Stop-OpenCode.bat` 停止通过。
- **bat 编码修复（历史轮次，reviewer 复验阻塞项；当时命令行参数名还是 `-Installer`，现已被 `-Zip` 取代；当前最终值见下一条）**：上一轮将 bat 改为 UTF-8 BOM 在默认 **CP936** 控制台仍失败（首行变 `'﻿@echo' 不是内部或外部命令`、echo off 失效、中文仍被拆成命令），此前“干净”是因为测试控制台已被切到 CP65001。最终方案：7 份 bat（`install.bat`；根/payload/最终包 `Restart-OpenCode.bat`、`Stop-OpenCode.bat`）全部为**纯 ASCII、无 BOM、无 `chcp`、CRLF**（所有字节 <0x80，首行 `@echo off`），三类型副本逐字节一致（install `BF33F17C...4D48`、Restart `F8F79CFF...7312`、Stop `F23860D0...BE4D`）；中文提示改由新增 `tools\Entry-Message.ps1`（UTF-8 with BOM PowerShell；`install-already`/`not-initialized`/`init-done`/`init-failed`/`start-failed`/`stop-failed`）输出，bat 用绝对路径 PowerShell 回退调用，helper 缺失时退回 ASCII 英文。`Restart-Portable.ps1`/`Make-Portable.ps1` 的 Console 输出编码也改为默认 OEM 代码页，避免 CP936 控制台重定向输出乱码。**新开默认 CP936 控制台**（`Start-Process cmd.exe` 新控制台，内部 `chcp` 断言 `活动代码页: 936`）+ 最小 PATH + 中文/空格 scratch 实测（全部 stdout 按 CP936 解码，无 `not recognized`/`不是内部或外部命令`、无命令回显/`﻿@echo`、stderr 为空）：`install.bat` 已初始化无参 exit 0，三行中文完整、关键文件未变、0 进程；`Stop-OpenCode.bat`/`Restart-OpenCode.bat` 未初始化 exit 1 中文完整、不建目录；`install.bat` 已存在无 `-Force` 失败 exit 1，`初始化失败（退出码 1）` 可读；重建 zip 全新 `install.bat -Installer <本地 2.6.7> -OutputDir OpenCode-Portable` exit 0/14.6s（`_maker\Make-Portable.ps1`、无 `init.bat`、仅 Restart/Stop bat、不启动、SHA256SUMS 149 行 0 bad、包内含 `tools\Entry-Message.ps1`）；`Restart-OpenCode.bat` 无实例启动 exit 0（`/api/info` 2.6.7、端口 28895、窗口 `OpenCode`）、首次退出提示下重启 exit 0/16.8s（旧 PID 全退、新 Desktop/CLI 启动、API 2.6.7）；新副本首次 `Stop-OpenCode.bat` 优雅退出 `Method=graceful-uia-quit` 2.68s、`force_fallback=false`、exit 0、0 进程、DB `F5BE...E7261` 不变；`Stop-OpenCode.bat -WhatIf` exit 0、`status=what-if`、进程保留。最终包：`SHA256SUMS.txt` 149 行 0 bad（文件 SHA256 `572C9B5D4EFED690D2EF89F8150EF57B6D47DD5C24788AD9D0329525769B0383`），`VERSIONS.md` 未变且根==包 `52B8...3324`，DB `F5BE...E7261`、launcher `E507...2B88` 未变；`dist\OpenCodePortableMaker.zip` 16 entries、2,295,761 bytes、`9453E94DAB8A0679A74E9F0703DCF85F94CCA1BCCBCFC058F4651EF5C42C523F`，条目 vs maker 磁盘 0 mismatch。

- **官方桌面 ZIP 直接解压（受限安装机器修复，已复测）**：根因是旧 2.6 maker/update 通过 `--stage --dir` 执行官方安装器 exe，并执行 staged `opencode-desktop.exe --version` / `opencode-cli.exe --version`，在禁止安装/运行安装器的机器上失败（2.5.1 的 7z 解包不运行安装器所以可用）。现已改为官方桌面 ZIP 直接解压：`maker\Make-Portable.ps1` / `tools\Update-Portable.ps1` / `build.ps1` 使用 `-Zip`（2.6.7 pinned `opencode-desktop-win-x64-v2.6.7.zip` 209,019,258 bytes / `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`；其它版本用 update feed `metadata.targets["windows-x64"]` 仅在版本匹配时，否则需本地 `-Zip`），用 .NET `ZipFile` 解压（zip-slip 校验），只做文件元数据/pinned 程序 SHA256 校验；**不执行安装器/安装包 exe，也不执行解压出的任何 exe**。源码审计：`Make-Portable.ps1`/`Update-Portable.ps1`/`build.ps1` 无 `--stage`/`prestage`/`opencode-desktop-win-x64-v2.6.7.exe`/`--version` 执行，仅保留 launcher `OpenCodeStart.exe` 启动与运行时 Stop/Restart 调用。`VERSIONS.md` 字段改为 `Source archive` / `Source archive URL` / `Source archive SHA256` / `Source archive size`（根==包，SHA256 `52B8906AB67D225A4E87D3FEEABA56F5A686F3A133ED4686221C3C28D8493324`）；旧 `-Installer` 在 Update-Portable 中被明确拒绝并提示用 `-Zip`。验证（新开默认 CP936 控制台 + 最小 PATH + 中文/空格 scratch）：`install.bat -Zip <本地 zip> -OutputDir OpenCode-Portable` exit 0/14.8s，无错误/回显，包 149 行 0 bad（文件 `572C9B5D4EFED690D2EF89F8150EF57B6D47DD5C24788AD9D0329525769B0383`），程序文件 hash 与官方 stage 一致（exe `660F...0283`、dll `416C...4C1D`、cli `2849...29BB`），0 进程启动、无新 `.prestage` 目录、原版进程集合不变；无参 `install.bat -OutputDir OpenCode-Portable` 自动下载 exit 0/23.1s，`_maker\downloads` 仅 `opencode-desktop-win-x64-v2.6.7.zip`（209,019,258 bytes，无 exe），包 149/0 bad；新包 `Restart-OpenCode.bat` 启动 exit 0（API 2.6.7、端口 28895、窗口 `OpenCode`），`Stop-OpenCode.bat` 首次优雅 `graceful-uia-quit` 2.75s/`force_fallback=false`/0 进程（DB 新建 integrity ok）；最终包副本 `Update-Portable.ps1 -Version 2.6.7 -Zip <本地 zip> -Force` exit 0，VERSIONS 使用 `Source archive` 字段、SHA 149/0 bad、backup 生成、data/DB `F5BE...E7261` 与 launcher `E507...2B88` 不变、临时目录清理；`-Installer` exit 1 明确拒绝、坏 zip exit 1 `desktop ZIP SHA256 mismatch`。最终包：`SHA256SUMS.txt` 149 行 0 bad（文件 `572C9B5D...0383`），`VERSIONS.md` 根==包 `52B8...3324`，DB `F5BE...E7261`、launcher `E507...2B88` 未变；`dist\OpenCodePortableMaker.zip` 16 entries、2,295,761 bytes、`9453E94DAB8A0679A74E9F0703DCF85F94CCA1BCCBCFC058F4651EF5C42C523F`（条目 vs maker 磁盘 0 mismatch）；28894 原版未动。

- **feed 版本校验修复（reviewer 复检）**：`tools\Update-Portable.ps1` 的本地变量 `$targetVersion` 与参数 `$TargetVersion` 大小写不敏感同名，导致 `$feedVersion -ne $TargetVersion` 检查失效；已重命名为 `$feedVersion`（`maker\Make-Portable.ps1` 同步改用 `$feedVersion` 保持一致），三处 `Update-Portable.ps1` 一致（SHA256 `11A30331E349199FB11010E98525C879F8925BE1C1EF8495A179BBA48356E3BD`；解析 0 errors）。实测 scratch 副本：`-Version 2.6.8 -Zip <dummy/evil zip> -Force` → exit 1，先警告无 2.6.8 published hash（feed 版本 2.6.7 != 2.6.8）后报无效/校验失败 ZIP（不再误用 `expected c5194e...`）；`-Version 2.6.8` 无 `-Zip` → exit 1 明确 feed 版本不匹配/无 hash，不下载 2.6.7、不改包；`-Version 2.6.7 -Zip <local zip> -Force` → exit 0、backup 生成、data/DB `F5BE...E7261` 与 launcher `E507...2B88` 不变、VERSIONS `Source archive` 字段、SHA 149 行 0 bad；`-Installer` 仍被明确拒绝。最终值：zip 16 entries **2,295,761 bytes** 新 SHA256 `9453E94DAB8A0679A74E9F0703DCF85F94CCA1BCCBCFC058F4651EF5C42C523F`；`SHA256SUMS.txt` 149 行 0 bad（文件 `572C9B5D4EFED690D2EF89F8150EF57B6D47DD5C24788AD9D0329525769B0383`）；`VERSIONS.md` 仍 `52B8906AB67D225A4E87D3FEEABA56F5A686F3A133ED4686221C3C28D8493324`；`tests\t2_update_fixture.py` docstring 与 `TEST_PLAN-2.6.7.md` 运行时版本检查说明已同步。

- **service.json 字段保留修复（远程访问/配对设置与密码关闭重开/重启不丢；该轮最终值，后续插件/数据补齐修复后的最新最终值见 §8）**：原启动器选端口后以 `{"port":N}` 覆盖 `data\config\opencode\service.json`，导致关闭重开后 `remote`/`remoteAccepted`/`password` 等字段被清空、远程访问/配对重置。现 `PortableLauncher\main.go` 新增 `writeServiceConfigPort`：读取原配置 JSON 对象并保留全部字段（`remote`/`remote.route`、`remoteAccepted`、`password`、`hostname`、`cors`、`env`、`disabled` 及未知字段），仅设置 `"port"`，输出格式化 JSON+换行，以同目录临时文件+重命名写入（0644）；配置缺失/空/非法 JSON/非对象时写 `{"port":N}`。`prepareServicePort` 在 28895–28995 内优先复用原配置中当前空闲的 `port`（先测试绑定），否则 `findFreePort`；校验/隔离注册与单实例逻辑不变，日志记录保留字段与端口。单测（`go test -count=1 -v ./...` 全 PASS）：保留全部字段含未知字段并只改 port、缺失/空/坏 JSON/数组/null/标量/尾随垃圾→`{"port":N}`、`prepareServicePort` 保留 `remote`/`password` 并优先复用原空闲端口、原端口被占用时改选新端口且保留字段。scratch 副本（最终包复制到中文+空格路径 `...\Temp\opencode\svcpersist 中文 空格\OpenCode-Portable`）实测：首次 `Restart-OpenCode.bat` 启动生成端口 28895 与密码、`Stop-OpenCode.bat` exit 0/0 进程；向配置注入 `remote:{"route":"testroute"}`、`remoteAccepted:true`、`env:{"PAIR_TEST":"1"}`、`cors:["http://example.test"]` 及 `disabled`/未知字段后，连续两轮 `Restart-OpenCode.bat`→`Stop-OpenCode.bat`：配置与注册密码保持原值、注入字段逐项保留、注册 `url` 端口 28895、`/api/info` 用注册密码与配置保存的旧密码 Basic Auth 均返回 200（version 2.6.7）、stop exit 0/0 进程；另将 `hostname` 设为合法绑定地址 `127.0.0.1` 再启动：`hostname` 保留、`/api/info` 返回 `urls` 含 `http://127.0.0.1:28895` 与 remote 路由 `https://testroute....opentunnel.xyz`、API 200、stop exit 0/0 进程；`launcher.log` 记录 `preferring existing service config port=28895 (currently free)` 与 `preserved existing config fields: cors,disabled,env,hostname,password,remote,remoteAccepted,unknownField; remote=true password=true`。最终值：`OpenCodeStart.exe` **5,156,864 bytes / SHA256 `882839BABEA6747B6F4B2C3896DD1060E428ED86D424793FFAD513FEF13725E4`**（`build\OpenCodeStart-2.6.7.exe`、`maker\payload\OpenCodeStart.exe`、最终包三处一致）；`VERSIONS.md` 根==包 SHA256 `FEFDD7589631B30799326C96669EEE33A9FB5CE232B5A894B8ED5951D90886D2`；`SHA256SUMS.txt` 149 行 0 bad（文件 SHA256 `0A797218AB1969F85BF3345053C8583A5F83FF54C97889CCC0037F6292A8220B`）；`dist\OpenCodePortableMaker.zip` 16 entries、**2,302,490 bytes**、SHA256 `69A794A349BCDAA6D390F81600CBC7662D79AE5415B86488590093D41AEA0487`（条目与 maker/payload 磁盘一致）；DB 仍 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`、最终包 data 仅 config/data、无测试进程残留。另：`PortableLauncher\build.ps1` 的相对 `-OutputPath` 改为在 `Push-Location` 前按调用目录解析（修复 `-OutputPath build\...` 误写到 `PortableLauncher\build\`）；`PortableLauncher\README.md`、`build\portable-README.md`、根 `README.md`（并同步 payload/最终包 README）已更新为字段保留行为。

## 5. 非阻塞遗留（不影响交付）

1. 2 处文案未同步隔离文件名新格式（`PortableLauncher/README.md`、`build/portable-README.md` 仍写 `service.json.stale-<timestamp>`；实现为纳秒时间戳+PID+可选后缀）。
2. `docs/BACKUP.md` 的 SHA256SUMS 排除说明未显式列 `__pycache__`/`*.pyc`（`build/portable-README.md` 已列）。
3. VERSIONS 字段已由旧 `Installer` 名称统一改为 `Source archive` / `Source archive URL` / `Source archive SHA256` / `Source archive size`（maker 与 `Update-Portable.ps1` 一致；2.6.7 均为 `opencode-desktop-win-x64-v2.6.7.zip`）。
4. `VERSIONS.md` 的 Notes 末行已更新为三 bat 新文案（Stop-OpenCode / Restart-OpenCode / tools\Update-Portable.ps1 / install.bat -Force），并与生成器 `maker\Make-Portable.ps1`、`tools\Update-Portable.ps1` 同步；根与便携包一致（当前 SHA256 `FEFDD7589631B30799326C96669EEE33A9FB5CE232B5A894B8ED5951D90886D2`）。

## 6. 限制 / 风险 / 未验证

1. **U 盘实体未测**：本机无可用 Removable 设备；已实测 D:、F: 不同盘符、中文/空格路径、C: 临时路径。
2. **首次运行体积/联网**：交付包已清理运行期目录；首次启动会把约 273 MB bundled CLI 复制到 `data\rune\data\rune-opencode\cli\<ver>-x64-<fp>\`；浏览器/Office 引擎会在首次空闲时按需下载（本机实测约 800 MB）到 `data\rune\state\co.anomaly.opencode\browser-engine`，首次使用浏览器类功能需联网。
3. **`RUNE_DIRS_ROOT`** 是官方隔离/测试钩子，未来大版本可能变化；已固定 2.6.7 并记录风险/兜底方向。
4. **升级脚本范围**：`Update-Portable.ps1` 仅面向 2.6+ 布局；2.5.1 Electron 包升级需用 `install.bat -DataFrom` 或 maker `-DataFrom` 新建 2.6.7 包。
5. 非常大的历史会话在 UI 预览可能较慢，数据完整。
6. 本机原版仍是 2.4.2（未升级/未触碰），任务目标为 2.6.7 便携版。
7. 仓库未含完整便携大 zip（约 1.6 GB，无法直接进 git）；完整包在本机 D:/F: 目录，GitHub 仓库含源码/脚本/文档/maker zip，`install.bat` 可一键自动下载官方桌面 ZIP 并直接解压生成新包（无历史数据）；旧 2.5.1 完整 zip 保留在本地 `dist\OpenCode-Portable-2.5.1.zip`（ignored）。

## 7. Git 收尾

- 分支 `main`；提交本次 2.6.7 源码/脚本/文档/测试计划/验收报告/maker payload/zip 更新。
- 标签：`v2.5.1`（前版，已推）；`v2.6.7`（本次最终提交，annotated tag）。
- 已 push `main` 与 `v2.6.7` 到 `origin`（`git@github.com:cyzhou9610/opencode-portable.git`）；具体提交哈希见 `git log -1` / `git show v2.6.7`。
- 未执行 NAS 上传（按用户要求不碰 NAS）；未创建 GitHub Release（环境无 `gh` 认证；完整 zip 体积大）。

## 8. 插件/扩展数据补齐修复（2026-12-30）

用户反馈“迁移的过程插件好像没迁移过来”。只读侦察确认：交付包缺 `pet-status` skill、291 个历史附件（`shell` 281 + `tool-output` 10）、browse MCP 配对数据；`-DataFrom` 未复制 `data\cache` 且无插件路径校验；`migrate.py` 未迁移 browse；全机无自装 server 插件（无 `.config\opencode\plugins`/`cli.json`/`opencode.json` `plugins`），2.6.7“扩展”页隐藏健康内置桌面插件属官方行为，该栏为空不代表迁移丢失。

- **交付包 D:/F: 数据补齐**：新增 `data\config\opencode\skills\pet-status\SKILL.md`（9,592 bytes / `FB982981D58A8D6B9513F42088394A5D2E9BC4DDDC45FA314FACC1C1D54F57B7`）与 `scripts\pet_status.cjs`（41,230 bytes / `08D096F406F31A37BE25F98568D85F5648BEC75E238CAD18C384060E35D92A31`），与原版逐字节一致；从 2.5.1 备份恢复 `shell\` 281 文件（484,299 bytes）、`tool-output\` 10 文件（1,412,797 bytes）；新增 `data\data\browse\{browsers.json,browser-tokens.json,relay-token}`（124/281/44 bytes，`99CF2A40...6B6AA4` / `893C2435...A2CD0E` / `7B6FCC39...C5AE95`，来自原版 `~/.local/share/browse`；未复制 settings/state/lock/relays）。受影响目标原有文件 0 个，未覆盖任何文件，备份清单在 `backup\pre-plugin-fix-20261230\manifest.json`。D/F 各 `data` 4513 文件（config 82 = skills 78 + agents 3 + opencode.json；data 4428 = snapshot 4134 + shell 281 + tool-output 10 + db/wal/shm；browse 3），`data` 顶层仅 `config`、`data`，无 `service.json`/运行期目录。DB 保持 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`、`integrity ok`、486/68,320/134,308/migration 80。D/F 整包各 4663 文件，仅既有 `opencode.db-wal`/`-shm` 内容不同（未改动）。旧 2.5.1 备份 4509 文件，除 DB/WAL/SHM 外 4506 个全部存在；4505 个字节一致，旧 `data\data\browse\relay-token`（`9C855B02...701E7`）按任务要求用原版当前 token（`7B6FCC39...C5AE95`）替代。
- **`maker\Make-Portable.ps1`**：`Copy-DataFrom` 源存在 `data\cache` 时复制并输出文件数（含 `data\cache\opencode`）；复制后校验 10 个关键路径（`config\opencode\{plugins,plugins-override,skills,agents,cli.json}`、`rune\data\rune-opencode\plugins`、`rune\config\rune-opencode\plugins-override`、`data\browse`、`data\opencode\{shell,tool-output}`），源有而目标缺失或文件数不一致即 throw；`Publish-Output` 的 `-DataFrom -Force` 路径也复制 `data\cache`；头部 `.PARAMETER DataFrom` 已更新。合成源实测（21 文件）：exit 0，cache 2 文件、插件/技能/browse/附件全部到位，`cli` 被排除、`desktop` seed 未误抄，10 路径计数校验通过，无 `service.json`；删除目标 `tool-output\out.txt` 后负向验证捕获 `DataFrom verification failed ... source has 1 file(s), target has 0`；另跑 `-DataFrom`（2.5.1 式 seed）+ `-Force -DataFrom`（含 cache）均 exit 0，seed 保留、cache/plugin/browse 写入、生成 `backup\maker-20261230-122452`。
- **`tools\migrate.py`（1.1.0，payload/最终包同步）**：默认迁移 `~/.local/share/browse` 三个稳定配对文件到 `<root>\data\data\browse`（源不存在跳过不报错；不迁移 settings/state/lock/relays）；`--force` 经既有备份机制把目标 `browse` 备份到 `backup\portable-pre-migrate-<UTC>\browse` 后清除重写；摘要 JSON 新增 `extensions`（`source`/`destination`：`plugins`/`plugins_override`/`skills`/`agents`/`cli_json` 计数）与 `browse`（`status`/`source`/`target`/`files`/`migrated_names`/`skipped_entries`）；`source_unchanged` 纳入 browse 哈希；`.config\opencode` 递归复制与 `service*.json` 排除不变。测试 fixture 新增 `plugins/`、`plugins-override/`、`skills/pet-status`、`cli.json` 与 browse 稳定/非稳定文件；`python tests\t2_test_migrate.py` PASS（exit 0），非稳定 `browser-tokens.lock`/`relays/`/`runtime-extra.txt`/`.config/browse/settings.json` 未迁移。
- **文档/打包**：更新根 `README.md`、`build\portable-README.md`、`docs\MIGRATION.md` 及 `maker\payload`、D:/F: 最终包副本；重建 `dist\OpenCodePortableMaker.zip`：16 entries、**2,290,777 bytes**、SHA256 `4645E24040DF02E6B0F804A65C2FE4AD6C865B5BB1F29506562A86F63B7D28B6`（逐条 vs maker 磁盘 0 mismatch；`Expand-Archive` 解压 16 文件哈希一致、`Make-Portable.ps1` parse 0 error）；`dist\README.md` 已更新。最终包 `SHA256SUMS.txt` 重新生成：**149 行、0 bad**（D==F，文件 SHA256 `2E3B57BC356D958CF26DBA9647082E091C68BC71F9CBB7DC11F69406DA093743`）；`VERSIONS.md` 未变且根==D==F（`FEFDD7589631B30799326C96669EEE33A9FB5CE232B5A894B8ED5951D90886D2`）。
- **scratch 实测**（`%TEMP%\opencode\plugin-fix-test\插件 修复测试\OpenCode-Portable`，已删除）：`Restart-Portable.ps1` exit 0，端口 28895、service.json version 2.6.7、`/api/info` 2.6.7；`GET /api/skill` 返回 7 个技能，含 `pet-status`（id `pet-status`，name `pet-status（宠物状态查询）`，content_len 4838）、`grilling`、`kicad-ai`；`data\data\opencode\log\opencode.log` 2 条 `message="mcp connected" server=browse tools=26`；`Stop-Portable.ps1` exit 0（`graceful-uia-quit` 2.65s、`force_fallback=false`、`remaining=[]`、service stop exit 0）、0 残留进程、DB 仍 `F5BE...E7261`。
- **单测/保护**：`go test -count=1 ./...` PASS（`ok opencode-portable-launcher 1.978s`）；`t2_test_migrate.py`/`t2_test_backup_portable.py`/`t2_test_wal.py` 均 PASS；原版 `OpenCode.exe` `D61FB68E...74313`、`app.asar` `A708A3E7...D8E4B`、`~/.config/opencode/opencode.json` `5196E28B...FE10C2` 未变；协议注册表仍指原版；28894 `LISTENING` pid 20864（2.4.2 原版 CLI）；最终包无 `service.json` 与运行期目录，无残留 scratch/进程。
