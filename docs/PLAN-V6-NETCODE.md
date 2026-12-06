# PLAN V6: Netcode über einen In-Process-Shim

Stand: 06.12.2026. Plan auf Basis statischer Analyse (nm, readelf, objdump, strings), der GML-Referenz, der Mod- und Relay-Quellen und sechs Recherchen. Nichts davon ist im laufenden Spiel geprüft. Jede Zahl trägt die Marke (Beleg) oder (Schätzung). Ersetzt die erste Fassung vom 06.12.2026, die unter dem Verbot von Spieleingriffen stand; der Routenvergleich A bis E und der reine Dateikanal als Dauerlösung sind gestrichen, der Dateikanal bleibt nur als Rückfall.

## 1. Entscheidung

1. Ein kleiner C-Shim läuft im Spielprozess, geladen auf Linux per `LD_PRELOAD` aus der Steam-Startoption und auf Windows als Proxy-`steam_api64.dll` (eine Datei, der Shim-Code steckt darin); er fängt nur `SteamAPI_ISteamUserStats_SetAchievement` ab und reicht alles andere unverändert durch.
2. GML spricht mit dem Shim über ein vorhandenes Builtin: `steam_unlock_achievement("mp|io|...")` trägt Daten hinein, der Shim schreibt Antworten und Status in einen festen GML-Puffer, dessen Adresse GML über `buffer_get_address` mitschickt; er schreibt nur synchron während dieses Aufrufs, es gibt keinen Thread im Shim. `steam_achievement_is_unlocked` wird nicht benutzt.
3. Netzwerk, Steam-Transport, SRP und Snapshots bleiben im C#-Relay; der Shim ist eine Brücke über Loopback-UDP zum Relay, kein zweiter Netzwerkstack.
4. Der Mod prüft den Kanal beim Start mit einem Echo und wählt ihn einmal je Sitzung: bestanden gleich Shim, sonst der heutige Dateikanal. Im Lauf gibt es keinen Wechsel; ein Kanalfehler wird gemeldet und die Sitzung neu aufgebaut. Das Relay nimmt je Sitzung genau eine lokale Quelle.
5. Der Netcode wird in Stufen umgebaut: Stufe 1 das heutige JSON über den Kanal, Stufe 2 (kompakt) nur nach Messung; Stufe 3 und Transport im Prozess sind Backlog nach 6.0.0. Vor P1 steht ein Go/No-Go aus den vorhandenen pf-Zahlen (Abschnitt 8, Schritt 0); jede Stufe wird im Labor gemessen, bevor die nächste beginnt.
6. Kein SDL- oder Frame-Hook in 6.0.0: Der Mod ruft den Shim genau einmal je Sync-Tick auf, damit kein Shim-Code auf dem Render-Pfad läuft und nichts am Steam-Overlay hängt.

## 2. Ausgangslage und Nutzervorgaben

Spiel: Fields of Mistria, AppID 2142790, Build 25915137, Rust-Engine mit eigener GML-VM, Binary gestrippt, PIE, BIND_NOW, RUNPATH `$ORIGIN`, DT_NEEDED `libsteam_api.so`, `libSDL3.so.0`, `libfmodstudio.so.14`, glibc bis 2.39 (Beleg: readelf, objdump). Steam-Importe: 26 Funktionen, alle über GOT-Slots mit je einer Aufrufstelle, außer `ManualDispatch_GetNextCallback` (zwei), kein ISteamFriends (Beleg: nm -D, readelf -r). GML kennt genau 7 `steam_*`-Builtins, alle liefern bool oder nichts (Beleg: strings der Namenstabelle, grep im Spiel-GML).

Mod heute: GML in `mod/gml` (Einstieg MpBoot.gml, Manager MpManager.gml, Labor MpLab.gml), Austausch über `out.json`/`remote.json` in `momi_mp` (tmpfs), Relay in C#/.NET 10 (4 529 Zeilen Quelle, 3 812 Zeilen Tests, LiteNetLib UDP, eigene Steam-Flat-API-Bindung, SRP-6a; Beleg: wc -l). Kosten: Tick 4 bis 5 ms Mittel aus Labor P1 auf 5.1 (Beleg: MODLOG.md:192), nicht aufgeschlüsselt nach Datei, JSON und Scans; die pf-Felder `js/fw/rd/jp` existieren, Zahlen fehlen (Beleg: MpManager.gml:171-199, MODLOG.md:545). Nutzlast laufend 1 233 B, Herzschlag 808 B, 320-Event-Deckel 28 344 B offline (Beleg: MODLOG.md:543). Ziel 6.0.0: Datei-I/O im Sync-Tick auf 0 (`fw`/`rd`). Die frühere Marke unter 0,5 ms je Bild bleibt Fernziel; Stufe 1 allein erreicht sie nicht, weil `json_stringify`/`json_parse`, Scans und Anwenden bleiben.

Nutzervorgaben wörtlich: "direkten spieleingriff erlauben... wenn neues updates rauskommt patch ich auch... soll zuverlässig und schnell laufen, soll auf windows und linux laufen" und "du darfst die windows binarys laden... game von mir aus auch mit proton starten und debugen". Weiter verboten: Spieldateien ausliefern; `SteamAPI_Init` auf dem echten PC fälschen (nur Labor). Jeder update-fragile Teil braucht eine dokumentierte Nachpatch-Prozedur und einen Selbsttest beim Start mit automatischem Rückfall auf den Dateikanal. Rollen: Host auf Linux/Steam, Mitspielerin auf einem Windows-Laptop.

## 3. Kanal

