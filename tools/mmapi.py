#!/usr/bin/env python3
"""Call a function in a running lab game through the MMAPI debug agent (mod_data/mmapi/control.json).
Usage: mmapi.py <inst a|b> <fn|path> [args...]   e.g. mmapi.py b mp_lab_use 2 0 1
       mmapi.py a global.__ari.modify_gold 100
Numbers are passed as numbers. Prints the agent's last_call record. The agent must be on
(lab.sh cmd <inst> "mmapi agent on")."""
import json, os, sys, time

LAB = os.environ.get("MISTRIA_LAB", os.path.expanduser("~/.cache/mistria-lab"))


def arg(v):
    if v in ("true", "false"):  # mp_lab_ghost_rec / mp_lab_probe compare with a real boolean
        return v == "true"
    try:
        return int(v)
    except ValueError:
        try:
            return float(v)
        except ValueError:
            return v


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("a", "b"):
        sys.exit(__doc__)
    inst, fn, args = sys.argv[1], sys.argv[2], [arg(a) for a in sys.argv[3:]]
    d = os.path.join(LAB, inst, "data/FieldsOfMistria/mod_data/mmapi")
    ctl, st = os.path.join(d, "control.json"), os.path.join(d, "state.json")
    rev = 1
    if os.path.exists(ctl):
        rev = json.load(open(ctl)).get("rev", 0) + 1
    tmp = ctl + ".tmp"
    cmd = {"op": "call", "path": fn} if "." in fn else {"op": "call", "fn": fn}  # path: global.__ari.modify_gold
    cmd["args"] = args
    json.dump({"rev": rev, "emit": True, "commands": [cmd]}, open(tmp, "w"))
    os.replace(tmp, ctl)
    for _ in range(60):  # up to 6 s
        time.sleep(0.1)
        try:
            s = json.load(open(st))
        except (OSError, ValueError):
            continue
        if s.get("applied_rev", 0) >= rev:
            print(json.dumps(s.get("last_call"), indent=1))
            return
    sys.exit("no answer from the agent (is it on? lab.sh cmd %s \"mmapi agent on\")" % inst)


if __name__ == "__main__":
    main()
