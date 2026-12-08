# Bestandsaufnahme Mistria Together (Fields of Mistria)

Stand 05.12.2026. Gekürzt aus der Analyse vom selben Tag, ergänzt um die Einwände der Gegenprüfung und die
Tests von heute. Spiel: Steam 2142790, Build 25915137, nativer Linux-Build.

## 0. Stand 08.12.2026: Umbenennung 5.5.0 (Zweig feat/rename-550)

- Der Mod heißt jetzt Mistria Together. Code-Präfix `mt_`, Relay-Projekt `MistriaTogether.Relay`, Programm `mt-relay.exe`.
- Im Labor (Linux) geprüft: Daten aus dem alten Ordner kommen mit, neuere 4.x-Stände werden nachgezogen (der verdrängte bleibt als `.pre-<Zeit>` liegen), Altordner bleibt unverändert, Relay alt und neu verbinden sich in beide Richtungen, 4.7- und 4.8-Relay nehmen das 5.5.0-Bündel an.
- Nachgebessert (Befunde aus dem Review): Wenn das 5.5-Spiel startet, bevor das Relay die alten Daten kopiert, geht eine Änderung aus 4.x nicht mehr verloren: das Relay merkt sich den Inhalt und holt sie nach (das Spiel nutzt davor einmal den alten Stand). Im Labor mit dem echten 4.8-Mod gemessen (L2, L10, L10b, L14).
- Nicht geprüft: alles auf Windows (Umbenennung der laufenden Exe, Autostart-Verknüpfung, Setup.bat, Defender). Ein 4.8-Mod im selben Spiel wie ein 5.5-Mod ebenso nicht.
- Bericht: `tests/lab/runs/2026-12-08-rename-550.md`.

## 0a. Stand 08.12.2026: S07 Hüllen gegen Wegsuche-Abstürze (Zweig v6/s07-huellen)

- Ein Bewohner ohne Kartenweg bleibt jetzt stehen (im Raum des Spielers) oder springt ans Ziel; vorher stürzte die Joinerin in der Stadt ab. Eine sichtbare Figur, deren Daten in einem anderen Raum stehen, wird bei der Joinerin im nächsten Bild entfernt und vom Sync neu gesetzt.
- Im Labor (Linux, zwei echte Spiele) vorher rot, nachher grün; Kosten 0,032 ms je Bild; Stresstest S1 und S9 je fünfmal alt und neu: die seltenen Ausfälle (je 1 von 5) gibt es auch ohne die Hülle, mit ihr 0 von 10.
- Nicht geprüft: Windows; ein Bewohner auf eine gesperrte Zelle im selben Raum stürzt weiterhin ab (nur durch die Laborhilfe erzeugt). Bericht: `tests/lab/runs/2026-12-08-s07.md`.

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
- Testlabor 05.12.2026, Mod 5.0.0, Relay von main: zwei Spiele auf einem PC (Host und Joinerin). Geprüft sind
  Verbindungscode, Modus-Umschaltung, Welt-Übernahme beim Beitritt, Tagesende durch den Host, Live-Sync von Feldern,
  Truhen, Geld, Herzpunkten, Bodenitems und Story-Szenen. Details in Abschnitt 5.
- Zweig b48-steam (07.12.2026, Labor): „Play over Steam“ ist beim Start an (alte Einstellungen springen einmal auf an); mit Steam sind Adresse und Port beim Beitritt gesperrt, ohne Steam frei. Im Labor ohne echtes Steam geprüft, die Verbindung über Steam selbst noch nicht.
- Hotfix hotfix/tib-merge (08.12.2026, Labor): Abgabekisten der Quests verlieren bei gleichzeitigem Einlegen nichts mehr. Die Joinerin schickt nur, was sie dazutat oder nahm, der Host rechnet, gibt zurück, was nicht passt, und verteilt die volle Kiste. Gemessen mit zwei echten Spielen (gleichzeitig, Kiste voll, Etappe schließt, Speichern und Laden); alter Partner nur nachgebaut.
- Noch nicht geprüft: ein echtes Spiel zu zweit über zwei Rechner, Windows, echtes LAN, Tailscale/WireGuard.

## 3. Entscheidungen (endgültig)

| Frage | Entscheidung |
|---|---|
| Wer ist Host? | Der Nutzer. Sein Spielstand ist die gemeinsame Welt. |
| Figur der Mitspielerin | Sie spielt ihren eigenen Charakter. Inventar, Fertigkeiten und Werkzeuge bleiben ihre. |
| Geld | Eine gemeinsame Kasse. Der Host entscheidet. |
| Beziehungen | Gemeinsam. Herzen zählen für beide, ein Ehepartner pro Spielstand. |
| Netz | Heimnetz, oder Internet nur über VPN (Tailscale oder WireGuard). Keine offene Portweiterleitung. |
| Mine und Dungeon | Bleibt vorerst pro Spieler. |
| Identität | Jede Installation bekommt eine zufällige ID. Der Anzeigename wird getrennt übertragen. So können beide denselben Spielstand-Namen haben. |
| Verbindungscode | Beide geben im Multiplayer-Reiter denselben Code ein. Er ersetzt den festen Schlüssel. |

## 4. Offene Blocker

