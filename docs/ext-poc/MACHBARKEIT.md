# Machbarkeit: Wie weit trägt eine Erweiterung?

Stand 08.12.2026. Diese Seite fasst alle geprüften Spielmechaniken für die Karten-Erweiterung (Ziel 2.0) zusammen. Sie ist für den Nutzer und die Autorin der Story gedacht. Alle Texte, Figuren und Bilder im PoC sind Platzhalter. Die Mechaniken liefen meist in der Stadt oder auf dem Hof, als Ersatz für das neue Gebiet.

Quellen sind die vier Laborberichte. Zweige: Labor 4 auf `spike/ext-unlock`, Labor 3 auf `spike/tiled-wayb`, Labor 2 auf `spike/ext-full-a`, Labor 7 auf `spike/ext-full-b`. Der Bericht liegt jeweils unter `tests/lab/runs/2026-12-08-*.md`.

So sind die Angaben in der Spalte „Stand“ zu lesen:
- **co-op (Foto)**: Mit zwei Spielen im Labor gezeigt, mit Foto.
- **solo (Foto)**: Nur in einem Spiel mit Foto gezeigt. Der Partner war nicht beteiligt, oder seine Seite wurde nur gemessen.
- **gemessen**: Über Statusabfrage oder Log gelesen, ohne Foto.
- **nur Code**: Aus dem Spielcode gelesen, im Labor nicht versucht.
- **geht nicht**: Im Labor oder im Code gescheitert.

So ist der Aufwand bis „voll“ zu lesen: **klein** ist ein Agentenlauf mit Labor, **mittel** sind 2 bis 3 Läufe, **groß** sind mehr als 3.

## 0. Stand nach Scheibe 1 (Gesamtlauf AP8, 08.12.2026)

Der Gesamtlauf auf einem Mitspielstand direkt nach der Brücke ging zu zweit durch (zwei echte Spiele, Tage 52 bis 57, Fotos und Messung: [slice1/ALBUM.md](slice1/ALBUM.md), Bericht `tests/lab/runs/2026-12-08-slice1-ap8.md`). **co-op (Foto)** sind jetzt auch: Brief und Tor, Weg ins Dorf zu Fuß, gemeinsame Reparatur mit Kiste, zwei Szenen, drei Figuren mit Herzen je Spielerin, Herz-Szene für beide, zwei Läden mit Ladenzeit und gemeinsamem Gold, vier Dorf-Quests, Auftragsbrett, Kraut, Erz, Kartenseite mit beiden Markern, fünf Tageswechsel, Speichern, Neustart und Wiederbeitritt. Abkürzungen im Lauf: Briefkasten, Standort der Figuren und Läden, Erz-Treffer, Uhr für den Tageswechsel. Offen: Windows, dritte Spielerin, Beitritt mitten in der gemeinsamen Quest oder Herz-Szene, neue Joinerin an alten Host, Host schickt die Weltkopie noch an eine Joinerin ohne Erweiterung.

## 1. Matrix aller Mechaniken

### Zugang und Gebiet

