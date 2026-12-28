[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Changelog

What changed in each version, from the player's view. Newest first. Only the newest beta is offered for download, see [Beta](Beta.md).

"Tested" always means our lab: two games on one Linux PC, mostly played by test scripts. Which betas ran on real PCs is on the [Beta](Beta.md#how-well-is-it-tested) page.

| Version | Date (2026) | In short |
|---|---|---|
| [1.0.0-beta17](#100-beta17) | 28 December | Animal sales, building sites and rewards count once |
| [1.0.0-beta16](#100-beta16) | 28 December | Mine ladders wait for both, own heart scenes, fewer crashes |
| [1.0.0-beta15.1](#100-beta151) | 27 December | Hotfix: crash in the mine elevator |
| [1.0.0-beta15](#100-beta15) | 25 December | No crash while crafting, mine elevator for both |
| [1.0.0-beta14](#100-beta14) | 24 December | Late rewards, fewer lost items, a switch for updates |
| [1.0.0-beta13](#100-beta13) | 24 December | Lost connections no longer cost buildings, goods or crops |
| [1.0.0-beta12](#100-beta12) | 23 December | Weddings on both screens, nothing doubled over the night |
| [1.0.0-beta11](#100-beta11) | 22 December | Heart scenes, cooking class together, everything in English |
| [1.0.0-beta10](#100-beta10) | 22 December | One yield from wild patches |
| [1.0.0-beta9](#100-beta9) | 21 December | Bombs and tools on the same rock |
| [1.0.0-beta8](#100-beta8) | 21 December | Scenes speak to both of you, emotes |
| [1.0.0-beta7](#100-beta7) | 20 December | No more short freezes after using chests |
| [1.0.0-beta6](#100-beta6) | 16 December | Children grow up |
| [1.0.0-beta5](#100-beta5) | 16 December | Works with game 1.0.9 |
| [1.0.0-beta4](#100-beta4) | 15 December | Your character lives in the host's save |
| [1.0.0-beta3 and 3.1](#100-beta3-and-beta31) | 15 December | Festivals for two, second house, more mines |
| [1.0.0-beta2.1 to 2.8](#100-beta21-to-beta28) | 14 December | Eight small updates: less lag |
| [1.0.0-beta2](#100-beta2) | 13 December | Lobby, farm rules, marriage, mines, updates itself |
| [1.0.0-beta1 and 1.1](#100-beta1-and-beta11) | 12 December | First beta, runs inside the game |
| [5.5](#version-55-history) | before that | The old version, history only |

## 1.0.0-beta17

*28 December 2026. Animal sales, building sites and rewards count once.*

**Farm and animals**
- **Selling an animal counts once for the farm.** If you both sold the same animal at the same moment, the money came twice. A sold animal also no longer comes back after a lost connection or a fresh copy of the farm.
- **Building sites have one result:** if you both confirm *Build* or *Remove* at the same site at once, the host's choice counts, and wood, stone and the blueprint come back only once.
- If the host loads the farm again without saving, an animal the joining player sells right afterwards is no longer lost without its gold.

**Rewards**
- **Missed stamina potions arrive:** a joining player whose character never had one gets the potions of the town ranks the farm already reached, once.
- **Spring festival crown for both:** each player gets one, also when the other crown lies in a chest or on the ground.

**Saves and villagers**
- ***Continue* stays in the co-op lobby** after the host has loaded the shared farm alone once.
- If the host's game crashes right after a stable was chosen for an animal, the emergency save is now written.
- A villager could lose the way and stand still for the joining player. One more cause is fixed.

**Tested:** Two linked games ran for two hours under test scripts: 8 day changes, no differences between the two farms, no crashes. In more lab rounds we played most of the fixes one by one, with cut connections and farm copies. A few were checked by automatic tests only. Not on real PCs.

## 1.0.0-beta16

*28 December 2026. Mine ladders wait for both, heart scenes for one, fewer crashes and hangs.*

**Mines and seals**
- **Ladders down wait for both of you.** When you are both on the same floor, you go down only once you have both used a ladder. Until then you see "Waiting for … to use the ladder too." The host can switch this off with the new farm rule [Mine ladders wait for both players](Settings.md#farm-rules). The elevator works as before.
- ***Go there* also leads to the seal rooms** when your partner waits there for a scene, from the farm and from a mine floor.
- **Hang fixed:** if one of you died in the mines while the other changed floors, the game of the player who died could hang.

**Villagers and scenes**
- **Heart scenes belong to one player.** You see your own, once, when your own hearts are high enough. Your partner no longer watches and can keep playing. On farms with shared hearts nothing changes.
- **Hang fixed:** if you were both married to villagers and both couples lived in the farmhouse, the sleep scene could never end.
- Harvest festival: if you both ask a villager to dance at the same moment, each of you dances with the right partner.
- After you watched a scene alone, the place it changes (a bridge, for example) changes for your partner at once.

**Farm, animals and buildings**
- **The stable bell counts for both of you,** wherever the other one is. So does an animal you carry in or out.
- **When a menu stops the clock, villagers and animals stand still on both screens.** The player without a menu can still walk, and monsters still move for that player.
- **Crash fixed:** if your partner sold an animal or removed a building while you had a window open for it, your game could close at the next click. Now the window closes first, in most cases with a short note.
- If you both remove the same finished building at the same moment, the blueprint, the material and the contents of its chests come once.
- The carpenter no longer sells a second blueprint for the second house while one of you carries one.
- Grass and crops an animal eats just as a player leaves the farm are gone for both, also when that player goes straight into the mines or a seal room.

**Items, money and rewards**
- Items that only the joining player can see on the farm survive the night from Sunday to Monday.
- A stack you throw at the moment a farm copy arrives is no longer lost.
- A wish on a machine pays once, also after a farm copy or a lost connection, and a filled wish goes away at once.
- Town rank: the gold purse pays once per farm. Clothes and the stamina potion go to both of you.
- If you both donate the same new item to the museum at the same moment, one of the two comes back.
- If the shared gold was too short for two purchases, a message tells the joining player.
- Recipe letters for shipped goods reach both of you.

**Joining and windows**
- If the very first session on a farm ended before the first save, the host could keep only half of the joining player's character. Now it is kept only when it is complete.
- Windows that open by themselves, like *Go there* or *Update ready*, ignore E, Esc and clicks for the first half second. Pressing E at that moment no longer picks an answer.
- A farm no longer waits at the title because the joining player still has the rules list open.
- A long invite code or host address stays inside its row in *Settings > Co-op*.
- Diagnostic reports are saved again if the report folder is behind a link (Linux).

**Tested:** Two linked games ran for two hours under test scripts: 8 day changes, no differences between the two farms, no crashes. In more lab rounds we played the new rules and most of the fixes one by one, with cut connections, farm copies and swapped roles. A few were checked by automatic tests only. Not on real PCs.

## 1.0.0-beta15.1

*27 December 2026. A hotfix for a crash in the mine elevator.*

- **Crash fixed:** if the joining player took the mine elevator from the entrance while the host stood on a floor without an elevator, the joining player's game closed with "property access on object without an instance". Now the ride ends next to the ladder on the host's floor.
- Crash reports from your partner are saved again if the host keeps the report folder behind a link (Linux).

**Tested:** automated tests and a code review only. The hotfix has not been played yet.

## 1.0.0-beta15

*25 December 2026. No more crash while crafting, better mines.*

- **Crash fixed:** if one of you crafted something that takes time while the other was in a scene with a villager, that game could close and the day was lost. Now the clock waits for the end of the scene.
- **Mine elevator:** when the joining player picks a floor, both of you go there.
- **Mine fights:** a mimic or a dead monster no longer stays standing for one of you, so a fight room opens its ladder again. An electric monster shocks your partner too. Kill quests keep the same count after a farm copy.
- **Building while disconnected:** if you both build on the same spot, the joining player gets the blueprint, the material and what was stored inside back.
- **Crafting from a chest while the host holds an item from it:** if the craft is undone, the joining player gets all ingredients back.
- After a restart of the host's game, items from the lost and found and fish trap bait are no longer lost or doubled.
- A divorce counts at the first try. Before, it could have no effect once.
- A stack thrown into a chest shows for your partner at once, not up to 10 seconds later.
- On Windows, an update that was interrupted is finished later (automatic tests only).

**Tested:** two hours with two linked games in our lab, 8 day changes, no differences between the two farms, no crashes. The fixes were played one by one in two more rounds. Not on real PCs.

## 1.0.0-beta14

*24 December 2026. Late rewards and fewer lost items.*

- **Late rewards:** if your partner turns in a quest while you are not connected, you get your reward the next time you join, exactly once.
- **A switch for automatic updates** in *Settings > Co-op*.
- **Crash fixed:** if the joining player took an animal toy while one of the host's animals played on it, the host's game could close. Now the animal gets off first.
- A stack you throw at a chest or on the ground without a connection stays yours. A chest your partner has open no longer takes thrown items either.
- With a full bag, a farm copy no longer costs you items, for example fish trap bait or an item you gave to a machine.
- In rare cases a stack on the ground got lost between the two games. This is fixed.
- The host's child keeps working when the joining player takes the crop it is walking to.

**Tested:** two hours with two linked games in our lab, 8 day changes, no differences between the two farms, no crashes. Rewards were checked with cut connections, full bags, nights and restarts. Not on real PCs.

## 1.0.0-beta13

*24 December 2026. Mostly about lost connections.*

**Items, crops and buildings**
- Items on the ground no longer vanish when the joining player reconnects while standing on them.
- Farm buildings stay when both players finish one in the same moment, or while the connection is down.
- After finishing a building without a connection, the joining player's game keeps sending its changes. Before, it went silent until a restart.
- A crop both of you pick while the connection is down gives one yield. If the host already planted something new there, it stays.
- If both craft from the same stack while the connection is down, only one result stays.
- Long outages no longer lose changes: more than 1,000 changes made without a connection now arrive.
- A chest that differs between the two farms is repaired the same day.

**Shipping bin**
- Goods in the shared bin are paid once, also after a night without a connection.
- Goods the joining player adds after the host went to sleep are sold the same night.

**Scenes and family**
- The seal crystal reaches the joining player also after a crash in the scene, or with a full bag. Crystals lost in beta12 do not come back.
- A click next to the naming window after a birth no longer locks both players.
- Nobody slips alone into the next day after a wedding, and the clock stands still while the wedding photo is open.

**On screen**
- Your partner's name plate sits lower and no longer hides the "+gold" text.

**Tested:** two linked games ran for two hours under test scripts, 8 day changes, no differences between the farms, no crashes. In a second round we cut the connection on purpose: 37 of 37 crops picked by both gave one yield. 96 of 374 quests were played in full by two players; for all but one of the rest, one quest of the same kind was played.

**Known problems** (more, and what you can do: [Known issues](Known-Issues.md))
- The host's child can stop moving if the joining player picks its crop.
- Different buildings on the same spot while disconnected: only the host's stays.
- If the connection drops during the night and the joining player wakes up alone, a stack thrown into a chest is lost.
- Dig sites, rocks and barrels cleared by both while disconnected can give items twice.
- If the host holds an item from a chest while the joining player crafts from it, the crafted item disappears.
- A player who is not connected at a quest turn-in or seal break gets no reward item later.
- In one story scene the second figure stands right behind the other player; in three more the place was only worked out, not watched.
- After three wrong join codes, restart the game.
- Emotes have no controller button.
- Not tried on real PCs: the new fixes, Windows as the host, the update on Windows.

## 1.0.0-beta12

*23 December 2026.*

**Weddings and family**
- Weddings between the two players play on both screens again. Both are married afterwards, and each gets one photo.
- After a wedding with a villager the game no longer hangs. The other player can play on while the first sleeps.
- If you load the wedding morning, the joining player can move again and keeps the photo.
- When the joining player's child is born, that morning is saved with the night. The dream of a child comes at night, not by day.
- If a romance is given up, an unborn child that went with it is dropped (automatic tests only).
- Wedding photo, dream gift and your partner's daily gift are no longer lost if you quit without saving and load again.

**Scenes and rewards**
- Friendship heart scenes your partner watched are not lost: yours comes later. This also covers private 8-heart scenes.
- A scene that both start at the same moment belongs to the host. The joining player gets the same scene another day.
- Scene rewards (seal crystals, the big egg, board quests) arrive once for each player, also with a full bag.
- Your partner stands or sits in a better place in many scenes.
- Choice hints appear once per question.

**Items and money**
- Nothing is doubled over the night any more: the item next to the bed, the shared shipping bin and the wedding photo count once.
- The magic key seed no longer comes twice after loading.
- A payment that is taken back returns only what the purse paid. Gold and renown the joining player earned are kept.
- An item you hold on the cursor while a chest is open no longer makes the game think the two farms differ.

**Title screen**
- "Your partner joined." no longer shows when the host is alone.

**Tested:** two hours with two players, 8 day changes, no differences, no crashes. 83 of 374 quests played in full by two players.

**Known problems then:** the joining player's building could be lost when both finished one at the same moment, shipped goods could be paid twice after a lost connection, and a click next to the naming window after a birth locked both players. All three are fixed in beta13.

## 1.0.0-beta11

*22 December 2026.*

- Private heart scenes no longer overlap when both of you are in the room: one plays, the other waits and then gets their own.
- The game no longer crashes when you take "Go there" while a scene is waiting.
- The joining player no longer crashes in Elsie's dating tutorial. The dating and engagement tutorials play only for the player whose romance it is.
- Jo's cooking class is played together.
- Digging up the same spot at the same moment gives one find, not two.
- Changes in an open chest reach your partner right away, not only when you close it.
- The short stop when the joining player's chests are saved happens behind a dark screen or an open menu.
- The download is in English: the Windows installer is `Install-Beta.bat` (before: `Beta-Einschalten.bat`), the read-me is `README.txt` (before: `LIESMICH.txt`).

**Known problems then:** a friendship heart scene you watched with your partner did not start again for you, and in about 15 scenes the second figure stood in an odd place. Both were worked on in beta12.

## 1.0.0-beta10

*22 December 2026.*

- Harvesting the same wild patch together gives one yield, not two.
- A quest scene starts for both of you when your partner already waits there.
- The zip no longer contains the old 5.5 package, so there is no switch back to 5.5 any more.

## 1.0.0-beta9

*21 December 2026.*

- A bomb and a tool hitting the same rock give one drop, and you keep your other finds.
- Your speech bubble stays in view when a scene camera pans away.

## 1.0.0-beta8

*21 December 2026.*

**Scenes**
- Story scenes talk to both players: shared lines name both, also in talks when your partner stands near. Romance, dates, marriage and children stay personal.
- Your partner takes part in shared scenes: stands next to you, faces the speaker and joins the gestures.
- Friendship heart scenes can be watched together.
- Items from shared scenes go to both players, once each.

**New**
- Emotes: press B, pick a bubble, and both players see it.

**Fixed**
- One egg hatches one chick. Before, a night could hatch two.
- Breaking the same rock, barrel or crate at the same time gives one drop, also in the mines.
- Crashes for the joining player in the mines: rock stacks, the arena, and monsters taken over from the host.
- The first join waits for the host's world instead of giving up after 20 seconds.
- An offering by your partner completes and breaks a seal, and offering at the same time cannot overfill it.
- Rejoining on the same day after being knocked out: you wake up with 75 % health, not 0.

**For creators:** the source code of the parts written in C was published.

## 1.0.0-beta7

*20 December 2026.*

- The joining player no longer freezes for half a second after using chests: the save waits for a safe moment.
- The backup of the joining player's save could fail, and the character then counted as new. Fixed.
- Married players get a cradle for their baby.
- Story scenes in the mines wait for both players and show a lasting "Waiting for ..." hint.
- Long freezes are always written to the log, so we can find their cause.

## 1.0.0-beta6

*16 December 2026. This beta was also played on two real PCs, a Linux host with a Windows player.*

**New**
- Children grow up, help on the farm and can change clothes (farm rule, on by default).
- You see and hear more of what your partner does: doors, trees, item flights, running, mount, mine effects.
- Conversation lines you already heard stay with your character.
- Own wardrobe pictures work again on game 1.0.9 (little tested).

**Fixed**
- Joining while the host is on the end-of-day screen waits quietly and then works.
- The seal scene never started, and the beach scene could crash the host.
- Villagers wore the wrong clothes after joining.
- A ripe crop picked by both, or a machine asked by both, gives its item once.
- A full save list now gives a clear message instead of a failed start.

## 1.0.0-beta5

*16 December 2026.*

- Works with game 1.0.9, with our own build of the mod installer (see [Beta](Beta.md#fields-of-mistria-109)).
- New farm rule: time passes for both while cooking and crafting. On by default.
- You hear your partner's hoe and shovel.
- Your character keeps its facts and scenes on a new PC.
- A clear note if the two game versions differ.
- A note if a write-protected file blocks the update.
- A chest left open over a day change no longer stops the game.
- Own pictures did not work on game 1.0.9 yet (back in beta6).

## 1.0.0-beta4

*15 December 2026.*

- Your character stays yours: it is kept in the host's save under your Steam account.
- Both players see the same fish swim.
- A held kiss is seen by both.
- Sort chest: you choose which kinds of items a chest icon collects. Wood is a kind of its own.
- The joining player can move out of the second house into the farmhouse, and back.
- No bed rest while your partner's pause holds the clock.
- "Update ready" no longer shows for the version you already have.

## 1.0.0-beta3 and beta3.1

*15 December 2026. Beta3.1 followed minutes later with a small Linux setup fix.*

**New**
- Festivals for two: the spring and harvest contests and the animal show, against each other or as a team.
- A second house on the farm, sold by the carpenter.
- Your own wedding uses the game's wedding scene, and the photo shows both of you side by side.
- Mines, second part: shared arena, treasure and ritual floors, shots and knockback.
- Your own pictures can be sent from the host to your partner.
- You see your partner open and close a chest, and your partner's figure casts a shadow.
- The place list on the map is a dropdown.

**Joining and updates**
- Steam invitations also work right at the start of the game.
- The game looks for updates every 15 minutes and shows one "Update ready" window.
- Repairs send only what changed.
- Clearer lobby texts. If the versions differ, the message says what differs.

## 1.0.0-beta2.1 to beta2.8

*14 December 2026. Eight small updates in one day.*

- **2.8:** on Linux, updates install again when Steam starts the game.
- **2.7:** items no longer bounce back out of chests. Chests on tables update for both. Repairs send one patch of the farm, not all of it.
- **2.6:** small fixes send only what differs. The full farm is only sent at joining and in the morning. New option *Black screen while the farm syncs*, off by default.
- **2.5:** petting a pet plays its animation for both. Kisses make a sound. A carried animal stays still in your arms.
- **2.4:** the farm no longer syncs every minute. Chests stay open for the joining player.
- **2.3:** eggs, milk and wool the joining player picks up stay in the bag. Items fly to the joining player again.
- **2.2:** smoother play, mostly on the joining player's PC. A farm copy loads behind a black screen and no longer holds back your moves over Steam.
- **2.1:** no more endless farm copies, so less lag for the joining player. Dropped items stay on the ground. Chests no longer lock again and again. Your partner's pet keeps its colour.

## 1.0.0-beta2

*13 December 2026. The first beta that updates itself.*

- **Updates:** the game loads new betas by itself. A failed update rolls back.
- **Lobby** on the title screen with *I'm ready*, farm rules and Steam invitations. New hosts let people in by invitation only. The host can remove a guest.
- **Farm rules** for the host, saved per farm: pause, waiting in scenes, trip offer, rest in bed, hearts own or shared, cuddling in bed.
- **Romance** per player: dates, engagement and marriage with villagers. The two players can marry each other, end an engagement and divorce. Children for both kinds of marriage.
- **Mines together:** same floor, down the ladder together, shared rocks and monsters, loot per player.
- **Bugs and fish** are the same in the same room.
- **The world follows the host:** shops, inn, gossip, story props, the renown reward, and the lost and found.
- **Your partner's figure** shows tools, spells, mount and effects. Scenes have a spot for the second player.
- **Safer sharing:** chests, sort chest, farm animals, fish trap and picking up items follow one rule, so a lost connection costs less.

## 1.0.0-beta1 and beta1.1

*12 December 2026. The first beta of 1.0.*

- The co-op part runs inside the game. No helper program any more.
- Join by Steam or with a code, or by address on the same network.
- New compared to 5.5.15: chat with T, a place list on the map, *Play alone* at a waiting scene, and an emergency save when the game hits an error.
- Everything else from 5.5.15.
- Beta1.1 (the same evening) added a log window next to the game. It is only for reading.

## Version 5.5 (history)

5.5 is outdated, no longer offered for download, and does not work on game 1.0.9. It used a separate helper program next to the game. The list stays as history. In these entries "partner" means the joining player.

### 5.5.15

- Chests stay closed for the joining player until the farm has arrived, so nothing is lost or doubled.
- Villagers no longer slide through walls when they catch up.
- Every failed join attempt after entering a code now counts.
- The feeder in the barn is shared correctly between both players.

### 5.5.14

- The sort chest no longer doubles items when the host is in the mines, asleep, or the connection drops mid-sort.
- Sorting while the host sleeps waits, with a short note.

### 5.5.13

- The feed trough holds the same food for both players, and is busy for one while the other has it open.
- Picking up an animal counts for both screens; it stays where it is set down.
- Villagers no longer jump or vanish on the partner's screen, also indoors.

### 5.5.12

- **Sort chest:** open a chest, *Chest tools* → *Make sort chest*. When you close it, its items go to the chests that already hold them or whose icon matches.
- **Share recipes and cosmetics:** new host switch, on by default. Recipes, clothes, animal and pet cosmetics, fur and songs are unlocked for both.
- **An open chest is busy for the other player.** The chest or shipping box your partner has open does not open; items no longer vanish when you both fill the same chest.
- **You wake up together**, and the morning waits for both of you with no time limit while you are connected.
- **Cooking time passes for both.**
- **"… is cooking"** shows above your partner instead of "in a cutscene" (also for smithing, woodworking and crafting).
- **Resting in bed** while you wait slowly refills energy and health.
- Lamps, fires and other switches match on both screens.
- Thrown items reach your partner sooner, and two players picking up the same item no longer both get it.
- Villagers move more smoothly for the partner and no longer stand at doors.
- **What's new** waits for OK and shows every update you skipped, oldest first.
- Fixed: the relay could crash when Steam closed while your partner was connected.

### 5.5.11

- **Invite a Steam friend from the title screen** while you wait in the Co-op menu.
- **The partner's guest copy of the shared farm opens only together with its host.** Loading it alone by mistake is no longer possible.
- Older guest copies are matched to the host's farm by name, so your character is kept.
- A leftover copy from an old session no longer turns a solo game into a guest game.
- The pause hint shows on both screens, whoever opened the menu.

### 5.5.10

- **Pause stops time for both players, but both can still walk.**
- Waiting on the title screen for your partner keeps Steam connected.

### 5.5.9

- Extension Kit Studio: the kit's editor in your browser.
- Hover over a villager to see their name.
- *Send diagnostic reports* and *Show "What's new" after updates* are now in *Settings → Co-op*.
- Fixed: the partner's game crashed after the host removed a barn the partner was standing in.
- Steam invitations: *Join* needs a deliberate click.
- Pets no longer stand inside each other; a pet's day plan is fixed after the clock is reset by the world copy.
- Download package, readme and Setup messages in English.

### 5.5.8

- **You each earn your own hearts** with the villagers. Dating and marriage stay shared.
- **Update progress shows in game** and on the title screen. "Update ready" asks you to close the game.
- Animals stay where the partner sets them down.
- Animals on toys look the same for both.
- Fish trap: the partner's catch now lands at the partner's feet, and the host can be anywhere.
- Fixed: the partner's own menu could be unpaused by the host's pause ending.
- **Version lock:** different mod versions no longer play together.
- Windows: updates can now come from this project's GitHub releases.

### 5.5.7

- **Farm animals outside walk the same on both screens.**
- The bell brings them in for both of you.

### 5.5.6

- **You wake up together**, even if one player skips the day summary.
- Hear your partner's tools.
- **Museum sets reward both players.**
- Only the host's pause pauses both games.
- The map shows names when you hover over icons.
- **See, pet and feed your partner's pet.**
- Smoother villager movement, also inside buildings.
- In scenes, a blocked spot hides the partner instead of teleporting them.
- Missed reward scenes can be watched later; learning quests count per player.
- New host setting: *Allow chests anywhere*. Partners see "Set by the host" under host-only settings.
- The partner's day summary shows the host's shipping.
- Animal boarding works for both.
- Shared beach fish trap.

### 5.5.5

- The title screen fits wide monitors (21:9, 32:9).
- The extension package now comes with every install and update.
- A letter's purse pays once.
- Crafting from a shared chest at the same time no longer duplicates items.
- Steam stays connected on the title screen.
- New: a "What's new" window after each update.

### 5.5.4

- Hotfix: Steam joining and invitations work on the title screen again (before, the helper let go of Steam too early).

### 5.5.3

- The mod version shows on the title screen.
- If both buy the last animal spot in a barn at once, the host's animal stays and the partner gets the money back.
- Petting and feeding the same animal at once counts correctly, and hearts are not counted twice.
- Passing out no longer costs the shared morning.
- The partner's last shrine offering moves the quest on.
- Skipping a scene at the same time no longer crashes the partner.
- Only the host picks the wedding day, so there is one wedding, not two.
- Taking the same chest stack at the same time no longer duplicates it.
- The partner follows when the host loads an older save.
- Safer updater and Setup.
- First version of the Extension Kit runtime (tables instead of a fixed example).

### 5.5.2

- An example extension behind the switch *Extension (test)*, off by default.

### 5.5.1

- **Own title screen** and splash, can be switched off (*Custom title screen*).
- Fixes for crafting stations next to the partner, buildings and the partner's rain spell.
- Fixed autostart of the helper after moving from an older version.

### 5.5.0

- First version under the name **Mistria Together**. Settings and data from the earlier version are carried over automatically.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
