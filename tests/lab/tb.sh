#!/usr/bin/env bash
# S56 title cases TB1-TB8 (docs: tests/lab/TESTS.md). One lab game (instance a), screenshots judged by tests/lab/tb_img.py.
# Aufruf (mit der Umgebung des Labors, z. B. source <lab>/s56-env.sh):  tests/lab/tb.sh <TB1..TB8|TB3b|all> <label>  (TB5 mit BASEDIR=<Mod ohne S56> misst den S56-Anteil richtig)
# Bilder und Protokoll: <Labor>/tb-out/<label>/ (nicht im Repo: die Fotos zeigen Spielgrafik; TB_OUT aendert den Ort). Jede Zeile "RESULT TBn PASS|FAIL ..." ist ein Befund; Exit 1, wenn einer FAIL ist.
# Nur Laborordner: schreibt die Konfiguration der Instanz a, startet und beendet nur dieses Spiel (per PID aus lab.sh).
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
LAB_SH="$HERE/tools/lab.sh"
ART="$HERE/mod/animations/UI/MistriaTogether"
IMG="python3 -I $HERE/tests/lab/tb_img.py"
L="${MISTRIA_LAB:?Umgebung des Labors fehlt}"
CFG="$L/a/data/FieldsOfMistria/mod_data/mistria_together/mistria_together.json"
MODLOG="$L/a/data/FieldsOfMistria/mod_data/mistria_together/logs/mistria_together.log"
OUT="${TB_OUT:-$L/tb-out}/${2:-run}"; mkdir -p "$OUT" "$(dirname "$MODLOG")"
FAILS=0
now() { date +%s.%N; }
res() { echo "RESULT $1 $2 $3" | tee -a "$OUT/ergebnis.txt"; [[ "$2" == PASS ]] || FAILS=$((FAILS+1)); }
cfg() { python3 -I - "$CFG" "$1" <<'PY'
import json, sys
p, v = sys.argv[1], sys.argv[2] == "true"
import os
try: d = json.load(open(p))
except OSError: d = {}   # a fresh lab has no configuration yet
os.makedirs(os.path.dirname(p), exist_ok=True); d["title_art"] = v; json.dump(d, open(p, "w"), indent=2)
PY
}
start_a() { "$LAB_SH" stop a; sleep 3; T0=$(now); "$LAB_SH" start a >/dev/null; }
stop_a() { "$LAB_SH" stop a; sleep 3; }
# shot <name> -> class and distances (file stays in $OUT)
shot() { "$LAB_SH" shot a "$OUT/$1.png" >/dev/null; $IMG classify "$OUT/$1.png" "$ART"; }
# watch <seconds> <prefix>: shots in a row; writes "<t> <class>" lines to $OUT/<prefix>.seq
watch() { : >"$OUT/$2.seq"; local end; end=$(python3 -c "print($(now)+$1)")
  while python3 -c "import sys;sys.exit(0 if $(now)<$end else 1)"; do
    local t c; t=$(python3 -c "print(round($(now)-$T0,2))"); c=$(shot "$2-last" | cut -d' ' -f1); echo "$t $c" >>"$OUT/$2.seq"
    [[ "$c" == title-art || "$c" == other ]] && [[ -n "${STOP_ON_TITLE:-}" ]] && break
  done; }
first_t() { awk -v c="$2" '$2==c {print $1; exit}' "$OUT/$1.seq"; }
last_t()  { awk -v c="$2" '$2==c {t=$1} END {print t}' "$OUT/$1.seq"; }
wait_class() { local want="$1" lim="$2" pre="$3"; local end; end=$(python3 -c "print($(now)+$lim)")  # echoes the time the class was seen, empty on timeout
  while python3 -c "import sys;sys.exit(0 if $(now)<$end else 1)"; do
    local c; c=$(shot "$pre" | cut -d' ' -f1); [[ "$c" == "$want" ]] && { python3 -c "print(round($(now)-$T0,2))"; return 0; }
  done; return 1; }
