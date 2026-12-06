# Bauen der Proxy-DLL (Windows)

Quellen: `steam_api64_proxy.c`, `../common/channel.c` (plus `fake_steam.c` nur für die Labor-Variante).
Der Code ist freestanding (kein CRT, keine `windows.h`); er importiert nur 16 kernel32-Funktionen (`kernel32_imports.def`).

Alle Wege brauchen zuerst die Exportweiterleitung für die **echte** `steam_api64.dll` des Spiels:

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

Die Labor-Variante (`MP_FAKE_STEAM`) ersetzt 24 Steam-Funktionen durch Attrappen und lässt `SteamAPI_InitFlat` nur
mit `MP_LAB_FAKE_STEAM=1` gelingen. Nie auf einem PC mit echtem Steam einsetzen.

## 0. clang + lld-link (auf diesem PC vorhanden, gebaut und geprüft, ohne Freigabe)

Der einzige Weg, der heute ohne Installation geht. P1 offline (06.12.2026): normale und Labor-DLL gebaut gegen die 26
Spiel-Importe (14 KB, 27 Exporte, davon 24 Forwarder, Importe nur KERNEL32 mit 16 Funktionen); gelaufen ist sie hier nie
(kein Windows, kein Wine). Die Befehle unten in `bash` ausführen (zsh teilt `$CF` nicht in Wörter).

```sh
cd native/shim-windows
llvm-dlltool -m i386:x86-64 -d kernel32_imports.def -l /tmp/k32.lib
CF="--target=x86_64-pc-windows-msvc -ffreestanding -fno-builtin -fshort-wchar -O2 -Wall -Wextra -Werror -std=c11 -fno-stack-protector"
clang $CF -c steam_api64_proxy.c -o proxy.obj
clang $CF -c ../common/channel.c -o channel.obj
lld-link /dll /entry:DllMain /nodefaultlib /def:steam_api64.def /out:steam_api64.dll proxy.obj channel.obj /tmp/k32.lib
# Labor-Variante: -DMP_FAKE_STEAM bei beiden Proxy-Compilern, zusätzlich fake_steam.c, /def:steam_api64.lab.def
```

Prüfen: `llvm-readobj --file-headers steam_api64.dll | grep -q 'AddressOfEntryPoint: 0x[1-9A-F]'` (DllMain ist Einstiegspunkt, sonst bleibt `g_init_mu` uninitialisiert und das Spiel hängt in `SteamAPI_InitFlat`; nie `/noentry`), `llvm-readobj --coff-imports steam_api64.dll` (nur KERNEL32), `llvm-readobj --coff-exports steam_api64.dll`
(Forwarder zeigen `ForwardedTo: steam_api64_orig.<Name>`, auch `GetAchievement`; als Code nur `mp_shim_marker`, `SteamAPI_InitFlat`, `SetAchievement`).

## 1. mingw-w64 (ungetestet)

Installieren (braucht sudo, Freigabe nötig): `sudo pacman -S mingw-w64-gcc` (Arch/CachyOS).

```sh
x86_64-w64-mingw32-gcc -std=c11 -O2 -Wall -Wextra -ffreestanding -fno-builtin -nostdlib -shared \
  -Wl,-e,DllMain -o steam_api64.dll steam_api64_proxy.c ../common/channel.c steam_api64.def -lkernel32
```

Die `.def` wird wie eine Objektdatei übergeben. Meldet der Linker den Einstiegspunkt nicht: `-nostdlib` und
`-Wl,-e,DllMain` weglassen, dann nimmt er das CRT (Datei wird größer, läuft genauso).
Labor-Variante: `-DMP_FAKE_STEAM`, `fake_steam.c` dazu, `steam_api64.lab.def`.

## 2. zig cc (ungetestet)

Installieren (Freigabe nötig): `sudo pacman -S zig`.

```sh
zig cc --target=x86_64-windows-gnu -std=c11 -O2 -ffreestanding -fno-builtin -nostdlib -shared \
  -Wl,/entry:DllMain -o steam_api64.dll steam_api64_proxy.c ../common/channel.c steam_api64.def -lkernel32
```

Nimmt zig die `.def` so nicht an: `-Wl,/def:steam_api64.def` statt der Dateiangabe. Fällt der Einstieg aus
(`-nostdlib`): beide Optionen weglassen und das mitgelieferte mingw-CRT benutzen.

## 3. GitHub Actions, windows-latest (nicht aktiviert)

Workflow: `ci/shim-windows.yml`. Zum Aktivieren nach `.github/workflows/shim-windows.yml` kopieren (Push ins
öffentliche Repo, Freigabe nötig). Er prüft auf Linux Kanal und `gen_def.py` und baut auf Windows mit dem
vorinstallierten clang/lld nach dem Weg 0. Weil das Runner-Image die Original-DLL nicht hat, liest er die
**eingecheckte** `steam_api64.def` (nur Exportnamen). Sie muss vorher mit `gen_def.py` aus dem Depot erzeugt
und committet werden. Ob `lld-link` und `llvm-dlltool` im Image liegen, ist nicht belegt.
Die Artefakte sind die DLL(s) zum Herunterladen; Release-Anhang erst nach Freigabe.

## Welche Freigabe?

| Weg | Freigabe nötig | Stand |
|---|---|---|
| 0 clang + lld-link | keine | gebaut, nicht gelaufen |
| 1 mingw-w64 | Paketinstallation mit sudo | ungetestet |
| 2 zig | Paketinstallation mit sudo | ungetestet |
| 3 GitHub Actions | Push ins öffentliche Repo, Workflow einschalten | nicht gelaufen |

Empfehlung: Weg 0 weiter benutzen, bis der Proxy im Windows-Test lief. Weg 3 nur für reproduzierbare Release-Builds.
mingw oder zig lohnen sich erst, wenn die Mod-DLL selbst (Sockets, Threads) CRT braucht; mit llvm-dlltool und
Handdeklarationen geht aber auch das.
