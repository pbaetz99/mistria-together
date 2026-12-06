# Plan: Truhen überall

Stand 06.12.2026, nur Planung (Spielcode nur gelesen, nichts gestartet, nichts gebaut, kein Lab, kein MOMI).
Kürzel: `REF` = `/home/baetz/.cache/mistria-ref/build-25915137/assets/gml/scripts/GameplaySystems/` (Spielcode, nur lesen), `FID` = `/home/baetz/.cache/mistria-ref/build-25915137/assets/fiddle/` (Spieldaten), `MOMI` = `/home/baetz/.cache/mistria-ref/momi-0.18.0/assets/gml/scripts/mmapi/`, `Mod` = `mod/gml/`.

## Kurz gesagt (für euch beide)

Gewünscht war (Wortlaut): Truhen sollen **überall** stehen dürfen, nur nicht auf Kollisionsflächen (Bäume, Häuser usw.) und mit der Ausnahme „im Haus (drinnen)“, damit man **beim Schreiner** eine Kiste hinstellen kann.

Das Spiel erlaubt Truhen heute nur auf Farm, im eigenen Haus, in den Gewächshäusern und im Mini-Museum (`FID object_prototypes/furniture.toml:70-80`). Alle anderen Orte lehnt es an vier Stellen ab (Cursor, Benutzen, Regelprüfung, Aufheben). Das lässt sich ändern, **aber nicht allein mit Daten**: Sobald man die Orte freigibt, prüft das Spiel dort Wände und Bäume nicht mehr (Abschnitt 1). Darum braucht es eine kleine Sperre im Mod.

**Empfehlung:** Erste Welle bauen (ca. 5–7 Stunden inklusive Lab-Test, ein neues Mod-Datei `Mod/MpChests.gml`, kein neuer Spielstand-Block, keine neue Oberfläche). Danach gilt:

1. **Jede Truhe darf in jedem Ort stehen, den das Spiel speichert**: Stadt, Östliche Straße (dort steht der Schreiner), Narrows, Strand, Gipfel, Hayden-Hof, Tiefer Wald, Drachenhain, Westruinen, Minen-Eingang, dazu wie bisher Farm und Haus.
2. **Nie auf etwas, das den Weg versperrt**: Bäume, Felsen, Wände, Zäune, Wasser, andere Objekte, Gebäude. Auch nicht direkt vor Türen und Wechselstellen.
3. **Aufheben geht überall dort, wo man sie hinstellen kann** (das Spiel verlangt dieselbe Liste).
4. **Beim Partner erscheint die Truhe sofort, auch Inhalt, auch wenn er in einem anderen Ort steht.** Das trägt der vorhandene Weg schon (Abschnitt 5).
5. **Beim Schreiner drinnen** (und in allen anderen NPC-Häusern) **nur über eine Konstante**, Standard `false`: Dort speichert das Spiel nichts, die Truhe wäre über Nacht oder nach dem Laden weg (Abschnitt 2). Mit `true` wird der Ort zusätzlich speicherbar gemacht (Zweite Welle).

**Offene Frage an euch (eine):** Der Wunsch lässt zwei Lesarten zu: (a) „drinnen nicht, aber vor dem Schreiner“ (draußen auf der Östlichen Straße) oder (b) „auch im Haus des Schreiners“. Der Plan liefert beides über **eine** Konstante (`MP_CHESTS_NPC_INTERIORS`). Standard ist (a), weil es das kleinere Risiko ist und dem Wortlaut „Ausnahme Häuser“ entspricht.

---

## Abhängigkeiten zu laufender Arbeit

| Laufende Arbeit | Berührt |
|---|---|
| Haus und Einrichtung (`docs/PLAN-HOUSING.md`) | Gleiche Ereignisse (`fspawn`, `cslot` mit `loc`/`di`). Nichts doppelt bauen, nur den Weg nutzen. |
| Mod-Kopf `mod/manifest.json` (`requires_hooks`) | Es kommen `furniture.place_guard` und ein Start-Ereignis dazu. |
| Eingebaut-Plan (`docs/PLAN-NATIVE.md`) | Text-Regeln dort gelten hier (`MpLocale.gml`, `eng.toml`). |

---

## Entscheidungen (06.12.2026)

- **Die Orte kommen aus den Spieldaten, nicht aus einer Handliste:** Freigegeben wird jeder Ort mit `serializable = true` (`FID locations.toml`, Spalte „speichert“ in Abschnitt 2), außer den Ausschlüssen unten. Neue Orte späterer Spielversionen folgen von selbst.
- **Daten zur Laufzeit ändern statt Fiddle-TOML.** Wie MOMI Arrays in einer Mod-Fiddle-Datei zusammenführt (ersetzen oder anhängen), ist **unbelegt**; bei „ersetzen“ müssten 64 Truhen je 10+ Orte nachtragen. Die Liste `placeable_locations` ist ein Feld im Prototyp-Struct (`REF Data/Grid/Furniture.gml:91`) und wird zur Laufzeit gelesen; ein einmaliges, wiederholbares Anhängen ist kleiner und hält Konstante und Ausschlüsse an einem Ort.
- **Sperre über den MMAPI-Hook `furniture.place_guard`** (nur Veto), nicht über Ersetzen einer Spielfunktion (globale Skript-Funktionen lassen sich nicht ersetzen).
- **Die vom Spiel geprüften Regeln bleiben, wo sie heute gelten:** In Farm, Haus, Gewächshaus, Mini-Museum prüft die Sperre genau die alte Regel („Placeable“), damit sich dort nichts ändert.
- **Keine neue Oberfläche.** Wenn die Sperre eine Platzierung verweigert, passiert das, was das Spiel bei „geht nicht“ schon tut (nichts wird verbraucht). Eine Kurzmeldung ist optional (Textvorschlag unten).
- **Der Host-Spielstand bleibt die Wahrheit.** Kein Mod-Speicher, kein neues Ereignis.

