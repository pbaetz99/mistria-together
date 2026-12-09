# Plan: Die Figur der Joinerin im Spielstand des Hosts (S48)

Stand 08.12.2026. Nur Entwurf: Spielcode gelesen, nichts gestartet, nichts gebaut, kein Labor. Die Gegenprüfung ist
eingearbeitet (Abschnitt 14).
Grundsatz (Nutzer, 07.12.2026): Nur der Spielstand des Hosts zählt. Er hält auch die Figur der Joinerin; sie selbst
hat nur einen temporären Stand, dessen Verlust nichts kostet. Dieser Entwurf legt die Einzelheiten fest (Tor E14),
ist Vorgabe für S49 (Bau), S50 (Migration), S13 (Netz), S27 (eigene Herzen), S30/S31 (Geld), S04 und S52.

Kürzel: `<Referenz>` = entpackter Spielcode Build 25915137 (nur lesen), `Mod` = `mod/gml/`.
Gelesen: `<Referenz>/gml/scripts/Serialization/SaveGame.gml` (ganzes Speichern),
`.../GameplaySystems/Cycle/LoadGame.gml` (ganzes Laden), `.../Player/Ari.gml` (`serialize_stats`, Felder der Figur),
`.../NPCs/Npc.gml` (`serialize`), `.../Inventory/Inventory.gml`, `.../Items/LiveItem.gml`, `.../Inbox.gml`,
`.../Cycle/NewDay.gml`, `Pet.gml`, `Dates.gml`, `Data/GameStats.gml`, `Serialization/Patches.gml`, dazu MMAPI 0.18
(`mmapi_modsave.gml`) und im Mod `MpMenu.gml`, `MpSaves.gml`, `MpTitle.gml`, `MpWorld.gml`, `MpProgress.gml`, `MpDay.gml`.

## Kurz gesagt

- Ihre Figur liegt als eigene Datei **neben** dem Host-Stand, nicht im Stand, und zwar **eine je Speicherdatei**
  (Autosave, jeder Tagebuch-Stand, Sicherung). Wer einen älteren Stand lädt, bekommt ihre Figur von damals. Der
  Stand lädt weiter ohne Mod (I5).
- Die Figur hat die Form, die das Spiel selbst speichert (gleiche Feldnamen, gleiche Lese- und Schreibfunktionen),
  geteilt in 14 Abschnitte. Geschätzte Größe: rund 100 KB üblich, rund 560 KB im schlimmsten Fall (Post eines sehr
  langen Spiels), ohne die Bilder der Date-Fotos.
- Beim Beitritt kommt die Figur mit der Weltkopie und wird hinter derselben Blende gesetzt. **Der Host gewinnt
  immer,** auch wenn er neu lädt, während ihr Spiel weiterläuft.
- Während der Sitzung schickt sie geänderte Abschnitte spätestens nach 30 Sekunden (Inventar und Werte sofort, wenn
  ein Gegenstand den Besitzer wechselt), dazu beim Schlafen, beim Verlassen und wenn der Host speichert. Auf die
  Platte kommt die Figur **nur, wenn der Host speichert** (und einmal am Morgen danach). Stürzt der Host ab, ist
  der Tag für beide weg, wie in Stardew; es entstehen keine doppelten Gegenstände.
- Erkannt wird sie an einem Schlüssel, den das Netzteil aus ihrer SteamID rechnet. Der Mod und die Datei sehen nur
  den Schlüssel, nie die SteamID. Schlüssel und Salz gelten unter I8 trotzdem wie die SteamID selbst. Im Labor und
  über Adresse gilt die Installationskennung, die es schon gibt.
- Ihre heutige Figur wandert beim ersten Beitritt von selbst hinüber: Ihr Mod lädt ihren heutigen Gast-Stand wie
  bisher und schickt die Figur einmal. Nichts wird dabei überschrieben, der Rückweg bleibt offen.
- **Abbruchkriterium:** nicht erreicht. Nach dem Code lässt sich jedes Feld von außen setzen, mit zwei Ausnahmen
  (Name in der Dialog-Laufzeit, Startraum). Beide sind ohne Umweg gelöst (Abschnitt 0). Im Spiel
  geprüft ist das nicht; S49 beginnt deshalb mit dem Fall HS0.

## 0. Befund: Was speichert das Spiel, und lässt es sich von außen setzen?

Das Spiel hat keine eigene „Figur speichern“-Funktion. `save_game` schreibt sieben Dateien in den Stand (`header`,
`gamedata`, `player`, `npcs`, `quests`, `game_stats`, `date_photos`); die Figur ist darüber verteilt, und die Datei
`player` hält auch Dinge der Welt (Haus-Ausbau, Tapeten, Fundbüro). `Ari.gml` selbst kennt nur `serialize_stats` und
`deserialize_stats`. Abschnitt 1.3 ordnet deshalb **jeden** gespeicherten Schlüssel zu.

`load_game` setzt die Figur durch einfache Zuweisungen und durch Funktionen, die auch im laufenden Spiel gehen:

| Teil | So setzt es das Laden | Beleg, dass es im laufenden Spiel geht |
|---|---|---|
| Werte | `ARI.deserialize_stats` | reine Zuweisungen; Anzeige wie in `set_health`, `set_stamina` |
| Inventar, Rüstung | `Inventory.deserialize` (ändert die Größe mit) | der Mod setzt so schon die Siegel-Inventare (`mp_progress_snapshot_apply`) |
| Aussehen | `player_animation_assets_deserialize`, dann Aufbau | `obj_ari.change_preset` baut die Figur im Spiel neu |
| Pronomen | `ARI.deserialize_pronouns` | das Anpassungsmenü ruft `local_set_pronouns` im Spiel |
| Listen (Rezepte, Gegenstände, Tutorials …) | `deserialize_array_bool`, `apply_struct_to_array` | reine Felder |
| Post | `Inbox.deserialize` (hängt an) | vorher leeren; der Mod liest `ARI.inbox.contents` schon |
| Zustände | `StatusEffectManager.deserialize` | vorher alle beenden (`cancel`), wie `Ari.on_new_day` |
| Reittier, Tier | Struct füllen, `PET.deserialize` | reine Felder. `mount_mirroring_animal` liest das Spiel aus `ARI.mount_mirroring_animal` (`AnimalMenu.gml:627`), das Laden schreibt es aber nach `ARI.mount` (`LoadGame.gml:320`): Wir setzen das ARI-Feld, und nur, wenn es das Tier beim Host gibt, sonst leer |
| Dorfbewohner-Werte | `Npc.deserialize` (wir setzen nur 6 Felder) | der Mod setzt sie heute live (`mp_prog_npc_apply`); angewandt erst ab S27 (Abschnitt 4) |
| Persönliche Fakten, Szenen | `T2R.write`, `MIST.scene_history` | der Mod schreibt beides live (`mp_apply_world_facts`) |
| Abgeleitetes | `ARI.build_almanac_items_remaining()`, `ARI.set_pinned_spell`, `refresh_achievements()` | gewöhnliche Aufrufe; dazu Lebens- und Ausdaueranzeige und Schnellleiste neu zeichnen |

**Nur beim Laden setzbar** sind nach dem Code zwei Dinge:

1. **Der Name in der Dialog-Laufzeit.** `T2R.new_game(ARI.name)` übergibt den Namen einmal beim Laden an nativen
   Code; `load_game` überspringt `ari_name` und `ari_birthday` ausdrücklich beim Zurückschreiben der Fakten.
   `ARI.name` ist ein gewöhnliches Feld, aber kein Menü setzt es im laufenden Spiel (nur New Game, das Laden und
   Debug-Code). Der Geburtstag wirkt dagegen laufend über `ARI.birthday` (`is_ari_birthday`, `T2r.gml:107`) und
   lässt sich setzen. Lösung ohne Umweg: Sie betritt das Spiel immer über einen Stand oder eine
   Charaktererstellung, die den Namen der Figur schon trägt (Abschnitt 4 und 6).
2. **Der Startraum.** Das Spiel betritt den Raum der gespeicherten Position, bevor die Welt steht; außerhalb des
   Hauses stürzt das ab (`mp_save_position`). Lösung: Sie startet immer im Haus (Abschnitt 7).

**Umweg, falls HS0 für einen Abschnitt rot wird** (Vorgabe des Plans): Der Mod setzt die Figur, speichert sofort ihren
temporären Stand (`save_game`) und lädt ihn neu. Damit setzt das Spiel selbst alles beim Laden. Einen Stand von außen
zu erzeugen geht nicht (natives Speicherformat; `vault_validate` markiert einen fremden Stand zudem als verändert,
`LoadGame.gml:2-7`). Kosten: ein zusätzliches Speichern und
Laden beim Beitritt, also grob eine zweite Ladezeit auf ihrem Laptop (zu messen in HS13), und das nur bei dem
Beitritt, bei dem die Figur vom Host von ihrem Stand abweicht.

**Nicht mit übernommen wird, was das Spiel nach einem Update an alten Ständen repariert** (`Patches.gml` arbeitet auf
der Standdatei, nicht auf einem Struct). Die Figur trägt deshalb die Spielversion; siehe Risiken.

## 1. Datenmodell je Spieler

### 1.1 Hülle

Datei `mod_data/<Mod>/saves/<Präfix>-<Kennung>.fh.json`, **eine je Speicherdatei** des Hosts (Abschnitt 2). `<Präfix>`
wie bei der Beidatei (`mmapi_modsave_prefix`). `<Kennung>` ist der Teil von `ctx.save_path` hinter `game-<Präfix>-`
ohne `.sav`: `autosave`, die Nummer eines Tagebuch-Stands, `1000000001` für die Sicherung. Das ist derselbe
Schlüssel wie für die Bank (`docs/PLAN-MONEY.md` 4.1). Kompaktes JSON:

