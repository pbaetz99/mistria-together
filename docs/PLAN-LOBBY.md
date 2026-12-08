# Plan: Lobby (S51) – Warteraum, Bereit-Status, Regeln des Hosts

Stand 08.12.2026, Zweig `v6/s51-lobby` ab `feat/rename-550` (2c8c7c3). Entwurf ohne Labor. Quelle: `plans/v6-koop-stardew.md`
Schritt S51 (mit der Erweiterung „volle Lobby“ vom 08.12.), Nachtrag 23:00 der Zieldatei (N3). Geschrieben für einen Leser,
der die Sitzung nicht kennt. Funktionsnamen sind per `grep -n "^function "` im Arbeitsbaum belegt; Zeilen nennt der Plan
nicht, sie wandern.

Nachtrag 08.12.2026 nach der Gegenprüfung: Sitzungskennung `sid` (Weltkopie und „Bereit“ gelten nur für die Lobby, in
der sie entstanden sind), `legacy` erst nach einem gelesenen Zustand, Entfernen hält auch bei unlesbarer Kennung,
Zahlen vom Partner sind begrenzt, Titel-Zustand mit eigenem Merkmal `ti`. Stand der Prüfungen in Abschnitt 10.

Skills: `ui-ux-pro-max:ui-ux-pro-max` (Struktur, Bedienung, Zugänglichkeit; kein neues Designsystem, es bleibt bei den
Popups und Sprites des Spiels), `design:ux-copy` (Texte in Abschnitt 6), `tdd-workflow` (Abschnitt 10).

## 0. Das Wichtigste vorweg

1. **Kein Relay-Umbau für die Lobby.** Die Lobby reist als kleiner Block `lb` im Spielerzustand (`out.json` →
   Relay → `remote.json`). Das Relay reicht den Zustand unverändert durch (`PlayerState`, `RelayStateUpdate` in
   `RelayMessages.cs`); das Netzteil tut dasselbe (`MP_MSG_STATE`, `codec.h` im Zweig `v6/s09a-abi`). Die
   Relay-Protokolldateien gehören laut Plan 4.2 anderen Schritten und bleiben unberührt. Ausnahme ist nur das harte
   Beitrittsrecht (Paket B7).
2. **Auf dem Titel läuft der Mod-Takt nicht** (`mt_frame` hängt am Spiel, Kopf von `MpTitle.gml`). Heute schreibt dort
   niemand einen Zustand; die Warteseite liest nur `mp_status.json`. Die Lobby braucht deshalb einen kleinen Schreiber
   und Leser im Titel-Takt (`mt_title_tick`).
3. **Ein Lobby-Zustand ist kein Partner.** Heute nimmt `mp_read_state` jeden fremden Zustand als `global.mp_partner`.
   Ein Zustand vom Titel hat keinen Ort, keine Uhr, keinen Kalender; als Partner gezählt würde er z. B. das Tagesende
   des Hosts blockieren (`mp_partner_lets_day_end`: ohne `cal` zählt nur `zz`). Paket B2 filtert ihn vorher aus (Fall LB8).
   Der Titel-Zustand trägt dafür das ausdrückliche Merkmal `ti: 1` (Abschnitt 3.2).
4. **Zwei Dinge, ein Block:** die Regeln des Hosts (ursprünglicher Schritt S51, Fälle LS1 bis LS6) und der Warteraum
   (Erweiterung, Fälle LB1 ff.). Die Regeln kommen zuerst (Paket B1), weil S05, S28, S30, S31 und S52 darauf warten.
5. **Rein prüfbarer Kern liegt schon vor:** `mod/gml/MpLobby.gml` (Regeltabelle, Prüfung fremder Werte, Automat) mit
   Offline-Tests `tests/gml/` (Abschnitt 10). Alles andere braucht das Labor.

## 1. Abläufe

Rollen: Host (Instanz `a`), Joinerin (`b`). Höchstens zwei Spieler (`RelayLimits.MaxPlayers`, Nicht-Ziel im Plan 1.3).

### 1.1 Normaler Start

1. Host: Titel → Co-op → „Open my farm“ (`mt_title_coop_tap`, `mt_title_picked`, `mt_title_route` wie heute, samt
   Code-Abfrage). Statt der Warteseite öffnet die **Lobby** (Bild 5.1) mit seiner Zeile und einem leeren Platz.
2. Joinerin: Titel → Co-op → „Join a farm“. Bis sie den Lobby-Block des Hosts sieht, bleibt die heutige Warteseite mit
   den heutigen Texten (`mt_title_wait_state`: sucht, falscher Code, nicht erreichbar). Dann öffnet ihre Lobby (Bild 5.2).
3. Sie sieht die Regeln des Hosts (nur lesen) und drückt „I'm ready“. Der Host sieht ihren Status binnen eines Takts.
4. Der Host ändert Regeln, lädt über Steam ein oder entfernt sie (Bild 5.3 bis 5.5). Ändert er eine Regel, während sie
   bereit ist, ist sie wieder „Not ready“ und bekommt einen Hinweis (niemand startet unter Regeln, die er nicht gesehen hat).
5. „Start game“ ist frei, sobald sie bereit ist **oder** niemand sonst in der Lobby ist (dann kann sie später
   dazukommen, Ablauf 1.2). Sonst ist der Knopf gesperrt und die Hinweiszeile sagt warum.
6. Start: Der Host bekommt die heutige Wahl Continue / New Game / Load Game (`mt_title_choose`); „Back“ führt zurück in
   die Lobby, nicht mehr auf Solo. Die Joinerin sieht „… is starting the game“ und startet von selbst, sobald die
   Weltkopie da ist (heutiger Weg in `mt_title_choose`, Zweig `join`). Neu ist nur die Bedingung
   (`mt_lobby_world_ok`): Sie startet erst in Phase `start` oder `run` **und** nur auf einer Weltkopie, deren Kopf die
   Sitzungskennung `sid` dieser Lobby trägt. Eine liegengebliebene Kopie aus einer früheren Sitzung hat eine andere
   oder keine Kennung und wird verworfen (Fall LB13); in Phase `start` gibt es noch keine passende, weil der Host erst
   nach dem Laden schreibt.

### 1.2 Wiederbeitritt in eine laufende Sitzung

Der Host ist in der Welt und schreibt `lb.ph = "run"`. Die Joinerin wählt „Join a farm“, sieht die Lobby kurz mit dem
Stand „The farm is already running“ und den Regeln, drückt nichts und startet, sobald eine Weltkopie mit der `sid`
dieser Sitzung da ist. Der Host
sieht währenddessen keinen Partner (Punkt 0.3), nur den heutigen Toast, wenn sie in der Welt ankommt.

### 1.3 Entfernen

Host: Options → „Remove …“ → Bestätigung. Sein Block trägt `kick = <ihre player_id>`. Ihr Spiel schließt die Lobby,
zeigt den Hinweis (Bild 5.5), setzt die Rolle auf Solo (`mt_set_role("off")`) und versucht es nicht von selbst erneut.
Der Host vergisst `kick`, sobald ihr Zustand einmal weg war; danach kann sie bewusst wieder beitreten.

Das ist **Höflichkeit, kein Schloss**: Ein verändertes Spiel könnte `kick` übergehen. Das Schloss bleibt der Einladungscode
(„New invite code“, `mt_new_code`; ein neuer Code beendet die Verbindung, weil das Relay bei geändertem Code neu startet,
`AutoRelay.cs`, Vergleich `running == wanted`). Die Bestätigung bietet deshalb beides an. Hart ohne Codewechsel wird es
erst mit dem Netzteil (Abschnitt 3.3).

### 1.4 Verlassen, Abbruch, Verbindungsverlust

- Host drückt „Back“: `mt_title_cancel` wie heute (Rolle aus, Relay im Leerlauf). Ihr Zustand von ihm bleibt aus, ihr
  Automat fällt auf `seek`, die Warteseite sagt „… closed the lobby“ und sucht weiter.
- Joinerin drückt „Back“: Rolle aus. Sein Automat fällt auf `alone`.
- Verbindung weg (Status nicht `connected`, oder ihr Zustand älter als `MP_PARTNER_STALE_MS`): wie Verlassen, ohne Schuldtext.

### 1.5 Gemischte Versionen

