#!/usr/bin/env bash
# Channel switch and installer of the 1.0 line (Linux). Start: bash beta.sh on | off | restore <time> | status
# The same script is the beta switch (beta.sh) and, as setup.sh in the "stable" package, the installer of 1.0: the file CHANNEL next to it
# says which ("beta", or "stable"; none is beta). A stable package starts with "on" when no argument is given.
#   on       5.5 or beta -> this package: backup, relay off, mod, loader + net part, marker "<channel> <version>"
#   off      back to 5.5: backup, 5.5 setup from zurueck/, loader removed, marker removed
#   restore  put saves and mod_data back from a backup (<time> like 20261212-153000)
#   status   show channel, relay, loader, backups
# Never a step back: an installed version newer than the package, or a stable installation under a beta package, stops "on" (nothing changed).
# Package layout (next to this script): Multiplayer/, shim/ (libmpshim.so, libmpnet.so, VERSION), zurueck/ (the 5.5 package; only in packages before Beta 10).
# Every switch is all-or-nothing: if a step fails, everything done so far is undone and the previous channel is left whole.
# Net part lives in momi_mp/net (the Linux loader, shim.c, reads only that path); Windows uses %LOCALAPPDATA%\MistriaMultiplayer\net.
# Test only (MISTRIA_BETA_TEST=1): MISTRIA_BETA_FAIL_AT=<name> stops after that step, MOMI is skipped.
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/linux/common.sh
. "$HERE/common.sh"
open_terminal "${BASH_SOURCE[0]}" "$@"

SELF="$(basename "${BASH_SOURCE[0]}")"
CH="$(tr -cd 'a-z' <"$HERE/CHANNEL" 2>/dev/null || true)"; [[ "$CH" == stable ]] || CH=beta   # what this package is (package.sh writes the file)
if [[ "$CH" == stable ]]; then LABEL="Mistria Together" WORD="1.0"; else LABEL="Beta" WORD="beta"; fi
BETA_TEST="${MISTRIA_BETA_TEST:-0}"
# The test knobs (skip MOMI, no systemctl) must never act on a real home folder.
if [[ "$BETA_TEST" == 1 || "$TEST_MODE" == 1 ]] && [[ "$HOME" == "$(getent passwd "$(id -u)" | cut -d: -f6)" ]]; then
  printf 'MISTRIA_BETA_TEST and MISTRIA_SETUP_NO_SERVICE are for the test only (throw-away HOME).\n' >&2; exit 2
fi
BK="" UNDO_ON=0 F_RELAY=0 F_SNAP=0 F_MOD=0 F_SHIM=0 F_MARK=0 UPGRADE=0
die() { printf '\n%sStopped: %s%s\n' "$C_ERR" "$1" "$C_END"; exit 1; }
fail_at() { [[ "$BETA_TEST" == 1 && "${MISTRIA_BETA_FAIL_AT:-}" == "$1" ]] && die "test failure after $1" || return 0; }
rm_re() { sed 's/[][\.*^$+?(){}|/]/\\&/g' <<<"$1"; }
relay_running() { pgrep -f -- "^$(rm_re "$RELAY_BIN")( |\$)" >/dev/null; }
relay_state() { # prints "<enabled|disabled> <active|inactive>"
  local e=disabled a=inactive
  systemctl --user is-enabled --quiet "$UNIT_NAME" 2>/dev/null && e=enabled
  systemctl --user is-active --quiet "$UNIT_NAME" 2>/dev/null && a=active
  echo "$e $a"
}
mod_version() { grep -oE '"version"[[:space:]]*:[[:space:]]*"[^"]+"' "$1/manifest.json" 2>/dev/null | head -n1 | sed -E 's/.*"([^"]+)"$/\1/' || true; }
channel() { tr -cd '[:print:]' 2>/dev/null <"$SAVE_ROOT/momi_mp/channel" || true; }   # 2> first: a missing marker is no error
# Stable: the marker says so, or a stable update went in (update/installed.json, written by the installers of the net part and the loader).
# installed.json counts only while a 1.0 marker exists: after "off" (no marker) it is a leftover and must not lock the way to the beta.
is_stable_install() { local c; c=$(channel); [[ "$c" == stable* ]] || { [[ "$c" == beta* ]] && grep -qE '"channel"[[:space:]]*:[[:space:]]*"stable"' "$SAVE_ROOT/momi_mp/update/installed.json" 2>/dev/null; }; }

