<p align="center">
  <img src="assets/banner.jpg" alt="Mistria Together: two farmers sit by a lantern and look over their shared farm and the village at sunset" width="100%">
</p>

<h3 align="center">Play Fields of Mistria together. Two players, one farm, one village.</h3>

<p align="center">
  <a href="https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel"><img alt="Beta release" src="https://img.shields.io/github/v/release/pbaetz99/mistria-together?include_prereleases&display_name=release&label=beta&color=7a9e4b"></a>
  <img alt="Windows and Linux" src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux-8a6a4a">
  <img alt="Players: 2" src="https://img.shields.io/badge/players-2-d98a9b">
</p>

<p align="center">
  <a href="https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel"><b>Download the beta</b></a>
  &nbsp;·&nbsp; <a href="#install">How to install</a>
  &nbsp;·&nbsp; <a href="#faq">FAQ</a>
  &nbsp;·&nbsp; <a href="docs/Features.md">All features</a>
  &nbsp;·&nbsp; <a href="docs/Known-Issues.md">Known issues</a>
  &nbsp;·&nbsp; <a href="docs/Roadmap.md">Roadmap</a>
  &nbsp;·&nbsp; <a href="docs/README.md">Documentation</a>
</p>

---

Mistria Together is a co-op mod for **Fields of Mistria**. One player opens their farm, the other joins with their own character. You plant, fish, go down the mines, celebrate festivals and live the story together. You can even marry each other and raise children.

> [!WARNING]
> **This mod runs code on your computer.** Mistria Together is not just game data. Its loader and network part are native programs that run inside the game with the same rights as your user account, and they connect to the internet. Use it with care and at your own risk.
>
> - **Download it only from the official page:** <https://github.com/pbaetz99/mistria-together>. Do not use re-uploads, mirrors, "fixed" versions or files someone sends you in a chat. They can contain anything.
> - Only play with people you trust, and never post your invite code in public.
> - Back up your saves first.
> - You do not have to take our word for it: the source code is public and you can [build it yourself](docs/Building.md).

<p align="center">
  <img src="screenshots/two-screens.png" alt="The farmhouse in the morning on both players' screens: both players stand at the bed, the cat sits by the fire" width="100%">
  <br><sub>One farmhouse, seen on each player's screen.</sub>
</p>

> **This is a beta, for testing.** The current version is **1.0.0-beta17** for Fields of Mistria **1.0.9**.
> - Almost everything was tested in our lab: two games on one Linux PC. **That is not the same as two real PCs.**
> - A player on a real Windows PC has joined, last with beta15. **Windows as the host was never tried on a real PC.**
> - Both players need the same beta and the same game version.
> - **Back up your saves first.**

Mistria Together is an unofficial fan project. It is not made, endorsed or supported by NPC Studio. Each player needs their own copy of the game.

**Not connected to other projects with the same name.** This project is not affiliated with any other mod, website, server or group called "Mistria Together" or something similar. The only official source is <https://github.com/pbaetz99/mistria-together>.

## Highlights

<table>
<tr>
<td width="50%"><img src="screenshots/lobby.png" alt="Co-op lobby: the farm rules list, the partner's ready state and the note that an invite was sent"><br><b>Lobby and invitations.</b> Invite a Steam friend from the title screen. The host sets the farm rules.</td>
<td width="50%"><img src="screenshots/mine.png" alt="A player in the mines next to the ladder up"><br><b>One mine for both.</b> The same floor, rocks and monsters. Your loot is your own.</td>
</tr>
<tr>
<td><img src="screenshots/wedding.png" alt="Wedding scene: the two players stand at the altar with the villagers as guests"><br><b>Marry each other.</b> Ask out, propose, pick a day, and watch the wedding on both screens.</td>
<td><img src="screenshots/wedding-party.png" alt="Wedding party: the two players sit side by side at the table with hearts above them, the villagers around them"><br><b>The whole village celebrates.</b> Or each of you marries a villager instead.</td>
</tr>
<tr>
<td><img src="screenshots/children.png" alt="Inside the farmhouse with a crib next to the bed and the message Ellie was born"><br><b>Raise children.</b> They grow up, walk with you and help on the farm.</td>
<td><img src="screenshots/sleeping-together.png" alt="Both players lie in the farmhouse bed next to each other, a cat sleeps on the rug"><br><b>End the day together.</b> The night starts when you are both in bed. You wake up together.</td>
</tr>
<tr>
<td><img src="screenshots/map-places.png" alt="The map with a dropdown list of all places: farm, home, clinic, inn, general store and more"><br><b>A better map.</b> Pick a place from the list, see your partner and your quest goals.</td>
<td><img src="screenshots/update-ready.png" alt="Title screen with the window Update ready and the buttons Later and Update now"><br><b>Updates itself on Linux.</b> New betas download in the background, signed and checked. On Windows you install them by hand for now.</td>
</tr>
</table>

