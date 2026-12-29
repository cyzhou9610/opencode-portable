# T2 WORKLOG — 数据迁移 / 备份 / 便携升级工具

> 历史文档：记录 2026-12-13 的 OpenCode Desktop **2.5.1** 迁移/备份/升级工作。
> 2.6.7 已改为 Rust 原生应用 + `RUNE_DIRS_ROOT`/XDG 布局，无需 Electron/asar/7z；
> 当前行为以 `docs/MIGRATION.md`、`docs/BACKUP.md` 为准。

日期：2026-12-13  
范围：`tools\migrate.py`、`tools\backup_original.py`、`tools\backup_portable.py`、
`tools\Update-Portable.ps1`、`docs\MIGRATION.md`、`docs\BACKUP.md`、`test-data\*`。  
最终目标版本：**OpenCode Desktop 2.5.1**（需求从 2.4.6 变更而来，见 §0）。

---

## 0. 需求变更记录（2.4.6 → 2.5.1）

用户于 2026-12-13 明确要求把便携目标版本改为 **2.5.1**：

- `tools\Update-Portable.ps1` 默认 `-Version` 已从 `2.4.6` 改为 `2.5.1`。
- 默认安装包 URL：`https://opencode.ai/files/bin/2.5.1/opencode-desktop-win-x64.exe`。
- 官方 SHA256：`439babeeb4c62cb9e468f96281835ceea975d2d6f99c13f3337f72197b90ce45`
  已作为 2.5.1 的内置 fallback（SHA256SUMS 不可达时使用）。
- `docs\MIGRATION.md`、`docs\BACKUP.md` 中所有“目标 2.4.6”均改为 2.5.1。
- 迁移/备份逻辑未改；源数据仍是本机 2.4.2（DB 已有 **64** 个 migration）。
- 后续隔离要求：迁移时**排除** `config\opencode\service.json` 和任意层级的
  `service-*.json`（原版服务密码 / OpenTunnel `remote.route` 不得进入便携 config）；
  便携 `service.json` 由启动器首次启动时用空闲端口生成。已实现并测试（见 §3.1）。
- 新增迁移选项（按实测大小）：
  - `--with-attachments`：只复制 `snapshot`（111.3 MB）、`tool-output`（1.5 MB）、
    `shell`（0.4 MB）、`repos`（0 MB），约 **113 MB**，不复制 worktree；
  - `--with-worktree`：显式复制 `worktree`（约 **19.5 GB**），默认关；
  - `--with-repos`：保留旧语义，等价于上述两者（全部五个目录）。
  - 备份/回滚/冲突检测/原数据自动备份均按所选目录同步处理。已测试（见 §3.1）。
- 升级补丁修复：`Update-Portable.ps1` 替换官方 `resources\app.asar` 后必须应用
  14 字节协议注册补丁，否则升级后便携版会重新写
  `HKCU\Software\Classes\opencode`。已新增 `tools\patch-asar.js`（仓库 + 便携包
  `tools`），升级时自动 patch、检查大小不变、`--check` 必须为 `PATCHED`，失败/无
  Node.js 自动回滚；官方/补丁后 SHA256 输出到 JSON。见 §3.5、§3.5b。
- 默认 `-PortableRoot` 修复：Windows PowerShell 5.1 的 param 默认表达式里
  `$PSScriptRoot` 为空，原写法会报 `Split-Path ... 空字符串`。已改为
  `-PortableRoot = $null`，在脚本体内解析：脚本在 `<root>\tools` 时取父目录；在项目根
  `tools` 时自动找 `OpenCode-Portable`；找不到再报错。见 §3.5c。
- 新增 `Update-OpenCode.bat`：双击升级入口。先 best-effort 调用
  `tools\Stop-Portable.ps1`，再调用 `tools\Update-Portable.ps1 %*`；成功/失败都
  pause，退出码透传；不 taskkill。已复制 D:/F: 包根；`build.ps1` fresh 构建会复制。
  见 §3.10。
- 新增 `Stop-OpenCode.bat`：双击安全停止便携版（内部只调用
  `tools\Stop-Portable.ps1`，支持 `-WhatIf` 等参数透传；失败 pause、成功不 pause）。
  已复制到 D:/F: 包根；`build.ps1` 的 `Install-SupportFiles` 会在 fresh 构建时复制。
  见 §3.9。
- 新增 `tools\Stop-Portable.ps1`：移动/复制前安全停止当前便携目录进程。先按启动器
  env 调用 `<root>\resources\opencode-cli.exe service stop`（15s 超时），再只停止
  完整路径位于当前 root 下的 `OpenCode-Desktop.exe`/`opencode-cli.exe`；`-WhatIf`
  只列出。支持默认 root 解析与显式 `-PortableRoot`。见 §3.8。
- 本机原版没有 `auth.json`；migrate 将缺失视为正常（日志不再报 WARNING），
  DB 副本会携带 `credential` 表。
- 2.5.1 的实际升级测试见 §3.5；用 `build\downloads\opencode-desktop-win-x64-v2.5.1.exe`
  实测 hash 与用户提供的值完全一致。

---

## 1. 约束遵守情况（用户明确要求“不要动本 opencode 会话”）

