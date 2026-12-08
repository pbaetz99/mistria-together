# Windows-Shim (Skelett): steam_api64.dll als Proxy

Zweck: Auf Windows soll der Mod ohne Datei-Umweg mit dem Verbindungsprogramm reden (siehe `docs/PLAN-V6-NETCODE.md`).
Gleicher Kanal wie unter Linux (`../common/channel.h`): `steam_unlock_achievement("mp|io|...")` landet in
`SteamAPI_ISteamUserStats_SetAchievement`, der Proxy gibt den Namen an `../common/channel.c` und `false` zurück; die Antwort
steht danach in der Umgebungsvariable `MOMI_MP_IN`, die der Proxy per `SetEnvironmentVariableW` setzt (UTF-8 nach UTF-16 mit
`MultiByteToWideChar`). Grenze je Nachricht 32 700 Byte, weil eine Umgebungsvariable unter Windows höchstens 32 767 Zeichen
fasst (Microsoft-Doku, Plan Abschnitt 3 und 11). `SteamAPI_InitFlat` lädt das Original lazy und schreibt im Spielprozess
`%LOCALAPPDATA%\FieldsOfMistria\momi_mp\shim_state`. Lazy-Init beim ersten `mp|`-Aufruf nur in `FieldsOfMistria.exe`, mit
Crash-Marker `shim.starting` und Slot-Selbsttest. Alle übrigen Exporte, auch `GetAchievement`, sind reine Forwarder auf
`steam_api64_orig.dll`. Fehlt der Proxy oder besteht der Selbsttest nicht, nutzt der Mod weiter den Dateikanal.

Unter Wine belegt (Proton-Labor, S54, 08.12.2026): `environment_get_variable` der Windows-EXE sieht den Slot, den der Proxy
mit `SetEnvironmentVariableW` setzt, bis 32 700 Byte. Auf echtem Windows bleibt das offen (S23b).

Stand: gebaut (clang + lld-link, P1 offline 06.12.2026) und statisch geprüft; die Labor-Variante lief am 08.12.2026 mit der
echten Windows-EXE unter Proton-GE (`docs/v6-gates-2026-12-06.md`, Abschnitt „S54“), **nie unter Windows**. Der
Kanal ist auf dem Host getestet (`../common/test_channel.c`, auch mit der Windows-Grenze). Die Brücke (UDP-Loopback zum
Verbindungsprogramm) fehlt noch; die Schnittstelle dafür sind `mp_chan_take_out` und `mp_chan_put_in`.

## Dateien

| Datei | Inhalt |
|---|---|
| `../common/channel.c`, `channel.h` | Kanal-Kern, C11, ohne libc, Mutex per Makro (pthread oder CRITICAL_SECTION); Protokoll im Kopf von `channel.h` |
| `../common/test_channel.c` | Host-Test (gcc, ASan/UBSan, ein Thread-Lauf) |
| `steam_api64_proxy.c` | Proxy: InitFlat laden und `shim_state` schreiben, SetAchievement abfangen, Slot per `SetEnvironmentVariableW`, Marker `MPSHIM-PROXY-1` |
| `gen_def.py` | schreibt `steam_api64.def` (Forwarder) aus PE-DLL, ELF-`.so` oder einer älteren `.def` |
| `test_gen_def.py` | Selbsttest für `gen_def.py` |
| `fake_steam.c`, `fake_exports.txt` | nur Labor-Variante: Attrappen für 24 Steam-Funktionen |
| `kernel32_imports.def` | Importbibliothek für den clang-Weg |
| `build.md` | vier Bauwege, welche Freigabe nötig ist |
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

## Nachpatch nach einem Spiel-Update

1. Neue Build-ID in `appmanifest_2142790.acf` lesen; Windows-Depot 2142791 mit der neuen Manifest-ID in der Steam-Konsole laden
   (`download_depot 2142790 2142791 <manifest>`).
2. SHA256 der neuen `steam_api64.dll` bilden. Steht sie schon in `install/known-originals.txt`, ist nichts zu bauen:
   weiter bei 7.
3. Sonst: `python3 -I gen_def.py <neue>/steam_api64.dll -o steam_api64.def` und den Unterschied zur alten `.def` lesen
   (neue oder fehlende Namen). Der Kopf der `.def` nennt Quelle und SHA256.
