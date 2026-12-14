@echo off
setlocal
echo [Update-OpenCode] stopping portable processes first (best effort)...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Stop-Portable.ps1"
set "STOPCODE=%ERRORLEVEL%"
if not "%STOPCODE%"=="0" echo [Update-OpenCode] Stop-Portable exited %STOPCODE% (continuing; Update will refuse if still running)
echo.
echo [Update-OpenCode] starting upgrade...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Update-Portable.ps1" %*
set "CODE=%ERRORLEVEL%"
echo.
if "%CODE%"=="0" (
    echo [Update-OpenCode] SUCCESS
) else (
    echo [Update-OpenCode] FAILED with exit code %CODE%
)
pause
endlocal & exit /b %CODE%
