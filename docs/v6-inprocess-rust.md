# V6 im Spielprozess, Route C: Netzteil als Rust-Bibliothek

Stand: 06.12.2026. Entwurf, nichts davon ist gebaut oder im Spiel geprüft. Grundlage: Lesen von `docs/PLAN-V6-NETCODE.md`, `native/` (Zweig v6game), Relay-Quellen und `docs/PLAN-AUTOUPDATE.md` (Zweig r52b4), Import- und Exportlisten der Windows-Spieldateien (Laborkopie des Depots, nur gelesen, `llvm-objdump -p`), Microsoft-Doku. Marken: **(Beleg)** mit Datei:Zeile oder Befehl, **(Annahme)** ungeprüft, **(Schätzung)** für Zahlen ohne Messung.

Pfade: `relay/…`, `tools/…`, `mod/…` meinen den Zweig r52b4; `native/…` und `docs/PLAN-V6-NETCODE.md` den Zweig v6game.

## 0. Kurzfassung und ehrliches Urteil

Ziel des Spielers: keine zweite Exe neben dem Spiel. Route C: Das ganze Relay wird als Rust-Bibliothek neu geschrieben und als statische Bibliothek in den vorhandenen C-Shim gelinkt, sodass je Betriebssystem genau eine Datei im Spielprozess läuft (Linux `libmpshim.so` per `LD_PRELOAD`, Windows Proxy-`steam_api64.dll`). Die wichtigsten Entscheidungen:

1. **Der Mod bleibt unverändert beim Dateikanal** (`momi_mp/*.json`). Das Rust-Netzteil liest und schreibt dieselben Dateien wie heute das Relay. Der `mp|io`-Kanal über `SetAchievement` wird für 6.0.0 nicht gebraucht (Schritt 0 war für die Geschwindigkeit No-go, `docs/PLAN-V6-NETCODE.md:238`), der Hook bleibt aus. Folge: kein GML-Umbau, und das alte C#-Relay bleibt als Notpaket ohne Änderung einsetzbar.
2. **Nur noch Steam als Transport.** Eigenes UDP mit LiteNetLib, Port 7777 und IP-Eingabe entfallen. Das löst Firewall-Abfrage und offenen Port. Bedingung: Beide spielen mit laufendem Steam.
3. **Alle Steam-Aufrufe laufen im Spiel-Thread**, und zwar im Hook auf `SteamAPI_ManualDispatch_GetNextCallback`, den das Spiel ohnehin jedes Bild ruft. Er greift dort auch die drei Callbacks ab, die das Netzteil braucht. Ein eigener Netz-Thread macht alles andere: Dateien, Kryptografie, Sitzung und Snapshots.
4. **Panikschutz:** `panic = "unwind"`, `catch_unwind` an jeder FFI-Grenze und ein Aufseher, der den Netz-Thread neu startet. Eine Rust-Panik beendet das Spiel nicht. Ein nativer Fehler (Speicherzugriff, Out-of-Memory-Abbruch, Stapelüberlauf) beendet es wie heute jeder Shim-Fehler.
5. **Update ohne dauerhaft laufende Exe:** Das Netzteil lädt und prüft das Bündel während des Spiels. Beim Beenden des Spiels startet der `SteamAPI_Shutdown`-Hook einmal ein verstecktes `powershell.exe`. Das wartet auf das Ende des Spiels, tauscht Mod und Proxy, ruft MOMI auf und beendet sich wieder.

Ehrliches Urteil: Route C erfüllt den Wunsch „Exe weg“ vollständig. Für Code, der unsichere Netzdaten im Spielprozess verarbeitet, ist sie die robusteste Wahl: Speichersicherheit, eine Panik im Thread ist kein Prozessende, kein zweiter Garbage Collector und keine fremden Signal-Handler im Spiel. Sie ist aber auch die teuerste. Rund 6 100 Zeilen C# müssen neu geschrieben werden, gesamt **etwa 228 Stunden** (Spanne 190 bis 270, Schätzung). Der heutige Plan V6 setzt für den Shim-Kanal allein 3 bis 4 Wochen an (`docs/PLAN-V6-NETCODE.md:174`). Eine Route, die den C#-Code im Prozess wiederverwendet (etwa NativeAOT), wäre im Aufwand deutlich billiger. Sie bringt aber eine .NET-Laufzeit mit Garbage Collector in den Spielprozess. Unter Linux kommen Signal-Handler für Null-Referenzen dazu, und eine unbehandelte Ausnahme in irgendeinem Thread beendet den Prozess (Annahme, Standardverhalten von .NET, hier nicht geprüft). Empfehlung: Route C nur mit dem Gate-Spike G vorweg (Abschnitt 6, 16 h). Scheitert G am Steam-Weg im Prozess, ist Route C tot. Dann bleibt das Relay bestehen, nur ohne Autostart.

## 1. Architektur im Prozess

### 1.1 Bausteine (eine Datei je OS)

| Teil | Sprache | Herkunft | Aufgabe |
|---|---|---|---|
| Loader und Hooks | C | vorhanden: `native/shim-spike/shim.c` (144 Zeilen), `native/shim-windows/steam_api64_proxy.c` (196), `gen_def.py` (108) | Lädt im Spielprozess, reicht alle Steam-Funktionen durch und fängt drei ab: `SteamAPI_InitFlat` (beobachtet schon heute, `shim.c:132-141`, `steam_api64_proxy.c:149`), neu `SteamAPI_ManualDispatch_GetNextCallback` und `SteamAPI_Shutdown`. `SetAchievement` wird in 6.0.0 wieder zum reinen Forwarder. |
| Netzteil `mpnet` | Rust, `crate-type = ["staticlib"]` | neu, Vorlage ist das C#-Relay | Sitzung, Handshake, Dateikanal, Snapshots, Absturzberichte, Update-Download. Wird in die `.so` und die Proxy-DLL gelinkt, es gibt also keine zweite DLL (wie `docs/PLAN-V6-NETCODE.md:65` es verlangt). |
| Schnittstelle C↔Rust | C-ABI, 5 Funktionen | neu | `mpnet_start(dir, steam_ok)`, `mpnet_on_callback(id, param, size)`, `mpnet_pump(api)`, `mpnet_stop()`, `mpnet_on_exit()` |

