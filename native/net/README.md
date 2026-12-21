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

## Update im Spiel (`bundle.*`, `update*.c`, `https*.c`, `plat_fs.h`; Plan AP13, S14, AP-23)

Holt einmal je Spielstart (20 s nach dem Start, eigener Thread) das signierte Bündel (`.mmpu`) seines Kanals von GitHub, prüft es
und entpackt es in einen Ordner `staged-<seq>/`. Das Partner-Update (Angebot und Stücke über die Sitzung) gibt es nicht mehr (U-3):
die Sitzung verwirft Pakete der Art 4 und `upd_offer/get/gone`; das Leitungsformat in `codec.c` bleibt (gemeinsame Goldens mit C#).
**Installieren gehört nicht hierher**: das liest `staged.json` (Windows: der nächste Abschnitt, im Helfer nach Spielende; Linux:
`../shim-spike/install.sh`, im Ladeteil vor dem Spielstart, AP-23).
- Kanäle (U-1, U-2): `stable` holt `releases/latest/download/` (derzeit gibt es kein Release dafür, 5.x ist zurückgezogen), `beta` das feste Vorab-Release `releases/download/beta-channel/`
  (`update.h`). Der Kanal steht signiert im Manifest (`"channel"`, fehlt = stable); ein Bündel des anderen Kanals wird nie genommen,
  auch nicht im Einbau. `seq` zählt je Kanal (`installed.json` und `staged.json` tragen den Kanal; fehlt er, ist es stable). Der
  Kanal kommt aus `momi_mp/channel_want` (Schalter im Mod-Menü), sonst aus dem Marker `momi_mp/channel` der Beta-Skripte, sonst stable.
- Ablauf: `offer.mmph` (nur der signierte Kopf) holen, Signatur, Kanal, `seq` über dem Boden, Version neuer als die laufende
  (`mp_update_ver_newer`, Regel von `mt_ver_newer`), höchstens drei Fehlversuche je Kopf, Platz; dann `bundle.mmpu` mit genau der
  angekündigten Länge, dessen Kopf Byte für Byte der des Angebots sein muss; danach Scan und Ablage im Netz-Thread wie bisher.
  Kein Netz, 404 oder keine HTTPS-Bibliothek: nur eine Zeile im Log, kein Status, der nächste Start fragt wieder.
- HTTPS (`https.c`, `https_linux.c`, `https_win.c`): Linux libcurl per `dlopen` (`libcurl.so.4`, sonst `libcurl-gnutls.so.4`),
  Windows WinHTTP (neu in `win/allowed-imports.txt`). Nur `https`, nur die Hosts von GitHub (`mp_https_url_ok`), Umleitungen
  selbst gefolgt und jede neu geprüft, höchstens 5, Zeitgrenzen in `https.h`, Datei nie größer als angekündigt.
- `bundle.c`: Kopf (Magie, Länge, Manifest, Ed25519-Signatur) und Pfadregeln wie `UpdateBundle.cs`, dazu Format 2 (nativ:
  `mod/…`, `net/mpnet.dll`, `loader/steam_api64.dll`, Felder `abi`, `channel`). Format 1 (Relay) liest das Netzteil nicht
  („unsupported manifest format“). Der Scan hasht und entpackt in einem Durchgang, höchstens 256 KiB je Takt.
- Ablage unter `env.dir`: `incoming/offer.part`, `incoming/<id>.part`, `staged-<seq>.tmp/`, `staged-<seq>/`, `staged.json`
  (Commit-Punkt, zuletzt geschrieben), `installed.json` (vom Einbau), `attempts.txt` (zählt je Kopf-Kennung Bündel, die die
  Prüfung nicht bestehen; abgebrochene Downloads und Plattenfehler zählen nicht). `env.min_seq` ist eine zusätzliche Untergrenze.
- **Schlüssel:** `mp_update_key` in `update.c` ist der öffentliche Schlüssel aus `relay/…/Update/update-public.key` (ein Schlüssel
  für beide Kanäle). `env.pub == NULL` oder `env.fetch == NULL` heißt aus.
- **Regel 3 (kein malloc):** Ausnahmen `opendir`/`readdir` in `plat_fs_linux.c` und was libcurl selbst anlegt.
- Tests: `tests/test_bundle.c`, `test_bundle_golden.c` (von C# gepackte Bündel samt Beta-Bündel, `tests/golden/bundle.txt`, erzeugt mit
  `cd tests/golden/gen && dotnet run -c Release`), `test_plat_fs.c`, `test_update.c` (GitHub gespielt aus dem Speicher: Kanäle,
  `seq` je Kanal, kein Netz, kaputtes Bündel, URL-Regeln), `fuzz/fuzz_bundle.c`. Alles auf einmal: `make test && make tsan`.
- Packen: `tools/publish-update.sh --channel beta|stable [--out DIR] [--github]` (eigene Nummer je Kanal: `update-seq`,
  `update-seq-beta`); darunter `update-pack --format native --abi N --channel beta …`.

## Einbau unter Windows (`install.h`, `install_win.c`, `install_check.c`, `zipcheck.*`; Plan 5.4, AP17, S20)

Baut ein abgelegtes Bündel (`staged.json`, `staged-<seq>/`) ein, **nach dem Spielende** (AP-23): der Ladeteil startet beim
sauberen `SteamAPI_Shutdown` mit `staged.json` den Helfer `rundll32 "<net>\mpnet-<v>.dll",mpnet_install install|<momi_mp>|<net>|<spiel>`
(`install_helper_win.c`). Der wartet, bis die Sperre `Local\MistriaTogetherGame` frei ist (der Ladeteil hält sie das ganze
Spiel lang), hält sie während des Einbaus (ein neues Spiel wartet im Ladeteil bis 200 s darauf) und schreibt sein Log nach
`update/install-helper.log`. **LD2:** der Einbau schreibt `update/installed.pending` („1 <version>“), jeder Start zählt hoch, ein
bewährter Start (`net_proven`) löscht die Datei; beim dritten Start ohne Bewährung startet der Ladeteil den Helfer mit `undo`
(`mp_install_undo`: Rückbau aus `Multiplayer.bak-<seq>`, `assets.zip.mpbak`, `steam_api64.dll.mpold`, altes `net\current`),
wirksam nach diesem Spiel. **Noch nie auf einem echten Windows gelaufen** (A0.5: Defender/SAC mit `rundll32`, Steam-Job).

- **Ablauf** (`mp_install_tick`, ein Thread, höchstens `MP_INSTALL_BUDGET` = 4 MiB Kopieren oder Hashen je Takt, wartet nie auf MOMI):
  Vorprüfung (Signatur des Kopfs, `seq`, `abi`, MOMI-Exe gegen die fest eingebaute SHA-256, freier Platz, Fehlversuche), dann
  jede Datei aus `staged-<seq>/` neben ihr Ziel kopieren und dabei hashen, Exportprüfung des neuen Ladeteils, `assets.zip`
  prüfen und sichern, Mod-Ordner tauschen, MOMI als Kindprozess, Ladeteil tauschen, Netzteil umstellen, `done`.
- **Journal** `update/install.json` (`step`: `extracting`, `mod_swapping`, `momi_running`, `momi_done`, `loader_swapping`,
  `net_switching`, `done`, `rolled_back`), geschrieben, bevor der Schritt etwas am Spiel ändert. `done` ist der Commit-Punkt;
  `installed.json`, Aufräumen und das Leeren von `staged.json` danach werden beim nächsten Start nachgeholt. Alles davor wird
  zurückgerollt, im selben Lauf oder beim nächsten `mp_install_init`. **Nach dem Rückbau** ist es der alte oder der neue Stand,
  nie eine Mischung. Das gilt nicht für die Zeit zwischen einem harten Ende und dem Rückbau des nächsten Starts: so lange
  liegt der Spielordner gemischt da, und das Spiel startet damit (unten, „Sperre für S17“).
- **Rückbau** in dieser Reihenfolge: `net\current`, `assets.zip`, Mod-Ordner, zuletzt der Ladeteil. Der neue Ladeteil unter dem
  Namen `steam_api64.dll` ist nach einem Start mit getauschtem Ladeteil die geladene DLL: sie lässt sich umbenennen, nicht
  ersetzen. Er weicht darum nach `.mpnew` aus, dann bekommt `.mpold` den Namen zurück; `.mpnew` löscht der nächste Lauf.
  Kann der Rückbau eine Datei nicht ansehen (Fehler, nicht „fehlt“), bleibt er stehen und löscht keine Sicherung.
- **Nur Geprüftes:** aus `staged-<seq>/` wird nichts verwendet, das nicht in diesem Lauf gegen das signierte Manifest gehasht
  wurde; `staged-<seq>/` selbst bleibt unverändert (ein neuer Versuch braucht es).
- **Exportprüfung** (`mp_install_exports_ok` in `install_check.c`): jede Funktion, die `FieldsOfMistria.exe` aus `steam_api64.dll` importiert, muss
  der neue Ladeteil beim Namen exportieren, sonst wird er nicht getauscht. PE32+ von Hand gelesen, jede Stelle gegen die
  Dateigröße geprüft.
- **MOMI** wird nie geladen, nur gestartet: `ModsOfMistriaInstaller-cli.exe` mit der SHA-256 aus `tools/windows/Common.ps1`
  (`make check-momi-pin` hält beide gleich), ohne Argumente in seinem Ordner, Eingabe `NUL`, Ausgabe nach
  `update/momi-log.txt`, höchstens `MP_INSTALL_MOMI_LIMIT_MS` (180 s), danach beendet. Erfolg heißt, was `Test-MomiLog` verlangt
  („compile gate: OK“, „N mod(s) installed“ ohne übersprungene, erratener Spielordner gleich dem eigenen); der Exitcode zählt nicht.
- **`assets.zip`** schreibt MOMI an Ort und Stelle (Tor A0.8). Vor dem Lauf prüft `zipcheck.c` das Archiv ganz (Endsätze auch
  zip64, Verzeichnis, CRC-32 jedes Eintrags) und kopiert es nach `assets.zip.mpbak` (erst `.mpbak.new`, geflusht, dann
  umbenannt). Zurück geht es mit einem einzigen Umbenennen. Das Original hat nur unkomprimierte Einträge; eine von MOMI gebaute
  Datei hat dazu komprimierte (gemessen 45 bis 142, der größte 172 349 Byte). Die entpackt `zipcheck.c` selbst (Inflate nach
  RFC 1951, ein Eintrag je Aufruf, höchstens `MP_ZIPCHECK_INFLATE_MAX` = 4 MiB gepackt und entpackt) und summiert sie. Hat die
  Datei einen Eintrag, der sich nicht summieren lässt (verschlüsselt, zip64-Größen, andere Methode, zu lang), wird sie nicht
  gesichert und der Lauf endet als Fehlversuch.
- **Ladeteil:** die geladene `steam_api64.dll` wird in `.mpold` umbenannt, `.mpnew` bekommt ihren Namen (`MoveFileExW`).
- **Netzteil:** `net\mpnet-<version>.dll`, `net\current` nennt die Version; die Version muss ein Dateiname nach den Regeln des
  Ladeteils sein und sich von der laufenden unterscheiden.
- **Versuche:** ein zurückgerollter Lauf kostet das Bündel einen Versuch (`attempts.txt`). Nach `MP_MAX_UPDATE_ATTEMPTS` (3) wird
  dasselbe Bündel nicht mehr angefasst (Stand `needs_setup`: der Weg von Hand). Ohne Versuch und ohne Eingriff bleiben: falsche
  oder fehlende MOMI, anderes `abi` (`needs_setup`); zu wenig Platz, ein alter Ladeteil, der noch geladen ist (wartet auf den
  nächsten Start). Ein unlesbares Journal heißt: in dieser Sitzung wird nichts eingebaut.
- **Stand für den Mod** (`mp_update.json`): `installing`, `installed`, `failed`, `needs_setup`, `dryrun_ok`.
- **Im Produkt** seit AP-23: `install_win.c`, `install_check.c`, `zipcheck.c`, `plat_proc_win.c` und `install_helper_win.c`
  (Export `mpnet_installW`); die Prozess-Importe stehen ohne Sperrwort in `win/allowed-imports.txt`.
- **Prozessstart:** `plat_process_start`/`_poll`/`_kill` in `plat.h`, nur in `plat_proc_win.c` umgesetzt (`CreateProcessW` ohne Fenster;
  das Kind erbt genau zwei Handles, `NUL` und das Log). Das Log wird ohne Löschfreigabe geöffnet: lässt es sich nicht löschen,
  lebt noch eine MOMI der letzten Sitzung, und der Rückbau wartet auf sie (höchstens so lang wie die MOMI-Grenze, dann bleibt
  das Journal stehen und der nächste Start versucht es wieder).
- **Tests:** `win/tests/test_install.c` (nur `make test-win`, unter Wine): hartes Beenden an jeder der 16 Stellen
  (`MP_AT_*`, das Testprogramm startet sich selbst als Kind und endet dort mit `ExitProcess`), hartes Beenden an jeder der
  6 Stellen im Rückbau (`MP_AT_RB_*`), Ladeteil mit fehlendem Export, MOMI mit falscher SHA-256, vierter Versuch, MOMI hängt,
  MOMI lässt den Mod aus, verwaiste MOMI, beschädigte `assets.zip`, verändertes oder fremd signiertes Bündel. Nach einem
  Ladeteil-Tausch lädt der Test den neuen Ladeteil mit `LoadLibraryW`, bevor der Rückbau läuft, wie es das Spiel täte.
  `win/tests/fakemomi.c` spielt MOMI, `win/tests/pe_fix.c` Spiel und Ladeteil. `tests/test_zipcheck.c` läuft unter Linux
  (ASan, TSan) und Windows; die komprimierten Einträge darin stammen von zlib (`tests/deflate_fixture.h`).

**Frühere Sperre für S17** (Laufbericht `tests/lab/runs/2026-12-08-s20-offline.md`): Weil der Einbau seit AP-23 erst nach dem
Spielende im Helfer läuft und ein neues Spiel auf ihn wartet, gibt es kein laufendes Spiel mehr unter dem Tausch und keinen
Start mit halbem Stand, solange der Helfer lebt. Offen bleibt der Fall, dass der Helfer selbst hart endet (Steam-Job, Abschalten):
dann liegt das Journal da, und erst der nächste Helfer (nächstes Update) baut zurück. Die Punkte unten gelten dafür weiter.

- **Kein Ladeteil zwischen zwei Umbenennungen:** im Tausch und im Rückbau gibt es kurz keine `steam_api64.dll`. Endet das Spiel
  genau dort, startet es nicht mehr und kann sich nicht selbst helfen. Braucht die VM und eine Entscheidung (etwa
  `ReplaceFileW`, ein weiterer Import, oder ein Rückbau im Ladeteil).
- **Start mit gemischtem Stand:** endet das Spiel hart zwischen `momi_running` und `done`, lädt der nächste Start eine halbe
  oder neue `assets.zip` und den neuen Mod, bevor dieser Code zurückbaut; eine verwaiste MOMI kann dabei weiterschreiben
  (Plan 5.4.5: unter Windows hilft nur der Ladeteil oder der Weg von Hand). Die Plan-Abnahme „nach jedem Abbruch startet die
  Harness-EXE“ ist damit nicht erfüllt, nur „nach dem Rückbau ist der Stand alt oder neu“.
- **Anderes `abi`:** endet das Spiel hart nach dem Ladeteil-Tausch und vor `net\current`, lädt der neue Ladeteil das alte
  Netzteil nicht. Dann läuft dieser Code gar nicht und der Rückbau findet nie statt.
- **A0.7 (S23b):** hält das Spiel `assets.zip` offen, hängt daran dreierlei: ob MOMI sie unter dem laufenden Spiel umschreiben
  darf, ob das Zurückstellen per Umbenennen geht (sonst bleibt der Rückbau jedes Mal stehen), und mit welcher Freigabe sie
  offen ist. `begin()` fragt nicht, ob gerade eine Koop-Sitzung läuft; das gehört zum Einhängen.
- **Rückfall des Ladeteils** auf `net\last_good` (`../shim-windows/steam_api64_proxy.c`) läuft an `installed.json` vorbei:
  danach ist das Netzteil alt, `installed.json` nennt die neue `seq`, und das Bündel wird nie wieder angenommen. Braucht eine
  Entscheidung: ein Feld im Manifest für Sicherheitsupdates (dann `net\last_good` und die alte `mpnet`-DLL löschen, S10b)
  und ein Abgleich von `net\current` mit `installed.json` beim Start.
- **Nachgeschobenes Bündel:** `update.c` lädt während des Einbaus weiter; `staged_clear()` löscht `staged.json` auch dann, wenn
  sie inzwischen ein neueres Bündel nennt (neuer Download, kein Schaden). Beim Einhängen: nichts laden, solange
  `mp_install_busy`.
- **Vorhandene `mpnet-<version>.dll`:** trägt ein Bündel die Version von `net\last_good`, löscht der Lauf deren Datei.

Offen und bekannt, ohne Sperre:

- Nie auf echtem Windows gelaufen. In die VM gehören: alle Journal-Fälle auf NTFS, der Rückbau mit wirklich geladenem
  Ladeteil, Defender und Smart App Control beim Kindprozess (A0.5), ob `GetExitCodeProcess` nach `TerminateProcess` schon
  „beendet“ meldet, bevor MOMI ihre Handles geschlossen hat, und ob MOMI eigene Kinder startet (`TerminateProcess` trifft nur sie selbst).
- Die MOMI-Exe wird in der Vorprüfung gehasht und später über ihren Pfad gestartet; wer in den Ordner schreiben darf, kann sie
  dazwischen tauschen (er könnte auch das Netzteil selbst tauschen).
- Ein Fehlversuch zählt auch, wenn das Spiel während des Einbaus beendet wird: dreimal in der ersten Minute beendet führt zu `needs_setup`.
- Nicht gebaut: `Update-Einbauen.bat` und die Texte des Mods zu `needs_setup` (S21, S15), das Einhängen (S17).
- MOMI läuft bei jedem Bündel, auch wenn sich der Mod-Ordner nicht geändert hat (jedes Mal rund 635 MB neu geschrieben).
- Ein von MOMI gemeldeter Spielordner mit Zeichen außerhalb von ASCII wird nicht verglichen.
- `check-winapi` vergleicht die Prototypen von `CreateProcessW` und den drei Attributlisten-Funktionen nicht (Ausnahmeliste in
  `win/check_winapi.sh`), nur Strukturen, Konstanten, `GetExitCodeProcess` und `TerminateProcess`.
- Der Zweig „Datei lässt sich nicht ansehen“ im Rückbau ist nur gelesen, nicht getestet (unter Wine lässt sich der Fehler nicht erzeugen).

## Kanal zum Mod (`chan.h`, `files.c`, `chan.c`, `auto.c`; Plan AP15a, AP22, S16a)

Was das Relay über `out.json`, `mp_control.json` und `remote.json` mit dem Mod besprach, läuft hinter einer Schnittstelle
`mp_ch` (`chan.h`): `tick` (eine Runde begrenzte Arbeit), `recv` (neuester ganzer Zustand oder Steuerung des Mods),
`send` (Seite der Partnerin, der Text von `remote.json`), `clear` (Sitzung zu Ende, Partnerin weg). Dahinter stehen zwei Kanäle:

- **Dateikanal** (`mp_file_ch_init`, `files.c`, Name `file`): schaut höchstens alle `MP_FILES_POLL_MS` (10 ms) auf Zeit, Größe und
  Dateinummer von `out.json` und `mp_control.json` und liest nur nach einer Änderung. `out.json` von vor dem Start (älter als
  2 s davor) gilt als Rest einer alten Sitzung, `mp_control.json` nicht. `remote.json` wird über `.tmp` und Umbenennen
  geschrieben und bei gleichem Text nicht noch einmal, solange die Datei da ist.
- **Speicherkanal** (`mp_mem_ch_init`, `chan.c`, Name `mem`): über `mp_host.chan_take`/`chan_put` (Kern `../common/channel.c`).
  Eine Kanalnachricht ist ein Stück `<Art><Nr>.<i>/<n>|<Bytes>` (`s` Zustand, `c` Steuerung, `r` Seite der Partnerin) oder eine
  Quittung `a<Nr>.<i>`. Nachrichten über ein Stück (32 700 Byte unter Windows) werden geteilt, zwischen UTF-8-Zeichen
  geschnitten und beim Empfänger zusammengesetzt, höchstens `MP_MAX_JSON_BYTES`. Falsche Reihenfolge, doppeltes Stück, fremde
  Nummer und Überlänge verwerfen die ganze Nachricht (Zähler `bad`). Von einer langen Nachricht sind höchstens `MP_CH_WINDOW`
  (4) Stücke ohne Quittung unterwegs, weil der Kern je Richtung nur 8 Nachrichten hält; bleiben Quittungen `MP_CH_STALL_MS` aus,
  gibt der Sender auf (Zähler `stalled`) und `send` nimmt die nächste. Solange eine lange Nachricht unterwegs ist, antwortet
  `send` mit `MP_E_AGAIN`: der Aufrufer bietet den neuesten Stand in der nächsten Runde wieder an. Das Format gilt auch für
  die Mod-Seite (`mp_channel_*`, S16b); es steht vollständig in `chan.h`.

Unabhängig vom Kanal bleiben Dateien (`files.h`): `mp_status.json` (`mp_status_set`, `mp_status_tick` alle 500 ms, Schema des
Relays plus Feld `chan` mit `mem` oder `file`; nur feste Schlüssel aus Kleinbuchstaben, Ziffern und `_`) und die Dateien der
Weltkopie (`mp_snap_*`: Anfrage und Antwort über `mp_snap_request`/`mp_snap_ready`, `mp_resync`, `mp_apply_world`, Empfang in
`<name>.part` und Umbenennen erst beim Abschluss). Das Protokoll der Weltkopie gehört zu `snapshot.c` (S13).
`auto.c` ist die Regel aus `AutoRelay.cs` als reine Funktion: `mp_auto_step` sagt zu jeder neuen `mp_control.json`, ob die
Sitzung bleibt, nur die Steam-Tür bewegt wird oder neu gestartet wird. Nichts davon ist vor S17 eingebunden.

- **Speicher**: `mp_file_ch` rund 2 MiB, `mp_mem_ch` rund 2,2 MiB, je einmal aus dem Block von `mpnet_start`; danach keine Belegung.
- **Nicht gebaut**: die Mod-Seite (S16b), der Spiel-läuft-Fühler und die Update-Tür aus `AutoRelay.cs`
  (im Spielprozess ist das Spiel nie weg), der nicht atomare Notweg von `WriteRemoteLockedAsync`.
- **Prüfung**: `tests/test_files.c` (Fälle aus `OutFileWatcherTests.cs`, `RemoteWriteTests.cs`, `StatusReporterTests.cs`,
  `RelayFileStoreTests.cs`), `tests/test_auto.c` (AutoRelay-Fälle aus `SteamPartsTests.cs`, `SteamInviteTests.cs`,
  `HardeningTests.cs`), `tests/test_chan.c` (echter Kanalkern mit 32 700 Byte: 1 MiB in beiden Richtungen bitgleich,
  Ablehnungen, Aufgeben, Echo mit dem Spiel auf eigenem Thread, dieselben Zeilen über beide Kanäle).

## Datenpakete (`snapshot.*`, `crash.*`, `diag*.c`, `report_int.h`; Plan S13)

Weltkopie, Absturzbericht und Diag-Bericht (Paketart 5) wie im C#-Relay, mit denselben Dateinamen und Raten und, wo nichts
Privates im Spiel ist, denselben Bytes. Noch nicht an die Sitzung angeschlossen (S17); der Besitzer legt die Zustände einmal an
(`mp_crash_rep` rund 1,5 MiB, `mp_diag` rund 800 KiB, Arbeitspuffer für Partnerberichte `MP_DIAG_PARTNER_WORK`), nie auf einem
Stack.

- `snapshot.c`: Empfänger (`SnapshotReceiver.cs`) und Host-Seite (`RelayHost.SendSnapshot`). Grenze 64 MiB je Datei auf beiden
  Seiten, Stücke von 900 Byte, der Host liest die Dateien stückweise. Alles, was den Ordner berührt (Anfrage und Antwort,
  `.part`-Dateien, `mp_apply_world`), läuft über die `mp_snap_*`-Helfer aus `files.h`; `mp_snap_rx_init` und `mp_snap_env`
  bekommen dafür das `mp_files` des Ordners.
- `crash.c`: `CrashReporter`, `CrashReportStore`, `IntervalGate`. Im Prozess gibt es keinen Bericht im Moment des Absturzes: der
  Netzteil stirbt mit dem Spiel, findet `error_log.json` beim nächsten Start und schickt den Bericht in der nächsten Sitzung.
  **Anders als das Relay** (Plan I8): der eigene Bericht wird vor dem Ablegen und Senden mit `mp_diag_scrub` bereinigt, auch
  ein vom Relay hinterlassener, noch nicht gesendeter. `crash_pending.txt` darf nur einen `own-*`-Bericht nennen.
- `diag.c` (Berichte, Ablage, Raten), `diag_text.c` (Text wie C# ihn sieht, Bereinigung), `diag_json.c` (JSON wie
  System.Text.Json es schreibt). Die Auswertung von `log.txt` und Mod-Log läuft nur im Netzthread, je Blick höchstens 256 KiB.
  **Die Steuerung (Schalter `diag`, Rolle, `ip`, `join_code`) kommt nie aus `mp_control.json`**: beim Speicherkanal gibt es die
  Datei nicht, und eine vom Relay hinterlassene wäre veraltet. Die Sitzung reicht jede Steuernachricht des Kanals an
  `mp_diag_control`; vor der ersten wird nichts ausgewertet.
- Bereinigung: wie im Relay (Benutzername, Heimpfade auch mit Leerzeichen, IPv4, SteamID, `ip` und `join_code`), dazu
  jeder Hex-Lauf ab 32 Zeichen (Salz, voller HMAC; `docs/PLAN-HOSTSAVE.md` Abschnitt 3) und der Heimpfad, wie Wine und
  Proton ihn schreiben (`Z:\home\<name>`, auch mit doppelten Backslashes). Figur-Schlüssel `s:` oder `c:` am Wortanfang
  mit 16 oder mehr Hex-Zeichen fallen wie im Relay seit S49 (dort genau 16 oder 32 kleine, hier der ganze Lauf).
  Schlüssel und Salz fallen vor jedem Kürzen einer Logzeile und auch aus Eigenschaftsnamen; eine SteamID als JSON-Zahl
  wird zu `"<steamid>"`; als SteamID gilt auch das Präfix `7656120`. Wo „gleiche Bytes wie das Relay“ und „nichts
  Privates im Bericht“ (I8) sich widersprechen, gilt I8. Abweichungen und Abkürzungen stehen im Kopf von `diag.h` und
  `crash.h`.
- Für S17: `mp_diag_control` bei jeder Steuernachricht, `mp_diag_session` bei jedem Verbindungsaufbau, Partnerpakete nur als
  Host und hinter `mp_intake_accept`, `mp_diag` beim Stopp wischen (hält den Join-Code, wie `mp_auto`). Weltkopie:
  `mp_snap_rx_*` nur als Joiner, `mp_snap_tx_request` nur als Host (ein Host, der `snap_begin` annähme, ließe sich seine
  Welt ersetzen). `user` in `mp_diag_env` und `mp_crash_init` ist der Name, den das Betriebssystem nennt; unter Proton ist
  das nicht der Linux-Name, dort greift die Heimpfad-Regel.
- Vergleich mit dem Relay: `tests/golden/diag.txt` erzeugt das Relay selbst (`tests/golden/gen/DiagGolden.cs`, Aufruf wie oben:
  `cd tests/golden/gen && dotnet run -c Release`). `tests/test_snapshot.c`, `test_crash.c`, `test_diag.c` vergleichen Pakete,
  Dateinamen, Zustandsdateien, Bereinigung und ganze Berichte Byte für Byte; `fuzz/fuzz_diag.c` ist das Fuzz-Ziel für Paketart 5.
  **Falle:** Das Relay ab S55 schreibt für die Joinerin zuerst seinen `env`-Bericht. Ein neu erzeugtes `diag.txt` hat deshalb
  andere `report`-Zeilen `scrub` und `order`. Bis `env` hier gebaut ist, nur die Zeilen übernehmen, deren Eingabe man geändert
  hat (so geschehen für `gamecut` und `cut400`: Füllbuchstabe `x` statt `a`, weil ein langer Lauf aus `a` jetzt als Salz gilt,
  und für die zwei `scrub`-Eingaben mit Figur-Schlüsseln). Stand 487ca6e: alle übrigen Zeilen des heutigen Relays sind gleich.
- Windows: `test_snapshot`, `test_crash` und `test_diag` stehen in `WTESTS`, `make test-win` fährt sie unter Wine mit.
- Offen: der Bericht `env` (Laptop-Zustand des Joiners, im Relay seit S55) wird hier nur abgelegt, nicht erzeugt (eigene
  Spur vor S17). Der Absturzbericht kennt Hostnamen der Gegenstelle und Join-Code nicht und ist an keine Sitzung gebunden:
  ein Absturz aus einer früheren Sitzung geht an die nächste Partnerin. Die Weltkopie hat keine Frist für eine Sende- oder
  Empfangsphase, die nie endet.

## Figur der Joinerin (`figure.*`, Paketart 6 in `codec.*`; Plan S13, `docs/PLAN-HOSTSAVE.md` Abschnitte 3 und 5)

Ein Abschnitt ihrer Figur reist als Paketart 6 `FigurePart` zum Host: rohes UTF-8-JSON, 1 Byte bis 256 KiB, nur Joinerin an
Host. Wie im Relay (`Figure/FigureParts.cs`, `RelayPacketCodec.cs`) und noch nicht an die Sitzung angeschlossen (S17).

- `codec.*`: `MP_PKT_FIGURE`, `mp_codec_enc_figure`, der Fall in `mp_codec_decode` (leer `MP_E_FORMAT`, über 256 KiB
  `MP_E_LIMIT`). Ein Netzteil oder Relay von vor der Paketart 6 verwirft sie als unbekannte Art.
- `figure.c`, `mp_figure_accept`: was ein Host nimmt, in der Reihenfolge von `FigureInbox.Refusal`: Richtung (eine Joinerin
  nimmt nie ein Figurenpaket), Art und Größe, gebundene Partnerin, Rate (4 je Sekunde nach einem Stoß von 16, vor dem Lesen des
  JSON gezählt), ein JSON-Objekt mit höchstens 16 Ebenen. **Den Inhalt prüft der Mod**, das Netzteil nur Größe und Tiefe.
- `mp_figure_key`: der Schlüssel, unter dem der Host ihre Figur ablegt (`peer_key` im Status), als reine Funktion:
  `s:` + die ersten 32 Hex-Zeichen von HMAC-SHA256(Salz, `steam:` + SteamID64), ohne Steam `c:` + Installationskennung. Über
  Steam ohne Salz gibt es keinen Schlüssel. **SteamID und Salz gehören dem Aufrufer und erreichen nie Log, Status oder Bericht**;
  vom Schlüssel höchstens die ersten 4 Hex-Zeichen. `figure.c` loggt nichts und wischt, was es auf den Stack legte.
- Abweichungen vom Relay, alle strenger oder ohne Wirkung: kaputtes UTF-8 und einzelne Surrogate werden abgelehnt (`json.h`);
  die Rate rechnet in ganzen Millisekunden und Tausendsteln statt mit Gleitkomma (der Windows-Bau hat keins).
- Für S17 und S12: genommene Teile samt Schlüssel an den Mod reichen (im Relay `fh_in.json`), dabei höchstens
  `MP_MAX_FIGURE_QUEUED` halten; als Joinerin die Liste des Mods holen und ein Teil je `MP_FIGURE_SEND_MIN_MS` senden, beim
  Verlassen den Rest auf einmal; das Salz kommt über den Steuerkanal, die SteamID aus der Steam-Schicht; `mp_figure_key` einmal
  je Sitzung mit der ersten Kennung rufen, eine später genannte Kennung ändert den Schlüssel nicht. `mp_figure_rx` einmal je
  Host-Lauf anlegen, nicht je Verbindung (sonst kauft ein Neuverbinden einen neuen Stoß).
- Prüfung: `tests/test_figure.c` gegen `tests/golden/figure.txt` (vom Relay selbst, `tests/golden/gen/FigureGolden.cs`: Paketbytes,
  Grenzen, Urteile von `FigureInbox`, Ratenfolge, Schlüssel mit Attrappen-IDs), `fuzz/fuzz_figure.c` mit Korpus; `test_figure`
  steht in `WTESTS`. `figure.txt` allein neu erzeugen: Generator in einen leeren Ordner schreiben lassen
  (`dotnet run -c Release -- <ordner>`) und nur diese Datei übernehmen (Falle bei `diag.txt`, siehe oben).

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

## Sitzung (`sess.h`, `session.c`, `net_main.c`; Plan S17a)

`session.c` ist `RelayHost.cs`, `RelayClient.cs`/`ClientSession.cs` und `AutoRelay.cs` über der Naht `session.h`: Steuerung aus
dem Kanal (`chan.h`), Host und Joiner, Weltkopie (`mp_snap_*`), Partnerbindung (`mp_bindings`), Update (`mp_update`, Senden über
`mp_sess_upd_*`), Absturz- und Diagnoseberichte (`mp_crash_*`, `mp_diag_*`, Partnerpakete nur beim Host gespeichert).
`net_main.c` setzt `mpnet.h` um: ein Block aus `plat_mem_take`, ein Netz-Thread mit 10-ms-Takt, `mpnet_stop` wartet mit Frist.
Steam (S17b): `net_main.c` holt die Steam-API über `mp_net_steam_source` (zweite Ausnahme zu Regel 4: einmal vor `mpnet_start`
gesetzt; S12b liefert die echte, Tests und Labor die Attrappe `../shim-spike/labsteam.c`); ohne Quelle meldet Steam `steam_off`.

- **Regeln aus Plan S17**: (1) Ein altes Relay hält `Global\MomiMpRelay-<sha16>` oder `Global\mt-relay-<sha16>` (sha16 = SHA-256
  des groß geschriebenen Pfads, wie `ToUpperInvariant`: Windows über `LCMapStringEx` mit invarianter Locale, also auch Umlaute);
  dann `reason:"old_relay_running"`, eine Logzeile und neuer Versuch alle 2 s (Linux: kein Mutex, immer frei). Ohne Sperre fasst
  der Stopp `remote.json` nicht an (sie gehört dem alten Relay).
  (2) Der UDP-Port ist nur gebunden, solange „Play over Steam“ aus ist; Steam an ohne Steam-Transport meldet `steam_off`.
- **Steam-Sitzung (`sess_steam.c`, Plan S17b)**: Warten auf Einladungen bei Rolle `off` mit Steam an (`steam_waiting`/`steam_off`,
  `steam_invite.json` wie `SteamInviteListener`, Einladungen 10 min im Speicher, nie mit Token in einer Datei), Einladen beim
  Steam-Host (`steam_friends.json`, `steam_invite_req.json`, `steam_invite_ack.json` wie `SteamInviteHost`), Beitritt über
  `invite` mit dem Token als erstem Schlüssel und dem Code nur als Ersatz (M2, nie umgekehrt), Partner-Pin `steam_partner.txt`
  für beide Rollen. Liegengebliebene Dateien eines Absturzes werden beim Start des Wartens bzw. der Steam-Tür entfernt.
- **Beitrittsrecht** (`mp_control.json` Feld `join`, AP2-Anforderung F4/B7): `code` (Standard, auch ohne Feld), `friends`,
  `invite` (jeder andere Wert, auch das alte `partner`). Unter `invite` beantwortet die Steam-Tür nur eingeladene Freunde und die
  gemerkte Partnerin (`mp_steam_host_rule`); die UDP-Tür öffnet nur unter `code`, sonst `error`/`invite_only`. Ein Wechsel gilt
  ab dem nächsten Beitritt und wirft niemanden hinaus; die UDP-Tür schließt, sobald die Partnerin gegangen ist.
- **Status**: `mp_status.json` trägt jetzt `host:"inproc"`, `version` und `reason` (`old_relay_running`, `net_stopped`), nur wenn
  eine Version gesetzt ist; das Relay schreibt die Felder nicht.
- **Zustände**: Joiner sendet `out.json` nur bei Änderung (`mp_state_gate`, Steam höchstens alle 100 ms), Host schickt
  `{"players":[...]}` ohne den eigenen Eintrag des Empfängers, auch an einen Partner ohne `player_id` (MODLOG Z. 71). Ein eigenes
  `out.json`, das kein Zustand mit `player_id` ist, ersetzt den letzten guten nicht. Was der Ausgang nicht nimmt, geht im nächsten
  Takt erneut; ein Schreibfehler von `remote.json` wird nach 1 s wiederholt. Zeilen, die der Partner je Paket auslösen kann
  (`player_id` gewechselt oder belegt, Ausgang voll, Paket zu groß), stehen höchstens einmal je Minute im Log.
- **Abweichungen vom Relay** (stehen in `sess.h`): kein Hello, keine Figur-Teile (`fh_in`/`fh_out`, S49/S12), kein Partner-Update; nur IPv4 und nur Ziffernadressen (ein Hostname meldet `unreachable`); schaltet der Host Steam um,
  schließt er die andere Tür samt Partnern. Das Update holt von GitHub (AP-23); der Rückschrittboden
  (Plan Z. 676) bleibt mit der „Sperre für S17“ offen.
- **Prüfung**: `tests/test_session.c` (Fälle aus `RelayHostTests.cs`, `ClientLoopTests.cs`, `StateSendGate`,
  `HostSendsItsStateToAJoinerWhoHasSentNone`; eine volle Sitzung zwischen zwei Prozessen über echtes UDP auf Loopback mit
  Beitritt, Weltkopie, Zuständen, Trennen, Wiederbeitritt, falschem Code und dem Socket-Nachweis für Regel 2),
  `tests/interop_session.sh` (Mischbetrieb gegen `RelayHost` und `RelayClient`, `CNetSessionTests.cs`). Hilfsmodus:
  `test_session --net DIR` (Netzteil auf DIR, bis `DIR/stop` existiert; mit `MT_LAB_STEAM` über die Attrappe).
  S17b: `tests/test_sess_steam.c` (drei Knoten über die Attrappe: Einladen, Annehmen, Token zuerst, Ersatzcode, Beitrittsrecht,
  Pin, liegengebliebene Dateien, UDP-Tür je Regel), Mischbetrieb über Steam in beiden Rollen in `CNetSessionTests.cs`.
  Laborbau: `make libmpnet_lab.so` (Attrappe statt Steam, `MT_LAB_STEAM=<dir>|<id>|<name>|<id>:<name>:<app>,...`), nie ausliefern.

## UDP-Transport (`udp_lnl.c`, `udp_rx.c`, `udp_hs.c`, `lnl_chan.c`, `lnl_ring.c`)

Die Teilmenge von LiteNetLib, die das C#-Relay braucht, in C und auf dem Draht kompatibel in beiden Rollen (Host und
Joiner). Versionstext `momi-mp-udp/3`, Update-Tür `momi-mp-upd/2` (wird ohne Antwort verworfen).
PF-12: Nach dem Beweis ist jedes Datagramm der Verbindung versiegelt (Kennbyte `0x1F`, Zähler, XChaCha20-Poly1305 aus
Monocypher mit dem Sitzungsschlüssel aus dem SRP-Geheimnis, Fenster 64 gegen Wiederholung); Klartext von dieser Adresse wird
verworfen (`auth_drops`). Das C#-Relay spricht unversiegelt `momi-mp-udp/2` und wird als andere Version abgewiesen; nur die
Testhilfe `test_udp --peer` (`cfg.plain`) spricht noch `udp/2` für den LiteNetLib-Abgleich. Ein zuverlässiger,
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
| Windows | `/GS` (`-fstack-protector-strong`; im freistehenden Bau mit eigenem Cookie-Stub), `/guard:cf` (`-Xclang -cfguard`), `/DYNAMICBASE`, `/HIGHENTROPYVA`, `/NXCOMPAT`, `-ftrivial-auto-var-init=zero` | `make check-hardening-win` (in `make win`): DLL-Merkmale `DYNAMIC_BASE`, `HIGH_ENTROPY_VA`, `NX_COMPAT`, `GUARD_CF`, Cookie und CFG-Tabelle in der Ladekonfiguration, Stapelschutz in den Objekten, nur erlaubte Importe |

