#!/usr/bin/env bash
# Baut eine Erweiterung ein, die dir jemand geschickt hat: erweiterung-vom-partner-einbauen.sh <Pfad zur .zip>. Laedt nichts aus dem Internet.
export PYTHONDONTWRITEBYTECODE=1
HIER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZIP="${1:-}"
if [ -z "$ZIP" ]; then read -r -p "Pfad der .zip-Datei (Datei hierher ziehen oder einfuegen): " ZIP; fi
ZIP="${ZIP%\'}"; ZIP="${ZIP#\'}"
for PY in "$HIER/werkzeuge/python/bin/python3" python3 python; do
  if command -v "$PY" >/dev/null 2>&1 && "$PY" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null; then
    exec "$PY" -I -X utf8 "$HIER/werkzeuge/baukasten.py" einbauen "$HIER/Meine-Erweiterung" --paket "$ZIP"
  fi
done
echo "Python 3.11 oder neuer fehlt. Installiere es mit dem Paketmanager deiner Distribution (zum Beispiel 'python3')." >&2
exit 1
