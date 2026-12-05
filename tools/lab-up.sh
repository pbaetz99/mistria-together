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
  for c in "fulfill_requirement sleep"; do "$T" cmd "$i" "$c"; sleep 0.3; done
done
M="$(dirname "$0")/mmapi.py"
for pair in a:host b:join; do  # Rolle über den Debug-Agenten setzen (Klicks landen sonst in offenen Menüs)
  i="${pair%%:*}" r="${pair##*:}"
  for _ in 1 2 3; do python3 -I "$M" "$i" mp_lab_role "$r" | grep -q "\"result\": \"$r\"" && break; sleep 3; done
done
sleep 2; "$T" relay a host; sleep 1; "$T" relay b join
