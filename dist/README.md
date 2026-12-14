# dist — 发布资产 / 离线制作包

**用户优先使用仓库根目录的 [`install.bat`](../README.md)**：双击即可自动下载官方安装包、
生成 `OpenCode-Portable\` 并启动。本目录的 zip 是离线/手动入口或 Release 资产。

## OpenCodePortableMaker.zip

- 离线/手动制作器：解压后双击 **`init.bat`**（`Make-Portable.bat` 是兼容别名）。
- 无参数会自动下载官方 2.5.1 安装包；也支持 `-Installer`、`-DataFrom`、`-NoLaunch`。
- 大小：3,340,458 bytes；SHA256：`B024A1DB4299D47A5E630BC70F54BDD83FCBAA3C590EA44C57930614A27522F1`
- 内容：`init.bat`、`Make-Portable.bat`、`Make-Portable.ps1`、`payload\`、`tools\`。
- 根 `install.bat` 在 `dist\OpenCodePortableMaker.zip` 缺失时会从 GitHub raw 下载它。
- 详细说明：[根 README](../README.md)、[文档索引](../docs/README.md)、
  [maker 源码](../maker/Make-Portable.ps1)。

## OpenCode-Portable-2.5.1.zip

完整便携包 Release 资产（含 486 条迁移会话）：

- 大小：872,799,385 bytes（833 MiB）
- SHA256：`A36AC530AADEACD507D9DFC22338895923239C58A2629C5DCE1C6BD01BB3FB05`
- 解压后双击 `OpenCodeStart.exe`。
- 该文件超过 GitHub 普通 git 的 100 MB 限制，**不提交普通 git**；只作为 Release 资产上传。

## 上传到 GitHub Releases

1. 打开 `https://github.com/cyzhou9610/opencode-portable/releases/new`
2. Tag：`v2.5.1-portable`
3. Title：`OpenCode Portable 2.5.1 (Windows x64)`
4. 上传 `OpenCode-Portable-2.5.1.zip`
5. Publish release

如果已安装并登录 `gh`：

```powershell
gh release create v2.5.1-portable `
  .\dist\OpenCode-Portable-2.5.1.zip `
  --title "OpenCode Portable 2.5.1 (Windows x64)" `
  --notes "官方 OpenCode Desktop 2.5.1 绿色便携版；解压后双击 OpenCodeStart.exe。"
```

普通 git 只提交源码、脚本、文档和 `OpenCodePortableMaker.zip`（3.3 MB），不提交完整
1.9 GB 便携目录或 833 MiB 的完整 zip。