# Overrides assert_game_closed of common.sh with a shorter text.
assert_game_closed() {
  local pid
  for pid in $(pgrep -x FieldsOfMistria || true); do
    [[ /proc/$pid/exe -ef "$GAME/FieldsOfMistria" ]] && die "Fields of Mistria is running. Close it, then try again."
  done
  return 0
}
need_game() {
  find_game || die "Fields of Mistria was not found in Steam."
  [[ -n "$SAVE_ROOT" && "$SAVE_ROOT" != / ]] || die "No data folder found."
  assert_game_closed
  ok "Game: $GAME"
}
lock() {
  mkdir -p "$APP_DIR"; exec 9>"$APP_DIR/beta.lock"
  flock -n 9 || die "Another switch is running."
}

# Full copy of everything a switch touches. Without the DONE file a backup counts as unusable.
make_backup() { # label [a backup that pruning must keep: the restore source]
  local d
  BK="$APP_DIR/backups/$1-$(date +%Y%m%d-%H%M%S)"
  while [[ -e "$BK" ]]; do sleep 1; BK="$APP_DIR/backups/$1-$(date +%Y%m%d-%H%M%S)"; done   # names have 1 s resolution
  mkdir -p "$BK"
  for d in saves momi_mp mod_data; do
    if [[ -d "$SAVE_ROOT/$d" ]]; then mkdir -p "$BK/$d" && cp -a "$SAVE_ROOT/$d/." "$BK/$d" || die "Backup failed (disk full?). Nothing was changed."; fi
  done
  if [[ -d "$MOD_DEST" ]]; then cp -a "$MOD_DEST" "$BK/mod" || die "Backup failed. Nothing was changed."; fi
  if [[ -f "$SHIM_DIR/libmpshim.so" ]]; then mkdir -p "$BK/shim_prev" && cp -a "$SHIM_DIR/libmpshim.so" "$BK/shim_prev/"; fi
  relay_state >"$BK/relay_was"
  : >"$BK/DONE"
  ok "Backup: $BK"
  prune_backups "$BK" "${2:-}"
}
# Keeps the backup just made and the two newest others of the beta tools (install.sh does the same after an update).
# Only vor-beta/55/restore/update: the 5.5 setup's vor-5.5.x and other backups are not ours to prune.
prune_backups() { # the backup to keep [, one more to keep]
  local d K="$APP_DIR/backups"
  ls -1dt "$K"/vor-beta-*/ "$K"/vor-55-*/ "$K"/vor-restore-*/ "$K"/vor-update-*/ 2>/dev/null | grep -vxF "$1/" | tail -n +3 | grep -vxF "${2:-$1}/" | while IFS= read -r d; do rm -rf -- "${d%/}"; done || true   # nothing to prune is no error (pipefail)
}

