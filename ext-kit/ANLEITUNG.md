# Anleitung zum Mistria-Together-Baukasten

Mit dem Baukasten baust du eigene Orte, Figuren, Gespräche und Quests für Mistria Together. Du musst dafür nicht programmieren. Du zeichnest in Tiled, du füllst Tabellen aus, und du klickst auf Dateien mit Nummern im Namen.

Diese Anleitung führt dich mit einem einzigen Beispiel durch alles: **Dein erster eigener Ort mit einer Figur, einem Dialog und einer kleinen Aufgabe.** Am Ende steht deine Bäckerin auf deiner Wiese, spricht mit dir und schickt dich los, drei Fasern zu holen.

So liest du sie: Kapitel 0 bis 2 machst du der Reihe nach. Danach kannst du springen. Jedes Kapitel endet mit "So erkennst du, dass es geklappt hat" und "Typische Fehler". Meldungen des Baukastens stehen hier genau so, wie du sie auf dem Bildschirm siehst.

### Studio im Browser

`python werkzeuge/baukasten.py studio <Arbeitsordner>` öffnet den gewählten Arbeitsordner im lokalen Browser. Die Übersicht
zeigt Karten, Gesprächsdateien und Szenen. „Arbeitsordner prüfen“ verwendet die Prüfregeln des Baukastens. Unter „Baustein
anlegen“ legst du einen Eintrag aus einer vorhandenen Vorlage an. „Paket bauen“ legt die gebauten Dateien in `_bau/paket` ab.
Mit „Weitergabe-ZIP erstellen“ kannst du das geprüfte Paket anschließend aus dem Studio herunterladen. Mit Strg+C beendest
du das Studio im Terminal.

Unter „Quelldateien bearbeiten“ öffnest du die Paketbeschreibung, TOML-Tabellen, Dialoge und Szenentexte. „Speichern und
prüfen“ schreibt die Datei und zeigt die Prüfmeldungen an. Wenn du dieselbe Datei inzwischen außerhalb des Studios geändert
hast, bleibt dein Entwurf im Formular. Lade die aktuelle Datei neu, bevor du beide Änderungen zusammenführst.

Inhalt

0. Das Wichtigste vorweg
1. Deinen PC vorbereiten
2. Die ersten 15 Minuten: das Beispiel im Spiel
3. Dein Arbeitsordner
4. Spielinhalte holen und den Katalog benutzen
5. Dein erster Ort in Tiled
6. Türen: hin und zurück
7. Eine Figur
8. Gespräche
9. Eine Quest
10. Prüfen: die Meldungen lesen
11. Im Spiel ausprobieren
12. Weitergeben und vom Partner einbauen
13. Zurückbauen, Spielstände, Notfall
14. Mehr Inhalte zum Nachschlagen
15. Hilfe holen
16. Was der Baukasten nicht kann

Anhang A: Tiled auf Deutsch. Anhang B: Alle Prüfregeln. Anhang C: Alle Tabellenformate und Bedingungen. Anhang D: Figurenbilder im Detail.

---

## Kapitel 0: Das Wichtigste vorweg

**Was du mit dem Baukasten machen kannst**

- Neue Orte zeichnen (draußen und drinnen), mit Türen hin und zurück.
- Figuren anlegen: Aussehen, Tagesplan, Geschenke, Herzen, Gespräche.
- Quests, Briefe, Szenen, Läden, Gegenstände, Fische, Licht, Sammelpflanzen, Erz und Monster aus Spielvorlagen.
- Alles mit einem Doppelklick prüfen, ins Spiel einbauen und als eine Datei (`.zip`) an deine Mitspielerin schicken.

**Was du nicht kannst** (mehr in Kapitel 16)

- Das Spiel selbst verändern. Der Baukasten fügt hinzu, er ändert nichts am Hauptspiel.
- Eigene Bilder für Monster oder eigene Musik. Dafür nimmst du Bilder und Lieder des Spiels.
- Programmcode in eine Erweiterung packen. Eine Erweiterung besteht nur aus Daten.

**Die vier Regeln, die alles sicher machen**

1. Du arbeitest nur in **einem** Ordner: `Meine-Erweiterung`. Alles andere fasst du nicht an.
2. Dein Spielstand wird vor jedem Einbau gesichert. Das Werkzeug löscht nie einen Spielstand.
3. Es wird nichts aus dem Internet geladen. Python und Tiled holst und installierst du selbst.
4. Dateien aus deinem Spiel (Kacheln, Bilder, Kataloge) bleiben auf deinem PC. In die `.zip` für deine Mitspielerin kommen nur deine eigenen Daten.

**Was du brauchst**

- Einen Windows-PC (Linux geht auch, siehe unten) mit dem Spiel Fields of Mistria über Steam.
- Mistria Together in Fassung **5.5.3 oder neuer**, eingerichtet mit dem Setup. Der Baukasten baut die Erweiterung über MOMI ein, das mit Mistria Together kommt.
- Python 3.11 oder neuer (Kapitel 1).
- Tiled, die Karten-Software (Kapitel 1).

**Linux:** Statt der `.bat`-Dateien nimmst du die `.sh`-Dateien mit denselben Nummern, zum Beispiel `1-einrichten.sh`. Alles andere gilt gleich. In dieser Anleitung stehen die Windows-Namen.

**So erkennst du, dass es geklappt hat**
Du weißt, was der Baukasten kann und was nicht, und du weißt, dass dein Spielstand geschützt ist.

**Typische Fehler**

- "Ich will das Hauptspiel ändern." Das geht nicht. Du baust neue Dinge daneben.
- "Ich will mehr als eine Datei weitergeben." Es ist immer genau eine `.zip` (Kapitel 12).

---

## Kapitel 1: Deinen PC vorbereiten

Das machst du **einmal**. Dauer: etwa 15 Minuten, dazu die Downloads.

**1. Baukasten entsperren und entpacken**

1. Klicke die heruntergeladene `.zip` mit der rechten Maustaste an und wähle **Eigenschaften**.
2. Setze unten bei **Sicherheit** den Haken bei **Zulassen** und klicke auf **OK**. Fehlt dieser Haken, siehst du ihn nicht, dann ist die Datei schon in Ordnung.
3. Klicke die `.zip` mit der rechten Maustaste an und wähle **Alle extrahieren**.
4. Als Ziel nimmst du einen **kurzen Pfad ohne Cloud**: `C:\Mistria-Baukasten`. Nicht in OneDrive, Dropbox oder einen anderen Sync-Ordner. Windows verträgt nur etwa 260 Zeichen für den ganzen Pfad, und die Spielinhalte sind tief verschachtelt.

Wenn Windows beim ersten Doppelklick auf eine `.bat` ein blaues Fenster zeigt ("Der Computer wurde durch Windows geschützt"): Klicke auf **Weitere Informationen** und dann auf **Trotzdem ausführen**. Das passiert nur beim ersten Mal. Die Dateien sind kleine Textdateien. Du kannst sie mit einem Rechtsklick und **Bearbeiten** ansehen.

**2. Dateiendungen sichtbar machen**

Im Explorer: **Ansicht** > **Anzeigen** > **Dateinamenerweiterungen**. Dann siehst du `.bat`, `.toml`, `.txt` und `.png` am Ende der Namen. Das brauchst du später, damit du zum Beispiel `figuren.toml` nicht versehentlich als `figuren.toml.txt` speicherst.

**3. Python installieren**

1. Öffne https://www.python.org/downloads/ und lade die aktuelle Fassung 3.11 oder neuer herunter.
2. Starte den Installer. **Wichtig:** Setze auf der ersten Seite den Haken bei **Add python.exe to PATH**. Dann klicke auf **Install Now**.
3. Wenn Windows beim Eintippen von `python` den Microsoft Store öffnet: Das ist nur eine Platzhalter-Verknüpfung. Installiere Python vom Download oben, dann ist sie wirkungslos.

Der Baukasten sucht Python selbst. Du musst nie ein Fenster mit schwarzem Hintergrund öffnen.

**4. Tiled installieren**

Öffne https://www.mapeditor.org/ und lade Tiled herunter (Version 1.11 oder neuer). Installiere es mit den Standardeinstellungen. Tiled ist kostenlos.

Tiled startet auf Deutsch, wenn dein Windows auf Deutsch läuft. In Anhang A stehen die wichtigsten Wörter in beiden Sprachen.

**5. Mistria Together einrichten**

Mistria Together muss mit dem Setup eingerichtet sein, in Fassung 5.5.3 oder neuer. Der Baukasten prüft das gleich in Kapitel 2.

**So erkennst du, dass es geklappt hat**

- Im Ordner `C:\Mistria-Baukasten` siehst du Dateien wie `1-Einrichten.bat`, `3-Pruefen.bat`, `LIES-MICH-ZUERST.txt` und die Ordner `werkzeuge` und `Beispiel-Erweiterung`.
- Python und Tiled stehen im Startmenü.

**Typische Fehler**

- "Python 3.11 oder neuer wurde auf diesem PC nicht gefunden." Du hast Python nicht installiert oder den Haken bei **Add python.exe to PATH** vergessen. Starte den Python-Installer noch einmal, wähle **Modify** und setze den Haken.
- "Tiled wurde nicht gefunden. Installiere Tiled (Download-Seite https://www.mapeditor.org, Version 1.11 oder neuer) und versuche es noch einmal." Installiere Tiled im Standardordner.
- Die Meldung "Der Pfad des Arbeitsordners ist ... Zeichen lang" oder "Dieser Ordner liegt in einem Cloud-Ordner (OneDrive o. Ä.)". Verschiebe den ganzen Baukasten-Ordner (nicht kopieren) nach `C:\Mistria-Baukasten`.

---

## Kapitel 2: Die ersten 15 Minuten: das Beispiel im Spiel

Ziel: Du siehst, dass alles funktioniert, bevor du etwas Eigenes baust. Du baust die mitgelieferte Beispiel-Erweiterung ins Spiel ein.

**1. Einrichten**

Doppelklick auf `1-Einrichten.bat`. Das Werkzeug legt deinen Arbeitsordner `Meine-Erweiterung` an (als Kopie des Beispiels) und prüft deinen PC. So sieht ein guter Lauf aus:

```
[OK] Dein Arbeitsordner 'Meine-Erweiterung' wurde als Kopie des Beispiels angelegt: ...
Prüfe diesen PC
[OK] Python 3.x.y
[OK] Tiled ist installiert.
[OK] Spiel gefunden: ...
[OK] Mistria Together 5.5.3 (nötig ab 5.5.3)
[OK] MOMI ist da.
```

Steht ein Eintrag mit `[FEHLT]` da, lies die Zeile dahinter, sie sagt dir, was zu tun ist (Beispiele unten). Läuft `1-Einrichten.bat` ein zweites Mal, sagt es "[OK] Dein Arbeitsordner 'Meine-Erweiterung' ist schon da (er wird nie überschrieben)."

**2. Spielinhalte holen**

Doppelklick auf `2-Spielinhalte-holen.bat`. Es kopiert Kacheln, Bilder und Kennungslisten aus **deinem** Spiel in deinen Arbeitsordner. Das dauert unter Windows ein paar Minuten und braucht mindestens 1 GB freien Platz. Details in Kapitel 4.

**3. Prüfen**

Doppelklick auf `3-Pruefen.bat`. Beim Beispiel kommt:

```
Die Prüfung ist bestanden. (n Hinweis(e) zur Information.)
```

oder "Alles in Ordnung. Nichts zu reparieren."

**4. Ausprobieren**

1. Beende Fields of Mistria ganz, falls es läuft.
2. Doppelklick auf `4-Ausprobieren.bat`. Du siehst vier Schritte: "1/4  Prüfen und bauen", "2/4  Spielstände sichern", "3/4  In das Spiel einbauen", "4/4  Spiel starten". Am Ende bittet das Werkzeug Steam, das Spiel zu starten.
3. Starte im Spiel ein **neues Spiel mit dem Namen "Test"**. Nimm dafür nie deinen echten Hof (Kapitel 11 erklärt, warum).
4. Öffne die Einstellungen, Reiter **Co-op**, und schalte den Schalter **Extension (test)** ein. Er ist auf Englisch beschriftet, darunter steht "Test only. Off by default.". Wenn er sich nicht einschalten lässt und "Needs the extension package (see the guide)." dort steht, ist die Erweiterung nicht eingebaut. Gehe zurück zu Schritt 2.

Damit ist die Beispiel-Erweiterung im Spiel eingebaut und eingeschaltet. Dein eigener Ort kommt in den Kapiteln 5 bis 9.

**So erkennst du, dass es geklappt hat**

- Nach `4-Ausprobieren.bat` steht im Fenster "[OK] Eingebaut. MOMI hat den Mod übersetzt." und "So erkennst du, dass es geklappt hat: Im Spiel unter Einstellungen > Co-op den Schalter 'Extension (test)' einschalten ...".
- Im Spiel lässt sich der Schalter **Extension (test)** einschalten.

