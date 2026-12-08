# Laborlauf 08.12.2026 - Erweiterungs-PoC, Eingang im Dorf (Zweig spike/ext-poc2)

Labor 3 (Port 7780), a = Host, b = Joinerin, zwei echte Spiele, Relay aus diesem Zweig. Fotos (alle angesehen) liegen im Hauptprojekt unter
docs/ext-poc/ mit Vorsatz `entrance-`, nicht in diesem Zweig. Alle Texte sind Platzhalter.

## Bau

- Eingang: Mod-Objekt `obj_mp_ext_gate` (`par_interactable`, Spiel-Sprite `spr_decor_moon_gate_v1_spring`, Hinweis "Take the road") am alten Schildplatz
  (aqb_ari_board +40 px). Dazu ein Tür-Objekt des Spiels `obj_roomtransition` (4x2 Kacheln, Ziel `zz_mt_area`) direkt unter dem Bogen: Hineingehen
  ohne E geht auch. Beides gibt es nur, solange Fakt `mt_ext_unlocked` gesetzt ist und `ext` auf beiden Seiten gleich ist (solo nur der Fakt);
  sonst werden beide zerstört, vorher ist nichts da.
- Türpaar: Gebietstür in `rm_zz_mt_area.tmx` mit Ziel Dorf (Richtung 180), Eingang im Dorf mit Ziel Gebiet. Hinein: Start des Gebiets (23, 232).
  Zurück: das Spiel sucht beim Ankommen im Dorf nach der Tür mit Ziel = Herkunft (`Taxi.resolve_player_position`). Die Dorf-Tür gibt es dann noch
  nicht (`TAXI.arrive()` läuft in `Game.room_start`, vor `game.room_changed`), also setzt `mp_ext_on_room` die Figur mit derselben Formel vor die Tür
  (Mitte der Tür-Box, +8 px unter der Unterkante, Blick nach unten). Kein `safe_position` mehr.
- `mp_wayb_door` (Laborbefehl) und die Hoftür sind entfernt. `map_location` des Gebiets steht in `zz_mt_area.toml` (Reiter Dorf).
- Versionsschutz (kleinste Lösung): `zz_mt_area` steht am **Ende** von `LocationId` (Id 88, LEN 89, Town bleibt 84), Orte werden alphabetisch nach Schlüssel
  geordnet, der Name `zz_` hält sie hinten. Zusätzlich trägt jeder Zustand `ext: "poc2:<LocationId.LEN>"` (`mp_ext_id()`), `mp_read_state` prüft
  `mp_ext_partner_ok`: bei Abweichung wird der Partner ignoriert, es erscheint eine Meldung (`ext_mismatch`), die Joinerin geht auf Rolle "off".
  Nur GML, kein Relay-Umbau. Grund: Ids gehen als Zahlen über das Netz; ein Nachtrag am Ende verschiebt keine bestehende Id, und der Vergleich fängt
  jeden Partner mit anderer Ortsliste (anderes Paket, ältere Fassung, ohne Erweiterung) ab, bevor Zahlen falsch gelesen werden.

## Ergebnisse