| Mechanik | Stand | Foto | Was fehlt bis „voll“ | Aufwand |
|---|---|---|---|---|
| Brief nach echtem Tageswechsel startet die Freischalt-Quest | co-op (Foto) | [01](01-letter-read.png), [02](02-quest-started.png) | Auslöser an eine echte Hauptspiel-Quest binden. Im PoC kommt der Brief am nächsten Tag. | klein |
| Eigene Quest im Questbuch (Titel, Text, Ziel, Belohnung) | co-op (Foto) | [03](03-quest-book.png) | Speichern, Laden und Beitritt mitten in der Quest sind nicht getestet. | klein |
| Fähigkeitsprüfung `ext`: Fehlt sie beim Partner, bleibt der Zugang bei beiden zu | co-op (Foto), Partner ohne `ext` nur simuliert | [08](08-closed-partner-without-ext.png), [09](09-sign-open-both-ext.png) | Echte Mischversion, also ein Spiel ganz ohne Erweiterung. | klein |
| Eigener Ort aus einer Tiled-Karte (Weg B, `mt_testgebiet`), beide Spieler im Gebiet | co-op (Foto) | [wayb-3](../tiled-spike/wayb-3-area-start.png), [7a](../tiled-spike/wayb-7-a-sees-partner.png), [7b](../tiled-spike/wayb-7-b-sees-partner.png) | Eigene Kacheln als PNG. Im Versuch kamen nur Kacheln des Spiels zum Einsatz. | mittel |
| Tür, Kollision, Kamera im Gebiet | solo (Foto) | [Teich](../tiled-spike/wayb-4-collision-pond.png), [Ecke](../tiled-spike/wayb-4-camera-corner-br.png), [Hof](../tiled-spike/wayb-4-back-in-farm.png) | Der Rückweg endet am Sicherheitspunkt des Hofs, nicht an einer Tür. Eine echte Gegentür braucht eine Änderung an der Hofkarte. | mittel |
| Ortsname beim Betreten, Karte (Taste M) | solo (Foto) | [Banner](../tiled-spike/wayb-5-placename-banner-crop.png), [Karte](../tiled-spike/wayb-5-map.png) | Die Karte hat keinen eigenen Reiter und keine eigene Markierung, M öffnet den Hof-Reiter. | mittel |
| Speichern, Laden, Ohnmacht und neuer Tag im Gebiet | solo (Foto) | [Laden](../tiled-spike/wayb-6-area-after-load.png), [Ohnmacht](../tiled-spike/wayb-6-passout-in-area.png), [neuer Tag](../tiled-spike/wayb-6-area-next-day.png) | Laden setzt die Figur immer ins Haus. Offen ist auch, ob ein Spielstand ohne Mod noch lädt. | klein |
| Ersatzweg A: Karte in einem fremden Raum gezeichnet | co-op (Foto) | [step5](../tiled-spike/step5-two-players.png) | Nur Rückfall, falls Weg B bricht. Raumgröße und Kamera kommen vom fremden Raum. | – |

### Figur und Dialog

| Mechanik | Stand | Foto | Was fehlt bis „voll“ | Aufwand |
|---|---|---|---|---|
| Eigene Figur als Mod-Objekt in der Stadt, auf beiden Seiten am selben Fleck | co-op (Foto) | [pos a](lab2-pos-a.png), [pos b](lab2-pos-b.png) | Noch im eigenen Gebiet aufstellen. | klein |
| Bewegung auf festen Wegen nach der Uhrzeit | co-op (Foto) | [move1 a](lab2-move1-a.png), [move1 b](lab2-move1-b.png), [move2 a](lab2-move2-a.png) | Wegsuche und Tagesplan wie bei Dorfbewohnern gibt es nicht, siehe harte Grenzen. | mittel |
| Eigenes Figurenbild (PNG mit Animation, 4 Richtungen) | co-op (Foto) | [Foto a](sprite-s1-a.png), [Foto b](sprite-s1-b.png), [Richtungen](sprite-s2-walk.png), [Format](FIGUREN-FORMAT.md) | Geht seit Zweig `spike/ext-sprite`. Der Grund für das frühere „not found in archive“: In der Meta-Datei fehlte die Zeile `atlas`. MOMI überspringt dann das PNG. Offen: Platzhalter durch richtige Zeichnung ersetzen, weitere Figuren (Kleidung, Jahreszeiten) und Figuren im Hintergrund mit Tagesplan. | klein |
| Eigener Name und eigenes Porträt im Dialogfeld | co-op (Foto) | [Porträt a](sprite-s3-a.png), [Porträt b](sprite-s3-b.png), [Antwort a](sprite-s3-a-reply.png) | Geht seit `spike/ext-sprite`. Das Porträt gilt für alle Gesichtsausdrücke der Figur (eine Datei `neutral`). Mehrere Ausdrücke (happy, think) sind noch nicht gebaut. | klein |
| Dialog mit 3 Antworten und eigener Erwiderung | solo (Foto). Dass die Wahl beim Partner ankommt, ist nur gemessen. | [talk2 a](lab2-talk2-a.png), [talk5 a](lab2-talk5-a.png), [reply a](lab2-talkreply-a.png) | Mehr als 3 Antworten und verschachtelte Gespräche sind nicht getestet. | klein |
| Herzen (eigener Zähler, +1 je Gespräch) | gemessen, co-op (hearts=1 bei beiden) | – | Keine Herzleiste im Spielmenü. Die Anzeige läuft heute nur über den Dialog. | mittel |
| Geschenk einmal am Tag mit Reaktion je Gegenstand | co-op (Foto), ausgelöst per Laborbefehl statt Taste | [gift a](lab2-gift-a.png), [gift b](lab2-gift-b.png) | Echter Tastendruck und Lieblingsgeschenk sind nicht versucht. | klein |
| Figur in eigener Szene | co-op (Foto), aber nur als Stellvertreterin | [scene1 a](lab2-scene1-a.png), [scene2 b](lab2-scene2-b.png), [scene3 a](lab2-scene3-a.png) | In der Szene steht eine Dorfbewohnerin des Spiels, der Name kommt per Filter. Die eigene Figur selbst geht als Szenen-Darstellerin nicht (Code: `actor_name_to_object`). | groß |
| Echte Dorfbewohner-Funktionen: Tagesplan, Wegsuche, Kalender, Romanze | nur Code, geht nicht | – | `NpcId` ist fest, Wegsuche und Pläne liegen im nativen Teil des Spiels. | – |

