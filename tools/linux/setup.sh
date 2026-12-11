#!/usr/bin/env bash
# Einrichtung für Fields of Mistria zu zweit (Linux, z. B. Bazzite oder CachyOS). Start: bash setup.sh
# Spielstände werden nur gesichert (kopiert), nie verändert oder gelöscht. Wiederholbar, z. B. nach jedem Spiel-Update.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"
trap pause_at_end EXIT
trap 'die "Unerwarteter Fehler in setup.sh, Zeile $LINENO. Deine Spielstände sind nicht verändert."' ERR

MOD_SRC="$HERE/Multiplayer"
RELAY_SRC="$HERE/mt-relay"
[[ -f "$MOD_SRC/manifest.json" && -f "$RELAY_SRC" ]] ||
  die 'In diesem Ordner fehlen "Multiplayer" oder "mt-relay". Bitte das ganze Paket entpacken und setup.sh im entpackten Ordner starten.'
VERSION=$(grep -oE '"version"[[:space:]]*:[[:space:]]*"[^"]+"' "$MOD_SRC/manifest.json" | head -n1 | sed -E 's/.*"([^"]+)"$/\1/')

printf '%sFields of Mistria zu zweit: Einrichtung (Mod %s)%s\n' "$C_STEP" "$VERSION" "$C_END"
echo 'Das dauert ein paar Minuten. Bitte das Fenster offen lassen.'
[[ "$TEST_MODE" == 1 ]] && warn 'Testmodus: systemctl wird nicht aufgerufen.'