Warum eine staticlib statt einer Rust-cdylib als ganzer Shim: Der C-Teil ist getestet. Dazu gehören die glibc-Grenze und Exportprüfung (`native/shim-spike/Makefile:1-20`, `make test`), die Forwarder-Erzeugung für 1 056 Exporte (Beleg: `llvm-objdump -p steam_api64.dll`, 1 056 Zeilen), Lazy-Init, die Prüfung auf `/proc/self/exe` (`shim.c:43-48`) und der Crash-Marker (`shim.c:98-107`). Rust könnte Forwarder nur über `/EXPORT:`-Linkerargumente erzeugen. Das wäre neu und ungeprüft.

### 1.2 Threads

```
Spiel-Thread (Rust-Engine)                        Netz-Thread "mp-net" (Rust std::thread)
  SteamAPI_InitFlat ──► C: echtes InitFlat ──► mpnet_start ──► spawnt Aufseher ──► Sitzung
  jedes Bild: GetNextCallback (Schleife)                        Dateikanal (mp_control/out/remote/...)
     C: echtes GetNextCallback                                  SRP, Guards, Snapshots, Crash, Update
     true  → mpnet_on_callback(1251/1252/337 kopieren)          ▲                │
     false → mpnet_pump(): Steam-Arbeit mit Budget  ◄── Queue ──┘                │
             SendMessageToUser (aus Queue)                     Queue ◄───────────┘
             ReceiveMessagesOnChannel → Queue
             Friends/RichPresence/Invite-Befehle
  SteamAPI_Shutdown ──► mpnet_stop (max. 2 s) ──► ggf. Update-Helfer starten ──► echtes Shutdown
```

- **Spiel-Thread:** Er blockiert nie. Er nutzt nur `try_send` und `try_recv` auf zwei begrenzten Queues (`std::sync::mpsc::sync_channel`, Kapazität 256 Nachrichten beziehungsweise 4 MiB je Richtung, Schätzung). Ist eine Queue voll, wird die Arbeit verworfen und gezählt. Einen Mutex, auf den der Spiel-Thread warten müsste, gibt es nicht.
- **Pumpe einmal je Bild:** Das Spiel ruft `GetNextCallback` in einer Schleife bis `false`. Das ist das ManualDispatch-Muster und dasselbe, das das Relay benutzt (`relay/MistriaTogether.Relay/Steam/SteamworksApi.cs:244-248`). Es gibt zwei Aufrufstellen (`docs/PLAN-V6-NETCODE.md:16`). Die Pumpe läuft beim ersten `false` und frühestens 5 ms nach der letzten, damit die zweite Aufrufstelle nichts doppelt tut. Das Budget beträgt 0,5 ms je Bild: höchstens 64 × 8 Empfangsnachrichten (wie `SteamworksApi.cs:11`) und höchstens 256 KB Senden. Was übrig bleibt, kommt im nächsten Bild dran.
- **Warum Steam nur im Spiel-Thread läuft:** Ob die Flat-API aus einem zweiten Thread sicher ist, ist für ISteamFriends unbelegt. Das Relay ruft Steam selbst nur unter einer Sperre auf (`SteamworksApi.cs:19-20`). Im Spiel-Thread stellt sich die Frage nicht, und Callbacks und Aufrufe laufen in der Reihenfolge, die das Spiel ohnehin erwartet. Preis: Lädt das Spiel lange und pumpt dabei nicht, warten die Nachrichten bei Steam. Steam stellt zuverlässig zu, die Sitzung bleibt bestehen (Annahme, Test in G).
- **Netz-Thread:** Er ist ein Port der heutigen Schleifen: `AutoRelay` alle 50 ms auf `mp_control.json` (`relay/MistriaTogether.Relay/Modes/AutoRelay.cs:76-144`) und `out.json`-Abfrage alle 50 beziehungsweise 100 ms (`relay/MistriaTogether.Relay/FileSystem/OutFileWatcher.cs:12-14`). Es gibt keine async-Laufzeit, nur std-Threads mit Zeitgebern. Der Thread hat einen Namen, damit er in Absturzberichten erkennbar ist.

### 1.3 Start und Stopp

- **Start:** Im `InitFlat`-Hook, nachdem das echte `InitFlat` zurückgekehrt ist (Spiel-Thread, nicht unter dem Loader-Lock). Gestartet wird nur, wenn die Exe `FieldsOfMistria` ist (`shim.c:43-48`, Windows: Hauptmodul) und kein Crash-Marker zum Stilllegen liegt. Ist `InitFlat` gescheitert (Steam läuft nicht), startet das Netzteil trotzdem. Es schreibt dann `mp_status.json` mit `error/steam_not_running`, damit das Spiel den Grund anzeigt (heutiger Statusweg, `relay/MistriaTogether.Relay/Status/StatusReporter.cs`). In diesem Fall gibt es kein Co-op, denn ein UDP-Weg existiert nicht mehr.
- **Stopp:** Im `SteamAPI_Shutdown`-Hook, den das Spiel beim Beenden ruft (Import belegt, `native/expected-imports.txt`). Ablauf: Stoppsignal senden, `ClearRichPresence` im Spiel-Thread aufrufen (wie `SteamworksApi.cs:307-317`), höchstens 2 s auf den Netz-Thread warten (`remote.json` löschen wie `relay/MistriaTogether.Relay/Program.cs:200`), sonst den Thread loslassen. Danach startet bei Bedarf der Update-Helfer (Abschnitt 3), dann läuft das echte `Shutdown`.
- **Beenden ohne `Shutdown`** (Spielabsturz, Task-Manager): Der Thread stirbt mit dem Prozess. Beim nächsten Start räumt das Netzteil Restdateien weg (`RelayFileStore.CleanupTemporaryFiles`, `Program.cs:111`) und löscht `remote.json`.
- **Lazy-Init bleibt:** Der Konstruktor tut nichts. Die Steam-Funktionen, die das Spiel nicht importiert, holt das Netzteil erst beim Start per `dlsym`/`GetProcAddress` aus der Original-Bibliothek (Abschnitt 2.2). Rust-std legt auf Linux einen `.init_array`-Eintrag an, der `argc/argv` speichert. Der läuft in jedem vorgeladenen Prozess der Steam-Kette und ist harmlos (Annahme, Prüfung mit dem Harness-Fall `foreign`).

### 1.4 Absturz des Netzteils