modlog_n() { wc -l <"$MODLOG" 2>/dev/null || echo 0; }

tb1() {
  cfg true; start_a; STOP_ON_TITLE=1 watch 60 tb1
  local s0 s1 t0; s0=$(first_t tb1 splash); s1=$(last_t tb1 splash); t0=$(first_t tb1 title-art)
  cp "$OUT/tb1-last.png" "$OUT/tb1-titel.png"
  local lg; lg=$($IMG logo "$OUT/tb1-titel.png" "$ART"); echo "$lg" >"$OUT/tb1-logo.txt"
  local d; d=$(python3 -c "print('%.1f' % (float('${s1:-0}')-float('${s0:-0}')))")
  echo "TB1 splash first=$s0 last=$s1 title=$t0 splash_seen=${d}s logo: $lg"
  if [[ -n "$s0" && -n "$t0" ]] && python3 -c "import sys;sys.exit(0 if float('$d')<=3.0 and float('${s0}')<float('${t0}') else 1)" \
     && python3 -c "import sys;sys.exit(0 if float('$(echo $lg | sed 's/logo_dist=\([0-9.]*\).*/\1/')')<=40 else 1)"; then res TB1 PASS "Splash dann Titel mit Logo ($d s Splash, $lg)"
  else res TB1 FAIL "kein Splash vor dem Titel mit Logo (splash=$s0 title=$t0 $lg)"; fi
  # once per start: into the world and back to the title, no second splash
  sleep 4  # the buttons take clicks only after the title has faded in
  "$LAB_SH" click a 960 342; sleep 25   # Continue (lab.sh continue aims at the game's title; the own logo moves the buttons down)
  local cw; cw=$(shot tb1b-welt | cut -d' ' -f1)
  [[ "$cw" == other ]] || { res TB1b FAIL "Continue hat das Spiel nicht betreten (Klasse $cw)"; stop_a; return; }
  python3 -I "$HERE/tools/mmapi.py" a mp_lab_to_title >/dev/null 2>&1; : >"$OUT/tb1b.seq"; local n=0 c seen_splash=0 got_title=0
  for _ in $(seq 1 40); do c=$(shot tb1b-last | cut -d' ' -f1); echo "$c" >>"$OUT/tb1b.seq"; [[ "$c" == splash ]] && seen_splash=1; [[ "$c" == title-art ]] && { got_title=1; break; }; done
  cp "$OUT/tb1b-last.png" "$OUT/tb1b-titel-nach-spiel.png"
  if [[ $got_title == 1 && $seen_splash == 0 ]]; then res TB1b PASS "zweiter Titel ohne Splash"; else res TB1b FAIL "zurueck zum Titel: title=$got_title splash=$seen_splash"; fi
  stop_a
}

tb2() { # key, click, and Shift_L (the game's own skip does not take Shift: that one proves the mod's own way)
  for how in key click shift; do
    cfg true; start_a
    local ts; ts=$(wait_class splash 60 tb2-$how-splash) || { res TB2-$how FAIL "kein Splash gesehen"; stop_a; continue; }
    local t1; t1=$(now)
    case $how in key) "$LAB_SH" key a space ;; shift) "$LAB_SH" key a Shift_L ;; *) "$LAB_SH" click a 960 700 ;; esac
    local tn; tn=$(wait_class title-art 8 tb2-$how-nachher) || { res TB2-$how FAIL "Titel kam nicht"; stop_a; continue; }
    local dt; dt=$(python3 -c "print(round($(now)-$t1,2))")
    if python3 -c "import sys;sys.exit(0 if $dt<=2.0 else 1)"; then res TB2-$how PASS "Splash beendet, Titel nach ${dt} s (Eingabe bis Titel-Bild, Bildaufnahme eingerechnet)"; else res TB2-$how FAIL "zu langsam: ${dt} s"; fi
    stop_a
  done
}

