# Plan: Das Intro gemeinsam spielen

Stand 05.12.2026. Reine Planung: kein Code geändert, kein Spiel gestartet, Labor nicht angefasst.
Quellen sind die drei Untersuchungsberichte und eine Gegenprüfung im Repo.
`REF` = `~/.cache/mistria-ref/build-25915137/assets`. Was als **(ungeprüft)** markiert ist, wurde nur aus dem Code abgeleitet und noch nie im Spiel gesehen.

---

## Kurz gesagt (für euch beide)

**Empfehlung:** in zwei Stufen bauen.

- **Stufe 1 (immer sinnvoll, auch mit dem jetzigen Spielstand):**
  - Jede von euch erlebt die wichtigen Intro-Szenen selbst: die Hof-Einführung mit dem Werkzeug-Tutorial, den Caldarus-Traum und den Haustier-Traum mit Haustier-Auswahl.
  - Heute verliert sie diese Szenen oft. Wer zuerst dran ist, „verbraucht“ sie für beide. Sie bekommt dann nur still die Gegenstände, und die Haustier-Auswahl fällt ganz weg.
  - Dazu kommen zwei kleine Reparaturen: Die Begrüßungs-Quest lässt sich nicht mehr doppelt annehmen (sonst doppeltes Gold). Und die Figur der anderen Person läuft nicht mehr durch die eigenen Zwischensequenzen.
  - **Aufwand:** etwa 3 h Bau plus 3 h Labortest. **Risiko:** gering, kleine Änderungen an bestehenden Stellen.
- **Stufe 2 (nur, wenn ihr beide einen neuen Spielstand anfangt):**
  - Ihr klickt fast gleichzeitig auf „Neues Spiel“ und spielt Prolog und Ankunftstag im Gleichschritt.
  - Wer zuerst `E` drückt, blättert bei beiden weiter. Eine Antwortwahl gilt für beide, und Überspringen überspringt bei beiden.
  - Jede erstellt dabei ihre eigene Figur.
  - **Aufwand:** etwa 10 bis 13 h (davon 4 bis 6 h Labortest mit zwei frischen Spielen).
  - **Risiko:** mittel. Noch nichts davon wurde im Spiel ausprobiert.

**Was nicht geht:** Sie kann sein Intro nicht vom Titelbildschirm aus „zuschauen“. Szenen laufen nur in einer geladenen Welt mit eigener Spielfigur. Zusammen erleben heißt deshalb immer: Beide spielen die Szene im eigenen Spiel, und die Mod gleicht ab.

**Wie es sich anfühlt (Stufe 1):**

1. Sie startet ihr eigenes Spiel, erlebt Prolog, Figurenerstellung und Ankunftstag und landet danach auf seinem Hof.
2. Beim ersten Betreten des Hofs bekommt sie selbst die Einführung von Celine und Hayden, mit Hacke, Gießkanne und Samen.
3. Nachts träumt jede von euch selbst. Ab Frühlingstag 7 sucht sich jede ihr Haustier selbst aus.

**Wie es sich anfühlt (Stufe 1 + 2):** Ihr sitzt vor demselben Prolog, lest im selben Takt und trefft dieselbe Antwort. Danach macht jede ihre Figur, und beide wachen am 1. Frühling auf demselben Hof auf.

---

## Ausgangslage (was heute passiert)

- **Ihr Intro läuft vollständig lokal.**
  - Solange eine Szene läuft oder das Spiel pausiert ist, übernimmt sie keine Welt (`mod/gml/MpDay.gml:20-24`).
  - Zwischen Prolog, Figurenerstellung und `day_zero` gibt es keine Lücke (`REF/gml/scripts/.../Mist.gml:957-962`, `NewGame.gml:353-358`).
  - Die erste Übernahme seiner Welt passiert also nach `day_zero` in ihrem Schlafzimmer.
- **Szenen „wandern“ zum Partner.** Hat er eine Szene gesehen, wird sie über den Fakt `cutscene_seen_<id>` (`MpProgress.gml:460-461`) oder über den Snapshot (`MpWorld.gml:206-211`) bei ihr per `mp_adopt_scene` als gesehen eingetragen (`MpWorld.gml:216-231`).
  - Dann blockiert das Spiel ihre eigene Wiedergabe (`Mist.gml:288`).
  - Sie bekommt die Gegenstände ohne Szene, ohne Tutorial (`Mist.gml:1155-1159`) und ohne Haustier-Auswahl.
