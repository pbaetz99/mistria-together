# Bauen der Proxy-DLL (Windows)

Quellen: `steam_api64_proxy.c`, `../common/channel.c`, `../net/mp_err.c`, `../net/win/rt_win.c` (plus `fake_steam.c` nur für die
Labor-Variante). Der Code ist freestanding (kein CRT, keine `windows.h`); er importiert nur KERNEL32-Funktionen aus
`kernel32_imports.def` (heute 28).

Alle Wege brauchen zuerst die Exportweiterleitung für die **echte** `steam_api64.dll` des Spiels (das Makefile macht das selbst):

```sh
python3 -I gen_def.py <Spielordner>/steam_api64.dll -o steam_api64.def          # normale DLL
python3 -I gen_def.py steam_api64.def -o steam_api64.lab.def --code-file fake_exports.txt   # Labor-DLL
```

Ohne das Windows-Depot geht zum Üben die Liste der 26 Spiel-Importe als Ersatz (gleiche Namen, aber nicht die
vollständige Exportliste der DLL; so in P1 offline gebaut):

```sh
grep -v '^#' ../expected-imports.txt | sed 's/^/  /' | (echo EXPORTS; cat) > /tmp/imports26.def
python3 -I gen_def.py /tmp/imports26.def -o steam_api64.def
```

Die Labor-Variante (`MP_FAKE_STEAM`) ersetzt 22 Steam-Funktionen durch Attrappen (die vier Haken des Proxys bleiben seine) und lässt `SteamAPI_InitFlat` nur
mit `MP_LAB_FAKE_STEAM=1` gelingen. Nie auf einem PC mit echtem Steam einsetzen.

## 0. clang + lld-link über das Makefile (auf diesem PC vorhanden, ohne Freigabe)

Der Weg, der gebaut, geprüft und unter Wine gelaufen ist (S10b, 08.12.2026). Freistehend wie das Netzteil (`../net`, `make win`):
kein CRT, kein `windows.h`; die libc-Teilmenge, der `/GS`-Cookie und die CFG-Haken kommen aus `../net/win/rt_win.c`.

```sh
cd native/shim-windows
make                 # build/steam_api64.dll, build/lab/steam_api64.dll, build/measure/steam_api64.dll (Mess-Variante S23b), danach make check
make check           # Härtung und Importe (../net/win/check_hardening.sh), Exporte (check_exports.sh)
make test            # check, test_gen_def.py, Harness unter Wine (ohne Wine: gebaut, nicht gelaufen, wird gesagt)
make DEPOT=<Ordner>  # Ordner mit der echten steam_api64.dll; Vorgabe ~/.cache/mistria-lab/windows-depot
```

- Härtung wie das Netzteil (S10a): `-fstack-protector-strong`, `-ftrivial-auto-var-init=zero`, `-Xclang -cfguard`; Linker
  `/dynamicbase /nxcompat /highentropyva /guard:cf`. `make check` liest sie aus der fertigen DLL (Kennzeichen, Cookie, CFG-Tabellen,
  CFG-Zeiger in einer schreibgeschützten Sektion) und lässt nur KERNEL32-Funktionen aus `kernel32_imports.def` zu.
- `check_exports.sh`: `DllMain` ist Einstiegspunkt (sonst bleiben die Sperren uninitialisiert und das Spiel hängt in
  `SteamAPI_InitFlat`; nie `/noentry`); Code sind genau die vier Haken und `mp_shim_marker`; jeder andere Export leitet auf
  `steam_api64_orig.<Name>` weiter; alle 26 Namen aus `../expected-imports.txt` sind exportiert; mit Depot: die Namen decken sich mit
  der echten DLL. Ohne Depot sagt die Ausgabe, dass nur gegen die 26 Importe geprüft wurde (reicht nicht zum Ausliefern).
