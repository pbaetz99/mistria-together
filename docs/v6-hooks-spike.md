# v6: Hooks in Spielfunktionen (Spike, 06.12.2026)

Nur gelesen, nichts gestartet. Werkzeuge: `objdump -d -M intel`, `readelf` (Relocations, `.eh_frame`), `strings`, kleine
Python-Skripte über die Bytes. Grundlage:

| | Linux `FieldsOfMistria` | Windows `FieldsOfMistria.exe` |
|---|---|---|
| Kennung | ELF PIE, BuildID `07db4331…`, sha256 `ce9df1ae…` | PE32+, Zeitstempel 13.10.2026, sha256 `d2daae52…`, ASLR, **kein CFG** (DllCharacteristics `0x8160`) |
| Adressen unten | vaddr = Offset ab Ladebasis | VA bei ImageBase `0x140000000` (zur Laufzeit RVA + Modulbasis) |
| Funktionsgrenzen | `.eh_frame` (20 686 FDEs) | `.pdata` (15 534 Einträge) |
| Symbole | keine (stripped) | keine |

GML-Belege beziehen sich auf die Referenz `build-25915137/assets/gml`.

## 0. Kurzfassung

1. **Die drei Absturztexte stehen nicht im Binary, sondern im Vanilla-GML.** Der native Teil führt nur `assert_eq` aus oder
   liefert einen `Err`; den Abbruch macht GML selbst (`crash` ist das Makro `throw format`, `Utilities/Debug/Panic.gml:1`).
   Ein nativer Hook sieht an diesen Stellen nur GML-Werte (Strukturen der VM), deren Aufbau unbekannt ist. Heilen dort
   hieße, VM-Objekte nativ zu bauen oder zu ändern: **nicht ohne Nebenwirkung, nicht empfohlen.**
2. **Heilen geht billiger und sicherer in GML, an Nähten, die der Mod schon so nutzt** (`T2R.write` wird heute per
   `method()` ersetzt, `MpHooks.gml:153`): `PATHFINDING.calculate_map_path` ist genauso eine ersetzbare Methode. Damit
   verschwindet „No path could be constructed“ ohne nativen Code (Abschnitt 2.3). „Location database mismatch“ ist eine
   verletzte Invariante, die der Mod beim Übernehmen von Bewohnerorten selbst herstellt (Abschnitt 2.1).
3. **Für Fakten gibt es einen guten nativen Hook:** Alle Weltfakt-Schreibvorgänge laufen durch ein `HashMap::insert` auf
   der Faktentabelle `World+0x1fd0`, auf beiden OS gleich. Ein Beobachter-Hook vor diesem `insert` meldet „Fakt X
   geschrieben“ und ersetzt die 11–12-ms-Abfrage `fact_read` bis auf Laden/Zurücksetzen (Abschnitt 3).
4. Weitere native Hooks (Speichern, Raumwechsel, Absturzbericht) bringen für die bekannten Klassen nichts, was GML nicht
   schon kann (Abschnitt 5).

## 1. Wie Spielfunktionen im Binary zu finden sind

Jede GML-Builtin-Funktion wird über einen Registrierungsblock angemeldet: `lea` auf den vollen Rust-Pfad
(`mistria::runner::api::<modul>::<name>`), Kürzen am letzten `::` (Panik „function did not have a `::` in it“), Eintrag in
eine Namenstabelle (Panik „name already existed!“). Der Funktionswert ist ein Rust-Closure-Objekt, dessen Vtable im
Slot 3 auf einen **Shim** zeigt. Der Shim zerlegt die GML-Argumente und ruft den eigentlichen Rumpf. Beleg Windows
`hyperpath_calculate_map_path`: Registrierung `0x140123b9a`, Konstruktor `0x140019c00` schreibt Vtable `0x140a94368`
nach `[obj+0x28]`, Slot 3 = `0x14006bdb0`. Ausgewertet für alle 411 Registrierungen (Windows 401 aufgelöst, Linux 149 über
`R_X86_64_RELATIVE`-Relocations; die nicht aufgelösten nutzen eine andere Konstruktorform und sind hier nicht nötig).

