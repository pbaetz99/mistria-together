#!/usr/bin/env bash
# Macht setup.sh rückgängig. Spielstände und deren Sicherungen bleiben unberührt. Start: bash uninstall.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"
trap pause_at_end EXIT
trap 'die "Unerwarteter Fehler in uninstall.sh, Zeile $LINENO."' ERR

printf '%sFields of Mistria zu zweit: Entfernen%s\n' "$C_STEP" "$C_END"
[[ "$TEST_MODE" == 1 ]] && warn 'Testmodus: systemctl wird nicht aufgerufen.'
game_found=0
if find_game; then game_found=1; assert_game_closed; fi

step '1/3  Verbindungsprogramm entfernen'
user_systemctl disable --now "$UNIT_NAME" 2>/dev/null || true
rm -f "$UNIT_FILE"
user_systemctl daemon-reload
rm -rf "$RELAY_DIR"
# Updates und installed.json; Spielstände und relay.log liegen daneben und bleiben.
if [[ "$game_found" == 1 ]]; then rm -rf "$SAVE_ROOT/momi_mp/update"; fi
ok 'Dienst und Verbindungsprogramm sind weg.'

step '2/3  Mod entfernen'
EXT_DEST="$(dirname "$MOD_DEST")/MistriaTogetherExt"   # the optional extension package, if it was copied in
if [[ -d "$EXT_DEST" ]]; then
  warn 'Das Erweiterungspaket war eingebaut und wird auch entfernt. Spielstände, die mit ihm gespeichert wurden, lassen sich ohne es nicht laden ("Invalid Save"). Sie bleiben liegen: Paket und Mod wieder einbauen, dann laden sie.'
fi
rm -rf "$MOD_DEST" "$EXT_DEST"
ok 'Mod-Ordner entfernt.'

step '3/3  Spiel ohne den Mod neu zusammensetzen (MOMI)'
if [[ "$game_found" == 1 ]]; then
  get_momi
  run_momi
  ok "MOMI ist durchgelaufen (Protokoll: $MOMI_LOG)."
  note 'Zeigt das Spiel danach noch "Co-op": Steam > Rechtsklick auf das Spiel > Eigenschaften > Installierte Dateien > Spieldateien überprüfen.'
  rm -rf "$APP_DIR/momi"   # die 150 MB wieder freigeben
  clean_momi_home
  [[ -z "$MOMI_LEFT" ]] || warn "Fremde Mods oder Daten im privaten MOMI-Ordner bleiben stehen: $MOMI_LEFT. Sie gehören nicht zu uns und wurden nicht angefasst."
else
  warn 'Das Spiel wurde nicht gefunden. Falls es noch installiert ist: Steam > Rechtsklick auf das Spiel > Eigenschaften > Installierte Dateien > Spieldateien überprüfen.'
fi

echo
printf '%sFertig. Deine Spielstände wurden nicht angefasst.%s\n' "$C_OK" "$C_END"
echo "Die Sicherungen von vor der Einrichtung liegen weiter in: $APP_DIR/backups"
