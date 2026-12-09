@echo off
rem Baut eine Erweiterung ein, die dir jemand geschickt hat (.zip-Datei auf dieses Symbol ziehen oder doppelklicken und die Datei waehlen).
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" einbauen "%~1"
echo.
pause
