# Proxy-DLL für den schnellen Kanal (Windows). Ersetzt steam_api64.dll im Spielordner durch unseren Proxy und legt das
# Original als steam_api64_orig.dll daneben. Läuft wie Setup.ps1 aus dem Paketordner (Common.ps1 liegt daneben);
# der Ordner "shim" daneben enthält steam_api64.dll (Proxy) und known-originals.txt (erlaubte SHA256 der Original-DLL).
#   Setup-Shim.ps1                       einrichten (Standard)
#   Setup-Shim.ps1 -Action Check         Zustand prüfen, bei Bedarf Reparatur anbieten (-Repair: ohne Rückfrage)
#   Setup-Shim.ps1 -Action Uninstall     Original zurücklegen
# Rückfall: ohne Proxy läuft der Mod über den Dateikanal, nichts hier ist für das Spiel Pflicht.
param(
    [ValidateSet('Install', 'Check', 'Uninstall')][string]$Action = 'Install',
    [switch]$Repair
)
. (Join-Path $PSScriptRoot 'Common.ps1')

$ShimDir   = Join-Path $PSScriptRoot 'shim'
$ProxySrc  = Join-Path $ShimDir 'steam_api64.dll'
$KnownFile = Join-Path $ShimDir 'known-originals.txt'
$StateFile = Join-Path $AppDir 'shim-state.json'
$Marker    = 'MPSHIM-PROXY-1'   # ASCII string inside the proxy, see steam_api64_proxy.c

function Get-Sha($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToUpper() }

# The proxy contains the marker; the original DLL never does.
function Test-IsProxy($path) {
    [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($path)).Contains($Marker)
}

function Get-KnownOriginals {
    if (-not (Test-Path -LiteralPath $KnownFile)) { throw 'In diesem Paket fehlt shim\known-originals.txt.' }
    @(Get-Content -LiteralPath $KnownFile | ForEach-Object { if ($_ -match '^\s*([0-9A-Fa-f]{64})\b') { $Matches[1].ToUpper() } })
}

function Get-Paths {
    $game = Find-GameDir (Get-SteamPath)
    @{ Game = $game; Dll = (Join-Path $game 'steam_api64.dll'); Orig = (Join-Path $game 'steam_api64_orig.dll') }
}

function Read-State {
    if (Test-Path -LiteralPath $StateFile) { return Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json }
    return $null
}

# One of: OK, OUTDATED, RESTORED, UPDATED, BROKEN, NOTINSTALLED, MISSING (see Check below for what each means).
function Get-ShimState($p) {
    if (-not (Test-Path -LiteralPath $p.Dll)) { return 'MISSING' }
    $hasOrig = Test-Path -LiteralPath $p.Orig
    if (Test-IsProxy $p.Dll) {
        if (-not $hasOrig) { return 'BROKEN' }
        $st = Read-State
        if ($st -and $st.origSha256 -ne (Get-Sha $p.Orig)) { return 'BROKEN' }
        if ((Get-Sha $p.Dll) -ne (Get-Sha $ProxySrc)) { return 'OUTDATED' }
        return 'OK'
    }
    if (-not $hasOrig) { return 'NOTINSTALLED' }
    if ((Get-Sha $p.Dll) -eq (Get-Sha $p.Orig)) { return 'RESTORED' }   # Steam put the original back
    return 'UPDATED'                                                     # a game update shipped a different DLL
}

function Install-Shim($p) {
    if (-not (Test-Path -LiteralPath $ProxySrc)) { throw 'In diesem Paket fehlt shim\steam_api64.dll.' }
    if (-not (Test-Path -LiteralPath $p.Dll)) { throw 'steam_api64.dll fehlt im Spielordner. Steam > Spieldateien überprüfen, dann noch einmal.' }
    if (Test-IsProxy $p.Dll) {
        if (-not (Test-Path -LiteralPath $p.Orig)) { throw 'Der Proxy liegt schon da, aber steam_api64_orig.dll fehlt. Steam > Spieldateien überprüfen (stellt das Original zurück), dann noch einmal.' }
    } else {
        $sha = Get-Sha $p.Dll
        if ((Get-KnownOriginals) -notcontains $sha) {
            throw "Diese steam_api64.dll kennt der Proxy nicht (SHA256 $sha). Wahrscheinlich ein Spiel-Update. Es wurde nichts verändert, der Mod läuft über den Dateikanal. Der Proxy muss für die neue Version neu gebaut werden."
        }
        Copy-Item -LiteralPath $p.Dll -Destination $p.Orig -Force
        if ((Get-Sha $p.Orig) -ne $sha) { throw 'Die Sicherung des Originals ist nicht identisch (Datenträger voll?). Es wurde nichts verändert.' }
    }
    $tmp = "$($p.Dll).new"
    Copy-Item -LiteralPath $ProxySrc -Destination $tmp -Force
    Move-Item -LiteralPath $tmp -Destination $p.Dll -Force
    New-Item -ItemType Directory -Force $AppDir | Out-Null
    [ordered]@{ origSha256 = (Get-Sha $p.Orig); proxySha256 = (Get-Sha $p.Dll); game = $p.Game; date = (Get-Date -Format 'yyyy-MM-dd HH:mm') } |
        ConvertTo-Json | Set-Content -LiteralPath $StateFile
}

