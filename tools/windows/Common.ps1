# Gemeinsame Teile von Setup.ps1 und Uninstall.ps1. Nichts hier schaltet Windows-Schutz ab, ändert die Firewall,
# Steam-Startoptionen oder etwas außerhalb von HKCU. Registry wird nur gelesen, mit einer Ausnahme: HKCU-Run-Werte, die ein
# Relay starten, entfernt Remove-OldStartupLinks.
$ErrorActionPreference = 'Stop'

$SteamAppId = '2142790'
# Offizieller Release von Garethp/Mods-of-Mistria-Installer, Windows-CLI. Hash laut GitHub-API (asset.digest).
$MomiAsset  = 'ModsOfMistriaInstaller-cli.exe'
$MomiUrl    = "https://github.com/Garethp/Mods-of-Mistria-Installer/releases/download/v0.18.0/$MomiAsset"
$MomiSha256 = 'db3351b49fa60671406f5718d67b3bd3b2348d8907e3c4a1a1a7fff0c39e76a9'

$AppDir      = Join-Path $env:LOCALAPPDATA 'MistriaMultiplayer'
$RelayExe    = Join-Path $AppDir 'mt-relay.exe'
$WindowedExe = Join-Path $AppDir 'mt-relay-mit-Fenster.exe'
# 4.x names (until 5.5.2): a machine that was set up or updated before the rename may still have them, next to or instead of the new ones.
$OldRelayExe    = Join-Path $AppDir 'MomiMpRelay.exe'
$OldWindowedExe = Join-Path $AppDir 'MomiMpRelay-mit-Fenster.exe'
$StartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'Mistria Co-op Helper.lnk'

function Step($text) { Write-Host ''; Write-Host $text -ForegroundColor Cyan }
function Ok($text)   { Write-Host "  $text" -ForegroundColor Green }
function Note($text) { Write-Host "  $text" }
function Warn($text) { Write-Host "  $text" -ForegroundColor Yellow }

function Get-SteamPath {
    $p = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $p) { throw 'Steam wurde auf diesem PC nicht gefunden. Ist Steam installiert und schon einmal gestartet worden?' }
    return $p
}

# Spielordner über die Steam-Bibliotheken (libraryfolders.vdf) und das Manifest der App. Steam schreibt beide als UTF-8 ohne BOM.
function Find-GameDir($steam) {
    $libs = @($steam)
    $vdf = Join-Path (Join-Path $steam 'steamapps') 'libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw -Encoding UTF8), '"path"\s+"([^"]+)"')) {
            $libs += ($m.Groups[1].Value -replace '\\\\', '\')
        }
    }
    foreach ($lib in @($libs | Select-Object -Unique)) {
        $apps = Join-Path $lib 'steamapps'
        $acf  = Join-Path $apps "appmanifest_$SteamAppId.acf"
        if (-not (Test-Path -LiteralPath $acf)) { continue }
        $dir = 'Fields of Mistria'
        if ((Get-Content -LiteralPath $acf -Raw -Encoding UTF8) -match '"installdir"\s+"([^"\\/]+)"') { $dir = $Matches[1] }
        $game = Join-Path (Join-Path $apps 'common') $dir
        if (Test-Path -LiteralPath $game) { return $game }
    }
    throw 'Fields of Mistria ist über Steam nicht installiert (oder noch nicht fertig geladen). Bitte zuerst installieren und einmal starten.'
}

# Every relay of either name family, also one started by hand from an unpacked package: it would hold the single-instance
# lock, so the new relay would quit at once and the old version keep running.
function Stop-OwnRelay {
    # Stop-Process only starts the end (asynchronous); wait until the exe file is free before it is replaced or deleted.
    Get-Process -Name 'mt-relay','mt-relay-mit-Fenster','MomiMpRelay','MomiMpRelay-mit-Fenster' -ErrorAction SilentlyContinue | Stop-Process -Force -PassThru |
        Wait-Process -Timeout 10 -ErrorAction SilentlyContinue
}

