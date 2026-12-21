#!/usr/bin/env bash
# Gate for the mod folder of a product package (1.0): no lab code, no file-channel fallback, and it still compiles and links.
# Usage: gate.sh <mod folder as it ships>   (made by strip.sh). Exit 0 = clean; each finding is printed, exit 1.
set -uo pipefail
M="${1:?Aufruf: gate.sh <mod-ordner>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
bad=0
say() { echo "gate: $*" >&2; bad=1; }
# 1. no lab file (they are named by pattern, so a new one is caught too)
find "$M/gml" -maxdepth 1 \( -name 'MpLab*.gml' -o -name 'MpExtLab*.gml' \) ! -name MpLabOff.gml | grep -q . && say "Labordatei im Mod"
# 2. no lab function or debug hook defined outside the stub file
grep -rnE '^[[:space:]]*function[[:space:]]+[A-Za-z0-9_]*_lab(_|[[:space:]]*\()' "$M/gml" | grep -v '/MpLabOff.gml:' | grep -q . && say "Laborfunktion ausserhalb von MpLabOff.gml"
grep -rqE 'mmapi_debug|MT_LAB_|MP_LAB_' "$M" && say "MMAPI-Debug- oder Labormarke im Mod"
# 3. no file-channel fallback (S16b: the memory channel is the only one in 1.0)
grep -rqE 'chan_file|mp_chan_file|channel_file|mp_chan_forced_file' "$M" && say "Datei-Kanal-Rueckfall im Mod"
# 4. the stripped mod still compiles and links: syntax, and every called function exists (both game builds)
CHECK="${MOMI_GML_CHECK:-$(find "$HOME/.net" -name momi-gml-check -type f -perm -u+x 2>/dev/null | head -n 1)}"
[[ -x "$CHECK" ]] || { echo "gate: momi-gml-check nicht gefunden: MOMI-CLI einmal laufen lassen" >&2; exit 2; }
"$CHECK" files "$M"/gml/*.gml >/dev/null || say "GML-Syntax im gestrippten Mod rot"
R="$(mktemp -d)"; trap 'find "$R" -delete' EXIT
ln -s "$(cd "$M" && pwd)" "$R/mod"   # gmlcalls.py reads <root>/mod/gml
REFS="${MISTRIA_REF_DIR:-$HOME/.cache/mistria-ref}"
for b in build-25915137 build-27421739; do
  [[ -d "$REFS/$b/assets/gml" ]] || { echo "gate: Referenz $b fehlt" >&2; exit 2; }
  MISTRIA_GAME_GML="$REFS/$b/assets/gml" python3 -I "$HERE/../gmlcalls.py" "$R" >/dev/null || say "Funktionsaufruf ohne Definition im gestrippten Mod (gegen $b)"
done
exit $bad
