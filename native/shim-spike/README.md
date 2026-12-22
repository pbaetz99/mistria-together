# Linux shim (from the P0 spike, state P1 offline)

`LD_PRELOAD` shim that intercepts the game's Steam flat API and gives GML a string channel into its own process
(`docs/PLAN-V6-NETCODE.md` sections 3 and 5). The folder is still called `shim-spike` from P0; since P1 offline its content is the
product shim. On 2026-12-06 the spike ran in the lab with the game (finding below, "P0 result"); the state here has only been checked against stubs,
the measurement list for the game test is in the plan, section 9, "P1 offline".

## Channel

| Direction | GML builtin | Flat API | Effect |
|---|---|---|---|
| GML -> shim | `steam_unlock_achievement("mp\|io\|<payload>")` | `SetAchievement` | Empty payload = only drain; `!echo <x>` = `<x>` back to GML (self-test, split into several messages at the separator `0x1e`); otherwise one message to the bridge to the relay. At most 65,524 bytes; anything longer is dropped whole and counted. Always returns `false`, so the game does not follow up with `StoreStats` |
| Shim -> GML | `environment_get_variable("MOMI_MP_IN")` right after the call | | Environment slot: `SEP proto\|seq\|drop\|count`, then `count` times `SEP message`, `SEP` = `0x1e` and the first character of the slot (GML fetches it with `string_char_at`). The shim creates `MOMI_MP_IN=` once on the first `mp\|` call with `putenv` (static buffer) and afterwards only writes into it; no `setenv`, no allocation. What does not fit stays in the queue for the next call |

Protocol and limits are in the header of `../common/channel.h`, the core is in `../common/channel.c` (the same for Linux and Windows). The
buffer route through `buffer_get_address`, the bit query through `GetAchievement` and the swallowing of `StoreStats` (`skip_store`)
are gone; `GetAchievement` and `StoreStats` go to Steam untouched. All other names go unchanged to the real
`libsteam_api.so` (`dlsym(RTLD_NEXT)`); the shim exports only `SteamAPI_InitFlat`, `SteamAPI_Shutdown`, `SteamAPI_ManualDispatch_GetNextCallback` and `SteamAPI_ISteamUserStats_SetAchievement`.

Runtime in the game process:
- Lazy init: the constructor does nothing. Only the first `mp|` call creates the slot, crash marker and log, and only if
  `/proc/self/exe` ends in `/FieldsOfMistria`; in foreign processes of the Steam chain the shim stays a pure pass-through.
- Self-test: after `putenv`, `getenv("MOMI_MP_IN")` must return the shim's own buffer, otherwise the shim stays inactive.
- `momi_mp/shim_state` (replaced atomically): after `SteamAPI_InitFlat` in the game process `loaded pid=<p> init=<r> net=<n> [netv=<v>]` (with a crash marker
  `inactive …`); `init` is the real result, 0 = Steam is running. `net=` is first `loading`, then `none` (no `net/current`, the relay route),
  `up`, `rollback` (reset to `net/last_good` and started), `inactive` (two early crashes in a row), `abi_mismatch`
  (`mpnet_start` answers `MP_E_ABI`) or `load_failed`. `netv` is the running version. No file = shim not loaded. The file
  is replaced once more later (`loading` -> final value); the mod compares `pid` with its own process instead of deleting it.
- Crash marker `momi_mp/shim.starting`: created at lazy init, deleted after the first echo. If it exists at start, the shim
  stays inactive and the mod runs over files; clear it with `make shim-reset` (same `XDG_DATA_HOME` as the game).
- Data folder: `$XDG_DATA_HOME`, otherwise `~/.local/share`, then `FieldsOfMistria/momi_mp`; the log is there in `shim.log`.
- `mp|` calls run under the channel's mutex, with fixed buffers and length checks, and never end the game.

## Loader (net part in the game process)

After `SteamAPI_InitFlat` the shim starts a loader thread (signals blocked, detached). It reads `momi_mp/net/current` (version `<v>`,
only `[A-Za-z0-9][A-Za-z0-9._-]*`), checks `net/mpnet-<v>.so` (regular, owned by the user, not writable by others), writes the
crash marker, `dlopen`s it and calls `mpnet_start(&host)` (`../net/mpnet.h`, `MPNET_ABI` 1). No constructor, no `atexit`, no
`dlclose`, no `join`: the process may end with a live net thread.

