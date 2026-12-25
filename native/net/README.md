# Net part in C

Runs inside the game process (plan `docs/PLAN-V6-INPROCESS.md`). A memory error here ends the game. So these rules apply to every
file in this folder; a review rejects anything that violates them.

## Rules for all building blocks

1. **No recursion.** Every loop has a fixed upper bound. Nested data (JSON) is checked with a fixed counter
   instead of a call stack.
2. **Fixed limits** from `mp_limits.h` (bit-identical to `RelayLimits.cs` of the C# relay). Every input from the partner, from Steam and
   from files is checked against its limit before the first access; too big means `MP_E_LIMIT`: drop it and count it.
   Length and size calculations are checked for overflow. No VLAs, no large buffers on the stack (the Makefile
   sets `-Wvla -Wframe-larger-than=16384`).
3. **No `malloc` in the network path.** Memory is obtained only once in `mpnet_start` and distributed through `mp_pool` or fixed fields in the
   state. Full means `MP_E_FULL`: drop and count, never wait.
4. **No global mutable data** except in the state that `mpnet_start` creates and that every function receives as a pointer.
   `static const` tables are allowed. The log target and counters also hang off the state (`mp_log`).
5. **Errors as return values** (`mp_err.h`): 0 is success, negative is an error that the caller handles. No `abort`,
   no `assert`, no `exit` in product code.
6. **Secrets** (codes, tokens, SRP values, keys) are never logged and are wiped with `crypto_wipe` after use.

## Thread rules

- **One net thread** does network, files, channel, crypto and Steam. No thread pool, no callbacks on foreign threads, no
  signal handlers, no `fork`.
- Only O(1) hooks without I/O come from the game (loader); they share with the net thread only a ring with its own lock, which is
  held for a `memcpy` at most.
- Steam only under `steam_mu` (with a time limit) and never after `steam_dead`.
- No destructor, no `atexit`, no `dlclose`, no `join` on exit; stopping happens only through the `Shutdown` hook.
- `mp_pool` and all buffers belong to exactly one thread. Anything two threads share needs a lock and a TSan test.

## Building and checking

`make test` (glibc upper limit 2.34 and no Steam exports in `libmpnet.so`, then all `tests/test_*.c` with ASan/UBSan),
`make tsan` (the same tests with TSan), `make fuzz-smoke` (every `fuzz/fuzz_*.c` for 30 s, `FUZZ_SECONDS=` changes that).
New building blocks only add files: `<name>.c`/`<name>.h` here (`*_win.c` is built only by the Windows build), `tests/test_<name>.c` (own `main`, `tests/mp_test.h`),
`fuzz/fuzz_<name>.c` (`LLVMFuzzerTestOneInput`), start corpus optional in `fuzz/corpus/fuzz_<name>/`. The Makefile finds them.
Third-party code lives in `../third_party/` (Monocypher, BearSSL subset) and is reachable through `-I`.

## In-game update (`bundle.*`, `update*.c`, `https*.c`, `plat_fs.h`; plan AP13, S14, AP-23)

Once per game start (20 s after the start, own thread), fetches the signed bundle (`.mmpu`) of its channel from GitHub, checks it
and unpacks it into a folder `staged-<seq>/`. The partner update (offer and pieces through the session) no longer exists (U-3):
the session drops packets of kind 4 and `upd_offer/get/gone`; the wire format in `codec.c` stays (shared goldens with C#).
**Installing does not belong here**: that reads `staged.json` (Windows: the next section, in the helper after the game ends; Linux:
`../shim-spike/install.sh`, in the loader before the game starts, AP-23).
- Channels (U-1, U-2): `stable` fetches `releases/latest/download/` (there is no release for it at present, 5.x was withdrawn), `beta` the fixed pre-release `releases/download/beta-channel/`
  (`update.h`). The channel is in the signed manifest (`"channel"`, missing = stable); a bundle of the other channel is never taken,
  not even in the install. `seq` counts per channel (`installed.json` and `staged.json` carry the channel; if missing, it is stable). The
  channel comes from `momi_mp/channel_want` (switch in the mod menu), otherwise from the marker `momi_mp/channel` of the beta scripts, otherwise stable.
- Switch "Automatic updates" (`momi_mp/updates_want`, written by the mod menu, `off` or `on`; blanks around it do not
  matter, at most 256 bytes, missing, empty or damaged = on; the mod reads it by the same rule), looked at every second
  and once more when the game ends (`mp_update_off`): off means no check, a running download is cut and `staged.json` with its folder goes, so
  the loaders find nothing to install. While a cut-off Windows install is not put back yet, or a done one lacks its last steps (`install.json`),
  `staged.json` stays: the loader starts the helper for it, which puts the backup back or finishes and, with updates off, installs nothing
  new. On Linux `mpnet_verify_staged`, which the loader asks before an install, looks at the switch too: a file written by hand while the
  game is closed, or a game killed right after the click, stops an update that is already staged.
- Flow: fetch `offer.mmph` (only the signed head), check signature, channel, `seq` above the floor, version newer than the running one
  (`mp_update_ver_newer`, rule of `mt_ver_newer`), at most three failed attempts per head, space; then `bundle.mmpu` with exactly the
  announced length, whose head must match the offer's head byte for byte; then scan and storage in the net thread as before.
  No network, 404 or no HTTPS library: only one line in the log, no status, the next start asks again.
- HTTPS (`https.c`, `https_linux.c`, `https_win.c`): on Linux libcurl through `dlopen` (`libcurl.so.4`, otherwise `libcurl-gnutls.so.4`),
  on Windows WinHTTP (new in `win/allowed-imports.txt`). Only `https`, only the hosts of GitHub (`mp_https_url_ok`), redirects
  followed by ourselves and each one re-checked, at most 5, time limits in `https.h`, file never larger than announced.
- `bundle.c`: head (magic, length, manifest, Ed25519 signature) and path rules as in `UpdateBundle.cs`, plus format 2 (native:
  `mod/…`, `net/mpnet.dll`, `loader/steam_api64.dll`, fields `abi`, `channel`). The net part does not read format 1 (relay)
  ("unsupported manifest format"). The scan hashes and unpacks in one pass, at most 256 KiB per tick.
- Storage under `env.dir`: `incoming/offer.part`, `incoming/<id>.part`, `staged-<seq>.tmp/`, `staged-<seq>/`, `staged.json`
  (commit point, written last), `installed.json` (from the install), `attempts.txt` (counts, per head ID, bundles that fail
  the check; aborted downloads and disk errors do not count). `env.min_seq` is an additional lower bound.
- **Key:** `mp_update_key` in `update.c` is the public key from `relay/…/Update/update-public.key` (one key
  for both channels). `env.pub == NULL` or `env.fetch == NULL` means off.
- **Rule 3 (no malloc):** exceptions are `opendir`/`readdir` in `plat_fs_linux.c` and whatever libcurl allocates itself.
- Tests: `tests/test_bundle.c`, `test_bundle_golden.c` (bundles packed by C#, including the beta bundle, `tests/golden/bundle.txt`, generated with
  `cd tests/golden/gen && dotnet run -c Release`), `test_plat_fs.c`, `test_update.c` (GitHub played from memory: channels,
  `seq` per channel, no network, broken bundle, URL rules), `fuzz/fuzz_bundle.c`. All at once: `make test && make tsan`.
- Packing: `tools/publish-update.sh --channel beta|stable [--out DIR] [--github]` (own number per channel: `update-seq`,
  `update-seq-beta`); underneath `update-pack --format native --abi N --channel beta …`.

## Install on Windows (`install.h`, `install_win.c`, `install_check.c`, `zipcheck.*`; plan 5.4, AP17, S20)

Installs a staged bundle (`staged.json`, `staged-<seq>/`) **after the game ends** (AP-23): on a clean `SteamAPI_Shutdown` with
`staged.json`, the loader starts the helper `rundll32 "<net>\mpnet-<v>.dll",mpnet_install install|<momi_mp>|<net>|<game>`
(`install_helper_win.c`). The helper waits until the lock `Local\MistriaTogetherGame` is free (the loader holds it for the whole
game), holds it during the install (a new game waits for it in the loader for up to 200 s) and writes its log to
`update/install-helper.log`. **LD2:** the install writes `update/installed.pending` ("1 <version>"), every start counts it up, a
proven start (`net_proven`) deletes the file; on the third start without proving, the loader starts the helper with `undo`
(`mp_install_undo`: roll back from `Multiplayer.bak-<seq>`, `assets.zip.mpbak`, `steam_api64.dll.mpold`, old `net\current`),
effective after that game. **Never run on a real Windows yet** (A0.5: Defender/SAC with `rundll32`, Steam job).

- **Flow** (`mp_install_tick`, one thread, at most `MP_INSTALL_BUDGET` = 4 MiB of copying or hashing per tick, never waits for MOMI):
  pre-check (signature of the head, `seq`, `abi`, MOMI exe against the built-in SHA-256, free space, failed attempts), then
  copy each file from `staged-<seq>/` next to its target while hashing, export check of the new loader, check
  and back up `assets.zip`, swap the mod folder, MOMI as a child process, swap the loader, switch the net part, `done`.
- **Journal** `update/install.json` (`step`: `extracting`, `mod_swapping`, `momi_running`, `momi_done`, `loader_swapping`,
  `net_switching`, `done`, `rolled_back`), written before the step changes anything in the game. `done` is the commit point;
  `installed.json`, cleanup and emptying `staged.json` afterwards are caught up at the next start. That holds when the bundle's own net part
  already runs, too: `staged_load` keeps `staged.json` as long as the journal names it (`staged_rest`), the mod hears of nothing staged. Everything before it is
  rolled back, in the same run or at the next `mp_install_init`. **After the rollback** it is the old or the new state,
  never a mix. That does not hold for the time between a hard end and the rollback at the next start: for that long
  the game folder is mixed, and the game starts with it (below, "Blocker for S17").
- **Rollback** in this order: `net\current`, `assets.zip`, mod folder, the loader last. After a start with a swapped loader, the new loader under the
  name `steam_api64.dll` is the loaded DLL: it can be renamed, not
  replaced. So it steps aside to `.mpnew`, then `.mpold` gets the name back; the next run deletes `.mpnew`.
  If the rollback cannot look at a file (error, not "missing"), it stops and deletes no backup.
- **Only what was checked:** nothing from `staged-<seq>/` is used that was not hashed against the signed manifest in this run;
  `staged-<seq>/` itself stays unchanged (a new attempt needs it).
- **Export check** (`mp_install_exports_ok` in `install_check.c`): every function that `FieldsOfMistria.exe` imports from `steam_api64.dll` must
  be exported by name by the new loader, otherwise it is not swapped in. PE32+ read by hand, every position checked against the
  file size.
- **MOMI** is never loaded, only started: `ModsOfMistriaInstaller-cli.exe` with the SHA-256 from `tools/windows/Common.ps1`
  (`make check-momi-pin` keeps both equal), without arguments in its folder, input `NUL`, output to
  `update/momi-log.txt`, at most `MP_INSTALL_MOMI_LIMIT_MS` (180 s), then terminated. Success means what `Test-MomiLog` requires
  ("compile gate: OK", "N mod(s) installed" with none skipped, guessed game folder equal to our own); the exit code does not count.
- **`assets.zip`** is written by MOMI in place (gate A0.8). Before the run, `zipcheck.c` checks the archive completely (end records, also
  zip64, directory, CRC-32 of every entry) and copies it to `assets.zip.mpbak` (first `.mpbak.new`, flushed, then
  renamed). Going back takes a single rename. The original has only uncompressed entries; a file built by MOMI
  also has compressed ones (measured 45 to 142, the largest 172,349 bytes). `zipcheck.c` inflates those itself (inflate per
  RFC 1951, one entry per call, at most `MP_ZIPCHECK_INFLATE_MAX` = 4 MiB packed and unpacked) and sums them up. If the
  file has an entry that cannot be summed (encrypted, zip64 sizes, other method, too long), it is not
  backed up and the run ends as a failed attempt.
- **Loader:** the loaded `steam_api64.dll` is renamed to `.mpold`, `.mpnew` gets its name (`MoveFileExW`).
- **Net part:** `net\mpnet-<version>.dll`, `net\current` names the version; the version must be a file name under the rules of the
  loader and must differ from the running one.
- **Attempts:** a rolled-back run costs the bundle one attempt (`attempts.txt`). After `MP_MAX_UPDATE_ATTEMPTS` (3), the same
  bundle is no longer touched (state `needs_setup`: the manual way). Without an attempt and without intervention remain: wrong
  or missing MOMI, different `abi` (`needs_setup`); too little space, an old loader that is still loaded (waits for the
  next start). An unreadable journal means: nothing is installed in this session.
- **State for the mod** (`mp_update.json`): `installing`, `installed`, `failed`, `needs_setup`, `dryrun_ok`.
- **In the product** since AP-23: `install_win.c`, `install_check.c`, `zipcheck.c`, `plat_proc_win.c` and `install_helper_win.c`
  (export `mpnet_installW`); the process imports are in `win/allowed-imports.txt` without a blocker keyword.
- **Process start:** `plat_process_start`/`_poll`/`_kill` in `plat.h`, implemented only in `plat_proc_win.c` (`CreateProcessW` without a window;
  the child inherits exactly two handles, `NUL` and the log). The log is opened without delete sharing: if it cannot be deleted,
  a MOMI from the last session is still alive, and the rollback waits for it (at most as long as the MOMI limit, then
  the journal stays and the next start tries again).
- **Tests:** `win/tests/test_install.c` (only `make test-win`, under Wine): hard kill at each of the 16 positions
  (`MP_AT_*`, the test program starts itself as a child and ends there with `ExitProcess`), hard kill at each of the
  6 positions in the rollback (`MP_AT_RB_*`), loader with a missing export, MOMI with a wrong SHA-256, fourth attempt, MOMI hangs,
  MOMI leaves the mod out, orphaned MOMI, damaged `assets.zip`, modified or foreign-signed bundle. After a
  loader swap, the test loads the new loader with `LoadLibraryW` before the rollback runs, as the game would.
  `win/tests/fakemomi.c` plays MOMI, `win/tests/pe_fix.c` the game and loader. `tests/test_zipcheck.c` runs on Linux
  (ASan, TSan) and Windows; the compressed entries in it come from zlib (`tests/deflate_fixture.h`).

**Earlier blocker for S17** (run report `tests/lab/runs/2026-12-08-s20-offline.md`): Because the install since AP-23 runs only after the
game ends, in the helper, and a new game waits for it, there is no running game under the swap anymore and no
start with a half state while the helper lives. What remains open is the case where the helper itself ends hard (Steam job, shutdown):
then the journal stays there, and only the next helper (next update) rolls back. The points below still apply for that.

- **No loader between two renames:** in the swap and in the rollback there is briefly no `steam_api64.dll`. If the game ends
  exactly there, it no longer starts and cannot help itself. Needs the VM and a decision (for example
  `ReplaceFileW`, one more import, or a rollback in the loader).
- **Start with a mixed state:** if the game ends hard between `momi_running` and `done`, the next start loads a half
  or new `assets.zip` and the new mod before this code rolls back; an orphaned MOMI can keep writing meanwhile
  (plan 5.4.5: on Windows only the loader or the manual way helps). The plan acceptance "after every abort, the
  harness EXE starts" is therefore not met, only "after the rollback the state is old or new".
- **Different `abi`:** if the game ends hard after the loader swap and before `net\current`, the new loader does not load the old
  net part. Then this code does not run at all and the rollback never happens.
- **A0.7 (S23b):** if the game keeps `assets.zip` open, three things depend on it: whether MOMI may rewrite it under the running game,
  whether resetting by rename works (otherwise the rollback stops every time), and with what sharing it is
  open. `begin()` does not ask whether a co-op session is running; that belongs to the hookup.
- **Fallback of the loader** to `net\last_good` (`../shim-windows/steam_api64_proxy.c`) goes around `installed.json`:
  afterwards the net part is old, `installed.json` names the new `seq`, and the bundle is never accepted again. Needs a
  decision: a field in the manifest for security updates (then delete `net\last_good` and the old `mpnet` DLL, S10b)
  and a comparison of `net\current` with `installed.json` at start.
- **Bundle pushed in later:** `update.c` keeps downloading during the install; `staged_clear()` deletes `staged.json` even if
  it meanwhile names a newer bundle (new download, no harm). At the hookup: load nothing while
  `mp_install_busy`.
- **Existing `mpnet-<version>.dll`:** if a bundle carries the version of `net\last_good`, the run deletes that file.

Open and known, without a blocker:

- Never run on a real Windows. The VM needs: all journal cases on NTFS, the rollback with a really loaded
  loader, Defender and Smart App Control with the child process (A0.5), whether `GetExitCodeProcess` after `TerminateProcess` already
  reports "ended" before MOMI has closed its handles, and whether MOMI starts children of its own (`TerminateProcess` hits only itself).
- The MOMI exe is hashed in the pre-check and started later through its path; whoever can write to the folder can swap it
  in between (they could also swap the net part itself).
- A failed attempt also counts if the game is closed during the install: closing it three times in the first minute leads to `needs_setup`.
- Not built: a manual update script and the mod's texts for `needs_setup` (S21, S15), the hookup (S17).
- MOMI runs for every bundle, even if the mod folder has not changed (about 635 MB rewritten each time).
- A game folder reported by MOMI with characters outside ASCII is not compared.
- `check-winapi` does not compare the prototypes of `CreateProcessW` and the three attribute-list functions (exception list in
  `win/check_winapi.sh`), only structures, constants, `GetExitCodeProcess` and `TerminateProcess`.
- The branch "file cannot be looked at" in the rollback is only read, not tested (the error cannot be produced under Wine).

## Channel to the mod (`chan.h`, `files.c`, `chan.c`, `auto.c`; plan AP15a, AP22, S16a)

What the relay discussed with the mod through `out.json`, `mp_control.json` and `remote.json` now runs behind an interface
`mp_ch` (`chan.h`): `tick` (one round of bounded work), `recv` (newest whole state or control from the mod),
`send` (the partner's side, the text of `remote.json`), `clear` (session over, partner gone). Behind it stand two channels:

- **File channel** (`mp_file_ch_init`, `files.c`, name `file`): looks at most every `MP_FILES_POLL_MS` (10 ms) at the time, size and
  file number of `out.json` and `mp_control.json` and reads only after a change. An `out.json` from before the start (older than
  2 s before it) counts as a leftover of an old session, `mp_control.json` does not. `remote.json` is written through `.tmp` and rename
  and is not written again with the same text as long as the file is there.
- **Memory channel** (`mp_mem_ch_init`, `chan.c`, name `mem`): through `mp_host.chan_take`/`chan_put` (core `../common/channel.c`).
  A channel message is a piece `<kind><no>.<i>/<n>|<bytes>` (`s` state, `c` control, `r` partner's side) or an
  acknowledgement `a<no>.<i>`. Messages larger than one piece (32,700 bytes on Windows) are split, cut between UTF-8
  characters and reassembled at the receiver, at most `MP_MAX_JSON_BYTES`. Wrong order, a duplicate piece, a foreign
  number and excess length drop the whole message (counter `bad`). Of a long message, at most `MP_CH_WINDOW`
  (4) pieces are in flight without an acknowledgement, because the core holds only 8 messages per direction; if acknowledgements stay away for `MP_CH_STALL_MS`,
  the sender gives up (counter `stalled`) and `send` takes the next one. While a long message is in flight, `send`
  answers `MP_E_AGAIN`: the caller offers the newest state again in the next round. The format also applies to
  the mod side (`mp_channel_*`, S16b); it is given in full in `chan.h`.

Files stay independent of the channel (`files.h`): `mp_status.json` (`mp_status_set`, `mp_status_tick` every 500 ms, schema of the
relay plus the field `chan` with `mem` or `file`; only fixed keys made of lowercase letters, digits and `_`) and the files of the
world copy (`mp_snap_*`: request and reply through `mp_snap_request`/`mp_snap_ready`, `mp_resync`, `mp_apply_world`, receiving into
`<name>.part` and renaming only at completion). The world copy protocol belongs to `snapshot.c` (S13).
`auto.c` is the rule from `AutoRelay.cs` as a pure function: `mp_auto_step` says, for every new `mp_control.json`, whether the
session stays, only the Steam door is moved, or it is restarted. None of this is hooked up before S17.

- **Memory**: `mp_file_ch` about 2 MiB, `mp_mem_ch` about 2.2 MiB, each once from the block of `mpnet_start`; no allocation afterwards.
- **Not built**: the mod side (S16b), the game-is-running probe and the update door from `AutoRelay.cs`
  (in the game process the game is never gone), the non-atomic emergency route of `WriteRemoteLockedAsync`.
- **Checks**: `tests/test_files.c` (cases from `OutFileWatcherTests.cs`, `RemoteWriteTests.cs`, `StatusReporterTests.cs`,
  `RelayFileStoreTests.cs`), `tests/test_auto.c` (AutoRelay cases from `SteamPartsTests.cs`, `SteamInviteTests.cs`,
  `HardeningTests.cs`), `tests/test_chan.c` (real channel core with 32,700 bytes: 1 MiB in both directions bit-identical,
  rejections, giving up, echo with the game on its own thread, the same lines over both channels).

## Data packets (`snapshot.*`, `crash.*`, `diag*.c`, `report_int.h`; plan S13)

World copy, crash report and diag report (packet kind 5) as in the C# relay, with the same file names and rates and, where nothing
private is in the game, the same bytes. Not yet connected to the session (S17); the owner creates the states once
(`mp_crash_rep` about 1.5 MiB, `mp_diag` about 800 KiB, work buffer for partner reports `MP_DIAG_PARTNER_WORK`), never on a
stack.

- `snapshot.c`: receiver (`SnapshotReceiver.cs`) and host side (`RelayHost.SendSnapshot`). Limit 64 MiB per file on both
  sides, pieces of 900 bytes, the host reads the files piece by piece. Everything that touches the folder (request and reply,
  `.part` files, `mp_apply_world`) runs through the `mp_snap_*` helpers from `files.h`; `mp_snap_rx_init` and `mp_snap_env`
  get the folder's `mp_files` for that.
- `crash.c`: `CrashReporter`, `CrashReportStore`, `IntervalGate`. In the process there is no report at the moment of the crash: the
  net part dies with the game, finds `error_log.json` at the next start and sends the report in the next session.
  **Unlike the relay** (plan I8): the own report is cleaned with `mp_diag_scrub` before it is stored and sent, also
  one left behind by the relay and not yet sent. `crash_pending.txt` may name only an `own-*` report.
- `diag.c` (reports, storage, rates), `diag_text.c` (text as C# sees it, cleaning), `diag_json.c` (JSON as
  System.Text.Json writes it). The evaluation of `log.txt` and the mod log runs only in the net thread, at most 256 KiB per look.
  **The control (switch `diag`, role, `ip`, `join_code`) never comes from `mp_control.json`**: with the memory channel the
  file does not exist, and one left behind by the relay would be stale. The session passes every control message of the channel to
  `mp_diag_control`; before the first one, nothing is evaluated.
- Cleaning: as in the relay (user name, home paths also with spaces, IPv4, SteamID, `ip` and `join_code`), plus
  every hex run of 32 or more characters (salt, full HMAC; `docs/PLAN-HOSTSAVE.md` section 3) and the home path as Wine and
  Proton write it (`Z:\home\<name>`, also with doubled backslashes). Figure keys `s:` or `c:` at the start of a word
  with 16 or more hex characters are dropped as in the relay since S49 (there exactly 16 or 32 lowercase characters, here the whole run).
  Keys and salt are dropped before any shortening of a log line and also from property names; a SteamID as a JSON number
  becomes `"<steamid>"`; the prefix `7656120` also counts as a SteamID. Where "same bytes as the relay" and "nothing
  private in the report" (I8) contradict each other, I8 wins. Deviations and shortcuts are in the header of `diag.h` and
  `crash.h`.
- For S17: `mp_diag_control` on every control message, `mp_diag_session` on every connection setup, partner packets only as
  host and behind `mp_intake_accept`, wipe `mp_diag` at stop (it holds the join code, like `mp_auto`). World copy:
  `mp_snap_rx_*` only as joiner, `mp_snap_tx_request` only as host (a host that accepted `snap_begin` would have its
  world replaced). `user` in `mp_diag_env` and `mp_crash_init` is the name the operating system gives; under Proton that
  is not the Linux name, and the home path rule applies there.
- Comparison with the relay: the relay itself generates `tests/golden/diag.txt` (`tests/golden/gen/DiagGolden.cs`, call as above:
  `cd tests/golden/gen && dotnet run -c Release`). `tests/test_snapshot.c`, `test_crash.c`, `test_diag.c` compare packets,
  file names, state files, cleaning and whole reports byte for byte; `fuzz/fuzz_diag.c` is the fuzz target for packet kind 5.
  **Trap:** from S55 on, the relay first writes its `env` report for the joiner. A newly generated `diag.txt` therefore has
  different `report` lines `scrub` and `order`. Until `env` is built here, take over only the lines whose input was changed
  (done for `gamecut` and `cut400`: filler letter `x` instead of `a`, because a long run of `a` now counts as a salt,
  and for the two `scrub` inputs with figure keys). State 487ca6e: all other lines of today's relay are the same.
- Windows: `test_snapshot`, `test_crash` and `test_diag` are in `WTESTS`, `make test-win` runs them under Wine too.
- Open: the `env` report (the joiner's laptop state, in the relay since S55) is only stored here, not generated (own
  track before S17). The crash report does not know the counterpart's host name and join code and is not bound to a session:
  a crash from an earlier session goes to the next partner. The world copy has no deadline for a send or
  receive phase that never ends.

## The joiner's figure (`figure.*`, packet kind 6 in `codec.*`; plan S13, `docs/PLAN-HOSTSAVE.md` sections 3 and 5)

A section of her figure travels to the host as packet kind 6 `FigurePart`: raw UTF-8 JSON, 1 byte to 256 KiB, only joiner to
host. As in the relay (`Figure/FigureParts.cs`, `RelayPacketCodec.cs`) and not yet connected to the session (S17).

- `codec.*`: `MP_PKT_FIGURE`, `mp_codec_enc_figure`, the case in `mp_codec_decode` (empty `MP_E_FORMAT`, over 256 KiB
  `MP_E_LIMIT`). A net part or relay from before packet kind 6 drops it as an unknown kind.
- `figure.c`, `mp_figure_accept`: what a host accepts, in the order of `FigureInbox.Refusal`: direction (a joiner
  never accepts a figure packet), kind and size, bound partner, rate (4 per second after a burst of 16, counted before reading the
  JSON), a JSON object with at most 16 levels. **The mod checks the content**, the net part only size and depth.
- `mp_figure_key`: the key under which the host stores her figure (`peer_key` in the status), as a pure function:
  `s:` + the first 32 hex characters of HMAC-SHA256(salt, `steam:` + SteamID64), without Steam `c:` + install ID. Over
  Steam without a salt there is no key. **SteamID and salt belong to the caller and never reach the log, status or report**;
  of the key at most the first 4 hex characters. `figure.c` logs nothing and wipes what it put on the stack.
- Deviations from the relay, all stricter or without effect: broken UTF-8 and lone surrogates are rejected (`json.h`);
  the rate is computed in whole milliseconds and thousandths instead of floating point (the Windows build has none).
- For S17 and S12: pass accepted parts together with their key to the mod (in the relay `fh_in.json`), holding at most
  `MP_MAX_FIGURE_QUEUED`; as a joiner, fetch the mod's list and send one part per `MP_FIGURE_SEND_MIN_MS`, and on
  leaving send the rest at once; the salt comes through the control channel, the SteamID from the Steam layer; call `mp_figure_key` once
  per session with the first ID, an ID named later does not change the key. Create `mp_figure_rx` once per
  host run, not per connection (otherwise reconnecting buys a new burst).
- Checks: `tests/test_figure.c` against `tests/golden/figure.txt` (from the relay itself, `tests/golden/gen/FigureGolden.cs`: packet bytes,
  limits, verdicts of `FigureInbox`, rate sequence, key with stand-in IDs), `fuzz/fuzz_figure.c` with a corpus; `test_figure`
  is in `WTESTS`. To regenerate `figure.txt` alone: let the generator write into an empty folder
  (`dotnet run -c Release -- <folder>`) and take over only that file (trap with `diag.txt`, see above).

## Shared headers: `mpnet.h` and `session.h`

Several building blocks share both headers. Whoever changes one does so in a small merge of its own and updates
`tests/test_abi.c`; it is announced beforehand in `ANSAGEN.md`. The number involved differs per header:

- A change to `mpnet.h` raises `MPNET_ABI`. The net part checks this number on load; an already distributed loader
  with a different number gets `MP_E_ABI` (`abi_mismatch`, no co-op until the loader is set up again).
- A change to `session.h` raises `MP_SESSION_REV` and **not** `MPNET_ABI`. Both sides of this seam are in
  the same library, the number is checked only at build time (`tests/test_abi.c`, on request a `_Static_assert` in the
  transport). No user has to set anything up again because of it.

`tests/test_abi.c` pins sizes and offsets with `_Static_assert`; `make test` also builds the file for
`x86_64-pc-windows-msvc` (freestanding, layout only).

- **`mpnet.h`** is the binary interface between loader and net part (two separate libraries, the net part is swapped
  by update). The loader fills `mp_host`: `abi`, result of `SteamAPI_InitFlat`, `steam_sym` (address of a
  function of the real Steam library), `steam_enter`/`steam_leave` (Steam lock, always 0 after `steam_dead`), `cb_take`
  (callback ring, 16 slots, each at most 312 bytes of raw Steam data without a guaranteed NUL), `chan_take`/`chan_put`
  (memory channel to the mod, both `NULL` with the file channel, never only one), `log`, `data_dir` (at most 896 bytes). The net part
  exports exactly `mpnet_start(const mp_host *)` and `mpnet_stop(uint32_t timeout_ms)`; names and pointer types for the
  loader are in the header (`MPNET_START_NAME`, `mpnet_start_fn`, likewise for `stop`). If `abi` does not match,
  `mpnet_start` reads nothing further, starts nothing and returns `MP_E_ABI`. The two calls never overlap; the loader ensures that
  with its state `loading → up → stopping`.
- **`session.h`** is the seam between a transport (UDP, Steam) and the session above it. A transport fills
  `mp_transport` with nine calls: `listen`, `connect`, `stop`, `tick`, `next`, `send`, `close`, `set_room`, `socks`. It
  owns the wire format, peer table and code proof; the session sees a partner only after the proof
  (`MP_EV_CONNECTED`), receives whole relay packets (`MP_EV_PACKET`) and exactly one `MP_EV_CLOSED` per partner with a
  `MP_WHY_*` that points to a fixed status key. Sending is done in four classes with priority state > control >
  snapshot > update. The SteamID appears only in `peer_id` and is never logged. The data of an event is valid only until the
  next call of any function of the same transport.

## Session (`sess.h`, `session.c`, `net_main.c`; plan S17a)

`session.c` is `RelayHost.cs`, `RelayClient.cs`/`ClientSession.cs` and `AutoRelay.cs` above the seam `session.h`: control from
the channel (`chan.h`), host and joiner, world copy (`mp_snap_*`), partner binding (`mp_bindings`), update (`mp_update`, sending through
`mp_sess_upd_*`), crash and diagnostic reports (`mp_crash_*`, `mp_diag_*`, partner packets stored only at the host).
`net_main.c` implements `mpnet.h`: one block from `plat_mem_take`, one net thread with a 10 ms tick, `mpnet_stop` waits with a deadline.
Steam (S17b): `net_main.c` obtains the Steam API through `mp_net_steam_source` (second exception to rule 4: set once before `mpnet_start`;
S12b supplies the real one, tests and lab the stand-in `../shim-spike/labsteam.c`); without a source, Steam reports `steam_off`.

- **Rules from plan S17**: (1) An old relay holds `Global\MomiMpRelay-<sha16>` or `Global\mt-relay-<sha16>` (sha16 = SHA-256
  of the upper-cased path, like `ToUpperInvariant`: on Windows through `LCMapStringEx` with the invariant locale, so umlauts too);
  then `reason:"old_relay_running"`, a log line and a new attempt every 2 s (Linux: no mutex, always free). Without the lock,
  the stop does not touch `remote.json` (it belongs to the old relay).
  (2) The UDP port is bound only while "Play over Steam" is off; Steam on without a Steam transport reports `steam_off`.
- **Steam session (`sess_steam.c`, plan S17b)**: waiting for invitations with role `off` and Steam on (`steam_waiting`/`steam_off`,
  `steam_invite.json` like `SteamInviteListener`, invitations kept 10 min in memory, never with a token in a file), inviting at the
  Steam host (`steam_friends.json`, `steam_invite_req.json`, `steam_invite_ack.json` like `SteamInviteHost`), joining through
  `invite` with the token as the first key and the code only as a substitute (M2, never the other way round), partner pin `steam_partner.txt`
  for both roles. Files left behind by a crash are removed when waiting or the Steam door starts.
- **Join right** (`mp_control.json` field `join`, AP2 requirement F4/B7): `code` (default, also without the field), `friends`,
  `invite` (every other value, also the old `partner`). Under `invite` the Steam door answers only invited friends and the
  remembered partner (`mp_steam_host_rule`); the UDP door opens only under `code`, otherwise `error`/`invite_only`. A change applies
  from the next join and throws nobody out; the UDP door closes as soon as the partner has left.
- **Status**: `mp_status.json` now carries `host:"inproc"`, `version` and `reason` (`old_relay_running`, `net_stopped`), only if
  a version is set; the relay does not write these fields.
- **States**: the joiner sends `out.json` only on change (`mp_state_gate`, Steam at most every 100 ms), the host sends
  `{"players":[...]}` without the receiver's own entry, also to a partner without `player_id` (MODLOG line 71). An own
  `out.json` that is not a state with `player_id` does not replace the last good one. What the output does not take goes again in the next
  tick; a write error of `remote.json` is retried after 1 s. Lines that the partner can trigger per packet
  (`player_id` changed or taken, output full, packet too big) appear in the log at most once per minute.
- **Deviations from the relay** (listed in `sess.h`): no hello, no figure parts (`fh_in`/`fh_out`, S49/S12), no partner update; IPv4 only and numeric addresses only (a host name reports `unreachable`); if the host switches Steam,
  it closes the other door together with the partners. The update is fetched from GitHub (AP-23); the rollback floor
  (plan line 676) stays open with the "Blocker for S17".
- **Checks**: `tests/test_session.c` (cases from `RelayHostTests.cs`, `ClientLoopTests.cs`, `StateSendGate`,
  `HostSendsItsStateToAJoinerWhoHasSentNone`; a full session between two processes over real UDP on loopback with
  join, world copy, states, disconnect, rejoin, wrong code and the socket proof for rule 2),
  `tests/interop_session.sh` (mixed operation against `RelayHost` and `RelayClient`, `CNetSessionTests.cs`). Helper mode:
  `test_session --net DIR` (net part on DIR until `DIR/stop` exists; with `MT_LAB_STEAM` over the stand-in).
  S17b: `tests/test_sess_steam.c` (three nodes over the stand-in: invite, accept, token first, substitute code, join right,
  pin, leftover files, UDP door per rule), mixed operation over Steam in both roles in `CNetSessionTests.cs`.
  Lab build: `make libmpnet_lab.so` (stand-in instead of Steam, `MT_LAB_STEAM=<dir>|<id>|<name>|<id>:<name>:<app>,...`), never ship it.

## UDP transport (`udp_lnl.c`, `udp_rx.c`, `udp_hs.c`, `lnl_chan.c`, `lnl_ring.c`)

The subset of LiteNetLib that the C# relay needs, in C and wire-compatible in both roles (host and
joiner). Version string `momi-mp-udp/3`, update door `momi-mp-upd/2` (dropped without an answer).
PF-12: after the proof, every datagram of the connection is sealed (marker byte `0x1F`, counter, XChaCha20-Poly1305 from
Monocypher with the session key from the SRP secret, window 64 against replay); plaintext from this address is
dropped (`auth_drops`). The C# relay speaks unsealed `momi-mp-udp/2` and is turned away as a different version; only the
test helper `test_udp --peer` (`cfg.plain`) still speaks `udp/2` for the LiteNetLib comparison. A reliable,
ordered channel (channel 0, window 64) with acks, retransmission and fragments up to `MP_MAX_UDP_MESSAGE_BYTES` (1 MiB + 1).
The code proof (`handshake.c`) and the guard (`guard.c`) run inside it: the session sees a partner only after the
proof. None of this is hooked up before S17; without the switch it has no effect.

- **Numbers follow the shipped `LiteNetLib.dll`**, not the 2.0.0 source state: the DLL reports assembly 1.3.5.0, knows
  neither `ReliableMerged` nor `LiteNetManager`, and `Ack` has number 2 (source state: 3). The numbers are in `lnl_chan.h` as `LNL_P_*`.
  If the relay moves LiteNetLib to a state with `ReliableMerged`, everything from 2 on shifts: then
  run `tests/interop_udp.sh`, it shows immediately.
- **Before the proof** (plan section 3): at most `MP_PREAUTH_MAX_PEERS` open partners, `MP_PREAUTH_MAX_PER_SENDER` per
  sender, `MP_PREAUTH_TIMEOUT_MS` to prove, datagrams up to `MP_PREAUTH_MAX_BYTES` (a larger one, also a merged one, ends the connection without its content being read), no fragments. The 1 MiB buffers
  belong only to the proven partner. Five wrong codes block the sender for 30 s (`guard.c`, like `HandshakeGuard`); a blocked or too fast sender
  gets no answer. The guard belongs to the session (`mp_udp_cfg.guard`, one instance for all doors as in the relay); without it, the transport creates a fresh one at every `listen` (tests only). A partner that has said goodbye keeps its place until everything sent has been collected. A joiner gives up (`final`) when `MP_TALLY_MAX` hosts say "wrong code".
- **Memory**: after `mp_udp_init` nothing more is allocated. Everything is in one block (`mp_udp_mem_bytes`), packet blocks
  (224 of 1440 bytes) come from an `mp_pool`; a full queue drops and counts (`mp_udp_stats`).
- **Deliberately not built**: merging when sending (Merged is only received), answers to `PeerNotFound`,
  `InvalidProtocol` and the MTU check, unreliable channels. Two reassembly slots: a third simultaneous
  fragment packet or an out-of-order fragment closes the connection.
- **Checks**: `tests/test_udp.c` (simulated network with loss, duplication, reordering, disconnection; plus a run over real
  loopback sockets), `tests/test_lnl_chan.c`, `fuzz/fuzz_udp.c`. `tests/run_all.sh` starts all stub tests and a short
  fuzz run. `tests/interop_udp.sh` runs the C side as host and as joiner against the real LiteNetLib of the relay
  (connection, wrong version, session full, wrong code including the block, 1 MiB, 10% loss, disconnect, timeout);
  it needs `dotnet` and the relay sources. Helper modes of `test_udp`: `--peer` (host or joiner) and `--proxy` (forwarding
  with loss).

## Hardening of the product build

The net part processes input before the code proof inside the game process. So these switches apply to every product build of the net part and
the loader; a build without them is not shipped. Test, sanitizer and fuzz builds are not
affected.

| Target | Switches | Check |
|---|---|---|
| Linux | `-fstack-protector-strong`, `-D_FORTIFY_SOURCE=2` (with `-O2`), `-ftrivial-auto-var-init=zero`, `-Wl,-z,relro,-z,now` | `readelf`: `__stack_chk_fail` imported, `GNU_RELRO` present, `BIND_NOW` set |
| Windows | `/GS` (`-fstack-protector-strong`; in the freestanding build with an own cookie stub), `/guard:cf` (`-Xclang -cfguard`), `/DYNAMICBASE`, `/HIGHENTROPYVA`, `/NXCOMPAT`, `-ftrivial-auto-var-init=zero` | `make check-hardening-win` (in `make win`): DLL characteristics `DYNAMIC_BASE`, `HIGH_ENTROPY_VA`, `NX_COMPAT`, `GUARD_CF`, cookie and CFG table in the load configuration, stack protection in the objects, only allowed imports |

Linux is implemented: `CF_prod` and the link of `libmpnet.so` carry the switches (`HARD` and `LDHARD` in the Makefile), `make test` checks
them through `make check-hardening` (`../check-hardening.sh`, the same script as for the shim) and fails if stack protection,
full RELRO, `BIND_NOW` or a non-executable stack is missing. `-D_FORTIFY_SOURCE=2` and `-ftrivial-auto-var-init=zero` do not show
in the ELF; the script only counts the `__*_chk` imports. The Windows row applies since the Windows build of the net part (next section, `make check-hardening-win`). If
a switch cannot be set in a build (for example `/guard:cf` without a CRT), the reason is given here; none is
omitted silently. `-ftrivial-auto-var-init=zero` blinds stack probes: the leftover-stack test in `tests/test_handshake.c` therefore marks its field
with `__attribute__((uninitialized))` (counter-check: without the wipes it trips in the product build). New probes need the same. The glibc upper limit 2.34 also applies with `_FORTIFY_SOURCE`.

## Windows build (AP3, `plat_win.c`)

`make win` builds `build/win/mpnet.dll` freestanding: `clang --target=x86_64-pc-windows-msvc`, `lld-link`, no CRT, no
`windows.h`, no Windows SDK on the build machine. The DLL exports exactly `mpnet_start` and `mpnet_stop` (`net_main.c`, S17a).

| File | Content |
|---|---|
| `plat_win.c` | `plat.h` for Windows: threads (`CreateThread`, detached), lock and condition (SRW), clocks (QPC, wall clock), randomness (`BCryptGenRandom`), atomic files, UDP (Winsock), log ring |
| `plat_proc_win.c` | the child process from `plat.h` (`CreateProcessW`, only for the install); not in `mpnet.dll` until S17 |
| `install_win.c` | the install (section "Install on Windows"); calls no Win32 itself, only `plat.h` and `plat_fs.h` |
| `win/rt_win.c` | the libc subset (`mem*`, `str*`, `snprintf`), `__chkstk`, the `/GS` cookie, the CFG hooks including the load configuration, `DllMain` (sets only the cookie) |
| `win/minifmt.c` | `vsnprintf` without a CRT (`%d %i %u %x %X %c %s %p %%`, flags, width, precision); the product needs only `%d %s %u` |
| `win/winapi.h` | hand-written Win32/Winsock declarations; `make check-winapi` holds them against the real headers |
| `win/allowed-imports.txt` | the allowed imports (only KERNEL32, WS2_32, bcrypt); the import libraries are built from it, so an unlisted call cannot be bound. Lines with a third word (`test`, `install`) must not be imported by the product |
| `win/include/` | replaces the libc headers (`-nostdinc`): if net part code calls something that `rt_win.c` does not provide, compilation already fails |
| `win/check_hardening.sh`, `win/check_winapi.sh` | the checks behind the make targets |
| `tests/t_os.h`, `tests/test_plat.c` | the same platform test for Linux and Windows |

Make targets: `make win` (DLL and hardening check), `make selftest-hardening-win` (the same objects linked without the hardening switches:
the check must reject them), `make test-win` (test programs under Wine; without Wine it only builds and says
so), `make check-winapi`, `make check-momi-pin`, `make check-all` (everything: Linux tests, TSan, Windows).
`win/include/` and `win/rt_win.c` belong to the product build; `win/test_rt.c` (console, `malloc`) and `win/tests/` only to the test programs.

Deliberate shortcuts and what differs between Linux and Windows:

- **Paths** are assumed to be UTF-8 and converted for `CreateFileW`; shorter than 260 characters (no `\\?\` prefix). Longer
  paths give `MP_E_IO`, not `MP_E_LIMIT` (`plat.h` limits only to `PLAT_PATH_MAX`). The data folder is far below that;
  if that changes, the prefix is added.
- **`plat_fs_win.c`** (`plat_fs.h`, update): paths UTF-8 to UTF-16, `/` becomes `\`; up to 247 units unchanged, above that an absolute
  path with a drive letter gets `\\?\` (then `.` and `..` count as names, doubled and trailing `\` are dropped); `plat_fs_remove_tree` puts the prefix on every absolute drive path so that the descent goes as deep as the layer creates. Nothing follows links (symlink, junction): files are opened with
  `FILE_FLAG_OPEN_REPARSE_POINT` and reject a link (`MP_E_STATE`), `plat_fs_remove_tree` deletes the link itself and never enters it.
  `pread`/`pwrite` through `OVERLAPPED` on a synchronous handle, rename with `MoveFileExW` (replaces a file, never a folder; without
  `MOVEFILE_COPY_ALLOWED`, so never as a copy; access denied/sharing violation retried for up to 100 ms, likewise when opening). `plat_fs_sync_dir` only checks that
  it is a folder. Not possible: `plat_fs_remove_tree` does not delete read-only files and folders held by others (`MP_E_IO`),
  a `PLAT_FS_READ` handle cannot be flushed. `plat_win.c` (`plat_file_*`) knows no prefix; so `mp_update_init` on Windows rejects a data folder over `MP_UPDATE_DIR_WIN_MAX` (170) bytes with `MP_E_LIMIT`.
- **Flushing a directory** does not exist: `durable` calls `FlushFileBuffers` for the file (before and after the rename) and
  `MOVEFILE_WRITE_THROUGH` when falling back to `MoveFileEx`.
- **Renaming over an open file**: on NTFS `MoveFileEx` probably does not replace an open target, not even with
  `FILE_SHARE_DELETE` (knowledge from the documentation, not visible in Wine). So the writer renames through the handle of the
  temp file (`SetFileInformationByHandle`, `FileRenameInfoEx` with `POSIX_SEMANTICS`, Windows 10 1709 or newer); on any
  other error than access denied/sharing violation it falls back to `MoveFileEx`. Readers open with
  `FILE_SHARE_DELETE`. Writers and readers retry for at most 100 ms (by time, not by attempts: `Sleep(2)` takes
  up to one timer step) when a reader without `FILE_SHARE_DELETE` (such as .NET with `FileShare.Read`) or a virus scanner
  briefly holds the file.
- **Wait times**: Windows ends a timed wait up to one timer step (about 15 ms) too early. Condition and
  `plat_udp_wait` wait out the rest, `plat_mutex_lock_timeout` checks on the monotonic clock anyway; a timeout is therefore never earlier
  than requested. They can end up to one step later (minimum resolution of the sleep calls).
- **UDP**: `SIO_UDP_CONNRESET` off (ICMP errors from earlier sends do not appear as errors), `IP_DONTFRAGMENT` for IPv4,
  IPv6 socket v6 only, truncated datagrams (`WSAEMSGSIZE`) are `MP_E_LIMIT`, `WSAPoll` with `POLLNVAL` for a
  stale copy of a closed socket is `MP_E_IO`. Windows reuses socket handles quickly: whoever passes on a copy of a
  closed socket may, with bad luck, hit someone else's (the network layer keeps only one copy per socket).
- **Log**: timestamps in local time as on Linux.
- **Process start** exists only on Windows and only for the install (`plat_process_start`, section "Install on Windows");
  `plat_linux.c` does not implement it.

`/guard:cf` without a CRT works, but needs three things by hand that the CRT otherwise supplies: the two pointers
`__guard_check_icall_fptr` and `__guard_dispatch_icall_fptr` (default: no check, a plain jump; the Windows loader
writes the real functions into them when CFG is active; as with MSVC they sit in the read-only section `.00cfg`,
`check_hardening.sh` checks that they are in no writable section), a load configuration `_load_config_used` (192 bytes, in
`win/rt_win.c`, fields from symbols that `lld-link` creates itself) and the cookie together with `__security_check_cookie`. The cookie
is formed in `DllMain` at load time from time, counter, process, thread and a stack address (upper 16 bits zero as with the
CRT), otherwise the compiler's fixed default value sits in it. A stack overflow ends the process at once (`int 0x29`,
`FAST_FAIL_STACK_COOKIE_CHECK_FAILURE`) without any handler running; `make test-win` checks that with `win/tests/gsfail.c`.

Not checked (no real Windows here; Wine is not Windows): the real Windows loader with CFG, Defender and Smart App
Control (that the loader makes the `.00cfg` page writable is MSVC behavior, not seen here), NTFS rename under load, the 15 ms timers, Winsock quirks, WSAStartup on a machine without IPv6, loading
into the game process. That belongs in the live tests of the game worker.
