#requires -Version 5.1
<#
.SYNOPSIS
    Build a portable OpenCode Desktop directory from the official installer.

.DESCRIPTION
    Pure PowerShell + bundled 7-Zip. No Node.js, Go, Bun or npm is required.
    The launcher is copied from payload\OpenCodeStart.exe; app.asar is patched
    in place with an equal-length 14-byte replacement.

.PARAMETER Installer
    Official opencode-desktop-win-x64 installer. When omitted, the script looks
    in its own directory and .\downloads, then downloads from opencode.ai.

.PARAMETER Version
    OpenCode Desktop version (default 2.5.1).

.PARAMETER OutputDir
    Destination directory (default .\OpenCode-Portable).

.PARAMETER Launcher
    Launcher executable (default payload\OpenCodeStart.exe).

.PARAMETER DataFrom
    Optional existing portable root. Copies data\config and data\data into the
    new portable output (keeps migrated sessions/config). Existing target data
    is backed up first when -Force updates an existing output.

.PARAMETER NoLaunch
    Do not start OpenCodeStart.exe at the end.

.PARAMETER Force
    Allow an existing OutputDir. Program/support files are refreshed; data and
    backup are preserved.
#>
[CmdletBinding()]
param(
    [string]$Installer,
    [string]$Version = '2.5.1',
    [string]$OutputDir = '.\OpenCode-Portable',
    [string]$Launcher,
    [string]$DataFrom,
    [switch]$NoLaunch,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PayloadDir = Join-Path $ScriptDir 'payload'
$DownloadDir = Join-Path $ScriptDir 'downloads'
$InstallerUrl = "https://opencode.ai/files/bin/$Version/opencode-desktop-win-x64.exe"
$ReleaseChecksumsUrl = "https://github.com/anomalyco/opencode/releases/download/v$Version/SHA256SUMS"
$PinnedHashes = @{
    '2.5.1' = '439BABEEB4C62CB9E468F96281835CEEA975D2D6F99C13F3337F72197B90CE45'
}

$TempRoot = $null
$Staging = $null
$CreatedOutput = $false
$Success = $false
$ExitCode = 0

function Write-Step([string]$Message) {
    Write-Host "[Make-Portable] $Message"
}

function Write-Warn([string]$Message) {
    Write-Warning "[Make-Portable] $Message"
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToUpperInvariant()
}

function Resolve-FullPath([string]$Path) {
    return [System.IO.Path]::GetFullPath($Path)
}

function Resolve-SevenZip {
    $candidates = @(
        [pscustomobject]@{ Exe = (Join-Path $ScriptDir 'tools\7z.exe'); Dll = (Join-Path $ScriptDir 'tools\7z.dll'); Source = 'maker\tools' },
        [pscustomobject]@{ Exe = (Join-Path (Split-Path -Parent $ScriptDir) 'build\tools\7z.exe'); Dll = (Join-Path (Split-Path -Parent $ScriptDir) 'build\tools\7z.dll'); Source = 'build\tools' },
        [pscustomobject]@{ Exe = (Join-Path ${env:ProgramFiles} '7-Zip\7z.exe'); Dll = (Join-Path ${env:ProgramFiles} '7-Zip\7z.dll'); Source = 'system 7-Zip' }
    )
    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate.Exe)) { continue }
        if (-not (Test-Path -LiteralPath $candidate.Dll)) { continue }
        $null = & $candidate.Exe 2>&1 | Select-Object -First 1
        if ($LASTEXITCODE -ne 0) { continue }
        Write-Step "Using 7-Zip ($($candidate.Source)): $($candidate.Exe)"
        return $candidate.Exe
    }
    throw '7z.exe/7z.dll not found. Expected maker\tools\7z.exe, build\tools\7z.exe, or C:\Program Files\7-Zip\7z.exe.'
}

