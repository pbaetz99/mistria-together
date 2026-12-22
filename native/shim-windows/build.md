# Building the proxy DLL (Windows)

Sources: `steam_api64_proxy.c`, `../common/channel.c`, `../net/mp_err.c`, `../net/win/rt_win.c` (plus `fake_steam.c` only for the
lab variant). The code is freestanding (no CRT, no `windows.h`); it imports only KERNEL32 functions from
`kernel32_imports.def` (28 today).

Every route first needs the export forwarding for the game's **real** `steam_api64.dll` (the Makefile does this itself):

```sh
python3 -I gen_def.py <game folder>/steam_api64.dll -o steam_api64.def          # normal DLL
python3 -I gen_def.py steam_api64.def -o steam_api64.lab.def --code-file fake_exports.txt   # lab DLL
```

Without the Windows depot, the list of the 26 game imports works as a stand-in for practice (same names, but not the
full export list of the DLL; this is how it was built offline in P1):

```sh
grep -v '^#' ../expected-imports.txt | sed 's/^/  /' | (echo EXPORTS; cat) > /tmp/imports26.def
python3 -I gen_def.py /tmp/imports26.def -o steam_api64.def
```

The lab variant (`MP_FAKE_STEAM`) replaces 22 Steam functions with stand-ins (the proxy's four hooks stay its own) and lets `SteamAPI_InitFlat` succeed only
with `MP_LAB_FAKE_STEAM=1`. Never use it on a PC with real Steam.

## 0. clang + lld-link through the Makefile (available on this PC, no approval needed)

The route that has been built, checked and run under Wine (S10b, 2026-12-08). Freestanding like the net part (`../net`, `make win`):
no CRT, no `windows.h`; the libc subset, the `/GS` cookie and the CFG hooks come from `../net/win/rt_win.c`.

```sh
cd native/shim-windows
make                 # build/steam_api64.dll, build/lab/steam_api64.dll, build/measure/steam_api64.dll (measurement variant S23b), then make check
make check           # hardening and imports (../net/win/check_hardening.sh), exports (check_exports.sh)
make test            # check, test_gen_def.py, harness under Wine (without Wine: built, not run, and it says so)
make DEPOT=<folder>  # folder with the real steam_api64.dll; default ~/.cache/mistria-lab/windows-depot
```

- Hardening like the net part (S10a): `-fstack-protector-strong`, `-ftrivial-auto-var-init=zero`, `-Xclang -cfguard`; linker
  `/dynamicbase /nxcompat /highentropyva /guard:cf`. `make check` reads it from the finished DLL (flags, cookie, CFG tables,
  CFG pointers in a read-only section) and allows only KERNEL32 functions from `kernel32_imports.def`.
- `check_exports.sh`: `DllMain` is the entry point (otherwise the locks stay uninitialized and the game hangs in
  `SteamAPI_InitFlat`; never `/noentry`); exactly the four hooks and `mp_shim_marker` are code; every other export forwards to
  `steam_api64_orig.<name>`; all 26 names from `../expected-imports.txt` are exported; with a depot: the names match
  the real DLL. Without a depot the output says that the check ran only against the 26 imports (not enough to ship).
- `make test` runs in `build/t/` (game folder placeholder). On Windows, start the same files by hand:
  `FieldsOfMistria.exe real|marker|callbacks|shutdown|rollback|load`, `harness.exe foreign`, `lab\FieldsOfMistria.exe fake`,
  `measure\harness.exe foreign`, `measure\FieldsOfMistria.exe measure`, `depot\harness.exe forwarders`; return value = number of failed checks.

## 1. mingw-w64 (untested, state before S10b)

Since S10b the proxy also needs `../net/mp_err.c`, `../net/win/rt_win.c` (with `-DDllMain=mp_rt_unused_dllmain`), the headers from
`../net/win/include` and the hardening switches from the Makefile. The lines below and in sections 2 and 3 have not been updated for this.

Install (needs sudo, approval required): `sudo pacman -S mingw-w64-gcc` (Arch/CachyOS).

```sh
x86_64-w64-mingw32-gcc -std=c11 -O2 -Wall -Wextra -ffreestanding -fno-builtin -nostdlib -shared \
  -Wl,-e,DllMain -o steam_api64.dll steam_api64_proxy.c ../common/channel.c steam_api64.def -lkernel32
```

The `.def` is passed like an object file. If the linker does not report the entry point: drop `-nostdlib` and
`-Wl,-e,DllMain`, then it uses the CRT (the file gets bigger, works the same).
Lab variant: add `-DMP_FAKE_STEAM`, `fake_steam.c` and `steam_api64.lab.def`.

## 2. zig cc (untested, state before S10b)

Install (approval required): `sudo pacman -S zig`.

```sh
zig cc --target=x86_64-windows-gnu -std=c11 -O2 -ffreestanding -fno-builtin -nostdlib -shared \
  -Wl,/entry:DllMain -o steam_api64.dll steam_api64_proxy.c ../common/channel.c steam_api64.def -lkernel32
```

If zig does not accept the `.def` this way: use `-Wl,/def:steam_api64.def` instead of passing the file. If the entry point
is lost (`-nostdlib`): drop both options and use the bundled mingw CRT.

## 3. GitHub Actions, windows-latest (not enabled, state before S10b)

Workflow: `ci/shim-windows.yml`. To enable it, copy it to `.github/workflows/shim-windows.yml` (a push to the
public repo, approval required). On Linux it checks the channel and `gen_def.py`, and on Windows it builds with the
preinstalled clang/lld following route 0. Because the runner image does not have the original DLL, it reads the
**checked-in** `steam_api64.def` (export names only). That file must first be generated from the depot with `gen_def.py`
and committed. Whether `lld-link` and `llvm-dlltool` are in the image is not confirmed.
The artifacts are the DLL(s) for download; attach them to a release only after approval.

## Which approval?

| Route | Approval needed | State |
|---|---|---|
| 0 clang + lld-link (Makefile) | none | built, checked, run under Wine and in the Proton lab, never under Windows |
| 1 mingw-w64 | package install with sudo | untested, not updated |
| 2 zig | package install with sudo | untested, not updated |
| 3 GitHub Actions | push to the public repo, enable the workflow | not run, not updated |

Recommendation: keep using route 0 until the proxy has run in a Windows test. Use route 3 only for reproducible release builds.
mingw or zig only pay off once the mod DLL itself (sockets, threads) needs the CRT; with llvm-dlltool and
hand-written declarations, that works too.
