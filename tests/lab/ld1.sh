#!/usr/bin/env bash
# Lab cases LD1 and LD2 (tests/lab/TESTS.md): the game starts and quits with the Linux loader (libmpshim.so), the lab fake of Steam
# and an empty net part. Instance a only, no relay. Needs the lab environment (labguard.sh). Back the lab up first and
# restore it afterwards: the script leaves the test net part mpnet-empty1.so active in momi_mp/net.
#   ld1.sh [runs]     LD1: <runs> (default 20) times start, title, SIGTERM to the game PID
#   ld1.sh --ld2      LD2: two SIGKILLs in a row -> net=inactive, `make shim-reset`, up again
# Report: $MISTRIA_LAB/ld1/report.md (one line per run), exit code = number of red runs. Only ever one run per lab.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; TREE="$(cd "$HERE/../.." && pwd)"
source "$HERE/labguard.sh"; lab_guard || exit 2
T="$TREE/tools/lab.sh"; S="$TREE/native/shim-spike"; IC="$HERE/inv_check.py"
FOM="$MISTRIA_LAB/a/data/FieldsOfMistria"; MP="$FOM/momi_mp"; OUT="$MISTRIA_LAB/ld1"; REP="$OUT/report.md"
VER=empty1
HANG_MS=${HANG_MS:-15000}   # no process end this long after the signal = hang
SLOW_MS=${SLOW_MS:-5000}    # longest end that still counts as green (gate A0.2 measured about 0.3 s at the title); set both lower only for a counter-probe
for f in libmpshim.so libmpshim_labfake.so libmpnet_empty.so; do [[ -f "$S/$f" ]] || { echo "fehlt: $S/$f (make -C native/shim-spike $f)" >&2; exit 2; }; done
command -v coredumpctl >/dev/null || { echo "fehlt: coredumpctl (ohne ihn bleibt ein Absturz beim Beenden unsichtbar)" >&2; exit 2; }
mkdir -p "$OUT" "$MP/net"

