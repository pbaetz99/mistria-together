#!/usr/bin/env python3
"""LAB ONLY, gates A0.1/A0.2 (docs/v6-gates-2026-12-06.md): watch a game process from outside, without strace/ltrace.
Usage: gates-watch.py <pid> [period_ms=50] [dir=game folder or any *.zip]
Prints wall-clock ms lines when it changes: which fds and mappings of the process point into dir (default: *.zip files),
thread count, and when the process is a zombie or gone. Ends then."""
import os, sys, time


def snap(pid, d):
    fds, maps = set(), set()
    try:
        for fd in os.listdir(f"/proc/{pid}/fd"):
            try:
                t = os.readlink(f"/proc/{pid}/fd/{fd}")
            except OSError:
                continue
            if t.startswith(d) if d else t.endswith(".zip"):
                fds.add(os.path.basename(t))
        with open(f"/proc/{pid}/maps") as f:
            for line in f:
                t = line.rstrip().split(maxsplit=5)[-1] if line.count(" ") >= 5 else ""
                if t.startswith(d) if d else t.endswith(".zip"):
                    maps.add(os.path.basename(t))
        with open(f"/proc/{pid}/stat") as f:
            st = f.read().rsplit(")", 1)[1].split()
        return (sorted(fds), sorted(maps), st[0], int(st[17]))
    except (FileNotFoundError, ProcessLookupError):
        return None


def main():
    pid = int(sys.argv[1])
    per = int(sys.argv[2]) / 1000 if len(sys.argv) > 2 else 0.05
    d = sys.argv[3] if len(sys.argv) > 3 else ""
    last = ()
    while True:
        s = snap(pid, d)
        now = "%.3f" % time.time()
        if s is None:
            print(now, "gone", flush=True)
            return
        if s[:2] + s[3:] != last:  # state R/S flips are noise
            print(now, "fds=%s maps=%s state=%s threads=%d" % s, flush=True)
            last = s[:2] + s[3:]
        if s[2] == "Z":
            print(now, "zombie", flush=True)
            return
        time.sleep(per)


if __name__ == "__main__":
    main()
