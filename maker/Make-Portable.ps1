#requires -Version 5.1
<#
.SYNOPSIS
    Build a portable OpenCode Desktop 2.6.7 directory from the official desktop ZIP.

.DESCRIPTION
    Pure PowerShell + the official OpenCode Desktop ZIP. No 7-Zip, Node.js, Bun,
    Python or Go is required at runtime or for packaging. No installer/setup
    executable and no staged app executable is ever executed: the official
    desktop ZIP is downloaded, verified by SHA256/size, extracted directly with
    .NET ZipFile, validated from file metadata/hashes, then copied and renamed.

    OpenCode Desktop 2.6 is a native Rust application: opencode-desktop.exe is
    a thin loader for opencode-desktop.dll, and opencode-cli.exe is the bundled
    sidecar. The extracted opencode-desktop.exe / opencode-desktop.dll are
    renamed together to OpenCode-Desktop.exe / OpenCode-Desktop.dll; all other
    official files are copied as-is. There is no app.asar and no patch step.

    Data is kept completely inside the portable directory; see the README
    inside the generated package.

.PARAMETER Zip
    Optional local official desktop ZIP (opencode-desktop-win-x64-v<version>.zip).
    When omitted, the script looks in its own directory and .\downloads for a
    matching archive, then downloads the official desktop ZIP from opencode.ai.
    Pinned versions verify SHA256 and size; other versions use the update feed
    only when its version matches the requested version.

.PARAMETER Version
    OpenCode Desktop version (default 2.6.7).

.PARAMETER OutputDir
    Destination directory (default .\OpenCode-Portable).

.PARAMETER Launcher
    Launcher executable (default payload\OpenCodeStart.exe).

.PARAMETER DataFrom
    Optional existing portable root (2.5.1 or 2.6). Copies data\config and
    data\data into the new portable output, plus data\cache when present
    (including data\cache\opencode for npm plugins and tools), the optional
    2.5.1 Electron seed (data\desktop ->
    data\rune\config\ai.opencode.desktop) or 2.6 data\rune\config and
    data\rune\data\rune-opencode (excluding the staged cli directory). After
    copying, plugin/extension/attachment paths (config\opencode\plugins,
    plugins-override, skills, agents, cli.json, rune\data\rune-opencode\plugins,
    rune\config\rune-opencode\plugins-override, data\browse,
    data\opencode\shell, data\opencode\tool-output) are counted and verified;
    a source path that is missing in the target or has a different file count
    fails the build. Existing target data is backed up first when -Force
    updates an existing output.

.PARAMETER NoLaunch
    Do not start OpenCodeStart.exe at the end.

.PARAMETER Force
    Allow an existing OutputDir. Program/support files are refreshed; data and
    backup are preserved.
#>
[CmdletBinding()]
param(
    [string]$Zip,
    [string]$Version = '2.6.7',
    [string]$OutputDir = '.\OpenCode-Portable',
    [string]$Launcher,
    [string]$DataFrom,
    [switch]$NoLaunch,
    [switch]$Force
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

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PayloadDir = Join-Path $ScriptDir 'payload'
$DownloadDir = Join-Path $ScriptDir 'downloads'
$SourceZipName = "opencode-desktop-win-x64-v$Version.zip"
$SourceUrlTemplate = "https://opencode.ai/files/bin/$Version/opencode-desktop-win-x64.zip"
$FeedUrl = 'https://opencode.ai/update/api/latest/desktop/opencode'
$PinnedArchives = @{
    '2.6.7' = @{
        Url = 'https://opencode.ai/files/bin/2.6.7/opencode-desktop-win-x64.zip'
        Sha256 = 'C5194E0850742C79403496AF2F9C116312911678E1F84B6EB7ACA7BB115AD5F8'
        Size = 209019258
    }
}
$PinnedSourceCommits = @{
    '2.6.7' = 'e78283a2217c8c7501c5b45a4687ab1781f8e8c2'
}
$PinnedFileHashes = @{
    '2.6.7' = @{
        'opencode-desktop.exe' = '660FF1DA85E1B54B0520412613BDB7A7B9E60871D352DAE731DA25F560AD0283'
        'opencode-desktop.dll' = '416C744C9722356DEE1B3168D9825300A37ED3525D3ED06838493D57AF6A4C1D'
        'opencode-cli.exe' = '28499B3E75EACB560F2C0DDFA83426A74AA9341B5EE589416ADAF69CE6A229BB'
    }
}

$TempRoot = $null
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

function Remove-TreeForce([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        try {
            Remove-Item -Recurse -Force -LiteralPath $Path -ErrorAction Stop
            return
        }
        catch {
            Start-Sleep -Milliseconds 300
        }
    }
    if (-not (Test-Path -LiteralPath $Path)) { return }
    # Windows PowerShell 5.1 Remove-Item fails on paths longer than 260 chars
    # (for example DataFrom snapshot pack files under %TEMP%). An empty
    # robocopy /MIR removes the tree with long-path support.
    $empty = Join-Path ([System.IO.Path]::GetTempPath()) ('opencode-empty-' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Force -Path $empty | Out-Null
        & robocopy $empty $Path /MIR /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
    }
    catch {
        # Best effort; the final check below reports any leftover.
    }
    finally {
        Remove-Item -LiteralPath $empty -Recurse -Force -ErrorAction SilentlyContinue
    }
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        try {
            Remove-Item -Recurse -Force -LiteralPath $Path -ErrorAction Stop
            return
        }
        catch {
            Start-Sleep -Milliseconds 300
        }
    }
}