```
{ "ver": 1,                       Formatversion der Datei
  "fp": { "wcal": <Zeit>, "wclk": <Zeit> },   Fingerabdruck: Kalenderzeit und Uhr des Host-Stands, zu dem die Datei gehört
  (Stand S49: `save.game_loaded` feuert vor dem Setzen von Kalender und Uhr. Unter den Generationen mit gleichem `wcal` gilt die mit der nächstliegenden `wclk` (zwei Speicherstände desselben Tages), bei Gleichstand die erste; passt keine, gilt die neueste als `stale`)
  "figs": [ { "keys": ["s:<32 hex>", "c:<16 hex>"],   Abschnitt 3
              "name": "<Name der Figur>",            nur für die Rückfrage beim Host
              "rev": <Zähler>, "cal": <Zeit>,        ihr Zähler und ihr Spieltag beim letzten Teil
              "eod": true|false,                     letzter Stand ist „vor der Nacht“
              "gv": "<Spielversion>", "mv": "<Mod-Version>",
              "sec": { "<Abschnitt>": { ... }, ... } } ] }
```

Die Beidatei selbst (`mt_modsave_data`) bekommt nur einen kleinen Block `fh: { ver, salt, mig }` (Abschnitte 3 und 8)
und bleibt klein, weil die Ladeliste sie für jeden Stand liest (`mt_save_tag`).

Höchstens 8 Figuren je Datei, je Abschnitt höchstens 256 KiB, je Figur höchstens 1 MiB ohne die Foto-Bilder (eigene
Grenze in 1.2). Unbekannte Abschnitte und Schlüssel verwirft der Host. `ver` größer als bekannt: Datei bleibt
liegen, nichts wird überschrieben, Hinweis im Log.

**Keine Grenze greift still.** Was eine Grenze überschreitet, wird nicht abgelegt, und der vorige Stand des
Abschnitts bleibt. Beide sehen einmal einen Hinweis, welcher Teil ihrer Figur gerade nicht gesichert wird, und es
gibt einen Diagnose-Eintrag.

### 1.2 Abschnitte

Form überall: **wie das Spiel sie selbst speichert** (gleiche Schlüssel wie in der Datei `player`), gelesen mit den
Speicherfunktionen des Spiels, gesetzt mit seinen Ladefunktionen. Zwei Abweichungen: Zählfelder ohne Wert fehlen
(`items_sold`, `monsters_killed` nur Einträge über 0), und die Statistik ist gekürzt (`stats`).

| Abschnitt | Inhalt | Grenzen beim Host |
|---|---|---|
| `id` | `name`, `birthday`, `pronouns` | Name höchstens 40 Zeichen, ohne Zeilenumbruch |
| `look` | `presets`, `preset_index_selected` | höchstens 16 Sätze, je 32 Teile, nur bekannte Teile |
| `core` | alles aus `serialize_stats` außer `renown`; `gold` und ab S30 `gq`, `hk` siehe 1.4 | Zahlen im Wertebereich, `status_effects` höchstens `StatusEffectId.LEN` |
| `inv` | `inventory`, `armor` | höchstens die größte Taschengröße des Spiels und 5 Rüstungsplätze, bekannte Gegenstände, Stapel bis `max_stack` des Gegenstands, Prüfung wie `mp_ql_item_sane` |
| `book` | `skill_xp`, `perks`, `spells_learned`, `pinned_spell`, `items_acquired`, `items_sold`, `monsters_killed`, `recipe_unlocks`, `recipes_created`, `morning_recipe_unlocks`, `tutorials_seen`, `legendary_fish_caught`, `cosmetic_unlocks`, `seen_cosmetics`, `annual_item_purchase_bans`, `animal_variant_unlocks`, `animal_cosmetic_unlocks`, `pet_cosmetic_sets_unlocked`, `pet_skin_unlocks`, `date_unlocks`, `date_history`, `song_unlocks`, `song_overrides`, `dyn_song_overrides`, `bell_sound`, `quest_artifacts`, `crown_cooldown`, `pending_renown_entries`, `renown_reward_inventory`, `secret_narrows`, `secret_beach`, `secret_tower`, `disable_break_ups`, `disable_break_up_letters`, `playtime` | Listen höchstens so lang wie das zugehörige Enum, nur bekannte Namen, `skill_xp` geklammert wie beim Laden |
| `mail` | `inbox` (Pfad, gelesen, entnommen) | höchstens 2 048 Briefe, nur bekannte Pfade. Die Zahl der Briefe im Spiel reicht als Grenze nicht: 36 wiederholen sich, und das Spiel leert die Post nie (`Inbox.gml:106-116`). Nie kürzen: Ein fehlender einmaliger Brief käme am nächsten Morgen samt Beigabe erneut |
| `day` | Tagesmerker: `ate_soup`, `world_fountains`, `used_wishing_well`, `festival_date_partner`, `has_seen_treasure_level_today`, `has_seen_ritual_level_today`, `has_seen_arena_level_today`, `has_gossiped_today`, `used_object_today`, `has_left_house_today`, ihr Teil von `scenes_played_today` | Wahrheitswerte und kurze Listen |
| `home` | `last_bed_used`, `save_position`, `dir` | bekannter Ort; benutzt wird die Position nur in einem Hausraum |
| `mount` | `mount` | bekannte Art, Name höchstens 40 Zeichen |
| `pet` | aus `gamedata.pet`: `variant`, `sex`, `name`, `job`, `items_to_pop`, `cosmetic`, `heart_points`, `has_eaten`, `has_been_pat` | bekannte Werte, wie `PET.deserialize` prüft |
| `npc` | je Dorfbewohner `heart_points`, `gift_flag`, `talk_flag`, `times_spoken_today`, `gifts_given`, `known_gift_preferences` | 34 Einträge, Herzpunkte im Wertebereich. Gespeichert ab Version 1, angewandt erst ab S27 (Abschnitt 4) |
| `facts` | ihre persönlichen Fakten aus `t2_world_facts` nach der Regel `mp_prog_personal_rule` (S27 ergänzt sie), ohne die abgeleiteten (`gold`, `health`, `stamina` …) | höchstens 512 Namen, Wert Zahl, Wahrheitswert oder kurzer Text |
| `scenes` | ihr Teil von `scene_history`: `MP_LOCAL_SCENES`, ab S27 dazu die Szenen, für die `mp_scene_mine` gilt | nur bekannte Szenen |
| `stats` | aus `game_stats` nur, was das Spiel wieder liest: Anzahl von `items_cooked`, `items_woodcrafted`, `items_forged`, `bugs_caught`, `fish_caught`, `crop_harvests`; `enemies_killed`, `gross_essence`; `animals`; die letzten 200 `purchases`; die verschiedenen Gegenstände aus `items_eaten`; `income` als eine Summe | Zahlen ab 0, Listen begrenzt |
| `photos` | `date_photos`: je Foto `npc`, `date`, `timestamp`. Das Bild reist je Foto als eigener Abschnitt `photos.<i>`, einmal | Reihenfolge fest (Gegenstände tragen den Index); höchstens 256 Fotos; Bild je Foto höchstens 256 KiB, alle zusammen höchstens 8 MiB, außerhalb der Grenze von 1 MiB je Figur. Ein Bild darüber bleibt leer, mit Hinweis (1.1) |

Größe (kompaktes JSON, gerechnet aus den Enum-Größen der Referenz: 2 733 Gegenstände, 169 Perks, 207 Briefe, 34
Dorfbewohner, 416 Aussehen-Teile; ein Inventarplatz rund 225 Byte):

| Abschnitt | üblich | schlimmster Fall |
|---|---|---|
| `core`, `id`, `look` | 8 KB | 11 KB |
| `inv` | 8 KB | 12 KB |
| `book` | 50 KB | 224 KB |
| `mail` | 7 KB | 190 KB (2 048 Briefe) |
| `npc` | 13 KB | 72 KB |
| `facts`, `scenes`, `day`, `home`, `mount`, `pet` | 8 KB | 18 KB |
| `stats` | 6 KB | 24 KB |
| `photos` ohne Bilder | unter 1 KB | 6 KB |
| **Summe** | **rund 100 KB** | **rund 560 KB** |

Zum Vergleich: Die Weltkopie hat rund 2 MB. Die Größe der Foto-Bilder (`animation_compress`) lässt sich aus dem Code
nicht ablesen; HS13 misst sie und die echten Abschnittsgrößen an einem weit gespielten Laborstand.

### 1.3 Vollständigkeit: jeder gespeicherte Schlüssel

F = Figur (steht in 1.2). W = Welt, der Host hält sie. L = bleibt auf ihrer Maschine und darf verloren gehen.

**Datei `player`** (68 Schlüssel)

| Schlüssel | Art | Grund |
|---|---|---|
| `name`, `birthday`, `pronouns`, `presets`, `preset_index_selected` | F | Abschnitte `id`, `look` |
| `farm_name` | W | der Host bestimmt ihn (`mt_farm_lock`) |
| `stats` | F | Abschnitt `core`; die 16 Schlüssel darin stehen in 1.4 |
| `inventory`, `armor`, `inbox` | F | `inv`, `mail` |
| alle in `book` genannten Schlüssel, außer `playtime` | F | `book` |
| alle in `day` genannten Schlüssel, außer `scenes_played_today` | F | `day`; `ate_soup`, `world_fountains`, `used_wishing_well` sind globale Tagesmerker je Maschine |
| `mount`, `last_bed_used`, `save_position` | F | `mount`, `home` |
| `floorings`, `wallpapers`, `size_upgrade`, `upper_floor`, `home_variant` | W | ein Haus für beide; reist schon in der Weltkopie und als `p_hm` |
| `lost_and_found` | W | Fundbüro des Hofs. Reist heute **nicht** mit; ihr Inhalt war schon bisher nur eine eigene Kopie (Fund für S43) |
| `wedding_date`, `proposal_date`, `pending_child`, `children` | W | Verlobung, Ehe und Kinder gibt es einmal je Stand (Tor E2); ihr Mod leitet die Daten aus den geteilten Fakten ab (`mp_prog_on_facts`) |
| `give_magic_key_seed` | ausgelassen | wird immer als `false` geschrieben und nie gelesen |