---

## 1. Wo das Spiel entscheidet, ob eine Truhe stehen darf

| Stelle | Beleg | Was sie prüft | Kann der Mod sie ändern? |
|---|---|---|---|
| Cursor-Vorschau | `REF Data/Grid/Furniture.gml:1564` (`create_test_placement_furniture_draw_info`), Gültigkeit `:1741-1746` | `furniture_test_flag_mask` **und** `placeable_locations` enthält den aktuellen Ort | Liste: ja (Laufzeit-Daten). Ergebnis „gültig“: **nein** (kein Hook; nur der Sprite-Filter `furniture.preview_sprite`, `MOMI mmapi_hook_catalog.gml`) |
| Benutzen (Platzieren) | `REF Items/use_item.gml:87-96` | `placeable_locations` des Prototyps enthält den Ort, sonst `break` (nichts wird verbraucht, `:110-125`) | Liste: ja. Zusätzlich Hook `items.use_guard` (nur Veto) |
| Schreiben ins Gitter | `REF Data/Grid/Furniture.gml:571` (`write_furniture_to_location`), Maske `:1987-2042` | Größe, Rotation, dann `furniture_test_flag_mask` | **Hook `furniture.place_guard`** (Veto nur mit einem echten `false`, `undefined` oder `true` lässt durch; `MOMI mmapi_hook_catalog.gml:50`, Seam `furniture_place_guard`: Ctx `{ grid, x, y, proto, stack_count, rotation }`) |
| Regelraster `rule_grid` | `REF Data/Grid/Furniture.gml:2029-2031`, Auswertung `Grid.gml:606-660`, Parser `GridUtils.gml:589-640` | Nur **wenn** der Ort in `placeable_locations` steht: `"F"` = Zelle trägt das Raum-Editor-Flag Placeable; `"A"` = keine Anforderung | Laufzeit: Raster der Truhen auf `TileFlag.None` setzen; die Sperre ersetzt die alte Regel dort, wo sie galt |
| Zelle frei | `REF GridUtils.gml:70-83` (`can_write_object_on_node`, Aufruf mit `can_overlap_collision = true` bei `Furniture.gml:2033`) | Kein Objekt auf der Zelle, Terrain = Boden (Wasser, Lava fallen weg), kein Teppich | nicht nötig, bleibt wie es ist |
| Aufheben | `REF Data/Grid/GridActions/Pick.gml:20` und `:431` (`can_pick_node`) | `placeable_locations` enthält den Ort | folgt automatisch aus der Liste |
| Laden | `REF Data/Grid/__GridGeneral/Grid.gml:1071-1124` (`load_objects` → `write_node`) | Läuft über denselben `write_furniture_to_location`; schlägt er fehl, wird die Truhe still verworfen (`:1118-1124`) | Hook muss das Laden **durchlassen** (siehe Entwurf) |

**Kernbefund:** Die Frage „steht da ein Baum oder eine Wand?“ beantwortet im Spiel nicht die Maske, sondern das **Raum-Editor-Flag Placeable** (`Grid.gml:630`). `can_write_object_on_node` wird mit `can_overlap_collision = true` gerufen (`Furniture.gml:2033`), prüft also `node_collideable` nicht. Das Flag steht nur auf Zellen, die die Leveldesigner als „hier darf man bauen“ freigegeben haben. Gibt man einen Ort frei und lässt das Raster auf `"F"`, ist die Stadt praktisch gesperrt. Setzt man das Raster auf `"A"`, geht die Truhe **durch Wände und Bäume** (`node_collideable` bleibt ungeprüft). Deshalb: Raster `"A"` plus eigene Kollisionsprüfung im Hook.

**Verworfen (mit Grund):**

- *Placeable-Flag auf alle freien Zellen schreiben.* Das gleiche Flag erlaubt auch Umgraben und Pflanzen (`REF Data/Grid/GridActions/Shovel.gml:22`, `Plant.gml:55`) und lenkt Haustiere (`REF Pet.gml:529`). Die Stadt würde zum Acker.
- *Fiddle-TOML pro Truhe mit voller Liste.* Zusammenführung unbelegt (oben), ersetzt die Wand-Prüfung ohnehin nicht.
- *Eigene Prüfung im Cursor.* Dafür gibt es keinen Hook; die Vorschau würde „grün“ zeigen, wo die Platzierung scheitert. Nehmen wir hin (Risiko 2).

---

## 2. Speichern, Nacht, Laden, Ladeverhalten ohne Mod

**Was das Spiel speichert:** Nur Orte mit `serializable = true` (`REF Cycle/SaveGame.gml:15`). Geladen wird die Gitterdatei nur dort, sonst baut das Spiel den Ort neu auf (`REF Cycle/LoadGame.gml:293-300`, `first_time_grid_setup` `REF Data/Grid/__GridGeneral/GridInitialize.gml:47`).

