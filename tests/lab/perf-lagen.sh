#!/usr/bin/env bash
# Perf-Lagen (S06, Plan "Messlatte"): fährt die Lagen nacheinander an und schreibt je Lage Tick-Mittel, 99. Perzentil, Tick-Maximum,
# Bild-Maximum und die drei teuersten Jobs (mp_lab_prof) plus Last, freien Speicher und Auslagerung des Hosts nach tests/lab/runs/<datum>-perf.md.
# Bricht mit Hinweis ab (Exit 3), wenn der Host auslagert oder mehr als zwei weitere Labore aktiv sind (Messfenster, Plan 4.4).
# Voraussetzung: Labor läuft (tools/lab-up.sh: a = Host, b = Joinerin, Debug-Agent an), MISTRIA_LAB gesetzt. Gemessen wird bei b (K3), a läuft mit.
# Aufruf:  tests/lab/perf-lagen.sh [--lagen hof,werkzeug,...] [--seconds N] [--out Datei] [--ignore-gate] [--selftest]
#   --seconds N     Dauer je Lage (Vorgabe 120; das Menü 30, wie im Plan). Kürzer als 60 s: Ergebnis "nicht vergleichbar".
#   --ignore-gate   Funktionstest: geht über den Abbruch hinweg, das Ergebnis steht als "NICHT VERGLEICHBAR" im Bericht.
#   --selftest      ohne Spiel: Abbruchregel und Zahlenteil (python3 -I tests/lab/test_perf_lagen.py), dazu eine Probe der Hostwerte.
# Exit: 0 gemessen und alle Lagen unter K3; 1 mindestens eine Lage rot (Mittel über 2 ms bei b); 2 Aufruf/Labor nicht bereit; 3 Abbruch (Messfenster).
# Lagen: hof stadt werkzeug menue laden szene wasser mine fest tageswechsel beitritt speichern. Art "näherung" und "offen" stehen im Bericht.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
T="$ROOT/tools/lab.sh"
M="$ROOT/tools/mmapi.py"
PL="$HERE/perf_lagen.py"
ALL=(hof stadt werkzeug menue laden szene wasser mine fest tageswechsel beitritt speichern)
SECS=120 OUT="" IGNORE=0 LAGEN=("${ALL[@]}") SELFTEST=0
MAX_SWAP_KB="${PERF_MAX_SWAP_KB:-0}"   # Auslagerung über null bricht ab
MAX_LABS="${PERF_MAX_OTHER_LABS:-2}"   # mehr als zwei weitere aktive Labore brechen ab

while (($#)); do
  case "$1" in
    --lagen) IFS=, read -r -a LAGEN <<<"${2:?Liste}"; shift 2 ;;
    --seconds) SECS="${2:?Zahl}"; shift 2 ;;
    --out) OUT="${2:?Datei}"; shift 2 ;;
    --ignore-gate) IGNORE=1; shift ;;
    --selftest) SELFTEST=1; shift ;;
    *) sed -n '2,13p' "$0"; exit 2 ;;
  esac
done

swap_used_kb() { awk '/^SwapTotal/{t=$2} /^SwapFree/{f=$2} END{print t-f}' /proc/meminfo; }
swapout_pages() { awk '/^pswpout /{print $2}' /proc/vmstat; }
mem_avail_gb() { awk '/^MemAvailable/{printf "%.1f", $2/1048576}' /proc/meminfo; }
# Weitere aktive Labore: Spielprozesse, deren Datenordner nicht in unserem Labor liegt, je Laborordner einmal.
other_labs() {
  local p x
  for p in $(pgrep -x FieldsOfMistria); do
    x="$(tr '\0' '\n' <"/proc/$p/environ" 2>/dev/null | sed -n 's/^XDG_DATA_HOME=//p')"
    [[ -n "$x" ]] && echo "${x%/*/data}"
  done | grep -vxF "${MISTRIA_LAB:-/nonexistent}" | sort -u | wc -l
}

if ((SELFTEST)); then
  python3 -I "$HERE/test_perf_lagen.py" || exit 1
  echo "Hostwerte: Auslagerung $(swap_used_kb) kB, weitere Labore $(other_labs), frei $(mem_avail_gb) GB, ausgelagerte Seiten $(swapout_pages)"
  python3 -I "$PL" gate "$(swap_used_kb)" "$(other_labs)" "$MAX_SWAP_KB" "$MAX_LABS" || true
  exit 0
fi

