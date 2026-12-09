@echo off
rem Prueft diesen PC und legt Meine-Erweiterung an.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" einrichten
if errorlevel 1 echo.
echo.
pause
