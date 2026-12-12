#!/usr/bin/env bash
# Perf-Lagen (S06, Plan "Messlatte"): fährt die Lagen nacheinander an und schreibt je Lage Tick-Mittel, 99. Perzentil, Tick-Maximum,
# Bild-Maximum und die drei teuersten Jobs (mp_lab_prof) plus Last, freien Speicher und Auslagerung des Hosts nach tests/lab/runs/<datum>-perf.md.
# Bricht mit Hinweis ab (Exit 3), wenn der Host auslagert oder mehr als zwei weitere Labore aktiv sind (Messfenster, Plan 4.4).
# Jede Lage prüft ihren Aufbau gegen Sollwerte (Ort, Pause, Uhr, wirksame Aktionen). Eine Lage, die nicht dort war, wo sie sein soll, ist KEIN Messwert:
# sie steht als Befund im Bericht und macht den Lauf "UNGÜLTIG" (Exit 4), nie grün.
# Voraussetzung: Labor läuft (tools/lab-up.sh: a = Host, b = Joinerin, Debug-Agent an), MISTRIA_LAB gesetzt. Gemessen wird bei b (K3), a läuft mit.
# Das Skript baut den Mod nicht: vorher tools/deploy.sh; der Bericht nennt Commit, Mod-Version, Relay und ob der Mod im Labor dem Baum gleicht.
# Lagen legen Spielstände im Labor an (speichern) und verschieben Zeit und Tag (tageswechsel): Labor vorher sichern und danach zurückspielen.
# Aufruf:  tests/lab/perf-lagen.sh [--lagen hof,werkzeug,...] [--seconds N] [--out Datei] [--ignore-gate] [--selftest]
#   --seconds N     Dauer je Lage (Vorgabe 120; das Menü 30, wie im Plan). Kürzer als 60 s: Ergebnis "nicht vergleichbar".
#   --ignore-gate   Funktionstest: geht über den Abbruch hinweg, das Ergebnis steht als "NICHT VERGLEICHBAR" im Bericht.
#   --selftest      ohne Spiel: Abbruchregel und Zahlenteil (python3 -I tests/lab/test_perf_lagen.py), dazu eine Probe der Hostwerte.
# Umgebung: PERF_MAX_SWAP_KB (Vorgabe 0) und PERF_MAX_OTHER_LABS (Vorgabe 2) dürfen nur SENKEN; höhere Werte gelten wie --ignore-gate.
# Exit: 0 gemessen, alle Lagen unter K3; 1 mindestens eine Lage rot (Mittel über 2 ms bei b); 2 Aufruf/Labor nicht bereit; 3 Abbruch (Messfenster);
#       4 ungültig: eine Lage hat nicht gemessen, was sie sagt (Aufbau, Ort, Pause, Aktionen, keine Daten).
# Lagen: hof stadt werkzeug menue laden szene wasser mine fest tageswechsel beitritt speichern. Art "näherung" und "offen" stehen im Bericht.
# Regeln: nie `lab.sh cmd` in Skripten (Konsole bleibt offen); nie `mp_lab_clock_stop true <sek>` (harte Uhr).
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
T="$ROOT/tools/lab.sh"
M="$ROOT/tools/mmapi.py"
PL="$HERE/perf_lagen.py"
ALL=(hof stadt werkzeug menue laden szene wasser mine fest tageswechsel beitritt speichern)
SECS=120 OUT="" OUT_GIVEN=0 IGNORE=0 LAGEN=("${ALL[@]}") SELFTEST=0
MAX_SWAP_KB="${PERF_MAX_SWAP_KB:-0}"   # Auslagerung über null bricht ab
MAX_LABS="${PERF_MAX_OTHER_LABS:-2}"   # mehr als zwei weitere aktive Labore brechen ab
SEED="${PERF_SEED:-seed_turnip}"       # Saat der Lage werkzeug, passend zur Jahreszeit des Labors (Rüben nur im Frühling; Sommer: seed_tomato)

