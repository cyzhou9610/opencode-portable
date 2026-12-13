# PortableLauncher

Windows launcher for the OpenCode Desktop portable build.

## Files

- `main.go` - launcher source. It resolves the portable root from its own path,
  creates `data\*`, sets portable environment variables only for the child
  process, and starts `OpenCode-Desktop.exe` with the same arguments.
- `go.mod` - module definition; no third-party dependencies.
- `build.ps1` - builds `..\OpenCode-Portable\OpenCodeStart.exe` with Go
  (`-trimpath -ldflags "-s -w -H windowsgui"`).

## Environment set for the child process

| Variable | Value |
| --- | --- |
| `OPENCODE_DESKTOP_TEST_ROOT` | `<root>\data` |
| `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION` | `1` |
| `USERPROFILE` | `<root>\data\home` |
| `HOME` | `<root>\data\home` |
| `APPDATA` | `<root>\data\home\AppData\Roaming` |
| `LOCALAPPDATA` | `<root>\data\home\AppData\Local` |

The profile directories are created before launch. On Windows the app deletes
`XDG_STATE_HOME`, so the service registration falls back to
`%USERPROFILE%\.local\state\opencode`; redirecting the profile is what keeps it
inside the portable tree. The launcher also writes a free port from
28895-28995 into `<root>\data\config\opencode\service.json` as a port-only
object (`{"port":N}`), so no password or remote routing from another install is
reused. A registration is reused only after both checks pass: its PID is alive
with an executable path under this root, and `/api/info` accepts the recorded
password and reports the same version and PID. Otherwise the launcher picks a
new port and renames the untrusted registration to
`service.json.stale-<timestamp>`, so the app starts its own service instead of
connecting to another copy. When `<root>\data\desktop\lockfile` exists and a
Desktop/CLI process for this root is alive, the port is left untouched; a stale
lockfile is ignored.

Before the first launch, if `<root>\data\desktop\opencode.settings` does not
exist, the launcher writes `{"firstLaunchOnboardingComplete": true}` so the
official Desktop skips the onboarding screen. An existing settings file is never
overwritten.

The parent environment and the system environment are never modified.

## Build

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

Requires Go 1.20+ for windows/amd64. The output is a GUI-subsystem executable,
so double-clicking it never opens a console window.

## Failure handling

Startup failures append to `<root>\data\logs\launcher.log` and show a native
MessageBox. The launcher never enumerates or terminates other processes.