function Get-ExpectedSourceArchive {
    param([bool]$HasLocalZip)
    if ($PinnedArchives.ContainsKey($Version)) {
        $pinned = $PinnedArchives[$Version]
        return [pscustomobject]@{
            Url = [string]$pinned.Url
            Sha256 = ([string]$pinned.Sha256).ToUpperInvariant()
            Size = [long]$pinned.Size
            Verified = $true
        }
    }
    try {
        $response = Invoke-WebRequest -Uri $FeedUrl -UseBasicParsing -TimeoutSec 60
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
        if ($feedVersion -ne $Version) {
            throw "update feed windows-x64 version is '$feedVersion', not '$Version'"
        }
        $url = ''
        if ($target.PSObject.Properties['url']) { $url = [string]$target.url }
        $sha = ''
        if ($target.PSObject.Properties['sha256']) { $sha = ([string]$target.sha256).ToUpperInvariant() }
        $size = 0
        if ($target.PSObject.Properties['size']) { $size = [long]$target.size }
        if ([string]::IsNullOrWhiteSpace($url) -or $sha -notmatch '^[0-9A-F]{64}$' -or $size -le 0) {
            throw 'update feed windows-x64 entry is missing url/sha256/size'
        }
        return [pscustomobject]@{ Url = $url; Sha256 = $sha; Size = $size; Verified = $true }
    }
    catch {
        if ($HasLocalZip) {
            Write-Warn "Could not obtain a published SHA256/size for desktop ZIP $Version ($($_.Exception.Message)); using the supplied local ZIP without external verification."
            return [pscustomobject]@{ Url = $SourceUrlTemplate; Sha256 = ''; Size = 0; Verified = $false }
        }
        throw "Could not resolve the official desktop ZIP for ${Version}: $($_.Exception.Message). Pass -Zip <opencode-desktop-win-x64-v$Version.zip>."
    }
}