| Fall | Ergebnis | Messung / Foto |
|---|---|---|
| E1 vor dem Freischalten nichts sichtbar | GEHT | `gate` 0, `open` false, kein Bogen, kein Hinweis: entrance-e1-before-unlock-a.png, -b.png |
| E2 nach dem Freischalten sichtbar auf a und b, Hinweis beim Näherkommen | GEHT | `gate` 1, Fakt synchron; entrance-e2-after-unlock-a.png, -b.png; Hinweis "Take the road (placeholder)": entrance-e3-b-sees-a-before-b.png, entrance-e5-both-visible-a.png, entrance-e7-new-day-a.png |
| E3 a geht hinein, landet am Start, b sieht a verschwinden | GEHT | a `loc zz_mt_area`, (23, 162 bis 232); entrance-e3-a-in-area-a.png, entrance-e3-b-sees-a-before-b.png (vorher), entrance-e3-a-in-area-b-sees-vanish.png (nachher) |
| E4 b folgt, beide sehen sich | GEHT | beide `zz_mt_area`, Namensschilder Mia/Ari: entrance-e4-both-in-area-a.png, -b.png, entrance-e4-final-both-in-area-a.png, -b.png (letzter Stand, Name der Gegend "The Road Beyond") |
| E5 zurück: beide stehen vor dem Dorfeingang | GEHT | beide `town`, (1392, 1783); Eingang-Box x 1396 bis 1459, Unterkante y 1775; entrance-e5-back-in-front-a.png, -b.png, entrance-e5-both-visible-a.png |
| E6 Speichern im Gebiet, Laden, hinein und hinaus | GEHT, Abweichung | `mp_lab_save_here` im Gebiet (Datei hat `save_position zz_mt_area`). Continue startet trotzdem im Haus: die vorhandene Regel `deulo_mp_title_home_start` (MpTitle.gml) setzt Spielstände außerhalb eines Hauses ins Haus. Danach Dorf, Eingang da (`gate` 1), hinein und hinaus ohne Fehler, Errors=0: entrance-e6-after-load-gate-a.png, -in-a.png, -out-a.png, -out-b.png |
| E7 neuer Tag, Eingang bleibt | GEHT | Ohnmacht um 2:00 im Gebiet (Dorf-Wechsel zum Hof, Tagesende auf beiden), danach Sa 27., `gate` 1, `open` true: entrance-e7-new-day-a.png, -b.png |
| E8 b mit falschem ext: Verbindung abgelehnt, Meldung, kein Absturz, a heil | GEHT, **simuliert** | `mp_lab_ext_fake poc2:88` auf b (andere Ortszahl). Nach dem Fix: a `err []`, `open` false, `gate` 0 (Eingang weg), "Reconnecting"; b Meldung "The co-op extension of Ari doesn't match yours, so you can't play together...", Rolle off, Errors=0 auf beiden: entrance-e8-wrong-ext-a.png, -b.png. Log: "ext mismatch: partner 'poc2:89', ours 'poc2:88'" und umgekehrt |
| E9 Fehlerzeilen, "failed to make" | siehe unten | |

## E9

- "failed to make": 0 in `log.txt` und `gs.out` von a und b in allen vier Läufen (nach dem Fix gezählt, auch nach dem Welt-Abgleich beim Beitritt).
  Zum Vergleich: der Lauf `2026-12-08-tiled-wayb` (Gebiet ohne Eingang) hatte 1253 solche Zeilen beim Joiner (Grid.gml:1150, belegte Fläche im Hof, andere
  Ursache). Ein eigener Lauf **ohne** die Erweiterung als Grundlinie wurde nicht gemacht.
- Fehlerzeilen im Spielprotokoll: 1 (Steam-Start im Labor, jeder Lauf). Dazu ab dem Laden eines Standes mit Brief im Postfach 1 weitere:
  `Inbox.gml:139 missing letter mt_ext_poc_letter`. Der Brief ist beim ersten Laden nach einem Neustart noch nicht eingetragen (`mp_ext_register` läuft erst
  im Takt), der ungelesene Brief geht dabei verloren. Gehört zum Brief des PoC, nicht zum Eingang. REFINE LATER.
- Fehler gefunden und behoben: `mp_ext_open` las `global.mp_partner[$ "ext"]` auch dann, wenn der Partner wegen falschem ext ignoriert und der Zustand
  `undefined` war (`ext:tick FAILED undefined does not allow indexing`, Takt für den Eingang abgebrochen, Eingang blieb auf a stehen). Behoben mit
  `is_struct(global.mp_partner)`; danach `err []`.
