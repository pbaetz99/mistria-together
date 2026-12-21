@echo off
cd /d "%~dp0"
rem Die Ausfuehrungsrichtlinie wird nur fuer diesen einen Aufruf umgangen, nichts bleibt veraendert.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1" %*
echo.
pause
