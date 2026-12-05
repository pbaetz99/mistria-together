#!/usr/bin/env bash
# Beide Laborspiele frisch hochfahren: Start → Continue → Schlafen erlaubt, Debug-Agent → Rollen → Relays.
# Relays erst nach den Rollen, damit sie keine alte out.json aufgreifen.
set -euo pipefail
T="$(dirname "$0")/lab.sh"
for i in a b; do "$T" stop "$i"; done
sleep 2
for i in a b; do "$T" start "$i"; done
sleep 20
for i in a b; do "$T" key "$i" e; done; sleep 4
for i in a b; do "$T" continue "$i"; done; sleep 14
# Testgegenstände liegen schon im Spielstand; neue Gegenstände öffnen „Neu!“-Fenster, die Eingaben schlucken.
for i in a b; do
  for c in "fulfill_requirement sleep" "mmapi agent on"; do "$T" cmd "$i" "$c"; sleep 0.3; done
done
"$T" role a host; "$T" role b join
sleep 2; "$T" relay a host; sleep 1; "$T" relay b join
