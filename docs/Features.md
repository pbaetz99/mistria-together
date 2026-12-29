[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · **Features** · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Features

Everything Mistria Together does in **1.0.0-beta17**, area by area. What does not work yet is on the [Known issues](Known-Issues.md) page.

**Jump to:** [Joining](#joining-and-connection) · [Lobby and rules](#lobby-and-farm-rules) · [Fields and nature](#fields-and-nature) · [Buildings and home](#buildings-furniture-and-home) · [Chests and items](#chests-and-items) · [Money and shops](#money-shops-and-machines) · [Animals and pets](#animals-and-pets) · [Fishing and bugs](#fishing-and-bugs) · [Mines](#mines) · [Museum and seals](#museum-and-seals) · [Time and sleep](#time-sleep-and-weather) · [Villagers](#villagers-hearts-and-romance) · [Story and quests](#story-scenes-and-quests) · [Festivals](#festivals) · [Marriage](#marriage-between-the-two-players) · [Children](#children) · [Partner on screen](#your-partner-on-screen) · [Map and title](#map-and-title-screen) · [Saves](#saves-and-characters) · [Updates](#updates-and-reports) · [For creators](#for-creators)

## How to read this page

| Status | Meaning |
|---|---|
| **Works** | Played with two linked games in our test lab, mostly by test scripts. |
| **Works, lightly tested** | Automatic tests, or one short run, or last played on an older version. |
| **Partly** | Works with a limit. The limit is named. |
| **Not yet** | Does not work, or is not built. |

> **Lab tests are not real-PC tests.** Our lab runs two games on one Linux PC, with a stand-in for Steam. Some early betas, beta6 and beta15 were played on two real PCs (Linux host, Windows partner), nothing newer. Nothing on this page has its final check on real PCs yet.

**Who decides**

- **Host**: the host's game is in charge, so nothing counts twice.
- **Each player**: both of you have your own, as in solo play.
- **Both**: you both have to agree or be there.
- **Your screen**: only changes what you see.

*Partner* means the other player. *The joining player* is the one who is not the host.

---

## Joining and connection

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Steam invitation | The host picks a Steam friend from a list. The friend gets a "Join …'s farm?" window in the game. | Host invites, friend accepts | Works, lightly tested |
| No accidental join | *Join* unlocks only after the game window had focus for a second. | Joining player | Works |
| Invite code | A code like `k7m2-q9xr-t4vw`. The game makes one for you. The code itself is never sent over the network. | Host | Works |
| Who can join | Invited friends only (default), Steam friends with the code, or anyone with the code (*Code (Steam or address)*). | Host | Works |
| Join by address | Play without Steam, on a home network or VPN. Needs the setting *Code (Steam or address)*. | Host | Works, lightly tested |
| Two players | A third player is turned away. | Automatic | Works, lightly tested |
| Remove your partner | Sends the guest away. Old invitations stop working. | Host | Works |
| Same version only | Two different mod versions do not play together. The game tells you why. A different game version gives a warning, or stops co-op if its content differs. | Automatic | Works |
| Reconnect | After a drop both of you can keep playing. When the connection is back, the farm catches up, also after more than 1,000 changes. | Automatic | Works |
| Repair in the background | The two farms are compared about every 15 seconds. If something differs, only that part is sent again. | Host's farm counts | Works |

**Limits**

- While disconnected, the joining player cannot open chests or look after children. This protects your items.
- After about a minute without a connection the drop counts as leaving. The joining player goes back to the title and joins again.
- After three wrong codes, restart the game before you try the right one.
- "Join Game" in the Steam friends list carries no invitation. The game then asks for the code.
- Without Steam you need a VPN to play over the internet. Keep the port closed to the internet.

## Lobby and farm rules

<img src="../screenshots/lobby.png" alt="Co-op lobby: the farm rules list, the partner's ready state and the note that an invite was sent" width="360">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Lobby on the title screen | *Co-op*, then *Open my farm* or *Join a farm*. You see each other, and the joining player presses *I'm ready*. | Host starts | Works |
| Continue, New or Load | The host picks the farm. The joining player's game follows. | Host | Works |
| Farm rules | 17 rules, saved with the farm. The joining player sees them, but cannot change them. | Host | Works |
| Rules changed | If the host changes a rule in the lobby, the joining player has to press *I'm ready* again. | Automatic | Works |

**The 17 rules** (default for a new farm)

| Rule | Default | What it does |
|---|---|---|
| Who can join | invited friends only | See above. Only in the lobby. |
| Sync villagers | on | Villagers do the same on both screens. |
| Allow Play alone | on | Whoever waits at a scene can play it alone. |
| Allow chat | on | Text messages between you. |
| Allow chests anywhere | on | New chests in more rooms than the game allows. Better off for now, see [Known issues](Known-Issues.md#something-gets-stuck). |
| Share recipes and cosmetics | on | What one of you learns, both know. |
| Romance | each player's own | Own hearts and dates, or shared. Fixed when the farm is created. |
| Allow cuddling in bed | off | For players married to each other. |
| Menu pauses time | either player's menu | Or only the host's menu. |
| Scenes wait for both players | on | Off: a scene starts for whoever is there. |
| Offer a trip to a waiting partner | on | The "Go there" offer. |
| Mine ladders wait for both players | on | A ladder down takes you both once you have both used one. |
| Rest in bed while waiting | on | Waiting in bed refills energy and health. |
| Time passes while crafting | on | Cooking and crafting move the clock for both. |
| Festivals | against each other | Or as a team. Only in the lobby. |
| Carpenter sells a second house | on | A house for the joining player. |
| Children grow up and help on the farm | on | Off: they stay babies. |

All rules were switched on and off in a running lab session. We did not replay the effect of every single rule on both screens. More in [Settings](Settings.md).

## Fields and nature

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Fields | Hoeing, watering, planting and clearing show on both screens as they happen. | Each player, host settles ties | Works |
| Harvest | If you both pick the same crop, it gives one yield. Also while the connection is down. | Host | Works |
| Trees and bushes | You see your partner's tree fall. The wood drops for the player who chopped. | Each player | Works |
| Rocks, barrels, crates | If you both break the same one, there is one set of finds. | Host | Works |
| Wild plants | The same plants grow for both. One plant goes to one of you. | Host | Works |
| Dig sites | Digging the same spot together gives one find. | Host | Works |
| Overnight growth | Grass, weeds, stones and branches come back the same on both farms. | Host | Works |

**Limits**

- Dig sites, rocks and barrels you both clear **while the connection is down** can give their items twice. We chose doubled over lost.
- In very rare moments a crop can still come twice, for example if the connection breaks in the very second of the harvest.

## Buildings, furniture and home

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Barns and coops | You both see the blueprint, the building site and the finished building. Two buildings finished in the same moment both stay. | Each player | Works |
| Removing a barn | A player who is inside is moved out first. If your partner has a window open for it, that window closes. | Each player | Works |
| Furniture and decoration | Placed and removed for both, also things on tables and shelves. | Each player | Works |
| Lamps, fireplaces | On or off for both. | Each player | Works, lightly tested |
| House upgrades, farm expansion | Reach both of you. If you both buy at once, one payment comes back. | Whoever buys | Works |
| Upper floor | Reaches both of you. | Whoever buys | Works, lightly tested |
| Second house | The carpenter sells a house for the joining player: living room, bedroom, nursery. You both can enter and furnish it. | Host rule | Partly: after moving out with *Family stays*, the joining player's spouse can stand in a different house on each screen; it borrows its outside picture from the game |

**Limits**

- If you put different buildings on the same spot while the connection is down, only the host's stays.
- If you both confirm *Build* or *Remove* at the same building site at once, the host's choice counts.
- As in the solo game, a building with animals in it cannot be removed.

## Chests and items

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Shared chests | The same content for both, nothing doubled. | Host settles ties | Works |
| Busy chest | A chest, shipping bin or auto feeder your partner has open does not open for you. | Host | Works, lightly tested |
| Chests anywhere | Put chests in more rooms, also in villagers' houses. | Host rule | Partly: a chest in a villager's way can [close both games](Known-Issues.md#something-gets-stuck) |
| Sort chest | Make any chest a sort chest. Close it, and its items move to the matching chests. What fits nowhere stays inside. | Host moves the items | Works |
| Chest tools | Store bag items, find an item, name a chest, pick what a chest icon collects. | Host moves the items | Works, lightly tested |
| Crafting from a chest | Two crafters, one stack: only one result. | Host | Works |
| Throw and pick up | Thrown items fly to your partner. If you both reach for the same stack, one of you gets it. | Host | Works |
| Give an item | Your partner gets it with the message "… gave you a gift!". | Each player | Works, lightly tested |
| Shared recipes | Cooking, crafting and furniture recipes count for both. | Host rule | Works, lightly tested |
| Shared cosmetics | Clothes, looks, animal and pet cosmetics and songs are unlocked for both. | Host rule | Works, lightly tested |

**Limits**

- Not shared: skills, perks, spells and the engagement ring recipe.

## Money, shops and machines

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| One purse | Shared gold and shared renown. | Host | Works |
| Town rank rewards | The gold purse and the furniture come once per farm, to the host. Clothes and the stamina potion go to both of you. A new joining player gets the potions of earlier ranks once. | Host | Works |
| Shipping bin | One bin for both. It pays once, and you both see the summary. | Host | Works |
| Shops, inn, market | The same goods for both. | Host | Works |
| Lost and found | One shared box. | Host | Works, lightly tested |
| Machines that ask for an item | Either of you can give it, for example to a bee house. It counts once. | Host | Works |
| Sprinklers and essence | The same on both screens. | Host | Works |
| Cooking and crafting time | The clock moves for both, whoever cooks. Your partner sees "… is cooking". | Host rule | Works |

## Animals and pets

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Buy, sell, adopt, move | The same animals for both. If you both take the last place, one of you gets the money back. If you both sell the same animal, it pays once. | Host settles ties | Works |
| Petting, feeding, hearts | Count once, whoever does it. | Host | Works |
| Eggs, milk, wool | Wait in the barn. Whoever picks them up keeps them. | Host | Works |
| Breeding and hatching | Births and chicks are the same for both. You both see the naming window. | Host | Works |
| Outside and bell | Animals walk the same paths on both screens. The bell works for both, wherever you are. | Host | Works |
| Carrying, toys | You see your partner carry an animal, and animals on the seesaw. | Host | Works |
| Trough and auto feeder | The same food for both. | Host | Works |
| Daycare | Dropping off and picking up reaches both. | Host | Works, lightly tested |
| Your partner's pet | You see it, can pet it and give it treats. | Owner | Works |

**Limits**

- Played with a few kinds of animals, mostly chickens and sheep.
- Wild birds and village cats are decoration. They move differently on each screen.

## Fishing and bugs

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Same fish | The same shadows, schools and dive spots for both. | Host | Works |
| Watch your partner fish | Cast, bite and reel in. The catch belongs to the one who caught it. | Each player | Works |
| Same bugs | The same bugs in the same room. Caught is caught, for both. | Host | Works |
| Beach fish trap | One shared trap. It is emptied once. | Host | Works |

**Limits:** the fish trap works for the joining player only while connected. If you catch the same bug in the very same moment, you both keep one.

## Mines

<img src="../screenshots/mine.png" alt="A player in the mines next to the ladder up" width="480">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| One mine for both | The same floor, rocks and monsters. You go down together. | Host | Works |
| Fighting together | Monsters attack both of you. Each kill counts once. Loot and experience are your own. | Host, loot per player | Works |
| Ladder down | You both go down once you have both used a ladder. If your partner is not on your floor, you do not wait. | Host rule | Works |
| Elevator | Whoever picks a floor, you both go there. | Each player | Works |
| Way out | Going back up to the exit moves only the player who does it. | Each player | Works |
| Arena, treasure and ritual floors | You share the room. Chests and altars give each of you your own roll. | Host, loot per player | Works |
| Passing out | At 2:00 you both pass out, also in the mines, and wake up at home together. | Automatic | Works |

**Limits:** you do not share the mine while one of you is asleep. If you both hit a monster, the player it follows gets the credit; a shared kill quest counts it once for both.

## Museum and seals

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Museum donations | Count for both. Nothing is donated twice. | Each player | Works |
| Reward for a full set | Both of you get the reward item. | Each player | Works, lightly tested: seen on an older version, not checked again for the partner since |
| Seal offerings | Either of you can offer, also both at once. The scene plays for both, and each of you gets a crystal. | Host | Works |
| Dragon shrine | Perks are your own and cost your own essence. | Each player | Works, lightly tested |

**On purpose per player:** wishing well, fountains, chicken statue, secret passages.

## Time, sleep and weather

<img src="../screenshots/sleeping-together.png" alt="Both players lie in the farmhouse bed next to each other, a cat sleeps on the rug" width="420">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| One clock, one calendar | Same time, day, season and year. | Host | Works |
| Sleep together | The night starts when you are both in bed. You can get up again. | Both | Works |
| Wake up together | The morning waits until you are both ready. | Both | Works |
| Rest in bed | Waiting in bed refills energy and health. | Host rule | Works |
| Pause | If one of you opens the menu, the clock stops for both, and villagers and animals stand still. The other can still walk, and monsters still move for that player. | Host rule | Works |
| Weather and forecast | The same for both. A rain spell rains on both screens. | Host | Works |

If your partner is not connected, nobody waits, and you can sleep alone.

## Villagers, hearts and romance

<img src="../screenshots/romance.png" alt="The player stands at the manor door with the prompt Kiss shown" width="480">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Same villagers | They walk the same ways and stand in the same places, also indoors. | Host | Works |
| Talk at the same time | You can both talk to the same villager. Each of you gets your own talk. | Each player | Works |
| Names on hover | Point the mouse at a villager to see the name. Not with a gamepad. | Your screen | Works, lightly tested |
| Your own hearts | Your own friendship, gifts and talks with every villager. Or shared, if the farm was created that way. | Set when the farm is created | Works |
| Your own romance | Date, get engaged to and marry a villager. A villager has one partner: whoever is taken is taken. | Each player | Works |
| Both spouses at home | If you both marry villagers, both spouses live in the farmhouse. | Automatic | Works |
| Dates | Your own dates and date photos. | Each player | Partly: the date scenes ran in our lab. The invitation, the reward and the photos were not checked |

**Limits**

- On the day you join, a villager can wear yesterday's outfit.
- Small idle activities of villagers can differ. An exact match is planned for after 1.0.

## Story, scenes and quests

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Scenes wait for both | "Waiting for … to arrive". You can walk on in the meantime. This also holds while your partner is not connected; choose *Play alone* then. | Host rule | Works |
| Go there | The free player is offered a trip to the waiting partner, also to the seal rooms. | Host rule | Works |
| Play alone | The waiting player can play the scene alone. | Host rule | Works |
| Your partner is in the scene | In shared scenes you are both there. About 160 of 189 scenes have a checked place for the second player. In the others your partner stands nearby. | Automatic | Works |
| Lines for two | Many lines address both of you by name. A choice belongs to the player who started the scene. | Automatic | Works |
| Heart scenes | You see your own, once, when your own hearts are high enough. Your partner does not watch and can keep playing. With shared hearts, the friendship scenes play for both. | Each player | Works |
| Scene rewards | Once for each player, also with a full bag. | Each player | Works |
| Shared quests | One quest book. If one of you turns in a quest, you both get the reward. | Host | Works |
| Request board | The same requests for both, reward for both. | Host | Works |
| Letters | Reach both of you. | Host | Works, lightly tested |
| Steam achievements | Unclear which of you gets them. | Steam | Not yet (not checked) |

**How much is tested:** of about 190 story scenes, all but five have run with two players in our lab. The five are the game start and developer scenes. Of 374 quests, 96 were played in full by two players. For all but one of the rest, one quest of the same kind was played.

**Limits**

- If you are **not connected** when your partner turns in a quest, you get your reward the next time you join, exactly once (new in beta14). Rewards missed before beta14 do not come back.
- The trip offer does not lead to ordinary mine floors. For a seal room it does not come while you carry an animal.
- On ordinary mine floors, the *Play alone* window does not come up.
- In a few scenes the second figure stands in an odd place.
- Some scenes stay personal: the intro, dreams, choosing your pet, the paid bath, the crafting tutorial, weddings with a villager and births.
- The texts of the mod are in English only.

## Festivals

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Spring and harvest festival | You both take part in the gathering contest. In spring each of you can win the crown. | Host counts the points | Works |
| Winter animal show | You each bring your own animals. | Host counts the points | Works |
| Against each other | The better score keeps the place and the prize. In a tie you both do. | Host rule | Works |
| As a team | One entry for the farm. The prize comes once. | Host rule | Works, lightly tested |
| Shooting-star festival | Each of you has your own evening, there is no contest. | Each player | Works, lightly tested |

**Limits:** joining late on a festival day worked in most tries, but once it ended on the title screen. The stand at the harvest festival was not played with two players. Your partner cannot be your dance partner yet (planned for after 1.0).

## Marriage between the two players

<img src="../screenshots/wedding.png" alt="Wedding scene: the two players stand at the altar with the villagers as guests" width="480">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Ask out and propose | Walk up to your partner to ask. With the engagement ring in your hands it is a proposal. | Both agree | Works |
| Wedding day | The player who proposed picks the day in the calendar, at least five days ahead. | Player who proposed | Works |
| The wedding | The full wedding scene with all guests, on both screens. | Both | Works |
| Wedding photo | A photo of the two of you the next morning. | Automatic | Works |
| Daily gift | Married players find a small gift from each other once a day. | Automatic | Works |
| Cuddle up | An option in bed, off by default. You both have to say yes. The screen fades, nothing more is shown. | Host rule, both agree | Works, lightly tested |
| End an engagement, divorce | In *Settings → Co-op*, with a question first. Children stay on the farm. | Either player | Works, lightly tested: not tried with a villager you have children with |

**Limits:** you cannot be married to a villager and to your partner at the same time. No divorce while a child is on the way.

## Children

<img src="../screenshots/children.png" alt="Inside the farmhouse with a crib next to the bed and the message Ellie was born" width="480">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| With a villager | As in the solo game, for each player. The other player waits during the birth. | Each player | Works |
| With each other | Make a wish in *Settings → Co-op*: one of you carries the child, or the stork brings it. Born after 13 days, at most two children. | Both agree | Works |
| Growing up | Baby, toddler, child, teen, adult. 28 days per stage with good care. | Host rule | Works |
| Care | Feed, play, hug and give a gift, once a day each. Either of you can do it. A neglected child sulks. | Each player | Works |
| Come along | From toddler age on, a child can walk with you. | Each player | Works |
| Little finds | Toddlers bring you things they find. | Automatic | Works |
| Chores | An adult child waters, tends animals, harvests, forages, or clears branches, stumps and small rocks, from 7:00 to 20:00. Up to 20 jobs a day, 10 for wood or stone. Crops go into the shipping bin, other goods into the nearest chest on the farm. | Each player | Works |
| Clothes | Dress your child from your wardrobe: from toddler age, after you hugged the child that day. | Each player | Works, lightly tested |

**Limits**

- Chores happen only while the host is on the farm.
- When the two of you have a child together, there is no birth scene and you cannot choose the name yet. Both are planned for after 1.0.

## Your partner on screen

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Real figure | You see your partner's clothes, tools, swimming, fishing, riding, carrying and shadow. | Automatic | Works |
| Solid figures | You cannot walk through each other. | Automatic | Works, lightly tested |
| Kiss | Kiss your partner when you stand next to each other. | Each player | Works, lightly tested |
| Tool sounds | You hear your partner's hoe, axe and shovel. | Automatic | Works |
| Spells | Growth, rain and fire breath show on both screens and work in the world. The others were not played with two. | Each player | Partly: only these three were played |
| Name plate | Shows when your partner appears and when you point at them. | Your screen | Works |
| Partner status | A small plate says what your partner is doing: waiting in bed, cooking, in a scene, reconnecting. | Your screen | Works |
| Emotes | Press **B** for eight speech bubbles. Your partner sees them. Keyboard only. | Each player | Works |
| Chat | Press **T** to write a message, up to 120 characters. | Host rule | Works, lightly tested |

## Map and title screen

<img src="../screenshots/map-places.png" alt="The map with a dropdown list of all places: farm, home, clinic, inn, general store and more" width="480">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Partner on the map | A green marker, and names when you hover. | Your screen | Works |
| Places list | Pick a place from the list, and the map turns to it. | Your screen | Works |
| Pins | The blacksmith and the museum always have a pin. Pages with an open quest goal are gold. Also in solo play. | Your screen | Works |
| Own title screen | Mistria Together art, a *Co-op* button and the version number. The art can be switched off. | Your screen | Works |

## Saves and characters

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| One shared save | The host's save is the world. | Host | Works |
| Your character stays yours | The joining player's character is kept in the host's save: look, bag, skills, hearts, mail. | Host's save | Works |
| Heard lines | One-time lines a villager told you are not repeated on a new PC. | Each player | Works, lightly tested |
| Automatic backup | Before your first co-op session, when you run the installer, and before each automatic update on Linux. Automatic updates on Windows do not back up your saves. | Automatic | Works |
| Emergency save | If the host's game hits an error, it saves first. | Automatic | Works, lightly tested |
| Marked saves | *Load Game* shows which save is *Co-op host*, *Co-op visit*, *Backup* or *Emergency*. | Your screen | Works |

**Limits**

- If you join **by address** instead of Steam, your character is not kept in the host's save.
- The joining player cannot play the shared farm alone.
- Keeping the character over real Steam has not been checked on two PCs. More in [Saves and backups](Saves-and-Backups.md).

## Updates and reports

<img src="../screenshots/update-ready.png" alt="Title screen with the window Update ready and the buttons Later and Update now" width="480">

| Feature | What you get | Who decides | Status |
|---|---|---|---|
| Updates itself on Linux | New betas download in the background and install at the next start. | Each player | Works |
| Updates itself on Windows | Meant to install when you close the game. | Each player | Does not work in beta17 and older, [install by hand](Updates.md) |
| Automatic updates on or off | *Settings > Co-op > Automatic updates*. Off: nothing downloads or installs. | Each player | Works on Linux; on Windows only checked by automatic tests |
| Safe updates | Only signed, newer versions are accepted. If the game fails to start twice, the old version comes back. | Automatic | Works |
| What's new | A short window after each update. | Your screen | Works |
| Diagnostic reports | Error reports go from your partner's PC to the host's PC, and to nobody else. You are asked first. | Each player | Works, lightly tested |

More in [Updates](Updates.md).

## For creators

| Feature | What you get | Status |
|---|---|---|
| [Extension Kit](Extension-Kit.md) and [Studio](Extension-Kit-Studio.md) | Build your own places, villagers, dialogues and quests. | Partly: experimental, made for the older 5.5, not part of the beta download, not checked with beta17 |
| Own pictures | Put your own clothes or body pictures in a folder. If you are the host, they are sent to your partner. | Partly: not played with two players on game 1.0.9, never built on a real Windows PC |
| Other mods next to this one | Not synced. A mod that adds items, objects, places or shops must be on both PCs, or co-op does not start. | Not yet |

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
