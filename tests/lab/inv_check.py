#!/usr/bin/env python3
"""The judging part of tests/lab/inv.sh (S06): what counts as a new ERROR line, what a Solo profile may contain, what a game without
the mod looks like in its log. Offline test: python3 -I tests/lab/test_inv_check.py
  inv_check.py errors <log> <from_line> [allow-regex ...]   prints new ERROR lines (exit 1 if any)
  inv_check.py solo <prof.json>                              prints jobs that must not run without a co-op role (exit 1 if any)
  inv_check.py loaded <log>                                  exit 0 if the log shows a finished load of a save"""
import json, re, sys
from pathlib import Path

ERROR = re.compile(r"(^|[\s\[])ERROR\b|\[ERROR\]")
# Without a role mt_frame returns right after f_chests, f_pre and f_role (MpBoot.gml); frame_dt is the game's own frame time.
SOLO_OK = ("f_chests", "f_pre", "f_role", "frame_dt", "tick_hist", "grid_dx_dy_n")
# The lab game has no Steam: this line is in every log and no mod problem.
DEFAULT_ALLOW = (r"steam\.rs:46",)
LOADED = re.compile(r"Finished load in [0-9.]+s")


def new_errors(lines, from_line, allow=()):
    skip = [re.compile(a) for a in allow]
    return [l for l in lines[from_line:] if ERROR.search(l) and not any(s.search(l) for s in skip)]


def errors_in_file(path, from_line, allow=()):
    p = Path(path)
    return new_errors(p.read_text(errors="replace").splitlines(), from_line, allow) if p.exists() else []


def solo_violations(prof):
    if not isinstance(prof, dict):
        return ["kein Profil (mp_lab_prof aus)"]
    return sorted(k for k in prof if k not in SOLO_OK)


def loaded(lines):
    return any(LOADED.search(l) for l in lines)


def main(argv):
    if len(argv) >= 4 and argv[1] == "errors":
        bad = errors_in_file(argv[2], int(argv[3]), list(DEFAULT_ALLOW) + argv[4:])
        print("\n".join(bad))
        return 1 if bad else 0
    if len(argv) == 3 and argv[1] == "solo":
        bad = solo_violations(json.load(open(argv[2])))
        print(" ".join(bad))
        return 1 if bad else 0
    if len(argv) == 3 and argv[1] == "loaded":
        return 0 if loaded(Path(argv[2]).read_text(errors="replace").splitlines()) else 1
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
