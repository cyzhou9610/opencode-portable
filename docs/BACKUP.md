# 备份、恢复与升级

本文覆盖三类操作：

1. 备份**原版** OpenCode 数据（只读源，SQLite Backup API 一致性副本）。
2. 备份**便携版** `data`（先做 DB 一致性副本，再打包 zip）。
3. 升级 2.6.7 便携版程序文件（`Update-Portable.ps1`，保留 data，失败可回滚）。

所有工具默认把备份写到 `<root>\backup\`，不会写原版数据目录。

## 1. 备份原版数据

工具：`tools/backup_original.py`

默认输出：`<project>\backup\original-<UTC 时间戳>\`（在交付布局中 `<project>` 就是
便携根目录；在项目根运行 `tools\backup_original.py` 时是项目根）。包含：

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
python tools\backup_original.py --output D:\backups\opencode-original-20261229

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
python -c "import sqlite3; c=sqlite3.connect('file:D:/backup/original-20261229/opencode.db?mode=ro',uri=True); print(c.execute('PRAGMA integrity_check').fetchone()[0]); print(c.execute('SELECT COUNT(*) FROM session_v2').fetchone()[0])"
Get-FileHash D:\backup\original-20261229\opencode.db -Algorithm SHA256
Get-Content D:\backup\original-20261229\manifest.json -Raw
```

恢复原版（仅在原版数据损坏时使用；**必须先关闭原版**，不要在有原版进程运行时操作）：

1. 先把当前 `%USERPROFILE%\.local\share\opencode` 整个改名留档。
2. 把备份的 `opencode.db` 复制回 `%USERPROFILE%\.local\share\opencode\opencode.db`。
3. **不要**把备份的 `opencode.db-wal` / `-shm` 一起复制；旧 sidecar 必须删掉，让
   SQLite 重新生成。
4. 启动原版，确认 `PRAGMA integrity_check=ok`、历史会话存在。

> 当前任务约束要求不影响正在运行的原版会话，因此本项目的测试没有执行“恢复原版”步骤；
> 上面步骤仅作为灾难恢复说明。

## 2. 备份便携版 data（2.6.7 布局）

工具：`tools/backup_portable.py`

默认输出：`<root>\backup\portable-<UTC 时间戳>.zip`。

2.6.7 的 `data` 目录包含 CLI 数据（`data\data`、`data\config`、`data\cache`、
`data\state`、`data\tmp`）、便携 profile（`data\home`）、启动器日志
（`data\logs`）以及 2.6 桌面应用数据（`data\rune`，含 `opencode.sqlite`、
`data\rune\data\rune-opencode\cli` 暂存副本、按需下载的 `browser-engine` 等）。
zip 内容：

```
_backup_manifest.json                         # 工具版本、DB 信息、计数、integrity_check
data/data/opencode/opencode.db                # SQLite Backup API 一致性副本
data/config/opencode/...                      # 其余 data 文件按原相对路径打包
data/rune/...  data/state/...  data/home/...  data/tmp/...  data/logs/...
```

原来的 `opencode.db` / `opencode.db-wal` / `opencode.db-shm` 不会直接入包，避免 WAL
与主库不一致。DB 副本在临时目录完成并校验后才写入 zip。

> zip 会包含 `data\config\opencode\service.json`、`data\state\opencode\service.json`
> （本副本的服务密码/端口）以及 `data\rune` 缓存；备份含敏感信息且可能很大
> （CLI 暂存约 273 MB，浏览器引擎约 800 MB）。请妥善保管并预留磁盘空间。

命令：

```powershell
# 计划（不写 zip）
python tools\backup_portable.py --dry-run

# 备份并做完整 CRC 校验
python tools\backup_portable.py --verify

# 只保留最近 5 个 portable-*.zip
python tools\backup_portable.py --keep 5

# 指定 zip 路径
python tools\backup_portable.py --output D:\backups\portable-20261229.zip
```

