# OpenCode Desktop Windows 绿色便携版 — 实施计划

日期：2026-12-13
目标版本：OpenCode Desktop **v2.5.1（最新版）**（官方 win-x64 安装包）
源码固定点：`anomalyco/opencode` tag `v2.5.1`，commit `d98c6c183c72d0f9aa66108721b2a27c04936df2`

> 需求变更：2026-12-13 用户明确要求“用最新的版本”，目标由 2.4.6 改为当前最新 2.5.1。原 2.4.6 构建作废，构建脚本/文档/测试统一改为 2.5.1。

## 1. 目标与验收

交付一个可双击运行、可整目录复制/换盘/换路径、数据全部落在程序目录内的 OpenCode Desktop 便携版：

- 保留官方 Desktop 原版 UI / 功能 / 资源，不做二次客户端。
- 所有持久化数据（配置、auth、SQLite、会话、缓存、插件、Skills、日志、Electron userData）在便携目录内。
- 不安装、不需要管理员权限、不写系统级注册表、不改系统环境变量、不依赖 Node/Bun/npm。
- 现有机器上的 OpenCode 安装及数据不受影响（只读访问，迁移用独立副本）。
- 历史会话迁移后可打开；重启后数据仍在。

## 2. 现状侦察结论（已实际检查）

| 项目 | 实际情况 |
| --- | --- |
| 已安装 Desktop 版本 | **2.4.2**（`resources/app.asar` package.json = 2.4.2，`opencode-cli.version` = 2.4.2） |
| 已安装位置 | `C:\Users\cyzhou\AppData\Local\Programs\ai.opencode.desktop` |
| 更新器已下载 | `2.5.1` 安装包（pending），不主动触发 |
| 用户数据目录 | `C:\Users\cyzhou\AppData\Roaming\ai.opencode.desktop`（Electron userData） |
| 引擎数据 | `C:\Users\cyzhou\.local\share\opencode`（`opencode.db` 约 985 MB，含 WAL；整目录约 20.9 GB，含 repos/snapshot 等） |
| 配置 | `C:\Users\cyzhou\.config\opencode`（agents/skills/opencode.json） |
| 缓存/状态 | `~/.cache/opencode`、`~/.local/state/opencode` |
| 已安装 APP 的 asar 完整性校验 | 未启用（exe 内无 `ElectronAsarIntegrity` / `EnableEmbeddedAsarIntegrityValidation` 字符串） |
| 版本差异 | 任务书最初写“已安装 2.4.6”，实测为 2.4.2；用户 2026-12-13 改为“用最新版”。本计划构建 **2.5.1**，不升级/不触碰现装 2.4.2 |

> 说明：以上差异会写入最终测试报告，不静默忽略。

## 3. 技术方案（最小修改）

### 3.1 不修改官方 app.asar

v2.5.1 打包版 `out/main/index.js`（源码 `packages/desktop/src/main/lifecycle/configure.ts`）同样含官方 test-root 机制：

- 环境变量 `OPENCODE_DESKTOP_TEST_ROOT=<root>` 在打包版同样生效；
- 启动时创建 `data/config/cache/state/desktop/session/documents` 子目录；
- 设置 `XDG_DATA_HOME/XDG_CONFIG_HOME/XDG_CACHE_HOME/XDG_STATE_HOME`；
- `app.setPath('userData', <root>/desktop)`、`app.setPath('sessionData', <root>/session)`。

因此数据重定向**不需要改 app.asar**，只需启动器在子进程环境里设置该变量。这是当前版本实现“零数据逻辑修改”的最小方案；唯一的资源修改是 3.3 的 14 字节协议注册补丁。

风险与兜底：该变量名义上是测试钩子，未来版本可能移除。本交付固定 2.5.1；README 记录风险；若未来失效，按附录补丁（给 `configure.ts` 增加 `OPENCODE_PORTABLE_HOME`）重新打包。

### 3.2 自动更新

v2.5.1 的 updater 仅在 `app.isPackaged && existsSync(resources/app-update.yml)` 时启用。便携包删除 `resources/app-update.yml`，即按官方逻辑关闭自动更新，避免更新覆盖便携补丁/资源；升级由 `Update-Portable.ps1` 手动完成（先备份 data）。

### 3.3 注册表

官方 `prepareDesktop` 的条件是 `app.isPackaged || env !== "1"`，打包版恒为 true，**仅设环境变量无法阻止** `app.setAsDefaultProtocolClient('opencode')` 写 `HKCU\Software\Classes\opencode`。

因此对便携副本 `app.asar` 做**等长 14 字节补丁**：把 `(L.isPackaged||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==\`1\`)` 中的 `L.isPackaged||` 替换为 `false&&false||`。文件大小/偏移不变，打包版也会尊重该环境变量；启动器设置 `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1` 后不再写注册表。补丁前后 SHA256 记录在 VERSIONS.md。

