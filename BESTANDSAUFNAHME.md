# Bestandsaufnahme Multiplayer-Mod (Fields of Mistria)

Stand 05.12.2026. Gekürzt aus der Analyse vom selben Tag, ergänzt um die Einwände der Gegenprüfung und die
Tests von heute. Spiel: Steam 2142790, Build 25915137, nativer Linux-Build.

## 1. Wie es funktioniert

- Der Mod läuft im Spiel und schreibt JSON-Dateien in den Ordner `momi_mp` im Spielordner.
- Das Relay (ein kleines C#-Programm) liest diese Dateien und schickt sie per UDP an den anderen Rechner.
- Der Host ist die Welt. Wer beitritt, bekommt beim Verbinden einen Komplett-Schnappschuss. Danach laufen
  Änderungen als Ereignisse in beide Richtungen.
- Schon synchron: Spielfigur, Farm-Raster, Truhen, Pflanzen, Tierwerte, Bodenitems, Uhr, Wetter.

## 2. Was heute geprüft ist

- MOMI 0.18.0 läuft auf dem nativen Linux-Build und installiert den Mod.
- Im Spiel erscheint der Reiter „Multiplayer“ in den Einstellungen.
- Spieldaten unter Linux: `~/.local/share/FieldsOfMistria` mit `saves/`, `log.txt`, `settings.json`, `momi_mp/`.
- Das Relay findet diesen Ordner von selbst. Auf nativem Linux ist kein `--dir` nötig.
- .NET 10 ist vorhanden, das Relay baut damit.
- Noch nicht geprüft: ein echtes Spiel zu zweit über zwei Rechner.

## 3. Entscheidungen (endgültig)

| Frage | Entscheidung |
|---|---|
| Wer ist Host? | Der Nutzer. Sein Spielstand ist die gemeinsame Welt. |
| Figur der Freundin | Sie spielt ihren eigenen Charakter. Inventar, Fertigkeiten und Werkzeuge bleiben ihre. |
| Geld | Eine gemeinsame Kasse. Der Host entscheidet. |
| Beziehungen | Gemeinsam. Herzen zählen für beide, ein Ehepartner pro Spielstand. |
| Netz | Heimnetz, oder Internet nur über VPN (Tailscale oder WireGuard). Keine offene Portweiterleitung. |
| Mine und Dungeon | Bleibt vorerst pro Spieler. |
| Identität | Jede Installation bekommt eine zufällige ID. Der Anzeigename wird getrennt übertragen. So können beide denselben Spielstand-Namen haben. |
| Verbindungscode | Beide geben im Multiplayer-Reiter denselben Code ein. Er ersetzt den festen Schlüssel. |

## 4. Offene Blocker

| # | Blocker | Stand |
|---|---|---|
| 1 | Identität bei einem Save: alte ID war „Name\|Farm“, bei gleichem Save gab es keinen Ghost | Wird durch die zufällige ID behoben (in Arbeit) |
| 2 | Kein Verschlüsselung, fester Schlüssel „momi-mp“ | Verbindungscode (in Arbeit), Schutz sonst nur durch LAN oder VPN |
| 3 | Joinerin: ihre Welt im Speicher wird durch die Host-Welt ersetzt, der Tagesende-Autosave schreibt in ihren Slot | Vor der ersten Sitzung `saves/` kopieren (siehe ANLEITUNG.md) |
| 4 | Nach Spiel-Update fehlt der Mod | MOMI nach jedem Update erneut laufen lassen |
| 5 | Wiederverbinden: Schnappschuss wird nur einmal pro Relay-Start angefordert, der Ereigniszähler wird nicht zurückgesetzt | Offen, Neustart von Relay und Spiel als Notlösung |

## 5. Lückenmatrix

„Gemeinsam“ = ein Weltzustand. „Je Spieler“ = bleibt im eigenen Spielstand.

| System | Heute im Mod | Ziel | Aufwand |
|---|---|---|---|
| Figur, Animation, Aussehen | ja | je Spieler | – |
| Welt-Schnappschuss beim Join | ja | gemeinsam | – |
| Abbauen, Setzen, Möbel | ja | gemeinsam | – |
| Hacken, Gießen, Pflanzen | ja | gemeinsam | – |
| Truhen | ja (letzter Zugriff gewinnt) | gemeinsam | S |
| Tiere | nur Stammwerte | gemeinsam | M |
| Bodenitems | teilweise | gemeinsam | S |
| Uhr, Kalender, Wetter | ja, Host zu Joiner | gemeinsam | – |
| Gebäude bauen | teilweise, Gefahr doppelter ID | gemeinsam | M |
| Schlafen, Tageswechsel | nein | gemeinsam, nur der Host beendet den Tag | L |
| Pause bei Menü und Dialog | nein | gemeinsam | M |
| Gebiete freigeschaltet (Szenen-Historie) | nein, bekannter Fehler | gemeinsam | S |
| Weltfakten | nur im Schnappschuss | gemeinsam | S |
| Quests, Anschlagbrett | nein | gemeinsam | M |
| Museum, Siegel, Ansehen | nein | gemeinsam | S |
| Abgabekisten | nein | gemeinsam | M |
| Geld | nein | gemeinsam (entschieden) | M |
| Inventar, Werkzeuge, Fertigkeiten | nein | je Spieler | 0 |
| Herzen, Beziehung, Ehe | bewusst ausgefiltert | gemeinsam (entschieden) | L |
| Festivals | nein | gemeinsam | M |
| NPC-Positionen | nein (läuft im Rust-Teil) | gemeinsam | XL |
| Mine, Dungeon | nein | je Spieler (entschieden) | 0 |
| Läden, Briefkasten, Rezepte | – | Läden gleich pro Tag, Rest je Spieler | 0 |

Aufwände sind Schätzungen aus dem Lesen des Codes, nicht gemessen.

## 6. Stufen

- Stufe 0, läuft überhaupt: Mod installiert, beide Figuren sehen sich. Erledigt bis auf den Test zu zweit.
- Stufe 1, ein Tag ohne Bruch: Tagesende nur durch den Host, Szenen-Historie nachtragen, Ereigniszähler zurücksetzen.
- Stufe 2, gemeinsamer Fortschritt: Quests, Museum, Ansehen, Abgabekisten, Geld.
- Stufe 3, Beziehungen und Tiere: Herzen, Ehe, Tierkauf und Geburt.
- Stufe 4, NPC-Positionen und Festivals. Mine bleibt getrennt.

## 7. Nicht belegt

Einige Belege der ersten Analyse stammen aus Leseberichten und wurden nicht erneut geöffnet. Ob zwei Rechner
stabil über Tage zusammen spielen können, ist ungetestet.
