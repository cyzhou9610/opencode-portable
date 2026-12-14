#requires -Version 5.1
<#
.SYNOPSIS
    Build the OpenCode Desktop 2.5.1 Windows portable directory from the official installer.

.DESCRIPTION
    Steps:
      1. Verify (or download) the official installer, its SHA256, and 7-Zip.
      2. Extract the NSIS installer and its app-64.7z payload into build\extract.
      3. Verify app.asar package.json version and the OPENCODE_DESKTOP_TEST_ROOT hook.
      4. Copy the official program files and support files (tools, docs, portable
         README, Stop-OpenCode.bat, Update-OpenCode.bat) into OpenCode-Portable,
         rename the Electron executable to OpenCode-Desktop.exe, and remove
         resources\app-update.yml.
      5. Patch the copied app.asar with a 14-byte equal-length change so the
         packaged build honors OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1.
      6. Build the Go launcher as OpenCode-Portable\OpenCodeStart.exe.
      7. Create the data/backup directory skeleton without touching existing data.
      8. Generate VERSIONS.md (portable and project root) and SHA256SUMS.txt.

    Program files are refreshed on every run. The data\ directory is never deleted
    or overwritten by this script.
#>
[CmdletBinding()]
param(
    [switch]$ForceExtract,
    [switch]$SkipAsarCheck,
    [string]$PortableDir
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$BuildDir = Join-Path $Root 'build'
$DownloadsDir = Join-Path $BuildDir 'downloads'
$ExtractDir = Join-Path $BuildDir 'extract'
$ToolsDir = Join-Path $BuildDir 'tools'
if ($PortableDir) {
    if (-not [IO.Path]::IsPathRooted($PortableDir)) {
        $PortableDir = Join-Path $Root $PortableDir
    }
    $PortableDir = [IO.Path]::GetFullPath($PortableDir)
}
else {
    $PortableDir = Join-Path $Root 'OpenCode-Portable'
}
$DataDir = Join-Path $PortableDir 'data'
$LauncherDir = Join-Path $Root 'PortableLauncher'
$AsarPatchScript = Join-Path $BuildDir 'patch-asar.js'
$PortableReadmeTemplate = Join-Path $BuildDir 'portable-README.md'

$Version = '2.5.1'
$SourceCommit = 'd98c6c183c72d0f9aa66108721b2a27c04936df2'
$InstallerName = "opencode-desktop-win-x64-v$Version.exe"
$InstallerPath = Join-Path $DownloadsDir $InstallerName
$CdnPath = Join-Path $DownloadsDir "opencode-desktop-win-x64-v$Version-cdn.exe"
$InstallerUrl = "https://opencode.ai/files/bin/$Version/opencode-desktop-win-x64.exe"
$ExpectedSha256 = '439BABEEB4C62CB9E468F96281835CEEA975D2D6F99C13F3337F72197B90CE45'

function Write-Step([string]$Message) {
    Write-Host ''
    Write-Host "== $Message =="
}

function Ensure-Directory([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
    }
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToUpperInvariant()
}

function Ensure-SevenZip {
    Ensure-Directory $ToolsDir
    $sevenZip = Join-Path $ToolsDir '7z.exe'
    $sevenZipDll = Join-Path $ToolsDir '7z.dll'
    if (-not (Test-Path -LiteralPath $sevenZip) -or -not (Test-Path -LiteralPath $sevenZipDll)) {
        $sources = @(
            'C:\Program Files\NVIDIA Corporation\NVIDIA App\7z.exe',
            (Join-Path $env:ProgramFiles '7-Zip\7z.exe')
        )
        $copied = $false
        foreach ($source in $sources) {
            if (-not (Test-Path -LiteralPath $source)) { continue }
            $sourceDir = Split-Path -Parent $source
            $sourceDll = Join-Path $sourceDir '7z.dll'
            if (-not (Test-Path -LiteralPath $sourceDll)) { continue }
            Copy-Item -LiteralPath $source -Destination $sevenZip -Force
            Copy-Item -LiteralPath $sourceDll -Destination $sevenZipDll -Force
            Write-Host "7-Zip copied from: $source"
            $copied = $true
            break
        }
        if (-not $copied) {
            throw '7z.exe/7z.dll not found. Install 7-Zip or place both files in build\tools.'
        }
    }
    $versionLine = ((& $sevenZip 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -First 1) -join '')
    Write-Host "7-Zip: $versionLine"
    return $sevenZip
}

function Ensure-Installer {
    Ensure-Directory $DownloadsDir
    if (Test-Path -LiteralPath $InstallerPath) {
        $hash = Get-Sha256 $InstallerPath
        if ($hash -eq $ExpectedSha256) {
            Write-Host "installer verified: $InstallerPath"
            Write-Host "sha256: $hash"
            return
        }
        Write-Warning "existing installer hash mismatch ($hash); replacing it"
        Remove-Item -LiteralPath $InstallerPath -Force
    }

    # Prefer an already downloaded verified copy.
    if (Test-Path -LiteralPath $CdnPath) {
        $cdnHash = Get-Sha256 $CdnPath
        if ($cdnHash -eq $ExpectedSha256) {
            Copy-Item -LiteralPath $CdnPath -Destination $InstallerPath -Force
            Write-Host "installer copied from verified download: $CdnPath"
            return
        }
        Write-Warning "cached CDN download hash mismatch; ignoring it"
    }

    $partial = "$InstallerPath.part"
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    Write-Host "downloading: $InstallerUrl"
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        & $curl.Source -L --fail --retry 3 --retry-delay 2 -o $partial $InstallerUrl
        if ($LASTEXITCODE -ne 0) { throw "curl failed with exit code $LASTEXITCODE" }
    }
    else {
        Invoke-WebRequest -Uri $InstallerUrl -OutFile $partial -UseBasicParsing
    }
    Move-Item -LiteralPath $partial -Destination $InstallerPath -Force

    $hash = Get-Sha256 $InstallerPath
    if ($hash -ne $ExpectedSha256) {
        throw "installer SHA256 mismatch: expected $ExpectedSha256, got $hash"
    }
    Write-Host "downloaded and verified: $InstallerPath"
    Write-Host "sha256: $hash"
}