- Gezählter Fehlerzähler der Leiste: Errors=1 (call) auf a in einem Lauf, durch meinen Laborbefehl (`mp_wayb_to` bei offenem Tagesende-Bildschirm), nicht durch den Mod.

## Funde und Regeln

- `game.room_changed` kommt nach `TAXI.arrive()`: die Dorf-Tür kann beim Ankommen nicht schon da sein, deshalb der Rückweg-Ersatz. Wer die vanilla-Suche
  nutzen will, müsste die Tür vor `Game.room_start` anlegen (nur über einen Haken im Raumstart möglich); nicht nötig.
- Nach einem Tagesende im Haus löst E am Bett das Schlafen aus (Laborfalle beim Wegklicken von Dialogen); dann wartet a auf b am Tagesende.
- Nach einer Szene steht `obj_ari` kurz an einer alten Stelle; vor Messungen neu setzen.

## Nicht geprüft

- E8 mit einem echten Partner ohne Erweiterung oder mit anderem Paket (nur die Zahl simuliert; ein Partner ohne Feld `ext` fällt über denselben Vergleich).
- Windows; Rückkehr beim Speichern/Laden mitten im Gebiet bleibt im Haus (siehe E6).
- E mit gezieltem Blick auf den Bogen beim Interagieren (Hinein-Gehen getestet, E-Taste nur indirekt mitgelaufen); echter Fakt-Auslöser (hier per `mp_lab_ext fact`).
- Grundlinie ohne Erweiterung für E9.

## Nachlauf nach der Durchsicht (Commit fd4f08e)

Gleiches Labor 3 (a Host, b Joinerin), Fotos mit Vorsatz `entrance-fix-` unter docs/ext-poc/ im Hauptprojekt, alle angesehen. Die Tabelle oben gilt für den
Stand davor; die Fälle E1 bis E9 wurden mit dem neuen Bau wiederholt.

### Befunde

| Befund | Entscheidung | Wie belegt |
|---|---|---|
| H1 Partner ohne Feld `ext` oder alter Zustand der letzten Sitzung wurde sofort als Abweichung gewertet | behoben: `mp_ext_partner_ok` urteilt erst, wenn der Zähler des Partners sich bewegt hat (Muster von `mp_version_check`, `mp_seen_t[...].moved`) | b ohne ext (`mp_lab_ext_fake ""`): Log "ext mismatch" auf a, Eingang zu; vorher kein Urteil bei altem Zustand |
| H2 Weltkopie eines Hosts mit anderer Ortsliste wurde angewendet (Orte als Zahlen) | behoben: Kopf von `world_snapshot.json` trägt `ext`, `mp_ext_snapshot_ok` überspringt fremde Kopien | Log "apply: copy skipped, the host's extension is not ours"; Kontrollkopie mit gleichem ext wird angewendet |
| H3 Schlafzustand ohne ext | behoben (Code): `mp_write_sleep_state` schreibt `ext` | **im Labor nicht nachgestellt**, der Pfad ist derselbe Code wie H1 (`mp_read_state`); offen bis zu einem echten Lauf mit fremdem ext beim Schlafen |
| M1 Host allein, Eingang | behoben: ohne verbundenen Partner bleibt der Eingang offen; ein verbundener Partner mit fremdem ext hält ihn zu | b auf Rolle off: a `open` true, hinein, zurück vor den Bogen, `gate` 1 (entrance-fix-m1-host-alone-back-a.png) |
| M2 Tür-Box breiter als die Bogenöffnung | behoben: `MP_EXT_TR_W` 2 (32 px = Öffnung laut furniture.toml) | Eingang-Box x 1412 bis 1443, Unterkante 1775 (`at` in `mp_lab_ext status`) |
| L1 `noted` leer = Partner ohne ext | behoben: `MP_EXT_NONE "-"` | Code, deckt E8 mit leerem ext ab |
| M3, M4, L2, L4, `UdpVersion` | abgelehnt für diese Runde (REFINE LATER) | siehe unten |

