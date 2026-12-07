# Plan: Dorfbewohner gleich bei beiden (NPC-Sync, Host führt)

Stand 06.12.2026, Zweig `feat/npcsync` (Basis release/5.2-beta3, live 5.2.0-beta3.2). Nur Entwurf, keine Code-Änderung.
Gelesen: Spiel-GML (Build 25915137, nur lesen), MMAPI-Hook-Katalog 0.18.0, Mod (`MpManager`, `MpBoot`, `obj_mp_ghost`,
`MpMutations`, `MpProgress`, `MpHooks`, `MpIntro`, `MpDay`, `MpWorld`), `PLAN-SLIMDATA.md`, `PLAN-REALTIME.md`.
Was nur offline gelesen und nicht im Spiel probiert ist, steht in Abschnitt 9 als „Probe im Labor“.

**Neuer Stand (06.12.2026, Zweig `feat/npcsync2`):** Abschnitt 3 bleibt das Datenformat (S, P, H). Wie der Sync ins Spiel
schreibt, ist neu gebaut, siehe Abschnitt 11 und `docs/PLAN-NPCSYNC2-ROOTCAUSE.md`. Der Schalter `npc_sync2` (Mod-Konfig; der alte Schlüssel `npc_sync` wird nicht mehr gelesen) ist standardmäßig aus.

## 0. Kurzfassung

- Wunsch: **Der Host simuliert die Dorfbewohner immer.** Die Joinerin übernimmt, was der Host über jeden Bewohner weiß, und
  entscheidet für ihre Bewohner nichts Eigenes, solange verbunden. Im gemeinsamen Raum kommen die genauen Host-Positionen dazu.
- Drei Ebenen, jede nur bei Änderung und als ganze Zahlen:
  1. **S (Zeitplan, alle 34 Bewohner):** Ort, Wegpunkt-Zustand, Aktivität, Zeitplanname. Überall, auch wenn die Spieler an
     verschiedenen Orten sind. Klein, selten.
  2. **P (Position, nur Bewohner im gemeinsamen Raum):** x, y, Blickrichtung, Animation. Etwa 10 Mal pro Sekunde, nur für
     bewegte Bewohner, die Joinerin interpoliert wie beim Partner-Geist.
  3. **H (Halt):** kleines bestätigtes Ereignis „Spieler spricht mit / beschenkt Bewohner n“ und „fertig“. In beide Richtungen.
- Korrektur der Annahme aus dem Auftrag: Die Fakten `<npc>_is_at` und `is_traveling` gibt es in diesem Spielstand nicht, und
  die Zeitplan-Fakten der Bewohner (`_zone`, `_routine`, `_activity`, `_location`, …) sind im Mod ausdrücklich als persönlich
  markiert (`mp_prog_personal_rule`, MpProgress.gml) und werden nicht synchronisiert. Ort und Zeitplan der Bewohner liegen
  nirgends in der Weltkopie. Das erklärt allein schon, warum ihre Bewohner woanders stehen (Abschnitt 2).
- Kosten (Schätzung, Abschnitt 6, wird mit den vorhandenen `pf`-Zahlen gemessen): Ebene P bei 5 gehenden Bewohnern etwa 110 Byte
  je Schreibvorgang, Host etwa 60 µs je Probe (alle 100 ms), Joinerin etwa 40 µs je Frame für Interpolation. Ebene S im
  Dauerbetrieb etwa 0 Byte, bei einer Änderung etwa 30 bis 75 Byte je betroffenem Bewohner.

## 1. Wie das Spiel Bewohner speichert und bewegt (belegt)

| Was | Wo | Befund |
|---|---|---|
| Daten je Bewohner | `NPCS[i]` (`Npc`, Npc.gml) | `location_position {location_id, pos}`, `itinerary {items, cursor}`, `simulated_distance_traveled`, `activity_handler` (Routine, Aktivität), `brain`, `brain_dead`, `talk_flag`, `swap_schedule_request` |
| Zeitplan | native T2/Trellis (`t2_*`) hinter `T2R` | Zustand je Bewohner: Zeitplanname, aktuelle Aktion `{point, time, has_arrived}`. Lesen: `T2R.schedule_name`, `schedule_current_action_has_arrived`, `schedule_current_destination`. Setzen: `T2R.schedule_reload(id, name, time, had_arrived)` |
| Spielstand-Format | `Npc.serialize/deserialize` | Genau der nötige Satz: `location_position`, `schedule_name`, `had_arrived`, `current_routine/activity`, `simulated_distance_traveled`, Blick, Animation. `itinerary` wird **nicht** gespeichert, das Gehirn baut es nach dem Laden neu |
| Raum-Instanz | `par_NPC`-Kind, `spawn_npc` | Erzeugt in `npcs_on_room_start` und in `npcs_on_step`, sobald `location_position.location_id == aktueller Raum`. `spawn_npc` zerstört eine alte Instanz, setzt sie an `location_position.pos` und ruft `initialize(npc)`. Beim Raumwechsel werden die Instanzen zerstört, die Daten in `NPCS[i]` bleiben |
| Entscheidung | `npcs_on_step` (Game.gml, nicht bei `game_paused()`) | je Bewohner `activity_handler.run()` und alle 60 Ticks `run_brain` (in Raum und außerhalb gleich 60). `DefaultNpcBrain` ruft `T2R.schedule_execute(id, CALENDAR.unified_time())`, verarbeitet die fälligen Aktionen (`process_t2_action`: Aktivität, SwapSchedule, Cutscene, …) und startet `start_schedule_pathfind` |
| Gehen außerhalb | `NpcDatabase.simulate_pathfind` | `simulated_distance_traveled += 60 * HUMAN_WALK_SPEED` je Gehirn-Tick entlang der `itinerary`-Elemente. Ankunft ruft `on_arrived_at_next_location`, das `T2R.schedule_arrived_at_destination` auswertet und `brain_dead = true` setzt |
| Gehen im Raum | `NpcState.Pathfinding` (par_NPC.gml ~155) | A*-Pfad aus `PATHFINDING.calculate_local_path` (8-px-Kacheln), Schritt `pathfinding_util_move_along_path` mit `move_accel`/`move_spd`, Kachel-Reservierung (`GRID`), Vorausschau gegen andere Bewohner. Beim Spawn wird die Position aus `simulated_distance_traveled / distance` auf dem Pfad gesetzt (`PathfindingAgent.set_path`) |
| Zustände | `NpcState` = `Default`, `Pathfinding`, `Dummy` | `Default` startet `Pathfinding`, sobald `me.itinerary != undefined` (par_NPC.gml ~144). `Dummy` bewegt sich nur nach `start_dummy_walk`, sonst steht er; `can_talk()` ist in `Dummy` falsch (par_NPC.gml ~987) |
| Zufall | `ActivityHandler` | `irandom` für Aktivität, Ziel, Animation, Dauer (`irandom_range` auf die Dauer, ActivitiesAndRoutines.gml ~262); Rufe und Plaudern ebenfalls zufällig |
| Gespräch/Geschenk | `par_NPC.talk` / `receive_gift` | `talk` dreht Ari zum Bewohner und ruft `play_conversation`. `receive_gift` ruft `give_gift`, dann `talk`. Menüs und Gespräche setzen `non_cutscene_pause`: **alle** Instanzen dieses Rechners stehen. `npcs_enter_pause_animations` dreht nur Sprechende zu Ari und setzt die Pausen-Animation |
| Szenen | MIST (`MIST.is_running()`) | Szenen führen Bewohner per Skript (Dummy, Cutscene-Aktionen). Im Mod gehört der Ablauf dem Szenen-Gleichschritt (`MpIntro.gml`, `mp_scene_*`) |

