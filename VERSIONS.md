# OpenCode Desktop Portable - Versions

Build date: 2026-12-29 07:52:15 +08:00

## OpenCode Desktop

| Item | Value |
| --- | --- |
| Version | 2.6.7 |
| Source commit | `e78283a2217c8c7501c5b45a4687ab1781f8e8c2` |
| Source archive | `opencode-desktop-win-x64-v2.6.7.zip` |
| Source archive URL | https://opencode.ai/files/bin/2.6.7/opencode-desktop-win-x64.zip |
| Source archive SHA256 | `C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8` |
| Source archive size | 209019258 bytes |
| opencode-cli.version | 2.6.7 |
| OpenCode-Desktop.exe SHA256 | `660FF1DA85E1B54B0520412613BDB7A7B9E60871D352DAE731DA25F560AD0283` |
| OpenCode-Desktop.exe size | 343432 bytes |
| OpenCode-Desktop.dll SHA256 | `416C744C9722356DEE1B3168D9825300A37ED3525D3ED06838493D57AF6A4C1D` |
| OpenCode-Desktop.dll size | 167098248 bytes |
| opencode-cli.exe SHA256 | `28499B3E75EACB560F2C0DDFA83426A74AA9341B5EE589416ADAF69CE6A229BB` |
| opencode-cli.exe size | 273401224 bytes |
| Portable launcher | OpenCodeStart.exe (Go, windowsgui) |
| Launcher SHA256 | `882839BABEA6747B6F4B2C3896DD1060E428ED86D424793FFAD513FEF13725E4` |
| Launcher size | 5156864 bytes |

## Notes

- Official OpenCode Desktop 2.6.7 Windows x64 build: native Rust desktop app (OpenCode-Desktop.exe loads OpenCode-Desktop.dll) with the bundled opencode-cli.exe sidecar.
- The official desktop ZIP is extracted directly (no installer/setup executable and no staged app executable is run during init/update).
- Official files are only renamed: opencode-desktop.exe -> OpenCode-Desktop.exe and opencode-desktop.dll -> OpenCode-Desktop.dll. No asar patch, no Electron files.
- Data is redirected into this directory with RUNE_DIRS_ROOT, XDG_* / OPENCODE_CONFIG_DIR, portable USERPROFILE/HOME/APPDATA/LOCALAPPDATA and TEMP/TMP/TMPDIR.
- The launcher selects a service port in 28895-28995 (never the installed app default 28894) and writes data\config\opencode\service.json.
- Automatic updates are disabled (RUNE_DIRS_ROOT disables the updater; OPENCODE_DISABLE_AUTOUPDATE=1 is also set).
- On first start the app copies the bundled CLI to data\rune\data\rune-opencode\cli\<version>-x64-<fingerprint>\ and downloads the browser engine on demand into data\rune\state\co.anomaly.opencode\browser-engine.
- Stop with Stop-OpenCode.bat / tools\Stop-Portable.ps1; restart with Restart-OpenCode.bat; update with tools\Update-Portable.ps1 (or the repo root install.bat -Force).

