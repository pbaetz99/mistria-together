#!/usr/bin/env bash
# S54: Start, Titel, Spielstand laden, Echo 32 700 B, Beenden; N-mal. Aufruf: cycle.sh <repo> [n]
set -uo pipefail
REPO="$1"; N="${2:-10}"; L="${MISTRIA_LAB:-$HOME/.cache/mistria-lab-proton}"; export MISTRIA_LAB="$L"
F="$L/a/data/FieldsOfMistria"; LOG="$F/mod_data/mistria_together/logs/mistria_together.log"
for c in $(seq "$N"); do
  avail=$(free -g | awk 'NR==2{print $7}'); [[ "$avail" -ge 8 ]] || { echo "cycle $c: ABBRUCH, nur $avail GB frei"; exit 1; }
  rm -f "$F/momi_mp/shim_state"; t0=$(date +%s)
  "$L/start.sh" >/dev/null
  title=no; for _ in $(seq 90); do [[ "$F/log.txt" -nt "$L/a/gs.unit" ]] && grep -q "Main Theme" "$F/log.txt" && { title="$(( $(date +%s)-t0 ))s"; break; }; sleep 1; done
  state="$(tr -d '\r\n' < "$F/momi_mp/shim_state" 2>/dev/null)"
  sleep 3; "$REPO/tools/lab.sh" continue a; sleep 16; "$REPO/tools/lab.sh" cmd a "mmapi agent on"; sleep 2
  n0=$(grep -c "shim io" "$LOG" 2>/dev/null); python3 -I "$REPO/tools/mmapi.py" a mp_lab_shim_io 100 32690 32700 >/dev/null 2>&1; sleep 1
  echo_line="$(python3 -I - "$LOG" "$n0" <<'PY'
import json,re,sys
ls=[m for m in (re.search(r'shim io (\d+)x(\d+) B: (\{.*\})\s*$', l) for l in open(sys.argv[1], errors='replace')) if m]
new=ls[int(sys.argv[2]):]
if not new: print("echo=NONE"); sys.exit()
r=json.loads(new[-1].group(3)); sb=r['slot_before']
print("calls=%d slot_before=%s echo=%s ret=%s multi=%s limit_ok=%s limit_drop=%s recv=%d/%d bad=%d send=%.0f read=%.0f us" % (len(new), 'undefined' if json.loads(new[0].group(3))['slot_before']=='undefined' else 'set', r['echo'], r['ret'], r['multi'], r['limit_ok'], r['limit_drop'], r['received'], r['sent'], r['mismatched'], r['us_send'], r['us_read']))
PY
)"
  stop="$("$L/stop.sh" 2>&1 | tail -1)"
  echo "cycle $c: avail=${avail}G title=$title state='$state' $echo_line | $stop"
  sleep 3
done
