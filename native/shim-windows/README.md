# Windows loader: steam_api64.dll as a proxy

Purpose: on Windows the proxy loads the net part into the game process and gives the mod the memory channel to it, with no file detour
(`docs/PLAN-V6-INPROCESS.md` 1.1 to 1.4, `docs/PLAN-V6-NETCODE.md`). It is the counterpart of the Linux loader `../shim-spike/shim.c`.
Same channel as on Linux (`../common/channel.h`): `steam_unlock_achievement("mp|io|...")` ends up in
`SteamAPI_ISteamUserStats_SetAchievement`, the proxy hands the name to `../common/channel.c` and returns `false`; the reply
then sits in the environment variable `MOMI_MP_IN`, which the proxy sets with `SetEnvironmentVariableW` (UTF-8 to UTF-16 with
`MultiByteToWideChar`). The limit per message is 32,700 bytes, because an environment variable on Windows holds at most 32,767
characters (Microsoft docs, plan sections 3 and 11). `SteamAPI_InitFlat` loads the original lazily and writes
`%LOCALAPPDATA%\FieldsOfMistria\momi_mp\shim_state` in the game process. Lazy init on the first `mp|` call, only in `FieldsOfMistria.exe`, with
the crash marker `shim.starting` and a slot self-test. All other exports, including `GetAchievement`, are plain forwarders to
`steam_api64_orig.dll`. If the proxy is missing or the self-test fails, the mod keeps using the file channel.

Net part (S10b, 2026-12-08), the same four hooks and the same rules as on Linux:

- `SteamAPI_InitFlat`: after the real call, `shim_state` (`loaded|inactive pid=<p> init=<r> net=<n> [netv=<version>]`, `n` =
  `loading`, then `none`, `up`, `rollback`, `inactive`, `abi_mismatch` or `load_failed`) and the start of the loader thread. That thread
  reads `%LOCALAPPDATA%\MistriaMultiplayer\net\current`, loads `mpnet-<version>.dll` from there with the full path (`LoadLibraryExW`, search only in that folder and
  System32) and calls `mpnet_start` (`../net/mpnet.h`). `DllMain` only sets the stack cookie and creates the locks: no thread,
  no file, no loading under the loader lock.
- `SteamAPI_ManualDispatch_GetNextCallback`: real call first, then callbacks 1251, 1252, 337 into a ring with 16 slots.
- `SteamAPI_Shutdown`: waits at most 500 ms for `mpnet_stop`, takes `steam_mu` for at most 200 ms, and only then calls the real `Shutdown`.
  After `InitFlat`, the hooks never call `GetProcAddress` (it waits for the loader lock, which loading the net part holds).