- **Traum-Wettlauf.** Wer zuerst schläft, für den läuft `end_day` sofort. `MIST.on_end_day()` spielt den Traum (`MpDay.gml:1-3`, `EndDay.gml:6`, `Mist.gml:297-305`). Der Fakt erreicht die Partnerin, die noch wach ist, und sie übernimmt die Szene. Das betrifft `the_unusual_tree_pt_2` und `pet_dream`. **(ungeprüft, nicht im Spiel nachgestellt)**
- **Quest doppelt annehmbar (im Code bestätigt).**
  - Der Snapshot baut ihr Questlog neu auf (`MpProgress.gml:768-779`), filtert aber ihr Auftragsbrett nicht.
  - `greet_the_townsfolk` bleibt dort stehen (`REF/fiddle/request_board.toml:12`) bis zu ihrem nächsten `new_day` (`NewDay.gml:195`).
  - Annehmen startet die Quest ohne Prüfung (`QuestLogMenu.gml:381`). Folge: erneut 100 Gold in die gemeinsame Kasse, 20 Ansehen und 3 Kartoffelsamen (`story_quests.toml:7`).
  - Der Live-Fall ist seit Commit `6768e96` behoben (`MpProgress.gml:259-261`). Der Snapshot-Fall ist noch offen.
  - Hinweis: Bericht 2 nennt diese Stelle „uncommitted“. Das ist veraltet, sie ist inzwischen committet.
- **Geist in der Szene.** Die Figur des Partners wird angezeigt, sobald beide am selben Ort sind. Es gibt keine Szenenprüfung (`MpManager.gml:227-238`). **(ungeprüft im Spiel)**
- **Herzen aus Szenen.** `mp_adopt_scene` setzt keine `heart_level_changes`. Das NPC-Polling überträgt Herzpunkte aber live als Maximum (`MpProgress.gml:493-516`). Caldarus' Herz aus `the_unusual_tree_pt_1` sollte also ankommen. **(ungeprüft)**

---

## Empfohlener Weg

### Stufe 1: „Jede erlebt ihre Szenen selbst“ (mit jedem Spielstand)

**Kernidee:** Eine kurze Liste von Szenen wird nie übernommen. Weder über den Fakt noch über den Snapshot kommen sie bei der anderen Person an. Jede spielt sie über ihren eigenen Auslöser: Hof betreten, schlafen.

Der Vorschlag aus Bericht 1, die Szene „als gesehen eintragen, aber trotzdem lokal spielen“, funktioniert nicht. Der Eintrag in `scene_history` blockiert genau diese Wiedergabe (`Mist.gml:288`). Deshalb werden diese Szenen gar nicht übernommen.

**Schritt 1: Liste in `mp_adopt_scene`** (`mod/gml/MpWorld.gml:216`)

```gml
// Played by each player on their own trigger (tutorial, dream, pet choice); adopting would block it (Mist.gml:288).
#macro MP_LOCAL_SCENES ["prologue", "day_zero", "farm_introduction", "the_unusual_tree_pt_2", "pet_dream", "pet_arrival"]
...
function mp_adopt_scene(_id) {
    if array_contains(MP_LOCAL_SCENES, _id) { return; }
    ...
```

Warum diese Szenen auf der Liste stehen:

| Szene | Grund |
|---|---|
| `prologue`, `day_zero` | Sie werden direkt mit `run_scene` gestartet, ohne Prüfung der Szenengeschichte (`Mist.gml:322,961`). Eine Übernahme würde nur die Suppe ein zweites Mal geben, wenn sein Fakt während ihrer Figurenerstellung ankommt (Risiko aus Bericht 3). |
| `farm_introduction` | Werkzeug und Farming-Tutorial (`farm_introduction.mist:183-186`). Danach darf man schlafen (`requirements.toml:146-147`). Sie steht auf seinem Hof, löst die Szene beim ersten Betreten also sofort selbst aus. |
| `the_unusual_tree_pt_2` | Traum (`cutscenes.toml:272-283`). Er setzt `pt_1` in ihrer Geschichte voraus, und `pt_1` wird weiter übernommen. Sie träumt also in ihrer eigenen Nacht. |
| `pet_dream`, `pet_arrival` | Haustier-Auswahl (`pet_dream.mist:3-21`, `AnimalMenu.gml:821-847`) und das „pets“-Tutorial (`pet_arrival.mist:75`). |

