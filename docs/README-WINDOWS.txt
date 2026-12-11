Mistria Together - Windows
==========================

Play Fields of Mistria together: two players, one farm, one village.
Unofficial fan project, not made or supported by NPC Studio. Each player needs their own copy of the game.


What is in this folder
----------------------
Setup.bat                 Installs everything. Double-click it once.
Uninstall.bat             Removes everything again. Your saves stay.
Multiplayer               The mod.
mt-relay.exe              A small helper that carries the connection. It runs in the background.
mt-relay-mit-Fenster.exe  The same helper with a window. Only needed when you are asked to watch what it does.
VERSION.txt               The version of this package.


Install (about 10 minutes)
--------------------------
1. Install Fields of Mistria on Steam, start it once until the title screen appears, then close it.
2. Unzip this whole package (right-click the ZIP > Extract All). Do not start Setup.bat from inside the ZIP.
3. Double-click Setup.bat and keep the window open. It explains each step. It
   - copies your saves to a backup folder (%LOCALAPPDATA%\MistriaMultiplayer\backups),
   - downloads the mod loader MOMI (about 130 MB) from its official GitHub page and checks the file,
   - installs the mod,
   - starts the helper and lets it start with Windows.
   Setup does not touch Windows Defender, SmartScreen or the firewall, and changes nothing outside your user account.
4. When it says "Done", start the game through Steam. The title screen now says "Mistria Together" and has a "Co-op" button.

If Windows says "Windows protected your PC": click "More info", then "Run anyway".
If Windows 11 has "Smart App Control" switched on, Setup stops at the start and tells you. The helper is not signed with a
certificate, so Smart App Control would block it. Nothing is changed. Please ask before you switch it off: it cannot be
switched on again later.


Play
----
Host:     Co-op > Open my farm, then Invite a Steam friend.
Partner:  Accept the invitation in Steam, then click Join in the game.
The host's farm loads for both of you.

Without Steam invitations (LAN or VPN): the host tells the partner the address and the invite code shown in the Co-op menu.
The partner chooses Co-op > Join a farm and enters both. For the host, port 7777 (UDP) must be reachable.


Updates
-------
New versions download in the background and install themselves. Progress shows in the game. Close the game when it
asks you to, so the update can finish. Both players need the same version. If the versions differ, the game tells you.
After an update of Fields of Mistria itself, double-click Setup.bat again. It is safe to repeat.
Always use the newest package; Setup never goes back to an older version.


Something went wrong?
---------------------
- "Co-op helper isn't running" in the game: double-click the shortcut "Mistria Co-op Helper" in your Startup folder
  (press Win+R, type shell:startup). Or double-click mt-relay.exe.
- No "Co-op" button on the title screen: run Setup.bat again.
- Setup says it cannot find the game: your Steam library is in an unusual place. Please ask for help.
- "Invite code doesn't match": enter the code exactly as the host sees it.
- "Can't reach the farm": check the address, and that the host has chosen Open my farm.

When you ask for help, please send the file relay.log. You find it here (paste into the Explorer address bar):
    %LOCALAPPDATA%\FieldsOfMistria\momi_mp
Setup's own log is in %LOCALAPPDATA%\MistriaMultiplayer\momi-log.txt.


Uninstall
---------
Double-click Uninstall.bat. It removes the helper, the mod and the autostart entry, and rebuilds the game without the mod.
Your saves and the backups stay.


Good to know
------------
Mods run with the rights of your Windows user, like any program. The update check only accepts signed packages, but only
install mods from sources you trust.
