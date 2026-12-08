# Geld in Mistria Together 1.0: zwei Beutel und eine gemeinsame Bank

Entwurf zu Schritt S29 des v6-Plans (`plans/v6-koop-stardew.md`), Vorlage für Tor E1. Stand 08.12.2026. Nur Doku;
gebaut wird in S30 (Beutel) und S31 (Bank). `<Referenz>` ist die entpackte Spiel-Referenz von Build 25915137
(`assets/gml/...`). Zeilennummern gelten für diesen Build.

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
„Handelnde“ ist, wessen Spiel die Zeile ausführt.

### 2.1 Buchungen über `ARI.modify_gold` (abgefangen)

| Fundstelle | Was | Betrag | Heute | Quelle | Künftig |
|---|---|---|---|---|---|
| `scripts/UI/Anchor/Menus/StoreMenu.gml:355` | Laden: Korb bezahlen | − | gemeinsamer Beutel | `store` | Beutel der Handelnden |
| `scripts/UI/Anchor/Menus/AdoptionMenu.gml:175` | Tier kaufen | − | gemeinsam | `adopt` | Beutel der Handelnden |
| `scripts/SellAnimalsMenu.gml:174` | Tier verkaufen | + | gemeinsam | `animal_sale` | **Bank** (Tiere gehören dem Hof) |
| `scripts/UI/Anchor/Menus/EodMenu.gml:1008` | Versandkiste am Tagesende | + | gemeinsam, nur der Host verkauft (`MpDay.gml:189`) | `ship` | **Bank**, nur der Host bucht; bei ihr verworfen |
| `scripts/GameplaySystems/Quests/QuestLog.gml:97` | Quest-Abgabe verlangt Gold (`HasGold`) | − | gemeinsam, Rückgabe bei Doppelabgabe (`mp_prog_qown_settle`) | `quest_pay` | Beutel der Abgebenden |
| `scripts/GameplaySystems/Quests/QuestLog.gml:352` | Questbelohnung Gold | + | gemeinsam, nur bei der Abgebenden (`MpProgress.gml:629`) | `quest_reward` | **Bank**, einmal je Quest und Etappe (Schlüssel) |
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
| `scripts/GameplaySystems/Player/Ari.gml:605`, `:624` | Speichern/Laden der Figur (`serialize_stats`, `deserialize_stats` schreibt `self.gold`) | Host: sein Beutel steht im Spielstand. Joinerin: ihr Wert aus dem temporären Stand zählt nie, der Host setzt ihn |
| `scripts/GameplaySystems/Player/Ari.gml:1014` | Startwert 0 im Konstruktor | – |
| `scripts/GameplaySystems/Cycle/NewGame.gml:292` | Startgold eines neuen Spiels (`base_gold`) | Beutel des Hosts; ihre neue Figur bekommt denselben Startwert (Tor E1, Frage 6) |
| `scripts/GameplaySystems/Cycle/NewGame.gml:121` | Testmodus-Neustart | – |
| `scripts/Debug/BuggerInitialize.gml:2836-2840`, `scripts/Utilities/Debug/TestSuite.gml:1136` | Debug/Test | – (bei ihr ersetzt der nächste Stand des Hosts den Wert) |

`InfoHudMenu.gml:236`, `:351` und `anchor_utils.gml:1613`, `:1634` heißen auch `set_gold`, gehören aber zur
HUD-Animation, nicht zur Figur. `Patches.gml:1184` rechnet einen alten Ausgleich nur in die Statistik `income`.

### 2.3 Lesestellen: welcher Betrag gilt als „Geld da“ (Prüfbetrag)

`Requirements.gml:465` (`HasGold`, auch für Quest-Abgaben), `Recipe.gml:251`, `StoreMenu.gml:106-107`,
`AdoptionMenu.gml:90`, `anchor_utils.gml:396`, `:1582`, `:1611`, `:1630`, `:1634`, `InfoHudMenu.gml:55`, `:207`,
`EodMenu.gml:1010` (Statistik), `TestSuite.gml:1150`, `obj_wishing_well.gml:23`, `obj_bathhouse.gml:21`, `:74`,
`obj_ryis_store.gml:165`, `obj_pumpkin_patch.gml:18`; über das Feld: `T2r.gml:35` (Weltfakt `gold` für
Gesprächsbedingungen, im Mod schon persönlich, `mp_prog_personal_rule`) und `PlayerMenu.gml:165`.