| 约束 | 执行情况 | 证据 |
| --- | --- | --- |
| 不停止/重启/关闭/杀死原版 OpenCode 进程 | 未操作任何原版 OpenCode 进程；未执行 taskkill/Stop-Process 针对 OpenCode | `Get-Process` 仅用于只读枚举；测试中仅启动并停止了自己创建的 `ping.exe`（进程守卫测试，见 §3.5） |
| 原版数据只读 | 所有真实 DB 访问使用 `file:...?mode=ro&immutable=0` + `PRAGMA query_only=ON` | §3.3 命令；源 `opencode.db`/`-shm` size/mtime 前后一致 |
| 不写入原版目录 | 未写 `~/.local/share/opencode`、`~/.config/opencode`、`%APPDATA%\ai.opencode.desktop` | 真实备份输出只写 `test-data\real-original-backup`；源 config 仅读取/复制 |
| 测试只写 test-data 等独立目录 | 所有测试产物在 `test-data\` 下（`t2-*` 与 `real-original-backup`）；未向 `OpenCode-Portable\data` 写入 | 见下各测试路径 |
| 需要关闭原版的测试跳过 | 没有需要关闭原版的测试；真实迁移留给 T3/后续 | 本 WORKLOG §5 |
| 不 git add/commit/push | 未执行任何 git 写操作 | — |

真实源库在备份期间 `opencode.db-wal` 的 mtime 变化，是因为原版 OpenCode 本身一直在写
自己的 WAL（本会话正在运行）。`opencode.db` 与 `opencode.db-shm` 的 size/mtime 前后
完全一致，说明备份工具没有修改数据库主体/共享内存。任务允许以 `mode=ro` 读 WAL。

---

## 2. 实现与文件

| 文件 | 行数/大小 | 说明 |
| --- | --- | --- |
| `tools\migrate.py` | 1100 行 / 40 KB | 只读源 + SQLite Backup API + 计数/完整性校验 + 原数据备份 + service 排除 + `--with-attachments/--with-worktree/--with-repos` + `--dry-run/--force/--skip-backup/--with-cache` |
| `tools\backup_original.py` | 507 行 / 18 KB | 原版 DB/auth/config 备份；`--with-attachments/--with-worktree/--with-repos`；含 manifest |
| `tools\backup_portable.py` | 455 行 / 16 KB | 便携 data 打包 zip；DB 先 SQLite backup；`--keep N`、`--verify`、跳过被锁文件 |
| `tools\Update-Portable.ps1` | 574 行 / 23 KB | 2.5.1 程序升级；自动解析便携根、下载/校验、7z 解包、先备份、替换、删除 app-update.yml、**应用/校验 14 字节 asar 补丁**、回滚、SHA256SUMS |
| `tools\patch-asar.js` | 89 行 / 3 KB | 构建/升级共用的 14 字节 app.asar 协议注册补丁；同时复制到 `OpenCode-Portable\tools\patch-asar.js` |
| `tools\Stop-Portable.ps1` | 335 行 / 11 KB | 安全停止当前便携 root 下的 Desktop/CLI：先 Desktop，再 `opencode-cli service stop`，最后 15s 有界清理；`-WhatIf`、already-stopped；同时复制到 `OpenCode-Portable\tools` |
| `Stop-OpenCode.bat` | 6 行 / 188 B | 双击包装：调用 `%~dp0tools\Stop-Portable.ps1 %*`；失败 pause、成功退出；项目根/D:/F: 包根均有 |
| `Update-OpenCode.bat` | 18 行 / 672 B | 双击升级：先 Stop-Portable（best effort），再 Update-Portable `%*`；始终 pause，退出码透传；项目根/D:/F:/fresh7 均有 |
| `build.ps1` | 563 行 / 23 KB | `Install-SupportFiles` 复制两个 bat 到 `$PortableDir`，fresh 构建包含 |
| `docs\MIGRATION.md` | 129 行 / 11 KB | 路径映射、DB 一致性、service 排除、附件/worktree 选项、命令、校验、限制 |
| `docs\BACKUP.md` | 191 行 / 16 KB | 原版备份、便携备份、恢复、升级前备份、默认 root 解析、asar 补丁、停止工具/bat、升级 bat、回滚 |
| `test-data\t2_test_migrate.py` | 430 行 / 18 KB | 合成源迁移测试（dry-run/实际/force/schema/service 排除/attachments/worktree） |
| `test-data\t2_test_wal.py` | 4 KB | 活 WAL 源快照 + 目标 sidecar 清理测试 |
| `test-data\t2_test_backup_portable.py` | 7 KB | zip/CRC/SQLite 副本/`--keep` 测试 |
| `test-data\t2_update_fixture.py` | 3 KB | 生成用于升级测试的假便携根 |

关键实现点：

- **只读源**：`sqlite_ro_uri()` 使用 `Path.as_uri() + "?mode=ro&immutable=0"`；
  `open_sqlite_ro()` 额外 `PRAGMA query_only=ON`。
- **快照一致**：源连接先 `BEGIN`，在同一连接上计 sessions/messages/parts，再
  `Connection.backup()`；备份后再次计数，确保读事务内快照未漂移。
- **表名探测**：优先 `sessions/messages/parts`，兼容 2.4.x 实际 schema
  `session_v2/session_message/session_part`；探测失败会打印实际表名并报错。
- **原子替换**：先写目标目录内临时 DB，校验计数 + `PRAGMA integrity_check` + SHA256，
  再 `os.replace` 到 `opencode.db`；替换前删除旧 `-wal`/`-shm`。
- **WAL sidecar 清理（本次修复）**：最终校验以只读方式打开 WAL 模式 DB 时，SQLite 可能
  创建空的 `-wal`/`-shm`；迁移成功后清理它们，并重新计算目标 DB SHA256 与已验证副本比较。
- **覆盖保护**：目标已有数据且无 `--force` 时拒绝；`--force` 先把现有便携数据备份到
  `backup\portable-pre-migrate-<UTC>`，再清除需要覆盖的文件。
- **备份失败保护**：原数据备份在触碰目标文件之前完成；`--skip-backup` 仅跳过源备份。
- **升级安全**：只处理便携目录内进程（按进程路径前缀）；检测到即拒绝，不杀进程；
  替换前 robocopy 备份程序文件；替换失败自动回滚；启动器哈希前后对比。
- **附件/worktree 选择**：`ATTACHMENT_DIRS=('snapshot','tool-output','shell','repos')`，
  `WORKTREE_DIR='worktree'`；`--with-attachments` 只复制前者，`--with-worktree` 只复制
  worktree，`--with-repos` 复制全部五个。目标冲突检测、`--force` 前置备份/清理、
  迁移后可选复制都使用同一个 `engine_dirs` 列表。

---

## 3. 实际测试（全部可复现）

### 3.1 合成源迁移（dry-run → 实际 → force → 新 schema）

命令：

```powershell
python test-data\t2_test_migrate.py
```

退出码：**0**。关键输出（`test-data\t2-migrate-test.log`）：

```
[test-migrate] dry-run exit=0 status=dry-run
[test-migrate] migration exit=0 status=ok duration=0.325s
[test-migrate] target counts: {'sessions': 4, 'messages': 11, 'parts': 13, 'integrity': 'ok'}
[test-migrate] backup counts: {'sessions': 4, 'messages': 11, 'parts': 13, 'integrity': 'ok'}
[test-migrate] migration without --force correctly refused
[test-migrate] forced migration exit=0 status=ok
[test-migrate] new-schema dry-run exit=0 tables={'sessions_table': 'session_v2', 'sessions': 2, 'messages_table': 'session_message', 'messages': 5, 'parts_table': 'session_part', 'parts': 6}
PASS: migrate.py dry-run + migration + force + schema detection
```

验证内容：

- dry-run 未创建目标目录；源 fixture 所有文件 size/mtime/SHA256 前后完全一致。
- 实际迁移目标 DB `sessions=4/messages=11/parts=13`，`integrity_check=ok`；auth SHA256
  与源一致；config 3 个文件全部存在；目标无 `-wal`。
- 原数据备份 `backup\original-*` 中 DB 计数一致、`integrity_check=ok`。
- 无 `--force` 时拒绝覆盖（退出码非 0）。
- `--force --with-cache --with-repos` 成功；`portable-pre-migrate-*` 备份存在；
  cache/repos 标记文件已复制；源 fixture 仍完全未变。
- 新 schema fixture（`session_v2/session_message/session_part`）自动选择正确表。
- **service 文件排除**：fixture 的源 config 含 `service.json`、`service-remote.json`、
  `nested/service.json` 三个文件；迁移后目标 config 只有
  `opencode.json`、`agents/developer.md`、`nested/opencode.json`、
  `skills/demo/SKILL.md`，三个 service 文件均不存在。JSON：
  `config_excluded=['service-remote.json','service.json','nested/service.json']`，
  `destination.config_excluded=[]`。原数据自动备份的 `manifest.json` 同样记录
  `config_excluded`，备份 `config/` 内不含 service 文件。源 fixture 中的三个 service
  文件保持原样（源未写）。`--force` 重跑后再次验证通过。
- `auth.json` 缺失路径：fixture 有 auth；真实备份场景无 auth，migrate 只输出正常
  说明并继续（“source auth.json not found ... skipping auth file”，不再是 WARNING，
  不报错）。
- **附件/worktree 选项**：
  - fixture 的源 engine 下创建了 `snapshot/snapshot.txt`、`tool-output/output.txt`、
    `shell/shell.txt`、`repos/repo-marker.txt`、`worktree/worktree.txt`。
  - 默认迁移后，目标 `data\data\opencode` 只有 DB/auth；上述五个目录均未复制（断言通过）。
  - `--force --with-cache --with-attachments`：`engine_dirs=['snapshot','tool-output','shell','repos']`；
    snapshot/tool-output/shell/repos 标记文件全部存在，worktree **不存在**；
    cache 标记存在；原目标备份存在。
  - `--force --with-worktree`：`engine_dirs=['worktree']`；worktree 复制成功；
    之前复制的 attachments 仍保留（该选项不会删除未请求目录）。
  - `--force --with-repos`：`engine_dirs=['snapshot','tool-output','shell','repos','worktree']`；
    五个目录标记全部存在，确认旧语义保留。
  - `backup_original.py --with-attachments`：输出 JSON
    `engine_dirs=['snapshot','tool-output','shell','repos']`，`engine/` 下无 worktree，
    snapshot 标记存在（独立命令，见 §3.6）。
  - 以上所有运行后源 fixture 哈希仍完全未变。

### 3.2 活 WAL 源快照测试

命令：

```powershell
python test-data\t2_test_wal.py
```

退出码：**0**。输出（`test-data\t2-wal-test.log`）：

```
source wal exists: True size: 61832
exit: 0 status: ok
source counts: {'sessions_table': 'sessions', 'sessions': 3, 'messages_table': 'messages', 'messages': 7, 'parts_table': 'parts', 'parts': 9}
target counts: {'sessions_table': 'sessions', 'sessions': 3, 'messages_table': 'messages', 'messages': 7, 'parts_table': 'parts', 'parts': 9}
source_unchanged: True
source mtimes unchanged: True
target sidecars after migrate: False False
target direct counts: (3, 7, 9) integrity: ok
PASS: WAL source snapshot + target sidecar cleanup
```

说明：测试用子进程保持一个 WAL 模式 source 连接（WAL 61,832 字节未 checkpoint）并
在迁移期间存活；migrate 读取 WAL 得到完整 3/7/9 行，源 DB/WAL mtime 未变，目标
`-wal`/`-shm` 被清理。

### 3.3 真实原版 DB 只读备份（985MB + WAL）

命令（只写 `test-data`；原版进程未动）：

```powershell
python tools\backup_original.py --output test-data\real-original-backup
```

退出码：**0**，总耗时 **15.257 s**（DB backup 13.938 s）。  
输出目录：`test-data\real-original-backup\`（`opencode.db`、`config\`、`manifest.json`；
本机没有 `auth.json`，工具按设计警告并跳过）。

关键结果：

| 项目 | 值 |
| --- | --- |
| 源 DB | `C:\Users\cyzhou\.local\share\opencode\opencode.db` |
| 源 DB 大小（备份前） | 993,001,472 bytes |
| 源 WAL 大小 | 18,469,992 bytes |
| 备份 DB 大小 | **993,071,104 bytes**（含 WAL 已提交内容） |
| 备份 DB SHA256 | `2b7dab60a0892203406140649083852a7558d76531c76c26856cf7718a99d9ef` |
| 备份 `integrity_check` | **ok** |
| 表/schema | `session_v2` / `session_message` / `session_part` |
| migration 数量 | **64** |
| 计数 | sessions **486** / messages **67,619** / parts **132,972** |
| 复制的 config | 81 个文件 / 1,748,610 bytes |
| auth.json | 源不存在（`~/.local/share/opencode/auth.json`、config/state 下均无） |

独立复核（对备份文件再开只读连接）：

```
integrity: ok
tables: ['migration', 'session_message', 'session_part', 'session_v2']
counts migration/sessions/messages/parts: (64, 486, 67619, 132972)
json sha256: 2b7dab60a0892203406140649083852a7558d76531c76c26856cf7718a99d9ef
json duration: 13.938 total: 15.257
```

源文件前后状态（来自 JSON）：

```
db  before/after size=993001472 mtime_ns=1797162310655747500  -> 相同
shm before/after size=32768      mtime_ns=1797161771739144500 -> 相同
wal before/after size=18469992   mtime_ns 变化（原版 OpenCode 一直在写）
=> source_unchanged=false 仅由 WAL 变化导致；工具没有写源库。
```

注意：`opencode.db` 备份文件保持 WAL journal mode；独立校验连接曾创建
`opencode.db-wal`(0) / `opencode.db-shm`(32768)，测试后已删除，备份目录现在是单文件
`opencode.db`。JSON 结果最初由 PowerShell 重定向写成 UTF-16，已另存为 UTF-8
（`test-data\real-original-backup-result.json`）。

### 3.4 backup_portable 测试

命令：

```powershell
python test-data\t2_test_backup_portable.py
```

退出码：**0**。关键输出（`test-data\t2-backup-portable-test.log`）：

```
[test-backup-portable] dry-run exit=0 status=dry-run estimate={'path': ..., 'files': 13, 'bytes_estimate': 28924}
[test-backup-portable] backup exit=0 status=ok size=3418 sha256=9c18056cba48e39d1317f907c4b3ebe44682bd95406062a1c824c860cf690563
[test-backup-portable] extracted db: {'sessions': 4, 'messages': 11, 'parts': 13, 'integrity': 'ok'}
[test-backup-portable] keep exit=0 removed=['...portable-20261213-000001.zip'] remaining=['portable-20261213-000002.zip', 'portable-20261213-000003.zip']
PASS: backup_portable dry-run, zip verification, SQLite copy, --keep
```

验证内容：

- `--dry-run` 不产生 zip。
- zip 含 `_backup_manifest.json`、`data/data/opencode/opencode.db`；无 `-wal`/`-shm`。
- `--verify` CRC 通过；报告的 zip size/SHA256 与文件实际值一致。
- 从 zip 解出的 DB 独立验证 `4/11/13`、`integrity_check=ok`，hash 与 manifest 一致。
- `--keep 2` 删除最旧包，只留最新两个，且没有误删其他文件。

### 3.5 Update-Portable 2.5.1 测试

**安装包与 URL**：

```powershell
Get-FileHash build\downloads\opencode-desktop-win-x64-v2.5.1.exe -Algorithm SHA256
# 439BABEEB4C62CB9E468F96281835CEEA975D2D6F99C13F3337F72197B90CE45
Invoke-WebRequest -Method Head https://opencode.ai/files/bin/2.5.1/opencode-desktop-win-x64.exe
# status=200 length=277937808
```

**进程守卫**：在假便携根放一个 `ping.exe` 并启动（PID 19964），运行
`Update-Portable.ps1 -PortableRoot test-data\t2-update-portable`：

```
[Update-Portable] ERROR: portable OpenCode is running; close it before upgrading
(processes are never killed): PID 19964 ping ...\t2-update-portable\ping.exe
exit=1
```

随后只停止了自己启动的 `ping.exe`（不是 OpenCode 进程），删除该测试 exe。

**2.5.1 升级（含 asar 补丁）**：重新生成假便携根（旧版本 2.4.2 标记文件），运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot test-data\t2-update-portable `
  -Installer build\downloads\opencode-desktop-win-x64-v2.5.1.exe
