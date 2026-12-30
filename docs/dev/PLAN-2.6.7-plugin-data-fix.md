# 2.6.7 便携版：插件/扩展数据迁移补齐（2026-12-30）

## 背景

用户反馈：“迁移的过程插件好像没迁移过来”。对交付包、2.5.1 备份和本机原版 2.4.2 数据做只读侦察后确认：

1. 交付包 `data\config\opencode` 与 2.5.1 备份一致（80 文件），但缺少原版本机 `C:\Users\cyzhou\.config\opencode` 在 2026-12-21 新增的 `skills\pet-status\SKILL.md` 与 `skills\pet-status\scripts\pet_status.cjs`（与 `D:\code\pet-cam\.opencode\skills\pet-status` 逐字节一致）。
2. 交付包 `data\data\opencode` 相对 2.5.1 备份少了 291 个历史附件文件：`shell\` 281 个、`tool-output\` 10 个（备份中均有、内容未变）；`data\data\browse\relay-token` 也缺失。
3. 原版环境下 MCP `browse`（`opencode.json` 的 `mcp.servers.browse`，即用户常说的浏览器插件）的配对状态在 `C:\Users\cyzhou\.local\share\browse`：`browsers.json`、`browser-tokens.json`、`relay-token`（另有可丢弃的运行期 `relays/`、`browser-tokens.lock`）。便携包 `data\data\browse` 没有这些文件，导致便携版 browse MCP 丢失已配对的 Chrome 浏览器。`~/.config/browse/settings.json` 含原版绝对路径、`~/.local/state/browse` 为运行期 pid/port/日志，不迁移。
4. 全机未发现任何用户自装 server 插件：旧 2.5.1 与原版 2.4.2 的 `.config\opencode` 均无 `plugins\`/`cli.json`/`plugins` 配置项；用户项目 `.opencode` 无 `plugins`；原版日志无 plugin 行；原版 Electron `drafts.sqlite` 的 `plugin` 表 0 行。2.6.7 桌面内置插件（browser/terminal/microsoft-office 等）已编入官方程序并正常运行；稳定版 UI 的“扩展→插件”只列非内置的已安装 server 插件，健康的内置插件按官方设计隐藏。2.6.7 仍从以下位置加载用户/迁移插件：
   - CLI/server：`data\config\opencode\plugins`（本地插件）、`opencode.json` 的 `plugins`（npm 包，缓存于 `data\cache\opencode`）、`cli.json` 的 `plugins`（TUI 插件）、项目 `.opencode\plugins`。
   - 桌面：`data\config\opencode\plugins`（User）、`data\config\opencode\plugins-override`（Override）、`data\rune\data\rune-opencode\plugins`、`data\rune\config\rune-opencode\plugins-override`。
5. 其它迁移链路缺口：`maker\Make-Portable.ps1` 的 `-DataFrom` 未复制源 `data\cache`（npm 插件缓存）；`tools\migrate.py` 未迁移 browse 配对数据（`~/.local/share/browse` → `<root>\data\data\browse`）。

## 目标

- 交付包 D: / F: 数据补齐：`pet-status` skill、291 个历史附件、browse 配对数据；DB 与既有会话数据不变。
- 迁移工具补齐插件相关路径（`-DataFrom` 复制 `data\cache` 并校验插件/扩展目录；`migrate.py` 迁移 browse 配对数据并保持配置含 plugins/skills 递归复制）。
- 文档说明插件位置、2.6.7 扩展页行为与已迁移范围。
- 重新同步 payload / maker zip / SHA256SUMS / F: 副本；不破坏原版 2.4.2。

## 任务拆解

1. 数据补齐（D:\code\opencode-portable\OpenCode-Portable 与 F:\OpenCode-Portable）：
   - 先备份受影响文件到仓库 `backup\pre-plugin-fix-<UTC>\`（不要放包内）。
   - 复制 `skills\pet-status\**`（原版只读来源）。
   - 从 `backup\OpenCode-Portable-2.5.1\data\data\opencode` 恢复 `shell\` 281 文件、`tool-output\` 10 文件。
   - 复制原版 `~/.local/share/browse` 的 `browsers.json`、`browser-tokens.json`、`relay-token` 到 `data\data\browse\`（不复制 `settings.json`、`state\browse`、`relays`、lock）。
   - 不修改 `opencode.db`（须保持 `F5BEB3A06CD85D3C9566C46C690F038A633B9427253087B7016F23EBBB8E7261`）、不生成 `data\config\opencode\service.json` 或运行期目录。
2. 工具修复：
   - `maker\Make-Portable.ps1`：`Copy-DataFrom` 增加 `data\cache` 复制（含 `data\cache\opencode` 插件缓存）；对插件/扩展/附件关键路径输出迁移计数并校验源/目标文件数一致（`config\opencode\plugins`、`plugins-override`、`skills`、`agents`、`cli.json`、`rune\data\rune-opencode\plugins`、`rune\config\rune-opencode\plugins-override`、`data\browse`、`data\opencode\shell`、`data\opencode\tool-output`）。
   - `tools\migrate.py`（及 payload 副本）：默认复制 `~/.local/share/browse` 稳定配对文件（`browsers.json`、`browser-tokens.json`、`relay-token`）到 `<root>\data\data\browse`；保持 `.config\opencode` 递归复制（含 `plugins`、`skills`、`agents`）；摘要 JSON 记录插件/扩展计数；`--force` 备份覆盖目标 browse。
   - 相关测试：新增/扩展 `tests\t2_test_migrate.py`、`tests\t2_test_backup_portable.py`（按需）与 maker 的临时 fixture 测试（合成 `plugins`、`cache`、`browse`、`tool-output` 等源目录）。
3. 文档：
   - 更新根 `README.md`、`build\portable-README.md`、`docs\MIGRATION.md`、`maker\payload` 对应副本、最终包 `README.md`/`docs`。
   - 写清 2.5.1/2.4.2/2.6.7 插件与扩展（MCP、Skills、server plugins、桌面内置插件）位置与迁移行为；说明 2.6.7 稳定版 UI 隐藏健康内置插件属官方行为，不是迁移丢失。
   - 在 `docs\dev\FINAL_REPORT-2.6.7.md`、`docs\dev\TEST_REPORT-2.6.7.md` 追加本次修复记录与最终哈希。
4. 重新打包/同步：
   - 同步 `maker\payload\{tools,docs,README.md}`；重建 `dist\OpenCodePortableMaker.zip`（16 entries）并更新 `dist\README.md`。
   - 同步最终包 `tools/`、`docs/`、`README.md`、`data/` 到 D: 与 F:；在最终包重新生成并自检 `SHA256SUMS.txt`（排除 data/backup/自身/pycache，0 bad）；`VERSIONS.md` 根==包（如无生成器变化则保持不变）。
   - `go test ./...` 保持通过。
5. 实测（scratch 副本，不改最终包）：
   - 用最终包副本启动 2.6.7：API `/api/skill` 包含 `pet-status`、`grilling`、`kicad-ai`；CLI 日志出现 `mcp connected server=browse tools=26`；停止后 DB 哈希不变、无残留进程、原版 28894/注册表/文件哈希不变。
   - `-DataFrom` 合成源测试：插件目录、cache、browse、旧附件均被复制并通过校验。
   - `migrate.py` 合成 HOME 测试：`plugins`、`skills/pet-status`、browse 配对数据均迁移。

## 验收标准

- D/F 最终包：旧 2.5.1 数据文件全部存在且内容一致（除 DB/WAL/SHM/日志）；另含 `pet-status` 与 browse 三个文件；DB 哈希与计数不变且 integrity ok；`SHA256SUMS.txt` 0 bad；根/包 `VERSIONS.md` 一致。
- 代码/文档/payload/dist maker zip/F: 同步一致；`go test ./...`、相关 Python 测试通过；`migrate.py` 与 `-DataFrom` 合成测试通过。
- scratch 启动验证：skills 含 `pet-status`，browse MCP 连接成功，Stop 干净，DB 哈希不变。
- 原版 2.4.2 保护：`OpenCode.exe` `D61FB68E…74313`、`app.asar` `A708A3E7…D8E4B`、`~/.config/opencode/opencode.json` `5196E28B…FE10C2`、协议注册表仍指原版、28894 仍为 2.4.2（pid 20864）。
- 无未说明的遗留项；未验证项（如 U 盘实体、真实 Chrome relay 重连）在报告里注明。

## 假设

- “插件”按最可能范围覆盖：browse MCP 配对数据、`pet-status` skill、历史附件恢复、插件迁移链路（config plugins / npm 插件缓存 / 2.6 桌面 plugins 目录）与文档说明。
- 不迁移原版 Electron `%APPDATA%\ai.opencode.desktop` 与 `~/.config/browse/settings.json`（含原版绝对路径）、`~/.local/state/browse`（运行期）；不改变 `VERSIONS.md` 内容。

## 完成状态（2026-12-30）

- developer 已完成实现并同步 D:/F:、maker/payload/dist/文档；总控核验数据对账、DB、SHA256SUMS、maker zip、单测与原版保护均通过。
- 全新 reviewer 会话独立验收结论 **PASS**（无阻塞项）；其提出的 1 条非阻塞文档一致性问题（旧报告仍把旧哈希标为“最新最终值”）已由总控在 `FINAL_REPORT-2.6.7.md` / `TEST_REPORT-2.6.7.md` 中标注为历史轮次值并指向最新 §8 / §7.4；其余非阻塞建议（`-Force -DataFrom` 为合并语义、`-DataFrom` 保留 `service.json` 与 `migrate.py` 排除语义不同、校验按文件数）保留为已知说明，不影响交付。
- 未验证项：真实 Chrome relay 重连、U 盘实体运行、2.6.7 UI“扩展→插件”页手工点击复核。
