#!/usr/bin/env bash
# Test fuer tools/linux/setup-shim.sh, uninstall-shim.sh und tools/nachpatch.sh.
# Alles in einem Wegwerf-Ordner: eigenes HOME, nachgebauter Spielordner, systemctl nur als Attrappe vorn im PATH.
# Beruehrt nie das echte Spiel, Steam, den Relay-Dienst oder ~/.local/opt/mistria-relay.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)" || exit 1; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" MISTRIA_SETUP_NO_SERVICE=1 MISTRIA_IN_TERM=1 XDG_DATA_HOME= PATH="$T/bin:$PATH"
unset XDG_DATA_HOME MISTRIA_SHIM_DIR MISTRIA_EXPECTED_IMPORTS MISTRIA_SHIM_SRC MISTRIA_SHIM_DISABLE_RELAY
exec </dev/null
mkdir -p "$HOME" "$T/bin"
fails=0
check() { if "${@:2}" >/dev/null 2>&1; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
has() { grep -qF -- "$2" "$1"; }

# systemctl-Attrappe: schreibt nur mit, was gerufen wurde.
cat >"$T/bin/systemctl" <<EOS
#!/bin/sh
echo "\$*" >>"$T/systemctl.log"
EOS
chmod +x "$T/bin/systemctl"

# Spielordner nachbauen: Maybe.toml, appmanifest, Binary mit genau den erwarteten Steam-Importen (undefiniert, wie im echten ELF).
STEAM="$HOME/.local/share/Steam"; GAME="$STEAM/steamapps/common/Fields of Mistria"
mkdir -p "$GAME" "$HOME/.local/share/FieldsOfMistria/saves"
echo x >"$GAME/Maybe.toml"; echo x >"$HOME/.local/share/FieldsOfMistria/saves/slot1"
printf '"AppState"\n{\n\t"buildid"\t\t"25915137"\n\t"installdir"\t\t"Fields of Mistria"\n}\n' >"$STEAM/steamapps/appmanifest_2142790.acf"
mkgame() { # $1 = Importliste (eine je Zeile)
  { sed 's/.*/extern void &(void);/' "$1"; echo 'void *t[] = {'; sed 's/.*/&,/' "$1"; echo '0};'; } >"$T/g.c"
  gcc -shared -fPIC -o "$GAME/FieldsOfMistria" "$T/g.c"; }
grep -v '^#' "$ROOT/native/expected-imports.txt" >"$T/imports.txt"
mkgame "$T/imports.txt"

# Paket: Ladeteil und Netzteil (leere, kleine .so reichen, glibc-Obergrenze bleibt unter 2.34).
SRC="$T/pkg/shim"; mkdir -p "$SRC"
echo 'int mpnet_start(void){return 0;}' >"$T/s.c"
gcc -shared -fPIC -o "$SRC/libmpshim.so" "$T/s.c"; gcc -shared -fPIC -o "$SRC/libmpnet.so" "$T/s.c"
echo 1.0.0 >"$SRC/VERSION"
export MISTRIA_SHIM_SRC="$SRC"
SETUP="$ROOT/tools/linux/setup-shim.sh" UNINST="$ROOT/tools/linux/uninstall-shim.sh" NACH="$ROOT/tools/nachpatch.sh"
snap() { (cd "$HOME" && find . -type f -printf "%p %s %T@\n"; find . -type d | sort; find . -type f -exec sha256sum {} + | sort); }

snap >"$T/before"
:
bash "$SETUP" >"$T/out1" 2>&1
check "Ladeteil liegt da" test -f "$HOME/.local/share/momi/libmpshim.so"
check "Netzteil liegt da" test -f "$HOME/.local/share/FieldsOfMistria/momi_mp/net/mpnet-1.0.0.so"
check "net/current nennt die Fassung" has "$HOME/.local/share/FieldsOfMistria/momi_mp/net/current" 1.0.0
check "Startoption steht in der Ausgabe" has "$T/out1" 'LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}'"$HOME/.local/share/momi/libmpshim.so"'" %command%'
check "Relay-Dienst im Testmodus nicht gerufen" test ! -e "$T/systemctl.log"
check "Spielstand unveraendert" has "$HOME/.local/share/FieldsOfMistria/saves/slot1" x
snap >"$T/after1"
bash "$SETUP" >"$T/out2" 2>&1; check "zweiter Lauf endet gut" has "$T/out2" "Fast fertig"
snap >"$T/after2"
check "zweiter Lauf aendert nichts (auch keine Zeitstempel)" diff -q "$T/after1" "$T/after2"
check "zweiter Lauf nennt Startoption wieder" has "$T/out2" '%command%'

bash "$UNINST" >"$T/outu" 2>&1
check "Uninstall: Ausgangszustand (diff leer)" diff -q "$T/before" <(snap)
check "Uninstall sagt, die Startoption zu leeren" has "$T/outu" Startoption

# Relay-Dienst-Attrappe ohne Testmodus: Install schaltet ihn aus, Uninstall fasst ihn nicht an.
[[ "$(command -v systemctl)" == "$T/bin/systemctl" ]] || { echo "Attrappe nicht vorn im PATH"; exit 1; }
rm -f "$T/systemctl.log"
MISTRIA_SETUP_NO_SERVICE=0 bash "$SETUP" </dev/null >/dev/null 2>&1
check "Relay-Dienst bleibt ohne Schalter unberuehrt" test ! -e "$T/systemctl.log"
MISTRIA_SHIM_DISABLE_RELAY=1 MISTRIA_SETUP_NO_SERVICE=0 bash "$SETUP" </dev/null >/dev/null 2>&1
check "Relay-Dienst wird mit Schalter ausgeschaltet (Attrappe)" has "$T/systemctl.log" "--user disable --now mistria-relay"
MISTRIA_SETUP_NO_SERVICE=0 bash "$UNINST" </dev/null >/dev/null 2>&1
check "Uninstall nach echtem Lauf: diff leer" diff -q "$T/before" <(snap)

# Dienst laesst sich nicht ausschalten (Attrappe: disable scheitert, Unit da): Warnung statt Erfolg
bash "$UNINST" >/dev/null 2>&1
printf '#!/bin/sh\ncase "$*" in *disable*) exit 1;; esac\nexit 0\n' >"$T/bin/systemctl"
MISTRIA_SHIM_DISABLE_RELAY=1 MISTRIA_SETUP_NO_SERVICE=0 bash "$SETUP" >"$T/outr" 2>&1
check "Dienst nicht ausschaltbar: Warnung mit Handgriff" has "$T/outr" "von Hand: systemctl --user disable --now"
check "Dienst nicht ausschaltbar: kein Erfolgssatz" bash -c "! grep -q 'startet nicht mehr mit' '$T/outr'"
printf '#!/bin/sh\necho "$*" >>"%s/systemctl.log"\n' "$T" >"$T/bin/systemctl"
bash "$UNINST" >/dev/null 2>&1

# Sperre nach frueheren Abstuerzen: Setup hebt die Marker auf
MP="$HOME/.local/share/FieldsOfMistria/momi_mp"; bash "$SETUP" >/dev/null 2>&1
echo "1.0.0 2" >"$MP/net.running"; : >"$MP/shim.starting"
bash "$SETUP" >/dev/null 2>&1
check "Setup hebt Sperrmarker auf" test ! -e "$MP/net.running" -a ! -e "$MP/shim.starting"
# Symlink an current und an der Neu-Datei: nichts ausserhalb wird beschrieben
echo orig >"$T/victim"; rm -f "$MP/net/current"; ln -s "$T/victim" "$MP/net/current"
bash "$SETUP" >/dev/null 2>&1
check "current als Symlink: Ziel unberuehrt" has "$T/victim" orig
check "current danach regulaere Datei" test -f "$MP/net/current" -a ! -L "$MP/net/current"
echo mark >"$T/victim2"; echo new >"$SRC/libmpnet.so.x"; rm -f "$SRC/libmpnet.so.x"
rm -f "$MP/net/mpnet-1.0.0.so"; ln -s "$T/victim2" "$MP/net/mpnet-1.0.0.so.new"
bash "$SETUP" >/dev/null 2>&1
check "Neu-Datei als Symlink: Ziel unberuehrt" has "$T/victim2" mark
check "Netzteil danach regulaere Datei" test -f "$MP/net/mpnet-1.0.0.so" -a ! -L "$MP/net/mpnet-1.0.0.so"
bash "$UNINST" >/dev/null 2>&1; rm -f "$T/victim" "$T/victim2"
check "shim.log bleibt nach Uninstall als Diagnose" bash -c "mkdir -p '$MP'; echo l >'$MP/shim.log'; bash '$UNINST' >/dev/null 2>&1; test -f '$MP/shim.log'"
rm -rf "$MP"

# XDG_DATA_HOME gesetzt: Ladeteil und Netzteil liegen beide darunter, dort sucht auch der Ladeteil
XDG_DATA_HOME="$HOME/xdg" bash "$SETUP" >/dev/null 2>&1
check "XDG: Ladeteil unter XDG" test -f "$HOME/xdg/momi/libmpshim.so"
check "XDG: Netzteil unter XDG/FieldsOfMistria" test -f "$HOME/xdg/FieldsOfMistria/momi_mp/net/current"
XDG_DATA_HOME="$HOME/xdg" bash "$UNINST" >/dev/null 2>&1; rm -rf "$HOME/xdg"
check "XDG: Uninstall stellt Ausgang her" diff -q "$T/before" <(snap)

# Zu lange Versionsnummer (Ladeteil lehnt ab 64 Zeichen ab): Setup bricht ab
printf '%070d' 1 >"$SRC/VERSION"
bash "$SETUP" >"$T/outv" 2>&1; rc=$?
check "70-Zeichen-Fassung: Abbruch" test "$rc" != 0
check "70-Zeichen-Fassung: nichts abgelegt" diff -q "$T/before" <(snap)
echo 1.0.0 >"$SRC/VERSION"

# Importliste mit CRLF zaehlt wie ohne
sed 's/$/\r/' "$T/imports.txt" >"$T/imports-crlf.txt"
check "CRLF-Liste: Setup geht durch" env MISTRIA_EXPECTED_IMPORTS="$T/imports-crlf.txt" bash "$SETUP"
bash "$UNINST" >/dev/null 2>&1
# Liste fehlt: eigener Satz, nicht "Spieldatei fehlt"
MISTRIA_EXPECTED_IMPORTS="$T/nope" bash "$SETUP" >"$T/outl" 2>&1; rc=$?
check "fehlende Liste: Abbruch" test "$rc" != 0
check "fehlende Liste: eigener Satz" has "$T/outl" "expected-imports.txt fehlt"
check "fehlende Liste: nicht Spieldateien pruefen" bash -c "! grep -q 'Spieldateien überprüfen' '$T/outl'"
# nm fehlt (leerer PATH-Ordner mit Basiswerkzeugen ohne nm)
mkdir -p "$T/nonm"; for b in bash sh cat tr grep sed awk sort comm cmp cp mv rm mkdir dirname readlink find tail cut head uname id date stat rmdir chmod env ls; do ln -sf "$(command -v $b)" "$T/nonm/$b" 2>/dev/null; done
PATH="$T/nonm" bash "$SETUP" >"$T/outt" 2>&1; rc=$?
check "ohne nm: Abbruch mit eigenem Satz" bash -c "test $rc != 0 && grep -q 'Prüfwerkzeug' '$T/outt'"
check "ohne nm: nichts abgelegt" diff -q "$T/before" <(snap)

# Nachpatch auf installiertem Stand, Spiel unveraendert
bash "$SETUP" >/dev/null 2>&1
check "nachpatch: gleiches Spiel, nichts zu tun" bash -c "bash '$NACH' 2>&1 | grep -q 'Nichts zu tun'"
check "nachpatch nennt die Build-ID" bash -c "bash '$NACH' 2>&1 | grep -q 25915137"

# Geaendertes Spiel-Binary: ein Import weg, ein neuer dazu
{ sed 1d "$T/imports.txt"; echo SteamAPI_NeuerAufruf; } >"$T/imports2.txt"; mkgame "$T/imports2.txt"
bash "$NACH" >"$T/outn" 2>&1; rc=$?
check "nachpatch erkennt geaendertes Binary (Exit 1)" test "$rc" = 1
check "nachpatch: 'Shim neu bauen' mit Grund" has "$T/outn" "Shim neu bauen"
check "nachpatch nennt fehlenden und neuen Import" bash -c "grep -q SteamAPI_NeuerAufruf '$T/outn' && grep -q '$(sed -n 1p "$T/imports.txt")' '$T/outn'"
# Setup bricht ab und aendert nichts
bash "$UNINST" >/dev/null 2>&1; snap >"$T/b2"
bash "$SETUP" >"$T/outs" 2>&1; rc=$?
check "Setup bricht bei unbekanntem Binary ab" test "$rc" != 0
check "Abbruch mit klarem Satz" has "$T/outs" "Das hat leider nicht geklappt"
check "Abbruch nennt: nichts veraendert" has "$T/outs" "nichts verändert"
check "Abbruch laesst alles wie es war" diff -q "$T/b2" <(snap)
# Fehlende Spieldatei
rm "$GAME/FieldsOfMistria"; snap >"$T/b3"
bash "$SETUP" >"$T/outm" 2>&1; rc=$?
check "Setup bricht bei fehlender Spieldatei ab" test "$rc" != 0
check "Meldung nennt Spieldateien ueberpruefen" has "$T/outm" "Spieldateien überprüfen"
check "fehlende Spieldatei: nichts veraendert" diff -q "$T/b3" <(snap)
bash "$NACH" >"$T/outn2" 2>&1; check "nachpatch ohne Spieldatei: Exit != 0" test $? != 0

echo; [ "$fails" = 0 ] && echo "ALLE GRUEN" || { echo "$fails ROT"; exit 1; }
