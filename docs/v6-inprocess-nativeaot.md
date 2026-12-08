# v6 Route B: das Relay als NativeAOT-Bibliothek im Spielprozess

Stand: 06.12.2026, Entwurf, nichts davon gebaut oder im Spiel geprüft. Grundlage: Relay-Quelle der Beta-4-Linie (`relay/MistriaTogether.Relay`, 8 271 Zeilen, `wc -l`), Shim-Code und Plan auf `feat/v6-shim` (`native/`, `docs/PLAN-V6-NETCODE.md`), `docs/PLAN-AUTOUPDATE.md`, Dateiliste der lokalen Steam Linux Runtime 4 (nur gelesen), Microsoft Learn (abgerufen 06.12.2026). Marken: **(Beleg)** mit Quelle, **(Annahme)** ungeprüft, **(Schätzung)** Zahl ohne Messung. Relay-Pfade sind relativ zu `relay/MistriaTogether.Relay/`, Shim-Pfade relativ zu `native/`.

## 0. Kurz gesagt

1. Der heutige C#-Code des Relays wird ein zweites Mal gebaut: als .NET-NativeAOT-Bibliothek (`NativeLib=Shared`, Datei `libmomimpnet.so` bzw. `MomiMpNet.dll`) mit zwei `UnmanagedCallersOnly`-Exporten. Der vorhandene C-Shim (Linux `LD_PRELOAD`, Windows Proxy-`steam_api64.dll`) lädt sie im Spielprozess, aus einem eigenen Thread, sobald das Spiel `SteamAPI_InitFlat` aufgerufen hat. Eine Relay-Exe gibt es für Spielerinnen nicht mehr.
2. **Der Dateikanal bleibt in Stufe 1 unverändert** (`out.json`, `remote.json`, `mp_control.json`, `mp_status.json`, Snapshots). Das GML des Mods ändert sich dafür nicht. Begründung: Schritt 0 hat gemessen, dass der Dateikanal auf Linux 27 bis 108 µs je Takt kostet (PLAN-V6-NETCODE.md:199-240, Beleg), und Geschwindigkeit ist laut Entscheidung des Spielers nicht das Kriterium. Der `mp|io`-Kanal über `SetAchievement` und den Env-Slot wird für Route B **nicht gebraucht**; er bleibt Laborstand und kommt nur, wenn eine Windows-Messung mit Defender ihn verlangt (Regel aus PLAN-V6-NETCODE.md:240).
3. Der Spielthread betritt nie verwalteten Code. Die Speicherbereinigung und alle .NET-Threads laufen neben dem Spiel und können es nicht anhalten.
4. Der Preis: Ein Absturz der .NET-Seite, den der Code nicht fängt, beendet das Spiel. Heute bricht dann nur die Verbindung ab. Das ist der Kern von Risiko 1 (Abschnitt 7).
5. Smart App Control blockt nicht signierte DLLs genauso wie nicht signierte Exes (Microsoft Learn, Abschnitt 5). Wenn die Exe wegfällt, verschwinden Firewall-Abfrage, Autostart, doppelte Relays und der Exe-Tausch. **SmartScreen/Smart App Control sind damit nicht gelöst.**
6. Ehrliches Urteil: Von allen Wegen, die das Relay in den Prozess holen, verwendet B den meisten Code wieder (etwa 88 % der Relay-Zeilen unverändert, Abschnitt 6). Dafür lädt sie eine fremde Laufzeit von geschätzt 10 bis 20 MB ins Spiel, braucht für den Windows-Build einen Windows-Rechner und koppelt Abstürze an das Spiel. Ich empfehle B **nur unter einer Bedingung**: Das Gate B0 (Abschnitt 6) muss grün sein. Ist es rot, ist B schlechter als ein schlanker Netzteil in C oder Rust, der allerdings SRP, Zuverlässigkeit, Snapshots und Update neu schreiben müsste.

## 1. Architektur im Prozess

### Bausteine

| Teil | Sprache, Datei | läuft wo | neu oder vorhanden |
|---|---|---|---|
| Shim Linux | C, `shim-spike/shim.c` → produktiv `libmpshim.so` | per `LD_PRELOAD`, Abfangen von `SteamAPI_InitFlat` (Beleg: shim.c:132-144) | vorhanden, erweitert |
| Proxy Windows | C, `shim-windows/steam_api64_proxy.c` | als `steam_api64.dll` im Spielordner, Original `steam_api64_orig.dll`, `InitFlat` schon als Stub (Beleg: steam_api64_proxy.c:1-9, 149) | vorhanden, erweitert |
| Netzteil | C#, NativeAOT-Bibliothek `libmomimpnet.so` / `MomiMpNet.dll` | Linux `$HOME/.local/share/momi/`, Windows `%LOCALAPPDATA%\MistriaMultiplayer\net\` (außerhalb des Spielordners, „Dateien überprüfen“ berührt sie nicht) | heutiger Relay-Code, neues Projekt |
| Entwicklerwerkzeug | C#, `mt-relay` als Exe | nur beim Host/Herausgeber: `update-keygen/pack/verify`, `steam-probe`, `steam-exports`, Handbetrieb `host`/`join` | vorhanden, wird nicht mehr ausgeliefert |

Beide Projekte bauen aus denselben Quelldateien. Das Bibliotheksprojekt lässt `Program.cs`, `UpdateCli.cs`, `SteamProbe.cs` und `SteamExports.cs` weg und bringt eine neue Datei `NetHost.cs` mit (Abschnitt 6).

### Threads

| Thread | Herkunft | darf | darf nicht |
|---|---|---|---|
| Spielthread (Rust, GML-VM) | Spiel | `InitFlat` im Shim, `ManualDispatch_GetNextCallback` im Shim (Kopie dreier Callback-Arten in einen C-Ring), Dateien lesen/schreiben wie heute | verwalteten Code betreten, auf einen Lock der .NET-Seite warten |
| Ladethread | Shim, `pthread_create` / `CreateThread`, einmal | `dlopen`/`LoadLibraryExW`, `momi_net_start` rufen, danach enden | länger als den Start leben |
| Netzteil-Hauptschleife | .NET, im Start angelegt | `AutoRelay.RunAsync` wie heute (Program.cs:171-188) | — |
| Threadpool, Timer, FileSystemWatcher, LiteNetLib-Empfang, Instanz-Lock-Halter, Finalizer | .NET bzw. LiteNetLib | wie heute im Relay | eine Ausnahme ungefangen nach außen lassen |