## All features at a glance

Details, who decides what, and how well each part is tested: **[Features](docs/Features.md)**.

| Area | What you share |
|---|---|
| **Farm** | Fields, harvest, trees, buildings, furniture, house upgrades, a second house for the joining player |
| **Items** | Chests, sort chest, crafting from chests, throwing items to each other, recipes and cosmetics |
| **Money** | One purse, one shipping bin, the same shops, one lost and found |
| **Animals** | Farm animals, feeding, breeding, each other's pets |
| **Nature** | The same fish, bugs, wild plants and dig sites, the beach fish trap |
| **Mines** | The same floors, monsters and rocks, fighting side by side |
| **Village** | The same villagers in the same places. Own hearts and romance for each player |
| **Story** | Scenes wait for both of you. Shared quests, request board, museum, seals |
| **Festivals** | Contests against each other or as a team, the animal show |
| **The two of you** | Dating, wedding, daily gifts, children who grow up |
| **Every day** | One clock, sleeping and waking up together, pause for both, same weather |
| **Talking** | Emotes (key B), chat (key T), names on the map |
| **Farm rules** | 17 rules for the host, saved with the farm |
| **Safety** | Backups before you start, catch-up after a lost connection, updates that undo themselves if they fail |

## What does not work yet

The most important points. The full list with workarounds: **[Known issues](docs/Known-Issues.md)**.

1. **Chests in the inn or in villagers' houses:** if one stands where a villager has to walk in a story scene, the game closes for both of you. Keep chests out of there for now. *A fix is in work.*
2. **Updates on Windows** are downloaded but not installed in beta17 and older. Run `Install-Beta.bat` from the newest package by hand. *A fix is in work.*
3. **Windows as the host** was never tried on a real PC.
4. **Clearing while disconnected:** a dig site, rock or barrel that you both clear can give its items twice.
5. **Building while disconnected:** on the same spot only the host's building stays. The joining player gets the cost back, but not animals and furniture.
6. **Not everything was played with two players:** 96 of 374 quests in full, and parts of the festivals are still open.

## What is planned

No dates, on purpose. More on the **[Roadmap](docs/Roadmap.md)**.

- **Next betas:** fixes for what the tests and your reports show.
- **Before 1.0.0:** no new features, only fixes, and a full test on two real PCs with Linux and Windows.
- **After 1.0.0:** a bigger family life (birth scene, names, a room for each child, village life), romance scenes for the two of you, support for other mods.

## Latest changes

**1.0.0-beta17:**

- Selling the same animal at the same moment pays once, and a sold animal stays gone.
- A building site has one result when you both click at once. Material and blueprint come back only once.
- The joining player gets the stamina potions of town ranks the farm reached earlier.
- The spring festival crown comes to each of you.
- *Continue* stays in the co-op lobby after the host played the farm alone.

Two linked games ran for two hours under test scripts: 8 day changes, no differences between the two farms, no crashes. This was in our lab, not on real PCs. All versions: **[Changelog](docs/Changelog.md)**.

## Install

**Before you start:** you both own Fields of Mistria on Steam, have started it once, and closed it again. Make a copy of your saves folder.

### Windows
1. Download `Mistria-Together-Beta-Windows.zip` from the [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel).
2. Unpack it fully (right-click, *Extract all*).
3. Double-click `Install-Beta.bat`. If Windows asks whether the file may run, choose *Run anyway*.
4. Start the game through Steam. The title shows *v1.0.0-beta17* and a *Co-op* button.

### Linux
1. Download `Mistria-Together-Beta-Linux.zip` from the [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel).
2. Unzip it and run `bash beta.sh on` in that folder.
3. Paste the launch option it prints into Steam (*Properties*, *General*, *Launch options*), then start the game.

### Play
1. **Host:** *Co-op → Open my farm*, then invite a Steam friend.
2. **Partner:** click *Join* in the window that pops up, then *I'm ready*.
3. **Host:** *Start game*, and pick the farm.