| Builtin | Linux Reg. / Shim / Rumpf | Windows Reg. / Shim / Rumpf |
|---|---|---|
| `t2_write_world_fact` | `0x5dac3c` / `0x370a20` / `0x3e10a0` | `0x140111bca` / `0x140026580` / `0x140099830` |
| `hyperpath_calculate_map_path` | `0x5ecc0c` / `0x3b39e0` / `0x3d35e0` | `0x140123b9a` / `0x14006bdb0` / (über `0x14008bca0`, nicht verfolgt) |
| `assert_eq` | `0x607296` / `0x3b62c0` / `0x433c30` | `0x14010fa4f` / `0x14006e7e0` / `0x1400c2ac0` |
| `__native_crash` | – / `0x376d10` | `0x140113baa` / `0x14002cce0` |
| `buffer_save` | `0x5d93dc` / `0x36bf60` | `0x14011036a` / `0x140021560` |
| `room_goto` | `0x6062c2` / (4 Kandidaten) | `0x140136511` / (4 Kandidaten) |

Aufrufkonvention der Shims (Rust-ABI, kein `extern "C"`): Linux `rdi`=Closure, `rsi`=VM, `rdx`=Kontext, `rcx`=Zeiger auf
Argument-Slice, Rückgabe als Paar in `rax:rdx`. Windows dieselbe Reihenfolge in `rcx, rdx, r8, r9`, Rückgabe ebenfalls
`rax:rdx` (Beleg: `0x14006e7e0` gibt den Wert von `0x1400c2ac0` unverändert zurück, ohne versteckten Rückgabezeiger).
Ein C-Detour kann ein `rax:rdx`-Paar unter Win64 nicht als normale Funktion zurückgeben; **Shims daher nur mit
Assembler-Thunk hooken.** Der Fakt-Hook in Abschnitt 3 braucht das nicht.

## 2. Absturzklassen

### 2.1 „Location database mismatch for …“

- **Quelle:** `scripts/GameplaySystems/Pathfinding/PathfindingUtils.gml:20-26`, `assert_eq(self.owner.me.location_position.location_id, CURRENT_LOCATION_ID, "Location database mismatch …")`
  in `pathfinding_util_get_itinerary`. Aufrufer: `objects/system/parents/par_NPC.gml:160` (Zustand `NpcState.Pathfinding`,
  `create` → `begin_pathfinding`) und `objects/obj_cameo.gml:62`.
- **Nativ:** Der Text kommt in keinem der beiden Binaries vor (Suche über alle Bytes, 0 Treffer). Native Stelle ist nur
  `assert_eq` (Tabelle oben), die bei Ungleichheit einen Fehler zurückgibt; nicht abgefangen wird er zum Laufzeitfehler.
- **Ursache im Koop:** Eine Bewohner-Instanz steht im aktuellen Raum, ihr Datenbankort (`NPCS[i].location_position`) zeigt
  auf einen anderen Ort, und die Instanz wechselt in `Pathfinding`. Der Mod setzt genau diesen Ort beim Joiner
  (`MpNpc.gml:325`: `location_position = new LocationPosition(_w.loc, …)`), während die Instanz noch existiert.
- **Nativer Heilpunkt:** keiner ohne Nebenwirkung. Ein Hook in `assert_eq` müsste am Meldungstext erkennen, welche
  Zusicherung fällt (gilt für alle Zusicherungen des Spiels), und würde den Fehler nur verschlucken; danach läuft
  `pathfinding_util_create_local_path` mit einem Ziel aus einem fremden Raum weiter und endet in
  `par_NPC.gml:174` („cannot get to their destination“, ebenfalls `crash`).
- **Heilung (GML, im Mod):** Invariante beim Übernehmen herstellen: Wechselt `_w.loc` weg von `CURRENT_LOCATION_ID` und die
  Instanz existiert, Instanz so behandeln wie Vanilla beim Verlassen des Raums (Reservierungen frei, `itinerary =
  undefined`, Zustand `Default`, dann `instance_destroy`), **bevor** der Ort umgeschrieben wird. Bausteine dafür stehen
  schon in `MpNpc.gml:445-454`.

### 2.2 „ERROR … PathfindingSubTree.gml:94 we lost our path somehow?“

