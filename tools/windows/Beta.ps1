# Channel switch and installer of the 1.0 line (Windows). Run through Beta-Einschalten.bat / Beta-Ausschalten.bat, or:
#   Beta.ps1 -Action On | Off | Restore -Stamp 20261212-153000 | Status
# The same script is the beta switch (Beta.ps1) and, as Setup.ps1 in the "stable" package (started by Setup.bat), the installer of 1.0:
# the file CHANNEL next to it says which ("beta", or "stable"; none is beta). A stable package installs when no -Action is given.
#   On       5.5 or beta -> this package: backup, relay off, mod, proxy DLL + net part, marker "<channel> <version>"
#   Off      back to 5.5: backup, 5.5 setup from zurueck\, proxy removed, marker removed
#   Restore  put saves and mod_data back from a backup
# Never a step back: an installed version newer than the package, or a stable installation under a beta package, stops On (nothing changed).
# Package layout (next to this script): Common.ps1, Setup-Shim.ps1, Multiplayer\, shim\ (steam_api64.dll, mpnet.dll,
# known-originals.txt, VERSION), zurueck\ (the 5.5 package with Setup.ps1; optional in stable).
# Every switch is all-or-nothing: if a step fails, everything done so far is undone and the previous channel is left whole.
# Net part lives in %LOCALAPPDATA%\MistriaMultiplayer\net (where the proxy reads it, native/shim-windows/README.md).
# Test only (MT_BETA_TEST=1): MT_BETA_FAIL_AT=<name> stops after that step, MOMI is skipped; MT_BETA_GAME overrides the game folder.
param(
    [ValidateSet('On', 'Off', 'Restore', 'Status')][string]$Action = 'Status',
    [string]$Stamp = ''
)
. (Join-Path $PSScriptRoot 'Common.ps1')

$Self      = Split-Path -Leaf $PSCommandPath
$Channel   = 'beta'
$ChFile    = Join-Path $PSScriptRoot 'CHANNEL'
if ((Test-Path -LiteralPath $ChFile) -and ((Get-Content -LiteralPath $ChFile -Raw).Trim() -eq 'stable')) { $Channel = 'stable' }
if ($Channel -eq 'stable') { $Label = 'Mistria Together'; $Word = '1.0' } else { $Label = 'Beta'; $Word = 'beta' }
if ($Channel -eq 'stable' -and -not $PSBoundParameters.ContainsKey('Action')) { $Action = 'On' }   # Setup.bat without an argument installs
$Test      = ($env:MT_BETA_TEST -eq '1' -and [bool]$env:MT_BETA_GAME)   # test knobs only together with a throw-away game folder
$SaveRoot  = Join-Path $env:LOCALAPPDATA 'FieldsOfMistria'
$Mp        = Join-Path $SaveRoot 'momi_mp'
$NetDir    = Join-Path $AppDir 'net'
$Backups   = Join-Path $AppDir 'backups'
$ShimSrc   = Join-Path $PSScriptRoot 'shim'
$ShimPs    = Join-Path $PSScriptRoot 'Setup-Shim.ps1'
$Marker    = Join-Path $Mp 'channel'
$AsideFiles = @('world_snapshot.json', 'remote.json')
$AsideControl = @('mp_control.json', 'out.json')   # the control files of an earlier run: the net part would take a stale one at its start; always aside
$script:Bk = $null
$script:Undo = $false
$script:F = @{ Relay = $false; Snap = $false; Mod = $false; Shim = $false; Mark = $false }

function Stop-Here($text) { throw $text }
function Fail-At($name) { if ($Test -and $env:MT_BETA_FAIL_AT -eq $name) { Stop-Here "test failure after $name" } }
function Get-Channel { if (Test-Path -LiteralPath $Marker) { (Get-Content -LiteralPath $Marker -Raw).Trim() } else { '' } }
# Stable: the marker says so, or a stable update went in (update\installed.json, written by the installers of the net part and the loader).
function Test-StableInstall {
    $c = Get-Channel
    if ($c -like 'stable*') { return $true }
    if ($c -notlike 'beta*') { return $false }   # installed.json counts only while a 1.0 marker exists: after "off" it is a leftover
    $f = Join-Path (Join-Path $Mp 'update') 'installed.json'
    return ((Test-Path -LiteralPath $f) -and ((Get-Content -LiteralPath $f -Raw) -match '"channel"\s*:\s*"stable"'))
}
function Get-ModVersion($dir) {
    $f = Join-Path $dir 'manifest.json'
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    if ((Get-Content -LiteralPath $f -Raw) -match '"version"\s*:\s*"([^"]+)"') { return $Matches[1] }
    return ''
}
function Get-Sha($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToUpper() }
function Test-IsProxy($path) { [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($path)).Contains('MPSHIM-PROXY-1') }

