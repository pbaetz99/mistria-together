@echo off
rem Packt Protokolle zusammen, die du an die Entwicklerin schicken kannst.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" fehlerbericht
if errorlevel 1 echo.
echo.
pause