## 2. Warum die Bewohner heute auseinanderlaufen (belegt, außer wo vermerkt)

1. **Kein Bewohner-Zustand im Sync.** Weltkopie und `p_fc` tragen Fakten, Ansehen, Ablauf; `_zone/_routine/_activity/_location` sind
   „persönlich“ (MpProgress.gml). Jede Joinerin lädt ihren eigenen Spielstand, also eigene Zeitpläne und Orte (Tagesbeginn:
   `npcs_on_new_day` wählt Zeitplanname je Spiel aus Wochentag, Wetter, Festival, Tauschwünschen).
2. **Uhr gleich, Gehen nicht.** Ihre Uhr wird aus der Host-`clk` übernommen, aber das Gehen (`move_accel` je Schritt,
   `simulated_distance_traveled` je 60 Ticks) hängt an der Bildrate. Auf dem Laptop (niedrige Bildrate) geht ein Bewohner
   langsamer, kommt später an, und alle nachfolgenden Aktionen (die an `has_arrived` hängen) verschieben sich.
3. **Zufall.** `irandom` bei Aktivität, Dauer, Animation: gleiche Lage, verschiedene Entscheidung.
4. **Lokale Pausen.** Jedes Menü, jede Unterhaltung hält auf *diesem* Rechner alle Bewohner an. Der andere Rechner läuft weiter.
5. **Kachel-Reservierung und Hindernisse** hängen von der jeweiligen Lage ab (Spieler im Weg, andere Bewohner), Pfade biegen ab.
6. **Zeitsprünge** (`npcs_time_jump`, Schlafen) laufen je Rechner getrennt (Zustand wird auf die Uhrzeit hochgerechnet, mit Zufall).

## 3. Entwurf

### 3.1 Grundregel

Der Host ist die einzige Quelle. Solange verbunden, **übernimmt** die Joinerin den Zustand jedes Bewohners vom Host
(Adoption) und tut für ihre Instanzen nichts, was der Host nicht auch getan hat. Ihre `NPCS[i]`-Daten werden nach dem Muster
von `Npc.deserialize` gesetzt, dem vom Spiel selbst geladenen und getesteten Weg:

```
adopt(i, row):                                 // nur Felder, die sich unterscheiden
  npc.location_position  = (row.loc, Position, siehe unten)
  T2R.schedule_reload(i, name, CLOCK.time, row.ar)      // nur wenn Name oder ar anders
  activity_handler.set_routine / request_activity(row.rt / row.act)
  interrupt_npc(npc)                           // Gehirn und itinerary verwerfen, baut sich aus dem Zustand neu
  npc.brain_dead = false; npc.brain.ticks_until_run = 0
```

Das ist bewusst dasselbe wie „Spielstand laden und danach Gehirn neu starten“. Wir erfinden keinen neuen Zustand.

### 3.2 Ebene S: Zeitplan-Zustand aller 34 Bewohner

**Host liest (je Bewohner, billig):** `loc = location_position.location_id`, `tv = itinerary != undefined`, `pg` = Fortschritt der
Reise in Zehnteln (0..10, aus `simulated_distance_traveled / itinerary.items[cursor].distance`), `ar = T2R.schedule_current_action_has_arrived(id)`,
`act` = Aktivitäts-Id oder -1, `rt` = Routine-Id oder -1, Zeitplanname (nur bei Änderung gelesen, siehe unten).
Reihum je Synchronisierungs-Tick 6 Bewohner prüfen (alle 34 etwa in 6 Ticks, grob 0,5 s). Je Bewohner nur die Felder vergleichen,
die bereits im Speicher liegen. `T2R.schedule_name` (nativer Aufruf) nur lesen, wenn sich `loc`, `ar` oder `act` geändert haben
oder zum Tagesbeginn (Name ändert sich nur bei Zeitplan-Wechsel).

