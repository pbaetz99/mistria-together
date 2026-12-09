@echo off
rem Zeigt die gesicherten Spielstaende.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" staende
if errorlevel 1 echo.
echo.
pause
