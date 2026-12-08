# Plan v6: Netzteil in C im Spielprozess (Route A), keine Relay-Exe mehr

Stand 06.12.2026. Nichts davon ist gebaut oder im Spiel geprüft. Grundlage: Entwurf `v6-inprocess-c-shim.md` (Route A), dazu übernommene Ideen aus `v6-inprocess-nativeaot.md` (Route B) und `v6-inprocess-rust.md` (Route C) und die Gegenprüfung des Vorgängerplans (Anhang B). Marken: **(Beleg)** mit Quelle, **(Annahme)** ungeprüft, **(Schätzung)** Zahl ohne Messung. Relay-Pfade sind relativ zu `relay/MistriaTogether.Relay/` (Beta-4-Zweig), Shim-Pfade relativ zu `native/`.

**Entscheidung des Spielers:** Das Netzteil läuft im Spielprozess, damit die Relay-Exe wegfällt, und es wird in C geschrieben, als Ausbau des vorhandenen Shims (Linux `LD_PRELOAD`, Windows Proxy-`steam_api64.dll`). Keine .NET-Laufzeit und kein Rust im Spiel. Die frühere Bewertung, in der NativeAOT vorn lag, steht als Anhang A.

## 0. Ergebnis vorab

1. **Zwei C-Dateien je OS:** ein schlanker **Ladeteil** (der vorhandene Shim bzw. Proxy, erweitert um drei Hooks) und ein **Netzteil** (`libmpnet.so` / `mpnet.dll`), das der Ladeteil nach `SteamAPI_InitFlat` aus einem eigenen Thread nachlädt. Die Trennung stammt aus Route B: Das Netzteil lässt sich per Update tauschen und zurückrollen, ohne den Spielordner anzufassen, und läuft unter Linux nie in den Hilfsprozessen der Steam-Startkette.
2. **Beide Wege bleiben:** UDP (wie heute der Standard, Port 7777 am Linux-Host) **und** der Steam-Weg über die Steam-Networking-Schnittstellen des Spiels. Die Gegenprüfung hielt das Streichen von UDP für einen Fehler, weil der Steam-Weg auf Windows noch ungeprüft ist (`docs/LIES-MICH-WINDOWS.txt`: „Einladung über Steam (Test …)“, Beleg).
3. **Drahtformat bitgleich zum C#-Relay:** LiteNetLib-Teilmenge auf UDP, Steam-Steuerbytes, `RelayPacketKind`, SRP-6a-Handshake, Snapshot-, Crash- und Update-Stücke. Das C#-Relay bleibt im Repo als Testorakel, Interop-Gegenstelle, Herausgeberwerkzeug (`update-pack/keygen`) und Notbetrieb, wird aber nicht mehr ausgeliefert.
4. **Kanal zum Mod je OS:** Unter **Linux bleibt der Dateikanal** (`out.json`, `remote.json`, `mp_control.json`, `mp_status.json`, Snapshots; 27 bis 108 µs je Takt, Schritt 0: No-go für `mp|io`, `PLAN-V6-NETCODE.md` Abschnitt 9). Unter **Windows ersetzt der Speicherkanal den Dateikanal ganz** (`mp|io` über den `SetAchievement`-Hook, `common/channel.c`, im Prozess ohne Brücke): In der Windows-11-VM mit Defender kostet der Dateikanal im Mittel 10,4 ms je Takt (p99 14,9 ms, Max 32 ms), mit Ordnerausnahme noch 2,0 ms; der größte Posten ist das erste Lesen einer frisch umbenannten Datei (~8 ms, Beleg `board/windows-vm-2026-12-06.md`, Schritt 5). Der Mod ändert sich darum unter Windows auch im Transport (AP22), sonst nur in Texten.
5. **Fremdcode klein und ohne libc-Zwang:** Monocypher (Ed25519 für Updates) und eine BearSSL-Teilmenge (2048-Bit-Bignum für SRP, SHA-256). Kein OpenSSL, keine fremde Laufzeit, kein JSON-Fremdparser. Liste in Abschnitt 4.3.
6. **Aufwand etwa 370 Stunden** (Spanne 315 bis 450, Schätzung), davon 20 h Gates (A0.1/A0.2 erledigt). Etwa 60 % davon lassen sich auf parallele Agenten mit getrennten Dateien verteilen (Abschnitt 8). Der kritische Pfad liegt bei etwa 116 h, weil AP1 nicht mehr auf alle Gates wartet und AP15 geteilt ist.

Der Preis der Entscheidung für C, offen benannt: rund 7 000 Zeilen neues C und 2 000 Zeilen eingebetteter Fremdcode verarbeiten Partnereingaben im Spielprozess. Ein Speicherfehler beendet das Spiel. Abschnitt 3 regelt, wie das klein bleibt. Gewonnen gegenüber B: keine fremde Laufzeit, kein GC, keine Signal-Handler von .NET, kein `libcrypto` im Container, kein Windows-Rechner zum Bauen (clang und lld-link sind vorhanden), eine Codebasis für beide OS.

## 1. Architektur im Prozess

### 1.1 Bausteine

| Teil | Datei(en) | läuft wo | Herkunft |
|---|---|---|---|
| Ladeteil Linux | `shim-spike/shim.c` → `libmpshim.so` | per `LD_PRELOAD`, im SLR-4-Container über `--ld-preloads` (Beleg P0.1b) | vorhanden, +~150 Zeilen |
| Ladeteil Windows | `shim-windows/steam_api64_proxy.c` → `steam_api64.dll`, Original als `steam_api64_orig.dll` | Spielordner | vorhanden, +~200 Zeilen |
| Netzteil | `net/*.c` → `libmpnet.so` / `mpnet-<version>.dll` | Linux `<datenordner>/momi/`, Windows `%LOCALAPPDATA%\MistriaMultiplayer\net\` („Dateien überprüfen“ berührt das nicht) | neu, ~7 000 Zeilen C (Schätzung) |
| Fremdcode | `third_party/monocypher/`, `third_party/bearssl/` | in das Netzteil gelinkt | Abschnitt 4.3 |
| Herausgeber und Orakel | C#-Relay `mt-relay` | nur beim Host: Packen, Signieren, Tests, Notbetrieb | vorhanden |

Ladeteil und Netzteil reden über eine feste C-Struktur `mp_host` (in `net/mpnet.h`): `abi` (Zahl), Rückgabe von `InitFlat`, Handle der echten Steam-Bibliothek, `cb_take` (Callback-Ring leeren), `steam_enter`/`steam_leave` (Steam-Sperre), `log`, Datenordner. Das Netzteil exportiert genau `mpnet_start(const mp_host*)` und `mpnet_stop(unsigned timeout_ms)`. Passt `abi` nicht, startet das Netzteil nicht und meldet `abi_mismatch`.

### 1.2 Threads und Regeln

```
Steam-Thread des Spiels (eigener Thread, parallel zum Lade-Thread, Beleg A0.1)
  SteamAPI_InitFlat  ──Hook──► Ladethread ──►  lädt Netzteil, mpnet_start, Ladethread endet
Hauptthread (Pumpe, erst 7-8 s später, ohne Steam nie; Beleg A0.1/A0.2)   Netz-Thread "mp-net" (einer)
  ManualDispatch_GetNextCallback               Schleife, höchstens 10 ms Schlaf (Schätzung):
     └─Hook: 1251/1252/337 kopieren ─► Ring      - Ring leeren, Steam senden/empfangen (unter steam_mu)
  SteamAPI_Shutdown ──Hook──► Stopp, Sperre     - UDP: poll/recvfrom, Ack, Resend, Ping
                              (kein Update-     - Linux: mtime-Poll out.json/mp_control.json,
                               Einbau mehr)       remote.json/mp_status.json atomar schreiben
  SetAchievement("mp|io|…") ──Hook──► channel   - Windows: Speicherkanal channel.c statt Dateien
                                                - Handshake, Snapshot, Crash, Update in Stücken,
                                                  Update-Einbau im laufenden Spiel (Abschnitt 5)
