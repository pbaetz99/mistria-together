# Gemeinsame Teile von Setup.ps1 und Uninstall.ps1. Nichts hier schaltet Windows-Schutz ab, ändert die Firewall,
# Steam-Startoptionen oder etwas außerhalb von HKCU. Registry wird nur gelesen, mit einer Ausnahme: HKCU-Run-Werte, die ein
# Relay starten, entfernt Remove-OldStartupLinks.
$ErrorActionPreference = 'Stop'

$SteamAppId = '2142790'
# Unser geänderter MOMI 0.18.0-mt.1 (Fork von Garethp/Mods-of-Mistria-Installer, GPL-3.0; nötig seit Spiel 1.0.9, siehe
# docs/THIRD-PARTY.md), Windows-CLI. Hash aus dist/SHA256SUMS des Forks. Ein schon geladener offizieller 0.18.0 hat einen
# anderen Hash und wird deshalb beim nächsten Setup ersetzt (Get-Momi).
$MomiAsset  = 'ModsOfMistriaInstaller-cli.exe'
$MomiUrl    = "https://github.com/pbaetz99/Mods-of-Mistria-Installer/releases/download/v0.18.0-mt.1/$MomiAsset"
$MomiSha256 = '856a66b7e8f4d044faa4fbb10dd1aabfe323a637a4ddb483ef6e3a0761239b3f'

$AppDir      = Join-Path $env:LOCALAPPDATA 'MistriaMultiplayer'
$RelayExe    = Join-Path $AppDir 'mt-relay.exe'
$WindowedExe = Join-Path $AppDir 'mt-relay-mit-Fenster.exe'
# 4.x names (until 5.5.2): a machine that was set up or updated before the rename may still have them, next to or instead of the new ones.
$OldRelayExe    = Join-Path $AppDir 'MomiMpRelay.exe'
$OldWindowedExe = Join-Path $AppDir 'MomiMpRelay-mit-Fenster.exe'
$StartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'Mistria Co-op Helper.lnk'

# Version order, one rule in four places (tests/ver-order.txt): the numbers before the first "-", then a release above its pre-releases,
# then the pre-release numbers; a leading 1 counts as 1000 (the 1.0 line follows 5.5). Test-VerNewer A B: A is newer than B.
function Compare-VerParts($a, $b, [bool]$core) {
    $x = @($a -split '\.'); $y = @($b -split '\.')
    for ($i = 0; $i -lt [Math]::Max($x.Count, $y.Count); $i++) {
        $p = if ($i -lt $x.Count) { [long](('0' + ($x[$i] -replace '\D', ''))) } else { 0 }
        $q = if ($i -lt $y.Count) { [long](('0' + ($y[$i] -replace '\D', ''))) } else { 0 }
        if ($core -and $i -eq 0) { if ($p -eq 1) { $p = 1000 }; if ($q -eq 1) { $q = 1000 } }
        if ($p -ne $q) { return [Math]::Sign($p - $q) }
    }
    return 0
}
function Test-VerNewer([string]$a, [string]$b) {
    $ca = ($a -split '-')[0]; $cb = ($b -split '-')[0]
    $c = Compare-VerParts $ca $cb $true
    if ($c -ne 0) { return ($c -gt 0) }
    $ap = $a.Contains('-'); $bp = $b.Contains('-')
    if (-not $ap -or -not $bp) { return ((-not $ap) -and $bp) }   # a release is above its pre-releases
    $pa = $a.Substring($a.IndexOf('-') + 1); $pb = $b.Substring($b.IndexOf('-') + 1)
    return ((Compare-VerParts $pa $pb $false) -gt 0)
}
if (-not ((Test-VerNewer '1.0.0' '1.0.0-beta5') -and -not (Test-VerNewer '1.0.0-beta5' '1.0.0') -and (Test-VerNewer '1.0.0-beta10' '1.0.0-beta9') -and
          (Test-VerNewer '1.0.0-beta1' '5.5.15') -and -not (Test-VerNewer '5.5.15' '1.0.0') -and -not (Test-VerNewer '1.0.0' '1.0.0'))) { throw 'Self-check Test-VerNewer failed' }

# Is a relay of the 5.5 line (or its 4.x name) still running? Here, not in Beta.ps1: it carries the old names, which only this file may (tools/check-names.sh).
function Test-RelayRunning { [bool](Get-Process -Name 'mt-relay', 'mt-relay-mit-Fenster', 'MomiMpRelay', 'MomiMpRelay-mit-Fenster' -ErrorAction SilentlyContinue) }

