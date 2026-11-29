@echo off
rem 8086 Atlas browser version: double-click to start. Nothing is installed.
setlocal
title 8086 Atlas
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve.ps1"
set "SERVER_EXIT=%errorlevel%"
if not "%SERVER_EXIT%"=="0" (
  echo.
  echo 8086 Atlas could not start. If this PC blocks PowerShell, tell the IT department:
  echo 8086 Atlas only needs to run serve.ps1 from this folder ^(no installation, no network^).
  pause
)
exit /b %SERVER_EXIT%
