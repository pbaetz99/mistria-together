#!/usr/bin/env bash
# Prozesse der Labor-Scope-Unit (exakte PIDs aus der cgroup); leer, wenn die Unit beendet ist.
L="${MISTRIA_LAB:-$HOME/.cache/mistria-lab-proton}"; U="$(cat "$L/a/gs.unit" 2>/dev/null)"; [[ -n "$U" ]] || exit 0
CG="$(systemctl --user show -p ControlGroup --value "$U.scope" 2>/dev/null)"; [[ -n "$CG" && -f "/sys/fs/cgroup$CG/cgroup.procs" ]] || exit 0
for p in $(cat "/sys/fs/cgroup$CG/cgroup.procs"); do echo "$p $(tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | cut -c1-120)"; done
