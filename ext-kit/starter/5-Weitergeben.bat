@echo off
rem Packt deine Erweiterung fuer deine Mitspielerin (eine .zip-Datei).
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" weitergeben
if errorlevel 1 echo.
echo.
pause
