# 备份、恢复与升级

本文覆盖三类操作：

1. 备份**原版** OpenCode 数据（只读源，SQLite Backup API 一致性副本）。
2. 备份**便携版** `data`（先做 DB 一致性副本，再打包 zip）。
3. 升级便携版程序文件（`Update-Portable.ps1`，保留 data，失败可回滚）。

所有工具默认把备份写到 `<root>\backup\`，不会写原版数据目录。

## 1. 备份原版数据

工具：`tools/backup_original.py`

默认输出：`<project>\backup\original-<UTC 时间戳>\`（在交付布局中 `<project>` 就是
便携根目录）。包含：

```
original-<timestamp>/
├─ opencode.db                 # SQLite Backup API 一致性副本（包含已提交 WAL 内容）
├─ auth.json                   # 源文件存在时
├─ config/                     # ~/.config/opencode 递归副本
├─ cache/opencode/             # 仅 --with-cache
├─ engine/{snapshot,tool-output,shell,repos} # 仅 --with-attachments（约 113 MB）
├─ engine/worktree/            # 仅 --with-worktree（约 19.5 GB）
├─ engine/...                  # --with-repos = 上述全部五个目录
└─ manifest.json               # 哈希、计数、integrity_check、源文件状态
```

> `backup_original.py` 是**完整**配置备份，会包含 `config\opencode\service.json`
> （原版服务密码/`remote.route`）等敏感文件。请把备份保存在可信位置。
> 注意：`tools\migrate.py` 的自动原数据备份与便携目标复制会**排除**
> `service.json` / `service-*.json`，避免便携服务复用原版凭据；两者行为不同是故意的。

命令：

```powershell
# 计划，不写文件
python tools\backup_original.py --dry-run

# 默认路径备份 DB + auth + config
python tools\backup_original.py

# 指定输出目录
python tools\backup_original.py --output D:\backups\opencode-original-20261213

# 连附件目录一起备份（snapshot/tool-output/shell/repos，约 113 MB）
python tools\backup_original.py --with-attachments

# 连 worktree 一起备份（约 19.5 GB，谨慎）
python tools\backup_original.py --with-worktree

# 兼容旧用法：全部五个目录（含 worktree）
python tools\backup_original.py --with-cache --with-repos
```

行为与安全：

- 源库只读 URI（`mode=ro`）+ `PRAGMA query_only=ON`，复制期间持有读事务，保证副本一致。
- 不修改源目录，不 checkpoint，不删除源文件。
- 备份副本会执行 `PRAGMA integrity_check`，不为 `ok` 时命令失败。
- `manifest.json` 记录 sessions/messages/parts 计数、DB SHA256、复制耗时、源 db/wal/shm
  前后状态。原版正在运行时 WAL 的 mtime 可能变化，这是原版自身写入。
- 退出码 0 成功，1 失败；进度在 stderr，JSON 摘要在 stdout。

校验：

```powershell
python -c "import sqlite3; c=sqlite3.connect('file:D:/backup/original-20261213/opencode.db?mode=ro',uri=True); print(c.execute('PRAGMA integrity_check').fetchone()[0]); print(c.execute('SELECT COUNT(*) FROM session_v2').fetchone()[0])"
Get-FileHash D:\backup\original-20261213\opencode.db -Algorithm SHA256
Get-Content D:\backup\original-20261213\manifest.json -Raw
```

恢复原版（仅在原版数据损坏时使用；**必须先关闭原版**，不要在有原版进程运行时操作）：

1. 先把当前 `%USERPROFILE%\.local\share\opencode` 整个改名留档。
2. 把备份的 `opencode.db` 复制回 `%USERPROFILE%\.local\share\opencode\opencode.db`。
3. **不要**把备份的 `opencode.db-wal` / `-shm` 一起复制；旧 sidecar 必须删掉，让
   SQLite 重新生成。
4. 启动原版，确认 `PRAGMA integrity_check=ok`、历史会话存在。

> 当前任务约束要求不影响正在运行的原版会话，因此本项目的测试没有执行“恢复原版”步骤；
> 上面步骤仅作为灾难恢复说明。

## 2. 备份便携版 data

工具：`tools/backup_portable.py`

默认输出：`<root>\backup\portable-<UTC 时间戳>.zip`。

zip 内容：

```
_backup_manifest.json                         # 工具版本、DB 信息、计数、integrity_check
data/data/opencode/opencode.db                # SQLite Backup API 一致性副本
data/config/opencode/...                      # 其余 data 文件按原相对路径打包
data/desktop/...  data/state/...  data/logs/...
```

原来的 `opencode.db` / `opencode.db-wal` / `opencode.db-shm` 不会直接入包，避免 WAL
与主库不一致。DB 副本在临时目录完成并校验后才写入 zip。

命令：

```powershell
# 计划（不写 zip）
python tools\backup_portable.py --dry-run

