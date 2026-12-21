# Linux-Shim (aus dem P0-Spike, Stand P1 offline)

`LD_PRELOAD`-Shim, der die Steam-Flat-API des Spiels abfängt und GML damit einen Zeichenketten-Kanal in den eigenen Prozess gibt
(`docs/PLAN-V6-NETCODE.md` Abschnitte 3 und 5). Der Ordner heißt aus P0 noch `shim-spike`, der Inhalt ist seit P1 offline der
Produkt-Shim. Am 06.12.2026 lief der Spike im Labor mit dem Spiel (Befund unten, „P0-Ergebnis“); der Stand hier ist nur gegen Stubs
geprüft, die Messliste für den Spieltest steht im Plan, Abschnitt 9, „P1 offline“.

## Kanal

| Richtung | GML-Builtin | Flat-API | Wirkung |
|---|---|---|---|
| GML -> Shim | `steam_unlock_achievement("mp\|io\|<Nutzlast>")` | `SetAchievement` | Nutzlast leer = nur entleeren; `!echo <x>` = `<x>` zurück an GML (Selbsttest, am Trenner `0x1e` in mehrere Nachrichten geteilt); sonst eine Nachricht an die Brücke zum Relay. Höchstens 65 524 Byte, länger wird ganz verworfen und gezählt. Rückgabe immer `false`, damit das Spiel kein `StoreStats` nachschickt |
| Shim -> GML | `environment_get_variable("MOMI_MP_IN")` direkt nach dem Aufruf | | Umgebungsplatz (Slot): `SEP proto\|seq\|drop\|count`, dann `count`-mal `SEP Nachricht`, `SEP` = `0x1e` und erstes Zeichen des Slots (GML holt ihn mit `string_char_at`). Der Shim legt `MOMI_MP_IN=` beim ersten `mp\|`-Aufruf einmal per `putenv` an (statischer Puffer) und schreibt danach nur noch hinein; kein `setenv`, keine Allokation. Was nicht passt, bleibt für den nächsten Aufruf in der Queue |

Protokoll und Grenzen im Kopf von `../common/channel.h`, Kern in `../common/channel.c` (für Linux und Windows gleich). Der
Pufferweg über `buffer_get_address`, die Bit-Abfrage über `GetAchievement` und das Verschlucken von `StoreStats` (`skip_store`)
sind entfallen; `GetAchievement` und `StoreStats` gehen unberührt an Steam. Alle anderen Namen gehen unverändert an die echte
`libsteam_api.so` (`dlsym(RTLD_NEXT)`); der Shim exportiert nur `SteamAPI_InitFlat`, `SteamAPI_Shutdown`, `SteamAPI_ManualDispatch_GetNextCallback` und `SteamAPI_ISteamUserStats_SetAchievement`.

Laufzeit im Spielprozess:
- Lazy-Init: Der Konstruktor tut nichts. Erst der erste `mp|`-Aufruf legt Slot, Crash-Marker und Log an, und nur wenn
  `/proc/self/exe` auf `/FieldsOfMistria` endet; in Fremdprozessen der Steam-Kette bleibt der Shim ein reiner Durchreicher.
- Selbsttest: nach `putenv` muss `getenv("MOMI_MP_IN")` den eigenen Puffer liefern, sonst bleibt der Shim inaktiv.
- `momi_mp/shim_state` (atomar ersetzt): nach `SteamAPI_InitFlat` im Spielprozess `loaded pid=<p> init=<r> net=<n> [netv=<v>]` (bei Crash-Marker
  `inactive …`); `init` ist das echte Ergebnis, 0 = Steam läuft. `net=` zuerst `loading`, dann `none` (kein `net/current`, der Relay-Weg),
  `up`, `rollback` (auf `net/last_good` zurückgestellt und gestartet), `inactive` (zwei frühe Abstürze in Folge), `abi_mismatch`
  (`mpnet_start` antwortet `MP_E_ABI`) oder `load_failed`. `netv` ist die laufende Fassung. Keine Datei = Shim nicht geladen. Die Datei
  wird später noch einmal ersetzt (`loading` -> Endwert); der Mod vergleicht `pid` mit seinem eigenen Prozess, statt sie zu löschen.
- Crash-Marker `momi_mp/shim.starting`: angelegt beim Lazy-Init, gelöscht nach dem ersten Echo. Liegt er beim Start, bleibt der Shim
  inaktiv und der Mod läuft über Dateien; aufheben mit `make shim-reset` (gleiches `XDG_DATA_HOME` wie das Spiel).
