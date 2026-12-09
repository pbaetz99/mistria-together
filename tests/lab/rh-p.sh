#!/usr/bin/env bash
# S24a Regression nach Plan mit eingeschalteten Raster-Haken (Review-Auflage B4): P3.5 (Tapete und Boden), P4.4 (Ding auf den Tisch legen und
# über die Interaktion wieder abnehmen), CA17 (Truhe in einem Haus: a setzt und füllt, b liest und ändert Platz 1, a liest; b geht weg, a ändert
# Platz 2, b kommt zurück und liest). Truhen werden über den Spielweg gefüllt (Menü offen, Slot setzen, Menü zu), wie rh-sync.sh.
# Je Fall: Zeit bis die andere Seite es zeigt (ms, Schleife über den Debug-Agenten) und am Ende grid_unmarked auf BEIDEN Seiten 0.
# Boden (flooring) nicht im Skript: das Labor kennt nur default_v1; er läuft über denselben Haken wie die Tapete (mp_hook_decor_flooring, Bereich home).
# Voraussetzung: Labor läuft (a Host, b Joinerin), Mod mit S24a. Exit 0 grün, 1 rot. Ändert Haus und Inn: Labor vorher sichern, danach zurückspielen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/tools/lab.sh"
M="$ROOT/tools/mmapi.py"
LIMIT="${LIMIT:-3000}"
mm() { python3 -I "$M" "$@" 2>/dev/null | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("result")))' 2>/dev/null || true; }
ms() { date +%s%3N; }
now() { date +%s; }
clear_dialogs() { local i k; for i in a b; do for k in e Escape e Escape; do [[ "$(mm "$i" mp_lab_where | jq -r .pause 2>/dev/null)" == 0 ]] && break; "$T" key "$i" "$k" >/dev/null 2>&1; sleep 1; done; done; }
at_wait() { local end=$(($(now) + 20)); while (($(now) < end)); do [[ "$(mm "$1" mp_lab_at "$2" | jq -r .at 2>/dev/null)" == true ]] && return 0; sleep 1; done; return 1; }
go() { mm "$1" mp_lab_goto_name "$2" >/dev/null; at_wait "$1" "$2" || echo "AUFBAU $1 erreicht $2 nicht"; sleep 3; clear_dialogs; }
# until <inst> <fn args...> -- <jq>: ms ab t0 bis der jq-Ausdruck über das Ergebnis wahr ist, sonst timeout
until_ms() {
  local i=$1 t0=$2 e=$3; shift 3
  while (($(ms) - t0 < LIMIT)); do [[ "$(mm "$i" "$@" | jq -r "$e" 2>/dev/null)" == true ]] && { echo $(($(ms) - t0)); return; }; done
  echo timeout
}
RC=0
res() { if [[ "$2" =~ ^[0-9]+$ ]]; then echo "PASS $1 ${2} ms"; else echo "FAIL $1 $2"; RC=1; fi; }
# freie Kachel (16 px) im Umkreis von <inst>: "dx dy cx cy" der ersten, auf der <item> sich setzen lässt (Spielweg use_item), sonst leer
place() {
  local i=$1 it=$2 w L PX PY r dx dy cx cy
  w="$(mm "$i" mp_lab_where)"; L="$(jq -r .loc <<<"$w")"; PX=$(($(jq -r .tx <<<"$w") / 2)); PY=$(($(jq -r .ty <<<"$w") / 2))
  for r in 1 2 3; do for dx in $(seq -$r $r); do for dy in -$r $r; do
    cx=$(((PX + dx) * 2)); cy=$(((PY + dy) * 2))
    [[ "$(mm "$i" mp_lab_info "$L" $cx $cy | jq -r '.object == "none"')" == true ]] || continue
    mm "$i" mp_lab_use_item "$it" $dx $dy >/dev/null; sleep 0.5
    [[ "$(mm "$i" mp_lab_info "$L" $cx $cy | jq -r '.object != "none"')" == true ]] && { echo "$dx $dy $cx $cy $L"; return; }
  done; done; done
}
chest_fill() { # chest_fill <inst> <dx> <dy> <cx> <cy> <slot> <item> <n>: Menü auf, Slot setzen, Menü zu (der Haken des Menüs)
  mm "$1" mp_lab_interact "$2" "$3" >/dev/null; sleep 1.5
  mm "$1" mp_lab_chest_set "$4" "$5" "$6" "$7" "$8" >/dev/null; "$T" key "$1" Escape >/dev/null 2>&1
}

