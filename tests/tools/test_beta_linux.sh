#!/usr/bin/env bash
# Test for tools/linux/beta.sh (on, off, abort after every step, restore, status).
# Everything runs in a throw-away folder: own HOME, rebuilt game folder, systemctl and the 5.5 setup are stubs.
# Never touches the real game, Steam, the relay service or ~/.local/opt/mistria-relay.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="${KEEP_T:-$(mktemp -d)}" || exit 1
PIDS=()
cleanup() { local p; for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; [[ -n "${KEEP_T:-}" ]] || rm -rf "$T"; }; trap cleanup EXIT
export HOME="$T/home" MISTRIA_IN_TERM=1 MISTRIA_BETA_TEST=1 PATH="$T/bin:$PATH"
unset XDG_DATA_HOME MISTRIA_SHIM_DIR MISTRIA_EXPECTED_IMPORTS MISTRIA_SHIM_SRC MISTRIA_SHIM_DISABLE_RELAY MISTRIA_SETUP_NO_SERVICE MISTRIA_BETA_FAIL_AT
exec </dev/null
mkdir -p "$HOME" "$T/bin" "$T/svc"
fails=0
check() { if "${@:2}" >/dev/null 2>&1; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
same() { if diff "$2" <(snap) >"$T/diff.out" 2>&1; then echo "ok   $1"; else echo "FAIL $1"; head -8 "$T/diff.out"; fails=$((fails+1)); fi; }
has() { grep -qF -- "$2" "$1"; }
SAVE="$HOME/.local/share/FieldsOfMistria"; APPD="$HOME/.local/share/MistriaMultiplayer"
MODD="$APPD/momi-home/mistria-mods/Multiplayer"

# systemctl stub: state lives in files, calls are logged.
cat >"$T/bin/systemctl" <<EOS
#!/bin/sh
echo "\$*" >>"$T/systemctl.log"
S="$T/svc"
case "\$2" in
  is-enabled) [ -e \$S/enabled ] ;;
  is-active) [ -e \$S/active ] ;;
  enable) touch \$S/enabled; case "\$*" in *--now*) touch \$S/active;; esac ;;
  disable) rm -f \$S/enabled; case "\$*" in *--now*) rm -f \$S/active;; esac ;;
  start) touch \$S/active ;;
  stop) rm -f \$S/active ;;
  *) true ;;
esac
EOS
chmod +x "$T/bin/systemctl"
touch "$T/svc/enabled" "$T/svc/active"
[[ "$(command -v systemctl)" == "$T/bin/systemctl" ]] || { echo "stub not first in PATH"; exit 1; }

# Game folder, 5.5 state
STEAM="$HOME/.local/share/Steam"; GAME="$STEAM/steamapps/common/Fields of Mistria"
mkdir -p "$GAME" "$SAVE/saves" "$SAVE/momi_mp" "$SAVE/mod_data/mistria_together" "$MODD"
echo x >"$GAME/Maybe.toml"; echo farm1 >"$SAVE/saves/slot1"; echo fh >"$SAVE/mod_data/mistria_together/a.json"
echo snap >"$SAVE/momi_mp/world_snapshot.json"; echo rem >"$SAVE/momi_mp/remote.json"; echo log >"$SAVE/momi_mp/relay.log"
printf '{"version": "5.5.12"}' >"$MODD/manifest.json"
printf '"AppState"\n{\n\t"installdir"\t\t"Fields of Mistria"\n}\n' >"$STEAM/steamapps/appmanifest_2142790.acf"
grep -v '^#' "$ROOT/native/expected-imports.txt" >"$T/imports.txt"
mkgame() { { sed 's/.*/extern void &(void);/' "$T/imports.txt"; echo 'void *t[] = {'; sed 's/.*/&,/' "$T/imports.txt"; echo '0};'; } >"$T/g.c"
  gcc -shared -fPIC -o "$GAME/FieldsOfMistria" "$T/g.c"; }
mkgame
mkdir -p "$HOME/.local/opt/mistria-relay"; cp /usr/bin/sleep "$HOME/.local/opt/mistria-relay/mistria-relay-svc"