Was weiter übernommen wird: `adeline_quest_board` (die Quest ist ohnehin geteilt), `the_unusual_tree_pt_1` (die Baumentfernung ist Weltzustand und idempotent, `Mist.gml:1302`) und alles Spätere.

Der Fakt `cutscene_seen_<id>` wird weiter geschrieben (`MpProgress.gml:458`). Freischaltungen lesen `scene_history` (`Requirements.gml:246-250`), nicht den Fakt. Ob irgendwo der Fakt selbst ausgewertet wird, ist **(ungeprüft)**.

**Schritt 2: Auftragsbrett nach dem Snapshot filtern** (`mod/gml/MpProgress.gml`)

- Die drei Zeilen aus `mp_prog_on_quest_start` (`:259-261`) als `mp_prog_board_drop(_q)` herausziehen.
- Sie nach dem Neuaufbau (`:779`) für jede aktive und jede erledigte Quest aufrufen.
- Keine neue Logik, nur Wiederverwendung.

**Schritt 3: Geist während Szenen ausblenden** (`mod/gml/MpManager.gml`)

- In `mp_write_state` (`:131-146`) das Feld `cs: MIST.is_running()` mitsenden.
- In `mp_update_ghost` (`:238`): `ghost.visible = same_location && state[$ "cs"] != true && !MIST.is_running();`

**Bewusst nicht gebaut:**

- **Sperre „keine Weltübernahme vor `day_zero`“.** Die Figurenerstellung pausiert das Spiel (`fiddle/ui/menus/sub_menus.toml:40-42`, Bericht 2), und `mp_world_is_busy` greift dann schon über `game_paused()` (`MpDay.gml:21`). Eine zusätzliche Prüfung auf `scene_history` könnte Laborstände ohne `day_zero` dauerhaft blockieren. Erst im Labor prüfen (Test L3).
- **Bremse für seine 1,7-MB-Snapshots alle 20 s während ihres Intros** (`MpWorld.gml:510-516`, `MpDay.gml:125-130`). Erst im Labor messen, ob es ruckelt (Test L5).

### Stufe 2: Intro im Gleichschritt (nur bei neuem Spielstand für beide)

**Neue Datei `mod/gml/MpIntro.gml`** (etwa 60 bis 80 Zeilen) plus zwei Einhängepunkte:

1. **Weiterblättern spiegeln: `mp_intro_tick()`**
   - Wird in `mod/gml/MpBoot.gml:58` neben `mp_progress_tick()` aufgerufen.
   - Erkennt einen Zeilenwechsel über `(MIST.active_cutscene.id, driver.current_line.line_id)` und zählt die Wechsel je Szene.
   - Sendet dann `mp_emit_event({ k: "iadv", sc, n, p: driver.prompt_index_selected })`.
2. **Überspringen spiegeln:** Endet die Szene vorzeitig über `skip_current_cutscene()` (`Mist.gml:1231`), wird `{ k: "iskip", sc }` gesendet.
   - Wie ein Überspringen erkannt wird, ist noch offen **(ungeprüft)**. Wahrscheinlich über einen Hook oder eine Prüfung auf eine verlassene Szene vor deren letzter Zeile.
3. **Empfang** in `mod/gml/MpMutations.gml:470`, nach dem Muster von `bell`:
   - `if ev.k == "iadv" { mp_intro_on_adv(ev); continue; }` und dasselbe für `iskip`.
   - **Wichtig:** Diese Ereignisse dürfen **nicht** mit `p_` beginnen. `p_`-Ereignisse verwirft sie vor ihrem ersten Snapshot (`MpProgress.gml:820`). Ihr Intro liegt aber vollständig vor diesem Snapshot.
   - `mp_emit_event` selbst blockiert nichts (`MpMutations.gml:257-269`). `mp_write_state` sendet, sobald `obj_ari` existiert (`MpManager.gml:119-146`).