| Fehlerart | Wirkung | Gegenmaßnahme |
|---|---|---|
| Panik im Netz-Thread | Nur der Thread endet. Die Bibliothek hat eine eigene std-Instanz mit eigenem Panic-Hook, deshalb sehen weder das Spiel noch dessen Sentry die Panik (Annahme, Labortest). | Der Aufseher startet den Thread nach 1 s, 5 s und 30 s neu. Nach 3 Paniken in 10 min bleibt das Netzteil aus, `mp_status.json` zeigt `error/netcode_off`, und das Spiel läuft solo weiter. Die Partnerin sieht einen Verbindungsabbruch, die vorhandene Wiederverbindung (T5) greift nach dem Neustart. |
| Panik im Hook (Spiel-Thread) | Ohne Schutz Prozessabbruch, denn seit Rust 1.81 bricht Unwinding über `extern "C"` ab (Annahme aus den Rust-Release-Notes). | Jede exportierte Rust-Funktion läuft in `catch_unwind`. Bei einem Fehler wird ein globaler Schalter `DISABLED` gesetzt, danach laufen nur noch die Originale. Der C-Teil ruft das echte `GetNextCallback` immer zuerst und unabhängig von Rust. |
| Nativer Fehler (Speicherzugriff, Out-of-Memory-Abbruch, Stapelüberlauf) | Das Spiel stürzt ab. | Unsafe-Code nur im FFI-Modul (etwa 300 Zeilen), sonst `#![forbid(unsafe_code)]`. Alle Puffer begrenzt (`relay/MistriaTogether.Relay/Models/RelayLimits.cs:7-51`), Snapshots und Bündel werden auf die Platte gestreamt statt im Speicher gehalten, serde_json mit Rekursionsgrenze 128, Fuzzing von Codec, Handshake und Snapshot-Kopf. Crash-Marker: `net.starting` beim Start anlegen, nach 120 s Laufzeit oder sauberem `Shutdown` löschen. Liegt er beim Start mit Zähler ≥ 2 (zweimal hintereinander früh gestorben), bleibt das Netzteil aus, reicht nur durch und meldet `inactive` in `shim_state`. Aufheben mit `make shim-reset` oder `Setup-Shim-Pruefen.bat` (Muster aus `docs/PLAN-V6-NETCODE.md:92`). |

## 2. Relay-Funktionen einzeln

### 2.1 Networking, Handshake, Code-Sperre

- **Übernehmen (Port):** SRP-6a mit RFC-5054-Gruppe 2048 und SHA-256, Bestätigungs-MACs mit HMAC-SHA256 über das Transkript (`relay/MistriaTogether.Relay/Steam/SteamHandshake.cs:14-26, 44, 64-65`), `HandshakeGuard` mit Token-Buckets je Absender und Host sowie gestaffelten Sperren (`relay/MistriaTogether.Relay/Networking/HandshakeGuard.cs:16-37`), `WrongCodeTally`, `PeerGuards`, Partner-Pin (`Steam/SteamPartnerPin.cs`), Codebewertung (`Models/RelayMessages.cs:12-37`). Bibliotheken: `num-bigint`, `sha2`, `hmac`, `getrandom` (Schätzung, alle RustCrypto oder Standard). SRP wird von Hand auf `num-bigint` gebaut (etwa 120 Zeilen) und nicht über die `srp`-Crate. So rechnet der Code genau wie BouncyCastle `Srp6Client/Server`. Belegt wird das mit Testvektoren, die das C#-Testprojekt erzeugt (Pflicht, sonst gibt es keinen Mischbetrieb).
- **Wire-kompatibel bleiben:** Paketcodec (`Networking/RelayPacketCodec.cs`), Nachrichtenmodelle (`Models/RelayMessages.cs`) und die Steam-Bytes (`Steam/SteamWire.cs`) werden 1:1 übernommen, einschließlich der Snapshot-Chunks mit 900 B (`RelayLimits.cs:22`). Damit funktioniert der Mischbetrieb Rust gegen C# über Steam. Er ist Testwerkzeug und Migrationsweg zugleich.
- **Bewusst streichen:** UDP-Transport mit LiteNetLib (`Networking/RelayListener.cs`, 325 Zeilen, `LiteNetClient.cs`, Port 7777 in `Program.cs:18`). Gründe: Im Prozess würde ein UDP-Listener die Firewall-Abfrage für `FieldsOfMistria.exe` auslösen. Laut Microsoft-Doku kommt sie, wenn eine Anwendung „calling bind() with a non-zero port for UDP“ ausführt (Games and Firewalls, learn.microsoft.com/windows/win32/dxtecharts/games-and-firewalls). Gerade die Abfrage soll weg. Dazu bräuchte es einen Rust-Ersatz für LiteNetLib (zuverlässiges UDP mit Fragmentierung), den es als kompatible Crate nicht gibt, und der Host müsste einen Port freigeben. Folge: Die IP-Eingabe im Co-op-Menü wird ausgeblendet (kleine GML-Änderung). Ein `join` mit IP liefert den Status `error/udp_removed`.
- **Neue Abhängigkeit:** Ohne laufendes Steam gibt es kein Co-op. Heute geht es über UDP auch ohne Steam (`docs/LIES-MICH-WINDOWS.txt:15-17`: Steam ist dort noch „Test“). Der Steam-Weg hat bisher nur Teststatus. Deshalb steht der Zwei-PC-Test von G vor allem anderen.

### 2.2 Steam-Einladung und Steam-Weg: Kann der Shim Steam-Networking des Spiels selbst nutzen?

Ja, mit drei Bedingungen.