### Wiederholte Fälle (neuer Bau)

| Fall | Ergebnis | Messung |
|---|---|---|
| E1 vor Freischalten | GEHT | `gate` 0, `open` false auf a und b, Fotos entrance-fix-e1-* |
| E2/E3/E4 sichtbar, hinein, b folgt | GEHT | `gate` 1 auf beiden, beide `zz_mt_area` bei (23, 152 bis 232), Namensschilder sichtbar |
| E5 zurück | GEHT | beide `town` (1426, 1783), Mitte der Tür-Box, 8 px unter der Unterkante; entrance-fix-e5-back-in-front-*; E-Taste am Bogen geht hinein (entrance-fix-e5-e-hint-a.png) |
| E6 Speichern im Gebiet, Neustart, Laden | GEHT, gleiche Abweichung | `mp_lab_save_here` (Ort 88), Neustart beider Spiele mit `lab-up.sh`: Continue startet im Haus (Regel `deulo_mp_title_home_start`), Dorf: `gate` 1 auf beiden, hinein (zz_mt_area 23, 210) und hinaus (town 1426, 1783), Errors=0: entrance-fix-e6-after-load-gate-a.png, -in-a/b, -out-a/b |
| E7 neuer Tag | GEHT | Ohnmacht um 2:00 auf beiden, Tagesende-Bildschirm, E, "I overslept", neuer Tag Fr 26.: `gate` 1 und `open` true auf beiden, hinein und hinaus ohne Fehler: entrance-fix-e7-near-*, -in-*, -out-* |
| E8 b mit fremdem ext | GEHT, **simuliert**, Erwartung geändert | Meldung auf beiden Seiten, b geht auf Rolle off, a `err []`. Alt: "Eingang auf a weg". Neu: solange der Partner mit fremdem ext verbunden bleibt, ist der Eingang zu; verlässt er die Sitzung, ist a allein und der Eingang offen (M1) |
| E9 Fehlerzeilen | GEHT | "failed to make": 0 in `log.txt` und `gs.out` von a und b; Errors=0 in der Leiste nach allen Läufen (einzige Ausnahme: ein Laborbefehl `mp_wayb_to` ohne Argument von mir, Errors=1 (call) auf a, nicht der Mod); `ext:tick FAILED`: 0 |

### Funde und Regeln

- **Regel:** Nie bei offenem Gespräch "fainted" (Aufwachen nach der Ohnmacht) einen Spieler ins Dorf versetzen: das Spiel stürzt in `ConversationDriver.gml:94`
  (`bad object undefined`). Spielfehler, nicht der Mod; Ablauf in `2026-12-08-crash-b-town-scene-during-fainted.txt`. Dialoge mit E wegklicken, dann erst `mp_wayb_to`.
- Der Rückweg im Gebiet: die Tür liegt am linken Rand, erreichbar mit `mp_wayb_tp 40 232` und A halten (1 s); bei y 280 löst sie im Labor nicht aus.
- Beim Laden nach Neustart steht im Protokoll `Checksums test failed! Save has been tampered` (WARN, LoadGame.gml:3) auf a und b. Wahrscheinlich vom
  Laborbefehl `mp_lab_save_here` (er schreibt `save_position` in die Datei); nicht weiter verfolgt, Spielstand lädt normal. Bitte beobachten.
- Der Brief `mt_ext_poc_letter` fehlt beim ersten Laden weiter (`Inbox.gml:139`), wie oben beschrieben.

### REFINE LATER

- M3, M4, L2, L4 aus der Durchsicht (nicht blockierend, Schönheit und Härtung).
- `UdpVersion` anheben, sobald der Zustand dauerhaft ein neues Feld trägt (jetzt schützt `ext` allein).
- Echter Fakt-Auslöser statt `mp_lab_ext fact`, Brief beim ersten Laden, H3 mit echtem fremden Partner beim Schlafen nachstellen.
