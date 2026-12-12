#!/usr/bin/env bash
# Einrichtung für Fields of Mistria zu zweit (Linux, z. B. Bazzite oder CachyOS). Start: bash setup.sh
# Spielstände werden nur gesichert (kopiert), nie verändert oder gelöscht. Wiederholbar, z. B. nach jedem Spiel-Update.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"
trap pause_at_end EXIT
trap 'die "Unexpected error in setup.sh, line $LINENO. Your saves are unchanged."' ERR

MOD_SRC="$HERE/Multiplayer"
RELAY_SRC="$HERE/mt-relay"
[[ -f "$MOD_SRC/manifest.json" && -f "$RELAY_SRC" ]] ||
  die '"Multiplayer" or "mt-relay" is missing in this folder. Please unzip the whole package and run setup.sh in the unzipped folder.'
VERSION=$(grep -oE '"version"[[:space:]]*:[[:space:]]*"[^"]+"' "$MOD_SRC/manifest.json" | head -n1 | sed -E 's/.*"([^"]+)"$/\1/')

printf '%sMistria Together: Setup (mod %s)%s\n' "$C_STEP" "$VERSION" "$C_END"
echo 'This takes a few minutes. Please keep this window open.'
[[ "$TEST_MODE" == 1 ]] && warn 'Test mode: systemctl is not called.'