Builtin und Richtung (Beleg: Disassembly 3ce930, 3cebc0, Wrapper 6780b0):
- Hinein und heraus über ein Builtin: `steam_unlock_achievement(name)`. Der GML-String wird per CString::new (alloc, memcpy, Suche nach innerem NUL) an `SteamAPI_ISteamUserStats_SetAchievement(pchName)` gegeben; keine Längengrenze, inneres NUL löst einen unwrap-Panic aus. Der Shim erkennt das Präfix `mp|`, verarbeitet die Nachricht, schreibt Antworten und Status noch während desselben Aufrufs per memcpy in den GML-Puffer (Adresse im Namen) und gibt false zurück, damit das Spiel kein `StoreStats` nachschickt. Namen ohne Präfix gehen ans Original.
- Der Rückgabewert von `steam_unlock_achievement` ins GML ist nicht verfolgt (unbelegt, das Spiel nutzt ihn nie) und wird nicht verwendet: Die Annahme-Quittung steht als Zähler `seq` im Pufferkopf, den GML nach jedem Aufruf liest. `GetAchievement` und `steam_achievement_is_unlocked` bleiben unberührt, Statusbits gibt es nicht.
- Nicht verwendet: `steam_on_deck`, `steam_in_big_picture_mode` (vom Spiel an 14 beziehungsweise 2 Stellen für UI ausgewertet, werden unverändert durchgereicht), `GetCurrentGameLanguage` (nur einmal beim Start und aus GML nicht erreichbar).

Puffer: GML legt einmal einen festen Puffer an (`buffer_create(..., buffer_fixed, 1)`), schreibt Magic und Kapazität bei Offset 0 und hält ihn bis Sitzungsende (kein `buffer_grow`, kein `buffer_delete`). Der Shim liest vor jedem Schreiben den Magic mit `process_vm_readv` (Windows `VirtualQuery`) und schreibt per `process_vm_writev` auf den eigenen Prozess (EFAULT statt SIGSEGV); fehlt der Magic oder ist die Adresse nicht lesbar und beschreibbar, schreibt er nichts und zählt `drop`. Ob beide Aufrufe im SLR-Container erlaubt sind, ist unbelegt (P0 Punkt 5). Layout in `native/common/channel.h`: Kopf aus acht u32 (little-endian, 32 Byte, GML setzt jedes Feld mit vier `buffer_read(buffer_u8)` zusammen; Offsets 0 bis 28): magic `0x3142504D`, cap (GML schreibt beide einmal), dann vom Shim count, used (Bytes der Nachrichten samt NUL), `seq` (angenommene Sendungen), `drop` (verworfene), proto, up; ab Byte 32 `count` NUL-terminierte Nachrichten. Was nicht mehr hinter die bereits geschriebenen passt, bleibt in der Queue; hinter `cap` wird nie geschrieben. GML liest sie mit `buffer_read(buffer, buffer_string)` bis NUL (belegt: file_utils.gml:6; `buffer_u8` belegt: Grid.gml:1027). `buffer_u32` kommt im Spiel-GML nicht vor und ein Lesen fester Länge mit `buffer_text` ist unverifiziert, beides wird nicht gebraucht; P0 Punkt 3 testet `buffer_u32`/`buffer_string` trotzdem. `channel.h`, `channel.c`, `test_channel.c` sind auf diese Form umzustellen.

Format: Stufe 1 trägt das heutige JSON unverändert; NUL kommt in JSON nicht vor, daher der NUL-Terminator. Nachrichten über 65 524 Byte verwirft der Shim ganz (ein abgeschnittenes JSON wäre unbrauchbar) und zählt sie in `drop` (heute höchstens 28 KB, Beleg oben). Name: `mp|io|<adresse dezimal ohne Exponent>|<kapazität>|<nutzlast>`; die Nutzlast ist JSON, leer (nur entleeren) oder `!echo <nonce>` (Selbsttest). Der Spike in `native/shim-spike` nutzt dasselbe Präfix und Pufferlayout (`mp|io|...`), antwortet aber mit einem Echo statt mit Relay-Nachrichten.

Takt: Genau ein `mp|io`-Aufruf je Sync-Tick sendet und entleert alle wartenden Nachrichten; kein Poll je Bild und kein Mengenbudget, weil angewandt ohnehin nur im Sync-Tick wird (PLAN-REALTIME.md:150) und nur der neueste Zustand zählt (jeder Zustand trägt alle unbestätigten Events, Beleg: MpMutations.gml:17-20, 322-354). Kosten je Aufruf: VM-Dispatch, RefCell, Arc-Clone, CString-Alloc und memcpy, zwei indirekte Calls, dazu nicht blockierendes `sendto`/`recvfrom` auf Loopback; für 20 KB im Mikrosekundenbereich (Schätzung, P0 misst).

Selbsttest beim Mod-Start: ein `mp|io|<adresse>|<kapazität>|!echo <nonce>` senden und bis 60 Bilder auf die Nonce im Puffer warten; `proto` im Kopf muss gleich sein. Kein Echo, falscher Inhalt oder Versionsabweichung: Kanal `file` für die Sitzung, eine Logzeile. Der Kanal wird einmal je Sitzung gewählt und im Lauf nicht gewechselt. Fehler im Lauf (Magic-Fehler, `seq` steht trotz Senden, kein Echo auf den Ping im 500-ms-Herzschlag über 180 Bilder) werden in verarbeiteten Spielbildern gezählt, nicht in Millisekunden: Nach einer Lücke (Bildzeit über 1 s, etwa Sleep) setzt der Zähler zurück, und vor dem Fehlerurteil wird das Echo einmal wiederholt. Dann meldet der Mod den Kanalfehler (Log, `mp_status.json`, Host-Log "partner perf" mit Grund und Kanal) und die Sitzung wird neu aufgebaut, der Selbsttest läuft erneut. Ist `Setup-Shim` installiert (Marker-Datei in `%LOCALAPPDATA%` beziehungsweise der Linux-Konfig) und der Selbsttest scheitert, zeigt der Mod einmal je Sitzung eine `create_notification` ("Schneller Kanal aus: Setup-Shim-Pruefen doppelklicken", Wortlaut mit `design:ux-copy`). Die Build-ID steht nur im Log, nie als Sperre.

Schnittstelle in GML: `mp_channel_send(str) -> bool` (ein `mp|io`-Aufruf, true wenn `seq` stieg), `mp_channel_recv() -> str|undefined` (liest den Puffer), `mp_channel_kind() -> "file"|"shim"`. Umzustellen sind genau zwei Stellen: MpManager.gml:263-276 (`mp_out_commit`, `save_text_file`) und MpManager.gml:389-399 (`mp_read_state`, `file_exists`/`read_text_file`); die Messung `by/js/fw/rd/jp` bleibt. Neue Builtin-Namen brauchen Zeilen in `tools/gmlcalls.allow`, sonst meldet `tools/gmlcheck.sh` sie.

