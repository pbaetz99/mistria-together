#!/usr/bin/env bash
# MOMI in the lab 3 copy only: copy the converter output as mod MtArea, run MOMI, print the lines that matter. Needs env.sh of lab 3 sourced.
set -euo pipefail
mkdir -p "$MISTRIA_LAB_HOME/mistria-mods/MtArea"
cp -a "$(dirname "$0")/mod/." "$MISTRIA_LAB_HOME/mistria-mods/MtArea/"
MOMI="$HOME/.local/opt/momi/v0.18.0/ModsOfMistriaInstaller-cli-linux"; LOG="$XDG_CACHE_HOME/${1:-wayb}.log"; mkdir -p "$XDG_CACHE_HOME"
( cd "$(dirname "$MOMI")" && HOME="$MISTRIA_LAB_HOME" timeout 600 "$MOMI" </dev/null >"$LOG" 2>&1 ) || true
grep -v "not namespaced\|Console.ReadKey\|at System\." "$LOG" | sed -n '/Guessed Location/,$p' | grep -i "mtarea\|testgebiet\|location\|tmx\|skip\|error\|warn\|mod(s)\|compile gate\|room\|toml" | head -40
