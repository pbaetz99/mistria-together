# Gemeinsame Teile von setup.sh und uninstall.sh (Linux). Wird nur eingelesen, nie selbst gestartet.
# Ändert nichts außerhalb des Benutzerkontos: kein sudo, keine Firewall, keine Steam-Einstellungen.
# Testmodus: MISTRIA_SETUP_NO_SERVICE=1 ruft systemctl nie auf (die Unit-Datei wird nur geschrieben) und öffnet kein
# Terminalfenster. Zusammen mit HOME=<Laborordner> bleibt so alles im Labor.
# shellcheck shell=bash

STEAM_APP_ID=2142790
# Unser geänderter MOMI 0.18.0-mt.1 (Fork von Garethp/Mods-of-Mistria-Installer, GPL-3.0; nötig seit Spiel 1.0.9, siehe
# docs/THIRD-PARTY.md), Linux-CLI. Hash aus dist/SHA256SUMS des Forks, wie Common.ps1. Ein schon geladener offizieller 0.18.0
# hat einen anderen Hash und wird deshalb beim nächsten Setup ersetzt (get_momi).
MOMI_ASSET=ModsOfMistriaInstaller-cli-linux
MOMI_URL="https://github.com/pbaetz99/Mods-of-Mistria-Installer/releases/download/v0.18.0-mt.1/$MOMI_ASSET"
MOMI_SHA256=e0f01f8b60f6df9e65da2358e6746dca8d6591142735b7921ed34ecbec33c04b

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
die()  { printf '\n%sSorry, that did not work: %s%s\n' "$C_ERR" "$1" "$C_END"; exit 1; }

