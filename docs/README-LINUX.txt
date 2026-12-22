Mistria Together 1.0 (Linux)
============================

You both need the same version.

Install
1. Close the game.
2. Unpack this folder (all of it, also "shim").
3. In a terminal in this folder:   bash setup.sh
   The script first backs up your saves and the mod, switches an old relay off
   and installs Mistria Together. If a step fails, everything is put back.
   It also works from 5.5 or from a beta. It does not install a version older than the one you have.
4. At the end the script shows a launch option. In Steam:
   right-click Fields of Mistria > Properties > General > Launch options,
   and paste the line there.
5. Start the game through Steam. The title shows v1.0.x.

Updates
- The game gets new versions from GitHub by itself. When the game says "Update ready, restart the game",
  close the game and start it again. The update is installed at the start: the game window opens only after that (usually in under a minute), so do not start the game a second time.
  If the game then fails to start properly twice, the previous version comes back by itself.
- If you had the beta before, this setup keeps you on this channel; you do not go back to the beta automatically.

Play together
- Host: on the title, "Co-op" > "Open my farm". In the lobby, "Options" > "Invite a Steam friend".
  "Start game" works as soon as your partner has pressed "I'm ready".
- Guest: accept the Steam invitation ("Join ...'s farm?" > "Join"), on the title or alone on your own farm.
  Or on the title, "Co-op" > "Join a farm", and enter the host's code (the host's "Join" rule: code or friends).
  Press "I'm ready" in the lobby.

If something does not work
- Close the game, then:   bash setup.sh status
- Send these files (folder ~/.local/share/FieldsOfMistria/):
  momi_mp/shim.log, momi_mp/shim_state, momi_mp/mp_status.json
  and mod_data/mistria_together/logs/mistria_together.log

Get a save back
The backups are in ~/.local/share/MistriaMultiplayer/backups/ (they are called vor-beta-... here too; "vor" means "before").
To get back the save from before the setup:   bash setup.sh restore <time>

There is no way back to 5.5 any more (5.x is outdated and not in the package since Beta 10).