# ---- undo: back to the state in $BK. Each part is safe to run when its step never started. ----
undo_all() {
  local f
  set +e; trap - ERR; trap '' INT TERM HUP   # an undo is never cut short
  local bad=0
  warn "Undoing the changes ..."
  if (( F_MARK )); then
    for f in channel channel_want debug_console; do
      if [[ -f "$BK/momi_mp/$f" ]]; then cp -a "$BK/momi_mp/$f" "$SAVE_ROOT/momi_mp/$f"; else rm -f "$SAVE_ROOT/momi_mp/$f"; fi
    done
  fi
  if (( F_SHIM )); then
    if [[ -f "$BK/shim_prev/libmpshim.so" ]]; then put_file "$BK/shim_prev/libmpshim.so" "$SHIM_DIR/libmpshim.so"; else rm -f "$SHIM_DIR/libmpshim.so"; rmdir "$SHIM_DIR" 2>/dev/null; fi
    rm -rf "$SAVE_ROOT/momi_mp/net"
    if [[ -d "$BK/momi_mp/net" ]]; then mkdir -p "$SAVE_ROOT/momi_mp" && cp -a "$BK/momi_mp/net" "$SAVE_ROOT/momi_mp/net"; fi
    for f in shim_state net.running shim.starting; do   # crash strikes of the loader
      if [[ -f "$BK/momi_mp/$f" ]]; then cp -a "$BK/momi_mp/$f" "$SAVE_ROOT/momi_mp/$f"; else rm -f "$SAVE_ROOT/momi_mp/$f"; fi
    done
  fi
  if (( F_MOD )); then
    rm -rf "$MOD_DEST" "$MOD_DEST.new"
    if [[ -d "$BK/mod" ]]; then mkdir -p "$(dirname "$MOD_DEST")" && cp -a "$BK/mod" "$MOD_DEST"; fi
    ( run_mod_build ) || bad=1
  fi
  if (( F_SNAP )); then
    for f in world_snapshot.json remote.json mp_control.json out.json; do [[ -f "$BK/aside/$f" ]] && mv -f "$BK/aside/$f" "$SAVE_ROOT/momi_mp/$f"; done
  fi
  if (( F_RELAY )); then
    local was_e was_a; read -r was_e was_a <"$BK/relay_was"
    if [[ "$was_e" == enabled ]]; then user_systemctl enable --quiet "$UNIT_NAME"; else user_systemctl disable "$UNIT_NAME"; fi
    if [[ "$was_a" == active ]]; then user_systemctl start "$UNIT_NAME"; else user_systemctl stop "$UNIT_NAME"; fi
  fi
  if (( bad )); then warn "Undo incomplete (mod rebuild failed). Run this script again, or restore from $BK."
  else warn "Undone. The previous channel is as it was."; fi
}
on_exit() {
  local rc=$?
  trap - EXIT
  (( rc != 0 && UNDO_ON )) && undo_all
  pause_at_end
  exit "$rc"
}
trap on_exit EXIT
trap 'exit 130' INT TERM

run_mod_build() {
  [[ "$BETA_TEST" == 1 ]] && return 0
  get_momi && run_momi_images
  local why; why=$(momi_why "$MOMI_LOG")
  [[ -z "$why" ]] || { warn "MOMI: $why (log: $MOMI_LOG)"; return 1; }
}
put_mod() { # source dir -> MOD_DEST (copy beside, then swap)
  rm -rf "$MOD_DEST.new"
  mkdir -p "$(dirname "$MOD_DEST")"
  cp -a "$1" "$MOD_DEST.new" && rm -rf "$MOD_DEST" && mv "$MOD_DEST.new" "$MOD_DEST"
}
relay_off() {
  local was_e was_a; read -r was_e was_a <"$BK/relay_was"
  F_RELAY=1
  if [[ "$was_e" == enabled || "$was_a" == active ]]; then
    user_systemctl disable --now "$UNIT_NAME" || die "The relay service would not stop."
  fi
  sleep 1
  ! relay_running || die "A relay is still running. Stop it, then try again. Nothing was changed."
}
aside() { # move the world copy files into the backup; the control files of an earlier run always (the net part would take a stale one at its start)
  local f files="mp_control.json out.json"; F_SNAP=1; mkdir -p "$BK/aside"
  (( UPGRADE )) || files="$files world_snapshot.json remote.json"
  for f in $files; do [[ -f "$SAVE_ROOT/momi_mp/$f" ]] && mv -f "$SAVE_ROOT/momi_mp/$f" "$BK/aside/$f"; done
  return 0
}
set_marker() { # text
  F_MARK=1; mkdir -p "$SAVE_ROOT/momi_mp"
  printf '%s\n' "$1" >"$SAVE_ROOT/momi_mp/channel.new" && mv -f "$SAVE_ROOT/momi_mp/channel.new" "$SAVE_ROOT/momi_mp/channel"
  if [[ "$CH" == beta ]]; then   # the beta shows the log terminal; stable does not, and an old wish of the menu for the other channel goes
    printf '1\n' >"$SAVE_ROOT/momi_mp/debug_console.new" && mv -f "$SAVE_ROOT/momi_mp/debug_console.new" "$SAVE_ROOT/momi_mp/debug_console"
  else
    rm -f "$SAVE_ROOT/momi_mp/debug_console" "$SAVE_ROOT/momi_mp/channel_want"
  fi
}