- Datenordner: `$XDG_DATA_HOME`, sonst `~/.local/share`, dann `FieldsOfMistria/momi_mp`; Log dort in `shim.log`.
- `mp|`-Aufrufe laufen unter dem Mutex des Kanals, mit festen Puffern und Längenprüfung, und beenden das Spiel nie.

## Ladeteil (Netzteil im Spielprozess)

Nach `SteamAPI_InitFlat` startet der Shim einen Ladefaden (Signale blockiert, abgekoppelt). Er liest `momi_mp/net/current` (Fassung `<v>`,
nur `[A-Za-z0-9][A-Za-z0-9._-]*`), prüft `net/mpnet-<v>.so` (regulär, dem Nutzer gehörig, nicht für andere schreibbar), schreibt den
Crash-Marker, `dlopen`t sie und ruft `mpnet_start(&host)` (`../net/mpnet.h`, `MPNET_ABI` 1). Kein Konstruktor, kein `atexit`, kein
`dlclose`, kein `join`: Der Prozess darf mit lebendem Netzfaden enden.

- Host-Tabelle: `steam_sym` (echte Bibliothek per `RTLD_NEXT`; `InitFlat`, `Shutdown` und `ManualDispatch_*` bleiben dem Spiel und
  liefern `NULL`), `steam_enter`/`steam_leave` (Mutex mit 200 ms Grenze; danach gilt Steam als tot und `steam_enter` antwortet 0),
  `cb_take` (Ring), `log` (in `shim.log`), `data_dir`. Keine Kanalfunktionen: auf Linux sind es Dateien.
- Rückrufe: `GetNextCallback` ruft zuerst das Original, dann werden 1251, 1252 und 337 (höchstens 312 Byte) in einen Ring von 16 Plätzen
  kopiert (eigener Mutex, nur für ein `memcpy`). Voll: verwerfen und zählen, nie warten.
- `SteamAPI_Shutdown`: Zustand `loading/starting/up -> stopping` (atomar), so beginnt nach Shutdown kein `mpnet_start` mehr und
  `mpnet_stop` überlappt keinen Start (höchstens 500 ms Wartezeit; das Netzteil stoppt dabei seinen Transport und schließt jede
  Steam-Sitzung); danach `steam_dead` setzen (kein neuer Steam-Aufruf eines anderen Threads), `steam_mu` höchstens 200 ms (ein laufender
  Aufruf endet), etwa 1 s Steam-Callbacks auf dem Spielthread (neue Sitzungsanfragen werden geschlossen), erst dann das echte `Shutdown`.
  Ohne `steam_mu` in 200 ms bleibt das echte `Shutdown` aus (S23a A0.4: ein überlappender Aufruf stürzt in `steamclient.so` ab).
  Prüfstelle: `sd-calls` (zehnmal Beenden, während ein Thread Steam aufruft) und `sd-slowcall` (Aufruf länger als 200 ms), ohne Sperre rot.
- Absturzmarker `net.running` (`<Fassung> <Treffer>`): vor dem Laden geschrieben, nach sauberem `mpnet_stop` oder nach 120 s Laufzeit
  (`MP_NET_STABLE_S`) gelöscht. Liegt er beim Start: erster Treffer bei einer Fassung, die nicht `net/last_good` ist -> `net/current` zurück
  auf `last_good` (`net=rollback`); zweiter Treffer in Folge -> `net=inactive` bis `make shim-reset`. `net/last_good` schreibt der Lader
  selbst, sobald eine Fassung sauber endete oder 120 s stand. Dasselbe Zurückstellen gilt, wenn eine neue Fassung sich nicht laden lässt
  oder `mpnet_start` sie ablehnt.
- Nie im Fremdprozess, nie ohne `net/current`.
- Die echten Zeiger von `Shutdown`, `GetNextCallback` und `SetAchievement` löst der `InitFlat`-Hook vor dem Ladethread auf: `dlsym`
  wartet auf die Ladesperre, die `dlopen` des Netzteils hält (gemessen: sonst hängt der Hook so lange wie der Konstruktor).
- Grenze: ohne Steam (Gate A0.2) kommt nie ein `Shutdown`; zwei Sitzungen unter 120 s in Folge gelten dann als Abstürze (`inactive`).
  Für die Labor-Serie das Spiel per SIGTERM an die Spiel-PID beenden und den `lab.sh stop`-Weg (kill auf gamescope) einmal messen.
