#requires -Version 5.1
<#
.SYNOPSIS
    Print user-facing entry messages for the pure-ASCII .bat wrappers.

.DESCRIPTION
    The entry .bat files (install.bat, Restart-OpenCode.bat, Stop-OpenCode.bat)
    are pure ASCII with no BOM and no chcp so cmd.exe parses them correctly
    under any default code page (including CP936).  Their Chinese messages are
    printed by this UTF-8-with-BOM PowerShell helper instead; Windows
    PowerShell 5.1 reads the BOM reliably and renders Chinese through the
    console API in CP936 consoles.

    This helper is read-only: it writes only to the host and always exits 0.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('install-already', 'not-initialized', 'init-done', 'init-failed', 'start-failed', 'stop-failed')]
    [string]$Kind,
    [int]$ExitCode = 0
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Previous helpers (for example Make-Portable.ps1 / Restart-Portable.ps1) may
# have switched the shared console output code page to UTF-8.  Restore the
# default OEM code page (CP936 on Chinese Windows) for this console so both
# real console rendering and redirected output use the console's default
# encoding, matching the plain cmd.exe environment these .bat entries start in.
try {
    $oemCodePage = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage
    [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding($oemCodePage)
}
catch {
}

switch ($Kind) {
    'install-already' {
        Write-Host '[install] 已经初始化：OpenCode-Portable\OpenCodeStart.exe 已存在，无需重新生成。'
        Write-Host '[install] 启动/重启 OpenCode 请双击 Restart-OpenCode.bat。'
        Write-Host '[install] 如需重新生成（保留数据），请运行：install.bat -Force'
    }
    'not-initialized' {
        Write-Host '[OpenCode] 尚未初始化，请先双击 install.bat 完成初始化。'
    }
    'init-done' {
        Write-Host '[install] 初始化完成。请双击 Restart-OpenCode.bat 启动 OpenCode。'
    }
    'init-failed' {
        Write-Host "[install] 初始化失败（退出码 $ExitCode）。请查看上面的错误信息。"
    }
    'start-failed' {
        Write-Host "[Restart-OpenCode] 启动/重启失败（退出码 $ExitCode）。请查看上面的错误信息。"
    }
    'stop-failed' {
        Write-Host "[Stop-OpenCode] 停止失败（退出码 $ExitCode）。请查看上面的错误信息。"
    }
}

exit 0