- **Alter Host, neue Joinerin:** Er schreibt keinen Block. Sie bleibt auf der heutigen Warteseite und startet wie heute
  (Automat `legacy`). Sie schreibt keinen Titel-Zustand, solange sie keinen Block von ihm gesehen hat und kein `sid` im Kopf der Weltkopie steht (Gruß, 3.2). `legacy` gilt
  erst, wenn ein Zustand von ihm gelesen wurde und darin kein Block steht (Ereignisfeld `got`). Zwischen „verbunden“
  und seinem ersten Zustand weiß sie noch nichts und bleibt in `seek`; sonst würde sie in dieser Lücke auf einer
  liegengebliebenen Kopie starten.
- **Neuer Host, alte Joinerin:** Sie schreibt keinen Block. Für ihn ist niemand in der Lobby; „Start game“ ist frei
  (allein), sie kommt über den heutigen Weg nach. In der Sitzung fehlt ihr der Regelblock: Sie folgt weiter `nsy`.
- Ein alter Partner **in der Welt** sieht einen Titel-Zustand ohne Ort. Das kann nur für Minuten zwischen zwei Updates
  vorkommen (das Update kommt automatisch); Fall LB7 prüft, dass es ohne Fehlerzeile bleibt.

## 2. Zustände (Automat)

Rein, ohne Spielbezug, in `mod/gml/MpLobby.gml`: `mt_lobby_new(_role, _seed)`, `mt_lobby_step(_l, _ev)` (liefert immer
ein neues Struct), `mt_lobby_can_start(_l)`, `mt_lobby_world_ok(_l, _sid)`, `mt_lobby_block(_l, _rules)`.

Struct: `{ role, st, sid, seq, kick, here, ok, rdy, seen, why }`.

`_seed` ist die Wanduhr beim Öffnen der Lobby als ganze Zahl (Sekunden oder Millisekunden seit einem festen Datum;
**nicht** `current_time()`, das nach jedem Spielstart wieder klein beginnt). Der Aufrufer liest die Uhr, die Datei bleibt
rein. Ein Host, der ohne Titel-Lobby in die Welt kommt (Rolle aus der Konfiguration), bekommt dort einen frischen
Automaten mit neuem `_seed` und den Ereignissen `start`, `world`.

```mermaid
stateDiagram-v2
  state "Host" as H {
    [*] --> alone
    alone --> gather: Partner mit Block da
    gather --> alone: Partner weg / Entfernen
    alone --> start: Start
    gather --> start: Start, wenn ok
    start --> gather: Back aus der Wahl (allein: alone)
    start --> run: in der Welt
    run --> run: Partner kommt und geht
  }
  state "Joinerin" as J {
    [*] --> seek
    seek --> legacy: Partner ohne Block
    seek --> gather: Block, ph open
    seek --> start: Block, ph start
    seek --> run: Block, ph run
    gather --> start: ph start
    start --> run: ph run
    start --> gather: ph open
    gather --> seek: Host weg
    gather --> removed: kick = ich
    removed --> [*]
  }
```

| Feld | Seite | Bedeutung |
|---|---|---|
| `st` | Host | `alone`, `gather`, `start`, `run` |
| `st` | Joinerin | `seek`, `legacy`, `gather`, `start`, `run`, `removed` (endet nur über einen neuen Automaten) |
| `sid` | Host | Kennung dieser Lobby (aus `_seed`, mindestens 1), bleibt bis zum Schließen gleich, auch in der Welt |
| `sid` | Joinerin | Kennung der Lobby, in der sie ist (-1: keine) |
| `seq` | Host | Stand der Regeln, beginnt bei 1, steigt mit jeder Änderung |
| `here` | Host | eine Partnerin mit Block ist in der Lobby (nicht die entfernte) |
| `ok` | Host | sie ist bereit, in **dieser** Lobby (`sid`) **und** hat `seq` gesehen |
| `kick` | Host | `player_id`, die entfernt wurde; leer, sobald ihr Zustand einmal weg war |
| `rdy`, `seen` | Joinerin | bereit; welchen Regelstand sie gesehen hat |
| `why` | beide | Grund für die Hinweiszeile nach dem letzten Schritt: `not_ready`, `rules`, sonst leer |

Ereignisse (`_ev.t`): `peer` (`here`, `got` = ein Zustand des Partners wurde gelesen, `pid`, `me`, `lb` schon geprüft
oder `undefined`), `ready` (`on`), `start`, `back`,
`world`, `rules`, `kick` (`pid`). Unbekannte Ereignisse ändern nichts. `here = false` heißt „wirklich weg“ (kein Peer im
Status oder Zustand veraltet), nie ein einzelner verpasster Lesetakt: Es lässt eine Entfernte wieder herein.

Regeln, die der Automat festschreibt (jede hat einen Offline-Test):

- „Start“ wirkt nur bei `mt_lobby_can_start`; sonst bleibt `st` und `why = "not_ready"`.
- Eine Regeländerung (`rules`) hebt `ok` auf; bei ihr hebt ein neuer `seq` das Bereit auf (`why = "rules"`).
- `removed` ist endgültig; kein späteres Ereignis holt sie zurück in die Lobby.
- Ein entfernter Partner zählt beim Host als nicht da, bis sein Zustand weg war.
- Die Joinerin schreibt nur in `gather`, `start`, `run` einen Block (`mt_lobby_block` liefert sonst `undefined`).
- „Back“ aus der Wahl führt mit Partnerin nach `gather`, nicht nach `alone`: Der Start bleibt gesperrt, wenn sie nicht bereit ist.
- Ein Block ohne Phase ist für die Joinerin kein Host-Block (`legacy`); ein Host-Block auf dem Gastplatz ist kein „bereit“.
- `legacy` nur mit `got`: verbunden, aber noch kein Zustand gelesen, bleibt `seek`.
- Ein „Bereit“ aus einer früheren Lobby zählt nicht: Der Host verlangt seine `sid` in ihrem Block; sie setzt bei einer
  neuen `sid` ihr Bereit zurück (ohne den Hinweis „rules“, es ist eine neue Lobby).
- Ein entfernter Partner bleibt draußen, auch wenn seine Kennung im Ereignis nicht lesbar ist (im Zweifel hält das
  Entfernen).
- Die Joinerin startet nur über `mt_lobby_world_ok`: Phase `start` oder `run` und gleiche `sid` im Kopf der Weltkopie;
  in `legacy` jede Kopie wie heute.

## 3. Nachrichten

### 3.1 Der Block `lb` im Spielerzustand

| Feld | Sender | Typ | Prüfung beim Empfänger (`mt_lobby_read`) |
|---|---|---|---|
| `v` | beide | Zahl | fehlt oder < 1: Block gilt als nicht vorhanden |
| `rdy` | beide | bool | alles andere = false |
| `ph` | Host | `open` \| `start` \| `run` | unbekannt: Block gilt als nicht vorhanden (ein neuerer Host mit neuer Phase = heutiger Ablauf) |
| `sid` | Host | ganze Zahl ≥ 1 | fehlt oder unbrauchbar: Block gilt als nicht vorhanden |
| `sid` | Joinerin | ganze Zahl | sonst 0 (passt zu keiner Lobby) |
| `seq` | Host | Zahl ≥ 0 | sonst 0, abgerundet |
| `rules` | Host | Struct | `mt_rules_clean`: unbekannte Schlüssel fallen weg, falscher Typ oder Wert = Vorgabe |
| `kick` | Host | Text, höchstens 32 Zeichen | sonst leer |
| `seen` | Joinerin | Zahl ≥ 0 | sonst -1 |

Jede Zahl geht durch `mt_lobby_int`: negativ, nicht endlich (`1e999` wird beim Lesen unendlich) oder größer als 2^53
gilt als unbrauchbar. Grund: `seq` und `sid` schreibt die Joinerin als `seen` und `sid` zurück; eine unendliche Zahl
ergäbe in ihrem Zustand kein gültiges JSON mehr.

Der Empfänger traut dem Absender nicht: Nur diese Felder werden gelesen, jedes mit Typprüfung; kein Wert wird als
Schlüssel, Pfad oder Funktionsname benutzt. Ob ein Block als Host-Block gelesen wird (`_from_host`), bestimmt allein die
eigene Rolle (ich bin Joinerin, also ist der andere der Host), nie ein Feld aus dem fremden Zustand. `mt_lobby_step`
bekommt nur, was `mt_lobby_read` geliefert hat, nie den rohen Block. JSON-`null` ist in dieser Engine nicht `undefined` (Hinweis in
`mp_apply_player_events`); die Prüfung fragt deshalb den Typ, nie `== undefined`.