- **Quelle:** `scripts/GameplaySystems/BehaviorTrees/SubTrees/PathfindingSubTree.gml:94`, `error(…)` und danach
  `return Status.Ok`. `error` ist nur ein Logeintrag (`Utilities/Debug/Logger.gml:20`). **Das ist kein Absturz**, nur ein
  Zeichen, dass `me.itinerary` außerhalb des Raums verschwand, während das Gehirn im Wegbaum stand. Das passt zu
  `MpNpc.gml:452` (`_npc.itinerary = undefined`). Folge: Der Baum schließt den Weg ab. Kein Hook nötig.

### 2.3 „No path could be constructed to that destination“ (NpcDatabase.gml:81, Pathfinding.gml:125)

- **Nativ:** Anzeige-Funktion des Fehlertyps `PathfindErr` mit vier Varianten (Sprungtabelle): „No path could be
  constructed to that destination“, „Attempted to path to an inaccessible position“, „Attempted to path out of bounds“,
  „non-pathfinding (ie, a cutscene) point given“. Linux `0x848de0` (Text `0x17e686`), Windows `0x14049cd80` (Text
  `0x140b6ae88`, Länge `0x30`). Der Fehler kommt als `Err` aus `hyperpath_calculate_map_path` (Rumpf Linux
  `0x3d35e0`, leiht `World` und ruft die Hyperpath-Suche `0x53fce0`/`0x5404b0`).
- **Weg in den Absturz:** `scripts/GameplaySystems/Pathfinding/Pathfinding.gml:115-135`: `try { hyperpath_calculate_map_path(…) }
  catch(e) { error(…) /* Zeile 125 */; crash("{}", e) }`. Der Fehler **wird in GML gefangen** und von Vanilla neu geworfen.
  `NpcDatabase.gml:81` ist `run_brain(npc.brain)`, der Aufrufer im Stapel.
- **Nativer Heilpunkt:** Ein Shim-Hook müsste statt `Err` ein GML-Struct `{paths: []}` in der VM anlegen. Dafür fehlt die
  VM-Allokations-ABI: **nicht empfohlen.**
- **Heilung (GML, im Mod), gleiche Naht wie `T2R.write`:** `PATHFINDING` ist ein Struct (`objects/Game.gml:26`), alle fünf
  Aufrufer gehen über `PATHFINDING.calculate_map_path(…)` (`PathfindingSubTree.gml:31`, `NpcDatabase.gml:194` und `:233`,
  `T2r.gml:1375`, `Mist/Std.gml:380`). Der Mod ersetzt die Methode durch eine Hülle: Original rufen, bei Ausnahme statt
  `crash` ein `Itinerary` mit genau einem `ItineraryItem(end, end, 0)` zurückgeben. Vanilla behandelt das schon:
  `PathfindingSubTree.gml:35-39` setzt den Bewohner bei abweichendem Startort ans Ziel („is jumping“). Das entspricht dem
  Ortssprung wie beim Zeitsprung; außerhalb des Raums schließt Distanz 0 den Weg im nächsten Takt ab. In Szenen
  (`MIST.running`, `Std.gml:380`) die Hülle nicht eingreifen lassen, dort bleibt Vanilla. Einmal je Bewohner und Tag
  loggen, damit echte Datenfehler sichtbar bleiben.

### 2.4 Fehler aus `mistria/src/runner/pathfinding.rs`

27 Panik-Orte (Rust-`Location`-Strukturen, Linux `0xe5e398…0xe5f660`, Zeilen 45–289). Sie liegen in `0x40a370`
(17 Orte), `0x419c40` und `0x434100`. Alle drei hängen nur an `0x598010`, das über einen Funktionszeiger (`0xe61a30`,
vermutlich ein Lade-Closure, Annahme) läuft, also beim Aufbau der Welt, nicht bei der Wegsuche im Spiel. Das sind echte
Rust-Paniken (Index, `unwrap`); kein Hook kann sie heilen, nur eine gültige Eingabe verhindert sie. Windows: Pfad als
`mistria\src\runner\pathfinding.rs` an vier Stellen, dazu ein Tracing-Ereignis `pathfinding.rs:301` (Log, kein Absturz).
Welche Eingabe sie auslöst, ist ohne Laufzeitlog nicht zu sagen (offen).

### 2.5 Raumwechsel vor der Spielinitialisierung (Wunschbrunnen)

