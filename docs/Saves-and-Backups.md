[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Saves and backups

For the 1.0 beta (1.0.0-beta16). It is a test version, so make your own copy of the saves folder now and then.

## Whose save is the shared farm?

**The host's.** It holds everything:

- the shared world: farm, village, story, money, quests, farm rules,
- the host's character,
- the **joining player's character**: look, bag, tools, skills, hearts, letters, mount, pet and more.

So the host's save is the one to back up.

**How the joining player is recognized:** by the Steam account. That means:
- On a new PC, the character is still there when you join over Steam.
- When you [join by address](Playing-Together.md#join-by-address-home-network-or-vpn), there is no Steam account to go by, and the character is **not** kept in the host's save.

Status: **Works** in our lab with a Steam stand-in; not checked over real Steam yet. Moving a character from one shared farm to another is not possible.

## Where the saves are

| System | Saves folder |
|---|---|
| Windows | `%LOCALAPPDATA%\FieldsOfMistria\saves` |
| Linux (Steam) | `~/.local/share/FieldsOfMistria/saves` |
| Linux (Steam as Flatpak) | `~/.var/app/com.valvesoftware.Steam/.local/share/FieldsOfMistria/saves` |

The joining player's character is in the folder `mod_data/mistria_together/saves`, next to `saves`. **If you copy a shared farm by hand, copy both folders.**

On Windows, paste the path into the Explorer address bar. On Linux, folders that start with a dot are hidden; in most file managers Ctrl+H shows them.

## Save tags in *Load Game*

| Tag | Meaning |
|---|---|
| **Co-op host** | A shared farm that you host. |
| **Co-op visit** | Your temporary save of a farm that someone else hosts. |
| **Co-op guest** | The same, from an older version. Normally hidden in the list. |
| **Backup** | A backup of your own farm that the mod made before co-op. |
| **Emergency** | Saved in the moment the game hit an error. |
| *(none)* | A normal solo save. |

## The joining player's copy

- Your game keeps a temporary copy of the shared farm, the *Co-op visit* save.
- It is only for playing **together with the host**. What you do there alone does not count. If you open it without the host, the game takes you back to the title.
- Each time you join, you get the host's world and your character from the host's save.
- Join from the **title screen**: your solo farms are then not touched. If you join while your own farm is open, **that farm turns into the visit copy**. The game saves a *Backup* first; load that to get your farm back.

Do you have a *Co-op guest* save from 5.5? When you join that farm again, your character moves into the host's save. The old save is kept as a backup.

**Your save list is full?** Then you cannot join. Delete a farm you no longer need, or move it out of the saves folder.

## What gets backed up

| When | What | Where |
|---|---|---|
| Installing the beta by hand | Saves, mod and mod data | `backups` folder, name `vor-beta-<time>` |
| An update on Linux | Saves and mod | `backups` folder, name `vor-update-<version>-<time>` |
| An update on Windows | The old mod, **not** your saves | Handled by the updater |
| Before co-op | The farm you have open: once when you first host it, and each time you join from your own farm | *Load Game*, tag **Backup** |
| The game hits an error | The farm as it was at that moment. Only for the host and in solo play. | *Load Game*, tag **Emergency** |

"vor" is German for "before". The `backups` folder is here:

| System | Backups folder |
|---|---|
| Windows | `%LOCALAPPDATA%\MistriaMultiplayer\backups` |
| Linux | `~/.local/share/MistriaMultiplayer/backups` |

The installer keeps its newest three backups and deletes older ones of its own. It never touches other files there. Want to keep one for good? Copy it somewhere else.

An emergency save cannot be made when the game freezes, during a day change or a story scene, or in the second after you chose a stable for an animal.

## Bring a backup back

This puts back **all** saves and mod data from that time, also your solo farms. The state from before is saved first.

1. Close the game.
2. Open a terminal (Windows: PowerShell) in the unpacked beta folder.
3. Without a time, the command only lists the backups. Then run it again with the time you want.

**Windows**
```
powershell -ExecutionPolicy Bypass -File Beta.ps1 -Action Restore
powershell -ExecutionPolicy Bypass -File Beta.ps1 -Action Restore -Stamp 20261224-153000
```

**Linux**
```
bash beta.sh restore
bash beta.sh restore 20261224-153000
```

This works for the `vor-beta-…` backups. From a `vor-update-…` backup, copy the `saves` folder back by hand. It does not contain the joining player's character. Use a `vor-beta-…` backup if you need that too.

## Extensions and saves

Extension packages are not part of the beta. A save made with one needs that package to load, see [Extension Kit](Extension-Kit.md).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
