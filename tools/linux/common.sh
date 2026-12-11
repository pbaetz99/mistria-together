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
      if [[ "$root" == "$FLATPAK_HOME"/* ]]; then SAVE_ROOT="$FLATPAK_HOME/.local/share/FieldsOfMistria"
      else SAVE_ROOT="$HOME/.local/share/FieldsOfMistria"; fi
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
  ( ulimit -c 0; cd "$(dirname "$MOMI")" && HOME="$MOMI_HOME" timeout 600 "$MOMI" </dev/null >"$MOMI_LOG" 2>&1 ) 2>/dev/null || true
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
  ! momi_ok $'1 mod(s) installed' || { echo "Selbstprüfung momi_ok fehlgeschlagen" >&2; exit 3; }

# Je Mod urteilen: leer = UNSER Mod ist eingebaut, sonst der Grund. Ein ausgelassener fremder Mod ist kein Fehlschlag
# (momi_foreign nennt ihn). $1 = Protokolltext, $2 = 1, wenn auch das Erweiterungspaket eingebaut sein soll.
# Ohne Zeilen je Mod gelten die Summen (momi_ok).
momi_check() {
  local t=$1 ext=${2:-0}
  grep -q 'compile gate: OK' <<<"$t" || { echo 'MOMI meldet keinen erfolgreichen Einbau.'; return; }
  if grep -qE "skipped mod '|^[[:space:]]*Installing [^ ]+ " <<<"$t"; then
    grep -qiE "skipped mod 'mistria_together\." <<<"$t" &&
      { echo 'MOMI hat den Mod ausgelassen, weil er nicht zu dieser Spielversion passt. Bitte sag Bescheid, dann kommt ein passendes Update.'; return; }
    grep -qE '^[[:space:]]*Installing Multiplayer ' <<<"$t" || { echo 'MOMI hat unseren Mod nicht eingebaut.'; return; }
    [[ $ext != 1 ]] || grep -qE '^[[:space:]]*Installing MistriaTogetherExt ' <<<"$t" || { echo 'MOMI hat das Erweiterungspaket nicht eingebaut.'; return; }
    # Die Summe muss trotzdem mindestens einen eingebauten Mod nennen (eine Zeile "Installing" kommt vor dem Schreiben).
    grep -qE '(^|[^0-9])0*[1-9][0-9]* mod\(s\) installed' <<<"$t" || echo 'MOMI meldet keinen erfolgreichen Einbau.'
    return
  fi
  grep -qE '[0-9]+ mod\(s\) installed, 0*[1-9][0-9]* skipped' <<<"$t" &&
    { echo 'MOMI hat den Mod ausgelassen, weil er nicht zu dieser Spielversion passt. Bitte sag Bescheid, dann kommt ein passendes Update.'; return; }
  momi_ok "$t" || echo 'MOMI meldet keinen erfolgreichen Einbau.'
}
# Fremde Mods, die MOMI ausgelassen hat (je Zeile eine Kennung).
momi_foreign() { grep -oE "skipped mod '[^']+'" <<<"$1" | sed -E "s/^skipped mod '(.*)'$/\1/" | grep -viE '^mistria_together\.' || true; }
_t=$'compile gate: OK\nInstalling Multiplayer 5.5.3 ...\n1 mod(s) installed'
_f=$'! skipped mod \'a.b\' v1: Compile Error\n'
[[ -z $(momi_check "$_f$_t, 1 skipped") && $(momi_foreign "$_f$_t") == a.b && -z $(momi_check "$_t") ]] &&
  [[ -n $(momi_check $'! skipped mod \'mistria_together.multiplayer\' v1: x\n'"$_t") && -n $(momi_check $'compile gate: OK\nInstalling Cool 1 ...\n1 mod(s) installed') ]] &&
  [[ -n $(momi_check "$_t" 1) && -z $(momi_check "$_t"$'\nInstalling MistriaTogetherExt 5.5.3 ...' 1) ]] &&
  [[ -n $(momi_check $'compile gate: OK\n0 mod(s) installed, 1 skipped') && -n $(momi_check $'compile gate: OK\nInstalling Multiplayer 5.5.3 ...\n0 mod(s) installed') ]] || { echo "Selbstprüfung momi_check fehlgeschlagen" >&2; exit 3; }

# Leer = eingebaut, sonst der Grund (wie Test-MomiLog in Common.ps1).
momi_why() {
  local text ext=0; text=$(cat "$1" 2>/dev/null || true)
  grep -qF "Guessed Location: $MOMI_GAME_LINK" <<<"$text" || { echo 'MOMI hat den Spielordner nicht gefunden oder einen anderen gewählt.'; return; }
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
  MOMI_LEFT="$MOMI_HOME ($(find "$MOMI_HOME" -mindepth 1 \( -type f -o -type l \) | wc -l) Dateien, darunter: $(ls -A "$MOMI_HOME/mistria-mods" 2>/dev/null | head -n3 | paste -sd, -))"
}

# systemctl --user, im Testmodus nur angesagt.
user_systemctl() {
  if [[ "$TEST_MODE" == 1 ]]; then note "(Testmodus, nicht ausgeführt: systemctl --user $*)"; return 0; fi
  systemctl --user "$@"
}
