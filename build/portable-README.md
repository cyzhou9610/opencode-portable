# OpenCode Desktop 2.5.1 Windows 绿色便携版

本目录是 **OpenCode Desktop 2.5.1**（官方 win-x64 安装包，2026-12-09）的绿色便携副本：
不安装、不需要管理员权限、不使用系统级环境变量，配置与会话数据默认全部保存在本目录内。

## 快速开始

双击 `OpenCodeStart.exe`。

`OpenCodeStart.exe` 是便携启动器（Go 编写，无控制台窗口）；真正的官方程序为
`OpenCode-Desktop.exe`（内容与官方安装包一致，仅改名）。

## 停止 / 移动 / 复制前

官方 Desktop 关闭窗口后可能仍在托盘/后台运行，`opencode-cli.exe` 会继续占用本目录。
移动或复制整个便携目录前，先在托盘退出；若仍有进程，运行：

```powershell
# 只列出匹配进程，不停止
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -WhatIf

# 先停止本目录 Desktop，再优雅停止服务并清理残留 CLI
powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1
```

脚本按可执行文件完整路径过滤，只处理本便携目录下的 `OpenCode-Desktop.exe` 和
`opencode-cli.exe`，不会按进程名全局杀进程，也不会碰已安装的原版。没有进程时输出
`already-stopped` 并 exit 0。`-PortableRoot` 可显式指定根目录。

也可以**双击本目录的 `Stop-OpenCode.bat`**（项目根目录则是项目根的
`Stop-OpenCode.bat`），等价于运行 `tools\Stop-Portable.ps1`；失败时会 pause，
成功直接关闭窗口。命令行运行时可透传参数，例如
`Stop-OpenCode.bat -WhatIf`。

## 目录结构

```
OpenCode-Portable/
├─ OpenCodeStart.exe            # 便携启动器（Go）
├─ OpenCode-Desktop.exe         # 官方 Electron 主程序（改名，内容未改）
├─ resources/                   # 官方资源（已删除 app-update.yml；app.asar 有 14 字节补丁）
├─ data/                        # 所有运行期数据（由官方 test-root 钩子创建）
│  ├─ data/opencode/            # XDG_DATA_HOME：opencode.db、auth.json、log、repos、snapshot…
│  ├─ config/opencode/          # XDG_CONFIG_HOME：opencode.json、agents、skills；service.json 由启动器预写端口
│  ├─ cache/opencode/           # XDG_CACHE_HOME
│  ├─ state/opencode/           # XDG_STATE_HOME（Windows 上官方会删除该变量，实际注册见 home）
│  ├─ home/                     # 便携 USERPROFILE/HOME；服务注册在 home/.local/state/opencode
│  ├─ desktop/                  # Electron userData（CLI 暂存、Chromium 缓存、设置、lockfile、opencode.settings）
│  ├─ session/                  # Electron sessionData
│  ├─ documents/                # test-root 预留目录
│  └─ logs/launcher.log         # 启动器日志
├─ backup/                      # 备份目录（由备份工具使用）
├─ tools/                       # 迁移/备份/升级脚本（已包含）
├─ SHA256SUMS.txt               # 目录内文件校验和（不含 data/ 运行期数据）
└─ README.md
```

## 便携化原理

启动器只对子进程设置以下环境变量，不修改父进程和系统环境：

| 变量 | 值 |
| --- | --- |
| `OPENCODE_DESKTOP_TEST_ROOT` | `<本目录>\data` |
| `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION` | `1` |
| `USERPROFILE` | `<本目录>\data\home` |
| `HOME` | `<本目录>\data\home` |
| `APPDATA` | `<本目录>\data\home\AppData\Roaming` |
| `LOCALAPPDATA` | `<本目录>\data\home\AppData\Local` |

`OPENCODE_DESKTOP_TEST_ROOT` 是 2.5.1 官方自带的数据重定向钩子：官方主程序会创建
`data/data/opencode`、`data/config/opencode`、`data/cache/opencode`、`data/state/opencode`、
`data/desktop`、`data/session`、`data/documents`，并设置 `XDG_DATA_HOME/CONFIG_HOME/CACHE_HOME/STATE_HOME`、
Electron `userData`（`data/desktop`）与 `sessionData`（`data/session`），因此这些运行期数据都在本目录内。

必须同时覆盖 `USERPROFILE/HOME/APPDATA/LOCALAPPDATA` 并预建对应目录：Windows 上
`preferApplicationEnvironment` 会删除 `XDG_STATE_HOME`，服务注册会回退到
`%USERPROFILE%\.local\state\opencode`；若不重定向，便携副本会写入真实用户目录并可能找到
/替换已安装版本的 28894 服务。启动器还会在 `data/config/opencode/service.json` 写入一个
28895–28995 之间的空闲端口（只含 `{"port":...}`，不复用原版密码/remote 字段），避免与原版
28894 冲突。复用已有服务时必须同时通过：PID 仍存活且可执行文件路径属于当前副本、
`/api/info` 使用注册密码返回 200 且 `version`/`pid` 匹配；否则启动器选择新端口，并把不可信/
陈旧的 `data/home/.local/state/opencode/service.json` 重命名为 `service.json.stale-<时间>`，
确保 app 不会连到另一个副本的服务。若 `data/desktop/lockfile` 存在且当前副本有存活的
Desktop/CLI 进程，启动器不修改端口，直接启动；陈旧 lockfile 会被忽略。

`resources/app-update.yml` 已删除。官方 updater 只有在 `app-update.yml` 存在时才启用，
因此本副本不会自动更新、不会触发官方更新器。

