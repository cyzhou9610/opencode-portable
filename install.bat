@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "ROOT=%~dp0"
set "EXE=%ROOT%OpenCode-Portable\OpenCodeStart.exe"
set "PS=powershell"
if exist "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "MSG=%ROOT%tools\Entry-Message.ps1"

rem Already initialized and no arguments: only show instructions (never launch).
if not "%~1"=="" goto :build
if not exist "%EXE%" goto :build
echo.
if exist "%MSG%" (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -File "%MSG%" -Kind install-already
) else (
  echo [install] already initialized: OpenCode-Portable\OpenCodeStart.exe exists.
  echo [install] Double-click Restart-OpenCode.bat to start or restart.
  echo [install] Run install.bat -Force to rebuild and keep data.
)
echo.
pause
exit /b 0

:build
set "CODE="
set "MAKER=%ROOT%_maker"
set "MAKERZIP=%ROOT%dist\OpenCodePortableMaker.zip"
if not exist "%ROOT%dist" mkdir "%ROOT%dist"
if not exist "%MAKERZIP%" (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/cyzhou9610/opencode-portable/main/dist/OpenCodePortableMaker.zip' -OutFile '%MAKERZIP%'"
  if errorlevel 1 goto :failed
)
rem Always refresh _maker from the current maker zip so stale files from older
rem versions (for example the old installer-executing Make-Portable.ps1) are never reused.
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Expand-Archive -LiteralPath '%MAKERZIP%' -DestinationPath '%MAKER%' -Force"
if errorlevel 1 goto :failed

rem Initialize only: always pass -NoLaunch so the app is never started here.
rem Drop a user-supplied -NoLaunch (duplicate switches are a PowerShell error)
rem and map -PortableDir to the maker's -OutputDir.
set "ARGS=-NoLaunch"
:argloop
if "%~1"=="" goto :argdone
if /i "%~1"=="-NoLaunch" goto :argskip
if /i "%~1"=="-PortableDir" goto :argmap
set ARGS=%ARGS% %1
shift
goto :argloop
:argmap
set ARGS=%ARGS% -OutputDir
shift
goto :argloop
:argskip
shift
goto :argloop
:argdone

pushd "%ROOT%"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%MAKER%\Make-Portable.ps1" %ARGS%
set "CODE=%ERRORLEVEL%"
popd
if not "%CODE%"=="0" goto :failed

echo.
if exist "%MSG%" (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -File "%MSG%" -Kind init-done
) else (
  echo [install] initialization finished. Double-click Restart-OpenCode.bat to start OpenCode.
)
echo.
pause
endlocal & exit /b 0

:failed
if not defined CODE set "CODE=1"
if "%CODE%"=="0" set "CODE=1"
echo.
if exist "%MSG%" (
  "%PS%" -NoProfile -ExecutionPolicy Bypass -File "%MSG%" -Kind init-failed -ExitCode %CODE%
) else (
  echo [install] initialization failed, exit code %CODE%. See errors above.
)
echo.
pause
endlocal & exit /b %CODE%