Aus `FID locations.toml` (88 Orte, Auszug der Spalten):

| Gruppe | Orte | speichert | Draußen | Setzt sich jede Nacht zurück (`reset_every_night`) |
|---|---|---|---|---|
| Hof | `farm` | ja | ja | nein |
| Außenorte | `town`, `eastern_road`, `deep_woods`, `dragonsworn_glade`, `narrows`, `summit`, `western_ruins`, `beach`, `haydens_farm` | **ja** | ja | **ja** |
| Eigenes Haus | `player_home`, `_west`, `_east`, `_north`, `_upper_central`, `_upper_west`, `_upper_east` | ja | nein | nein |
| Minen-Eingang | `mines_entry` | ja | nein | nein |
| Geschichtsorte | `water_seal`, `earth_seal`, `fire_seal`, `ruins_seal`, `void_seal`, `priestess_quarters`, `narrows_secret`, `beach_secret` | ja | nein | nein |
| NPC-Häuser | z. B. `landens_house_f1`, `landens_house_f2` (Schreiner), `inn`, `general_store_*`, `clinic_*`, `manor_house_*`, `blacksmith_*`, `bathhouse*`, `mill`, … (rund 55) | **nein** | nein | nein |
| Bauwerke | Ställe, Gewächshäuser, Mini-Museum | über `DYNAMIC_GRIDS`, getrennt | nein | nein |
| Täglich neu | `dungeon` (Minen) | nein | nein | – |

**Folge für die Frage „Schreiner drinnen?“:** `landens_house_f1`/`f2` (`FID world_mod.toml:132`, `carpenters_shop_interior`) werden **nicht** gespeichert. Eine Truhe dort wäre nach dem nächsten Laden samt Inhalt weg. Der Schreiner **draußen** (`eastern_road`) speichert dagegen schon.

**Überlebt eine Truhe in der Stadt die Nacht?** Ja. Das nächtliche Zurücksetzen schreibt nur Prioritätsobjekte neu (`REF Data/Grid/__GridGeneral/Grid.gml:432-441`, `REF Data/PriorityObjects.gml:72-130`); ist die Zelle belegt, kommt nur eine Warnung statt eines Objekts (Folge: an der Stelle wächst kein Baum oder liegt kein Fels nach, siehe Risiko 4). Nichts löscht Furniture.

**Wird es ohne Mod geladen?** Ja, mit einer Einschränkung:

- Der Ladeweg prüft `placeable_locations` nur für den Treppen-Tausch (`REF Furniture.gml:577-583`); eine Truhe in der Stadt wird also auch ohne Mod geladen (Regelprüfung gilt nur bei Orten **in** der Liste, `Furniture.gml:2029`).
- Danach kann man sie **öffnen, aber nicht aufheben** (`Pick.gml:20/431`). Inhalt geht nicht verloren, die Truhe bleibt aber stehen (**unbelegt:** ob das Öffnen selbst eine Ortsprüfung hat; im Lab ohne Mod nachsehen).
- MOMI hat dazu Toleranz-Fixes (Items unbekannter oder nicht platzierbarer Objekte landen auf dem Boden): `save_load_*` Engine-Fixes, u. a. `save_load_grid_file_guard` (`MOMI-Binärdatei`, nicht als Datei lesbar; Beleg ist der eingebettete Text, nicht Datei:Zeile).

**NPC-Häuser (Konstante `true`):** Dafür müsste `LOCATIONS[i].serializable = true` zur Laufzeit gesetzt werden, **vor** dem ersten Laden. MOMI 0.18.0 deckt den Fall „alter Spielstand ohne Gitterdatei“ ab (`save_load_grid_file_guard`: fehlende Datei → `first_time_grid_setup`). Kosten: pro Haus eine Gitterdatei mehr im Spielstand und im Welt-Snapshot (`Mod/MpWorld.gml:31-36`); Größe **unbelegt** (im Lab messen). **Ohne Mod** ignoriert das Spiel diese Dateien und baut die Häuser neu: **Inhalt der Truhen in NPC-Häusern ginge dann verloren.** Deshalb nicht Standard.

---

## 3. Wege der NPCs

**Wie das Spiel Wege plant (lesen, nicht ändern):**

- Lokale Wege laufen über ein natives Gitter (`hyperpath_*`). Jede Zelle mit `node_collideable` wird dort als „besetzt“ gesetzt (`REF GridUtils.gml:427-441`, Aufbau `REF Pathfinding/Pathfinding.gml:5-37`). Ein Objekt mit Kollision sperrt die Zelle also **sofort** für alle NPCs im aktuellen Ort. Umgekehrt gibt `remove_collision_on_node` sie wieder frei (`GridUtils.gml:455-475`).
- Sitzplätze (`node_pathfinding_sitting`, `GridUtils.gml:581-585`) sind Sonderfälle in Häusern.
- `node_pathfinding_cost` wird im Spielcode nirgends befüllt (`Pathfinding.gml:28,45`, `GridUtils.gml:500` lesen nur); Vorzugswege stehen also **nicht** in lesbaren Daten.
- Die NPC-Ziele sind benannte Punkte (`trellis_point`, `REF NPCs/DefaultNpcBrain.gml:29`), die Liste liegt im Raum-Asset, **nicht** in `FID`. Im Mod nicht lesbar: **unbelegt**.