Im Spiel geladen, aber nie gespeichert: `has_protection_scroll` (ausgelassen wie im Spiel).

**In `stats` (1.4):** `gold`, `essence`, `renown`, `mana_current`, `mana_max`, `status_effects`, `health_current`,
`base_health`, `stamina_current`, `base_stamina`, `free_baths`, `invulnerable_hits`, `end_of_day_status`,
`ancient_inspiration_time`, `ate_perpetual_soup_today`, `perks_active`.

**Datei `gamedata`** (27 Schlüssel)

| Schlüssel | Art | Grund |
|---|---|---|
| `dir`, `playtime`, `pet` | F | `home`, `book`, `pet`. Das Tier wählt jede für sich (`pet_arrival` ist eine lokale Szene) |
| `t2_world_facts`, `scene_history`, `scenes_played_today` | F und W | ihr persönlicher Teil in `facts`, `scenes`, `day`; der Rest ist Welt |
| `date`, `clock`, `weather`, `all_unlocks`, `story_enabled`, `dynamic_grid_count`, `lost_items`, `t2_expirator`, `museum_progress`, `maximum_mines_level`, `daycare`, `farm_expanded`, `pending_day_time_speed_change`, `day_time_speed`, `seals`, `props`, `saturday_market_vendors`, `fish_trap_rarity`, `fish_trap_timestamp` | W | Welt und Einstellungen des Hosts. `props`, `daycare`, `fish_trap_*` reisen heute nicht mit (Fund für S43, nicht Teil der Figur) |
| `random_seed`, `active_mist_sight` | L | Zufall, wird jeden Morgen neu gewürfelt |

Im Spiel geladen, aber nie gespeichert: `cancel_festivals` (`LoadGame.gml:54`); L.

**Datei `npcs`** (16 Schlüssel je Dorfbewohner): `heart_points`, `gift_flag`, `talk_flag`, `times_spoken_today`,
`gifts_given`, `known_gift_preferences` sind F (`npc`). `animation`, `cardinality`, `outfit`, `current_activity`,
`current_routine`, `location_position`, `schedule_name`, `had_arrived`, `simulated_distance_traveled`,
`swap_schedule_request` sind W: Jede Maschine simuliert den Tagesablauf selbst, den Rest gleicht der Dorfbewohner-Sync ab.

**Datei `quests`** (7 Schlüssel): `blackboard`, `completed_quests`, `completion_timestamps`, `request_board`,
`active_quests` sind W (Quests gemeinsam, reisen in der Weltkopie). `manual_quest_unlocks` ist W und reist heute nicht
mit (Fund für S43). `request_board_read_entries` ist L (nur die Lesemarke am Brett).

**Datei `game_stats`:** gekürzt in `stats`. Das Spiel liest davon nur die dort genannten Werte wieder
(`Requirements.gml`, `SellAnimalsMenu.gml`, `AriUtils.gml`, `TextboxMenu.gml`); alles andere sind Protokolle, die
unbegrenzt wachsen. `income` gehört dazu: `game_stats_get_income_total()` summiert es für `Requirement.EarnedGold`,
woran ein Brief und eine Errungenschaft hängen. Es reist als Summe und wird als ein Eintrag `{ amount: Summe }`
wiederhergestellt.

Beim Setzen wird nur aufgefüllt, nie ersetzt: Hat ihr laufender Stand in einer der sechs gezählten Listen weniger
Einträge als die Anzahl, kommen Platzhalter dazu; echte Einträge bleiben stehen, und fehlende Gegenstände aus
`items_eaten` und `purchases` werden angehängt (das Spiel liest beide je Gegenstand). `income` bekommt einen
Eintrag über den Unterschied, wenn ihre Summe kleiner ist.

**Datei `date_photos`:** F (`photos`). **`header`, `info`:** abgeleitet, L.

### 1.4 Gold, Ansehen, Bank

- `renown` bleibt geteilt (Zahlen-Sync `r`), steht nicht in der Figur. `deserialize_stats` setzt es mit; der Mod
  stellt den geteilten Wert danach wieder her, in der Reihenfolge aus Abschnitt 4, Schritt 3.
- `gold` steht ab Formatversion 1 in `core` (ihr Beutel). Solange die gemeinsame Kasse gilt (bis S30), wird der Wert
  gespeichert, aber **nicht angewandt**: Es gilt `progress.gold` aus der Weltkopie. S30 schaltet um, ohne das Format
  zu ändern.
- Die Bank ist Welt. Sie bekommt einen eigenen Block in der Beidatei des Host-Stands und reist in `progress` der
  Weltkopie. Form und Buchungen legt S29 fest.
- Vorgaben aus `docs/PLAN-MONEY.md` 4.7, hier übernommen; sie gelten ab S30 und hängen an Tor E1:
  V1 Die Figur wird nach derselben Regel gewählt wie die Bank (Fingerabdruck je Speicherdatei, Abschnitt 2); passt
  keine Generation, steht ihr Beutel auf 0. V2 Bei neuer Epoche gilt `farmhand` erneut (Abschnitt 4, Schritt 4).
  V3 Eine Figur aus einem heutigen Gast-Stand kommt mit `gold` 0 an; aus einem temporären Stand desselben Hofs gilt
  ihr Gold. V4 `core` trägt neben `gold` die Stromnummern `gq` und `hk`. V5 betrifft nur den Block `money`.

## 2. Ablage

**Empfehlung: eigene Datei neben der Beidatei, im selben Ordner, eine je Speicherdatei, je zwei Generationen.**

- **Eine Figur-Datei je Speicherdatei, nicht je Hof.** Die Beidatei gilt je Hof: MMAPI bildet ihr Präfix nur aus der
  Hof-Kennung (`mmapi_modsave_prefix`). Das Spiel schreibt aber `game-<id>-autosave.sav` und beliebig viele
  Tagebuch-Stände `game-<id>-<n>.sav` (`exact_save_path`), der Mod dazu die Sicherung `game-<id>-1000000001.sav`
  (`mt_hard_save`). Eine Figur-Datei je Hof liefe jedem älteren Stand voraus: Gegenstände und Quest-Belohnungen
  wären doppelt. Deshalb `<Präfix>-<Kennung>.fh.json` zu jeder `.sav`. Der Mod hört dafür selbst auf
  `save.game_saving` und `save.game_loaded`; beide tragen `ctx.save_path` (an `save_fn` gibt MMAPI den Pfad nicht).
- **Jeder Weg, der einen Stand schreibt, schreibt die Figuren mit,** weil alle durch `save.game_saving` laufen:
  Tagesende, Tagebuch, Sicherung (`mt_hard_save`), Notspeicher (S04, eigene Speicherdatei). Damit liegt ihre Figur
  in jeder Sicherung des Host-Stands (Auflage zu E14). Sobald es den Block `fh` gibt, schreibt der Host die Datei
  auch ohne Figuren (`figs: []`). Fehlt eine Datei, heißt das also: Stand aus der Zeit davor, oder verloren.
- **Zwei Generationen je Speicherdatei:** `.fh.json` und `.fh.1.json`. Eine zweite entsteht nur, wo eine `.sav`
  überschrieben wird, also beim Autosave. Ablauf: nach `.fh.tmp` schreiben, `.fh.1.json` löschen, `.fh.json` nach
  `.fh.1.json` umbenennen, `.fh.tmp` nach `.fh.json`. Unter Windows überschreibt `file_rename` nicht, die Folge ist
  also nicht atomar. Deshalb zählt beim Laden auch `.fh.tmp`, wenn sie sich lesen lässt und ihr Fingerabdruck passt.
  Das Schreiben am Morgen (Abschnitt 5) ersetzt nur die neueste Generation, mit demselben Fingerabdruck und ohne
  Rotation.
- **Welche Generation gilt:** die dieser Speicherdatei, deren Fingerabdruck `fp` (Kalenderzeit und Uhr, wie sie im
  Stand stehen) zum geladenen Stand passt. Das ist dieselbe Regel wie für die Bank (`docs/PLAN-MONEY.md` 4.3), damit
  Bank und ihr Beutel immer aus demselben Stand stammen. Der Hook läuft vor dem Schreiben der `.sav`; stürzt das Spiel
  dazwischen ab, passt die vorige Generation. Nie gilt die Datei einer anderen Speicherdatei, nie einfach „die älteste“.

| Der Host lädt einen Stand und findet dazu | `state` | Folge |
|---|---|---|
| eine Generation mit passendem `fp`, ihr Schlüssel steht darin | `known` | Figur daraus |
| eine Generation mit passendem `fp`, ihr Schlüssel fehlt | `new` | Zu diesem Zeitpunkt der Welt hatte sie keine Figur: New Game. Ihr heutiger Gast-Stand zählt nur, solange für ihren Schlüssel kein Merker steht (Migration, Abschnitt 8). Ein temporärer Stand wird hier nie hochgeladen, sonst läge ihre Figur vor der Welt |
| eine Datei, aber kein `fp` passt (die `.sav` wurde von außen ersetzt, von Hand oder durch Steam Cloud) | `known` mit `stale` | die Generation dieser Datei mit dem nächstliegenden Zeitpunkt (fehlt ihr Schlüssel darin: `new`); ihr Beutel steht auf 0 (1.4, V1); Hinweis bei beiden, Diagnose-Eintrag. Gegenstände können dann doppelt sein oder fehlen |
| keine Datei | `none` | Stand aus der Zeit vor dieser Funktion, oder die Datei ging verloren. Es gilt, was heute gilt: Sie bringt ihre Figur mit (temporärer Stand dieses Hofs, sonst heutiger Gast-Stand ohne Merker, sonst New Game). Gibt es den Block `fh` schon, sieht der Host einen Hinweis, dass zu diesem Stand keine Figur liegt |

