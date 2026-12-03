@echo off
setlocal
cd /d "%~dp0"
if not exist "diagnose.ps1" (
  echo Missing diagnose.ps1. Download both files into the same folder.
  pause
  exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0diagnose.ps1"
set "RC=%ERRORLEVEL%"
echo.
echo Exit code: %RC%
pause
exit /b %RC%