function Get-Game {
    if ($Test -and $env:MT_BETA_GAME) { return $env:MT_BETA_GAME }
    return Find-GameDir (Get-SteamPath)
}
function Set-Context {
    $script:Game = Get-Game
    $script:Dll  = Join-Path $script:Game 'steam_api64.dll'
    $script:ModDest = Join-Path (Join-Path $script:Game 'mods') 'Multiplayer'
    Assert-GameClosed
    Ok "Game: $($script:Game)"
}
function Get-Lock {
    $script:Mutex = New-Object Threading.Mutex($false, 'Local\MistriaBetaSwitch')
    if (-not $script:Mutex.WaitOne(0)) { Stop-Here 'Another switch is running.' }
}

# Full copy of everything a switch touches. Without the DONE file a backup counts as unusable.
function New-Backup($label, $keep) {   # $keep: a backup that pruning must keep (the restore source)
    $name = "$label-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    while (Test-Path -LiteralPath (Join-Path $Backups $name)) { Start-Sleep -Seconds 1; $name = "$label-$(Get-Date -Format 'yyyyMMdd-HHmmss')" }
    $bk = Join-Path $Backups $name
    New-Item -ItemType Directory -Force $bk | Out-Null
    foreach ($d in 'saves', 'momi_mp', 'mod_data') {
        $src = Join-Path $SaveRoot $d
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $bk $d) -Recurse -Force }
    }
    if (Test-Path -LiteralPath $script:ModDest) { Copy-Item -LiteralPath $script:ModDest -Destination (Join-Path $bk 'mod') -Recurse -Force }
    if (Test-Path -LiteralPath $NetDir) { Copy-Item -LiteralPath $NetDir -Destination (Join-Path $bk 'net') -Recurse -Force }
    if (Test-Path -LiteralPath $StartupLink) { Copy-Item -LiteralPath $StartupLink -Destination (Join-Path $bk 'startup.lnk') -Force }
    $was = @{ link = (Test-Path -LiteralPath $StartupLink); running = (Test-RelayRunning); proxy = ((Test-Path -LiteralPath $script:Dll) -and (Test-IsProxy $script:Dll)) }
    $was | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $bk 'was.json')
    Set-Content -LiteralPath (Join-Path $bk 'DONE') -Value ''
    $script:Bk = $bk
    Ok "Backup: $bk"
    # keep this backup and the two newest others of the beta tools (install.sh does the same on Linux); vor-5.5.x of the 5.5 setup is not ours
    Get-ChildItem -LiteralPath $Backups -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^vor-(beta|55|restore|update)-' -and $_.FullName -ne $bk -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
        Sort-Object LastWriteTime -Descending | Select-Object -Skip 2 | Where-Object { $_.FullName -ne $keep } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}

