# OpenCode Desktop 2.5.1 便携版 — 测试报告

测试对象：`D:\code\opencode-portable\OpenCode-Portable\`
构建版本：OpenCode Desktop **2.5.1**（官方 win-x64，2026-12-09）
源码：`anomalyco/opencode` tag `v2.5.1`，commit `d98c6c183c72d0f9aa66108721b2a27c04936df2`

> 本报告区分 **已实际验证**、**仅源码确认**、**尚未验证**、**存在限制**。总控自测证据在 `test-data\` 与 `build\work\`；独立 reviewer 复验见文末。

## 1. 构建与版本（已实际验证）

| 项目 | 结果 |
| --- | --- |
| 官方安装包 | `opencode-desktop-win-x64-v2.5.1.exe`，277,937,808 bytes |
| 安装包 SHA256 | `439BABEEB4C62CB9E468F96281835CEEA975D2D6F99C13F3337F72197B90CE45`（与官方 SHA256SUMS 一致） |
| `resources/opencode-cli.version` | `2.5.1` |
| `resources/app.asar` package.json | `2.5.1` |
| 官方 app.asar SHA256 | `AFD79A2F8B28A2BA960F0A9BA06B93AE4D96E56AFD4B14D144A87E98A844AC56` |
| 便携 app.asar SHA256 | `1564644DD5EF1EEA49D1676FA8B04DBE53663234C7F69AF3638B216504EB18E8`（仅 14 字节等长补丁，大小 256,552,764 不变） |
| 启动器 | `OpenCodeStart.exe`，5,138,944 bytes，SHA256 `4D2919AAD4ED1D63DA44734BE85A9D715E3CCA943D9B32E21B29E07720A4664E` |
| 自动更新 | `resources/app-update.yml` 不存在；main.log 记录 `auto updater disabled, app-update.yml is missing` |
| 官方资源 | `OpenCode-Desktop.exe` / `opencode-cli.exe` hash 与官方解包一致 |

> 2026-12-14 更新：启动器移除 `HideWindow: true` 并重新编译，双击/Start-Process 后官方窗口立即可见。
> D:/F: 与 fresh5 实测 Win32 EnumWindows `title=OpenCode`、`IsWindowVisible=True`；D/F 各 486 sessions。
> 上表为当前最终值；文末 2026-12-13 reviewer 记录中的 `3DB1.../5,139,456` 为历史值。

## 2. 启动与 UI（已实际验证）

- 双击 `OpenCode-Portable\OpenCodeStart.exe` 启动；窗口标题 `OpenCode`（Win32 EnumWindows + 截图）。
- 主界面截图：`test-data\final-ui-clean.png`、`final-ui-restart-history.png`、`final-ui-f-drive.png`。
- 界面显示会话列表、项目、添加项目、Automations、设置、帮助；历史会话行可见。
- 首次启动会由启动器预写 `data\desktop\opencode.settings` 的 `firstLaunchOnboardingComplete=true`，跳过 onboarding 白屏。
- 关闭后重启，历史和新会话仍在。

## 3. 服务与端口（已实际验证）

| 项目 | 结果 |
| --- | --- |
| 便携服务 | `http://127.0.0.1:28895`，版本 2.5.1 |
| 注册文件 | `data\home\.local\state\opencode\service.json` |
| 原版服务 | `http://127.0.0.1:28894`，版本 2.4.2，PID 24960 |
| 端口冲突 | 便携 ≠ 原版；原版 28894 全程可用 |
| 多副本 | A（最终包）=28895，B（F: 副本）=28896；PID/路径/DB 分开；A 的标记会话在 B 不可见 |
| 注册表 | `HKCU\Software\Classes\opencode\shell\open\command` 始终指向原版安装路径；便携路径出现 0 次 |

## 4. 数据迁移（已实际验证）

迁移命令：

```powershell
python tools\migrate.py --portable-root .\OpenCode-Portable --source-home C:\Users\cyzhou --with-attachments
```