function Step($text) { Write-Host ''; Write-Host $text -ForegroundColor Cyan }
function Ok($text)   { Write-Host "  $text" -ForegroundColor Green }
function Note($text) { Write-Host "  $text" }
function Warn($text) { Write-Host "  $text" -ForegroundColor Yellow }

function Get-SteamPath {
    $p = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $p) { throw 'Steam was not found on this PC. Is Steam installed and has it been started once?' }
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
    throw 'Fields of Mistria is not installed through Steam (or has not finished downloading). Please install it and start it once first.'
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
    if ($removed -gt 0) { Note "Old autostart entries removed: $removed" }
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

# AP-43: ein Mod-Ordner neben unserem (ein Erweiterungspaket wie MistriaTogetherExt) ändert das Spiel nur auf diesem PC; Koop braucht
# auf beiden PCs dieselben. Ein gelöschter Ordner bleibt im Spiel, bis MOMI wieder läuft (Setup oder Beta einschalten).
# $own: Ordner, die dieser Schritt selbst einbaut (Setup: MistriaTogetherExt, beide PCs bekommen es aus demselben Paket); Reste eines
# Mod-Tauschs (.new, .bak) sind keine Mods.
function Show-ExtraMods($game, [string[]]$own = @()) {
    $mods = Join-Path $game 'mods'
    $extra = @(Get-ChildItem -LiteralPath $mods -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notin (@('Multiplayer', 'MistriaTogetherBilder') + $own) -and $_.Name -notlike '.*' -and $_.Name -notlike '*.bak*' -and $_.Name -notlike '*.new*' } |
        ForEach-Object { $_.Name -replace '[\x00-\x1f]', '?' })
    if ($extra.Count -eq 0) { return }
    Warn "Extra mod folders: $($extra -join ', ') (in $mods)"
    Warn 'Your partner needs exactly the same ones, or co-op will not connect. To remove one: delete its folder, then run this again so the game is rebuilt.'
}

# Die Kennung eines Erweiterungspakets (name in fiddle\mt_ext\paket.toml), sonst ''. Gleiche Regel wie ExtPackage im Relay.
function Get-ExtName($dir) {
    $toml = Get-Content -LiteralPath (Join-Path (Join-Path (Join-Path $dir 'fiddle') 'mt_ext') 'paket.toml') -Raw -ErrorAction SilentlyContinue
    $m = [regex]::Match([string]$toml, '(?m)^\s*name\s*=\s*"([a-z0-9_]{1,32})"')
    if ($m.Success) { $m.Groups[1].Value } else { '' }
}

function Assert-GameClosed {
    if (Get-Process -Name 'FieldsOfMistria*' -ErrorAction SilentlyContinue) {
        throw 'Fields of Mistria is still running. Please close the game, then double-click again.'
    }
}