Rückfall Datei: Der Dateikanal bleibt vollständig erhalten und ist Standard, solange der Selbsttest nicht bestanden ist. Statusdatei, Steuerdatei, client_id und Snapshots bleiben in Stufe 1 und 2 auf Dateien.

## 4. Loader je OS

### Linux (Host)
Das Spiel läuft im Steam Linux Runtime 4.0 (pressure-vessel, Container-glibc 2.41, Host 2.44; Beleg: Steam-Logs, appinfo.vdf, strings der Container-libc). Startoption in Steam, Overlay bleibt erhalten:
```
LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}$HOME/.local/share/momi/libmpshim.so" %command%
```
Der Shim liegt unter dem Home-Pfad, weil das echte Home im Container wahrscheinlich geteilt wird (pressure-vessel `--share-home` Standard, Mountliste nicht per Lauf geprüft, P0 Punkt 5); `/tmp` ist dort nicht zuverlässig sichtbar. Die Variable gilt für die ganze von Steam gebaute Kommandozeile, nicht nur für das Spiel; der Shim bleibt in Fremdprozessen inaktiv (Abschnitt 5, Lazy-Init). Build mit Symbolobergrenze GLIBC_2.39, Prüfung nach dem Bauen: `objdump -T libmpshim.so | grep -o 'GLIBC_[0-9.]*' | sort -uV`. Kein Dateiersatz im Spielordner; eine eigene `libsteam_api.so` über RUNPATH `$ORIGIN` ist nur Notlösung, falls der Preload im Container nicht ankommt (unbelegt, erste Laborprüfung mit `LD_DEBUG=libs` oder `/proc/<pid>/maps`); sie übersteht weder Verify noch Update und ist unerprobt, also erst im Labor zu beweisen. "Dateien überprüfen" und Updates berühren die Startoption nicht.

### Windows (Mitspielerin)
Variante: eine Proxy-`steam_api64.dll` im Spielordner (der Shim-Code steckt darin, keine zweite Mod-DLL), Original umbenannt in `steam_api64_orig.dll`. Die `.def` exportiert `SteamAPI_ISteamUserStats_SetAchievement` als echten Stub (Original per GetProcAddress aus `steam_api64_orig.dll`, Auflösung lazy beim ersten Aufruf, nicht in DllMain; Namen ohne `mp|` gehen unverändert weiter), alle übrigen Namen als Forwarder. Winsock startet lazy beim ersten `mp|io`, unter dem Loader-Lock läuft nichts (Microsoft verbietet LoadLibrary in DllMain). Begründung: statischer Import, Laden garantiert, kein Injektor-Muster für Virenscanner, für eine Nicht-Technikerin ein Doppelklick auf den Installer (Beleg: Muster SmokeAPI/UltimateProxyDLL). Zweitweg: `version.dll`- oder `winmm.dll`-Proxy, falls EXE oder SDL3.dll den Namen importieren; überlebt "Dateien überprüfen", braucht aber Stubs statt Forwarder. Verworfen: Starter mit Suspended-Injektion (Virenscanner, Wine-Probleme, Startoption je Nutzerin).

"Dateien überprüfen": Steam stellt die Original-`steam_api64.dll` wieder her, `steam_api64_orig.dll` bleibt liegen, der Mod ist stumm und läuft über den Dateikanal, bis `Setup-Shim-Pruefen.bat` erneut lief (wahrscheinlich, keine Quelle für genau diesen Fall). Der Installer ist Pflichtlieferung von P2 (Abschnitt 9); eine Starter-Verknüpfung gibt es nicht, das Spiel startet über Steam. Legt Defender den Proxy in Quarantäne, startet das Spiel gar nicht: `LIES-MICH-WINDOWS.txt` (oben) und die Fehlermeldung nennen den Weg zurück (Steam, Rechtsklick, Eigenschaften, Lokale Dateien, Spieldateien überprüfen, das legt das Original zurück).

Nachpatch nach Spiel-Update (beide OS). Entscheidend ist, was der Shim braucht: auf Linux die Importliste, auf Windows die SHA-256 der `steam_api64.dll`; die Build-ID geht nur ins Log, und ob die Builtins noch gehen, entscheidet allein der Selbsttest.
1. `tools/nachpatch.sh` (Lieferung von P1) liest die Build-ID aus `appmanifest_2142790.acf` (Log), vergleicht `nm -D --undefined-only FieldsOfMistria | grep Steam` mit `native/expected-imports.txt` (die 26 Symbole), prüft die glibc-Obergrenze von `libmpshim.so` und gibt "nichts zu tun" oder "Shim neu bauen: <Grund>" aus.
2. Windows: `Setup-Shim.ps1` prüft die SHA-256 gegen `known-originals.txt`; bei UPDATED nennt die Fehlermeldung die SHA, die Mitspielerin schickt sie, der Host trägt sie nach einmaliger Prüfung ein. Das Depot braucht er nur, wenn Importe der EXE fehlen. Eine Exportprüfung (Proxy enthält alle Namen) gibt es nur, wenn sie gebaut wird.
3. Optional im Labor: Echo kommt, Magic-Prüfung grün, `pf.fw` und `pf.rd` gleich 0 (Spike-Skript aus Abschnitt 8).
4. Bei Abweichung Shim und Proxy neu bauen.

| Update-Art | Aufwand |
|---|---|
| nur Inhalt, Importe und `steam_api64.dll` gleich | keiner; `nachpatch.sh` meldet "nichts zu tun" |
| neue `steam_api64.dll`, bekannte Exporte | SHA eintragen, Paket neu bauen (Minuten) |
| Steam-Importe neu oder entfernt | Shim und Proxy neu bauen, Labor-Echo (Stunden) |
| Builtins geändert, Selbsttest scheitert | P0 wiederholen (Tage) |

## 5. Laufzeit

Sprache: C11, ein Quelltext für beide OS, Winsock-Unterschiede in etwa 25 Zeilen `#ifdef` (Beleg: Microsoft-Portierungsleitfaden). Keine CRT-Abhängigkeit auf Windows (`-ffreestanding`, Importbibliotheken für kernel32 und ws2_32 per `llvm-dlltool`).

