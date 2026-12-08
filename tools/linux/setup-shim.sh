#!/usr/bin/env bash
# Legt Ladeteil und Netzteil für das Koop-Spiel ab und gibt die Startoption für Steam aus. Start: bash setup-shim.sh
# Ändert nichts an Spiel, Spielständen oder Steam-Einstellungen. Wiederholbar: ein zweiter Lauf ändert nichts.
# Das alte Verbindungsprogramm bleibt an, bis MISTRIA_SHIM_DISABLE_RELAY=1 gesetzt ist (erst ausliefern, wenn der Transport im Spielprozess Standard ist, S18).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"
trap pause_at_end EXIT
trap 'die "Unerwarteter Fehler in setup-shim.sh, Zeile $LINENO. Das Spiel und deine Spielstände sind nicht verändert."' ERR

printf '%sFields of Mistria zu zweit: Koop-Teil einrichten%s\n' "$C_STEP" "$C_END"
[[ "$TEST_MODE" == 1 ]] && warn 'Testmodus: systemctl wird nicht aufgerufen.'

step '1/4  Spiel suchen'
find_game || die 'Fields of Mistria ist über Steam nicht installiert (oder noch nicht fertig geladen). Bitte zuerst installieren und einmal starten.'
assert_game_closed
ok "Gefunden: $GAME"

step '2/4  Spielversion prüfen'
rc=0; check_imports || rc=$?
(( rc == 0 )) || game_import_die "$rc"
ok 'Die Spielversion passt zum Koop-Paket.'

step '3/4  Dateien ablegen'
VERSION=$(tr -d '[:space:]' <"$SHIM_SRC/VERSION" 2>/dev/null || true)
[[ -f "$SHIM_SRC/libmpshim.so" && -f "$SHIM_SRC/libmpnet.so" && "$VERSION" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$ ]] ||
  die 'Im Paket fehlt der Ordner "shim" (libmpshim.so, libmpnet.so, VERSION). Bitte das ganze Paket entpacken und im entpackten Ordner noch einmal starten. Es wurde nichts verändert.'
for f in libmpshim.so libmpnet.so; do
  glibc_ok "$SHIM_SRC/$f" || die "$f braucht eine neuere Systembibliothek als erlaubt (glibc über $GLIBC_MAX). Das Paket muss neu gebaut werden. Es wurde nichts verändert."
done
NET_DIR="$SAVE_ROOT/momi_mp/net"
put_file "$SHIM_SRC/libmpshim.so" "$SHIM_DIR/libmpshim.so"
put_file "$SHIM_SRC/libmpnet.so" "$NET_DIR/mpnet-$VERSION.so"
if [[ "$(cat "$NET_DIR/current" 2>/dev/null)" != "$VERSION" ]]; then
  rm -f "$NET_DIR/current.new"; printf '%s' "$VERSION" >"$NET_DIR/current.new" && mv -f "$NET_DIR/current.new" "$NET_DIR/current"
fi
# Neues Einrichten hebt eine Sperre nach früheren Abstürzen auf (Marker des Ladeteils).
rm -f "$SAVE_ROOT/momi_mp/net.running" "$SAVE_ROOT/momi_mp/shim.starting"
ok "Ladeteil und Netzteil $VERSION liegen bereit."

step '4/4  Altes Verbindungsprogramm ausschalten'
# Bis das Netzteil der Standardweg ist (S18), läuft Koop noch über das alte Programm: nur auf ausdrücklichen Wunsch ausschalten.
if [[ "${MISTRIA_SHIM_DISABLE_RELAY:-0}" == 1 ]]; then
  if user_systemctl disable --now "$UNIT_NAME" 2>/dev/null || ! user_systemctl cat "$UNIT_NAME" >/dev/null 2>&1; then
    ok 'Der Hintergrunddienst startet nicht mehr mit. Seine Dateien bleiben liegen.'
  else
    warn "Der Hintergrunddienst ließ sich nicht ausschalten. Bitte von Hand: systemctl --user disable --now $UNIT_NAME"
  fi
else
  ok 'Das alte Verbindungsprogramm läuft weiter. Zum Ausschalten: MISTRIA_SHIM_DISABLE_RELAY=1 bash setup-shim.sh'
fi

echo
printf '%sFast fertig. Ein Schritt bleibt in Steam:%s\n' "$C_OK" "$C_END"
echo '  Rechtsklick auf Fields of Mistria > Eigenschaften > Allgemein > Startoptionen. Dort einfügen:'
printf '\n  LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}%s/libmpshim.so" %%command%%\n\n' "$SHIM_DIR"
echo 'Läuft Koop nach einem Spiel-Update nicht mehr, hilft: bash tools/nachpatch.sh'