**Was passiert, wenn man einen NPC-Weg sperrt?**

- Ziel unerreichbar: `calculate_local_path` liefert `undefined` und merkt `last_error` (`REF Pathfinding.gml:56-110`); der Behavior-Tree gibt `Status.Err` zurück und schreibt die Zone des NPC auf „persönlich“ (`REF BehaviorTrees/SubTrees/PathfindingSubTree.gml:14-22`). Beim Planen des Tagesablaufs werden nicht erreichbare Ziele einfach übersprungen (`REF NPCs/ActivitiesAndRoutines.gml:399-415`, `:510-520`).
- Gefangener NPC: Springt zum Ausgangspunkt der Reiseroute und blendet aus (`PathfindingSubTree.gml:35-60`, Meldung „was trapped and will teleport“).
- Weg zwischen Orten: `calculate_map_path` (`Pathfinding.gml:112-155`) ruft das native `hyperpath_calculate_map_path`; wirft das einen Fehler, ruft der Spielcode `crash(...)`. **Unbelegt:** ob das Kartenwegnetz Türzellen als besetzt wertet. Deshalb sperrt die Regel unten die Türzonen vorsorglich.

**Regel für verbotene Zellen (klein gehalten):** Es gibt keine Datenquelle für „hier laufen NPCs“. Darum zwei harte Sperren, die ohne Lesen der Raum-Assets auskommen:

1. **Türzone:** Eine Truhe darf keine Zelle berühren, die innerhalb von 3 Zellen (24 Pixel) um ein Objekt `obj_roomtransition`, `obj_door`, `obj_home_door` oder `obj_pq_door` liegt (`REF Setup`: `RoomService/setup_room.gml:184`, `:629-630`; `gml/objects/obj_roomtransition.gml`). Das sind Laufzeit-Instanzen des aktuellen Orts, die der Hook mit der Spiel-eigenen `collision_rectangle(…, [Objekte])` abfragt (die Maske nutzt dasselbe, `Furniture.gml:2002-2010`).
2. **Engstellen-Probe (optional, Zweite Welle):** Nach dem Platzieren per `PATHFINDING.calculate_local_path(…, quiet=true)` vom Spieler zur nächsten Tür prüfen. Scheitert der Weg, Truhe sofort wieder aufheben. Teurer, nur wenn Tests zeigen, dass die Türzone nicht reicht.

---

## 4. Weitere Blocker

| Thema | Befund | Maßnahme |
|---|---|---|
| Türen, Treppen, Wechselstellen | Laufzeit-Objekte (`obj_roomtransition` u. a.), **keine** Gitter-Objekte; Gitter kennt sie nicht (`setup_room.gml:629-673`). Im eigenen Haus schützt das Placeable-Flag davor, anderswo nichts. | Türzone (Abschnitt 3). |
| Interaktive Objekte, Priority-Objekte, Büsche, Bäume | Sind Gitter-Objekte: Zelle belegt → `can_write_object_on_node` lehnt ab (`GridUtils.gml:70-76`). | nichts zu tun. |
| Kollisionsflächen des Raums (Gebäude, Wände, Zäune, Felsklippen) | `node_collideable` (`GridUtils.gml:427-441`, `Grid.gml:30`). Wird von der Maske **nicht** geprüft (siehe Kernbefund). | Sperre prüft `node_collideable` und `node_can_jump_over` jeder Zelle des Fußabdrucks. |
| Wasser, Lava | Eigene Terrain-Art (`REF Data/Grid/Terrain.gml:55,81`); die Maske verlangt Boden (`can_write_object_on_node(…, TerrainKind.Ground)`, `GridUtils.gml:80`). | nichts zu tun. Brücken: **unbelegt** (im Lab an der Östlichen Straße prüfen). |
| Strand und Gezeiten | Keine Gezeiten im Spielcode (nur Möbelsatz „tide_set“). Wasserzellen sind Wasser-Terrain. | nichts zu tun. |
| Täglich neu gebaute Minen | `dungeon` hat `serializable=false` und baut jeden Tag neu (`REF Dungeon/dungeon_rooms.gml:46`). | **Ausgeschlossen.** `mines_entry` bleibt erlaubt, aber ohne Türzone um `dungeon entry` (unbelegt, im Lab prüfen). |
| Festivals (Stadt/Gipfel) | Festival schreibt Kollision und Zellen-Flags **auf** den Ort (`REF Festivals.gml:125-150`) und nimmt sie danach per `remove_collision_on_node` zurück (`:335-345`). Eine Truhe auf so einer Zelle verlöre danach ihre Kollision. | Zellen aus `grid_flag_edits` aller Festivals sperren (`FID festivals.toml`, `[<name>.decor.<ort>] grid_flag_edits`); zusätzlich Ebenen `collision_layers`: **unbelegt**, nur lesbar über `room_data_read_tile` (`setup_room.gml:215-230`). |
| NPC-Felder (Celine, Hayden) | Zellen mit `TileFlag.NpcFarm` werden nachts bepflanzt (`REF NpcFarming.gml:11`, `Grid.gml:376,510`, `PriorityObjects.gml:129-135`). | Zellen mit NpcFarm sperren. |
| Grabungsstellen, Unzerstörbares | Flags `DigSite`, `DigSiteSpecial`, `Unbreakable` (`Grid.gml:630-650`, `Furniture.gml:685`: Unbreakable macht Möbel unzerstörbar, also nie aufhebbar). | Zellen mit diesen Flags sperren. |
| Sprechpunkte, Zwischensequenzen, Marken | Sequenzen setzen Figuren auf benannte Punkte, nicht auf freie Zellen (`FID cutscenes.toml:1-30`, `trigger`/`end_position`). Eine Truhe am Punkt stört die Szene nicht (Figuren werden gesetzt, nicht gelaufen). | kein Sonderfall. |
| Läden, Kassen, Tresen | Sind Kollisionsflächen des Raums; fallen unter „Kollisionsflächen“. Der Platz **vor** dem Tresen ist frei und damit erlaubt. | im Lab am Gemischtwarenladen ansehen (nur bei Konstante `true`). |
| Spieler/Figur steht auf der Zelle | Die Maske prüft Ari, Haustiere und NPCs nur im aktuellen Raum (`Furniture.gml:2002-2010`; im Aufruf `ignore_ari = grid != GRID`, `:642`). | nichts zu tun. |
| Truhen, die keine „normalen“ sind | `turn_in_box` (Abgabekiste, Quest: `Mod/MpProgress` synchronisiert sie anders), `starter_shipping_box` (Verkaufskiste, `shipping_bin = true`, `Furniture.gml:297`), `stable_storage_chest`/`_gold` (Stallkisten, Barn/Coop), `dragon_chest`, `mimic_storage_chest`, `spring_festival_flower_chest` (Sonderziele), alle `deluxe_icebox_*`/`cottage_fridge_*` (Kühlschränke, Rezeptlogik unbelegt). | **Ausgeschlossen** (Liste unten). |
| Kochen aus Truhen | Rezepte bezahlen aus **allen** Truhen aller Orte (`REF Recipe.gml:240-295`, `STORAGE_NODES`, `Furniture.gml:868-873`: `use_in_crafting` = `belongs_to_ari` und kein Versandkasten). Mit Truhen überall wirkt das weltweit. | Kein Sonderfall nötig, aber im Lab auf Balance achten (Hinweis, nicht Fehler). |

