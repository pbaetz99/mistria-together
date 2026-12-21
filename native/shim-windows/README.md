# Windows-Ladeteil: steam_api64.dll als Proxy

Zweck: Auf Windows lädt der Proxy das Netzteil in den Spielprozess und gibt dem Mod den Speicherkanal dorthin, ohne Datei-Umweg
(`docs/PLAN-V6-INPROCESS.md` 1.1 bis 1.4, `docs/PLAN-V6-NETCODE.md`). Er ist das Gegenstück zum Linux-Ladeteil `../shim-spike/shim.c`.
Gleicher Kanal wie unter Linux (`../common/channel.h`): `steam_unlock_achievement("mp|io|...")` landet in
`SteamAPI_ISteamUserStats_SetAchievement`, der Proxy gibt den Namen an `../common/channel.c` und `false` zurück; die Antwort
steht danach in der Umgebungsvariable `MOMI_MP_IN`, die der Proxy per `SetEnvironmentVariableW` setzt (UTF-8 nach UTF-16 mit
`MultiByteToWideChar`). Grenze je Nachricht 32 700 Byte, weil eine Umgebungsvariable unter Windows höchstens 32 767 Zeichen
fasst (Microsoft-Doku, Plan Abschnitt 3 und 11). `SteamAPI_InitFlat` lädt das Original lazy und schreibt im Spielprozess
`%LOCALAPPDATA%\FieldsOfMistria\momi_mp\shim_state`. Lazy-Init beim ersten `mp|`-Aufruf nur in `FieldsOfMistria.exe`, mit
Crash-Marker `shim.starting` und Slot-Selbsttest. Alle übrigen Exporte, auch `GetAchievement`, sind reine Forwarder auf
`steam_api64_orig.dll`. Fehlt der Proxy oder besteht der Selbsttest nicht, nutzt der Mod weiter den Dateikanal.

Netzteil (S10b, 08.12.2026), dieselben vier Haken und dieselben Regeln wie unter Linux:

- `SteamAPI_InitFlat`: nach dem echten Aufruf `shim_state` (`loaded|inactive pid=<p> init=<r> net=<n> [netv=<version>]`, `n` =
  `loading`, dann `none`, `up`, `rollback`, `inactive`, `abi_mismatch` oder `load_failed`) und Start des Ladethreads. Der liest
  `%LOCALAPPDATA%\MistriaMultiplayer\net\current`, lädt von dort `mpnet-<version>.dll` mit vollem Pfad (`LoadLibraryExW`, Suche nur in diesem Ordner und
  System32) und ruft `mpnet_start` (`../net/mpnet.h`). `DllMain` setzt nur den Stapel-Cookie und legt die Sperren an: kein Thread,
  keine Datei, kein Laden unter der Ladesperre.
- `SteamAPI_ManualDispatch_GetNextCallback`: echter Aufruf zuerst, dann Callbacks 1251, 1252, 337 in einen Ring mit 16 Plätzen.
- `SteamAPI_Shutdown`: wartet höchstens 500 ms auf `mpnet_stop`, nimmt `steam_mu` höchstens 200 ms, erst dann das echte `Shutdown`.
  Die Haken rufen nach `InitFlat` nie `GetProcAddress` (das wartet auf die Ladesperre, die das Laden des Netzteils hält).