```

退出码：**0**，耗时 15.2 s；日志 `test-data\t2-update-251-patched.log`。关键 JSON：

```
previous_version: 2.4.2
version: 2.5.1
installer_sha256: 439babeeb4c62cb9e468f96281835ceea975d2d6f99c13f3337f72197b90ce45
backup_path: ...\backup\program-2.4.2-20261213-125700
launcher_preserved: true
app_asar_patch: PATCHED
app_asar_official_sha256: afd79a2f8b28a2ba960f0a9ba06b93ae4d96e56afd4b14d144a87e98a844ac56
app_asar_patched_sha256: 1564644dd5ef1eea49d1676fa8b04dbe53663234c7f69af3638b216504eb18e8
app_asar_size: 256552764
app_update_yml_removed: true
duration_seconds: 14.696
```

升级过程日志中的补丁证据：

```
[Update-Portable] official app.asar sha256: afd79a... size=256552764
PATCHED before=afd79a... after=1564644d... size=256552764
[Update-Portable] patched app.asar sha256: 1564644d... size=256552764 (unchanged)
```

独立验证：

```
resources\opencode-cli.version = 2.5.1
OpenCode.exe 内容仍是 "launcher-marker-do-not-touch"（启动器未被覆盖）
resources\app-update.yml 不存在
data\data\opencode\auth.json = {"test": "keep me"}（data 保留）
data\config\opencode\opencode.json = {"model": "test/model"}（data 保留）
backup\program-2.4.2-...\OpenCode-Desktop.exe = "old-desktop-marker"（旧程序已备份）
node tools\patch-asar.js <target>\resources\app.asar --check
  => PATCHED 1564644d... size=256552764 (exit 0)
