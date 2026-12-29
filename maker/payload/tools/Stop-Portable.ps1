#requires -Version 5.1
<#
.SYNOPSIS
    Safely stop OpenCode Desktop 2.6 processes that belong to one OpenCode-Portable root.

.DESCRIPTION
    The official Desktop may keep running in the tray/background after its
    window is closed, and opencode-cli.exe can keep files inside the portable
    directory open.  This script:

    1. resolves the portable root from its own location (or -PortableRoot);
    2. stops the portable Desktop processes first so they cannot restart the
       sidecar while it is being shut down;
    3. asks the portable service to stop gracefully with the same 2.6
       environment the launcher uses (RUNE_DIRS_ROOT, XDG_*, profile, temp;
       best effort, 15s timeout);
    4. performs a bounded cleanup of remaining Desktop/CLI processes.

    Only OpenCode-Desktop.exe / opencode-desktop.exe and opencode-cli.exe whose
    executable path is inside the current portable root are touched.  It never
    kills processes by name globally and never touches the installed original
    OpenCode.  -WhatIf lists the matching processes without stopping anything.

.PARAMETER PortableRoot
    Portable root.  When omitted, the parent of the script's tools directory
    is used when it contains OpenCode-Desktop.exe; otherwise the
    OpenCode-Portable child of the project root is used.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Stop-Portable.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()][string]$PortableRoot = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:Started = Get-Date
$script:ExitCode = 0
$script:DesktopProcessNames = @('OpenCode-Desktop', 'opencode-desktop')
$script:PortableProcessNames = @('OpenCode-Desktop', 'opencode-desktop', 'opencode-cli')

function Write-Step {
    param([string]$Message)
    Write-Host "[Stop-Portable] $Message"
}

function Write-Warn {
    param([string]$Message)
    Write-Warning "[Stop-Portable] $Message"
}

function Resolve-FullPath {
    param([string]$Path)
    return [System.IO.Path]::GetFullPath($Path)
}

function Resolve-PortableRoot {
    param([string]$Root)
    if (-not [string]::IsNullOrWhiteSpace($Root)) {
        return Resolve-FullPath $Root
    }
    if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        throw 'cannot determine portable root because PSScriptRoot is empty; pass -PortableRoot'
    }
    $candidate = Split-Path -Parent $PSScriptRoot
    if (Test-Path -LiteralPath (Join-Path $candidate 'OpenCode-Desktop.exe')) {
        return Resolve-FullPath $candidate
    }
    if (Test-Path -LiteralPath (Join-Path $candidate 'OpenCode-Portable\OpenCode-Desktop.exe')) {
        return Resolve-FullPath (Join-Path $candidate 'OpenCode-Portable')
    }
    throw "cannot locate OpenCode-Portable root from '$PSScriptRoot'; pass -PortableRoot <path>"
}

function Get-PortableProcesses {
    param([string]$Root)
    $prefix = (Resolve-FullPath $Root).TrimEnd('\') + '\'
    $found = @()
    foreach ($item in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            $path = $item.Path
        }
        catch {
            continue
        }
        if (-not $path) {
            continue
        }
        if (-not $path.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }
        if ($item.ProcessName -in $script:PortableProcessNames) {
            $found += [pscustomobject]@{
                Id = $item.Id
                ProcessName = $item.ProcessName
                Path = $path
            }
        }
    }
    return $found
}