function Invoke-ModBuild {
    if ($Test) { return }
    $r = Invoke-MomiImages (Get-Momi) $script:Game
    $log = $r.log; $why = $r.why
    if ($why) { Stop-Here "MOMI: $why (log: $log)" }
}
function Set-Mod($src) {
    $new = "$($script:ModDest).new"
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
    New-Item -ItemType Directory -Force (Split-Path $script:ModDest) | Out-Null
    Copy-Item -LiteralPath $src -Destination $new -Recurse -Force
    if (Test-Path -LiteralPath $script:ModDest) { Remove-Item -LiteralPath $script:ModDest -Recurse -Force }
    Move-Item -LiteralPath $new -Destination $script:ModDest
}
function Invoke-ShimScript($action) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ShimPs -Action $action
    if ($LASTEXITCODE -ne 0) { Stop-Here "Setup-Shim.ps1 -Action $action failed." }
}
function Set-Aside([bool]$Upgrade = $false) {
    $script:F.Snap = $true
    $aside = Join-Path $script:Bk 'aside'
    New-Item -ItemType Directory -Force $aside | Out-Null
    foreach ($f in $(if ($Upgrade) { $AsideControl } else { $AsideFiles + $AsideControl })) {
        $p = Join-Path $Mp $f
        if (Test-Path -LiteralPath $p) { Move-Item -LiteralPath $p -Destination (Join-Path $aside $f) -Force }
    }
}
function Set-Marker($text) {
    $script:F.Mark = $true
    New-Item -ItemType Directory -Force $Mp | Out-Null
    $tmp = "$Marker.new"
    [IO.File]::WriteAllText($tmp, "$text`n", (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Marker -Force
    if ($Channel -eq 'beta') {   # the beta shows the log window; stable does not, and an old wish of the menu for the other channel goes
        [IO.File]::WriteAllText((Join-Path $Mp 'debug_console'), "1`n", (New-Object Text.UTF8Encoding($false)))
    } else {
        foreach ($n in 'debug_console', 'channel_want') { Remove-Item -LiteralPath (Join-Path $Mp $n) -Force -ErrorAction SilentlyContinue }
    }
}
function Set-NetPart($ver) {
    # net\current is one ASCII line without BOM, the proxy refuses anything else (README of shim-windows)
    New-Item -ItemType Directory -Force $NetDir | Out-Null
    Copy-Item -LiteralPath (Join-Path $ShimSrc 'mpnet.dll') -Destination (Join-Path $NetDir "mpnet-$ver.dll") -Force
    $tmp = Join-Path $NetDir 'current.new'
    [IO.File]::WriteAllText($tmp, $ver, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination (Join-Path $NetDir 'current') -Force
    Remove-Item -LiteralPath (Join-Path $NetDir 'running') -Force -ErrorAction SilentlyContinue
}

# ---- undo: back to the state in $Bk. Each part is safe to run when its step never started. ----
function Undo-All {
    $ErrorActionPreference = 'Continue'
    Warn 'Undoing the changes ...'
    $bk = $script:Bk
    $was = Get-Content -LiteralPath (Join-Path $bk 'was.json') -Raw | ConvertFrom-Json
    if ($script:F.Mark) {
        $old = Join-Path (Join-Path $bk 'momi_mp') 'channel'
        if (Test-Path -LiteralPath $old) { Copy-Item -LiteralPath $old -Destination $Marker -Force } else { Remove-Item -LiteralPath $Marker -Force -ErrorAction SilentlyContinue }
        $debug = Join-Path $Mp 'debug_console'; $oldDebug = Join-Path (Join-Path $bk 'momi_mp') 'debug_console'
        if (Test-Path -LiteralPath $oldDebug) { Copy-Item -LiteralPath $oldDebug -Destination $debug -Force } else { Remove-Item -LiteralPath $debug -Force -ErrorAction SilentlyContinue }
        $want = Join-Path $Mp 'channel_want'; $oldWant = Join-Path (Join-Path $bk 'momi_mp') 'channel_want'
        if (Test-Path -LiteralPath $oldWant) { Copy-Item -LiteralPath $oldWant -Destination $want -Force } else { Remove-Item -LiteralPath $want -Force -ErrorAction SilentlyContinue }
    }
    if ($script:F.Shim) {
        $isProxy = (Test-Path -LiteralPath $script:Dll) -and (Test-IsProxy $script:Dll)
        try {
            if ($was.proxy -and -not $isProxy) { Invoke-ShimScript 'Install' }
            if (-not $was.proxy -and ($isProxy -or -not (Test-Path -LiteralPath $script:Dll))) { Invoke-ShimScript 'Uninstall' }
        } catch { Warn "Proxy undo: $($_.Exception.Message)" }
        if (Test-Path -LiteralPath $NetDir) { Remove-Item -LiteralPath $NetDir -Recurse -Force }
        if (Test-Path -LiteralPath (Join-Path $bk 'net')) { Copy-Item -LiteralPath (Join-Path $bk 'net') -Destination $NetDir -Recurse -Force }
    }
    if ($script:F.Mod) {
        foreach ($x in $script:ModDest, "$($script:ModDest).new") { if (Test-Path -LiteralPath $x) { Remove-Item -LiteralPath $x -Recurse -Force } }
        if (Test-Path -LiteralPath (Join-Path $bk 'mod')) { Copy-Item -LiteralPath (Join-Path $bk 'mod') -Destination $script:ModDest -Recurse -Force }
        try { Invoke-ModBuild } catch { Warn "Mod rebuild: $($_.Exception.Message)" }
    }
    if ($script:F.Snap) {
        foreach ($f in $AsideFiles + $AsideControl) {
            $p = Join-Path (Join-Path $bk 'aside') $f
            if (Test-Path -LiteralPath $p) { Move-Item -LiteralPath $p -Destination (Join-Path $Mp $f) -Force }
        }
    }
    if ($script:F.Relay) {
        if ($was.link -and (Test-Path -LiteralPath (Join-Path $bk 'startup.lnk'))) { Copy-Item -LiteralPath (Join-Path $bk 'startup.lnk') -Destination $StartupLink -Force }
        elseif (-not $was.link) { Remove-Item -LiteralPath $StartupLink -Force -ErrorAction SilentlyContinue }
        if ($was.running -and -not (Test-RelayRunning) -and (Test-Path -LiteralPath $RelayExe)) { Start-Process -FilePath $RelayExe -WorkingDirectory $AppDir }
        if (-not $was.running) { Stop-OwnRelay }
    }
    Warn 'Undone. The previous channel is as it was.'
}

function Test-SmartAppControl {
    # 0 = off, 1 = enforced, 2 = evaluation (VerifiedAndReputablePolicyState)
    $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -Name VerifiedAndReputablePolicyState -ErrorAction SilentlyContinue).VerifiedAndReputablePolicyState
    if ($v -eq 1) { Stop-Here 'Smart App Control is on and blocks unsigned DLLs. Nothing was changed. Stay on 5.5, or turn it off in Windows Security (this cannot be turned back on).' }
    if ($v -eq 2) { Warn 'Smart App Control is in evaluation mode and may block the beta DLL later.' }
}
function Test-ShimPackage {
    foreach ($f in 'steam_api64.dll', 'mpnet.dll', 'known-originals.txt', 'VERSION') {
        if (-not (Test-Path -LiteralPath (Join-Path $ShimSrc $f))) { Stop-Here "Package incomplete: shim\$f is missing." }
    }
    if (-not (Test-Path -LiteralPath $ShimPs)) { Stop-Here 'Package incomplete: Setup-Shim.ps1 is missing.' }
    $ver = (Get-Content -LiteralPath (Join-Path $ShimSrc 'VERSION') -Raw).Trim()
    if ($ver -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,62}\z') { Stop-Here 'shim\VERSION is not a valid version.' }
    # the game DLL must be the proxy already or a known original, before anything is touched
    if (-not (Test-Path -LiteralPath $script:Dll)) { Stop-Here 'steam_api64.dll is missing in the game folder. Verify game files in Steam, then try again.' }
    if (-not (Test-IsProxy $script:Dll)) {
        $sha = Get-Sha $script:Dll
        $known = @(Get-Content -LiteralPath (Join-Path $ShimSrc 'known-originals.txt') | ForEach-Object { if ($_ -match '^\s*([0-9A-Fa-f]{64})\b') { $Matches[1].ToUpper() } })
        if ($known -notcontains $sha) { Stop-Here "This game version is not known to the beta (steam_api64.dll $sha). Nothing was changed." }
    }
    return $ver
}

function Invoke-On {
    Step "$Label on: checking"
    Get-Lock; Set-Context
    $currentChannel = Get-Channel
    $currentMod = Get-ModVersion (Join-Path (Join-Path $script:Game 'mods') 'Multiplayer')
    $has55 = Test-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot 'zurueck') 'Setup.ps1')
    if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot 'Multiplayer') 'manifest.json')) -or ($Channel -eq 'beta' -and -not $has55)) {
        Stop-Here 'Package incomplete: Multiplayer\ (or zurueck\Setup.ps1 of a beta package) is missing. Unpack the whole package.'
    }
    $betaVer = Get-ModVersion (Join-Path $PSScriptRoot 'Multiplayer')
    if (-not $betaVer) { Stop-Here 'Cannot read the version of this package.' }
    if ($Channel -eq 'stable' -and $betaVer.Contains('-')) { Stop-Here "This is a stable package but version $betaVer is a pre-release. Nothing was changed." }
    if ($Channel -eq 'beta' -and -not $betaVer.Contains('-')) { Stop-Here "This is a beta package but version $betaVer is a release. Nothing was changed." }
    # never a step back: not to an older version, and a stable installation is not moved to the beta by a beta package
    if ($currentMod -and $currentMod -ne $betaVer -and (Test-VerNewer $currentMod $betaVer)) { Stop-Here "Version $currentMod is installed; this package ($betaVer) is older. Nothing was changed." }
    if ($Channel -eq 'beta' -and (Test-StableInstall)) { Stop-Here "This PC is on the stable channel ($currentMod). A beta package would move it back to the beta. Nothing was changed." }
    $isOne = ($currentChannel -like 'beta*' -or $currentChannel -like 'stable*')
    $upgrade = ($isOne -and ($currentMod -ne $betaVer -or -not ($currentChannel -like "$Channel*")))
    if ($isOne -and -not $upgrade) {   # a new build here would overwrite the 5.5 backup that off needs
        Ok "Already on $Word ($betaVer). Removed a mod? Run: $Self -Action Off, then On."
        Show-ExtraMods $script:Game; return
    }
    if ($upgrade) { Ok "Updating $currentMod -> $betaVer." }
    $netVer = Test-ShimPackage
    if (-not $Test) { Test-SmartAppControl; Get-Momi | Out-Null }
    Ok 'Checks passed.'

    Step '1/5  Backup'; New-Backup 'vor-beta'; $script:Undo = $true; Fail-At 'on-backup'
    Step '2/5  Relay off'
    $script:F.Relay = $true
    Stop-OwnRelay; Remove-OldStartupLinks
    if (Test-Path -LiteralPath $StartupLink) { Remove-Item -LiteralPath $StartupLink -Force }
    if (Test-RelayRunning) { Stop-Here 'A relay is still running. Stop it, then try again. Nothing was changed.' }
    Fail-At 'on-relay'
    Step '3/5  Old files aside'; Set-Aside $upgrade; Fail-At 'on-aside'
    Step '4/5  Mod'
    $script:F.Mod = $true; Set-Mod (Join-Path $PSScriptRoot 'Multiplayer'); Invoke-ModBuild; Fail-At 'on-mod'
    Step '5/5  Proxy DLL and net part'
    $script:F.Shim = $true
    if (-not $Test) {
        Invoke-ShimScript 'Install'
        Start-Sleep -Seconds 3   # Defender: a quarantined DLL is gone or changed after a moment
        if (-not (Test-Path -LiteralPath $script:Dll) -or (Get-Sha $script:Dll) -ne (Get-Sha (Join-Path $ShimSrc 'steam_api64.dll'))) {
            Stop-Here 'The proxy DLL was removed or changed right after install (Windows Defender?).'
        }
    }
    Set-NetPart $netVer
    if (-not $Test -and -not (Test-Path -LiteralPath (Join-Path $NetDir "mpnet-$netVer.dll"))) { Stop-Here 'The net part was removed right after install (Windows Defender?).' }
    Fail-At 'on-shim'
    Set-Marker "$Channel $betaVer"; Fail-At 'on-marker'
    $script:Undo = $false
    Write-Host ''
    Write-Host "$Label $betaVer is on." -ForegroundColor Green
    if ($has55) { Write-Host "Back to 5.5 any time: $(if ($Channel -eq 'beta') { 'Beta-Ausschalten.bat' } else { "$Self -Action Off" })" }
    Show-ExtraMods $script:Game
}