**Typische Fehler**

- "[FEHLT] Mistria Together 5.5.2 (nötig ab 5.5.3)". Der Baukasten braucht Mistria Together 5.5.3 oder neuer; auf 5.5.2 und älter läuft er nicht. Aktualisiere Mistria Together mit dem Setup, dann `1-Einrichten.bat` noch einmal.
- "[FEHLT] MOMI (das Programm, das Mods ins Spiel einbaut) wurde nicht gefunden. Richte zuerst Mistria Together mit Setup ein. Der Baukasten lädt nichts aus dem Internet." Richte Mistria Together mit dem Setup ein.
- "Fields of Mistria läuft noch. Beende das Spiel ganz und versuche es dann noch einmal." Schließe das Spiel, auch im Hintergrund (Task-Manager, falls nötig).
- "Der Einbau hat nicht geklappt: ..." Die Zeile danach nennt den Grund auf Deutsch. Dein Spiel bleibt dabei unverändert, der alte Zustand wird wiederhergestellt. Mehr in Kapitel 11.

---

## Kapitel 3: Dein Arbeitsordner

Alles, was du selbst machst, liegt in `Meine-Erweiterung`. Hier siehst du, was wo hingehört.

| Ordner oder Datei | Was dort liegt |
|---|---|
| `erweiterung.toml` | Wer bin ich: `name`, `praefix` (Vorwort aller Namen) und `home` (Standardort der Tabellen). |
| `tabellen\` | Die Sammelstellen: `figuren.toml`, `tueren.toml`, `laeden.toml`, `welt.toml`, `musik.toml`, `story.toml` (Briefe, Szenen, Brett, Kisten, Quests). |
| `spieldaten\` | Inhalte im Format des Spiels: `items\`, `stores.toml`, `fish.toml`, `lights.toml`, `monsters\`, `object_prototypes\` und Questdateien wie `mt_s1\quests.toml`. |
| `gespraeche\` | Gespräche als Textdateien (`.txt`), mehrere Blöcke je Datei. |
| `szenen\` | Drehbücher von Szenen (`.txt`). |
| `karten\` | Deine Orte als Tiled-Karten (`.tmx`). |
| `kachelsaetze\` | Eigene Kachelbilder (`.png` mit `.tsx`). |
| `bilder\` | Eigene Bilder: `figuren\<name>\` (je 7 PNG), `kartenseiten\`, `gegenstaende\`. |
| `vorlagen\` | Zum Abschreiben: eine Datei je Art von Inhalt, erklärt. Wird nie gebaut. |
| `Baukasten.tiled-project` | Das fertige Tiled-Projekt. Es öffnet sich mit `0-Tiled-oeffnen.bat`. |

Vom Werkzeug erzeugt, nie von dir bearbeitet: `spielinhalte\` (Kapitel 4), `_bau\` (das gebaute Paket), `_weitergabe\` (die `.zip` für deine Mitspielerin), `Sicherungen\` (Kopien deiner Arbeit), `Pruefbericht.txt` und `Werkzeug-Fehler.txt`.

**Die Dateien mit den Nummern** (Doppelklick, im Hauptordner des Baukastens)

| Datei | Wozu |
|---|---|
| `0-Tiled-oeffnen.bat` | Tiled mit deinem Projekt öffnen |
| `1-Einrichten.bat` | PC prüfen, Arbeitsordner anlegen |
| `2-Spielinhalte-holen.bat` | Kacheln, Katalog, Listen aus deinem Spiel holen |
| `3-Pruefen.bat` | Prüfen, in Deutsch |
| `4-Ausprobieren.bat` | Bauen, ins Spiel einbauen, Spiel starten |
| `5-Weitergeben.bat` | Die `.zip` für deine Mitspielerin packen |
| `6-Erweiterung-entfernen.bat` | Die Erweiterung aus dem Spiel nehmen |
| `7-Neu-anlegen.bat` | Neue Figur, Quest, Ort ... aus einer Vorlage anlegen |
| `8-Fehlerbericht.bat` | Protokolle zum Verschicken packen |
| `9-Spielstaende.bat` | Gesicherte Spielstände zeigen und zurückspielen |
| `Erweiterung-vom-Partner-einbauen.bat` | Eine `.zip` von deiner Mitspielerin einbauen |

**Name, Vorwort, Standardort**

Öffne `erweiterung.toml` mit dem Windows-Editor (Rechtsklick, **Öffnen mit**, **Editor**). Dort steht:

```
name = "slice1"
praefix = "mt_s1_"
home = "zz_mt_dorf"
```

- `name`: der Name deiner Erweiterung (a-z, 0-9, `_`).
- `praefix`: das Vorwort. Jeder Name, den du vergibst (Karte, Quest, Gespräch, Gegenstand), beginnt damit. So kollidiert nichts mit dem Spiel. Es besteht aus Kleinbuchstaben und Ziffern in Wörtern, getrennt und beendet durch Unterstriche, hat mindestens 4 Zeichen (mit dem Unterstrich) und beginnt nicht mit einem Wort, das das Spiel selbst benutzt (zum Beispiel `adeline_`, `gold_`, `farm_`). Eine Quest, die nicht mit deinem Vorwort beginnt, startet die Erweiterung nicht.
- `home`: der Ort, an dem Tabellen standardmäßig spielen.

**Lass alle drei beim ersten Mal so.** Das Beispiel benutzt sie. Wenn du `praefix` änderst, stimmen die Namen der Beispiel-Gespräche nicht mehr, und die Prüfung meldet sie.

**Wie du Dateien bearbeitest**

- `.toml`, `.txt` und `.tmx`: Rechtsklick, **Öffnen mit**, **Editor**. Speichere immer als **UTF-8** (im Editor: **Speichern unter**, unten bei **Codierung** UTF-8). Sonst kommen Umlaute falsch an. Das Werkzeug meldet es.
- `.tmx`: öffnest du nicht im Editor, sondern in Tiled (Kapitel 5).
- Bilder (`.png`): jedes Zeichenprogramm, das PNG mit Transparenz kann.

**So erkennst du, dass es geklappt hat**
Du findest alle Dateien aus der Tabelle und weißt, wo etwas hingehört.

**Typische Fehler**

- "Die Datei erweiterung.toml fehlt. ..." (Regel R01) Du hast sie versehentlich verschoben oder gelöscht. Kopiere sie aus `Beispiel-Erweiterung`.
- "Das Vorwort '...' ist nicht erlaubt. ..." (R01) Nimm den Namen deines Dorfes, zum Beispiel mein_dorf_. Das Spiel nimmt Wörter wie `adeline_` oder `gold_` für eigene Fakten und Quests, die Erweiterung darf sie nicht treffen.
- "Die Datei ... ist nicht als UTF-8 gespeichert." (R28) Speichere sie im Editor mit der Codierung UTF-8 neu.

---

## Kapitel 4: Spielinhalte holen und den Katalog benutzen

**Wozu:** Deine Karten brauchen Kacheln des Spiels, und deine Tabellen brauchen die Kennungen (IDs) von Gegenständen, Orten und Figuren des Spiels. Das Werkzeug holt beides aus **deiner** Installation. Es lädt nichts aus dem Internet.

**So geht es:** Doppelklick auf `2-Spielinhalte-holen.bat`. Das Werkzeug liest die Spieldatei (`assets.bak.zip`, sonst `assets.zip`) und legt in `Meine-Erweiterung\spielinhalte\` ab:

| Ordner | Inhalt |
|---|---|
| `tiled\` | Kachelsätze (`.tsx`), Spielkarten und Objektvorlagen des Spiels. Tiled zeigt sie dir. |
| `animations\` | Die Bilder dazu. |
| `ids\` | Listen aller Kennungen, eine je Zeile: `items.txt`, `orte.txt`, `npcs.txt`, `quests.txt`, `punkte-<ort>.txt` (Punkte jedes Ortes), `lieder.txt`, `fische.txt`, `monster.txt` ... Damit prüft `3-Pruefen`, ob ein Name im Spiel existiert. |
| `katalog\` | `index.html`: Gegenstände, Figuren, Orte, Objekte und Kachelsätze mit Bild und Kennung. Figuren zeigen sich von vorn mit Porträt, Orte mit einer groben Farbvorschau (ein Pixel je Kachel). Die Vorschauen werden hier auf deinem PC erzeugt und gehören nie in eine Erweiterung. |
| `stand.txt` | Version des Spiels, aus der es stammt. |

**Katalog öffnen:** Doppelklick auf `spielinhalte\katalog\index.html`, er öffnet sich im Browser. Suche dort zum Beispiel nach "fiber". Kopiere die Kennung, die dort steht (hier `fiber`), in deine Tabelle. Schreibe Kennungen immer genau so.

**Wichtig**

- Dieser Ordner **bleibt auf deinem PC**. Er geht nie in die `.zip` für deine Mitspielerin und nie in ein Archiv des Baukastens. Dort stehen nur Namen, jede Spielerin benutzt ihre eigenen Spieldateien.
- Du darfst den Ordner jederzeit löschen. `2-Spielinhalte-holen.bat` legt ihn neu an. **Ändere darin nichts:** Beim nächsten Holen wird der Ordner ersetzt, der vorige Stand bleibt einmal als `spielinhalte.alt` liegen. Ein Ordner `spielinhalte`, den das Werkzeug nicht angelegt hat, wird nie überschrieben (das Holen bricht dann ab).
- Nach einem Update von Fields of Mistria führst du `2-Spielinhalte-holen.bat` noch einmal aus. Sonst meldet die Prüfung "Das Spiel wurde aktualisiert, die geholten Spielinhalte sind von der alten Fassung." (Regel R05, nur ein Hinweis).

**So erkennst du, dass es geklappt hat**

Am Ende steht ungefähr:

```
[OK] 1367 Tiled-Dateien und 39672 Bilder entpackt (141 MB).
Listen und Katalog bauen ...
[OK] Fertig in ... Sekunden: 616 Kachelsätze, 1938 Objekte, 2733 Gegenstände, 224 Spielkarten, 39672 Bilder.
Öffne katalog\index.html im Browser, um nach Kennungen zu suchen.
```

Die Zahlen hängen von deiner Spielversion ab.

**Typische Fehler**

- "[ACHTUNG] 1 Bild(er), das(die) das Spiel selbst nicht mitliefert, durch durchsichtige ersetzt: ..." Das ist in Ordnung. Das Spiel selbst liefert dieses Bild nicht mit.
- Die Meldung, dass zu wenig Platz frei ist. Das Werkzeug braucht mindestens 1 GB. Schaffe Platz und starte neu.
- Die Spieldatei wird nicht gefunden. Starte `1-Einrichten.bat` und lies die Zeile "Spiel gefunden" oder "[FEHLT] ...".
- "Die Spielinhalte fehlen. Kennungen, Kachelsätze und Bilder des Spiels werden deshalb nicht geprüft." (R05) Du hast `2-Spielinhalte-holen.bat` noch nicht ausgeführt.

---

## Kapitel 5: Dein erster Ort in Tiled

**Ziel:** Eine neue Karte `wiese`, auf der später deine Bäckerin steht.

**1. Karte aus der Vorlage anlegen**

1. Doppelklick auf `7-Neu-anlegen.bat`. Das Fenster zeigt die Liste der Arten.
2. Bei "Was soll neu angelegt werden (zum Beispiel figur)" tippst du `ort-aussen` und drückst Enter.
3. Bei "Name (nur a-z, 0-9 und _, zum Beispiel baecker)" tippst du `wiese` und drückst Enter. Das Vorwort setzt das Werkzeug selbst davor.

Das Werkzeug meldet:

```
[OK] Karte 'mt_s1_wiese' angelegt: karten\mt_s1_wiese.tmx. Doppelklick auf 0-Tiled-oeffnen, dann die Karte öffnen und zeichnen.
```

Die Karte ist 40 mal 30 Kacheln groß. Für einen Raum drinnen nimmst du `ort-innen`.

Starte nie in Tiled mit **Neue Karte**. Die Vorlage hat die richtigen Ebenen und Einstellungen.

**2. Tiled öffnen**

Doppelklick auf `0-Tiled-oeffnen.bat`. Tiled öffnet dein Projekt. Falls nicht: Starte Tiled selbst und wähle **Datei** > **Datei oder Projekt öffnen...** und dann `Meine-Erweiterung\Baukasten.tiled-project`. Ein Doppelklick auf die Projektdatei im Explorer geht bei manchen PCs nicht, der Weg über das Menü geht immer.

Links im Projekt-Fenster siehst du die Ordner `karten`, `kachelsaetze`, `vorlagen` und `spielinhalte/tiled`. Öffne `karten\mt_s1_wiese.tmx` per Doppelklick.

**3. Kacheln malen**

Rechts sind die Fenster **Ebenen**, **Eigenschaften** und **Kachelsätze**. Die Vorlage hat diese Kachelebenen:

| Ebene | Wozu |
|---|---|
| `Boden` | Der Boden. **Jedes Feld muss gefüllt sein**, sonst meldet die Prüfung eine Lücke (R07). |
| `Boden 2`, `Boden 3` | Weitere Bodenschichten, zum Beispiel Wege über Gras. Die Vorlage hat sie noch nicht: Lege in Tiled eine neue Kachelebene mit genau diesem Namen an (Menü Ebene, Neu, Kachelebene), sie wird beim Bauen übernommen. |
| `Deko unten` | Dinge am Boden, Blumen, Steine. |
| `Über der Figur` | Dinge, hinter denen die Figur verschwindet, zum Beispiel Baumkronen. |
| `Sperrfläche` | Hier dürfen Figuren nicht laufen. Du siehst es als rote Marke. |

So malst du:

1. Klicke in **Ebenen** auf `Boden`.
2. Im Fenster **Kachelsätze** liegt schon der Kachelsatz `tile_main_exteriors_spring` des Spiels (Wiese, Wege, Wasser, Bäume). Klicke eine Kachel an.
   Brauchst du einen anderen Kachelsatz des Spiels: Wähle im Menü **Karte** den Eintrag **Externes Tileset hinzufügen...** und dann eine `.tsx`-Datei aus `spielinhalte\tiled\tile_sets`. Der Katalog (Kapitel 4) hilft dir beim Suchen. Das geht erst, nachdem du `2-Spielinhalte-holen.bat` ausgeführt hast.
3. Wähle das Werkzeug **Stempel** (die Taste B) und male auf die Karte. Mit dem **Radiergummi** (E) löschst du.
4. Auf der Ebene `Sperrfläche` malst du die rote Marke überall dort, wo man nicht gehen soll: Karterand, Teich, Hausmauern. Lass an der Tür eine Lücke (Kapitel 6).
5. Speichere mit **Strg+S**.

Pro Ebene nimmst du **nur einen Kachelsatz**. Mehrere meldet die Prüfung.

**4. Karteneigenschaften (Klasse Ort)**

Klicke im Menü auf **Karte** und wähle **Karteneigenschaften**. Rechts im Fenster **Eigenschaften** steht die Klasse **Ort**. Die wichtigsten Felder:

| Feld | Bedeutung |
|---|---|
| `anzeigename` | Der Name, der beim Betreten oben im Bild erscheint. |
| `draussen` | An: Wetter und Tageslicht wie draußen. Aus: wie ein Innenraum. |
| `kartenseite` | `eigene`: eigene Seite im Kartenmenü. Sonst der Name einer anderen Karte. |
| `musik` | Ein Lied des Spiels, Name aus `spielinhalte\ids\lieder.txt`. |
| `kaefer`, `voegel_min`, `voegel_max`, `kraeuter` | Zufallsdekoration und Sammelpflanzen. |

Setze `anzeigename` auf zum Beispiel `Meine Wiese`.

**5. Startpunkt**

In der Vorlage steht schon ein **Startpunkt** auf der Karte. Es muss genau einer sein. Ziehe ihn mit dem Werkzeug **Objekte auswählen** (die Taste S) auf ein freies Feld nahe dem Eingang.

**6. Punkte setzen** (hier brauchst du sie für die Bäckerin)

Ein **Punkt** ist eine benannte Stelle der Karte. Figuren, Szenen und Läden verweisen mit dem Namen auf einen Punkt.

1. Klicke in **Ebenen** auf die Objektebene `Punkte`.
2. Wähle das Werkzeug **Punkt einfügen** (die Taste I) und klicke auf die Stelle, an der die Bäckerin morgens steht.
3. Das neue Objekt ist markiert. Trage im Fenster **Eigenschaften** bei **Name** `figur_baeckerin_haus` ein und stelle bei **Klasse** `Punkt` ein.
4. Mache das Gleiche mit einem zweiten Punkt, ein Stück entfernt, und nenne ihn `figur_baeckerin_platz`.
5. Speichere mit **Strg+S**.

Schneller geht es, wenn du in Tiled das Werkzeug **Vorlage einfügen** mit einer Vorlage aus `vorlagen\objekte\punkt.tx` benutzt. Dann ist die Klasse schon gesetzt.

Namen von Objekten sind in einer Karte **einmalig**. Sonst meldet die Prüfung (R12) "Der Name '...' kommt in der Karte mehrfach vor."

**So erkennst du, dass es geklappt hat**

- Die Karte lässt sich in Tiled öffnen, speichern, und `3-Pruefen.bat` meldet nichts zu `mt_s1_wiese`, was auf den Boden, den Startpunkt oder den Kachelsatz zielt. (Fehlende Türen und Verweise folgen in den nächsten Kapiteln.)

**Typische Fehler**

- "Die Ebene 'Boden' fehlt." oder Lücken in `Boden` (R07). Male jedes Feld der Ebene `Boden`.
- "Es gibt keinen Startpunkt." oder "Es gibt 2 Startpunkte." (R08) Setze genau ein Objekt der Klasse `Startpunkt` mit dem Namen `start`.
- "Der Kachelsatz '...' ist nicht geholt. Doppelklick auf '2-Spielinhalte-holen', dann noch einmal." (R13) Hole die Spielinhalte (Kapitel 4).
- Eine Ebene benutzt mehrere Kachelsätze (R14). Eine Ebene, ein Kachelsatz.
- "Die Karte lässt sich nicht lesen (...)." (R06) Du hast die Karte nicht in Tiled gespeichert oder im Editor beschädigt. Öffne eine Sicherung aus `Sicherungen\` (Kapitel 13) oder lege die Karte neu aus der Vorlage an.
- Tiled meldet, dass die Datei außerhalb geändert wurde. Klicke auf **Neu laden**.

---

## Kapitel 6: Türen: hin und zurück

Jeder Ort braucht einen Weg hinein und einen Weg zurück. Hier baust du beide: einen Torbogen im Hauptort `town` des Spiels, der auf deine Wiese führt, und eine Tür auf der Wiese zurück.

**Eine Tür hat zwei Teile:** den Eingang und die Rückkehr.

**1. Die Tür auf der Wiese zurück nach `town` (in Tiled)**

1. Öffne `karten\mt_s1_wiese.tmx`.
2. Lass am linken Kartenrand in der Ebene `Sperrfläche` eine Lücke von drei bis vier Kacheln (radiere die rote Marke dort weg).
3. Klicke in **Ebenen** auf die Objektebene `Türen`.
4. Wähle das Werkzeug **Rechteck einfügen** (die Taste R) und ziehe ein schmales Rechteck über die Lücke, am äußersten Kartenrand.
5. Trage im Fenster **Eigenschaften** ein: **Name** `tuer_stadt`, **Klasse** `Tür`.
6. Setze bei der Klasse **Tür** die Eigenschaft `ziel` auf `town`. `blick` ist die Richtung, in die man die Karte verlässt. Am **linken** Rand ist das `links`. (Am rechten `rechts`, oben `oben`, unten `unten`.)
7. Speichere mit **Strg+S**.

Die Auswahlliste bei `ziel` kennt alle Orte, die `3-Pruefen` bisher kennt. Fehlt ein Ort in der Liste: Führe `3-Pruefen.bat` aus, schließe **Tiled ganz** und öffne es neu. Das Werkzeug meldet "Die Auswahlliste der Orte in Tiled wurde aktualisiert. Wenn Tiled offen ist: einmal schließen und neu öffnen, dann steht die Liste in der Tür-Eigenschaft 'ziel'."

`blick` hat zuerst den Wert `bitte_waehlen`. Das ist Absicht: Die Prüfung meldet es, bis du eine Richtung wählst.

**2. Der Eingang in `town` (in einer Tabelle)**

Das Hauptspiel kannst du nicht in Tiled öffnen und verändern. Darum hängst du deinen Eingang als Tabelle an einen Punkt des Spiels.

1. Öffne `tabellen\tueren.toml` im Editor.
2. Suche in `spielinhalte\ids\punkte-town.txt` einen Punkt, an dem dein Torbogen stehen soll, zum Beispiel `north_east_routine_entrance` (ein Zugang am Rand des Ortes). Die Datei listet alle Punkte von `town`.
3. Hänge ans Ende von `tueren.toml` an:

```toml
[wiese_tor]
	ort = "town"
	punkt = "north_east_routine_entrance"
	dx = 0
	dy = 0
	ziel = "mt_s1_wiese"
	richtung = "right"
	ankunft = "links"
	breite = 2
	hoehe = 2
	bild_zu = "spr_decor_moon_gate_v1_spring"