tb3() { # switch off = the game's title
  cfg false; start_a; STOP_ON_TITLE=1 watch 60 tb3
  local sp; sp=$(first_t tb3 splash); local t; t=$(first_t tb3 other)
  cp "$OUT/tb3-last.png" "$OUT/tb3-spieltitel.png"
  if [[ -z "$sp" && -n "$t" ]]; then res TB3 PASS "Schalter aus: kein Splash, Spieltitel (Bild tb3-spieltitel.png)"; else res TB3 FAIL "splash=$sp titel=$t"; fi
  stop_a; cfg true
}

tb3b() { # the switch row in Settings > Co-op: a tap writes title_art false into the configuration, a second tap true again
  cfg true; start_a
  wait_class splash 60 tb3b-s >/dev/null || true
  "$LAB_SH" key a Shift_L; wait_class title-art 10 tb3b-titel >/dev/null || { res TB3b FAIL "kein Titel"; stop_a; return; }
  "$LAB_SH" click a 960 774; sleep 2; "$LAB_SH" click a 380 918; sleep 2   # Settings, category Co-op
  export DISPLAY; DISPLAY="$(cat "$L/a/gs.display")"; xdotool mousemove 1300 600; sleep 0.3; for _ in 1 2 3 4 5 6; do xdotool click 5; sleep 0.2; done; sleep 1
  "$LAB_SH" shot a "$OUT/tb3b-1-zeile.png" >/dev/null
  local v0 v1 v2; v0=$(grep -o '"title_art": *[a-z]*' "$CFG" | grep -o '[a-z]*$')
  "$LAB_SH" click a 1010 782; sleep 2; v1=$(grep -o '"title_art": *[a-z]*' "$CFG" | grep -o '[a-z]*$'); "$LAB_SH" shot a "$OUT/tb3b-2-aus.png" >/dev/null
  "$LAB_SH" click a 1010 782; sleep 2; v2=$(grep -o '"title_art": *[a-z]*' "$CFG" | grep -o '[a-z]*$')
  echo "TB3b title_art: $v0 -> $v1 -> $v2"
  if [[ "$v0" == true && "$v1" == false && "$v2" == true ]]; then res TB3b PASS "Zeile 'Custom title screen' schreibt title_art aus und wieder an (Bilder tb3b-*.png)"; else res TB3b FAIL "$v0 $v1 $v2"; fi
  stop_a
}

tb4() { # Co-op entry and waiting page stay usable
  cfg true; : >"$MODLOG"; start_a
  wait_class splash 60 tb4-s >/dev/null || true
  "$LAB_SH" key a Shift_L; wait_class title-art 10 tb4-titel >/dev/null || { res TB4 FAIL "kein Titel"; stop_a; return; }
  cp "$OUT/tb4-titel.png" "$OUT/tb4-1-titel.png"; sleep 2
  "$LAB_SH" coop a; sleep 1.5; "$LAB_SH" shot a "$OUT/tb4-2-coop-auswahl.png" >/dev/null
  local c2; c2=$($IMG classify "$OUT/tb4-2-coop-auswahl.png" "$ART" | cut -d' ' -f1)
  "$LAB_SH" key a Return; sleep 1.5
  # no code saved: the game's text popup asks for it; type one (lab code), confirm; then the waiting page
  "$LAB_SH" type a "lab-code-q9xr-7k2m" 2>/dev/null || true; "$LAB_SH" key a Return; sleep 2; "$LAB_SH" shot a "$OUT/tb4-3-warteseite.png" >/dev/null
  local c3; c3=$($IMG classify "$OUT/tb4-3-warteseite.png" "$ART" | cut -d' ' -f1)
  "$LAB_SH" key a Escape; sleep 2; local c4; c4=$(shot tb4-4-zurueck | cut -d' ' -f1)
  echo "TB4 nach Co-op-Klick: $c2; Warteseite: $c3; nach Zurueck: $c4"
  # popup visible = the screen no longer matches the plain title; back = it does again
  if [[ "$c2" == other && "$c3" == other && "$c4" == title-art ]] && grep -q "control -> host\|control -> join" "$MODLOG"; then res TB4 PASS "Co-op-Auswahl und Warteseite oeffnen, Zurueck bringt den Titel (Bilder tb4-*.png)"
  else res TB4 FAIL "c2=$c2 c3=$c3 c4=$c4"; fi
  stop_a
}

