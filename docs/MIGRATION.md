# 数据迁移（Migrate）

`tools/migrate.py` 把本机原版 OpenCode 的数据库、登录凭据和配置复制到
`OpenCode-Portable` 目录。原版数据全程只读，迁移结果是独立副本，原版仍可继续使用。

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

## 2. 路径映射

默认 `--source-home` 为当前用户 HOME（`USERPROFILE` / `HOME`），可用
`OPENCODE_MIGRATE_SOURCE_HOME` 覆盖。

| 原版路径 | 便携路径 | 说明 |
| --- | --- | --- |
| `%USERPROFILE%\.local\share\opencode\opencode.db` | `<root>\data\data\opencode\opencode.db` | SQLite Backup API 一致性副本，包含 WAL 中已提交内容 |
| `%USERPROFILE%\.local\share\opencode\auth.json` | `<root>\data\data\opencode\auth.json` | 文件不存在时**正常跳过**（不报错）；凭据可能已存在 DB 的 `credential` 表 |
| `%USERPROFILE%\.config\opencode\**` | `<root>\data\config\opencode\**` | 递归复制 `opencode.json`、agents、skills、plugins 等；**排除 `service.json`、`service-*.json`** |
| `%USERPROFILE%\.cache\opencode\**` | `<root>\data\cache\opencode\**` | 仅 `--with-cache` |
| `%USERPROFILE%\.local\share\opencode\{snapshot,tool-output,shell,repos}` | `<root>\data\data\opencode\...` | 仅 `--with-attachments`；本机约 113 MB（snapshot 111.3 MB、tool-output 1.5 MB、shell 0.4 MB、repos 0 MB） |
| `%USERPROFILE%\.local\share\opencode\worktree` | `<root>\data\data\opencode\worktree` | 仅 `--with-worktree`；本机约 **19.5 GB**，默认不复制 |
| 上述五个目录全部 | 同上 | `--with-repos`（兼容旧用法，等价于 `--with-attachments --with-worktree`） |

不迁移的内容：

- `%APPDATA%\ai.opencode.desktop`（Electron userData）：便携版使用
  `<root>\data\desktop`，会生成新的窗口状态/缓存；历史会话不受影响。
- `%USERPROFILE%\.local\state\opencode`（原版 service 注册，含原版端口/PID/密码）：
  不复制，避免便携版误连原版服务。便携版会在自己的 `data\state` 下注册。
- `config\opencode\service.json`、`config\opencode\service-*.json`（任意层级）：
  **显式排除**。原版 `service.json` 含原版 service 密码和 `remote.route`
  （OpenTunnel 路由）；复制到便携配置会让便携服务复用原版凭据，造成冲突或泄漏。
  便携版启动器会在首次启动时用空闲端口重新生成自己的 `service.json`。
- 原版程序目录和安装器。

`<root>` 是便携根目录，默认是 `tools\migrate.py` 的上两级，即
`...\OpenCode-Portable`。在项目根目录开发测试时请显式传 `--portable-root`。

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

- 2.4.x 实际 schema：`session_v2` / `session_message` / `session_part`
- 旧 schema：`sessions` / `messages` / `parts`（也兼容单数 `session` / `message` / `part`）

如果两类都匹配不到，工具会打印实际表名并失败，不会猜测计数。

## 4. 命令示例

先在 `OpenCode-Portable` 已存在的情况下做计划（不写任何文件）：

```powershell
python tools\migrate.py --dry-run
```

正式迁移（默认只迁 DB + auth + config；config 中的 `service*.json` 会被排除，并在
`backup\original-<UTC>` 先备份原数据）：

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
python tools\migrate.py --with-attachments
```

连同 worktree 一起迁移（本机约 19.5 GB，谨慎；会同时写入便携目标与原数据备份）：

```powershell
python tools\migrate.py --with-attachments --with-worktree
```

兼容旧用法：`--with-repos` 复制全部五个目录（等价于上一条）：

```powershell
python tools\migrate.py --with-repos
```

连同缓存（~/.cache/opencode）一起迁移：

```powershell
python tools\migrate.py --with-cache --with-attachments
```

目标已有数据时覆盖（先备份现有便携数据到 `backup\portable-pre-migrate-<UTC>`）：

```powershell
python tools\migrate.py --force
```

不推荐：跳过原数据备份（仍然不会写源）：

```powershell
python tools\migrate.py --skip-backup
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
- `source_unchanged`：db/wal/shm 的 size/mtime 以及 auth/config 哈希是否未变
- `duration_seconds`

手动复核：

```powershell
python -c "import sqlite3; c=sqlite3.connect('file:D:/code/opencode-portable/OpenCode-Portable/data/data/opencode/opencode.db?mode=ro',uri=True); print(c.execute('PRAGMA integrity_check').fetchone()[0]); print(c.execute('SELECT COUNT(*) FROM session_v2').fetchone()[0], c.execute('SELECT COUNT(*) FROM session_message').fetchone()[0])"

Get-FileHash <root>\data\data\opencode\opencode.db -Algorithm SHA256
Get-Content <root>\backup\original-*\manifest.json -Raw
# 便携 config 不应出现 service 文件：
Get-ChildItem <root>\data\config\opencode -Recurse -Filter 'service*.json'
```

在便携版里打开一个迁移前的历史会话，再新建一个会话，重启便携版确认二者仍在。

## 6. 限制与已知问题

- **版本兼容性需要实测**：本机原版是 2.4.2，目标便携版是 2.5.1。迁移只是复制
  SQLite 数据；源库已应用 64 个 migration，2.5.1 首次启动时还会执行自己的数据库
  迁移。是否能在 2.5.1 中正常打开全部历史会话，必须在便携副本上实测（见
  T3/TEST_PLAN），不要在原版上试。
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
  不会被复制到便携 config；便携启动器会用空闲端口重新生成自己的服务注册。迁移时的
  原数据自动备份也排除这些文件（`manifest.json` 的 `config_excluded` 记录清单）。
  若旧版本已经复制过，删除 `<root>\data\config\opencode\service.json` 后重启便携版。
  需要完整保留原版 service 凭据时，使用 `tools\backup_original.py`（它会完整备份
  config；备份含敏感信息，请妥善保管）。
- **目标正在运行**：`--force` 替换数据库前需要关闭便携版，否则 Windows 文件锁会
  导致替换失败；工具会报错并保留备份，不会杀进程。
- **源库持续写入**：读事务快照保证副本内部一致；快照之后的源新消息不会出现在本次
  迁移中。需要包含最新消息时，重新运行 `--force` 迁移（会先备份现有便携数据）。
- 迁移不处理插件内部写死的绝对路径（例如 MCP server 的 `cwd`）；这些需要在
  `opencode.json` 里按便携环境调整。
- 迁移不会修改原版注册表、环境变量或安装目录。
