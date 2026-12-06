# PLAN V6: Netcode in der Engine, Multiplayer "wie eingebaut"

Stand: 06.12.2026. Nur Recherche und Plan. Nichts davon wurde im Spiel ausgeführt (kein Spielstart, kein Steam-Init, keine Ports, kein Relay-Dienst). Alle Aufwände sind Schätzungen. Alles, was "belegt" heißt, stammt aus statischer Analyse (nm, readelf, objdump, strings, GML-Referenz, Mod- und Relay-Quellen).

## 1. Empfehlung (Entscheidung)

1. **Zielarchitektur: Route A, ein nativer In-Process-Teil, der über einen Shim der Steam-Bibliothek ins Spiel kommt.** Der Shim ist die einzige Stelle, an der fremder nativer Code in den Spielprozess gelangt. Das Spiel ruft seine `steam_*`-Builtins ohne Prüfung direkt in die Flat-API (belegt), also gibt es einen Einstieg ohne Reverse Engineering des Stripped-Binaries.
2. **Erster Schritt: Route D, schnellerer Kanal zum bestehenden Relay**, ohne Hook ins Spiel. Der Relay bleibt ein Prozess außerhalb, GML tauscht mit ihm Binärdaten statt JSON. Das ist Fallback und Dauerlösung zugleich, falls Route A scheitert.
3. **Dazwischen: "A-dünn".** Der Shim liefert nur Doorbell und Datenkanal (Shared Memory) zum vorhandenen Relay. Netzwerk, Steam-Transport und PAKE bleiben im C#-Relay. Erst wenn das trägt, wandert der Transport in den Prozess (optional, P6).
4. **Verworfen:** Route C (Hooks in die GML-Laufzeit-Builtin-Tabelle) wegen Stripped-Binary und Update-Fragilität. Route B (SDL3/FMOD-Proxy) nur als Taktgeber-Ersatz, nicht als Hauptroute. Route E (MMAPI/MOMI native Hooks) existiert nicht: MMAPI hat nur GML-Hooks.
5. **Der Netcode selbst ist unabhängig von der Route** und lässt sich schon auf Route D bauen: host-autoritativer Zustand mit Dirty-Tracking, verlässliche geordnete Events, binäre Kodierung, Deltas, Interest Management nach Ort, Interpolation, Uhrabgleich, Snapshot-Streaming beim Beitritt. Die Route entscheidet nur, wie schnell Bytes zwischen GML und Relay laufen.
6. **Vor jeder weiteren Arbeit: Spike P0** (siehe Abschnitt 8). Ohne dessen Ergebnis ist Route A nicht belegt.

Kurz: erst Protokoll und Kodierung bauen (P1 bis P3, route-unabhängig, sofort nützlich), parallel den Shim-Spike (P0) fahren, danach Kanal wechseln (P4), Transport optional später (P6).

## 2. Ausgangslage

- Spiel: Fields of Mistria, Build 25915137, Steam AppID 2142790. Native Rust-Engine mit eingebettetem GML (eigener Compiler und eigene VM), Binary gestrippt. Linkt `libsteam_api.so`, `libSDL3.so.0`, `libfmodstudio.so.14` über DT_NEEDED, RUNPATH `$ORIGIN`, BIND_NOW. Braucht glibc bis 2.39.
- Mod heute: GML (`mod/gml`, Einstieg `deulo_multiplayer_frame` in MpBoot.gml, Sync-Tick alle `deulo_mp_sync_interval()` Frames) plus externer C#-/.NET-10-Relay (LiteNetLib/UDP, Steam über selbst gebundene Flat-API mit 27 Funktionen, PAKE). Austausch über `out.json` und `remote.json` im Dateisystem.
- Kosten heute: 4 bis 5 ms je Tick, Nutzlasten um 20 KB, etwa 417 KB/s bis 1 MB/s je Richtung. Das verfehlt das Ziel (unter 0,5 ms je Frame) deutlich.
- GML kann keine Sockets, kein `external_call`, keine Prozesse starten (belegt). Verfügbar: `buffer_load`/`buffer_save`, `file_*`, `directory_*`, `clipboard_get/set_text`, `environment_get_variable`, `buffer_get_address`.
- Frühere Pläne (PLAN-NATIVE, PLAN-REALTIME, PLAN-SLIMDATA, PLAN-STEAM, STEAM-TEST) kommen zum selben Schluss: das Spiel kann den Relay nicht selbst starten; Steam führt den Relay unter AppID 2142790 als Teil des Spiels.