Größe: unter 200 Byte. Der Block fährt in jedem Zustand mit (wie `appearance`); `seq`, `ph` und `rdy` gehen in die
Signatur (`mp_sig_of` in `mp_write_state`), damit eine Änderung sofort schreibt und nicht erst mit dem Herzschlag
(`MP_BEAT_MS`). Das ist der „eine Zustandstakt“ aus LS2 und LB4.

### 3.2 Ereignisse und ihr Weg heute (Relay)

| Ereignis | Weg | Dateien (alle vorhanden) |
|---|---|---|
| Host öffnet, Joinerin sucht | Rolle im Steuerfile | `mp_control.json` (`mt_write_control`) |
| „Partner verbunden“, Fehlergründe | Status des Relays | `mp_status.json` (`mt_status_refresh`, `mt_status_format`) |
| Lobby-Block (bereit, Phase, Regeln, Entfernen) | Zustand | `out.json` → `remote.json`; auf dem Titel neu: `mt_lobby_write`, `mt_lobby_peer` |
| Regeln in der Sitzung | derselbe Block im Zustand, dazu `rules` und `sid` im Kopf der Weltkopie | `mp_write_state`, `mp_read_state`; Kopf `header` in `MpWorld.gml` |
| Start | `ph = start`, danach die Weltkopie wie heute | `mp_apply_world`, `mp_resync` (`mt_title_world_tick`) |
| Einladen über Steam | unverändert | `steam_friends.json`, `steam_invite_req.json`, `steam_invite_ack.json` (`MpInvite.gml`) |
| Entfernen | `kick` im Block; hart nur über neuen Code | `mt_new_code`, `mt_write_control` |

**Fund aus B2 (Labor 4, 08.12.2026): Der Host schickt Zustände nur an eine Sitzung, die selbst schon einen gesendet hat** (`RelayHost.PushToAll`: `session.PlayerId is { }`; `PlayerId` setzt erst der erste Zustand der Joinerin). Eine Joinerin auf dem Titel schreibt aber nach 1.5 erst, wenn sie einen Block des Hosts gesehen hat, und sieht nie einen, solange sie nicht schreibt. Lösung für den Fall „Host in der Welt“ ohne Relay-Umbau, gemessen in Labor 4: **der Gruß.** Der Kopf der Weltkopie (`header.sid`, seit B1) kommt beim Verbinden ohne Zustand an und beweist einen neuen Host. Mit ihm schreibt die Joinerin in `seek` oder `legacy` einen Gruß: einen Block „Gast, nicht bereit“ (`rdy` falsch, `seen` -1, `sid` aus dem Kopf). Der neue Host zählt sie als `here`, aber nie als `ok`, und schickt ab da seinen Zustand; sie liest seinen Block und der Automat geht von `seek` nach `run`/`gather`. Ein alter Host hat keine `sid` im Kopf: sie bleibt in `seek` und schreibt nichts (LB7). Der Kopf wird einmal je Weltkopie gelesen (Marke `mp_apply_world`; Kopie 1,1 MB, 20 ms). `remote.json` vom letzten Mal löscht `mt_lobby_title_open`, sonst hielte die Joinerin den alten Zustand von vorgestern für den Host (und würde `legacy`).

**Nachtrag Review-Nachlauf B2 (08.12.2026, Labor 5): Titel gegen Titel.** Der Ablauf 1.1 hat beide auf dem Titel: Der Host schreibt dort keine Weltkopie, also hat die Joinerin keinen Gruß-Anlass und bliebe ewig in `seek` (Messung mit dem Relay von vorher: Host `alone`, Joinerin `seek`, nach 12 s unverändert). Darum die einzige Relay-Änderung dieser Lobby (kleiner als der Rest des Plans annahm): `RelayHost.PushToAll` schickt den Zustand auch an eine Sitzung, die noch keinen gesendet hat (`PlayerId` fehlt, es ist nichts auszulassen). Sicher, weil Sitzungen erst nach dem Code des Hosts entstehen. Test: `HostSendsItsStateToAJoinerWhoHasSentNone` (rot, grün). Im Spiel grün: Host `gather` mit Gast, Joinerin `gather`, beide binnen 14 s. Der Gruß bleibt für ein Relay des Hosts von vorher. Folge für alte Hosts: Die Joinerin liest dessen Zustand ohne Block jetzt gleich und wird `legacy`, statt in `seek` zu bleiben (LB7 alter Host). **Netzteil:** Das Netzteil muss dasselbe tun (Zustände auch an eine Verbindung ohne eigenen Zustand), sonst fehlt die Lobby dort; Anforderung an S17 (Sitzungskern).

**Der Host schreibt nicht an eine alte Joinerin in der Welt (Nachlauf B2).** Ein Host in der Titel-Lobby, dessen Gegenstelle ein Spielzustand ohne lesbaren Block ist (`mt_lobby_peer_is_old`), schreibt keinen Titel-Zustand, bis `MT_LOBBY_QUIET_MS` (1,5 s) nach dem letzten Sehen eines solchen Partners und nach dem Öffnen vorbei sind. Gemessen (Labor 5, alter Leser mit `nofilter`, `noblock`, in der Welt): vorher `has_partner` wahr, Bett und Tagesende gesperrt, Fehlerzeilen steigen ohne Ende (687 nach 25 s); nachher nur die vier Zustände, die vor ihrem ersten Zustand geschrieben waren: die alte Joinerin sieht den Host bis zur Stale-Zeit (15 s) als Partner (302 Fehlerzeilen, dann Ruhe, Bett und Tagesende frei). **Grenze:** Das Relay behält den letzten Zustand, ein Rückruf geht nicht; bis ein Zustand der Gegenstelle gelesen ist, kann der Host sie nicht kennen, und warten kann er nicht (sonst warten beide aufeinander). Mehr als 15 s und ohne Fehlerende ist ausgeschlossen, mehr nicht.

Titel-Zustand (neu, kleinstmöglich): `{ player_id, mver, sv, t, ti, lb }`. Bewusst **ohne** `location_id`, `whost`,
`cal`, `clk`: Nichts davon gibt es auf dem Titel. Der Filter aus 0.3 erkennt ihn am ausdrücklichen Merkmal `ti: 1`
(Typprüfung: Zahl 1), nicht am Fehlen von `location_id`: Der Minimalzustand im Schlaf (`mp_write_sleep_state`) trägt
`location_id: -1` und gehört zu einem echten Partner; ein Merkmal durch Weglassen kippt, sobald ein anderer
Zustand das Feld ebenfalls weglässt. Der Name für die Lobby-Zeile steht im Block nicht; siehe offene Frage F3.

### 3.3 Später über das Netzteil

- Der Block reist unverändert: Das Netzteil reicht Zustände wie das Relay durch (`MP_MSG_STATE`, `MP_MSG_PLAYERS`). Für
  den Mod ändert sich nur der Kanal (`mp_channel_*`, S16b), nicht das Format.
- **Entfernen wird hart:** Der Sitzungskern (S17) beendet die Verbindung mit einem Grund. Vorschlag an die Spur Netz:
  ein vierter Ablehnungsgrund `MP_REJECT_REMOVED` neben den dreien in `codec.h`, Statusschlüssel `removed`, dazu im
  Kern eine Sperre der Gegenstelle bis zum Schließen der Lobby. Das ist eine ABI-Änderung und nach Plan 4.2 ein eigener
  kleiner Merge; der Mod zeigt bei `removed` denselben Hinweis wie bei `kick`.
- **Beitrittsrecht wird hart:** siehe Paket B7.
- Der Status (`mp_status.json`) und das Steuerfile entfallen mit dem Netzteil; `mt_status_refresh` liest dann aus dem
  Kanal. Die Lobby fragt den Status nur über `mt_status_refresh`, nie die Datei direkt.

## 4. Einstellungen des Hosts

### 4.1 Einteilung aller Schalter

**Regel** = kommt vom Host, gilt bei beiden. **Lokal** = Anzeige, Leistung oder Verbindung, bleibt je Maschine.
„Ohne Block“ ist der Wert bei einem alten Host (heutiges Verhalten). Die Spalte „ändern“ sagt, ob der Host die Regel
auch in der laufenden Sitzung umstellen darf; das legt der Schritt fest, dem die Regel gehört.