function Expand-PortablePayload {
    param([string]$SevenZip)

    $installerStage = Join-Path $ExtractDir 'installer'
    $appStage = Join-Path $ExtractDir 'app'
    $asarPath = Join-Path $appStage 'resources\app.asar'
    $needsExtract = $ForceExtract -or -not (Test-Path -LiteralPath $asarPath)
    if (-not $needsExtract) {
        Write-Host "reusing extracted payload: $appStage"
    }
    else {
        if (Test-Path -LiteralPath $installerStage) { Remove-Item -Recurse -Force -LiteralPath $installerStage }
        if (Test-Path -LiteralPath $appStage) { Remove-Item -Recurse -Force -LiteralPath $appStage }
        Ensure-Directory $installerStage

        Write-Host 'extracting NSIS payload app-64.7z'
        & $SevenZip x -y "-o$installerStage" $InstallerPath '$PLUGINSDIR/app-64.7z' | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "7z failed to extract the NSIS payload: $LASTEXITCODE" }

        $payload = Join-Path $installerStage '$PLUGINSDIR\app-64.7z'
        if (-not (Test-Path -LiteralPath $payload)) {
            throw "app-64.7z not found after NSIS extraction: $payload"
        }
        Ensure-Directory $appStage
        Write-Host 'extracting app-64.7z'
        & $SevenZip x -y "-o$appStage" $payload | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "7z failed to extract app-64.7z: $LASTEXITCODE" }
    }

    $required = @(
        'OpenCode.exe',
        'resources\app.asar',
        'resources\opencode-cli.exe',
        'resources\opencode-cli.version',
        'locales'
    )
    foreach ($relative in $required) {
        $path = Join-Path $appStage $relative
        if (-not (Test-Path -LiteralPath $path)) {
            throw "extracted payload is missing: $relative"
        }
    }
    return $appStage
}

