# OpenCode Desktop Portable - Versions

Build date: 2026-12-14 07:41:37 +08:00

## OpenCode Desktop

| Item | Value |
| --- | --- |
| Version | 2.5.1 |
| Source commit | `d98c6c183c72d0f9aa66108721b2a27c04936df2` |
| Installer | `opencode-desktop-win-x64-v2.5.1.exe` |
| Installer URL | https://opencode.ai/files/bin/2.5.1/opencode-desktop-win-x64.exe |
| Installer SHA256 | `439BABEEB4C62CB9E468F96281835CEEA975D2D6F99C13F3337F72197B90CE45` |
| Installer size | 277937808 bytes |
| opencode-cli.version | 2.5.1 |
| app.asar version | 2.5.1 |
| Official app.asar SHA256 | `AFD79A2F8B28A2BA960F0A9BA06B93AE4D96E56AFD4B14D144A87E98A844AC56` |
| Patched app.asar SHA256 | `1564644DD5EF1EEA49D1676FA8B04DBE53663234C7F69AF3638B216504EB18E8` |
| Portable launcher | OpenCodeStart.exe (Go, windowsgui) |
| Launcher SHA256 | `4D2919AAD4ED1D63DA44734BE85A9D715E3CCA943D9B32E21B29E07720A4664E` |
| Launcher size | 5138944 bytes |

## Build tools

| Item | Value |
| --- | --- |
| 7-Zip | 7-Zip 22.01 (x64) : Copyright (c) 1999-2022 Igor Pavlov : 2022-07-15 |
| 7-Zip source | C:\Program Files\NVIDIA Corporation\NVIDIA App (copied to build\tools) |
| Go | go version go1.20.6 windows/amd64 |

## Notes

- The official `resources\app-update.yml` is removed from the portable copy to disable auto-update.
- `OPENCODE_DESKTOP_TEST_ROOT` is the official hook used for portable data redirection.
- The launcher redirects USERPROFILE/HOME/APPDATA/LOCALAPPDATA into `data\home` and writes
  a port-only `data\config\opencode\service.json` in the 28895-28995 range.
- On first start, the launcher writes `data\desktop\opencode.settings` with
  `firstLaunchOnboardingComplete: true` when that file is missing (skips onboarding).
- `resources\app.asar` has one 14-byte equal-length patch in `out/main/desktop-*.js`:
  `L.isPackaged||` is replaced by `false&&false||` so the packaged build honors
  `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1`. No offsets or file size change.


