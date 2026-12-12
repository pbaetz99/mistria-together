#!/usr/bin/env bash
# Invarianten-Lauf (S06, Plan 1.4): ein Befehl, grün oder rot, nach jedem Schritt.
#   I1 GML-Prüfung (tools/gmlcheck.sh)   I2 Relay-Tests (dotnet test)   I3 C-Tests (make -C native/net test tsan fuzz-smoke, sobald native/ im Zweig liegt)
#   mit --lab zusätzlich: I9 Rauchtest K1 bis K5 (Beitritt, Weltkopie einmal, Laufen, Menü, eine Szene), I4 INV-SOLO (ohne Rolle läuft kein
#   Mod-Job des Netzteils), I5 INV-NOMOD (Stand samt Beidateien lädt im Spiel ohne Mod) und die Suche nach neuen ERROR-Zeilen in den Logs beider Spiele.
# Aufruf:  tests/lab/inv.sh [--lab] [--tree <Arbeitsbaum>] [--quick] [--selftest]
#   --tree      Arbeitsbaum, der geprüft (und mit --lab ins Labor gebaut) wird; Vorgabe: der Baum, in dem dieses Skript liegt.
#   --quick     I3 nur `make test` (ohne tsan und fuzz-smoke; die zwei laufen nie in einem Messfenster).
#   --lab       braucht die Laborumgebung (MISTRIA_LAB, MISTRIA_LAB_HOME, MISTRIA_GAME, MISTRIA_LAB_PORT, MISTRIA_RELAY wie für tools/lab.sh) und
#               baut den Mod mit tools/deploy.sh ins Labor, startet beide Spiele neu (tools/lab-up.sh) und stoppt sie am Ende (nur per PID-Datei).
#               Es ändert assets.zip des Labors (INV-NOMOD, am Ende zurück, SHA-256 geprüft) und die Spielstände des Labors: vorher `diff`-fähig sichern.
#               Vorher prüft labguard.sh (Plan I6), dass alles zum Labor gehört (fünf Variablen, Spielordner im Labor, Port nicht 7777); sonst Abbruch.
#               Stirbt der Lauf hart (SIGKILL) zwischen Tausch und Rücktausch, steht in $LAB/INV-ASSETS-TAUSCH der Pfad der Kopie mit Mod: darüber assets.zip zurückkopieren.
#   --selftest  ohne Spiel: der Urteilsteil (tests/lab/test_inv_check.py).
# Ausgabe: je Fall eine Zeile PASS/FAIL/SKIP; Exit 0 nur ohne FAIL. Belege (Fotos, Logauszüge) in $INV_OUT (Vorgabe: ein neuer Ordner im Labor).
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SELF_ROOT="$(cd "$HERE/../.." && pwd)"
TREE="$SELF_ROOT" LAB_RUN=0 QUICK=0 SELFTEST=0
while (($#)); do
  case "$1" in
    --lab) LAB_RUN=1; shift ;;
    --tree) TREE="$(cd "${2:?Pfad}" && pwd)"; shift 2 ;;
    --quick) QUICK=1; shift ;;
    --selftest) SELFTEST=1; shift ;;
    *) sed -n '2,15p' "$0"; exit 2 ;;
  esac
done
IC="$HERE/inv_check.py"
FAILS=0
res() { # res PASS|FAIL|SKIP <Fall> <Text>
  printf '%s %s: %s\n' "$1" "$2" "$3"
  [[ "$1" == FAIL ]] && FAILS=$((FAILS + 1))
  return 0
}

if ((SELFTEST)); then python3 -I "$HERE/test_inv_check.py"; exit $?; fi
if ((LAB_RUN)); then source "$HERE/labguard.sh"; lab_guard || exit 2; fi # vor allem anderen: ein falsches Labor kostet sonst erst nach den Offline-Fällen den Abbruch

# --- Offline: I1 bis I3 ------------------------------------------------------------------------------------------------------
if "$TREE/tools/gmlcheck.sh" "$TREE" >/dev/null 2>&1; then res PASS I1 "gmlcheck grün"; else res FAIL I1 "gmlcheck rot: tools/gmlcheck.sh $TREE"; fi
if [[ -d "$TREE/relay" ]]; then
  if (cd "$TREE/relay" && dotnet test -c Release --nologo -v q >/dev/null 2>&1); then res PASS I2 "dotnet test grün"; else res FAIL I2 "dotnet test rot: (cd relay && dotnet test -c Release --nologo -v q)"; fi