1. **Die Funktionen sind da:** Das Spiel importiert nur 26 Steam-Funktionen und kein ISteamFriends (`docs/PLAN-V6-NETCODE.md:16`, `native/expected-imports.txt`). Die Original-Bibliotheken exportieren aber alles, was das Relay braucht: `SteamAPI_SteamNetworkingMessages_SteamAPI_v002`, `…SendMessageToUser`, `…ReceiveMessagesOnChannel`, `…AcceptSessionWithUser`, `SteamAPI_SteamFriends_v018`, `…SetRichPresence`, `…InviteUserToGame`, `SteamAPI_SteamNetworkingUtils_SteamAPI_v004`, `SteamAPI_ISteamApps_GetLaunchCommandLine` (Beleg: `llvm-objdump -p steam_api64.dll` der Windows-Laborkopie, Ordinale 29 bis 1007; `nm -D` der Linux-`libsteam_api.so` der Laborkopie findet die Stichproben). Das Netzteil holt sie per `dlsym(RTLD_NEXT/Handle)` beziehungsweise `GetProcAddress(steam_api64_orig.dll)`. Das ist dieselbe Liste wie `relay/MistriaTogether.Relay/Steam/SteamFlat.cs:75-107`, ohne `InitFlat`, `Shutdown` und `ManualDispatch_Init`, denn die gehören dem Spiel.
2. **Callbacks abgreifen statt selbst pumpen:** Im Spielprozess gibt es genau eine Pipe, und das Spiel pumpt sie per ManualDispatch (Importe `ManualDispatch_RunFrame/GetNextCallback/FreeLastCallback`). Würde das Netzteil selbst `GetNextCallback` rufen, nähme es dem Spiel Callbacks weg (Erfolge, Screenshots). Deshalb greift der Hook die Callbacks nur ab. Nach dem echten Aufruf kopiert er bei den IDs 1251 (Session Request), 1252 (Session Failed) und 337 (Rich Presence Join Requested) die Daten, begrenzt auf die Größe, die Steam meldet, und höchstens auf die bekannte Strukturgröße (`SteamFlat.cs:27-32`). Die Kopie geht an den Netz-Thread, das Spiel bekommt den Callback unverändert. Unbekannte IDs ignoriert das Spiel (Annahme: die Engine registriert Callbacks nach ID wie steamworks-rs, siehe Importliste; Test in G). Das Netzteil ruft keine Funktion, die ein `SteamAPICall_t` liefert, damit keine fremden Call-Results in der Pipe des Spiels landen.
3. **Sitzungen annehmen:** Den Freundes-Filter vor `AcceptSessionWithUser` übernimmt das Netzteil unverändert (`SteamworksApi.cs:255-262`). Er läuft in der Pumpe im Spiel-Thread.

Übernehmen: `SteamHostListener`, `SteamClientTransport`, `SteamPeer`, `SteamOutput`, `SteamDoor`, `SteamInvite*`, `SteamFriendFinder`, Einladungs-Token (10 min, einmalig, `docs/PLAN-STEAM-INVITE.md:39`), Dateien `steam_invite*.json` und `steam_friends.json`. Rich Presence `connect` setzt jetzt der Spielprozess selbst. „Spielt gerade“ ist damit automatisch richtig, und das Relay-Problem „Steam zeigt das Spiel länger als das Spiel“ entfällt (`relay/MistriaTogether.Relay/Steam/SteamRuntime.cs:5-9`). Die Startzeile mit `+connect` liest `GetLaunchCommandLine` im echten Spielprozess.

