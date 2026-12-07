# Labor 5, 06.12.2026: Stresstest Dorfbewohner-Sync Neubau (`feat/npcsync2`)

a = Host, b = Joinerin, Labor-Port 7782, Relay aus dem Arbeitsbaum. Sync per Mod-Konfig `npc_sync2: true` auf beiden Seiten.
Skript `tests/lab/npc-stress.sh` (Läufe aus `docs/PLAN-NPCSYNC2-ROOTCAUSE.md` 5.2 und 6.3), Parameter
`NPC=hemlock SCHED_A=s/spring_saturday SCHED_B=summer_wednesday ROOM_A=town ROOM_B=inn GIFT=coffee SCENE=repair_the_bridge_pt_2
ACTIVITY=wander REPS=10`, `minutes_per_day 120` auf beiden Seiten. Belege je Lauf unter `$MISTRIA_LAB/stress-out/<runde>/`.

## Vorab: Befunde der Stresslabore 7 und 8 (Stand 18:28) gegen `b2c8b67`

| Befund | Stand |
|---|---|
| Lab7 17:08 `mp_lab_npc_hop` ohne `time_source_*` | behoben vor dieser Runde (254ad3a) |
| Lab7 17:28/17:31/17:32 Absturz Ladentür (`Location database mismatch`, c5f1dd4) | behoben vor dieser Runde (b2c8b67, Lab7 18:15 bestätigt) |
| Lab8 18:14 A7-Absturz Gasthaustür (c5f1dd4) | behoben vor dieser Runde (b2c8b67, Lab8 18:25 A7 PASS) |
| Lab8 17:41/18:25 Prüfer zählt Szenen-Darsteller (A7/S11 rot) | behoben f0e3de3 (Prüfer ruht während `mp_npc_scene()`) |
| Lab7 18:15 Prüfer 61 Bilder „followed and path-finding“ beim Eintritt | behoben f0e3de3 (nur übernommene Instanzen zählen) |
| Lab7 18:15 NS1: gefolgter Bewohner bleibt `ar 0` | behoben f0e3de3 (R7a: Ankunft des Hosts nur als Zeitplanzustand, kein Ort) |
| Lab8 18:27 S7-Absturz nach 7 gerollten Tagen | behoben 3c4424d (= 40a1256 aus `release/5.2-beta4`, Tage in Sekunden) |
| Lab8 18:34/18:37 „Unexpected Routine <npc>_roommate“, Sync aus | behoben 0e5d0df (Aldaria nur für echte Mitbewohner) |
| Lab7 18:53/19:27 S5 NS1 nach role off/host | Testfehler, behoben 7a14c18 (siehe S5 unten) |
| Lab8 17:15/17:52 S10 NS1 Nachlauf | in Labor 5 nicht nachgestellt (S10 PASS); Verdacht offene Schreibtür, Zähler `closed` seit 0b049e1 |
| Lab7 17:25 S1 Ohnmacht 2:00 → „lost our path“ (420d4ae) | in Labor 5 nicht aufgetreten; Folgen nimmt das Gehirn seit c5f1dd4/b2c8b67 aus dem Gang |

## Rust-Annahmen (Einzelversuche auf b, vor den Läufen)

| Annahme | Versuch | Ergebnis |
|---|---|---|
| A1 `calculate_map_path` ab Eingangsknoten kehrt zurück, erstes Teilstück evtl. nebenan | `mp_lab_npc_assume town/inn_yard_chores_1 inn/balors_room_cutscene_exit hemlock` und zurück | **bestätigt**: kein Absturz; vom town-Eingang des Gasthauses (84, 928,1728) beginnt der Weg ins Gasthaus in 40 (`jb true`), vom Gasthauseingang (40, 256,480) im selben Raum |
| A2 `schedule_reload` wie `schedule_start` + Ausführen | `mp_lab_npc_reload hemlock …rainy_1`, `adeline …rainy_1` | **bestätigt**: gleiche Aktion, gleiche Zeit, gleicher Abfahrtspunkt (`adelines_bedroom/Bed`), nur `arrived` folgt dem übergebenen Wert |
| A3 Zeitplanzeiten sind Uhrzeiten | dieselben Aufrufe | **bestätigt**: Aktion 21600/22200 (6:00/6:10) neben `CLOCK.time` 36279, `unified_time` 3146679 |
| A4 `trellis_point_find_by_position` findet Tür-/Randpunkt | dieselben Aufrufe | **bestätigt** für Türpunkte: beide Eingangsknoten `edge true`, Raumpunkte `edge false` |

