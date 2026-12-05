# Plan: Heirat zwischen euch beiden

## Kurz gesagt (für euch beide)

Ziel: Ihr könnt einander heiraten wie eine Figur im Spiel. Erst fragen, dann Ring, dann Ja, dann Hochzeit, danach verheiratet sein. Nichts davon darf euren Einzelspiel-Stand oder eine Beziehung zu einer Spielfigur (NPC) anfassen.

**Empfehlung:** Ein eigener „Beziehungsstand“ im Mod (Nichts / Zusammen / Verlobt / Verheiratet), getrennt von allem, was das Spiel für NPCs führt. Ich würde alles in einem Zug bauen, etwa 25–32 Stunden Arbeit (Schätzung, nicht belegt). Danach seht ihr Folgendes:

1. **„Ask Out“ am Partner.** Eine Hand frei, auf den Partner zielen, Taste „Wurf“. Er oder sie bekommt ein Ja/Nein-Fenster. Bei Ja seid ihr „Dating“, und beide bekommen die Rezeptrolle für den Verlobungsring.
2. **Ring herstellen, dann „Discuss“.** Mit dem Ring in der Hand erscheint am Partner „Discuss“, wie bei einer Spielfigur. Der Partner antwortet mit Ja/Nein. Bei Ja wählt der Fragende im Kalender den Hochzeitstag (5 bis 14 Tage später, gleiche Sperrtage wie im Spiel). Der Ring ist weg.
3. **Am Hochzeitstag** erscheint morgens „Today is your wedding day“. Sobald ihr beide nebeneinander steht, fragt ein Fenster jeden von euch „I do“. Bei zweimal Ja küsst ihr euch, es gibt Herzen und „You and {} are married!“. Hat einer am Tag keine Zeit, wartet die Zeremonie auf den nächsten gemeinsamen Moment.
4. **Danach:** Eure Zeile im Co-op-Reiter heißt „Married to {}“, jeden Morgen gibt es einen Gruß, das Doppelbett und der Kuss funktionieren schon heute (siehe Punkt 5).
5. **NPC-Beziehungen bleiben unverändert.** Wer in seinem Spielstand mit einer Figur zusammen ist, bleibt es. Nur Verlobung und Ehe mit einer Figur sperren den Antrag an den Partner (und umgekehrt).

**Was nicht geht:** Die echte Hochzeitsszene des Spiels mit Dorfbewohnern. Sie ist fest an eine Figur gebunden und würde bei euch Juniper heiraten. Auch eine Zeile im Journal und ein Kalenderzeichen gehen nicht. Details am Ende.

---

## Abhängigkeiten zu laufender Arbeit

| Laufende Arbeit | Berührt |
|---|---|
| Wohnen / Haus (parallel gebaut) | nichts direkt; das Doppelbett (`MpDay.gml:168`) bleibt, wie es ist |
| Koop-Intro im Gleichschritt (`feat/intro`, PLAN-INTRO-COOP.md) | Punkt 4 nutzt dasselbe „Waiting for {}...“ und die Wartezeit-Regel; kein Szenen-Hold nötig |
| Mehrspieler wie eingebaut (PLAN-NATIVE.md) | Punkt 5 setzt eine Zeile in den Co-op-Reiter, den dort Punkt 4 umbaut. Zuerst dieser Plan, dann die Zeile |
| Villagers-Labortest T4/T6 (`tests/lab/TESTS.md:180,188`) | Heirat des Gasts mit einer Figur; dieser Plan baut nichts davon, sondern sperrt nur den Antrag (Punkt 1) |

---

## Entscheidungen (05.12.2026)

- **Eigener Stand, nie die Spiel-Heirat.**
  - Das Spiel kennt Beziehungen nur als Figur-Zustand `<npc>_status` (`Npc.gml:463-478, 613-636`). `process_proposal` bricht dazu andere Beziehungen ab (`AriUtils.gml:623-667`).
  - Die Hochzeitsszene heiratet `ARI.fiance() ?? NpcId.Juniper` (`Mist.gml:1012-1016`). Ohne Figur wäre das Juniper.
  - Der Mod ruft deshalb weder `process_proposal` noch `request_scene("wedding")` noch `<npc>_status` auf.