function Get-AsarArchiveInfo {
    param([string]$Archive)
    $stream = [IO.File]::OpenRead($Archive)
    try {
        $reader = New-Object IO.BinaryReader($stream)
        $first = $reader.ReadUInt32()
        if ($first -ne 4) {
            throw "unsupported asar header size field: $first"
        }
        $headerSize = $reader.ReadUInt32()
        $headerBytes = $reader.ReadBytes([int]$headerSize)
        $jsonLength = [BitConverter]::ToUInt32($headerBytes, 4)
        $json = [Text.Encoding]::UTF8.GetString($headerBytes, 8, [int]$jsonLength)
        $header = $json | ConvertFrom-Json
        return [pscustomobject]@{
            Header     = $header
            DataOffset = [int64](8 + $headerSize)
        }
    }
    finally {
        $stream.Dispose()
    }
}

function Read-AsarEntry {
    param(
        [string]$Archive,
        [object]$ArchiveInfo,
        [string]$EntryPath
    )
    $normalized = $EntryPath.Replace('\', '/')
    while ($normalized.StartsWith('./')) { $normalized = $normalized.Substring(2) }
    $node = $ArchiveInfo.Header
    foreach ($part in $normalized.Split('/')) {
        if (-not $part) { continue }
        $node = $node.files.$part
        if (-not $node) { throw "asar entry not found: $EntryPath" }
    }
    if ($node.files) { throw "asar entry is a directory: $EntryPath" }

    $stream = [IO.File]::OpenRead($Archive)
    try {
        $stream.Position = $ArchiveInfo.DataOffset + [int64]$node.offset
        $buffer = New-Object byte[] ([int]$node.size)
        $read = 0
        while ($read -lt $buffer.Length) {
            $count = $stream.Read($buffer, $read, $buffer.Length - $read)
            if ($count -le 0) { throw "unexpected end of asar while reading $EntryPath" }
            $read += $count
        }
        return , $buffer
    }
    finally {
        $stream.Dispose()
    }
}

function Test-AsarPayload {
    param([string]$AppStage)

    $asarPath = Join-Path $AppStage 'resources\app.asar'
    $info = Get-AsarArchiveInfo $asarPath
    $packageBytes = Read-AsarEntry -Archive $asarPath -ArchiveInfo $info -EntryPath 'package.json'
    $package = ([Text.Encoding]::UTF8.GetString($packageBytes) | ConvertFrom-Json)
    Write-Host "app.asar package: $($package.name) version $($package.version)"
    if ($package.version -ne $Version) {
        throw "app.asar version is $($package.version), expected $Version"
    }

    $mainEntry = $package.main
    if (-not $mainEntry) { $mainEntry = 'out/main/index.js' }
    $mainBytes = Read-AsarEntry -Archive $asarPath -ArchiveInfo $info -EntryPath $mainEntry
    $mainText = [Text.Encoding]::UTF8.GetString($mainBytes)
    if (-not $mainText.Contains('OPENCODE_DESKTOP_TEST_ROOT')) {
        throw "app.asar main entry $mainEntry does not contain OPENCODE_DESKTOP_TEST_ROOT"
    }
    Write-Host "app.asar hook: OPENCODE_DESKTOP_TEST_ROOT present in $mainEntry"

    $cliVersionPath = Join-Path $AppStage 'resources\opencode-cli.version'
    $cliVersion = (Get-Content -Raw -LiteralPath $cliVersionPath).Trim()
    Write-Host "opencode-cli.version: $cliVersion"
    if ($cliVersion -ne $Version) {
        throw "opencode-cli.version is $cliVersion, expected $Version"
    }

    $desktop = Get-Item -LiteralPath (Join-Path $AppStage 'OpenCode.exe')
    $fileVersion = $desktop.VersionInfo.FileVersion
    Write-Host "OpenCode.exe FileVersion: $fileVersion"
    if ($fileVersion -notlike "$Version*") {
        throw "unexpected OpenCode.exe FileVersion: $fileVersion"
    }
}

function Install-ProgramFiles {
    param([string]$AppStage)

    Ensure-Directory $PortableDir

    # Top-level files except the Electron executable, which is renamed below.
    Get-ChildItem -LiteralPath $AppStage -File -Force |
        Where-Object { $_.Name -ne 'OpenCode.exe' } |
        ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $PortableDir $_.Name) -Force
        }

    foreach ($dirName in @('locales', 'resources')) {
        $source = Join-Path $AppStage $dirName
        $destination = Join-Path $PortableDir $dirName
        Ensure-Directory $destination
        & robocopy $source $destination /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) {
            throw "robocopy failed for $dirName with exit code $LASTEXITCODE"
        }
    }

    Copy-Item -LiteralPath (Join-Path $AppStage 'OpenCode.exe') `
        -Destination (Join-Path $PortableDir 'OpenCode-Desktop.exe') -Force

    $updateConfig = Join-Path $PortableDir 'resources\app-update.yml'
    if (Test-Path -LiteralPath $updateConfig) {
        Remove-Item -LiteralPath $updateConfig -Force
        Write-Host 'removed resources\app-update.yml (auto updater disabled)'
    }
    if (Test-Path -LiteralPath $updateConfig) {
        throw 'resources\app-update.yml still exists'
    }

    Write-Host "program files installed: $PortableDir"
}

function Install-SupportFiles {
    $sourceTools = Join-Path $Root 'tools'
    $sourceDocs = Join-Path $Root 'docs'
    if (-not (Test-Path -LiteralPath $sourceTools)) {
        throw "tools directory not found: $sourceTools"
    }
    if (-not (Test-Path -LiteralPath $sourceDocs)) {
        throw "docs directory not found: $sourceDocs"
    }
    if (-not (Test-Path -LiteralPath $PortableReadmeTemplate)) {
        throw "portable README template not found: $PortableReadmeTemplate"
    }
    $stopBatSource = Join-Path $Root 'Stop-OpenCode.bat'
    if (-not (Test-Path -LiteralPath $stopBatSource)) {
        throw "Stop-OpenCode.bat not found: $stopBatSource"
    }
    $updateBatSource = Join-Path $Root 'Update-OpenCode.bat'
    if (-not (Test-Path -LiteralPath $updateBatSource)) {
        throw "Update-OpenCode.bat not found: $updateBatSource"
    }

    $destinationTools = Join-Path $PortableDir 'tools'
    $destinationDocs = Join-Path $PortableDir 'docs'
    Ensure-Directory $destinationTools
    Ensure-Directory $destinationDocs

    & robocopy $sourceTools $destinationTools /MIR /XD __pycache__ /XF *.pyc /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for tools with exit code $LASTEXITCODE" }
    & robocopy $sourceDocs $destinationDocs /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for docs with exit code $LASTEXITCODE" }

    Copy-Item -LiteralPath $PortableReadmeTemplate -Destination (Join-Path $PortableDir 'README.md') -Force
    Copy-Item -LiteralPath $stopBatSource -Destination (Join-Path $PortableDir 'Stop-OpenCode.bat') -Force
    Copy-Item -LiteralPath $updateBatSource -Destination (Join-Path $PortableDir 'Update-OpenCode.bat') -Force

    $toolCount = @(Get-ChildItem -LiteralPath $destinationTools -Recurse -File -Force).Count
    $docCount = @(Get-ChildItem -LiteralPath $destinationDocs -Recurse -File -Force).Count
    Write-Host "support files installed: tools=$toolCount docs=$docCount README.md Stop-OpenCode.bat Update-OpenCode.bat"
}

function Set-AsarProtocolPatch {
    param([string]$AppStage)

    $officialAsar = Join-Path $AppStage 'resources\app.asar'
    $portableAsar = Join-Path $PortableDir 'resources\app.asar'
    if (-not (Test-Path -LiteralPath $AsarPatchScript)) {
        throw "asar patch helper not found: $AsarPatchScript"
    }
    $node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $node) {
        throw 'Node.js is required to apply the 14-byte app.asar protocol patch.'
    }

    $script:OfficialAsarSha256 = Get-Sha256 $officialAsar
    $officialSize = (Get-Item -LiteralPath $officialAsar).Length
    Write-Host "official app.asar sha256: $script:OfficialAsarSha256"
    Write-Host "official app.asar size:   $officialSize bytes"

    $output = & $node.Source $AsarPatchScript $portableAsar 2>&1
    $code = $LASTEXITCODE
    $output | ForEach-Object { Write-Host ([string]$_) }
    if ($code -ne 0) {
        throw "app.asar protocol patch failed with exit code $code"
    }

    $script:PatchedAsarSha256 = Get-Sha256 $portableAsar
    $patchedSize = (Get-Item -LiteralPath $portableAsar).Length
    if ($patchedSize -ne $officialSize) {
        throw "patched app.asar size $patchedSize differs from official size $officialSize"
    }
    Write-Host "patched app.asar sha256:  $script:PatchedAsarSha256"
    Write-Host '14-byte protocol guard patch verified; size unchanged'
}

function Build-Launcher {
    $launcherOut = Join-Path $PortableDir 'OpenCodeStart.exe'
    $launcherBuild = Join-Path $LauncherDir 'build.ps1'
    if (-not (Test-Path -LiteralPath $launcherBuild)) {
        throw "launcher build script not found: $launcherBuild"
    }
    & $launcherBuild -OutputPath $launcherOut
    if (-not (Test-Path -LiteralPath $launcherOut)) {
        throw "launcher was not built: $launcherOut"
    }
    $legacyLauncher = Join-Path $PortableDir 'OpenCode.exe'
    if (Test-Path -LiteralPath $legacyLauncher) {
        Write-Warning "legacy launcher still present in the target directory: $legacyLauncher (rename or remove it manually)"
    }
    return $launcherOut
}

function Initialize-DataLayout {
    $relativeDirs = @(
        '', 'logs',
        'data\opencode', 'config\opencode', 'cache\opencode', 'state\opencode',
        'home', 'home\AppData\Roaming', 'home\AppData\Local', 'home\AppData\LocalLow',
        'home\Documents', 'home\Desktop', 'home\.local\state\opencode',
        'desktop', 'session', 'documents'
    )
    foreach ($relative in $relativeDirs) {
        if ($relative -eq '') {
            Ensure-Directory $DataDir
        }
        else {
            Ensure-Directory (Join-Path $DataDir $relative)
        }
    }
    Ensure-Directory (Join-Path $PortableDir 'backup')
    Ensure-Directory (Join-Path $PortableDir 'tools')
    Write-Host 'data directory skeleton ensured (existing data preserved)'
}

function Write-Checksums {
    $checksumPath = Join-Path $PortableDir 'SHA256SUMS.txt'
    $lines = New-Object System.Collections.Generic.List[string]
    $files = Get-ChildItem -LiteralPath $PortableDir -Recurse -File -Force | Sort-Object FullName
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($PortableDir.Length).TrimStart('\').Replace('\', '/')
        if ($relative -like 'data/*') { continue }
        if ($relative -like 'backup/*') { continue }
        if ($relative -eq 'SHA256SUMS.txt') { continue }
        if ($relative -like 'tools/__pycache__/*') { continue }
        if ($relative -like '*.pyc') { continue }
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash.ToUpperInvariant()
        $lines.Add("$hash  $relative")
    }
    [IO.File]::WriteAllLines($checksumPath, $lines, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "checksums written: $checksumPath ($($lines.Count) files)"
}

function Write-VersionsFile {
    param(
        [string]$SevenZip,
        [string]$LauncherPath
    )

    $sevenZipVersion = ((& $SevenZip 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -First 1) -join '').Trim()
    $goExe = Join-Path $env:ProgramFiles 'Go\bin\go.exe'
    $goVersion = 'unknown'
    if (Test-Path -LiteralPath $goExe) {
        $goVersion = ((& $goExe version 2>&1) -join '').Trim()
    }
    $launcherHash = Get-Sha256 $LauncherPath
    $launcherSize = (Get-Item -LiteralPath $LauncherPath).Length
    $installerSize = (Get-Item -LiteralPath $InstallerPath).Length
    $buildDate = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')

    $lines = @(
        "# OpenCode Desktop Portable - Versions",
        '',
        "Build date: $buildDate",
        '',
        '## OpenCode Desktop',
        '',
        "| Item | Value |",
        '| --- | --- |',
        "| Version | $Version |",
        "| Source commit | ``$SourceCommit`` |",
        "| Installer | ``$InstallerName`` |",
        "| Installer URL | $InstallerUrl |",
        "| Installer SHA256 | ``$ExpectedSha256`` |",
        "| Installer size | $installerSize bytes |",
        "| opencode-cli.version | $Version |",
        "| app.asar version | $Version |",
        "| Official app.asar SHA256 | ``$script:OfficialAsarSha256`` |",
        "| Patched app.asar SHA256 | ``$script:PatchedAsarSha256`` |",
        "| Portable launcher | OpenCodeStart.exe (Go, windowsgui) |",
        "| Launcher SHA256 | ``$launcherHash`` |",
        "| Launcher size | $launcherSize bytes |",
        '',
        '## Build tools',
        '',
        "| Item | Value |",
        '| --- | --- |',
        "| 7-Zip | $sevenZipVersion |",
        "| 7-Zip source | C:\Program Files\NVIDIA Corporation\NVIDIA App (copied to build\tools) |",
        "| Go | $goVersion |",
        '',
        '## Notes',
        '',
        '- The official `resources\app-update.yml` is removed from the portable copy to disable auto-update.',
        '- `OPENCODE_DESKTOP_TEST_ROOT` is the official hook used for portable data redirection.',
        '- The launcher redirects USERPROFILE/HOME/APPDATA/LOCALAPPDATA into `data\home` and writes',
        '  a port-only `data\config\opencode\service.json` in the 28895-28995 range.',
        '- On first start, the launcher writes `data\desktop\opencode.settings` with',
        '  `firstLaunchOnboardingComplete: true` when that file is missing (skips onboarding).',
        '- `resources\app.asar` has one 14-byte equal-length patch in `out/main/desktop-*.js`:',
        '  `L.isPackaged||` is replaced by `false&&false||` so the packaged build honors',
        '  `OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION=1`. No offsets or file size change.',
        ''
    )
    $portableVersionsPath = Join-Path $PortableDir 'VERSIONS.md'
    [IO.File]::WriteAllLines($portableVersionsPath, $lines, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "versions written: $portableVersionsPath"

    $defaultPortableDir = [IO.Path]::GetFullPath((Join-Path $Root 'OpenCode-Portable'))
    if ([string]::Equals([IO.Path]::GetFullPath($PortableDir), $defaultPortableDir, [StringComparison]::OrdinalIgnoreCase)) {
        $rootVersionsPath = Join-Path $Root 'VERSIONS.md'
        Copy-Item -LiteralPath $portableVersionsPath -Destination $rootVersionsPath -Force
        Write-Host "versions copied: $rootVersionsPath"
    }
}

Write-Step '1/8 verify tooling and installer'
$sevenZip = Ensure-SevenZip
Ensure-Installer

Write-Step '2/8 extract official payload'
$appStage = Expand-PortablePayload -SevenZip $sevenZip

Write-Step '3/8 verify app.asar version and test-root hook'
if ($SkipAsarCheck) {
    Write-Warning 'asar verification skipped by request'
}
else {
    Test-AsarPayload -AppStage $appStage
}

Write-Step '4/8 install program files and support files'
Install-ProgramFiles -AppStage $appStage
Install-SupportFiles

Write-Step '5/8 patch app.asar protocol guard'
Set-AsarProtocolPatch -AppStage $appStage

Write-Step '6/8 build portable launcher'
$launcherPath = Build-Launcher

Write-Step '7/8 ensure portable data layout'
Initialize-DataLayout

Write-Step '8/8 generate VERSIONS.md and SHA256SUMS.txt'
Write-VersionsFile -SevenZip $sevenZip -LauncherPath $launcherPath
Write-Checksums

Write-Host ''
Write-Host 'Build completed successfully.'
Write-Host "Portable directory: $PortableDir"