## 3. Routenvergleich

Bewertung: + gut, o mittel, - schlecht. Latenzziel: unter 0,5 ms je Frame im Spielthread, unter 50 ms LAN.

| Route | Machbarkeit (Belege) | Leistung | Robust gegen Spiel-Updates | Windows und Linux | Installation und Update | Recht, ToS, Anti-Cheat | Aufwand (Schätzung) |
|---|---|---|---|---|---|---|---|
| **A** In-Process-Modul via Steam-Shim | `steam_*`-Builtins rufen die Flat-API ohne Prüfung mit C-String-Zeigern (belegt). Linux: `LD_PRELOAD` oder Ersatz der `libsteam_api.so` (RUNPATH `$ORIGIN`). Rückkanal nur bool, deshalb Shared Buffer nötig (offen). | + Shared-Memory-Ring, Kosten im Mikrosekundenbereich | + Die Flat-API ist stabil und klein; kein Stripped-Symbol nötig | o Linux belegt. Windows: `steam_api64.dll`-Proxy oder Loader, Imports ungeprüft | o Linux: Startoption ohne Eingriff in den Spielordner. Windows: Datei im Spielordner, Steam "Dateien überprüfen" stellt sie zurück | o Einzelspieler, kein Anti-Cheat bekannt. Wir liefern nur eigene Dateien, keine Spieldateien. EULA ungelesen | 4 bis 6 Wochen bis Shim plus Kanal (Schätzung) |
| **A-dünn** Shim nur als Kanal zum Relay | wie A, aber nur Doorbell und Shared Memory | + | + | o | o | o | 2 bis 3 Wochen nach P0 (Schätzung) |
| **B** SDL3- oder FMOD-Proxy | `libSDL3.so.0` und `libfmodstudio.so.14` sind DT_NEEDED (belegt); `SDL_GL_SwapWindow`/`SDL_PollEvent` als Frame-Takt hookbar | + als Takt | + SDL3-API ist stabil | o gleiche Windows-Frage | o wie A | o | Nur Zusatz zu A, 1 Woche (Schätzung) |
| **C** Hook in die GML-Laufzeit-Builtin-Tabelle | Binary gestrippt, kein capstone/r2/Ghidra hier; Tabelle nur über Muster auffindbar | + | - bricht bei jedem Build | - | - | o | 6 bis 10 Wochen und dauerhaft Wartung (Schätzung). Nicht empfohlen. |
| **D** Relay außerhalb, schnellerer Kanal (Binärdateipaar, mmap, Named Pipe) | Läuft mit dem heutigen Spiel. `buffer_load`/`buffer_save` binär; Datei auf tmpfs oder RAM-Disk; Named Pipe und mmap nur über Dateien erreichbar | o Binär statt JSON spart den größten Teil; Dateiweg bleibt bei etwa 0,2 bis 1 ms je Lesen (Schätzung, ungemessen) | + keine Spielabhängigkeit | + reine Dateien | + wie heute | + unverändert | 2 bis 3 Wochen (Schätzung) |
| **E** MMAPI/MOMI native Hooks | MMAPI kennt nur `mmapi_on/filter/guard/override` für GML (belegt) | - | - | - | - | o | nicht machbar ohne Upstream-Änderung |