Streichen: `SteamRuntime`, `SteamLibrary`, `SteamSetup` mit `GameAlive` über Dateizeiten (`relay/MistriaTogether.Relay/Steam/SteamSetup.cs:235-237`), denn das Netzteil lebt im Spiel und es gibt kein zweites `InitFlat` unter derselben AppID. Ebenso `SteamProbe` und `SteamExports` (Laborwerkzeuge, sie bleiben im C#-Relay).

Konfiguration: Sendrate 1 MiB/s wie `SteamworksApi.cs:88-98` und `InitRelayNetworkAccess`. Beides wirkt global auf den Spielprozess. Das Spiel nutzt Steam-Networking selbst nicht (es importiert nur `CloseConnection/CloseListenSocket`, vermutlich Aufräumcode von steamworks-rs; Annahme). Ob Steams P2P mit ICE im Spielprozess eine Firewall-Abfrage auslöst, ist unbelegt. Falls ja (Test in der Windows-VM), wird ICE abgeschaltet, und alles läuft über Valves Relais.

### 2.3 Weltkopie (Snapshots)

Übernehmen 1:1: Der Host liest die Dateien, die der Mod nach `mp_dump_world` schreibt, und sendet sie in Chunks. Der Gast schreibt sie mit `SnapshotReceiver` (`relay/MistriaTogether.Relay/Snapshots/SnapshotReceiver.cs`, 193 Zeilen) und meldet `mp_snap_ready`. Grenzen: 64 MiB je Datei, Anfrage höchstens alle 5 s (`RelayLimits.cs:31-34`). Geschrieben wird im Netz-Thread per Stream, nie im Spiel-Thread. Größere Steam-Nachrichten wären schneller, verletzen aber die Wire-Kompatibilität und kommen erst nach 6.0.0.

### 2.4 Präsenz und Status

Übernehmen: `mp_status.json` mit Herzschlag (`relay/MistriaTogether.Relay/Status/StatusReporter.cs`), dieselben Zustände und Gründe, dazu Rich Presence. Neu ist nur der Grund `steam_not_running`, `netcode_off` und `udp_removed`; die Texte dafür entstehen mit dem Skill `design:ux-copy` beim Einbau. Streichen: `mp_alive` als Lebenszeichen für das Relay. Der Mod darf es weiter schreiben, es wird nur nicht mehr gelesen.

### 2.5 Absturzberichte

Übernehmen: `CrashReporter` (`relay/MistriaTogether.Relay/Crash/CrashReporter.cs:7-11`, 354 Zeilen im Ordner) beobachtet `error_log.json`, merkt sich unversandte Berichte in `crash_pending.txt` und sendet höchstens einen je Minute. Unterschied zu heute: Stürzt der ganze Spielprozess ab, stirbt das Netzteil mit. Der Bericht geht dann erst in der nächsten gemeinsamen Sitzung raus statt sofort. Der vorhandene Merkmechanismus über Neustarts deckt das ab. GML-Fehler, bei denen das Spiel weiterläuft, gehen wie heute sofort raus.

### 2.6 Modi

Übernehmen: nur `auto`, also die Steuerung über `mp_control.json` (`AutoRelay.cs`) mit Host, Join über Steam, Einladung und Warten auf Einladungen. Die Auswahl des `momi_mp`-Ordners übernimmt das Netzteil wie `relay/MistriaTogether.Relay/Configuration/RelayDirectories.cs:17-52`: die jüngste `mp_control.json` gewinnt, nach jedem neueren Schreiben neu auflösen. So funktionieren die Labor-Instanzen aus `mod/gml/MpMenu.gml:459-462` weiter. Streichen: die Befehlszeilenmodi `host`/`join`, `--port`, `--code` und `--partner` (`Program.cs:51-85`), denn ohne Exe gibt es keine Befehlszeile. Der Partner-Pin läuft über die Datei (`SteamPartnerPin`). Die Herausgeber-Befehle `update-keygen`, `update-pack` und `update-verify` (`relay/MistriaTogether.Relay/Update/UpdateCli.cs`) bleiben im C#-Relay auf dem Host-PC. Das ist ein Werkzeug zum Veröffentlichen und läuft nicht neben dem Spiel.

Doppelte Relays: Im Prozess gibt es genau ein Netzteil je Spiel. Gegen ein parallel gestartetes altes Relay nimmt das Netzteil unter Windows denselben benannten Mutex `Global\mt-relay-<sha16>` (`relay/MistriaTogether.Relay/Configuration/InstanceLock.cs`). Wer zuerst kommt, arbeitet, der andere meldet sich ab.

### 2.7 Dateikanal

Bleibt der Kanal zum Mod, mit unveränderten Dateinamen (`out.json`, `remote.json`, `mp_control.json`, `mp_status.json`, `mp_snap_*`, `steam_invite*.json`, `mp_update.json`; Liste aus den GML-Aufrufen in `mod/gml/*.gml`). Gemessen kostet er auf Linux 27 bis 108 µs je Takt (`docs/PLAN-V6-NETCODE.md:214, 230`). Im Prozess entfällt der Prozesswechsel nicht, denn der Mod schreibt die Datei und der Netz-Thread liest sie, aber es kommt keine Arbeit dazu. `mp|io` bleibt ein Laborstand für später (`native/common/channel.*`).

## 3. Automatisches Update ohne dauerhaft laufende Exe

Heute: Das Relay lädt das Bündel über die Verbindung, wartet 20 s auf ein geschlossenes Spiel, tauscht den Mod, ruft MOMI auf und ersetzt die eigene Exe per Umbenennen und Neustart (`docs/PLAN-AUTOUPDATE.md:13, 177-217`). Im Prozess geht weder das Warten auf ein geschlossenes Spiel noch MOMI, denn MOMI patcht `data.win` und braucht ein geschlossenes Spiel (`PLAN-AUTOUPDATE.md:189, 200-204`).

Lösung in vier Schritten:

1. **Laden und prüfen im Spiel (Netz-Thread):** Port von `UpdateTransfer`, `UpdateStore`, `OfferSource` und Bündelprüfung (`relay/MistriaTogether.Relay/Update/UpdateBundle.cs:24, 147`). Ed25519 mit `ed25519-dalek`, nur Prüfen, öffentlicher Schlüssel eingebaut (`Update/update-public.key`). Pfadregeln, Größengrenzen (200 MiB, `RelayLimits.cs:46-51`) und Downgrade-Schutz über `seq` werden 1:1 übernommen. Das Bündel kommt nach `momi_mp/update/` und wird in `staged-<seq>/` entpackt, mit Hash je Datei beim Schreiben. `mp_update.json` meldet `ready`, der Mod zeigt seine vorhandene Meldung (`PLAN-AUTOUPDATE.md:221`).
2. **Bündelinhalt:** `relay/mt-relay.exe` wird ersetzt durch `shim/steam_api64.dll` plus `shim/known-originals.txt` und `apply/Apply-Update.ps1`. Pfadregel neu: erlaubt sind genau diese Namen. Die Bündelprüfung im Netzteil deckt das Skript mit ab, denn es ist signiert. Linux braucht nichts, der Host ist Herausgeber und nicht Empfänger (`PLAN-AUTOUPDATE.md:275-278`).
3. **Auslöser beim Beenden des Spiels:** Der `SteamAPI_Shutdown`-Hook prüft, ob `staged-<seq>` bereit ist. Wenn ja, startet er einmal per `CreateProcessW` `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File <staged>\Apply-Update.ps1 -GamePid <pid> -Staged <ordner>` mit `CREATE_NO_WINDOW | DETACHED_PROCESS | CREATE_BREAKAWAY_FROM_JOB`. Scheitert der Ausbruch aus dem Job, wird ohne ihn neu versucht. Ob Steam das Spiel in einen Job steckt, der Kinder beim Ende mit beendet, ist unbelegt (Annahme, Test in der VM und auf dem Laptop). Endet das Spiel ohne `Shutdown`, bleibt das Bündel bereit und wird beim nächsten sauberen Beenden eingebaut.
4. **Das Skript (kurzlebig):** Es wartet, bis der Prozess mit `GamePid` weg ist, plus 5 s. Dann prüft es mit `Assert-GameClosed` (`tools/windows/Common.ps1:85`) und baut das Journal wie `UpdateInstaller` auf, nur kleiner:
   - P0: Vorprüfung mit `Find-GameDir` (`Common.ps1:28`), Schreibproben und freiem Platz.
   - P1: Mod-Ordner tauschen mit `.bak-<seq>`.
   - P2: MOMI mit `Get-Momi` (`:92`; URL und SHA-256 aus dem signierten Manifest, wie heute), `Invoke-Momi` und `Test-MomiLog` (`:112`, `:123`).
   - P3: Proxy tauschen, nur wenn die SHA-256 der vorhandenen `steam_api64_orig.dll` in der `known-originals.txt` des Bündels steht. Sonst nur den Mod tauschen und `proxy_skipped` melden. Der alte Proxy bleibt als `.old`.
   - P4: `installed.json`, `mp_update.json` auf `installed` oder `failed`.
   - Rückweg wie `PLAN-AUTOUPDATE.md:194`. Höchstens 3 Versuche je `id` (`RelayLimits.cs:50`).

Was dabei doch kurz als Prozess läuft: `powershell.exe` (Teil von Windows, von Microsoft signiert, kein Autostart, keine Firewall-Regel) für einige Minuten nach dem Spielende und darin `ModsOfMistriaInstaller-cli.exe` (MOMI, wie heute). Es entfällt: der Dauerprozess, der Autostart-Eintrag und das Umbenennen einer laufenden Exe (`PLAN-AUTOUPDATE.md:190, 208-217`). Der Proxy-Tausch ist ein normales Umbenennen, weil die DLL nach dem Spielende nicht mehr geladen ist.

Wenn das versteckte PowerShell blockiert wird (Defender-Verhaltensregel, Annahme, Test mit aktivem Echtzeitschutz), gibt es einen Rückfall: `mp_update.json` meldet `apply_blocked`, und der Mod zeigt einmal „Update bereit: Update-Einbauen.bat doppelklicken“ (Wortlaut mit `design:ux-copy`). Die `.bat` ruft dasselbe Skript sichtbar auf.

## 4. Installation, Rückbau, Selbsttest, Rückfall

### Windows (Mitspielerin)

- **Einbau:** `Setup.ps1` mit dem vorhandenen Schritt `Setup-Shim.ps1 -Action Install` (`native/shim-windows/install/Setup-Shim.ps1`, 141 Zeilen). Er prüft die SHA-256 der Original-DLL gegen `known-originals.txt` (Eintrag für Build 25915137 vorhanden), sichert sie als `steam_api64_orig.dll`, prüft die Sicherung (`Setup-Shim.ps1:64-69`), ruft `Unblock-File` auf und kopiert den Proxy. Neu bei der Umstellung von 5.x: das alte Relay beenden und Autostart entfernen (`Stop-OwnRelay`, `Remove-OldStartupLinks`, `tools/windows/Common.ps1:50, 58`). `mt-relay*.exe` bleibt als Notpaket in `%LOCALAPPDATA%\MistriaMultiplayer\relay-notfall\` liegen, ohne Verknüpfung. Der erste Umstieg auf 6.0.0 ist ein Handschritt (einmal `Setup.bat`), weil der Installer von 5.x keinen Proxy kennt.
- **Smart App Control:** SAC blockiert unsignierte Binärdateien, ausdrücklich auch DLLs („Developers should include all binaries, such as exe, dll …“, Microsoft-Doku Smart App Control; Blockierereignisse 3077 gelten für „executables, dlls, and drivers“). Weil das Spiel `steam_api64.dll` statisch importiert, würde es mit einem blockierten Proxy gar nicht starten. Darum liest der Installer `HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy\VerifiedAndReputablePolicyState` (1 = Erzwingen, laut Doku zu App Control for Business) und installiert bei 1 nicht, mit klarer Meldung. Heute trifft dasselbe die unsignierte Relay-Exe. Ausweg wäre eine Signatur über Microsofts Artifact Signing (kostenpflichtig, nicht Teil dieses Entwurfs).
- **„Dateien überprüfen“ in Steam und Spiel-Updates:** Steam legt die Original-`steam_api64.dll` zurück, `steam_api64_orig.dll` bleibt liegen (wahrscheinlich, Community-Quellen, `docs/PLAN-V6-NETCODE.md:67`). Folge: kein Netzteil und damit kein Co-op, bis `Setup-Shim-Pruefen.bat` lief. Erkennen: `shim_state` fehlt und der Herzschlag in `mp_status.json` steht. Das Spiel zeigt dann statt „Relay starten“ den Satz „Verbindungsteil fehlt: Setup-Shim-Pruefen.bat doppelklicken“. Das ist eine Textänderung im Mod (Annahme: der Mod erkennt einen stehenden Herzschlag heute schon; beim Einbau prüfen).
- **Rückbau:** `Setup-Shim.ps1 -Action Uninstall` legt das Original zurück. Alternativ in Steam „Spieldateien überprüfen“, das genügt allein. `Uninstall.ps1` ruft beides auf.

### Linux (Host)

- **Einbau:** Steam-Startoption `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}$HOME/.local/share/momi/libmpshim.so" %command%` (`docs/PLAN-V6-NETCODE.md:58-62`). Belegt ist, dass der Preload im SLR-4-Container ankommt (P0.1b). Den systemd-Benutzerdienst des Relays abschalten (`systemctl --user disable --now`), dazu ein Schritt in `tools/`.
- **Rückbau:** Startoption leeren. Das Spiel läuft dann ohne Co-op, oder mit dem alten Relay-Dienst als Notpaket.
- **glibc-Grenze 2.34:** Rust-std bindet beim Bauen auf einem Host mit glibc 2.44 die pthread-Symbole an `GLIBC_2.34`. Das liegt genau auf der Grenze (Annahme). Prüfung mit der vorhandenen `objdump -T`-Grenze im Makefile. Reicht das nicht, wird mit `cargo zigbuild --target x86_64-unknown-linux-gnu.2.31` gebaut. Exporte per Versionsskript nur `SteamAPI_InitFlat`, `SteamAPI_ManualDispatch_GetNextCallback` und `SteamAPI_Shutdown`, Rust-Symbole lokal. `make test` vergleicht wie heute mit `native/expected-imports.txt`.

