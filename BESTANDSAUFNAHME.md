# Bestandsaufnahme Mistria Together (Fields of Mistria)

Stand 06.12.2026, Mod 5.2.0-beta3.2 (Zweig release/5.2-beta3). Fortschreibung der Fassung vom 05.12.2026 (Mod 5.0.0).
Quellen sind MODLOG.md, docs/, tests/lab/TESTS.md und der Code des Zweigs. Spiel: Steam 2142790, Build 25915137.
Ich spiele auf dem nativen Linux-Build, die Mitspielerin auf einem Windows-Laptop. Was nur auf anderen Zweigen liegt,
steht am Ende von Abschnitt 6 und gilt nicht als ausgeliefert.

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

## 0b. Stand 08.12.2026: S05 Szenen-Warten, zweiter Laborlauf (Zweig v6/s05-szenen, nicht gemergt)

- Wer an einer Szene wartet, kann sie nach 15 s Freisein per Knopf „Play alone“ allein spielen; sonst wartet sie, bis die Partnerin da ist. Im Labor (Linux, zwei echte Spiele) wartet die Szene als Auslöser, als fällige Szene und im Quest-Bereich, mit dem Host und mit der Joinerin als Wartender, und startet auf beiden, sobald die Partnerin im Raum steht.
- Kommt die Partnerin mitten in eine Allein-Szene, zählen Herzen und Gold nicht doppelt (gemessen in beiden Richtungen). Nichts wurde rot, der Code blieb unverändert.
- Nicht geprüft: Windows; Szenen aus einem echten Gespräch (ST6), zwei Quest-Bereiche (ST7), Siegelraum (ST9), Mine, Bett und Ladebild; Rendezvous mit echtem Bewohner; ob die Joinerin die Renown der Museumsquest nach dem Tageswechsel bekommt. Bericht: `tests/lab/runs/2026-12-08-s05-lab.md`.

## 1. Wie es funktioniert

- Der Mod läuft im Spiel und schreibt JSON-Dateien in den Ordner `momi_mp` im Datenordner des Spiels. Seit beta3.2 schreibt
  er `out.json` nur bei Änderung, dazu alle 500 ms einen Herzschlag. Ereignisse bestätigt der Empfänger, der Absender
  streicht sie danach aus der Liste.