LAB="${MISTRIA_LAB:?MISTRIA_LAB setzen (Umgebung des Labors, wie für tools/lab.sh)}"
labn="${LAB##*lab}"; LABOR="Labor ${labn:-1}"
D="${PERF_DIR:-$(mktemp -d)}"; mkdir -p "$D"
OUT="${OUT:-$ROOT/tests/lab/runs/$(date +%F)-perf.md}"
COMPARABLE=1 WHY=""

# --- Messfenster -----------------------------------------------------------------------------------------------------------
gate_or_abort() {
  local why rc=0
  why="$(python3 -I "$PL" gate "$(swap_used_kb)" "$(other_labs)" "$MAX_SWAP_KB" "$MAX_LABS")" || rc=$?
  if ((rc == 0)); then return 0; fi
  if ((IGNORE)); then
    [[ "$WHY" == "Abbruch übergangen"* ]] || echo "HINWEIS: $why (übergangen)"
    COMPARABLE=0; WHY="Abbruch übergangen (--ignore-gate): $why"; return 0
  fi
  echo "ABBRUCH (Messfenster): $why" >&2
  echo "Hinweis: Das Messfenster in der Tafel (ANSAGEN.md) ansagen; für einen reinen Funktionstest --ignore-gate (Ergebnis dann \"nicht vergleichbar\")." >&2
  exit 3
}
gate_or_abort
if ((IGNORE)) && [[ -z "$WHY" ]]; then COMPARABLE=0; WHY="--ignore-gate gesetzt (Funktionstest)"; fi
if ((SECS < 60)); then
  COMPARABLE=0; WHY="${WHY:+$WHY; }Lagen von $SECS s sind zu kurz für eine Grundmessung (mindestens 60 s)"
fi

# --- Spiel ------------------------------------------------------------------------------------------------------------------
# mm <a|b> <fn> [args]: Ergebnis des Debug-Agenten als eine JSON-Zeile (leer bei Fehler).
mm() { python3 -I "$M" "$@" 2>/dev/null | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("result")))' 2>/dev/null || true; }
hold() { local d; d="$(cat "$LAB/$1/gs.display")"; DISPLAY="$d" xdotool keydown "$2"; sleep "$3"; DISPLAY="$d" xdotool keyup "$2"; }
now() { date +%s; }
# Uhren stehen lassen: eine lange Runde läuft sonst ins Tagesende um 2 Uhr (nur der Tageswechsel startet sie wieder).
clocks() { mm a mp_lab_clock_stop "$1" >/dev/null; mm b mp_lab_clock_stop "$1" >/dev/null; }
farm_both() { clocks true; mm a mp_lab_goto_name farm >/dev/null; mm b mp_lab_goto_name farm >/dev/null; sleep 5; }
# Dialog (e) oder Menü (Esc) schließen, solange das Spiel pausiert; e im freien Spiel würde die Haustür öffnen, darum nur bei pause != 0.
clear_dialogs() {
  local i k
  for i in a b; do
    for k in e Escape e Escape; do
      [[ "$(mm "$i" mp_lab_where | jq -r .pause)" == 0 ]] && break
      "$T" key "$i" "$k" >/dev/null 2>&1; sleep 1
    done
  done
}

ready_or_exit() {
  for i in a b; do
    # Joinerin: state "connected"; Host: state "listening" mit einem Teilnehmer (peers 1).
    [[ "$(jq -r '(.state == "connected") or (.peers >= 1)' "$LAB/$i/data/FieldsOfMistria/momi_mp/mp_status.json" 2>/dev/null)" == true ]] || { echo "Labor nicht bereit: $i nicht verbunden (tools/lab-up.sh)" >&2; exit 2; }
  done
  [[ "$(mm b mp_lab_prof on)" == '"on"' && "$(mm a mp_lab_prof on)" == '"on"' ]] || { echo "Labor nicht bereit: mp_lab_prof antwortet nicht (Debug-Agent aus?)" >&2; exit 2; }
}

# Jede Lage: setup_<n> (noch ohne Messung), act_<n> <Sekunden> (Messfenster), ende_<n> (zurück auf den Hof). KIND_<n>: exakt, näherung, offen.
KIND_hof=exakt KIND_stadt=exakt KIND_werkzeug=exakt KIND_menue=exakt KIND_laden=exakt KIND_szene=exakt
KIND_wasser=näherung KIND_mine=näherung KIND_fest=offen KIND_tageswechsel=exakt KIND_beitritt=exakt KIND_speichern=exakt
NOTE_wasser="Strand und Laufen am Wasser; Schwimmen und Angeln sind nicht gebaut"
NOTE_mine="Mine betreten, alle 6 s eine Fledermaus daneben, Laufen hin und her, unverwundbar; keine Schwerthiebe (kein sicherer Tastendruck bekannt), also Monster-KI ohne eigenen Angriff"
MINSECS_tageswechsel=90 # bis beide ohnmächtig sind und die Morgenkopie da ist (Annahme, im Lauf geprüft)
NOTE_fest="kein Festtag-Aufbau im Labor bekannt (Kalender setzen und Festraum laden); Fall offen, siehe Bericht"

