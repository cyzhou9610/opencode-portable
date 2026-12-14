# OpenCode Portable 2.5.1 — Release 包

本目录用于放 GitHub Release 资产（zip 被 `.gitignore` 排除，不提交进普通 git）。

## 文件

```text
OpenCode-Portable-2.5.1.zip
size:   872,799,385 bytes (833 MiB)
sha256: A36AC530AADEACD507D9DFC22338895923239C58A2629C5DCE1C6BD01BB3FB05
```

解压后得到 `OpenCode-Portable\`，双击 `OpenCodeStart.exe` 即可运行。zip 内含 486 个历史会话、配置和程序文件。

## 上传到 GitHub Releases

网页方式：

1. 打开 `https://github.com/cyzhou9610/opencode-portable/releases/new`
2. Tag：`v2.5.1-portable`
3. Title：`OpenCode Portable 2.5.1 (Windows x64)`
4. 上传 `OpenCode-Portable-2.5.1.zip`
5. Publish release

如果本机已安装并登录 `gh`：

```powershell
gh release create v2.5.1-portable `
  .\dist\OpenCode-Portable-2.5.1.zip `
  --title "OpenCode Portable 2.5.1 (Windows x64)" `
  --notes "官方 OpenCode Desktop 2.5.1 绿色便携版；解压后双击 OpenCodeStart.exe。SHA256 A36AC530...3FB05。"
```

## 为什么不放普通 git

官方 `OpenCode-Desktop.exe`（约 235 MB）、`resources\app.asar`（约 245 MB）、`resources\opencode-cli.exe`（约 264 MB）都超过 GitHub 普通 git 的 100 MB 单文件限制；整个便携目录约 1.9 GB。普通仓库只提交源码、脚本、文档和测试报告，二进制走 Release 资产。
