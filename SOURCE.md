# Building the release zips from source

Snapshot: release `1.0.0-beta8`. Licence: GPL-3.0 ([LICENSE](LICENSE)).

## What is where

| Path | What it is | In the zip as |
|---|---|---|
| `mod/` | The mod itself: GML (`mod/gml`), its own tables and texts (`mod/fiddle`, `mod/fiddle/mt_locale`), title art, house location. Loaded by the community mod loader (MOMI). | `Multiplayer/` |
| `tools/lab-off/` | `strip.sh` copies `mod/` for a package and adds `MpLabOff.gml`; `gate.sh` checks the result. | `Multiplayer/gml/MpLabOff.gml` |
| `tools/gmlcalls.py`, `tools/gmlcalls.allow` | Used by `gate.sh`: every function the mod calls must exist in the game or the mod. | - |
| `tools/linux/`, `tools/windows/` | Installer scripts (`beta.sh`, `common.sh`, `Beta.ps1`, `Common.ps1`, the `.bat` starters). | top level of the zip |
| `tools/art_build.py`, `tools/art_katalog.json` | Builds the optional own-pictures mod from the player's sprites folder. | top level of the zip |
| `tools/check-news.sh` | Checks the "What's new" text before a release. | - |
| `docs/LIESMICH-*.txt` | The read-me in the zips. | `LIESMICH.txt` |
| `native/` | The C code of the four native files, see [native/BUILD.md](native/BUILD.md). | `shim/` |
| `tools/package.sh` | Puts it all together. | - |

## Not included

- Game text, game assets and game code. They belong to NPC Studio. In particular:
  - The three rooms of the second house (`mod/tiled/rooms/MtHouse/*.tmx`) are copies of the game's own farmhouse rooms. Only their `.meta.toml` files are here; a package built without the `.tmx` files lacks the second house.
  - The co-op versions of villager lines (`two_*` keys in `mod/fiddle/mt_locale/eng.toml`) are rewritten game dialogue and are left out. Without them the game shows its own line (`mod/fiddle/mt_scenes.toml` still names the keys).
- The test lab (`MpLab*.gml`, tests, fixtures). `strip.sh` removes these files from a package anyway.
- The 5.5 package that the beta zips carry as `zurueck/` (the way back to 5.5). It is the published 5.5.15 release, not built from this tree.

## Build

Needs Linux with `bash`, `python3` (3.11+), `make`, `clang`, `gcc`, `lld`, `llvm`, and:

- `momi-gml-check` from the MOMI command line tool (found under `~/.net`, or set `MOMI_GML_CHECK`).
- The GML of your own game install, extracted, for both game builds the mod supports:
  `$MISTRIA_REF_DIR/build-25915137/assets/gml` and `$MISTRIA_REF_DIR/build-27421739/assets/gml`
  (default `~/.cache/mistria-ref`), and MOMI's GML in `MOMI_GML`.
- `DEPOT` = folder with the game's original `steam_api64.dll` (see [native/BUILD.md](native/BUILD.md)).
- The unpacked 5.5 release (folders `Mistria-Together-Linux/` and `Mistria-Together-Windows/`) as `<5.5 dist>`.

Then, from a git checkout:

    DEPOT=<folder> tools/package.sh --beta <5.5 dist>

This builds the native files, strips and checks the mod, and writes `dist/Mistria-Together-Beta-Linux.zip` and
`dist/Mistria-Together-Beta-Windows.zip`. `--stable` builds the stable package from a version without `-beta`.

## Generated tables

`mod/fiddle/mt_timed.toml`, `mt_heard.toml`, `mt_say_auto.toml`, `mt_scene_spots.toml` and parts of `mt_scenes.toml` are generated from your own game install (names of conversations, rooms and positions, no game text). The generators are not part of this repository; the tables are shipped as built.