- **Ablage des Stands: zwei geteilte Welt-Fakten.** `mp_bond` (Text: `dating`, `engaged`, `married`) und `mp_wed_date` (Tageszahl). Sie laufen schon über `p_fc` zum Partner (`MpProgress.gml:441-446, 466-494`), werden im Spielstand mitgespeichert (`SaveGame.gml:74`, `T2r.gml:427-437`) und sind ohne den Mod harmlos. **Unbelegt:** ob `t2_write_world_fact` einen nie deklarierten Namen annimmt. Lässt es das nicht zu, liegt der Stand je Spieler in `ARI.quest_artifacts` (gespeichert, `SaveGame.gml:139`, `Ari.gml:903`), und beide schreiben ihn im selben Schritt.
- **Nicht `ARI.wedding_date` benutzen.** Das Feld würde Kalender-Markierung, Wetter und Dorfgespräche mitliefern (`CalendarMenu.gml:229`, `Weather.gml:63`, `T2r.gml:113-122`). Aber ein Spielstand ohne den Mod würde am Tag Juniper heiraten (`AriUtils.gml:85-87`). Das riskiert Spielstände, also nein.
- **Ein Band je Spielstand.** Antrag nur, wenn weder `ARI.fiance()` noch `ARI.spouse()` gesetzt sind. Dating-Figuren stören nicht und werden nicht „abgebrochen“. Das Spiel bricht sie ab (`AriUtils.gml:626-635`), aber das ist genau die Statusänderung, die wir vermeiden.
- **Ein Dating-Schritt „Ask Out“ ist drin.** Das Spiel kennt kein Fragen von Hand, nur Herzereignisse (8 Herzen setzen „dating“). Eine kleine Frage mit Ja/Nein fügt sich dort ein, wo das Spiel „Dating“ vor „Verlobt“ setzt, und liefert dem Ring ein Rezept: Die Rolle `EngagementRingRecipeScroll` kommt sonst nur aus der Figur-Szene `engagement_tutorial` (`TestSuite.gml:5117-5128`).
- **Der Ring ist der echte Preis.** Rezept: Drachenkern, 2 Diamanten, 4 Mistril, 4 Gold, Schmieden Stufe 30 (`assets/fiddle/items/other/misc.toml:951-972`). Der Mod ändert nichts daran.
- **Ring-Verbrauch genau einmal.** Wir nehmen am Fragenden eine Einheit aus der Hand (`ARI.inventory.slot(ARI.held_item_index).pop()`, wie `MpPartner.gml:21`). `remove_item_from_world` (`AriUtils.gml:641`) nicht, weil es alles in der Welt entfernt. Das Rezept wird wie im Spiel wieder gesperrt (`AriUtils.gml:642`).
- **Hochzeitszeremonie selbst gebaut, nicht die Spielszene.** Zwei Fenster, Kuss, Herzen, Hinweis. Kein Tagesende, kein Fest, keine Dorfbewohner.
- **Kalender wie das Spiel.** Der Fragende wählt den Tag im Kalender des Spiels (`spawn_calendar_ui`, `AriUtils.gml:649-669`) mit dem Spiel-Filter `date_eligible_for_wedding` (`AriUtils.gml:584-621`). Dessen letzte Bedingung prüft `ARI.proposal_date + 5…14 Tage` (`:616`). Das Feld wird nur dort gelesen. Wir setzen es für den Aufruf auf heute und danach zurück.
- **Kein Scheidungsweg im Spiel** (das Spiel hat auch keinen). Ein Zurücksetzen gibt es nur über den Dev-Befehl in Punkt 6.
- **Ereignisse ohne `p_`-Vorsatz** (`mpa`, `mpr`, `mpp`, `mpd`, `mpw`). `p_` wird vor dem ersten Abbild verworfen (`MpProgress.gml:885`). Das Muster entspricht `mpg`/`mpk` mit `to:` (`MpPartner.gml:22, 38, 61`).
- **Antwort-Fenster nur im Ruhezustand.** Ein Fenster erscheint erst, wenn kein Menü und keine Szene läuft (Wartegrenze 600 Bilder wie `MP_SCENE_GO_FRAMES`, `MpIntro.gml:12`). Keine Antwort in 60 Sekunden zählt als „Nein“, der Fragende sieht „{} didn't answer.“

