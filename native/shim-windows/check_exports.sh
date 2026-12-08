#!/bin/bash
# Checks the export table of the proxy steam_api64.dll (make check). usage: check_exports.sh <proxy.dll> <expected-imports.txt> [original.dll]
# - DllMain is the entry point (without it the locks stay uninitialised and the game hangs in SteamAPI_InitFlat)
# - code is exactly the four hooks and the build marker; every other export forwards to steam_api64_orig.<same name>
# - every Steam name the game imports (expected-imports.txt) is exported
# - with the original DLL: the proxy exports every named export of it and nothing else but the marker
set -u
export LC_ALL=C
dll=$1; imports=$2; orig=${3:-}
fail() { echo "check-exports: $*"; exit 1; }
exports() { llvm-readobj --coff-exports "$1" | awk '/^ *Name: /{n=$2} /^ *ForwardedTo: /{f=$2} /^ *}/{if (n != "") print n, (f == "" ? "-" : f); n=""; f=""}' | sort; }

llvm-readobj --file-headers "$dll" | grep -q 'AddressOfEntryPoint: 0x[0-9A-F]*[1-9A-F]' || fail "no entry point (DllMain)"
ex=$(exports "$dll") || fail "cannot read $dll"
code=$(awk '$2 == "-" {print $1}' <<<"$ex" | sort | tr '\n' ' ')
want="SteamAPI_ISteamUserStats_SetAchievement SteamAPI_InitFlat SteamAPI_ManualDispatch_GetNextCallback SteamAPI_Shutdown mp_shim_marker "
[ "$code" = "$want" ] || fail "code exports are '$code', want '$want'"
bad=$(awk '$2 != "-" && $2 != "steam_api64_orig." $1' <<<"$ex")
[ -z "$bad" ] || fail "exports that do not forward to steam_api64_orig.<same name>:"$'\n'"$bad"
names=$(awk '{print $1}' <<<"$ex")
missing=$(grep -v '^#' "$imports" | sort | comm -23 - <(sort <<<"$names"))
[ -z "$missing" ] || fail "names the game imports but the proxy does not export:"$'\n'"$missing"
fw=$(awk '$2 != "-"' <<<"$ex" | wc -l)
if [ -n "$orig" ]; then
    on=$(exports "$orig" | awk '{print $1}' | sort) || fail "cannot read $orig"
    diff=$(comm -3 <(sort <<<"$on") <(grep -vx mp_shim_marker <<<"$names" | sort))
    [ -z "$diff" ] || fail "export names differ from the original DLL (left: only original, right: only proxy):"$'\n'"$diff"
    echo "check-exports: ok (all $(wc -l <<<"$on") named exports of the original: $fw forwarders, 4 hooks; plus the marker; all $(grep -vc '^#' "$imports") game imports exported)"
else
    echo "check-exports: ok against the game's $(grep -vc '^#' "$imports") imports only ($fw forwarders, 4 hooks, the marker); NO original DLL given, so not checked against its full export list"
fi
