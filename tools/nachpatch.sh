#!/usr/bin/env bash
# Prüft nach einem Spiel-Update, ob das Koop-Paket noch passt. Ändert nichts. Start: bash nachpatch.sh
# Ausgang 0: "Nichts zu tun". Ausgang 1: "Shim neu bauen: <Grund>". Ausgang 2: Spieldatei fehlt.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/linux/common.sh"

find_game || { echo "Fields of Mistria ist über Steam nicht installiert. Bitte zuerst installieren." >&2; exit 2; }
acf="$GAME/../../appmanifest_$STEAM_APP_ID.acf"
build=$(grep -oE '"buildid"[[:space:]]+"[0-9]+"' "$acf" 2>/dev/null | grep -oE '[0-9]+' | head -n1 || true)
echo "Spiel: $GAME (Build ${build:-unbekannt})"

rc=0; check_imports || rc=$?
if (( rc == 3 )); then
  echo "Prüfwerkzeug (nm, objdump) oder native/expected-imports.txt fehlt. Bitte binutils installieren und das Paket vollständig entpacken."; exit 2
fi
if (( rc == 2 )); then
  echo "Die Spieldatei FieldsOfMistria fehlt oder ist nicht lesbar. Bitte in Steam die Spieldateien überprüfen lassen."; exit 2
fi
if (( rc == 1 )); then
  echo "Shim neu bauen: Die Steam-Aufrufe des Spiels haben sich geändert (fehlen: ${IMPORT_MISSING:-keine}; neu: ${IMPORT_NEW:-keine})."
  exit 1
fi
if [[ -f "$SHIM_DIR/libmpshim.so" ]] && ! glibc_ok "$SHIM_DIR/libmpshim.so"; then
  echo "Shim neu bauen: libmpshim.so braucht glibc $(glibc_ceiling "$SHIM_DIR/libmpshim.so") (erlaubt bis $GLIBC_MAX)."; exit 1
fi
echo 'Nichts zu tun: Das Spiel ruft dieselben Steam-Funktionen auf wie beim Bau des Koop-Pakets.'