### Story

| Mechanik | Stand | Foto | Was fehlt bis „voll“ | Aufwand |
|---|---|---|---|---|
| Quest-Kette über 3 Quests, Brief startet Q1 | co-op (Foto) | [letter a](lab2-letter-a.png), [q1start b](lab2-q1start-b.png), [q2start a](lab2-q2start-a.png), [q3done b](lab2-q3done-b.png) | Speichern und Laden mitten in der Kette | klein |
| Etappe „mit Figur reden“ | co-op (Foto) | [q1prog a](lab2-q1prog-a.png), [q1done b](lab2-q1done-b.png), [05](05-stage1-talk.png) | – | – |
| Etappe „Gegenstände abgeben“ (3 bzw. 5 Holz) | co-op (Foto) | [q2talk a](lab2-q2talk-a.png), [q2done b](lab2-q2done-b.png), [04](04-turnin-popup-stage1.png) | – | – |
| Eigene Szene, beide warten aufeinander (Gate aus 4.8) | co-op (Foto), Log „start … both“ | [06](06-complete-popup-and-scene-b.png), [07](07-scene-running.png), [scene1 b](lab2-scene1-b.png) | Die Einblendung „Waiting for…“ ist nicht fotografiert. Spieler an verschiedenen Orten sind nicht getestet. | klein |
| Szenenbefehle Kameraschwenk, Laufen, Blende, Text | co-op (Foto) | [scene2 a](lab2-scene2-a.png) | Musik und Kamerafahrt mit mehreren Punkten in der Szene sind nicht getestet. | klein |
| Welt-Fakt als Story-Zustand (`mt_ext_unlocked`, `mt_full_done`) | gemessen, co-op (bei beiden gesetzt) | [09](09-sign-open-both-ext.png) zeigt die Folge des Fakts | Verhalten nach Neustart und Beitritt | klein |
| Belohnung Gold, genau einmal je Spieler | gemessen, co-op (700 → 800 bei beiden) | – | Belohnung als Gegenstand, Rezept oder Kosmetik nur Code | klein |
| Questtitel in der Partner-Meldung | Labor 4: zeigt „MISSING“. Labor 2: Titel richtig (Foto). | [scene2 b](lab2-scene2-b.png) | Prüfen, ob `local_wrap` aus Labor 2 den Fehler aus Labor 4 überall behebt | klein |
| Brief mit Gegenstand im Anhang | nur Code | – | Offen ist, ob der Gegenstand doppelt entsteht | klein |
| Eigene Spielstand-Beidatei für Gebietszustand | nur Code | – | Bauen und mit Speichern/Laden testen | mittel |
| Eigene Koop-Mechanik (Zähler, Host entscheidet, Muster `p_`-Ereignis) | nur Code | – | Bauen, Fall „beide drücken gleichzeitig“ und Verbindungsabbruch | mittel |

