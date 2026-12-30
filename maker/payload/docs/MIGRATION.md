# 数据迁移（Migrate）

`tools/migrate.py` 把本机原版 OpenCode（如已安装的 2.4.2）的数据库、登录凭据、配置
（含 `plugins`/`skills`/`agents` 等）和 browse MCP 配对数据只读复制到
**OpenCode Desktop 2.6.7 便携版**目录。原版数据全程只读，迁移结果是独立副本，原版仍可
继续使用。

如果你已经有旧的 **2.5.1（或 2.6）便携目录**，不需要用 `migrate.py`：直接用
`build.ps1` / `maker\Make-Portable.ps1` 的 `-DataFrom <旧便携根目录>`（或手动复制
`data\config` + `data\data`）即可，见下文第 2 节。制作/升级使用官方桌面 ZIP 直接解压，
不运行安装器/安装包 exe，也不执行解压出的任何 exe。

## 1. 安全保证

- 原版数据库只用 SQLite 只读 URI 打开：`file:...?mode=ro&immutable=0`，并设置
  `PRAGMA query_only=ON`。
- 复制使用 SQLite Backup API，而不是直接拷贝 `opencode.db` + `-wal`。复制期间在源连接上
  持有读事务，因此即使原版正在运行、正在写 WAL，副本也是一致快照。
- 不写、不改名、不删除原版目录中的任何文件；不 checkpoint、不打开读写连接。
- 所有写入只发生在 `--portable-root` 及其 `backup` 子目录内。若目标路径落在原版数据
  目录内，工具会拒绝执行。
- 迁移前默认先备份原数据（可用 `--skip-backup` 跳过，不推荐）。
- 目标数据库先写入临时文件，行数和 `PRAGMA integrity_check` 都通过后才原子替换。
  失败时保留临时副本或在 `backup\failed-*` 下保留目标副本供排查。

> 重要：不要停止/重启原版 OpenCode。迁移只需要读取，不需要关闭原版。
> 原版自身在迁移期间仍会写自己的 WAL，所以源 `opencode.db-wal` 的 mtime 可能变化，
> 这属于原版进程的正常写入，不是迁移工具写入。JSON 摘要会分别记录 db/wal/shm 的
> 前后状态；`source_unchanged=false` 时先看具体哪个文件变化。

## 2. 路径映射（2.6.7 便携布局）

2.6.7 的便携目录沿用 XDG 布局，CLI 引擎数据仍在 `data\data` / `data\config`；2.6 新增
桌面应用自己的 `data\rune`（`RUNE_DIRS_ROOT`）和 `data\state\opencode\service.json`。

默认 `--source-home` 为当前用户 HOME（`USERPROFILE` / `HOME`），可用
`OPENCODE_MIGRATE_SOURCE_HOME` 覆盖。

| 原版路径 | 2.6.7 便携路径 | 说明 |
| --- | --- | --- |
| `%USERPROFILE%\.local\share\opencode\opencode.db` | `<root>\data\data\opencode\opencode.db` | SQLite Backup API 一致性副本，包含 WAL 中已提交内容 |
| `%USERPROFILE%\.local\share\opencode\auth.json` | `<root>\data\data\opencode\auth.json` | 文件不存在时**正常跳过**（不报错）；凭据可能已存在 DB 的 `credential` 表 |
| `%USERPROFILE%\.config\opencode\**` | `<root>\data\config\opencode\**` | 递归复制 `opencode.json`、`plugins`、`plugins-override`、`skills`、`agents`、`cli.json` 等；**排除 `service.json`、`service-*.json`（规则不变）** |
| `%USERPROFILE%\.local\share\browse\{browsers.json,browser-tokens.json,relay-token}` | `<root>\data\data\browse\...` | 默认迁移 browse MCP 稳定配对文件；源不存在时跳过不报错；不迁移 lock/relays/settings/state |
| `%USERPROFILE%\.cache\opencode\**` | `<root>\data\cache\opencode\**` | 仅 `--with-cache`（npm 插件/工具缓存；2.5.1 便携源也可用 `-DataFrom` 复制 `data\cache`） |
| `%USERPROFILE%\.local\share\opencode\{snapshot,tool-output,shell,repos}` | `<root>\data\data\opencode\...` | 仅 `--with-attachments`；本机约 113 MB（snapshot 111.3 MB、tool-output 1.5 MB、shell 0.4 MB、repos 0 MB） |
| `%USERPROFILE%\.local\share\opencode\worktree` | `<root>\data\data\opencode\worktree` | 仅 `--with-worktree`；本机约 **19.5 GB**，默认不复制 |
| 上述五个目录全部 | 同上 | `--with-repos`（兼容旧用法，等价于 `--with-attachments --with-worktree`） |

