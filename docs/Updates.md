[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Updates

Both players always need the **same version** of Mistria Together. The beta updates itself on Linux. **On Windows you have to install new versions by hand for now.**

| | Status |
|---|---|
| Update on Linux | Works |
| Update on Windows | **Does not work in beta17 and older.** The update is downloaded, but not installed. |

> [!IMPORTANT]
> **On Windows:** close the game, download `Mistria-Together-Beta-Windows.zip` from the [beta page](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel) and run `Install-Beta.bat`, also over an older beta. See [Installation](Installation.md#windows). A fix is in work. You also need to install the version that brings it by hand, once.

## How an update works

<img src="../screenshots/update-ready.png" alt="Window on the title screen: Update ready, with the buttons Later and Update now" width="480">

1. About 20 seconds after the game starts, and then every 15 minutes, the game looks for a newer beta on [GitHub](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel).
2. It downloads the update while you play, but never while the farm is being copied.
3. The window **"Update ready"** appears.
   - **On the title screen:** choose *Update now* or *Later*. With *Update now* the game closes and opens again.
   - **While you play:** choose *OK*, and go back to the title when it suits you both. The reminder comes back every 30 minutes.
4. The update installs:
   - **Linux:** at the next start, before the game window appears. This usually takes less than a minute. Do not start the game a second time.
   - **Windows:** meant to install right after the game closes. This does not work in beta17 and older, see above.

**The game does not open again by itself?** Start it by hand through Steam. On Linux the update still installs.

After an update, the "What's new" window shows once on the title screen.

## If an update goes wrong

- If the game fails to start properly twice after an update, the **previous version comes back by itself**.
- If installing the same update fails three times, the game stops trying. Install it by hand: download the newest package and run `Install-Beta.bat` or `bash beta.sh on`.
- "The update was not installed. A game file is write-protected": run `bash beta.sh on` from the newest package once.
- More: [Troubleshooting](Troubleshooting.md#update-problems).

## Same version for both

| What differs | What happens |
|---|---|
| **Mod version** | You cannot play together. Both games say which versions they have. |
| **Extension package** | You cannot play together. |
| **Game version** (1.0.8 and 1.0.9) | A warning. You stay connected, but it is not supported: let Steam update both games. If the content of the two versions differs, co-op does not start. |

Why so strict? Two versions can understand the shared farm differently. Not playing is better than a damaged save.

## After an update of Fields of Mistria

When Steam updates the game itself, the mod is usually gone.

1. Close the game.
2. **Is there a newer beta?** Download it and run its installer (`Install-Beta.bat` or `bash beta.sh on`). That is all.
3. **Same beta as before?** The installer would only say "Already on beta" and change nothing. First delete the mod's folder, then run the installer:
   - Windows: `mods\Multiplayer` in the game folder
   - Linux: `~/.local/share/MistriaMultiplayer/momi-home/mistria-mods/Multiplayer`
4. If the installer says it does not know this game version, wait for the next beta.

## Beta or Stable

*Settings > Co-op > Updates* has two choices.

- **Beta** is the right one today.
- **Stable** has nothing to offer yet, because there is no stable version. Once you have a stable version, the game does not go back to the beta by itself.

## Is it safe?

- Every update is **signed**. The game refuses anything with a wrong signature.
- It only installs versions that are **newer** than yours.
- Downloads come only from GitHub.
- Before it installs, it keeps a copy of the old version and, on Linux, of your saves.

## Turn automatic updates off

*Settings > Co-op > Automatic updates*, new in beta14. It is on by default.

- **Off:** the game does not look for updates and installs nothing. An update that is already waiting is thrown away.
- **On again:** the game looks for an update right away, without a restart.
- Both of you need the same version. If you turn it off, do it on both PCs, and [update by hand](Manual-Install.md#update-by-hand) at the same time.

Tested in the game on Linux. On Windows it was only checked by automatic tests.

Without starting the game: see [Install, update and remove by hand](Manual-Install.md#turn-automatic-updates-off).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