Kein Thread: Der Shim arbeitet nur innerhalb des `mp|io`-Aufrufs: nicht blockierendes `sendto` an Loopback (O_NONBLOCK, Windows `FIONBIO`), dann `recvfrom` in einer Schleife bis EWOULDBLOCK, die Antworten kommen in den GML-Puffer. Kein Ringpuffer, kein Trylock, kein Watchdog; ein Relay-Ausfall zeigt sich in GML am fehlenden Echo und stehenden `seq`. Die Frage, aus welchem Thread das Spiel die Builtins ruft, stellt sich für den Shim nicht.

Lazy-Init: `LD_PRELOAD` gilt für die ganze Kette (steam-launch-wrapper, reaper, pressure-vessel, Hilfsprozesse), auch auf der Host-glibc-Seite. Der Konstruktor tut deshalb nichts außer der `dlsym`-Auflösung; Socket, Log und Crash-Marker entstehen erst beim ersten `mp|io`-Aufruf, und nur wenn `/proc/self/exe` auf `FieldsOfMistria` endet (Windows: Hauptmodul `FieldsOfMistria.exe`, nichts in DllMain, Winsock lazy). Sonst bleibt der Shim ein reiner Durchreicher. Abnahme: `shim.log` nennt genau eine pid.

Absturz-Isolation: Der Shim parst nur die Kopfzeile (Präfix, Kommando, zwei Zahlen) und kopiert Bytes; feste Puffer, `strnlen` mit Obergrenze, Adress- und Magic-Prüfung vor jedem Schreiben in GML-Speicher. Alles, was Fehler werfen kann (JSON, Netz, Steam-Callbacks, Snapshots), bleibt im Relay, dessen Fehlerbehandlung heute jeden Fehler fängt (Beleg: RelayHost.cs, Program.cs). Der Shim pumpt keine Steam-Callbacks und berührt die ManualDispatch-Pipe des Spiels nicht. Crash-Marker gegen Absturzschleifen: Beim Lazy-Init legt der Shim `momi_mp/shim.starting` an und löscht sie nach dem ersten erfolgreichen Echo. Findet er die Datei beim Start vor (das Spiel starb davor, etwa nach Update, Steam-Beta oder Defender-Eingriff), lädt er inaktiv (reines Durchreichen, eine Logzeile), der Mod bekommt kein Echo und läuft über Datei. Aufheben nur bewusst: Linux `make shim-reset`, Windows `Setup-Shim-Pruefen.bat`. Abnahme: Marker liegt, zweiter Start läuft normal über Datei.

Labor-Modus: Der Fake gehört nicht in den produktiven Shim. Eine eigene Bibliothek `libmpshim_labfake.so` fälscht `SteamAPI_InitFlat` und bedient die ManualDispatch-Funktionen, `GetHSteamPipe` und die Accessoren (`SteamUserStats_v013`, `SteamApps_v009`, `SteamUtils_v010`, `SteamScreenshots_v003`) mit nicht-null Werten, die Getter liefern false (kein Deck, kein Big Picture), `ManualDispatch_GetNextCallback` liefert false; `lab.sh` lädt sie zusätzlich zum Shim (zwei Preload-Einträge). Der produktive Shim hat keinen Fake-Zweig und keine Umgebungsvariable. Alle Importe des Linux-Binaries sind im Fake durchzugehen; die Prüfung `cmpl $-1,0x10(client)` vor jedem Steam-Aufruf ist ungeklärt (P0 Punkt 1 beweist am `SetAchievement`-Zähler, dass das Builtin den Fake-Client bis in den Shim durchläuft).

Brücke zum Relay: Loopback-UDP-Datagramme, nur auf 127.0.0.1 gebunden. Port: Das Relay bindet Port 0 und schreibt ihn nach `momi_mp/shim_port`; der Shim liest die Datei beim Init und nach jedem Sendefehler, so überstehen Relay-Neustart und Portkonflikte (Hyper-V/WSL reservieren Ports) die Sitzung. Windows: `SIO_UDP_CONNRESET` per `WSAIoctl` ausschalten und WSAECONNRESET (10054) als nicht fatal behandeln (Test in `test_channel`/`harness`). Latenz etwa 10 bis 15 µs je Hop (Beleg: ipc-bench, Fremdmessung); Shared Memory erst, wenn eine Messung die Brücke als Engpass zeigt. Relay-Änderung: Schnittstelle `ILocalChannel` mit `FileChannel` (heutiges Verhalten) und `SocketChannel`, sechs Aufrufstellen (RelayHost: `ReadCurrentTextSharedAsync`, `WriteRemoteIfChanged`, `OutFileWatcher.WaitAsync`; RelayClient: dieselben drei in SendLoop/ReceiveLoop), Konstruktoren nehmen den Kanal statt `outPath`/`remotePath`, etwa 100 bis 150 Zeilen C# (Schätzung), ohne Arbitrierung. Pflicht: `SteamSetup.GameAlive` prüft heute die Schreibzeit von `out.json`/`mp_control.json` (Beleg: SteamSetup.cs:14-16) und muss die Shim-Verbindung mitzählen. Quelle je Sitzung: Das Relay beachtet `out.json` erst, wenn binnen 5 s nach Sitzungsstart kein Shim-Datagramm kam (Schätzung); ab dem ersten Shim-Datagramm gilt nur der Shim, eine Altdatei mit hohem `t` vom Vorlauf wird ignoriert, Antworten gehen an den Shim. Relay zu Relay bleibt unverändertes JSON, darum Mischbetrieb (eine Seite Datei, eine Shim) ohne Änderung am Partner.

Build je OS:
- Linux: `gcc -shared -fPIC -O2 -fvisibility=hidden`, dlsym(RTLD_NEXT) für Originale, glibc-Prüfung wie oben. Werkzeuge vorhanden.
- Windows: `clang --target=x86_64-pc-windows-msvc -ffreestanding -fshort-wchar` plus `lld-link /dll /def:` plus `llvm-dlltool`; alles vorhanden. Belegt ist nur ein Muster-Proxy mit 1 059 reinen Forwardern auf `steam_api64_o.dll` (PE32+, nie gestartet); der Proxy mit `SetAchievement`-Stub, ws2_32-Import und dem einheitlichen Namen `steam_api64_orig.dll` ist neu zu bauen. mingw-w64, zig, steamcmd sind nicht nötig. Nicht vorhanden: ein Lauf unter Windows oder Wine. Erforderliche Freigaben: Windows-Depot über die Steam-Konsole (Abschnitt 7); optional GitHub Actions (Push nur mit Freigabe).
- Relay: `dotnet publish` self-contained für win-x64 und linux-x64 wie heute (Beleg: tools/package.sh).