**Format (Feld `ns` in out.json, nur geschrieben, wenn Zeilen neu sind):**

```
"ns": [[q, i, loc, tv, pg, ar, act, rt, "Name"|0], ...]     // q = laufende Nummer der Änderung (je Bewohner steigend)
"nsf": 1                                                    // Vollbild: alle 34 Zeilen
```

- Zeile ohne Namen (`0`): etwa 30 Byte. Mit Namen etwa 75 Byte. Zum Tagesbeginn alle 34 mit Namen: etwa 4 KB einmal.
- **Nicht ausgelassen bei verpasstem Schreiben:** Eine Zeile bleibt 5 Schreibvorgänge lang (etwa 2,5 s bei `MP_BEAT_MS` 500) in `ns`, die
  Leserin merkt sich je Bewohner das höchste angewandte `q` und ignoriert Doppeltes.
- **Vollbild** (`nsf`, alle 34 Zeilen mit Namen) bei: Sitzungsbeginn (Beitritt, `evsess`-Wechsel der Gegenseite), Rückkehr nach Szene,
  Rückkehr nach Trennung, und alle 30 s als Sicherung (etwa 4 KB, nur wenn das Lesen es braucht; im Alltag unterdrückt, wenn die
  Gegenseite per `ea` bestätigt, dass sie das aktuelle `q` je Bewohner hat – Vereinfachung: zunächst alle 30 s fest).
- Gate: dieselbe Signatur-Prüfung wie bei den übrigen Teilen (`mp_out_due`). Ohne neue Zeilen kein neuer Text.

**Joinerin wendet an (je neue Zeile):** `adopt` nur für Felder, die abweichen.

- *Anderer Ort* (`loc` verschieden): `location_position = (loc, Standardpunkt)`. Den Punkt bestimmt das Ziel des Zeitplans
  (`T2R.schedule_current_destination` → `trellis_point_location_position`), nicht eine gesendete Koordinate. Ist ihre Instanz im
  aktuellen Raum, wird sie über `spawn_npc` neu erzeugt oder zerstört (der Spielcode erledigt das beim nächsten `npcs_on_step`).
- *Reise* (`tv` an): ihr Gehirn baut aus dem übernommenen Zustand die Reise selbst (itinerary). Danach, sobald `itinerary` da ist,
  wird `simulated_distance_traveled = pg/10 * item.distance` gesetzt, wenn ihr Wert um mehr als 15 Prozentpunkte abweicht.
  `pg` kommt nur in Zehnteln (höchstens 10 Zeilen je Reise).
- *Ankunft* (`ar` wird wahr, während ihre Instanz noch läuft): nicht teleportieren. Ihre Instanz bekommt `move_accel` mal 1,5 bis
  2,0 (Aufholen), bis sie selbst ankommt, spätestens nach 5 s Echtzeit; dann Sprung. Nicht im Raum sichtbare Bewohner springen sofort.
- *Zeitplanname* abweichend: `T2R.schedule_reload(i, name, CLOCK.time, ar)`, dann `interrupt_npc`.

**Sie entscheidet nichts allein:** Ihr natives `t2_schedule_execute` läuft weiter, wenn ihr Gehirn läuft. Das lässt sich ohne
Patch des Spiels nicht abschalten. Es bleibt aber folgenlos, weil (a) die Uhr gleich ist, also führt ihr Zeitplan dieselben
fälligen Aktionen aus wie der des Hosts, (b) alles Zufällige (Aktivität, Routine, Ort) nach dem nächsten Host-Satz überschrieben
wird (höchstens ein 0,5-s-Blitz), (c) wir bei Abweichung jeden betroffenen Bewohner neu anpassen. Zusätzlich hält der Mod die
Gehirn-Takte der Joinerin lang (`brain.ticks_until_run = max(…, 30)` bei Bewohnern, die der Host nicht gerade in Bewegung hat),
damit ihre Eigenentscheidung selten ist. Als Zähler im Labor: „Adoptionen je Minute im Ruhezustand“ muss gegen 0 gehen
(Abschnitt 8). Steigt er, kämpft ihr Gehirn gegen den Host, dann folgt Stufe „Gehirn dauerhaft aus“ (Abschnitt 9, Frage 3).

### 3.3 Ebene P: genaue Position im gemeinsamen Raum

Gemeinsamer Raum = Host und Joinerin sind in derselben `location_id` (der Mod kennt beide Räume aus `out.json`/`remote.json`).

**Host:** alle 100 ms (zeitbasiert, `current_time()`, nicht jeder Sync-Tick) für jede `par_NPC`-Instanz: `x, y` (Ganzzahl),
Blick `c` (Cardinal 0..3), Animation `an` (Index in einer kleinen festen Liste, wie beim Geist), `fl` = Bit 0 geht, Bit 1 hält
(Gespräch), Bit 2 sitzt. Zeile bleibt in der Liste, solange sich etwas geändert hat und drei Proben danach (damit der Stillstand
ankommt), dann fällt sie heraus. Beim Raumbeitritt der Joinerin und alle 2 s volle Liste (`npf`).

```
"np": {"r": <location_id>, "i": <Proben-Zähler>, "a": [[idx, x, y, c, an, fl], ...], "f": 0|1}
```

Beispiel `[12,1234,567,2,5,1]` = 19 Byte; mit Komma 20.

**Joinerin:** je Zeile ein Puffer der letzten zwei Proben; je Frame linear zwischen den beiden mit 2 Probenlängen Verzögerung
(wie `obj_mp_ghost`, dort `mp_buf`/`mp_play`). Schreibt auf ihre Instanz: `x, y`, `position.x/y` (nötig, weil `update_position` aus
`position` rechnet), `me.location_position.pos`, `me.set_cardinality(c)` und `me.set_animation(an)` nur bei Änderung.
Die Interpolation wird beim Umsetzen aus `mp_update_ghost` in eine gemeinsame Funktion gezogen (kein zweiter Interpolator).
Abstand über 40 px zur Soll-Position: sofort setzen (Sprung); sonst weich.

