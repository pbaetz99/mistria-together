# Lab 7 "Items + Welt": ext-full PoC (2026-12-08)

Branch spike/ext-full-b, Labor 7, co-op (A host, B join), vanilla icons/tracks as placeholders.
Photos: docs/ext-poc/lab7-<mechanik>-<a|b>.png

| Mechanik | Ergebnis | Fotos | Messung / Grenze |
|---|---|---|---|
| Neues Item, verkaufbar | GEHT (co-op) | item-inventory, item-popup, sell | Item in Inventar, Truhe, am Boden, Bin bei beiden gleich; Verkauf zahlt einmal |
| Rezept | GEHT (co-op), nur Craft-Logik | (keins) | Kochmenue-Listing nicht geprueft; Zutat braucht `restore` |
| Stand/Shop mit Item | GEHT (co-op) | shop | Store via stores.toml (constant_stock); Welt-Objekt obj_mp_xf_stand NICHT VERSUCHT (nicht getestet) |
| Sammelpflanze/Forage | GEHT (co-op) | forage-before, newday | Crop-Kategorie noetig; Farm-Write nur wenn Saison passt (Crops.gml:101-104); zaehlt einmal |
| Angelstelle/Fisch | GEHT (solo) | fish-inventory, fishitem-popup | Fisch-Vote und Item ok; echter Minispiel-Fang NICHT VERSUCHT |
| Monster / Erzknoten ausserhalb Mine | GEHT (co-op) | monster, ore | Monster pro Spieler (nicht synchron), Drops und Erzknoten synchron, kein Doppel |
| Eigene Musik | GEHT NICHT per Hook (SceneAudioPlayer.gml:131-133, nur Dungeon-Zweig); GEHT (co-op) per locations.toml `music` mit Vanilla-Track | music (Log: "Playing track: Music/Location Tracks/Bathhouse" auf A und B) | eigene Audiodatei NICHT VERSUCHT |
| Lichtstimmung | Laedt (Light-Enum mt_xf_glow) | light | Nachtwirkung am Erzknoten im Foto nicht sichtbar: NICHT VERIFIZIERT |

Nicht versucht: eigenes Icon-Sprite, Dialoge/Storyline, eigene Audiodatei.
Regeln: Forage-Liste in forageables.toml muss die volle Vanilla-Liste wiederholen (Arrays werden ersetzt);
Kochzutat ohne `restore` ist fatal; `audio.music_selector` wirkt nicht draussen.
Bekannte Kosmetik: mp_xf_shop liest `categories` als Array (Typfehler), mp_xf_fish-Parser meldet hit:false.
Saves aus backup-extfull wiederhergestellt; Diff leer ausser neuer Join-Save in b.