- Leeres Netzteil für die Labor-Serie (20 Starts/Enden): `make libmpnet_empty.so`, im Labor-HOME als `net/mpnet-<v>.so` plus `net/current`
  ablegen, ohne `FAKENET_*`. `mpnet_start`/`mpnet_stop` melden nur `MP_OK` und schreiben `fakenet.log`; nie in `--prod`.
  Gelaufen am 08.12.2026 (`tests/lab/ld1.sh`, Fälle LD1 und LD2, Bericht `tests/lab/runs/2026-12-08-s09-lab.md`): 20 von 20, Prozessende 277 bis
  372 ms nach SIGTERM, zwei SIGKILL in Folge -> `inactive`, `make shim-reset` -> `up`. `lab.sh stop` (kill auf gamescope) gemessen: das Spiel
  ist erst nach 5,1 s weg, ohne `Shutdown`, der Marker bleibt; für den Ladeteil ist das ein unsauberes Ende.

Laborattrappe: `libmpshim_labfake.so` (`labfake.c`) beantwortet alle 26 Steam-Importe ohne Steam (`InitFlat` gelingt). Nur im
Labor und nur hinter dem Shim laden: `LD_PRELOAD=libmpshim.so:libmpshim_labfake.so`; der Shim selbst hat keinen Fake-Zweig.

## Bau und Test

```
cd native/shim-spike
make test        # Shim, Attrappe, Stub und Prüfstelle bauen; Härtung (../check-hardening.sh), glibc-Obergrenze 2.34 und Exporte
                 # gegen ../expected-imports.txt prüfen; Kanal-Test dreimal (ASan/UBSan, TSan, Windows-Grenze 32 700); Prüfstelle in acht Läufen
make sanitize    # die vier Netzfälle (callbacks, shutdown, rollback, load) unter ASan/UBSan
make tsan        # dieselben unter TSan
make check-all   # test, sanitize, tsan, test-measure
```

Die Prüfstelle `harness.c` wird zweimal gebaut: als `FieldsOfMistria` (der Shim hält sie für das Spiel) und als `harness`
(Fremdprozess). Beide linken gegen `libsteam_api_stub.so` (das „Original“) und laufen mit `LD_PRELOAD`, also genauso gebunden wie das
Spiel, jeweils mit eigenem `XDG_DATA_HOME` unter `t/`. Läufe: `real` (Steam aus: `InitFlat` scheitert, `init=1`), `fake`
(Attrappe, `init=0`), `marker` (Crash-Marker liegt: inaktiv, alles geht an Steam), `foreign` (kein Spielprozess: kein Slot, keine
Dateien); dazu die Netzfälle mit `libmpnet_fake.so` (`fakenet.c`, nur Testattrappe) als Netzteil: `callbacks` (Ring, 312-Byte-Schnitt, Überlauf,
Reihenfolge, `steam_sym`-Sperrliste), `shutdown` (fünf Kindprozesse: sauber, `mpnet_stop` hängt, `steam_mu` gehalten, während Laden,
während Start; jeweils die Dauer des Hooks), `rollback` (Absturz ohne Shutdown per `exit_group`, Marker, zwei Treffer, `make shim-reset`,
Stabil-Regel mit `libmpshim_stable1.so`, das 1 s statt 120 s nimmt), `load` (nichts installiert, Name mit `../`, Datei fehlt oder kein ELF, für andere beschreibbar, ABI-Fehler, `mpnet_start` scheitert, neue Fassung lädt nicht -> Rückfall). Geprüft: Weiterleitung, Lazy-Init, `shim_state`, Crash-Marker, Echo, drei Nachrichten je Slot, leerer Aufruf, falsches
Kommando, Nicht-UTF-8, 65 524 Byte und eins mehr, Ringüberlauf ohne Brücke, 1000 Runden mit 20 KB. Gleichzeitiges Schreiben
(Brücken-Thread) und Lesen (Spiel-Thread) prüft `../common/test_channel.c` unter TSan. Exit-Code = Zahl der Fehler.

## Im Labor laden

```
MISTRIA_LAB_SHIM=$PWD/native/shim-spike/libmpshim.so MISTRIA_LAB_FAKE_STEAM=1 tools/lab.sh start a
python3 -I tools/mmapi.py a mp_lab_shim_io 1000 20000     # Runden, Nutzlast in Byte; Ergebnis als JSON ins Mod-Log ("shim io")
```

