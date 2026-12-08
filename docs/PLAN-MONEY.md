# Geld in Mistria Together 1.0: zwei Beutel und eine gemeinsame Bank

Entwurf zu Schritt S29 des v6-Plans (`plans/v6-koop-stardew.md`), Vorlage für Tor E1. Stand 08.12.2026. Nur Doku;
gebaut wird in S30 (Beutel) und S31 (Bank). `<Referenz>` ist die entpackte Spiel-Referenz von Build 25915137
(`assets/gml/...`). Zeilennummern gelten für diesen Build. Abgestimmt mit S48 (`docs/PLAN-HOSTSAVE.md`, Zweig
`v6/s48-hoststand-konzept` @ `9b89bf2`); was S48 dafür übernehmen muss, steht in Abschnitt 4.7.

Richtung (Tor E1, Variante b, am 08.12. autonom übernommen, Nutzer bestätigt noch): Einkaufen aus dem eigenen Beutel,
Versanderlös und Questgold in die Bank, die heutige Kasse in die Bank, beide haben vollen Zugriff auf die Bank.

## 1. Heute (5.5.0)

Ein gemeinsamer Beutel, der Host führt ihn (`mod/gml/MpProgress.gml`, Abschnitt „purse + renown“):

- Die Joinerin misst je Takt `ARI.gold` gegen den letzten Wert und schickt die Differenz als nummerierte Buchung
  (`p_nd`, Liste `pend` mit `q`/`d`, Kennung `sid`). Der Host bucht jede Nummer einmal (`hlast` je `sid`) und sendet
  den Stand (`p_nb`, mit Quittungen `ak`); sie zeigt Stand plus unquittierte Buchungen.
- Schulden-Logik: Kaufen beide gleichzeitig gegen einen Beutel, klemmt das Spiel bei 0 (`Ari.gml:350`); der Fehlbetrag
  wird als `debt` aus dem nächsten Gold bezahlt. `debt` liegt nur im Speicher, nicht in der Beidatei.
- Szenen-Hold (`MpIntro.gml:628`): In einer gemeinsamen Szene zahlt die Kopie des Hosts; ihr Szenengold wird nicht
  gesendet, der nächste Stand des Hosts ersetzt es.
- Ansehen (`r`) läuft über dieselbe Mechanik und bleibt so (Plan S30: Ansehen gemeinsam).

Die Quelle einer Buchung kennt der heutige Abgleich nicht: er sieht nur, dass sich die Zahl geändert hat. Getrennte
Beutel brauchen die Quelle (Versand geht in die Bank, ein Kauf aus dem Beutel). Deshalb der Abfangpunkt.

## 2. Buchungsliste

Belegt per `grep -rnE "modify_gold|set_gold|get_gold" <Referenz>/gml/scripts <Referenz>/gml/objects` (53 Treffer),
dazu direkte Zugriffe auf das Feld `gold` (`grep -rnE "ARI\.gold\b|self\.gold\b"`). Keine Goldbuchung in
`<Referenz>/mist_scripts` (dort nur Gegenstandsnamen) und keine native: alle Buchungen im Spiel laufen über
`ARI.modify_gold` oder `ARI.set_gold`. Das Abbruchkriterium von S29 (nicht abfangbare Stelle) tritt nicht ein.

Spalte **Quelle** ist das Kennwort, das der Abfangpunkt vergibt (Abschnitt 3). **Künftig** gilt für Variante (b).
„Handelnde“ ist, wessen Spiel die Zeile ausführt. **Figurgebunden** (Gegenwert liegt in ihrer Figur): `store`,
`craft`, `coin`, `identify`, `purse`, `well`, `bath`, `pumpkin`. **Weltgebunden** (Gegenwert liegt in der Welt des
Hosts): `adopt`, `animal_sale`, `house`, `quest_pay`, `quest_reward`, `ship`, `t2`. Die Unterscheidung gilt für die
Zeit ohne Verbindung (4.5).

### 2.1 Buchungen über `ARI.modify_gold` (abgefangen)

