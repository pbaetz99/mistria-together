@echo off
cd /d "%~dp0"
rem The execution policy is bypassed for this one call only, nothing stays changed.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Beta.ps1" -Action Off
echo.
pause
