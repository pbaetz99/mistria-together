[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Troubleshooting

For the 1.0 beta (1.0.0-beta17). Two places to look first:

1. The **Status** row in *Settings > Co-op*. It usually says what is wrong.
2. [Known issues](Known-Issues.md): maybe we know the problem and there is a way around it.

On this page: [The mod is missing](#the-mod-is-missing) · [No connection](#no-connection) · [Versions](#versions-dont-match) · [While playing](#while-playing) · [Updates](#update-problems) · [Installing](#install-problems) · [Files to send](#which-files-to-send) · [Diagnostic reports](#diagnostic-reports)

## The mod is missing

**There is no *Co-op* button on the title screen.**

- Steam probably updated the game. Follow the steps in [After a game update](Updates.md#after-an-update-of-fields-of-mistria). Running the same installer again is not enough: it only says "Already on beta".
- **Linux:** check that the launch option is still in Steam (right-click the game > *Properties* > *General*). `bash beta.sh on` prints it when it installs.
- The installer does not know the new game version? Then it changes nothing. Wait for the next beta.

**The Co-op tab says "The co-op part isn't loaded."** Install again with the steps in [After a game update](Updates.md#after-an-update-of-fields-of-mistria), then restart the game. On Linux, check the launch option first.

## No connection

| Status message | What to do |
|---|---|
| Set an invite code first. … | **Host:** press *New invite code*. **Joining player:** ask the host for the code. |
| The invite code doesn't match the host's. … | Check the code letter by letter. After three wrong codes, restart the game. |
| This farm lets in invited friends only. … | Ask the host for a Steam invitation. Or the host changes *Rules* > *Who can join*. |
| The host invited you over Steam. … | Click *Join* on the invitation in Steam. |
| That invitation ran out. … | Ask for a new one. An unused invitation lasts 10 minutes. |
| Can't reach your partner's farm over Steam yet. … | Both need *Play over Steam* ticked, and the host must have opened the farm. The game keeps trying. |
| Can't find your partner on Steam. … | You must be Steam friends, and the host's game must be open. |
| Can't reach Steam. … | Start Steam. |
| Can't reach the farm. Check the address … | Joining by address: check the address, *Who can join*, and the host's [firewall](Installation.md#firewall-host-only-and-only-without-steam). |
| This farm already has a guest. … | Only two can play together. |
| Another program is using the co-op port. … | Close it, or change *Port* in *Settings > Co-op*, then open the farm again. |
| Co-op stopped. Restart the game … | Restart the game. If it comes back, [send us the files](#which-files-to-send). |
| Something went wrong. Trying again... | Wait a moment. If it stays, restart the game. |

On the title screen, "Can't see the farm yet" means that the host has not opened the farm, or that the address is wrong.

**The very first join takes long?** The host's world is copied then. Give it a moment.

## Versions don't match

- **Mistria Together:** compare the version at the bottom left of the title screen. Both need the same one. Restart the game and [update](Updates.md), or run the installer from the newest zip.
- **Fields of Mistria:** let Steam update the game on both PCs. The same message comes up if only one of you has another mod that adds items, places or shops.
- **Extension package:** both need the same one, or none.

## While playing

| What you see | What to do |
|---|---|
| "Reconnecting..." | Keep playing or wait. After a minute the joining player goes back to the title and can join again. |
| "A change did not come through. The farm syncs again." | Nothing. The game repairs that part of the farm by itself. |
| "… has this chest open. Try again in a moment." | Your partner is using that chest. Wait until it is closed. |
| "Chests open once the host's farm has arrived." | Wait a moment after joining. It also shows while the connection is down: chests open again when it is back. |
| "Waiting for … to arrive..." | A story scene waits for both. Come together, or choose *Play alone*. |
| "Waiting for … to use the ladder too." | In the mines, a ladder down needs both of you. Your partner uses a ladder on the same floor too, or the host switches off *Mine ladders wait for both players*. |
| "The list changed. Open it again." | Your partner changed an animal or a building while you had its window open. Open the window again. |
| "Your partner already changed this building site. Nothing was done." | Your partner built or removed it first. Nothing was taken from you. |
| The lobby has no *Continue* | Choose *Load Game* and pick the farm there. |
| Something looks different on the two screens | Wait about a minute. If it stays, sleep one night: the joining player then gets a new copy of the farm. |
| "Villager sync stopped after repeated errors." | Villagers move on their own for the rest of the session. Restart both games, and please send us the files. |
| A scene hangs | Wait a moment, then the joining player leaves and joins again. Please tell us which scene it was. |

## Update problems

- **"The update did not work":** your old version is kept. The window asks for `relay.log`; that file no longer exists. Please send the [files below](#which-files-to-send) instead.
- **"The update was not installed. A game file is write-protected …":** run `bash beta.sh on` from the newest package.
- **"Update ready" comes back after a restart, or you still have the old version:** on Windows this is a known fault in beta17 and older. Download the newest package and run `Install-Beta.bat`. On Linux, close the game completely, wait a minute, start it again. If it stays, download the newest package and run the installer.
- **The game did not open again after *Update now*:** start it by hand.

## Install problems

| Message | What to do |
|---|---|
| Windows protected your PC | *More info* > *Run anyway*. |
| Smart App Control is on … | Windows would block the mod. The installer changes nothing. See [Installation](Installation.md#windows). |
| … was removed or changed right after install (Windows Defender?) | Defender took a file away. Everything was put back. Look at *Protection history* in Windows Security, then try again. |
| Fields of Mistria is running. … | Close the game completely, then try again. |
| Fields of Mistria was not found in Steam. | Start the game once through Steam, then try again. |
| This game version is not known to the beta … | Wait for the next beta. Nothing was changed. |
| Version … is installed; this package … is older. | You already have a newer version. Download the newest zip. |
| Missing nm/objdump (binutils) … (Linux) | Install the package `binutils` of your system, then try again. |
| Package incomplete | Unpack the **whole** zip into a new folder. |

## Which files to send

Close the game first, then take these from the game's data folder:

| System | Data folder |
|---|---|
| Windows | `%LOCALAPPDATA%\FieldsOfMistria` (paste it into the Explorer address bar) |
| Linux (Steam) | `~/.local/share/FieldsOfMistria` |
| Linux (Flatpak) | `~/.var/app/com.valvesoftware.Steam/.local/share/FieldsOfMistria` |

- `momi_mp/shim.log`
- `momi_mp/shim_state`
- `momi_mp/mp_status.json`
- `momi_mp/update/install-log.txt` (Linux) or `install-helper.log` (Windows), and `momi-log.txt` in the same folder, if they are there
- `mod_data/mistria_together/logs/mistria_together.log`

Did the **installation** fail? Then also `momi-log.txt` from `%LOCALAPPDATA%\MistriaMultiplayer` (Windows) or `~/.local/share/MistriaMultiplayer` (Linux).

**Before you post a log publicly, look through it.** Logs can contain your user name in file paths, and names or addresses.

Report problems [on GitHub](https://github.com/pbaetz99/mistria-together/issues).

## Diagnostic reports

When the game freezes for a moment, crashes, or the mod hits an error, it can write a short report.

- **It asks first,** once, the first time you use co-op. You can change it in *Settings > Co-op*.
- The joining player's reports go to the **host's PC** and nowhere else. **Nothing is ever sent to the developer or to a server.**
- Your user name, file paths, addresses, Steam account and invite code are removed.
- The reports are in `momi_mp/diag_reports` on the host's PC, at most 50. If you report a bug, you can add the matching ones yourself.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
