[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · **Settings** · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Settings

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta13), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

All co-op settings are in the game: **Settings → Co-op** ("Play on one farm together."). Which rows you see depends on the **Farm** row: *Solo*, *Open my farm* (host) or *Join a farm* (partner).

Rows marked **Set by the host** can only be changed by the host. The partner sees them greyed out with the note "Set by the host. Only they can change these."

Changes are saved right away.

## Rows from top to bottom

| Row | Shown for | What it does | Default |
|---|---|---|---|
| **What's new** | Everyone | Opens the "What's new" window for this version again. | – |
| **Status** | Everyone | What the connection is doing right now, for example "On your farm with …", "Farm open, waiting for your partner" or a hint what to fix. See [Troubleshooting](Troubleshooting.md). | – |
| **Partner** | Host, partner | Your relationship with the other player: *Not together*, *Dating …*, *Engaged to …* or *Married to …*. | – |
| **Farm** | Everyone | How you play: *Solo*, *Open my farm* or *Join a farm*. | Solo |
| **Host's address** | Partner | The host's address for joining without Steam. While *Play over Steam* is ticked it shows *via Steam* and cannot be changed ("Address and port are not used over Steam."). | – |
| **Invite code** | Host, partner | The code both players need. The host tells it to the partner; the partner enters the host's code. Without a code the host's farm does not open. Up to 32 characters. | not set |
| **New invite code** | Host | Suggests a new strong code like `k7m2-q9xr-t4vw`. Confirm the popup to use it, Esc to keep the old one. | – |
| **Tip** | Host | Shown only for a weak code: "This code is easy to guess. Tap New invite code for a stronger one." Fewer than 10 characters, or fewer than 5 different ones, count as weak. | – |
| **Play over Steam** | Host, partner | Connect through Steam instead of address and port. The partner must be the host's Steam friend. | On |
| **Get Steam invites** | Solo | The same switch while you play solo: it lets Steam invitations reach you. | On |
| **Invite a Steam friend** | Host, with Steam | Opens your list of online Steam friends. Pick one to send an invitation. | – |
| **Show partner status** | Host, partner | The small dot with your partner's state in the corner of the screen. | On |
| **Extension (test)** | Everyone | Turns an installed extension package on. **Set by the host** in co-op. Greyed out with "Needs the extension package (see the guide)." when no package is installed. Notes: "Test only. Off by default." / "Test only: the host decides." | Off |
| **Sync villagers** | Host, partner | Villagers do the same on both screens. **Set by the host.** When off, each game moves its villagers on its own. | On |
| **Allow chests anywhere** | Host, partner | Lets players put new chests in more rooms than the game usually allows. **Set by the host.** | On |
| **Share recipes and cosmetics** | Host, partner | Recipes, clothes, animal and pet cosmetics, fur and songs are unlocked for both players. **Set by the host.** See [Shared unlocks](Features.md#shared-unlocks). | On |
| *Note* | Solo, partner | "A backup of your own farm is saved before you join." | – |
| **Port** | Everyone | The network port for play without Steam. For the partner with *Play over Steam* it shows *via Steam*. | 7777 |
| **Sync interval** | Everyone | How often the game sends changes, in frames (1 to 30). Lower is snappier, higher is lighter. Leave it unless asked. | 3 |
| **Custom title screen** | Everyone | The Mistria Together splash and artwork on the title. Applies the next time the title opens. | On |
| **Show "What's new" after updates** | Everyone | Shows the "What's new" window once after each update. The *What's new* row at the top works either way. | On |
| **Send diagnostic reports** | Everyone | "Error reports go to the host's PC to help fix bugs." Reports from the partner go only to the host's PC. | On |

**New in 5.5.9:** *Show "What's new" after updates* and *Send diagnostic reports* are rows in this tab. In 5.5.8 and earlier they exist only in the mod's settings file.

## Who sets what

| Set by the host (counts for both) | Your own (each player) |
|---|---|
| Sync villagers | Invite code, address, port |
| Allow chests anywhere | Play over Steam / Get Steam invites |
| Share recipes and cosmetics | Show partner status |
| Extension (test) | Sync interval |
| | Custom title screen |
| | Show "What's new" after updates |
| | Send diagnostic reports |

## Other places with settings

- The community mod loader's **Mod Configs** menu shows several of the same settings by name (*Host's address*, *Invite code*, *Play over Steam* and so on).
- A few rows exist only in the developers' test setup and are not shown in normal games.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