```

- `ort`, `punkt`, `dx`, `dy`: wo der Eingang im Spiel steht. `dx` und `dy` verschieben ihn in Pixeln.
- `ziel`: dein neuer Ort.
- `richtung`: wohin die Figur beim Ankommen schaut: `up`, `down`, `left`, `right`.
- `ankunft`: wo sie steht, wenn sie von deiner Wiese zurückkommt: `rechts`, `links`, `oben`, `unten`.
- `breite`, `hoehe`: Größe des Durchgangs in 16-Pixel-Schritten.
- `bild_zu`: das Bild des Torbogens, damit man ihn sieht. Es ist ein Bild des Spiels. Ohne diese Zeile ist die Tür unsichtbar.
- Ohne `offen = ...` ist der Weg immer offen. `offen = { fakt = "..." }` öffnet ihn erst, wenn etwas geschehen ist (so macht es das Beispiel mit dem Tor `tor`).

**Lass den Beispiel-Eintrag `[tor]` stehen** und benutze für deinen Eintrag einen **anderen Punkt**. Zwei Türen am gleichen Punkt stören sich.

Ob dein Torbogen genau da steht, wo du ihn willst, siehst du erst im Spiel. Verschiebe ihn dann mit `dx` und `dy` und baue neu.

**Wer ist wer**

| Wo | Was | Wie |
|---|---|---|
| Tiled, Objektebene `Türen` | Tür zwischen **deinen** Orten oder von dort zurück ins Spiel | Klasse `Tür`, Eigenschaften `ziel` und `blick` |
| `tabellen\tueren.toml` | Tür **am Hauptspiel** und Tore mit Bild, die sich öffnen | Tabelle `[name]` wie oben |

**So erkennst du, dass es geklappt hat**

- `3-Pruefen.bat` meldet keine Türfehler (R10, R16).
- Im Spiel (Kapitel 11): Du stehst in `town`, siehst den Torbogen, gehst hindurch und stehst auf deiner Wiese. Du gehst durch die Tür links zurück und stehst wieder am Torbogen.

**Typische Fehler**

- "Die Tür 'tuer_stadt' hat noch kein Ziel." (R10) Wähle bei `ziel` einen Ort.
- "Die Tür 'tuer_stadt' hat noch keine Blickrichtung." (R10) Wähle bei `blick` eine Richtung.
- "Die Tür '...' führt nach '...'. Diesen Ort gibt es nicht." (R16) Der Name bei `ziel` stimmt nicht. Schreibe den Ort so, wie er in `ids\orte.txt` oder `karten\` steht.
- "Von '...' führt eine Tür nach '...', aber in '...' gibt es keine Tür zurück." (R11, nur ein Hinweis.) Setze in der anderen Karte oder in `tueren.toml` eine Tür zurück.
- "Tür '...': Das Ziel '...' gibt es nicht." (R16) Der Eintrag in `tueren.toml` führt nach einem Ort, den es nicht gibt.
- Die Figur landet im Spiel in einer Wand. `blick` stimmt nicht mit dem Kartenrand überein. Am linken Rand `links`, am rechten `rechts`.

---

## Kapitel 7: Eine Figur

**Ziel:** Die Bäckerin steht morgens an ihrem Haus, geht tagsüber zum Platz und abends wieder heim. Sie hat Herzen, nimmt Geschenke an und hat Gespräche.

**1. Anlegen**

1. Doppelklick auf `7-Neu-anlegen.bat`.
2. Bei der Art tippst du `figur`, beim Namen `baeckerin`.

Das Werkzeug legt an und meldet:

```
[OK] Figur 'baeckerin' angelegt: Tabelle, 7 Platzhalter-Bilder (bilder\figuren\mt_s1_baeckerin), 3 Gespräche (mt_s1_baeckerin.txt).
Als Nächstes in Tiled in der Karte 'zz_mt_dorf' zwei Punkte setzen: 'figur_baeckerin_haus' und 'figur_baeckerin_platz' (Klasse Punkt).
```

**Achtung:** Das Werkzeug nennt hier die Karte `zz_mt_dorf`. Das ist der Standardort `home` aus `erweiterung.toml`. Du hast deine Punkte aber auf der `wiese` gesetzt (Kapitel 5). Darum sagst du der Figur, wo sie wohnt, im nächsten Schritt.

**2. Die Tabelle**

Öffne `tabellen\figuren.toml`. Ganz oben steht die Liste `ids`, in die das Werkzeug `"baeckerin"` eingetragen hat. Weiter unten steht ein Abschnitt `[baeckerin]`. Ändere ihn:

```toml
[baeckerin]
name = "Bäckerin"
sprite = "mt_s1_baeckerin"
ort = "mt_s1_wiese"
plan = [{ ab = 6, punkt = "figur_baeckerin_haus", innen = true }, { ab = 9, punkt = "figur_baeckerin_platz" }, { ab = 20, punkt = "figur_baeckerin_haus", innen = true }]
geliebt = ["ore_copper"]
gemocht = ["basic_wood"]
ungeliebt = ["daffodil"]
```

- `name`: der Name, den man im Spiel sieht.
- `sprite`: der Name der Bilder (Schritt 3). Lass ihn so.
- `ort`: **neu**, deine Karte. Ohne diese Zeile sucht das Werkzeug die Punkte im Standardort `home`.
- `plan`: der Tagesplan. `ab` ist die volle Stunde der Spieluhr (6 = 6:00), `punkt` ein Punkt deiner Karte (Klasse `Punkt`), `innen = true` heißt, dass sie im Haus verschwindet, sobald sie dort ist. Die Einträge stehen nach Uhrzeit sortiert.
- `geliebt`, `gemocht`, `ungeliebt`: Geschenke. Geliebt +30, gemocht +20, anderes +10, ungeliebt +0 Punkte. 10 Punkte sind ein Herz. Die Kennungen holst du aus dem Katalog (Kapitel 4).

Zwei Zeilen, die du nur bei Bedarf einfügst:

- `herzen = false`: nur Plaudern, keine Herzen und keine Geschenke.
- `standard = "mt_s1_..."`: das Gespräch, das sie sagt, wenn keine Regel und keine Herzstufe passt.

- `text_herzen = "Placeholder: ..."` (steht oben in der Beispiel-`figuren.toml`): Das ist der Text, der im Spiel beim Gespräch die Herzen anzeigt. "Placeholder:" kennzeichnet nur das Beispiel. Streiche das Wort in deiner Erweiterung, sonst steht es auch im Spiel.

Die ausführliche Erklärung steht oben in `figuren.toml` im Kommentar und in `vorlagen\figur.toml`.

**3. Das Aussehen**

Das Werkzeug hat sieben Platzhalter-Bilder angelegt, damit du sofort testen kannst. Sie liegen in `bilder\figuren\mt_s1_baeckerin\`:

| Datei | Größe | Bilder |
|---|---|---|
| `spr_npc_mt_s1_baeckerin_idle_south.png` | 80 x 80 | 1 (Stehen, zum Betrachter) |
| `spr_npc_mt_s1_baeckerin_idle_north.png` | 80 x 80 | 1 (Stehen, vom Betrachter weg) |
| `spr_npc_mt_s1_baeckerin_idle_east.png` | 80 x 80 | 1 (Stehen, nach rechts) |
| `spr_npc_mt_s1_baeckerin_walk_south.png` | 320 x 80 | 4 nebeneinander (Gehen) |
| `spr_npc_mt_s1_baeckerin_walk_north.png` | 320 x 80 | 4 nebeneinander |
| `spr_npc_mt_s1_baeckerin_walk_east.png` | 320 x 80 | 4 nebeneinander |
| `spr_portrait_mt_s1_baeckerin_neutral.png` | 592 x 180 | 2 nebeneinander (Porträt, Mund zu und offen) |

Wenn du eigene Bilder zeichnest, ersetzt du diese Dateien und behältst die **Namen und Größen**. Dazu die Regeln:

- Nach **links** gibt es keine Datei. Das Spiel spiegelt `east`. Zeichne also keine Seite, die gespiegelt falsch aussieht.
- Der **Fußpunkt** liegt in jedem Bild bei x = 40 und y = 54: Die Sohlen enden in Zeile 54, die Figur steht in der Mitte (Spalte 40). Die Figur selbst ist deutlich kleiner als das Bild. Gemessen an den 34 Dorfbewohnern des Spiels: meist 28 bis 30 Pixel hoch (Kopf bis Sohle) und etwa 18 Pixel breit, ganz kleine 17, die größten 33. Adeline ist 29 Pixel hoch. Die Beispielfiguren sind 31 Pixel hoch. Zeichne deine Figur nicht deutlich größer, sonst überragt sie Türen und Möbel.
- Die Bilder sind RGBA mit 8 Bit. Jedes Pixel ist **ganz durchsichtig oder ganz deckend**. Keine Verläufe, kein weiches Radieren. Halbdurchsichtige Pixel meldet die Prüfung.
- Das Porträt ist ein Streifen mit zwei Bildern zu je 296 x 180. Kopf und Schultern etwas kleiner und unten bündig sehen im Spiel besser aus.
- Das Werkzeug legt die nötigen Begleitdateien selbst an. Du kopierst nur PNG-Dateien.

Ein einziges Porträt gilt für alle Stimmungen. Die Stimme ist nicht die der Figur.

**4. Ein Geschenk-Gespräch**

Geschenk-Antworten sind Gespräche mit festen Namen, die für alle Figuren gelten. Sie heißen `mt_s1_gift_loved`, `mt_s1_gift_liked`, `mt_s1_gift_disliked` und `mt_s1_gift_neutral`. Wenn sie fehlen, füllt das Werkzeug sie mit "(noch kein Text)" und sagt es dir (Kapitel 8). Im Beispiel stehen sie schon in `gespraeche\mt_s1_figuren.txt`.

**So erkennst du, dass es geklappt hat**

- `3-Pruefen.bat` meldet zur Bäckerin keinen Fehler zu Punkten (R15) und Orten (R16).
- Im Spiel (Kapitel 11): Auf der Wiese steht die Bäckerin um 9 Uhr an `figur_baeckerin_platz`. Um 20 Uhr geht sie ins Haus.

**Typische Fehler**

- "Den Punkt 'figur_baeckerin_haus' gibt es in der Karte 'zz_mt_dorf' nicht." (R15) mit "So geht es weiter: Setze in Tiled ein Objekt der Klasse 'Punkt' mit diesem Namen oder ändere den Namen in der Tabelle." Du hast die Zeile `ort = "mt_s1_wiese"` vergessen. Oder die Punkte sind auf einer anderen Karte.
- "In 'ids' steht 'baeckerin', aber es gibt keine Tabelle [baeckerin] für diese Figur." (R35) Der Abschnitt `[baeckerin]` fehlt oder heißt anders.
- "Das Bild ist ... x ... Pixel groß, es muss 80 x 80 sein." (R18) Deine Zeichnung hat die falsche Größe. Die Zahlen stehen in der Tabelle oben.
- Figuren-Bilder fehlen (R17). Hat die Figur noch gar keine eigenen Bilder, ist das nur ein Hinweis: Im Spiel steht eine Ersatzfigur. Fehlen nur einige, ist es ein Fehler: Alle sieben Dateien müssen da sein, mit genau diesen Namen.
- "Dieses Bild stammt aus dem Spiel (gleicher Bildinhalt wie ein Bild des Spiels, auch wenn es neu gespeichert wurde). ..." (R26) Du hast ein Bild aus dem Spiel kopiert, auch eine neu gespeicherte Kopie fällt auf. Zeichne ein eigenes.
- Halbdurchsichtige Pixel (R27) Radiere sie hart oder fülle sie ganz. Die Meldung nennt das Bild.
- Du hast den Abschnitt `[baeckerin]` doppelt. Das Werkzeug legt nie doppelt an: Es meldet "Die Figur 'baeckerin' gibt es schon in tabellen\figuren.toml." und tut nichts.

---

## Kapitel 8: Gespräche

Gespräche sind Textdateien im Ordner `gespraeche\`. Pro Block ein Gespräch.

**So sieht ein Gespräch aus**

```
[gespraech mt_s1_kuchen_bitte]
sprecher: adeline
(happy) Schön, dass du da bist! Meine Schachteln müssen verschnürt werden.
(neutral) Bringst du mir 3 Fasern?
Antwort: Gern, bis gleich. -> (happy) Danke dir!
Antwort: Was ist Faser? -> (think) Das wächst im Gras. Schneide es mit der Sichel.
```

- `[gespraech name]`: der Name des Gesprächs, beginnt mit deinem Vorwort (`mt_s1_`).
- `sprecher:`: wer spricht. Das muss eine **Figur des Spiels** sein (zum Beispiel `adeline`): Das Spiel zeigt dann ihren Namen und ihr Porträt. Eine Figur von dir (hier `baeckerin`) kennt der Sprecher-Befehl des Spiels nicht, das Spiel bricht ab; die Prüfung meldet es als Fehler (R38). Lass die Zeile bei deinen eigenen Figuren weg: Ihr Gespräch gehört schon zu ihr.
- `(stimmung) Text`: eine Zeile, die gesprochen wird. Mehrere Zeilen werden nacheinander gesprochen. Erprobte Stimmungen: `neutral`, `happy`, `think`. Andere zeigen kein Porträt (Hinweis R21).
- `Antwort: Frage -> (stimmung) Antwort`: dem Spieler wird eine Wahl angeboten. **Höchstens drei** Antworten, und sie stehen **am Ende** des Blocks (danach keine Textzeile mehr).
- Texte in [Eckigen Klammern] setzt das Spiel ein, zum Beispiel `[Ari]` für den Namen der Spielfigur.

**Die Gespräche einer Figur**

`7-Neu-anlegen figur` hat in `gespraeche\mt_s1_baeckerin.txt` drei Gespräche angelegt:

| Name | Wann |
|---|---|
| `mt_s1_baeckerin_talk_h0` | Kein oder wenig Herzen |
| `mt_s1_baeckerin_talk_h2` | Ab 2 Herzen (20 Punkte) |
| `mt_s1_baeckerin_talk_h4` | Ab 4 Herzen (40 Punkte) |

Sie heißen immer `<vorwort><figur>_talk_<stufe>`. Schreibe die Texte um. Die Platzhalter ("Platzhalter") siehst du später im Spiel, wenn du sie nicht änderst.

**Ein einzelnes Gespräch anlegen**

`7-Neu-anlegen.bat`, Art `gespraech`, Name zum Beispiel `hallo`: Es legt `gespraeche\mt_s1_hallo.txt` an. Meldung: "[OK] Gespräch 'mt_s1_hallo' angelegt: gespraeche\mt_s1_hallo.txt".

**Dein Beispiel:** Hänge an `gespraeche\mt_s1_baeckerin.txt` die zwei Gespräche der Quest an (Kapitel 9):

```
[gespraech mt_s1_kuchen_bitte]
(happy) Schön, dass du da bist! Meine Schachteln müssen verschnürt werden.
(neutral) Bringst du mir 3 Fasern?