Zahl der Threads im Lauf: etwa 8 bis 12 (Schätzung). GC-Einstellung im Bibliotheksprojekt: `ServerGarbageCollector=false`, `ConcurrentGarbageCollection=false`, also Workstation-GC ohne Hintergrund-GC-Thread. Eine Pause der Speicherbereinigung hält nur Threads an, die beim .NET-Laufzeitsystem angemeldet sind (Annahme, Verhalten der CoreCLR/NativeAOT-Suspendierung). Der Spielthread ist dort nie angemeldet, weil kein Export aus dem Spielthread aufgerufen wird. Darum gilt die Regel: **Kein `UnmanagedCallersOnly`-Export wird je vom Spielthread gerufen.** Alles, was der Spielthread an die .NET-Seite übergibt, geht über einen C-Ring unter Mutex. Die .NET-Seite holt dort per Funktionszeiger ab. Ein Aufruf von verwaltetem Code in nativen Code schaltet den Thread in den präemptiven Modus, die GC wartet darauf nicht. Den Ring-Typ gibt es schon, er ist mit TSan geprüft (Beleg: channel.h:71-74, PLAN-V6-NETCODE.md:86).

### Wie der Netzteil läuft, ohne das Spiel zu blockieren

- Start: Das Spiel ruft `SteamAPI_InitFlat`. Der Shim reicht den Aufruf durch, merkt sich das Ergebnis und prüft, dass er im Spielprozess läuft (`is_game`, Beleg: shim.c:43, 137). Dann legt er den Ladethread an und kehrt sofort zurück. Das Spiel wartet also nicht auf `dlopen` und den Start der Laufzeit. Den Auslöser setze ich bewusst an `InitFlat` und nicht an den ersten `mp|`-Aufruf. Das Spiel ruft `InitFlat` auch ohne laufendes Steam (Beleg P0.5: „InitFlat → 1“, PLAN-V6-NETCODE.md:88), danach aber nie wieder ein Steam-Builtin. So läuft der UDP-Weg weiterhin ohne Steam, wie heute.
- `momi_net_start(const momi_host*)` bekommt einen Zeiger auf eine C-Struktur: ABI-Version, Rückgabe von `InitFlat`, Handle der echten Steam-Bibliothek (Linux `dlopen("libsteam_api.so", RTLD_NOLOAD)`, Windows das schon geladene `g_orig`), Funktionszeiger `cb_take` (Callback-Ring), `log` und den Pfad der Bibliothek. Die Funktion legt den Hauptschleifen-Thread an und kehrt in Millisekunden zurück (Schätzung). Rückgabe 0 = läuft, sonst Fehlercode; der Shim schreibt ihn ins `shim_state`.
- Takt: Es gibt keinen Takt vom Spiel. Der Netzteil wartet wie heute auf `out.json` (FileSystemWatcher, Netz alle 50/100 ms, Beleg: OutFileWatcher.cs:12-15) und schreibt `remote.json`. Das ist genau das heutige Verhalten, nur im selben Prozess.
- Stopp: Es gibt kein Entladen. Microsoft: „Unloading Native AOT libraries (via dlclose or FreeLibrary …) is not supported“ (Learn, „Building native libraries“, Beleg). Beim Spielende enden die Threads mit dem Prozess. Rich Presence muss nicht mehr eigens gelöscht werden. Heute löscht das Relay sie, weil es das Spiel überlebt (Beleg: SteamworksApi.cs:307-318); mit dem Spiel endet die Steam-Sitzung der App (Annahme: Steam löscht Rich Presence beim App-Ende). `remote.json` löscht `AutoRelay` beim nächsten Start (Beleg: AutoRelay.cs:70). Einen Export `momi_net_stop` gibt es nur für den Test-Harness.
- Neustart im Lauf: Nur innerhalb von .NET. Die Hauptschleife fängt jede Ausnahme, wartet 5 s und startet `AutoRelay` neu, höchstens 3 Mal in 10 Minuten; danach Status `error`/`net_stopped` in `mp_status.json` (Schätzung der Grenzen). Die Bibliothek neu zu laden geht nicht (siehe Stopp).

### Was beim Absturz des Netzteils passiert

| Fall | Folge | Gegenmittel |
|---|---|---|
| Ausnahme in einer Task (`async`-Code) | wird beobachtet bzw. verworfen, Spiel läuft | heutiges Verhalten |
| Ausnahme in einem Thread-, Timer-, Watcher- oder LiteNetLib-Rückruf, ungefangen | **Prozessende = Spielende** (NativeAOT beendet bei unbehandelter Ausnahme den Prozess; heute hängt nur ein Logger dran, Program.cs:22-26) | Fangnetz an jedem Einstieg (Liste in Abschnitt 2), Test „keine Ausnahme verlässt einen Einstieg“, Absturzdatei `net.crashed` |
| Ausnahme in einem Export | Prozessende (Learn: eine Ausnahme, die aus einem `UnmanagedCallersOnly`-Einstieg entweicht, beendet den Prozess per Fail-Fast, Beleg „Native AOT rejects non-blittable …“) | jeder Export `try { … } catch { return Fehlercode; }`, nur blitbare Typen (`int`, Zeiger) |
| Stack Overflow, Out-of-Memory in der Laufzeit, Fehler in der Laufzeit selbst, Zugriffsfehler in `unsafe`-Code (SteamFlat) | Prozessende, nicht fangbar | `unsafe` nur in den vorhandenen, begrenzten Steam-Lesestellen (SteamworksApi.cs:219-305), JSON-Tiefe begrenzt (System.Text.Json Standard 64), Grenzen aus `RelayLimits` |
| Nächster Start nach einem Absturz | | Der `UnhandledException`-Handler schreibt vor dem Ende `momi_mp/net.crashed` (Typ, Stack). Findet der Shim beim Start `net.crashed`, rollt er auf `MomiMpNet.bak` zurück, wenn es sie gibt; sonst lädt er nichts, und das Spiel läuft solo. Nur „Prüfen“ hebt das auf (Linux `make shim-reset`, Windows `Setup-Shim-Pruefen.bat`). Ohne `net.crashed`, aber nach zwei unsauberen Spielenden in Folge (Marker `net.running` wird beim normalen Ende gelöscht: Linux Destruktor, Windows `DLL_PROCESS_DETACH`) gilt dasselbe. Mit nur einem unsauberen Ende geht man von einem Spielabsturz aus, der Netzteil bleibt an. |