function Get-ExpectedInstallerHash([bool]$HasInstaller) {
    if ($PinnedHashes.ContainsKey($Version)) {
        return $PinnedHashes[$Version]
    }
    try {
        $response = Invoke-WebRequest -Uri $ReleaseChecksumsUrl -UseBasicParsing -TimeoutSec 30
        $content = [string]$response.Content
        foreach ($line in ($content -split "`r?`n")) {
            if ($line -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') {
                $name = [System.IO.Path]::GetFileName($matches[2])
                if ($name -eq 'opencode-desktop-win-x64.exe') {
                    return $matches[1].ToUpperInvariant()
                }
            }
        }
        throw "SHA256SUMS does not contain opencode-desktop-win-x64.exe: $ReleaseChecksumsUrl"
    }
    catch {
        if ($HasInstaller) {
            Write-Warn "Could not fetch SHA256SUMS for $Version; using the supplied installer without a published hash."
            return ''
        }
        throw "Could not determine the installer SHA256 for $Version. Pass -Installer with a local installer. $($_.Exception.Message)"
    }
}

function Resolve-Installer {
    $expectedHash = Get-ExpectedInstallerHash ([bool]$Installer)

    if ($Installer) {
        $path = Resolve-FullPath $Installer
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Installer not found: $path"
        }
        if ((Get-Item -LiteralPath $path).PSIsContainer) {
            throw "Installer path is a directory: $path"
        }
        $hash = Get-Sha256 $path
        if ($expectedHash -and $hash -ne $expectedHash) {
            throw "Installer SHA256 mismatch: expected $expectedHash, got $hash ($path)"
        }
        if (-not $expectedHash) {
            Write-Warn "No published SHA256 was available; installer hash is $hash"
        }
        return [pscustomobject]@{ Path = $path; Hash = $hash; Size = (Get-Item -LiteralPath $path).Length }
    }

    if (-not $expectedHash) {
        throw "No installer was supplied and no SHA256SUMS is available for $Version."
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($dir in @($ScriptDir, $DownloadDir)) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        Get-ChildItem -LiteralPath $dir -File -Filter 'opencode-desktop-win-x64*.exe' -ErrorAction SilentlyContinue |
            ForEach-Object { $candidates.Add($_.FullName) }
    }
    foreach ($candidate in $candidates) {
        if ((Get-Sha256 $candidate) -eq $expectedHash) {
            Write-Step "Using existing installer: $candidate"
            return [pscustomobject]@{ Path = $candidate; Hash = $expectedHash; Size = (Get-Item -LiteralPath $candidate).Length }
        }
    }

    if (-not (Test-Path -LiteralPath $DownloadDir)) {
        New-Item -ItemType Directory -Force -Path $DownloadDir | Out-Null
    }
    $destination = Join-Path $DownloadDir ("opencode-desktop-win-x64-v$Version.exe")
    if (Test-Path -LiteralPath $destination) {
        if ((Get-Sha256 $destination) -eq $expectedHash) {
            Write-Step "Using downloaded installer: $destination"
            return [pscustomobject]@{ Path = $destination; Hash = $expectedHash; Size = (Get-Item -LiteralPath $destination).Length }
        }
        Remove-Item -LiteralPath $destination -Force
    }

    Write-Step "Downloading installer: $InstallerUrl"
    $partial = "$destination.part"
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    Invoke-WebRequest -Uri $InstallerUrl -OutFile $partial -UseBasicParsing -TimeoutSec 600
    Move-Item -LiteralPath $partial -Destination $destination -Force
    $hash = Get-Sha256 $destination
    if ($hash -ne $expectedHash) {
        throw "Downloaded installer SHA256 mismatch: expected $expectedHash, got $hash"
    }
    return [pscustomobject]@{ Path = $destination; Hash = $hash; Size = (Get-Item -LiteralPath $destination).Length }
}

function Expand-Installer([string]$InstallerPath, [string]$SevenZip) {
    $installerStage = Join-Path $TempRoot 'installer'
    $appStage = Join-Path $TempRoot 'app'
    New-Item -ItemType Directory -Force -Path $installerStage | Out-Null
    New-Item -ItemType Directory -Force -Path $appStage | Out-Null

    Write-Step 'Extracting NSIS payload'
    & $SevenZip x -y "-o$installerStage" $InstallerPath '$PLUGINSDIR/app-64.7z' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "7-Zip failed to extract the NSIS payload (exit $LASTEXITCODE)" }

    $payload = Join-Path $installerStage '$PLUGINSDIR\app-64.7z'
    if (-not (Test-Path -LiteralPath $payload)) {
        $payload = Join-Path $installerStage '$PLUGINSDIR\staged.7z'
    }
    if (-not (Test-Path -LiteralPath $payload)) {
        throw "app-64.7z/staged.7z not found after extracting the installer: $installerStage"
    }

    Write-Step 'Extracting application payload'
    & $SevenZip x -y "-o$appStage" $payload | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "7-Zip failed to extract the application payload (exit $LASTEXITCODE)" }

    foreach ($relative in @('OpenCode.exe', 'resources\app.asar', 'resources\opencode-cli.version')) {
        if (-not (Test-Path -LiteralPath (Join-Path $appStage $relative))) {
            throw "Extracted payload is missing $relative"
        }
    }
    return $appStage
}

