# Plan: Änderungen beim Partner sofort sehen

Stand 06.12.2026. Nur Entwurf aus dem Code, nichts gebaut, nichts im Labor gemessen. Alle Zeiten sind Rechnung aus dem Code (60 fps, Sync-Intervall 3, LAN) und nicht belegt.

## Kurz gesagt (für euch beide)

Ziel: Was einer tut, soll beim anderen nach etwa einer Fünftelsekunde zu sehen sein, nicht nach einer bis drei Sekunden.

**Wo die Zeit heute steckt:** Der Weg selbst (Spiel, Relay, Netz, Relay, Spiel) braucht auf dem LAN nur etwa 0,1 s. Die Sekunden entstehen davor: Quests, Abgabeboxen, Museum, Siegel, NPCs, Tiere und Heim werden nur einmal pro Sekunde angeschaut, Welt-Fakten alle drei Sekunden. Dazu kommen Truhen in anderen Orten alle halbe Sekunde.

**Was ihr danach merkt:**

1. **Quest annehmen oder abschließen:** beim Partner nach etwa 0,1 s (statt 0,5 s im Mittel, bis 1 s).
2. **Spenden ins Museum:** der Korb des anderen leert sich sofort, keine doppelte Spende mehr.
3. **Story- und Szenenstand (Welt-Fakten):** nach etwa 0,1 s statt 1,5 s im Mittel, bis 3 s.
4. **Herzen und Geschenke bei NPCs:** sofort bei beiden.
5. **Heim-Umbau, Abgabeboxen, Siegel:** nach etwa 0,1 s.
6. **Bei Spiel übers Internet:** weniger Last und weniger Stocken, weil nicht mehr jedes Mal die ganze Ereignis-Liste (bis 52 KB) gesendet wird.

**Muster für alles:** Das Spiel meldet nur „hier hat sich etwas geändert“ (ein Zähler), die vorhandene Abfrage der Mod läuft dann im nächsten Tick statt erst nach bis zu 60 Bildern. Die 60-Bilder-Abfrage bleibt als Netz. Echo-Schutz, Flap-Limit und Persönlich-Filter bleiben unverändert, weil dieselbe Abfrage die Arbeit macht.

**Was nicht geht oder sich nicht lohnt:** Siehe „Gestrichen“ am Ende.

---

## Latenz vorher / nachher (je Änderung bis sichtbar beim Partner, LAN)

Transport ab Erkennung: etwa 0,085 s im Mittel (Relay-Poll 26 ms, Netz 10 ms, Mod-Tick beim Partner 25 ms, Rest Verarbeitung), im schlechtesten Fall etwa 0,17 s.

| Bereich | Heute (Mittel / schlimmster Fall) | Nach Plan (Mittel / schlimmster Fall) |
|---|---|---|
| Quests | 0,6 s / 1,2 s | 0,11 s / 0,22 s |
| Museum | 0,6 s / 1,2 s | 0,11 s / 0,22 s |
| Welt-Fakten | 1,6 s / 3,2 s | 0,11 s / 0,22 s |
| NPC Herzen und Geschenke | 0,6 s / 1,2 s | 0,11 s / 0,22 s |
| Heim | 0,6 s / 1,2 s | 0,11 s / 0,22 s |
| Boxen, Siegel | 0,6 s / 1,2 s | 0,11 s / 0,22 s |
| Gold, Bodenitems, Grid, Truhen im Grid | schon pro Tick: 0,11 s / 0,22 s | mit Punkt 5: 0,085 s / 0,17 s |

Mit Punkt 5 (Relay-Beobachter) sinken alle Werte um etwa 26 ms. Bei Intervall 6 statt 3 kommen etwa 25 ms im Mittel dazu.

## Warum ein Tick und nicht „im Hook senden“

`mp_progress_tick` läuft **vor** `mp_tick` im selben Tick (`MpBoot.gml:56-61`). Setzt der Hook nur ein Zeichen, fährt die Abfrage im nächsten Tick, emittiert den Event, und `mp_write_state` schreibt ihn im selben Tick in `out.json`. Der Hook selbst tut keine Arbeit und emittiert nichts. Wartezeit bis zum Tick im Mittel 25 ms, schlimmstenfalls 50 ms.

