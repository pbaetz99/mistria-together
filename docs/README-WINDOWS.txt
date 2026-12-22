Mistria Together 1.0 (Windows)
==============================

You both need the same version.

Install
1. Close the game.
2. Unpack the whole zip file (right-click > Extract All). Do not start anything from inside the zip.
3. Double-click "Setup.bat".
   The window first backs up your saves and the mod, stops an old relay
   and installs Mistria Together. If a step fails, everything is put back.
   It also works from 5.5 or from a beta. It does not install a version older than the one you have.
   If Windows asks whether the file may run: "Run anyway".
4. Wait until it says "Mistria Together ... is on", then press any key.
5. Start the game through Steam. The title shows v1.0.x.

Updates
- The game gets new versions from GitHub by itself. When the game says "Update ready, restart the game",
  close the game and start it again. The update is installed in the background after you close the game; wait about a minute.
  If the game then fails to start properly twice, the previous version comes back by itself.
- If you had the beta before, this setup keeps you on this channel; you do not go back to the beta automatically.

Play together
- Host: on the title, "Co-op" > "Open my farm". In the lobby, "Options" > "Invite a Steam friend".
  "Start game" works as soon as your partner has pressed "I'm ready".
- Guest: accept the Steam invitation ("Join ...'s farm?" > "Join"), on the title or alone on your own farm.
  Or on the title, "Co-op" > "Join a farm", and enter the host's code (the host's "Join" rule: code or friends).
  Press "I'm ready" in the lobby.

If something does not work
- Close the game.
- Send these files (press Windows key + R and enter %LOCALAPPDATA%\FieldsOfMistria):
  momi_mp\shim.log, momi_mp\shim_state, momi_mp\mp_status.json
  and mod_data\mistria_together\logs\mistria_together.log

Get a save back
The backups are in %LOCALAPPDATA%\MistriaMultiplayer\backups\ (they are called vor-beta-... here too; "vor" means "before").
To get one back: open PowerShell in this folder, then
  powershell -ExecutionPolicy Bypass -File Setup.ps1 -Action Restore -Stamp <time>

There is no way back to 5.5 any more (5.x is outdated and not in the package since Beta 10).