Einen Rückfall „Dateikanal mit Relay-Exe“ gibt es in Route B nicht mehr. Ist der Netzteil aus, ist Multiplayer aus. Das Spiel läuft solo weiter, und der Mod meldet es über das vorhandene `mp_status.json`.

## 2. Je Relay-Funktion: übernehmen, ersetzen, streichen

| Funktion (Dateien, Zeilen) | Route B | Grund |
|---|---|---|
| UDP-Netz, Handshake, Code-Sperre (`Networking/` 1 135, darin `HandshakeGuard.cs` 145, `RelayListener.cs` 325; LiteNetLib 2.0) | **übernehmen**, Code unverändert | Speicher- und Zustandslogik ohne OS-Bezug. Einziger Punkt: Rückrufe auf Fremdthreads. `LiteNetClient` nutzt `UnsyncedReceiveEvent = true` (LiteNetClient.cs:59), dort läuft `RelayListener`-Code auf dem Empfangsthread von LiteNetLib. Jeder solche Rückruf bekommt ein `catch (Exception)` mit Log. Ob LiteNetLib Ausnahmen aus Benutzer-Rückrufen selbst fängt, ist unbelegt (Annahme: nein). |
| Steam-Weg (`Steam/` 2 502) | **übernehmen und anpassen** | siehe nächster Absatz |
| Steam-Einladung (`SteamInviteListener.cs`, `SteamInviteHost.cs`, `SteamInvite.cs`) | **übernehmen** | Der Klick „Spiel beitreten“ kommt als Callback 337 (Beleg: SteamFlat.cs:32) über die Pipe des Spiels, im Shim abgezweigt. Start über eine Einladung bei geschlossenem Spiel: `GetLaunchCommandLine` (SteamworksApi.cs:190-197) beim Netzteil-Start lesen, wie heute. |
| Weltkopie (`Snapshots/` 193) | **übernehmen**, unverändert | Dateien und Relay-Chunks wie heute |
| Präsenz/Status (`Status/StatusReporter.cs` 64) | **übernehmen**, unverändert | `mp_status.json` bleibt die Rückmeldung an den Mod |
| Absturzberichte (`Crash/` 354) | **übernehmen**, eine Ergänzung | Der Reporter ist schon für Neustarts gebaut: Er merkt sich gesendete und offene Berichte über Dateien (CrashReporter.cs:7-12, 116-131). Stürzt das Spiel ab, stirbt der Netzteil mit; beim nächsten Start findet er das neue `error_log.json` und sendet es, sobald die Sitzung steht. Neu: `net.crashed` als zweite Quelle (rund 20 Zeilen). |
| Modi `auto/host/join` (`Modes/` 803, Program.cs:186-192) | **auto übernehmen**, `host`/`join` und CLI **streichen** aus der Bibliothek | Im Spiel steuert ohnehin `mp_control.json` den Modus `auto`. Handbetrieb, `steam-probe` und `steam-exports` bleiben im Entwicklerwerkzeug. |
| Dateikanal (`FileSystem/` 183, `OutFileWatcher`, `RelayFileStore`) | **übernehmen**, unverändert | siehe Abschnitt 0, Punkt 2. `RelayFileStore` nimmt die Prozess-Startzeit als Grenze für veraltete Tempdateien (RelayFileStore.cs:10). Im Spielprozess ist das der Spielstart, das passt weiterhin. |
| Instanz-Sperre (`InstanceLock.cs`, benanntes Mutex, Zeile 24) | **übernehmen** | Sie ist der Schutz gegen doppelte Netzteile: Läuft noch ein altes Relay, bleibt der Netzteil aus und meldet `old_relay_running`. Auf Linux ist offen, ob das Mutex über die Containergrenze von pressure-vessel wirkt (Annahme: `/tmp` geteilt). Deshalb schaltet der Linux-Installer den systemd-Dienst ab (Abschnitt 4). |
| `SteamSetup.GameAlive` (SteamSetup.cs:14-16), Gnadenfrist in `SteamRuntime` (SteamRuntime.cs:220-244) | **ersetzen** durch `() => true` | Im Spielprozess lebt das Spiel, solange der Code läuft. Damit fällt auch der Grund weg, Steam nach dem Spiel freizugeben. |
| Logger (`RelayLogger.cs:16-17` schreibt auf `Console`) | **ersetzen**: nur `relay.log` (später `net.log`) | Unter Linux kann `Console` die Terminal- und Signalbehandlung von .NET einrichten (Annahme, `System.Native`). Im Spielprozess soll .NET keine Signale ändern, die das nicht unbedingt brauchen. Weg kommen auch `Console.CancelKeyPress` (Program.cs:123) und jedes `Process` außerhalb des Updates. |
| Update-Dienst (`Update/` 2 106) | **teils übernehmen, teils ersetzen** | Abschnitt 3 |
| Neustart nach Update (Program.cs:223-293, `UpdateRestart`) | **streichen** | Eine Exe tauscht sich nicht mehr selbst aus. Getauscht wird eine DLL bei geschlossenem Spiel, Abschnitt 3. |

### Steam im Prozess: kann der Netzteil die Steam-Schnittstellen des Spiels selbst nutzen?

