#!/usr/bin/env bash
# S10b: ein Start der Windows-EXE im Proton-Labor (S54) mit einer bestimmten Proxy-DLL und dem Netzteil-Platzhalter mpnet_fake.dll.
# Aufruf: proton-run.sh <repo> <proxy.dll> <name> <fotoordner>      Ausgabe: eine Zeile je Befund, zuletzt die Zeile von stop.sh.
# Vorher den Laborordner sichern, nachher zurueckspielen (Laufbericht 2026-12-08-s10b.md). Das Labor ist exklusiv (ANSAGEN).
set -uo pipefail
REPO="$1"; DLL="$2"; NAME="$3"; SHOTS="$4"; L="${MISTRIA_LAB:-$HOME/.cache/mistria-lab-proton}"; export MISTRIA_LAB="$L"
GAME="$L/home/.local/share/Steam/steamapps/common/Fields of Mistria"; F="$L/a/data/FieldsOfMistria"; M="$F/momi_mp"
N="$L/compat/pfx/drive_c/users/steamuser/AppData/Local/MistriaMultiplayer/net"   # seit dem Review-Nachlauf: nicht mehr $M/net
avail=$(free -g | awk 'NR==2{print $7}'); [[ "$avail" -ge 8 ]] || { echo "ABBRUCH, nur $avail GB frei"; exit 1; }
[[ -z "$("$L/procs.sh")" ]] || { echo "ABBRUCH, Labor laeuft schon"; exit 1; }
cp "$DLL" "$GAME/steam_api64.dll"
mkdir -p "$N"; cp "$REPO/native/shim-windows/build/t/mpnet_fake.dll" "$N/mpnet-s10b.dll"; printf 's10b\n' > "$N/current"
rm -f "$M/shim_state"; t0=$(date +%s)
WINEDEBUG=+loaddll "$L/start.sh" >/dev/null
title=no; for _ in $(seq 90); do [[ "$F/log.txt" -nt "$L/a/gs.unit" ]] && grep -q "Main Theme" "$F/log.txt" && { title="$(( $(date +%s)-t0 ))s"; break; }; sleep 1; done
sleep 12   # die Callback-Pumpe des Spiels laeuft erst 7 bis 8 s nach InitFlat (Beleg A0.1)
"$REPO/tools/lab.sh" shot a "$SHOTS/$NAME-titel.png" >/dev/null 2>&1
echo "$NAME: avail=${avail}G title=$title state='$(tr -d '\r\n' < "$M/shim_state" 2>/dev/null)'"
echo "$NAME: loaddll $(grep -ci 'Loaded.*steam_api64\.dll' "$L/a/gs.out") x steam_api64.dll, $(grep -ci 'Loaded.*steam_api64_orig\.dll' "$L/a/gs.out") x steam_api64_orig.dll, $(grep -ci 'Loaded.*mpnet-s10b\.dll' "$L/a/gs.out") x mpnet-s10b.dll"
grep -i 'steam_api64\|mpnet-s10b' "$L/a/gs.out" | sed "s#Z:.*mistria-lab-proton#<Labor>#; s/^/$NAME: /" | head -8
stop="$("$L/stop.sh" 2>&1 | tail -1)"
echo "$NAME: marker net.running='$(tr -d '\r\n' 2>/dev/null < "$M/net.running")' last_good='$(tr -d '\r\n' 2>/dev/null < "$N/last_good")' state_after='$(tr -d '\r\n' < "$M/shim_state" 2>/dev/null)'"
sed "s/^/$NAME: fakenet.log: /" "$M/fakenet.log" 2>/dev/null
sed "s/^/$NAME: shim.log: /" "$M/shim.log" 2>/dev/null | tail -12
echo "$NAME: $stop"
