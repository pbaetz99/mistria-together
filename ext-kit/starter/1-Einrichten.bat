@echo off
rem Prueft diesen PC und legt Meine-Erweiterung an.
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" einrichten
if errorlevel 1 echo.
echo.
pause