function Get-AsarInfo([string]$Archive) {
    $stream = [System.IO.File]::OpenRead($Archive)
    try {
        $reader = New-Object System.IO.BinaryReader($stream)
        $first = $reader.ReadUInt32()
        if ($first -ne 4) { throw "Unsupported asar header size field: $first" }
        $headerSize = $reader.ReadUInt32()
        $headerBytes = $reader.ReadBytes([int]$headerSize)
        $jsonLength = [System.BitConverter]::ToUInt32($headerBytes, 4)
        $json = [System.Text.Encoding]::UTF8.GetString($headerBytes, 8, [int]$jsonLength)
        return [pscustomobject]@{
            Header     = ($json | ConvertFrom-Json)
            DataOffset = [int64](8 + $headerSize)
        }
    }
    finally {
        $stream.Dispose()
    }
}

function Read-AsarEntry([string]$Archive, $Info, [string]$EntryPath) {
    $normalized = $EntryPath.Replace('\', '/')
    while ($normalized.StartsWith('./')) { $normalized = $normalized.Substring(2) }
    $node = $Info.Header
    foreach ($part in $normalized.Split('/')) {
        if (-not $part) { continue }
        $filesProperty = $node.PSObject.Properties['files']
        if (-not $filesProperty) { throw "asar entry is not a directory before '$part': $EntryPath" }
        $node = $filesProperty.Value.$part
        if (-not $node) { throw "asar entry not found: $EntryPath" }
    }
    if ($node.PSObject.Properties['files']) { throw "asar entry is a directory: $EntryPath" }
    $stream = [System.IO.File]::OpenRead($Archive)
    try {
        $stream.Position = $Info.DataOffset + [int64]$node.offset
        $buffer = New-Object byte[] ([int]$node.size)
        $read = 0
        while ($read -lt $buffer.Length) {
            $count = $stream.Read($buffer, $read, $buffer.Length - $read)
            if ($count -le 0) { throw "Unexpected end of asar while reading $EntryPath" }
            $read += $count
        }
        return , $buffer
    }
    finally {
        $stream.Dispose()
    }
}

function Test-AppPayload([string]$AppStage) {
    $exe = Join-Path $AppStage 'OpenCode.exe'
    $asar = Join-Path $AppStage 'resources\app.asar'
    $cliVersionPath = Join-Path $AppStage 'resources\opencode-cli.version'
    $fileVersion = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion
    if ($fileVersion -notlike "$Version*") {
        throw "OpenCode.exe FileVersion is '$fileVersion', expected $Version"
    }
    $cliVersion = (Get-Content -Raw -LiteralPath $cliVersionPath).Trim()
    if ($cliVersion -ne $Version) {
        throw "opencode-cli.version is '$cliVersion', expected $Version"
    }
    $info = Get-AsarInfo $asar
    $packageBytes = Read-AsarEntry $asar $info 'package.json'
    $package = ([System.Text.Encoding]::UTF8.GetString($packageBytes) | ConvertFrom-Json)
    if ($package.version -ne $Version) {
        throw "app.asar package version is '$($package.version)', expected $Version"
    }
    $mainEntry = $package.main
    if (-not $mainEntry) { $mainEntry = 'out/main/index.js' }
    $mainBytes = Read-AsarEntry $asar $info $mainEntry
    $mainText = [System.Text.Encoding]::UTF8.GetString($mainBytes)
    if (-not $mainText.Contains('OPENCODE_DESKTOP_TEST_ROOT')) {
        throw "app.asar main entry $mainEntry does not contain OPENCODE_DESKTOP_TEST_ROOT"
    }
    Write-Step "Payload verified: version $Version, test-root hook present"
}

function Add-AsarPatcher {
    if ('OpenCodeMakerAsarPatch' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;

public static class OpenCodeMakerAsarPatch
{
    private static int FindFrom(byte[] haystack, byte[] needle, int start)
    {
        int limit = haystack.Length - needle.Length;
        for (int i = start; i <= limit; i++)
        {
            if (haystack[i] != needle[0]) continue;
            bool match = true;
            for (int j = 1; j < needle.Length; j++)
            {
                if (haystack[i + j] != needle[j]) { match = false; break; }
            }
            if (match) return i;
        }
        return -1;
    }

    private static int Count(byte[] haystack, byte[] needle)
    {
        int count = 0;
        int start = 0;
        while (start <= haystack.Length - needle.Length)
        {
            int index = FindFrom(haystack, needle, start);
            if (index < 0) break;
            count++;
            start = index + 1;
        }
        return count;
    }

    public static string Patch(string path, byte[] official, byte[] patched, byte[] from, byte[] to)
    {
        byte[] bytes = File.ReadAllBytes(path);
        int officialHits = Count(bytes, official);
        int patchedHits = Count(bytes, patched);
        if (officialHits == 0 && patchedHits == 1) return "ALREADY_PATCHED";
        if (officialHits != 1 || patchedHits != 0)
            throw new InvalidOperationException("Expected exactly one official or patched asar expression; official=" + officialHits + " patched=" + patchedHits);

        int index = FindFrom(bytes, official, 0);
        if (index < 0) throw new InvalidOperationException("Official asar expression not found");
        int offset = index + 1;
        for (int i = 0; i < from.Length; i++)
            if (bytes[offset + i] != from[i]) throw new InvalidOperationException("Unexpected bytes at the asar patch offset");

        long before = bytes.LongLength;
        Array.Copy(to, 0, bytes, offset, to.Length);
        File.WriteAllBytes(path, bytes);
        if (new FileInfo(path).Length != before)
            throw new InvalidOperationException("Patched asar size changed");
        return "PATCHED";
    }
}
'@
}

function Set-AsarPatch([string]$AsarPath) {
    Add-AsarPatcher
    $ascii = [System.Text.Encoding]::ASCII
    $official = $ascii.GetBytes('(L.isPackaged||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)')
    $patched = $ascii.GetBytes('(false&&false||process.env.OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION!==`1`)')
    $from = $ascii.GetBytes('L.isPackaged||')
    $to = $ascii.GetBytes('false&&false||')
    if ($from.Length -ne 14 -or $to.Length -ne 14) { throw 'Internal error: patch is not 14 bytes' }
    $beforeHash = Get-Sha256 $AsarPath
    $beforeSize = (Get-Item -LiteralPath $AsarPath).Length
    $status = [OpenCodeMakerAsarPatch]::Patch($AsarPath, $official, $patched, $from, $to)
    $afterHash = Get-Sha256 $AsarPath
    $afterSize = (Get-Item -LiteralPath $AsarPath).Length
    if ($afterSize -ne $beforeSize) { throw "Patched asar size changed: $beforeSize -> $afterSize" }
    Write-Step "app.asar $status (sha256 $beforeHash -> $afterHash, size $afterSize)"
    return [pscustomobject]@{ Status = $status; BeforeHash = $beforeHash; AfterHash = $afterHash; Size = $afterSize }
}

function Copy-AppFiles([string]$AppStage, [string]$Destination) {
    Get-ChildItem -LiteralPath $AppStage -File -Force |
        Where-Object { $_.Name -ne 'OpenCode.exe' } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Destination $_.Name) -Force }
    foreach ($dirName in @('locales', 'resources')) {
        $source = Join-Path $AppStage $dirName
        $dest = Join-Path $Destination $dirName
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        & robocopy $source $dest /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $dirName (exit $LASTEXITCODE)" }
    }
    Copy-Item -LiteralPath (Join-Path $AppStage 'OpenCode.exe') -Destination (Join-Path $Destination 'OpenCode-Desktop.exe') -Force
    $updateConfig = Join-Path $Destination 'resources\app-update.yml'
    if (Test-Path -LiteralPath $updateConfig) { Remove-Item -LiteralPath $updateConfig -Force }
}

