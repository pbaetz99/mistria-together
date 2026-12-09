# Tiled Weg B: eigener Ort per MOMI (08.12.2026)

Zweig `spike/tiled-wayb` (auf `spike/tiled-room`), Labor 3. Spielstand-Kopie und Mod-Ordner danach auf den Stand vor dem Versuch zurückgesetzt (diff leer). Fotos: `docs/tiled-spike/wayb-*.png`.

Ergebnis: **Weg B geht.** Ein eigener Ort `mt_testgebiet` (40x30 Kacheln, draußen) aus einer Tiled-Karte läuft im Spiel, mit Tür, Kollision, Kamera, Speichern, Tageswechsel und Mehrspieler.

## Schritte

| # | Schritt | Urteil | Beleg |
|---|---|---|---|
| 1 | Dateien und Felder gefunden | GEHT | Formate unten; MOMI-Log „locations.toml: added 1 new location(s)“ |
| 2 | Umwandler `tools/tiled_to_mistria.py` | GEHT | `.tmj` -> Mod-Ordner, 1 Befehl |
| 3 | Testgebiet per MOMI, Spiel startet | GEHT | Raum 640x480 (= 40x30 x 16 px), Spieler bei (56,232); `wayb-3-area-start.png` |
| 4 | Tür hin und zurück, Kamera, Kollision | GEHT mit Grenze | Teich sperrt (px stoppt bei 188, Teichrand 192), Rand sperrt (620/461 vs 624/464), Kamera an der Ecke begrenzt; Rückweg landet am `safe_position` des Hofs, nicht an einer Tür (Grenze 4). Fotos `wayb-4-*.png` |
| 5 | Ortsname, Karte (M) | GEHT mit Grenze | Banner „Test Area“ beim Betreten; M öffnet den Hof-Reiter, kein eigener Eintrag (`wayb-5-*.png`) |
| 6 | Speichern/Laden, Tageswechsel | GEHT | Save enthält `mt_testgebiet` (Raster 80x60); Laden ohne Fehler; Ohnmacht und neuer Tag im Gebiet, Autosave 6:00 enthält es, Wiedereintritt ok (`wayb-6-*.png`). Laden setzt die Figur immer ins Haus |
| 7 | Zwei Spiele, gleicher Einbau | GEHT | Beide in `mt_testgebiet`; jedes sieht die andere Figur und den Namen im HUD (`wayb-7-a-sees-partner.png`, `wayb-7-b-sees-partner.png`). Weltkopie (Host -> Joiner) enthält `mt_testgebiet` unter den 27 Orten (Namensschlüssel), `LocationId.LEN` = 89 auf beiden, Errors=0 |
| 8 | Nur ein Spieler hat das Gebiet | NICHT VERSUCHT live, aus dem Code bewertet | siehe unten |

## Schritt 8: Verschiebung der Orts-Nummern

- `mt_testgebiet` wird alphabetisch eingefügt: Nummer 59, `LocationId.LEN` 88 -> 89. Jede Nummer ab 59 rutscht um 1 (`player_home` jetzt 67).
- Speicherstände und die Weltkopie führen Orte nach **Namen**: unkritisch.
- Mehrspieler-Nachrichten führen Orte als **Zahl**: `MpManager.gml` sendet `location_id` und vergleicht `state.location_id == CURRENT_LOCATION_ID` (Zeile 369, 579), `MpMutations.gml` schreibt `ev.loc = CURRENT_LOCATION_ID` (Zeile 477). Hat nur ein Spieler den Einbau, zeigen gleiche Zahlen auf verschiedene Orte (Hof/Dorf/... ab 59 um eins versetzt): falscher „gleicher Ort“-Test, Ereignisse am falschen Ort.
- Folge: beide müssen **dieselbe** Orts-Liste haben (gleicher Mod-Satz). Nicht live gemessen; ein Test bräuchte eine zweite Spielkopie ohne das Gebiet. Kein Fix gebaut. Mögliche Lösung später: Orte in Nachrichten per Name oder Prüfsumme der Orts-Liste beim Beitreten.

## Dateiformate (alles gemessen, MOMI 0.18)