# MOMI (Windows-CLI) laden und gegen den festen SHA256 prüfen; ein schon geladenes, passendes bleibt liegen.
function Get-Momi {
    $dir = Join-Path $AppDir 'momi'
    $exe = Join-Path $dir $MomiAsset
    New-Item -ItemType Directory -Force $dir | Out-Null
    if ((Test-Path -LiteralPath $exe) -and (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -eq $MomiSha256) { return $exe }
    Note 'Downloading the modified MOMI 0.18.0-mt.1 from GitHub (about 130 MB, this takes a few minutes) ...'
    $part = "$exe.part"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'   # sonst ist Invoke-WebRequest in Windows PowerShell 5.1 sehr langsam
    try { Invoke-WebRequest -Uri $MomiUrl -OutFile $part -UseBasicParsing }
    catch {
        Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
        throw 'The modified MOMI could not be downloaded from GitHub (pbaetz99/Mods-of-Mistria-Installer). Please check your internet connection and run this again. If it keeps failing, ask for help.'
    }
    if ((Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash -ne $MomiSha256) {
        Remove-Item -LiteralPath $part -Force
        throw 'The downloaded MOMI file does not match the expected checksum. For safety it is not run.'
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
        if ($seen -ne ($game.TrimEnd('\', '/') -replace '/', '\')) { return "MOMI picked a different game folder: $seen" }
    }
    # A game update MOMI's seam catalog does not know (1.0.9 changed the archive layout): fails closed, the game stays vanilla.
    if ($text -match 'seam staging failed|seam target not found in pristine source') { return 'This game version is newer than the installer supports. The game runs normally without co-op; co-op returns with a mod update.' }
    if ($text -notmatch 'compile gate: OK') {
        # 0xC0000135 (DLL fehlt): dem Spiel fehlt VCRUNTIME140.dll, Steam installiert sie beim ersten Spielstart.
        if ($text -match '-1073741515|0xC0000135') { return 'The game cannot start on this PC yet because a Windows component is missing. Please start Fields of Mistria once through Steam and close it again, then double-click Setup.bat again.' }
        # MOMI liest libraryfolders.vdf nicht: Liegt die Steam-Bibliothek nicht an einem üblichen Ort, fehlt die Zeile ganz.
        if (-not $m.Success) { return "MOMI cannot find the game. It only looks in the usual Steam places, but your game is in: $game`n  Please ask for help; README.txt says how." }
        return 'MOMI reports no successful check run (compile gate).'
    }
    # MOMI lässt einen Mod aus, der sich nicht übersetzen lässt, und schreibt trotzdem "compile gate: OK". Je Mod urteilen:
    # nur UNSERE Mods zählen, ein ausgelassener fremder Mod ist kein Fehlschlag (Get-MomiForeign nennt ihn).
    $skipped = @([regex]::Matches($text, "skipped mod '([^']+)'") | ForEach-Object { $_.Groups[1].Value })
    $installing = @([regex]::Matches($text, '(?m)^\s*Installing (\S+) ') | ForEach-Object { $_.Groups[1].Value })
    if ($skipped.Count -gt 0 -or $installing.Count -gt 0) {
        if (@($skipped | Where-Object { $_ -like 'mistria_together.*' }).Count -gt 0) { return 'MOMI skipped the mod because it does not fit this game version. Please ask for help; a matching update will follow.' }
        if ($installing -cnotcontains 'Multiplayer') { return 'MOMI did not install our mod.' }
        if ($withExt -and ($installing -cnotcontains 'MistriaTogetherExt')) { return 'MOMI did not install the extension package.' }
        # Die Summe muss trotzdem mindestens einen eingebauten Mod nennen (eine Zeile "Installing" kommt vor dem Schreiben).
        if ([regex]::Match($text, '(\d+) mod\(s\) installed').Groups[1].Value -notmatch '[1-9]') { return 'MOMI reports no installed mods.' }
        return $null
    }
    # Keine Zeilen je Mod: die Summen.
    $n = [regex]::Match($text, '(\d+) mod\(s\) installed(?:, (\d+) skipped)?')
    if ($n.Groups[2].Value -match '[1-9]') { return 'MOMI skipped the mod because it does not fit this game version. Please ask for help; a matching update will follow.' }
    if ($n.Groups[1].Value -notmatch '[1-9]') { return 'MOMI reports no installed mods.' }
    return $null
}

# Own pictures (AP-37): %LOCALAPPDATA%\MistriaMultiplayer\sprites becomes the second mod mods\MistriaTogetherBilder (art_build.py next
# to this script, Python 3.11+ like the Baukasten), checked strictly before MOMI. MOMI fails a whole install on one broken mod and leaves
# the game without any mod (AP-36 Rot 1): if it fails with the pictures, it runs once more without them.
function Find-Python {
    foreach ($k in @(@('py', '-3'), @('python'))) {
        try {
            $exe = $k[0]; $arg = @($k | Select-Object -Skip 1)
            $v = & $exe @arg -I -c "import sys; print('%d.%d' % sys.version_info[:2])" 2>$null
            if ($LASTEXITCODE -eq 0 -and $v -match '^(\d+)\.(\d+)$' -and ([int]$Matches[1] -gt 3 -or ([int]$Matches[1] -eq 3 -and [int]$Matches[2] -ge 11))) { return ,(@($exe) + $arg) }
        } catch { }
    }
    return $null
}

# Builds mods\MistriaTogetherBilder (or removes it); returns a note for the user, or $null.
function Build-Images($game) {
    $src = Join-Path $AppDir 'sprites'
    $dest = Join-Path (Join-Path $game 'mods') 'MistriaTogetherBilder'
    $report = Join-Path $AppDir 'bilder-log.txt'
    $clear = { foreach ($d in @($dest, "$dest.new", "$dest.old")) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force } } }
    # AP-38: the checked set is packed for the partner (the net part sends it); a set the partner sent is built in, hers winning
    $mp = Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'momi_mp'
    $pack = Join-Path $mp 'art_set.zip'; $rx = Join-Path $mp 'art_rx.zip'
    $hasSrc = Test-Path -LiteralPath $src -PathType Container
    if (-not $hasSrc -and (Test-Path -LiteralPath $pack)) { Remove-Item -LiteralPath $pack -Force }
    if (-not $hasSrc -and -not (Test-Path -LiteralPath $rx -PathType Leaf)) { & $clear; return $null }
    if (-not (Test-Path -LiteralPath (Join-Path $game 'mods\Multiplayer\gml\MpLooks.gml'))) { & $clear; return $null }   # not next to a restored 5.5 mod
    $py = Find-Python
    # Only the partner's set and no Python: the helper (B7, native/net/art_run.h) builds it at the next game end. The mod it built before
    # may be of another game layout (a game update): it goes, and so does art_rx.built, or the helper would think the set was done.
    if (-not $py -and -not $hasSrc) {
        & $clear
        Remove-Item -LiteralPath (Join-Path $mp 'art_rx.built') -Force -ErrorAction SilentlyContinue
        return $null
    }
    & $clear
    if (-not $py) { return "Your own pictures in $src need Python 3.11 or newer (python.org); the game's own pictures are used." }
    $exe = $py[0]; $arg = @($py | Select-Object -Skip 1)
    # Stop (line 4) would turn a Python traceback on stderr into an exception that ends the whole setup (Windows PowerShell 5.1).
    try {
        $ErrorActionPreference = 'Continue'
        New-Item -ItemType Directory -Force -Path $mp | Out-Null
        $sha = Join-Path $mp 'art_rx.sha'   # the set this run tried: the mod asks no more setup run for it (MpLooks.gml)
        if (Test-Path -LiteralPath $sha) { Copy-Item -LiteralPath $sha -Destination (Join-Path $mp 'art_rx.built') -Force }
        $out = & $exe @arg -I (Join-Path $PSScriptRoot 'art_build.py') $src $dest --game $game --pack $pack --received $rx 2>&1 | Out-String
        $ok = ($LASTEXITCODE -eq 0)
        if (-not $ok -and (Test-Path -LiteralPath $rx)) {   # a partner's set that breaks the build costs only itself (AP-38)
            $out = & $exe @arg -I (Join-Path $PSScriptRoot 'art_build.py') $src $dest --game $game --pack $pack 2>&1 | Out-String
            $ok = ($LASTEXITCODE -eq 0)
        }
    } catch { $out = $_ | Out-String; $ok = $false }
    finally { $ErrorActionPreference = 'Stop' }
    Set-Content -LiteralPath $report -Value $out
    if (-not $ok) {
        foreach ($d in @($dest, "$dest.new", "$dest.old")) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force } }
        return "Your own pictures could not be built; the game's own pictures are used. Details: $report"
    }
    $left = @([regex]::Matches($out, '(?m)^LEFT OUT')).Count
    if ($left -gt 0) { return "Some own pictures were left out (the game's part shows instead): $left, details in $report" }
    return $null
}

# Like Invoke-Momi + Test-MomiLog, with the pictures mod and its fallback. Returns @{ log; text; why }.
function Invoke-MomiImages($exe, $game, [bool]$withExt = $false) {
    $note = Build-Images $game
    $dest = Join-Path (Join-Path $game 'mods') 'MistriaTogetherBilder'
    $log = Invoke-Momi $exe
    $text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue) + (Get-Content -LiteralPath "$log.err" -Raw -ErrorAction SilentlyContinue)
    $why = Test-MomiLog $text $game $withExt
    if ($why -and (Test-Path -LiteralPath $dest)) {
        Copy-Item -LiteralPath $log -Destination "$log.bilder" -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $dest -Recurse -Force
        $note = "MOMI failed with your own pictures in, so it ran once more without them (log of the failed run: $log.bilder)."
        $log = Invoke-Momi $exe
        $text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue) + (Get-Content -LiteralPath "$log.err" -Raw -ErrorAction SilentlyContinue)
        $why = Test-MomiLog $text $game $withExt
    }
    if ($note) { Warn $note }
    # MOMI has just built the game whole: a copy left by a cut helper run (art_rx.running, assets.zip.artbak) is older than this assets.zip and must not be put back over it
    if (-not $why) {
        Remove-Item -LiteralPath (Join-Path $game 'assets.zip.artbak') -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path (Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'momi_mp') 'art_rx.running') -Force -ErrorAction SilentlyContinue
    }
    return @{ log = $log; text = $text; why = $why }
}

# Fremde Mods (nicht von uns), die MOMI ausgelassen hat: je Kennung ein Eintrag.
function Get-MomiForeign($text) {
    @([regex]::Matches([string]$text, "skipped mod '([^']+)'") | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -notlike 'mistria_together.*' })
}