function Invoke-Off {
    Step "$Label off: checking"
    Get-Lock; Set-Context
    if ((Get-Channel) -notlike 'beta*' -and (Get-Channel) -notlike 'stable*') { Ok 'Not on the 1.0 line.'; return }
    $setup55 = Join-Path (Join-Path $PSScriptRoot 'zurueck') 'Setup.ps1'
    if (-not (Test-Path -LiteralPath $setup55)) { Stop-Here "There is no 5.5 package in this folder (zurueck\Setup.ps1). Nothing was changed. Your saves come back with: $Self -Action Restore -Stamp <time>" }
    Ok 'Checks passed.'

    Step '1/4  Backup'; New-Backup 'vor-55'; $script:Undo = $true; Fail-At 'off-backup'
    Step '2/4  5.5 setup'
    $script:F.Mod = $true; $script:F.Relay = $true
    if (-not $Test) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup55
        if ($LASTEXITCODE -ne 0) { Stop-Here 'The 5.5 setup failed.' }
    }
    Fail-At 'off-setup'
    Step '3/4  Proxy removed, world copy aside'
    $script:F.Shim = $true
    if (-not $Test) { Invoke-ShimScript 'Uninstall' }
    if (Test-Path -LiteralPath $NetDir) { Remove-Item -LiteralPath $NetDir -Recurse -Force }
    Set-Aside; Fail-At 'off-shim'
    Step '4/4  Marker'
    $script:F.Mark = $true
    Remove-Item -LiteralPath $Marker -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $Mp 'debug_console') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $Mp 'channel_want') -Force -ErrorAction SilentlyContinue   # the menu's update channel (AP-23)
    Fail-At 'off-marker'
    $script:Undo = $false
    Write-Host ''
    Write-Host 'Back on 5.5.' -ForegroundColor Green
    Write-Host 'Start the game and check the title shows v5.5.x.'
}

