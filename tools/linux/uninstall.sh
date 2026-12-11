#!/usr/bin/env bash
# Macht setup.sh rückgängig. Spielstände und deren Sicherungen bleiben unberührt. Start: bash uninstall.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"
trap pause_at_end EXIT
trap 'die "Unexpected error in uninstall.sh, line $LINENO."' ERR

printf '%sMistria Together: Uninstall%s\n' "$C_STEP" "$C_END"
[[ "$TEST_MODE" == 1 ]] && warn 'Test mode: systemctl is not called.'
game_found=0
if find_game; then game_found=1; assert_game_closed; fi

step '1/3  Removing the helper'
user_systemctl disable --now "$UNIT_NAME" 2>/dev/null || true
rm -f "$UNIT_FILE"
user_systemctl daemon-reload
rm -rf "$RELAY_DIR"
# Updates und installed.json; Spielstände und relay.log liegen daneben und bleiben.
if [[ "$game_found" == 1 ]]; then rm -rf "$SAVE_ROOT/momi_mp/update"; fi
ok 'Service and helper are gone.'

step '2/3  Removing the mod'
EXT_DEST="$(dirname "$MOD_DEST")/MistriaTogetherExt"   # the optional extension package, if it was copied in
if [[ -d "$EXT_DEST" ]]; then
  warn 'The extension package was installed and is removed too. Saves made with it cannot be loaded without it ("Invalid Save"). They are kept: install the package and the mod again, then they load.'
fi
rm -rf "$MOD_DEST" "$EXT_DEST"
ok 'Mod folder removed.'

step '3/3  Rebuilding the game without the mod (MOMI)'
if [[ "$game_found" == 1 ]]; then
  get_momi
  run_momi
  ok "MOMI finished (log: $MOMI_LOG)."
  note 'If the game still shows "Co-op" afterwards: Steam > right-click the game > Properties > Installed Files > Verify integrity of game files.'
  rm -rf "$APP_DIR/momi"   # die 150 MB wieder freigeben
  clean_momi_home
  [[ -z "$MOMI_LEFT" ]] || warn "Other mods or data in the private MOMI folder were left alone: $MOMI_LEFT. They are not ours and were not touched."
else
  warn 'The game was not found. If it is still installed: Steam > right-click the game > Properties > Installed Files > Verify integrity of game files.'
fi

echo
printf '%sDone. Your saves were not touched.%s\n' "$C_OK" "$C_END"
echo "The backups from before setup are still in: $APP_DIR/backups"
