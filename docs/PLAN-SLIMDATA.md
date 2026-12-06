# Plan: Viel weniger Daten je Sync-Tick (out.json / remote.json)

Stand 06.12.2026. Nur Entwurf aus dem Code (Basis release/5.2-beta3), nichts gebaut, nichts im Labor gemessen. Alle Byte-Zahlen sind aus der echten Datei von heute Nacht gerechnet (`momi_mp-disk-20261206-0304/out.json`, 20 851 Byte), alle Zeiten fehlen absichtlich: was ein Byte auf ihrem Laptop kostet, zeigen erst die `pf`-Werte aus beta 3.

## Kurz gesagt

Alle 3 Bilder (20 Ticks je Sekunde bei 60 fps) baut das Spiel den **ganzen** Zustand als Text, schreibt ihn nach `out.json`, das Relay liest und zerlegt ihn, schickt ihn weiter, schreibt ihn beim Partner als `remote.json`, und dessen Spiel zerlegt ihn wieder. Die Probe hat 20,8 KB, am frühen Abend waren es 52 KB. **Das sind 417 KB bis 1 MB je Sekunde, in jede Richtung, auch wenn niemand etwas tut.**

Der Grund steht in zwei Zeilen: Die **Ereignisliste** (`evs`) ist 82 % der Datei (17 067 von 20 851 Byte, 233 Ereignisse), weil jedes Ereignis bis zu 320 Ticks lang **immer wieder** mitgeschickt wird, ohne dass der Partner je bestätigt, dass er es hat. Der **Pfad** (`path`) ist weitere 15 % (3 189 Byte), weil er 60 Bilder Geschichte trägt, obwohl je Tick nur 3 neu sind.

Vorschlag in vier kleinen Schritten, alle nur in der Mod, plus eine Zeile im Relay:

1. **Bestätigung statt Dauerwiederholung:** Der Partner schreibt in seinen Zustand „bis Ereignis N deiner Sitzung X angewandt“ (`ea`). Wer das liest, wirft bestätigte Ereignisse aus seiner Liste. 17 KB werden zu fast nichts.
2. **Pfad nur so lang wie nötig** (6 Ticks statt 20) und als Zahlenliste statt Objektliste: 3,2 KB werden zu 0,5 KB.
3. **Nichts schreiben, wenn nichts passiert**, nur alle 0,5 s ein Herzschlag. Der Zähler `t` läuft weiter, die Ausfall-Erkennung (15 s) bleibt.
4. **Nicht neu zerlegen, was gleich geblieben ist:** Die Mod liest `remote.json` als Text, und nur wenn der Text anders ist als beim letzten Mal, kommt `json_parse`.

**Ergebnis (Rechnung):** laufende Figur 20,8 KB auf etwa 1,1 KB je Tick (19-mal weniger; gegen die 52 KB von früher 46-mal), Stillstand 20,8 KB je Tick auf 0,65 KB zweimal je Sekunde (rund 320-mal weniger Bytes, 10-mal weniger Schreibvorgänge). Ein fünfter, optionaler Schritt (selten ändernde Felder) bringt laufend nochmal auf 0,64 KB, lohnt sich aber erst, wenn die Messung zeigt, dass der Rest noch drückt.

---

## 1. Wie es heute läuft (aus dem Code)

**Schreiben** (`MpManager.gml`, `mp_write_state`, jeder Mod-Tick): Struct mit Identität, Ort, Position, `path = global.mp_samples` (60 Bilder), `evs = global.mp_ev_queue`, `evsess`, `t`, Uhr, Wetter, `appearance = ARI.animation_assets().serialize()`, `pf`, Bindung (`mb`, `mwd`, `mv`, `mpn`, `wid`), dann `json_stringify` und `save_text_file`. Auf dem Tagesende-Bild dasselbe aus `mp_write_sleep_state`.

