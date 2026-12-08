# Plan: Die Figur der Joinerin im Spielstand des Hosts (S48)

Stand 08.12.2026. Nur Entwurf: Spielcode gelesen, nichts gestartet, nichts gebaut, kein Labor.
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

- Ihre Figur liegt als eigene Datei **neben** dem Host-Stand, nicht im Stand. Der Stand lädt weiter ohne Mod (I5).
- Die Figur hat die Form, die das Spiel selbst speichert (gleiche Feldnamen, gleiche Lese- und Schreibfunktionen),
  geteilt in 14 Abschnitte. Geschätzte Größe: rund 100 KB üblich, rund 390 KB im schlimmsten Fall, ohne Date-Fotos.
- Beim Beitritt kommt die Figur mit der Weltkopie und wird hinter derselben Blende gesetzt. **Der Host gewinnt immer.**
- Während der Sitzung schickt sie geänderte Abschnitte alle 30 Sekunden, dazu beim Schlafen, beim Verlassen und wenn
  der Host speichert. Auf die Platte kommt die Figur **nur, wenn der Host speichert** (und einmal am Morgen danach).
  Stürzt der Host ab, ist der Tag für beide weg, wie in Stardew; es entstehen keine doppelten Gegenstände.
- Erkannt wird sie an einem Schlüssel, den das Netzteil aus ihrer SteamID rechnet. Der Mod und die Datei sehen nur
  den Schlüssel, nie die SteamID. Im Labor und über Adresse gilt die Installationskennung, die es schon gibt.
- Ihre heutige Figur wandert beim ersten Beitritt von selbst hinüber: Ihr Mod lädt ihren heutigen Gast-Stand wie
  bisher und schickt die Figur einmal. Nichts wird dabei überschrieben, der Rückweg bleibt offen.
- **Abbruchkriterium:** nicht erreicht. Nach dem Code lässt sich jedes Feld von außen setzen, mit zwei Ausnahmen
  (Name und Geburtstag in der Dialog-Laufzeit, Startraum). Beide sind ohne Umweg gelöst (Abschnitt 0). Im Spiel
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
| Reittier, Tier | Struct füllen, `PET.deserialize` | reine Felder |
| Dorfbewohner-Werte | `Npc.deserialize` (wir setzen nur 6 Felder) | der Mod setzt sie heute live (`mp_prog_npc_apply`) |
| Persönliche Fakten, Szenen | `T2R.write`, `MIST.scene_history` | der Mod schreibt beides live (`mp_apply_world_facts`) |

**Nur beim Laden setzbar** sind nach dem Code zwei Dinge:

1. **Name und Geburtstag in der Dialog-Laufzeit.** `T2R.new_game(ARI.name)` übergibt den Namen einmal beim Laden an
   nativen Code; `load_game` überspringt `ari_name` und `ari_birthday` ausdrücklich beim Zurückschreiben der Fakten.
   `ARI.name` selbst lässt sich setzen (das Anpassungsmenü tut es). Lösung ohne Umweg: Sie betritt das Spiel immer
   über einen Stand oder eine Charaktererstellung, die den Namen der Figur schon trägt (Abschnitt 4 und 6).
2. **Der Startraum.** Das Spiel betritt den Raum der gespeicherten Position, bevor die Welt steht; außerhalb des
   Hauses stürzt das ab (`mp_save_position`). Lösung: Sie startet immer im Haus (Abschnitt 7).

**Umweg, falls HS0 für einen Abschnitt rot wird** (Vorgabe des Plans): Der Mod setzt die Figur, speichert sofort ihren
temporären Stand (`save_game`) und lädt ihn neu. Damit setzt das Spiel selbst alles beim Laden. Einen Stand von außen
zu erzeugen geht nicht (eigenes Format mit Prüfsumme, `vault_validate`). Kosten: ein zusätzliches Speichern und
Laden beim Beitritt, also grob eine zweite Ladezeit auf ihrem Laptop (zu messen in HS13), und das nur bei dem
Beitritt, bei dem die Figur vom Host von ihrem Stand abweicht.

**Nicht mit übernommen wird, was das Spiel nach einem Update an alten Ständen repariert** (`Patches.gml` arbeitet auf
der Standdatei, nicht auf einem Struct). Die Figur trägt deshalb die Spielversion; siehe Risiken.

## 1. Datenmodell je Spieler

### 1.1 Hülle

Datei `mod_data/<Mod>/saves/<Präfix>.fh.json` (Präfix wie bei der Beidatei, `mmapi_modsave_prefix`), kompaktes JSON:

```
{ "ver": 1,                       Formatversion der Datei
  "wcal": <Zeit>, "wclk": <Zeit>, Welt-Zeitpunkt des Host-Speicherns, zu dem diese Datei gehört
  "figs": [ { "keys": ["s:<32 hex>", "c:<16 hex>"],   Abschnitt 3
              "name": "<Name der Figur>",            nur für die Rückfrage beim Host
              "rev": <Zähler>, "cal": <Zeit>,        ihr Zähler und ihr Spieltag beim letzten Teil
              "eod": true|false,                     letzter Stand ist „vor der Nacht“
              "gv": "<Spielversion>", "mv": "<Mod-Version>",
              "sec": { "<Abschnitt>": { ... }, ... } } ] }
```