step '1/6  Finding the game'
find_game || die 'Fields of Mistria is not installed through Steam (or has not finished downloading). Please install it and start it once first.'
assert_game_closed
ok "Found: $GAME"
[[ "$SAVE_ROOT" == "$FLATPAK_HOME"/* ]] && note 'Steam runs here as a Flatpak.'

step '2/6  Backing up your saves'
if [[ -d "$SAVE_ROOT/saves" ]]; then
  backup="$APP_DIR/backups/saves-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$APP_DIR/backups"
  cp -a "$SAVE_ROOT/saves" "$backup"
  ok "Backup is in: $backup"
else
  note 'No saves yet, nothing to back up.'
  [[ -d "$SAVE_ROOT" ]] || warn 'The game seems never to have been started here. After setup, please start it once until the title screen appears.'
fi

# update-seq.txt: die Auto-Update-Nummer dieses Pakets. Steht im Zähler des Programms (update/installed.json NEBEN dem Programm) eine
# höhere, ist ein neuerer Stand schon eingebaut: Mod und Programm bleiben (sonst stuft setup.sh still zurück), nur MOMI läuft noch
# einmal. Wie Setup.ps1: die Datei im Spiel-Datenordner zählt nie (jeder Mod kann sie schreiben und die Reparatur lahmlegen).
UPD_DIR="$SAVE_ROOT/momi_mp/update"
INST_FILE="$UPD_DIR/installed.json"
seq=$(tr -dc '0-9' <"$HERE/update-seq.txt" 2>/dev/null || true); seq=$((10#${seq:-0}))
OWN_INST="$RELAY_DIR/update/installed.json"
inst_seq=$(grep -oE '"seq"[[:space:]]*:[[:space:]]*[0-9]+' "$OWN_INST" 2>/dev/null | grep -oE '[0-9]+$' || true)
kept=""
if (( 10#${inst_seq:-0} > seq )) && [[ -f "$MOD_DEST/manifest.json" && -x "$RELAY_BIN" ]]; then
  kept=$(grep -oE '"version"[[:space:]]*:[[:space:]]*"[^"]+"' "$OWN_INST" | head -n1 | sed -E 's/.*"([^"]+)"$/\1/' || true)
  kept="${kept:-newer}"
fi

step '3/6  Putting the mod in place'
# Ein laufendes Verbindungsprogramm hält seine Datei; es startet in Schritt 6 neu.
user_systemctl stop "$UNIT_NAME" 2>/dev/null || true
mkdir -p "$RELAY_DIR/update"
rm -f "$RELAY_DIR/update/ext.json"   # Setup stellt auch das Paket neu her; ein altes Journal würde es beim nächsten Start wieder zurückrollen
# --no-ext gilt auch fürs Auto-Update: solange diese Marke liegt, baut das Relay das Paket aus dem Bündel nicht ein (wie Setup.ps1).
if [[ " $* " == *" --no-ext "* ]]; then echo no-ext > "$RELAY_DIR/update/no-ext"; else rm -f "$RELAY_DIR/update/no-ext"; fi
if [[ -n "$kept" ]]; then
  ok "A newer version is already here (mod $kept). It stays; nothing is rolled back."
  [[ " $* " == *" --no-ext "* ]] || note 'The extension package was not installed because the newer state stays.'
else
  rm -rf "$MOD_DEST"
  mkdir -p "$(dirname "$MOD_DEST")"
  cp -a "$MOD_SRC" "$MOD_DEST"
  ok 'Mod copied.'
  # Extension package (extras/): always since 5.5.5, except with --no-ext (one that is installed already then stays as it is; --ext does nothing any more,
  # old instructions still name it). A package of another name, or one the Baukasten built (BAUKASTEN.txt; its default name is the shipped one's), is never overwritten.
  EXT_SRC="$HERE/extras/MistriaTogetherExt"; EXT_DEST="$(dirname "$MOD_DEST")/MistriaTogetherExt"
  if [[ -d "$EXT_SRC" && " $* " != *" --no-ext "* ]]; then
    if [[ -d "$EXT_DEST" && ( "$(ext_name "$EXT_DEST")" != "$(ext_name "$EXT_SRC")" || -f "$EXT_DEST/BAUKASTEN.txt" ) ]]; then
      warn 'mods/MistriaTogetherExt holds a custom extension package. It stays as it is; the one in this package was not installed.'
    else
      rm -rf "$EXT_DEST"; cp -a "$EXT_SRC" "$EXT_DEST"; ok 'Extension package copied.'
    fi
  fi
fi

step '4/6  Installing the mod into the game (MOMI)'
get_momi
ok 'MOMI is here, the checksum matches.'
note 'Installing the mod ...'
run_momi
why=$(momi_why "$MOMI_LOG")
[[ -z "$why" ]] || die "Installing the mod did not work: $why
  Log: $MOMI_LOG"
ok 'Mod installed.'
while IFS= read -r id; do [[ -z $id ]] || warn "MOMI skipped the other mod '$id' (not ours; it does not fit this game version). Our mod is not affected."; done < <(momi_foreign "$(cat "$MOMI_LOG")")

step '5/6  Setting up the helper'
mkdir -p "$RELAY_DIR" "$(dirname "$UNIT_FILE")"
if [[ -n "$kept" ]]; then
  note 'The newer helper stays.'
else
  # Erst daneben, dann umbenennen: ein Absturz mittendrin lässt nie eine halbe Datei zurück.
  cp -f "$RELAY_SRC" "$RELAY_BIN.new" && chmod 755 "$RELAY_BIN.new" && mv -f "$RELAY_BIN.new" "$RELAY_BIN"
fi
# Gleiche Unit wie beim Gastgeber. Flatpak-Steam: Das Relay läuft außerhalb und findet den Spielstand-Ordner über XDG_DATA_HOME.
env_line=""
if [[ "$SAVE_ROOT" != "$HOME/.local/share/FieldsOfMistria" ]]; then
  if [[ "$SAVE_ROOT" == "$HOME"/* ]]; then env_line="Environment=XDG_DATA_HOME=%h${SAVE_ROOT#"$HOME"}"
  else env_line="Environment=XDG_DATA_HOME=$SAVE_ROOT"; fi   # XDG_DATA_HOME outside the home folder (common.sh)
  env_line="${env_line%/FieldsOfMistria}"$'\n'
fi
cat >"$UNIT_FILE" <<EOF
[Unit]
Description=Mistria Together Relay (follows the in-game mode: off/host/join)
After=network-online.target

[Service]
${env_line}ExecStartPre=/usr/bin/systemd-tmpfiles --user --create
ExecStart=%h/.local/opt/mistria-relay/mistria-relay-svc
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
EOF
ok "Service $UNIT_NAME created: it now starts at every login, invisibly in the background."

# The relay was just replaced by this package's, so installed.json must name exactly this package's update (none: delete it).
if [[ -n "$kept" ]]; then
  :  # nothing replaced: installed.json still names the newer state in place
elif (( seq > 0 )); then
  mkdir -p "$UPD_DIR"
  printf '{\n  "seq": %d,\n  "version": "%s",\n  "id": "",\n  "at": "%s"\n}\n' "$seq" "$VERSION" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$INST_FILE"
else
  rm -f "$INST_FILE"
fi

step '6/6  Starting the helper'
user_systemctl daemon-reload
user_systemctl enable --quiet "$UNIT_NAME"
user_systemctl restart "$UNIT_NAME"
if [[ "$TEST_MODE" == 1 ]]; then
  note "(Test mode) Unit file: $UNIT_FILE"
else
  sleep 2
  if systemctl --user is-active --quiet "$UNIT_NAME"; then ok 'Running.'
  else warn "The helper is not running yet. Check with: journalctl --user -u $UNIT_NAME"; fi
fi

echo
printf '%sDone. Now start Fields of Mistria through Steam: "Co-op" on the title screen.%s\n' "$C_OK" "$C_END"
echo 'After a game update, and for every new mod version, run setup.sh from the newest package again.'
