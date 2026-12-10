#!/usr/bin/env bash
# Selbsttest für tools/linux/common.sh: momi_check (läuft beim Einlesen mit) und clean_momi_home mit fremden Daten.
set -euo pipefail
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME="$T" MISTRIA_SETUP_NO_SERVICE=1
. "$(dirname "$0")/../../tools/linux/common.sh"
fail() { echo "FEHLER: $1" >&2; exit 1; }

mkdir -p "$T/game" "$(dirname "$MOMI_GAME_LINK")" "$MOMI_HOME/mistria-mods"
ln -sfn "$T/game" "$MOMI_GAME_LINK"
clean_momi_home
[[ ! -e "$MOMI_HOME" && -z "$MOMI_LEFT" && -d "$T/game" ]] || fail "leeres Eigenes bleibt liegen oder Spielordner angefasst"

mkdir -p "$(dirname "$MOMI_GAME_LINK")" "$MOMI_HOME/mistria-mods/CoolTrees" "$MOMI_HOME/.config"
ln -sfn "$T/game" "$MOMI_GAME_LINK"; echo x >"$MOMI_HOME/mistria-mods/CoolTrees/manifest.json"; echo x >"$MOMI_HOME/.config/mmapi-extensions.json"
clean_momi_home
[[ -f "$MOMI_HOME/mistria-mods/CoolTrees/manifest.json" && -f "$MOMI_HOME/.config/mmapi-extensions.json" ]] || fail "fremde Daten gelöscht"
[[ ! -e "$MOMI_GAME_LINK" && -d "$T/game" && "$MOMI_LEFT" == *CoolTrees* ]] || fail "Link/Meldung falsch: $MOMI_LEFT"
echo "momi-foreign-selftest: OK"