| Fundstelle | Was | Betrag | Heute | Quelle | Künftig |
|---|---|---|---|---|---|
| `scripts/UI/Anchor/Menus/StoreMenu.gml:355` | Laden: Korb bezahlen | − | gemeinsamer Beutel | `store` | Beutel der Handelnden |
| `scripts/UI/Anchor/Menus/AdoptionMenu.gml:175` | Tier kaufen | − | gemeinsam | `adopt` | Beutel der Handelnden |
| `scripts/SellAnimalsMenu.gml:174` | Tier verkaufen | + | gemeinsam | `animal_sale` | **Bank** (Tiere gehören dem Hof) |
| `scripts/UI/Anchor/Menus/EodMenu.gml:1008` | Versandkiste am Tagesende | + | gemeinsam, nur der Host verkauft (`MpDay.gml:189`) | `ship` | **Bank**, nur der Host bucht; bei ihr verworfen |
| `scripts/GameplaySystems/Quests/QuestLog.gml:97` | Quest-Abgabe verlangt Gold (`HasGold`) | − | gemeinsam, Rückgabe bei Doppelabgabe (`mp_prog_qown_settle`) | `quest_pay` | Beutel der Abgebenden |
| `scripts/GameplaySystems/Quests/QuestLog.gml:352` | Questbelohnung Gold | + | gemeinsam, nur bei der Abgebenden (`MpProgress.gml:629`) | `quest_reward` | **Bank**, je Abgabe einmal (Schlüssel, 4.6) |
| `scripts/GameplaySystems/T2r.gml:1027` | Gold aus Gespräch oder Szene (T2-Aktion) | ± | gemeinsam; im Szenen-Hold zahlt der Host | `t2` | + **Bank**, − Beutel der Handelnden; im Hold bei ihr verworfen |
| `scripts/GameplaySystems/Recipe.gml:309` | Herstellen mit Goldanteil (`pay_component_costs`, aus `CraftingMenu.gml:979`) | − | gemeinsam | `craft` | Beutel der Handelnden |
| `scripts/GameplaySystems/Items/use_item.gml:53` | Münze aufheben (`GainGoldInstant`, sofort benutzt) | + | gemeinsam | `coin` | Beutel der Handelnden |
| `scripts/Player/AriFsm.gml:2514` | Fundstück bestimmen mit Gold (`IdentifyItem`) | + | gemeinsam | `identify` | Beutel der Handelnden |
| `scripts/Player/AriFsm.gml:2702` | Geldbeutel benutzen (`GainGold`) | + | gemeinsam | `purse` | Beutel der Handelnden, danach Angebot „in die Bank“ (5.2) |
| `objects/obj_wishing_well.gml:31` | Wunschbrunnen | − | gemeinsam | `well` | Beutel der Handelnden |
| `objects/ledgers/obj_bathhouse.gml:84` | Badehaus | − | gemeinsam | `bath` | Beutel der Handelnden |
| `objects/ledgers/obj_ryis_store.gml:127` | Hausausbau | − | gemeinsam | `house` | Beutel der Handelnden (Tor E1, Frage 4) |
| `objects/ledgers/obj_ryis_store.gml:240` | Hausvariante | − | gemeinsam | `house` | Beutel der Handelnden |
| `objects/ledgers/obj_ryis_store.gml:310` | Hof-Erweiterung | − | gemeinsam | `house` | Beutel der Handelnden |
| `objects/objects/obj_pumpkin_patch.gml:25` | Kürbisstand | − | gemeinsam | `pumpkin` | Beutel der Handelnden |
| `scripts/StoryExecutor.gml:332` | `fulfill_requirement`, nur aus `TestSuite.gml` | + | – (nicht im Spiel) | – | durchreichen |
| `scripts/GameplaySystems/Recipe.gml:434` | `crafting_test` (Testfunktion) | + | – | – | durchreichen |
| `scripts/Debug/BuggerInitialize.gml:115`, `:121` | Debug-Befehle | + | – | – | durchreichen (eigener Beutel) |

### 2.2 Direkte Setzungen (nicht abgefangen, mit Absicht)

| Fundstelle | Was | Künftig |
|---|---|---|
| `scripts/GameplaySystems/Player/Ari.gml:344-363` | `get_gold`, `set_gold` (klemmt bei 0, setzt HUD, Erfolge) und `modify_gold` selbst | `set_gold` bleibt unberührt: der Mod setzt damit bestätigte Stände |
| `scripts/GameplaySystems/Player/Ari.gml:605`, `:624` | Speichern/Laden der Figur (`serialize_stats`, `deserialize_stats` schreibt `self.gold`) | Host: sein Beutel steht im Spielstand. Joinerin: ihr Beutel kommt mit ihrer Figur vom Host (S48 `core.gold`); der Wert ihres temporären Stands zählt nie |
| `scripts/GameplaySystems/Player/Ari.gml:1014` | Startwert 0 im Konstruktor | – |
| `scripts/GameplaySystems/Cycle/NewGame.gml:292` | Startgold eines neuen Spiels (`base_gold`) | Beutel des Hosts; ihre neue Figur bekommt denselben Startwert nur in einem neuen Co-op-Spiel, eine neue Figur in einem laufenden Stand 0 (Tor E1, Frage 6) |
| `scripts/GameplaySystems/Cycle/NewGame.gml:121` | Testmodus-Neustart | – |
| `scripts/Debug/BuggerInitialize.gml:2836-2840`, `scripts/Utilities/Debug/TestSuite.gml:1136` | Debug/Test | – (bei ihr ersetzt der nächste Stand des Hosts den Wert) |

`InfoHudMenu.gml:236`, `:351` und `anchor_utils.gml:1613`, `:1634` heißen auch `set_gold`, gehören aber zur
HUD-Animation, nicht zur Figur. `Patches.gml:1184` rechnet einen alten Ausgleich nur in die Statistik `income`.

### 2.3 Lesestellen: welcher Betrag gilt als „Geld da“ (Prüfbetrag)

`Requirements.gml:465` (`HasGold`, auch für Quest-Abgaben), `Recipe.gml:251`, `StoreMenu.gml:106-107`,
`AdoptionMenu.gml:90`, `anchor_utils.gml:396`, `:1582`, `:1611`, `:1630`, `:1634`, `InfoHudMenu.gml:55`, `:207`,
`EodMenu.gml:1010` (Statistik), `TestSuite.gml:1150`, `obj_wishing_well.gml:23`, `obj_bathhouse.gml:21`, `:74`,
`obj_ryis_store.gml:165`, `obj_pumpkin_patch.gml:18`; über das Feld: `T2r.gml:35` (Weltfakt `gold` für
Gesprächsbedingungen, im Mod schon persönlich, `mp_prog_personal_rule`) und `PlayerMenu.gml:165`. Gesprächsbedingungen auf Gold sehen damit nur den eigenen Beutel (steht als Folge in Tor E1,
Frage 2).

Alle lesen `ARI.gold`, also künftig **den eigenen Beutel**. Entwurfsentscheidung (Tor E1, Frage 2): `get_gold` wird
nicht umgebogen. Der Laden prüft und zeigt den eigenen Beutel; wer mehr braucht, hebt vorher ab. Begründung: Ein
Prüfbetrag „Beutel plus Bank“ müsste alle 20 Lesestellen umbiegen, die Anzeigen würden uneinheitlich (HUD über
`set_gold` zeigt den Beutel, der Laden die Summe), und zwei gleichzeitige Käufe gegen die Bank bräuchten wieder
eine Schulden-Logik, die S30 gerade entfernt.

### 2.4 Mod-eigene Buchungen (heute)