# 备份并做完整 CRC 校验
python tools\backup_portable.py --verify

# 只保留最近 5 个 portable-*.zip
python tools\backup_portable.py --keep 5

# 指定 zip 路径
python tools\backup_portable.py --output D:\backups\portable-20261213.zip
```

输出 JSON 包含 `archive.path`、`size`、`sha256`、`entries`、`database.integrity_check`、
`skipped`、`removed`（`--keep` 删除的旧包）等。`--keep N` 只处理输出目录下
`portable-*.zip`，按修改时间保留最新 N 个，不会碰其他文件。

建议关闭便携版后再备份，以获得完整文件集。便携版运行中备份时：

- DB 仍然是一致快照；
- Chromium 缓存等被占用的文件可能跳过，`status` 变为 `ok-with-skips`，`skipped`
  列出具体文件；此时 zip 不是完整 data 备份。
- zip 会包含 `<root>\data` 下的所有内容；如果迁移时用了 `--with-worktree`，
  备份也会包含约 19.5 GB 的 worktree，zip 可能很大。

校验：

```powershell
Get-FileHash <root>\backup\portable-20261213.zip -Algorithm SHA256
python -c "import zipfile; z=zipfile.ZipFile(r'<root>\backup\portable-20261213.zip'); print(len(z.namelist())); print(z.testzip())"
```

恢复便携版：

1. 关闭便携版（不要在有进程运行时覆盖文件）。
2. 把当前 `<root>\data` 改名留档，例如 `data.before-restore`。
3. 解压 zip，把其中的 `data\...` 放回 `<root>\data`。
4. 确保 `data\data\opencode\opencode.db-wal` / `-shm` 不存在（zip 中本来就没有）。
5. 启动便携版，确认历史会话、配置、登录状态。

## 3. 升级便携版程序

工具：`tools/Update-Portable.ps1`；**双击入口**：包根 `Update-OpenCode.bat`。

```powershell
# 最简单：双击便携包根目录的 Update-OpenCode.bat（先 Stop-Portable，再升级；
# 成功/失败都会 pause；失败自动回滚）
# 或命令行（参数可透传：-Version 2.5.1 -Installer ... -Force）

# 在便携包根目录运行（默认 root = tools 的父目录，即使携根）
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1

# 从项目根目录运行（默认自动找 .\OpenCode-Portable）
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Update-Portable.ps1

# 使用本地安装包（SHA256SUMS 仍会尝试从 GitHub release 拉取校验）
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -Installer D:\downloads\opencode-desktop-win-x64.exe -Version 2.5.1

# 显式指定便携根 / 同版本重装
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot D:\OpenCode-Portable -Force
```

> `Update-OpenCode.bat` 只调用现有 `Stop-Portable.ps1` 和 `Update-Portable.ps1`：
> 先 best-effort 停止当前目录进程，再升级；不 taskkill、不全局杀进程。升级需要
> Node.js 和 7-Zip；升级前建议 `backup_portable.py` 备份 data；补丁失败/无 Node
> 会自动回滚到升级前程序备份。成功和失败都会 pause，退出码透传。

参数：

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-Version` | `2.5.1` | 目标版本 |
| `-Installer` | 空 | 本地安装包；为空则从 `https://opencode.ai/files/bin/<version>/opencode-desktop-win-x64.exe` 下载 |
| `-PortableRoot` | 自动解析 | 脚本在 `<root>\tools` 时为该 tools 的父目录；脚本在项目根 `tools` 时自动找 `OpenCode-Portable` 子目录；找不到会提示显式指定 |
| `-Force` | 关 | 版本相同也重新安装 |

流程：

> 不传 `-PortableRoot` 时，脚本先取 `$PSScriptRoot` 的父目录：若其中存在
> `OpenCode-Desktop.exe`，该目录就是便携根；否则若存在
> `OpenCode-Portable\OpenCode-Desktop.exe`，使用该子目录。两者都没有则报错并提示
> 显式传入 `-PortableRoot`。

