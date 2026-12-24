[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Install, update and remove by hand

For version **1.0.0-beta13**. This page does without the installer script what the script does for you.

> [!WARNING]
> **This mod runs code on your computer.** Mistria Together is not just game data. Its loader and network part are native programs that run inside the game with the same rights as your user account, and they connect to the internet. Use it with care and at your own risk.
>
> - **Download it only from the official page:** <https://github.com/pbaetz99/mistria-together>. Do not use re-uploads, mirrors, "fixed" versions or files someone sends you in a chat. They can contain anything.
> - Only play with people you trust, and never post your invite code in public.
> - Back up your saves first.
> - You do not have to take our word for it: the source code is public and you can [build it yourself](Building.md).

> **Use the script if you can.** `Install-Beta.bat` (Windows) and `bash beta.sh on` (Linux) do the same steps, check everything first, and put everything back if a step fails. See [Installation](Installation.md). Take the manual way only if the script does not work for you, or if you want to know exactly what goes where.

**How well is this tried?** The Linux steps were run as written in an empty test folder with a copy of the game files (1.0.9), up to the finished install and back to the plain game. The game itself was not started in that test. The Windows steps were checked against the installer script, and the Windows mod installer was run under Wine on Linux. They were **not tried by hand on a real Windows PC**.

On this page: [What goes where](#what-goes-where) · [Windows](#windows-by-hand) · [Linux](#linux-by-hand) · [Check it](#check-that-it-worked) · [Update](#update-by-hand) · [Turn automatic updates off](#turn-automatic-updates-off) · [Remove everything](#remove-everything) · [Common mistakes](#common-mistakes)

## What you lose without the script

- **No undo.** If a step fails, you put things back yourself.
- **No automatic backup** of your saves. You make one in step 2 (Linux: step 4). To go back: close the game, then copy the folders `saves` and `mod_data` from the backup folder back into `FieldsOfMistria`. Copy both, not `momi_mp`.
- **No checks** that the game is closed, that your game version fits and that the download is complete.
- **Linux: updates do not install themselves.** The script writes a small file (`momi_mp/net/setup.env`) that the update needs. Without it the game still says "Update ready", but nothing changes. You update by hand, or run `bash beta.sh on` once.
- **Your own wardrobe pictures** (the `sprites` folder) are not built in.
- **Coming from 5.5?** Use the script. It also switches the old helper program off.

## What goes where

The mod has four parts. All of them are in the zip, except the mod installer, which you download separately.

| Part | From the zip | Windows | Linux |
|---|---|---|---|
| Mod | `Multiplayer` | `mods\Multiplayer` in the game folder | `~/.local/share/MistriaMultiplayer/momi-home/mistria-mods/Multiplayer` |
| Mod installer (MOMI 0.18.0-mt.1) | separate download | `%LOCALAPPDATA%\MistriaMultiplayer\momi` | `~/.local/share/MistriaMultiplayer/momi` |
| Loader | `shim` | `steam_api64.dll` in the game folder (the original stays next to it as `steam_api64_orig.dll`) | `~/.local/share/momi/libmpshim.so`, plus a launch option in Steam |
| Network part | `shim` | `%LOCALAPPDATA%\MistriaMultiplayer\net\mpnet-<version>.dll` | `~/.local/share/FieldsOfMistria/momi_mp/net/mpnet-<version>.so` |

Two small text files belong to it:

| File | Content | What it is for |
|---|---|---|
| `current`, next to the network part | the version, for example `1.0.0-beta13` | tells the loader which network part to load |
| `channel`, in `FieldsOfMistria/momi_mp` | `beta 1.0.0-beta13` | tells the updater that you play the beta |

The mod installer (MOMI) builds the mod into the game's `assets.zip`. It keeps the untouched file next to it as `assets.bak.zip`.

## Before you start

- Start Fields of Mistria once through Steam, then **close it**.
- Let Steam finish updates of the game. Beta13 is made for game 1.0.9.
- Both players do this, with the **same version** of the mod.
- You need about 2 GB of free disk space.

## Windows by hand

Use **PowerShell**: press the Windows key, type `PowerShell`, press Enter. No administrator rights are needed. Keep the same window open for all steps; the short names from step 1 are gone when you close it.

1. Set the short names. If your Steam library is somewhere else, change the first line. (Steam: right-click the game > *Manage* > *Browse local files* shows the folder.)

   ```powershell
   $game = "C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria"
   $app  = "$env:LOCALAPPDATA\MistriaMultiplayer"
   $data = "$env:LOCALAPPDATA\FieldsOfMistria"
   ```

2. Back up your saves and settings.

   ```powershell
   Copy-Item $data "$env:USERPROFILE\Mistria-Backup-$(Get-Date -Format yyyyMMdd-HHmmss)" -Recurse
   ```

3. Go to your Downloads folder.

   ```powershell
   cd "$env:USERPROFILE\Downloads"
   ```

4. Download the package.

   ```powershell
   curl.exe -fLO https://github.com/pbaetz99/mistria-together/releases/download/beta-channel/Mistria-Together-Beta-Windows.zip
   ```

5. Unpack it. Delete an older unpacked folder first, or its old files stay between the new ones and the mod does not load.

   ```powershell
   Remove-Item Mistria-Together-Beta-Windows -Recurse -Force -ErrorAction SilentlyContinue
   Expand-Archive Mistria-Together-Beta-Windows.zip . -Force
   ```

6. Go into the unpacked folder.

   ```powershell
   cd Mistria-Together-Beta-Windows
   ```

7. Check that this package knows your game. **Only go on if this says `True`.** If it says `False`, the game is another version, or the loader is already there; see [Common mistakes](#common-mistakes).

   ```powershell
   [bool](Select-String -Path shim\known-originals.txt -Pattern (Get-FileHash "$game\steam_api64.dll").Hash)
   ```

8. Make the folders.

   ```powershell
   New-Item -ItemType Directory -Force "$game\mods", "$app\momi", "$app\net", "$data\momi_mp"
   ```

9. Remove an older copy of the mod. (Nothing happens if there is none.)

   ```powershell
   Remove-Item "$game\mods\Multiplayer" -Recurse -Force -ErrorAction SilentlyContinue
   ```

10. Copy the mod.

    ```powershell
    Copy-Item Multiplayer "$game\mods" -Recurse
    ```

11. Download the mod installer (about 130 MB). It is our own build of MOMI, because the official 0.18.0 does not work with game 1.0.9.

    ```powershell
    curl.exe -fL -o "$app\momi\ModsOfMistriaInstaller-cli.exe" https://github.com/pbaetz99/Mods-of-Mistria-Installer/releases/download/v0.18.0-mt.1/ModsOfMistriaInstaller-cli.exe
    ```

12. Check the download. **Only go on if this says `True`.**

    ```powershell
    (Get-FileHash "$app\momi\ModsOfMistriaInstaller-cli.exe").Hash -eq "856a66b7e8f4d044faa4fbb10dd1aabfe323a637a4ddb483ef6e3a0761239b3f"
    ```

13. Tell the mod installer to end by itself when it is done.

    ```powershell
    $env:EXIT_ON_COMPLETE = "true"
    ```

14. Run it from the game folder. It takes up to a few minutes and prints nothing here; its messages go into a file.

    ```powershell
    Push-Location $game; & "$app\momi\ModsOfMistriaInstaller-cli.exe" > "$app\momi-log.txt"; Pop-Location
    ```

    Then look at the result:

    ```powershell
    Select-String "$app\momi-log.txt" -Pattern "Guessed Location", "compile gate: OK", "Installing Multiplayer", "mod\(s\) installed"
    ```

    **Four lines must be there:** `Guessed Location:` with **your** game folder, `compile gate: OK`, `Installing Multiplayer 1.0.0-beta13 …` and `1 mod(s) installed` (a higher number if you use other mods or own pictures). If not, stop here and see [Common mistakes](#common-mistakes). (The file also holds thousands of lines that say "is not namespaced". They are harmless.)

15. Keep the game's original Steam file. **Do this only if step 7 said `True`.**

    ```powershell
    Copy-Item "$game\steam_api64.dll" "$game\steam_api64_orig.dll" -Force
    ```

16. Put the loader in its place.

    ```powershell
    Copy-Item shim\steam_api64.dll "$game\steam_api64.dll" -Force
    ```

17. Read the version of this package.

    ```powershell
    $ver = (Get-Content shim\VERSION).Trim()
    ```

18. Copy the network part.

    ```powershell
    Copy-Item shim\mpnet.dll "$app\net\mpnet-$ver.dll" -Force
    ```

19. Write the two small text files. (Do not use Notepad or `>` for them: some Windows versions then add invisible characters, and the loader refuses the file.)

    ```powershell
    [IO.File]::WriteAllText("$app\net\current", $ver)
    [IO.File]::WriteAllText("$data\momi_mp\channel", "beta $ver")
    ```

20. Clear leftovers of an older version. (Nothing happens if there are none.)

    ```powershell
    Remove-Item "$app\net\last_good", "$app\net\running", "$data\momi_mp\mp_control.json", "$data\momi_mp\out.json", "$data\momi_mp\mp_update.json", "$data\momi_mp\update\staged.json", "$data\momi_mp\update\installed.pending", "$data\momi_mp\shim.starting", "$data\momi_mp\art_rx.running", "$data\momi_mp\update\install.json", "$game\assets.zip.artbak", "$game\assets.zip.mpbak" -ErrorAction SilentlyContinue
    ```

21. Start the game through Steam and go to [Check that it worked](#check-that-it-worked).

If you also want the read-only log window that the script switches on, make an empty file `debug_console` in `%LOCALAPPDATA%\FieldsOfMistria\momi_mp`.

## Linux by hand

You need `curl` and `unzip`. Use one terminal window for all steps; the short names from step 2 are gone when you close it.

1. Start `bash`. (Other shells such as fish write some of these commands differently.)

   ```bash
   bash
   ```

2. Set the short names. This is for the normal Steam:

   ```bash
   GAME="$HOME/.local/share/Steam/steamapps/common/Fields of Mistria"
   DATA="$HOME/.local/share/FieldsOfMistria"
   LOADER="$HOME/.local/share/momi"
   APP="$HOME/.local/share/MistriaMultiplayer"
   ```

   **Steam as a Flatpak?** Use these lines instead:

   ```bash
   GAME="$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/Fields of Mistria"
   DATA="$HOME/.var/app/com.valvesoftware.Steam/.local/share/FieldsOfMistria"
   LOADER="$HOME/.var/app/com.valvesoftware.Steam/.local/share/momi"
   APP="$HOME/.local/share/MistriaMultiplayer"
   ```

   Is the game in another Steam library? Change only the `GAME` line. (Steam: right-click the game > *Manage* > *Browse local files* shows the folder.)

3. Check the game folder. This must print the file name, not an error.

   ```bash
   ls "$GAME/Maybe.toml"
   ```

4. Back up your saves and settings.

   ```bash
   cp -a "$DATA" "$HOME/Mistria-Backup-$(date +%Y%m%d-%H%M%S)"
   ```

5. Download the package.

   ```bash
   curl -fLO https://github.com/pbaetz99/mistria-together/releases/download/beta-channel/Mistria-Together-Beta-Linux.zip
   ```

6. Unpack it. Delete an older unpacked folder first, or its old files stay between the new ones and the mod does not load.

   ```bash
   rm -rf Mistria-Together-Beta-Linux
   unzip -o Mistria-Together-Beta-Linux.zip
   ```

7. Go into the unpacked folder.

   ```bash
   cd Mistria-Together-Beta-Linux
   ```

8. Make the folder for the mod.

   ```bash
   mkdir -p "$APP/momi-home/mistria-mods" "$APP/momi"
   ```

9. Remove an older copy of the mod. (Nothing happens if there is none.)

   ```bash
   rm -rf "$APP/momi-home/mistria-mods/Multiplayer"
   ```

10. Copy the mod.

    ```bash
    cp -a Multiplayer "$APP/momi-home/mistria-mods/"
    ```

11. Download the mod installer (about 150 MB). It is our own build of MOMI, because the official 0.18.0 does not work with game 1.0.9.

    ```bash
    curl -fL -o "$APP/momi/ModsOfMistriaInstaller-cli-linux" https://github.com/pbaetz99/Mods-of-Mistria-Installer/releases/download/v0.18.0-mt.1/ModsOfMistriaInstaller-cli-linux
    ```

12. Check the download. **Only go on if this says `OK`.**

    ```bash
    echo "e0f01f8b60f6df9e65da2358e6746dca8d6591142735b7921ed34ecbec33c04b  $APP/momi/ModsOfMistriaInstaller-cli-linux" | sha256sum -c
    ```

13. Allow it to run.

    ```bash
    chmod +x "$APP/momi/ModsOfMistriaInstaller-cli-linux"
    ```

14. Show the mod installer where the game is. It looks only in fixed places, so it gets its own small home folder with a link to your game.

    ```bash
    mkdir -p "$APP/momi-home/.local/share/Steam/steamapps/common"
    ln -sfn "$GAME" "$APP/momi-home/.local/share/Steam/steamapps/common/Fields of Mistria"
    ```

15. Run the mod installer. It takes up to a few minutes and prints nothing here; its messages go into a file.

    ```bash
    env HOME="$APP/momi-home" EXIT_ON_COMPLETE=true "$APP/momi/ModsOfMistriaInstaller-cli-linux" > "$APP/momi-log.txt"
    ```

    Then look at the result:

    ```bash
    grep -E "compile gate: OK|Installing Multiplayer|mod\(s\) installed" "$APP/momi-log.txt"
    ```

    **Three lines must be there:** `compile gate: OK`, `Installing Multiplayer 1.0.0-beta13 …` and `1 mod(s) installed` (a higher number if you use other mods or own pictures). If not, stop here and see [Common mistakes](#common-mistakes). (The file also holds thousands of lines that say "is not namespaced". They are harmless.)

16. Copy the loader.

    ```bash
    install -D -m 755 shim/libmpshim.so "$LOADER/libmpshim.so"
    ```

17. Copy the network part.

    ```bash
    install -D -m 755 shim/libmpnet.so "$DATA/momi_mp/net/mpnet-$(cat shim/VERSION).so"
    ```

18. Write the two small text files.

    ```bash
    cp shim/VERSION "$DATA/momi_mp/net/current"
    echo "beta $(cat shim/VERSION)" > "$DATA/momi_mp/channel"
    ```

19. Clear leftovers of an older version. (Nothing happens if there are none.)

    ```bash
    cd "$DATA/momi_mp" && rm -f net/last_good net.running shim.starting mp_control.json out.json mp_update.json update/staged.json update/installed.pending update/installing
    ```

20. Print the launch option.

    ```bash
    echo "LD_PRELOAD=\"\$LD_PRELOAD\${LD_PRELOAD:+:}$LOADER/libmpshim.so\" %command%"
    ```

21. In Steam: right-click Fields of Mistria > *Properties* > *General* > *Launch options*. Paste the whole line from step 20.
22. Start the game through Steam and go to [Check that it worked](#check-that-it-worked).

If you also want the read-only log window that the script switches on, make an empty file `debug_console` in `FieldsOfMistria/momi_mp`.

## Check that it worked

1. The title screen shows **v1.0.0-beta13** and a **Co-op** button. Then the mod is in.
2. With the game still open, look at the loader's state.

   Windows:

   ```powershell
   Get-Content "$env:LOCALAPPDATA\FieldsOfMistria\momi_mp\shim_state"
   ```

   Linux (as a Flatpak, the folder is below `~/.var/app/com.valvesoftware.Steam/`):

   ```bash
   cat ~/.local/share/FieldsOfMistria/momi_mp/shim_state
   ```

3. It should contain `net=up` and `netv=1.0.0-beta13`. Then the loader and the network part work.

| You see | Meaning |
|---|---|
| No such file | The loader did not run. Linux: check the launch option. Windows: check that `steam_api64.dll` in the game folder is the one from the zip. |
| `net=loading` | Wait a few seconds and look again. |
| `net=none` | The file `current` is missing. |
| `net=load_failed` | `current` names a version that is not there, or the file has the wrong format. |
| `net=inactive` | The game ended badly twice right after the start. Do the "clear leftovers" step again. |

On Linux you can also run `bash beta.sh status` in the unpacked folder. It only shows the state and changes nothing.

## Update by hand

Both players do this, so that both have the same version again.

1. Close the game. On Windows, wait at least a minute, then run `Get-Process ModsOfMistriaInstaller-cli -ErrorAction SilentlyContinue` and go on only when it prints nothing: an update may still be installing.
2. Do the whole list for [Windows](#windows-by-hand) or [Linux](#linux-by-hand) again. The download address always gives the newest beta.
3. **Linux:** the launch option stays as it is.
4. **Windows:** step 7 now says `False`, because our loader is already in the game folder. Make sure with this command:

   ```powershell
   [bool](Select-String -Path "$game\steam_api64.dll" -Pattern "MPSHIM-PROXY-1" -SimpleMatch)
   ```

   `True`: it is our loader. Go on, but **skip step 15**, or you overwrite the original with our loader. `False`: the game has a file that this package does not know. Stop, and wait for a newer beta.

After an update **of the game itself**, do the same. On Windows, Steam may have put the original `steam_api64.dll` back; then step 7 says `True` and you do step 15 again.

Or use the script: it can update an installation made by hand.

## Turn automatic updates off

**Beta13 has no switch for this.** A switch in *Settings > Co-op* is being built and is planned for the next beta.

Until then there is a simple trick. The updater keeps its downloads in a folder called `incoming`. If a **file** with that name is there instead, the updater cannot start: it does not ask GitHub and downloads nothing. Everything else keeps working.

> We tested this with the released loader and network part of beta13 on Linux, in a small test program instead of the real game. The same update code was tested in a Windows test program under Wine, not on a real Windows PC. It is a workaround, not a feature: a later version may ignore it. Once you have a beta with the switch, delete the file and use the switch.

**Before you do this:** both players always need the **same version**. If one PC updates and the other does not, you cannot play together until both match again. So do this on **both PCs**, and update both [by hand](#update-by-hand) at the same time.

### Windows

1. Close the game and open PowerShell. Wait at least a minute, then run this. Go on only when it prints nothing. (An update may still be installing, and two programs must not write the game's `assets.zip` at the same time.)

   ```powershell
   Get-Process ModsOfMistriaInstaller-cli -ErrorAction SilentlyContinue
   ```

   Was the PC switched off, or did the game crash, during an update? Then start the game once, close it, and wait as above before you go on. Otherwise the repair that the next start needs is lost when you delete `staged.json` in step 3.
2. Make the update folder.

   ```powershell
   New-Item -ItemType Directory -Force "$env:LOCALAPPDATA\FieldsOfMistria\momi_mp\update"
   ```

3. Remove an update that is already waiting. (Nothing happens if there is none.)

   ```powershell
   $mp = "$env:LOCALAPPDATA\FieldsOfMistria\momi_mp"; Remove-Item "$mp\mp_update.json", "$mp\update\staged.json", "$mp\update\incoming" -Recurse -Force -ErrorAction SilentlyContinue
   ```

4. Put the file there.

   ```powershell
   New-Item -ItemType File "$env:LOCALAPPDATA\FieldsOfMistria\momi_mp\update\incoming"
   ```

### Linux

With Steam as a Flatpak, put `~/.var/app/com.valvesoftware.Steam/` in place of `~/` in these commands.

1. Close the game.
2. Make the update folder.

   ```bash
   mkdir -p ~/.local/share/FieldsOfMistria/momi_mp/update
   ```

3. Remove an update that is already waiting. (Nothing happens if there is none.)

   ```bash
   cd ~/.local/share/FieldsOfMistria/momi_mp && rm -rf mp_update.json update/staged.json update/incoming
   ```

4. Put the file there.

   ```bash
   touch ~/.local/share/FieldsOfMistria/momi_mp/update/incoming
   ```

### Check it, and switch updates on again

- **Check:** start the game, wait a minute, then open `shim.log` in the folder `FieldsOfMistria/momi_mp`. After the newest `Net part … started` line there must be **no** line with `[UPDATE]`.
- **Updates on again:** close the game and delete the file `incoming`. The next start looks for updates as before.
- The file stays when you update by hand, so updates stay off.

What does **not** work: deleting the `channel` file does not switch updates off, it only makes the updater look in another place.

## Remove everything

> **Your saves stay.** But a farm that you played with the mod may not load in the plain game, above all if you built the second house. We did not test this. Keep your backup; with the mod installed again, the farm should load as before.

### Windows

1. Close the game and open PowerShell. Wait at least a minute, then run this. Go on only when it prints nothing. (An update may still be installing, and two programs must not write the game's `assets.zip` at the same time.)

   ```powershell
   Get-Process ModsOfMistriaInstaller-cli -ErrorAction SilentlyContinue
   ```
2. Set the short names. Change the first line if your Steam library is somewhere else.

   ```powershell
   $game = "C:\Program Files (x86)\Steam\steamapps\common\Fields of Mistria"
   $app  = "$env:LOCALAPPDATA\MistriaMultiplayer"
   $data = "$env:LOCALAPPDATA\FieldsOfMistria"
   ```

3. Remove the mod.

   ```powershell
   Remove-Item "$game\mods\Multiplayer", "$game\mods\MistriaTogetherBilder", "$game\momi-mp-backup" -Recurse -Force -ErrorAction SilentlyContinue
   ```

4. Get the original game data back. **This takes all MOMI mods out of the game**, also other ones. (If you use other mods, run it without `--uninstall`: it then builds the game again with the mods that are left.)

   ```powershell
   $env:EXIT_ON_COMPLETE = "true"; Push-Location $game; & "$app\momi\ModsOfMistriaInstaller-cli.exe" --uninstall | Select-Object -Last 3; Pop-Location
   ```

   It must say "All mods uninstalled". (Ignore "Press any key".) If it also says `Could not find Fields of Mistria location`, nothing was removed: check the folder in the short names.

5. Put the original Steam file back, but only if our loader is still in the game folder. (If Steam already put its file back, ours would be older: then only our copy is deleted.)

   ```powershell
   if ((Test-Path "$game\steam_api64.dll") -and -not (Select-String -Path "$game\steam_api64.dll" -Pattern "MPSHIM-PROXY-1" -SimpleMatch -Quiet)) { Remove-Item "$game\steam_api64_orig.dll" -ErrorAction SilentlyContinue } else { Move-Item "$game\steam_api64_orig.dll" "$game\steam_api64.dll" -Force }
   ```

   If you see an error, step 9 puts the original back.

6. Keep the backups that the script made. (An error "cannot find path" means that there are none.)

   ```powershell
   Move-Item "$app\backups" "$env:USERPROFILE\Mistria-Old-Backups"
   ```

7. Delete the mod's own folder. (Do you have own wardrobe pictures? They are in its folder `sprites`. Copy them out first.)

   ```powershell
   Remove-Item $app -Recurse -Force
   ```

8. Delete the co-op files next to your saves. **Skip this if you may play the shared farm again:** the second folder holds co-op data of your farms, such as your partner's character.

   ```powershell
   Remove-Item "$data\momi_mp", "$data\mod_data\mistria_together" -Recurse -Force
   ```

9. In Steam: right-click the game > *Properties* > *Installed Files* > *Verify integrity of game files*. This makes sure that every game file is the original.
10. After that you can delete `assets.bak.zip` in the game folder, if it is there. It belongs to the mod installer. Automatic updates also leave a large copy of the game archive there, `assets.zip.mpbak`; Steam does not remove it.

    ```powershell
    Remove-Item "$game\assets.bak.zip", "$game\assets.zip.mpbak" -ErrorAction SilentlyContinue
    ```

### Linux

1. Close the game.
2. In Steam: right-click the game > *Properties* > *General*, and clear *Launch options*.
3. Do steps 1 and 2 of [Linux by hand](#linux-by-hand) (start `bash`, set the short names).
4. Get the original game data back. **This takes all MOMI mods out of the game**, also other ones.

   ```bash
   env HOME="$APP/momi-home" EXIT_ON_COMPLETE=true "$APP/momi/ModsOfMistriaInstaller-cli-linux" --uninstall | tail -n 3
   ```

   It must say "All mods uninstalled". (Ignore "Press any key".) If it also says `Could not find Fields of Mistria location`, nothing was removed: check the folder in the short names.

5. Delete the loader.

   ```bash
   rm -f "$LOADER/libmpshim.so"
   ```

6. Keep the backups that the script made. (An error "No such file" means that there are none.)

   ```bash
   mv "$APP/backups" "$HOME/Mistria-Old-Backups"
   ```

7. Delete the mod's own folder. The game is only linked there and is not deleted. (Do you have own wardrobe pictures? They are in its folder `sprites`. Copy them out first. Other mods in `momi-home/mistria-mods` are deleted too: copy them out first as well.)

   ```bash
   rm -rf "$APP"
   ```

8. Delete the co-op files next to your saves. **Skip this if you may play the shared farm again:** the second folder holds co-op data of your farms, such as your partner's character.

   ```bash
   rm -rf "$DATA/momi_mp" "$DATA/mod_data/mistria_together"
   ```

9. In Steam: right-click the game > *Properties* > *Installed Files* > *Verify integrity of game files*. This makes sure that every game file is the original.
10. After that you can delete the copy that the mod installer kept in the game folder.

    ```bash
    rm -f "$GAME/assets.bak.zip"
    ```

If the mod installer is already gone, step 9 alone brings the plain game back.

## Common mistakes

| Problem | What to do |
|---|---|
| Your partner cannot join, "Different mod versions: you have …" | Both need the same mod version. Compare the version on the title screen. |
| The official MOMI 0.18.0 is used | It does not work with game 1.0.9. Use the build from the download step (0.18.0-mt.1). |
| MOMI does not find the game, or names another folder | Windows: step 14 must run from inside the game folder. If you have two copies of the game, MOMI may take the one in the usual Steam folder. Linux: do step 14 again with the right `GAME`. |
| MOMI says `skipped mod 'mistria_together…'` or `seam staging failed` | The mod does not fit this game version. Take the newest beta, or wait for one. It also happens when old files were left in the unpacked folder (for example `defines function … more than once`): delete the folder and unpack again. |
| Linux: MOMI says `compile gate: OK`, but `Installing Multiplayer` is missing | Is there a folder `mods` in the game folder? Then MOMI reads only that one. Move it away and run step 15 again. |
| The mod's folder is nested (`Multiplayer/Multiplayer`) | The old folder was still there when you copied. Do the "remove an older copy" step, then copy again. |
| Windows: step 7 says `False` | Our loader is already there, or the package does not know your game version. [Update by hand](#update-by-hand), step 4, tells you which. |
| Windows: the original Steam file is lost (step 15 done twice) | Delete both files, `steam_api64.dll` and `steam_api64_orig.dll`. Let Steam verify the game files, then start again at step 7. |
| Windows: Defender or Smart App Control removes a file | The mod's files are not signed. If Smart App Control is on, it blocks them, and the mod cannot run on this PC. We do not advise turning protection off for a mod. |
| Linux: the game does not start, or starts without co-op | The launch option must be one single line, with the straight quotes. The path in it must be the one from step 20. |
| After a game update the *Co-op* button is gone | Normal: Steam replaced the game files. Do the update by hand, or use the script as described in [After a game update](Updates.md#after-an-update-of-fields-of-mistria). |

If you get stuck, delete the file `channel` in `FieldsOfMistria/momi_mp` and run the script. It then does the whole installation again. (With that file there, it may only say "Already on beta".) For help, see [Troubleshooting](Troubleshooting.md). To build the files yourself, see [Building](Building.md).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