**Ereignisse** (`MpMutations.gml`): `mp_emit_event` hängt an `global.mp_ev_queue` an und schneidet bei `MP_EV_HISTORY` = 320 vorn ab. **Es gibt nur diese eine Regel, wann ein Ereignis die Liste verlässt: wenn 320 neuere kamen.** Der Empfänger (`mp_apply_player_events`) merkt sich je Partner und Sitzung nur die höchste angewandte Nummer (`mp_evseq_by_pid`) und überspringt alles darunter. Beim ersten Lesen einer Sitzung setzt er die Marke auf das Maximum und wendet nichts an (die Momentaufnahme deckt das ab).

**Relay Host** (`RelayHost.cs`): liest `out.json` bei jedem Weckruf des Beobachters (mindestens alle 100 ms, Steam alle 50 ms), parst mit `JsonNode`, ersetzt `states[pid]`, baut **bei jeder Änderung** `BuildRemoteJson` (`DeepClone` jedes Zustands, `ToJsonString`), schreibt es über `.tmp` + Move nach `remote.json` und baut es für jeden Client noch einmal samt `JsonNode.Parse` zum Verschicken. Wichtig: Ändert sich nur die **eigene** `out.json` des Hosts, enthält `remote.json` (nur der Partner) denselben Inhalt wie vorher, wird aber trotzdem 20-mal je Sekunde neu geschrieben.

**Relay Client** (`RelayClient.cs`): liest `out.json`, schickt sie, und schreibt jedes empfangene `RelayStateUpdate` mit `File.WriteAllTextAsync` (ohne `.tmp`) nach `remote.json`. Hier läuft der Defender bei ihr.

**Lesen** (`mp_read_state`, jeder Tick): `try_read_json_file` (`buffer_load`, `json_parse` der ganzen Datei), Ausfall-Filter (`mp_state_is_stale`), dann je Spieler `mp_update_ghost` und `mp_apply_player_events`.

**Sendesperre** (`StateSendGate`): lässt einen Zustand nur durch, wenn der Text anders ist als der letzte. Weil `t` bei jedem Schreiben steigt, ist **jeder** Text anders: Die Sperre sperrt nie.

## 2. Messung an der Probe

20 851 Byte, kompakt (`json_stringify` schreibt kompakt, Python-Nachrechnung stimmt auf das Byte).

| Feld | Byte | Anteil | Bemerkung |
|---|---:|---:|---|
| `evs` (233 Ereignisse) | 17 067 | 81,9 % | seit Sitzungsstart nie entfernt |
| `path` (60 Bilder à 53 Byte) | 3 189 | 15,3 % | je Tick sind 3 Bilder neu |
| `appearance` | 217 | 1,0 % | ändert sich fast nie |
| `wfc` (Vorhersage, 28 Tage) | 64 | 0,3 % | ändert sich nur mit dem Tag |
| alles andere (22 Felder) | 314 | 1,5 % | `pf` 60, Rest klein |
| **Rest ohne `evs` und `path`** | **595** | 2,9 % | |

Die 233 Ereignisse nach Art (Byte im Text):

| Art | Anzahl | Byte | Was |
|---|---:|---:|---|
| `p_fc` | 89 | 7 422 | Welt-Fakten (Fortschritt), ~84 Byte je Ereignis |
| `gone` | 44 | 2 474 | Objekt entfernt (Zelle für Zelle) |
| `p_nb` | 36 | 1 876 | Herz-/Zahlenstand NPCs |
| `isp` | 5 | 1 341 | Item-Stapel, ~268 Byte je Stück (12 Felder, die meisten `null`) |
| `tgk` | 24 | 1 240 | |
| `iadv` | 13 | 895 | |
| Rest | 22 | 1 819 | `cstate`, `spawn`, `ipk`, `mpk`, `iskip`, `p_qs` |