```

- **Kein Code beim Beenden außer dem `Shutdown`-Hook (Beleg A0.2):** Ladeteil und Netzteil haben keinen Destruktor, kein `atexit`, kein `dlclose` und kein `join` beim Beenden; unter Linux läuft der Destruktor, während fremde Threads noch leben. Ein atomarer Zustand `loading → up → stopping` sorgt dafür, dass ein `Shutdown` während des Ladens (Beenden im Ladebildschirm) `mpnet_start` nicht mehr anlaufen lässt. Ohne Steam gibt es kein `Shutdown`: kein `Bye`, kein `stopped`; die UDP-Sitzung endet beim Partner über die Zeitüberschreitung, und der Mod liest `mp_status.json` nur zusammen mit pid und Zeitstempel aus `shim_state`, wie heute.
- **Spielthread nur O(1)-Hooks ohne I/O:** `InitFlat` (Thread anlegen), `GetNextCallback` (echter Aufruf zuerst, dann höchstens 312 Byte in einen festen Ring mit 16 Plätzen kopieren (Callback 337 hat 264 Byte, Callback 1252 ist länger und wird bis zum Ende seines Endtexts bei Byte 312 gebraucht; Beleg `Steam/SteamFlat.cs:29-32`); voll heißt verwerfen und zählen, nie warten), `Shutdown` (Abschnitt 1.3). Der Ring hat einen eigenen Mutex, den der Netz-Thread nur für ein `memcpy` hält. `channel.c` passt nicht, weil `mp_chan_put_in` NUL-Bytes ablehnt (`channel.h:72`, Beleg).
- **Genau ein Netz-Thread** macht Netz, Dateien, Krypto und Steam. Kein Threadpool, keine Rückrufe auf fremden Threads, keine Signal-Handler, kein `fork`. Unter Windows startet er Prozesse nur im Update-Einbau (MOMI, Abschnitt 5).
- **Steam im Prozess:** Das Netzteil ruft kein `InitFlat`, kein `ManualDispatch_Init`, kein `RunFrame`, kein `GetNextCallback` und kein `Shutdown`, und nichts, was ein `SteamAPICall_t` liefert. Letzteres ist Pflicht, weil das Spiel Call-Results selbst verarbeitet (`ManualDispatch_GetAPICallResult` in `expected-imports.txt`, Beleg). Funktionszeiger kommen per `dlsym`/`GetProcAddress` aus der echten Bibliothek, Liste wie `SteamFlat.cs:75-107`. Nachrichten holt das Netzteil mit `ReceiveMessagesOnChannel` selbst.
- **Steam aus zwei Threads (Annahme, Gate A0.4):** Das Spiel nutzt UserStats, Utils, Apps, Screenshots und ManualDispatch, das Netzteil Messages, NetworkingUtils, Friends und User. Alle Steam-Aufrufe des Netzteils laufen unter `steam_mu`. **Ausweichplan aus Route C, falls A0.4 rot ist (+12 h):** Steam-Senden und -Empfangen laufen im `GetNextCallback`-Hook auf dem Spielthread mit Budget 0,5 ms je Bild; der Netz-Thread legt nur Bytes in zwei begrenzte Ringe.
- **Feste Speicherbudgets:** Alle großen Puffer legt `mpnet_start` einmal an (zwei Empfangspuffer à 1 MiB + 64 KiB für UDP-Fragmente, Ausgangsschlangen, Snapshot- und Update-Stücke; zusammen etwa 6 MiB, Schätzung). Im Netzpfad gibt es danach kein `malloc`. Ist ein Puffer voll, wird verworfen und gezählt. Snapshots und Bündel fließen in Stücken auf die Platte.

### 1.3 Start, Stopp, Steam-Sperre

- **Start:** Der `InitFlat`-Hook ruft das Original, schreibt `shim_state` wie heute (`shim.c:132`, `steam_api64_proxy.c:149`) und legt den Ladethread an. Das geschieht nur im Spielprozess (`is_game`, `shim.c:43`), nie im Konstruktor oder in `DllMain`, und nicht bei gesperrtem Marker (Abschnitt 1.4). Bei `init != 0` (Steam läuft nicht) startet das Netzteil trotzdem: UDP geht wie heute ohne Steam, der Steam-Weg meldet `steam_off`. Windows lädt mit `LoadLibraryExW(<absoluter Pfad>, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32)`.
- **Stopp:** Der `SteamAPI_Shutdown`-Hook setzt `stop` und wartet höchstens 500 ms auf den Netz-Thread (der sendet `Bye`, löscht die Rich Presence, schreibt `mp_status.json` = `stopped`). Danach nimmt er `steam_mu` **mit Zeitlimit 200 ms**, setzt `steam_dead = 1` (auch ohne Sperre, wenn das Limit abläuft) und ruft erst dann das echte `Shutdown`. `steam_enter` liefert nach `steam_dead` immer 0, das Netzteil ruft Steam dann nie mehr. Das Zeitlimit deckt den Windows-Fall aus der Gegenprüfung ab: `ExitProcess` beendet erst alle anderen Threads und lässt dann Detach-Routinen laufen. Stirbt der Netz-Thread so, während er `steam_mu` hält, darf der Hook nicht ewig warten. Umsetzung: Linux `pthread_mutex_timedlock`, Windows `TryEnterCriticalSection` in einer Schleife mit `Sleep(1)`.
- **Kein Update-Einbau im `Shutdown`-Hook.** Der Einbau läuft im laufenden Spiel (Abschnitt 5). Der Hook wartet nur auf einen MOMI-Lauf, der gerade noch läuft, höchstens 2 s (Schätzung), und lässt ihn sonst weiterlaufen; das Journal hält den Stand.
- **Prozessende ohne `Shutdown`** (Absturz, Task-Manager): Der Thread stirbt mit dem Prozess. `remote.json` bleibt liegen wie heute nach einem Relay-Absturz, der Mod verwirft sie über `t` und Sitzungsschlüssel. Beim nächsten Start räumt das Netzteil Restdateien auf (`RelayFileStore.CleanupTemporaryFiles`).
- **Altes Relay läuft noch:** Unter Windows nimmt das Netzteil denselben benannten Mutex wie das Relay (`Global\mt-relay-<sha16>`, `Configuration/InstanceLock.cs`). Hält ihn ein Relay, bleibt das Netzteil netzseitig still und meldet `old_relay_running`. Unter Linux schaltet der Installer den systemd-Dienst ab.

### 1.4 Wenn etwas abstürzt oder nicht startet

| Fall | Folge | Gegenmittel |
|---|---|---|
| Fehler, den der C-Code erkennt (Grenze, kaputtes Paket, Datei gesperrt) | Paket verwerfen, Sitzung beenden oder neu versuchen; Spiel läuft | jede Funktion gibt Fehlercodes zurück, kein `abort`, kein `assert` im Produkt |
| Speicherfehler im Netzteil (Zugriff, Überlauf) | **Spielende** | kleine Parserfläche und feste Grenzen (Abschnitt 3), Sanitizer und Fuzzing vor jedem echten Lauf, Marker unten |
| Netzteil stirbt beim Laden (neue Version) | Spielende beim ersten Start | Marker `net.running` mit Versionsnummer: Ein unsauberes Ende im ersten Start nach einem Update rollt sofort auf die vorige Version zurück (aus der Gegenprüfung) |
| Wiederholte unsaubere Enden | | `net.running` wird beim Start angelegt und bei sauberem Stopp oder nach 120 s Laufzeit gelöscht (aus Route C). Zwei frühe unsaubere Enden in Folge: Netzteil aus, Spiel läuft solo, `shim_state` zeigt `net=inactive`. Schwelle zwei, damit ein Spielabsturz allein Koop nicht abschaltet. Aufheben: Linux `make shim-reset`, Windows `Setup-Shim-Pruefen.bat` |
| **Spiel startet gar nicht** (Windows) | Proxy von Smart App Control geblockt oder von Defender in Quarantäne; die EXE importiert `steam_api64.dll` statisch | kein Marker greift, weil kein Code läuft. Darum steht in `LIES-MICH-WINDOWS.txt` und auf jeder Fehlerseite als **erster Satz**: „Startet das Spiel nicht mehr: In Steam Rechtsklick auf Fields of Mistria, Eigenschaften, Installierte Dateien, Dateien überprüfen. Danach Koop reparieren doppelklicken.“ Setup prüft vorher (Abschnitt 6) |
| Notbremse für Signale | nicht eingebaut | Ein SIGSEGV-Handler auf `sigaltstack` mit `siglongjmp` (Route A, Punkt 5) bliebe nach dem Fehler in einem unsicheren Speicherzustand und würde mit Rust-Laufzeit und Sentry des Spiels um die Handler konkurrieren. Nur nach Laborbefund |

Einen automatischen Rückfall auf eine Relay-Exe gibt es nicht. Ist das Netzteil aus, läuft das Spiel solo und der Mod nennt den Grund.

## 2. Relay-Funktionen: übernehmen, ersetzen, streichen

Zahlen in Klammern sind C#-Zeilen (Beleg `wc -l`), C-Größen sind geschätzt.

| Funktion | Entscheidung | Wie in C |
|---|---|---|
| **UDP** `Networking/RelayListener.cs` (325), `LiteNetClient.cs` (98), LiteNetLib 2.0.0 | **übernehmen, drahtgleich** | LiteNetLib-Teilmenge (~1 000 Zeilen): Verbindungsanfrage mit Versionszeichenkette `momi-mp-udp/2` (`RelayMessages.cs`, `UdpVersion`), Annahme oder Ablehnung mit einem Grundbyte (`RejectReason`), Kanal 0 `ReliableOrdered` mit Ack und Wiederholung, Fragmentierung bis 1 MiB + 1, Ping/Pong, Zeitüberschreitung, Trennung; empfangen wird jede Paketart, die LiteNetLib 2.0 mit den Relay-Einstellungen sendet (einschließlich zusammengefasster Pakete), gesendet nur die nötigen. Der Code wird **nie** gesendet: SRP läuft wie heute als Erstes in der Sitzung (IDs 0, `RelayListener.cs:90, 144`). Host höchstens 8 offene Beweise, 2 je Adresse, 10 s (`RelayListener.cs:27-28`). Joiner bindet Port 0. Abnahme nur gegen das C#-Relay als Gegenstelle |
| **Handshake und Code-Sperre** `Steam/SteamHandshake.cs` (128), `HandshakeGuard.cs` (145), `WrongCodeTally.cs` (40), `PeerGuards.cs` (97) | **übernehmen, bitgleich** | Abschnitt 4. `HandshakeGuard` mit allen Konstanten (`HandshakeGuard.cs:35-37`) als feste Tabelle mit 4 096 Plätzen statt Dictionary |
| **Steam-Weg** `SteamworksApi.cs` (319), `SteamFlat.cs` (147), `SteamPeer.cs` (100), `SteamHostListener.cs` (210), `SteamClientTransport.cs` (277), `SteamDoor.cs` (89), `SteamPartnerPin.cs` (30), `SteamOutput.cs` (42) | **übernehmen, vereinfacht** | Steam gehört dem Spiel (AppID 2142790, `SteamWire.cs:14`). Callbacks 1251, 1252, 337 aus dem Ring. Freundesfilter vor `AcceptSessionWithUser` wie `SteamworksApi.cs:255-262`. Sendeflags `Reliable | AutoRestartBrokenSession` (`SteamworksApi.cs:12-14`). Ausgangsschlange je Partner mit Vorrang Zustand > Steuerung > Snapshot > Update; `LimitExceeded` heißt „nächste Runde“, nie Schlaf (heute wartet `SteamPeer.Send` bis 10 s). Senderate 1 MiB/s mit `ScopeGlobal` wirkt jetzt aufs ganze Spiel (beim Nachpatch beobachten). ICE aus (`P2P_Transport_ICE_Enable = 0`), falls Gate A0.6 eine Firewall-Abfrage zeigt; dann sieht der Partner keine IP |
| **Steam-Einladung** `SteamInvite.cs` (189), `SteamInviteHost.cs` (184), `SteamInviteListener.cs` (144) | **übernehmen** | Rich Presence `connect`, `InviteUserToGame` mit Token (10 min, einmalig), strenges Parsen wie `SteamInvite.TryParse`. Callback 337 aus dem Ring; bei geschlossenem Spiel einmal `GetLaunchCommandLine` beim Start |
| **Laufzeit, Lebenszeichen** `SteamRuntime.cs` (116), `SteamSetup.cs` (33), `SteamLibrary.cs` (105), `SteamProbe.cs` (244), `SteamExports.cs` (40) | **streichen** | Im Prozess lebt das Spiel, Steam gehört ihm. `steam-probe`/`steam-exports` bleiben C#-Laborwerkzeuge |
| **Weltkopie** `Snapshots/SnapshotReceiver.cs` (193), Host-Teil in `RelayHost.cs` | **übernehmen** | gleiche Dateien und `snap_*`-Nachrichten, Stücke 900 B (`RelayLimits.cs:22`), Empfang in `*.part`, Umbenennen erst bei `snap_done`, 64 MiB je Datei, höchstens alle 5 s |
| **Präsenz, Status** `Status/StatusReporter.cs` (64) | **übernehmen** | `mp_status.json` gleiches Schema, dazu `host: "inproc"`, `version`, `reason` (`old_relay_running`, `abi_mismatch`, `steam_off`, `net_stopped`, `crash_marker`) |
| **Absturzberichte** `Crash/` (354) | **übernehmen** | mtime-Poll von `error_log.json` alle 2 s, `crash_pending.txt` wie heute, ein Bericht je Minute, Teile höchstens 256 KiB. **Verhaltensänderung:** Ein Spielabsturz beendet jetzt auch das Netzteil. Der Partner sieht nur einen Verbindungsabbruch, der Bericht kommt in der nächsten gemeinsamen Sitzung. Mod-Text bei Verbindungsabbruch anpassen |
| **Modi** `Modes/AutoRelay.cs` (148), `RelayHost.cs` (439), `RelayClient.cs` (216), `Program.cs` (343) | **nur `auto`** | Steuerung über `mp_control.json` mit der Regel aus `AutoRelay.cs:49-60` („unless something below changed, the partner must not be dropped“). `host`/`join` per Kommandozeile bleiben im C#-Relay. Ordnerwahl wie `RelayDirectories.cs:17-52` (jüngste `mp_control.json` gewinnt), Laborinstanz über Umgebungsvariable statt `--instance` |
| **Host-Umschlag** `RelayHost.BuildRemoteJson` | **ersetzen** | `{"players":[…]}` durch Zusammenfügen der geprüften Zustands-Bytes (höchstens 2 Spieler, `RelayLimits.cs:7`). Nicht bytegleich zu C# (System.Text.Json schreibt Nicht-ASCII als `\uXXXX`), aber inhaltsgleich. Interop-Tests vergleichen geparst, nicht als Bytes |
| **Dateikanal** `FileSystem/RelayFileStore.cs` (120), `OutFileWatcher.cs` (63) | **Linux übernehmen, Windows ersetzen** | Linux: mtime-Poll alle 10 ms statt FileSystemWatcher, Schreiben über `.tmp` und `rename`. Windows: Zustand, `mp_msg` und Steuerung laufen über den Speicherkanal (`common/channel.c`, Slot höchstens 32 700 Byte je Nachricht, `channel.h`); größere Nachrichten teilt der Mod in Stücke (AP22). Snapshots, Crash-Dateien und `mp_status.json` bleiben Dateien, weil sie selten sind (Takt nicht betroffen) |
| **Sendebremse** `Networking/StateSendGate.cs` (genutzt in `ClientSession.cs:34`, `RelayClient.cs:128`) | **übernehmen** (AP15b) | gleicher Zustand wird nicht noch einmal gesendet; auf dem Steam-Weg mindestens 100 ms zwischen zwei Zuständen; Testfälle mit portieren |
| **Partnerwahl Steam** `SteamFriendFinder.cs` | **übernehmen** (AP10) | fest gesetzter Partner gilt allein; sonst Freunde im Spiel, zuletzt verbundener zuerst, ohne die schon versuchten |
| **Spielordner, MOMI, Update-Dienst** `GameLocator`, `MomiRunner`, `UpdateService` | **übernehmen** (AP13, AP17) | Spielordner und MOMI-Erfolgsprüfung (Zahl vor „mod(s) installed“ ≥ 1, kein „skipped“, Fix aus der VM) im Einbau-Pfad von Abschnitt 5 |
| **Logs** `Logging/` (99) | **übernehmen, klein** | `momi_mp/relay.log` (Name bleibt, Anleitungen stimmen), Rotation bei 1 MiB, Fremdtext gefiltert wie `SteamWire.CleanName`. Nie Code, Token oder Sitzungsschlüssel |
| **Update** `Update/` (2 106) | **Laden und Prüfen übernehmen, Einbau neu** | Abschnitt 5 |
| **Einzelinstanz** `InstanceLock.cs` (55) | **ersetzt** | Mutex nur noch gegen ein altes Relay (1.3) |

## 3. Netzeingaben mit festen Grenzen

Regel: Jede Eingabe vom Partner, von Steam und aus Dateien läuft durch einen Parser mit fester Obergrenze, ohne Rekursion und ohne Allokation. Jeder Parser hat ein eigenes libFuzzer-Ziel (clang 23 ist vorhanden und baut `-fsanitize=fuzzer,address`, Beleg 06.12.2026; AFL ist nicht installiert und wird nicht gebraucht).

| Eingabe | Grenze (Beleg) | Parser | Fuzz-Ziel |
|---|---|---|---|
| UDP-Datagramm (LiteNetLib-Kopf, Fragmente, Acks) | MTU-Größe, Fragmente höchstens 1 MiB + 1 (`RelayLimits.cs:19`), feste Fenster | `net/udp_lnl.c` | `fuzz_udp` mit zustandsbehaftetem Treiber (Folgen von Datagrammen) |
| Steam-Nachricht | 512 KiB (`SteamWire.cs:16`) | `net/codec.c` | `fuzz_codec` |
| Steuerbytes und Handshake (Hello, Challenge, Auth, Accept, Reject) | feste Längen (`SteamHandshake.cs:35-38`), höchstens 512 Byte (`RelayListener.cs:27`) | `net/handshake.c` | `fuzz_handshake` |
| Relay-Paket (`RelayPacketKind`: JSON, Snapshot-, Crash-, Update-Stück) | wie `RelayPacketCodec.TryDecode` | `net/codec.c` | `fuzz_codec` |
| JSON vom Partner (Zustand, `mp_msg`, `upd_*`, `snap_*`) und aus Dateien (`out.json`, `mp_control.json`) | 1 MiB, Tiefe 64, keine Tokenliste | `net/json.c`: ein Durchgang prüft Wohlgeformtheit, UTF-8, keine einsamen Ersatzzeichen (C# verwirft sie, `RelayMessages.cs` `PlayerState.Parse`) und liefert die Bereiche der Felder oberster Ebene (`player_id`, `mp_msg`, `players`, Felder von `mp_control.json`). Zustände werden nie aufgebaut, nur geprüft und als Bytes durchgereicht | `fuzz_json` plus Differenztest gegen Pythons `json` (vorhanden) |
| Update-Bündel (`MMPUPD01`, Manifest, Signatur, Dateien) | 200 MiB (`RelayLimits.cs:46`), Namensregeln (`UpdateBundle.cs:228`) | `net/bundle.c` | `fuzz_bundle` |
| Rich-Presence-Text, Startzeile, Persona-Namen | 256 Zeichen, Namen 32 (`SteamWire.cs`) | `net/invite.c` | `fuzz_invite` |
| Zahlen vom Partner (`snap_*`: `Bytes`, `Chunks`, Stücknummern; `upd_*`: Größen, Offsets; `seq`) | nur ganze Zahlen als int64 mit Überlaufprüfung; Brüche, Exponenten, Werte außerhalb des Bereichs abgelehnt (wie C#); jede Multiplikation Stücke × 900 geprüft | `net/json.c` | `fuzz_json`, Differenztest mit Grenzzahlen |
| Dateinamen vom Partner | Snapshot nur aus der Liste erlaubter Namen (`SnapshotReceiver.cs:32`, `TryGetFileId`); Crash-Namen entstehen lokal (`CrashReportStore.cs:7`); Bündel ohne `../` und mit Namensregeln | `net/snapshot.c`, `net/bundle.c` | `fuzz_codec` erzeugt auch Namen |

**Vor dem Codebeweis (Pre-Auth):** LiteNetLib setzt Fragmente zusammen, bevor das Relay die 512-Byte-Grenze prüft (`RelayListener.cs:27`); in C dürfen unbewiesene Verbindungen keine großen Puffer belegen. Darum gilt in `udp_lnl.c` vor bestandenem SRP: keine Fragmente, keine zusammengefassten Pakete über 512 Byte, nur Kanal 0; unverbundene Nachrichten, NAT-Punch und MTU-Suche werden verworfen. Die Peer-Tabelle ist fest (8 unbewiesen + 1 Sitzung). Die 1-MiB-Puffer gehören nur der bewiesenen Sitzung. `fuzz_udp` hat dafür einen eigenen Fall.

Dazu: ASan/UBSan für alle Unit-Tests, TSan für Ring, Steam-Sperre und Stopp, ein ganzer Sitzungslauf zweier Harness-Prozesse mit ASan/UBSan. Jedes Fuzz-Ziel läuft vor dem ersten Laborlauf mindestens 1 h ohne Befund, im Dauerbetrieb nachts weiter.

## 4. Krypto und Handshake

### 4.1 Was SRP-6a und HandshakeGuard in C brauchen

Bitgleich zu BouncyCastle 2.6.2 (`SteamHandshake.cs`), damit C gegen C# verbindet:

- Gruppe RFC 5054, 2048 Bit, g = 2, Hash SHA-256 (`Srp6StandardGroups.rfc5054_2048`).
- Identität `momi-mp steam <joiner>><host>` (auf UDP beide 0), Passwort = UTF-8 von `RelayProtocol.KeyFor(code)` (`momi-mp/` + Code), bei Einladung `KeyFor(token)` (`SteamHostListener.cs:78`).
- Formeln wie BouncyCastle: `k = H(N | PAD(g))`, `x = H(s | H(I ":" P))`, `u = H(PAD(A) | PAD(B))`, Host `B = k·v + g^b mod N`, `S = (A·v^u)^b mod N`; Joiner `S = (B − k·g^x)^(a + u·x) mod N`. Prüfung `A mod N ≠ 0` bzw. `B mod N ≠ 0`. Werte als 256 Byte big-endian (`Fixed`).
- Danach HMAC-SHA256: Schlüssel = HMAC(S, „momi-mp steam key“ | Transkript), M1 = HMAC(Schlüssel, „joiner“ | Transkript), M2 = HMAC(Schlüssel, „host“ | Transkript | M1); Transkript = beide IDs (u64 big-endian), Nonce, Salz, A, B (`SteamHandshake.cs:48-66`). Vergleich in konstanter Zeit.
- Zufall: Linux `getrandom` (glibc 2.25, unter der Grenze 2.34), Windows `BCryptGenRandom` (die EXE importiert `bcrypt.dll` selbst, Beleg Route-A-Entwurf).
- Rechenbedarf: Modexp mit 2048-Bit-Modul und Exponenten bis etwa 2 100 Bit, Montgomery-Multiplikation, ganzzahlige Multiplikation und Addition für `a + u·x`, Reduktion mod N, Kodierung. Host-Kosten zwei Modexp je Hello (heute etwa 10 ms, Kommentar in `SteamHandshake.cs`); im Netz-Thread unkritisch.
- Geheimnisse kurz halten: Code, `x`, `a`/`b`, `S` und Schlüssel nach Gebrauch mit `crypto_wipe` löschen. Grund: Ein Spielabsturz schickt über Sentry Speicher des Spielprozesses an den Hersteller (Gegenprüfung 10.3). Restrisiko bleibt der Sitzungsschlüssel während der Sitzung.
- `HandshakeGuard`, `WrongCodeTally`, `PeerGuards` brauchen nur Zeit (monoton), Zähler und eine feste Tabelle; keine Krypto.
- **Code-Sperre gleich sicher wie C#, nur mit diesen drei Regeln:** (a) Die Tabelle mit 4 096 Plätzen räumt genau wie C# ab: zuerst Absender ohne Fehlversuch und ohne Sperre, die seit 5 s ruhig sind, sonst die nach 1 h; ist nichts frei, gilt **Drop**, nie Überschreiben; dazu die Host-Sperren im schnellen und im langsamen Fenster. (b) Ein Drop sendet nichts. Eine Ablehnung ohne Grundbyte zählt beim Joiner als `wrong_code` (`RelayListener.cs:279-281`); der C-Code bildet `RejectForce` mit leerem Inhalt nach, sonst sperrt eine Flut den Joiner dauerhaft aus. (c) Liefert `getrandom`/`BCryptGenRandom` nicht (Fehler oder kurze Lesung), wird die Sitzung abgebrochen; es gibt keinen Ersatz-Zufall.

### 4.2 Reicht ein PAKE mit weniger Fremdcode?

Geprüft: CPace über X25519 mit Monocypher (`crypto_elligator_map` + `crypto_x25519` + BLAKE2b, alles in der einen Monocypher-Datei).

- **Sicherheit: gleichwertig.** CPace ist ein symmetrisches PAKE: Wer mitschneidet oder als falscher Partner einen Durchlauf provoziert, kann den Code nicht offline raten; jeder Rateversuch kostet einen Online-Durchlauf, den `HandshakeGuard` drosselt. Das ist genau die Eigenschaft, die SRP-6a hier liefert. Die zusätzliche Eigenschaft von SRP (Server speichert nur einen Verifier) nutzt das Relay nicht, denn der Host leitet den Verifier bei jedem Hello aus dem Klartext-Code ab (`SteamHandshake.Host`).
- **Ersparnis: klein.** Wegfallen würde nur der Bignum-Teil (~800 Zeilen BearSSL). SHA-256 bleibt ohnehin nötig (Dateihashes im Update-Bündel, `UpdateBundle.cs`), Monocypher ohnehin (Ed25519).
- **Kosten: groß.** Das Drahtformat bricht. Das C#-Relay müsste CPace auch können; BouncyCastle hat X25519, aber keine Elligator-Abbildung, also eine eigene C#-Portierung, und das Orakel wäre nicht mehr unabhängig. Mischbetrieb altes Relay gegen Netzteil (Host zuerst umstellen, Windows bleibt beim Relay) ginge nicht mehr. CPace ist außerdem noch ein IRTF-Entwurf, SRP-6a ist RFC 5054.

**Entscheidung:** SRP-6a bitgleich mit einer kleinen, konstantzeitigen Bignum-Teilmenge aus BearSSL. CPace bleibt eine Option für eine Version, in der das C#-Relay nicht mehr Gegenstelle sein muss (dann Handshake-Version erhöhen, eigener Plan).

### 4.3 Fremdcode-Liste

Freigegeben vom Spieler und am 06.12.2026 in AP1 geladen. Jedes eingebettete Paket liegt unter `native/third_party/<name>/` mit Lizenz und einer `README.md` (Quelle, Version, Prüfsumme). Zeilenzahlen unten sind noch die Schätzung; die echten stehen in den README-Dateien.

| Paket | Quelle | Lizenz | Teil, Zeilen (Schätzung) | Grund |
|---|---|---|---|---|
| Monocypher 4.0.2 | monocypher.org, Tarball (Spiegel: GitHub LoupVaillant/Monocypher, Tag 4.0.2) | CC0-1.0 oder BSD-2-Clause, wählbar | `monocypher.c/.h` ~3 300, `optional/monocypher-ed25519.c/.h` ~650 | Ed25519-Prüfung der Update-Bündel (`crypto_ed25519_check`, Standard-Ed25519 mit SHA-512 wie BouncyCastle), `crypto_verify32` (MAC-Vergleich), `crypto_wipe`. Ohne libc lauffähig, passt zum freistehenden Windows-Bau |
| BearSSL 0.6, Teilmenge | bearssl.org, Tarball `bearssl-0.6.tar.gz` | MIT | `src/int/i31_*` (modpow, montmul, tmont, fmont, ninv31, decode, decmod, encode, muladd, mulacc, reduce, add, sub, bitlen, iszero, rshift) ~900, `src/hash/sha2small.c` ~350, Auszug aus `inner.h` ~200 | 2048-Bit-Modexp für SRP in konstanter Zeit, SHA-256 für SRP, HMAC und Bündeldateien. Freistehend, ohne libc |
| LiteNetLib 2.0.0 Quelltext | GitHub RevenantX/LiteNetLib, Tag v2.0.0 | MIT | **nur Referenz, nicht eingebettet**, ~10 000 Zeilen C# | genaues Drahtformat der UDP-Teilmenge (Kopfbits, Ack-Fenster, Fragmentkopf, Verbindungsanfrage). Die DLL liegt im NuGet-Cache, ein Dekompilierer fehlt; ohne Quelle müsste das Format aus Mitschnitten gegen das C#-Relay erschlossen werden (+15 h) |

Selbst geschrieben statt Fremdcode: HMAC-SHA256 (~40 Zeilen, Testvektoren RFC 4231), JSON-Prüfer (~300 Zeilen, statt jsmn: jsmn braucht eine Tokenliste, die bei Zuständen mit Tausenden Tokens nicht fest begrenzbar ist), LiteNetLib-Teilmenge, Plattformschicht. Nicht gebraucht: Windows-SDK oder mingw-w64 (Deklarationen von Hand wie heute im Proxy, Importbibliotheken per `llvm-dlltool` aus `.def`-Dateien), OpenSSL, libsodium, jsmn.

## 5. Update ohne Exe

1. **Laden und Prüfen im Spiel (Netz-Thread):** Port von `UpdateTransfer`, `UpdateStore`, `OfferSource` und der Bündelprüfung: Fenster 32 Stücke à 900 B, Fortsetzen nach Abbruch, 200 MiB Grenze und 200 MiB Plattenreserve, Ed25519 mit eingebautem öffentlichem Schlüssel (Konstante aus `Update/update-public.key`), SHA-256 je Datei beim Schreiben, Downgrade-Schutz über `seq`. Bereitgestellt wird nach `momi_mp/update/staged-<seq>/` erst nach bestandener Prüfung. Invariante mit eigenem Test: Aus `staged` wird nur Code geladen oder ausgeführt, dessen Signatur vorher geprüft wurde.
2. **Bündelinhalt (C#-Seite ändert sich gleich mit):** erlaubt `mod/<pfad>`, `net/mpnet.dll`, optional `loader/steam_api64.dll`; `relay/*.exe` entfällt (`UpdateBundle.cs:35-36, 218`). Das Manifest bekommt `abi`. Ein Bündel wird nur eingebaut, wenn `abi` zum laufenden Ladeteil passt oder das Bündel selbst einen passenden Ladeteil enthält; sonst `mp_update.json` = `needs_setup` und ein Hinweis im Mod (aus der Gegenprüfung).
3. **Einbau Netzteil (wirksam beim nächsten Start, ohne MOMI):** Das Netzteil liegt versioniert als `mpnet-<version>.dll`. Der Ladeteil liest beim Start `net/current` (eine Zeile) und lädt diese Version; das Update schreibt die neue Datei und danach atomar `current`, die vorige bleibt als Rückroll-Ziel. Eine geladene DLL wird dabei nie überschrieben. Rückroll: Marker aus Abschnitt 1.4.
4. **Einbau Mod und Ladeteil (Windows, im laufenden Spiel):** Sobald das Bündel geprüft in `staged` liegt, baut der Netz-Thread ein, wirksam beim nächsten Start. Grund: MOMI im `Shutdown`-Hook (Hauptthread) würde das Fenster bis zu 180 s blockieren; Windows böte nach etwa 5 s „Schließen“ an, und ein abgebrochener MOMI hinterließe ein halbes `assets.zip`, das niemand mehr rechtzeitig zurückrollen kann, weil der `InitFlat`-Hook erst nach dem Öffnen von `assets.zip` kommt (A0.1 rot). Im laufenden Spiel geht es, weil `assets.zip` 67 bis 176 ms nach dem Start wieder zu ist und nie wieder geöffnet wird (A0.1, Linux; Windows prüft A0.7). Ablauf mit Journal wie `UpdateInstaller` (`update/install.json`, Schritte ohne `exe_swapping`/`restarting`, dazu `momi_running`, `loader_swapping`):
   1. Mod-Ordner `<Spiel>\mods\Multiplayer` gegen den entpackten tauschen (Umbenennen, Sicherung bleibt; alte Sicherungen erst nach gelungenem Tausch löschen, Fix aus der VM).
   2. A0.8 zeigt Schreiben an Ort und Stelle (Linux gemessen 08.12.2026, Pflicht; Folgen in `docs/v6-gates-2026-12-06.md`): vorher `assets.zip` nach `assets.zip.mpbak` kopieren (635 MB, Plattenreserve prüfen).
   3. MOMI als Kindprozess starten, **ohne auf ihn zu warten**: `CreateProcessW` mit `CREATE_NO_WINDOW`, stdin aus `NUL`, Ausgabe in `momi-log.txt`, vorher SHA-256 der MOMI-Exe gegen den festen Wert (`tools/windows/Common.ps1:9`). Der Netz-Thread fragt den Prozess in seiner Schleife ab, Grenze 180 s (Schätzung); Erfolg wie `Test-MomiLog` (Zahl vor „mod(s) installed“ ≥ 1, kein „skipped“). MOMI wird nie im Spiel heruntergeladen (Dropper-Muster); fehlt es, sagt der Mod „Update braucht einmal Setup.bat“.
   4. Nur wenn das Bündel einen Ladeteil enthält: Exporttabelle der neuen `steam_api64.dll` gegen die Importe der installierten `FieldsOfMistria.exe` prüfen (PE-Export-Verzeichnis, ~120 Zeilen C); fehlt etwas, nicht tauschen. Sonst die geladene `steam_api64.dll` per `MoveFileExW` in `steam_api64.dll.mpold` umbenennen und die neue hinlegen. Microsoft beschreibt genau diesen Weg für eine DLL in Benutzung (learn.microsoft.com, „Dynamic-Link Library Updates“, Beleg im Route-A-Entwurf).
   5. Jeder Fehler rollt über das Journal zurück. Drei Fehlversuche je Bündel, danach kein automatischer Einbau mehr. Zeigt das Journal beim nächsten Start `momi_running` (Spiel während MOMI beendet), stellt der Ladeteil `assets.zip.mpbak` zurück. Das ist reine Dateiarbeit ohne Threads und darf darum ausnahmsweise im Konstruktor laufen (1,4 bis 2,9 ms Vorsprung vor dem Öffnen, A0.1); unter Windows ist das in `DllMain` heikel, dort bleibt dann nur der Handweg.
   Der Mod kündigt an: „Update eingebaut, wirkt beim nächsten Start.“
5. **Handweg:** Nach drei Fehlversuchen oder `needs_setup` zeigt der Mod einmal „Update bereit: Update-Einbauen.bat doppelklicken“. Die `.bat` startet sichtbar ein PowerShell-Skript auf `tools/windows/Common.ps1` (`Assert-GameClosed`, `Invoke-Momi`, `Test-MomiLog`), das das bereitgestellte Bündel einbaut. Sichtbar und vom Menschen gestartet, darum kein Schadcode-Muster. Wortlaut mit `design:ux-copy`.
6. **Linux:** keine Selbstinstallation, wie heute (`Program.cs:239`). Der Host baut und setzt über `tools/deploy.sh`; `assets.zip` lässt sich im laufenden Spiel per `rename` tauschen (A0.1).
7. **Verworfen:** `rundll32` mit einem DLL-Export aus `%LOCALAPPDATA%` (Route B; laut Gegenprüfung eine bekannte Missbrauchstechnik), verstecktes `powershell.exe -ExecutionPolicy Bypass` (Route C), eigene Updater-Exe, Einbau im `Shutdown`-Hook (Review R1), Nachholweg im `InitFlat`-Hook (A0.1 rot: `assets.zip` ist vor `InitFlat` schon offen).

Was kurz als Prozess läuft: nur MOMI, einige Sekunden je Update, gestartet aus dem laufenden Spiel.

## 6. Installation, Rückbau, Selbsttest, Windows-Abwehr

### 6.1 Windows (Mitspielerin)

`Setup.bat` → `Setup.ps1` (Mod, MOMI wie heute) → `Setup-Shim.ps1 -Action Install` (vorhanden, 141 Zeilen, nie gelaufen; vorher in der VM mit PowerShell parsen):

1. Spiel geschlossen (`Assert-GameClosed`), SHA-256 der `steam_api64.dll` gegen `known-originals.txt`.
2. **Smart App Control:** `HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy\VerifiedAndReputablePolicyState` (0 aus, 1 Erzwingen, 2 Auswertung; Learn, „App Control for Business“). Bei **1 wird nicht installiert**, mit klarer Meldung (Koop braucht dann eine signierte DLL). Bei **2 kein stilles Installieren**, sondern eine Abfrage mit dem Hinweis, dass Windows später von selbst auf Erzwingen wechseln kann und das Spiel dann nicht startet. Heute fehlt diese Prüfung in `Setup-Shim.ps1` (Beleg `grep`).
3. Original → `steam_api64_orig.dll`, Proxy kopieren, `Unblock-File`, Netzteil nach `%LOCALAPPDATA%\MistriaMultiplayer\net\`.
4. **Defender-Quarantäne:** 10 s nach dem Kopieren prüfen, ob Proxy und Netzteil noch da und lesbar sind. Fehlt eine, das Original zurücklegen und melden. Ohne Adminrechte.
5. Altes Relay abräumen: Autostart-Verknüpfungen (`Remove-OldStartupLinks`), laufendes Relay beenden (`Stop-OwnRelay`), Exe löschen. Der Umstieg von 5.x ist einmal `Setup.bat` von Hand.

**Steam-Dateiprüfung:** „Dateien überprüfen“ und Spiel-Updates legen die Original-`steam_api64.dll` zurück; `steam_api64_orig.dll` und das Netzteil bleiben liegen (Annahme, Community-Quellen). Das Spiel läuft solo. Der Mod erkennt das am fehlenden `shim_state` der laufenden pid und sagt: „Der Koop-Teil fehlt (Steam hat Spieldateien zurückgesetzt). Doppelklicke ‚Koop reparieren‘.“ (`Setup-Shim-Pruefen.bat`, `-Action Check -Repair`, vorhanden).

**Nachpatch nach Spiel-Update:** wie `PLAN-V6-NETCODE.md` Abschnitt 4, dazu neu für Windows: Die Importe der **EXE** werden gegen `expected-imports.txt` geprüft, nicht nur die SHA der DLL (Gegenprüfung 10.1 Nr. 7). Ruft eine neue EXE `InitFlat`, `GetNextCallback` oder `Shutdown` nicht mehr, startet das Netzteil nie oder die Steam-Sperre fehlt. `GetNextCallback` und `Shutdown` stehen schon in der Liste.

**Rückbau:** `Uninstall.ps1` → `Setup-Shim.ps1 -Action Uninstall`: Original zurück, Proxy, `net\`, `.mpold` und Marker weg. Notweg ohne Skript: Dateien überprüfen.

### 6.2 Linux (Host)

Startoption `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<datenordner>/momi/libmpshim.so" %command%` (im Container belegt, P0.1b). `libmpnet.so` liegt daneben und wird nur im Spielprozess per `dlopen` nachgeladen. glibc-Obergrenze 2.34 für beide Dateien, Prüfung mit `objdump -T` im Makefile (vorhanden). Installationsschritt in `tools/`: Dateien kopieren, `systemctl --user disable --now` für den Relay-Dienst, Startoption ausgeben. Rückbau: Startoption leeren.

### 6.3 Selbsttest

- `shim_state` bekommt `net=<up|abi_mismatch|inactive|rollback|load_failed>` und die Netzteil-Version.
- `flat_ok=1` nur, wenn alle Steam-Funktionen des Netzteils gefunden wurden (Muster `SteamFlat.Probe`); sonst UDP allein und `reason=steam_unsupported`.
- Der Mod zeigt, wenn `mp_status.json` 10 s nach dem Start fehlt, einmal je Sitzung den Grund aus `shim_state` (`create_notification`, Wortlaut mit `design:ux-copy`). Neben Texten, die das Relay nennen, ist das die einzige GML-Änderung. Das IP-Feld im Koop-Menü bleibt, weil UDP bleibt.

## 7. Sicherheit gegenüber dem heutigen Relay

| Punkt | heute | Route A |
|---|---|---|
| Code-Sperre | SRP-6a auf beiden Wegen, `HandshakeGuard` | bitgleich in C. **Gleich** |
| Offene Ports | UDP 7777 am Linux-Host | gleich; Windows-Joiner bindet Port 0. **Gleich** |
| Steam-Sitzungen | nur Freunde | gleich, Filter auf den Ring-Callbacks |
| Nach außen | Partner, Steam, MOMI-Download von GitHub mit SHA aus dem signierten Manifest | Partner und Steam; MOMI wird im Spiel nie geladen. **Gleich oder besser** |
| Update-Vertrauen | Ed25519, eingebauter Schlüssel, SHA je Datei, `seq` | gleich in C, dazu `abi`, Invariante „nur geprüfter Code aus `staged`“, Exportprüfung vor Ladeteil-Tausch. **Gleich** |
| Feindliche Eingaben | Fehler beendet das Relay | Fehler kann das Spiel beenden. **Schlechter**, gemildert durch Abschnitt 3 (feste Grenzen, keine Allokation im Netzpfad, Fuzzing, Sanitizer) und den Marker |
| Fremde Laufzeit im Spiel | — | keine (kein GC, keine Signal-Handler, kein `libcrypto`). **Besser als Route B** |
| Speicherabbild an den Hersteller (Sentry des Spiels) | Geheimnisse in eigenem Prozess | Geheimnisse im Spielprozess. **Schlechter**, gemildert durch `crypto_wipe` nach dem Handshake; Sitzungsschlüssel bleibt Restrisiko |
| Codesignatur | Exe unsigniert | Proxy und Netzteil unsigniert; SAC blockt auch DLLs (Learn, „Smart App Control“). **Nicht besser**, bei Erzwingen härter (Spiel startet nicht), darum Setup-Prüfung. Signieren (Artifact Signing, kostenpflichtig) bleibt Entscheidung des Spielers |
| Globale Steam-Einstellungen | gelten im Relay-Prozess | gelten im Spielprozess; harmlos, solange das Spiel kein eigenes Steam-Netzwerk nutzt (Nachpatch beobachtet es) |

EULA-Punkt aus `PLAN-V6-NETCODE.md` Abschnitt 10 gilt unverändert (keine Rechtsberatung).

## 8. Arbeitspakete

### 8.1 Dateiaufteilung (Grundlage für parallele Arbeit)

`native/net/`: `mpnet.h` (ABI zum Ladeteil), `plat.h` mit `plat_linux.c` und `plat_win.c` (Thread, Sperre mit Zeitlimit, Zeit, Zufall, Dateien atomar, mtime, Sockets, Log, Prozessstart nur Windows), `crypto.c` (SHA-256-Hülle, HMAC), `srp.c`, `handshake.c`, `guard.c`, `json.c`, `codec.c`, `udp_lnl.c`, `steam.c`, `invite.c`, `files.c`, `session.c`, `auto.c`, `snapshot.c`, `crash.c`, `update.c`, `bundle.c`, `install_win.c`, `net_main.c`. Gemeinsame Header aus AP1: `mp_err.h` (Fehlercodes), `mp_limits.h` (Grenzen aus `RelayLimits.cs`), `mp_log.h` (Log-Schnittstelle), `mp_pool.h` (Puffer-Pool), Regeln in `net/README.md`. `native/third_party/<name>/`, `native/net/tests/test_*.c` (Unit), `native/net/fuzz/fuzz_*.c` (libFuzzer). Das Makefile `native/net/Makefile` nimmt `$(wildcard *.c tests/test_*.c fuzz/fuzz_*.c)`, damit parallele Pakete es nicht anfassen. Die Schnittstellen-Header der Module (`plat.h`, `json.h`, `session.h` …) legt jedes Paket der Welle 1 selbst an; geteilte Header ändert danach nur, wer es vorher in `ANSAGEN.md` angekündigt hat. C#-Testhelfer: je Paket eine eigene Datei, keine Änderung an `.csproj`. Labor-Attrappe: AP4 fasst `shim-spike/labfake.c` nur für Callbacks und `Shutdown` an, die Messages-Brücke von AP10 kommt in eine eigene Datei `shim-spike/labfake_msgs.c`.

**Stand 08.12.2026 (Schritt S09a):** Entwurf fertig und gegengeprüft, Zweig `v6/s09a-abi`, HEAD `f1c9b7f` (Header-Stand; noch nicht gemergt). `net/mpnet.h` und `net/session.h` liegen vor (`MPNET_ABI` 1, `MP_SESSION_REV` 1); `net/tests/test_abi.c` hält ihr Layout für Linux und Windows fest. `session.h` ist die Transport-Schnittstelle für UDP und Steam und gehört damit keinem einzelnen Paket der Welle 1 mehr. Jede Änderung an einem der beiden Header ist ein eigener kleiner Merge mit Ansage in `ANSAGEN.md`: bei `mpnet.h` mit erhöhter `abi`-Zahl, bei `session.h` mit erhöhtem `MP_SESSION_REV` (nur beim Bauen geprüft). Gegenüber 1.1 gilt: Statt eines Handles der Steam-Bibliothek reicht der Ladeteil einen Auflöser `steam_sym` (das Netzteil fasst das OS nur über `plat.h` an, und `RTLD_NEXT` gilt nur aus Sicht des Ladeteils); dazu kommen `ctx`, der Speicherkanal (`chan_take`, `chan_put`, `chan_msg_max`) und der Fehlercode `MP_E_ABI`. **Autonom 08.12.2026:** Der Zweig `v6/s09a-abi` zweigt von `feat/v6-ingame` ab, weil `native/` nur dort liegt und `release/1.0` noch nicht steht. Vor dem Merge nach `release/1.0` läuft `tools/rename-mt.sh` in einem Hilfszweig. **Autonom 08.12.2026 (nach der Gegenprüfung):** `MPNET_ABI` gilt nur für `mpnet.h`. Der Gesamtplan nennt für beide Header „erhöhte `abi`-Zahl“; für `session.h` würde das bei jeder Änderung der Transport-Schnittstelle alle schon verteilten Ladeteile mit `abi_mismatch` abweisen und über das `abi`-Feld des Bündels `needs_setup` erzwingen, obwohl `session.h` nie eine Binärgrenze überquert. Der Nutzer bestätigt oder korrigiert diese Regel. Der Callback-Puffer hat 312 statt 264 Byte, sonst endet der Endtext von Callback 1252 nach 80 Zeichen. **Risiko:** Der Ausweichplan zu Gate A0.4 aus 1.2 (Steam-Aufrufe im `GetNextCallback`-Hook auf dem Spielthread) passt nicht in `abi` 1, weil die Host-Funktionen nie ins Netzteil zurückrufen; wird A0.4 rot, braucht es `abi` 2 und einen neuen Ladeteil.

### 8.2 Pakete

| # | Paket | Dateien | h | Abnahme | Welle |
|---|---|---|---|---|---|
| AP0 | **Gates** A0.1 bis A0.8 (8.4); A0.1/A0.2 erledigt | Labor, VM, Laptop | 20 | je Gate Ergebnis mit Beleg in `docs/v6-gates-2026-12-06.md`; Abbruchregeln 8.4 | 0, parallel |
| AP1 | Gerüst: gemeinsame Header, Makefile, Fremdcode einbetten, Testläufer mit ASan/UBSan und TSan, Fuzz-Gerüst | `net/*.h`, `net/Makefile`, `net/README.md`, `third_party/`, `net/tests/`, `net/fuzz/` | 8 | `make test`, `make tsan`, `make fuzz-smoke` grün, glibc ≤ 2.34; Windows-Bau des Netzteils folgt mit AP3. **Stand 06.12.2026: fertig** (6842a81, Fremdcode b3186e2); nach dem Merge von AP2/AP6/AP8 glibc-Decke von `libmpnet.so` genau 2.34 (`pthread_create`, `pthread_mutex_trylock`, `pthread_condattr_setclock`), Grenze hält; Windows-Bau offen (AP3) | 0 |
| AP2 | Plattformschicht Linux | `plat_linux.c` | 8 | Unit-Tests mit ASan/TSan, Sperre mit Zeitlimit, atomares Schreiben. **Stand 06.12.2026: fertig, gemergt** (4698426, d350d42, Merge 9212a6e); `test_plat` 135, `test_plat_random` 4 Prüfungen grün unter ASan/UBSan, TSan und Produkt-Flags, `fuzz_plat` ohne Fund; Review ohne kritischen Befund | 1 |
| AP3 | Plattformschicht Windows | `plat_win.c` | 8 | baut freistehend; Tests laufen in der VM (AP19) | 1 |
| AP4 | Ladeteil Linux: Hooks `GetNextCallback`/`Shutdown`, Ring, `steam_mu`/`steam_dead`, Ladethread, Zustand `loading/up/stopping`, `dlopen`, Marker, `current`, Rückroll, `shim_state`; kein Destruktor | `shim-spike/shim.c`, `harness.c`, `labfake.c` (nur Callbacks und `Shutdown`) | 10 | Harness-Fälle `real`, `fake`, `marker`, `foreign`, neu `callbacks`, `shutdown`, `rollback`; Ring und Sperre unter TSan | 1 |
| AP5 | Ladeteil Windows: dasselbe, `gen_def.py` mit zwei weiteren Stubs, `LoadLibraryExW`, Speicherkanal an das Netzteil übergeben (`mp_host`), Rückstellen von `assets.zip.mpbak` (A0.8 verlangt es, Linux gemessen) | `steam_api64_proxy.c`, `gen_def.py`, `test_gen_def.py` | 10 | baut mit clang/lld-link, Exporte und Importe wie erwartet; Lauf in der VM (AP19) | 1 |
| AP6 | Krypto und SRP: SHA-256/HMAC, SRP-6a Host und Joiner, `crypto_wipe` | `crypto.c`, `srp.c`, `handshake.c` | 18 | RFC-4231-Vektoren, SRP-Vektoren aus einem C#-Testhelfer mit festen `a`, `b` (BouncyCastle `Srp6Utilities`), Handshake C gegen C# im Interop-Lauf (AP16). **Stand 06.12.2026: fertig, gemergt** (e4cc58a, 9da4dac, ba1f71e, Merge 70c0176); `test_crypto` 41, `test_handshake` 91 Prüfungen grün, Stapelrest des Join-Codes nach `mp_hs_*`/`mp_srp_*` getilgt (Review-Befund), Interop C gegen C# über Pipe 2/2 (`tests/interop_handshake.sh`), `fuzz_handshake` ohne Fund; Interop auf UDP/Steam folgt mit AP16 | 1 |
| AP7 | Wächter: `HandshakeGuard`, `WrongCodeTally`, `PeerGuards` mit den Regeln (a) bis (c) aus 4.1 | `guard.c` | 8 | portierte Fälle aus `SecurityHardeningTests.cs`, `HardeningTests.cs`; Tabelle voll → Drop; Drop sendet nichts; `RejectForce` leer | 1 |
| AP8 | JSON und Codec: Prüfer, Feldsuche, `RelayPacketCodec`, Steuerbytes, `mp_control.json` | `json.c`, `codec.c` | 16 | portierte Fälle aus `RelayPacketCodecTests.cs`, `RelayMessageTests.cs`; Differenztest gegen Python; `fuzz_json`, `fuzz_codec` je 1 h. **Stand 06.12.2026: fertig, gemergt** (dcfdd09, 384edf6, fa61d42, Merge 7d4937d); `test_codec` 3518 Prüfungen (Golden Files aus dem C#-Relay: Codec 3054, Nachrichten 270, `mp_control.json` 130 Zeilen), `test_json` 12 255 Prüfungen mit Python-Differenztest 6081 Fälle; Fuzz bisher 3 min je Ziel (Review) und Smoke, die geforderte 1 h je Ziel steht aus (AP16); `JoinsOverSteam` und die Prüfung der `snap_begin`-Zahlen gehören zu AP15a/AP11 | 1 |
| AP9 | UDP: LiteNetLib-Teilmenge mit Pre-Auth-Regeln (Abschnitt 3) | `udp_lnl.c` | 40 | C-Host gegen C#-Joiner und umgekehrt auf Loopback: Verbindung, falsche Version, Sitzung voll, Zustand 1 MiB, Paketverlust 10 % (Testproxy), Trennung, Zeitüberschreitung; 8 unbewiesene Peers belegen keinen 1-MiB-Puffer; `fuzz_udp` 1 h | 1 |
| AP10 | Steam-Schicht, Einladung und Partnerwahl (`SteamFriendFinder`), dazu Steam-Attrappe als Brücke: `labfake_msgs.c` spricht Messages über AF_UNIX-Datagramme, ein C#-Test-`ISteamApi` spricht dasselbe | `steam.c`, `invite.c`, `shim-spike/labfake_msgs.c`, eigene C#-Testdatei | 30 | zwei Harness-Prozesse über die Attrappe; C gegen C# über die Brücke; `fuzz_invite` | 1 |
| AP11 | Weltkopie | `snapshot.c` | 12 | portierte Fälle aus `HostSnapshotTests.cs`, `SnapshotReceiverTests.cs`, 64 MiB + 1 Byte abgelehnt | 1 |
| AP12 | Absturzberichte | `crash.c` | 8 | portierte Fälle aus `CrashReportTests.cs` | 1 |
| AP13 | Update im Spiel: Transfer, Store, Bündelprüfung, Bereitstellen, `abi`; C#-Seite: Namensregel und `abi` in `update-pack` | `update.c`, `bundle.c`, C# `Update/` | 26 | portierte Fälle aus `UpdateBundleTests.cs`, `UpdateTransferTests.cs`, `UpdateOverUdpTests.cs`; falsche Signatur, altes `seq`, `../`-Namen, Abbruch und Fortsetzen; `fuzz_bundle` 1 h | 1 |
| AP14 | Setup, Rückbau, Nachpatch: SAC-Prüfung, Defender-Nachprüfung, Altrelay abräumen, Linux-Schritt, EXE-Importprüfung, `Update-Einbauen.bat` | `Setup-Shim.ps1`, `tools/windows/*`, `tools/nachpatch.sh`, `tools/` Linux | 14 | VM (AP19): Install, Check, Repair, Uninstall, SAC 0/1/2 nachgestellt, Quarantäne nachgestellt (Datei löschen) | 1 |
| AP15a | **Kanal und Steuerung:** Dateikanal Linux, `auto` mit der Regel aus `AutoRelay.cs:49-60`, Status | `files.c`, `auto.c` | 16 | portierte Fälle aus `OutFileWatcherTests.cs`, `RemoteWriteTests.cs`, `StatusReporterTests.cs` | 1 |
| AP15b | **Sitzungskern:** Host, Join, beide Wege, Bindung/Neubindung, Ausgangsschlangen, `StateSendGate` (gleicher Zustand nicht doppelt, Steam ≥ 100 ms), Bye/Ping/Leerlauf, Mutex gegen Altrelay, Netz-Thread-Schleife | `session.c`, `net_main.c` | 24 | portierte Fälle aus `RelayHostTests.cs`, `ClientLoopTests.cs`, `StateSendGate`-Tests; Sitzungslauf zweier Harness-Prozesse unter ASan/UBSan | 2 |
| AP16 | Robustheit und Interop gesamt: alle Fuzz-Ziele, TSan-Lauf, Stopp-Zeiten, Marker, Mischbetrieb C gegen C#-Relay auf UDP und über die Steam-Brücke in beiden Rollen | `net/tests/`, `net/fuzz/` | 14 | Abschnitt 9.1 vollständig grün | 3 |
| AP17 | Einbau Windows im laufenden Spiel: Journal, MOMI als Kindprozess ohne Warten, Exportprüfung, `MoveFileExW`, Rückweg, drei Versuche | `install_win.c` | 12 | in der VM (AP19) mit hartem Beenden an jeder Journalstufe; gesperrt bis A0.7/A0.8 | 2 |
| AP18 | **Meilenstein M1, Linux-Labor** (9.2): Host ohne Relay-Dienst, Windows bleibt beim alten Relay (Mischbetrieb) | Labor | 14 | SD1 bis SD8, T5, 60 min, Bild- und Takt-Maxima wie Schritt 0 | 3 |
| AP19 | Windows-VM (9.3) | VM | 18 | alle Punkte 9.3 grün | 4 |
| AP20 | Mod-Texte und Doku: Gründe, „Koop-Teil fehlt“, Verbindungsabbruch ohne Sofortbericht, LIES-MICH mit erstem Satz, Anleitung; Texte mit `design:ux-copy` | `mod/gml/*` (nur Texte), `docs/` | 10 | Anleitungen nennen kein Relay mehr | 4 |
| AP21 | Zwei-PC-Abnahme (9.4) | beide PCs | 12 | alle Punkte 9.4 grün, kein `mt-relay` im Prozessbaum auf beiden Seiten | 5 |
| AP22 | **Speicherkanal Windows:** Netzteil-Seite hinter derselben Schnittstelle wie `files.c` (liest `mp_chan_take_out`, schreibt `mp_chan_put_in`), Mod-Seite `mp_channel_*` in `MpManager.gml` nur unter Windows, Teilen und Zusammensetzen von Nachrichten über 32 700 Byte | `chan.c`, `mod/gml/MpManager.gml` (Transport, mit Ansage) | 12 | Unit-Tests mit `common/channel.c` unter ASan/TSan, Zustand 1 MiB in Stücken; Takt in der VM (AP19) unter 1 ms statt 10,4 ms | 1 |
| | **Summe** | | **~370** (Spanne 315 bis 450; +12 h bei rotem A0.4) | | |

### 8.3 Reihenfolge und Parallelität

- **Welle 0:** AP1 (Fremdcode freigegeben). AP0 wartet nicht davor: A0.1/A0.2 sind erledigt, A0.3/A0.4 sperren nur die Abnahme von AP10 mit echtem Steam, A0.7/A0.8 nur AP17.
- **Welle 1, parallel (bis zu zehn Agenten, getrennte Dateien):** AP2, AP3+AP5 (ein Agent, Windows-Toolchain), AP4, AP6, AP7, AP8, AP9, AP10, AP11+AP12 (ein Agent, gleiche Vorlage), AP13, AP14, AP15a, AP22. Alle hängen nur an den Headern aus AP1. Paare, die sich absprechen müssen: AP4/AP5 (gleiche `mpnet.h`-Seite), AP6/AP7 (Guard ruft Handshake-Ergebnis), AP9/AP10 (gemeinsame Transportschnittstelle in `session.h`), AP11/AP12/AP13 (Codec aus AP8, solange AP8 läuft gegen den Header), AP15a/AP22 (gleiche Kanal-Schnittstelle).
- **Welle 2, nacheinander:** AP15b (Sitzungskern) setzt alles aus Welle 1 zusammen und ist der Engpass. AP17 läuft parallel dazu (hängt an AP5, AP13 und A0.7/A0.8).
- **Welle 3:** AP16 und AP18. Ab M1 läuft der Host ohne Exe.
- **Welle 4:** AP19, parallel AP20.
- **Welle 5:** AP21, danach Ausgabe als 6.0.0.

Kritischer Pfad: AP1 (8) → längstes Paket der Welle 1 (AP9, 40) → AP15b (24) → AP16/AP18 (14) → AP19 (18) → AP21 (12) = etwa **116 h**. Die übrigen rund 250 h laufen daneben.

### 8.4 Gates mit Abbruchregel

| Gate | Prüfung | Wo | Rot heißt |
|---|---|---|---|
| A0.1 | Kommt `InitFlat` vor dem Öffnen der Assets (`assets.zip`)? | Linux-Labor, `gates.c` | **rot, erledigt:** `assets.zip` ist 2 bis 92 µs vor `InitFlat` offen, nach 67 bis 176 ms wieder zu und wird nie wieder geöffnet; Nachholweg gestrichen, Einbau im laufenden Spiel (5.4) |
| A0.2 | Ruft das Spiel `SteamAPI_Shutdown` beim normalen Beenden, aus welchem Thread, und welche Dateien sind dann offen? | Linux-Labor | **grün, erledigt:** `Shutdown` auf dem Hauptthread (= Pumpe), `exit(0)` 130 bis 167 ms später, kein fd in den Spielordner offen; ohne Steam kein `Shutdown` |
| A0.3 | Callback-Hook mit echtem Steam (zwei Konten): kommen 1251 und 337 an, bleibt das Spiel bei unbekannten IDs stabil? Abstände der Hook-Aufrufe bei Ladebildschirm, Szenenwechsel, Pause, minimiert, Overlay offen; Einladung über das Overlay mit offenem Menü | zwei PCs, Linux zuerst | Steam-Weg in dieser Form tot, nur UDP |
| A0.4 | Messages, Friends, Rich Presence 10 min aus einem zweiten Thread, Overlay an; Beenden während laufender Steam-Aufrufe | zwei PCs | Ausweichplan Steam im Spielthread (+12 h) |
| A0.5 | Proxy und Netzteil mit Defender-Echtzeit-, Cloud- und Verhaltensschutz; SAC im Auswertungsmodus mit Ereignissen 3076/3077 | Windows-VM | bei Quarantäne vor dem Bau über Signatur entscheiden |
| A0.6 | Firewall-Abfrage für `FieldsOfMistria.exe` bei UDP-Beitritt (Port 0) und Steam-Weg mit ICE an/aus; die Learn-Aussage „Abfrage erst bei `bind()` mit Port ≠ 0“ stammt aus der XP-Zeit | Windows-VM | ICE aus; bei UDP-Abfrage Hinweis in der Anleitung |
| A0.7 | Windows: Ist 1 s nach dem Start noch ein Handle auf `assets.zip` offen? Reihenfolge `Shutdown`-Hook gegen Thread-Abräumen bei `ExitProcess`. Mit einem Mess-Proxy ohne Netzteil (nur Log) | Laptop der Mitspielerin, nur mit Zustimmung; die VM kann das Spiel ohne GPU vermutlich nicht starten | Einbau im laufenden Spiel entfällt auf Windows, Handweg wird Standard |
| A0.8 | Schreibt MOMI `assets.zip` an Ort und Stelle (`O_TRUNC`) oder über eine Temp-Datei und `rename`? MOMI-Lauf mit den `open`-Hooks aus `gates.c` mitschneiden | Linux-Labor | an Ort und Stelle: vor MOMI Kopie `assets.zip.mpbak`, Rückstellen bei `momi_running` (5.4); unter Windows sonst Handweg. **Linux entschieden 08.12.2026: an Ort und Stelle, Sicherung nötig, getrennt von MOMIs `assets.bak.zip`; Windows-MOMI erst in der VM** |

## 9. Testplan

### 9.1 Offline, ohne Spiel (jeder Bau)

- Unit-Tests aller Module mit ASan/UBSan; Ring, Sperre und Stopp mit TSan. Die C#-Testdateien (7 619 + 615 + 393 Zeilen, Beleg) sind die Fallliste; jedes Paket portiert seine Fälle.
- Fuzzing mit libFuzzer: `fuzz_udp`, `fuzz_codec`, `fuzz_handshake`, `fuzz_json`, `fuzz_bundle`, `fuzz_invite`. Vor M1 je 1 h ohne Befund, danach nachts.
- **C#-Relay als Gegenstelle, UDP:** Harness mit Netzteil als Host, `mt-relay join` auf Loopback als Joiner und umgekehrt, je mit eigenem Datenordner. Fälle: richtiger Code, falscher Code fünfmal → Sperre 30 s, Sitzung voll, falsche Version, Zustand 1 MiB, Snapshot 64 MiB + 1 Byte, Crash-Bericht, Update-Bündel mit `seq+1` ganz übertragen, Partner bricht ab, Paketverlust und Umordnung über einen kleinen UDP-Testproxy (Teil von AP9).
- **C#-Relay als Gegenstelle, Steam:** über die Steam-Brücke (AP10) dieselben Fälle in beiden Rollen, dazu Einladung mit Token.
- SRP- und Ed25519-Vektoren aus dem C#-Testprojekt; Bündel aus `update-pack` werden vom C-Code geprüft und umgekehrt.
- Windows-Bau: clang/lld-link, Importe nur KERNEL32, WS2_32, bcrypt; Exporte des Proxys gegen die Depot-DLL mit `gen_def.py`.

### 9.2 Labor Linux (zwei Spielkopien, Laborattrappe)

`tools/lab.sh` ohne `relay`-Kommando, Attrappe mit Messages-Brücke zwischen den Kopien. SD1 bis SD8 und T5 grün; Bild- und Takt-Maxima gegen Schritt 0 ohne neue Ausreißer; 60 min Dauerlauf mit Snapshot alle 5 min, RSS flach; Marker: zwei frühe Abbrüche → `inactive`, Rückroll nach Update-Abbruch; altes Relay läuft → `old_relay_running`; Mischbetrieb Kopie a mit Netzteil, Kopie b mit C#-Relay über UDP; Containerstart über `_v2-entry-point`; Spiel 20× beenden während der Sitzung ohne Absturz und ohne Hängen.

### 9.3 Windows-VM ohne GPU

Das Spiel startet dort vermutlich nicht (Annahme). Geprüft wird mit einer Harness-EXE namens `FieldsOfMistria.exe` gegen die echte `steam_api64_orig.dll` ohne Steam: Proxy lädt, Forwarder gehen, Netzteil startet nach `InitFlat` und tritt per UDP dem Linux-Labor bei, Speicherkanal statt Dateien mit Takt unter 1 ms bei Defender an (Vergleich 10,4 ms Dateikanal), `Shutdown`-Hook stoppt in unter 1 s, Sperre mit Zeitlimit auch bei hart beendetem Netz-Thread, Einbau-Journal mit hartem Beenden an jeder Stufe rollt zurück, `MoveFileExW` auf die geladene DLL, MOMI-Lauf mit Logprüfung, Gates A0.5 und A0.6, `Setup-Shim.ps1` Install/Check/Repair/Uninstall, „Dateien überprüfen“ nachgestellt, Quarantäne nachgestellt.

### 9.4 Zwei PCs (Host Linux, Laptop Windows, echtes Steam, zwei Konten)

Einladung bei laufendem und geschlossenem Spiel; Beitritt über UDP und über Steam; falscher Code fünfmal → Sperre; eine Stunde Spielen mit Weltkopie; Deckel zu und auf, Energiesparmodus, Sleep; Spiel auf einer Seite hart beenden (Partner meldet Abbruch, Bericht kommt in der nächsten Sitzung, Marker greift erst beim zweiten Mal); Update 6.0.0 → 6.0.1 Ende zu Ende mit Einbau im laufenden Spiel, wirksam beim nächsten Start; danach „Dateien überprüfen“ und `Koop reparieren`; keine Firewall-Abfrage; kein `mt-relay` im Prozessbaum.

## 10. Die drei größten Risiken

| # | Risiko | Gegenmaßnahme |
|---|---|---|
| 1 | **Ein C-Fehler im Netzteil beendet das Spiel**, ausgelöst vom Partner, von einem Fremden am UDP-Port vor der Anmeldung oder von einer Datei | Abschnitt 3: feste Grenzen, keine Allokation im Netzpfad, keine Rekursion, sechs Fuzz-Ziele, Sanitizer, ein Thread; Marker mit Schwelle zwei und Rückroll nach Update; C#-Relay als Notbetrieb |
| 2 | **Steam im fremden Prozess:** Steam aus zwei Threads, Callbacks über die Pumpe des Spiels (erst 7 bis 8 s nach `InitFlat`, A0.1), Beenden unter Windows ungeprüft (A0.7), Abgriff bricht bei Spiel-Updates | Gates A0.2 bis A0.4 und A0.7 vor dem Bau des Steam-Wegs, Steam-Sperre mit Zeitlimit, Ausweichplan Steam im Spielthread, UDP als zweiter Weg, Nachpatch mit EXE-Importprüfung |
| 3 | **Windows-Vertrauen:** SAC oder Defender blocken den unsignierten Proxy, dann startet das Spiel nicht; SAC kann später kippen | SAC-Prüfung (1 nicht installieren, 2 nur nach Abfrage), Quarantäne-Nachprüfung, erster Satz der Anleitung „Dateien überprüfen“, Gate A0.5; Signatur bleibt Kostenentscheidung des Spielers |

Kleiner: Umfang und Drift beim Neuschreiben (Gegenmittel: bitgleiches Format, C#-Fälle als Spezifikation, Mischbetrieb als Dauertest); LiteNetLib-Feinheiten (Fragment- und Ack-Grenzfälle) ohne Quelle nur aus Mitschnitten; Steam zeigt „läuft“ während des Einbaus; Sofort-Absturzbericht an den Partner fällt weg; Drahtformat bleibt bis 6.0.0 eingefroren.

## 11. Belegt, angenommen, offen

- **Belegt (06.12.2026):** A0.1 rot und A0.2 grün (`v6-gates-2026-12-06.md`); Dateikanal Windows mit Defender 10,4 ms je Takt (`board/windows-vm-2026-12-06.md`); Monocypher 4.0.2, BearSSL 0.6 und LiteNetLib-Quelle 2.0.0 geladen und geprüft (AP1); Relay 8 271 Zeilen, Tests 8 627; UDP beweist den Code per SRP in der Sitzung, Version `momi-mp-udp/2` (`RelayListener.cs`, `RelayMessages.cs`); SRP-Parameter und MACs (`SteamHandshake.cs`); Grenzen (`RelayLimits.cs`); Callback-IDs und 264 Byte (`SteamFlat.cs:30-32`); Importliste mit `GetNextCallback`, `Shutdown`, `GetAPICallResult` (`expected-imports.txt`); Bündel verlangt heute `relay/mt-relay.exe` (`UpdateBundle.cs:218`); `Setup-Shim.ps1` ohne SAC-Prüfung; clang 23 mit libFuzzer vorhanden, AFL nicht; `dotnet` vorhanden; LiteNetLib nur als DLL im NuGet-Cache.
- **Annahmen:** Steam aus zwei Threads verträglich; das Spiel ignoriert unbekannte Callback-IDs; `assets.zip` ist auch unter Windows kurz nach dem Start wieder zu; „Dateien überprüfen“ lässt Zusatzdateien liegen; Port 0 löst unter Windows 11 keine Firewall-Abfrage aus; das Spiel läuft nicht in der VM ohne GPU.
- **Offen:** Ergebnisse A0.3 bis A0.8; Dauer eines MOMI-Laufs; Speicherkanal unter Windows im echten Spiel (`environment_get_variable`, Slot-Grenze 32 700); Kosten einer Codesignatur; ob UDP nach dem Zwei-PC-Test des Steam-Wegs je wegfällt (nicht in 6.0.0).

## Anhang A. Warum nicht NativeAOT oder Rust: Entscheidung des Spielers für C

Die Bewertung des Vorgängerplans (Stand 06.12.2026, Commit b6efd06) bleibt hier unverändert stehen. Sie sah Route B vorn, weil sie den getesteten C#-Code fast unverändert mitnimmt.

| Kriterium (Gewicht) | A: C | B: NativeAOT | C: Rust |
|---|---|---|---|
| Zuverlässigkeit im Spielprozess (30) | 4 → 12 | 7 → 21 | 7 → 21 |
| Windows und Linux gleichwertig (20) | 8 → 16 | 6 → 12 | 7 → 14 |
| Update ohne Exe gelöst (15) | 6 → 9 | 8 → 12 | 5 → 7,5 |
| Sicherheit gleichwertig (15) | 6 → 9 | 7 → 10,5 | 8 → 12 |
| Aufwand und Wiederverwendung (10) | 2 → 2 | 9 → 9 | 4 → 4 |
| Wartbarkeit nach Spiel-Updates (10) | 4 → 4 | 8 → 8 | 6 → 6 |
| **Summe** | **52** | **72,5** | **64,5** |

Der Spieler hat sich trotzdem für C entschieden: keine .NET-Laufzeit und kein Rust im Spielprozess. Was das heißt:

- **Bewusst angenommen:** etwa dreimal so viel Aufwand wie B (365 h statt 125 h), eigene C-Parser für Partnereingaben im Spiel, zwei Codebasen für die Netzlogik (C im Spiel, C# als Orakel und Herausgeberwerkzeug).
- **Was sich dadurch gegenüber der Bewertung verbessert:** UDP bleibt (die Bewertung zog A dafür Punkte ab), dazu Ladeteil und Netzteil getrennt mit Rückroll (aus B), Abschnitt 3 mit festen Grenzen und Fuzzing, Steam-Sperre mit Zeitlimit. Wegfallen die B-eigenen Risiken: GC im Prozess, Signal-Handler von .NET, `libcrypto` im Container, `Process`/`SIGCHLD`, statischer TLS bei `dlopen`, NativeAOT-Bau nur auf Windows, `rundll32`-Helfer.
- **Was gleich schlecht bleibt:** Absturzkopplung ans Spiel, unsignierte DLLs unter SAC, Steam im fremden Prozess.

## Anhang B. Gegenprüfung des Vorgängerplans: was daraus in C geworden ist

| Nr. (Abschnitt 10.6 alt) | Änderung | in diesem Plan |
|---|---|---|
| 1 | Sperre im Shutdown-Hook mit Zeitlimit, Beenden-Tests auf Windows | 1.3, A0.7, 9.3 |
| 2 | Hardware-Ausnahmen im verwalteten Code | entfällt (kein verwalteter Code); Speicherfehler → Abschnitt 3 und Marker |
| 3 | `libcrypto` im Container | entfällt (eigene Krypto aus Monocypher/BearSSL) |
| 4 | `Process` und `SIGCHLD` unter Linux | entfällt (Linux startet keine Prozesse) |
| 5 | SAC Wert 2 nicht still, „Spiel startet nicht“ in 1.4 und Anleitung | 1.4, 6.1 |
| 6 | Pumpenabstände bei Szenenwechsel, Pause, minimiert, Overlay | A0.3 |
| 7 | Nachpatch prüft EXE-Importe | 6.1 |
| 8 | `abi` im Manifest, Rückroll nach Ladeabsturz, `rundll32` gegen Defender, Start während Einbau | 5.2, 1.4; `rundll32` verworfen; Wettlauf entfällt, weil der Einbau im noch laufenden Spielprozess passiert |
| 9 | Sentry-Speicherabbild, Geheimnisse kurz halten | 4.1, 7 |
| 10 | Verlust des Sofort-Absturzberichts | 2 (Absturzberichte), AP20 |
| 10.4 | „keine `SteamAPICall_t`“ ist Pflicht; Firewall-Aussage nur alt belegt | 1.2, A0.6 |

## Review C-Plan (06.12.2026, gegen `v6-gates-2026-12-06.md`)

Adversariale Prüfung dieses Plans (Stand aba4ff1) gegen die Messung A0.1/A0.2 (46e1125) und den Relay-Code (Beta-4-Zweig). **Eingearbeitet am 06.12.2026** (Spur v6c-geruest): R1/R2 in 1.3, 5.4 und A0.8; R3/R4 in 1.2, 5, 8.4 und 11; StateSendGate und Partnerwahl in 2 und AP15b/AP10; R5 bis R7 in 3; R8 in 4.1 und AP7; R9 bis R12 in 8.1 bis 8.3. Neu dazu: Windows ohne Dateikanal (0.4, 2, AP22). Der Text unten bleibt als Begründung stehen.

**Urteil:** Tragfähig für den Bau von Welle 1. Fünf Punkte müssen vor AP15/AP17 in den Plan, weil sie sonst falsch gebaut werden: Update-Weg (R1, R2), Pre-Auth-Puffer (R5), Paketschnitt (R9, R10).

### Update-Weg und Shutdown-Hook gegen die Messung

| # | Befund | Beleg | Nötige Änderung |
|---|---|---|---|
| R1 | 5.4 lässt MOMI im `Shutdown`-Hook auf dem Hauptthread bis 180 s laufen. Das Fenster pumpt dann keine Nachrichten; Windows zeigt nach etwa 5 s „Keine Rückmeldung“ und bietet „Schließen“ an. Wer das klickt, beendet MOMI mitten im Schreiben von `assets.zip`. Den Rückweg aus dem Journal kann danach niemand mehr rechtzeitig ausführen: Der `InitFlat`-Hook kommt erst nach dem Öffnen von `assets.zip` (A0.1 rot), und Konstruktor bzw. `DllMain` sind gesperrt. Das Spiel startet dann mit einem halben Archiv. | A0.1; `UpdateInstaller.cs:91` (heute nur bei geschlossenem Spiel) | Einbau **im laufenden Spiel**, sobald das Bündel geprüft bereitliegt: Mod-Ordner tauschen, MOMI als Kindprozess starten, ohne auf ihn zu warten; der Netz-Thread fragt ihn ab. Wirksam beim nächsten Start (A0.1: `assets.zip` ist nach 67 bis 176 ms zu und wird nie wieder geöffnet). Der `Shutdown`-Hook wartet nur noch auf einen MOMI, der gerade läuft, mit kurzer Grenze. Damit schrumpft AP17 auf Journal, Exportprüfung und `MoveFileExW` (Schätzung −10 h). Bedingung: A0.7 bestätigt für Windows, dass 1 s nach dem Start kein Handle auf `assets.zip` offen ist. Sonst gilt der Handweg. |
| R2 | Unbekannt ist, ob MOMI `assets.zip` an Ort und Stelle überschreibt oder über eine Temp-Datei und `rename` schreibt. Davon hängt ab, ob ein abgebrochener Lauf das Spiel unstartbar macht, in jeder Variante. | nicht gemessen | Neues Mini-Gate A0.8 im Linux-Labor (`gates.c` hat schon `open`-Hooks): MOMI-Lauf mitschneiden, `O_TRUNC` auf `assets.zip` oder `rename`. Bei Schreiben an Ort und Stelle: vorher Kopie `assets.zip.mpbak` (635 MB, Plattenreserve prüfen); der Ladeteil stellt sie zurück, wenn das Journal `momi_running` zeigt. Das ist reine Dateiarbeit ohne Threads und darf darum ausnahmsweise im Konstruktor bzw. in `DllMain` laufen (1,4 bis 2,9 ms Vorsprung). Unter Windows ist das in `DllMain` heikel; dann bleibt nur der Handweg. |
| R3 | Veraltet: 5.5 (Nachholweg im `InitFlat`-Hook) streichen. Dazu `data.win` → `assets.zip` in 5.4, 5.5, 8.4 (A0.1, A0.7) und 11. Bei A0.1 „rot, erledigt“ eintragen, bei A0.2 „grün“. In 11 fallen die Annahmen „`Shutdown` wird gerufen“ und „`InitFlat` vor den Assets“ weg. | Gate-Bericht | Text anpassen. |
| R4 | In 1.2 läuft `InitFlat` laut Skizze auf dem Spielthread. Tatsächlich läuft es auf einem eigenen Steam-Thread, gleichzeitig mit dem Lade-Thread. Die Pumpe ruft das Spiel erst 7 bis 8 s später, ohne Steam nie. Ohne Steam gibt es auch kein `Shutdown`, also kein `Bye` und kein `stopped`. Der Destruktor läuft unter Linux, während fremde Threads noch leben. | A0.1, A0.2 | 1.2/1.3 ergänzen: (a) Skizze korrigieren. (b) Ladeteil und Netzteil bekommen keinen Destruktor, kein `atexit`, kein `dlclose`, kein `join` beim Beenden. (c) Der `Shutdown`-Hook kann kommen, während der Ladethread noch lädt (Beenden im Ladebildschirm). Ein atomarer Zustand `loading/up/stopping` sorgt dafür, dass `mpnet_start` nach `stop` nicht mehr anläuft. (d) Ohne Steam endet die UDP-Sitzung beim Partner über die Zeitüberschreitung. Der Mod liest `mp_status.json` nur zusammen mit der pid und dem Zeitstempel aus `shim_state`, also wie heute. |

### Relay-Funktionen

Abschnitt 2 deckt alle Relay-Dateien ab oder streicht sie bewusst. Es fehlen zwei Verhaltensregeln, die sonst beim Portieren untergehen:
- `StateSendGate` (`Networking/StateSendGate.cs`, genutzt in `ClientSession.cs:34`, `RelayClient.cs:128`): Gleiche Zustände werden nicht noch einmal gesendet, und auf dem Steam-Weg liegen mindestens 100 ms zwischen zwei Zuständen. Das gehört in AP15 samt den Testfällen.
- Partnerwahl auf dem Steam-Weg (`SteamFriendFinder.cs`): Ist ein Partner fest gesetzt, gilt nur er. Sonst kommen die Freunde im Spiel dran, der zuletzt verbundene zuerst, ohne die schon versuchten. Das gehört in AP10.
`GameLocator`, `MomiRunner` und `UpdateService` gehen in AP13/AP17 auf (Abschnitt 5). Wo das nicht ausdrücklich steht, die Zeile in Abschnitt 2 ergänzen.

### Absturz durch Partnereingaben

Ausgeschlossen ist das nicht, nur begrenzt; Abschnitt 3 ist dafür der richtige Rahmen. Drei Lücken:

| # | Lücke | Änderung |
|---|---|---|
| R5 | **Vor dem Codebeweis:** LiteNetLib setzt Fragmente zusammen, bevor das Relay die 512-Byte-Grenze prüft (`RelayListener.cs:27`). Das hat Speicher aus dem GC gekostet und war harmlos. In C mit zwei Puffern à 1 MiB könnten bis zu 8 unbewiesene Verbindungen (2 je Adresse) die Puffer belegen oder um sie konkurrieren. | In `udp_lnl.c` gilt vor bestandenem SRP: keine Fragmente, keine zusammengefassten Pakete über 512 Byte, nur Kanal 0, unverbundene Nachrichten, NAT-Punch und MTU-Suche werden verworfen. Die Peer-Tabelle ist fest (8 unbewiesen + 1 Sitzung). Die 1-MiB-Puffer gehören nur der bewiesenen Sitzung. Dafür bekommt `fuzz_udp` einen eigenen Fall. |
| R6 | Zahlen vom Partner (`snap_*`: `Bytes`, `Chunks`, Stücknummern; `upd_*`: Größen, Offsets; `seq`). Abschnitt 3 nennt keine Regel für Überlauf. | `json.c` liest ganze Zahlen nur als int64 mit Überlaufprüfung; Brüche, Exponenten und Werte außerhalb des Bereichs werden abgelehnt (wie in C#). Den Differenztest gegen Python um Grenzzahlen erweitern. Jede Multiplikation Stücke × 900 wird geprüft. |
| R7 | Dateinamen vom Partner. Der Plan nennt nur `../` im Bündel. Snapshot-Namen prüft heute eine Liste erlaubter Namen (`SnapshotReceiver.cs:32`, `TryGetFileId`). Crash-Namen entstehen lokal (`CrashReportStore.cs:7`). | Beide Regeln in Abschnitt 3 als Zeile aufnehmen, `fuzz_codec` erzeugt auch Namen. |

Threads: Ein Netz-Thread, ein Ring mit eigener Sperre und `steam_mu` mit Zeitlimit passen zur Messung, denn `Shutdown`, `RunFrame` und `GetNextCallback` laufen alle auf dem Hauptthread. Dazu kommt R4. Offen bleiben A0.3, A0.4 und A0.7.

### Code-Sperre und Handshake

Bitgleiches SRP-6a mit `HandshakeGuard` und allen Konstanten (`HandshakeGuard.cs:35-37`) macht die Sperre **gleich sicher**, wenn drei Dinge mitkommen, die im Plan noch nicht ausdrücklich stehen:
- (R8a) Die Tabelle mit 4 096 Plätzen räumt genau wie C# ab: zuerst Absender ohne Fehlversuch und ohne Sperre, die seit 5 s ruhig sind, sonst die nach 1 h. Ist nichts frei, gilt **Drop** und kein Überschreiben. Dazu kommen die Host-Sperren im schnellen und im langsamen Fenster.
- (R8b) Ein Drop sendet nichts. Eine Ablehnung ohne Grundbyte zählt beim Joiner als `wrong_code` (`RelayListener.cs:279-281`). Der C-Code muss also `RejectForce` mit leerem Inhalt nachbilden, sonst kann eine Flut den Joiner dauerhaft aussperren.
- (R8c) Kann `getrandom`/`BCryptGenRandom` nicht liefern (Fehler oder kurze Lesung), wird die Sitzung abgebrochen. Es gibt keinen Ersatz-Zufall.
Schlechter als heute bleiben, wie in Abschnitt 7 gesagt, die Absturzkopplung und die Geheimnisse im Speicher des Spielprozesses.

### Paketschnitt für parallele Agenten

| # | Befund | Änderung |
|---|---|---|
| R9 | AP4 und AP10 ändern beide `shim-spike/labfake.c`. | Die Messages-Brücke kommt in eine eigene Datei `shim-spike/labfake_msgs.c` (AP10). AP4 fasst `labfake.c` nur für Callbacks und `Shutdown` an. |
| R10 | AP15 (40 h) ist ein einzelner Engpass auf dem kritischen Pfad, obwohl der Dateikanal nur von `json.h` und `plat.h` abhängt. | Teilen: **AP15a** `files.c`, `auto.c` und Status (16 h, schon in Welle 1, Fälle aus `OutFileWatcherTests`, `RemoteWriteTests`, `StatusReporterTests`, Regel `AutoRelay.cs:49-60`). **AP15b** `session.c` und `net_main.c` (24 h, Welle 2). Der kritische Pfad sinkt um etwa 16 h. |
| R11 | Welle 0 lässt AP1 auf ganz AP0 warten. Nur A0.3/A0.4 (Steam-Weg) und A0.7 (Windows-Einbau, R1/R2) blockieren aber einzelne Pakete. | AP1 und Welle 1 starten jetzt. A0.3/A0.4 sperren nur die Abnahme von AP10 mit echtem Steam, A0.7/A0.8 nur AP17. AP0 schrumpft um die erledigten A0.1/A0.2. |
| R12 | Gemeinsame Dateien außerhalb von `net/`: Das C#-Testprojekt fassen AP6 (SRP-Vektoren), AP10 (Steam-Brücke) und AP13 (`update-pack`) an. Fuzz-Ziele und Tests brauchen ebenfalls einen Eintrag im Makefile. | Je Paket eine eigene C#-Datei, keine Änderung an `.csproj`. Das Makefile nimmt dafür auch `$(wildcard tests/test_*.c tests/fuzz_*.c)`. Welle 1 hat 13 Pakete bei höchstens 10 Agenten: AP3/AP5 (Windows, gleiche Toolchain) und AP11/AP12 (klein, gleiche Vorlage) gehen je an einen Agenten. |

### Nicht geprüft
Windows-Verhalten (A0.7), echtes Steam (A0.3/A0.4) und das Schreibverhalten von MOMI (R2) sind nicht gemessen. Die Zeilen- und Stundenzahlen des Plans sind nicht nachgerechnet.

## Spiel-Hooks (06.12.2026, aus `v6-hooks-spike.md` mit Gegenprüfung K1–K12)

Ziel: Joiner ohne die bekannten Abstürze, `fact_read` (11–12 ms je Takt) nur noch bei Laden, Zurücksetzen und als
Gegenprobe. Ein nativer Heilhook ist nicht vorgesehen (Spike, Urteil zu Ziel 1). Nativ kommt nur der Beobachter H1.

| # | Paket | Dateien | h | Abnahme | hängt an |
|---|---|---|---|---|---|
| AP23 | GML-Hülle `PATHFINDING.calculate_map_path`: Original rufen; bei Ausnahme im Raum `ItineraryItem(start, start, 0)`, außerhalb `(end, end, 0)`; in Szenen (`MIST.running`) Vanilla; einmal je Bewohner und Tag loggen; Einbau wie `T2R.write` (`[$ "__mp_..."]`) | `mod/gml/MpHooks.gml` | 4 | G-2.3 in beiden Fällen (im Raum, außerhalb), beide Rollen, kein Absturz | – |
| AP24 | Joiner-Invariante je Bild vor `npcs_on_step`: Instanz im Raum mit Datenbankort ≠ `CURRENT_LOCATION_ID` und ohne Ausblenden → `Default`, `itinerary = undefined`, `instance_destroy`; Zähler mit Zustand und letztem Schreiber (K3) | `mod/gml/MpNpc.gml` | 3 | Labor: erzwungener Ortswechsel einer sichtbaren Instanz, kein „Location database mismatch“, Zähler zeigt die Quelle | – |
| AP25 | Wunschbrunnen: Quelle belegen, Labor-Helfer `mp_lab_enter`/`mp_lab_farm` erst bei `CALENDAR != undefined` (K12) | `mod/gml/MpLab.gml` | 1 | Bericht ordnet den Absturz zu; Helfer vor Spielinit liefert „not ready“ | – |
| AP26 | H1 Ladeteil, beide OS: Ziel aus der Tabelle bekannter Builds, sonst Muster A1/A2; Prolog-Prüfung; nahe Seite mit Weiterleitung und Trampolin (K6); ein ausgerichteter 8-Byte-Schreibvorgang auf dem Spielthread im ersten `GetNextCallback`; Filter über die Rücksprungadresse (K5); `hk_fact` als C mit Abwickelinfo (K10); Selbsttest `hook_facts=on\|miss:<schritt>\|off` in `shim_state`/`mp_status.json` | `shim-spike/hook_facts.c`, Ladeteil Linux/Windows | 13 | Harness mit nachgebauter Funktion (Prolog und Rumpf als Bytes) auf beiden OS; `miss` bei verfälschtem Muster, `rel32` nachgerechnet | AP4, AP5 |
| AP27 | H1 Datenweg: Doppelpuffer ohne Sperre, Tausch im `GetNextCallback`-Hook (K7), `overflow` bei vollem Puffer oder Name > 63 Byte; Zeile `facts_dirty` über den vorhandenen Kanal; Mod: Namen nach `dfacts`, exakte Namen in Stücken statt `bulk` (K8), volle Abfrage bei `overflow`, Hook aus, Laden, Zurücksetzen und einmal je Spieltag (K11) | `shim-spike/hook_facts.c`, `net/files.c` bzw. Speicherkanal, `mod/gml/MpHooks.gml`, `MpProgress.gml` | 6 | TSan auf den Tausch; Mod-Test: gemeldete Namen gegen volle Abfrage | AP26, AP15a, AP22 |
| AP28 | Gates H1: G-H1a (ein Spieltag mit Gespräch, Quest, Museum, Schlafen: jede Änderung der vollen Abfrage vorher gemeldet; Takt- und Bild-Maximum ohne `fact_read`), G-H1b (zweiter Spielstand in derselben Sitzung), G-H1c (gdb: wer ruft `insert` nach dem ersten `GetNextCallback`, K9) | Labor, VM | 10 | Ergebnis mit Beleg in `docs/v6-gates-2026-12-06.md`; Abbruch: G-H1c zeigt fremde Threads ohne sicheren Zeitpunkt → H1 bleibt aus, Abfrage wie heute | AP26, AP27 |
| | **Summe** | | **37** | | |

Reihenfolge: AP23 bis AP25 sofort und unabhängig vom Netzteil, denn sie heilen die heutigen Abstürze auch mit dem alten
Relay. AP26 bis AP28 kommen nach AP4/AP5 in Welle 2. Nach jedem Spiel-Update erhebt das Offline-Skript die Muster und
RVAs neu (Teil des Nachpatchs). Bis dahin meldet H1 `miss`, und der Mod fragt ab.
