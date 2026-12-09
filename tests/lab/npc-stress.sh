#!/usr/bin/env bash
# Stresstest des Dorfbewohner-Syncs (docs/PLAN-NPCSYNC2-ROOTCAUSE.md Abschnitt 5 und 6.3, tests/lab/TESTS.md NS16-NS30).
# Fährt die Läufe der Reihe nach und schreibt je Lauf PASS, FAIL oder SKIP (fehlender Parameter, Zustand nicht erreicht).
# Voraussetzung: Labor läuft (tools/lab-up.sh: a = Host, b = Joinerin, Debug-Agent an), Bewohner-Sync beim Host an (Standard seit 5.2.0-beta4.8; `npc_sync3: false` oder der Schalter im Co-op-Menü schaltet ab, die Joinerin übernimmt den Schalter des Hosts).
# Aufruf:  tests/lab/npc-stress.sh [Lauf ...]          ohne Lauf alle in der Reihenfolge von RUNS
#          NPC=<name> SCHED_A=<zeitplan> SCHED_B=<zeitplan> ROOM_A=<raum> ROOM_B=<raum> tests/lab/npc-stress.sh S1 S2
# Umgebung: NPC (ein Bewohner, der zwischen ROOM_A und ROOM_B pendelt), SCHED_A/SCHED_B (zwei seiner Zeitpläne, erstes Ziel in ROOM_A
#   bzw. ROOM_B; Namen per Tab-Ergänzung von `t2 schedule` in der Konsole), ROOM_A/ROOM_B (zwei Räume mit Tür dazwischen, Vorgabe town/inn),
#   GIFT (Gegenstand für S10), SCENE (Szene für S11, mp_lab_trigger), ACTIVITY (Aktivität für A7), REPS (alle Wiederholungen auf diese
#   Zahl, z. B. REPS=2 als Probelauf), REST (Ruhe vor der Endprüfung, Vorgabe 15 s), OUT (Ordner für Belege).
# Erfolg je Lauf (5.1): beide Spiele leben, kein crash/assert/"Location database mismatch"/Wegfindungs-ERROR im Log, Prüfer `bad` 0 auf
# b (Host nur berichtet, mp_lab_npc_check, jedes Bild), `fails` auf b unverändert und `off` falsch, NS8 (keine Halte übrig) und NS1 (stehende Bewohner gleich).
# Abbruchregel: stirbt ein Spiel oder steht ein Absturz im Log, sichert das Skript Logs und Zustände in OUT und hört auf.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$ROOT/tools/lab.sh"
M="$ROOT/tools/mmapi.py"
LAB="${MISTRIA_LAB:-$HOME/.cache/mistria-lab}"
ROOM_A="${ROOM_A:-town}"
ROOM_B="${ROOM_B:-inn}"
REST="${REST:-15}"
OUT="${OUT:-$LAB/npc-stress-$(date +%Y%m%d-%H%M%S)}"
RUNS=(S1 S2 S3 S4 W4 S5 S9 S10 W2 A7 S11 S6 S7 S8)
# A trap teleport ("was trapped and will teleport", PathfindingSubTree.gml:50) is no failure: the game makes it itself, also on the joiner
# with the villager sync off (lab 5, 07.12.2026: S8 load with npc_sync3 false on both sides). The result line counts it on b.
CRASH='crash|assert|Location database mismatch|lost our path|ERROR.*[Pp]athfind'
TRAP='was trapped and will teleport'

call() { python3 -I "$M" "$@" 2>/dev/null; }
# res <inst> <fn> <Python-Ausdruck über r = result> [args]: ein Wert aus dem Ergebnis, ERR ohne Antwort
# (eval nur über die festen Ausdrücke dieses Skripts, nie über Spiel- oder Nutzertext)
res() { # the debug agent does not answer while a room or a day loads (2:00 pass-out): ask up to three times before ERR
  local v k; for k in 1 2 3; do v="$(res1 "$@")"; [[ "$v" != ERR ]] && break; sleep 1; done; echo "$v"
}
res1() {
  local i=$1 f=$2 e=$3; shift 3
  call "$i" "$f" "$@" | python3 -I -c '
import json, sys
try:
    r = (json.load(sys.stdin) or {}).get("result")
    print(eval(sys.argv[1], {"r": r}))
except Exception:
    print("ERR")' "$e"
}
con() { # eine Konsolenzeile (F2); vor einem goto erst eine laufende Szene zu Ende klicken (goto in einer Szene stürzt das Spiel ab, ohne Sync)
  if [[ "$2" == goto* ]] && ! scene_end; then return 0; fi # still a scene: no goto
  # nor during the 2:00 pass-out (S9 round 3: a goto right after it put b into the villager's room for the new day, a talk was opened)
  local k; if [[ "$2" == goto* ]]; then for ((k = 0; k < 30; k++)); do asleep || break; watch 2 || break; done; fi
  "$T" cmd "$1" "$2" >/dev/null 2>&1; sleep 0.5
}
reps() { echo "${REPS:-$1}"; }
need() { local v; for v in "$@"; do [[ -n "${!v:-}" ]] || { NOTE="$v fehlt"; return 1; }; done; }
alive() { [[ -n "$("$T" win a 2>/dev/null)" && -n "$("$T" win b 2>/dev/null)" ]]; }
logf() { echo "$LAB/$1/data/FieldsOfMistria/log.txt"; }