Alle lesen `ARI.gold`, also künftig **den eigenen Beutel**. Entwurfsentscheidung (Tor E1, Frage 2): `get_gold` wird
nicht umgebogen. Der Laden prüft und zeigt den eigenen Beutel; wer mehr braucht, hebt vorher ab. Begründung: Ein
Prüfbetrag „Beutel plus Bank“ müsste alle 20 Lesestellen umbiegen, die Anzeigen würden uneinheitlich (HUD über
`set_gold` zeigt den Beutel, der Laden die Summe), und zwei gleichzeitige Käufe gegen die Bank bräuchten wieder
eine Schulden-Logik, die S30 gerade entfernt.

### 2.4 Mod-eigene Buchungen (heute)

| Stelle | Zweck | Künftig |
|---|---|---|
| `MpProgress.gml:128`, `:133`, `:163` | Host bucht ihre Deltas, sie setzt den Stand, Schulden tilgen | ersetzt durch den Beutel-Strom (Abschnitt 4); Schulden entfallen |
| `MpProgress.gml:536` | Rückgabe bei doppelter Quest-Abgabe | Rückgabe nur ihrer Zahlung (`quest_pay`) in ihren Beutel; die Belohnung lag nie bei ihr (Bank, Schlüssel) |
| `MpItems.gml:141` | doppelt aufgehobene Münze zurückgeben | bleibt, Quelle `raw` (Korrektur ohne Zuordnung, siehe 3) |
| `MpIntro.gml:628` | Szenen-Hold setzt `last` | entfällt (der Abfangpunkt verwirft ihr Hold-Gold) |
| `MpProgress.gml:1348`, `:1377` | Schnappschuss trägt `gold` und Quittungen | trägt ihren Beutel, die Bank und die Quittungen (Abschnitt 4) |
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

1. `mt_role() == "off"` oder Lobby-Regel `money != "split"`: Original aufrufen, fertig (solo und alter Modus
   unverändert).
2. Quelle bestimmen: Hat Mod-Code `global.mt_gold_src` gesetzt, gilt das (und wird gelöscht). Sonst
   `debug_get_callstack(6)` und der erste Rahmen, dessen Name einen Eintrag der Tabelle enthält
   (`StoreMenu`→`store`, `AdoptionMenu`→`adopt`, `SellAnimalsMenu`→`animal_sale`, `EodMenu`→`ship`,
   `grant_quest_rewards`→`quest_reward`, `QuestLog`→`quest_pay`, `T2r`→`t2`, `pay_component_costs`→`craft`,
   `use_item`→`coin`, `AriFsm` mit `IdentifyItem`/`GainGold` nach Zeile → `identify`/`purse`,
   `obj_wishing_well`, `obj_bathhouse`, `obj_ryis_store`, `obj_pumpkin_patch`). Kein Treffer: `other`.
   `modify_gold` läuft selten (höchstens einige Male je Sekunde beim Münzensammeln), der Aufruf kostet dort nichts
   Messbares.
3. Ziel nach Abschnitt 2.1: **Beutel** oder **Bank**. `other` und alle negativen Beträge gehen an den Beutel der
   Handelnden (Regel aus dem Abbruchkriterium: im Zweifel beim Handelnden).
4. Beutel: Original mit `_d` aufrufen, tatsächliche Änderung `gold_nachher − gold_vorher` messen (das Spiel klemmt
   bei 0). Bei der Joinerin geht diese Änderung als nummerierte Buchung in ihren Strom (Abschnitt 4); beim Host ist
   sein `ARI.gold` schon sein Beutel.