Zusätze zur Machbarkeit von A (belegte Punkte):
- Auflösungsreihenfolge Linux: Hauptprogramm, dann Preload, dann DT_NEEDED-Bibliotheken. Eine Preload-Bibliothek kann `SteamAPI_*` und `SteamAPI_ISteamUserStats_*` abfangen und über `RTLD_NEXT` an das Original weiterreichen.
- Windows: DLL-Suchreihenfolge beginnt im Anwendungsordner. Proxy `steam_api64.dll` oder Loader (`version.dll`, `winmm.dll`) mit IAT-Patch. Ungeprüft, weil keine Windows-Binärdatei untersucht wurde.
- Datenrückweg nach GML: GML reicht `buffer_get_address` selbst an die native Funktion `rn_perlin_2d_fill_buff` (belegt in perlin_noise.gml). Das macht einen festen Puffer mit Rohadresse plausibel. Offen: ob der Rückgabewert von `buffer_get_address` ein nutzbarer Zeiger oder ein anderer Typ ist, und ob ein Steam-Builtin eine Zahl als Zeiger in den C-String-Parameter durchreicht. Das ist der wichtigste Spike.
- Fallbacks zur Adressübergabe: Magic-Cookie-Scan im Prozessspeicher, Zwischenablage, Umgebungsvariablen, tmpfs-Dateien mit bool-Doorbell.
- Labor und Nicht-Steam-Start: `SteamAPI_InitFlat` samt Dummy-Getter im Shim vortäuschen. Nur im Labor, nie auf dem Spiel-PC mit echtem Steam.

Entscheidung zur Anti-Cheat-/Recht-Frage: Einzelspieler-Spiel, kein Anti-Cheat bekannt (nicht geprüft). Der Mod ändert weder Spieldateien noch verteilt er welche. Der Titel zeigt bei verändertem Spiel "(modified)" (belegt in TitleMenu.gml), das ist Anzeige, kein Schutz. Die EULA und Steam-Nutzungsbedingungen wurden nicht gelesen. Vor einer öffentlichen Veröffentlichung klären.

## 4. Netcode-Design

Grundsatz: Der Host-Spielstand ist die gemeinsame Welt (bestehende Entscheidung). Der Host ist autoritativ, Clients wenden optimistisch an und werden korrigiert.

### 4.1 Zustandsmodell
- **NetVars:** benannte Felder mit Typ, Besitzer, Schemaversion. Setzen markiert "dirty" (ein Bit je Feld). Pro Tick werden nur dirty-Felder gesendet.
- **Commands (RPCs):** Client fragt, Host entscheidet und antwortet mit dem Ergebnis (Beispiele: Truhe öffnen, Item abgeben, Tür). Optimistische Anwendung beim Client, Rücknahme bei Ablehnung.
- **Events:** verlässlich, geordnet, längenpräfixiert, mit Typ-ID aus einer Schema-Tabelle. Heutige `mp_emit_event`-Aufrufe bleiben die Schnittstelle (siehe Migration).

### 4.2 Kanäle
| Kanal | Zuverlässigkeit | Inhalt |
|---|---|---|
| 0 Control | verlässlich, geordnet | Handshake, Version, Uhrabgleich, Snapshot-Steuerung |
| 1 Events | verlässlich, geordnet | Commands, Weltänderungen, Dialog und Szenen |
| 2 State | unzuverlässig, sequenziert | Avatare, NPC-Positionen, Basis-Delta |
| 3 Bulk | verlässlich, fragmentiert | Snapshot-Streaming, Rejoin |

### 4.3 Kodierung und Kompression
- Binär: Varint-Ganzzahlen, Fixkomma für Positionen (Kachelraster mit Subkachel), Bitmasken für Dirty-Felder, Strings als Tabellen-ID nach einmaliger Vereinbarung.
- Delta gegen bestätigte Basis (Ack-Sequenz); fehlt die Basis, wird voll gesendet.
- Bulk-Kanal: zstd. Klein-Pakete unkomprimiert.
- Ziel (Schätzung): Avatar-Zustand unter 40 Byte je Tick und Spieler; heute 20 KB je Tick.

