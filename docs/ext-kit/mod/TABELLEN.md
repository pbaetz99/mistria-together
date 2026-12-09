# Tabellenformat des Erweiterungs-Baukastens, Format 1 (Mod-Seite)

Stand 09.12.2026, Zweig `feat/ext-kit`. Der Mod (`mod/gml/MpExt*.gml`) kennt keine Kennung, keinen Ortsnamen, keinen Punkt, keine Quest, keinen Fakt und keinen Gegenstand mehr. Alles steht in diesen Dateien unter `mod-ext/fiddle/mt_ext/` (Paketordner `MistriaTogetherExt`). Das Beispielpaket (Scheibe 1) liegt dort als Referenz, jede Datei hat einen Kopfkommentar mit denselben Angaben.

Regeln für alle Tabellen:

- Nur Inline-Arrays (`a = [1, 2]`, `plan = [{ ... }, { ... }]`). Ein `[[tabelle]]`-Array liefert das Spiel verdoppelt aus (fiddle liest eine Mod-Datei zweimal; im Labor 9 gemessen: Inline-Arrays kommen einfach an, `[[x]]` doppelt). Das Prüfwerkzeug soll `[[` in Baukasten-Tabellen und Questdateien ablehnen.
- Eine Tabelle je Eintrag (`[name]`), Schlüssel in Kleinbuchstaben und Unterstrich. Ein unbekannter Schlüssel wird ignoriert, eine unbekannte Bedingung ist falsch (einmal im Log).
- Punkte sind Trellis-Punkte der Karte (Tiled-Objekte im Punkt-Layer). `ort` ist ein Ortsname des Spiels (`town`) oder ein eigener (`zz_mt_dorf`); ohne `ort` gilt `home` aus `paket.toml`.
- Texte sind Platzhalter, bis die Autorin sie ersetzt (Englisch, sie laufen durch `local_wrap`).

## paket.toml (Pflicht, Marker und Kopf)

```
format = 1                 # Format dieses Mods; ein anderer Wert: Paket "unbrauchbar", bleibt aus, Hinweis einmal
name = "slice1"            # a-z0-9_, 1 bis 32 Zeichen, nicht "none"; steht in der Erweiterungs-Kennung
home = "zz_mt_dorf"        # Standardort der Tabellen
praefix = "mt_s1_"         # Vorsatz der Fakten und Gespraechsnamen (Namen <praefix><figur>_talk_h0 usw.)
probe = [1]                # genau ein Eintrag, Schutz gegen Array-Verdopplung (s. oben)
kennung = "a1b2c3d4e5f6"   # optional, schreibt der Baukasten: Prüfsumme des ganzen Pakets (Bilder, Karten, Texte); hängt an der Erweiterungs-Kennung
```

Erweiterungs-Kennung: `<name>:<LocationId.Anzahl>.<ItemId.Anzahl>.<ObjectId.Anzahl>.<Store.Anzahl>.<hash>`, Beispiel `slice1:90.2739.1817.19.2388191415`. Steht `kennung` in `paket.toml`, hängt `.<kennung>` hinten dran: so gelten auch geänderte Bilder, Karten und Texte als andere Erweiterung (ohne das Feld, wie in Scheibe 1, ändert sich nichts). Der Hash umfasst alle Tabellen (`paket, tueren, figuren, laeden, welt, musik, story`) und die in `story.toml` genannten Questdateien, kanonisch (Reihenfolge der Schlüssel egal). Andere Tabelle = andere Kennung; ein Partner ohne Paket meldet `none:...`, ein unbrauchbares Paket meldet `bad:...`.

## Bedingungssprache (`wenn`, `offen`, `sichtbar`, `ausloeser`)

Eine Tabelle von Prüfungen, alle müssen stimmen (fehlt die Tabelle: wahr).

| Schlüssel | Bedeutung |
|---|---|
| `quest_fertig = "q"` | Quest erledigt |
| `quest_aktiv = "q"` | Quest läuft |
| `quest_neu = "q"` | weder aktiv noch erledigt |
| `stufe = "q:n"` | Quest aktiv und in Stufe n (ab 0) |
| `stufe_ok = "q"` | aktiv und die Stufe ist erfüllt (Kisten voll, Bedingungen erfüllt) |
| `ein_quest_neu = ["a", "b"]` | mindestens eine der Quests ist neu |
| `fakt = "f"` / `kein_fakt = "f"` | Weltfakt gesetzt / nicht gesetzt |
| `ort = "loc"` | Spielfigur ist in diesem Ort |
| `von_stunde = n` / `bis_stunde = n` | Spielstunde ab n (einschl.) / bis n (ausschl.) |
| `herzen = "fid:punkte"` | die Figur hat bei einem der Spieler mindestens so viele Herzpunkte |
| `brett_fehlt = true` | das Aushangbrett des Dorfes steht nicht da (siehe story.toml `brett`) |

## tueren.toml (Türen, Tore)

