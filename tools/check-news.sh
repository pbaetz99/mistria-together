#!/usr/bin/env bash
# Prüft das "What's new"-Fenster (mod/fiddle/mt_locale/eng.toml: news_for, news_title, news_text) vor dem Release.
# Aufruf: check-news.sh [checkout]   |   check-news.sh --selftest
# MT_NEWS_QUIET=1: stiller Hotfix, news_for darf eine ältere Version sein (Spielerinnen sehen dann den Text der Vorversion).
set -euo pipefail
if [[ "${1:-}" == --selftest ]]; then
  T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
  mkdir -p "$T/good/mod/fiddle/mt_locale" "$T/bad/mod/fiddle/mt_locale"
  for d in good bad; do echo '{"version":"1.2.3"}' >"$T/$d/mod/manifest.json"; done
  printf 'news_title = "What'"'"'s new in {}"\nnews_for = "1.2.3"\nnews_text = "- One thing you can see.\\n- Another thing, also visible."\n' >"$T/good/mod/fiddle/mt_locale/eng.toml"
  printf 'news_title = "What'"'"'s new in {}"\nnews_for = "1.2.2"\nnews_text = "- Relay hash fixed."\n' >"$T/bad/mod/fiddle/mt_locale/eng.toml"
  "$0" "$T/good" >/dev/null || { echo "selftest: gutes Beispiel fiel durch" >&2; exit 1; }
  if "$0" "$T/bad" >/dev/null 2>&1; then echo "selftest: schlechtes Beispiel ging durch" >&2; exit 1; fi
  MT_NEWS_QUIET=1 "$0" "$T/bad" >/dev/null 2>&1 && { echo "selftest: Interna und ein Punkt zu wenig müssen auch still scheitern" >&2; exit 1; }
  echo "check-news selftest OK"; exit 0
fi
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
python3 -I - "$ROOT" <<'PY'
import json, os, re, sys, tomllib
root = sys.argv[1]
MAX_POINTS, MIN_POINTS = 6, 2
LINE_CHARS, MAX_LINES = 29, 11   # shortcut: about 28 characters fit a line of the 180 px popup (lab shots 10.12.2026); 11 lines still fit the 240-row canvas. Pixel widths differ per letter, so this only approximates
TITLE_MAX = 24                   # shortcut: not measured at the limit; "What's new in 5.5.5" is 19
INTERNAL = re.compile(r"\b(relay|bundle|seq|hash|journal|momi|tflow|commit|sync)", re.I)
loc = tomllib.load(open(os.path.join(root, "mod/fiddle/mt_locale/eng.toml"), "rb"))
ver = json.load(open(os.path.join(root, "mod/manifest.json")))["version"]
err = []
news_for, text, title = loc.get("news_for"), loc.get("news_text"), loc.get("news_title", "")
if not isinstance(news_for, str) or not isinstance(text, str) or not text.strip():
    sys.exit("news_for oder news_text fehlt oder ist leer in eng.toml")
if news_for != ver:
    if os.environ.get("MT_NEWS_QUIET") == "1":
        print(f"kein Fenster für {ver}, Spielerinnen sehen weiter den Text von {news_for}")
    else:
        err.append(f"news_for ({news_for}) passt nicht zu manifest.json ({ver}); stiller Hotfix nur mit MT_NEWS_QUIET=1")
points = text.split("\n")
if not MIN_POINTS <= len(points) <= MAX_POINTS:
    err.append(f"{len(points)} Punkte, erlaubt sind {MIN_POINTS} bis {MAX_POINTS}")
lines = 0
for p in points:
    if not p.startswith("- "):
        err.append(f"Punkt beginnt nicht mit '- ': {p[:30]!r}")
    if not re.fullmatch(r"[ -~]*", p) or re.search(r"[{}\[\]<>\\]", p):
        err.append(f"unerlaubtes Zeichen in: {p[:30]!r}")
    cur = 0; n = 1
    for w in p.split():
        if cur and cur + 1 + len(w) > LINE_CHARS: n += 1; cur = len(w)
        else: cur += (1 if cur else 0) + len(w)
    lines += n
if lines > MAX_LINES:
    err.append(f"{lines} Zeilen bei {LINE_CHARS} Zeichen je Zeile, erlaubt sind {MAX_LINES}")
if len(title.replace("{}", news_for)) > TITLE_MAX:
    err.append(f"Titel zu lang für eine Zeile (mehr als {TITLE_MAX} Zeichen)")
m = INTERNAL.search(text)
if m:
    err.append(f"Interna im Text: {m.group(0)!r}")
if err:
    sys.exit("check-news: " + "\n  ".join(err))
print(f"check-news OK: {news_for}, {len(points)} Punkte, {lines} Zeilen")
PY