# Während eines Laufs: Spiele am Leben, Prüfer ohne Verstoß. Sonst Grund in WHY.
ok_now() {
  alive || { WHY="Spiel weg"; return 1; }
  local b # the checker on the joiner only: the host's game is written by nobody but itself (its count is reported, see one_run)
  b="$(res b mp_lab_npc_check 'r["bad"]')"
  [[ "$b" == 0 ]] || { WHY="b: Prüfer $b, $(res b mp_lab_npc_check 'r["why"]')"; return 1; }
}
asleep() { # either side passed out or sleeps (out.json zz): 2:00 comes in every long run, the summary waits for "Next Day"
  python3 -I -c 'import json, sys
z = lambda i: json.load(open(sys.argv[1] + "/" + i + "/data/FieldsOfMistria/momi_mp/out.json")).get("zz")
try: sys.exit(0 if z("a") or z("b") else 1)
except Exception: sys.exit(1)' "$LAB"
}
WOKE=-100
watch() { # and the morning's "I overslept..." after a pass-out pauses the game: unpause both for 40 s
  local s; for ((s = 0; s < $1; s += 2)); do
    sleep 2
    if asleep; then "$T" key a e; "$T" key b e; WOKE=$SECONDS
    elif (( SECONDS - WOKE < 40 )); then unpause a; unpause b; fi
    ok_now || return 1
  done
}
talk_of() { res "$1" mp_lab_npc_stats 'r["talk"]'; }
close_talk() { local i=$1 k; for k in $(seq 15); do [[ "$(talk_of "$i")" == "-1" ]] && break; "$T" key "$i" e; sleep 0.4; done; unpause "$i"; }
unpause() { # what the e key opened by the way near a villager (the inn's soup pot: yes/no textbox; the stove: cooking menu) pauses
  # the game for good. Seen by the door's "paused" count (the joiner's clock follows the host's even while paused). A textbox: its
  # second answer ("No"); another menu: Escape. Never in a scene, asleep or a day change (those count other reasons).
  local i=$1 k p0; for k in 1 2 3 4; do
    p0="$(res "$i" mp_lab_npc_check 'r["closed"].get("paused", 0)')"; sleep 1
    [[ "$(res "$i" mp_lab_npc_check 'r["closed"].get("paused", 0)')" == "$p0" ]] && return 0
    [[ "$(res "$i" mp_lab_intro 'bool(r["sc"])')" == False ]] || return 0
    if [[ "$(res "$i" mp_lab_intro 'r["tb"] is not None')" == True ]]; then "$T" click "$i" 1360 712; sleep 0.5; "$T" key "$i" e
    else "$T" key "$i" Escape; fi
    sleep 0.5
  done
}
leaves_room() { # bis die Daten von NPC auf a den Raum von a verlassen (höchstens 30 s)
  local room k; room="$(res a mp_lab_npc_check 'r["room"]')"
  for k in $(seq 60); do [[ "$(res a mp_lab_npcs 'r["loc"]' "$NPC")" != "$room" ]] && return 0; sleep 0.5; done
}
hopping() { [[ "$(res "$1" mp_lab_npc_hop 'r["running"]')" == True ]]; }
jumps() { # jumps <inst> <n>: Uhr in 20-min-Schritten vorwärts, ab der nächsten vollen Stunde bis höchstens 24:00
  local i=$1 n=$2 h m k=0
  h=$(( $(res "$i" mp_lab_npc_check 'r["hour"]') + 1 )); m=0
  while (( k < n && h < 24 )); do
    con "$i" "clock jump $h $m"; watch 3 || return 1
    k=$((k + 1)); m=$((m + 20)); (( m == 60 )) && { m=0; h=$((h + 1)); }
  done
  (( k > 0 )) || { NOTE="kein Sprung möglich (schon spät)"; return 2; }
}
next_day() { # Host schläft (new_day), Joinerin folgt; W6: danach hat sie die Liste des neuen Tages (ktok == tok)
  con a "new_day 1"; watch 40 || return 1
  local k
  for k in $(seq 15); do
    [[ "$(res b mp_lab_npc_stats 'r["ktok"]')" == "$(res a mp_lab_npc_stats 'r["tok"]')" ]] && return 0
    sleep 2
  done
  WHY="W6: Joinerin ohne Liste des neuen Tages"; return 1
}