## Entscheidungen (06.12.2026, Welle 2)

Die offenen Fragen 1 bis 3 sind damit entschieden (Stand der Fragen unten).

1. **Die Zeremonie fühlt sich wie das Spiel an.** Ablauf: Bildschirm blendet ab (`SCREEN_FADER.fade_out`, 30 Bilder wie `FADE_SPEED_TRANSITION`), im Schwarzen stellt sich der Host neben den Partner und die Hochzeitsmusik (`Music/Events/Joined Light`, wie `wedding.mist:1085`) setzt ein, Einblenden, Kuss im Spielzustand `Kissing` (eigene Teilchen, Ton, Herzen), die Musik läuft noch etwa 5 Sekunden, dann Ausblenden der Musik und alles zurück. Beide Bildschirme laufen zusammen: Jede Seite meldet „bereit“ (`mps`), der Host küsst erst dann und schickt `mpk`.
   - **Immer zurück:** `mp_mar_show_end` gibt Einblendung, eingefrorene Figur und Musik zurück. Es läuft bei jedem Ausgang: Zeitgrenze (25 s insgesamt), Partner weg (1,5 s), Szene, Reise, Tagesende oder pausierendes Menü, Rolle „off“ und Verbindungsabbruch (ohne Überblendung). Endet die Schau, während Reise, Szene oder Tagesende den Bildschirm besitzen, bleibt die Rückgabe in `global.mp_mar_restore` und läuft in `mp_mar_restore_tick`, sobald das Spiel frei ist (nie unter einer Überblendung des Spiels). Die Zeremonie startet nicht, solange die Joinerin eine Welt erwartet (`mp_world_apply_pending`); nach 3 s Rückfall auf Kuss oder Herz.
   - **Weggelassen:** Kamera (folgt `obj_ari`, der Partner steht daneben), echte Hochzeitsszene (heiratet sonst Juniper), Tagesende, Fest, Dorfbewohner. Der Host wird nur versetzt, wo der Wegfinder des Spiels einen Weg findet.
2. **Tagesgeschenk.** Das Spiel kennt kein tägliches Ehepartner-Geschenk, nur Herzen bei den täglichen Sätzen und Getränke oder Süßes zum Jahrestag (`anniversary.c.toml`). Der Mod nimmt dieses Getränke- und Süßes-Becken (9 Gegenstände). Je Spieler einmal pro Tag, nur verheiratet und verbunden. Der Tag steht im Band-Eintrag (`gd`), ein Neustart am selben Tag schickt nichts doppelt. Der Partner bekommt das Geschenk über das bestehende `mpg` mit Kennzeichen `dg` und den Hinweis „{} left something for you.“; ohne Ehe wird ein `dg`-Geschenk verworfen.
3. **Die Ehe ist dauerhaft.** Kein Trennen für Spieler. Nur der Labor-Befehl `mp_lab_bond_reset` setzt zurück (hebt den Zähler `v` stark an, damit der Partner den alten Stand nicht zurückspielt).
4. **Zeitablauf verschiebt die Hochzeit nicht um einen Tag.** Keine Antwort in 60 Sekunden oder „busy“ (der andere hat ein Menü offen, das zählt nicht als Nein): Nach 90 Sekunden (`MP_MAR_RETRY_FRAMES`) wird am selben Tag erneut gefragt. Ein ausdrückliches „Not yet“ gilt weiter bis zum nächsten Tag.
5. **Das Band gehört dem Partner.** Ein Eintrag gilt für den Figurennamen des Partners (`pn`) plus die Kennung des Host-Spielstands (`Game.unique_identifier`, `wid`). Ein Stand mit anderem Namen oder anderer Kennung wird ignoriert und nie überschrieben; ein Host ohne `wid`/`mpn` (älterer Mod) gleicht nichts ab. Der Stand aus Welle 1 (ohne Schlüssel) wird nicht übernommen.
6. **Doppelter Toast.** „You and {} are married!“ erscheint einmal: beim Kuss, spätestens am Ende der Zeremonie, nie wieder durch einen abweichenden Zähler. Der Ersatzname am Satzanfang wird groß geschrieben.

