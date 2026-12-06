# Laborlauf 06.12.2026 – Spur spiel-mine (Zweig lab/b4-spiel-mine, Basis release/5.2-beta4)

Freies Spielen zu zweit im Labor (a = ich als Host, b = Mitspielerin als Joinerin, beide Linux-Labor, Port des Laborpaars), Schwerpunkt Mine, Kampf, Erkunden. Startstand aus der Beta-4-Startsicherung, Relay Release-Build (0 Fehler), Mod mit `tools/deploy.sh` ins Labor, nach jeder Behebung neu deployt und neu gestartet (jeder Neustart lädt den Morgenstand). Gespielte Tage: Frühling 25 bis Sommer 3, Saisonwechsel inklusive.

## Ergebnisse je Checklistenzeile (docs/PLAN-BETA4-REVIEW.md Abschnitt 4)

| Zeile | Ergebnis |
|---|---|
| Titel → Co-op → Beitritt, Ankunft (Rauchtest) | OK: beide verbunden (`mp_lab_presence` cur 1 auf beiden), Joinerin übernimmt die Welt (`world applied: 26/26 locations`), kein ERROR außer dem bekannten `steam.rs:46` (Labor ohne Steam). |
| HUD-Anzeige, „wartet im Bett“ (B7) | Fehler, behoben: Liegt sie schon auf dem Tagesende-Bild (ohnmächtig um 2:00, oder nach dem Tod in der Mine aus der Klinik nach Hause geschickt), zeigte mein HUD nur ihren Namen. Jetzt „… is waiting in bed“ (Commit 03873e8, Bildschirmfoto nach Neustart geprüft). |
| Partner auf der Karte, Mine (MM7) | Nur teilweise: Sie in der Mine, ich in den Narrows mit offener Karte: Narrows-Tab grün. Nicht eindeutig, weil ich selbst auf derselben Seite stand. |
| Tagesende: 2:00, beide schlafen | OK: Sie in der Mine, ich im Bett („The night starts when you're both in bed.“), Uhrsprung beim Host, beide ohnmächtig bzw. im Bett, nächster Morgen gleich (`cal` beider Seiten gleich, Gold 700/700). Ebenso beide in der Mine auf verschiedenen Ebenen um 2:00, und ich in der Mine, sie draußen. |
| Museum und Siegel | OK (Teil): Artefakt (ancient_gold_coin) von ihr gespendet: bei mir `donated: true` binnen 3 s. Grabstelle am Strand von ihr mit der Spitzhacke zerstört: bei mir `dig_site_destroyed` an derselben Zelle. |
| Intro und Szenen gemeinsam (G1, G2, L9, L10) | OK: Szene `adeline_quest_board` wartet in der Stadt auf sie („waits for the partner“), startet auf beiden, Auswahl bei mir erscheint bei ihr, beide frei danach. Die Szene spricht jede Seite mit dem eigenen Figurennamen an. |
| Dorfbewohner (NS1, NS2, NS10, NS15) | Fehler, drei Abstürze der Joinerin, zwei behoben, NPC-Sync bis zur Klärung abgeschaltet (siehe Befunde 4 bis 6). |
| Saisonwechsel Frühling → Sommer | OK (Teil): Pflanze auf dem Hof wird auf beiden zu `wilted_plant`, Kalender gleich. |
| Leistung | Nur beobachtet: Host-Takt im Stillstand höchstens etwa 12 ms (Job `fact_read`), beim Ortswechsel einmal 429 ms. Nicht Teil dieser Spur. |

## Ergebnisse im freien Spiel (Mine, Kampf, Erkunden)

| Ablauf | Ergebnis |
|---|---|
| Beide in der Mine, gleiche Ebene | Fehler (offen): Jeder hat seine eigene Mine. Auf Ebene 1 stehen beide an derselben Stelle und sehen einander nicht; Felsen bei mir abgebaut, bei ihr unberührt (Bildschirmfotos). |
| Fortschritt der Tiefen | Fehler, behoben: Sie erreichte Ebene 7 (Index 6), mein Spielstand blieb bei `maximum_mines_level` 0 (aus den Autosaves gelesen). Jetzt übernimmt jede Seite die tiefere Ebene der anderen über out.json (`mdl`): nach dem Neustart bei mir `max: 6`, später sie Ebene 9, bei mir binnen 2 s `max: 8` (Commit 9a8069f). |
| Einer oben, einer unten | OK: HUD zeigt den Partner, Uhr der Joinerin folgt dem Host, Karte ohne Fehler. |
| Kampf | OK (lokal): Schwert per Maus, Treffer kostet sie Leben (76 → 52), Fass zerbrochen, kein Fehler im Log. Der Partner sieht Monster und Treffer nicht (Teil von „eigene Mine“). |
| Steine abbauen | OK (lokal): Spitzhacke, Ausdauer 75 → 72, Felsen weg. |
| Tod in der Mine (Leben 0) | Joinerin: Klinik-Szene, dann nach Hause, ihr Tag endet (Spielregel), sie wartet auf dem Tagesende-Bild bis ich schlafe. Ich bekomme „… went to bed.“ und jetzt den HUD-Hinweis. Host ebenso, sie spielt mit eigener Uhr weiter. Kein Fehler. |
| Ausgang über die Leiter | OK: „Return to Surface“, Ankunft am Mineneingang. |
| Sammeln (Forage) | OK: Kichererbse von ihr aufgehoben, bei mir sofort weg, nur sie hat sie. Gleichzeitiges Aufheben derselben Pflanze: nur eine Seite bekommt sie (b 1, a 0), beide sehen denselben Zustand. |
| Angeln | Fehler, behoben: Beide angeln nebeneinander, die Partnerin sah meine Angel, aber keinen Schwimmer. Jetzt trägt out.json `bob` (x, y, Sprite), der Geist zeichnet den Schwimmer; nach dem Einholen verschwindet er bei beiden (Commit 12a8ba8, Bildschirmfotos beider Seiten). |
| Käfer fangen | Nicht geprüft (Netz gegeben, kein Fang versucht). |
| Truhen in Mine/Wildnis | Nicht geprüft: die Laborstände haben keine Lagertruhe im Inventar; die Mine schließt Truhen aus (Code). |
| Reisen zwischen allen Gebieten, weit auseinander | Mit NPC-Sync drei Abstürze der Joinerin (Befunde 4 bis 6); ohne NPC-Sync Rundgang über alle Gebiete stabil (Dauerlauf unten). |

## Befunde und Commits

1. **Minentiefe nicht geteilt** (live auch): Die Weltkopie trägt `max_dungeon` nur Host → Joinerin; ihre tiefere Ebene kam nie beim Host an. Behebung: `mdl` in out.json, `mp_mine_depth_adopt` hebt die eigene Ebene auf die des Partners (nur Zahl, bis `MAX_DUNGEON_FLOOR`). Commit 9a8069f.
2. **HUD sagt nicht, dass sie schon wartet** (nur Beta 4): Anzeige „bed“ nur bei `zw`, nicht bei `zz`. Commit 03873e8.
3. **Schwimmer des Partners fehlt** (live auch, nur Optik): Commit 12a8ba8. Eigener `try` beim Zeichnen, damit ein fremder Sprite den Geist nicht abschaltet.
4. **Absturz Joinerin: Bewohner am Kartenrand** (nur Beta 4, NPC-Sync): Die Zeile des Hosts für einen gehenden Bewohner trägt die Eintrittsstelle (Kartenrand). Die Joinerin setzte sie dorthin, ihr Gehirn plante von dort, „sprang“ in den Nachbarraum (77 Warnungen „adeline is jumping“) und stürzte mit Instanz im Raum in `PathfindingAgent.gml:60` ab (`bad object undefined`, error_log.json). Behebung: gehende Bewohner (`ar` 0) in einem anderen Raum nicht an die Randstelle setzen, nur den Zeitplan übernehmen. Commits 74ff5bb und 5f77100 (der erste rief `interrupt_npc` auf eine gehende Instanz, Absturz `PathfindingAgent.gml:72`, der zweite räumt die Instanz vorher weg wie `npcs_time_jump`).
5. **Fehlversuch** (zurückgenommen): Neuplanung beim Ende des Folgens (117cad9) führte zu `Location database mismatch` (Absturz). Zurückgenommen mit 9f975f9.
6. **Absturz Joinerin: „dell cannot get to their destination“** (nur Beta 4, NPC-Sync, vor meinen Änderungen vorhanden): Nach dem Folgen plant ein Bewohner von der letzten Host-Probe vor der Gasthaustür, kein Weg, Absturz `par_NPC.gml:174`. Außerdem je Raumwechsel 5 bis 10 Zeilen `ERROR … we lost our path somehow?` (PathfindingSubTree.gml:94), weil das Folgen `itinerary` jedes Bild leert. Mit `npc_sync` aus: gleicher Ablauf ohne Absturz und ohne diese Fehler. Behebung für heute Abend: NPC-Sync ist aus, solange die Konfiguration ihn nicht einschaltet. Commit ff101ff. Die eigentliche Ursache bleibt offen (unten).

Commits gesamt: 9a8069f, c32d769 (test: Laborhilfen), 03873e8, 94942e8 (test: Laborhilfe), 12a8ba8, 74ff5bb, 5f77100, 117cad9, 9f975f9, ff101ff.

## Offen

- **Gemeinsame Mine**: Jeder hat eine eigene Mine (`MpManager.gml` schließt den Dungeon in Scan und Geist aus; `create_dungeon_itinerary` und `build_dungeon_room` würfeln je Spieler). Vorschlag: Der Host legt die Etagenliste des Tages fest (Raum und Art je Ebene, ein Seed) und schickt sie einmal; die Joinerin nimmt sie beim Betreten; `build_dungeon_room` mit Seed aus Tag und Ebene; out.json bekommt die Ebene, der Geist erscheint auf gleicher Ebene; Fels- und Leiterereignisse je Ebene wie die Hof-Ereignisse; Monster zuletzt (Host führt, Positionen wie die NPC-Proben). Mehrtägige Arbeit.
- **NPC-Sync**: Ursache von Befund 6 offen. Vorschlag: Beim Ende des Folgens den Bewohner wie bei `npcs_time_jump` neu setzen (Instanz weg, Daten auf den letzten erreichten Zielpunkt der Zeitplanaktion, dann Weg simulieren), nie von einer Folgeprobe an einer Tür planen; `itinerary` nicht jedes Bild leeren, sondern das Gehirn mit `brain_dead` anhalten. Erst danach `npc_sync` wieder als Standard.
- **Ernte, während der Host schläft**: Sie erntete eine Rübe (Bild: Rübe über dem Kopf), danach `turnip` 0 im Inventar und die Pflanze in den Daten noch da. Nicht nachgestellt (Pflanzen sind mit dem Sommer verwelkt); vielleicht war die Pflanze nicht reif. Bitte in der Hof-Spur prüfen.
- **Tod in der Mine beendet ihren Tag**: Spielregel, sie wartet dann bis zur Nacht. Mit dem HUD-Hinweis bekomme ich es mit; kein Eingriff.

## Laborfallen (neu)

- `gamescopectl screenshot` lieferte zweimal das Bild eines anderen Laborspiels (anderer Tag, anderes Gold). Rahmenzähler und `Errors` in der MMAPI-Leiste mit dem eigenen Spiel vergleichen; eigene Schnappschüsse ohne `lab.sh shot` vorher löschen (die Datei wird verspätet geschrieben).
- Ziffern und `t` über xdotool kommen im Spiel nicht an; Bewegung, `e`, Escape und die Maus (Taste 0,12 s halten) schon. Werkzeuge über `mp_lab_use_item <item> dx dy` mit der Maus über der Zielzelle.
- Die Laborstände haben keine Spitzhacke, Angel, Netz oder Schaufel: `mp_lab_give pick_axe_worn 1` usw. (geht mit jedem Neustart verloren).
- `e` direkt nach dem Aufwachen öffnet „Bed“ oder „Save Game“, ein überzähliges Escape das Tagebuch; beides pausiert und hält die Uhr der Joinerin an.
- Konsolen-`goto` während einer gemeinsamen Szene lässt die Joinerin abstürzen (`Std.gml:440`); echte Spieler können das nicht, nur Laborfehler.
- Grabstellen sind unsichtbar; `mp_lab_find_obj dig 200`, `mp_lab_stand cx cy` stellt eine Kachel darunter.

## Dauerlauf mit dem Endstand

Endstand (ff101ff, NPC-Sync aus) etwa 9 Minuten: beide reisen getrennt durch Hof, Stadt, Strand, Narrows, Westruinen, Ostweg, Haydens Hof, Tiefwald (zehn Stationen je knapp eine Minute), beide werden um 2:00 an verschiedenen Orten ohnmächtig, beide „Next Day“, Sommer 4 auf beiden (`cal` gleich). log.txt beider Seiten: 0 ERROR (außer `steam.rs:46`), beide Spiele laufen, beide verbunden (`cur` 1). Die Minentiefe steht nach der Nacht in beiden Autosaves auf 8. Endzustand des Labors: Sommer 4 morgens, beide im Haus, keine Menüs offen.

Übersprungen: Käfer fangen, Lagertruhen in der Wildnis, Fest. Risiko: NPC-Sync ist für 6.0.0 aus (Dorfbewohner laufen wie in 5.2-beta3 je Seite selbst).

## Stufe: Review-Befunde nachziehen

| Befund | Ergebnis |
|---|---|
| 9a8069f: Solo-Tiefe der Joinerin landet im Spielstand des Hosts (MEDIUM) | Bestätigt und behoben (Commit 17efe2d). Nachgestellt auf dem alten Stand: Joinerin mit `mp_world_adopted` false und Tiefe 15 (MMAPI-`set`), ich bei 8: binnen 3 s bei mir `max: 15`, ihr out.json `mdl 15`. Ursache: `mp_world_apply` nahm beim ersten Beitritt `max(eigene, Host)`, und `mp_write_state` schickte `mdl` auch aus ihrer eigenen Welt. Behebung: die erste Weltkopie übernimmt `max_dungeon` des Hosts unverändert (`_first`), danach wie bisher `max()`; `mdl` schickt nur der Host oder eine Joinerin mit übernommener Welt (sonst `undefined`, `mp_mine_depth_adopt` prüft `is_real`). |

Nachtest nach Deploy und Neustart (beide Laborspiele, gmlcheck OK):

| Schritt | Ergebnis |
|---|---|
| Joinerin nicht übernommen, Tiefe 15; ich 8 | OK: bei mir bleibt `max: 8`, ihr out.json `mdl` null. |
| Erste Weltkopie (`mp_lab_resync`, `world applied: 26/26 locations`) | OK: bei ihr `max: 8` (vorher wäre es 15 geblieben), `adopted: true`, out.json `mdl 8`. |
| Übernommene Welt, sie geht tiefer (9) | OK: bei mir binnen 3 s `max: 9`; zweite Weltkopie (nicht die erste) lässt ihr `max: 9`. |
| Ich gehe tiefer (10) | OK: bei ihr binnen 3 s `max: 10`. |
| Fehlerlage | OK: `error_log.json` beider Seiten unverändert, keine Absturzbilder, MMAPI-Leiste `Errors=0`. Danach beide Tiefen auf 8 zurückgesetzt, beide frei beweglich, kein Menü offen. |

Live-Zweig: 9a8069f liegt nicht auf release/5.2-beta3; das `max()` beim ersten Beitritt liegt dort zwar auch (MpWorld.gml), wirkt aber nur auf die Weltkopie der Joinerin (ihr Aufzug reicht tiefer als meiner), kein Absturz, kein Hotfix nötig. Wird 9a8069f als Hotfix ausgerollt, dann nur zusammen mit 17efe2d.

Laborfalle (neu): Nach einem Neustart liest der Host einmal das liegengebliebene out.json der Joinerin aus der vorigen Sitzung (neuer Zeitstempel gilt als frisch). Mit dem MMAPI-`set` gesetzte Labortiefen überleben so den Neustart; vor dem Neustart zurücksetzen.