Die Beidatei selbst (`mt_modsave_data`) bekommt nur einen kleinen Block `fh: { ver, salt }` (Abschnitt 3) und bleibt
klein, weil die Ladeliste sie für jeden Stand liest (`mt_save_tag`).

Höchstens 8 Figuren je Stand, je Figur höchstens 1 MiB, je Abschnitt höchstens 256 KiB. Unbekannte Abschnitte und
Schlüssel verwirft der Host. `ver` größer als bekannt: Datei bleibt liegen, nichts wird überschrieben, Hinweis im Log.

### 1.2 Abschnitte

Form überall: **wie das Spiel sie selbst speichert** (gleiche Schlüssel wie in der Datei `player`), gelesen mit den
Speicherfunktionen des Spiels, gesetzt mit seinen Ladefunktionen. Zwei Abweichungen: Zählfelder ohne Wert fehlen
(`items_sold`, `monsters_killed` nur Einträge über 0), und die Statistik ist gekürzt (`stats`).

| Abschnitt | Inhalt | Grenzen beim Host |
|---|---|---|
| `id` | `name`, `birthday`, `pronouns` | Name höchstens 40 Zeichen, ohne Zeilenumbruch |
| `look` | `presets`, `preset_index_selected` | höchstens 16 Sätze, je 32 Teile, nur bekannte Teile |
| `core` | alles aus `serialize_stats` außer `renown`; `gold` siehe 1.4 | Zahlen im Wertebereich, `status_effects` höchstens `StatusEffectId.LEN` |
| `inv` | `inventory`, `armor` | höchstens die größte Taschengröße des Spiels und 5 Rüstungsplätze, bekannte Gegenstände, Stapel bis `max_stack` des Gegenstands, Prüfung wie `mp_ql_item_sane` |
| `book` | `skill_xp`, `perks`, `spells_learned`, `pinned_spell`, `items_acquired`, `items_sold`, `monsters_killed`, `recipe_unlocks`, `recipes_created`, `morning_recipe_unlocks`, `tutorials_seen`, `legendary_fish_caught`, `cosmetic_unlocks`, `seen_cosmetics`, `annual_item_purchase_bans`, `animal_variant_unlocks`, `animal_cosmetic_unlocks`, `pet_cosmetic_sets_unlocked`, `pet_skin_unlocks`, `date_unlocks`, `date_history`, `song_unlocks`, `song_overrides`, `dyn_song_overrides`, `bell_sound`, `quest_artifacts`, `crown_cooldown`, `pending_renown_entries`, `renown_reward_inventory`, `secret_narrows`, `secret_beach`, `secret_tower`, `disable_break_ups`, `disable_break_up_letters`, `playtime` | Listen höchstens so lang wie das zugehörige Enum, nur bekannte Namen, `skill_xp` geklammert wie beim Laden |
| `mail` | `inbox` (Pfad, gelesen, entnommen) | höchstens so viele Briefe wie es gibt, nur bekannte Pfade |
| `day` | Tagesmerker: `ate_soup`, `world_fountains`, `used_wishing_well`, `festival_date_partner`, `has_seen_treasure_level_today`, `has_seen_ritual_level_today`, `has_seen_arena_level_today`, `has_gossiped_today`, `used_object_today`, `has_left_house_today`, ihr Teil von `scenes_played_today` | Wahrheitswerte und kurze Listen |
| `home` | `last_bed_used`, `save_position`, `dir` | bekannter Ort; benutzt wird die Position nur in einem Hausraum |
| `mount` | `mount` | bekannte Art, Name höchstens 40 Zeichen |
| `pet` | aus `gamedata.pet`: `variant`, `sex`, `name`, `job`, `items_to_pop`, `cosmetic`, `heart_points`, `has_eaten`, `has_been_pat` | bekannte Werte, wie `PET.deserialize` prüft |
| `npc` | je Dorfbewohner `heart_points`, `gift_flag`, `talk_flag`, `times_spoken_today`, `gifts_given`, `known_gift_preferences` | 34 Einträge, Herzpunkte im Wertebereich |
| `facts` | ihre persönlichen Fakten aus `t2_world_facts` nach der Regel `mp_prog_personal_rule` (S27 ergänzt sie), ohne die abgeleiteten (`gold`, `health`, `stamina` …) | höchstens 512 Namen, Wert Zahl, Wahrheitswert oder kurzer Text |
| `scenes` | ihr Teil von `scene_history`: `MP_LOCAL_SCENES`, ab S27 dazu die Szenen, für die `mp_scene_mine` gilt | nur bekannte Szenen |
| `stats` | aus `game_stats` nur, was das Spiel wieder liest: Anzahl von `items_cooked`, `items_woodcrafted`, `items_forged`, `bugs_caught`, `fish_caught`, `crop_harvests`; `enemies_killed`, `gross_essence`; `animals`; die letzten 200 `purchases`; die verschiedenen Gegenstände aus `items_eaten` | Zahlen ab 0, Listen begrenzt |
| `photos` | `date_photos`: je Foto `npc`, `date`, `timestamp` und das Bild | Reihenfolge fest (Gegenstände tragen den Index); Bild je Foto höchstens 256 KiB, sonst leer |

Größe (kompaktes JSON, gerechnet aus den Enum-Größen der Referenz: 2 733 Gegenstände, 169 Perks, 207 Briefe, 34
Dorfbewohner, 416 Aussehen-Teile; ein Inventarplatz rund 225 Byte):

