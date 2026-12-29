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
- 保留傻瓜入口：`install.bat` 一键生成、`OpenCodeStart.exe` 启动、`Stop-OpenCode.bat` 停止、`Update-OpenCode.bat` 升级。
- 迁移原有 2.5.1 便携数据（486 个历史会话 + 配置/auth/技能），重启持久。
- 支持中文/空格路径、不同盘符、多副本隔离、整目录复制。

## 2. 交付物

| 交付物 | 位置 |
| --- | --- |
| 2.6.7 完整便携目录（含 486 会话） | `D:\code\opencode-portable\OpenCode-Portable`；F: 副本 `F:\OpenCode-Portable` |
| 2.5.1 旧包备份 | `backup\OpenCode-Portable-2.5.1`（D:）；`F:\OpenCode-Portable-2.5.1`（F:） |
| 便携启动器 | `OpenCodeStart.exe`（Go windowsgui，源码 `PortableLauncher\`，5,145,600 bytes，SHA256 `E507C3BA7CB7E2D2A6602EC6F7196122BAA488A48F5142921CF876E39E912B88`） |
| 官方 2.6.7 程序 | `OpenCode-Desktop.exe`（thin loader，仅改名）、`OpenCode-Desktop.dll`（仅改名）、`opencode-cli.exe`、`opencode-cli.version`、`i18n/`、`notification-icon.png`、`LICENSE`、`THIRD_PARTY_NOTICES.md` |
| 一键制作器 | `maker\init.bat` / `maker\Make-Portable.ps1`（纯 PowerShell + 官方安装包，无需 7z/Node/Go）；发布包 `dist\OpenCodePortableMaker.zip`（2,286,412 bytes，SHA256 `182FDD09600D9552C9BD1C2969F8F469CA1A909847C7C5CC0F0171595AD33F15`） |
| 构建脚本 | `build.ps1`（编译 Go 启动器并委托 maker；支持 `-PortableDir`、`-DataFrom`、`-Force`、`-Installer`、`-Launch`） |
| 停止/升级工具 | `tools\Stop-Portable.ps1`、`tools\Update-Portable.ps1` 及便携包内 `Stop-OpenCode.bat`、`Update-OpenCode.bat` |
| 入口 | 仓库根 `install.bat`（存在 `OpenCode-Portable\OpenCodeStart.exe` 直接启动；否则下载/解压 maker 并自动制作，完成后启动） |
| 文档/记录 | `README.md`、`build\portable-README.md`、`docs\MIGRATION.md`、`docs\BACKUP.md`、`docs\README.md`、`VERSIONS.md`（根与便携包一致）、`docs\dev\PLAN-2.6.7.md`、`TEST_PLAN-2.6.7.md`、`TEST_REPORT-2.6.7.md`、`FINAL_REPORT-2.6.7.md` |
| 校验和 | `OpenCode-Portable\SHA256SUMS.txt`（147 行，0 bad；不包含 data/backup） |

### 关键版本/哈希

| 项 | 值 |
| --- | --- |
| 版本 | 2.6.7（源码 commit `e78283a2217c8c7501c5b45a4687ab1781f8e8c2`） |
| 官方安装包 | 166,459,784 bytes，SHA256 `A1C01F9824289EAB1DBF34ABCF0BAF4C96D2BFCCA121EB4F81AE53109B0C120C` |
| `OpenCode-Desktop.exe` | 343,432 bytes，SHA256 `660FF1DA85E1B54B0520412613BDB7A7B9E60871D352DAE731DA25F560AD0283` |
| `OpenCode-Desktop.dll` | 167,098,248 bytes，SHA256 `416C744C9722356DEE1B3168D9825300A37ED3525D3ED06838493D57AF6A4C1D` |
| `opencode-cli.exe` | 273,401,224 bytes，SHA256 `28499B3E75EACB560F2C0DDFA83426A74AA9341B5EE589416ADAF69CE6A229BB` |
| 迁移后 `opencode.db` | SHA256 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`；`session_v2=486`、`session_message=68,320`、`session_part=134,308`、`migration=80`、`integrity ok` |

## 3. 技术方案（2.6 适配要点）

