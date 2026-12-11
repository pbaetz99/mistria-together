# Macht Setup.ps1 rückgängig. Spielstände und deren Sicherungen bleiben unberührt.
. (Join-Path $PSScriptRoot 'Common.ps1')

try {
    Write-Host 'Mistria Together: Uninstall' -ForegroundColor Cyan
    Assert-GameClosed

    Step '1/3  Removing the helper'
    Stop-OwnRelay
    Remove-OldStartupLinks
    if (Test-Path -LiteralPath $StartupLink) { Remove-Item -LiteralPath $StartupLink -Force }
    Remove-RelayFiles @($RelayExe, $WindowedExe, $OldRelayExe, $OldWindowedExe)
    # Bündel, installed.json und Journal des Auto-Updates; Spielstände und relay.log liegen woanders und bleiben.
    $updDir = Join-Path (Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'momi_mp') 'update'
    if (Test-Path -LiteralPath $updDir) { Remove-Item -LiteralPath $updDir -Recurse -Force }
    $ownUpd = Join-Path $AppDir 'update'   # seit 5.5.3: Journal und Zähler des Programms
    if (Test-Path -LiteralPath $ownUpd) { Remove-Item -LiteralPath $ownUpd -Recurse -Force }
    Ok 'Autostart shortcut and helper are gone.'

    Step '2/3  Removing the mod from the game folder'
    $game = $null
    try { $game = Find-GameDir (Get-SteamPath) } catch { Warn $_.Exception.Message }
    if ($game) {
        $dest = Join-Path (Join-Path $game 'mods') 'Multiplayer'
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        $extDest = Join-Path (Join-Path $game 'mods') 'MistriaTogetherExt'   # the optional extension package, if it was copied in by hand
        if (Test-Path -LiteralPath $extDest) {
            Warn 'The extension package was installed and is removed too. Saves made with it cannot be loaded without it ("Invalid Save"). They are kept: install the package and the mod again, then they load.'
            Remove-Item -LiteralPath $extDest -Recurse -Force
        }
        Remove-ModBackups $game   # sonst baut MOMI die Sicherung eines Updates wieder ein
        Ok 'Mod folder removed.'

        Step '3/3  Rebuilding the game without the mod (MOMI)'
        try {
            $log = Invoke-Momi (Get-Momi)
            Ok "MOMI finished (log: $log)."
            Note 'If the game still shows "Co-op" afterwards: Steam > right-click the game > Properties > Installed Files > Verify integrity of game files.'
            Remove-Item -LiteralPath (Join-Path $AppDir 'momi') -Recurse -Force   # die 130 MB wieder freigeben
        } catch {
            Warn "MOMI could not be run: $($_.Exception.Message)"
            Warn 'Alternative: Steam > right-click the game > Properties > Installed Files > Verify integrity of game files.'
        }
    }

    Write-Host ''
    Write-Host 'Done. Your saves were not touched.' -ForegroundColor Green
    Write-Host "The backups from before setup are still in: $(Join-Path $AppDir 'backups')"
    exit 0
} catch {
    Write-Host ''
    Write-Host "Sorry, that did not work: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