Letzter Bericht des Spiels: `runtime error: bad object 'undefined'`, `objects/obj_wishing_well.gml:65`. Dort steht
`if CALENDAR.season() == …`: Der Raum wurde betreten, bevor `CALENDAR` existierte. Das ist eine Reihenfolgefrage im GML.
Ein Hook in `room_goto` müsste wissen, wann das Spiel bereit ist; das weiß nur GML. **Heilung im Mod:** Raumwechsel des
Mods erst, wenn `CALENDAR != undefined` (bzw. das Bereit-Signal, das der Mod schon nutzt). Kein nativer Hook.

### Urteil zu Ziel 1

Kein nativer Punkt erkennt den ungültigen Zustand früher oder billiger als GML, und keiner kann ihn ohne Kenntnis des
VM-Objektmodells heilen. Die drei Heilungen gehören in den Mod (Abschnitte 2.1, 2.3, 2.5), zusammen etwa 60 Zeilen GML.
Die Annahme „nicht per GML abfangbar“ stimmt nur für `try/catch` um die Aufrufer; die Nähte davor sind erreichbar.

## 3. Weltfakten: Schreibweg und Hook „Fakt geschrieben“

### 3.1 Befund

- `t2_write_world_fact` (Rumpf Linux `0x3e10a0`, Windows `0x140099830`): leiht `World` aus einer `RefCell`
  (Linux `call 0x6127e0`, dann `mov qword [rax], -1` als Sperre; Windows `0x14023faa0`, gleiche Sperre). **Nicht-atomare
  RefCell-Sperre: Die Welt wird nur von einem Thread benutzt** (dem Spielthread). Dann `lea rsi,[rcx+0x1fd0]` und Aufruf
  `insert(out, map=World+0x1fd0, key, value)`: Linux `0x623220`, Windows `0x14024e540`. Danach optional ein Eintrag
  unter `World+0x948` (Linux `0x946bf0`, Windows `0x14055f7e0`; Bedeutung offen, vermutlich Ablaufzeit).
- `insert` ist `hashbrown::HashMap<String, Wert>::insert` (Hasher bei `map+0x20`, Gruppen-Probe mit `pcmpeqb`,
  Schlüsselvergleich per `bcmp`). Schlüssel ist ein Rust-`String` `{cap @+0, ptr @+8, len @+0x10}` (Beleg: `insert` liest
  `ptr` aus `[r15+0x8]`, `len` aus `[r15+0x10]`). Das alte Ergebnis geht über den Zeiger `out` zurück, die Register
  `rax:rdx` werden nicht genutzt.
- Andere Faktschreiber laufen durch **dasselbe** `insert` (Linux 17 Aufrufstellen in 16 Funktionen, z. B. über
  `t2_request_conversation` → `0x3de840` → `0x4074a0`, `t2_list_conversations` → `0x3e1770` → `0x407a50`, `t2_why` →
  `0x3dee30` → `0x41aec0`, `t2_begin_game` → `0x3e0740`, Aktionsausführer `0x424d50` → `0x408a20` sechsmal; Windows 47
  Aufrufstellen in 28 Funktionen). Das sind die „nativen“ Schreibvorgänge, die `MpHooks.gml:190` und `:296` heute nur
  über die Abfrage findet.
- Die Faktentabelle wird an 23 Stellen je OS über `+0x1fd0` angefasst; ganz ersetzt wird sie nur in `0x3e0fa0` und
  `0x41a3b0` (Linux, `movups [r+0x1fd0]`): Zurücksetzen bzw. Laden. Diese Fälle stößt GML an (`t2_reset_world`,
  `t2_begin_game`), der Mod kennt sie und behält dafür die volle Abfrage.
- **Achtung:** Dieselbe `insert`-Instanz bedient jede Tabelle mit gleichem Schlüssel- und Werttyp, auch von anderen
  Threads (`0x598010` hängt an einem Funktionszeiger, Annahme Ladethread). Der Hook muss nach Tabellenzeiger filtern.
- `T2R.update()` läuft in jedem Bild (`objects/Game.gml:576`, `step_begin`) und schreibt jedes Mal etwa zehn
  Spielerwerte (`T2r.gml:35-48`: `gold`, `health`, `held_item` …). Der Hook sieht also rund 600 Schreibvorgänge je
  Sekunde; „geschrieben“ heißt nicht „geändert“.

### 3.2 Hook-Entwurf H1 (Beobachter, beide OS)