## Durchgang 1 (Runde 1)

| Lauf | Stand | Ergebnis |
|---|---|---|
| S1–S4 (r1, f0e3de3) | ungültig | Aufwach-Dialog „I overslept…“ nach `lab-up` hielt a angehalten (Uhr stand 16 min auf 10:04); Skript prüft das seit 3679bb8 |
| S1 Tür-Pendel | f0e3de3 | PASS (Wächter b 2) |
| S2 Host geht mit | f0e3de3 | PASS (Wächter b 12, Prüfer a 60 = Spiel des Hosts) |
| S3 Gegenläufig | f0e3de3 | PASS |
| S4 Eintritt beim Wechsel | f0e3de3 | PASS |
| W4 b hinter gefolgtem Bewohner | f0e3de3 | PASS (Wächter b 3) |
| S5 Trennen (alt: `role a off`) | f0e3de3 | FAIL NS1 = **Testfehler**: `role a off` ist „Ari closed the farm“, b bekommt das Popup und Rolle off und spielt bewusst allein (danach S9 ohne Sync). Behoben 7a14c18: S5 beendet die Relay-PID des Hosts und startet sie neu |
| S5 (neu) | 0e5d0df | FAIL NS1 5: Schreibtür der Joinerin 96 % der Bilder zu, Grund nicht messbar → Zähler `closed` (0b049e1). Nach Neustart nicht wieder aufgetreten |
| S5 (neu) | 0e7d45f | PASS |
| S9 Gespräch beim Raumwechsel | 0e5d0df | ungültig (eigene Abfragen störten den Debug-Agenten) |
| S9 | 0e7d45f | PASS |
| S10 Geschenk in zwei Räumen | 0e7d45f | PASS |
| W2 Umplanen nebenan | 0e7d45f | PASS |
| A7 Aktivität | 0e7d45f | PASS |
| S11 Szene | 0e7d45f | **FAIL** Log b: `ERROR PathfindingUtils.gml:8 josephine Database mismatch` (Instanz 1351.25,1065.58, Daten 1349,1067), kein Absturz. Ursache: Folgen glättet die Instanz, die Daten standen auf der Probe; die Szene beendet das Folgen ohne Schreiben (W5), der nächste Weg des Gehirns findet beide >1,4 px auseinander (G2). Fehlende Regel: **R11** Daten = Instanz in jedem Folge-Bild. Behoben ac65303 |
| S11 | ac65303 | PASS |
| S6 Zeitsprünge | ac65303 | **FAIL** Prüfer b 97 Bilder „0 instance walks, data in another room“ nach dem Tagesnachrollen der Joinerin im Gasthaus, dazu 22× `t2.rs:708 schedule ended prematurely`. Ursache vor dem Sync (Tür zu: `local`): `mp_joiner_day_tick` ohne 39536fa setzt per `new_day` die Daten, die Instanzen ihres Raums bleiben. Behoben ec03e8a (Cherry-Pick 39536fa) |
| S6, S7, S8 | 0baa49a | ungültig: Neustart lud bei a und b verschiedene Tage (b um 2:00 ohnmächtig, Tür `asleep`), Labor auf `backup-beta4-start` zurückgesetzt |

Nebenbei: Ein `lab-up` stürzte b beim Fortsetzen ab (`Executing a swap to 'inn'` → `bad object undefined`, `obj_inn_soup`), weil ihr
letzter Mod-Stand im Gasthaus geschrieben war; das ist der Titel-Absturz aus `hotfix/title-crash`, übernommen als 77283a6 (= 4dfa69f).

## Durchgang 2 (Runde 1, Startstand `backup-beta4-start` beider Seiten, Sync per Konfig an)

