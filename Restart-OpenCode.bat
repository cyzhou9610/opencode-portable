@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem Start/restart OpenCode: works from the portable root (OpenCodeStart.exe next
rem to this .bat) or from the repository root (OpenCode-Portable\OpenCodeStart.exe).
set "PORTABLE="
for %%I in ("%~dp0.") do if exist "%%~fI\OpenCodeStart.exe" set "PORTABLE=%%~fI"
if not defined PORTABLE for %%I in ("%~dp0OpenCode-Portable") do if exist "%%~fI\OpenCodeStart.exe" set "PORTABLE=%%~fI"
set "PS=powershell"
if exist "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "MSG=%~dp0tools\Entry-Message.ps1"
if not defined PORTABLE goto :missing

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%PORTABLE%\tools\Restart-Portable.ps1" -PortableRoot "%PORTABLE%"
set "CODE=%ERRORLEVEL%"
if not "%CODE%"=="0" goto :failed
endlocal & exit /b 0

:failed
echo.
if exist "%MSG%" (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -File "%MSG%" -Kind start-failed -ExitCode %CODE%
) else (
  echo [Restart-OpenCode] start/restart failed, exit code %CODE%. See errors above.
)
echo.
pause
endlocal & exit /b %CODE%

:missing
echo.
if exist "%MSG%" (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -File "%MSG%" -Kind not-initialized
) else (
  echo [OpenCode] not initialized: please run install.bat first.
)
echo [Restart-OpenCode] missing: "%~dp0OpenCodeStart.exe" or "%~dp0OpenCode-Portable\OpenCodeStart.exe"
echo.
pause
endlocal & exit /b 1