app.asar 大小 = 256552764（与官方一致）
SHA256SUMS.txt: 104 行（含 tools/patch-asar.js），大写 SHA256 + "/" 相对路径，
  排除 data/*、backup/*；逐行 Get-FileHash 校验 bad=0
```

**同版本覆盖测试（2.5.1 → 2.5.1，`-Force`）**：在已 PATCHED 的假便携根上再跑一次
2.5.1 安装包（降/同版本覆盖路径）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot test-data\t2-update-portable `
  -Installer build\downloads\opencode-desktop-win-x64-v2.5.1.exe -Force
```

退出码 **0**，耗时 26.3 s；日志 `test-data\t2-update-251-same-version.log`。关键输出：

```
previous_version: 2.5.1
version: 2.5.1
backup_path: ...\backup\program-2.5.1-20261213-130040
official app.asar sha256: afd79a2f8b28a2ba960f0a9ba06b93ae4d96e56afd4b14d144a87e98a844ac56 size=256552764
PATCHED before=afd79a... after=1564644d... size=256552764
patched app.asar sha256: 1564644dd5ef1eea49d1676fa8b04dbe53663234c7f69af3638b216504eb18e8 size=256552764 (unchanged)
app_asar_patch: PATCHED
app_update_yml_removed: true
launcher_preserved: true
```

独立验证：

```
node tools\patch-asar.js <target>\resources\app.asar --check
  => PATCHED 1564644d... size=256552764 (exit 0)
app.asar size = 256552764; SHA256 = 1564644D...
resources\app-update.yml 不存在
OpenCode.exe = "launcher-marker-do-not-touch"（launcher 保留）
data auth/config 均保留
SHA256SUMS.txt: 104 行，逐行 Get-FileHash 校验 bad=0
backup\program-2.5.1-...\resources\app.asar 大小 256552764（旧 patched 程序已备份）
```

**已是最新版本**：再次运行（不带 `-Force`）：

```json
{"status":"up-to-date","version":"2.5.1","portable_root":"...","duration_seconds":1.234}
```

退出码 0。  
**PowerShell 语法检查**：`[System.Management.Automation.Language.Parser]::ParseFile(...)`
=> `PowerShell parser errors=0`。

### 3.5b Node.js 缺失时回滚测试

为验证“无 Node 则失败并回滚”，重新生成假便携根后，把子进程 PATH 限制为
`C:\Windows\System32;C:\Windows` 运行升级（7z 仍由 `build\tools\7z.exe` 找到，
Node 不在 PATH）：

```powershell
$env:PATH='C:\Windows\System32;C:\Windows'
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot test-data\t2-update-portable `
  -Installer build\downloads\opencode-desktop-win-x64-v2.5.1.exe
# exit=1
```

关键输出（`test-data\t2-update-node-missing.log`）：

```
replacement failed: Node.js is required to apply the 14-byte app.asar protocol
patch; rolling back
attempting automatic rollback from ...\backup\program-2.4.2-20261213-125634
automatic rollback completed
```

回滚后验证（假根完全恢复旧状态）：

```
resources\opencode-cli.version = 2.4.2
OpenCode-Desktop.exe = "old-desktop-marker"
resources\app.asar = "old-asar-marker" (fake 标记，--check 报找不到官方/补丁 pattern)
resources\app-update.yml 存在（旧状态）
OpenCode.exe = "launcher-marker-do-not-touch"
data\...\auth.json = {"test": "keep me"}
```

随后重新跑正常升级，`t2-update-251-patched.log` 为最终成功状态（上面的 PATCHED 证据）。
`tools\patch-asar.js` 与 `OpenCode-Portable\tools\patch-asar.js` 的 SHA256 均为
`22C7FC1B16EA15E747233D61AAB1DDC90C43FD3DF01C555653D6...`（与
`build\patch-asar.js` 同源）。

> 备注：需求变更前也跑过一次 2.4.6 升级（日志 `test-data\t2-update-result.log`），
> 证明机制可用；最终默认值/文档/测试已切到 2.5.1，2.4.6 仅保留为历史测试记录。

### 3.5c 默认 -PortableRoot 解析测试（reviewer FAIL 修复）

原实现：param 默认 `(Split-Path -Parent (Split-Path -Parent $PSScriptRoot))` 在
Windows PowerShell 5.1 的默认表达式里 `$PSScriptRoot` 为空，报
`Split-Path : 无法将参数绑定到参数“Path”，因为该参数为空字符串`。  
修复：`$PortableRoot = $null`，脚本体内按以下顺序解析：

1. `$candidate = Split-Path -Parent $PSScriptRoot`；
2. `$candidate\OpenCode-Desktop.exe` 存在 → 使用 `$candidate`；
3. `$candidate\OpenCode-Portable\OpenCode-Desktop.exe` 存在 → 使用
   `Join-Path $candidate 'OpenCode-Portable'`；
4. 否则抛错，提示 `-PortableRoot`。

实测（均为无参数、无 `-Force`，不会改程序）：

```
# 1) 在便携包 tools 下（reviewer 复现命令）
cd D:\code\opencode-portable\OpenCode-Portable
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Portable.ps1
=> [Update-Portable] portable root resolved from script location:
   D:\code\opencode-portable\OpenCode-Portable
   {"status":"up-to-date","version":"2.5.1",...}
   exit=0

# 2) 在项目根 tools 下
cd D:\code\opencode-portable
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Portable.ps1
=> portable root resolved from script location:
   D:\code\opencode-portable\OpenCode-Portable
   {"status":"up-to-date","version":"2.5.1",...}
   exit=0

# 3) 假便携根 tools 下
cd test-data\t2-update-portable
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Portable.ps1
=> portable root resolved from script location: ...\t2-update-portable
   {"status":"up-to-date","version":"2.5.1",...}
   exit=0

# 4) 显式 -PortableRoot（假根）仍正常
powershell ... -File tools\Update-Portable.ps1 `
  -PortableRoot test-data\t2-update-portable
=> up-to-date, exit=0
```

`OpenCode-Portable\tools\Update-Portable.ps1` 已同步修复版本；当前包
`SHA256SUMS.txt` 已按 build.ps1 的规则重建（110 行，逐行校验通过），包含
`tools/patch-asar.js`、更新后的 `Update-Portable.ps1` 与 `Stop-Portable.ps1`。同一次顺序测试中，Node 缺失
回滚仍正常：exit=1，输出 `Node.js is required ... rolling back` /
`automatic rollback completed`，回滚后假根仍为 2.5.1、asar PATCHED、data 保留。日志：
`test-data\t2-update-node-missing-final.log`。

### 3.6 backup_original 合成测试 / dry-run

```powershell
# 新的 --with-attachments 测试（fixture 含 snapshot/tool-output/shell/repos/worktree）
python tools\backup_original.py --source-home test-data\t2-fixture\home `
  --output test-data\t2-original-attachments --with-attachments
# exit 0; engine_dirs ['snapshot','tool-output','shell','repos'];
# engine/snapshot/snapshot.txt 存在；engine/worktree 不存在

# --with-worktree 独立测试
python tools\backup_original.py --source-home test-data\t2-fixture\home `
  --output test-data\t2-original-worktree --with-worktree
# exit 0; engine_dirs ['worktree']; engine/worktree/worktree.txt 存在；engine/snapshot 不存在

# 旧的全量语义（早期 fixture 尚无 worktree/附件目录时也跑过）
python tools\backup_original.py --source-home test-data\t2-fixture\home `
  --output test-data\t2-original-backup --with-cache --with-repos
# exit 0; db 4/11/13, integrity ok, auth/config/cache/repos copied, source_unchanged true

python tools\backup_original.py --source-home test-data\t2-fixture\home `
  --output test-data\t2-dry-original --dry-run
# exit 0; dir_exists=False
```

### 3.7 真实源 dry-run（只读、不写目标）

命令（`--dry-run`，不创建目标）：

```powershell
python tools\migrate.py --portable-root test-data\t2-real-dry-target `
  --source-home C:\Users\cyzhou --dry-run
```

退出码 **0**，目标目录未创建。关键输出：

```
status: dry-run
config_excluded: ['service.json']
auth: {'path': 'C:\\Users\\cyzhou\\.local\\share\\opencode\\auth.json', 'exists': False}
counts: {'sessions_table': 'session_v2', 'sessions': 486,
         'messages_table': 'session_message', 'messages': 68058,
         'parts_table': 'session_part', 'parts': 133829}
target_conflicts: []
plan contains: exclude service registration files from config: service.json, service-*.json
```

说明：真实源 config 的 `service.json` 被识别并列入排除清单；缺失的 auth.json 正常显示
`exists=False`、没有报错；dry-run 未写任何目标文件。消息/part 数量比 §3.3 备份时增加，
是原版 OpenCode 自身会话继续写入导致。

再以真实源验证新选项（仍为 dry-run，不写目标）：

```powershell
python tools\migrate.py --portable-root test-data\t2-real-dry-attachments `
  --source-home C:\Users\cyzhou --dry-run --with-attachments
```

输出：

```
status: dry-run
engine_dirs: ['snapshot', 'tool-output', 'shell', 'repos']
config_excluded: ['service.json']
plan: copy snapshot / tool-output / shell / repos only (no worktree)
target_exists: False
```

真实源 `worktree` 未被列入计划；目标目录未创建。

---

### 3.8 Stop-Portable.ps1（安全停止便携进程，含竞态修复）

Reviewer 第二轮发现竞态：先 service stop 时 Desktop 仍在运行，会在 Stop 期间重新
拉起 `opencode-cli`，导致首次 exit 1、残留 1 个 CLI。修复后的顺序：

1. **先停止当前 root 下的 `OpenCode-Desktop.exe`**（含 Electron 子进程；先
   `CloseMainWindow`，3s 未退出则强制停止；最多循环 5s）。
2. Desktop 不再能重启服务后，按启动器相同 env 运行
   `<root>\resources\opencode-cli.exe service stop`（15s 超时，失败不阻塞）。
3. **有界清理循环**：最多 15s，反复扫描并停止当前 root 下重新出现的
   Desktop/CLI；连续两次扫描为 0 才判定成功。
4. 最终 0 进程 → exit 0；仍有残留 → exit 1 并打印 `remaining`。
5. 保留 `-WhatIf`（只列出、不停止、不 service stop）、already-stopped、完整路径前缀
   过滤；只处理当前 root，绝不碰原版。

实现与同步：`tools\Stop-Portable.ps1`（335 行）与
`OpenCode-Portable\tools\Stop-Portable.ps1` hash 一致；包 `SHA256SUMS.txt` 重建
（110 行，0 bad）。

**3 次连续启停测试**（`test-data\t2_test_stop_portable.ps1`）：

```text
original processes before: 7
=== cycle 1: start ===
service ready: port=28895 pid=6504; portable processes=6
whatif: exit=0 status=what-if attempted=False processes before=6 after=6
stop: exit=0 status=stopped remaining=0 service_exit=0 timed_out=False cleanup_rounds=2 duration=12.028s
after 2s: portable processes=0
port 28895 and 28895 not listening; original processes=7
already-stopped retry: exit=0 status=already-stopped

=== cycle 2: start ===
service ready: port=28895 pid=25916; portable processes=6
stop: exit=0 status=stopped remaining=0 service_exit=0 timed_out=False cleanup_rounds=2 duration=14.094s
after 2s: portable processes=0
port 28895 and 28895 not listening; original processes=7
already-stopped retry: exit=0 status=already-stopped

=== cycle 3: start ===
service ready: port=28895 pid=27016; portable processes=6
stop: exit=0 status=stopped remaining=0 service_exit=0 timed_out=False cleanup_rounds=2 duration=11.683s
after 2s: portable processes=0
port 28895 and 28895 not listening; original processes=7
already-stopped retry: exit=0 status=already-stopped

FINAL: portable processes=0; original processes=7; port28894=True
PASS: 3 start/stop cycles, WhatIf, already-stopped, original untouched
TEST_EXIT=0
```

日志：`test-data\t2-stop-portable-cycle.log`。每轮停止后 2s 复查 0 个便携进程；
28895 不再监听；原版 7 个进程（含 2.4.2 `opencode-cli` 与 28894 服务）未受影响。
测试结束清理了最终包运行期数据（仅保留 `data\config` 与 `data\data` 中的 DB/config），
删除了可能产生的根 `debug.log`。

> 测试环境有并行打包/启动活动时可能观察到额外 launcher start；本工具只按当前
> root 的完整路径过滤并循环清理，最终状态仍为 0 便携进程，原版不受影响。

### 3.9 Stop-OpenCode.bat（双击包装）+ D:/F:/fresh6

`Stop-OpenCode.bat`（项目根、D:/F: 包根、fresh6 各一份）内容：

```bat
@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Stop-Portable.ps1" %*
set "CODE=%ERRORLEVEL%"
if not "%CODE%"=="0" pause
endlocal & exit /b %CODE%
```

- 项目根运行：`%~dp0tools\Stop-Portable.ps1` → Stop-Portable 自动找
  `OpenCode-Portable`；包根运行：`<root>\tools\Stop-Portable.ps1` → 根为包目录。
- `%*` 透传 `-WhatIf` 等参数；失败 pause，成功不 pause。
- 三处 bat SHA256 均为
  `BF4FEAEFAB72587BBE94B093F85EEF36908C87792A619393F2F5EEE99432104E`。

**D: 包实测**（`test-data\t2-stop-bat-D.log`）：

```text
bat hash=BF4FEAEF...
launcher PID=28472
service ready: port=28895 pid=27916; portable processes=6
[Stop-Portable] ... service stop helper exit code: 0
{ status: "stopped", remaining: [], cleanup_rounds: 2, duration_seconds: 16.349 }
Stop-OpenCode.bat exit=0
after 2s: portable processes=0; port 28895 listening=False; original processes=7
port 28894 listening (PID 24960); 28895 not listening
PASS
D_TEST_EXIT=0
```

**F: 包实测**（`test-data\t2-stop-bat-F.log`）：

```text
bat hash=BF4FEAEF...
launcher PID=2832
service ready: port=28895 pid=29260; portable processes=6
[Stop-Portable] ... service stop helper exit code: 0
{ status: "stopped", remaining: [], cleanup_rounds: 2, duration_seconds: 14.597 }
Stop-OpenCode.bat exit=0
after 2s: portable processes=0; port 28895 listening=False; original processes=7
port 28894 listening (PID 24960); 28895 not listening
PASS
F_TEST_EXIT=0
```

测试脚本在结束后清理了 D:/F: 的运行期目录（仅保留 `data\config` 与 `data\data` 中的
DB/config），未手工改 DB/config，未产生 `debug.log`。

**fresh6 构建**：

```powershell
powershell -File build.ps1 -PortableDir test-portable\fresh6
# exit=0, 18.2s
# support files installed: tools=6 docs=3 README.md Stop-OpenCode.bat
# checksums written: ...\fresh6\SHA256SUMS.txt (111 files)
```

验证：

```text
fresh6 Stop-OpenCode.bat=True; tools/Stop-Portable.ps1=True
resources/opencode-cli.version=2.5.1
SHA256SUMS lines=111; bad=0
包含 Stop-OpenCode.bat / tools/Stop-Portable.ps1 / README.md
```

D:/F: 两个包重建后的 `SHA256SUMS.txt` 均为 **111 行 / 0 bad**，包含
`Stop-OpenCode.bat`（排除 data/backup/__pycache__/pyc）。日志：
`test-data\t2-fresh6-build.log`。

### 3.10 Update-OpenCode.bat（双击升级包装）

`Update-OpenCode.bat`（项目根、D:/F: 包根、fresh7 各一份）行为：

1. `powershell ... "%~dp0tools\Stop-Portable.ps1"`（best effort；失败打印但继续）。
2. `powershell ... "%~dp0tools\Update-Portable.ps1" %*`（透传 `-Version/-Installer/-Force`）。
3. 成功/失败都打印结果并 `pause`，`exit /b` 透传 Update 的退出码；不含 taskkill。

bat SHA256：`6D6F65EBF708D492170DBC1846798DB1B78D499D9B853A1E05B298C237D72AF5`。

**D:/F: 包无参数（不实际升级）**：

```powershell
cmd /c "echo. | Update-OpenCode.bat"
```

D:

```text
[Stop-Portable] already-stopped
[Update-Portable] current version: 2.5.1; target version: 2.5.1
{ "status": "up-to-date", "version": "2.5.1", ... }
[Update-OpenCode] SUCCESS
D_UPDATE_BAT_EXIT=0
```

F: 同样 `already-stopped` → `up-to-date` → `SUCCESS`，`F_UPDATE_BAT_EXIT=0`。
（`echo. |` 只是自动化时给 `pause` 送一个回车。）

**副本真实升级**：把 D 包程序/支持文件复制到
`test-data\t2-update-bat-copy`（不含 data/backup），写入 data auth/config/假 DB 标记，
并把 `build\tools` 加入子进程 PATH 提供 7-Zip；运行：

```powershell
cmd /c "echo. | Update-OpenCode.bat -Version 2.5.1 -Force -Installer D:\code\opencode-portable\build\downloads\opencode-desktop-win-x64-v2.5.1.exe"
```

结果：

```text
COPY_UPGRADE_EXIT=0
previous_version: 2.5.1
version: 2.5.1
backup_path: ...\backup\program-2.5.1-20261214-000556
app_asar_patch: PATCHED
app_asar_official_sha256: afd79a2f...
app_asar_patched_sha256: 1564644d... size=256552764
app_update_yml_removed: true
duration_seconds: 29.698
```

独立复核：

```text
resources\opencode-cli.version = 2.5.1
node tools\patch-asar.js ...\app.asar --check => PATCHED ... size=256552764
resources\app-update.yml 不存在
OpenCodeStart.exe hash 前后一致（4D2919AA...）
data auth/config/db 标记 hash 前后一致（815D1A04.../B150FB4C.../EE7818DA...）
SHA256SUMS.txt = 112 行，逐行校验 bad=0
包含 Stop-OpenCode.bat 和 Update-OpenCode.bat
```

> 副本根没有内置 7z；测试用 PATH 提供 `build\tools\7z.exe`。真实升级同样需要
> Node.js + 7-Zip，文档已注明。

**fresh7 构建**：

```powershell
powershell -File build.ps1 -PortableDir test-portable\fresh7
# exit=0, 19.3s
# support files installed: tools=6 docs=3 README.md Stop-OpenCode.bat Update-OpenCode.bat
# checksums written: ...\fresh7\SHA256SUMS.txt (112 files)
```

验证：两个 bat 均存在；`SHA256SUMS.txt` 112 行、bad=0；`Stop-OpenCode.bat` /
`Update-OpenCode.bat` 行均存在。日志：`test-data\t2-fresh7-build.log`、
`test-data\t2-update-bat-copy.log`。

## 4. 复现命令汇总

```powershell
# 1) 合成迁移（dry-run/实际/force/schema/service 排除/attachments/worktree）
python test-data\t2_test_migrate.py

# 2) 活 WAL 快照
python test-data\t2_test_wal.py

# 3) 便携 zip 备份
python test-data\t2_test_backup_portable.py

# 4) 真实原版 DB 只读备份（只写 test-data；不要关闭原版）
python tools\backup_original.py --output test-data\real-original-backup

# 4b) 原版附件备份（约 113 MB，不含 worktree）
python tools\backup_original.py --source-home test-data\t2-fixture\home `
  --output test-data\t2-original-attachments --with-attachments

# 5) 升级假便携根到 2.5.1（不碰真实 OpenCode-Portable）
python test-data\t2_update_fixture.py
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot test-data\t2-update-portable `
  -Installer build\downloads\opencode-desktop-win-x64-v2.5.1.exe
node tools\patch-asar.js test-data\t2-update-portable\resources\app.asar --check
# => PATCHED 1564644d... size=256552764

# 5a) 默认 -PortableRoot（无参数；当前 2.5.1 -> up-to-date，exit 0）
cd OpenCode-Portable
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Portable.ps1
cd ..
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Portable.ps1
# both resolve: ...\OpenCode-Portable

# 5b) Node 缺失回滚（PATH 中无 node；-Force 确保进入替换/补丁流程）
$oldPath=$env:PATH
$env:PATH='C:\Windows\System32;C:\Windows'
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot test-data\t2-update-portable `
  -Installer build\downloads\opencode-desktop-win-x64-v2.5.1.exe -Force
$env:PATH=$oldPath
# exit=1; "Node.js is required ... rolling back"; automatic rollback completed

# 5c) 自动连续 3 次：启动最终包 → 等 service ready → Stop → 断言 0 进程/28895
#     （也测试 -WhatIf、already-stopped、原版 28894/2.4.2 存活）
powershell -NoProfile -ExecutionPolicy Bypass -File test-data\t2_test_stop_portable.ps1

# 手动：
Start-Process OpenCode-Portable\OpenCode.exe
# 等待 data\home\.local\state\opencode\service.json 且 /api/info 可访问
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Stop-Portable.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Stop-Portable.ps1
# portable Desktop/CLI -> 0；原版进程不变

# 5d) Stop-OpenCode.bat 双击包装：D:/F: 各启动一次、Stop、断言 0 进程/28895
powershell -NoProfile -ExecutionPolicy Bypass -File test-data\t2_test_stop_bat.ps1 `
  -Root D:\code\opencode-portable\OpenCode-Portable
powershell -NoProfile -ExecutionPolicy Bypass -File test-data\t2_test_stop_bat.ps1 `
  -Root F:\OpenCode-Portable

# 5e) fresh 构建（包含 Stop-OpenCode.bat；111 行校验）
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1 -PortableDir test-portable\fresh6

# 5f) Update-OpenCode.bat 双击升级：D:/F: 无参数（仅 Stop + up-to-date）
cmd /c "echo. | Update-OpenCode.bat"   # 在 D 或 F 包根执行

# 5g) 副本真实升级（需要 7-Zip/Node；测试把 build\tools 加入 PATH）
# 见 test-data\t2-update-bat-copy 与 test-data\t2-update-bat-copy.log

# 5h) fresh 构建（包含两个 bat；112 行校验）
powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1 -PortableDir test-portable\fresh7

# 6) 语法检查
python -m py_compile tools\migrate.py tools\backup_original.py tools\backup_portable.py
$t=$null;$e=$null;[System.Management.Automation.Language.Parser]::ParseFile(
  'tools\Update-Portable.ps1',[ref]$t,[ref]$e)|Out-Null; $e.Count
```

`py_compile` 退出码 0；PowerShell parser 错误数 0。

---

## 5. 未完成 / 风险 / 建议下一步

1. **真实迁移尚未执行**：按用户要求，真实源 → `OpenCode-Portable` 2.5.1 的迁移留给
   后续/T3。当前 `OpenCode-Portable\resources\opencode-cli.version` 已是 2.5.1，
   工具已就绪；执行前建议先 `python tools\backup_portable.py --verify` 并关闭便携版。
2. **2.4.2 → 2.5.1 运行时兼容性未验证**：源 DB 已应用 64 个 migration；2.5.1 首次启动
   会补自己的 migration。必须在便携副本上打开历史会话/新建会话/重启后验证；不要在原版
   上试。
3. **auth.json 缺失**：本机原版没有 auth.json；DB `credential` 表有 2 行、`account`
   表 0 行。迁移后若 2.5.1 要求登录，在便携版登录一次即可；原版不受影响。
4. **service.json 已排除**：migrate 不再把 `config\opencode\service.json` /
   `service-*.json` 复制到便携 config，也不写入原数据自动备份；便携启动器应自行生成
   `service.json`。尚未在真实 2.5.1 启动中验证“无 service.json 时自动生成且端口空闲”；
   这是 T3 的运行时验证点。`tools\backup_original.py` 仍是完整备份，会包含原版
   service.json（敏感），请妥善保管。
5. **真实 19.5 GB worktree 未实际复制**：`--with-attachments`（约 113 MB）与
   `--with-worktree` / `--with-repos` 的目录选择/冲突/回滚逻辑已在小 fixture 上验证；
   真实 worktree 复制未执行（按约束也不应在测试中搬 19.5 GB）。真实迁移若需要
   worktree，请预留目标盘 + backup 双份空间（约 39 GB）。
6. **backup_portable 的“被锁文件跳过”分支未人工制造**：逻辑已实现（`skipped` +
   `ok-with-skips`），测试环境没有运行中的便携版；建议 T3 在便携版运行时实测一次。
7. **Update-Portable 回滚**：Node.js 缺失导致的回滚已实测（§3.5b，假根恢复旧
   version/asar/exe，退出码 1）；其他替换中途失败（如磁盘满、文件锁）只做了代码审查。
   回滚命令已在 docs/BACKUP.md。
8. **真实 2.5.1 便携根未做升级测试**：升级测试在 `test-data\t2-update-portable` 假根上
   完成（约 1 GB 真实程序文件）。真实根升级由后续/用户执行；升级前先备份 data。
9. **tools/patch-asar.js 同步**：已复制到 `tools\patch-asar.js` 和
   `OpenCode-Portable\tools\patch-asar.js`（与 `build\patch-asar.js` 同源 SHA256
   `22C7FC...`）；当前交付包 `SHA256SUMS.txt` 已包含 6 个 tools 文件（110 行）。
   `build.ps1` 仍使用 `build\patch-asar.js`；本次未修改 `build.ps1`。建议总控/T1 在
   打包时把 `tools` 一起复制。升级需要 Node.js（仅升级时，运行时不需要）；
   没有 Node.js 会明确失败并回滚。
10. **测试占用的磁盘 / 敏感文件**：
    - `test-data\real-original-backup\opencode.db` ≈ 993 MB（真实只读备份，证据保留）；
    - `test-data\real-original-backup\config\service.json` 含原版 service 密码 /
      `remote.route`（`backup_original.py` 是完整备份）；请仅在可信环境保留，复核后可删除
      该文件或整个备份目录；
    - `test-data\t2-update-portable` ≈ 1 GB（2.5.1 假根 + 旧程序备份）；
    - 其余 fixture/zip 均为 KB 级。
    如空间紧张，可在 T3 复核后删除前两项并保留本 WORKLOG 与 JSON/日志。
11. **默认 -PortableRoot 已修复**：param 不再在默认表达式里调用 `$PSScriptRoot`
    （Windows PowerShell 5.1 下为空）。实测：`OpenCode-Portable\tools` 无参数
    up-to-date exit 0；项目根 `tools` 无参数自动找 `OpenCode-Portable` exit 0；
    假根 tools 无参数 up-to-date exit 0；显式 `-PortableRoot` 正常。`README.md`
    （项目根 + 便携包）和 `docs/BACKUP.md` 已说明默认解析规则。真实包
    `OpenCode-Portable\tools\Update-Portable.ps1` 已同步修复版本。
12. **Stop-Portable 竞态已修复**：原“先 service stop”会在 Desktop 仍运行时被重新拉起
    CLI（reviewer 首次 exit 1 残留 1 个 CLI）。现顺序为 Desktop → service stop →
    15s 有界清理循环（连续两次 0 才成功）。连续 3 次最终包启停均 exit 0、
    status=stopped、remaining=0、cleanup 2 轮；停止后 2s 复查 0 进程、28895 不监听；
    原版 7/7 存活、28894 仍监听。`-WhatIf` 与 already-stopped 已复测。
    service stop 的 15s 超时分支、权限不足导致 `Path` 读取失败的分支仍未人为制造；
    失败时会继续/明确报错，不会按名称全局杀进程。测试环境有并行打包/启动活动时
    可能观察到额外 launcher start；有界循环会继续清理，最终状态为 0。
13. **Stop-OpenCode.bat**：只是 `Stop-Portable.ps1` 的包装，不含 taskkill；
    失败 pause、成功不 pause。D:/F: 各实测一次（exit 0、0 残留、28895 不监听、
    原版 7/7/28894 正常）；fresh6 构建包含该 bat，111 行校验 0 bad。
    bat 位于项目根、D:/F: 包根和 fresh6；`build.ps1 Install-SupportFiles` 已加复制。
    测试只清理运行期 data 目录，未手工改 DB/config；未执行 git 写操作。
14. **Update-OpenCode.bat**：先 Stop-Portable（best effort），再 Update-Portable `%*`；
    成功/失败都 pause，退出码透传，不含 taskkill。D:/F: 无参数均 up-to-date/exit 0；
    副本 `-Version 2.5.1 -Force -Installer ...` 实际升级成功（PATCHED、data/launcher
    保留、112 行 0 bad）；fresh7 包含两个 bat、112 行 0 bad。升级需要 Node.js + 7-Zip；
    测试副本不在包内带 7z，使用 PATH 提供。真实升级前仍应备份 data。

---

## 6. 结论

T2 要求的四个工具和两篇文档已实现；合成迁移（含 `service*.json` 排除、附件/worktree
选项）、活 WAL 快照、真实 985MB DB 只读备份、便携 zip 备份、2.5.1 程序升级（含
14 字节 asar 补丁与 Node 缺失回滚）均已实际运行并通过（退出码 0）。真实源 → 2.5.1
便携目录的迁移按用户要求留待后续，未触碰原版进程/数据，未执行 git 写操作。