| 项目 | 结果 |
| --- | --- |
| 源 DB | `~\.local\share\opencode\opencode.db`，约 998 MB（迁移时） |
| 目标 DB | `OpenCode-Portable\data\data\opencode\opencode.db`，998,096,896 bytes |
| 备份 | `OpenCode-Portable\backup\original-20261213-121326\`（迁移后移到项目 `backup\` 保留） |
| integrity_check | `ok` |
| 迁移计数 | 486 sessions / 68,256 messages / 134,228 parts（迁移时；源仍在被当前会话写入） |
| 源写入 | 无；源 DB 只通过 `mode=ro` + Backup API 读取 |
| 历史消息 | 旧会话 `ses_dd8af1327ffeDkPVQ31l8CakC9` 通过 `/api/session/{id}/message` 返回 3 条消息 |
| 新会话 | 创建 `Portable smoke`，prompt 返回 `PORTABLE_OK`（agent=build，model=opencode-go/deepseek-v4.1-flash） |
| 重启 | 关闭/重启后 486 个会话仍在，新会话消息仍在 |

> 说明：原版 `auth.json` 不存在；凭据在 SQLite `credential` 表，随 DB 副本迁移。迁移后 prompt 成功，证明 provider 凭据可用。

## 5. 数据隔离（已实际验证）

- `handle64.exe -p <便携所有相关 PID>` 过滤 `C:\Users\cyzhou\.local\share\opencode`、`C:\Users\cyzhou\.config\opencode`、`AppData\Roaming\ai.opencode.desktop` → **NO_MATCHES**。
- 便携进程 handle 指向 `F:\opencode-portable-测试\OpenCode 便携\...` / 最终包目录。
- 原版 `~\.local\state\opencode\service.json` mtime 在便携测试期间未变化（除原版自身重启写入外）。
- 便携 service.json/config/service.json 的密码/端口均独立；迁移排除原版 `service.json`，未复用原版 OpenTunnel 路由。

## 6. 原版保护（已实际验证）

| 项目 | 结果 |
| --- | --- |
| 原版 `OpenCode.exe` | SHA256 与基线一致 |
| 原版 `resources/app.asar` | SHA256 与基线一致 |
| 原版 `resources/opencode-cli.exe` | SHA256 与基线一致 |
| 原版 config（81 文件） | 0 个文件变化 |
| 原版 DB | `PRAGMA integrity_check=ok`；计数因当前会话自身写入增长（490 sessions / 68,604 messages / 134,919 parts），非便携版写入 |
| 原版 API | `http://127.0.0.1:28894/api/info` = 2.4.2 |
| 原版注册表 | 指向原版安装路径，未被便携版改写 |

> 测试事故与恢复：早期未打 14 字节补丁的测试曾把 `HKCU\Software\Classes\opencode\shell\open\command` 指向测试副本。已导出备份并恢复为 `"C:\Users\cyzhou\AppData\Local\Programs\ai.opencode.desktop\OpenCode.exe" "%1"`；最终包通过补丁避免再次发生。原始会话/DB 未受影响。

## 7. 路径测试（已实际验证）

| 场景 | 结果 |
| --- | --- |
| 当前目录/普通路径 | 正常启动，数据在 `data\` |
| 中文 + 空格 | `test-portable\中文 目录 测试\OpenCode 便携` 启动正常，服务/历史正常 |
| 更换盘符 | `F:\opencode-portable-测试\OpenCode 便携` 启动正常，服务 28895/28896 隔离，历史正常 |
| 整目录复制 | 复制后历史/新会话/配置随目录迁移 |
| U 盘实体 | **尚未验证**：本机无 Removable 设备（仅 C/D/F 固定盘） |

## 8. 环境测试（已实际验证）

| 场景 | 结果 |
| --- | --- |
| 非管理员 | 当前用户 `IsInRole(Administrator)=False`，便携版正常 |
| 不装 Node/Bun/npm | 最小 PATH（仅 `C:\Windows\System32;C:\Windows`）启动最终包：6 个进程、服务 2.5.1 正常，不依赖 Node/Bun/npm |
| 不写系统环境变量 | 启动器只改子进程 env；HKCU/HKLM Environment 未改 |
| 不写注册表 | 最终包启动后 opencode 协议键仍指原版；便携路径 0 次 |
| 不需要管理员 | 启动器无 manifest 提权，运行正常 |

## 9. 已知限制

1. **大会话 UI 慢/白屏**：2.5.1 渲染器在预览 3,000+ parts 的旧会话（如 `ses_d9aba...` 3,439 parts、`ses_de2b...` 4,050 parts）时可能长时间白屏；原 2.4.2 可开。迁移保留全部数据；交付包把 1-part 会话 `time_updated` 调到最前，首次启动显示列表。大会话仍可从列表打开，但可能较慢。
2. **U 盘实体未验证**（无设备）；已在 D:/F: 不同盘符 + 中文/空格路径实测。
3. **官方 test-root 钩子**是测试钩子，未来版本可能移除；升级时 build.ps1 会因 asar 唯一匹配失败而中止，需要更新补丁。
4. **DB 绝对路径**：换机器后旧项目目录不存在时，文件操作会失败；会话/消息仍可看。
5. **worktree 默认不迁移**（19.5 GB）；`--with-worktree` 可选。
6. **直接运行 `OpenCode-Desktop.exe`** 会绕过启动器 env，可能写协议注册表；必须用 `OpenCodeStart.exe`。
7. 便携服务默认在退出后可能继续运行；移动目录前需结束该目录下 `opencode-cli.exe`（README 已说明）。
8. 早期测试导致原版 service.json mtime 变化一次（内容仍 2.4.2/28894/24960）；后续未再变化，已如实记录。
9. 迁移的全局配置里 `mcp.servers.browse` 可能指向原机器的绝对路径；换机器后如无该 exe，browse MCP 会失败，但不影响 Desktop/模型/会话/Skills，可改路径或删除该 MCP 项。

## 10. 复现命令摘要

```powershell
# 构建
.\build.ps1

