# Einrichtung für Fields of Mistria zu zweit (Windows). Wird von Setup.bat gestartet.
# Spielstände werden nur gesichert (kopiert), nie verändert oder gelöscht.
param([switch]$NoExt, [switch]$Ext)   # -NoExt: das Erweiterungspaket (extras\MistriaTogetherExt) nicht einbauen; -Ext tut nichts mehr (steht noch in alten Anleitungen)
. (Join-Path $PSScriptRoot 'Common.ps1')

try {
    $modSrc   = Join-Path $PSScriptRoot 'Multiplayer'
    $relaySrc = Join-Path $PSScriptRoot 'mt-relay.exe'
    if (-not (Test-Path -LiteralPath (Join-Path $modSrc 'manifest.json')) -or -not (Test-Path -LiteralPath $relaySrc)) {
        throw 'In diesem Ordner fehlen "Multiplayer" oder "mt-relay.exe". Bitte das ganze Paket entpacken (nicht aus dem ZIP heraus starten).'
    }
    $version = (Get-Content -LiteralPath (Join-Path $modSrc 'manifest.json') -Raw | ConvertFrom-Json).version

    Write-Host "Fields of Mistria zu zweit: Einrichtung (Mod $version)" -ForegroundColor Cyan
    Write-Host 'Das dauert ein paar Minuten. Bitte das Fenster offen lassen.'

    Step '1/6  Spiel suchen'
    Assert-GameClosed
    # Intelligente App-Steuerung (Windows 11) auf "Ein" (1) startet keine unsignierten Programme; ohne Signatur hilft hier nichts.
    # Auf "Evaluierung" (2) blockiert sie noch nicht, kann sich aber später selbst einschalten.
    $sac = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -ErrorAction SilentlyContinue).VerifiedAndReputablePolicyState
    if ($sac -eq 2) { Warn 'Windows prüft gerade, ob es die Intelligente App-Steuerung einschaltet. Die Einrichtung läuft weiter. Falls das Verbindungsprogramm später blockiert wird: bitte Bescheid sagen.' }
    if ($sac -eq 1) {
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

    # update-seq.txt: die Auto-Update-Nummer dieses Pakets. Steht im Zähler des Programms (update\installed.json NEBEN der Exe) eine höhere,
    # hat das Auto-Update Mod und Programm schon neuer eingebaut: die bleiben (sonst stuft Setup still zurück), nur MOMI läuft noch einmal.
    # Die Datei im Spiel-Datenordner zählt hier nie: jeder Mod im Spiel kann sie schreiben und so die Reparatur lahmlegen.
    $updDir   = Join-Path (Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'momi_mp') 'update'
    $instFile = Join-Path $updDir 'installed.json'
    $ownUpd   = Join-Path $AppDir 'update'   # seit 5.5.3: Journal und Zähler des Programms liegen neben ihm; schützt vor einem fehlerhaften Mod, nicht vor einem böswilligen (der erreicht es per '..')
    $modsDir  = Join-Path $game 'mods'
    $dest     = Join-Path $modsDir 'Multiplayer'
    $seqFile  = Join-Path $PSScriptRoot 'update-seq.txt'
    [long]$seq = 0   # [ref] below needs a long, the type TryParse writes
    if (Test-Path -LiteralPath $seqFile) { if (-not [long]::TryParse((Get-Content -LiteralPath $seqFile -Raw).Trim(), [ref]$seq)) { $seq = 0 } }
    $kept = $null
    try {
        $inst = Get-Content -LiteralPath (Join-Path $ownUpd 'installed.json') -Raw | ConvertFrom-Json
        if (([long]($inst.seq) -gt $seq) -and (Test-Path -LiteralPath (Join-Path $dest 'manifest.json')) -and ((Test-Path -LiteralPath $RelayExe) -or (Test-Path -LiteralPath $OldRelayExe))) { $kept = $inst }   # the exe may still carry its 4.x name
    } catch { }   # kein oder kaputter eigener Zähler: es gilt der Stand dieses Pakets

    Step '3/6  Mod in den Spielordner kopieren'
    # Setup stellt Mod, Programm und installed.json vollständig neu her (außer ein neuerer Auto-Update-Stand bleibt). Ein
    # laufendes Relay könnte sonst gleichzeitig MOMI starten, und das Journal eines abgebrochenen Updates würde beim nächsten
    # Relay-Start alles wieder "zurückrollen".
    Stop-OwnRelay
    Remove-Item -LiteralPath (Join-Path $updDir 'install.json') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $ownUpd 'install.json') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $ownUpd 'ext.json') -Force -ErrorAction SilentlyContinue   # Setup stellt auch das Paket neu her; ein altes Journal würde es beim nächsten Start wieder zurückrollen
    foreach ($exe in @($RelayExe, $WindowedExe, $OldRelayExe, $OldWindowedExe)) {
        foreach ($suffix in '.old', '.new', '.bad') { Remove-Item -LiteralPath "$exe$suffix" -Force -ErrorAction SilentlyContinue }
    }
    New-Item -ItemType Directory -Force $modsDir | Out-Null
    Remove-ModBackups $game
    if ($kept) {
        Ok "Hier ist schon eine neuere Version vom automatischen Update (Mod $($kept.version)). Sie bleibt, nichts wird zurückgestellt."
        if (-not $NoExt) { Note 'Das Erweiterungspaket wurde nicht eingebaut, weil der neuere Stand vom automatischen Update bleibt.' }
    } else {
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        Copy-Item -LiteralPath $modSrc -Destination $dest -Recurse
        Ok 'Mod kopiert.'
        # Erweiterungspaket: seit 5.5.5 immer dabei, außer mit -NoExt (ein schon eingebautes bleibt dann, wie es ist). Ein Paket mit
        # anderer Kennung oder eines, das der Baukasten gebaut hat (BAUKASTEN.txt; seine Vorgabe-Kennung ist dieselbe wie die des mitgelieferten), wird nie überschrieben.
        $extSrc = Join-Path (Join-Path $PSScriptRoot 'extras') 'MistriaTogetherExt'
        $extDest = Join-Path $modsDir 'MistriaTogetherExt'
        if ((Test-Path -LiteralPath $extSrc) -and -not $NoExt) {
            if ((Test-Path -LiteralPath $extDest) -and ((Get-ExtName $extDest) -ne (Get-ExtName $extSrc) -or (Test-Path -LiteralPath (Join-Path $extDest 'BAUKASTEN.txt')))) {
                Warn 'In mods\MistriaTogetherExt liegt ein eigenes Erweiterungspaket. Es bleibt, wie es ist; das mitgelieferte wurde nicht eingebaut.'
            } else {
                if (Test-Path -LiteralPath $extDest) { Remove-Item -LiteralPath $extDest -Recurse -Force }
                Copy-Item -LiteralPath $extSrc -Destination $extDest -Recurse
                Ok 'Erweiterungspaket kopiert.'
            }
        }
    }

    Step '4/6  Mod ins Spiel einbauen (MOMI)'
    $momi = Get-Momi
    Ok 'MOMI ist da, die Prüfsumme stimmt.'
    Note 'Baue den Mod ein ...'
    $log = Invoke-Momi $momi
    # MOMI may print some of its lines on stderr (Invoke-Momi keeps it in a second file): check both.
    $text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue) + (Get-Content -LiteralPath "$log.err" -Raw -ErrorAction SilentlyContinue)
    $why = Test-MomiLog $text $game (Test-Path -LiteralPath (Join-Path $modsDir 'MistriaTogetherExt'))
    if ($why) { throw "Der Einbau hat nicht geklappt: $why`n  Protokoll: $log" }
    Ok 'Mod eingebaut.'
    foreach ($id in (Get-MomiForeign $text)) { Warn "MOMI hat den fremden Mod '$id' ausgelassen (nicht von uns; er passt nicht zu dieser Spielversion). Unser Mod ist davon nicht betroffen." }

    Step '5/6  Verbindungsprogramm einrichten'
    New-Item -ItemType Directory -Force $AppDir | Out-Null
    Stop-OwnRelay
    Remove-OldStartupLinks   # first the entries, then the old exe files they may point to
    if ($kept) {
        Note 'Das Verbindungsprogramm vom automatischen Update bleibt.'
        # Still under its 4.x name: it moves to the new one (never deleted before the new name exists), then the old leftovers go.
        foreach ($pair in @(@($OldRelayExe, $RelayExe), @($OldWindowedExe, $WindowedExe))) {
            if (-not (Test-Path -LiteralPath $pair[0])) { continue }
            # Both families on disk: the newer file (write time) wins, so an older exe never pushes out a newer one.
            if (-not (Test-Path -LiteralPath $pair[1]) -or (Get-Item -LiteralPath $pair[0]).LastWriteTimeUtc -gt (Get-Item -LiteralPath $pair[1]).LastWriteTimeUtc) {
                Move-Item -LiteralPath $pair[0] -Destination $pair[1] -Force
            }
        }
        Remove-RelayFiles @($OldRelayExe, $OldWindowedExe)
    } else {
        Copy-Item -LiteralPath $relaySrc -Destination $RelayExe -Force
        Unblock-File -LiteralPath $RelayExe   # nur unser eigenes Programm
        $windowedSrc = Join-Path $PSScriptRoot 'mt-relay-mit-Fenster.exe'
        if (Test-Path -LiteralPath $windowedSrc) {   # liegt sie neben dem Relay, erneuert das Auto-Update sie mit
            Copy-Item -LiteralPath $windowedSrc -Destination $WindowedExe -Force
            Unblock-File -LiteralPath $WindowedExe
        }
        Remove-RelayFiles @($OldRelayExe, $OldWindowedExe)   # one family on disk, so the autostart can only point to the current one
    }
    if (-not (Test-Path -LiteralPath $RelayExe)) { throw "Das Verbindungsprogramm fehlt in $AppDir. Die Autostart-Verknüpfung wurde nicht angelegt." }
    $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut($StartupLink)
    $lnk.TargetPath = $RelayExe
    $lnk.WorkingDirectory = $AppDir
    $lnk.Save()
    Ok 'Es startet ab jetzt mit Windows, unsichtbar im Hintergrund.'

    # The code above was just replaced by this package's, so installed.json must say exactly this package's update (none: delete it), never a newer or older one.
    # The relay's own copy of the counter goes with the code Setup replaced; the relay takes installed.json over at its next start.
    if (-not $kept) { Remove-Item -LiteralPath (Join-Path $ownUpd 'installed.json') -Force -ErrorAction SilentlyContinue }
    if ($kept) {
        # nothing was replaced: installed.json still names the auto-update that is in place
    } elseif ($seq -gt 0) {
        New-Item -ItemType Directory -Force $updDir | Out-Null
        @{ seq = $seq; version = $version; id = ''; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath $instFile -Encoding UTF8
    } else {
        Remove-Item -LiteralPath $instFile -Force -ErrorAction SilentlyContinue
    }

    # -NoExt gilt auch fürs Auto-Update: solange diese Marke neben dem Programm liegt, baut das Relay das Paket aus dem Bündel nicht ein. Ein Setup ohne -NoExt entfernt sie.
    New-Item -ItemType Directory -Force $ownUpd | Out-Null
    if ($NoExt) { Set-Content -LiteralPath (Join-Path $ownUpd 'no-ext') -Value 'no-ext' } else { Remove-Item -LiteralPath (Join-Path $ownUpd 'no-ext') -Force -ErrorAction SilentlyContinue }

    Step '6/6  Verbindungsprogramm starten'
    Start-Process -FilePath $RelayExe -WorkingDirectory $AppDir
    Start-Sleep -Seconds 2
    if (Get-Process -Name 'mt-relay' -ErrorAction SilentlyContinue) { Ok 'Läuft.' }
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
