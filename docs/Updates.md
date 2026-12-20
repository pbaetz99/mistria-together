[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Updates

> **Beta:** a 1.0 beta (1.0.0-beta7) is out for testing, with its own install steps. It is the only version that works with Fields of Mistria 1.0.9, which 5.5 does not. See [Beta](Beta.md). This page describes the stable 5.5 version.

Both players always need the **same version** of Mistria Together. This page explains how new versions reach you.

## Windows: automatic

The helper (`mt-relay.exe`) takes care of updates in the background.

1. **It looks for a new version.** About two minutes after it starts and then once an hour, it checks this project's [GitHub releases](https://github.com/pbaetz99/mistria-together/releases) (since 5.5.8). A host whose game has a newer version can also pass it on to the partner when they connect.
2. **It downloads and checks.** The update is a signed package. The helper only accepts it if the signature is right and the version is newer than the one you have. Anything else is thrown away.
3. **You see the progress in the game.** While playing: "Downloading update: N%" in steps of 10 %. On the title screen a line shows "Downloading update N%".
4. **It asks you to close the game.** When the update is ready: "Update ready. Close the game to install it before playing again. Takes about a minute." On the title: "Update ready, close the game" and, once per start, "Install the update first".
5. **It installs while the game is closed.** Wait about a minute after closing the game. The helper makes a backup of the old mod, installs the new one with the mod loader and restarts itself.
6. **Start the game again.** You see "Update installed. You now have version …" or the "What's new" window.

If something goes wrong, the helper puts the old version back: "The update did not work. Your old version is kept. Please send relay.log." See [Troubleshooting](Troubleshooting.md).

The update also brings the example extension package along (since 5.5.5). Extension packages you built yourself with the [Extension Kit](Extension-Kit.md) are left alone.

**Restart needed:** an update never changes a running game. Close the game when it asks you to.

## Linux: by hand

On Linux the helper does not install updates yet.

1. Download the newest `Mistria-Together-Linux.zip` from the [latest release](https://github.com/pbaetz99/mistria-together/releases/latest).
2. Unzip it and run `bash setup.sh` in that folder.
3. Start the game.

Automatic updates on Linux are planned for Mistria Together 1.0 (see [Roadmap](Roadmap.md)).

## After an update of Fields of Mistria

When Steam updates the game itself, the mod is usually gone. Run `Setup.bat` (Windows) or `bash setup.sh` (Linux) from your newest package again. It is safe to repeat. If the new game version is not supported yet, wait for the next Mistria Together update.

Fields of Mistria 1.0.9 (15 December 2026) is such a case for the stable 5.5: co-op does not work on it. Use the [1.0 beta](Beta.md), which does.

## Version lock

Since 5.5.8, two different versions do not play together:

- If the mod versions differ, the partner sees "Your mod or game version doesn't match …'s, so you can't play together. Install the same packages on both PCs." The session does not start, and the partner can keep playing alone.
- The same happens with different extension packages or different builds of the game.
- The helpers still talk to each other, so an update can still reach the partner.

Why so strict? Mixed versions can understand the shared world differently. A lock is better than a damaged save.

## Never backwards

- Setup never installs an older version over a newer one.
- The updater only accepts packages that are newer than the installed one.
- Always use the newest package from the release page.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
