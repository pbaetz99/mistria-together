# The Linux install of a staged update (AP-23 part 2). Built into libmpshim.so as a string (install_sh.h) and run by its
# constructor with /bin/sh, in the game process before the game's main, so nothing of the game has opened assets.zip yet.
# $1 = momi_mp, $2 = the folder of libmpshim.so, $3 below. Paths of this installation: momi_mp/net/setup.env (written by the setup,
# common.sh shim_put). The same steps as `beta.sh on` for the mod, the net part and the loader:
#   backup (APP_DIR/backups/vor-update-<version>-<time>) -> mod beside and swapped -> MOMI -> net/mpnet-<version>.so + net/current
#   -> libmpshim.so -> installed.json, staged.json gone, update/installed.pending "1 <id> <backup>".
# MOMI says no: the old mod goes back in and MOMI runs again, the bundle stays staged (three tries, as on Windows).
# Cut off (killed, power loss) between backup and end: update/installing names the backup, the next start puts it back first.
# LD2: every start with installed.pending counts it up; the shim removes it once a start proved itself (net_proven). The third
# count means two starts after the install ended early: the backup goes back and the bundle is never tried again.
# $3 = the shim's check of staged-<seq> against the signed head (mpnet_verify_staged of the installed net part): "ok" or why not.
# $4 = the seq the shim checked; staged.json must name the same one. $5 = the loader's MPNET_ABI.
# Steam's container (pressure-vessel) binds the folder of libmpshim.so read-only (AP-57): the loader is written only when it differs,
# and a different one that cannot be written stops the install before anything changes, unless the net part fits the running loader.
set -u
MP=$1 SHIMDIR=$2 U=$1/update
umask 022
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$U/install-log.txt"; }
status() { # state seq version mod_changed [why]: mp_update.json as the net part writes it (update_store.c)
  printf '{"state":"%s","seq":%s,"version":"%s","mod_changed":%s,"progress":0,"why":"%s","game_started_during":false}' "$1" "$2" "$3" "$4" "${5:-}" \
    >"$MP/mp_update.json.new" && mv -f "$MP/mp_update.json.new" "$MP/mp_update.json"
}
field() { sed -n "s/.*\"$1\":\"\{0,1\}\([^\",}]*\).*/\1/p" "$2" | head -n 1; }
tries() { awk -v id="$1" '$1 == id { n = $2 } END { print n + 0 }' "$U/attempts.txt" 2>/dev/null || echo 0; }
tries_set() { { grep -v "^$1 " "$U/attempts.txt" 2>/dev/null; echo "$1 $2"; } >"$U/attempts.txt.new" && mv -f "$U/attempts.txt.new" "$U/attempts.txt"; }
ld_writable() { # a write, not test -w: the container's sh may check only mode bits, pressure-vessel's bind is read-only (EROFS)
  ( : >"$SHIMDIR/.mt-w$$" ) 2>/dev/null && rm -f "$SHIMDIR/.mt-w$$"
}
swap_in() { # source -> target folder: copied beside, then swapped
  rm -rf "$2.new" && cp -a "$1" "$2.new" && rm -rf "$2" && mv "$2.new" "$2"
}
momi() { # MOMI with the mods that are now in place; without the pictures mod once more if it failed with it (AP-36 failure 1)
  momi_once && return 0
  [ -n "${MT_IMG_DEST:-}" ] && [ -d "$MT_IMG_DEST" ] || return 1
  rm -rf "$MT_IMG_DEST"; cp -f "$U/momi-log.txt" "$U/momi-log-pictures.txt"; log "MOMI failed with the pictures mod; once more without it"
  momi_once
}
momi_once() { # MOMI with the mod that is now in MT_MOD_DEST; 0: it built our mod into the game
  sha256sum "$MT_MOMI" | grep -q "^$MT_MOMI_SHA256 " || { log "MOMI is not the pinned file; not started"; return 1; }
  mkdir -p "$(dirname "$MT_MOMI_GAME_LINK")" && ln -sfn "$MT_GAME" "$MT_MOMI_GAME_LINK" || return 1
  ( ulimit -c 0; cd "$(dirname "$MT_MOMI")" && HOME="$MT_MOMI_HOME" timeout 600 "$MT_MOMI" </dev/null >"$U/momi-log.txt" 2>&1 )
  L=$U/momi-log.txt   # the setup's momi_check (common.sh): our mod skipped or not named among per-mod lines is a failure
  grep -q 'compile gate: OK' "$L" && grep -qE '(^|[^0-9])0*[1-9][0-9]* mod\(s\) installed' "$L" &&
    ! grep -qiE "skipped mod 'mistria_together\." "$L" &&
    { ! grep -qE "skipped mod '|^[[:space:]]*Installing [^ ]+ " "$L" || grep -qE '^[[:space:]]*Installing Multiplayer ' "$L"; }
}
restore() { # backup folder: mod (and MOMI), net part, loader, installed.json as they were
  ld=$1/libmpshim.so   # another loader that cannot go back: fail before anything is touched (no MOMI run on every start)
  { [ ! -f "$ld" ] || cmp -s "$ld" "$SHIMDIR/libmpshim.so" || ld_writable; } || { log "the loader folder is read-only in Steam's container: run beta.sh on once"; return 1; }
  swap_in "$1/mod" "$MT_MOD_DEST" && momi && swap_in "$1/net" "$MP/net" || return 1
  if [ -f "$ld" ] && ! cmp -s "$ld" "$SHIMDIR/libmpshim.so"; then cp "$ld" "$SHIMDIR/libmpshim.so.new" && mv -f "$SHIMDIR/libmpshim.so.new" "$SHIMDIR/libmpshim.so" || return 1; fi
  if [ -f "$1/installed.json" ]; then cp "$1/installed.json" "$U/installed.json"; else rm -f "$U/installed.json"; fi
  rm -f "$MP/net.running"
}

