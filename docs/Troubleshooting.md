[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Troubleshooting

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta8), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

First look at the **Status** row in *Settings → Co-op*. It usually says what is wrong.

## The mod is missing

**No *Co-op* button on the title screen, or the title looks like the normal game.**
- Fields of Mistria was probably updated by Steam. Run `Beta-Einschalten.bat` (Windows) or `bash beta.sh on` (Linux) from the beta package again. It is safe to repeat.
- If the new game version is not supported yet, wait for the next Mistria Together update.

**"Co-op helper isn't running"**
- **Windows:** press Win+R, type `shell:startup` and double-click the shortcut *Mistria Co-op Helper*. Or double-click `mt-relay.exe` in the package folder.
- **Linux:** check the service with `systemctl --user status mistria-relay`. If it does not say "active (running)", run `setup.sh` again.

## No connection

| Status message | What to do |
|---|---|
| Set an invite code first. Tap New invite code, or type your own. | Host: set a code. Without one the farm does not open. |
| Set an invite code first. Ask the host for theirs. | Partner: enter the host's code. |
| Invite code or co-op version doesn't match. … | Check the code letter by letter. Also check that both have the same version. |
| Can't reach the farm. Check the address and that the host's game is open. | Address play: check the address, and that the host chose *Open my farm*. Check the host's firewall (UDP 7777). |
| Can't reach your partner's farm. Their game must be open with Play over Steam ticked, … | Steam play: both need *Play over Steam* ticked, and the host's game must be open. |
| Can't find your partner on Steam. … | You need to be Steam friends, and the host's game must be open. |
| Can't reach Steam. … | Start Steam, or untick *Play over Steam* and use the address. |
| That invitation ran out. … | Ask your friend to invite you again. |
| This farm already has a guest. … | Only two players can play together. |
| Another program is using the co-op port. … | Close the other program, or change *Port* in *Settings → Co-op*, then open the farm again. |
| Something went wrong. Trying again... | Wait a moment. If it stays, restart the game and send `relay.log`. |

On the title screen, "Can't see the farm yet. Your partner needs to choose Open my farm …" means the host has not opened the farm yet, or the address is wrong.

## Versions don't match

"Your co-op mod doesn't match the host's. Install the same package on both PCs." or "Your mod or game version doesn't match …'s, so you can't play together."

- Both players need the same Mistria Together version. Compare the version line at the bottom left of the title screen.
- **Windows:** start the game once and wait. An update may already be downloading. Close the game when it asks you to.
- **Linux:** the beta updates itself; if it does not, run `bash beta.sh on` from the newest beta zip.
- Both need the same extension package, and the same build of Fields of Mistria (let Steam update both games).
- "The extension package was made for another kit version and stays off." The extension must be rebuilt with the current kit.

## Update problems

- **"The update did not work"**: your old version is kept. Send `relay.log`.
- **Update stays at "ready"**: close the game completely and wait about a minute before starting it again.

## Where to find relay.log

When you ask for help, please send `relay.log`. It is the helper's log.

| System | Location |
|---|---|
| Windows | `%LOCALAPPDATA%\FieldsOfMistria\momi_mp\relay.log` (paste the folder into the Explorer address bar) |
| Linux (Steam) | `~/.local/share/FieldsOfMistria/momi_mp/relay.log` |
| Linux (Flatpak) | `~/.var/app/com.valvesoftware.Steam/.local/share/FieldsOfMistria/momi_mp/relay.log` |

Also useful:
- Setup's own log: `%LOCALAPPDATA%\MistriaMultiplayer\momi-log.txt` (Windows) or `~/.local/share/MistriaMultiplayer/momi-log.txt` (Linux).
- Linux helper output: `journalctl --user -u mistria-relay`.

Before you share a log publicly, look through it. Logs can contain your user name in file paths.

## Diagnostic reports

With *Send diagnostic reports* on (default), the mod writes a short report when the game stutters for a long time, the mod runs slowly, or the mod hits an error. The partner's reports are sent to the host's PC only. Reports leave out the invite code, addresses and paths. They are stored in the `diag_reports` folder next to `relay.log`.

If you report a bug, the host can send the matching reports along with `relay.log`. You can switch reports off under *Settings → Co-op* (from 5.5.9) or in the mod's settings.

## Setup problems

- **Setup can't find the game:** your Steam library may be in an unusual place. Ask for help and send Setup's log.
- **Windows says "Windows protected your PC":** click *More info*, then *Run anyway*.
- **Smart App Control blocks Setup:** see [Installation](Installation.md#windows).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
