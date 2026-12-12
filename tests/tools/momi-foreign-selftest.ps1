# Selbsttest für Test-MomiLog / Get-MomiForeign in tools/windows/Common.ps1 (Beispiel-Logs). Start: powershell -File momi-foreign-selftest.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\tools\windows\Common.ps1')
function Check($name, $cond) { if (-not $cond) { Write-Host "FEHLER: $name" -ForegroundColor Red; exit 1 } }
$t = "compile gate: OK`nInstalling Multiplayer 5.5.3 ...`n1 mod(s) installed"
$f = "! skipped mod 'a.b' v1: Compile Error`n"
Check 'fremd ausgelassen, eigener eingebaut' ($null -eq (Test-MomiLog "$f$t, 1 skipped" 'x'))
Check 'fremd gemeldet' ((Get-MomiForeign "$f$t") -eq 'a.b')
Check 'eigener ausgelassen' ($null -ne (Test-MomiLog "! skipped mod 'mistria_together.multiplayer' v1: x`n$t" 'x'))
Check 'keine Zeile zu uns' ($null -ne (Test-MomiLog "compile gate: OK`nInstalling Cool 1 ...`n1 mod(s) installed" 'x'))
Check 'Paket verlangt, fehlt' ($null -ne (Test-MomiLog $t 'x' $true))
Check 'Paket verlangt, da' ($null -eq (Test-MomiLog "$t`nInstalling MistriaTogetherExt 5.5.3 ..." 'x' $true))
Check 'Summen ohne Zeilen je Mod' ($null -ne (Test-MomiLog "compile gate: OK`n0 mod(s) installed, 1 skipped" 'x'))
Check 'Zeile zu uns, Summe null' ($null -ne (Test-MomiLog "compile gate: OK`nInstalling Multiplayer 5.5.3 ...`n0 mod(s) installed" 'x'))
Write-Host 'momi-foreign-selftest: OK'