**Warum so viele?** Nicht, weil so viel passiert, sondern weil nichts je entfernt wird: Seit dem Start der Sitzung (`evsess` 3b4036b7, Zähler `s` bis 233, `t` 4 559 Schreibvorgänge) steckt die ganze Liste in **jedem** der 4 559 Texte, und beide Seiten zerlegen sie jedes Mal von Neuem. Nach 320 Ereignissen deckelt `MP_EV_HISTORY` bei etwa 52 KB (so kamen die 52 KB früher in der Nacht zustande). Die Wiederholung hat einen Sinn: `remote.json` wird überschrieben, ein langsamer Leser (ihr Laptop) sieht nicht jeden Zustand, also muss ein Ereignis in mehreren stehen. Dafür braucht es aber eine **Bestätigung** und kein festes Fenster von 320.

Das Gleiche in klein beim Pfad: `MP_HISTORY` = 60 Bilder (1 s) bei 3 neuen je Tick. Der Geist (`obj_mp_ghost`) puffert nur 6 Bilder (`MP_TARGET_LAG`) und überbrückt Lücken durch Interpolation, 60 sind dafür weit mehr als nötig.

Weitere Beobachtungen: Der Ereignis-Strom selbst (wie viele `p_fc` entstehen) ist ein eigenes Thema und gehört nicht hierher. Die `isp`-Ereignisse tragen zwölf `null`-Felder je Stapel (~100 Byte je Ereignis); eine Kürzung beim Erzeugen wäre riskant (Empfänger setzt die Felder wieder ein) und bringt nach Schritt 1 fast nichts mehr, bleibt also draußen.

## 3. Vorschlag: kleinste Änderungen mit größter Wirkung

Reihenfolge nach Nutzen je Aufwand. Schritte 1 bis 4 sind **nur Mod (GML)**, Schritt 5 eine Zeile Relay.

### Schritt 1: Ereignisse bestätigen (spart ~17 KB je Tick, 82 %)

**Format:** Neues Feld `ea` im Zustand jedes Spielers: `"ea": ["3b4036b7", 233]` (23 Byte) = „Ich habe von dir die Sitzung 3b4036b7 bis Ereignis 233 angewandt.“ Quelle: `global.mp_evsess_by_pid[$ pid]` und `global.mp_evseq_by_pid[$ pid]` des Partners, beides gibt es schon. Fehlt die Marke (erstes Lesen noch nicht passiert), fehlt `ea`.

**Senden** (`mp_write_state`, `mp_write_sleep_state`): `evs` trägt nur Ereignisse, die noch nicht bestätigt sind. Das geschieht **beim Lesen** in `mp_read_state`: Für den Partnerzustand `p`, wenn `is_array(p[$ "ea"])` und `p.ea[0] == global.mp_ev_session`, wirft eine kleine Funktion `mp_ev_trim(p.ea[1])` vorn alles mit `s <= N` aus `global.mp_ev_queue`. Ein `ea` einer anderen Sitzung wird ignoriert; ein altes (zurückgebliebenes) `ea` hat eine kleinere Nummer und schneidet nichts ab.

**Solange kein Partner da ist** (`global.mp_partner == undefined`, nach dem schon vorhandenen Ausfall-Filter, kein neuer Dateizugriff), schickt der Sender `evs: []`, **behält aber die Liste** (Deckel 320 bleibt). Heute schreibt ein Host ohne Gast bis zu 52 KB je Tick ins Leere. Kommt der Partner wieder, bekommt er die Liste ab seiner letzten Bestätigung.

