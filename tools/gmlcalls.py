#!/usr/bin/env python3
"""Fails when mod/gml calls a function that the mod does not define and that neither the game's GML nor MMAPI's GML uses anywhere.

Why: this engine lacks some GML builtins (variable_struct_names_count killed the sync silently in beta2, momi-gml-check only checks
syntax). A builtin that the game's own code never calls is treated as missing until someone proved it works (tools/gmlcalls.allow).
Comments and strings are stripped first; calls after a dot (x.foo()) are methods of values we cannot type, so they are skipped.
Limit: calls inside $"...{}" templated strings are stripped with the string and not checked.
Allow-Eintrag "name @25915137  # warum": gilt nur, wenn gegen die Referenz dieses Builds geprueft wird (der Mod ruft ihn nur auf dem anderen Build auf).
Aufruf: gmlcalls.py [checkout-pfad]  (Referenz: MISTRIA_GAME_GML; gmlcheck.sh prueft nacheinander beide Builds)
"""
import os, re, sys, pathlib

ROOT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent.parent)
REFS = [pathlib.Path(os.environ.get("MISTRIA_GAME_GML") or os.path.expanduser("~/.cache/mistria-ref/build-25915137/assets/gml")),
        pathlib.Path(os.environ.get("MOMI_GML", os.path.expanduser("~/.cache/mistria-ref/momi-0.18.0/assets/gml")))]
ALLOW = pathlib.Path(__file__).resolve().parent / "gmlcalls.allow"

# comments and strings in one pass, so a // inside a string and a quote inside a comment are both handled; newlines survive for line numbers
TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|@?"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', re.S)
CALL = re.compile(r'(?<![\w.])([A-Za-z_]\w*)\s*\(')   # not after a dot, not inside a longer name
LOCAL = re.compile(r'_\w*')                          # _name is a local or argument holding a callable, never a builtin
DEF = re.compile(r'\bfunction\s+([A-Za-z_]\w*)|#macro\s+([A-Za-z_]\w*)|\b(?:enum|constructor)\s+([A-Za-z_]\w*)')
BARE = re.compile(r'(?<![\w.$])([A-Za-z_]\w*)\b(?!\s*[(:])')  # a name used as a value, not called (struct keys `name:` skipped)
KEYWORDS = {"if", "while", "for", "switch", "return", "function", "catch", "with", "repeat", "until", "do", "else", "case", "new", "throw", "delete", "exit", "and", "or", "not", "xor", "mod", "div"}

def strip(src):
    return TOKEN.sub(lambda m: re.sub(r'[^\n]', ' ', m.group(0)) if m.group(0).startswith('/') else '""' + '\n' * m.group(0).count('\n'), src)

def read(path):
    return strip(path.read_text(encoding="utf-8", errors="replace"))

def main():
    for r in REFS:
        if not r.is_dir():
            print(f"gmlcalls: Referenz-GML fehlt: {r} (MISTRIA_GAME_GML / MOMI_GML setzen)", file=sys.stderr); return 2
    allowed = set()
    if ALLOW.exists():
        for n, line in enumerate(ALLOW.read_text().splitlines(), 1):
            if not line.strip() or line.lstrip().startswith("#"): continue
            name, _, why = line.partition("#")
            if not why.strip():
                print(f"gmlcalls.allow:{n}: Eintrag ohne Begruendung (# warum)", file=sys.stderr); return 2
            name, _, build = name.strip().partition("@")  # "name @25915137": allowed only against the reference folder of that build (a call the mod guards for the other build)
            if not build.strip() or build.strip() in REFS[0].parts or "build-" + build.strip() in REFS[0].parts: allowed.add(name.strip())  # whole folder name, not a substring
    mod = {p: read(p) for p in sorted((ROOT / "mod" / "gml").glob("*.gml"))}
    known = set(allowed)
    called, bare_used = set(), set()   # game names only ever called: using one as a plain value is the current_time bug (crash in the beta2.1 marriage check)
    for text in mod.values():
        known.update(g for m in DEF.findall(text) for g in m if g)
    for i, ref in enumerate(REFS):
        for p in ref.rglob("*.gml"):
            # MOMI reference (REFS[1]): only the MMAPI scripts count; an installed copy of this mod would vouch for its own calls
            if i == 1 and p.relative_to(ref).parts[:2] != ("scripts", "mmapi"): continue
            text = read(p)
            known.update(CALL.findall(text))
            called.update(CALL.findall(text)); bare_used.update(BARE.findall(text))
            known.update(g for m in DEF.findall(text) for g in m if g)
    bad = []
    only_called = called - bare_used - {g for t in mod.values() for m in DEF.findall(t) for g in m if g}
    for p, text in mod.items():
        for n, line in enumerate(text.split("\n"), 1):
            for name in BARE.findall(line):
                if name in only_called and not LOCAL.fullmatch(name):
                    bad.append(f"{p.relative_to(ROOT)}:{n}: {name} ohne ()")
            for name in CALL.findall(line):
                if name not in known and name not in KEYWORDS and not LOCAL.fullmatch(name):
                    bad.append(f"{p.relative_to(ROOT)}:{n}: {name}()")
    if bad:
        print("GML-Aufrufe ohne Definition in Mod, Spiel oder MMAPI (fehlt dem Spiel diese Funktion?):", file=sys.stderr)
        print("\n".join(bad), file=sys.stderr)
        print("Beweis erbringen, dass die Funktion im Spiel existiert, dann mit Begruendung in tools/gmlcalls.allow eintragen.", file=sys.stderr)
        return 1
    print(f"GML-Aufrufe OK: {sum(len(t) > 0 for t in mod.values())} Dateien gegen Spiel und MMAPI")
    return 0

sys.exit(main())
