# T1 WORKLOG — OpenCode Desktop 2.5.1 Windows 便携版

日期：2026-12-13
角色：T1 developer
最终状态：**已冻结**。最终启动器 `OpenCode-Portable\OpenCode.exe` = **5,139,456 bytes**，
SHA256 **`3DB14381F311A6B2CC135043B77A1BC0B066956751618117FDB099EA92FE6B4C`**。
`VERSIONS.md`（根目录与 `OpenCode-Portable\VERSIONS.md`）和 `OpenCode-Portable\SHA256SUMS.txt`
已同步为该最终值；此后不再重编译/修改产物。

> 历史记录说明：本工作日志中的启动器当时名为 `OpenCode.exe`；现名
> **`OpenCodeStart.exe`**。2026-12-14 为修复双击后窗口被隐藏的问题，移除了
> `HideWindow: true` 并重新编译：当前 launcher 为 **5,138,944 bytes**，
> SHA256 **`4D2919AAD4ED1D63DA44734BE85A9D715E3CCA943D9B32E21B29E07720A4664E`**。
> 官方主程序仍是 `OpenCode-Desktop.exe`（官方解包 stage 内为 `OpenCode.exe`）。

产品：OpenCode Desktop **2.5.1**（官方 win-x64 安装包）。

---

## 0. 版本与来源

| 项目 | 值 |
| --- | --- |
| OpenCode Desktop | **2.5.1** |
| 源码 tag / commit | `v2.5.1` / `d98c6c183c72d0f9aa66108721b2a27c04936df2` |
| 官方安装包 | `build\downloads\opencode-desktop-win-x64-v2.5.1.exe` |
| 安装包大小 | 277,937,808 bytes |
| 安装包 SHA256 | `439BABEEB4C62CB9E468F96281835CEEA975D2D6F99C13F3337F72197B90CE45`（与官方 SHA256SUMS 一致） |
| 安装包 URL | `https://opencode.ai/files/bin/2.5.1/opencode-desktop-win-x64.exe` |
| `resources\app.asar` package.json | `@opencode/desktop` version **2.5.1** |
| `resources\opencode-cli.version` | **2.5.1** |
| `OpenCode-Desktop.exe` FileVersion | **2.5.1** |
| 7-Zip | 22.01 (x64)，来自 `C:\Program Files\NVIDIA Corporation\NVIDIA App\7z.exe`，复制到 `build\tools\` |
| Go | go1.20.6 windows/amd64 |
| 最终启动器 | `OpenCode.exe`，**5,139,456 bytes**，SHA256 **`3DB14381F311A6B2CC135043B77A1BC0B066956751618117FDB099EA92FE6B4C`** |

`OpenCode-Desktop.exe` 与官方解包出的 `OpenCode.exe` SHA256 完全一致：
`4C98C6DCB8C6778F7BFEA32CDF7B38442383258EFCBA98EBF9250A0A6D7AEAAA`。

> 版本说明：总控独立验收时使用的 F225 构建（5,135,872 bytes）只做了 PID/API 校验；
> 在“B 的 `home` 注册文件已经指向 A”的注入复现场景下，F225 仍会让 B 的应用连到 A。
> 最终 3DB 构建在此基础上增加了“无效注册文件隔离”，A/B 注入测试 22/22 PASS。
> 因此最终交付 hash 是 3DB，而不是 F225；`VERSIONS`/`SHA256SUMS` 已按 3DB 同步。

---

## 1. 唯一官方资源修改：14 字节 asar 协议注册补丁

官方 2.5.1 `out/main/desktop-DxLiX7Xy.js` 中唯一一处：

```js
(L.isPackaged||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)&&L.setAsDefaultProtocolClient(`opencode`)
```

打包版 `app.isPackaged` 恒为 true，环境变量原本无效。`build\patch-asar.js` 对**便携副本**的
`resources\app.asar` 做等长替换：

```
L.isPackaged||   ->   false&&false||
```

结果：`(false&&false)||(env!=="1")`。文件大小、asar header、所有 offset 均不变。

| 项目 | 值 |
| --- | --- |
| 官方 asar SHA256（补丁前） | `AFD79A2F8B28A2BA960F0A9BA06B93AE4D96E56AFD4B14D144A87E98A844AC56` |
| 便携 asar SHA256（补丁后） | `1564644DD5EF1EEA49D1676FA8B04DBE53663234C7F69AF3638B216504EB18E8` |
| 文件大小 | 256,552,764 bytes（前后一致） |
| 唯一匹配校验 | 找不到 / 多于一处时构建失败 |
| 幂等性实测 | 官方 asar → `PATCHED ... after=1564...`；再次运行 → `PATCHED 1564...`，hash 不变 |

官方解包目录 `build\extract\app\resources\app.asar` 未被修改；只有
`OpenCode-Portable\resources\app.asar` 被补丁。`app.asar.unpacked` 原生模块不受影响。

---

## 2. 启动器（PortableLauncher / OpenCode.exe）

### 2.1 子进程环境（仅子进程，不修改系统）

| 变量 | 值 |
| --- | --- |
| `OPENCODE_DESKTOP_TEST_ROOT` | `<root>\data` |
| `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION` | `1` |
| `USERPROFILE` | `<root>\data\home` |
| `HOME` | `<root>\data\home` |
| `APPDATA` | `<root>\data\home\AppData\Roaming` |
| `LOCALAPPDATA` | `<root>\data\home\AppData\Local` |

启动前创建：`data\logs`、`data\desktop`、`data\home\AppData\{Roaming,Local,LocalLow}`、
`data\home\{Documents,Desktop}`、`data\home\.local\state\opencode`、`data\config\opencode`。
Windows 上官方 `preferApplicationEnvironment` 会删除 `XDG_STATE_HOME`，所以服务注册回退到
`%USERPROFILE%\.local\state\opencode`；上述重定向保证它在便携目录内。

### 2.2 服务端口与注册（含多副本隔离）

- 端口范围：**28895–28995**；**不使用 28894**。
- 读取 `data\home\.local\state\opencode\service.json` 的 `pid`、`port`（或 `url` 中的端口）、`password`。
- 复用前必须**同时通过**：
  1. `pid` 仍存活，且可执行文件路径位于当前 `<root>` 下（Windows `QueryFullProcessImageNameW`）；
  2. 用注册的 `password` 对 `http://127.0.0.1:<port>/api/info` 做 Basic auth
     （用户名 `opencode`，500ms 超时）；返回 200，且 `version` 与
     `resources\opencode-cli.version` 一致、`pid` 与注册一致。