## 6. Netcode in Stufen

Gültig bleibt aus dem alten Plan: Host-autoritativ, Events verlässlich und geordnet mit Ack (`ea`/`mp_ev_trim`, gebaut), Dirty-Erkennung über Signatur (`mp_out_due`), Snapshot über Datei plus Relay-Chunks, Versionierung mit `proto_major/minor` (neu, heute nur `sv: 2`). Einfacher wird: kein Doorbell-Problem (GML pollt jedes Bild), keine Überschreibung von `remote.json` (jede Nachricht kommt an), kein `_fresh`-Textvergleich, kein 50/100-ms-Watcher-Netz auf der Shim-Seite (Beleg: OutFileWatcher.cs:12-14). Teuer bleibt: `json_stringify`/`json_parse` in GML, die Scans (`mp_scan_storage` bis 5 bis 7 ms, Beleg: MODLOG.md:196), der Tick alle 3 Bilder, der Geist-Puffer von 6 Bildern.

| Stufe | Inhalt | Gewinn (Schätzung) | Abnahme im Labor |
|---|---|---|---|
| 1 | heutiges JSON über `mp_channel_send/recv`, Echo-Selbsttest, Fehlerzähler; Relay mit zweiter Quelle und GameAlive über Verbindung; Herzschlag und Ack unverändert | `fw`+`rd` je Tick auf 0 (heute 0,1 bis 1 ms je Seite auf tmpfs, auf Windows mit Defender mehr und mit Ausreißern); Watcher-Latenz 1 bis 100 ms entfällt; Bytes unverändert | `pf.fw`=`pf.rd`=0, `mp_channel_kind()`="shim" auf a und b, SD1 bis SD8 und T5 (Reconnect) grün, `by` unverändert, Spiel ohne Shim fällt auf Datei; `js/jp` auf beiden Seiten gemessen |
| 2 (bedingt) | Kompaktformat für Avatar, Pfad, NPC-Positionen (eine Zeile, Felder in fester Reihenfolge, Formatkennung im ersten Zeichen, Empfänger liest JSON und Kompaktform parallel) | laufend 1,2 KB auf 0,1 bis 0,2 KB je Tick; ms-Gewinn gleich dem Anteil `js`+`jp`; nur wenn Stufe 1 `js`+`jp` über 1 ms je Tick zeigt | `by` laufend unter 300 B, Geisttest glatt, `jp` sinkt messbar, Mischbetrieb mit Stufe-1-Partner läuft |

Abnahme-Matrix Stufe 1: shim/shim, shim/Datei, Datei/shim und neuer Mod mit altem Relay ohne SocketChannel (Selbsttest scheitert, Datei), jede Paarung mit Ack-Zeit und T5 gemessen; Relay beenden und neu starten bei laufendem Spiel (Kanalfehler gemeldet, Spiel stabil); auf dem Windows-Laptop Akku mit Energiesparmodus, Deckel zu und auf, Sleep/Resume bei laufender Sitzung (Kanal bleibt shim oder der Fehler wird gemeldet, Partnerzustand kommt nach dem Aufwachen wieder). Das Relay setzt `PROCESS_POWER_THROTTLING` per `SetProcessInformation` aus, damit der Effizienzmodus seinen 10-ms-Takt nicht bremst.

Backlog nach 6.0.0 (eigene Pläne, PLAN-REALTIME): Status und Steuerung über den Kanal, Events ohne Dauerwiederholung, Interest Management je Ort, Uhrabgleich, Transport im Prozess (widerspräche Abschnitt 1 Punkt 3).

Binärkodierung aus dem alten Plan (Varint, Bitmasken, zstd) entfällt für den GML-Weg: GML hat kein base64, kein `chr`, kein `string_byte_at` (Beleg: Namenstabelle); Binärdaten gingen nur über den Puffer mit `buffer_read(u8/u32/f32)`, und das lohnt erst, wenn Stufe 2 nicht reicht.

## 7. Proton-Labor

Depot: 2142791 ist das Windows-Depot (Manifest 4096513097437897078, 321 MB Download, 657 MB installiert; Beleg: appinfo.vdf). Beschaffung, erst wenn das echte Spiel aus ist und der Nutzer den Download freigibt: `steam://open/console`, dann
```
download_depot 2142790 2142791 4096513097437897078
```
Ergebnis unter `~/.local/share/Steam/steamapps/content/app_2142790/depot_2142791`. Die Manifest-GID stammt aus dem lokalen appinfo-Cache und muss zum aktuellen Build passen; "Access Denied" ist möglich (wahrscheinlich, Community-Quellen).

Start: nicht per `umu-run` (lädt beim ersten Lauf steamrt4 herunter, verstößt gegen die Download-Regel), sondern mit Steams vorhandenem Runtime, Rezept ungetestet:
```
STEAM_COMPAT_DATA_PATH=<Labor-Prefix> STEAM_COMPAT_CLIENT_INSTALL_PATH=~/.local/share/Steam \
SteamAppId=2142790 SteamGameId=2142790 \
~/.local/share/Steam/steamapps/common/SteamLinuxRuntime_4/_v2-entry-point --verb=waitforexitandrun -- \
"<Proton-GE>/proton" waitforexitandrun "<Depot-Kopie>/FieldsOfMistria.exe"
```
In derselben gamescope-Hülle wie `tools/lab.sh` (headless, SDL x11); ob Wine/winex11 mit OpenGL dort läuft, ist unbelegt. Ohne Steam setzt Proton-GE `lsteamclient=d`, die Spiel-DLL bleibt unverändert, der Proxy wird wie unter Windows aus dem Anwendungsordner geladen (Beleg: proton-Skript Zeilen 1420-1432).

