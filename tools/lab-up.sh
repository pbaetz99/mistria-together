#!/usr/bin/env bash
# Beide Laborspiele frisch hochfahren: Start → Continue → Testgegenstände → Debug-Agent → Rollen → Relays.
# Relays erst nach den Rollen, damit sie keine alte out.json aufgreifen.
set -euo pipefail
T="$(dirname "$0")/lab.sh"
for i in a b; do "$T" stop "$i"; done
sleep 2
for i in a b; do "$T" start "$i"; done
sleep 20
for i in a b; do "$T" key "$i" e; done; sleep 4
for i in a b; do "$T" continue "$i"; done; sleep 14
for i in a b; do
  for c in "add_item hoe_worn" "add_item watering_can_worn" "add_item seed_turnip 10" "add_item basic_wood 5" \
           "add_item ore_stone 5" "fulfill_requirement sleep" "mmapi agent on"; do
    "$T" cmd "$i" "$c"; sleep 0.3
  done
done
for _ in 1 2 3 4 5 6; do for i in a b; do "$T" key "$i" Escape; done; sleep 0.9; done  # „Neu!“-Fenster schließen
sleep 1; for i in a b; do "$T" key "$i" Escape; sleep 1; "$T" key "$i" Escape; done   # Journal auf/zu: sicher geschlossen
"$T" role a host; "$T" role b join
sleep 2; "$T" relay a host; sleep 1; "$T" relay b join
