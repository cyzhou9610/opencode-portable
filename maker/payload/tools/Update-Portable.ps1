#requires -Version 5.1
<#
.SYNOPSIS
    Upgrade the OpenCode-Portable program files while keeping the portable data.

.DESCRIPTION
    Downloads/verifies the official OpenCode Desktop installer, extracts it with
    7-Zip, backs up the current program files, replaces the Electron program
    files, removes resources\app-update.yml (portable builds are upgraded by this
    script, not by the Electron updater) and regenerates SHA256SUMS.txt.

    The portable data directory is never deleted or modified.  Running
    processes from the portable directory are detected and the upgrade is
    refused; this script never kills OpenCode processes.

.PARAMETER Version
    Target version (default 2.5.1).

.PARAMETER Installer
    Optional local installer.  When omitted the official installer URL is used.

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
    [Parameter()][string]$Version = '2.5.1',
    [Parameter()][string]$Installer,
    [Parameter()][string]$PortableRoot = $null,
    [Parameter()][switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:ReleaseBase = 'https://github.com/anomalyco/opencode/releases/download'
$script:InstallerUrlTemplate = 'https://opencode.ai/files/bin/{0}/opencode-desktop-win-x64.exe'
# Pinned hashes used when SHA256SUMS cannot be fetched. 2.5.1 hash supplied by the user.
$script:KnownInstallerHashes = @{
    '2.5.1' = '439babeeb4c62cb9e468f96281835ceea975d2d6f99c13f3337f72197b90ce45'
}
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
    $versionFile = Join-Path $Root 'resources\opencode-cli.version'
    if (Test-Path -LiteralPath $versionFile) {
        return (Get-Content -LiteralPath $versionFile -Raw).Trim()
    }
    $desktop = Join-Path $Root 'OpenCode-Desktop.exe'
    if (Test-Path -LiteralPath $desktop) {
        return (Get-Item -LiteralPath $desktop).VersionInfo.ProductVersion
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

function Find-SevenZip {
    param([string]$Root)
    $candidates = @(
        (Join-Path $Root 'build\tools\7z.exe'),
        (Join-Path $Root 'tools\7z.exe'),
        (Join-Path $PSScriptRoot '7z.exe'),
        (Join-Path $PSScriptRoot '..\build\tools\7z.exe'),
        (Join-Path $PSScriptRoot '..\..\build\tools\7z.exe'),
        (Join-Path $env:ProgramFiles '7-Zip\7z.exe')
    )
    foreach ($candidate in $candidates) {
        try {
            $full = Resolve-FullPath $candidate
        }
        catch {
            continue
        }
        if (Test-Path -LiteralPath $full) {
            return $full
        }
    }
    $command = Get-Command '7z.exe' -ErrorAction SilentlyContinue
    if ($null -ne $command -and $command.Source) {
        return $command.Source
    }
    throw '7z.exe not found. Expected build\tools\7z.exe below the portable root.'
}

function Find-AsarPatchScript {
    param([string]$Root)
    $candidates = @(
        (Join-Path $PSScriptRoot 'patch-asar.js'),
        (Join-Path $Root 'tools\patch-asar.js'),
        (Join-Path $PSScriptRoot '..\build\patch-asar.js')
    )
    foreach ($candidate in $candidates) {
        try {
            $full = Resolve-FullPath $candidate
        }
        catch {
            continue
        }
        if (Test-Path -LiteralPath $full) {
            return $full
        }
    }
    throw 'patch-asar.js not found. Expected tools\patch-asar.js next to this script or below the portable root.'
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
    $pinned = $null
    if ($script:KnownInstallerHashes.ContainsKey($TargetVersion)) {
        $pinned = $script:KnownInstallerHashes[$TargetVersion]
    }
    $url = "$script:ReleaseBase/v$TargetVersion/SHA256SUMS"
    $sumsPath = Join-Path $env:TEMP "opencode-SHA256SUMS-$TargetVersion.txt"
    try {
        Save-Download -Url $url -Destination $sumsPath
    }
    catch {
        if ($pinned) {
            Write-Warn "could not download SHA256SUMS; using pinned SHA256 for ${TargetVersion}: $pinned"
            return $pinned
        }
        Write-Warn "could not download SHA256SUMS: $($_.Exception.Message)"
        return $null
    }
    $pattern = '^\s*([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($FileName) + '\s*$'
    foreach ($line in (Get-Content -LiteralPath $sumsPath)) {
        if ($line -match $pattern) {
            return $matches[1].ToLowerInvariant()
        }
    }
    if ($pinned) {
        Write-Warn "SHA256SUMS has no $FileName entry; using pinned SHA256 for ${TargetVersion}: $pinned"
        return $pinned
    }
    Write-Warn "SHA256SUMS does not contain an entry for $FileName"
    return $null
}

function Invoke-SevenZip {
    param([string]$SevenZip, [string[]]$Arguments)
    & $SevenZip @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "7-Zip failed with exit code $LASTEXITCODE"
    }
}

function Get-ProgramEntries {
    param([string]$NewApp)
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($fixed in @(
            'OpenCode-Desktop.exe', 'resources', 'locales',
            'chrome_100_percent.pak', 'chrome_200_percent.pak',
            'd3dcompiler_47.dll', 'dxcompiler.dll', 'dxil.dll', 'ffmpeg.dll',
            'icudtl.dat', 'LICENSE.electron.txt', 'LICENSES.chromium.html',
            'resources.pak', 'snapshot_blob.bin', 'v8_context_snapshot.bin',
            'vk_swiftshader.dll', 'vk_swiftshader_icd.json', 'vulkan-1.dll'
        )) {
        if (-not $names.Contains($fixed)) {
            $names.Add($fixed)
        }
    }
    foreach ($entry in @(Get-ChildItem -LiteralPath $NewApp -Force)) {
        if ($entry.Name -ne 'OpenCode.exe' -and -not $names.Contains($entry.Name)) {
            $names.Add($entry.Name)
        }
    }
    return $names.ToArray()
}

function Update-Sha256Sums {
    param([string]$Root)
    $entries = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force | Sort-Object FullName)
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($file in $entries) {
        $relative = $file.FullName.Substring($Root.TrimEnd('\').Length).TrimStart('\').Replace('\', '/')
        if ($relative -like 'data/*' -or $relative -like 'backup/*') {
            continue
        }
        if ($relative -eq 'SHA256SUMS.txt') {
            continue
        }
        $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToUpperInvariant()
        $lines.Add($hash + '  ' + $relative)
    }
    $sumsPath = Join-Path $Root 'SHA256SUMS.txt'
    [System.IO.File]::WriteAllLines(
        $sumsPath,
        [string[]]$lines.ToArray(),
        (New-Object System.Text.UTF8Encoding($false))
    )
    return $sumsPath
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
    $launcher = Join-Path $PortableRoot 'OpenCodeStart.exe'
    if (-not (Test-Path -LiteralPath $launcher)) {
        # Legacy portable packages used OpenCode.exe as the launcher.
        $legacyLauncher = Join-Path $PortableRoot 'OpenCode.exe'
        if (Test-Path -LiteralPath $legacyLauncher) {
            $launcher = $legacyLauncher
        }
    }
    $desktop = Join-Path $PortableRoot 'OpenCode-Desktop.exe'
    if (-not (Test-Path -LiteralPath $desktop) -and -not (Test-Path -LiteralPath $launcher)) {
        throw "does not look like an OpenCode-Portable root (no OpenCodeStart.exe/OpenCode-Desktop.exe): $PortableRoot"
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

    $expectedHash = Get-ExpectedInstallerHash -TargetVersion $Version -FileName 'opencode-desktop-win-x64.exe'
    if ([string]::IsNullOrWhiteSpace($Installer)) {
        if (-not $expectedHash) {
            throw 'SHA256SUMS could not be fetched or has no win-x64 entry; pass -Installer <path> to use a local installer.'
        }
        $downloadDir = Join-Path $env:TEMP "opencode-update-$Version"
        $downloaded = Join-Path $downloadDir 'opencode-desktop-win-x64.exe'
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

    $sevenZip = Find-SevenZip -Root $PortableRoot
    Write-Step "using 7-Zip: $sevenZip"

    $safeVersion = $Version -replace '[^0-9A-Za-z._-]', '_'
    $script:TempRoot = Join-Path $env:TEMP ("opencode-update-{0}-{1}" -f $safeVersion, ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null
    $installerExtract = Join-Path $script:TempRoot 'installer'
    $appExtract = Join-Path $script:TempRoot 'app'
    New-Item -ItemType Directory -Path $installerExtract -Force | Out-Null

    Write-Step "extracting installer ..."
    Invoke-SevenZip -SevenZip $sevenZip -Arguments @('x', '-y', "-o$installerExtract", $Installer)
    $appArchive = Join-Path $installerExtract '$PLUGINSDIR\app-64.7z'
    if (-not (Test-Path -LiteralPath $appArchive)) {
        $alternative = Get-ChildItem -LiteralPath $installerExtract -Recurse -Filter 'app-64.7z' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -eq $alternative) {
            $alternative = Get-ChildItem -LiteralPath $installerExtract -Recurse -Filter 'staged.7z' -ErrorAction SilentlyContinue | Select-Object -First 1
        }
        if ($null -eq $alternative) {
            throw "app-64.7z not found in installer: $Installer"
        }
        $appArchive = $alternative.FullName
    }
    Write-Step "extracting application archive ..."
    Invoke-SevenZip -SevenZip $sevenZip -Arguments @('x', '-y', "-o$appExtract", $appArchive)

    $newDesktop = Join-Path $appExtract 'OpenCode.exe'
    $newAsar = Join-Path $appExtract 'resources\app.asar'
    if (-not (Test-Path -LiteralPath $newDesktop) -or -not (Test-Path -LiteralPath $newAsar)) {
        throw "unexpected application archive layout (OpenCode.exe/resources\app.asar missing)"
    }
    $newVersionFile = Join-Path $appExtract 'resources\opencode-cli.version'
    $newVersion = $null
    if (Test-Path -LiteralPath $newVersionFile) {
        $newVersion = (Get-Content -LiteralPath $newVersionFile -Raw).Trim()
    }
    else {
        $newVersion = (Get-Item -LiteralPath $newDesktop).VersionInfo.ProductVersion
    }
    if ($newVersion -ne $Version) {
        throw "downloaded program reports version '$newVersion', expected '$Version'"
    }
    Write-Step "extracted program version: $newVersion"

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
    if (-not (Test-Path -LiteralPath (Join-Path $script:BackupDir 'OpenCode-Desktop.exe'))) {
        throw "backup is missing OpenCode-Desktop.exe: $($script:BackupDir)"
    }

    $launcherHashBefore = $null
    if (Test-Path -LiteralPath $launcher) {
        $launcherHashBefore = Get-Sha256 -Path $launcher
    }
    $dataDir = Join-Path $PortableRoot 'data'
    $officialAsarSha = $null
    $patchedAsarSha = $null
    $patchedAsarSize = $null

    # --- replace program files, with automatic rollback on failure ---
    try {
        $programEntries = Get-ProgramEntries -NewApp $appExtract
        foreach ($name in $programEntries) {
            $targetPath = Join-Path $PortableRoot $name
            if (Test-Path -LiteralPath $targetPath) {
                Remove-Item -LiteralPath $targetPath -Recurse -Force
            }
        }
        foreach ($entry in @(Get-ChildItem -LiteralPath $appExtract -Force)) {
            $targetPath = Join-Path $PortableRoot $entry.Name
            if ($entry.Name -eq 'OpenCode.exe') {
                Copy-Item -LiteralPath $entry.FullName -Destination $desktop -Force
            }
            elseif ($entry.PSIsContainer) {
                Copy-Item -LiteralPath $entry.FullName -Destination $targetPath -Recurse -Force
            }
            else {
                Copy-Item -LiteralPath $entry.FullName -Destination $targetPath -Force
            }
        }
        $updateYml = Join-Path $PortableRoot 'resources\app-update.yml'
        if (Test-Path -LiteralPath $updateYml) {
            Remove-Item -LiteralPath $updateYml -Force
        }

        # The portable build must apply the 14-byte protocol-registration guard
        # to every newly installed app.asar. Without it the packaged app writes
        # HKCU\Software\Classes\opencode even though the launcher sets
        # OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1.
        $targetAsar = Join-Path $PortableRoot 'resources\app.asar'
        if (-not (Test-Path -LiteralPath $targetAsar)) {
            throw "new app.asar not found after replacement: $targetAsar"
        }
        $patchScript = Find-AsarPatchScript -Root $PortableRoot
        $node = Get-Command node -ErrorAction SilentlyContinue
        if (-not $node) {
            throw 'Node.js is required to apply the 14-byte app.asar protocol patch; rolling back'
        }
        $officialAsarSha = Get-Sha256 -Path $targetAsar
        $officialAsarSize = (Get-Item -LiteralPath $targetAsar).Length
        Write-Step "official app.asar sha256: $officialAsarSha size=$officialAsarSize"
        $patchOutput = & $node.Source $patchScript $targetAsar 2>&1
        $patchCode = $LASTEXITCODE
        $patchOutput | ForEach-Object { Write-Host ([string]$_) }
        if ($patchCode -ne 0) {
            throw "app.asar protocol patch failed with exit code $patchCode; rolling back"
        }
        $patchedAsarSize = (Get-Item -LiteralPath $targetAsar).Length
        if ($patchedAsarSize -ne $officialAsarSize) {
            throw "patched app.asar size $patchedAsarSize differs from official size $officialAsarSize; rolling back"
        }
        $checkOutput = & $node.Source $patchScript $targetAsar '--check' 2>&1
        $checkCode = $LASTEXITCODE
        $checkText = ($checkOutput | ForEach-Object { [string]$_ }) -join "`n"
        if ($checkCode -ne 0 -or $checkText -notmatch '(?m)^PATCHED\b') {
            throw "app.asar --check did not report PATCHED (exit $checkCode): $checkText; rolling back"
        }
        $patchedAsarSha = Get-Sha256 -Path $targetAsar
        Write-Step "patched app.asar sha256: $patchedAsarSha size=$patchedAsarSize (unchanged)"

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

    $sumsPath = Join-Path $PortableRoot 'SHA256SUMS.txt'
    try {
        $sumsPath = Update-Sha256Sums -Root $PortableRoot
        Write-Step "regenerated $sumsPath"
    }
    catch {
        Write-Warn "could not regenerate SHA256SUMS.txt: $($_.Exception.Message)"
    }

    [ordered]@{
        status = 'ok'
        previous_version = $oldVersion
        version = $Version
        portable_root = $PortableRoot
        installer = $Installer
        installer_sha256 = $actualHash
        backup_path = $script:BackupDir
        launcher_preserved = $true
        app_asar_patch = 'PATCHED'
        app_asar_official_sha256 = $officialAsarSha
        app_asar_patched_sha256 = $patchedAsarSha
        app_asar_size = $patchedAsarSize
        app_update_yml_removed = -not (Test-Path -LiteralPath (Join-Path $PortableRoot 'resources\app-update.yml'))
        sha256sums = $sumsPath
        duration_seconds = [math]::Round(((Get-Date) - $script:Started).TotalSeconds, 3)
    } | ConvertTo-Json -Depth 5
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
