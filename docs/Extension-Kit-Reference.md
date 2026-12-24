[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

**Extension Kit:** [Overview](Extension-Kit.md) · [Studio](Extension-Kit-Studio.md) · **Reference**

# Extension Kit: Reference

> **Status: Partly.** Experimental, made for the older 5.5, **not part of the 1.0 beta**, no download at the moment, not checked with beta14. See the [overview](Extension-Kit.md).

File, folder and key names are German, exactly as the kit uses them. The full German guide (`ANLEITUNG.md` / `ANLEITUNG.html` in the kit) has every detail and a worked example.

## Work folder

Everything you make lives in `Meine-Erweiterung`.

| Folder or file | Contents |
|---|---|
| `erweiterung.toml` | Who the package is: `name`, `praefix`, `home`. |
| `tabellen\` | The kit's tables: `figuren.toml`, `tueren.toml`, `laeden.toml`, `welt.toml`, `musik.toml`, `story.toml`. |
| `spieldaten\` | Content in the game's own format: `items\`, `stores.toml`, `fish.toml`, `lights.toml`, `monsters\`, `object_prototypes\`, quest files. |
| `gespraeche\` | Dialogues as `.txt`, several blocks per file. |
| `szenen\` | Scene scripts as `.txt`. |
| `karten\` | Your places as Tiled maps (`.tmx`). |
| `kachelsaetze\` | Your own tilesets (`.png` with `.tsx`, 16 × 16 tiles). |
| `bilder\` | Your own images: `figuren\<name>\` (7 PNGs per villager), `kartenseiten\`, `gegenstaende\`. |
| `vorlagen\` | Templates to copy from, one per kind of content. Never built. |
| `Baukasten.tiled-project` | The ready Tiled project. |

Made by the kit, never edit by hand: `spielinhalte\` (pulled game content), `_bau\` (built package), `_weitergabe\` (zip for your partner), `Sicherungen\` (copies of your work, the last ten), `Pruefbericht.txt`, `Werkzeug-Fehler.txt`.

## Name, prefix, home

```toml
name = "slice1"        # a-z, 0-9, _
praefix = "mt_s1_"     # prefix of every id you create
home = "zz_mt_dorf"    # default place for the tables
```

- **`praefix`**: every map, quest, dialogue, item and fact you create starts with it, so nothing collides with the game. Lowercase words and digits, separated and ended by `_`, at least 4 characters, and not starting with a word the game uses itself (for example `adeline_`, `gold_`, `farm_`). Quests and facts without your prefix are ignored by the extension.

## Package header (`paket.toml`)

```toml
format = 1                 # format of the mod; a different value: package stays off
name = "slice1"            # 1 to 32 characters, a-z0-9_
home = "zz_mt_dorf"
praefix = "mt_s1_"
probe = [1]                # exactly one entry, guards against a known table-doubling quirk
kennung = "a1b2c3d4e5f6"   # written by the kit: checksum of the whole package
```

### Package identity

```
<name>:<places>.<items>.<objects>.<shops>.<hash>[.<kennung>]
```

The hash covers all tables (`paket`, `tueren`, `figuren`, `laeden`, `welt`, `musik`, `story`) and the quest files named in `story.toml`, in a canonical form (key order does not matter). `kennung` adds a checksum of everything else (images, maps, texts). Any change gives a new identity. A partner without a package reports `none:…`, an unusable package `bad:…`. Co-op only runs when both identities match.

## Tables

General rules:
- Only inline arrays (`a = [1, 2]`, `plan = [{ … }, { … }]`). `[[…]]` arrays are refused (the game would read them twice).
- One table per entry (`[name]`), keys in lowercase with `_`. Unknown keys are ignored; an unknown condition is an error.
- Points are named points in a map (objects in the point layer in Tiled). `ort` is a place name of the game (for example `town`) or your own; without `ort`, `home` applies.

| Table | Purpose | Key ideas |
|---|---|---|
| `tueren.toml` | Doors and gates | `ort`, `punkt`, offset `dx`/`dy`, target `ziel`, facing `richtung`, size `breite`/`hoehe`, conditions `sichtbar` and `offen`, images for closed/open, texts. Every target place needs a way back. |
| `figuren.toml` | Villagers | `name`, `sprite`, `ort`, schedule `plan` (by hour, point, inside or not, waypoints), gifts `geliebt`/`gemocht`/`ungeliebt`, `herzen`, default dialogue, dialogue `regeln` with `wenn` and `danach` (start quests, advance quests, set facts). Optional heart thresholds and points. |
| `laeden.toml` | Shop stands | `punkt`, `ort`, opening hours `von`/`bis`, `abwesend` fact. Wares are in `spieldaten\stores.toml`. |
| `welt.toml` | World spots | `art` = `sammeln` (forageable), `objekt` (for example ore), `monster` (once per player per day and spot), `vogel` (bird perches). Points are numbered `<punkte>1` … `<punkte>N`. |
| `musik.toml` | Music by condition | Only takes effect in the dungeon. For a place's music, set the `musik` property of the map in Tiled. |
| `story.toml` | Story | `quests_dateien`, `szenen` (based on a game scene), `briefe` (letters, can start a quest and carry items), `brett` (quest board), `kisten` (donation boxes), `ziele` (goals such as greeting villagers or standing on two plates together). |

Rewards: gold is shared, items and recipes are given once per player, renown is shared (counts at the next day).

## Conditions

Used in `wenn`, `offen`, `sichtbar` and `ausloeser`. All checks in a table must be true; no table means true.

| Key | True when |
|---|---|
| `quest_fertig = "q"` | quest is done |
| `quest_aktiv = "q"` | quest is running |
| `quest_neu = "q"` | quest is neither running nor done |
| `stufe = "q:n"` | quest is running and at stage n (from 0) |
| `stufe_ok = "q"` | quest is running and the stage is fulfilled |
| `ein_quest_neu = ["a", "b"]` | at least one of the quests is new |
| `fakt = "f"` / `kein_fakt = "f"` | world fact is set / not set |
| `ort = "loc"` | the player is in this place |
| `von_stunde = n` / `bis_stunde = n` | game hour from n (inclusive) / until n (exclusive) |
| `herzen = "id:points"` | the villager has at least this many heart points with one of the players |
| `brett_fehlt = true` | the town's quest board is missing |

## Dialogues and scenes

- **Dialogues** are text files in `gespraeche\`. Per villager there are dialogues per heart level (`<praefix><id>_talk_h0`, `_h2`, `_h4`) and gift reactions.
- **Scenes** are scripts in `szenen\<name>.txt`, registered in `story.toml` under `[szenen.<name>]`. Lines such as `figur:` (place a character on a point), `kamera:` (follow a character), `sprecher:` (who speaks) and `fakt:` (set a fact). Each scene needs an `ort:` line. Scenes play together for both players, like the game's own.

## Villager images

Seven PNGs per villager in `bilder\figuren\<name>\`, plus `.meta` files. A villager without own images uses a stand-in sprite from the game (`ersatz`). Item images are 18 × 18 and named `spr_<id>.png`, with an optional `spr_<id>_outline.png`.

## Check rules

`3-Pruefen` reports problems by rule number, file and line, plus "So geht es weiter" (what to do next). Errors block building and sharing; notes (Hinweis) do not.

| Rule | Checks |
|---|---|
| R01 | name, prefix, home; `erweiterung.toml` present |
| R02 | tables readable; unknown table files (note) |
| R03 | no `[[…]]` arrays |
| R04 | references to unknown game ids |
| R05 | pulled game content missing or outdated (note) |
| R06–R16 | maps: format, ground layer, start point, place names, doors and way back, duplicate names, tilesets, points and places that exist |
| R17–R18 | villager images present and the right size |
| R19–R22 | dialogues and quests complete and readable |
| R24 | items complete |
| R25 | scenes readable and complete |
| R26 | no images taken from the game |
| R27–R30 | image format, UTF-8, prefix, path length (notes) |
| R31 | an id that was installed before is missing now |
| R32–R33 | map states and triggers |
| R34–R37 | duplicate ids, missing references, bad characters, wrong value types or unknown conditions |
| R38 | speaker must be a game villager |
| R39–R40 | item image names, several gate labels in one place (notes) |

## Command line

All helper files call `werkzeuge/baukasten.py`. Commands: `einrichten`, `holen`, `pruefen`, `bauen`, `ausprobieren`, `weitergeben`, `einbauen`, `entfernen`, `staende`, `fehlerbericht`, `neu`, `studio`, `selbsttest`.

## In-game switch

*Extension (test)* off means: no doors, villagers, stands, monsters, bird perches, plates, board object or scene requests from the package. Quests, scenes and letters stay registered so saves stay readable; their conditions include the switch.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