Linux ist umgesetzt: `CF_prod` und der Link von `libmpnet.so` tragen die Schalter (`HARD` und `LDHARD` im Makefile), `make test` prüft
sie über `make check-hardening` (`../check-hardening.sh`, gleiches Skript wie für den Shim) und scheitert, wenn Stapelschutz,
volles RELRO, `BIND_NOW` oder nicht ausführbarer Stapel fehlen. `-D_FORTIFY_SOURCE=2` und `-ftrivial-auto-var-init=zero` stehen nicht
im ELF; das Skript zählt nur die `__*_chk`-Importe. Die Windows-Zeile gilt seit dem Windows-Bau des Netzteils (nächster Abschnitt, `make check-hardening-win`). Lässt
sich ein Schalter in einem Bau nicht setzen (etwa `/guard:cf` ohne CRT), steht der Grund hier; stillschweigend weggelassen wird
keiner. `-ftrivial-auto-var-init=zero` macht Stapelsonden blind: Der Reststapel-Test in `tests/test_handshake.c` markiert sein Feld
darum mit `__attribute__((uninitialized))` (Gegenprobe: ohne die Wipes schlägt er im Produktbau an). Neue Sonden brauchen dasselbe. Die glibc-Obergrenze 2.34 gilt auch mit `_FORTIFY_SOURCE`.

