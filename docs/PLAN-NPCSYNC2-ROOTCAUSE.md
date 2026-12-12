# Dorfbewohner-Sync: Ursachenanalyse der Abstürze bei der Joinerin (06.12.2026)

Gegenstand: `mod/gml/MpNpc.gml`, Stand `release/5.2-beta4` (r52b4, Blob `09e41a6`, gleich `3780ede`) plus alle Commits auf den
Laborzweigen seit `3780ede`, die die Datei berühren: lab6 `93633ab`, `8a1914f`, `311aff7`; lab7 `9759da4`, `efd7192`;
lab8 `74ff5bb`, `5f77100`. Nur gelesen, nichts im Repo geändert.

**Zeilenangaben.** `M:<n>` = Zeile im Merge-Stand. Er entsteht mit `git merge-file` aus den drei Laborständen über die gemeinsame
Basis `3780ede`. Genau ein Konflikt tritt auf (in `mp_npc_unfollow`, lab6 gegen lab7). Er wurde von Hand so aufgelöst, dass beide
Zweige erhalten bleiben (`mp_npc_drop` aus lab7, `else if … mp_npc_adopt` aus lab6). `r52b4:<n>` = Zeile im Zweigstand ohne Fixes.
Spielcode-Angaben beziehen sich auf die Spiel-Referenz `assets/gml/{scripts,objects}/…` (Build 25915137), MMAPI auf
`momi-0.18.0/assets/gml/scripts/mmapi/…`.

**Gemeinsame Ursache vorweg.** `assert`, `assert_eq`, `assert_neq`, `assert_defined`, `crash` und `impossible` sind im GML nirgends
definiert. Es sind native Funktionen der Rust-Engine. Jede verletzte Spiel-Vorbedingung in der Wegfindung beendet deshalb den
Prozess. Kein `try/catch` des Mods sieht das, also zählt auch `MP_NPC_FAIL_MAX` nicht mit. (Annahme, gestützt auf die Labor-Abstürze
an `PathfindingUtils.gml:20` und `PathfindingAgent.gml:60`.) Dazu kommt: `npcs_on_step` und die Instanz-Schritte laufen im
Game-`step`, der Mod-Rahmen dagegen im Game-`begin_step` (`mmapi.gml:199-201`, `MpBoot.gml:72`). Fehler, die ein Mod-Eingriff
vorbereitet, schlagen also erst im Spielcode zu, außerhalb jedes Mod-`try`.

---

## 1. Katalog: jede Stelle in MpNpc.gml, die ins Spiel eingreift

| # | Stelle | Funktion | Was sie tut | Herkunft |
|---|---|---|---|---|
| E1 | M:57-64 | `mp_npc_drop` | Instanz: Blackboard `dummy_exit_condition = Never`, `change_state_instant(Dummy)`, `move_spd.set_zero()`, `instance_destroy()` | lab7 `9759da4` |
| E2 | M:140 | `mp_npc_hold_apply` | `brain.ticks_until_run = max(…, 30)` (Gehirn anhalten, auch für reine Daten) | r52b4 |
| E3 | M:146-150 | `mp_npc_hold_apply` | Instanz in Default/Pathfinding: `Dummy` mit Ausgang `Never`, Tempo 0, `set_cardinality` zum Sprecher | r52b4 |
| E4 | M:156 | `mp_npc_release` | `ticks_until_run = 0` (Gehirn sofort) | r52b4 |
| E5 | M:159 | `mp_npc_release` | Daten in anderem Raum: `mp_npc_drop` (E1) | lab7 `9759da4` |
| E6 | M:162-163 | `mp_npc_release` | `set_animation`/`set_cardinality` zurück, `fsm.change_state(Pathfinding` falls `itinerary`, sonst `Default)` | r52b4 |
| E7 | M:203-204 | `mp_npc_stop` | alle Halte lösen (E4-E6), alle Verfolgungen beenden (E14-E16). Aufruf bei Szene, Partner weg, Schalter aus, `obj_ari` fehlt (M:186-188) | r52b4 |
| E8 | M:287 | `mp_npc_ingest` | neuer Host-Token: `mp_npc_follow_end` (E14-E16), auch während Pause | r52b4 |
| E9 | M:325 | `mp_npc_join_tick` | ruft `mp_npc_adopt` nach Schonfrist (300 ms / 3 s / 6 s / 15 s Reise, M:320-324) | r52b4, lab6 `93633ab`, `311aff7` |
| E10 | M:334-337 | `mp_npc_adopt` (gefolgt, gleicher Raum) | `T2R.schedule_reload(i, name, CLOCK.time, ar)` und `interrupt_npc`, **Instanz bleibt bestehen** | r52b4 |
| E11 | M:342-355 | `mp_npc_adopt` (anderer Ort, Host unterwegs) | ohne Zeitplan-Unterschied: nichts. Mit Unterschied: `location_position.pos = (Instanz.x, Instanz.y)`, `instance_destroy`, `mp_npc_unfollow`, `schedule_reload(…, had_arrived=false)`, `interrupt_npc`, `brain_dead=false`, `ticks_until_run=0`, `simulated_distance_traveled=0` | lab8 `74ff5bb`, `5f77100` |
| E12 | M:357-361 | `mp_npc_adopt` (allgemein) | bei `!_dloc`: `location_position.pos = (Instanz.x, Instanz.y)`, dann `mp_npc_drop` (E1) | r52b4, lab7 |
| E13 | M:362-372 | `mp_npc_adopt` (allgemein) | `mp_npc_unfollow`; `pos = (w.x, w.y)` bei `!_dloc && ar==1`; `location_position = new LocationPosition(w.loc, (w.x, w.y), w.di)` bei `_dloc`; `schedule_reload(name, CLOCK.time, ar)`; `interrupt_npc`; `brain_dead=false`; `ticks_until_run=0`; `simulated_distance_traveled=0`. Danach erzeugt `npcs_on_step` die Instanz neu, wenn der Ort ihr Raum ist | r52b4 |
| E14 | M:466-469 | `mp_npc_unfollow` | `ticks_until_run=0`; Daten nicht in ihrem Raum: `mp_npc_drop` | r52b4, lab7 |
| E15 | M:470-471 | `mp_npc_unfollow` | Daten hier, Host-Zeile woanders: `mp_npc_adopt(…, _dloc=true, _dsch=false)` (rekursiv: adopt ruft wieder unfollow) | lab6 `311aff7` |
| E16 | M:473-477 | `mp_npc_unfollow` | Daten- **und** Instanzposition auf die letzte Host-Probe `(bx, by)`, `clear_all_reservations` | r52b4, lab7 `efd7192` |
| E17 | M:415, M:438 | `mp_npc_ingest_p` | Host in anderem Raum: `follow_end`; volle Probe ohne diesen Bewohner: `unfollow` (E14-E16). Läuft in `mp_tick`, **auch bei `game_paused()`** | r52b4 |
| E18 | M:495 | `mp_npc_follow_one` | Daten nicht hier (Tür-Ausgang): nichts tun, `n_door++` | lab6 `8a1914f` |
| E19 | M:496-499 | `mp_npc_follow_one` | neue Instanz: `clear_all_reservations` | r52b4 |
| E20 | M:500-501 | `mp_npc_follow_one` | `itinerary = undefined`, `ticks_until_run = max(…, 30)`, jedes Bild | r52b4 |
| E21 | M:502-506 | `mp_npc_follow_one` | Pathfinding: `change_state_instant(Default)`, `anim_speed = 1` | r52b4 |
| E22 | M:507-512 | `mp_npc_follow_one` | Dummy (Eingangsweg): `try_take("start_dummy_walk")`, Tempo 0, `change_state_instant(Default)` | r52b4 |
| E23 | M:514-518 | `mp_npc_follow_one` | Instanz `x/y/position` = geglättete Host-Probe; **Datenposition** = rohe Host-Probe `(bx, by)` | r52b4 |
| E24 | M:519-520 | `mp_npc_follow_one` | `set_cardinality`, `animation = …`, `update_animation()` | r52b4 |
| E25 | M:533 | `mp_npc_frame` | Host nicht im Raum, Probe 8 s weg: `follow_end` | r52b4 |
| E26 | M:543 | `mp_npc_frame` | Daten nicht hier: `unfollow` (also E14, Instanz sofort weg) | lab7 `9759da4` |
| E27 | M:403 | `mp_npc_probe_tick` (Host) | liest **alle** `par_NPC`-Instanzen, auch im Eingangs- oder Ausgangs-Dummy (reiner Lesezugriff, bestimmt aber E23) | r52b4 |

Host-seitig greifen nur E2 bis E6 (Halt) ein. Alle übrigen Stellen laufen nur bei der Joinerin.

---

## 2. Vorbedingungen: wann das Spiel selbst diese Eingriffe macht

