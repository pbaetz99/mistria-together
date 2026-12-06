# Shim-Spike (P0, Linux)

Kleinste Bibliothek, mit der sich Punkt 1 bis 3 aus `docs/PLAN-V6-NETCODE.md` Abschnitt 8 im Labor prüfen lassen: ein
`LD_PRELOAD`-Shim, der die Steam-Flat-API des Spiels abfängt und GML damit einen Zeichenketten-Kanal in den eigenen Prozess gibt.
Nichts davon wurde bisher mit dem echten Spiel gestartet, nur der Test unten ist gelaufen.

## Kanal

Das Spiel importiert 26 Flat-API-Funktionen. Nur zwei nehmen einen String aus GML, und kein Builtin gibt einen String zurück
(`GetCurrentGameLanguage` läuft nur einmal beim Start). Darum:

| Richtung | GML-Builtin | Flat-API | Wirkung |
|---|---|---|---|
| GML -> Shim, und zurück | `steam_unlock_achievement("mp\|io\|<adresse dezimal>\|<größe>\|<Nutzlast>")` | `SetAchievement` | Nutzlast (höchstens 65 524 Byte, kein NUL, leer = nur entleeren) wird in die Antwortqueue gelegt (Spike: Echo, `!echo `-Präfix wird abgeschnitten). Ist die Adresse nicht 0, schreibt der Shim noch im selben Aufruf per `process_vm_writev` die wartenden Antworten NUL-terminiert in den GML-Puffer |
| Pufferlayout | fester GML-Puffer, little endian | | Kopf 32 Byte aus u32: Magic `0x3142504D`, Größe (beide schreibt GML einmal), dann vom Shim `count`, `used`, `seq` (angenommene Sendungen), `drop`, `proto`, `up`; ab Byte 32 `count` Nachrichten je mit NUL (`native/common/channel.h`). Was nicht mehr passt, bleibt in der Queue; hinter die Größe wird nie geschrieben |
| Shim -> GML, 1 Bit | `steam_achievement_is_unlocked("mp\|ready"` oder `"mp\|bit:<k>"` oder `"mp\|ping")` | `GetAchievement` | Rückweg ohne Speicherzugriff, ein Bit je Aufruf (nur Spike, nicht im Planformat) |
| Steuerung | `mp\|pop`, `mp\|reset`, `mp\|stats` | `SetAchievement` | Kopf der Queue verwerfen, Zähler leeren, Zeitwerte ins Log |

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
make test        # baut libmpshim.so, Stub-Bibliothek und harness, prüft die glibc-Obergrenze (2.39), läuft real und fake
```

Der Test linkt die Prüfstelle gegen `libsteam_api_stub.so` (das "Original") und läuft mit `LD_PRELOAD=libmpshim.so`, also genauso gebunden
wie das Spiel. Er prüft 38 Fälle je Modus: Weiterleitung und Verschlucken, leere Nutzlast, 65 524 Byte (und eins mehr), Nicht-UTF-8, mehrere Nachrichten je Puffer, Aufruf ohne Magic-Header,
ungültige und nicht gemappte Adressen, zu kleiner Puffer, volle Queue, Bit-Rückweg, NULL-Namen, dann 1000 Round Trips mit 20 KB.
Der Exit-Code ist die Zahl der Fehler.

## Im Labor laden

```
MISTRIA_LAB_SHIM=$PWD/native/shim-spike/libmpshim.so MISTRIA_LAB_FAKE_STEAM=1 tools/lab.sh start a
python3 -I tools/mmapi.py a mp_lab_shim_roundtrip 1000        # optional zweites Argument: Nutzlast in Byte
```

`MISTRIA_LAB_FAKE_STEAM=1` nur setzen, wenn das Labor ohne Steam läuft. Das Spiel muss in einer Welt sein (der Mod-Tick fehlt im Titelbild),
dann liefert `mp_lab_shim_roundtrip` gesendet, empfangen, ms gesamt, ms je Nachricht, ob der Kanal antwortet, die Adresse als Text und ob der Bit-Rückweg geht.
Ohne Shim antwortet der Ping nicht, es wird nichts gesendet. Die Startoption für Steam wäre `LD_PRELOAD="$LD_PRELOAD${LD_PRELOAD:+:}<pfad>/libmpshim.so" %command%`.

## Was der Spike beweisen soll (Plan Abschnitt 8)

1. Ein `steam_*`-Builtin löst im Preload-Shim einen Aufruf aus, mit Rufzeit je Aufruf (Log und `us_send_poll_per_msg`).
2. `buffer_get_address` liefert eine Zahl, die der Shim als Speicher lesen und beschreiben kann (Zeigertyp, Ausrichtung, Lebensdauer).
3. Die Rückrichtung kostet unter 0,5 ms je Frame (Ziel), gemessen von GML aus.
4. Zusätzlich: der Preload kommt im Spiel an (Ping, Log-Zeile `loaded`), und `process_vm_*` ist im Steam-Container erlaubt (`mp|memok`).

## Was er nicht beweist

- Frame-Takt (Punkt 4): der Shim hängt nicht an `SDL_GL_SwapWindow`; Netzwerk und Takt fehlen ganz.
- Windows (Punkt 5): kein Proxy für `steam_api64.dll`, nichts gebaut.
- Ob der Preload im Steam-Linux-Runtime-Container (`pressure-vessel`) ankommt; nur im Labor ohne Container geprüft.
- Mehrere Threads: das Spiel ruft die Builtins vermutlich nur aus einem; der Mutex deckt es ab, belegt ist es nicht.
- Ob `SetAchievement` mit `true` ohne `StoreStats`-Folge aus dem Spiel sich so verhält wie angenommen (statisch aus dem Binary gelesen, nie gelaufen).
- Nachpatch: der Shim stützt sich nur auf Symbolnamen. Nach einem Spielupdate `nm -D --undefined-only FieldsOfMistria | grep -i steam` gegen `flat.h` vergleichen.