setup_hof() { farm_both; }
act_hof() { sleep "$1"; }
ende_hof() { :; }

setup_stadt() { clocks false; mm a mp_lab_clock_jump 12 0 >/dev/null; sleep 2; farm_both; sleep 1; mm b mp_lab_goto_name town >/dev/null; sleep 5; }
act_stadt() { local end=$(($(now) + $1)); while (($(now) < end)); do for k in d s a w; do (($(now) < end)) && hold b "$k" 1.5; done; done; }
ende_stadt() { farm_both; }

# Dauer-Werkzeug: Hacke, Saat, Gießkanne im Wechsel auf 9 x 9 Feldern um die Joinerin (jeder Aufruf ändert den Zustand wie ein Schwung).
setup_werkzeug() { farm_both; mm b mp_lab_stand 200 76 >/dev/null; mm b mp_lab_give seed_turnip 400 >/dev/null; } # Zelle 200,76 = Kachel 100,38: Ackerland neben dem Haus (der Hofeingang ist Weg)
act_werkzeug() {
  local end=$(($(now) + $1)) dx dy
  while (($(now) < end)); do
    for dy in -4 -3 -2 -1 1 2 3 4; do for dx in -4 -3 -2 -1 1 2 3 4; do
      (($(now) < end)) || return 0
      for t in hoe_worn seed_turnip watering_can_worn; do mm b mp_lab_use_item "$t" "$dx" "$dy" >/dev/null; done
    done; done
  done
}
ende_werkzeug() { :; }

setup_menue() { farm_both; clear_dialogs; }
act_menue() { local s=$(($1 < 30 ? $1 : 30)); "$T" key b Escape >/dev/null 2>&1; sleep 2; echo "  Menü offen: pause=$(mm b mp_lab_where | jq -r .pause)" >&2; sleep "$((s > 2 ? s - 2 : 0))"; }
ende_menue() { "$T" key b Escape >/dev/null 2>&1; sleep 1; }

setup_laden() { farm_both; clear_dialogs; }
act_laden() { mm b mp_lab_shop hayden >/dev/null; sleep 2; echo "  Laden offen: pause=$(mm b mp_lab_where | jq -r .pause)" >&2; sleep "$(($1 > 2 ? $1 - 2 : 0))"; }
ende_laden() { "$T" key b Escape >/dev/null 2>&1; sleep 1; }

# Szene wie TESTS.md SW9: beide auf dem Hof, a löst "the_unusual_tree_pt_1" aus, beide spielen sie; am Ende überspringen (Esc, e).
setup_szene() { farm_both; clear_dialogs; mm a mp_lab_unsee the_unusual_tree_pt_1 >/dev/null; mm b mp_lab_unsee the_unusual_tree_pt_1 >/dev/null; }
act_szene() { mm a mp_lab_trigger the_unusual_tree_pt_1 >/dev/null; sleep "$1"; }
ende_szene() { "$T" key a Escape >/dev/null 2>&1; sleep 1; "$T" key a e >/dev/null 2>&1; sleep 8; clear_dialogs; farm_both; }

setup_wasser() { farm_both; clear_dialogs; mm b mp_lab_goto_name beach >/dev/null; sleep 5; }
act_wasser() { local end=$(($(now) + $1)); while (($(now) < end)); do for k in a s d w; do (($(now) < end)) && hold b "$k" 1.5; done; done; }
ende_wasser() { farm_both; }

setup_mine() { farm_both; clear_dialogs; mm b mp_lab_mine_enter >/dev/null; sleep 8; mm b mp_lab_god true >/dev/null; }
act_mine() {
  local end=$(($(now) + $1)) n=0
  while (($(now) < end)); do
    ((n % 6 == 0)) && mm b mp_lab_monster bat_blue >/dev/null
    hold b d 1; hold b a 1; n=$((n + 1))
  done
}
ende_mine() { mm b mp_lab_god false >/dev/null; farm_both; }

setup_fest() { :; }
act_fest() { :; }
ende_fest() { :; }

