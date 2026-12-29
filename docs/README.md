# 文档索引

当前版本：**OpenCode Desktop 2.6.7**（Rust 原生应用）。

## 用户文档

- 根目录入口：`install.bat`（只初始化，不启动）、`Restart-OpenCode.bat`（未运行直接启动；
  运行中先优雅保存退出再启动）、`Stop-OpenCode.bat`（只停止，优雅保存退出）
- [便携包 README（2.6.7 布局/环境变量/迁移/停止/升级）](../build/portable-README.md)
- [迁移原版/旧版数据（MIGRATION）](MIGRATION.md)
- [备份、恢复与升级（BACKUP）](BACKUP.md)
- [项目根 README（安装/使用）](../README.md)
- [制作器发布 zip 说明](../dist/README.md)

## 2.6.7 开发 / 验收文档

- [2.6.7 实施计划（PLAN-2.6.7）](dev/PLAN-2.6.7.md)
- [2.6.7 验收测试计划（TEST_PLAN-2.6.7）](dev/TEST_PLAN-2.6.7.md)

## 历史文档（2.5.1 及更早，仅供追溯）

- [2.5.1 实施计划（PLAN）](dev/PLAN.md)
- [2.5.1 验收测试计划（TEST_PLAN）](dev/TEST_PLAN.md)
- [2.5.1 验收测试报告（TEST_REPORT）](dev/TEST_REPORT.md)
- [2.5.1 最终报告（FINAL_REPORT）](dev/FINAL_REPORT.md)
- [T2 迁移/备份工作日志（2.5.1）](WORKLOG-T2.md)

> 历史文档中的 Electron、`app.asar` 14 字节补丁、7-Zip、Node.js 等描述仅适用于
> 2.5.1；2.6.7 已改为官方 Rust 原生应用 + `RUNE_DIRS_ROOT`/XDG 隔离，不需要这些步骤。

## 构建与工具

- [自动制作器 maker](../maker/Make-Portable.ps1)（由根 `install.bat` 自动解压 maker zip 后调用；无需 7z/Node/Go）
- [从官方桌面 ZIP 重建 build.ps1](../build.ps1)（.NET 直接解压，不运行安装器/任何 exe）
- [便携启动器源码 PortableLauncher](../PortableLauncher/README.md)
- [版本与校验 VERSIONS](../VERSIONS.md)
- [第三方声明](../THIRD_PARTY_NOTICES.md)