| Abschnitt | üblich | schlimmster Fall |
|---|---|---|
| `core`, `id`, `look` | 8 KB | 11 KB |
| `inv` | 8 KB | 12 KB |
| `book` | 50 KB | 224 KB |
| `mail` | 7 KB | 19 KB |
| `npc` | 13 KB | 72 KB |
| `facts`, `scenes`, `day`, `home`, `mount`, `pet` | 8 KB | 18 KB |
| `stats` | 6 KB | 24 KB |
| `photos` ohne Bilder | unter 1 KB | 6 KB |
| **Summe** | **rund 100 KB** | **rund 390 KB** |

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

**Datei `npcs`** (16 Schlüssel je Dorfbewohner): `heart_points`, `gift_flag`, `talk_flag`, `times_spoken_today`,
`gifts_given`, `known_gift_preferences` sind F (`npc`). `animation`, `cardinality`, `outfit`, `current_activity`,
`current_routine`, `location_position`, `schedule_name`, `had_arrived`, `simulated_distance_traveled`,
`swap_schedule_request` sind W: Jede Maschine simuliert den Tagesablauf selbst, den Rest gleicht der Dorfbewohner-Sync ab.

**Datei `quests`** (7 Schlüssel): `blackboard`, `completed_quests`, `completion_timestamps`, `request_board`,
`active_quests` sind W (Quests gemeinsam, reisen in der Weltkopie). `manual_quest_unlocks` ist W und reist heute nicht
mit (Fund für S43). `request_board_read_entries` ist L (nur die Lesemarke am Brett).

**Datei `game_stats`:** gekürzt in `stats`. Das Spiel liest davon nur die dort genannten Werte wieder
(`Requirements.gml`, `SellAnimalsMenu.gml`, `AriUtils.gml`, `TextboxMenu.gml`); alles andere sind Protokolle, die
unbegrenzt wachsen. Die sechs Anzahlen werden beim Setzen als Listen dieser Länge wiederhergestellt.

**Datei `date_photos`:** F (`photos`). **`header`, `info`:** abgeleitet, L.

### 1.4 Gold, Ansehen, Bank

- `renown` bleibt geteilt (Zahlen-Sync `r`), steht nicht in der Figur. `deserialize_stats` setzt es mit; der Mod
  stellt den geteilten Wert danach wieder her.
- `gold` steht ab Formatversion 1 in `core` (ihr Beutel). Solange die gemeinsame Kasse gilt (bis S30), wird der Wert
  gespeichert, aber **nicht angewandt**: Es gilt `progress.gold` aus der Weltkopie. S30 schaltet um, ohne das Format
  zu ändern.
- Die Bank ist Welt. Sie bekommt einen eigenen Block in der Beidatei des Host-Stands und reist in `progress` der
  Weltkopie. Form und Buchungen legt S29 fest.

## 2. Ablage

**Empfehlung: eigene Datei neben der Beidatei, im selben Ordner, drei Generationen.**

- `<Präfix>.fh.json` (neueste), `<Präfix>.fh.1.json`, `<Präfix>.fh.2.json`. Vor jedem Schreiben beim Host-Speichern
  wandern die Dateien durch Umbenennen eine Stelle weiter; geschrieben wird erst in `<Präfix>.fh.tmp`, dann umbenannt.
  Eine halb geschriebene Datei gibt es so nicht.
- **Warum nicht in der Beidatei selbst:** MMAPI liest bei jedem Speichern die alte Beidatei, schreibt sie als `.bak`
  und schreibt die neue, beides eingerückt auf dem Hauptthread (`mmapi_modsave_run_save`,
  `__mmapi_backup_last_good`). Mit der Figur wären das bis zu 0,4 MB lesen und 0,8 MB schreiben je Speichern und bei
  jedem kleinen Schreiben (`mt_modsave_write`). Und die Ladeliste liest die Beidatei jedes Stands.
- **Warum nicht im Spielstand:** Das Format des Spiels bliebe nicht unberührt; I5 und jedes Spiel-Update wären ein Risiko.
- **Welche Generation gilt:** Beim Laden nimmt der Host die neueste Datei, deren `wcal`/`wclk` nicht nach dem
  Zeitpunkt des geladenen Stands liegt. Lädt er einen älteren Stand des Hofs (alle Stände eines Hofs teilen das
  Präfix), geht ihre Figur so mit zurück, statt der Welt voraus zu sein. Passt keine, gilt die älteste.
- **I5:** Ohne Mod liest niemand die Datei; der Stand lädt wie immer. Der Laborfall INV-NOMOD läuft mit einem Stand,
  neben dem eine Figur liegt.
- **Kopieren und Steam Cloud:** Wer den Host-Stand von Hand kopiert, muss den Ordner `mod_data/<Mod>/saves`
  mitnehmen (steht dann in der Anleitung). Ob Steam Cloud diesen Ordner mitnimmt, ist nicht geprüft; anzunehmen ist
  nein. Absicherung: drei Generationen auf dem Host-PC, und ihr temporärer Stand dient als letzte Kopie (Abschnitt 4,
  Fall „Host kennt sie nicht“). Der Nachweis am echten Host-PC gehört in S23b oder S46.
- **Nie im Repo, nie in einem Bericht** (I8): Die Dateien liegen im Datenordner des Spiels, nicht im Repo; Diagnose-
  und Absturzberichte nehmen `*.fh*.json` nie auf, auch nicht in Auszügen.