# Alte, von Hand angelegte Autostart-Einträge auf eine mt-relay*.exe oder MomiMpRelay*.exe (Verknüpfungen im Autostart-Ordner und
# HKCU-Run-Werte): sonst startet bei der Anmeldung ein zweites, altes Relay neben unserem, oder der Eintrag zeigt nach dem Löschen
# der alten Exe ins Leere. Gelöscht wird nur der Eintrag, nie das Programm, auf das er zeigt. Vor Remove-RelayFiles aufrufen.
function Remove-OldStartupLinks {
    $shell = New-Object -ComObject WScript.Shell
    $removed = 0
    foreach ($l in @(Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('Startup')) -Filter '*.lnk' -File -ErrorAction SilentlyContinue)) {
        if ($l.FullName -eq $StartupLink) { continue }
        try { $name = [IO.Path]::GetFileName([string]$shell.CreateShortcut($l.FullName).TargetPath) } catch { continue }
        if ($name -like 'mt-relay*.exe' -or $name -like 'MomiMpRelay*.exe') {
            Remove-Item -LiteralPath $l.FullName -Force
            $removed++
        }
    }
    $run = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run', $true)
    if ($run) {
        foreach ($n in @($run.GetValueNames())) {
            if ([string]$run.GetValue($n) -match '(^|[\\/"\s])(mt-relay|MomiMpRelay)(-mit-Fenster)?\.exe') {
                $run.DeleteValue($n)
                $removed++
            }
        }
        $run.Close()
    }
    if ($removed -gt 0) { Note "Alte Autostart-Einträge entfernt: $removed" }
}

# The relay files of one name family (exe, windowed exe, and what an update leaves next to them).
function Remove-RelayFiles([string[]]$exes) {
    foreach ($exe in $exes) {
        foreach ($ext in '', '.old', '.new', '.bad') { Remove-Item -LiteralPath "$exe$ext" -Force -ErrorAction SilentlyContinue }
    }
}

# Sicherungen und halbe Entpackungen des Auto-Updates. In mods\ liest MOMI sie als zweiten Mod "Multiplayer". Setup und
# Uninstall stellen den Mod selbst vollständig her, die Sicherung wird danach nicht mehr gebraucht.
function Remove-ModBackups($game) {
    $mods = Join-Path $game 'mods'
    if (Test-Path -LiteralPath $mods) {
        Get-ChildItem -LiteralPath $mods -Directory -Force |
            Where-Object { $_.Name -like 'Multiplayer.bak-*' -or $_.Name -like '.Multiplayer.new-*' -or $_.Name -eq '.MistriaTogetherExt.new' } |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force }
    }
    $bak = Join-Path $game 'momi-mp-backup'   # wie UpdateInstaller.BackupDir im Relay
    if (Test-Path -LiteralPath $bak) { Remove-Item -LiteralPath $bak -Recurse -Force }
}

# Die Kennung eines Erweiterungspakets (name in fiddle\mt_ext\paket.toml), sonst ''. Gleiche Regel wie ExtPackage im Relay.
function Get-ExtName($dir) {
    $toml = Get-Content -LiteralPath (Join-Path (Join-Path (Join-Path $dir 'fiddle') 'mt_ext') 'paket.toml') -Raw -ErrorAction SilentlyContinue
    $m = [regex]::Match([string]$toml, '(?m)^\s*name\s*=\s*"([a-z0-9_]{1,32})"')
    if ($m.Success) { $m.Groups[1].Value } else { '' }
}

function Assert-GameClosed {
    if (Get-Process -Name 'FieldsOfMistria*' -ErrorAction SilentlyContinue) {
        throw 'Fields of Mistria läuft noch. Bitte das Spiel beenden und dann noch einmal doppelklicken.'
    }
}