| Schlüssel im Block | Klasse | Werte | ohne Block | Vorgabe neuer Host | gehört | ändern |
|---|---|---|---|---|---|---|
| `npc` | Regel | bool | folgt `nsy` | an (Konfig `npc_sync3`) | S51 | jederzeit (wie heute) |
| `join` | Regel | `code` \| `partner` | `code` | `code` | S51 (B7) | jederzeit |
| `scene_tp` | Regel | bool | an | an | S05 | jederzeit |
| `scene_solo` | Regel | bool | aus (seit B1 liest `mp_scene_rule()` in `MpSceneTp.gml` `mt_rule("scene_solo")`; ohne Block „aus“) | an (Tor E15) | S05 | jederzeit |
| `romance_split` | Regel | bool | aus | nach Tor E2 | S28 | nur in der Lobby |
| `money` | Regel | `shared` \| `split` | `shared` | nach Tor E1 | S30 | nur in der Lobby |
| `bank` | Regel | bool | aus | nach S31 | S31 | nur in der Lobby |
| `chat` | Regel | bool | aus (alter Host kann keinen Chat) | an | S52 | jederzeit |
| `animals` | Regel | bool | aus | nach S33b | S33b | jederzeit |
| `tempo` | Regel | offen (F1) | wie heute | wie heute | offen | offen |
| `show_status` | lokal | bool | – | – | vorhanden | – |
| `map_markers`, `map_list` | lokal | bool | – | – | S34, S35 | – |
| `diag_reports` | lokal | bool | – | – | vorhanden | – |
| `hook_facts`, `channel` | lokal | – | – | – | S19, S16b | – |
| `sync_interval` | lokal | 1 bis 30 | – | – | vorhanden (Leistung ihres Laptops) | – |
| `steam2`, `host_ip`, `port`, `join_code` | lokal | – | – | – | vorhanden (Verbindung) | – |
| `sync_world` | lokal | bool | – | – | vorhanden (nur Labor) | – |

In `MpLobby.gml` sind heute nur `npc` und `join` eingetragen. Jeder spätere Schritt hängt **eine Zeile** in
`mt_rules_spec()` an und fragt den Wert mit `mt_rule("<schlüssel>")` ab (Paket B1); mehr ist für eine neue Regel nicht
nötig. Vorgaben neuer Regeln sind „ohne Block“, also das Verhalten vor dem Schritt.

`nsy` bleibt als Feld bestehen: Es sagt nicht den Schalter, sondern ob der Host gerade wirklich sendet (der Sync
schaltet sich nach Fehlern selbst ab, `mp_npc_host_sends`). Der Schalter selbst ist `rules.npc`; die Menüzeile der
Joinerin zeigt `rules.npc`, ihr Sync folgt wie heute `nsy`. Ist die Regel an, aber `nsy` falsch, zeigt ihre Zeile den
Haken und den Zusatz „(paused)“ (in der Lobby „Villagers synced (paused)“), damit die Anzeige nicht mehr verspricht,
als gerade läuft; der Zustand steht als Wort da, nicht nur als Farbe. Das weicht vom Wortlaut „`nsy` geht im Block
auf“ ab; die Gegenprüfung hält es für vertretbar, die Zustimmung des Nutzers steht aus (F7).

`join` steht schon in der Tabelle, hat mit dem Wert `partner` aber vor Paket B7 keine Wirkung. Bis dahin schreibt
weder ein Menü noch die Konfiguration diesen Wert; die Zeile bleibt unsichtbar.

`mt_rules_spec` kennt heute Schalter und Auswahlen. „Eine Zeile je Regel“ gilt für diese beiden Arten. Eine Regel
mit Zahlenwert (Tempo, F1) braucht zusätzlich `min` und `max` in der Tabelle und das Klammern in `mt_rules_clean`;
das kommt mit der ersten solchen Regel.

Risiko aus dem Plan: Eine Leistungsbremse in der falschen Klasse nimmt sie ihr aus der Hand. Deshalb bleibt
`sync_interval` lokal, auch wenn es „Tempo“ heißen könnte (F1).

### 4.2 Wo die Regeln liegen und gelten

- **Host:** flach in der Mod-Konfiguration wie heute (`mmapi_config_write` in `mt_config_ensure_loaded`), ein Schlüssel
  je Regel (`npc_sync3` bleibt, neu `join_right` usw.). Kein Wert im Spielstand: Die Regeln gehören zur Maschine des
  Hosts und gelten für jede seiner Sitzungen (F2).