## 3. Zuordnung

**Empfehlung: Schlüssel statt SteamID. Das Netzteil rechnet, der Mod sieht nur das Ergebnis.**

- `s:<32 hex>` = die ersten 32 Hex-Zeichen von HMAC-SHA256(Salz, `"steam:" + SteamID64`). Das Salz (32 Hex-Zeichen,
  einmal je Host-Stand gewürfelt) steht im Block `fh` der Beidatei. Der Mod reicht es dem Netzteil über den
  Steuerkanal; das Netzteil kennt die SteamID der Gegenstelle aus Steam und gibt nur den Schlüssel zurück (im Status,
  Feld `peer_key`). HMAC gibt es im Relay und im Netzteil schon (SRP). Die SteamID erreicht GML, Dateien, Log und
  Berichte nie; I8 ist damit durch den Aufbau erfüllt, nicht durch Bereinigung.
- `c:<16 hex>` = die Installationskennung, die jede Seite schon hat und in jedem Zustand mitschickt
  (`mp_client_id`, `player_id`). Sie ist die Ersatzkennung für Labor und Adress-Weg.
- Eine Figur trägt **alle** Schlüssel, unter denen sie je kam (`keys`). Gesucht wird erst nach `s:`, dann nach `c:`.
  So findet dieselbe Person ihre Figur über Steam und über Adresse, und nach einer Neuinstallation über Steam.
- Die Installationskennung ist selbst behauptet. Das reicht, weil nur beitritt, wer den Code hat, und weil ihre
  Figur immer nur an die Gegenstelle zurückgeht, die den Schlüssel vorzeigt.
- **Unbekannte Kennung, aber es liegt eine Figur, die gerade niemand spielt** (Neuinstallation ohne Steam, anderes
  Gerät): Der Host wird einmal gefragt, ob die Besucherin eine vorhandene Figur übernimmt (Auswahl nach Name) oder
  neu beginnt. Ohne diese Frage wäre die alte Figur verwaist.
- Wer den Hof wechselt, hat dort eine andere Figur: Die Datei gehört zum Stand, wie in Stardew.
- Der Chat (S52) nimmt denselben Schlüssel als Absender-Kennung.

Abweichung von der übernommenen Empfehlung zu E14 („SteamID nur beim Host“): Die SteamID bleibt beim Host, aber nur
im Netzteil; in der Datei steht der Schlüssel. Wer die Datei **und** das Salz hat, kann eine vermutete SteamID
prüfen; beides liegt nur auf dem Host-PC. Der Nutzer bestätigt das mit Tor E14 (Frage 2).

## 4. Beitritt

Die Figur reist **in der Weltkopie** (`world_snapshot.json`), als neuer Schlüssel `farmhand`. Keine eigene Paketart
für diese Richtung: Die Kopie trägt schon `progress`, hat Platz (Grenze 64 MiB) und wird hinter der Blende angewandt.

```
"farmhand": { "farm": "<Präfix des Host-Stands>", "state": "known" | "new" | "ask", "fig": { ... wie in 1.1 ... } }
```

Ablauf bei ihr:

1. **Titel.** Die Kopie ist da, bevor sie startet (wie heute für den Hofnamen). Ihr Mod wählt:
   ihren temporären Stand für diesen Hof (Abschnitt 6), sonst ihren neuesten heutigen Gast-Stand (Migration,
   Abschnitt 8), sonst New Game. Bei New Game mit `state: "known"` ist die Charaktererstellung mit Name, Geburtstag,
   Pronomen und Aussehen der Figur vorbelegt und gesperrt wie heute der Hofname; mit `state: "new"` ist sie frei.
   Das ist der erste Beitritt: eine neue Figur über die Charaktererstellung.
2. **Welt und Figur hinter der Blende** (`mp_world_apply`): erst prüfen, dann setzen. Geprüft wird die ganze Figur,
   bevor ein Feld gesetzt wird; schlägt die Prüfung fehl, bleibt ihre geladene Figur, und sie sendet in dieser
   Sitzung **keine** Figur (sonst überschriebe ein alter Stand die gute Kopie beim Host). Sie und der Host sehen einen
   Hinweis.
3. **Genau einmal je Spielstart.** Spätere Weltkopien derselben Sitzung (jeder Morgen, Neuverbindung) tragen
   `farmhand` auch, aber sie wendet es nicht mehr an: Ab jetzt ist ihre laufende Figur die Quelle, der Host die Ablage.
4. **Ruheregel**, wenn der Spieltag der Figur (`cal`) vor dem der Welt liegt (Abschnitt 7).
5. **Host kennt sie nicht** (`state: "new"`): Sie schickt ihre geladene Figur einmal ganz. So entsteht die Figur beim
   ersten Beitritt, bei der Migration und, als Rettung, wenn die Datei beim Host verloren ging. Bedingung: Ihr Stand
   trägt denselben Hof (`farm`) oder noch keinen (heutiger Gast-Stand). Ein temporärer Stand eines **anderen** Hofs
   wird nie hochgeladen; dann New Game.

Mischbetrieb: Eine Joinerin mit alter Version überliest `farmhand` und spielt wie heute mit ihrem eigenen Stand; der
Host legt für sie nichts an.

## 5. Speichern

**Nur der Host speichert die Figur.** Zwei Ebenen:

| Ebene | Inhalt | Wann geschrieben |
|---|---|---|
| Speicher des Hosts | der neueste Stand jedes Abschnitts, den sie geschickt hat | laufend |
| Platte des Hosts (`.fh.json`) | die Figur zum Zeitpunkt eines Host-Stands | wenn der Host speichert (Tagesende, Speichern am Tagebuch, Notspeicher S04), und einmal am Morgen (unten) |

Die Platte läuft der Welt nie voraus. Das ist dieselbe Regel, die für die Truhen in der Beidatei schon gilt
(`mt_modsave_data`, `_live`).

**Weg zum Host: eigene Paketart 6 `FigurePart`** (die Nummer ist frei, seit die Spielstand-Kopie entfällt), nach dem
Muster des Diagnose-Berichts (Paketart 5): ein Abschnitt als rohes UTF-8-JSON, höchstens 256 KiB, nur Joinerin an
Host, zuverlässig und in Reihenfolge, höchstens 4 Pakete je Sekunde; eine ältere Gegenstelle verwirft die
unbekannte Art. Nicht über die Ereignisliste: Die reist mit jedem Zustand erneut, bis sie bestätigt ist.

```
{ "v": 1, "s": "<Abschnitt>", "rev": <Zähler>, "cal": <Zeit>, "f": "" | "eod" | "morn" | "bye" | "new", "d": { ... } }
```

**Wann sie schickt:**

- **Alle 30 Sekunden**, was sich geändert hat. Je Prüftakt wird ein Abschnitt reihum auf Änderung geprüft und
  höchstens einer gelesen und geschickt, damit ihr Laptop keinen spürbaren Tick bekommt (K3, K4). Große, seltene
  Abschnitte (`book`, `stats`, `photos`) nur, wenn sich ihre Zählwerte ändern.
- **Beim Schlafen** (`eod`): alles Geänderte, bevor sie „schläft“ meldet. Ihr Zustand trägt den Zähler des letzten
  Teils (`fhr`); der Host lässt den Tag erst enden, wenn er diesen Stand hat, sie nicht verbunden ist oder 5
  Sekunden um sind (Zusatzbedingung in `mp_partner_lets_day_end`).
- **Am Morgen** (`morn`): nach ihrem eigenen Tageswechsel und der Weltkopie alles Geänderte. Der Host schreibt die
  Datei dann einmal neu, mit dem Zeitstempel seines Nacht-Stands. So liegt ihre Figur genau so auf der Platte, wie
  ihr eigenes Spiel sie durch die Nacht gebracht hat.
- **Beim Verlassen** (`bye`): zurück zum Titel oder Spiel beenden, soweit die Verbindung noch steht.
- **Wenn der Host am Tagebuch speichert:** Er fordert ihren Stand an und wartet hinter der Speicher-Blende höchstens
  2 Sekunden darauf.

**Der Host prüft alles, was kommt** (Vertrauensgrenze): Größe und JSON-Tiefe im Netzteil (Tiefe höchstens 16, wie beim
Diagnose-Bericht), dann im Mod Abschnittsname, Version, steigender Zähler, Typen, Anzahlen und bekannte Namen nach
1.2. Abgelegt wird nur, was die Prüfung bestanden hat, Feld für Feld übernommen (nie das empfangene Struct als
Ganzes). Der Host setzt ihre Werte nie in seine eigene Figur oder seine Dorfbewohner. Ein schlechtes Paket wird
verworfen, zählt in einen Diagnose-Bericht und lässt die abgelegte Figur unverändert.

**Was bei Störungen gilt:**

| Fall | Folge |
|---|---|
| Sie verliert die Verbindung oder stürzt ab, der Host spielt weiter | Der Host behält ihren letzten Stand (höchstens 30 Sekunden alt) und schreibt ihn beim nächsten Speichern. Kommt sie in derselben Host-Sitzung zurück, bekommt sie ihn wieder. In dem Fenster kann ein gerade aufgehobener Gegenstand fehlen oder ein gerade abgelegter doppelt sein |
| Sie verliert die Verbindung und spielt im selben Spiel weiter | wie heute: Nach der Neuverbindung gilt ihre laufende Figur, ihre Welt-Ereignisse spielt sie nach (`mp_world_replay_own`) |
| Der Host stürzt ab oder beendet ohne Speichern | Welt **und** ihre Figur stehen wieder beim letzten Host-Stand. Der Tag ist für beide weg, nichts ist doppelt. Mit dem Notspeicher (S04) gilt dessen Stand, samt ihrer Figur aus dem Speicher des Hosts |
| Der Host verliert Strom beim Schreiben | Die vorige Generation gilt (Umbenennen, Abschnitt 2) |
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
  Beim Speichern schreibt der Host ihre Figur unverändert in die neue Generation.
- **Haus und Zimmer:** Es gibt ein Haus für beide (`docs/PLAN-HOUSING.md`); ihr Zimmer ist ihr Bett
  (`last_bed_used`). Bett und Möbel sind Welt und gehören dem Host-Stand; der Host kann sie ändern, während sie fehlt.
- **Wo sie startet:** immer im Haus. An ihrem Bett, wenn an der Stelle noch ein Bett steht, sonst an der Stelle, die
  `mp_save_position` heute liefert. Ihre letzte Position wird gespeichert, aber nur benutzt, wenn sie in einem
  Hausraum liegt. Wer in der Mine abstürzt, wacht also im Haus auf.