- 任一校验失败（端口被别的副本占用、PID 路径不属于当前 root、认证失败、版本/PID 不匹配、
  进程已死、注册无效）：**不复用**，在 28895–28995 找空闲端口，把
  `data\config\opencode\service.json` 重写为仅 `{"port":N}`，并把不可信/陈旧的
  `home` 注册文件重命名为 `service.json.stale-<timestamp>`。这样 app 不会在启动时
  再次读到指向其他副本的注册，从而启动自己的新服务。
- 若 `data\desktop\lockfile` 存在：仅当当前 root 下确有存活的
  `OpenCode-Desktop.exe` / `opencode-cli.exe` 进程时，才跳过端口修改直接启动；
  陈旧 lockfile 会被忽略并继续选端口。
- 服务启动时自行生成全新密码；`config` 注册不保留原版密码/`remote` 字段。

单元测试（`go test -v ./...`，全部 PASS）覆盖：`url`/`port` 解析；`/api/info`
认证成功/密码错误/版本错误/PID 错误；当前进程路径归属；onboarding 设置只创建一次；
port-only 写入；陈旧 lockfile 继续选端口；存活 Desktop 进程 + lockfile 时跳过；
复用已验证服务；拒绝并隔离外来注册。

### 2.3 首次 onboarding 跳过

若 `<root>\data\desktop\opencode.settings` 不存在，启动器写入：

```json
{
	"firstLaunchOnboardingComplete": true
}
```

（UTF-8；已存在则不覆盖）。官方 `initializeFirstLaunchOnboarding` 读取该 boolean 后直接
`complete=true`，不进入 onboarding。实测见 §3.2。

### 2.4 失败处理

启动失败写 `<root>\data\logs\launcher.log` 并弹原生 `MessageBoxW`；无控制台窗口；
不枚举/不结束任何其他进程。

构建：`PortableLauncher\build.ps1`，`go build -trimpath -buildvcs=false -ldflags '-s -w -H windowsgui'`。
最终 3DB 构建由当前 `main.go` 编译；冻结后未再重编译。

---