mkdir -p "$U" || exit 1
[ -f "$MP/net/setup.env" ] || { log "no net/setup.env: an update installs here after the setup ran once more"; exit 0; }
. "$MP/net/setup.env"

# AP-38: the partner's pictures set (art_rx.zip, written by the net part) arrived after the last build: built into the pictures
# mod (tools/art_build.py checks every entry; her own pictures win), then MOMI. The game's own pictures are the floor.
# Not with a staged update (its own MOMI runs follow; the set waits one start, the time limit stays the update's). art_rx.built
# names the set tried (art_rx.sha of the net part), written first: a set that breaks the build is never tried again, and the mod
# promises nothing for it (MpLooks.gml). A set that fails costs only itself: her own pictures are built again without it.
A=$MP/art_rx.zip
art() { timeout 120 python3 -I "$MT_ART_BUILD" "$MT_IMG_SRC" "$MT_IMG_DEST" --game "$MT_GAME" --pack "$MP/art_set.zip" "$@" >>"$U/pictures-log.txt" 2>&1; }
if [ -f "$A" ] && [ ! -L "$A" ] && [ "$A" -nt "$MP/art_rx.built" ] && [ ! -f "$U/installing" ] && [ ! -f "$U/staged.json" ]; then
  cat "$MP/art_rx.sha" >"$MP/art_rx.built" 2>/dev/null || : >"$MP/art_rx.built"
  : >"$U/pictures-log.txt"
  if [ -z "${MT_ART_BUILD:-}" ] || [ ! -f "$MT_ART_BUILD" ] || [ ! -f "$MT_MOD_DEST/gml/MpLooks.gml" ]; then
    : >"$MP/art_rx.setup"; log "pictures: the partner's set waits for the setup to run once more"   # the mod says so (MpLooks.gml)
  elif art --received "$A" && ! grep -q '^LEFT OUT received set refused' "$U/pictures-log.txt" && momi_once; then
    log "pictures: the partner's set is built in"
  else
    log "pictures: the partner's set could not be used (pictures-log.txt); her own pictures only"
    art || rm -rf "$MT_IMG_DEST" "$MT_IMG_DEST.new" "$MT_IMG_DEST.old"
    momi || log "pictures: MOMI failed even without the pictures mod: run the setup"
  fi