while (($#)); do
  case "$1" in
    --lagen) IFS=, read -r -a LAGEN <<<"${2:?Liste}"; shift 2 ;;
    --seconds) SECS="${2:?Zahl}"; shift 2 ;;
    --out) OUT="${2:?Datei}"; OUT_GIVEN=1; shift 2 ;;
    --ignore-gate) IGNORE=1; shift ;;
    --selftest) SELFTEST=1; shift ;;
    *) sed -n '2,22p' "$0"; exit 2 ;;
  esac
done
[[ "$SECS" =~ ^[0-9]+$ ]] && ((SECS > 0)) || { echo "--seconds braucht eine ganze Zahl über 0" >&2; exit 2; }
[[ "$MAX_SWAP_KB" =~ ^[0-9]+$ && "$MAX_LABS" =~ ^[0-9]+$ ]] || { echo "PERF_MAX_SWAP_KB und PERF_MAX_OTHER_LABS brauchen ganze Zahlen" >&2; exit 2; }

swap_used_kb() { awk '/^SwapTotal/{t=$2} /^SwapFree/{f=$2} END{print t-f}' /proc/meminfo; }
swapout_pages() { awk '/^pswpout /{print $2}' /proc/vmstat; }
mem_avail_gb() { awk '/^MemAvailable/{printf "%.1f", $2/1048576}' /proc/meminfo; }
# Weitere aktive Labore: je ein Laborordner (Linux-Spiel über XDG_DATA_HOME; Wine/Proton über WINEPREFIX oder STEAM_COMPAT_DATA_PATH, sonst je Prozess),
# dazu die Windows-VM (qemu), ein Fuzz- oder TSan-Lauf der Netzteil-Tests. Die eigenen Spiele (unter $MISTRIA_LAB) zählen nicht.
other_labs() {
  local p env x n=0
  n=$({
    for p in $(pgrep -x FieldsOfMistria; pgrep -f 'FieldsOfMistria\.exe'); do
      env="$(tr '\0' '\n' <"/proc/$p/environ" 2>/dev/null)"
      x="$(sed -n 's/^XDG_DATA_HOME=//p' <<<"$env" | head -n 1)"
      if [[ -n "$x" ]]; then echo "${x%/*/data}"; continue; fi
      x="$(sed -n -e 's/^WINEPREFIX=//p' -e 's/^STEAM_COMPAT_DATA_PATH=//p' <<<"$env" | head -n 1)"
      echo "${x:-pid$p}"
    done
  } | sort -u | grep -vE "^${MISTRIA_LAB:-/nonexistent}(/|$)" | wc -l)
  pgrep -f '^qemu-system' >/dev/null && n=$((n + 1))
  pgrep -f 'build/(tsan|fuzz)/' >/dev/null && n=$((n + 1))
  echo "$n"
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
if ((!OUT_GIVEN)); then # ein zweiter Lauf am selben Tag überschreibt den ersten nicht
  OUT="$ROOT/tests/lab/runs/$(date +%F)-perf.md"; n=2
  while [[ -e "$OUT" ]]; do OUT="$ROOT/tests/lab/runs/$(date +%F)-perf-$n.md"; n=$((n + 1)); done
fi
mkdir -p "$(dirname "$OUT")"
COMPARABLE=1 WHY=""
why_add() { WHY="${WHY:+$WHY; }$1"; COMPARABLE=0; }

# --- Messfenster -----------------------------------------------------------------------------------------------------------
python3 -I "$PL" raised "$MAX_SWAP_KB" "$MAX_LABS" || why_add "Schwellen angehoben (PERF_MAX_SWAP_KB=$MAX_SWAP_KB, PERF_MAX_OTHER_LABS=$MAX_LABS): kein Messfenster nach Plan 4.4"
gate_or_abort() {
  local why rc=0
  why="$(python3 -I "$PL" gate "$(swap_used_kb)" "$(other_labs)" "$MAX_SWAP_KB" "$MAX_LABS")" || rc=$?
  if ((rc == 0)); then return 0; fi
  if ((IGNORE)); then
    if [[ "$WHY" != *"Abbruch übergangen"* ]]; then echo "HINWEIS: $why (übergangen)"; why_add "Abbruch übergangen (--ignore-gate): $why"; fi
    return 0
  fi
  echo "ABBRUCH (Messfenster): $why" >&2
  echo "Hinweis: Das Messfenster in der Tafel (ANSAGEN.md) ansagen; für einen reinen Funktionstest --ignore-gate (Ergebnis dann \"nicht vergleichbar\")." >&2
  exit 3
}
gate_or_abort
if ((IGNORE)) && [[ "$WHY" != *"Abbruch übergangen"* ]]; then why_add "--ignore-gate gesetzt (Funktionstest)"; fi
if ((SECS < 60)); then why_add "Lagen von $SECS s sind zu kurz für eine Grundmessung (mindestens 60 s)"; fi

# --- Spiel ------------------------------------------------------------------------------------------------------------------
# mm <a|b> <fn> [args]: Ergebnis des Debug-Agenten als eine JSON-Zeile (leer bei Fehler).
mm() { python3 -I "$M" "$@" 2>/dev/null | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("result")))' 2>/dev/null || true; }
hold() { local d; d="$(cat "$LAB/$1/gs.display")"; DISPLAY="$d" xdotool keydown "$2"; sleep "$3"; DISPLAY="$d" xdotool keyup "$2"; }
now() { date +%s; }
# Uhren stehen lassen: eine lange Runde läuft sonst ins Tagesende um 2 Uhr (nur der Tageswechsel startet sie wieder).
clocks() { mm a mp_lab_clock_stop "$1" >/dev/null; mm b mp_lab_clock_stop "$1" >/dev/null; }
farm_both() { clocks true; mm a mp_lab_goto_name farm >/dev/null; mm b mp_lab_goto_name farm >/dev/null; at_wait a farm 20; at_wait b farm 20; sleep 3; }
# Ort erreicht? Der Raumwechsel braucht einen Moment nach mp_lab_goto_name.
at_wait() { local end=$(($(now) + ${3:-20})); while (($(now) < end)); do [[ "$(mm "$1" mp_lab_at "$2" | jq -r .at 2>/dev/null)" == true ]] && return 0; sleep 1; done; return 1; }
# Aufbau-Befund: die erste Abweichung gewinnt, die Lage wird nicht gemessen und steht als "aufbau" im Bericht.
AUFBAU="" ACT_OK=0 ACT_FAIL=0 UT0=""
need_at() { at_wait "$1" "$2" 20 || AUFBAU="${AUFBAU:-Ort $2 nicht erreicht (loc $(mm "$1" mp_lab_at "$2" | jq -r .loc 2>/dev/null))}"; }
need() { [[ "$1" == true ]] || AUFBAU="${AUFBAU:-$2}"; } # need <wahr|falsch> <Befund>
clock_hour() { # Stunde (0-23) der Spieluhr bei <inst>, leer wenn nicht lesbar; where.clock sieht aus wie 11:40am
  local c; c="$(mm "$1" mp_lab_where | jq -r .clock 2>/dev/null)"
  [[ "$c" =~ ^([0-9]+):([0-9]+)(am|pm)$ ]] || return 0
  local h=$((10#${BASH_REMATCH[1]} % 12)); [[ "${BASH_REMATCH[3]}" == pm ]] && h=$((h + 12)); echo "$h"
}
# Dialog (e) oder Menü (Esc) schließen, solange das Spiel pausiert; e im freien Spiel würde die Haustür öffnen, darum nur bei pause != 0.
clear_dialogs() {
  local i k
  for i in a b; do
    for k in e Escape e Escape; do
      [[ "$(mm "$i" mp_lab_where | jq -r .pause 2>/dev/null)" == 0 ]] && break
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
# Was die Lagen verstellen, kommt zurück, auch bei Abbruch (Strg-C, Fehler): Messung aus, Unverwundbarkeit aus, Uhren laufen.
cleanup() { mm b mp_lab_god false >/dev/null; mm a mp_lab_prof off >/dev/null; mm b mp_lab_prof off >/dev/null; clocks false; }

# Jede Lage: setup_<n> (noch ohne Messung; setzt AUFBAU bei Abweichung), act_<n> <Sekunden> (Messfenster; zählt ACT_OK/ACT_FAIL), optional post_<n> (nach der Messung,
# darf mp_lab_session lesen), ende_<n> (zurück auf den Hof). KIND_<n>: exakt, näherung, offen. Sollwerte: PLACE_<n> (Ort am Ende, leer = egal),
# PAUSE_<n> (zero: Spiel läuft, open: Menü oder Dialog offen, any), MINOK_<n> (mindestens so viele wirksame Aktionen).
KIND_hof=exakt KIND_stadt=exakt KIND_werkzeug=exakt KIND_menue=exakt KIND_laden=exakt KIND_szene=exakt
KIND_wasser=näherung KIND_mine=näherung KIND_fest=offen KIND_tageswechsel=exakt KIND_beitritt=exakt KIND_speichern=exakt
PLACE_hof=farm PLACE_stadt=town PLACE_werkzeug=farm PLACE_menue=farm PLACE_laden=farm PLACE_wasser=beach PLACE_mine=dungeon PLACE_beitritt=farm PLACE_speichern=farm
PAUSE_hof=zero PAUSE_stadt=zero PAUSE_werkzeug=zero PAUSE_menue=open PAUSE_laden=open PAUSE_szene=any PAUSE_wasser=zero PAUSE_mine=zero PAUSE_tageswechsel=any PAUSE_beitritt=zero PAUSE_speichern=zero
MINOK_mine=1 MINOK_szene=1 MINOK_tageswechsel=1 MINOK_beitritt=1 MINOK_speichern=1
NOTE_wasser="Strand und Laufen am Wasser; Schwimmen und Angeln sind nicht gebaut"
NOTE_mine="Mine betreten, alle 6 s eine Fledermaus daneben, Laufen hin und her, unverwundbar; Schwerthiebe fehlen noch (mp_lab_hit slash gibt es, die Zielwahl nicht)"
NOTE_werkzeug="Feld um die Joinerin (Standort mit den meisten hackbaren Kacheln, mp_lab_find_field); Vorlauf hackt und sät es voll (mindestens 20 Pflanzen, sonst Aufbau-Befund), danach je Pflanze Gießen, Reifen, Ernten, neu Säen im Kreis, damit jeder Durchgang den Zustand wieder ändert; gezählt werden die Ernten; Rübensaat: nur im Frühling"
MINSECS_tageswechsel=90 # bis beide ohnmächtig sind und die Morgenkopie da ist (Annahme, im Lauf geprüft)
NOTE_fest="kein Festtag-Aufbau im Labor bekannt (Kalender setzen und Festraum laden); Fall offen, siehe Bericht"

setup_hof() { farm_both; }
act_hof() { sleep "$1"; }
ende_hof() { :; }

# Stadt: Mittagszeit (Uhr 11 bis 14 Uhr), Dorfbewohner-Sync an (Regel npc bei beiden), b mitten in der Stadt; sie geht nur ein kleines Rechteck ab, weil der
# Südrand zum Hof zurückführt (wo b hinfiel, als sie von der Ankunft aus nach Süden lief) und im Nordosten ein Szenenauslöser liegt ("Play this scene alone?").
setup_stadt() {
  clocks false; mm a mp_lab_clock_jump 12 0 >/dev/null; sleep 2; farm_both
  local h; h="$(clock_hour b)"; need "$([[ -n "$h" ]] && ((h >= 11 && h < 15)) && echo true || echo false)" "Uhr nicht zur Mittagszeit (Stunde ${h:-?}; die Uhr geht nur vorwärts)"
  need "$(mm a mp_lab_ver | jq -r '.npc == true' 2>/dev/null)" "Dorfbewohner-Sync bei a aus (Regel npc)"
  need "$(mm b mp_lab_ver | jq -r '.npc == true' 2>/dev/null)" "Dorfbewohner-Sync bei b aus (Regel npc)"
  mm b mp_lab_goto_name town >/dev/null; need_at b town; sleep 3
  mm b mp_lab_stand 122 300 >/dev/null; sleep 2
  clocks true
}
act_stadt() { local end=$(($(now) + $1)) k; while (($(now) < end)); do for k in d a w s; do (($(now) < end)) && hold b "$k" 1.5; done; done; }
ende_stadt() { clear_dialogs; farm_both; }

# Dauer-Werkzeug auf vollem Feld: b steht, wo am meisten Kacheln hackbar sind; jeder Aufruf von mp_lab_tool_cycle ändert den Zustand wie ein Schwung.
setup_werkzeug() {
  farm_both
  need "$([[ "$(mm b mp_lab_count hoe_worn)" -ge 1 && "$(mm b mp_lab_count watering_can_worn)" -ge 1 ]] && echo true || echo false)" "Hacke oder Gießkanne nicht im Beutel"
  need "$([[ "$(mm b mp_lab_give "$SEED" 400)" -ge 1 ]] && echo true || echo false)" "Saat nicht im Beutel"
  local f n; f="$(mm b mp_lab_find_field 4)"; n="$(jq -r '.n // 0' <<<"$f" 2>/dev/null)"
  [[ "$n" =~ ^[0-9]+$ ]] && ((n >= 30)) || AUFBAU="${AUFBAU:-kein Feld gefunden (hackbare Kacheln im 9x9-Feld: ${n:-?})}"
  local dx dy c pass
  # Vorlauf (ungemessen): ein Aufruf hackt, der nächste sät. Dicht hintereinander (unter 0,5 s) säen nur 3 von 8 Aufrufen, darum Pause je Kachel.
  for pass in 1 2; do # zwei Läufe: Hacken, dann Säen (das dritte Argument 1 lässt Pflanzen stehen)
    for dy in -4 -3 -2 -1 1 2 3 4; do for dx in -4 -3 -2 -1 1 2 3 4; do mm b mp_lab_tool_cycle "$dx" "$dy" 1 "$SEED" >/dev/null; sleep 0.4; done; done
    sleep 2
    c="$(mm b mp_lab_crops_near 4)"; [[ "$c" =~ ^[0-9]+$ ]] && ((c >= 20)) && break
  done
  [[ "$c" =~ ^[0-9]+$ ]] && ((c >= 20)) || AUFBAU="${AUFBAU:-Saat geht nicht an (Pflanzen nach dem Vorlauf: ${c:-?}; Rübensaat wächst nur im Frühling, das Labor steht im Sommer?)}"
}
act_werkzeug() {
  local end=$(($(now) + $1)) dx dy r
  while (($(now) < end)); do
    for dy in -4 -3 -2 -1 1 2 3 4; do for dx in -4 -3 -2 -1 1 2 3 4; do
      (($(now) < end)) || return 0
      r="$(mm b mp_lab_tool_cycle "$dx" "$dy" 0 "$SEED")"
      if [[ "$r" == true ]]; then ACT_OK=$((ACT_OK + 1)); else ACT_FAIL=$((ACT_FAIL + 1)); fi
    done; done
  done
}
ende_werkzeug() { :; }

setup_menue() { farm_both; clear_dialogs; }
act_menue() { local s=$(($1 < 30 ? $1 : 30)); "$T" key b Escape >/dev/null 2>&1; sleep 2; sleep "$((s > 2 ? s - 2 : 0))"; }
ende_menue() { "$T" key b Escape >/dev/null 2>&1; sleep 1; clear_dialogs; }

setup_laden() { farm_both; clear_dialogs; }
act_laden() { mm b mp_lab_shop hayden >/dev/null; sleep "$1"; }
ende_laden() { "$T" key b Escape >/dev/null 2>&1; sleep 1; clear_dialogs; }

# Szene wie TESTS.md SW9: beide auf dem Hof, a löst "the_unusual_tree_pt_1" aus, beide spielen sie; am Ende überspringen (Esc, e).
setup_szene() { farm_both; clear_dialogs; mm a mp_lab_unsee the_unusual_tree_pt_1 >/dev/null; mm b mp_lab_unsee the_unusual_tree_pt_1 >/dev/null; }
act_szene() { mm a mp_lab_trigger the_unusual_tree_pt_1 >/dev/null; sleep "$1"; }
post_szene() { # gespielt oder läuft noch: Verlauf oder Pause
  local h p; h="$(mm b mp_lab_scene the_unusual_tree_pt_1 | jq -r .history 2>/dev/null)"; p="$(mm b mp_lab_where | jq -r .pause 2>/dev/null)"
  if [[ "$h" == true || ( -n "$p" && "$p" != 0 ) ]]; then ACT_OK=1; else ACT_FAIL=1; fi
}
ende_szene() { "$T" key a Escape >/dev/null 2>&1; sleep 1; "$T" key a e >/dev/null 2>&1; sleep 8; clear_dialogs; farm_both; }

setup_wasser() { farm_both; clear_dialogs; mm b mp_lab_goto_name beach >/dev/null; need_at b beach; sleep 3; }
act_wasser() { local end=$(($(now) + $1)) k; while (($(now) < end)); do for k in a s d w; do (($(now) < end)) && hold b "$k" 1.5; done; done; }
ende_wasser() { clear_dialogs; farm_both; }

setup_mine() {
  farm_both; clear_dialogs
  need "$([[ "$(mm b mp_lab_mine_enter)" == '"ok"' ]] && echo true || echo false)" "Mine nicht betreten (mp_lab_mine_enter)"
  sleep 8; need_at b dungeon
  need "$([[ "$(mm b mp_lab_god true)" == true ]] && echo true || echo false)" "Unverwundbarkeit nicht gesetzt (mp_lab_god)"
}
act_mine() {
  local end=$(($(now) + $1)) n=0
  while (($(now) < end)); do
    if ((n % 6 == 0)); then [[ "$(mm b mp_lab_monster bat_blue)" == '"ok"' ]] && ACT_OK=$((ACT_OK + 1)) || ACT_FAIL=$((ACT_FAIL + 1)); fi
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
post_tageswechsel() { # ein neuer Tag: die Spielzeit (unified_time, Sekunden) ist über 18 Stunden weiter (ein Sprung auf 1:58 allein sind rund 14), die Uhr steht am Vormittag
  local h u1 _; for _ in $(seq 20); do [[ "$(mm b mp_lab_where | jq -r '.loc // empty' 2>/dev/null)" =~ ^[0-9]+$ ]] && break; sleep 2; done # der Tageswechsel hat kurz keine Figur
  h="$(clock_hour b)"; u1="$(mm b mp_lab_where | jq -r .ut 2>/dev/null)"
  if [[ -n "$h" && "$u1" =~ ^[0-9]+$ && "$UT0" =~ ^[0-9]+$ ]] && ((h >= 5 && h < 12 && u1 - UT0 >= 64800)); then ACT_OK=1; else ACT_FAIL=1; fi
}
ende_tageswechsel() { for _ in 1 2 3; do clear_dialogs; done; farm_both; }

# Beitritt: die Joinerin geht aus der Sitzung und tritt wieder bei (Weltkopie, Zustandsabgleich).
setup_beitritt() { farm_both; }
act_beitritt() { mm b mp_lab_role off >/dev/null; sleep 3; mm b mp_lab_role join >/dev/null; sleep "$(($1 > 3 ? $1 - 3 : 0))"; }
post_beitritt() { # wieder verbunden und die Weltkopie angenommen
  local s; s="$(mm b mp_lab_session)"
  if [[ "$(jq -r '.role' <<<"$s" 2>/dev/null)" == join && "$(jq -r '.adopted' <<<"$s" 2>/dev/null)" == true ]]; then ACT_OK=1; else ACT_FAIL=1; fi
}
ende_beitritt() { mm b mp_lab_popup no >/dev/null; } # Gast-Hinweis aus der Rolle off (5.5.11) schließen, wie inv.sh K2

# Speichern: alle 10 s ein Spielstand bei b und bei a (save_game läuft in einem Bild: Bild-Maximum und Tick-Maximum). Jeder Aufruf legt einen neuen Stand an.
setup_speichern() { farm_both; }
act_speichern() {
  local end=$(($(now) + $1)) r
  while (($(now) < end)); do
    for i in b a; do r="$(mm "$i" mp_lab_save_here)"; if [[ "$r" == '"saved at '* ]]; then ACT_OK=$((ACT_OK + 1)); else ACT_FAIL=$((ACT_FAIL + 1)); fi; done
    sleep 10
  done
}
ende_speichern() { :; }

run_lage() {
  local n="$1" kind note secs="$SECS" pre post kv="KIND_$1" nv="NOTE_$1" mv="MINSECS_$1" pv="PLACE_$1" ev="PAUSE_$1" ov="MINOK_$1" place at_end="null" pause_end c0 c1
  kind="${!kv:-?}"; note="${!nv:-}"; place="${!pv:-}"; ((secs < ${!mv:-0})) && secs="${!mv}"
  if [[ "$kind" == offen ]]; then
    jq -n --arg n "$n" --arg note "$note" '{name:$n,status:"offen",kind:"offen",note:$note}' >"$D/$n.json"; echo "Lage $n: offen ($note)"; return 0
  fi
  gate_or_abort
  echo "Lage $n ($kind), $secs s"
  AUFBAU="" ACT_OK=0 ACT_FAIL=0
  "setup_$n"
  c0="$(mm b mp_lab_where | jq -r .clock 2>/dev/null)"; UT0="$(mm b mp_lab_where | jq -r .ut 2>/dev/null)"
  if [[ -n "$AUFBAU" ]]; then
    echo "  AUFBAU-BEFUND: $AUFBAU"
    "$T" shot b "$D/$n.png" >/dev/null 2>&1
    jq -n --arg n "$n" --arg k "$kind" --arg note "$AUFBAU" '{name:$n,status:"aufbau",kind:$k,note:$note}' >"$D/$n.json"
    "ende_$n"; return 0
  fi
  if [[ "$(mm b mp_lab_prof on)" != '"on"' ]]; then jq -n --arg n "$n" --arg k "$kind" '{name:$n,status:"aufbau",kind:$k,note:"Debug-Agent antwortet nicht nach dem Aufbau"}' >"$D/$n.json"; return 0; fi
  mm a mp_lab_prof on >/dev/null
  pre="$(swapout_pages)"
  "act_$n" "$secs"
  mm b mp_lab_prof take >"$D/$n.b.json"; mm a mp_lab_prof take >"$D/$n.a.json"
  post="$(swapout_pages)"
  declare -F "post_$n" >/dev/null && "post_$n"
  mm b mp_lab_where >"$D/$n.where"; "$T" shot b "$D/$n.png" >/dev/null 2>&1 # wo b am Ende war und wie es aussah: belegt, dass die Lage erreicht wurde
  [[ -n "$place" ]] && at_end="$(mm b mp_lab_at "$place" | jq -r .at 2>/dev/null || echo null)"; [[ "$at_end" == true || "$at_end" == false ]] || at_end=null
  pause_end="$(jq -r .pause "$D/$n.where" 2>/dev/null)"; [[ "$pause_end" =~ ^[0-9]+$ ]] || pause_end=-1
  c1="$(jq -r .clock "$D/$n.where" 2>/dev/null)"
  "ende_$n"
  local min_ok="${!ov:-0}"; [[ "$n" == werkzeug ]] && min_ok=$((secs / 2 < 10 ? 10 : secs / 2)) # eine Ernte je 2 s; 120 s Standard: 60
  jq -n --arg n "$n" --arg k "$kind" --arg note "$note" --argjson s "$secs" --argjson w "$(jq -c . "$D/$n.where" 2>/dev/null || echo null)" --argjson b "$(cat "$D/$n.b.json")" --argjson a "$(cat "$D/$n.a.json")" \
    --argjson load "$(cut -d' ' -f1 /proc/loadavg)" --argjson mem "$(mem_avail_gb)" --argjson sw "$(swap_used_kb)" --argjson so "$((post - pre))" \
    --arg place "$place" --argjson at_end "$at_end" --arg pause "${!ev:-any}" --argjson pause_end "$pause_end" --argjson min_ok "$min_ok" --argjson ok "$ACT_OK" --argjson fail "$ACT_FAIL" --arg c0 "$c0" --arg c1 "$c1" \
    '{name:$n,status:"ok",kind:$k,note:$note,secs:$s,where:$w,insts:{a:$a,b:$b},host:{load1:$load,mem_avail_gb:$mem,swap_used_kb:$sw,swapout:$so},
      expect:{place:$place,at_end:$at_end,pause:$pause,pause_end:$pause_end,min_ok:$min_ok,ok:$ok,fail:$fail,clock0:$c0,clock1:$c1}}' >"$D/$n.json" \
    || jq -n --arg n "$n" --arg k "$kind" '{name:$n,status:"aufbau",kind:$k,note:"Messwerte nicht lesbar"}' >"$D/$n.json"
}

ready_or_exit
trap cleanup EXIT
trap 'exit 130' INT TERM
for n in "${LAGEN[@]}"; do declare -F "setup_$n" >/dev/null || { echo "unbekannte Lage: $n" >&2; exit 2; }; done
# Kopf des Berichts: was gemessen wurde (Commit, Mod im Labor gegen Baum, Mod-Version, Relay).
dirty=""; [[ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]] && dirty=" (Arbeitsbaum nicht sauber)"
modver="$(mm a mp_lab_ver | jq -r .ver 2>/dev/null)"
same="unbekannt (MISTRIA_LAB_HOME fehlt)"
if [[ -n "${MISTRIA_LAB_HOME:-}" ]]; then
  if diff -rq "$ROOT/mod" "$MISTRIA_LAB_HOME/mistria-mods/Multiplayer" >/dev/null 2>&1; then same="ja"; else same="NEIN"; why_add "Mod im Labor weicht vom Baum ab (tools/deploy.sh vergessen?)"; fi
fi
relay="${MISTRIA_RELAY:-}"; relay_id="nicht gesetzt"; [[ -f "$relay" ]] && relay_id="$(basename "$relay") sha256 $(sha256sum "$relay" | cut -c1-12)"
META="Gemessen: Commit $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)$dirty, Mod-Version $modver, Mod im Labor = Baum: $same, Relay $relay_id, $LABOR, $(date '+%F %H:%M'), $SECS s je Lage."
clear_dialogs
for n in "${LAGEN[@]}"; do run_lage "$n"; done
jq -s '.' $(for n in "${LAGEN[@]}"; do echo "$D/$n.json"; done) >"$D/results.json"
python3 -I "$PL" report "$D/results.json" "$OUT" "$COMPARABLE" "${WHY:-}" "$LABOR" "$META"
rc=$?
echo "Bericht: $OUT (Rohdaten: $D)"
((COMPARABLE)) || echo "Ergebnis: NICHT VERGLEICHBAR ($WHY)"
((rc == 4)) && echo "Ergebnis: UNGÜLTIG: mindestens eine Lage hat nicht gemessen, was sie sagt (Spalte Befund im Bericht)"
exit "$rc"