### 2.1 Feste Regeln des Spiels (aus dem Code belegt)

| Nr | Spiel-Invariante | Beleg |
|---|---|---|
| G1 | Eine Instanz steht genau dann im Raum, wenn die Daten in diesem Raum sind. **Einzige Ausnahme:** der Gang durch die Tür hinaus. Dann sind die Daten schon im nächsten Raum (`advance_path`), und die Instanz steht im `Dummy` mit `Timer(60)`, dessen Rückruf sie zerstört | `NpcDatabase.gml:61-65`, `par_NPC.gml:226-257`, `par_NPC.gml:916-923`, Skript `__use_door` `Std.gml:1225-1246` |
| G2 | `Pathfinding` beginnt nur, wenn (a) Datenort == aktueller Raum (sonst nativer Assert), (b) Instanz und Datenposition höchstens etwa 1,4 px auseinander liegen (sonst nur Fehlerlog, Absturz nur mit `DEBUG_ASSERTIONS`), (c) das aktuelle `itinerary`-Element einen lokalen Weg hat. Fehlt (c), folgt `crash`, außer auf Farm und Haus | `PathfindingUtils.gml:4-26`, `par_NPC.gml:158-175` |
| G3 | Ein neuer Weg (`calculate_map_path`) beginnt bei `me.location_position`. Liegt das erste Teilstück in einem anderen Raum, „springt“ der Bewohner. Hat er dabei eine Instanz im aktuellen Raum, ruft das Spiel `pathfinding_agent.move_along_path()` auf. Das geht nur, wenn die Instanz schon einen Pfad hatte (`agent.itinerary`), sonst Laufzeitfehler bei `PathfindingAgent.gml:60` | `PathfindingSubTree.gml:31-60`, `PathfindingAgent.gml:59-72` |
| G4 | Zeitplan wechseln oder neu starten und `interrupt_npc` nur, wenn **keine Instanz im aktuellen Raum** steht. `SwapSchedule` wird für einen Bewohner im Raum aufgeschoben (`swap_schedule_request`) und erst ausgeführt, wenn er den Raum verlassen hat. Der Zeitsprung zerstört zuerst die Instanz. Laden (`deserialize` mit `schedule_reload`) geschieht vor dem Raumaufbau | `T2r.gml:1216-1229`, `NpcDatabase.gml:54-57`, `NpcDatabase.gml:117-124`, `Npc.gml:772-776`, `LoadGame.gml:455-460` |
| G5 | `location_position` kommt immer aus Spielquellen: eine Trellis-Marke (Zeitplanziel oder Abfahrt), ein Knoten des Kartenwegs (`advance_path`: Start im nächsten Raum, also Tür oder Rand) oder eine Stelle, die die Instanz im Raum selbst gegangen ist. **Nie** Raum-ID A zusammen mit Koordinaten aus Raum B | `T2r.gml:1349-1356`, `NpcDatabase.gml:161-196`, `NpcDatabase.gml:336`, `PathfindingSubTree.gml:103-111`, `PathfindingUtils.gml:107-110` |
| G6 | Eingang: nur eine **neu** in `npcs_on_step` erzeugte Instanz bekommt `look_for_entry_transition`. Sie startet bis 32 px außerhalb des Raums bzw. in der Tür, steht im `Dummy` mit Ausgang `Position(Marke)` und wechselt erst an der Marke in Pathfinding oder Default. Beim Raumstart (`npcs_on_room_start`) gibt es keinen Eingangsweg: Ein Bewohner mitten im Weg erscheint mit seinem `itinerary` direkt in `Pathfinding` | `NpcDatabase.gml:62-65`, `NpcDatabase.gml:278-290`, `par_NPC.gml:47-100`, `par_NPC.gml:575-595`, `par_NPC.gml:1028-1033` |
| G7 | Halt im Spiel: Ein Gespräch friert **alle** Instanzen über die globale Pause ein (`non_cutscene_pause`). `Dummy` mit `Never` setzt das Spiel nur vor einer Szene ein (Gesprächsaktion `Cutscene`, Verabredung); danach führt MIST | `par_NPC.gml:1594-1605`, `Pause.gml:18-21`, `T2r.gml:1074-1079`, `Dates.gml:194-196` |
| G8 | Vor einem Zeitplanwechsel wird die Aktivität zurückgesetzt. Der Zeitsprung lässt Bewohner mit laufender Aktivität aus | `T2r.gml:1314-1318`, `NpcDatabase.gml:175-177`, `NpcDatabase.gml:304` |
| G9 | Die Uhr springt nur vorwärts und dann immer über `npcs_time_jump`. Rückwärts ist ein Assert | `Clock.gml:15-22`, `NpcDatabase.gml:103` |
| G10 | Die Gehirn-Sperre über `ticks_until_run` ist keine harte Sperre. Ist `brain_dead` gesetzt und `schedule_will_execute` oder `needs_brain()` (Aktivität `Traveling`) wahr, setzt das Spiel `ticks_until_run = 0` und lässt das Gehirn sofort laufen | `NpcDatabase.gml:69-81`, `ActivitiesAndRoutines.gml:222-226` |
| G11 | Ist ein Teilstück zu Ende, das nicht das letzte ist, muss die Datenposition eine Tür- oder Randmarke sein, sonst `assert_defined` bzw. `impossible` | `par_NPC.gml:220-259` |

### 2.2 Je Eingriff: wann das Spiel ihn selbst macht und was dabei gilt

| Eingriff | Spiel macht es selbst | Was dabei gilt | Verletzt im Mod, wenn … |
|---|---|---|---|
| E1 Instanz zerstören | Zeitsprung `NpcDatabase.gml:118-121`; `spawn_npc` `NpcDatabase.gml:355-357`; Tür-Ausgang-Rückruf `par_NPC.gml:919-921`; Fallen-Teleport `PathfindingSubTree.gml:52-57` | Danach gilt G1: Liegen die Daten im Raum, erzeugt `npcs_on_step` sofort eine neue Instanz **an der Datenposition** (mit Eingangsweg nach G6, falls die Position eine Marke ist). Datenposition muss also ein gültiger Startpunkt sein | E12/E11 schreiben vorher die Instanzposition in die Daten (siehe L-N2, L-N3) |
| E2/E3 Halt (`Dummy` mit `Never`) | `T2r.gml:1076-1079`, `Dates.gml:194-196` | Instanz in Default oder Pathfinding, Daten im Raum, danach übernimmt eine Szene | Halt auf einen Bewohner, dessen Daten später den Raum wechseln (E5 deckt das jetzt ab) |
| E4/E6 Halt lösen, `change_state(Pathfinding)` | Dummy-Ausgang `par_NPC.gml:590-595`; Neustart `PathfindingSubTree.gml:64-66` | G2: Daten hier, Instanz gleich Datenposition, `itinerary`-Element im Raum. Annahme: die Instanz ist während des Halts nicht gelaufen, Position stimmt | E10/E13 ändern während des Halts Zeitplan oder Ort |
| E10 `schedule_reload` + `interrupt_npc` **mit Instanz** | **nie** (G4) | Spiel: kein Wechsel unter einer lebenden Instanz | immer, wenn der gefolgte Bewohner im gemeinsamen Raum Namen oder `ar` ändert |
| E11 Unterwegs neu planen | `npcs_time_jump` `NpcDatabase.gml:117-205`: Instanz zerstören, unterbrechen, Ort = Zeitplan-Abfahrt (Trellis), `simulate_pathfind` bis jetzt, `spawn_npc`, `run_brain` | Ort nur aus Trellis-Marke oder Wegknoten (G5) | Mod kopiert `(Instanz.x, Instanz.y)` in die Daten, auch wenn die Instanz im Eingangs- oder Ausgangs-Dummy steht oder die Daten-ID ein anderer Raum ist |
| E12/E13 Ort setzen + `schedule_reload` + Gehirn-Neustart | Laden: `Npc.gml:754`, `Npc.gml:776`, `LoadGame.gml:459`; Tagesbeginn `NpcDatabase.gml:333-336`; Tausch `T2r.gml:1349-1366` | Keine Instanz (Laden vor dem Raum; Tausch nur außerhalb), Ort aus Spielstand oder Trellis | Ort `(w.x, w.y)` ist die rohe Host-Datenposition: unterwegs ein Wegknoten (Rand oder Tür) **ohne** `itinerary`. Daraus folgt der Sprung (G3) |
| E15 unfollow → adopt (Tür) | — | wie E13 | siehe L-N1 (im Merge wirkungslos) |
| E16 Daten = letzte Probe, Instanz = letzte Probe | MIST setzt Instanz und Daten gemeinsam `Std.gml:472-473`, `Std.gml:770`; das Gehen gleicht Daten an Instanz an `PathfindingUtils.gml:107-110` | Position ist eine begehbare Kachel im Raum, auf der die Instanz wirklich steht | Probe stammt von einer Host-Instanz im Eingangs- oder Ausgangs-Dummy (L-N3) |
| E20/E21 `itinerary = undefined`, Pathfinding → Default | nur Fehlerfall auf der Farm `par_NPC.gml:166-172`; `itinerary = undefined` beim Ankommen `par_NPC.gml:209`, über `interrupt_npc` `NpcDatabase.gml:95-99` | Instanz bleibt im Raum, Daten im Raum | Daten schon im nächsten Raum (jetzt durch E18/E26 abgefangen) |
| E22 Eingangs-Dummy → Default | **nie**; der Eingang endet nur über `Position` `par_NPC.gml:575-595` | — | jedes Mal, wenn ein Bewohner den gemeinsamen Raum betritt |
| E23 Datenposition = Host-Probe | Daten = eigene Instanzposition `PathfindingUtils.gml:109-110` | gleiche Kachel wie die Instanz, begehbar | Probe ist ein Eingangs- oder Ausgangspunkt außerhalb des Rasters oder eine bei ihr belegte Kachel |
| E24 Blick/Animation | `set_cardinality`/`set_animation` an vielen Stellen | Annahme: jede Animation des Hosts gibt es auch bei ihr (gleiche Daten). Teller- oder Glas-Instanzen von Ess- und Trink-Aktivitäten fehlen bei ihr (`par_NPC.gml:668-672`) | nur optisch |
| T2R (`schedule_reload`, `schedule_current_action_has_arrived`, `schedule_name`) | — | **Annahme (nativ, nicht lesbar):** `schedule_reload` setzt nur den Zustand und führt keine Aktionen aus; `had_arrived` legt fest, ob die aktuelle Aktion als angekommen gilt | — |
| `hyperpath_calculate_map_path` / `_local_path` | `Pathfinding.gml:56-160` | **Annahme (nativ):** Ein Start außerhalb des Raster-Rechtecks, auf einer belegten Kachel oder auf einer Randmarke liefert entweder einen Fehler (dann `crash` `par_NPC.gml:174`), einen ersten Abschnitt im Nachbarraum (dann Sprung nach G3) oder eine Panik in Rust | — |

