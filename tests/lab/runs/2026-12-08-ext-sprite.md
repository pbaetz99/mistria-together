# Lab 2, spike/ext-sprite: own figure sprites and portrait (2026-12-08)

Branch spike/ext-sprite (off spike/ext-full-a). Lab 2 only, a = host (Mia), b = joiner (Ari), headless gamescope. Spring, day 26 to 27. Game 1.0.8, MOMI 0.18.0, MMAPI 0.18.0.

## Cause of "assets/animations/Placeholder/mt_wanderer.png not found in archive"
MOMI `ImageInstaller.Install` (read from the decompiled installer) walks every animation group of the mod (PNG plus meta). If the meta has **no `atlas`** line it logs "Skipping <name>: missing animation metadata." and does not put the PNG into the archive at all. The game then asks for the file and prints "not found in archive" (mistria/src/app.rs:350). The old attempt had a meta without `atlas`.
With `atlas` set, MOMI packs the strip into the named atlas ("Packed X -> Default atlas (id ...)"; new pages such as DefaultAtlas_4 appear) and installs the PNG.
Not the cause (tested, no effect): `images/*.png`, an `images/*.toml` sprite definition, other meta file names, `images/replace/` (only replaces vanilla sprites that have a matching meta).

## Second finding: portrait atlas by season
The first portrait used `atlas = "PortraitsSummer"` (copy of the Adeline meta). The name box and text showed, but **no portrait** in Spring. The game keeps only the current season's portrait atlas loaded (`season_to_portrait_atlas`, `portrait_atlas_load`; log "Trying to load portrait group PortraitsSpring"). `PortraitsMisc` is never swapped (Mist.gml borrow_portrait_atlas skips it), so the portrait meta uses `atlas = "PortraitsMisc"`. With it the portrait shows in Spring (S3).

## Solution
- tools/make_figure_sprites.py writes the placeholder figure: spr_npc_mt_wanderer_{idle,walk}_{south,north,east} (80x80 frames, offset 40/54, walk 4 frames 0.15 s, atlas Default) and spr_portrait_mt_wanderer_neutral (592x180 = 2 frames of 296x180, 0.2 s, atlas PortraitsMisc). West = east with xscale -1, as in the vanilla scheme.
- mod/animations/NPCs/MtWanderer/ holds the 14 files.
- obj_mp_wanderer.gml: own walk/idle sprite by direction; MpExtFull.gml: `mp_extf_asset`, `mp_extf_sprite` (falls back to the priestess sprite if the asset is missing), `portrait_assets` override in the dialogue.speaker filter, lab ops `face_off` and `face_<walk|idle>_<south|north|east|west>`, status fields `own` and `cur`.
- Format for the artist: docs/ext-poc/FIGUREN-FORMAT.md.

## Results
| Step | Result | Measured by | Photos (docs/ext-poc) |
|---|---|---|---|
| S1 figure with own look at a and b | GEHT | status own=true, cur walk_east on both, err []; photo with orange hat/teal robe next to the other player, Errors=0 | sprite-s1-a.png, sprite-s1-b.png |
| S2 walking, several directions | GEHT | the figure paces along its path (fx 1476..1576 read back), ops face_walk_* and face_idle_* in 4 directions on a and b, west = mirror; walk frames differ in the 6-frame strip | sprite-s2-walk.png, sprite-s2-idle.png, sprite-s2-walkcycle.png |
| S3 conversation with portrait and name | GEHT | name "Wanderer", own portrait, 3 answers; click on an answer gives the reply with the same portrait; on a and b | sprite-s3-a.png, sprite-s3-a-reply.png, sprite-s3-b.png |
| S4 new day, load | GEHT | nextday.sh (both passed out, day 26 to 27), then both games restarted with Continue: own=true, cur walk_east, err [], portrait again in a conversation | sprite-s4-newday-a/b.png, sprite-s4-load-a/b.png |

Errors=0 in every final photo (overlay of the debug agent). err.sh on both games after the last start: errs=0, crash-images 0. error_log.json in a and b is older than this round (from the first, aborted attempt).

## Limits and findings
- One portrait file serves all expressions (happy, think ...): the override returns the same sprite. More expressions are not built.
- The placeholder portrait is a block face that fills the frame, too large next to vanilla portraits; the artist should draw head and shoulders smaller (FIGUREN-FORMAT.md section 3).
- Answers in a prompt are chosen by mouse click (lab.sh click a 1360 y with full 1920x1080 coordinates); the key e only advances plain lines. Down/e did not select.
- `goto town` starts the vanilla scene adeline_quest_board on both games and holds them at pause=5 (known, see 2026-12-08-lab2-ext-full.md). Run `mp_lab_extf skip` on both BEFORE goto town.
- Never call mp_lab_scene without arguments: harmless runtime error in HashSet.gml:26, but it counts as an error (Errors=1 in the first photo of this run, discarded with the old session).
- Not checked: Windows, other seasons (a portrait in PortraitsMisc should work in all four, only Spring was run), several expressions, a figure walking by a daily schedule, shadows under the figure, a third player.

## Process notes
- Own helper scripts in a private lab folder, not the shared scratchpad. Lab saves and mistria-mods backed up before the first launch, compared and restored after the run (diff empty).
- Incident (outside the task): early in the work the MOMI CLI was started with `--help` without the lab HOME override and performed an install against the real game folder. It reinstalled the mods already there (no new files), but the real assets.zip changed its timestamp. Rule since: MOMI only through tools/deploy.sh with the lab HOME set.