5. Bank: Original mit `0` aufrufen (HUD und `refresh_achievements` laufen wie sonst), Betrag auf die Bank buchen:
   beim Host direkt, bei der Joinerin als Eintrag `bank_in` in ihrem Strom. Verworfen statt gebucht wird bei ihr:
   `ship` (der Host verkauft die eine Kiste) und alles während `mp_scene_holding()` (die Kopie des Hosts bucht).
   `quest_reward` trägt den Schlüssel `<quest>:<etappe>` (aus der vorhandenen Quest-Hülle `mp_hook_quest_progress`
   gesetzt); der Host bucht je Schlüssel einmal, auch wenn beide dieselbe Etappe abgegeben haben.
6. Fehler im Haken: Original mit `_d` aufrufen und `mp_prog_err("money_hook", …)` zählen. Gold geht nie verloren;
   schlimmstenfalls landet es im falschen Topf.

Die Statistik `GAME_STATS.income` und `purchases` schreiben die Aufrufer selbst, nicht `modify_gold`; Erfolge wie
„Gold verdient“ (`Requirements.gml:551`) bleiben also unverändert.

**Prüfung zuerst (Laborfall GE0):** Ob die Rahmennamen unter MOMI 0.18 die Skript- und Objektnamen tragen, ist nicht
belegt. Liefert GE0 keine brauchbaren Namen, gilt dieselbe Tabelle über Kontext: `global.mt_gold_src` wird von den
vorhandenen Stellen gesetzt (Menü offen: `ANCHOR.get_menu(Menu.Store|Eod|…)`, Quest-Hülle, Szenen-Hold); was dann
nicht erkannt wird, bleibt `other` und damit beim Handelnden.

## 4. Ablage im Host-Stand, Abgleich

**Annahmen zu S48** (`docs/PLAN-HOSTSAVE.md` lag beim Schreiben noch nicht vor; S30 gleicht ab):

- A1: Jede Joinerin hat im Host-Stand einen festen Platz mit Kennung `slot` (nicht die SteamID, I8).
- A2: Die Beidatei (`mt_modsave_data`, MMAPI-Modsave) wird im selben Speichervorgang wie der Spielstand geschrieben
  und trägt einen Stempel, an dem der Host erkennt, dass beide zusammenpassen.
- A3: Die Beidatei ist Teil jeder Sicherung des Host-Stands (Tor E14, Steam-Cloud-Auflage).
- A4: Das Figurenpaket aus S48/S49 trägt ihr Gold nicht, oder der Host übernimmt es nicht. Ihr Beutel ändert sich
  beim Host nur über den Strom und über Bank-Buchungen.

Block in der Beidatei des Host-Stands:

```json
"money": { "v": 1, "mode": "split", "bank": 0, "purses": { "<slot>": 0 }, "acks": { "<slot>": 0 }, "qkeys": [] }
```

- Der Beutel des Hosts steht **nicht** im Block, sondern wie immer im Spielstand (`ARI.gold`). Folge für I5: Lädt der
  Stand ohne Mod, hat der Host seinen Beutel; Bank und ihr Beutel ruhen in der Beidatei.
- `acks` ersetzt `hlast` je `sid`: die letzte gebuchte Nummer ihres Stroms, gespeichert zusammen mit ihrem Beutel.
  `sid` ist heute je Spielprozess zufällig (`MpProgress.gml:23`) und taugt nach einem Neustart nicht als Kennung.
- `qkeys`: die Quest-Schlüssel der letzten Tage (gekürzt auf 64), gegen Doppelbuchung der Belohnung.
- Fehlt der Block: Übernahme (Abschnitt 6). Unbekannte Felder werden ignoriert, Werte geklammert.

**Strom der Joinerin** (Ausbau von `p_nd`/`p_nb`, gleiche Quittungslogik): Einträge `{q, d}` (Beutel), `{q, op:"bank_in",
d, key?}`, `{q, op:"dep", d}`, `{q, op:"wd", d}`, `{q, op:"xfer", d}`. Alle in einer Reihenfolge; der Host arbeitet
sie der Nummer nach ab. Damit kann eine Einzahlung nie einen Kauf überholen, der vor ihr geschah.

