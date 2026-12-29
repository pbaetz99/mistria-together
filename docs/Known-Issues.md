[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · **Known issues** · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Known issues

What does not work yet, or only partly, in **1.0.0-beta17**.

**The most important one:** almost everything was tested in our lab, with two games on one Linux PC. That is not the same as two real PCs. **Back up your saves first.**

**On this page:** [Items can get lost or doubled](#items-can-get-lost-or-doubled) · [Something gets stuck](#something-gets-stuck) · [Looks odd](#looks-odd-but-breaks-nothing) · [Only partly there](#only-partly-there) · [Not there yet](#not-there-yet) · [Not tested yet](#not-tested-yet)

## Items can get lost or doubled

Many of these need a lost connection. **If "Reconnecting..." shows, keep your things in your bag, and leave buildings and quests alone until your partner is back.** That avoids those.

| Problem | What you can do | Fix |
|---|---|---|
| You both press Buy at the same moment and the shared gold is only enough for one: both of you get the goods. The missing gold is taken from what the joining player earns next, and a message says so. | Buy one after the other when gold is short. | None planned |
| You both build on the same spot while disconnected: the host's building stays. The joining player gets the blueprint, the material and what was stored inside back, but not the animals, furniture and chests. | Build while you are connected. | None planned |
| You put a chest on a spot where, on your partner's screen, someone is standing (your partner or a villager), and fill it right away: what you put in can be lost for both. Found in the code, not seen in a game yet. | Put chests on free spots, away from your partner and villagers. | In work |
| You both clear the same dig site, rock or barrel while disconnected: the items can come twice. A monster you both kill then counts twice for a quest. | Nothing to do. We chose doubled over lost. | None planned for the next beta |
| You buy a house upgrade or a farm expansion: the recipe scroll and the part lie on the ground, and your partner can take them. If you both buy the expansion at once, there is only one scroll. | Pick them up right away. | None yet |
| The host's box for town rank rewards is full: the host's own potion or clothes land on the ground in town, and the joining player can pick them up. | The host empties the box before the next rank. | None yet |
| The barn is full, the host loads the farm again without saving, and the new copy never reaches the joining player: an animal the joining player buys in that time can be lost with its price. | Join again before you buy animals. Very rare. | None yet |
| The joining player buys and sells an animal while a copy of the farm is on its way: the price is paid, but the sale does not count. | Wait until the farm has loaded. | None yet |
| A joining player whose character ever had a stamina potion gets no missed ones from earlier town ranks. | Nothing to do. We chose this so that none is given twice. | None planned |
| A quest reward missed before beta14, or a seal crystal lost in beta12 or earlier, does not come back. | – | None planned |

## Something gets stuck

> [!IMPORTANT]
> **Keep chests out of the inn and out of villagers' houses until this is fixed.** A chest that stands where a villager has to walk in a story scene closes the game **for both of you**. We saw it in our lab in the inn, in a scene about its repair. Other buildings may be affected too. The rule *Allow chests anywhere* allows such chests, and it is on by default. Take out the chests that are already there, and turn the rule off before you start. A fix is in work.

**If the host's game hangs or crashes,** everything since the last save can be lost. After an error the mod tries to write an [emergency save](Saves-and-Backups.md#what-gets-backed-up) first. If it happens to the joining player, start the game and join again; we saw no loss that way in our lab, but did not count every bag and chest.

| Problem | What you can do | Fix |
|---|---|---|
| **Windows:** the game downloads a new beta and shows "Update ready", but after closing the game you still have the old version. This affects beta17 and older. | Install new versions by hand: download the newest package and run [`Install-Beta.bat`](Installation.md#windows). You also need to do this once for the version that brings the fix. | In work |
| The joining player's game closes before its first save: the intro and character creation play again. | Play through them. We saw this twice; when we checked, the character came back afterwards. | None yet |
| After three wrong invite codes, even the right one is refused. | Restart the game, then enter the right code. | None yet |
| After about a minute without a connection, the joining player is sent back to the title. | Join again. The farm is kept. | Works as intended |
| "Update now" closes the game, but it does not open again. | Start the game by hand. The update installs. | It opened again on one real Linux PC. Not checked on a real Windows PC |

## Looks odd, but breaks nothing

| Problem | Fix |
|---|---|
| In the second part of breaking the ruins seal, the second figure stands right behind the other player. | None planned for the next beta |
| In three more scenes (the ruins seal parts 1 and 3, the secret in the Narrows) the place of the second figure was worked out, but not watched. | None planned for the next beta |
| If the joining player stands close to the host during a harvest, the crop can land in the joining player's bag. Nothing is lost. | None yet |
| Items one of you drops on the floor of the second house do not show for the other. They stay there for the player who dropped them. | None yet |
| The joining player's own museum donations are missing on their page at the end of the day. The renown still counts. | None yet |
| After the host visits a place, a villager there can stand still for the joining player until the next step of their day. | None yet |
| On the day you join, a villager can wear yesterday's outfit. | After 1.0 |
| The request board can show the same requests in a different order. | None planned |
| Wild birds and village cats move differently on each screen. | On purpose |
| On the wedding day, grass, twigs and stones can differ until the next morning. | Goes away by itself |

## Only partly there

| Feature | What is missing |
|---|---|
| Festivals | Contests and the animal show work. Joining late on a festival day worked in all 8 tries in our last test, but once before it ended on the title screen. The stand at the harvest festival and a dance of both of you with the same villager were not played. |
| Mines | The arena, mimics, altars and bombs were played with two players in our lab. If you both hit a monster, the player it follows gets the credit. Long stays without a connection were not tried. |
| Dates with villagers | The date scenes ran in our lab. The invitation, the reward and the photos were not checked. |
| Museum | The reward for a full set goes to both. The partner's part was seen on an older version and not checked again since. |
| Cuddle up | The question was seen in our lab. Answering yes was not checked. |
| Second house | Works. After moving out with *Family stays*, the joining player can see their spouse in the farmhouse in the morning, while the host sees the spouse in the second house. The house borrows its outside picture from the game. |
| Children of the two players | No birth scene, and you cannot choose the name. |
| Spells | Growth, rain and fire breath were played with two players. The others were not. |
| Emotes | Keyboard only, no controller button. |
| Villager names | Show with the mouse only, not with a gamepad. |
| Join by address | Your character is not kept in the host's save. Use Steam if you can. |
| Own pictures | Not played with two players on game 1.0.9, never built on a real Windows PC. Only the host's pictures are sent. |
| Extension Kit | Experimental, made for the older 5.5, not part of the beta download, not checked with beta17. |
| Languages | The mod's own texts are in English only. |

## Not there yet

- More than two players. Not planned.
- Other mods next to Mistria Together. They are not synced. A mod that adds items, objects, places or shops must be on both PCs, or co-op does not start. The message then wrongly speaks of different game versions.
- A rule for the length of the day.
- macOS. Only Windows and Linux are supported.

## Not tested yet

| What | Where we stand |
|---|---|
| **Windows as the host** | Never tried on a real PC. |
| **The update on Windows** | Does not work in beta17 and older, see [Something gets stuck](#something-gets-stuck). Found on a Windows test system, never tried on a real PC. |
| Windows as the joining player | Tried on a real PC with some early betas, beta6 and beta15, nothing newer. |
| The fixes in beta7 to beta17 | Played in our lab, some only checked by automatic tests. On real PCs we had one evening with beta15 and did not check the fixes one by one. Nothing from beta16 or beta17 was tried there. |
| Late quest rewards | Played for quests turned in with a villager. Turning in by letter or at the board, festival quests and clothes as a reward were not tried. |
| Steam invitations | Used on real PCs in early betas, which showed problems. The fixes were only tested with a stand-in for Steam. |
| Slow or unstable internet | Not measured. Our lab only cuts the connection completely. |
| Long evenings on real PCs | Two hours passed in our lab. Not done on real PCs. |
| Short freezes | Earlier betas froze for a moment on real PCs. We fixed what we found, but have not measured again there. We never found the cause of a few longer ones (about 5 seconds). |
| Memory use | In long lab sessions the games used more and more memory. Most of it came from our test tools. A small growth from the mod is not ruled out. If the game gets slow after hours, restart it. |
| Quests | 96 of 374 were played in full by two players. For all but one of the rest, one quest of the same kind was played. |
| Steam Deck | Not tested. |
| Steam achievements | Unclear which of you gets them. |

## Found something else?

Tell us what you did, who was the host, and the version from the title screen: [open an issue](https://github.com/pbaetz99/mistria-together/issues). Issues are public, so leave out your invite code and personal data. Which files help is described in the [Beta guide](Beta.md#if-something-goes-wrong). For common problems see [Troubleshooting](Troubleshooting.md).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
