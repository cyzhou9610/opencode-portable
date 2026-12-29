#requires -Version 5.1
<#
.SYNOPSIS
    Start OpenCode Portable, or restart it gracefully when it is already running.

.DESCRIPTION
    Resolves one portable root (or takes -PortableRoot).  If no
    OpenCode-Desktop.exe / opencode-desktop.exe / opencode-cli.exe process is
    running under that root, starts <root>\OpenCodeStart.exe directly.  If a
    process is running, asks Stop-Portable.ps1 (in the same tools directory)
    to save and exit gracefully in a child PowerShell process, waits for it,
    verifies that no process remains under the root, and only then starts
    OpenCodeStart.exe again.  If stopping fails, no second instance is started.

.PARAMETER PortableRoot
    Portable root.  When omitted, the parent of the script's tools directory
    is used when it contains OpenCode-Desktop.exe; otherwise the
    OpenCode-Portable child of the project root is used.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Restart-Portable.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Restart-Portable.ps1 -PortableRoot D:\OpenCode-Portable
#>
[CmdletBinding()]
param(
    [Parameter()][string]$PortableRoot = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Use the default OEM console code page (CP936 on Chinese Windows) so both
# real-console text and redirected output match the default cmd.exe console.
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
}
catch {
}

$script:DesktopProcessNames = @('OpenCode-Desktop', 'opencode-desktop')
$script:PortableProcessNames = @('OpenCode-Desktop', 'opencode-desktop', 'opencode-cli')

function Write-Step {
    param([string]$Message)
    Write-Host "[Restart-Portable] $Message"
}

function Resolve-FullPath {
    param([string]$Path)
    $full = [System.IO.Path]::GetFullPath($Path)
    if ($full.Length -gt 3) {
        $full = $full.TrimEnd('\')
    }
    return $full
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

function Start-PortableApp {
    param([string]$Root)
    $exe = Join-Path $Root 'OpenCodeStart.exe'
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw "OpenCodeStart.exe not found: $exe"
    }
    Start-Process -FilePath $exe -WorkingDirectory $Root | Out-Null
}

try {
    $root = Resolve-PortableRoot -Root $PortableRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "portable root not found: $root"
    }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'OpenCodeStart.exe') -PathType Leaf)) {
        throw "does not look like an OpenCode-Portable root (OpenCodeStart.exe missing): $root"
    }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'OpenCode-Desktop.exe') -PathType Leaf)) {
        throw "does not look like an OpenCode-Portable root (OpenCode-Desktop.exe missing): $root"
    }
    Write-Step "portable root: $root"

    $running = @(Get-PortableProcesses -Root $root)
    if ($running.Count -eq 0) {
        Write-Step '未检测到正在运行的实例，直接启动 OpenCodeStart.exe ...'
        Start-PortableApp -Root $root
        Write-Step '已启动。'
        exit 0
    }

    Write-Step "检测到正在运行的实例（$($running.Count) 个进程），正在保存并退出 ..."
    foreach ($item in $running) {
        Write-Host ("  PID {0}  {1}  {2}" -f $item.Id, $item.ProcessName, $item.Path)
    }

    $stopScript = Join-Path $PSScriptRoot 'Stop-Portable.ps1'
    if (-not (Test-Path -LiteralPath $stopScript -PathType Leaf)) {
        throw "Stop-Portable.ps1 not found: $stopScript"
    }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps -PathType Leaf)) {
        $ps = 'powershell'
    }

    # Run Stop-Portable.ps1 in a child PowerShell process: that script ends
    # with `exit`, which must not terminate this restart script.  Its verbose
    # JSON output is captured to temp files and only shown when stopping fails.
    $token = [guid]::NewGuid().ToString('N')
    $tmpOut = Join-Path ([System.IO.Path]::GetTempPath()) "opencode-restart-stop-$token.out.txt"
    $tmpErr = Join-Path ([System.IO.Path]::GetTempPath()) "opencode-restart-stop-$token.err.txt"
    $stopCode = 1
    try {
        $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -PortableRoot "{1}"' -f $stopScript, $root
        $proc = Start-Process -FilePath $ps -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr -ErrorAction Stop
        $stopCode = $proc.ExitCode
    }
    finally {
        if ($stopCode -ne 0) {
            $shown = @()
            foreach ($logPath in @($tmpOut, $tmpErr)) {
                if (Test-Path -LiteralPath $logPath) {
                    $lines = @(Get-Content -LiteralPath $logPath -ErrorAction SilentlyContinue)
                    $shown += @($lines | Where-Object { $_ -match '^\[Stop-Portable\]' } | Select-Object -Last 12)
                    if ($shown.Count -eq 0) {
                        $shown += @($lines | Select-Object -Last 8)
                    }
                }
            }
            foreach ($line in $shown) {
                if ($line) { Write-Host "  $line" }
            }
        }
        foreach ($logPath in @($tmpOut, $tmpErr)) {
            if (Test-Path -LiteralPath $logPath) {
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
            }
        }
    }

    $remaining = @(Get-PortableProcesses -Root $root)
    if ($stopCode -ne 0 -or $remaining.Count -gt 0) {
        Write-Host "[Restart-Portable] ERROR: 旧实例未能正常保存退出（Stop-Portable 退出码 $stopCode，剩余 $($remaining.Count) 个进程），已中止，不启动新实例。"
        exit 1
    }

    Write-Step '旧实例已保存并退出，正在重新启动 OpenCodeStart.exe ...'
    Start-PortableApp -Root $root
    Write-Step '重启完成。'
    exit 0
}
catch {
    Write-Host "[Restart-Portable] ERROR: $($_.Exception.Message)"
    exit 1
}
