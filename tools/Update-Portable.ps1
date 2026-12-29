#requires -Version 5.1
<#
.SYNOPSIS
    Upgrade the OpenCode Desktop 2.6 portable program files while keeping the portable data.

.DESCRIPTION
    Downloads/verifies the official OpenCode Desktop 2.6 desktop ZIP and
    extracts it directly with .NET ZipFile (no 7-Zip, Node.js or asar patch
    needed). No installer/setup executable and no staged app executable is
    ever executed. It backs up the current program files, replaces the native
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

.PARAMETER Zip
    Optional local official desktop ZIP (opencode-desktop-win-x64-v<version>.zip).
    When omitted the official desktop ZIP is downloaded and verified.

.PARAMETER Installer
    Legacy option from the old installer-based workflow. It is no longer
    supported and produces a clear error; use -Zip instead.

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
    [Parameter()][string]$Zip,
    [Parameter()][string]$Installer,
    [Parameter()][string]$PortableRoot = $null,
    [Parameter()][switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$script:SourceZipNameTemplate = 'opencode-desktop-win-x64-v{0}.zip'
$script:SourceUrlTemplate = 'https://opencode.ai/files/bin/{0}/opencode-desktop-win-x64.zip'
$script:FeedUrl = 'https://opencode.ai/update/api/latest/desktop/opencode'
# Pinned SHA256/size for the official win-x64 desktop ZIP.  Other versions use
# the update feed only when its version matches the requested version.
$script:KnownArchives = @{
    '2.6.7' = @{
        Url = 'https://opencode.ai/files/bin/2.6.7/opencode-desktop-win-x64.zip'
        Sha256 = 'c5194e0850742c79403496af2f9c116312911678e1f84b6eb7aca7bb115ad5f8'
        Size = 209019258
    }
}
$script:KnownFileHashes = @{
    '2.6.7' = @{
        'opencode-desktop.exe' = '660ff1da85e1b54b0520412613bdb7a7b9e60871d352dae731da25f560ad0283'
        'opencode-desktop.dll' = '416c744c9722356dee1b3168d9825300a37ed3525d3ed06838493d57af6a4c1d'
        'opencode-cli.exe' = '28499b3e75eacb560f2c0ddfa83426a74aa9341b5ee589416adaf69ce6a229bb'
    }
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

function Get-ExpectedSourceArchive {
    param([string]$TargetVersion, [bool]$HasLocalZip)
    if ($script:KnownArchives.ContainsKey($TargetVersion)) {
        $pinned = $script:KnownArchives[$TargetVersion]
        return [pscustomobject]@{
            Url = ([string]$pinned.Url)
            Sha256 = ([string]$pinned.Sha256).ToLowerInvariant()
            Size = [long]$pinned.Size
            Verified = $true
        }
    }
    try {
        $response = Invoke-WebRequest -Uri $script:FeedUrl -UseBasicParsing -TimeoutSec 60
        $feed = ([string]$response.Content) | ConvertFrom-Json
        $target = $null
        if ($feed.PSObject.Properties['metadata'] -and $feed.metadata -and $feed.metadata.PSObject.Properties['targets']) {
            $targets = $feed.metadata.targets
            if ($targets.PSObject.Properties['windows-x64']) { $target = $targets.'windows-x64' }
        }
        if (-not $target) { throw "feed has no metadata.targets['windows-x64'] entry" }
        $feedVersion = ''
        if ($feed.PSObject.Properties['version']) { $feedVersion = [string]$feed.version }
        if ($target.PSObject.Properties['version']) { $feedVersion = [string]$target.version }
        if ($feedVersion -ne $TargetVersion) {
            throw "update feed windows-x64 version is '$feedVersion', not '$TargetVersion'"
        }
        $url = ''
        if ($target.PSObject.Properties['url']) { $url = [string]$target.url }
        $sha = ''
        if ($target.PSObject.Properties['sha256']) { $sha = ([string]$target.sha256).ToLowerInvariant() }
        $size = 0
        if ($target.PSObject.Properties['size']) { $size = [long]$target.size }
        if ([string]::IsNullOrWhiteSpace($url) -or $sha -notmatch '^[0-9a-f]{64}$' -or $size -le 0) {
            throw 'update feed windows-x64 entry is missing url/sha256/size'
        }
        return [pscustomobject]@{ Url = $url; Sha256 = $sha; Size = $size; Verified = $true }
    }
    catch {
        if ($HasLocalZip) {
            Write-Warn "Could not obtain a published SHA256/size for desktop ZIP $TargetVersion ($($_.Exception.Message)); using the supplied local ZIP without external verification."
            return [pscustomobject]@{ Url = ($script:SourceUrlTemplate -f $TargetVersion); Sha256 = ''; Size = 0; Verified = $false }
        }
        throw "Could not resolve the official desktop ZIP for ${TargetVersion}: $($_.Exception.Message). Pass -Zip <opencode-desktop-win-x64-v$TargetVersion.zip>."
    }
}

function Expand-SourceArchive {
    param([string]$ZipPath, [string]$TargetVersion, [string]$TempRoot)
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $stagedDir = Join-Path $TempRoot 'source'
    if (Test-Path -LiteralPath $stagedDir) { Remove-Item -LiteralPath $stagedDir -Recurse -Force }
    New-Item -ItemType Directory -Path $stagedDir -Force | Out-Null
    Write-Step "extracting official desktop ZIP with .NET (no installer/executable is run) into $stagedDir ..."
    $destRoot = (Resolve-FullPath $stagedDir).TrimEnd('\') + '\'
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $archive.Entries) {
            $rel = $entry.FullName.Replace('/', '\')
            if ([string]::IsNullOrEmpty($rel)) { continue }
            if ($rel.StartsWith('\') -or $rel -match '^[A-Za-z]:') {
                throw "ZIP entry has an absolute path: $($entry.FullName)"
            }
            $target = Resolve-FullPath (Join-Path $stagedDir $rel)
            if (-not ($target + '\').StartsWith($destRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "ZIP entry escapes destination (zip-slip): $($entry.FullName)"
            }
            if ($rel.EndsWith('\')) {
                New-Item -ItemType Directory -Force -Path $target | Out-Null
                continue
            }
            $parent = Split-Path -Parent $target
            if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) {
                New-Item -ItemType Directory -Force -Path $parent | Out-Null
            }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
        }
    }
    finally {
        $archive.Dispose()
    }

    foreach ($name in @(
            'opencode-desktop.exe', 'opencode-desktop.dll', 'opencode-cli.exe', 'opencode-cli.version',
            'notification-icon.png', 'LICENSE', 'THIRD_PARTY_NOTICES.md'
        )) {
        $path = Join-Path $stagedDir $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "extracted desktop ZIP is missing $name : $stagedDir"
        }
        if ((Get-Item -LiteralPath $path).Length -le 0) {
            throw "extracted file is empty: $path"
        }
    }
    $i18n = Join-Path $stagedDir 'i18n'
    if (-not (Test-Path -LiteralPath $i18n -PathType Container)) {
        throw "extracted desktop ZIP is missing i18n directory: $stagedDir"
    }
    if (@(Get-ChildItem -LiteralPath $i18n -Recurse -File -Force -ErrorAction SilentlyContinue).Count -eq 0) {
        throw "extracted i18n directory is empty: $i18n"
    }

    $extractedVersion = (Get-Content -LiteralPath (Join-Path $stagedDir 'opencode-cli.version') -Raw).Trim()
    if ($extractedVersion -ne $TargetVersion) {
        throw "extracted payload reports version '$extractedVersion', expected '$TargetVersion'"
    }
    $dllInfo = (Get-Item -LiteralPath (Join-Path $stagedDir 'opencode-desktop.dll')).VersionInfo
    if ($dllInfo.FileVersion -ne $TargetVersion) {
        throw "opencode-desktop.dll FileVersion is '$($dllInfo.FileVersion)', expected '$TargetVersion'"
    }
    if ($dllInfo.ProductVersion -ne $TargetVersion) {
        throw "opencode-desktop.dll ProductVersion is '$($dllInfo.ProductVersion)', expected '$TargetVersion'"
    }
    if ($script:KnownFileHashes.ContainsKey($TargetVersion)) {
        $pinnedFiles = $script:KnownFileHashes[$TargetVersion]
        foreach ($name in $pinnedFiles.Keys) {
            $path = Join-Path $stagedDir $name
            $actual = Get-Sha256 -Path $path
            $expected = ([string]$pinnedFiles[$name]).ToLowerInvariant()
            if ($actual -ne $expected) {
                throw "$name SHA256 mismatch: expected $expected, got $actual"
            }
        }
    }
    Write-Step "extracted payload OK: version=$extractedVersion; DLL=$($dllInfo.FileVersion)"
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
        [string]$SourceArchiveName,
        [string]$SourceArchiveUrl,
        [string]$SourceArchiveHash,
        [long]$SourceArchiveSize
    )
    $launcherPath = Join-Path $Root 'OpenCodeStart.exe'
    $desktopExe = Join-Path $Root 'OpenCode-Desktop.exe'
    $desktopDll = Join-Path $Root 'OpenCode-Desktop.dll'
    $cliExe = Join-Path $Root 'opencode-cli.exe'
    $cliVersion = (Get-Content -LiteralPath (Join-Path $Root 'opencode-cli.version') -Raw).Trim()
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
    $lines.Add("| Source archive | ``$SourceArchiveName`` |")
    $lines.Add("| Source archive URL | $SourceArchiveUrl |")
    $lines.Add("| Source archive SHA256 | ``$($SourceArchiveHash.ToUpperInvariant())`` |")
    $lines.Add("| Source archive size | $SourceArchiveSize bytes |")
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
    $lines.Add('- The official desktop ZIP is extracted directly (no installer/setup executable and no staged app executable is run during init/update).')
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
    if (-not [string]::IsNullOrWhiteSpace($Installer)) {
        throw '-Installer is no longer supported; use -Zip <opencode-desktop-win-x64-v<version>.zip> (or omit -Zip to download the official desktop ZIP automatically).'
    }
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

    $zipName = $script:SourceZipNameTemplate -f $Version
    $expected = Get-ExpectedSourceArchive -TargetVersion $Version -HasLocalZip ([bool]$Zip)
    $sourceArchivePath = $null
    $sourceArchiveUrl = $expected.Url
    if ([string]::IsNullOrWhiteSpace($Zip)) {
        if (-not $expected.Sha256) {
            throw "no desktop ZIP was supplied and no published SHA256/size is available for $Version; pass -Zip <$zipName>"
        }
        $downloadDir = Join-Path $env:TEMP "opencode-update-$Version"
        $downloaded = Join-Path $downloadDir $zipName
        if ((Test-Path -LiteralPath $downloaded) -and ((Get-Sha256 -Path $downloaded) -eq $expected.Sha256) -and ((Get-Item -LiteralPath $downloaded).Length -eq $expected.Size)) {
            Write-Step "reusing verified desktop ZIP $downloaded"
        }
        else {
            if (Test-Path -LiteralPath $downloaded) { Remove-Item -LiteralPath $downloaded -Force }
            $partial = "$downloaded.part"
            if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
            Save-Download -Url $expected.Url -Destination $partial
            Move-Item -LiteralPath $partial -Destination $downloaded -Force
        }
        $sourceArchivePath = $downloaded
    }
    else {
        $sourceArchivePath = Resolve-FullPath $Zip
        if (-not (Test-Path -LiteralPath $sourceArchivePath -PathType Leaf)) {
            throw "desktop ZIP not found: $sourceArchivePath"
        }
    }

    $sourceArchiveSize = (Get-Item -LiteralPath $sourceArchivePath).Length
    $sourceArchiveHash = Get-Sha256 -Path $sourceArchivePath
    if ($expected.Sha256) {
        if ($sourceArchiveHash -ne $expected.Sha256) {
            throw "desktop ZIP SHA256 mismatch: expected $($expected.Sha256), got $sourceArchiveHash"
        }
        if ($expected.Size -gt 0 -and $sourceArchiveSize -ne $expected.Size) {
            throw "desktop ZIP size mismatch: expected $($expected.Size), got $sourceArchiveSize"
        }
        Write-Step "desktop ZIP SHA256 verified: $sourceArchiveHash ($sourceArchiveSize bytes)"
    }
    else {
        Write-Warn "no published SHA256/size for version $Version; using local desktop ZIP without external verification (sha256=$sourceArchiveHash, size=$sourceArchiveSize)"
    }
    $sourceArchiveName = $zipName

    $safeVersion = $Version -replace '[^0-9A-Za-z._-]', '_'
    $script:TempRoot = Join-Path $env:TEMP ("opencode-update-{0}-{1}" -f $safeVersion, ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null

    $stagedDir = Expand-SourceArchive -ZipPath $sourceArchivePath -TargetVersion $Version -TempRoot $script:TempRoot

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

        $versionsPath = Write-VersionsFile -Root $PortableRoot -TargetVersion $Version -SourceArchiveName $sourceArchiveName -SourceArchiveUrl $sourceArchiveUrl -SourceArchiveHash $sourceArchiveHash -SourceArchiveSize $sourceArchiveSize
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
        source_archive = $sourceArchivePath
        source_archive_name = $sourceArchiveName
        source_archive_sha256 = $sourceArchiveHash
        backup_path = $script:BackupDir
        extracted_source = $stagedDir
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