---

## 5. Mehrspieler

| Frage | Befund (`Mod/`) | Ergebnis |
|---|---|---|
| Platzieren und Entfernen | `mp_scan_grid` vergleicht den **aktuellen** Ort (`MpMutations.gml:133-200`) und sendet `fspawn`/`gone`; **jedes** Ereignis trägt `loc` und für Gebäude `di` (`mp_emit_event`, `:309-321`). Empfang: `GRIDS[eloc]` oder `DYNAMIC_GRIDS` (`:541-552`), nur `Dungeon` wird übersprungen. Keine Farm-Annahme beim Empfang. | **Deckt jeden Ort ab.** |
| Anwenden einer Truhe | `fspawn` → `grid.load_objects` (`:620-640`), geht also durch `write_furniture_to_location` (siehe Abschnitt 1, Laden) | Hook muss diese Anwendung durchlassen (Entwurf, Schritt 3). |
| Inhalt | Im aktuellen Ort: `cslot` über `mp_scan_node_state` (`:203-235`). In **anderen Orten**: `mp_scan_storage` meldet geänderte Slots mit `loc` (`:258-300`, Heimat per `mp_node_home`, `:241-256`), Empfang `cslot` (`:676-700`). | **Deckt jeden Ort ab**, solange die Truhe in einem Gitter liegt. |
| Welt-Snapshot | `mp_world_serialize` nimmt **alle** Orte mit `LOCATIONS[i].serializable` (`MpWorld.gml:31-36`) und alle `DYNAMIC_GRIDS` (`:59-80`), Anwenden `:340-400`. | Stadt, Östliche Straße usw. sind drin. **NPC-Häuser nur, wenn sie serialisierbar gemacht wurden** (Konstante `true`). |
| Erreichbarkeit nach dem Laden | Neue Gitter registrieren ihre Truhen neu (`MpWorld.gml:270-282`). | kein Sonderfall. |
| Zwei Spieler, zwei Orte | Zwei verschiedene Gitter, jedes mit eigenem `loc`; der Empfänger wendet auf das fremde Gitter an, ohne Renderer (`MpMutations.gml:547-549`). | kein Sonderfall. |

**Fazit:** Es ist **kein** neues Ereignis nötig. Die Gleichheit beider Seiten stellt der Mod nur dadurch her, dass **beide** denselben Mod laufen haben (Liste und Hook sind lokale Daten). Fehlt der Mod beim Partner, kann er die Truhe nicht aufheben, nur sehen und öffnen.

---

## Entwurf: kleinste sichere Lösung

**Neu:** `Mod/MpChests.gml` (ca. 90 Zeilen). **Angepasst:** `mod/manifest.json` (`requires_hooks`: `furniture.place_guard`), `Mod/MpBoot.gml` (ein Aufruf im Bildtakt, ein `mmapi_guard`), `Mod/MpMutations.gml` (ein Schalter um `grid.load_objects` im Zweig `fspawn`, Zeile ca. 620), `mod/fiddle/deulo_multiplayer_locale/eng.toml` (ein Text, optional). Nichts am Relay, nichts am Spielstand-Format.

