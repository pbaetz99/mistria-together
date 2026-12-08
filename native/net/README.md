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

## UDP-Transport (`udp_lnl.c`, `udp_rx.c`, `udp_hs.c`, `lnl_chan.c`, `lnl_ring.c`)

Die Teilmenge von LiteNetLib, die das C#-Relay braucht, in C und auf dem Draht kompatibel in beiden Rollen (Host und
Joiner). Versionstext `momi-mp-udp/2`, Update-Tür `momi-mp-upd/2` (wird ohne Antwort verworfen). Ein zuverlässiger,
geordneter Kanal (Kanal 0, Fenster 64) mit Acks, Wiederholung und Fragmenten bis `MP_MAX_UDP_MESSAGE_BYTES` (1 MiB + 1).
Der Code-Beweis (`handshake.c`) und der Wächter (`guard.c`) laufen darin: die Sitzung sieht einen Partner erst nach dem
Beweis. Nichts davon ist vor S17 eingebunden, ohne Schalter hat es keine Wirkung.

- **Nummern folgen der ausgelieferten `LiteNetLib.dll`**, nicht dem Quellstand 2.0.0: die DLL meldet Assembly 1.3.5.0, kennt
  weder `ReliableMerged` noch `LiteNetManager`, und `Ack` hat die Nummer 2 (Quellstand: 3). Die Nummern stehen als `LNL_P_*`
  in `lnl_chan.h`. Hebt das Relay LiteNetLib auf einen Stand mit `ReliableMerged`, verschiebt sich alles ab 2: dann
  `tests/interop_udp.sh` laufen lassen, es fällt sofort auf.
- **Vor dem Beweis** (Plan Abschnitt 3): höchstens `MP_PREAUTH_MAX_PEERS` offene Partner, `MP_PREAUTH_MAX_PER_SENDER` je
  Absender, `MP_PREAUTH_TIMEOUT_MS` zum Beweisen, Datagramme bis `MP_PREAUTH_MAX_BYTES` (ein größeres, auch ein zusammengefasstes, beendet die Verbindung, ohne dass sein Inhalt gelesen wird), keine Fragmente. Die 1-MiB-Puffer
  gehören erst dem bewiesenen Partner. Fünf falsche Codes sperren den Absender 30 s (`guard.c`, wie `HandshakeGuard`); ein gesperrter oder zu schneller Absender
  bekommt keine Antwort. Der Wächter gehört der Sitzung (`mp_udp_cfg.guard`, eine Instanz für alle Türen wie im Relay); ohne ihn legt der Transport bei jedem `listen` einen frischen an (nur Tests). Ein Partner, der sich verabschiedet hat, hält seinen Platz, bis alles Gesendete abgeholt ist. Ein Joiner gibt auf (`final`), wenn `MP_TALLY_MAX` Hosts "falscher Code" sagen.
- **Speicher**: nach `mp_udp_init` wird nichts mehr belegt. Alles liegt in einem Block (`mp_udp_mem_bytes`), Paketblöcke
  (224 zu 1440 Byte) kommen aus einem `mp_pool`; eine volle Warteschlange verwirft und zählt (`mp_udp_stats`).
- **Bewusst nicht gebaut**: Zusammenfassen beim Senden (Merged wird nur empfangen), Antworten auf `PeerNotFound`,
  `InvalidProtocol` und MTU-Prüfung, unzuverlässige Kanäle. Zwei Zusammenbau-Plätze: ein drittes gleichzeitiges
  Fragment-Paket oder ein Fragment außer der Reihe schließt die Verbindung.
- **Prüfung**: `tests/test_udp.c` (simuliertes Netz mit Verlust, Doppelung, Umordnung, Trennung; dazu ein Durchlauf über echte
  Loopback-Sockets), `tests/test_lnl_chan.c`, `fuzz/fuzz_udp.c`. `tests/run_all.sh` startet alle Stub-Tests und einen kurzen
  Fuzzlauf. `tests/interop_udp.sh` lässt die C-Seite als Host und als Joiner gegen das echte LiteNetLib des Relays laufen
  (Verbindung, falsche Version, Sitzung voll, falscher Code samt Sperre, 1 MiB, 10 % Verlust, Trennen, Zeitüberschreitung);
  es braucht `dotnet` und die Relay-Quellen. Hilfsmodi von `test_udp`: `--peer` (Host oder Joiner) und `--proxy` (Weiterleitung
  mit Verlust).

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