1. **官方程序零修改（仅改名）**：2.6 官方安装包是自研 Rust 安装器，内嵌 `.tar.zst`。制作时使用官方安装器 `--stage --dir <临时目录>` 解包到 `.app.prestage-*`（不写注册表/快捷方式），然后把 `opencode-desktop.exe` → `OpenCode-Desktop.exe`、`opencode-desktop.dll` → `OpenCode-Desktop.dll`（thin loader 按同名 `.dll` 加载，必须同步改名）；其余官方文件（`opencode-cli.exe`、`i18n/` 等）原样复制。**没有任何二进制打补丁**（2.5.1 的 asar 14 字节补丁不再存在/需要）。
2. **官方隔离钩子 + 环境重定向**：启动器只对子进程设置：
   - `RUNE_DIRS_ROOT=<root>\data\rune`（官方 `rune::dirs` 钩子：应用 `opencode.sqlite`、缓存、日志、状态、浏览器引擎等全部进入该 root）
   - `XDG_DATA_HOME=<data>\data`、`XDG_CONFIG_HOME=<data>\config`、`XDG_CACHE_HOME=<data>\cache`、`XDG_STATE_HOME=<data>\state`、`OPENCODE_CONFIG_DIR=<data>\config\opencode`（CLI 引擎的数据库/auth/config/skills/state）
   - `USERPROFILE`/`HOME`=`<data>\home`、`APPDATA`/`LOCALAPPDATA` 指向 `<data>\home\AppData\*`、`TEMP/TMP/TMPDIR=<data>\tmp`
   - `OPENCODE_DISABLE_AUTOUPDATE=1`（加上 `RUNE_DIRS_ROOT` 本身已使官方更新器休眠）
   - 启动前清除继承的 `OPENCODE*`、`RUNE*`、`XDG_*`，避免从其它 OpenCode 终端启动时被污染。
3. **服务端口隔离**：预写 `data\config\opencode\service.json` 端口于 28895–28995，避开原版 28894；注册文件在 `data\state\opencode\service.json`。仅当 PID 存活且映像路径在当前 root 下、`/api/info`（Basic Auth）返回 200 且 version/pid 匹配时才复用；否则若本 root 无存活实例，则把旧注册隔离为 `service.json.stale-<纳秒时间戳>-<pid>[-<suffix>]` 并重新选空闲端口；隔离失败则写日志+弹窗并中止启动（不把不可信注册暴露给 app）；若有存活实例则不改写配置（官方单实例接管）。
4. **停止/升级**：
   - `Stop-Portable.ps1` 仅处理可执行路径在当前 root 下的 `OpenCode-Desktop`（兼容 `opencode-desktop`）与 `opencode-cli`；先停 Desktop，再以完整 2.6 环境调用 `opencode-cli.exe service stop`，再有界清理；不碰原版。
   - `Update-Portable.ps1` 默认目标 2.6.7 / pinned SHA256；通过官方安装器 `--stage` 解包、校验版本/文件、备份当前程序到 `backup\program-<old>-<stamp>`、映射改名替换并清理旧 Electron 残留、失败自动 robocopy 回滚、重新生成 `VERSIONS.md` 与 `SHA256SUMS.txt`；不依赖 7z/Node/asar。
5. **数据迁移**：2.6.7 CLI 数据库与 2.5.1 同源（`data\data\opencode\opencode.db`），复制原 `data\config` + `data\data` 后首次启动自动应用 75→80 migration（新增 `session_asset`/`workspace`/`worktree`/`blob_ref_v2` 等表），486 会话 / 68,320 消息 / 134,308 part 全部保留；2.5.1 的 `data\desktop` 若存在可作为 Electron UI 状态种子（本次源无该目录）。交付包 DB 已迁移到 80 并已清理运行期目录。

## 4. 验证结果

完整明细见 `docs/dev/TEST_REPORT-2.6.7.md`。摘要：

