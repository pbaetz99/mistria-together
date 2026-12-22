Mistria Together 1.0 Beta (Linux)
==================================

This is a beta, for testing only. Play on only after both of you have switched.
You both need the same version.

Switch it on
1. Close the game.
2. Unpack this folder (all of it, also "shim").
3. In a terminal in this folder:   bash beta.sh on
   The script first backs up your saves and the mod, switches the old relay off
   and installs the beta. If a step fails, everything is put back.
4. At the end the script shows a launch option. In Steam:
   right-click Fields of Mistria > Properties > General > Launch options,
   and paste the line there.
5. Start the game through Steam. The title shows the beta version (v1.0.0-beta...). A terminal shows the loader and mod logs live. If no window opens, no supported terminal program is installed (Ptyxis, GNOME Terminal, Konsole or xterm); the logs are still in momi_mp/shim.log and mod_data/mistria_together/logs/mistria_together.log.

Updates
- From Beta 1 or 1.1, switch once by hand: see "Switch it on" above (game closed).
- From Beta 2 on, the beta gets new beta versions by itself. When the game says "Update ready, restart the game",
  close the game and start it again. The update is installed at the start: the game window opens only after that (usually in under a minute), so do not start the game a second time.
  If the game then fails to start properly twice, the previous version comes back by itself.

Play together
- Host: on the title, "Co-op" > "Open my farm". In the lobby, "Options" > "Invite a Steam friend".
  "Start game" works as soon as your partner has pressed "I'm ready".
- Guest: accept the Steam invitation ("Join ...'s farm?" > "Join"), on the title or alone on your own farm.
  Or on the title, "Co-op" > "Join a farm", and enter the host's code (the host's "Join" rule: code or friends).
  Press "I'm ready" in the lobby.

If something does not work
- Close the game, then:   bash beta.sh status
- Send these files (folder ~/.local/share/FieldsOfMistria/):
  momi_mp/shim.log, momi_mp/shim_state, momi_mp/mp_status.json
  and mod_data/mistria_together/logs/mistria_together.log
- The log terminal is only for reading. Closing it ends the display, not the game.

Your save from before the beta
There is no way back to 5.5 any more (5.x is outdated and not in the package since Beta 10).
The backups are in ~/.local/share/MistriaMultiplayer/backups/ (vor-beta-...; "vor" means "before").
To get one back (game closed):   bash beta.sh restore <time>
