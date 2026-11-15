@echo off
rem Lens86 browser version: double-click to start. Nothing is installed.
title Lens86
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0serve.ps1"
if errorlevel 1 (
  echo.
  echo Lens86 could not start. If this PC blocks PowerShell, tell the IT department:
  echo Lens86 only needs to run serve.ps1 from this folder ^(no installation, no network^).
  pause
)