---

## 3. Lücken: Zustände, die die Joinerin über den Sync erreicht und die eine Vorbedingung verletzen

### 3.1 Die fünf bekannten (Labor 06.12.2026)

| Nr | Zustand | Verletzt | Fix |
|---|---|---|---|
| L1 | Ein gefolgter Bewohner geht durch eine Tür hinaus. `follow_one` zwingt ihn auf Default, das Gehirn plant aus dem Nachbarraum, obwohl die Instanz hier steht | G1, G2a | lab6 `8a1914f` (M:495), überdeckt von lab7 M:543 |
| L2 | Die Host-Instanz ist durch die Tür gegangen. Die letzte Probe liegt auf der Türkachel, das Folgen endet, das Gehirn plant ab der Türkachel | G2c, G3, G5 | lab6 `311aff7` (M:470-471), **im Merge wirkungslos**, siehe L-N1 |
| L3 | Der Host verlässt die Stadt. Eine Instanz, deren Daten woanders sind, wird gelöst oder zerstört, ohne vorher im Dummy zu stehen, und startet einen Weg aus dem falschen Raum | G1, G2a | lab7 `9759da4` (E1, E5, E26) |
| L4 | Ein Bewohner wird auf den Rand gesetzt, über den der Host-Bewohner hereinkam (Zeile `ar==0`). Kartenweg vom Rand, Sprung, Instanz ohne Pfad, `move_along_path` | G3, G5 | lab8 `74ff5bb` (M:342-343) |
| L5 | `interrupt_npc` auf eine gehende Instanz: Zustand Pathfinding ohne Pfad | G4 | lab8 `5f77100` (M:344-355) |

### 3.2 Neu gefundene Lücken

**L-N1 Die Fixes heben sich im Merge gegenseitig auf (hoch, Absturz).** Der Tür-Fix aus lab6 (`311aff7`, M:470-471) ruft
`mp_npc_adopt(…, _dloc=true, _dsch=false)` auf. Der Fix aus lab8 (`74ff5bb`, M:342-343) kehrt bei `_dloc && _w.ar == 0 && !_dsch`
sofort zurück. Ein Bewohner, der durch eine Tür geht, ist unterwegs, also gilt fast immer `ar == 0`. Folge: Das Folgen ist beendet,
die Datenposition steht auf der letzten Probe, also auf der Türkachel (E23). Die Instanz steht im Default ohne `itinerary`, und
`ticks_until_run` ist 0. Das ist genau der Zustand L2. Danach setzt `join_tick` nie neu, denn mit `ar==0` und ohne Zeitplan-Unterschied
greift die 15-s-Reisefrist, und `adopt` kehrt jedes Mal zurück. Wer die fünf Fixes nur zusammenführt, bekommt den lab6-Absturz zurück.

**L-N2 Koordinaten aus zwei Räumen (hoch, Absturz).** Zwei Stellen in `adopt` (M:344-346 aus lab8 und M:357-359) schreiben
`(Instanz.x, Instanz.y)` in `location_position`. Sie prüfen dabei nur `_dloc` (Datenort gegen Host-Zeile), nicht ob die Daten im
aktuellen Raum liegen. Steht die Instanz im Ausgangs-Dummy, sind ihre Daten schon im nächsten Raum (G1). Dann trägt der Datensatz die
Raum-ID B mit Koordinaten aus Raum A. Der nächste Kartenweg startet an einem Punkt, den es in B nicht gibt. Verletzt G5; Folgen nach
Annahme: Sprung nach G3 oder Fehler in Rust (`Pathfinding.gml:124-135`).

**L-N3 Übergangspunkte werden zur Datenposition (hoch, Absturz).** Der Host schickt in seinen Proben auch Instanzen im Eingangs- oder
Ausgangs-Dummy mit (M:403). Die stehen bis 32 px außerhalb des Raums oder in der Türöffnung (`par_NPC.gml:52-79`). Bei der Joinerin
schreibt `follow_one` diese Werte als **Datenposition** (M:518). Jedes Ende des Folgens startet das Gehirn dann von dort: Host trennt,
Probe 8 s weg, Szene beginnt, Host verlässt den Raum, Token wechselt. Dasselbe passiert in `adopt`, wenn die eigene Instanz der
Joinerin gerade im Eingangs-Dummy steht (M:346, M:359). Das ist die Oberklasse von L2 und L4. Verletzt G2c, G3, G5.

**L-N4 Eingriffe während Pause, Gespräch oder Überblendung (mittel bis hoch).** `join_tick` und `frame` prüfen `game_paused()`,
`mp_local_only()` und `mp_fade` (M:304, M:530-536). Andere Wege prüfen das nicht und greifen trotzdem in Instanzen ein:
`mp_npc_ingest_p` (M:415, M:438: `follow_end` und `unfollow`, dazu über E15 `adopt` und `drop`), `mp_npc_ingest` (M:287),
`mp_npc_holds_tick` mit `release` und `drop` (M:167-176, auch aus `mp_npc_on_hold`) und `mp_npc_stop`. Sie laufen in `mp_tick` und
damit in jedem Sync-Tick, auch bei geöffnetem Textfeld. Spricht die Joinerin gerade mit einem Bewohner und der Host verlässt den Raum,
zerstört der Sync den Gesprächspartner mitten im Gespräch. Danach greifen `talk`/`receive_gift` und die Gesprächsaktionen
(`T2r.gml:1074-1079`) auf eine fehlende Instanz zu.

**L-N5 Die Gehirn-Sperre gilt nicht immer (mittel, Absturz über L-N3).** Gefolgte und gehaltene Bewohner werden über
`ticks_until_run ≥ 30` gesperrt (E2, E20). `npcs_on_step` hebt das auf, sobald `brain_dead` gilt und `schedule_will_execute` oder
`needs_brain()` wahr ist (G10, `NpcDatabase.gml:70-78`). Dann setzt das Gehirn ein `itinerary`, und `Default.step` wechselt nach
`Pathfinding` (`par_NPC.gml:144-147`), bevor `follow_one` im nächsten `begin_step` zurücksetzt. Liegt die Datenposition in diesem
Moment auf einem Übergangspunkt (L-N3), stürzt das Spiel ab. Andernfalls gibt es nur das Log „Database mismatch“
(`PathfindingUtils.gml:8-13`).

**L-N6 Zeitplanwechsel unter einer lebenden Instanz (mittel).** E10 (M:334-337) ruft `schedule_reload` und `interrupt_npc` für einen
gefolgten Bewohner auf, der im Raum bleibt. Das Spiel tut das nie (G4); es schiebt den Wechsel auf, bis der Bewohner außer Sicht ist.
Folge: `on_arrived_at_next_location` und `pathfind_complete` gehen verloren. Beim Ende des Folgens startet das Gehirn mit einem
Zustand, den das Spiel so nicht erzeugt hätte.

