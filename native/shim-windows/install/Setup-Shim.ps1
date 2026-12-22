# Proxy DLL for the fast channel (Windows). Replaces steam_api64.dll in the game folder with our proxy and puts the
# original next to it as steam_api64_orig.dll. Runs from the package folder like Setup.ps1 (Common.ps1 is next to it);
# the folder "shim" next to it holds steam_api64.dll (proxy) and known-originals.txt (allowed SHA256 of the original DLL).
#   Setup-Shim.ps1                       install (default)
#   Setup-Shim.ps1 -Action Check         check the state, offer a repair if needed (-Repair: without asking)
#   Setup-Shim.ps1 -Action Uninstall     put the original back
# Fallback: without the proxy the mod runs over the file channel, nothing here is required for the game.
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
    if (-not (Test-Path -LiteralPath $KnownFile)) { throw 'shim\known-originals.txt is missing in this package.' }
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
    if (-not (Test-Path -LiteralPath $ProxySrc)) { throw 'shim\steam_api64.dll is missing in this package.' }
    if (-not (Test-Path -LiteralPath $p.Dll)) { throw 'steam_api64.dll is missing in the game folder. Steam > Verify integrity of game files, then try again.' }
    if (Test-IsProxy $p.Dll) {
        if (-not (Test-Path -LiteralPath $p.Orig)) { throw 'The proxy is already there, but steam_api64_orig.dll is missing. Steam > Verify integrity of game files (puts the original back), then try again.' }
    } else {
        $sha = Get-Sha $p.Dll
        if ((Get-KnownOriginals) -notcontains $sha) {
            throw "The proxy does not know this steam_api64.dll (SHA256 $sha). Probably a game update. Nothing was changed, the mod runs over the file channel. The proxy must be built again for the new version."
        }
        Copy-Item -LiteralPath $p.Dll -Destination $p.Orig -Force
        if ((Get-Sha $p.Orig) -ne $sha) { throw 'The backup of the original is not identical (disk full?). Nothing was changed.' }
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
            Write-Host 'Mistria Together: Set up the fast channel (proxy DLL)' -ForegroundColor Cyan
            Assert-GameClosed
            $p = Get-Paths
            Step '1/2  Backing up the original and putting the proxy in place'
            Install-Shim $p
            Ok "Original backed up as steam_api64_orig.dll (SHA256 $((Read-State).origSha256))."
            Step '2/2  Checking'
            $s = Get-ShimState $p
            if ($s -ne 'OK') { throw "After the setup the state is $s instead of OK." }
            Ok 'The proxy is in place. After "Verify integrity of game files" or a game update: Setup-Shim.ps1 -Action Check.'
        }
        'Check' {
            $p = Get-Paths
            $s = Get-ShimState $p
            $msg = @{
                OK           = 'All is well: the proxy is in place, the original is unchanged.'
                OUTDATED     = 'The proxy in place is older than the one in the package.'
                RESTORED     = 'Steam put the original back (file verification or update). The proxy is missing.'
                UPDATED      = 'A game update brought another steam_api64.dll. The proxy is missing.'
                BROKEN       = 'The proxy and the backed-up original do not match (steam_api64_orig.dll is missing or was changed).'
                NOTINSTALLED = 'The proxy is not set up.'
                MISSING      = 'steam_api64.dll is missing in the game folder.'
            }[$s]
            if ($s -eq 'OK') { Ok $msg; exit 0 }
            Warn $msg
            if ($s -eq 'BROKEN' -or $s -eq 'MISSING') {
                Warn 'Repair: Steam > Verify integrity of game files, then run Setup-Shim.ps1 again. Until then the mod runs over the file channel.'
                exit 1
            }
            if (-not $Repair) {
                if ((Read-Host '  Repair now? (y/n)') -notmatch '^[yY]') { exit 1 }
            }
            Assert-GameClosed
            Install-Shim $p
            Ok 'Repaired.'
        }
        'Uninstall' {
            Write-Host 'Mistria Together: Remove the proxy DLL' -ForegroundColor Cyan
            Assert-GameClosed
            $p = Get-Paths
            if ((Test-Path -LiteralPath $p.Dll) -and (Test-IsProxy $p.Dll)) {
                if (-not (Test-Path -LiteralPath $p.Orig)) { throw 'steam_api64_orig.dll is missing. Steam > Verify integrity of game files puts the original back.' }
                Move-Item -LiteralPath $p.Orig -Destination $p.Dll -Force
                Ok 'The original is back in the game folder as steam_api64.dll.'
            } elseif (Test-Path -LiteralPath $p.Orig) {
                if (Test-Path -LiteralPath $p.Dll) {
                    Remove-Item -LiteralPath $p.Orig -Force   # Steam already restored the original; only our copy is left
                    Ok 'Steam had already put the original back; the leftover backup is deleted.'
                } else {
                    Move-Item -LiteralPath $p.Orig -Destination $p.Dll   # the proxy is gone (Defender?): the original goes back
                    Ok 'The proxy was missing; the original is back in the game folder as steam_api64.dll.'
                }
            } else {
                Note 'Nothing to remove.'
            }
            if (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile -Force }
        }
    }
    exit 0
} catch {
    Write-Host ''
    Write-Host "Sorry, that did not work: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'The game itself still works as before; if in doubt: Steam > Verify integrity of game files.'
    exit 1
}