Geprüft wird dort, in dieser Reihenfolge: (1) `objdump -p FieldsOfMistria.exe`: importiert die EXE `steam_api64.dll` und `SteamAPI_InitFlat`, welche System-DLLs importieren EXE und SDL3.dll, gibt es eine `.bind`-Sektion (Steam-DRM-Wrapper, dann Plan anpassen); (2) Exportliste der echten `steam_api64.dll` gegen die Musterliste (1 059 Namen) vergleichen, Proxy neu erzeugen; (3) Spiel startet mit dem Proxy (Forwarder plus `SetAchievement`-Stub, Shim ohne Relay) normal; (4) mit laufendem Relay kommt das Echo, Magic-Prüfung grün; (5) Ersetzte DLL wiederherstellen und Installer-Lauf prüfen; (6) Namenstabelle (`steam_*`, `buffer_*`, `string_*`) der Windows-EXE per `strings` gegen Linux vergleichen.

## 8. Spike P0

Dateien (im Worktree angelegt, ungetestet im Spiel):
- `native/shim-spike/shim.c`, `flat.h`, `Makefile`: Preload-Spike mit Interposition von `SetAchievement`, Zählern, Magic- und Adressprüfung, Log unter `momi_mp/shim.log`; der Labor-Fake (`InitFlat`, ManualDispatch) wird in `labfake.c` ausgegliedert und als `libmpshim_labfake.so` gebaut; `make test` prüft die glibc-Obergrenze und läuft gegen `libsteam_api_stub.c` (Original-Ersatz) und den `harness.c` ohne Spiel.
- `native/common/channel.h`, `channel.c`, `test_channel.c`: Kanalkern ohne libc und ohne Allokation, für beide OS; umzustellen auf NUL-terminierte Nachrichten und den Kopf mit `seq`/`drop` aus Abschnitt 3.
- `native/shim-windows/steam_api64_proxy.c`, `fake_steam.c`, `fake_exports.txt`, `install/`, `ci/`: Windows-Proxy nach Abschnitt 4 (eine DLL, `SetAchievement` als Stub), erst nach dem Depot vollständig.
- `mod/gml/MpLab.gml` (noch zu schreiben): `mp_lab_chan_start(n)`, `mp_lab_chan_result()` nach dem Muster `mp_lab_ghost_rec` (Beleg: MpLab.gml:887-948), registriert in `mp_lab_register`, Aufruf über `tools/mmapi.py`; kein `mp_lab_io_bench`, die Zahlen für Schritt 0 liefern die vorhandenen pf-Felder.
- `tools/lab.sh`: `MISTRIA_LAB_SHIM=<pfad>` setzt `LD_PRELOAD` nur für das Spiel, `MISTRIA_LAB_FAKE_STEAM=1` lädt zusätzlich `libmpshim_labfake.so` (geändert, ungetestet; auf zwei Preload-Einträge umzustellen).

Messpunkte, Schritt 0 ohne Labor, der Rest im Labor (Instanz a, Port 7778 erst, wenn der andere Lauf frei ist):
0. Go/No-Go ohne neuen Code: `js/fw/rd/jp` aus einer vorhandenen Sitzung ablesen (Host-Log "partner perf" oder `mp_lab_session`/`partner_pf`, beide Seiten). Go nur, wenn `fw`+`rd` plus Watcher-Wartezeit auf mindestens einer Seite über etwa 1 ms je Tick liegen oder Windows ohne den Kanal spürbar ruckelt; sonst startet P1 nicht, der Dateikanal bleibt und der Shim entfällt (Relay-Refactoring bleibt).
1. Erreicht `steam_unlock_achievement("mp|io|<adresse>|<kapazität>|!echo x")` den Shim (Zähler), auch im Fake-Client (Option<Client> null heißt kein Aufruf, Beleg: 3ce975; Prüfung `cmpl $-1,0x10(client)` ungeklärt)?
2. `buffer_get_address`: Typ (integer oder float), String-Form (Dezimal ohne Exponent), exakt darstellbar, liegt in `/proc/self/maps`, Magic steht dort, bleibt über 10 000 Bilder gleich?
3. Kommt das Echo per memcpy an, steigt `seq`, liest GML den Kopf (`buffer_u8`, zusätzlich `buffer_u32` getestet) und den Text per `buffer_read(buffer_string)` korrekt?
4. Laufzeit: Round-Trip GML->Shim->GML für 100 B, 1 KB, 20 KB über 1 000 Aufrufe (Mittel, p50, Max per `get_timer()`); Ziel unter 0,5 ms je Sync-Tick für 20 KB.
5. Container: `/proc/<pid>/maps` zeigt `libmpshim.so`, der Shim-Pfad ist sichtbar, `process_vm_readv` und `process_vm_writev` sind erlaubt, das Spiel startet über Steam ohne Fehler in Container-Hilfsprozessen, `shim.log` nennt genau eine pid (im Labor ohne Container nur Vorprüfung; Echtprüfung beim nächsten Steam-Start mit `STEAM_LINUX_RUNTIME_VERBOSE=1`).

Abbruchregel: Scheitert 1, 2 oder 3, gibt es keinen Rückkanal; dann bleibt der Dateikanal Dauerlösung, Stufe 2 läuft über Dateien, Abschnitt 4 und 5 entfallen bis auf das Relay-Refactoring. Scheitert 4 (über 0,5 ms), wird der Puffer auf `buffer_read(u8)`-Binär umgestellt, bevor Stufe 2 beginnt. Scheitert 5 am Preload, wird erst die `libsteam_api.so`-Notlösung im Labor bewiesen (übersteht weder Verify noch Update, unerprobt), sonst bleibt der Dateikanal; sind `process_vm_*` gesperrt, gilt nur ein Abgleich gegen `/proc/self/maps` oder der Dateikanal.

## 9. Phasen

| Phase | Inhalt | Aufwand (Schätzung) | In 6.0.0 |
|---|---|---|---|
| P0 Spike | Schritt 0 (Go/No-Go) und Abschnitt 8, Linux-Labor; Spike-Code liegt vor, es ist vor allem Laborzeit | Laborzeit | Entscheidung |
| P1 Kanal Linux | Shim produktiv (synchron ohne Thread, Lazy-Init, Crash-Marker), GML `mp_channel_*`, Relay `ILocalChannel`, `shim_port` und GameAlive, Startoption, Selbsttest, Allowlist, `tools/nachpatch.sh`, Tests | 1 bis 1,5 Wochen | ja, nur bei Go |
| P2 Windows | Depot holen, Prüfungen aus Abschnitt 7, Proxy (eine DLL) aus echter Exportliste, Installer nach unten, Defender-Test und Proton-Lauf | 1,5 bis 2,5 Wochen, ein Lauf auf dem echten Laptop nötig | ja, wenn P2-Abnahme grün; sonst Windows über Dateikanal |
| P3 Stufe 2 (Option) | Kompaktformat heiße Pfade | 1 bis 2 Wochen, nur wenn `js`+`jp` über 1 ms | nur falls gemessen nötig |