Vorab im Startstand: beim ersten `goto town` die Story-Szene `adeline_quest_board` mit Auswahlfeldern (e wählt nicht, Maus auf die erste
Antwort). Erster Versuch r2 (0baa49a): b stand in Adelines Begrüßung (Uhr b stand, Tür `paused` 30541 Bilder → Schein-NS1), ein Konsolen-`goto`
von a in der laufenden Szene stürzte **den Host** ab (`Std.gml:440 __set_actor_speed`, Akteur ohne Instanz), ohne Sync-Beteiligung (Laborfalle).
Skript: 6f186ce/9f1e800 klicken Szenen vor jedem `goto` zu Ende und prüfen beide Uhren.

| Lauf | Stand | Ergebnis |
|---|---|---|
| S1 | 9f1e800 | PASS (Wächter b 3) |
| S2 | 9f1e800 | PASS (Wächter b 22, Prüfer a 180 = Spiel des Hosts auf dem Türknoten) |
| S3, S4, W4, S5, S9, S10, W2, A7, S11 | 9f1e800 | PASS |
| S6 | 9f1e800 | SKIP (23 Uhr, kein Sprung) → nachgeholt nach Tageswechsel: PASS (Wächter b 4) |
| S7 | 9f1e800 | PASS (Wächter b 6), dazu einmal mit REPS=1 PASS |
| S8 (REPS=10, 5 min) | 9f1e800 | FAIL nach Skriptregel: `march was trapped and will teleport` (10:56pm) auf b, kein Absturz. Gasthauseingang (40, 256,480) → town; letzter Sync-Eingriff an march über 300 Trace-Zeilen vorher (Ort in 16, ohne Instanz), danach führte das Spiel allein: Fallen-Teleport des Spiels (G1-Ausnahme), bei mpd 3 folgt der nächste Zeitplanpunkt direkt auf den Eintritt |
| S8 (20 min) | 9f1e800 | **FAIL** `ERROR PathfindingSubTree.gml:94 we lost our path` auf b (8:02pm) nach ihrem Raumwechsel town → inn, dazu ein weiterer Fallen-Teleport (terithia 11:34pm, gleicher Eingang, letzter Sync-Eingriff 6:00am). Ursache: Das Gehirn eines gefolgten Bewohners startete trotz Sperre einen Gang (G10, L-N5); `follow_one` setzte nur den Zustand auf Default und warf die Route weg, das Gehirn blieb im Gang. Ihr Raumwechsel vergisst das Folgen (W4) → Gang außerhalb des Raums ohne Route. Fehlende Regel: R10 galt nur beim Übernehmen, nicht bei jedem Gangbeginn. Behoben 6305e38 |

## Durchgang 3 (6305e38) und Schlussdurchgang (582df61), Startstand `backup-beta4-start`

| Lauf | Stand | Ergebnis |
|---|---|---|
| S6, S7 | 6305e38 | PASS |
| S1 | 6305e38 | **FAIL** NS1: hemlock auf b dauerhaft gefolgt (a und b in town), beide angekommen auf demselben Fleck, aber b mit altem Zeitplan; R7 verweigerte den Tausch unter Folgen 398-mal. Fehlende Regel: R7a nur für die Ankunft, nicht für den Zeitplan. Behoben 582df61 (Zeitplan + Ankunft als Zustand wie beim Laden, sobald der Host-Bewohner im selben Raum steht) |
| S2 | 6305e38 | PASS |
| S6, S7, S1, S2, S3, S4, W4 | 582df61 | PASS (Wächter b 0–37, Prüfer a 0) |
| S5 | 582df61 | FAIL NS1 1 im Augenblick der Prüfung, Sekunden später gleich (eben erst angekommener Host-Bewohner in der Frist) → NS1 prüft seit eac0f0f zwei Aufnahmen 8 s auseinander; S5 danach PASS |
| S9, S10 (erste Versuche) | 582df61 | ungültig: e öffnete neben hemlock den Suppentopf (Ja/Nein) bzw. den Herd (Kochmenü) im Gasthaus, b stand pausiert (Tür `paused` 13 000–37 000 Bilder). Ein Escape mit Klick während eines Tageswechsels nahm b aus der Sitzung (`control -> off`). Skript: `unpause` (1dceabc … 8dc6462) erkennt die Pause an der Tür-Zählung, nicht an der Uhr (ihre Uhr folgt dem Host auch in der Pause), beantwortet ein Textfeld mit der zweiten Antwort und schließt andere Menüs mit Escape |
| S9 | 582df61 | SKIP (kein Gespräch auf b geöffnet: e traf wieder ein Möbel statt hemlock; Variante „beide zugleich“ lief ohne Befund) |
| S10, W2, A7, S11 | 582df61 | PASS |
| S8 (20 min) | 582df61 | erster Versuch blieb an der Tageszusammenfassung stehen (beide um 2:00 ohnmächtig, alle 2,5 min bei 3 min/Tag); Skript drückt seit 4eea195 „Next Day“ und schließt „I overslept…“ (743460a) |
| S8 (20 min) | 582df61 | PASS (Wächter b 2), mehrere Tageswechsel durch Ohnmacht beider um 2:00, kein Fallen-Teleport, kein Log-Treffer |
| S9 mit `NPC=adeline` | 582df61 | PASS (Gespräche auf b geöffnet) |