### Windows-Build

Ziel `x86_64-pc-windows-msvc`, Rust-std mit dynamischer CRT. Das Spiel lädt `VCRUNTIME140.dll` und die `api-ms-win-crt-*` ohnehin, ebenso `WS2_32.dll` (Beleg: `llvm-objdump -p FieldsOfMistria.exe`). Neue Abhängigkeiten entstehen damit nicht. Der Proxy verliert `-ffreestanding` und bekommt `_DllMainCRTStartup` als Einstieg. Gelinkt wird mit `lld-link` (vorhanden). Die Importbibliotheken der MSVC-CRT und des Windows-SDK fehlen und müssten über `cargo-xwin` geladen werden (Download mit Lizenzannahme, braucht Freigabe). Rust selbst (`rustup`) ist auf diesem PC nicht installiert (Beleg: `which cargo rustc` leer). Auch das ist ein Download mit Freigabe.

### Selbsttest und Rückfall

- **Shim-seitig:** `shim_state` (`loaded|inactive pid=… init=…`, vorhanden `shim.c:139-140`) bekommt zusätzlich `net=up|off|panic:<n>`.
- **Mod-seitig:** keine neue Logik. Läuft der Herzschlag in `mp_status.json` nicht, verhält sich das Spiel wie heute ohne Relay.
- **Rückfall:** das alte C#-Relay. Es ist wire- und dateikompatibel, und der Mod merkt keinen Unterschied. Unter Windows schließen sich beide über den Mutex aus.
- **Nachpatch nach Spiel-Update:** wie `docs/PLAN-V6-NETCODE.md:69-80` (Importliste und SHA-256). Neu ist die Abhängigkeit vom ManualDispatch-Muster, geprüft im Labor mit dem Callback-Zähler im Log.

## 5. Sicherheit gleichwertig zum Relay

