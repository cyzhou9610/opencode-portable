#requires -Version 5.1
<#
.SYNOPSIS
    Upgrade the OpenCode Desktop 2.6 portable program files while keeping the portable data.

.DESCRIPTION
    Downloads/verifies the official OpenCode Desktop 2.6 installer, extracts its
    payload with the official installer's --stage mode (no 7-Zip, Node.js or
    asar patch needed), backs up the current program files, replaces the native
    2.6 program files (opencode-desktop.exe/dll are mapped to
    OpenCode-Desktop.exe/dll), removes legacy 2.5.1 Electron program files when
    present, writes VERSIONS.md and regenerates SHA256SUMS.txt.

    The portable data directory is never deleted or modified.  Running
    processes from the portable directory are detected and the upgrade is
    refused; this script never kills OpenCode processes.  If anything fails
    after the replacement starts, the program files are restored with robocopy
    from the backup (data\ and backup\ are excluded).

.PARAMETER Version
    Target version (default 2.6.7).

.PARAMETER Installer
    Optional local installer.  When omitted the official installer is downloaded.

.PARAMETER PortableRoot
    Portable root.  When omitted, the script resolves it from its own location:
    the parent of the script's tools directory (the portable root), or the
    OpenCode-Portable child of the project root when run from the project's
    tools directory.

.PARAMETER Force
    Upgrade even when the detected version already matches Version.