输出 JSON 包含 `archive.path`、`size`、`sha256`、`entries`、`database.integrity_check`、
`skipped`、`removed`（`--keep` 删除的旧包）等。`--keep N` 只处理输出目录下
`portable-*.zip`，按修改时间保留最新 N 个，不会碰其他文件。

建议关闭便携版后再备份，以获得完整文件集。便携版运行中备份时：

- DB 仍然是一致快照；
- GPU/缓存/引擎等被占用的文件可能跳过，`status` 变为 `ok-with-skips`，`skipped`
  列出具体文件；此时 zip 不是完整 data 备份。
- zip 会包含 `<root>\data` 下的所有内容；如果迁移时用了 `--with-worktree`，
  备份也会包含约 19.5 GB 的 worktree，zip 可能很大。

校验：

```powershell
Get-FileHash <root>\backup\portable-20261229.zip -Algorithm SHA256
python -c "import zipfile; z=zipfile.ZipFile(r'<root>\backup\portable-20261229.zip'); print(len(z.namelist())); print(z.testzip())"
```

恢复便携版：

1. 关闭便携版（不要在有进程运行时覆盖文件）。
2. 把当前 `<root>\data` 改名留档，例如 `data.before-restore`。
3. 解压 zip，把其中的 `data\...` 放回 `<root>\data`。
4. 确保 `data\data\opencode\opencode.db-wal` / `-shm` 不存在（zip 中本来就没有）；
   如存在旧 `data\config\opencode\service.json` / `data\state\opencode\service.json`
   来自其它副本，删除它们，让启动器重新选择端口并注册。
5. 启动便携版（双击 `Restart-OpenCode.bat` 或 `OpenCodeStart.exe`），确认历史会话、
   配置、登录状态。

> 停止便携版用 `tools\Stop-Portable.ps1`；只想重启用 `Restart-OpenCode.bat`
> （未运行时直接启动；运行中会先保存并优雅退出再重新启动）。

## 3. 升级便携版程序（2.6.7）

工具：`tools\Update-Portable.ps1`；**仓库根目录另可用 `install.bat -Force`** 刷新便携目录
（只初始化、不启动，保留 `data`；升级其它版本用 `install.bat -Version <版本> -Force`）。
升级前先停止便携版（启动/重启用 `Restart-OpenCode.bat`；单纯停止用包根/仓库根
`Stop-OpenCode.bat`、`tools\Stop-Portable.ps1` 或托盘退出）。

```powershell
# 最简单（仓库根目录）：只初始化/刷新、不启动、保留 data；完成后双击 Restart-OpenCode.bat 启动
install.bat -Force
# 或指定版本
install.bat -Version 2.6.7 -Zip D:\downloads\opencode-desktop-win-x64-v2.6.7.zip -Force

# 在便携包根目录运行（默认 root = tools 的父目录，即使携根；运行中会拒绝升级）
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1

# 从项目根目录运行（脚本在项目根 tools 时，默认自动找 .\OpenCode-Portable）
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Update-Portable.ps1

# 使用本地官方桌面 ZIP（2.6.7 内置 SHA256/大小仍会校验）
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -Zip D:\downloads\opencode-desktop-win-x64-v2.6.7.zip -Version 2.6.7

# 显式指定便携根 / 同版本重装
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -PortableRoot D:\OpenCode-Portable -Force
```

> 升级前先运行 `tools\Stop-Portable.ps1`（或托盘退出）停止当前目录进程；
> `Update-Portable.ps1` 检测到运行中会拒绝升级（不 taskkill、不全局杀进程），
> `install.bat -Force` 会先备份/刷新程序与支持文件但保留 `data`。
> 2.6.7 升级只需 PowerShell + 官方桌面 ZIP（.NET 直接解压，**不运行安装器/安装包 exe，
> 也不执行解压出的任何 exe**），**不需要 Node.js、7-Zip 或 asar 补丁**。升级前建议 `backup_portable.py` 备份
> data；`Update-Portable.ps1` 失败会自动回滚到升级前程序备份。