- Host table: `steam_sym` (real library through `RTLD_NEXT`; `InitFlat`, `Shutdown` and `ManualDispatch_*` stay with the game and
  return `NULL`), `steam_enter`/`steam_leave` (mutex with a 200 ms limit; after that Steam counts as dead and `steam_enter` answers 0),
  `cb_take` (ring), `log` (into `shim.log`), `data_dir`. No channel functions: on Linux they are files.
- Callbacks: `GetNextCallback` calls the original first, then 1251, 1252 and 337 (at most 312 bytes) are copied into a ring of 16 slots
  (own mutex, held only for a `memcpy`). Full: drop and count, never wait.
- `SteamAPI_Shutdown`: state `loading/starting/up -> stopping` (atomic), so no `mpnet_start` begins after Shutdown and
  `mpnet_stop` does not overlap a start (wait of at most 500 ms; the net part stops its transport and closes every
  Steam session meanwhile); then set `steam_dead` (no new Steam call from another thread), `steam_mu` for at most 200 ms (a running
  call ends), about 1 s of Steam callbacks on the game thread (new session requests are closed), and only then the real `Shutdown`.
  If `steam_mu` is not obtained within 200 ms, the real `Shutdown` is skipped (S23a A0.4: an overlapping call crashes in `steamclient.so`).
  Test: `sd-calls` (ten shutdowns while a thread calls Steam) and `sd-slowcall` (call longer than 200 ms), red without the lock.
- Crash marker `net.running` (`<version> <hits>`): written before loading, deleted after a clean `mpnet_stop` or after 120 s of run time
  (`MP_NET_STABLE_S`). If it exists at start: first hit on a version that is not `net/last_good` -> `net/current` back
  to `last_good` (`net=rollback`); second hit in a row -> `net=inactive` until `make shim-reset`. The loader writes `net/last_good`
  itself as soon as a version ended cleanly or stood for 120 s. The same reset applies when a new version cannot be loaded
  or `mpnet_start` rejects it.
- Never in a foreign process, never without `net/current`.
- The real pointers of `Shutdown`, `GetNextCallback` and `SetAchievement` are resolved by the `InitFlat` hook before the loader thread:
  `dlsym` waits for the loader lock that the net part's `dlopen` holds (measured: otherwise the hook hangs as long as the constructor).
- Limit: without Steam (gate A0.2) a `Shutdown` never comes; two sessions under 120 s in a row then count as crashes (`inactive`).
  For the lab series, end the game with SIGTERM to the game PID and measure the `lab.sh stop` route (kill on gamescope) once.
- Empty net part for the lab series (20 starts/ends): `make libmpnet_empty.so`, put it in the lab HOME as `net/mpnet-<v>.so` plus `net/current`,
  without `FAKENET_*`. `mpnet_start`/`mpnet_stop` only report `MP_OK` and write `fakenet.log`; never in `--prod`.
  Run on 2026-12-08 (`tests/lab/ld1.sh`, cases LD1 and LD2, report `tests/lab/runs/2026-12-08-s09-lab.md`): 20 of 20, process end 277 to
  372 ms after SIGTERM, two SIGKILLs in a row -> `inactive`, `make shim-reset` -> `up`. `lab.sh stop` (kill on gamescope) measured: the game
  is gone only after 5.1 s, without `Shutdown`, and the marker stays; for the loader that is an unclean end.

Lab stand-in: `libmpshim_labfake.so` (`labfake.c`) answers all 26 Steam imports without Steam (`InitFlat` succeeds). Only in the
lab and only loaded behind the shim: `LD_PRELOAD=libmpshim.so:libmpshim_labfake.so`; the shim itself has no fake branch.

## Build and test

```
cd native/shim-spike
make test        # build shim, stand-in, stub and harness; check hardening (../check-hardening.sh), glibc upper limit 2.34 and exports
                 # against ../expected-imports.txt; channel test three times (ASan/UBSan, TSan, Windows limit 32,700); harness in eight runs
make sanitize    # the four net cases (callbacks, shutdown, rollback, load) under ASan/UBSan
make tsan        # the same under TSan
make check-all   # test, sanitize, tsan, test-measure
```