`MISTRIA_LAB_FAKE_STEAM=1` lädt die Attrappe aus demselben Ordner hinter dem Shim und gehört nur in ein Labor ohne Steam. Das Spiel
muss in einer Welt sein (der Mod-Tick fehlt im Titelbild). Im Steam-Linux-Runtime-Container läuft die Laborkopie so: `LD_PRELOAD`
exportieren und statt der EXE `<runtime>/_v2-entry-point --verb=waitforexitandrun -- ./FieldsOfMistria` aufrufen, dazu
`PRESSURE_VESSEL_VARIABLE_DIR` auf einen Laborordner und `PRESSURE_VESSEL_FILESYSTEMS_RW` auf Datenordner und Shim-Ordner.
`_v2-entry-point` reicht `LD_PRELOAD` als `--ld-preloads=` an `pressure-vessel-wrap` weiter, das den Ordner der Bibliothek in den
Container exportiert. Die Startoption für Steam wäre `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<pfad>/libmpshim.so" %command%`.

## P0-Ergebnis 06.12.2026 (Spike-Stand, Kommandos von damals)

Labor Linux, Spielkopie, gamescope ohne Monitor, Steam-Attrappe (`MP_LAB_FAKE_STEAM=1`) außer wo anders genannt. Belege stehen in
`shim.log` des Labors, im Mod-Log (`shim probe:`, `shim env roundtrip`) und im pressure-vessel-Log (`$LAB/pv-var/slr-*.log`).
Urteil: **Go mit Änderungen** am Plan (siehe unten).

| Punkt | Frage | Befund | Beleg |
|---|---|---|---|
| P0.1 | Shim lädt per `LD_PRELOAD`, `steam_unlock_achievement("mp\|…")` trifft `SetAchievement` | Ja | `loaded mp-shim-spike 1 fake=1 pid=…`, `SetAchievement mp took 110 ns`; `/proc/<pid>/maps` zeigt `libmpshim.so` fünfmal |
| P0.1 | Läuft die Laborkopie im SLR4-Container wie das echte Spiel? | Nein, `tools/lab.sh` startet die EXE direkt. Containerstart über `_v2-entry-point` der echten Runtime (nur lesend) gelingt; Preload kommt an | Container-Prozess: `/etc/os-release` = „Steam Runtime 4“, `/run/pressure-vessel/pv-from-host`, libc aus `/run/host/usr/lib/libc.so.6`; pv-Log: `--ld-preloads=…/libmpshim.so`, „Exporting parent of …/libmpshim.so“; `shim.log` im Container: `loaded … pid=<container-pid>`; `mp\|memok` → `true`, 1000 × 20 KB Echo ohne Fehler |
| P0.2 | `buffer_get_address` als Adresse für den Shim | **Nein.** Das Builtin gibt ein `ptr`-Userdata zurück, kein Zahlenwert: `string()` → `<user_data 0x…>`, jede Zahlwandlung (`floor`, `int64`, `real`, `string_format`, `+0`, `buffer_write u64`) wirft „expected f64, found userdata“, `==` zweier Aufrufe ist `false`. Die Hex-Adresse zeigt auf die Userdata-Box (+0 = 0, +8 = 0xffff…fffe), erst Box+32 zeigt auf den Pufferinhalt (Magic gefunden). Für ein Produktprotokoll nicht nutzbar | Mod-Log `shim probe:` (`addr_type: "ptr"`, `addr_int: false`, `same_call: false`), `shim.log` `dump: +32 -> magic`, `pull_to: buffer not readable, magic or cap wrong` |
| P0.2 | `process_vm_*` auf den eigenen Prozess vs. Zeiger, Yama | `process_vm_readv` auf die eigene PID geht auf dem Host und im Container (`ptrace_scope` = 1 greift nicht für den eigenen Prozess). Zeigermodus (`mp\|direct\|1`) ist gebaut und im Harness geprüft, im Spiel nicht gemessen, weil keine nutzbare Adresse vorliegt | `mp\|memok` → `true` (Host, Lauf 5; Container, Instanz b) |
| P0.3 | Pufferkopf per `buffer_u32`, Nachrichten ab Byte 32 mit NUL, 20 KB, Grenze 65 524 B, `mp_chan_pull` −1/−2 | `buffer_u32`-Lesen stimmt mit der u8-Zusammensetzung überein (`u32_eq_u8: true`). Mehrere NUL-getrennte Nachrichten je Puffer: im Spiel nicht prüfbar (kein Pufferzugriff), nur im Harness. Umgebungs-Rückweg: 20 KB sauber, 65 524 B kommen durch, 65 525 B werden verworfen und gezählt. −1/−2 nur im Host-Test `native/common/test_channel.c` (ASan, UBSan, grün); `channel.c` ist nicht in den Spike gelinkt | Mod-Log `shim env roundtrip 3x65522 B` `received: 3`, `3x65523 B` `received: 0`; `shim.log` `error: env: payload longer than MSG_MAX`, `drop=3` |
| P0.4 | Rufzeit `steam_unlock_achievement` mit 20 KB (Ziel < 0,5 ms), 1000-Runden-Echo | Weit unter dem Ziel. Host: Senden 8,8 µs im Mittel (max 116), Lesen per `environment_get_variable` 1,6 µs (max 5), 21 ms für 1000 Runden; 100 B: 1,6 µs / 0,2 µs; 1 KB: 1,6 µs / 0,3 µs. Container: Senden 4,4 µs (max 21), Lesen 1,9 µs (max 18), 16 ms. Shim-intern 147 ns im Mittel, max 25,6 µs über 180 136 Aufrufe (`putenv`-Slot); die frühere `setenv`-Fassung lag bei 1 081 ns | Mod-Log `shim env roundtrip 1000x20000 B`, `shim.log` `stats … mean_ns=147 max_ns=25600` |
| P0.5 | Rückgabe `true`/`false` von `SetAchievement`: Einfrieren, Toast, `StoreStats`, echte Bibliothek ohne Steam | Der Rückgabewert kommt in GML an (`steam_unlock_achievement` liefert `true`, nach `mp\|ret\|0` `false`). Bei `true` ruft das Spiel nach **jedem** `SetAchievement` ein `StoreStats`; bei `false` keines. Der Plan hat Recht: `false` zurückgeben, dann entfällt `skip_store`. Kein Einfrieren: 59,9 fps über 601 s Dauerlauf. Toast mit Attrappe nicht beobachtbar (kein Overlay). Echte `libsteam_api.so` ohne laufendes Steam: `SteamAPI_InitFlat` → 1 (Fehler), Spiel-Log „Failed to initialize Steam“, danach ruft das Spiel `SetAchievement` **nie**, `steam_unlock_achievement` gibt `false`, der Kanal ist tot | `shim.log` `store_skip=32` (ret true) gegen `store_skip=0 store_pass=0` nach 34 Aufrufen (ret false); Instanz ohne Attrappe: `shim.log` nur `loaded` und `InitFlat -> 1`, `mp_lab_shim_cmd ping` → `false` |
| P0.6 | 10 Minuten mit aktivem Kanal: Absturz, `[MT]`-Fehler, RSS | 277 Runden × 1000 × 20 KB in 601 s, 0 Fehlantworten, Shim `err=0 drop=0`, keine `[MT]`-Fehlerzeile, `error_log.json` unverändert, Spiel läuft weiter. RSS (`setenv`-Fassung): 2 767 640 kB → 2 884 292 kB nach 1 min → bis Runde 240 flach (≤ 2 885 440 kB) → 3 052 616 kB am Ende; der Sprung ist nicht proportional zur Nachrichtenzahl, Ursache nicht belegt. `putenv`-Fassung im Container, 60 000 Nachrichten: 2 659 560 → 2 737 008 kB (kurz, nicht 10 min) | Dauerlauf-Protokoll, `shim.log` `stats … err=0 drop=0`, `/proc/<pid>/status` |