```
[tor]
	ort = "town"                              # wo sie hängt
	punkt = "north_west_routine_entrance"     # Trellis-Punkt dieses Ortes (auch Punkt einer Spielkarte)
	dx = 0                                    # Versatz in Pixeln (Standard 0)
	dy = -40
	ziel = "zz_mt_dorf"                       # Zielort
	richtung = "right"                        # wie sie am Ziel blickt: up down left right
	ankunft = "rechts"                        # wo sie bei der Rueckkehr steht: rechts links oben unten
	breite = 2                                # Durchgang in 16-px-Schritten
	hoehe = 2
	sichtbar = { ... }                        # Bedingung, Standard immer
	offen = { fakt = "mt_s1_gate_open" }      # Bedingung, Standard immer
	bild_zu = "spr_prop_lumber_plank_horizontal_medium_spring"   # mit Bild: ein Tor zum Benutzen; ohne: nur ein Durchgang (Rahmen steckt in der Karte)
	bild_offen = "spr_decor_moon_gate_v1_spring"
	text_zu = "Placeholder: The road is closed. Planks block the gate."
	beschriftung = "Gate (placeholder)"
```

Eine Tür gibt es nur bei eingeschalteter Erweiterung und, mit Partner, nur wenn beide dieselbe Kennung haben. Der Zielort braucht eine Rückkehr: eine zweite Tür oder einen Übergang in der Karte (Tiled: `player_direction` setzen, sonst landet die Spielfigur 8 px unter dem Übergang in einer Wand; siehe Commit e5e8ddd).

## figuren.toml (Dorfbewohner)

```
text_herzen = "Placeholder: {name} {hp}/{max} (+{pts})"     # Meldung nach einem Gespraech (nur bei Herzen)
ids = ["bau", "kraemer", "aelteste", "bauleiterin"]          # die Figuren in dieser Reihenfolge
walk_min = 30                                                # Spielminuten, die ein Weg dauert
# optionale Zahlen mit Standard: stufe2 (20) stufe4 (40) max_punkte (100) punkte_gespraech (10)
#   punkte_geliebt (30) punkte_gemocht (20) punkte_neutral (10) punkte_ungeliebt (0)
#   ersatz (Spiel-Sprite, solange eine Figur keine eigenen hat)

[kraemer]
name = "Grocer"
sprite = "mt_kraemer"        # Sprite-Satz: mod/animations/NPCs/<Ordner>/spr_npc_<sprite>_* plus Portrait spr_portrait_<sprite>_neutral
ort = "zz_mt_dorf"           # optional, Standard home
plan = [{ ab = 6, punkt = "figur_kraemer_haus", innen = true }, { ab = 9, punkt = "figur_kraemer_stand" }, { ab = 20, punkt = "figur_kraemer_haus", innen = true, weg = ["weg_kraemer_1"] }]
geliebt = ["tulip"]          # Geschenke: Item-Ids
gemocht = ["daffodil"]
ungeliebt = ["ore_stone"]
herzen = false               # optional: keine Herzen und keine Geschenke (reiner Redner)
standard = "mt_s1_foreman_closed"   # Gespraech, wenn keine Regel und keine Herzstufe greift
regeln = [{ wenn = { stufe_ok = "mt_s1_herbs" }, gespraech = "mt_s1_herbs_turn_in", danach = { weiter = "mt_s1_herbs" } }]
```

- Plan: nach Stunde `ab` sortiert, `punkt` Punkt des Ortes, `innen = true` Haus (Figur unsichtbar), `weg` Zwischenpunkte auf dem Weg in diesen Eintrag, je Zeile optional `ort`. Zwischen zwei Orten verschwindet die Figur an der Tür.
- Gespräche (T2): `<praefix><fid>_talk_h0|h2|h4` je Herzstufe, `<praefix>gift_<art>` bei Geschenken.
- `regeln`: die erste, deren `wenn` zutrifft, ersetzt das Herzgespräch. `danach` (nach dem Gespräch beim Sprecher): `starte = [Quests]`, `weiter = Quest` (nächste Stufe, wenn sie erfüllt ist), `fakt = [Fakten]`.

## laeden.toml (Läden)

```
standard = "zz_mt_kraemer"        # Laden, den ein Stand oeffnet, dem nichts anderes gesagt wurde

[zz_mt_kraemer]                   # Name wie der Laden in stores.toml
	punkt = "laden_kraemer"       # Punkt des Standes
	ort = "zz_mt_dorf"            # optional
	von = 8                       # geoeffnet von (volle Stunde)
	bis = 18                      # bis einschliesslich (18 = bis 18:59)
	abwesend = "mt_s1_away_kraemer"   # Weltfakt: Haendler ist weg, Laden zu
```

Warenangebot im Spielformat in `stores.toml` (unveraendert Sache des Pakets).

## welt.toml (Fundstellen, Erz, Monster, Vögel)

```
[kraut]  art = "sammeln"  punkte = "kraut_"   anzahl = 6  objekt = "zz_mt_kraut"    # Sammelpflanze, taeglich geschrieben, wo die Zelle frei ist
[erz]    art = "objekt"   punkte = "erz_"     anzahl = 2  objekt = "zz_mt_erz"      # beliebiges Objekt (Erz)
[sapling] art = "monster" punkte = "monster_" anzahl = 2  monster = "zz_mt_sapling" # je Spieler einmal pro Tag und Punkt
[voegel] art = "vogel"    punkte = "vogel_"   anzahl = 2                           # Sitzplaetze fuer Voegel
```

