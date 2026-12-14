# OpenCode Desktop Portable (Windows x64)

把 **OpenCode Desktop 2.5.1** 官方 Windows 版做成绿色便携目录：程序、配置、会话数据库、缓存、插件、Skills 全部放在同一个文件夹内。复制整个文件夹即可换机器/换盘运行，不需要安装、不需要管理员权限、不写系统级注册表；运行时不需要 Node/Bun/npm（升级脚本需要 Node.js，见“备份与升级”）。

> 状态：2.5.1 已构建并完成本机冒烟/迁移/路径/隔离测试；最终独立验收与 git push 见 `FINAL_REPORT.md`。

## 快速使用

双击：

```text
OpenCode-Portable\OpenCodeStart.exe
```

- `OpenCodeStart.exe` 是便携启动器（Go，windowsgui，无控制台）。
- `OpenCode-Desktop.exe` 是官方 2.5.1 主程序（仅改名，二进制内容未改）。
- 数据在 `OpenCode-Portable\data\`，不要单独移动 `data` 或只复制程序文件。
- 移动/复制文件夹前，先在托盘退出 OpenCode；若仍有后台进程，双击
  `OpenCode-Portable\Stop-OpenCode.bat`（或运行
  `OpenCode-Portable\tools\Stop-Portable.ps1`）。它只停止该目录下的
  `OpenCode-Desktop.exe`/`opencode-cli.exe`，不影响已安装的原版。`-WhatIf` 只列出
  不停止。
- 退出后如果后台还有 `opencode-cli.exe`，先结束该便携目录下的进程再移动/复制文件夹。

## 目录结构

```text
OpenCode-Portable/
├─ OpenCodeStart.exe            # 便携启动器
├─ OpenCode-Desktop.exe         # 官方 2.5.1 主程序（改名）
├─ resources/                   # 官方资源；app-update.yml 已删除；app.asar 仅 14 字节补丁
├─ data/
│  ├─ data/opencode/            # opencode.db、附件、日志、repos/snapshot 等
│  ├─ config/opencode/          # opencode.json、agents、skills、plugins、service.json
│  ├─ desktop/                  # Electron userData
│  ├─ session/                  # Electron sessionData
│  ├─ home/                     # 便携 USERPROFILE/HOME；service 注册在 home/.local/state/opencode
│  ├─ cache/ state/ documents/
│  └─ logs/launcher.log
├─ tools/                       # 迁移/备份/升级脚本
├─ docs/                        # 迁移、备份说明
├─ backup/                      # 备份输出目录
├─ README.md
├─ VERSIONS.md
└─ SHA256SUMS.txt               # 程序文件校验和（不含 data/）
```

## 便携化原理（最小修改）

1. 官方 Desktop 自带 `OPENCODE_DESKTOP_TEST_ROOT` 钩子：启动时把 `XDG_DATA_HOME/XDG_CONFIG_HOME/XDG_CACHE_HOME/XDG_STATE_HOME`、Electron `userData`/`sessionData` 重定向到便携目录。
2. 启动器只对子进程设置环境变量，并重定向 `USERPROFILE/HOME/APPDATA/LOCALAPPDATA`：
   - Windows 上官方代码会删除 `XDG_STATE_HOME`，服务注册会回退到 `%USERPROFILE%\.local\state`；不重定向会写到真实用户目录，甚至发现/替换已安装版的服务。
3. 启动器在 `data/config/opencode/service.json` 预写一个 28895–28995 的空闲端口，避免与原版默认 28894 冲突；多副本场景下会校验注册服务的 PID/密码，确认属于当前目录才复用。
4. 官方 `app.asar` 只做一处 **14 字节等长补丁**：把 `L.isPackaged||` 改成 `false&&false||`，让打包版也遵守 `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1`，不写 `HKCU\Software\Classes\opencode`。文件大小/偏移不变。
5. 删除 `resources/app-update.yml`：按官方逻辑禁用自动更新，升级由 `tools\Update-Portable.ps1` 手动完成。

## 重建

前置：Windows、Go 1.20+、Node.js、7-Zip（脚本会优先使用 `build\tools\7z.exe`，否则使用本机 7z）。

```powershell
.\build.ps1
```

脚本会：校验/下载官方 2.5.1 安装包（SHA256 `439BABEE...CE45`）→ 7z 解包 → 验证版本与 TEST_ROOT 钩子 → 复制官方文件 → 删 `app-update.yml` → 应用 14 字节 asar 补丁 → 编译启动器 → 生成 data 骨架、`VERSIONS.md`、`SHA256SUMS.txt`。`data/` 不会被删除。

官方安装包来源：<https://opencode.ai/files/bin/2.5.1/opencode-desktop-win-x64.exe>  
源码 tag：`anomalyco/opencode` `v2.5.1`（commit `d98c6c183c72d0f9aa66108721b2a27c04936df2`）。

## 迁移原版数据

原版数据只读，迁移到独立副本：

```powershell
python tools\migrate.py --portable-root .\OpenCode-Portable --source-home $env:USERPROFILE --with-attachments
```

- 默认复制 DB、config；`--with-attachments` 额外复制 snapshot/tool-output/shell/repos（约 113MB），不复制 19.5GB worktree。
- 迁移前自动把原数据备份到 `OpenCode-Portable\backup\original-<时间>/`。
- 排除原版 `service.json`/`service-*.json`，避免复用原版密码/OpenTunnel 路由。
- 数据库用 SQLite 只读 URI + Backup API 生成一致副本，不写源库。

## 备份与升级

`backup_portable.py` 用于备份便携 data；`Update-Portable.ps1` 用于升级程序（保留 data）。
升级最简单的方式是双击 `OpenCode-Portable\Update-OpenCode.bat`：它先安全停止便携进程，
再运行 Update-Portable，成功/失败都会 pause 显示结果。升级需要 Node.js 和 7-Zip
（仅升级时）；失败会自动回滚到升级前程序备份。升级前建议先备份 data。

```powershell
# 移动/复制整个便携目录前：先托盘退出；仍有进程则运行停止工具
# 也可直接双击 OpenCode-Portable\Stop-OpenCode.bat（等价）
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Stop-Portable.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Stop-Portable.ps1