## Freies Spielen zu zweit (582df61, 20 min, geskriptet)

62 Schritte: 124 Raumwechsel beider Seiten (town, inn, Laden, Strand, Hof, Haus, Schmiede, Badehaus, Museum; jeder dritte Schritt beide im
selben Raum), 31 Gespräche mit Dorfbewohnern in verschiedenen Räumen (b allein oder beide zugleich), 2 Tageswechsel (Host 23:50, `new_day`),
`minutes_per_day 120`. Kein Absturz, kein Treffer auf crash/assert/mismatch/„lost our path“/Pathfinding-ERROR/„was trapped“ in beiden Logs,
Prüfer b 0, `fails` 0, `off` falsch. Danach: alle 33 auf a stehenden Bewohner auf b mit gleichem Ort, Raumindex, Zeitplan und
Ankunft; zwei Bewohner außer Sicht (ohne Instanz bei beiden) im selben Raum an anderer Stelle (Herumgehen außer Sicht, bewusst nicht
abgeglichen, R3). Tür der Joinerin: Schreibzugriffe 61 Setzen, 168 849 Folge-Bilder, 212 Folge-Enden, 477 Halte; Wächter 0.

## Ergebnis Runde 1

Neue Sync-Fehler gefunden und geschlossen (je die fehlende Regel): R11 Daten = Instanz beim Folgen (ac65303, S11 „Database mismatch“),
R10 bei jedem Gangbeginn eines gefolgten Bewohners (6305e38, S8 „lost our path“), R7a Zeitplan + Ankunft unter Folgen (f0e3de3, 582df61,
NS1), Aldaria nur für Mitbewohner (0e5d0df). Aus `release/5.2-beta4` übernommen, weil sie Absturz-/Fehlerzustände vor dem Sync erzeugten:
40a1256 (7 gerollte Tage), 39536fa (Tagesnachrollen lässt Instanzen mit fremden Daten stehen), 4dfa69f (Fortsetzen außerhalb des Hauses).
Auf dem Endstand 582df61 liefen alle Läufe (REPS=10, S8 20 min) und das freie Spielen ohne Absturz und ohne Pathfinding-ERROR, NS1 grün.
Nicht bestanden im Sinn der Runde: In dieser Runde traten auf früheren Ständen Pathfinding-ERRORs auf (S11, S8), und der Endstand ist nur
einmal je Lauf in Teilstücken gelaufen (Laborzustand mehrmals auf `backup-beta4-start` zurückgesetzt). Für Runde 2: alles unverändert auf
582df61 (oder später) in einem Stück, mit vollen Wiederholungen aus 5.2.

Offen: Fallen-Teleport des Spiels am Gasthauseingang bei mpd 3 (2× auf 9f1e800, Sync ohne Eingriff an diesen Bewohnern) zählt das Skript
auf b als FAIL; ob er ohne Sync gleich oft kommt, ist nicht gegengeprüft. Prüfer a 180 in S2 (Host auf dem Türknoten) bleibt Spiel des Hosts.

## Runde 2 (07.12.2026, Labor 5, Code 582df61, dann 0d9fd8a und 5eb8c1c)

Neustart beider Seiten von `backup-beta4-start` (Konfig `npc_sync2: true`), Deploy von e2e9ef4, Story-Szene beim ersten `goto town` zu Ende
geklickt, `minutes_per_day 120`. Alle Läufe am Stück mit den vollen Wiederholungen aus 5.2 (S1/S2 50, S3 50, S4/W4/S5 30, S9 20+20,
W2 20, S10/A7 10, S11 5, S6 54+54+10, S7 3, S8 20 min). Vorab: keine offenen „AN npc2“-Befunde der Stresslabore nach 04:00; alle
früheren sind in Runde 1 abgeglichen (Tabelle oben).

