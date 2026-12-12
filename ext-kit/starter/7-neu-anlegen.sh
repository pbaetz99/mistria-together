#!/usr/bin/env bash
# neu (Linux). Sucht Python 3.11+ und ruft werkzeuge/baukasten.py auf. Ohne Angaben zeigt es die Arten und fragt nach Art und Name. Laedt nichts aus dem Internet.
export PYTHONDONTWRITEBYTECODE=1
HIER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for PY in "$HIER/werkzeuge/python/bin/python3" python3 python; do
  if command -v "$PY" >/dev/null 2>&1 && "$PY" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null; then
    if [ $# -eq 0 ]; then
      "$PY" -I -X utf8 "$HIER/werkzeuge/baukasten.py" neu "$HIER/Meine-Erweiterung"
      read -r -p "Was soll neu angelegt werden (zum Beispiel figur): " ART
      read -r -p "Name (nur a-z, 0-9 und _, zum Beispiel baecker): " NAME
      set -- "$ART" "$NAME"
    fi
    exec "$PY" -I -X utf8 "$HIER/werkzeuge/baukasten.py" neu "$HIER/Meine-Erweiterung" "$@"
  fi
done
echo "Python 3.11 oder neuer fehlt. Installiere es mit dem Paketmanager deiner Distribution (zum Beispiel 'python3')." >&2
exit 1
