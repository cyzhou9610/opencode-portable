# OpenCode Desktop 2.5.1 便携版 — 验收测试计划

对应任务书第九节。所有“通过”必须有实际命令、退出码、输出/文件/截图证据。  
测试对象：`D:\code\opencode-portable\OpenCode-Portable\`  
测试记录：`TEST_REPORT.md`（reviewer 填写，总控复核）

## 0. 前置记录

- 原版安装：`C:\Users\cyzhou\AppData\Local\Programs\ai.opencode.desktop`（实测 2.4.2，非最初任务书所写 2.4.6；用户 2026-12-13 改为最新版 2.5.1）
- 原版数据：`~\.local\share\opencode`（opencode.db ≈ 985 MB，483 sessions / 67,325 messages / 132,428 parts）
- 原版配置：`~\.config\opencode`
- 原版 userData：`%APPDATA%\ai.opencode.desktop`
- 原版正在运行（多个 `OpenCode.exe` + `opencode-cli.exe`），测试期间禁止关闭/杀原版进程。

## 1. 构建与版本

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 版本 2.5.1 | 解析 `resources\app.asar` 的 `package.json`；读 `resources\opencode-cli.version` | 两处均为 `2.5.1` |
| 官方资源 | 对比官方 2.5.1 安装包/asar 与产物 asar | 仅 14 字节协议注册补丁，其余字节一致；补丁前后 SHA256 记录；`app-update.yml` 不存在 |
| 启动器 | `Get-Item OpenCodeStart.exe`；`Get-AuthenticodeSignature` 官方 exe | 启动器存在；官方 `OpenCode-Desktop.exe` 签名仍有效（若原签名存在） |
| 构建脚本 | 在副本目录重跑 `build.ps1`（不覆盖 data） | 退出码 0；产物 hash 与交付一致；data 未被删 |

## 2. 环境测试

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 普通用户 | PowerShell 检查 `IsInRole(Administrator)` | False，且能启动 |
| 无 Node/Bun/npm | 启动前把 `PATH` 设为仅 `%SystemRoot%\System32;%SystemRoot%`，再启动便携版 | UI 正常出现，服务启动 |
| 无系统环境变量修改 | 记录 HKCU\Environment 与 HKLM System Environment 的相关值 | 启动前后不变 |
| 无注册表写入 | `reg query HKCU\Software\Classes\opencode`、`HKCU\Software\ai.opencode.desktop`、`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall /f opencode`、`HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths` | 启动前后不存在/无新增；说明 Windows MUICache 等 OS 噪声 |
| 管理员权限 | 启动器 Manifest/运行 | 不请求提权 |

## 3. 路径测试

每项都启动、等待 15–30 秒、检查 `data\data\opencode` 与 `data\desktop` 生成、截图、关闭（只关闭该副本进程）。

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 当前目录/普通路径 | 双击/Start-Process `OpenCode-Portable\OpenCodeStart.exe` | 正常 |
| 中文+空格 | 复制到 `...\test-portable\中文 目录 测试\OpenCode 便携\` | 正常，数据生成在该目录 |
| 更换文件夹 | 复制到另一路径再启动 | 使用新位置数据，历史仍在（复制时带 data） |
| 更换盘符 | 复制到 `F:\opencode-portable-test\` 再启动 | 正常 |
| U 盘 | `Get-Volume`/`Get-Disk` 找 Removable | 有则实测；无则标记“未验证（无设备）” |

## 4. Desktop 功能

通过 UI + 便携服务 API（`<root>\data\home\.local\state\opencode\service.json` 提供 port/password；Basic auth `opencode:<password>`）。

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 官方 UI | 截图便携窗口 | 与官方 Desktop UI 一致，标题 OpenCode |
| 模型/Provider | `GET /api/provider`、`GET /api/model` | 返回迁移后的 provider/model（至少 opencode-go 存在） |
| API Key | 迁移 auth.json 后 `GET /api/config` / provider 认证状态 | 不再要求登录；provider 可用 |
| 历史会话 | `GET /api/session?limit=...`；UI 打开一个旧会话 | 能看到迁移前会话（483 条量级） |
| 新建会话 | `POST /api/session` | 200 且返回 session id |
| Agent 正常 | `GET /api/agent`；`POST /api/session/{id}/agent` 切 build/plan；发一条极短 prompt | 200/204；prompt 返回并产生回复（或至少无 5xx） |
| 消息回复 | `POST /api/session/{id}/prompt` + `POST /api/experimental/session/{id}/wait` / `GET .../message` | 有 assistant 回复 |
| 插件 | `GET /api/plugin`；检查 `data\config\opencode\plugins` | 已安装插件列出/加载无错误 |
| Skills | `GET /api/skill`；放置测试 skill 后重启 | 测试 skill 出现 |
| 文件操作 | 会话中让 agent 创建/读取 `test-data\portable-file-test.txt`（或 shell 工具） | 文件在便携工作目录创建/读取 |
| 重启持久化 | 关闭便携版，重新启动 | 新会话仍在；设置/历史仍在 |

## 5. 数据隔离

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 便携数据落点 | 检查 `<root>\data\data\opencode\{opencode.db,auth.json,log}`、`<root>\data\desktop`、`<root>\data\home\.local\state\opencode` | 全部存在 |
| 原版 DB 不被打开 | `handle64.exe -accepteula -p <便携所有相关 PID> -nobanner`，过滤 `\.local\share\opencode`、`\.config\opencode`、`AppData\Roaming\ai.opencode.desktop` | 无匹配 handle；便携进程只打开便携路径 |
| 原版目录不新增 | 启动前/后对原版三个目录做文件清单（相对路径+size+mtime）快照 | 无便携进程新增文件；原版自身写入单独标注 |
| 便携服务独立 | 读 `<root>\data\home\.local\state\opencode\service.json`（XDG_STATE_HOME 被官方删除后的回退），与原版 28894 对比 | 端口不同、密码不同、注册文件在便携目录 |
| 多副本隔离 | 两个独立副本 A/B 同时启动 | B 不得复用 A 的端口/服务；B 的注册 PID/DB 必须指向 B |
| Electron userData | 便携日志中 `userData` 字段 | 指向 `<root>\data\desktop` |

## 6. 原版保护

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 程序文件 | 启动前后 SHA256：原版 `OpenCode.exe`、`resources\app.asar`、`resources\opencode-cli.exe` | 完全一致 |
| 配置 | `~\.config\opencode` 文件清单+SHA256 | 无变化 |
| DB 完整性 | 只读 `PRAGMA integrity_check`；session/message/part 计数 | integrity_check=ok；计数不小于测试前（原版自身会新增，允许增加） |
| 历史会话 | 原版 UI/API 仍能列出 483 条量级 | 正常 |
| 原版启动 | 不重启当前正在运行的原版；仅验证其进程/端口仍健康 | 原版 28894 仍可访问 |

## 7. 迁移

| 用例 | 方法 | 通过标准 |
| --- | --- | --- |
| 迁移前备份 | `tools\backup_original.py` 或 migrate 自动备份 | `backup\original-<ts>\` 有 DB+auth+config |
| DB 一致性 | `tools\migrate.py` 输出 JSON；目标 `PRAGMA integrity_check` | ok；sessions/messages/parts 计数与源一致（允许迁移期间源新增） |
| 历史可打开 | 便携 API 查询旧 session id；UI 打开 | 200，消息存在 |
| 新会话可建 | 迁移后新建 | 200 |
| 重启仍在 | 关闭/重启便携版 | 历史+新会话都在 |
| 不写源 | 迁移前后源 DB/配置 SHA256/文件标识 | 不变（只读） |

## 8. 限制记录

- 现装 Desktop 实测 2.4.2，与最初任务书“2.4.6”不一致；用户后改为最新版，构建目标为 2.5.1。
- 若 `OPENCODE_DESKTOP_TEST_ROOT` 在 2.5.1 打包版实测不生效 → 方案失败，停止并报告（不得把源码确认当实测）。
- 无实体 U 盘 → “U 盘运行”标未验证。
- 原版 Desktop 正在运行并写自己的 DB，原版 DB 的 size/mtime 增长不能归因于便携版；以 handle/日志/快照为隔离证据。
- 迁移默认不搬 20 GB repos/snapshot，只搬 DB/auth/config；需要完整快照时用 `--with-repos`，测试报告注明。

## 9. 证据清单（reviewer 必须附上）

- 命令 + 退出码 + 关键输出（不要只写“已通过”）
- `Get-FileHash` 结果
- 便携服务 JSON 摘要（port、密码已脱敏）
- `handle64` 过滤输出
- 截图/窗口标题
- `TEST_REPORT.md` 分四类：已实际验证 / 仅源码确认 / 尚未验证 / 存在限制