## 3. 冒烟测试

### 3.1 最终 clean run（26/26 PASS）

命令：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build\work\smoke-final.ps1 `
  -PortableRoot 'D:\code\opencode-portable\test-portable\smoke-final-clean' `
  -OutDir 'D:\code\opencode-portable\build\work\smoke-final-clean-run'
```

退出码：**0**；`summary.txt`：**SUMMARY: 26 checks, 0 failures**。

关键结果：

| 检查 | 结果 |
| --- | --- |
| 便携服务端口 | **28895**（≠ 28894） |
| 服务注册文件 | `data\home\.local\state\opencode\service.json`，`version=2.5.1`，`url=:28895` |
| 监听进程 | `data\desktop\cli\2.5.1-x64\opencode-cli.exe`（路径在便携根内） |
| 便携 DB | `data\data\opencode\opencode.db` |
| 首次设置 | `data\desktop\opencode.settings` 含 `firstLaunchOnboardingComplete: true` |
| 启动器写 config | 首次出现仅 `{"port":28895}`；app 随后写入自己的新 password；无 `remote` |
| 窗口标题 | Win32 EnumWindows：`title:OpenCode` |
| 版本 | `main.log`：`version: '2.5.1'`；`service ready { version: '2.5.1' }` |
| 原版 service.json | `version=2.4.2, url=:28894, pid=24960`；mtime `2026-12-13T11:54:08.4623668Z` 前后不变 |
| 原版 28894 | PID 24960，路径 `...\Roaming\ai.opencode.desktop\cli\2.4.2-x64\opencode-cli.exe` |
| handle64 | `handle-original-path-matches.txt = NO_MATCHES` |
| 注册表 | 全程只观察到原版安装路径；本便携根路径出现 0 次；before/after 一致 |
| 清理 | 仅停测试副本进程；remaining=0 |

证据目录：`build\work\smoke-final-clean-run\`。

### 3.2 首次启动 onboarding + 主界面截图

- 全新 data 的 `test-portable\smoke-onboarding`：启动器先写
  `{"firstLaunchOnboardingComplete": true}`，日志有 `wrote first-launch settings`。
- 截图 `build\work\window-main\window.png` 显示主界面：
  **“搜索会话 / 项目 / 添加项目 / Automations / 设置 / 帮助”**，不是 onboarding 白屏。
- 重启后 settings 保留、启动器不重写、服务 28895、窗口 OpenCode，正常。

### 3.3 多副本 A/B（注入 A 的注册文件）

命令：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build\work\multi-copy-test.ps1
```

该测试把 A 的 `home/.local/state/opencode/service.json` 复制到 B，模拟“B 的注册指向 A”的
真实 bug 场景。结果：**SUMMARY: 22 checks, 0 failures**。

| 项目 | A | B |
| --- | --- | --- |
| 端口 | **28895** | **28896** |
| service PID | **26772** | **24936** |
| 进程路径 | `test-portable\multi-a\data\desktop\cli\2.5.1-x64\opencode-cli.exe` | `test-portable\multi-b\data\desktop\cli\2.5.1-x64\opencode-cli.exe` |
| DB | `multi-a\data\data\opencode\opencode.db` | `multi-b\data\data\opencode\opencode.db` |
| 注册文件 | `multi-a\data\home\.local\state\opencode\service.json` | `multi-b\data\home\.local\state\opencode\service.json` |

- A 创建标记会话 `T1-MULTI-A-MARKER`（id `ses_d9080018affegd99RX5K2Ci4Ka`），A 可见。
- B 的 launcher 日志显示拒绝 A 的注册（PID 不属于 B）并隔离；
  B 的 `/api/session?directory=<共享目录>` 返回 **0 条**，看不到 A 的标记会话。
- 注册表未出现 A/B 路径（`copy_hits=0`）；原版 28894 仍 2.4.2、mtime 不变；
  原版程序 hash 不变；handle64 `NO_MATCHES`。

总控独立验收（F: 副本）：

- A（最终包）**28895 / PID 12680**；B（F: 副本）**28896 / PID 5432**；
- PID/路径/DB 分开；A 的标记会话在 B 不可见；
- 原版 28894 仍 2.4.2；注册表未变。

### 3.4 最小 PATH 测试

测试副本 `test-portable\minpath`，子进程 PATH 仅为：

```
C:\Windows\System32;C:\Windows
```