**Prüfung beim Host** (Werte vom Partner, Sicherheitsprüfung in S30/S31): ganze Zahlen, `|d|` höchstens 10 Mio.
(`shortcut`: fester Wert, ersetzen durch den größten Preis aus `fiddle`, falls er darüber liegt), Beutel und Bank nie
unter 0. Ein Beutel-Eintrag, der ihren Beutel unter 0 drücken würde, wird bei 0 geklemmt und als Abweichung gezählt
(kommt nur vor, wenn ihr Spiel und der Host auseinanderliefen; Laborfall GE8 prüft, dass es nicht vorkommt).
Bank-Vorgänge, die nicht gedeckt sind, lehnt der Host ab; die Ablehnung kommt mit der Quittung zurück.

**Stand an sie:** `p_nb` trägt künftig ihren Beutel (nicht mehr den des Hosts), die Bank und ihre Quittung; sie zeigt
Beutel = Stand + unquittierte Beutel-Einträge (wie heute). Bank-Vorgänge zeigt sie erst nach der Quittung (kein
Vorgriff). Der Schnappschuss beim Beitritt trägt dieselben drei Werte (`mp_prog_snap_num` wie heute).

## 5. Bedienung

### 5.1 Co-op-Reiter (`MpMenu.gml`)

Ein Abschnitt „Bank“ im vorhandenen Co-op-Reiter, nur bei `money = split` und im Spiel (nicht im Titel):

| Zeile | Inhalt | Wirkung |
|---|---|---|
| Bank | Stand der Bank, bei ihr mit „wartet auf Host“, solange ein Vorgang unquittiert ist | nur Anzeige |
| Einzahlen | Betrag eingeben (Eingabefeld wie `mt_title_ask`, vorbelegt mit dem ganzen Beutel) | Beutel → Bank |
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

**Übernahme** (einmal je Host-Stand, beim Laden durch den Host, wenn `money = split` und der Block fehlt):

1. `K = ARI.gold − mp_prog_gold_debt()` (Schulden der laufenden Sitzung; nach einem Neuladen 0).
2. Bank = `K`, Beutel des Hosts = 0 (`set_gold`, nicht abgefangen), jeder bekannte Platz = 0, `acks` = 0.
3. Der Block entsteht im Speicher und geht mit dem nächsten Speichern zusammen mit dem Spielstand auf die Platte
   (A2). Stürzt das Spiel vorher ab, lädt der alte Stand ohne Block und die Übernahme läuft noch einmal aus dem alten
   Stand: Summe bleibt `K`.
4. Ihr bisheriges Gold (der Spiegel des gemeinsamen Beutels in ihrem Gast-Stand) wird **nie** übernommen, sonst
   entstünde die Kasse zweimal. Vorgabe an S50: Die Migration ihrer Figur trägt kein Gold.
5. Vorher sichert der Host seinen Stand in einen Slot (Rückweg von S30).

**Rückweg** (Lobby-Regel `money: shared`, bis 1.0.0 erhalten, Laborfall GE7): Beutel des Hosts =
Beutel des Hosts + alle Beutel im Block + Bank; Block bleibt mit `mode: "shared"` und Nullwerten stehen; danach gilt
der heutige gemeinsame Beutel. Erneutes Trennen: dieselbe Übernahme wie oben.

**Verhalten im Überblick**

| Lage | Verhalten |
|---|---|
| Solo-Stand, Rolle `off` | Abfangpunkt reicht durch; Spiel unverändert |
| Host spielt seinen Co-op-Stand ohne sie | Zuordnung gilt weiter (Versand in die Bank); er hebt bei Bedarf ab; ihr Beutel ruht |
| Joinerin getrennt | ihre Buchungen sammeln sich im Strom und gehen beim Wiederbeitritt raus; der Host bucht jede Nummer einmal; Bank-Zeilen gesperrt |
| Joinerin stürzt ab | unquittierte Buchungen verfallen; ihr Beutel steht beim Host auf dem letzten quittierten Stand. Restrisiko: Ein Kauf kurz vor dem Absturz ist bezahlt, der Gegenstand fehlt, wenn ihr Figurenpaket älter ist (A4; S49 kann das Fenster klein halten) |
| Host lädt neu | beide springen auf den gespeicherten Stand (Beutel, Bank, `acks` aus demselben Speichern); ihr Abgleich beim Beitritt wie heute |
| Host-Stand ohne Mod geladen (I5) | lädt; Host hat seinen Beutel, Bank und ihr Beutel ruhen in der Beidatei |
| Host-Stand aus 5.x | Übernahme beim ersten Laden mit 1.0 |
| ihr alter Gast-Stand | ihr Gold darin zählt nicht (Übernahme Punkt 4) |
| Partner mit 5.x | gemischte Versionen sind nicht vorgesehen; die Versionsprüfung beim Beitritt lehnt ab |

