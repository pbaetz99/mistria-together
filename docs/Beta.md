[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · **Beta**

# Beta: Mistria Together 1.0

> **Beta, for testing only.** Everything on this page is about the **1.0 beta** (now **1.0.0-beta12**). The beta is the only version on offer. Version 5.5 is outdated and no longer available; the rest of these docs were written for 5.5 and still apply except for downloads, helper program and version numbers.

The 1.0 beta runs the co-op part **inside the game**: no separate helper program. It is a [pre-release on GitHub](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel); there is no "latest" release.

## Fields of Mistria 1.0.9

Fields of Mistria was updated to **1.0.9** on 15 December 2026. **Mistria Together 5.5.15 and the betas up to 1.0.0-beta4 do not work on game 1.0.9**: the official Mods of Mistria Installer 0.18.0 cannot install mods on it ([upstream issue](https://github.com/Garethp/Mods-of-Mistria-Installer/issues/250)). If co-op is gone since the game update, that is why.

**1.0.0-beta12 works with game 1.0.9.** What to do:
- Both players switch to the beta (below) and have the **same game version**.
- The beta downloads its own, modified build of the installer (0.18.0-mt.1, GPL-3.0). It is **not** the official installer, so do not report its problems upstream. Source and changes: [pbaetz99/Mods-of-Mistria-Installer](https://github.com/pbaetz99/Mods-of-Mistria-Installer). A fix for the official installer was offered upstream as [pull request 251](https://github.com/Garethp/Mods-of-Mistria-Installer/pull/251).
- 5.5 is no longer offered and does not work on game 1.0.9; without the beta the game runs normally, but without the mod.

**How well is it tested?** Beta12 passed all automatic tests; the two-hour two-player lab run passed too (no differences, no crashes). The package was built and checked on Linux; nothing was tried on real PCs. Most of the beta was tested on Linux with two players on game 1.0.9. With beta6, a player joined from a real Windows PC; Windows as the host has not been tested on a real PC yet. The fixes in beta7 to beta12 were not yet tried on real PCs. Back up your saves first (the switch makes a backup too). Own wardrobe pictures work again on 1.0.9, but are little tested.

**Before you switch**
- Both players switch together. **Beta and 5.5 do not play with each other.** Both need the same beta version.
- Back up your saves. The switch also makes its own backup.
- 5.5 is outdated and no longer available (see "Back to 5.5" below).

## Switch to the beta (once, by hand)

Do this with the game **closed**, from 5.5 or from an older beta. After this, the beta updates itself.

### Windows
1. Download `Mistria-Together-Beta-Windows.zip` from the [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel).
2. Unpack it fully (right-click → *Extract all*). Do not start anything from inside the zip.
3. Double-click `Install-Beta.bat` (up to beta10 it was called `Beta-Einschalten.bat`). If Windows asks whether the file may run, choose *Run anyway*.
4. Wait for "Beta … is on", then press a key.
5. Start the game through Steam. The title shows **v1.0.0-beta12**. A read-only log window opens next to the game; closing it does not close the game.

### Linux
1. Download `Mistria-Together-Beta-Linux.zip` from the [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel).
2. Unpack it with `unzip` and run `bash beta.sh on` in that folder.
3. Coming from 5.5: the script prints a launch option. In Steam: right-click Fields of Mistria → *Properties* → *General* → *Launch options*, paste it. Coming from an older beta, the launch option is already there.
4. Start the game through Steam. The title shows **v1.0.0-beta12**.

Check on Linux at any time: `bash beta.sh status`.

## Back to 5.5

5.5 is outdated and no longer offered, and it does not work on game 1.0.9. Since beta10 the zip no longer contains the old 5.5 package (`zurueck/`) or `Beta-Ausschalten.bat`, so there is no way back to 5.5.

Backups made by the switch are in the Mistria Together data folder under `backups/` (`vor-beta-…`, `vor-55-…`, `vor-update-…`; "vor" means "before"). With the game closed, `bash beta.sh restore <time>` (Linux) or `powershell -ExecutionPolicy Bypass -File Beta.ps1 -Action Restore -Stamp <time>` (Windows, in the unpacked folder) brings back the saves of such a backup. The switch keeps the newest three of its own backups and never touches other backups.

## Updates in the beta

<img src="../screenshots/self-update.png" alt="Title screen message: new version downloaded, it installs by itself when you close the game and start it again" width="480">

From 1.0.0-beta2 on, the beta updates itself:
1. About 20 seconds after the game starts, it looks for a newer beta on GitHub (a fixed pre-release called `beta-channel`). The package is signed; anything with a wrong signature, another channel or an older version is thrown away.
2. When it is downloaded, the game says **"Update ready, restart the game"**.
3. Close the game and start it again.
   - **Linux:** the update installs at the next start, before the game window appears (usually under a minute). Do not start the game a second time meanwhile.
   - **Windows:** the update installs right after you close the game. Wait about a minute before starting again.
4. If the game then fails to start properly twice, the previous version comes back by itself and that update is not tried again.

The beta never switches you to 5.5 on its own, and 5.5 never installs a beta.

## Lobby, invites and who may join

<img src="../screenshots/lobby.png" alt="Co-op lobby: the farm rules list, the partner's ready state and the note that an invite was sent" width="480">

- **Host:** title screen → *Co-op* → *Open my farm*. The lobby shows you, your partner with **Ready** / **Not ready**, and the farm rules. *Start game* unlocks when your partner is ready (or nobody is there); then choose Continue, New or Load.
- **Options** in the lobby: *Farm rules*, *Invite a Steam friend*, *Remove* (sends the guest away; with "invite only" they need a new invitation), *New invite code*.
- **Partner:** accept the Steam invitation, or *Co-op* → *Join a farm* and enter the code. The invitation window ("Join …'s farm?") also appears on the title screen. In the lobby press *I'm ready*. The host's rules are shown read-only; a note appears when they change.
- **Who may join** (host rule *Join*): *invite* (default for new hosts: only people you invited), *friends* (Steam friends with the code), *code* (anyone with the code, also by address on a LAN or VPN).
- Reports to the developer go out only if you agree (asked once, the first time you start co-op).

## Farm rules (host)

Set in the lobby (*Options* → *Farm rules*) or in *Settings → Co-op*. The partner sees them, marked "Set by the host". Rules are saved with the host's farm, so each farm keeps its own.

| Rule | Values | What it does |
|---|---|---|
| Pause | any / host | *any*: every Esc menu stops the clock for both. *host*: only the host's menus stop it. |
| Wait in scenes | on / off | Off: a shared story scene starts for whoever is there. |
| Scene travel offer | on / off | Off: only a hint, no offer to travel to a scene. |
| Rest in bed while waiting | on / off | Lying in bed while waiting for the other restores energy and health. |
| Hearts | own / shared | For **new** farms: each player earns their own hearts and romance, or everything is shared as in 5.5. Fixed once the farm runs. |
| Cuddling in bed | on / off (default off) | Married players can cuddle up at night if both say yes. |
| Festival mode | competitive / team | Saved already; festivals together come in a later beta. |

Chest locking, waking up together and cooking time stay fixed: switching them off would lose or double items.

## Romance, marriage, divorce, children

<img src="../screenshots/wedding.png" alt="Wedding scene at the chapel: the two players stand at the altar with the villagers as guests" width="480">

<img src="../screenshots/children.png" alt="Inside the farmhouse with a crib next to the bed and the message Ellie was born" width="480">

- **Per player** (hearts rule *own*): dates, engagement and marriage with villagers are yours. You cannot date, propose to or marry your partner's date, fiancé(e) or spouse; the game shows a short hint. Both spouses can live in the farmhouse.
- **Marry each other:** ask out, propose and marry as with villagers. A player who is engaged or married to a villager cannot also marry the partner, and the other way round.
- **End an engagement or divorce** (both kinds): *Settings → Co-op* → *End engagement* / *Divorce*, with a question first. Between players the host decides; a host can also divorce a partner who is away, the partner gets it on the next join. Children stay.
- **Children:** with a villager spouse as in the game, per player. Married players can ask for a child in *Settings → Co-op* (carried by you, by your partner, or the stork); the other says yes or no. The child is born after 13 days and belongs to both. At most two children.

## Also new in the beta

<img src="../screenshots/mine.png" alt="A player in the mines next to the ladder up" width="480">

<img src="../screenshots/map-places.png" alt="The map with a dropdown list of all places: farm, home, clinic, inn, general store and more" width="480">

- **Mines together:** the same floor for both, go down the ladder together, shared rocks and monsters, loot per player.
- **Bugs and fish** in the same room are the same for both.
- **The world follows the host:** shop stock, the inn, gossip, story props, the renown reward (once per farm) and the lost and found.
- **Your partner's character** shows tools, spells, mount, effects and what she carries. Scenes have a spot for the second player.
- **Places list on the map:** pick a place from a list and the map turns to its page and points at it. Beta 2 shows the list as a side panel; the picture shows the dropdown planned for the next beta.
- **Nothing lost or doubled** with chests, the sort chest, farm animals, the fish trap and picking up items, also after a connection drop.

- **Children grow up:** with care from either parent, from baby to adult. They walk along, bring you things and help on the farm (water, animals, harvest, forage, wood, stone); you can change their clothes. The host can switch this off in the farm rules.

## Known gaps

- Festivals together are not in the beta yet.
- On the wedding day some farm entries can differ between the two screens until the next day.
- If both players pick the same crop at the same moment, the yield can very rarely come twice.
- Finish farm buildings only while you are connected, and one after the other. If both players finish one in the very same moment or while the connection is down, the joining player's building and its material are gone.
- If the joining player finishes a building while the connection is down, the host can be stuck on "Waiting for partner" after reconnecting. Restart the joining player's game; building and chest contents stay.
- If the connection drops while both have goods in the shipping bin and you both sleep apart, those goods are paid twice.
- When your child is born, a click next to the naming window closes it without a name and the scene never ends. Always click inside the window and type a name.
- Goods the joining player puts in the shipping bin after the host went to sleep are sold one night later. Nothing is lost.
- In one story scene (the second part of breaking the ruins seal) the second figure stands right behind the other player.
- If you both had a romance with the same villager and joining gives it to the host, a child that is on the way could crash the game on the birth morning. We only saw this in the code, not in a test.
- The picture can freeze for a few seconds. In our tests both games froze at the same time (longest: 15 s). The cause is not known yet.
- After three wrong join codes, restart the game before you try the right one.
- Own wardrobe pictures work again on game 1.0.9, but are little tested.
- Windows: joining from a real Windows PC works (beta6). Hosting from a real Windows PC and the update on Windows are not tested yet.
- If a player is not connected when the partner turns in a quest or breaks a seal, that player does not get the reward item later.
- In earlier test runs the farm sometimes repaired a small part of itself when nothing visible differed. The cause is not known yet.
- The very first join can wait up to 20 seconds without a world; if it gives up, join again.
- Windows: the switch only accepts the known `steam_api64.dll` of the current game build. After a game update, run `Install-Beta.bat` again; another build stops the switch without changes.
- Windows: Defender or Smart App Control may ask once about the beta files.
- More gaps are listed in the release notes of each beta.

## If something goes wrong

Close the game, then send these files (Linux: `~/.local/share/FieldsOfMistria/`, Windows: `%LOCALAPPDATA%\FieldsOfMistria`):
`momi_mp/shim.log`, `momi_mp/shim_state`, `momi_mp/mp_status.json`, `momi_mp/update/install-log.txt` (if there) and `mod_data/mistria_together/logs/mistria_together.log`. On Linux, `bash beta.sh status` shows the state of the switch.