else res SKIP I2 "kein relay/ im Baum"; fi
if [[ -f "$TREE/native/net/Makefile" ]]; then
  targets=(test tsan fuzz-smoke); ((QUICK)) && targets=(test)
  if make -C "$TREE/native/net" "${targets[@]}" >/dev/null 2>&1; then res PASS I3 "make ${targets[*]} grün"; else res FAIL I3 "make -C native/net ${targets[*]} rot"; fi
else res SKIP I3 "kein native/net im Baum"; fi

if ((!LAB_RUN)); then
  echo "Labor-Fälle (I9, I4, I5, ERROR-Zeilen) nicht gelaufen: --lab fehlt"
  ((FAILS == 0)) && echo "INV: grün (nur Offline)" || echo "INV: ROT ($FAILS)"
  exit $((FAILS > 0))
fi

# --- Labor -------------------------------------------------------------------------------------------------------------------
LAB="$MISTRIA_LAB"
T="$TREE/tools/lab.sh"
M="$TREE/tools/mmapi.py"
GAME="$MISTRIA_GAME"
OUT="${INV_OUT:-$LAB/inv-$(date +%Y%m%d-%H%M%S)}"; mkdir -p "$OUT"
FOM() { echo "$LAB/$1/data/FieldsOfMistria"; }
mm() { python3 -I "$M" "$@" 2>/dev/null | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("result")))' 2>/dev/null || true; }
now() { date +%s; }
hold() { local d; d="$(cat "$LAB/$1/gs.display")"; DISPLAY="$d" xdotool keydown "$2"; sleep "$3"; DISPLAY="$d" xdotool keyup "$2"; }
pause_of() { mm "$1" mp_lab_where | jq -r .pause 2>/dev/null; }
# Dialog (e) oder Menü (Esc) schließen, solange das Spiel pausiert; e im freien Spiel würde die Haustür öffnen.
clear_dialogs() {
  local i k
  for i in a b; do
    for k in e Escape e Escape; do
      [[ "$(pause_of "$i")" == 0 ]] && break
      "$T" key "$i" "$k" >/dev/null 2>&1; sleep 1
    done
  done
}
farm_both() { mm a mp_lab_goto_name farm >/dev/null; mm b mp_lab_goto_name farm >/dev/null; sleep 5; }
connected() { # beide Seiten verbunden: Joinerin "connected", Host mit einem Teilnehmer
  for i in a b; do
    [[ "$(jq -r '(.state == "connected") or (.peers >= 1)' "$(FOM "$i")/momi_mp/mp_status.json" 2>/dev/null)" == true ]] || return 1
  done
}
wait_connected() { local end=$(($(now) + ${1:-40})); while (($(now) < end)); do connected && return 0; sleep 2; done; return 1; }
lines() { wc -l <"$1" 2>/dev/null || echo 0; }
snapshots() { grep -c "World snapshot complete" "$LAB/b/relay.out" 2>/dev/null || echo 0; }