## 7. Laborfälle

Für jeden Fall gilt zusätzlich die Summenregel: Beutel `a` + Beutel `b` + Bank ändert sich genau um die Beträge, die
das Spiel gebucht hat, nicht durch Trennen, Weltkopie oder Wiederbeitritt. Werkzeuge: `tools/lab.sh`,
`tools/mmapi.py` mit `mp_lab_where`, `mp_lab_bin_add`, `mp_lab_animal_buy`; S30 ergänzt `mp_lab_money` (Beutel, Bank,
Strom, Abweichungen). `a` ist Host, `b` Joinerin. Rot vor dem Bau: GE1 bis GE8 in S30, GB1 bis GB9 in S31.

### S30 – Beutel (GE)

| Fall | Schritte | Erwartet |
|---|---|---|
| GE0 Quellen | `b`: Laden, Tierkauf, Münze, Geldbeutel, Herstellen mit Gold; `a`: Tagesende mit Kiste, Questbelohnung. Log des Hakens lesen | jede Buchung trägt die Quelle aus 2.1, keine `other` |
| GE1 Kauf | Beutel `a` = `b` = 1000; `b` kauft im Laden für 300 | `b` 700, `a` 1000, Bank gleich; Host-Block für `b` 700 |
| GE2 Übernahme | 5.x-Stand mit Kasse K laden (`a`), speichern, neu laden, `b` tritt bei, trennt, tritt wieder bei; zweiter Lauf: Absturz von `a` vor dem ersten Speichern | Bank K, Beutel 0/0, genau einmal; nach dem Absturz wieder Bank K aus dem alten Stand |
| GE3 Versand | Kiste mit Wert V, beide schlafen (Muster T6) | Bank +V genau einmal, Beutel gleich |
| GE4 Questgold | `b` gibt eine Etappe mit Belohnung R ab; zweiter Lauf: beide geben dieselbe Etappe gleichzeitig ab | Bank +R genau einmal; Goldkosten der Etappe nur einmal bezahlt (`qown`) |
| GE5 gleichzeitige Käufe | Beutel 500/500, beide kaufen im selben Takt für 400 | 100/100, keine Schulden, Bank gleich |
| GE6 Funde und Tiere | `b` hebt eine Münze x auf, bestimmt ein Fundstück y, verkauft ein Tier z; dieselbe Münze von beiden gleichzeitig aufgehoben | `b` +x+y, Bank +z; Münze nur einmal |
| GE7 Rückweg | Beutel 100/200, Bank 300; `money: shared`; danach wieder `split` | gemeinsamer Beutel 600; nach dem Trennen Bank 600, Beutel 0/0 |
| GE8 Trennen und Absturz | `b` kauft für 50, Verbindung bricht vor der Quittung, Wiederbeitritt; zweiter Lauf: `b` stürzt vor der Quittung ab; dritter: temporären Stand von `b` löschen, beitreten | einmal gebucht; nach Absturz Stand des Hosts, keine Abweichung gezählt; Beutel kommt vom Host |
| GE9 ohne Mod | Host-Stand nach GE1 ohne Mod laden | lädt, Gold = Beutel des Hosts |
| GE10 solo | Solo-Stand, Kiste mit Wert V | Gold +V wie im unveränderten Spiel |
| GE11 Szene | gemeinsame Szene mit T2-Gold G | Bank +G einmal; Beutel von `b` unverändert |

