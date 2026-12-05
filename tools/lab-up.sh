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
LAB="${MISTRIA_LAB:-$HOME/.cache/mistria-lab}"
for pair in a:host b:join; do  # Rolle setzen und prüfen; ein Klick geht verloren, wenn das Spiel noch lädt
  i="${pair%%:*}" r="${pair##*:}"
  for _ in 1 2 3; do
    grep -q "\"mode\": \"$r\"" "$LAB/$i/data/FieldsOfMistria/momi_mp/mp_control.json" 2>/dev/null && break
    "$T" role "$i" "$r"; sleep 2
  done
done
sleep 2; "$T" relay a host; sleep 1; "$T" relay b join