function Invoke-PortableServiceStop {
    param([string]$Root)

    # 2.6 keeps the bundled CLI at the portable root.  Fall back to the old
    # 2.5.1 Electron location so the script also works on half-migrated copies.
    $cli = Join-Path $Root 'opencode-cli.exe'
    if (-not (Test-Path -LiteralPath $cli)) {
        $legacyCli = Join-Path $Root 'resources\opencode-cli.exe'
        if (Test-Path -LiteralPath $legacyCli) {
            $cli = $legacyCli
        }
        else {
            Write-Warn "portable CLI not found; skipping service stop: $cli"
            return [ordered]@{ attempted = $false; reason = 'opencode-cli.exe not found' }
        }
    }

    $dataRoot = Join-Path $Root 'data'
    $homeRoot = Join-Path $dataRoot 'home'
    $overrides = [ordered]@{
        RUNE_DIRS_ROOT = Join-Path $dataRoot 'rune'
        XDG_DATA_HOME = Join-Path $dataRoot 'data'
        XDG_CONFIG_HOME = Join-Path $dataRoot 'config'
        XDG_CACHE_HOME = Join-Path $dataRoot 'cache'
        XDG_STATE_HOME = Join-Path $dataRoot 'state'
        OPENCODE_CONFIG_DIR = Join-Path $dataRoot 'config\opencode'
        OPENCODE_DISABLE_AUTOUPDATE = '1'
        USERPROFILE = $homeRoot
        HOME = $homeRoot
        APPDATA = Join-Path $homeRoot 'AppData\Roaming'
        LOCALAPPDATA = Join-Path $homeRoot 'AppData\Local'
        TEMP = Join-Path $dataRoot 'tmp'
        TMP = Join-Path $dataRoot 'tmp'
        TMPDIR = Join-Path $dataRoot 'tmp'
    }

    $overrideMap = @{}
    foreach ($entry in $overrides.GetEnumerator()) {
        $overrideMap[$entry.Key.ToUpperInvariant()] = [string]$entry.Value
    }

    # Save and scrub inherited OPENCODE*/RUNE*/XDG_* variables (and the profile
    # variables we replace) in this process only, so the stop request cannot be
    # redirected by another OpenCode session.
    $saved = @{}
    $currentEnv = [Environment]::GetEnvironmentVariables('Process')
    foreach ($key in @($currentEnv.Keys)) {
        $name = [string]$key
        $upper = $name.ToUpperInvariant()
        $matchesOverride = $overrideMap.ContainsKey($upper)
        $matchesPrefix = $upper.StartsWith('OPENCODE') -or $upper.StartsWith('RUNE') -or $upper.StartsWith('XDG_')
        if ($matchesOverride -or $matchesPrefix) {
            $saved[$upper] = [pscustomobject]@{
                Name = $name
                Value = [string]$currentEnv[$key]
            }
        }
    }

    $result = [ordered]@{
        attempted = $true
        command = "$cli service stop"
        exit_code = $null
        timed_out = $false
        error = $null
    }
    try {
        $toRemove = @($saved.Keys) + @($overrideMap.Keys) | Select-Object -Unique
        foreach ($upper in $toRemove) {
            [Environment]::SetEnvironmentVariable([string]$upper, $null, 'Process')
        }
        foreach ($upper in $overrideMap.Keys) {
            [Environment]::SetEnvironmentVariable([string]$upper, [string]$overrideMap[$upper], 'Process')
        }

        Write-Step "requesting portable service stop (best effort, 15s timeout) ..."
        $process = Start-Process -FilePath $cli -ArgumentList @('service', 'stop') -PassThru -WindowStyle Hidden -ErrorAction Stop
        try {
            Wait-Process -Id $process.Id -Timeout 15 -ErrorAction SilentlyContinue
        }
        catch {
            # Wait-Process timeout is non-terminating; keep the guard anyway.
        }
        try {
            $process.Refresh()
        }
        catch {
            # The process object may already be gone; HasExited still answers.
        }
        if (-not $process.HasExited) {
            $result.timed_out = $true
            Write-Warn 'service stop did not finish within 15s; continuing with process cleanup'
            try {
                $process.Kill()
            }
            catch {
                Write-Warn "could not terminate timed-out service stop helper: $($_.Exception.Message)"
            }
        }
        else {
            $result.exit_code = $process.ExitCode
            Write-Step "service stop helper exit code: $($process.ExitCode)"
        }
    }
    catch {
        $result.error = $_.Exception.Message
        Write-Warn "service stop failed (continuing): $($_.Exception.Message)"
    }
    finally {
        foreach ($upper in $overrideMap.Keys) {
            [Environment]::SetEnvironmentVariable([string]$upper, $null, 'Process')
        }
        foreach ($entry in $saved.Values) {
            [Environment]::SetEnvironmentVariable($entry.Name, $entry.Value, 'Process')
        }
    }
    return $result
}

function Stop-PortableProcess {
    param([object]$Target)
    $process = Get-Process -Id $Target.Id -ErrorAction SilentlyContinue
    if (-not $process) {
        return $false
    }
    Write-Step "stopping PID $($Target.Id) $($Target.ProcessName) $($Target.Path)"
    try {
        try {
            if ($process.MainWindowHandle -ne 0) {
                $closeRequested = $process.CloseMainWindow()
                if ($closeRequested) {
                    Wait-Process -Id $Target.Id -Timeout 3 -ErrorAction SilentlyContinue
                }
            }
        }
        catch {
            Write-Warn "graceful close failed for PID $($Target.Id): $($_.Exception.Message)"
        }
        $process.Refresh()
        if (-not $process.HasExited) {
            Stop-Process -Id $Target.Id -Force -ErrorAction Stop
        }
        return $true
    }
    catch {
        Write-Warn "could not stop PID $($Target.Id): $($_.Exception.Message)"
        return $false
    }
}

