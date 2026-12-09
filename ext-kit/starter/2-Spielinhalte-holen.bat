@echo off
rem Holt Kacheln, Katalog und Kennungslisten aus deinem Spiel (bleibt auf diesem PC).
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" holen
if errorlevel 1 echo.
echo.
pause
