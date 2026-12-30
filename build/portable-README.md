# OpenCode Desktop 2.6.7 Windows 绿色便携版

本目录是 **OpenCode Desktop 2.6.7**（官方 win-x64 桌面 ZIP 直接解压制作，不运行安装器/exe）的绿色便携副本：
不安装、不需要管理员权限、不使用系统级环境变量，配置、会话数据、缓存、应用状态和
日志全部保存在本目录内。

2.6 已从 Electron 改为官方 Rust 原生桌面应用：`OpenCode-Desktop.exe` 是 thin loader，
加载 `OpenCode-Desktop.dll`；`opencode-cli.exe` 是官方 bundled CLI/sidecar。

## 快速开始

**双击本目录的 `Restart-OpenCode.bat`**（仓库根目录也有同名文件，会自动定位到
`OpenCode-Portable\`）：

- **没有正在运行的实例**：直接启动 `OpenCodeStart.exe`。
- **已有实例在运行**：先“保存并退出”，再重新启动。退出过程是优雅的：先请求关闭主窗口；
  首次退出时官方会弹出“OpenCode 会在后台保持运行”的提示，脚本会用 UI Automation 仅针对
  该进程点击其中的“退出/Quit”按钮（AutomationId `background-notice-quit`），然后以完整
  2.6 环境执行 `opencode-cli.exe service stop` 停止后台服务；只有优雅退出超时后仍存活才
  回退到 `Stop-Process -Force`。等本目录下进程全部退出后，再重新启动 `OpenCodeStart.exe`。
  数据、会话和配置都会保留。若旧实例停止失败（退出码非 0 或仍有残留进程），会报错并
  **不**启动新实例。
- 也可以直接运行 `OpenCodeStart.exe`（未运行时）启动。`OpenCodeStart.exe` 是便携启动器
  （Go 编写，windowsgui，无控制台窗口）；它为本进程的子进程设置便携环境变量并启动
  `OpenCode-Desktop.exe`（由官方 `opencode-desktop.exe` 改名，加载同目录同名的 `.dll`，
  即由官方 `opencode-desktop.dll` 改名的 `OpenCode-Desktop.dll`）。

**必须通过 `OpenCodeStart.exe`（或 `Restart-OpenCode.bat`）启动。** 直接运行
`OpenCode-Desktop.exe` 不会设置便携环境，可能写入真实用户目录，并连接或干扰已安装的
原版 OpenCode。

## 停止 / 移动 / 复制前

官方 Desktop 关闭窗口后可能仍在托盘/后台运行，`opencode-cli.exe` 会继续占用本目录。
移动或复制整个便携目录前，先在托盘退出；若仍有进程，运行：

```powershell
# 只列出匹配进程，不停止
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -WhatIf