# Laborstand: Spiele bauen und starten. Die Zeilenzahl der Logs danach ist die Grundlinie für "neue ERROR-Zeilen"; ein ERROR schon beim Start zählt mit,
# darum die Grundlinie vor dem Start: die Logs sind je Spielstart neu, eine Zeilenzahl aus einem alten Lauf gilt nicht.
echo "Labor: Mod bauen und beide Spiele starten (dauert rund eine Minute)"
for i in a b; do "$T" stop "$i" >/dev/null 2>&1; done; sleep 3
"$TREE/tools/deploy.sh" "$TREE" >"$OUT/deploy.txt" 2>&1 || { res FAIL DEPLOY "tools/deploy.sh rot, siehe $OUT/deploy.txt"; exit 1; }
timeout 220 "$TREE/tools/lab-up.sh" >"$OUT/labup.txt" 2>&1 || { res FAIL LABUP "tools/lab-up.sh rot oder zu langsam, siehe $OUT/labup.txt"; exit 1; }
sleep 6
modlog() { ls "$(FOM "$1")"/mod_data/mistria_together/logs/*.log 2>/dev/null | head -n 1; }
scan_errors() { # scan_errors <Fall> : neue ERROR-Zeilen beider Spiele seit Laborstart: Spielprotokoll, MMAPI-Protokoll, Relay-Ausgabe (müssen da sein), Modprotokoll,
  # dazu die Fehlerzähler des Mods (mp_lab_ver). Eine fehlende Datei ist ein Fund, kein Grün.
  local i f bad="" e
  for i in a b; do
    for f in "$(FOM "$i")/log.txt" "$(FOM "$i")/mod_data/mmapi/logs/mmapi.log" "$LAB/$i/relay.out" "$(modlog "$i")"; do
      [[ -z "$f" ]] && continue
      bad+="$(python3 -I "$IC" errors "$f" 0 | sed -e '/^$/d' -e "s/^/[$i] /")"$'\n'
    done
    mm "$i" mp_lab_ver | jq -c '.errs' >"$OUT/errs-$i.json" 2>/dev/null
    e="$(python3 -I "$IC" errs "$OUT/errs-$i.json")" && true || bad+="[$i] Fehlerzähler: $e"$'\n'
  done
  bad="$(sed '/^$/d' <<<"$bad")"
  if [[ -z "$bad" ]]; then res PASS "$1" "keine neue ERROR-Zeile in Log, MMAPI-Log und Relay von a und b, Fehlerzähler des Mods leer"; else res FAIL "$1" "ERROR-Zeilen: $(head -n 3 <<<"$bad" | tr '\n' '|')"; printf '%s\n' "$bad" >"$OUT/errors.txt"; fi
}

# I9 K1: beide verbunden, Rollen stehen
clear_dialogs
if wait_connected 40 && [[ "$(mm a mp_lab_session | jq -r .role)" == host && "$(mm b mp_lab_session | jq -r .role)" == join ]]; then res PASS I9-K1 "Rollen host/join, Relays verbunden"; else res FAIL I9-K1 "nicht verbunden oder Rollen falsch"; fi
# K2: Weltkopie einmal bei einem Beitritt (b geht und tritt wieder bei), Datei mp_apply_world danach weg, adopted
farm_both
n0="$(snapshots)"; mm b mp_lab_role off >/dev/null; sleep 3; mm b mp_lab_role join >/dev/null
for _ in $(seq 20); do sleep 2; [[ ! -e "$(FOM b)/momi_mp/mp_apply_world" ]] && (($(snapshots) > n0)) && break; done
sleep 4
# Rolle off auf einem Gast-Stand zeigt seit 5.5.11 den Hinweis "This is <Host>'s co-op farm" (MpTitle.gml mt_guest_off_tick); er bleibt nach dem
# Wiederbeitritt offen und schluckt Tasten. "Back" schließt ihn, mt_guest_leave lässt sie drin (verbunden, Kopie da).
mm b mp_lab_popup no >/dev/null; sleep 1
n1=$(($(snapshots) - n0)); adopted="$(mm b mp_lab_session | jq -r .adopted)"
if ((n1 == 1)) && [[ "$adopted" == true && ! -e "$(FOM b)/momi_mp/mp_apply_world" ]]; then res PASS I9-K2 "Weltkopie genau einmal angekommen und angewendet"; else res FAIL I9-K2 "Weltkopien=$n1 adopted=$adopted apply-Datei=$([[ -e "$(FOM b)/momi_mp/mp_apply_world" ]] && echo da || echo weg)"; fi
# K3: Laufen: b geht, ihre Spur bei a wandert
x0="$(mm a mp_lab_ghost | jq -r '.ghosts[0].x')"; t0="$(mm b mp_lab_where | jq -r .tx)"
hold b d 1.5; sleep 1.5
x1="$(mm a mp_lab_ghost | jq -r '.ghosts[0].x')"; t1="$(mm b mp_lab_where | jq -r .tx)"
if [[ "$t1" != "$t0" && "$x1" != "$x0" && "$x1" != null ]]; then res PASS I9-K3 "b ging von Zelle $t0 nach $t1, ihr Abbild bei a von x $x0 nach $x1"; else res FAIL I9-K3 "b $t0 -> $t1, Abbild bei a $x0 -> $x1"; fi
# K4: Menü: Esc öffnet (Spiel pausiert), Esc schließt, kein Fehler
"$T" key b Escape >/dev/null 2>&1; sleep 2; p1="$(pause_of b)"; "$T" shot b "$OUT/k4-menu.png" >/dev/null 2>&1
"$T" key b Escape >/dev/null 2>&1; sleep 2; p2="$(pause_of b)"
if [[ "$p1" != 0 && "$p2" == 0 ]]; then res PASS I9-K4 "Menü offen (pause=$p1), wieder zu (pause=$p2), Foto k4-menu.png"; else res FAIL I9-K4 "pause offen=$p1, danach=$p2"; fi
# K5: eine Szene (TESTS.md SW9): beide auf dem Hof, a löst sie aus, beide spielen sie; überspringen mit Esc und e; danach steht sie bei beiden im Verlauf.
# (`mist run` auf a allein spielt sie nur bei a; die Joinerin steht dann nur "in a cutscene".)
sc=the_unusual_tree_pt_1
farm_both; mm a mp_lab_unsee "$sc" >/dev/null; mm b mp_lab_unsee "$sc" >/dev/null
mm a mp_lab_trigger "$sc" >/dev/null; sleep 10
"$T" shot a "$OUT/k5-scene-a.png" >/dev/null 2>&1; "$T" shot b "$OUT/k5-scene-b.png" >/dev/null 2>&1
"$T" key a Escape >/dev/null 2>&1; sleep 1; "$T" key a e >/dev/null 2>&1; sleep 10
ha="$(mm a mp_lab_scene "$sc" | jq -r .history)"; hb="$(mm b mp_lab_scene "$sc" | jq -r .history)"
if [[ "$ha" == true && "$hb" == true ]]; then res PASS I9-K5 "Szene $sc bei beiden im Verlauf, Fotos k5-scene-*.png"; else res FAIL I9-K5 "Verlauf a=$ha b=$hb"; fi
clear_dialogs; farm_both

# I4 INV-SOLO: ohne Rolle läuft kein Job der Sitzung (MpBoot.gml: nach f_role kehrt mt_frame zurück); ein Speichern in der Zeit übt den Haken save.game_saving ohne Rolle.
# (Die Beidatei schreibt der Haken auch in Solo, mit "keine Figuren": MpFarmhand.gml:989, Absicht; sie ist darum kein Solo-Kriterium.)
# b zuerst: geht der Host vor ihr aus der Sitzung, hört sie sein Tschüss und muss seit 5.5.11 zum Titel (Gast-Stand nur mit Host)
mm b mp_lab_role off >/dev/null; sleep 3; mm a mp_lab_role off >/dev/null; sleep 3
mm a mp_lab_prof on >/dev/null; mm b mp_lab_prof on >/dev/null
ow0="$(stat -c %Y "$(FOM b)/momi_mp/out.json" 2>/dev/null || echo 0)"
mm a mp_lab_save_here >/dev/null
sleep 12
mm a mp_lab_prof take >"$OUT/solo-a.json"; mm b mp_lab_prof take >"$OUT/solo-b.json"
ow1="$(stat -c %Y "$(FOM b)/momi_mp/out.json" 2>/dev/null || echo 0)"
va="$(python3 -I "$IC" solo "$OUT/solo-a.json")"; ra=$?; vb="$(python3 -I "$IC" solo "$OUT/solo-b.json")"; rb=$?
rolea="$(mm a mp_lab_session | jq -r .role)"; roleb="$(mm b mp_lab_session | jq -r .role)"
if ((ra == 0 && rb == 0)) && [[ "$ow0" == "$ow1" && "$rolea" == off && "$roleb" == off ]]; then res PASS I4-SOLO "Rolle off: nur f_chests/f_pre/f_role liefen (beide Profile mit f_role), out.json unverändert, ein Speichern in der Zeit ohne Fehler"
else res FAIL I4-SOLO "a=[$va] b=[$vb], out.json $ow0 -> $ow1, Rollen a=$rolea b=$roleb"; fi
mm a mp_lab_prof off >/dev/null; mm b mp_lab_prof off >/dev/null
mm a mp_lab_role host >/dev/null; mm b mp_lab_role join >/dev/null
wait_connected 40 || res FAIL I4-SOLO-ZURUECK "nach dem Solo-Fall nicht wieder verbunden"
mm b mp_lab_popup no >/dev/null; sleep 1 # der Gast-Hinweis aus der Rolle off (siehe K2), erst nach dem Wiederverbinden schließen: sonst geht sie zum Titel

# Beidatei für INV-NOMOD: Schalter farmhand an, Stand speichern (Hook save.game_saving schreibt sie neben den Stand); gezählt werden nur Dateien,
# die dieses Speichern angelegt hat (neuer als der Zeitstempel), danach der Schalter wieder aus (er steht sonst dauerhaft in der Konfiguration des Labors)
# Der Stand für INV-NOMOD wird im Haus gespeichert, wie das Spiel es im Bett tut: ein Stand mit save_position auf dem Hof lädt auch ohne jeden Mod nicht
# (Laborbefund 08.12.2026: derselbe Stand mit der Hausposition lädt; Hof (700, 300) und (1032, 124) beide nicht, das Spiel meldet "Invalid Save").
clear_dialogs
mm a mp_lab_goto_name home >/dev/null; sleep 5
touch "$OUT/stamp-fh"
mm a mp_lab_fh_on true >/dev/null; mm a mp_lab_save_here >/dev/null; sleep 4
fh="$(find "$(FOM a)/mod_data" -name '*.fh*.json' -newer "$OUT/stamp-fh" 2>/dev/null | wc -l)"
mm a mp_lab_fh_on false >/dev/null
scan_errors I9-ERROR
cp "$(FOM a)/log.txt" "$OUT/log-a.txt"; cp "$(FOM b)/log.txt" "$OUT/log-b.txt"

# I5 INV-NOMOD: beide Spiele aus, Beidateien und Stände hashen, assets.zip gegen die Kopie ohne Mod tauschen, Continue, zurück
for i in a b; do "$T" stop "$i" >/dev/null 2>&1; done; sleep 4
AZ="$GAME/assets.zip"; BZ="$GAME/assets.bak.zip"
if [[ ! -f "$BZ" ]]; then res SKIP I5-NOMOD "keine assets.bak.zip (Kopie ohne Mod) im Spielordner des Labors"; else
  mods_hash="$(sha256sum "$AZ" | cut -d' ' -f1)"
  cp -a --reflink=auto "$AZ" "$OUT/assets.mod.zip"
  echo "$OUT/assets.mod.zip" >"$LAB/INV-ASSETS-TAUSCH"
  restore_assets() {
    cp -a --reflink=auto "$OUT/assets.mod.zip" "$AZ"
    if [[ "$(sha256sum "$AZ" | cut -d' ' -f1)" == "$mods_hash" ]]; then rm -f "$OUT/assets.mod.zip" "$LAB/INV-ASSETS-TAUSCH"; echo "assets.zip zurück (SHA-256 gleich)"
    else echo "FEHLER: assets.zip NICHT identisch, Kopie: $OUT/assets.mod.zip"; fi
  }
  trap restore_assets EXIT
  hashes() { (cd "$(FOM a)" && find saves mod_data -type f \( -name '*.sav' -o -name '*.fh*.json' \) -print0 | sort -z | xargs -0 sha256sum); }
  hashes >"$OUT/hash-vorher.txt"
  cp -a --reflink=auto "$BZ" "$AZ"
  "$T" start a >/dev/null 2>&1; sleep 20
  "$T" shot a "$OUT/nomod-title.png" >/dev/null 2>&1
  "$T" click a 960 340 >/dev/null 2>&1; sleep 25 # Titel ohne Co-op-Eintrag: Continue liegt bei y 340 (gemessen 08.12.2026, lab.sh continue gilt mit dem Eintrag)
  "$T" shot a "$OUT/nomod-farm.png" >/dev/null 2>&1
  alive=0; kill -0 "$(cat "$LAB/a/gs.pid" 2>/dev/null)" 2>/dev/null && alive=1
  cp "$(FOM a)/log.txt" "$OUT/log-nomod.txt"
  # Kein Mod heißt: der Debug-Agent von MMAPI antwortet nicht (mit Mod antwortet er, siehe K1 bis K5); dazu das Titelfoto ohne Co-op-Eintrag.
  agent="$(mm a mp_lab_where)"
  python3 -I "$IC" loaded "$OUT/log-nomod.txt"; chk_rc=$?
  chk="Stand $([[ $chk_rc == 0 ]] && echo geladen || echo "NICHT geladen"), Debug-Agent $([[ -z "$agent" ]] && echo stumm || echo ANTWORTET)"; [[ -z "$agent" ]] || chk_rc=1
  errs="$(python3 -I "$IC" errors "$OUT/log-nomod.txt" 0)"
  "$T" stop a >/dev/null 2>&1; sleep 4
  hashes >"$OUT/hash-nachher.txt"
  restore_assets; trap - EXIT
  if ((alive)) && ((chk_rc == 0)) && [[ -z "$errs" ]] && cmp -s "$OUT/hash-vorher.txt" "$OUT/hash-nachher.txt" && ((fh > 0)); then
    res PASS I5-NOMOD "Stand mit $fh Beidatei(en) lädt im Spiel ohne Mod ($chk), Spiel lebt, Hashes von Ständen und Beidateien vorher = nachher, Fotos nomod-*.png"
  else
    res FAIL I5-NOMOD "lebt=$alive log=[$chk] errors=[$(head -n 2 <<<"$errs" | tr '\n' '|')] beidateien=$fh hashes=$(cmp -s "$OUT/hash-vorher.txt" "$OUT/hash-nachher.txt" && echo gleich || echo VERSCHIEDEN)"
  fi
fi
echo "Belege: $OUT"
((FAILS == 0)) && echo "INV: grün" || echo "INV: ROT ($FAILS)"
exit $((FAILS > 0))
