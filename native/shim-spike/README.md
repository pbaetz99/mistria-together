# Shim-Spike (P0, Linux)

Kleinste Bibliothek, mit der sich Punkt 1 bis 3 aus `docs/PLAN-V6-NETCODE.md` Abschnitt 8 im Labor prüfen lassen: ein
`LD_PRELOAD`-Shim, der die Steam-Flat-API des Spiels abfängt und GML damit einen Zeichenketten-Kanal in den eigenen Prozess gibt.
Am 06.12.2026 im Labor mit dem Spiel gelaufen, Befund unten („P0-Ergebnis“). Kurz: der Pufferweg über `buffer_get_address` geht nicht,
der Rückweg läuft über `environment_get_variable("MOMI_MP_IN")`; `SetAchievement` muss `false` zurückgeben.

## Kanal

Das Spiel importiert 26 Flat-API-Funktionen. Nur zwei nehmen einen String aus GML, und kein Builtin gibt einen String zurück
(`GetCurrentGameLanguage` läuft nur einmal beim Start). Darum:

| Richtung | GML-Builtin | Flat-API | Wirkung |
|---|---|---|---|
| GML -> Shim, und zurück | `steam_unlock_achievement("mp\|io\|<adresse dezimal>\|<größe>\|<Nutzlast>")` | `SetAchievement` | Nutzlast (höchstens 65 524 Byte, kein NUL, leer = nur entleeren) wird in die Antwortqueue gelegt (Spike: Echo, `!echo `-Präfix wird abgeschnitten). Ist die Adresse nicht 0, schreibt der Shim noch im selben Aufruf per `process_vm_writev` die wartenden Antworten NUL-terminiert in den GML-Puffer |
| Pufferlayout | fester GML-Puffer, little endian | | Kopf 32 Byte aus u32: Magic `0x3142504D`, Größe (beide schreibt GML einmal), dann vom Shim `count`, `used`, `seq` (angenommene Sendungen), `drop`, `proto`, `up`; ab Byte 32 `count` Nachrichten je mit NUL (`native/common/channel.h`). Was nicht mehr passt, bleibt in der Queue; hinter die Größe wird nie geschrieben |
| Shim -> GML, 1 Bit | `steam_achievement_is_unlocked("mp\|ready"` oder `"mp\|bit:<k>"` oder `"mp\|ping")` | `GetAchievement` | Rückweg ohne Speicherzugriff, ein Bit je Aufruf (nur Spike, nicht im Planformat) |
| Shim -> GML, String | `steam_unlock_achievement("mp\|env\|<Nutzlast>")`, dann `environment_get_variable("MOMI_MP_IN")` | `SetAchievement` | Der Shim hält einen festen Slot `MOMI_MP_IN=` im Environment (einmal `putenv` im Konstruktor, danach nur `memcpy`, kein `setenv`) und kopiert die Nutzlast (höchstens 65 524 Byte, kein NUL) hinein; länger wird verworfen und gezählt. Das ist der Rückweg, der im Spiel funktioniert |
| Steuerung | `mp\|pop`, `mp\|reset`, `mp\|stats`, `mp\|ret\|0/1`, `mp\|direct\|0/1`, `mp\|dump\|<adresse>` | `SetAchievement` | Kopf der Queue verwerfen, Zähler leeren, Zeitwerte ins Log; Rückgabewert von `SetAchievement` für `mp\|`-Namen auf `false`/`true` schalten; Speicherkopie per Zeiger statt `process_vm_*`; 8 Quadwörter ab Adresse ins Log (Adresse dezimal, hex oder `<user_data 0x…>`) |

Alle anderen Namen gehen unverändert an die echte `libsteam_api.so` (`dlsym(RTLD_NEXT)`). Nach einem verschluckten `SetAchievement`
wird auch das folgende `StoreStats` verschluckt, sonst ginge je Nachricht ein Netzaufruf an Steam. `mp|`-Aufrufe laufen unter einem
Mutex, mit festen Puffern und Längenprüfung, und beenden das Spiel nie. Der Shim prüft die Adresse mit `process_vm_readv` (EFAULT statt
Absturz) und den Magic-Header. Log: `$MP_SHIM_LOG`, sonst `$XDG_DATA_HOME/FieldsOfMistria/momi_mp/shim.log`; die ersten 32 Aufrufe mit
Zeitstempel und Dauer, danach nur Fehler, am Ende eine Summe.

Laborattrappe: nur mit `MP_LAB_FAKE_STEAM=1` meldet `SteamAPI_InitFlat` Erfolg ohne Steam, alle Interface-Zeiger zeigen auf ein
statisches Dummy-Objekt und die Interface-Funktionen antworten lokal. Ohne die Variable läuft alles an die echte Bibliothek.

## Bau und Test

```
cd native/shim-spike
make test        # baut libmpshim.so, Stub-Bibliothek und harness, prüft die glibc-Obergrenze (2.34), läuft real und fake
```

Der Test linkt die Prüfstelle gegen `libsteam_api_stub.so` (das "Original") und läuft mit `LD_PRELOAD=libmpshim.so`, also genauso gebunden
wie das Spiel. Er prüft 42 Fälle je Modus: Weiterleitung und Verschlucken, leere Nutzlast, 65 524 Byte (und eins mehr), Nicht-UTF-8, mehrere Nachrichten je Puffer, Aufruf ohne Magic-Header,
ungültige und nicht gemappte Adressen, Adresse als `<user_data 0x…>`, zu kleiner Puffer, volle Queue, Bit-Rückweg, Environment-Rückweg, NULL-Namen, dann 1000 Round Trips mit 20 KB.
Die glibc-Grenze gilt für den Shim allein (gemessen 2.34; `strtoull` zöge 2.38 nach, darum ein eigener Hex-Parser). Das Spiel selbst braucht 2.39.
Der Exit-Code ist die Zahl der Fehler.