Ein falsch gesetztes Zeichen ist harmlos: Die Abfrage vergleicht gegen die Basis und findet nichts. Das gilt auch, wenn der Hook beim Anwenden eines Partner-Events feuert, denn `mp_prog_on_*` zieht die Basis dabei schon nach (Beispiel `MpProgress.gml:566`). Ein Stummschalten der Hooks beim Anwenden ist darum nicht nötig. **Unbelegt, für jede `on_*`-Funktion im Labor prüfen** (Punkt 0).

---

## Reihenfolge: größter spürbarer Gewinn je Risiko zuerst

### 0. Messprobe und gemeinsame Grundlage
- **Was ihr merkt:** Nichts. Ohne diesen Punkt sind die Hooks geraten.
- **Heute:** Es gibt kein Wissen, welche Spielfunktionen bei Quest, Spende, Gespräch und Fakt wirklich aufgerufen werden und ob unsere Wrapper dabei umgangen werden. MMAPI-Events (`mmapi_on`) sind nur für `ui.menu_opened/closed` im Einsatz (`MpBoot.gml:75-86`, `MpMenu.gml:654-691`).
- **Bauen (zwei Teile):**
  - **Probe (Wegwerf):** die Kandidaten nur zählen und mit Namen ins Log schreiben: `QUEST_LOG.start/complete`, `ActiveQuest.progress`, `T2R.write` (Faktname), MMAPI `museum.donate_item`, `npc.heart_points`, `npc.gift_received`, `DECOR`-Methoden. Dann im Labor je eine Aktion ausführen: Quest annehmen, Item spenden, mit NPC sprechen, Geschenk, Möbel setzen, Box füllen. Ergebnis: welche Hooks feuern wirklich.
  - **Grundlage (bleibt):** `_st.dirty` im Fortschrittszustand (`mp_progress_state`, wird bei Rollenwechsel schon neu angelegt, `MpProgress.gml:962-966`). Ein Zähler je Bereich, Hook setzt ihn auf 2. `mp_progress_tick` fährt die Abfrage, wenn `mp_prog_poll_due(...)` **oder** der Zähler > 0 ist, und zählt ihn herunter. Zwei Durchläufe fangen den Fall ab, dass ein Seam vor der Änderung feuert. Dazu ein Einhänger `mp_hook_install()`, den `mp_progress_tick` am Anfang ruft: Marker `__mp_hook` je Instanz (`QUEST_LOG`, `DECOR`, `NPCS` werden bei jedem Spielladen neu angelegt, `Game.gml:11-45`), `T2R` nur einmal (`Setup.gml:148`).
- **Kosten je Bild:** keine zusätzlichen. Einhängen und Verbrauchen laufen im vorhandenen Tick (alle 3 Bilder). Ein Wrapper kostet pro Spielaufruf einen Funktionsaufruf und ein Schreiben.
- **Regeln für jeden Wrapper:** `method(self, ...)` mit gebundenem `this`, Original immer rufen, Rückgabewert durchreichen, Setzen des Zeichens in `try/catch`, nichts tun bei Rolle „off“.
- **Aufwand:** 3–4 h (Schätzung).
- **Risiko:** Gering, solange der Wrapper nur ein Zeichen setzt. Das Vorbild läuft schon (`MpIntro.gml:49-75`, `MIST.request_scene`).
- **Unbelegt:** ob interne Spielaufrufe den ersetzten Wert nutzen (statische oder gebundene Referenzen können den Wrapper umgehen). Die Probe klärt das. Ob `mp_prog_on_quests/_museum/_npcs/_home` die Basis lückenlos nachziehen. Teste: Partner-Event anwenden, danach im Log darf kein zweiter Event desselben Inhalts entstehen.