### 4.4 Interest Management
- Zustand wird je **Ort** (Karte, Innenraum) in Versionsblöcke gegliedert. Ein Client abonniert seinen Ort plus Globales (Zeit, Wetter, Geld, Beziehungen). Fremde Orte laufen nur als Zähler/Hash, kein Inhalt.
- Wechsel des Orts löst einen Teil-Snapshot des neuen Orts aus.

### 4.5 Glättung
- Avatare und NPCs: Interpolation mit adaptivem Puffer (Start 100 ms), Extrapolation bis 200 ms, danach einfrieren. Teleports (Ortswechsel, Schlaf) als Event ohne Interpolation.
- Eigene Eingaben werden sofort angewandt, nur der Host kann den eigenen Avatar zurücksetzen.

### 4.6 Uhr
- NTP-artiger Abgleich auf Kanal 0 (vier Zeitstempel, Median über die letzten Messungen, Glättung). Spielzeit ist Host-Zeit; Clients laufen mit Offset.

### 4.7 Beitritt, Wiedereintritt
- Beitritt: Handshake (PAKE wie bisher) -> Versionsprüfung -> Manifest (Teile mit Hash) -> Teile per Bulk-Kanal -> Abschluss mit Prüfsumme -> Live-Zustand ab Basis-Sequenz.
- Abbruch: Wiederaufnahme ab letztem bestätigten Teil, Manifest bleibt gültig, solange der Host-Zustandsstempel nicht um mehr als N Ticks abweicht (sonst neu).

### 4.8 Transporte
- Steam: `ISteamNetworkingSockets` (P2P/SDR) über Flat-API. Bleibt zunächst im Relay (heutige Bindung), erst P6 im Prozess.
- LAN: LiteNetLib/UDP wie heute, später `ConnectByIPAddress`.
- Hinweis: Im Prozess darf der Shim die ManualDispatch-Callbacks des Spiels nicht abräumen; eigene Sockets brauchen eigene Callback-Verwaltung.

### 4.9 Versionierung
- `proto_major` (hart inkompatibel), `proto_minor` (rückwärtskompatibel), Schema-Hash, Mod-Version, Spiel-Build. Abweichung im Build: Warnung, im Major: Ablehnung mit klarer Meldung.
- Neue Felder nur am Ende einer Struktur, unbekannte Felder werden übersprungen (Längenpräfix).

## 5. Migration (Strangler)

Keine Umschreibung auf einmal. Jede Phase hält den Mod spielbar.

1. **Hülle:** `mp_emit_event` bleibt. Intern verpackt ein generischer Binär-Umschlag die heutigen JSON-Events unverändert. Relay entpackt und reicht sie wie bisher durch.
2. **NetDevice-Abstraktion** in GML und Relay: `FileDevice` (heute, JSON und Binär) und `ShmDevice` (später). Ein Schalter in `manifest.json`/Konfiguration wählt.
3. **Heiße Event-Arten einzeln binär:** zuerst Avatar-Zustand (größter Anteil), dann NPC-Positionen, dann Inventar und Welt-Deltas. Je Art ein Test gegen das alte JSON (gleiche Bedeutung).
4. **Dirty-Tracking für Welt-Zustand** statt Vollschnitt je Tick (Ort-Blöcke).
5. **Uhr und Interpolation** hinter dem vorhandenen Tick einschalten.
6. **Kanalwechsel** von Datei auf Shared Memory (Route A-dünn), wenn P0 bestanden ist.
7. **JSON-Pfad entfernen**, wenn kein Event mehr darüber läuft. Heutige Mod-Versionen bleiben protokollkompatibel über `proto_major`-Prüfung (alte Versionen werden abgelehnt, nicht stumm falsch bedient).

## 6. Phasen