`ort` optional (Standard home). Punkte heißen `<punkte>1` bis `<punkte>N`. Sammeln und Objekt schreibt der Host oder der Alleinspieler zum Tageswechsel, die Joinerin bekommt sie mit der Weltkopie.

## musik.toml (Musik nach Bedingung)

```
[stimmung]
	wenn = { fakt = "mt_s1_mood" }
	spur = "Music/Location Tracks/Bathhouse"
	ort = "zz_mt_dorf"            # optional
```

Die erste Regel (nach Schlüsselname), deren Bedingung stimmt, setzt die Spur. GRENZE: Das Spiel wertet den Filter `audio.music_selector` nur im Dungeon-Zweig aus (SceneAudioPlayer.gml:126-133, Befund Labor 7). Für Ortsmusik draußen gilt `music = "..."` in `momi/locations/<ort>.toml`; die Tabelle ist trotzdem gelesen und im Labor als Funktion geprüft.

## story.toml (Quests, Briefe, Szenen, Brett, Kisten, Ziele)

```
quests_dateien = ["mt_s1/quests", "mt_s1/dorf"]     # fiddle-Tabellen im Questformat des Spiels

[szenen.mt_s1_repair]            # Szene mt_s1_repair.mist + Gespraech mt_s1_repair
	wie = "repair_the_bridge_pt_2"                      # Spielszene als Vorlage
	ende = "zz_mt_dorf/szene_repair_end"                # optional: Punkt, an dem sie danach steht
	ebenen_neu = true                                   # optional: die Szene aendert Kartenebenen
	sprecher = "kraemer"                                # optional: Figur, deren Name und Portrait die Gespraeche zeigen
	ausloeser = { quest_fertig = "mt_s1_road", kein_fakt = "mt_s1_road_fixed" }   # optional: wann beide Spiele die Szene anfordern

[briefe.mt_s1_letter2]
	von = "adeline"  betreff = "..."  text = "..."
	startet = "mt_s1_hello"                             # optional: Quest, die der Brief startet
	gegenstaende = [{ item = "zz_mt_brot", anzahl = 2 }]
	bedingung = { completed_quest = { quest = "mt_s1_road", days_after = 1 } }   # Anforderungs-Syntax des Spiels, mt_ext_on kommt dazu

[brett]
	quests = ["mt_s1_herbs", "mt_s1_parcel"]            # Aushang des Spiels
	wenn = { quest_fertig = "mt_s1_road" }              # nur quest_fertig und fakt
	ort = "zz_mt_dorf"  punkt = "brett"                 # optional: eigenes Brett (obj_noticeboard) an diesem Punkt

[kisten.strasse]                                        # Spendenkiste, die eine Queststufe schreibt: Meldung bei jeder Aenderung
	ort = "zz_mt_dorf"  punkt = "mt_road_box"
	titel = "Placeholder: Road repair"
	bedarf = { ore_stone = 20, basic_wood = 20 }
	anzeige = { ore_stone = "stone", basic_wood = "wood" }

[ziele.hello]
	art = "begruessen"        # Quest endet, wenn jede Figur der Liste von einem der Spieler angesprochen wurde
	quest = "mt_s1_hello"  figuren = ["bau", "kraemer", "aelteste"]
	fakt = "mt_s1_hello_"  fertig_fakt = "mt_s1_hello_done"  text = "Greeted {n} of {max}"

[ziele.zusammen]
	art = "platten"           # zwei Platten (Punkte <punkte>1, <punkte>2), gemeinsam betreten; allein genuegt eine
	quest = "mt_s1_together"  ort = "zz_mt_dorf"  punkte = "platte_"  radius = 22  halten = 4
	bild_an = "spr_prop_empty_plate_wildberry_pie"  bild_aus = "spr_prop_empty_plate_green"
	fertig_fakt = "mt_s1_done"  text_platten = "Plates pressed: {n} of {max}"  text_fertig = "..."
```

Belohnungen: Gold gemeinsam, Gegenstände und Rezepte je Spieler einmal, Ansehen gemeinsam (wirkt erst zum Tageswechsel). Quests und Szenen werden immer registriert (ein Spielstand kennt sie), die Laufzeitteile nur bei eingeschalteter Erweiterung.

Questdatei (`quests_dateien`) im Spielformat; nur Inline-Arrays: `stages = [{ objective_description = "...", queries = [{ manual = true }] }, ...]`, `rewards = [{ gold = 80 }, { item = "...", count = 1 }, { quest = "..." }]`.

## Schalter und Wirkung

`Erweiterung (Test)` aus: keine Tür, keine Figur, kein Stand, keine Monster, keine Vogelplätze, keine Platten, kein Brett-Objekt, keine Szenenanforderung (im Labor gemessen). Quests, Szenen und Briefe bleiben registriert, ihre Bedingungen enthalten `mt_ext_on`.
