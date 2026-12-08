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
  `mod/…`, `net/mpnet.dll`, `loader/steam_api64.dll`, Feld `abi`). Format 1 (Relay) liest das Netzteil nicht mehr (Fehler
  „unsupported manifest format“, kein Zählerstand): ein Relay-Bündel kommt nie über diesen Weg. Der Scan hasht und entpackt in einem Durchgang, höchstens 256 KiB je Takt.
- `update.c` (Empfang, Entpacken, Ablage), `update_offer.c` (eigenes Bündel prüfen, anbieten, Stücke liefern), `update_int.h`
  (nur für diese beiden), `plat_fs.h`/`plat_fs_linux.c` (Dateien: `pread`/`pwrite`, Ordner, atomar umbenennen, `fsync`;
  `plat_fs_win.c` fehlt noch, der Windows-Bau braucht es).
- Ablage unter `env.dir`: `offer/bundle.mmpu`, `incoming/<id>.part`, `staged-<seq>.tmp/` (Entpacken), `staged-<seq>/`,
  `staged.json` (Commit-Punkt, zuletzt geschrieben), `installed.json` (vom Einbau, nur `seq` wird gelesen), `attempts.txt`.
  `env.min_seq` ist die Untergrenze gegen Rückschritt, wenn `installed.json` fehlt oder nicht lesbar ist: der Einhänger (S17)
  setzt sie auf die `seq` des laufenden Bündels; ein Bündel mit `seq` bis zu dieser Zahl wird nicht angenommen.
- **Zählen:** `attempts.txt` (16 Zeilen) zählt nur Bündel, deren ganze Datei zu ihrer Kennung hasht oder die danach als „nicht
  neuer“ abgelehnt werden; nichts, was ein Anbieter ohne diesen Beweis erzwingen könnte. Alles andere zählt nur für die Sitzung
  (`MP_MAX_UPDATE_ATTEMPTS` je Sitzung, danach werden Angebote übergangen). Platten- und Ein-/Ausgabefehler zählen nirgends.
- **Regel 3 (kein malloc):** einzige Ausnahme ist `opendir`/`readdir` in `plat_fs_linux.c` (libc legt den Strom selbst an,
  selten, begrenzt, sofort freigegeben). `plat_fs_win.c` gibt es noch nicht; es soll ohne eigenen Heap auskommen.
  Der Stand für das Spiel steht in `env.status_path` (`mp_update.json`, wie beim Relay).
- **Aus/An:** `env.pub == NULL` heißt aus (nichts wird geholt oder angeboten). Wer das Modul einhängt (S17), gibt den Schlüssel
  nur bei eingeschaltetem Schalter mit; der Schalter steht dort auf aus, bis die Live-Probe besteht.
- Tests: `tests/test_bundle.c`, `test_bundle_golden.c` (von C# gepackte Bündel, `tests/golden/bundle.txt`, erzeugt mit
  `cd tests/golden/gen && dotnet run -c Release`), `test_plat_fs.c`, `test_update.c` (zwei Knoten gegeneinander und gegen
  einen gespielten Host), `fuzz/fuzz_bundle.c`. Alles auf einmal: `make test && make tsan`.