---

## Bauen

Neue Datei `mod/gml/MpMarriage.gml` (unter 400 Zeilen). Anpassungen an `obj_mp_ghost.gml`, `MpPartner.gml`, `MpMenu.gml`, `MpDay.gml`, `eng.toml`. Die Reihenfolge ist zugleich die Bau-Reihenfolge.

### 1. Grundlage: Stand, Ereignisse, Sperren
- **Was ihr seht:** nichts allein; ohne diesen Punkt gibt es keinen der folgenden.
- **Heute:**
  - Romantik am Partner heißt „Give Item“ und „Kiss“ am Geist (`obj_mp_ghost.gml:51-57`), beides über `mpg`/`mpk` (`MpPartner.gml:59-84`).
  - Den Partner „wach und verbunden“ prüft `mp_partner_awake` (`MpPartner.gml:8-11`).
  - Welt-Fakten werden außer den persönlichen (`MpProgress.gml:79-90`) automatisch geteilt.
- **Bauen:**
  - `mp_bond()` und `mp_wed_date()` lesen über `T2R.read` (`T2r.gml:427-437`), schreiben nur über eine Funktion `mp_bond_set(stand, datum)`, die lokal schreibt **und** ein Ereignis `mpb` an den Partner schickt, damit beide im selben Schritt übereinstimmen, auch falls `p_fc` hängt.
  - `mp_marriage_can_ask()`: kein `ARI.fiance()`, kein `ARI.spouse()`, Stand `none` (Ask Out) bzw. `dating` (Antrag), Partner wach und sichtbar.
  - Den Ring von „Give Item“ ausschließen (`mp_partner_can_give`, `MpPartner.gml:13-17`), damit er nicht verschenkt wird. **Unbelegt:** ob `giftable` beim Ring wahr ist (die Item-Daten nennen es nicht); ein Test klärt das.
  - Antwort-Fenster als Hilfsfunktion `mp_marriage_ask(text, ja_fn, nein_fn)` mit dem Spiel-Fenster `popup_creator("misc_local/confirmation", ...)` und den Spiel-Knöpfen „Yes“/„No“ (`AriUtils.gml:652-668`, Text aus `misc_local.toml:151-152`).
  - Doppel-Antrag gleichzeitig: Wer später antwortet, bekommt „already together“, der Ring wird nur beim Fragenden verbraucht, sobald seine Antwort `ja` und der Stand noch nicht `engaged` ist.
- **Aufwand:** 4–5 h.
- **Risiko:** Gering bis mittel. **Unbelegt:** ob der Fakt-Name ankommt (siehe Entscheidungen), ob `popup_creator` mitten im Spiel ohne Szene aufgehen darf.

### 2. „Ask Out“ (Dating)
- **Was ihr seht:**
  - Mit leerer Hand erscheint am Partner „Ask Out“.
  - Der Partner liest „{} would like to start dating you.“ mit Yes/No.
  - Bei Ja: „You and {} are dating now.“ und beide bekommen die Rezeptrolle. Beim ersten Benutzen erscheint das Spiel-Fenster, das das Rezept freischaltet.
- **Heute:** Es gibt nichts Entsprechendes. Der Wurf-Knopf am Geist heißt „Give Item“ nur mit Gegenstand in der Hand (`obj_mp_ghost.gml:51-53`); mit leerer Hand ist er frei. **Unbelegt:** ob das Spiel mit leerer Hand dort schon etwas tut.
- **Bauen:**
  - Dritte `register_interaction(InputId.Throw, "…ask_out", …)` mit Bedingung „Hand leer“ und `mp_marriage_can_ask()`. Das Muster steht in `par_NPC.gml:1203-1232` (zwei Wurf-Aktionen mit verschiedenen Bedingungen am selben Objekt).
  - Ereignisse `mpa` (Frage) und `mpr` (Antwort, `ja`/`nein`), beide mit `to:`.
  - Bei `ja`: Stand `dating` setzen, jeder gibt sich selbst eine Rolle (`ARI.give_item(ItemId.EngagementRingRecipeScroll, 1)`), niemand gibt sie dem anderen: Es ist ein persönlicher Gegenstand, also zählt er je Seite einmal.