**Folgen ohne Kampf mit dem FSM** (Reihenfolge der Mittel, billigstes zuerst):
1. `fsm.transition`-Filter (Hook im Katalog, Signatur nicht verifiziert): bei Übergang `Default → Pathfinding` einer Instanz im
   gemeinsamen Raum mit aktiver Verfolgung den Zustand beibehalten. Ohne Wirkung → 2.
2. Pro Frame (Frame-Hook) nach dem Spiel-Schritt: wenn `fsm.current_state_id() == NpcState.Pathfinding` und aktive Verfolgung,
   `fsm.change_state_instant(NpcState.Default)` und `me.itinerary = undefined`. `Default` lässt den Bewohner ansprechbar
   (`can_talk()` bleibt wahr, anders als in `Dummy`), die Position schreibt dann der Mod.
3. `NpcState.Dummy` ist **ausgeschlossen** für die Joinerin, weil `can_talk()` dort falsch ist und sie nicht mehr sprechen könnte.

Verfolgung endet, wenn: der Host den Raum verlässt, die Zeile des Bewohners 2 s lang fehlt (Fallback: eigener FSM übernimmt, danach
S gibt den Zustand), eine Szene läuft, oder die Verbindung weg ist.

### 3.4 Ebene H: Halt bei Gespräch und Geschenk

Bestätigte Einzelereignisse über den vorhandenen Weg (`mp_emit_event`, `evs/ea/evsess/evm`, MpMutations.gml). Neuer Ereignistyp:

```
{ k: "npt", n: <Bewohner-idx>, s: 1 | 0, g: 0 | 1, x: <Sprecher x>, y: <Sprecher y> }
//   s: 1 Beginn, 0 Ende; g: 1 Geschenk; x,y: Position des Sprechers (für die Blickrichtung)
```

**Auslöser (Absender):** Gesprächsbeginn mit einem Bewohner (`par_NPC.talk` / `receive_gift`; Hook `npc.gift_received` ist im
Katalog, für Reden: `dialogue.play_guard` oder Abfrage des Gesprächsstatus, siehe Abschnitt 9, Frage 2). Ende: `dialogue.conversation_finished`.
Ein Ereignis je Beginn und je Ende, nicht je Frame. Zwei Ereignisse bei Gespräch, drei bei Geschenk (Geschenk + Gespräch laufen
nacheinander; das `s:0` kommt erst am Ende des Gesprächs).

**Empfänger:** `global.mp_npc_hold[n] = { until: current_time() + 60000, face: Blick zu (x,y) }`.
- *Im Raum sichtbar (Instanz da):* Instanz anhalten und zum Sprecher drehen. Anhalten: `move_spd.set_zero()` je Frame und
  `fsm.change_state_instant(NpcState.Dummy)` mit `dummy_exit_condition = DummyExitCondition.Never` (auf dem **Host** und bei der
  Zuhörerin unproblematisch; `can_talk()` wird in `Dummy` falsch, und das ist gewollt, es verhindert doppeltes Ansprechen). Blick:
  `me.set_cardinality(angle_to_cardinal(point_direction(x, y, sx, sy)))`, Animation `on_pause_speaking` wie `npcs_enter_pause_animations`
  (par_NPC/NpcUtils.gml) setzt sie.
- *Nicht im Raum (nur Daten):* `npc.brain.ticks_until_run` jeden Tick auf mindestens 2 halten und `simulated_distance_traveled` nicht
  weiterlaufen lassen (kein Gehirn-Tick, also auch kein Fortschritt). Die Uhr läuft weiter, beim Ende holt `schedule_execute`
  die fälligen Aktionen nach (wenige Sekunden verspätet).
- **Ende** (`s:0`) oder `until` abgelaufen (60 s Sicherung): Hold löschen, Instanz mit `fsm.change_state(itinerary != undefined ?
  Pathfinding : Default)` freigeben, `ticks_until_run = 0`. Ebene S/P gleicht danach nach.

**Wer spricht, hat es schon:** Der Rechner des Sprechers friert ohnehin alle seine Bewohner ein (`non_cutscene_pause`) und dreht den
Gesprächspartner selbst. Das Ereignis wirkt also beim **anderen** Rechner. Dort entsteht „der Bewohner bleibt stehen und schaut
den Sprecher an“. Im gemeinsamen Raum zeigt das ein Zusatz: sendet der Host (spricht der Host), friert sein Rechner ein, die Proben
bleiben gleich (Zeile fällt nach drei Proben heraus), ihre Instanz steht also von selbst; das Ereignis liefert hier nur die
Blickrichtung und die Haltezeit. Spricht die Joinerin, kommt das Ereignis beim Host an, sein Bewohner hält an und dreht sich;
seine Proben (Stillstand, Blick, Animation) zeigen es ihr bestätigend.

**Verschiedene Orte:** Spricht sie mit Bewohner n, den der Host nicht sieht, so hält n in der Host-Simulation (nur Daten, `ticks_until_run`).
Ohne das ginge n auf dem Host weiter, ihre Seite würde beim Ende per S das Ziel des Hosts übernehmen und n sprunghaft versetzen.

## 4. Randfälle