- Das Relay (ein kleines C#-Programm mit .NET 10 und LiteNetLib) liest diese Dateien und schickt sie per UDP an den
  anderen Rechner. Es wacht auf, sobald `out.json` sich ändert (Dateibeobachter, höchstens 100 ms Wartezeit).
- Zweiter Weg ist Steam. Das Relay meldet sich dafür mit der AppID des Spiels bei Steam an und gilt dann als Teil des
  Spiels. Der Weg ist im Co-op-Reiter über „Play over Steam“ zuschaltbar und standardmäßig aus.
- Auf Windows liegen zwei Relay-Programme im Paket, eines ohne Fenster und eines mit Konsolenfenster. Pro Ordner läuft
  nur ein Relay. Bei mir startet es als Benutzerdienst.
- Der Host ist die Welt. Wer beitritt, bekommt eine Weltkopie (etwa 2 MB) hinter einem Ladebild „Joining ...“. Das Relay
  fordert sie bei jedem Verbinden an. Jeden Morgen ersetzt die Welt des Hosts die Welt der Mitspielerin hinter dem
  Ladebild „Waking up...“. Dazwischen laufen Änderungen als Ereignisse in beide Richtungen.
- Spiel-Hooks markieren geänderte Bereiche, der vorhandene Abgleich schickt sie sofort. Der Zeittakt bleibt als Netz.
  Das gilt für Quests, Museum, Siegel, Weltfakten, Herzpunkte, Heim, Abgabekisten, Tiere, Truhen, Tische und Heirat.
- Schon synchron: Spielfigur, Farm-Raster, Truhen (auch in Dorfhäusern), Pflanzen, Tiere, Bodenitems, Uhr, Wetter, Geld,
  Herzpunkte, Quests, Museum, Siegel, Haus und Einrichtung, Heirat zwischen uns beiden.
- Jede Seite schreibt Tick- und Bildzeiten als Feld `pf` in ihren Zustand. Der Host schreibt die Werte der Mitspielerin einmal je Minute ins Log.
- Stürzt ein Spiel ab, schickt sein Relay den Absturzbericht automatisch an den anderen PC. Das Relay schreibt außerdem
  `relay.log`. Der Absturzbericht ist im Labor nicht getestet.

## 2. Was geprüft ist

Linux, Basis
- MOMI 0.18.0 (Mods of Mistria Installer) läuft auf dem nativen Linux-Build und installiert den Mod. Im Spiel gibt es den Reiter „Co-op“ in den Einstellungen.
- Spieldaten unter Linux: `~/.local/share/FieldsOfMistria` mit `saves/`, `log.txt`, `settings.json`, `momi_mp/`.
- Das Relay findet den Ordner von selbst.

Labor, zwei Spiele auf einem PC (Quelle: MODLOG.md, tests/lab/TESTS.md; Testnummern wie N1 oder SD1 stehen dort)
- 05.12.2026, Mod 5.0.0 bis 5.1: Verbindungscode, Weltkopie, Tagesende (beide schlafen, beide ohnmächtig um 2:00),
  Versandkiste zahlt einmal, Gegenstände über Nacht, Hacken, Säen, Gießen, Wachstum, Truhen auf verschiedenen Plätzen,
  Geld, Herzpunkte, Mine getrennt, Story-Tests T1 bis T4 und T6 bis Schritt 8.
- 05.12. und 06.12.2026, Block „Eingebaut“ (N1, N3, N4, N5): tests/lab/TESTS.md hält je einen gefundenen und behobenen Fehler fest.
  Es ging um die Rolle auf dem Titelbild, die Fenster-Pause, die Statuszeile im Co-op-Reiter und die Seite nach „Advanced“.
  Ein Lauf-Protokoll fehlt, MODLOG.md führt N1 bis N6 als nie im Labor gelaufen. Für N4 spricht der Commit 82db2f5 mit der
  Labor-Hilfsfunktion `mp_lab_conn`. Den Advanced-Schalter gibt es seit beta3.2 nicht mehr, der N5-Fund betrifft den aktuellen Stand nicht mehr.
- 06.12.2026: Ein Lauf mit 5.2.0-beta brachte kleine Korrekturen an Labor-Werkzeug und Weltkopie (Merge 8726126). Die Ergebnisse der übrigen 5.2-Tests
  sind nicht festgehalten, sie gelten als offen.

Offline gebaut und geprüft
- Zum Stand beta3: `tools/gmlcheck.sh` mit Aufruf-Prüfung, 224 Modul- und 17 Integrationstests (MODLOG.md, 06.12.2026).
- Für beta3.1 und beta3.2 sind nur die Commits belegt. Labortests SD1 bis SD8 zu den schlanken Daten stehen aus.
- Zweig b48-steam (07.12.2026, Labor): „Play over Steam“ ist beim Start an (alte Einstellungen springen einmal auf an); mit Steam sind Adresse und Port beim Beitritt gesperrt, ohne Steam frei. Im Labor ohne echtes Steam geprüft, die Verbindung über Steam selbst noch nicht.
- Hotfix hotfix/tib-merge (08.12.2026, Labor): Abgabekisten der Quests verlieren bei gleichzeitigem Einlegen nichts mehr. Die Joinerin schickt nur, was sie dazutat oder nahm, der Host rechnet, gibt zurück, was nicht passt, und verteilt die volle Kiste. Gemessen mit zwei echten Spielen (gleichzeitig, Kiste voll, Etappe schließt, Speichern und Laden); alter Partner nur nachgebaut.

Live auf zwei echten PCs im Heimnetz, 05. und 06.12.2026
- Wir haben zusammen gespielt, Host auf Linux, Mitspielerin auf dem Windows-Laptop. Die Versionen gingen von 5.1 über 5.1.1,
  5.2.0-beta2, beta2.1, beta2.2 und beta3.1 bis beta3.2. Die Version beta3.2 ist bei mir installiert und an die Mitspielerin
  verschickt. Ob sie schon darauf läuft, ist unbestätigt.
- Gemeinsamer Hof, gegenseitiges Sehen und Live-Sync gingen. Wir waren auf derselben Farm.
- Das Relay des Hosts meldet sich bei Steam an, das klappt. Beitreten über Steam haben wir zwischen den beiden PCs nicht probiert.
- Die Mitspielerin sah Ruckeln. Ursache nach den pf-Werten aus der Live-Sitzung: Ticks von 15 bis 32 ms bei 170 bis 320 Ereignissen
  in Dateien um 20 KB (Live-Angabe, nicht im Repo). docs/PLAN-SLIMDATA.md belegt nur die Datenmenge: 20 851 Byte, 233 Ereignisse,
  jedes bis zu 320 Ticks lang in der Datei. Die Version beta3.2 verkleinert die Sync-Daten. Gemessen ist das mit beta3.2 live noch nicht.

Noch nicht geprüft
- Windows: `TriggerUpdate` bei vielen kleinen Paketen, `steam_api64.dll` (MODLOG.md, 06.12.2026). Ob `Setup.bat` auf dem Laptop benutzt wurde, ist nicht protokolliert.
- Alles, was in Abschnitt 5 in der Spalte „Labor“ „nicht getestet“ steht. Ob davon etwas live vorkam, ist nicht protokolliert.

## 3. Entscheidungen (endgültig)

| Frage | Entscheidung |
|---|---|
| Wer ist Host? | Ich. Mein Spielstand ist die gemeinsame Welt. |
| Figur der Mitspielerin | Sie spielt ihren eigenen Charakter. Inventar, Fertigkeiten und Werkzeuge bleiben ihre. |
| Geld | Eine gemeinsame Kasse. Der Host entscheidet. Die Versandkiste zahlt einmal in diese Kasse. |
| Beziehungen | Herzen zählen für beide. Pro Spielstand gibt es ein Paar. |
| Heirat | Zwischen uns beiden, mit eigenem Stand im Mod. Das Spiel kennt keine Ehe zwischen Spielern, der Mod ruft die Spiel-Heirat nie auf. Die Zeremonie ist klein (Abblenden, Musik, Kuss). Die Ehe bleibt dauerhaft. Seit 06.12.2026. |
| Schlafen | Beide müssen schlafen, damit der Tag endet. Wer zuerst im Bett liegt, wartet. Um 2:00 gibt es Ohnmacht. Es gibt ein eigenes Bett und ein Doppelbett. Seit 05.12.2026. |
| Menüs und Fensterwechsel | Menüs pausieren wie im Solo-Spiel, für beide. Die Pause beim Fensterwechsel ist aufgehoben, solange die Mitspielerin verbunden ist. Die Einstellung selbst bleibt unberührt. Seit 05.12.2026. |
| Szenen | Beide sehen jede Szene. Story-Szenen warten mit „Waiting for <Name>...“ auf die andere und laufen dann gemeinsam. Ausnahmen sind das Intro im Gleichschritt, Träume, Haustier-Wahl und Tagesende-Szenen. Seit 05.12.2026. |
| Intro | Wir fangen beide neu an. Jede wählt ihr eigenes Haustier. Ihr Prolog läuft immer. |
| Haus | Ein Haus für beide, kein zweites Haus. Bezahlt wird einmal, vom Käufer. Seit 05.12.2026. |
| Truhen | Truhen dürfen überall stehen, nur nicht auf Kollisionsflächen, Türen und Grabstellen. Truhen in Dorfhäusern hält der Mod in einer eigenen Zusatzdatei je Spielstand. Seit 06.12.2026. |
| Netz | Heimnetz, oder Internet nur über VPN (Tailscale oder WireGuard), oder Steam über das Relay. Keine offene Portweiterleitung. |
| Mine und Dungeon | Bleibt vorerst pro Spieler. |
| Identität | Jede Installation bekommt eine zufällige ID. Der Anzeigename wird getrennt übertragen. |
| Verbindungscode | Beide geben im Co-op-Reiter denselben Code ein. Der Spielstand merkt sich Rolle, Code und Adresse, „Continue“ verbindet von selbst. |
| Versionen | Passen die Mod-Stände nicht zusammen, zeigt das Spiel eine Warnung (Feld `mver`). |

## 4. Offene Blocker

Offen

| # | Blocker | Stand |
|---|---|---|
| 1 | Identität bei einem Save: alte ID war „Name\|Farm“, bei gleichem Save gab es keinen Geist | Zufällige ID umgesetzt. Auf zwei PCs sahen wir uns live. Gleiche Save-Namen sind nicht gezielt getestet |
| 2 | Keine Verschlüsselung auf dem UDP-Weg | Das Relay vergleicht den Code aus der Verbindungsanfrage im Klartext, die UDP-Daten sind unverschlüsselt. Der Steam-Weg beweist den Code mit einem SRP-6a-Handschlag (ein Verfahren, das den Code nicht überträgt). Absicherung (Drossel je IP, steigende Sperre, kein Klartext-Code) ist für Beta 4 in Arbeit. Bis dahin schützt nur LAN oder VPN |
| 3 | Mitspielerin: ihre Welt im Speicher wird durch die Host-Welt ersetzt, der Tagesende-Autosave schreibt in ihren Slot | Vor der ersten Übernahme schreibt das Mod eine feste Sicherung je Rolle, ohne dass die Ladeliste wächst (Labor 05.12.2026 für die erste Fassung, die feste Datei im Spiel ungeprüft). Eigene Kopie vorher trotzdem empfohlen (ANLEITUNG.md) |
| 4 | Nach Spiel-Update fehlt der Mod | MOMI nach jedem Update erneut laufen lassen. Unter Windows führt `Setup.bat` das aus. Ob es auf dem Laptop benutzt wurde, ist nicht protokolliert |
| 5 | Wiederverbinden: der Ereigniszähler wird nicht zurückgesetzt | Weltkopie kommt seit 5.1 bei jedem Verbinden. Labortest T5 aus der Gruppe Session robustness (Relay-Abbruch, kein Verlust, keine Doppelten) ist nicht gelaufen |
| 6 | Ruckeln bei der Mitspielerin | Die Version beta3.2 verkleinert die Sync-Daten (Offline-Messung an einer Beispieldatei, MODLOG.md: laufend 24,7 statt 155,7 KB je Sekunde). Messung auf ihrem Laptop mit beta3.2 fehlt. Ein weiterer Fix ist für Beta 4 in Arbeit |
| 7 | Windows, zwei Relays zugleich | Live 05./06.12.2026 kam es zu „session is full“. Pro Ordner gibt es seit 5.1 eine Sperre. Warum trotzdem zwei Relays liefen, ist nicht protokolliert |
| 8 | Dorfbewohner stehen bei uns beiden an verschiedenen Orten | Zeitplan und Ort sind je Rechner getrennt. Siehe Abschnitt 5 |
| 9 | Steam zwischen den beiden PCs | Nie probiert. Der Weg bleibt aus |

Gelöst, mit Weg (Quellen: Commits und MODLOG.md)

| Fehler | Wie behoben |
|---|---|
| Mitspielerin stand beim Anwenden der Host-Welt auf einer Bett-Zelle, Absturz (live, 5.1.1) | Gehende Spieler werden vom Bett weggesetzt, nur Liegende bleiben (Commit 079d907) |
| Sync stand still, weil dem Spiel `variable_struct_names_count` fehlt (live, beta2.1) | Aufruf ersetzt. `tools/gmlcalls.py` meldet seit beta3 jeden Namen, den weder Mod, Spiel noch MMAPI (die Mod-Schnittstelle von MOMI) kennen |
| Absturz neben der Mitspielerin mit leerer Hand: die Heirats-Abfrage (MpMarriage.gml) rief `current_time` ohne Klammern auf (Commits a2a3ef5 und 53a0c62). Live gemeldet war ein Absturz nach dem Überspringen einer Zwischensequenz (Live-Angabe, nicht im Repo) | Klammern gesetzt, behoben in beta2.2 (Commit 53a0c62). Im Labor lag der Fix schon neun Minuten früher. Dieselbe Klasse bei der Truhen-Meldung später behoben, mit beta3.1 (Commit dcad84e) |
| Weltkopie bei Regen schlug im Wetterschritt fehl (live, beta3.1) | Wetterschritt abgesichert (Commit 91bf666) |
| Das Relay ohne Fenster war auf Windows unsichtbar | Das Paket enthält zusätzlich eine Variante mit Konsolenfenster |
| Abstürze und Hänger bei Weltkopie im Stall, offener Abgabekiste, Rollenwechsel im Bett, beendetem Spiel der Mitspielerin | Sieben Härtungs-Fixes in 5.1.2, nur offline geprüft, Labortests H1 bis H5 offen (MODLOG.md, 06.12.2026) |
| Absturz der Mitspielerin beim Tageswechsel in der Mine | Mine gilt als beschäftigt und wird nicht synchronisiert (Labor 05.12.2026) |
| Gegenstand doppelt, wenn beide denselben Stapel aufheben | Host behält ihn (Labor 05.12.2026) |

## 5. Lückenmatrix

„Gemeinsam“ = ein Weltzustand. „Je Spieler“ = bleibt im eigenen Spielstand.
„Labor“ = Test mit zwei Spielen auf einem PC, Datum dabei. „Nicht getestet“ heißt, gebaut oder geplant, aber nicht im
Test gelaufen. Live sind Figur, gemeinsamer Hof und Live-Sync gelaufen (05./06.12.2026). Einzelne Systeme wurden dort nicht
protokolliert, darum gibt es keine eigene Live-Spalte.

| System | Im Mod 5.2.0-beta3.2 | Labor | Ziel | Aufwand |
|---|---|---|---|---|
| Figur, Animation, Aussehen | ja, Namensschild nur bei Maus auf der Figur | 05.12. getestet, eigene Figur bleibt. Namensschild nicht getestet | je Spieler | – |
| Spieler stoßen aneinander | ja | nicht getestet | gemeinsam | – |
| Weltkopie beim Beitritt | ja, hinter dem Ladebild | 05.12. Weltkopie getestet, Ladebild nicht | gemeinsam | – |
| Abbauen, Setzen, Möbel | ja | nicht getestet | gemeinsam | – |
| Hacken, Gießen, Pflanzen | ja | 05.12. getestet, Wachstum über Nacht | gemeinsam | – |
| Truhen | ja, in jedem gespeicherten Ort und in Dorfhäusern, gleicher Platz: letzter gewinnt | 05.12. getestet (verschiedene Plätze, gleicher Platz: letzter gewinnt). Andere Orte nicht getestet (CA1 bis CA22) | gemeinsam | S |
| Tiere | ja, Kauf, Geburt, Verkauf, Umzug, Füttern, Streicheln sofort | nicht getestet | gemeinsam | – |
| Bodenitems | ja | 05.12. getestet: kein Duplikat, Host behält, bleiben über Nacht liegen | gemeinsam | – |
| Uhr, Kalender, Wetter | ja, vom Host zur Mitspielerin | 05.12. Datum und Uhrzeit getestet, Wetter nicht | gemeinsam | – |
| Gebäude bauen | teilweise, Gefahr doppelter ID | nicht getestet | gemeinsam | M |
| Haus, Einrichtung | ja: Fassade, Ausbau, Obergeschoss, Hoferweiterung, Tapete, Boden, Teppiche, Dinge auf Tischen, Rezept als Schriftrolle | nicht getestet (HU1 bis HU12) | gemeinsam | – |
| Schlafen, Tageswechsel | ja, beide schlafen, eigenes Bett, Doppelbett, Schlafen abbrechen | 05.12. getestet (Warte-Knopf, gleicher Tag, Welt übernommen) | gemeinsam | – |
| Pause bei Menü und Dialog | ja, Menüs pausieren wie solo, Fensterwechsel pausiert nicht | Fenster-Pause: Fehler gefunden und behoben (TESTS.md), Lauf-Protokoll fehlt. Menü-Pause nicht einzeln getestet | gemeinsam, wie solo (entschieden) | – |
| Gebiete freigeschaltet (Szenen-Historie) | ja | 05.12. getestet | gemeinsam | – |
| Szenen gemeinsam (Intro, Story, Quest-Bereiche) | ja, warten auf die andere, laufen im Gleichschritt | nicht getestet (L1 bis L12, G1 bis G4, Q1 bis Q7) | gemeinsam | – |
| Weltfakten | ja, sofort über Hooks, Scan in Scheiben | nicht getestet (P2, P3) | gemeinsam | – |
| Quests, Anschlagbrett | ja, sofort | 05.12. Story T1 bis T4 und T6 bis Schritt 8 bestanden, Story-Test T5 (Auftrag am zweiten Anschlagbrett) nach Fix nicht erneut | gemeinsam | – |
| Museum, Siegel, Ansehen | ja, sofort | nicht getestet | gemeinsam | – |
| Abgabekisten | ja, laufen über das Schließen des Menüs | 05.12. Story T6 bis Schritt 8 bestanden | gemeinsam | – |
| Geld | ja | 05.12. getestet: eine Kasse, Versandkiste zahlt einmal | gemeinsam (entschieden) | – |
| Inventar, Werkzeuge, Fertigkeiten | ja | 05.12. getestet | je Spieler | – |
| Herzen, Geschenk, Kuss | ja | 05.12. Herzpunkte getestet. Geschenk und Kuss nicht | gemeinsam (entschieden) | – |
| Heirat zwischen uns beiden | ja, Ask Out, Antrag mit Ring, Hochzeit, Tagesgeschenk | nicht getestet (M1 bis M17) | gemeinsam (entschieden) | – |
| Eigene Hochzeitsszene | nein, nur die kleine Zeremonie | nicht getestet | gemeinsam | M bis L |
| Festivals | nein | nur dokumentiert | gemeinsam | S zum Prüfen, bei Bedarf L |
| NPC-Positionen | nein, je Rechner getrennt | nicht getestet | gemeinsam | XL, Teilstufe M |
| Mine, Dungeon | nein | 05.12. getestet: getrennt, Tageswechsel der Mitspielerin wartet bis zum Verlassen | je Spieler (entschieden) | – |
| Läden, Briefkasten, Rezepte | – | nicht getestet | Läden gleich pro Tag, Rest je Spieler | S zum Prüfen |
| Anzeige „Partner verbunden“, Meldungen | ja, Punkt unter dem Gold, Toasts beim Kommen und Gehen | nicht getestet (CI1 bis CI4, P1 bis P10) | gemeinsam | – |
| Verbindung über Steam | ja, standardmäßig aus | nicht getestet (S1 bis S4). Echtprobe zwischen zwei PCs steht aus | gemeinsam | M für Einladungen |
| Absturzbericht an die Mitspielerin | ja | nicht getestet | gemeinsam | – |

Aufwände sind Schätzungen aus dem Lesen des Codes und der Pläne, nicht gemessen.

## 6. Stufen

- Stufe 0, läuft überhaupt: erledigt. Zwei Spiele auf einem PC (Labor 05.12.2026) und zwei echte PCs im Heimnetz (live 05./06.12.2026).
- Stufe 1, ein Tag ohne Bruch: Tagesende und Szenen-Historie im Labor getestet, live liefen wir auf einer Farm. Offen sind
  die Messung des Ruckelns mit beta3.2, der Test T5 aus der Gruppe Session robustness (Relay-Abbruch) und die Frage, ob es über mehrere Tage hält.
- Stufe 2, gemeinsamer Fortschritt: Quests, Abgabekisten und Geld im Labor getestet. Museum, Siegel und Ansehen sind gebaut
  und offen.
- Stufe 3, Beziehungen und Tiere: Herzpunkte im Labor getestet. Tiere, Heirat und Geschenke sind gebaut und nicht getestet.
- Stufe 4, NPC-Positionen und Festivals. Mine bleibt getrennt.
- Ruckeln der Joinerin in Szenen und Menüs: Ursache behoben (kein Dauer-Scan mehr bei Pause), im Labor gemessen; Hof-Takt heiß noch ca. 3,9 ms. Nachweis bei ihr live offen.

Für Beta 4 in Arbeit (nicht im Release, im Spiel ungetestet):

- Co-op-Knopf im Titelmenü (feat/titlecoop).
- Einladungen über Steam (feat/steam-invite).
- Partner-Markierung auf der Karte (feat/mapmarker).
- Dorfbewohner vom Host simuliert (feat/npcsync, bisher nur ein Plan).
- Automatisches Update über GitHub (feat/autoupdate, noch ohne Code).
- Weiterer Leistungs-Fix (feat/perf2): Weltfakten selten abfragen, Gitter- und Truhen-Scans in heiß und kalt trennen, ein schwerer Job je Bild. Anlass laut meiner Notiz: nativer Faktenzugriff etwa 11,7 ms je Aufruf (Live-Angabe, nicht im Repo).
- Absicherung der Verbindung (feat/sechard): Drossel je IP, steigende Sperre, kein Code im Klartext.
- Hochzeitsszene (feat/wedding-scene), bisher nur ein Spike.

## 7. Nicht belegt

- Ob zwei Rechner stabil über Tage zusammen spielen können. Live gab es bisher die Sitzung vom 05. und 06.12.2026.
- Die Zielzeit von 0,1 bis 0,3 s für die Bestätigung eines Ereignisses steht in den Labortests als Erwartung, gemessen ist sie nicht.
- Die Byte-Zahlen der schlanken Daten stammen aus einer Beispieldatei.
- Die Live-Angaben dieses Dokuments stammen aus meinen Notizen der Sitzung. Das Repo belegt sie nicht.
