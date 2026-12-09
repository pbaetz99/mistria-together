@echo off
rem Nimmt die Erweiterung wieder aus dem Spiel.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" entfernen
if errorlevel 1 echo.
echo.
pause