# Tageswechsel mit Morgenkopie: der Host springt auf 1:58, beide werden ohnmächtig, Tagesende-Bilder mit e, dann kommt die Weltkopie.
setup_tageswechsel() { farm_both; clear_dialogs; clocks false; }
act_tageswechsel() { local end=$(($(now) + $1)); mm a mp_lab_clock_jump 25 58 >/dev/null; while (($(now) < end)); do sleep 5; for i in a b; do "$T" key "$i" e >/dev/null 2>&1; done; done; }
ende_tageswechsel() { for _ in 1 2 3; do clear_dialogs; done; farm_both; }

# Beitritt: die Joinerin geht aus der Sitzung und tritt wieder bei (Weltkopie, Zustandsabgleich).
setup_beitritt() { farm_both; }
act_beitritt() { mm b mp_lab_role off >/dev/null; sleep 3; mm b mp_lab_role join >/dev/null; sleep "$(($1 > 3 ? $1 - 3 : 0))"; }
ende_beitritt() { :; }

# Speichern: alle 10 s ein Spielstand bei b und bei a (save_game läuft in einem Bild: Bild-Maximum und Tick-Maximum).
setup_speichern() { farm_both; }
act_speichern() { local end=$(($(now) + $1)); while (($(now) < end)); do mm b mp_lab_save_here >/dev/null; mm a mp_lab_save_here >/dev/null; sleep 10; done; }
ende_speichern() { :; }

run_lage() {
  local n="$1" kind note secs="$SECS" pre post kv="KIND_$1" nv="NOTE_$1" mv="MINSECS_$1"
  kind="${!kv:-?}"; note="${!nv:-}"; ((secs < ${!mv:-0})) && secs="${!mv}"
  if [[ "$kind" == offen ]]; then
    jq -n --arg n "$n" --arg note "$note" '{name:$n,status:"offen",kind:"offen",note:$note}' >"$D/$n.json"; echo "Lage $n: offen ($note)"; return 0
  fi
  gate_or_abort
  echo "Lage $n ($kind), $secs s"
  "setup_$n"
  if [[ "$(mm b mp_lab_prof on)" != '"on"' ]]; then jq -n --arg n "$n" --arg k "$kind" '{name:$n,status:"aufbau",kind:$k,note:"Debug-Agent antwortet nicht nach dem Aufbau"}' >"$D/$n.json"; return 0; fi
  mm a mp_lab_prof on >/dev/null
  pre="$(swapout_pages)"
  "act_$n" "$secs"
  mm b mp_lab_prof take >"$D/$n.b.json"; mm a mp_lab_prof take >"$D/$n.a.json"
  post="$(swapout_pages)"
  mm b mp_lab_where >"$D/$n.where"; "$T" shot b "$D/$n.png" >/dev/null 2>&1 # wo b am Ende war und wie es aussah: belegt, dass die Lage erreicht wurde
  "ende_$n"
  jq -n --arg n "$n" --arg k "$kind" --arg note "$note" --argjson s "$secs" --argjson w "$(cat "$D/$n.where" 2>/dev/null | jq -c . 2>/dev/null || echo null)" --argjson b "$(cat "$D/$n.b.json")" --argjson a "$(cat "$D/$n.a.json")" \
    --argjson load "$(cut -d' ' -f1 /proc/loadavg)" --argjson mem "$(mem_avail_gb)" --argjson sw "$(swap_used_kb)" --argjson so "$((post - pre))" \
    '{name:$n,status:"ok",kind:$k,note:$note,secs:$s,where:$w,insts:{a:$a,b:$b},host:{load1:$load,mem_avail_gb:$mem,swap_used_kb:$sw,swapout:$so}}' >"$D/$n.json" \
    || jq -n --arg n "$n" --arg k "$kind" '{name:$n,status:"aufbau",kind:$k,note:"Messwerte nicht lesbar"}' >"$D/$n.json"
}

ready_or_exit
clear_dialogs
for n in "${LAGEN[@]}"; do
  declare -F "setup_$n" >/dev/null || { echo "unbekannte Lage: $n" >&2; exit 2; }
  run_lage "$n"
done
clocks false # Uhren wieder laufen lassen, wie vorgefunden
jq -s '.' $(for n in "${LAGEN[@]}"; do echo "$D/$n.json"; done) >"$D/results.json"
python3 -I "$PL" report "$D/results.json" "$OUT" "$COMPARABLE" "${WHY:-}" "$LABOR"
rc=$?
echo "Bericht: $OUT (Rohdaten: $D)"
((COMPARABLE)) || echo "Ergebnis: NICHT VERGLEICHBAR ($WHY)"
exit "$rc"