## Im Labor laden

```
MISTRIA_LAB_SHIM=$PWD/native/shim-spike/libmpshim.so MISTRIA_LAB_FAKE_STEAM=1 tools/lab.sh start a
python3 -I tools/mmapi.py a mp_lab_shim_roundtrip 1000        # optional zweites Argument: Nutzlast in Byte
python3 -I tools/mmapi.py a mp_lab_shim_env_roundtrip 1000 20000   # Environment-Rückweg: Runden, Nutzlast in Byte
python3 -I tools/mmapi.py a mp_lab_shim_probe                 # Pufferkopf, Adresse, Grenzfälle als JSON ins Mod-Log
python3 -I tools/mmapi.py a mp_lab_shim_cmd "ret|0"           # beliebiges mp|-Kommando; "?x" fragt steam_achievement_is_unlocked
```

Im Steam-Linux-Runtime-Container (so startet Steam das Spiel) läuft die Laborkopie so: `LD_PRELOAD` exportieren und statt der EXE
`<runtime>/_v2-entry-point --verb=waitforexitandrun -- ./FieldsOfMistria` aufrufen, dazu `PRESSURE_VESSEL_VARIABLE_DIR` auf einen
Laborordner und `PRESSURE_VESSEL_FILESYSTEMS_RW` auf Datenordner und Shim-Ordner. `_v2-entry-point` nimmt `LD_PRELOAD` aus der
Umgebung und reicht es als `--ld-preloads=` an `pressure-vessel-wrap` weiter, das den Ordner der Bibliothek in den Container exportiert.

`MISTRIA_LAB_FAKE_STEAM=1` nur setzen, wenn das Labor ohne Steam läuft. Das Spiel muss in einer Welt sein (der Mod-Tick fehlt im Titelbild),
dann liefert `mp_lab_shim_roundtrip` gesendet, empfangen, ms gesamt, ms je Nachricht, ob der Kanal antwortet, die Adresse als Text und ob der Bit-Rückweg geht.
Ohne Shim antwortet der Ping nicht, es wird nichts gesendet. Die Startoption für Steam wäre `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<pfad>/libmpshim.so" %command%`.

## Was der Spike beweisen soll (Plan Abschnitt 8)

1. Ein `steam_*`-Builtin löst im Preload-Shim einen Aufruf aus, mit Rufzeit je Aufruf (Log und `us_send_poll_per_msg`).
2. `buffer_get_address` liefert eine Zahl, die der Shim als Speicher lesen und beschreiben kann (Zeigertyp, Ausrichtung, Lebensdauer).
3. Die Rückrichtung kostet unter 0,5 ms je Frame (Ziel), gemessen von GML aus.
4. Zusätzlich: der Preload kommt im Spiel an (Ping, Log-Zeile `loaded`), und `process_vm_*` ist im Steam-Container erlaubt (`mp|memok`).

## P0-Ergebnis 06.12.2026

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
| P0.6 | 10 Minuten mit aktivem Kanal: Absturz, `[MOMI-MP]`-Fehler, RSS | 277 Runden × 1000 × 20 KB in 601 s, 0 Fehlantworten, Shim `err=0 drop=0`, keine `[MOMI-MP]`-Fehlerzeile, `error_log.json` unverändert, Spiel läuft weiter. RSS (`setenv`-Fassung): 2 767 640 kB → 2 884 292 kB nach 1 min → bis Runde 240 flach (≤ 2 885 440 kB) → 3 052 616 kB am Ende; der Sprung ist nicht proportional zur Nachrichtenzahl, Ursache nicht belegt. `putenv`-Fassung im Container, 60 000 Nachrichten: 2 659 560 → 2 737 008 kB (kurz, nicht 10 min) | Dauerlauf-Protokoll, `shim.log` `stats … err=0 drop=0`, `/proc/<pid>/status` |

Folgen für den Plan (Vorschlag, `docs/PLAN-V6-NETCODE.md` nicht geändert): Rückweg über einen festen Environment-Slot statt
GML-Puffer und `process_vm_writev`; Nachrichtengrenze bleibt 65 524 Byte, mehrere Nachrichten je Lesung brauchen ein Trennzeichen
ohne NUL (z. B. `0x1e`) oder je Frame eine Lesung je Nachricht; `SetAchievement` gibt für `mp|` `false` zurück, `skip_store` entfällt;
glibc-Grenze des Shims 2.34; Preload im Container belegt, Start über `--ld-preloads` ist der Weg für die Steam-Startoption; der Kanal
setzt voraus, dass `SteamAPI_Init` gelingt (ohne Steam ruft das Spiel die Builtins nicht), das Produkt braucht dafür eine Meldung.

## Was er nicht beweist

- Frame-Takt (Punkt 4): der Shim hängt nicht an `SDL_GL_SwapWindow`; Netzwerk und Takt fehlen ganz.
- Windows (Punkt 5): kein Proxy für `steam_api64.dll` getestet.
- Mehrere Threads: das Spiel ruft die Builtins vermutlich nur aus einem; der Mutex deckt es ab, belegt ist es nicht.
- Achievement-Toast und Steam-Overlay mit echtem, laufendem Steam; ob Steam ein `SetAchievement` mit `false` irgendwo vermerkt.
- RSS-Verlauf der `putenv`-Fassung über 10 Minuten; der Sprung am Ende des Dauerlaufs ist unerklärt.
- Nachpatch: der Shim stützt sich nur auf Symbolnamen. Nach einem Spielupdate `nm -D --undefined-only FieldsOfMistria | grep -i steam` gegen `flat.h` vergleichen.
