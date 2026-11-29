@echo off
rem 8086 Atlas kit: picks the right version for this PC by itself.
rem   64-bit Windows 10 / 11  ->  the Windows program (fastest)
rem   anything else           ->  the browser version (32-bit, Windows 7...)
setlocal
set "ARCH=%PROCESSOR_ARCHITECTURE%"
if defined PROCESSOR_ARCHITEW6432 set "ARCH=%PROCESSOR_ARCHITEW6432%"
if /i not "%ARCH%"=="AMD64" goto web
rem Windows 10 and 11 both report kernel version 10.0.
ver | "%SystemRoot%\System32\findstr.exe" /r /c:" 10\.0\." >nul
if errorlevel 1 goto web
set "NATIVE=%~dp0windows64"
if not exist "%NATIVE%\8086Atlas.exe" goto web
if not exist "%NATIVE%\data\app.so" goto web
if not exist "%NATIVE%\data\icudtl.dat" goto web
if not exist "%NATIVE%\data\flutter_assets\AssetManifest.bin" goto web
start "" /d "%NATIVE%" /wait "%NATIVE%\8086Atlas.exe"
if "%errorlevel%"=="0" exit /b 0
echo 8086 Atlas could not start the Windows app. Opening the browser version.

:web
if not exist "%~dp0web\Start-8086Atlas.cmd" (
  echo The 8086 Atlas web launcher is missing. Unzip the whole kit and try again.
  pause
  exit /b 1
)
call "%~dp0web\Start-8086Atlas.cmd"
exit /b %errorlevel%