function Copy-SupportFiles([string]$Destination) {
    $payloadTools = Join-Path $PayloadDir 'tools'
    $payloadDocs = Join-Path $PayloadDir 'docs'
    if (-not (Test-Path -LiteralPath $payloadTools)) { throw "payload tools not found: $payloadTools" }
    if (-not (Test-Path -LiteralPath $payloadDocs)) { throw "payload docs not found: $payloadDocs" }
    $destTools = Join-Path $Destination 'tools'
    $destDocs = Join-Path $Destination 'docs'
    New-Item -ItemType Directory -Force -Path $destTools | Out-Null
    New-Item -ItemType Directory -Force -Path $destDocs | Out-Null
    & robocopy $payloadTools $destTools /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for tools (exit $LASTEXITCODE)" }
    & robocopy $payloadDocs $destDocs /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for docs (exit $LASTEXITCODE)" }
    foreach ($name in @('README.md', 'Stop-OpenCode.bat', 'Update-OpenCode.bat')) {
        $source = Join-Path $PayloadDir $name
        if (-not (Test-Path -LiteralPath $source)) { throw "payload file not found: $source" }
        Copy-Item -LiteralPath $source -Destination (Join-Path $Destination $name) -Force
    }
    if (-not (Test-Path -LiteralPath $Launcher)) { throw "launcher not found: $Launcher" }
    Copy-Item -LiteralPath $Launcher -Destination (Join-Path $Destination 'OpenCodeStart.exe') -Force
}

