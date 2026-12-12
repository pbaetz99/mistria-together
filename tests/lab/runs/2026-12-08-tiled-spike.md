# Spike: neues begehbares Gebiet aus einer Tiled-Karte (2026-12-08, Labor 3)

Frage: Kann der Co-op-Mod ein neues begehbares Gebiet aus einer Tiled-Karte einbringen, und in welchem Format muss sie gezeichnet sein?

Stand: Branch spike/tiled-room, Mod 5.2.0-beta4.7 + neue Datei `mod/gml/MpArea.gml` + eine Zeile in `MpBoot.gml`. Screenshots in `tests/lab/runs/2026-12-08-tiled-spike/`.

## Ergebnis je Schritt

| Schritt | Ergebnis | Beleg |
|---|---|---|
| 1 Tiled-JSON + Mini-Tileset | GEHT | `tests/lab/tiled-spike/testmap.json`, `tileset.png` (`tools/tiled_spike.py gen`) |
| 2 Betreten, Figur steht drin, Kamera stimmt | GEHT | step2-area-entered.png, Status active, Raum 288x288, Figur 144,240 |
| 3 Kollision aus der Collision-Ebene | GEHT | step3-pond-blocks.png, Teich blockt, cell_blocked per Status gelesen |
| 4 Hin und zurück, kein Absturz; Laden | GEHT (Rückweg per Tür/Leave/Laden sauber) | step4-back-home.png, step4-vanilla-shell-after.png, step4-after-load.png |
| 5 Zwei Spiele, Partner sichtbar | GEHT | step5-two-players.png; a ari 242,240 / Geist bei b 242,240 (gleiche Shell-Location 19); Figurensync unverändert |

## Gemessene Fakten

- Karte: 18x18 Kacheln zu 16 px = 288x288 px, Ebenen Ground und Collision, Tiled JSON v1.10.
- Spielraster: 8-px-Zellen; sichtbarer Boden 16 px (2x2 Zellen), Meta-Ebenen 8 px.
- Tileset-Format: PNG, 7 Kacheln zu 16 px. Im Spiel nur als zlib+base64 von RGBA über `animation_decompress(b64, w, h)` ladbar (rohes deflate: "corrupt deflate stream").
- Gezeichnet wird von einem Mod-Objekt per `draw_sprite_part`.
- Kollision: pro Zelle GRID `node_collideable`, `node_can_jump_over`, `node_is_room_editor_collision` über `node_index_for_cell`.

## Weg A (Laufzeit, was gebaut wurde)

Eine vorhandene Innenraum-Location (Shell, ClinicB1, id 19) wird betreten, alle Ebenen und Möbel ausgeblendet, das Raster mit der Collision-Ebene überschrieben, die Karte vom Mod-Objekt gezeichnet. Beim Verlassen oder Laden wird das Raster aus der Sicherung zurückgeschrieben.

## Harte Grenzen von Weg A

1. Kein `sprite_add`, `tileset_add`, `room_add`: keine echte Tilemap mit eigenen Kacheln, nur eigene Zeichnung (Kosten: Tiefe/Sortierung selbst lösen).
2. Raumgröße und Raumklasse stammen vom Shell-Raum. Innen = Kamera klemmt nicht auf den Raum (`clamping = outdoor`), Außen klemmt auf die Raumgröße.
3. Eigener Ortsname, Kartenmarke, Türpaar und Wegegraph brauchen `locations.toml` (Weg B).
4. NPC-Zeitpläne, Türen, Objekte der Shell bleiben, nur ausgeblendet.

## Weg B (nicht gebaut, aus Recherche und Strings, ungetestet)

MOMI liest `<mod>/momi/locations/*.toml` und führt sie in `locations.toml` ein, kopiert `<mod>/tiled/` nach `assets/tiled`, patcht `destination_id` in .tmx. Nötig: `rm_<name>.tmx` plus `rm_<name>.meta.toml` (id, asset_kind="MistriaRoom"), Türpaar mit `obj_roomtransition` und `destination_id`, Bilder über ImageInstaller. Ein neuer Ort verschiebt das `LocationId`-Enum: beide Spieler brauchen dieselbe `locations.toml`.

## Empfehlung

Weg A reicht für Spike und verdeckte Shell-Räume. Für das echte Gebiet (eigener Ort, Tür, Außenkamera) Weg B als MOMI-Modordner; die PNG kann über MOMI-Bilder oder die `animation_decompress`-Route kommen.

## Fallstricke und Regeln

- Der erste Betretensversuch direkt nach frischem Start baute nicht (Hook-Basislinie von `game.room_changed` ist beim ersten Poll still); zweiter Versuch geht. Unbehoben, Verfeinern später.
- Regel: Funktionen für den Debug-Agenten nur über `mmapi_debug_register_fn`.
- Regel: Mod-Objekte immer über `object("name")`, nie als nacktes Makro.
- Regel: `animation_compress` auf normalen Sprites schlägt fehl ("no asset_data for animation"), nicht nötig.
- Menü "Laden" und "Fortsetzen" landen immer zu Hause (loc 66).

## Nicht verifiziert

NPC-Pfade im Gebiet, asymmetrischer Fall (ein Spieler im Gebiet, der andere zu Hause), Weg B praktisch, Dauerlauf.
