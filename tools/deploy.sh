#!/usr/bin/env bash
# Mod aus einem Checkout (Standard: dieses Repo) nach ~/mistria-mods/Multiplayer kopieren und mit MOMI installieren.
# MOMI prüft dabei alle GML-Dateien (momi-gml-check) und schreibt erst danach assets.zip.
# Laufende Spiele behalten die alten Assets bis zum Neustart.
# Aufruf: deploy.sh [checkout-pfad]
set -euo pipefail

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}/mod/"
DEST="$HOME/mistria-mods/Multiplayer/"
MOMI="${MOMI_CLI:-$HOME/.local/opt/momi/v0.18.0/ModsOfMistriaInstaller-cli-linux}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/mistria-deploy.log"

[[ -f "${SRC}manifest.json" ]] || { echo "kein Mod unter $SRC" >&2; exit 2; }
"$(dirname "$0")/gmlcheck.sh" "${SRC%/mod/}"
mkdir -p "$DEST"
rsync -a --delete "$SRC" "$DEST"
# MOMI wartet am Ende auf eine Taste und bricht mit umgeleitetem stdin ab (Exit 134) - das ist harmlos.
( cd "$(dirname "$MOMI")" && "$MOMI" </dev/null >"$LOG" 2>&1 ) || true

grep -E "compile (gate|pass)|[Ee]rror|FAIL|mod\(s\) installed|[Ss]kipp" "$LOG" | grep -v "Console.ReadKey\|at System\." || true
if grep -q "compile gate: OK" "$LOG" && grep -q "mod(s) installed" "$LOG"; then
  echo "DEPLOY OK (Log: $LOG)"
else
  echo "DEPLOY FEHLGESCHLAGEN (Log: $LOG)" >&2
  exit 1
fi
