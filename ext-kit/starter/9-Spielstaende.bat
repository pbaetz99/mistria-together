@echo off
rem Zeigt die gesicherten Spielstaende.
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" staende
if errorlevel 1 echo.
echo.
pause