| Stelle | Zweck | Künftig |
|---|---|---|
| `MpProgress.gml:128`, `:133`, `:163` | Host bucht ihre Deltas, sie setzt den Stand, Schulden tilgen | Modus `split`: Gold (`n: "g"`) entfällt, ihr Beutel ist Teil ihrer Figur, Bank-Vorgänge laufen im Strom (Abschnitt 4). Modus `shared`: der Abschnitt bleibt bis 1.0.0 unverändert hinter dem Schalter, mit Schulden-Logik. Ansehen (`n: "r"`) läuft in beiden Modi unverändert |
| `MpProgress.gml:536` | Rückgabe bei doppelter Quest-Abgabe | Rückgabe nur ihrer Zahlung in ihren Beutel, Quelle `raw`; die Belohnung lag nie bei ihr (Bank, Schlüssel) |
| `MpItems.gml:141` | doppelt aufgehobene Münze zurückgeben | bleibt, Quelle `raw` (siehe 3) |
| `MpIntro.gml:628` | Szenen-Hold setzt `last` | Modus `split`: entfällt (der Abfangpunkt verwirft ihr Hold-Gold); `shared`: bleibt |
| `MpProgress.gml:1348`, `:1377` | Schnappschuss trägt `gold` und Quittungen | trägt die Bank, die Epoche `ep` und ihre Gutschriften (4.4); ihr Beutel reist mit `farmhand` (S48) |
| `MpLab.gml:596`, `:619` | Labor-Kauf/-Verkauf von Tieren | setzen die Quelle vorab (`adopt`, `animal_sale`), damit die Laborfälle die echte Zuordnung treffen |

## 3. Abfangpunkt an `ARI.modify_gold`

Muster der vorhandenen Hüllen in `mp_hook_install` (`MpHooks.gml:198`, z. B. `T2R.write`): einmal je Instanz von
`ARI` (`objects/Game.gml:12` legt sie an) das Original merken und ersetzen.

```gml
if (ARI != undefined && ARI[$ "__mp_modify_gold"] == undefined) {
    ARI.__mp_modify_gold = ARI.modify_gold;
    ARI.modify_gold = method(ARI, mt_money_hook);
}
```

`mt_money_hook(_d)` in `mod/gml/MpMoney.gml` (S30):

1. `mt_role() == "off"` oder Lobby-Regel `money != "split"`: Original aufrufen, fertig (solo und Modus `shared`
   unverändert; dort läuft der alte Abschnitt „purse + renown“ mit Schulden-Logik bis 1.0.0 weiter).
2. Quelle bestimmen: Hat Mod-Code `global.mt_gold_src` gesetzt, gilt das. Mod-Code setzt es nur um den Aufruf herum
   und löscht es im `finally`, es bleibt also nie stehen, auch wenn der Aufruf ausfällt. Sonst
   `debug_get_callstack(6)` und der erste Rahmen, dessen Name einen Eintrag der Tabelle enthält
   (`StoreMenu`→`store`, `AdoptionMenu`→`adopt`, `SellAnimalsMenu`→`animal_sale`, `EodMenu`→`ship`,
   `grant_quest_rewards`→`quest_reward`, `QuestLog`→`quest_pay`, `T2r`→`t2`, `pay_component_costs`→`craft`,
   `use_item`→`coin`, `AriFsm` mit `IdentifyItem`/`GainGold` nach Zeile → `identify`/`purse`,
   `obj_wishing_well`, `obj_bathhouse`, `obj_ryis_store`, `obj_pumpkin_patch`). Kein Treffer: `other`.
   `raw` setzen nur Korrekturen des Mods (Münz- und Quest-Rückgabe, 2.4): Original mit `_d`, ohne Zuordnung, nie in
   den Strom. `modify_gold` läuft selten (höchstens einige Male je Sekunde beim Münzensammeln), der Aufruf kostet dort
   nichts Messbares.
3. Ziel nach Abschnitt 2.1: **Beutel** oder **Bank**. `other` und alle negativen Beträge gehen an den Beutel der
   Handelnden (Regel aus dem Abbruchkriterium: im Zweifel beim Handelnden).
4. Beutel: Original mit `_d` aufrufen. Bei beiden ist `ARI.gold` der eigene Beutel; es gibt keinen Stromeintrag. Ihr
   Beutel ist Teil ihrer Figur (S48 1.4) und erreicht den Host mit ihr (4.5).
5. Bank: Original mit `0` aufrufen (HUD und `refresh_achievements` laufen wie sonst), Betrag auf die Bank buchen:
   beim Host direkt, bei der Joinerin als Eintrag `bank_in` in ihrem Strom (4.4). `quest_reward` trägt den Schlüssel
   aus 4.6. Bei ihr **verworfen** (Original mit 0, kein Eintrag): `ship` (der Host verkauft die eine Kiste, auch an
   ihrem Tagesende ohne Host, 4.5), alles während `mp_scene_holding()` (die Kopie des Hosts bucht) und ohne
   Verbindung alle weltgebundenen Quellen (4.5).
6. Fehler im Haken: `mp_prog_err("money_hook", …)` zählen. Bei ihr im Szenen-Hold oder bei offenem Tagesende-Menü
   (`ANCHOR.get_menu(Menu.Eod)`) Original mit 0, weil dort der Host bucht; sonst Original mit `_d`. Das Gold landet
   dann im Beutel der Handelnden, der mit ihrer Figur reist: nie doppelt, nie verloren, schlimmstenfalls im falschen
   Topf. Erste Sperre gegen doppelten Versand bleibt das Leeren ihrer Kiste (`MpDay.gml:189-203`): ihr Tagesende
   verkauft dann nichts, auch wenn der Haken die Quelle nicht erkennt.

Die Statistik `GAME_STATS.income` und `purchases` schreiben die Aufrufer selbst, nicht `modify_gold`; Erfolge wie
„Gold verdient“ (`Requirements.gml:551`) bleiben also unverändert.

**Prüfung zuerst (Laborfall GE0):** Ob die Rahmennamen unter MOMI 0.18 die Skript- und Objektnamen tragen, ist nicht
belegt. Liefert GE0 keine brauchbaren Namen, gilt dieselbe Tabelle über Kontext: `global.mt_gold_src` wird von den
vorhandenen Stellen gesetzt (Menü offen: `ANCHOR.get_menu(Menu.Store|Eod|…)`, Quest-Hülle, Szenen-Hold); was dann
nicht erkannt wird, bleibt `other` und damit beim Handelnden.