try {
    switch ($Action) {
        'Install' {
            Write-Host 'Fields of Mistria zu zweit: schneller Kanal (Proxy-DLL) einrichten' -ForegroundColor Cyan
            Assert-GameClosed
            $p = Get-Paths
            Step '1/2  Original sichern und Proxy einsetzen'
            Install-Shim $p
            Ok "Original gesichert als steam_api64_orig.dll (SHA256 $((Read-State).origSha256))."
            Step '2/2  Prüfen'
            $s = Get-ShimState $p
            if ($s -ne 'OK') { throw "Nach dem Einrichten ist der Zustand $s statt OK." }
            Ok 'Der Proxy ist eingesetzt. Nach "Spieldateien überprüfen" oder einem Spiel-Update: Setup-Shim.ps1 -Action Check.'
        }
        'Check' {
            $p = Get-Paths
            $s = Get-ShimState $p
            $msg = @{
                OK           = 'Alles in Ordnung: der Proxy ist eingesetzt, das Original ist unverändert.'
                OUTDATED     = 'Der eingesetzte Proxy ist älter als der im Paket.'
                RESTORED     = 'Steam hat das Original zurückgelegt (Spieldateien überprüfen oder Update). Der Proxy fehlt.'
                UPDATED      = 'Ein Spiel-Update hat eine andere steam_api64.dll gebracht. Der Proxy fehlt.'
                BROKEN       = 'Proxy und gesichertes Original passen nicht zusammen (steam_api64_orig.dll fehlt oder wurde verändert).'
                NOTINSTALLED = 'Der Proxy ist nicht eingerichtet.'
                MISSING      = 'steam_api64.dll fehlt im Spielordner.'
            }[$s]
            if ($s -eq 'OK') { Ok $msg; exit 0 }
            Warn $msg
            if ($s -eq 'BROKEN' -or $s -eq 'MISSING') {
                Warn 'Reparatur: Steam > Spieldateien überprüfen, danach Setup-Shim.ps1 noch einmal. Bis dahin läuft der Mod über den Dateikanal.'
                exit 1
            }
            if (-not $Repair) {
                if ((Read-Host '  Jetzt reparieren? (j/n)') -notmatch '^[jJyY]') { exit 1 }
            }
            Assert-GameClosed
            Install-Shim $p
            Ok 'Repariert.'
        }
        'Uninstall' {
            Write-Host 'Fields of Mistria zu zweit: Proxy-DLL entfernen' -ForegroundColor Cyan
            Assert-GameClosed
            $p = Get-Paths
            if ((Test-Path -LiteralPath $p.Dll) -and (Test-IsProxy $p.Dll)) {
                if (-not (Test-Path -LiteralPath $p.Orig)) { throw 'steam_api64_orig.dll fehlt. Steam > Spieldateien überprüfen stellt das Original zurück.' }
                Move-Item -LiteralPath $p.Orig -Destination $p.Dll -Force
                Ok 'Das Original liegt wieder als steam_api64.dll im Spielordner.'
            } elseif (Test-Path -LiteralPath $p.Orig) {
                if (Test-Path -LiteralPath $p.Dll) {
                    Remove-Item -LiteralPath $p.Orig -Force   # Steam already restored the original; only our copy is left
                    Ok 'Steam hatte das Original schon zurückgelegt; die übrige Sicherung ist gelöscht.'
                } else {
                    Move-Item -LiteralPath $p.Orig -Destination $p.Dll   # the proxy is gone (Defender?): the original goes back
                    Ok 'Der Proxy fehlte; das Original liegt wieder als steam_api64.dll im Spielordner.'
                }
            } else {
                Note 'Nichts zu entfernen.'
            }
            if (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile -Force }
        }
    }
    exit 0
} catch {
    Write-Host ''
    Write-Host "Das hat leider nicht geklappt: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Das Spiel selbst bleibt unverändert nutzbar; im Zweifel Steam > Spieldateien überprüfen.'
    exit 1
}