**L-N7 Die Aktivität bleibt stehen (mittel, Abweichung).** `adopt` setzt Ort und Zeitplan, aber nicht
`activity_handler.reset()`. Das Spiel setzt die Aktivität zurück bzw. überspringt solche Bewohner (G8). Eine Aktivität im Zustand
`Traveling` lässt ihr Ziel als `next_location` im Blackboard und erzwingt nach G10 das Gehirn. Die Aktivitäten selbst werden nicht
übertragen (die Zeilen enthalten nur `loc, x, y, ar, nm, di`).

**L-N8 Zeitplan-Aktionen nur bei der Joinerin (mittel, Abweichung, Flip-Flop).** Ein Gespräch oder Geschenk der Joinerin führt ihre
T2-Aktionen aus, etwa `SwapSchedule` (aufgeschoben, solange der Bewohner bei ihr im Raum ist, `T2r.gml:1216-1229`) oder `Cutscene`.
Der Host erfährt davon nichts. Später führt sie `perform_schedule_swap` lokal aus, die Host-Zeilen setzen den Zeitplan zurück, und
der vom Gespräch gewollte Wechsel geht verloren.

**L-N9 Uhr ohne Zeitsprung, auch rückwärts (mittel).** Ihre Uhr wird direkt gesetzt: `CLOCK.time = s.clk` (`MpManager.gml:476`)
und bei der Weltkopie (`MpWorld.gml:435`). Das geht auch rückwärts, um bis zu eine Schreibperiode, und wenn sie selbst gesprungen
ist, auch weiter. Das Spiel springt nur vorwärts und nur über `npcs_time_jump` (G9). Ihre eigenen Zeitsprünge laufen lokal und
unabgestimmt: Rezept mit Dauer (`Recipe.gml:303-306`), Verschlafen (`AriUtils.gml:129`), Szenenende (`Mist.gml:943-948`). Danach
liegt ihr T2-Zustand vor der Uhr. Springt der Host, hat sie nichts Entsprechendes; ihre Gehirne holen die fälligen Einträge
nacheinander nach.

**L-N10 Tageswechsel ohne frische Liste (niedrig bis mittel).** Der Plan verlangt nach dem Tageswechsel „erst Weltkopie, dann
S-Vollbild“ (`docs/PLAN-NPCSYNC.md` Abschnitt 4). Der Code schickt eine Vollliste aber nur bei neuem Token (r52b4:245-250 bzw.
M:264-269), und die Zeilen tragen keinen Tagesstempel. `mp_npc_apply` nimmt Zeilen auch während `mp_local_only()` an. Bleibt ein
Bewohner über den Tageswechsel an Ort und Name gleich, wird keine neue Zeile gesendet, und ein Wunschwert vom Vortag kann nach ihrem
`npcs_on_new_day` (`NpcDatabase.gml:292-351`) übernommen werden.

**L-N11 Rekursion und doppelte Platzierung (niedrig).** `adopt` ruft `unfollow` auf (M:349, M:362), `unfollow` ruft wieder `adopt`
auf (M:471). Die Rekursion endet, weil `fol[i]` vorher gelöscht wird. Trotzdem wird derselbe Bewohner in einem Aufruf zweimal gesetzt,
und `n_adopt` zählt doppelt. Außerdem räumt lab8 mit einem bloßen `instance_destroy` ab (M:347), während lab7 überall `mp_npc_drop`
eingeführt hat.

**L-N12 Raumwechsel der Joinerin, während ein Bewohner hereinkommt (mittel).** Betritt sie einen Raum, erzeugt
`npcs_on_room_start` die Bewohner **ohne** Eingangsweg (G6). Steht deren Datenposition aus einer Übernahme oder aus L-N3 auf einer
Rand- oder Türmarke und fehlt ein `itinerary`, plant das Gehirn einen Kartenweg vom Rand. Folge: Sprung, und die Instanz hat noch nie
einen Pfad gehabt (G3, der lab8-Mechanismus, diesmal über den Raumwechsel). `74ff5bb` deckt nur den Weg über `adopt` ab. Während der
Überblendung (`mp_fade`) pausiert nur `join_tick`, nicht `ingest_p` (L-N4).

**L-N13 Szene beginnt (niedrig bis mittel, nicht belegt).** `mp_npc_stop` → `follow_end` schreibt die letzten Host-Proben in
Bewohner, die ihre eigene MIST-Szene gerade setzt (`Std.gml:760-771`). Die letzte Probe des Hosts vor seinem eigenen Stopp kann
bereits Positionen aus der Szene enthalten.

**L-N14 Kachel bei ihr belegt (niedrig, Annahme).** Eine Host-Probe auf einer Kachel, die bei ihr belegt ist: Festebene an einem
anderen Kalendertag während des Tageswechsel-Verzugs, andere Möbel im Haus. Der lokale Weg schlägt dann fehl, und
`par_NPC.gml:174` stürzt ab. Ausnahme Farm und Haus: Dort wird der Fehler verworfen (`par_NPC.gml:166-172`).

**L-N15 Ehe und Mitbewohner je Spielstand (niedrig).** `is_roommate()` hängt am Status im eigenen T2 (`Npc.gml:633-637`). Die
Host-Zeilen setzen den Ehepartner des Hosts mit Mitbewohner-Zeitplan auf die Farm. Bei ihr ist der Status ein anderer. Ihr Gehirn läuft
dann einen Zeitplan, der zum Status nicht passt (auf Farm und Haus fängt das Spiel Wegfehler ab, `par_NPC.gml:166-172`). Die
Hochzeit selbst ist eine Szene und gehört dem Gleichschritt.

### 3.3 Die gefragten Fälle zugeordnet

| Fall | Ergebnis |
|---|---|
| Tageswechsel | L-N10; dazu L-N9 (Uhr) |
| Szene | L-N13; Szenen-Sperre `mp_npc_scene()` greift, aber der Stopp schreibt noch Positionen (E7) |
| Festival | Kein eigener Weg: Fest-Zeitpläne kommen über Zeilen, Fest-Szenen über die Szenen-Sperre. Restrisiko L-N14 (Festebene, wenn die Tage abweichen) |
| Host trennt | L-N1 und L-N3 über `mp_npc_stop` → `follow_end` (M:186-188, M:204) |
| Zeitsprung | L-N9 (Host springt: bei ihr nur direkte Uhr; sie springt: lokal, dann Rücksprung) |
| Bewohner betritt ihren Raum, während sie wechselt | L-N12, dazu L-N4 |
| Gleichzeitige Gespräche | Gleicher Bewohner: `on_hold` übergeht ihn, wenn sie selbst spricht (M:124-125); bekanntes Rennen NS7. Neu: L-N4 (der Sync zerstört ihren Gesprächspartner) |
| Haus oder Geschäft geschlossen | Keine eigene Lücke gefunden; Türen öffnen für Bewohner unabhängig vom Spieler (`par_NPC.gml:236-244`). Fällt unter L-N3 (Türpunkte) |
| Hochzeit | Szene (Gleichschritt); L-N15 (Mitbewohner-Status) |
| Geschenk in verschiedenen Räumen | Beim Host nur Daten-Halt (E2), Sperre löchrig (L-N5, harmlos ohne Instanz); bei ihr L-N8 (Gesprächsaktionen nur lokal) |

---

## 4. Entwurf: wenige feste Regeln, die nur Spielzustände zulassen

### 4.1 Zustände je Bewohner (bei der Joinerin, jeden Takt aus dem Spiel abgeleitet, nicht gespeichert)

| Phase | Bedingung (nur lesen) | Wer führt |
|---|---|---|
| `WEG` | keine Instanz im Raum | Daten; der Mod darf Daten setzen |
| `RAUS` | Instanz da, Daten in anderem Raum (G1: Ausgangs-Dummy) | Spiel (bis Rückruf zerstört) |
| `REIN` | Instanz im `Dummy`, Ausgang `Position`, nicht von uns gehalten (G6) | Spiel (bis zur Marke) |
| `RAUM` | Instanz in Default oder Pathfinding, Daten hier | Spiel oder Folgen |
| `HALT` | von uns gehalten (`Dummy`, `Never`) | Mod |

Unterscheiden lassen sich die Phasen mit `fsm.current_state_id()`, `fsm.current_state().active` (Dummy läuft) und
`location_position.location_id`. Halte führt der Mod selbst in `_st.holds`.

### 4.2 Regeln

