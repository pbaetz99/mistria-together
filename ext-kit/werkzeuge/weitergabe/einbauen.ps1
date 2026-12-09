# Einbauen der Erweiterung (Windows PowerShell 5.1). Nur Daten werden kopiert; nichts wird aus dem Internet geladen.
param([string]$Modus = 'einbauen')
$ErrorActionPreference = 'Stop'
$Hier = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppId = '2142790'
$MomiName = 'ModsOfMistriaInstaller-cli.exe'
$MomiSha = 'db3351b49fa60671406f5718d67b3bd3b2348d8907e3c4a1a1a7fff0c39e76a9'
$ExtName = 'MistriaTogetherExt'
$Erlaubt = @('.toml', '.png', '.tmx', '.tsx', '.mist', '.json', '.txt')
$Wurzeln = @('animations', 'fiddle', 'mist_scripts', 'momi', 't2', 'tiled')
function Sage($t) { Write-Host "  $t" }
function Halt($t) { Write-Host ''; Write-Host "  $t" -ForegroundColor Red; exit 2 }
function VersionZahl($v) {
    $teile = @((([string]$v) -replace '[^0-9.]', '').Split('.') | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ })
    while ($teile.Count -lt 4) { $teile += 0 }
    return [version]($teile[0..3] -join '.')
}
try {
    # 1. Spielordner finden (Steam-Bibliotheken wie beim Einrichten von Mistria Together)
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { Halt 'Steam wurde auf diesem PC nicht gefunden.' }
    $libs = @($steam)
    $vdf = Join-Path (Join-Path $steam 'steamapps') 'libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw -Encoding UTF8), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
    }
    $game = $null
    foreach ($lib in @($libs | Select-Object -Unique)) {
        $acf = Join-Path (Join-Path $lib 'steamapps') "appmanifest_$AppId.acf"
        if (-not (Test-Path -LiteralPath $acf)) { continue }
        $dir = 'Fields of Mistria'
        if ((Get-Content -LiteralPath $acf -Raw -Encoding UTF8) -match '"installdir"\s+"([^"\\/]+)"') { $dir = $Matches[1] }
        $cand = Join-Path (Join-Path (Join-Path $lib 'steamapps') 'common') $dir
        if (Test-Path -LiteralPath $cand) { $game = $cand; break }
    }
    if (-not $game) { Halt 'Fields of Mistria ist ueber Steam nicht installiert.' }
    $mods = Join-Path $game 'mods'
    $mtManifest = Join-Path (Join-Path $mods 'Multiplayer') 'manifest.json'
    if (-not (Test-Path -LiteralPath $mtManifest)) { Halt 'Mistria Together ist noch nicht eingerichtet. Richte es zuerst mit Setup ein.' }
    $appdir = Join-Path $env:LOCALAPPDATA 'MistriaMultiplayer'
    $momi = Join-Path (Join-Path $appdir 'momi') $MomiName
    if (-not (Test-Path -LiteralPath $momi)) { Halt 'MOMI wurde nicht gefunden. Richte zuerst Mistria Together mit Setup ein.' }
    if ((Get-FileHash -LiteralPath $momi -Algorithm SHA256).Hash.ToLower() -ne $MomiSha) { Halt 'MOMI hat nicht die erwartete Pruefsumme und wird nicht ausgefuehrt. Richte Mistria Together mit Setup noch einmal ein.' }
    if (Get-Process -Name 'FieldsOfMistria*' -ErrorAction SilentlyContinue) { Halt 'Fields of Mistria laeuft noch. Beende das Spiel ganz und starte dann noch einmal.' }

    # 2. Spielstaende sichern (nie veraendern)
    $saves = Join-Path (Join-Path $env:LOCALAPPDATA 'FieldsOfMistria') 'saves'
    if (Test-Path -LiteralPath $saves) {
        $bk = Join-Path (Join-Path $appdir 'backups') ('saves-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
        New-Item -ItemType Directory -Force (Split-Path $bk) | Out-Null
        Copy-Item -LiteralPath $saves -Destination $bk -Recurse
        Sage "Spielstaende gesichert: $bk"
    }
    $ziel = Join-Path $mods $ExtName
    $sich = Join-Path (Join-Path $appdir 'ext-sicherung') (Get-Date -Format 'yyyyMMdd-HHmmss')

    if ($Modus -eq 'entfernen') {
        if (-not (Test-Path -LiteralPath $ziel)) { Sage 'Die Erweiterung ist nicht eingebaut. Nichts zu tun.'; return }
        New-Item -ItemType Directory -Force $sich | Out-Null
        Move-Item -LiteralPath $ziel -Destination (Join-Path $sich $ExtName)
    } else {
        # 3. Paket pruefen: nur erlaubte Ordner und Dateitypen, Pruefsummen, Mindestfassung
        $info = Get-Content -LiteralPath (Join-Path $Hier 'ERWEITERUNG.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $paket = Join-Path (Join-Path $Hier 'paket') $ExtName
        if (-not (Test-Path -LiteralPath $paket)) { Halt 'Der Ordner paket fehlt. Hast du die .zip-Datei ganz entpackt?' }
        $paketAbs = (Resolve-Path -LiteralPath $paket).Path.TrimEnd('\')
        foreach ($f in Get-ChildItem -LiteralPath $paket -Recurse -Force) {
            if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { Halt "Verknuepfungen sind nicht erlaubt: $($f.Name)" }
            if ($f.PSIsContainer) { continue }
            $rel = $f.FullName.Substring($paketAbs.Length + 1)
            $teile = $rel.Split('\')
            if ($teile.Count -eq 1) { if (@('manifest.json', 'BAUKASTEN.txt') -notcontains $rel) { Halt "Unerlaubte Datei: $rel" } }
            elseif ($Wurzeln -notcontains $teile[0]) { Halt "Unerlaubter Ordner (Programmcode gehoert nicht in eine Erweiterung): $rel" }
            elseif ($Erlaubt -notcontains $f.Extension.ToLower()) { Halt "Unerlaubter Dateityp: $rel" }
        }
        $summen = Join-Path $Hier 'SHA256SUMS.txt'
        if (-not (Test-Path -LiteralPath $summen)) { Halt 'SHA256SUMS.txt fehlt.' }
        foreach ($z in Get-Content -LiteralPath $summen -Encoding UTF8) {
            if (-not $z.Trim()) { continue }
            $h = $z.Substring(0, 64); $r = $z.Substring(66).Replace('/', '\')
            $p = Join-Path $Hier $r
            if (-not (Test-Path -LiteralPath $p) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() -ne $h) { Halt "Das Paket ist beschaedigt oder veraendert (Pruefsumme stimmt nicht): $r" }
        }
        $v = (Get-Content -LiteralPath $mtManifest -Raw -Encoding UTF8 | ConvertFrom-Json).version
        if ((VersionZahl $v) -lt (VersionZahl $info.mod_min)) { Halt "Diese Erweiterung braucht Mistria Together ab Fassung $($info.mod_min), eingebaut ist $v. Aktualisiere zuerst." }
        # 4. Einbauen: Altes zur Seite (ausserhalb von mods, MOMI wuerde es sonst mitbauen), Neues kopieren
        if (Test-Path -LiteralPath $ziel) { New-Item -ItemType Directory -Force $sich | Out-Null; Move-Item -LiteralPath $ziel -Destination (Join-Path $sich $ExtName) }
        Copy-Item -LiteralPath $paket -Destination $ziel -Recurse
    }
    # 5. MOMI laufen lassen und das Ergebnis pruefen
    $log = Join-Path $appdir 'momi-log.txt'
    $in = Join-Path $appdir 'momi-in.txt'
    New-Item -ItemType Directory -Force $appdir | Out-Null
    Set-Content -LiteralPath $in -Value ''
    $p = Start-Process -FilePath $momi -WorkingDirectory (Split-Path $momi) -NoNewWindow -PassThru -RedirectStandardInput $in -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    if (-not $p.WaitForExit(600000)) { $p.Kill() }
    $text = (Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue) + (Get-Content -LiteralPath "$log.err" -Raw -ErrorAction SilentlyContinue)
    $n = [regex]::Match($text, '(\d+) mod\(s\) installed(?:, (\d+) skipped)?')
    $gut = ($text -match 'compile gate: OK') -and $n.Success -and ($n.Groups[1].Value -match '[1-9]') -and -not ($n.Groups[2].Value -match '[1-9]')
    if (-not $gut) {
        if (Test-Path -LiteralPath $ziel) { Remove-Item -LiteralPath $ziel -Recurse -Force }
        if (Test-Path -LiteralPath (Join-Path $sich $ExtName)) { Move-Item -LiteralPath (Join-Path $sich $ExtName) -Destination $ziel }
        Write-Host ''; Write-Host "  Der Einbau hat nicht geklappt. Der vorherige Stand wurde zurueckgestellt. Protokoll: $log" -ForegroundColor Red
        exit 2
    }
    if ($Modus -eq 'entfernen') { Write-Host "  Entfernt. Die Erweiterung liegt unveraendert in: $sich" -ForegroundColor Green }
    else { Write-Host "  Eingebaut: $($info.name), Kennung $($info.pruefsumme). Schalte im Spiel unter Mistria Together 'Erweiterung' ein." -ForegroundColor Green }
} catch {
    Write-Host ''; Write-Host "  Es ist etwas schiefgegangen: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host '  Am Spiel wurde nichts veraendert, das nicht schon fertig war.'
    exit 3
}