# 备份便携数据（建议升级前先做）
python tools\backup_portable.py --verify --keep 5

# 双击 OpenCode-Portable\Update-OpenCode.bat，或命令行（可透传 -Version/-Force 等）
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Update-Portable.ps1

# 项目根 tools（本仓库布局）也可无参数运行，会自动找 .\OpenCode-Portable
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1

# 或先进入便携包根目录，再运行 tools 里的脚本（默认 root = tools 的父目录）
cd OpenCode-Portable
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1
```

`-PortableRoot` 可显式指定根目录；`-Version` 默认 2.5.1；`-Force` 用于同版本重装。
默认解析规则：脚本在 `<root>\tools` 时 root 为该 tools 的父目录；脚本在项目根
`tools` 时自动使用 `OpenCode-Portable` 子目录。找不到会明确报错并提示用
`-PortableRoot`。

升级脚本会先备份当前程序、替换程序文件、保留 data、删除 app-update.yml、对新
`app.asar` 应用 14 字节协议注册补丁（`--check` 必须为 `PATCHED`，大小不变）、重建
SHA256SUMS；检测到便携目录进程在运行会拒绝升级。升级需要 Node.js（仅用于
`tools\patch-asar.js`）和 7-Zip；没有 Node.js 会失败并自动回滚。运行时不需要 Node。

## 已知限制

- 仅构建 **Windows x64**；ARM64 需另建 arm64 包。
- 数据库里的项目路径是绝对路径；换机器后旧会话可打开，但旧项目目录不存在时文件操作会失败。
- 2.5.1 渲染器在打开/预览 3,000+ parts 的旧大会话时可能长时间白屏（原 2.4.2 可开）。迁移保留全部数据；交付包把一个小会话排到最前，首次启动显示会话列表。大会话仍可从列表打开，但可能较慢。
- 无实体 U 盘，U 盘运行未实测；已在 D:/F: 不同盘符 + 中文/空格路径实测。
- 官方 `OPENCODE_DESKTOP_TEST_ROOT` 是测试钩子，未来版本可能移除；升级时 `build.ps1` 会因 asar 唯一匹配失败而中止，需要更新补丁。
- 必须通过 `OpenCodeStart.exe` 启动；直接运行 `OpenCode-Desktop.exe` 不会设置便携环境。
- 迁移的全局配置里 `mcp.servers.browse` 可能指向原机器绝对路径；换机器后如无该 exe，browse MCP 会失败，但不影响 Desktop/模型/会话/Skills。

## 自动制作（Windows，无需 Node/Go）

`maker\` 是独立的小工具包，只依赖 PowerShell、随包 7-Zip 和预编译启动器。

1. 双击 **`maker\init.bat`**（`Make-Portable.bat` 是兼容别名）。无参数时自动从官方 CDN
   下载 `opencode-desktop-win-x64.exe`（默认 2.5.1）到 `maker\downloads\`，校验官方
   SHA256，然后解包、打 14 字节 asar 补丁、组装为 `maker\OpenCode-Portable\`。
2. 也可指定本地安装包/输出目录：
   ```bat
   maker\init.bat -Installer D:\downloads\opencode-desktop-win-x64-v2.5.1.exe -OutputDir D:\OpenCode-Portable
   ```
3. 迁移现有便携数据（复制 `data\config` + `data\data`，保留会话/配置）：
   ```bat
   maker\init.bat -DataFrom D:\old\OpenCode-Portable -OutputDir D:\OpenCode-Portable-new -NoLaunch
   ```
4. 产物双击 **`OpenCodeStart.exe`** 启动；`Stop-OpenCode.bat` 安全停止；
   `Update-OpenCode.bat` 升级程序文件。
5. 分发包：`dist\OpenCodePortableMaker.zip`（含 `init.bat`、`Make-Portable.bat`、
   `Make-Portable.ps1`、`payload\`、`tools\`，约 8 MB）。

## 许可

官方 OpenCode Desktop 资源遵循其仓库 MIT 许可；启动器为本项目独立 Go 实现（参考了 MIT 许可的 PortableLauncher 思路，未复制其代码）。
