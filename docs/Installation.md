[Docs home](README.md) · **Install** · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Installation

This installs the 1.0 beta (**1.0.0-beta17**) for **Fields of Mistria 1.0.9**. It takes about 10 minutes per PC. **Both players** install it, and both need the **same version**.

It is the same whether you start fresh, come from an older beta or from 5.5.

> [!WARNING]
> **This mod runs code on your computer.** Mistria Together is not just game data. Its loader and network part are native programs that run inside the game with the same rights as your user account, and they connect to the internet. Use it with care and at your own risk.
>
> - **Download it only from the official page:** <https://github.com/pbaetz99/mistria-together>. Do not use re-uploads, mirrors, "fixed" versions or files someone sends you in a chat. They can contain anything.
> - Only play with people you trust, and never post your invite code in public.
> - Back up your saves first.
> - You do not have to take our word for it: the source code is public and you can [build it yourself](Building.md).

## Before you start

- Both players own **Fields of Mistria on Steam**.
- Let Steam finish game updates. Start the game once until the title screen appears, then **close it**.
- **Windows:** if your Steam library has an unusual folder name, the installer may not find the game. Then see [by hand](Manual-Install.md).
- **Linux:** you need the package `binutils`.
- Copy your saves folder somewhere safe. The installer makes a backup too, see [Saves and backups](Saves-and-Backups.md).
- Download the package for your system from the [beta release](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel):
  - `Mistria-Together-Beta-Windows.zip`
  - `Mistria-Together-Beta-Linux.zip`

You need an internet connection: the installer also downloads our own build of the mod installer MOMI ([why?](Beta.md#fields-of-mistria-109)).

| System | State |
|---|---|
| Linux with Steam | Tested in our lab. The installer also finds Steam as a Flatpak. |
| Windows | A player has joined from a real Windows PC, last with beta15. Windows as the host has not been tried on a real PC. |
| Steam Deck | Not tested. |
| macOS | Not supported. |

## Windows

1. **Unpack** the whole zip (right-click, *Extract All*). Do not start anything from inside the zip.
2. **Double-click `Install-Beta.bat`.** If Windows asks whether the file may run, choose *Run anyway*.
3. The window makes a backup, then installs. Wait for **"Beta 1.0.0-beta17 is on."**, then press a key.
4. Start the game through Steam. The title shows **v1.0.0-beta17** at the bottom left and a **Co-op** button.

A log window opens next to the game. It is only for reading. Closing it does not close the game.

If a step fails, the installer puts everything back.

**Smart App Control (Windows 11):** if it is switched on, the installer stops and changes nothing, because Windows would block the mod's files. Windows may not let you switch Smart App Control on again once it is off, so think about it first.

## Linux

1. Unpack the zip and open a terminal in the unpacked folder.
2. Run:

   ```
   bash beta.sh on
   ```

3. At the end the script prints a **launch option**. In Steam: right-click Fields of Mistria > *Properties* > *General* > *Launch options*, and paste the line. If you had an older beta, it is already there.
4. Start the game through Steam. The title shows **v1.0.0-beta17** at the bottom left and a **Co-op** button.

If Ptyxis, GNOME Terminal, Konsole or xterm is installed, a terminal with the logs opens next to the game. It is only for reading.

If a step fails, the script puts everything back. Check the state at any time with `bash beta.sh status`.

### Firewall (host only, and only without Steam)

Playing over Steam needs no open port. Only if you **host by address** (home network or VPN), your UDP port 7777 must be reachable for your partner:

```
sudo firewall-cmd --add-port=7777/udp      # systems with firewalld, for example Bazzite
sudo ufw allow 7777/udp                    # systems with ufw
```

On Windows, the firewall must let UDP port 7777 through too. Do not open the port to the internet.

## After installing

Go on with [Playing together](Playing-Together.md).

## Updating

- **The mod** updates itself on Linux. On Windows, download the newest package and run `Install-Beta.bat` again for now, see [Updates](Updates.md).
- **The game** was updated by Steam and the mod is gone? See [After a game update](Updates.md#after-an-update-of-fields-of-mistria).

## Uninstall

The zip has no "off" switch. The steps to remove everything by hand are in [Install, update and remove by hand](Manual-Install.md#remove-everything). Your saves stay.

## Good to know

- **By hand instead of the script:** [Install, update and remove by hand](Manual-Install.md) explains what goes where.
- **Other mods:** the installer lists other mods it finds. They are not supported yet. If only one of you has a mod that adds items, places or shops, you cannot connect, and the message wrongly speaks of different game versions. Other differences are not noticed. Use none, or exactly the same ones.
- **Own wardrobe pictures:** the installer can build your own pictures into the game. This is little tested on game 1.0.9.
- No game files are shipped with the mod. MOMI applies the mod to your own copy of the game.
- Like any program, a mod runs with the rights of your user. Only install mods from sources you trust.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