Regression: F4-Fall des 4.7 (zwei Käufe gleichzeitig), Tagesende, Quest-Abschluss mit Goldbelohnung, Tierverkauf,
TESTS.md „T1 Buy once“ und „T6 Double gold“ (Erwartung dort auf Bank umstellen).

### S31 – Bank (GB)

| Fall | Schritte | Erwartet |
|---|---|---|
| GB1 Einzahlen | `b` zahlt 200 ein | Bank +200 bei `a` und `b`, Beutel `b` −200 erst nach der Quittung |
| GB2 Abheben über Stand | Bank 100, `b` hebt 150 ab | abgelehnt mit Hinweis, nichts gebucht |
| GB3 Trennen in der Buchung | `b` zahlt ein, Verbindung bricht vor der Quittung, Wiederbeitritt | genau einmal gebucht |
| GB4 beide heben ab | Bank 100, `a` und `b` heben im selben Takt je 80 ab | einer bekommt 80, der andere wird abgelehnt; Bank 20 |
| GB5 Überweisen | `a` → `b` 50, dann `b` → `a` 20 | Beutel entsprechend, Bank gleich; ohne Partner gesperrt |
| GB6 Geldbeutel | `b` benutzt einen Geldbeutel, wählt „In die Bank“; zweiter Lauf „Behalten“; dritter: Popup schließen | Bank +x bzw. Beutel +x; Schließen = Behalten |
| GB7 Host allein | `a` ohne Partner: Einzahlen, Abheben | geht; Überweisen gesperrt |
| GB8 alter Stand | 5.x-Stand ohne Block | nach der Übernahme Bank = Kasse, Bedienung mit Gamepad durchspielbar |
| GB9 Reihenfolge | Beutel `b` 100, `b` kauft für 80 und zahlt sofort 100 ein | Einzahlung abgelehnt (Kauf zuerst gebucht), Beutel 20 |

## 8. Vorlage Nutzer: Tor E1 im Einzelnen

Richtung (b) ist autonom übernommen. Offen sind die Einzelheiten. Antwort in einer Zeile genügt, zum Beispiel
„E1 wie empfohlen“ oder „E1 wie empfohlen, aber 2 (ii)“.

| # | Frage | Optionen | Empfehlung |
|---|---|---|---|
| 1 | Richtung bestätigen | (a) Versand hälftig, Questgold an den Abgebenden; (b) Versand und Questgold in die Bank; (c) alles privat | **(b)**: Es gibt eine Versandkiste und nur der Host verkauft; eine gerechte Zuordnung je Gegenstand gibt es nicht |
| 2 | Womit prüft der Laden „Geld reicht“? | (i) nur eigener Beutel, vor großen Käufen abheben; (ii) Beutel plus Bank, der Rest wird automatisch aus der Bank genommen | **(i)**. (ii) müsste alle Lesestellen umbiegen, die Anzeigen widersprächen sich, und gleichzeitige Käufe gegen die Bank brauchen wieder Schulden. Folge von (i): bei (b) liegt fast alles Geld in der Bank, also vor dem Einkauf abheben |
| 3 | Zuordnung der Einnahmen | Bank: Versand, Questgold, Tierverkauf, Gold aus Gesprächen und Szenen. Eigener Beutel: Münzen, Fundstücke, Geldbeutel (mit Angebot einzuzahlen) | **so** |
| 4 | Gemeinsame Anschaffungen (Hausausbau, Hof-Erweiterung) | aus dem eigenen Beutel wie jeder Kauf; oder direkt aus der Bank | **eigener Beutel**: eine Regel für alle Käufe; direkt aus der Bank hieße, nur für diese drei Stellen den Prüfbetrag umzubiegen |
| 5 | Heutige Kasse | (b) alles in die Bank, beide Beutel 0; (a) hälftig in die Beutel | **alles in die Bank**. Folge: Das Geld liegt danach in der Beidatei des Host-Stands; ohne sie ist es weg (Sicherung nach E14) |
| 6 | Neuer Co-op-Stand | Startgold für beide Beutel; oder nur der Host | **beide**, wie ein neues Solo-Spiel |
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