- `manifest.json` braucht `author`, sonst „Skipping … The manifest must contain an author“.
- `momi/locations/<name>.toml`: wird in `assets/fiddle/locations.toml` eingemischt. Felder: `name`, `outdoor`, `serializable`, `map_location`, `forageables`, `bugs`, `reset_every_night`, `safe_position` (Pixel).
- `tiled/rooms/<Unterordner>/rm_<name>.tmx` plus `rm_<name>.meta.toml` mit `[meta_properties] id = "<15 hex>"`, `asset_kind = "MistriaRoom"`, `[asset_properties]` leer. Unterordner `MtArea`, damit die relativen Pfade (`../../__gm_import.tsx`, `../../tile_sets/...`, `../../templates/obj_roomtransition.tx`) wie bei Spielräumen stimmen. Flacher Pfad nicht getestet.
- Raster 8 px (Breite/Höhe verdoppelt); 16-px-Ebenen belegen nur gerade Zellen. `Tiles_Collision`: frei 1504, gesperrt 1507.
- Tileset-Kopf aus `rm_narrows` (firstgids 1, 1504, 1511, 1516, 1660, 1714, 1721, 1769, 2793, 6889, 28729, 28735, 28903, 28923, 28971).
- Pflicht-Ebenen: Objektebenen `Level_0_FloorSprites`, `Level_0_Assets`, `Instances`, `Meta`, `TrellisPoints`, Kachelebene `Level_0_Shadows`, dazu `Level_0_Floor_A`, `Level_0_Floor_D_details`, `Level_1_Treetop`, `PriorityObjects`, `Tiles_Collision` und die versteckten `FootstepTiles`, `Tiles_Forces`, `Tiles_Rules`, `Pathfinding`.
- Tür: `obj_roomtransition` in `Meta`; Tile-Objekt-`y` ist unten verankert (Umwandler schreibt `y + Höhe`); `player_direction` = Gehrichtung durch die Tür (linke Wand: 180).
- Kachelbild: im Versuch nur das Außen-Tileset des Spiels (Palette: Gras 2859, Sand 2857, Fels 2999, Wasser 2869). Eigenes PNG nicht getestet.

## Harte Grenzen und Regeln

1. Nie einen Ort ohne `map_location` anlegen (Standard `<..>` stürzt `MapMenu.gml:64` ab; Bericht `crash/crash2-...json`). Regel: immer einen bestehenden Reiter setzen (`farm`).
2. Ohne `Level_0_FloorSprites`/`Level_0_Shadows` stürzt `obj_tile_cursor.gml:14` ab (`get_floor_depth` undefined; Bericht `crash/crash1-...json`).
3. Tür mit falschem `player_direction` setzt die Figur ausserhalb des Raums („We are in the void“), das Spiel wechselt zurück zum Hof.
4. Eine Rücktür in einen **vorhandenen** Ort hat dort keine Gegentür: Ankunft am `safe_position`. Im Versuch wird die Tür im Hof per GML (`MpWayB.gml`, `obj_roomtransition` bei `game.room_changed`) angelegt. Eine echte Tür bräuchte eine Änderung an dessen tmx.
5. Laden setzt die Figur immer ins Haus (`save_position` des Gebiets wird nicht benutzt).
6. Orts-Nummern verschieben sich (Schritt 8).
7. Nicht angefasst: eigenes PNG, Jahreszeiten, Karten-Reiter und Markierung, Musik, Beleuchtung.

## Auffälligkeiten

- Beim Joiner (b) stehen 1253 Zeilen `failed to make <objekt> @ ...` (`Grid.gml:1150`) rund um das Anwenden der Weltkopie im Hof, beim Host keine. Gleiche Klasse wie in `2026-12-06-spiel-hof.md` (belegte Fläche beim Joiner). Nicht auf das Gebiet zurückgeführt, nicht untersucht.
- „own crash report saved“ beim Relay-Start stammt von den absichtlichen Abstürzen dieses Versuchs (Berichte alt).

## Umgang mit dem Labor

Gesichert vor dem Versuch: `assets.zip.pre-wayb` (6e4e437afdfc), `mistria-mods.pre-wayb`, `a|b/data.pre-wayb`. Danach zurückgespielt, diff leer. Der Stand mit Gebiet liegt in `home/mistria-mods.after-wayb` und `a|b/data.after-wayb`.

## Zu später (REFINE LATER)

Eigenes PNG per Tileset-Asset; flacher tmx-Pfad; echte Gegentür im Hof; Karten-Reiter/Markierung; Orte per Name in Nachrichten; Banner unter der Debug-Leiste.