# Package: scripts, beta mod, shim, 5.5 package (stub setup)
PKG="$T/pkg"; mkdir -p "$PKG/Multiplayer" "$PKG/shim" "$PKG/zurueck"
cp "$ROOT"/tools/linux/*.sh "$PKG/"; cp "$ROOT/native/expected-imports.txt" "$PKG/"
printf '{"version": "1.0.0-beta.1"}' >"$PKG/Multiplayer/manifest.json"
echo 'int mpnet_start(void){return 0;}' >"$T/s.c"
gcc -shared -fPIC -o "$PKG/shim/libmpshim.so" "$T/s.c"; gcc -shared -fPIC -o "$PKG/shim/libmpnet.so" "$T/s.c"; echo 1.0.0-beta.1 >"$PKG/shim/VERSION"
cat >"$PKG/zurueck/setup.sh" <<EOS
#!/bin/sh
[ -n "\$FAKE_SETUP_FAIL" ] && exit 1
printf '{"version": "5.5.13"}' >"$MODD/manifest.json"
systemctl --user enable --now mistria-relay
EOS
BETA="bash $PKG/beta.sh"

snap() { (cd "$HOME" && find . \( -path ./.local/share/MistriaMultiplayer/backups -o -name beta.lock \) -prune -o -type f -print0 | sort -z | xargs -0 sha256sum
  find . -type d -not -path './.local/share/MistriaMultiplayer/backups*' | sort; ls "$T/svc"); }

snap >"$T/s55"
$BETA on >"$T/o1" 2>&1; rc=$?
check "on succeeds" test $rc -eq 0
check "marker says beta" has "$SAVE/momi_mp/channel" "beta 1.0.0-beta.1"
check "beta mod in place" has "$MODD/manifest.json" 1.0.0-beta.1
check "loader in place" test -f "$HOME/.local/share/momi/libmpshim.so"
check "net part in place" has "$SAVE/momi_mp/net/current" 1.0.0-beta.1
check "world copy moved aside" test ! -e "$SAVE/momi_mp/world_snapshot.json" -a ! -e "$SAVE/momi_mp/remote.json"
check "relay off (disabled, stopped)" test ! -e "$T/svc/enabled" -a ! -e "$T/svc/active"
check "launch option printed" has "$T/o1" 'LD_PRELOAD="$LD_PRELOAD'
BK=$(ls -d "$APPD"/backups/vor-beta-* | head -n1)
check "backup is complete (DONE, saves, mod, relay_was)" test -f "$BK/DONE" -a -f "$BK/saves/slot1" -a -f "$BK/mod/manifest.json" -a -f "$BK/relay_was"
check "backup holds the world copy" test -f "$BK/momi_mp/world_snapshot.json" -a -f "$BK/aside/world_snapshot.json"
snap >"$T/sbeta"
$BETA status >"$T/ost" 2>&1; check "status names beta" has "$T/ost" "beta 1.0.0-beta.1"
$BETA on >"$T/o2" 2>&1; check "second on changes nothing" has "$T/o2" "Already on beta"
same "second on: same state" "$T/sbeta"

$BETA off >"$T/o3" 2>&1; rc=$?
check "off succeeds" test $rc -eq 0
check "off: marker gone" test ! -e "$SAVE/momi_mp/channel"
check "off: loader and net part gone" test ! -e "$HOME/.local/share/momi/libmpshim.so" -a ! -e "$SAVE/momi_mp/net"
check "off: 5.5 mod back" has "$MODD/manifest.json" 5.5.13
check "off: relay on again" test -e "$T/svc/enabled" -a -e "$T/svc/active"
check "off: saves untouched" has "$SAVE/saves/slot1" farm1
check "off: backup vor-55 complete" test -f "$(ls -d "$APPD"/backups/vor-55-* | head -n1)/DONE"
# back to the exact 5.5 start state (world copy files and mod version are what a real 5.5 run would recreate)
printf '{"version": "5.5.12"}' >"$MODD/manifest.json"; cp "$BK/momi_mp/world_snapshot.json" "$BK/momi_mp/remote.json" "$SAVE/momi_mp/"
same "round trip: back to the 5.5 state" "$T/s55"

for p in on-backup on-relay on-aside on-mod on-shim on-marker; do
  MISTRIA_BETA_FAIL_AT=$p $BETA on >"$T/oa-$p" 2>&1; rc=$?
  check "abort after $p: exit 1" test $rc -eq 1
  same "abort after $p: 5.5 state whole" "$T/s55"
done
check "abort undid the relay change (start called)" has "$T/systemctl.log" "--user start mistria-relay"

# relay still running: stop without change
"$HOME/.local/opt/mistria-relay/mistria-relay-svc" 120 & RP=$!; PIDS+=("$RP")
$BETA on >"$T/orun" 2>&1; rc=$?
check "running relay: on refuses" test $rc -eq 1
check "running relay: message" has "$T/orun" "relay is still running"
same "running relay: 5.5 state whole" "$T/s55"
kill "$RP"; wait "$RP" 2>/dev/null

# game running: refuse
cp /usr/bin/sleep "$GAME/FieldsOfMistria"; ( exec -a FieldsOfMistria "$GAME/FieldsOfMistria" 120 ) 2>/dev/null &
GP=$!; PIDS+=("$GP"); sleep 0.3
$BETA on >"$T/ogame" 2>&1; rc=$?
check "game running: on refuses" test $rc -eq 1
check "game running: message" has "$T/ogame" "is running"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null; mkgame
same "game running: 5.5 state whole" "$T/s55"

# abort after every step of off: always the whole beta state
$BETA on >"$T/oon2" 2>&1; snap >"$T/sbeta"
for p in off-backup off-setup off-shim off-marker; do
  MISTRIA_BETA_FAIL_AT=$p $BETA off >"$T/of-$p" 2>&1; rc=$?
  check "abort after $p: exit 1" test $rc -eq 1
  same "abort after $p: beta state whole" "$T/sbeta"
done
FAKE_SETUP_FAIL=1 $BETA off >"$T/ofs" 2>&1; rc=$?
check "failing 5.5 setup: exit 1" test $rc -eq 1
same "failing 5.5 setup: beta state whole" "$T/sbeta"

# restore
echo farm2 >"$SAVE/saves/slot1"
STAMP=$(basename "$BK" | sed 's/^vor-beta-//')
$BETA restore ../x >"$T/or1" 2>&1; check "restore refuses a bad time" test $? -ne 0
$BETA restore "$STAMP" >"$T/or2" 2>&1; rc=$?
check "restore succeeds" test $rc -eq 0
check "restore: saves back" has "$SAVE/saves/slot1" farm1
check "restore: safety backup made" test -n "$(ls -d "$APPD"/backups/vor-restore-* 2>/dev/null)"
check "restore: no leftovers" test ! -e "$SAVE/saves.vorher" -a ! -e "$SAVE/saves.restoring"
$BETA restore 20000101-000000 >/dev/null 2>&1; check "restore without backup refuses" test $? -ne 0

[[ $fails -eq 0 ]] && echo ALLE GRUEN || { echo "$fails FEHLER"; exit 1; }