fi

I=$U/installing   # "<id> <backup>" while an install is between its backup and its end
if [ -f "$I" ]; then
  read -r id bk <"$I"
  case $bk in "$MT_APP_DIR"/backups/vor-*) ;; *) rm -f "$I"; bk= ;; esac
  if [ -n "$bk" ] && restore "$bk"; then
    rm -f "$I"; tries_set "$id" $(($(tries "$id") + 1)); status failed 0 "" false; log "the last install of $id was cut off: back to $bk"
  elif [ -n "$bk" ]; then status needs_setup 0 "" false; log "the last install was cut off and its backup could not be put back: run the setup"; exit 0; fi
fi

P=$U/installed.pending
if [ -f "$P" ]; then
  read -r n id bk <"$P"
  case $n in [0-2]) ;; *) n=0 ;; esac   # 08 or a huge number would end sh's arithmetic
  case $bk in "$MT_APP_DIR"/backups/vor-*) ;; *) log "installed.pending names no backup"; rm -f "$P"; n=0 ;; esac
  n=$((n + 1))
  if [ "$n" -ge 3 ]; then
    log "two starts after the install of $id ended early: back to $bk"
    if restore "$bk"; then tries_set "$id" 3; rm -f "$P"; status rolled_back 0 "" true; log "back to the state before the install"
    else status needs_setup 0 "" false; log "the backup could not be put back: run the setup"; fi
    exit 0
  fi
  echo "$n $id $bk" >"$P"
fi

S=$U/staged.json
[ -f "$S" ] || exit 0
seq=$(field seq "$S") ver=$(field version "$S") id=$(field id "$S") dry=$(field dry_run "$S")
case $seq in ''|*[!0-9]*) log "staged.json without a seq"; exit 0 ;; esac
case $ver in ''|[._-]*|*[!A-Za-z0-9._-]*) log "staged.json: the version is no file name"; exit 0 ;; esac
case $id in *[!0-9a-f]*|'') log "staged.json without an id"; exit 0 ;; esac
D=$U/staged-$seq
[ "${4:-}" = "$seq" ] || { log "staged.json names seq $seq, not the seq the loader checked (${4:-none}): not installed"; exit 0; }
[ "$(tries "$id")" -lt 3 ] || { status needs_setup "$seq" "$ver" false; exit 0; }
drop() { rm -f "$S"; rm -rf "$D"; }
if [ "${3:-}" != ok ]; then   # the shim's check against the signed head: a try, dropped, the net part fetches it again
  tries_set "$id" $(($(tries "$id") + 1)); drop; status failed "$seq" "$ver" false; log "seq $seq not installed: ${3:-not checked}"; exit 0
fi
mark=$(awk 'NR == 1 { print $1 }' "$MP/channel" 2>/dev/null)   # as update_channel in net_main.c: a stable installation ignores the wish
want=$(awk 'NR == 1 { print $1 }' "$MP/channel_want" 2>/dev/null)
[ "$mark" != stable ] || want=stable
case $want in beta|stable) ;; *) want=$mark; [ "$want" = beta ] || want=stable ;; esac
ch=$(field channel "$S"); case $ch in beta) ;; *) ch=stable ;; esac
[ "$ch" = "$want" ] || { drop; log "seq $seq is for the $ch channel, this installation wants $want: dropped"; exit 0; }
if [ "$dry" = true ]; then tries_set "$id" 3; drop; status dryrun_ok "$seq" "$ver" false; log "dry run $seq: nothing replaced"; exit 0; fi
if [ ! -f "$D/net/libmpnet.so" ] || [ ! -f "$D/mod/manifest.json" ]; then
  tries_set "$id" 3; drop; status needs_setup "$seq" "$ver" false; log "seq $seq has no Linux part"; exit 0
fi

