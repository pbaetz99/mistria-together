# Figuren-Format (eigenes Aussehen und Porträt für Dorfbewohner)

Stand 08.12.2026. Diese Anleitung ist für die Person, die die Figuren zeichnet.

Kennzeichen:
- **[Labor]**: im Testspiel gezeigt, mit zwei Spielen (Host und Beitretende). Zweig `spike/ext-sprite`, Bericht `tests/lab/runs/2026-12-08-ext-sprite.md`.
- **[Spiel]**: in den Dateien des Spiels nachgesehen.
- **[Annahme]**: von uns festgelegt, noch nicht im Spiel ausprobiert.

## 1. Das Wichtigste in drei Sätzen

1. Jede Figur braucht **7 Bilddateien** (je mit einer Meta-Datei daneben): Stehen und Gehen in drei Richtungen, dazu ein Porträt. **[Labor]**
2. In jeder Meta-Datei **muss** die Zeile `atlas = ...` stehen. Ohne sie überspringt der Installer die Bilddatei still, und das Spiel meldet später „not found in archive“. **[Labor]**
3. Die Zeichnungen sind Pixelgrafik ohne Verlauf: jedes Pixel ist entweder ganz durchsichtig oder ganz deckend. **[Spiel]**

## 2. Dateien einer Figur

Ordner im Mod: `mod/animations/NPCs/<Figurenname>/`. Alle Dateien eines Namens liegen **im selben Ordner**, die Meta-Datei direkt neben dem PNG.

Namensschema (Beispiel Figur `mt_wanderer`; der Name hat nur Kleinbuchstaben, Ziffern und Unterstriche, der Präfix `mt_` ist unser Mod-Präfix):

| Datei (jeweils `.png` und `.meta.toml`) | Bildgröße | Bilder | Zeit je Bild |
|---|---|---|---|
| `spr_npc_mt_wanderer_idle_south` | 80 × 80 | 1 | – |
| `spr_npc_mt_wanderer_idle_north` | 80 × 80 | 1 | – |
| `spr_npc_mt_wanderer_idle_east` | 80 × 80 | 1 | – |
| `spr_npc_mt_wanderer_walk_south` | 320 × 80 | 4 | 0,15 s |
| `spr_npc_mt_wanderer_walk_north` | 320 × 80 | 4 | 0,15 s |
| `spr_npc_mt_wanderer_walk_east` | 320 × 80 | 4 | 0,15 s |
| `spr_portrait_mt_wanderer_neutral` | 592 × 180 | 2 | 0,2 s |

**Richtungen:** `south` (zum Betrachter), `north` (weg vom Betrachter), `east` (nach rechts). **Nach links (`west`) gibt es keine Datei**: das Spiel spiegelt `east`. Darum darf die Figur in `east` keine Seite haben, die gespiegelt falsch aussieht (kein Text, keine Waffe nur auf einer Seite, die man nicht spiegeln darf). **[Spiel]**, gespiegelt gezeigt **[Labor]**

**Reihenfolge der Bilder im Streifen:** alle Bilder liegen **nebeneinander in einer Zeile**, von links nach rechts. Gehen: Bild 1 bis 4 werden in dieser Reihenfolge abgespielt (je 0,15 s), danach beginnt es wieder bei Bild 1. **[Spiel]**, Gehen im Labor sichtbar **[Labor]** Unser Platzhalter nutzt als Zyklus: Bild 1 Stand, Bild 2 linker Fuß hoch, Bild 3 Stand, Bild 4 rechter Fuß hoch, jeweils mit 1 Pixel Auf und Ab des Körpers; das ist unsere Wahl, kein Maß aus dem Spiel **[Annahme]**. Porträt: zwei Bilder (je 0,2 s). Bild 1 Mund zu, Bild 2 Mund offen ist ebenfalls unsere Wahl; dass das Spiel beim Sprechen wechselt, haben wir nicht geprüft **[Annahme]**.

Das Stehen-Bild ist ein einzelnes Bild von 80 × 80, ohne Streifen.

## 3. Raster, Ankerpunkt, Größen

- Ein Bild der Figur ist **80 × 80 Pixel**. Die Figur selbst ist deutlich kleiner. Gemessen an den 34 Dorfbewohnern des Spiels (Bild "idle south"): meist 28 bis 30 Pixel hoch und etwa 18 breit, die Sohlen enden in Zeile 54 (Adeline: 29 hoch). Unser Platzhalter ist 31 hoch und 21 breit. **[Spiel]**
- Der **Ankerpunkt** (die Stelle der Füße auf dem Boden) liegt bei **x = 40, y = 54**. Zeichne die Füße so, dass die Sohlen bei Zeile 54 enden und die Figur waagerecht mittig bei Spalte 40 steht. **[Spiel]**
- Eine Kachel der Welt ist 16 × 16 Pixel. **[Spiel]**
- Das Porträt ist **296 × 180 pro Bild** (der Streifen also 592 × 180). Das Spiel zeigt es links im Bild über dem Textfeld, Schulter und Kopf wie bei den Dorfbewohnern. Im Labor wirkte ein Kopf, der das ganze Bild füllt, zu groß: lieber Kopf und Schultern etwas kleiner und unten bündig. **[Labor]**

## 4. Die Meta-Dateien

Eine Meta-Datei heißt wie das Bild, mit `.meta.toml` am Ende. Beispiel Gehen:

```toml
[meta_properties]
id = "2a6c3034a5f2ed2a"
asset_kind = "Animation"

[asset_properties]
frame_size = [80, 80]
frame_len = 4
duration = 0.15
atlas = "Default"

[asset_properties.offset]
horizontal = 40.0
vertical = 54.0
```

Stehen: dieselben Zeilen **ohne** `frame_len` und `duration`. Porträt:

```toml
[meta_properties]
id = "f9d5cd71c2aeef47"
asset_kind = "Animation"

[asset_properties]
frame_size = [296, 180]
frame_len = 2
duration = 0.2
atlas = "PortraitsMisc"
```

Regeln:

- `id`: 16 Zeichen aus `0-9a-f`, **für jede Datei ein anderer Wert**. Der Installer vergibt sie neu, sie müssen nur eindeutig und gültig sein. Das Hilfsprogramm unten erzeugt sie.
- `atlas` **ist Pflicht** und hat zwei feste Werte: **`"Default"` für alle Figurenbilder** (stehen und gehen), **`"PortraitsMisc"` für das Porträt**. **[Labor]**
  - Warum nicht `PortraitsSummer`? Das Spiel hält zu jedem Zeitpunkt nur die Porträts der aktuellen Jahreszeit im Speicher (`PortraitsSpring`, `PortraitsSummer`, `PortraitsAutumn`, `PortraitsWinter`). Ein Porträt im Sommer-Atlas blieb im Frühling im Labor **unsichtbar** (Textfeld und Name erschienen, das Bild fehlte). `PortraitsMisc` ist immer geladen und wirkt in jeder Jahreszeit. **[Labor]**
- Zahlen mit Punkt (`40.0`), keine Kommas.
- **Die PNG-Datei muss neben ihrer Meta-Datei liegen.** Eine Meta-Datei allein oder ein PNG allein bleibt unbenutzt.

## 5. Farben und Zeichenregeln (wie die Figuren des Spiels)

**[Spiel]**, an den Figuren des Spiels gemessen:

- **Pixelgrafik, keine Kantenglättung.** Jedes Pixel hat Alpha 0 (durchsichtig) oder 255 (deckend). Keine halbdurchsichtigen Pixel, keine weichen Kanten.
- **Eine dunkle Außenlinie**, 1 Pixel breit, um die ganze Figur (im Hilfsprogramm die Farbe 34/24/40). Sie ist nicht schwarz, sondern ein dunkles Violett.
- **Wenige Töne je Fläche**: Grundfarbe plus ein dunklerer Ton für die Schattenseite. Kein Farbverlauf. (Unser Platzhalter nimmt etwa 70 bis 80 % der Helligkeit, das ist unsere Wahl.)
- Farbraum sRGB, 8 Bit je Kanal, **RGBA**-PNG. Hintergrund ganz durchsichtig.
- Schatten unter der Figur: unser Platzhalter zeichnet keinen, und im Labor war unter ihm auch keiner zu sehen. Ob die Figuren des Spiels ihren Schatten aus einem eigenen Bild bekommen, ist nicht geklärt **[Annahme]**.
- Alle Bilder eines Streifens haben dieselbe Größe und denselben Ankerpunkt. Die Figur darf von Bild zu Bild nur um die Schrittbewegung wandern (1 Pixel nach oben beim Schritt), nicht seitlich.

## 6. Hilfsprogramm für Platzhalter

`tools/make_figure_sprites.py` zeichnet eine Platzhalter-Figur genau in diesem Format (sieben Bilder und sieben Meta-Dateien, Python mit Pillow):

```
python3 -I tools/make_figure_sprites.py mod/animations/NPCs/MeineFigur  mt_meine_figur  e8761c  1ea896
```

Die Argumente sind Ausgabeordner, Figurenname, Haarfarbe und Gewandfarbe (Hex). Das Programm zeigt auch, wie die Meta-Dateien aussehen müssen. Wer von Hand zeichnet, ersetzt nur die PNG-Dateien und lässt die Meta-Dateien stehen (Größe und Bildzahl dürfen sich dann nicht ändern).

## 7. Im Spiel verwenden

- Bild der Figur: in der Mod-Datei `obj_mp_wanderer.gml` `sprite_index = string_to_asset("spr_npc_mt_wanderer_walk_east")` und `image_xscale = -1` für links. Die Lab-Hilfe `mp_lab_extf face_<walk|idle>_<south|north|east|west>` zeigt jede Richtung auf Knopfdruck.
- Porträt und Name im Dialog: `mp_extf_speaker` in `MpExtFull.gml` setzt `name_key` und `portrait_assets` auf dem Sprecher aus dem Filter `dialogue.speaker`. Das Porträt gilt dann für **alle** Ausdrücke (`neutral`, `happy`, `think` ...), bis weitere Dateien angebunden sind.

## 8. Was noch nicht geprüft ist

- Weitere Ausdrücke (`happy`, `think`, `sad` ...) als eigene Porträts: **[Annahme]**, dieselbe Regel, jede Datei `spr_portrait_<name>_<ausdruck>` mit `atlas = "PortraitsMisc"`.
- Kleidungswechsel und Jahreszeiten-Fassungen einer Figur: **[Annahme]**.
- Ob zwei Figuren mit demselben `id` sich stören: **[Annahme]**, darum immer eindeutige Werte.
- Figuren, die sich im Hintergrund zu Fuß durch das Dorf bewegen (nicht nur an einer festen Stelle), und ihr Bild beim Sitzen, Schlafen, Angeln: nicht gebaut.
- Windows: der Installer ist derselbe, aber nur unter Linux ausprobiert.