[gespraech mt_s1_kuchen_danke]
(happy) Genau das habe ich gebraucht. Danke dir!
```

**So erkennst du, dass es geklappt hat**

- `3-Pruefen.bat` meldet kein "Das Gespräch '...' fehlt." (R19).
- Im Spiel sprichst du die Figur an, und der Text erscheint.

**Typische Fehler**

- "Das Gespräch '...' fehlt. Es wird mit dem Text '(noch kein Text)' gefüllt, damit du ausprobieren kannst." (R19, nur ein Hinweis.) Schreibe es in `gespraeche\` (Block `[gespraech ...]`).
- "Das Gespräch '...' beginnt nicht mit deinem Vorwort 'mt_s1_'." (R29, Hinweis.) Das kann mit Namen des Spiels kollidieren.
- "Die Stimmung '...' im Gespräch '...' ist nicht erprobt (erprobt: neutral, happy, think). Das Spiel zeigt sonst kein Porträt." (R21, Hinweis.)
- Ein Gespräch ist nicht lesbar (R21 als Fehler) mit Datei und Zeile. Öffne die Datei im Editor und gehe zu dieser Zeile.
- "'...' hat mehr als 3 Antworten, das Spiel zeigt höchstens 3." Streiche eine Antwort.
- "Nach 'Antwort:' darf keine weitere Textzeile mehr kommen. Antworten gehören ans Ende des Gesprächs." Setze die Antwortzeilen ans Ende des Blocks.
- "Eine Antwort sieht so aus: Antwort: Was die Spielerin sagt -> (happy) Was die Figur erwidert" Der Pfeil `->` und die Stimmung in Klammern fehlen.

---

## Kapitel 9: Eine Quest

**Ziel:** Die Bäckerin schickt dich los, drei Fasern zu holen. Du bringst sie ihr. Du bekommst 100 Gold.

Eine Quest ist eine Aufgabe mit Stufen. Sie braucht zwei Dinge: den Quest-Eintrag und einen **Start**, also etwas, das sie auslöst.

**1. Anlegen**

`7-Neu-anlegen.bat`, Art `quest`, Name `kuchen`. Meldung:

```
[OK] Quest 'mt_s1_kuchen' angelegt (zwei Stufen). Starten kann sie ein Brief, ein Gespräch oder das Brett (siehe vorlagen\quest.toml). 3-Pruefen sagt dir, wenn nichts sie startet.
```

Das Werkzeug hat in `spieldaten\mt_s1\quests.toml` einen Eintrag angehängt. Öffne die Datei und ersetze ihn durch:

```toml
[mt_s1_kuchen]
	name = "Fasern für die Bäckerin"
	npc_for_icon = "adeline"
	description = "Die Bäckerin braucht Fasern zum Verschnüren ihrer Kuchenschachteln."
	rewards = [{ gold = 100 }]
	stages = [
		{ objective_description = "Bringe der Bäckerin 3 Fasern.", requirements = { has_item = { fiber = 3 } }, queries = [{ manual = true }] },
	]