| # | Blocker | Stand |
|---|---|---|
| 1 | Identität bei einem Save: alte ID war „Name\|Farm“, bei gleichem Save gab es keinen Geist | Zufällige ID umgesetzt, nicht gezielt getestet |
| 2 | Keine Verschlüsselung, fester Schlüssel „momi-mp“ | Verbindungscode getestet (falsch oder fehlend: abgewiesen). Verschlüsselung fehlt, Schutz sonst nur durch LAN oder VPN |
| 3 | Joinerin: ihre Welt im Speicher wird durch die Host-Welt ersetzt, der Tagesende-Autosave schreibt in ihren Slot | Entschärft: vor der ersten Übernahme schreibt das Spiel einen festen Stand ihrer Welt (getestet). Sicherung vor der ersten Sitzung trotzdem empfohlen (siehe ANLEITUNG.md) |
| 4 | Nach Spiel-Update fehlt der Mod | MOMI nach jedem Update erneut laufen lassen |
| 5 | Wiederverbinden: Schnappschuss wird nur einmal pro Relay-Start angefordert, der Ereigniszähler wird nicht zurückgesetzt | Offen, Neustart von Relay und Spiel als Notlösung. Nicht im Labor geprüft |

## 5. Lückenmatrix

„Gemeinsam“ = ein Weltzustand. „Je Spieler“ = bleibt im eigenen Spielstand.
„Labor 05.12.“ = Test mit zwei Spielen auf einem PC. „Nicht getestet“ heißt: gebaut oder geplant, aber nicht
im Test gelaufen.

| System | Heute im Mod | Labor 05.12. | Ziel | Aufwand |
|---|---|---|---|---|
| Figur, Animation, Aussehen | ja | getestet, eigene Figur bleibt | je Spieler | – |
| Welt-Schnappschuss beim Join | ja | getestet | gemeinsam | – |
| Abbauen, Setzen, Möbel | ja | nicht getestet | gemeinsam | – |
| Hacken, Gießen, Pflanzen | ja | getestet, Wachstum über Nacht | gemeinsam | – |
| Truhen | ja (letzter Zugriff gewinnt) | getestet: verschiedene Plätze bleiben beide, gleicher Platz: letzter gewinnt | gemeinsam | S |
| Tiere | nur Stammwerte | nicht getestet | gemeinsam | M |
| Bodenitems | teilweise | getestet: kein Duplikat, Host behält | gemeinsam | S |
| Uhr, Kalender, Wetter | ja, Host zu Joiner | Datum und Uhrzeit getestet, Wetter nicht | gemeinsam | – |
| Gebäude bauen | teilweise, Gefahr doppelter ID | nicht getestet | gemeinsam | M |
| Schlafen, Tageswechsel | ja, beide schlafen (wer zuerst schläft, wartet; 2:00 = Ohnmacht) | getestet 05.12. (Warte-Knopf, gleicher Tag, Welt übernommen) | gemeinsam | – |
| Pause bei Menü und Dialog | nein | nicht getestet | gemeinsam | M |
| Gebiete freigeschaltet (Szenen-Historie) | ja | getestet | gemeinsam | – |
| Weltfakten | nur im Schnappschuss | nicht getestet | gemeinsam | S |
| Quests, Anschlagbrett | implementiert, nur Code geprüft | nicht getestet | gemeinsam | M |
| Museum, Siegel, Ansehen | implementiert, nur Code geprüft | nicht getestet | gemeinsam | S |
| Abgabekisten | nein | nicht getestet | gemeinsam | M |
| Geld | ja | getestet: eine Kasse, gleicher Stand | gemeinsam (entschieden) | – |
| Inventar, Werkzeuge, Fertigkeiten | ja | getestet | je Spieler | – |
| Herzen, Beziehung, Ehe | Herzpunkte ja, Ehe offen | Herzpunkte getestet, Ehe nicht getestet | gemeinsam (entschieden) | L |
| Festivals | nein | nur dokumentiert | gemeinsam | M |
| NPC-Positionen | nein (läuft im Rust-Teil) | nicht getestet | gemeinsam | XL |
| Mine, Dungeon | nein | getestet: getrennt, Tageswechsel der Joinerin wartet bis zum Verlassen (vorher Absturz, behoben) | je Spieler (entschieden) | – |
| Läden, Briefkasten, Rezepte | – | nicht getestet | Läden gleich pro Tag, Rest je Spieler | – |

Aufwände sind Schätzungen aus dem Lesen des Codes, nicht gemessen.

## 6. Stufen

- Stufe 0, läuft überhaupt: Mod installiert, beide Figuren sehen sich. Im Labor erledigt (zwei Spiele auf einem
  PC). Offen: der Test über zwei echte Rechner.
- Stufe 1, ein Tag ohne Bruch: Tagesende nur durch den Host und Szenen-Historie im Labor getestet. Offen:
  Ereigniszähler zurücksetzen (Blocker 5).
- Stufe 2, gemeinsamer Fortschritt: Quests, Museum, Ansehen, Abgabekisten. Geld im Labor getestet.
- Stufe 3, Beziehungen und Tiere: Herzen (Punkte im Labor getestet), Ehe, Tierkauf und Geburt.
- Stufe 4, NPC-Positionen und Festivals. Mine bleibt getrennt.
- Ruckeln der Joinerin in Szenen und Menüs: Ursache behoben (kein Dauer-Scan mehr bei Pause), im Labor gemessen; Hof-Takt heiß noch ca. 3,9 ms. Nachweis bei ihr live offen.

## 7. Nicht belegt

Einige Belege der ersten Analyse stammen aus Leseberichten und wurden nicht erneut geöffnet. Ob zwei Rechner
stabil über Tage zusammen spielen können, ist ungetestet.