# ---- Läufe (Rückgabe 0 durchgelaufen, 1 Verstoß unterwegs, 2 SKIP mit NOTE) ----

run_S1() { # Tür-Pendel (L1, L2, L-N1, L-N3)
  need NPC SCHED_A SCHED_B || return 2
  con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 5
  local k; for ((k = 1; k <= $(reps 50); k++)); do
    con a "t2 schedule $NPC $SCHED_A"; watch 20 || return 1
    con a "t2 schedule $NPC $SCHED_B"; watch 20 || return 1
  done
}
run_S2() { # Host geht mit (L2, L-N1, L-N3)
  need NPC SCHED_A SCHED_B || return 2
  con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 5
  local k s; for ((k = 1; k <= $(reps 50); k++)); do
    for s in "$SCHED_B" "$SCHED_A"; do
      con a "t2 schedule $NPC $s"; leaves_room; con a "goto $NPC"; watch 8 || return 1
      con a "goto $ROOM_A"; watch 6 || return 1
    done
  done
}
run_S3() { # Gegenläufig (L3, L-N12, L-N4)
  need NPC SCHED_A SCHED_B || return 2
  con a "goto $ROOM_A"; con b "goto $ROOM_B"; sleep 5
  call a mp_lab_npc_hop "$ROOM_A" "$ROOM_B" 180 "$(reps 50)" >/dev/null
  call b mp_lab_npc_hop "$ROOM_A" "$ROOM_B" 180 "$(reps 50)" >/dev/null
  while hopping a || hopping b; do
    con a "t2 schedule $NPC $SCHED_A"; watch 10 || return 1
    con a "t2 schedule $NPC $SCHED_B"; watch 10 || return 1
  done
}
chase() { # b wartet in $1 und geht in dem Bild nach ROOM_B, in dem die Daten von NPC dort ankommen (S4, W4)
  need NPC SCHED_A SCHED_B || return 2
  local k; for ((k = 1; k <= $(reps 30); k++)); do
    con a "goto $1"; con b "goto $ROOM_A"
    con a "t2 schedule $NPC $SCHED_A"; watch 20 || return 1
    call b mp_lab_npc_hop "$ROOM_A" "$ROOM_B" 1 1 "$NPC" >/dev/null
    con a "t2 schedule $NPC $SCHED_B"; watch 25 || return 1
  done
}
run_S4() { chase farm; }      # Eintritt beim Wechsel, Host woanders (L-N12, L-N3)
run_W4() { chase "$ROOM_A"; } # b geht direkt hinter einem gefolgten Bewohner durch die Tür, a bleibt (W4, L-N16)
run_S5() { # Trennen im Folgen (L-N1, L-N3, E7, W5); jede zweite Wiederholung genau dann, wenn auf a ein Bewohner im Dummy steht
  con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 5
  local k w; for ((k = 1; k <= $(reps 30); k++)); do
    if (( k % 2 == 0 )); then
      for w in $(seq 40); do [[ "$(res a mp_lab_npc_all 'any(x[7] == 2 for x in r)')" == True ]] && break; sleep 0.5; done
    fi
    # a lost connection, not "role a off": that is the host closing the farm, the joiner then plays alone (popup, role off) by design
    kill "$(cat "$LAB/a/relay.pid")" 2>/dev/null; sleep 5; "$T" relay a host >/dev/null; watch 10 || return 1
    [[ "$(res b mp_lab_npc_stats 'r["role"]')" == join ]] || { WHY="b nicht mehr verbunden"; return 1; }
  done
}
run_S9() { # Gespräch beim Raumwechsel und Rennen (L-N4, NS7)
  need NPC || return 2
  local k opened=0
  for ((k = 1; k <= $(reps 20); k++)); do
    con a "goto $ROOM_A"; con b "goto $NPC"; sleep 1; "$T" key b e; sleep 1
    [[ "$(talk_of b)" != "-1" ]] && opened=$((opened + 1))
    con a "goto farm"; watch 5 || return 1; con a "goto $ROOM_A"; watch 5 || return 1
    close_talk b; watch 3 || return 1
  done
  for ((k = 1; k <= $(reps 20); k++)); do
    con a "goto $NPC"; con b "goto $NPC"; sleep 1
    "$T" key a e & "$T" key b e & wait
    watch 3 || return 1; close_talk a; close_talk b; watch 3 || return 1
  done
  (( opened > 0 )) || { NOTE="kein Gespräch auf b geöffnet"; return 2; }
}
run_S10() { # Geschenk in zwei Räumen (L-N8, L-N5)
  need NPC GIFT || return 2
  local k; for ((k = 1; k <= $(reps 10); k++)); do
    con a "goto farm"; con b "goto $NPC"; sleep 1
    call b mp_lab_gift "$NPC" "$GIFT" >/dev/null; watch 6 || return 1; close_talk b; watch 6 || return 1
  done
}
run_W2() { # Host plant um, während der Bewohner im Nachbarraum der Joinerin läuft: die Simulation endet auf ihrem Eingangsrand (W2)
  need NPC SCHED_A SCHED_B || return 2
  con a "goto farm"; con b "goto $ROOM_B"; sleep 5
  local k; for ((k = 1; k <= $(reps 20); k++)); do
    con a "t2 schedule $NPC $SCHED_A"; watch 10 || return 1
    con a "t2 schedule $NPC $SCHED_B"; watch 10 || return 1
  done
}
run_A7() { # Aktivität auf a, beide im Raum (L-N7)
  need NPC ACTIVITY || return 2
  con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 5
  local k; for ((k = 1; k <= $(reps 10); k++)); do
    con a "npc request_activity $NPC $ACTIVITY"; watch 15 || return 1
    con a "npc end_activity $NPC"; watch 10 || return 1
  done
}
run_S11() { # Szene mit b im selben Raum (L-N13, W5)
  need SCENE || return 2
  local k; for ((k = 1; k <= $(reps 5); k++)); do
    con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 3
    call a mp_lab_trigger "$SCENE" >/dev/null; watch 10 || return 1
    scene_end || return 1
  done
}
scene_end() { # lines on both sides until no scene runs on either (a goto during a running scene crashes the game by itself)
  local k; for ((k = 0; k < 120; k++)); do
    [[ "$(res a mp_lab_intro 'bool(r["sc"])')" == False && "$(res b mp_lab_intro 'bool(r["sc"])')" == False ]] && return 0
    "$T" click a 1360 576; "$T" click b 1360 576; sleep 0.3 # a choice box: its first answer (mouse, e does not pick)
    "$T" key a e; "$T" key b e; sleep 1; ok_now || return 1
  done
  WHY="scene did not end"; return 1
}
run_S6() { # Zeitsprünge (L-N9, L4, L5, W2): verschiedene Räume, derselbe Raum, dann springt b selbst
  con a "goto $ROOM_A"; con b "goto $ROOM_B"; sleep 5
  jumps a "$(reps 54)" || return $?
  next_day || return 1
  con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 5
  jumps a "$(reps 54)" || return $?
  next_day || return 1
  jumps b "$(reps 10)" || return $?
  # Her own jumps put her clock ahead of the host's and the game never turns a clock back (Clock.gml set_time), so she holds it until the
  # host passes it (mp_clk_hold) and her villagers stand where her later time puts them (b48-stress, 07.12.2026). Let the host catch up.
  local bs; bs="$(res b mp_lab_npc_check 'r["clock"]')"
  [[ "$bs" =~ ^[0-9]+$ ]] || { WHY="b clock unreadable"; return 1; }
  local bm=$((bs / 60 + 1)); con a "clock jump $((bm / 60)) $((bm % 60))"; watch 12 || return 1
}
run_S7() { # Tageswechsel mitten im Gang (L-N10, L-N12, W6)
  local k; for ((k = 1; k <= $(reps 3); k++)); do
    con a "goto $ROOM_A"; con b "goto $ROOM_A"
    (( $(res a mp_lab_npc_check 'r["hour"]') < 23 )) && con a "clock jump 23 50"
    watch 20 || return 1
    next_day || return 1
  done
}
run_S8() { # Beschleunigt (alles, auch L-N5): 3 echte Minuten je Tag, 20 Minuten, b wechselt alle 30 s den Raum
  local mpd; mpd="$(res a mp_lab_npc_check 'r["mpd"]')"
  con a "minutes_per_day 3"; con b "minutes_per_day 3"
  con a "goto $ROOM_A"; con b "goto $ROOM_A"; sleep 3
  call b mp_lab_npc_hop "$ROOM_A" "$ROOM_B" 1800 "$(reps 40)" >/dev/null
  local r=0; while hopping b; do watch 10 || { r=1; break; }; done # 2:00 every 2.5 min: watch answers the pass-out
  con a "minutes_per_day $mpd"; con b "minutes_per_day $mpd"
  return $r
}