## 4. Ablage im Host-Stand, Abgleich

### 4.1 Wo was liegt

| Wert | Ort | Folge |
|---|---|---|
| Beutel des Hosts | `ARI.gold` im Spielstand | I5: ohne Mod lädt der Stand, der Host hat seinen Beutel |
| Beutel der Joinerin | `core.gold` ihrer Figur (S48 1.4, `.fh.json`) | Beutel und Gegenstände teilen das Schicksal: ein Kauf und sein Gegenstand gehen zusammen vor oder zurück |
| Bank | Block `money` der Beidatei, **je Speicherdatei** | jeder Spielstand bringt seine eigene Bank mit |

```json
"money": { "v": 1, "files": {
  "autosave": { "cur":  { "fp": { "wcal": 0, "wclk": 0, "g": 0 }, "mode": "split", "bank": 0 },
                "prev": { "fp": { "wcal": 0, "wclk": 0, "g": 0 }, "mode": "split", "bank": 0 } },
  "<n>": { "cur": { … }, "prev": { … } } } }
```

- Eine Beidatei gilt für alle Spielstände eines Hofs (`mmapi_modsave.gml:30-44`: Schlüssel nur aus der Hof-Kennung),
  das Spiel schreibt aber `game-<id>-autosave.sav` und beliebig viele `game-<id>-<n>.sav`
  (`Serialization/Serde/SerdeUtils.gml:8-13`). Deshalb hängt die Bank an der Datei: Schlüssel ist der Teil von
  `ctx.save_path` hinter `game-<id>-` ohne `.sav`. MMAPI gibt `save_fn` den Pfad nicht mit; der Mod hört selbst auf
  `save.game_saving` (`mmapi_on`, Option `before: "mmapi"`) und `save.game_loaded`.
- `fp` ist der Fingerabdruck des Speicherns: Kalenderzeit und Spieluhr (dieselben Felder `wcal`/`wclk` wie die
  Figur in S48) und `ARI.gold` des Hosts.
- Einträge zu Dateien, deren `.sav` es nicht mehr gibt, fallen beim nächsten Speichern weg.
- Nicht im Block: ihr Beutel (Figur), Quittungen und Quest-Schlüssel (nur im Speicher, 4.4 und 4.6).
- Unbekannte Felder werden ignoriert, Werte geklammert (ganze Zahl, 0 bis 2^31−1).

### 4.2 Schreiben

- Nur beim Speichern des Spielstands (`save.game_saving`, `_live = true`): `files[key] = { cur: <jetzt>, prev:
  <altes cur> }`.
- Jedes andere Schreiben der Beidatei (`mt_modsave_write` aus `MpMenu.gml` bei Rollen-, Adress- und Code-Änderung,
  jedes spätere Intervall-Schreiben) nimmt `money` so, wie es beim letzten Speichern auf die Platte ging: dieselbe
  Regel `_live = false` wie `mp_ich_data` (`MpMenu.gml:309-319`). Die Platte läuft dem Spielstand nie voraus; ein
  Einzahlen mittags und Beenden ohne Speichern lässt Beutel und Bank beide auf dem Stand des letzten Speicherns.
- MMAPI schreibt die Beidatei vor der `.sav`. Stürzt das Spiel dazwischen ab, passt `cur` nicht zum geladenen Stand;
  dann gilt `prev` (4.3).

### 4.3 Laden

Beim Laden durch den Host, sobald Block (Ladefunktion) und `ctx.save_path` (eigener Handler) da sind; die
Reihenfolge der beiden Handler ist damit egal:

1. `files[key].cur` mit passendem `fp` gilt, sonst `prev` mit passendem `fp`.
2. Keine passende Generation (Stand aus 5.x, Stand von vor dem Trennen, Beidatei fehlt oder ist kaputt) oder eine
   Generation mit `mode: "shared"` bei Regel `split`: Übernahme aus dem Gold dieses Stands (Abschnitt 6).

Ein älterer Slot bringt so die Bank von damals mit; die Sicherung von vor der Übernahme hat keine Generation und
übernimmt aus ihrem eigenen Gold. Gold entsteht beim Laden nie doppelt. Verschwinden kann die Bank nur, wenn die
Beidatei samt `.bak` fehlt; dann wird der Beutel des Hosts zur Bank (Summe dieses Stands bleibt).

### 4.4 Strom der Joinerin

Ausbau von `p_nd`/`p_nb` mit derselben Quittungslogik (`pend`, `seq`, `hlast` je `sid`). Ihr Beutel wird nicht
mehr über Differenzen abgeglichen (er reist mit der Figur); der Strom trägt nur Bank-Vorgänge, alle in einer
Reihenfolge:

| Eintrag | bei ihr sofort | beim Host, der Nummer nach |
|---|---|---|
| `{q, op: "bank_in", d, key?}` | nichts (Original lief mit 0) | Bank +d; mit `key` nach 4.6 |
| `{q, op: "dep", d}` | Beutel −d (`set_gold`) | Bank +d |
| `{q, op: "xfer", d}` | Beutel −d | Beutel des Hosts +d (`set_gold`) |
| `{q, op: "wd", d}` | nichts | gedeckt: Bank −d und Gutschrift an sie; sonst abgelehnt |

- **Belastungen wirken sofort.** Verfügbar ist immer `ARI.gold`; nach einer Einzahlung sieht der Laden den Betrag
  schon abgezogen. Ein Kauf nach einer Einzahlung kann den Beutel nicht mehr unter 0 drücken, auch wenn die
  Quittung lange ausbleibt.