try {
    $root = Resolve-PortableRoot -Root $PortableRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "portable root not found: $root"
    }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'OpenCode-Desktop.exe'))) {
        throw "does not look like an OpenCode-Portable root (OpenCode-Desktop.exe missing): $root"
    }
    Write-Step "portable root: $root"

    $whatIf = [bool]$WhatIfPreference
    $initialTargets = @(Get-PortableProcesses -Root $root)
    if ($initialTargets.Count -eq 0) {
        Write-Step 'already-stopped: no OpenCode-Desktop.exe/opencode-desktop.exe/opencode-cli.exe process under this root'
        [ordered]@{
            status = 'already-stopped'
            portable_root = $root
            processes = @()
            service_stop = $null
            duration_seconds = [math]::Round(((Get-Date) - $script:Started).TotalSeconds, 3)
        } | ConvertTo-Json -Depth 6
        exit 0
    }

    Write-Step "matching processes (path under current root):"
    foreach ($target in $initialTargets) {
        Write-Host ("  PID {0}  {1}  {2}" -f $target.Id, $target.ProcessName, $target.Path)
    }

    if ($whatIf) {
        Write-Step '-WhatIf: not stopping anything'
        [ordered]@{
            status = 'what-if'
            portable_root = $root
            processes = @($initialTargets)
            service_stop = [ordered]@{ attempted = $false; reason = '-WhatIf' }
            duration_seconds = [math]::Round(((Get-Date) - $script:Started).TotalSeconds, 3)
        } | ConvertTo-Json -Depth 6
        exit 0
    }

    $stopped = @()

    # Phase 1: stop Desktop first.  A running 2.6 Desktop restarts its sidecar
    # when the service stops, so the order matters.
    $desktopDeadline = (Get-Date).AddSeconds(5)
    while ($true) {
        $desktops = @(
            Get-PortableProcesses -Root $root |
                Where-Object { $script:DesktopProcessNames -contains $_.ProcessName }
        )
        if ($desktops.Count -eq 0) {
            break
        }
        foreach ($target in $desktops) {
            if (Stop-PortableProcess -Target $target) {
                if (-not ($stopped | Where-Object { $_.Id -eq $target.Id })) {
                    $stopped += [pscustomobject]@{
                        Id = $target.Id
                        ProcessName = $target.ProcessName
                        Path = $target.Path
                    }
                }
            }
        }
        if ((Get-Date) -ge $desktopDeadline) {
            Write-Warn 'Desktop processes still present after 5s; continuing with service stop and cleanup loop'
            break
        }
        Start-Sleep -Milliseconds 200
    }

    # Phase 2: graceful service stop after Desktop is gone (best effort).
    $serviceStop = Invoke-PortableServiceStop -Root $root

    # Phase 3: bounded cleanup. A Desktop/service can take a moment to spawn or
    # finish exiting, so require two consecutive empty scans before succeeding.
    $cleanupDeadline = (Get-Date).AddSeconds(15)
    $zeroStreak = 0
    $cleanupRounds = 0
    while ((Get-Date) -lt $cleanupDeadline) {
        $cleanupRounds++
        $current = @(Get-PortableProcesses -Root $root)
        if ($current.Count -eq 0) {
            $zeroStreak++
            if ($zeroStreak -ge 2) {
                break
            }
            Start-Sleep -Milliseconds 250
            continue
        }
        $zeroStreak = 0
        foreach ($target in $current) {
            if (Stop-PortableProcess -Target $target) {
                if (-not ($stopped | Where-Object { $_.Id -eq $target.Id })) {
                    $stopped += [pscustomobject]@{
                        Id = $target.Id
                        ProcessName = $target.ProcessName
                        Path = $target.Path
                    }
                }
            }
        }
        Start-Sleep -Milliseconds 200
    }

    $remaining = @(Get-PortableProcesses -Root $root)

    if ($remaining.Count -gt 0) {
        Write-Warn "processes still running under $root :"
        foreach ($item in $remaining) {
            Write-Warn ("  PID {0}  {1}  {2}" -f $item.Id, $item.ProcessName, $item.Path)
        }
        $script:ExitCode = 1
    }

    [ordered]@{
        status = if ($remaining.Count -eq 0) { 'stopped' } else { 'stopped-with-remaining' }
        portable_root = $root
        processes = @($initialTargets)
        stopped = @($stopped)
        remaining = @($remaining)
        service_stop = $serviceStop
        cleanup_rounds = $cleanupRounds
        duration_seconds = [math]::Round(((Get-Date) - $script:Started).TotalSeconds, 3)
    } | ConvertTo-Json -Depth 6
}
catch {
    Write-Host "[Stop-Portable] ERROR: $($_.Exception.Message)"
    $script:ExitCode = 1
}
exit $script:ExitCode