| Lauf | Stand | Ergebnis |
|---|---|---|
| S1 (41 min) | 582df61 | PASS (Wächter b 8) |
| S2 | 582df61 | **ungültig** „Prüfer b ERR“: der Debug-Agent antwortete während der Ohnmacht um 2:00 (Tag lädt) nicht, das Skript wertete das als Verstoß. Kein Log-Treffer, beide lebten. Behoben im Skript ccb1b38 (jede Abfrage bis zu dreimal; jedes `watch` beantwortet die Ohnmacht und den Morgentext, volle S1/S2 laufen über 2:00) |
| S3, S4, W4, S5, S9, S10, W2, A7, S11, S6, S7 | 582df61 | PASS (Wächter b 0–10, Prüfer a 0) |
| S8 | 582df61 | **FAIL nach Skriptregel**: `holt was trapped and will teleport` auf b (Gasthauseingang (256,480) → town); der Lauf endete nach 2 min, weil `hopping` ohne Antwort falsch wurde (ccb1b38). Letzter Sync-Schreibzugriff an holt einen Spieltag vorher |
| Gegenprobe S8-Last **ohne Sync** | 582df61, `npc_sync2: false` auf beiden | 20 min, b pendelt town/inn alle 30 s bei 3 min/Tag: **9 Fallen-Teleports auf b**, alle am Gasthauseingang (256,480) → town, kein ERROR, kein Absturz. Damit ist der Fallen-Teleport Spielverhalten (offener Punkt aus Runde 1 geklärt). Skript 01d80f7 zählt ihn nur noch, Plan 5.1 nachgetragen |
| S2 | 01d80f7 | PASS (Wächter b 219, Prüfer a 1740 = Spiel des Hosts, `goto hemlock` stellt den Host auf den Türknoten; 0 Fallen-Teleports) |
| S8 (20 min) | 01d80f7 | **FAIL** Prüfer b 60 Bilder „13 instance walks, data in another room“ genau beim Fallen-Teleport von holt/nora (12:44am): das Spiel lässt die Instanz 59 Bilder ausblenden, Daten schon in town. Prüfer-Fehler, kein Sync-Zustand (Sync wartet in RAUS 150 Bilder). Behoben 0d9fd8a: der Zustand zählt erst nach 61 Bildern |
| S8 (20 min) | 0d9fd8a | PASS (Wächter b 1, 1 Fallen-Teleport, Ohnmacht alle 2,5 min) |

### Freies Spielen, erster Versuch (0d9fd8a): Absturz der Joinerin

Nach 25 Schritten (50 Raumwechsel, 12 Gespräche) sprang der Host für den Tageswechsel mit `clock jump 23 50` von 12:57pm; b stand in
der Stadt. Log b: `holt is jumping from general_store_store (176,296) to town (1232,1728)`, sofort danach `holt is jumping from town to
general_store_store`, `holt was trapped`, `ERROR PathfindingUtils.gml:8 holt Database mismatch`, dann der Absturz `Location database
mismatch for undefined. Database: general_store_store (176,296)` (PathfindingUtils.gml:20 ← par_NPC.gml:160/266 ← StateMachine ←
par_NPC.gml:1606). Belege `stress-out/free-R2-0d9fd8a/crash-b/` (error_log.json, log.txt, gs-b.out, b-screen.png).

Einordnung gegen das Phasenmodell: kein Sync-Schreibzugriff an holt (Trace), holt nicht gefolgt (Host im Gasthaus). Ursache ist L-N9
(Abschnitt 3.2): Ihre Uhr folgte dem Sprung des Hosts nur mit `CLOCK.time = s.clk` (`mp_read_state`), ohne `npcs_time_jump`. Ihre Gehirne
holten die fälligen Einträge in wenigen Bildern nach: der erste Gang setzte holt an die Ladentür in der Stadt (Instanz erzeugt), der
nächste startete gleich wieder in den Laden; die Instanz ging mit den Daten im Laden in Pathfinding. Der Plan führte L-N9 als „ohne
bekannten Absturzweg“; das stimmt nicht. Fehlende Regel **R12**: Springt die Uhr des Hosts am selben Tag mehr als 30 Spielminuten vor
ihre, springt ihre Uhr wie im Spiel per `CLOCK.jump` (Clock.gml:15 → `npcs_time_jump`). Behoben 5eb8c1c (`MpManager.gml`, gilt auch bei
ausgeschaltetem Dorfbewohner-Sync, weil der Weg ohne ihn entsteht). Nachstellung auf 5eb8c1c (b in der Stadt, a im Gasthaus, Host
springt 10:21am → 12:57pm → 11:50pm): b springt per `Clock.gml:17`, kein Fehler, Prüfer b 0.