- **Aufwand:** 3–4 h.
- **Risiko:** Gering. Wer die Rolle schon hat (NPC-Weg), bekommt keine zweite: vorher `ARI.recipe_unlocks[ItemId.EngagementRing]` und Inventar prüfen. **Unbelegt:** wie das Inventar nach einer Rolle fragt; ein Test.

### 3. Antrag und Hochzeitstag wählen
- **Was ihr seht:**
  - Ring in der Hand: Am Partner erscheint „Discuss“ (Spieltext, `misc_local.toml:594`).
  - Der Partner sieht „{} asks: Will you marry me?“ mit Yes/No.
  - Bei Ja: Kalender „Select Your Wedding Day“ nur beim Fragenden, dann das Spielfenster „Are you sure you want to select … for your wedding day?“. Danach bei beiden: „Your wedding is on {}.“ Der Ring ist weg.
- **Heute:**
  - Der Antrag an Figuren: Wurf mit Ring, ab 10 Herzen und „dating“, nur ohne Verlobte und Ehepartner (`par_NPC.gml:1203-1232`).
  - Bei Ja öffnet `process_proposal` den Kalender und setzt `ARI.wedding_date` (`AriUtils.gml:644-669`).
- **Bauen:**
  - Vierte Wurf-Aktion am Geist, Bedingung: Hand hält `ItemId.EngagementRing`, Stand `dating`, `mp_marriage_can_ask()`.
  - Ablauf: `mpp` (Frage) → Antwort `mpr` → bei Ja zieht der Fragende **eine** Einheit aus der Hand ab, setzt Stand `engaged`, sperrt das Rezept (`ARI.recipe_unlocks[ItemId.EngagementRing] = false`), öffnet den Kalender → `mpd` mit dem Tag → beide schreiben `mp_wed_date`.
  - Kalender mit dem Spiel-Filter, `ARI.proposal_date` nur für den Aufruf auf heute setzen und zurücksetzen (siehe Entscheidungen). Abbruch im Kalender: Der Stand bleibt `engaged` ohne Datum, der Fragende kann den Kalender über „Discuss“ erneut öffnen (Ring dann nicht nochmals verbrauchen).
  - Der Partnergeburtstag ist **nicht** gesperrt (der Filter kennt nur den eigenen, `AriUtils.gml:611-613`). Entweder weglassen oder in den Filter einwickeln.
- **Aufwand:** 5–7 h.
- **Risiko:** Mittel.
  - Der Ring kann schon einmal verbraucht, der Antrag aber unterbrochen sein (Verbindung weg zwischen Ja und Datum). Deshalb den Ring erst nach dem Datum abziehen, nicht vor der Antwort.
  - **Unbelegt:** ob `spawn_calendar_ui` ohne `ARI.wedding_date` im Mod-Kontext sauber öffnet; Labortest nötig.

### 4. Hochzeit
- **Was ihr seht:**
  - Am Tag selbst morgens „Today is your wedding day! Meet {}.“
  - Stehen beide nahe beieinander, sieht jeder „{} and you. Ready to say “I do”?“ mit „I do“ / „Not yet“.
  - Bei zwei Ja: Kuss, Herzen, „You and {} are married!“.
  - Ein „Not yet“ oder ein verpasster Tag schiebt es nur auf: Die Frage kommt wieder, sobald ihr wieder nahe beieinander steht, höchstens einmal pro Tag.
- **Heute:**
  - Das Spiel bucht die Hochzeit für den Morgen (`AriUtils.gml:85-87`), mit Kleidung, Torte und Dorffest (`Std.gml:1033-1044, 2249-2330`, `setup_room.gml:493-546`) und baut sie aus Figuren auf (`assets/mist_scripts/heart_events/wedding.mist`, 6662 Zeilen). Das ist für Figuren gemacht und lässt sich nicht für zwei Spieler benutzen.
  - Der Kuss steht schon: `mp_partner_start_kiss` (`MpPartner.gml:43-56`).
