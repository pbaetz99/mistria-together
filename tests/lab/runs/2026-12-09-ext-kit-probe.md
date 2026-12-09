# Erweiterungs-Baukasten: Probelauf als Autorin (09.12.2026)

Spur extkit-probe, Labor 9 (frei), Branch feat/ext-kit, Mod per tools/deploy.sh (nie --prod). Linux statt Windows; der Baukasten lag als frische Kopie in einem Ordner mit Leerzeichen und Umlaut ("Test Ördner"), der Partner in "Partner Ärger". Die Laborinstallation galt als Spielordner (HOME-Umlenkung, damit das Werkzeug unverändert lief). Fotos: docs/ext-kit/probe/ (JPEG, halbe Auflösung). Lab danach aus der Sicherung zurückgestellt (restore OK).

## Ergebnis je Teil

| Teil | Ergebnis | Beleg |
|---|---|---|
| 1 Spielinhalte holen | PASS | Einrichten gruen (Python, Tiled, Spiel, Mod 5.5.2, MOMI); Holen: 1367 Tiled-Dateien, 39672 Bilder (141 MB), 616 Kachelsätze, 1938 Objekte, 2733 Gegenstände, 224 Karten; Katalog gebaut; Tilesets der Vorlage zeigen auf vorhandene Dateien. 1 Hinweis: fehlendes Bild `spr_loading_bird_english` ersetzt. |
| 2 Beispiel nachbauen | PASS nach drei Umwegen (F4, F5, F6) | Neuer Ort aus leerer Vorlage mit Spielkacheln (über Tiled-CLI neu gespeichert), Tür Dorf <-> Wiese hin und zurück, neue Figur mit eigenem PNG und Gespräch, Quest mit Belohnung (100 Gold, 2x neuer Gegenstand), Laden mit neuem Gegenstand. Fotos t2-01 bis t2-10. Beim ersten Versuch brach das Spiel dreimal beim Start ab, obwohl Prüfen grün war. |
| 3 Fünf absichtliche Fehler | PASS | R18 falsche Bildgröße ("64 x 64 ..., es muss 80 x 80 sein"), R07 fehlende Ebene "Boden", R35 unbekannte Figur in `ids` ohne Tabelle, R04 unbekannte Spiel-ID "basic_woood", R10 Tür ohne Ziel. Jedes Mal Abbruch mit Datei, Zeile und "So geht es weiter". Lücken siehe F5, F6. |
| 4 Weitergeben | PASS | Paket 91 kB, 116 Dateien, nur `paket/`, ERWEITERUNG.json, SHA256SUMS.txt, LIES-MICH.txt; kein spielinhalte/, keine .bat/.sh/.exe/.gml/.py; alle 123919 Dateien des Spielarchivs gehasht, 0 Treffer. Partner (eigener Baukasten, eigene Spielkopie) baute mit dem einen Schritt `erweiterung-vom-partner-einbauen` ein (Fassung 4, Kennung gleich, Paket byteweise gleich zur Autorin). Koop: beide Spiele auf der Wiese, beide sehen Ort und Bäckerin (t4-01, t4-02), Spielerfenster zeigt je den anderen. Kein Hinweis auf ungleiche Erweiterung in Spiel- oder Relay-Log. |
| 5 Entfernen | PASS (ein Punkt offen) | `6-erweiterung-entfernen` sichert Stände, stellt Paket nach ext-sicherung, Mods-Ordner nur noch "Multiplayer". Spielstart ohne Erweiterung: Errors=0, nur der bekannte Steam-Hinweis des Labors; älterer Stand (Frühling 25, Jahr 1, Lvl 2) lädt (t5-02). Schalter "Extension (test)" steht aus mit Hinweis "Needs the extension package (see the guide)" (t5-01). Offen: Einschalten nicht ausprobiert (mein Tastenversuch traf einen anderen Eintrag). |

## Fehler und Unklarheiten (Anleitung = A, Werkzeug = W)

Schwer (Spiel bricht beim Start ab, Prüfen meldet nichts):
- F4 W/A: Eigenes Gegenstandsbild `bilder/gegenstaende/<kennung>.png` baut MOMI nur ein, wenn der Name mit `spr_` beginnt. Ohne das fehlt es im Archiv, das Spiel bricht ab ("entry ... not found in archive"). Prüfen und Einbau melden OK; Kap. 14 nennt weder `spr_` noch `icon_sprite`. Auch fehlt ein `<name>_outline.png`: Spiel loggt "No outline for ..." (läuft weiter).
- F5 A/W: Beispiel in Kap. 8 mit `sprecher: baeckerin` bricht das Spiel ab (unbekannte `speaker_id`; nur Spielfiguren wie `adeline` gehen). Prüfen (R21) sagt nichts; auch ein erfundener Sprecher in Gesprächen oder Szenentabelle besteht die Prüfung.
- F6 W/A: Essen (`restore = "dish"`, essbar) ohne `recipe` bricht das Spiel ab ("... recipe, but it has none"). R24 prüft das nicht, "Typische Fehler" nennt es nicht. Neu-anlegen erzeugt Gegenstand ohne Rezept; die Vorlage hat eines.

Mittel / Hinweise:
- F1 W: Unter Linux fragt `7-neu-anlegen.sh` nichts ab (nur mit Argumenten); Kap. 5/7 beschreibt Eingabeaufforderungen. Ausgabe zeigt Pfade mit Backslash.
- F2 A: Kap. 5 nennt die Ebenen "Boden 2" und "Boden 3"; die Vorlage hat Boden, Deko unten, Über der Figur, Sperrfläche.
- F3 W: Pfadlängen-Hinweis nennt "C:\Mistria-Baukasten" auch unter Linux.
- F7 W/A: Die Tor-Beschriftung gilt je Ort einmal (erste Tür mit `beschriftung`); im Dorf steht beim eigenen Torbogen "Gate (placeholder)" aus dem Beispiel-Tor. Anleitung schweigt dazu.
- F8 A: Figurengröße "ungefähr 30x40" passt nicht zu Ari (ca. 24 Pixel hoch); die 54 Pixel hohe Bäckerin wirkt doppelt so groß. Vergleich mit Ari fehlt.
- F9 W: Herzmeldung der Beispielfigur ist englischer Platzhalter ("Placeholder: ..."); `text_herzen` kommt in der Anleitung nicht vor.
- F11 W: Katalog Figuren und Objekte ohne Vorschaubilder (leere Kästchen); Gegenstände, Kachelsätze, Orte haben Bilder.

Laborabweichungen (keine Fehler): `--ohne-start` statt Steam-Start; Fortsetzen statt neuem Spiel "Test"; ein per Link gesetzter Mods-Ordner lässt MOMI scheitern ("Could not find a mods folder"), echter Ordner nötig (F10, nur Labor).

## Rest

Fotos nur als JPEG, keine Spielinhalte oder Paketdateien im Commit. Lab zurückgestellt, `probe`-Ordner entfernt (die Autoren-Arbeit liegt damit nicht mehr vor; nur Fotos und dieser Bericht bleiben).
