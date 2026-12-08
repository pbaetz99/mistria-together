#!/usr/bin/env python3
"""The judging part of tests/lab/inv.sh (S06): what counts as a new ERROR line, what a Solo profile may contain, what a game without
the mod looks like in its log. Offline test: python3 -I tests/lab/test_inv_check.py
  inv_check.py errors <log> <from_line> [allow-regex ...]   prints new ERROR lines, crashes and the mod's own failure lines (exit 1 if any; a missing log is a finding)
  inv_check.py errs <errs.json>                              prints the non-zero error counters of the mod (mp_lab_ver) (exit 1 if any or unreadable)
  inv_check.py solo <prof.json>                              prints jobs that must not run without a co-op role, or why the profile proves nothing (exit 1 if any)
  inv_check.py loaded <log>                                  exit 0 if the log shows a finished load of a save"""
import json, re, sys
from pathlib import Path

# ERROR lines of the game and relay, crashes, and the mod's own caught failures: the mod logs them as "[MT] <where> failed: <why>" or "[MT] ... error: <why>"
# (mp_prog_err, mp_npc_fail), not as ERROR; mmapi.log and relay.out carry ERROR/FATAL/panicked/Unhandled exception.
ERROR = re.compile(r"(^|[\s\[])ERROR\b|\[ERROR\]|\bFATAL\b|panicked at|Unhandled exception|^Traceback \(most recent|(?i:\[MT\][^\n]*(\bfailed:|\bfailed$|\berror:|\bexception\b))", re.M)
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
    if not p.exists():
        return [f"Logdatei fehlt: {p.name} (ohne Log kein Urteil)"]
    return new_errors(p.read_text(errors="replace").splitlines(), from_line, allow)


def errs_violations(errs):
    """The mod's per-place error counters (mp_prog_err) must all be zero after a smoke run."""
    if not isinstance(errs, dict):
        return ["Fehlerzähler nicht lesbar (mp_lab_ver)"]
    return [f"{k}={v}" for k, v in sorted(errs.items()) if v]


def solo_violations(prof):
    if not isinstance(prof, dict):
        return ["kein Profil (mp_lab_prof aus)"]
    if "f_role" not in prof:  # f_role runs in every frame of the loop: without it the loop did not run and "no forbidden job" proves nothing
        return ["f_role fehlt (die Schleife lief nicht, das Profil beweist nichts)"]
    return sorted(k for k in prof if k not in SOLO_OK)


def read_json(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError):
        return None


def loaded(lines):
    return any(LOADED.search(l) for l in lines)


def main(argv):
    if len(argv) >= 4 and argv[1] == "errors":
        bad = errors_in_file(argv[2], int(argv[3]), list(DEFAULT_ALLOW) + argv[4:])
        print("\n".join(bad))
        return 1 if bad else 0
    if len(argv) == 3 and argv[1] == "errs":
        bad = errs_violations(read_json(argv[2]))
        print(" ".join(bad))
        return 1 if bad else 0
    if len(argv) == 3 and argv[1] == "solo":
        bad = solo_violations(read_json(argv[2]))
        print(" ".join(bad))
        return 1 if bad else 0
    if len(argv) == 3 and argv[1] == "loaded":
        return 0 if loaded(Path(argv[2]).read_text(errors="replace").splitlines()) else 1
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
