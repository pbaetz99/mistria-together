#!/usr/bin/env bash
# S24a Regression Sofort-Sync des Rasters (P3/P4-Art, Truhe CA-Art): eine Änderung auf der einen Seite über den Spielweg (use_item, interact,
# Truhenmenü schließen) ist auf der anderen Seite da; je Fall die Zeit in ms (Schleife über den Debug-Agenten, etwa 0,1 bis 0,2 s genau).
# Fälle je Richtung (b→a, a→b): hacken, gießen, Truhe setzen, Truhe füllen (Menü offen, Slot setzen, Menü zu), Truhe aufheben.
# Grün: jeder Fall kommt binnen LIMIT ms (Vorgabe 3000; erwartet unter 1000) an und auf beiden Seiten blieb grid_unmarked 0.
# Voraussetzung: Labor läuft, beide auf dem Hof (das Skript geht hin), Mod mit S24a. Exit 0 grün, 1 rot.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/tools/lab.sh"
M="$ROOT/tools/mmapi.py"
LIMIT="${LIMIT:-3000}"
mm() { python3 -I "$M" "$@" 2>/dev/null | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("result")))' 2>/dev/null || true; }
ms() { date +%s%3N; }
clear_dialogs() { local i k; for i in a b; do for k in e Escape e Escape; do [[ "$(mm "$i" mp_lab_where | jq -r .pause 2>/dev/null)" == 0 ]] && break; "$T" key "$i" "$k" >/dev/null 2>&1; sleep 1; done; done; }
# wait_for <inst> <jq-Ausdruck über mp_lab_info> <loc> <cx> <cy> <t0>: ms bis der Ausdruck wahr ist, sonst "timeout"
wait_for() {
  local i=$1 e=$2 l=$3 x=$4 y=$5 t0=$6 v
  while (($(ms) - t0 < LIMIT)); do v="$(mm "$i" mp_lab_info "$l" "$x" "$y")"; [[ "$(jq -r "$e" <<<"$v" 2>/dev/null)" == true ]] && { echo $(($(ms) - t0)); return; }; done
  echo timeout
}
RC=0
res() { if [[ "$2" =~ ^[0-9]+$ ]]; then echo "PASS $1 ${2} ms"; else echo "FAIL $1 $2"; RC=1; fi; }
for dir in "b a" "a b"; do
  set -- $dir; S=$1 R=$2
  clear_dialogs; mm a mp_lab_goto_name farm >/dev/null; mm b mp_lab_goto_name farm >/dev/null; sleep 4; clear_dialogs
  mm "$S" mp_lab_find_field 4 >/dev/null; sleep 2 # S steht am Feld (wie rh1.sh)
  mm a mp_lab_grid_check reset >/dev/null; mm b mp_lab_grid_check reset >/dev/null
  mm "$S" mp_lab_give basic_wood_chest_light 1 >/dev/null
  w="$(mm "$S" mp_lab_where)"; L="$(jq -r .loc <<<"$w")"; PX=$(($(jq -r .tx <<<"$w") / 2)); PY=$(($(jq -r .ty <<<"$w") / 2))
  # zwei freie Kacheln (16 px = 2x2 Zellen) im Umkreis: eine ungehackte (Boden 1) zum Hacken, eine leere für die Truhe
  H="" C=""
  for d in $(for r in 2 3 4; do for dx in $(seq -$r $r); do echo "${dx}_-$r ${dx}_$r"; done; done); do d="${d/_/ }" # Ringe um den Spieler
    set -- $d; v="$(mm "$S" mp_lab_info "$L" $(((PX + $1) * 2)) $(((PY + $2) * 2)))"
    [[ "$(jq -r '.object == "none"' <<<"$v")" == true ]] || continue
    [[ "$(jq -r .ground <<<"$v")" != 2 ]] && C="$C$d,"
  done
  IFS=, read -r -a CS <<<"$C"
  ((${#CS[@]} >= 4)) || { echo "FAIL $S zu wenig freie Kacheln um den Spieler (${#CS[@]})"; RC=1; continue; }
  # hacken: die nächste hackbare Kachel (mp_lab_find_hoe), Zeit ab dem Hieb
  h="$(mm "$S" mp_lab_find_hoe 6)"; HX="$(jq -r .dx <<<"$h" 2>/dev/null)"; HY="$(jq -r .dy <<<"$h" 2>/dev/null)"
  [[ "$HX" =~ ^-?[0-9]+$ && "$HY" =~ ^-?[0-9]+$ ]] || { echo "FAIL $S keine hackbare Kachel in 6 Kacheln"; RC=1; continue; }
  X=$(((PX + HX) * 2)); Y=$(((PY + HY) * 2))
  t0=$(ms); mm "$S" mp_lab_use_item hoe_worn "$HX" "$HY" >/dev/null
  v="$(wait_for "$R" '.ground == 2' "$L" "$X" "$Y" "$t0")"
  # ohne Wirkung auf der ändernden Seite (Ausdauer leer, Spiel pausiert) ist es kein Sync-Befund: SKIP mit Grund
  if [[ "$v" == timeout && "$(mm "$S" mp_lab_info "$L" "$X" "$Y" | jq -r '.ground == 2')" != true ]]; then echo "SKIP $S→$R hacken: Hieb ohne Wirkung bei $S (Ausdauer $(mm "$S" mp_lab_mine | jq -r .st))"; else res "$S→$R hacken" "$v"; fi
  sleep 1; t0=$(ms); mm "$S" mp_lab_use_item watering_can_worn "$HX" "$HY" >/dev/null
  v="$(wait_for "$R" '.watered == true' "$L" "$X" "$Y" "$t0")"
  if [[ "$v" == timeout && "$(mm "$S" mp_lab_info "$L" "$X" "$Y" | jq -r '.watered')" != true ]]; then echo "SKIP $S→$R gießen: ohne Wirkung bei $S"; else res "$S→$R gießen" "$v"; fi
  # Truhe setzen, füllen über das Menü, aufheben
  # Truhe: die erste Kachel, auf der das Spiel sie annimmt (die Truhenregel lehnt Wege und Türzonen ab), Zeit ab dem gelungenen Setzen
  sleep 1; v=""
  for d in "${CS[@]}"; do
    [[ "$d" == "$HX $HY" ]] && continue
    set -- $d; KX=$1 KY=$2; CX=$(((PX + KX) * 2)); CY=$(((PY + KY) * 2))
    t0=$(ms); mm "$S" mp_lab_use_item basic_wood_chest_light "$KX" "$KY" >/dev/null; sleep 0.3
    [[ "$(mm "$S" mp_lab_info "$L" "$CX" "$CY" | jq -r '.object | test("chest")')" == true ]] && { v=ok; break; }
  done
  [[ -n "$v" ]] || { echo "FAIL $S Truhe lässt sich hier nicht setzen (${C})"; RC=1; continue; }
  res "$S→$R Truhe setzen" "$(wait_for "$R" '.object | test("chest")' "$L" "$CX" "$CY" "$t0")"
  sleep 3; mm "$S" mp_lab_interact "$KX" "$KY" >/dev/null; sleep 1.5
  mm "$S" mp_lab_chest_set "$CX" "$CY" 0 turnip 3 >/dev/null; t0=$(ms); "$T" key "$S" Escape >/dev/null 2>&1
  v=timeout; while (($(ms) - t0 < LIMIT)); do [[ "$(mm "$R" mp_lab_chest_at "$L" "$CX" "$CY" | jq -r 'tostring | test("turnip")' 2>/dev/null)" == true ]] && { v=$(($(ms) - t0)); break; }; done
  res "$S→$R Truhe füllen (Menü zu)" "$v"
  sleep 1; clear_dialogs; mm "$S" mp_lab_chest_set "$CX" "$CY" 0 "" 0 >/dev/null; mm "$S" mp_lab_interact "$KX" "$KY" >/dev/null; sleep 1; "$T" key "$S" Escape >/dev/null 2>&1; sleep 2; clear_dialogs
  t0=$(ms); mm "$S" mp_lab_use_item pick_axe_worn "$KX" "$KY" >/dev/null
  res "$S→$R Truhe aufheben" "$(wait_for "$R" '.object | test("chest") | not' "$L" "$CX" "$CY" "$t0")"
  sleep 4
  for i in "$S" "$R"; do # beide Seiten: die empfangende wendet die Ereignisse an (Echo wäre ein Fund)
    u="$(mm "$i" mp_lab_grid_check now | jq -r '.unmarked // "busy"')"
    [[ "$u" == 0 ]] && echo "PASS $i grid_unmarked 0" || { echo "FAIL $i grid_unmarked $u ($(mm "$i" mp_lab_grid_check | jq -c .list))"; RC=1; }
  done
done
exit "$RC"
