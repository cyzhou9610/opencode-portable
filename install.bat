@echo off
setlocal
set "ROOT=%~dp0"
if exist "%ROOT%OpenCode-Portable\OpenCodeStart.exe" if "%~1"=="" (
  start "" "%ROOT%OpenCode-Portable\OpenCodeStart.exe"
  exit /b 0
)
set "MAKER=%ROOT%_maker"
set "MAKERZIP=%ROOT%dist\OpenCodePortableMaker.zip"
if not exist "%MAKER%\init.bat" (
  if not exist "%ROOT%dist" mkdir "%ROOT%dist"
  if not exist "%MAKERZIP%" (
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/cyzhou9610/opencode-portable/main/dist/OpenCodePortableMaker.zip' -OutFile '%MAKERZIP%'"
  )
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Expand-Archive -LiteralPath '%MAKERZIP%' -DestinationPath '%MAKER%' -Force"
)
pushd "%ROOT%"
call "%MAKER%\init.bat" %*
set "CODE=%ERRORLEVEL%"
popd
if not "%CODE%"=="0" pause
endlocal & exit /b %CODE%
