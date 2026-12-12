#!/usr/bin/env bash
# AP1 lab: from a fresh start (letter in both inboxes, quest not started) to "both stand in the example village, stage 2 running".
# Needs the lab env (source <lab>/env.sh) and both games up (tools/lab-up.sh). Click points were measured with the letter list as it comes after a day change.
set -euo pipefail
R="$(cd "$(dirname "$0")/../../.." && pwd)"; T="$R/tools/lab.sh"; M="$MISTRIA_LAB/m.sh"
for i in a b; do "$T" key "$i" e; done; sleep 1                    # close the wake-up text
for i in a b; do "$M" "$i" mp_lab_dorf inbox >/dev/null; done; sleep 2
"$T" click a 560 410; "$T" click b 560 280; sleep 1.5               # the letter "An old road" (list order differs a/b)
for i in a b; do "$T" key "$i" Escape; done; sleep 2
for i in a b; do "$M" "$i" mp_lab_extf skip >/dev/null; "$M" "$i" mp_lab_goto 84 >/dev/null; done; sleep 6
for i in a b; do "$M" "$i" mp_lab_dorf tp 128,1075 >/dev/null; done; sleep 4     # stage 1 area: scene 1 starts by itself
for _ in 1 2 3 4 5 6; do for i in a b; do "$T" key "$i" e; done; sleep 1.2; done; sleep 4
for i in a b; do ( export DISPLAY=$(cat "$MISTRIA_LAB/$i/gs.display"); xdotool keydown w; sleep 1.6; xdotool keyup w ) & done; wait; sleep 5
for i in a b; do "$M" "$i" mp_lab_dorf status | head -c 200; echo; done