参数：

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-Version` | `2.6.7` | 目标版本 |
| `-Zip` | 空 | 本地官方桌面 ZIP（`opencode-desktop-win-x64-v<version>.zip`）；为空则从 `https://opencode.ai/files/bin/<version>/opencode-desktop-win-x64.zip` 下载（2.6.7 pinned；其它版本用 update feed，仅版本匹配时） |
| `-PortableRoot` | 自动解析 | 脚本在 `<root>\tools` 时为该 tools 的父目录；脚本在项目根 `tools` 时自动找 `OpenCode-Portable` 子目录；找不到会提示显式指定 |
| `-Force` | 关 | 版本相同也重新安装（不绕过运行中检查） |

流程：

> 不传 `-PortableRoot` 时，脚本先取 `$PSScriptRoot` 的父目录：若其中存在
> `OpenCode-Desktop.exe`，该目录就是便携根；否则若存在
> `OpenCode-Portable\OpenCode-Desktop.exe`，使用该子目录。两者都没有则报错并提示
> 显式传入 `-PortableRoot`。

1. 校验版本号、便携根目录（2.6 标志：`OpenCode-Desktop.exe`、
   `OpenCode-Desktop.dll`、`opencode-cli.version`），检测是否有**便携目录内**的进程
   在运行。检测到就拒绝升级，绝不杀进程（`-Force` 也不会绕过）。当前版本已等于
   目标版本且未加 `-Force` 时输出 `up-to-date` 并 exit 0。
2. 读取当前版本（`<root>\opencode-cli.version`）。
3. 确定官方桌面 ZIP 来源与校验值：内置 pinned 表包含 2.6.7
   `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`
   （209,019,258 bytes，URL `https://opencode.ai/files/bin/2.6.7/opencode-desktop-win-x64.zip`）；
   其它版本读取 update feed `https://opencode.ai/update/api/latest/desktop/opencode` 的
   `metadata.targets["windows-x64"]`（仅当 feed 版本匹配目标；否则需本地 `-Zip`）。
   未提供 `-Zip` 时下载到 `%TEMP%\opencode-update-<version>\opencode-desktop-win-x64-v<version>.zip`
   并校验；提供 `-Zip` 时校验其 SHA256/大小。旧 `-Installer` 参数会被明确拒绝。
4. 用 .NET `ZipFile` 把官方桌面 ZIP 直接解压到临时目录（含 zip-slip 路径校验）；
   **不执行安装器/安装包 exe，也不执行解压出的任何 exe**；不写注册表/快捷方式。
5. 校验解压内容：`opencode-desktop.exe`、`opencode-desktop.dll`、
   `opencode-cli.exe`、`opencode-cli.version`、`notification-icon.png`、`LICENSE`、
   `THIRD_PARTY_NOTICES.md`、`i18n/` 齐全且非空；`opencode-cli.version`、DLL
   FileVersion/ProductVersion 等于目标版本；2.6.7 额外校验 exe/dll/cli 的 pinned SHA256。