# 迁移（源只读）
python tools\migrate.py --portable-root .\OpenCode-Portable --source-home $env:USERPROFILE --with-attachments

# 便携服务 API（port/password 从 data\home\.local\state\opencode\service.json 读）
# GET /api/session?limit=5
# POST /api/session {"title":"..."}
# POST /api/session/{id}/prompt {"text":"..."}
# GET /api/session/{id}/message

# 隔离
handle64.exe -accepteula -p <pid> -nobanner | Select-String '\.local\\share\\opencode|\.config\\opencode|AppData\\Roaming\\ai.opencode.desktop'

# 原版保护
Get-FileHash <原版 exe/asar/cli> -Algorithm SHA256
python -c "import sqlite3; ... PRAGMA integrity_check ..."
```

## 11. 独立 reviewer 复验

> 本节为 2026-12-13 历史记录；其中 `3DB1.../5,139,456` 是修复窗口隐藏问题前的 launcher。
> 当前 launcher 为 `4D2919AA...664E` / 5,138,944 bytes（2026-12-14）。

### 第一轮（2026-12-13，FAIL）

reviewer 新会话、只读，亲自跑命令。核心功能（启动/UI/历史/新会话/文件操作/隔离/原版保护/多副本/中文+F: 路径/最小 PATH/迁移/备份/回滚）均实测通过；FAIL 项：

1. **[严重] `tools\Update-Portable.ps1` 默认 `-PortableRoot` 不可用**：无参数运行报 `Split-Path ... Path 为空字符串`，exit 1；README/docs 的无参数升级命令受影响。
2. **[中] F: 测试副本仍是旧启动器** `F225.../5,135,872`，不是最终 `3DB1.../5,139,456`；指定的“最终包 + F: 新启动器”组合未按字面验证。
3. **[中] 验收基线 hash 不一致**：任务书/早期计划写 `F225...`，最终产物为 `3DB1...`；需统一以最终可复现的 `3DB1...` 为准。
4. **[低] 最终包 `data` 有 reviewer 运行期残留**（`service.json.stale-*`、日志）。
5. **[低] 文档小问题**：VERSIONS build date、README `tools/` 说明、TEST_REPORT 最小 PATH 表述。

### 第一轮后的修复

- 最终启动器统一为 `3DB1.../5,139,456`；根/包内 VERSIONS、SHA256SUMS、TEST_REPORT、FINAL_REPORT 已同步。
- F: 副本启动器已替换为 `3DB1...`；最终包 + F: 双开复测：A=28895/PID 30424，B=28896/PID 28944，A 标记 `FINAL_F_MARKER` 在 B 不可见；测试后已清理。
- 最终包 `data` 已清理为仅 `config/` + `data/`（DB + attachments）；首次启动会由启动器重建运行期目录。清理后再次启动实测 486 sessions、服务 28895、注册表不变。
- `VERSIONS` build date 已由 D1 更新；README `tools/` 说明已改；最小 PATH 已改为“已实测”。
- `Update-Portable.ps1` 默认路径修复中（参数默认改为 `$null`，体内按脚本位置解析 `<portable>\tools` 的父目录，或项目根下的 `OpenCode-Portable`；待第二轮复验）。

### 第二轮复验（2026-12-13，PASS）

新 reviewer 会话、只读，复验第一轮 FAIL 项 + 回归，结论 **PASS**，无阻塞项：

- `Update-Portable.ps1` 默认 root：假根/项目根/包内 `tools` 无参数均 exit 0；显式 `-PortableRoot` 正常；Node 缺失 `-Force` 回滚成功。
- F: 副本启动器已为 `3DB1.../5,139,456`；最终包 + F: 双开 A=28895/PID 28236，B=28896/PID 29996；A 标记 `REVIEW2-A-MARKER-214911` 在 B 不可见；清理后 0 进程。
- 最终包：486 sessions、integrity ok；临时会话 prompt 返回 `PORTABLE_REVIEW2_OK`，DELETE 204，删除后 486。
- handle64：4 个便携 PID 共 225 行，过滤原版路径 **NO_MATCHES**。
- 原版：4 程序文件 hash 一致、81 config 0 diff、DB integrity ok（492 sessions）、API 2.4.2、注册表指原版。
- 中文+空格 D:/F:、最小 PATH、U 盘无设备（未验证）均按计划记录。
- 非阻塞：F: 测试副本的 VERSIONS/SHA256SUMS 还是旧启动器（测试副本，交付前刷新/删除）；`build.ps1` 从零构建不复制 tools/docs/README/VERSIONS（正在修）；最终 data 有本轮运行期目录（已清理）。

### 第三轮复验（2026-12-13，FAIL → 已修复）

第三轮 reviewer 发现：

- **[严重] Stop-Portable 首次运行竞态**：Stop 期间 Desktop 重新拉起 CLI，首次 exit 1 残留 1 个 CLI；重试 exit 0。
- **[中] build.ps1 的 README 模板未同步**：fresh-build README 不含 Stop-Portable；最终包 README 是手工版。
- **[低] FINAL_REPORT 仍写 109 行**（实际 110）。
- **[低] 最终包 data/debug.log 运行期残留**。
- **[低] `build\portable-README.md`、`tools\Stop-Portable.ps1` untracked**（提交前需 add）。

修复：

- Stop-Portable 改为**先停 Desktop → 再 service stop → 有界循环清理新出现进程**，两轮空扫描才成功；D2 连续 3 次实测 `exit 0 / remaining 0 / 28895 不监听 / 原版 28894 2.4.2`，`-WhatIf`/already-stopped 正常。
- `build\portable-README.md` 已同步为最终包 README（hash `9386E1CC...CBE5`）；fresh-build3 README 同 hash，tools 6（含新版 Stop-Portable `8583419C...`）/docs 3/SHA 110 行 0 bad。
- FINAL_REPORT 已改 110 行；最终包 SHA256SUMS 重建为 110 行 0 bad（Stop hash `8583419C...`）。
- 最终包 data 已清理为仅 `config/`+`data/`，`debug.log` 删除；提交时会 add 新工具/模板。

### 第四轮复验（FAIL → 已修复）

第四轮 reviewer 聚焦复验发现：

- **[高] README 模板与最终包不一致**：最终包 README 已改为新停止顺序（`9386E1CC...`），模板仍旧（`3CB14060...`）。
- **[中] fresh-build2 的 Stop-Portable 是旧版**（9,765 B / `163397...`），不是最终 `8583419C...`。
- **[低] 文档停止顺序描述仍写旧顺序**。
- 观察：窗口首次检查隐藏，但 main.log/服务/截图正常；验收期间最终包仍被并发修改（已冻结）。（2026-12-14 已移除启动器 `HideWindow: true` 并实测窗口立即可见。）

修复：模板同步为最终 README `9386E1CC...`；用新版 tools 重建 fresh-build3；文档停止顺序改为“先停 Desktop → service stop → 有界清理”；最终包 SHA256SUMS 110 行 0 bad。

### 第五轮复验（2026-12-13，PASS）

新 reviewer 会话只做最终一致性确认：

- `build\portable-README.md`、`test-portable\fresh-build3\README.md`、`OpenCode-Portable\README.md` 三处 SHA256 均为 `9386E1CC...CBE5`。
- fresh3 Stop-Portable `8583419C...` / 11,506 B；tools 6、docs 3、SHA256SUMS 110 行 0 bad；launcher 3DB/5,139,456；asar PATCHED 1564...；app-update.yml 不存在。
- 最终包 SHA256SUMS 110 行 0 bad；data 启动前仅 `config/`+`data/`；486 sessions/integrity ok。
- 启动→Stop-Portable：exit 0、remaining 0、0 进程、28895 关闭；原版 28894/2.4.2、程序/config/注册表不变。
- 结论：**可以交付 / 可以 push**。非阻塞：TEST_REPORT 历史段保留旧 hash；第五轮启动生成运行期 data（交付前已清理）。

### 收尾：Stop-OpenCode.bat / Update-OpenCode.bat（2026-12-14）

- 新增 `Stop-OpenCode.bat`（项目根/D:/F:/fresh6），双击调用 `tools\Stop-Portable.ps1`，支持 `%*` 参数；失败 pause，成功不 pause。
- 新增 `Update-OpenCode.bat`（项目根/D:/F:/fresh7）：先 Stop-Portable，再 Update-Portable；成功/失败都 pause；支持 `-Version`/`-Installer`/`-Force`。
- D:/F: 实测：启动 → 双击 Stop bat → `exit 0`、`remaining=[]`、0 进程、28895 关闭；原版 28894/2.4.2 不受影响。
- Update bat：D:/F: 无参数 up-to-date exit 0；副本 `-Force` 真实升级 exit 0、asar PATCHED、data/launcher 保留。
- D:/F:/fresh7 `SHA256SUMS` 均为 **112 行、0 bad**，包含两个 bat；fresh7 从零构建 exit 0。
- 启动器最终 `OpenCodeStart.exe` 5,138,944 / `4D2919AA...664E`；窗口首次 `IsWindowVisible=True`。

### 收尾：一键制作器 `maker\init.bat`（2026-12-14）

- `maker\init.bat` 无 installer 时自动下载官方 2.5.1（277,937,808 B / `439BABEE...CE45`），7-Zip 解包、改名、14 字节补丁、放启动器/工具、建 data、生成 SHA；不需要 Node/Go。
- fresh 输出：版本 2.5.1、asar PATCHED、OpenCodeStart 4D29、`SHA256SUMS` 112 行 0 bad、0 sessions、窗口可见、Stop 0 进程。
- `-DataFrom OpenCode-Portable`：486 sessions、integrity ok、窗口可见、Stop 0 进程。
- 最小 PATH（仅 System32/Windows）运行 maker：exit 0、112 行 0 bad。
- `dist\OpenCodePortableMaker.zip`：3,340,458 B / SHA256 `B024A1DB4299D47A5E630BC70F54BDD83FCBAA3C590EA44C57930614A27522F1`，含 `init.bat`/Make-Portable/payload/7z。
- 当前最终包/模板/payload README 已更新为 `985126324F3604C86D087D9F730C99E3D26B276200289790806094051598D98E`（含 Stop/Update 文档）。

### 收尾修复（第二轮非阻塞项）

- **Stop-Portable.ps1** 已加入 `tools/`：先停止当前 root 下的 `OpenCode-Desktop.exe`，再调用便携 `opencode-cli.exe service stop`，再有界循环清理残留 CLI；支持 `-WhatIf`。实测：最终包 6 进程 → 0，service stop exit 0，原版 28894/2.4.2 不受影响。
- **build.ps1 从零复现**：新增 `Install-SupportFiles`（复制 tools/docs/portable README 到 `$PortableDir`），`VERSIONS.md` 写到 `$PortableDir`；fresh 构建 `test-portable\fresh-build` exit 0，launcher `3DB.../5,139,456`、asar PATCHED、tools 6 文件、docs 3 文件、README/VERSIONS 存在、SHA256SUMS 110 行 0 bad。
- 最终包 `SHA256SUMS.txt` 已重建为 110 行（含 `tools/Stop-Portable.ps1`），逐行 0 bad。
- 最终包 `data` 已再次清理为仅 `config/` + `data/`（486 sessions、integrity ok）；首次启动会重建运行期目录。
- F: 测试副本已删除，避免旧 VERSIONS/SHA256SUMS 混淆；最终包+F: 多副本证据保留在第二轮 reviewer 记录。
