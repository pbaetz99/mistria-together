# Labortest Erweiterungs-Baukasten, Mod-Seite (09.12.2026)

Zweig `feat/ext-kit` (ab `int/5.5.2-ext` f1e1fdf, dazu Cherry-Pick der Kartenkorrektur e5e8ddd), Stand der Mod-Pakete M1 bis M7 plus Labor-Ops. Labor 9, Lab-Relay Port 7786, a = Host, b = Joinerin, zwei echte Spiele (gamescope). Bereitstellung mit `tools/deploy.sh --ext` (Variante B und C mit einem Checkout im Scratch, der dasselbe `mod/` und ein geaendertes `mod-ext/` hat). Nichts ausgerollt, nichts gepusht, nur freies Labor.

Der Entwurf `plans/ext-kit.md` fehlte; die Pakete M1 bis M7 sind aus dem Auftrag und den beiden Kritiken abgeleitet.

## Ergebnis auf einen Blick

| Fall | Ergebnis | Beleg |
|---|---|---|
| S1 Scheibe 1: Tor, Dorf, Gespraech, Laden, Queststufe, Tageswechsel | PASS | s1-01 bis s1-11 |
| M1 Kopf, Kennung, Schalter aus = keine Wirkung | PASS | Kennung `slice1:90.2739.1817.19.2388191415` auf a und b gleich; Schalter aus: kein Tor-Koerper, keine Figur, kein Stand, 0 Monster, 0 Vogelplaetze, 0 Platten |
| M1 unbrauchbares Paket (format = 2) | TEILWEISE | Log `package found, unusable: format 2, this mod reads 1`, Erweiterung bleibt aus; der Stand mit Erweiterungsinhalt laedt dann nicht (Invalid Save, vc-01), Hinweis-Toast im Spiel nicht gesehen (kein ladbarer Stand ohne Inhalt) |
| M2 Tueren aus Tabelle | PASS | Tor mit Koerper und Bedingung (Szene oeffnet es), natuerlicher Weg durch das Tor, Ankunft auf der Strasse (x 23, y 258); Variante B: neue Tuer `zurueck` nur aus der Tabelle, Dorf nach Stadt (vb-01, vb-02) |
| M3 Figuren aus Tabelle | PASS | vier Figuren aus der Tabelle (drei mit Herzen, Bauleiterin als Redner ohne Herzen), Plaene, Gespraeche und Regeln greifen; Variante B: Bauleiter steht den ganzen Tag am Teich (Position 756,427), Herztext "Variant B" |
| M4 Laeden aus Tabelle | PASS | Stand und Regal (s1-07); Zustand `late` um 18:46 laut Zeiten; Variante B: Kraemer `early` um 10:00 (von 11 bis 12), Schmied offen |
| M5 Welt aus Tabelle | PASS | Kraut und Erz an den Punkten, 2 Monster, Vogelplaetze; Variante B: 1 Monster, 1 Vogelplatz (anzahl aus Tabelle) |
| M5 Musik aus Tabelle | TEILWEISE | die Regelfunktion antwortet je nach Fakt mit der Spur der Tabelle (Variante B: Player Home Day); das Spiel wertet den Filter nur im Dungeon-Zweig aus (bekannt aus Labor 7), draussen kein Effekt |
| M6/M7 Story aus Tabelle | PASS | Briefe, Quests, Szenen, Brett, Kiste, Ziele und Gespraechsregeln laufen aus `story.toml`/`figuren.toml`: Tor-Szene, Strassenquest mit Spendenkiste und Meldungen, Reparaturszene auf beiden Spielen, Begruessung 3/3 mit Folgebrief und Brett-Aushang, Meldungstexte aus der Tabelle (Variante B, vb-03) |
| Variante B: gleiche GML, geaenderte Tabellen | PASS | andere Kennung `variantb:90.2739.1817.19.1675719073` auf a und b gleich, Laeden, Tuer, Figurenplan, Welt, Texte wie oben |
| Labor zurueckgespielt | PASS | `restore OK lab9`, Unterschied leer |

