#!/usr/bin/env bash
# GML-Syntaxprüfung ohne Installation: MOMIs eigener Prüfer, den die MOMI-CLI beim ersten Lauf nach ~/.net entpackt.
# Prüft nur Syntax, nicht ob Spielfunktionen existieren. Aufruf: gmlcheck.sh [checkout-pfad]
set -euo pipefail
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
CHECK="${MOMI_GML_CHECK:-$(find "$HOME/.net" -name momi-gml-check -type f -perm -u+x 2>/dev/null | head -n 1)}"
[[ -x "$CHECK" ]] || { echo "momi-gml-check nicht gefunden: MOMI-CLI einmal laufen lassen" >&2; exit 2; }
"$CHECK" files "$ROOT"/mod/gml/*.gml && echo "GML OK: $(ls "$ROOT"/mod/gml/*.gml | wc -l) Dateien"