```

- `name`, `description`: Name und Beschreibung im Questbuch.
- `npc_for_icon`: Wessen Bild neben der Quest steht.
- `rewards`: Gold, Gegenstände (`{ item = "...", count = 2 }`), Ansehen (`{ renown = 5 }`).
- `stages`: die Stufen. Jede hat einen Text (`objective_description`) und `queries = [{ manual = true }]` (du löst sie selbst aus). `requirements = { has_item = { fiber = 3 } }` heißt: erfüllt, wenn du 3 Fasern im Beutel hast. Die Kennung `fiber` ist aus dem Katalog.

**Schreibe Listen nur in Klammern in einer Zeile oder untereinander mit einfachen Klammern.** Niemals `[[doppelte Klammern]]`. Das Spiel liest sie doppelt, das Werkzeug meldet es (R03).

**2. Der Start: ein Gespräch der Bäckerin**

Quests starten durch einen Brief, eine Gesprächsregel, das Brett oder eine andere Quest. Hier ist es ein Gespräch. Das Gespräch einer Figur wird durch **Regeln** gewählt: Die erste, deren Bedingung stimmt, gewinnt. Füge in `tabellen\figuren.toml` im Abschnitt `[baeckerin]` am Ende an:

```toml
regeln = [
  { wenn = { quest_neu = "mt_s1_kuchen" }, gespraech = "mt_s1_kuchen_bitte", danach = { starte = ["mt_s1_kuchen"] } },
  { wenn = { stufe_ok = "mt_s1_kuchen" }, gespraech = "mt_s1_kuchen_danke", danach = { weiter = "mt_s1_kuchen" } },
]
```

- `wenn = { quest_neu = "..." }`: Die Quest ist weder aktiv noch erledigt. Dann sagt die Bäckerin `mt_s1_kuchen_bitte` und `danach` **startet** sie die Quest.
- `wenn = { stufe_ok = "..." }`: Die Quest ist aktiv und die Stufe ist erfüllt (du hast 3 Fasern). Dann sagt sie `mt_s1_kuchen_danke` und `weiter` schaltet die Quest eine Stufe weiter. Bei der letzten Stufe ist die Quest erledigt und du bekommst die Belohnung.

Weitere Bedingungen für `wenn`: `quest_aktiv`, `quest_fertig`, `stufe = "q:n"`, `fakt = "f"`, `kein_fakt = "f"` und andere. Die ganze Liste steht in Anhang C (Abschnitt „Bedingungssprache“), in Kurzform in `vorlagen\figur.toml`.

Alternativ startet ein **Brief** die Quest (`startet = "..."`) oder das **Brett** (Kapitel 14).

**So erkennst du, dass es geklappt hat**

- `3-Pruefen.bat` meldet keine Fehler der Regel R22 und keinen Hinweis R20 zu `mt_s1_kuchen`.
- Im Spiel (Kapitel 11): Du sprichst die Bäckerin an, sie bittet dich um Fasern, die Quest steht im Questbuch. Mit 3 Fasern im Beutel sprichst du sie erneut an, sie dankt dir, und die Quest ist erledigt.

**Typische Fehler**

- "Die Quest 'mt_s1_kuchen' wird von nichts gestartet (kein Brief, kein Gespräch, kein Brett, keine andere Quest)." (R20, nur ein Hinweis, zum Ausprobieren nicht nötig.) Füge die Regel `quest_neu` ein.
- "Die Quest '...' hat keine Stufen (stages)." (R22) Eine Quest braucht mindestens eine Stufe mit `objective_description` und `queries`.
- "Stufe 1 der Quest '...' hat keine objective_description (den Text im Questbuch)." (R22)
- "Der Quest '...' fehlt 'name'." (R22) oder `description`.
- "Hier beginnt eine Tabellenliste mit doppelten eckigen Klammern [[...]]." (R03) Schreibe die Liste in einfachen Klammern.
- "Die Questdatei '...' (quests_dateien) gibt es nicht." (R35) Neue Questdateien trägst du in `tabellen\story.toml` unter `quests_dateien` ein (ohne `.toml`, zum Beispiel `"mt_s1/quests"`).
- Ein Item, das du verlangst, gibt es nicht (R04). Prüfe die Kennung im Katalog.

---

## Kapitel 10: Prüfen: die Meldungen lesen

Doppelklick auf `3-Pruefen.bat`. Das Werkzeug liest deine Dateien und sagt auf Deutsch, was fehlt oder falsch ist. Es **ändert nichts**.

**So ist eine Meldung aufgebaut**

```
Das muss noch repariert werden:
  [R15] tabellen\figuren.toml, Zeile 64 / Figur 'baeckerin' (Tagesplan): Den Punkt 'figur_baeckerin_haus' gibt es in der Karte 'zz_mt_dorf' nicht.
      So geht es weiter: Setze in Tiled ein Objekt der Klasse 'Punkt' mit diesem Namen oder ändere den Namen in der Tabelle.
Zur Information:
  [R30]
      Der Pfad des Arbeitsordners ist 67 Zeichen lang. ...
      So geht es weiter: Verschiebe den Baukasten-Ordner (nicht kopieren) nach C:\Mistria-Baukasten.