### Gegenstände und Handel

| Mechanik | Stand | Foto | Was fehlt bis „voll“ | Aufwand |
|---|---|---|---|---|
| Neuer Gegenstand (Name, Text, Preis) in Inventar, Truhe, Boden | co-op (Foto) | [inv a](lab7-item-inventory-a.png), [inv b](lab7-item-inventory-b.png), [popup b](lab7-item-popup-b.png) | Eigenes Icon, im PoC ist es ein Icon des Spiels | mittel |
| Verkauf über die Versandkiste, zahlt genau einmal | co-op (Foto) | [sell a](lab7-sell-a.png), [sell b](lab7-sell-b.png) | – | – |
| Laden mit eigenem Sortiment | co-op (Foto) | [shop a](lab7-shop-a.png), [shop b](lab7-shop-b.png) | Verkaufsstand als Objekt in der Welt nicht getestet, Sortiment nach Tageswechsel nicht verglichen | klein |
| Rezept | gemessen, co-op (nur Herstellungslogik) | – | Liste im Kochmenü nicht geprüft. Freischaltung gilt je Spieler und wird nicht abgeglichen (Code). | mittel |
| Eigene Werkbank | nur Code | – | Möbel mit eigener Interaktion bauen | mittel |
| Museum für neue Gegenstände | nur Code, eher nein | – | Ersatz: eigene Sammlung als Quest | groß |
| Neue Verzauberung (Infusion) | nur Code | – | Name geht per Datei, die Wirkung muss selbst gebaut werden | groß |

### Welt

| Mechanik | Stand | Foto | Was fehlt bis „voll“ | Aufwand |
|---|---|---|---|---|
| Sammelpflanze, neu je Tag | co-op (Foto) | [vorher a](lab7-forage-before-a.png), [neuer Tag b](lab7-newday-b.png) | Die Liste ersetzt die des Spiels und muss sie daher ganz wiederholen | klein |
| Erzknoten außerhalb der Mine | co-op (Foto) | [ore a](lab7-ore-a.png), [ore b](lab7-ore-b.png) | – | – |
| Monster außerhalb der Mine | co-op (Foto), aber jeder sieht seine eigenen | [monster a](lab7-monster-a.png), [monster b](lab7-monster-b.png) | Gemeinsamer Kampf braucht eigene Abstimmung über den Host | groß |
| Neuer Fisch | solo (Foto) | [fish a](lab7-fish-inventory-a.png), [popup a](lab7-fishitem-popup-a.png) | Echter Fang im Angelspiel nicht versucht, Angelplatz im eigenen Gebiet nicht gebaut | mittel |
| Musik je Ort (Stück aus dem Spiel) | co-op (Foto), Log auf beiden | [music a](lab7-music-a.png), [music b](lab7-music-b.png) | Eigene Musikdatei nicht versucht. Der Musik-Haken wirkt draußen nicht. | mittel |
| Lichtstimmung | geladen, Wirkung nicht sichtbar | [light a](lab7-light-a.png) | Wirkung nachweisen | klein |
| Anbaubare Saat, Bäume, Steine | nur Code | – | Daten und Bilder, Verhalten fest | mittel |
| Insekten | nur Code | – | Je Spieler, kein Abgleich nötig | mittel |
| Wildtiere und Vögel im Gebiet | nur Code | – | Je Spieler, Punkte in der Karte | mittel |
| Wetter nur im Gebiet | nur Code, geht nicht | – | Wetter ist global, das Gebiet erbt es | – |
| Eigene Nutztiere im Gebiet | nur Code, geht nicht | – | Die Herde lebt nur auf dem Hof | – |