P2-Pflichtlieferung Installation (Mitspielerin, ein Doppelklick): (1) `Setup.ps1` ruft als Schritt 7/7 `Setup-Shim.ps1 -Action Install` und scheitert dabei nicht hart (Fehler: Hinweis, Mod läuft über Datei weiter); (2) `Uninstall.ps1` ruft `-Action Uninstall` und legt die Original-DLL zurück; (3) `tools/package.sh` kopiert `shim/` (Proxy, `known-originals.txt`) und `install/`; (4) `Setup-Shim-Pruefen.bat` (`-Action Check -Repair`, ohne Rückfrage per Read-Host) für Update und Reparatur; (5) `Unblock-File` auf den Proxy vor dem Kopieren. Abnahme: frisches Windows-Paket, genau ein Doppelklick auf `Setup.bat`, danach Proxy da und Echo im Log; zweiter Lauf mit aktivem Defender-Echtzeitschutz.

Summe bis 6.0.0 ohne P3: 3 bis 4 Wochen plus Laborzeit für P0 (Schätzung, nach den Streichungen von Thread, zweiter DLL und Quellenwechsel). 6.0.0 enthält: Kanal auf beiden OS mit Dateirückfall, Stufe 1, Nachpatch-Prozedur, Installer Windows, Labor-Rezepte. Stopppunkt: Nach P1 ist der Host-Teil nutzbar und Windows läuft unverändert über Dateien. Stufe 3 und Transport im Prozess sind Backlog (Abschnitt 6).

## 10. Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| `buffer_get_address` liefert keine Rohadresse oder der Puffer wandert | P0 Punkt 2 vor allem anderen; Magic plus Abbildungsprüfung; Rückfall Datei als Dauerlösung |
| Falsche Adresse, Schreiben in fremden Speicher, Spielabsturz beider Spieler | Shim schreibt nur synchron im Builtin-Aufruf, nur nach Magic (`process_vm_readv`) und `process_vm_writev`, feste Längen; Fuzzing der Kopfzeile vor dem ersten Live-Einsatz |
| Absturzschleife durch den Shim (Spiel-Update, Steam-Beta, Defender-Eingriff): Mitspielerin kann weder spielen noch den Fehler beheben, der Host müsste die Startoption von Hand entfernen | Crash-Marker `momi_mp/shim.starting` (Abschnitt 5): Marker beim Start vorhanden heißt inaktiv und Datei; Aufheben nur bewusst; Abnahme: Marker liegt, zweiter Start läuft normal |
| Inneres NUL im Namen löst unwrap-Panic aus | Nur JSON und ASCII-Kopfzeilen, keine Binärdaten im String; GML kann NUL nicht prüfen (kein `chr`), darum Regel statt Prüfung |
| Ohne Shim erreichen `mp|`-Namen die echte Steam-API (Log-Einträge, bei Ok `StoreStats`) | Selbsttest vor dem ersten Sync-Aufruf; ohne Echo wird außer dem Echo selbst nichts gesendet |
| Preload kommt im SLR-Container nicht an, oder wird in Steam-Hilfsprozessen geladen | Prüfung mit `/proc/<pid>/maps`; Shim bleibt außerhalb von `FieldsOfMistria` inaktiv (Lazy-Init); Notlösung eigene `libsteam_api.so` erst nach Laborbeweis, sonst Dateikanal |
| Host-glibc 2.44 zieht Symbole über 2.41 | Obergrenze 2.39 per objdump-Prüfung im build.sh |
| Windows: fehlender Export im Proxy, Spiel startet nicht | Installer tauscht nur nach Exportprüfung (sofern gebaut); "Dateien überprüfen" stellt das Original wieder her |
| Windows: "Dateien überprüfen" oder Update macht den Mod stumm, unsichtbar für die Mitspielerin | Selbsttest meldet `file`, einmalige `create_notification`, Grund im `mp_status.json` und Host-Log, `Setup-Shim-Pruefen.bat` |
| Unsignierter Proxy von Defender/SmartScreen gemeldet oder in Quarantäne (dann startet das Spiel nicht) | Reiner Forwarder ohne Injektion, `Unblock-File` im Installer, Weg zurück in LIES-MICH und Fehlermeldung, Test mit aktivem Defender in P2; ein veröffentlichter Hash hilft nicht |
| `SteamSetup.GameAlive` hält das Spiel für tot | Verbindungszähler in GameAlive vor Stufe 1 |
| Relay-Absturz oder Neustart, Portkonflikt (Hyper-V/WSL reservieren Ports), WSAECONNRESET beendet das Lesen | Relay bindet Port 0 und schreibt `momi_mp/shim_port`, Shim liest sie bei Init und nach Sendefehler; `SIO_UDP_CONNRESET` aus, 10054 nicht fatal (Test in harness); Kanalfehler wird gemeldet, Spiel bleibt stabil |
| Sleep, Deckel zu, Energiesparmodus oder Effizienzmodus des Relays lassen das Echo ausbleiben | Zeitüberschreitung in Spielbildern, Lücke über 1 s setzt zurück, Echo einmal wiederholt, `PROCESS_POWER_THROTTLING` aus; Abnahme in Abschnitt 6 |
| Altes `out.json` mit hohem `t` aus dem Vorlauf schlägt den Shim-Zustand | Quelle je Sitzung, nicht je Nachricht: ab dem ersten Shim-Datagramm zählt nur der Shim (Abschnitt 5); Test mit `out.json` t=5000 bei laufendem Relay |
| Gewinn von Stufe 1 klein, weil JSON und Scans dominieren | Go/No-Go in P0 Schritt 0 aus vorhandenen pf-Zahlen; `js/jp` in Stufe 1 messen, Stufe 2 nur nach Zahl; Scans sind eigenes Thema (PLAN-REALTIME) |
| Mod und Shim driften (Protokoll, Update) | Protokollnummer im Pufferkopf, SHA-256 beziehungsweise Importliste in `known-originals.txt` und `tools/nachpatch.sh`; Build-ID nur im Log; Abweichung heißt Datei |
| Sentry-Crash-Reporting meldet Shim-Abstürze an den Hersteller | Im Labor `SENTRY_DSN` leer setzen (Wirkung unbelegt); Shim-Fehler zuerst im Labor ausfuzzen |
| SSA 2.G/4.B und EULA 1.1(iii)/(v) verbieten Modifikation und Reverse Engineering ohne Zustimmung | Nur private Nutzung bis zur schriftlichen Rückfrage bei NPC Studio; keine Spieldateien ausliefern; keine Rechtsberatung |