Ja. Er darf aber nichts tun, was dem Spiel gehört.

- **Heute** startet das Relay in seinem eigenen Prozess eine zweite Steam-Sitzung derselben App: `SetAppId`, `SteamAPI_InitFlat`, `ManualDispatch_Init`, eigene Callback-Pumpe, beim Ende `SteamAPI_Shutdown` (Beleg: SteamworksApi.cs:65-86, 244-278, 307-318; SteamLibrary.cs:349-361).
- **Im Spielprozess** ist Steam schon initialisiert, und das Spiel nutzt dieselbe Pipe mit Manual Dispatch (`ManualDispatch_GetNextCallback` hat zwei Aufrufstellen, Beleg: PLAN-V6-NETCODE.md:16). Deshalb gilt:
  1. **Kein** `InitFlat`, kein `ManualDispatch_Init`, kein `Shutdown`, kein `RunFrame`, kein `GetNextCallback` aus dem Netzteil. Bei zwei Pumpen auf einer Pipe würde jede der anderen Callbacks wegnehmen.
  2. Funktionszeiger holt der Netzteil aus dem Handle der echten Bibliothek, den der Shim übergibt. Dafür kommt eine neue Fabrik `SteamFlat.FromHandle(IntPtr)` dazu; der Konstruktor nimmt schon ein Handle (SteamFlat.cs:72-117). Auch Exporte, die das Spiel selbst nicht importiert (ISteamFriends, ISteamNetworkingMessages), sind in der Bibliothek vorhanden: Das Relay bindet genau diese Namen heute aus der Spiel-Bibliothek (Beleg: SteamFlat.cs:82-107; `steam-exports` prüft sie).
  3. Der Shim fängt `SteamAPI_ManualDispatch_GetNextCallback` ab: Linux als dritter Export des Preloads, Windows als Stub statt Forwarder (`gen_def.py` nimmt den Namen aus der Forwarder-Liste). Gibt das Original true zurück und ist die Id 1251, 1252 oder 337 (SteamFlat.cs:30-32), kopiert der Shim Id, Größe und höchstens 264 Byte Nutzlast in einen festen Ring mit 16 Plätzen. Das Original bekommt das Spiel unverändert. Ein eigener kleiner Ring ist nötig, weil `mp_chan_put_in` NUL-Bytes ablehnt (channel.h:72). Der Netzteil holt per `cb_take` ab und verarbeitet die Einträge wie heute in `RunCallbacks` (SteamworksApi.cs:244-278): Freunde annehmen, Fehler loggen, Beitrittsklick weitergeben. `AcceptSessionWithUser` braucht nur die kopierte Identität (136 Byte).
  4. Nachrichten (`ReceiveMessagesOnChannel`, `SendMessageToUser`) holt der Netzteil wie heute selbst ab; dafür braucht es keine Callbacks.
- **Gleichzeitige Aufrufe:** Spielthread und Netzteil rufen Steam aus verschiedenen Threads. Das Relay serialisiert nur seine eigenen Aufrufe (SteamworksApi.cs:19-20). **Annahme:** Die Steam-Flat-API verträgt Aufrufe aus mehreren Threads außer beim Callback-Dispatch (ISteamNetworkingMessages hat einen eigenen Lock). Ich habe keine Valve-Quelle dafür gelesen. B0 prüft das mit einem Stresstest.
- Zusätzlicher Gewinn: Steam zeigt „spielt Fields of Mistria“ genau so lange, wie das Spiel läuft. Die zweite Steam-Sitzung entfällt, und `SteamRuntime` schrumpft auf „liefere die Schnittstelle oder sage, warum nicht“.

## 3. Automatisches Update ohne dauerhaft laufende Exe

Heute (Windows): Das Relay lädt das signierte Bündel über die Verbindung, wartet bis das Spiel 20 s zu ist, tauscht den Mod-Ordner, lässt MOMI laufen und tauscht dann die eigene Exe mit Neustart und `restart_ok` (Beleg: PLAN-AUTOUPDATE.md:13, 177-208; Program.cs:236-293). Linux installiert nicht selbst (Program.cs:239-243).

Route B:

