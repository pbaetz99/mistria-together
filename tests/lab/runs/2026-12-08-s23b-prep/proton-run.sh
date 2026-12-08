#!/usr/bin/env bash
# S23b-prep: ein Start der Windows-EXE im Proton-Labor (S54) mit dem Mess-Proxy (native/shim-windows/build/measure/steam_api64.dll).
# Aufruf: proton-run.sh <repo> <orig.dll> <name> <fotoordner> [welt]     Ausgabe: eine Zeile je Befund, das Log, zuletzt die Zeile von stop.sh.
#   <orig.dll> liegt als steam_api64_orig.dll neben dem Mess-Proxy: die echte Depot-DLL (Lage des Termins; im Labor ohne Steam, also
#   init=1 und keine Pumpe) oder die Labor-Variante build/lab/steam_api64.dll (Steam-Attrappe: init=0, Pumpe und Shutdown laufen).
#   welt: nach dem Titel den Laborstand laden (Continue), damit das Log Titel, Ladebildschirm und Welt zeigt.
# Vorher den Laborordner sichern, nachher zurueckspielen (Laufbericht 2026-12-08-s23b-prep.md). Das Labor ist exklusiv (ANSAGEN).
set -uo pipefail
REPO="$1"; ORIG="$2"; NAME="$3"; SHOTS="$4"; WORLD="${5:-}"; L="${MISTRIA_LAB:-$HOME/.cache/mistria-lab-proton}"; export MISTRIA_LAB="$L"
GAME="$L/home/.local/share/Steam/steamapps/common/Fields of Mistria"; F="$L/a/data/FieldsOfMistria"; LOG="$GAME/mt_measure.log"
avail=$(free -g | awk 'NR==2{print $7}'); [[ "$avail" -ge 8 ]] || { echo "ABBRUCH, nur $avail GB frei"; exit 1; }
[[ -z "$("$L/procs.sh")" ]] || { echo "ABBRUCH, Labor laeuft schon"; exit 1; }
cp "$REPO/native/shim-windows/build/measure/steam_api64.dll" "$GAME/steam_api64.dll"; cp "$ORIG" "$GAME/steam_api64_orig.dll"
rm -f "$LOG"; t0=$(date +%s)
WINEDEBUG=+loaddll "$L/start.sh" >/dev/null
title=no; for _ in $(seq 90); do [[ "$F/log.txt" -nt "$L/a/gs.unit" ]] && grep -q "Main Theme" "$F/log.txt" && { title="$(( $(date +%s)-t0 ))s"; break; }; sleep 1; done
sleep 12   # die Callback-Pumpe des Spiels laeuft erst 7 bis 8 s nach InitFlat (Beleg A0.1)
"$REPO/tools/lab.sh" shot a "$SHOTS/$NAME-titel.png" >/dev/null 2>&1
if [[ "$WORLD" == welt ]]; then "$REPO/tools/lab.sh" continue a; sleep 20; "$REPO/tools/lab.sh" shot a "$SHOTS/$NAME-welt.png" >/dev/null 2>&1; fi
echo "$NAME: avail=${avail}G title=$title"
echo "$NAME: loaddll $(grep -ci 'Loaded.*steam_api64\.dll' "$L/a/gs.out") x steam_api64.dll, $(grep -ci 'Loaded.*steam_api64_orig\.dll' "$L/a/gs.out") x steam_api64_orig.dll, $(grep -ci 'Loaded.*mpnet' "$L/a/gs.out") x mpnet*.dll"
stop="$("$L/stop.sh" 2>&1 | tail -1)"
sleep 1
echo "$NAME: log $(wc -l < "$LOG" 2>/dev/null) Zeilen, $(grep -c '[^a-z0-9 =_.,-]' "$LOG" 2>/dev/null) davon mit anderen Zeichen als a-z 0-9 = _ . , -"
sed "s/^/$NAME: log: /" "$LOG" 2>/dev/null
echo "$NAME: $stop"
