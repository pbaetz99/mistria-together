# Macht Setup.ps1 rückgängig. Spielstände und deren Sicherungen bleiben unberührt.
. (Join-Path $PSScriptRoot 'Common.ps1')

try {
    Write-Host 'Fields of Mistria zu zweit: Entfernen' -ForegroundColor Cyan
    Assert-GameClosed

    Step '1/3  Verbindungsprogramm entfernen'
    Stop-OwnRelay
    Remove-OldStartupLinks
    if (Test-Path -LiteralPath $StartupLink) { Remove-Item -LiteralPath $StartupLink -Force }
    Remove-RelayFiles @($RelayExe, $WindowedExe, $OldRelayExe, $OldWindowedExe)
    # Bündel, installed.json und Journal des Auto-Updates; Spielstände und relay.log liegen woanders und bleiben.
    $updDir = Join-Path (Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'momi_mp') 'update'
    if (Test-Path -LiteralPath $updDir) { Remove-Item -LiteralPath $updDir -Recurse -Force }
    $ownUpd = Join-Path $AppDir 'update'   # seit 5.5.3: Journal und Zähler des Programms
    if (Test-Path -LiteralPath $ownUpd) { Remove-Item -LiteralPath $ownUpd -Recurse -Force }
    Ok 'Autostart-Verknüpfung und Verbindungsprogramm sind weg.'

    Step '2/3  Mod aus dem Spielordner entfernen'
    $game = $null
    try { $game = Find-GameDir (Get-SteamPath) } catch { Warn $_.Exception.Message }
    if ($game) {
        $dest = Join-Path (Join-Path $game 'mods') 'Multiplayer'
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        $extDest = Join-Path (Join-Path $game 'mods') 'MistriaTogetherExt'   # the optional extension package, if it was copied in by hand
        if (Test-Path -LiteralPath $extDest) {
            Warn 'Das Erweiterungspaket war eingebaut und wird auch entfernt. Spielstände, die mit ihm gespeichert wurden, lassen sich ohne es nicht laden ("Invalid Save"). Sie bleiben liegen: Paket und Mod wieder einbauen, dann laden sie.'
            Remove-Item -LiteralPath $extDest -Recurse -Force
        }
        Remove-ModBackups $game   # sonst baut MOMI die Sicherung eines Updates wieder ein
        Ok 'Mod-Ordner entfernt.'

        Step '3/3  Spiel ohne den Mod neu zusammensetzen (MOMI)'
        try {
            $log = Invoke-Momi (Get-Momi)
            Ok "MOMI ist durchgelaufen (Protokoll: $log)."
            Note 'Zeigt das Spiel danach noch den Reiter "Co-op": Steam > Rechtsklick auf das Spiel > Eigenschaften > Installierte Dateien > Spieldateien überprüfen.'
            Remove-Item -LiteralPath (Join-Path $AppDir 'momi') -Recurse -Force   # die 130 MB wieder freigeben
        } catch {
            Warn "MOMI ließ sich nicht ausführen: $($_.Exception.Message)"
            Warn 'Alternative: Steam > Rechtsklick auf das Spiel > Eigenschaften > Installierte Dateien > Spieldateien überprüfen.'
        }
    }

    Write-Host ''
    Write-Host 'Fertig. Deine Spielstände wurden nicht angefasst.' -ForegroundColor Green
    Write-Host "Die Sicherungen von vor der Einrichtung liegen weiter in: $(Join-Path $AppDir 'backups')"
    exit 0
} catch {
    Write-Host ''
    Write-Host "Das hat leider nicht geklappt: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