4. Prüfen, dass die neue EXE die zwei abgefangenen Funktionen noch importiert und noch `steam_api64.dll` lädt:
   `llvm-readobj --coff-imports <neue>/FieldsOfMistria.exe | grep -E "steam_api64|Achievement"`.
5. Proxy neu bauen (`build.md`), `python3 -I test_gen_def.py` und der Kanal-Test laufen lassen.
6. SHA256 der neuen DLL mit Build-ID und Datum an `known-originals.txt` anhängen (alte Zeilen bleiben, falls die
   Mitspielerin noch nicht aktualisiert hat).
7. Proton-Labor-Test (unten), danach Paket neu bauen.
8. Laptop: `Setup-Shim.ps1 -Action Check -Repair`. Solange der Proxy nicht passt, läuft der Mod über den Dateikanal.

## Proton-Labor-Test (nur Labor, gelaufen 08.12.2026)

Voraussetzung: Windows-Depot geladen. Alles in einem eigenen Ordner unter `~/.cache` (am 08.12. `~/.cache/mistria-lab-proton`),
nichts in `~/.local/share/FieldsOfMistria` oder der echten Steam-Installation. Startzeile, Beenden, Ordneraufbau und Messwerte
stehen in `docs/v6-gates-2026-12-06.md`, Abschnitt „S54“.

1. Depot-Kopie nach `<Labor>/home/.local/share/Steam/steamapps/common/Fields of Mistria/` kopieren; dort `steam_api64.dll` in
   `steam_api64_orig.dll` umbenennen und die **Labor-Variante** des Proxys (`-DMP_FAKE_STEAM`, `steam_api64.lab.def`) als
   `steam_api64.dll` ablegen. Mod mit `MISTRIA_LAB_HOME=<Labor>/home tools/deploy.sh` einbauen (MOMI nimmt die Windows-Kopie an).
2. Start mit dem `proton`-Skript einer Kopie von Proton-GE, ohne `umu-run` und ohne Steam-Runtime-Container (kein Download),
   in der gamescope-Hülle von `tools/lab.sh`. `MP_LAB_FAKE_STEAM=1` gehört nur in diese Zeile: Ohne Steam würde die echte DLL
   beim Start scheitern, das Spiel hätte keinen Steam-Client und die `steam_*`-Builtins täten nichts.
3. Prüfen in einer Welt: `MISTRIA_LAB=<Labor> python3 -I tools/mmapi.py a mp_lab_shim_io 1000 20000 32700` (dritter Wert: Grenze
   je Nachricht, ohne ihn gilt die Linux-Grenze 65 524 B und `limit_ok` ist unter Windows falsch).
4. Wie unter Linux: kein echtes Steam, kein Konto, kein Join-Code im Labor.

## Offene Punkte

- Proxy nie unter Windows gelaufen, Skript nie ausgeführt. Unter Wine lief nur die Labor-Variante: Die EXE importiert 26 Namen
  aus `steam_api64.dll`, alle 26 sind dort Code, darum wurde `steam_api64_orig.dll` nie geladen. Die Forwarder der normalen
  DLL auf das Original sind weiter ungeprüft.
- Depot vom 06.12.2026: Die EXE lädt `steam_api64.dll` statisch, hat keine `.bind`-Sektion, die DLL exportiert 1 054 Namen.
- Netzteil fehlt: UDP-Loopback-Thread im Proxy (Winsock) und der Gegenpart im Relay (`ILocalChannel`).
- `environment_get_variable` der Windows-EXE und `SetEnvironmentVariableW` auf echtem Windows (unter Wine belegt, siehe oben);
  Kosten je Aufruf dort (unter Wine gemessen, Werte in `docs/v6-gates-2026-12-06.md`).
- Aufruf von `Setup-Shim.ps1 -Action Check` bei jedem Start (Starter-Verknüpfung oder Verbindungsprogramm) ist nicht verdrahtet.
- Defender/SmartScreen-Verhalten bei einer unsignierten DLL ist offen; Weitergabe nur der eigenen DLL, nie von Spieldateien.
  Die EULA verbietet dem Wortlaut nach Modifikation ohne Zustimmung (Recherche), eine Rückfrage bei NPC Studio steht aus.
- Zwei Threads im Spiel: ob Steam-Builtins nur vom Hauptthread kommen, ist unbelegt; der Kanal sperrt deshalb kurz.