function New-DataSkeleton([string]$Destination) {
    $data = Join-Path $Destination 'data'
    $relativeDirs = @(
        '', 'logs',
        'data\opencode', 'config\opencode', 'cache\opencode', 'state\opencode',
        'home', 'home\AppData\Roaming', 'home\AppData\Local', 'home\AppData\LocalLow',
        'home\Documents', 'home\Desktop', 'home\.local\state\opencode',
        'desktop', 'session', 'documents'
    )
    foreach ($relative in $relativeDirs) {
        if ($relative -eq '') { New-Item -ItemType Directory -Force -Path $data | Out-Null }
        else { New-Item -ItemType Directory -Force -Path (Join-Path $data $relative) | Out-Null }
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $Destination 'backup') | Out-Null
}

function Copy-DataFrom([string]$SourceRoot, [string]$Destination) {
    $source = Resolve-FullPath $SourceRoot
    if (-not (Test-Path -LiteralPath $source)) { throw "DataFrom directory not found: $source" }
    $sourceData = Join-Path $source 'data'
    if (-not (Test-Path -LiteralPath (Join-Path $sourceData 'config'))) { throw "DataFrom has no data\config: $source" }
    if (-not (Test-Path -LiteralPath (Join-Path $sourceData 'data'))) { throw "DataFrom has no data\data: $source" }
    $destData = Join-Path $Destination 'data'
    & robocopy (Join-Path $sourceData 'config') (Join-Path $destData 'config') /E /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom config (exit $LASTEXITCODE)" }
    & robocopy (Join-Path $sourceData 'data') (Join-Path $destData 'data') /E /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom data (exit $LASTEXITCODE)" }
    Write-Step "Copied data\config and data\data from $source"
}

function Write-VersionsFile([string]$Destination, [string]$InstallerHash, [long]$InstallerSize, [string]$OfficialAsarHash, [string]$PatchedAsarHash) {
    $launcherPath = Join-Path $Destination 'OpenCodeStart.exe'
    $launcherHash = Get-Sha256 $launcherPath
    $launcherSize = (Get-Item -LiteralPath $launcherPath).Length
    $buildDate = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')
    $lines = @(
        '# OpenCode Desktop Portable - Versions',
        '',
        "Build date: $buildDate",
        '',
        '## OpenCode Desktop',
        '',
        '| Item | Value |',
        '| --- | --- |',
        "| Version | $Version |",
        "| Installer SHA256 | ``$InstallerHash`` |",
        "| Installer size | $InstallerSize bytes |",
        "| Official app.asar SHA256 | ``$OfficialAsarHash`` |",
        "| Patched app.asar SHA256 | ``$PatchedAsarHash`` |",
        '| Portable launcher | OpenCodeStart.exe (Go, windowsgui) |',
        "| Launcher SHA256 | ``$launcherHash`` |",
        "| Launcher size | $launcherSize bytes |",
        '',
        '## Notes',
        '',
        '- `resources\app-update.yml` is removed; the portable copy does not auto-update.',
        '- `resources\app.asar` has one 14-byte equal-length protocol-registration patch.',
        '- Data is redirected with OPENCODE_DESKTOP_TEST_ROOT and portable USERPROFILE/HOME/APPDATA/LOCALAPPDATA.',
        ''
    )
    $path = Join-Path $Destination 'VERSIONS.md'
    [System.IO.File]::WriteAllLines($path, $lines, (New-Object System.Text.UTF8Encoding($false)))
}

