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

Offen und nur unter Windows prüfbar: ob `environment_get_variable` der Windows-EXE die Prozessumgebung liest
(`GetEnvironmentVariableW`, dann sichtbar) oder eine CRT-Kopie (`getenv`, dann nicht sichtbar).

Stand: gebaut (clang + lld-link, P1 offline 06.12.2026) und statisch geprüft, **nie unter Windows oder Wine gelaufen**. Der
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

## Proton-Labor-Test (nur Labor, ungetestet)

Voraussetzung: Windows-Depot geladen und das echte Spiel aus. Alles unter `~/.cache/mistria-lab/proton/`, nichts in
`~/.local/share/FieldsOfMistria` oder der echten Steam-Installation.

1. Depot-Kopie nach `~/.cache/mistria-lab/proton/game/` kopieren; dort `steam_api64.dll` in `steam_api64_orig.dll`
   umbenennen und die **Labor-Variante** des Proxys (`-DMP_FAKE_STEAM`, `steam_api64.lab.def`) als `steam_api64.dll` ablegen.
2. Start (Name der EXE aus dem Depot einsetzen):
   ```
   WINEPREFIX=$HOME/.cache/mistria-lab/proton/pfx GAMEID=umu-2142790 \
   PROTONPATH="$HOME/.local/share/Steam/compatibilitytools.d/Proton-GE Latest" \
   MP_LAB_FAKE_STEAM=1 umu-run $HOME/.cache/mistria-lab/proton/game/FieldsOfMistria.exe
   ```
   `MP_LAB_FAKE_STEAM=1` gehört nur in diese Zeile. Ohne Steam würde die echte DLL beim Start scheitern, das Spiel hätte
   dann keinen Steam-Client und die `steam_*`-Builtins täten nichts; die Attrappen verhindern das.
   Achtung: `umu-run` lädt beim ersten Lauf die Steam Linux Runtime 4 herunter (`~/.local/share/umu` fehlt). Das braucht
   Freigabe. Ohne Download: Steams vorhandene `SteamLinuxRuntime_4/_v2-entry-point --verb=waitforexitandrun -- <Proton>/proton waitforexitandrun <exe>`
   mit `STEAM_COMPAT_DATA_PATH` auf den Labor-Prefix, `STEAM_COMPAT_CLIENT_INSTALL_PATH`, `SteamAppId=SteamGameId=2142790`.
3. Prüfen: `python3 -I tools/mmapi.py <instanz> mp_lab_shim_io 1000 20000` wie unter Linux (Messliste im Plan, Abschnitt 9,
   Punkt 12); die Grenzwert-Prüfung in `mp_lab_shim_io` ist auf 65 524 B (Linux) gestellt und muss für Windows 32 700 B nehmen.
4. Wie unter Linux: kein echtes Steam, kein Konto, kein Join-Code im Labor. Das Labor-Gamescope-Setup (`tools/lab.sh`)
   ist noch nicht auf Proton eingerichtet.

## Offene Punkte

- Proxy und Skript nie unter Windows/Wine gelaufen; Forwarder und Stub müssen dort einmal geladen werden.
- Das Windows-Depot fehlt: unbekannt, ob die EXE `steam_api64.dll` überhaupt lädt (und mit welchen Namen), ob sie eine
  `.bind`-Sektion (Steam-DRM-Hülle) hat, und wie die echte Exportliste aussieht (Test lief nur gegen `libsteam_api.so`).
- Netzteil fehlt: UDP-Loopback-Thread im Proxy (Winsock) und der Gegenpart im Relay (`ILocalChannel`).
- `environment_get_variable` der Windows-EXE und `SetEnvironmentVariableW` (siehe oben); Kosten von `SetEnvironmentVariableW` je Aufruf.
- Aufruf von `Setup-Shim.ps1 -Action Check` bei jedem Start (Starter-Verknüpfung oder Verbindungsprogramm) ist nicht verdrahtet.
- Defender/SmartScreen-Verhalten bei einer unsignierten DLL ist offen; Weitergabe nur der eigenen DLL, nie von Spieldateien.
  Die EULA verbietet dem Wortlaut nach Modifikation ohne Zustimmung (Recherche), eine Rückfrage bei NPC Studio steht aus.
- Zwei Threads im Spiel: ob Steam-Builtins nur vom Hauptthread kommen, ist unbelegt; der Kanal sperrt deshalb kurz.
