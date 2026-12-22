[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · **Features** · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Features

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta10), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

This page lists what Mistria Together does, area by area. Each feature says **who decides** and lists **known limits**.

**Who decides**
- **Host**: the host's game is in charge. The partner's game follows. This is how nothing is counted twice.
- **Each player**: every player has their own, like in solo play.
- **Local**: only affects your own screen.

**Status**
- **Stable**: in a released version and tested with two games.
- **New in 5.5.x**: added in that version and tested with two games, unless the limits say otherwise.
- **Experimental**: released, but not yet fully tested with two players. Tell us how it goes.
- **New in 5.5.12**: in the newest release.

The 5.5 line is no longer available; the current version is the [1.0 beta](Beta.md).

---

## Connection

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Steam invitations | The host picks a Steam friend from a list. The partner gets a "Join …'s farm?" window in the game. | Partner clicks *Join* | Stable |
| Deliberate Join click | *Join* has no key and unlocks after about one second of window focus, so nobody joins by accident. | Partner | New in 5.5.9 |
| Address and invite code | Join by address (LAN or VPN) plus invite code, without Steam. | Host sets the code | Stable |
| Strong invite codes | *New invite code* makes a code like `k7m2-q9xr-t4vw`. A short or simple code gets a tip. Without a code the farm does not open. | Host | Stable |
| Invite code is never sent | Both sides prove they know the code without sending it. Repeated wrong guesses are slowed down and locked out for a while. | Automatic | Stable |
| Invite from the title screen | While you wait in the Co-op menu on the title screen, *Invite a Steam friend* works there too. | Host | New in 5.5.11 |
| Waiting keeps Steam connected | Waiting for your partner on the title screen no longer drops the Steam connection. | Automatic | New in 5.5.10 |
| Guest copy only with the host | The partner's copy of the shared farm opens only while joining its host, and only after the host's world has arrived. Older guest copies are matched to the host's farm by name, so your character is kept. | Automatic | New in 5.5.11 |
| Reconnect | After a short drop the game waits for the partner and catches up with the host's farm when they return. | Automatic | Stable |
| Two players only | A third player is turned away. | Automatic | Stable |

**Limits:** Joining over the internet without Steam needs a VPN. Keep the co-op port closed to the internet.

## World sync

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| World copy on join | The partner receives the host's whole world when joining and after each night. | Host | Stable |
| Live changes | Changes travel both ways while you play: tilled and watered soil, crops, harvests, bushes, trees, rocks, placed objects, furniture, buildings, items on the ground. | Host | Stable |
| Shared money | One shared purse. | Host | Stable |
| Shared quests | Quests are shared. When one player turns in a quest, the other gets the same rewards ("… finished a quest. You get the rewards too!"). Messages tell you when the partner takes on or moves a quest along. | Host | Stable |
| Same turn-in at once | If both turn in the same quest step at the same moment, the host's turn-in counts and the partner gets items and gold back. | Host | Stable |
| Personal learning quests | The cooking class and the crafting tutorial count for each player separately. Festival quests stay with the player who did them. | Each player | New in 5.5.6 |
| House and farm | Upgrades, the upper floor, a new house look and farm expansion reach both, with a message. | Host | Stable |
| Gifts between players | Give your partner an item ("… gave you a gift!"). Recipe scrolls can be shared. | Each player | Stable |
| Lamps and fires | Lamps, fireplaces and other things you can switch on or off match on both screens. | Host | New in 5.5.12 |
| Throwing and picking up | Thrown items reach your partner sooner. If both reach for the same item, only one gets it. | Host | New in 5.5.12 |
| Weather | Comes with the world copy. | Host | Stable |

**Limits:** Some things only arrive with the nightly world copy, not live: overnight growth, new grass and forageables, dig sites, eggs and milk appearing, the incubator. The Saturday market comes with the new day. Wishing well, world fountains, the chicken statue and lost-and-found stay per player on purpose.

