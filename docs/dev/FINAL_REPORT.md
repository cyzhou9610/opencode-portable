# OpenCode Desktop 2.5.1 Windows 绿色便携版 — 最终报告

日期：2026-12-13
项目目录：`D:\code\opencode-portable`
交付目录：`D:\code\opencode-portable\OpenCode-Portable`
Git 远端：`git@github.com:cyzhou9610/opencode-portable.git`

## 1. 目标与需求变更

- 原始任务：基于 OpenCode Desktop 2.4.6 制作 Windows 绿色便携版，保留官方 UI/功能，数据全部落在程序目录，不影响本机已安装版本。
- 需求变更：用户 2026-12-13 明确要求“用最新的版本”，目标改为当前最新 **2.5.1**（2026-12-09 发布）。
- 本机实际安装的是 **2.4.2**（任务书最初写 2.4.6，已如实记录）；构建目标按用户最终要求为 2.5.1，原版 2.4.2 未被升级/改动。

## 2. 交付物

| 交付物 | 位置 |
| --- | --- |
| 便携版完整目录 | `OpenCode-Portable\`（约 2.4 GB，含迁移数据） |
| 启动器源码 | `PortableLauncher\main.go`、`main_test.go`、`build.ps1` |
| 构建脚本 | `build.ps1`、`build\patch-asar.js` |
| 迁移/备份/升级工具 | `tools\migrate.py`、`backup_original.py`、`backup_portable.py`、`Update-Portable.ps1`、`Stop-Portable.ps1`、`patch-asar.js`；根目录 `Stop-OpenCode.bat`、`Update-OpenCode.bat` |
| 一键制作器 | `maker\init.bat`（主入口）、`Make-Portable.bat`、`Make-Portable.ps1`、`payload\`、`tools\7z.exe`；发布包 `dist\OpenCodePortableMaker.zip`（3,340,458 bytes / SHA256 `B024A1DB...22F1`） |
| 文档 | `README.md`、`docs\MIGRATION.md`、`docs\BACKUP.md`、`VERSIONS.md`、`TEST_PLAN.md` |
| 校验和 | `OpenCode-Portable\SHA256SUMS.txt`（112 行，程序/工具/文档/两个 bat） |
| 测试报告 | `TEST_REPORT.md`（含 reviewer 复验） |
| 工作日志 | `build\WORKLOG-T1.md`、`docs\WORKLOG-T2.md` |

## 3. 技术方案（最小修改）

1. 官方 2.5.1 安装包解包，保留官方 `OpenCode-Desktop.exe`、`resources`、`opencode-cli.exe`；官方二进制 hash 与安装包一致。
2. 官方自带 `OPENCODE_DESKTOP_TEST_ROOT` 钩子重定向 XDG 四目录 + Electron `userData`/`sessionData`；启动器额外重定向 `USERPROFILE/HOME/APPDATA/LOCALAPPDATA`，避免 Windows 上 `XDG_STATE_HOME` 被官方代码删除后服务注册泄漏到真实用户目录。
3. 启动器在 `data\config\opencode\service.json` 预写 28895–28995 空闲端口；多副本场景校验注册 PID 路径 + `/api/info` 密码/版本/PID，避免副本 B 复用副本 A 的服务。
4. `app.asar` 仅 14 字节等长补丁：`L.isPackaged||` → `false&&false||`，让打包版遵守 `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1`，不写 `HKCU\Software\Classes\opencode`。文件大小/偏移不变。
5. 删除 `resources\app-update.yml`，按官方逻辑禁用自动更新；升级由 `Update-Portable.ps1` 手动完成（升级时重新应用 14 字节补丁）。
6. 迁移使用 SQLite 只读 URI + Backup API；排除原版 `service.json`/`service-*.json`；默认搬 DB/config，`--with-attachments` 搬 snapshot/tool-output/shell/repos（约 113MB），worktree 19.5GB 默认不搬。
7. `tools\Stop-Portable.ps1`：移动/复制目录前先停当前 root 的 Desktop，再优雅停服务并有界清理残留 CLI；不碰原版。

## 4. 验证结果（总控自测）

| 项 | 结果 |
| --- | --- |
| 版本 | 2.5.1（asar/CLI/主程序一致） |
| 安装包 SHA256 | `439BABEE...CE45`（官方一致） |
| app.asar | 官方 `AFD79A2F...AC56` → 便携 `1564644D...18E8`（仅 14 字节补丁，大小不变） |
| 启动器 | 5,138,944 bytes，SHA256 `4D2919AAD4ED1D63DA44734BE85A9D715E3CCA943D9B32E21B29E07720A4664E`（2026-12-14 修复 HideWindow，双击即显示窗口） |
| UI | 官方 Desktop 主界面截图：`test-data\final-ui-clean.png` 等 |
| 服务 | 便携 28895，原版 28894 仍 2.4.2 |
| 历史 | 486 sessions / 68,256 messages / 134,228 parts；integrity ok；旧会话消息可读 |
| 新会话 | `Portable smoke` prompt 返回 `PORTABLE_OK`（build agent + opencode-go/deepseek-v4.1-flash） |
| 重启 | 历史/新会话持久 |
| 多副本 | A=28895，B=28896；PID/DB 分开；标记会话不串 |
| 路径 | 中文+空格 D:、F: 不同盘符正常；U 盘无设备未验证 |
| 隔离 | handle64 对原版路径 NO_MATCHES |
| 原版保护 | 程序/配置 hash 与基线一致；DB integrity ok；注册表指回原版 |
| 注册表 | 最终包启动后 opencode 协议仍指原版；便携路径 0 次 |
| 停止工具 | `Stop-Portable.ps1` / `Stop-OpenCode.bat` 实测 6 进程 → 0，service stop exit 0，原版 28894/2.4.2 不受影响；`-WhatIf` 不停止 |
| 升级工具 | `Update-OpenCode.bat` / `Update-Portable.ps1`：D:/F: 无参数 up-to-date exit 0；副本 `-Force` 真实升级 exit 0、asar PATCHED、data/launcher 保留、SHA 112 行 0 bad |
| 从零构建 | `build.ps1 -PortableDir test-portable\fresh7` exit 0：launcher OpenCodeStart 4D29、asar PATCHED、tools 6（含 Stop 8583）/docs 3/VERSIONS/两个 bat 齐全、SHA256SUMS 112 行 0 bad；当前 README 为 `985126...`（含 Stop/Update 文档） |
| 一键制作器 | `maker\init.bat` 无 installer 自动下载官方 2.5.1、校验 SHA256、解包/补丁/启动器/数据骨架/SHA 全自动；fresh 输出 0 sessions，`-DataFrom` 输出 486 sessions/integrity ok；无 Node/Go 的最小 PATH 测试通过；maker zip 3.34MB |

## 5. 测试事故与恢复

早期未打 14 字节补丁的 2.5.1 测试曾把 `HKCU\Software\Classes\opencode\shell\open\command` 指向测试副本。已导出备份并恢复为原版安装路径；原始会话/DB/配置未受影响。最终包已通过补丁避免再次发生，测试报告如实记录。

## 6. 未完成项 / 风险 / 限制

1. **U 盘实体未验证**：本机无 Removable 设备；已在 D:/F: 不同盘符 + 中文/空格路径实测。
2. **大会话 UI**：2.5.1 渲染器预览 3,000+ parts 的旧会话可能长时间白屏；原 2.4.2 可开。数据全部保留；交付包把 1-part 会话排到最前，首次启动显示列表。大会话仍可打开但可能较慢。
3. **官方 test-root 钩子**是测试钩子，未来版本可能移除；升级时 build.ps1 会因 asar 唯一匹配失败而中止，需要更新补丁。
4. **DB 绝对路径**：换机器后旧项目目录不存在时文件操作失败；会话/消息仍可看。
5. **worktree 19.5GB 默认不迁移**；需要时 `--with-worktree`。
6. 必须用 `OpenCodeStart.exe` 启动；直接运行 `OpenCode-Desktop.exe` 会绕过便携 env。
7. 便携服务默认可能在退出后继续运行；移动目录前结束该目录下 `opencode-cli.exe`（README 已说明）。
8. 本机原版 Desktop 实测 2.4.2，与最初任务书“2.4.6”不一致；已按用户最终要求构建 2.5.1。
9. 迁移配置里的 `mcp.servers.browse` 可能指向原机器绝对路径；换机器后如无该 exe，browse MCP 会失败，但不影响 Desktop/模型/会话/Skills。

## 7. 独立 reviewer 复验

- 第一轮（FAIL）：`Update-Portable.ps1` 默认 `-PortableRoot` 不可用；F: 副本旧启动器；验收基线 hash 不一致；data 有运行期残留；文档小问题。
- 第二轮（PASS）：上述 FAIL 项全部修复并复验通过；最终包 486 sessions、`PORTABLE_REVIEW2_OK`、A/B 28895/28896、handle NO_MATCHES、原版 2.4.2/注册表不变；非阻塞项为 F: 测试副本文档、`build.ps1` 从零复现、data 运行期目录（已清理）。
- 第三轮（FAIL）：Stop-Portable 首次运行竞态（Desktop 重新拉起 CLI）；build.ps1 的 README 模板未同步；FINAL_REPORT 109→110；data/debug.log 残留；新工具/模板未 git add。已修：Stop-Portable 先停 Desktop → service stop → 有界循环，连续 3 次 exit 0/0 进程；README 模板同步为 `9386E1CC...`，fresh-build3 README 同 hash、Stop `8583419C...`、SHA 110 行 0 bad；最终包 SHA 110 行 0 bad、data 清理。
- 第四轮（FAIL→修复）：README 模板仍旧、fresh-build2 Stop 旧版、文档停止顺序旧；已同步模板/fresh-build3 并修文档。
- 第五轮（PASS）：模板/fresh-build3/最终包 README 三处 `9386E1CC...`；fresh3 Stop `8583419C.../11,506`；两个包 SHA256SUMS 110 行 0 bad；最终包 486 sessions/integrity ok；启动→Stop-Portable exit 0/0 进程/28895 关闭；原版程序/config/注册表/28894 2.4.2 不变。无硬失败。
- 收尾（关闭 bat）：新增 `Stop-OpenCode.bat`（双击关闭，包装 Stop-Portable.ps1）。D:/F:/fresh6 实测启动→双击 bat 停止：exit 0、0 残留、28895 关闭、原版 28894/2.4.2 不受影响；两个包 SHA256SUMS 111 行 0 bad。
- 收尾（升级 bat）：新增 `Update-OpenCode.bat`（先 Stop-Portable，再 Update-Portable，成功/失败 pause）。D:/F: 无参数 up-to-date exit 0；副本 `-Force` 真实升级 exit 0、asar PATCHED、data/launcher 保留；D:/F:/fresh7 SHA 112 行 0 bad（含两个 bat）。
- 收尾（一键制作器）：新增 `maker\init.bat` / `Make-Portable.ps1`；无 installer 时自动下载官方 2.5.1、校验、解包、改名、打补丁、放启动器/工具、建 data、生成 SHA；`-DataFrom` 可复制 486 会话；无 Node/Go 测试通过。`dist\OpenCodePortableMaker.zip` 3,340,458 B / `B024A1DB...22F1`。
- 启动器最终：`OpenCodeStart.exe` 5,138,944 / `4D2919AA...664E`；D/F/fresh5 窗口首次 `IsWindowVisible=True`。
- 非阻塞：TEST_REPORT 历史段保留旧 hash `3CB14060...`（明确标注历史）；第五轮启动测试在最终 data 生成运行期目录（交付前清理）。

## 8. Git push

- 仓库：`git@github.com:cyzhou9610/opencode-portable.git`
- 分支：`main`
- 提交：主提交 `dc6c5ca5a29ea21f38d077535535a631ee54ce59`（`main`）；后续文档提交已 push，最新 HEAD 见 `git log -1`。
- Push：**成功**；`git ls-remote origin` 返回 `refs/heads/main` 指向最新 HEAD。
- 说明：`OpenCode-Portable/` 二进制目录被 `.gitignore` 排除；仓库提交源码/脚本/文档/测试报告。最终便携包在 `D:\code\opencode-portable\OpenCode-Portable`，另有 F 盘副本 `F:\OpenCode-Portable`（启动 1.7s，486 sessions，已清理运行期 data）。