### 1. Quests: Annahme, Fortschritt, Abschluss
- **Was ihr merkt:** Der Quest-Stand des anderen ändert sich ohne Verzug. Grund: Quest-Stufen treiben die Erzählung, hier fällt Verzögerung am meisten auf.
- **Heute:** `mp_prog_quest_poll` (`MpProgress.gml:213`), alle 60 Bilder auf eigenem Tick. Bis 1 s (Mittel 0,5 s).
- **Bauen:** `QUEST_LOG.start`, `QUEST_LOG.complete` und `ActiveQuest.progress` wrappen (`QuestLog.gml:11, :74`), setzt `dirty.quests`. Zweites Signal: `ui.menu_closed` des Quest-Menüs (Annahme im Menü, `QuestLogMenu.gml:376-385`), das deckt auch das Request Board. Der 60-Bilder-Lauf bleibt.
- **Nachher:** Mittel 0,11 s, schlimmstenfalls 0,22 s.
- **Aufwand:** 1,5 h auf der Grundlage aus Punkt 0.
- **Risiko:** Gering bis mittel. Eine einzelne `ActiveQuest.progress`-Methode gehört einer Quest-Instanz: nur wrappen, wenn die Probe zeigt, dass sie je Instanz gebunden wird. Sonst reichen `start`/`complete` plus die Menü-Zeichen, der Rest bleibt beim 60-Bilder-Netz.
- **Unbelegt:** ob `complete` im gepatchten `assets.zip` den Seam `quest.complete` hat (`QuestLog.gml:39`); der Wrapper braucht ihn nicht.

### 2. Museum-Spenden
- **Was ihr merkt:** Gespendete Stücke und Museumsstand sind beim Partner sofort da. Ein offener Korb des anderen leert sich gleich, doppelte Spende desselben Stücks entfällt.
- **Heute:** `mp_prog_museum_poll` (`MpProgress.gml:369`), bis 1 s.
- **Bauen:** `donate_item` und `register_item_to_museum` sind globale Skriptfunktionen (`Museum.gml:106, :112`) und aus der Mod nicht ersetzbar. Reihenfolge der Wege:
  1. MMAPI-Event `museum.donate_item` (Seam `Museum.gml:113`) per `mmapi_on` als Zeichen.
  2. Fallback: der unter Punkt 3 gebaute `T2R.write`-Wrapper setzt `dirty.museum`, wenn der Faktname mit `museum_donated_` beginnt.
  3. Zusätzlich `ui.menu_closed` für das Spenden-Menü.
- **Nachher:** Mittel 0,11 s.
- **Aufwand:** 1,5 h.
- **Risiko:** Gering. Der Seam feuert vor der Änderung, darum zählt das Zeichen zweimal (Punkt 0), nie direkt auslesen.
- **Unbelegt:** ob die installierte MOMI-Version den Seam hat (ältere haben ihn nicht). Ob eine Spende wirklich `museum_donated_*` über `T2R.write` schreibt. Beides klärt die Probe.

### 3. Welt-Fakten (Szenen- und Story-Stand)
- **Was ihr merkt:** Szenenstände, Beziehungs- und Story-Flags beim Partner nach 0,1 s statt bis 3 s.
- **Heute:** Voller Scan alle 180 Bilder, über 60 Bilder verteilt (`MpProgress.gml:479-540`, `MP_PROG_FACT_EVERY`, ab feat/perf2 `MP_PROG_FACT_NET_FRAMES` (Netz alle 3000 Bilder, nur im ruhigen Moment, sonst auf Anlass), `MP_PROG_FACT_SCAN_FRAMES`). Bis 3 s, Mittel 1,5 s.
- **Bauen:** `T2R.write` einmal wrappen (`T2r.gml:427`). Der Wrapper merkt Name und Wert in `dirty.facts` (Struktur Name zu Wert, kein Emit). Neue kleine Funktion `mp_prog_fact_fast`: für jeden gemerkten Namen Persönlich-Filter, Vergleich der Signatur mit `_st.facts`, `mp_prog_flap_ok`, `p_fc`-Event, Basis nachziehen. Dasselbe wie ein Schnitt aus `mp_prog_fact_step` (`:499-518`), nur ohne den Scan über alle Namen. Der 180-Bilder-Scan bleibt als Netz.
- **Nachher:** Mittel 0,11 s, schlimmstenfalls 0,22 s, aber nur für Schreibwege über `T2R.write`.
- **Aufwand:** 2–3 h.
- **Risiko:** Mittel.
  - Native Schreibwege (`t2_write_world_fact`, `process_t2_action`, `T2r.gml:988`) sind unsichtbar. Das Netz bleibt, darf nie entfernt werden.
  - Der Wrapper feuert auch, wenn `mp_prog_on_facts` einen Partnerfakt schreibt (`MpProgress.gml:547-571`). Die Basis wird dort **nach** dem Schreiben gesetzt, also kein Echo, aber der Schnellweg muss `_st.fscan.touched` beachten.
  - Flackernde Fakten: Das Flap-Limit muss auch im Schnellweg greifen. Mehr Aufrufe dürfen es nicht schneller auslösen als Änderungen, es zählt Änderungen und nicht Läufe.
