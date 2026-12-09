#!/usr/bin/env bash
# Packt den Erweiterungs-Baukasten nach dist/Mistria-Together-Baukasten/ (und eine .zip daneben). Nichts wird hochgeladen oder geteilt.
#   package-kit.sh [--python-embed <python-x.y.z-embed-amd64.zip>] [--gegen <spielinhalte-Ordner>]
#     --python-embed  optionales Windows-Python, das der Entwickler selbst von python.org geladen hat (wird nach werkzeuge/python entpackt)
#     --gegen         Ordner 'spielinhalte' einer Laborinstallation: bricht ab, wenn eine gepackte Datei byteweise einer Spieldatei gleicht
# Prüft vor dem Fertigmelden: kein Ordner spielinhalte, keine verbotenen Namen (check-names), kein Download-Befehl, keine Spieldatei.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KIT="$ROOT/ext-kit"
OUT="$ROOT/dist/Mistria-Together-Baukasten"
EMBED=""; GEGEN=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --python-embed) EMBED="$2"; shift 2 ;;
    --gegen) GEGEN="$2"; shift 2 ;;
    *) echo "unbekannte Option: $1" >&2; exit 2 ;;
  esac
done
[[ -d "$KIT/werkzeuge" ]] || { echo "ext-kit/werkzeuge fehlt" >&2; exit 2; }

rm -rf "$OUT" "$OUT.zip"
mkdir -p "$OUT/werkzeuge"
cp "$KIT/LIES-MICH-ZUERST.txt" "$OUT/"
cp "$KIT/ANLEITUNG.md" "$OUT/"
# ANLEITUNG.html: dieselbe Anleitung zum Doppelklicken (markdown-it-py nur hier beim Packen, nicht beim Baukasten)
python3 -I - "$KIT/ANLEITUNG.md" "$OUT/ANLEITUNG.html" <<'EOH' || { echo "markdown-it-py fehlt (pip install markdown-it-py) oder ANLEITUNG.md ist nicht lesbar" >&2; rm -rf "$OUT"; exit 2; }
import sys
from pathlib import Path
from markdown_it import MarkdownIt
kopf = ('<!DOCTYPE html><html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>Anleitung zum Mistria-Together-Baukasten</title><style>body{font:17px/1.55 system-ui,sans-serif;max-width:46em;margin:2em auto;padding:0 1em;color:#222}'
        'code,pre{background:#f3f0ea;border-radius:4px}code{padding:.1em .3em}pre{padding:.8em;overflow:auto}table{border-collapse:collapse;margin:1em 0}'
        'td,th{border:1px solid #bbb;padding:.3em .6em;vertical-align:top}h2{margin-top:2.2em;border-top:2px solid #ddd;padding-top:.6em}</style></head><body>')
