@echo off
cd /d "%~dp0"
rem The execution policy is bypassed for this one call only, nothing stays changed.
set DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Beta.ps1" -Action On
echo.
pause