- **Unbelegt:** ob der Wert, der an `T2R.write` geht, dieselbe Signatur hat wie der aus `read_world` gelesene (Typumwandlung zum Beispiel bei Zahlen und Wahrheitswerten). Stimmt das nicht, kommt zum Schnell-Event später ein zweiter vom Netz-Scan, und das Flap-Limit zählt doppelt. Im Labor für zehn echte Fakten vergleichen.

### 4. NPC: Herzen, Gespräch, Geschenk, Dating
- **Was ihr merkt:** Herzpunkte und Geschenke wirken sofort für beide.
- **Heute:** `mp_prog_npc_poll` (`MpProgress.gml:591`), bis 1 s.
- **Bauen:** Nur wenn die Probe zeigt, dass die MMAPI-Events `npc.heart_points` (`Npc.gml:410`) und `npc.gift_received` (`par_NPC.gml:950`) feuern: als Zeichen `dirty.npcs` nutzen. Fehlen sie, den 60-Bilder-Takt nur für diese Abfrage auf 15 Bilder stellen (kleiner Eingriff in `mp_prog_poll_due`), sofern die Probe unter Punkt 0 zeigt, dass ein Lauf billig ist (`mp_job_done`-Zeit im Log).
- **Nachher:** Mittel 0,11 s mit Events, mit 15-Bilder-Takt mittel 0,2 s und schlimmstenfalls 0,3 s.
- **Aufwand:** 1 h für Events, 0,5 h für den Takt.
- **Risiko:** Gering. Beim Partner-Apply muss die Basis die Herzpunkte mitziehen, sonst Ping-Pong (Basis ist heute schon so gebaut, im Labor prüfen).
- **Unbelegt:** Ob die Events überhaupt vorhanden sind (MOMI-Stand). Wrapper auf einzelnen `Npc`-Instanzen (`Npc.gml:408, :441, :457`) sind möglich, aber mehr Aufwand (viele Instanzen, pro Ladung neu); nur wenn weder Events noch Takt reichen.

### 5. Relay: Datei-Beobachter statt Abfrage alle 50 ms
- **Was ihr merkt:** Etwa 26 ms weniger Verzögerung für alles, auch Figuren und Items. Nebenbei etwa 20 Dateilesungen pro Sekunde weniger.
- **Heute:** Das Relay schaut alle 50 ms in `out.json`, liest sie ganz und vergleicht (`RelayHost.cs:16, :151`, `RelayClient.cs:16, :133`, `RelayFileStore.cs`). Unter Windows rundet `Task.Delay` auf 15,6 ms, also 0 bis 64 ms, Mittel 32 ms.
- **Bauen:** `FileSystemWatcher` auf `out.json` (Änderung von Schreibzeit und Größe). Statt `Task.Delay(PollMs)` ein Warten auf `SemaphoreSlim`, das der Beobachter freigibt, mit Zeitgrenze 100 bis 250 ms als Netz. Bei Meldung 1 bis 2 ms warten, dann der vorhandene Lese- und Parse-Code. Eine halb geschriebene Datei wird übergangen, weil die nächste Meldung folgt (GML kürzt zuerst, daher zwei bis drei Meldungen je Schreibvorgang).
- **Nachher:** Mittel 5 ms statt 26 ms (Windows: Mittel 5 ms statt 32 ms).
- **Aufwand:** 2–3 h plus Tests (`MistriaTogether.Relay.Tests`, `IntegrationTests`).
- **Risiko:** Gering. Der Beobachter kann Meldungen auslassen (Puffer voll, Netzlaufwerk, synchronisierter Ordner), darum bleibt der Zeit-Fallback.
- **Unbelegt:** Verhalten unter Windows (ein Lab-Lauf nötig). Liegt der Austauschordner (`out.json`) bei euch in einem synchronisierten Ordner, melden Beobachter unzuverlässig; dann bleibt nur der Zeit-Fallback.

