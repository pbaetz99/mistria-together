# Netzteil (net part) in C

Läuft im Spielprozess (Plan `docs/PLAN-V6-INPROCESS.md`). Ein Speicherfehler hier beendet das Spiel. Darum gelten für jede
Datei in diesem Ordner diese Regeln; ein Review lehnt ab, was dagegen verstößt.

## Regeln für alle Bausteine

1. **Keine Rekursion.** Jede Schleife hat eine feste Obergrenze. Verschachtelte Daten (JSON) werden mit einem festen Zähler
   statt eines Aufrufstapels geprüft.
2. **Feste Grenzen** aus `mp_limits.h` (bitgleich zu `RelayLimits.cs` des C#-Relays). Jede Eingabe vom Partner, von Steam und
   aus Dateien wird vor dem ersten Zugriff gegen ihre Grenze geprüft; zu groß heißt `MP_E_LIMIT`, verwerfen und zählen.
   Längen- und Größenrechnungen werden auf Überlauf geprüft. Keine VLAs, keine großen Puffer auf dem Stapel (das Makefile
   setzt `-Wvla -Wframe-larger-than=16384`).
3. **Kein `malloc` im Netzpfad.** Speicher wird nur in `mpnet_start` einmal geholt und über `mp_pool` oder feste Felder im
   Zustand verteilt. Voll heißt `MP_E_FULL`: verwerfen und zählen, nie warten.
4. **Keine globalen veränderlichen Daten** außer im Zustand, den `mpnet_start` anlegt und jede Funktion als Zeiger bekommt.
   Erlaubt sind `static const`-Tabellen. Auch Log-Ziel und Zähler hängen am Zustand (`mp_log`).
5. **Fehler als Rückgabewert** (`mp_err.h`): 0 ist Erfolg, negativ ist ein Fehler, den der Aufrufer behandelt. Kein `abort`,
   kein `assert`, kein `exit` im Produktcode.
6. **Geheimnisse** (Code, Token, SRP-Werte, Schlüssel) nie loggen und nach Gebrauch mit `crypto_wipe` löschen.

## Thread-Regeln

- **Ein Netz-Thread** macht Netz, Dateien, Kanal, Krypto und Steam. Kein Threadpool, keine Rückrufe auf fremden Threads, keine
  Signal-Handler, kein `fork`.
- Vom Spiel kommen nur O(1)-Hooks ohne I/O (Ladeteil); sie teilen mit dem Netz-Thread nur einen Ring mit eigener Sperre, die
  höchstens für ein `memcpy` gehalten wird.
- Steam nur unter `steam_mu` (mit Zeitlimit) und nie nach `steam_dead`.
- Kein Destruktor, kein `atexit`, kein `dlclose`, kein `join` beim Beenden; gestoppt wird nur über den `Shutdown`-Hook.
- `mp_pool` und alle Puffer gehören genau einem Thread. Was zwei Threads teilen, braucht eine Sperre und einen TSan-Test.

## Bauen und prüfen

`make test` (glibc-Obergrenze 2.34 und keine Steam-Exporte in `libmpnet.so`, dann alle `tests/test_*.c` mit ASan/UBSan),
`make tsan` (dieselben Tests mit TSan), `make fuzz-smoke` (jedes `fuzz/fuzz_*.c` 30 s, `FUZZ_SECONDS=` ändert das).
Neue Bausteine legen nur Dateien an: `<name>.c`/`<name>.h` hier (`*_win.c` baut nur der Windows-Bau), `tests/test_<name>.c` (eigenes `main`, `tests/mp_test.h`),
`fuzz/fuzz_<name>.c` (`LLVMFuzzerTestOneInput`), Startkorpus optional in `fuzz/corpus/fuzz_<name>/`. Das Makefile findet sie.
Fremdcode liegt in `../third_party/` (Monocypher, BearSSL-Teilmenge) und ist über `-I` erreichbar.

## Update im Spiel (`bundle.*`, `update*.c`, `plat_fs.h`; Plan AP13, S14)

Holt das signierte Bündel (`.mmpu`) des Partners im Hintergrund, prüft es und entpackt es in einen Ordner `staged-<seq>/`;
bietet das eigene Bündel dem Partner an. **Installieren gehört nicht hierher** (S20, S15, S17): das liest `staged.json`.
- `bundle.c`: Kopf (Magie, Länge, Manifest, Ed25519-Signatur) und Pfadregeln wie `UpdateBundle.cs`, dazu Format 2 (nativ:
  `mod/…`, `net/mpnet.dll`, `loader/steam_api64.dll`, Feld `abi`). Format 1 (Relay) wird gelesen, aber nicht geholt: das Netzteil
  nimmt nur Format 2. Der Scan hasht und entpackt in einem Durchgang, höchstens 256 KiB je Takt.
- `update.c` (Empfang, Entpacken, Ablage), `update_offer.c` (eigenes Bündel prüfen, anbieten, Stücke liefern), `update_int.h`
  (nur für diese beiden), `plat_fs.h`/`plat_fs_linux.c` (Dateien: `pread`/`pwrite`, Ordner, atomar umbenennen, `fsync`;
  `plat_fs_win.c` fehlt noch, der Windows-Bau braucht es).
- Ablage unter `env.dir`: `offer/bundle.mmpu`, `incoming/<id>.part`, `staged-<seq>.tmp/` (Entpacken), `staged-<seq>/`,
  `staged.json` (Commit-Punkt, zuletzt geschrieben), `installed.json` (vom Einbau, nur `seq` wird gelesen), `attempts.txt`.
  Der Stand für das Spiel steht in `env.status_path` (`mp_update.json`, wie beim Relay).
- **Aus/An:** `env.pub == NULL` heißt aus (nichts wird geholt oder angeboten). Wer das Modul einhängt (S17), gibt den Schlüssel
  nur bei eingeschaltetem Schalter mit; der Schalter steht dort auf aus, bis die Live-Probe besteht.
- Tests: `tests/test_bundle.c`, `test_bundle_golden.c` (von C# gepackte Bündel, `tests/golden/bundle.txt`, erzeugt mit
  `cd tests/golden/gen && dotnet run -c Release`), `test_plat_fs.c`, `test_update.c` (zwei Knoten gegeneinander und gegen
  einen gespielten Host), `fuzz/fuzz_bundle.c`. Alles auf einmal: `make test && make tsan`.
- Packen (C#): `update-pack --format native --abi N --mod DIR [--net DLL] [--loader DLL] …`; ohne `--format` bleibt es Format 1.
  Ein laufendes Relay (nur Format 1) lehnt Format 2 mit „unsupported manifest format“ ab: Bündel für das Netzteil erst anbieten,
  wenn beide Seiten es lesen.