## Windows-Bau (AP3, `plat_win.c`)

`make win` baut `build/win/mpnet.dll` freistehend: `clang --target=x86_64-pc-windows-msvc`, `lld-link`, keine CRT, kein
`windows.h`, keine Windows-SDK auf dem Bau-Rechner. Die DLL exportiert genau `mpnet_start` und `mpnet_stop` (`net_main.c`, S17a).

| Datei | Inhalt |
|---|---|
| `plat_win.c` | `plat.h` für Windows: Threads (`CreateThread`, losgelöst), Sperre und Bedingung (SRW), Uhren (QPC, Wanduhr), Zufall (`BCryptGenRandom`), atomare Dateien, UDP (Winsock), Logring |
| `plat_proc_win.c` | der Kindprozess aus `plat.h` (`CreateProcessW`, nur für den Einbau); bis S17 nicht in `mpnet.dll` |
| `install_win.c` | der Einbau (Abschnitt „Einbau unter Windows“); ruft selbst kein Win32 auf, nur `plat.h` und `plat_fs.h` |
| `win/rt_win.c` | die libc-Teilmenge (`mem*`, `str*`, `snprintf`), `__chkstk`, der `/GS`-Cookie, die CFG-Haken samt Ladekonfiguration, `DllMain` (setzt nur den Cookie) |
| `win/minifmt.c` | `vsnprintf` ohne CRT (`%d %i %u %x %X %c %s %p %%`, Flags, Breite, Genauigkeit); das Produkt braucht nur `%d %s %u` |
| `win/winapi.h` | handgeschriebene Win32-/Winsock-Deklarationen; `make check-winapi` hält sie gegen die echten Header |
| `win/allowed-imports.txt` | die erlaubten Importe (nur KERNEL32, WS2_32, bcrypt); aus ihr entstehen die Import-Bibliotheken, ein nicht gelisteter Aufruf lässt sich also nicht binden. Zeilen mit einem dritten Wort (`test`, `install`) darf das Produkt nicht importieren |
| `win/include/` | ersetzt die libc-Header (`-nostdinc`): ruft Netzteil-Code etwas auf, das `rt_win.c` nicht liefert, bricht schon das Übersetzen ab |
| `win/check_hardening.sh`, `win/check_winapi.sh` | die Prüfungen hinter den Make-Zielen |
| `tests/t_os.h`, `tests/test_plat.c` | derselbe Plattformtest für Linux und Windows |

