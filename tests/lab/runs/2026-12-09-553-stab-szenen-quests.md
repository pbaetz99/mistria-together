# 09.12.2026 int/5.5.3-stab Laborlauf Szenen und Quests (Spur s553-lab-szenen-quests, Labor 5)

Stand int/5.5.3-stab bc8b3a1 (3d6a323 plus stab/5.5 bis adb616f), Mod per `tools/deploy.sh` aus dem Arbeitsbaum, Titel "Mistria Together v5.5.3". Zwei echte Spiele, a Host, b Joinerin, Relay-Port 7782. Nichts gepusht, hochgeladen oder ausgerollt. Fotos: `docs/ext-poc/553/szenen-quests-*.jpg`.

| Fall | Ergebnis | Messung |
|---|---|---|
| 1 Skip durch den Partner schliesst das eigene Skip-Popup | PASS | Szene `adeline_quest_board` auf beiden, Esc auf a und b (beide Popups offen), E nur auf a: 0,8 s danach ist das Popup auf b zu (kein zweites Fenster, `skip-popup-zu-nach-a-b`), Szene bei beiden zu Ende (Log "Cleaning up scene" je einmal), b lebt, `mp_lab_where` antwortet, `error_log.json` beider Seiten unveraendert |
| 1b Gegenrichtung | PASS | E nur auf b, Popup auf a nach 0,8 s zu (`skip-rev-popup-zu-nach-b-a`), beide Szenen zu Ende, error_log unveraendert |
| 1c Gleichzeitig | PASS | E auf a, 0,4 s spaeter E auf b: beide Szenen zu Ende, kein Fehler, error_log unveraendert (`skip-gleichzeitig-ende-b`) |
| 2 Siegel-Opfergabe der Joinerin (Erde) | PASS | Quest `the_earth_tablet` Stufe 1 auf beiden, Siegelspeicher a: lantern_moth x1, b legt stone_loach x3 (Rezept insgesamt 4), `mp_lab_seal_offer earth` auf b: nach 5 s laeuft `break_earth_seal` auf a und b (Log "Running mist scene" bei beiden, `sc` bei beiden, `hold` bei b), nach Szenenende beide stage "none", done true, fact 1, seen true, Erfolg "the_earth_seal" bei beiden. Gold 700 und Ansehen 52 bleiben (diese Quest hat keine Goldbelohnung, nicht weiter geprueft). Fotos `siegel-erde-*` |
| 3 Abgabekiste: Host aendert, offenes Menue der Joinerin | PASS | Quest `repair_the_mill` Stufe 1, b oeffnet die Kiste mit E (leer, 0/150 Holz), a legt Holz x20 (`mp_lab_box`): nach 6 s zeigt b im offenen Menue Holz 20/150. a legt Stein x40: b zeigt beide Stapel, Stein 40/200. a nimmt das Holz zurueck (`mp_lab_box_put` -20): b zeigt nach 6 s nur Stein 40/200, Holz 0/150. Kisten a und b gleich (`mp_lab_box`), error_log unveraendert. Fotos `abgabekiste-b-*` |

## Nicht gemessen oder mit Einschraenkung
- Wassersiegel (der urspruengliche Befund): der Siegelspeicher Wasser stand durch den Spielstand schon bei lantern_moth 2, stone_loach 2 (Rezept zaehlt 4 Stueck, `can_be_completed` verlangt genau die Summe), `mp_lab_seal_offer water` startete darum keine Szene. Es gibt keinen Helfer, der den Speicher verkleinert; ich habe keinen eingebaut. Erdsiegel deckt denselben Pfad (`sgo` der Joinerin mit spaeter Quest) ab, wie im Bericht 2026-12-08-stab55 (rot am Erdsiegel).
- Der erste Erdlauf endete ohne Eingabe: Log "Running mist scene" bis "Cleaning up scene" innerhalb weniger Bilder, kein Textfenster (`line` null, `n` 0), beide done true. Ein zweiter Lauf (Quest neu gestartet, Szene unseen) lief ueber Textfenster (Priestess, `n` 1, E noetig) und endete nach E-Eingaben bei beiden. Ursache des ersten schnellen Endes nicht geklaert (davor hatte ich in diesem Spiel mehrere Szenen per Skip uebersprungen: earth_seal, full_restore; ein Rest-Skip ist denkbar, nicht belegt). Ein gezielter Nachweis nach Skip gelang nicht, weil der Trigger beim Versuch nicht sofort startete.
- Nebenbefund Zweitlauf, vermutlich Laborartefakt: ich hatte die schon erledigte Quest `the_earth_tablet` auf a und b von Hand neu gestartet (`quest start`, ein Zustand, den das Spiel nie erreicht). Danach war sie auf a erledigt (stage "none"), auf b blieb stage 1 (nach 8 s weiter so). Im sauberen Erstlauf waren beide gleich. Kein Befund, aber bei Ansicht des Quest-Abschluss-Sync merken.
- Hinweis: eine Hochzeit mit dem eigenen Kalender (Spielstand hatte einen Verlobten) lief im Verlauf ungewollt ab, nachdem E-Tasten das Hochzeitstag-Fenster des Hosts bestaetigt hatten; Hochzeitsszene auf beiden, ich habe sie per Skip beendet, ein Hochzeitsfoto-Fenster erschien nur auf a. Nicht Teil dieses Auftrags, kein Fehler beobachtet.
- Nicht geprueft: Skip mit der Romantik-Warnung, Windows, Angebot der Joinerin ueber den echten Knopf Offer, Wartepfad (Host mit offenem Fenster), uebrige Siegel.

## Labor-Hinweise
- Die Spieluhr laeuft trotz `mp_lab_clock_stop` ueber Nacht weiter; nach jedem Tageswechsel neu setzen (`mp_lab_clock_stop 1 28800`). Lange Pausen fuehren zur Ohnmacht um 2:00 (Szene `full_restore`).
- E in der Naehe des Bettes oeffnet "Bed ... Sleep"; E neben der verlobten Figur kann deren Hochzeitstag-Fenster oeffnen. Dialoge im Haus mit E schliessen, sonst mit Esc.
- Titelweg: `up552.sh`-Reihenfolge, aber b erst klicken, wenn sein Titel steht (b blieb zuerst auf "Waiting for your partner to start the game"; Neustart nur von b und erneuter Weg Co-op, Join a farm half).

## Aufraeumen
Spiele und Relays per `lab.sh stop` beendet (exakte Pidfile-PIDs), `restore-s553sq.sh` in Labor 5: "restore OK lab5", Vergleich leer, keine Prozesse. Nicht geprueft: Windows.