| Punkt | Heute | Route C |
|---|---|---|
| Code-Sperre | SRP-6a, Guards, Sperren, Partner-Pin, Token je Einladung | identischer Port mit Kreuz-Testvektoren aus C#. Kein Code im Log, Vergleich in konstanter Zeit (`subtle`, wie `SteamHandshake.cs:39`). |
| Offene Ports | UDP 7777 am Host, Firewall-Abfrage | keine. Nur Steam P2P, und nur Steam-Freunde bekommen eine Sitzung (`SteamworksApi.cs:255-262`). |
| Nach außen | Steam, MOMI-Download von GitHub mit Prüfsumme | dasselbe. MOMI lädt jetzt das PowerShell-Skript mit SHA-256 aus dem signierten Manifest, kein weiterer Verkehr. |
| Untrusted Input | in eigenem Prozess (Absturz trifft nur das Relay) | im Spielprozess: sicheres Rust, `forbid(unsafe_code)` außerhalb des FFI-Moduls, Grenzen aus `RelayLimits.cs`, Fuzzing (`cargo-fuzz`) für Codec, Handshake, Snapshot-Kopf und Bündelkopf, Panik ist kein Prozessende. Unterm Strich etwas schlechter als ein eigener Prozess (ein nativer Fehler trifft das Spiel), dafür ohne C-Parser im Spiel. |
| Update | Ed25519, Pfadregeln, `seq` | dasselbe. Das ausgeführte Skript ist Teil des signierten Bündels. Schwachstelle: zwischen Prüfung und Ausführung liegt das Skript in `%LOCALAPPDATA%`. Wer dort schreiben kann, ist ohnehin schon der Benutzer, wie heute bei der Relay-Exe. |
| Lieferkette | NuGet: BouncyCastle 2.6.2, LiteNetLib 2.0.0 fest (`MistriaTogether.Relay.csproj:25-27`) | Cargo.lock fest, `cargo audit` im Build. Wenige Crates: serde, serde_json, num-bigint, sha2, hmac, subtle, getrandom, ed25519-dalek. |
| Logging | `relay.log` | `momi_mp/net.log` mit Größenbegrenzung. Keine Codes, Tokens oder Steam-Namen im Klartext außer heute schon geloggten. |

## 6. Wiederverwendung, Aufwand, Reihenfolge, Tests

### Wiederverwendung (Zeilen grob, Beleg: `wc -l`)

- **Unverändert oder fast:** C-Shim 144 und Proxy 196 (je etwa +60 für drei Hooks), `gen_def.py` 108 (zwei Namen werden zu Stubs), Makefile 59, Harness 163, `labfake.c` 45, `Setup-Shim.ps1` 141, `Common.ps1` 137 (Funktionen für das Update-Skript), `known-originals.txt`.
- **C# als Vorlage, nach Rust portiert, etwa 6 100 von 8 271 Zeilen:** Modes 803, Networking ohne UDP (etwa 640), Steam ohne Runtime, Probe und Library (etwa 1 960), Models 381, Snapshots 193, Crash 354, Status 64, FileSystem 183, Update ohne Installer, MOMI-Läufer, Spielsuche und CLI (etwa 1 300), Logging 99, Programmrahmen (etwa 100). Rust erwartet etwa 5 000 bis 6 000 Zeilen (Schätzung).
- **Wegfall, etwa 2 100 Zeilen:** UDP/LiteNetLib (etwa 500), `SteamProbe`, `SteamExports`, `SteamRuntime`, `SteamLibrary`, `SteamSetup` (538), `UpdateInstaller`, `MomiRunner`, `GameLocator`, `UpdateCli` (787, ersetzt durch etwa 200 Zeilen PowerShell auf `Common.ps1`), `InstanceLock` (55, auf Linux ersatzlos), Rest von `Program.cs`.
- **Tests:** Die 8 627 Zeilen C#-Tests dienen als Spezifikation. Etwa 40 % werden als Rust-Tests übernommen. Testvektoren für SRP, Codec und Bündel kommen aus dem C#-Projekt.
- **`native/common/channel.*`** (131 + 142 Zeilen Test) wird in 6.0.0 nicht gebraucht und bleibt für einen späteren `mp|io`-Kanal.

### Aufwand (Schätzung)

| Teil | Inhalt | Stunden |
|---|---|---|
| G Gate-Spike | minimale Rust-staticlib im C-Shim, Hooks GetNextCallback und Shutdown, Abgriff von 1251/337, Pumpe mit Echo über SteamNetworkingMessages zwischen zwei echten PCs, eingespielte Panik im Hook und im Thread, glibc-Prüfung, Windows-Proxy-Build. **Go/No-Go für Route C.** | 16 |
| T0 Werkzeugkette | rustup, Ziele, xwin oder zigbuild, Makefile und CI-Prüfungen (glibc, Exporte, Importe) | 10 |
| T1 FFI und Laufzeit | C-ABI, `catch_unwind`, Aufseher, Queues, Crash-Marker mit Zähler, `shim_state` | 14 |
| T2 Steam-Schicht | Funktionszeiger, Callback-Kopien, Pumpe mit Budget, Messages, Friends, Rich Presence, Einladung, Startzeile | 30 |
| T3 Handshake | SRP-6a, MACs, Guards, Tally, Pin, Token, Kreuztest gegen C# | 18 |
| T4 Sitzungskern | AutoRelay, Host, Client, Codec, Modelle, Dateikanal, Status, Snapshots | 40 |
| T5 Absturzberichte | Port CrashReporter | 6 |
| T6 Update | Rust: Transfer, Store, Bündelprüfung (20). PowerShell-Skript, Start im Shutdown-Hook, Rückfall-`.bat` (16) | 36 |
| T7 Installation | Setup/Uninstall, SAC-Prüfung, Umzug von 5.x, Linux-Startoption, `nachpatch`, GML-Texte (IP-Feld aus, zwei Meldungen) | 12 |
| T8 Tests | Rust-Testport (20), Linux-Labor (12), Windows-VM (8), Zwei-PC (6) | 46 |
| **Summe** | | **228** (Spanne 190 bis 270) |

### Reihenfolge

1. G (Gate). Nur bei Go geht es weiter.
2. T0, T1.
3. T2 und T3 zuerst für die Gast-Seite, dann T4 Gast, T5. **Mischbetrieb:** Gast mit Rust im Spiel gegen Host mit C#-Relay. Das ist der erste nutzbare Stand, denn er nimmt der Mitspielerin die Exe zuerst weg.
4. T4 Host-Seite: Der Host läuft mit Rust, das Relay auf Linux wird abgeschaltet.
5. T6, T7.
6. T8 begleitet jeden Schritt, die Abnahme läuft am Ende.

### Testplan