| Fall | Verhalten |
|---|---|
| Bewohner betritt/verlässt den gemeinsamen Raum | Ebene S meldet `loc`-Wechsel. P: Zeile erscheint mit erster Probe, bei Verlassen fällt sie weg. Ihre Instanz wird vom Spiel erzeugt/zerstört (Raum-Tür-Übergang `look_for_entry_transition`); die erste Probe setzt sofort (kein Weichzeichnen aus dem Nichts). Betritt n den Raum und sie ist noch nicht „bereit“ (Raumwechsel), wird die Zeile beim nächsten Vollbild gesetzt |
| Zeitplan-Teleport (Aktion `SwapSchedule`, Tagesbeginn, Schlaf) | Kommt als S-Zeile mit neuem Namen/Ort. Ihre Instanz im selben Raum springt (P-Abstand über 40 px). Schlafen/Tagesende: Der Host entscheidet den neuen Tag; ihre Bewohner übernehmen mit dem Weltstand (`mp_joiner_day_tick`), danach sendet der Host ein Vollbild S. **Reihenfolge:** erst Weltkopie, dann S-Vollbild |
| Szene (MIST läuft, `MIST.is_running()`) | Der Szenen-Gleichschritt besitzt die beteiligten Bewohner. Solange `MIST.is_running()` auf **einer** der Seiten wahr ist: kein Senden P/H, kein Anwenden (Haltungen löschen). Nach der Szene: S-Vollbild vom Host, danach P normal. Die Szene selbst bleibt unangetastet |
| Fest (Festival) | Zeitplan-Wechsel zum Tagesbeginn (`todays_festival` wählt `*_festival`-Zeitpläne): S trägt Namen und Ort. Skriptteile des Festes sind MIST-Szenen: wie Szene. Kein Sonderweg |
| Joinerin kommt in einen Raum, in dem der Host schon ist | Beim Raumwechsel der Gegenseite setzt der Host `np.f = 1` (volle Liste) für 2 s. Ihre Instanzen starten per `spawn_npc` an den S-Orten und springen mit der ersten Probe auf den Host-Wert |
| Host kommt in einen Raum, in dem die Joinerin schon ist | Gleich: P startet, ihre Instanzen werden verfolgt. Falls ihre Instanz gerade geht, wird nach Abschnitt 3.3 umgestellt |
| Sie ist allein im Raum (Host woanders) | Nur S. Ihre Bewohner laufen in ihrer Bildrate selbst, bekommen Fortschritt `pg` und Aufholen (3.2). Der Host simuliert diese Bewohner nur als Daten (Reise außerhalb) |
| Beide gleichzeitig mit demselben Bewohner | Der Host-Halt gewinnt: kommt `npt s:1` an, während der Host selbst `talk` hat, bleibt sein Gespräch, das Ereignis wirkt nur als Hold-Eintrag (`can_talk()` falsch auf Dummy verhindert das zweite Ansprechen auf der Joinerseite erst nach dem Ereignis). **Kurzes Rennen bleibt möglich** (siehe Risiko 4) |
| Trennung / Partner geht | Alle Holds löschen, `ticks_until_run = 0`, `brain_dead = false`, Verfolgung aus. Der Zustand, den sie zuletzt übernommen hat, ist ein vollständiger Spielstand-Zustand (Name, Ort, `ar` passen zusammen), ihr Gehirn macht dort ohne Sprung weiter |
| Ihr Rechner ist sehr langsam | P ist zeitbasiert (100 ms Host-Zeit); sie interpoliert nach `current_time()`. Weniger Frames heißt gröbere Bewegung, nicht Abdrift |
| Bewohner, der nur Daten ist, aber Gespräch/Geschenk ausgelöst wurde | Nicht möglich ohne Instanz; Geschenk/Gespräch laufen immer an einer Instanz der sprechenden Seite |

## 5. Risiken

1. **Feststeckende Bewohner:** Instanz im Zustand `Dummy` oder mit gelöschtem `itinerary`, nachdem die Gegenseite weg ist oder ein
   `s:0` verloren ging. Gegenmittel: Hold hat 60 s Haltezeit (`until`); Verfolgung hat Zeilen-Timeout (2 s); bei Trennung alles
   zurück; beim Szene-/Raum-Ende Vollbild. Labor-Prüfung „stuck“ (Abschnitt 8).
2. **Bewohner läuft gegen Wände:** P setzt Positionen, die auf ihrer Seite keine freie Kachel sind (gleiche Karte, gleiche
   Hindernisse, aber ihre Spielerinstanz oder Dekoration kann anders stehen). Gegenmittel: nur Host-Positionen aus dem Host-Pfad, der
   dieselbe Karte hat; Sprung statt Rutschen; die Kachel-Reservierung (`GRID`) der Instanz wird beim Setzen mit
   `release_reservations` freigegeben und beim Wegfall der Verfolgung neu gesetzt (`PathfindingAgent.reserve_new_square`).
3. **Kampf Gehirn gegen Mod:** ihr FSM startet `Pathfinding`, der Mod setzt zurück: Flackern. Gegenmittel in 3.3 (Filter, danach
   Zurücksetzen nach jedem Schritt); Zähler für „Rücksetzungen je Minute“ im `pf`.
4. **Doppelte Interaktion:** beide sprechen oder schenken zugleich (Rennen von etwa einer Verzögerung, bei 20 Hz Sync und
   Relais etwa 100 bis 300 ms). Der Hold-Eintrag verhindert das zweite Ansprechen erst, nachdem `npt s:1` angekommen ist; davor sind
   zwei Gespräche möglich. Das Spiel kennt keinen Schutz dagegen (nicht geprüft, ob `gift_flag` ein zweites Geschenk am selben Tag
   sperrt). Kein neuer Schutz im Plan; als Restrisiko im Labor prüfen (Test 7).
