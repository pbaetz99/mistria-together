Mistria Together 1.0 Beta (Windows)
====================================

This is a beta, for testing only. Play on only after both of you have switched.
You both need the same version.

Switch it on
1. Close the game.
2. Unpack the whole zip file (right-click > Extract All). Do not start anything from inside the zip.
3. Double-click "Install-Beta.bat".
   The window first backs up your saves and the mod, stops the old relay
   and installs the beta. If a step fails, everything is put back.
   If Windows asks whether the file may run: "Run anyway".
4. Wait until it says "Beta ... is on", then press any key.
5. Start the game through Steam. The title shows the beta version (v1.0.0-beta...). A PowerShell window shows the loader and mod logs live.

Updates
- From Beta 1 or 1.1, switch once by hand: see "Switch it on" above (game closed).
- From Beta 2 on, the beta gets new beta versions by itself. When the game says "Update ready, restart the game",
  close the game and start it again. The update is installed in the background after you close the game; wait about a minute.
  If the game then fails to start properly twice, the previous version comes back by itself.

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
- The log window is only for reading. Closing it ends the display, not the game.

Your save from before the beta
There is no way back to 5.5 any more (5.x is outdated and not in the package since Beta 10).
The backups are in %LOCALAPPDATA%\MistriaMultiplayer\backups\ (vor-beta-...; "vor" means "before").
To get one back (game closed): open PowerShell in this folder, then
  powershell -ExecutionPolicy Bypass -File Beta.ps1 -Action Restore -Stamp <time>
