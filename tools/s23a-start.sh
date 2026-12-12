#!/usr/bin/env bash
# S23a (gates A0.3/A0.4 on Linux with real Steam): starts the REAL game of this PC once with libmtmeasure.so (native/shim-spike/measure.c)
# preloaded. Direct start, not through Steam: nothing in the game folder changes and no Steam start option needs undoing. Steam must
# already run. The Steam overlay library is preloaded too, as Steam itself would, so Shift+Tab works. SDL_VIDEODRIVER=x11 keeps the
# window on XWayland, where xdotool reaches it by its window id.
#   tools/s23a-start.sh <outdir> [a04_seconds=0] [a04_delay_seconds=10]
# Writes <outdir>/mt_measure.log, game.out, game.pid. Ends nothing: quit the game in the game (or the one PID in game.pid).
set -euo pipefail
OUT="${1:?outdir}"; A04="${2:-0}"; DELAY="${3:-10}"
GAME="${MISTRIA_REAL_GAME:-$HOME/.local/share/Steam/steamapps/common/Fields of Mistria}"
LIB="$(cd "$(dirname "$0")/../native/shim-spike" && pwd)/libmtmeasure.so"
OVL="$HOME/.local/share/Steam/ubuntu12_64/gameoverlayrenderer.so"
[[ "$A04$DELAY" =~ ^[0-9]+$ ]] || { echo "seconds must be numbers" >&2; exit 2; }
[[ -f "$LIB" ]] || { echo "first: make -C native/shim-spike libmtmeasure.so" >&2; exit 1; }
[[ -x "$GAME/FieldsOfMistria" ]] || { echo "no game at $GAME" >&2; exit 1; }
pgrep -f '[s]teamrt64/steam' >/dev/null || { echo "Steam is not running" >&2; exit 1; }
for p in $(pgrep -x FieldsOfMistria || true); do                      # any running game, however it was started
  echo "a game runs already (pid $p, cwd $(readlink "/proc/$p/cwd" || true))" >&2; exit 1
done
mkdir -p "$OUT"
pre="$LIB"; [[ -f "$OVL" ]] && pre="$OVL:$LIB"
cd "$GAME"
setsid env -u WAYLAND_DISPLAY SDL_VIDEODRIVER=x11 SteamAppId=2142790 SteamGameId=2142790 SteamOverlayGameId=2142790 \
  MT_MEASURE_LOG="$OUT/mt_measure.log" MT_MEASURE_A04_S="$A04" MT_MEASURE_A04_DELAY_S="$DELAY" LD_PRELOAD="$pre" \
  ./FieldsOfMistria </dev/null >"$OUT/game.out" 2>&1 &
echo $! >"$OUT/game.pid"
echo "started pid $(cat "$OUT/game.pid"), log $OUT/mt_measure.log"
