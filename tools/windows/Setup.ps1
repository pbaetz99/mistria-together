# Einrichtung für Fields of Mistria zu zweit (Windows). Wird von Setup.bat gestartet.
# Spielstände werden nur gesichert (kopiert), nie verändert oder gelöscht.
. (Join-Path $PSScriptRoot 'Common.ps1')

try {
    $modSrc   = Join-Path $PSScriptRoot 'Multiplayer'
    $relaySrc = Join-Path $PSScriptRoot 'MomiMpRelay.exe'
    if (-not (Test-Path -LiteralPath (Join-Path $modSrc 'manifest.json')) -or -not (Test-Path -LiteralPath $relaySrc)) {
        throw 'In diesem Ordner fehlen "Multiplayer" oder "MomiMpRelay.exe". Bitte das ganze Paket entpacken (nicht aus dem ZIP heraus starten).'
    }
    $version = (Get-Content -LiteralPath (Join-Path $modSrc 'manifest.json') -Raw | ConvertFrom-Json).version

    Write-Host "Fields of Mistria zu zweit: Einrichtung (Mod $version)" -ForegroundColor Cyan
    Write-Host 'Das dauert ein paar Minuten. Bitte das Fenster offen lassen.'

    Step '1/6  Spiel suchen'
    Assert-GameClosed
    # Intelligente App-Steuerung (Windows 11) auf "Ein" (1) startet keine unsignierten Programme; ohne Signatur hilft hier nichts.
    if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -ErrorAction SilentlyContinue).VerifiedAndReputablePolicyState -eq 1) {
        throw ("Die Intelligente App-Steuerung von Windows ist eingeschaltet. Sie lässt das Verbindungsprogramm nicht starten, " +
            "weil es keine digitale Signatur hat. Es wurde nichts verändert.`n  Bitte sag Bescheid, bevor du etwas umstellst: " +
            "Ausschalten geht unter Windows-Sicherheit > App- und Browsersteuerung, danach lässt sie sich aber nicht wieder einschalten.")
    }
    $game = Find-GameDir (Get-SteamPath)
    Ok "Gefunden: $game"

    Step '2/6  Spielstände sichern'
    $saves = Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'saves'
    if (Test-Path -LiteralPath $saves) {
        $backup = Join-Path (Join-Path $AppDir 'backups') ('saves-' + (Get-Date -Format 'yyyyMMdd-HHmm'))
        New-Item -ItemType Directory -Force (Split-Path $backup) | Out-Null
        Copy-Item -LiteralPath $saves -Destination $backup -Recurse
        Ok "Kopie liegt in: $backup"
    } else {
        Note 'Noch keine Spielstände vorhanden, nichts zu sichern.'
    }

    Step '3/6  Mod in den Spielordner kopieren'
    # Setup stellt Mod, Programm und installed.json vollständig neu her. Ein laufendes Relay könnte sonst gleichzeitig MOMI
    # starten, und das Journal eines abgebrochenen Updates würde beim nächsten Relay-Start alles wieder "zurückrollen".
    Stop-OwnRelay
    $updDir = Join-Path (Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'momi_mp') 'update'
    Remove-Item -LiteralPath (Join-Path $updDir 'install.json') -Force -ErrorAction SilentlyContinue
    foreach ($exe in @($RelayExe, $WindowedExe)) {
        foreach ($ext in '.old', '.new', '.bad') { Remove-Item -LiteralPath "$exe$ext" -Force -ErrorAction SilentlyContinue }
    }
    $modsDir = Join-Path $game 'mods'
    $dest    = Join-Path $modsDir 'Multiplayer'
    New-Item -ItemType Directory -Force $modsDir | Out-Null
    Remove-ModBackups $game
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    Copy-Item -LiteralPath $modSrc -Destination $dest -Recurse
    Ok 'Mod kopiert.'

    Step '4/6  Mod ins Spiel einbauen (MOMI)'
    $momi = Get-Momi
    Ok 'MOMI ist da, die Prüfsumme stimmt.'
    Note 'Baue den Mod ein ...'
    $log = Invoke-Momi $momi
    # MOMI may print some of its lines on stderr (Invoke-Momi keeps it in a second file): check both.
    $text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue) + (Get-Content -LiteralPath "$log.err" -Raw -ErrorAction SilentlyContinue)
    $why = Test-MomiLog $text $game
    if ($why) { throw "Der Einbau hat nicht geklappt: $why`n  Protokoll: $log" }
    Ok 'Mod eingebaut.'

    Step '5/6  Verbindungsprogramm einrichten'
    New-Item -ItemType Directory -Force $AppDir | Out-Null
    Stop-OwnRelay
    Copy-Item -LiteralPath $relaySrc -Destination $RelayExe -Force
    Unblock-File -LiteralPath $RelayExe   # nur unser eigenes Programm
    $windowedSrc = Join-Path $PSScriptRoot 'MomiMpRelay-mit-Fenster.exe'
    if (Test-Path -LiteralPath $windowedSrc) {   # liegt sie neben dem Relay, erneuert das Auto-Update sie mit
        Copy-Item -LiteralPath $windowedSrc -Destination $WindowedExe -Force
        Unblock-File -LiteralPath $WindowedExe
    }
    Remove-OldStartupLinks
    $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut($StartupLink)
    $lnk.TargetPath = $RelayExe
    $lnk.WorkingDirectory = $AppDir
    $lnk.Save()
    Ok 'Es startet ab jetzt mit Windows, unsichtbar im Hintergrund.'

    # The code above was just replaced by this package's, so installed.json must say exactly this package's update (none: delete it), never a newer or older one.
    $seqFile = Join-Path $PSScriptRoot 'update-seq.txt'
    [long]$seq = 0   # [ref] below needs a long, the type TryParse writes
    if (Test-Path -LiteralPath $seqFile) { if (-not [long]::TryParse((Get-Content -LiteralPath $seqFile -Raw).Trim(), [ref]$seq)) { $seq = 0 } }
    $instFile = Join-Path $updDir 'installed.json'
    if ($seq -gt 0) {
        New-Item -ItemType Directory -Force $updDir | Out-Null
        @{ seq = $seq; version = $version; id = ''; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath $instFile -Encoding UTF8
    } else {
        Remove-Item -LiteralPath $instFile -Force -ErrorAction SilentlyContinue
    }

    Step '6/6  Verbindungsprogramm starten'
    Start-Process -FilePath $RelayExe -WorkingDirectory $AppDir
    Start-Sleep -Seconds 2
    if (Get-Process -Name 'MomiMpRelay' -ErrorAction SilentlyContinue) { Ok 'Läuft.' }
    else { Warn 'Das Verbindungsprogramm läuft noch nicht. Es startet beim nächsten Windows-Start, oder doppelklicke die Verknüpfung im Autostart-Ordner.' }

    Write-Host ''
    Write-Host 'Fertig. Starte jetzt Fields of Mistria über Steam: Esc > Einstellungen > "Co-op".' -ForegroundColor Green
    Write-Host 'Nach einem Spiel-Update bitte Setup.bat noch einmal doppelklicken.'
    exit 0
} catch {
    Write-Host ''
    Write-Host "Das hat leider nicht geklappt: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Deine Spielstände sind nicht verändert. Die Schritte von Hand stehen in LIES-MICH.txt.'
    exit 1
}
