@echo off
rem Baut deine Erweiterung in dein Spiel ein und startet das Spiel.
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" ausprobieren
if errorlevel 1 echo.
echo.
pause