Make-Ziele: `make win` (DLL und Härtungsprüfung), `make selftest-hardening-win` (dieselben Objekte ohne Härtungsschalter
gebunden: die Prüfung muss sie ablehnen), `make test-win` (Testprogramme unter Wine; ohne Wine wird nur gebaut und das
gesagt), `make check-winapi`, `make check-momi-pin`, `make check-all` (alles: Linux-Tests, TSan, Windows).
`win/include/` und `win/rt_win.c` gehören zum Produktbau; `win/test_rt.c` (Konsole, `malloc`) und `win/tests/` nur den Testprogrammen.

Absichtliche Abkürzungen und was sich zwischen Linux und Windows unterscheidet:

- **Pfade** werden als UTF-8 angenommen und für `CreateFileW` umgewandelt; kürzer als 260 Zeichen (kein `\\?\`-Präfix). Längere
  Pfade sind `MP_E_IO`, nicht `MP_E_LIMIT` (`plat.h` begrenzt nur auf `PLAT_PATH_MAX`). Der Datenordner liegt weit darunter;
  ändert sich das, kommt das Präfix dazu.
- **`plat_fs_win.c`** (`plat_fs.h`, Update): Pfade UTF-8 nach UTF-16, `/` wird `\`; bis 247 Einheiten unverändert, darüber bekommt ein absoluter
  Pfad mit Laufwerk `\\?\` (dann zählen `.` und `..` als Namen, doppelte und schließende `\` fallen weg); `plat_fs_remove_tree` setzt das Präfix auf jeden absoluten Laufwerkspfad, damit der Abstieg so tief geht, wie die Schicht anlegt. Verknüpfungen (Symlink, Junction) folgt nichts: Dateien öffnen mit
  `FILE_FLAG_OPEN_REPARSE_POINT` und lehnen eine Verknüpfung ab (`MP_E_STATE`), `plat_fs_remove_tree` löscht sie selbst und geht nie hinein.
  `pread`/`pwrite` über `OVERLAPPED` auf einem synchronen Handle, Umbenennen mit `MoveFileExW` (Datei ersetzt, Ordner nie; ohne
  `MOVEFILE_COPY_ALLOWED`, also nie als Kopie; Zugriff verweigert/Freigabeverletzung bis 100 ms wiederholt, ebenso beim Öffnen). `plat_fs_sync_dir` prüft nur, dass
  es ein Ordner ist. Nicht gekonnt: schreibgeschützte Dateien und von anderen gehaltene Ordner löscht `plat_fs_remove_tree` nicht (`MP_E_IO`),
  ein `PLAT_FS_READ`-Handle lässt sich nicht flushen. `plat_win.c` (`plat_file_*`) kennt kein Präfix; deshalb lehnt `mp_update_init` unter Windows einen Datenordner über `MP_UPDATE_DIR_WIN_MAX` (170) Bytes mit `MP_E_LIMIT` ab.
- **Verzeichnis flushen** gibt es nicht: `durable` ruft `FlushFileBuffers` für die Datei (vor und nach dem Umbenennen) und
  `MOVEFILE_WRITE_THROUGH`, wenn auf `MoveFileEx` zurückgefallen wird.
- **Umbenennen über eine offene Datei**: `MoveFileEx` ersetzt auf NTFS ein offenes Ziel wahrscheinlich nicht, auch nicht mit
  `FILE_SHARE_DELETE` (Wissen aus der Dokumentation, in Wine nicht zu sehen). Darum benennt der Schreiber über den Handle der
  Temp-Datei um (`SetFileInformationByHandle`, `FileRenameInfoEx` mit `POSIX_SEMANTICS`, Windows 10 1709 oder neuer); bei jedem
  anderen Fehler als Zugriff verweigert/Freigabeverletzung fällt er auf `MoveFileEx` zurück. Leser öffnen mit
  `FILE_SHARE_DELETE`. Schreiber und Leser wiederholen höchstens 100 ms lang (nach Zeit, nicht nach Versuchen: `Sleep(2)` dauert
  bis zu einen Zeitgeberschritt), wenn ein Leser ohne `FILE_SHARE_DELETE` (etwa .NET mit `FileShare.Read`) oder ein Virenscanner
  die Datei kurz hält.
- **Wartezeiten**: Windows beendet eine zeitbegrenzte Wartung bis zu einen Zeitgeberschritt (rund 15 ms) zu früh. Bedingung und
  `plat_udp_wait` warten den Rest nach, `plat_mutex_lock_timeout` prüft ohnehin auf der Monotonuhr; ein Timeout ist also nie früher
  als verlangt. Sie können bis zu einem Schritt später enden (Mindestauflösung der Sleep-Aufrufe).
- **UDP**: `SIO_UDP_CONNRESET` aus (ICMP-Fehler früherer Sendungen erscheinen nicht als Fehler), `IP_DONTFRAGMENT` für IPv4,
  IPv6-Socket nur v6, abgeschnittene Datagramme (`WSAEMSGSIZE`) sind `MP_E_LIMIT`, `WSAPoll` mit `POLLNVAL` für eine
  veraltete Kopie eines geschlossenen Sockets ist `MP_E_IO`. Windows vergibt Socket-Handles schnell neu: wer eine Kopie eines
  geschlossenen Sockets weiterreicht, kann bei Pech einen fremden erwischen (die Netzschicht hält nur eine Kopie je Socket).
- **Log**: Zeitstempel in Ortszeit wie unter Linux.
- **Prozessstart** gibt es nur unter Windows und nur für den Einbau (`plat_process_start`, Abschnitt „Einbau unter Windows“);
  `plat_linux.c` setzt ihn nicht um.

`/guard:cf` ohne CRT geht, braucht aber drei Dinge von Hand, die sonst die CRT liefert: die beiden Zeiger
`__guard_check_icall_fptr` und `__guard_dispatch_icall_fptr` (Vorgabe: kein Check, einfacher Sprung; der Lader von Windows
schreibt bei aktivem CFG die echten Funktionen hinein; sie liegen wie bei MSVC in der schreibgeschützten Sektion `.00cfg`,
`check_hardening.sh` prüft, dass sie in keiner beschreibbaren Sektion stehen), eine Ladekonfiguration `_load_config_used` (192 Byte, in
`win/rt_win.c`, Felder aus Symbolen, die `lld-link` selbst anlegt) und den Cookie samt `__security_check_cookie`. Der Cookie
wird in `DllMain` beim Laden aus Zeit, Zähler, Prozess, Thread und einer Stapeladresse gebildet (obere 16 Bit null wie bei der
CRT), sonst steht der feste Vorgabewert des Übersetzers darin. Ein Stapelüberlauf beendet den Prozess sofort (`int 0x29`,
`FAST_FAIL_STACK_COOKIE_CHECK_FAILURE`), ohne dass ein Handler läuft; `make test-win` prüft das mit `win/tests/gsfail.c`.

Nicht geprüft (kein echtes Windows hier; Wine ist kein Windows): der echte Windows-Lader mit CFG, Defender und Smart App
Control (dass der Lader die `.00cfg`-Seite zum Schreiben freigibt, ist MSVC-Verhalten, hier nicht gesehen), NTFS-Umbenennen unter Last, die 15-ms-Zeitgeber, Winsock-Eigenheiten, WSAStartup auf einem Rechner ohne IPv6, das
Laden in den Spielprozess. Das gehört in die Live-Proben des Spielarbeiters.