The harness `harness.c` is built twice: as `FieldsOfMistria` (the shim takes it for the game) and as `harness`
(foreign process). Both link against `libsteam_api_stub.so` (the "original") and run with `LD_PRELOAD`, so they are bound exactly like the
game, each with its own `XDG_DATA_HOME` under `t/`. Runs: `real` (Steam off: `InitFlat` fails, `init=1`), `fake`
(stand-in, `init=0`), `marker` (crash marker exists: inactive, everything goes to Steam), `foreign` (no game process: no slot, no
files); plus the net cases with `libmpnet_fake.so` (`fakenet.c`, test stand-in only) as the net part: `callbacks` (ring, 312-byte cut, overflow,
order, `steam_sym` block list), `shutdown` (five child processes: clean, `mpnet_stop` hangs, `steam_mu` held, during loading,
during start; each with the duration of the hook), `rollback` (crash without shutdown through `exit_group`, marker, two hits, `make shim-reset`,
stable rule with `libmpshim_stable1.so`, which uses 1 s instead of 120 s), `load` (nothing installed, name with `../`, file missing or not an ELF, writable by others, ABI error, `mpnet_start` fails, new version does not load -> fallback). Checked: forwarding, lazy init, `shim_state`, crash marker, echo, three messages per slot, empty call, wrong
command, non-UTF-8, 65,524 bytes and one more, ring overflow without a bridge, 1000 rounds with 20 KB. Simultaneous writing
(bridge thread) and reading (game thread) is checked by `../common/test_channel.c` under TSan. Exit code = number of errors.

## Loading in the lab

```
MISTRIA_LAB_SHIM=$PWD/native/shim-spike/libmpshim.so MISTRIA_LAB_FAKE_STEAM=1 tools/lab.sh start a
python3 -I tools/mmapi.py a mp_lab_shim_io 1000 20000     # rounds, payload in bytes; result as JSON in the mod log ("shim io")
```

`MISTRIA_LAB_FAKE_STEAM=1` loads the stand-in from the same folder behind the shim and belongs only in a lab without Steam. The game
must be in a world (the mod tick is missing on the title screen). In the Steam Linux Runtime container the lab copy runs like this: export
`LD_PRELOAD` and call `<runtime>/_v2-entry-point --verb=waitforexitandrun -- ./FieldsOfMistria` instead of the EXE, with
`PRESSURE_VESSEL_VARIABLE_DIR` set to a lab folder and `PRESSURE_VESSEL_FILESYSTEMS_RW` set to the data folder and the shim folder.
`_v2-entry-point` passes `LD_PRELOAD` on as `--ld-preloads=` to `pressure-vessel-wrap`, which exports the library's folder into the
container. The launch option for Steam would be `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<path>/libmpshim.so" %command%`.

## P0 result 2026-12-06 (spike state, commands of that time)

Linux lab, game copy, gamescope without a monitor, Steam stand-in (`MP_LAB_FAKE_STEAM=1`) except where noted. Evidence is in
`shim.log` of the lab, in the mod log (`shim probe:`, `shim env roundtrip`) and in the pressure-vessel log (`$LAB/pv-var/slr-*.log`).
Verdict: **Go with changes** to the plan (see below).