#>
[CmdletBinding()]
param(
    [Parameter()][string]$Version = '2.6.7',
    [Parameter()][string]$Installer,
    [Parameter()][string]$PortableRoot = $null,
    [Parameter()][switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:ReleaseBase = 'https://github.com/anomalyco/opencode/releases/download'
$script:InstallerUrlTemplate = 'https://opencode.ai/files/bin/{0}/opencode-desktop-win-x64.exe'
$script:InstallerFileName = 'opencode-desktop-win-x64.exe'
# Pinned SHA256 for the official win-x64 installer.  Other versions fall back
# to the SHA256SUMS asset published with the GitHub release.
$script:KnownInstallerHashes = @{
    '2.6.7' = 'a1c01f9824289eab1dbf34abcf0baf4c96d2bfcca121eb4f81ae53109b0c120c'
}
# Pinned source commit per release, matching maker\Make-Portable.ps1.
$script:PinnedSourceCommits = @{
    '2.6.7' = 'e78283a2217c8c7501c5b45a4687ab1781f8e8c2'
}
# Legacy 2.5.1 Electron program entries removed during upgrade.  Only these
# exact names are touched; data, backup, tools, docs and support files stay.
$script:LegacyElectronEntries = @(
    'resources',
    'locales',
    'chrome_100_percent.pak',
    'chrome_200_percent.pak',
    'd3dcompiler_47.dll',
    'dxcompiler.dll',
    'dxil.dll',
    'ffmpeg.dll',
    'icudtl.dat',
    'LICENSE.electron.txt',
    'LICENSES.chromium.html',
    'resources.pak',
    'snapshot_blob.bin',
    'v8_context_snapshot.bin',
    'vk_swiftshader.dll',
    'vk_swiftshader_icd.json',
    'vulkan-1.dll'
)
$script:Started = Get-Date
$script:BackupDir = $null
$script:TempRoot = $null
$script:ExitCode = 0

function Write-Step {
    param([string]$Message)
    Write-Host "[Update-Portable] $Message"
}

function Write-Warn {
    param([string]$Message)
    Write-Warning "[Update-Portable] $Message"
}

function Resolve-FullPath {
    param([string]$Path)
    return [System.IO.Path]::GetFullPath($Path)
}

function Get-Sha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-PortableVersion {
    param([string]$Root)
    $versionFile = Join-Path $Root 'opencode-cli.version'
    if (Test-Path -LiteralPath $versionFile -PathType Leaf) {
        return (Get-Content -LiteralPath $versionFile -Raw).Trim()
    }
    return $null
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
        if ($path.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            $found += [pscustomobject]@{
                Id = $item.Id
                ProcessName = $item.ProcessName
                Path = $path
            }
        }
    }
    return $found
}

function Assert-NoPortableProcesses {
    param([string]$Root)
    $running = @(Get-PortableProcesses -Root $Root)
    if ($running.Count -gt 0) {
        $details = ($running | ForEach-Object { "PID $($_.Id) $($_.ProcessName) $($_.Path)" }) -join '; '
        throw "portable OpenCode is running; close it before upgrading (processes are never killed): $details"
    }
}

function Save-Download {
    param([string]$Url, [string]$Destination)
    Write-Step "downloading $Url"
    $parent = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -TimeoutSec 1800
}

function Get-ExpectedInstallerHash {
    param([string]$TargetVersion, [string]$FileName)
    if ($script:KnownInstallerHashes.ContainsKey($TargetVersion)) {
        return ([string]$script:KnownInstallerHashes[$TargetVersion]).ToLowerInvariant()
    }
    $url = "$script:ReleaseBase/v$TargetVersion/SHA256SUMS"
    $sumsPath = Join-Path $env:TEMP "opencode-SHA256SUMS-$TargetVersion.txt"
    try {
        Save-Download -Url $url -Destination $sumsPath
    }
    catch {
        Write-Warn "could not download SHA256SUMS: $($_.Exception.Message)"
        return $null
    }
    $pattern = '^\s*([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($FileName) + '\s*$'
    foreach ($line in (Get-Content -LiteralPath $sumsPath)) {
        if ($line -match $pattern) {
            return $matches[1].ToLowerInvariant()
        }
    }
    Write-Warn "SHA256SUMS does not contain an entry for $FileName"
    return $null
}

function Expand-InstallerStage {
    param([string]$InstallerPath, [string]$TargetVersion, [string]$TempRoot)

    $stageTarget = Join-Path $TempRoot 'app'
    if (-not (Test-Path -LiteralPath $stageTarget)) {
        New-Item -ItemType Directory -Path $stageTarget -Force | Out-Null
    }
    Write-Step "staging official installer payload (--stage --dir) into $stageTarget ..."
    $process = Start-Process -FilePath $InstallerPath -ArgumentList @('--stage', '--dir', "`"$stageTarget`"") -Wait -PassThru -ErrorAction Stop
    if ($process.ExitCode -ne 0) {
        throw "installer --stage failed with exit code $($process.ExitCode)"
    }

    $leaf = Split-Path -Leaf $stageTarget
    $prestage = @(
        Get-ChildItem -LiteralPath $TempRoot -Force -Directory -Filter (".$leaf.prestage-*") -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending
    )
    if ($prestage.Count -eq 0) {
        throw "installer --stage did not create a .$leaf.prestage-* directory under $TempRoot"
    }
    $stagedDir = $prestage[0].FullName
    Write-Step "staged payload: $stagedDir"

    foreach ($name in @(
            'opencode-desktop.exe', 'opencode-desktop.dll', 'opencode-cli.exe', 'opencode-cli.version',
            'notification-icon.png', 'LICENSE', 'THIRD_PARTY_NOTICES.md'
        )) {
        $path = Join-Path $stagedDir $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "staged payload is missing $name : $stagedDir"
        }
        if ((Get-Item -LiteralPath $path).Length -le 0) {
            throw "staged file is empty: $path"
        }
    }
    $i18n = Join-Path $stagedDir 'i18n'
    if (-not (Test-Path -LiteralPath $i18n -PathType Container)) {
        throw "staged payload is missing i18n directory: $stagedDir"
    }

    $stagedVersion = (Get-Content -LiteralPath (Join-Path $stagedDir 'opencode-cli.version') -Raw).Trim()
    if ($stagedVersion -ne $TargetVersion) {
        throw "staged payload reports version '$stagedVersion', expected '$TargetVersion'"
    }

    # Sanity check the staged loader: --version must report the target version.
    $stagedExe = Join-Path $stagedDir 'opencode-desktop.exe'
    $stdout = Join-Path $TempRoot 'staged-version.out.txt'
    $stderr = Join-Path $TempRoot 'staged-version.err.txt'
    Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
    $versionProcess = Start-Process -FilePath $stagedExe -ArgumentList @('--version') -WorkingDirectory $stagedDir -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru -Wait -ErrorAction Stop
    $versionText = ''
    foreach ($file in @($stdout, $stderr)) {
        if (Test-Path -LiteralPath $file) {
            $versionText += [string](Get-Content -LiteralPath $file -Raw -ErrorAction SilentlyContinue) + "`n"
        }
    }
    $versionPattern = 'opencode-rune\s+' + [regex]::Escape($TargetVersion)
    if ($versionProcess.ExitCode -ne 0 -or $versionText -notmatch $versionPattern) {
        throw "staged opencode-desktop.exe --version did not report 'opencode-rune $TargetVersion' (exit $($versionProcess.ExitCode)): $($versionText.Trim())"
    }
    Write-Step ("staged payload OK: version={0}; {1}" -f $stagedVersion, (($versionText.Trim() -split "`r?`n")[0]))
    return $stagedDir
}

