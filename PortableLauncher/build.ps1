# Build the OpenCode portable launcher.
# Produces a static, console-free Windows executable (windowsgui subsystem).
[CmdletBinding()]
param(
    [string]$OutputPath,
    [string]$GoExe
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here

if (-not $OutputPath) {
    $OutputPath = Join-Path $root 'OpenCode-Portable\OpenCodeStart.exe'
}
elseif (-not [System.IO.Path]::IsPathRooted($OutputPath)) {
    # Resolve relative paths against the caller's current directory before
    # Push-Location changes it (e.g. -OutputPath build\OpenCodeStart-2.6.7.exe).
    $OutputPath = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $OutputPath))
}
if (-not $GoExe) {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Go\bin\go.exe'),
        'C:\Program Files\Go\bin\go.exe'
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { $GoExe = $candidate; break }
    }
    if (-not $GoExe) {
        $cmd = Get-Command go.exe -ErrorAction SilentlyContinue
        if ($cmd) { $GoExe = $cmd.Source }
    }
}
if (-not $GoExe -or -not (Test-Path -LiteralPath $GoExe)) {
    throw 'Go compiler not found. Pass -GoExe with the full path to go.exe.'
}

$outDir = Split-Path -Parent $OutputPath
if (-not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

Write-Host "Go:      $GoExe"
Write-Host "Source:  $here"
Write-Host "Output:  $OutputPath"

Push-Location $here
try {
    & $GoExe build -trimpath -buildvcs=false -ldflags '-s -w -H windowsgui' -o $OutputPath .
    if ($LASTEXITCODE -ne 0) {
        throw "go build failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

$item = Get-Item -LiteralPath $OutputPath
Write-Host ("Built {0} ({1} bytes), sha256={2}" -f $item.Name, $item.Length, (Get-FileHash -Algorithm SHA256 -LiteralPath $OutputPath).Hash)