- **Ruheregel** beim Beitritt, wenn ihr Spieltag vor dem der Welt liegt, einmal und unabhängig von der Zahl der
  Tage: `ARI.on_new_day()` (Tagesmerker, Zustände, ausstehendes Ansehen), Ausdauer und Leben voll, bei jedem
  Dorfbewohner `times_spoken_today = 0` und `gift_flag = true`, `ARI.inbox.on_new_day()` (fällige Briefe), die
  Tagesmerker aus `day` und die des Tiers zurück. Eine ganze Nacht des Spiels (`new_day`) lässt sich für die Figur
  allein nicht nachholen; sie ändert die Welt mit.

## 8. Migration und Startwerte (Vorgabe für S50, Tor E5)

- **Die Migration ist der erste Beitritt mit der neuen Version, mehr nicht.** Ihr Mod findet keinen temporären
  Stand, lädt ihren neuesten heutigen Gast-Stand wie bisher, der Host meldet `state: "new"`, sie schickt die
  geladene Figur einmal ganz (`f: "new"`). Der Host legt sie ab, schreibt die Datei sofort (einzige Ausnahme von
  „Platte nur beim Host-Speichern“, weil sonst ein Absturz vor der ersten Nacht die Übernahme kostet) und setzt in
  seiner Beidatei den Merker `fh.mig` mit ihrem Schlüssel und dem Spieltag. Nach der Bestätigung markiert ihr Mod
  ihren Gast-Stand als temporär (`temp`, `farm`).
- **Nichts wird überschrieben:** Ihr Gast-Stand bleibt ein gültiger Stand, der Host-Stand bekommt nur eine Datei
  dazu. Der Rückweg auf die alte Version ist damit offen (Auflage aus E7): Die alte Version überliest die Datei.
- **Bricht die Übernahme ab** (Verbindung weg, Absturz), gibt es beim Host keine halbe Figur (abgelegt wird erst die
  vollständige) und der nächste Beitritt wiederholt sie. Der Merker verhindert eine zweite Übernahme für denselben
  Schlüssel.
- **Hat sie keinen Gast-Stand mehr:** New Game, neue Figur.
- **E5, Startwerte der Dorfbewohner-Werte: (a).** Ihre Werte im Gast-Stand sind heute gleich dem gemeinsamen Stand
  (der Zahlen-Sync und jede Weltkopie überschreiben sie). Sie reisen so in `npc` mit, nichts geht verloren, danach
  driften sie (S27). Ihre `scene_history` enthält die Herz-Szenen, die der Host schon gespielt hat; die gelten auch
  für sie als gesehen (steht dann im MODLOG).
- **Die gemeinsame Kasse** wandert nicht mit der Figur, sondern mit S30.

## 9. Wirkung auf andere Schritte

| Schritt | Was dieser Entwurf verlangt |
|---|---|
| S49 | Neue Datei `Mod/MpFarmhand.gml`: lesen (`mt_farmhand_read`, ruft die Speicherfunktionen des Spiels), prüfen, setzen (`mt_farmhand_apply`, spiegelt den Figur-Teil von `load_game`), Ruheregel, Ablage mit drei Generationen, Titelablauf, Kennzeichnung. Beginnt mit HS0. Misst Speicherdauer und Größen (HS13). Texte mit `design:ux-copy` |
| S50 | Abschnitt 8; Fälle MG1 bis MG7 |
| S13, S12 | Paketart 6 `FigurePart` (Codec, Grenzen, Rate, Fuzz-Ziel); `peer_key` aus Salz und SteamID im Status; Salz über den Steuerkanal; SteamID nie in Log oder Status. Die Weltkopie braucht keine Änderung. Für Zwischenausgaben vor dem Netzteil dasselbe im Relay; dessen Protokolldateien gehören der Kette S55 → S03 → S44 |
| S27 | Ihre Werte sind der Abschnitt `npc`, ihre persönlichen Fakten `facts`, ihre Szenen `scenes`. `p_np` und `progress.npcs` entfallen wie im Entwurf `villstats-2`; ein weiteres Feld oder Ereignis braucht es nicht. Was S27 an `mp_prog_personal_rule` und `mp_scene_mine` ergänzt, gilt von selbst für `facts` und `scenes` |
| S29, S30, S31 | `core.gold` ist ihr Beutel, bis S30 gespeichert und nicht angewandt. Bank als Block der Beidatei und in `progress`. Ihr Beutel ist selbst gemeldet; Bank-Buchungen prüft der Host |
| S04 | Der Notspeicher läuft nur beim Host und schreibt die Figuren aus dem Speicher mit, als eigene Generation mit seinem Zeitstempel. Bei der Joinerin schreibt er nichts Dauerhaftes |
| S52 | Absender-Kennung = Schlüssel aus Abschnitt 3; Anzeigename aus `id.name` |
| S02 | `MpSaves.gml`, `MpTitle.gml`: Kennzeichnung und Wahl des temporären Stands kommen mit S49, nicht früher |
| S06 | INV-NOMOD mit einem Stand, neben dem eine Figur liegt |

## 10. Laborfälle

Zuerst rot sein müssen in S49: HS0, HS1, HS2, HS5, HS10. In S50: MG1, MG2.