4. **`mp_intro_on_adv(ev)`** wendet das Ereignis nur an, wenn alle drei Bedingungen gelten:
   - Die Szene stimmt überein.
   - Der eigene Zähler steht bei `n-1`.
   - Die Textbox ist im Zustand Say, Ask oder Info (Muster aus `StoryExecutor.gml:146-154`).

   Bei einer Auswahl wird `TextboxMenu.select_prompt_option(p)` aufgerufen (`TextboxMenu.gml:937-957`), sonst `interact()`. Alles andere wird verworfen. Es gibt keine Warteschlange und keinen Echo-Filter: Wer hinterherliest, liest im eigenen Tempo und holt wieder auf, sobald die andere Person wartet.
5. **`mp_intro_on_skip(ev)`:** Läuft dieselbe Szene, wird `skip_current_cutscene()` aufgerufen.
6. **Ablauf für euch:**
   - Rolle Host bzw. Join schon auf dem Titelbildschirm wählen. Sie bleibt im neuen Spiel erhalten (`MpBoot.gml:46-53`), dieser Weg ist aber ungetestet.
   - Beide klicken „Neues Spiel“.
   - Kein Menü- oder UI-Umbau nötig.

Option (d) aus Bericht 3 („Szenenstart fernsteuern“) entfällt. Stufe 1 löst denselben Wettlauf um `farm_introduction` einfacher, weil die Szene gar nicht mehr übernommen wird.

---

## Labortests

Die Tests laufen erst, wenn du gerade nicht spielst. Labor: `~/.cache/mistria-lab`, Port 7778, eigene Spielkopie.

**Vorbereitung:**

- `tools/deploy.sh` (ohne `--prod`) installiert nur ins Labor. Es ruft `tools/gmlcheck.sh` auf.
- **Kleiner Baustein:** `tools/lab.sh` hat kein „Neues Spiel“. Nach dem Muster von `continue` (`tools/lab.sh:87`) kommt eine Zeile `newgame` dazu. Die Klickkoordinate muss vorher mit `tools/lab.sh shot a` ermittelt werden **(ungeprüft)**.
- Nach jedem Schritt die Logs beider Spiele lesen: `tools/lab.sh log a 300 | grep -E "MOMI-MP|failed|error"` (dasselbe für `b`). Jeder neue `failed`-Eintrag wird sofort behoben, bevor es weitergeht.

**Stufe 1** (Host `a` mit seinem Laborstand über `tools/lab-up.sh`, Joiner `b` frisch):

| Test | Ablauf | Prüfung (`python3 -I tools/mmapi.py <inst> …`) |
|---|---|---|
| L1: Hof-Einführung bei ihr | `b`: neues Spiel, Prolog und `day_zero` mit Escape überspringen, Figur bestätigen. Dann `mp_lab_role join`, `tools/lab.sh relay b join`, auf den Snapshot warten, dann `mp_lab_farm`. | Vor dem Betreten des Hofs: `mp_lab_scene farm_introduction` → `history: false`. Danach `true`. `mp_lab_count hoe_worn` = 1. `mp_lab_story "" "" "" sleep` → `req: true`. Bildschirmfoto: Celine und Hayden sind zu sehen. |
| L2: Traum bei beiden | Auf `a` ist `the_unusual_tree_pt_1` gesehen, `pt_2` noch nicht. `a` schläft zuerst, `b` 30 s später. | `mp_lab_scene the_unusual_tree_pt_2` auf beiden `history: true`. Das Log oder ein Bildschirmfoto von `b` zeigt, dass der Traum bei ihr lief. |
| L3: keine Weltübernahme in der Figurenerstellung | `b` neues Spiel mit Rolle Join, Host verbunden, 60 s im Erstellungsmenü bleiben. | Das Log von `b` enthält keine Zeile „adopted“ und keinen Fehler. Danach `mp_lab_count vegetable_soup` = 1. |
| L4: Auftragsbrett | Auf `a` ist `greet_the_townsfolk` erledigt. `b` übernimmt den Snapshot. | `mp_lab_story "" greet_the_townsfolk "" ""` auf `b` → `board: false`. |
| L5: Last während ihres Intros | `b` im Prolog, `a` in der Welt, 2 min laufen lassen. | Im Log von `a` die Snapshot-Zeitstempel ansehen und die Bildrate von `a` beobachten (Bildschirmfotos). |
| L6: Geist | `b` löst `farm_introduction` aus, während `a` auf dem Hof steht. | Bildschirmfoto von `a`: kein Geist während der Szene, danach wieder sichtbar. |
| L7: Haustier | Nur möglich, wenn der Laborstand Frühling ≥ 7 erreicht (siehe offene Fragen). | `mp_lab_scene pet_dream` auf beiden `true`. Bei beiden öffnet sich die Haustierwahl. |