run_FREE() { # Free play (not in RUNS): rooms of both sides (every third step the same room), talks and gifts on b, day changes; FREE_MIN minutes
  local rooms=(town inn general_store_store beach farm player_home blacksmith_store bathhouse) who=(hemlock adeline) end k=0 ra rb n
  end=$((SECONDS + 60 * ${FREE_MIN:-15})); n=${#rooms[@]}
  while (( SECONDS < end )); do
    k=$((k + 1)); ra="${rooms[RANDOM % n]}"; rb="${rooms[RANDOM % n]}"; (( k % 3 == 0 )) && rb="$ra"
    con a "goto $ra"; con b "goto $rb"; watch 6 || return 1
    if (( k % 2 == 0 )); then # talk on b to a villager in whatever room it stands
      con b "goto ${who[RANDOM % 2]}"; sleep 1; "$T" key b e; sleep 1; close_talk b; watch 3 || return 1
    fi
    if (( k % 5 == 0 )) && [[ -n "${GIFT:-}" ]]; then
      con b "goto ${who[RANDOM % 2]}"; sleep 1; call b mp_lab_gift "${who[RANDOM % 2]}" "$GIFT" >/dev/null; watch 6 || return 1; close_talk b; watch 3 || return 1
    fi
    if (( k % 20 == 0 )); then # a day change: the host jumps to 23:50 and sleeps
      (( $(res a mp_lab_npc_check 'r["hour"]') < 23 )) && con a "clock jump 23 50"
      watch 20 || return 1; next_day || return 1
    fi
    echo "$(date +%T) free step $k a=$ra b=$rb bad_b=$(res b mp_lab_npc_check 'r["bad"]')"
  done
}

# ---- Rahmen ----

save_evidence() {
  mkdir -p "$OUT"
  "$T" log a 200 >"$OUT/$1-log-a.txt" 2>&1
  "$T" log b 200 >"$OUT/$1-log-b.txt" 2>&1
  call b mp_lab_npc_check >"$OUT/$1-check-b.json" # all-a/all-b stay as NS1 took them
  [[ -n "${NPC:-}" ]] && call b mp_lab_npcs "$NPC" >"$OUT/$1-npc-b.json"
}

ns1() { # Zahl der stehenden Bewohner (auf a angekommen), deren Ort, Raumindex oder Zeitplan auf b anders ist; zwei Aufnahmen 8 s auseinander,
  # gezählt nur, wer in beiden anders ist, während der Host-Bewohner gleich blieb (eine Ankunft auf a eben erst: b holt sie in der Frist nach)
  call a mp_lab_npc_all >"$OUT/$1-all-a0.json"; call b mp_lab_npc_all >"$OUT/$1-all-b0.json"; sleep 8
  call a mp_lab_npc_all >"$OUT/$1-all-a.json"; call b mp_lab_npc_all >"$OUT/$1-all-b.json"
  python3 -I - "$OUT/$1-all-a0.json" "$OUT/$1-all-b0.json" "$OUT/$1-all-a.json" "$OUT/$1-all-b.json" <<'PY'
import json, sys
try:
    a0, b0, a, b = (json.load(open(p))["result"] for p in sys.argv[1:5])
    off = lambda x, y: x[4] == 1 and x[1:5] != y[1:5]
    print(sum(1 for p, q, x, y in zip(a0, b0, a, b) if off(p, q) and off(x, y) and p[1:5] == x[1:5]))
except Exception:
    print("ERR")
PY
}

one_run() {
  local run=$1 off_a off_b fails0 r hits bad_a bad_b fails off holds n1
  WHY=""; NOTE=""
  for i in a b; do call "$i" mp_lab_npc_check on >/dev/null; call "$i" mp_lab_npc_check reset >/dev/null; call "$i" mp_lab_npc_guards reset >/dev/null; done
  off_a=$(stat -c %s "$(logf a)" 2>/dev/null || echo 0); off_b=$(stat -c %s "$(logf b)" 2>/dev/null || echo 0)
  fails0="$(res b mp_lab_npc_stats 'r["fails"]')"
  echo "== $run $(date +%T)"
  "run_$run"; r=$?
  if (( r == 2 )); then echo "SKIP $run: $NOTE" | tee -a "$OUT/summary.txt"; return 0; fi
  (( r == 0 )) && { unpause a; unpause b; sleep "$REST"; ok_now; }
  hits="$( { tail -c +$((off_a + 1)) "$(logf a)" | grep -E -m 3 "$CRASH"; tail -c +$((off_b + 1)) "$(logf b)" | grep -E -m 3 "$CRASH"; } 2>/dev/null)"
  local traps; traps="$(tail -c +$((off_b + 1)) "$(logf b)" 2>/dev/null | grep -c "$TRAP")"
  bad_a="$(res a mp_lab_npc_check 'r["bad"]')"; bad_b="$(res b mp_lab_npc_check 'r["bad"]')"
  fails="$(res b mp_lab_npc_stats 'r["fails"]')"; off="$(res b mp_lab_npc_stats 'r["off"]')"
  holds="$(res b mp_lab_npc_all 'sum(1 for x in r if x[9] == 4)')"; n1="$(ns1 "$run")"
  local why="$WHY"
  alive || why="Spiel weg"
  [[ -n "$hits" ]] && why="Log: ${hits//$'\n'/ | }"
  [[ -z "$why" && "$bad_b" != 0 ]] && why="Prüfer b $bad_b"
  [[ -z "$why" && ( "$fails" != "$fails0" || "$off" != False ) ]] && why="fails $fails0 -> $fails, off $off"
  [[ -z "$why" && "$holds" != 0 ]] && why="NS8: $holds gehalten ohne Gespräch"
  [[ -z "$why" && "$n1" != 0 ]] && why="NS1: $n1 stehende Bewohner anders"
  # a real host's values always fit: a refusal of one hides a bug of the sync, not of the partner
  local pv; pv="$(res b mp_lab_npc_guards 'r.get("partner value the game cannot take", 0)')"
  [[ -z "$why" && "$pv" != 0 ]] && why="$pv Werte des echten Host abgewiesen"
  local guard; guard="$(res b mp_lab_npc_check '"%s (%s)" % (r["guard"], r["guard_why"])') je Grund $(res b mp_lab_npc_guards '"; ".join("%s %s" % (v, k) for k, v in sorted(r.items()))')"
  if [[ -z "$why" ]]; then
    echo "PASS $run (Wächter b: $guard; Prüfer a, Spiel des Hosts: $bad_a; Fallen-Teleports b: $traps)" | tee -a "$OUT/summary.txt"; return 0
  fi
  echo "FAIL $run: $why (Wächter b: $guard; Fallen-Teleports b: $traps)" | tee -a "$OUT/summary.txt"
  save_evidence "$run"
  FAILS=$((FAILS + 1))
  if ! alive || [[ -n "$hits" ]]; then echo "Abbruch nach Absturz in $run, Belege in $OUT" | tee -a "$OUT/summary.txt"; exit 1; fi
}

mkdir -p "$OUT"
alive || { echo "Labor läuft nicht (tools/lab-up.sh)" >&2; exit 2; }
for i in a b; do
  [[ "$(res "$i" mp_lab_npc_stats 'r["enabled"]')" == True ]] || { echo "$i: npc_sync ist aus (Host: Schalter 'Sync villagers' im Co-op-Menü an bzw. npc_sync3 nicht false)" >&2; exit 2; }
done
# A dialog left open after lab-up (the wake-up "I overslept...") pauses the host: no villager moves, every run is a sham PASS.
for i in a b; do
  c0="$(res "$i" mp_lab_npc_check 'r["clock"]')"; sleep 4
  [[ "$(res "$i" mp_lab_npc_check 'r["clock"]')" != "$c0" ]] || { echo "$i: Uhr steht (offenes Fenster? lab.sh key $i e)" >&2; exit 2; }
done
FAILS=0
(( $# > 0 )) && RUNS=("$@")
for run in "${RUNS[@]}"; do
  declare -F "run_$run" >/dev/null || { echo "unbekannter Lauf: $run" >&2; exit 2; }
  one_run "$run"
done
echo "Ergebnis: ${#RUNS[@]} Läufe, $FAILS FAIL, Belege in $OUT"
exit $(( FAILS > 0 ))