- **Kein Aufräumen in 1.0.** Eine Figur-Datei, deren `.sav` gelöscht wurde, kann nie mehr gewählt werden und kostet
  nur Platz. Der Mod löscht keine Figur von selbst.
- **Platz:** je Speicherdatei rund 100 KB (1.2), klein gegen den Stand selbst. Die Foto-Bilder können das ändern
  (Abschnitt 13).
- **Warum nicht in der Beidatei selbst:** MMAPI liest bei jedem Speichern die alte Beidatei, schreibt sie als `.bak`
  und schreibt die neue, beides eingerückt auf dem Hauptthread (`mmapi_modsave_run_save`,
  `__mmapi_backup_last_good`). Mit der Figur wären das bis zu 0,6 MB lesen und 1,2 MB schreiben je Speichern und bei
  jedem kleinen Schreiben (`mt_modsave_write`). Die Ladeliste liest die Beidatei jedes Stands. Und die Beidatei gilt
  je Hof, nicht je Speicherdatei.
- **Warum nicht im Spielstand:** Das Format des Spiels bliebe nicht unberührt; I5 und jedes Spiel-Update wären ein Risiko.
- **I5:** Ohne Mod liest niemand die Datei; der Stand lädt wie immer. Der Laborfall INV-NOMOD läuft mit einem Stand,
  neben dem eine Figur liegt.
- **Kopieren und Steam Cloud:** Wer den Host-Stand von Hand kopiert, muss den Ordner `mod_data/<Mod>/saves`
  mitnehmen (steht dann in der Anleitung). Ob Steam Cloud diesen Ordner mitnimmt, ist nicht geprüft; anzunehmen ist
  nein. Ersetzt die Cloud nur die `.sav`, greift der Fall `stale`; fehlt der Ordner ganz, der Fall `none`, und ihr
  temporärer Stand dient als letzte Kopie. Der Nachweis am echten Host-PC gehört in S23b oder S46.
- **Nie im Repo, nie in einem Bericht** (I8): Die Dateien liegen im Datenordner des Spiels, nicht im Repo; Diagnose-
  und Absturzberichte nehmen `*.fh*` und den Block `fh` der Beidatei nie auf, auch nicht in Auszügen.

## 3. Zuordnung

**Empfehlung: Schlüssel statt SteamID. Das Netzteil rechnet, der Mod sieht nur das Ergebnis.**

- `s:<32 hex>` = die ersten 32 Hex-Zeichen von HMAC-SHA256(Salz, `"steam:" + SteamID64`). Das Salz (32 Hex-Zeichen,
  einmal je Hof gewürfelt) steht im Block `fh` der Beidatei. Der Mod reicht es dem Netzteil über den
  Steuerkanal; das Netzteil kennt die SteamID der Gegenstelle aus Steam und gibt nur den Schlüssel zurück (im Status,
  Feld `peer_key`). HMAC gibt es im Relay und im Netzteil schon (SRP). Die SteamID selbst erreicht GML, Dateien,
  Log und Berichte nie.
- **Der Schlüssel ist ein Pseudonym, nicht anonym.** Wer Schlüssel und Salz hat, rechnet den ganzen Raum der
  Steam-Kontonummern (rund 2^32) in Minuten durch und hat die SteamID. Schlüssel und Salz gelten deshalb unter I8
  wie die SteamID selbst: nie im Repo; im Log höchstens die ersten 4 Hex-Zeichen des Schlüssels, das Salz nie; die
  Bereinigung der Berichte (`DiagReporter.cs`, später `diag.c`) entfernt beide; `farmhand.fig` reist ohne `keys`;
  der Chat-Verlauf (S52) hält den Anzeigenamen, nie den Schlüssel.
- `c:<16 hex>` = die Installationskennung, die jede Seite schon hat und in jedem Zustand mitschickt
  (`mp_client_id`, `player_id`). Sie ist die Ersatzkennung für Labor und Adress-Weg.
- Eine Figur trägt **alle** Schlüssel, unter denen sie je kam (`keys`). Gesucht wird erst nach `s:`. Über `c:` wird
  nur zugeordnet, wenn die Figur kein `s:` trägt oder die Gegenstelle keins hat (Labor, Adress-Weg). So findet
  dieselbe Person ihre Figur über Steam und über Adresse, und nach einer Neuinstallation über Steam.
- Eine Gegenstelle mit einem **anderen** `s:` bekommt über `c:` nie eine Figur, die schon ein `s:` trägt. Das wäre
  ein zweites Steam-Konto mit kopierter Installationskennung (`client_id.txt` liegt im Mod-Ordner und wandert mit,
  wenn jemand ihn auf einen zweiten PC kopiert). Dann gilt die Rückfrage unten (`ask`).
- Eine Figur, die gerade eine verbundene Gegenstelle spielt, geht nie an eine zweite, auch nicht bei gleichem
  Schlüssel.
- Die Installationskennung ist selbst behauptet. Das reicht, weil nur beitritt, wer den Code hat, und weil ihre
  Figur immer nur an die Gegenstelle zurückgeht, die den Schlüssel vorzeigt.
- **Unbekannte Kennung, aber es liegt eine Figur, die gerade niemand spielt** (Neuinstallation ohne Steam, anderes
  Gerät): Der Host wird einmal gefragt, ob die Besucherin eine vorhandene Figur übernimmt (Auswahl nach Name) oder
  neu beginnt. Ohne diese Frage wäre die alte Figur verwaist.
- Wer den Hof wechselt, hat dort eine andere Figur: Die Datei gehört zum Stand, wie in Stardew.
- Der Chat (S52) nimmt denselben Schlüssel als Absender-Kennung in der Sitzung, nicht im gespeicherten Verlauf.

Abweichung von der übernommenen Empfehlung zu E14 („SteamID nur beim Host“): Die SteamID bleibt beim Host, aber nur
im Netzteil; in der Datei steht der Schlüssel. Wer die Datei **und** das Salz hat, kann die SteamID zurückrechnen;
beides liegt nur auf dem Host-PC. Der Nutzer bestätigt das mit Tor E14 (Frage 2).

## 4. Beitritt

Die Figur reist **in der Weltkopie** (`world_snapshot.json`), als neuer Schlüssel `farmhand`. Keine eigene Paketart
für diese Richtung: Die Kopie trägt schon `progress`, hat Platz (Grenze 64 MiB) und wird hinter der Blende angewandt.

```
"farmhand": { "farm": "<Präfix des Host-Stands>", "ep": "<Epoche>",
              "state": "known" | "new" | "none" | "ask", "stale": true|false,
              "fig": { ... wie in 1.1, ohne keys ... } }
```

`state` folgt der Tabelle in Abschnitt 2, `ask` dem Abschnitt 3. Die Epoche `ep` würfelt der Host bei jedem Laden
eines Stands und bei New Game; es ist dieselbe Epoche wie für den Geld-Strom (`docs/PLAN-MONEY.md` 4.4).

Ablauf bei ihr:

1. **Titel.** Die Kopie ist da, bevor sie startet (wie heute für den Hofnamen). Ihr Mod wählt nach `state`:
   - `known`: ihren temporären Stand für diesen Hof (Abschnitt 6), wenn er den Namen der Figur trägt, sonst New Game.
     Die Charaktererstellung ist dann mit Name, Geburtstag, Pronomen und Aussehen der Figur vorbelegt und gesperrt
     wie heute der Hofname.
   - `new`: New Game mit freier Erstellung. Das ist der erste Beitritt. Steht für ihren Schlüssel noch kein Merker,
     stattdessen ihr neuester heutiger Gast-Stand (Migration, Abschnitt 8).
   - `none`: ihren temporären Stand für diesen Hof, sonst ihren neuesten heutigen Gast-Stand ohne Merker, sonst
     New Game.
2. **Welt und Figur hinter der Blende** (`mp_world_apply`): erst prüfen, dann setzen. Geprüft wird die ganze Figur,
   bevor ein Feld gesetzt wird.
   - Unbekannte Namen (Gegenstand, Rezept, Aussehen-Teil, etwa nach einem Spiel-Update) fallen weg, wie beim Laden
     des Spiels. Beide sehen einmal eine Warnung.
   - Stimmt die Struktur nicht (falscher Typ, fehlender Teil, Grenze überschritten), **startet die Co-op-Sitzung
     nicht**: Sie geht zurück zum Titel, beide sehen den Grund, sie sendet nichts, die Datei beim Host bleibt. Eine
     Sitzung, die nirgends gespeichert würde, gibt es nicht.
3. **Reihenfolge beim Setzen:** erst die Werte der Figur (`deserialize_stats` setzt dabei auch Gold und Ansehen), dann
   Gold und Ansehen zurück auf den geteilten Wert aus `progress`, dann den Ausgangswert des Zahlen-Syncs
   (`num.g.last`, `num.r.last`) auf diesen Wert, dann Abgeleitetes (Abschnitt 0), zuletzt die Ruheregel. Ohne diese
   Reihenfolge bucht der Zahlen-Sync ihren Beutel als Zuwachs in die gemeinsame Kasse (`mp_prog_num_tick`). Der
   Abschnitt `npc` wird bis S27 nicht angewandt: Bis dahin schreiben `p_np` und `progress.npcs` dieselben Werte.
4. **Einmal je Spielstart und Epoche.** Spätere Weltkopien mit derselben `ep` (jeder Morgen, Neuverbindung) tragen
   `farmhand` auch, aber sie wendet es nicht mehr an: Ihre laufende Figur ist die Quelle, der Host die Ablage. Kommt
   eine **neue** `ep`, ist der Host abgestürzt und neu gestartet oder hat einen anderen Stand geladen, während ihr
   Spiel weiterlief. Dann gilt `farmhand` erneut wie beim Spielstart, hinter der Blende: Ihre laufende Figur fällt
   weg und mit ihr alles seit dem geladenen Host-Stand, genau wie in der Welt. Trägt die Kopie einen anderen Hof
   (`farm`), geht sie zurück zum Titel und startet von dort. Jedes `FigurePart` trägt die `ep`; Teile einer alten
   Epoche verwirft der Host.