## 2. So weit kommen wir

**Sicher, im Labor zu zweit gezeigt:**
- Ein eigenes, begehbares Gebiet mit Name, Tür, Kollision und Kamera, in dem beide Spieler sich sehen. Es übersteht Speichern und Tageswechsel.
- Freischaltung aus dem Hauptspiel über Brief, Quest, Szene und Fakt, nur wenn beide die Erweiterung haben.
- Quest-Ketten mit Etappen wie „reden“ oder „Gegenstände abgeben“ und Gold als Belohnung, bei beiden gleich.
- Eigene Szenen mit Kamera, Laufen, Blende und Text, in denen beide aufeinander warten.
- Eine eigene Figur, die an festen Wegen läuft, mit eigenem Namen redet und Gespräche mit Auswahl führt. Sie zählt Herzen und nimmt einmal am Tag ein Geschenk an.
- Neue Gegenstände, ein eigener Laden, Verkauf, Sammelpflanzen, Erzknoten und ein Musikstück aus dem Spiel je Ort.

**Nur mit Einschränkung:**
- **Aussehen der Figur.** Eigenes Bild und eigenes Porträt gehen (Zweig `spike/ext-sprite`, [FIGUREN-FORMAT.md](FIGUREN-FORMAT.md)). Noch Platzhalter-Zeichnung, nur ein Porträt `neutral` für alle Ausdrücke.
- **Figur in Szenen.** Sie tritt nur als Stellvertreterin auf, also als Dorfbewohnerin des Spiels mit dem Namen der Figur.
- **Herzen.** Sie werden gezählt, haben aber keine Leiste im Beziehungsmenü des Spiels.
- **Fischen, Rezepte, Licht.** Die Teile funktionieren, sind aber nicht durchgespielt. Rezepte werden je Spieler freigeschaltet.
- **Monster.** Jeder kämpft für sich.
- **Eigene Icons, Kacheln und Musikdateien.** Noch nicht importiert, im PoC stehen Teile des Spiels als Ersatz.
- **Karte und Rückweg.** Das Dorf hat einen eigenen Kartenreiter ("Example Village", mit beiden Markern, AP8 Foto 170). Im Testgebiet endet der Rückweg weiter am Sicherheitspunkt.
- **Gleiche Fassung.** Beide brauchen exakt dieselbe Fassung der Erweiterung. Ortsnummern und Gegenstandsnummern verschieben sich sonst, das ist aus dem Code bewertet und nicht live gemessen.
- **Spielstand ohne Mod.** Ein Stand nach der Freischaltung lädt ohne Mod nicht ("Invalid Save", AP6, dokumentiert, nichts repariert).

**Geht nicht (harte Grenzen):**
- **Echte Dorfbewohner.** Die Liste der Dorfbewohner (`NpcId`) ist fest, Wegsuche und Tagespläne liegen im nativen Teil des Spiels. Eigene Figuren haben deshalb keinen freien Tagesablauf durchs Dorf, keine Romanze oder Heirat im Spielsystem, keinen Geburtstag im Kalender und keinen Eintrag im Beziehungsmenü.
- **Wetter nur im Gebiet.** Das Wetter ist im ganzen Spiel eines.
- **Nutztiere im Gebiet.** Die Herde lebt fest auf dem Hof.
- **Musik per Haken draußen.** Der Haken greift nur in der Mine. Musik je Ort geht über die Ortsdatei.

## 3. Was das für die Story heißt