# 先停止本目录 Desktop，再优雅停止服务并清理残留 CLI
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1
```

脚本按可执行文件完整路径过滤，只处理本便携目录下的 `OpenCode-Desktop.exe`
（以及兼容的 `opencode-desktop.exe`）和 `opencode-cli.exe`，不会按进程名全局杀进程，
也不会碰已安装的原版。没有进程时输出 `already-stopped` 并 exit 0；`-PortableRoot`
可显式指定根目录。脚本先优雅停止 Desktop（`CloseMainWindow`；若首次退出的后台提示挡住
退出，则针对该 PID 用 UI Automation 点击 `background-notice-quit`；优雅超时后才回退
`Stop-Process -Force`），再用与启动器相同的 2.6 环境变量执行
`opencode-cli.exe service stop`（best effort，15s 超时），最后做有界残余清理（最多 15s，
连续两次扫描为 0 才判定成功）。JSON 输出中的 `stop_details`/`graceful`/`force_fallback`
记录每个进程是优雅退出还是强制回退。

只重启而不长期关闭时，直接双击 `Restart-OpenCode.bat` 即可。也可以**双击本目录的
`Stop-OpenCode.bat`**（或仓库根的 `Stop-OpenCode.bat`）只做停止：等价于
`tools\Stop-Portable.ps1 -PortableRoot <本目录>`，支持透传参数（如 `-WhatIf`），失败时
pause 并返回退出码，成功直接退出。

## 目录结构

```
OpenCode-Portable/
├─ OpenCodeStart.exe             # 便携启动器（Go，windowsgui）
├─ OpenCode-Desktop.exe          # 官方 thin loader（opencode-desktop.exe 改名）
├─ OpenCode-Desktop.dll          # 官方 2.6.7 应用库（opencode-desktop.dll 改名）
├─ opencode-cli.exe              # 官方 bundled CLI/sidecar（不改名）
├─ opencode-cli.version          # 2.6.7
├─ i18n/                         # 官方多语言
├─ notification-icon.png
├─ LICENSE / THIRD_PARTY_NOTICES.md
├─ README.md / VERSIONS.md / SHA256SUMS.txt
├─ Restart-OpenCode.bat          # 启动/重启（未运行直接启动；运行中先保存退出再重启）
├─ Stop-OpenCode.bat             # 只停止（优雅保存退出；等价 tools\Stop-Portable.ps1）
├─ tools/                        # Stop-Portable.ps1、Restart-Portable.ps1、Update-Portable.ps1、migrate.py、backup_*.py
├─ docs/
├─ backup/                       # 备份目录（升级/数据备份/Force 更新备份）
└─ data/                         # 所有运行期数据（全部在本目录内）
   ├─ data/opencode/             # XDG_DATA_HOME：opencode.db、auth.json、log、repos、snapshot、tool-output、shell
   ├─ data/browse/               # browse MCP 稳定配对数据：browsers.json、browser-tokens.json、relay-token
   ├─ config/opencode/           # XDG_CONFIG_HOME / OPENCODE_CONFIG_DIR：opencode.json、plugins、plugins-override、skills、agents、cli.json；service.json（端口/密码）
   ├─ cache/                     # XDG_CACHE_HOME（cache/opencode：npm 插件/工具缓存）
   ├─ state/opencode/service.json  # XDG_STATE_HOME：服务注册（id/version/url/pid/password）
   ├─ logs/launcher.log          # 启动器日志
   ├─ tmp/                       # TEMP/TMP/TMPDIR（Bun 临时文件）
   ├─ home/                      # 便携 USERPROFILE/HOME/APPDATA/LOCALAPPDATA（GPU 缓存等）
   └─ rune/                      # RUNE_DIRS_ROOT
      ├─ config/rune-opencode/   # 应用设置
      ├─ config/ai.opencode.desktop/  # 可选：2.5.1 Electron UI 状态种子（只读导入）
      ├─ data/rune-opencode/     # opencode.sqlite（UI 状态）、cli/<ver>-x64-<fp>/（首启复制的 CLI）
      ├─ cache/ state/ logs/ downloads/
      └─ state/co.anomaly.opencode/browser-engine/  # 浏览器引擎（按需下载）