**Stufe 2** (beide frisch):

| Test | Ablauf | Prüfung |
|---|---|---|
| L8: Rolle vom Titel | Rolle vor „Neues Spiel“ setzen (zuerst `tools/lab.sh role`; ob der MMAPI-Agent auf dem Titelbildschirm erreichbar ist, ist offen). | Im Spiel liefert `mp_lab_role` die gesetzte Rolle. Relays verbunden. |
| L9: Weiterblättern | Fünfmal `tools/lab.sh key a e`, `b` bleibt unberührt. | `b` steht auf derselben Zeile. Dafür kommt ein kleiner Helfer `mp_lab_intro()` in `MpLab.gml` dazu, der `{sc, n, line}` liefert. |
| L10: Auswahl | In `day_zero` an der Auswahl (`day_zero.mist:758`) auf `b` die zweite Antwort wählen. | Auf `a` gibt `mp_lab_intro()` dieselbe Auswahl zurück. |
| L11: Überspringen | Escape plus Bestätigung nur auf `a`. | `b` springt mit. Beide landen in der Figurenerstellung. `vegetable_soup` = 1 bei beiden. |
| L12: Ende-zu-Ende | Bis zum ersten Schlafen. | Hacke, Gießkanne und Samen je einmal pro Person. Beide schlafen, Tag 2 beginnt, keine `failed`-Zeilen. |

---

## Aufwand

| Teil | Bau | Labor | Summe |
|---|---|---|---|
| Stufe 1 (Liste, Brettfilter, Geist, `newgame` in `lab.sh`) | ca. 2–3 h | ca. 3 h | **ca. 5–6 h** |
| Stufe 2 (`MpIntro.gml`, Empfang, Lab-Helfer) | ca. 5–7 h | ca. 4–6 h | **ca. 10–13 h** |

---

## Risiken

- **Zwei Haustiere.** `PET` liegt in den Welt-Spieldaten (`SaveGame.gml:97`), steckt aber nicht im Mod-Snapshot (`MpWorld.gml:84-107`). Mit Stufe 1 wählt jede ihr eigenes Haustier, und jede sieht nur ihr eigenes. Wie das auf einem Hof aussieht, ist **(ungeprüft)**.
- **Szenen mit Auslöseobjekten.** Ein schon platzierter Auslöser prüft beim Feuern nicht noch einmal nach (`obj_cutscene_trigger.gml:8-25`). Mit der Liste ist das gewollt, für andere Szenen bleibt das seltene Doppel-Belohnungsrisiko bestehen **(ungeprüft)**.
- **`interact()` während der Text noch tippt.** Es ist offen, ob das die Zeile weiterschaltet oder nur den Text fertig anzeigt. Läuft das auseinander, laufen auch die Zähler auseinander. Stufe 2 verwirft dann nur Ereignisse, und es bleibt beim eigenen Tempo **(ungeprüft)**.
- **Auswahl bei Rückstand.** Wer hinterher ist, wählt für sich selbst. Beide Intro-Auswahlen scheinen nur den Dialog zu ändern **(ungeprüft)**.
- **Stufe 2 nur bei neuem Host-Spielstand.** Auf seinem fortgeschrittenen Stand würde ein erneutes Intro die Figurenerstellung wieder öffnen (`Mist.gml:957-962`).
- **Tägliche Quest-Neustarts.** Jeder Snapshot startet aktive Quests neu (`MpProgress.gml:777`). Das könnte Fortschritt zurücksetzen, unabhängig von diesem Plan **(ungeprüft)**.
- **Hard-Saves bei jeder Rollenaktivierung.** Jede Aktivierung legt einen neuen Speicherplatz an (`MpWorld.gml:279-281`, `MpMenu.gml:266`). Bei neuen Spielständen füllt sich die Liste schneller.