```
insert-Prolog ──jmp──► hk_fact(out, map, key, val)          (C, normale Konvention: 4 Zeiger, void)
                         if map == atomic_load(&facts_map):   O(1), kein I/O
                             h = fnv1a(key.ptr, min(len,63))
                             trylock(dirty_mu) ? Satz[h] = Name (Dedupe, 256 Plätze) : atomic_inc(dropped)
                         else if !kalibriert: kalibrieren(map, key)
                         return trampolin(out, map, key, val)
```

- **Aufrufkonvention:** Linux SysV `rdi=out, rsi=map, rdx=key, rcx=val`; Windows Win64 `rcx, rdx, r8, r9`. Vier Zeiger, keine
  Rückgabe in Registern, also als normale C-Funktion `void hk(void*, void*, const RString*, void*)` schreibbar.
  Callee-saved-Register (Win64 auch `xmm6-15`) hält der C-Compiler ein.
- **Kalibrierung ohne Spielstandsänderung:** `facts_map` ist anfangs 0. Der Hook merkt sich den Tabellenzeiger, sobald
  die Schlüssel `gold` und danach `health_percent` mit **demselben** `map` kommen (beide schreibt Vanilla jedes Bild). Ein
  Probefakt würde im Spielstand landen und entfällt darum. Neu kalibriert wird, wenn das Paar später mit einem anderen
  Zeiger kommt (neue Welt nach Laden).
- **Ausgabe:** Der Netz-Thread nimmt `dirty_mu` nur für das Kopieren des Satzes (höchstens 256 × 64 B), leert ihn und gibt
  die Namen über den vorhandenen Kanal an den Mod (Linux Dateikanal, Windows Speicherkanal), als neue Zeilenart
  `facts_dirty`. Der Mod legt sie in das vorhandene `dfacts` (heute nur aus der `T2R.write`-Hülle) und vergleicht nur diese
  Namen mit der Grundlinie (`MpHooks.gml:346-362`); seine Regel `mp_prog_personal_rule` (`MpProgress.gml:93`) filtert die
  Bildwerte wie bisher. Ist `dropped` gestiegen oder der Hook aus, macht der Mod eine volle Abfrage wie heute.
- **Gewinn (Schätzung):** `fact_read` 11–12 ms fällt im Normalbetrieb weg; volle Abfrage nur noch bei Laden, Zurücksetzen,
  `dropped > 0` und als seltene Gegenprobe.

### 3.3 Signatur H1

Der Prolog von `insert` ist **nicht eindeutig** (Linux 14, Windows 6 gleiche Instanzen anderer Tabellen). Gesucht wird
darum der eindeutige Rumpf von `t2_write_world_fact`, und das Ziel kommt aus dessen `call`:

| | Muster | Treffer in `.text` |
|---|---|---|
| Linux A1 | `49 8B 44 24 18 49 8D 54 24 08 48 8D B1 D0 1F 00 00` (`mov rax,[r12+18h]; lea rdx,[r12+8]; lea rsi,[rcx+1FD0h]`) | 1 (`0x3e10e4`) |
| Linux A2 (≤ 0x100 nach A1) | `48 8D BC 24 80 00 00 00 48 8D 54 24 68 48 8D 4C 24 28 E8 ?? ?? ?? ??` | 1 (`0x3e11a2`, Ziel `0x623220`) |
| Linux Prolog-Prüfung am Ziel | `55 41 57 41 56 41 55 41 54 53 48 81 EC A8 00 00 00 48 89 CD 49 89 D7 49 89 F6 48 89 7C 24 08 4C 8D 6E 20` | 14 (Familie, als Gegenprobe) |
| Windows A1 | `49 8B 46 18 49 8D 5E 08 48 8D 97 D0 1F 00 00` (`lea rdx,[rdi+1FD0h]`) | 1 (`0x140099876`) |
| Windows A2 (≤ 0x100 nach A1) | `48 8D 8C 24 90 00 00 00 4C 8D 44 24 78 4C 8D 4C 24 38 E8 ?? ?? ?? ??` | 1 (`0x140099925`, Ziel `0x14024e540`) |
| Windows Prolog-Prüfung | `41 57 41 56 41 55 41 54 56 57 55 53 48 81 EC C8 00 00 00 66 44 0F 7F 84 24 B0 00 00 00` | 6 (Familie) |

