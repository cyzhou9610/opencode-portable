@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Make-Portable.ps1" %*
set "CODE=%ERRORLEVEL%"
echo.
if "%CODE%"=="0" (echo [Make-Portable] SUCCESS) else (echo [Make-Portable] FAILED %CODE%)
pause
endlocal & exit /b %CODE%
