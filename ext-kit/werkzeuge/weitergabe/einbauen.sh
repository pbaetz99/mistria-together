#!/usr/bin/env bash
# Baut die Erweiterung in dein Spiel ein (Linux). Nur Daten werden kopiert; nichts wird aus dem Internet geladen. Entfernen: bash einbauen.sh entfernen
set -euo pipefail
HIER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODUS="${1:-einbauen}"
EXT=MistriaTogetherExt
APP="$HOME/.local/share/MistriaMultiplayer"
die() { echo "  $*" >&2; exit 2; }
MODS=""
for c in "${MISTRIA_MODS:-}" "$APP/momi-home/mistria-mods" "$HOME/mistria-mods"; do
  if [[ -n "$c" && -f "$c/Multiplayer/manifest.json" ]]; then MODS="$c"; break; fi
done
[[ -n "$MODS" ]] || die "Mistria Together ist noch nicht eingerichtet (Mod-Ordner 'Multiplayer' fehlt). Richte es zuerst mit Setup ein."
MOMI="${MISTRIA_MOMI:-$APP/momi/ModsOfMistriaInstaller-cli-linux}"
[[ -x "$MOMI" ]] || die "MOMI wurde nicht gefunden. Richte zuerst Mistria Together mit Setup ein."
if [[ -z "${MISTRIA_MOMI:-}" ]] && ! sha256sum "$MOMI" | grep -q '^69fb6fb0d0a656e3fd31731b0e286bf8a1d27115a799b11270885cd821455e0e '; then
  die "MOMI hat nicht die erwartete Prüfsumme und wird nicht ausgeführt."
fi
# läuft das Spiel aus einem der üblichen Spielordner (nur dieses zählt, nicht das Spiel eines anderen Ordners)?
for pid in $(pgrep -x FieldsOfMistria || true); do
  exe="$(readlink -f "/proc/$pid/exe" 2>/dev/null || true)"
  for g in "${MISTRIA_GAME:-}" "$HOME/.local/share/Steam/steamapps/common/Fields of Mistria" "$HOME/.steam/steam/steamapps/common/Fields of Mistria" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/Fields of Mistria"; do
    if [[ -n "$g" && "$exe" == "$(readlink -f "$g" 2>/dev/null)/FieldsOfMistria" ]]; then die "Fields of Mistria läuft noch. Beende das Spiel ganz und starte dann noch einmal."; fi
  done
done
SAVES="$HOME/.local/share/FieldsOfMistria/saves"
if [[ -d "$SAVES" ]]; then
  BK="$APP/backups/saves-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$APP/backups"; cp -a "$SAVES" "$BK"; echo "  Spielstände gesichert: $BK"
fi
ZIEL="$MODS/$EXT"; SICH="$APP/ext-sicherung/$(date +%Y%m%d-%H%M%S)"
LOG="$APP/momi-log.txt"; mkdir -p "$APP"
if [[ "$MODUS" == entfernen ]]; then
  [[ -d "$ZIEL" ]] || { echo "  Die Erweiterung ist nicht eingebaut. Nichts zu tun."; exit 0; }
  mkdir -p "$SICH"; mv "$ZIEL" "$SICH/$EXT"
else
  PAKET="$HIER/paket/$EXT"
  [[ -d "$PAKET" ]] || die "Der Ordner paket fehlt. Hast du die .zip-Datei ganz entpackt?"
  # nur erlaubte Ordner und Dateitypen, keine Verknüpfungen
  while IFS= read -r -d '' f; do
    rel="${f#"$PAKET"/}"
    if [[ -L "$f" ]]; then die "Verknüpfungen sind nicht erlaubt: $rel"; fi
    case "$rel" in
      manifest.json|BAUKASTEN.txt) ;;
      animations/*|fiddle/*|mist_scripts/*|momi/*|t2/*|tiled/*)
        case "${rel,,}" in *.toml|*.png|*.tmx|*.tsx|*.mist|*.json|*.txt) ;; *) die "Unerlaubter Dateityp: $rel";; esac ;;
      *) die "Unerlaubte Datei (Programmcode gehört nicht in eine Erweiterung): $rel";;
    esac
  done < <(find "$PAKET" -mindepth 1 \( -type f -o -type l \) -print0)
  (cd "$HIER" && sha256sum --quiet -c SHA256SUMS.txt) || die "Das Paket ist beschädigt oder verändert (Prüfsumme stimmt nicht)."
  if [[ -d "$ZIEL" ]]; then mkdir -p "$SICH"; mv "$ZIEL" "$SICH/$EXT"; fi
  cp -a "$PAKET" "$ZIEL"
fi
if [[ -d "$APP/momi-home" ]]; then MOMI_HOME="$APP/momi-home"; else MOMI_HOME="$HOME"; fi
( cd "$(dirname "$MOMI")" && HOME="$MOMI_HOME" timeout 600 "$MOMI" </dev/null >"$LOG" 2>&1 ) || true
if grep -q 'compile gate: OK' "$LOG" && grep -qE '[1-9][0-9]* mod\(s\) installed' "$LOG" && ! grep -qE 'installed, [1-9][0-9]* skipped' "$LOG"; then
  if [[ "$MODUS" == entfernen ]]; then echo "  Entfernt. Die Erweiterung liegt unverändert in: $SICH"; else echo "  Eingebaut. Schalte im Spiel unter Mistria Together 'Erweiterung' ein."; fi
else
  if [[ -d "$ZIEL" ]]; then rm -rf "$ZIEL"; fi
  if [[ -d "$SICH/$EXT" ]]; then mv "$SICH/$EXT" "$ZIEL"; fi
  die "Der Einbau hat nicht geklappt. Der vorherige Stand wurde zurückgestellt. Protokoll: $LOG"
fi