5. **Zeitplan-Abdrift nach Trennung:** Die Joinerin spielt mit dem zuletzt übernommenen Zustand weiter, ihre Uhr stimmt (Weltkopie).
   Der Host-Spielstand bleibt die gemeinsame Welt. Beim nächsten Verbinden ersetzt das S-Vollbild ihren Zustand. Es entsteht
   kein Verlust, solange niemand ihren Bewohner-Zustand als „ihre“ Wahrheit speichert (siehe unten: Speicherung).
6. **Speicherung der Joinerin:** Ihr Spielstand enthält nach der Sitzung die übernommenen Bewohner-Zustände (nicht die ihrer Reise). Ihr
   Spielstand und der Host sind sowieso eine Welt (Host-Spielstand führt). Kein zusätzlicher Schutz nötig; als Risiko vermerkt, falls
   sie später allein weiterspielt: sie startet mit Host-Orten, ohne Sprung.
7. **Zeitplan-Aktionen mit Nebenwirkung** (`process_t2_action`: Fakten schreiben, Briefe, `SwapSchedule`): sie führt dieselben aus wie der
   Host, wenn ihr natives `schedule_execute` fällig wird. Doppelte Weltfakten sind bereits durch `mp_prog_*` geregelt. Neu ist nichts, aber
   `schedule_reload` kann eine Aktion überspringen oder wiederholen. Im Labor einen Briefauslöser-Bewohner beobachten (Test 6).
8. **Rechenlast:** siehe Abschnitt 6. Gefahr nur, wenn P je Sync-Tick statt zeitbasiert läuft.
9. **Hooks nicht verifiziert** (Abschnitt 9): Ohne sie fallen wir auf Abfragen zurück (teurer, aber bekannte Kosten).

## 6. Daten, Rate, Kosten (Schätzung, mit `pf` messen)

Alle Zahlen sind Schätzungen aus den gelesenen Feldern und der bekannten Mod-Form; Messwerte kommen im Labor (neue `pf`-Schlüssel
über `mp_pf_add`, wie `by/js/fw/rd/jp`): `nh` Host-Probe in µs, `na` Anwenden in µs, `nb` zusätzliche Byte je Schreiben, `nr` Rücksetzungen/min.

| Posten | Ruhe (nur S) | 5 Bewohner gehen (P) | Tagesbeginn / Vollbild |
|---|---|---|---|
| Byte je out.json-Schreiben zusätzlich | 0 (kein neues Feld, wenn nichts neu) | etwa 20 Byte je Zeile, also etwa 100 bis 130 mit Kopf (`r`, `i`, `f`) | S-Vollbild etwa 4 KB einmal; alle 30 s etwa 1,7 KB (ohne Namen) |
| Schreiben je Sekunde durch NPC-Anteil | 0 | 10 (100 ms) bis höchstens die Sync-Rate, nie mehr | einmalig |
| Zusätzlicher Datenfluss | 0 | etwa 1,2 KB/s | etwa 4 KB einmal |
| Host-Rechenzeit | Reihum 6 Bewohner je Tick: etwa 6 · 4 µs = 24 µs | Probe alle 100 ms: ≤ 20 Instanzen · 3 µs = 60 µs je Probe, im Mittel etwa 10 µs je Frame | Vollbild bauen etwa 400 µs einmal |
| Joinerin-Rechenzeit | Zeilenvergleich bei neuem Text: etwa 20 µs | Anwenden/Interpolieren: ≤ 20 Instanzen · 2 µs = 40 µs je Frame; Parse im vorhandenen `jp` (etwa 2 bis 4 Prozent mehr Text) | `adopt` etwa 30 µs je Bewohner · 34 = 1,7 ms einmal (verteilt auf 10 Ticks) |

Einordnung: Ihr Sync-Schritt kostet heute 3 bis 30 ms (`ta`). Die Ruhekosten von S (unter 50 µs) und die Interpolation (unter
50 µs je Frame) liegen darunter. Das **Vollbild** (1,7 ms) wird deshalb auf mehrere Ticks verteilt (höchstens 6 Bewohner je Tick). Der
einzige Posten, der die Schreibrate treibt, ist P bei vielen Gehenden im Stadtraum (Aldaria); die 100-ms-Taktung und die
Drei-Proben-Regel halten ihn klein.

## 7. Umsetzung in Schritten (kleinste vollständige Änderung)

Neue Datei `mod/gml/MpNpc.gml` (alle Bewohner-Sachen), Anbindung an `mp_out_fill` (eine Zeile `mp_npc_fill(_s)`), an das Lesen
(`mp_npc_apply(remote)` in der Stelle, die `mp_apply_player_events` aufruft) und eine Zeile je Frame in `MpBoot` für die
Interpolation. Alles andere bleibt. Reihenfolge, jede Stufe einzeln committen und im Labor prüfen:

1. **H** (Ereignis `npt`, Hold-Tabelle, Freigabe, Aufräumen bei Trennung): kleinster Nutzen, kleinstes Risiko. Hook-Probe zuerst.
2. **S** (Zeilen, Vollbild, `adopt`, Aufholen, Fortschritt): löst „verschiedene Orte“ und „Zeitpläne abweichend“.
3. **P** (Probe, Puffer, Interpolation, Verfolgung ohne FSM-Kampf): löst „im selben Raum gleich“.
4. **Messwerte** in `pf` (`nh/na/nb/nr`) und im Mod-Log der Partner-Zahlen (`mp_perf_log_partner`).
5. Schalter `npc_sync2` (seit den Laborabstürzen vom 06.12.2026 Default aus) in den Einstellungen, damit ein Fehlschlag im Feld abschaltbar ist (ein Feld, kein Menü).

`tools/gmlcheck.sh` nach jeder Stufe (nur Aufrufe, die Spiel/MMAPI kennen; `current_time()` mit Klammern). Dieser Plan ändert
keinen GML-Code, der Check bleibt grün wie bei der Basis.

