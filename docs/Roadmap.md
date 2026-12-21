[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · **Roadmap** · [Beta](Beta.md)

# Roadmap

There are no dates here on purpose. Things are ready when they work for two players.

- **In progress**: being built or tested now.
- **Planned**: decided, not started or still in early design.

## Beta: Mistria Together 1.0

**1.0.0-beta8** is out as a [pre-release](https://github.com/pbaetz99/mistria-together/releases?q=beta&expanded=true) for testing ([Beta guide](Beta.md)). It is the version that works with Fields of Mistria 1.0.9. Next in the beta: festivals together, more of the mines, and fixes from testing. 1.0.0 comes when every co-op area works for two players on real PCs.

## New in beta8

- Story scenes talk to both players: shared lines name both, also in talks when your partner stands near. Romance, dates, marriage and children stay personal.
- Your partner takes part in shared scenes: stands next to you, faces the speaker and joins the gestures. Friendship heart scenes can be watched together.
- Emotes: press B, pick a bubble, and both players see it. No controller button yet.
- Items from shared scenes go to both players, once each.
- One egg hatches one chick (before, a night could hatch two).
- Breaking the same rock, barrel or crate at the same time gives one drop, not two (also in the mines).
- Fixed crashes for the joining player in the mines: rock stacks, the arena and monsters taken over from the host.
- The first join waits for the host's world instead of giving up after 20 seconds.
- Seals: an offering by your partner completes and breaks the seal; offering at the same time cannot overfill it.
- Rejoining on the same day after being knocked out: you wake up with 75 % health, not 0.

Known problems: about 140 story scenes have not been played with two players in our test lab yet (if a scene hangs, tell us its name); Windows as the host has not been tested on a real PC; on the wedding day some farm entries can differ until the next day. The fixes were not yet tried on real PCs.

- **Planned:** support for other mods installed with the Mods of Mistria Installer next to Mistria Together, and a way to switch back to the official installer.

## Now: 5.5.16 (in progress)

| Change | What it means for you |
|---|---|
| **Crafting right after joining** | Crafting from chests also waits until the farm has arrived. |

## Just released: 5.5.15

Released on 12 December 2026.

| Change | What it means for you |
|---|---|
| **Chests right after joining** | Chests stay closed for the joining player until the farm has arrived, so nothing is lost or doubled. |
| **Villagers and walls** | Villagers no longer slide through walls when they catch up. |
| **Safer joining** | Every failed join attempt after entering a code now counts. |
| **Feeder** | The feeder in the barn is shared correctly between both players. |

## Earlier: 5.5.14

Released on 12 December 2026.

| Change | What it means for you |
|---|---|
| **Sort chest fix** | Items are no longer doubled when the partner sorts while the host is in the mines, asleep, or the connection drops. Sorting waits for the host; items stay in the chest until it answers. |

## Earlier: 5.5.13

Released on 12 December 2026.

| Change | What it means for you |
|---|---|
| **Feed trough for both** | What is in the feed trough is the same for both players. It is locked while the other player has it open, like chests. |
| **Picking up an animal** | When your partner picks up an animal, it counts for both screens. |
| **Villagers for the partner** | Villagers no longer jump or vanish on the partner's screen. |

## Also earlier: 5.5.12

Released on 12 December 2026.

| Change | What it means for you |
|---|---|
| **Sort chest** | Make any chest a sort chest in *Chest tools*. When you close it, its items move to the chests that already hold them or whose icon matches. |
| **Shared recipes and cosmetics** | Recipes, clothes, animal and pet cosmetics, fur and songs are unlocked for both. The host can switch it off. |
| **Busy chests** | A chest or shipping box your partner has open does not open for you, so items no longer vanish. |
| **Waking up and cooking** | You wake up together, cooking time passes for both, and your partner shows as "… is cooking". Resting in bed refills energy and health. |
| **What's new** | Waits for OK and shows every update you skipped. |
| **Relay crash fixed** | The helper no longer crashes when Steam closes while your partner is connected. |

Also released since 5.5.9: **5.5.11** (invite a Steam friend from the title screen; the guest copy opens only with its host) and **5.5.10** (pause stops time for both, both can walk). See the [Changelog](Changelog.md).

## Earlier: 5.5.9

Released on 12 December 2026.

| Change | What it means for you |
|---|---|
| **Extension Kit Studio** | A first version of the kit's editor in your browser: check, create, edit, build and export. See [Studio](Extension-Kit-Studio.md). |
| **Villager names** | Hover the mouse over a villager to see their name above their head. |
| **All settings in the game** | *Send diagnostic reports* and *Show "What's new" after updates* are rows in *Settings → Co-op*. |
| **Barn removal crash fixed** | If the host removes an empty barn while the partner stands inside, the partner is moved to the farm first instead of crashing later. |
| **Steam invitation needs a deliberate Join** | The "Join …'s farm?" window no longer reacts to the Interact key or a stray click. *Join* unlocks after the game window had focus for about a second. |
| **Pets side by side** | Both players' pets no longer stand inside each other. A pet no longer stays indoors all day after the world copy changes the clock. |
| **English packages** | Everything in the download (readme, Setup messages) is in English. |

## Next big version: Mistria Together 1.0 (planned)

1.0 follows the 5.5 line. The goal: co-op that feels built into the game, and a public release.

### New network code inside the game (planned)

- The connection moves into the game process. **No separate helper program** any more.
- Smoother play also on weaker laptops.
- Updates, crash reports and diagnostic reports arrive without a background program.

### Real lobby system (planned)

- The host opens a lobby, friends see it and can ask to join.
- **Join requests** the host accepts or declines; invitations are accepted or declined by the guest, and the host is told.
- Lobby status and host settings in one place.
- Mistria Together becomes a **public** mod with 1.0.

### Shared mine, bugs and fish (planned)

- **One mine for both**, with the same floors and monsters, fought together.
- **Bugs and fish** are the same for both players when you are in the same place. A catch stays with the player who caught it.
- Some design questions are still open, so details may change.

### Only the host's save (planned)

- Like farmhands in other farm games: the **host's save holds the partner's character too**.
- The partner no longer needs a copy of the shared farm. A one-time move brings today's partner character into the host's save.

### Co-op rules as host settings (planned)

- The rules of your co-op game become **host or lobby settings, set per farm**, instead of being fixed.
- For example: chests from anywhere, hearts shared or per player, pause for both or never.

### Automatic updates on Linux (planned)

- The helper (or its successor) checks for new versions, installs them while the game is closed and restarts by itself, like on Windows.

### Full Extension Kit (planned)

- A **DLC builder** in the browser for every kind of content: places and doors, villagers (portraits, schedule), dialogue trees, quests, scenes, items, shops, monsters, sound and music, testing and sharing.
- A **code layer** for creators who can program, with ready-made frameworks for quests, scenes, villagers, mini-games, windows and world state.
- Own monster art, own music and sound files, a portrait per mood, own voices.
- The host offers the package when the partner joins; the partner confirms once.
- Saves with extension content load safely without the package.

See [Extension Kit](Extension-Kit.md#planned-for-10).

### Diagnostics for a public release (planned)

- Whether *Send diagnostic reports* stays on by default, and how it is explained, will be decided again before the public release.

### More co-op polish (planned)

- **Festivals** made for two: as a team or against each other, with places 1 to 3 for either player, and waiting for the partner when entering the festival.
- **All scenes and dialogues** checked and adapted for two players. Every quest and cutscene played through in co-op.
- More **chest tools** on top of the sort chest.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