- **Gutschriften an sie** (Abheben, Überweisung vom Host) führt der Host als eigene Liste in `p_nb`:
  `cr: [{h, d, q?}]`, `h` fortlaufend je `sid`. Sie bucht jede `h` einmal per `set_gold` und meldet die höchste
  gebuchte als `hk` in `p_nd`; der Host streicht die Liste bis dorthin. `q` nennt das beantwortete `wd`; ein
  quittiertes `wd` ohne Gutschrift ist abgelehnt (Toast mit Grund).
- **Prüfung beim Host** (Werte vom Partner, Sicherheitsprüfung in S30/S31): ganze Zahlen, `0 < d ≤ 10 Mio.`
  (`shortcut`: fester Wert, ersetzen durch den größten Preis aus `fiddle`, falls er darüber liegt), Bank nie unter 0.
  `dep` und `xfer` kann der Host nicht gegen ihren Beutel prüfen; ihr Beutel ist selbst gemeldet (S48, Abschnitt 9).
- **Epoche.** `hlast` je `sid` bleibt im Speicher des Hosts und wird nie gespeichert. Der Host würfelt je Laden eines
  Stands eine Epoche `ep` und schickt sie im Schnappschuss und in `p_nb`. Sieht sie eine neue `ep`, verwirft sie
  `pend` und gesehene Gutschriften, würfelt eine neue `sid` und nimmt ihre Figur samt Beutel aus der Weltkopie
  (Vorgabe V2). Ein Neustart ihres Spiels gibt ohnehin eine neue `sid` und die Figur vom Host. Eine alte Nummer trifft
  so nie einen neuen Strom: kein übersprungener Kauf nach ihrem Neustart, kein Eintrag gegen einen zurückgerollten
  Stand.
- Ein unbekanntes `sid` beim Schnappschuss leert `pend` wie heute (`mp_prog_snap_num`).

### 4.5 Ihr Beutel beim Host, Zeit ohne Verbindung

Der Host führt ihren Beutel als `pv[sid]`; daraus entstehen `core.gold` beim Speichern ihrer Figur und in
`farmhand` (S48 Abschnitte 4 und 5).

- Ihr Teil `core` trägt neben `gold` die höchste vergebene Stromnummer `gq` und `hk`. Der Host übernimmt `gold` nur,
  wenn `gq == hlast[sid]` und `hk` seine letzte Gutschrift ist, der Teil also alle Bank-Vorgänge beider Richtungen
  enthält (Vorgabe V4). Sonst rechnet er `pv` selbst weiter: `dep`/`xfer` −d beim Buchen, Gutschrift +d beim Senden.
  Ein Teil, der eine noch ungebuchte Einzahlung schon abgezogen hat, setzt `pv` also nie.
- **Ohne Verbindung** gilt: Einträge teilen das Schicksal von Welt und Figur. Figurgebundene Quellen (2.1) laufen in
  ihren Beutel und kommen mit ihrer laufenden Figur zurück (S48, Beitritt Schritt 3). Weltgebundene ruft der Haken
  mit 0 auf und trägt nichts ein: Die Weltkopie beim Wiederbeitritt verwirft ihre Wirkung (Tier, Ausbau,
  Quest-Stand), also auch Preis und Erlös. Die Bank-Zeilen sind gesperrt (5.1). `pend` aus der Zeit ohne Verbindung
  ist damit leer; was vor dem Trennen eingetragen war, geht beim Wiederbeitritt mit derselben `sid` einmal raus.
- **Ihr Tagesende ohne Host** (`MpDay.gml:191-192`, ihr Verkauf läuft wie solo): `ship` bleibt verworfen. Die Kiste
  in der Welt des Hosts verkauft er bei seinem nächsten Tagesende in die Bank; was sie ohne Verbindung hineinlegte,
  geht wie jede Truhe ihrer temporären Welt verloren.

### 4.6 Questgold einmal je Abgabe

- Schlüssel ist der vorhandene `mp_ql_key(quest, etappe | "d")` (mit Spieltag, `MpProgress.gml:700`). Der Mod legt
  ihn als Stapel um den Originalaufruf: in `mp_hook_quest_progress` um `self.__mp_progress()` (Etappenbelohnung
  `QuestLog.gml:76`, Zahlung `:97`) und im vorhandenen `mp_ql_popup_call` um den Popup-Aufruf (Endbelohnung,
  `QuestLogMenu.gml:726-727`, eingereiht in `QuestLog.gml:208`; der Schlüssel kommt in das Struct `{ orig, key }`,
  das `mp_hook_quest_output` dort schon baut). Ablegen vorher, abbauen im `finally`; der Haken liest das oberste
  Element.
- Der Host merkt je Schlüssel, wer zuerst gebucht hat (Host oder `sid`). Weitere Gold-Zeilen derselben Abgabe
  (`QuestLog.gml:370-377`) bucht er, dieselbe Abgabe des anderen Spielers verwirft er. Nur im Speicher, beim
  Tageswechsel geleert: Nach einem Neuladen ist die Quest auch wieder offen.
- `quest_reward` ohne Schlüssel geht in die Bank und zählt als Abweichung `qkey_missing` (GE0 prüft, dass es nicht
  vorkommt).

### 4.7 Vorgaben an S48

Stand von S48: `docs/PLAN-HOSTSAVE.md` @ `9b89bf2`. Die früheren Annahmen A1 bis A4 sind dort erfüllt (Schlüssel
`s:`/`c:` statt SteamID, Figur in `.fh.json`, `core.gold` ist ihr Beutel) oder werden hier zu Vorgaben:

- **V1 (Generation):** Ihre Figur wird nach derselben Regel gewählt wie die Bank (4.3): Fingerabdruck des geladenen
  Stands, je Speicherdatei; nicht „neueste, die nicht danach liegt“ und nie „die älteste“ als Ersatz. Passt keine,
  steht ihr Beutel auf 0. Sonst stammen Bank und ihr Beutel aus verschiedenen Ständen, und Gold entsteht doppelt.
- **V2 (Epoche):** Bei neuer `ep` wendet sie `farmhand` an wie beim Spielstart (Ausnahme von S48, Beitritt
  Schritt 3).