function Invoke-Restore {
    Get-Lock; Set-Context
    if (-not $Stamp) {
        Write-Host "Usage: $Self -Action Restore -Stamp <time>   Backups:"
        Get-ChildItem -LiteralPath $Backups -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^vor-(beta|55|restore)-' } | ForEach-Object { Write-Host "  $($_.Name)" }
        Stop-Here 'No time given.'
    }
    if ($Stamp -notmatch '^(vor-(beta|55|restore)-)?[0-9]{8}-[0-9]{6}\z') { Stop-Here 'Time must look like 20261212-153000.' }
    $src = $null
    foreach ($n in @($Stamp, "vor-beta-$Stamp", "vor-55-$Stamp")) {
        $c = Join-Path $Backups $n
        if ($n -like 'vor-*' -and (Test-Path -LiteralPath (Join-Path $c 'DONE'))) { $src = $c; break }
    }
    if (-not $src) { Stop-Here "No complete backup for $Stamp." }
    Step "Restore saves and mod_data from $src"
    New-Backup 'vor-restore' $src
    if (-not (Test-Path -LiteralPath (Join-Path $src 'DONE'))) { Stop-Here "The backup $src is gone. Nothing was replaced." }
    foreach ($d in 'saves', 'mod_data') {
        $from = Join-Path $src $d
        if (-not (Test-Path -LiteralPath $from)) { continue }
        $dst = Join-Path $SaveRoot $d
        if (-not (Test-Path -LiteralPath $dst) -and (Test-Path -LiteralPath "$dst.vorher")) { Move-Item -LiteralPath "$dst.vorher" -Destination $dst }   # an interrupted run left the live copy in .vorher
        foreach ($x in "$dst.restoring", "$dst.vorher") { if (Test-Path -LiteralPath $x) { Remove-Item -LiteralPath $x -Recurse -Force } }
        Copy-Item -LiteralPath $from -Destination "$dst.restoring" -Recurse -Force
        if (Test-Path -LiteralPath $dst) { Move-Item -LiteralPath $dst -Destination "$dst.vorher" }
        Move-Item -LiteralPath "$dst.restoring" -Destination $dst
        if (Test-Path -LiteralPath "$dst.vorher") { Remove-Item -LiteralPath "$dst.vorher" -Recurse -Force }
    }
    Ok "Restored. The state before is kept in $($script:Bk)"
}