tb6() { # a game update renames a field the title code reads: the game's own title must stay, no crash (TB6_OLD = the version without guards)
  local sim; sim=$(mktemp -d); local v ok
  for v in alt neu; do
    mkdir -p "$sim/$v"; cp -a "$HERE/mod" "$sim/$v/mod"
    [[ $v == alt ]] && git -C "$HERE" show "${TB6_OLD:-$(git -C "$HERE" log --format=%h --grep="own title screen and splash" -1)}:mod/gml/MpTitleArt.gml" >"$sim/$v/mod/gml/MpTitleArt.gml"
    sed -i 's/skip_in_progress/skip_in_progress_renamed/g' "$sim/$v/mod/gml/MpTitleArt.gml"
    XDG_CACHE_HOME="$L/cache" "$HERE/tools/deploy.sh" "$sim/$v" | tail -1
    cfg true; : >"$MODLOG"; start_a; ok=0
    for _ in $(seq 1 60); do grep -q "Co-op button inserted" "$MODLOG" 2>/dev/null && { ok=1; break; }; sleep 1; done
    sleep 3; "$LAB_SH" shot a "$OUT/tb6-$v.png" >/dev/null
    local alive=0; kill -0 "$(cat "$L/a/gs.pid")" 2>/dev/null && alive=1
    local c; c=$($IMG classify "$OUT/tb6-$v.png" "$ART" | cut -d' ' -f1)
    echo "TB6 $v: title_built=$ok alive=$alive class=$c; log: $(grep -c 'menu changed' "$MODLOG") menu-changed line(s)"
    if [[ $ok == 1 && $alive == 1 && $c == other && $(grep -c 'menu changed' "$MODLOG") -ge 1 ]]; then res TB6-$v PASS "Update-Bruch: Spieltitel mit Co-op-Knopf, Spiel laeuft"; else res TB6-$v FAIL "title_built=$ok alive=$alive class=$c"; fi
    stop_a
  done
  XDG_CACHE_HOME="$L/cache" "$HERE/tools/deploy.sh" "$HERE" | tail -1; rm -r "$sim"
}

tb7() { # the installer left a sprite out: the game's own title, the Co-op button, no crash, no error window
  local sim; sim=$(mktemp -d); local v ok
  for v in logo bg splash; do
    mkdir -p "$sim/$v"; cp -a "$HERE/mod" "$sim/$v/mod"
    rm -f "$sim/$v/mod/animations/UI/MistriaTogether/spr_mt_title_$v".*
    XDG_CACHE_HOME="$L/cache" "$HERE/tools/deploy.sh" "$sim/$v" | tail -1
    cfg true; : >"$MODLOG"; start_a; ok=0
    for _ in $(seq 1 60); do grep -q "Co-op button inserted" "$MODLOG" 2>/dev/null && { ok=1; break; }; sleep 1; done
    sleep 3; "$LAB_SH" shot a "$OUT/tb7-$v.png" >/dev/null
    local alive=0; kill -0 "$(cat "$L/a/gs.pid")" 2>/dev/null && alive=1
    local c; c=$($IMG classify "$OUT/tb7-$v.png" "$ART" | cut -d' ' -f1)
    local w; w=$(grep -c "title art: sprites missing\|title art: not used" "$MODLOG")
    echo "TB7 ohne $v: title_built=$ok alive=$alive class=$c; Mod-Protokoll $w Zeile(n) 'sprites missing/not used'"
    if [[ $ok == 1 && $alive == 1 && $c == other && $w -ge 1 ]]; then res TB7-$v PASS "Sprite $v fehlt: Spieltitel mit Co-op-Knopf, Spiel laeuft, ein Hinweis im Protokoll"; else res TB7-$v FAIL "title_built=$ok alive=$alive class=$c hinweis=$w"; fi
    stop_a
  done
  XDG_CACHE_HOME="$L/cache" "$HERE/tools/deploy.sh" "$HERE" | tail -1; rm -r "$sim"
}