**Warum es verlässlich bleibt:**
- Bestätigt wird nur, was der Empfänger **angewandt oder bewusst übersprungen** hat (die Marke steigt auch bei übersprungenen Ereignissen). Mehr behauptet `ea` nie.
- Ein Ereignis bleibt, bis es bestätigt ist: Das ist strikt **mehr** Zustellsicherheit als das feste Fenster, denn ein langsamer Leser (Laptop, 15 fps) bekommt es so lange, wie er braucht, nicht nur 320 Ticks lang.
- `evsess` bleibt der Schutz bei Neustart des Senders (`mp_events_reset`): `ea` gilt nur für die genannte Sitzung.
- Neustart des Empfängers: sein erstes Lesen setzt die Marke auf das Maximum der gerade gesendeten Liste und überspringt sie (wie heute, Momentaufnahme deckt es ab). Die Liste ist jetzt kürzer, der Vorgang gleich. Ist die Liste beim ersten Lesen leer, setzt er die Marke auf 0 und wendet später alles Neue an (richtig, nichts ist verloren).
- Relay-Neuverbindung (Test T5): Während der Pause ist der Partner „nicht da“, Ereignisse bleiben in der Liste, nach der Rückkehr gehen sie raus. Marke und `evsess` bleiben unverändert.
- Es gibt keine Rückkopplung: Das Kürzen der Liste zählt nicht als Änderung (siehe Schritt 3), also löst eine Bestätigung kein weiteres Schreiben aus.

**Zeit bis zur Bestätigung:** Weg Spiel A → Relay → Relay → Spiel B → B schreibt `ea` → zurück ist etwa zwei Hin-und-Her-Wege plus zwei Mod-Ticks, also grob 0,1 bis 0,3 s auf dem LAN und mehr auf dem Internet. Je Ereignis sind das 2 bis 15 Ticks, in denen es mitgeschickt wird (heute 320 und mehr).

**Rückwärtskompatibel:** Alter Sender + neuer Empfänger: Sender ignoriert `ea`, verhält sich wie heute. Neuer Sender + alter Empfänger: Der schreibt kein `ea`, nichts wird abgeschnitten, Verhalten wie heute. Das Relay reicht Felder unverändert durch (`Payload` ist ein beliebiges `JsonObject`), nichts zu ändern.

### Schritt 2: Pfad kürzen und kompakt (spart ~2,7 KB je Tick)

- **Fenster:** Statt `global.mp_samples` ganz (60) nur die letzten `6 × deulo_mp_sync_interval()` Bilder (18 bei Intervall 3 = 0,3 s). Das deckt fünf verpasste Ticks. Mehr braucht der Geist nicht: Verpasste Bilder macht die Interpolation zwischen den vorhandenen wett (Lücke = geradliniger Übergang), sie gehen nicht „verloren“ wie ein Ereignis. (`global.mp_samples` selbst bleibt bei 60, andere Stellen lesen es.) Kompatibel mit alten Empfängern, die nach `s.i` filtern.
- **Form:** Jedes Bild als Zahlenliste `[i,x,y,z,c,an]` (28 statt 53 Byte). Der Empfänger (`mp_update_ghost`) nimmt beide Formen: `if is_array(s) { s = { i: s[0], x: s[1], y: s[2], z: s[3], c: s[4], an: is_nullish(s[5]) ? undefined : s[5] } }` (JSON-`null` in `an` wird sonst zu einem Wert, der nicht `undefined` ist). **Nicht rückwärtskompatibel:** Ein alter Empfänger liest `s.i` einer Liste und fällt um. Darum schreibt der Sender die Listenform nur, wenn `global.mp_partner[$ "mver"] == DEULO_MP_VERSION` (der Partner ist da und hat dieselbe Version), sonst die alte Objektform. Eine Zeile, kein Zusatzfeld.
- **Wirkung:** 60 Objekte 3 189 Byte → 18 Listen 505 Byte (Objektform: 955 Byte).

### Schritt 3: Nur schreiben, wenn sich etwas ändert (Stillstand: 10-mal weniger Schreibvorgänge)

Eine gemeinsame Funktion `mp_out_commit(_state, _sig)` ersetzt die zwei Stellen `save_text_file(mp_dir() + "/out.json", json_stringify(...))` (Spiel und Tagesende-Bild) und entscheidet vor dem teuren `json_stringify`:

- `_sig` ist ein billiger Text aus den Feldern, die sich **sinnvoll** ändern: `location_id`, `cs`, `ba`, `ma`, `att`, `held` (`on|s|idx|fl`), `zz`, `zw`, `wthr`, `whost`, `mb`, `mwd`, `mv`, `mpn`, `mver`, dazu das neueste Pfadbild (`x,y,z,c,an`), `global.mp_ev_seq` (neues Ereignis) und `ea` (neue Bestätigung). **Nicht** darin: `t`, `clk`, `cal`, `pf`, `path`-Verlauf, `evs`-Länge (damit Kürzen kein Schreiben auslöst). Ist `_sig` gleich dem beim letzten Schreiben **und** seit dem letzten Schreiben weniger als `MP_BEAT_MS` (500 ms, `current_time()`) vergangen: **nicht schreiben**, auch nicht stringifizieren.
- Sonst schreiben, `t` zählt wie heute nur bei echten Schreibvorgängen. Der **Herzschlag** alle 500 ms trägt alles (auch `clk`, `pf`), dann aber den Pfad nur mit dem neuesten Bild, damit er klein bleibt.
- `appearance` und `wfc` stehen **nicht** in `_sig` (sie zu bauen kostet mehr als das Sparen): Ein Wechsel (Kleidung, neue Vorhersage) kommt mit dem nächsten Schreiben, spätestens beim Herzschlag, also höchstens 0,5 s später. Der Geist merkt das nicht.

**Was daran hängt, und warum es hält:**
- **Ausfall-Erkennung:** `mp_state_is_stale` zählt Änderungen von `t`, Grenze 15 000 ms. Herzschlag 500 ms, also 30 Herzschläge Reserve, auch bei ihrem Laptop mit 15 fps.
- **Geist verschwindet nach 180 Bildern ohne Update** (`mp_last_update`): Herzschlag 0,5 s = 30 Bilder bei 60 fps, bei 15 fps 8 Bilder. Passt.
- **Geist und stehende Figur:** Steht der Spieler, ändert sich kein Pfadbild. **Neu nötig im Geist** (`mp_update_ghost`, 4 Zeilen): Kommt ein Bild mit `s.i > ghost.mp_last_i + 30` (der Sender hat im Stillstand nichts geschrieben, seine Bildnummer lief weiter), dann `ghost.mp_buf = []; ghost.mp_play = -1;` vor dem Einfügen. Ohne das gleitet der Geist beim Loslaufen über 100 und mehr Bildnummern vom alten Platz zum neuen (Wiedergabe `mp_play` holt mit höchstens 1,2 Bildern je Bild auf). Mit dem Leeren springt er nicht, weil der Spieler ja am alten Platz losläuft. Das hilft auch heute schon bei jeder echten Lücke.
- **Uhr der Joinerin** (`CLOCK.time = s.clk` in `mp_read_state`): Statt 20-mal je Sekunde wird sie im Stillstand 2-mal je Sekunde nachgezogen, beim Laufen weiter jeden Tick. Zwischendurch läuft ihre eigene Uhr. Unsichtbar, solange beide Uhren gleich schnell laufen; bei ihr mit niedriger Bildrate läuft die Uhr „pro Bild“ langsamer und springt alle 0,5 s nach. Das ist der einzige sichtbare Nebeneffekt, `MP_BEAT_MS` ist die Stellschraube (250 ms halbiert den Sprung, kostet 1,3 KB/s mehr).
- **Schlaf- und Tagesabläufe** (`zz`, `zw`, `cal`, `cs`): `zz`, `zw`, `cs` stehen in `_sig` und gehen sofort raus. `cal` ändert sich nur mit dem Tag, der Herzschlag trägt es nach (der Tageswechsel der Joinerin geht über `mp_day_*`, braucht `cal` höchstens 0,5 s später).
- **Relay:** Sieht seltener neue Texte, `StateSendGate` und Weckruf verhalten sich unverändert. Im Stillstand kommen nur noch zwei Texte je Sekunde, das Relay bleibt dazwischen untätig.

### Schritt 4: `json_parse` nur bei geändertem Text (spart das Zerlegen, ohne Verhaltensänderung)

