# Route A: Netzteil als C-Shim im Spielprozess (Entwurf)

Stand 06.12.2026. Nur gelesen und geschrieben: kein Spiel, kein Labor, nichts gebaut. Grundlage: `docs/PLAN-V6-NETCODE.md` (im Folgenden „Plan“), `native/` (Shim, Proxy, Kanal), Relay-Quelle des Beta-4-Stands (`relay/MistriaTogether.Relay`, 8 271 Zeilen C#, gezählt mit `wc -l`), `docs/PLAN-AUTOUPDATE.md` (Beta-4-Stand), Windows-Depot (nur gelesen, `llvm-readobj`). Marken: **(Beleg)** mit Datei:Zeile oder Messung, **(Annahme)** nicht geprüft, **(Schätzung)** Zahl ohne Messung.

## 0. Ergebnis vorab

Route A geht, und die Exe ist danach wirklich weg. Sie ist aber die teuerste und riskanteste der denkbaren Wege: rund 300 Stunden, rund 5 000 Zeilen neues C plus etwa 6 000 Zeilen fremder Krypto- und Parsercode, und jeder Fehler im Netzteil beendet das Spiel. Drei Entscheidungen halten das klein:

1. **Der Dateikanal bleibt.** Der Netzteil-Thread liest `out.json` und `mp_control.json` und schreibt `remote.json`, `mp_status.json`, `steam_invite.json` und die Snapshot-Dateien genau wie heute das Relay. Der Mod ändert sich fast nicht. Schritt 0 hat gezeigt, dass der Shim-Kanal unter Linux keinen Gewinn bringt (Plan, Abschnitt 9, „Schritt 0 im Spiel“, Faktor 2,6 bis 6,4). Hier ist er nicht nötig, weil das Netzteil ohnehin im Prozess läuft. `mp|io` bleibt als spätere Option.
2. **Nur noch der Steam-Weg.** LiteNetLib (UDP mit Port 7777) wird nicht portiert. Im Prozess braucht der Kanal sowieso ein laufendes Steam (Plan, P0.5: ohne `SteamAPI_Init` ruft das Spiel die Steam-Builtins nie), und ein offener UDP-Port im Spiel würde die Windows-Firewall-Abfrage auf `FieldsOfMistria.exe` verlagern. Das ist genau eins der Probleme, die wegsollen.
3. **Das Drahtformat bleibt gleich** (Steam-Steuerbytes, `RelayPacketKind`, SRP-6a-Handshake, Snapshot- und Update-Stücke). Das heutige C#-Relay bleibt im Repo als Gegenstelle für Interop-Tests und als Notbetrieb, wird aber nicht mehr ausgeliefert oder automatisch gestartet.

Ehrlich gesagt: Wenn eine andere Route den vorhandenen C#-Code (mit seinen 3 812 Zeilen Tests) als native Bibliothek in den Prozess holen kann, ist sie wahrscheinlich günstiger. Route A lohnt nur, wenn man im Spielprozess keine .NET-Laufzeit will.

## 1. Architektur im Prozess

### 1.1 Wer lädt was

| OS | Lader | belegt |
|---|---|---|
| Linux (Host) | `libmpshim.so` per Steam-Startoption `LD_PRELOAD=…` %command%, im SLR-4-Container über `--ld-preloads` | Plan Abschnitt 4, P0.1b (Beleg) |
| Windows (Mitspielerin) | Proxy-`steam_api64.dll` im Spielordner, Original als `steam_api64_orig.dll` | Die EXE importiert `steam_api64.dll` mit 24 Steam-Funktionen, keine `.bind`-Sektion (Beleg: `llvm-readobj --coff-imports`, `objdump -h` auf die Depot-EXE, 06.12.2026). Die Original-DLL exportiert 1 054 Namen, darunter alle, die das Netzteil braucht: `SteamAPI_SteamNetworkingMessages_SteamAPI_v002`, `…_SendMessageToUser`, `…_ReceiveMessagesOnChannel`, `SteamAPI_SteamFriends_v018`, `SteamAPI_SteamUser_v023`, `SteamAPI_ISteamApps_GetLaunchCommandLine`, `SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess` (Beleg: `llvm-readobj --coff-exports`) |

Unter Linux holt der Shim die Netzwerkfunktionen per `dlsym(RTLD_NEXT, …)` aus der echten `libsteam_api.so` des Spiels. Das Relay tut heute dasselbe aus derselben Bibliothek (`Steam/SteamFlat.cs:75-107`, Beleg), auch wenn das Spiel sie selbst nicht importiert. Unter Windows kommen sie per `GetProcAddress` aus `steam_api64_orig.dll` (`orig_fn`, `native/shim-windows/steam_api64_proxy.c:49`).

### 1.2 Threads

```
Spiel-Hauptthread (GML, Render)          Netzteil-Thread "mp-net" (eigener, vom Shim)
  SteamAPI_InitFlat ──Hook──► startet ───►  Schleife alle 10 ms:
  ManualDispatch_GetNextCallback             - Callback-Ring leeren (1251, 1252, 337)
     └─Hook: kopiert 1251/1252/337 ─► Ring   - Steam: ReceiveMessagesOnChannel, Senden, Ping/Idle
  SetAchievement("mp|…") (optional, Kanal)   - Dateien: out.json/mp_control.json beobachten (mtime),
  SteamAPI_Shutdown ──Hook──► stoppt ────►     remote.json/mp_status.json atomar schreiben
                                             - Snapshot-, Crash- und Update-Stücke (nie blockierend)
```

- **Genau ein eigener Thread.** Er ist der einzige, der Netzwerk-, Friends- und Dateiarbeit macht. Der Spielthread berührt das Netzteil nur in drei Hooks, und jeder davon ist O(1) ohne I/O: Callback kopieren, Flag setzen, Thread starten.
- **Kein Blockieren des Spiels.** Der Callback-Ring (8 Einträge × höchstens 280 Byte; 337 ist 264 Byte groß, `Steam/SteamFlat.cs:32`, Beleg) hängt an einem Mutex, den der Netzteil-Thread nur für ein memcpy hält. Ist er voll, wird verworfen und gezählt, nie gewartet. Das Spiel liest seine Callbacks weiter selbst und gibt sie frei; der Shim kopiert nur mit.
- **Sendepuffer:** Heute wartet `SteamPeer.Send` bis 10 s auf einen vollen Steam-Puffer (`Steam/SteamPeer.cs`, Kommentar „shortcut: waits on a thread-pool thread“, Beleg). In C bekommt der Netzteil-Thread eine eigene Ausgangsschlange je Partner mit Vorrang Zustand > Steuerung > Snapshot > Update. `LimitExceeded` heißt dann „nächste Runde“, nie Schlaf.
- **Steam aus zwei Threads:** Das Spiel nutzt ISteamUserStats, ISteamUtils, ISteamApps, ISteamScreenshots und ManualDispatch. Das Netzteil nutzt ISteamNetworkingMessages, ISteamNetworkingUtils, ISteamFriends und ISteamUser, also keine Schnittstelle, die auch das Spiel aufruft (Beleg: `native/expected-imports.txt`, kein ISteamFriends und keine Messages beim Spiel). **(Annahme)** Steams Client-Bibliothek verträgt Aufrufe verschiedener Schnittstellen aus zwei Threads (Valve-Doku nicht geprüft; das Relay ruft heute aus mehreren Threads, hält dabei aber ein eigenes Lock, `Steam/SteamworksApi.cs:19`). Gegenmaßnahme: Alle Steam-Aufrufe des Netzteils laufen unter einem Lock `steam_mu` und nur aus dem Netzteil-Thread. Gate A0.4 (Abschnitt 6) prüft das mit echtem Steam.

### 1.3 Start und Stopp

- **Start:** Der `SteamAPI_InitFlat`-Hook ruft das Original, schreibt wie heute `shim_state` (`native/shim-spike/shim.c:132`, `steam_api64_proxy.c:149`) und startet dann `mp-net` (`pthread_create` beziehungsweise `CreateThread`). Das geschieht nie im Konstruktor und nie in `DllMain`, nur im Spielprozess (`is_game`) und nicht, wenn der Crash-Marker liegt. Bei `init != 0` (Steam läuft nicht) startet der Thread trotzdem: Er schreibt `mp_status.json` mit `steam_off`, sammelt Absturzberichte und kann ein bereitgestelltes Update installieren, macht aber keinen Netzverkehr.
- **Stopp:** Der `SteamAPI_Shutdown`-Hook (die EXE importiert `SteamAPI_Shutdown`, Beleg; **Annahme**: das Spiel ruft ihn beim Beenden) setzt `stop` und wartet höchstens 2 s auf den Thread. Der Thread sendet `Bye`, schließt jede Steam-Sitzung (`CloseSessionWithUser`, `mp_steam_api.close`, macht `op_stop` in `native/net/steam.c`), löscht die Rich Presence und schreibt `mp_status.json` als `stopped`. Dann setzt der Hook `steam_dead = 1` (kein anderer Thread beginnt mehr einen Steam-Aufruf), nimmt `steam_mu` höchstens 200 ms (ein laufender Aufruf endet), schließt im Netzteil vorher angenommene Sitzungen (`mp_steam_flat_close_all`, `native/net/steam_flat.c`) und lässt Steams Callbacks noch etwa 1 s laufen (neue Sitzungsanfragen werden dabei geschlossen): Steams Netz-Thread überlebt `SteamAPI_Shutdown` und stürzte mit offener Sitzung in `steamclient.so` ab (Relay-SEGV 12.12.2026, `tests/lab/runs/2026-12-12-relay-segv.md`). Erst dann ruft er das echte `Shutdown`. Bekommt er `steam_mu` nicht, lässt er das echte `Shutdown` aus (S23a A0.4: ein überlappender Aufruf stürzt in `steamclient.so` ab; der Prozess endet ohnehin). So überlappt kein Steam-Aufruf eines anderen Threads das echte Shutdown (S12b, Nutzerentscheidung 12.12.2026). Danach läuft, falls bereitgestellt, die Update-Installation (Abschnitt 3).
- **Prozessende ohne Shutdown** (Absturz, Task-Manager, Alt+F4 ohne sauberen Pfad): Der Thread stirbt mit dem Prozess. `remote.json` bleibt liegen wie heute nach einem Relay-Absturz; der Mod verwirft es über `t` und Sitzungsschlüssel.
- **Kein Relay neben dem Shim:** Unter Windows nimmt `mp-net` beim Start den Mutex, den auch das Relay nimmt (`Global\mt-relay-<sha16>`, `Configuration/InstanceLock.cs`, Beleg). Hält ihn schon ein von Hand gestartetes Relay (Notbetrieb), bleibt der Shim netzseitig still und meldet `relay_external`. Unter Linux bleibt das bewusst weg; der Host startet ein Relay nur von Hand.

### 1.4 Wenn das Netzteil abstürzt

Ein Absturz im Netzteil ist ein Absturz des Spiels, bei beiden Spielern höchstens einer, weil jede Seite ihr eigenes Spiel hat. Gegenmaßnahmen, nach Wirkung geordnet:

1. **Wenig Angriffsfläche.** C liest nur feste Binärköpfe (Steuerbytes, Stück-Kopf `[kind][id][i32]`, Bündel-Vorspann) und JSON nur flach: `player_id`, `mp_msg` und ein paar Felder von `mp_control.json`. Das läuft über einen begrenzten Tokenizer ohne Allokation (jsmn, höchstens 256 Tokens, sonst Paket verwerfen). Die Zustands-JSON zwischen den Spielern wird als Bytes durchgereicht und nie gebaut oder geändert; der Host-Umschlag (`BuildRemoteJson`, `Modes/RelayHost.cs`) wird durch Zusammenfügen von Strings ersetzt, weil es höchstens zwei Spieler gibt (`Models/RelayLimits.cs:7`, Beleg).
2. **Feste Grenzen wie heute:** JSON 1 MiB (`RelayLimits.cs:19`), Steam-Nachricht 512 KiB (`Steam/SteamWire.cs:16`), Snapshot-Stück 1 024 B (`RelayLimits.cs:24`), Snapshot-Datei 64 MiB (`:31`), Bündel 200 MiB (`:46`). Große Daten fließen in Stücken direkt in Dateien, nie als ein Speicherblock.
3. **Fuzzing vor dem ersten Live-Einsatz** (libFuzzer mit ASan/UBSan) für Paketdecoder, Handshake-Pakete, jsmn-Nutzung, Bündelkopf und `mp_control.json`. Dazu kommen ASan/UBSan/TSan-Läufe der ganzen Sitzung gegen die Laborattrappe (Abschnitt 6).
4. **Crash-Marker je Start** (vorhanden, `shim.c:98`): Der Marker wird jetzt beim Thread-Start angelegt und erst beim sauberen Stopp gelöscht. Stirbt das Spiel mit aktivem Netzteil, startet es beim nächsten Mal ohne Netzteil. Der Mod zeigt dann „Koop ist nach einem Absturz aus“, Aufheben über `Setup-Shim-Pruefen.bat` beziehungsweise `make shim-reset`. **Haken:** Spielabstürze, die nichts mit dem Shim zu tun haben, schalten so ebenfalls Koop ab. Darum zählt der Marker zwei Abstürze in Folge, bevor er greift.
5. **Notbremse (optional, nur nach Laborbefund):** Windows `__try/__except` um die Thread-Schleife, Linux SIGSEGV-Handler auf `sigaltstack`, der nur bei `gettid() == mp_net_tid` per `siglongjmp` den Thread parkt. Das Spiel liefe dann ohne Koop weiter, aber der Speicherzustand ist danach unsicher, und das Spiel bringt selbst Sentry mit (Plan, Abschnitt 10), das Signal-Handler verdrängen könnte. Darum ist das kein Ersatz für 1 bis 3.

## 2. Relay-Funktionen: übernehmen, ersetzen oder streichen

Zeilen in Klammern sind die C#-Größen (Beleg, `wc -l`). Die C-Größen sind geschätzt.

| Funktion (C#) | Entscheidung | Wie |
|---|---|---|
| **UDP-Netz** `Networking/RelayListener.cs` (325), `LiteNetClient.cs` (98), LiteNetLib 2.0.0 | **streichen** | Grund: Steam-Pflicht im Prozess (oben). Ein Port im Spiel würde die Firewall-Abfrage auf die Spiel-EXE verlagern, und Port 7777 ist heute für jeden erreichbar, der ihn findet; geprüft wird nur der Verbindungsschlüssel, der Verkehr ist unverschlüsselt (`Modes/RelayHost.cs:149`, PLAN-AUTOUPDATE Abschnitt 2). Folge: kein Koop ohne Steam und keine IP-Eingabe mehr. Der Mod zeigt „Koop braucht Steam“; das IP-Feld im Koop-Menü fällt weg (kleine GML-Änderung) |
| **Handshake und Code-Sperre** `Steam/SteamHandshake.cs` (128), `Networking/HandshakeGuard.cs` (145), `WrongCodeTally.cs` (40), `PeerGuards.cs` (97) | **übernehmen, bitgleich** | SRP-6a nach RFC 5054, 2048-Bit-Gruppe, SHA-256; Identität `momi-mp steam <joiner>><host>`; MAC-Ableitung wie `SteamHandshake.cs:62-66`; Paketlängen wie `:35-38`. Bignum aus einer eingebetteten BearSSL-Teilmenge (`i31`, konstante Laufzeit, MIT), SHA-256 und HMAC daraus, Zufall über `getrandom` (glibc 2.25) beziehungsweise `BCryptGenRandom` (die EXE importiert `bcrypt.dll` selbst, Beleg). `HandshakeGuard` 1:1 mit festen Tabellen (Konstanten `HandshakeGuard.cs:35-37`, höchstens 4 096 Absender, Feld statt Dictionary). Abnahme: Testvektoren, die das C#-Relay erzeugt, und Interop C-Host gegen C#-Joiner und umgekehrt |
| **Steam-Weg** `SteamworksApi.cs` (319), `SteamFlat.cs` (147), `SteamPeer.cs` (100), `SteamHostListener.cs` (210), `SteamClientTransport.cs` (277), `SteamDoor.cs` (89), `SteamPartnerPin.cs` (30) | **übernehmen, vereinfacht** | Der Shim nutzt die Steam-Netzwerkschnittstellen des Spielprozesses **selbst**: Steam ist schon vom Spiel gestartet, mit der echten AppID 2142790 (`SteamWire.cs:14`). Kein `InitFlat`, kein `Shutdown`, kein `ManualDispatch_Init` des Shims; heute ruft das Relay das alles selbst (`SteamworksApi.cs:81`). **Callbacks:** `SessionRequest` 1251, `SessionFailed` 1252 und `GameRichPresenceJoinRequested` 337 (`SteamFlat.cs:30-32`) kommen über die ManualDispatch-Pipe des Spiels. Der Shim hängt sich an `SteamAPI_ManualDispatch_GetNextCallback` (vom Spiel importiert, Beleg) und kopiert diese drei. Unter Windows wird dieser Export darum vom Forwarder zum Stub (`gen_def.py` bekommt einen dritten Stub-Namen). Sendeflags wie heute (`SendReliable|AutoRestartBrokenSession`, `SteamworksApi.cs:14`). Neu: `P2P_Transport_ICE_Enable = 0` per `SetConfigValue`, also nur Steam-Relays (SDR). Damit sieht der Partner keine IP, und die Wahrscheinlichkeit einer Firewall-Abfrage sinkt (Annahme, Gate A0.6). **(Annahme)** Das Spiel stört sich nicht an für es unbekannten Callback-IDs in seiner Schleife (Gate A0.3) |
| **Steam-Einladung** `SteamInvite.cs` (189), `SteamInviteHost.cs` (184), `SteamInviteListener.cs` (144), `InviteStore` | **übernehmen** | Rich Presence `connect = "momi1 <host>"`, `InviteUserToGame` mit Token, strenges Parsen wie `SteamInvite.cs` (`TryParse`). Callback 337 im laufenden Spiel über den Hook oben; ist das Spiel nicht gestartet, liest der Shim beim Start einmal `GetLaunchCommandLine` (vom Spiel nicht importiert, aber in der Bibliothek, Beleg). Der Token bleibt im Speicher, nur `steam_invite.json` mit Nummer und Namen geht an den Mod wie heute |
| **Laufzeit und Lebenszeichen** `SteamRuntime.cs` (116), `SteamSetup.cs` (33, `GameAlive`), `SteamLibrary.cs` (105), `SteamProbe.cs` (244), `SteamExports.cs` (40) | **streichen** | Im Prozess ist das Spiel per Definition am Leben, und Steam gehört dem Spiel. Kein Bibliothek-Suchen, kein Grace-Timer. `steam-probe` und `steam-exports` bleiben als Werkzeuge im C#-Relay (Labor); die Exportprüfung übernimmt `tools/nachpatch.sh` mit `gen_def.py` (Plan, Abschnitt 4) |
| **Weltkopie** `Snapshots/SnapshotReceiver.cs` (193), Host-Teil in `RelayHost.cs`, `SnapshotRequestGate` | **übernehmen** | Gleiche Dateien (`world_snapshot.json`, `world_farm_terrain.bin`), gleiche `snap_*`-Steuernachrichten, Stücke von 900 B (`RelayLimits.cs:22`; bei Steam ginge mehr, bleibt aber wegen Interop gleich). Senden aus der Datei in Stücken über die Ausgangsschlange (Vorrang hinter Zuständen), Empfang in `*.part` und erst bei `snap_done` mit allen Dateien vollständig atomar umbenennen. Ein Snapshot alle 5 s, nie zwei zugleich |
| **Präsenz und Status** `Status/StatusReporter.cs` (64), Rich Presence | **übernehmen** | `mp_status.json` gleiches Schema (`state`, `role`, `peers`, `detail`), atomar über `.tmp` und rename. Neue `detail`-Werte: `steam_off`, `relay_external`, `crash_marker`, `udp_gone`. Der Mod braucht dafür nur Texte (mit `design:ux-copy`) |
| **Absturzberichte** `Crash/CrashReporter.cs` (221), `CrashReportStore.cs` (86), `IntervalGate.cs` (47) | **übernehmen** | `error_log.json` beobachten (mtime-Poll alle 2 s, Schätzung), `crash_last.txt` und `crash_pending.txt` wie heute; gesendet wird ein Bericht je Minute, nur von gebundener Sitzung, Teile höchstens 256 KiB. Ein Spielabsturz beendet jetzt auch das Netzteil. Der Bericht geht darum beim nächsten Start raus; das kann `crash_pending.txt` heute schon |
| **Modi** `Modes/AutoRelay.cs` (148), `RelayHost.cs` (439), `RelayClient.cs` (216), `Program.cs` (343) | **auto übernehmen, host/join per Kommandozeile streichen** | Nur der Modus `auto`: `mp_control.json` beobachten, bei geändertem `seq` und geänderten Feldern Sitzung neu (Logik `AutoRelay.cs:49-60`, „unless something below changed, the partner must not be dropped“). Kommandozeile, Konsole, `--port`, `--appid` fallen weg; im Prozess gibt es keine Argumente. Der Code muss gesetzt und brauchbar sein wie heute (`RelayHost.cs:54`, `code_needed`) |
| **Dateikanal** `FileSystem/RelayFileStore.cs` (120), `OutFileWatcher.cs` (63) | **übernehmen** | mtime-Poll alle 10 ms statt FileSystemWatcher (heute 50 ms Rückfall, `OutFileWatcher.cs:13`). Ein `stat` je 10 ms kostet im Netzteil-Thread nichts Spürbares (Schätzung), und der Thread läuft neben dem Spiel, nicht im Bild. `remote.json` schreiben wie `WriteRemoteLockedAsync` (tmp, rename, Wiederholung bei Sperre durch Virenscanner) |
| **Kanal `mp|io`** `native/common/channel.c` (131) | **behalten, nicht nutzen** | Bleibt im Shim, weil er nichts kostet. Die Ringe `mp_chan_take_out`/`mp_chan_put_in` (`channel.h:73-74`) sind genau die Schnittstelle zum Netzteil-Thread, falls Windows-Messungen später einen Gewinn zeigen (Plan, Schritt 0, „Windows offen“) |
| **Einzelinstanz** `InstanceLock.cs` (55) | **ersetzt** | Ein Spielprozess je Ordner ist durch das Spiel gegeben; Mutex nur noch gegen ein von Hand gestartetes Relay (1.3) |
| **Logs** `Logging/*` (99) | **übernehmen, klein** | `momi_mp/relay.log` (Name bleibt, damit Anleitungen stimmen), Rotation bei 1 MiB, Fremdtext durch `Untrusted`-Filter (Steuerzeichen raus, Länge begrenzt, wie `SteamWire.CleanName`) |
| **Update** `Update/*` (1 800 Zeilen) | **Download und Prüfung übernehmen, Installation neu** | Abschnitt 3 |

## 3. Automatisches Update ohne dauerhaft laufende Exe

Heute (Beleg): Nur das Windows-Relay installiert, und nur, wenn es als `mt-relay.exe` läuft (`Program.cs:236-250`, `UpdateInstaller.cs:95-96`). Die Schritte sind Bündel holen, Ed25519 prüfen, bereitstellen, bei geschlossenem Spiel den Mod-Ordner tauschen, MOMI laufen lassen, die eigene Exe tauschen und neu starten (`UpdateInstaller.cs:42`, `Program.cs:256-293`).

### 3.1 Download und Prüfung im Prozess

- Unverändert über die bestehende angemeldete Steam-Verbindung: fensterweise 32 Stücke à 900 B, Fortsetzen nach Abbruch, höchstens 200 MiB, 200 MiB Plattenreserve (`UpdateTransfer.cs`, PLAN-AUTOUPDATE Abschnitt 6). Läuft im Netzteil-Thread mit niedrigstem Vorrang.
- Prüfung in C: Bündelformat `MMPUPD01`, Manifestlänge, Manifest-JSON, 64-Byte-Signatur (`UpdateBundle.cs:23-28`). Ed25519 mit eingebettetem Monocypher (CC0/BSD, Ed25519-Variante mit SHA-512 aus `optional/`). Der öffentliche Schlüssel wird als Konstante einkompiliert. SHA-256 je Datei wie bisher. Erlaubte Namen: `mod/<pfad>` und neu genau `shim/steam_api64.dll` statt der zwei Relay-Exes (`UpdateBundle.cs:228`). Das Packen auf der Host-Seite (`update-pack`, `update-keygen` im C#-Relay, `tools/publish-update.sh`) bleibt C#; nur die Namensregel ändert sich auf beiden Seiten gleich.
- Nach der Prüfung bereitgestellt (`update/staged`), der Mod zeigt wie geplant „Ein Update ist bereit. Es wird installiert, wenn du das Spiel schließt.“

### 3.2 Installation: im Shutdown-Hook, ersatzweise beim nächsten Start

Der Installer ist derselbe C-Code mit Journal (`update/install.json`, Schritte wie `UpdateInstaller.cs:42`, `exe_swapping` und `restarting` entfallen, dazu kommt `shim_swapping`). Er läuft an genau zwei Stellen, beide im Spielprozess:

1. **Beim Beenden (Standard):** im `SteamAPI_Shutdown`-Hook, nachdem `mp-net` gestoppt ist und das echte `Shutdown` zurückkam.
   1. Mod-Ordner `<Spiel>\mods\Multiplayer` gegen den entpackten neuen tauschen (rename, Sicherung bleibt).
   2. Proxy tauschen: Die geladene `steam_api64.dll` per `MoveFileExW` in `steam_api64.dll.mpold` umbenennen, die neue an ihren Platz schreiben. Microsoft beschreibt genau diesen Weg für eine DLL, die gerade benutzt wird („It is possible to replace a DLL that is in use … Use the MoveFileEx function to rename the DLL being replaced … same volume“, learn.microsoft.com/windows/win32/dlls/dynamic-link-library-updates, Beleg). Unter Linux genügt `rename` der `.so`; Linux bekommt aber ohnehin keine automatischen Updates (s. u.).
   3. MOMI starten und warten (höchstens 180 s, Schätzung): `CreateProcessW` mit `CREATE_NO_WINDOW`, stdin aus `NUL`, Ausgabe in `momi-log.txt`; vorher SHA-256 gegen den festen Wert (`tools/windows/Common.ps1:9`, Beleg). Erfolg heißt dieselben Logzeilen wie `Test-MomiLog` (`MomiRunner.cs:22`).
   4. Bei jedem Fehler aus dem Journal zurückrollen: Mod-Ordner zurück, `.mpold` zurück. Der Versuch zählt; nach drei Fehlschlägen wird nicht mehr automatisch installiert, der Mod nennt `Setup.bat`.
   5. Danach kehrt der Hook zurück und das Spiel beendet sich.
2. **Beim nächsten Start (Nachhol-Weg):** Fehlte der Shutdown (Absturz, Alt+F4, Prozess beendet) oder hielt das Spiel eine Datei fest, macht der `SteamAPI_InitFlat`-Hook **vor** dem Weiterreichen an Steam dieselben Schritte. Das gilt nur, wenn Gate A0.1 zeigt, dass das Spiel zu diesem Zeitpunkt seine Assets noch nicht geöffnet hat. Sonst wartet das bereitgestellte Bündel bis zum nächsten sauberen Beenden.

**Was dabei doch kurz als Prozess läuft:** nur MOMI (`ModsOfMistriaInstaller-cli.exe`, Drittprogramm, liegt seit `Setup.bat` schon auf der Platte, SHA-geprüft), einige Sekunden je Update, ausgelöst vom Spielprozess. Eine eigene Exe gibt es nicht, auch keinen Hilfsprozess, keine geplante Aufgabe und keinen RunOnce-Eintrag. MOMI wird im Prozess nie heruntergeladen: Ein Spiel, das eine Exe lädt und startet, sieht für Virenscanner aus wie ein Dropper. Fehlt MOMI oder passt die Prüfsumme nicht, sagt der Mod „Update braucht einmal Setup.bat“.

**Offen und darum Gate A0.1/A0.2 (Annahmen):**
- Ruft das Spiel `SteamAPI_Shutdown` beim normalen Beenden? Und welche Dateien im Spielordner hält es zu diesem Zeitpunkt noch offen? Falls MOMI dann mit einer Freigabeverletzung scheitert, greift der Nachhol-Weg beim Start.
- Solange MOMI im Shutdown-Hook läuft, zeigt Steam das Spiel noch als „läuft“. Ein sofortiger Neustart wird abgewiesen (Steam „läuft bereits“). Der Mod sagt das beim Bereitstellen vorher an.
- Läuft der neue Proxy nicht an, etwa wegen eines fehlenden Exports, startet das Spiel gar nicht. Gegenmaßnahme: Vor dem Tausch liest der Installer die Exporttabelle der neuen DLL (PE-Export-Verzeichnis, rund 120 Zeilen C) und vergleicht sie mit den Importen der installierten `FieldsOfMistria.exe`. Fehlt etwas, wird nicht getauscht. Letzter Ausweg: Steam „Dateien überprüfen“ (s. 4.1).

**Linux:** keine automatische Installation, wie heute (`Program.cs:239`). Der Host baut und setzt über `tools/deploy.sh`; der Shim reicht Bündel nur weiter (Angebot aus `update/offer`).

## 4. Installation, Rückbau, Selbsttest, Rückfall

### 4.1 Windows

- **Installieren:** `Setup.bat` → `Setup.ps1` wie heute (Mod, MOMI). Neu als letzter Schritt `Setup-Shim.ps1 -Action Install` (vorhanden, 141 Zeilen, nie ausgeführt): Original-SHA gegen `known-originals.txt` prüfen; die Depot-DLL hat SHA-256 mit Anfang `eb17909a…` (Beleg, 06.12.2026) und muss dort stehen. Dann Original als `steam_api64_orig.dll` sichern, `Unblock-File` und Proxy einsetzen. **Neu für v6:** Relay-Autostart-Verknüpfung löschen, laufende `mt-relay*`-Prozesse beenden (vorhanden: `Common.ps1:47-50`), `mt-relay.exe` entfernen. Die v5-Version steigt per Update um: Das letzte v5-Bündel enthält Mod und Proxy und als letzten Journalschritt „Autostart löschen, keine Exe neu starten“. Dafür braucht der v5-Installer eine kleine Erweiterung, die vor 6.0.0 ausgeliefert sein muss.
- **Rückbau:** `Uninstall.ps1` ruft `Setup-Shim.ps1 -Action Uninstall`: Original zurück, Proxy weg, `.mpold` weg.
- **Steam „Dateien überprüfen“:** stellt die Original-`steam_api64.dll` wieder her und lässt `steam_api64_orig.dll` liegen (Annahme, Community-Quellen, Plan Abschnitt 11). Das Spiel läuft dann normal, Koop ist aus. Weil das Relay fehlt, gibt es **keinen Dateikanal-Rückfall mehr**. Der Mod erkennt das am fehlenden `shim_state` und sagt: „Der Koop-Teil fehlt (Steam hat Spieldateien zurückgesetzt). Doppelklicke ‚Koop reparieren‘.“ Dahinter steckt `Setup-Shim-Pruefen.bat` (`-Action Check -Repair`, vorhanden).
- **Spiel-Update mit neuer `steam_api64.dll`:** wie Plan Abschnitt 4. Steam ersetzt den Proxy durch die neue Original-DLL, `Check` meldet `UPDATED`, der Host trägt die SHA ein und schickt einen Proxy per Update-Bündel. **Schwachstelle:** Das Update-Bündel kommt nur über eine bestehende Koop-Verbindung, und ohne Proxy gibt es keine. Der Weg ist darum zwingend der manuelle `Koop reparieren`-Doppelklick mit dem Paket des Hosts (Datei-Weitergabe wie heute bei `Setup.bat`).

### 4.2 Linux

- **Installieren:** Startoption in Steam `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<datenordner>/momi/libmpshim.so" %command%` (Plan Abschnitt 4, im Container belegt P0.1b). systemd-Benutzerdienst des Relays deaktivieren und entfernen (`tools/deploy.sh` bekommt dafür einen Schritt).
- **Rückbau:** Startoption leeren, `.so` löschen. „Dateien überprüfen“ berührt die Startoption nicht.
- **glibc-Obergrenze 2.34** bleibt (Plan; `pthread_create` liegt seit 2.34 in libc, `getrandom` ab 2.25, `objdump -T`-Prüfung im Makefile vorhanden).

### 4.3 Selbsttest und Rückfall

- **Shim-seitig beim Start:** `shim_state` (vorhanden), dazu `mp-net` mit Version, pid und Bibliotheksstand (`flat_ok=1` nur, wenn alle rund 20 Netzwerk- und Friends-Funktionen per dlsym/GetProcAddress gefunden wurden, nach dem Muster von `SteamFlat.Probe`). Fehlt eine, bleibt das Netzteil still und `mp_status.json` sagt `steam_unsupported`.
- **Mod-seitig:** liest `shim_state` und `mp_status.json` wie heute; das Echo über `mp|io` ist nicht nötig. Weichen pid oder Version vom laufenden Spiel ab, gilt das als „Koop-Teil fehlt“.
- **Rückfall:** Es gibt keinen automatischen Rückfall auf ein Relay; das ist der Preis von „Exe weg“. Notbetrieb von Hand: Das C#-Relay (letzter v5-Stand) spricht denselben Dateikanal und dasselbe Steam-Format und lässt sich bei abgeschaltetem Shim starten. Unter Windows schaltet sich der Shim über den Mutex selbst ab (1.3). Das Relay wird dafür nicht mehr verteilt; der Host gibt es nur im Notfall weiter.

## 5. Sicherheit gegenüber dem heutigen Relay

| Punkt | heute | Route A |
|---|---|---|
| Code-Sperre | SRP-6a über Steam, UDP über LiteNetLib-Verbindungsschlüssel `momi-mp/<code>` (`Models/RelayMessages.cs:12`), Drosselung und Sperren über `HandshakeGuard` | SRP-6a bitgleich, `HandshakeGuard` gleich; der schwächere UDP-Schlüssel entfällt mit UDP. **Besser** |
| Offene Ports | UDP 7777 auf allen Adressen (`RelayHost.cs:149`) | Kein eigener Socket. Steam-Netzwerk nur über SDR, ICE aus (Annahme: Steam bindet dann nur ausgehend, Gate A0.6). **Besser** |
| Nach außen | nur der Partner, dazu MOMI-Download von GitHub im Updater (`MomiRunner.cs:43`) | Nur der Partner über Steam; kein Download außer den Update-Stücken vom Partner. **Gleich oder besser** |
| Vertrauen in Updates | Ed25519, eingebauter Schlüssel, SHA je Datei, Stand strikt neuer | Gleich, in C mit Monocypher; gleiche Testvektoren aus `UpdateKeys.cs`. **Gleich**, Risiko eigener C-Parser → Fuzzing |
| Fremdtext | `CleanName`, `Untrusted` im Log | gleich portiert |
| Speichersicherheit | verwaltetes C#, ein Fehler beendet nur das Relay | C im Spielprozess, ein Fehler beendet das Spiel. **Schlechter** → Abschnitt 1.4 |
| Steam-Sitzungen | nur Steam-Freunde (`SteamworksApi.cs:255-261`, Session-Request nur von Freunden) | gleich, Prüfung `HasFriend` im Callback-Verarbeiter |
| Code im Spielprozess | keiner | unsignierte DLL im Spiel. Smart App Control blockt „unknown, unsigned code“ auch bei DLLs (Microsoft: „Developers should include all binaries, such as exe, dll …“, learn.microsoft.com/windows/security/application-security/application-control/smart-app-control, Beleg). **Schlechter:** Heute fehlt dann nur Koop, mit Route A startet das Spiel nicht (Risiko 2) |

Keine Rechtsberatung: Der EULA-Punkt aus dem Plan (Abschnitt 10, letzte Zeile) gilt hier unverändert und wiegt etwas schwerer, weil mehr Code im Spiel läuft.

## 6. Wiederverwendung, Aufwand, Reihenfolge, Tests

### 6.1 Wiederverwendung

| Vorhanden | Zeilen | Wird |
|---|---|---|
| `native/common/channel.{h,c}`, `test_channel.c` | 348 | bleibt unverändert (Option `mp|io`) |
| `native/shim-spike/shim.c`, `flat.h`, `Makefile` | 241 | Grundgerüst Linux: Lazy-Init, `is_game`, Crash-Marker, `shim_state`, glibc-Prüfung; dazu kommen Hooks für GetNextCallback und Shutdown (+60) |
| `native/shim-windows/steam_api64_proxy.c`, `gen_def.py`, `test_gen_def.py`, `kernel32_imports.def` | 398 | Grundgerüst Windows: `orig_fn`, `DllMain` ohne Lader-Arbeit, `shim_state`; `gen_def.py` bekommt zwei weitere Stub-Namen; Importbibliothek um ws2_32-freie Teile (bcrypt, `CreateThread`, `MoveFileExW`, `CreateProcessW`) |
| `native/shim-windows/install/Setup-Shim.ps1`, `known-originals.txt`, `tools/windows/*.ps1` | 380 | Installer, um Relay-Rückbau erweitert (+40); vorher einmal mit pwsh parsen (nie gelaufen) |
| `native/shim-spike/labfake.c`, `harness.c` | 208 | Laborattrappe wächst um falsche Messages/Friends/User über AF_UNIX-Datagramme zwischen zwei Laborinstanzen (+250) |
| C#-Relay | 8 271 | **nicht als Code**, aber als Vorlage für jede Regel, als Testorakel (Vektoren für SRP, Ed25519, Paketformate) und als Interop-Gegenstelle im Labor; Packen und Signieren bleibt C# |
| C#-Tests | 3 812 | Liste der Fälle für die C-Tests (Härtung, Snapshot, Crash, Update, Client-Schleife) |

Neu, Schätzung: rund 5 000 Zeilen C (Plattformschicht 300, Steam 450, Handshake+Guard 550, Sitzung/Auto/Einladung/Status 1 000, Dateien 400, Snapshot 350, Crash 250, Update 1 400, JSON-Hilfen 300), rund 3 000 Zeilen C-Tests. Fremd eingebettet: BearSSL-Teilmenge (~1 500), Monocypher mit Ed25519 (~4 500), jsmn (~470), alle MIT/CC0/BSD.

### 6.2 Aufwand (Schätzung, Stunden)

| # | Teil | h |
|---|---|---|
| A0 | Gates im Labor (unten) | 16 |
| A1 | Plattformschicht (Thread, Zeit, Zufall, Dateien, Log) Linux+Windows, Start/Stopp, Hooks GetNextCallback/Shutdown | 24 |
| A2 | Steam-Bindung, Callback-Ring, Ausgangsschlange, Rich Presence, Einladung | 32 |
| A3 | SRP-6a + HMAC + Guard, Einbetten BearSSL, Vektoren gegen C# | 28 |
| A4 | Sitzung Host/Join, `auto` über `mp_control.json`, Bindungen, Status, Dateikanal | 40 |
| A5 | Weltkopie | 16 |
| A6 | Absturzberichte | 10 |
| A7 | Update: Transfer, Bündelprüfung (Monocypher), Installer mit Journal, Proxy-Tausch, MOMI, Exportprüfung | 48 |
| A8 | Installation/Rückbau Windows und Linux, Umstieg v5→v6 (v5-Installer-Erweiterung), Mod-Texte und IP-Feld weg | 24 |
| A9 | Laborattrappe Netzwerk, Interop mit C#-Relay, Fuzzing, Sanitizer | 32 |
| A10 | Windows-VM, Zwei-PC-Test, Fehlerbehebung | 32 |
| A11 | Doku, `nachpatch.sh` | 8 |
| | **Summe** | **310** (Spanne 260 bis 380) |

### 6.3 Reihenfolge

1. **A0 Gates zuerst**, jedes mit Abbruchregel:
   - A0.1: Linux-Labor `strace -f -e openat` plus `shim.log` mit Zeitstempeln. Kommt `InitFlat` vor dem Öffnen der Assets? (entscheidet den Nachhol-Weg in 3.2)
   - A0.2: Ruft das Spiel `SteamAPI_Shutdown` beim normalen Beenden, und welche Dateien hält es dann offen (Linux `/proc/<pid>/fd`, Windows-VM Process Monitor)?
   - A0.3: GetNextCallback-Hook mit echter Steam-Sitzung (zwei Konten): Kommen 1251 und 337 an, und bleibt das Spiel bei fremden IDs stabil?
   - A0.4: Messages und Friends aus einem zweiten Thread mit echtem Steam, 10 min, Overlay an.
   - A0.5: Windows-VM: Proxy mit Defender-Echtzeitschutz und mit Smart App Control (Evaluation und Enforcement); `CodeIntegrity`-Ereignisse 3076/3077 ablesen.
   - A0.6: Firewall-Abfrage für `FieldsOfMistria.exe` mit ICE an und aus.
   
   Scheitern A0.3 oder A0.4, ist Route A in dieser Form tot. Scheitert A0.5 in Enforcement, geht es auf Windows nur mit Codesignatur weiter (Risiko 2).
2. A1 → A2 → A3 → A4: danach Koop über Steam im Labor gegen das C#-Relay als Partner (C-Host mit C#-Joiner und umgekehrt).
3. A5, A6, dann A9 (Fuzzing und Sanitizer, bevor ein echter PC das sieht).
4. A7 und A8, dann A10.

### 6.4 Testplan

- **Offline (beide OS, ohne Spiel):** C-Unit-Tests mit ASan/UBSan, `test_channel` unverändert; Harness als `FieldsOfMistria` mit Attrappe. Zwei Harness-Prozesse verbinden sich über die Netzwerk-Attrappe (AF_UNIX-Datagramme sind unter Linux zuverlässig und geordnet) und spielen die C#-Testfälle nach: falscher Code (fünfmal, dann Sperre 30 s), Session full, Bindung und Rebind, Snapshot 64 MiB plus 1 Byte, Crash-Bericht-Takt, Update mit falscher Signatur, mit zu altem `seq`, mit `../`-Namen und abgebrochen und fortgesetzt. libFuzzer je Decoder mindestens 1 Stunde ohne Befund. Windows-Teil: mit clang/lld-link bauen, Exporte gegen `known-originals`-DLL mit `gen_def.py` prüfen.
- **Labor Linux (zwei Spielkopien, Attrappe):** wie heute `tools/lab.sh`, aber ohne `relay`-Kommando. SD1 bis SD8 und T5 (Reconnect) grün; Takt- und Bildzeiten gegen Schritt 0 (Plan, Abschnitt 9) ohne neue Ausreißer; 60 min Dauerlauf mit Snapshot alle 5 min, RSS flach. Dazu Interop: Laborinstanz a mit Shim, b mit C#-Relay (Dateikanal) über die Attrappe ist nicht möglich (das Relay spricht echtes Steam), darum Interop nur mit echtem Steam in A0.3/A10.
- **Windows-VM ohne GPU:** Das Spiel läuft dort vermutlich nicht (Annahme). Geprüft wird darum mit einer Harness-EXE namens `FieldsOfMistria.exe` gegen die echte `steam_api64_orig.dll` ohne Steam: Proxy lädt, Forwarder gehen, Thread startet nach `InitFlat`, Shutdown-Hook stoppt in unter 2 s, Installer-Journal mit Absturz an jeder Stufe (Prozess hart beenden) rollt zurück, `MoveFileExW` auf die geladene DLL, MOMI-Lauf mit Logprüfung, Defender und Smart App Control (A0.5), `Setup-Shim.ps1` Install/Check/Uninstall/Repair, „Dateien überprüfen“ nachgestellt (Original zurückkopieren).
- **Zwei-PC-Test (Host Linux mit Steam, Laptop Windows mit Steam, zwei Konten):** Einladung bei laufendem und bei geschlossenem Spiel, Beitritt mit Code, falscher Code, eine Stunde Spielen, Snapshot, Deckel zu und auf, Energiesparmodus, Spiel auf einer Seite hart beenden (der Partner meldet sich ab, der Crash-Marker greift erst beim zweiten Mal), Update-Bündel v6.0.0→v6.0.1 mit Installation beim Beenden, danach „Dateien überprüfen“ und `Koop reparieren`.

## 7. Die drei größten Risiken

| # | Risiko | Gegenmaßnahme |
|---|---|---|
| 1 | **Ein C-Fehler im Netzteil beendet das Spiel**, mitten im Spieltag, ohne dass die Mitspielerin etwas tun kann. Fremde Eingaben kommen vom Partner (Pakete, Bündel) und von Dateien; dazu kommen Nebenläufigkeit (zwei Threads, Steam aus zwei Threads, Annahme) und der Crash-Reporter des Spiels | Kleine Parser-Fläche: Zustände nur durchreichen, JSON nur flach mit festem Token-Budget. Feste Grenzen wie im Relay, Fuzzing und alle Sanitizer vor dem ersten echten Lauf, Gate A0.4. Crash-Marker mit Schwelle zwei, damit eine Absturzschleife ausgeschlossen ist. Das C#-Relay bleibt Notbetrieb. Auch dann bleibt der Unterschied zu heute: Ein Fehler kostet das Spiel, nicht nur das Relay |
| 2 | **Windows blockt die unsignierte Proxy-DLL** (Smart App Control in Enforcement, Belegzitat in Abschnitt 5) oder Defender stellt sie unter Quarantäne. Weil `steam_api64.dll` ein statischer Import ist, startet das Spiel dann gar nicht. Smart App Control kann nach der Evaluationsphase von selbst auf Enforcement wechseln (Microsoft, gleiche Seite) | `Setup-Shim.ps1` liest `HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy\VerifiedAndReputablePolicyState` (0 aus, 1 Enforce, 2 Evaluation; Microsoft „App Control for Business“, Beleg) und installiert bei 1 nicht. Bei 2 warnt es. Das Spiel lässt sich immer über Steam „Dateien überprüfen“ retten (steht in LIES-MICH). Dauerhafte Lösung: die DLL signieren (Microsoft Artifact Signing; Kosten und Identitätsprüfung offen, nicht entschieden). Gate A0.5 entscheidet vor dem Bau |
| 3 | **Update-Installation hängt an zwei unbelegten Verhalten:** Shutdown-Hook wird gerufen und Spieldateien sind dann frei, oder `InitFlat` kommt vor dem Öffnen der Assets. Dazu kommt: Fehlt der Proxy nach einem Spiel-Update, gibt es keine Verbindung und damit kein automatisches Update | Gates A0.1 und A0.2 vor A7, Journal mit Rückrollen, drei Versuche, dann `Setup.bat`. Exportprüfung vor dem Proxy-Tausch. Für „Proxy weg“ gibt es den festen Handweg `Koop reparieren` mit dem Paket des Hosts, der ehrlich als Handweg dokumentiert ist |

Weitere, kleiner: Wegfall von UDP (kein Koop ohne Steam oder Internet), Steam-Aufrufe mit `steam_dead` nach dem Shutdown, Umstieg v5→v6 braucht vorher eine v5-Installer-Erweiterung, die Laborattrappe muss Steam-Netzwerkverhalten nachbilden (Abweichung von echtem SDR), Sentry meldet Shim-Abstürze an den Hersteller.

## 8. Belegt, Annahme, offen (kurz)

- **Belegt:** Importe und Exporte der Windows-EXE und -DLL (Depot, `llvm-readobj`), keine `.bind`-Sektion, EXE importiert `bcrypt.dll` und `WS2_32.dll`; alle Relay-Zahlen und -Regeln mit Datei:Zeile oben; P0 und Schritt 0 aus dem Plan; Austausch einer geladenen DLL per `MoveFileEx` und Smart-App-Control-Verhalten bei unsignierten Binärdateien (Microsoft Learn, 06.12.2026).
- **Annahme:** Steam aus zwei Threads, unbekannte Callback-IDs harmlos fürs Spiel, `Shutdown` wird beim Beenden gerufen, Reihenfolge `InitFlat` vor Assets, „Dateien überprüfen“ lässt Zusatzdateien liegen, ICE aus vermeidet die Firewall-Abfrage, das Spiel läuft nicht in einer VM ohne GPU.
- **Offen:** Dauer eines MOMI-Laufs, Kosten der Codesignatur, Steam-Verhalten bei fremden Messages-Sitzungen im Spielprozess (Overlay, „spielt gerade“).

Übersprungen: keine Messung, kein Bau, keine Prüfung von Valves Thread-Doku (nicht über die erlaubten Werkzeuge erreichbar); die Alternative „C# als native Bibliothek“ ist nur erwähnt, nicht ausgearbeitet.