function Write-Checksums([string]$Destination) {
    $checksumPath = Join-Path $Destination 'SHA256SUMS.txt'
    $lines = New-Object System.Collections.Generic.List[string]
    $files = Get-ChildItem -LiteralPath $Destination -Recurse -File -Force | Sort-Object FullName
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($Destination.Length).TrimStart('\').Replace('\', '/')
        if ($relative -like 'data/*') { continue }
        if ($relative -like 'backup/*') { continue }
        if ($relative -eq 'SHA256SUMS.txt') { continue }
        if ($relative -like '*/__pycache__/*') { continue }
        if ($relative -like '*.pyc') { continue }
        $hash = Get-Sha256 $file.FullName
        $lines.Add("$hash  $relative")
    }
    [System.IO.File]::WriteAllLines($checksumPath, $lines, (New-Object System.Text.UTF8Encoding($false)))
    Write-Step "SHA256SUMS.txt written: $checksumPath ($($lines.Count) entries)"
    return $lines.Count
}

function Test-Checksums([string]$Destination) {
    $path = Join-Path $Destination 'SHA256SUMS.txt'
    $lines = Get-Content -LiteralPath $path
    $bad = 0
    foreach ($line in $lines) {
        if ($line -match '^([0-9A-F]{64})  (.+)$') {
            $file = Join-Path $Destination ($matches[2] -replace '/', '\')
            if (-not (Test-Path -LiteralPath $file) -or (Get-Sha256 $file) -ne $matches[1]) { $bad++ }
        }
    }
    if ($bad -ne 0) { throw "SHA256SUMS self-check failed: $bad bad entries" }
    return $lines.Count
}

function Publish-Output([string]$StagingDir, [string]$Destination, [switch]$HasDataFrom) {
    if (-not (Test-Path -LiteralPath $Destination)) {
        $parent = Split-Path -Parent $Destination
        if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        New-Item -ItemType Directory -Force -Path $Destination | Out-Null
        try {
            & robocopy $StagingDir $Destination /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to publish output (robocopy exit $LASTEXITCODE)" }
        }
        catch {
            Remove-Item -Recurse -Force -LiteralPath $Destination -ErrorAction SilentlyContinue
            throw
        }
        return 'created'
    }
    if (-not $Force) { throw "Output directory already exists: $Destination (use -Force to preserve data and refresh program files)" }
    if (-not (Get-Item -LiteralPath $Destination).PSIsContainer) { throw "Output path is not a directory: $Destination" }

    if ($HasDataFrom) {
        $existingData = Join-Path $Destination 'data'
        $existingFiles = @(Get-ChildItem -LiteralPath $existingData -Recurse -File -Force -ErrorAction SilentlyContinue)
        if ($existingFiles.Count -gt 0) {
            $backup = Join-Path $Destination ('backup\maker-' + (Get-Date).ToString('yyyyMMdd-HHmmss'))
            New-Item -ItemType Directory -Force -Path $backup | Out-Null
            & robocopy $existingData (Join-Path $backup 'data') /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to back up existing data (exit $LASTEXITCODE)" }
            Write-Step "Existing data backed up to $backup\data"
        }
    }

    & robocopy $StagingDir $Destination /E /XD data backup /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Failed to publish program/support files (exit $LASTEXITCODE)" }
    $legacyLauncher = Join-Path $Destination 'OpenCode.exe'
    if (Test-Path -LiteralPath $legacyLauncher) { Remove-Item -LiteralPath $legacyLauncher -Force }
    $updateConfig = Join-Path $Destination 'resources\app-update.yml'
    if (Test-Path -LiteralPath $updateConfig) { Remove-Item -LiteralPath $updateConfig -Force }

    if ($HasDataFrom) {
        $stagingData = Join-Path $StagingDir 'data'
        foreach ($name in @('config', 'data')) {
            $source = Join-Path $stagingData $name
            $target = Join-Path $Destination ('data\' + $name)
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            & robocopy $source $target /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to copy data\$name (exit $LASTEXITCODE)" }
        }
    }

    Write-Checksums $Destination | Out-Null
    return 'updated'
}

# ---------- main ----------
try {
    if (-not $Launcher) {
        $Launcher = Join-Path $PayloadDir 'OpenCodeStart.exe'
    }
    else {
        $Launcher = Resolve-FullPath $Launcher
    }
    $OutputDir = Resolve-FullPath $OutputDir
    if (Test-Path -LiteralPath $OutputDir) {
        if (-not (Get-Item -LiteralPath $OutputDir).PSIsContainer) { throw "Output path is not a directory: $OutputDir" }
        if (-not $Force) { throw "Output directory already exists: $OutputDir (use -Force to preserve data and refresh program files)" }
    }
    if (-not (Test-Path -LiteralPath $Launcher)) { throw "Launcher not found: $Launcher" }

    Write-Step "OpenCode Desktop portable maker"
    Write-Step "Version: $Version"
    Write-Step "Payload: $PayloadDir"
    Write-Step "Output:  $OutputDir"

    $sevenZip = Resolve-SevenZip
    $installerInfo = Resolve-Installer
    Write-Step "Installer: $($installerInfo.Path) ($($installerInfo.Size) bytes, SHA256 $($installerInfo.Hash))"

    $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('opencode-maker-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $TempRoot | Out-Null
    $Staging = Join-Path $TempRoot 'output'
    New-Item -ItemType Directory -Force -Path $Staging | Out-Null

    $appStage = Expand-Installer $installerInfo.Path $sevenZip
    Test-AppPayload $appStage
    $officialAsarHash = Get-Sha256 (Join-Path $appStage 'resources\app.asar')

    Write-Step 'Copying program files'
    Copy-AppFiles $appStage $Staging
    Copy-SupportFiles $Staging
    $patch = Set-AsarPatch (Join-Path $Staging 'resources\app.asar')
    New-DataSkeleton $Staging

    if ($DataFrom) {
        Copy-DataFrom $DataFrom $Staging
    }

    Write-VersionsFile $Staging $installerInfo.Hash $installerInfo.Size $officialAsarHash $patch.AfterHash
    $entryCount = Write-Checksums $Staging
    $verifiedCount = Test-Checksums $Staging
    Write-Step "Self-check passed: $verifiedCount entries"

    $publish = Publish-Output $Staging $OutputDir -HasDataFrom:([bool]$DataFrom)
    if ($publish -eq 'created') { $CreatedOutput = $true }
    $Success = $true

    $launcherHash = Get-Sha256 (Join-Path $OutputDir 'OpenCodeStart.exe')
    $launcherSize = (Get-Item -LiteralPath (Join-Path $OutputDir 'OpenCodeStart.exe')).Length
    Write-Host ''
    Write-Host '[Make-Portable] SUCCESS'
    Write-Host "  Output:   $OutputDir"
    Write-Host "  Version:  $Version"
    Write-Host "  Launcher: OpenCodeStart.exe ($launcherSize bytes)"
    Write-Host "  Launcher SHA256: $launcherHash"
    Write-Host "  app.asar: $officialAsarHash -> $($patch.AfterHash)"
    Write-Host "  SHA256SUMS entries: $entryCount"
    if ($DataFrom) { Write-Host "  Data from: $DataFrom" }

    if (-not $NoLaunch) {
        Write-Step 'Starting OpenCodeStart.exe'
        Start-Process -FilePath (Join-Path $OutputDir 'OpenCodeStart.exe') -WorkingDirectory $OutputDir | Out-Null
    }
}
catch {
    $ExitCode = 1
    Write-Host "[Make-Portable] ERROR: $($_.Exception.Message)" -ForegroundColor Red
}
finally {
    if ($TempRoot -and (Test-Path -LiteralPath $TempRoot)) {
        Remove-Item -Recurse -Force -LiteralPath $TempRoot -ErrorAction SilentlyContinue
    }
    if (-not $Success -and $CreatedOutput -and $OutputDir -and (Test-Path -LiteralPath $OutputDir)) {
        Remove-Item -Recurse -Force -LiteralPath $OutputDir -ErrorAction SilentlyContinue
    }
}

exit $ExitCode