- **V3 (Migration):** Eine hochgeladene Figur aus einem heutigen Gast-Stand (S48 Abschnitt 8, S50) trägt `gold` 0;
  aus einem temporären Stand desselben Hofs gilt ihr Gold (Rettung, wenn die Datei beim Host fehlt).
- **V4 (Teil `core`):** trägt `gq` und `hk`; der Host schreibt `pv` in `core.gold`.
- **V5 (Schreiben):** `money` folgt `_live = false` (4.2); kein Intervall- oder Morgen-Schreiben der Beidatei nimmt
  die laufende Bank.

## 5. Bedienung

### 5.1 Co-op-Reiter (`MpMenu.gml`)

Ein Abschnitt „Bank“ im vorhandenen Co-op-Reiter, nur bei `money = split` und im Spiel (nicht im Titel):

| Zeile | Inhalt | Wirkung |
|---|---|---|
| Bank | Stand der Bank, bei ihr mit „wartet auf Host“, solange ein Vorgang unquittiert ist | nur Anzeige |
| Einzahlen | Betrag eingeben (Eingabefeld wie `mt_title_ask`, vorbelegt mit dem ganzen Beutel) | Beutel → Bank; der Beutel sinkt sofort, die Bank nach der Quittung |
| Abheben | Betrag eingeben, vorbelegt mit dem ganzen Bankstand | Bank → Beutel |
| An Partner überweisen | Betrag eingeben, vorbelegt leer; nur mit verbundenem Partner | eigener Beutel → Beutel des Partners |

- Nach jedem Vorgang ein kurzer Toast mit dem neuen Stand; bei Ablehnung ein Toast mit Grund (zu wenig in der Bank,
  zu wenig im Beutel, keine Verbindung). Keine stille Wirkung, kein stilles Scheitern.
- Eingabe nur Ziffern, Betrag geklammert auf das Verfügbare; 0 oder leer = abbrechen. Keine Rückfrage bei Einzahlen
  und Abheben (umkehrbar); bei Überweisen eine Bestätigung mit Betrag und Empfänger, weil nur der Partner sie
  zurückgeben kann.
- Ohne Verbindung (Joinerin getrennt): die drei Zeilen gesperrt mit Hinweis, die Anzeige zeigt den letzten bekannten
  Stand. Host ohne Partner: Einzahlen und Abheben gehen (die Bank liegt bei ihm), Überweisen gesperrt.
- Gamepad und Tastatur: dieselbe Fokusführung wie die übrigen Zeilen des Reiters; das Eingabefeld ist das vorhandene
  des Titelablaufs.
- Texte, Kontrast und Zielgröße prüft S31 mit `design:ux-copy` und `design:accessibility-review`.

### 5.2 Geldbeutel benutzen

Nach `purse` (und nur dort): Das Gold liegt schon im eigenen Beutel; ein Popup bietet an, den Betrag einzuzahlen:
„In die Bank“ / „Behalten“. Schließen ohne Wahl = Behalten. „In die Bank“ ist ein normaler Einzahlungs-Vorgang, also
nichts Neues im Abgleich. Münzen und Fundstücke fragen nicht: sie kommen beim Aufheben oder in Serie, ein Popup je
Stück stört. Ohne Verbindung zeigt die Joinerin kein Popup.

## 6. Übernahme der heutigen Kasse, Rückweg, alte Stände

**Übernahme** (beim Laden durch den Host bei Regel `split`, wenn 4.3 für die geladene Datei keine passende
Generation findet):

1. `K = max(0, ARI.gold − mp_prog_gold_debt())`. Die Schulden stammen aus dem alten Abschnitt „purse“, der im Modus
   `shared` bis 1.0.0 unverändert bleibt; nach einem Neuladen sind sie 0.
2. Bank = `K`, Beutel des Hosts = 0 (`set_gold`, nicht abgefangen), ihr Beutel `pv` = 0.
3. Nur im Speicher. Auf die Platte kommt das Ergebnis erst mit dem nächsten Speichern dieses Stands (4.2), kein
   anderes Schreiben der Beidatei nimmt es mit. Absturz oder Beenden ohne Speichern: Beim nächsten Laden fehlt die
   Generation weiter, die Übernahme läuft wieder aus demselben Gold. Summe bleibt `K`.
4. Ihr bisheriges Gold (der Spiegel des gemeinsamen Beutels in ihrem Gast-Stand) wird **nie** übernommen, sonst
   entstünde die Kasse zweimal (Vorgabe V3).
5. Vorher sichert der Host seinen Stand in einen Slot (Rückweg von S30). Lädt er diese Sicherung später, hat sie keine
   Generation und übernimmt aus ihrem eigenen Gold (4.3).

**Rückweg** (Lobby-Regel `money: shared`, bis 1.0.0 erhalten, Laborfall GE7): Beutel des Hosts = Beutel des Hosts +
ihr Beutel + Bank; ihr Beutel und die Bank 0; die nächste Generation trägt `mode: "shared"`. Danach gilt der heutige
gemeinsame Beutel mit Schulden-Logik, unverändert. Erneutes Trennen: dieselbe Übernahme wie oben.

**Verhalten im Überblick**