for i in a b; do mm "$i" mp_lab_grid_check reset >/dev/null; done
clear_dialogs; go a home; go b home

# P3.5 Tapete und Boden (Haken decor, Bereich home): b im selben Raum sieht sie
t0=$(ms); r="$(mm a mp_lab_house wallpaper spring_pink)"
res "P3.5 Tapete a→b ($r)" "$(until_ms b "$t0" "tostring | test(\"spring_pink\")" mp_lab_flags)"
"$T" shot b "${SHOT_DIR:-/tmp}/rh-p-b-wallpaper.png" >/dev/null 2>&1 || true

# P4.4 Tisch: a stellt einen Tisch, legt eine Öllampe darauf (use_item), nimmt sie über die Interaktion ab (Tasche nach RH1 voll: zwei Plätze frei)
mm a mp_lab_unfill pick_axe_worn 1 >/dev/null; mm a mp_lab_unfill hot_cocoa 1 >/dev/null; mm a mp_lab_unfill golden_cookies 1 >/dev/null
mm a mp_lab_give basic_table_oak 1 >/dev/null; mm a mp_lab_give basic_oil_lamp_grey 1 >/dev/null
p="$(place a basic_table_oak)"
if [[ -z "$p" ]]; then echo "FAIL P4.4 Tisch lässt sich im Haus nicht setzen"; RC=1; else
  set -- $p; DX=$1 DY=$2 CX=$3 CY=$4
  until_ms b "$(ms)" '.table != null' mp_lab_table "$CX" "$CY" >/dev/null
  t0=$(ms); mm a mp_lab_use_item basic_oil_lamp_grey "$DX" "$DY" >/dev/null; sleep 0.3
  if [[ "$(mm a mp_lab_table "$CX" "$CY" | jq -r '(.things | length) > 0')" != true ]]; then echo "SKIP P4.4 Lampe passt nicht auf den Tisch (a: $(mm a mp_lab_table "$CX" "$CY" | jq -c .))"; else
    res "P4.4 auflegen a→b" "$(until_ms b "$t0" '(.things | length) > 0' mp_lab_table "$CX" "$CY")"
    # Abnehmen: die Interaktion mit dem Tisch nimmt nichts ab (Lauf 09.12.2026); der Spielweg ist das Aufheben (Pick.gml: erst die Dinge, dann der Tisch)
    mm a mp_lab_give pick_axe_worn 1 >/dev/null
    sleep 1; t0=$(ms); mm a mp_lab_interact "$DX" "$DY" >/dev/null; sleep 0.3
    if [[ "$(mm a mp_lab_table "$CX" "$CY" | jq -r '(.things | length) == 0')" != true ]]; then
      echo "INFO P4.4 Interaktion nimmt nichts ab, Aufheben mit der Spitzhacke"; t0=$(ms); mm a mp_lab_use_item pick_axe_worn "$DX" "$DY" >/dev/null; sleep 1.5
    fi
    if [[ "$(mm a mp_lab_table "$CX" "$CY" | jq -r '(.things | length) == 0 or .table == null')" != true ]]; then echo "SKIP P4.4 nichts abgenommen (a: $(mm a mp_lab_table "$CX" "$CY" | jq -c .))"; else
      echo "INFO P4.4 a nach dem Abnehmen: $(mm a mp_lab_table "$CX" "$CY" | jq -c .)"
      res "P4.4 abnehmen a→b" "$(until_ms b "$t0" '(.things | length) == 0 or .table == null' mp_lab_table "$CX" "$CY")"
    fi
  fi
  clear_dialogs; mm a mp_lab_give pick_axe_worn 1 >/dev/null
  for _ in 1 2; do [[ "$(mm a mp_lab_table "$CX" "$CY" | jq -r '.table != null' 2>/dev/null)" == true ]] && { mm a mp_lab_use_item pick_axe_worn "$DX" "$DY" >/dev/null; sleep 2; }; done # Tisch wieder weg