测试时只读监控 `HKCU\Software\Classes\opencode`，不得修改/删除用户原有键。

### 3.4 启动器

- Go 1.20（本机已装）静态编译，`-H windowsgui`，无运行库依赖。
- 根目录 `OpenCodeStart.exe` = 启动器；官方二进制改名为 `OpenCode-Desktop.exe`（二进制内容不改，签名不受影响）。
- 以自身 exe 路径定位根目录（支持中文/空格/不同盘符/UNC）。
- 创建 `<root>\data` 及以下目录：`data`、`config\opencode`、`cache`、`state`、`desktop`、`session`、`documents`、`home\AppData\Roaming`、`home\AppData\Local`、`home\.local\state\opencode`、`logs`。
- 设置子进程环境（仅子进程，不改系统）：
  - `OPENCODE_DESKTOP_TEST_ROOT=<root>\data`（官方钩子会创建子目录，并重定向 XDG 与 Electron userData/sessionData）
  - `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1`（禁止写 opencode:// 注册表）
  - `USERPROFILE=<root>\data\home`、`HOME=<root>\data\home`
  - `APPDATA=<root>\data\home\AppData\Roaming`、`LOCALAPPDATA=<root>\data\home\AppData\Local`
- 服务端口隔离（必须）：启动器在 `<root>\data\config\opencode\service.json` 预写空闲端口（默认候选 28895–28995；优先复用便携注册文件里仍在监听的端口），保留已有 `password` 等字段。禁止用默认 28894，否则会与原版冲突。
- 为什么必须重定向 USERPROFILE：v2.5.1 的 `preferApplicationEnvironment` 在 Windows 会删除 `XDG_STATE_HOME`，服务注册会回退到 `USERPROFILE\.local\state`。不重定向会把注册泄漏到真实用户目录，甚至让便携版发现并尝试替换原版 28894 服务（已实测）。重定向后注册落在便携 `home\.local\state\opencode`。
- 启动 `OpenCode-Desktop.exe`，透传命令行参数；启动失败写 `data/logs/launcher.log` 并弹窗，不误杀任何已有 OpenCode 进程。

### 3.5 目录布局

```
OpenCode-Portable/
├─ OpenCodeStart.exe            # 启动器
├─ OpenCode-Desktop.exe         # 官方 2.5.1 二进制（改名，内容未改）
├─ resources/                   # 官方资源；删除 app-update.yml
├─ data/
│  ├─ data/opencode/            # XDG_DATA_HOME：opencode.db、auth.json、log、repos、snapshot…
│  ├─ config/opencode/          # XDG_CONFIG_HOME：opencode.json、agents、skills、plugins、service.json(端口)
│  ├─ cache/opencode/           # XDG_CACHE_HOME
│  ├─ state/opencode/           # XDG_STATE_HOME（可能被官方代码删除，回退到 home）
│  ├─ desktop/                  # Electron userData（Chromium 缓存、Local Storage、设置）
│  ├─ session/                  # sessionData
│  ├─ documents/                # test-root 预留
│  ├─ home/                     # 便携 USERPROFILE/HOME
│  │  ├─ AppData/Roaming/       # 便携 APPDATA
│  │  ├─ AppData/Local/         # 便携 LOCALAPPDATA
│  │  └─ .local/state/opencode/ # 实际 service 注册（XDG_STATE_HOME 被删除后的回退）
│  └─ logs/launcher.log         # 启动器日志
├─ backup/
├─ tools/                       # migrate.py / backup_original.py / backup_portable.py / Update-Portable.ps1
├─ build.ps1                    # 从官方安装包重建整个便携目录
├─ README.md
└─ SHA256SUMS.txt
```

> 官方 test-root 固定子目录名，所以引擎数据在 `data/data/opencode`；这是官方钩子的直接结果，README 会明确映射表。

### 3.6 数据迁移

源（只读）：
- `~/.local/share/opencode/opencode.db`（含 WAL：用 SQLite backup API 生成一致副本，不直接拷 db+wal）
- `~/.local/share/opencode/auth.json`
- `~/.config/opencode/`（递归）
- 可选：`~/.cache/opencode`、`~/.local/share/opencode/{repos,snapshot,worktree,tool-output,shell}`（默认不搬，避免 20 GB）

目标：便携目录 `data/data/opencode`、`data/config/opencode`。迁移前先把原数据备份到 `backup/original-<timestamp>/`。禁止写源库。

### 3.7 测试策略（必须实际运行）