- **Bauen:**
  - Takt: alle 30 Bilder prüfen, nur wenn Stand `engaged` ist und der Tag erreicht oder überschritten ist (`CALENDAR.time >= mp_wed_date()`), kein Menü, `obj_ari` im Zustand `Default`, Partner wach, am selben Ort (`location_id`) und höchstens 96 px entfernt. Gleiche Prüfreihenfolge wie `mp_scene_gate` (`MpIntro.gml:78-92`).
  - Der Host fährt, der Gast folgt: Der Host schickt `mpw`, beide fragen „I do“, beide schicken `mpr`. Nach zwei Ja setzt jeder `married` und startet den Kuss.
  - Morgens einmal den Hinweis „Today is your wedding day!“ als Info-Meldung (`create_notification` wie `MpPartner.gml:66`).
- **Aufwand:** 7–10 h. Mit Abblenden, Musik und Kamera (Spiel-Funktionen, nicht untersucht, **unbelegt**) eher 12–15 h.
- **Risiko:** Mittel bis hoch.
  - Ein Fenster, während der Partner im Menü steckt, bleibt offen. Darum Wartegrenze und Ersatz „nein“.
  - Spielt einer solo weiter (Rolle off), bleibt der Stand `engaged` bis zur nächsten gemeinsamen Sitzung.
  - Ring und Rezept sind schon gesperrt. Die Ehe wird erst mit der Zeremonie gesetzt, nicht mit dem Datum.

### 5. Danach: verheiratet sein
- **Was ihr seht:**
  - Im Co-op-Reiter die Zeile „Partner“ mit „Married to {}“, „Engaged to {} (wedding {})“, „Dating {}“ oder „Not together“.
  - Jeden Morgen, sobald ihr beide wach seid, kommt ein kleiner Gruß („Good morning, {}.“) mit Herz über dem Kopf.
  - Das Doppelbett und der Kuss gehen wie bisher.
- **Heute:**
  - Doppelbett: `mp_bed_side_tick` (`MpDay.gml:168`) rückt die Schläfer, weil das Spiel das nur für `ARI.has_spouse()` täte. Läuft unabhängig vom Stand, also nichts zu tun.
  - Reiter: `deulo_mp_status_row` und `deulo_mp_open_category` (`MpMenu.gml:593-616`).
  - Herz über dem Kopf: `bark_emitter.emit(BarkId.Heart, BarkType.Speech)` (`MpPartner.gml:23, 76`).
- **Bauen:**
  - Eine Zeile unter der Statuszeile (`MpMenu.gml:610`), Text aus dem Stand, `ANCHOR.text` mit `set_think_callback` wie `MpMenu.gml:603`.
  - Morgengruß: im Morgen-Schritt von `MpDay.gml` (Abbild-Übernahme, Zeile um 155-163) einmal pro Tag, nur bei `married` und wachem Partner.
- **Aufwand:** 2–3 h.
- **Risiko:** Gering. Ein täglicher Gegenstand (wie bei Figuren-Ehepartnern) ist **nicht** drin, siehe „Offene Fragen“.

### 6. Tests und Rücksetzen
- **Labor (`tests/lab/TESTS.md`, neue Fälle M1–M7):**
  - M1: Ask Out Ja/Nein/keine Antwort. M2: Antrag mit Ring, Ring genau einmal weg, Rezept wieder gesperrt.
  - M3: Datum im Kalender (Sperrtage, 5–14 Tage). M4: Hochzeitstag mit beiden anwesend, mit einem fehlend, mit „Not yet“.
  - M5: Spielstand nach der Ehe speichern und **ohne den Mod** laden: kein Juniper, keine Statusänderung.
  - M6: Gast ist mit einer Figur zusammen oder verlobt: Antrag gesperrt, Figur-Status unverändert. M7: Solo spielen: nichts sichtbar, keine neue Taste, kein Fakt.
- **Rücksetzen:** ein Befehl im Labor-Menü (`MpLab.gml`), der `mp_bond` auf `none` setzt; keine Spieler-Schaltfläche.
- **Aufwand:** 4 h. **Risiko:** Gering.

**Summe:** etwa 25–32 h ohne Abblenden und Musik. Alles darf in einem Zweig `feat/marry` bleiben.

---

## Was nicht geht, und warum

