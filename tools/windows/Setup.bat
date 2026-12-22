@echo off
cd /d "%~dp0"
rem The execution policy is bypassed for this one call only, nothing stays changed.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1" %*
echo.
pause