## Vorgabe des Nutzers (05.12.2026)

- Beim ersten Beitritt hat sie ihren eigenen Charakter-Editor mit Geburtstagswahl. Das gilt in jeder Stufe und auch,
  wenn ihr Prolog übersprungen wird: Figurenerstellung (`CustomizationMenu.gml:212-219`, Geburtstag per Kalender) läuft
  immer in ihrem eigenen Spiel. Geburtstag und Name bleiben ihre (`ARI.birthday`; Fakten `ari_birthday`, `ari_name` sind
  persönlich, `MpProgress.gml:66-70`).

## Entscheidungen (05.12.2026)

1. Beide fangen neu an: Stufe 1 und Stufe 2 (Intro im Gleichschritt) werden gebaut.
2. Haustier: jede Person ihr eigenes.
3. Ihr Prolog läuft immer (kein Überspringen beim späteren Beitritt).
4. In Zwischensequenzen sind immer beide Spieler zu sehen (ersetzt Stufe 1, Schritt 3 „Geist ausblenden“). Spielen beide
   dieselbe Szene, steht die Partnerfigur neben der eigenen (Host links, Joinerin rechts), sonst an ihrer echten Position.
5. Beide sehen JEDE Zwischensequenz, Story-Fortschritt nur gemeinsam (Anlass: sie hat adeline_quest_board nicht gesehen).
   Kommt einer allein zu einem Ereignis, startet die Szene nicht: „Waiting for <Name>...“, das Ereignis bleibt bestehen.
   Kommt die andere Person dazu, läuft die Szene bei beiden im Gleichschritt. Ist niemand verbunden, läuft sie normal.
   Ausnahmen: MP_LOCAL_SCENES (Intro-Gleichschritt, Hof-Einführung, Träume, Haustier) und Szenen im Tagesende.

## Offene Fragen an euch

1. Fangt ihr beide neu an (dann Stufe 1 + 2) oder behältst du deinen Stand (nur Stufe 1)?
2. Haustier: Ist ein eigenes Haustier pro Person in Ordnung, oder soll es ein gemeinsames werden? Ein gemeinsames wäre eine eigene Baustelle.
3. Soll ihr Prolog bei einem späteren Beitritt auf Wunsch automatisch übersprungen werden (Option c)? Aufwand etwa 1 h + 1 h Labor. Sie verpasst damit aber die Geschichte.

---

## Verworfene Optionen

| Option | Erlebnis | Warum nicht |
|---|---|---|
| (a) Sie schaut sein Intro vom Titel aus | Zuschauen | Vor „Neues Spiel“ gibt es keine Welt und kein `obj_ari` (`Game.gml:316-317`, `Mist.gml:320-420`). Technisch nicht machbar. |
| (c) wie heute: sie übernimmt seine Szenen | Gegenstände kommen still, ohne Tutorial und ohne Haustierwahl | Das ist der heutige Fehler. Stufe 1 ersetzt es. |
| (c') Überspringen über `STORY_ENABLED=false` | Kein Intro | Schaltet in ihrem Spielstand alle Story-Szenen dauerhaft ab (`Mist.gml:290`, `LoadGame.gml:56`). |
| (d) Szenenstart fernsteuern (`MIST.request_scene`) | Beide sehen die Hof-Einführung gleichzeitig | Stufe 1 löst den Wettlauf mit weniger Code. `request_scene` übergeht außerdem die Startprüfung (`Mist.gml:263-273`). |

Nicht geprüft: `set_fact` in den Dorfgesprächen, ob Briefe Quests doppelt starten, das Verhalten auf Windows oder in einem echten LAN, und ob der MMAPI-Agent auf dem Titelbildschirm erreichbar ist.

Risiko: Nichts davon wurde im Spiel ausprobiert. Die Liste in Stufe 1 ändert, wann Belohnungen bei ihr ankommen. Die Tests L1 bis L7 müssen deshalb vor `tools/deploy.sh --prod` bestanden sein.