Konstante, **an einer Stelle** (Kopf von `MpChests.gml`):

```gml
#macro MP_CHESTS_NPC_INTERIORS false   // true: auch NPC-Häuser (Schreiner innen); siehe Zweite Welle
```

1. **Truhen finden.** Alle Einträge von `NODE_PROTOTYPES` mit `interaction_chest != undefined` (`Furniture.gml:290-300`), **minus Ausschlüsse**:
   `turn_in_box`, `starter_shipping_box` (`shipping_bin`), `stable_storage_chest`, `stable_storage_chest_gold`, `dragon_chest`, `mimic_storage_chest`, `spring_festival_flower_chest`, alle Namen mit `icebox` oder `fridge`.
   Ergebnis: 64 Truhen im Spiel, davon ca. 53 freigegeben (FID-Zählung: 30er-Gruppe 19, 42er 10, 54er 34, 10er 1). *Hinweis:* Die Zahlen beruhen auf `interaction_chest.inventory_size`; Liste im Lab gegenprüfen.
2. **Daten setzen (einmal aus dem Bildtakt, kein Ereignis; `game.title_entered` entfällt):**
   - Für jede freigegebene Truhe: jede Orts-ID mit `LOCATIONS[i].serializable` (außer `LocationId.Dungeon`, den Geschichtsorten `water_seal`, `earth_seal`, `fire_seal`, `ruins_seal`, `void_seal`, `priestess_quarters`, `narrows_secret`, `beach_secret`) an `placeable_locations` anhängen, falls nicht schon enthalten.
   - Mit `MP_CHESTS_NPC_INTERIORS = true`: zusätzlich `serializable = true` für jede Orts-ID mit `outdoor == false`, die nicht Dungeon, Bauwerk oder Geschichtsort ist; und diese Orte ebenfalls anhängen.
   - Regelraster der freigegebenen Truhen auf `TileFlag.None` (`ds_grid_set_region`). Die ursprüngliche Regel wird im Hook für die alten Orte wiederhergestellt (Schritt 3).
   - Danach merkt sich das Modul die **ursprüngliche** Orteliste je Truhe (vor dem Anhängen), damit der Hook weiß, wo noch „Placeable“ gilt.
3. **Hook `furniture.place_guard`** (Ctx `{ grid, x, y, proto, stack_count, rotation }`):
   - Sofort durchlassen, wenn `proto` keine freigegebene Truhe ist.
   - Sofort durchlassen, wenn `grid.is_setup == false` (Laden: `LoadGame.gml:266,305`, `Grid.load_objects` läuft vor `is_setup = true`) **oder** der Mod gerade ein Partner-Ereignis anwendet (`global.mp_chest_apply` um `fspawn`, ein `true`/`false` an einer Stelle). Sonst würde das Laden Truhen still verwerfen (`Grid.gml:1118-1124`).
   - Fußabdruck wie die Maske berechnen (`furniture_calc_rot_to_rotation_matrix`, `furniture_mask_prep_vecdata`, Schleife wie `Furniture.gml:2017-2040`, und `furniture_size`, `:611`), für jede Zelle:
     - Ort ursprünglich in der Liste: dasselbe wie vorher, `grid.tile_flag_satisfies_node(ni, tile_rule_to_tile_flag(TileRule.PlayerDecoration))`. Sonst:
     - `node_collideable[ni]` oder `node_can_jump_over[ni]` gesetzt: **Veto**.
     - `node_flags[ni]` hat `NpcFarm`, `DigSite`, `DigSiteSpecial` oder `Unbreakable`: **Veto**.
     - Zelle in `grid_flag_edits` irgendeines Festivals dieses Orts: **Veto** (Tabelle zum Beschneiden in `MpChests.gml` beim Start einmal aus `fiddle_get("festivals")` bauen).
     - Fußabdruck plus 3 Zellen Rand schneidet `obj_roomtransition`, `obj_door`, `obj_home_door`, `obj_pq_door` im Raum: **Veto**.
   - Veto = `return false`. Nach der MOMI-Hook-Beschreibung vetoet nur ein echtes `false`; `undefined` ließe die Truhe durch (frühere Fassung dieses Plans irrte). Dass dann nichts verbraucht wird (`use_item.gml:110-125`), ist **unbelegt**.
4. **Mehrspieler:** nur der Schalter aus Schritt 3 um `fspawn`. Sonst nichts (Abschnitt 5).
5. **Zweite Welle (nur wenn gewünscht):** `MP_CHESTS_NPC_INTERIORS = true` testen und freischalten; Vorschau-Filter, der den Geist über gesperrten Zellen ausblendet (`furniture.preview_sprite`, Aufruf jedes Bild, daher billig halten; **unbelegt**, ob das den Geist wirklich als „nicht platzierbar“ erscheinen lässt); Engstellen-Probe (Abschnitt 3).

**Ponytail-Bilanz:** Eine Datei, ein Hook, eine Konstante, kein Ereignis, kein Spielstand-Block. Geändert wird nur, was das Spiel zur Laufzeit liest.

---

## Ausschlüsse und Gründe