function Resolve-SourceArchive {
    $expected = Get-ExpectedSourceArchive -HasLocalZip ([bool]$Zip)
    if ($Zip) {
        $path = Resolve-FullPath $Zip
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "desktop ZIP not found: $path" }
        $size = (Get-Item -LiteralPath $path).Length
        $hash = Get-Sha256 $path
        if ($expected.Sha256 -and $hash -ne $expected.Sha256) {
            throw "desktop ZIP SHA256 mismatch: expected $($expected.Sha256), got $hash ($path)"
        }
        if ($expected.Size -gt 0 -and $size -ne $expected.Size) {
            throw "desktop ZIP size mismatch: expected $($expected.Size), got $size ($path)"
        }
        if (-not $expected.Sha256) { Write-Warn "No published SHA256/size was available; desktop ZIP hash is $hash" }
        return [pscustomobject]@{ Path = $path; Hash = $hash; Size = $size; Url = $expected.Url; Name = $SourceZipName }
    }

    if (-not $expected.Sha256) {
        throw "No desktop ZIP was supplied and no published SHA256/size is available for $Version. Pass -Zip <opencode-desktop-win-x64-v$Version.zip>."
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($dir in @($ScriptDir, $DownloadDir)) {
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
        $exact = Join-Path $dir $SourceZipName
        if (Test-Path -LiteralPath $exact -PathType Leaf) { $candidates.Add($exact) }
        Get-ChildItem -LiteralPath $dir -File -Force -Filter 'opencode-desktop-win-x64*.zip' -ErrorAction SilentlyContinue |
            ForEach-Object { if (-not $candidates.Contains($_.FullName)) { $candidates.Add($_.FullName) } }
    }
    foreach ($candidate in $candidates) {
        $item = Get-Item -LiteralPath $candidate
        if ($item.Length -ne $expected.Size) { continue }
        if ((Get-Sha256 $candidate) -eq $expected.Sha256) {
            Write-Step "Using existing desktop ZIP: $candidate"
            return [pscustomobject]@{ Path = $candidate; Hash = $expected.Sha256; Size = $item.Length; Url = $expected.Url; Name = $SourceZipName }
        }
    }

    if (-not (Test-Path -LiteralPath $DownloadDir)) {
        New-Item -ItemType Directory -Force -Path $DownloadDir | Out-Null
    }
    $destination = Join-Path $DownloadDir $SourceZipName
    if (Test-Path -LiteralPath $destination) {
        $item = Get-Item -LiteralPath $destination
        if ($item.Length -eq $expected.Size -and (Get-Sha256 $destination) -eq $expected.Sha256) {
            Write-Step "Using downloaded desktop ZIP: $destination"
            return [pscustomobject]@{ Path = $destination; Hash = $expected.Sha256; Size = $item.Length; Url = $expected.Url; Name = $SourceZipName }
        }
        Remove-Item -LiteralPath $destination -Force
    }

    Write-Step "Downloading official desktop ZIP: $($expected.Url)"
    $partial = "$destination.part"
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    Invoke-WebRequest -Uri $expected.Url -OutFile $partial -UseBasicParsing -TimeoutSec 1800
    Move-Item -LiteralPath $partial -Destination $destination -Force
    $size = (Get-Item -LiteralPath $destination).Length
    if ($size -ne $expected.Size) {
        throw "Downloaded desktop ZIP size mismatch: expected $($expected.Size), got $size"
    }
    $hash = Get-Sha256 $destination
    if ($hash -ne $expected.Sha256) {
        throw "Downloaded desktop ZIP SHA256 mismatch: expected $($expected.Sha256), got $hash"
    }
    return [pscustomobject]@{ Path = $destination; Hash = $hash; Size = $size; Url = $expected.Url; Name = $SourceZipName }
}