```

首次启动时 2.6.7 会把 bundled `opencode-cli.exe` 复制到
`data\rune\data\rune-opencode\cli\<version>-x64-<fingerprint>\`（约 273 MB），并在空闲时
后台下载浏览器/Office 引擎（本机实测约 800 MB）到
`data\rune\state\co.anomaly.opencode\browser-engine`。交付包**不包含**浏览器引擎缓存，
首次使用相关功能需要联网；CLI 暂存副本会在首启自动生成。

## 便携化原理（官方 2.6 隔离钩子）

启动器只对子进程设置以下环境变量，不修改父进程和系统环境，不写注册表、不建快捷方式：

| 变量 | 值 |
| --- | --- |
| `RUNE_DIRS_ROOT` | `<本目录>\data\rune` |
| `XDG_DATA_HOME` | `<本目录>\data\data` |
| `XDG_CONFIG_HOME` | `<本目录>\data\config` |
| `XDG_CACHE_HOME` | `<本目录>\data\cache` |
| `XDG_STATE_HOME` | `<本目录>\data\state` |
| `OPENCODE_CONFIG_DIR` | `<本目录>\data\config\opencode` |
| `USERPROFILE` | `<本目录>\data\home` |
| `HOME` | `<本目录>\data\home` |
| `APPDATA` | `<本目录>\data\home\AppData\Roaming` |
| `LOCALAPPDATA` | `<本目录>\data\home\AppData\Local` |
| `TEMP` / `TMP` / `TMPDIR` | `<本目录>\data\tmp` |
| `OPENCODE_DISABLE_AUTOUPDATE` | `1` |

启动器会先清理从其它 OpenCode 会话继承的 `OPENCODE*`、`RUNE*`、`XDG_*` 变量，再设置
上表覆盖值，避免另一个会话的 server URL、配置目录或数据路径泄漏进便携副本。

- `RUNE_DIRS_ROOT` 是官方 2.6 的隔离钩子：应用目录移到
  `<root>/{config,data,cache,state,logs}/<app-id>`（Windows 上 `<app-id>` 为
  `rune-opencode`）和 `<root>/downloads`；浏览器引擎等落在
  `<root>/state/co.anomaly.opencode`。UI 状态数据库位于
  `data\rune\data\rune-opencode\opencode.sqlite`。
- 在 `RUNE_DIRS_ROOT` 下官方自动禁用更新器，启动器另外设置
  `OPENCODE_DISABLE_AUTOUPDATE=1`；未安装/rooted 运行不写注册表和协议关联。
- CLI 引擎（会话数据库、auth、config、skills）使用 XDG 变量：
  `data\data\opencode\opencode.db`、`data\config\opencode`、
  `data\cache\opencode`、`data\state\opencode\service.json`；服务配置写在
  `data\config\opencode\service.json`。
- 2.6 没有 Electron，也没有 `app.asar`；不需要 14 字节补丁或任何官方程序内容修改。
  官方文件只有 `opencode-desktop.exe` / `opencode-desktop.dll` 这一对同步改名为
  `OpenCode-Desktop.exe` / `OpenCode-Desktop.dll`（内容逐字节一致）。

## 服务端口与注册

- 端口范围：`28895–28995`，永远不会使用本机原版默认的 `28894`。
- 服务注册：`data\state\opencode\service.json`（`id/version/url/pid/password`）。
- 端口配置：`data\config\opencode\service.json`：启动器只更新 `port` 字段，**保留**
  已有字段（`remote`/`remote.route`、`remoteAccepted`、`password`、`hostname`、`cors`、
  `env`、`disabled` 及未知字段）；文件缺失/无效时才写 `{"port":N}`。因此远程访问/配对
  设置与服务密码在关闭重开/重启后保持不变（与原版安装行为一致）。
- 只有当注册端口在范围内、PID 仍存活且可执行文件路径属于当前 root、
  `/api/info`（Basic Auth `opencode:<password>`）返回 200 且 `version`/`pid` 匹配时，
  启动器才复用该端口。否则会把不可信的旧注册重命名为
  `service.json.stale-<时间>`，优先复用配置中仍在 28895–28995 且当前空闲的 `port`，
  否则选择空闲端口并更新配置（不丢失其它字段）。
- 若当前 root 已有存活的 Desktop/CLI 进程（官方单实例机制接管），启动器不改写
  注册和端口配置，直接启动。
- 多个便携副本各自使用自己的端口和注册文件，不会互相串连；停止脚本也只处理指定
  root 下的进程。

## 从 2.5.1 迁移（保留历史会话与配置）

2.5.1 便携版与 2.6 便携版的 CLI 数据布局兼容：会话数据库都在
`data\data\opencode`，配置都在 `data\config\opencode`。

**推荐：用 maker/build 的 `-DataFrom` 迁移**

```powershell
# 仓库根目录：install.bat 只初始化/迁移，不启动（目标已存在时加 -Force 备份现有 data）
install.bat -DataFrom D:\旧路径\OpenCode-Portable -Force