- **Die echte Hochzeitsszene mit Dorfbewohnern.** Sie ist an `ARI.fiance()` gebunden und fällt ohne Figur auf Juniper zurück (`Mist.gml:1012-1016`). Teile je Figur (`wedding_<npc>.c.toml`) kennen keinen Spieler. `.mist` und `t2` lassen sich mit MOMI vielleicht nicht ausliefern (**unbelegt**, nicht geprüft). Der Aufbau (`evaluate_wedding_actors`, `Std.gml:2249-2330`) hängt an Figuren.
- **Eine Zeile oder ein Zeichen im Journal.** `RelationshipsMenu.gml:16-23` listet Figuren. Eine Spielerzeile geht nur mit einem Eingriff in den Menü-Code.
- **Ein Hochzeitszeichen im Kalender oder am Tagesende.** `CalendarMenu.gml:229` und `EodMenu.gml:700` lesen `ARI.wedding_date`, und das wollen wir nicht setzen. Ersatz: Hinweise im Co-op-Reiter und am Morgen.
- **Besseres Wetter am Hochzeitstag** (`Weather.gml:63`), aus demselben Grund.
- **Kinder und Familienereignisse.** Das Spiel hängt `pending_child` an die Ehe mit einer Figur (`Mist.gml:935-940`, `report_children_facts` in `T2r.gml:109`). Nicht untersucht, nicht geplant.

---

## Textvorschläge (Englisch wie im Spiel, `{}` = Name, Schlüssel in `eng.toml`)

| Schlüssel | Text |
|---|---|
| `ask_out` | Ask Out |
| `ask_out_q` | {} would like to start dating you. |
| `dating_now` | You and {} are dating now. |
| `dating_no` | {} isn't ready yet. |
| `no_answer` | {} didn't answer. |
| `propose_q` | {} asks: Will you marry me? |
| `engaged_now` | You and {} are engaged! |
| `wedding_on` | Your wedding is on {}. |
| `wedding_today` | Today is your wedding day! Meet {}. |
| `vow_q` | {} and you. Ready to say "I do"? |
| `vow_yes` / `vow_no` | I do / Not yet |
| `married_now` | You and {} are married! |
| `row_bond` | Partner |
| `bond_none` | Not together |
| `bond_dating` | Dating {} |
| `bond_engaged` | Engaged to {} (wedding {}) |
| `bond_married` | Married to {} |
| `morning_greet` | Good morning, {}. |
| aus dem Spiel übernommen | `misc_local/propose` („Discuss“), `misc_local/yes`, `misc_local/no`, `misc_local/select_your_wedding_day`, `misc_local/wedding_date_confirmation` |

Hinweis zu den Texten: Kurz, Spielersprache, keine Emojis. Der Name steht vorn, damit lange Namen die Aussage nicht abschneiden. Keine neuen Farben, Schriften oder Symbole: Es kommen nur Spiel-Fenster, Spiel-Kalender, Info-Meldungen und Herzen zum Einsatz.

---

## Offene Fragen (echte Entweder-oder)

Alle drei am 06.12.2026 entschieden, siehe „Entscheidungen (06.12.2026, Welle 2)“:
1. Täglicher Gegenstand: ja (Becken der Jahrestagssätze). 2. Trennen: nein. 3. Zeremonie: mit Abblenden, Musik und Position (ohne Kamera).

---

Übersprungen: Nichts gebaut, nichts gestartet (nur Lesen von Spiel-Skripten und Mod). Nicht geprüft: ob `t2_write_world_fact` einen eigenen Namen annimmt, ob der Ring `giftable` ist, ob die Wurf-Taste mit leerer Hand frei ist, ob MOMI `.mist`/`t2` ausliefert, ob `popup_creator` und `spawn_calendar_ui` ohne Figur-Szene sauber laufen, was `remove_item_from_world` genau entfernt. Risiken: ein halber Antrag (Verbindung weg zwischen Ja und Datum), der Partnergeburtstag fehlt im Kalender-Filter, ein auf Vorrat gebauter zweiter Ring erlaubt weiter einen Figur-Antrag, Gast-Spielstand mit eigener Figur-Verlobung sperrt nur den Antrag an den Partner.
