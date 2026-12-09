#!/usr/bin/env bash
# One matrix case in the lab: tests/lab/fall.sh <key> <H|J|B|F> [--frisch] [--paket NAME]
# key: q:<quest>, s:<scene>, brett:<quest>. Base state, preconditions, trigger, checks: tests/lab/fall.py.
set -euo pipefail
source "$(dirname "$0")/labguard.sh"; lab_guard || exit 3  # plan I6: all five lab variables set, port not 7777 (else lab 1 or live)
exec python3 -I "$(dirname "$0")/fall.py" "$@"