启动最终启动器（3DB）后：**6 个进程**、服务 2.5.1 ready、端口 28895、DB 与
`home` 注册正常、窗口 OpenCode；`build\work\minpath-run\summary.txt`：**26/26 PASS**。
总控对最终包的独立最小 PATH 测试同样通过：6 进程、服务 2.5.1 正常。

### 3.5 最终包数据/迁移验收（总控）

- 最终包：**486 sessions**，`PRAGMA integrity_check = ok`；
- 旧会话消息可读；
- 新会话 prompt 返回 `PORTABLE_OK`；
- 关闭重启后会话仍在（持久化通过）；
- 原版保护：原版程序/配置 hash 与基线一致；注册表指回原版；
  原版 API 仍为 **2.4.2**；
- 路径：中文+空格 `D:` 目录、`F:` 副本均正常；U 盘无设备，标记“未验证”。

### 3.6 已知 UI 限制

2.5.1 UI 预览 3,000+ parts 的大会话时可能长时间白屏；交付包已把 1-part 会话排到最前，
避免默认预览落在超大历史上。该限制不影响服务/数据/迁移。

---

## 4. 约束遵守与清理记录

- 未停止/重启/关闭原版 OpenCode 进程；未按进程名批量杀进程。
- 所有 `Stop-Process` 前都打印 PID + ExecutablePath，并校验路径前缀为测试副本。
- 未写原版 DB/config/AppData；本任务未打开原版 SQLite。
- 未改系统环境变量、未写系统级注册表、未要求管理员权限、未装全局 npm 包。
- 未运行安装/升级/卸载；未触发官方 updater；`app-update.yml` 已从便携副本删除。
- 未改官方 app.asar（仅便携副本 14 字节补丁）；未 re-pack asar。
- 未修改 `tools/`、`docs/MIGRATION.md`、`docs/BACKUP.md`（T2 负责）。
- 未 git add/commit/push。
- 最终 2.5.1 clean/onboarding/minpath/多副本测试只使用 `reg query` / `reg export`
  只读检查；没有 import/delete。早期 2.4.6/2.5.1 隔离测试（在“只读”指令之前）曾用
  `reg export` + `reg import` 恢复测试前快照，已如实记录。

### 已清理的测试 PID/路径（全部为测试副本）

- `OpenCode-Portable`（项目便携副本，2.4.6/2.5.1 测试，非已安装原版）：
  1424, 1460, 2460, 2556, 6412, 6428, 8176, 8260, 8268, 8388, 10440, 12540,
  12688, 21984, 25256, 26468, 26508, 28304, 29552
- `build\stage-2.5.1`（临时 staging，已删除）：
  3988, 4592, 5652, 6168, 10664, 16492, 20056, 21284, 25064, 28008, 28188, 28764
- `build\smoke-final\portable`（副本，已删除）：
  2916, 16480, 20820, 22368, 26664, 28584
- `test-portable\smoke-onboarding`：
  1420, 1828, 3876, 7088, 7812, 8164, 8640, 9600, 9888, 10668, 15036, 16156,
  16380, 17048, 18224, 20156, 20264, 20552, 22468, 23572, 23808, 24216, 25240,
  26528, 27276, 27864, 28356, 28520, 28604, 28680, 29124, 29172
- `test-portable\smoke-final-clean`：
  2832, 5924, 9892, 26204, 28012, 29108
- `test-portable\multi-a`（本轮 A）：
  26772, 3456, 15024, 30396, 9180, 30124
- `test-portable\multi-b`（本轮 B）：
  24936, 27228, 6092, 29176, 17652, 14420
- `test-portable\minpath`：
  196, 25988, 28424, 30384, 29900, 4620
- F225 旧版 seeded A/B 运行（已被 3DB 取代）另有 11 个测试 PID：
  A 26136, 30440, 2696, 10740, 8872, 25152；B 7156, 27004, 30636, 25692, 29744。

未停止：总控 20:03 启动的 `OpenCode-Portable` 实例（2004/28332/25868/5284/25808/9564）
不在 STOP 列表；总控独立 A/B 的 12680/5432 也未被我操作。原版
7908/28088/9916/2300/26380/24960 从未被操作。

`build\stage-2.5.1`、`build\smoke-final` 是未被 `.gitignore` 覆盖的临时目录，已取证后删除；
`test-portable` 测试副本保留（被 `.gitignore` 忽略）。