| Lage | Verhalten |
|---|---|
| Solo-Stand, Rolle `off` | Abfangpunkt reicht durch; Spiel unverändert |
| Host spielt seinen Co-op-Stand ohne sie | Zuordnung gilt weiter (Versand in die Bank); er hebt bei Bedarf ab; ihr Beutel ruht in ihrer Figur |
| Joinerin getrennt | figurgebundene Buchungen in ihrem Beutel, weltgebundene verworfen (4.5); Bank-Zeilen gesperrt; Einträge von vor dem Trennen gehen beim Wiederbeitritt einmal raus |
| Joinerin stürzt ab oder startet neu | neue `sid`; Figur und Beutel vom Host (`pv`); ungebuchte Einträge sind mit ihrem Prozess verfallen und in `pv` nie angekommen (4.5) |
| Host lädt neu, auch einen älteren Slot | Bank aus der Generation dieser Datei (4.3), ihre Figur nach V1; neue `ep`, sie verwirft `pend` (4.4) |
| Host beendet ohne Speichern | Platte auf dem Stand des letzten Speicherns (4.2) |
| Host-Stand ohne Mod geladen (I5) | lädt; Host hat seinen Beutel, Bank und ihre Figur ruhen neben dem Stand |
| Host-Stand aus 5.x | Übernahme beim ersten Laden mit 1.0 |
| ihr alter Gast-Stand | ihr Gold darin zählt nicht (V3) |
| Partner mit 5.x | gemischte Versionen sind nicht vorgesehen; die Versionsprüfung beim Beitritt lehnt ab |

## 7. Laborfälle

Für jeden Fall gilt zusätzlich die Summenregel: Beutel `a` + Beutel `b` + Bank ändert sich genau um die Beträge, die
das Spiel gebucht hat, nicht durch Trennen, Weltkopie, Wiederbeitritt, Neustart oder Laden eines anderen Slots.
Ein Geldbeutel als Questbelohnung kommt je Spieler einmal (`p_ql`, `MpProgress.gml:711-713`; auch
`T2r.gml:1015`); das ist gewollt und zählt als zwei gebuchte Beträge. Werkzeuge: `tools/lab.sh`,
`tools/mmapi.py` mit `mp_lab_where`, `mp_lab_bin_add`, `mp_lab_animal_buy`; S30 ergänzt `mp_lab_money` (Beutel, Bank,
Strom, Abweichungen). `a` ist Host, `b` Joinerin. Rot vor dem Bau: GE1 bis GE8 und GE12 bis GE14 in S30, GB1 bis GB10 in S31.

### S30 – Beutel (GE)

| Fall | Schritte | Erwartet |
|---|---|---|
| GE0 Quellen | `b`: Laden, Tierkauf, Münze, Geldbeutel, Herstellen mit Gold; `a`: Tagesende mit Kiste, Questbelohnung. Log des Hakens lesen | jede Buchung trägt die Quelle aus 2.1, keine `other`, kein `qkey_missing` |
| GE1 Kauf | Beutel `a` = `b` = 1000; `b` kauft im Laden für 300 | `b` 700, `a` 1000, Bank gleich; `pv` und gespeichertes `core.gold` von `b` 700 |
| GE2 Übernahme | 5.x-Stand mit Kasse K laden (`a`), speichern, neu laden, `b` tritt bei, trennt, tritt wieder bei; zweiter Lauf: Absturz von `a` vor dem ersten Speichern; dritter: nach der Übernahme Code ändern (`mt_modsave_write`), beenden ohne Speichern, neu laden; vierter: Sicherung von vor der Übernahme laden | Bank K, Beutel 0/0, genau einmal; in jedem Lauf Summe K |
| GE3 Versand | Kiste mit Wert V, beide schlafen (Muster T6) | Bank +V genau einmal, Beutel gleich |
| GE4 Questgold | `b` gibt eine Etappe mit Belohnung R ab; zweiter Lauf: beide geben dieselbe Etappe gleichzeitig ab; dritter: Quest mit Gold-Endbelohnung im Popup, beide geben ab | Bank +R genau einmal je Abgabe; Goldkosten der Etappe nur einmal bezahlt (`qown`) |
| GE5 gleichzeitige Käufe | Beutel 500/500, beide kaufen im selben Takt für 400 | 100/100, keine Schulden, Bank gleich |
| GE6 Funde und Tiere | `b` hebt eine Münze x auf, bestimmt ein Fundstück y, verkauft ein Tier z; dieselbe Münze von beiden gleichzeitig aufgehoben | `b` +x+y, Bank +z; Münze nur einmal |
| GE7 Rückweg | Beutel 100/200, Bank 300; `money: shared`; beide kaufen im selben Takt für je 400; danach wieder `split` | gemeinsamer Beutel 600, nach den Käufen 0 mit Schulden 200, die das nächste Gold tilgt; nach dem Trennen Bank = gemeinsamer Beutel, Beutel 0/0 |
| GE8 Trennen und Absturz | `b` kauft für 50, Verbindung bricht vor der Quittung, Wiederbeitritt; zweiter Lauf: `b` stürzt vor der Quittung ab; dritter: temporären Stand von `b` löschen, beitreten; vierter: `b` zahlt 100 ein und startet neu, bevor der Host bucht; fünfter: `a` lädt einen älteren Stand, während `b` einen unquittierten Eintrag hat | einmal gebucht; nach Absturz oder Neustart Beutel und Bank aus `pv` und Bank des Hosts, Summe gleich; nach dem Laden Summe des geladenen Stands |
| GE9 ohne Mod | Host-Stand nach GE1 ohne Mod laden | lädt, Gold = Beutel des Hosts |
| GE10 solo | Solo-Stand, Kiste mit Wert V | Gold +V wie im unveränderten Spiel |
| GE11 Szene | gemeinsame Szene mit T2-Gold G | Bank +G einmal; Beutel von `b` unverändert |
| GE12 älterer Slot | Tag 10: Beutel `a` 5000, Slot speichern; Tag 11: alles einzahlen, speichern; Slot von Tag 10 laden | Beutel 5000, Bank wie an Tag 10; nicht 5000 + 5000 |
| GE13 Absturz im Speichern | Beidatei geschrieben, `.sav` nicht (Spiel zwischen beiden beenden) | `prev` gilt, Summe des alten Stands |
| GE14 getrennt | `b` getrennt: kauft im Laden, kauft ein Tier, verkauft ein Tier, legt in die Kiste und schläft; Wiederbeitritt | Ladenkauf bleibt bezahlt; Tierkauf, Tierverkauf und Versand ohne Buchung; Summe gleich |

