#!/usr/bin/env bash
# Mod aus einem Checkout (Standard: dieses Repo) installieren. Standard ist das TESTLABOR: eine eigene Spielkopie unter
# ~/.cache/mistria-lab/home (MOMI sucht Spiel und Mod-Ordner relativ zu HOME, darum läuft es mit HOME=Laborordner).
# Das echte Steam-Spiel nur mit --prod. Vorher prüft tools/gmlcheck.sh alle GML-Dateien (Syntax per momi-gml-check, Funktionsaufrufe per gmlcalls.py).
# Laufende Spiele des Ziels behalten die alten Assets bis zum Neustart.
# Das Erweiterungspaket (mod-ext/, eigener Mod-Ordner MistriaTogetherExt) gehört seit 5.5.5 zum Spiel des Hosts: mit --prod wird es standardmäßig
# mit eingebaut und erneuert, --no-ext lässt es aus (ein vorhandenes bleibt dann unberührt, sonst liessen sich damit gespeicherte Staende nicht mehr
# laden ("Invalid Save") und die Kennung wechselte still). Im Labor (ohne --prod) kommt es nur mit --ext dazu; ohne --ext wird ein vorhandener
# Ordner dort entfernt (genau der Stand eines Spielers ohne Paket).
# Aufruf: deploy.sh [--prod] [--ext] [--no-ext] [checkout-pfad]
set -euo pipefail

TARGET_HOME="${MISTRIA_LAB_HOME:-$HOME/.cache/mistria-lab/home}"
WITH_EXT=0
NO_EXT=0
PROD=0
while [[ "${1:-}" == --* ]]; do
  case "$1" in
    --prod) TARGET_HOME="$HOME"; PROD=1 ;;
    --ext) WITH_EXT=1 ;;
    --no-ext) NO_EXT=1 ;;
    *) echo "unbekannte Option $1" >&2; exit 2 ;;
  esac
  shift
done
SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}/mod/"
DEST="$TARGET_HOME/mistria-mods/Multiplayer/"
EXT_DEST="$TARGET_HOME/mistria-mods/MistriaTogetherExt/"
GAME="$TARGET_HOME/.local/share/Steam/steamapps/common/Fields of Mistria"
MOMI="${MOMI_CLI:-$HOME/.local/opt/momi/v0.18.0/ModsOfMistriaInstaller-cli-linux}"
# Ein Log je Lauf (mktemp): zwei Einbauten gleichzeitig (mehrere Spuren, ein Labor) schrieben in dieselbe Datei, kürzten sich gegenseitig die Datei,
# und der eine las ein Log mit Lücken (NUL-Bytes, Summenzeile fehlt): "FEHLGESCHLAGEN" trotz vollständigem Einbau (wahrscheinliche Ursache, nicht nachgestellt).
LOGDIR="${XDG_CACHE_HOME:-$HOME/.cache}"
find "$LOGDIR" -maxdepth 1 -name 'mistria-deploy-*.log' -mtime +7 -delete 2>/dev/null || true
LOG="$(mktemp "$LOGDIR/mistria-deploy-XXXXXX.log")"

# Erfolg wie MomiLog.Check (Relay) und Test-MomiLog (Setup): "compile gate: OK" und mindestens ein eingebauter, kein
# ausgelassener Mod. MOMI lässt einen Mod, der sich nicht übersetzen lässt, aus und meldet trotzdem "compile gate: OK".
momi_ok() {
  local line
  grep -q "compile gate: OK" <<<"$1" || return 1
  line=$(grep -oE '[0-9]+ mod\(s\) installed(, [0-9]+ skipped)?' <<<"$1" | head -n1) || true
  [[ $line =~ ^0*[1-9][0-9]*\ mod ]] && ! [[ $line =~ ,\ 0*[1-9][0-9]*\ skipped ]]
}
ext_name() {
  sed -nE 's/^[[:space:]]*name[[:space:]]*=[[:space:]]*"([a-z0-9_]{1,32})".*/\1/p' "$1/fiddle/mt_ext/paket.toml" 2>/dev/null | head -n1 || true
}
# Selbstprüfung der Regel, u. a. mit dem Log-Auszug aus dem Windows-VM-Test vom 06.12.2026.
momi_ok $'compile gate: OK\n1 mod(s) installed' && momi_ok $'compile gate: OK\n1 mod(s) installed, 0 skipped' &&
  ! momi_ok $'compile gate: OK\n0 mod(s) installed, 1 skipped' && ! momi_ok $'compile gate: OK\n0 mod(s) installed' &&
  ! momi_ok $'1 mod(s) installed' || { echo "deploy.sh: Selbstprüfung momi_ok fehlgeschlagen" >&2; exit 3; }

[[ -f "${SRC}manifest.json" ]] || { echo "kein Mod unter $SRC" >&2; exit 2; }
[[ -f "$GAME/Maybe.toml" ]] || { echo "kein Spiel unter $GAME" >&2; exit 2; }
"$(dirname "$0")/gmlcheck.sh" "${SRC%/mod/}"
mkdir -p "$DEST"
rsync -a --delete "$SRC" "$DEST"
[[ $NO_EXT == 0 || $WITH_EXT == 0 ]] || { echo "--ext und --no-ext schliessen sich aus" >&2; exit 2; }
if [[ $WITH_EXT == 1 || ( $PROD == 1 && $NO_EXT == 0 ) ]]; then
  EXT_SRC="${SRC%mod/}mod-ext/"
  [[ -f "${EXT_SRC}manifest.json" ]] || { echo "kein Erweiterungspaket unter $EXT_SRC" >&2; exit 2; }
  shipped_name=$(ext_name "$EXT_SRC")
  if [[ $PROD == 1 && -d "$EXT_DEST" &&
        ( -f "${EXT_DEST}BAUKASTEN.txt" || -z "$shipped_name" || "$(ext_name "$EXT_DEST")" != "$shipped_name" ) ]]; then
    echo "Eigenes Erweiterungspaket unter $EXT_DEST bleibt installiert."
  else
    mkdir -p "$EXT_DEST"
    rsync -a --delete "$EXT_SRC" "$EXT_DEST"
  fi
elif [[ $PROD == 0 ]]; then
  rm -rf "${EXT_DEST%/}"
fi
# MOMI wartet am Ende auf eine Taste und bricht mit umgeleitetem stdin ab (Exit 134) - das ist harmlos.
# Ohne Kernabbild und ohne die Shell-Meldung "Aborted (core dumped)": der Abbruch ist erwartet, ein Abbild ist nur Ballast.
( ulimit -c 0; cd "$(dirname "$MOMI")" && HOME="$TARGET_HOME" "$MOMI" </dev/null >"$LOG" 2>&1 ) 2>/dev/null || true

grep -E "Guessed Location|compile (gate|pass)|[Ee]rror|FAIL|mod\(s\) installed|[Ss]kipp" "$LOG" | grep -v "Console.ReadKey\|at System\." || true
if ! grep -qF "Guessed Location: $GAME" "$LOG"; then
  echo "DEPLOY FALSCHES ZIEL? MOMI hat nicht $GAME gewählt (Log: $LOG)" >&2; exit 1
fi
if momi_ok "$(cat "$LOG")"; then
  echo "DEPLOY OK nach $GAME (Log: $LOG)"
else
  echo "DEPLOY FEHLGESCHLAGEN (Log: $LOG)" >&2
  exit 1
fi
