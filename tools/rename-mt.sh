#!/usr/bin/env bash
# Mechanical rename to "Mistria Together" (plan: plans/rename-mistria-together.md, section 4.1).
# Case-sensitive, anchored, repeatable; works on the tracked files of a checkout, so it can be run on side branches too.
#   rename-mt.sh prefix [--dry-run] [checkout]   GML identifiers and macros -> mt_ / MT_, locale folder, log tag [MT]
#   rename-mt.sh relay  [--dry-run] [checkout]   relay project, namespaces, exe names -> MistriaTogether.Relay / mt-relay
# --dry-run prints the hits per rule and the files that would be renamed, and changes nothing.
# Old names are written in pieces here on purpose: this file must not carry them as plain text (check-names.sh).
# Not touched by any rule: ConnectionKey and wire strings (momi-mp, momi-mp-udp/2, momi-mp-upd/2, momi1, MMPUPD01,
# MMPU-v1), momi_mp channel files, mp_* names, Mp*.gml, the MMAPI mod name value (changes by hand in the
# "mod adopts legacy data" commit), manifest name and author.
set -euo pipefail

stage="${1:?prefix|relay}"; shift
dry=0; [[ "${1:-}" == --dry-run ]] && { dry=1; shift; }
root="$(cd "${1:-$(dirname "$0")/..}" && pwd)"

exec python3 -I - "$stage" "$dry" "$root" <<'PY'
import os, re, subprocess, sys

stage, dry, root = sys.argv[1], sys.argv[2] == "1", sys.argv[3]
OLD = "deu" + "lo"                       # old code prefix, in pieces
OLDU = OLD.upper()
MM = "Momi" + "Mp"                       # old relay project name, in pieces

# (regex, replacement, description); applied in this order.
PREFIX_RULES = [
    (r"__%s_multiplayer_runtime\b" % OLD, "__mt_runtime", "runtime accessor"),
    (r"__%s_multiplayer\b" % OLD, "__mt", "runtime global"),
    (r"__%s_mp_locale\b" % OLD, "__mt_locale", "locale accessor/global"),
    (r"%s_multiplayer_locale\b" % OLD, "mt_locale", "locale folder / macro value"),
    (r"(?<![A-Za-z0-9_])%s_multiplayer_([a-z0-9_]+)" % OLD, r"mt_\1", "multiplayer_* functions"),
    (r"(?<![A-Za-z0-9_])%s_mp_" % OLD, "mt_", "mp_* functions and variables"),
    (r"(?<![A-Za-z0-9_])%s_MP_" % OLDU, "MT_", "macros"),
    (r"\[MOMI-MP\]", "[MT]", "log tag (with brackets only)"),
    (r'(?<=grep -E ")MOMI-MP\|', r"\\[MT\\]|", "grep patterns for the log tag"),
]
# Standalone MOD_ID style names (no underscore suffix), e.g. "<old>_multiplayer", are NOT touched here: the MMAPI mod
# name value and data paths change by hand.

RELAY_RULES = [
    (r"%sRelay-mit-Fenster(\.exe)?" % MM, lambda m: "mt-relay-mit-Fenster" + (m.group(1) or ""), "windowed exe"),
    (r"%sRelay\.exe" % MM, "mt-relay.exe", "exe name"),
    (r"%sRelay\.slnx" % MM, "MistriaTogether.slnx", "solution file"),
    (r"%sRelay\.(Tests|IntegrationTests|StressTests)\b" % MM, r"MistriaTogether.Relay.\1", "test projects"),
    (r"\.\.\\%sRelay\\" % MM, r"..\\MistriaTogether.Relay\\", "project reference path"),
    (r"%sRelay\.csproj" % MM, "MistriaTogether.Relay.csproj", "csproj"),
    (r"%sRelay\.dll" % MM, "mt-relay.dll", "assembly file"),
    (r"%sRelay\.([A-Z][A-Za-z]*)" % MM, r"MistriaTogether.Relay.\1", "namespaces"),
    (r"(net10\.0/)%sRelay\b" % MM, r"\1mt-relay", "linux binary path"),
    (r"(?:(?<=namespace )|(?<=using ))%sRelay\b" % MM, "MistriaTogether.Relay", "namespace line"),
    (r"(?<=relay/)%sRelay\b" % MM, "MistriaTogether.Relay", "project folder after relay/"),
    (r"%sRelay(?=/)" % MM, "MistriaTogether.Relay", "project folder before a slash"),
    (r"%sRelay\b" % MM, "mt-relay", "program name (linux binary, usage text)"),
]

PATH_RULES_PREFIX = [(r"^mod/fiddle/%s_multiplayer_locale(/|$)" % OLD, r"mod/fiddle/mt_locale\1")]
PATH_RULES_RELAY = [
    (r"^relay/%sRelay\.slnx$" % MM, "relay/MistriaTogether.slnx"),
    (r"^relay/%sRelay\.(Tests|IntegrationTests|StressTests)/%sRelay\.(Tests|IntegrationTests|StressTests)\.csproj$" % (MM, MM),
     r"relay/MistriaTogether.Relay.\1/MistriaTogether.Relay.\2.csproj"),
    (r"^relay/%sRelay\.(Tests|IntegrationTests|StressTests)(/|$)" % MM, r"relay/MistriaTogether.Relay.\1\2"),
    (r"^relay/%sRelay/%sRelay\.csproj$" % (MM, MM), "relay/MistriaTogether.Relay/MistriaTogether.Relay.csproj"),
    (r"^relay/%sRelay(/|$)" % MM, r"relay/MistriaTogether.Relay\1"),
]

content_rules = PREFIX_RULES if stage == "prefix" else RELAY_RULES if stage == "relay" else sys.exit("stage: prefix|relay")
path_rules = PATH_RULES_PREFIX if stage == "prefix" else PATH_RULES_RELAY
compiled = [(re.compile(p), r, d) for p, r, d in content_rules]

SELF = {"tools/rename-mt.sh", "tools/check-names.sh"}
files = subprocess.run(["git", "-C", root, "ls-files", "-z"], check=True, capture_output=True).stdout.decode().split("\0")
files = [f for f in files if f and f not in SELF]

hits = {d: 0 for _, _, d in compiled}
touched = []
for rel in files:
    path = os.path.join(root, rel)
    if not os.path.isfile(path) or os.path.islink(path):
        continue
    raw = open(path, "rb").read()
    if b"\0" in raw:
        continue
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        continue
    new = text
    for rx, repl, desc in compiled:
        new, n = rx.subn(repl, new)
        hits[desc] += n
    if new != text:
        touched.append(rel)
        if not dry:
            open(path, "wb").write(new.encode("utf-8"))

moves = []
for rel in files:
    for p, r in path_rules:
        if re.search(p, rel):
            moves.append((rel, re.sub(p, r, rel)))
            break
for src, dst in moves:
    if not dry:
        os.makedirs(os.path.dirname(os.path.join(root, dst)), exist_ok=True)
        subprocess.run(["git", "-C", root, "mv", src, dst], check=True)

mode = "DRY RUN" if dry else "DONE"
print("%s stage=%s: %d files changed, %d files moved" % (mode, stage, len(touched), len(moves)))
for desc, n in hits.items():
    print("  %6d  %s" % (n, desc))
if dry:
    for rel in touched:
        print("  would change", rel)
    for src, dst in moves[:20]:
        print("  would move", src, "->", dst)
PY
