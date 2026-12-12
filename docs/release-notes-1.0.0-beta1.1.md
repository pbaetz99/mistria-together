**Beta, for testing only.** Not an update for 5.5 players: 5.5 keeps updating from the latest 5.5 release.

Mistria Together 1.0.0-beta1.1 adds a live debug log window at game startup on Windows and Linux. It shows the loader, network and mod logs while the game runs. The window is read-only; closing it does not close the game.

This beta connects without the separate relay program: the co-op part runs inside the game (Linux: a loader set in the Steam launch options; Windows: a proxy `steam_api64.dll`). Join with an invite code over Steam, or with an address in the same network.

Before you start:
- Both players switch together. Beta and 5.5 do not play with each other.
- Back up your save first (the switch also makes its own backup).
- Back to 5.5 any time: `Beta-Ausschalten.bat` (Windows) or `bash beta.sh off` (Linux). The 5.5.15 package is inside (`zurueck/`).

Files:
- `Mistria-Together-Beta-Windows.zip`: unpack, double-click `Beta-Einschalten.bat`. Read `LIESMICH.txt`.
- `Mistria-Together-Beta-Linux.zip`: unpack with `unzip`, run `bash beta.sh on`, then set the launch option it prints. Read `LIESMICH.txt`.

Known limits: no in-game update in this beta; the Windows proxy only accepts the known `steam_api64.dll` of the current game build (Steam build 25915137), any other build stops the switch without changes.
