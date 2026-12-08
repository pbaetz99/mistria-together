#!/usr/bin/env bash
# Proton-Labor (S54): Windows-EXE des Spiels unter Proton-GE in derselben headless-gamescope-Huelle wie tools/lab.sh.
# Alles unter $L (eigene Depot-Kopie, eigene Proton-GE-Kopie, eigener Prefix, Labor-HOME). Kein Steam, kein Konto.
# Danach gehen tools/lab.sh shot|key|click|log a und tools/mmapi.py a ... mit MISTRIA_LAB=$L unveraendert.
set -euo pipefail
L="${MISTRIA_LAB:-$HOME/.cache/mistria-lab-proton}"; dir="$L/a"
GAME="$L/home/.local/share/Steam/steamapps/common/Fields of Mistria"
unit="mistria-lab-proton-a-$(date +%s)"
[[ -f "$dir/gs.unit" ]] && systemctl --user is-active --quiet "$(cat "$dir/gs.unit").scope" && { echo "laeuft schon"; exit 0; }
rm -f "$dir/gs.display" "$dir/gs.wl"
( cd "$GAME" && exec env -u WAYLAND_DISPLAY -u SteamAppId -u SteamGameId HOME="$L/home" \
    STEAM_COMPAT_DATA_PATH="$L/compat" STEAM_COMPAT_CLIENT_INSTALL_PATH="$L/steam-none" MP_LAB_FAKE_STEAM=1 PROTONFIXES_DISABLE=1 \
    WINEDEBUG="${WINEDEBUG:--all}" MISTRIA_GAME_ARGS="${MISTRIA_GAME_ARGS---debug-tools=true}" \
    systemd-run --user --scope --quiet --unit="$unit" -p CPUWeight=20 -p IOWeight=20 nice -n 10 \
    gamescope --backend headless -W 1920 -H 1080 -w 1920 -h 1080 -- \
    sh -c 'echo "$GAMESCOPE_WAYLAND_DISPLAY" > "$1"; echo "$DISPLAY" > "$0"; exec "$2/proton" waitforexitandrun ./FieldsOfMistria.exe $MISTRIA_GAME_ARGS' \
    "$dir/gs.display" "$dir/gs.wl" "$L/proton-ge" ) >"$dir/gs.out" 2>&1 &
echo $! >"$dir/gs.pid"; echo "$unit" >"$dir/gs.unit"
echo "gestartet: gamescope $(cat "$dir/gs.pid"), Unit $unit"