2 Sache(n) müssen repariert werden. Der volle Bericht steht in Pruefbericht.txt.
```

- `[R15]`: die Nummer der Regel (Anhang B).
- Dahinter: **Datei und Zeile**, in der du suchst.
- Der Satz sagt, was nicht stimmt. Die Zeile **So geht es weiter** sagt, was du tun kannst.
- **Das muss noch repariert werden** sind Fehler. Mit ihnen wird nicht gebaut und nicht eingebaut.
- **Zur Information** sind Hinweise. Sie halten dich nicht auf.
- Im Fenster stehen höchstens zehn Meldungen. Alle stehen in `Pruefbericht.txt` im Arbeitsordner.

**Arbeitsweise:** Repariere von oben, speichere, führe `3-Pruefen.bat` noch einmal aus. Oft verschwinden mehrere Meldungen auf einmal.

**Was Fehler und was Hinweis ist**

- **Fehler:** fehlende Punkte und Orte, unbekannte Kennungen, kaputte Karten, falsche Bildgrößen, `[[...]]`-Listen, Kennungen, die schon eingebaut waren und jetzt fehlen (R31).
- **Hinweis:** Gespräch fehlt (wird mit "(noch kein Text)" gefüllt), Quest ohne Start, veraltete Spielinhalte, Tür ohne Rückweg, halbdurchsichtige Pixel, nicht UTF-8, Vorwort fehlt, Pfad zu lang.

**Wenn du etwas bewusst gelöscht hast:** Meldung R31 "Diese Kennungen waren schon im Spiel eingebaut und fehlen jetzt: ... Spielstände, in denen sie vorkommen, lassen sich dann wahrscheinlich nicht mehr laden." Spiele nach so einem Umbau in einem **neuen Teststand**. Wenn es gewollt ist, lösche die Datei `_bau\ids-eingebaut.txt`. Dann ist die Meldung weg.

**Nach `3-Pruefen`: Tiled neu starten.** `3-Pruefen` schreibt die Orte deiner Karten in die Auswahlliste von Tiled. Wenn du neue Orte angelegt hast, schließe Tiled ganz und öffne es neu, sonst fehlen sie bei `ziel`.

**So erkennst du, dass es geklappt hat**

Du siehst:

```
Die Prüfung ist bestanden. (n Hinweis(e) zur Information.)
```

oder "Alles in Ordnung. Nichts zu reparieren."

**Typische Fehler**

- Du liest nur das Ende. Lies **von oben** und mit "So geht es weiter".
- Du reparierst in der falschen Datei. Die Meldung nennt die Datei. Wenn mehrere Karten gleiche Namen benutzen, steht die Karte in der Meldung.
- Du hast ein Programm offen, das die Datei gesperrt hat. Speichere in Tiled und im Editor und schließe die Datei dort.
- Die Meldung "Gebaut wird erst, wenn die Prüfung keine Fehler mehr meldet." erscheint bei `4-Ausprobieren` und `5-Weitergeben`, solange Fehler offen sind.

---

## Kapitel 11: Im Spiel ausprobieren

**Vorbereitung**

1. Beende Fields of Mistria ganz.
2. Doppelklick auf `4-Ausprobieren.bat`.

Das Werkzeug macht vier Schritte:

1. **Prüfen und bauen.** Du siehst "[OK] Gebaut: 'slice1', Fassung N." Die Fassung steigt mit jeder Änderung.
2. **Spielstände sichern.** "[OK] Spielstände gesichert: ..." Die Kopie liegt in `%LOCALAPPDATA%\MistriaMultiplayer\backups\saves-<Zeit>`. Sie wird nur angelegt, wenn seit der letzten Sicherung etwas neuer ist.
3. **In das Spiel einbauen.** Die alte Fassung deiner Erweiterung wird beiseitegestellt, "Der alte Stand der Erweiterung liegt unverändert in: ...". Dann übersetzt MOMI die neue ("[OK] Eingebaut. MOMI hat den Mod übersetzt.").
4. **Spiel starten.** Steam wird gebeten, das Spiel zu starten. Klappt das nicht: "Das Spiel ließ sich nicht automatisch starten. Starte es selbst über Steam."

**Im Spiel**

1. Starte ein **neues Spiel mit dem Namen "Test"**. Nimm nie deinen echten Hof. **Spielstände, in denen die Erweiterung vorkam, lassen sich ohne sie nicht mehr laden.** Auf deinem Testhof kostet das nichts.
2. Öffne die Einstellungen und den Reiter **Co-op**. Schalte den Schalter **Extension (test)** ein. Mit Mitspielerin entscheidet der **Gastgeber**, die andere Seite folgt.
3. Gehe in `town` zu dem Punkt, den du in Kapitel 6 gewählt hast. Dort steht der Torbogen.
4. Gehe hindurch. Du stehst auf deiner Wiese. Die Bäckerin steht um 9 Uhr am Platz.
5. Sprich mit ihr, hole drei Fasern (im Gras schneiden), sprich noch einmal mit ihr.

**Tipps**

- Vor jedem weiteren `4-Ausprobieren` beendest du das Spiel ganz.
- Die Uhrzeit läuft normal. Willst du die Bäckerin um 9 Uhr treffen, schlafe oder warte.
- Die Beispiel-Erweiterung bleibt mit eingebaut. Ihr Tor `tor` in `town` öffnet sich erst im Verlauf der Beispiel-Geschichte. Dein eigener Torbogen ist dagegen immer offen.
- Alle Beschriftungen der Co-op-Seite sind englisch. So sind sie im Spiel.

**Zwei Spieler:** Beide brauchen dieselbe Erweiterung, siehe Kapitel 12. Bei verschiedenen Fassungen erscheint im Spiel: "Your mod or game version doesn't match {}'s, so you can't play together. Install the same packages on both PCs." Ist das Paket für eine andere Baukasten-Fassung gebaut, steht dort: "The extension package was made for another kit version and stays off. Build it again with the current kit."

**So erkennst du, dass es geklappt hat**

- Dein neuer Ort ist im Spiel erreichbar.
- Die Bäckerin steht dort und spricht.
- Die Quest steht im Questbuch und lässt sich abschließen.

**Typische Fehler**

- "Der Einbau hat nicht geklappt: ..." Danach steht der Grund. Typische Gründe, auf Deutsch:
  - "MOMI hat einen anderen Spielordner gewählt: ..."
  - "Das Spiel startet auf diesem PC noch nicht, weil ein Windows-Baustein fehlt. Starte Fields of Mistria einmal über Steam und beende es wieder."
  - "MOMI findet das Spiel nicht. Es sucht nur an den üblichen Steam-Orten."
  - "MOMI meldet keinen erfolgreichen Prüflauf (compile gate). Meist ist die Erweiterung fehlerhaft: schau in Pruefbericht.txt und in das MOMI-Protokoll."
  - "MOMI hat einen Mod ausgelassen, weil er sich nicht übersetzen ließ (die Erweiterung passt nicht zu dieser Spielversion oder enthält einen Fehler)."
  - "MOMI meldet keine installierten Mods."

  Bei einem Fehler stellt das Werkzeug den alten Zustand wieder her. Dein Spiel bleibt, wie es war. Die Zeile "MOMI-Protokoll: ..." nennt die Datei zum Nachlesen.
- "Diese Erweiterung braucht Mistria Together ab Fassung ..., eingebaut ist ... Aktualisiere Mistria Together zuerst (Setup)."
- Im MOMI-Protokoll (`momi-log.txt`) steht am Ende "Aborted (core dumped)" oder Fehlercode 134, davor aber "compile gate: OK" und "1 mod(s) installed". Das ist harmlos: MOMI wartet am Ende auf eine Taste und bricht ab, wenn keine Eingabe da ist. Der Baukasten wertet das Protokoll aus, nicht diesen Abbruch.
- Der Schalter **Extension (test)** lässt sich nicht einschalten und zeigt "Needs the extension package (see the guide).". Das Paket ist nicht eingebaut. Starte `4-Ausprobieren.bat` noch einmal.
- Du findest den neuen Ort nicht. Der Torbogen steht an einer anderen Stelle als gedacht. Verschiebe ihn mit `dx` und `dy` (Kapitel 6) oder prüfe, ob in `town` noch der Punkt gleich dem des Beispiel-Tores ist.
- Die Bäckerin fehlt. Prüfe, ob der Schalter **Extension (test)** an ist, ob `ort = "mt_s1_wiese"` in `figuren.toml` steht und ob die Spieluhr zwischen 9 und 20 Uhr steht.
- Mit der Erweiterung "Musik passt nicht": Die Tabelle `musik.toml` wirkt nur im Dungeon. Für Musik auf deiner Wiese setzt du in Tiled bei der Karte die Eigenschaft `musik` (Kapitel 5).

---

## Kapitel 12: Weitergeben und vom Partner einbauen

**Du schickst:** Doppelklick auf `5-Weitergeben.bat`. Das Werkzeug prüft, baut und packt eine Datei:

```
[OK] Fertig: ...\Meine-Erweiterung\_weitergabe\Erweiterung-slice1-<Kennung>.zip
Schicke diese eine Datei (.zip) an deine Mitspielerin. Sie braucht den Baukasten, doppelklickt darauf 'Erweiterung-vom-Partner-einbauen' und wählt die Datei aus. Entpacken muss sie nichts.
```

Die `.zip` enthält **nur Daten** (Tabellen, Texte, deine Bilder und Karten): einen Ordner `paket`, `ERWEITERUNG.json`, `SHA256SUMS.txt` und `LIES-MICH.txt`. Sie enthält **keine Programme** und **keine Bilder aus dem Spiel**. Das Werkzeug vergleicht vor dem Packen jedes Bild mit den Spielbildern (Texte und Karten prüft es nicht gegen das Spiel: schreibe sie selbst). Bilder werden beim Packen auf die reinen Bilddaten gekürzt: Texte, Pfade und Programmnamen, die dein Zeichenprogramm hineingeschrieben hat, kommen nicht mit. Auch die Zeitstempel in der `.zip` sind fest.

**Dein Partner baut ein:** Er hat auch den Baukasten (nur dafür, nicht zum Bauen). Er doppelklickt auf `Erweiterung-vom-Partner-einbauen.bat` und wählt die `.zip` aus. (Die Datei auf das Symbol zu ziehen geht nicht: Sonderzeichen im Dateinamen würde Windows vorher auswerten.)

Das Werkzeug prüft dabei streng:

- Es sind nur Daten erlaubt. Dateien wie `.bat`, `.ps1`, `.sh`, `.exe`, `.gml`, `.py` werden abgelehnt.
- Der entpackte Inhalt darf höchstens 200 MB groß sein und höchstens 5000 Einträge haben.
- Die Prüfsummen müssen stimmen. Format und Namen in `ERWEITERUNG.json` und `paket.toml` müssen zum Baukasten passen. Die Paket-Prüfsumme und die Kennung rechnet dein Werkzeug aus dem Inhalt selbst neu; stimmen sie nicht, wird nichts eingebaut. Gezählt wird jede Datei mit genau den Bytes, die eingebaut werden (bei Bildern samt Palette und Transparenz-Angaben), Text mit normierten Zeilenenden; Groß- und Kleinschreibung der Endung (`.png`, `.PNG`) macht keinen Unterschied. Bilder mit Zusatzdaten (Texte, Blöcke hinter dem Bild) lehnt der Einbau ab.
- Die `.zip` darf höchstens 204 MB groß sein, und kein Bild darf größere Maße als 8192 x 8192 Pixel haben, und seine Bilddaten dürfen sich nicht zu mehr entpacken, als die Maße zulassen.
- Das Paket darf nur an den Orten Dateien haben, die das Bauwerkzeug selbst füllt. `manifest.json` schreibt dein Werkzeug neu, nie das fremde Paket.

Dann baut es ein und meldet: "[OK] Erweiterung '...' (Fassung N, Paket-Prüfsumme ...) eingebaut."

**Beide Seiten gleich:** Beide Spieler müssen **dieselbe** Erweiterung benutzen. Die Kennung im Spiel wird über alle Tabellen und die Prüfsumme des ganzen Pakets (auch Bilder und Karten) berechnet. Ändert eine Seite etwas, passen die Kennungen nicht mehr zusammen, und das Spiel meldet "Your mod or game version doesn't match ...". Dann schickst du die neue `.zip` oder ihr benutzt dieselbe.

**Spielstand:** Auch dein Partner testet auf einem neuen Spiel, nie auf dem echten Hof.

**Vertrauen:** Ein Paket enthält nur Daten, keine Programme: Das Werkzeug baut nichts Ausführbares ein. Szenen, Gespräche und Tabellen eines Pakets können aber den Spielstand beider Spieler frei ändern: Gold, Gegenstände, Quests, Beziehungen und Weltfakten. Baue deshalb nur Pakete von Menschen ein, denen du vertraust. Vor dem Einbau werden deine Spielstände gesichert.

**So erkennst du, dass es geklappt hat**

- Im Ordner `_weitergabe` liegt die `.zip` mit der Kennung im Namen.
- Beim Partner meldet das Werkzeug "eingebaut", und im Spiel erscheint dasselbe wie bei dir.

**Typische Fehler**

- "Weitergegeben wird erst, wenn die Prüfung keine Fehler mehr meldet." Führe `3-Pruefen.bat` aus und repariere die Fehler.
- "Zum Weitergeben müssen die Spielinhalte geholt sein ..." Führe zuerst `2-Spielinhalte-holen.bat` aus. Nur so kann das Werkzeug sicherstellen, dass kein Bild des Spiels in deinem Paket steckt.
- "Das Paket enthält Bilder, die aus dem Spiel stammen ..." Auch ein neu gespeichertes Spielbild zählt. Zeichne ein eigenes oder verweise per Kennung auf das Spielbild.
- "Dieses Paket wird nicht eingebaut: Es enthält N Einträge (erlaubt: 5000)." oder "Es ist entpackt größer als erlaubt (200 MB)." Zu viele oder zu große Bilder.
- "Dieses Paket wird nicht eingebaut: Die Datei enthält einen unerlaubten Pfad oder eine Verknüpfung (...)."
- "Dieses Paket wird nicht eingebaut: ... ausführbare Datei oder Programmcode". Die `.zip` enthält etwas, das kein Datenpaket ist. Es wird nicht eingebaut. Packe sie neu mit `5-Weitergeben.bat`.
- "Das Paket ist beschädigt oder verändert worden (Prüfsumme stimmt nicht): ..." Der Versand hat die Datei verändert. Schicke sie noch einmal, am besten ohne sie zu entpacken.
- "Dieses Paket wird nicht eingebaut: ERWEITERUNG.json fehlt oder ist unlesbar."
- Dein Partner hat eine ältere Mistria-Together-Fassung: "Diese Erweiterung braucht Mistria Together ab Fassung ..." Er aktualisiert zuerst.

---

## Kapitel 13: Zurückbauen, Spielstände, Notfall

**Die Erweiterung wieder aus dem Spiel nehmen**

Beende das Spiel. Doppelklick auf `6-Erweiterung-entfernen.bat`. Das Werkzeug sichert zuerst deine Spielstände und stellt die Erweiterung beiseite. Die Meldung am Ende:

```
[OK] Entfernt. Die Erweiterung selbst liegt unverändert in: ...
```

Die Erweiterung selbst ist damit nicht gelöscht, sie liegt in einem Ordner `ext-sicherung\<Zeit>` unter `%LOCALAPPDATA%\MistriaMultiplayer`. Dein Arbeitsordner bleibt unberührt.

**Wichtig:** Spielstände, die du mit der Erweiterung gespeichert hast, lassen sich ohne sie nicht laden. Entferne sie also erst, wenn du solche Stände nicht mehr brauchst, oder spiele die Sicherung zurück.

**Spielstände sichern und zurückspielen**

Doppelklick auf `9-Spielstaende.bat` zeigt die Sicherungen. Gibt es keine, steht dort "Es gibt noch keine Sicherungen der Spielstände."

Danach fragt das Fenster: "Zum Zurueckspielen den Namen der Sicherung eintippen (leer lassen: nichts aendern)". Tippe den Namen aus der Liste ein, genau wie er dort steht (zum Beispiel `saves-20261209-021843`), und drücke Enter. Mit leerer Eingabe bleibt alles, wie es ist. Vor dem Zurückspielen wird der jetzige Stand beiseite kopiert: "Der jetzige Stand wurde nach ... kopiert." Dann kommt "Zurückgespielt aus ...". Das Spiel muss dafür beendet sein.

**Sicherungen deiner Arbeit**

Bei jedem Bauen legt das Werkzeug eine Kopie deines Arbeitsordners in `Sicherungen\Meine-Erweiterung-<Datum>.zip` an. Die letzten zehn bleiben. Hast du etwas kaputt gemacht: Entpacke die letzte gute Sicherung in einen anderen Ordner und kopiere die Datei zurück.

**Wenn gar nichts mehr geht**

1. `6-Erweiterung-entfernen.bat`.
2. Das Spiel startet wieder ohne Erweiterung.
3. `8-Fehlerbericht.bat` (Kapitel 15) und schicke den Bericht an die Person, die dir den Baukasten gegeben hat.

**So erkennst du, dass es geklappt hat**

- Nach dem Entfernen lässt sich der Schalter **Extension (test)** nicht mehr einschalten.
- Auf deinem Testhof lassen sich Spielstände ohne Erweiterung nicht laden. Das ist richtig so.

**Typische Fehler**

- "MOMI meldet einen Fehler: ... Die Erweiterung wurde wieder an ihren Platz gestellt." Das Entfernen hat nicht geklappt. Lies den Grund. Die Erweiterung ist wie vorher da.
- "Die Sicherung '...' gibt es nicht." Der Name stimmt nicht. Kopiere ihn aus der Liste.
- Du hast die Erweiterung entfernt, aber der Testhof will sie. Spiele die Erweiterung neu ein (`4-Ausprobieren.bat`) oder spiele eine Sicherung zurück.

---

## Kapitel 14: Mehr Inhalte zum Nachschlagen

In `vorlagen\` liegt für jede Art von Inhalt eine Datei, die du abschreibst. Jede beginnt mit einer Kurzanleitung: wohin sie gehört, was du änderst und die typischen Fehler. Die Dateien werden nie gebaut. Du kopierst, was du brauchst, in die Zieldatei und änderst die Namen.

| Vorlage | Wofür | Ziel |
|---|---|---|
| `figur.toml` | Dorfbewohnerin | `tabellen\figuren.toml` |
| `gespraech.txt` | Gespräche | `gespraeche\*.txt` |
| `szene.txt` | Drehbuch einer Szene | `szenen\*.txt` |
| `gegenstand.toml` | Gegenstand, Essen, Rezept | `spieldaten\items\<vorwort>\items.toml` |
| `quest.toml` | Quest | `spieldaten\<vorwort>\quests.toml` |
| `brief.toml` | Brief, Brett, Szene, Kiste, Ziele | `tabellen\story.toml` |
| `laden.toml` | Laden und Waren | `tabellen\laeden.toml` und `spieldaten\stores.toml` |
| `tuer.toml` | Tür am Hauptspiel, Tor | `tabellen\tueren.toml` |
| `welt.toml` | Sammelpflanzen, Erz, Monsterstellen | `tabellen\welt.toml` |
| `fisch.toml` | Fisch | `spieldaten\fish.toml` |
| `licht.toml` | Licht | `spieldaten\lights.toml` |
| `monster.toml` | Monsterart | `spieldaten\monsters\<vorwort>.toml` |
| `musik.toml` | Musik nach Bedingung | `tabellen\musik.toml` |
| `ort.txt` | Einen Ort zeichnen | Hilfe, kein Ziel |

**Kurz zu jedem**

- **Gegenstand.** `7-Neu-anlegen.bat`, Art `gegenstand`. Meldung: "[OK] Gegenstand 'mt_s1_...' angelegt in spieldaten\items\mt_s1\items.toml. Trage ihn in Läden, Belohnungen oder Geschenklisten ein." Das Bild nimmst du aus dem Spiel (`icon_sprite`, Bild-Spalte im Katalog) oder zeichnest ein eigenes (18 x 18) unter `bilder\gegenstaende\<kennung>.png`.
- **Brief.** `7-Neu-anlegen.bat`, Art `brief`. Er steht in `tabellen\story.toml` unter `[briefe.<name>]`. `von`, `betreff`, `text`, optional `startet` (eine Quest), `gegenstaende` (Anhang), `bedingung` (wann er kommt).
- **Brett.** Abschnitt `[brett]` in `story.toml`: welche Quests der Aushang anbietet und ab wann.
- **Szene.** `7-Neu-anlegen.bat`, Art `szene`. Das Drehbuch steht in `szenen\<name>.txt`. In `story.toml` wird sie unter `[szenen.<name>]` angemeldet. `figur: ari rechts szene_<name>_ari` stellt die Figur auf einen Punkt, `kamera:` folgt einer Figur, `sprecher:` bestimmt, wer spricht, `fakt:` setzt einen Merker. **Achtung:** Das Werkzeug trägt die Szene in den Standardort `home` ein. Ändere die Zeile `ort:` auf deine Karte und setze die Punkte dort, sonst meldet R15.
- **Laden.** In zwei Teilen: `tabellen\laeden.toml` (wo der Stand steht, wann er offen ist) und `spieldaten\stores.toml` (die Waren). Siehe `vorlagen\laden.toml`.
- **Sammelpflanzen, Erz, Monster.** In `tabellen\welt.toml`: Die Stellen heißen `<name>1` bis `<name>N` und sind Punkte in der Karte. Das Beispiel hat sie.
- **Fisch und Licht.** Eigene Einträge in `spieldaten\fish.toml` und `lights.toml`. Das Licht setzt du in Tiled mit einem Lichtobjekt, die Bilder sind Bilder des Spiels.
- **Musik.** Draußen und drinnen über die Karteneigenschaft `musik` (Kapitel 5). Die Tabelle `musik.toml` wirkt nur im Dungeon.
- **Eigene Kachelsätze.** Lege ein PNG (16 x 16 Kacheln) und eine `.tsx` in `kachelsaetze\` (Beispiel: `sperre.png` und `sperre.tsx`).
- **Zustände einer Karte** (zum Beispiel eine Brücke, die später repariert ist): drei Kachelebenen `Zustand <Name> kaputt`, `Zustand <Name> repariert`, `Zustand <Name> Sperre` und ein Objekt der Klasse `Zustand` mit dem Merker (`fakt`).
- **Auslöser.** Ein Rechteck der Klasse `Auslöser` in Tiled. Eine Quest-Stufe kann darauf warten (`area = "@bereich:<karte>/<name>"`).
- **Kartenpunkte.** Der Platz des Symbols auf der Karte im Kartenmenü.

**So erkennst du, dass es geklappt hat**
Du hast die Vorlage kopiert, die Namen mit deinem Vorwort angepasst, und `3-Pruefen.bat` meldet keinen Fehler.

**Typische Fehler**

- "Ein eigenes Gegenstandsbild muss mit 'spr_' beginnen ..." (R39) Benenne die Bilddatei `spr_<kennung>.png`, `icon_sprite` trägt denselben Namen. Daneben gehört `spr_<kennung>_outline.png` (weißer Umriss); ohne sie läuft das Spiel, schreibt aber eine Warnung (Hinweis R39).
- "Der Sprecher '...' ist keine Figur des Spiels." (R38) Nimm eine Figur des Spiels oder streiche die Zeile `sprecher:`.
- "... enthält ein Zeichen, das nicht erlaubt ist" (R36) oder "... muss eine Zahl sein, steht aber als Text da" (R37): Namen nur mit a-z, 0-9 und `_`, Zahlen ohne Anführungszeichen. Die Meldung nennt Datei und Zeile.
- "Im Ort '...' haben mehrere Tore eine eigene Beschriftung" (R40, Hinweis) Das Spiel zeigt für alle Tore eines Ortes dieselbe. Nimm eine für alle.
- Ein Gericht (Essen) ohne Rezept meldet die Prüfung (R24): Ohne Rezept lässt es sich nicht kochen.
- "Dem Gegenstand '...' fehlt '...'." (R24) Ein Pflichtfeld fehlt (`name`, `description`, `icon_sprite`, `value`, ...). Die Vorlage zeigt alle.
- "'...' gibt es schon im Spiel." oder "Der Gegenstand '...' steht auch in ..." (R34) Die Kennung ist vergeben. Nimm dein Vorwort davor.
- "Der Laden '...' hat keine Warenliste." (R35) Der Laden in `laeden.toml` hat keinen Eintrag in `stores.toml`.
- "Die Szene '...' hat kein Drehbuch." oder "Die Szene '...' hat keine Zeile 'ort: ...'." (R25) Schreibe `szenen\<name>.txt` mit der Zeile `ort:`.
- "Fundstelle '...': Das Objekt '...' gibt es nicht." oder "Szene '...': Die Spielszene '...' (wie) gibt es nicht." (R04) Die Kennung steht nicht im Spiel. Suche im Katalog.
- "Der Zustand '...' braucht die Ebene '...'." oder "... keinen Fakt ..." (R32)
- "Den Auslöser '...' gibt es in der Karte '...' nicht." (R33)

---

## Kapitel 15: Hilfe holen

Wenn etwas nicht klappt und du nicht weiterkommst:

1. Lies die Meldung von oben nach unten. Lies "So geht es weiter".
2. Schau in `Pruefbericht.txt` im Arbeitsordner. Dort stehen alle Meldungen, nicht nur zehn.
3. Schau nach, ob eine Datei `Werkzeug-Fehler.txt` im Arbeitsordner liegt. Sie entsteht, wenn das Werkzeug selbst einen Fehler hat. Dann ist es kein Fehler von dir.
4. Doppelklick auf `8-Fehlerbericht.bat`. Das Werkzeug packt Protokolle:

```
[OK] Fehlerbericht: ...\Fehlerbericht-<Zeit>.zip
Er enthält nur Protokolle und keine Spielstände; Heimordner und Benutzername sind unkenntlich gemacht. Das Protokoll von MOMI nennt aber deinen Spielordner und die Namen deiner anderen Mods: schau vor dem Versenden kurz in die Datei. Schicke sie an die Person, die dir den Baukasten gegeben hat.
```

Die Datei enthält keine Spielstände, und dein Benutzername und dein Heimordner sind unkenntlich gemacht. Das Protokoll von MOMI nennt trotzdem den Spielordner und die Liste deiner anderen Mods: öffne die `.zip` vor dem Versenden und sieh dir `momi-log.txt` an.

**So erkennst du, dass es geklappt hat**
Im Arbeitsordner liegt `Fehlerbericht-<Zeit>.zip`.

**Typische Fehler**

- Du schickst nur einen Screenshot. Schicke besser den Fehlerbericht und sage dazu, welche Meldung du gesehen hast und welche `.bat` du gerade gestartet hast.
- Du schickst den ganzen Arbeitsordner. Das ist nicht nötig und enthält deine geholten Spielinhalte. Schicke die Berichtsdatei.

---

## Kapitel 16: Was der Baukasten nicht kann

Das sind die Grenzen. Sie sind kein Fehler von dir.

- **Das Hauptspiel ändern.** Die Erweiterung fügt hinzu. Sie ändert nicht, was schon im Spiel ist.
- **Neue Monsterbilder.** Monster benutzen Bilder des Spiels. Eigene Monsterbilder sind nicht möglich.
- **Eigene Musik.** Du wählst ein Lied des Spiels (`musik` an der Karte). Die Tabelle `musik.toml` wirkt nur im Dungeon.
- **Ein Porträt je Stimmung.** Es gibt ein Porträt je Figur, es gilt für alle Stimmungen. Die Stimme bleibt die der Ersatzfigur.
- **Programmcode.** Eine Erweiterung ist ein Datenpaket. Programme und Skripte lehnt das Einbauen ab.
- **Zu zweit mit verschiedenen Fassungen spielen.** Beide brauchen dieselbe Erweiterung, sonst melden beide Spiele, dass ihr nicht zusammen spielen könnt.
- **Spielstände ohne die Erweiterung laden, die mit ihr gespeichert wurden.** Ein solcher Stand braucht sie wieder.
- **Den Schalter umbenennen.** Der Schalter heißt **Extension (test)**, ist englisch und bleibt zunächst ausgeschaltet.

**So erkennst du, dass es geklappt hat**
Du weißt, wofür du den Baukasten nicht brauchen kannst, und planst es anders.

**Typische Fehler**

- "Ich will das Hauptspiel flicken." Das ist nicht Aufgabe des Baukastens.
- "Ich will eine Datei aus dem Spiel mitgeben." Das ist verboten und wird abgelehnt (R26).

---

## Anhang A: Tiled auf Deutsch

| Englisch | Deutsch in Tiled |
|---|---|
| Layers | Ebenen |
| Properties | Eigenschaften |
| Class | Klasse |
| Tilesets | Kachelsätze |
| Tile layer | Kachelebene |
| Object layer | Objektebene |
| Stamp Brush | Stempel |
| Eraser | Radiergummi |
| Select Objects | Objekte auswählen |
| Insert Rectangle | Rechteck einfügen |
| Insert Point | Punkt einfügen |
| Insert Template | Vorlage einfügen |
| Map Properties | Karteneigenschaften |
| Open File or Project | Datei oder Projekt öffnen |
| Save As | Speichern unter |
| Reload | Neu laden |
| Project | Projekt |
| Add External Tileset | Externes Tileset hinzufügen |

Tipp: Wenn ein Wort im Menü anders heißt, als hier steht, liegt es an der Version von Tiled. Suche die Stelle über die Symbole in der Werkzeugleiste.

## Anhang B: Alle Prüfregeln

| Regel | Meldung in Kürze |
|---|---|
| R01 | Name, Vorwort oder Standardort ungültig oder `erweiterung.toml` fehlt |
| R03 | Doppelte eckige Klammern `[[...]]` in einer Tabelle |
| R04 | Verweis auf eine unbekannte Kennung |
| R05 | Spielinhalte fehlen oder sind veraltet (Hinweis) |
| R06 | Karte hat das falsche Format oder ist nicht lesbar |
| R07 | Ebene `Boden` fehlt oder hat Lücken |
| R08 | Startpunkt fehlt oder ist doppelt |
| R09 | Ortsname ungültig oder schon vergeben |
| R10 | Tür ohne Ziel oder Blickrichtung |
| R11 | Tür ohne Rückweg (Hinweis) |
| R12 | Name in der Karte doppelt |
| R13 | Kachelsatz oder Bild nicht gefunden |
| R14 | Eine Ebene benutzt mehrere Kachelsätze |
| R15 | Verweis auf einen Punkt, den es nicht gibt |
| R16 | Verweis auf einen Ort, den es nicht gibt |
| R17 | Figuren-Bilder fehlen (ganz: Hinweis, teilweise: Fehler) |
| R18 | Figuren-Bild hat die falsche Größe |
| R19 | Gespräch fehlt (Hinweis) |
| R20 | Quest ohne Start (Hinweis) |
| R21 | Gespräch nicht lesbar (Fehler) oder Stimmung nicht erprobt (Hinweis) |
| R22 | Quest unvollständig |
| R24 | Gegenstand unvollständig |
| R25 | Szene nicht lesbar oder unvollständig |
| R26 | Bild stammt aus dem Spiel |
| R27 | Bildformat oder halbdurchsichtige Pixel (Hinweis) |
| R28 | Datei nicht als UTF-8 gespeichert (Hinweis) |
| R29 | Name ohne Vorwort (Hinweis) |
| R30 | Pfad zu lang (Hinweis) |
| R31 | Kennung war schon eingebaut und fehlt jetzt |
| R32 | Zustand unvollständig |
| R33 | Auslöser unbekannt |
| R34 | Kennung doppelt vergeben |
| R35 | Tabelle verweist auf etwas, das fehlt |
| R36 | Name mit unerlaubten Zeichen |
| R37 | Wert mit falscher Art (Text statt Zahl o. Ä.) oder unbekannte Bedingung |
| R38 | Sprecher ist keine Figur des Spiels |
| R39 | Gegenstandsbild falsch benannt (`spr_`) oder ohne Umriss (Hinweis) |
| R40 | Mehrere Tore mit eigener Beschriftung im selben Ort (Hinweis) |

Zum Nachschlagen stehen am Ende dieser Anleitung Anhang C (alle Tabellenformate und Bedingungen) und Anhang D (Figurenbilder im Detail). Du brauchst sie für deinen ersten Ort nicht.

## Anhang C: Alle Tabellenformate und Bedingungen

Zum Nachschlagen. Die Tabellen stehen in `tabellen\` deines Arbeitsordners (`paket`-Angaben in `erweiterung.toml`), die Vorlagen in `vorlagen\` (Kapitel 14) zeigen dieselben Formate zum Abschreiben. Der Baukasten prüft jede Tabelle (Anhang B) und baut daraus die Dateien, die das Spiel liest.

Regeln für alle Tabellen:

- Nur Inline-Arrays (`a = [1, 2]`, `plan = [{ ... }, { ... }]`). Ein `[[tabelle]]`-Array liefert das Spiel verdoppelt aus (es liest eine Mod-Datei zweimal). Die Prüfung lehnt `[[` in Tabellen und Questdateien ab.
- Eine Tabelle je Eintrag (`[name]`), Schlüssel in Kleinbuchstaben und Unterstrich. Ein unbekannter Schlüssel wird ignoriert, eine unbekannte Bedingung ist falsch (einmal im Log).
- Punkte sind Trellis-Punkte der Karte (Tiled-Objekte im Punkt-Layer). `ort` ist ein Ortsname des Spiels (`town`) oder ein eigener (`zz_mt_dorf`); ohne `ort` gilt `home` aus `paket.toml`.
- Texte in den Beispielen sind Platzhalter (Englisch, sie laufen durch die Textumbrüche des Spiels). Ersetze sie durch deine.

### paket.toml (Pflicht: Kopf des Pakets)

```
format = 1                 # Format dieses Mods; ein anderer Wert: Paket "unbrauchbar", bleibt aus, Hinweis einmal
name = "slice1"            # a-z0-9_, 1 bis 32 Zeichen, nicht "none"; steht in der Erweiterungs-Kennung
home = "zz_mt_dorf"        # Standardort der Tabellen
praefix = "mt_s1_"         # Vorsatz der Fakten und Gespraechsnamen (Namen <praefix><figur>_talk_h0 usw.)
probe = [1]                # genau ein Eintrag, Schutz gegen Array-Verdopplung (s. oben)
kennung = "a1b2c3d4e5f6"   # schreibt der Baukasten, nicht du: Prüfsumme des ganzen Pakets (Bilder, Karten, Texte); hängt an der Erweiterungs-Kennung
```

Erweiterungs-Kennung: `<name>:<LocationId.Anzahl>.<ItemId.Anzahl>.<ObjectId.Anzahl>.<Store.Anzahl>.<hash>`, Beispiel `slice1:90.2739.1817.19.2388191415`. Steht `kennung` in `paket.toml`, hängt `.<kennung>` hinten dran: so gelten auch geänderte Bilder, Karten und Texte als andere Erweiterung. Der Hash umfasst alle Tabellen (`paket, tueren, figuren, laeden, welt, musik, story`) und die in `story.toml` genannten Questdateien, kanonisch (Reihenfolge der Schlüssel egal). Andere Tabelle = andere Kennung; ein Partner ohne Paket meldet `none:...`, ein unbrauchbares Paket meldet `bad:...`.

### Bedingungssprache (`wenn`, `offen`, `sichtbar`, `ausloeser`)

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

### tueren.toml (Türen, Tore)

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

Eine Tür gibt es nur bei eingeschalteter Erweiterung und, mit Partner, nur wenn beide dieselbe Kennung haben. Der Zielort braucht eine Rückkehr: eine zweite Tür oder einen Übergang in der Karte (Tiled: `player_direction` setzen, sonst landet die Spielfigur 8 Pixel unter dem Übergang in einer Wand).

### figuren.toml (Dorfbewohner)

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
- `regeln`: die erste, deren `wenn` zutrifft, ersetzt das Herzgespräch. `danach` (nach dem Gespräch beim Sprecher): `starte = [Quests]`, `weiter = Quest` (nächste Stufe, wenn sie erfüllt ist), `fakt = [Fakten]`. Fakten, die ein Paket setzt (hier, bei `ziele` und bei `fertig_fakt`), müssen mit dem Vorwort (`praefix`) deiner Erweiterung beginnen. Andere ignoriert das Spiel und schreibt eine Zeile ins Protokoll. Das vermeidet Namenskonflikte mit dem Spiel; vor einem Paket, dem du nicht traust, schützt es nicht (siehe Vertrauen). Bei Briefen gilt für `anzahl` 1 bis 99.

### laeden.toml (Läden)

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

### welt.toml (Fundstellen, Erz, Monster, Vögel)

```
[kraut]  art = "sammeln"  punkte = "kraut_"   anzahl = 6  objekt = "zz_mt_kraut"    # Sammelpflanze, taeglich geschrieben, wo die Zelle frei ist
[erz]    art = "objekt"   punkte = "erz_"     anzahl = 2  objekt = "zz_mt_erz"      # beliebiges Objekt (Erz)
[sapling] art = "monster" punkte = "monster_" anzahl = 2  monster = "zz_mt_sapling" # je Spieler einmal pro Tag und Punkt
[voegel] art = "vogel"    punkte = "vogel_"   anzahl = 2                           # Sitzplaetze fuer Voegel
```

`ort` optional (Standard home). Punkte heißen `<punkte>1` bis `<punkte>N`. Sammeln und Objekt schreibt der Host oder der Alleinspieler zum Tageswechsel, die Joinerin bekommt sie mit der Weltkopie.

### musik.toml (Musik nach Bedingung)

```
[stimmung]
	wenn = { fakt = "mt_s1_mood" }
	spur = "Music/Location Tracks/Bathhouse"
	ort = "zz_mt_dorf"            # optional
```

Die erste Regel (nach Schlüsselname), deren Bedingung stimmt, setzt die Spur. Grenze: Das Spiel wertet diese Musikregeln nur im Dungeon-Zweig aus. Für die Musik eines Ortes draußen gilt `music = "..."` in der Ortsdatei (`momi/locations/<ort>.toml`).

### story.toml (Quests, Briefe, Szenen, Brett, Kisten, Ziele)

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

### Der Schalter im Spiel

`Erweiterung (Test)` aus: keine Tür, keine Figur, kein Stand, keine Monster, keine Vogelplätze, keine Platten, kein Brett-Objekt, keine Szenenanforderung. Quests, Szenen und Briefe bleiben registriert, ihre Bedingungen enthalten `mt_ext_on`.

## Anhang D: Figurenbilder im Detail

Für alle, die Figuren von Hand zeichnen. Du kopierst in `bilder\figuren\<name>\` nur PNG-Dateien; der Baukasten legt die Begleitdateien (`.meta.toml`) selbst an. Die Dateinamen unten tragen den Namen deiner Figur statt `mt_wanderer`.

### D1. Das Wichtigste in drei Sätzen

1. Jede Figur braucht **7 Bilddateien** (je mit einer Meta-Datei daneben): Stehen und Gehen in drei Richtungen, dazu ein Porträt.
2. In jeder Meta-Datei **muss** die Zeile `atlas = ...` stehen. Ohne sie überspringt der Installer die Bilddatei still, und das Spiel meldet später „not found in archive“.
3. Die Zeichnungen sind Pixelgrafik ohne Verlauf: jedes Pixel ist entweder ganz durchsichtig oder ganz deckend.

### D2. Dateien einer Figur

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

**Richtungen:** `south` (zum Betrachter), `north` (weg vom Betrachter), `east` (nach rechts). **Nach links (`west`) gibt es keine Datei**: das Spiel spiegelt `east`. Darum darf die Figur in `east` keine Seite haben, die gespiegelt falsch aussieht (kein Text, keine Waffe nur auf einer Seite, die man nicht spiegeln darf).

**Reihenfolge der Bilder im Streifen:** alle Bilder liegen **nebeneinander in einer Zeile**, von links nach rechts. Gehen: Bild 1 bis 4 werden in dieser Reihenfolge abgespielt (je 0,15 s), danach beginnt es wieder bei Bild 1. Die Beispielfiguren nutzen als Zyklus: Bild 1 Stand, Bild 2 linker Fuß hoch, Bild 3 Stand, Bild 4 rechter Fuß hoch, jeweils mit 1 Pixel Auf und Ab des Körpers; das ist unsere Wahl, kein Maß aus dem Spiel. Porträt: zwei Bilder (je 0,2 s). Bild 1 Mund zu, Bild 2 Mund offen ist ebenfalls unsere Wahl; dass das Spiel beim Sprechen wechselt, haben wir nicht geprüft.

Das Stehen-Bild ist ein einzelnes Bild von 80 × 80, ohne Streifen.

### D3. Raster, Ankerpunkt, Größen

- Ein Bild der Figur ist **80 × 80 Pixel**. Die Figur selbst ist deutlich kleiner. Gemessen an den 34 Dorfbewohnern des Spiels (Bild "idle south"): meist 28 bis 30 Pixel hoch und etwa 18 breit, die Sohlen enden in Zeile 54 (Adeline: 29 hoch). Die Beispielfiguren sind 31 hoch und 21 breit.
- Der **Ankerpunkt** (die Stelle der Füße auf dem Boden) liegt bei **x = 40, y = 54**. Zeichne die Füße so, dass die Sohlen bei Zeile 54 enden und die Figur waagerecht mittig bei Spalte 40 steht.
- Eine Kachel der Welt ist 16 × 16 Pixel.
- Das Porträt ist **296 × 180 pro Bild** (der Streifen also 592 × 180). Das Spiel zeigt es links im Bild über dem Textfeld, Schulter und Kopf wie bei den Dorfbewohnern. Im Test wirkte ein Kopf, der das ganze Bild füllt, zu groß: lieber Kopf und Schultern etwas kleiner und unten bündig.

### D4. Die Meta-Dateien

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

- `id`: 16 Zeichen aus `0-9a-f`, **für jede Datei ein anderer Wert**. Der Installer vergibt sie neu, sie müssen nur eindeutig und gültig sein. Der Baukasten legt die Meta-Dateien selbst an, du musst sie nicht schreiben.
- `atlas` **ist Pflicht** und hat zwei feste Werte: **`"Default"` für alle Figurenbilder** (stehen und gehen), **`"PortraitsMisc"` für das Porträt**.
  - Warum nicht `PortraitsSummer`? Das Spiel hält zu jedem Zeitpunkt nur die Porträts der aktuellen Jahreszeit im Speicher (`PortraitsSpring`, `PortraitsSummer`, `PortraitsAutumn`, `PortraitsWinter`). Ein Porträt im Sommer-Atlas blieb im Frühling **unsichtbar** (Textfeld und Name erschienen, das Bild fehlte). `PortraitsMisc` ist immer geladen und wirkt in jeder Jahreszeit.
- Zahlen mit Punkt (`40.0`), keine Kommas.
- **Die PNG-Datei muss neben ihrer Meta-Datei liegen.** Eine Meta-Datei allein oder ein PNG allein bleibt unbenutzt.

### D5. Farben und Zeichenregeln (wie die Figuren des Spiels)

, an den Figuren des Spiels gemessen:

- **Pixelgrafik, keine Kantenglättung.** Jedes Pixel hat Alpha 0 (durchsichtig) oder 255 (deckend). Keine halbdurchsichtigen Pixel, keine weichen Kanten.
- **Eine dunkle Außenlinie**, 1 Pixel breit, um die ganze Figur (bei den Beispielfiguren die Farbe 34/24/40). Sie ist nicht schwarz, sondern ein dunkles Violett.
- **Wenige Töne je Fläche**: Grundfarbe plus ein dunklerer Ton für die Schattenseite. Kein Farbverlauf. (Die Beispielfiguren nehmen etwa 70 bis 80 % der Helligkeit, das ist unsere Wahl.)
- Farbraum sRGB, 8 Bit je Kanal, **RGBA**-PNG. Hintergrund ganz durchsichtig.
- Schatten unter der Figur: die Beispielfigur zeichnet keinen, und im Spiel war unter ihm auch keiner zu sehen. Ob die Figuren des Spiels ihren Schatten aus einem eigenen Bild bekommen, ist nicht geklärt.
- Alle Bilder eines Streifens haben dieselbe Größe und denselben Ankerpunkt. Die Figur darf von Bild zu Bild nur um die Schrittbewegung wandern (1 Pixel nach oben beim Schritt), nicht seitlich.