# AP-43: a mod folder next to ours (an extension package such as MistriaTogetherExt) changes the game on this PC only; co-op needs
# the same ones on both PCs. A deleted folder stays in the game until MOMI runs again (setup or beta on). Arguments: folders this
# step installs itself (setup: MistriaTogetherExt, both PCs get it from the same package); leftovers of a mod swap are no mods.
extra_mods() {
  local d n s x=()
  for d in "$MOMI_HOME/mistria-mods"/*/; do
    n=$(basename "$d"); [[ -d "$d" && "$n" != Multiplayer && "$n" != MistriaTogetherBilder && "$n" != *.new && "$n" != *.bak* ]] || continue
    for s in "$@"; do [[ "$n" == "$s" ]] && continue 2; done
    x+=("${n//[[:cntrl:]]/?}")
  done
  (( ${#x[@]} )) || return 0
  local list; printf -v list '%s, ' "${x[@]}"
  warn "Extra mod folders: ${list%, } (in $MOMI_HOME/mistria-mods)"
  warn "Your partner needs exactly the same ones, or co-op will not connect. To remove one: delete its folder, then run this again so the game is rebuilt."
}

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
pause_at_end() { [[ -n "${MISTRIA_IN_TERM:-}" ]] && read -rp $'\nPress Enter to close ... ' _ || true; }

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
    [[ /proc/$pid/exe -ef "$GAME/FieldsOfMistria" ]] && die "Fields of Mistria is still running. Please close the game, then run this again."
  done
  return 0
}

# MOMI laden und gegen den festen SHA256 prüfen; ein schon geladenes, passendes bleibt liegen. Setzt MOMI.
get_momi() {
  MOMI="$APP_DIR/momi/$MOMI_ASSET"
  mkdir -p "$APP_DIR/momi"
  if [[ -f "$MOMI" ]] && sha256sum "$MOMI" | grep -q "^$MOMI_SHA256 "; then chmod 755 "$MOMI"; return 0; fi
  note 'Downloading the modified MOMI 0.18.0-mt.1 from GitHub (about 150 MB, this takes a few minutes) ...'
  curl -fL --proto '=https' --retry 3 -sS -o "$MOMI.part" "$MOMI_URL" ||
    { rm -f "$MOMI.part"; die 'The modified MOMI could not be downloaded from GitHub (pbaetz99/Mods-of-Mistria-Installer). Please check your internet connection and run this again. If it keeps failing, ask for help.'; }
  if ! sha256sum "$MOMI.part" | grep -q "^$MOMI_SHA256 "; then
    rm -f "$MOMI.part"
    die 'The downloaded MOMI file does not match the expected checksum. For safety it is not run.'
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
  ( ulimit -c 0; cd "$(dirname "$MOMI")" && HOME="$MOMI_HOME" timeout 600 "$MOMI" </dev/null >"$MOMI_LOG" 2>&1 ) 2>/dev/null || true
}

# Own pictures (AP-37): the sprites folder becomes the second mod MistriaTogetherBilder (tools/art_build.py, next to this script),
# checked strictly before MOMI. MOMI fails a whole install on one broken mod and leaves the game without any mod (AP-36 Rot 1):
# if it fails with the pictures, it runs once more without them. Sets IMG_NOTE (empty: nothing to say).
# AP-38: the checked set is also packed for the partner (momi_mp/art_set.zip, the net part sends it), and a set the partner sent
# (momi_mp/art_rx.zip) is built in, her own pictures winning; the loader does the same at the next start (install.sh).
IMG_SRC="$APP_DIR/sprites"
IMG_DEST="$MOMI_HOME/mistria-mods/MistriaTogetherBilder"
build_images() {
  local out mp="$SAVE_ROOT/momi_mp"
  IMG_NOTE=""
  rm -rf "$IMG_DEST" "$IMG_DEST.new" "$IMG_DEST.old"
  [[ -d "$IMG_SRC" && ! -L "$IMG_SRC" ]] || rm -f "$mp/art_set.zip"
  [[ -d "$IMG_SRC" && ! -L "$IMG_SRC" ]] || [[ -f "$mp/art_rx.zip" && ! -L "$mp/art_rx.zip" ]] || return 0
  [[ -f "$MOD_DEST/gml/MpLooks.gml" ]] || return 0   # only next to a mod that knows own pictures (not a restored 5.5 mod)
  if ! command -v python3 >/dev/null || ! python3 -I -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
    IMG_NOTE="Your own pictures in $IMG_SRC need Python 3.11 or newer; the game's own pictures are used."; return 0
  fi
  mkdir -p "$(dirname "$IMG_DEST")"
  mkdir -p "$mp"; rm -f "$mp/art_rx.setup"   # art_rx.built: the set this run tried, so the loader does not build it again (install.sh, MpLooks.gml)
  cat "$mp/art_rx.sha" >"$mp/art_rx.built" 2>/dev/null || : >"$mp/art_rx.built"
  local ok=1
  out=$(timeout 300 python3 -I "$HERE/art_build.py" "$IMG_SRC" "$IMG_DEST" --game "$GAME" --pack "$mp/art_set.zip" --received "$mp/art_rx.zip" 2>&1) || ok=0
  # a partner's set that breaks the build (too slow, a crash) costs only itself: her own pictures are built without it
  if (( ! ok )) && [[ -f "$mp/art_rx.zip" ]]; then
    out=$(timeout 300 python3 -I "$HERE/art_build.py" "$IMG_SRC" "$IMG_DEST" --game "$GAME" --pack "$mp/art_set.zip" 2>&1) && ok=1
  fi
  if (( ok )); then
    printf '%s\n' "$out" >"$APP_DIR/bilder-log.txt"
    grep -q '^LEFT OUT' <<<"$out" && IMG_NOTE="Some own pictures were left out (the game's part shows instead): $(grep -c '^LEFT OUT' <<<"$out"), details in $APP_DIR/bilder-log.txt"
  else
    rm -rf "$IMG_DEST" "$IMG_DEST.new" "$IMG_DEST.old"; printf '%s\n' "$out" >"$APP_DIR/bilder-log.txt"
    IMG_NOTE="Your own pictures could not be built; the game's own pictures are used. Details: $APP_DIR/bilder-log.txt"
  fi
  return 0
}
run_momi_images() {
  build_images
  run_momi
  if [[ -n "$(momi_why "$MOMI_LOG")" && -d "$IMG_DEST" ]]; then
    rm -rf "$IMG_DEST"
    IMG_NOTE="MOMI failed with your own pictures in, so it ran once more without them (log of the failed run: $MOMI_LOG.bilder)."
    cp -f "$MOMI_LOG" "$MOMI_LOG.bilder" 2>/dev/null || true
    run_momi
  fi
  [[ -z "$IMG_NOTE" ]] || warn "$IMG_NOTE"
  return 0
}

# Die Kennung eines Erweiterungspakets (name in fiddle/mt_ext/paket.toml), sonst leer. Gleiche Regel wie ExtPackage im Relay.
ext_name() { sed -nE 's/^[[:space:]]*name[[:space:]]*=[[:space:]]*"([a-z0-9_]{1,32})".*/\1/p' "$1/fiddle/mt_ext/paket.toml" 2>/dev/null | head -n1 || true; }

# Erfolg wie momi_ok in tools/deploy.sh: "compile gate: OK" und mindestens ein eingebauter, kein ausgelassener Mod.
momi_ok() {
  local line
  grep -q "compile gate: OK" <<<"$1" || return 1
  line=$(grep -oE '[0-9]+ mod\(s\) installed(, [0-9]+ skipped)?' <<<"$1" | head -n1) || true
  [[ $line =~ ^0*[1-9][0-9]*\ mod ]] && ! [[ $line =~ ,\ 0*[1-9][0-9]*\ skipped ]]
}
momi_ok $'compile gate: OK\n1 mod(s) installed' && momi_ok $'compile gate: OK\n1 mod(s) installed, 0 skipped' &&
  ! momi_ok $'compile gate: OK\n0 mod(s) installed, 1 skipped' && ! momi_ok $'compile gate: OK\n0 mod(s) installed' &&
  ! momi_ok $'1 mod(s) installed' || { echo "Self-check momi_ok failed" >&2; exit 3; }

# Je Mod urteilen: leer = UNSER Mod ist eingebaut, sonst der Grund. Ein ausgelassener fremder Mod ist kein Fehlschlag
# (momi_foreign nennt ihn). $1 = Protokolltext, $2 = 1, wenn auch das Erweiterungspaket eingebaut sein soll.
# Ohne Zeilen je Mod gelten die Summen (momi_ok).
momi_check() {
  local t=$1 ext=${2:-0}
  # A game update MOMI's seam catalog does not know (1.0.9 changed the archive layout): fails closed, the game stays vanilla.
  grep -qE 'seam staging failed|seam target not found in pristine source' <<<"$t" &&
    { echo 'This game version is newer than the installer supports. The game runs normally without co-op; co-op returns with a mod update.'; return; }
  grep -q 'compile gate: OK' <<<"$t" || { echo 'MOMI reports no successful install.'; return; }
  if grep -qE "skipped mod '|^[[:space:]]*Installing [^ ]+ " <<<"$t"; then
    grep -qiE "skipped mod 'mistria_together\." <<<"$t" &&
      { echo 'MOMI skipped the mod because it does not fit this game version. Please ask for help; a matching update will follow.'; return; }
    grep -qE '^[[:space:]]*Installing Multiplayer ' <<<"$t" || { echo 'MOMI did not install our mod.'; return; }
    [[ $ext != 1 ]] || grep -qE '^[[:space:]]*Installing MistriaTogetherExt ' <<<"$t" || { echo 'MOMI did not install the extension package.'; return; }
    # Die Summe muss trotzdem mindestens einen eingebauten Mod nennen (eine Zeile "Installing" kommt vor dem Schreiben).
    grep -qE '(^|[^0-9])0*[1-9][0-9]* mod\(s\) installed' <<<"$t" || echo 'MOMI reports no successful install.'
    return
  fi
  grep -qE '[0-9]+ mod\(s\) installed, 0*[1-9][0-9]* skipped' <<<"$t" &&
    { echo 'MOMI skipped the mod because it does not fit this game version. Please ask for help; a matching update will follow.'; return; }
  momi_ok "$t" || echo 'MOMI reports no successful install.'
}
# Fremde Mods, die MOMI ausgelassen hat (je Zeile eine Kennung).
momi_foreign() { grep -oE "skipped mod '[^']+'" <<<"$1" | sed -E "s/^skipped mod '(.*)'$/\1/" | grep -viE '^mistria_together\.' || true; }
_t=$'compile gate: OK\nInstalling Multiplayer 5.5.3 ...\n1 mod(s) installed'
_f=$'! skipped mod \'a.b\' v1: Compile Error\n'
[[ -z $(momi_check "$_f$_t, 1 skipped") && $(momi_foreign "$_f$_t") == a.b && -z $(momi_check "$_t") ]] &&
  [[ -n $(momi_check $'! skipped mod \'mistria_together.multiplayer\' v1: x\n'"$_t") && -n $(momi_check $'compile gate: OK\nInstalling Cool 1 ...\n1 mod(s) installed') ]] &&
  [[ -n $(momi_check "$_t" 1) && -z $(momi_check "$_t"$'\nInstalling MistriaTogetherExt 5.5.3 ...' 1) ]] &&
  [[ $(momi_check $'seam staging failed, 213 problem(s)') == *'newer than the installer supports'* && $(momi_check $'seam target not found in pristine source: assets/gml/x.gml') == *'co-op returns with a mod update'* ]] &&
  [[ -n $(momi_check $'compile gate: OK\n0 mod(s) installed, 1 skipped') && -n $(momi_check $'compile gate: OK\nInstalling Multiplayer 5.5.3 ...\n0 mod(s) installed') ]] || { echo "Self-check momi_check failed" >&2; exit 3; }

# Leer = eingebaut, sonst der Grund (wie Test-MomiLog in Common.ps1).
momi_why() {
  local text ext=0; text=$(cat "$1" 2>/dev/null || true)
  grep -qF "Guessed Location: $MOMI_GAME_LINK" <<<"$text" || { echo 'MOMI did not find the game folder or picked a different one.'; return; }
  [[ -d "$(dirname "$MOD_DEST")/MistriaTogetherExt" ]] && ext=1
  momi_check "$text" "$ext"
}

# Das private MOMI-HOME aufräumen, aber nur Eigenes: den Spielordner-Link und leere Ordner. Liegen dort fremde Mods,
# Ledger oder Profile, bleibt alles stehen; die Meldung dazu steht in MOMI_LEFT (leer = alles weg).
clean_momi_home() {
  MOMI_LEFT=""
  [[ -d "$MOMI_HOME" ]] || return 0
  rm -f "$MOMI_GAME_LINK"
  find "$MOMI_HOME" -depth -type d -empty -delete
  [[ -e "$MOMI_HOME" ]] || return 0
  MOMI_LEFT="$MOMI_HOME ($(find "$MOMI_HOME" -mindepth 1 \( -type f -o -type l \) | wc -l) files, including: $(ls -A "$MOMI_HOME/mistria-mods" 2>/dev/null | head -n3 | paste -sd, -))"
}

# Version order, one rule in four places (tests/ver-order.txt): the numbers before the first "-", then a release above its pre-releases,
# then the pre-release numbers; a leading 1 counts as 1000 (the 1.0 line follows 5.5). ver_newer A B: A is newer than B.
ver_cmp() { # A B core(1|0): prints 1, 0 or -1 over the digits of each dot part
  local IFS=. a b i x y n; read -ra a <<<"$1"; read -ra b <<<"$2"; n=${#a[@]}; (( ${#b[@]} > n )) && n=${#b[@]}
  for (( i = 0; i < n; i++ )); do
    x=${a[i]//[!0-9]/}; y=${b[i]//[!0-9]/}; x=$((10#${x:-0})); y=$((10#${y:-0}))
    if [[ $3 == 1 && $i == 0 ]]; then (( x == 1 )) && x=1000; (( y == 1 )) && y=1000; fi
    if (( x != y )); then (( x > y )) && echo 1 || echo -1; return 0; fi
  done
  echo 0
}
ver_newer() {
  local c; c=$(ver_cmp "${1%%-*}" "${2%%-*}" 1)
  if [[ $c != 0 ]]; then [[ $c == 1 ]]; return; fi
  if [[ $1 != *-* || $2 != *-* ]]; then [[ $1 != *-* && $2 == *-* ]]; return; fi   # a release is above its pre-releases
  [[ $(ver_cmp "${1#*-}" "${2#*-}" 0) == 1 ]]
}
ver_newer 1.0.0 1.0.0-beta5 && ! ver_newer 1.0.0-beta5 1.0.0 && ver_newer 1.0.0-beta10 1.0.0-beta9 && ver_newer 1.0.0-beta1 5.5.15 &&
  ! ver_newer 5.5.15 1.0.0 && ! ver_newer 1.0.0 1.0.0 || { echo "Self-check ver_newer failed" >&2; exit 3; }

# systemctl --user, im Testmodus nur angesagt.
user_systemctl() {
  if [[ "$TEST_MODE" == 1 ]]; then note "(Test mode, not run: systemctl --user $*)"; return 0; fi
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
  # Von Hand eingerichtet ist der neue Stand: ein früher abgelegtes Update (sonst ein Rückschritt) und die LD2-Zählung fallen weg.
  rm -f "$SAVE_ROOT/momi_mp/update/staged.json" "$SAVE_ROOT/momi_mp/update/installed.pending" "$SAVE_ROOT/momi_mp/update/installing"
  # Pfade für den Einbau eines Updates vor dem Spielstart (native/shim-spike/install.sh liest sie mit /bin/sh)
  sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
  local env; env="MT_APP_DIR=$(sq "$APP_DIR")
MT_MOMI=$(sq "$APP_DIR/momi/$MOMI_ASSET")
MT_MOMI_SHA256=$MOMI_SHA256
MT_MOMI_HOME=$(sq "$MOMI_HOME")
MT_MOD_DEST=$(sq "$MOD_DEST")
MT_GAME=$(sq "$GAME")
MT_MOMI_GAME_LINK=$(sq "$MOMI_GAME_LINK")
MT_ART_BUILD=$(sq "$APP_DIR/tools/art_build.py")
MT_IMG_SRC=$(sq "$IMG_SRC")
MT_IMG_DEST=$(sq "$IMG_DEST")"
  [[ ! -f "$HERE/art_build.py" ]] || put_file "$HERE/art_build.py" "$APP_DIR/tools/art_build.py"   # the loader builds a partner's set at the start (AP-38)
  [[ ! -f "$HERE/art_katalog.json" ]] || put_file "$HERE/art_katalog.json" "$APP_DIR/tools/art_katalog.json"
  [[ "$(cat "$NET_DIR/setup.env" 2>/dev/null)" == "$env" ]] ||   # ein zweiter Lauf ändert nichts, auch keine Zeitstempel
    { printf '%s\n' "$env" >"$NET_DIR/setup.env.new" && mv -f "$NET_DIR/setup.env.new" "$NET_DIR/setup.env"; }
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