- `make test` läuft in `build/t/` (Spielordner-Platzhalter). Auf Windows dieselben Dateien von Hand starten:
  `FieldsOfMistria.exe real|marker|callbacks|shutdown|rollback|load`, `harness.exe foreign`, `lab\FieldsOfMistria.exe fake`,
  `measure\harness.exe foreign`, `measure\FieldsOfMistria.exe measure`, `depot\harness.exe forwarders`; Rückgabewert = Zahl der fehlgeschlagenen Prüfungen.

## 1. mingw-w64 (ungetestet, Stand vor S10b)

Seit S10b braucht der Proxy zusätzlich `../net/mp_err.c`, `../net/win/rt_win.c` (mit `-DDllMain=mp_rt_unused_dllmain`), die Header aus
`../net/win/include` und die Härtungsschalter aus dem Makefile. Die Zeilen unten und in Abschnitt 2 und 3 sind dafür nicht nachgezogen.

Installieren (braucht sudo, Freigabe nötig): `sudo pacman -S mingw-w64-gcc` (Arch/CachyOS).

```sh
x86_64-w64-mingw32-gcc -std=c11 -O2 -Wall -Wextra -ffreestanding -fno-builtin -nostdlib -shared \
  -Wl,-e,DllMain -o steam_api64.dll steam_api64_proxy.c ../common/channel.c steam_api64.def -lkernel32
```

Die `.def` wird wie eine Objektdatei übergeben. Meldet der Linker den Einstiegspunkt nicht: `-nostdlib` und
`-Wl,-e,DllMain` weglassen, dann nimmt er das CRT (Datei wird größer, läuft genauso).
Labor-Variante: `-DMP_FAKE_STEAM`, `fake_steam.c` dazu, `steam_api64.lab.def`.

## 2. zig cc (ungetestet, Stand vor S10b)

Installieren (Freigabe nötig): `sudo pacman -S zig`.

```sh
zig cc --target=x86_64-windows-gnu -std=c11 -O2 -ffreestanding -fno-builtin -nostdlib -shared \
  -Wl,/entry:DllMain -o steam_api64.dll steam_api64_proxy.c ../common/channel.c steam_api64.def -lkernel32
```

Nimmt zig die `.def` so nicht an: `-Wl,/def:steam_api64.def` statt der Dateiangabe. Fällt der Einstieg aus
(`-nostdlib`): beide Optionen weglassen und das mitgelieferte mingw-CRT benutzen.

## 3. GitHub Actions, windows-latest (nicht aktiviert, Stand vor S10b)

Workflow: `ci/shim-windows.yml`. Zum Aktivieren nach `.github/workflows/shim-windows.yml` kopieren (Push ins
öffentliche Repo, Freigabe nötig). Er prüft auf Linux Kanal und `gen_def.py` und baut auf Windows mit dem
vorinstallierten clang/lld nach dem Weg 0. Weil das Runner-Image die Original-DLL nicht hat, liest er die
**eingecheckte** `steam_api64.def` (nur Exportnamen). Sie muss vorher mit `gen_def.py` aus dem Depot erzeugt
und committet werden. Ob `lld-link` und `llvm-dlltool` im Image liegen, ist nicht belegt.
Die Artefakte sind die DLL(s) zum Herunterladen; Release-Anhang erst nach Freigabe.

## Welche Freigabe?

| Weg | Freigabe nötig | Stand |
|---|---|---|
| 0 clang + lld-link (Makefile) | keine | gebaut, geprüft, unter Wine und im Proton-Labor gelaufen, nie unter Windows |
| 1 mingw-w64 | Paketinstallation mit sudo | ungetestet, nicht nachgezogen |
| 2 zig | Paketinstallation mit sudo | ungetestet, nicht nachgezogen |
| 3 GitHub Actions | Push ins öffentliche Repo, Workflow einschalten | nicht gelaufen, nicht nachgezogen |

Empfehlung: Weg 0 weiter benutzen, bis der Proxy im Windows-Test lief. Weg 3 nur für reproduzierbare Release-Builds.
mingw oder zig lohnen sich erst, wenn die Mod-DLL selbst (Sockets, Threads) CRT braucht; mit llvm-dlltool und
Handdeklarationen geht aber auch das.
