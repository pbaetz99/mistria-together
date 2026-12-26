# Building the native parts

This folder is the C source of the native files in the Mistria Together release zips. Snapshot: release `1.0.0-beta15.1`
(`MP_NET_VERSION` in `net/net_main.c`). Licence: GPL-3.0 (`../LICENSE`); `third_party/` keeps its own licences
(BearSSL: MIT, Monocypher: BSD-2-Clause or CC0), both GPL-compatible. No game code or game assets are in here. Code comments
and the folder READMEs are in English; the code is the reference.

## What is in it

| Folder | What it does | Release file |
|---|---|---|
| `net/` | The network part, loaded into the game process: encrypted connection to your partner (Steam or direct UDP), world sync, update check (downloads a bundle from GitHub, verifies an Ed25519 signature with the public key in `net/update.c`, stages it), the install step, crash/diagnostic scrubbing. No private data is sent anywhere else. | `libmpnet.so` (Linux), `mpnet.dll` (Windows) |
| `shim-spike/` | Linux loader. Sits where the game expects `libsteam_api.so`, forwards to the real one and loads `libmpnet.so`, with a crash marker and rollback if the net part misbehaves. (The folder name is historical.) | `libmpshim.so` |
| `shim-windows/` | Windows loader: a proxy `steam_api64.dll` that forwards every Steam call to the original and loads `mpnet.dll`. | `steam_api64.dll` |
| `common/` | Shared channel code between loader and net part. | linked in |
| `third_party/` | BearSSL subset (TLS for the update download), Monocypher (crypto). | linked in |

The signing key that signs releases is private and not in this repository; only the public key is.

## Build

Linux (needs `clang`, `gcc`, `make`, `python3`; Windows targets also `lld`, `llvm`):

    make -C native/net libmpnet.so          # shipped: native/net/libmpnet.so
    make -C native/shim-spike libmpshim.so  # shipped: native/shim-spike/libmpshim.so

Windows files are cross-built on Linux with clang and lld-link (freestanding, no CRT; no mingw needed):

    make -C native/net win                  # shipped: native/net/build/win/mpnet.dll (also runs the import/hardening check)
    make -C native/shim-windows DEPOT=<folder with the game's original steam_api64.dll> build/steam_api64.dll

The proxy takes its export list from the game's own `steam_api64.dll` (`DEPOT`), which is not redistributed here. Without
`DEPOT` it builds with a 26-name stand-in list that is enough to test but not the shipped file.

Tests, fuzzers and lab helpers are not part of this repository; only what the four release files need is here. The
`test`, `tsan`, `fuzz-smoke` and the `check-*` targets (except `check-hardening-win`, part of `make win`) therefore do not
run from this tree.

## Compare with a release

Build with `LC_ALL=en_US.UTF-8 make ...` in a fresh clone (`locale -a` must list `en_US.utf8`). Another system language changes the
order inside `libmpnet.so`, and with it its checksum (`libmpshim.so` is the same in every language).

    sha256sum native/net/libmpnet.so native/shim-spike/libmpshim.so
    unzip -p Mistria-Together-Beta-Linux.zip 'Mistria-Together-Beta-Linux/shim/libmpnet.so' | sha256sum   # same for libmpshim.so

Windows DLLs carry a PE build timestamp, so compare after zeroing the 4-byte `TimeDateStamp` (PE header offset +8).

## Reproducibility, honestly

Checked on 2026-12-27 against the `1.0.0-beta15.1` zips, building a fresh copy of this tree with clang 23.1.7 and gcc 16.2.1:

- `libmpnet.so` and `libmpshim.so`: bit-identical to the release files (built with `LC_ALL=en_US.UTF-8`).
- `mpnet.dll` and `steam_api64.dll` (with `DEPOT`): identical except the 4-byte PE timestamp, which changes with every build.

Not guaranteed: a different compiler or linker version can give different bytes with the same behaviour. Builds are not
pinned to a toolchain, so treat byte-equality as "expected with the same toolchain", not as a promise.
