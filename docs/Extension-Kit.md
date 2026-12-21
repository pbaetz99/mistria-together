[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

**Extension Kit:** **Overview** · [Studio](Extension-Kit-Studio.md) · [Reference](Extension-Kit-Reference.md)

# Extension Kit

The Extension Kit lets you build your own content for Mistria Together: new places, villagers, dialogues and quests. You do **not** need to program. You draw maps in Tiled, fill in tables, write dialogues as text, and run numbered helper files.

The result is an **extension package**: one `.zip` with data only. Both players install the same package and play it together.

> **Status: experimental.** The kit worked on the 5.5 line, which is outdated and no longer offered; it has not been checked against the beta. It is a test feature. The in-game switch is called *Extension (test)* and is off by default.
> The kit's tools, messages and full guide are currently **in German**. Labels in the game are English.
> The kit is a separate download and is not part of the normal release zips.

## What you can build today (5.5 line)

- **New places**, outdoors and indoors, drawn in Tiled, with doors and gates back and forth to the main game.
- **Villagers**: looks (your own sprites or a stand-in from the game), daily schedule, gifts they love or dislike, hearts, dialogues per heart level.
- **Dialogues** as plain text files, with rules for when which dialogue plays.
- **Quests** with stages, goals and rewards, started by dialogues, letters or the quest board.
- **Letters**, a **quest board**, **donation boxes**, **scenes** (scripted cutscenes), **shops** with opening hours.
- **Items**, food and recipes, **fish**, **lights**, **forageables**, **ore** and **monster spots** based on the game's monsters.
- **Map states**, for example a bridge that is broken first and repaired later.
- **Music** per place (from the game's own songs).

Everything is checked with one double-click before it goes into the game.

## What the kit cannot do (yet)

- **Change the main game.** An extension adds things next to it.
- **Own monster art or own music.** Monsters use the game's images, music uses the game's songs.
- **A portrait per mood.** One portrait per villager. The voice is that of the stand-in villager.
- **Program code.** A package is data only. Scripts and programs are refused when installing.
- **Play with different packages.** Both players need exactly the same package.
- **Load a save without its package.** A save made with an extension switched on needs that extension again.

All of these are planned for Mistria Together 1.0 (see [Planned for 1.0](#planned-for-10)).

## What you need

- A Windows PC (Linux works too, with the `.sh` files) with Fields of Mistria on Steam.
- **Mistria Together 5.5.3 or newer**, installed with Setup.
- **Python 3.11 or newer** (on Windows tick *Add python.exe to PATH* in the installer).
- **Tiled 1.11 or newer**, the free map editor.

The kit downloads nothing from the internet. You install Python and Tiled yourself.

Put the kit in a short path outside cloud folders, for example `C:\Mistria-Baukasten`. Windows allows only about 260 characters per path, and the game content is deeply nested.

## The four safety rules

1. You work in **one folder only**: `Meine-Erweiterung` ("My extension").
2. Your saves are **backed up before every install** into the game. The kit never deletes a save.
3. **Nothing is downloaded** from the internet.
4. **Game files stay on your PC.** Images and data pulled from your game never go into the package for your partner.

## The workflow

The kit has numbered helper files (`.bat` on Windows, `.sh` on Linux). Run them in this order the first time.

| File | What it does |
|---|---|
| `1-Einrichten` | Checks your PC and creates your work folder `Meine-Erweiterung`. All `[OK]` is good. |
| `2-Spielinhalte-holen` | Pulls tiles, a catalog of ids and lists from **your own game**. Takes a few minutes. Stays on your PC. |
| `3-Pruefen` | **Check.** Reads your files and lists what is missing or wrong, with file, line and what to do next. Changes nothing. |
| `4-Ausprobieren` | **Try it.** Checks, builds, backs up your saves, installs the package into the game with the mod loader and starts the game. |
| `5-Weitergeben` | **Share.** Checks, builds and packs one `.zip` for your partner. |
| `Erweiterung-vom-Partner-einbauen` | **Install a package from your partner.** Pick the `.zip` you received. |
| `6-Erweiterung-entfernen` | Takes the extension out of the game again (saves are backed up first; the package is moved aside, not deleted). |
| `7-Neu-anlegen` | Creates a new building block from a template: villager, item, quest, dialogue, scene, letter, outdoor place, indoor place. |
| `0-Tiled-oeffnen` | Opens your project in Tiled. |
| `8-Fehlerbericht` | Packs logs for a bug report. No saves; user name and home folder are blanked. |
| `9-Spielstaende` | Lists save backups and restores one. |

Prefer a browser window? The **[Studio](Extension-Kit-Studio.md)** does checking, creating, editing, building and exporting in one page.

## Try it in the game

1. Close Fields of Mistria completely and run `4-Ausprobieren`.
2. In the game, start a **new game named "Test"**. Never use your real farm: a save made with an extension needs that extension to load.
3. Open *Settings → Co-op* and switch on **Extension (test)**. In co-op the host decides.
4. Walk to the door or gate you placed. Your new place is behind it.

If the switch shows "Needs the extension package (see the guide).", the package is not installed. Run `4-Ausprobieren` again.

If installing fails, the kit puts the old state back. Your game stays as it was.

## Share with your partner: why both need the same package

1. You run `5-Weitergeben`. You get one file: `_weitergabe\Erweiterung-<name>-<id>.zip`.
2. Send that one file. Your partner does not unzip it.
3. Your partner runs `Erweiterung-vom-Partner-einbauen` and picks the file. They need the kit for this, but not Python skills.

Each package has an **identity**: its name, a count of places, items, objects and shops, and a **hash** over all tables plus a checksum of the whole package (images, maps, texts). Both games compare this identity when you connect.

- Same identity: you play together with the extension.
- Different identity (one side changed anything, or one side has no package): "Your mod or game version doesn't match …'s, so you can't play together. Install the same packages on both PCs."
- A package built for another kit version stays off: "The extension package was made for another kit version and stays off. Build it again with the current kit."

Why so strict? The world copy and live changes name places, items and objects. If one game does not know them, the shared world would break.

## What the shared .zip contains

- Only data: tables, texts, your own images and maps, a description file and a checksum list.
- **No programs** and **no images from the game**. Before packing, the kit compares every image with the game's images and refuses copies. Images are stripped to pure picture data (no hidden text or paths). Timestamps in the zip are fixed.

When installing a package from someone else, the kit checks strictly:
- only data files (`.bat`, `.ps1`, `.sh`, `.exe`, `.gml`, `.py` and similar are refused),
- at most 200 MB unpacked, at most 5000 entries, zip at most 204 MB, images at most 8192 × 8192 pixels,
- checksums must match, and the kit recalculates the identity itself,
- files only in the places the kit's own build would fill.

**Trust:** a package contains no programs, but its scenes, dialogues and tables can change both players' saves freely: gold, items, quests, relationships and world facts. Only install packages from people you trust. Your saves are backed up before installing.

## The example extension

The kit comes with an example (`Beispiel-Erweiterung`): a small place with villagers, dialogues, a quest line and a gate in town that opens during the example story. The same example package is installed with Mistria Together since 5.5.5 and stays off until you tick *Extension (test)*.

## Planned for 1.0

Mistria Together 1.0 plans a full **DLC builder**. None of this is available yet:

- **Studio with all areas**: places and doors, villagers with portrait grid and schedule timeline, dialogue trees, quest steps, scene timeline, items and shops, monsters, sound and music, testing and sharing.
- **Code layer (SDK)** for creators who can program, with frameworks for quests, scenes, villagers, mini-games, windows and menus, world state and tests. The host owns the state, so creators never write network code.
- **Own monster art and animations**, **own music and sound files**, **a portrait per mood** and own voices.
- **Package hand-over when joining**: the host offers the package, the partner confirms each new version once, then joins.
- **Safe loading without the package**: extension items and places are set aside and come back when the package is installed again.
- A proper in-game entry "DLC: <package name>" instead of the *Extension (test)* switch.

See [Roadmap](Roadmap.md).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
