@echo off
rem Baut eine Erweiterung ein, die dir jemand geschickt hat: doppelklicken und die .zip-Datei waehlen. Die Datei nicht auf dieses Symbol ziehen (der Dateiname wuerde von cmd gelesen, bevor das Werkzeug ihn pruefen kann).
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0werkzeuge\starter.ps1" einbauen
echo.
pause