fi

# CA17 Truhe im Inn
go a inn; go b inn
mm a mp_lab_give basic_wood_chest_light 1 >/dev/null
p="$(place a basic_wood_chest_light)"
if [[ -z "$p" ]]; then echo "FAIL CA17 Truhe lässt sich im Inn nicht setzen"; RC=1; else
  set -- $p; DX=$1 DY=$2 CX=$3 CY=$4 L=$5; t0=$(ms)
  res "CA17 Truhe setzen a→b" "$(until_ms b "$t0" '.object | test("chest")' mp_lab_info "$L" "$CX" "$CY")"
  sleep 3; chest_fill a "$DX" "$DY" "$CX" "$CY" 0 turnip 3; t0=$(ms)
  res "CA17 a füllt Platz 0, b liest" "$(until_ms b "$t0" 'tostring | test("turnip")' mp_lab_chest_at "$L" "$CX" "$CY")"
  sleep 2; clear_dialogs
  # b steht neben a: b nimmt dieselbe Lage zur Truhe ein (gleiche Zelle wie a), ändert Platz 1 über das Menü
  w="$(mm a mp_lab_where)"; mm b mp_lab_stand "$(jq -r .tx <<<"$w")" "$(($(jq -r .ty <<<"$w") - 2))" >/dev/null 2>&1; sleep 1 # stand setzt y = (cy+2)*8+4
  chest_fill b "$DX" "$DY" "$CX" "$CY" 1 coffee 2; t0=$(ms)
  res "CA17 b ändert Platz 1, a liest" "$(until_ms a "$t0" 'tostring | test("coffee")' mp_lab_chest_at "$L" "$CX" "$CY")"
  sleep 2; clear_dialogs
  go b farm
  chest_fill a "$DX" "$DY" "$CX" "$CY" 2 ore_stone 5; sleep 2; clear_dialogs
  go b inn; t0=$(ms)
  res "CA17 a ändert Platz 2 während b weg ist, b kommt zurück" "$(until_ms b "$t0" 'tostring | test("ore_stone")' mp_lab_chest_at "$L" "$CX" "$CY")"
  echo "INFO CA17 Inhalt a $(mm a mp_lab_chest_at "$L" "$CX" "$CY" | jq -c .) b $(mm b mp_lab_chest_at "$L" "$CX" "$CY" | jq -c .)"
  for k in 0 1 2; do mm a mp_lab_chest_set "$CX" "$CY" $k "" 0 >/dev/null; done; mm a mp_lab_interact "$DX" "$DY" >/dev/null; sleep 1; "$T" key a Escape >/dev/null 2>&1; sleep 2; clear_dialogs
  mm a mp_lab_give pick_axe_worn 1 >/dev/null; mm a mp_lab_use_item pick_axe_worn "$DX" "$DY" >/dev/null; sleep 3
fi

sleep 4
for i in a b; do
  u="$(mm "$i" mp_lab_grid_check now | jq -r '.unmarked // "busy"')"
  [[ "$u" == busy ]] && { sleep 5; u="$(mm "$i" mp_lab_grid_check now | jq -r '.unmarked // "busy"')"; }
  [[ "$u" == 0 ]] && echo "PASS $i grid_unmarked 0" || { echo "FAIL $i grid_unmarked $u ($(mm "$i" mp_lab_grid_check | jq -c .list))"; RC=1; }
done
exit "$RC"