Without the script: [install, update and remove by hand](docs/Manual-Install.md), also how to [turn automatic updates off](docs/Manual-Install.md#turn-automatic-updates-off). Compile it yourself: [Build it yourself](docs/Building.md).

More help: [Installation](docs/Installation.md), [Playing together](docs/Playing-Together.md), [Troubleshooting](docs/Troubleshooting.md).

The beta downloads its own build of the mod installer (0.18.0-mt.1), because the official stable release (0.18.0) does not work with game 1.0.9. Please do not report its problems to the official project ([source](https://github.com/pbaetz99/Mods-of-Mistria-Installer)).

## FAQ

<details>
<summary><b>Do both players need the mod?</b></summary>

Yes, and the same version. The beta updates itself on Linux. On Windows you [install new versions by hand](docs/Updates.md) for now. If the versions differ, the game tells you.
</details>

<details>
<summary><b>Whose save is used?</b></summary>

The host's. The farm is saved on the host's PC. When you join over Steam, your character is kept there too, with your bag, skills and hearts.
</details>

<details>
<summary><b>Can the joining player play the shared farm alone?</b></summary>

No. The shared farm lives with the host. The host can play it alone.
</details>

<details>
<summary><b>Can we play without Steam?</b></summary>

Yes, by address, on a home network or a VPN. The host has to set *Who can join* to *Code (Steam or address)*. Your character is then not kept in the host's save, so Steam is the better way.
</details>

<details>
<summary><b>What happens when the connection drops?</b></summary>

You can both keep playing, and the farm catches up when the connection is back. After about a minute the joining player goes back to the title and joins again. Until then the joining player cannot open chests. Keep your things in your bag, and leave buildings and quests alone until you are both back.
</details>

<details>
<summary><b>The game updated and the mod is gone. What now?</b></summary>

Close the game. If there is a newer beta, download it and run its installer. If you already have the newest one, the installer needs one extra step first: see [After a game update](docs/Updates.md#after-an-update-of-fields-of-mistria). If the new game version is not supported yet, wait for the next beta.
</details>

<details>
<summary><b>What does "Send diagnostic reports" do?</b></summary>

When something goes wrong, a short error report goes from the joining player's PC to the host's PC, never to anyone else. You are asked first, and you can switch it off under *Settings → Co-op*.
</details>

<details>
<summary><b>Is it safe?</b></summary>

It runs native code on your PC with your user's rights, so treat it like any other program: use it with care, and download it only from this page, never from re-uploads. Updates are signed, and the mod only installs packages with the right signature. You can also [build it yourself](docs/Building.md).
</details>

<details>
<summary><b>Was AI used?</b></summary>

Yes. Claude (AI) was used as a coding assistant.
</details>

More answers: [FAQ](docs/FAQ.md).

## Source code

The source of the mod is public in this repository under the GPL-3.0 (see [LICENSE](LICENSE)):

- [`mod/`](mod/): the mod itself (GML, its own tables and texts, title art), shipped as `Multiplayer/` in the zips.
- [`tools/`](tools/): the installer scripts for Linux and Windows, the own-pictures builder and `package.sh`, which builds the release zips.
- [`native/`](native/): the C code of the native files (`libmpnet.so`, `libmpshim.so`, `mpnet.dll`, `steam_api64.dll`): network part, update check with signature, installer step and the loaders. Build steps and how to compare your build with a release: [native/BUILD.md](native/BUILD.md).

How to build the release zips, and what is left out: [SOURCE.md](SOURCE.md). Game text, game assets and game code belong to NPC Studio and are not included.

## Documentation

| For players | For creators and the curious |
|---|---|
| [Features](docs/Features.md) | [How it works](docs/How-It-Works.md) |
| [Known issues](docs/Known-Issues.md) | [Extension Kit](docs/Extension-Kit.md) (experimental) |
| [Installation](docs/Installation.md) and [install by hand](docs/Manual-Install.md) | [Extension Kit Studio](docs/Extension-Kit-Studio.md) |
| [Playing together](docs/Playing-Together.md) | [Extension Kit reference](docs/Extension-Kit-Reference.md) |
| [Settings](docs/Settings.md) | [Build from source](SOURCE.md) |
| [Updates](docs/Updates.md) | [Changelog](docs/Changelog.md) |
| [Saves and backups](docs/Saves-and-Backups.md) | [Roadmap](docs/Roadmap.md) |
| [Troubleshooting](docs/Troubleshooting.md) and [FAQ](docs/FAQ.md) | [Beta guide](docs/Beta.md) |

Found a problem? [Open an issue](https://github.com/pbaetz99/mistria-together/issues).

<p align="center">
  <img src="assets/logo.png" alt="Mistria Together logo" width="360">
</p>

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio or with any other project of the same or a similar name. Banner and logo were made for Mistria Together. Screenshots show Fields of Mistria, © NPC Studio.</sub>