# Title channel of S51 B2 with the own title on (lab_title.json, answered in lab_title_out.json; MpLab.gml): the poll runs on the title tick, which must
# keep running behind the splash and the new background. One game: role host, title host, dump, title off, role off.
tb8() {
  local D="$L/a/data/FieldsOfMistria/momi_mp"
  t8() { rm -f "$D/lab_title_out.json"; python3 -I -c 'import json,sys;a=sys.argv[2:];d={"op":a[0]}
if len(a)>1:d["a"]=a[1]
json.dump(d,open(sys.argv[1]+"/lab_title.json","w"))' "$D" "$@"
    for _ in $(seq 40); do [[ -f "$D/lab_title_out.json" ]] && { sleep 0.2; cat "$D/lab_title_out.json"; return 0; }; sleep 0.25; done; echo "no answer"; return 1; }
  cfg true; start_a
  local ts; ts=$(wait_class splash 60 tb8-splash) || { res TB8 FAIL "kein Splash gesehen"; stop_a; return; }
  local r0; r0=$(t8 dump) || true                       # asked while the splash is up
  wait_class title-art 10 tb8-titel >/dev/null || { res TB8 FAIL "kein Titel"; stop_a; return; }
  local r1 r2 r3 r4; r1=$(t8 role host) || true; r2=$(t8 title host) || true; r3=$(t8 dump) || true; sleep 1
  local c; c=$(shot tb8-nach-host | cut -d' ' -f1)
  r4=$(t8 title off) || true; t8 role off >/dev/null || true; sleep 1; local c2; c2=$(shot tb8-nach-aus | cut -d' ' -f1)
  echo "TB8 dump hinter dem Splash: $r0"; echo "TB8 title host: $r2"; echo "TB8 nach host: $c; nach aus: $c2"
  if [[ "$r0" == *'"op":"dump"'* && "$r2" == *'"op":"title"'* && "$r3" == *'"title"'* && "$r3" != *'"title":null'* && "$c" == title-art && "$c2" == title-art ]]; then
    res TB8 PASS "Titelkanal antwortet hinter dem Splash und auf dem eigenen Titel (dump, role host, title host, title off), Titel bleibt stehen"
  else res TB8 FAIL "r0=$r0 r2=$r2 r3=$r3 c=$c c2=$c2"; fi
  stop_a
}

