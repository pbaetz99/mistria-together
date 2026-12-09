#!/usr/bin/env bash
# RH1 (S24a, Plan "Raster und heißer Scan: Haken statt Abfrage"): jede Rasteränderung eines Spieltags, die der Vollscan (die Gegenprobe des Tages)
# findet, war vorher von einem Haken gemeldet. Zähler: Probe grid_unmarked (mp_lab_grid_check), muss 0 sein.
# Ablauf je Rolle (Vorgabe erst b = Joinerin, dann a = Host): Tageswechsel auf einen frischen Morgen, beide auf den Hof, die geprüfte Seite stellt sich ans Feld (mp_lab_find_field) und
# fährt über den Spieltag die Schreibwege des Spiels wie der Tastendruck (use_item, interact): Hacken, Säen, Gießen, Ernten, Schwert, Axt,
# Truhe setzen und mit der Spitzhacke wieder aufheben; morgens, mittags (Uhr 12:00) und abends (18:00, dort läuft die Gegenprobe des Tages von
# selbst); danach Tageswechsel (beide ohnmächtig um 2:00), Hof, Gegenprobe noch einmal. Ein Reifen der Pflanze vor dem Ernten ist ein
# Laborgriff ohne Haken (mp_lab_crop_ripe) und liegt deshalb direkt vor der Ernte, im Fenster ihres Hakens.
# --mute: die Haken heizen nicht (mp_lab_grid_check mute true), der Lauf muss rot sein (Gegenprobe findet die Änderungen).
# Voraussetzung: Labor läuft (tools/lab-up.sh, env.sh des Labors geladen), Mod mit S24a. Sommer: Saat SEED (Vorgabe seed_tomato).
# Exit 0 grün, 1 rot (Zähler > 0 oder Gegenprobe nicht gelaufen), 2 Aufbau (Aktion ohne Wirkung, Ort nicht erreicht).
# Verschiebt Zeit und Tag: Labor vorher sichern und danach zurückspielen.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/tools/lab.sh"
M="$ROOT/tools/mmapi.py"
MUTE=false ROLES=(b a) DAY=1
SEED="${SEED:-seed_tomato}"
while (($#)); do
  case "$1" in
    --mute) MUTE=true; shift ;;
    --roles) IFS=, read -r -a ROLES <<<"${2:?Liste}"; shift 2 ;;
    --no-day) DAY=0; shift ;; # ohne den zweiten Tageswechsel am Ende
    *) sed -n '2,12p' "$0"; exit 2 ;;
  esac
done

mm() { python3 -I "$M" "$@" 2>/dev/null | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("result")))' 2>/dev/null || true; }
now() { date +%s; }
at_wait() { local end=$(($(now) + ${3:-20})); while (($(now) < end)); do [[ "$(mm "$1" mp_lab_at "$2" | jq -r .at 2>/dev/null)" == true ]] && return 0; sleep 1; done; return 1; }
clear_dialogs() { local i k; for i in a b; do for k in e Escape e Escape; do [[ "$(mm "$i" mp_lab_where | jq -r .pause 2>/dev/null)" == 0 ]] && break; "$T" key "$i" "$k" >/dev/null 2>&1; sleep 1; done; done; }
farm_both() { mm a mp_lab_goto_name farm >/dev/null; mm b mp_lab_goto_name farm >/dev/null; at_wait a farm 20 && at_wait b farm 20 || AUFBAU="${AUFBAU:-Hof nicht erreicht}"; sleep 3; }
grid() { mm "$1" mp_lab_grid_check "${2:-state}" ${3:+"$3"}; }
cold_wait() { local end=$(($(now) + 20)) s; while (($(now) < end)); do s="$(grid "$1")"; [[ "$(jq -r '.hot or .closing' <<<"$s" 2>/dev/null)" == false ]] && return 0; sleep 1; done; return 1; }
use() { mm "$1" mp_lab_use_item "$2" "$3" "$4" >/dev/null; sleep "${5:-1.3}"; } # use <inst> <item> <dx> <dy> [pause]: like the key press (use_item, the tool FSM runs)
# Ziel <inst> <text>: Abstand (dx dy in 16-px-Kacheln) zum nächsten Objekt, dessen Name den Text enthält, leer ohne Treffer
near() {
  local o w; o="$(mm "$1" mp_lab_find_obj "$2" 6)"; w="$(mm "$1" mp_lab_where)"
  jq -rn --argjson o "$o" --argjson w "$w" 'if ($o|type) == "object" then "\((($o.cx/2)|floor) - (($w.tx/2)|floor)) \((($o.cy/2)|floor) - (($w.ty/2)|floor))" else "" end' 2>/dev/null
}
FIELD=("1 1" "2 1" "-1 1" "-2 1" "1 2" "-1 2")
block() { # block <inst> <label>: die Schreibwege einmal
  local i=$1 d t
  for d in "${FIELD[@]}"; do use "$i" hoe_worn $d; done
  for d in "${FIELD[@]}"; do use "$i" "$SEED" $d 0.8; done
  for d in "${FIELD[@]}"; do use "$i" watering_can_worn $d; done
  mm "$i" mp_lab_crop_ripe 1 1 >/dev/null; mm "$i" mp_lab_interact 1 1 >/dev/null; sleep 1 # Ernte (Reifen ist der Laborgriff direkt davor)
  t="$(near "$i" weed)"; [[ -n "$t" ]] && use "$i" sword_worn $t
  t="$(near "$i" branch)"; [[ -n "$t" ]] && use "$i" axe_worn $t 2
  t="$(near "$i" stone)"; [[ -n "$t" ]] && use "$i" pick_axe_worn $t 2
  use "$i" basic_wood_chest_light 0 -2 1.5; use "$i" pick_axe_worn 0 -2 2 # Truhe setzen und wieder aufheben
  LOG+=("$2: Pflanzen in der Nähe $(mm "$i" mp_lab_crops_near 4), Truhe $(mm "$i" mp_lab_count basic_wood_chest_light)")
}

