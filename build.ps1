#requires -Version 5.1
<#
.SYNOPSIS
    Build the OpenCode Desktop 2.6.7 Windows portable directory.

.DESCRIPTION
    Steps:
      1. Build the Go portable launcher from PortableLauncher\
         (build\OpenCodeStart-2.6.7.exe).
      2. Delegate packaging to maker\Make-Portable.ps1 with -Version 2.6.7:
         the official desktop ZIP (opencode-desktop-win-x64-v2.6.7.zip) is
         extracted directly with .NET ZipFile (no installer/setup executable is
         run; no 7-Zip, no Node.js/asar patch), official files are copied and
         renamed (opencode-desktop.exe/dll -> OpenCode-Desktop.exe/dll), support
         files and the data skeleton are added, optional -DataFrom data is
         migrated, then VERSIONS.md and SHA256SUMS.txt are generated.

    PowerShell only. No 7-Zip, Node.js, Bun, Python or Go is needed at runtime;
    Go is only needed to build the launcher from source.

    The default desktop ZIP is build\downloads\opencode-desktop-win-x64-v2.6.7.zip
    when present; otherwise the maker downloads and verifies the official ZIP
    from opencode.ai. An explicit -Zip overrides it.

.PARAMETER PortableDir
    Destination directory. Relative paths are resolved against the repository
    root. Default: OpenCode-Portable (the default output also updates the
    repository root VERSIONS.md).

.PARAMETER DataFrom
    Existing portable root (2.5.1 or 2.6) whose data\config and data\data are
    copied into the new portable output.

.PARAMETER Force
    Allow an existing PortableDir. Program/support files are refreshed while
    data and backup are preserved (existing data is backed up first when
    -DataFrom is also given).

.PARAMETER Zip
    Optional local official desktop ZIP. Defaults to
    build\downloads\opencode-desktop-win-x64-v2.6.7.zip when that file exists.

.PARAMETER Launch
    Start OpenCodeStart.exe after a successful build (default: do not launch).

.PARAMETER NoLaunch
    Accepted for symmetry with Make-Portable.ps1; builds never launch unless
    -Launch is passed.

.PARAMETER ForceExtract
    Obsolete 2.5.1 parameter; accepted for compatibility and ignored.