5. **Ruheregel**, wenn der Spieltag der Figur (`cal`) vor dem der Welt liegt (Abschnitt 7).
6. **Sie bringt die Figur mit** (`f: "new"`, einmal ganz): bei `new` die frisch erstellte Figur oder, als Migration,
   die aus ihrem heutigen Gast-Stand; bei `none` auch, als Rettung, die aus ihrem temporären Stand dieses Hofs. Der
   Merker `fh.mig` (Abschnitt 8) sperrt nur das Hochladen aus einem **unmarkierten** Gast-Stand, nie die Rettung. Ein
   temporärer Stand eines **anderen** Hofs wird nie hochgeladen; dann New Game.

Mischbetrieb: Eine Joinerin mit alter Version überliest `farmhand` und spielt wie heute mit ihrem eigenen Stand; der
Host legt für sie nichts an.

## 5. Speichern

**Nur der Host speichert die Figur.** Zwei Ebenen:

| Ebene | Inhalt | Wann geschrieben |
|---|---|---|
| Speicher des Hosts | der neueste Stand jedes Abschnitts, den sie geschickt hat | laufend |
| Platte des Hosts (Figur-Datei der geschriebenen Speicherdatei) | die Figur zum Zeitpunkt eines Host-Stands | wenn der Host speichert (Tagesende, Speichern am Tagebuch, Notspeicher S04), und einmal am Morgen (unten) |

Die Platte läuft der Welt nie voraus. Das ist dieselbe Regel, die für die Truhen in der Beidatei schon gilt
(`mt_modsave_data`, `_live`).

**Weg zum Host: eigene Paketart 6 `FigurePart`** (die Nummer ist frei, seit die Spielstand-Kopie entfällt), nach dem
Muster des Diagnose-Berichts (Paketart 5): ein Abschnitt als rohes UTF-8-JSON, höchstens 256 KiB, nur Joinerin an
Host, zuverlässig und in Reihenfolge, höchstens 4 Pakete je Sekunde; eine ältere Gegenstelle verwirft die
unbekannte Art. Nicht über die Ereignisliste: Die reist mit jedem Zustand erneut, bis sie bestätigt ist.

```
{ "v": 1, "ep": "<Epoche>", "s": "<Abschnitt>", "rev": <Zähler>, "cal": <Zeit>,
  "f": "" | "eod" | "morn" | "bye" | "new", "d": { ... } }
```

**Wann sie schickt:**

- **Laufend, spätestens nach 30 Sekunden:** Prüftakt 2 Sekunden. Je Takt wird ein Abschnitt reihum auf Änderung
  geprüft und höchstens einer gelesen und geschickt, damit ihr Laptop keinen spürbaren Tick bekommt (K3, K4). Ein
  Durchlauf über die 14 Abschnitte dauert so rund 30 Sekunden. Große, seltene Abschnitte (`book`, `stats`,
  `photos`) nur, wenn sich ihre Zählwerte ändern; ein Foto-Bild (`photos.<i>`) reist einmal.
- **Sofort, wenn ein Gegenstand den Besitzer wechselt** (Truhe, Versandkiste, Geschenk, Abgabe, Kauf, Verkauf):
  `inv` und `core` außer der Reihe, an den Stellen, an denen der Mod diese Ereignisse heute schon sieht. Die beiden
  sind ein Paar: Ändert sich eines, schickt sie beide mit demselben `rev`, und der Host übernimmt sie erst, wenn
  beide da sind. So gehen ein Kauf und sein Gegenstand zusammen vor oder zurück.
- **Beim Schlafen** (`eod`): alles Geänderte, bevor sie „schläft“ meldet. Ihr Zustand trägt den Zähler des letzten
  Teils (`fhr`); der Host lässt den Tag erst enden, wenn er diesen Stand hat, sie nicht verbunden ist oder 5
  Sekunden um sind (Zusatzbedingung in `mp_partner_lets_day_end`).
- **Am Morgen** (`morn`): nach ihrem eigenen Tageswechsel und der Weltkopie alles Geänderte. Der Host ersetzt dann
  einmal die neueste Generation der Figur-Datei seines Nacht-Stands, mit demselben Fingerabdruck und ohne Rotation
  (Abschnitt 2). So liegt ihre Figur genau so auf der Platte, wie ihr eigenes Spiel sie durch die Nacht gebracht hat.
- **Beim Verlassen** (`bye`): zurück zum Titel oder Spiel beenden, soweit die Verbindung noch steht.
- **Wenn der Host am Tagebuch speichert:** Er fordert ihren Stand an und wartet hinter der Speicher-Blende höchstens
  2 Sekunden darauf.
  Läuft die Zeit ab, speichert er mit dem, was abgelegt ist; ihre Antwort auf genau diese Anfrage ersetzt die
  Figur-Datei dieses Stands einmal, wenn sie binnen 10 Sekunden kommt.

**Grenzen des Wegs (gemessen 08.12.2026, `tests/lab/runs/2026-12-08-s49-2a.md`):**

- Kein Teil der Partnerin löst allein einen Plattenschreibvorgang aus. Der Host ersetzt eine Figur-Datei nur einmal
  je eigenem Speichern und nur in derselben Epoche: mit ihrem Morgenstand (Nachtstand, solange kein anderes Teil des
  neuen Tags kam) oder mit ihrer späten Antwort (Tagebuch-Stand mit Zeitablauf).
- Zwischen ihrem eigenen Tageswechsel und der Weltkopie des Hosts sendet sie nichts.
- Eine neue Figur legt der Host erst ab, wenn `id`, `look`, `inv` und `core` da sind; sie reist darum sofort ganz.
  Höchstens zwei neue Figuren je Epoche.
- Stürzt ihr Spiel zwischen dem Griff in eine Truhe und dem abgelegten Paar ab, ist der Gegenstand weg. Das Fenster
  beginnt mit dem Aufnehmen (der Gegenstand hängt am Mauszeiger) und endet 0,2 bis 0,6 Sekunden nach dem Ablegen im
  Beutel.
- Dasselbe Fenster gibt es beim Ablegen in eine Truhe, dort als Doppelung: Mit der Schnellablage ändern sich Beutel
  und Truhe in einem Zug, die Truhe ist beim Host 0,2 bis 0,4 Sekunden nach dem Klick geändert, das Paar erst 0,5 bis
  0,7 Sekunden danach abgelegt. Endet ihr Spiel dazwischen, liegt der Gegenstand in der Truhe und in ihrer Figur
  (gemessen als Zustand, in sechs Abbrüchen nicht getroffen; nachgestellt mit verlorenem Paar: 9 Rüben zu 18). Vor
  dem Einschalten von `farmhand` gehören Truhenänderung und Paar zusammen (MODLOG, Bedingung f).
- Die eine Ausnahme von "auf die Platte nur beim Speichern" ist das Nachziehen in die Datei eines eben geschriebenen
  Stands: ihr Morgenstand höchstens 60 Sekunden nach dem Nachtspeichern, ihre späte Antwort höchstens 10 Sekunden nach
  einem Tagebuch-Stand mit Zeitablauf. Danach schreibt erst das nächste Speichern.
- Der Zähler eines Teils darf höchstens 1 000 000 über dem zuletzt abgelegten liegen.
- Der Host nennt, wie viele Teile er genommen hat. Fehlt ihr 5 Sekunden nach der letzten Liste etwas, sendet sie
  alles neu, höchstens fünfmal je Epoche. Nach einer Weltkopie zählt sie über allem weiter, was der Host in dieser
  Epoche genommen hat.
- Der Host wartet am Tagesende nur, wenn sein Relay ihr einen Schlüssel gebunden hat.

**Der Host prüft alles, was kommt** (Vertrauensgrenze): Größe und JSON-Tiefe im Netzteil (Tiefe höchstens 16, wie beim
Diagnose-Bericht), dann im Mod Epoche, Abschnittsname, Version, steigender Zähler, Typen, Anzahlen und bekannte Namen nach
1.2. Abgelegt wird nur, was die Prüfung bestanden hat, Feld für Feld übernommen (nie das empfangene Struct als
Ganzes). Der Host setzt ihre Werte nie in seine eigene Figur oder seine Dorfbewohner. Ein schlechtes Paket wird
verworfen, zählt in einen Diagnose-Bericht und lässt die abgelegte Figur unverändert. Scheitert ein Abschnitt an
einer Grenze (Post, Fotos, Größe), sehen beide dazu den Hinweis aus 1.1.

**Was bei Störungen gilt:**

| Fall | Folge |
|---|---|
| Sie verliert die Verbindung oder stürzt ab, der Host spielt weiter | Der Host behält ihren letzten Stand (höchstens 30 Sekunden alt) und schreibt ihn beim nächsten Speichern. Kommt sie in derselben Host-Sitzung zurück, bekommt sie ihn wieder. Truhe, Kiste, Geschenk, Abgabe und Kauf sind dann schon beim Host (sofort geschickt); nur etwas gerade Aufgesammeltes kann fehlen |
| Sie verliert die Verbindung und spielt im selben Spiel weiter, der Host hat nicht neu geladen (gleiche `ep`) | wie heute: Nach der Neuverbindung gilt ihre laufende Figur, ihre Welt-Ereignisse spielt sie nach (`mp_world_replay_own`) |
| Der Host stürzt ab oder beendet ohne Speichern | Welt **und** ihre Figur stehen wieder beim letzten Host-Stand, **auch wenn ihr Spiel weiterlief** (neue `ep`, Abschnitt 4, Schritt 4). Der Tag ist für beide weg, nichts ist doppelt. Mit dem Notspeicher (S04) gilt dessen Stand, samt ihrer Figur aus dem Speicher des Hosts |
| Der Host lädt einen älteren Tagebuch-Stand oder die Sicherung | Es gilt die Figur-Datei genau dieses Stands: ihre Figur von damals (Abschnitt 2) |
| Der Host verliert Strom beim Schreiben | Die vorige Generation gilt, oder die fertige `.fh.tmp` (Abschnitt 2) |
| Ihr temporärer Stand geht verloren | nichts verloren: New Game mit vorbelegter Erstellung, Figur vom Host |