## Farm

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Fields and crops | Planting, watering and harvesting are the same on both screens. | Host | Stable |
| Buildings | Building and removing barns and coops reaches both. | Host | Stable |
| Removing a barn while someone is inside | The player inside is moved to the farm first. Before this fix the partner's game could crash. | Host | New in 5.5.9 |
| Crafting stations | Station progress is shared. | Host | Stable |

**Limits:** The game does not let you remove a barn that still has animals in it.

## Animals and pets

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Buying, selling, births, moving | Farm animals are bought, sold, born and moved for both. If both buy the last spot in a barn at once, the host's animal stays and the partner gets the money back. | Host | Stable |
| Care | Names, looks, happiness, petting, feeding, hearts and the feeding trough are shared. Petting and feeding the same animal at once counts once. | Host | Stable |
| Barn door and bell | Letting animals out and in works for both. | Host | Stable |
| Animals outside walk the same | Animals outside on the farm follow the host's game, frame by frame, on both screens. | Host | New in 5.5.7 |
| Pick up and set down | When the partner sets an animal down, it stays there for both. | Host | New in 5.5.8 |
| Animals on toys | Animals playing on toys (like the seesaw) look the same for both. | Host | New in 5.5.8 |
| See your partner's pet | Your partner's cat or dog is visible in your game. | Owner | New in 5.5.6 |
| Pet your partner's pet | Petting is passed on to the owner's game. | Owner | New in 5.5.6 |
| Feed your partner's pet | Your treat is held back until the owner's game says yes. If the pet can't eat it, you get it back. | Owner | New in 5.5.6 |
| Pets side by side | Two pets no longer stand inside each other. A pet's day plan is fixed after the world copy changes the clock. | Owner | New in 5.5.9 |
| Animal boarding | Boarding changes reach both. | Host | New in 5.5.6 |

**Limits:** Wild animals in the village (birds, village cats) are decoration and move on their own on each screen. Your partner's mount is not shown.

## Villagers

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Same villagers | Villagers walk the same routes and stand in the same places for both players, also inside buildings. Movement is smooth. | Host | Stable (smoother since 5.5.6) |
| Switch | *Sync villagers* can be switched off by the host. | Host | Stable |
| Smoother for the partner | Villagers no longer stutter on the partner's screen or stand at doors before disappearing. | Host | New in 5.5.12 |
| Villager names | Hover the mouse over a villager to see their name above their head. | Local | New in 5.5.9 |

**Limits:** Names on hover do not show with a gamepad, during menus, dialogues or scenes. Tested in solo play so far. In some cases a villager can still jump on the partner's screen; this is being worked on (see [Roadmap](Roadmap.md)).

## Scenes and quests

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Scenes together | Story scenes wait until both players are there ("Waiting for … to arrive..."). | Host | Stable |
| Go there | The free player is offered to go to the waiting partner. | Each player | Stable |
| No blocked spots | If the partner's spot in a scene is blocked, the partner is hidden instead of teleported. | Host | New in 5.5.6 |
| Missed reward scenes | A reward scene a player missed plays later for them. Shared rewards are not paid twice. | Each player | New in 5.5.6 |
| Own scenes | Weddings and births play for one player; the other waits. | Each player | Stable |
| Skipping scenes | Skipping at the same time no longer crashes the partner. | Host | Stable |

**Limits:** Not every one of the game's many scenes has been played through in co-op yet. Festivals are not specially adapted for two players yet (planned, see [Roadmap](Roadmap.md)).

## Hearts per player

<img src="../screenshots/romance.png" alt="The player stands at the manor door with the prompt Kiss shown" width="480">

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Your own hearts | Each player builds their own friendship with each villager: heart points, gifts, talks and heart scenes. | Each player | New in 5.5.8 |
| Upgrade from older versions | On first join with 5.5.8, the partner takes over the hearts once from the old shared values (the higher value wins), then keeps their own. | Automatic | New in 5.5.8 |
| Dating and marriage status | Who is dating or married to whom stays shared. Existing marriages stay as they are. | Host | Stable |