In `mp_read_state`: `read_text_file` (in `try`, die Datei kann weg sein) statt `try_read_json_file`. Ist der Text **gleich** `global.mp_remote_raw`, dann nimmt die Mod den schon zerlegten `global.mp_remote_data` von letztem Mal und überspringt nur `json_parse`. Alles andere (Ausfall-Filter, `mp_update_ghost`, `mp_apply_player_events`, Uhr) läuft wie bisher, weil es auf denselben Daten wiederholbar ist: Die Marke je Partner macht Ereignisse einmalig, der Geist filtert Bilder nach `i`, und `mp_update_ghost` muss die Sichtbarkeit sowieso bei jedem Tick neu bewerten (wenn **wir** den Ort wechseln, bleibt der Partnerzustand gleich). Schlägt `json_parse` fehl (halb geschriebene Datei), bleibt der Cache unverändert und der Tick endet wie heute.

Warum ein Text-Vergleich statt der vorgeschlagenen `remote.seq`: Die Mod müsste die Zählerdatei sowieso öffnen und lesen (kein `file_size`/Änderungszeit in GML), das ist derselbe Dateizugriff wie auf die dann nur noch ~1 KB große `remote.json`. Der Vergleich zweier ~1-KB-Texte kostet gegen das Zerlegen mit seinen vielen kleinen Structs fast nichts. Kein zweites Datei-Paar, kein Relay-Umbau, keine Reihenfolge-Frage (`remote.seq` vor oder nach `remote.json`?). Entfällt.

### Schritt 5: Relay schreibt `remote.json` nur bei Änderung (eine Zeile)

`RelayHost.cs`: Merke den zuletzt geschriebenen Text (`lastRemote`); `WriteRemoteAsync` wird übersprungen, wenn `BuildRemoteJson(...)` gleich ist. Wirkt, wenn sich **nur die eigene** `out.json` des Hosts ändert (heute 20 Schreibvorgänge je Sekunde mit gleichem Inhalt, auf seinem Linux-PC). Dazu: Das zweite `JsonNode.Parse(json)` je Client in `PushToAll` ließe sich sparen, ist aber nach Schritt 1 bis 3 nur noch ein ~1-KB-Text und bleibt unangetastet. Ein Test in `MomiMpRelay.Tests`: „Host schreibt `remote.json` nicht neu, wenn der Partnerzustand gleich blieb“.

### Schritt 6 (optional, erst nach Messung): selten ändernde Felder nur bei Änderung

`appearance` (203), `wfc` (57), `mver`, `name`, `wid`, `mpn`, `wthr`, `whost` (zusammen 374 Byte) und `pf` (60) nur im Herzschlag oder bei Änderung senden. Das Relay reicht nur durch und **verschmilzt nichts**, darum muss die Mod des **Lesers** zusammensetzen: Cache `global.mp_partner_slow[$ pid]` mit diesen Schlüsseln, beim Lesen fehlende Schlüssel aus dem Cache auffüllen, vorhandene in den Cache nehmen. Nach dem Auffüllen sieht der restliche Code denselben vollen Zustand wie heute. Spart laufend 1 130 auf 635 Byte je Tick (−44 %), kostet aber die Leser-Mod einen Cache mit eigenen Fehlerfällen (Spiel-Neustart des Lesers lässt den Cache leer bis zum nächsten Herzschlag, höchstens 0,5 s; `whost` fehlt in der Zeit, die Joinerin zieht ihre Uhr dann erst zum Herzschlag nach). Empfehlung: erst Schritt 1 bis 5 ausliefern und mit den `pf`-Werten schauen, ob 1,1 KB je Tick auf ihrem Laptop noch spürbar sind.

### Messung ergänzen (klein, zusammen mit Schritt 1)

`mp_timed` misst `write_state` und `read_state` schon, aber nur als Maximum für das Labor (`job_us`), nicht in `pf`. Zwei Summen dazu (wie `pf_ts`/`pf_tn` in `MpBoot.gml`): `ws` und `rs` in `pf`, in µs Mittel. Dann zeigt der Host-Log nach beta 4 direkt, ob Schreiben oder Zerlegen auf ihrem Laptop das Teure war, und ob Schritt 6 nötig ist. Dazu in `pf` ein `wr` (Schreibvorgänge je Sekunde seit der letzten Meldung), damit man den Herzschlag-Effekt sieht.