| Phase | Inhalt | Ergebnis (Abnahme) | Aufwand (Schätzung) |
|---|---|---|---|
| **P0** Spike (parallel zu P1 bis P2) | Linux-Preload-Shim im Labor: Aufruf eines Steam-Builtins erreicht den Shim; Adressübergabe über `buffer_get_address` getestet; Doorbell-Latenz gemessen | Entscheidung A oder nur D, siehe Abschnitt 8 | 3 bis 5 Tage |
| **P1** Protokoll und Kodierung | Wire-Format, Schema-Tabelle, Varint/Bitmasken, Umschlag um JSON-Events, Versionsfelder | Relay und Mod sprechen Umschlag; alle Tests grün; Verhalten unverändert | 1 bis 2 Wochen |
| **P2** Avatare und NPCs binär | Kanal 2, Delta, Interpolation, Uhr | Nutzlast je Tick unter 1 KB; sichtbar glatt; Latenz im LAN unter 50 ms gemessen | 2 Wochen |
| **P3** Welt-Zustand mit Dirty-Tracking und Orten | NetVars, Ort-Blöcke, Interest Management, Commands | Zwei Spieler an verschiedenen Orten: nur Globales fließt; Nutzlast unter 5 KB je Sekunde im Leerlauf | 3 Wochen |
| **P4** Shared-Memory-Kanal (A-dünn) | Shim-Lieferung, Ring-Puffer, Doorbell, Fallbacks, Linux zuerst | Frame-Kosten unter 0,5 ms gemessen; Rückfall auf FileDevice automatisch bei Fehler | 2 bis 3 Wochen, nur wenn P0 besteht |
| **P5** Snapshot-Streaming und Rejoin | Manifest, zstd, Wiederaufnahme, Rejoin nach Abbruch | Beitritt auch bei Abbruch in der Mitte; Prüfsumme stimmt | 2 Wochen |
| **P6** Transport im Prozess (optional) | `ISteamNetworkingSockets` im Shim, Relay entfällt | Kein Zusatzprozess mehr; nur wenn P4 stabil und Nutzen messbar | 4 bis 6 Wochen |
| **P7** Windows | Proxy-DLL oder Loader, Installer-Skripte (`tools/windows`) | Gleiche Abnahme wie P4 auf Windows | 2 bis 3 Wochen, braucht Windows-Test |

Reihenfolge: P1 -> P2 -> P3 laufen ohne Hook, P0 und P4 parallel dazu. Sinnvolle Stopppunkte: nach P3 ist der Netcode "wie eingebaut" für das Spielgefühl, auch ohne Route A.

## 7. Risiken

| Risiko | Folge | Gegenmaßnahme |
|---|---|---|
| `buffer_get_address` liefert keinen nutzbaren Zeiger oder ist nicht an Steam-Builtins durchreichbar | Route A ohne Datenkanal | Fallbacks: Magic-Cookie-Scan, Dateien auf tmpfs mit Doorbell; im Zweifel nur D |
| Steam "Dateien überprüfen" oder ein Spiel-Update ersetzt die Shim-Datei (Windows) | Mod fällt aus | Installer prüft beim Start und meldet; Linux nutzt Startoption statt Dateiersatz |
| Spiel-Update ändert Steam-Bindung (Flat-API bleibt stabil, aber Builtin-Verhalten kann sich ändern) | Doorbell fällt aus | Selbsttest beim Start, automatischer Rückfall auf FileDevice |
| Steam-Dienstleistungsvertrag oder EULA verbietet Injektion | Rechtsrisiko bei Veröffentlichung | Vor Veröffentlichung lesen; bis dahin nur privat/Labor |
| Dateikanal bleibt zu langsam (D) | Ziel 0,5 ms verfehlt | Messen in P2; wenn nötig P4 vorziehen |
| Falscher Spielstart mit Steam-Spoof auf dem Spiel-PC | Konto-/Spielzeit-Effekte | Spoof nur im Labor, nie `SteamAPI_Init` auf dem echten PC, Schalter per Umgebungsvariable und im Shim verriegelt |
| Mod-Version und Relay driften auseinander | Stille Fehlbedeutung | `proto_major`, Schema-Hash, harter Abbruch mit Meldung |
| Schadcode im Snapshot (zstd, Längenfelder) | Absturz oder Schlimmeres | Grenzen je Feld und je Paket, Prüfsummen, fail-closed beim Entpacken |
| Fremde Callback-Dispatch im Prozess (P6) | Spiel verliert Steam-Ereignisse | Nur Callbacks mit eigener ID abholen, Spiel-Dispatch unverändert |

