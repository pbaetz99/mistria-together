@echo off
rem Oeffnet dein Tiled-Projekt (Karten zeichnen).
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" tiled
if errorlevel 1 echo.
echo.
pause