step '1/6  Spiel suchen'
find_game || die 'Fields of Mistria ist über Steam nicht installiert (oder noch nicht fertig geladen). Bitte zuerst installieren und einmal starten.'
assert_game_closed
ok "Gefunden: $GAME"
[[ "$SAVE_ROOT" == "$FLATPAK_HOME"/* ]] && note 'Steam läuft hier als Flatpak.'

step '2/6  Spielstände sichern'
if [[ -d "$SAVE_ROOT/saves" ]]; then
  backup="$APP_DIR/backups/saves-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$APP_DIR/backups"
  cp -a "$SAVE_ROOT/saves" "$backup"
  ok "Kopie liegt in: $backup"
else
  note 'Noch keine Spielstände vorhanden, nichts zu sichern.'
  [[ -d "$SAVE_ROOT" ]] || warn 'Das Spiel war hier wohl noch nie gestartet. Bitte nach der Einrichtung einmal starten, bis das Titelbild kommt.'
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
  kept="${kept:-neuer}"
fi

step '3/6  Mod bereitlegen'
# Ein laufendes Verbindungsprogramm hält seine Datei; es startet in Schritt 6 neu.
user_systemctl stop "$UNIT_NAME" 2>/dev/null || true
mkdir -p "$RELAY_DIR/update"
rm -f "$RELAY_DIR/update/ext.json"   # Setup stellt auch das Paket neu her; ein altes Journal würde es beim nächsten Start wieder zurückrollen
# --no-ext gilt auch fürs Auto-Update: solange diese Marke liegt, baut das Relay das Paket aus dem Bündel nicht ein (wie Setup.ps1).
if [[ " $* " == *" --no-ext "* ]]; then echo no-ext > "$RELAY_DIR/update/no-ext"; else rm -f "$RELAY_DIR/update/no-ext"; fi
if [[ -n "$kept" ]]; then
  ok "Hier ist schon eine neuere Version (Mod $kept). Sie bleibt, nichts wird zurückgestellt."
  [[ " $* " == *" --no-ext "* ]] || note 'Das Erweiterungspaket wurde nicht eingebaut, weil der neuere Stand vom automatischen Update bleibt.'
else
  rm -rf "$MOD_DEST"
  mkdir -p "$(dirname "$MOD_DEST")"
  cp -a "$MOD_SRC" "$MOD_DEST"
  ok 'Mod kopiert.'
  # Extension package (extras/): always since 5.5.5, except with --no-ext (one that is installed already then stays as it is; --ext does nothing any more,
  # old instructions still name it). A package of another name, or one the Baukasten built (BAUKASTEN.txt; its default name is the shipped one's), is never overwritten.
  EXT_SRC="$HERE/extras/MistriaTogetherExt"; EXT_DEST="$(dirname "$MOD_DEST")/MistriaTogetherExt"
  if [[ -d "$EXT_SRC" && " $* " != *" --no-ext "* ]]; then
    if [[ -d "$EXT_DEST" && ( "$(ext_name "$EXT_DEST")" != "$(ext_name "$EXT_SRC")" || -f "$EXT_DEST/BAUKASTEN.txt" ) ]]; then
      warn 'In mods/MistriaTogetherExt liegt ein eigenes Erweiterungspaket. Es bleibt, wie es ist; das mitgelieferte wurde nicht eingebaut.'
    else
      rm -rf "$EXT_DEST"; cp -a "$EXT_SRC" "$EXT_DEST"; ok 'Erweiterungspaket kopiert.'
    fi
  fi
fi

step '4/6  Mod ins Spiel einbauen (MOMI)'
get_momi
ok 'MOMI ist da, die Prüfsumme stimmt.'
note 'Baue den Mod ein ...'
run_momi
why=$(momi_why "$MOMI_LOG")
[[ -z "$why" ]] || die "Der Einbau hat nicht geklappt: $why
  Protokoll: $MOMI_LOG"
ok 'Mod eingebaut.'
while IFS= read -r id; do [[ -z $id ]] || warn "MOMI hat den fremden Mod '$id' ausgelassen (nicht von uns; er passt nicht zu dieser Spielversion). Unser Mod ist davon nicht betroffen."; done < <(momi_foreign "$(cat "$MOMI_LOG")")

step '5/6  Verbindungsprogramm einrichten'
mkdir -p "$RELAY_DIR" "$(dirname "$UNIT_FILE")"
if [[ -n "$kept" ]]; then
  note 'Das neuere Verbindungsprogramm bleibt.'
else
  # Erst daneben, dann umbenennen: ein Absturz mittendrin lässt nie eine halbe Datei zurück.
  cp -f "$RELAY_SRC" "$RELAY_BIN.new" && chmod 755 "$RELAY_BIN.new" && mv -f "$RELAY_BIN.new" "$RELAY_BIN"
fi
# Gleiche Unit wie beim Gastgeber. Flatpak-Steam: Das Relay läuft außerhalb und findet den Spielstand-Ordner über XDG_DATA_HOME.
env_line=""
if [[ "$SAVE_ROOT" != "$HOME/.local/share/FieldsOfMistria" ]]; then
  env_line="Environment=XDG_DATA_HOME=%h${SAVE_ROOT#"$HOME"}"
  env_line="${env_line%/FieldsOfMistria}"$'\n'
fi
cat >"$UNIT_FILE" <<EOF
[Unit]
Description=Mistria Together Relay (folgt dem Modus im Spiel: Off/Host/Join)
After=network-online.target

[Service]
${env_line}ExecStartPre=/usr/bin/systemd-tmpfiles --user --create
ExecStart=%h/.local/opt/mistria-relay/mistria-relay-svc
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
EOF
ok "Dienst $UNIT_NAME angelegt: startet ab jetzt bei jeder Anmeldung, unsichtbar im Hintergrund."

# The relay was just replaced by this package's, so installed.json must name exactly this package's update (none: delete it).
if [[ -n "$kept" ]]; then
  :  # nothing replaced: installed.json still names the newer state in place
elif (( seq > 0 )); then
  mkdir -p "$UPD_DIR"
  printf '{\n  "seq": %d,\n  "version": "%s",\n  "id": "",\n  "at": "%s"\n}\n' "$seq" "$VERSION" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$INST_FILE"
else
  rm -f "$INST_FILE"
fi

step '6/6  Verbindungsprogramm starten'
user_systemctl daemon-reload
user_systemctl enable --quiet "$UNIT_NAME"
user_systemctl restart "$UNIT_NAME"
if [[ "$TEST_MODE" == 1 ]]; then
  note "(Testmodus) Unit-Datei: $UNIT_FILE"
else
  sleep 2
  if systemctl --user is-active --quiet "$UNIT_NAME"; then ok 'Läuft.'
  else warn "Das Verbindungsprogramm läuft noch nicht. Nachsehen mit: journalctl --user -u $UNIT_NAME"; fi
fi

echo
printf '%sFertig. Starte jetzt Fields of Mistria über Steam: auf dem Titelbild "Co-op".%s\n' "$C_OK" "$C_END"
echo 'Nach einem Spiel-Update und für jede neue Mod-Version setup.sh aus dem neuesten Paket noch einmal starten.'