1. **Laden und Prüfen im Spiel**: unverändert. `UpdateTransfer`, `UpdateBundle` (Ed25519 über BouncyCastle, SHA-256 je Datei, Beleg: UpdateBundle.cs:24-25, 266) und `UpdateStore` laufen im Netzteil. Ein Bündel landet nur nach bestandener Signaturprüfung in `update\staged\`.
2. **Neue Pfade im Bündel**: Die erlaubte Liste ersetzt `relay/mt-relay.exe` durch `net/MomiMpNet.dll` (PLAN-AUTOUPDATE.md:114). Den Proxy tauscht das automatische Update nicht; den ändert nur `Setup.bat`. Er ist klein und hängt nur an der ABI-Version in `momi_host`. Ändert sie sich, lehnt die neue DLL den Start ab und meldet `abi_mismatch`.
3. **Installation bei geschlossenem Spiel, mit einem kurzen Prozess**: Ist ein geprüftes Bündel bereit, startet der Netzteil einmal
   `%SystemRoot%\System32\rundll32.exe "<update\staged\…\net\MomiMpNet.dll>",MomiApplyUpdate <SpielPid>`
   mit `CREATE_NO_WINDOW` und absolutem Pfad. `MomiApplyUpdate` ist ein dritter Export mit der rundll32-Signatur `void (HWND, HINSTANCE, LPSTR, int)` (Muster: Learn, `PassportWizardRunDll`, „function definition … is only a standard prototype for all functions that you can call using Rundll32“). Er führt die vorhandene Installationslogik aus: `UpdateService` wartet auf das geschlossene Spiel (`GameProbe`), danach laufen `UpdateInstaller` mit Journal, MOMI-Lauf und Rückweg R (PLAN-AUTOUPDATE.md:181-198). Statt der Exe tauscht er `MomiMpNet.dll` (das alte Exemplar wird `MomiMpNet.bak`), danach endet rundll32. Was dabei als Prozess läuft: `rundll32.exe` (signiert von Microsoft), nur solange ein Update ansteht, ohne Fenster, ohne Netz, ohne Autostart; dazu wie heute die MOMI-CLI-Exe während der Installation.
   - Weil rundll32 die **neue, schon geprüfte** DLL lädt, testet sich das Update selbst: Startet die neue DLL auf diesem Rechner nicht, startet auch die Installation nicht, und die alte bleibt. Code aus `staged\` wird nur ausgeführt, wenn die Signatur vorher geprüft wurde; das ist eine Invariante mit eigenem Test.
   - Der `restart_ok`-Tanz entfällt. Die Abnahme der neuen Version übernimmt der Shim beim nächsten Spielstart: kein `net.crashed`, sonst Rückroll auf `.bak` (Abschnitt 1).
   - **Annahme mit Labortest:** Steam rechnet Kindprozesse des Spiels zur laufenden App. Dann zeigt Steam „Läuft“, solange rundll32 auf das Spielende wartet oder installiert. Während MOMI läuft ist das sogar erwünscht, weil die Spielerin dann nicht neu starten kann. Tötet Steam beim Spielende den ganzen Prozessbaum (Job-Objekt), muss der Start mit `CREATE_BREAKAWAY_FROM_JOB` erfolgen oder fällt aus. In dem Fall installiert sie wie heute von Hand mit `Setup.bat`.
4. **Linux**: wie heute keine Selbstinstallation. Der Host baut selbst; ein Linux-Mitspieler ist nicht vorgesehen.
5. Verworfen: Installieren beim nächsten Spielstart durch den Shim (MOMI muss vor dem Laden der Spieldaten laufen, und ob `InitFlat` davor kommt, ist unbelegt). Ein PowerShell-Skript mit `-ExecutionPolicy Bypass -WindowStyle Hidden` (gängiges Schadcode-Muster, und `UpdateInstaller` mit 456 Zeilen müsste neu geschrieben werden). Eine eigene Updater-Exe (wieder eine Exe).

## 4. Installation, Rückbau, Selbsttest, Rückfall

### Windows (Mitspielerin)

- `Setup.bat` → `Setup.ps1` → `Setup-Shim.ps1 -Action Install` (vorhanden geplant, PLAN-V6-NETCODE.md:172):
  1. Prüft, ob das Spiel zu ist, und liest den SHA-256 der `steam_api64.dll` gegen `known-originals.txt`.
  2. Prüft **Smart App Control**: Registry `HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy\VerifiedAndReputablePolicyState`, Wert 1 = erzwungen (Learn, „App Control and Smart App Control“). Bei 1 installiert es **keinen** Proxy und erklärt den Grund. Mit geblocktem Proxy würde das Spiel gar nicht starten.
  3. Benennt das Original in `steam_api64_orig.dll` um, kopiert den Proxy, ruft `Unblock-File` auf und kopiert `MomiMpNet.dll` nach `%LOCALAPPDATA%\MistriaMultiplayer\net\`.
  4. **Abräumen des alten Relays**: Autostart-Verknüpfung löschen, laufendes `mt-relay.exe` über seine Prozess-Id beenden, alte Exe löschen. Das verhindert doppelte Netzteile; die Instanz-Sperre bleibt als zweite Absicherung.
- Der Proxy lädt die DLL mit `LoadLibraryExW(<absoluter Pfad>, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32)`, nie über die Suchreihenfolge und nie in `DllMain` (Learn, „Dynamic-Link Library Entry-Point Function“: LoadLibrary aus DllMain ist verboten; der Proxy hält das schon so, steam_api64_proxy.c:4).
- „Dateien überprüfen“ stellt die Original-`steam_api64.dll` wieder her. Das ist wahrscheinlich, eine Quelle für genau diesen Fall fehlt (PLAN-V6-NETCODE.md:67). `steam_api64_orig.dll` und der Netzteil-Ordner bleiben liegen. Dann fehlt der Proxy, das Spiel läuft solo, der Mod meldet „Multiplayer aus“, und `Setup-Shim-Pruefen.bat` stellt den Zustand wieder her.
- Rückbau: `Uninstall.ps1 -Action Uninstall` legt das Original zurück, löscht Proxy, `net\` und die Marker. Notweg ohne Skript: Steam, Eigenschaften, Spieldateien überprüfen.
- Firewall: Eine Abfrage kommt nur, wenn ein Prozess auf einem Port lauscht. Die Mitspielerin tritt bei; beim Steam-Weg öffnet LiteNetLib keinen Socket (der Client-Transport ist Steam, Program.cs:149-153). **Annahme:** Steams Relay-Netz (SDR) löst keine Abfrage aus. Beim Beitritt per UDP bindet LiteNetLib einen Socket, und eine Abfrage würde dann für `FieldsOfMistria.exe` erscheinen statt für das Relay.

### Linux (Host)

- Startoption wie im Plan (PLAN-V6-NETCODE.md:60), unverändert: `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}$HOME/.local/share/momi/libmpshim.so" %command%`. Die Netzteil-Bibliothek liegt daneben und wird **nicht** vorgeladen, sondern vom Shim per `dlopen` im Spielprozess nachgeladen. So läuft sie nie in den Hilfsprozessen der Kette (Lazy-Regel, PLAN-V6-NETCODE.md:90). Der Ordner wird über `--ld-preloads` in den Container exportiert, weil der Shim aus demselben Ordner kommt (Beleg P0.1b, PLAN-V6-NETCODE.md:62).
- Installationsskript (`tools/`, neu, klein): Dateien kopieren, `systemctl --user disable --now` für den alten Relay-Dienst, Startoption ausgeben (Steam lässt sie sich nicht sicher von außen setzen).
- Rückbau: Startoption löschen, Ordner löschen.

### Selbsttest und Rückfall (beide OS)