### 6. Relay: nur neue Ereignisse über das Netz
- **Was ihr merkt:** Bei Internet-Spiel weniger Stocken, weil nicht mehr 20 Mal pro Sekunde die ganze Liste geschickt wird. Auf dem LAN fast nichts.
- **Heute:** Jeder Zustand trägt die komplette Ereignis-Liste (bis 320 Events) und den Pfad. Echte `out.json` waren 5 KB, 19 KB und 52 KB (209 Events). Das Relay sendet alle 50 ms zuverlässig und geordnet (`RelayTransport.cs:19, :27, :48`), bei 52 KB etwa 8 Mbit/s je Richtung, und ein verlorenes Datagramm hält alle späteren Zustände auf.
- **Bauen:** `out.json` und `remote.json` bleiben unverändert (die Mod ändert sich nicht). Relay A sendet nur Events mit `s` über der zuletzt gesendeten Nummer (mit kleinem Überlapp, etwa 8) plus Position und Pfad. Die volle Liste geht beim Verbinden, bei neuem `evsess` und bei Snapshot-Anfrage. Relay B führt je Spieler einen Puffer (nach `s` zusammenführen, auf 320 begrenzt, bei neuem `evsess` leeren) und schreibt `remote.json` in der alten Form.
- **Nachher:** LAN unverändert (etwa 1 ms Netz). Internet: Nachricht von 5–52 KB auf etwa 1 KB, kein Rückstau mehr hinter einem verlorenen Datagramm.
- **Aufwand:** 5–7 h plus Tests (zusammenführen, Reset, Verbindungsabbruch).
- **Risiko:** Mittel. Fehler beim Zusammenführen verlieren Events, die Mod hat aber ihr 320-Events-Fenster gegen verpasste Lesungen. Beide Relays müssen gleichzeitig aktualisiert werden (Protokoll ändert sich), `package.sh` und Windows-Anleitung bedenken.
- **Hinweis zur Reihenfolge:** Wenn ihr übers Internet spielt und `out.json` regelmäßig über 20 KB wächst, **diesen Punkt vor Punkt 2 ziehen**. Prüfen mit einem `ls -l` der `out.json` während einer Sitzung.
- **Unbelegt:** Größe der Datagramme (MTU) und der Verlustrate bei euch.

### 7. Heim: Deko, Möbel, Hausausbau
- **Was ihr merkt:** Deko-Umbau und Ausbaustufen beim Partner nach 0,1 s statt bis 1 s.
- **Heute:** `mp_prog_home_poll` (`MpProgress.gml:796`), bis 1 s. Platzierungen im Grid laufen schon pro Tick.
- **Bauen:** `DECOR`-Methoden wrappen (`Decor.gml:212, :270, :349`), setzt `dirty.home`. `expand_farm` (`FarmExpansion.gml:7`) ist global und nicht wrappbar: Dafür im Tick drei Skalare vergleichen (`size_upgrade`, `upper_floor`, `FARM_EXPANDED`). Das ist eine kleine Zeile im vorhandenen Tick, nicht im Bild.
- **Nachher:** Mittel 0,11 s.
- **Aufwand:** 1,5 h.
- **Risiko:** Gering bis mittel. Möbel-Platzieren läuft zusätzlich über die Grid-Scans, die Basis des Heim-Polls darf sie nicht doppelt senden (Labor: Möbel setzen, zählen, wie viele Events entstehen). `DECOR` wird beim Laden neu angelegt, Marker je Instanz (Punkt 0).

### 8. Abgabeboxen und Siegel
- **Was ihr merkt:** Befüllte Boxen und Opfergaben beim Partner sofort. Bei gleichzeitigem Opfern entstehen keine Doppelgaben (Commit `cbb21d9` hat den Fall schon abgefedert).
- **Heute:** `mp_prog_tib_poll` (`:325`) und `mp_prog_seal_poll` (`:411`), bis 1 s.
- **Bauen:** Beim Schließen der Box- und Siegel-Menüs (`ui.menu_closed`, schon im Einsatz) `dirty.boxes` und `dirty.seals` setzen. Opfern und Befüllen geschehen im Menü, also reicht das Schließen.
- **Nachher:** Mittel 0,11 s nach dem Schließen. Während das Menü offen ist, ändert sich nichts beim Partner (Menüs pausieren wie im Solo-Spiel).
- **Aufwand:** 1 h.
- **Risiko:** Gering.
- **Unbelegt:** Welche Menü-Namen Box und Siegel haben (Probe aus Punkt 0 gibt sie aus). Ob das Siegel überhaupt über ein Menü läuft (`obj_seal_tablet.gml:72-97` ist ein Objekt-Ereignis); sonst bleibt das Netz.