# 在项目根目录（或解压后的 maker 目录）
powershell -ExecutionPolicy Bypass -File .\build.ps1 `
  -PortableDir OpenCode-Portable -DataFrom D:\旧路径\OpenCode-Portable
```

或使用 maker：

```powershell
powershell -ExecutionPolicy Bypass -File maker\Make-Portable.ps1 `
  -DataFrom D:\旧路径\OpenCode-Portable -OutputDir .\OpenCode-Portable
```

`-DataFrom` 会：

- 复制源 `data\config` 和 `data\data` 到新便携目录的对应位置；
- 源存在 `data\cache` 时一并复制（含 `data\cache\opencode` 的 npm 插件/工具缓存）；
- 若源是 2.5.1（有 `data\desktop` 且没有 `data\rune`），把 Electron userData
  复制到 `data\rune\config\ai.opencode.desktop`，作为 2.6 首次启动导入 UI 状态的
  只读种子（可选）；
- 若源是 2.6（有 `data\rune\config` 或 `data\rune\data\rune-opencode`），复制
  `data\rune\config` 和 `data\rune\data\rune-opencode`（排除约 273 MB 的 `cli` 暂存
  目录）；
- 复制后对插件/扩展/附件关键路径输出文件计数并校验（源有而目标缺失或文件数不一致则
  失败）：`data\config\opencode\plugins`、`plugins-override`、`skills`、`agents`、
  `cli.json`，`data\rune\data\rune-opencode\plugins`、
  `data\rune\config\rune-opencode\plugins-override`、`data\data\browse`、
  `data\data\opencode\shell`、`data\data\opencode\tool-output`；
- 目标 `OpenCode-Portable` 已存在时必须加 `-Force`，脚本会先把现有 `data` 备份到
  `backup\maker-<时间戳>\data`，再刷新程序文件并更新数据。

**插件 / 扩展 / Skills / browse MCP 的位置：**

- 2.5.1 / 2.4.2（TS 引擎）：本地插件 `data\config\opencode\plugins`；npm 插件写在
  `data\config\opencode\opencode.json` 的 `plugins`，缓存位于 `data\cache\opencode`；
  TUI 插件 `data\config\opencode\cli.json`；Skills `data\config\opencode\skills`；
  agents `data\config\opencode\agents`。
- 2.6.7 桌面：User 插件 `data\config\opencode\plugins`、Override
  `data\config\opencode\plugins-override`；桌面应用插件在
  `data\rune\data\rune-opencode\plugins` 与
  `data\rune\config\rune-opencode\plugins-override`。
- browse MCP：配置在 `data\config\opencode\opencode.json` 的 `mcp.servers.browse`；
  稳定配对数据（`browsers.json`、`browser-tokens.json`、`relay-token`）在
  `data\data\browse`，随 `data\data` 一起迁移；运行期 `relays/`、`browser-tokens.lock`、
  `~/.config/browse/settings.json`、`~/.local/state/browse` 不迁移。
- 2.6.7“扩展”页有 MCP / 插件 / 技能三栏；健康的内置桌面插件（browser/terminal/
  microsoft-office 等）按官方设计隐藏，“插件”栏只列非内置的已安装 server 插件。
  本机原版 2.4.2 与 2.5.1 便携版无自装 server 插件（无 `.config\opencode\plugins`、
  `cli.json`、`opencode.json` `plugins`），该栏为空属正常。

**手动迁移**：关闭旧便携版后，把旧目录的 `data\config` 与 `data\data` 复制到新
2.6.7 便携目录的 `data\config`、`data\data`（可选把旧 `data\desktop` 复制为
`data\rune\config\ai.opencode.desktop`）。不要复制旧程序文件。

本交付的 `OpenCode-Portable\data\data\opencode\opencode.db` 已由 2.6.7 CLI 迁移到
80 个 migration（历史数据 486 个会话 / 68,320 条消息 / 134,308 个 part 保持不变）。
若用 maker 从 2.5.1 `-DataFrom` 源重新制作，源库初始为 75 个 migration，首次用
2.6.7 启动时 CLI 会自动应用 75→80 的 migration，上述历史计数保持不变。升级前建议
保留旧 2.5.1 目录或做数据备份。

若只有已安装的原版 OpenCode（如 2.4.2），先制作便携版，再运行
`python tools\migrate.py` 把原版数据只读复制到便携目录，详见 `docs\MIGRATION.md`。

## 升级程序（保留 data）

**最简单（从仓库根目录）**：先停止便携版（`tools\Stop-Portable.ps1` 或托盘退出），
再运行 `install.bat -Force`（只初始化/刷新，不启动，保留 `data`；升级到其它版本用
`install.bat -Version <版本> -Force`），完成后双击 `Restart-OpenCode.bat` 启动。
也可以直接用本目录的更新脚本：

```powershell
# 默认 root = tools 的父目录，即本目录；如果便携版正在运行会拒绝升级
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1
```

`install.bat` 已把 `-Force`、`-Version`、`-Zip`、`-DataFrom` 等参数传给
`Make-Portable.ps1`，刷新程序/支持文件时保留 `data` 和 `backup`（升级前建议先备份）。
也可以命令行运行 `tools\Update-Portable.ps1`（默认 root = `tools` 的父目录，即本目录）：

```powershell
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1