next_day() { # beide ohnmächtig um 2:00, neuer Morgen, zurück auf den Hof
  local _ k
  mm a mp_lab_clock_jump 25 58 >/dev/null
  for _ in $(seq 30); do sleep 4; for k in a b; do "$T" key "$k" e >/dev/null 2>&1; done; [[ "$(mm "$1" mp_lab_where | jq -r .clock 2>/dev/null)" =~ ^([5-9]|1[01]):[0-9]+am$ ]] && break; done
  sleep 6; for _ in 1 2 3; do clear_dialogs; done; farm_both; clear_dialogs
}

RC=0
for i in "${ROLES[@]}"; do
  AUFBAU="" LOG=()
  clear_dialogs; next_day "$i" # ein frischer Morgen: die Gegenprobe des Tages ist noch offen
  mm "$i" mp_lab_give "$SEED" 30 >/dev/null; mm "$i" mp_lab_give basic_wood_chest_light 2 >/dev/null; mm "$i" mp_lab_give pick_axe_worn 1 >/dev/null
  f="$(mm "$i" mp_lab_find_field 4)"; sleep 2
  grid "$i" reset >/dev/null; grid "$i" mute "$MUTE" >/dev/null
  c0="$(mm "$i" mp_lab_crops_near 4)"
  block "$i" morgen
  mm a mp_lab_clock_jump 12 0 >/dev/null; sleep 4; clear_dialogs
  block "$i" mittag
  cold_wait "$i" || AUFBAU="${AUFBAU:-Raster wird nicht kalt}"
  mm a mp_lab_clock_jump 18 5 >/dev/null; sleep 8; clear_dialogs; cold_wait "$i"
  s18="$(grid "$i")"
  block "$i" abend
  cold_wait "$i"; grid "$i" now >/dev/null
  if ((DAY)); then next_day "$i"; cold_wait "$i"; grid "$i" now >/dev/null; fi
  s="$(grid "$i")"; grid "$i" mute false >/dev/null
  n="$(jq -r .unmarked <<<"$s")"; ch="$(jq -r .checks <<<"$s")"; day18="$(jq -r '.checks' <<<"$s18")"
  echo "RH1 $i (mute=$MUTE): unmarked=$n checks=$ch (davon von selbst um 18 Uhr: $day18) Pflanzen vorher=$c0 field=$f"
  printf '  %s\n' "${LOG[@]}"
  echo "  marks=$(jq -c .marks <<<"$s") list=$(jq -c .list <<<"$s")"
  if [[ -n "$AUFBAU" ]]; then echo "RH1 $i AUFBAU: $AUFBAU"; RC=2; continue; fi
  if [[ "$n" == 0 && "$ch" -ge 2 && "$day18" -ge 1 ]]; then echo "RH1 $i PASS"; else echo "RH1 $i FAIL"; ((RC == 0)) && RC=1; fi
done
exit "$RC"
