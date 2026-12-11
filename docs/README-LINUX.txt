Mistria Together - Linux
========================

Play Fields of Mistria together: two players, one farm, one village.
Unofficial fan project, not made or supported by NPC Studio. Each player needs their own copy of the game.
For Bazzite, CachyOS and other Linux systems with Steam.


What is in this folder
----------------------
setup.sh       Installs everything. Safe to run again.
uninstall.sh   Removes everything again. Your saves stay.
common.sh      Belongs to the two scripts. Do not start it.
Multiplayer    The mod.
mt-relay       A small helper that carries the connection. It runs in the background.
VERSION.txt    The version of this package.


Install (about 10 minutes)
--------------------------
1. Install Fields of Mistria on Steam, start it once until the title screen appears, then close it.
2. Unzip this whole package.
3. Open a terminal in the unzipped folder and run:

       bash setup.sh

   Setup explains each step. It
   - copies your saves to a backup folder (~/.local/share/MistriaMultiplayer/backups),
   - finds the game, also in other Steam libraries and in Steam as Flatpak,
   - downloads the mod loader MOMI (about 150 MB) from its official GitHub page and checks the file,
   - installs the mod,
   - starts the helper as a background service for your user.
   It needs no admin password and changes nothing outside your user account.
4. When it says "Done", start the game through Steam. The title screen now says "Mistria Together" and has a "Co-op" button.

Bazzite: Steam is usually a Flatpak there. Setup notices this by itself. Start the game once before running Setup.
Firewall: only the host needs it. For a farm opened over LAN or VPN, allow port 7777 (UDP), for example
    sudo firewall-cmd --add-port=7777/udp      (Bazzite)
    sudo ufw allow 7777/udp                    (CachyOS with ufw)
Joining a farm and Steam invitations need nothing.


Play
----
Host:     Co-op > Open my farm, then Invite a Steam friend.
Partner:  Accept the invitation in Steam, then click Join in the game.
The host's farm loads for both of you.

Without Steam invitations (LAN or VPN): the host tells the partner the address and the invite code shown in the Co-op menu.
The partner chooses Co-op > Join a farm and enters both.


Updates
-------
On Linux a new version does not install itself yet. The helper only downloads it in the background.
To update: download the newest package, unzip it and run "bash setup.sh" there. Do the same after an update of
Fields of Mistria itself. Both players need the same version. If the versions differ, the game tells you.
Always use the newest package; Setup never goes back to an older version.


Something went wrong?
---------------------
- Is the helper running?  systemctl --user status mistria-relay
  If it does not say "active (running)", run setup.sh again.
- No "Co-op" button on the title screen: run setup.sh again.
- "Invite code doesn't match": enter the code exactly as the host sees it.
- "Can't reach the farm": check the address, and that the host has chosen Open my farm.

When you ask for help, please send the file relay.log:
    Steam (normal):  ~/.local/share/FieldsOfMistria/momi_mp/relay.log
    Steam (Flatpak): ~/.var/app/com.valvesoftware.Steam/.local/share/FieldsOfMistria/momi_mp/relay.log
and the output of:  journalctl --user -u mistria-relay
Setup's own log is in ~/.local/share/MistriaMultiplayer/momi-log.txt.
Folders that start with a dot (like .local) are hidden. In most file managers, Ctrl+H shows them.


Uninstall
---------
In the package folder, run:  bash uninstall.sh
It stops and removes the helper, removes the mod and rebuilds the game without it. Your saves and the backups stay.


Good to know
------------
Mods run with the rights of your user, like any program. The update check only accepts signed packages, but only
install mods from sources you trust.