不迁移的内容：

- `%APPDATA%\ai.opencode.desktop`（原版 2.5.1 Electron userData）：2.6.7 使用
  `RUNE_DIRS_ROOT` 下的 `<root>\data\rune`。UI 状态数据库为
  `<root>\data\rune\data\rune-opencode\opencode.sqlite`；若从 2.5.1 便携版升级，可把旧
  `data\desktop` 放到 `<root>\data\rune\config\ai.opencode.desktop` 作为 2.6 首次启动的
  只读导入种子（`-DataFrom` 会自动处理）。历史会话不受影响。
- 原版 `~/.local/state/opencode`（原版 service 注册，含原版端口/PID/密码）：不复制。
  2.6.7 的服务注册在 `<root>\data\state\opencode\service.json`，端口配置在
  `<root>\data\config\opencode\service.json`，启动器首次启动时生成自己的端口/注册。
- `config\opencode\service.json`、`config\opencode\service-*.json`（任意层级）：
  **显式排除**。原版 `service.json` 含原版 service 密码和 `remote.route`
  （OpenTunnel 路由）；复制到便携配置会让便携服务复用原版凭据，造成冲突或泄漏。
  2.6 的启动器会在首次启动时写入只含 `{"port":N}` 的
  `<root>\data\config\opencode\service.json`。
- `~/.local/share/browse` 的 `browser-tokens.lock`、`relays/` 等运行期文件；
  `~/.config/browse/settings.json`（含原版机器绝对路径）与 `~/.local/state/browse`
  （运行期 pid/port/日志）：不迁移，只迁移上面三个稳定配对文件。
- 原版程序目录和安装器。

`<root>` 是 2.6.7 便携根目录，默认是 `tools\migrate.py` 的上两级（脚本位于
`<root>\tools\` 时即 `<root>`）。在项目根目录开发/测试时脚本在仓库 `tools\` 下，
上两级是仓库根而不是 `OpenCode-Portable`，请显式传
`--portable-root OpenCode-Portable`（或运行
`OpenCode-Portable\tools\migrate.py`，其默认 root 就是便携根）。

### 2.1 从 2.5.1 便携版迁移到 2.6.7

2.5.1 和 2.6.7 的 CLI 数据布局一致（`data\data\opencode`、`data\config\opencode`），
推荐直接使用仓库根 `install.bat`（只初始化/迁移，不启动；目标已存在时加 `-Force`）：

```bat
install.bat -DataFrom D:\旧路径\OpenCode-Portable -Force
```

迁移完成后双击 `Restart-OpenCode.bat` 启动。也可以使用 maker / build.ps1：

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1 `
  -PortableDir OpenCode-Portable -DataFrom D:\旧路径\OpenCode-Portable