| Lauf | Stand | Ergebnis |
|---|---|---|
| S7, S6 (Host-Sprünge über R12) | 5eb8c1c | PASS (Wächter b 2 bzw. 4) |
| Freies Spielen 20 min | 5eb8c1c | PASS: 58 Schritte, 116 Raumwechsel (Stadt, Gasthaus, Laden, Strand, Hof, Haus, Schmiede, Badehaus, Museum), 29 Gespräche in verschiedenen Räumen, 2 Tageswechsel (Host-Sprung 23:50 + `new_day`), kein Treffer auf crash/assert/mismatch/„lost our path“/Pathfinding-ERROR in beiden Logs, Prüfer b 0, `fails` 0, `off` falsch, 0 Fallen-Teleports. Danach alle 34 auf a stehenden Bewohner auf b mit gleichem Ort, Raumindex, Zeitplan und Ankunft; drei außer Sicht (ohne Instanz bei beiden) an anderer Stelle im selben Raum (R3, bewusst nicht abgeglichen) |

### Kontrolle auf dem Endstand

| Lauf | Stand | Ergebnis |
|---|---|---|
| Alle Läufe, REPS=5 | 5eb8c1c | S2, S3, S4, W4, S5, S9, S10, W2, A7, S11, S6 PASS. **S7 FAIL** Prüfer b 15 Bilder „29 followed and path-finding“ und **S8 FAIL** 209 Bilder „0 followed and path-finding“: gezählt nur, solange die Schreibtür zu war (S7: `local resync` 240 Bilder nach ihrem Tageswechsel, S8: `asleep` 954 Bilder um 2:00). Dann führt das Spiel, `follow_one` nimmt den Gang beim Öffnen wieder heraus (R10); kein Spielzustand mit Absturzweg. Prüfer seit 52a0e2f: zählt das nur bei offener Tür. **S1 FAIL** NS1 1, siehe unten |
| S1 (REPS=5) | 52a0e2f | PASS |
| S7, S8 (20 min) | 52a0e2f | PASS (Wächter b 2 bzw. 0; S8 3 Fallen-Teleports des Spiels) |

S1-NS1 (5eb8c1c, Belege `stress-out/R2e-5eb8c1c-reps5/S1-*`): Der Host-hemlock stand mit dem Namen `summer_wednesday` angekommen
in der Stadt bei (928,1748). Das ist der Zielpunkt von `spring_saturday` um 7:12 (gegengeprüft: `t2 schedule hemlock s/spring_saturday`
um 11:31 → angekommen bei (928,1748), Aktion 25920). Der Konsolenbefehl `t2 schedule` ruft nur `schedule_start` (BuggerInitialize.gml:718,
„This can produce problems!“) und ließ das Spiel des Hosts mit neuem Namen auf dem alten Punkt als angekommen stehen. Die Joinerin setzt nach
R2 aus Zeitplan und Uhr (Gasthaus (351,334)) und setzte das alle 6 s neu (Trace `npc do 11 op 0 phase 0 -> 40 351 334`), ohne Fehler,
ohne Absturz. Kein Spielzustand, den das Spiel ohne die Konsole erzeugt; auf 52a0e2f nicht wieder aufgetreten.

## Ergebnis Runde 2

