#!/usr/bin/env bash
# Variant B of the example package: the SAME GML, changed tables. make.sh <new-dest-dir> writes a copy of mod-ext with the changes below (the directory must not exist yet).
# Used by the lab case "ext-kit generality" (tests/lab/runs/2026-12-09-ext-kit-mod.md): with MISTRIA_LAB_HOME set,
#   rsync -a --delete <dest-dir>/ "$MISTRIA_LAB_HOME/mistria-mods/MistriaTogetherExt/"
set -euo pipefail
src="$(cd "$(dirname "$0")/../../.." && pwd)/mod-ext"
dest="${1:?destination directory}"
[[ ! -e $dest ]] || { echo "$dest exists already" >&2; exit 2; }
cp -a "$src" "$dest"
t="$dest/fiddle/mt_ext"
python3 -I - "$t" <<'PY'
import sys
t = sys.argv[1]
def sub(f, old, new):
    p = f"{t}/{f}"; s = open(p).read()
    if old not in s: raise SystemExit(f"{f}: '{old}' not found")
    open(p, "w").write(s.replace(old, new, 1))
sub("paket.toml", 'name = "slice1"', 'name = "variantb"')
# shops: the Grocer opens late, the Smith all day
sub("laeden.toml", "von = 8\n\tbis = 18", "von = 11\n\tbis = 12")
sub("laeden.toml", "von = 10\n\tbis = 16", "von = 8\n\tbis = 23")
# doors: a new door in the village back to town
open(f"{t}/tueren.toml", "a").write('''
[zurueck]
	ort = "zz_mt_dorf"
	punkt = "szene_ankunft_1"
	dx = 0
	dy = 0
	ziel = "town"
	richtung = "down"
	ankunft = "unten"
	breite = 2
	hoehe = 1
''')
# figures: the Site Lead stays at the pond all day, other heart text
sub("figuren.toml", '''plan = [{ ab = 6, punkt = "figur_bau_haus", innen = true }, { ab = 8, punkt = "figur_bau_stand" }, { ab = 12, punkt = "figur_bau_platz", weg = ["weg_bau_1"] }, { ab = 17, punkt = "figur_bau_stand", weg = ["weg_bau_1"] }, { ab = 21, punkt = "figur_bau_haus", innen = true }]''',
    '''plan = [{ ab = 6, punkt = "figur_kraemer_teich" }]''')
sub("figuren.toml", 'text_herzen = "Placeholder: {name} {hp}/{max} (+{pts})"', 'text_herzen = "Variant B: {name} {hp}/{max} (+{pts})"')
# world: fewer monsters and herbs, one bird perch, other music
sub("welt.toml", "anzahl = 6", "anzahl = 3")
sub("welt.toml", 'monster_"\n\tanzahl = 2', 'monster_"\n\tanzahl = 1')
sub("welt.toml", 'vogel_"\n\tanzahl = 2', 'vogel_"\n\tanzahl = 1')
sub("musik.toml", 'spur = "Music/Location Tracks/Bathhouse"', 'spur = "Music/Location Tracks/Player Home Day"')
# story: other texts of the goal and the box
sub("story.toml", 'text = "Greeted {n} of {max}"', 'text = "Variant B: greeted {n} of {max}"')
sub("story.toml", 'titel = "Placeholder: Road repair"', 'titel = "Variant B: road"')
PY
echo "variant B written to $dest"
