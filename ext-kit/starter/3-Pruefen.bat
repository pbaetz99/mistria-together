@echo off
rem Prueft deine Erweiterung und sagt, was noch fehlt.
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" pruefen
if errorlevel 1 echo.
echo.
pause