## 8. Labortests (Format wie `tests/lab/TESTS.md`; a = Host, b = Joinerin; Hilfsfunktionen kommen in `MpLab.gml`)

Neue Hilfen: `mp_lab_npc <idx|name>` (loc, x, y, State, itinerary ja/nein, Zeitplanname, `ar`, Hold, Verfolgung), `mp_lab_npc_all`
(alle 34 als Zeilen, zum Vergleich), `mp_lab_npc_stats` (Adoptionen/Rücksetzungen je Minute).

1. **S gleiche Orte zu jeder Zeit.** Beide in verschiedenen Räumen (a Farm, b Haus). 3 Spieltage lang je 2 Std. `clock jump 2 0`. Nach jedem Sprung 5 s warten, `mp_lab_npc_all` auf a und b vergleichen. Erwartet: `loc`, Name, `ar`, `act` gleich bei allen 34 (außer Bewohnern in Reise: `pg` ±15 Punkte). Heute: Orte weichen ab.
2. **P im selben Raum.** Beide in Aldaria. 60 s lang alle 5 s `mp_lab_npc_all` auf a und b. Erwartet: Abstand je Bewohner höchstens 12 px (einschließlich 100 ms + 100 ms Verzögerung), 0 Rücksetzungen/min im Ruhezustand, keine Dauerflackern (Bildvergleich Screenshot-Paar).
3. **Langsamer Rechner.** b mit gedrosselter Bildrate (`lab.sh` Option 30 fps oder `gamescope -r 30`). Test 2 wiederholen. Erwartet: gleiches Ergebnis, Abdrift wächst nicht.
4. **Gespräch.** a und b in Aldaria, a spricht einen Gehenden an. Erwartet: bei b bleibt der Bewohner binnen 0,5 s stehen, schaut zu a (Cardinal, `mp_lab_npc` Blick), bei Gesprächsende läuft er bei beiden weiter, gleiche Position ±12 px nach 3 s. Gegenprobe: b spricht, a sieht dasselbe.
5. **Geschenk in verschiedenen Orten.** b gibt in der Wirtschaft einem Bewohner ein Geschenk, a ist auf der Farm. Auf a: `mp_lab_npc` zeigt Hold während des Gesprächs, danach freigegeben, Zeitplanzustand weiter. Auf b sieht man keinen Sprung, wenn das Gespräch endet.
6. **Briefe und Aktionen.** Bewohner mit Brief-Aktion (`send_letter`-Zeitplan) beobachten: Brief kommt bei beiden genau einmal.
7. **Rennen.** a und b sprechen im selben 100-ms-Fenster denselben Bewohner an (Skript: `lab.sh key a e` und `key b e` aus einem Aufruf). Erwartet: kein Absturz, kein festhängender Bewohner (Test 8 danach grün). Zwei Gespräche sind erlaubt (bekanntes Restrisiko).
8. **Festhänger.** Nach jedem der Tests 2 bis 7: `mp_lab_npc_all` auf a und b, kein Bewohner mit Hold ohne laufendes Gespräch, keiner mit State `Dummy` außerhalb einer Szene, `lab.sh cmd b "clock jump 0 20"` bewegt alle weiter.
9. **Beitritt in belegten Raum.** a in Aldaria 30 s allein, dann b betritt Aldaria. Erwartet: binnen 2 s stehen alle Bewohner auf ±12 px.
10. **Raumwechsel des Bewohners.** Bewohner geht von Aldaria in die Wirtschaft (a und b in Aldaria, Tür sichtbar). Erwartet: beide sehen ihn zur Tür gehen und verschwinden, nur einmal.
11. **Szene.** Eine MIST-Szene starten (Szenen-Gleichschritt). Erwartet: während der Szene kein NPC-Anpassen (`mp_lab_npc_stats` Adoptionen 0), nach der Szene Vollbild, Bewohner gleich.
12. **Trennung.** `lab.sh` Relais trennen, 2 Minuten spielen, wieder verbinden. Erwartet: keine festen Bewohner, nach dem Verbinden S-Vollbild setzt gleiche Orte.
13. **Messung.** 5 Minuten Aldaria mit 5+ gehenden Bewohnern. `pf` beider Seiten ablesen: `by` gegen Basis, `nh`, `na`, `nb`, `ta`. Ziel: `ta` auf b steigt um höchstens 0,2 ms im Mittel, `nb` unter 200 Byte im Mittel.

## 9. Offen und nicht verifiziert (Labor-Proben vor dem Codieren)

1. **Reihenfolge Frame-Hook gegen `npcs_on_step`/Instanz-Step.** Setzt der Mod Position/Zustand vor dem Spielschritt, überschreibt der
   Schritt es noch im selben Frame. Probe: `mp_lab`-Hilfe schreibt `x` und liest es im nächsten `step_end`-Hook.
2. **Hook-Signaturen** `fsm.transition` (Filter), `dialogue.play_guard`, `dialogue.conversation_finished`, `npc.gift_received`,
   `game.room_changed`. Der Katalog nennt Namen und Art, nicht die Argumente. Ohne Gesprächs-Hook mit Bewohner-Id: Abfrage des
   Gesprächs (`T2R.npc_is_speaker_in_conversation(conv, npc)`) je Tick, solange ein Gespräch läuft.
3. **Wie stark ihr natives `schedule_execute` stört.** Wenn die Adoptionen/min im Ruhezustand hoch bleiben, ist die nächste Stufe
   „Gehirn der Joinerin aus“: `brain.ticks_until_run` auf einen sehr hohen Wert halten und alle Aktionen nur vom Host übernehmen.
   Gefahr: Zeitplan-Aktionen mit Nebenwirkung (Briefe) kämen dann nur über den Host, das passt zum Auftrag, muss aber geprüft werden.