- **Joinerin:** `global.mp_rules` = der geprüfte Block des Hosts, gesetzt in `mp_read_state` und beim Übernehmen der
  Weltkopie; ohne Block die Vorgaben. Bei Rolle aus: nichts (Rollenwechsel verwirft Regeln und Automat). Verliert sie den
  Host mitten in der Sitzung, behält sie die Regeln seines letzten lesbaren Blocks (sonst verschwände „Play alone“ genau
  dann, wenn „isn't connected“ gilt). Hat sie noch keinen Block gelesen (Continue als Joinerin ohne Host) oder sendet der
  Host keinen (älterer Build), gelten die Vorgaben: „Play alone“ aus. Gegenüber `dd7b378` (eigene Konfiguration der
  Joinerin) ist das neu; Entscheidung 08.12.2026 (Nachlauf Review S51 B1), Fall LS9. Eine Weltkopie setzt ihre Regeln nur,
  wenn ihre `sid` zur Lobby der Joinerin passt (oder sie noch keine kennt).
- **Solo:** Regeln haben keine Wirkung (I4); `mt_rule` liefert die eigene Konfiguration.
- **Anzeige im Co-op-Reiter** (`mt_open_category`): ein Abschnitt „Farm rules“ mit einer Zeile je Regel über
  `mt_checkbox_row(_menu, _key, _getter, _tap, _enabled)`; beim Host frei, bei ihr gesperrt (`_enabled = false`, die
  Zeile ist schon heute halb durchsichtig) mit dem Wert des Hosts und der Notiz „Only the host can change these.“.

### 4.3 Beitrittsrecht (`join`)

`code` = jeder mit dem Einladungscode (heute). `partner` = nur der gebundene Partner. Die vorhandene Bindung ist die
Steam-Tür des Hosts: `SteamHostListener` lässt mit gesetztem `pinnedPartner` nur diese eine Gegenstelle an den
Handschlag (`Allowed`), sonst jeden Steam-Freund; gemerkt wird der Partner heute nur bei der Joinerin
(`SteamPartnerPin`, Datei `steam_partner.txt`). Es entsteht keine neue Liste; die Kennung bleibt im Relay und kommt nie
ins GML (Regel aus dem Kopf von `MpInvite.gml`).

Was dafür fehlt, steht in Paket B7 (Relay-Änderung, daher abgestimmt mit den Besitzern der Protokolldateien, oder erst
im Netzteil, S12). Für die UDP-Tür gibt es keine Identität außer dem Code; `partner` heißt dort: UDP-Tür zu (F4).

## 5. Bildschirme

Bestehender Stil: das Popup des Spiels (`popup_creator`, `create_button`), die Listen-Popups (`create_options_popup`,
`MultipleChoicePopup`), die Haken-Sprites `spr_ui_generic_checkbox_on` / `_off`, Schrift und Farben über `COMMON_LUT`.
Keine neuen Sprites, Farben oder Schriften. `<Host>` und `<Gast>` stehen für die Namen (F3).

Leitlinien aus `ui-ux-pro-max`, auf dieses Spiel übertragen:

- Status nie nur über Farbe: Haken **und** Wort („Ready“ / „Not ready“).
- Gesperrter Knopf sieht gesperrt aus (halb durchsichtig wie `mt_checkbox_row`) und die Hinweiszeile nennt den Grund.
- Jede Aktion ist mit Tastatur und Gamepad erreichbar: Die Knöpfe hängen am Pilot des Popups, der Fokusrahmen ist der
  des Spiels (`add_hover_outline`). Kein Element ist nur mit der Maus bedienbar.
- „Back“ tut überall dasselbe: eine Ebene zurück, nie etwas Endgültiges ohne Rückfrage. Entfernen fragt nach.
- Jede Aktion antwortet sichtbar binnen eines Takts (Haken kippt, Hinweiszeile wechselt); Warten zeigt, worauf.
- Zwei feste Zeilen für zwei Spieler; die Höhe des Popups springt nicht, wenn jemand kommt oder geht.

### 5.1 Lobby des Hosts

```
+------------------- Co-op lobby -------------------+
|                                                   |
|  [x] <Host>  (host)                               |
|  [ ] <Gast>                           Not ready   |
|                                                   |
|  Farm rules                                       |
|  Villagers synced · Anyone with the code can join |
|                                                   |
|  Waiting for <Gast> to be ready.                  |
|                                                   |
|  [ Back ]        [ Options ]       [ Start game ] |
+---------------------------------------------------+
         Start game: gesperrt, bis <Gast> bereit ist
```

Ohne Gast: zweite Zeile „Waiting for your partner...“ (vorhandener Text `title_wait_host`), Hinweiszeile „Start now, or
wait. Your partner can join later.“, „Start game“ frei. Fehler des Relays (Code fehlt, Port belegt, Steam aus)
erscheinen in der Hinweiszeile mit dem vorhandenen Text aus `mt_status_format`.

### 5.2 Lobby der Joinerin

```
+------------------- Co-op lobby -------------------+
|                                                   |
|  [x] <Host>  (host)                               |
|  [ ] <Gast>  (you)                    Not ready   |
|                                                   |
|  Farm rules  ·  Only the host can change these.   |
|  Villagers synced · Anyone with the code can join |
|                                                   |
|  Ready when you are.                              |
|                                                   |
|  [ Back ]                           [ I'm ready ] |
+---------------------------------------------------+
```

Bereit: Haken gesetzt, „Ready“, der Knopf heißt „Not ready“, Hinweiszeile „Waiting for <Host> to start.“. Phase
`start`: Knöpfe bis auf „Back“ weg, „<Host> is starting the game...“. Phase `run` (Wiederbeitritt): „The farm is
already running. Joining <Host>...“.

### 5.3 Options (nur Host)

Listen-Popup des Spiels (`create_options_popup`, eine Spalte), in dieser Reihenfolge:

```
+------- Options -------+
|  Farm rules           |
|  Invite a Steam friend|   nur mit „Play over Steam“
|  Remove <Gast>        |   nur wenn jemand da ist
|  New invite code      |
|  Back                 |
+-----------------------+
```

### 5.4 Farm rules (Host)

Listen-Popup, eine Zeile je Regel mit ihrem Wert; Auswahl schaltet um (bool) oder weiter (mehrere Werte) und die Liste
öffnet wieder auf derselben Zeile. In der Sitzung dieselben Regeln im Co-op-Reiter (4.2).

```
+----------- Farm rules -----------+
|  Sync villagers             On   |
|  Who can join    Anyone with code|
|  Back                            |
+----------------------------------+
```

### 5.5 Entfernen

```
Host:                                      Joinerin:
+--------- Remove <Gast>? ----------+      +------- Removed from the lobby -------+
| They go back to their title       |      | <Host> removed you from the lobby.   |
| screen and can join again with    |      | Ask them before you join again.      |
| your invite code.                 |      |                                      |
|  [ Keep ]            [ Remove ]   |      |               [ OK ]                 |
+-----------------------------------+      +--------------------------------------+
```

Wer sie dauerhaft fernhalten will, nimmt danach „New invite code“ in den Options (ein Schritt mehr, dafür bleibt die
Bestätigung bei zwei Knöpfen, die das Popup von selbst setzt).

## 6. Texte (Englisch, wie das Spiel; `mod/fiddle/mt_locale/eng.toml`)

Ton wie die vorhandenen Zeilen (`title_*`, `role_*`): kurz, schlicht, freundlich, Satzanfang groß, kein Ausrufezeichen.
Knöpfe sagen, was sie tun. `{}` ist der Name des anderen. Vorhandene Texte werden wiederverwendet, nicht verdoppelt.

| Schlüssel | Text | Wo |
|---|---|---|
| `lobby_title` | Co-op lobby | Titel des Popups |
| `lobby_tag_host` | (host) | hinter dem Namen |
| `lobby_tag_you` | (you) | hinter dem eigenen Namen bei ihr |
| `lobby_ready` | Ready | Status |
| `lobby_not_ready` | Not ready | Status, Knopf zum Zurücknehmen |
| (vorhanden) `title_wait_host` | Waiting for your partner... | leerer Platz |
| `lobby_btn_ready` | I'm ready | Knopf der Joinerin |
| `lobby_btn_start` | Start game | Knopf des Hosts |
| `lobby_btn_options` | Options | Knopf des Hosts |
| (vorhanden) `title_back` | Back | überall |
| `lobby_hint_alone` | Start now, or wait. Your partner can join later. | Host, niemand da |
| `lobby_hint_wait_ready` | Waiting for {} to be ready. | Host, Start gesperrt |
| `lobby_hint_all_ready` | Everyone is ready. | Host, Start frei |
| `lobby_hint_you` | Ready when you are. | Joinerin, nicht bereit |
| `lobby_hint_wait_start` | Waiting for {} to start. | Joinerin, bereit |
| `lobby_hint_rules_changed` | {} changed the farm rules. Have a look, then ready up again. | Joinerin, Bereit aufgehoben |
| `lobby_starting` | {} is starting the game... | Joinerin, Phase `start` |
| `lobby_running` | The farm is already running. Joining {}... | Joinerin, Phase `run` |
| `lobby_closed` | {} closed the lobby. | Joinerin, Host weg; danach wieder die Suche |
| `lobby_rules` | Farm rules | Abschnitt, Options-Zeile, Titel der Liste |
| `lobby_rules_locked` | Only the host can change these. | Joinerin, Lobby und Co-op-Reiter |
| (vorhanden) `row_npc_sync` | Sync villagers | Regelzeile |
| `rule_npc_on` / `rule_npc_off` | Villagers synced / Villagers not synced | Kurzfassung in der Lobby |
| `rule_paused` | (paused) | Zusatz hinter „Sync villagers“ und „Villagers synced“, wenn die Regel an ist und der Host gerade nicht sendet |
| `rule_join` | Who can join | Regelzeile |
| `rule_join_code` | Anyone with the code | Wert |
| `rule_join_partner` | Only my partner | Wert |
| `rule_join_code_short` / `rule_join_partner_short` | Anyone with the code can join / Only your partner can join | Kurzfassung |
| (vorhanden) `row_invite_friend` | Invite a Steam friend | Options |
| `lobby_remove` | Remove {} | Options |
| `lobby_remove_title` | Remove {}? | Bestätigung |
| `lobby_remove_body` | They go back to their title screen and can join again with your invite code. | Bestätigung |
| `lobby_remove_no` / `lobby_remove_yes` | Keep / Remove | Knöpfe |
| `lobby_removed_title` | Removed from the lobby | Joinerin |
| `lobby_removed_body` | {} removed you from the lobby. Ask them before you join again. | Joinerin |
| `lobby_ok` | OK | Joinerin |

Begründung der Wahl (`design:ux-copy`): „I'm ready“ statt „Ready“ auf dem Knopf, weil „Ready“ daneben schon der Status
ist (ein Wort, zwei Bedeutungen wäre unklar). Der Hinweis unter dem gesperrten Start nennt die Person, auf die gewartet
wird. Der Entfernt-Text beschuldigt nicht und sagt den nächsten Schritt. „Farm rules“ statt „Lobby settings“, weil die
Regeln in der Sitzung weitergelten und im Co-op-Reiter gleich heißen sollen. Für Übersetzer: `{}` kann ein Name oder
der Ersatz „your partner“ sein (`partner_unknown`); am Satzanfang `mt_partner_name_start` nehmen.

## 7. Einbau: welche Dateien, welche Funktionen

Belegt mit `grep -n "^function \|^#macro" mod/gml/Mp{Title,Manager,Menu,Invite,World,Boot}.gml` im Arbeitsbaum.

### Neu

| Datei | Inhalt |
|---|---|
| `mod/gml/MpLobby.gml` (liegt vor) | rein: `mt_rules_spec`, `mt_rules_clean`, `mt_lobby_read`, `mt_lobby_new`, `mt_lobby_step`, `mt_lobby_can_start`, `mt_lobby_block` |
| `mod/gml/MpLobbyUi.gml` | Lobby-Popup, Options, Regelliste, Entfernen; Titel-Zustand schreiben und lesen (`mt_lobby_write`, `mt_lobby_peer`), `mt_lobby_tick(_f)` |
| `mod/gml/MpLabV6.gml` | Laborhelfer `mp_lab_lobby` (Automat, Block, gezeigter Text) und `mp_lab_lobby_do` (ready, start, kick, rule); Anmeldung in `mp_lab_register` |
| `tests/gml/` (liegt vor) | Offline-Tests des reinen Teils |

### `MpTitle.gml`

| Funktion | Änderung |
|---|---|
| `mt_title_coop_tap` | Feld `lobby` im Ablauf-Struct (`mt_lobby_new` nach der Rollenwahl) |
| `mt_title_route` | Host: statt der Warteseite die Lobby öffnen (Stufe `lobby`); Joinerin: Warteseite wie heute |
| `mt_title_tick` | neue Stufe `lobby` → `mt_lobby_tick(_f)`; Stufe `choosing`: „Back“ führt in die Lobby |
| `mt_title_wait_tick` | Joinerin: sobald der Block des Hosts da ist, Warteseite schließen und Lobby öffnen |
| `mt_title_wait_state` | Joinerin gilt nur über `mt_lobby_world_ok(lobby, header.sid)` als startbereit. Der Kopf der Kopie wird je Auslöser `mp_apply_world` einmal gelesen, nicht je Abfrage; passt die `sid` nicht, wird der Auslöser gelöscht und neu gefragt (`mp_resync`) |
| `mt_title_choose` | „Back“ des Hosts: zurück in die Lobby (`back`-Ereignis) statt `mt_title_cancel`; beim Öffnen `start`-Ereignis schon gesetzt |
| `mt_title_cancel` | unverändert (Rolle aus); räumt zusätzlich den Titel-Zustand weg |
| `mt_title_world_tick` | unverändert |

### `MpManager.gml`

| Funktion | Änderung |
|---|---|
| `mp_write_state` | Feld `lb` (`mt_lobby_block`), `seq` / `ph` / `rdy` in `mp_sig_of`; `nsy` bleibt |
| `mp_write_sleep_state` | `lb` auch im Minimalzustand `_min` |
| `mp_read_state` | Titel-Zustände (Merkmal `ti`) vor der Partnerwahl aussortieren und für `mp_lab_lobby` merken; beim Zustand des Hosts `global.mp_rules = mt_lobby_read(...).rules`; ohne Host Vorgaben |
| `mp_out_due`, `mp_out_commit` | unverändert, vom Titel-Schreiber mitbenutzt |

Reihenfolge laut Plan 4.2: `MpManager.gml` gehört S51 → S05 → S24a → S16b → S24b; S51 fasst dort nur diese drei Funktionen an.

### `MpMenu.gml`

| Funktion | Änderung |
|---|---|
| `mt_config_ensure_loaded` | Regel-Schlüssel der Konfiguration lesen und prüfen (über `mt_rules_clean`), `_rt.rules` |
| neu `mt_rule(_key)`, `mt_rule_set(_key, _value)` | ein Abfragepunkt für alle Schritte; Setzen nur als Host, hebt `seq` |
| `mt_npc_sync_enabled`, `mt_toggle_npc_sync` | Schalter kommt aus `mt_rule("npc")`; die Joinerin folgt weiter `nsy` |
| `mt_open_category` | Abschnitt „Farm rules“ mit `mt_checkbox_row` je Regel, bei ihr gesperrt; die Zeile `row_npc_sync` zieht dorthin |
| `mt_write_control` | erst in B7: Feld `join` |
| `mt_local_missing` | kein neuer Schlüssel nötig (Texte über `mt_str`) |

Reihenfolge laut Plan 4.2: `MpMenu.gml` gehört S51 → S49 → S52 → S31.

### Andere

| Datei, Funktion | Änderung |
|---|---|
| `MpWorld.gml`, Kopf `header` der Weltkopie und `mp_world_apply` | `rules` und `sid` mitgeben, beim Übernehmen prüfen und setzen (vor dem ersten Takt gilt schon die Regel des Hosts) |
| `MpWorld.gml`, `mp_world_snapshot_stale` | zweites Netz in der Welt: Eine Kopie, deren `sid` nicht die des Host-Blocks ist, gilt als veraltet (wie heute eine vom falschen Tag) und wird neu angefragt; ohne Host-Block (alter Host) wie heute |
| `MpInvite.gml`, `mp_invite_open` | nimmt den Pilot als Argument (heute `_rt.menu.new_pilot()`, das Einstellungsmenü gibt es in der Lobby nicht); `mp_invite_ack_tick` zusätzlich aus `mt_lobby_tick`, das Ergebnis in die Hinweiszeile statt als Toast |
| `MpNpc.gml` | keine (`mp_npc_host_sends` bleibt die Quelle von `nsy`) |
| `mod/fiddle/mt_locale/eng.toml` | Texte aus Abschnitt 6, nur anhängen |
| Relay | keine bis B6; B7 siehe dort |

## 8. Laborfälle (zuerst rot)

Labor 3 laut Plan 4.4. Jeder Fall wird vor dem Bau gefahren und muss rot sein; „rot weil“ nennt den erwarteten Grund.
Ergebnisse kommen beim Lauf nach `tests/lab/TESTS.md`. Hilfen: `mp_lab_lobby`, `mp_lab_lobby_do` (neu),
`tools/lab.sh coop|key|click`, `tools/mmapi.py`.

**Regeln (aus dem Plan)**

| Fall | Schritte | Erwartet | rot weil |
|---|---|---|---|
| LS1 | Konfig von `b`: Sync aus; `a`: an; Sitzung starten | bei beiden gilt an; ihr Co-op-Reiter zeigt die Zeile gesperrt mit „an“ | heute zeigt ihre Zeile ihren eigenen Wert, nur `nsy` reist |
| LS2 | in der Sitzung schaltet `a` eine Regel um | `mp_lab_lobby` auf `b` zeigt den neuen Wert und `seen = seq` binnen eines Zustandstakts (unter 1 s) | es gibt keinen Block |
| LS3 | `a` auf altem Stand ohne Block (Laborschalter wie `mp_lab_tibd`: Block nicht senden) | `b` verhält sich wie heute, keine Fehlerzeile | Schalter und Block fehlen |
| LS4 | `a` sendet einen Block mit unbekanntem Schlüssel, falschem Typ, `null`, 10 000 Zeichen als Wert und für `sid`, `seq`, `seen` die Texte `"@@nan$$"`, `"@@infinity$$"`, `"@i64@1$i64$"` (Laborhelfer) | `b` übernimmt nur Gültiges, Rest Vorgabe, keine Fehlerzeile, Tick unverändert; NaN und unendlich werden nie ein bereiter Zustand; `"@i64@1$i64$"` wird als 1 gelesen oder abgelehnt, ohne Absturz (Messung, ob die Engine die Texte zurückwandelt und was `mt_lobby_int` dann ergibt) | es gibt keine Prüfung |
| LS5 | `b` trennt und tritt wieder bei, `a` hat inzwischen eine Regel geändert | `b` hat nach dem Beitritt den neuen Wert, vor dem ersten Takt in der Welt | kein Block in der Weltkopie |
| LS6 | Rolle aus, Solo-Stand laden, einen Tag spielen | kein Lobby-Feld in `out.json`, kein Mod-Job mehr als heute (I4) | Rückfall, bleibt grün zu halten |

**Lobby (aus der Erweiterung)**

| Fall | Schritte | Erwartet | rot weil |
|---|---|---|---|
| LB1 | beide über den Titel in die Lobby, `b` bereit, `a` Start, Continue | beide in der Welt, Weltkopie genau einmal, Rauchtest K1 bis K5 | heute keine Lobby, kein Bereit |
| LB2 | `b` nicht bereit, `a` drückt Start | nichts startet; Knopf gesperrt, Hinweis nennt `b`; `why = not_ready` | heute startet der Host, sobald sie verbunden ist |
| LB3 | `a` entfernt `b` | `b` sieht den Hinweis, ist auf Solo, tritt nicht von selbst wieder bei; `a` ist `alone`; danach kann `b` bewusst wieder beitreten | kein Entfernen |
| LB4 | `b` bereit, `a` ändert eine Regel | `b` sieht den Wert binnen eines Takts, ist „Not ready“ mit Hinweis; Start bei `a` gesperrt, bis sie wieder bereit ist | kein Block auf dem Titel |
| LB5 | `a` startet allein und ist in der Welt, `b` tritt bei; danach geht `b`, `a` schläft einen Tag weiter, `b` tritt wieder bei | `b` sieht die Lobby mit „already running“ und den Regeln, startet von selbst; bei `a` der heutige Toast erst bei ihrer Ankunft; beim zweiten Beitritt steht sie auf dem neuen Tag (keine Kopie vom Vortag) | heute nur die Warteseite |

**Zusätzlich (Funde aus diesem Entwurf)**

| Fall | Schritte | Erwartet | rot weil |
|---|---|---|---|
| LB6 | `a` drückt in der Lobby „Back“, danach „Open my farm“ erneut; einmal langsam, einmal so schnell, dass `b` den Abgang nicht sieht | `b` sieht „closed the lobby“, sucht weiter, findet die neue Lobby; ihr Bereit ist weg, auch im schnellen Lauf (neue `sid`), Start bei `a` gesperrt | neu |
| LB7 | gemischte Versionen in beiden Richtungen (Laborschalter aus LS3 auf je einer Seite) | Ablauf wie in 1.5, keine Fehlerzeile | neu. **Ergebnis B2 (08.12.2026, Labor 4): grün.** Alter Host (`noblock true`, kein `sid` im Kopf): Joinerin bleibt `seek`, schreibt nichts (`out.json` entsteht nicht), Host sieht niemanden. Alte Joinerin (kein Block, kein Titel-Kanal): Host sieht niemanden. Ein alter Partner in der Welt kann keinen Titel-Zustand sehen, weil nur ein neuer Host (`sid` im Kopf) einen bekommt; ohne Filter (`nofilter`) zeigte das Labor, was sonst geschähe: Tagesende und Bett gesperrt, Fehlerzeilen `progress ghost failed` |
| LB8 | `a` in der Welt, `b` sitzt fünf Minuten in der Lobby; `a` schläft | `a` beendet den Tag ohne Warten; `global.mp_partner` bei `a` bleibt leer; kein Geist, kein Bett-Warten, kein Szenen-Warten | ohne Filter zählt ihr Titel-Zustand als Partner. **Ergebnis B2 (08.12.2026, Labor 4): rot mit `nofilter`, grün mit Filter**, Zahlen in `tests/lab/TESTS.md` |
| LB9 | `a` wählt Start, in der Wahl „Back“ | wieder in der Lobby, Rolle bleibt, `b` wieder `gather` | heute führt „Back“ auf Solo |
| LB10 | ganzer Ablauf LB1 nur mit Tastatur, danach nur mit Gamepad | jeder Knopf erreichbar, Fokus sichtbar, Esc / B = „Back“ | neu |
| LB11 | `a` lädt aus den Options über Steam ein (Steam-Attrappe des Labors) | Ergebnis in der Hinweiszeile, Lobby bleibt offen | `mp_invite_open` braucht heute das Einstellungsmenü |
| LB12 | `join = partner`, ein Dritter mit richtigem Code (zweite Joiner-Instanz) | wird abgewiesen, der Partner kommt hinein | Paket B7 |
| LB13 | liegengebliebene Weltkopie bei `b` (Kopie und Auslöser aus einer früheren Sitzung per Laborhelfer hingelegt), viermal: (a) `a` in Phase `open`; (b) `a` in Phase `start`, noch in der Wahl; (c) `a` in Phase `run`, Kopie mit fremder `sid`; (d) `b` verbunden, aber noch kein Zustand von `a` gelesen (Laborschalter: `a` schreibt verzögert) | `b` startet in keinem der vier Fälle auf der alten Kopie; in (b) und (c) startet sie, sobald die Kopie mit der `sid` der Lobby da ist, und steht auf dem Tag des Hosts; kein doppelter und kein fehlender Gegenstand gegenüber `a` (Rauchtest K1 bis K5) | heute startet die Kopie sie; ohne `sid` auch in `start` und `run` |

Rückfall nach jedem Paket: Schalterfälle des Dorfbewohner-Syncs, SD-ST5 („Join a farm“), CC (Continue-Auswahl), K1 bis K5.

## 9. Reihenfolge der Bau-Pakete

| Paket | Inhalt | Fälle | Dateien |
|---|---|---|---|
| B0 (dieser Zweig) | Entwurf, reiner Kern mit Offline-Tests | Offline-Tests | `docs/PLAN-LOBBY.md`, `MpLobby.gml`, `tests/gml/` |
| B1 (gebaut 08.12.2026, Labor 3 grün, nicht gemergt) | Regelblock in der Sitzung: `mt_rule`, Block in Zustand und Weltkopie (Kopf mit `rules` und `sid`), Übernahme, Co-op-Reiter, „Paused“ als Notiz statt Zusatz | LS1 bis LS6, dazu LS7 (Play alone), LS8 (Dorfbewohner) | `MpMenu.gml`, `MpManager.gml`, `MpWorld.gml`, `MpLobbyRun.gml` (neu; Laborhelfer in `MpLab.gml`), `eng.toml` |
| B2 (gebaut 08.12.2026, Labor 4 grün, nicht gemergt) | Kanal auf dem Titel: Titel-Zustand schreiben und lesen, Filter in `mp_read_state`; noch ohne Bild. Dazu der Gruß (3.2) und ein Takt-Aufruf in `mt_title_tick` | LB7, LB8 | `MpLobbyUi.gml`, `MpLobby.gml` (reiner Teil), `MpManager.gml`, `MpTitle.gml` (eine Zeile), Laborhelfer in `MpLab.gml` |
| B3 | Lobby-Bild, Bereit, Start, Rückweg aus der Wahl | LB1, LB2, LB6, LB9, LB10, LB13 | `MpLobbyUi.gml`, `MpTitle.gml`, `eng.toml` |
| B4 | Regeln in der Lobby ändern und sehen | LB4 | `MpLobbyUi.gml` |
| B5 | Entfernen, Einladen | LB3, LB11 | `MpLobbyUi.gml`, `MpInvite.gml` |
| B6 | Wiederbeitritt | LB5 | `MpLobbyUi.gml`, `MpTitle.gml` |
| B7 | Beitrittsrecht hart | LB12 | Relay oder Netzteil, siehe unten |
| B8 | Abschluss: Texte gegenlesen (`design:ux-copy`), Bedienprüfung (`design:accessibility-review`), `MODLOG.md`, `ANLEITUNG.md`, `TESTS.md`, zwei Reviews, einer davon Sicherheit (Werte vom Partner) | alle als Rückfall | – |

Aufrufer von `MpLobby.gml` (B1, B2): Der Host wendet beim Aufruf von `mt_lobby_block` dieselbe `mt_rules_clean(_rules)` an wie der Block und übergibt Werte vom richtigen Typ (bool, keine Zahl), sonst laufen Host und Gast mit verschiedenen Regeln. B5 übergibt für `kick` nur `mp_client_id` (16 Zeichen); eine Kennung über `MT_LOBBY_KICK_CHARS` wird still ignoriert.

B1 zuerst und einzeln mergebar: Danach sind S05, S28, S30, S31 und S52 nicht mehr blockiert, auch wenn das Bild noch
fehlt. B2 vor B3, weil der Filter (0.3) die Voraussetzung dafür ist, dass überhaupt jemand vom Titel aus schreibt.

**B7 im Einzelnen.** Nötig sind: (1) das Relay des Hosts merkt sich die Gegenstelle, die zuletzt den Code bewiesen hat
(heute nur bei der Joinerin); (2) das Steuerfile trägt die Regel (`RelayControl` in `RelayMessages.cs`); (3)
`SteamSetup` gibt die gemerkte Gegenstelle als `pinnedPartner` an `SteamHostListener`. Punkt 2 liegt in einer Datei, die
laut Plan 4.2 der Kette S55 → S03 → S44 gehört. Vorschlag: B7 nicht im Relay bauen, sondern als Anforderung an S12
(Steam-Schicht des Netzteils, „Partnerwahl“) geben; bis dahin steht `join` in der Tabelle, die Zeile ist im Menü noch
nicht sichtbar. Entscheidung offen (F4).

## 10. Reiner Kern und Offline-Tests (B0)

Das Repo hatte keinen Weg, GML ohne Spiel auszuführen. `tests/gml/gml.js` lädt eine **reine** GML-Datei in Node: Es
ersetzt `#macro`, den Zugriff `[$ …]`, `typeof(…)` und macht aus `==` ein strenges `===`; dazu eine Handvoll Builtins
(`is_struct`, `is_string`, `array_length`, `array_contains`, `struct_get_names`, `string_length`, `floor`, `max`,
`mt_is_number`). JSON-`null` hat dort wie in der Engine einen eigenen Typ und ist nicht `undefined`. Das prüft die Logik desselben Quelltexts, nicht die Engine: `tools/gmlcheck.sh` (Syntax, bekannte
Funktionen) bleibt Pflicht, und das erste Labor mit dem Zweig prüft, dass die Datei im Spiel lädt.

Regeln für Dateien, die so geprüft werden: keine Spielaufrufe, keine Globals, nur die genannten Builtins, kein
Vergleich über Typen hinweg (das strenge `===` ist enger als das `==` der Engine; Eigenheiten der Engine selbst deckt
der Lauf nicht ab).

Aufruf: `tools/gmlcheck.sh <Arbeitsbaum>` (Prüfung I1; fährt seit dem Nachtrag am Ende auch `node --test tests/gml/`
und bricht ab, wenn die Tests rot sind oder Node fehlt). Einzeln: `node --test tests/gml/`.

Stand 08.12.2026: zuerst rot gegen leere Funktionen (38 Tests, 34 rot wegen fehlendem Verhalten; Commit „test: …“), danach
grün: 41 Tests bestanden. `node --test --experimental-test-coverage tests/gml/` meldet für `MpLobby.gml` 100 % Zeilen,
Zweige und Funktionen. `tools/gmlcheck.sh`: „GML OK: 29 Dateien“, „GML-Aufrufe OK“. Nicht gelaufen: Labor, Relay-Tests
(nichts am Relay geändert).

Nachtrag 08.12.2026 (Gegenprüfung): Tests zuerst erweitert und rot gezeigt (50 Tests, 14 rot; Commit „test: …“), danach
grün: 50 von 50, Abdeckung `MpLobby.gml` weiter 100 % Zeilen, Zweige und Funktionen; `tools/gmlcheck.sh` grün mit den
Offline-Tests. Sicherheitsdurchsicht der Werte vom Partner (`mt_rules_clean`, `mt_lobby_read`, `mt_lobby_int`) im
selben Lauf auf dem Modell Fable: ein Fund (nicht endliche und übergroße Zahlen wurden zurückgeschrieben), behoben
und getestet; sonst kein Weg gefunden, über den ein fremder Wert als Schlüssel, Pfad oder Rolle wirkt. Das ersetzt
nicht den getrennten Lauf von `security-reviewer` und `code-reviewer` vor dem Merge nach `release/1.0` (Paket B8
und Plan-Schritt S51): Wer behebt, prüft nicht unabhängig. Weiter nicht gelaufen: Labor, Laden der Datei im Spiel
(Rauchtest I9 vor dem Merge), Relay-Tests.

## 11. Offene Fragen an den Nutzer

| # | Frage | Vorschlag |
|---|---|---|
| F1 | Was heißt „Tempo“ in der Zieldatei? | Die Tageslänge des Spiels (`MINUTES_PER_DAY`, Einstellung des Spiels mit drei Stufen; der Mod gleicht sie heute nicht ab, ihre Uhr folgt nur `clk`). Als Regel vom Host; Bau als eigener kleiner Schritt nach B1. `sync_interval` bleibt lokal |
| F2 | Regeln je Maschine des Hosts oder je Spielstand? | je Maschine (Konfiguration), wie heute `npc_sync3`. Geld und Romantik hängen am Stand; S30 und S28 entscheiden für ihre Regel selbst und können sie zusätzlich im Host-Stand festhalten |
| F3 | Welcher Name steht in der Lobby? Auf dem Titel gibt es noch keine Figur | der Figurenname des Stands, den der Ablauf laden würde (Host: neuester Co-op-Host-Stand, Joinerin: neuester Co-op-Gast-Stand; `data.name` der Ladeliste), sonst „Host“ / „Guest“. Er reist dann als Feld `name` im Titel-Zustand, gekürzt wie `mp_invite_name` |
| F4 | Beitrittsrecht: im Relay bauen oder erst im Netzteil? Und UDP bei `partner`? | erst im Netzteil (S12); bei `partner` bleibt die UDP-Tür zu |
| F5 | Darf der Host allein starten, die Partnerin kommt nach? | ja (wie Stardew); ohne das gäbe es LB5 nur nach einem Verbindungsabbruch |
| F6 | Soll eine Regeländerung ihr „Bereit“ aufheben? | ja, mit Hinweis |
| F7 | Darf `nsy` neben `rules.npc` bestehen bleiben (Abweichung vom Planwortlaut „geht im Block auf“)? | ja: `rules.npc` ist der Schalter, `nsy` der Ist-Zustand; ihre Zeile zeigt bei Abweichung „(paused)“ |

## 12. Risiken

- **Titel-Zustand als Partner (0.3):** ohne den Filter aus B2 blockiert eine wartende Joinerin Tagesende, Bett und
  Szenen des Hosts. B2 darf nicht nach B3 kommen; LB8 ist der Wächter.
- **Entfernen ist bis zum Netzteil nur Höflichkeit** (1.3). Der Text verspricht nicht mehr, als gilt.
- **Die `sid` trennt Sitzungen, nicht Zeitpunkte in einer Sitzung:** Eine Kopie derselben Sitzung von früher (sie war
  schon einmal drin) trägt die richtige `sid`. Dagegen stehen wie heute das Löschen des Auslösers ohne Verbindung
  (`mt_title_world_tick`), die frische Anfrage beim Verbinden und die Tagesprüfung `mp_world_snapshot_stale`. LB5 mit
  einem Tageswechsel zwischen Abgang und Wiederbeitritt prüft das mit.
- **Die `sid` ist eine Uhrzeit:** Zwei Lobbys desselben Hosts in derselben Uhr-Einheit hätten dieselbe Kennung. Über
  das Menü ist das nicht zu schaffen (Rolle aus, Relay neu, Rolle an); eine verstellte Uhr kann es. Folge wäre der
  Stand vor diesem Nachtrag, kein neuer Fehler.
- **`MpLobby.gml` wird mit dem Mod ausgeliefert**, sobald der Zweig gemergt ist, auch wenn noch niemand es aufruft. Die
  Syntax ist geprüft, im Spiel geladen hat die Datei noch niemand.
- **Drei Knöpfe im Popup:** `create_button` setzt nur zwei von selbst; der dritte braucht eine Position von Hand und
  ein freies Eingabe-Zeichen. Geht das nicht sauber, wandert „Options“ als erste Zeile in ein Listen-Popup und die Lobby
  hat zwei Knöpfe.
- **Debug-Agent auf dem Titel:** `mp_lab_lobby` setzt voraus, dass der MMAPI-Agent dort antwortet; nicht geprüft. Sonst
  schreibt der Titel-Takt den Automaten in eine Labordatei.
- **Alter Partner in der Welt sieht einen Titel-Zustand** (1.5): nur zwischen zwei Updates möglich, LB7 prüft es.
  Stand nach Review B2 (08.12.2026): `sid` im Kopf heißt nur dann „der Host filtert `ti`“, wenn kein Zwischenstand von `release/1.0` zwischen `f196eb9` (B1, schreibt `sid`) und dem Merge von B2 ausgeliefert wird: keine Zwischenausgabe in diesem Fenster schneiden. Die Richtung „neuer Host in der Titel-Lobby, alte Joinerin noch in der Welt“ deckt LB7c (Nachlauf B2, bis 15 s Sicht); B3 fährt sie mit dem echten Titel-Ablauf noch einmal.
- **B3-Auflagen aus dem Review B2:** (1) Beim Öffnen als Joinerin Marke `mp_apply_world` und Weltkopie nicht blind löschen, sondern neu anfragen (`mp_resync`, wie `mt_title_world_tick` ohne Verbindung), sonst grüßt sie mit der `sid` einer alten Kopie. (2) `global.mp_title_peer` ist die rohe Struktur des Partners; B6 liest sie nur über `mt_lobby_read`. (3) `mt_lobby_title_close` ruft der Titel-Ablauf auf, sonst bleibt der Titel-Zustand bis zur Stale-Zeit (15 s) sichtbar. (4) Der Titel-Ablauf (nicht `lab_title.json`) öffnet die Lobby; die Steuerdatei bleibt hinter dem Laborschalter.