- **R1 Zeitplan und Ort nur in `WEG`.** `schedule_reload`, `interrupt_npc`, Ort setzen und Aktivität zurücksetzen passieren nur ohne
  Instanz (G4). Ist eine da (`RAUM`/`HALT`): erst `mp_npc_drop`, dann setzen. Das ist das Zeitsprung-Muster
  (`NpcDatabase.gml:118-124`); `npcs_on_step` erzeugt die Instanz danach selbst, mit Eingangsweg, falls der Ort eine Marke ist.
  In `RAUS`/`REIN` wartet der Mod, höchstens etwa 2 s (60 Bilder plus Türwartezeit), dann `drop`.
- **R2 Orte nur aus Spielquellen.** Beim Platzieren schreibt der Mod nie rohe Koordinaten. Er nimmt das Ende von
  `perform_schedule_swap` (`T2r.gml:1349-1366`): Zeile angekommen (`ar==1`), dann Ort = Trellis von
  `T2R.schedule_current_action(i).point`. Unterwegs: Ort = Trellis von `T2R.schedule_prior_destination(i)`, dann
  `start_schedule_pathfind` + `simulate_pathfind(i, item.time, CLOCK.time, calculate_map_path(…))` wie im Spiel. Das macht E11/E12/E13
  ohne Instanz-x/y (behebt L-N2, L-N3 in `adopt`, L4, L5). Ohne `process_t2_action`, also ohne doppelte Nebenwirkungen.
- **R3 Ortsabweichung allein löst keine Übernahme aus, solange der Host-Bewohner unterwegs ist.** Nur Name oder `ar` erzwingen R2.
  Das ist die Linie von `74ff5bb`, verallgemeinert: Mit R2 rechnen beide Seiten den Weg zeitbasiert, die Orte laufen also nicht
  dauerhaft auseinander.
- **R4 Folgen nur in `RAUM` und nur mit begehbaren Proben.** Der Host schickt keine Instanz mit `Dummy && active` (Ein- oder
  Ausgangsweg), Änderung in M:403. Die Joinerin folgt nur Instanzen in Default oder Pathfinding und zwingt nie einen `REIN`-Dummy auf
  Default (E22 entfällt, das Spiel beendet den Eingang selbst). `bx/by` ist damit immer eine Position, auf der eine Host-Instanz
  wirklich ging.
- **R5 Ende des Folgens = Ort aus R2 oder letzte begehbare Probe, nie ein Weg aus fremdem Zustand.** Ist die Host-Zeile im selben
  Raum und ohne Zeitplan-Unterschied, setzt `unfollow` Instanz und Daten auf `bx/by` (wie `efd7192`). Sonst markiert es den Bewohner
  „setzen“, und R1/R2 erledigen das (kein rekursives `adopt`; behebt L-N1, L-N11).
- **R6 Eine Tür für alle Schreibzugriffe.** Alles, was Instanzen oder Daten ändert, läuft über eine Funktion pro Bewohner, die nur in
  `join_tick`/`frame` aufgerufen wird. Die gilt nur, wenn `!game_paused() && !mp_local_only() && mp_fade == undefined &&
  !mp_npc_scene()`. Abrufer wie `ingest_p`, `ingest`, `holds_tick` und `stop` setzen nur Absichten (behebt L-N4, L-N13). Ausnahme
  `stop` bei Trennung: Folgen und Halte vergessen, beim nächsten erlaubten Bild R5.
- **R7 Kein Zeitplanwechsel unter einem gefolgten Bewohner.** Unterschiede bei Name oder `ar` werden gemerkt und erst bei
  `unfollow` oder `WEG` angewandt, wie das Spiel `swap_schedule_request` aufschiebt (behebt L-N6). Solange gefolgt wird, bestimmt
  ohnehin die Host-Probe die Position.
  Nachtrag 12.12.2026 (5.5.12, R7a): Ein gefolgter Bewohner übernimmt Name und `ar` des Hosts sofort als Zustand
  (`schedule_reload`, kein Platz, keine Aktion), auch wenn der Host-Bewohner noch läuft. Sein Gehirn ist gesperrt und ohne Weg
  (R10). Vorher wurde der gemerkte Unterschied im Moment des Loslassens als Drop und Platzieren quer durch den Raum angewandt
  (Labor 10: 40 bis 487 px Sprung). Gehaltene Bewohner bleiben bei R7.
- **R8 Die Gehirn-Sperre ist kein Schutz, die Datenposition schon.** Mit R4 ist die Datenposition eines gefolgten Bewohners immer
  begehbar und im Raum. Startet das Gehirn trotz Sperre (G10, L-N5), ist der Weg gültig; `follow_one` setzt im nächsten Bild zurück.
  Zusätzlich beim Folgen `activity_handler.reset()` einmal beim Beginn (G8, L-N7).
- **R9 Tageswechsel = neue Sitzung.** Der Host setzt `_st.tok` bei geändertem `CALENDAR.time` neu, die Joinerin bekommt eine
  Vollliste. Die Joinerin verwirft `want` bei ihrem Tageswechsel (L-N10).

L-N8 (Gesprächsaktionen nur bei ihr), L-N9 (Uhr) und L-N15 (Ehestatus) gehören nicht zum Übergangsmodell. Sie sind Fragen der
Spielstand-Führung und kommen hier nur als offene Punkte vor (siehe 4.5).

### 4.3 Änderungen je Funktion in MpNpc.gml

| Funktion | Änderung |
|---|---|
| neu `mp_npc_phase(i)` | etwa 10 Zeilen, liefert WEG/RAUS/REIN/RAUM/HALT (4.1) |
| neu `mp_npc_place(st, i, w)` | etwa 25 Zeilen: das Ende von `perform_schedule_swap` (R2) mit `schedule_reload` statt `schedule_start`, `activity_handler.reset()`, `interrupt_npc`, `brain_dead=false`, `ticks=0`; nur in WEG aufrufen |
| `mp_npc_adopt` | ein Weg statt drei: Phase RAUS/REIN → später; RAUM/HALT → `mp_npc_drop` + Folgen vergessen; dann `mp_npc_place`. M:334-356 (E10, E11) und die x/y-Kopien M:346/M:359 entfallen |
| `mp_npc_join_tick` | Auslöser nur Name oder `ar` (R3); Bewohner mit `fol` → gemerkt statt adopt (R7); Reise-Frist `93633ab` kann bleiben |
| `mp_npc_unfollow` | nur noch Absicht oder R5-Platzierung; das rekursive `adopt` (M:470-471) entfällt; `drop` bei Daten woanders bleibt (lab7) |
| `mp_npc_follow_one` | Instanz im REIN-Dummy überspringen statt auf Default zwingen (E22 entfällt); Abbruch bei RAUS bleibt (`8a1914f`) |
| `mp_npc_frame` | Zweig `gone_here → unfollow` bleibt (lab7); erledigte Absichten aus `ingest_p` hier anwenden |
| `mp_npc_ingest_p`, `mp_npc_ingest`, `mp_npc_holds_tick`, `mp_npc_stop` | Schreibzugriffe durch Absichten ersetzen (R6) |
| `mp_npc_release` | nur in HALT → RAUM; sonst `drop` (lab7 bleibt) |
| `mp_npc_probe_tick` (Host) | `with (par_NPC)` ohne `Dummy && active` (R4), eine Zeile |
| `mp_npc_host_tick` | Token bei Tageswechsel neu (R9), zwei Zeilen |

### 4.4 Reihenfolge und Aufwand

1. Die fünf Fixes plus `93633ab`/`efd7192` auf einen Zweig bringen und den unfollow-Konflikt so lösen wie hier. Dazu **sofort** L-N1
   beheben: Im Tür-Fall von `unfollow` `mp_npc_place` statt `adopt` aufrufen. 0,5 h. Danach ist der Stand mindestens so sicher wie
   jeder einzelne Laborzweig.
2. `mp_npc_phase` + `mp_npc_place`, `adopt` auf einen Weg (R1, R2, R3). 2 bis 3 h.
3. Host-Probe ohne Übergangs-Dummys, `follow_one` ohne E22, `unfollow` nach R5 (R4, R5, R7). 1,5 h.
4. Absichten statt Schreibzugriffen in `ingest_p`, `ingest`, `holds_tick`, `stop` (R6). 1 h.
5. Token bei Tageswechsel (R9), `activity_handler.reset` (R8). 0,5 h.
6. Kleiner Invariantenprüfer für das Labor (siehe 5.1), dann die Läufe aus Abschnitt 5. 0,5 h Code, etwa ein halber Labortag.

Insgesamt etwa 6 bis 7 h Code und Review, dazu ein halber Labortag. Nach den Regeln aus `CLAUDE.md`: Tests vor dem Code (Prüfer und
Läufe aus 5), Review vor dem Commit.

### 4.5 Was das Modell nicht löst

