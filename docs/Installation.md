[Docs home](README.md) · **Install** · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Installation

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta9), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

Installing takes about 10 minutes per PC. **Both players** install the mod, and both need the **same version**.

## Before you start

- Both players own **Fields of Mistria on Steam**.
- Start the game once until the title screen appears, then close it again. Setup needs the files the game creates on its first start.
- Make a copy of your saves folder, just in case. Setup also makes one (see [Saves and backups](Saves-and-Backups.md)).
- Download the beta package for your system from the [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel):
  - `Mistria-Together-Beta-Windows.zip`
  - `Mistria-Together-Beta-Linux.zip`

The steps are the same as in the [Beta guide](Beta.md#switch-to-the-beta-once-by-hand). Version 5.5 (with `Setup.bat`, `setup.sh` and a helper program) is outdated and no longer offered; if you have it, this switches you to the beta.

## Windows

1. **Unpack** the whole zip (right-click, *Extract All*). Do not start anything from inside the zip.
2. **Double-click `Beta-Einschalten.bat`.** If Windows asks whether the file may run, choose *Run anyway*. It makes a backup of your saves first.
3. Wait for "Beta ... is on", then start the game through Steam. The title shows **v1.0.0-beta9** and a **Co-op** button.

## Linux

Works on Bazzite, CachyOS and other Linux systems with Steam, including Steam as a Flatpak.

1. Unpack the zip and run `bash beta.sh on` in that folder.
2. The script prints a launch option. In Steam: right-click Fields of Mistria, *Properties*, *General*, *Launch options*, paste it.
3. Start the game through Steam. Check any time with `bash beta.sh status`.

### Firewall (host only, and only without Steam)

Joining a farm and Steam invitations need nothing. If you **host** a farm over LAN or VPN (by address instead of Steam), allow UDP port 7777:

```
sudo firewall-cmd --add-port=7777/udp      # Bazzite
sudo ufw allow 7777/udp                    # systems with ufw
```

On Windows the host's port 7777 (UDP) must also be reachable for address-based play.

## After installing

Go on with [Playing together](Playing-Together.md).

## Updating

The beta updates itself, see [Updates](Updates.md). After an update of Fields of Mistria itself, run `Beta-Einschalten.bat` or `bash beta.sh on` again.

## Uninstall

Close the game, then run `Beta-Ausschalten.bat` (Windows) or `bash beta.sh off` (Linux, then clear the launch option in Steam). Your saves and the backups stay.

## Good to know

- No game files are shipped with the mod. A modified build of the mod loader MOMI applies the mod to your own copy of the game.
- Mods run with the rights of your user, like any program. The updater only accepts signed packages, but only install mods from sources you trust.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