- Packen (C#): `update-pack --format native --abi N --mod DIR [--net DLL] [--loader DLL] …`; ohne `--format` bleibt es Format 1.
  Ein laufendes Relay (nur Format 1) lehnt Format 2 mit „unsupported manifest format“ ab: Bündel für das Netzteil erst anbieten,
  wenn beide Seiten es lesen.

## Gemeinsame Header: `mpnet.h` und `session.h`

Beide Header teilen sich mehrere Bausteine. Wer einen davon ändert, tut das in einem eigenen kleinen Merge und zieht
`tests/test_abi.c` nach; angekündigt wird es vorher in `ANSAGEN.md`. Die Zahl dazu ist je Header eine andere:

- Eine Änderung an `mpnet.h` erhöht `MPNET_ABI`. Diese Zahl prüft das Netzteil beim Laden; ein schon verteilter Ladeteil
  mit anderer Zahl bekommt `MP_E_ABI` (`abi_mismatch`, kein Koop, bis der Ladeteil neu eingerichtet ist).
- Eine Änderung an `session.h` erhöht `MP_SESSION_REV` und **nicht** `MPNET_ABI`. Beide Seiten dieser Naht liegen in
  derselben Bibliothek, die Zahl wird nur beim Bauen geprüft (`tests/test_abi.c`, auf Wunsch ein `_Static_assert` im
  Transport). Kein Nutzer muss deswegen etwas neu einrichten.

`tests/test_abi.c` hält Größen und Versätze mit `_Static_assert` fest, `make test` baut die Datei zusätzlich für
`x86_64-pc-windows-msvc` (freistehend, nur Layout).

- **`mpnet.h`** ist die Binärschnittstelle zwischen Ladeteil und Netzteil (zwei getrennte Bibliotheken, das Netzteil wird
  per Update getauscht). Der Ladeteil füllt `mp_host`: `abi`, Ergebnis von `SteamAPI_InitFlat`, `steam_sym` (Adresse einer
  Funktion der echten Steam-Bibliothek), `steam_enter`/`steam_leave` (Steam-Sperre, nach `steam_dead` immer 0), `cb_take`
  (Callback-Ring, 16 Plätze, je höchstens 312 Byte rohe Steam-Daten ohne zugesichertes NUL), `chan_take`/`chan_put`
  (Speicherkanal zum Mod, beide `NULL` beim Dateikanal, nie nur einer), `log`, `data_dir` (höchstens 896 Byte). Das Netzteil
  exportiert genau `mpnet_start(const mp_host *)` und `mpnet_stop(uint32_t timeout_ms)`; Namen und Zeigertypen für den
  Ladeteil stehen im Header (`MPNET_START_NAME`, `mpnet_start_fn`, entsprechend für `stop`). Passt `abi` nicht, liest
  `mpnet_start` nichts weiter, startet nichts und gibt `MP_E_ABI` zurück. Die beiden Aufrufe überlappen nie; dafür sorgt
  der Ladeteil mit seinem Zustand `loading → up → stopping`.
- **`session.h`** ist die Naht zwischen einem Transport (UDP, Steam) und der Sitzung darüber. Ein Transport füllt
  `mp_transport` mit neun Aufrufen: `listen`, `connect`, `stop`, `tick`, `next`, `send`, `close`, `set_room`, `socks`. Er
  besitzt Drahtformat, Peer-Tabelle und Code-Beweis; die Sitzung sieht einen Partner erst nach dem Beweis
  (`MP_EV_CONNECTED`), bekommt ganze Relay-Pakete (`MP_EV_PACKET`) und genau ein `MP_EV_CLOSED` je Partner mit einem
  `MP_WHY_*`, das auf einen festen Statusschlüssel zeigt. Gesendet wird in vier Klassen mit Vorrang Zustand > Steuerung >
  Snapshot > Update. Die SteamID steht nur in `peer_id` und wird nie geloggt. Daten eines Ereignisses gelten nur bis zum
  nächsten Aufruf irgendeiner Funktion desselben Transports.

## Härtung des Produktbaus

Das Netzteil verarbeitet Eingaben vor dem Code-Beweis im Spielprozess. Darum gelten für jeden Produktbau von Netzteil und
Ladeteil diese Schalter; ein Bau ohne sie wird nicht ausgeliefert. Test-, Sanitizer- und Fuzz-Bauten sind davon nicht
betroffen.

| Ziel | Schalter | Prüfung |
|---|---|---|
| Linux | `-fstack-protector-strong`, `-D_FORTIFY_SOURCE=2` (mit `-O2`), `-ftrivial-auto-var-init=zero`, `-Wl,-z,relro,-z,now` | `readelf`: `__stack_chk_fail` importiert, `GNU_RELRO` vorhanden, `BIND_NOW` gesetzt |
| Windows | `/GS` (Stapelschutz; im freistehenden Bau mit eigenem Cookie-Stub), `/guard:cf`, `/DYNAMICBASE`, `/HIGHENTROPYVA`, `/NXCOMPAT` | `llvm-readobj --file-headers`: DLL-Merkmale `DYNAMIC_BASE`, `HIGH_ENTROPY_VA`, `NX_COMPAT`, `GUARD_CF` |

Stand heute baut `CF_prod` im Makefile noch ohne diese Schalter. Der Ladeteil Linux bringt sie zusammen mit dem Ziel
`make check-hardening` mit, der Windows-Bau des Netzteils bringt die Windows-Zeile samt Prüfziel mit. Lässt sich ein
Schalter in einem Bau nicht setzen (etwa `/guard:cf` ohne CRT), steht der Grund hier; stillschweigend weggelassen wird
keiner. Die glibc-Obergrenze 2.34 gilt auch mit `_FORTIFY_SOURCE`.