```

`-DataFrom` 复制源 `data\config`、`data\data`，以及源存在时的 `data\cache`
（含 `data\cache\opencode` 的 npm 插件/工具缓存）；源若只有 `data\desktop`（Electron
userData）而没有 `data\rune`，复制到新 `data\rune\config\ai.opencode.desktop` 作为种子；
源若是 2.6（有 `data\rune\config` / `data\rune\data\rune-opencode`），复制
`data\rune\config` 和 `data\rune\data\rune-opencode`（排除 `cli` 暂存目录）。
复制后脚本会对插件/扩展/附件关键路径输出文件计数并校验（源有而目标缺失或文件数不一致
则失败）：`data\config\opencode\plugins`、`plugins-override`、`skills`、`agents`、
`cli.json`，`data\rune\data\rune-opencode\plugins`、
`data\rune\config\rune-opencode\plugins-override`、`data\data\browse`、
`data\data\opencode\shell`、`data\data\opencode\tool-output`。目标已存在时用 `-Force`，
脚本会先把现有 `data` 备份到 `backup\maker-<时间戳>\data`。

也可以手动复制：关闭旧便携版后，把旧 `data\config` 和 `data\data` 复制到新 2.6.7
便携目录的 `data\config`、`data\data`（可选把旧 `data\cache` 复制为 `data\cache`、
旧 `data\desktop` 复制为 `data\rune\config\ai.opencode.desktop`），不要复制旧程序文件。

### 2.2 插件 / 扩展 / Skills / browse MCP 的迁移位置

- **2.4.2 / 2.5.1（TS 引擎）**：本地插件在 `data\config\opencode\plugins`；
  npm 插件写在 `data\config\opencode\opencode.json` 的 `plugins` 并缓存于
  `data\cache\opencode`；TUI 插件在 `data\config\opencode\cli.json`；Skills 在
  `data\config\opencode\skills`，agents 在 `data\config\opencode\agents`。`migrate.py`
  递归复制 `.config\opencode`（含 `plugins`/`skills`/`agents`/`cli.json`），`-DataFrom`
  复制整套 `data\config`、`data\data`、`data\cache`。
- **2.6.7 桌面**：User 插件 `data\config\opencode\plugins`、Override
  `data\config\opencode\plugins-override`；桌面应用自己的插件在
  `data\rune\data\rune-opencode\plugins` 与
  `data\rune\config\rune-opencode\plugins-override`（`-DataFrom` 会随 `data\rune` 复制）。
- **browse MCP**：`opencode.json` 的 `mcp.servers.browse` 配置照常保留；配对数据
  （`browsers.json`、`browser-tokens.json`、`relay-token`）位于
  `data\data\browse`。`migrate.py` 默认从 `~/.local/share/browse` 迁移这三个文件；
  `-DataFrom` 复制 `data\data` 时一并带上（交付包已补齐）。
- **2.6.7“扩展”页**：MCP / 插件 / 技能三栏是官方 UI；健康的内置桌面插件
  （browser/terminal/microsoft-office 等）按官方设计隐藏，“插件”栏只列非内置的已安装
  server 插件。本机原版 2.4.2 与 2.5.1 便携版未发现自装 server 插件（无
  `.config\opencode\plugins`、`cli.json`、`opencode.json` 的 `plugins` 键），因此该栏为空
  属正常，不代表迁移丢失。

本交付的 `OpenCode-Portable` 数据库已经由 2.6.7 CLI 迁移到 80 个 migration（2.5.1 的
75 行 → 2.6.7 的 80 行，新增 `session_asset`/`workspace`/`worktree`/`blob_ref_v2`
等表），`session_v2` / `session_message` / `session_part` 计数（486 / 68,320 /
134,308）保持不变。若用 maker 从 2.5.1 `-DataFrom` 源重新制作，源库初始为 75 行，
首次用 2.6.7 启动时 CLI 会自动应用 75→80 的 migration，历史计数同样保持不变。
迁移前的旧 2.5.1 目录建议保留备份，确认新包可启动、历史会话可读后再清理。

## 3. 数据库一致性

1. 只读连接源库并 `BEGIN`，在同一连接上执行：
   - `SELECT COUNT(*)` 记录 sessions / messages / parts 快照计数；
   - `Connection.backup()` 复制到目标目录的临时文件；
   - 再取一次计数，确认读事务内快照没有变化。
2. 对临时副本执行 `PRAGMA integrity_check` 和同样的计数。
3. 源快照计数、临时副本计数、最终目标计数三者一致才成功。
4. 删除目标旧的 `opencode.db-wal` / `-shm`（旧 WAL 不能与新 DB 混用），再用
   `os.replace` 原子替换 `opencode.db`。
5. 对最终目标再次执行计数和 `PRAGMA integrity_check`。

表名自动探测，兼容两类 schema：

- 2.4.x / 2.5.x / 2.6.x 实际 schema：`session_v2` / `session_message` / `session_part`
- 旧 schema：`sessions` / `messages` / `parts`（也兼容单数 `session` / `message` / `part`）

如果两类都匹配不到，工具会打印实际表名并失败，不会猜测计数。

## 4. 命令示例

先确认目标便携版已生成（`OpenCode-Portable\OpenCodeStart.exe` 存在）。在项目根目录
做计划（不写任何文件）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --dry-run
```