function Get-StagedProgramEntries {
    param([string]$StagedDir)
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($entry in @(Get-ChildItem -LiteralPath $StagedDir -Force | Sort-Object Name)) {
        $targetName = switch ($entry.Name) {
            'opencode-desktop.exe' { 'OpenCode-Desktop.exe' }
            'opencode-desktop.dll' { 'OpenCode-Desktop.dll' }
            default { $entry.Name }
        }
        $entries.Add([pscustomobject]@{
                Source = $entry.FullName
                TargetName = $targetName
                IsContainer = [bool]$entry.PSIsContainer
            })
    }
    return $entries.ToArray()
}

function Update-Sha256Sums {
    param([string]$Root)
    $rootFull = (Resolve-FullPath $Root).TrimEnd('\')
    $entries = @(Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force | Sort-Object FullName)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($file in $entries) {
        $relative = $file.FullName.Substring($rootFull.Length).TrimStart('\').Replace('\', '/')
        if ($relative -like 'data/*' -or $relative -like 'backup/*') {
            continue
        }
        if ($relative -eq 'SHA256SUMS.txt') {
            continue
        }
        if ($relative -like '*/__pycache__/*') {
            continue
        }
        if ($relative -like '__pycache__/*') {
            continue
        }
        if ($relative -like '*.pyc') {
            continue
        }
        $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToUpperInvariant()
        $lines.Add($hash + '  ' + $relative)
    }
    $sumsPath = Join-Path $rootFull 'SHA256SUMS.txt'
    [System.IO.File]::WriteAllLines(
        $sumsPath,
        [string[]]$lines.ToArray(),
        (New-Object System.Text.UTF8Encoding($false))
    )
    return $sumsPath
}

function Write-VersionsFile {
    param(
        [string]$Root,
        [string]$TargetVersion,
        [string]$InstallerPath,
        [string]$InstallerHash
    )
    $launcherPath = Join-Path $Root 'OpenCodeStart.exe'
    $desktopExe = Join-Path $Root 'OpenCode-Desktop.exe'
    $desktopDll = Join-Path $Root 'OpenCode-Desktop.dll'
    $cliExe = Join-Path $Root 'opencode-cli.exe'
    $cliVersion = (Get-Content -LiteralPath (Join-Path $Root 'opencode-cli.version') -Raw).Trim()
    $installer = Get-Item -LiteralPath $InstallerPath
    # Same canonical naming as maker\Make-Portable.ps1 writes for releases.
    $installerName = "opencode-desktop-win-x64-v$TargetVersion.exe"
    $installerUrl = $script:InstallerUrlTemplate -f $TargetVersion
    $sourceCommit = 'unknown'
    if ($script:PinnedSourceCommits.ContainsKey($TargetVersion)) {
        $sourceCommit = [string]$script:PinnedSourceCommits[$TargetVersion]
    }
    $buildDate = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# OpenCode Desktop Portable - Versions')
    $lines.Add('')
    $lines.Add("Build date: $buildDate")
    $lines.Add('')
    $lines.Add('## OpenCode Desktop')
    $lines.Add('')
    $lines.Add('| Item | Value |')
    $lines.Add('| --- | --- |')
    $lines.Add("| Version | $TargetVersion |")
    $lines.Add("| Source commit | ``$sourceCommit`` |")
    $lines.Add("| Installer | ``$installerName`` |")
    $lines.Add("| Installer URL | $installerUrl |")
    $lines.Add("| Installer SHA256 | ``$($InstallerHash.ToUpperInvariant())`` |")
    $lines.Add("| Installer size | $($installer.Length) bytes |")
    $lines.Add("| opencode-cli.version | $cliVersion |")
    foreach ($item in @(
            @{ Name = 'OpenCode-Desktop.exe'; Path = $desktopExe },
            @{ Name = 'OpenCode-Desktop.dll'; Path = $desktopDll },
            @{ Name = 'opencode-cli.exe'; Path = $cliExe }
        )) {
        if (Test-Path -LiteralPath $item.Path -PathType Leaf) {
            $lines.Add("| $($item.Name) SHA256 | ``$((Get-Sha256 -Path $item.Path).ToUpperInvariant())`` |")
            $lines.Add("| $($item.Name) size | $((Get-Item -LiteralPath $item.Path).Length) bytes |")
        }
    }
    $lines.Add('| Portable launcher | OpenCodeStart.exe (Go, windowsgui) |')
    if (Test-Path -LiteralPath $launcherPath -PathType Leaf) {
        $lines.Add("| Launcher SHA256 | ``$((Get-Sha256 -Path $launcherPath).ToUpperInvariant())`` |")
        $lines.Add("| Launcher size | $((Get-Item -LiteralPath $launcherPath).Length) bytes |")
    }
    $lines.Add('')
    $lines.Add('## Notes')
    $lines.Add('')
    $lines.Add("- Official OpenCode Desktop $TargetVersion Windows x64 build: native Rust desktop app (OpenCode-Desktop.exe loads OpenCode-Desktop.dll) with the bundled opencode-cli.exe sidecar.")
    $lines.Add('- Official files are only renamed: opencode-desktop.exe -> OpenCode-Desktop.exe and opencode-desktop.dll -> OpenCode-Desktop.dll. No asar patch, no Electron files.')
    $lines.Add('- Data is redirected into this directory with RUNE_DIRS_ROOT, XDG_* / OPENCODE_CONFIG_DIR, portable USERPROFILE/HOME/APPDATA/LOCALAPPDATA and TEMP/TMP/TMPDIR.')
    $lines.Add('- The launcher selects a service port in 28895-28995 (never the installed app default 28894) and writes data\config\opencode\service.json.')
    $lines.Add('- Automatic updates are disabled (RUNE_DIRS_ROOT disables the updater; OPENCODE_DISABLE_AUTOUPDATE=1 is also set).')
    $lines.Add('- On first start the app copies the bundled CLI to data\rune\data\rune-opencode\cli\<version>-x64-<fingerprint>\ and downloads the browser engine on demand into data\rune\state\co.anomaly.opencode\browser-engine.')
    $lines.Add('- Stop with Stop-OpenCode.bat / tools\Stop-Portable.ps1; restart with Restart-OpenCode.bat; update with tools\Update-Portable.ps1 (or the repo root install.bat -Force).')
    $path = Join-Path $Root 'VERSIONS.md'
    [System.IO.File]::WriteAllLines($path, [string[]]$lines.ToArray(), (New-Object System.Text.UTF8Encoding($false)))
    return $path
}

function Restore-ProgramBackup {
    param([string]$Root, [string]$BackupDir)
    $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
    if (-not (Test-Path -LiteralPath $robocopy)) {
        return $false
    }
    Write-Warn "attempting automatic rollback from $BackupDir"
    & $robocopy $BackupDir $Root /MIR /XJ /XD (Join-Path $Root 'data') (Join-Path $Root 'backup') /NFL /NDL /NJH /NJS /NP
    return ($LASTEXITCODE -lt 8)
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

try {
    if ($Version -notmatch '^[0-9A-Za-z][0-9A-Za-z._-]*$') {
        throw "invalid version string: $Version"
    }
    if ([string]::IsNullOrWhiteSpace($PortableRoot)) {
        if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) {
            throw 'cannot determine portable root because PSScriptRoot is empty; pass -PortableRoot'
        }
        $candidate = Split-Path -Parent $PSScriptRoot
        if (Test-Path -LiteralPath (Join-Path $candidate 'OpenCode-Desktop.exe')) {
            $PortableRoot = $candidate
        }
        elseif (Test-Path -LiteralPath (Join-Path $candidate 'OpenCode-Portable\OpenCode-Desktop.exe')) {
            $PortableRoot = Join-Path $candidate 'OpenCode-Portable'
        }
        else {
            throw "cannot locate OpenCode-Portable root from '$PSScriptRoot'; pass -PortableRoot <path>"
        }
        Write-Step "portable root resolved from script location: $PortableRoot"
    }
    $PortableRoot = Resolve-FullPath $PortableRoot
    if (-not (Test-Path -LiteralPath $PortableRoot -PathType Container)) {
        throw "portable root not found: $PortableRoot"
    }
    $missing = @()
    foreach ($name in @('OpenCode-Desktop.exe', 'OpenCode-Desktop.dll', 'opencode-cli.version')) {
        if (-not (Test-Path -LiteralPath (Join-Path $PortableRoot $name) -PathType Leaf)) {
            $missing += $name
        }
    }
    if ($missing.Count -gt 0) {
        throw "does not look like an OpenCode Desktop 2.6 portable root (missing: $($missing -join ', ')): $PortableRoot"
    }
    $launcher = Join-Path $PortableRoot 'OpenCodeStart.exe'
    if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
        $launcher = $null
    }

    Assert-NoPortableProcesses -Root $PortableRoot

    $oldVersion = Get-PortableVersion -Root $PortableRoot
    if (-not $oldVersion) {
        $oldVersion = 'unknown'
    }
    Write-Step "current version: $oldVersion; target version: $Version"
    if ($oldVersion -eq $Version -and -not $Force) {
        [ordered]@{
            status = 'up-to-date'
            version = $Version
            portable_root = $PortableRoot
            duration_seconds = [math]::Round(((Get-Date) - $script:Started).TotalSeconds, 3)
        } | ConvertTo-Json -Depth 5
        exit 0
    }

    $expectedHash = Get-ExpectedInstallerHash -TargetVersion $Version -FileName $script:InstallerFileName
    if ([string]::IsNullOrWhiteSpace($Installer)) {
        if (-not $expectedHash) {
            throw 'SHA256SUMS could not be fetched or has no win-x64 entry; pass -Installer <path> to use a local installer.'
        }
        $downloadDir = Join-Path $env:TEMP "opencode-update-$Version"
        $downloaded = Join-Path $downloadDir $script:InstallerFileName
        if ((Test-Path -LiteralPath $downloaded) -and ((Get-Sha256 -Path $downloaded) -eq $expectedHash)) {
            Write-Step "reusing verified installer $downloaded"
        }
        else {
            Save-Download -Url ($script:InstallerUrlTemplate -f $Version) -Destination $downloaded
        }
        $Installer = $downloaded
    }
    else {
        $Installer = Resolve-FullPath $Installer
        if (-not (Test-Path -LiteralPath $Installer -PathType Leaf)) {
            throw "installer not found: $Installer"
        }
    }

    $actualHash = Get-Sha256 -Path $Installer
    if ($expectedHash) {
        if ($actualHash -ne $expectedHash) {
            throw "installer SHA256 mismatch: expected $expectedHash, got $actualHash"
        }
        Write-Step "installer SHA256 verified: $actualHash"
    }
    else {
        Write-Warn "official SHA256SUMS unavailable; using local installer without external verification (sha256=$actualHash)"
    }

    $safeVersion = $Version -replace '[^0-9A-Za-z._-]', '_'
    $script:TempRoot = Join-Path $env:TEMP ("opencode-update-{0}-{1}" -f $safeVersion, ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null

    $stagedDir = Expand-InstallerStage -InstallerPath $Installer -TargetVersion $Version -TempRoot $script:TempRoot

    Assert-NoPortableProcesses -Root $PortableRoot

    # --- backup current program files (everything except data and backup) ---
    $safeOldVersion = $oldVersion -replace '[^0-9A-Za-z._-]', '_'
    $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
    $backupBase = Join-Path $PortableRoot "backup\program-$safeOldVersion-$stamp"
    $script:BackupDir = $backupBase
    $suffix = 2
    while (Test-Path -LiteralPath $script:BackupDir) {
        $script:BackupDir = "$backupBase-$suffix"
        $suffix++
    }
    New-Item -ItemType Directory -Path $script:BackupDir -Force | Out-Null
    $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
    if (-not (Test-Path -LiteralPath $robocopy)) {
        throw 'robocopy.exe not found'
    }
    Write-Step "backing up program files to $($script:BackupDir)"
    & $robocopy $PortableRoot $script:BackupDir /E /XJ /XD (Join-Path $PortableRoot 'data') (Join-Path $PortableRoot 'backup') /NFL /NDL /NJH /NJS /NP
    if ($LASTEXITCODE -ge 8) {
        throw "robocopy backup failed with exit code $LASTEXITCODE"
    }
    foreach ($name in @('OpenCode-Desktop.exe', 'OpenCode-Desktop.dll', 'opencode-cli.exe')) {
        if (-not (Test-Path -LiteralPath (Join-Path $script:BackupDir $name) -PathType Leaf)) {
            throw "backup is missing $name : $($script:BackupDir)"
        }
    }

    $launcherHashBefore = $null
    if ($launcher) {
        $launcherHashBefore = Get-Sha256 -Path $launcher
    }
    $dataDir = Join-Path $PortableRoot 'data'
    $legacyRemoved = New-Object System.Collections.Generic.List[string]
    $fileHashes = [ordered]@{}
    $fileSizes = [ordered]@{}
    $versionsPath = $null
    $sumsPath = $null

    # --- replace program files, with automatic rollback on failure ---
    try {
        $stagedEntries = @(Get-StagedProgramEntries -StagedDir $stagedDir)
        foreach ($entry in $stagedEntries) {
            $targetPath = Join-Path $PortableRoot $entry.TargetName
            if (Test-Path -LiteralPath $targetPath) {
                Remove-Item -LiteralPath $targetPath -Recurse -Force
            }
            if ($entry.IsContainer) {
                Copy-Item -LiteralPath $entry.Source -Destination $targetPath -Recurse -Force
            }
            else {
                Copy-Item -LiteralPath $entry.Source -Destination $targetPath -Force
            }
        }

        # Remove leftover 2.5.1 Electron program files (never data/backup/tools/docs).
        foreach ($legacy in $script:LegacyElectronEntries) {
            $legacyPath = Join-Path $PortableRoot $legacy
            if (Test-Path -LiteralPath $legacyPath) {
                Remove-Item -LiteralPath $legacyPath -Recurse -Force
                $legacyRemoved.Add($legacy)
            }
        }

        # Verify the installed program files are byte-identical to the staged payload.
        foreach ($pair in @(
                @{ Installed = 'OpenCode-Desktop.exe'; Staged = 'opencode-desktop.exe' },
                @{ Installed = 'OpenCode-Desktop.dll'; Staged = 'opencode-desktop.dll' },
                @{ Installed = 'opencode-cli.exe'; Staged = 'opencode-cli.exe' }
            )) {
            $target = Join-Path $PortableRoot $pair.Installed
            $staged = Join-Path $stagedDir $pair.Staged
            if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
                throw "new program file missing after replacement: $target"
            }
            $targetHash = Get-Sha256 -Path $target
            $stagedHash = Get-Sha256 -Path $staged
            if ($targetHash -ne $stagedHash) {
                throw "hash mismatch after replacement: $target ($targetHash != $stagedHash)"
            }
            $fileHashes[$pair.Installed] = $targetHash
            $fileSizes[$pair.Installed] = (Get-Item -LiteralPath $target).Length
        }

        $installedVersion = Get-PortableVersion -Root $PortableRoot
        if ($installedVersion -ne $Version) {
            throw "installed version '$installedVersion' does not match '$Version'"
        }
        if ($launcherHashBefore) {
            $launcherHashAfter = Get-Sha256 -Path $launcher
            if ($launcherHashAfter -ne $launcherHashBefore) {
                throw "portable launcher $(Split-Path -Leaf $launcher) changed during the upgrade"
            }
        }
        if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) {
            throw 'portable data directory disappeared during the upgrade'
        }
        if (Test-Path -LiteralPath (Join-Path $PortableRoot 'resources\app.asar')) {
            throw 'legacy resources\app.asar still present after cleanup'
        }

        $versionsPath = Write-VersionsFile -Root $PortableRoot -TargetVersion $Version -InstallerPath $Installer -InstallerHash $actualHash
        $sumsPath = Update-Sha256Sums -Root $PortableRoot
        $expectedLine = (([string]$fileHashes['OpenCode-Desktop.exe']).ToUpperInvariant() + '  OpenCode-Desktop.exe')
        $sumsLines = @(Get-Content -LiteralPath $sumsPath)
        if (-not ($sumsLines -contains $expectedLine)) {
            throw "SHA256SUMS.txt does not list the installed OpenCode-Desktop.exe hash"
        }
        Write-Step "regenerated $sumsPath"
    }
    catch {
        Write-Warn "replacement failed: $($_.Exception.Message)"
        $restored = Restore-ProgramBackup -Root $PortableRoot -BackupDir $script:BackupDir
        if ($restored) {
            Write-Warn 'automatic rollback completed'
        }
        else {
            Write-Warn 'automatic rollback failed; restore manually with:'
            Write-Host "robocopy `"$($script:BackupDir)`" `"$PortableRoot`" /MIR /XJ /XD `"$dataDir`" `"$(Join-Path $PortableRoot 'backup')`""
        }
        throw
    }

    [ordered]@{
        status = 'ok'
        previous_version = $oldVersion
        version = $Version
        portable_root = $PortableRoot
        installer = $Installer
        installer_sha256 = $actualHash
        backup_path = $script:BackupDir
        staged_payload = $stagedDir
        legacy_electron_removed = @($legacyRemoved.ToArray())
        launcher_preserved = [bool]$launcherHashBefore
        launcher_sha256 = $launcherHashBefore
        program_files = [ordered]@{
            'OpenCode-Desktop.exe' = [ordered]@{ sha256 = $fileHashes['OpenCode-Desktop.exe']; size = $fileSizes['OpenCode-Desktop.exe'] }
            'OpenCode-Desktop.dll' = [ordered]@{ sha256 = $fileHashes['OpenCode-Desktop.dll']; size = $fileSizes['OpenCode-Desktop.dll'] }
            'opencode-cli.exe' = [ordered]@{ sha256 = $fileHashes['opencode-cli.exe']; size = $fileSizes['opencode-cli.exe'] }
        }
        versions_md = $versionsPath
        sha256sums = $sumsPath
        duration_seconds = [math]::Round(((Get-Date) - $script:Started).TotalSeconds, 3)
    } | ConvertTo-Json -Depth 6
}
catch {
    Write-Host "[Update-Portable] ERROR: $($_.Exception.Message)"
    if ($script:BackupDir -and (Test-Path -LiteralPath $script:BackupDir)) {
        $dataDir = Join-Path $PortableRoot 'data'
        Write-Host "[Update-Portable] backup kept at: $($script:BackupDir)"
        Write-Host "[Update-Portable] manual restore: robocopy `"$($script:BackupDir)`" `"$PortableRoot`" /MIR /XJ /XD `"$dataDir`" `"$(Join-Path $PortableRoot 'backup')`""
    }
    $script:ExitCode = 1
}
finally {
    if ($script:TempRoot -and (Test-Path -LiteralPath $script:TempRoot) -and $script:ExitCode -eq 0) {
        Remove-Item -LiteralPath $script:TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    elseif ($script:TempRoot) {
        Write-Host "[Update-Portable] extracted files kept for diagnostics: $($script:TempRoot)"
    }
}
exit $script:ExitCode
