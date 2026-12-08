#!/usr/bin/env bash
# One matrix case in the lab: tests/lab/fall.sh <key> <H|J|B|F> [--frisch] [--paket NAME]
# key: q:<quest>, s:<scene>, brett:<quest>. Base state, preconditions, trigger, checks: tests/lab/fall.py.
set -euo pipefail
: "${MISTRIA_LAB:?MISTRIA_LAB setzen (Plan 2.2: sonst trifft es Labor 1)}"
exec python3 -I "$(dirname "$0")/fall.py" "$@"
