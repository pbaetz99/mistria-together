# Lab 2: figure + story extension PoC (spike/ext-full-a, base int/5.2-beta4.8 3af93d7)

Setup: Town, two games (a host "Mia", b join "Ari"), placeholder Wanderer figure, 3 placeholder quests, letter, scene, dialogue, gifts.
Everything measured through the status op (mp_lab_extf), screenshots of both games (docs/ext-poc/lab2-<mechanic>-<a|b>.png) and the game log.

| Mechanic | Solo | Co-op | Evidence |
|---|---|---|---|
| Own figure object in Town (mod object, not an NPC) | GEHT | GEHT: same spot on a and b (fx 1544/1548, clock drift only) | pos, move1 |
| Own sprite (PNG + animation meta) | GEHT NICHT | GEHT NICHT | MOMI does not install the PNG: app.rs:350 "entry assets/animations/Placeholder/mt_wanderer.png not found in archive", string_to_asset("spr_mt_wanderer") throws. Fallback: vanilla priestess sprite. Files kept in placeholder-sprite/ |
| Own name in the dialogue box | GEHT (dialogue.speaker filter + local_wrap) | GEHT | talk2 |
| Dialogue with 3 answer choices, own reply | GEHT | choice + hearts reach b (T2R facts) | talk2, talk5, talkreply |
| Affection (hearts) | GEHT (+1 per talk) | GEHT: hearts=1 on a and b | status |
| Gift (Throw key interaction, taste table, once a day) | GEHT via lab op (key registered, not pressed) | GEHT: reaction line, hearts, gift_day | gift |
| Movement | GEHT (clock triangle wave) | GEHT: equal on a and b | move1, move2 |
| Letter in the inbox starts quest | GEHT | GEHT: Q1 started on both | letter, q1start |
| Quest texts | GEHT only with local_wrap (plain strings show MISSING) | GEHT | q1start |
| Q1 talk completes | GEHT | GEHT: q1d true on both | q1prog, q1done |
| Own scene, Wanderer as actor, waits for both (4.8 gate) | GEHT | GEHT: log "[scene] start mt_full_scene both", same line on both, scene_seen on both. "Waiting for" overlay not photographed (both ready at once) | scene1..3 |
| Q2 collect 3 wood, turn in | GEHT | GEHT: q2d, Q3 active on both | q2start, q2talk, q2done |
| Q3 gift + reward + fact mt_full_done | GEHT | GEHT: q3d true, done=1 on both, gold equal | gift, q3done |
| Daffodil loved gift, done_talk line, hearts bar UI | NICHT VERSUCHT | NICHT VERSUCHT | gift limited to once a day |
| New map / own location | NICHT VERSUCHT (other lab spikes) | | |

## Hard limits and findings
- Custom sprite: see above (app.rs:350).
- fiddle merges the mod file twice for quests: each `[[stages]]` array arrives doubled (1 stage -> 2 tasks), so a one-stage quest never completes. Fix in MpExtFull.gml mp_extf_wrap_quests: cut tasks back to 1. Rewards were not doubled.
- UI text keys: literal text needs local_wrap(text), otherwise MISSING.
- Quest completion needs progress() then handle_progress_output(); both in mp_extf_progress.

## Crash rules
- Never call ActiveQuest.progress() without handle_progress_output() (stage runs past the task list, obj_ari.gml:1246 "tried index get"): docs/ext-poc/crash-a-raw-quest-progress.json.
- Vanilla scene adeline_quest_board in co-op crashed b once (ConversationDriver.gml:94, "fainted" conversation already going): docs/ext-poc/crash-b-vanilla-quest-board-scene.json; the lab skips it with op "skip". Not caused by this mod, not investigated.

## Process notes
- The shared scratchpad m.sh was overwritten by another agent (lab 8); for a while my mmapi calls went to lab 8 (unknown fn names, mp_lab_probe read, "mmapi agent on" only via lab.sh with lab 2 env). Own scripts now in a private folder. Lab 8 may show "not callable" entries.
- Saves of lab 2 restored from backup-extfull and compared: identical. Run copies kept as *.post-extfull-run.