game_pid() { # the one game process of this lab's instance a, by its XDG_DATA_HOME
  local p; for p in $(pgrep -x FieldsOfMistria); do grep -qzxF "XDG_DATA_HOME=$MISTRIA_LAB/a/data" "/proc/$p/environ" 2>/dev/null && { echo "$p"; return 0; }; done; return 1
}
ended() { [[ ! -e /proc/$1/stat ]] || [[ "$(awk '{print $3}' "/proc/$1/stat" 2>/dev/null || echo Z)" == Z ]]; }
now_ms() { echo $(( $(date +%s%N) / 1000000 )); }
marker() { [[ -f "$MP/net.running" ]] && tr -d '\n' <"$MP/net.running" || echo "-"; }
lines() { [[ -f "$1" ]] && wc -l <"$1" || echo 0; }
crashed() { # <pid> <start ms>: did this PID leave a core dump? systemd-coredump files the entry only once it has stored the core
  for _ in $(seq 120); do pgrep -x systemd-coredum >/dev/null || break; sleep 0.5; done
  coredumpctl list --no-pager --since "@$(( $2 / 1000 ))" "$1" >/dev/null 2>&1
}
modlog() { ls "$FOM"/mod_data/mistria_together/logs/*.log 2>/dev/null | head -n 1 || true; }

red=0
# run <label> <TERM|KILL> <expected net=> <expected marker after the end, - = none>
run() {
  local label="$1" sig="$2" want="$3" want_mk="$4" pid="" t0 t1 title="-" state="" mk_run mk_end end_ms=-1 bad="" gs fk fk0 errs ml sl0
  while (( $(free -g | awk 'NR==2 {print $7}') < 8 )); do echo "warte auf 8 GB freien Speicher"; sleep 30; done
  game_pid >/dev/null && { echo "Abbruch: in diesem Labor läuft schon ein Spiel (a)" >&2; exit 2; }
  : >"$FOM/log.txt"; sl0=$(lines "$MP/shim.log"); fk0=$(lines "$MP/fakenet.log")
  t0=$(now_ms)
  # lab switches from the caller's shell stay out: MISTRIA_LAB_STEAM=1 would start the game with the real HOME
  env -u MISTRIA_LAB_STEAM -u MISTRIA_LAB_GATES -u MISTRIA_GAME_ARGS MISTRIA_LAB_SHIM="$S/libmpshim.so" MISTRIA_LAB_FAKE_STEAM=1 "$T" start a >"$OUT/start-$label.txt" 2>&1 || true
  for _ in $(seq 180); do grep -q "Menu Tracks/Main Theme" "$FOM/log.txt" 2>/dev/null && { title=$(( ($(now_ms) - t0 + 500) / 1000 )); break; }; sleep 0.5; done
  pid="$(game_pid || true)"
  [[ "$title" == - ]] && bad+=" kein-Titel"
  if [[ -z "$pid" ]]; then bad+=" kein-Spielprozess"; else
    for _ in $(seq 50); do state="$(cat "$MP/shim_state" 2>/dev/null || true)"; [[ "$state" == *"pid=$pid "* && "$state" != *net=loading* ]] && break; sleep 0.2; done
    sleep 3   # the title is up and drawing
    "$T" shot a "$OUT/shot-$label.png" >/dev/null 2>&1 || true
    mk_run="$(marker)"
    t1=$(now_ms); kill "-$sig" "$pid" 2>/dev/null || bad+=" vor-Signal-weg"
    while ! ended "$pid"; do (( $(now_ms) - t1 > HANG_MS )) && break; sleep 0.02; done
    end_ms=$(( $(now_ms) - t1 ))
    if ! ended "$pid"; then   # hang: keep what the threads were doing, then end this one PID
      bad+=" HAENGT"; { ps -L -o tid,stat,wchan:30,comm -p "$pid"; cat "/proc/$pid/status"; } >"$OUT/hang-$label.txt" 2>&1 || true
      kill -KILL "$pid" 2>/dev/null || true
    elif (( end_ms > SLOW_MS )); then bad+=" langsam"; fi
  fi
  gs=selbst; for _ in $(seq 50); do [[ -f "$MISTRIA_LAB/a/gs.pid" ]] && kill -0 "$(cat "$MISTRIA_LAB/a/gs.pid")" 2>/dev/null || break; sleep 0.2; done
  [[ -f "$MISTRIA_LAB/a/gs.pid" ]] && kill -0 "$(cat "$MISTRIA_LAB/a/gs.pid")" 2>/dev/null && gs="lab.sh stop"
  "$T" stop a >/dev/null 2>&1 || true
  mk_end="$(marker)"
  # marker and `stop` come from the Shutdown hook: a crash after it would be a fast end with a clean marker, so ask the game log and the core dumps too
  [[ "$sig" == TERM && -n "$pid" ]] && ! grep -q 'quit request given' "$FOM/log.txt" && bad+=" kein-Quit"
  [[ -n "$pid" ]] && crashed "$pid" "$t0" && bad+=" Absturz"
  [[ "$state" == *"pid=$pid "*"net=$want"* ]] || bad+=" shim_state"
  [[ "$mk_end" == "$want_mk" ]] || bad+=" Marker-danach"
  fk="$(tail -n +$((fk0 + 1)) "$MP/fakenet.log" 2>/dev/null | grep -c "^start mpnet-$VER.so pid=$pid\$" || true)/$(tail -n +$((fk0 + 1)) "$MP/fakenet.log" 2>/dev/null | grep -c "^stop mpnet-$VER.so enter=1\$" || true)"   # this run's lines only
  case "$want/$sig" in up/TERM) [[ "$mk_run" == "$VER "* && "$fk" == 1/1 ]] || bad+=" Netzteil";; up/KILL) [[ "$fk" == 1/0 ]] || bad+=" Netzteil";; *) [[ "$fk" == 0/0 ]] || bad+=" Netzteil-lief";; esac
  cp "$FOM/log.txt" "$OUT/log-$label.txt"
  errs="$(python3 -I "$IC" errors "$FOM/log.txt" 0 | sed '/^$/d' || true)"; ml="$(modlog)"   # inv_check exits 1 on a finding: the run goes red below, the script goes on
  # the mod starts its log anew with every game start: the whole file belongs to this run
  if [[ -n "$ml" && "$ml" -nt "$OUT/start-$label.txt" ]]; then cp "$ml" "$OUT/modlog-$label.txt"; errs+="$(python3 -I "$IC" errors "$ml" 0 | sed '/^$/d' || true)"; else bad+=" kein-Modprotokoll"; fi
  errs+="$(tail -n +$((sl0 + 1)) "$MP/shim.log" 2>/dev/null | grep -Ei 'error|cannot|refused|not ours|did not finish|self-test' || true)"
  [[ "$want" == up ]] && errs+="$(tail -n +$((sl0 + 1)) "$MP/shim.log" 2>/dev/null | grep -i inactive || true)"
  [[ -z "$errs" ]] || { bad+=" Fehlerzeilen"; printf '%s\n' "$errs" >"$OUT/errors-$label.txt"; }
  [[ -z "$bad" ]] || red=$((red + 1))
  printf '| %s | %s | %s | %s | `%s` | `%s` | %s | `%s` | %s | %s | %s |\n' "$label" "$sig" "${pid:--}" "$title" "${state:--}" "${mk_run:--}" "$end_ms" "$mk_end" "$fk" "$gs" "${bad:- grün}" | tee -a "$REP"
}

head_rows() { printf '\n%s (%s, Commit %s, libmpshim.so %s)\n\n| Lauf | Signal | PID | Titel nach s | shim_state | net.running im Lauf | Signal bis Prozessende ms | net.running danach | fakenet start/stop | gamescope endet | Urteil |\n|---|---|---|---|---|---|---|---|---|---|---|\n' \
  "$1" "$(date '+%d.%m.%Y %H:%M')" "$(git -C "$TREE" rev-parse --short HEAD)" "$(sha256sum "$S/libmpshim.so" | cut -c1-12)" | tee -a "$REP"; }

if [[ "${1:-}" == --ld2 ]]; then
  head_rows "LD2: zwei frühe Abbrüche, inactive, Rückweg"
  rm -f "$MP/net.running"
  run k1 KILL up "$VER 0"; run k2 KILL up "$VER 1"; run k3 TERM inactive "$VER 1"
  XDG_DATA_HOME="$MISTRIA_LAB/a/data" make -s -C "$S" shim-reset
  [[ "$(marker)" == - ]] || { red=$((red + 1)); echo "shim-reset hat den Marker nicht entfernt" | tee -a "$REP"; }
  run k4 TERM up -
else
  n="${1:-20}"
  # fresh install of the empty net part: no marker, nothing proven yet
  rm -f "$MP/net.running" "$MP/shim.starting" "$MP/net/last_good" "$MP/fakenet.log" "$MP/shim_state"
  install -m 644 "$S/libmpnet_empty.so" "$MP/net/mpnet-$VER.so"; echo "$VER" >"$MP/net/current"
  head_rows "LD1: $n Starts und Enden mit Ladeteil und leerem Netzteil"
  for i in $(seq "$n"); do run "$(printf '%02d' "$i")" TERM up -; done
  [[ "$(cat "$MP/net/last_good" 2>/dev/null)" == "$VER" ]] || { red=$((red + 1)); echo "net/last_good nennt nicht $VER" | tee -a "$REP"; }
fi
echo "rot: $red" | tee -a "$REP"
exit "$red"