## 6. Ihr temporärer Stand

- **Was er ist:** ein gewöhnlicher Spielstand in ihrem Speicherordner, den ihr Spiel wie heute bei jedem Tagesende
  selbst schreibt. Er ist der Einstieg in die Welt und trägt ihren Namen für die Dialog-Laufzeit. Der Mod markiert
  ihn in seiner Beidatei mit `temp: true` und `farm: "<Präfix des Host-Stands>"`. Es gibt einen je Host-Hof.
- **Titelablauf (B6 neu):** Als Joinerin startet sie nur diesen Stand, sonst New Game; nie einen dauerhaften
  Co-op-Stand, nie ihren Solo-Hof. `mt_saves_newest_guest` wird zu „temporärer Stand dieses Hofs, sonst neuester
  heutiger Gast-Stand, sonst keiner“.
- **Ladeliste:** Er bleibt sichtbar, mit eigener Kennzeichnung statt der heutigen Gast-Kennzeichnung, und lässt sich
  dort löschen. Der Mod löscht nie selbst einen Stand.
- **Allein geladen:** Das geht (das Spiel bietet es an), aber nichts davon zählt: Beim nächsten Beitritt gewinnt die
  Figur vom Host. Beim Laden außerhalb des Co-op-Ablaufs steht einmal ein Hinweis.
- **Ihr eigener Notspeicher** schreibt nichts Dauerhaftes mehr (S04).
- **Die Sicherung ihres Solo-Hofs** (`MT_BACKUP_IDENT_JOIN`) bleibt, wie sie ist; sie wird nur noch auf dem alten Weg
  gebraucht (Laden eines Solo-Hofs als Joinerin über Load Game, den der neue Ablauf nicht mehr anbietet).

## 7. Der Host spielt ohne sie

- **Ihre Figur ruht.** Sie ist in der Welt nicht zu sehen, für sie vergeht keine Zeit, ihre Werte ändern sich nicht.
  Beim Speichern schreibt der Host ihre Figur unverändert in die Figur-Datei des geschriebenen Stands.
- **Haus und Zimmer:** Es gibt ein Haus für beide (`docs/PLAN-HOUSING.md`); ihr Zimmer ist ihr Bett
  (`last_bed_used`). Bett und Möbel sind Welt und gehören dem Host-Stand; der Host kann sie ändern, während sie fehlt.
- **Wo sie startet:** immer im Haus. An ihrem Bett, wenn an der Stelle noch ein Bett steht, sonst an der Stelle, die
  `mp_save_position` heute liefert. Ihre letzte Position wird gespeichert, aber nur benutzt, wenn sie in einem
  Hausraum liegt. Wer in der Mine abstürzt, wacht also im Haus auf.
- **Ruheregel** beim Beitritt, wenn ihr Spieltag vor dem der Welt liegt, einmal und unabhängig von der Zahl der
  Tage: `ARI.on_new_day()` (Tagesmerker, Zustände, ausstehendes Ansehen), Ausdauer und Leben voll, bei jedem
  Dorfbewohner `times_spoken_today = 0` und `gift_flag = true`, `ARI.inbox.on_new_day()` (fällige Briefe), die
  Tagesmerker aus `day` und die des Tiers zurück. Der Teil für die Dorfbewohner gilt erst ab S27. Eine ganze Nacht
  des Spiels (`new_day`) lässt sich für die Figur allein nicht nachholen; sie ändert die Welt mit.

## 8. Migration und Startwerte (Vorgabe für S50, Tor E5)

- **Die Migration ist der erste Beitritt mit der neuen Version, mehr nicht.** Ihr Mod findet keinen temporären
  Stand, lädt ihren neuesten heutigen Gast-Stand wie bisher, der Host meldet `state: "new"`, sie schickt die
  geladene Figur einmal ganz (`f: "new"`). Der Host legt sie ab, schreibt sie sofort in die Figur-Datei der
  **geladenen** Speicherdatei, gestempelt mit deren Fingerabdruck, damit die Wahl der Generation sie nach einem
  Absturz trifft (einzige Ausnahme von „Platte nur beim Host-Speichern“, weil sonst ein Absturz vor der ersten
  Nacht die Übernahme kostet; nach New Game beim Host gibt es noch keine Speicherdatei, dann entfällt das). Er
  setzt in seiner Beidatei den Merker `fh.mig` mit ihrem Schlüssel und dem Spieltag. Nach der Bestätigung markiert
  ihr Mod ihren Gast-Stand als temporär (`temp`, `farm`).
- **Nichts wird überschrieben:** Ihr Gast-Stand bleibt ein gültiger Stand, der Host-Stand bekommt nur eine Datei
  dazu. Der Rückweg auf die alte Version ist damit offen (Auflage aus E7): Die alte Version überliest die Datei.
- **Bricht die Übernahme ab** (Verbindung weg, Absturz), gibt es beim Host keine halbe Figur (abgelegt wird erst die
  vollständige) und der nächste Beitritt wiederholt sie. Der Merker verhindert eine zweite Übernahme aus einem
  unmarkierten Gast-Stand für denselben Schlüssel. Die Rettung aus ihrem temporären Stand dieses Hofs sperrt er
  nicht (Fall `none`): Sind die Figur-Dateien weg, die Beidatei aber noch da, bekommt sie ihre Figur trotzdem zurück.
- **Lädt der Host später einen Stand von vor der Übernahme,** liegt dazu keine Figur-Datei (Fall `none`): Sie bringt
  ihre Figur mit wie heute, und die kann dann vor der Welt liegen. Das ist das heutige Verhalten und bleibt für
  diese alten Stände so.
- **Hat sie keinen Gast-Stand mehr:** New Game, neue Figur.
- **E5, Startwerte der Dorfbewohner-Werte: (a).** Ihre Werte im Gast-Stand sind heute gleich dem gemeinsamen Stand
  (der Zahlen-Sync und jede Weltkopie überschreiben sie). Sie reisen so in `npc` mit, nichts geht verloren, danach
  driften sie (S27). Ihre `scene_history` enthält die Herz-Szenen, die der Host schon gespielt hat; die gelten auch
  für sie als gesehen (steht dann im MODLOG).
- **Die gemeinsame Kasse** wandert nicht mit der Figur, sondern mit S30; eine übernommene Figur kommt ab S30 mit
  `gold` 0 an (1.4, V3).

## 9. Wirkung auf andere Schritte

| Schritt | Was dieser Entwurf verlangt |
|---|---|
| S49 | Neue Datei `Mod/MpFarmhand.gml`: lesen (`mt_farmhand_read`, ruft die Speicherfunktionen des Spiels), prüfen, setzen (`mt_farmhand_apply`, spiegelt den Figur-Teil von `load_game`), Ruheregel, Ablage je Speicherdatei mit zwei Generationen (eigene Handler an `save.game_saving` und `save.game_loaded`), Epoche `ep`, Titelablauf, Kennzeichnung. Beginnt mit HS0. Misst Speicherdauer und Größen (HS13). Texte mit `design:ux-copy` |
| S50 | Abschnitt 8; Fälle MG1 bis MG7 |
| S13, S12, S03 | Paketart 6 `FigurePart` mit `ep` (Codec, Grenzen, Rate, Fuzz-Ziel); `peer_key` aus Salz und SteamID im Status; Salz über den Steuerkanal; SteamID nie in Log oder Status; die Bereinigung der Berichte entfernt auch Schlüssel (`s:` und 32 Hex-Zeichen) und Salz. Die Weltkopie braucht keine Änderung. Für Zwischenausgaben vor dem Netzteil dasselbe im Relay; dessen Protokolldateien gehören der Kette S55 → S03 → S44 |
| S27 | Ihre Werte sind der Abschnitt `npc`, ihre persönlichen Fakten `facts`, ihre Szenen `scenes`. Bis S27 wird `npc` nur gespeichert; S27 schaltet das Anwenden ein, zusammen mit dem Wegfall von `p_np`. `p_np` und `progress.npcs` entfallen wie im Entwurf `villstats-2`; ein weiteres Feld oder Ereignis braucht es nicht. Was S27 an `mp_prog_personal_rule` und `mp_scene_mine` ergänzt, gilt von selbst für `facts` und `scenes` |
| S29, S30, S31 | `core.gold` ist ihr Beutel, bis S30 gespeichert und nicht angewandt. Die Vorgaben V1 bis V4 aus `docs/PLAN-MONEY.md` 4.7 sind übernommen (1.4); `ep` ist für Figur und Geld-Strom dieselbe. Bank als Block der Beidatei und in `progress`. Ihr Beutel ist selbst gemeldet; Bank-Buchungen prüft der Host |
| S04 | Der Notspeicher läuft nur beim Host und schreibt die Figuren aus dem Speicher mit: Er schreibt eine eigene Speicherdatei und bekommt damit seine eigene Figur-Datei. Bei der Joinerin schreibt er nichts Dauerhaftes |
| S52 | Absender-Kennung in der Sitzung = Schlüssel aus Abschnitt 3; Anzeigename aus `id.name`; im gespeicherten Verlauf steht nur der Anzeigename |
| S02 | `MpSaves.gml`, `MpTitle.gml`: Kennzeichnung und Wahl des temporären Stands kommen mit S49, nicht früher |
| S06 | INV-NOMOD mit einem Stand, neben dem eine Figur liegt |

## 10. Laborfälle

Zuerst rot sein müssen in S49: HS0, HS1, HS2, HS5, HS9, HS10, HS17. In S50: MG1, MG2.

