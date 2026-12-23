@echo off
cd /d "%~dp0"
if exist "..\.git" (
  cd ..
  git pull
  cd windows
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