cmd_on() {
  local ver rc cur
  step "$LABEL on: checking"
  lock; need_game
  [[ -f "$HERE/Multiplayer/manifest.json" ]] ||
    die "Package incomplete: Multiplayer/ is missing. Unpack the whole package."
  ver=$(mod_version "$HERE/Multiplayer"); [[ -n "$ver" ]] || die "Cannot read the version of this package."
  if [[ "$CH" == stable ]]; then [[ "$ver" != *-* ]] || die "This is a stable package but version $ver is a pre-release. Nothing was changed."
  else [[ "$ver" == *-* ]] || die "This is a beta package but version $ver is a release. Nothing was changed."; fi
  # never a step back: not to an older version, and a stable installation is not moved to the beta by a beta package
  cur=$(mod_version "$MOD_DEST")
  if [[ -n "$cur" && "$cur" != "$ver" ]] && ver_newer "$cur" "$ver"; then
    die "Version $cur is installed; this package ($ver) is older. Nothing was changed."
  fi
  if [[ "$CH" == beta ]] && is_stable_install; then
    die "This PC is on the stable channel ($cur). A beta package would move it back to the beta. Nothing was changed."
  fi
  if [[ "$(channel)" == beta* || "$(channel)" == stable* ]]; then
    # same version and same loader: nothing to do (a new build here would overwrite the 5.5 backup that off needs). An auto-update
    # inside Steam's container brings mod and net part but not the loader (read-only there): then this run puts the loader in.
    if [[ "$cur" == "$ver" ]] && cmp -s "$HERE/shim/libmpshim.so" "$SHIM_DIR/libmpshim.so" && [[ "$(channel)" == "$CH"* ]]; then
      ok "Already on $WORD ($ver). Removed a mod? Run: bash $SELF off, then bash $SELF on."; extra_mods; return 0
    fi
    UPGRADE=1; ok "Updating $cur -> $ver."
  fi
  rc=0; shim_check_pkg || rc=$?
  (( rc != 1 )) || die "Package incomplete: shim/ (libmpshim.so, libmpnet.so, VERSION) is missing."
  (( rc != 2 )) || die "$SHIM_BAD needs a newer glibc than allowed ($GLIBC_MAX)."
  rc=0; check_imports || rc=$?
  case $rc in
    0) ;;
    1) die "This game version is not known to the beta (Steam calls changed). Nothing was changed." ;;
    2) die "FieldsOfMistria binary is missing. Verify game files in Steam, then try again." ;;
    *) die "Missing nm/objdump (binutils) or native/expected-imports.txt. Nothing was changed." ;;
  esac
  [[ "$BETA_TEST" == 1 ]] || get_momi
  ok "Checks passed."

  step "1/5  Backup"; make_backup vor-beta; UNDO_ON=1; fail_at on-backup
  step "2/5  Relay off"; relay_off; fail_at on-relay
  step "3/5  Old files aside"; aside; fail_at on-aside
  step "4/5  Beta mod"
  F_MOD=1; put_mod "$HERE/Multiplayer"; run_mod_build || die "The mod build failed."; fail_at on-mod
  step "5/5  Loader and net part"
  F_SHIM=1; rm -rf "$SAVE_ROOT/momi_mp/net"; shim_put; fail_at on-shim   # clean slate: no stale last_good or planted .so (old folder is in the backup)
  set_marker "$CH $ver"; fail_at on-marker
  UNDO_ON=0
  printf '\n%s%s %s is on.%s Last step, in Steam:\n' "$C_OK" "$LABEL" "$ver" "$C_END"
  echo '  Right-click Fields of Mistria > Properties > General > Launch options. Paste:'
  printf '\n  LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}%s/libmpshim.so" %%command%%\n\n' "$SHIM_DIR"
  [[ ! -f "$HERE/zurueck/setup.sh" ]] || echo "Back to 5.5 any time: bash $SELF off"
  extra_mods
}

cmd_off() {
  step "$LABEL off: checking"
  lock; need_game
  [[ "$(channel)" == beta* || "$(channel)" == stable* || -f "$SHIM_DIR/libmpshim.so" ]] || { ok "Not on the 1.0 line."; return 0; }
  [[ -f "$HERE/zurueck/setup.sh" ]] || die "There is no 5.5 package in this folder (zurueck/setup.sh). Nothing was changed. Your saves come back with: bash $SELF restore <time>"
  ok "Checks passed."

  step "1/4  Backup"; make_backup vor-55; UNDO_ON=1; fail_at off-backup
  step "2/4  5.5 setup"
  F_MOD=1 F_RELAY=1
  MISTRIA_IN_TERM=1 bash "$HERE/zurueck/setup.sh" </dev/null || die "The 5.5 setup failed."
  fail_at off-setup
  step "3/4  Loader removed, world copy aside"
  F_SHIM=1; aside; shim_remove; fail_at off-shim
  step "4/4  Marker"
  F_MARK=1; rm -f "$SAVE_ROOT/momi_mp/channel" "$SAVE_ROOT/momi_mp/channel_want" "$SAVE_ROOT/momi_mp/debug_console"; fail_at off-marker   # channel_want: the menu's update channel (AP-23)
  UNDO_ON=0
  printf '\n%sBack on 5.5.%s Clear the Steam launch option (Properties > General > Launch options).\n' "$C_OK" "$C_END"
  echo 'Start the game and check the title shows v5.5.x.'
}