Folgen für den Plan (Vorschlag, `docs/PLAN-V6-NETCODE.md` nicht geändert): Rückweg über einen festen Environment-Slot statt
GML-Puffer und `process_vm_writev`; Nachrichtengrenze bleibt 65 524 Byte, mehrere Nachrichten je Lesung brauchen ein Trennzeichen
ohne NUL (z. B. `0x1e`) oder je Frame eine Lesung je Nachricht; `SetAchievement` gibt für `mp|` `false` zurück, `skip_store` entfällt;
glibc-Grenze des Shims 2.34; Preload im Container belegt, Start über `--ld-preloads` ist der Weg für die Steam-Startoption; der Kanal
setzt voraus, dass `SteamAPI_Init` gelingt (ohne Steam ruft das Spiel die Builtins nicht), das Produkt braucht dafür eine Meldung.

## Was noch fehlt

- Brücke zum Relay (UDP-Loopback im `mp|io`-Aufruf) und das Relay-Gegenstück; bis dahin füllen Sendungen nur den Ring (8, Überlauf in `drop`).
- Alles aus der Messliste im Plan (Abschnitt 9): Slot mit `0x1e` im Spiel, Zeiten der neuen Fassung, RSS über 10 Minuten, Start über die
  echte Steam-Startoption mit Overlay und Toast, ob Steam ein `SetAchievement` mit `false` vermerkt, Mehrthread im Spiel.
- Nachpatch: der Shim stützt sich nur auf Symbolnamen. Nach einem Spielupdate `nm -D --undefined-only FieldsOfMistria | grep -i steam`
  gegen `../expected-imports.txt` vergleichen.