**Frei planbar:**
- Beliebig viele Quests mit Etappen: mit jemandem reden, Gegenstände bringen, eine Szene ansehen. Start per Brief, Gespräch oder nach einer anderen Quest.
- Szenen wie ein Drehbuch mit Kamera, Laufwegen, Ein- und Ausblenden und Text. Beide Spielerinnen erleben sie gemeinsam.
- Neue Figuren mit Namen, Persönlichkeit, Gesprächen mit Antwortauswahl (3 Antworten sind gezeigt), einer Beziehung in Stufen und Lieblingsgeschenken.
- Neue Gegenstände, einen Laden, Dinge zum Sammeln und Abbauen sowie Orte mit eigener Stimmung über Musik aus dem Spiel.
- Ein eigenes Gebiet als Karte, gezeichnet nach [../KARTEN-FORMAT-TILED.md](../KARTEN-FORMAT-TILED.md).

**Besser meiden, oder vorher fragen:**
- Figuren, die frei durchs Dorf ziehen oder je Tag woanders sind. Machbar sind nur feste Plätze oder kurze feste Wege.
- Romanze oder Heirat mit eigenen Figuren.
- Szenen mit mehreren Gesichtsausdrücken der eigenen Figur, solange nur das Porträt `neutral` angebunden ist. Name, Bild, Gehen und Porträt gehen.
- Wetter-Ereignisse nur im Gebiet, zum Beispiel „nur hier schneit es“.
- Tiere zum Halten im Gebiet. Wilde Tiere zum Anschauen sind möglich.
- Story-Pflichtkämpfe, die beide gemeinsam gegen dasselbe Monster bestreiten.
- Stellen, an denen nur eine Spielerin etwas erlebt. Szenen warten immer auf beide, Quests zählen für beide.

## 4. Die 5 wichtigsten nächsten Schritte

1. **Figuren ausbauen.** Das Figurenbild ist gelöst (Zweig `spike/ext-sprite`, Format in [FIGUREN-FORMAT.md](FIGUREN-FORMAT.md)). Offen sind die echte Zeichnung, weitere Porträts (Ausdrücke) und das Anbinden an den Tagesplan der Figuren.
2. **Zusammenbau im echten Gebiet.** Das Schild aus Labor 4 wird zur Tür ins `mt_testgebiet` aus Labor 3, mit Weg B. Figur und Quests aus Labor 2 sowie Laden, Sammelpflanze und Erz aus Labor 7 ziehen von der Stadt ins Gebiet. Danach folgt der Gesamtlauf P1 aus [POC-PLAN.md](POC-PLAN.md).
3. **Gleiche Fassung absichern.** Orte in Mehrspieler-Nachrichten per Name statt Nummer senden, oder beim Beitritt eine Prüfsumme der Orts- und Gegenstandslisten vergleichen. Danach die Mischversion E4 live mit einem Spiel ohne Erweiterung testen.
4. **Spielstand härten.** Speichern und Laden sowie Beitritt mitten in der Quest testen (E1, E2). Dazu die Szene bei getrennten Spielern (E3), den Spielstand ohne Mod (G3) und die Beidatei für den Gebietszustand (W1 bis W3).
5. **Eigene Koop-Mechanik bauen.** Ein Zähler, über den der Host entscheidet (M1, M2), zum Beispiel „gemeinsam reparieren“. Dabei die offenen Lücken mitprüfen: Einblendung „Waiting for…“, Lieblingsgeschenk, Kochmenü, Angelspiel-Fang und Lichtwirkung.

---
Übersprungen: Fotos sind nur stichprobenartig angesehen (talk2, talk5, pos, scene2, q1start, shop), sonst gilt die Angabe der Berichte. Die Zeilen „nur Code“ stammen aus der Recherche, nicht aus Laboren. Risiko: Die Szenen-Figur in Labor 2 ist eine Stellvertreterin. Der Bericht nennt sie „Wanderer as actor“, das ist zu stark formuliert. Zudem sind die Dialog-Fotos nur auf der Seite der sprechenden Spielerin entstanden.
