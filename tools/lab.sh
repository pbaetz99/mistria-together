#!/usr/bin/env bash
# Testlabor: Spielinstanzen in unsichtbaren gamescope-Bildschirmen (--backend headless, echte GPU),
# je mit eigenem XDG_DATA_HOME. Der echte Spielstand-Ordner (~/.local/share/FieldsOfMistria) bleibt unberührt.
# Xvfb geht nicht: die Spiel-Engine bricht dort beim Fenster ab (sdl-backend window.rs:105).
# Aufruf: lab.sh start|stop|shot|key|click|type|move|log|relay|win|continue|newgame|coop|role|cmd <inst> [args]
#   inst: a oder b. Klick-Koordinaten in voller Größe 1920x1080 (Screenshots sind halb so groß).
set -euo pipefail

LAB="${MISTRIA_LAB:-$HOME/.cache/mistria-lab}"
# Eigene Spielkopie (tools/deploy.sh installiert nur dorthin) und eigener Port: das echte Spiel bleibt unberührt.
GAME="${MISTRIA_GAME:-$HOME/.cache/mistria-lab/home/.local/share/Steam/steamapps/common/Fields of Mistria}"
PORT="${MISTRIA_LAB_PORT:-7778}"
RELAY="${MISTRIA_RELAY:-$(cd "$(dirname "$0")/.." && pwd)/relay/MistriaTogether.Relay/bin/Release/net10.0/mt-relay}"
REAL_SETTINGS="$HOME/.local/share/FieldsOfMistria/settings.json"
W=${LAB_W:-1920} H=${LAB_H:-1080}  # LAB_W/LAB_H: other screen shapes (title art at 32:9)

cmd="${1:?start|stop|shot|key|click|type|move|log|relay|win}"
inst="${2:?Instanz a oder b}"
shift 2
case "$inst" in a|b) ;; *) echo "Instanz a oder b" >&2; exit 2 ;; esac
dir="$LAB/$inst"
fom="$dir/data/FieldsOfMistria"

alive() { [[ -f "$1" ]] && kill -0 "$(cat "$1")" 2>/dev/null; }
use_display() { export DISPLAY; DISPLAY="$(cat "$dir/gs.display")"; }
game_win() { use_display; xdotool search --class FieldsOfMistria 2>/dev/null | tail -n 1; }

lab_settings() {
  local target="$fom/settings.json"
  [[ -f "$target" ]] && return 0
  mkdir -p "$fom"
  python3 -I - "$REAL_SETTINGS" "$target" "$W" "$H" <<'PY'
import json, sys
src, dst, w, h = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
d = json.load(open(src))
d["settings"].update(open_fscreen=False, borderless_fullscreen=False, pause_on_unfocus=False,
                     pause_audio_on_unfocus=False, global_volume=0, send_analytics=False,
                     vsync=1, low_spec_mode=True, window_x=w, window_y=h)
json.dump(d, open(dst, "w"), indent=2)
PY
}