**Limits:** Heart scenes play alone. This was not yet tested with two players.

## Romance between the players

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Ask out, propose, wedding | The two players can date, get engaged and marry each other. The host picks the wedding day. Married partners leave each other a small gift once a day. | Both agree | Experimental |

## Shared unlocks

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Recipes | Cooking, crafting and furniture recipes one player learns are learned by the other too. | Host switch | New in 5.5.12 |
| Cosmetics | Clothes and looks, animal and pet cosmetics, animal variants, pet fur and songs are unlocked for both. | Host switch | New in 5.5.12 |
| Switch | *Share recipes and cosmetics* in *Settings → Co-op*, on by default. The partner sees it greyed out. | Host | New in 5.5.12 |
| No double rewards | A recipe scroll or cosmetic you already have through your partner is not given a second time. | Automatic | New in 5.5.12 |

**Not shared:** hearts, skills, perks, spells, date places and the engagement ring recipe. When the switch is turned on again, everything learned so far is shared once.

## Museum

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Shared donations | Donations count for both. A donation by one player empties the other's open museum basket. | Host | Stable |
| Rewards for both | When one player completes a museum set, the other gets the same reward ("… completed a museum set. You get the reward too!"). With a full bag, the rest lands at your feet. | Each player | New in 5.5.6 |

## Fish traps

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| One shared beach trap | Both players see the same trap state: baited or not, ready or not. | Host | New in 5.5.6 |
| Partner uses the trap | The partner asks the host's game first ("Asking the host to use the fish trap..."). The trap is emptied only once. | Host | New in 5.5.8 |
| Catch lands with the player | When the partner empties the trap, the catch drops at the partner's feet. The host can be anywhere. | Host approves | New in 5.5.8 |

## Shrines

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Seal offerings | Offerings at the seals are shared and reach the other player, also when both offer at once. The last offering by the partner moves the quest on. | Host | Stable |

## Chests

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Shared chests | Chest contents are the same for both. Taking the same stack at the same time does not duplicate it. | Host | Stable |
| Crafting from a chest | Crafting from a shared chest at the same time no longer duplicates items. | Host | New in 5.5.5 |
| Quest boxes | Donation boxes for quests lose nothing when both put items in at once. | Host | Stable |
| Allow chests anywhere | Lets players place new chests in more rooms. The host's switch counts for both. | Host | New in 5.5.6 |

| Sort chest | In a chest's *Chest tools*, pick *Make sort chest*. Put items in and close it: they go to the chests that already hold them (same room first), or to a chest whose icon matches. What nothing takes stays in the sort chest, and a message tells you what happened. *Stop sorting* turns it back into a normal chest. | Host moves the items | New in 5.5.12 |
| Busy chest | A chest or shipping box your partner has open does not open for you ("… has this chest open. Try again in a moment."). If you open it at the same moment, the host keeps it. The lock ends when the partner closes it or disconnects. | Host | New in 5.5.12 |

**Limits:** A chest cannot go where it does not fit (walls, doorways, dig sites): "Can't put a chest here." The feed trough is not locked yet and its contents can differ between players (planned, see [Roadmap](Roadmap.md)). A sort chest does not put items into a chest your partner has open.

## Day and sleep

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Shared clock | Both play on the same time and day. | Host | Stable |
| Sleep together | The night starts when both are in bed. You can get up again while you wait. | Both | Stable |
| Wake up together | Both start the new day at the same moment. The morning picture says "Waiting for …" until both are ready. | Both | New in 5.5.6, no time limit in 5.5.12 |
| Resting in bed | While you wait in bed for your partner, energy and health slowly refill. | Local | New in 5.5.12 |
| Cooking time | Cooking moves the clock for both players, whoever cooks. | Host | New in 5.5.12 |
| "… is cooking" | The partner status shows what your partner is doing: cooking, smithing, woodworking or crafting, instead of "in a cutscene". | Local | New in 5.5.12 |
| Host's shipping on the summary | The partner's day summary shows the host's shipping. | Host | New in 5.5.6 |
| Passing out | Fainting or being knocked out no longer skips the shared morning. | Host | Stable |
| Mines | Each player has their own mine. The day change waits while someone is down there. | Each player | Stable |