L-N8 (Gesprächsaktionen der Joinerin bleiben lokal), L-N9 (Uhr ohne `npcs_time_jump`) und L-N15 (Ehestatus je Spielstand) bleiben
Abweichungen ohne bekannten Absturzweg. R2 macht L-N9 weniger schlimm, weil das Setzen zeitbasiert rechnet.

Nachtrag 07.12.2026 (Labor 5, Stresstest Runde 2, freies Spielen): L-N9 hat doch einen Absturzweg, auch ohne Schreiben des Syncs. Der
Host sprang mit `clock jump 23 50` von 12:57pm, bei der Joinerin (in der Stadt) setzte `mp_read_state` nur `CLOCK.time`. Ihre Gehirne holten
die fälligen Einträge in wenigen Bildern nach: holt sprang Laden → Stadt (Instanz an der Ladentür in der Stadt erzeugt) und gleich wieder
Stadt → Laden („was trapped“), die Instanz ging mit den Daten im Laden in Pathfinding: `Location database mismatch` (PathfindingUtils.gml:20),
Absturz. **R12:** Springt die Uhr des Hosts am selben Tag mehr als 30 Spielminuten vor ihre, springt ihre Uhr wie im Spiel mit `CLOCK.jump`
(Clock.gml:15, `npcs_time_jump`); nur kleine Abstände setzt sie direkt.

---

## 5. Stresstest fürs Labor

Werkzeuge: `tools/lab.sh cmd <a|b> "<Konsole>"`, `tools/mmapi.py <a|b> <fn> …`, `tools/lab.sh role`, `tools/lab.sh log`. a = Host,
b = Joinerin. Konsole (`BuggerInitialize.gml`): `goto <ort|npc>` (1627), `clock jump <h> <m>` (1569-1607), `new_day [n]` (321-331),
`manana [n]` (335-379), `t2 schedule <npc> <name>` (718-745, „kann Probleme machen“, nur Host), `npc request_activity` /
`end_activity` (556-573), `minutes_per_day <v>` (2073-2079).

### 5.1 Erfolgskriterium (für jeden Lauf)

- Beide Spielprozesse leben (`lab.sh win` findet das Fenster). Im Log von b steht kein `crash`, `assert`, `Location database
  mismatch` und kein Wegfindungs-`ERROR` (`lost our path`). Nachtrag 07.12.2026: `was trapped and will teleport` zählt nicht mehr als
  Fehler. Das Spiel macht den Fallen-Teleport selbst, auch bei der Joinerin mit ausgeschaltetem Sync (Labor 5, S8-Last, `npc_sync2: false`
  auf beiden Seiten); das Skript zählt ihn nur noch.
- `mp_lab_npc_stats` auf b: `fails` bleibt 0, `off` bleibt falsch.
- Neuer Prüfer `mp_lab_npc_check` (etwa 15 Zeilen in `MpNpc.gml`, nur lesend). Für jeden Bewohner mit Instanz gilt (Daten hier) oder
  (Dummy aktiv). Für jeden Bewohner mit Daten hier gilt: Position im Raster (`GRID.try_node_index_for_room_position` ≠ undefined) und
  keine belegte Kachel. Für jeden gefolgten Bewohner gilt: Instanz in Default. Ergebnis ist die Zahl der Verstöße. Alle 2 s abfragen
  (Schleife um `mmapi.py b mp_lab_npc_check`); Ziel 0 über den ganzen Lauf.
- Danach NS8 (keine Festhänger) und NS1 (gleiche Orte nach 10 s Ruhe) grün.

### 5.2 Abläufe

| Lauf | Zielt auf | Ablauf | Wiederholungen |
|---|---|---|---|
| S1 Tür-Pendel | L1, L2, L-N1, L-N3 | a und b im selben Stadtraum vor einer Tür. Auf a für einen Bewohner im Wechsel zwei Zeitpläne setzen, deren erste Ziele auf beiden Seiten der Tür liegen (`t2 schedule <npc> <A>`, 20 s warten, `t2 schedule <npc> <B>`; die Namen per Tab-Ergänzung der Konsole aus `T2R.schedule_names()` wählen). Der Bewohner geht durch die Tür hin und zurück | 50 Durchgänge, das sind 100 Raumwechsel |
| S2 Host geht mit | L2, L-N1, L-N3 | wie S1, aber a geht direkt hinter dem Bewohner durch die Tür (`goto <npc>`, sobald `mp_lab_npcs <npc>` auf a `loc` ≠ Raum zeigt); b bleibt | 50 |
| S3 Gegenläufig | L3, L-N12, L-N4 | Bewohner wie in S1 im Pendel. a und b wechseln gegenläufig zwischen den beiden Räumen (`goto <raumA>` auf a, gleichzeitig `goto <raumB>` auf b, alle 3 s tauschen) | 50 Wechsel je Seite |
| S4 Eintritt beim Wechsel | L-N12, L-N3 | b steht vor der Tür von Raum X. Sobald `mp_lab_npcs <npc>` auf a zeigt, dass der Bewohner X gerade betritt (`loc` == X, `inst.state` == Dummy), geht b sofort nach X (`goto X`) | 30 |
| S5 Trennen im Folgen | L-N1, L-N3, E7 | a und b in Aldaria, mindestens fünf gehende Bewohner. `lab.sh role a off`, 5 s, `role a host`; einmal genau dann, wenn ein Bewohner im Ein- oder Ausgangsweg ist (Zeitpunkt per `mp_lab_npc_all` auf a: Zustand Dummy) | 30 |
| S6 Zeitsprünge | L-N9, L4, L5 | a und b in verschiedenen Räumen; auf a `clock jump` in 20-min-Schritten von 6:00 bis 24:00. Danach dasselbe mit beiden im selben Raum. Gegenprobe: b springt selbst (Rezept mit Dauer, oder `mmapi.py b global.__clock.jump <t>`) | 54 Sprünge je Variante |
| S7 Tageswechsel mitten im Gang | L-N10, L-N12 | 23:50, mehrere Bewohner unterwegs; a geht schlafen, b bleibt wach bis 2:00; das ganze dreimal hintereinander; dazu `new_day 1` auf a | 10 Tage |
| S8 Beschleunigt | alles | `minutes_per_day 3` auf a und b, beide 20 Minuten im Stadtzentrum, b wechselt alle 30 s per `goto` zwischen drei Räumen | 1 × 20 min |
| S9 Gespräch beim Raumwechsel | L-N4, NS7 | b spricht einen Bewohner an und lässt das Textfeld offen; a verlässt den Raum (`goto farm`) und kommt zurück; danach a und b sprechen im selben 100-ms-Fenster denselben Bewohner an (`lab.sh key a e` und `key b e`) | 20 je Variante |
| S10 Geschenk in zwei Räumen | L-N8, L-N5 | b schenkt im Gasthaus, a auf der Farm; danach Bewohner auf a und b vergleichen (`mp_lab_npcs`) | 10 |
| S11 Szene | L-N13 | eine Bewohner-Szene starten (NS11) und beenden, mit b im selben Raum | 5 |

**Abbruchregel:** Beim ersten Absturz den Lauf stoppen. Gesichert werden `lab.sh log 200` beider Seiten, `mp_lab_npc_all` und
`mp_lab_npcs <npc>` des letzten Bewohners, Laufnummer und Wiederholungsnummer. Erst nach der Behebung von vorn beginnen.

---

Übersprungen: Rust-Teile (`t2_*`, `hyperpath_*`, Assert-Funktionen) nur als Annahme; kein Labor- oder Spiellauf; L-N13, L-N14 und
L-N15 sind nicht im Spiel belegt. Risiko: Ein Zusammenführen der fünf Fixes ohne Schritt 4.4.1 bringt den lab6-Türabsturz zurück
(L-N1).

---

## 6. Gegenprüfung (06.12.2026, zweiter Agent, nur gelesen)

Grundlage: derselbe Merge-Stand (`M:`), nachgebaut mit `git merge-file` aus lab6/lab7/lab8 über `3780ede`, Konflikt wie in Abschnitt 0
aufgelöst. Spielcode aus Build 25915137. Rust-Teile (`hyperpath_*`, `t2_*`) bleiben Annahme.

### 6.1 Belege geprüft

