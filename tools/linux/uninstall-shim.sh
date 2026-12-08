#!/usr/bin/env bash
# Macht setup-shim.sh rückgängig. Spiel, Spielstände und Steam-Einstellungen bleiben unberührt. Start: bash uninstall-shim.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"
trap pause_at_end EXIT
trap 'die "Unerwarteter Fehler in uninstall-shim.sh, Zeile $LINENO."' ERR

printf '%sFields of Mistria zu zweit: Koop-Teil entfernen%s\n' "$C_STEP" "$C_END"
if find_game; then assert_game_closed
else SAVE_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/FieldsOfMistria"; warn 'Das Spiel wurde nicht gefunden. Es werden nur die abgelegten Koop-Dateien entfernt.'; fi

step '1/2  Dateien entfernen'
MP="$SAVE_ROOT/momi_mp"
rm -f "$SHIM_DIR/libmpshim.so"
rmdir "$SHIM_DIR" 2>/dev/null || true
rm -rf "$MP/net"
rm -f "$MP/shim_state" "$MP/shim.starting" "$MP/net.running"   # shim.log bleibt als Diagnose
rmdir "$MP" 2>/dev/null || true
ok 'Ladeteil und Netzteil sind weg.'

step '2/2  Steam-Startoption'
echo '  Bitte in Steam die Startoption leeren (sonst sucht Steam die Datei vergeblich):'
echo '  Rechtsklick auf Fields of Mistria > Eigenschaften > Allgemein > Startoptionen > Feld leeren.'
echo '  Ein ausgeschaltetes altes Verbindungsprogramm schaltet setup.sh wieder ein.'

echo
printf '%sFertig. Deine Spielstände wurden nicht angefasst.%s\n' "$C_OK" "$C_END"