## Im Einzelnen

S1: Brief ueber `bridge`/`mail` zugestellt, Quest gestartet, Szene `mt_s1_gate` auf beiden (s1-02), Tor oeffnet (Fakt), a laeuft durch das Tor ins Dorf und steht auf der Strasse (s1-03). Bauleiterin spricht `wait` (s1-04), Spenden in die Kiste mit Meldung "Placeholder: Road repair, wood 10/20, stone 10/20" (s1-05, die Reihenfolge ist die Schluesselreihenfolge), `done`-Gespraech (s1-06) schliesst die Quest ab, Szene `mt_s1_repair` laeuft auf beiden und setzt den Fakt `mt_s1_road_fixed`. Aelteste startet die Begruessung per Regel (`starte`, s1-08), Bau, Kraemer und Aelteste gegruesst, Zaehler 3 von 3, Quest erledigt (s1-09, s1-10). Tageswechsel (`clock jump 25 55`): Tag 26, Brief 2 (Brot) und Brettaushang `mt_s1_herbs`/`mt_s1_parcel` da, `err` leer, Kraut und Erz an ihren Punkten (s1-11).

Verdopplung: die Probe in `paket.toml` liest 1. Inline-Arrays kommen einfach an, nur `[[tabelle]]` kommt doppelt (die Strassenquest hatte 4 statt 2 Stufen, bis `quests.toml` auf Inline-Array umgestellt war). Folge: Kit-Regel "nur Inline-Arrays", Pruefwerkzeug soll `[[` ablehnen.

## Befunde

1. Strassenquest hatte `[[mt_s1_road.stages]]` und lief mit 4 Stufen; behoben durch Inline-Array (`quests.toml`), Kit-Regel dokumentiert in `docs/ext-kit/mod/TABELLEN.md`.
2. `audio.music_selector` wirkt nur im Dungeon-Zweig; die Musik-Tabelle ist gebaut und geprueft, aber draussen ohne hoerbaren Effekt. Ortsmusik: `music` in `momi/locations/*.toml`.
3. Laborhandhabung: nach einem Neustart des Spiels blockiert "I overslept..." die Eingabe; das Spiel startet beim Betreten des Platzes die Vanilla-Szene `adeline_quest_board` (Tutorial-Szene mit Gespraechen); beides sind Spiel-Eigenheiten, nicht des Mods. Mehrfaches `e` auf einer Dialogauswahl waehlt "Placeholder: How is it going?" immer wieder; "Goodbye" mit `Down Down e`.
4. Alte Laborskripte `tests/lab/ext-slice1/ap1-start.sh` und aeltere Berichte nennen `mp_lab_dorf`; die Funktion heisst jetzt `mp_lab_exs` (Ops `bridge`, `mail`, `start`, `done`, `fact`, `scene`, `dep`, `road`, `reset`, `tp`, `xy`, `go`, `switch`, `music`, `status`).
5. Nicht getestet: Hinweis-Toast bei unbrauchbarem Paket im Spiel, Dungeon-Musik, Zusammenspiel zweier verschiedener Pakete auf einem Partner (nur Vergleich der Kennung), Plattenziel (`ziele.zusammen`) und Herzszene im Lauf (in der Tabelle, aber nicht gespielt), Laden-Tuer `haus` mit Eintritt (nur Zustand).

## Fotos

`docs/ext-kit/mod/`: s1-01 bis s1-11 (Scheibe 1), vb-01 bis vb-03 (Variante B), vc-01 (unbrauchbares Paket).

## Labor zurueckgespielt

Ja: Spiele und Relays beendet (Labor-Skript `stop`, nur eigene PIDs), `restore-extkit.sh` meldet "restore OK lab9", Unterschied zur Sicherung `backup-extkit` leer.