# 指定本地官方桌面 ZIP / 显式 root / 同版本重装
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 `
  -Version 2.6.7 -Zip D:\downloads\opencode-desktop-win-x64-v2.6.7.zip -Force
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1 -PortableRoot D:\OpenCode-Portable
```

- 默认目标版本 `2.6.7`；来源是官方桌面 ZIP `opencode-desktop-win-x64-v2.6.7.zip`
  （209,019,258 bytes，SHA256
  `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`），URL：
  `https://opencode.ai/files/bin/2.6.7/opencode-desktop-win-x64.zip`。其它版本从 update feed
  `https://opencode.ai/update/api/latest/desktop/opencode` 的
  `metadata.targets["windows-x64"]` 获取（仅当 feed 版本与目标匹配；否则需本地 `-Zip`）。
- 用 .NET `ZipFile` 直接解压到临时目录（带 zip-slip 校验；**不执行安装器/安装包 exe，
  也不执行解压出的任何 exe**），校验 `opencode-cli.version`、DLL FileVersion/ProductVersion
  与 2.6.7 程序文件 pinned SHA256；不需要 7-Zip、Node.js，也不打 asar 补丁。旧的
  `-Installer` 参数会被明确拒绝并提示改用 `-Zip`。
- 升级前把当前程序文件备份到 `backup\program-<旧版本>-<UTC 时间戳>\`（排除
  `data`、`backup`），然后替换程序文件（映射
  `opencode-desktop.exe`→`OpenCode-Desktop.exe`、`opencode-desktop.dll`→`OpenCode-Desktop.dll`）。
  若从 2.5.1 Electron 包升级，会清理旧 Electron 程序文件；`OpenCodeStart.exe`、
  `data`、`tools`、`docs`、README 等保留。
- 替换后逐字节校验新程序文件与解压出的文件一致；任何一步失败都会自动用备份
  robocopy 回滚；随后重建 `SHA256SUMS.txt` 并更新 `VERSIONS.md`。
- 检测到本便携目录有进程运行时会拒绝升级（不杀进程）；请先运行
  `tools\Stop-Portable.ps1`（或托盘退出）再升级。`-Force` 仅用于同版本重装，
  不会绕过进程检查。
- 升级前建议先做数据备份：`python tools\backup_portable.py --verify --keep 5`。

## 校验与重建

- 目录内文件 SHA256 见 `SHA256SUMS.txt`（大写哈希 + 两个空格 + `/` 相对路径；
  排除 `data/*`、`backup/*`、`SHA256SUMS.txt` 自身、`__pycache__`/`*.pyc`）。
- 版本、官方桌面 ZIP（`Source archive`）URL/SHA256/大小、源码 commit、`OpenCode-Desktop.exe` /
  `OpenCode-Desktop.dll` / `opencode-cli.exe` / `OpenCodeStart.exe` 的大小与 SHA256
  见 `VERSIONS.md`。
- 重新制作：项目根 `build.ps1` 会先编译 Go 启动器（需要 Go），再调用
  `maker\Make-Portable.ps1`（只需 PowerShell + 官方桌面 ZIP）。maker 不需要
  7-Zip/Node/Go；`data\` 在 `-Force` 刷新时保留，`-DataFrom` 可迁移旧数据。
- 2.6.7 官方事实：桌面 ZIP 209,019,258 bytes、SHA256
  `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8`（制作/升级直接解压，不运行安装器）；源码 commit
  `e78283a2217c8c7501c5b45a4687ab1781f8e8c2`；官方文件
  `opencode-desktop.exe` 343,432 bytes、`opencode-desktop.dll` 167,098,248 bytes、
  `opencode-cli.exe` 273,401,224 bytes。

## 已知限制与风险

1. **必须经 `OpenCodeStart.exe` 启动**；直接运行 `OpenCode-Desktop.exe` 不会重定向
   数据目录。
2. **浏览器引擎按需下载**：交付包不含 `browser-engine` 缓存（约 800 MB），首次使用
   相关功能需联网下载；首次启动还会复制约 273 MB 的 CLI 到
   `data\rune\data\rune-opencode\cli`。
3. **U 盘运行未实测**（无实体 U 盘设备）；NTFS/exFAT 推荐，FAT32 单文件 4 GiB 上限
   可能被约 1 GB 且持续增长的数据库或备份/zip 超过。
4. **不要只复制部分文件**：移动/复制前先停止进程，整目录复制（含 `data\`）；
   数据路径固定为 `data\data\opencode`、`data\config\opencode` 等。
5. **不要跨副本/跨安装复制 `service.json`**：`data\config\opencode\service.json`
   （端口、密码、remote/配对设置等）与 `data\state\opencode\service.json` 属于本副本；
   同一副本重启会保留这些字段，但不同副本/安装之间不要混用，首次启动会生成/选择
   自己的端口与注册。
6. 制作/升级阶段只解压官方桌面 ZIP，不运行安装器/安装包 exe；运行便携版时仍会启动
   `OpenCode-Desktop.exe` / `opencode-cli.exe`。若策略禁止运行未签名/未知发布者程序，需自行
   放行；官方程序文件仅改名，内容未修改。
7. 迁移过来的全局配置里如果有 `mcp.servers.browse`，其 command 可能指向旧机器的
   绝对路径；换机器后若该文件不存在，browse MCP 会启动失败，但不影响 Desktop、
   模型、会话和 Skills；可在 `data\config\opencode\opencode.json` 里改为本机路径或
   删除该 MCP 项。配对数据（`data\data\browse` 的 `browsers.json` /
   `browser-tokens.json` / `relay-token`）已随交付包补齐并可由 `-DataFrom` /
   `migrate.py` 迁移，真实 Chrome relay 重连需在目标机器上实测。
8. `RUNE_DIRS_ROOT` 是官方 2.6.7 的隔离钩子；本包固定为 2.6.7，若未来大版本改变该
   机制需更新启动器和迁移方案。
9. 非常大的历史会话（数千 parts）在 UI 中预览可能较慢；数据本身完整。旧 2.5.1
   Electron UI 的预览问题不适用于 2.6 原生界面。

## 关闭

正常关闭窗口即可。启动器不常驻，不会拦截或结束其它 OpenCode 进程。
若关闭窗口后仍在托盘/后台运行（官方默认“保持后台运行”开启，首次关闭会提示），
可在托盘退出，或双击 `Stop-OpenCode.bat` / 运行 `tools\Stop-Portable.ps1`（会先优雅保存
再停止）；只想重启时双击 `Restart-OpenCode.bat`。移动/复制目录前建议先停止
（`Stop-OpenCode.bat` 或 `tools\Stop-Portable.ps1`）。