Regression: F4-Fall des 4.7 (zwei Käufe gleichzeitig), Tagesende, Quest-Abschluss mit Goldbelohnung, Tierverkauf,
TESTS.md „T1 Buy once“ und „T6 Double gold“ (Erwartung dort auf Bank umstellen).

### S31 – Bank (GB)

| Fall | Schritte | Erwartet |
|---|---|---|
| GB1 Einzahlen | `b` zahlt 200 ein | Beutel `b` −200 sofort, Bank +200 bei `a` und `b` nach der Quittung |
| GB2 Abheben über Stand | Bank 100, `b` hebt 150 ab | abgelehnt mit Hinweis, nichts gebucht |
| GB3 Trennen in der Buchung | `b` zahlt ein, Verbindung bricht vor der Quittung, Wiederbeitritt | genau einmal gebucht |
| GB4 beide heben ab | Bank 100, `a` und `b` heben im selben Takt je 80 ab | einer bekommt 80, der andere wird abgelehnt; Bank 20 |
| GB5 Überweisen | `a` → `b` 50, dann `b` → `a` 20 | Beutel entsprechend, Bank gleich; ohne Partner gesperrt |
| GB6 Geldbeutel | `b` benutzt einen Geldbeutel, wählt „In die Bank“; zweiter Lauf „Behalten“; dritter: Popup schließen | Bank +x bzw. Beutel +x; Schließen = Behalten |
| GB7 Host allein | `a` ohne Partner: Einzahlen, Abheben | geht; Überweisen gesperrt |
| GB8 alter Stand | 5.x-Stand ohne Block | nach der Übernahme Bank = Kasse, Bedienung mit Gamepad durchspielbar |
| GB9 Reihenfolge | Beutel `b` 100, `b` kauft für 80 und zahlt sofort 100 ein | Einzahlung bei `b` auf 20 geklammert, Beutel 0, Bank +20 |
| GB10 Einzahlen, dann kaufen | Beutel `b` 100, `b` zahlt 100 ein und will sofort für 80 kaufen; zweiter Lauf: Verbindung bricht nach dem Senden | Laden lehnt ab (Beutel 0); Bank +100 einmal, auch nach dem Wiederbeitritt |

## 8. Vorlage Nutzer: Tor E1 im Einzelnen

Richtung (b) ist autonom übernommen. Offen sind die Einzelheiten. Antwort in einer Zeile genügt, zum Beispiel
„E1 wie empfohlen“ oder „E1 wie empfohlen, aber 2 (ii)“.

| # | Frage | Optionen | Empfehlung |
|---|---|---|---|
| 1 | Richtung bestätigen | (a) Versand hälftig, Questgold an den Abgebenden; (b) Versand und Questgold in die Bank; (c) alles privat | **(b)**: Es gibt eine Versandkiste und nur der Host verkauft; eine gerechte Zuordnung je Gegenstand gibt es nicht |
| 2 | Womit prüft der Laden „Geld reicht“? | (i) nur eigener Beutel, vor großen Käufen abheben; (ii) Beutel plus Bank, der Rest wird automatisch aus der Bank genommen | **(i)**. (ii) müsste alle Lesestellen umbiegen, die Anzeigen widersprächen sich, und gleichzeitige Käufe gegen die Bank brauchen wieder Schulden. Folge von (i): bei (b) liegt fast alles Geld in der Bank, also vor dem Einkauf abheben; Gesprächsbedingungen auf Gold sehen nur den eigenen Beutel |
| 3 | Zuordnung der Einnahmen | Bank: Versand, Questgold, Tierverkauf, Gold aus Gesprächen und Szenen. Eigener Beutel: Münzen, Fundstücke, Geldbeutel (mit Angebot einzuzahlen) | **so** |
| 4 | Gemeinsame Anschaffungen (Hausausbau, Hof-Erweiterung) | aus dem eigenen Beutel wie jeder Kauf; oder direkt aus der Bank | **eigener Beutel**: eine Regel für alle Käufe; direkt aus der Bank hieße, nur für diese drei Stellen den Prüfbetrag umzubiegen |
| 5 | Heutige Kasse | (b) alles in die Bank, beide Beutel 0; (a) hälftig in die Beutel | **alles in die Bank**. Folge: Das Geld liegt danach in der Beidatei des Host-Stands, je Spielstand-Datei; ohne sie wird der Beutel des Hosts zur Bank und die alte Bank ist weg (Sicherung nach E14) |
| 6 | Neuer Co-op-Stand | Startgold für beide Beutel; oder nur der Host | **beide**, wie ein neues Solo-Spiel; eine neue Figur in einem laufenden Stand beginnt mit 0 |
| 7 | Rechte an der Bank | beide heben ohne Grenze und ohne Rückfrage ab; oder Grenze/Zustimmung | **ohne Grenze**. Folge: Beide können die Bank leeren; das Paar spielt zusammen, eine Sperre wäre ein großer Zusatzbau |
| 8 | Überweisen an den Partner | ja, aus dem eigenen Beutel; nein, nur über die Bank | **ja** (eine Zeile, gleicher Abgleich wie Einzahlen) |

## 9. Gegenprüfung der Buchungsliste

```sh
R=<Referenz>/gml; D=docs/PLAN-MONEY.md
grep -rnE "modify_gold|set_gold|get_gold" $R/scripts $R/objects | sed -E 's#^.*/gml/##; s#^([^:]*):([0-9]+):.*#\1 \2#' |
while read -r f l; do b=${f##*/}
  grep -F "$b" $D | grep -qE ":$l([^0-9]|$)" && continue
  grep -F "$b" $D | grep -oE ":[0-9]+-[0-9]+" | tr -d : | while IFS=- read a z; do [ $l -ge $a ] && [ $l -le $z ] && echo ok; done | grep -q ok && continue
  echo "fehlt: $f:$l"
done
```

Stand 08.12.2026: keine Ausgabe (alle 53 Fundstellen stehen in Abschnitt 2; Bereiche wie `Ari.gml:344-363` decken die
Zeilen dazwischen ab).