Stimmen (Datei:Zeile und Aussage): G2 (`PathfindingUtils.gml:4-26`, Schwelle `sqrd > 2`, `assert_eq` auf den Raum), G3
(`PathfindingSubTree.gml:31-60`, `PathfindingAgent.gml:59-72`), G4 (`T2r.gml:1218-1229`, `NpcDatabase.gml:54-57`, `:117-124`), G6
(`par_NPC.gml:47-100`, nur Tür- und Randpunkte), G8 (`T2r.gml:1313-1317`, `NpcDatabase.gml:175-177`), G9 (`Clock.gml:15-22`,
`NpcDatabase.gml:103`), G10 (`NpcDatabase.gml:70-78`, `ActivitiesAndRoutines.gml:222-226`), G11 (`par_NPC.gml:220-259`), L-N1 (M:342-343
gegen M:470-471, `fol` vor dem Aufruf gelöscht, `join_tick` setzt wegen 15-s-Frist und M:343 nie neu), L-N2 (M:346, M:359), L-N4
(`mp_tick` ruft `mp_npc_tick` und `mp_read_state` → `mp_npc_apply` ohne Pausenprüfung, `MpManager.gml:156`, `:464`; in `mp_npc_frame`
läuft `follow_end` M:532-533 vor der Überblendungsprüfung M:536).

Ungenau, ohne Folgen für die Ursache: G1 „einzige Ausnahme“ stimmt nicht ganz. Auch der Fallen-Teleport (`PathfindingSubTree.gml:46-57`:
Instanz bleibt 59 Bilder im Raum, Zustand Pathfinding, Daten schon woanders) und `__use_door` in Szenen (`Std.gml:1225-1246`) erzeugen
„Instanz hier, Daten woanders“. Die Phasenregel (Datenort zuerst) fängt beides als `RAUS` ab.

### 6.2 Wo der Entwurf trotzdem einen verbotenen Zustand erzeugt

**W1 R4 filtert die Tür-Wartezeit nicht (hoch, Absturz wie L2).** Beim Tür-Ausgang ruft das Spiel `dummy_walk_out_of_room()` und setzt
`start_dummy_walk` erst nach `nearest.get_wait_time()` über eine Kette (`par_NPC.gml:237-251`). Bis dahin steht die Instanz im Dummy mit
`active == false` (`par_NPC.gml:556`, `:559-561`), auf der Türkachel, Daten schon im Nachbarraum. Beim Rand-Ausgang gilt dasselbe für ein
Bild (`:256-257`, `active` wird erst im nächsten `step` wahr). Der Filter „ohne `Dummy && active`“ schickt genau diese Türkachel als Probe,
`bx/by` liegt wieder in der Tür. **Änderung:** Host-Probe nur für Instanzen mit `me.location_position.location_id == CURRENT_LOCATION_ID`
und Zustand ≠ Dummy (eigene Mod-Halte ausgenommen). Derselbe Fehler steckt im Prüfer 5.1 („oder Dummy aktiv“ meldet die Tür-Wartezeit
fälschlich).

**W2 R2 „unterwegs“ erzeugt die L4-Lage selbst (hoch, Absturz möglich).** `simulate_pathfind` ändert den Ort nur an Knoten: Start,
`advance_path` (Eingangspunkt des nächsten Raums) oder Ziel (`NpcDatabase.gml:378-395`); `itinerary` setzt es nicht. Danach plant das Gehirn
über `next_location` neu, ab diesem Knoten (`PathfindingSubTree.gml:31`). Genau „Daten auf dem Eingangsrand, ohne Weg, Kartenweg ab dort“
hat lab8 als L4 abgestürzt (Kommentar M:339-341). Das Spiel macht `perform_schedule_swap` nur für Bewohner **außerhalb** des Raums
(`NpcDatabase.gml:54`, `T2r.gml:1221`); landet das Ergebnis im aktuellen Raum, erzeugt `npcs_on_step` die Instanz, und ein Sprung trifft
`move_along_path` ohne Pfad (G3). Das Spiel nimmt dieses Risiko selten, der Sync bei jeder Übernahme eines gehenden Bewohners.
**Änderung (R2a):** Nach dem Simulieren prüfen: Ist der Ort ein Tür- oder Randpunkt (`trellis_point_by_location_position` mit
`obj_trellis_point_door`/`_transition`) und liegt `calculate_map_path(ort, ziel).items.get(0).start_location.location_id` in einem anderen
Raum, dann nicht so setzen, sondern auf den vorigen Trellis-Punkt (Abfahrt) oder, wenn der Host `ar==1` meldet, auf das Ziel. Gleiche
Prüfung für jeden anderen Ort, den der Mod schreibt (auch Schritt 4.4.1). Außerdem `simulate_pathfind(…, execute_t2=false)`: Mit dem
Vorgabewert führt eine simulierte Ankunft `process_t2_action` aus (`NpcDatabase.gml:383-389`), entgegen „ohne doppelte Nebenwirkungen“.
Offen bleibt (nativ): ob `schedule_prior_destination` nach `schedule_reload` dasselbe liefert wie nach `schedule_start` plus
`schedule_execute` (`T2r.gml:1353`).

**W3 Die fünf Phasen decken nicht alles ab (mittel bis hoch).** Das Spiel der Joinerin setzt eigene Dummys mit Ausgang `Never`:
Gesprächsaktion `Cutscene` (`T2r.gml:1074-1079`) und Verabredung (`Dates.gml:194-196`). Das ist weder `REIN` (kein `Position`) noch `HALT`
(nicht in `_st.holds`) noch `RAUM`. Fällt es in `RAUM`, zerstört R1 die Verabredung; fällt es unter die 2-s-Regel, ebenso.
**Änderung:** sechste Phase `SPIEL` (Dummy, nicht unser Halt, Ausgang `Never`): keine Schreibzugriffe, kein Zeitlimit. Die 2-s-Regel nur für
Ausgang `Timer`/`Position` und in Bildern zählen, nicht in ms (die Joinerin kann langsamer laufen).

**W4 Proben aus dem alten Raum nach ihrem Raumwechsel (neu, L-N16, mittel, Absturz möglich).** `fol` speichert `bx/by`, aber nicht den Raum
der Probe. Wechselt die Joinerin den Raum, während ein gefolgter Bewohner in denselben Raum geht (sie geht ihm nach; während der Überblendung
läuft `follow_one` nicht, M:536, die Sperre `ticks ≥ 30` läuft ab), dann liegen seine Daten danach in ihrem neuen Raum. `follow_end`
(M:532) führt zu M:473: Daten **und** Instanz bekommen Koordinaten aus dem alten Raum, oder zu M:471 (L-N1). R5 hat dieselbe Lücke („Host-Zeile
im selben Raum“ prüft nicht den Raum der Probe), und R6 verlängert das Fenster, weil die Absicht erst nach der Überblendung angewandt wird.
Gleichzeitiger Raumwechsel beider ist der häufigste Weg dahin. **Änderung:** `fol` merkt `loc` der Probe; R5 schreibt `bx/by` nur, wenn
`f.loc == CURRENT_LOCATION_ID == Datenort`; bei jedem Wechsel von `CURRENT_LOCATION_ID` alle `fol` ohne Schreiben vergessen.

**W5 R6 „nur Absichten“ verliert Halte (mittel, Hänger).** `mp_npc_fail` → `stop` setzt `live=false` und `off=true` (M:82-83, M:209), `mp_npc_reset`
wirft `_st` ganz weg (M:223). Danach laufen `join_tick` und `frame` nicht mehr (M:186, M:526), die Absichten werden nie angewandt. Eine
gehaltene Instanz bleibt im Dummy mit `Never`, also stumm und nicht ansprechbar, bis zum Raumwechsel. **Änderung:** Halte lösen bleibt
synchron in `stop` (das Lösen ist auch in der Pause spielgleich), oder die Liste offener Lösungen liegt außerhalb von `_st` und wird auch bei
`off` abgearbeitet. Das Gleiche gilt beim Szenenbeginn: Folgen dort nur vergessen, ohne R5, weil MIST die Bewohner selbst setzt
(`Std.gml:760-771`); sonst schreibt R5 nach der Szene Positionen von vor der Szene.

**W6 R9 lässt die Joinerin ohne Liste zurück (mittel).** Schläft der Host zuerst, kommt die Vollliste des neuen Tages mit neuem Token, während
die Joinerin noch im alten Tag ist (S7: sie bleibt bis 2:00 wach). Die Zeilen wirken dann auf ihren alten Tag. Bei ihrem eigenen Tageswechsel
verwirft sie `want`, hat das Token aber schon bestätigt, also schickt der Host keine Vollliste mehr (M:264). Bewohner ohne Änderung bleiben ohne
Zeile. **Änderung:** `mp_npc_apply` nur bei `global.mp_host_cal == CALENDAR.time` (dieselbe Sperre wie die Uhr, `MpManager.gml:470-477`); bei
ihrem Tageswechsel zusätzlich `ktok = ""` setzen, damit `nk` nicht passt und der Host neu sendet.