## 4. Bytes je Tick, vorher / nachher

Grundlage: Probe von heute Nacht (233 Ereignisse, 60 Pfadbilder, 595 Byte Rest). Nachher: `evs` leer (typisch, Spitzen bis ein paar hundert Byte für 2 bis 15 Ticks), `ea` 23 Byte, Pfad 18 Listen-Bilder.

| Lage | Vorher | Nachher | Faktor |
|---|---:|---:|---:|
| Figur läuft, je Tick | 20 851 | **1 130** | 18,5 |
| dasselbe, Pfad in Objektform (alter Partner) | 20 851 | 1 580 | 13 |
| dasselbe, Ereignisliste auf Deckel (320, wie früher in der Nacht) | ~52 000 | 1 130 | 46 |
| Stillstand, je Herzschlag (0,5 s) | 20 851 je Tick | **654** | 32 je Text |
| dasselbe in Byte je Sekunde (60 fps, Intervall 3) | 417 000 | **1 300** | 320 |
| laufend, je Sekunde | 417 000 | 22 600 | 18,5 |
| mit Schritt 6, laufend je Tick | | 635 | 33 |
| Schreibvorgänge `out.json` je Sekunde, Stillstand | 20 | 2 | 10 |
| Zerlegen (`json_parse`) beim Partner je Sekunde, Stillstand | 20 × 20,8 KB | 2 × 0,65 KB | 320 |
| Host-Relay schreibt `remote.json` je Sekunde, Stillstand | ~20 (gleicher Inhalt) | 2 | 10 |

Netz (Relay zu Relay, Steam etwa 10 Zustände je Sekunde) fällt im gleichen Maß, weil das Relay den Zustand unverändert durchreicht.

## 5. Risiken und was dagegen steht

| Risiko | Gegenmaßnahme |
|---|---|
| `ea` lügt oder stammt aus einer anderen Sitzung | Nur Marke **angewandt/übersprungen**, nur mit passender `evsess`; ältere `ea` schneiden nichts ab (monoton). Der Sender löscht nie ohne Bestätigung außer durch den Deckel 320. |
| Ereignis geht beim Neustart des Partners verloren | Wie heute: Erstes Lesen überspringt, die Momentaufnahme deckt es ab. Der Vorgang ist gleich, die Liste nur kürzer. Das bekannte Rennen (Ereignis zwischen Momentaufnahme und erstem Lesen) bleibt **unverändert** bestehen und ist nicht Teil dieses Plans. |
| Partner kurz „weg“ (15 s eingefroren), Liste wächst | Sie wächst bis 320 und bleibt, wird aber nicht gesendet; wenn er zurückkommt, bekommt er sie. Deckel 320 wie heute. |
| Geist gleitet nach Stillstand | Lücken-Regel im Geist (Schritt 3), mit Test (siehe unten). |
| Uhr der Joinerin springt alle 0,5 s | `MP_BEAT_MS` als Stellschraube; sonst `clk` bei laufender Uhr (Host nicht still) alle 2 Ticks in `_sig`. |
| Pfad-Listenform trifft alte Mod | Nur bei gleicher `mver`; Unterschied zeigt der Versions-Hinweis (`mp_version_check`) an. |
| Vergessenes Feld in `_sig` (Zustand ändert sich, wird aber nicht geschrieben) | Schlimmstenfalls kommt die Änderung mit dem nächsten Herzschlag (≤ 0,5 s). `_sig` ist eine Aufzählung, jedes Feld einzeln im Code-Review prüfen. |
| Zwischengespeicherter Zustand wird von nachgelagertem Code verändert | Prüfen: `mp_update_ghost`, `mp_day_remember_host`, `mp_partner_on_event`, `mp_marriage_on_event` lesen nur. Wer Felder zurückschreibt, kopiert. |
| Beide Seiten müssen zusammen aktualisiert werden (Schritt 2 Listenform) | Sie tun es immer; sonst bleibt die Objektform, nichts bricht. |