function Expand-SourceArchive {
    param([string]$ZipPath)
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $stageDir = Join-Path $TempRoot 'source'
    if (Test-Path -LiteralPath $stageDir) { Remove-TreeForce $stageDir }
    New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
    Write-Step 'Extracting official desktop ZIP with .NET (no installer/executable is run)'
    $destRoot = (Resolve-FullPath $stageDir).TrimEnd('\') + '\'
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $archive.Entries) {
            $rel = $entry.FullName.Replace('/', '\')
            if ([string]::IsNullOrEmpty($rel)) { continue }
            if ($rel.StartsWith('\') -or $rel -match '^[A-Za-z]:') {
                throw "ZIP entry has an absolute path: $($entry.FullName)"
            }
            $target = Resolve-FullPath (Join-Path $stageDir $rel)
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
    Write-Step "Extracted desktop ZIP: $stageDir"
    return $stageDir
}

function Test-AppPayload([string]$StagedDir) {
    $requiredFiles = @(
        'opencode-desktop.exe',
        'opencode-desktop.dll',
        'opencode-cli.exe',
        'opencode-cli.version',
        'notification-icon.png',
        'LICENSE',
        'THIRD_PARTY_NOTICES.md'
    )
    foreach ($name in $requiredFiles) {
        $path = Join-Path $StagedDir $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Extracted desktop ZIP is missing $name : $StagedDir"
        }
        if ((Get-Item -LiteralPath $path).Length -le 0) {
            throw "Extracted file is empty: $path"
        }
    }
    $i18n = Join-Path $StagedDir 'i18n'
    if (-not (Test-Path -LiteralPath $i18n -PathType Container)) {
        throw "Extracted desktop ZIP is missing i18n directory: $StagedDir"
    }
    if (@(Get-ChildItem -LiteralPath $i18n -Recurse -File -Force -ErrorAction SilentlyContinue).Count -eq 0) {
        throw "Extracted i18n directory is empty: $i18n"
    }

    $cliVersionPath = Join-Path $StagedDir 'opencode-cli.version'
    $cliVersion = (Get-Content -LiteralPath $cliVersionPath -Raw).Trim()
    if ($cliVersion -ne $Version) {
        throw "opencode-cli.version is '$cliVersion', expected '$Version'"
    }

    $dllPath = Join-Path $StagedDir 'opencode-desktop.dll'
    $dllInfo = (Get-Item -LiteralPath $dllPath).VersionInfo
    if ($dllInfo.FileVersion -ne $Version) {
        throw "opencode-desktop.dll FileVersion is '$($dllInfo.FileVersion)', expected '$Version'"
    }
    if ($dllInfo.ProductVersion -ne $Version) {
        throw "opencode-desktop.dll ProductVersion is '$($dllInfo.ProductVersion)', expected '$Version'"
    }

    if ($PinnedFileHashes.ContainsKey($Version)) {
        $pinnedFiles = $PinnedFileHashes[$Version]
        foreach ($name in $pinnedFiles.Keys) {
            $path = Join-Path $StagedDir $name
            $actual = Get-Sha256 $path
            $expected = ([string]$pinnedFiles[$name]).ToUpperInvariant()
            if ($actual -ne $expected) {
                throw "$name SHA256 mismatch: expected $expected, got $actual"
            }
        }
    }

    Write-Step "Payload verified: version $Version, DLL $($dllInfo.FileVersion), CLI version '$cliVersion'"
}

function Copy-AppFiles([string]$StagedDir, [string]$Destination) {
    if (-not (Test-Path -LiteralPath $Destination)) {
        New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    }

    $renameMap = @{
        'opencode-desktop.exe' = 'OpenCode-Desktop.exe'
        'opencode-desktop.dll' = 'OpenCode-Desktop.dll'
    }
    $files = @(
        'opencode-desktop.exe',
        'opencode-desktop.dll',
        'opencode-cli.exe',
        'opencode-cli.version',
        'notification-icon.png',
        'LICENSE',
        'THIRD_PARTY_NOTICES.md'
    )
    foreach ($name in $files) {
        $targetName = $name
        if ($renameMap.ContainsKey($name)) { $targetName = $renameMap[$name] }
        $source = Join-Path $StagedDir $name
        $target = Join-Path $Destination $targetName
        Copy-Item -LiteralPath $source -Destination $target -Force
        if ((Get-Sha256 $target) -ne (Get-Sha256 $source)) {
            throw "Copied file hash mismatch: $target"
        }
    }

    $i18nSource = Join-Path $StagedDir 'i18n'
    $i18nTarget = Join-Path $Destination 'i18n'
    if (Test-Path -LiteralPath $i18nTarget) { Remove-Item -LiteralPath $i18nTarget -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $i18nTarget | Out-Null
    & robocopy $i18nSource $i18nTarget /E /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for i18n (exit $LASTEXITCODE)" }
}

function Copy-SupportFiles([string]$Destination) {
    $payloadTools = Join-Path $PayloadDir 'tools'
    $payloadDocs = Join-Path $PayloadDir 'docs'
    if (-not (Test-Path -LiteralPath $payloadTools -PathType Container)) { throw "payload tools not found: $payloadTools" }
    if (-not (Test-Path -LiteralPath $payloadDocs -PathType Container)) { throw "payload docs not found: $payloadDocs" }
    $destTools = Join-Path $Destination 'tools'
    $destDocs = Join-Path $Destination 'docs'
    New-Item -ItemType Directory -Force -Path $destTools | Out-Null
    New-Item -ItemType Directory -Force -Path $destDocs | Out-Null
    & robocopy $payloadTools $destTools /MIR /XD __pycache__ /XF *.pyc /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for tools (exit $LASTEXITCODE)" }
    & robocopy $payloadDocs $destDocs /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for docs (exit $LASTEXITCODE)" }
    foreach ($name in @('README.md', 'Restart-OpenCode.bat', 'Stop-OpenCode.bat')) {
        $source = Join-Path $PayloadDir $name
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "payload file not found: $source" }
        Copy-Item -LiteralPath $source -Destination (Join-Path $Destination $name) -Force
    }
    if (-not (Test-Path -LiteralPath $Launcher -PathType Leaf)) { throw "launcher not found: $Launcher" }
    Copy-Item -LiteralPath $Launcher -Destination (Join-Path $Destination 'OpenCodeStart.exe') -Force
}

function New-DataSkeleton([string]$Destination) {
    $data = Join-Path $Destination 'data'
    $relativeDirs = @(
        '',
        'logs',
        'data\opencode',
        'config\opencode',
        'cache',
        'state',
        'tmp',
        'home\AppData\Roaming',
        'home\AppData\Local',
        'home\AppData\LocalLow',
        'home\Documents',
        'home\Desktop',
        'rune\config',
        'rune\data',
        'rune\cache',
        'rune\state',
        'rune\logs',
        'rune\downloads'
    )
    foreach ($relative in $relativeDirs) {
        if ($relative -eq '') {
            New-Item -ItemType Directory -Force -Path $data | Out-Null
        }
        else {
            New-Item -ItemType Directory -Force -Path (Join-Path $data $relative) | Out-Null
        }
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $Destination 'backup') | Out-Null
}

function Get-PathFileCount([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return -1 }
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer) {
        return @(Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue).Count
    }
    return 1
}

function Test-DataFromPaths([string]$SourceData, [string]$DestData) {
    # Plugin/extension/attachment paths that must survive -DataFrom intact.
    $relativePaths = @(
        'config\opencode\plugins',
        'config\opencode\plugins-override',
        'config\opencode\skills',
        'config\opencode\agents',
        'config\opencode\cli.json',
        'rune\data\rune-opencode\plugins',
        'rune\config\rune-opencode\plugins-override',
        'data\browse',
        'data\opencode\shell',
        'data\opencode\tool-output'
    )
    $checked = 0
    foreach ($relative in $relativePaths) {
        $sourcePath = Join-Path $SourceData $relative
        if (-not (Test-Path -LiteralPath $sourcePath)) { continue }
        $destPath = Join-Path $DestData $relative
        $sourceCount = Get-PathFileCount $sourcePath
        $destCount = Get-PathFileCount $destPath
        if ($destCount -lt 0 -or $destCount -ne $sourceCount) {
            throw "DataFrom verification failed for data\$relative : source has $sourceCount file(s), target has $destCount ($destPath)"
        }
        Write-Step "Verified data\$relative : $destCount file(s)"
        $checked++
    }
    Write-Step "DataFrom verification passed: $checked path(s) checked"
    return $checked
}

function Copy-DataFrom([string]$SourceRoot, [string]$Destination) {
    $source = Resolve-FullPath $SourceRoot
    if (-not (Test-Path -LiteralPath $source -PathType Container)) { throw "DataFrom directory not found: $source" }
    $sourceData = Join-Path $source 'data'
    if (-not (Test-Path -LiteralPath (Join-Path $sourceData 'config') -PathType Container)) { throw "DataFrom has no data\config: $source" }
    if (-not (Test-Path -LiteralPath (Join-Path $sourceData 'data') -PathType Container)) { throw "DataFrom has no data\data: $source" }

    $destData = Join-Path $Destination 'data'
    & robocopy (Join-Path $sourceData 'config') (Join-Path $destData 'config') /E /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom config (exit $LASTEXITCODE)" }
    & robocopy (Join-Path $sourceData 'data') (Join-Path $destData 'data') /E /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom data (exit $LASTEXITCODE)" }
    Write-Step "Copied data\config and data\data from $source"

    $sourceCache = Join-Path $sourceData 'cache'
    if (Test-Path -LiteralPath $sourceCache -PathType Container) {
        $destCache = Join-Path $destData 'cache'
        & robocopy $sourceCache $destCache /E /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom cache (exit $LASTEXITCODE)" }
        $cacheCount = Get-PathFileCount $sourceCache
        $cacheDestCount = Get-PathFileCount $destCache
        if ($cacheDestCount -lt 0 -or $cacheDestCount -ne $cacheCount) {
            throw "DataFrom cache verification failed: source has $cacheCount file(s), target has $cacheDestCount ($destCache)"
        }
        Write-Step "Copied data\cache (including data\cache\opencode plugin cache when present) from $source : $cacheDestCount file(s)"
    }

    $sourceRune = Join-Path $sourceData 'rune'
    $sourceRuneConfig = Join-Path $sourceRune 'config'
    if (Test-Path -LiteralPath $sourceRuneConfig -PathType Container) {
        & robocopy $sourceRuneConfig (Join-Path $destData 'rune\config') /E /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom rune\config (exit $LASTEXITCODE)" }
        Write-Step "Copied data\rune\config from $source"
    }

    $sourceRuneData = Join-Path $sourceRune 'data\rune-opencode'
    if (Test-Path -LiteralPath $sourceRuneData -PathType Container) {
        $destRuneData = Join-Path $destData 'rune\data\rune-opencode'
        $cliDir = Join-Path $sourceRuneData 'cli'
        & robocopy $sourceRuneData $destRuneData /E /XD $cliDir /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom rune\data\rune-opencode (exit $LASTEXITCODE)" }
        Write-Step "Copied data\rune\data\rune-opencode (excluding cli) from $source"
    }

    $sourceDesktop = Join-Path $sourceData 'desktop'
    if (-not (Test-Path -LiteralPath $sourceRune -PathType Container)) {
        if (Test-Path -LiteralPath $sourceDesktop -PathType Container) {
            $seedTarget = Join-Path $destData 'rune\config\ai.opencode.desktop'
            & robocopy $sourceDesktop $seedTarget /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "robocopy failed for DataFrom desktop seed (exit $LASTEXITCODE)" }
            Write-Step "Copied 2.5.1 desktop seed data\desktop -> data\rune\config\ai.opencode.desktop"
        }
    }

    Test-DataFromPaths -SourceData $sourceData -DestData $destData | Out-Null
}