首次启动时，如果 `data/desktop/opencode.settings` 不存在，启动器会预先写入
`{"firstLaunchOnboardingComplete": true}`，让官方 Desktop 直接进入主界面，跳过首次
onboarding 的白屏/引导页。已有设置文件不会被覆盖。

## app.asar 协议注册补丁（唯一官方资源修改）

官方 2.5.1 打包版的协议注册条件是
`(L.isPackaged||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==\`1\`)`，
打包版 `app.isPackaged` 恒为 true，因此环境变量原本无效。build.ps1 在复制官方
`resources/app.asar` 后，对 `out/main/desktop-*.js` 做一次**等长 14 字节**替换：

```
L.isPackaged||   ->   false&&false||
```

替换后条件变为 `(false&&false)||(env!=="1")`，打包版也尊重该环境变量。文件大小、asar 头部和
所有偏移均不变（256,552,764 字节）；`app.asar.unpacked` 原生模块不受影响。补丁前后 SHA256：

| 版本 | SHA256 |
| --- | --- |
| 官方 app.asar | `AFD79A2F8B28A2BA960F0A9BA06B93AE4D96E56AFD4B14D144A87E98A844AC56` |
| 便携 app.asar（补丁后） | `1564644DD5EF1EEA49D1676FA8B04DBE53663234C7F69AF3638B216504EB18E8` |

build.ps1 会校验该表达式唯一匹配；找不到或多于一处时构建失败。重新运行 build.ps1 会从官方
安装包重新解包并重新打补丁，因此补丁是幂等的。

## 升级程序（保留 data）

**最简单：双击便携包根目录的 `Update-OpenCode.bat`**。它会先调用
`tools\Stop-Portable.ps1`（best effort），再调用 `tools\Update-Portable.ps1`；
结束时会 pause 显示版本/错误，退出码透传。成功和失败都会停住，方便查看结果。

也可以命令行运行（默认 root = `tools` 的父目录，即本目录）：

```powershell
powershell -ExecutionPolicy Bypass -File tools\Update-Portable.ps1
```

从项目根目录运行（脚本在项目根 `tools` 时，默认自动找 `OpenCode-Portable`）：

```powershell
powershell -ExecutionPolicy Bypass -File OpenCode-Portable\tools\Update-Portable.ps1
```

- 双击 bat 支持透传参数（命令行）：`Update-OpenCode.bat -Version 2.5.1 -Force`。
- `-PortableRoot` 可显式指定；`-Version` 默认 2.5.1；`-Force` 用于同版本重装。
- 升级前先备份 data：`python tools\backup_portable.py --verify --keep 5`
- 脚本会先备份当前程序文件，替换程序文件后**自动调用 `tools\patch-asar.js`** 对新
  `app.asar` 打 14 字节补丁，检查大小不变且 `--check` 为 `PATCHED`，再删除
  `app-update.yml`、重建 `SHA256SUMS.txt`。补丁失败或没有 Node.js 会回滚到升级前程序备份。
- 升级需要 Node.js（仅升级时）和 7-Zip；运行时不需要 Node。
- 检测到本便携目录有进程运行时会拒绝升级，不会杀进程；`Update-OpenCode.bat` 会先尝试
  用 `Stop-Portable.ps1` 安全停止。

## 已知限制与风险

1. **协议注册（已修复）**：2.5.1 打包版原条件在 packaged 时恒为 true。build.ps1 已对
   便携 `resources/app.asar` 做 14 字节等长补丁（`L.isPackaged||` → `false&&false||`），
   实测启动后 `HKCU\Software\Classes\opencode` 保持不变。升级时
   `tools\Update-Portable.ps1` 会自动重新应用并校验该补丁；不要手工拷贝新版 asar。
2. 数据路径由官方钩子固定为 `data/data/opencode` 等，详见上表；不要把数据直接放到 `data/opencode`。
3. 便携目录移动/复制后，历史数据随目录一起移动；不要只复制程序文件而遗漏 `data/`。
4. 官方 2.5.1 包未包含 `resources/icons/icon.ico`，启动时 stderr 会有
   `Failed to load image from path ...\resources\icons\icon.ico` 警告，不影响运行。
5. 若系统禁止运行未签名程序，需自行放行；官方 `OpenCode-Desktop.exe` 的数字签名不受改名影响。
6. 迁移过来的全局配置里如果有 `mcp.servers.browse`，它的 command 可能是原机器的绝对路径（例如 `C:\Users\cyzhou\.local\bin\browse.exe`）。换机器后若该文件不存在，browse MCP 会启动失败，但不影响 Desktop、模型、会话和 Skills；可在 `data/config/opencode/opencode.json` 里改成本机路径或删除该 MCP 项。

## 校验与重建

- 目录内文件 SHA256 见 `SHA256SUMS.txt`（相对路径，不含 `data/` 运行期数据）。
- 完整重建：在项目根目录运行 `build.ps1`。脚本会校验/下载官方安装包、7z 解包、
  验证 `app.asar` 版本与 `OPENCODE_DESKTOP_TEST_ROOT`、复制程序文件、删除
  `app-update.yml`、对便携 `app.asar` 打 14 字节协议注册补丁、编译启动器、生成校验和。
  `data/` 不会被删除。
- 版本、安装包 URL/SHA256、构建工具版本见项目根目录 `VERSIONS.md`。

## 关闭

正常关闭窗口即可。启动器不常驻，不会拦截或结束其他 OpenCode 进程。
若关闭窗口后仍在托盘/后台运行，先托盘退出，或双击 `Stop-OpenCode.bat`
（等价于 `tools\Stop-Portable.ps1`）；移动/复制目录前建议先执行一次。
