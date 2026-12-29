# OpenCode Desktop 2.6.7 Windows 便携版 — 验收测试报告

日期：2026-12-29
对应计划：`docs/dev/PLAN-2.6.7.md`、`docs/dev/TEST_PLAN-2.6.7.md`
最终交付：`D:\code\opencode-portable\OpenCode-Portable`（另有 `F:\OpenCode-Portable` 2.6.7 副本）

## 1. 验收结论

**PASS（无阻塞项）**。两轮独立 reviewer 验收 + 总控最终核验均通过。

- 第一轮 reviewer 结论：**PASS**（全量验收，无阻塞项；提出 8 条低风险/文档建议）。
- 按建议修复后，第二轮由**新 reviewer 会话**独立复验：**PASS**（无阻塞项；剩 3 条纯文案/外观级建议）。
- 总控最终核验：D:/F: 双盘、原版 2.4.2 保护、基线 hash/注册表/协议/28894 服务全部一致。

## 2. 最终产物关键值

| 项目 | 值 |
| --- | --- |
| 目标版本 | 2.6.7（源码 tag `v2.6.7`，commit `e78283a2217c8c7501c5b45a4687ab1781f8e8c2`） |
| 官方安装包 | 166,459,784 bytes，SHA256 `A1C01F9824289EAB1DBF34ABCF0BAF4C96D2BFCCA121EB4F81AE53109B0C120C` |
| `OpenCodeStart.exe` | 5,145,600 bytes，SHA256 `E507C3BA7CB7E2D2A6602EC6F7196122BAA488A48F5142921CF876E39E912B88` |
| `OpenCode-Desktop.exe` | 343,432 bytes，SHA256 `660FF1DA85E1B54B0520412613BDB7A7B9E60871D352DAE731DA25F560AD0283`（官方 thin loader 仅改名） |
| `OpenCode-Desktop.dll` | 167,098,248 bytes，SHA256 `416C744C9722356DEE1B3168D9825300A37ED3525D3ED06838493D57AF6A4C1D`（官方 2.6.7 仅改名） |
| `opencode-cli.exe` | 273,401,224 bytes，SHA256 `28499B3E75EACB560F2C0DDFA83426A74AA9341B5EE589416ADAF69CE6A229BB` |
| `opencode-cli.version` | `2.6.7` |
| `SHA256SUMS.txt` | 147 行，自检 0 bad（排除 data/backup/自身/pycache） |
| `opencode.db` | SHA256 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`；`integrity_check=ok`；`session_v2=486`、`session_message=68,320`、`session_part=134,308`、`migration=80` |
| `dist\OpenCodePortableMaker.zip` | 2,286,412 bytes，SHA256 `182FDD09600D9552C9BD1C2969F8F469CA1A909847C7C5CC0F0171595AD33F15`（16 entries） |
| 旧 2.5.1 备份 | `D:\code\opencode-portable\backup\OpenCode-Portable-2.5.1`；`F:\OpenCode-Portable-2.5.1` |

## 3. 第一轮独立 reviewer 验收（全量）

测试对象为最终交付包（只读）的完整副本 `build\review-2.6.7\copy1`、`copy2`（中文+空格路径）等，证据保留在 `build\review-2.6.7\evidence\`。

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
| Maker zip/payload/repo | PASS：zip 2,286,412 bytes `182FDD09...D33F15` 与 dist README 一致，16 条目逐条与 maker 磁盘 hash 一致；`maker\payload\OpenCodeStart.exe` 已不被 gitignore 忽略；payload tools/docs/README 与仓库/最终包同步；`tests\t2_update_fixture.py` 改造后运行成功；`git status` 仅预期变更 + 4 个待提交新文件；无 scratch 误入 |
| 原版保护/清理 | PASS：原版 exe `D61FB68E...74313`、asar `A708A3E7...D8E4B`、7 个 OpenCode + 1 个 CLI 进程 PID 不变；协议注册表指向原版；快捷方式无新增；最终包全程只读；scratch 删除、进程 0 |

第二轮剩余非阻塞建议（纯文案/外观，不影响功能）：
1. `PortableLauncher/README.md`、`build/portable-README.md` 对隔离文件名的描述仍写 `service.json.stale-<timestamp>`，实现已是 `service.json.stale-<纳秒时间戳>-<pid>[-<suffix>]`。
2. `docs/BACKUP.md` 的 SHA256SUMS 排除清单未显式提到 `__pycache__`/`*.pyc`（`build/portable-README.md` 已写）。
3. VERSIONS 里 Installer 文件名：maker 用传入文件名，Update 用规范化 `opencode-desktop-win-x64-v2.6.7.exe`；当前交付/更新结果一致，仅传入异名安装包时外观差异。

## 5. 总控最终核验（D:/F: 双盘）

- **F: 盘实测**：旧 `F:\OpenCode-Portable`（2.5.1）移至 `F:\OpenCode-Portable-2.5.1`；新 2.6.7 复制到 `F:\OpenCode-Portable`（4365 文件）。通过 `F:\OpenCode-Portable\OpenCodeStart.exe` 启动：Desktop 进程 `F:\OpenCode-Portable\OpenCode-Desktop.exe`、CLI 进程在 `F:\OpenCode-Portable\data\rune\data\rune-opencode\cli\2.6.7-x64-28499b3e75ea\`、端口 28895、`/api/info` 2.6.7 / path F:、窗口标题 `OpenCode`；`/api/session` 首页 50 条、首条 `ses_dd8af1327ffeDkPVQ31l8CakC9`；`Stop-Portable.ps1` exit 0 / 0 残留 / 28894 原版仍监听。
- 清理 F: 运行期数据后：`data` 仅 `config`、`data`；DB SHA 仍 `F5BE...E7261`、integrity ok、486/68320/134308/migration80；`SHA256SUMS` 147 行 0 bad。
- **D: 最终包**核验未被测试改动：`OpenCodeStart.exe` `E507...2B88`、DB `F5BE...E7261`、`data` 仅 config/data。
- **原版基线**对照：`OpenCode.exe` `D61FB68E...74313`、`app.asar` `A708A3E7...D8E4B`、`~/.config/opencode/opencode.json` `5196E28B...FE10C2` 与基线一致；`HKCU\Software\Classes\opencode\shell\open\command` 仍为原版；28894 `/api/info` = 2.4.2 / pid 20864。
- 总控自验 `docs`/SHA/DB 独立脚本与 artifact hash 全部一致；无测试进程残留。

## 6. 未验证项 / 限制

1. **U 盘实体运行未测**：本机无可用 Removable 设备；已实测 D:、F: 不同盘符 + 中文/空格路径 + C: 临时路径。
2. 浏览器/Office 引擎首次空闲时按需下载（本机实测约 800 MB，落在 `data\rune\state\co.anomaly.opencode\browser-engine`）；交付包已清理运行期目录，首次使用浏览器类功能需联网。
3. 首次启动会把 bundled CLI 复制到 `data\rune\data\rune-opencode\cli\<ver>-x64-<fp>\`（约 273 MB）。
4. `RUNE_DIRS_ROOT` 是官方隔离/测试钩子，未来大版本可能改变；固定 2.6.7 已记录兜底。
5. `Update-Portable.ps1` 只对 2.6+ 便携根生效；2.5.1 Electron 根升级需用 `install.bat -DataFrom` / `maker\Make-Portable.ps1 -DataFrom` 新建 2.6.7 包。
6. 非常大的历史会话（数千 parts）UI 预览可能较慢，数据完整。