html = MarkdownIt("commonmark").enable("table").render(Path(sys.argv[1]).read_text(encoding="utf-8"))
Path(sys.argv[2]).write_text(kopf + html + "</body></html>", encoding="utf-8")
EOH
cp "$KIT"/starter/*.bat "$KIT"/starter/*.sh "$OUT/"
cp -r "$KIT/werkzeuge/kit" "$OUT/werkzeuge/"
cp "$KIT/werkzeuge/baukasten.py" "$KIT/werkzeuge/selbsttest.py" "$KIT/werkzeuge/starter.ps1" "$KIT/werkzeuge/kit.json" "$OUT/werkzeuge/"
cp "$ROOT/tools/tiled_to_mistria.py" "$OUT/werkzeuge/"           # eine Quelle: der Umwandler liegt im Repo unter tools/
cp -r "$KIT/beispiel/Meine-Erweiterung" "$OUT/Beispiel-Erweiterung"
find "$OUT" -name __pycache__ -type d -prune -exec rm -rf {} +
find "$OUT" \( -name '_bau' -o -name '_weitergabe' -o -name Sicherungen -o -name spielinhalte -o -name spielinhalte.alt -o -name '.tiled-session' \) -prune -exec rm -rf {} +
if [[ -n "$EMBED" ]]; then
  [[ -f "$EMBED" ]] || { echo "Python-Archiv nicht gefunden: $EMBED" >&2; exit 2; }
  mkdir -p "$OUT/werkzeuge/python" && python3 -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$EMBED" "$OUT/werkzeuge/python"
  echo "Windows-Python eingepackt (nur unter Windows prüfbar)."
fi
chmod +x "$OUT"/*.sh
# Ein Weitergabe-Paket enthaelt nur Daten; der Einbau laeuft ueber den Baukasten des Empfaengers. Hier darf kein Einbau-Skript fuer Pakete liegen.
[[ -z "$(find "$OUT" \( -iname 'Einbauen.*' -o -iname 'einbauen.*' \) -print -quit)" ]] || { echo "SPERRE: Einbau-Skript im Paket" >&2; rm -rf "$OUT"; exit 3; }

# ---- Sperren ----
fail() { echo "SPERRE: $*" >&2; rm -rf "$OUT" "$OUT.zip"; exit 3; }
[[ -z "$(find "$OUT" -type d \( -name 'spielinhalte' -o -name 'spielinhalte.alt' \) -print -quit)" ]] || fail "im Paket liegt ein Ordner spielinhalte"
# Download-Befehle (der Baukasten lädt nichts), außer in Texten, die sagen, wo man selbst herunterlädt
if grep -rInE 'Invoke-WebRequest|Invoke-RestMethod|Start-BitsTransfer|DownloadFile|DownloadString|urllib\.request|urlopen|requests\.|curl |wget ' "$OUT" --include='*.py' --include='*.ps1' --include='*.sh' --include='*.bat' --exclude=selbsttest.py >/dev/null 2>&1; then
  grep -rInE 'Invoke-WebRequest|Invoke-RestMethod|Start-BitsTransfer|DownloadFile|DownloadString|urllib\.request|urlopen|requests\.|curl |wget ' "$OUT" --include='*.py' --include='*.ps1' --include='*.sh' --include='*.bat' --exclude=selbsttest.py | head -5 >&2
  fail "Download-Befehl im Paket"
fi
# nichts außer erwarteten Dateitypen (Skripte, Text, Tiled, Bilder; keine Programme)
bad="$(find "$OUT" -type f \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.so' -o -iname '*.gml' -o -iname '*.zip' -o -iname '*.bak' \) ! -path "$OUT/werkzeuge/python/*" -print | head -3)"
[[ -z "$bad" ]] || fail "unerwartete Dateien: $bad"
bash "$ROOT/tools/check-names.sh" all --tree "$OUT" >/dev/null || fail "tools/check-names.sh meldet verbotene Namen im Paket"
# keine Spieldatei: byteweiser Vergleich (SHA-1) mit den Prüfsummen einer geholten Laborinstallation
if [[ -n "$GEGEN" ]]; then
  [[ -f "$GEGEN/ids/pruefsummen.txt" ]] || fail "$GEGEN/ids/pruefsummen.txt fehlt"
  python3 -I - "$OUT" "$GEGEN/ids/pruefsummen.txt" <<'EOF' || fail "eine Datei des Pakets ist eine Datei des Spiels"
import hashlib, sys
from pathlib import Path
sp = {z.split("\t")[0] for z in Path(sys.argv[2]).read_text(encoding="utf-8").splitlines() if z}
treffer = [p for p in Path(sys.argv[1]).rglob("*") if p.is_file() and hashlib.sha1(p.read_bytes()).hexdigest() in sp]
for p in treffer[:5]:
    print("Spieldatei im Paket:", p, file=sys.stderr)
sys.exit(1 if treffer else 0)
EOF
  echo "Keine Datei des Pakets gleicht einer der $(wc -l < "$GEGEN/ids/pruefsummen.txt") Spieldateien (SHA-1)."
fi

# ---- Prüfsummen und stabile .zip ----
( cd "$OUT" && find . -type f ! -name PRUEFSUMMEN.txt -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sed 's# \./# #' > PRUEFSUMMEN.txt )
python3 -I - "$OUT" <<'EOF2'
import sys, zipfile
from pathlib import Path
out = Path(sys.argv[1])
with zipfile.ZipFile(str(out) + ".zip", "w", zipfile.ZIP_DEFLATED) as z:        # gleiche Reihenfolge, feste Zeit: gleiche Eingabe, gleiche .zip
    for p in sorted(out.rglob("*")):
        if p.is_file():
            zi = zipfile.ZipInfo(f"{out.name}/{p.relative_to(out).as_posix()}", (2026, 1, 1, 0, 0, 0))
            zi.external_attr = (0o755 if p.suffix in (".sh", ".py") else 0o644) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(zi, p.read_bytes())
EOF2
echo "Fertig: $OUT ($(find "$OUT" -type f | wc -l) Dateien, $(du -sh "$OUT" | cut -f1)) und $OUT.zip"
echo "Hochgeladen oder geteilt wurde nichts."