**Limits:** The wake-up waits for the partner as long as you are connected. If the partner is away, open the menu with Esc, or switch to solo play.

## Pause

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Pause stops time for both | When either player opens the journal, inventory, map or menu, the clock stops for both ("… paused the game"). The hint shows on both screens. | Each player | New in 5.5.10 |
| Both can still walk | While time is stopped, both characters stay movable. | Automatic | New in 5.5.10 |
| Window in the background | While the partner is connected, putting the game window in the background does not stop the clock. | Automatic | Stable |

## Map and name plates

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Name plate | A name plate over your partner's character. | Local | Stable |
| Partner on the map | Your partner's marker on the map. | Local | Stable |
| Names on the map | Hover over villagers, pets, children or yourself on the map to see the name. | Local | New in 5.5.6 |
| Partner status | A small dot with the partner's state in the corner. Can be switched off. | Local | Stable |
| Tool sounds | You hear your partner's tools (chopping, mining and so on). | Local | Experimental (new in 5.5.6) |

**Limits:** Map names need a mouse. Unknown villagers on the map show no name. Tool sounds were confirmed to arrive, but not yet checked by ear in a real game.

## Title screen

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Own title screen | Mistria Together splash, background and logo. Works on wide monitors (21:9, 32:9). Can be switched off. | Local | Stable |
| Co-op button | Open or join a farm right from the title. | Host decides what to load | Stable |
| Version line | The mod version shows at the bottom left. | Local | Stable |
| What's new | Once per version, a window lists what changed. It stays until you press OK. It can be opened again under *Settings → Co-op → What's new*. | Local | New in 5.5.5 |
| Several missed versions | If you skipped updates, each version gets its own window, oldest first (up to five). | Local | New in 5.5.12 |
| Save tags | *Load Game* marks saves as *Co-op host*, *Co-op guest* or *Backup*. | Local | Stable |

## Updates

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Automatic updates on Windows | New versions download in the background, signed and checked. | Automatic | Stable |
| From GitHub releases | The helper looks for new releases on this project's GitHub page. The host's PC remains a second source. | Automatic | New in 5.5.8 |
| Progress in the game | "Downloading update: N%" while playing, and a line on the title screen. "Update ready" asks you to close the game. | Local | New in 5.5.8 |
| Extension package included | The example extension package comes with every install and update. | Automatic | New in 5.5.5 |
| Linux | Download the new zip and run `setup.sh` again. | You | Stable |

Details: [Updates](Updates.md).

## Version lock

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Same version only | Two different mod versions, extension packages or game builds do not play together. The partner gets a message and plays on alone instead of risking the save. | Automatic | New in 5.5.8 |

The helpers still connect, so an update can still reach the partner.

## Diagnostics

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Diagnostic reports | When the mod notices long stutters, a slow mod or its own errors, it writes a short report. The partner's reports go to the host's PC, never to anyone else. The invite code, addresses and paths are left out. | Each player | Stable |
| Switch in the game | *Send diagnostic reports* in *Settings → Co-op*. On by default. | Each player | New in 5.5.9 |

## Extensions

| Feature | What it does | Who decides | Status |
|---|---|---|---|
| Extension (test) | Turns on an installed extension package: new places, villagers, quests. Off by default. | Host | Experimental |
| Extension Kit | Tools to build your own extension packages. | Creator | Experimental |

Details: [Extension Kit](Extension-Kit.md).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
