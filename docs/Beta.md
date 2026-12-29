[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · **Beta**

# The 1.0 beta

> **The beta is the only version on offer.** Current version: **1.0.0-beta17** (beta update 28, 28 December 2026), for **Fields of Mistria 1.0.9**. It is for testing: back up your saves first.

The co-op part runs **inside the game**. There is no extra program to start. The download is a [pre-release on GitHub](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel) that is updated in place; there is no "latest" release yet.

On this page: [How well is it tested?](#how-well-is-it-tested) · [What works today](#what-works-today) · [Switch to the beta](#switch-to-the-beta-once-by-hand) · [Game versions](#fields-of-mistria-109) · [Updates](#updates-in-the-beta) · [Known gaps](#known-gaps) · [Coming next](#coming-next-in-testing) · [Send us a report](#if-something-goes-wrong) · [Back to 5.5](#back-to-55)

## How well is it tested?

**Lab tests are not real-PC tests.** Our lab is two copies of the game on one Linux PC, with a stand-in for Steam. It finds most bugs, but it is not the same as two people on two computers over the internet.

| Where | What was done |
|---|---|
| **Lab**, beta17 | Two linked games ran for two hours under test scripts: 8 day changes, no differences between the two farms, no crashes. More rounds played most of the fixes one by one, with cut connections and farm copies. A farm saved with beta16 loaded without differences. |
| **Lab**, quests | 96 of 374 quests played in full by two players. For all but one of the rest, one quest of the same kind was played. |
| **Real PCs** | Some early betas, and one evening with **beta6** over Steam: a Linux host and a Windows player. Joining and playing worked. We also saw short freezes and farm differences; we fixed the causes we found, but have not checked again on real PCs. One evening with **beta15** over Steam, also a Linux host and a Windows player: it found the elevator crash that beta15.1 fixes, and that the stable bell and *Go there* did not work everywhere, which beta16 fixes. |
| **Not tried on real PCs yet** | Everything new in beta16 and beta17, the fixes in beta7 to beta15 one by one, Windows as the host, the automatic update on Windows, the fixes for Steam invitations, a two-hour session, delay over the internet. |

These docs use four words for the state of a feature:

| Status | Meaning |
|---|---|
| **Works** | Played with two linked games in our lab, mostly by test scripts. |
| **Works, lightly tested** | Automatic tests, one short run, or last played on an older version. |
| **Partly** | Works with a limit, and the limit is named. |
| **Not yet** | Not there. |

## What works today

The short version. [Features](Features.md) has every detail.

| Area | Status | Good to know |
|---|---|---|
| Shared farm: crops, trees, buildings, furniture, chests | Works | After a lost connection a few cases can still lose or double items, see [Known issues](Known-Issues.md). |
| Shared money, shipping bin, shops, lost and found | Works | One purse for both. |
| Farm animals and pets | Works | Played with a few animal kinds, not all. |
| Villagers the same on both screens | Works | |
| Story scenes together | Works | In a few scenes the second figure stands in an odd place. Heart scenes belong to one player. |
| Shared quests, request board, seals | Partly | A reward you missed while not connected comes at your next join. Not every way to turn in a quest was tried. |
| Mines together | Works | Shared floors, elevator, monsters, arena and loot. Ladders down wait for both of you. |
| Fishing and bugs together | Works | |
| Festivals together | Partly | The spring and harvest contests and the animal show work, against each other or as a team. Joining late on a festival day once ended on the title screen. The stand at the harvest festival was not played by two yet. |
| Hearts, dates and marriage with villagers, per player | Partly | Hearts and marriage work, and the date scenes ran. The date invitation, the reward and the photos were not checked. |
| Marry each other, wedding on both screens | Works | |
| Children who grow up and help | Works | Married players cannot choose the name yet. |
| Second house | Partly | It works. After moving out, the joining player's spouse can stand in a different house on each screen. |
| Cuddling in bed | Works, lightly tested | Off by default. |
| Emotes (B) | Works | No controller button yet. |
| Chat (T) | Works, lightly tested | |
| Lobby and farm rules | Works | |
| Steam invitations | Works, lightly tested | Early betas showed problems on real PCs. The fixes were only tried with our Steam stand-in. |
| Automatic update on Linux | Works | |
| Automatic update on Windows | Does not work yet | Downloads the update, but does not install it. [Install by hand](Updates.md). |
| Own pictures | Partly | Only the host's pictures are sent. Not played with two players on game 1.0.9. |
| Extension packages | Partly | Made for the older 5.5, not part of the beta download, not checked with beta17. See [Extension Kit](Extension-Kit.md). |

<img src="../screenshots/mine.png" alt="A player in the mines next to the ladder up" width="480">

<img src="../screenshots/children.png" alt="Inside the farmhouse with a crib next to the bed and the message Ellie was born" width="480">

## Switch to the beta (once, by hand)

Do this on **both PCs**, with the game **closed**. After that the beta updates itself on Linux. On Windows, install new versions by hand for now, see [Updates](Updates.md).

- **Windows:** unpack `Mistria-Together-Beta-Windows.zip`, double-click `Install-Beta.bat`.
- **Linux:** unpack `Mistria-Together-Beta-Linux.zip`, run `bash beta.sh on`, paste the launch option into Steam.

Every step is on the [Installation](Installation.md) page. It is the same if you come from an older beta or from 5.5.

## Fields of Mistria 1.0.9

- Beta17 is made for game **1.0.9**. It also accepts 1.0.8, but both players need the **same** game version.
- The official stable version 0.18.0 of the Mods of Mistria Installer cannot install mods on game 1.0.9 ([upstream issue](https://github.com/Garethp/Mods-of-Mistria-Installer/issues/250)). The official answer is version 0.19.0, which is still a beta. Until it is stable, our beta downloads **our own modified build** (0.18.0-mt.1, GPL-3.0).
- It is not the official installer. Please do not report its problems upstream. Source and changes: [pbaetz99/Mods-of-Mistria-Installer](https://github.com/pbaetz99/Mods-of-Mistria-Installer).

## Updates in the beta

The game looks for a new beta by itself, downloads it and shows **"Update ready"**. Both players need the same version, so update together. See [Updates](Updates.md).

## Known gaps

The full list, with what you can do about each problem, is on [Known issues](Known-Issues.md). What is planned is on the [Roadmap](Roadmap.md).

## Coming next (in testing)

The next beta will bring fixes for what the tests and your reports show. There is no fixed list yet. What has to happen before 1.0.0 is on the [Roadmap](Roadmap.md#before-100).

## If something goes wrong

1. Look at [Troubleshooting](Troubleshooting.md) and [Known issues](Known-Issues.md).
2. Still stuck? [Open an issue on GitHub](https://github.com/pbaetz99/mistria-together/issues) and say what happened, who was the host, and which system you use.
3. Close the game and add the files from [Which files to send](Troubleshooting.md#which-files-to-send). The game never sends anything to us by itself.

## Back to 5.5

5.5 was the version before 1.0. It is **outdated, no longer offered, and does not work on game 1.0.9**, so there is no way back to it. It does not play together with the beta either. Your saves stay, and the switch made a backup, see [Saves and backups](Saves-and-Backups.md). The history of 5.5 is in the [Changelog](Changelog.md#version-55-history).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