Der Offset `0x1fd0` steht in A1 und wird beim Kalibrieren gegengeprüft: `map - 0x1fd0` muss ein Zeiger sein, den
`t2_write_world_fact` als Welt benutzt (nur Plausibilität: ausgerichtet, im Heap).

## 4. Detour-Technik (gilt für H1 und spätere Hooks)

- **Ort und Zeit:** Im Ladeteil, nach bestandenem Selbsttest, **auf dem Spielthread** im ersten Aufruf des
  `GetNextCallback`-Hooks (Plan 1.2; die Pumpe kommt 7–8 s nach dem Start, vor jedem Spielstand). Nicht in Konstruktor,
  `DllMain` oder `InitFlat` (das läuft auf einem eigenen Steam-Thread, Gate A0.1).
- **Modulbasis:** Linux `dl_iterate_phdr` (Eintrag mit leerem Namen = Programm, ausführbares `PT_LOAD`); Windows
  `GetModuleHandleW(NULL)` und `.text` aus dem PE-Kopf.
- **Trampolin:** Ausgeschnittene Bytes enthalten keine rip-relativen Befehle. Linux: `push rbp; push r15; push r14`
  (`55 41 57 41 56`, genau 5 Byte); Windows: `push r15; push r14; push r13` (`41 57 41 56 41 55`, 6 Byte). Trampolin =
  diese Bytes + `jmp` zurück. Seite in ±2 GiB der Funktion: Linux `mmap` mit Adresshinweis und
  `MAP_FIXED_NOREPLACE`, Windows `VirtualAlloc` in 64-KiB-Schritten abwärts ab Modulbasis (wie MinHook). Liegt nichts in
  Reichweite: Hook aus.
- **Schreiben:** Beide Ziele sind 16-Byte-ausgerichtet (`0x623220`, `0x14024e540`). Seite auf RWX (`mprotect` /
  `VirtualProtect`), dann **ein** ausgerichteter 8-Byte-Speicherbefehl `E9 rel32` + die ursprünglichen Bytes 5–7, damit
  kein anderer Thread einen halben Sprung sieht; danach RX und unter Windows `FlushInstructionCache`. Vorher die 8
  Originalbytes vergleichen (Prolog-Prüfung), sonst nicht schreiben.
- **Threads:** Der Detour läuft auf jedem Thread, der `insert` ruft. Außer dem Spielthread kommen nur fremde Tabellen
  vorbei; für sie kostet der Hook einen atomaren Lesezugriff und einen Vergleich. Der Spielthread wartet nie: `trylock`,
  bei Misserfolg nur `dropped++`.
- **Kein Ausbau:** Der Hook bleibt bis Prozessende (Plan 1.3: kein Code beim Beenden). Ein Abschalten zur Laufzeit ist ein
  Flag im Detour, kein Rückpatchen.
- **Selbsttest beim Start (alles muss stimmen, sonst nichts patchen):** A1 genau einmal; A2 genau einmal binnen 0x100
  Byte nach A1; `call`-Ziel in `.text`; Prolog-Bytes wie erwartet; Trampolinseite in Reichweite. Ergebnis in
  `shim_state` und `mp_status.json` als `hook_facts=on|miss:<schritt>|off`.
- **Selbsttest im Betrieb:** Kalibrierung binnen 120 s nach dem ersten Bild des Spielstands, sonst `hook_facts=nocal`, Mod
  bleibt bei der Abfrage. Gegenprobe des Mods: einmal je Spieltag eine volle Abfrage; findet sie eine Änderung, deren Name
  der Hook seit der letzten Abfrage nicht gemeldet hat, schaltet der Mod für die Sitzung auf Abfrage zurück und meldet
  `facts_hook_gap`.
- **Nach Spiel-Updates:** Die Muster hängen an Registerwahl und Stapeloffsets des Compilers; nach einem Neubau des Spiels
  ist ein Nicht-Treffer wahrscheinlich und gewollt sicher (`miss`, Abfrage wie heute). Bekannte Builds (BuildID bzw.
  sha256 der Exe) können zusätzlich mit festen RVAs geführt werden; unbekannte nur über Muster und Selbsttest. Der Offset
  `0x1fd0` ist Teil von A1: ändert sich das Layout von `World`, trifft A1 nicht mehr.

## 5. Weitere native Stellen für „flawless MP“