| Fall | Schritte | Erwartet |
|---|---|---|
| HS0 | Eine Instanz: Figur lesen, auf eine frisch geladene andere Figur setzen, wieder lesen | beide Auslesungen gleich, je Abschnitt; keine ERROR-Zeile; Anzeige (Leiste, Werte, Aussehen) stimmt. Rot für einen Abschnitt heißt Umweg aus Abschnitt 0 |
| HS1 | Erster Beitritt, Charaktererstellung, ein Tag, beide schlafen | Datei beim Host hält ihre Figur; der Host-Stand lädt in einer Instanz ohne Mod (I5) |
| HS2 | Ihren temporären Stand löschen, beitreten | Erstellung vorbelegt; Inventar, Werkzeuge, Fähigkeiten, Aussehen, Rezepte, Post, Herzen, Tier und Reittier wie vorher; Name stimmt in Dialogen |
| HS3 | Ihr temporärer Stand ist zwei Tage älter als die Figur beim Host | Figur vom Host gilt |
| HS4 | Ihr Spiel mitten am Tag beenden (kill), einmal gleich nach einem Griff in eine Truhe; wieder beitreten | Verlust höchstens 30 Sekunden; der Gegenstand aus der Truhe ist genau einmal da; Welt des Hosts unverändert |
| HS5 | Spiel des Hosts mitten am Tag beenden (kill), beide neu | Welt und ihre Figur stehen beim Morgen; kein Gegenstand doppelt |
| HS6 | Tagesende mit beiden | Host wartet auf ihren `eod`-Stand; am Morgen `morn`, neueste Generation ersetzt, Fingerabdruck = Nacht-Stand, keine Rotation |
| HS7 | Host speichert am Tagebuch | ihr Stand wird angefordert, Datei passt zum Stand |
| HS8 | Host spielt drei Tage allein und entfernt ihr Bett, dann tritt sie bei | Ruheregel einmal, sie steht im Haus, kein Absturz |
| HS9 | Host lädt (a) einen Tagebuch-Stand, der älter ist als drei Speichervorgänge, (b) die Sicherung `1000000001`, (c) den Autosave nach einem Abbruch zwischen Figur-Datei und `.sav` | (a) und (b): ihre Figur von damals, kein Gegenstand und keine Quest-Belohnung doppelt; (c): die vorige Generation gilt |
| HS10 | Gefälschte Pakete: zu groß, unbekannter Gegenstand, falscher Typ, 500 Plätze, fallender Zähler, unbekannter Abschnitt | alle verworfen, abgelegte Figur unverändert, Host ohne ERROR-Zeile, ein Diagnose-Eintrag |
| HS11 | Zweite Besucherin mit anderer Kennung; dieselbe Person über Steam-Attrappe und über Adresse; unbekannte Kennung bei verwaister Figur; neues `s:` mit dem `c:` einer Figur, die schon ein anderes `s:` trägt; zweite Gegenstelle mit dem Schlüssel einer gerade gespielten Figur | eigene Figur; dieselbe Figur; Rückfrage beim Host; Rückfrage statt Übernahme; abgelehnt |
| HS12 | Nach HS1 bis HS11 alle Dateien, Logs und Berichte durchsuchen | keine SteamID; Schlüssel und Salz nur in Figur-Datei und Beidatei, im Log höchstens 4 Hex-Zeichen, in keinem Bericht (I8) |
| HS13 | Weit gespielter Laborstand: Größen je Abschnitt, Foto-Bilder, Speicherdauer des Hosts mit und ohne Figur, ihr Tick beim Senden | Zahlen im Laufbericht; Speichern ohne spürbare Verlängerung (A5), kein Tick über der Grenze aus K3 |
| HS14 | Neueste Generation beschädigen; danach alle Figur-Dateien des Stands löschen, die Beidatei mit dem Merker `fh.mig` bleibt | vorige Generation gilt; danach Fall `none`: Hinweis beim Host, sie lädt ihre Figur aus ihrem temporären Stand hoch |
| HS15 | Solo spielen; ihren Solo-Hof ansehen | kein Mod-Job ändert etwas (I4); Solo-Hof unberührt |
| HS16 | Figur vom Host absichtlich unbrauchbar machen (Struktur), beitreten; zweiter Lauf mit einem unbekannten Gegenstandsnamen | Struktur: kein Co-op-Start, zurück zum Titel, Grund bei beiden, Datei beim Host unverändert. Unbekannter Name: Sitzung läuft, der Name fällt weg, eine Warnung bei beiden |
| HS17 | Spiel des Hosts mitten am Tag beenden (kill), **sie bleibt im Spiel** und nimmt vorher etwas aus einer Truhe; Host startet neu und lädt | neue `ep`: sie bekommt hinter der Blende die Figur des Host-Stands; der Gegenstand liegt nur in der Truhe; Teile der alten Epoche verwirft der Host |
| HS18 | Die `.sav` des Autosaves von außen durch eine ältere ersetzen | `stale`: nächstliegende Generation, ihr Beutel 0 (ab S30), Hinweis bei beiden, Diagnose-Eintrag |
| HS19 | Post mit 2 049 Briefen; ein Foto-Bild über 256 KiB | Abschnitt wird nicht abgelegt, voriger Stand bleibt, Hinweis bei beiden, Diagnose-Eintrag |
| HS20 | Beitritt mit einem Beutel, der vom geteilten Gold abweicht | gemeinsame Kasse unverändert (Reihenfolge aus Abschnitt 4, Schritt 3) |
| MG1 | Laborstand im heutigen Format (Gast-Stand bei ihr, Host-Stand ohne Datei), neue Version, beitreten | Auslesung ihrer Figur vor und nach der Übernahme gleich; Merker gesetzt; ihr Gast-Stand ist als temporär markiert und sonst unverändert |
| MG2 | Noch einmal beitreten | keine zweite Übernahme, Figur vom Host gilt |
| MG3 | Sie hat keinen Gast-Stand | New Game, neue Figur |
| MG4 | Zwei Gast-Stände | der neueste wird übernommen, der ältere bleibt unberührt |
| MG5 | Übernahme mittendrin abbrechen (kill) | keine halbe Figur beim Host; der nächste Beitritt wiederholt |
| MG6 | Herzen vor und nach der Übernahme vergleichen | gleich dem gemeinsamen Stand (E5 a) |
| MG7 | Zurück auf die alte Version, beide laden ihre Stände | beide Stände laden und verbinden wie vor der Übernahme |
| MG8 | Nach der Übernahme lädt der Host einen Stand von davor | Fall `none`: sie spielt mit der Figur aus ihrem temporären Stand, wie heute; Hinweis beim Host |

## 11. Offene Fragen, je mit Empfehlung

| # | Frage | Empfehlung | Wer |
|---|---|---|---|
| 1 | Ablage | eigene Datei neben der Beidatei, eine je Speicherdatei, zwei Generationen | Nutzer (E14) |
| 2 | Kennung | Schlüssel aus SteamID im Netzteil, Installationskennung als Ersatz | Nutzer (E14) |
| 3 | Takt und Speichern | spätestens nach 30 Sekunden, sofort bei Besitzwechsel, Schlafen, Verlassen, Host-Speichern; Platte nur beim Host-Speichern und am Morgen | Nutzer (E14) |
| 4 | Host spielt ohne sie | Figur ruht, Start immer im Haus | Nutzer (E14) |
| 5 | Temporärer Stand in der Ladeliste | sichtbar, gekennzeichnet, löschbar; allein gespielt zählt nicht | Nutzer (E14) |
| 6 | Unbekannte Kennung bei verwaister Figur | Host wird gefragt | Nutzer (E14) |
| 7 | Date-Fotos | Bild reist mit, wenn es je Foto unter 256 KiB bleibt; sonst bleibt das Foto leer (mit Hinweis), Gegenstand und Eintrag bleiben | Nutzer (E14), Zahl aus HS13 |
| 8 | Statistik (`game_stats`) | gekürzt auf das, was das Spiel wieder liest; die Protokolle gehen mit dem temporären Stand verloren | Gegenprüfung |
| 9 | Fundbüro, `manual_quest_unlocks`, `props`, `daycare`, Fischfalle reisen heute nicht mit der Welt | als Funde an S43; nicht Teil der Figur | S43 |
| 10 | Foto-Möbel in der Welt tragen den Listenplatz der Maschine, die sie aufstellte | Fund an S43; mit `photos` beim Host lässt es sich später lösen | S43 |
| 11 | Umweg „speichern und neu laden“ | nur für Abschnitte, die in HS0 rot sind | S49 nach HS0 |
| 12 | Steam Cloud und der Ordner `mod_data` | am echten Host-PC nachsehen (S23b oder S46), bis dahin als „nicht mitgenommen“ behandeln | Nutzer-Termin |
| 13 | Foto-Bilder liegen in jeder Figur-Datei | so lassen, wenn HS13 kleine Bilder misst; sonst eine Bild-Ablage je Hof, die nur wächst | S49 nach HS13 |
| 14 | Figur-Dateien gelöschter Stände | in 1.0 liegen lassen | Gegenprüfung |

## 12. Vorlage Nutzer: Tor E14

E14 ist am 08.12.2026 vorläufig mit (a) aus `plans/v6-tore-empfehlung.md` übernommen: Beidatei, SteamID nur beim
Host, Figur als Ganzes bei Tagesende, beim Speichern und alle paar Minuten. Dieser Entwurf weicht davon in vier
Punkten ab. **Zu bestätigen sind diese Abweichungen** und die Folgen in den Fragen 3 bis 7. Eine Zeile genügt, zum
Beispiel: „E14: 1 bis 7 wie empfohlen“.