function Write-VersionsFile([string]$Destination, [string]$SourceName, [string]$SourceUrl, [string]$SourceHash, [long]$SourceSize) {
    $launcherPath = Join-Path $Destination 'OpenCodeStart.exe'
    $launcherHash = Get-Sha256 $launcherPath
    $launcherSize = (Get-Item -LiteralPath $launcherPath).Length
    $desktopExe = Join-Path $Destination 'OpenCode-Desktop.exe'
    $desktopDll = Join-Path $Destination 'OpenCode-Desktop.dll'
    $cliExe = Join-Path $Destination 'opencode-cli.exe'
    $cliVersionPath = Join-Path $Destination 'opencode-cli.version'
    $cliVersion = (Get-Content -LiteralPath $cliVersionPath -Raw).Trim()
    $sourceCommit = 'unknown'
    if ($PinnedSourceCommits.ContainsKey($Version)) { $sourceCommit = [string]$PinnedSourceCommits[$Version] }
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
        "| Source commit | ``$sourceCommit`` |",
        "| Source archive | ``$SourceName`` |",
        "| Source archive URL | $SourceUrl |",
        "| Source archive SHA256 | ``$SourceHash`` |",
        "| Source archive size | $SourceSize bytes |",
        "| opencode-cli.version | $cliVersion |",
        "| OpenCode-Desktop.exe SHA256 | ``$(Get-Sha256 $desktopExe)`` |",
        "| OpenCode-Desktop.exe size | $((Get-Item -LiteralPath $desktopExe).Length) bytes |",
        "| OpenCode-Desktop.dll SHA256 | ``$(Get-Sha256 $desktopDll)`` |",
        "| OpenCode-Desktop.dll size | $((Get-Item -LiteralPath $desktopDll).Length) bytes |",
        "| opencode-cli.exe SHA256 | ``$(Get-Sha256 $cliExe)`` |",
        "| opencode-cli.exe size | $((Get-Item -LiteralPath $cliExe).Length) bytes |",
        '| Portable launcher | OpenCodeStart.exe (Go, windowsgui) |',
        "| Launcher SHA256 | ``$launcherHash`` |",
        "| Launcher size | $launcherSize bytes |",
        '',
        '## Notes',
        '',
        "- Official OpenCode Desktop $Version Windows x64 build: native Rust desktop app (OpenCode-Desktop.exe loads OpenCode-Desktop.dll) with the bundled opencode-cli.exe sidecar.",
        '- The official desktop ZIP is extracted directly (no installer/setup executable and no staged app executable is run during init/update).',
        '- Official files are only renamed: opencode-desktop.exe -> OpenCode-Desktop.exe and opencode-desktop.dll -> OpenCode-Desktop.dll. No asar patch, no Electron files.',
        '- Data is redirected into this directory with RUNE_DIRS_ROOT, XDG_* / OPENCODE_CONFIG_DIR, portable USERPROFILE/HOME/APPDATA/LOCALAPPDATA and TEMP/TMP/TMPDIR.',
        '- The launcher selects a service port in 28895-28995 (never the installed app default 28894) and writes data\config\opencode\service.json.',
        '- Automatic updates are disabled (RUNE_DIRS_ROOT disables the updater; OPENCODE_DISABLE_AUTOUPDATE=1 is also set).',
        '- On first start the app copies the bundled CLI to data\rune\data\rune-opencode\cli\<version>-x64-<fingerprint>\ and downloads the browser engine on demand into data\rune\state\co.anomaly.opencode\browser-engine.',
        '- Stop with Stop-OpenCode.bat / tools\Stop-Portable.ps1; restart with Restart-OpenCode.bat; update with tools\Update-Portable.ps1 (or the repo root install.bat -Force).',
        ''
    )
    $path = Join-Path $Destination 'VERSIONS.md'
    [System.IO.File]::WriteAllLines($path, $lines, (New-Object System.Text.UTF8Encoding($false)))
}

