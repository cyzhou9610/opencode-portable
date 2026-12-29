# PortableLauncher

Windows launcher for the OpenCode Desktop 2.6 portable build.

OpenCode Desktop 2.6 is a native Rust application: `OpenCode-Desktop.exe` is a
thin loader that loads `OpenCode-Desktop.dll`, and the bundled
`opencode-cli.exe` runs as the local service sidecar. The launcher resolves the
portable root from its own path, creates the data tree, sets portable
environment variables only for the child process, and starts
`OpenCode-Desktop.exe` with the same arguments.

## Files

- `main.go` - launcher source. It resolves the portable root from its own path,
  creates `data\*`, sets the 2.6 portable environment for the child process,
  picks a service port, and starts `OpenCode-Desktop.exe`.
- `main_test.go` - unit tests for environment scrubbing, service paths, version
  handling and port selection/quarantine.
- `go.mod` - module definition; no third-party dependencies.
- `build.ps1` - builds the launcher with Go
  (`-trimpath -buildvcs=false -ldflags "-s -w -H windowsgui"`). Pass
  `-OutputPath` to choose the output file; the default is
  `..\OpenCode-Portable\OpenCodeStart.exe`.

## Directory layout created before launch

The launcher creates these directories under the portable root:

- `data`, `data\logs`
- `data\data\opencode` (XDG data), `data\config\opencode` (XDG config + OPENCODE_CONFIG_DIR)
- `data\cache`, `data\state`, `data\tmp`
- `data\home\AppData\Roaming`, `data\home\AppData\Local`, `data\home\AppData\LocalLow`, `data\home\Documents`, `data\home\Desktop`
- `data\rune` plus `data\rune\config`, `data\rune\data`, `data\rune\cache`, `data\rune\state`, `data\rune\logs`

No Electron settings or onboarding files are written.

## Environment set for the child process

| Variable | Value |
| --- | --- |
| `RUNE_DIRS_ROOT` | `<root>\data\rune` |
| `XDG_DATA_HOME` | `<root>\data\data` |
| `XDG_CONFIG_HOME` | `<root>\data\config` |
| `XDG_CACHE_HOME` | `<root>\data\cache` |
| `XDG_STATE_HOME` | `<root>\data\state` |
| `OPENCODE_CONFIG_DIR` | `<root>\data\config\opencode` |
| `USERPROFILE` | `<root>\data\home` |
| `HOME` | `<root>\data\home` |
| `APPDATA` | `<root>\data\home\AppData\Roaming` |
| `LOCALAPPDATA` | `<root>\data\home\AppData\Local` |
| `TEMP`, `TMP`, `TMPDIR` | `<root>\data\tmp` |
| `OPENCODE_DISABLE_AUTOUPDATE` | `1` |

Before applying these overrides, inherited variables matching `OPENCODE*`,
`RUNE*` or `XDG_*` (case-insensitive) are removed from the child environment,
so launching from inside another OpenCode session cannot leak its server URL,
config directory or data paths into the portable copy. The parent environment
and the system environment are never modified.

## Service port

- Registration file: `<root>\data\state\opencode\service.json`
  (`{id,version,url,pid,password}`).
- Port config: `<root>\data\config\opencode\service.json`.
- Expected CLI version: `<root>\opencode-cli.version`.
- Port range: 28895-28995 (never the installed app's default 28894).

A registration is reused only when its port is in range, its PID is alive with
an executable path under this root, and `GET /api/info` with Basic auth
(`opencode:<password>`) returns 200 with the expected version and PID.

Otherwise:

- If a live `OpenCode-Desktop.exe` / `opencode-desktop.exe` or
  `opencode-cli.exe` process for this root exists, the registration and config
  are left untouched so the official single-instance mechanism handles the
  hand-off, and the launcher just starts the app.
- Otherwise the stale registration is renamed to
  `service.json.stale-<timestamp>`; the existing config's `port` is preferred
  when it is inside 28895-28995 and currently free (otherwise a free port is
  chosen), and `<root>\data\config\opencode\service.json` is updated by
  preserving all existing fields (`remote`/`remote.route`, `remoteAccepted`,
  `password`, `hostname`, `cors`, `env`, `disabled`, and any unknown fields)
  and only setting `"port": N`. A missing or invalid config is written as
  `{"port":N}`. This keeps remote access/pairing settings and the service
  password stable across close/reopen/reboot cycles (matching the installed
  app, which never rewrites this file).

## Build and test

```powershell
# unit tests
cd PortableLauncher
go test ./...

# build
powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -OutputPath ..\build\OpenCodeStart-2.6.7.exe
```

Requires Go 1.20+ for windows/amd64. The output is a GUI-subsystem executable,
so double-clicking it never opens a console window.

## Failure handling

If `OpenCode-Desktop.exe` or `OpenCode-Desktop.dll` is missing, or the service
port cannot be prepared, startup failures append to
`<root>\data\logs\launcher.log` and show a native MessageBox. The launcher
never enumerates or terminates other processes.