cmd_restore() {
  local stamp="${1:-}" src d
  lock; need_game
  if [[ -z "$stamp" ]]; then
    echo "Usage: bash $SELF restore <time>   Backups:"; ls -1 "$APP_DIR/backups" 2>/dev/null | grep -E '^vor-(beta|55|restore)-' || echo '  none'; return 1
  fi
  [[ "$stamp" =~ ^(vor-(beta|55|restore)-)?[0-9]{8}-[0-9]{6}$ ]] || die "Time must look like 20261212-153000."
  if [[ "$stamp" == vor-* ]]; then src="$APP_DIR/backups/$stamp"
  else src=""; for d in vor-beta vor-55; do [[ -e "$APP_DIR/backups/$d-$stamp/DONE" ]] && { src="$APP_DIR/backups/$d-$stamp"; break; }; done; fi
  [[ -n "$src" && -f "$src/DONE" ]] || die "No complete backup for $stamp."
  step "Restore saves and mod_data from $src"
  make_backup vor-restore "$src"
  [[ -f "$src/DONE" ]] || die "The backup $src is gone. Nothing was replaced."
  for d in saves mod_data; do
    [[ -d "$src/$d" ]] || continue
    # a run that died between the two renames left the live copy in .vorher
    if [[ ! -d "$SAVE_ROOT/$d" && -d "$SAVE_ROOT/$d.vorher" ]]; then mv "$SAVE_ROOT/$d.vorher" "$SAVE_ROOT/$d"; fi
    rm -rf "$SAVE_ROOT/$d.restoring" "$SAVE_ROOT/$d.vorher"
    cp -a "$src/$d" "$SAVE_ROOT/$d.restoring" || die "Copy failed. Nothing was replaced."
    if [[ -d "$SAVE_ROOT/$d" ]]; then mv "$SAVE_ROOT/$d" "$SAVE_ROOT/$d.vorher"; fi
    mv "$SAVE_ROOT/$d.restoring" "$SAVE_ROOT/$d"
    rm -rf "$SAVE_ROOT/$d.vorher"
  done
  ok "Restored. The state before is kept in $BK"
}

cmd_status() {
  find_game || die "Fields of Mistria was not found in Steam."
  local c; c=$(channel); c=${c%% *}   # not the marker's version: an auto-update leaves it at the setup's, "Mod:" has the installed one
  echo "Channel:  ${c:-5.5 (no marker)}"
  echo "Game:     $GAME"
  echo "Relay:    $(relay_state)$(relay_running && echo ' (process running)')"
  echo "Loader:   $([[ -f "$SHIM_DIR/libmpshim.so" ]] && echo present || echo absent); net part: $(cat "$SAVE_ROOT/momi_mp/net/current" 2>/dev/null || echo none)"
  echo "Mod:      $(mod_version "$MOD_DEST")"
  echo "Debug:    $( [[ -f "$SAVE_ROOT/momi_mp/debug_console" ]] && echo 'terminal on' || echo 'terminal off' )"
  echo "Backups:  $(ls -1 "$APP_DIR/backups" 2>/dev/null | grep -cE '^vor-(beta|55|restore)-') (bash $SELF restore)"
  extra_mods
}

ACTION="${1:-}"; [[ -n "$ACTION" || "$CH" != stable ]] || ACTION=on   # setup.sh of the stable package: no argument installs
case "$ACTION" in
  on) cmd_on ;;
  off) cmd_off ;;
  restore) cmd_restore "${2:-}" ;;
  status) cmd_status ;;
  *) echo "Usage: bash $SELF on | off | restore <time> | status"; exit 2 ;;
esac