- Shim: Er schreibt wie heute `momi_mp/shim_state` (shim.c:137-142) und ergänzt `net=<0|Fehlercode|inactive|rollback>`.
- Netzteil: Er schreibt wie heute `mp_status.json`. Neu sind die Felder `host: "inproc"`, die `version` der DLL und ein `reason` (`old_relay_running`, `abi_mismatch`, `steam_off`).
- Mod: Er liest wie heute `mp_status.json`. Fehlt die Datei 10 s nach dem Spielstart, zeigt er einmal je Sitzung eine `create_notification` mit dem Grund aus `shim_state`, Wortlaut mit `design:ux-copy`. Das ist die einzige GML-Änderung in Stufe 1, außer Texten, die heute das Relay erwähnen.
- Rückfall: `net.crashed` → `.bak`, sonst aus, wie in Abschnitt 1. Ein stiller Wechsel auf eine Exe ist nicht vorgesehen.

## 5. Sicherheit gleichwertig zum heutigen Relay

| Punkt | heute | Route B |
|---|---|---|
| Code-Sperre, Rate, Aussperren | `HandshakeGuard` (HandshakeGuard.cs:15-36), SRP-6a über Steam, Schlüsselprüfung am UDP-Port | gleicher Code |
| Offene Ports | UDP-Port des Hosts (Standard 7777, Program.cs:18) nur bei Rolle Host mit UDP | gleich. Kein Loopback-Port, keine Brücke (der ursprüngliche v6-Plan hätte einen Loopback-UDP-Port gebraucht, PLAN-V6-NETCODE.md:96) |
| Steam-Sitzungen | nur Freunde (SteamworksApi.cs:256-262), optional ein festes Partnerkonto | gleich, über den Callback-Ring |
| Was nach außen geht | Partner, Steam, MOMI-Download nur `https` github mit SHA-256 aus dem signierten Manifest (PLAN-AUTOUPDATE.md:187) | gleich |
| Update-Vertrauen | Ed25519, eingebauter Schlüssel, ohne Schlüssel kein Update | gleich. Zusätzlich die Invariante „aus `staged\` wird nur geprüfter Code ausgeführt“ (rundll32) |
| Laden fremder Dateien | Relay-Exe aus Benutzerordner | Proxy im Spielordner und DLL aus Benutzerordner, beides absolut geladen, keine Suchreihenfolge. Dieselbe Vertrauensgrenze (Benutzer); wer dort schreiben kann, konnte auch die Exe tauschen |
| Feindliche Eingaben | Ein Fehler beendet das Relay | **schlechter**: Ein ungefangener Fehler beendet das Spiel. Wer den Port erreicht, könnte vor der Anmeldung das Spiel des Hosts abstürzen lassen, wenn ein Pfad ungefangen wirft. Gegenmittel: Fangnetz an den Einstiegen, Fuzzing von `RelayPacketCodec` und der Handshake-Nachrichten mit Zufallsdatagrammen im Prozess (StressTests erweitern). C# ist speichersicher außer in den `unsafe`-Lesestellen von Steam |
| Codesignatur, SmartScreen, Smart App Control | Exe unsigniert | DLLs unsigniert. Smart App Control blockt „unknown, unsigned code“ (Learn, „Smart App Control overview“), und Microsoft verlangt Signaturen für „all binaries, such as exe, dll …“ (Learn, „Smart App Control at a glance“). SmartScreen prüft heruntergeladene Dateien mit Herkunftsmarke; DLLs, die der Netzteil selbst schreibt, tragen keine (Annahme). **Nicht besser als heute, bei erzwungenem SAC sogar härter** (Spiel startet nicht), darum die SAC-Prüfung im Installer. Signieren (Artifact Signing, kostenpflichtig) wäre die eigentliche Lösung; das ist eine Entscheidung des Spielers und nicht Teil dieses Entwurfs |
| Sentry des Spiels | — | Ein Absturz im Netzteil kann als Spielabsturz an den Hersteller gehen (Risiko schon in PLAN-V6-NETCODE.md:268) |

## 6. Wiederverwendung, Aufwand, Reihenfolge, Testplan

### Wiederverwendung (Zeilen grob, `wc -l`)

| Bereich | Zeilen heute | in der Bibliothek |
|---|---|---|
| Networking, Snapshots, Status, FileSystem, Configuration, Models | 1 135 + 193 + 64 + 183 + 108 + 381 = 2 064 | unverändert, dazu ein JSON-Quellgenerator-Kontext (rund 30 Zeilen neu) |
| Modes | 803 | unverändert außer den Konstruktor-Aufrufen in `NetHost` |
| Steam | 2 502 | 2 218 übernommen; `SteamProbe` 244 und `SteamExports` 40 nur im Werkzeug; Änderungen etwa 80 Zeilen (`FromHandle`, keine Init/Shutdown/Pumpe, Callback-Ring, `GameAlive`) |
| Crash | 354 | übernommen, plus etwa 20 Zeilen |
| Update | 2 106 | rund 1 900 übernommen; `UpdateCli` 73 nur im Werkzeug; `UpdateService`/`UpdateRestart` etwa 120 Zeilen geändert oder gestrichen; rundll32-Export neu, etwa 60 Zeilen |
| Logging | 99 | Console raus, etwa 10 Zeilen |
| Program.cs | 343 | ersetzt durch `NetHost.cs`, etwa 150 Zeilen, großteils aus Program.cs:96-180 übernommen |
| Tests | rund 8 600 in drei Projekten | laufen weiter gegen dieselben Quellen |
| C: `channel.c/.h`, `shim.c`, Proxy, `gen_def.py` | vorhanden | neu etwa 250 Zeilen C (Ladethread, Callback-Ring, Marker und Rückroll, `momi_host`), `gen_def.py` eine Ausnahme mehr |

Unverändert übernommen werden damit etwa 7 300 der 8 271 Relay-Zeilen (rund 88 %, Schätzung aus den Zahlen oben). Neu sind etwa 300 Zeilen C# und 250 Zeilen C.

AOT-Pflichtstellen (Beleg, grep):
- JSON über Reflexion an vier Stellen: RelayMessages.cs:190 (`SerializeToNode(this, GetType())`, polymorph), Program.cs:303, SteamInvite.cs:23, UpdateInstaller.cs:72. Mit `PublishAot` ist Reflexion für System.Text.Json aus, also braucht es einen `JsonSerializerContext` für alle Nachrichtentypen.
- Kryptografie: `SHA256`/`HMACSHA256` (SteamHandshake.cs:64-65, UpdateBundle.cs:252-262, InstanceLock.cs:24) laufen auf Linux über OpenSSL. Die Runtime 4 enthält `libssl.so.3` und `libcrypto.so.3` (Beleg: Dateiliste `steamrt4_platform_4.0.20261021…/files/lib/x86_64-linux-gnu`). ICU 76 liegt auch dort; trotzdem `InvariantGlobalization=true`, damit nichts davon abhängt.
- `Process` (GameLocator.cs:65, MomiRunner.cs:144, UpdateService.cs:103) nur im Update-Pfad unter rundll32, nie im Spielprozess.
- Warnungen aus BouncyCastle 2.6.2 und LiteNetLib 2.0 unter Trimming: unbekannt, B0 zeigt sie.

### Aufwand und Reihenfolge (Stunden, Schätzung)

| # | Teil | h |
|---|---|---|
| B0 | **Gate-Spike** (Kriterien unten): Bibliothek mit LiteNetLib, BouncyCastle, System.Text.Json; im Linux-Labor vom Shim geladen, im Runtime-4-Container; Windows-Build und Laden aus einem Test-Harness | 12 |
| B1 | Projekt teilen, JSON-Quellgenerator, Console und Process aus dem Spielpfad, AOT-Warnungen beheben | 10 |
| B2 | `NetHost` mit Exporten, Fangnetz, `net.crashed`, Neustart-Schleife, nur `auto` | 8 |
| B3 | Steam im Prozess (C#-Seite) | 6 |
| B4 | Shim Linux: Ladethread, `GetNextCallback`-Hook, Callback-Ring, Marker und Rückroll, `make test` | 8 |
| B5 | Proxy Windows: dasselbe, `gen_def.py`, `LoadLibraryExW` | 8 |
| B6 | Update: rundll32-Export, DLL-Tausch, Bündel-Pfade, Neustart-Code raus | 12 |
| B7 | Installer und Rückbau Windows (SAC, Alt-Relay abräumen), Skript Linux | 8 |
| B8 | Build-Kette: Linux mit glibc ≤ 2.34 (Sysroot oder altes Build-Image), Windows auf der VM oder in CI | 6 |
| B9 | Tests: Harness und Unit 8, Linux-Labor 8, Windows-VM 6, Zwei-PC 6 | 28 |
| B10 | Doku: LIES-MICH, Nachpatch, ANLEITUNG | 4 |
| | **Summe** | **110** (Spanne 90 bis 130) |

Reihenfolge: B0 → (Stopp, wenn rot) → B1 → B2 → B4 → B3 → Linux-Labor → B5 → B8 Windows → B7 → B6 → Windows-VM → Zwei-PC. Stopppunkt nach dem Linux-Labor: Der Host läuft ohne Relay-Dienst, und Windows bleibt bis zur Abnahme beim heutigen Relay. Gemischt geht das, weil der Draht zwischen den Relays unverändert bleibt.

Was vorher freigegeben werden muss (nach den Regeln dieses Auftrags nicht von mir): der Download des ILCompiler-Pakets (`runtime.linux-x64.Microsoft.DotNet.ILCompiler` fehlt im lokalen NuGet-Cache, Beleg: `ls ~/.nuget/packages`), ein Build-Image oder Sysroot mit glibc ≤ 2.34 und eine Windows-Build-Umgebung mit MSVC `link.exe`. Microsoft: „Native AOT does not support cross-OS compilation“ (Learn, „Cross-compilation“); für Windows braucht es Visual Studio C++ Build Tools. Der vorhandene Weg mit clang und lld-link für den Proxy (PLAN-V6-NETCODE.md:100) reicht für NativeAOT nicht.

### Gate B0: Kriterien (alle müssen grün sein)

1. `dlopen` der Bibliothek aus dem Shim-Ladethread im Spielprozess, nativ **und** im Runtime-4-Container. Kein „cannot allocate memory in static TLS block“. **Annahme:** Die NativeAOT-Laufzeit nutzt Thread-lokale Variablen im initial-exec-Modell. Gegenmittel, falls es auftritt: `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=…` in der Startoption.
2. `objdump -T libmomimpnet.so | grep -o 'GLIBC_[0-9.]*' | sort -uV` höchstens 2.34, wie beim Shim (PLAN-V6-NETCODE.md:62). `readelf -d` zeigt nur libc, libm und gegebenenfalls libdl/libpthread als DT_NEEDED (Annahme).
3. **Signale**: Eine absichtliche NullReferenceException im Netzteil wird als Ausnahme gefangen, das Spiel läuft weiter. Ein absichtlicher Absturz im Spiel (Labor-Shim-Kommando) landet weiterhin bei der Absturzbehandlung des Spiels (`error_log.json`, bei Sentry ohne DSN im Labor). Hintergrund: NativeAOT setzt eigene Handler für Zugriffsfehler und gibt fremde Fehler an den vorher gesetzten Handler weiter (Annahme). Rust und Sentry setzen eigene; weil der Netzteil erst nach `InitFlat` lädt, liegt sein Handler zuoberst.
4. Größe der Bibliothek und Ladezeit messen. Erwartung 10 bis 20 MB und unter 100 ms im Ladethread (Schätzung; die heutige Exe ist self-contained 40 MB, PLAN-AUTOUPDATE.md:102). RSS nach 10 min Sitzung höchstens 80 MB über dem Lauf ohne Netzteil (Schätzung als Grenze).
5. Spielthread: Bild-Max und Takt-Max bleiben im Bereich von Schritt 0 (Bild 36 bis 45 ms, Takt 11 bis 14 ms, PLAN-V6-NETCODE.md:207-232), auch während einer erzwungenen `GC.Collect` im Netzteil im Sekundentakt.
6. Steam-Stress (nur mit echtem Steam, Zwei-PC-Vorstufe): Der Netzteil ruft 10 Minuten lang Freundesliste, Rich Presence und Nachrichten, während das Spiel läuft. Kein Absturz, und im Shim-Log fehlen keine Callbacks.
7. Windows: Die DLL lädt per `LoadLibraryExW` in einem Harness mit `fake_steam.c` (vorhanden) und startet einen UDP-Beitritt zum Linux-Labor-Host. Danach `rundll32 …,MomiApplyUpdate` gegen einen Wegwerf-Spielordner.

### Testplan

- **Automatisch**: Die vorhandenen Relay-Tests laufen unverändert gegen die geteilten Quellen. Neu dazu:
  - ein Einstiegs-Test: jeder Rückruf (LiteNetLib, Watcher, Timer, Callback-Ring) mit eingespeister Ausnahme, Prozess lebt;
  - der Callback-Ring im Stil von `test_channel.c` mit ASan, UBSan und TSan;
  - ein Harness in C, der Shim und Netzteil ohne Spiel lädt (Erweiterung von `shim-spike/harness.c`);
  - die Signatur-Invariante vor rundll32;
  - Fuzzing der Paketdekodierung.
- **Linux-Labor** (zwei Spielkopien a/b, `tools/lab.sh`, Laborattrappe): Steam ist im Labor gefälscht, darum laufen dort UDP und Dateikanal. SD1 bis SD8 und T5 aus PLAN-V6-NETCODE.md:109, Spiel beenden während einer Sitzung (20 Mal, kein Absturz beim Prozessende), `net.crashed` mit Rückroll, altes Relay läuft noch (Netzteil bleibt aus, Meldung), Containerstart über `_v2-entry-point`. Die Lab-Instanz a/b braucht eine Umgebungsvariable statt `--instance` (`RelayDirectories.InstanceDir`, RelayDirectories.cs:9-15), weil es keine Kommandozeile mehr gibt.
- **Windows-VM ohne GPU**: Das Spiel selbst startet dort vermutlich nicht (Annahme). Darum prüft die VM Installer, Rückbau, „Dateien überprüfen“-Fall, SAC-Prüfung (Evaluierungsmodus, Ereignisse 3076/3077 im CodeIntegrity-Log), Defender-Echtzeitschutz, Harness mit Proxy und `fake_steam.c` und den rundll32-Update-Lauf mit MOMI gegen eine Spielkopie.
- **Zwei-PC-Test** (echtes Steam, Host Linux, Mitspielerin Windows-Laptop): Einladung über Steam bei laufendem und bei geschlossenem Spiel, Beitritt über Steam, Weltkopie, Partnerabsturz und Bericht, Sleep/Resume des Laptops, Update `seq+1` vollständig (Laden im Spiel, Spiel schließen, rundll32, MOMI, Neustart, neue Version im Status), Steam-Anzeige „Läuft“ während der Installation. Abnahme: kein `mt-relay` im Prozessbaum auf beiden Seiten, keine Firewall-Abfrage beim Steam-Beitritt.

## 7. Die drei größten Risiken

| # | Risiko | Gegenmaßnahme |
|---|---|---|
| 1 | **Absturzkopplung**: Jede ungefangene Ausnahme auf einem .NET-Thread, jede Ausnahme aus einem Export, Stack Overflow oder ein Laufzeitfehler beendet das Spiel. Heute fällt dann nur das Relay aus, und systemd oder die Spielerin startet es neu. Ein Fehler, den der Partner oder ein Fremder am Port auslöst, wird zum Spielabsturz. | Fangnetz an jedem Einstieg mit Test, der jeden Einstieg mit einer Ausnahme beschießt. Exporte nur mit blitbaren Typen und `catch`. Fuzzing der Eingaben vor der Anmeldung. `net.crashed` mit Rückroll auf `.bak` und danach aus statt Absturzschleife. Dauerlauf im Labor. Abbruchregel: zeigt das Labor einen nicht fangbaren Absturz aus dem Netzteil, ist Route B gestoppt. |
| 2 | **Fremde Laufzeit im Spiel unter Linux**: Signal-Handler-Reihenfolge mit Rust und Sentry, statischer TLS bei `dlopen`, glibc-Obergrenze, gleichzeitige Steam-Aufrufe neben der Pipe des Spiels, und das Abzweigen der Callbacks hängt an `ManualDispatch_GetNextCallback` (update-fragil wie die Importliste). | Gate B0 mit festen Kriterien vor jeder weiteren Stunde. Laden erst nach `InitFlat` aus eigenem Thread. Build mit glibc ≤ 2.34 und objdump-Prüfung. `GetNextCallback` kommt in `expected-imports.txt` und in die Nachpatch-Prüfung von `tools/nachpatch.sh`. |
| 3 | **Windows-Vertrauen und Build**: Smart App Control blockt die unsignierten DLLs; mit geblocktem Proxy startet das Spiel nicht. Defender kann rundll32 mit einer DLL aus `%LOCALAPPDATA%` verhaltensbasiert melden. NativeAOT für Windows lässt sich nur unter Windows bauen. | SAC-Prüfung im Installer, im erzwungenen Modus kein Proxy und eine klare Meldung. Defender-Test auf der VM. Notweg dokumentiert (Dateien überprüfen). Build auf der Windows-VM oder in CI nach Freigabe. Signieren bleibt die echte Lösung und eine Kostenentscheidung des Spielers. |

## 8. Bewusst weggelassen

- `mp|io`-Kanal über Env-Slot und Ring in Stufe 1. Der Dateikanal bleibt; die Bedingung für den Kanal steht in PLAN-V6-NETCODE.md:240.
- Entladen und Neuladen des Netzteils im Lauf (von NativeAOT nicht unterstützt).
- Automatisches Update des Proxys und Selbstinstallation unter Linux.
- `GCHeapHardLimit` und ähnliche Feineinstellungen, solange B0 keinen Speicherbedarf zeigt.
- Ein zweiter Rückfall über eine Relay-Exe.