正式迁移（默认只迁 DB + auth + config；config 中的 `service*.json` 会被排除，并在
`backup\original-<UTC>` 先备份原数据）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable
```

在便携包内运行（`<root>\tools\migrate.py`，默认 root 即便携根）：

```powershell
python tools\migrate.py
```

指定路径（测试或非默认布局）：

```powershell
python tools\migrate.py `
  --portable-root D:\code\opencode-portable\OpenCode-Portable `
  --source-home C:\Users\cyzhou
```

迁移历史附件所需的小目录（snapshot/tool-output/shell/repos，本机约 113 MB）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --with-attachments
```

连同 worktree 一起迁移（本机约 19.5 GB，谨慎；会同时写入便携目标与原数据备份）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --with-attachments --with-worktree
```

兼容旧用法：`--with-repos` 复制全部五个目录（等价于上一条）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --with-repos
```

连同缓存（`~/.cache/opencode`）一起迁移：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --with-cache --with-attachments
```

目标已有数据时覆盖（先备份现有便携数据到 `backup\portable-pre-migrate-<UTC>`）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --force
```

不推荐：跳过原数据备份（仍然不会写源）：

```powershell
python tools\migrate.py --portable-root OpenCode-Portable --skip-backup
```

退出码：`0` 成功或 dry-run；`1` 失败。进度日志写 stderr，stdout 只输出 JSON 摘要。

## 5. 校验

JSON 摘要关键字段：

- `status`：`ok` / `dry-run` / `error`
- `source.counts` 与 `destination.counts`：sessions / messages / parts
- `destination.integrity_check`：应为 `ok`
- `destination.db_sha256`：目标 DB 的 SHA256
- `source_inventory.db.sha256`：源数据库**备份副本**的 SHA256（不是直接读源库算）
- `backup_path`：原数据备份目录（含 `manifest.json`）
- `config_excluded`：被排除的源 config 服务文件列表（`service.json` / `service-*.json`）；
  `destination.config_excluded` 必须为空
- `extensions`：`source` / `destination` 的插件/扩展文件计数
  （`plugins`、`plugins_override`、`skills`、`agents`、`cli_json`）
- `browse`：browse MCP 配对文件迁移结果（`status` 为 `migrated` / `skipped` /
  dry-run 的 `planned`；`migrated_names` 为复制的稳定文件名；`skipped_entries` 为源目录
  中未迁移的运行期条目；`files` 含源/目标路径、大小与 SHA256）
- `source_unchanged`：db/wal/shm 的 size/mtime 以及 auth/config/browse 哈希是否未变
- `duration_seconds`

手动复核（2.6.7 路径）：

```powershell
python -c "import sqlite3; c=sqlite3.connect('file:D:/code/opencode-portable/OpenCode-Portable/data/data/opencode/opencode.db?mode=ro',uri=True); print(c.execute('PRAGMA integrity_check').fetchone()[0]); print(c.execute('SELECT COUNT(*) FROM session_v2').fetchone()[0], c.execute('SELECT COUNT(*) FROM session_message').fetchone()[0], c.execute('SELECT COUNT(*) FROM session_part').fetchone()[0]); print('migrations', c.execute('SELECT COUNT(*) FROM migration').fetchone()[0])"

Get-FileHash <root>\data\data\opencode\opencode.db -Algorithm SHA256
Get-Content <root>\backup\original-*\manifest.json -Raw
# 便携 config 不应出现迁移来的旧 service 文件（干净交付包在首次启动前没有 service.json；
# 首次启动后启动器会写入只含 port 的 data\config\opencode\service.json）：
Get-ChildItem <root>\data\config\opencode -Recurse -Filter 'service*.json'
# 2.6.7 服务注册：
Get-Content <root>\data\state\opencode\service.json -Raw
```

在便携版里打开一个迁移前的历史会话，再新建一个会话，重启便携版确认二者仍在。

## 6. 限制与已知问题