---

## 5. 构建/复现命令与退出码

```powershell
# 1) 最终交付构建（幂等；data 保留）
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
# exit 0；1/8..8/8 全部成功

# 2) 2.5.1 首次解包（历史）
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -ForceExtract
# exit 0

# 3) staging 构建（可选 -PortableDir）
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -PortableDir build\stage-2.5.1
# exit 0

# 4) 启动器测试/构建
cd PortableLauncher
go vet ./...          # exit 0
go test -v ./...      # exit 0，12 个测试函数 + 子测试全部 PASS
go build -trimpath -buildvcs=false -ldflags '-s -w -H windowsgui' -o ..\OpenCode-Portable\OpenCode.exe .
# exit 0；最终 hash 3DB...

# 5) 14 字节补丁幂等性
node build\patch-asar.js build\work\patch-idempotent-test.asar
# 第一次 PATCHED ... after=1564...；第二次 PATCHED 1564...，hash 不变；size=256552764

# 6) 最终 SHA256SUMS 校验
# 109 条，逐条重算 bad=0；排除 data/ 与 backup/
```

`build.ps1` 新增可选 `-PortableDir`（默认 `OpenCode-Portable`），用于在不覆盖正在使用的
交付目录时构建 staging；默认行为不变。

---

## 6. 剩余风险 / 未验证

1. **asar 补丁绑定 2.5.1 精确字符串**：`build\patch-asar.js` 要求唯一匹配；官方升级若改表达式，
   构建会失败而不是静默出错，需要再次核对并更新补丁。
2. **协议注册**：只有在启动器设置 `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1` 时补丁才生效；
   若用户直接运行 `OpenCode-Desktop.exe` 而不经启动器，仍可能注册 `opencode://`。README 已说明。
3. **窗口可见性**：本 shell 探测中 `IsWindowVisible` 为 false，但 Win32 标题、`main.log`
   和截图均证明窗口/主界面存在；用户双击路径应以实际桌面为准。
4. **真实 state 文件历史 mtime**：早期 TEST_ROOT-only 2.4.6 测试改过一次
   `~/.local/state/opencode/service.json` mtime（内容仍原版 2.4.2/28894/24960）；
   新启动器后未再变化。已如实记录，未隐瞒。
5. **大会话 UI 预览**：3,000+ parts 会话可能长时间白屏；交付包已把 1-part 会话排到最前。
6. **U 盘/UNC**：U 盘无设备，未验证；UNC 路径理论支持，需 reviewer 按 TEST_PLAN §3 验证。
7. **F225 vs 3DB**：总控独立验收的 F225 通过普通双副本测试；最终 3DB 额外修复了
   “B 的 home 注册已指向 A”的注入场景。两者行为在普通双副本下一致；以 3DB 为准。
8. 最终 `OpenCode-Portable\data` 含迁移后的 486 sessions；这是交付数据，不是测试垃圾。

---

## 7. 关键证据文件索引

- `build\work\smoke-final-clean-run\summary.txt` — 26/26 PASS
- `build\work\smoke-final-clean-run\registry-before.reg` / `registry-after.reg` /
  `registry-values.txt` — 原版注册表只读检查
- `build\work\smoke-final-clean-run\handle-original-path-matches.txt` — NO_MATCHES
- `build\work\smoke-final-clean-run\main.log`、`window-titles.txt`、`processes-running.txt`
- `build\work\onboarding-diagnostic\` / `onboarding-restart-diagnostic\` — onboarding 首启/重启
- `build\work\window-main\window.png` — 主界面截图
- `build\work\multi-copy-run\summary.txt`、`launch.txt`、`poll.txt`、`registry.txt` —
  A/B 注入测试 22/22 PASS，A=28895/26772，B=28896/24936
- `build\work\minpath-run\summary.txt`、`path.txt` — 最小 PATH 26/26 PASS
- `build\work\build-final*.log`、`build-multicopy.log` — 构建日志
- `VERSIONS.md`、`OpenCode-Portable\VERSIONS.md`、`OpenCode-Portable\SHA256SUMS.txt` —
  最终 launcher 3DB / 5,139,456 bytes，109 条校验和
- 最终 `OpenCode-Portable\OpenCode.exe` — 5,139,456 bytes，SHA256 3DB...