## 6. Prüfen

- **Prüfer:** `tools/gmlcheck.sh` (Syntax und `gmlcalls`; `current_time()` mit Klammern), `dotnet build -c Release` und `dotnet test` in `relay/`.
- **Relay-Test:** Host schreibt `remote.json` nicht neu bei gleichem Partnerzustand (Schritt 5), vorhandene Tests zu `remote.json` müssen grün bleiben.
- **Labor** (im Labor, nicht jetzt): T5 (Relay-Abbruch und Rückkehr, `evsess` bleibt, keine doppelten Ereignisse, `hwm` steigt) wiederholen; `mp_lab_session` zeigt `evq` und `evq_bytes` — Erwartung im Ruhezustand: unter 10 Ereignisse, `out.json` unter 1,5 KB laufend, unter 1 KB im Stillstand; Truhe, Museum, Zeit der Joinerin; Geist steht still, läuft los (kein Gleiten); Spielneustart beider Seiten nacheinander (Sitzung und Marke); eine Seite wird langsam (Fenster im Hintergrund, 4 fps), prüfen, dass kein Ereignis verloren geht und die Liste nach dem Aufholen schrumpft.
- **Messen:** Nach beta 4 vergleichen sich die `pf`-Werte aus beta 3 (`ta`, `tm`, `fa`, `fm`) mit den neuen. Hat sie danach bei gleichem Spiel merklich weniger Tickkosten (`ta`) oder kürzere Bilder (`fa`), war es das Zerlegen/Schreiben; wenn nicht, liegt es woanders (Zeichnen, Szenen) und Schritt 6 spart nichts.

## 7. Umfang und Reihenfolge

| Schritt | Dateien | Zeilen (grob) | Wirkung (Probe) |
|---|---|---:|---|
| 1 Ereignisse bestätigen | `MpManager.gml` (`mp_write_state`, `mp_write_sleep_state`, `mp_read_state`), `MpMutations.gml` (`mp_ev_trim`) | ~25 | −17 KB je Tick |
| 2 Pfad kurz und kompakt | `MpManager.gml`, `obj_mp_ghost.gml` / `mp_update_ghost` | ~15 | −2,7 KB |
| 3 Nur bei Änderung schreiben | `MpManager.gml` (`mp_out_commit`), Geist (Lücke) | ~35 | 10-mal weniger Schreibvorgänge im Stillstand |
| 4 Zerlegen nur bei neuem Text | `MpManager.gml` (`mp_read_state`) | ~10 | kein Zerlegen im Stillstand |
| 5 Relay schreibt nur bei Änderung | `RelayHost.cs`, 1 Test | ~5 | Host-Relay: 20 Schreibvorgänge je Sekunde weniger |
| Messung `ws`, `rs`, `wr` | `MpBoot.gml`, `MpManager.gml` | ~8 | Beleg für beta 4 |
| 6 Selten ändernde Felder (optional) | `MpManager.gml` | ~30 | −0,5 KB, nur nach Messung |

Schritt 1 und 2 allein bringen schon 20,8 KB → 1,1 KB; 3 bis 5 machen aus dem Stillstand praktisch nichts.

**Bewusst nicht im Plan:** Ordner im RAM (`tmpfs`) auf deinem Linux-PC (der Datenträger ist dort nicht der Engpass, und bei ihr unter Windows geht es nicht); eine `remote.seq`-Datei (Schritt 4 begründet); das Kürzen der `null`-Felder in `isp`-Ereignissen; weniger Ereignisse erzeugen (`p_fc` in Scheiben); `JsonNode` im Relay durch Rohtext ersetzen; `.tmp` + Move auch im Client-Relay (würde ihr Windows-Schreiben um einen Schritt verlängern, ohne Bytes zu sparen).