| Item | Question | Finding | Evidence |
|---|---|---|---|
| P0.1 | Does the shim load via `LD_PRELOAD`, does `steam_unlock_achievement("mp\|…")` hit `SetAchievement` | Yes | `loaded mp-shim-spike 1 fake=1 pid=…`, `SetAchievement mp took 110 ns`; `/proc/<pid>/maps` shows `libmpshim.so` five times |
| P0.1 | Does the lab copy run in the SLR4 container like the real game? | No, `tools/lab.sh` starts the EXE directly. Starting the container through `_v2-entry-point` of the real runtime (read-only) works; the preload arrives | Container process: `/etc/os-release` = "Steam Runtime 4", `/run/pressure-vessel/pv-from-host`, libc from `/run/host/usr/lib/libc.so.6`; pv log: `--ld-preloads=…/libmpshim.so`, "Exporting parent of …/libmpshim.so"; `shim.log` in the container: `loaded … pid=<container-pid>`; `mp\|memok` → `true`, 1000 × 20 KB echo without errors |
| P0.2 | `buffer_get_address` as the address for the shim | **No.** The builtin returns a `ptr` userdata, not a number: `string()` → `<user_data 0x…>`, every number conversion (`floor`, `int64`, `real`, `string_format`, `+0`, `buffer_write u64`) throws "expected f64, found userdata", `==` of two calls is `false`. The hex address points to the userdata box (+0 = 0, +8 = 0xffff…fffe), only box+32 points to the buffer content (magic found). Not usable for a product protocol | Mod log `shim probe:` (`addr_type: "ptr"`, `addr_int: false`, `same_call: false`), `shim.log` `dump: +32 -> magic`, `pull_to: buffer not readable, magic or cap wrong` |
| P0.2 | `process_vm_*` on the own process vs. pointer, Yama | `process_vm_readv` on the own PID works on the host and in the container (`ptrace_scope` = 1 does not apply to the own process). Pointer mode (`mp\|direct\|1`) is built and checked in the harness, not measured in the game because no usable address exists | `mp\|memok` → `true` (host, run 5; container, instance b) |
| P0.3 | Buffer header via `buffer_u32`, messages from byte 32 with NUL, 20 KB, limit 65,524 B, `mp_chan_pull` −1/−2 | `buffer_u32` reading matches the u8 assembly (`u32_eq_u8: true`). Several NUL-separated messages per buffer: cannot be checked in the game (no buffer access), only in the harness. Environment return route: 20 KB clean, 65,524 B get through, 65,525 B are dropped and counted. −1/−2 only in the host test `native/common/test_channel.c` (ASan, UBSan, green); `channel.c` is not linked into the spike | Mod log `shim env roundtrip 3x65522 B` `received: 3`, `3x65523 B` `received: 0`; `shim.log` `error: env: payload longer than MSG_MAX`, `drop=3` |
| P0.4 | Call time of `steam_unlock_achievement` with 20 KB (target < 0.5 ms), 1000-round echo | Far below the target. Host: send 8.8 µs on average (max 116), read through `environment_get_variable` 1.6 µs (max 5), 21 ms for 1000 rounds; 100 B: 1.6 µs / 0.2 µs; 1 KB: 1.6 µs / 0.3 µs. Container: send 4.4 µs (max 21), read 1.9 µs (max 18), 16 ms. Inside the shim 147 ns on average, max 25.6 µs over 180,136 calls (`putenv` slot); the earlier `setenv` version was at 1,081 ns | Mod log `shim env roundtrip 1000x20000 B`, `shim.log` `stats … mean_ns=147 max_ns=25600` |
| P0.5 | Return value `true`/`false` of `SetAchievement`: freezing, toast, `StoreStats`, real library without Steam | The return value arrives in GML (`steam_unlock_achievement` returns `true`, after `mp\|ret\|0` `false`). On `true` the game calls `StoreStats` after **every** `SetAchievement`; on `false` none. The plan is right: return `false`, then `skip_store` is not needed. No freezing: 59.9 fps over a 601 s endurance run. Toast not observable with the stand-in (no overlay). Real `libsteam_api.so` without a running Steam: `SteamAPI_InitFlat` → 1 (error), game log "Failed to initialize Steam", afterwards the game **never** calls `SetAchievement`, `steam_unlock_achievement` returns `false`, the channel is dead | `shim.log` `store_skip=32` (ret true) versus `store_skip=0 store_pass=0` after 34 calls (ret false); instance without the stand-in: `shim.log` only `loaded` and `InitFlat -> 1`, `mp_lab_shim_cmd ping` → `false` |
| P0.6 | 10 minutes with an active channel: crash, `[MT]` errors, RSS | 277 rounds × 1000 × 20 KB in 601 s, 0 wrong replies, shim `err=0 drop=0`, no `[MT]` error line, `error_log.json` unchanged, game keeps running. RSS (`setenv` version): 2,767,640 kB → 2,884,292 kB after 1 min → flat until round 240 (≤ 2,885,440 kB) → 3,052,616 kB at the end; the jump is not proportional to the number of messages, cause not confirmed. `putenv` version in the container, 60,000 messages: 2,659,560 → 2,737,008 kB (short, not 10 min) | Endurance run log, `shim.log` `stats … err=0 drop=0`, `/proc/<pid>/status` |

Consequences for the plan (proposal, `docs/PLAN-V6-NETCODE.md` not changed): return route through a fixed environment slot instead of
GML buffer and `process_vm_writev`; the message limit stays 65,524 bytes, several messages per read need a separator
without NUL (e.g. `0x1e`) or one read per message per frame; `SetAchievement` returns `false` for `mp|`, `skip_store` is dropped;
glibc limit of the shim 2.34; preload in the container confirmed, starting through `--ld-preloads` is the way for the Steam launch option; the channel
requires `SteamAPI_Init` to succeed (without Steam the game does not call the builtins), so the product needs a message for that.

## What is still missing

- Bridge to the relay (UDP loopback in the `mp|io` call) and the relay counterpart; until then sends only fill the ring (8, overflow into `drop`).
- Everything from the measurement list in the plan (section 9): slot with `0x1e` in the game, times of the new version, RSS over 10 minutes, start through the
  real Steam launch option with overlay and toast, whether Steam notes a `SetAchievement` with `false`, multithreading in the game.
- Re-patching: the shim relies only on symbol names. After a game update, compare `nm -D --undefined-only FieldsOfMistria | grep -i steam`
  against `../expected-imports.txt`.