| Ausgeschlossen | Grund |
|---|---|
| `dungeon` (Minen-Etagen) | Wird jeden Tag neu gebaut, speichert nicht (`dungeon_rooms.gml:46`); Truhe samt Inhalt ginge verloren. Ereignisse für `Dungeon` ignoriert der Mod ohnehin (`MpMutations.gml:541`). |
| Geschichtsorte (Siegel, Priesterinnen-Quartier, Geheimorte) | Szenen, Rätsel und Fortschritt hängen an Zellen; kein Nutzen, echtes Risiko. |
| NPC-Häuser (bei Standard) | Speichern nicht (Abschnitt 2); Inhalt wäre nach dem Laden weg, ohne Mod erst recht. |
| `turn_in_box` | Abgabekiste, wird von `MpProgress` anders geführt (`MpMutations.gml:39-40,572`); Nutzer soll keine zweite aufstellen. |
| `starter_shipping_box` | Verkaufskiste (`shipping_bin`, `Furniture.gml:297`), würde verkaufen, wo es nicht vorgesehen ist. |
| Stall- und Hof-Truhen | Gehören zu Ställen/Coops (`Patches.gml:1045` verschiebt sie fest); freie Aufstellung ungeklärt. |
| `dragon_chest`, `mimic_storage_chest`, `spring_festival_flower_chest` | Sonderziele aus Quests/Festen; Verhalten **unbelegt**, daher draußen halten. |
| Kühlschränke und Eisboxen | Rezept-/Frische-Logik **unbelegt**; Nutzen gering. |
| Zellen mit `NpcFarm`, `DigSite`, `DigSiteSpecial`, `Unbreakable` | Nächtliche Bepflanzung, Grabungsstellen, Nicht-Aufhebbarkeit (Abschnitt 4). |
| Zellen aus Festival-`grid_flag_edits` | Festival setzt/entfernt Kollision selbst (Abschnitt 4). |
| 3 Zellen um jede Tür/Wechselstelle | NPC-Wege und Karten-Weg unsicher (Abschnitt 3). |
| Alle Orte, die das Spiel nicht speichert | Truhe wäre sonst weg. |

---

## Tests (später im Lab, vorher nichts anfassen)

1. Eine Truhe in der Stadt auf freier Wiese: platzieren, Inhalt rein, schlafen, laden: Truhe und Inhalt da.
2. Truhe auf Baum, Fels, Wand, Zaun, Haus, Wasser, in der Türzone: Platzierung scheitert, Truhe bleibt im Rucksack.
3. Truhe auf der Östlichen Straße vor dem Schreiner: geht; NPC-Schreiner läuft zu seinem Ziel (Weg planen, nichts hängt).
4. Truhe in Farm/Haus: Verhalten **wie vorher** (Placeable-Regel). Aufheben geht.
5. Mit Partner: Truhe in der Stadt platzieren, Partner im Hof: sie erscheint (`fspawn`, `loc`); Inhalt ändern, Partner im Hof sieht `cslot`; Partner später beitreten: Welt-Snapshot enthält sie.
6. Mod entfernen, Spielstand laden: Truhe steht, ist öffenbar; **aufheben**: soll scheitern (bekannt).
7. Festivaltag in der Stadt: Truhe an einer Festivalfläche wurde gar nicht erst platziert (Veto), Truhe daneben bleibt.
8. Konstante `true` (Zweite Welle): Schreiner innen, speichern, laden, Partner beitreten.

---

## Aufwand und Risiken

**Aufwand:** Erste Welle ca. 5–7 Stunden (Code 2 h, Lab 3–5 h). Zweite Welle ca. 4–6 Stunden (NPC-Häuser, Vorschau, Messen der Spielstandgröße).

| # | Risiko | Wirkung | Gegenmittel |
|---|---|---|---|
| 1 | Der Hook hat keinen Schalter für „Laden“; `grid.is_setup` ist die einzige Unterscheidung. Läuft ein Pfad außerhalb von `load_objects` mit `is_setup = false` auf einem Ort, den ich nicht kenne, wird dort falsch durchgelassen. | geringer, nur zu großzügig | Lab 1 und 4 (Laden). |
| 2 | Die Cursor-Vorschau zeigt „gültig“ auf Zellen, die die Sperre danach ablehnt (kein Hook auf `is_valid`, `Furniture.gml:1741`). | verwirrend, nicht gefährlich | Optional Meldung bei Veto; Zweite Welle: Vorschau-Filter. |
| 3 | NPC-Weg zu einem Zielpunkt, den eine Truhe zufällig deckt. | NPC überspringt das Ziel oder wird versetzt (`PathfindingSubTree.gml:14-60`) | Türzone; Engstellen-Probe als Notnagel; unbelegt, welche Zielpunkte frei im Raum liegen. |
| 4 | Truhe auf einer Zelle, an der nachts ein Baum oder Fels nachwachsen würde (`spawn_priority_object` warnt nur, `PriorityObjects.gml:89-130`). | Pflanze fehlt, Warnung im Log | hinnehmen. |
| 5 | Mod wird entfernt: Truhen in neuen Orten bleiben, sind nicht aufhebbar (`Pick.gml:20/431`). | Ärger, kein Verlust | Hinweis im `MODLOG.md` und in der Anleitung. |
| 6 | Beim Partner fehlt der Mod: wie 5, nur auf seiner Seite. | gleich | beide Seiten gleiche Version (ohnehin Pflicht). |
| 7 | `serializable = true` für NPC-Häuser (nur Konstante `true`): Spielstand wächst, **Inhalt weg ohne Mod**. | Datenverlust bei Entfernen | nur nach Messen und ausdrücklicher Freigabe, Standard `false`. |
| 8 | Das Datenpatchen läuft, bevor `NODE_PROTOTYPES` steht (`GridPrototypes.gml:2`). | Hook wirkungslos, Truhe wie früher | Patch wiederholbar und in `game.room_changed` ein zweites Mal; Lab prüfen, ob `game.title_entered` reicht. |
| 9 | Kochen aus Truhen aller Orte (`Recipe.gml:282-295`) wird mächtiger. | Balance, nicht Fehler | nur beobachten. |

