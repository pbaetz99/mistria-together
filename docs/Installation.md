[Docs home](README.md) · **Install** · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Installation

> **Beta:** a 1.0 beta (1.0.0-beta5) is out for testing, with its own install steps. It is the only version that works with Fields of Mistria 1.0.9, which 5.5 does not. See [Beta](Beta.md). This page describes the stable 5.5 version.

Installing takes about 10 minutes per PC. **Both players** install the mod, and both need the **same version**.

## Before you start

- Both players own **Fields of Mistria on Steam**.
- Start the game once until the title screen appears, then close it again. Setup needs the files the game creates on its first start.
- Make a copy of your saves folder, just in case. Setup also makes one (see [Saves and backups](Saves-and-Backups.md)).
- Download the package for your system from the [latest release](https://github.com/pbaetz99/mistria-together/releases/latest):
  - `Mistria-Together-Windows.zip`
  - `Mistria-Together-Linux.zip`

## Windows

### What is in the package

| File | What it is |
|---|---|
| `Setup.bat` | Installs everything. Double-click it once. |
| `Uninstall.bat` | Removes everything again. Your saves stay. |
| `Multiplayer` | The mod. |
| `mt-relay.exe` | A small helper that carries the connection. It runs in the background. |
| `mt-relay-mit-Fenster.exe` | The same helper with a window. Only needed when you are asked to watch what it does. |
| `VERSION.txt` | The version of this package. |
| `README.txt` | Short instructions. |

### Steps

1. **Unzip** the whole package: right-click the ZIP, then *Extract All*. Do not start `Setup.bat` from inside the ZIP.
2. **Double-click `Setup.bat`** and keep the window open. It explains each step. It:
   - copies your saves to a backup folder (`%LOCALAPPDATA%\MistriaMultiplayer\backups`),
   - downloads the community mod loader **MOMI** (about 130 MB) from its official GitHub page and checks the file,
   - installs the mod,
   - starts the helper and lets it start with Windows.
3. When it says **Done**, start the game through Steam. The title screen now says *Mistria Together* and has a **Co-op** button.

Setup does not touch Windows Defender, SmartScreen or the firewall, and changes nothing outside your user account.

### Windows warnings

- **"Windows protected your PC"**: click *More info*, then *Run anyway*.
- **Smart App Control** (Windows 11): if it is switched on, Setup stops at the start and tells you. Nothing is changed. The helper is not signed with a paid certificate, so Smart App Control would block it. Think carefully before you switch Smart App Control off: Windows cannot switch it on again later.

## Linux

Works on Bazzite, CachyOS and other Linux systems with Steam, including Steam as a Flatpak.

### What is in the package

| File | What it is |
|---|---|
| `setup.sh` | Installs everything. Safe to run again. |
| `uninstall.sh` | Removes everything again. Your saves stay. |
| `common.sh` | Belongs to the two scripts. Do not start it. |
| `Multiplayer` | The mod. |
| `mt-relay` | The helper that carries the connection. |
| `VERSION.txt` | The version of this package. |

### Steps

1. Unzip the whole package.
2. Open a terminal in the unzipped folder and run:

   ```
   bash setup.sh
   ```

   Setup explains each step. It:
   - copies your saves to a backup folder (`~/.local/share/MistriaMultiplayer/backups`),
   - finds the game, also in other Steam libraries and in Steam as Flatpak,
   - downloads the mod loader **MOMI** (about 150 MB) from its official GitHub page and checks the file,
   - installs the mod,
   - starts the helper as a background service for your user (`mistria-relay`).

   It needs no admin password and changes nothing outside your user account.
3. When it says **Done**, start the game through Steam.

**Bazzite:** Steam is usually a Flatpak there. Setup notices this by itself. Start the game once before running Setup.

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

- **Windows:** updates arrive on their own. See [Updates](Updates.md).
- **Linux:** download the newest package, unzip it and run `bash setup.sh` again.
- **After an update of Fields of Mistria itself:** run `Setup.bat` or `setup.sh` again. It is safe to repeat.
- Always use the newest package. Setup never goes back to an older version.

## Uninstall

- **Windows:** double-click `Uninstall.bat`. It removes the helper, the mod and the autostart entry, and rebuilds the game without the mod.
- **Linux:** in the package folder, run `bash uninstall.sh`. It stops and removes the helper, removes the mod and rebuilds the game without it.

Your saves and the backups stay in both cases.

## Good to know

- No game files are shipped with the mod. MOMI applies the mod to your own copy of the game.
- Mods run with the rights of your user, like any program. The updater only accepts signed packages, but only install mods from sources you trust.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
