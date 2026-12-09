@echo off
rem Holt Kacheln, Katalog und Kennungslisten aus deinem Spiel (bleibt auf diesem PC).
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" holen
if errorlevel 1 echo.
echo.
pause
