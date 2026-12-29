[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · **Settings** · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Settings

For the 1.0 beta (1.0.0-beta17). There are two kinds of settings:

- **[Farm rules](#farm-rules)** count for both players. Only the **host** can change them.
- **[Your own settings](#your-own-settings)** count only for you, on your PC.

Your own settings are saved right away. A farm rule works right away and is stored with the farm the next time the farm is saved.

## Farm rules

The host sets them in two places:
- in the **lobby**: *Co-op* > *Open my farm* > *Rules*,
- in the game: *Settings > Co-op*.

The joining player sees the same list with the note "Set by the host. Only they can change these."

Rules are saved with the farm, so each farm keeps its own. *Who can join* is different: it belongs to the host and is the same for all farms.

| Rule | Choices | Default | What it does |
|---|---|---|---|
| **Who can join** | Invited friends only / Steam friends with code / Code (Steam or address) | Invited friends only | Who gets in, see [Join with a code](Playing-Together.md#join-with-a-code). **Lobby only.** |
| **Sync villagers** | On / Off | On | Villagers do the same on both screens. Off: each game moves its villagers on its own. |
| **Allow Play alone** | On / Off | On | Whoever waits at a story scene can choose to play it alone. |
| **Allow chat** | On / Off | On | Messages between you (key T). |
| **Allow chests anywhere** | On / Off | On | You can place new chests in more places than the game allows, for example in villagers' houses. Turn it off for now: a chest in a villager's way can [close both games](Known-Issues.md#something-gets-stuck). |
| **Share recipes and cosmetics** | On / Off | On | Recipes, clothes, animal and pet cosmetics and songs are unlocked for both. |
| **Romance** | Each player's own / Shared | Each player's own | Hearts, dates and marriage with villagers. **Fixed when the farm is made.** In *Settings > Co-op* the row is called *New farms: shared romance*. |
| **Allow cuddling in bed** | On / Off | **Off** | Players who are married to each other can cuddle up at night, if both say yes. |
| **Menu pauses time** | Either player's menu / Only the host's menu | Either player's menu | Whose journal or Esc menu stops the clock. Villagers and animals then stand still for both of you. |
| **Scenes wait for both players** | On / Off | On | Off: a shared scene starts for whoever is there. |
| **Offer a trip to a waiting partner** | On / Off | On | The "Go there" offer when your partner waits at a scene, also in a seal room. Off: only a hint. |
| **Mine ladders wait for both players** | On / Off | On | A ladder down in the mines takes you both only after you have both used one. Off: whoever uses a ladder takes both of you down. The elevator is not affected. |
| **Rest in bed while waiting** | On / Off | On | Waiting in bed slowly refills energy and health. |
| **Time passes while crafting** | On / Off | On | Cooking and crafting move the clock for both. Off: the clock does not move for either of you. |
| **Festivals** | Against each other / As a team | Against each other | How the spring and harvest contests and the animal show are judged. **Lobby only.** |
| **Carpenter sells a second house** | On / Off | On | A second house on the farm, with living room, bedroom and nursery. |
| **Children grow up and help on the farm** | On / Off | On | Off: growing stops, and the children are shown at the cradle. |

Good to know:
- Changing a rule in the lobby resets your partner's *I'm ready*, so nobody starts with rules they have not seen.
- *Sync villagers* switches itself off for the session if it hits several errors in a row.
- All rules were switched on and off in our lab, and both copies stayed equal. Not every rule was played through on both sides.
- A rule for the **length of the day** does not exist yet. It is planned for after 1.0.

## Your own settings

In the game: **Settings > Co-op**. Which rows you see depends on the **Farm** row: *Solo*, *Open my farm* (host) or *Join a farm*.

| Row | Shown for | What it does | Default |
|---|---|---|---|
| **What's new** | Everyone | Opens the "What's new" window of this version again. | – |
| **Status** | Everyone | What the connection is doing, or a hint what to fix. See [Troubleshooting](Troubleshooting.md#no-connection). | – |
| **Partner** | Host, joining player | Your bond with the other player: *Not together*, *Dating*, *Engaged* or *Married*. | – |
| **End engagement / Divorce** | When there is one | Ends it, after a question. | – |
| **Wish for a child** (3 rows) | Players married to each other | You carry it, your partner carries it, or the stork brings it. Your partner has to agree. | – |
| **…'s chore** | With a grown-up child | What the child does each day: nothing, watering, ranching, harvesting, chopping, mining or foraging. | Nothing |
| **Farm** | Everyone | *Solo*, *Open my farm* or *Join a farm*. | Solo |
| **Host's address** | Joining player | For joining without Steam. With *Play over Steam* it shows *via Steam*. | 127.0.0.1 |
| **Invite code** | Host, joining player | The host's code. Up to 32 characters. | not set |
| **New invite code** | Host | Makes a strong code like `k7m2-q9xr-t4vw`. | – |
| **Tip** | Host | Only shown when the code is easy to guess. | – |
| **Play over Steam** / **Get Steam invites** | Everyone | Connect over Steam instead of address and port. In solo play it lets invitations reach you. | On |
| **Invite a Steam friend** | Host, with Steam | Opens your list of Steam friends. | – |
| **Automatic updates** | Everyone | Off: nothing downloads or installs. You then [update by hand](Manual-Install.md#update-by-hand), both of you at the same time. | On |
| **Show partner status** | Host, joining player | The small sign in the corner with your partner's name and state. | On |
| **Black screen while the farm syncs** | Solo, joining player | On: the screen goes dark while a part of the farm is updated. Off: it updates in place. | Off |
| **Extension (test)** | Everyone, set by the host | Greyed out: extension packages are not part of the beta, see [Extension Kit](Extension-Kit.md). | Off |
| **Send a message (T)** | Host, joining player | Opens the chat box. | – |
| **Port** | Everyone | Network port (UDP) for play without Steam. | 7777 |
| **Sync interval** | Everyone | How often changes are sent, in frames (1 to 30). Leave it unless we ask you to change it. | 3 |
| **Custom title screen** | Everyone | Mistria Together artwork on the title. Applies the next time the title opens. | On |
| **Show "What's new" after updates** | Everyone | Shows the window once after each update. | On |
| **Send diagnostic reports** | Everyone | Error reports go to the **host's PC**, never to us. Nothing is sent before you agree; the game asks once. See [Diagnostic reports](Troubleshooting.md#diagnostic-reports). | Asks once |
| **Updates** | Everyone | *Beta* or *Stable*. Leave it on *Beta*: there is no stable version yet. See [Updates](Updates.md#beta-or-stable). | Beta |

The host's farm rules are in the same tab, below *Extension (test)*.

**Without a row in the menu:** the place list on the map is always on. The [emergency save](Saves-and-Backups.md#what-gets-backed-up) after a crash and keeping the joining player's character in the host's save are on too, and can only be changed in the mod's settings file. There is no reason to switch them off.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