| | (a) wie übernommen | dieser Entwurf | Grund |
|---|---|---|---|
| Ablage | in der Beidatei | eigene Datei neben der Beidatei | jedes Speichern und die Ladeliste lesen die Beidatei ganz |
| Geltung | je Hof (so gilt die Beidatei) | je Speicherdatei | ein älterer Stand bekommt ihre Figur von damals, nichts wird doppelt |
| Kennung | SteamID beim Host | Schlüssel aus der SteamID, nur im Netzteil gerechnet | die SteamID läuft nicht durch den Mod |
| Übertragung | Figur als Ganzes alle paar Minuten | 14 Abschnitte, jeder als Ganzes, spätestens nach 30 Sekunden; Inventar und Werte als Paar und sofort bei Besitzwechsel | kein spürbarer Tick auf ihrem Laptop, kleineres Fenster für doppelte Gegenstände |

Plantexte, die die Hauptsitzung nach der Entscheidung nachzieht (`plans/v6-koop-stardew.md`): I5 („dessen Beidatei
die Figur der Joinerin hält“), S49 Aufgaben („Ablage je Spieler in der Beidatei“) und Risiko („reist die Figur als
Ganzes“), S13 Kontext und Aufgaben („falls S48 eine eigene Paketart verlangt“: ja, Paketart 6 mit `ep`), dazu die
Zeile E14 in der Tor-Tabelle.

1. **Wo liegt ihre Figur?** (a) Eigene Datei neben der Beidatei des Host-Stands, eine je Speicherdatei (Autosave,
   jeder Tagebuch-Stand, Sicherung), je zwei Generationen. Folge: Der Stand lädt weiter ohne Mod. Lädst du einen
   älteren Stand, hat sie ihre Figur von damals. Wer den Stand von Hand kopiert, nimmt den Mod-Ordner mit. Für
   Stände aus der Zeit vor dieser Version bringt sie ihre Figur mit wie heute. (b) In der Beidatei selbst. Folge:
   eine Datei weniger, aber jedes Speichern und die Ladeliste werden langsamer, und ein älterer Stand bekäme ihre
   neueste Figur (Gegenstände doppelt). (c) Im Spielstand. Folge: Das Format des Spiels wird verändert.
   **Empfehlung (a).**
2. **Woran wird sie erkannt?** (a) An einem Schlüssel, den das Netzteil aus ihrer SteamID rechnet; die SteamID steht
   in keiner Datei. Der Schlüssel ist ein Pseudonym: Mit dem Salz aus deiner Beidatei lässt sich die SteamID
   zurückrechnen. Schlüssel und Salz werden deshalb behandelt wie die SteamID (nie im Repo, in keinem Bericht, im
   Log gekürzt). (b) An der SteamID im Klartext in der Datei beim Host. Folge von (b): einfacher, aber die SteamID
   läuft durch den Mod und kann in ein Log geraten. **Empfehlung (a)**; das ist strenger als die übernommene
   Empfehlung „SteamID nur beim Host“.
3. **Wie oft reist die Figur, und wann wird sie gespeichert?** Spätestens nach 30 Sekunden, sofort bei Truhe, Kiste,
   Geschenk, Abgabe und Kauf, beim Schlafen, beim Verlassen und wenn du speicherst; auf die Platte nur zusammen mit
   deinem Stand. Folge: Stürzt **ihr** Spiel ab, fehlen ihr höchstens 30 Sekunden. Stürzt **dein** Spiel ab oder
   beendest du ohne zu schlafen, ist der Tag für beide weg, auch wenn ihr Spiel weiterläuft, wie in Stardew, und
   nichts ist doppelt. Die Alternative (ihre Figur auch zwischendurch auf die Platte) rettet ihren Tag, kann aber
   Gegenstände verdoppeln oder verlieren. **Empfehlung: wie beschrieben.**
4. **Du spielst ohne sie.** Ihre Figur ruht; ihr Bett und ihre Möbel gehören zum Hof und du kannst sie ändern. Sie
   startet immer im Haus, auch nach einem Absturz in der Mine. **Empfehlung: so.**
5. **Ihr temporärer Stand** erscheint in ihrer Ladeliste mit eigener Kennzeichnung und lässt sich löschen. Lädt sie
   ihn allein, zählt nichts davon. Alternative: verstecken (dann kann sie ihn nicht löschen). **Empfehlung: sichtbar.**
6. **Neues Gerät ohne Steam:** Kommt jemand mit unbekannter Kennung und es liegt eine Figur, die gerade niemand
   spielt, wirst du gefragt, ob sie diese Figur bekommt. Dasselbe gilt, wenn ein anderes Steam-Konto mit einer
   kopierten Installation kommt. Alternative: immer neue Figur. **Empfehlung: fragen.**
7. **Date-Fotos:** Sind die Bilder zu groß für die Datei, bleibt ein Foto nach dem Verlust ihres temporären Stands
   leer (der Gegenstand bleibt); ihr seht dann einen Hinweis. **Empfehlung: hinnehmen**, Zahl folgt aus der Messung
   in S49.

E5 (Startwerte) ist mit (a) übernommen und braucht hier keine neue Antwort. E19 und die Dates-Ausnahme aus E15 sind
nicht entschieden; dieser Entwurf hängt an keinem von beiden.

## 13. Nicht geprüft, Risiken

- **Nichts hiervon lief im Spiel.** Dass sich Inventar, Post, Zustände und Aussehen im laufenden Spiel sauber
  setzen lassen, ist aus dem Code geschlossen (Abschnitt 0). HS0 ist der erste Fall in S49.
- **Die Größen sind gerechnet, nicht gemessen;** die Foto-Bilder sind unbekannt (HS13). Mit einer Figur-Datei je
  Speicherdatei liegen die Bilder in jeder Datei; sind sie groß, brauchen sie eine eigene Ablage (Frage 13).
- **Spiel-Updates:** Was das Spiel an alten Ständen repariert, erreicht die Figur beim Host nicht. Sie trägt die
  Spielversion (`gv`). Unbekannte Namen fallen beim Setzen weg wie beim Laden, mit Warnung; ein Strukturfehler
  sperrt den Co-op-Start (Abschnitt 4, Schritt 2). Nach jedem Spiel-Update `Patches.gml` und die Schlüssel aus 1.3
  gegen `SaveGame.gml` vergleichen.
- **Stände aus der Zeit vor dieser Funktion und verlorene Figur-Dateien** (Fall `none`): Sie bringt ihre Figur mit,
  und die kann vor der Welt liegen. Das ist das heutige Verhalten; für Stände ab dieser Version gilt es nicht mehr.
- **Von außen ersetzte `.sav`** (Fall `stale`): Die Figur stammt aus einem anderen Zeitpunkt als die Welt;
  Gegenstände können doppelt sein oder fehlen. Der Beutel steht dann auf 0, und beide sehen es.
- **Das Fenster von 30 Sekunden** bei ihrem Absturz gilt noch für Aufgesammeltes; Truhe, Kiste, Geschenk, Abgabe
  und Kauf reisen sofort. Ob der Mod jeden Besitzwechsel sieht, prüft HS4.
- **Der Schlüssel ist ein Pseudonym** (Abschnitt 3). Wer Figur-Datei und Beidatei des Host-PCs bekommt, hat die
  SteamID.
- **Geld ist selbst gemeldet,** bis die Bank beim Host bucht (S30).
- **Größter Umbau am Datenmodell im Plan:** S13, S27 und S30 bauen darauf. Sie starten erst, wenn E14 entschieden ist.

## 14. Gegenprüfung vom 08.12.2026

Urteil: nur mit Nachbesserung vorlegen. Alle 16 Befunde sind eingearbeitet, keiner abgelehnt. Bestätigt hat die
Prüfung die Vollständigkeit (143 Schlüssel: 68, 16, 27, 16, 7, 9), I5 und dass die SteamID GML, Datei und Log nicht
erreicht.

| # | Befund | Wo behoben |
|---|---|---|
| 1 | Generationen galten je Hof; ein älterer Stand oder die Sicherung bekam die neueste Figur | 1.1, 2 (eine Datei je Speicherdatei, Fingerabdruck, Tabelle), HS9, HS18 |
| 2 | Host startet neu, sie bleibt verbunden: ihre laufende Figur gewann | 4 Schritt 4 (Epoche `ep`), 5, HS17 |
| 3 | `income` fehlte; Listen wurden ersetzt statt aufgefüllt | 1.2 `stats`, 1.3 |
| 4 | Grenzen für Post und Fotos wiesen echte Daten ab, Verlust blieb still | 1.1 (keine Grenze greift still), 1.2 `mail`, `photos`, HS19 |
| 5 | Merker `fh.mig` sperrte die Rettung | 2 (Fall `none`), 4 Schritt 6, 8, HS14 |
| 6 | Bis S27 schrieben zwei Stellen dieselben Werte; Reihenfolge fehlte | 4 Schritt 3, 1.2 `npc`, 7, 9, HS20 |
| 7 | Ersatz über `c:` zu offen | 3, HS11 |
| 8 | Schlüssel ist ein Pseudonym | 3, 9, 12 Frage 2, 13, HS12 |
| 9 | Abweichungen von E14 (a) nicht vollständig gemeldet | 12 |
| 10 | Gescheiterte Prüfung ergab eine Sitzung ohne Speichern | 4 Schritt 2, 13, HS16 |
| 11 | Prüftakt unklar | 5 (2 Sekunden, sofort bei Besitzwechsel, `inv` und `core` als Paar) |
| 12 | Umbenennen unter Windows, Schreiben am Morgen | 2 (Ablauf, `.fh.tmp`), 5 |
| 13 | Abgeleiteter Zustand, `mount_mirroring_animal` | 0 |
| 14 | Sachfehler zu Name, Geburtstag, `vault_validate` | 0 |
| 15 | `cancel_festivals` | 1.3 |
| 16 | Zeitstempel der Übernahme | 8 |

Dazu übernommen: die Vorgaben V1 bis V4 aus `docs/PLAN-MONEY.md` 4.7 (1.4). Neu gegenüber dem ersten Entwurf und noch
nicht gegengeprüft: die Tabelle der Fälle in Abschnitt 2 (`new`, `stale`, `none`) und das Paar `inv`/`core`.
