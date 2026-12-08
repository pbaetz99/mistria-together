#!/usr/bin/env bash
# Proton-Labor beenden: Alt+F4 (Spiel beendet sich selbst), haengendes winedevice.exe per exakter PID, dann gamescope.
# Arbeitet nur, solange die eigene Scope-Unit laeuft: gs.display einer beendeten Huelle kann laengst einem anderen Labor gehoeren.
# Ausgabe eine Zeile: quit=<ds|no> wineserver_k=<rc|-> winedevice_kill=<n> gs=<self|term> rest=<Anzahl mit -9 beendeter PIDs> clean=<yes|no>
# quit ist das Mass fuer "Spiel beendet sich": Zeit von Alt+F4 bis FieldsOfMistria.exe weg ist (Zehntelsekunden). Die Huelle zaehlt nicht.
set -uo pipefail
L="${MISTRIA_LAB:-$HOME/.cache/mistria-lab-proton}"; dir="$L/a"; U="$(cat "$dir/gs.unit" 2>/dev/null)"
unit_up() { [[ -n "$U" ]] && systemctl --user is-active --quiet "$U.scope"; }
forget() { rm -f "$dir/gs.pid" "$dir/gs.display" "$dir/gs.wl"; }
unit_up || { forget; echo "laeuft nicht"; exit 0; }
game_up() { [[ "$("$L/procs.sh")" == *FieldsOfMistria.exe* ]]; }   # kein grep -q in der Pipe: pipefail + SIGPIPE meldete sonst "aus"
t0=$(date +%s%N); quit=no; wk=-
DISPLAY="$(cat "$dir/gs.display")" xdotool key alt+F4 2>/dev/null
for _ in $(seq 300); do game_up || { quit="$(( ($(date +%s%N)-t0)/100000000 ))ds"; break; }; sleep 0.1; done
# Nur wenn das Spiel nicht selbst endet: wineserver -k beendet es hart.
[[ "$quit" == no ]] && { WINEPREFIX="$L/compat/pfx" "$L/proton-ge/files/bin/wineserver" -k 2>/dev/null; wk=$?; }
# Nach dem eigenen Ende des Spiels bleibt ein winedevice.exe ohne wineserver haengen, ignoriert SIGTERM und haelt gamescope offen.
wd=0; for p in $("$L/procs.sh" | awk '/winedevice\.exe/{print $1}'); do kill -9 "$p" 2>/dev/null && wd=$((wd+1)); done
gs=self; for _ in $(seq 20); do unit_up || break; sleep 0.5; done
if unit_up; then gs=term; systemctl --user kill "$U.scope"; for _ in $(seq 20); do unit_up || break; sleep 0.5; done; fi
rest=0; for p in $("$L/procs.sh" | awk '{print $1}'); do kill -9 "$p" 2>/dev/null && rest=$((rest+1)); done
sleep 1; clean=yes; [[ -n "$("$L/procs.sh")" ]] && clean=no
forget
echo "quit=$quit wineserver_k=$wk winedevice_kill=$wd gs=$gs rest=$rest clean=$clean"