case "$cmd" in
  start)
    if alive "$dir/gs.pid"; then echo "läuft schon: gamescope $(cat "$dir/gs.pid")"; exit 0; fi
    lab_settings
    # MMAPI-Debug-Agent an (tools/mmapi.py): nur im Laborordner, nie im echten Spielstand.
    mkdir -p "$fom/mod_data/mmapi"; [[ -f "$fom/mod_data/mmapi/mmapi.json" ]] || echo '{"debug_enabled": true}' >"$fom/mod_data/mmapi/mmapi.json"
    rm -f "${dir:?}/gs.display" "${dir:?}/gs.wl"
    # --debug-tools=true schaltet die Spielkonsole (F2) frei, nur im Labor.
    # Laborspiel ohne Steam: das Spiel setzt seine AppID selbst; nur ein HOME ohne ~/.steam verhindert, dass Steam
    # es als laufendes Spiel des Nutzers führt (gameprocess_log: "adding PID ... as a tracked process").
    # MISTRIA_LAB_STEAM=1 meldet es wieder an (falls etwas ohne Steam fehlt).
    # Läuft neben dem echten Spiel weiter (eigenes HOME, Port 7778). Eigene Scope-Unit mit CPU-/IO-Gewicht 20: ananicy-cpp
    # hebt gamescope auf nice -12, das Gewicht gibt dem echten Spiel trotzdem Vorrang. vsync=1 (lab_settings) begrenzt auf
    # 60 fps: ungebremst nahm ein Laborspiel ~50 % der GPU.
    steam_env=(-u SteamAppId -u SteamGameId HOME="$LAB/home"); [[ "${MISTRIA_LAB_STEAM:-0}" == 1 ]] && steam_env=(SteamAppId=2142790 SteamGameId=2142790)
    # Optional shim (native/shim-spike): MISTRIA_LAB_SHIM=/pfad/libmpshim.so preloads the shim into the game only (not gamescope);
    # MISTRIA_LAB_FAKE_STEAM=1 additionally preloads libmpshim_labfake.so from the same folder (lab without Steam). Log: $fom/momi_mp/shim.log.
    # MISTRIA_LAB_GATES=1 puts libmpgates.so (lab-only measurement, gates.c) between shim and fake. Log: $fom/momi_mp/gates.log.
    if [[ -n "${MISTRIA_LAB_SHIM:-}" ]]; then
      pre="$MISTRIA_LAB_SHIM"; sd="$(dirname "$MISTRIA_LAB_SHIM")"
      [[ "${MISTRIA_LAB_GATES:-0}" == 1 ]] && pre+=":$sd/libmpgates.so"
      [[ "${MISTRIA_LAB_FAKE_STEAM:-0}" == 1 ]] && pre+=":$sd/libmpshim_labfake.so"
      steam_env+=(MP_SHIM_PRELOAD="$pre")
    fi
    ( cd "$GAME" && exec env -u WAYLAND_DISPLAY "${steam_env[@]}" XDG_DATA_HOME="$dir/data" \
        MISTRIA_GAME_ARGS="${MISTRIA_GAME_ARGS---debug-tools=true}" \
        systemd-run --user --scope --quiet -p CPUWeight=20 -p IOWeight=20 nice -n 10 gamescope --backend headless -W $W -H $H -w $W -h $H -- \
        sh -c 'echo "$GAMESCOPE_WAYLAND_DISPLAY" > "$1"; echo "$DISPLAY" > "$0"; [ -z "$MP_SHIM_PRELOAD" ] || export LD_PRELOAD="$MP_SHIM_PRELOAD"; SDL_VIDEODRIVER=x11 exec ./FieldsOfMistria $MISTRIA_GAME_ARGS' \
        "$dir/gs.display" "$dir/gs.wl" ) \
        >"$dir/gs.out" 2>&1 &
    echo $! >"$dir/gs.pid"
    for _ in $(seq 60); do [[ -s "$dir/gs.display" ]] && [[ -n "$(game_win)" ]] && break; sleep 1; done
    echo "gestartet: gamescope $(cat "$dir/gs.pid"), DISPLAY $(cat "$dir/gs.display"), Fenster $(game_win)"
    ;;
  stop)
    for p in relay gs; do
      if alive "$dir/$p.pid"; then kill "$(cat "$dir/$p.pid")"; fi
      rm -f "${dir:?}/$p.pid"
    done
    ;;
  shot)  # lab.sh shot a [datei] -> PNG halbe Größe. gamescopectl statt import: XGetImage hängt sporadisch.
    out="${1:-$dir/shot.png}"
    rm -f "${dir:?}/full.png"
    GAMESCOPE_WAYLAND_DISPLAY="$(cat "$dir/gs.wl")" timeout 10 gamescopectl screenshot "$dir/full.png" >/dev/null
    for _ in $(seq 20); do [[ -s "$dir/full.png" ]] && break; sleep 0.25; done
    sleep 0.3  # Datei wird asynchron geschrieben
    magick "$dir/full.png" -resize 50% "$out" && echo "$out"
    ;;
  win)   game_win ;;
  key)   use_display; xdotool key --delay 80 "$@" ;;                  # z. B. key Escape Return
  type)  use_display; xdotool type --delay 60 "$*" ;;
  click) use_display; xdotool mousemove "$1" "$2" sleep 0.2 click 1 ;; # volle Koordinaten (1920x1080)
  move)  use_display; xdotool mousemove "$1" "$2" ;;
  log)   tail -n "${1:-30}" "$fom/log.txt" ;;
  cmd)   # lab.sh cmd a "add_item hoe" – Zeile in der Spielkonsole (F2) ausführen
    use_display; xdotool key F2 sleep 0.6 type --delay 25 "$*"; xdotool key Return sleep 0.6 key F2 ;;
  continue) use_display; xdotool mousemove 960 294 sleep 0.2 click 1 ;;  # Titel: „Continue“ (gemessen 06.12.2026, sieben Knöpfe)
  newgame)  use_display; xdotool mousemove 960 414 sleep 0.2 click 1 ;;  # Titel: „New Game“ (gemessen 06.12.2026)
  coop)     use_display; xdotool mousemove 960 654 sleep 0.2 click 1 ;;  # Titel: „Co-op“ (gemessen 06.12.2026; Knopfabstand 120, Logo 12 Zeilen hoch)
  role)  # lab.sh role a off|host|join – über den Debug-Agenten (die Zeile „Farm“ öffnet jetzt ein Auswahlfenster)
    python3 -I "$(dirname "$0")/mmapi.py" "$inst" mp_lab_role "${1:?off, host oder join}" ;;
  relay) # lab.sh relay a host | lab.sh relay b join [ip]
    mode="${1:?host oder join}"
    if alive "$dir/relay.pid"; then echo "Relay läuft schon: $(cat "$dir/relay.pid")"; exit 0; fi
    args=("$mode")
    [[ "$mode" == join ]] && args+=("${2:-127.0.0.1}")
    args+=(--port "$PORT" --code "${LAB_CODE:-lab-code-q9xr-7k2m}") # the relay refuses an empty or default code
    nice -n 10 "$RELAY" "${args[@]}" --dir "$fom/momi_mp" >"$dir/relay.out" 2>&1 </dev/null &
    echo $! >"$dir/relay.pid"
    echo "Relay $mode: $(cat "$dir/relay.pid"), Log $dir/relay.out"
    ;;
  *) echo "unbekannt: $cmd" >&2; exit 2 ;;
esac