## 11. Belegt, wahrscheinlich, unbelegt

Belegt (Quelle):
- 7 `steam_*`-Builtins, nur zwei nehmen einen String; Marshalling über CString::new ohne Längengrenze, Panic bei innerem NUL (Disassembly 3ce930, e40210, Strings bei 0x104d02).
- 26 Steam-Importe über GOT, je eine Aufrufstelle, außer `ManualDispatch_GetNextCallback` (zwei); `InitFlat`-Fehlschlag wird nur geloggt, Builtins werden No-ops (readelf -r, 3f933f, 3ce975).
- `GetCurrentGameLanguage` nur einmal beim Start, aus GML nicht erreichbar (Aufrufkette 59ead5, 6023c0, 5a2e59).
- `steam_on_deck` wird jedes Bild zweimal aufgerufen und steuert UI (Input.gml:35,89; 14 Stellen).
- Dateischnittstelle an genau zwei Stellen (MpManager.gml:263-276, 389-399); Tick alle 3 Bilder (MpBoot.gml:68).
- Namenstabelle ohne base64, `chr`, `string_byte_at`; mit `buffer_get_address`, `buffer_peek`, Typen u8 bis f64 (strings der Laborkopie).
- Lesewege im Spiel-GML: `buffer_read(buffer_string)` bis NUL (file_utils.gml:6) und `buffer_u8` (Grid.gml:1027); `buffer_u32` kommt nur in MpLab.gml vor, `buffer_text` wird nur geschrieben (file_utils.gml:19).
- Spiel läuft im SLR-4.0-Container, keine Startoption gesetzt, Overlay per LD_PRELOAD (Steam-Logs, localconfig.vdf, Valve-Doku).
- Container-glibc 2.41, Host 2.44, Binary bis 2.39 (strings, objdump -T).
- Depot-IDs und Manifest (appinfo.vdf, eigener Parser).
- Muster-Proxy mit 1 059 reinen Forwardern lokal mit clang/lld-link als PE-DLL gebaut (ohne Stubs, nie gestartet); Loader-Lock-Regel (Microsoft-Doku).
- Relay: 6 Aufrufstellen, GameAlive über Dateizeit, kein Auto-Update-Code, LiteNetLib-Port prüft Schlüssel (RelayHost.cs, RelayClient.cs, SteamSetup.cs:14-16, RelayListener.cs).
- SSA und EULA Wortlaut (store.steampowered.com/subscriber_agreement, fieldsofmistria.com/eula).

Wahrscheinlich:
- Home im Container geteilt (pressure-vessel-Strings, `--share-home` Standard); die Mountliste wurde nicht per Lauf geprüft.
- `SDL_GL_SwapWindow` einmal je Bild (statisch); im Plan nicht genutzt.
- Startoptionen laufen über /bin/sh (Arch-Wiki, Seite blockiert).
- "Dateien überprüfen" stellt Originale wieder her und lässt Zusatzdateien liegen (Community-Quellen).
- Loopback-Latenz 10 bis 15 µs (Fremdmessung, nicht auf diesem PC).
- Stufen-Gewinne (Abschnitt 6) und Aufwände (Abschnitt 9).

Unbelegt:
- `buffer_get_address` liefert eine Rohadresse als exakte Zahl, Typ (integer oder float) und String-Form offen, stabil über die Sitzung (P0 Punkt 2).
- GML-Rückgabewert von `steam_unlock_achievement` (Ergebnis von `store_stats`, `xor $1`); der Plan nutzt ihn nicht.
- `buffer_u32` und `buffer_read(buffer_string)` für Puffer im Speicher in dieser VM (P0 Punkt 3).
- Preload kommt im Container im Spielprozess an, Shim-Pfad dort sichtbar, `process_vm_readv`/`process_vm_writev` im SLR-Container erlaubt (P0 Punkt 5).
- Fake-Client: alle Importe des Linux-Binaries bedient, Prüfung `cmpl $-1,0x10(client)` vor Steam-Aufrufen ungeklärt (P0 Punkt 1).
- Windows-EXE importiert `steam_api64.dll`, keine `.bind`-Sektion, gleiche Namenstabelle (Depot fehlt).
- Proxy mit SetAchievement-Stub läuft unter Windows oder Wine (nie gestartet), auch mit aktivem Defender.
- Proton unter gamescope headless mit OpenGL.
- Anteil von `fw/rd` an den 4 bis 5 ms (P0 Schritt 0).
- Wirkung von leerem `SENTRY_DSN`.

## 12. Bewusst weggelassen

- Kein SDL-, FMOD- oder Frame-Hook, kein Hook in die GML-Builtin-Tabelle (gestrippt, update-fragil).
- Kein Shared Memory, kein eigener Netzwerkstack im Prozess, kein Port von SRP oder LiteNetLib nach C vor P5.
- Keine Binärkodierung mit Varint/zstd auf dem GML-Weg, solange Stufe 2 reicht.
- Kein Umbau der Scans, des Tick-Intervalls, des Geist-Puffers oder der Snapshot-Übertragung (eigene Pläne).
- Kein Auto-Update des Shims, kein Codesignatur-Zertifikat, kein Anti-Cheat, kein Voice-Chat, nicht mehr als vier Spieler.
- Backlog nach 6.0.0: Stufe 3 (Status, Steuerung, Events einmalig, Interest Management, Uhr) und Transport im Prozess; eigene Pläne, kein Teil von 6.0.0.
- Kein Dateiersatz im Linux-Spielordner außer als Notlösung; kein Spiel, Labor, Steam oder Relay wurde für diesen Plan gestartet.