6. 再次确认没有便携进程；**先备份**当前程序文件到
   `<root>\backup\program-<旧版本>-<UTC 时间戳>\`（robocopy，排除 `data` 和
   `backup`），并确认备份里有 exe/dll/cli。
7. 替换程序文件：解压出的根条目按映射
   `opencode-desktop.exe`→`OpenCode-Desktop.exe`、
   `opencode-desktop.dll`→`OpenCode-Desktop.dll`、其它同名复制；
   保留 `OpenCodeStart.exe`、`data`、`tools`、`docs`、README/support 文件。
   若检测到 2.5.1 旧 Electron 程序条目（`resources`、`locales`、`chrome_*.pak`、
   Electron 的 `*.dll`、`LICENSE.electron.txt`、`LICENSES.chromium.html`、
   `snapshot_blob.bin` 等）一并清理；`data`/`backup`/`tools`/`docs` 不动。
8. 核对安装后的 `OpenCode-Desktop.exe` / `OpenCode-Desktop.dll` /
   `opencode-cli.exe` 与解压出的文件 SHA256 逐字节一致；核对
   `opencode-cli.version` 等于目标版本、启动器哈希未变、`data` 仍存在、
   `resources\app.asar` 不存在。任何一步失败自动用备份 robocopy 回滚（排除
   `data`/`backup`）。
9. 更新 `VERSIONS.md`（版本、Source archive 名称/URL/SHA256/大小、程序文件 SHA256/大小、启动器
   哈希/大小、说明）并重新生成 `SHA256SUMS.txt`（大写 SHA256 + 两个空格 + `/`
   相对路径，排除 `data/*`、`backup/*`、`SHA256SUMS.txt` 自身），并自检新
   `OpenCode-Desktop.exe` 哈希已列入。
10. stdout 输出 JSON：`status`、`previous_version`、`version`、`portable_root`、
    `source_archive`、`source_archive_name`、`source_archive_sha256`、`backup_path`、`extracted_source`、
    `legacy_electron_removed`、`launcher_preserved`、`launcher_sha256`、
    `program_files`（`OpenCode-Desktop.exe` / `OpenCode-Desktop.dll` /
    `opencode-cli.exe` 的 sha256+size）、`versions_md`、`sha256sums`、
    `duration_seconds`。失败时退出码 1 并保留备份路径；成功退出码 0，临时解包目录
    自动删除。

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

- `Update-Portable.ps1` 不运行安装向导/安装器、不运行任何下载或解压出的 exe、不写注册表、
  不改环境变量；只用 .NET `ZipFile` 直接解压官方桌面 ZIP。2.6 没有 `app-update.yml` 或
  `app.asar`，无需删除/打补丁。
- 升级只替换程序文件，`data` 原样保留；降级同样可用 `-Zip` 指向旧版桌面 ZIP
  （若该版本在 pinned 表中，或当前 update feed 版本匹配，或本地 ZIP 提供）。
- 若便携目录中的 `OpenCodeStart.exe` 启动器被替换，脚本会检测到哈希变化并回滚。
- 从 2.5.1 Electron 便携包升级到 2.6.7 时，CLI 数据（`data\data\opencode`、
  `data\config\opencode`）保持不变；首次启动 2.6.7 会升级数据库 schema，旧
  `data\desktop` 若存在可手动复制为 `data\rune\config\ai.opencode.desktop` 作为
  UI 状态种子（或直接用 maker `-DataFrom` 生成新包更干净）。

## 4. 移动/复制前停止便携进程

官方 2.6 Desktop 关闭窗口后可能仍在托盘/后台运行，`opencode-cli.exe` 会继续占用
便携目录。移动或复制整个目录前，先在托盘退出；若仍有进程，运行：

```powershell
# 最简单：双击包根或仓库根的 Stop-OpenCode.bat（等价于 tools\Stop-Portable.ps1；
# 支持透传参数，例如 Stop-OpenCode.bat -WhatIf；失败时 pause 并返回退出码）
# 从便携包根目录（默认 root = tools 的父目录）
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1

# 从项目根目录（脚本在 tools 下，默认自动找 OpenCode-Portable）
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Stop-Portable.ps1

# 显式指定根目录
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -PortableRoot D:\OpenCode-Portable

# 只想重启（未运行则直接启动；运行中先保存退出再启动）
# 双击 Restart-OpenCode.bat，或运行：
powershell -ExecutionPolicy Bypass -File tools\Restart-Portable.ps1 -PortableRoot D:\OpenCode-Portable
```

行为（顺序很重要，避免 Desktop 在 stop 期间重新拉起服务）：

1. 解析便携根（规则同 `Update-Portable.ps1`，要求 `OpenCode-Desktop.exe` 存在）。
2. **先优雅停止**当前 root 下的 `OpenCode-Desktop.exe` / `opencode-desktop.exe`：
   先请求关闭主窗口并等待短暂时间；首次退出若出现“后台保持运行”提示，用 UI Automation
   仅针对该 PID 点击提示中的“退出/Quit”（`background-notice-quit`）；仅当优雅退出超时
   （约 10s）后进程仍存活时才回退 `Stop-Process -Force`。`stop_details` 记录每个进程的
   方式（`graceful-close`/`graceful-uia-quit`/`force`）。
3. Desktop 不再能重启服务后，用与启动器相同的 2.6 环境
   （`RUNE_DIRS_ROOT`、`XDG_DATA_HOME/CONFIG_HOME/CACHE_HOME/STATE_HOME`、
   `OPENCODE_CONFIG_DIR`、`OPENCODE_DISABLE_AUTOUPDATE=1`、
   `USERPROFILE/HOME/APPDATA/LOCALAPPDATA`、`TEMP/TMP/TMPDIR`；并清理继承的
   `OPENCODE*`/`RUNE*`/`XDG_*`）运行 `<root>\opencode-cli.exe service stop`
   （best effort，15s 超时/失败不阻塞后续；兼容旧
   `resources\opencode-cli.exe` 位置）。
4. **有界清理循环**：最多 15s，反复扫描并停止当前 root 下重新出现的
   `OpenCode-Desktop.exe`/`opencode-desktop.exe`/`opencode-cli.exe`；连续两次扫描为
   0 才判定成功。
5. 只处理**可执行文件路径位于当前 root 下**的上述进程；停止前打印 PID + 完整
   路径。绝不按进程名全局杀，绝不碰原版。
6. `-WhatIf` 只列出，不停止 Desktop、不运行 service stop。
7. 最终 0 进程 → exit 0；仍有残留 → exit 1 并打印 remaining。
   没有匹配进程时输出 `already-stopped` 并 exit 0；解析/权限失败会明确报错。
8. stdout 输出 JSON（`status`、`portable_root`、`processes`、`stopped`、`stop_details`、
   `graceful`、`force_fallback`、`remaining`、`service_stop`、`cleanup_rounds`、
   `duration_seconds`）。

`Restart-Portable.ps1` / `Restart-OpenCode.bat` 行为：

1. 解析便携根并校验 `OpenCodeStart.exe` / `OpenCode-Desktop.exe` 存在；否则报错 exit 1。
2. 检测当前 root 下是否有 `OpenCode-Desktop`/`opencode-desktop`/`opencode-cli` 进程。
3. 没有进程：以 root 为工作目录启动 `OpenCodeStart.exe`，exit 0。
4. 有进程：打印“正在保存并退出”，在子 PowerShell 进程中运行
   `tools\Stop-Portable.ps1 -PortableRoot <root>`（捕获退出码、抑制其详细 JSON）；
   只有退出码为 0 且 root 下剩余进程为 0 时，才重新启动 `OpenCodeStart.exe` 并 exit 0；
   否则打印错误、**不**启动新实例、exit 1。

## 5. 限制

- **FAT32**：单文件 4 GiB 上限。当前 DB 约 1 GB，但 zip/DB 可能继续增长；U 盘建议
  exFAT/NTFS。
- **运行中备份**：便携版运行时 GPU/缓存/引擎文件可能被锁，zip 会缺文件；DB 仍一致。
- **磁盘空间**：原版备份约等于 DB 大小；`--with-attachments` 约 113 MB；
  `--with-worktree` / `--with-repos` 会额外复制约 19.5 GB worktree；便携备份会包含
  `data\rune`（CLI 暂存约 273 MB、浏览器引擎约 800 MB）；升级备份约等于程序文件大小
  （约 440 MB）。请预留空间。
- **原版进程**：所有原版备份/迁移工具只读源数据，不需要也不能关闭原版；但恢复原版
  数据必须先关闭原版。
- **zip 大于 4 GB**：Python `zipfile` 支持 ZIP64；限制来自 FAT32 文件系统，不是工具。