Nicht bestanden: Im freien Spielen stürzte die Joinerin auf 0d9fd8a ab (L-N9, R12 fehlte), dazu einmal NS1 in S1 (Konsolenzustand des
Hosts). Neu geschlossen: **R12** (5eb8c1c, Uhr der Joinerin springt wie im Spiel). Prüfer/Skript: Agent-Wiederholung und Ohnmacht 2:00
(ccb1b38), Fallen-Teleport nur gezählt (01d80f7, Gegenprobe ohne Sync), Fallen-Ausblendung 59 Bilder (0d9fd8a), „followed and
path-finding“ nur bei offener Tür (52a0e2f). Nach dem Fix liefen auf 5eb8c1c/52a0e2f: freies Spielen 20 min, S6, S7, S8 20 min, S1 und
alle übrigen Läufe mit REPS=5 ohne Absturz und ohne Pathfinding-ERROR; die vollen Wiederholungen liefen auf 582df61 (vor R12). Für Runde 3:
alle Läufe mit vollen Wiederholungen am Stück auf 52a0e2f (oder später) und 20 min freies Spielen.

Offen:
- Neu-Setzen ohne Ende: Ist der Bewohner der Joinerin nach Zeit schon angekommen (anderer Raum), während der des Hosts noch geht
  (`_ar != _w.ar && _dl`, `mp_npc_join_tick`), setzt sie ihn alle 3–6 s erneut, mit demselben Ergebnis, bis der Host-Bewohner ankommt
  (Trace S1 5eb8c1c: maple). Außer Sicht folgenlos; steht die Joinerin im Zielraum, wird die Instanz jedes Mal neu erzeugt (sichtbares
  Springen). Vorschlag: je Host-Zeile nur ein Setzen, oder die Zeile trägt die Aktionszeit des Hosts.
- Prüfer a 1740 in S2 auf 01d80f7 (Runde 1: 180): Spiel des Hosts, `goto hemlock` stellt ihn auf den Türknoten; der Sync schreibt dort nie.
- R12 gilt auch bei ausgeschaltetem Dorfbewohner-Sync (die Uhr folgt immer). `hotfix/clock-rewind` ändert dieselbe Stelle (`mp_read_state`).

## Runde 3 (07.12.2026, Labor 5, Code 5eb8c1c/Prüfer 52a0e2f, dann eb2e5a3/e8cb937)

Vorab: keine neuen „AN npc2“-Befunde der Stresslabore nach 11:46. Neustart beider Seiten von `backup-beta4-start` (Konfig
`npc_sync2: true`), Deploy von 1b45ee7, Aufwachtext geschlossen, Story-Szene beim ersten `goto town` zu Ende geklickt,
`minutes_per_day 120`. Alle Läufe am Stück mit den vollen Wiederholungen aus 5.2, Parameter wie oben (`NPC=hemlock` …).
Belege `stress-out/R3-1b45ee7/`, `R3b-e8cb937/`, `free-R3-e8cb937/`, `free-R3b-e8cb937/`.

| Lauf | Stand | Ergebnis |
|---|---|---|
| S1 (41 min), S2, S3, S4, W4, S5, S10, W2, A7, S11, S6, S7 | 1b45ee7 | PASS (Wächter b 0–12, Prüfer a 0, 0 Fallen-Teleports) |
| S9 | 1b45ee7 | **FAIL** Prüfer b 2 Bilder: 1× „11 brain does not know its instance“, 1× „11 talk partner gone“. Kein Log-Fehler, kein Absturz. Hergang: Der Lauf begann kurz vor 2:00; nach dem Ohnmachts-Wechsel auf den Hof setzte `goto hemlock` die Joinerin in hemlocks Zimmer, `e` öffnete ein Gespräch, ihr Tag begann dort (Konsolenzustand, siehe unten). Nach dem Wechsel nach Hause stand `talk` bis zum nächsten Sync-Tick noch auf hemlock |
| S8 (20 min) | 1b45ee7 | **FAIL** Prüfer b 2 Bilder „3 talk partner gone“, kein Log-Fehler. Hergang: `mp_lab_npc_hop` wechselte b während der Ohnmacht (nach „Ending summer 9“) in die Stadt, das `e` des Skripts öffnete dort ein Gespräch, der Ohnmachts-Wechsel auf den Hof beendete es; `talk` stand bis zum nächsten Tick |
| S9, S8 (20 min) | e8cb937 | PASS (S8: Wächter b 4, 6 Fallen-Teleports des Spiels) |

