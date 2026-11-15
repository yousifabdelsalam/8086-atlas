@echo off
rem Lens86 kit: picks the right version for this PC by itself.
rem   64-bit Windows 10 / 11  ->  the Windows program (fastest)
rem   anything else           ->  the browser version (32-bit, Windows 7...)
setlocal
set ARCH=%PROCESSOR_ARCHITECTURE%
if defined PROCESSOR_ARCHITEW6432 set ARCH=%PROCESSOR_ARCHITEW6432%
set MAJOR=0
for /f "tokens=4 delims=. " %%i in ('ver') do set MAJOR=%%i
if /i "%ARCH%"=="AMD64" if %MAJOR% GEQ 10 if exist "%~dp0windows64\Lens86.exe" (
  start "" "%~dp0windows64\Lens86.exe"
  exit /b 0
)
call "%~dp0web\Start-Lens86.cmd"