- Marker `net\running` mit Schwelle zwei, Rückroll von `net\current` auf `net\last_good`: wie in `../shim-spike/README.md`,
  nur liegt der Marker unter Windows neben `net\current` in `%LOCALAPPDATA%\MistriaMultiplayer\net\` und nicht in `momi_mp\`.
  Eine Datei `momi_mp\net.running` im Datenbaum des Spiels liest der Ladeteil nie (Harness-Fall `rollback`).
  Aufheben eines gesperrten Netzteils: `MistriaMultiplayer\net\running` löschen (gehört in die Reparatur von S15 Windows).
- Rückroll hat keine Untergrenze im Ladeteil: Ein frühes unsauberes Ende stellt `net\current` auf `net\last_good` zurück.
  Pflicht für den Updater (S17): Ein Update, das nicht rückgängig gemacht werden darf (Sicherheitsfix), löscht `net\last_good`
  und die alte `mpnet-<alt>.dll`. Dann bleibt der Ladeteil auf der neuen Version, nach zwei frühen Enden ist das Netzteil aus
  statt auf der alten Version (Harness-Fall `rollback`).
- Update (AP-23): Beim sauberen Shutdown mit `momi_mp\update\staged.json` startet der Ladeteil den Einbau-Helfer
  (`rundll32 ...mpnet-<v>.dll,mpnet_install`), der nach dem Spielende einbaut; ein neues Spiel wartet bis 200 s auf die Sperre
  `Local\MistriaTogetherGame`. `update\installed.pending` zählt Starts nach einem Einbau, der dritte ohne Bewährung startet `undo`.
- Das Netzteil bekommt den Speicherkanal über `mp_host.chan_take`/`chan_put` (`chan_msg_max` 32 700). Vor dem ersten `mp|`-Aufruf
  des Mods kommt dort nichts und wird nichts angenommen.
- Ordner des Netzteils: `%LOCALAPPDATA%\MistriaMultiplayer\net\` (`current`, `last_good`, `mpnet-<version>.dll`), wie in Plan 1.1,
  also außerhalb des Datenbaums des Spiels (`FieldsOfMistria\`): Dorthin schreiben die Dateifunktionen des Spiels und später das
  Netzteil ungeprüfte Bytes des Partners (`momi_mp\update\`). Ein `momi_mp\net\` wird nie gelesen (Harness-Fall `load`). Der Ladeteil
  legt den Ordner nicht an, das macht das Setup. `shim_state` und `shim.log` bleiben in `momi_mp\`: Sie steuern nichts.
- Für das Setup (S15, S20): `net\current` ist eine Zeile ASCII ohne BOM (`[IO.File]::WriteAllText` mit `UTF8Encoding($false)`).
  Mit BOM oder in UTF-16 lehnt der Ladeteil den Namen ab (`net=load_failed`), das Spiel läuft dann ohne Netzteil.
- Abweichung von Linux: keine Prüfung von Besitzer und Rechten der Netzteil-Datei (bräuchte advapi32), nur „normale Datei, keine
  Verknüpfung“. Der Linux-Ladeteil liest weiter `momi_mp/net/` (S09, S15); ob er umzieht, ist offen.

Unter Wine belegt (Proton-Labor, S54, 08.12.2026): `environment_get_variable` der Windows-EXE sieht den Slot, den der Proxy
mit `SetEnvironmentVariableW` setzt, bis 32 700 Byte. Auf echtem Windows bleibt das offen (S23b).

Stand 08.12.2026 (S10b): gebaut mit `make` (clang + lld-link, freistehend, gehärtet wie das Netzteil), `make test` grün unter Wine
(Harness mit Platzhaltern für Original und Netzteil; alle 1 050 Forwarder lösen sich gegen die echte Depot-DLL auf). Im Proton-Labor
lief die normale DLL mit `steam_api64_orig.dll` bis zum Titel und die Labor-Variante mit sauberem `Shutdown`
(`docs/v6-gates-2026-12-06.md`, Abschnitte „S54“ und „S10b“). **Nie unter Windows gelaufen** (VM: S21). Der Kanal ist auf dem
Host getestet (`../common/test_channel.c`, auch mit der Windows-Grenze).

## Dateien

| Datei | Inhalt |
|---|---|
| `../common/channel.c`, `channel.h` | Kanal-Kern, C11, ohne libc, Mutex per Makro (pthread oder CRITICAL_SECTION); Protokoll im Kopf von `channel.h` |
| `../common/test_channel.c` | Host-Test (gcc, ASan/UBSan, ein Thread-Lauf) |
| `steam_api64_proxy.c` | Proxy: die vier Haken, Ladethread, Marker und Rückroll, `shim_state`, Slot per `SetEnvironmentVariableW`, Marker `MPSHIM-PROXY-1` |
| `Makefile` | `make` (Produkt- und Labor-DLL, Prüfung), `make check`, `make test` (Harness unter Wine) |
| `check_exports.sh` | Exportliste gegen `../expected-imports.txt` und die Depot-DLL; die Härtung prüft `../net/win/check_hardening.sh` |
| `measure_proxy.c` | Mess-Variante für den Zwei-PC-Termin S23b: dieselben Bau-Schalter und dieselbe Exportliste, schreibt nur `mt_measure.log`, kein Netzteil, kein Kanal (Abschnitt „Mess-Variante“) |
| `harness_win.c`, `stub_orig.c`, `fakenet_win.c` | nur Test: Spiel-Platzhalter, Platzhalter für das Original und für das Netzteil (Fälle wie `../shim-spike/harness.c`) |
| `gen_def.py` | schreibt `steam_api64.def` (Forwarder) aus PE-DLL, ELF-`.so` oder einer älteren `.def` |
| `test_gen_def.py` | Selbsttest für `gen_def.py` |
| `fake_steam.c`, `fake_exports.txt` | nur Labor-Variante: Attrappen für 22 Steam-Funktionen (dazu die vier Haken des Proxys) |
| `kernel32_imports.def` | die erlaubten Importe (nur KERNEL32); daraus entsteht die Importbibliothek, ein anderer Aufruf lässt sich nicht binden |
| `build.md` | Bauen und Prüfen, andere Bauwege |
| `ci/shim-windows.yml` | GitHub-Workflow, nicht aktiv |
| `install/Setup-Shim.ps1`, `install/known-originals.txt` | Einrichtung auf dem Laptop |

Paketlayout (muss `tools/package.sh` später so zusammenstellen): neben `Setup.ps1` und `Common.ps1` liegt
`Setup-Shim.ps1`, dazu der Ordner `shim\` mit `steam_api64.dll` (der gebaute Proxy) und `known-originals.txt`.
`Setup-Shim.ps1` nutzt die vorhandenen Helfer aus `tools/windows/Common.ps1` (Find-GameDir, Assert-GameClosed, Step/Ok/Warn).

## Einrichtung auf dem Laptop

```
Setup-Shim.ps1                      einrichten: Original sichern (steam_api64_orig.dll, SHA256 in %LOCALAPPDATA%\MistriaMultiplayer\shim-state.json), Proxy einsetzen
Setup-Shim.ps1 -Action Check        Zustand prüfen und Reparatur anbieten (-Repair: ohne Rückfrage)
Setup-Shim.ps1 -Action Uninstall    Original zurücklegen
```

Check erkennt: OK, RESTORED (Steam hat nach "Spieldateien überprüfen" das Original zurückgelegt), UPDATED (Spiel-Update
mit anderer DLL), OUTDATED (älterer Proxy), BROKEN (Original fehlt oder verändert), NOTINSTALLED, MISSING.
Eine DLL, deren SHA256 nicht in `known-originals.txt` steht, wird nie angefasst. `Setup-Shim.ps1` ist **nicht
ausgeführt und nicht einmal auf Syntax geprüft** (kein pwsh/powershell auf diesem PC); Stil und Aufbau folgen
`Setup.ps1`, aber vor dem ersten Lauf muss es auf dem Laptop (oder mit `pwsh`) einmal geparst werden.

## Mess-Variante für S23b (nur Log)

`make` baut zusätzlich `build/measure/steam_api64.dll` aus `measure_proxy.c`: freistehend, gehärtet und geprüft wie der Proxy
(`make check`: Härtung, 19 Importe nur aus KERNEL32, Exportliste gleich der des Proxys), aber ohne Netzteil, ohne Kanal und ohne
eine Datei des Ladeteils. `mp|`-Aufrufe des Mods gehen unverändert an das Original. Sie schreibt `mt_measure.log` neben die EXE des
Spiels: Callbacks 1251, 1252 und 337 mit Abständen (nie deren Bytes), die Abstände der Aufrufe des `GetNextCallback`-Hakens je
Sekunde, Handles und gemappte Sichten auf `assets.zip` eine Sekunde nach dem Laden der DLL (A0.7) und die Reihenfolge von
`Shutdown`-Haken, Thread-Ende und `DLL_PROCESS_DETACH`. Das Format steht im Kopf der Quelldatei. Das Log enthält nur Kleinbuchstaben,
Ziffern und `= _ . , -`, also keinen Pfad, keinen Namen und keine SteamID (Harness-Fall `measure`, 30 Prüfungen unter Wine, darunter „keine Ziffernfolge ab 16 Stellen“). Die Abfrage zu `assets.zip` läuft bis zum
Beenden weiter (alle 5 s, je Sekunde solange etwas offen ist) und schreibt nur Änderungen. In einem fremden Prozess, etwa dem Relay der
Live-Version, das die DLL aus dem Spielordner lädt, reicht sie nur durch und schreibt nichts (`harness.exe foreign` im Ordner `measure`).
Anleitung für den Termin: `docs/v6/s23b/ANLEITUNG.md`. Die DLL trägt den Marker `MPSHIM-PROXY-1 measure`: `Setup-Shim.ps1` hält
sie nie für das Original. **Nie unter Windows gelaufen**, nie Teil eines Pakets.

## Nachpatch nach einem Spiel-Update

1. Neue Build-ID in `appmanifest_2142790.acf` lesen; Windows-Depot 2142791 mit der neuen Manifest-ID in der Steam-Konsole laden
   (`download_depot 2142790 2142791 <manifest>`).
2. SHA256 der neuen `steam_api64.dll` bilden. Steht sie schon in `install/known-originals.txt`, ist nichts zu bauen:
   weiter bei 7.
3. Sonst: `python3 -I gen_def.py <neue>/steam_api64.dll -o steam_api64.def` und den Unterschied zur alten `.def` lesen
   (neue oder fehlende Namen). Der Kopf der `.def` nennt Quelle und SHA256.
4. Prüfen, dass die neue EXE die zwei abgefangenen Funktionen noch importiert und noch `steam_api64.dll` lädt:
   `llvm-readobj --coff-imports <neue>/FieldsOfMistria.exe | grep -E "steam_api64|Achievement"`.
5. Proxy neu bauen und prüfen: `make test DEPOT=<Ordner mit der neuen steam_api64.dll>` (`build.md`), dazu der Kanal-Test.
6. SHA256 der neuen DLL mit Build-ID und Datum an `known-originals.txt` anhängen (alte Zeilen bleiben, falls die
   Mitspielerin noch nicht aktualisiert hat).
7. Proton-Labor-Test (unten), danach Paket neu bauen.
8. Laptop: `Setup-Shim.ps1 -Action Check -Repair`. Solange der Proxy nicht passt, läuft der Mod über den Dateikanal.

## Proton-Labor-Test (nur Labor, gelaufen 08.12.2026)

Voraussetzung: Windows-Depot geladen. Alles in einem eigenen Ordner unter `~/.cache` (am 08.12. `~/.cache/mistria-lab-proton`),
nichts in `~/.local/share/FieldsOfMistria` oder der echten Steam-Installation. Startzeile, Beenden, Ordneraufbau und Messwerte
stehen in `docs/v6-gates-2026-12-06.md`, Abschnitt „S54“.

1. Depot-Kopie nach `<Labor>/home/.local/share/Steam/steamapps/common/Fields of Mistria/` kopieren; dort `steam_api64.dll` in
   `steam_api64_orig.dll` umbenennen und die **Labor-Variante** des Proxys (`build/lab/steam_api64.dll` aus `make`) als
   `steam_api64.dll` ablegen. Mod mit `MISTRIA_LAB_HOME=<Labor>/home tools/deploy.sh` einbauen (MOMI nimmt die Windows-Kopie an).
2. Start mit dem `proton`-Skript einer Kopie von Proton-GE, ohne `umu-run` und ohne Steam-Runtime-Container (kein Download),
   in der gamescope-Hülle von `tools/lab.sh`. `MP_LAB_FAKE_STEAM=1` gehört nur in diese Zeile: Ohne Steam würde die echte DLL
   beim Start scheitern, das Spiel hätte keinen Steam-Client und die `steam_*`-Builtins täten nichts.
3. Prüfen in einer Welt: `MISTRIA_LAB=<Labor> python3 -I tools/mmapi.py a mp_lab_shim_io 1000 20000 32700` (dritter Wert: Grenze
   je Nachricht, ohne ihn gilt die Linux-Grenze 65 524 B und `limit_ok` ist unter Windows falsch).
4. Wie unter Linux: kein echtes Steam, kein Konto, kein Join-Code im Labor.

## Offene Punkte

- Proxy nie unter Windows gelaufen, Skript nie ausgeführt (VM: S21, Setup: S15). Unter Wine belegt: Forwarder, Haken, Laden des
  Netzteils, Marker, Rückroll. Offen auf echtem Windows: Laden mit CFG, `MoveFileExW` gegen einen Leser ohne `FILE_SHARE_DELETE`
  (der Proxy versucht es 100 ms lang), Verhalten von `ExitProcess`, wenn der Netz-Thread noch lebt.
- Depot vom 06.12.2026: Die EXE lädt `steam_api64.dll` statisch, hat keine `.bind`-Sektion, die DLL exportiert 1 054 Namen.
- Das echte Netzteil (`../net`, `make win`) hat noch kein `mpnet_start`; der Ladeteil lädt es und meldet `load_failed` (Harness-Fall
  `load`). Mit echtem Steam lief der Proxy nie (S23a/S23b); im Labor ohne Steam ruft das Spiel kein `Shutdown`, der Marker
  `net\running` bleibt dann bis zum nächsten sauberen Ende oder 120 s Laufzeit liegen (so geplant, Plan 1.2).
- `environment_get_variable` der Windows-EXE und `SetEnvironmentVariableW` auf echtem Windows (unter Wine belegt, siehe oben);
  Kosten je Aufruf dort (unter Wine gemessen, Werte in `docs/v6-gates-2026-12-06.md`).
- Aufruf von `Setup-Shim.ps1 -Action Check` bei jedem Start (Starter-Verknüpfung oder Verbindungsprogramm) ist nicht verdrahtet.
- Defender/SmartScreen-Verhalten bei einer unsignierten DLL ist offen; Weitergabe nur der eigenen DLL, nie von Spieldateien.
  Die EULA verbietet dem Wortlaut nach Modifikation ohne Zustimmung (Recherche), eine Rückfrage bei NPC Studio steht aus.
- Zwei Threads im Spiel: ob Steam-Builtins nur vom Hauptthread kommen, ist unbelegt; der Kanal sperrt deshalb kurz.