| Fall | Schritte | Erwartet |
|---|---|---|
| HS0 | Eine Instanz: Figur lesen, auf eine frisch geladene andere Figur setzen, wieder lesen | beide Auslesungen gleich, je Abschnitt; keine ERROR-Zeile; Anzeige (Leiste, Werte, Aussehen) stimmt. Rot für einen Abschnitt heißt Umweg aus Abschnitt 0 |
| HS1 | Erster Beitritt, Charaktererstellung, ein Tag, beide schlafen | Datei beim Host hält ihre Figur; der Host-Stand lädt in einer Instanz ohne Mod (I5) |
| HS2 | Ihren temporären Stand löschen, beitreten | Erstellung vorbelegt; Inventar, Werkzeuge, Fähigkeiten, Aussehen, Rezepte, Post, Herzen, Tier und Reittier wie vorher; Name stimmt in Dialogen |
| HS3 | Ihr temporärer Stand ist zwei Tage älter als die Figur beim Host | Figur vom Host gilt |
| HS4 | Ihr Spiel mitten am Tag beenden (kill), wieder beitreten | Verlust höchstens 30 Sekunden; Welt des Hosts unverändert |
| HS5 | Spiel des Hosts mitten am Tag beenden (kill), beide neu | Welt und ihre Figur stehen beim Morgen; kein Gegenstand doppelt |
| HS6 | Tagesende mit beiden | Host wartet auf ihren `eod`-Stand; am Morgen `morn`, Datei neu, Zeitstempel = Nacht-Stand |
| HS7 | Host speichert am Tagebuch | ihr Stand wird angefordert, Datei passt zum Stand |
| HS8 | Host spielt drei Tage allein und entfernt ihr Bett, dann tritt sie bei | Ruheregel einmal, sie steht im Haus, kein Absturz |
| HS9 | Host lädt einen älteren Stand desselben Hofs | die Generation mit passendem Zeitstempel gilt |
| HS10 | Gefälschte Pakete: zu groß, unbekannter Gegenstand, falscher Typ, 500 Plätze, fallender Zähler, unbekannter Abschnitt | alle verworfen, abgelegte Figur unverändert, Host ohne ERROR-Zeile, ein Diagnose-Eintrag |
| HS11 | Zweite Besucherin mit anderer Kennung; dieselbe Person über Steam-Attrappe und über Adresse; unbekannte Kennung bei verwaister Figur | eigene Figur; dieselbe Figur; Rückfrage beim Host |
| HS12 | Nach HS1 bis HS11 alle Dateien, Logs und Berichte durchsuchen | keine SteamID, nur Schlüssel (I8) |
| HS13 | Weit gespielter Laborstand: Größen je Abschnitt, Foto-Bilder, Speicherdauer des Hosts mit und ohne Figur, ihr Tick beim Senden | Zahlen im Laufbericht; Speichern ohne spürbare Verlängerung (A5), kein Tick über der Grenze aus K3 |
| HS14 | Neueste Datei beschädigen; danach alle drei löschen | vorige Generation gilt; danach lädt sie ihre Figur aus ihrem temporären Stand hoch |
| HS15 | Solo spielen; ihren Solo-Hof ansehen | kein Mod-Job ändert etwas (I4); Solo-Hof unberührt |
| HS16 | Figur vom Host absichtlich unbrauchbar machen, beitreten | sie sendet nichts, Datei beim Host unverändert, Hinweis bei beiden |
| MG1 | Laborstand im heutigen Format (Gast-Stand bei ihr, Host-Stand ohne Datei), neue Version, beitreten | Auslesung ihrer Figur vor und nach der Übernahme gleich; Merker gesetzt; ihr Gast-Stand ist als temporär markiert und sonst unverändert |
| MG2 | Noch einmal beitreten | keine zweite Übernahme, Figur vom Host gilt |
| MG3 | Sie hat keinen Gast-Stand | New Game, neue Figur |
| MG4 | Zwei Gast-Stände | der neueste wird übernommen, der ältere bleibt unberührt |
| MG5 | Übernahme mittendrin abbrechen (kill) | keine halbe Figur beim Host; der nächste Beitritt wiederholt |
| MG6 | Herzen vor und nach der Übernahme vergleichen | gleich dem gemeinsamen Stand (E5 a) |
| MG7 | Zurück auf die alte Version, beide laden ihre Stände | beide Stände laden und verbinden wie vor der Übernahme |

## 11. Offene Fragen, je mit Empfehlung

| # | Frage | Empfehlung | Wer |
|---|---|---|---|
| 1 | Ablage | eigene Datei neben der Beidatei, drei Generationen | Nutzer (E14) |
| 2 | Kennung | Schlüssel aus SteamID im Netzteil, Installationskennung als Ersatz | Nutzer (E14) |
| 3 | Takt und Speichern | 30 Sekunden, Schlafen, Verlassen, Host-Speichern; Platte nur beim Host-Speichern und am Morgen | Nutzer (E14) |
| 4 | Host spielt ohne sie | Figur ruht, Start immer im Haus | Nutzer (E14) |
| 5 | Temporärer Stand in der Ladeliste | sichtbar, gekennzeichnet, löschbar; allein gespielt zählt nicht | Nutzer (E14) |
| 6 | Unbekannte Kennung bei verwaister Figur | Host wird gefragt | Nutzer (E14) |
| 7 | Date-Fotos | Bild reist mit, wenn es je Foto unter 256 KiB bleibt; sonst bleibt das Foto leer, Gegenstand und Eintrag bleiben | Nutzer (E14), Zahl aus HS13 |
| 8 | Statistik (`game_stats`) | gekürzt auf das, was das Spiel wieder liest; die Protokolle gehen mit dem temporären Stand verloren | Gegenprüfung |
| 9 | Fundbüro, `manual_quest_unlocks`, `props`, `daycare`, Fischfalle reisen heute nicht mit der Welt | als Funde an S43; nicht Teil der Figur | S43 |
| 10 | Foto-Möbel in der Welt tragen den Listenplatz der Maschine, die sie aufstellte | Fund an S43; mit `photos` beim Host lässt es sich später lösen | S43 |
| 11 | Umweg „speichern und neu laden“ | nur für Abschnitte, die in HS0 rot sind | S49 nach HS0 |
| 12 | Steam Cloud und der Ordner `mod_data` | am echten Host-PC nachsehen (S23b oder S46), bis dahin als „nicht mitgenommen“ behandeln | Nutzer-Termin |

