@echo off
rem Oeffnet dein Tiled-Projekt (Karten zeichnen).
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" tiled
if errorlevel 1 echo.
echo.
pause