---

## Gestrichen (Risiko größer als Gewinn)

| Was | Grund |
|---|---|
| Tiere (`Stable.register/deregister`) | Seltener Vorgang, der Tier-Scan läuft schon pro Tick. Gewinn nur beim Stallbestand. Jeder weitere Wrapper ist Pflegeaufwand. Später, wenn ein Doppelkauf auffällt. |
| Truhen in anderen Orten (Zähler über Slots) | Bis 0,5 s heute, kaum sichtbar, weil der Partner selten in diesem Moment dort schaut. Ein Zähler über fremde Orte bräuchte Zugriff auf Inventare, die gerade nicht geladen sind. |
| Mod liest `remote.json` jedes Bild über eine Marker-Datei | Spart etwa 25 ms. Risiko mittel: Der Neu-Abgleich nach angewendeten Partner-Events (`MpMutations.gml:118, :547`) könnte lokale Änderungen seit dem letzten Scan schlucken, wenn das Lesen außerhalb des Ticks läuft. Wäre nur mit vorgezogenem Scan sicher und müsste mit gleichzeitigen Änderungen im Labor getestet werden. Nicht für 25 ms. Erst erneut ansehen, wenn Punkt 5 und alle Hooks stehen und das Intervall größer als 3 wird. |
| `InventorySlot.updates` als Änderungszähler für Boxen und Siegel | Der Zähler läuft auch bei lokalem Neuzuweisen beim Anwenden eines Partner-Events: Echo-Risiko. `menu_closed` (Punkt 8) reicht. |
| Vergleich aller NPC-Skalare jeden Tick | Etwa 40 NPCs jeden Tick für einen Vorgang, der selten vorkommt. Die Events aus Punkt 4 sind kostenlos. |
| Eigener unzuverlässiger Kanal für Position (LiteNetLib) | Nur sinnvoll, wenn Verlust gemessen wird. Punkt 6 nimmt den Rückstau schon weitgehend weg. |
| UDP direkt aus GML (ohne Datei) | Unbekannt, ob der Mod-Interpreter `network_*` anbietet. Der Dateiweg kostet nur etwa 10 ms. |

## Gemeinsame Tests (je Punkt)

- Zwei Spiele im Labor: Aktion links, Zeit bis zum sichtbaren Ergebnis rechts messen (Log mit Zeitstempel an `mp_emit_event` und `mp_apply_player_events`), mit und ohne 60-Bilder-Netz (Takt testweise auf 600 setzen, um zu sehen, dass der Hook allein trägt).
- Nach dem Apply eines Partner-Events darf im Log kein zweites Event gleichen Inhalts folgen (Echo).
- Nach Rollenwechsel, Spielladen, Tageswechsel und Resync: Wrapper noch hängt (Marker je Instanz), kein Zeichen bleibt hängen.
- Relay-Punkte 5 und 6: Tests in `MistriaTogether.Relay.Tests` und `IntegrationTests`, dazu ein Lauf unter Windows.

## Summe

Punkte 0–4 (mod-seitig, größter Gewinn): etwa 9–12 h. Punkt 5: 2–3 h. Punkt 6: 5–7 h. Punkte 7–8: 2,5 h. Alles Schätzungen, nicht belegt.

**Übersprungen und Risiken:** Nichts gemessen, kein Spiel gestartet, alle Latenzen aus dem Code gerechnet (Windows-Timer, MTU, GML-Parsezeit sind Schätzungen). Die Entwürfe waren an einigen Stellen abgeschnitten (Truhen und Teile des Relay-Teils), Punkt 6 und die Streichungen bei Truhen sind daher eigene Schlüsse. Hauptrisiko: Hooks, die intern umgangen werden, und MMAPI-Seams, die vom MOMI-Stand abhängen. Beides klärt die Probe in Punkt 0, bevor irgendein Hook gebaut wird.