- **独立 reviewer 第一轮（全量）**：PASS。覆盖产物完整性、官方字节一致性、486 会话迁移、副本启动/UI/截图/新会话 prompt 返回 `PORTABLE_OK`/重启持久、数据全部在便携目录、真实 AppData 无新增、注册表/快捷方式无变化、原版 2.4.2 与 28894 保护、双副本端口隔离（28895/28896）+ 中文空格路径 + 最小 PATH + 污染环境变量 + 陈旧注册隔离、Stop `-WhatIf`/already-stopped、Update `-Force`/up-to-date/运行拒绝/坏包/回滚注入、maker zip 干净目录最小 PATH 制作并启动、`install.bat` 带参无参、`build.ps1` 重建、`-DataFrom` 迁移。
- **修复后第二轮新 reviewer（复验）**：PASS。启动器单测 16/16、重建哈希一致、隔离命名与失败中止实测/单测、Update 的 VERSIONS 字段与 SHA 排除 pycache、最终包 data/DB 不变、maker zip 16 条目逐条 hash 与 payload 同步、原版/注册表/快捷方式未变、无进程残留。
- **总控最终核验**：
  - F: 盘新副本（`F:\OpenCode-Portable`）实测启动：端口 28895、`/api/info` 2.6.7、窗口标题 `OpenCode`、`/api/session` 首页 50 条首条 `ses_dd8af...`、Stop exit 0 / 0 进程 / 28894 原版仍在；清理后 data 仅 config/data，DB `F5BE...E7261`、integrity ok、486/68320/134308/80，SHA 147 行 0 bad。
  - D: 最终包未被测试修改（launcher `E507...`、DB `F5BE...`、data 仅 config/data、147 条 SHA 0 bad）。
  - 原版基线：`OpenCode.exe` `D61FB68E...74313`、`app.asar` `A708A3E7...D8E4B`、`opencode.json` `5196E28B...FE10C2` 与基线一致；协议注册表仍指原版；28894 `/api/info` 2.4.2 / pid 20864。

## 5. 非阻塞遗留（不影响交付）

1. 2 处文案未同步隔离文件名新格式（`PortableLauncher/README.md`、`build/portable-README.md` 仍写 `service.json.stale-<timestamp>`；实现为纳秒时间戳+PID+可选后缀）。
2. `docs/BACKUP.md` 的 SHA256SUMS 排除说明未显式列 `__pycache__`/`*.pyc`（`build/portable-README.md` 已列）。
3. VERSIONS 的 Installer 文件名：maker 用传入文件名、Update 用规范化名；当前 2.6.7 两者一致，仅异名安装包时外观差异。

## 6. 限制 / 风险 / 未验证

1. **U 盘实体未测**：本机无可用 Removable 设备；已实测 D:、F: 不同盘符、中文/空格路径、C: 临时路径。
2. **首次运行体积/联网**：交付包已清理运行期目录；首次启动会把约 273 MB bundled CLI 复制到 `data\rune\data\rune-opencode\cli\<ver>-x64-<fp>\`；浏览器/Office 引擎会在首次空闲时按需下载（本机实测约 800 MB）到 `data\rune\state\co.anomaly.opencode\browser-engine`，首次使用浏览器类功能需联网。
3. **`RUNE_DIRS_ROOT`** 是官方隔离/测试钩子，未来大版本可能变化；已固定 2.6.7 并记录风险/兜底方向。
4. **升级脚本范围**：`Update-Portable.ps1` 仅面向 2.6+ 布局；2.5.1 Electron 包升级需用 `install.bat -DataFrom` 或 maker `-DataFrom` 新建 2.6.7 包。
5. 非常大的历史会话在 UI 预览可能较慢，数据完整。
6. 本机原版仍是 2.4.2（未升级/未触碰），任务目标为 2.6.7 便携版。
7. 仓库未含完整便携大 zip（约 1.6 GB，无法直接进 git）；完整包在本机 D:/F: 目录，GitHub 仓库含源码/脚本/文档/maker zip，`install.bat` 可一键自动下载官方安装包生成新包（无历史数据）；旧 2.5.1 完整 zip 保留在本地 `dist\OpenCode-Portable-2.5.1.zip`（ignored）。

## 7. Git 收尾

- 分支 `main`；提交本次 2.6.7 源码/脚本/文档/测试计划/验收报告/maker payload/zip 更新。
- 标签：`v2.5.1`（前版，已推）；`v2.6.7`（本次最终提交，annotated tag）。
- 已 push `main` 与 `v2.6.7` 到 `origin`（`git@github.com:cyzhou9610/opencode-portable.git`）；具体提交哈希见 `git log -1` / `git show v2.6.7`。
- 未执行 NAS 上传（按用户要求不碰 NAS）；未创建 GitHub Release（环境无 `gh` 认证；完整 zip 体积大）。