| Stelle | Fundort | Urteil |
|---|---|---|
| Raumwechsel vor Spielinit (Wunschbrunnen) | `room_goto` Reg. Linux `0x6062c2`, Windows `0x140136511` | GML-Reihenfolge (2.5), kein Hook |
| Speichern | `buffer_save` Shim Linux `0x36bf60`, Windows `0x140021560`; `vault_save_vault`, `checksum_set_save_is_tampered` registriert | für die bekannten Klassen kein Bedarf; Speichern steuert GML |
| Absturzbericht (`error_log.json`, „VM backtrace“) | Schreiber Linux `0x45bbd0`, Windows `0x1400eb4e0` | nur Beobachter möglich (Partner früher informieren); das Netzteil liest den Bericht schon beim nächsten Start, Zeitüberschreitung meldet den Abbruch: kein Hook |
| `assert_eq`-Beobachter | Rumpf Linux `0x433c30`, Windows `0x1400c2ac0` | würde nur melden, welche Zusicherung fällt; Bericht enthält das schon |
| `hyperpath_calculate_map_path` | Shim Linux `0x3b39e0`, Windows `0x14006bdb0` | ersetzt durch GML-Hülle (2.3) |

## 6. Risiken

1. **Fakten außerhalb von `insert`:** Ein Schreiber, der den Wert über `get_mut` ändert oder in dem der Compiler `insert`
   eingebettet hat, bleibt unsichtbar. Nicht ausschließbar ohne Laufzeittest; abgefangen durch die tägliche Gegenprobe
   und den Rückfall auf Abfrage.
2. **Gleiche `insert`-Instanz für andere Tabellen:** behandelt durch den Zeigerfilter und die Kalibrierung mit zwei
   Schlüsseln. Fehlkalibrierung würde nur falsche Namen melden; der Mod vergleicht Werte, Schaden ist eine Extraprüfung.
3. **Codeänderung zur Laufzeit:** Patchen, während ein anderer Thread den Prolog ausführt; gemildert durch den
   ausgerichteten 8-Byte-Schreibvorgang und den Zeitpunkt (Spielthread im eigenen Hook). Virenschutz unter Windows kann
   `VirtualProtect` auf `.text` auffällig finden (Gate A0.5 um diesen Fall erweitern).
4. **GML-Hülle für `calculate_map_path`:** Ein Bewohner springt sichtbar ans Ziel statt zu laufen; bei echten
   Datenfehlern geht der Hinweis im Log unter, wenn das Loggen fehlt.
5. **Rust-ABI ist nicht stabil:** Für H1 egal (vier Zeiger), für Shim-Hooks bräuchte es Assembler-Thunks je OS.

## 7. Aufwand (Schätzung)

| Arbeit | Stunden |
|---|---|
| GML: Hülle `PATHFINDING.calculate_map_path` mit Ortssprung, Ausnahme für Szenen, Log | 3 |
| GML: Invariante Bewohnerort/Instanz in `MpNpc` (2.1) | 4 |
| GML: Raumwechsel des Mods erst nach Spielinit (2.5) | 1 |
| H1 Ladeteil: Mustersuche, Trampolin, Patch, Selbsttest, beide OS | 12 |
| H1 Satz, Netz-Thread-Weitergabe, Zeile `facts_dirty`, Mod-Seite `dfacts`, Gegenprobe | 6 |
| Tests: Harness mit nachgebauter Funktion (Prolog und Rumpf als Bytes), TSan für Satz und Sperre, Laborlauf beide OS mit Vergleich Hook gegen volle Abfrage über einen Spieltag | 8 |
| **Summe** | **34** |

## 8. Offene Gates

- G-H1a (Labor, Linux und Windows): Ein Spieltag mit Gespräch, Quest, Museum, Schlafen. Jede Änderung, die die volle
  Abfrage findet, muss der Hook vorher gemeldet haben. Messen: Takt-Max und Bild-Max ohne `fact_read`.
- G-H1b: Kalibrierung nach Laden eines zweiten Spielstands in derselben Sitzung.
- G-2.3: Wegfehler im Labor erzwingen (Ziel auf blockiertes Feld), Hülle springt, kein Absturz, beide Rollen.
- Offen: Bedeutung von `World+0x948`; Auslöser der Paniken in `pathfinding.rs`; Windows-Rumpf von
  `hyperpath_calculate_map_path` nicht verfolgt.
