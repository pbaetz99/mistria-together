#!/usr/bin/env bash
# Die neuesten Diag-Berichte (momi_mp/diag_reports) als je eine Zeile: Zeit, Rolle, Art, Mod-Version, Kurztext.
# Aufruf: diag-summary.sh [-n ANZAHL] [ORDNER]   (Standard: 20, ~/.local/share/FieldsOfMistria/momi_mp/diag_reports)
set -euo pipefail
N=20
[[ "${1:-}" == "-n" ]] && { N="${2:?Zahl fehlt}"; shift 2; }
DIR="${1:-${XDG_DATA_HOME:-$HOME/.local/share}/FieldsOfMistria/momi_mp/diag_reports}"
[[ -d "$DIR" ]] || { echo "kein Ordner: $DIR" >&2; exit 1; }
python3 -I - "$DIR" "$N" <<'PY'
import json, os, re, sys
d, n = sys.argv[1], int(sys.argv[2])
clean = lambda s: re.sub(r"[\x00-\x1f\x7f]", "?", str(s))
for f in sorted(os.listdir(d), reverse=True)[:n]:
    if not f.endswith(".json"):
        continue
    stem = f[:-5].split("-")  # yyyymmdd-HHMMSS-role-kind[-n]
    try:
        j = json.load(open(os.path.join(d, f), encoding="utf-8"))
        mod, role, kind, summ = j.get("mod", "?"), j.get("role", stem[2]), j.get("kind", stem[3]), j.get("sum", "")
        if kind == "env":  # Laptop-Zustand (S55): Smart App Control 0 aus / 1 erzwingt / 2 Auswertung, Virenschutz, Windows-Build
            summ = f"Laptop: Smart App Control {j.get('sac', '?')}, Virenschutz {j.get('av', '?')}, Build {j.get('build', '?')}"
    except Exception:
        mod, role, kind, summ = "?", stem[2] if len(stem) > 2 else "?", stem[3] if len(stem) > 3 else "?", "(nicht lesbar)"
    t = f"{stem[0][:4]}-{stem[0][4:6]}-{stem[0][6:8]} {stem[1][:2]}:{stem[1][2:4]}:{stem[1][4:6]}"
    print(clean(f"{t} {role} {kind} {mod} {summ}"))
PY