**W7 Reihenfolge und Verlust von Paketen.** Zeilen (`ns`, 6 Bewohner je Takt, mit Quittung) hängen den Proben (`np`, 100 ms) um mehrere Takte
nach. Das führt zu sichtbaren Sprüngen, aber zu keinem verbotenen Zustand, solange W1 und W4 gelöst sind. R5 setzt dann auf eine begehbare
Probe, die spätere Zeile löst R2 aus. Verlorene Vollprobe: Der Bewohner steht bis 4 s (`MP_NPC_PROBE_FULL_MS`) auf der letzten Probe. Das ist
zulässig. Neustart mitten im Gang: Ein neuer Host oder ein Neustart der Joinerin läuft über `ingest` (neues Token) bzw. Laden; sicher, wenn
W5 gelöst ist. R1 muss `drop` und `place` im selben `begin_step` ausführen. Sonst erzeugt `npcs_on_step` die Instanz am alten Ort mit
Eingangsweg, und es entsteht eine Schleife aus REIN, 2 s, drop.

### 6.3 Erreicht der Stresstest jede Lücke?

- **Prüfer zu grob.** Ein Abruf alle 2 s sieht keinen Zustand, der nur zwischen `begin_step` und `step` besteht, und der Absturz kommt im
  selben Bild. Der Prüfer gehört deshalb ans Ende von `mp_npc_frame`/`join_tick` als Zähler; die Schleife liest nur den Zähler. Es fehlt die
  eigentliche Absturzbedingung: „Daten auf Tür-/Randpunkt, `itinerary == undefined`, Instanz in Default, oder Daten hier und
  `calculate_map_path` springt“. Die Rasterprüfung allein lässt Türkacheln durch. Zu ergänzen: „gefolgt ⇒ Default **oder REIN**“ (sonst
  meldet R4 Fehlalarm) und „Textfeld offen ⇒ Instanz des Gesprächspartners existiert“ (L-N4).
- **Ohne gezielten Lauf:** L-N5 (S10 trifft es nicht; nötig ist ein stehender, gefolgter Bewohner, dessen nächster Eintrag fällig wird, z. B. S1
  bei 6:00 oder S8), L-N7 (`npc request_activity` ist bei den Werkzeugen genannt, kommt aber in keinem Lauf vor), W2 (`t2 schedule` auf a für
  einen Bewohner, der gerade im Nachbarraum von b läuft, sodass die Simulation auf b's Eingangsrand landet), W4 (b geht direkt hinter einem
  gefolgten Bewohner durch die Tür, a bleibt), W3 (b verabredet sich oder löst eine Gesprächsszene aus, während a im Raum ist), W6 (S7
  mit Prüfung, dass nach ihrem Tageswechsel `want` wieder voll ist).
- **Erreicht, aber zufällig:** L-N1 und L-N2 in S1/S2 nur, wenn die Zeile vor dem Ende des Folgens ankommt bzw. `t2 schedule` den Bewohner
  im Tür-Dummy trifft. Auslösen per `mp_lab_npcs`, sobald Zustand Dummy und `loc` ≠ Raum.
- L-N14, L-N15 bleiben ohne Lauf (im Bericht schon als nicht belegt markiert).

### 6.4 Urteil

**Ja mit Änderungen.** Der Kern hält: nur ohne Instanz setzen, nie fremde x/y kopieren, alle Eingriffe durch eine gesperrte Tür. Er folgt
dem, was das Spiel selbst tut, und schließt L1 bis L5, L-N1 bis L-N4 und L-N6. Nicht tragfähig sind in der vorliegenden Form R4 (W1),
R2 „unterwegs“ (W2), das Phasenmodell (W3), R5/R6 bei Raumwechsel und Abschalten (W4, W5) und R9 (W6). Nötig sind:
W1 Probe-Filter nach Datenort, W2 Sprungprüfung plus `execute_t2=false`, W3 Phase `SPIEL`, W4 Raum in `fol`, W5 synchrones Lösen der Halte,
W6 Tagessperre plus `ktok`-Reset und dazu der Prüfer pro Bild. Mehraufwand: etwa 2 h Code und ein zusätzlicher Labor-Block für die neuen
Läufe. Schritt 4.4.1 (schnelle Behebung von L-N1) bleibt sinnvoll, braucht aber die Sprungprüfung aus W2: Ein Datenort auf dem
Eingangsknoten des Nachbarraums stürzt sonst über L-N12 ab, sobald die Joinerin diesen Raum betritt.

Übersprungen: Rust-Teile (`calculate_map_path` von Eingangsknoten, `schedule_reload`/`schedule_prior_destination`) nur aus Spielcode
erschlossen, kein Laborlauf. Risiko: W2 hängt an genau dieser Annahme. Erst die Sprungprüfung im Labor bestätigen, dann R2 bauen.

---

## 7. Umsetzung (06.12.2026, Zweig `feat/npcsync2`, offline, kein Spiel)

`mod/gml/MpNpc.gml` neu nach Abschnitt 4 mit allen Änderungen aus 6 (Kurzfassung in `docs/PLAN-NPCSYNC.md` Abschnitt 11). Keiner der
Laborflicken wurde übernommen; was von ihnen bleibt, steckt in den Regeln (`mp_npc_drop` aus lab7, Abbruch bei RAUS aus `8a1914f`,
Folgenende auf Instanz und Daten aus `efd7192`). Die Reise-Frist aus `93633ab` entfällt, weil R3 eine reine Ortsabweichung unterwegs
gar nicht mehr auslöst.

| Lücke | Abgedeckt durch |
|---|---|
| L1 | Folgen nur in RAUM; RAUS: Folgen vergessen, das Spiel führt den Ausgang zu Ende |
| L2, L-N3 | Host-Proben nur mit Daten im Raum und ohne Dummy (W1); Joinerin verwirft Proben auf Tür-, Rand- und Nicht-Raster-Punkten; Folgenende prüft den Punkt noch einmal (Wächter) |
| L3 | Phase vor jedem Eingriff, Daten zuerst; RAUS nur nach Wartezeit `drop` |
| L4, W2 | `mp_npc_place` mit Sprungprüfung (R2a), Ausweichen auf den Abfahrtspunkt, `simulate_pathfind(…, false)` |
| L5, L-N6 | Zeitplan und Ort nur in WEG (drop und place im selben Bild); gefolgte und gehaltene Bewohner erst danach (R7) |
| L-N1, L-N11 | kein rekursives `adopt` mehr; Folgenende über die Liste offener Enden, Unterschiede danach über den normalen Abgleich |
| L-N2 | keine kopierten Instanz-x/y; Orte nur aus Trellis-Punkten und dem zeitbasierten Gehen |
| L-N4, L-N13 | eine gesperrte Tür (Pause, Gespräch, Überblendung, Szene, `mp_local_only`); Abrufer schreiben nur Absichten; Szene vergisst Folgen ohne zu schreiben |
| L-N5 | Gehirn-Sperre bleibt, Schutz ist die Datenposition (nur geprüfte Proben) |
| L-N7 | `activity_handler.reset()` beim Setzen und beim Beginn des Folgens |
| L-N10, W6 | Token je Host-Tag; Zeilen nur am Kalendertag des Hosts; bei ihrem Tageswechsel `ktok` leer, `want` neu |
| L-N12 | Sprungprüfung bei jedem gesetzten Ort; Proben ohne Tür-/Randpunkte |
| W3 | Phase SPIEL: kein Eingriff, kein Zeitlimit; die Wartezeit für RAUS/REIN zählt offene Bilder |
| W4 (L-N16) | Probe trägt ihren Raum; Raumwechsel der Joinerin vergisst Folgen ohne zu schreiben; Folgenende nur bei gleichem Raum |
| W5 | Halte lösen synchron in `mp_npc_stop` (auch bei `off`); offene Folgenenden liegen außerhalb des Sync-Zustands und laufen auch nach dem Abschalten |
| W7 | drop und place in einem Aufruf |
| L-N8, L-N9, L-N14, L-N15 | nicht gelöst (4.5); L-N14 nur über die Rasterprüfung der Proben |

**Prüfpunkte (im Code `MP_NPC_ASSUME`):** A1 `hyperpath_calculate_map_path` ab einem Eingangsknoten kehrt zurück, erstes Teilstück
evtl. im Nachbarraum (W2, Sprungprüfung); A2 `t2_schedule_reload` führt keine Aktionen aus, `schedule_prior_destination` danach wie
nach `schedule_start`; A3 Zeitplanzeiten sind Uhrzeiten wie in `npcs_time_jump` (nicht `unified_time` wie im Zeitplantausch); A4
`trellis_point_find_by_position` findet den Punkt, auf dem ein Bewohner steht. Stresstest: `tests/lab/npc-stress.sh`, Läufe NS16 bis
NS30 (`tests/lab/TESTS.md`); der Prüfer läuft jedes Bild am Ende von `mp_npc_frame` (6.3) und kennt die eigentliche Absturzbedingung
(Tür-/Randdaten ohne Weg bei laufender Instanz, Instanz läuft mit Daten woanders, gefolgt und im Pathfinding, Gesprächspartner weg).