4. **Event-Menge:** Wie viele Ereignisse hält `mp_ev_out` je Schreiben? `npt` sind wenige, S bleibt bewusst im Feld `ns`, nicht in Ereignissen.
5. **`t2_schedule_reload` mit laufender Aktion:** Gibt es doppelte Wirkungen (Aktion zweimal), wenn `had_arrived` wahr ist und die
   Aktion schon ausgeführt wurde? Spielstand-Laden tut genau das, der Fall „mitten im Tag, andere Aktion fällig“ gehört in Test 1 und 6.
6. **Kachel-Reservierungen** (`GRID`) bei Verfolgung ohne Pathfinding: Freigabe/Neusetzen (Risiko 2) ist aus dem Code abgeleitet, nicht
   probiert.
7. **Eigene Kachel-Grenzen:** 40 px Sprungschwelle und 100 ms Takt sind Startwerte, im Labor (Test 2/3) stellen.

## 10. Entscheidungen (zur Rückfrage nur, falls die Probe etwas ändert)

- Verfolgung statt Dummy für die Joinerin (Gespräche bleiben möglich).
- Ereignis `npt` nur für Halt/Blick, S/P tragen den Rest (Zustand ist kein Ereignis, sondern Zeilenzustand mit `q`).
- Zeitbasierte Proben (100 ms), nicht Sync-Takt-basiert, damit ihr Laptop mit niedriger Bildrate nicht mehr Last erzeugt.
- Kein zweiter Datei-Kanal. Alles in `out.json` mit Signatur-Gate; falls `ns` die Schreib-Größe im Alltag spürbar treibt (Messung in
  Test 13), wird `ns` in eine eigene Datei ausgelagert (das Relais müsste sie kennen; nicht geprüft).

## 11. Neubau 2: nur Zustände, die das Spiel selbst erzeugt (06.12.2026)

Anlass: alle Laborabstürze der Joinerin kamen aus der nativen Wegfindung; ein nativer Abbruch umgeht jedes `try/catch`, Schutz gibt
es nur durch Vermeidung. Ursachen und Regeln: `docs/PLAN-NPCSYNC2-ROOTCAUSE.md` (Abschnitt 4 mit den Änderungen aus 6). Umgesetzt:

- **Phasen je Bewohner**, jedes Mal aus dem Spiel gelesen (`mp_npc_phase`): WEG (keine Instanz), RAUS (Instanz, Daten woanders),
  REIN (Spiel-Dummy zu einem Punkt oder auf Zeit), RAUM (Default/Pathfinding, Daten hier), HALT (unser Halt), SPIEL (Spiel-Dummy mit
  `Never`: Gesprächsszene, Verabredung).
- **Eine Tür** (`mp_npc_do`): jeder Schreibzugriff (setzen, folgen, Folgenende, halten, lösen) läuft dort durch. Zu bei Pause,
  eigenem Gespräch, Überblendung, Szene und `mp_local_only`; jede Art nur in den Phasen, in denen das Spiel sie selbst macht. Nur das
  Lösen eines Halts geht immer (sonst stünde ein Bewohner nach dem Abschalten stumm im Dummy).
- **Setzen wie der Zeitplantausch des Spiels** (`mp_npc_place`): Instanz weg (im selben Bild), Zeitplan laden, Aktivität zurück,
  Ort = Ziel (angekommen) oder Abfahrtspunkt plus zeitbasiertes Gehen (`simulate_pathfind` ohne Zeitplan-Aktionen). Endet das auf
  einem Tür- oder Randpunkt, dessen Weg im Nachbarraum beginnt, nimmt es den Abfahrtspunkt. Nie kopierte x/y.
- **Auslöser** nur Zeitplanname oder „angekommen“; ein anderer Ort allein nur, wenn der Host-Bewohner steht. Gefolgte oder gehaltene
  Bewohner werden erst nach dem Folgen bzw. Halt gesetzt.
- **Proben**: der Host schickt nur Bewohner mit Daten in seinem Raum und ohne Dummy (außer eigenem Halt); jede Probe trägt ihren Raum;
  die Joinerin nimmt keine Probe auf Tür-, Rand- oder Nicht-Raster-Punkten an und vergisst beim eigenen Raumwechsel alles Folgen
  ohne zu schreiben. Folgen nur in RAUM; ein hereinkommender Bewohner geht seinen Eingang selbst zu Ende.
- **Folgenende** wird im nächsten offenen Bild geschrieben (letzte Probe auf Instanz und Daten, sonst Setzen wie oben), auch nach dem
  Abschalten; bei einer Szene nur vergessen.
- **Tage**: der Host-Token gilt einen Tag; die Joinerin nimmt Zeilen nur am Kalendertag des Hosts an und fordert bei ihrem
  Tageswechsel die volle Liste neu an.

**Prüfpunkte (Annahmen über den Rust-Teil, im Code `MP_NPC_ASSUME`), vom Stresstest zuerst zu bestätigen:** A1 Kartenweg ab einem
Eingangsknoten kehrt zurück und kann im Nachbarraum beginnen; A2 `t2_schedule_reload` führt keine Aktionen aus und
`schedule_prior_destination` stimmt danach; A3 Zeitplanzeiten sind Uhrzeiten (wie im Zeitsprung); A4 die Trellis-Suche findet den
Punkt, auf dem ein Bewohner steht. Stresstest: `tests/lab/npc-stress.sh`, Läufe NS16 bis NS30 in `tests/lab/TESTS.md`.

Offen wie vorher (kein bekannter Absturzweg): Gesprächsaktionen der Joinerin bleiben lokal (L-N8), ihre Uhr springt ohne
`npcs_time_jump` (L-N9), Ehestatus je Spielstand (L-N15).
