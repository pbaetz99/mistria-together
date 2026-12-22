[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Updates

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta10), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

Both players always need the **same version** of Mistria Together. This page explains how new versions reach you.

## The beta updates itself

New betas come from the fixed [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel) on GitHub. The game looks for one shortly after it starts. The update is a signed package; anything with a wrong signature or an older version is thrown away. When it is downloaded the game says "Update ready, restart the game"; close the game and start it again. Details, and what happens if an update fails: [Beta guide](Beta.md#updates-in-the-beta).

Version 5.5 had a helper program that did this on Windows only. 5.5 is outdated and no longer offered.

## After an update of Fields of Mistria

When Steam updates the game itself, the mod is usually gone. Run `Beta-Einschalten.bat` (Windows) or `bash beta.sh on` (Linux) from the beta package again. It is safe to repeat. If the new game version is not supported yet, wait for the next Mistria Together update.

Fields of Mistria 1.0.9 (15 December 2026) was such a case for 5.5, which does not work on it. The [1.0 beta](Beta.md) does.

## Version lock

Two different versions do not play together:

- If the mod versions differ, the partner sees "Your mod or game version doesn't match …'s, so you can't play together. Install the same packages on both PCs." The session does not start, and the partner can keep playing alone.
- The same happens with different extension packages or different builds of the game.

Why so strict? Mixed versions can understand the shared world differently. A lock is better than a damaged save.

## Never backwards

- Setup never installs an older version over a newer one.
- The updater only accepts packages that are newer than the installed one.
- Always use the newest beta package from the [release page](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
