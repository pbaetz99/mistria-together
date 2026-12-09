@echo off
rem Legt eine neue Figur, einen neuen Gegenstand, eine neue Quest ... aus einer Vorlage an.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" neu
if errorlevel 1 echo.
echo.
pause
