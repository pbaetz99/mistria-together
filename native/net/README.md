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
