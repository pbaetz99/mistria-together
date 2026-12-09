@echo off
rem Baut die Erweiterung in dein Spiel ein. Doppelklick genuegt. Zum Entfernen: Einbauen.bat entfernen
setlocal
set "HIER=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%HIER%einbauen.ps1" %*
echo.
pause