- **版本兼容性**：本机原版是 2.4.2，交付便携包是 2.6.7。`migrate.py` 只是复制
  SQLite 数据到 2.6.7 布局；若是 2.5.1 源库（75 个 migration），2.6.7 首次启动会
  自动应用 75→80 的 migration。实际交付的 `OpenCode-Portable` 是从 2.5.1 便携版
  （486 会话）经 `-DataFrom` 迁移，并由 2.6.7 启动验证，当前 DB 已是 80 个
  migration；若要把 2.4.2 原版直接迁入 2.6.7，建议先在副本验证后再替换正式目录。
- **2.5.1 → 2.6.7 桌面状态**：2.6 桌面应用状态在 `data\rune\data\rune-opencode`
  （`opencode.sqlite` 等），首次启动会把 bundled CLI 复制到
  `data\rune\data\rune-opencode\cli\<version>-x64-<fingerprint>\`（约 273 MB），并
  按需下载浏览器引擎到 `data\rune\state\co.anomaly.opencode\browser-engine`（约
  800 MB）。这些缓存不属于迁移数据；可用 `-DataFrom` 复制 2.6→2.6 的
  `data\rune\config` 与应用数据（排除 `cli`）。
- **默认不搬 19.5 GB 级数据**：本机 `worktree` 约 **19.5 GB**；默认只迁移
  DB/auth/config。`--with-attachments` 复制 snapshot/tool-output/shell/repos
  （约 113 MB），**不会**复制 worktree；`--with-worktree` 显式复制 worktree
  （约 19.5 GB，谨慎）；`--with-repos` 是兼容旧用法，等价于
  `--with-attachments --with-worktree`。迁移前的原数据自动备份也会复制所选的这些
  目录（例如带 `--with-worktree` 时备份也会多占约 19.5 GB）。
- **FAT32 限制**：单个文件最大 4 GiB。当前 DB 约 1 GB，但会话增长后可能超过；zip
  备份也可能超过。U 盘建议 exFAT/NTFS。
- **auth.json 可能不存在**：本机原版没有 `auth.json`（`~/.local/share/opencode`、
  config、state 下都没有），provider 凭据在 DB 的 `credential` 表中
  （`account` 表为空）。migrate 将缺失的 auth.json 视为正常并跳过（不报错）；
  若便携版仍要求登录，在便携版登录一次即可，不会影响原版。
- **service.json 已排除**：`config\opencode\service.json`、`service-*.json`（任意层级）
  不会被复制到便携 config；2.6.7 启动器会用空闲端口重新生成自己的
  `data\config\opencode\service.json` 和 `data\state\opencode\service.json`。迁移时的
  原数据自动备份也排除这些文件（`manifest.json` 的 `config_excluded` 记录清单）。
  若旧版本已经复制过，删除 `<root>\data\config\opencode\service.json` 与
  `<root>\data\state\opencode\service.json` 后重启便携版。
  需要完整保留原版 service 凭据时，使用 `tools\backup_original.py`（它会完整备份
  config；备份含敏感信息，请妥善保管）。
- **目标正在运行**：`--force` 替换数据库前需要关闭便携版，否则 Windows 文件锁会
  导致替换失败；工具会报错并保留备份，不会杀进程。
- **源库持续写入**：读事务快照保证副本内部一致；快照之后的源新消息不会出现在本次
  迁移中。需要包含最新消息时，重新运行 `--force` 迁移（会先备份现有便携数据）。
- 迁移不处理插件内部写死的绝对路径（例如 `mcp.servers.browse` 的 `command`/`cwd`
  可能指向原版 `C:\Users\<用户>\.local\bin\browse.exe` 与旧 HOME）；换机器后若该文件
  不存在，browse MCP 会启动失败，可在 `data\config\opencode\opencode.json` 改为本机
  路径。配对数据（`data\data\browse`）已迁移，但真实 Chrome 浏览器 relay 重连仍需在
  目标机器上实测。
- 2.6.7 稳定版“扩展”页隐藏健康内置桌面插件、且“插件”栏只列非内置 server 插件属于官方
  行为；本机原版/2.5.1 无自装 server 插件，因此不能用该栏判断本次数据是否迁移成功。
- 迁移不会修改原版注册表、环境变量或安装目录。