## 12. Vorlage Nutzer: Tor E14

Eine Zeile genügt, zum Beispiel: „E14: 1 bis 7 wie empfohlen“.

1. **Wo liegt ihre Figur?** (a) Eigene Datei neben der Beidatei des Host-Stands, drei Generationen. Folge: Der Stand
   lädt weiter ohne Mod; wer den Stand von Hand kopiert, nimmt den Mod-Ordner mit. (b) In der Beidatei selbst.
   Folge: eine Datei weniger, aber jedes Speichern und die Ladeliste werden langsamer. (c) Im Spielstand. Folge: Das
   Format des Spiels wird verändert. **Empfehlung (a).**
2. **Woran wird sie erkannt?** (a) An einem Schlüssel, den das Netzteil aus ihrer SteamID rechnet; die SteamID steht
   in keiner Datei. (b) An der SteamID im Klartext in der Datei beim Host. Folge von (b): einfacher, aber die SteamID
   läuft durch den Mod und kann in ein Log geraten. **Empfehlung (a)**; das ist strenger als die übernommene
   Empfehlung „SteamID nur beim Host“.
3. **Wie oft reist die Figur, und wann wird sie gespeichert?** Alle 30 Sekunden, beim Schlafen, beim Verlassen und
   wenn du speicherst; auf die Platte nur zusammen mit deinem Stand. Folge: Stürzt **ihr** Spiel ab, fehlen ihr
   höchstens 30 Sekunden. Stürzt **dein** Spiel ab oder beendest du ohne zu schlafen, ist der Tag für beide weg, wie
   in Stardew, und nichts ist doppelt. Die Alternative (ihre Figur auch zwischendurch auf die Platte) rettet ihren
   Tag, kann aber Gegenstände verdoppeln oder verlieren. **Empfehlung: wie beschrieben.**
4. **Du spielst ohne sie.** Ihre Figur ruht; ihr Bett und ihre Möbel gehören zum Hof und du kannst sie ändern. Sie
   startet immer im Haus, auch nach einem Absturz in der Mine. **Empfehlung: so.**
5. **Ihr temporärer Stand** erscheint in ihrer Ladeliste mit eigener Kennzeichnung und lässt sich löschen. Lädt sie
   ihn allein, zählt nichts davon. Alternative: verstecken (dann kann sie ihn nicht löschen). **Empfehlung: sichtbar.**
6. **Neues Gerät ohne Steam:** Kommt jemand mit unbekannter Kennung und es liegt eine Figur, die gerade niemand
   spielt, wirst du gefragt, ob sie diese Figur bekommt. Alternative: immer neue Figur. **Empfehlung: fragen.**
7. **Date-Fotos:** Sind die Bilder zu groß für die Datei, bleibt ein Foto nach dem Verlust ihres temporären Stands
   leer (der Gegenstand bleibt). **Empfehlung: hinnehmen**, Zahl folgt aus der Messung in S49.

E5 (Startwerte) ist mit (a) übernommen und braucht hier keine neue Antwort. E19 und die Dates-Ausnahme aus E15 sind
nicht entschieden; dieser Entwurf hängt an keinem von beiden.

## 13. Nicht geprüft, Risiken

- **Nichts hiervon lief im Spiel.** Dass sich Inventar, Post, Zustände und Aussehen im laufenden Spiel sauber
  setzen lassen, ist aus dem Code geschlossen (Abschnitt 0). HS0 ist der erste Fall in S49.
- **Die Größen sind gerechnet, nicht gemessen;** die Foto-Bilder sind unbekannt (HS13).
- **Spiel-Updates:** Was das Spiel an alten Ständen repariert, erreicht die Figur beim Host nicht. Sie trägt die
  Spielversion (`gv`); bei Abweichung wird sie tolerant gesetzt (unbekannte Namen fallen weg, wie beim Laden) und
  einmal gewarnt. Nach jedem Spiel-Update `Patches.gml` und die Schlüssel aus 1.3 gegen `SaveGame.gml` vergleichen.
- **Das Fenster von 30 Sekunden** bei ihrem Absturz kann einen Gegenstand kosten oder verdoppeln. Kleiner geht es
  nur mit einem kürzeren Takt (Last auf ihrem Laptop).
- **Geld ist selbst gemeldet,** bis die Bank beim Host bucht (S30).
- **Größter Umbau am Datenmodell im Plan:** S13, S27 und S30 bauen darauf. Sie starten erst, wenn E14 entschieden ist.
