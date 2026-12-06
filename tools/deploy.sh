#!/usr/bin/env bash
# Mod aus einem Checkout (Standard: dieses Repo) installieren. Standard ist das TESTLABOR: eine eigene Spielkopie unter
# ~/.cache/mistria-lab/home (MOMI sucht Spiel und Mod-Ordner relativ zu HOME, darum läuft es mit HOME=Laborordner).
# Das echte Steam-Spiel nur mit --prod. Vorher prüft tools/gmlcheck.sh alle GML-Dateien (Syntax per momi-gml-check, Funktionsaufrufe per gmlcalls.py).
# Laufende Spiele des Ziels behalten die alten Assets bis zum Neustart.
# Aufruf: deploy.sh [--prod] [checkout-pfad]
set -euo pipefail

TARGET_HOME="${MISTRIA_LAB_HOME:-$HOME/.cache/mistria-lab/home}"
if [[ "${1:-}" == --prod ]]; then TARGET_HOME="$HOME"; shift; fi
SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}/mod/"
DEST="$TARGET_HOME/mistria-mods/Multiplayer/"
GAME="$TARGET_HOME/.local/share/Steam/steamapps/common/Fields of Mistria"
MOMI="${MOMI_CLI:-$HOME/.local/opt/momi/v0.18.0/ModsOfMistriaInstaller-cli-linux}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/mistria-deploy.log"

[[ -f "${SRC}manifest.json" ]] || { echo "kein Mod unter $SRC" >&2; exit 2; }
[[ -f "$GAME/Maybe.toml" ]] || { echo "kein Spiel unter $GAME" >&2; exit 2; }
"$(dirname "$0")/gmlcheck.sh" "${SRC%/mod/}"
mkdir -p "$DEST"
rsync -a --delete "$SRC" "$DEST"
# MOMI wartet am Ende auf eine Taste und bricht mit umgeleitetem stdin ab (Exit 134) - das ist harmlos.
( cd "$(dirname "$MOMI")" && HOME="$TARGET_HOME" "$MOMI" </dev/null >"$LOG" 2>&1 ) || true

grep -E "Guessed Location|compile (gate|pass)|[Ee]rror|FAIL|mod\(s\) installed|[Ss]kipp" "$LOG" | grep -v "Console.ReadKey\|at System\." || true
if ! grep -qF "Guessed Location: $GAME" "$LOG"; then
  echo "DEPLOY FALSCHES ZIEL? MOMI hat nicht $GAME gewählt (Log: $LOG)" >&2; exit 1
fi
if grep -q "compile gate: OK" "$LOG" && grep -q "mod(s) installed" "$LOG"; then
  echo "DEPLOY OK nach $GAME (Log: $LOG)"
else
  echo "DEPLOY FEHLGESCHLAGEN (Log: $LOG)" >&2
  exit 1
fi