- **Automatisch (ohne Spiel):** `cargo test` für alle portierten Fälle, Kreuzvektoren C#↔Rust (SRP, MACs, Codec, Bündel, Pfadregeln), `cargo-fuzz` je 10 min für die vier Parser, `make test` (glibc ≤ 2.34, Exporte, Harness-Fälle `real`, `fake`, `marker`, `foreign`), neuer Harness-Fall `panic` (Panik im Hook: das Original läuft weiter, Rückgabewerte unverändert) und Fall `callbacks` (Stub liefert 1251/337/unbekannt, das Spiel sieht alle unverändert, das Netzteil bekommt nur seine).
- **Linux-Labor (zwei Spielkopien, Laborattrappe):** `labfake.c` wird um Steam-Messages über ein Unix-Socket-Paar zwischen den Kopien erweitert und erzeugt die Callbacks 1251/337 über die gefälschte ManualDispatch-Pipe (etwa 150 Zeilen C, nur Labor). Damit lässt sich der ganze Stapel im Prozess ohne echtes Steam prüfen. Abnahme:
  - SD1 bis SD8 und T5 grün
  - Bild- und Takt-Maxima wie Schritt 0 (`docs/PLAN-V6-NETCODE.md:207-234`)
  - Pumpe unter 0,5 ms je Bild, Maximum protokolliert
  - RSS 10 min flach
  - eingespielte Panik im Netz-Thread: Neustart, Partner verbindet neu, Spiel läuft
  - dritte Panik: `netcode_off`
  - Marker nach zwei frühen Abstürzen: `inactive`
  - Containerstart über `_v2-entry-point`
- **Windows-VM ohne GPU:** Das Spiel rendert dort voraussichtlich nicht (Annahme), darum wird der Proxy mit `fake_steam.c` als Laden- und Harness-Test geprüft. Dazu: `cargo test` unter Windows, Setup, Uninstall und Check mit aktivem Defender, SAC im Auswertungsmodus mit Ereignis 3076 ansehen, Firewall: keine Abfrage, `Apply-Update.ps1` mit MOMI-Attrappe und Journal-Abbrüchen an jedem Schritt, versteckter PowerShell-Start aus einer Testexe mit Defender an.
- **Zwei PCs (Host Linux mit echtem Steam, Laptop Windows):**
  - Einladung, „Spiel beitreten“, falscher Code fünfmal mit Sperre
  - Weltkopie 2 MB
  - Sleep und Deckel zu
  - Steam beenden während der Sitzung: Status `steam_not_running`
  - „Dateien überprüfen“: Meldung erscheint, `Setup-Shim-Pruefen.bat` repariert
  - Update Ende-zu-Ende: bereit, Spiel schließen, PowerShell und MOMI laufen, nächster Start mit neuem Stand
  - Mischbetrieb Rust gegen C#
  - Firewall-Abfrage auf dem Laptop: keine

## 7. Die drei größten Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| **1. Steam im fremden Prozess:** Callbacks gehen über die Dispatch-Schleife des Spiels. Pumpt das Spiel beim Laden nicht, wertet es fremde Callback-IDs anders aus als angenommen oder kommen `SessionRequest`/`JoinRequested` gar nicht an, gibt es keinen Steam-Weg. Ohne UDP heißt das: kein Co-op. Der Steam-Weg selbst hat bisher nur Teststatus. | Gate-Spike G auf zwei echten PCs vor jeder Portarbeit. Nur Abgriff, nie selbst pumpen, keine `SteamAPICall_t`. Budget je Bild. Callback-Zähler im Log. Scheitert G, ist Route C verworfen und das Relay bleibt. |
| **2. Neuschreiben von etwa 6 100 Zeilen:** Verhalten driftet ab (Wiederverbindung, Ack, Snapshot-Grenzfälle, Einladungsabläufe), der Aufwand liegt bei etwa 228 h statt 3 bis 4 Wochen. | Wire- und Dateikompatibilität als Pflicht. C#-Tests und Vektoren als Spezifikation. Mischbetrieb Rust gegen C# in beide Richtungen als Dauertest. Stufenweise Einführung, Gast zuerst. Das alte Relay bleibt als Notpaket ohne Moduländerung. |
| **3. Windows-Abwehr und Pflege:** Ein unsignierter Proxy unter Smart App Control lässt das Spiel nicht starten. Defender kann den versteckten PowerShell-Start aus dem Spiel blockieren. Nach „Dateien überprüfen“ oder einem Spiel-Update ist das Netzteil weg. | SAC-Prüfung im Installer (Wert 1 heißt: nicht installieren). Ausnahmetest mit aktivem Defender in VM und auf dem Laptop. Rückfall `Update-Einbauen.bat`. Meldung im Spiel plus `Setup-Shim-Pruefen.bat`. Crash-Marker mit Zähler. Optional später Signatur über Artifact Signing. |

## 8. Belegt, angenommen, offen

- **Belegt:**
  - 26 Importe, darunter ManualDispatch, `Shutdown` und `InitFlat` (`native/expected-imports.txt`, Windows-EXE per `llvm-objdump -p`).
  - Die Original-DLL exportiert Messages, Friends, Utils und Apps (Ordinale wie oben).
  - Die EXE importiert `VCRUNTIME140`, `api-ms-win-crt-*` und `WS2_32`.
  - Callback-IDs und Strukturgrößen (`relay/MistriaTogether.Relay/Steam/SteamFlat.cs:27-32`).
  - SAC blockiert unsignierte DLLs, Registry-Wert für den SAC-Zustand (Microsoft-Doku).
  - Firewall-Abfrage bei `bind()` mit Port ungleich 0 für UDP (Microsoft-Doku, ältere Spieleseite).
  - Kein Rust auf diesem PC.
- **Annahmen:**
  - Die Engine ignoriert unbekannte Callback-IDs und pumpt jedes Bild.
  - Rust-std bleibt unter glibc 2.34.
  - Paniken in der staticlib bleiben vom Spiel und von Sentry getrennt.
  - Kein Job-Kill beim Spielende.
  - Steam-ICE ohne Firewall-Abfrage.
  - Der Mod zeigt einen stehenden Herzschlag schon heute an.
  - Die Aussagen zu NativeAOT in Abschnitt 0.
- **Offen bis G:** Steam-Messages im Spielprozess auf echten PCs, Kosten der Pumpe, Verhalten in Ladebildschirmen.

Übersprungen: kein Code gebaut oder ausgeführt, kein Spiel gestartet, NativeAOT-Aussagen nicht geprüft, Aufwände geschätzt. Risiko: Route C steht und fällt mit dem Steam-Weg im Spielprozess (G) und verlangt Co-op nur noch mit laufendem Steam.