NL=$D/loader/libmpshim.so   # the new loader; none when the bundle brings none or the one that runs
{ [ -f "$NL" ] && ! cmp -s "$NL" "$SHIMDIR/libmpshim.so"; } || NL=
RO=   # "loader_read_only" in mp_update.json when the new loader stays out
if [ -n "$NL" ] && ! ld_writable; then
  if [ "$(field abi "$S")" != "${5:-}" ]; then
    status needs_setup "$seq" "$ver" false loader_read_only; log "seq $seq needs the new loader, but the loader folder is read-only in Steam's container: run beta.sh on once"; exit 0
  fi
  NL= RO=loader_read_only; log "the loader folder is read-only in Steam's container: seq $seq without its loader; for the new loader run beta.sh on once"
fi
B=$MT_APP_DIR/backups/vor-update-$ver-$(date +%Y%m%d-%H%M%S)
while [ -e "$B" ]; do sleep 1; B=$MT_APP_DIR/backups/vor-update-$ver-$(date +%Y%m%d-%H%M%S); done
if ! { mkdir -p "$B" && cp -a "$MT_MOD_DEST" "$B/mod" && cp -a "$MP/net" "$B/net" && cp -a "$SHIMDIR/libmpshim.so" "$B/" &&
       { [ ! -f "$U/installed.json" ] || cp -a "$U/installed.json" "$B/"; } && { [ ! -d "$MP/../saves" ] || cp -a "$MP/../saves" "$B/saves"; }; }; then
  rm -rf "$B"; log "the backup failed (disk full?); nothing was changed"; exit 0
fi
K=$MT_APP_DIR/backups   # only backups of the beta tools (beta.sh, Beta.ps1, this script); the 5.5 setup's vor-5.5.x are not ours
ls -1dt "$K"/vor-beta-*/ "$K"/vor-55-*/ "$K"/vor-restore-*/ "$K"/vor-update-*/ 2>/dev/null | grep -vxF "$B/" | tail -n +3 | grep -vxF "${bk:-$B}/" |
  while IFS= read -r o; do rm -rf -- "${o%/}"; done   # this one, the two newest others and the one a pending rollback needs
echo "$id $B" >"$I"
status installing "$seq" "$ver" false
log "installing seq $seq ($ver), backup $B"
if ! { swap_in "$D/mod" "$MT_MOD_DEST" && momi; }; then
  n=$(($(tries "$id") + 1)); tries_set "$id" "$n"
  if restore "$B"; then rm -f "$I"; log "MOMI did not build the new mod (try $n of 3); the old one is back"; [ "$n" -lt 3 ] || drop
    if [ "$n" -lt 3 ]; then status failed "$seq" "$ver" false; else status needs_setup "$seq" "$ver" false; fi
  else status needs_setup "$seq" "$ver" false; log "MOMI failed and the old mod could not be put back: run the setup"; fi
  exit 0
fi
N=$MP/net/mpnet-$ver.so
cp "$D/net/libmpnet.so" "$N.new" && mv -f "$N.new" "$N" && printf '%s\n' "$ver" >"$MP/net/current.new" && mv -f "$MP/net/current.new" "$MP/net/current" &&
  { [ -z "$NL" ] || { cp "$NL" "$SHIMDIR/libmpshim.so.new" && mv -f "$SHIMDIR/libmpshim.so.new" "$SHIMDIR/libmpshim.so"; }; } ||
  { restore "$B" && rm -f "$I"; tries_set "$id" 3; status needs_setup "$seq" "$ver" false; log "the net part or the loader could not be put in place"; exit 0; }
printf '{"seq":%s,"version":"%s","id":"%s","channel":"%s"}' "$seq" "$ver" "$id" "$ch" >"$U/installed.json.new" && mv -f "$U/installed.json.new" "$U/installed.json"
echo "1 $id $B" >"$P"
rm -f "$MP/net.running" "$MP/shim.starting"
drop
rm -f "$I"
status installed "$seq" "$ver" true "$RO"
log "installed seq $seq ($ver)"