---

## Unbelegt (vor dem Bauen im Lab klären)

- Ob `furniture.place_guard` für **jede** Truhen-Platzierung greift, auch wenn auf einem Tisch (`stack_count > 0`); Truhen sind nicht `can_be_child`-geeignet, daher unwahrscheinlich.
- Ob das Kartenwegnetz Türzellen als besetzt wertet (Abschnitt 3).
- Brücken über Wasser (Zellen als Boden?).
- Größe eines Spielstands mit ca. 55 zusätzlichen Gitterdateien.
- Wie MOMI Arrays in Fiddle-Dateien von Mods zusammenführt (nur wichtig, falls das Laufzeit-Patchen nicht reicht).
- Ob das Öffnen einer Truhe außerhalb ihrer Liste ohne Mod geprüft wird.
- Kühlschränke, Drachen- und Mimic-Truhe: Sonderlogik.

---

## Was nicht geht, und warum

- **Truhen in der Mine (täglich neu gebaute Etagen):** wird jede Nacht neu erzeugt, Inhalt wäre weg.
- **Truhe im Schreiner-Haus ohne Folgen:** NPC-Häuser werden nicht gespeichert (Abschnitt 2). Geht nur mit der Konstante und dem Preis „ohne Mod verloren“.
- **Eine Vorschau, die sofort rot zeigt, ohne neuen Hook:** der Spielcode hat dafür keinen Haken; nur der Sprite-Filter ist offen (Zweite Welle, unbelegt).
- **Truhen, die auf Kollisionsflächen stehen:** per Wunsch ausgeschlossen, hier zusätzlich per Sperre erzwungen, weil das Spiel es dort nicht selbst tut.

---

## Textvorschlag (Englisch wie im Spiel)

Optional, nur wenn eine Kurzmeldung beim Veto gewünscht ist (`create_notification`, wie `Mod/MpDay.gml:225`):

- `chest_blocked = "Can't put a chest here."`

---

## Stand der Umsetzung (06.12.2026, Zweig feat/chests-anywhere, nur offline gebaut)

Gebaut nach dem Entwurf, mit diesen Abweichungen (der Code gilt):
- **Regelraster dauerhaft `None`** (wie im Entwurf; eine kurze Fassung mit „folgt dem Raum“ wurde in der Prüfung verworfen): das Raster gibt es einmal je Truhe, das Spiel wendet es aber auf das Gitter an, in das
  geschrieben wird, nicht auf den Raum des Spielers. Beim Laden, im Welt-Abbild und bei Truhen des Partners hätte die Regel „Placeable“ die Truhen der neuen Orte verworfen (und beim nächsten Speichern vernichtet), solange man auf
  der Farm steht. In den alten Orten prüft der Wächter die alte Regel selbst (`tile_flag_satisfies_node`, gleicher Aufruf wie das Spiel); die Vorschau dort ist dadurch wie in den neuen Orten immer grün, beim Klick Veto mit Toast.
- **Kein Festival-Abgleich** (Entwurfspunkt `grid_flag_edits`): löst das Problem nur teilweise; siehe Risiko im MODLOG.
- **Keine Vorschau-Sperre:** der Geist bleibt in den neuen Orten über Hindernissen grün; beim Klick vetoet der Wächter und zeigt den Toast `chest_blocked` (höchstens einmal je 1,5 s, `current_time`, damit er auch im Solo greift).
- **Fußabdruck** ist das Rechteck `x..x+w-1`, `y..y+h-1` mit `furniture_size`; Türzone ist Rechteck plus `MP_CHESTS_DOOR_MARGIN` (3) Zellen gegen `obj_roomtransition`, `obj_door`,
  `obj_home_door`, `obj_pq_door`, `obj_tower_ladder_up`, `obj_tower_ladder_down`. `node_can_jump_over` wird nicht geprüft.
- **Ausgeschlossen:** Truhen mit `stable_storage`, `dragon_chest`, `mimic`, `festival`, `icebox`, `fridge` im Namen; Orte `dungeon`, die Siegel, `priestess_quarters`, `narrows_secret`, `beach_secret`.
- **NPC-Häuser:** `MP_CHESTS_NPC_INTERIORS` steht auf `true` (07.12.2026 anders gelöst als oben entworfen): die Orte werden nicht speicherbar gemacht, sondern der Mod sichert ihre Truhen im Sidecar (MODLOG „Truhen in Dorfhäusern“, Tests CA13 bis CA22).
- **Zimmermann = Haydens Farm** (`haydens_farm`, Außenort, gespeichert, `reset_every_night`), nicht sein Haus. Das Haus (`haydens_house`) braucht die Konstante.
- Der Mod setzt `global.mp_chests_apply` um `grid.load_objects` im Zweig `fspawn` (auch beim Fehler zurück auf `false`).
