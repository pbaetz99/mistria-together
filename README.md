<p align="center">
  <img src="assets/banner.jpg" alt="Mistria Together: two farmers sit by a lantern and look over their shared farm and the village at sunset" width="100%">
</p>

<h3 align="center">Play Fields of Mistria together. Two players, one farm, one village.</h3>

<p align="center">
  <a href="https://github.com/pbaetz99/mistria-together/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/pbaetz99/mistria-together?label=latest&color=7a9e4b"></a>
  <img alt="Windows and Linux" src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux-8a6a4a">
  <img alt="Players: 2" src="https://img.shields.io/badge/players-2-d98a9b">
</p>

<p align="center">
  <a href="https://github.com/pbaetz99/mistria-together/releases/latest"><b>Download the latest version</b></a>
  &nbsp;·&nbsp; <a href="#install">How to install</a>
  &nbsp;·&nbsp; <a href="#faq">FAQ</a>
  &nbsp;·&nbsp; <a href="docs/README.md">Full documentation</a>
  &nbsp;·&nbsp; <a href="docs/Roadmap.md">Roadmap</a>
  &nbsp;·&nbsp; <a href="docs/Beta.md">Beta 1.0</a>
</p>

---

Mistria Together is a co-op mod for **Fields of Mistria**. One player opens their farm, the other joins with their own character. You plant, fish, shop, go to festivals and watch the story together, in one shared world.