- Marker `net\running` with threshold two, rollback of `net\current` to `net\last_good`: as in `../shim-spike/README.md`,
  except that on Windows the marker sits next to `net\current` in `%LOCALAPPDATA%\MistriaMultiplayer\net\` and not in `momi_mp\`.
  The loader never reads a file `momi_mp\net.running` in the game's data tree (harness case `rollback`).
  To lift a locked net part: delete `MistriaMultiplayer\net\running` (belongs in the Windows repair of S15).
- The rollback has no lower bound in the loader: an early unclean end puts `net\current` back to `net\last_good`.
  Duty for the updater (S17): an update that must not be rolled back (a security fix) deletes `net\last_good`
  and the old `mpnet-<old>.dll`. Then the loader stays on the new version, and after two early ends the net part is off
  instead of on the old version (harness case `rollback`).
- Update (AP-23): on a clean shutdown with `momi_mp\update\staged.json`, the loader starts the installer helper
  (`rundll32 ...mpnet-<v>.dll,mpnet_install`), which installs after the game ends; a new game waits up to 200 s for the lock
  `Local\MistriaTogetherGame`. `update\installed.pending` counts starts after an install; the third one without proving itself starts `undo`.
- The net part gets the memory channel through `mp_host.chan_take`/`chan_put` (`chan_msg_max` 32,700). Before the mod's first `mp|` call
  nothing arrives there and nothing is accepted.
- Folder of the net part: `%LOCALAPPDATA%\MistriaMultiplayer\net\` (`current`, `last_good`, `mpnet-<version>.dll`), as in plan 1.1,
  so outside the game's data tree (`FieldsOfMistria\`): the game's file functions write there, and later the net part writes unchecked
  bytes from the partner (`momi_mp\update\`). A `momi_mp\net\` is never read (harness case `load`). The loader
  does not create the folder; the setup does. `shim_state` and `shim.log` stay in `momi_mp\`: they control nothing.
- For the setup (S15, S20): `net\current` is one line of ASCII without a BOM (`[IO.File]::WriteAllText` with `UTF8Encoding($false)`).
  With a BOM or in UTF-16, the loader rejects the name (`net=load_failed`), and the game then runs without the net part.
- Difference from Linux: no check of owner and permissions of the net part file (that would need advapi32), only "regular file, no
  link". The Linux loader still reads `momi_mp/net/` (S09, S15); whether it moves is open.

Confirmed under Wine (Proton lab, S54, 2026-12-08): `environment_get_variable` of the Windows EXE sees the slot that the proxy
sets with `SetEnvironmentVariableW`, up to 32,700 bytes. On real Windows this stays open (S23b).

State 2026-12-08 (S10b): built with `make` (clang + lld-link, freestanding, hardened like the net part), `make test` green under Wine
(harness with placeholders for the original and the net part; all 1,050 forwarders resolve against the real depot DLL). In the Proton lab,
the normal DLL ran with `steam_api64_orig.dll` up to the title screen and the lab variant ran with a clean `Shutdown`
(`docs/v6-gates-2026-12-06.md`, sections "S54" and "S10b"). **Never run under Windows** (VM: S21). The channel is tested on the
host (`../common/test_channel.c`, also with the Windows limit).

## Files

| File | Content |
|---|---|
| `../common/channel.c`, `channel.h` | Channel core, C11, no libc, mutex through a macro (pthread or CRITICAL_SECTION); protocol in the header of `channel.h` |
| `../common/test_channel.c` | Host test (gcc, ASan/UBSan, one thread run) |
| `steam_api64_proxy.c` | Proxy: the four hooks, loader thread, marker and rollback, `shim_state`, slot through `SetEnvironmentVariableW`, marker `MPSHIM-PROXY-1` |
| `Makefile` | `make` (product and lab DLL, check), `make check`, `make test` (harness under Wine) |
| `check_exports.sh` | Export list against `../expected-imports.txt` and the depot DLL; hardening is checked by `../net/win/check_hardening.sh` |
| `measure_proxy.c` | Measurement variant for the two-PC session S23b: same build switches and same export list, writes only `mt_measure.log`, no net part, no channel (section "Measurement variant") |
| `harness_win.c`, `stub_orig.c`, `fakenet_win.c` | test only: game placeholder, placeholder for the original and for the net part (cases like `../shim-spike/harness.c`) |
| `gen_def.py` | writes `steam_api64.def` (forwarders) from a PE DLL, an ELF `.so` or an older `.def` |
| `test_gen_def.py` | Self-test for `gen_def.py` |
| `fake_steam.c`, `fake_exports.txt` | lab variant only: stand-ins for 22 Steam functions (plus the proxy's four hooks) |
| `kernel32_imports.def` | the allowed imports (KERNEL32 only); the import library is built from it, so no other call can be bound |
| `build.md` | Building and checking, other build routes |
| `ci/shim-windows.yml` | GitHub workflow, not active |
| `install/Setup-Shim.ps1`, `install/known-originals.txt` | Setup on the laptop |

Package layout (`tools/package.sh` must assemble it this way later): next to `Setup.ps1` and `Common.ps1` sits
`Setup-Shim.ps1`, plus the folder `shim\` with `steam_api64.dll` (the built proxy) and `known-originals.txt`.
`Setup-Shim.ps1` uses the existing helpers from `tools/windows/Common.ps1` (Find-GameDir, Assert-GameClosed, Step/Ok/Warn).

## Setup on the laptop

```
Setup-Shim.ps1                      set up: back up the original (steam_api64_orig.dll, SHA256 in %LOCALAPPDATA%\MistriaMultiplayer\shim-state.json), insert the proxy
Setup-Shim.ps1 -Action Check        check the state and offer a repair (-Repair: without asking)
Setup-Shim.ps1 -Action Uninstall    put the original back
```

Check detects: OK, RESTORED (Steam put the original back after "Verify integrity of game files"), UPDATED (game update
with a different DLL), OUTDATED (older proxy), BROKEN (original missing or changed), NOTINSTALLED, MISSING.
A DLL whose SHA256 is not in `known-originals.txt` is never touched. `Setup-Shim.ps1` has **not been
run and not even syntax-checked** (no pwsh/powershell on this PC); style and structure follow
`Setup.ps1`, but before the first run it must be parsed once on the laptop (or with `pwsh`).

## Measurement variant for S23b (log only)

`make` also builds `build/measure/steam_api64.dll` from `measure_proxy.c`: freestanding, hardened and checked like the proxy
(`make check`: hardening, 19 imports from KERNEL32 only, export list equal to the proxy's), but without the net part, without the channel and without
any file of the loader. The mod's `mp|` calls pass through to the original unchanged. It writes `mt_measure.log` next to the game's EXE:
callbacks 1251, 1252 and 337 with their intervals (never their bytes), the intervals of the calls of the `GetNextCallback` hook per
second, handles and mapped views on `assets.zip` one second after the DLL loads (A0.7), and the order of the
`Shutdown` hook, thread end and `DLL_PROCESS_DETACH`. The format is in the header of the source file. The log contains only lowercase letters,
digits and `= _ . , -`, so no path, no name and no SteamID (harness case `measure`, 30 checks under Wine, including "no digit run of 16 or more digits"). The query about `assets.zip` keeps running until
exit (every 5 s, every second as long as something is open) and writes only changes. In a foreign process, such as the relay of the
live version, which loads the DLL from the game folder, it just passes through and writes nothing (`harness.exe foreign` in the folder `measure`).
Instructions for the session: `docs/v6/s23b/ANLEITUNG.md`. The DLL carries the marker `MPSHIM-PROXY-1 measure`: `Setup-Shim.ps1` never takes
it for the original. **Never run under Windows**, never part of a package.

## Re-patching after a game update

1. Read the new build ID in `appmanifest_2142790.acf`; load the Windows depot 2142791 with the new manifest ID in the Steam console
   (`download_depot 2142790 2142791 <manifest>`).
2. Compute the SHA256 of the new `steam_api64.dll`. If it is already in `install/known-originals.txt`, there is nothing to build:
   continue at 7.
3. Otherwise: `python3 -I gen_def.py <new>/steam_api64.dll -o steam_api64.def` and read the difference to the old `.def`
   (new or missing names). The header of the `.def` names the source and the SHA256.
4. Check that the new EXE still imports the two intercepted functions and still loads `steam_api64.dll`:
   `llvm-readobj --coff-imports <new>/FieldsOfMistria.exe | grep -E "steam_api64|Achievement"`.
5. Rebuild and check the proxy: `make test DEPOT=<folder with the new steam_api64.dll>` (`build.md`), plus the channel test.
6. Append the SHA256 of the new DLL, with build ID and date, to `known-originals.txt` (old lines stay, in case the
   other player has not updated yet).
7. Proton lab test (below), then rebuild the package.
8. Laptop: `Setup-Shim.ps1 -Action Check -Repair`. As long as the proxy does not fit, the mod runs over the file channel.

## Proton lab test (lab only, run 2026-12-08)

Prerequisite: Windows depot loaded. Everything in a folder of its own under `~/.cache` (on 12-08 `~/.cache/mistria-lab-proton`),
nothing in `~/.local/share/FieldsOfMistria` or the real Steam install. Start line, shutdown, folder layout and measured values
are in `docs/v6-gates-2026-12-06.md`, section "S54".

1. Copy the depot copy to `<lab>/home/.local/share/Steam/steamapps/common/Fields of Mistria/`; there rename `steam_api64.dll` to
   `steam_api64_orig.dll` and put the **lab variant** of the proxy (`build/lab/steam_api64.dll` from `make`) in as
   `steam_api64.dll`. Install the mod with `MISTRIA_LAB_HOME=<lab>/home tools/deploy.sh` (MOMI accepts the Windows copy).
2. Start with the `proton` script of a copy of Proton-GE, without `umu-run` and without the Steam runtime container (no download),
   in the gamescope wrapper of `tools/lab.sh`. `MP_LAB_FAKE_STEAM=1` belongs only on this line: without Steam, the real DLL would fail
   at start, the game would have no Steam client and the `steam_*` builtins would do nothing.
3. Check in a world: `MISTRIA_LAB=<lab> python3 -I tools/mmapi.py a mp_lab_shim_io 1000 20000 32700` (third value: limit
   per message; without it the Linux limit of 65,524 B applies and `limit_ok` is wrong on Windows).
4. As on Linux: no real Steam, no account, no join code in the lab.

## Open points

- Proxy never run under Windows, script never executed (VM: S21, setup: S15). Confirmed under Wine: forwarders, hooks, loading of the
  net part, marker, rollback. Open on real Windows: loading with CFG, `MoveFileExW` against a reader without `FILE_SHARE_DELETE`
  (the proxy retries for 100 ms), behavior of `ExitProcess` while the net thread is still alive.
- Depot of 2026-12-06: the EXE loads `steam_api64.dll` statically, has no `.bind` section, the DLL exports 1,054 names.
- The real net part (`../net`, `make win`) does not have a `mpnet_start` yet; the loader loads it and reports `load_failed` (harness case
  `load`). The proxy never ran with real Steam (S23a/S23b); in the lab without Steam the game does not call `Shutdown`, so the marker
  `net\running` stays until the next clean end or 120 s of run time (as planned, plan 1.2).
- `environment_get_variable` of the Windows EXE and `SetEnvironmentVariableW` on real Windows (confirmed under Wine, see above);
  cost per call there (measured under Wine, values in `docs/v6-gates-2026-12-06.md`).
- Calling `Setup-Shim.ps1 -Action Check` at every start (starter shortcut or connection program) is not wired up.
- The behavior of Defender/SmartScreen with an unsigned DLL is open; pass on only our own DLL, never game files.
- Two threads in the game: whether Steam builtins come only from the main thread is unconfirmed; the channel therefore locks briefly.