function Invoke-Status {
    $script:Game = Get-Game
    $script:Dll = Join-Path $script:Game 'steam_api64.dll'
    $script:ModDest = Join-Path (Join-Path $script:Game 'mods') 'Multiplayer'
    $c = Get-Channel; if (-not $c) { $c = '5.5 (no marker)' }
    Write-Host "Channel:  $c"
    Write-Host "Game:     $($script:Game)"
    Write-Host "Relay:    autostart $(if (Test-Path -LiteralPath $StartupLink) { 'on' } else { 'off' }), process $(if (Test-RelayRunning) { 'running' } else { 'not running' })"
    Write-Host "Proxy:    $(if ((Test-Path -LiteralPath $script:Dll) -and (Test-IsProxy $script:Dll)) { 'present' } else { 'absent' }); net part: $(if (Test-Path -LiteralPath (Join-Path $NetDir 'current')) { (Get-Content -LiteralPath (Join-Path $NetDir 'current') -Raw).Trim() } else { 'none' })"
    Write-Host "Mod:      $(Get-ModVersion $script:ModDest)"
    Write-Host "Debug:    $(if (Test-Path -LiteralPath (Join-Path $Mp 'debug_console')) { 'terminal on' } else { 'terminal off' })"
    $n = @(Get-ChildItem -LiteralPath $Backups -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^vor-(beta|55|restore)-' }).Count
    Write-Host "Backups:  $n ($Self -Action Restore)"
    Show-ExtraMods $script:Game
}

$rc = 0
try {
    switch ($Action) {
        'On'      { Invoke-On }
        'Off'     { Invoke-Off }
        'Restore' { Invoke-Restore }
        'Status'  { Invoke-Status }
    }
} catch {
    Write-Host ''
    Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red
    $rc = 1
} finally {
    # finally (not catch): Ctrl-C also undoes
    if ($script:Undo) {
        try { Undo-All } catch { Write-Host "Undo failed: $($_.Exception.Message). Backup: $($script:Bk). Run the switch again, or restore from the backup." -ForegroundColor Red }
    }
}
exit $rc