.PARAMETER SkipAsarCheck
    Obsolete 2.5.1 parameter; accepted for compatibility and ignored.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 `
      -PortableDir OpenCode-Portable -DataFrom backup\OpenCode-Portable-2.5.1
#>
[CmdletBinding()]
param(
    [string]$PortableDir,
    [string]$DataFrom,
    [switch]$Force,
    [string]$Zip,
    [switch]$Launch,
    [switch]$NoLaunch,
    [switch]$ForceExtract,
    [switch]$SkipAsarCheck
)

$ErrorActionPreference = 'Stop'
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
}
catch {
}

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$BuildDir = Join-Path $Root 'build'
$LauncherDir = Join-Path $Root 'PortableLauncher'
$MakerScript = Join-Path $Root 'maker\Make-Portable.ps1'
$Version = '2.6.7'
$LauncherPath = Join-Path $BuildDir "OpenCodeStart-$Version.exe"
$DefaultZip = Join-Path $BuildDir "downloads\opencode-desktop-win-x64-v$Version.zip"

function Write-Step([string]$Message) {
    Write-Host ''
    Write-Host "== $Message =="
}

if ($ForceExtract) {
    Write-Warning '-ForceExtract is obsolete (2.6 extracts the official desktop ZIP directly); ignored.'
}
if ($SkipAsarCheck) {
    Write-Warning '-SkipAsarCheck is obsolete (2.6 has no app.asar); ignored.'
}

if (-not (Test-Path -LiteralPath $MakerScript -PathType Leaf)) {
    Write-Host "ERROR: maker script not found: $MakerScript"
    exit 1
}
if (-not (Test-Path -LiteralPath $LauncherDir -PathType Container)) {
    Write-Host "ERROR: launcher source directory not found: $LauncherDir"
    exit 1
}

if (-not $PortableDir) {
    $PortableDir = 'OpenCode-Portable'
}
if (-not [System.IO.Path]::IsPathRooted($PortableDir)) {
    $PortableDir = Join-Path $Root $PortableDir
}
$PortableDir = [System.IO.Path]::GetFullPath($PortableDir)

$ResolvedDataFrom = $null
if ($DataFrom) {
    if ([System.IO.Path]::IsPathRooted($DataFrom)) {
        $ResolvedDataFrom = [System.IO.Path]::GetFullPath($DataFrom)
    }
    else {
        $fromCwd = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $DataFrom))
        $fromRoot = [System.IO.Path]::GetFullPath((Join-Path $Root $DataFrom))
        if (Test-Path -LiteralPath $fromCwd) { $ResolvedDataFrom = $fromCwd }
        elseif (Test-Path -LiteralPath $fromRoot) { $ResolvedDataFrom = $fromRoot }
        else { $ResolvedDataFrom = $fromCwd }
    }
    if (-not (Test-Path -LiteralPath $ResolvedDataFrom -PathType Container)) {
        Write-Host "ERROR: -DataFrom directory not found: $ResolvedDataFrom"
        exit 1
    }
}

$ResolvedZip = $null
if ($Zip) {
    if ([System.IO.Path]::IsPathRooted($Zip)) {
        $ResolvedZip = [System.IO.Path]::GetFullPath($Zip)
    }
    else {
        $fromCwd = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Zip))
        $fromRoot = [System.IO.Path]::GetFullPath((Join-Path $Root $Zip))
        if (Test-Path -LiteralPath $fromCwd) { $ResolvedZip = $fromCwd }
        elseif (Test-Path -LiteralPath $fromRoot) { $ResolvedZip = $fromRoot }
        else { $ResolvedZip = $fromCwd }
    }
    if (-not (Test-Path -LiteralPath $ResolvedZip -PathType Leaf)) {
        Write-Host "ERROR: desktop ZIP not found: $ResolvedZip"
        exit 1
    }
}
elseif (Test-Path -LiteralPath $DefaultZip -PathType Leaf) {
    $ResolvedZip = $DefaultZip
}

Write-Step "1/2 build portable launcher ($Version)"
if (-not (Test-Path -LiteralPath $BuildDir -PathType Container)) {
    New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
}
$launcherBuild = Join-Path $LauncherDir 'build.ps1'
if (-not (Test-Path -LiteralPath $launcherBuild -PathType Leaf)) {
    Write-Host "ERROR: launcher build script not found: $launcherBuild"
    exit 1
}
& $launcherBuild -OutputPath $LauncherPath
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)) {
    Write-Host "ERROR: launcher build failed (exit $LASTEXITCODE)"
    exit 1
}
$launcherHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $LauncherPath).Hash.ToUpperInvariant()
Write-Host "Launcher: $LauncherPath ($((Get-Item -LiteralPath $LauncherPath).Length) bytes)"
Write-Host "Launcher SHA256: $launcherHash"

Write-Step "2/2 package portable directory ($Version)"
$makerArgs = @(
    '-NoProfile',
    '-ExecutionPolicy', 'Bypass',
    '-File', $MakerScript,
    '-Version', $Version,
    '-OutputDir', $PortableDir,
    '-Launcher', $LauncherPath,
    '-NoLaunch'
)
if ($ResolvedZip) {
    $makerArgs += @('-Zip', $ResolvedZip)
}
if ($ResolvedDataFrom) {
    $makerArgs += @('-DataFrom', $ResolvedDataFrom)
}
if ($Force) {
    $makerArgs += '-Force'
}

$powershellExe = Join-Path $PSHOME 'powershell.exe'
if (-not (Test-Path -LiteralPath $powershellExe -PathType Leaf)) {
    $powershellExe = 'powershell.exe'
}
$global:LASTEXITCODE = 0
& $powershellExe @makerArgs
$makerExit = $LASTEXITCODE
if ($makerExit -ne 0) {
    Write-Host "ERROR: maker failed with exit code $makerExit"
    exit $makerExit
}

$defaultPortableDir = [System.IO.Path]::GetFullPath((Join-Path $Root 'OpenCode-Portable'))
if ([string]::Equals($PortableDir.TrimEnd('\'), $defaultPortableDir.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
    $portableVersions = Join-Path $PortableDir 'VERSIONS.md'
    if (Test-Path -LiteralPath $portableVersions -PathType Leaf) {
        Copy-Item -LiteralPath $portableVersions -Destination (Join-Path $Root 'VERSIONS.md') -Force
        Write-Host "Repo VERSIONS.md updated: $(Join-Path $Root 'VERSIONS.md')"
    }
}

if ($Launch -and -not $NoLaunch) {
    Write-Step 'launch portable package'
    Start-Process -FilePath (Join-Path $PortableDir 'OpenCodeStart.exe') -WorkingDirectory $PortableDir | Out-Null
}

Write-Host ''
Write-Host 'Build completed successfully.'
Write-Host "Portable directory: $PortableDir"
Write-Host "Version: $Version"
Write-Host "Launcher SHA256: $launcherHash"
exit 0
