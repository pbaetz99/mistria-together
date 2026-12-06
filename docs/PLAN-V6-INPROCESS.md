# Plan v6: Netzteil im Spielprozess, keine Relay-Exe mehr

Stand 06.12.2026. Zusammenführung der drei Entwürfe `v6-inprocess-c-shim.md` (Route A), `v6-inprocess-nativeaot.md` (Route B) und `v6-inprocess-rust.md` (Route C). Nichts davon ist gebaut oder im Spiel geprüft. Marken wie in den Entwürfen: **(Beleg)** mit Quelle, **(Annahme)** ungeprüft, **(Schätzung)** Zahl ohne Messung. Relay-Pfade sind relativ zu `relay/MomiMpRelay/` (Beta-4-Zweig), Shim-Pfade relativ zu `native/`.

Entscheidung des Spielers: Netcode als Shim im Spielprozess, „damit die exe weg ist“. Kriterium ist nicht die Geschwindigkeit (Schritt 0: Dateikanal 27 bis 108 µs je Takt, `PLAN-V6-NETCODE.md` Abschnitt 9), sondern: keine zweite Exe, zuverlässig, Windows und Linux gleichwertig, Eingriff ins Spiel erlaubt.

## 0. Ergebnis vorab

**Sieger: Route B (der vorhandene C#-Relay-Code als NativeAOT-Bibliothek, vom vorhandenen C-Shim im Spielprozess geladen), 72,5 von 100 Punkten.** Route C (Rust-Neubau) folgt mit 64,5, Route A (C-Neubau) mit 52. Gesamtaufwand des zusammengeführten Plans: **etwa 125 Stunden** (Spanne 105 bis 150, Schätzung), davon 18 h Gate vorweg.

Warum B: Sie nimmt rund 88 % der 8 271 Relay-Zeilen unverändert mit (Beleg `wc -l`) und lässt die 8 627 Zeilen C#-Tests weiterlaufen. Sie behält den UDP-Weg, der heute der Standard ist, während der Steam-Weg in der Anleitung noch „Test“ heißt (Beleg: `docs/LIES-MICH-WINDOWS.txt`, Abschnitt „Einladung über Steam (Test …)“). A und C streichen UDP und machen Koop damit vom ungeprüften Steam-Weg im Spielprozess abhängig. B ist die einzige Route, bei der die Zuverlässigkeit vom ersten Tag an auf getestetem Code steht.

Übernommen aus den anderen Entwürfen:

1. **Shutdown-Hook mit Steam-Sperre (aus A und C).** Entwurf B hatte keinen: Nach `SteamAPI_Shutdown` des Spiels könnten .NET-Threads noch Steam rufen und beim Beenden abstürzen. Das würde den Crash-Marker hochzählen und Koop nach zwei Starts abschalten.
2. **Feste Gates vor dem Bau (aus A).** InitFlat-Reihenfolge, Shutdown-Aufruf, Callback-Hook mit echtem Steam, Steam aus zwei Threads, Smart App Control und Defender, Firewall.
3. **Sichtbarer Rückfall für das Update (aus C).** Wenn der Update-Helfer blockiert wird, bleibt `Update-Einbauen.bat`. Dazu kommt der Versuch mit `CREATE_BREAKAWAY_FROM_JOB`.
4. **ICE aus, nur Steam-Relais (aus A), wenn das Firewall-Gate es verlangt.** Dann sieht der Partner keine IP.
5. **Kreuz-Testvektoren (aus A und C)** braucht B nicht, weil der Code derselbe bleibt. Übernommen wird die Regel „Drahtformat bitgleich, Mischbetrieb In-Process gegen altes Relay als Dauertest“.

Neu gegenüber allen drei Entwürfen: .NET 10 hat `ExceptionHandling.SetUnhandledExceptionHandler(Func<Exception,bool>)`, ausdrücklich für „game scripting that host plug-ins“ (Beleg: Microsoft Learn, API-Seite, gilt für net-10.0). Gibt der Handler `true` zurück, gilt die Ausnahme als behandelt. Ob das unter NativeAOT für alle Threads greift (Threadpool, Timer, LiteNetLib-Empfang), ist ungeprüft und wird Kriterium im Gate G1.

## 1. Architektur im Prozess

### 1.1 Bausteine

| Teil | Sprache, Datei | läuft wo | Herkunft |
|---|---|---|---|
| Shim Linux | C, `shim-spike/shim.c` → `libmpshim.so` | per `LD_PRELOAD`, im SLR-4-Container über `--ld-preloads` (Beleg P0.1b) | vorhanden, erweitert |
| Proxy Windows | C, `shim-windows/steam_api64_proxy.c` → `steam_api64.dll`, Original als `steam_api64_orig.dll` | Spielordner | vorhanden, erweitert |
| Netzteil | C#, NativeAOT-Bibliothek `libmomimpnet.so` / `MomiMpNet.dll` | Linux `<datenordner>/momi/`, Windows `%LOCALAPPDATA%\MistriaMultiplayer\net\` (außerhalb des Spielordners, „Dateien überprüfen“ berührt sie nicht) | heutiger Relay-Code, zweites Projekt aus denselben Quellen |
| Entwicklerwerkzeug | C#, `MomiMpRelay` als Exe | nur beim Herausgeber: `update-keygen/pack/verify`, `steam-probe`, `steam-exports`, Handbetrieb `host`/`join` als Notbetrieb | vorhanden, wird nicht mehr ausgeliefert |

### 1.2 Threads und Regeln

- **Der Spielthread betritt nie verwalteten Code.** Er läuft nur durch drei C-Hooks, alle O(1) ohne I/O: `SteamAPI_InitFlat` (Ladethread starten), `SteamAPI_ManualDispatch_GetNextCallback` (Callbacks 1251, 1252 und 337 in einen festen C-Ring kopieren, Beleg `Steam/SteamFlat.cs:30-32`, höchstens 264 Byte Nutzlast) und `SteamAPI_Shutdown` (Steam-Sperre, Abschnitt 1.3).
- **Ladethread (C):** lädt die Bibliothek mit absolutem Pfad (Linux `dlopen`, Windows `LoadLibraryExW` mit `LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32`), ruft `momi_net_start(const momi_host*)` und endet. Nie im Konstruktor und nie in `DllMain`.
- **`momi_host`** enthält ABI-Version, Rückgabe von `InitFlat`, Handle der echten Steam-Bibliothek, Funktionszeiger `cb_take` (Callback-Ring), `steam_enter`/`steam_leave` (Steam-Sperre) und `log`.
- **.NET-Seite:** `AutoRelay` wie heute, dazu Threadpool, Timer, FileSystemWatcher und LiteNetLib-Empfang (`UnsyncedReceiveEvent = true`, Beleg `Networking/LiteNetClient.cs:59`). Workstation-GC, nicht nebenläufig. Eine GC-Pause hält nur beim Laufzeitsystem angemeldete Threads an; der Spielthread ist nie angemeldet (Annahme, Gate G1.5).
- **Steam im Prozess:** Das Netzteil ruft kein `InitFlat`, kein `ManualDispatch_Init`, kein `RunFrame`, kein `GetNextCallback` und kein `Shutdown`. Funktionszeiger kommen aus dem Handle der echten Bibliothek über die neue Fabrik `SteamFlat.FromHandle`. Nachrichten holt das Netzteil selbst mit `ReceiveMessagesOnChannel`. Keine Aufrufe, die ein `SteamAPICall_t` liefern (aus C), damit keine fremden Call-Results in die Pipe des Spiels kommen.
- **Steam aus zwei Threads** ist die zentrale Annahme. Das Relay serialisiert heute nur seine eigenen Aufrufe (Beleg `Steam/SteamworksApi.cs:19`: „Steam's API is not meant to be called from two threads at once“). Das Netzteil nutzt Messages, Friends, User und NetworkingUtils, das Spiel nutzt UserStats, Utils, Apps, Screenshots und ManualDispatch (Beleg `native/expected-imports.txt`). Gate G2 prüft das mit echtem Steam. **Ausweichplan aus C, falls G2 rot ist:** Senden und Empfangen laufen im `GetNextCallback`-Hook auf dem Spielthread, in C, mit Budget 0,5 ms je Bild. .NET legt dafür nur Bytes in einen Ring.

### 1.3 Start und Stopp

- **Start:** im `InitFlat`-Hook nach dem echten Aufruf, nur im Spielprozess (`is_game`, Beleg `shim.c:43`) und nur ohne Stilllegungs-Marker. Auch bei `init != 0` (Steam läuft nicht): Dann läuft UDP wie heute.
- **Stopp (neu, aus A):** Der `SteamAPI_Shutdown`-Hook nimmt die C-Sperre `steam_mu`, setzt `steam_dead = 1`, gibt sie frei und ruft dann das echte `Shutdown`. Das Netzteil nimmt `steam_mu` über `steam_enter` an genau der Stelle, an der heute `SteamworksApi._lock` genommen wird; liefert `steam_enter` 0, ist Steam weg und der Aufruf entfällt. Wartezeit des Spielthreads: höchstens ein laufender Steam-Aufruf. Wird `Shutdown` beim Beenden gar nicht gerufen (Gate G1.6), enden die Threads mit dem Prozess.
- **Kein Entladen:** NativeAOT-Bibliotheken lassen sich nicht entladen (Beleg: Learn, „Building native libraries“). Neustart nur innerhalb von .NET: Hauptschleife fängt jede Ausnahme, wartet 5 s, höchstens 3 Neustarts in 10 min, danach `mp_status.json` mit `net_stopped`.
- **Rich Presence** endet mit der App-Sitzung (Annahme). Einmal löschen im Shutdown-Hook ist nicht nötig, weil das Spiel Steam selbst beendet.

### 1.4 Wenn das Netzteil abstürzt

| Fall | Folge | Gegenmittel |
|---|---|---|
| Ausnahme in `async`-Code | Spiel läuft | heutiges Verhalten |
| Ungefangene Ausnahme in Thread, Timer, Watcher, LiteNetLib-Rückruf | ohne Gegenmittel Spielende | `try/catch` mit Log an jedem Einstieg, Test „keine Ausnahme verlässt einen Einstieg“, dazu `SetUnhandledExceptionHandler` als zweites Netz (schreibt `net.crashed`, gibt `true` zurück, Gate G1.3) |
| Ausnahme aus einem Export | Fail-Fast | jeder Export `try { … } catch { return Fehlercode; }`, nur blitbare Typen |
| Stack Overflow, Zugriffsfehler in `unsafe` (Steam-Lesestellen), Laufzeitfehler | Spielende, nicht fangbar | `unsafe` nur an den vorhandenen Steam-Lesestellen, Grenzen aus `Models/RelayLimits.cs`, JSON-Tiefe 64 |
| Nächster Start | | `net.crashed` → Rückroll auf `MomiMpNet.bak`, sonst Netzteil aus. Zusätzlich `net.running`: nach zwei unsauberen Enden in Folge aus (Schwelle zwei, damit ein Spielabsturz allein Koop nicht abschaltet). Aufheben mit `make shim-reset` bzw. `Setup-Shim-Pruefen.bat` |

Einen automatischen Rückfall auf eine Relay-Exe gibt es nicht. Ist das Netzteil aus, läuft das Spiel solo, und der Mod meldet es über `mp_status.json` bzw. `shim_state`.

## 2. Relay-Funktionen: übernehmen, ersetzen, streichen

| Funktion | Entscheidung | Wie |
|---|---|---|
| UDP, Handshake, Code-Sperre (`Networking/`, `HandshakeGuard`) | **übernehmen**, Code unverändert | UDP bleibt in 6.0.0 der getestete Standardweg. Der Joiner bindet mit `_net.Start()` Port 0 (Beleg `LiteNetClient.cs:69`), laut Microsoft kommt die Firewall-Abfrage erst bei UDP-`bind()` mit Port ungleich 0. Der Host ist Linux. Ob UDP nach 6.0.0 wegfällt (wie A und C wollen), entscheidet der Zwei-PC-Test des Steam-Wegs, nicht dieser Plan |
| Steam-Weg (`Steam/`) | **übernehmen, angepasst** (~80 Zeilen) | `FromHandle`, keine eigene Init/Pumpe/Shutdown, Callbacks über `cb_take`, `steam_enter/leave` um den vorhandenen Lock, `HasFriend`-Filter wie heute (`SteamworksApi.cs:255-262`) |
| Steam-Einladung | **übernehmen** | Callback 337 über den Hook; Start per Einladung bei geschlossenem Spiel über `GetLaunchCommandLine` |
| Weltkopie (`Snapshots/`) | **übernehmen**, unverändert | |
| Präsenz und Status | **übernehmen** | `mp_status.json` bekommt `host: "inproc"`, `version`, `reason` (`old_relay_running`, `abi_mismatch`, `steam_off`, `net_stopped`) |
| Absturzberichte (`Crash/`) | **übernehmen**, +20 Zeilen | `net.crashed` als zweite Quelle; Spielabstürze gehen über `crash_pending.txt` beim nächsten Start raus |
| Modi | **nur `auto`** in der Bibliothek | `host`/`join`, CLI, `steam-probe`, `steam-exports` bleiben im Entwicklerwerkzeug |
| Dateikanal (`FileSystem/`) | **übernehmen**, unverändert | `mp|io` wird nicht gebraucht (Schritt 0 No-go unter Linux); bleibt Laborstand |
| Instanz-Sperre (`InstanceLock.cs`) | **übernehmen** | Schutz gegen ein noch laufendes altes Relay: Netzteil bleibt still, meldet `old_relay_running` |
| `SteamSetup.GameAlive`, Gnadenfrist | **ersetzen** durch `() => true` | im Prozess lebt das Spiel |
| Logger | **ersetzen**: nur Datei, kein `Console`, kein `CancelKeyPress` (Beleg `Program.cs:123`) | .NET soll im Spielprozess keine Terminal- oder Signalbehandlung einrichten |
| Update (`Update/`) | **teils übernehmen** | Abschnitt 3 |
| Neustart nach Update (`UpdateRestart`, `Program.cs:223-293`) | **streichen** | keine Exe tauscht sich mehr selbst |

## 3. Automatisches Update ohne dauerhaft laufende Exe

1. **Laden und Prüfen im Spiel:** `UpdateTransfer`, `UpdateBundle` (Ed25519, SHA-256 je Datei), `UpdateStore` unverändert. Erlaubte Namen: `net/MomiMpNet.dll` statt `relay/MomiMpRelay.exe`. Den Proxy tauscht das Update nicht (er hängt nur an der ABI-Version in `momi_host`; eine neue DLL mit anderer ABI meldet `abi_mismatch`).
2. **Installation bei geschlossenem Spiel (aus B):** Liegt ein geprüftes Bündel bereit, startet das Netzteil einmal `%SystemRoot%\System32\rundll32.exe "<staged>\net\MomiMpNet.dll",MomiApplyUpdate <SpielPid>` mit `CREATE_NO_WINDOW`, zuerst mit `CREATE_BREAKAWAY_FROM_JOB`, bei Fehler ohne (aus C). Der Export führt die vorhandene Logik aus: `UpdateService` wartet auf das geschlossene Spiel, dann `UpdateInstaller` mit Journal, MOMI-Lauf und Rückweg. Getauscht wird `MomiMpNet.dll` (alt → `.bak`). Das hängt **nicht** am Shutdown-Hook und greift auch nach Absturz oder Alt+F4: Beim nächsten Start sieht das Netzteil das ungebaute Bündel und startet den Helfer erneut.
3. **Invariante:** Aus `staged\` wird nur Code ausgeführt, dessen Signatur vorher geprüft wurde. Eigener Test.
4. **Rückfall (aus C):** Stirbt der Helfer oder wird er blockiert (`mp_update.json` = `apply_blocked` nach drei Versuchen), zeigt der Mod einmal „Update bereit: Update-Einbauen.bat doppelklicken“. Die `.bat` startet denselben Export sichtbar. Wortlaut mit `design:ux-copy`.
5. **Linux:** keine Selbstinstallation, wie heute.
6. **Verworfen:** Installation im Shutdown-Hook (A; hängt daran, dass `data.win` dann frei ist, unbelegt), verstecktes `powershell.exe -ExecutionPolicy Bypass` (C; gängiges Schadcode-Muster), eigene Updater-Exe.

Was dabei kurz als Prozess läuft: `rundll32.exe` (von Microsoft signiert, ohne Fenster, Netz und Autostart) nur, solange ein Update ansteht, und darin wie heute die MOMI-CLI.

## 4. Installation, Rückbau, Selbsttest, Rückfall

**Windows (Mitspielerin):** `Setup.bat` → `Setup.ps1` → `Setup-Shim.ps1 -Action Install` (vorhanden, nie gelaufen; vorher mit `pwsh` parsen):
1. Spiel geschlossen, SHA-256 der `steam_api64.dll` gegen `known-originals.txt`.
2. Smart App Control: `HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy\VerifiedAndReputablePolicyState` (0 aus, 1 Enforce, 2 Evaluation; Beleg Learn, „App Control for Business“). Bei 1 kein Proxy, klare Meldung; bei 2 Warnung. Mit geblocktem Proxy startet das Spiel nicht, weil `steam_api64.dll` statisch importiert wird.
3. Original → `steam_api64_orig.dll`, Proxy kopieren, `Unblock-File`, `MomiMpNet.dll` nach `%LOCALAPPDATA%\MistriaMultiplayer\net\`.
4. Altes Relay abräumen: Autostart-Verknüpfung löschen, laufendes `MomiMpRelay.exe` beenden (vorhanden: `tools/windows/Common.ps1`), Exe löschen.

Der Umstieg von 5.x ist einmal `Setup.bat` von Hand (der 5.x-Installer kennt keinen Proxy). „Dateien überprüfen“ legt das Original zurück: Spiel läuft solo, der Mod sagt „Verbindungsteil fehlt: Koop reparieren doppelklicken“ (`Setup-Shim-Pruefen.bat`). Nach einem Spiel-Update mit neuer `steam_api64.dll` gilt der Nachpatch-Weg aus `PLAN-V6-NETCODE.md` Abschnitt 4. Rückbau: `Uninstall.ps1` legt das Original zurück und löscht Proxy, `net\` und Marker.

**Linux (Host):** Startoption `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<datenordner>/momi/libmpshim.so" %command%`. Die Netzteil-Bibliothek liegt daneben und wird vom Shim nachgeladen, nie vorgeladen (läuft so nie in den Hilfsprozessen der Startkette). Installationsschritt in `tools/`: Dateien kopieren, `systemctl --user disable --now` für den Relay-Dienst, Startoption ausgeben. Rückbau: Startoption leeren.

**Selbsttest:** `shim_state` bekommt `net=<0|Fehlercode|inactive|rollback>`. Der Mod zeigt, wenn `mp_status.json` 10 s nach dem Start fehlt, einmal je Sitzung den Grund aus `shim_state` (`create_notification`, Wortlaut mit `design:ux-copy`). Das ist neben Texten, die das Relay nennen, die einzige GML-Änderung.

## 5. Sicherheit gegenüber dem heutigen Relay

| Punkt | heute | Plan |
|---|---|---|
| Code-Sperre | SRP-6a über Steam, UDP-Verbindungsschlüssel, `HandshakeGuard` | gleicher Code, **gleich** |
| Offene Ports | UDP 7777 am Linux-Host | gleich; Windows-Joiner bindet Port 0. **Gleich** |
| Steam-Sitzungen | nur Freunde | gleich, über den Callback-Ring |
| Nach außen | Partner, Steam, MOMI von GitHub mit SHA aus dem signierten Manifest | gleich; mit ICE aus (falls G4 es verlangt) keine IP an den Partner. **Gleich oder besser** |
| Update | Ed25519, eingebauter Schlüssel, `seq` | gleich, plus Invariante „nur geprüfter Code aus `staged\`“ |
| Feindliche Eingaben | Fehler beendet das Relay | Fehler kann das Spiel beenden. **Schlechter**, gemildert durch speichersicheres C#, Fangnetze, `SetUnhandledExceptionHandler`, Fuzzing von `RelayPacketCodec` und Handshake |
| Codesignatur | Exe unsigniert | Proxy und DLL unsigniert. Smart App Control blockt auch DLLs. **Nicht besser**, bei Enforce härter, darum die Prüfung im Installer. Signieren (Artifact Signing, kostenpflichtig) bleibt eine Entscheidung des Spielers |
| Sentry des Spiels | — | Netzteil-Absturz kann als Spielabsturz an den Hersteller gehen |

## 6. Bewertung

Punkte je Kriterium 0 bis 10, gewichtet (Gewicht × Punkte / 10).

| Kriterium (Gewicht) | A: C-Port | B: NativeAOT | C: Rust |
|---|---|---|---|
| Zuverlässigkeit im Spielprozess (30) | 4 → 12 | 7 → 21 | 7 → 21 |
| Windows und Linux gleichwertig (20) | 8 → 16 | 6 → 12 | 7 → 14 |
| Update ohne Exe gelöst (15) | 6 → 9 | 8 → 12 | 5 → 7,5 |
| Sicherheit gleichwertig (15) | 6 → 9 | 7 → 10,5 | 8 → 12 |
| Aufwand und Wiederverwendung (10) | 2 → 2 | 9 → 9 | 4 → 4 |
| Wartbarkeit nach Spiel-Updates (10) | 4 → 4 | 8 → 8 | 6 → 6 |
| **Summe** | **52** | **72,5** | **64,5** |

Begründung:

- **Zuverlässigkeit.** A: rund 5 000 Zeilen neues C plus 6 000 Zeilen eingebetteter Krypto- und Parsercode, die Fremdeingaben im Spielprozess verarbeiten; jeder Speicherfehler beendet das Spiel. B: getesteter Code (8 627 Zeilen Tests, `wc -l`), speichersicher außer an den Steam-Lesestellen, UDP bleibt als bewährter Weg. Abzug für die fremde Laufzeit im Spiel (TLS, Signale, GC) und ungefangene Ausnahmen, beides Gate G1. C: Rust ist speichersicher, Paniken sind fangbar, und Steam läuft nur im Spielthread. Abzug für den Neubau von rund 6 100 Zeilen mit Verhaltensdrift und für den Wegfall von UDP. B und C liegen gleich; B gewinnt, weil das Risiko von B im Gate messbar ist, die Drift von C erst im Betrieb.
- **Windows/Linux.** A baut beide Ziele mit der vorhandenen clang/lld-Kette unter Linux. C braucht `rustup` und `cargo-xwin` (Downloads), linkt aber in eine Datei je OS. B: NativeAOT kann nicht über OS-Grenzen bauen (Beleg Learn, „Cross-compilation“); der Windows-Build braucht die Windows-VM mit MSVC-Build-Tools, und Windows bekommt zwei Dateien.
- **Update.** B wartet über einen von Microsoft signierten Helfer auf das Spielende und nutzt den vorhandenen Installer unverändert, unabhängig vom Shutdown-Hook. A installiert im Shutdown-Hook und hängt an zwei unbelegten Verhalten. C startet ein verstecktes PowerShell mit `-ExecutionPolicy Bypass`, das B selbst als Schadcode-Muster verwirft.
- **Sicherheit.** C ohne Port und mit Speichersicherheit vorn. B ist exakt der heutige Stand plus Absturzkopplung. A hat eigene C-Parser im Spiel.
- **Aufwand.** A 310 h, C 228 h, B 110 h (Entwurfszahlen); dieser Plan 125 h.
- **Wartbarkeit.** Nach einem Spiel-Update betreffen alle drei denselben Proxy und dieselbe Importliste (`GetNextCallback` kommt in `expected-imports.txt`). B hat danach nur eine Codebasis für Netz-Logik; A und C halten das C#-Relay als Orakel und Notbetrieb daneben, zwei Codebasen driften.

Stichproben an Code und Doku (06.12.2026): Relay 8 271 Zeilen, Callback-IDs 1251/1252/337 und 264 Byte (`SteamFlat.cs:30-32`), Steam-Lock (`SteamworksApi.cs:19`), Grenzen (`RelayLimits.cs`: 2 Spieler, 1 MiB, Stücke 900/1 024 B), `UnsyncedReceiveEvent` (`LiteNetClient.cs:59`), Importliste mit `Shutdown` und `GetNextCallback`, ohne Friends und Messages: **bestätigt**. NativeAOT ohne Entladen und ohne Cross-OS-Bau, SAC-Registry 0/1/2: **bestätigt** (Learn). ILCompiler-Paket fehlt im NuGet-Cache, kein `cargo`/`rustc`, `dotnet` 10 vorhanden: **bestätigt**. Abweichungen: A nennt 3 812 Zeilen C#-Tests, gezählt sind 8 627 (7 619 + 615 + 393). A nennt 24 Steam-Importe der EXE, die Liste hat 26 Einträge einschließlich zweier `SteamGameServer_*`. Lücke in B: kein Shutdown-Hook (hier behoben). Lücke in allen drei: `SetUnhandledExceptionHandler` nicht erwähnt.

## 7. Arbeitspakete, Reihenfolge, Abnahme

Vorher vom Spieler freizugeben (nicht Teil der Stunden): Download des NativeAOT-ILCompiler-Pakets, ein Build-Image oder Sysroot mit glibc ≤ 2.34, MSVC-Build-Tools auf der Windows-VM.

| # | Paket | h | Abnahme |
|---|---|---|---|
| **AP1** | **Gate G1, Linux:** Minimal-Bibliothek (LiteNetLib, BouncyCastle, System.Text.Json mit Quellgenerator) als NativeAOT bauen, vom Shim-Ladethread nach `InitFlat` laden, im Labor nativ und im SLR-4-Container | 8 | (1) `dlopen` ohne Fehler „static TLS block“, nativ und im Container. (2) `objdump -T` höchstens `GLIBC_2.34`, `readelf -d` nur libc/libm/libdl/libpthread. (3) Absichtliche Ausnahme auf Threadpool, Timer und LiteNetLib-Thread: `SetUnhandledExceptionHandler` fängt sie, Spiel läuft. (4) Absichtlicher Spielabsturz landet weiter in `error_log.json`. (5) Bild-Max und Takt-Max im Bereich von Schritt 0, auch mit `GC.Collect` im Sekundentakt. (6) 20-mal Spiel beenden während der Sitzung: kein Absturz beim Prozessende; dabei festhalten, ob `SteamAPI_Shutdown` gerufen wird. (7) Größe und Ladezeit notiert, RSS nach 10 min höchstens 80 MB über dem Lauf ohne Netzteil. **Rot bei (1), (3) oder (6) ohne Abhilfe: Route B stoppen, Route C prüfen** |
| **AP2** | **Gate G2, Steam im Prozess (zwei PCs, echtes Steam):** `GetNextCallback`-Hook mit Ring, Shutdown-Hook mit `steam_mu`, Netzteil ruft 10 min Friends, Rich Presence, Messages aus eigenem Thread, Overlay an | 4 | 1251 und 337 kommen im Ring an, das Spiel bekommt alle Callbacks unverändert, kein Absturz, keine verlorenen Callbacks im Shim-Log, Beenden während laufender Steam-Aufrufe ohne Absturz. **Rot: Ausweichplan aus 1.2 (Steam-Arbeit im Hook auf dem Spielthread), +12 h** |
| **AP3** | **Gate G3, Windows-VM:** Bibliothek auf der VM bauen, im Harness mit `fake_steam.c` per `LoadLibraryExW` laden, UDP-Beitritt zum Linux-Labor, `rundll32 …,MomiApplyUpdate` gegen einen Wegwerf-Spielordner, Defender-Echtzeitschutz an, SAC im Evaluation-Modus mit Audit-Policy (Ereignisse 3076/3077) | 6 | Laden, Beitritt und Helfer-Lauf grün; Defender meldet nichts; die Audit-Ereignisse für Proxy und DLL sind dokumentiert. **Rot bei Defender-Quarantäne: vor dem Bau über Signatur entscheiden** |
| **AP4** | **Projekt teilen (B1):** Bibliotheksprojekt aus denselben Quellen ohne `Program.cs`, `UpdateCli.cs`, `SteamProbe.cs`, `SteamExports.cs`; `JsonSerializerContext` für die vier Reflexionsstellen (`RelayMessages.cs:190`, `Program.cs:303`, `SteamInvite.cs:23`, `UpdateInstaller.cs:72`); `InvariantGlobalization`; Logger ohne `Console` | 10 | `dotnet publish` ohne AOT- und Trim-Warnungen, alle vorhandenen Relay-Tests grün gegen die geteilten Quellen, Relay-Exe baut weiter |
| **AP5** | **`NetHost` (B2):** Exporte `momi_net_start` (und `momi_net_stop` nur für den Harness), Fangnetz an jedem Einstieg, `SetUnhandledExceptionHandler`, `net.crashed`, Neustart-Schleife, nur Modus `auto` | 9 | Einstiegs-Test: jeder Rückruf mit eingespeister Ausnahme, Prozess lebt; dritte Ausnahme in 10 min → `net_stopped` |
| AP6 | Shim Linux (B4 + Shutdown-Hook): Ladethread, `momi_host`, Callback-Ring, `steam_mu`/`steam_dead`, Marker `net.running`/`net.crashed` mit Rückroll, `GetNextCallback` in `expected-imports.txt` | 12 | `make test` grün (glibc, Exporte, Harness-Fälle `real`, `fake`, `marker`, `foreign`, neu `callbacks`, `shutdown`); Ring mit ASan, UBSan, TSan |
| AP7 | Steam im Prozess, C#-Seite (B3): `FromHandle`, keine Init/Pumpe/Shutdown, `cb_take`, `steam_enter/leave` um `_lock`, `GameAlive` → `true` | 6 | Unit-Tests mit Stub-Steam; Harness lädt Shim + Netzteil ohne Spiel |
| AP8 | **Meilenstein M1, Linux-Labor:** zwei Spielkopien, Laborattrappe, UDP und Dateikanal | 8 | SD1 bis SD8 und T5 grün, 60 min Dauerlauf, RSS flach, Marker-Rückroll, altes Relay läuft noch → `old_relay_running`. Danach läuft der Host ohne Relay-Dienst; Windows bleibt beim alten Relay (Mischbetrieb, Draht unverändert) |
| AP9 | Proxy Windows (B5): Ladethread, Ring, Shutdown-Hook, `gen_def.py` mit zwei weiteren Stubs | 8 | Harness auf der VM: Forwarder gehen, Netzteil startet nach `InitFlat`, Shutdown-Hook sperrt Steam |
| AP10 | Build-Kette (B8): Linux mit glibc ≤ 2.34, Windows auf der VM | 6 | reproduzierbarer Bau beider Dateien per Skript, `objdump`-Prüfung im Ablauf |
| AP11 | Installer und Rückbau (B7): SAC-Prüfung, altes Relay abräumen, Linux-Schritt, ICE aus falls G4 es verlangt | 8 | VM: Install, Check, Uninstall, Repair, „Dateien überprüfen“ nachgestellt; Linux: Dienst aus, Startoption ausgegeben |
| AP12 | Update (B6 + Rückfall): rundll32-Export, Breakaway-Versuch, DLL-Tausch mit `.bak`, Bündelpfade, Neustart-Code raus, `Update-Einbauen.bat` | 15 | VM: Journal-Abbruch an jeder Stufe rollt zurück; Signatur-Invariante als Test; Helfer getötet → nächster Start startet ihn neu |
| AP13 | Gate G4 und Abnahme: Firewall-Abfrage mit ICE an/aus (VM), Zwei-PC-Test | 17 | Einladung bei laufendem und geschlossenem Spiel, Beitritt über UDP und über Steam, falscher Code fünfmal → Sperre, Weltkopie, Partnerabsturz mit Bericht, Laptop schlafen lassen, Update `seq+1` Ende zu Ende, keine Firewall-Abfrage, **kein `MomiMpRelay` im Prozessbaum auf beiden Seiten** |
| AP14 | Doku: LIES-MICH, Nachpatch, Anleitung; Mod-Texte mit `design:ux-copy` | 4 | Anleitungen nennen kein Relay mehr |
| | **Summe** | **125** (Spanne 105 bis 150; +12 h bei rotem G2) | |

Reihenfolge: AP1 → AP2 → AP3 (Gates, je mit Abbruchregel) → AP4 → AP5 → AP6 → AP7 → AP8 (M1: Host ohne Exe) → AP9 → AP10 → AP11 → AP12 → AP13 → AP14.

## 8. Die drei größten Risiken

| # | Risiko | Gegenmaßnahme |
|---|---|---|
| 1 | **Absturzkopplung:** Ein Fehler der .NET-Seite beendet das Spiel; ein Fremder am UDP-Port könnte das vor der Anmeldung auslösen | Fangnetze, `SetUnhandledExceptionHandler`, Fuzzing der Eingaben vor der Anmeldung, `net.crashed` mit Rückroll, Schwelle zwei, Abbruchregel in G1 |
| 2 | **Fremde Laufzeit und Steam im Spielprozess:** TLS, Signal-Reihenfolge mit Rust-Engine und Sentry, Steam aus zwei Threads, Abgriff an `GetNextCallback` (bricht bei Spiel-Updates wie die Importliste) | Gates G1/G2 vor jeder Bauarbeit, Laden erst nach `InitFlat` aus eigenem Thread, Ausweichplan Steam im Spielthread, Nachpatch-Prüfung |
| 3 | **Windows-Vertrauen und Build:** SAC blockt unsignierte Proxy-DLL → Spiel startet nicht; Defender kann den rundll32-Helfer melden; NativeAOT baut Windows nur unter Windows | SAC-Prüfung im Installer, Gate G3, `Update-Einbauen.bat`, Build auf der VM; Signatur als offene Kostenentscheidung |

Kleiner: Steam-Anzeige „läuft“, solange der Helfer auf das Spielende wartet (Annahme, nur bei Kindprozess im Job); Mischbetrieb verlangt, dass das Drahtformat bis 6.0.0 eingefroren bleibt; EULA-Punkt aus `PLAN-V6-NETCODE.md` Abschnitt 10 gilt unverändert.

## 9. Belegt, angenommen, offen

- **Belegt:** siehe Stichproben in Abschnitt 6; dazu `SetUnhandledExceptionHandler` ab .NET 10 (Learn).
- **Annahmen:** Steam aus zwei Threads verträglich; GC hält den Spielthread nie an; der Handler greift unter NativeAOT für alle Threads; das Spiel ruft `SteamAPI_Shutdown` beim Beenden oder endet ohne Steam-Aufrufe danach; unbekannte Callback-IDs stören das Spiel nicht; rundll32-Helfer überlebt das Spielende; „Dateien überprüfen“ lässt Zusatzdateien liegen.
- **Offen:** Größe und Ladezeit der Bibliothek, Firewall-Verhalten von Steam-ICE im Spielprozess, Kosten einer Codesignatur, Zeitpunkt, zu dem UDP entfällt.

## 10. Gegenprüfung

Stand 06.12.2026, adversarial, nur Lesen von Plan, Relay-Quellen (`r52b4`), Shim-Quellen und Microsoft Learn. Nichts gebaut, nichts im Spiel geprüft.

**Urteil: trägt mit Änderungen.** Route B bleibt richtig, aber sieben Wege zu Absturz, Hängen oder „Spiel startet nicht“ fehlen in Plan oder Gates, und das Update ohne Exe ist nur auf Windows und nur für die Netz-DLL gelöst.

### 10.1 Absturz- und Hängewege, die der Plan nicht abdeckt

| # | Weg | Warum offen | Änderung |
|---|---|---|---|
| 1 | **Hängen beim Beenden (Windows).** `ExitProcess` beendet erst alle anderen Threads, dann laufen Detach-Routinen. Stirbt ein .NET-Thread, während er `steam_mu` hält, und ruft das Spiel danach `SteamAPI_Shutdown`, wartet der Shutdown-Hook ewig. Abschnitt 1.3 („höchstens ein laufender Steam-Aufruf“) stimmt dann nicht | Annahme, dass der Halter weiterlebt; G1 (6) prüft das Beenden nur unter Linux | `steam_mu` im Shutdown-Hook nur mit Zeitlimit (z. B. 200 ms, danach `steam_dead = 1` ohne Sperre und echtes `Shutdown`), auf Windows `CRITICAL_SECTION` statt SRW-Sperre. Beenden-Test (20× Menü, Alt+F4, Beenden während laufender Steam-Aufrufe) auch auf Windows in G3/AP13 |
| 2 | **Signalreihenfolge Linux.** NativeAOT setzt `NullReferenceException` über `SIGSEGV` um. Steht ein Handler von Rust-Laufzeit oder Sentry vor dem .NET-Handler oder wird er nach dem Laden des Netzteils neu gesetzt, wird ein harmloser Nullzugriff im Netzteil zum Spielabsturz mit Bericht an den Hersteller | Risiko 2 nennt Signale, G1 prüft aber nur Ausnahmen und Spielabstürze, keinen Hardware-Fehler im verwalteten Code | G1 (3) um eine absichtliche `NullReferenceException` und einen `IndexOutOfRange` in einem verwalteten Thread nach 5 min Spiel erweitern; Erwartung: Handler fängt, Spiel läuft, kein Sentry-Ereignis. Windows dasselbe in G3 (vektorisierte Ausnahmebehandlung) |
| 3 | **OpenSSL im Spielprozess (Linux).** `System.Security.Cryptography` (genutzt in `InstanceLock.cs`, `SteamHandshake.cs`, `SteamInvite.cs`, `UpdateTransfer.cs`, `UpdateBundle.cs`, `MomiRunner.cs`) lädt unter Linux `libcrypto` per `dlopen` zur Laufzeit. Das sieht `readelf -d` in G1 (2) nicht, und die Minimal-Bibliothek in AP1 nutzt diese Klassen nicht. Fehlt `libcrypto` im SLR-4-Container, fällt der Handshake aus; ist sie da, bringt sie eigene `atexit`-Aufräumarbeit ins Spiel | Lücke im Gate | Minimal-Bibliothek in AP1 ruft SHA-256, HMAC und den im Handshake benutzten Schlüsselcode; Abnahme: `/proc/<pid>/maps` im Container zeigt, welche `libcrypto` lädt, 20× Beenden ohne Absturz. Ausweg: Hashes auf Linux über BouncyCastle (schon Abhängigkeit) |
| 4 | **`Process` und Signale (Linux).** `System.Diagnostics.Process` richtet in .NET unter Unix eine `SIGCHLD`-Behandlung ein. Im Spielprozess hätte das Netzteil dann Signalhandler, die das Spiel nicht kennt | Abschnitt 2 streicht nur `Console`/`CancelKeyPress` | Linux-Bibliothek ohne `MomiRunner`/`UpdateService`-Prozesspfade (Linux installiert ohnehin nicht selbst); Test: kein `Process`-Typ im AOT-Abbild (`--map`-Datei) |
| 5 | **Smart App Control kippt später.** Laut Learn kann SAC aus der Bewertung in den Erzwingungsmodus wechseln (Toast „enters enforcement mode“). Dann blockt Windows den unsignierten Proxy, und das Spiel startet gar nicht, weil `steam_api64.dll` statisch importiert wird. Dasselbe, wenn Defender den Proxy nach einem Signatur-Update in Quarantäne legt. Kein Marker greift, weil kein Code läuft | Installer prüft nur einmal; „Spiel startet nicht“ fehlt in 1.4 | Bei Wert 2 kein stilles Installieren, sondern eine klare Abfrage mit Hinweis auf das spätere Kippen. In `LIES-MICH` und auf der Fehlerseite der erste Satz: „Spiel startet nicht → Steam, Eigenschaften, Spieldateien überprüfen, dann Koop reparieren“. Zeile in 1.4 ergänzen |
| 6 | **Callback-Pumpe steht.** Ruft das Spiel `GetNextCallback` während Ladebildschirm, Szenenwechsel, Pause oder minimiertem Fenster nicht, kommen 1251/337 verspätet an; Steam-Sitzungsanfragen können verfallen. Kein Absturz, aber stilles Nicht-Verbinden | G2 misst nur 10 min Normalbetrieb | G2 ergänzen: Abstand der Hook-Aufrufe bei Szenenwechsel, Pause, minimiert, Overlay offen; Einladung über das Overlay annehmen, während ein Menü offen ist |
| 7 | **Spiel-Update auf Windows ändert nur die EXE.** Der Nachpatch-Weg prüft dort nur die SHA der `steam_api64.dll`. Ruft eine neue EXE `InitFlat`, `GetNextCallback` oder `Shutdown` nicht mehr, startet das Netzteil nie oder der Shutdown-Hook fehlt (zurück zu Weg 1 ohne Sperre) | Abschnitt 4 verweist nur auf `PLAN-V6-NETCODE.md` Abschnitt 4 | Nachpatch prüft auf Windows auch die Importe der EXE gegen `expected-imports.txt` (das Depot liegt im Labor), nicht nur die DLL-SHA |

Geprüft und **abgedeckt**: „Dateien überprüfen“ und ein Spiel-Update mit neuer `steam_api64.dll` überschreiben den Proxy, das Spiel läuft solo, der Mod meldet es (Abschnitt 4). Der Proxy wird aus allen Exporten des Originals erzeugt (`gen_def.py`), eine neue EXE mit neuem Import bricht den Start also nicht, solange die DLL gleich bleibt. Spielende und Rückkehr ins Hauptmenü beenden das Netzteil nicht. `async void` gibt es im Relay nicht; eigene Threads nur in `InstanceLock.cs:28`.

### 10.2 Ist das Update ohne Exe gelöst?

Teilweise.

- **Gelöst:** Netz-DLL und Mod-Dateien auf Windows, unabhängig vom Shutdown-Hook, mit sichtbarem Rückfall.
- **Nicht gelöst:** Der Proxy ist der C-Teil auf dem Spielthread und damit der absturzträchtigste Code. Er lässt sich nur per `Setup.bat` erneuern. Eine neue Netz-DLL mit neuer ABI legt Koop bis dahin still (`abi_mismatch`). **Änderung:** Das Bündel-Manifest trägt `abi`; `UpdateInstaller` baut ein Bündel nur ein, wenn `abi` zum laufenden Proxy passt, sonst `mp_update.json` = `needs_setup` und Hinweis im Mod.
- **Rückroll bei nativem Ladeabsturz:** Stirbt die neue DLL schon beim Laden, schreibt .NET kein `net.crashed`; heute führt das erst nach zwei Spielabstürzen zu „Netzteil aus“, aber nicht auf `.bak`. **Änderung:** Ein unsauberes `net.running` im ersten Start nach einem Update löst direkt den Rückroll auf `.bak` aus.
- **`rundll32` ist selbst ein Schadcode-Muster.** Ein unsignierter DLL-Export aus `%LOCALAPPDATA%` über `rundll32.exe` ist eine bekannte Missbrauchstechnik, gleiche Klasse wie das verworfene versteckte PowerShell. Die Begründung in Abschnitt 3.6 trägt so nicht. **Änderung:** G3 prüft das mit Defender-Cloudschutz und Verhaltensüberwachung an. Bei Meldung wird `Update-Einbauen.bat` der Standardweg und `rundll32` entfällt.
- **Wettlauf beim Spielstart:** Gelingt `CREATE_BREAKAWAY_FROM_JOB`, lässt Steam einen neuen Spielstart zu, während MOMI noch `data.win` patcht. **Änderung:** AP12 testet „Spiel starten während des Einbaus“; der Installer muss den Start erkennen und abbrechen oder warten.
- Linux bleibt Handbetrieb wie heute (in Ordnung, Host ist der Herausgeber).

### 10.3 Ist die Sicherheit gleichwertig?

Nicht ganz; Abschnitt 5 nennt die Absturzkopplung, es fehlen zwei Punkte:
- **Speicherabbilder an den Hersteller:** Ein Spielabsturz, auch ein fremder, schickt über Sentry Speicher des Spielprozesses an den Hersteller. Darin liegen jetzt Sitzungsschlüssel, Beitrittscode und Steam-ID des Partners. Heute liegt das in einem getrennten Prozess. **Schlechter.** Gegenmittel: Geheimnisse nur kurz im Speicher halten, Beitrittscode nach dem Handshake überschreiben; im Plan als bewusstes Restrisiko führen.
- **Globale Steam-Einstellungen:** `SteamworksApi` setzt Senderaten mit `ScopeGlobal`; im Prozess gilt das für das ganze Spiel. Heute harmlos, weil das Spiel keinen Zugriff auf `SteamNetworkingSockets` holt. Beim Nachpatch beobachten, falls das Spiel eines Tages eigenes Steam-Netzwerk nutzt.

### 10.4 Stimmen die Belege?

Stichproben bestätigt: 8 271 Relay-Zeilen; `SteamFlat.cs:30-32` (1251, 1252, 337, 264 Byte); `SteamworksApi.cs:19`; `LiteNetClient.cs:59` und `:69`; `shim.c:43` (`is_game`); Relay nutzt die AppID des Spiels (`SteamSetup.cs:6`), Mischbetrieb über Steam passt also. SAC-Werte 0/1/2 und Ereignisse 3076/3077 bestätigt (Learn).

Ungenau:
1. Abschnitt 1.2 zählt die Steam-Nutzung des Spiels unvollständig auf. `expected-imports.txt` enthält auch `ISteamNetworkingSockets_CloseConnection`/`CloseListenSocket` und `ManualDispatch_GetAPICallResult`. Das Spiel verarbeitet also Call-Results; die Regel „keine `SteamAPICall_t`“ ist darum Pflicht, nicht nur Vorsicht.
2. Die Firewall-Aussage „Abfrage erst bei UDP-`bind()` mit Port ungleich 0“ stammt aus dem Learn-Artikel „Windows Firewall for Game Developers“ aus der Zeit von XP SP2. Auf Windows 11 ist sie erst durch G4 belegt.

### 10.5 Fehlt eine Relay-Funktion?

- **Sofortiger Absturzbericht an den Partner fehlt.** Heute überlebt das Relay den Spielabsturz und schickt `error_log.json` noch in der laufenden Sitzung (`CrashReporter`). Im Prozess sieht der Partner nur einen Verbindungsabbruch. Der Bericht kommt erst, wenn beide wieder verbunden sind. Diesen Verlust im Plan als Verhaltensänderung führen und den Mod-Text bei Verbindungsabbruch anpassen.
- Sonst ist alles abgebildet: `Configuration/` (Sperre, Verzeichnisse), `Status/`, `Snapshots/`, `FileSystem/`, `Steam/`, `Update/`, `Crash/`, `Modes/` (nur `auto`).

### 10.6 Nötige Änderungen, kurz

1. Shutdown-Hook: Sperre mit Zeitlimit, auf Windows `CRITICAL_SECTION`; Beenden-Tests auch auf Windows.
2. G1/G3: Hardware-Ausnahmen (Nullzugriff) im verwalteten Code, kein Sentry-Ereignis.
3. AP1: Krypto-Klassen in die Minimal-Bibliothek, `libcrypto` im Container nachweisen oder BouncyCastle nehmen.
4. Linux-Bibliothek ohne `Process`.
5. SAC Wert 2 nicht still installieren; „Spiel startet nicht“ in 1.4 und in die Anleitung.
6. G2: Pumpenabstände bei Szenenwechsel, Pause, minimiert, Overlay.
7. Nachpatch Windows: EXE-Importe prüfen.
8. Update: `abi` im Manifest, Rückroll bei Ladeabsturz nach Update, `rundll32` in G3 gegen Defender-Verhalten, Start-während-Einbau-Test.
9. Sicherheit: Sentry-Speicherabbild als Restrisiko, Geheimnisse kurz halten.
10. Verlust des Sofort-Absturzberichts dokumentieren.

Geschätzter Mehraufwand: 8 bis 12 h (Schätzung), vor allem in AP1, AP2, AP3 und AP12.