# MOMI (Windows-CLI) laden und gegen den festen SHA256 prüfen; ein schon geladenes, passendes bleibt liegen.
function Get-Momi {
    $dir = Join-Path $AppDir 'momi'
    $exe = Join-Path $dir $MomiAsset
    New-Item -ItemType Directory -Force $dir | Out-Null
    if ((Test-Path -LiteralPath $exe) -and (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -eq $MomiSha256) { return $exe }
    Note 'Lade MOMI v0.18.0 von GitHub (etwa 130 MB, das dauert ein paar Minuten) ...'
    $part = "$exe.part"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'   # sonst ist Invoke-WebRequest in Windows PowerShell 5.1 sehr langsam
    Invoke-WebRequest -Uri $MomiUrl -OutFile $part -UseBasicParsing
    if ((Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash -ne $MomiSha256) {
        Remove-Item -LiteralPath $part -Force
        throw 'Die geladene MOMI-Datei stimmt nicht mit der erwarteten Prüfsumme überein. Aus Sicherheitsgründen wird sie nicht ausgeführt.'
    }
    Move-Item -LiteralPath $part -Destination $exe -Force
    return $exe
}

# MOMI ohne Fenster-Eingabe laufen lassen (am Ende wartet es auf eine Taste; mit umgeleiteter Eingabe endet es mit
# einem harmlosen Fehler wie unter Linux). Gibt den Pfad des Protokolls zurück.
function Invoke-Momi($exe) {
    $log = Join-Path $AppDir 'momi-log.txt'
    $in  = Join-Path $AppDir 'momi-in.txt'
    Set-Content -LiteralPath $in -Value ''
    $p = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -NoNewWindow -PassThru `
        -RedirectStandardInput $in -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    if (-not $p.WaitForExit(600000)) { $p.Kill() }
    return $log
}

# $null = MOMI hat den Mod eingebaut (gleiche Erfolgszeilen wie tools/deploy.sh), sonst der Grund.
function Test-MomiLog($text, $game, [bool]$withExt = $false) {
    $text = [string]$text
    $m = [regex]::Match($text, 'Guessed Location:\s*(.+)')
    if ($m.Success) {
        $seen = $m.Groups[1].Value.Trim().TrimEnd('\', '/') -replace '/', '\'
        if ($seen -ne ($game.TrimEnd('\', '/') -replace '/', '\')) { return "MOMI hat einen anderen Spielordner gewählt: $seen" }
    }
    if ($text -notmatch 'compile gate: OK') {
        # 0xC0000135 (DLL fehlt): dem Spiel fehlt VCRUNTIME140.dll, Steam installiert sie beim ersten Spielstart.
        if ($text -match '-1073741515|0xC0000135') { return 'Das Spiel startet auf diesem PC noch nicht, weil ein Windows-Baustein fehlt. Bitte Fields of Mistria einmal über Steam starten und wieder beenden, dann Setup.bat noch einmal doppelklicken.' }
        # MOMI liest libraryfolders.vdf nicht: Liegt die Steam-Bibliothek nicht an einem üblichen Ort, fehlt die Zeile ganz.
        if (-not $m.Success) { return "MOMI findet das Spiel nicht. Es sucht nur an den üblichen Steam-Orten, dein Spiel liegt aber in: $game`n  Abhilfe steht in LIES-MICH.txt unter `"Wenn es nicht klappt`"." }
        return 'MOMI meldet keinen erfolgreichen Prüflauf (compile gate).'
    }
    # MOMI lässt einen Mod aus, der sich nicht übersetzen lässt, und schreibt trotzdem "compile gate: OK". Je Mod urteilen:
    # nur UNSERE Mods zählen, ein ausgelassener fremder Mod ist kein Fehlschlag (Get-MomiForeign nennt ihn).
    $skipped = @([regex]::Matches($text, "skipped mod '([^']+)'") | ForEach-Object { $_.Groups[1].Value })
    $installing = @([regex]::Matches($text, '(?m)^\s*Installing (\S+) ') | ForEach-Object { $_.Groups[1].Value })
    if ($skipped.Count -gt 0 -or $installing.Count -gt 0) {
        if (@($skipped | Where-Object { $_ -like 'mistria_together.*' }).Count -gt 0) { return 'MOMI hat den Mod ausgelassen, weil er nicht zu dieser Spielversion passt. Bitte sag Bescheid, dann kommt ein passendes Update.' }
        if ($installing -cnotcontains 'Multiplayer') { return 'MOMI hat unseren Mod nicht eingebaut.' }
        if ($withExt -and ($installing -cnotcontains 'MistriaTogetherExt')) { return 'MOMI hat das Erweiterungspaket nicht eingebaut.' }
        # Die Summe muss trotzdem mindestens einen eingebauten Mod nennen (eine Zeile "Installing" kommt vor dem Schreiben).
        if ([regex]::Match($text, '(\d+) mod\(s\) installed').Groups[1].Value -notmatch '[1-9]') { return 'MOMI meldet keine installierten Mods.' }
        return $null
    }
    # Keine Zeilen je Mod: die Summen.
    $n = [regex]::Match($text, '(\d+) mod\(s\) installed(?:, (\d+) skipped)?')
    if ($n.Groups[2].Value -match '[1-9]') { return 'MOMI hat den Mod ausgelassen, weil er nicht zu dieser Spielversion passt. Bitte sag Bescheid, dann kommt ein passendes Update.' }
    if ($n.Groups[1].Value -notmatch '[1-9]') { return 'MOMI meldet keine installierten Mods.' }
    return $null
}

# Fremde Mods (nicht von uns), die MOMI ausgelassen hat: je Kennung ein Eintrag.
function Get-MomiForeign($text) {
    @([regex]::Matches([string]$text, "skipped mod '([^']+)'") | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -notlike 'mistria_together.*' })
}
