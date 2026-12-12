# Gemeinsame Teile von setup.sh und uninstall.sh (Linux). Wird nur eingelesen, nie selbst gestartet.
# Ändert nichts außerhalb des Benutzerkontos: kein sudo, keine Firewall, keine Steam-Einstellungen.
# Testmodus: MISTRIA_SETUP_NO_SERVICE=1 ruft systemctl nie auf (die Unit-Datei wird nur geschrieben) und öffnet kein
# Terminalfenster. Zusammen mit HOME=<Laborordner> bleibt so alles im Labor.
# shellcheck shell=bash

STEAM_APP_ID=2142790
# Offizieller Release von Garethp/Mods-of-Mistria-Installer, Linux-CLI. Hash laut GitHub-API (asset.digest), wie Common.ps1.
MOMI_ASSET=ModsOfMistriaInstaller-cli-linux
MOMI_URL="https://github.com/Garethp/Mods-of-Mistria-Installer/releases/download/v0.18.0/$MOMI_ASSET"
MOMI_SHA256=69fb6fb0d0a656e3fd31731b0e286bf8a1d27115a799b11270885cd821455e0e

APP_DIR="$HOME/.local/share/MistriaMultiplayer"   # MOMI, Protokoll, Sicherungen (wie %LOCALAPPDATA%\MistriaMultiplayer)
RELAY_DIR="$HOME/.local/opt/mistria-relay"         # wie beim Gastgeber
RELAY_BIN="$RELAY_DIR/mistria-relay-svc"
UNIT_NAME=mistria-relay
UNIT_FILE="$HOME/.config/systemd/user/$UNIT_NAME.service"
FLATPAK_HOME="$HOME/.var/app/com.valvesoftware.Steam"
# MOMI sucht das Spiel nur an festen Orten unter HOME (keine Flatpak-, keine Zusatz-Bibliotheken) und die Mods in
# HOME/mistria-mods. Darum läuft es mit diesem HOME, in dem der übliche Steam-Pfad auf den gefundenen Spielordner zeigt.
MOMI_HOME="$APP_DIR/momi-home"
MOMI_GAME_LINK="$MOMI_HOME/.local/share/Steam/steamapps/common/Fields of Mistria"
MOD_DEST="$MOMI_HOME/mistria-mods/Multiplayer"
TEST_MODE="${MISTRIA_SETUP_NO_SERVICE:-0}"

if [[ -t 1 ]]; then C_STEP=$'\e[36m' C_OK=$'\e[32m' C_WARN=$'\e[33m' C_ERR=$'\e[31m' C_END=$'\e[0m'
else C_STEP='' C_OK='' C_WARN='' C_ERR='' C_END=''; fi
step() { printf '\n%s%s%s\n' "$C_STEP" "$1" "$C_END"; }
ok()   { printf '  %s%s%s\n' "$C_OK" "$1" "$C_END"; }
note() { printf '  %s\n' "$1"; }
warn() { printf '  %s%s%s\n' "$C_WARN" "$1" "$C_END"; }
die()  { printf '\n%sDas hat leider nicht geklappt: %s%s\n' "$C_ERR" "$1" "$C_END"; exit 1; }

# Per Doppelklick oder "Ausführen" gestartet: in einem Terminalfenster neu starten, damit die Meldungen zu sehen sind.
open_terminal() {
  [[ -t 1 || -n "${MISTRIA_IN_TERM:-}" || "$TEST_MODE" == 1 ]] && return 0
  export MISTRIA_IN_TERM=1
  local t
  for t in konsole ptyxis gnome-terminal xterm; do
    command -v "$t" >/dev/null || continue
    case "$t" in
      konsole|xterm) exec "$t" -e bash "$@" ;;
      *) exec "$t" -- bash "$@" ;;
    esac
  done
}
# Im eigenen Fenster: offen lassen, bis Enter gedrückt wird.
pause_at_end() { [[ -n "${MISTRIA_IN_TERM:-}" ]] && read -rp $'\nEnter drücken zum Schließen ... ' _ || true; }