1. 启动官方 2.5.1 便携副本，确认窗口标题/截图、版本 2.5.1。
2. 数据落点：便携 `data` 下生成 db/auth/log/desktop；`~/.local/share/opencode`、`%APPDATA%\ai.opencode.desktop` 无新增（用进程 handle 检查 + 文件快照）。
3. 原版保护：记录原 exe/asar/config/DB 标识，测试后 `PRAGMA integrity_check`、会话数、配置 mtime 不变；原 DB 因当前会话自身写入导致的 size/mtime 变化单独说明。
4. 端口/service 隔离：便携 service 注册在 `data/home/.local/state/opencode`（官方代码删除 XDG_STATE_HOME 后的回退），端口必须 ≠ 28894；原版 28894 保持 2.4.2。
5. 迁移：复制后打开历史会话；新建会话；重启后仍在。
6. 路径：中文+空格目录、换盘符（F:\）、整目录复制；U 盘若无实体设备则标记“未验证”。
7. 环境：非管理员（当前用户已是非管理员）、最小 PATH（无 Node/Bun/npm）。
8. 注册表：`HKCU\Software\opencode*`、`HKCU\Software\Classes\opencode*`、Uninstall 项前后对比；说明 OS 自身 MUICache 噪声。
9. 插件/Skills：用测试 skill/agent 验证加载（日志/API）。

## 4. 任务拆分与派发

### T1 — 核心便携包 + 启动器 + 构建脚本（developer）
产出：
- `build/downloads/opencode-desktop-win-x64-v2.5.1.exe`（官方，SHA256 固定）
- `build/extract/`、`OpenCode-Portable/` 程序部分
- `PortableLauncher/` Go 源码 + 编译脚本
- `build.ps1`（下载→校验→7z 解包→复制→删 app-update.yml→编译启动器→生成目录/校验和）
- `README.md` 初版、`VERSIONS.md`
- 冒烟：启动、数据落点、版本 2.5.1、原版数据不被写（handle 检查）

### T2 — 迁移/备份/升级工具（developer，可与 T1 并行；依赖最终布局）
产出：
- `tools/migrate.py`（只读源 + sqlite backup + 校验源/目标会话数）
- `tools/backup_original.py`、`tools/backup_portable.py`
- `tools/Update-Portable.ps1`
- `docs/MIGRATION.md`、`docs/BACKUP.md`
- 在 T1 产物上执行迁移并验证历史会话

### T3 — 独立验收（reviewer，新会话）
- 先读 PLAN/README/源码，再亲自跑测试命令；不接受 developer 口头结论。
- 覆盖第 3.7 节；输出逐项证据（命令、退出码、路径、截图/日志摘录）。
- 明确区分：已实际验证 / 仅源码确认 / 未验证 / 限制。

### T4 — 修复循环
- 按 reviewer 失败清单派 developer 修复；再新开 reviewer 复验。

### T5 — 最终报告
- `FINAL_REPORT.md`：目标、产物、命令与结果、未完成项/风险、升级建议。

## 5. 假设与风险

- 用户已改为最新版 2.5.1；现装 2.4.2 与最初任务描述不一致，已记录。
- 7z 使用本机 `C:\Program Files\NVIDIA Corporation\NVIDIA App\7z.exe`（22.01），构建脚本会复制到 `build/tools` 并记录来源；重打包需要它。
- 官方 test-root 钩子可能在未来版本移除；本包固定 2.5.1，README 记录兜底补丁思路。
- U 盘实体测试取决于是否有可用设备；无设备则如实标记未验证。
- 多副本隔离：启动器必须校验“注册文件里的服务属于当前 root”（PID 路径/密码认证），不能只看端口是否监听；否则副本 B 会复用副本 A 的 28895 服务。已实测发现并修复（待复验）。
- 大会话：2.5.1 渲染器在打开/预览 3,000+ parts 的旧会话时可能长时间白屏（原 2.4.2 可开）。迁移保留全部数据；交付包把一个 1-part 会话的 `time_updated` 调到最前，使首次启动显示会话列表；大会话仍可从列表打开，但可能较慢。此为用户数据特性，不删不改内容。
- 原版 Desktop 正在运行并写入其自身 DB，隔离验证以进程 handle、便携日志路径、文件快照为主，不能把原 DB 的自然增长误判为便携版写入。

## 6. 需要交付的文件

1. `OpenCode-Portable/` 完整可运行目录
2. `PortableLauncher/` 源码 + 编译脚本
3. `build.ps1` + `build/tools`（7z）
4. `app.asar` 仅 14 字节协议注册补丁（见 3.3）；其余官方资源不改。补丁前后哈希与 diff 记录在 `patches/`/VERSIONS.md。
5. `tools/` 迁移、备份、升级脚本
6. `README.md`、`docs/MIGRATION.md`、`docs/BACKUP.md`
7. `SHA256SUMS.txt`
8. `TEST_REPORT.md`（reviewer 产出后由总控整理）
9. `FINAL_REPORT.md`