Einordnung S8/S9: Gesperrt war die Schreibtür in beiden Fällen (`talk ≥ 0` schließt `mp_npc_open`), geschrieben wurde nichts; der Host hielt
den Bewohner nur einen Tick zu lang. Der Zustand „Gespräch mit einem Bewohner, der nicht mehr im Raum ist“ hielt aber über einen Bildwechsel,
weil `talk` nur im Sync-Tick nachgeführt wurde. Behoben eb2e5a3: `mp_npc_frame` lässt ein solches Gespräch im selben Bild los
(`mp_npc_talk_poll`, meldet dem Partner das Ende). Skript e8cb937: kein Konsolen-Raumwechsel während der Ohnmacht um 2:00 (`con` wartet
sie für `goto` ab, `mp_lab_npc_hop` setzt währenddessen aus).

### Freies Spielen

| Versuch | Stand | Ergebnis |
|---|---|---|
| 1 | e8cb937 | **Absturz der Joinerin, vom Testtreiber erzeugt.** Das freie Spielen begann direkt nach S8, mitten in der Ohnmacht um 2:04 („Ending summer 19“, Wechsel auf den Hof). Die ersten Schritte des Treibers riefen `goto farm`, `goto player_home`, `goto elsie` (→ Gasthaus) per Konsole, bevor ihr neuer Tag begann. `NewDay` lief dann mit ihr im Gasthaus: hemlocks Daten gingen nach town (928,1748), seine Instanz blieb im Gasthaus, `ERROR PathfindingUtils.gml:8 hemlock Database mismatch`, dann `Location database mismatch for undefined. Database: town: (928.00, 1748.00)` (PathfindingUtils.gml:20 ← par_NPC.gml:160/266 ← StateMachine ← par_NPC.gml:1606). Kein Sync-Schreibzugriff zwischen Ohnmacht und Absturz (Trace), die Tür stand auf `asleep`. Im Spiel beginnt der eigene neue Tag nach einer Ohnmacht immer auf dem Hof (Eingaben gesperrt); nur die Konsole bringt sie vorher in einen Raum mit Bewohnern, wie das bekannte Konsolen-`goto` in einer Szene. Gegenprobe mit `npc_sync2: false` auf beiden (Ohnmacht, `goto inn` nach dem Hofwechsel, neuer Tag): kein Absturz, aber nicht schlüssig, weil an diesem Tag kein Bewohner im Gasthaus zum Tagesbeginn den Raum wechselte. Treiber: `goto` wartet jetzt die Ohnmacht ab. Belege `free-R3-e8cb937/crash-b/` |
| 2 | e8cb937 | PASS: 20 min, 61 Schritte, 122 Raumwechsel (Stadt, Gasthaus, Laden, Strand, Hof, Haus, Schmiede, Badehaus, Museum), 30 Gespräche in verschiedenen Räumen, 2 Tageswechsel (Host-Sprung 23:50 + `new_day`). Kein Treffer auf crash/assert/mismatch/„lost our path“/Pathfinding-ERROR in beiden ganzen Logs, Prüfer b 0, `fails` 0, `off` falsch, 0 Fallen-Teleports. Danach alle 34 Bewohner auf a und b mit gleichem Ort, Raumindex, Zeitplan und Ankunft |

## Ergebnis Runde 3

Bestanden: Alle Läufe S1–S11, W2, W4, A7 mit vollen Wiederholungen und S8 20 min liefen ohne Absturz und ohne Pathfinding-ERROR;
S9/S8 nach eb2e5a3/e8cb937 neu gefahren und grün; 20 min freies Spielen zu zweit grün, Bewohner auf beiden Seiten gleich. Der eine Absturz
der Runde kam aus dem Testtreiber (Konsolen-`goto` vor dem neuen Tag nach der Ohnmacht), ohne Sync-Beteiligung. Die übrigen Läufe liefen auf
1b45ee7; eb2e5a3 ändert nur das Loslassen eines Gesprächs, dessen Partner den Raum verlassen hat (im freien Spielen mit 30 Gesprächen geprüft).

Offen (unverändert aus Runde 2): Neu-Setzen ohne Ende bei abweichender Ankunft (`mp_npc_join_tick`), kein Absturzweg. Prüfer a in S2
(Spiel des Hosts). R12 gilt auch bei ausgeschaltetem Dorfbewohner-Sync; `hotfix/clock-rewind` ändert dieselbe Stelle.