function Write-Checksums([string]$Destination) {
    $root = (Resolve-FullPath $Destination).TrimEnd('\')
    $checksumPath = Join-Path $root 'SHA256SUMS.txt'
    $lines = New-Object System.Collections.Generic.List[string]
    $files = Get-ChildItem -LiteralPath $root -Recurse -File -Force | Sort-Object FullName
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/')
        if ($relative -like 'data/*') { continue }
        if ($relative -like 'backup/*') { continue }
        if ($relative -eq 'SHA256SUMS.txt') { continue }
        if ($relative -like '*/__pycache__/*') { continue }
        if ($relative -like '__pycache__/*') { continue }
        if ($relative -like '*.pyc') { continue }
        $hash = Get-Sha256 $file.FullName
        $lines.Add("$hash  $relative")
    }
    [System.IO.File]::WriteAllLines($checksumPath, $lines, (New-Object System.Text.UTF8Encoding($false)))
    Write-Step "SHA256SUMS.txt written: $checksumPath ($($lines.Count) entries)"
    return $lines.Count
}

function Test-Checksums([string]$Destination) {
    $root = (Resolve-FullPath $Destination).TrimEnd('\')
    $path = Join-Path $root 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "SHA256SUMS.txt not found: $path" }
    $lines = @(Get-Content -LiteralPath $path)
    $bad = 0
    foreach ($line in $lines) {
        if ($line -notmatch '^([0-9A-F]{64})  (.+)$') {
            $bad++
            continue
        }
        $file = Join-Path $root ($matches[2] -replace '/', '\')
        if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Sha256 $file) -ne $matches[1]) {
            $bad++
        }
    }
    if ($bad -ne 0) { throw "SHA256SUMS self-check failed: $bad bad entries in $path" }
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
            Remove-TreeForce $Destination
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

    Write-Step "Refreshing program/support files in $Destination (data and backup preserved)"
    & robocopy $StagingDir $Destination /MIR /XD data backup /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Failed to publish program/support files (exit $LASTEXITCODE)" }

    if ($HasDataFrom) {
        $stagingData = Join-Path $StagingDir 'data'
        foreach ($name in @('config', 'data')) {
            $source = Join-Path $stagingData $name
            $target = Join-Path $Destination ('data\' + $name)
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            & robocopy $source $target /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to copy data\$name (exit $LASTEXITCODE)" }
        }
        $stagedCache = Join-Path $stagingData 'cache'
        if ((Test-Path -LiteralPath $stagedCache -PathType Container) -and
            (@(Get-ChildItem -LiteralPath $stagedCache -Recurse -File -Force -ErrorAction SilentlyContinue).Count -gt 0)) {
            $target = Join-Path $Destination 'data\cache'
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            & robocopy $stagedCache $target /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to copy data\cache (exit $LASTEXITCODE)" }
        }
        $stagedRuneConfig = Join-Path $stagingData 'rune\config'
        if ((Test-Path -LiteralPath $stagedRuneConfig -PathType Container) -and
            (@(Get-ChildItem -LiteralPath $stagedRuneConfig -Recurse -File -Force -ErrorAction SilentlyContinue).Count -gt 0)) {
            $target = Join-Path $Destination 'data\rune\config'
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            & robocopy $stagedRuneConfig $target /E /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to copy data\rune\config (exit $LASTEXITCODE)" }
        }
        $stagedRuneData = Join-Path $stagingData 'rune\data\rune-opencode'
        if (Test-Path -LiteralPath $stagedRuneData -PathType Container) {
            $target = Join-Path $Destination 'data\rune\data\rune-opencode'
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            $cliDir = Join-Path $stagedRuneData 'cli'
            & robocopy $stagedRuneData $target /E /XD $cliDir /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "Failed to copy data\rune\data\rune-opencode (exit $LASTEXITCODE)" }
        }
    }

    New-DataSkeleton $Destination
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
    if (-not (Test-Path -LiteralPath $Launcher -PathType Leaf)) { throw "Launcher not found: $Launcher" }
    if ($DataFrom) {
        $DataFrom = Resolve-FullPath $DataFrom
    }

    Write-Step 'OpenCode Desktop portable maker'
    Write-Step "Version: $Version"
    Write-Step "Payload: $PayloadDir"
    Write-Step "Output:  $OutputDir"

    $sourceInfo = Resolve-SourceArchive
    Write-Step "Source archive: $($sourceInfo.Path) ($($sourceInfo.Size) bytes, SHA256 $($sourceInfo.Hash))"

    $TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('opencode-maker-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $TempRoot | Out-Null
    $Staging = Join-Path $TempRoot 'output'
    New-Item -ItemType Directory -Force -Path $Staging | Out-Null

    $stagedDir = Expand-SourceArchive -ZipPath $sourceInfo.Path
    Test-AppPayload -StagedDir $stagedDir

    Write-Step 'Copying program files'
    Copy-AppFiles -StagedDir $stagedDir -Destination $Staging
    Copy-SupportFiles -Destination $Staging
    New-DataSkeleton -Destination $Staging

    if ($DataFrom) {
        Copy-DataFrom -SourceRoot $DataFrom -Destination $Staging
    }

    Write-VersionsFile -Destination $Staging -SourceName $sourceInfo.Name -SourceUrl $sourceInfo.Url -SourceHash $sourceInfo.Hash -SourceSize $sourceInfo.Size
    $entryCount = Write-Checksums $Staging
    $verifiedCount = Test-Checksums $Staging
    Write-Step "Self-check passed: $verifiedCount entries"

    $publish = Publish-Output -StagingDir $Staging -Destination $OutputDir -HasDataFrom:([bool]$DataFrom)
    if ($publish -eq 'created') { $CreatedOutput = $true }
    $publishedCount = Test-Checksums $OutputDir
    Write-Step "Published package self-check passed: $publishedCount entries"

    $repoRoot = Split-Path -Parent $ScriptDir
    $defaultOutput = [System.IO.Path]::GetFullPath((Join-Path $repoRoot 'OpenCode-Portable'))
    if ((Test-Path -LiteralPath (Join-Path $repoRoot 'build.ps1') -PathType Leaf) -and
        [string]::Equals($OutputDir.TrimEnd('\'), $defaultOutput.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        Copy-Item -LiteralPath (Join-Path $OutputDir 'VERSIONS.md') -Destination (Join-Path $repoRoot 'VERSIONS.md') -Force
        Write-Step "Repo VERSIONS.md updated: $(Join-Path $repoRoot 'VERSIONS.md')"
    }

    $Success = $true
    $launcherHash = Get-Sha256 (Join-Path $OutputDir 'OpenCodeStart.exe')
    $launcherSize = (Get-Item -LiteralPath (Join-Path $OutputDir 'OpenCodeStart.exe')).Length
    $desktopExeHash = Get-Sha256 (Join-Path $OutputDir 'OpenCode-Desktop.exe')
    $desktopDllHash = Get-Sha256 (Join-Path $OutputDir 'OpenCode-Desktop.dll')
    $cliHash = Get-Sha256 (Join-Path $OutputDir 'opencode-cli.exe')
    Write-Host ''
    Write-Host '[Make-Portable] SUCCESS'
    Write-Host "  Output:   $OutputDir"
    Write-Host "  Version:  $Version"
    Write-Host "  Launcher: OpenCodeStart.exe ($launcherSize bytes)"
    Write-Host "  Launcher SHA256: $launcherHash"
    Write-Host "  OpenCode-Desktop.exe SHA256: $desktopExeHash"
    Write-Host "  OpenCode-Desktop.dll SHA256: $desktopDllHash"
    Write-Host "  opencode-cli.exe SHA256: $cliHash"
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
    if ($TempRoot) {
        Remove-TreeForce $TempRoot
        if (Test-Path -LiteralPath $TempRoot) {
            Write-Warn "Could not fully remove temporary directory: $TempRoot"
        }
    }
    if (-not $Success -and $CreatedOutput -and $OutputDir -and (Test-Path -LiteralPath $OutputDir)) {
        Remove-TreeForce $OutputDir
    }
}

exit $ExitCode