## 8. Was zuerst bewiesen sein muss (Spike P0)

Bis alle Punkte erfüllt sind, ist Route A nicht belegt. Alle im Labor, nicht auf dem Spiel-PC mit echtem Steam.

1. Ein `steam_*`-Builtin aus GML löst im Preload-Shim einen Aufruf aus (Linux). Messung: Rufzeit je Aufruf.
2. `buffer_get_address` eines festen Puffers kann vom Shim als Speicher gelesen und beschrieben werden (Zeigertyp prüfen, Ausrichtung, Lebensdauer des Puffers).
3. Doorbell-Latenz Spiel -> Shim und Shim -> Spiel gemessen. Ziel: unter 0,5 ms je Frame im Spielthread.
4. Frame-Takt: Welcher Hook (SDL3 `SDL_GL_SwapWindow`/`SDL_PollEvent`) oder GML-Hook liefert einen Takt, ohne Spielthread zu blockieren.
5. Windows: Welche DLLs importiert `FieldsOfMistria.exe`, trägt ein Proxy für `steam_api64.dll`? (Windows-Binary wurde nicht untersucht.)
6. EULA und Steam-Nutzungsbedingungen lesen und die Aussage zu Injektion festhalten.

Abbruchregel: besteht 1 oder 2 nicht, gilt D als Dauerlösung und P4 entfällt. P1 bis P3 und P5 bleiben ohne Änderung gültig.

## 9. Installation und Update

- Linux: Start über Steam-Startoptionen (`LD_PRELOAD=...`) oder Starter-Skript. Spielordner und Binaries bleiben unverändert (zugesichert für dieses Projekt).
- Windows: Proxy-DLL neben die EXE. Steam-Dateiüberprüfung stellt sie zurück, der Installer bietet "Reparieren". Updates der Mod ersetzen nur eigene Dateien.
- Die Mod-Version und der Shim tragen dieselbe Protokollnummer, Abweichung wird beim Start gemeldet.
- Nie in den Spielordner schreiben, wenn es sich vermeiden lässt; Linux ohne Ausnahme.

## 10. Nicht enthalten, bewusst weggelassen

- Kein Anti-Cheat, keine Rechteprüfung gegen böswillige Mitspieler (Freundesgruppe, Host vertraut).
- Keine Voice-Chat- oder Matchmaking-Funktion.
- Kein Rollback-Netcode (Spiel ist kein Echtzeit-Kampfspiel).
- Keine Unterstützung für mehr als vier Spieler in dieser Planung.

## 11. Belege und offene Punkte (kurz)

- Belegt (statisch): DT_NEEDED, RUNPATH, BIND_NOW, glibc 2.39; Steam-Builtins rufen Flat-API ohne Prüfung; `buffer_get_address` wird vom Spiel selbst an eine native Funktion gereicht; GML ohne Sockets und Prozesse; MMAPI nur GML-Hooks; Relay mit 27 Flat-API-Funktionen.
- Nicht belegt: Verhalten im laufenden Spiel; Windows-Imports; Zeigertyp von `buffer_get_address`; EULA; echte Leistungszahlen von Datei- und Shared-Memory-Kanal.
- Nicht gelaufen: Spiel, Labor, Ports 7777/7778, Dienst `mistria-relay`; keine Steam-Init, kein Eingriff in den Spielordner, keine Commits.
