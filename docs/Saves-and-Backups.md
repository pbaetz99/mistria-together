[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Saves and backups

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta12), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

## Whose save is the shared farm?

**The host's.** Everything that happens in the shared world is saved on the host's PC. The partner keeps their own character, tools, inventory, skills and hearts.

## Where the saves are

| System | Saves folder |
|---|---|
| Windows | `%LOCALAPPDATA%\FieldsOfMistria\saves` |
| Linux (Steam) | `~/.local/share/FieldsOfMistria/saves` |
| Linux (Steam as Flatpak) | `~/.var/app/com.valvesoftware.Steam/.local/share/FieldsOfMistria/saves` |

On Windows, paste the path into the Explorer address bar. On Linux, folders that start with a dot are hidden; in most file managers Ctrl+H shows them.

## What gets backed up

| When | What | Where |
|---|---|---|
| Every time you run Setup | A copy of your saves folder | Windows: `%LOCALAPPDATA%\MistriaMultiplayer\backups`<br>Linux: `~/.local/share/MistriaMultiplayer/backups` |
| Before the partner joins | The partner's game saves a backup of their own farm before the host's world replaces it | In the game: *Load Game*, tag **Backup** |
| Before an update installs (Windows) | The old mod, so a failed update can be undone | Handled by the helper |
| Extension Kit, before building into the game | Your saves | See [Extension Kit](Extension-Kit.md) |

Making your own copy of the saves folder before big changes never hurts.

## Save tags in *Load Game*

| Tag | Meaning |
|---|---|
| **Co-op host** | A shared farm that you host. *Continue* in the co-op flow loads these. |
| **Co-op guest** | Your copy of a farm that someone else hosts. |
| **Backup** | A backup the mod made, for example before you joined. |
| *(none)* | A normal solo save. |

## The partner's copy of the shared farm

When you join, your game keeps a copy of the host's farm as a **Co-op guest** save. It exists so your character and your own progress have a home.

- Each time you join, the host's current world replaces the world in that copy. Your character, inventory and hearts stay yours.
- Progress made **alone** on that copy (crops, chests, quests in the shared world) is lost the next time you join.
- **From 5.5.10 on (in progress):** a guest copy can no longer be played alone. It opens only together with the host. The host can still play the shared farm alone.

## Moving the partner's solo progress to the shared farm

Sometimes the partner has played the shared farm alone and the host wants to keep that progress. The idea: the partner's world becomes the world for one session, and the usual host's game saves a copy of it.

1. Close the game on both PCs and **make a copy of both saves folders**.
2. The partner hosts: *Co-op → Open my farm*, then *Load Game* and the save with the progress.
3. The usual host joins that farm.
4. Play until evening, go to bed together and sleep through one night. The new day is saved on both PCs.
5. The usual host's game now has that world, with the usual host's own character, as a **Co-op guest** save.

From here you have two simple options:

- **Keep it this way:** the partner stays the host from now on.
- **Switch back:** the usual host wants to host this world again. Turning a guest copy into a host save is not a button in the game yet. Ask for help (see [Troubleshooting](Troubleshooting.md)) and keep your backups.

Shared money follows the host of that session, so the result has the money of the world you loaded.

## Extensions and saves

A save made with an extension package switched on needs that package to load. See [Extension Kit](Extension-Kit.md). Always test extensions on a new farm, never on your real one.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
