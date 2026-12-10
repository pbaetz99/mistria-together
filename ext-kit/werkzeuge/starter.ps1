# Starter der Baukasten-Werkzeuge (Windows PowerShell 5.1). Sucht Python, ruft werkzeuge\baukasten.py auf. Laedt nichts aus dem Internet.
param([Parameter(Mandatory = $true)][string]$Befehl, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$ErrorActionPreference = 'Stop'
$env:PYTHONDONTWRITEBYTECODE = '1'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$Werk = $PSScriptRoot
$Root = Split-Path -Parent $Werk
$Arb = Join-Path $Root 'Meine-Erweiterung'

function Finde-Python {
    $eingebaut = Join-Path (Join-Path $Werk 'python') 'python.exe'
    $kand = @()
    if (Test-Path -LiteralPath $eingebaut) { $kand += ,@($eingebaut) }
    $kand += ,@('py', '-3')
    $kand += ,@('python')
    foreach ($k in $kand) {
        try {
            $exe = $k[0]; $arg = @($k | Select-Object -Skip 1)
            $v = & $exe @arg -I -c "import sys; print('%d.%d' % sys.version_info[:2])" 2>$null
            if ($LASTEXITCODE -eq 0 -and $v -match '^(\d+)\.(\d+)$' -and ([int]$Matches[1] -gt 3 -or ([int]$Matches[1] -eq 3 -and [int]$Matches[2] -ge 11))) { return ,(@($exe) + $arg) }
        } catch { }
    }
    return $null
}

try {
    if ($Befehl -eq 'tiled') {
        $t = $null
        foreach ($p in @("$env:ProgramFiles\Tiled\tiled.exe", "${env:ProgramFiles(x86)}\Tiled\tiled.exe", "$env:LOCALAPPDATA\Programs\Tiled\tiled.exe")) { if (Test-Path -LiteralPath $p) { $t = $p; break } }
        if (-not $t) { Write-Host 'Tiled wurde nicht gefunden. Installiere Tiled (Download-Seite https://www.mapeditor.org, Version 1.11 oder neuer) und versuche es noch einmal.' -ForegroundColor Yellow; exit 1 }
        Start-Process -FilePath $t -ArgumentList ('"' + (Join-Path $Arb 'Baukasten.tiled-project') + '"')
        Write-Host 'Tiled wird geoeffnet.'; exit 0
    }
    $py = Finde-Python
    if (-not $py) {
        Write-Host ''
        Write-Host 'Python 3.11 oder neuer wurde auf diesem PC nicht gefunden.' -ForegroundColor Yellow
        Write-Host 'So geht es weiter: Oeffne https://www.python.org/downloads/ , lade "Python 3" herunter und installiere es.'
        Write-Host 'Wichtig: Setze im ersten Fenster des Installers den Haken bei "Add python.exe to PATH". Danach diese Datei noch einmal doppelklicken.'
        exit 1
    }
    $arg = @($py | Select-Object -Skip 1)
    $script = Join-Path $Werk 'baukasten.py'
    if ($Befehl -eq 'neu' -and -not $Rest) {
        & $py[0] @arg -I -X utf8 $script neu $Arb
        $typ = Read-Host 'Was soll neu angelegt werden (zum Beispiel figur)'
        $name = Read-Host 'Name (nur a-z, 0-9 und _, zum Beispiel baecker)'
        $Rest = @($typ, $name)
    }
    if ($Befehl -eq 'staende' -and -not $Rest) {
        & $py[0] @arg -I -X utf8 $script staende $Arb
        $sich = Read-Host 'Zum Zurueckspielen den Namen der Sicherung eintippen (leer lassen: nichts aendern)'
        if ($sich) { $Rest = @('--wiederherstellen', $sich) } else { exit 0 }
    }
    if ($Befehl -eq 'einbauen') {
        $zip = if ($Rest) { $Rest[0] } else { '' }
        if (-not $zip) {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Title = 'Erweiterung auswaehlen (.zip-Datei, die dir jemand geschickt hat)'
            $dlg.Filter = 'Erweiterung (*.zip)|*.zip'
            if ($dlg.ShowDialog() -ne 'OK') { Write-Host 'Nichts ausgewaehlt. Es wurde nichts veraendert.'; exit 1 }
            $zip = $dlg.FileName
        }
        $Rest = @('--paket', $zip)
    }
    & $py[0] @arg -I -X utf8 $script $Befehl $Arb @Rest
    exit $LASTEXITCODE
} catch {
    Write-Host ''
    Write-Host "Das Starten ist nicht gelungen: $($_.Exception.Message)" -ForegroundColor Red
    exit 3
}