# Setzt GAME (Spielordner) und SAVE_ROOT (Ordner FieldsOfMistria mit saves/ und momi_mp/). Sucht in den Steam-Ordnern
# (nativ und Flatpak) und in allen Bibliotheken aus deren libraryfolders.vdf, wie Find-GameDir in Common.ps1.
find_game() {
  local root lib dir acf
  for root in "$HOME/.local/share/Steam" "$HOME/.steam/steam" "$FLATPAK_HOME/.local/share/Steam"; do
    local libs=("$root")
    if [[ -f "$root/steamapps/libraryfolders.vdf" ]]; then
      while IFS= read -r lib; do libs+=("$lib"); done < <(
        grep -oE '"path"[[:space:]]+"[^"]+"' "$root/steamapps/libraryfolders.vdf" | sed -E 's/^"path"[[:space:]]+"(.*)"$/\1/')
    fi
    for lib in "${libs[@]}"; do
      dir="Fields of Mistria"
      acf="$lib/steamapps/appmanifest_$STEAM_APP_ID.acf"
      if [[ -f "$acf" ]] && grep -qE '"installdir"[[:space:]]+"[^"/\\]+"' "$acf"; then
        dir=$(grep -oE '"installdir"[[:space:]]+"[^"/\\]+"' "$acf" | head -n1 | sed -E 's/.*"([^"]+)"$/\1/')
      fi
      [[ -f "$lib/steamapps/common/$dir/Maybe.toml" ]] || continue
      GAME="$lib/steamapps/common/$dir"
      # Flatpak-Steam: Das Spiel sieht dort ~/.var/app/com.valvesoftware.Steam als HOME, die Spielstände liegen also darunter.
      if [[ "$root" == "$FLATPAK_HOME"/* ]]; then SAVE_ROOT="$FLATPAK_HOME/.local/share/FieldsOfMistria"; [[ -n "${MISTRIA_SHIM_DIR:-}" ]] || SHIM_DIR="$FLATPAK_HOME/.local/share/momi"
      else SAVE_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/FieldsOfMistria"; fi   # wie find_dir_once im Ladeteil
      return 0
    done
  done
  return 1
}

# Nur ein Spiel aus genau diesem Ordner zählt (-ef vergleicht die Datei selbst, auch durch den Flatpak-Pfad hindurch).
assert_game_closed() {
  local pid
  for pid in $(pgrep -x FieldsOfMistria || true); do
    [[ /proc/$pid/exe -ef "$GAME/FieldsOfMistria" ]] && die "Fields of Mistria läuft noch. Bitte das Spiel beenden und dann noch einmal starten."
  done
  return 0
}

# MOMI laden und gegen den festen SHA256 prüfen; ein schon geladenes, passendes bleibt liegen. Setzt MOMI.
get_momi() {
  MOMI="$APP_DIR/momi/$MOMI_ASSET"
  mkdir -p "$APP_DIR/momi"
  if [[ -f "$MOMI" ]] && sha256sum "$MOMI" | grep -q "^$MOMI_SHA256 "; then chmod 755 "$MOMI"; return 0; fi
  note 'Lade MOMI v0.18.0 von GitHub (etwa 150 MB, das dauert ein paar Minuten) ...'
  curl -fL --proto '=https' --retry 3 -sS -o "$MOMI.part" "$MOMI_URL" ||
    { rm -f "$MOMI.part"; die 'MOMI ließ sich nicht von GitHub laden. Bitte die Internetverbindung prüfen und noch einmal starten.'; }
  if ! sha256sum "$MOMI.part" | grep -q "^$MOMI_SHA256 "; then
    rm -f "$MOMI.part"
    die 'Die geladene MOMI-Datei stimmt nicht mit der erwarteten Prüfsumme überein. Aus Sicherheitsgründen wird sie nicht ausgeführt.'
  fi
  chmod 755 "$MOMI.part" && mv -f "$MOMI.part" "$MOMI"
}

# MOMI ohne Eingabe laufen lassen (am Ende wartet es auf eine Taste und bricht ohne Eingabe harmlos ab, wie in deploy.sh).
# Setzt MOMI_LOG.
run_momi() {
  MOMI_LOG="$APP_DIR/momi-log.txt"
  mkdir -p "$(dirname "$MOMI_GAME_LINK")" "$MOMI_HOME/mistria-mods"
  ln -sfn "$GAME" "$MOMI_GAME_LINK"
  # 2>/dev/null: sonst meldet bash das erwartete Abbrechen am Ende ("Aborted"), das verunsichert nur.
  ( cd "$(dirname "$MOMI")" && HOME="$MOMI_HOME" timeout 600 "$MOMI" </dev/null >"$MOMI_LOG" 2>&1 ) 2>/dev/null || true
}

# Erfolg wie momi_ok in tools/deploy.sh: "compile gate: OK" und mindestens ein eingebauter, kein ausgelassener Mod.
momi_ok() {
  local line
  grep -q "compile gate: OK" <<<"$1" || return 1
  line=$(grep -oE '[0-9]+ mod\(s\) installed(, [0-9]+ skipped)?' <<<"$1" | head -n1) || true
  [[ $line =~ ^0*[1-9][0-9]*\ mod ]] && ! [[ $line =~ ,\ 0*[1-9][0-9]*\ skipped ]]
}
momi_ok $'compile gate: OK\n1 mod(s) installed' && momi_ok $'compile gate: OK\n1 mod(s) installed, 0 skipped' &&
  ! momi_ok $'compile gate: OK\n0 mod(s) installed, 1 skipped' && ! momi_ok $'compile gate: OK\n0 mod(s) installed' &&
  ! momi_ok $'1 mod(s) installed' || { echo "Selbstprüfung momi_ok fehlgeschlagen" >&2; exit 3; }

# Leer = eingebaut, sonst der Grund (wie Test-MomiLog in Common.ps1).
momi_why() {
  local text; text=$(cat "$1" 2>/dev/null || true)
  grep -qF "Guessed Location: $MOMI_GAME_LINK" <<<"$text" || { echo 'MOMI hat den Spielordner nicht gefunden oder einen anderen gewählt.'; return; }
  grep -qE '[0-9]+ mod\(s\) installed, 0*[1-9][0-9]* skipped' <<<"$text" &&
    { echo 'MOMI hat den Mod ausgelassen, weil er nicht zu dieser Spielversion passt. Bitte sag Bescheid, dann kommt ein passendes Update.'; return; }
  momi_ok "$text" || echo 'MOMI meldet keinen erfolgreichen Einbau.'
}

# systemctl --user, im Testmodus nur angesagt.
user_systemctl() {
  if [[ "$TEST_MODE" == 1 ]]; then note "(Testmodus, nicht ausgeführt: systemctl --user $*)"; return 0; fi
  systemctl --user "$@"
}

# ---- Ladeteil (LD_PRELOAD-Shim) und Netzteil: gemeinsame Teile von setup-shim.sh, uninstall-shim.sh und nachpatch.sh ----
# Alle Pfade lassen sich über Umgebungsvariablen umlenken (Test: Wegwerf-HOME).
SHIM_DIR="${MISTRIA_SHIM_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/momi}"   # hier liegt libmpshim.so (Startoption zeigt darauf); bei Flatpak-Steam setzt find_game es um
SHIM_SRC="${MISTRIA_SHIM_SRC:-$HERE/shim}"                                 # Paketordner mit libmpshim.so, libmpnet.so, VERSION
GLIBC_MAX=2.34                                                             # wie GLIBC_MAX in native/shim-spike/Makefile
EXPECTED_IMPORTS="${MISTRIA_EXPECTED_IMPORTS:-}"
if [[ -z "$EXPECTED_IMPORTS" ]]; then
  for EXPECTED_IMPORTS in "$HERE/expected-imports.txt" "$HERE/../native/expected-imports.txt" "$HERE/../../native/expected-imports.txt"; do
    [[ -f "$EXPECTED_IMPORTS" ]] && break
  done
fi

# Steam-Importe der Spiel-Datei gegen die Liste: setzt IMPORT_MISSING und IMPORT_NEW (Leerzeichen-getrennt).
# Rückgabe 0 = gleich, 1 = anders, 2 = Spieldatei fehlt oder nicht lesbar, 3 = nm/objdump oder Importliste fehlt.
check_imports() {
  local bin="$GAME/FieldsOfMistria" have want
  IMPORT_MISSING="" IMPORT_NEW=""
  [[ -f "$EXPECTED_IMPORTS" ]] || return 3
  [[ -f "$bin" ]] || return 2
  command -v nm >/dev/null && command -v objdump >/dev/null || return 3
  have=$(nm -D --undefined-only "$bin" 2>/dev/null | awk '{print $NF}' | sed 's/@.*//' | grep -E '^Steam' | sort -u) || true
  want=$(tr -d '\r' <"$EXPECTED_IMPORTS" | grep -E '^Steam' | sort -u)
  [[ -n "$have" ]] || return 2
  IMPORT_MISSING=$(comm -13 <(echo "$have") <(echo "$want") | tr '\n' ' ')
  IMPORT_NEW=$(comm -23 <(echo "$have") <(echo "$want") | tr '\n' ' ')
  [[ -z "$IMPORT_MISSING$IMPORT_NEW" ]]
}
game_import_die() { # Abbruchsatz zu einem Rückgabewert von check_imports
  if (( $1 == 3 )); then
    die "Dem Rechner fehlt ein Prüfwerkzeug (nm oder objdump aus den binutils) oder die Liste native/expected-imports.txt fehlt im Paket. Bitte binutils installieren, das Paket vollständig entpacken und noch einmal starten. Es wurde nichts verändert."
  fi
  if (( $1 == 2 )); then
    die "Die Spieldatei FieldsOfMistria fehlt oder ist nicht lesbar. Bitte in Steam die Spieldateien überprüfen lassen (Rechtsklick auf das Spiel > Eigenschaften > Installierte Dateien > Spieldateien überprüfen) und noch einmal starten. Es wurde nichts verändert."
  fi
  die "Diese Spielversion kennt das Koop-Paket noch nicht (Steam-Aufrufe geändert. Fehlen: ${IMPORT_MISSING:-keine}; neu: ${IMPORT_NEW:-keine}). Es wurde nichts verändert, das Spiel läuft wie vorher. Bitte sag Bescheid, dann kommt ein Update."
}
# Höchste glibc-Version, die eine Datei braucht (leer = keine).
glibc_ceiling() { objdump -T "$1" 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1 | cut -c7- || true; }
glibc_ok() { local top; top=$(glibc_ceiling "$1"); [[ -z "$top" || "$(printf '%s\n%s\n' "$top" "$GLIBC_MAX" | sort -V | tail -n 1)" == "$GLIBC_MAX" ]]; }
# Datei nur schreiben, wenn sie anders ist (zweiter Lauf ändert nichts); erst daneben, dann umbenennen.
put_file() { # quelle ziel
  cmp -s "$1" "$2" 2>/dev/null && return 0
  mkdir -p "$(dirname "$2")"
  rm -f "$2.new"   # kein Schreiben durch einen Symlink
  cp -f "$1" "$2.new" && chmod 755 "$2.new" && mv -f "$2.new" "$2"
}

# Paket prüfen und Version lesen. Setzt VERSION (und SHIM_BAD). Rückgabe 0 = ok, 1 = Paketordner unvollständig, 2 = Datei braucht zu neue glibc.
shim_check_pkg() {
  local f
  VERSION=$(tr -d '[:space:]' <"$SHIM_SRC/VERSION" 2>/dev/null || true); SHIM_BAD=""
  [[ -f "$SHIM_SRC/libmpshim.so" && -f "$SHIM_SRC/libmpnet.so" && "$VERSION" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$ ]] || return 1
  for f in libmpshim.so libmpnet.so; do glibc_ok "$SHIM_SRC/$f" || { SHIM_BAD=$f; return 2; }; done
}
# Ladeteil und Netzteil ablegen (nach shim_check_pkg). Setzt NET_DIR. Ein zweiter Lauf ändert nichts.
shim_put() {
  NET_DIR="$SAVE_ROOT/momi_mp/net"
  put_file "$SHIM_SRC/libmpshim.so" "$SHIM_DIR/libmpshim.so"
  put_file "$SHIM_SRC/libmpnet.so" "$NET_DIR/mpnet-$VERSION.so"
  if [[ "$(cat "$NET_DIR/current" 2>/dev/null)" != "$VERSION" ]]; then
    rm -f "$NET_DIR/current.new"; printf '%s' "$VERSION" >"$NET_DIR/current.new" && mv -f "$NET_DIR/current.new" "$NET_DIR/current"
  fi
  # Neues Einrichten hebt eine Sperre nach früheren Abstürzen auf (Marker des Ladeteils).
  rm -f "$SAVE_ROOT/momi_mp/net.running" "$SAVE_ROOT/momi_mp/shim.starting"
}
# Ladeteil und Netzteil entfernen (shim.log bleibt als Diagnose).
shim_remove() {
  local mp="$SAVE_ROOT/momi_mp"
  rm -f "$SHIM_DIR/libmpshim.so"
  rmdir "$SHIM_DIR" 2>/dev/null || true
  rm -rf "$mp/net"
  rm -f "$mp/shim_state" "$mp/shim.starting" "$mp/net.running"
  rmdir "$mp" 2>/dev/null || true
}