> **Game update 1.0.9 (15 December 2026):** the stable Mistria Together 5.5 does not work on Fields of Mistria 1.0.9, so co-op is missing after the update. The official mod installer cannot install mods on 1.0.9 ([upstream issue](https://github.com/Garethp/Mods-of-Mistria-Installer/issues/250)). **The [1.0 beta](docs/Beta.md) (1.0.0-beta8) works with game 1.0.9.** Both players switch to it and use the same game version. Back up your saves first.

It is an unofficial fan project. It is not made, endorsed or supported by NPC Studio. Each player needs their own copy of the game.

## Highlights

What Mistria Together adds to the base game. Items marked **Beta** are in the [1.0 beta](docs/Beta.md) only; the stable 5.5 release does not have them.

<table>
<tr>
<td width="50%"><img src="screenshots/lobby.png" alt="Co-op lobby: the farm rules list, the partner's ready state and the note that an invite was sent"><br><b>Lobby and invites</b> (Beta). Invite your partner from the title screen, both press <i>I'm ready</i>, the host sets the farm rules.</td>
<td width="50%"><img src="screenshots/self-update.png" alt="Title screen message: new version downloaded, it installs by itself when you close the game and start it again"><br><b>Updates itself</b> (Beta). A new beta downloads in the background and installs on the next start.</td>
</tr>
<tr>
<td><img src="screenshots/romance.png" alt="The player stands at the manor door with the prompt Kiss shown"><br><b>Romance for each player.</b> Every player builds their own hearts and dates with the villagers.</td>
<td><img src="screenshots/wedding.png" alt="Wedding scene at the chapel: the two players stand at the altar with the villagers as guests"><br><b>Marry each other</b> (Beta), with the full wedding scene for both players.</td>
</tr>
<tr>
<td><img src="screenshots/children.png" alt="Inside the farmhouse with a crib next to the bed and the message Ellie was born"><br><b>Children</b> (Beta). Raise a family together in the shared house.</td>
<td><img src="screenshots/mine.png" alt="A player in the mines next to the ladder up"><br><b>Mine together</b> (Beta). Both players explore the mines in the same world.</td>
</tr>
<tr>
<td><img src="screenshots/map-places.png" alt="The map with a dropdown list of all places: farm, home, clinic, inn, general store and more"><br><b>Places list on the map</b> (Beta). Pick any place from a list to turn the map to it. The picture shows the dropdown of the next beta; Beta 2 has the list as a side panel.</td>
<td><b>Also new for co-op:</b> one shared farm and village, villagers, animals and pets in sync on both screens, shared museum, fish traps and shrine, sort chests, sleeping and pausing together.<br><br><b>Coming soon:</b> a second house for the joining player, a folder for custom sprites, festivals played competitively or as a team.</td>
</tr>
</table>

## Features

### Play together
- **One shared farm.** The host's save is the world. The partner joins with their own character, tools and inventory.
- **Join through Steam.** Invite a Steam friend from the Co-op menu. They click *Join* in the window that pops up. A direct address and join code work too (LAN or VPN).
- **See each other.** Smooth movement, a name plate over your partner, and their marker on the map.
- **Pets and farm animals for both.** You see each other's pets and can pet them. Animals walk the same paths on both screens.

### One world, not two copies
- **Crops, chests, buildings and animals stay in sync.** The host's game decides, so nothing is counted twice.
- **Villagers walk the same routes** and stand in the same spots for both players.
- **Story scenes play together.** If one player is busy, the other sees *Waiting for…* instead of starting alone. Missed reward scenes play later.
- **Museum, fish traps and shrine offerings are shared.**
- **Recipes and cosmetics are unlocked for both.** The host can switch this off.
- **Sort chest.** Make any chest a sort chest: close it and its items move to the matching chests.

### Fair for both players
- **Your own hearts.** Each player builds their own friendships with the villagers.
- **Your own learning.** Personal quests and spells count for the player who earns them.
- **Sleep and wake together.** The day ends when both are in bed. The next morning starts for both at once.
- **Pause stops time for both**, and both can still walk.
- **A chest your partner has open is busy for you**, so items never vanish when you both fill it.

### Easy to live with
- **Automatic updates on Windows.** New versions download in the background, signed and checked. Progress shows in the game. On Linux, download the new zip and run `setup.sh` again.
- **No version mix-ups.** Two different mod versions refuse to play together and tell you why, instead of breaking your save.
- **Settings in the game.** Everything is under *Settings → Co-op*.
- **Its own title screen**, with a "What's new" window after each update.

<p align="center">
  <img src="assets/logo.png" alt="Mistria Together logo" width="420">
</p>

## Beta: Mistria Together 1.0

A **beta of Mistria Together 1.0** (now **1.0.0-beta8**) is out for testing and is the version that works with Fields of Mistria 1.0.9: no extra helper program, a lobby on the title screen, farm rules for the host, romance per player, marriage between the players, children, mines together, and updates that install themselves. It is a [pre-release](https://github.com/pbaetz99/mistria-together/releases?q=beta&expanded=true), never "latest", and does not play with 5.5. It downloads its own modified build of the mod installer (0.18.0-mt.1, not the official one; [source](https://github.com/pbaetz99/Mods-of-Mistria-Installer)). The beta was tested on Linux with two players, and a beta6 player joined from a real Windows PC; Windows as the host has not been tested on a real PC yet. Back up your saves first. How to switch and back: **[Beta guide](docs/Beta.md)**.

### New in beta8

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

## Install

The steps below install the stable version (5.5). It does not work on Fields of Mistria 1.0.9; for that game version, use the [beta](docs/Beta.md).

**Before you start:** both players own Fields of Mistria on Steam, have started it once, and closed it again. Make a copy of your saves folder, just in case.

### Windows
1. Download `Mistria-Together-Windows.zip` from the [latest release](https://github.com/pbaetz99/mistria-together/releases/latest).
2. Unzip it to any folder.
3. Double-click `Setup.bat`. It installs the mod loader, the mod and a small background helper that carries the connection.
4. Start the game. The title screen now says *Mistria Together* and has a *Co-op* button.

### Linux
1. Download `Mistria-Together-Linux.zip` from the [latest release](https://github.com/pbaetz99/mistria-together/releases/latest).
2. Unzip it and run `bash setup.sh` in that folder.
3. Start the game.

### Play
1. **Host:** *Co-op → Open my farm*, then *Invite a Steam friend*.
2. **Partner:** accept the invitation in Steam, then click *Join* in the game.
3. The host's farm loads for both. Have fun.

To remove everything, run `Uninstall.bat` (Windows) or `uninstall.sh` (Linux). Your saves stay.

## FAQ

<details>
<summary><b>Do both players need the mod?</b></summary>

Yes, and the same version. On Windows updates arrive on their own; on Linux, install the new zip. If the versions differ, the game tells you who needs to update.
</details>

<details>
<summary><b>Whose save is used?</b></summary>

The host's. Progress in the world is saved on the host's PC. The partner keeps their own character, and a copy of the shared farm is kept on their side as a backup.
</details>

<details>
<summary><b>Can the partner keep playing the shared farm alone?</b></summary>

Not on purpose. The shared farm lives with the host. Progress made alone on the partner's copy is replaced the next time they join.
</details>

<details>
<summary><b>The game updated and the mod is gone. What now?</b></summary>

Run `Setup.bat` or `setup.sh` again. If the new game version is not supported yet, wait for the next Mistria Together update. Game 1.0.9 is such a case for 5.5: use the [1.0 beta](docs/Beta.md).
</details>

<details>
<summary><b>What does "Send diagnostic reports" do?</b></summary>

When something goes wrong, a short error report goes from the partner's PC to the host's PC, never to anyone else. It helps fix bugs. You can switch it off under *Settings → Co-op*.
</details>

<details>
<summary><b>Is it safe?</b></summary>

Updates are signed, and the helper only installs packages with the right signature. Like every game mod, the mod runs with your user's rights. Only install mods from sources you trust.
</details>

## Source code

The source of the mod is public in this repository under the GPL-3.0 (see [LICENSE](LICENSE)):

- [`mod/`](mod/): the mod itself (GML, its own tables and texts, title art), shipped as `Multiplayer/` in the zips.
- [`tools/`](tools/): the installer scripts for Linux and Windows, the own-pictures builder and `package.sh`, which builds the release zips.
- [`native/`](native/): the C code of the native files (`libmpnet.so`, `libmpshim.so`, `mpnet.dll`, `steam_api64.dll`): network part, update check with signature, installer step and the loaders. Build steps and how to compare your build with a release: [native/BUILD.md](native/BUILD.md).

How to build the release zips, and what is left out: [SOURCE.md](SOURCE.md). Game text, game assets and game code belong to NPC Studio and are not included.

## Documentation

Everything in detail lives in [docs](docs/README.md):

- [Features](docs/Features.md): every feature, who decides it, and its limits.
- [Playing together](docs/Playing-Together.md), [Settings](docs/Settings.md), [Updates](docs/Updates.md), [Saves and backups](docs/Saves-and-Backups.md).
- [Troubleshooting](docs/Troubleshooting.md) and the long [FAQ](docs/FAQ.md).
- [Extension Kit](docs/Extension-Kit.md): build your own content packs, with the [Studio](docs/Extension-Kit-Studio.md) and the [reference](docs/Extension-Kit-Reference.md).
- [How it works](docs/How-It-Works.md), [Roadmap](docs/Roadmap.md) and [Changelog](docs/Changelog.md).
- [Beta guide](docs/Beta.md): the 1.0 beta, switching to it and back, its updates and rules.

## Good to know

- Two players. More are not planned for now.
- 5.5 was tested on Windows and Linux with the Steam version of the game. The beta on game 1.0.9 was tested on Linux, in a Windows test machine, and with a joining player on a real Windows PC.
- No game files are included or changed on disk. The mod is applied through the community mod loader.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio. Art on this page was made for Mistria Together.</sub>