1. 校验版本号、便携根目录，检测是否有**便携目录内**的进程在运行。检测到就拒绝升级，
   绝不杀进程（`-Force` 也不会绕过）。
2. 读取当前版本（`resources\opencode-cli.version`）。
3. 从 GitHub release 拉取 `SHA256SUMS`，下载/校验安装包；SHA256SUMS 不可达时会使用
   2.5.1 内置的官方 SHA256
   `439babeeb4c62cb9e468f96281835ceea975d2d6f99c13f3337f72197b90ce45` 继续校验；
   其他版本没有内置哈希时必须提供 `-Installer` 或可访问的 SHA256SUMS。
   安装包 URL：`https://opencode.ai/files/bin/2.5.1/opencode-desktop-win-x64.exe`。
4. 用 `build\tools\7z.exe`（或 `tools\7z.exe` / PATH 中的 7z）解包 NSIS，再解包
   `$PLUGINSDIR\app-64.7z`；核对新程序版本。
5. **先备份**当前程序文件到 `<root>\backup\program-<旧版本>-<UTC 时间戳>\`
   （robocopy，排除 `data` 和 `backup`）。
6. 替换 `OpenCode-Desktop.exe`、`resources`、`locales` 和根目录 Electron 文件；
   保留启动器 `OpenCodeStart.exe`、`data`、`tools`、README 等。删除
   `resources\app-update.yml`，关闭 Electron 自动更新。
7. **应用 14 字节协议注册补丁**：调用
   `node tools\patch-asar.js <root>\resources\app.asar`（脚本同目录没有时使用
   `<root>\tools\patch-asar.js`），然后执行
   `node tools\patch-asar.js <asar> --check`，必须输出 `PATCHED`。
   校验补丁前后文件大小不变；输出 JSON 记录官方/补丁后 SHA256
   （`app_asar_official_sha256`、`app_asar_patched_sha256`）。没有 Node.js 时明确
   失败并自动回滚；补丁失败同样自动回滚。
8. 核对新版本、启动器哈希未变、`data` 仍存在；任何一步失败自动用备份回滚。
9. 重新生成 `SHA256SUMS.txt`：覆盖根目录所有文件，排除 `data/*`、`backup/*` 和
   `SHA256SUMS.txt` 自身，格式与 `build.ps1` 一致（大写 SHA256、`/` 分隔）。
10. stdout 输出 JSON：`previous_version`、`version`、`backup_path`、
    `installer_sha256`、`launcher_preserved`、`app_asar_patch`、
    `app_asar_official_sha256`、`app_asar_patched_sha256`、
    `app_update_yml_removed` 等。

> 升级需要 **Node.js**（仅用于调用 `tools\patch-asar.js`）；便携版运行时不需要
> Node。`patch-asar.js` 必须随便携包放在 `tools\patch-asar.js`，它是构建和升级共用
> 的小工具。没有补丁的 `app.asar` 会在启动时重新写
> `HKCU\Software\Classes\opencode`。

本机实测（2026-12-13，假便携根/当前交付包，2.5.1 官方安装包）：

- **无参数默认 root**：在 `OpenCode-Portable\tools` 下运行 → 解析到
  `OpenCode-Portable`，`up-to-date` 退出码 0；在项目根 `tools` 下运行 → 自动找到
  `OpenCode-Portable`，`up-to-date` 退出码 0；显式 `-PortableRoot` 仍正常。
- 2.4.2 → 2.5.1 与 2.5.1 → 2.5.1（`-Force`）均退出码 0；
- 官方 `app.asar` SHA256 `afd79a2f...`，补丁后 `1564644d...`，大小均为
  `256552764` 字节；
- `node tools\patch-asar.js <asar> --check` 输出 `PATCHED`；
- `data`、启动器保留，`resources\app-update.yml` 不存在；
- `SHA256SUMS.txt` 104 行逐行校验通过；
- 去掉 PATH 中的 Node 后升级退出码 1，自动回滚恢复旧程序（version/asar/exe/data
  均恢复，备份目录保留）。

升级前建议再做一次便携数据备份：

```powershell
python tools\backup_portable.py --verify --keep 5
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1
```

手动回滚（自动回滚失败时）：

```powershell
# 先关闭便携版；data / backup 必须排除，避免覆盖用户数据
robocopy "<root>\backup\program-<旧版本>-<时间戳>" "<root>" /MIR /XJ `
  /XD "<root>\data" "<root>\backup"
```

注意：

- `Update-Portable.ps1` 不运行安装包、不写注册表、不改环境变量。
- 升级会自动用 `tools\patch-asar.js` 对新 `app.asar` 应用 14 字节协议注册补丁，
  并用 `--check` 验证 `PATCHED`；官方/补丁后 SHA256 写入输出 JSON。没有 Node.js
  或补丁失败会回滚到升级前程序备份。
- 升级只替换程序文件，`data` 原样保留；降级同样可用 `-Installer` 指向旧版安装包
  （若官方仍提供 SHA256SUMS；否则会提示使用本地包）。
- 若便携目录中的 `OpenCodeStart.exe` 启动器被替换，脚本会检测到哈希变化并回滚。
- `resources\app-update.yml` 在升级后被删除，避免 Electron 自动更新覆盖便携结构。

## 4. 移动/复制前停止便携进程

官方 Desktop 关闭窗口后可能仍在托盘/后台运行，`opencode-cli.exe` 会继续占用便携目录。
移动/复制整个目录前，先在托盘退出；若仍有进程，运行：

```powershell
# 也可以直接双击便携包根目录的 Stop-OpenCode.bat（等价于本脚本）
# 从便携包根目录（默认 root = tools 的父目录）
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1

# 从项目根目录（脚本在 tools 下，默认自动找 OpenCode-Portable）
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Stop-Portable.ps1

# 显式指定根目录
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -PortableRoot D:\OpenCode-Portable
```

行为（顺序很重要，避免 Desktop 在 stop 期间重新拉起服务）：

1. 解析便携根（规则同 `Update-Portable.ps1`）。
2. **先停止**当前 root 下的 `OpenCode-Desktop.exe`（含 Electron 子进程）：先尝试
   关闭主窗口，3s 内未退出则强制停止；最多循环 5s。
3. Desktop 不再能重启服务后，用与启动器相同的环境（`OPENCODE_DESKTOP_TEST_ROOT`、
   `USERPROFILE/HOME/APPDATA/LOCALAPPDATA`、
   `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1`）运行
   `<root>\resources\opencode-cli.exe service stop`，15s 超时/失败不阻塞后续。
4. **有界清理循环**：最多 15s，反复扫描并停止当前 root 下重新出现的
   `OpenCode-Desktop.exe`/`opencode-cli.exe`；连续两次扫描为 0 才判定成功。
5. 只处理**可执行文件路径位于当前 root 下**的上述两个进程；停止前打印 PID + 完整
   路径。绝不按进程名全局杀，绝不碰原版。
6. `-WhatIf` 只列出，不停止 Desktop、不运行 service stop。
7. 最终 0 进程 → exit 0；仍有残留 → exit 1 并打印 remaining。
   没有匹配进程时输出 `already-stopped` 并 exit 0；解析/权限失败会明确报错。

本机实测（最终包，连续 3 次）：每次启动后 service ready（port 28895，6 个便携进程），
Stop 均 exit 0、status=stopped、remaining=0、service stop exit 0；cleanup 2 轮，
耗时 11.7–14.1s；停止后 2s 复查 0 进程，28895 不再监听；原版 7 个进程（含 2.4.2
opencode-cli 与 28894 服务）始终存活。`-WhatIf` 前后进程数不变；再次运行输出
`already-stopped`，exit 0。

## 5. 限制

- **FAT32**：单文件 4 GiB 上限。当前 DB 约 1 GB，但 zip/DB 可能继续增长；U 盘建议
  exFAT/NTFS。
- **运行中备份**：便携版运行时 Chromium 文件可能被锁，zip 会缺文件；DB 仍一致。
- **磁盘空间**：原版备份约等于 DB 大小；`--with-attachments` 约 113 MB；
  `--with-worktree` / `--with-repos` 会额外复制约 19.5 GB worktree；升级备份约等于
  程序文件大小（约 1 GB）。请预留空间。
- **原版进程**：所有原版备份/迁移工具只读源数据，不需要也不能关闭原版；但恢复原版
  数据必须先关闭原版。
- **zip 大于 4 GB**：Python `zipfile` 支持 ZIP64；限制来自 FAT32 文件系统，不是工具。
