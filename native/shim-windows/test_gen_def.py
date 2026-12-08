#!/usr/bin/env python3
"""Self-test for gen_def.py:  python3 -I test_gen_def.py [path/to/libsteam_api.so] [path/to/real/steam_api64.dll]
Builds a mini PE with clang + lld-link when both exist (skipped otherwise)."""
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_def  # noqa: E402


def run_cli(src, *extra):
    out = os.path.join(tempfile.mkdtemp(), "t.def")
    subprocess.run([sys.executable, "-I", os.path.join(HERE, "gen_def.py"), src, "-o", out, *extra], check=True)
    return open(out).read()


def mini_pe():
    if not (shutil.which("clang") and shutil.which("lld-link")):
        print("SKIP mini PE: clang/lld-link not found")
        return None
    d = tempfile.mkdtemp()
    src, dll = os.path.join(d, "m.c"), os.path.join(d, "m.dll")
    open(src, "w").write("int Alpha(void){return 1;}\nint Beta(void){return 2;}\nint SteamAPI_InitFlat(char*e){(void)e;return 0;}\n"
                         "void SteamAPI_Shutdown(void){}\nint SteamAPI_ManualDispatch_GetNextCallback(int p,void*m){(void)p;(void)m;return 0;}\n"
                         "int __stdcall DllMain(void*h,unsigned long r,void*x){return 1;}\n")
    subprocess.run(["clang", "--target=x86_64-pc-windows-msvc", "-ffreestanding", "-c", src, "-o", src + ".obj"], check=True)
    subprocess.run(["lld-link", "/dll", "/noentry", "/nodefaultlib", "/entry:DllMain", "/export:Alpha", "/export:Beta",
                    "/export:SteamAPI_InitFlat", "/export:SteamAPI_Shutdown", "/export:SteamAPI_ManualDispatch_GetNextCallback",
                    "/out:" + dll, src + ".obj"], check=True, capture_output=True)
    return dll


# what the proxy implements itself (steam_api64_proxy.c): everything else must be a forwarder
HOOKS = ["SteamAPI_ISteamUserStats_SetAchievement", "SteamAPI_InitFlat", "SteamAPI_ManualDispatch_GetNextCallback", "SteamAPI_Shutdown"]


def main():
    assert sorted(gen_def.CODE_DEFAULT) == HOOKS, gen_def.CODE_DEFAULT
    # 1. mini PE: exact export set
    dll = mini_pe()
    if dll:
        names, skipped = gen_def.exports(dll)
        assert sorted(names) == ["Alpha", "Beta", "SteamAPI_InitFlat", "SteamAPI_ManualDispatch_GetNextCallback", "SteamAPI_Shutdown"] and skipped == 0, names
        text = run_cli(dll)
        assert "Alpha = steam_api64_orig.Alpha" in text and "Beta = steam_api64_orig.Beta" in text, text
        for hook in HOOKS:                                                 # code names: exported plain, never forwarded, also when the input lacks them
            assert re.search(r"^  %s$" % hook, text, re.M) and ("%s = " % hook) not in text, (hook, text)
        print("OK  mini PE")

    # 2. real files given on the command line
    for path in sys.argv[1:]:
        names, skipped = gen_def.exports(path)
        text = run_cli(path)
        fw = re.findall(r"^  (\w+) = steam_api64_orig\.\1$", text, re.M)
        code = set(re.findall(r"^  (\w+)$", text, re.M))
        assert len(fw) + len(code) == len(set(names) | code), path
        if open(path, "rb").read(2) == b"MZ" and shutil.which("llvm-readobj"):      # cross-check with LLVM's parser
            ro = subprocess.run(["llvm-readobj", "--coff-exports", path], capture_output=True, text=True, check=True).stdout
            assert set(names) == set(re.findall(r"^\s+Name: (\S+)", ro, re.M)), "differs from llvm-readobj"
        assert code >= set(gen_def.CODE_DEFAULT) and not (set(fw) & code)
        print("OK  %s: %d named exports, %d forwarders, %d code" % (os.path.basename(path), len(names), len(fw), len(code)))

    # 3. a .def as input gives the same names as the library it came from
    for path in sys.argv[1:2]:
        d1 = run_cli(path)
        p1 = os.path.join(tempfile.mkdtemp(), "in.def")
        open(p1, "w").write(d1)
        assert run_cli(p1).split("\n", 1)[1] == d1.split("\n", 1)[1]
        print("OK  .def round trip")

    # 4. lab export list matches fake_steam.c
    listed = {l.strip() for l in open(os.path.join(HERE, "fake_exports.txt")) if l.strip() and not l.startswith("#")}
    defined = set(re.findall(r"^\w[\w \*]*?\b(Steam\w+)\(", open(os.path.join(HERE, "fake_steam.c")).read(), re.M))
    assert listed == defined, (listed ^ defined)
    assert not (listed & set(HOOKS)), "the proxy's own hooks cannot also be lab fakes (duplicate symbol): %s" % (listed & set(HOOKS))
    print("OK  fake_exports.txt matches fake_steam.c (%d names)" % len(listed))


main()