tb5() { # load time, three runs each: no mod / mod without S56 (stab/5.5) / mod, switch off / mod, switch on with the splash skipped
  G="$L/home/.local/share/Steam/steamapps/common/Fields of Mistria"; : >"$OUT/tb5.txt"
  measure() { # $1 variant -> "<engine seconds> <title usable seconds>"
    local v="$1"; : >"$L/a/gs.out"; : >"$MODLOG"
    "$LAB_SH" stop a; sleep 3; T0=$(now); "$LAB_SH" start a >/dev/null &
    local eng="" rdy=""
    for _ in $(seq 1 1200); do
      [[ -z "$eng" ]] && grep -q "Entering main loop" "$L/a/gs.out" 2>/dev/null && eng=$(python3 -c "print(round($(now)-$T0,2))")
      if [[ "$v" == on && -z "$rdy" ]]; then "$LAB_SH" key a Shift_L >/dev/null 2>&1 & fi
      if [[ "$v" != none && -z "$rdy" ]] && grep -q "Co-op button inserted" "$MODLOG" 2>/dev/null; then rdy=$(python3 -c "print(round($(now)-$T0,2))"); fi
      [[ -n "$eng" && ( -n "$rdy" || "$v" == none ) ]] && break; sleep 0.1
    done; wait; echo "${eng:-NA} ${rdy:-NA}"; }
  runv() { for i in 1 2 3; do r=$(measure "$1"); echo "$2 $i $r" | tee -a "$OUT/tb5.txt"; done; }
  mv "$G/assets.zip" "$G/assets.mod.zip"; cp -a "$G/assets.bak.zip" "$G/assets.zip"   # the game's own, unmodded archive
  trap "[[ -f \"$G/assets.mod.zip\" ]] && mv -f \"$G/assets.mod.zip\" \"$G/assets.zip\"" EXIT   # an abort must not leave the lab without the mod
  runv none none
  mv -f "$G/assets.mod.zip" "$G/assets.zip"
  if [[ -n "${BASEDIR:-}" ]]; then  # the mod as it was before S56 (no sprites, no title code): the cost of the mod itself
    XDG_CACHE_HOME="$L/cache" "$HERE/tools/deploy.sh" "$BASEDIR" | tail -1; cfg false; runv off basemod
    XDG_CACHE_HOME="$L/cache" "$HERE/tools/deploy.sh" "$HERE" | tail -1
  fi
  cfg false; runv off off; cfg true; runv on on
  stop_a
  python3 -I - "$OUT/tb5.txt" <<'PY' | tee -a "$OUT/ergebnis.txt"
import sys, statistics as st
rows = [l.split() for l in open(sys.argv[1]) if l.strip()]
def med(v, k):
    xs = [float(r[k]) for r in rows if r[0] == v and r[k] != "NA"]
    return st.median(xs) if xs else None
m = {v: (med(v, 2), med(v, 3)) for v in ("none", "basemod", "off", "on")}
print("MEDIAN (Engine geladen s, Titel bedienbar s):", m)
# The sprites' atlas page is loaded whatever the switch says, so on-off misses it: the share of S56 is on against the mod without S56 (BASEDIR).
ref = "basemod" if m["basemod"][0] is not None and m["basemod"][1] is not None else "off"
need = (m["none"][0], m["on"][0], m[ref][0], m["on"][1], m[ref][1])
if None in need:
    print("RESULT TB5-S56 FAIL ein Messlauf ohne Wert (NA): %s" % (m,)); sys.exit(0)
d_eng, d_rdy = m["on"][0] - m[ref][0], m["on"][1] - m[ref][1]
ok = d_eng <= 1.0 and d_rdy <= 1.0
print("RESULT TB5-S56 %s S56-Anteil (Schalter an, Splash per Taste uebersprungen, gegen %s): Engine %+.2f s, bis Titel bedienbar %+.2f s (Grenze je 1 s)" % (
    "PASS" if ok else "FAIL", "Mod ohne S56" if ref == "basemod" else "Schalter aus (ohne BASEDIR: Atlas nicht erfasst)", d_eng, d_rdy))
over = m["on"][0] - m["none"][0]
base = (m["basemod"][0] - m["none"][0]) if m["basemod"][0] is not None and m["none"][0] is not None else None
print("PLANWORT TB5 (hoechstens 1 s laenger als ohne Mod): %s. Engine mit Mod und S56 an ueber ohne Mod: %+.2f s%s; Titel bedienbar ohne Mod nicht gemessen. Ursache ist das Basis-Mod; Planbesitzer entscheidet, wie das Kriterium lautet." % (
    "erfuellt" if over <= 1.0 else "NICHT erfuellt", over, ("; Mod ohne S56 allein %+.2f s" % base) if base is not None else ""))
PY
  ! grep -q 'RESULT TB5-S56 FAIL' "$OUT/ergebnis.txt" || FAILS=$((FAILS+1))
}

case "${1:-all}" in
  TB1) tb1 ;; TB2) tb2 ;; TB3) tb3 ;; TB3b) tb3b ;; TB4) tb4 ;; TB5) tb5 ;; TB6) tb6 ;; TB7) tb7 ;; TB8) tb8 ;;
  all) tb1; tb2; tb3; tb3b; tb4; tb6; tb7; tb8; tb5 ;;
  *) echo "TB1..TB8 oder all" >&2; exit 2 ;;
esac
echo "FAILS=$FAILS"; [[ $FAILS -eq 0 ]]
