# Labortests (Mehrspieler-Mod)

Ausführen mit `tools/lab-up.sh` (beide Spiele, Rollen, Relays), Aufrufe über `tools/mmapi.py <a|b> <fn> [args]`
und die Spielkonsole `tools/lab.sh cmd <a|b> "<zeile>"`. a = Host, b = Joinerin. Hilfsfunktionen: `mod/gml/MpLab.gml`.

## Tagesende und Boden (05.12.2026)

### Beide schlafen
- Schritte: Host schläft zuerst (Bett, `e`, `e`). Auf seinem Tagesende-Bild steht „Waiting for <Name von b>...“ (Zweig feat/presence; vorher „Waiting...“) und `e` tut nichts. Ihre Uhr läuft weiter (`clk` in ihrer out.json steigt, springt nicht auf 2:00). Dann sie: `lab.sh cmd b "clock jump 25 55"`, sie wird um 2:00 ohnmächtig.
- Erwartet: Sein Knopf wird wieder „Next Day“. Beide `e`: beide gleicher `cal`, keine Laufzeitfehler, sie übernimmt seine Welt.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Host schläft zuerst, Joinerin wartet, beide Next Day; Gold 650 -> 660 bei beiden genau einmal (Versandkiste), `cal` gleich, Bodenstapel bei beiden gleich, keine Laufzeitfehler.

### Versandkiste zahlt einmal
- Schritte: beide auf der Farm, `mmapi.py b mp_lab_find_chest 40` (Versandkiste), `mp_lab_chest_set <cx> <cy> 0 basic_wood 5` auf b, auf a mit `mp_lab_chest_get` prüfen. Dann `lab.sh cmd a "clock jump 25 50"`, beide ohnmächtig, beide Next Day.
- Erwartet: Gold bei beiden 50 + 10 (Holz 2 je Stück), nicht +20 und nicht +0.

### Gegenstände über Nacht
- Schritte: Host wirft im Haus einen Stapel (`g`, sofort weggehen), beide schlafen.
- Erwartet: am Morgen `mp_lab_ground_all` bei beiden gleich (Stapel liegt bei beiden).

## Story und Fortschritt: Quests, Anschlagbrett, Abgabekisten, Ansehen, T2R-Weltfakten, Briefe, Zwischensequenzen (Szenen-Historie)

### T1 Quest-Brief doppelt gelesen (museum_donation_wanted)
- Schritte: Voraussetzung: lab-up.sh ist gelaufen (a=Host, b=Joinerin, verbunden), der MMAPI-Agent ist auf beiden an, und beide haben die Quest weder aktiv noch erledigt.
1. tools/lab.sh cmd a "send_letter museum_donation_wanted"
2. tools/lab.sh cmd b "send_letter museum_donation_wanted"
3. tools/mmapi.py a mp_lab_story "" museum_donation_wanted "" "" → Gold G notieren.
4. tools/mmapi.py a mp_lab_read_letter museum_donation_wanted
5. 3 s warten. tools/mmapi.py b mp_lab_story "" museum_donation_wanted "" ""
6. tools/lab.sh cmd a "quest progress museum_donation_wanted". Danach tools/lab.sh key a e (schließt das Belohnungsfenster).
7. 3 s warten. mp_lab_story auf a und b.
8. tools/mmapi.py b mp_lab_read_letter museum_donation_wanted
9. 3 s warten. mp_lab_story auf a und b.
- Erwartet: Schritt 5, b: stage 0. Schritt 7, a und b: stage "none", done true, gold G+100 auf beiden. Schritt 8 nach dem Fix: "already read"; in Schritt 9 bleibt b bei stage "none", done true, gold G+100. Heute (Fehler): Schritt 8 meldet "read", und b hat stage 0 bei gleichzeitig done true. Ein weiteres `quest progress museum_donation_wanted` auf b brächte dann G+200 auf a.

### T2 Szene der Joinerin schaltet beim Host frei (Samstagsmarkt)
- Schritte: 1. tools/mmapi.py a mp_lab_story repair_the_bridge_pt_2 "" "" saturday_market_unlocked und dasselbe auf b. Beide müssen seen false haben.
2. tools/lab.sh cmd b "fulfill_requirement saturday_market_unlocked"
3. 5 s warten.
4. tools/mmapi.py a mp_lab_story repair_the_bridge_pt_2 "" "" saturday_market_unlocked
5. tools/mmapi.py b mp_lab_story repair_the_bridge_pt_2 "" "" saturday_market_unlocked
- Erwartet: b: seen true, fact 1, req true. a nach dem Fix: seen true, fact 1, req true. Heute (Fehler) bei a: fact 1, aber seen false und req false. Der Host bekommt die Freischaltung nie.

### T3 Zauber aus einer Host-Szene erreicht die Joinerin
- Schritte: 1. tools/mmapi.py b mp_lab_story post_water_seal "" summon_rain "" → spell false, mana_max M notieren.
2. tools/lab.sh cmd a "mist run post_water_seal"
3. 8 s warten. tools/lab.sh key a Escape, 1 s warten, tools/lab.sh key a e (Szene überspringen, ja).
4. 6 s warten. tools/mmapi.py a mp_lab_story post_water_seal "" summon_rain ""
5. tools/mmapi.py b mp_lab_story post_water_seal "" summon_rain ""
- Erwartet: a: seen true, spell true, mana_max ≥ 8. b nach dem Fix: seen true, spell true, mana_max ≥ max(M,8), ohne Tageswechsel. Heute (Fehler) bei b: seen false und spell false. Nach dem nächsten Tageswechsel wird seen true, spell bleibt aber für immer false.

### T4 Zweiter Quest-Brief setzt die Etappe zurück (repair_the_mill)
- Schritte: 1. tools/lab.sh cmd a "quest start repair_the_mill"
2. 3 s warten. tools/mmapi.py b mp_lab_story "" repair_the_mill "" "" → stage 0.
3. tools/lab.sh cmd a "quest progress repair_the_mill"
4. 3 s warten. mp_lab_story auf a und b → beide stage 1.
5. tools/lab.sh cmd b "send_letter repair_the_mill"
6. 2 s warten. tools/mmapi.py b mp_lab_read_letter repair_the_mill
7. 3 s warten. mp_lab_story auf a und b.
- Erwartet: Nach dem Fix meldet Schritt 6 "already read", und in Schritt 7 stehen a und b auf stage 1. Heute (Fehler): "read", b auf stage 0, a auf stage 1. Der Rücksprung wird nicht gemeldet; die Etappe muss doppelt gemacht werden.

### T5 Angenommener Auftrag verschwindet vom zweiten Anschlagbrett
- Schritte: 1. tools/mmapi.py b global.__request_board.to_array → ersten Eintrag als Q notieren. Ist die Liste leer, den Test auf einen anderen Tag verschieben (ab Tag 2 gibt es Zufallsaufträge).
2. tools/mmapi.py b mp_lab_story "" Q "" "" → board true, stage "none".
3. tools/lab.sh cmd a "quest start Q"
4. 3 s warten. tools/mmapi.py b mp_lab_story "" Q "" ""
- Erwartet: Nach dem Fix: b stage 0, board false. Heute (Fehler): b stage 0 und board true. Ein Annehmen am Brett würde die Quest neu starten.

### T6 Abgabekiste beidseitig und Abschluss nur einmal (repair_the_bridge)
- Schritte: 1. tools/lab.sh cmd a "quest start repair_the_bridge"; tools/lab.sh cmd a "quest progress repair_the_bridge"
2. 3 s warten. tools/mmapi.py b mp_lab_box repair_the_bridge ore_stone 60
3. 3 s warten. tools/mmapi.py a mp_lab_box repair_the_bridge "" 0
4. tools/mmapi.py a mp_lab_box repair_the_bridge basic_wood 60
5. 3 s warten. tools/mmapi.py b mp_lab_box repair_the_bridge "" 0
6. tools/mmapi.py a mp_lab_story "" repair_the_bridge "" "" → renown R notieren.
7. tools/lab.sh cmd a "quest progress repair_the_bridge", danach tools/lab.sh key a e.
8. 3 s warten. tools/mmapi.py b mp_lab_story "" repair_the_bridge "" "" und tools/mmapi.py b mp_lab_box repair_the_bridge "" 0
9. Optional: den Tag beenden wie im Labortest zum Tageswechsel, dann mp_lab_story auf a und b.
- Erwartet: Schritt 3 auf a: ["ore_stonex60"]. Schritt 5 auf b: ore_stonex60 und basic_woodx60. Schritt 8 auf b: stage "none", done true, die Kiste meldet "quest not active". Schritt 9: renown auf a und b genau R+30, nicht R+60. Dieser Test sollte schon heute bestehen; er sichert den bestehenden Code ab.

### TB Abgabekiste: beide legen gleichzeitig ein (repair_the_mill, Zweig hotfix/tib-merge)
- Schritte: Voraussetzung: lab-up.sh, Quest `quest start repair_the_mill`, dann `quest progress repair_the_mill` (Etappe 1, Kiste leer). Beide Rucksäcke mit Holz, Stein, Kupferbarren füllen (`add_item`, nie tausende Stück: ein `give_item` über die Rucksackgröße wirft sie auf den Boden und der `isp`-Ereignisstapel sprengt das Relay-Limit von 1 MiB). Skript `tests/lab/tib-box.py <Quest> sim <ItemA> <nA> <ItemB> <nB>` (a und b legen im selben Moment ein, wartet, bis beide Kisten gleich bleiben, rechnet nach); `solo <a|b> <Item> <n>`; `show`.
1. `sim basic_wood 20 ore_stone 30` fünfmal, dann `sim basic_wood 10 basic_wood 7` (gleicher Gegenstand).
2. Nur Host legt (`solo a`), nur Joinerin legt (`solo b`), Entnahme mit negativer Zahl (`mp_lab_box_put Q Item -n`).
3. Kiste voll: 9 Plätze mit 999 Stein, a legt Holz in den letzten freien Platz, b gleichzeitig Samen: b bekommt die Samen zurück (Probe `tibd_back` auf a, `tibr_got` auf b).
4. Stufe schließt während b legt: Kiste erfüllt, a `mp_lab_qturnin`, b legt zugleich 5 Holz: die 5 Holz kommen zurück in den Rucksack von b.
5. Halbe Kiste, Tag beenden (beide schlafen), beide Spiele neu starten (`up.sh` ohne `reset`): Kiste auf beiden gleich. Dann a legt 50 Stein, b 20 Holz gleichzeitig, `mp_lab_qturnin` auf a.
6. Alter Partner: `mmapi.py b mp_lab_tibd false` (Nachbau der 4.8-Fassung: kein `tibd` im Zustand, nur ganzes `p_tib`), gleiche Läufe; danach `mp_lab_tibd true`.
- Erwartet: Beide Kisten nach dem Einpendeln gleich und gleich Kiste vorher plus beide Mengen; jeder Rucksack verlor genau, was er legte; kein Verlust. Schritt 3: Rucksack b wieder 9 Samen, Kiste ohne Samen. Schritt 4: Rucksack b wieder auf dem Stand vor dem Legen, Quest auf beiden fertig, Gold einmal abgezogen. Schritt 5: Kiste halb voll nach dem Laden, danach Stufe erledigt, Kiste weg, Gold einmal abgezogen. Schritt 6: Einzelne Läufe gleich, gleichzeitiges Legen verliert wie in 4.8 (letzter Schreiber gewinnt), kein Absturz.
- Heute vor dem Fix (Fehler): gleichzeitiges Legen vertauscht die Kisten (a: nur Stein 30, b: nur Holz 20; Holz 220 -> 200 insgesamt), gleicher Gegenstand 10 und 7: a Kiste 7, b Kiste 10, keine 17.
- Ergebnis 08.12.2026 (Labor 4): siehe `tests/lab/runs/2026-12-08-tib-fix.md`.

## Museum and seals (donations, set rewards, seal offerings, seal completion, essence/altar)

### T1 Museum: joiner donation reaches host, set reward paid once
- Schritte: Before you start: add the helpers below to mod/gml/MpLab.gml, run tools/deploy.sh, start the lab with tools/lab-up.sh, then run tools/lab.sh cmd a "mmapi agent on" and tools/lab.sh cmd b "mmapi agent on".
1) tools/lab.sh cmd a "add_set_items insect spring" ; tools/lab.sh cmd b "add_set_items insect spring"
2) tools/mmapi.py b mp_lab_museum_basket luna_moth ; repeat for butterfly, ladybug, caterpillar, roly_poly
3) tools/mmapi.py b mp_lab_museum_donate
4) Three times: tools/lab.sh key b e, then wait 1 s (closes the donation and reward popups; check with tools/lab.sh shot b)
5) Wait 3 s. Run tools/mmapi.py a mp_lab_museum roly_poly ; tools/mmapi.py b mp_lab_count treasure_box_wood ; tools/mmapi.py a mp_lab_count treasure_box_wood
6) tools/mmapi.py a mp_lab_museum_basket roly_poly , then tools/lab.sh key a Escape
- Erwartet: Step 3 on b returns types [1,1,1,1,2] (4x ProgressMade, then CompletedSet). On a: roly_poly donated=true and a still carries its own 5 spring insects (carried=1). On b: treasure_box_wood = 1 (reward 1 of the insect wing). On a: treasure_box_wood = 0, because only the donor gets the reward. Step 6 on a returns "basket refuses" (a menu opened after the sync blocks the donated item).
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Spende der Joinerin kommt beim Host an (`[1,1,1,1,2]`), Belohnung genau einmal an die Spenderin, Gegenseite zeigt „gespendet“.

### T2 Museum: stale donation menu pays the set reward twice (fails today)
- Schritte: Do T1 first (spring set complete on both).
1) tools/lab.sh cmd a "add_set_items insect summer" ; tools/lab.sh cmd b "add_set_items insect summer"
2) On b: tools/mmapi.py b mp_lab_museum_basket for cicada, cricket, dragonfly and firefly, then tools/mmapi.py b mp_lab_museum_donate. Close the popups with tools/lab.sh key b e (3x, 1 s apart). Wait 3 s.
3) tools/mmapi.py b mp_lab_museum_basket sand_bug  (b's menu is now open with sand_bug in the basket)
4) tools/mmapi.py a mp_lab_museum_basket sand_bug ; tools/mmapi.py a mp_lab_museum_donate ; tools/lab.sh key a e (3x, 1 s apart)
5) Wait 3 s. tools/mmapi.py a mp_lab_count treasure_box_copper ; tools/mmapi.py b mp_lab_museum sand_bug
6) tools/mmapi.py b mp_lab_museum_donate ; tools/lab.sh key b e (3x) ; tools/mmapi.py b mp_lab_count treasure_box_copper ; tools/mmapi.py b mp_lab_museum sand_bug
- Erwartet: Step 4 on a returns [2]. On a: treasure_box_copper = 1 (insect reward 2). Step 5 on b: sand_bug donated=true. Today (bug), step 6 on b returns [2]: b also gets treasure_box_copper = 1, carried sand_bug = 0, and pending renown goes up by one more. With the stale-basket fix, step 6 returns [] because the basket was emptied, b carries sand_bug = 1 again and b's treasure_box_copper stays 0.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Alte Spende (Korb von vorher) liefert `[]`, keine zweite Belohnung; der offene Korb der Gegenseite wird durch die Spende geleert (bba6e6f).

### T3 Seals: sequential and concurrent offerings
- Schritte: 1) tools/mmapi.py a mp_lab_seal water lantern_moth 0 ; tools/mmapi.py b mp_lab_seal water lantern_moth 0  (baseline, normally [])
2) Sequential: tools/mmapi.py a mp_lab_seal water lantern_moth 1 ; wait 3 s ; tools/mmapi.py b mp_lab_seal water stone_loach 1 ; wait 3 s ; read both with ... mp_lab_seal water lantern_moth 0
3) Concurrent: tools/mmapi.py a mp_lab_seal water lantern_moth 1 & tools/mmapi.py b mp_lab_seal water stone_loach 1 & wait ; wait 5 s ; read both again. If both come out equal, repeat step 3 up to 3 times.
- Erwartet: Step 2: both show lantern_mothx1 and stone_loachx1. Step 3, correct result: both show lantern_mothx2 and stone_loachx2 (any slot order) and stay equal. Today (bug): at least one run leaves a and b different. Each misses the other's latest offering (for example a has stone_loachx2 and lantern_mothx1), and it stays that way.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Eine Runde nacheinander und drei gleichzeitige Runden: Zähler additiv, auf beiden Seiten gleich.

### T4 Seals: joiner breaks a seal, host world must know
- Schritte: 1) tools/lab.sh cmd b "fulfill_requirement broke_water_seal"  (the game's own path: marks break_water_seal as seen and removes water_seal_door)
2) Wait 5 s. tools/mmapi.py b mp_lab_scene break_water_seal ; tools/mmapi.py a mp_lab_scene break_water_seal
3) Control, host to joiner: tools/lab.sh cmd a "fulfill_requirement broke_earth_seal" ; wait 5 s ; tools/mmapi.py b mp_lab_scene break_earth_seal
- Erwartet: b: history=true, fact=1. Today on a (bug): history=false but fact=1. The fact arrives over p_fc, but broke_water_seal reads only the history, so the host's world stays 'seal intact'. With the p_sh fix, a: history=true. Step 3 today: b history=false until the next day's snapshot; with the fix, true within about 2 s.

### T5 Day change: museum and seals equal, post-seal spell for both
- Schritte: Do T1 to T4 first.
1) a on the farm: tools/lab.sh cmd a "mist run post_water_seal" ; tools/lab.sh key a Escape ; tools/lab.sh key a e  (skip the cutscene)
2) Wait 3 s. tools/mmapi.py a mp_lab_scene post_water_seal
3) tools/lab.sh cmd a "clock jump 25 58" ; wait about 40 s until both pass out ; press tools/lab.sh key a e until the end-of-day screens are gone ; wait for '[MT] adopted host world facts' in tools/lab.sh log b 50
4) tools/mmapi.py b mp_lab_scene post_water_seal ; on both: mp_lab_seal water lantern_moth 0, mp_lab_museum roly_poly, mp_lab_museum sand_bug
- Erwartet: Step 2 on a: history=true, rain=true, mana_max >= 8. Step 4: seals equal on a and b (the joiner took the host's version). roly_poly and sand_bug donated=true on both, and the renown value is the same on both. Today (bug), on b: post_water_seal history=true but rain=false and mana_max unchanged, so the joiner can never learn summon_rain. With the mp_adopt_scene fix: rain=true, mana_max >= 8.

## Animals and pets (purchase, barns/coops, feeding, petting, hearts, products, breeding, daycare, renaming, outside/bell, pet, joiner day roll, snapshot apply)

### T1 Buy once, shared purse
- Schritte: Precondition: lab up, both on the farm, agent on (lab.sh cmd a "mmapi agent on", same for b), mod with the new mp_lab helpers deployed, host not standing near cell 100,52.
1) lab.sh cmd a "player set_gold 5000"; wait 3 s; tools/mmapi.py a mp_lab_where; tools/mmapi.py b mp_lab_where (both gold 5000).
2) tools/mmapi.py a mp_lab_stable_build small_coop 100 52 -> note BK (e.g. 100:52:NN). If it says "failed", use other cells such as 80 52.
3) wait 3 s; tools/mmapi.py b mp_lab_animals -> a stable with bk BK and animals [].
4) tools/mmapi.py b mp_lab_animal_buy BK chicken female 500 -> note IDX_F.
5) wait 3 s; tools/mmapi.py a mp_lab_animals; tools/mmapi.py b mp_lab_animals; tools/mmapi.py a mp_lab_where; tools/mmapi.py b mp_lab_where.
- Erwartet: a and b: stable BK has exactly one animal with idx IDX_F (chicken, female). Gold is 4500 on both. Run step 5 a second time: still one animal on both.

### T2 Pet and feed at the same moment
- Schritte: After T1. 1) tools/mmapi.py a mp_lab_animal_do IDX_F pet & tools/mmapi.py b mp_lab_animal_do IDX_F feed; wait
2) wait 3 s; tools/mmapi.py a mp_lab_animals; tools/mmapi.py b mp_lab_animals. Repeat on a fresh day (lab.sh cmd a "new_day", wait 30 s) 2-3 times.
- Erwartet: With the merge fix, a and b both show pat=true, eat=true and the same hp for IDX_F. Today it often fails: one side shows pat=false or eat=false, or a lower hp (finding MpMutations.gml:359).

### T3 Both feed in the same coop
- Schritte: After T1. 1) tools/mmapi.py a mp_lab_enter BK; tools/mmapi.py b mp_lab_enter BK; wait 5 s.
2) tools/mmapi.py b mp_lab_manger_put; wait 3 s; tools/mmapi.py a mp_lab_animals (look at stable BK: manger, room_manger).
3) tools/mmapi.py a mp_lab_manger_put; wait 3 s; tools/mmapi.py a mp_lab_animals; tools/mmapi.py b mp_lab_animals.
- Erwartet: After step 2 on a: manger 1 and room_manger 1. After step 3 on a and b: manger 2 and room_manger 2. Today on a: after step 2 room_manger is 0 while manger is 1, and after step 3 the host's item is only in room_manger (manger stays 1), so it is lost (finding MpProgress.gml:633).

### T4 Birth gives exactly one baby
- Schritte: After T1. 1) tools/mmapi.py b mp_lab_animal_buy BK chicken male 0 -> IDX_M; tools/mmapi.py a mp_lab_farm; tools/mmapi.py b mp_lab_farm; wait 5 s.
2) tools/mmapi.py a mp_lab_fetus BK -> 1.
3) tools/mmapi.py b mp_lab_resync; wait 15 s; tools/mmapi.py b mp_lab_animals -> stable BK fetuses 1.
4) lab.sh cmd a "new_day"; wait 30 s (the joiner rolls her day and takes the host world).
5) tools/mmapi.py a mp_lab_animals; tools/mmapi.py b mp_lab_animals; wait 30 s; repeat both.
- Erwartet: a and b: stable BK has 3 animals with the same idx set (IDX_F, IDX_M, one baby=true) and fetuses 0, also on the repeat. Today the host shows 4 animals (a second baby whose idx the joiner had before her snapshot) (finding MpProgress.gml:778).

### T5 Joiner collects an egg, no duplicate
- Schritte: After T1 (IDX_F adult female). 1) Both on the farm (mp_lab_farm on a and b). tools/mmapi.py a mp_lab_animal_do IDX_F pet; tools/mmapi.py a mp_lab_animal_do IDX_F feed.
2) lab.sh cmd a "new_day"; wait 30 s; tools/mmapi.py a mp_lab_animals -> BK lost >= 1.
3) Host stays on the farm. tools/mmapi.py b mp_lab_enter BK; wait 5 s; tools/mmapi.py b mp_lab_items.
4) tools/mmapi.py b mp_lab_count egg; tools/mmapi.py b mp_lab_take_item; wait 3 s; tools/mmapi.py b mp_lab_count egg.
5) tools/mmapi.py a mp_lab_enter BK; wait 5 s; tools/mmapi.py a mp_lab_items.
- Erwartet: Step 3 on b: at least one egg entry. Step 4: b's egg count goes up by the item's count. Step 5 on a: no egg left (no duplicate). Today step 3 on b returns [] (finding MpMutations.gml:410).

### T6 Daycare and sale with a breeding treat
- Schritte: After T4 (BK holds IDX_F, IDX_M, baby). Both on the farm. 1) tools/mmapi.py b mp_lab_animal_do IDX_F treat; wait 3 s; tools/mmapi.py a mp_lab_animals -> IDX_F ab=true; note lost for BK on a and b.
2) tools/mmapi.py b mp_lab_animal_do IDX_F daycare; wait 3 s; tools/mmapi.py a mp_lab_animals; tools/mmapi.py b mp_lab_animals.
3) tools/mmapi.py a mp_lab_where; tools/mmapi.py b mp_lab_animal_do IDX_M sell; wait 3 s; tools/mmapi.py a mp_lab_animals; tools/mmapi.py a mp_lab_where; tools/mmapi.py b mp_lab_where.
- Erwartet: Step 2: IDX_F is in daycare and no longer in BK on both. lost for BK rises by 1 on b only. Today it also rises by 1 on a (duplicate treat, finding MpProgress.gml:608). Step 3: IDX_M is gone on both, and gold rises by the same amount on both and is equal.

## Villagers, romance, festivals (hearts, daily talk/gift, birthdays, dating, proposal, wedding, spouse, children, NPC schedules, festivals)

### T1 shared gift limit and hearts
- Schritte: Both instances in game and connected (tools/lab-up.sh). lab.sh cmd a "mmapi agent on"; lab.sh cmd b "mmapi agent on". tools/mmapi.py a mp_lab_npc adeline and tools/mmapi.py b mp_lab_npc adeline (note hp). tools/mmapi.py b mp_lab_gift adeline coffee. Wait 3 s. tools/mmapi.py a mp_lab_npc adeline. tools/mmapi.py a mp_lab_gift adeline coffee.
- Erwartet: Before the gift: same hp on a and b, gift:true on both. b's gift returns a higher hp (coffee is a loved gift). After 3 s, a shows the same hp and gift:false. a's own gift attempt returns "no gift today".

### T2 daily talk hearts once for both
- Schritte: tools/mmapi.py a mp_lab_npc ryis (note hp, spoken). tools/mmapi.py a mp_lab_talk ryis. Wait 3 s. tools/mmapi.py b mp_lab_npc ryis. tools/mmapi.py b mp_lab_talk ryis. tools/mmapi.py a mp_lab_npc ryis.
- Erwartet: If a starts with talk:true, the talk adds 7 hp (misc.toml daily_hearts_for_speaking) and spoken becomes 1. b then shows the same hp, spoken:1, talk:false. b's own talk returns the unchanged hp. a ends with the same values as b.

### T3 stale NPC record across the day change (finding 2)
- Schritte: tools/mmapi.py b mp_lab_gift adeline coffee; wait 3 s. lab.sh cmd b "dungeon enter" (keeps b on the old day); wait 5 s. lab.sh cmd a "new_day"; wait 5 s. tools/mmapi.py a mp_lab_npc adeline and tools/mmapi.py b mp_lab_npc adeline (compare cal). tools/mmapi.py b mp_lab_gift adeline coffee; wait 3 s. tools/mmapi.py a mp_lab_gift adeline coffee. Then bring b out of the mine the way the earlier mine test did.
- Erwartet: Today (bug): b still shows the old cal but gift:true, so the second gift on the old day is accepted, and a's new-day gift then returns "no gift today". After the fix: b's second gift returns "no gift today" and a's gift is accepted (returns hp).

### T4 joiner proposal never leads to a wedding (finding 1)
- Schritte: lab.sh cmd b "t2 write ryis_status dating"; wait 4 s. tools/mmapi.py b mp_lab_propose ryis. lab.sh key b Escape (closes the wedding calendar). Wait 4 s. tools/mmapi.py a mp_lab_npc ryis; tools/mmapi.py b mp_lab_npc ryis.
- Erwartet: Both show status "fiance" and fiance:25 (Ryis). Today (bug): b has a wedding number, a has wedding:null, so the wedding never plays and the ring check (fiance must be undefined) stays closed for both. After the fix: a also shows a wedding date, 5-14 days after the current cal.

### T5 day-ending scene on the joiner (finding 4, Shooting Star class)
- Schritte: tools/mmapi.py a mp_lab_npc adeline and tools/mmapi.py b mp_lab_npc adeline (note cal). lab.sh cmd b "mist run sleep" (sleep scene, ends_day = true like the summit scenes). Wait until b's end-of-day menu has passed (lab.sh shot b). Compare cal on a and b again. lab.sh cmd a "new_day"; wait 20 s. Compare cal again. lab.sh log b 40.
- Erwartet: After the scene, b's cal is one day ahead of a's and b's clock runs on its own; a is unchanged. After a's new_day the cal values match again, b does not roll a second day, and the log has no "[MT] local new_day failed". No crash on either instance.

### T6 host marriage, child facts after the joiner's day roll (finding 3)
- Schritte: lab.sh cmd a "npc set_spouse adeline" (advances the day); wait 20 s. lab.sh cmd a "player give_child ellie"; lab.sh key a e (confirms the name); wait 5 s. tools/mmapi.py a mp_lab_fact child_0_status; tools/mmapi.py b mp_lab_fact child_0_status; tools/mmapi.py b mp_lab_npc adeline. Then three times: lab.sh cmd a "new_day"; wait 20 s; tools/mmapi.py a mp_lab_fact child_0_status.
- Erwartet: After the marriage, b shows status "spouse" and spouse:0, and child_0_status is the same non-null stage on a and b. After each new_day, a must still show the stage. Today (bug, timing race): at least one round shows null on a, because b's own report_children_facts reached the host before the snapshot.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): Fehler, behoben (44de502, Absturz). Kinderfakt: Säugling auf a und b nach 3 neuen Tagen, OK. Beim Joiner blieb nach dem Tageswurf `roommate` wahr bei Nicht-Mitbewohner-Plan; der Pfadabsturz „No path could be constructed“ (Pathfinding.gml:135) vom Mitbewohnerplatz aus kam im sauberen zweiten Lauf nicht wieder. Fix: `mp_roommate_reconcile` (MpDay.gml) stellt den Mitbewohnerplan einmal je Tag und Figur her; Logzeile „villager N is a roommate: started …“ im echten Ablauf gesehen, synthetischer Test mit einer zweiten Figur OK.

## Farm and economy: shipping bin and purse, shops, blueprints and buildings, farm expansion, house upgrades and decor, chests, factories and sprinklers, trees, rocks, forageables, debris, weather

### T1 stale chest registry after world re-sync
- Schritte: Prerequisite for all tests: tools/lab-up.sh (a=host, b=joiner, connected), new mp_lab_* helpers deployed. 1) lab.sh cmd a "goto farm"; lab.sh cmd b "goto farm". 2) lab.sh cmd a "grid write basic_wood_chest_light south". 3) mmapi.py a mp_lab_find_chest 1 -> {cx,cy}. 4) mmapi.py a mp_lab_chest_set <cx> <cy> 0 basic_wood 10; wait 3 s; mmapi.py b mp_lab_chest_get <cx> <cy>. 5) mmapi.py b mp_lab_storage basic_wood -> note nodes=N, qty=Q. 6) mmapi.py b mp_lab_resync; wait until lab.sh log b 80 shows '[MT] world applied'. 7) mmapi.py b mp_lab_storage basic_wood.
- Erwartet: a: chest shows 0:basic_woodx10 throughout. b, step 4: ["0:basic_woodx10"]. b, step 7 today (bug): nodes > N and qty >= Q+10, because the old chest copies are still registered. b, step 7 after the fix: nodes == N and qty == Q.

### T2 removed chest drops its contents only once
- Schritte: Both on the farm, chest from T1 still holding 10 basic_wood (step 4 of T1 again if needed). 1) mmapi.py a mp_lab_ground basic_wood -> A0; mmapi.py b mp_lab_ground basic_wood -> B0. 2) mmapi.py a mp_lab_erase <cx> <cy> -> true. 3) Wait 5 s. 4) mmapi.py a mp_lab_ground basic_wood; mmapi.py b mp_lab_ground basic_wood.
- Erwartet: Today (bug): a = A0+20 and b = B0+20 (b re-drops the 10 and announces them back). After the fix: a = A0+10, b = B0+10.

### T3 shipping bin is sold once at 2:00
- Schritte: 1) Both on the farm (the host must be on the farm so the bin edit is sent). 2) mmapi.py a mp_lab_bin basic_wood 10 -> note value V and gold G. 3) Wait 3 s; mmapi.py b mp_lab_bin "" 0 -> items >= 10 (her copy). 4) lab.sh cmd a "clock jump 25 55". 5) Wait ~15 s until both faint (lab.sh shot a / lab.sh shot b show the end-of-day screen). 6) Press lab.sh key a e and lab.sh key b e repeatedly until both are in the next morning. 7) Wait 10 s; mmapi.py a mp_lab_bin "" 0; mmapi.py b mp_lab_bin "" 0.
- Erwartet: After the fix: gold on a and b = G+V, and the bins are empty. Today (bug): gold = G+2V on both, because b's own end-of-day sale arrives at the host as a purse delta.

### T4 joiner blueprint has its turn-in box on the host
- Schritte: 1) Both on the farm near open ground. 2) mmapi.py b mp_lab_blueprint 30 -> {loc,cx,cy,box_cx,box_cy}. 3) Wait 3 s. 4) mmapi.py a mp_lab_info <loc> <box_cx> <box_cy>; mmapi.py b mp_lab_info <loc> <box_cx> <box_cy>. 5) Only after the fix: mmapi.py b mp_lab_chest_set <box_cx> <box_cy> 0 ore_stone 5; wait 3 s; mmapi.py a mp_lab_chest_get <box_cx> <box_cy>. Do NOT open the crafting table on a before the fix: it crashes.
- Erwartet: b: object "turn_in_box". Today (bug): a: object "none". After the fix: a: "turn_in_box", and step 5 shows ["0:ore_stonex5"] on a.

### T5 farm expansion by the joiner survives the next adoption
- Schritte: 1) mmapi.py a mp_lab_flags; mmapi.py b mp_lab_flags (both farm_expanded must be false, otherwise skip). 2) lab.sh cmd b "farm expand". 3) Wait 3 s; mmapi.py a mp_lab_flags. 4) mmapi.py b mp_lab_resync; wait for '[MT] world applied' in lab.sh log b 80. 5) mmapi.py b mp_lab_flags.
- Erwartet: Today (bug): a farm_expanded false at step 3; b false again at step 5 (purchase lost). After the fix: a true within seconds, and b stays true.

### T6 essence placed by the joiner reaches the host
- Schritte: 1) Both on the farm. 2) lab.sh cmd b "grid write water_sprite_statue_v1 south". 3) mmapi.py b mp_lab_where -> tx,ty. 4) Wait 3 s; mmapi.py a mp_lab_essence <tx> <ty> -1 (statue present, es 0). 5) mmapi.py b mp_lab_essence <tx> <ty> 3. 6) Wait 3 s; mmapi.py a mp_lab_essence <tx> <ty> -1.
- Erwartet: b: es 3. Today (bug): a still es 0 at step 6. After the fix: a es 3.

## Session robustness (save/load cycles, join timing, reconnect, title/role flow, version mismatch, snapshot size)

### T1 Stale storage nodes after world apply
- Schritte: Both in-world and connected (tools/lab-up.sh). 1) tools/mmapi.py b mp_lab_session and note storage_nodes and factories (N1). 2) tools/mmapi.py b mp_lab_resync; sleep 10; tools/mmapi.py b mp_lab_session (N2). 3) sleep 6 (relay 5 s gate); tools/mmapi.py b mp_lab_resync; sleep 10; tools/mmapi.py b mp_lab_session (N3). 4) tools/mmapi.py a mp_lab_session as a reference.
- Erwartet: Host a: storage_nodes stays constant. Joiner b, current code: N2-N1 == N3-N2 > 0 (grows by the host world's chest and bin count on every apply, which confirms the HIGH finding). After the fix: N1 == N2 == N3, equal to a's storage_nodes, give or take turn-in boxes.

### T2 Host change during a deferred apply
- Schritte: Both on the farm (tools/mmapi.py a mp_lab_where and b mp_lab_where show the same loc), a next to a chest. 1) tools/mmapi.py a mp_lab_find_chest 20 -> cx cy. 2) tools/lab.sh key b Escape (journal open, b busy). 3) tools/mmapi.py b mp_lab_resync; sleep 10; tools/mmapi.py b mp_lab_session should show apply_pending true and busy true. 4) tools/mmapi.py a mp_lab_chest_set <cx> <cy> 4 turnip 5; sleep 3. 5) tools/lab.sh key b Escape (journal closed); sleep 4. 6) tools/mmapi.py a mp_lab_chest_get <cx> <cy> and tools/mmapi.py b mp_lab_chest_get <cx> <cy>.
- Erwartet: a shows 4:turnipx5. b, current code: slot 4 missing (the event went into the old world, the snapshot wiped it, so the HIGH finding is confirmed). After the ev_seq fix: b also shows 4:turnipx5 exactly once.

### T3 Title and reload keeps the role and moves the shared purse
- Schritte: Connected. 1) tools/lab.sh cmd a "player set_gold 7777"; sleep 20; tools/mmapi.py b mp_lab_where should show gold 7777. 2) tools/mmapi.py b mp_lab_to_title; sleep 8; tools/mmapi.py b mp_lab_session (role on the title); tools/lab.sh continue b; sleep 20. 3) tools/mmapi.py b mp_lab_session (role, gold). 4) sleep 20; tools/mmapi.py a mp_lab_where (gold).
- Erwartet: Since 5.1 (role per save): b role 'off' on the title, 'join' again after continue (restored from her save, no backup save, no save toast), a gold stays 7777, and b shows 7777 again once the host's world has arrived (her reloaded gold is never sent as a delta).

### T4 Joiner day lost when the host quits after waking
- Schritte: Connected, both in-world and idle. 1) tools/mmapi.py b mp_lab_session and note cal (C0). 2) tools/mmapi.py b mp_lab_resync; sleep 1.5; tools/lab.sh cmd a "new_day" (the relay's 5 s gate now drops b's day-roll resync); sleep 2; tools/lab.sh stop a. 3) sleep 3; tools/mmapi.py b mp_lab_session. 4) tools/lab.sh stop b; tools/lab.sh start b; sleep 20; tools/lab.sh key b e; sleep 4; tools/lab.sh continue b; sleep 15; tools/mmapi.py b mp_lab_session.
- Erwartet: Step 3: b cal == C0 + one day, save_pending true, apply_pending false (cal must rise by exactly one day; a second jump would also reveal the backward-calendar issue). Step 4, current code: cal == C0 (her rolled day was never saved, so the HIGH finding is confirmed). After the autosave-at-roll fix: cal == C0 + one day.

### T5 Relay drop and reconnect (no loss, no duplicates, evsess kept)
- Schritte: Connected on the farm next to the chest from T2. 1) tools/mmapi.py a mp_lab_session and tools/mmapi.py b mp_lab_session (note evsess and hwm). 2) kill "$(cat ~/.cache/mistria-lab/b/relay.pid)" (the only step outside lab.sh: lab.sh stop would also end the game); sleep 3. 3) tools/mmapi.py a mp_lab_chest_set <cx> <cy> 6 turnip 3; tools/mmapi.py b mp_lab_chest_set <cx> <cy> 7 turnip 4. 4) sleep 3; tools/lab.sh relay b join; sleep 20 (the host keeps the old peer until the timeout, so expect one 'session is full' line in relay.out). 5) tools/mmapi.py a mp_lab_chest_get <cx> <cy>; tools/mmapi.py b mp_lab_chest_get <cx> <cy>; tools/mmapi.py a mp_lab_session; tools/mmapi.py b mp_lab_session. Repeat 3 times with fresh slots.
- Erwartet: Both show 6:turnipx3 and 7:turnipx4 exactly once. evsess on both is unchanged from step 1, and a.hwm for b's pid is >= its old value. If b lacks slot 7 while a has it, the reconnect race (MEDIUM) is confirmed. Record evq and evq_bytes from both sessions for the bandwidth finding.

### T6 Double gold when both pass out at 2:00
- Schritte: Connected on the farm. 1) tools/mmapi.py a mp_lab_bin_add turnip 10 (returns bins and gold G; 10 x 40 = 400 bin value); sleep 3; tools/mmapi.py b mp_lab_where should show gold G. 2) tools/lab.sh cmd a "clock jump 1 55" (b follows the host clock). 3) sleep 15; both pass out. Step both end-of-day screens with tools/lab.sh key a e and tools/lab.sh key b e until both are back in-world (tools/lab.sh shot a and shot b), as in the 2:00 test of 05.12. 4) sleep 30 (snapshot plus the host's 15 s balance broadcast); tools/mmapi.py a mp_lab_where; tools/mmapi.py b mp_lab_where.
- Erwartet: Correct result: both gold == G + 400. Current code: G + 800 or more on both (the joiner's own bin sale sent as a delta; any extra beyond 800 comes from stale bins, see T1), which confirms the HIGH finding. After the fix: G + 400 on both.

## Romanze (Zweig feat/romance, Version 5.1.0)

### Geschenk an die Partnerin
- Schritte: Zweig deployen, `tools/lab-up.sh`, beide `mmapi.py <a|b> mp_lab_farm`. `lab.sh cmd a "add_item coffee 1"`,
  `mmapi.py b mp_lab_count coffee` merken (N), `mmapi.py a mp_lab_partner_give <slot mit Kaffee>`.
- Erwartet: Rückgabe "coffee" (falscher Slot: "empty slot" oder "cannot give <item>"); bei a Kaffee 0 und ein Herz über
  ihrer Figur; nach 3 s bei b Kaffee N+1 und zwei Hinweise („{name} gave you a gift!“ und die Aufheben-Meldung).
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK. Rückgabe, Herz bei a, Gabe bei b angekommen (Anzahl vorher nicht gemessen, nur nachher).

### Kuss
- Schritte: mindestens 6 Kacheln Abstand (`mp_lab_where`), `mmapi.py a mp_lab_partner_kiss`; nach 3 s noch einmal.
- Erwartet: a läuft hin und küsst, Herzen bei a; b-Log „[MT] partner kiss: heart“, beim zweiten Mal „partner kiss:
  kiss“, b küsst an Ort und Stelle, Herzen auf beiden Bildschirmen; keine „runtime error“ in beiden Logs.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): Herzzweig OK. Gehen und Küssen im Labor nicht prüfbar: die Lab-Farm ist zugewachsen, `try_path_ari_to` findet keinen Weg (kein Modfehler). Nötig: `mp_lab_fill_farm` bzw. freigeräumte Farm.

## Intro und Szenen gemeinsam (Zweig feat/intro)

Vorbereitung: Zweig deployen (`tools/deploy.sh`, nur Labor). Nach jedem Schritt `tools/lab.sh log a 300 | grep -E "\[MT\]|failed|error"`
(dasselbe für b); jede neue `failed`-Zeile zuerst beheben. Zustand der Szenen: `mmapi.py <a|b> mp_lab_intro`
(sc, n, line, p, tb, wait, go, hold, gate), Geist: `mmapi.py <a|b> mp_lab_ghost`. Neues Spiel: `lab.sh newgame <inst>`
(Klickpunkt 960,402 aus der Klickkarte, vorher mit `lab.sh shot` prüfen), Figur mit „Start Game“ (1748,1022).

### L1 Hof-Einführung bei ihr
- Schritte: a = Host mit Laborstand (`tools/lab-up.sh`), b frisch: `lab.sh newgame b`, Prolog und `day_zero` mit Escape + `e`
  überspringen, Figur bestätigen. Dann `mmapi.py b mp_lab_role join`, `lab.sh relay b join`, auf „world applied“ im Log von b
  warten. `mmapi.py b mp_lab_scene farm_introduction`, dann `mmapi.py b mp_lab_farm`, 10 s warten, Bildschirmfoto b.
- Erwartet: Vor dem Hof `history: false`, danach `true`. `mp_lab_count hoe_worn` = 1, `mp_lab_story "" "" "" sleep` → `req: true`.
  Auf dem Foto Celine und Hayden.

### L2 Traum bei beiden
- Schritte: Auf a ist `the_unusual_tree_pt_1` gesehen, `pt_2` nicht. a schläft zuerst, b 30 s später.
- Erwartet: `mp_lab_scene the_unusual_tree_pt_2` auf beiden `history: true`; Log oder Foto von b zeigt, dass der Traum bei ihr
  lief. Schlafen beide gleichzeitig, blättert `e` auf a auch b weiter (`mp_lab_intro` n gleich).

### L3 Keine Weltübernahme in der Figurenerstellung
- Schritte: b neues Spiel mit Rolle Join, Host verbunden, 60 s im Erstellungsmenü bleiben.
- Erwartet: Log von b ohne „world applied“ und ohne Fehler. Danach `mp_lab_count vegetable_soup` = 1.

### L4 Auftragsbrett nach dem Snapshot
- Schritte: Auf a ist `greet_the_townsfolk` erledigt oder aktiv. `mmapi.py b mp_lab_resync`, auf „world applied“ warten.
- Erwartet: `mmapi.py b mp_lab_story "" greet_the_townsfolk "" ""` → `board: false`.

### L5 Last während ihres Intros
- Schritte: b im Prolog, a in der Welt, 2 min laufen lassen.
- Erwartet: Snapshot-Zeitstempel im Log von a, Bildrate von a auf Fotos unauffällig.

### L6 Geist in Szenen
- Schritte: a steht auf dem Hof, b löst `farm_introduction` aus (nur b in der Szene). Danach G2 (beide in derselben Szene).
- Erwartet: Nur b in der Szene: der Geist bleibt sichtbar und steht auf der echten Position (`mp_lab_ghost`: `visible: true`,
  `pair: undefined`). Beide in derselben Szene: `pair` = 16 auf a (Geist rechts), -16 auf b (Geist links), `x` = eigene x ± 16,
  Blickrichtung wie die eigene Figur; auf den Fotos stehen beide Figuren nebeneinander, nicht übereinander.

### L6a Geist steht in Szenen auf freiem Platz
- Schritte: Beide am selben Ort, `mp_lab_unsee <szene>` auf beiden, `mp_lab_trigger <szene>` auf a (zum Beispiel `repair_the_inn_pt_2`,
  `adeline_quest_board`, `jos_cooking_class`, `repair_the_bridge_pt_1`). Mit `e` (bei Auswahlmenüs ein Klick auf die erste Antwort) auf
  beiden weiterblättern; nie `goto` während der Szene. Alle 2,5 s `mp_lab_ghost` auf a und b lesen, Fotos beider Seiten ansehen.
- Erwartet: `hit` ist immer `false`. Ist der alte Platz belegt (`def_blocked: true`), steht der Geist trotzdem frei (`off` links statt
  rechts, oder oben/unten); geht die eigene Figur und der gewählte Platz würde belegt, wechselt `off`; auf den Fotos steckt der Geist in
  keiner Figur und in keiner Wand. Ohne freien Platz fällt er auf den alten festen Platz zurück.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. `adeline_quest_board` und `jos_cooking_class`: `hit` in über 80 Stichproben nie wahr.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. `repair_the_bridge_pt_2` auf a ausgelöst, alle 2,5 s `mp_lab_ghost` auf a und b gelesen: 19 Messungen am Stück, `hit` immer false, `off` leer, `pair` +16 bei a und -16 bei b (Figur der Partnerin frei).
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK (Spur b48s-szenen): `the_unusual_tree_pt_1` auf beiden, zwei Figuren nebeneinander, `hit` in 12 Stichproben nie wahr, `pair` ±16.

### L7 Haustier
- Schritte: Nur, wenn der Laborstand Frühling 7 erreicht. Beide schlafen.
- Erwartet: `mp_lab_scene pet_dream` auf beiden `true`; bei beiden öffnet sich die eigene Haustierwahl, eine Wahl auf a ändert b nicht.

### L8 Rolle vom Titel
- Schritte: Auf dem Titel `lab.sh role a host`, `lab.sh role b join` (ob der MMAPI-Agent dort erreichbar ist, ist offen), Relays
  starten, dann `lab.sh newgame a` und `lab.sh newgame b` kurz nacheinander.
- Erwartet: Im Spiel liefert `mp_lab_role` die gesetzte Rolle, `mp_lab_intro` → `gate: true`. Relays verbunden.
- Ergebnis 06.12.2026: OK für Rolle vom Titel bis ins Spiel (Titel-Co-op → Continue: host/join, verbunden). New Game mit Intro-Gleichschritt nicht gelaufen (legt Spielstände an).

### L9 Weiterblättern im Gleichschritt
- Schritte: Beide im Prolog auf derselben Zeile (`mp_lab_intro`: gleiches `sc` und `n`). Fünfmal `lab.sh key a e` mit 2 s Abstand, b unberührt.
- Erwartet: Auf b gleiches `n` und `line` wie auf a. Ist b zurück, verwirft b die Ereignisse; sobald b aufholt und a wartet,
  läuft es wieder gemeinsam.

### L10 Auswahl
- Schritte: In `day_zero` an der Auswahl (`day_zero.mist:758`) auf b die zweite Antwort wählen.
- Erwartet: `mp_lab_intro` auf a: `p: 1`, gleiche `line` wie b.

### L11 Überspringen
- Schritte: Im Prolog Escape und `e` nur auf a.
- Erwartet: b springt mit, beide landen in der eigenen Figurenerstellung. `vegetable_soup` = 1 bei beiden nach `day_zero`.

### L12 Ende-zu-Ende
- Schritte: Beide neues Spiel, gemeinsam bis zum ersten Schlafen.
- Erwartet: Hacke, Gießkanne und Samen je einmal pro Person, eigener Name und Geburtstag (`mp_lab_fact ari_name` je eigener Wert).
  Tag 2 beginnt bei beiden, keine `failed`-Zeilen.

### G1 Szene wartet auf die Partnerin
- Schritte: Verbunden, a und b an verschiedenen Orten (`mp_lab_where`). Auf a: `mmapi.py a mp_lab_scene repair_the_bridge_pt_2`
  (history false), dann `mmapi.py a mp_lab_trigger repair_the_bridge_pt_2`, 3 s warten, Bildschirmfoto a.
- Erwartet: Keine Szene (`mp_lab_intro` a: `sc: ""`, `wait: "repair_the_bridge_pt_2"`), Hinweis „Waiting for <Name von b> to arrive...“,
  `mp_lab_scene repair_the_bridge_pt_2` weiter `history: false` auf beiden. Log a: „scene repair_the_bridge_pt_2 waits for the partner“.

### G2 Start auf beiden, wenn sie kommt
- Schritte: Nach G1 b an denselben Ort wie a bringen (gleiches `loc` in `mp_lab_where`). `mmapi.py a mp_lab_trigger repair_the_bridge_pt_2`.
  Dann fünfmal `lab.sh key b e` mit 2 s Abstand.
- Erwartet: Beide in der Szene (`mp_lab_intro` `sc` gleich), Log a „starts on both“, Log b „started with the partner“. `n` folgt
  in beide Richtungen. Nach der Szene `history: true` auf beiden, die Szene startet beim nächsten Betreten nicht noch einmal.

### TP1 Angebot erscheint, solange a wartet
- Schritte: Wie G1 (a wartet, b an anderem Ort, b frei auf Default-Zustand, kein Menü). 6 s warten, Bildschirmfoto b.
- Erwartet: Auf b Fenster „Waiting for you“ / „<Name von a> is waiting for you at <Ort>.“ mit „Later“ (Esc) und „Go there“ (E). `mp_lab_partner` b zeigt `sw` gleich der Szene. Bei a kein Fenster. Gilt mit a als Host und als Joinerin.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK. Fenster „Waiting for you“ mit Name und Ort nach etwa 5 s, „Later“ links, „Go there“ rechts.

### TP2 Nur wenn b frei ist
- Schritte: Wie TP1, aber b zuerst (1) im Inventarmenü, (2) in einer eigenen Szene, (3) im Bett/Schlafen, (4) im Ladebild; je 10 s.
- Erwartet: In keinem Fall ein Fenster; erst nach Schließen/Ende und ca. 5 s Freisein erscheint es.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): teilweise OK: bei offenem Inventar 12 s lang kein Fenster, 3 s nach dem Schließen noch keins, nach etwa 7 s da. Eigene Szene, Bett und Ladebild nur über den Code geprüft (`mp_presence_blocked`, `mp_mar_idle`, `mp_asleep`).
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): teilweise OK. b hat das Menü offen (Esc öffnet das Tagebuch): bei 3, 6, 9 und 12 s kein Angebot (`tp.shown` false); nach dem Schließen erscheint es nach 6 s (`r2-tp1-b.png`). Eigene Szene, Bett und Ladebild nicht gelaufen (nur Code).

### TP3 „Go there“ bringt b neben a, Szene startet
- Schritte: Nach TP1 `lab.sh key b e`, 8 s warten, dann G2-Ablauf (`lab.sh key b e` im Takt).
- Erwartet: b lädt den Raum von a (`mp_lab_where` gleiches `loc`), steht frei neben a (nicht in Wand/Objekt), Bild folgt der Figur; a „starts on both“, Szene läuft bei beiden, kein hängender Wartezustand (`wait: ""`). Auch mit a in einem Innenraum.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): FAIL_FIXED (F2): Stand a am Ausgang des Hofs, b sprang „Go there“ und wurde sofort in die Stadt geworfen (zwei `Executing a swap`, Szene startete nie). Ursache: die Ankunftsstelle lag auf dem Raumausgang (`obj_roomtransition`, obj_ari.gml:249). Fix 47160d2 (Ankunft meidet Ausgänge). Danach: ein Wechsel, b steht frei beim Partner, Szene startet auf beiden, `wait` leer.

### TP4 „Later“ und Erinnerung
- Schritte: Nach TP1 `lab.sh key b esc`, 130 s warten, a wartet weiter.
- Erwartet: Fenster schließt, kein Teleport, nach ca. 2 Minuten ein Hinweis als Text-Toast (kein zweites Fenster). Endet a’s Wartezeit (Szene startet/Ort verlassen), verschwindet ein offenes Fenster auf b innerhalb von 1 s.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK. „Later“ schließt ohne Sprung, das Fenster kehrt etwa 116 s nach dem ersten wieder (Takt 120 s ab Anzeige); endet a’s Wartezeit (a verlässt den Ort), ist das Fenster beim nächsten Blick (2,5 s) zu.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK, aber der erwartete Text war falsch: nach „Later“ kommt nach etwa 120 s ein Hinweis als Text-Toast, nicht wieder das Fenster (`quiet_in_s` läuft von 42 auf 0 und springt auf 119; `r2-tp4-reminder-b.png`). Verlässt a den Ort, ist das Angebot bei b weg (`tp.shown` false). Erwartung oben angepasst.

### TP5 Orte ohne Knopf
- Schritte: a wartet (G1-Weg) in (1) der Mine, (2) einem Stall/Kuhhaus (dynamischer Innenraum), (3) Tiefwald ohne `ThornyStairs`.
- Erwartet: Auf b nur der Hinweis „<Name> is waiting for you at <Ort>.“ ohne Knopf, kein Teleport; Ortsname nie „MISSING NAME“.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): teilweise OK: Tiefwald ohne Dornentreppe nur Hinweis „<Name> is waiting for you at The Deep Woods.“ ohne Knopf, kein Sprung. Mine ist wegen der Ausnahme nie wartend, Stall/dynamischer Innenraum im Labor nicht vorhanden.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): nicht neu gelaufen. Es fehlen die Ortsnummern für Mine, Stall und Tiefwald; Raten riskiert den Absturz. Die Ergebnisse vom Lauf davor bleiben. Beim Angebot „Museum.“ ohne Artikel (Beobachtung unten im Bericht).

### G3 Ohne Verbindung spielt die Szene allein
- Schritte: Relay von b beenden (`kill "$(cat ~/.cache/mistria-lab/b/relay.pid)"`), 5 s warten, auf a `mp_lab_trigger` mit einer
  noch nicht gesehenen Szene (z. B. `beach_secret`).
- Erwartet: Die Szene läuft sofort auf a, kein Hinweis, `wait: ""`.

### G4 Erste Stadtszene gemeinsam
- Schritte: Frische Spiele nach L12, Tag 1. a geht allein in die Stadt (Trigger `adeline_quest_board`, town 54,97–206,244).
  Danach wieder hinaus und mit b zusammen hinein.
- Erwartet: Allein: Hinweis, keine Szene, `greet_the_townsfolk` nicht aktiv. Zusammen: Szene auf beiden, danach Quest
  `greet_the_townsfolk` aktiv auf beiden, `board: false`.

### H1 Geteilte Folgen einer gemeinsamen Szene nur einmal
- Schritte: `museum_donation_wanted` auf beiden aktiv (T1). Beide gehen in den Museumseingang; die Szene startet per Quest-Bereich
  auf beiden. Gold G vorher notieren (`mp_lab_where`). Während der Szene `mmapi.py b mp_lab_intro` → `hold: true`.
- Erwartet: Nach der Szene Quest-Etappe auf a und b gleich (`mp_lab_story "" museum_donation_wanted "" ""`), genau eine Etappe weiter,
  nicht zwei. Gold auf beiden spätestens 20 s nach der Szene gleich, keine doppelte Belohnung. Log b „scene hold released“.

## Kollision zwischen den Spielern (Zweig feat/collide)

### Nicht durcheinander laufen
- Schritte: beide auf die Farm (`mp_lab_farm`), Abstand 3 Kacheln in einer Reihe; Host läuft per xdotool 1,5 s auf die
  Joinerin zu (keydown d/a), danach `mp_lab_where` auf beiden.
- Erwartet: Host bleibt vor ihr stehen (Abstand ≥ 1 Kachel), läuft nicht hindurch; seitlich vorbei geht (gleitet).
### Szenen bleiben frei
- Schritte: eine gemeinsame Szene starten, in der beide Figuren geskriptet laufen.
- Erwartet: keine Blockade, Szene endet normal.

## Eingebaut (native Welle 1: Rolle je Spielstand, Rollen-Popup, Fokus, Relay-Abweisungen, Co-op-Tab, ein Relay je Ordner)

Vorbereitung: `tools/deploy.sh` (nur Labor), beide Spiele per Continue, `fulfill_requirement sleep` auf beiden. Rollen NICHT von Hand
setzen, wo der Test sie prüft; Relays als `mt-relay auto --port 7778 --dir <inst>/data/FieldsOfMistria/momi_mp` (folgt `mp_control.json`).
`lab.sh stop` beendet auch das Relay der Instanz. Rolle lesen: `mode` in `momi_mp/mp_control.json`, `role` in `mp_status.json`.

### N1 Rolle je Spielstand
- Schritte: 1) Host-Spielstand a (`mod_data/mistria_together/saves/<id>.json` mit role host), Joiner-Spielstand b (role join). 2) Beide zum
  Titel (`mmapi.py <i> mp_lab_to_title`), 8 s, `mode` lesen, `lab.sh continue <i>`, 20 s, `mode` lesen. 3) Beide Spiele neu starten
  (`lab.sh stop/start`, `e`, Continue) ohne Rolle zu setzen. 4) Solo-Spielstand: Host-Sitzung auf a, `mp_lab_to_title`, die Datei `<id>.json`
  im Titel wegnehmen (ersetzt einen dritten Spielstand), Continue; danach Datei zurück, Titel, Continue.
- Erwartet: Titel: `mode` off (auch nach einer Host-Sitzung im selben Spiellauf). Continue: host auf a, join auf b, ohne Backup-Spielstand
  und ohne Speicher-Hinweis. Neustart: Rollen kommen aus dem Spielstand zurück. Spielstand ohne Datei: bleibt off, es entsteht keine Datei.
  Gefunden und behoben (05.12.2026): der Rücksetz-Code lag im Frame, der auf dem Titel nicht läuft; jetzt im Ereignis `ui.menu_opened` (Menu.Title).
- Grenze: kein echtes „Neues Spiel“ angelegt; der dritte Spielstand ist durch die fehlende Datei nachgestellt.
- Ergebnis 06.12.2026: OK (Schritte 1–3). Titel nach Host-Sitzung `mode off`; Continue: host auf a, join auf b aus dem Spielstand, kein neuer Backup-Spielstand. Neu gefunden und behoben (7ecdb97): nach einem frischen Spielstart stand im Titel noch der Modus des letzten Laufs in `mp_control.json` (Relay hostete/war verbunden hinter dem Titel); jetzt schreibt der Titel `off`. Schritt 4 nicht erneut gelaufen.

### N2 Zeile „Farm“ öffnet die Auswahl
- Schritte: Journal (Escape) → Zahnrad → Co-op. Zeile „Farm“ anklicken. Je Wahl „Solo“, „Open my farm“, „Join a farm“ prüfen, Screenshot.
- Erwartet: Popup „Choose how to play“ mit drei Zeilen; jede Wahl setzt die Rolle (`mp_control.json` mode), das Popup schließt sauber, die Zeilen
  für Adresse und Code erscheinen nur bei „Join“, der Code bei Host und Join.
- Ergebnis 06.12.2026: OK. „Choose how to play“ mit Solo / Open my farm / Join a farm; Solo setzt `mode off`, Seite baut sich neu auf (nur noch „Get Steam invites“), Host hört den Abschied.

### N3 Pause beim Fensterwechsel
- Schritte: `settings.json` merken (md5). Ein Fremdfenster, das den Fokus nimmt: `GDK_BACKEND=x11 zenity --info` auf dem Lab-DISPLAY (`lab.sh win` zeigt es).
  1) Solo, Fremdfenster im Vordergrund: `mmapi.py a mp_lab_where` (`pause` 2 = WINDOW), `clk` in `momi_mp/out.json` zweimal im Abstand 3 s.
  2) Partner verbunden, Fremdfenster im Vordergrund: dasselbe. 3) md5 der `settings.json` danach.
- Erwartet: Solo: `pause` 2, `clk` steht. Verbunden: `pause` 0, `clk` läuft weiter. `settings.json` unverändert; der Mod ruft nirgends `SETTINGS.set`.
  Gefunden und behoben (05.12.2026): die alte Fassung schaltete die Einstellung für die Sitzung aus; das Spiel speichert bei jeder Einstellungsänderung die
  ganze Datei, so landete `"pause_on_unfocus": false` dauerhaft auf der Platte. Jetzt wird nur die Fenster-Pause aufgehoben.

### N4 Abweisungsgründe des Relays
- Schritte: a Host, b Join, verbunden. 1) `mmapi.py b mp_lab_conn 127.0.0.1 wrongcode99`; 12 s; `mp_status.json` von b; Co-op-Tab von b, Screenshot.
  2) `mmapi.py b mp_lab_conn 192.0.2.1 <richtiger Code>` (unerreichbar); 14 s; `mp_status.json`, Screenshot. 3) Dritter Client: erst b trennen oder
  ein zweites Relay `mt-relay join 127.0.0.1 --port 7778 --dir <leeres Verzeichnis> --code <Code>` verbinden, dann b starten; `mp_status.json`, Screenshot.
  Danach `mp_lab_conn 127.0.0.1 <richtiger Code>`.
- Erwartet: `detail` wrong_code / unreachable / session_full, jeweils `state` error. Im Co-op-Tab steht der Text unter „Status“ komplett lesbar:
  „Invite code or co-op version doesn't match. Ask the host to check both, fix the code here, then choose your farm again.“, „Can't reach the farm. Check the address and that the host's game is open.“,
  „This farm already has a guest. Only two can play together.“ Der Host bleibt in allen Fällen `listening`, `peers` unverändert.
  Gefunden und behoben (06.12.2026): die dritte Zeile des Status-Hinweises wurde von der Trennlinie der Zeile durchgestrichen (Zeilenhöhe 46 → 52).
- Ergebnis 06.12.2026: OK. `wrong_code` (Joiner hört nach drei Abweisungen auf), `unreachable` (192.0.2.1), dritter Client `session_full`; Host bleibt `listening`, peers 1. Co-op-Reiter zeigt den Text vollständig. Kein Code in einem Log.

### N4b Einladungscode: ohne Code kein Start, neuer Code, schwacher Code, Steam-Joiner
- Schritte: Zwei Instanzen, Auto-Relay. 1) Host a: Rolle Host, Code leer (`mmapi.py a mp_lab_conn 127.0.0.1 ""`), Co-op-Tab und `mp_status.json`. 2) Gleiches mit Code `momi-mp`. 3) Code `abc123` setzen: Zeile „Tip“ unter „New invite code“. 4) „New invite code“ antippen: Popup mit Code wie `k7m2-q9xr-t4vw`, bestätigen: Tipp verschwindet, Relay startet neu. 5) Joiner b mit falschem Code, 3 Versuche nacheinander (Steam: Freund mit falschem Code), `mp_status.json`. 6) Hello-Flut gegen den Host (`lab.sh` mit Steam nicht möglich; per UDP: 30 Verbindungsversuche in 5 s), danach den richtigen Joiner.
- Erwartet: 1) und 2) `state` error, `detail` code_needed, Text „Set an invite code first. Tap New invite code, or type your own.“, Relay beendet, kein Port offen. 3) Tipp „This code is easy to guess…“ nur beim Host, der Code bleibt unverändert und der Host startet. 4) Neuer Code nur nach Bestätigung im Popup (Abbrechen ändert nichts). 5) Nach drei Fehlversuchen versucht der Joiner diesen Host nicht mehr, Status „wrong_code“ bleibt stehen, kein Dauerversuch. 6) Der Host antwortet auf die Flut nicht (Joiner meldet „unreachable“), das Log nennt Sperre statt jedes Versuchs, der richtige Joiner kommt nach der Sperre (30 s) wieder hinein.
- Ungeprüft im Spiel (siehe MODLOG).
- Ergebnis 06.12.2026: Fehler, behoben. 1) leerer Code: `code_needed`, Text „Set an invite code first…“. 3) `abc123`: Host startet, Tipp „easy to guess“. 4) „New invite code“: Esc lässt den Code stehen, Bestätigen setzt `xxxx-xxxx-xxxx`, Relay startet neu. 5) drei Fehlversuche, Joiner hört auf. 6) Flut (15 Joiner mit falschem Code): fünf „wrong join code“-Zeilen, dann Stille; richtiger Joiner kommt nach 30 s. Fehler: die Sperre stand nirgends im Log (Logzeile fehlte nach `[NET] Rejected 127.0.0.1: wrong join code.`); Fix c5e5d92, jetzt `[NET] udp:127.0.0.1 locked out for 30 s after 5 wrong join codes.` Außerdem bot das Host-Codefenster „type - to clear“ an, obwohl eine Farm ohne Code nicht öffnet; Fix 3de49b0.

### N5 Co-op-Tab mit „Advanced“
- Schritte: Co-op-Tab, „Advanced“ ankreuzen (Maus und Pfeiltasten/Enter), Screenshot; Port und Sync-Intervall ändern; Haken wieder entfernen.
- Erwartet: Nach dem Haken springt die Seite zur Zeile „Advanced“ und zeigt „Port“ und „Sync interval“ darunter (nicht oben mit unsichtbaren neuen Zeilen);
  Werte werden übernommen (`mp_control.json`), ohne Haken sind die Zeilen weg. Gefunden und behoben (05.12.2026, Meldung „da passiert nix“): die Seite
  baute sich oben neu auf, die neuen Zeilen lagen unter dem sichtbaren Teil.
- Ergebnis 06.12.2026: OK in der heutigen Form (kein „Advanced“ mehr): Port und Sync interval stehen immer unten; Esc im Port-Fenster verwirft eine Änderung.

### N6 Ein Relay je Ordner
- Schritte: Relay läuft in `<dir>`. 1) Zweiter Start mit demselben `--dir`: `echo $?` und Zeit. 2) Erstes Relay beenden (`kill <pid>`), neu starten, wieder ein zweiter Start.
  3) `ss -uanp | grep mt-relay`, `ps -o tty` der Relays.
- Erwartet: „[MT] A relay is already running for <dir>; exiting.“, Exit-Code 0, unter 100 ms; das laufende Relay bleibt `connected`/`listening`.
  Nach dem Beenden ist der Ordner wieder frei. Auf Linux kein Fenster, keine Konsole (TTY ?), nur UDP-Sockets auf 7778 und einen Ephemeral-Port.
- Ergebnis 06.12.2026: OK. Zweites `auto` auf denselben Ordner: „A relay is already running for …; exiting.“, Exit 0, 37 ms; erstes Relay bleibt `listening`.

## Härtung: Zustand des Spiels zur Unzeit ändern (Zweig feat/hardening) — noch nicht im Labor gelaufen

### H1 Welt-Kopie, während die Joinerin läuft
- Schritte: a Host, b Joinerin, beide auf der Farm (`mp_lab_farm`), b steht auf Gras/Ernte. Auf b `lab.sh key b d` gedrückt halten (xdotool keydown d, 3 s) und in dieser Zeit
  `mmapi.py b mp_lab_resync` (löst `mp_resync` aus, der Host antwortet mit einer Kopie) mehrmals wiederholen; zusätzlich Relay von b kurz beenden und neu starten (SnapshotRequest nach Verbindung).
  Danach `mmapi.py b mp_lab_where` und den Log von b auf „bad object undefined“ prüfen.
- Erwartet: kein Laufzeitfehler (obj_ari.gml:417/601), b läuft weiter, `world applied` im Log. Vor dem Fix: Absturz, sobald die Kopie in dem Bild ankommt,
  in dem b auf eine Kachel mit Objekt tritt (Teppich, Gras-Objekt). Kontrolle: nach der Kopie schickt b keine Sammel-Ereignisse an den Host
  (`mp_ev_queue` leer, Host-Farm unverändert).

### H2 Welt-Kopie, während die Joinerin in einem Stall steht
- Schritte: a Host, b Joinerin, ein Stall oder Hühnerhaus steht (`mp_lab_stable_build`), b geht hinein (`mmapi.py b mp_lab_enter <bk>`), auf dem Boden dort liegt ein Gegenstand
  (`mp_lab_ground_all` auf b merken). Dann `mmapi.py b mp_lab_resync` bzw. Relay von b neu starten. Danach `mp_lab_where` und `mp_lab_animals` auf b, `mp_lab_ground_all` auf b.
  Zusatz Host: Host steht im Stall, wirft dort einen Gegenstand, b löst eine Kopie aus, b geht in denselben Stall.
- Erwartet: b steht danach im selben Stall (nicht in einem leeren Stall derselben Art), Tiere und Bodengegenstände wie vor der Kopie; `mp_lab_ground_all` des Hosts zeigt den
  Gegenstand in der Liste dieses Stalls, nicht im Stall-Muster; Autosave von b legt die Position im Stall ab. Vorher: leerer Stall, Gegenstände im falschen Gitter.
- Ergebnis 07.12.2026: OK (Labor Beta 4.5, Spur b45-test1). Nach Weltkopie und Relay-Neustart steht b im selben Stall (`dyn` 1, nicht im Muster), Tiere und Bodengegenstände wie vorher; Host-Zusatz gleich. Autosave-Position nicht gemessen (Code: `mp_save_position` behält `CURRENT_DYN_INDEX`).

### H3 Rolle wechseln, während sie im Bett wartet
- Schritte: a Host, b Joinerin verbunden. Host steht wach am Bett-Rand und schläft nicht. b geht zu ihrem Bett (`e`) und wählt „Sleep“ (Wartebild, sie liegt, `mp_lab_where` / Gesicht SleepLoop).
  Währenddessen auf b `mmapi.py b mp_lab_role off` (entspricht Pause-Menü → Co-op → Solo).
- Erwartet: sie steht sofort auf (Zustand Default, läuft mit den Pfeiltasten), kein Liegen ohne Ausgang; `global.mp_bed_wait` leer (`zw` in `out.json` false).
  Danach `mp_lab_role join` und wieder ins Bett: Wartebild erscheint wie vorher. Vorher: sie blieb liegen, bis die Rolle wieder an war.
  Gegenprobe: eine Szene hat sie übernommen (Zustand nicht Dummy): Rollenwechsel greift nicht in den Zustand ein.
- Ergebnis 07.12.2026: OK. b im Bett (`zw` true), Rolle aus: steht auf und läuft (Feld 14 nach 16), `zw` false; Rolle wieder join, verbunden, Bett erneut: Wartebild. Gegenprobe mit Szene nicht gelaufen.

### H4 Abgabekiste offen, während der Partner die Stufe abgibt
- Schritte: eine Quest mit Abgabekiste (wie in der Abgabekisten-Probe oben: `quest start repair_the_mill`, Kiste steht bei beiden). b öffnet die Kiste (`e` an der Kiste, Lagerfenster
  bleibt offen, `mmapi.py b mp_lab_box repair_the_mill "" 0` zeigt sie). Auf a: `lab.sh cmd a "quest progress repair_the_mill"` (Abgabe, `p_qg` erreicht b). 3 s warten, dann b: Escape (Fenster schließen).
  Dasselbe mit der letzten Stufe (`p_qd`). Zusatz: a hebt eine Truhe auf (Hacke/Pick), die b gerade offen hat; b schließt das Fenster.
- Erwartet: das Lagerfenster von b geht von selbst zu (oder lässt sich ohne Fehler schließen), kein Laufzeitfehler „renderer“/„node“ im Log von b (StorageMenu.gml:4-8),
  die Kiste ist bei b weg. Vorher: Absturz beim Schließen auf der zerstörten Kisten-Instanz.
- Ergebnis 07.12.2026: OK für die letzte Stufe (`p_qd`) und die Truhe, die a aufhebt: das Lagerfenster von b schließt sich selbst, die Kiste ist weg, Meldung „quest not active“, kein neuer Fehler. Die Stufe `p_qg` nicht gelaufen: `repair_the_mill` hat die Kiste nur in der letzten Stufe.

### H5 Spiel des Partners endet, das Relay läuft weiter
- Schritte: a Host, b Joinerin verbunden (Relay beider Seiten läuft). Auf b schläft sie ein: Bett, `e`, `e` (Tagesende-Bild, `zz` true in ihrer `out.json`). Auf a steht der Host wach am Bett.
  Dann das Spiel von b hart beenden (`kill <pid des b-Spiels>`, nicht das Relay), oder `mmapi.py b mp_lab_to_title` (Titelbild, Rolle aus; `out.json` bleibt stehen).
  Auf a: 20 s warten, dann Bett, `e`; außerdem `mmapi.py a mp_lab_ghost` und die Uhr (`clk` in a's `out.json`) beobachten. Umgekehrt: Host-Spiel beenden, Uhr der Joinerin (`clk` in b's `out.json`) zweimal im Abstand 5 s.
- Erwartet: nach etwa 15 s zählt der Partner als nicht da: Bett öffnet ohne Warte-Hinweis (a schläft sofort ein, Tagesende läuft ohne „Waiting...“), der Geist verschwindet,
  bei der Joinerin läuft die Uhr wieder von selbst weiter, nachdem das Host-Spiel weg ist. Vorher: „Waiting...“ ohne Ende, der Geist stand im Bett, die Uhr der Joinerin stand.
  Kommt der Partner zurück (Spiel neu gestartet, `out.json` ändert sich), ist er sofort wieder da. Ein älterer Mod ohne Zähler `t` wird nie als weg gewertet.

### P2 Kein Ruckler alle 3 s (Zweig feat/smooth; P1 mit den Vergleichszahlen steht auf release/5.1)
- Hintergrund: 5.1 hatte alle 3 s einen Tick von 20 bis 25 ms (`mp_prog_fact_poll` las und verglich alle Weltfakten auf einmal, `mp_progress_tick` max 19 bis 22 ms,
  `mp_tick` max 5 bis 7 ms durch `mp_scan_storage`). Jetzt: Fakten in Scheiben über 60 Bilder (`mp_prog_fact_begin`/`mp_prog_fact_step`), die 7 Abfragen auf verschiedenen Ticks,
  Truhen-Scan in Scheiben, Statusdatei-Lesen (`partner_up`) nicht mehr auf einem Tick-Bild.
- Schritte: a Host, b Join, verbunden (tools/lab-up.sh). Für Sync-Intervall 3 und danach 6 (`mt_apply_interval` / Co-op-Tab „Advanced“), je auf a und b:
  1) auf der Farm: 6 s warten, `mmapi.py <a|b> mp_lab_session` einmal aufrufen (setzt die Zähler zurück), 62 s auf der Farm hin- und herlaufen (Pfeiltasten über `lab.sh key`
  oder von Hand), `mmapi.py <a|b> mp_lab_session` noch einmal; `perf.tick_us_max`, `perf.tick_us_avg` und `perf.job_us` lesen (Höchstwert je Job in µs).
  2) dasselbe in der Stadt (`lab.sh cmd <a|b> "warp town"` o. ä., beide dort).
  3) Fakt-Sync: nach den 62 s auf a `lab.sh cmd a "t2 write mp_probe_a 7"`, höchstens 4 s warten, `mmapi.py b mp_lab_fact mp_probe_a`; dann `lab.sh cmd b "t2 write mp_probe_b 9"`,
  `mmapi.py a mp_lab_fact mp_probe_b`; dann auf a `lab.sh cmd a "t2 write mp_probe_a 8"` (Änderung eines vorhandenen Fakts) und wieder lesen.
  Läuft das echte Spiel (`pgrep -f "reaper SteamLaunch AppId=2142790"`), im Bericht vermerken.
- Erwartet: `perf.tick_us_max` unter etwa 4 bis 5 ms bei Intervall 3 und 6 (P1 5.1: 25 ms), kein einzelner Job in `job_us` über etwa 2 ms
  (`facts` = größte Scheibe, `fact_read` = der eine Lese-Aufruf je 3 s, `quests`, `boxes`, `museum`, `seals`, `npcs`, `animals`, `home`, `gold`, `renown`, `scan_grid`, `scan_items`,
  `scan_storage`, `scan_animals`, `write_state`, `read_state`, `partner_up`). Ist `fact_read` noch über 3 ms, kostet schon der native Aufruf `t2_read_world` das, dann die Fakten
  anders holen (nur `T2R.world_fact_names()` und `T2R.read` je Scheibe). Ist `fact_read` auf Größe von `T2R.read_world` (mehr als 10 ms), lief der Rückfall (`t2_read_world` nicht aufrufbar):
  dann steht „progress facts failed“ nicht im Log, aber der Wert ist nicht besser als vorher.
  Fakt-Sync wie vorher: jeder Testfakt kommt in höchstens etwa 4 s an (alter Stand: 3 s plus Zustellung), der geänderte Fakt trägt den neuen Wert, in `lab.sh log a|b 50` keine
  „progress ... failed“-Zeilen, keine Wiederholung des Fakts vom Empfänger (kein Echo: `mp_lab_session` `evq` wächst danach nicht um weitere `p_fc`).
- Nach einer Welt-Kopie (`mmapi.py b mp_lab_resync`, 10 s warten) dieselbe Fakt-Probe noch einmal: Sync läuft weiter, kein Schwall alter Fakten von b an a.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK; natives `t2_read_world` 10 bis 15 ms.

### P5 Kein Ruckler mehr beim Laufen (Zweig feat/perf2) – im Labor gelaufen (06.12.2026), nicht auf zwei echten PCs
- Hintergrund: Live (5.2.0-beta3.2) einzelne Sync-Ticks von 15 bis 32 ms alle paar Sekunden, Bildzeit-Maximum 30 bis 40 ms. Ursachen: der volle Weltfakten-Lauf (`t2_read_world` etwa 11,7 ms am Stück,
  nicht teilbar) alle 3 s, dazu `scan_grid`, `scan_storage`, `write_state` je über 2 ms. Jetzt: Fakten-Lauf nur noch bei Anlass (Tageswechsel, nach Weltkopie, nach Gespräch/Szene, Haken-Signal "bulk")
  oder als Netz alle 50 s, und das Netz nur im ruhigen Moment (Pause oder Figur steht ~1 s still; spätestens nach 5 min trotzdem). Raster-Scan heiß/kalt (heiß: Pause, nach Truhen/Haken-Signal 3 s;
  kalt: Netz alle 0,5 s, voller Lauf selten), Truhen-Scan kalt nur alle 2 s, Aussehen nur alle `MP_BEAT_MS`, nie zwei schwere Jobs im selben Bild (`mp_heavy_try`, Probe `heavy_deferred`).
- Schritte: `tools/lab-up.sh`, a Host, b Join, verbunden. Für Sync-Intervall 3 und danach 6, je auf a und b: `mmapi.py <a|b> mp_lab_session` (setzt die Zähler zurück), 120 s auf der Farm laufen
  (Pfeiltasten über `lab.sh key`, nicht stehen bleiben), `mp_lab_session` noch einmal: `perf.tick_us_max`, `perf.frame_us_max`, `perf.job_us`. Dasselbe 120 s in der Stadt (`lab.sh cmd <a|b> "warp town"`).
  Danach 10 s stehen bleiben und wieder lesen (das Netz darf jetzt einmal laufen, `job_us.fact_read` etwa 12 ms ist dann erlaubt).
  Änderungs-Geschwindigkeit wie in P2 Schritt 3 (Fakt `t2 write`, Platzierung, Truhe füllen/leeren), jeweils bis zur Ankunft beim Partner stoppen.
  Netz-Zähler: `mmapi.py <a|b> mp_lab_probe` (Felder `probes.ffound_net`, `probes.fscan_net`, `fnames` = "net:<Fakt>" für jeden Fakt, den kein Haken fing) und `pf.nf` (Funde/Läufe) im Partner-Log.
- Erwartet: beim Laufen `perf.tick_us_max` höchstens 5 ms (alt 15 bis 32 ms), `perf.frame_us_max` höchstens 20 ms (alt 30 bis 40), kein Job in `job_us` über etwa 2 ms außer `fact_read` im Stand.
  Fakt-, Platzierungs- und Truhenänderungen kommen so schnell an wie vorher (Fakten höchstens etwa 4 s, Haken sofort). `probes.ffound_net` bleibt klein; stehen dort Namen in `fnames`, fehlt dafür ein Haken
  (der Fakt kam trotzdem an, nur spät: bis 50 s im Stand, bis 5 min beim Dauerlaufen) und er gehört ins MODLOG. Nach Tageswechsel (`ffound_day`), Gespräch (`ffound_conv`), Szene (`ffound_scene`),
  Weltkopie (`ffound_world`) läuft je genau ein Lauf, nicht im selben Bild wie `scan_grid`/`scan_storage`. Raster: Platzierung durch den Partner und eigene Änderung danach gehen nicht verloren
  (`probes.grid_flush` zählt die Zwangs-Läufe vor dem Anwenden von Partner-Ereignissen). Labor-Ergebnis: Tick-Maximum beim Laufen 10 bis 15 ms (nur der native Fakten-Lauf), im Stand 3 ms; Bild-Maximum im Labor 33 bis 47 ms mit und ohne Mod, deshalb dort nicht beurteilbar.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK.

## Partnerin als Person: Namensschild, Meldungen, sauberes Beenden (Zweig feat/presence)

Alle Tests: **noch nicht im Labor gelaufen.** Voraussetzung: `tools/lab-up.sh` (a = Host, b = Joinerin, verbunden), MMAPI-Agent
auf beiden (`tools/lab.sh cmd a "mmapi agent on"`, ebenso b), beide auf der Farm (`tools/mmapi.py a mp_lab_farm`, `... b mp_lab_farm`).
`<Name a>` und `<Name b>` sind die Figurennamen. Lesehilfe: `tools/mmapi.py <a|b> mp_lab_presence` (Verbindung `cur`, `lost`, `bye`,
`closed`, Schild `tag`, anstehendes Verlassen `quit_at`). Alles, was Aussehen oder Spielverhalten betrifft, ist **ungeprüft**, bis ein Bildschirmfoto es zeigt.

### P1 Namensschild (ab 5.2.0-beta3: nur bei Maus auf der Figur, 3 s nach dem Auftauchen, am Gamepad beim Interaktionsziel)
- Schritte: b 3 Kacheln neben a stellen. Sofort `tools/lab.sh shot a /tmp/p1.png` (innerhalb von 3 s), nach 5 s `tools/mmapi.py a mp_lab_presence`.
  Dann die Maus von a auf die Figur von b stellen (Mauszeiger über Beine bis Kopf), Foto; Maus weg, Foto nach 1 s.
- Erwartet: In den ersten 3 s `tag: {on: true, name: "<Name b>"}` und der Name steht mittig über dem Kopf von b (nicht links oben versetzt), auf der Meldungsplatte,
  in der Schrift und den Farben der Meldungen, ganz lesbar, die Platte folgt b beim Gehen ohne Zittern. Danach `on: false`, solange die Maus nicht auf b liegt;
  Maus auf b: `on: true`; Maus weg: `on: false`. Gamepad (Eingabe am Spiel auf Gamepad stellen): `on: true`, solange b der Interaktionspunkt ist (Hinweis „Geben“ erscheint), sonst `false`.
  Wieder `on: true` für 3 s, wenn b den Ort verlässt und zurückkommt. (Ungeprüft: Lage -48 px, Mitte, Größe, Lesbarkeit, Ebene über der Welt, Trefferfläche ±12 px, `mouse_x()` mit Kamerazoom.)
- Gegenprobe: `tools/mmapi.py b mp_lab_presence` zeigt `<Name a>` auf b.

### P2 Schild nur am selben Ort und nie in Szenen
- Schritte: b in ein Gebäude schicken (`tools/mmapi.py b mp_lab_enter <Gebäudeschlüssel>`), 2 s warten, `mp_lab_presence` auf a.
  Zurück auf die Farm. Danach auf a `tools/mmapi.py a mp_lab_trigger repair_the_bridge_pt_2` (b am selben Ort, wie G2), während die Szene läuft `mp_lab_presence` auf a und Foto.
- Erwartet: Nicht am selben Ort: `tag.on: false`, kein Schild. In der Szene `tag.on: false`, beide Figuren bleiben sichtbar (`mp_lab_ghost`: `visible: true`).
  Nach der Szene `tag.on: true`. Am Tagesende-Bild (beide schlafen) ebenfalls kein Schild.

### P3 Meldung beim Kommen, keine beim eigenen Beitritt, keine im Titelbild
- Schritte: Beide Spiele zum Titelbild (`lab.sh role` bleibt, Spielstand laden). Erst a laden, Rolle Host (Spielstand mit Rolle oder `tools/lab.sh role a host`),
  dann b laden mit Rolle Join. Auf a und b je ein Foto 3 s und 10 s nach dem Laden.
- Erwartet: Auf a erscheint nach etwa 1 s „<Name b> joined your farm.“ (einmal). Auf b erscheint **keine** Meldung zum eigenen Beitritt.
  Im Titelbild beider Spiele nie eine Meldung (`mp_lab_presence` dort: Agent antwortet nicht oder `queued: 0`).

### P4 Verbindungsabbruch und Rückkehr
- Schritte: `kill "$(cat ~/.cache/mistria-lab/b/relay.pid)"`. Nach 4 s Foto auf a und b. Dann `tools/lab.sh relay b join`, nach 5 s Foto auf a und b.
- Erwartet: Nach 1,5 bis 3 s auf a „Lost connection to <Name b>. Reconnecting...“ (einmal, nicht wiederholt). Nach dem Neustart auf a „Back with <Name b>.“,
  `lost: false`. Auf b dieselben Meldungen mit a als Namen, falls b ihr Relay-Status auf „connecting“ stellt (ungeprüft: das Verhalten des Gast-Relays bei Abbruch).
  Keine Meldung „joined your farm“ bei der Rückkehr.

### P5 Kurzes Flackern bleibt still
- Schritte: `kill "$(cat ~/.cache/mistria-lab/b/relay.pid)"; tools/lab.sh relay b join` in einer Zeile. Foto auf a nach 5 s.
- Erwartet: Kommt b in weniger als 1,5 s zurück, keine Meldung auf a; sonst höchstens „Lost connection...“ gefolgt von „Back with...“, nie doppelt.
  (Ungeprüft: wie schnell das Relay wieder meldet.)

### P6 Schlafen mit Namen
- Schritte: a geht ins Bett (`e`, `e`, wie „Beide schlafen“), b bleibt wach. Foto auf b sofort, Foto auf a am Tagesende-Bild.
  Danach b schlafen (`lab.sh cmd b "clock jump 25 55"`).
- Erwartet: Auf b erscheint „<Name a> went to bed.“ (einmal) beim Hinlegen. Auf a steht am Tagesende „Waiting for <Name b>...“ statt „Waiting...“,
  beim Aufwachen von b wird der Knopf wieder „Next Day“. Legt sich b selbst ins Bett, bevor a liegt, erscheint auf b die Meldung nicht.

### P7 Host beendet: Rückfrage
- Schritte: Auf a Escape, Reiter „Exit“ (Foto, Klick per `tools/lab.sh click a <x> <y>`), „Return to main menu“.
- Erwartet: Fenster „Close the farm?“ mit „<Name b> will be disconnected.“, Knöpfe „Keep open“ (Esc) und „Close farm“ (E). „Keep open“ lässt alles wie vorher
  (`mp_lab_presence` `quit_at` leer, b verbunden). „Close farm“ blendet nach etwa 1 bis 1,5 s zum Titelbild aus, `quit_at` wird gesetzt und danach leer.
  Unterdrückt: Ist b nicht verbunden (Relay von b beendet), erscheint **kein** Fenster, das Spiel geht wie bisher zum Titel.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK (Fenster, Keep open, Close farm, Titel nach 1 bis 1,5 s).

### P8 Gast erfährt vom Schließen
- Schritte: P7 mit „Close farm“; auf b ein Foto 3 s danach. Nacheinander (neu aufbauen) „Back to title“ und „Keep playing alone“ prüfen.
- Erwartet: Auf b erscheint „<Name a> closed the farm.“ mit „You can keep playing on your own.“ und den Knöpfen „Back to title“ (Esc) und „Keep playing alone“ (E);
  vorher **keine** Meldung „Lost connection“. „Back to title“ blendet zum Titelbild aus. „Keep playing alone“ lässt b weiterspielen, `mp_lab_presence` `role: "off"`,
  kein Schild, keine Meldungen mehr. Während b in einem Menü, einer Szene oder in der Mine ist, kommt das Fenster erst danach (ungeprüft: Rückkehr zur Welt). Weg zum Schließen: Esc, Reiter Einstellungen (Zahnrad), „Exit“, „Return to Main Menu“, „Close farm“ (E).
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): Fehler, behoben (1f31fd3). „Keep playing alone“ wurde ignoriert, solange der Partner verbunden war (Lab-Relay des Hosts lebt nach dem Titel weiter). `mp_presence_alone` wirkt jetzt, wenn der Partner weg ist oder `bye` gesetzt ist; danach `role off`, kein Schild. „Back to title“ OK.

### P9 Gast geht: Host wird informiert
- Schritte: Auf b Escape, „Exit“, „Return to main menu“.
- Erwartet: Kein Fenster auf b, nach 1 bis 1,5 s Titelbild. Auf a erscheint „<Name b> left the farm.“, **nicht** „Lost connection“ (`bye: true` in `mp_lab_presence` a).
  Lädt b wieder und tritt bei, erscheint auf a wieder „<Name b> joined your farm.“.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK. Kein Fenster auf b, Titel nach etwa 1 bis 1,5 s, auf a Hinweis „<Name b> left the farm.“, `bye: true`. Wiederbeitritt nicht erneut geprüft.

### P10 Solo bleibt wie bisher
- Schritte: `tools/lab.sh role a off`, Escape, „Exit“, „Return to main menu“. Vorher `tools/mmapi.py a mp_lab_presence`.
- Erwartet: Kein Fenster, direkt Titelbild wie im Originalspiel. `tag` leer, `queued: 0`, keine Meldungen. Die Zeile „Quit to desktop“ steht weiter da.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK, kein Fenster, direkt Titelbild (Foto).


## Beitritt und Aufwachen ohne Ruckeln (Zweig feat/joinflow)

Alle Tests: im Labor gelaufen (06.12.2026). Ungeprüft (nicht aus dem Spiel-GML beweisbar): `file_exists` auf einer Tresor-`.sav`,
ob `LOAD_SEQUENCE.text.set_key` den lokalen Text mit `wrap_for_local` annimmt, der Zeitpunkt des Raumwechsels nach dem Taxi
und das Verhalten, wenn mitten im Schwarzbild eine Szene beginnt. `mp_lab_session` zeigt `fade` (`out`, `swap`, `in`, sonst leer).

### J1 Beitritt hinter dem Schwarzbild
- Schritte: Beide auf der Farm, a Host, b Join (`lab-up.sh`), Beitritt auslösen. Auf b: Bildschirmfotos im Abstand 1 s, `mmapi.py b mp_lab_session`.
- Erwartet: Bild wird schwarz, unten links „Joining <Name von a>'s farm...“, Welt wechselt im Schwarzbild, danach blendet das Bild wieder ein
  (`fade` danach leer, `adopted: true`). Kein „Save complete“ rechts unten. Welt entspricht a (`mp_lab_where`).
- Ergebnis 06.12.2026: OK. Continue der Joinerin: Schwarzbild, Text „Catching up with <Host>'s farm...“ (Spielstand hatte schon die Host-Welt, `adopted`; beim allerersten Beitritt „Joining“), Welt im Schwarzbild übernommen, kein „Save complete“, keine Interact-Glyphe auf dem Text, `adopted: true`, `fade` leer.

### J2 Aufwachen
- Schritte: Beide schlafen (Tag n → n+1). Auf b nach dem Aufwachen Bildschirmfotos 1 s, `mp_lab_session`.
- Erwartet: Schwarzbild mit „Waking up...“, Welt von a im Schwarzbild übernommen, Einblenden, `synced_cal` = `host_cal`, `fade` leer.
  Wiederholen mit zwei Nächten hintereinander: jedes Mal gleich, nie ein hängendes Schwarzbild.
- Ergebnis 06.12.2026: OK, zweimal. „Waking up...“ ohne Interact-Glyphe, `synced_cal` = `host_cal`; Log „apply: copy from day … skipped, host is on day …“ (9efe19c greift), danach eine frische Kopie.

### J3 Nichts während Szene oder Figurenerstellung
- Schritte: Auf b eine Szene laufen lassen (`mp_lab_trigger`) und eine leere Datei `mp_apply_world` im `mp_dir()` von b anlegen; zweiter Lauf mit offener Figurenerstellung (neues Spiel).
- Erwartet: Kein Ausblenden, `mp_lab_session` zeigt `apply_pending: true`, bis Szene bzw. Figurenerstellung zu ist; danach einmal Aus- und Einblenden.
- Ergebnis 06.12.2026: OK mit Ersatz: Weltkopie bei offenem Tagebuch (Spiel pausiert) bleibt `apply_pending: true`, nach dem Schließen genau eine Übernahme. Szene und Figurenerstellung nur im Code geprüft (`mp_world_game_is_busy`: `MIST.is_running`, `Menu.Customization`).

### J4 Kein Schwarzbild im Fehlerfall
- Schritte: Auf b `world_snapshot.json` im `mp_dir()` mit kaputtem Inhalt (`{"locations":1}`) ablegen, `mp_apply_world` anlegen.
- Erwartet: Bild blendet innerhalb 2 s wieder ein, im Log b „apply failed“ oder „world applied: 0/…“, `fade` leer, Spiel bedienbar.
  Ohne Snapshot-Datei: kein Ausblenden, nur Log „no world_snapshot.json“.
- Ergebnis 06.12.2026: OK. Kaputte Kopie: Blende nach etwa 1,4 s zurück, Log „apply failed“, `fade` leer. Ohne Datei: kein Ausblenden, Log „no world_snapshot.json“.

### J5 Solo bleibt unverändert
- Schritte: Rolle Solo, Spiel laden, einen Tag schlafen.
- Erwartet: Kein „Joining“/„Waking up“, keine Rolle-Änderung, Verhalten wie 5.1.
- Ergebnis 06.12.2026: OK. Solo eine Nacht: kein „Joining“/„Waking up“, `mode` bleibt `off`.

### S1 Eine Sicherung statt vieler (Punkt 13)
- Schritte: Vor dem Test `ls ~/.local/share/FieldsOfMistria/saves` (Labor: Datenordner des Laborspiels) notieren. Auf b nacheinander Join, Solo, Join, Host, Join wählen, einmal beitreten.
- Erwartet: Höchstens zwei neue Dateien `game-<id>-1000000001.sav` (Host) und `game-<id>-1000000002.sav` (Join), keine `game-<id>-<Zufallszahl>.sav`.
  Die Dateien erscheinen in der Laden-Liste, Weiterspielen (Continue) lädt weiterhin den neuesten Spielstand. Marker `backup_<id>_<Rolle>.json` im Mod-Datenordner.
- Ungeprüft: Dass das Laden der festen Sicherung funktioniert (Laden-Liste, Datei öffnen) und dass `file_exists` die Tresor-Datei findet.
- Ergebnis 06.12.2026: OK. Rollen off/join/host/join nacheinander: keine neue Datei, `-1000000001`/`-1000000002` unverändert, Log „hard save kept … backup exists“.

### S2 Sicherung bleibt die erste
- Schritte: Nach S1 auf b im Spiel Gold ändern (`mp_lab_where` vorher/nachher), erneut Join wählen, Änderungsdatum der Join-Datei prüfen.
- Erwartet: Datei unverändert (Änderungsdatum gleich), Log „hard save kept ... backup exists“.
- Ergebnis 06.12.2026: OK (siehe S1, Änderungsdatum der Join-Sicherung unverändert).

## Quest-Bereich-Szenen warten (Zweig feat/questscene)
Alle Tests: noch nicht im Labor gelaufen. Voraussetzung: `tools/lab-up.sh` (a = Host, b = Joinerin, verbunden). Testquest
`museum_donation_wanted` (eine Etappe, Szene `museum_donation_wanted` im Ort `museum_entry`, ohne Bereichsgrenze, `story_quests.toml:85-92`).
Helfer: `mmapi.py <a|b> mp_lab_intro` (`qh` = gehaltene Szene, `qloc` = Ort des Ziels, -7777 solange gehalten),
`mp_lab_qtarget <quest>` (Ort, auf den das Ziel zeigt), `mp_lab_story`, `mp_lab_where`. Laufen: xdotool keydown/keyup d/a/w/s auf dem DISPLAY der Instanz.
Ungeprüft in allen Tests: dass die Konsole `goto museum_entry` den Ort kennt; sonst zu Fuß hinlaufen.

### Q1 Allein im Bereich: Hinweis, Figur bleibt frei
- Schritte: 1) `lab.sh cmd a "quest start museum_donation_wanted"`; 3 s warten; `mmapi.py b mp_lab_story "" museum_donation_wanted "" ""`
  (stage 0; sonst `lab.sh cmd b "quest start museum_donation_wanted"` und 3 s warten). 2) `lab.sh cmd b "goto farm"`.
  3) `mmapi.py a mp_lab_qtarget museum_donation_wanted` → `loc` L notieren. 4) `lab.sh cmd a "goto museum_entry"`; 3 s warten;
  `lab.sh shot a`; `mmapi.py a mp_lab_intro`; `mmapi.py a mp_lab_qtarget museum_donation_wanted`; `mmapi.py a mp_lab_where` (tx, ty notieren).
  5) a läuft 1 s nach rechts (xdotool keydown d, 1 s, keyup d); `mmapi.py a mp_lab_where`.
- Erwartet: Keine Szene (`sc: ""`), Hinweis „Waiting for <Name von b> to arrive...“, `qh: "museum_donation_wanted"`, `qloc: -7777`,
  `mp_lab_qtarget` `loc: -7777`. Log a „scene museum_donation_wanted waits for the partner (quest area held)“. Nach Schritt 5 hat sich `tx` geändert
  (Figur frei, nicht eingefroren). `mp_lab_story museum_donation_wanted "" …` `seen: false`, Quest weiter Etappe 0 und nicht erledigt.

### Q2 Partnerin kommt: Start auf beiden, Quest einmal weiter
- Schritte: Nach Q1, a bleibt im Museumseingang. Gold G notieren (`mp_lab_where`). `lab.sh cmd b "goto museum_entry"`; alle 2 s
  `mmapi.py a mp_lab_intro` und `mmapi.py b mp_lab_intro` (bis `sc` gesetzt), dann Szene mit `lab.sh key a e` bzw. `lab.sh key b e` im Wechsel
  durchspielen. Danach `mp_lab_story museum_donation_wanted museum_donation_wanted "" ""` auf a und b, 20 s später `mp_lab_where` beider.
- Erwartet: Innerhalb etwa 2 s nach Ankunft Szene auf beiden (`sc` gleich, `n` folgt). Log a „quest area scene released“, „starts on both“;
  Log b „started with the partner“. Davor `qloc` zurück auf L (nicht -7777). Danach `seen: true` beide, Quest erledigt (`done: true`, stage „none“) auf
  beiden, Gold G+100 auf beiden, nicht G+200. Die Szene läuft nicht ein zweites Mal beim Verlassen und Betreten.

### Q3 Bereich oder Raum verlassen gibt frei
- Schritte: Wie Q1 Schritt 1-4 (b auf der Farm). a verlässt den Museumseingang durch die Tür (zu Fuß oder `lab.sh cmd a "goto farm"`);
  nach 2 s `mmapi.py a mp_lab_intro` und `mmapi.py a mp_lab_qtarget museum_donation_wanted`. Dann `lab.sh cmd a "goto museum_entry"` erneut, 3 s warten.
- Erwartet: Nach dem Verlassen `qh` undefiniert, `loc` wieder L. Beim erneuten Betreten wieder Hinweis und `qh` gesetzt (kein Dauerblinken: der Hinweis
  höchstens alle 10 s). Zweiter Hinweis ändert nichts an der Quest.

### Q4 Verbindung weg: Szene spielt allein
- Schritte: Wie Q1 Schritt 1-4. `kill "$(cat ~/.cache/mistria-lab/b/relay.pid)"`; 5 s warten; `mmapi.py a mp_lab_intro` und Bildschirmfoto a.
- Erwartet: Innerhalb etwa 3 s `qh` undefiniert, `loc` wieder L, die Szene startet auf a von selbst (Quest-Prüfung im nächsten Bild), kein Hinweis
  mehr; nach der Szene Quest erledigt, Gold +100 einmal.

### Q5 Rollenwechsel und Titelbild räumen auf
- Schritte: Wie Q1 Schritt 1-4. (a) `mmapi.py a mp_lab_role off`; 1 s warten; `mmapi.py a mp_lab_qtarget museum_donation_wanted`; `mmapi.py a mp_lab_role host`.
  (b) Erneut Q1 Schritt 4, dann `mmapi.py a mp_lab_to_title`; im Spiel „Continue“ (`lab-up.sh`-Weg), `mmapi.py a mp_lab_qtarget museum_donation_wanted`;
  `lab.sh cmd a "goto museum_entry"` ohne verbundene Partnerin (b noch aus).
- Erwartet: (a) `loc` L schon nach 1 s, kein -7777 mit Rolle off. (b) Nach dem Neuladen `loc` L; ohne Partnerin startet die Szene sofort
  (nicht -7777, kein Dauer-Warten bis zum Neustart des Spiels).
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): (a) OK: mit Rolle aus ist `loc` nach 1 s wieder L, die Szene startet allein. (b) nicht gelaufen.

### Q6 Ein fremdes Szenenende zahlt die Quest nicht aus
- Schritte: Wie Q1 Schritt 1-4 (a hält). Auf a eine kurze, noch nicht gesehene, nicht quest-bezogene Szene per Konsole abspielen (z. B. `lab.sh cmd a "mist run <szene>"`;
  Name noch auszusuchen, `beach_secret` aus G3 ist ungeprüft), Ende abwarten. `mp_lab_story "" museum_donation_wanted "" ""` auf a.
- Erwartet: Quest bleibt Etappe 0, nicht erledigt, Gold unverändert (kein Auszahlen über `arbitrary_quest_to_progress`). Während der Szene `qh` undefiniert, `loc` L.

### Q7 Rückfall, Gespräche und andere Quests
- Schritte: (a) G1-G4 und H1 erneut (Auslöser-Szenen und gemeinsamer Start im selben Raum unverändert). (b) Beide im Museumseingang, dann erst die Quest starten:
  Szene startet sofort auf beiden ohne Warten. (c) Eine zweite Quest mit eigenem Quest-Bereich im selben Raum, während die erste hält (nur wenn eine solche Paarung gefunden wird):
  die zweite spielt allein wie bisher, es entsteht kein Hin und Her (`qh` bleibt bei der ersten). (d) Solo: `mp_lab_role off` auf a, Quest-Szene betreten.
- Erwartet: (a) wie in den Einzeltests. (b) Log „starts on both“, ohne „waits“. (c) kein Flackern, kein Ruckeln. (d) Szene sofort, kein Hinweis.

## Haus und Deko (Zweig feat/housing)

Alle Tests: noch nicht im Labor gelaufen, Zweig gebaut ohne Spielstart. Vorbereitung: Zweig deployen (nur Labor), `tools/lab-up.sh`, beide
`mmapi.py <a|b> mp_lab_farm`. Nach jedem Schritt `tools/lab.sh log a 300 | grep -E "\[MT\]|failed|error"` (und b); jede neue `failed`-Zeile
zuerst beheben. Zustand: `mp_lab_flags` (farm_expanded, home, upper, variant, wallpapers, floorings, recipe_bridge, recipe_stairs, scrolls),
`mp_lab_rugs`, `mp_lab_table <cx> <cy>`. Änderungen am Haus mit `mp_lab_house <was> <wert>` (zahlt nichts, nimmt kein Material).

### HU1 Hausfassade
- Schritte: a `mp_lab_house variant adobe_one` (snake_case wie `variant` aus `mp_lab_flags`; anderer Name als der aktuelle); 3 s warten; b `mp_lab_flags`.
  b betritt danach das Haus und verlässt es; Screenshot b (`lab.sh shot b`) der Farm. Danach Tag schlafen lassen.
- Erwartet: b `variant` gleich a, ein Hinweis bei b „{name} gave the house a new look.“ (genau einer); Fassade nach dem Wiederbetreten neu;
  nach dem Morgen unverändert. Ob die Fassade ohne Raumwechsel sofort neu gezeichnet wird: ungeprüft.

### HU2 Hausausbau und Obergeschoss
- Schritte: a `mp_lab_house upgrade 1`, danach `mp_lab_house upper`, Gold vorher und nachher auf beiden (`mp_lab_where`).
- Erwartet: b `home` 1, dann `upper` true, je ein Hinweis („upgraded the house.“, „built the upper floor.“); Gold ändert sich durch den Aufruf nirgends
  (der Aufruf zahlt nicht). Mit echtem Kauf bei a: Gold und Material nur bei a, Gold bei b unverändert (nur der Käufer zahlt).

### HU3 Hoferweiterung
- Schritte: a `mp_lab_house expand`; b `mp_lab_flags`.
- Erwartet: b `farm_expanded` true, ein Hinweis „{name} expanded the farm.“; bei einer zweiten p_hm-Meldung (Morgen) kein weiterer Hinweis.

### HU4 Rezept-Schriftrolle genau einmal
- Schritte: b hat weder FarmBridge noch Stairs (`mp_lab_flags` → `recipe_bridge`, `recipe_stairs` false); a erweitert den Hof (HU3).
  Danach `mp_lab_count crafting_scroll` bei b (Wert vorher merken). Wiederholen mit Obergeschoss (`recipe_stairs`).
- Erwartet: b bekommt je eine Schriftrolle (+1) und den Hinweis „{name} shared a recipe scroll with you.“; ein zweites p_hm (Morgen) gibt keine
  weitere. Kennt b das Rezept schon (`recipe_bridge` true), gibt es keine Schriftrolle. Bei a ändert sich nichts. Volles Inventar bei b:
  ob die Schriftrolle am Boden landet, ungeprüft.

### HU5 Tapete und Boden im selben Raum
- Schritte: a und b stehen im selben Hausraum. a `mp_lab_house wallpaper spring_pink`, danach `mp_lab_house flooring <Bodenname aus mp_lab_flags.floorings>`.
- Erwartet: bei b wechselt der Raum nach höchstens 3 s ohne Verlassen des Raums (Screenshot b), kein zusätzlicher Gegenstand am Boden von b
  (`mp_lab_ground_all`). Steht b in einem anderen Raum, erscheint die Tapete beim Betreten. Mitten im Spiel zeichnet `apply_wallpaper` neu: ungeprüft
  (das Spiel ruft es selbst mitten im Spiel auf, AriFsm.gml:2693).

### HU6 Teppich live
- Schritte: a `lab.sh cmd a "add_item basic_area_rug_yellow 1"`, Teppich im Westflügel setzen (`mp_lab_use`), 3 s warten; b im selben Raum
  `mp_lab_rugs`. Dann a entfernt ihn (`mp_lab_rug_erase <cx> <cy>`, gibt keinen Gegenstand zurück), 3 s warten, `mp_lab_rugs` bei b und `mp_lab_ground_all` bei b.
- Erwartet: b sieht den Teppich ohne den Raum zu verlassen, `mp_lab_rugs` auf beiden gleich; nach dem Aufheben bei b weg, bei b kein Gegenstand am
  Boden (a bekommt vom Helfer nichts zurück). Lage des Teppichs (erste Zelle gleich der linken oberen) ungeprüft; Abweichung zeigt `mp_lab_rugs`.

### HU7 Kein Echo
- Schritte: nach HU6 stellt b einen Stuhl (`add_item`, `mp_lab_use`) und wartet 10 s; danach `mp_lab_rugs` auf beiden.
- Erwartet: Teppich bleibt auf beiden, kein doppelter Teppich, keine rspawn/rgone-Schleife im Log (`grep -c rspawn` ändert sich nicht ohne neue Aktion);
  der Stuhl erscheint bei a.

### HU8 Dinge auf dem Tisch live
- Schritte: a stellt `basic_table_oak`, legt ein Deko-Stück darauf (ein kleines Stück, das auf Möbel passt; Name aus `mp_lab_table <cx> <cy>`
  ablesen, ungeprüft welches passt). 3 s warten; b `mp_lab_table <cx> <cy>`. Dann `mp_lab_table_erase <cx> <cy>` bei a.
- Erwartet: b zeigt dieselben Dinge (`things`, `rendered` gleich der Zahl), nach dem Entfernen bei b leer, bei b kein Gegenstand am Boden. Am Tisch
  von b liegt das Ding sichtbar (`rendered` > 0): ungeprüft. Gleichzeitiges Bearbeiten desselben Tisches: der Letzte gewinnt.

### HU9 Tisch mit Inhalt neu gestellt
- Schritte: a stellt einen Tisch mit zwei Dingen, b im Raum sieht sie. a hebt den Tisch auf (Pick) und stellt ihn wieder hin.
- Erwartet: beim Aufheben verschwinden Tisch und Dinge bei b (gone), bei b nichts am Boden (`mp_lab_ground_all`); die Dinge fallen bei a auf den
  Boden, der neue Tisch ist bei beiden leer. Legt a sie wieder auf, kommen sie per csub bei b an; `mp_lab_table` auf beiden gleich, keine Doppelungen.

### HU10 Allein spielen
- Schritte: `lab.sh` nur Instanz a, ohne Verbindung. `mp_lab_house variant adobe_one`, Teppich setzen und aufheben, Tisch belegen.
- Erwartet: Spiel wie ohne Mod: kein Hinweis, keine Schriftrolle, keine `failed`-Zeile; `mp_lab_rugs` zeigt die Teppiche des Raums.

### HU11 Speicherstand ohne Mod
- Schritte: nach HU1 bis HU9 beide Spielstände speichern (schlafen), Spiel ohne Mod starten (`mods` leer, nur Labor).
- Erwartet: beide Stände laden, Haus, Teppiche und Tisch unverändert. Das Mod schreibt keine neuen Spielstandfelder.

### HU12 Eigenes Zimmer, eigenes Bett (nur Prüfung nach feat/bed)
- Kein Bau in diesem Zweig. Nach feat/bed: a und b stellen je ein Bett; Verhalten beim Einschlafen und mit feat/marry (Ehepartner-Bett) abgleichen
  (ungeprüft). Absprache mit feat/marry vor dem Test.

## Heirat (Zweig feat/marry, Version 5.1.0) – noch nicht im Labor gelaufen

Alle Fälle sind **noch nicht im Labor gelaufen**. Vorher: mod/gml/MpLab.gml (neue Hilfen `mp_lab_marriage`, `mp_lab_bond`, `mp_lab_bond_reset`, `mp_lab_ask`, `mp_lab_popup`, `mp_lab_cal_pick`, `mp_lab_give`) bereitstellen, `tools/deploy.sh`, `tools/lab-up.sh`, dann `tools/lab.sh cmd a "mmapi agent on"` und `tools/lab.sh cmd b "mmapi agent on"`. Beide auf der Farm, nebeneinander (`mp_lab_farm`), beide wach. Zurücksetzen vor jedem Fall: `tools/mmapi.py a mp_lab_bond_reset` und `tools/mmapi.py b mp_lab_bond_reset` (nur Labor, kein Spielerknopf). Zum Lesen: `tools/mmapi.py <a|b> mp_lab_marriage` (Felder bond, out, inq, cal, wed, ring, scroll, recipe, partner mb/mwd/mv). Fenster schließen: `tools/mmapi.py <a|b> mp_lab_popup yes|no`. Wartezeiten 3 s zwischen Befehlen.

### M1 Ask Out: Ja, Nein, keine Antwort
- Schritte: 1. `tools/mmapi.py a mp_lab_ask a 9` (leere Hand, Slot 9 leer lassen) → „asked“. 2. 3 s warten. Auf b ein Fenster „{a} would like to start dating you.“ (`tools/lab.sh shot b`), `tools/mmapi.py b mp_lab_popup yes`. 3. 3 s warten. `mp_lab_marriage` auf a und b. 4. Reset auf beiden, Wiederholung mit `mp_lab_popup no` auf b. 5. Reset, Wiederholung, auf b nichts tun, 70 s warten (`mp_lab_marriage` auf a: out leer). 6. Ohne Reset nach Schritt 3 erneut `mp_lab_ask a 9` auf a und auf b.
- Erwartet: Schritt 3: beide bond.b "dating", gleiches bond.v (1), beide scroll 1 (Rezeptrolle), a und b zeigen Toast „You and {} are dating now.“. Schritt 4: bond "none", a zeigt „{} isn't ready yet.“. Schritt 5: a zeigt „{} didn't answer.“ nach 60 s; b hat die Frage nach 10 s ohne ruhigen Moment (z. B. Menü offen) als Nein beantwortet. Schritt 6: „cannot ask out“ auf beiden. Die Rolle wird genau einmal gegeben, auch beim Wiederholen (sc bleibt true, scroll bleibt 1).
- Zusatz Fenster zu ohne Knopf: Reset, `mp_lab_ask a 9`, auf b das Fenster mit Escape (und im zweiten Lauf mit einem Klick neben das Fenster) schließen. Erwartet: a zeigt sofort (nicht erst nach 60 s) „{} isn't ready yet.“, b hat kein offenes Fenster und `inq` leer, eine neue Frage ist gleich möglich.

### M2 Antrag mit Ring: Ring genau einmal weg, Rezept wieder gesperrt
- Schritte: 1. Reset, `mp_lab_bond dating 0` auf a (setzt beide). 2. `tools/mmapi.py a mp_lab_give engagement_ring 2` → 2. Ring in Slot, `mp_lab_marriage` auf a (ring 2). 3. Versuch Geschenk: `tools/mmapi.py a mp_lab_partner_give <slot>` → „cannot give“. 4. `tools/mmapi.py a mp_lab_ask p <slot>`. 5. 3 s, `tools/mmapi.py b mp_lab_popup yes`. 6. 3 s, auf a öffnet der Kalender (`mp_lab_marriage` calendar true); `tools/mmapi.py a mp_lab_cal_pick 7`, dann `tools/mmapi.py a mp_lab_popup yes`. 7. 3 s, `mp_lab_marriage` auf a und b.
- Erwartet: Schritt 3: „cannot give“ (Ring wird nicht verschenkt). Schritt 6: Kalender zeigt „Select Your Wedding Day“ und die Spiel-Sperrtage; `mp_lab_cal_pick 1` liefert „filtered out“. Schritt 7: beide bond.b "engaged", gleiches wd (heute + 7) und v, ring auf a 1 (genau einer weniger), recipe false, `wedding_date_game` unverändert (nicht gesetzt), beide Toast „Your wedding is on {}.“. Nein von b (Schritt 5): ring bleibt 2, bond bleibt "dating", a zeigt „isn't ready yet“. Kalender mit Escape schließen: ring bleibt 2, bond bleibt "dating", der Antrag geht erneut.

### M3 Datum im Kalender
- Schritte: wie M2 bis Schritt 6. Dann `tools/mmapi.py a mp_lab_cal_pick N` mit N = 4, 5, 14, 15 und einem Sperrtag (Frühling 14, Fest, Geburtstag des Fragenden, jeweils per `lab.sh cmd a "clock ..."` oder passendem N).
- Erwartet: 4 und 15 „filtered out“; 5 und 14 „picked“; ein Sperrtag „filtered out“. Der Partnergeburtstag ist nicht gesperrt (ungeprüft, siehe MODLOG). `ARI.proposal_date` bleibt nach jedem Filteraufruf auf dem alten Wert (`tools/mmapi.py a ARI.proposal_date` vorher und nachher gleich).

### M4 Hochzeitstag: beide da, einer fehlt, „Not yet“
- Schritte: 1. Reset, `tools/mmapi.py a mp_lab_bond engaged 0` (Hochzeitstag heute), auf b zusätzlich nichts. 2. Beide nebeneinander (<= 96 px), 3 s warten (Takt 30 Bilder). Auf beiden: Toast „Today is your wedding day! Meet {}.“, dann Fenster `{} and you. Ready to say "I do"?`. `mp_lab_popup yes` auf a und b. 3. 3 s: `mp_lab_marriage` auf a und b. 4. Reset, wie 1, aber b geht in ein anderes Gebäude (`mp_lab_enter`): kein Fenster. 5. Reset, wie 1, beide da: b `mp_lab_popup no`. 6. 5 s: `mp_lab_marriage` beider. 7. Am selben Tag erneut nebeneinander stehen. 8. Neuer Tag (`lab.sh cmd a "new_day"`), erneut nebeneinander.
- Erwartet: Schritt 3: beide bond.b "married", gleiches v, Kuss oder Herz bei beiden, Toast „You and {} are married!“. Schritt 4: kein Fenster, bond bleibt "engaged". Schritt 5/6: beide bond "engaged", cool gleich heute, a zeigt „isn't ready yet“. Schritt 7: keine neue Frage (höchstens einmal pro Tag). Schritt 8: die Frage kommt wieder. Läuft das Fenster beim Host ohne Antwort, ist es nach 60 s weg (wed leer, cool heute). Sagt b „Not yet“, während das Fenster beim Host noch offen ist (Schritt 5 ohne dass a vorher antwortet), verschwindet das Fenster beim Host von selbst (`inq` leer). Nach der Ehe am nächsten Morgen, beide wach: Toast „Good morning, {}.“ mit Herz, einmal pro Tag. Im Co-op-Reiter steht bei „Partner“ „Married to {}“ (vorher „Dating {}“, „Engaged to {} (wedding {})“, „Not together“).

### M5 Spielstand der Ehe ohne den Mod laden, ohne Spielfehler
- Schritte: 1. Nach M4 beide in der Ehe, Tag beenden (Spielstand wird gespeichert). 2. Ordner des Mod-Spielstands ansehen: die Zusatzdatei dieses Spielstands (`mmapi_modsave_file`, Pfad aus dem Spielprotokoll) enthält `bond` mit b "married". 3. Spiel beenden, den Mod abschalten (MOMI-Mod nicht laden) und denselben Spielstand starten. 4. `tools/lab.sh cmd a "npc status juniper"` (oder `mp_lab_npc juniper`), `ARI.wedding_date` lesen, Hochzeitstag abwarten (`clock jump`). 5. Mod wieder an, laden, Rolle wählen.
- Erwartet: Schritt 3: Spielstand lädt ohne Fehler. Schritt 4: kein Juniper-Status „spouse“ oder „fiance“, `wedding_date` unverändert (nie vom Mod gesetzt), keine Hochzeitsszene. Schritt 5: die Zeile „Partner“ zeigt wieder „Married to {}“ und Zähler v wie vorher; ein Spielstand ohne Datei zeigt „Not together“, auch wenn der vorige Spielstand verheiratet war.

### M6 Gast ist mit einer Figur verlobt oder verheiratet: Antrag gesperrt
- Schritte: 1. Reset. Auf b eine Figur zur Verlobten machen: Konsolenbefehl dafür ist ungeprüft; sonst `T2R.write("adeline_status", "fiance")` per `tools/mmapi.py b` (Ausdruck) im Labor. 2. `tools/mmapi.py b mp_lab_marriage` (npc_taken true). 3. `tools/mmapi.py a mp_lab_ask a 9`. 4. Auf a Figur-Status prüfen: `tools/mmapi.py a mp_lab_npc adeline`. 5. Reihenfolge umgekehrt (Fragender mit Figur).
- Erwartet: Schritt 3: a zeigt die Frage, b antwortet automatisch Nein (a: „isn't ready yet“, b: nichts sichtbar), bond bleibt "none". Schritt 5: „cannot ask out“. Der Status der Figur und `ARI.fiance()` ändern sich nie (nichts wird abgebrochen). Dating-Figuren (nicht verlobt) sperren nichts.

### M7 Solo spielen: nichts sichtbar, kein neuer Wert
- Schritte: 1. `tools/mmapi.py a mp_lab_role off` (oder ohne Rolle laden). 2. Im Co-op-Reiter nachsehen. 3. Spielstand speichern, die Zusatzdatei ansehen. 4. `tools/mmapi.py a mp_lab_marriage` und Ring in der Hand halten, einen Tag spielen.
- Erwartet: Im Co-op-Reiter keine Zeile „Partner“. Es gibt keine Partner-Gestalt, also weder „Ask Out“ noch „Discuss“. Die Zusatzdatei hat kein `bond`, wenn nie etwas gesetzt wurde (nur role, join_code, host_ip). Kein Toast, keine Rezeptrolle, keine zusätzliche Last (Tick-Kosten `mp_lab_session` perf.tick_us_avg wie vorher).

### M8 Nachlauf und gleichzeitige Fragen
- Schritte: 1. Reset. Beide gleichzeitig `tools/mmapi.py a mp_lab_ask a 9` & `tools/mmapi.py b mp_lab_ask a 9`. 2. 5 s warten, `mp_lab_marriage` beider. 3. Einer öffnet das Co-op-Menü (Frage kommt, kein ruhiger Moment): 12 s warten.
- Erwartet: Schritt 2: bond "none" oder "dating" auf beiden gleich (nie verschieden), kein Fenster hängt offen. Schritt 3: die Frage zählt nach 10 s als Nein, der Fragende erhält „isn't ready yet“, nach dem Schließen des Menüs kommt keine spätere Frage mehr. Ein verpasstes Ereignis heilt der Zähler: `mp_lab_bond` nur auf einer Seite per `mp_lab_marriage`-Vergleich nach 5 s gleich (partner.mv gleich bond.v).

## Heirat Welle 2 (Zeremonie, Tagesgeschenk, Bindung an den Partner) – noch nicht im Labor gelaufen

Alle Fälle **noch nicht im Labor gelaufen**. Voraussetzungen wie bei M1 bis M8. Zusätzliche Felder in `mp_lab_marriage`: `show` (Zeremonie: ph, frozen, faded, music, kissed, toasted), `sready`, `retry`, `bonds`, `ready`, `world`, bond.pn, bond.wid, bond.gd (Tag des letzten Geschenks). Zum Setzen des Hochzeitstags: `tools/mmapi.py a mp_lab_bond engaged 0`. Bildschirm prüfen: `tools/lab.sh shot a` und `shot b`.

### M9 Zeremonie auf beiden Bildschirmen
- Schritte: 1. Reset beider. `mp_lab_bond engaged 0` auf a. Beide nebeneinander. 2. Fenster mit `mp_lab_popup yes` auf a und b beantworten. 3. Sofort alle 2 s `tools/lab.sh shot a` und `shot b` (etwa 10 Bilder), dazu `mp_lab_marriage` auf a und b (Feld show.ph). 4. Nach 15 s noch einmal `mp_lab_marriage` und ein Bild.
- Erwartet: beide Bildschirme blenden ab (schwarz), der Host steht beim Einblenden neben der Gästin (Abstand etwa 16 px), die Musik wechselt zu „Joined Light“ (Ton im Labor nur per Pegel oder Protokoll prüfbar), danach küssen beide mit Herzen und Teilchen, Toast „You and {} are married!“ genau einmal. show.ph läuft wait, out, in, kiss, tail. Nach etwa 8 s nach dem Kuss: show leer, kein Schwarz, Figur frei beweglich, die Ortsmusik spielt wieder. bond.b "married" auf beiden mit gleichem v.
- Ungeprüft (hier prüfen): FMOD-Pfad „Music/Events/Joined Light“ außerhalb einer Szene, ob `MUSIC_PLAYER.refresh()` die Ortsmusik zurückgibt, Einfrieren und Freigeben der Figur über `PlayerState.Cutscene`, Versetzen über Wegfinder und Teleport, Kussreichweite des Gasts (48 px).

### M10 Zeremonie bricht sauber ab: Verbindung weg, Solo, Szene
- Schritte: 1. Wie M9 bis zum Schwarzbild (Schritt 2, 1 s später). Auf b `tools/mmapi.py b mp_lab_role off` (Solo). 2. Reset, wie M9, diesmal `tools/lab.sh` den Prozess von a trennen lassen: Relay-Verbindung von a kappen (`tools/lab.sh cmd a "mmapi mp_lab_role off"`). 3. Reset, wie M9, während der Zeremonie auf a das Spielmenü (Pause) öffnen. 4. Reset, wie M9, während der Zeremonie auf a eine Szene starten (`mp_lab_story` oder Schlafen am Bett).
- Zusatz (Review): 5. Wie M9, in der Nachspielzeit (nach dem Kuss, Musik läuft noch) durch eine Tür gehen oder `mp_lab_story` starten. 6. Ceremony mit `mmapi` einen Fehler provozieren ist nicht nötig, das Schwarzbild muss auch bei Fehler in einem Schritt enden (Protokoll „ceremony tick failed“).
- Erwartet Zusatz: Schritt 5: der Übergang der Tür oder Szene läuft mit eigener Überblendung zu Ende (kein Aufblitzen, kein Spiel-Schwarz hängt), die Figur wird von der Zeremonie nicht freigegeben, solange die Szene läuft.
- Erwartet: in allen Fällen binnen 2 Sekunden auf der betroffenen Seite show leer, Bildschirm nicht schwarz, Figur frei (kein Cutscene-Zustand, `obj_ari.fsm` Default), Musik wieder die des Ortes, kein Dauerton. bond bleibt "married" (die Zeremonie ist nur die Schau, nicht der Stand). Der andere Spieler beendet seine Zeremonie spätestens nach 1,5 s ohne Partner oder nach 25 s, mit Rückgabe von Bild, Figur und Musik. Der Toast „married“ kam genau einmal.

### M11 Tagesgeschenk einmal pro Tag und Spieler
- Schritte: 1. Beide verheiratet (nach M9 oder `mp_lab_bond married -1` auf a). Beide wach, verbunden. 2. 3 s warten. `mp_lab_marriage` auf a und b (bond.gd gleich dem Tageswert `day`). Inventar und Toast prüfen. 3. 10 s warten, nichts tun: kein zweites Geschenk. 4. Spiel auf a speichern, neu laden, wieder verbinden, 10 s warten. 5. `lab.sh cmd a "new_day"` (beide schlafen), morgen 5 s warten.
- Erwartet: Schritt 2: jeder erhält genau einen Gegenstand aus dem Becken (rose_tea, jasmine_tea, cup_of_tea, iced_coffee, hot_cocoa, lemonade, mixed_fruit_juice, golden_cookies, big_cookie) und den Toast „{} left something for you.“ (Gegenstand liegt im Inventar oder am Boden, wenn voll). Schritt 3: nichts Neues. Schritt 4: kein zweites Geschenk am selben Tag (bond.gd bleibt), Schritt 5: am neuen Tag je ein neues. Ist der Partner nicht verbunden (Relay getrennt), wird nichts gesendet und bond.gd bleibt alt, bis beide wieder da sind. Dating oder Verlobt: nie ein Tagesgeschenk. Ein `dg`-Geschenk vor der Ehe wird verworfen (kein Toast, kein Gegenstand).
- Ungeprüft: Ausgewogenheit des Beckens, `LiveItem(...).serialize()` und `try_string_to_item_id` für alle neun Namen (ein unbekannter Name schickt nichts).

### M12 Zeitablauf und „busy“: dieselbe Hochzeit am selben Tag erneut
- Schritte: 1. Reset, `mp_lab_bond engaged 0`, beide nebeneinander. 2. Fenster auf a: ja. Auf b nichts tun, 60 s warten. 3. `mp_lab_marriage` auf a (retry, cool). 4. 100 s warten (ein Tag im Spiel bleibt gleich). 5. Wie 1 und 2, doch auf b das Co-op-Menü oder Inventar offen halten, wenn die Frage kommt: Antwort „busy“. 6. Menü schließen, 100 s warten.
- Erwartet: Schritt 3: weder wed noch cool auf „heute“ gesetzt, retry gesetzt (etwa 90 s nach dem Ende). Schritt 4: erneute Frage, Zeremonie startet nach „Ja“ beider. Schritt 5: a zeigt „{} is busy right now.“ (nicht „isn't ready yet“), bond bleibt "engaged", cool nicht heute gesetzt. Schritt 6: neue Frage nach etwa 90 s. Ausdrückliches „Not yet“ (mp_lab_popup no auf b) setzt weiter cool = heute: keine neue Frage am selben Tag, am nächsten Tag ja.

### M13 Bindung an den Partner: falscher Name oder andere Farm wird ignoriert
- Schritte: 1. Beide verheiratet, speichern, `tools/mmapi.py a mp_lab_marriage` (bond.pn, bond.wid, bonds). 2. Zusatzdatei des Spielstands von a (`mmapi_modsave_file`) sichern, dann den Namen des Partners in `bonds[0].pn` ändern, Spiel neu laden. 3. Wie 2 mit geändertem `wid`. 4. Joinerin verbindet sich mit einem anderen Host-Spielstand (neue Farm), Host-Zeile „Partner“ im Co-op-Reiter ansehen.
- Erwartet: Schritt 2 und 3: der Eintrag passt nicht zum Partner, die Zeile „Partner“ zeigt „Not together“, es erscheinen weder Gruß noch Tagesgeschenk noch Ask Out-Sperre durch den fremden Stand; der alte Eintrag steht danach unverändert in `bonds` (nicht überschrieben), ein neuer Eintrag für das neue Paar entsteht nur, wenn etwas gesetzt wird. Schritt 4: neuer Spielstand startet bei „Not together“, bond.b "none". Wieder das ursprüngliche Paar: der alte Stand ist wieder da („Married to {}“). Ältere Host-Version ohne mpn und wid (nicht prüfbar im Labor, nur mit alter Datei): kein Abgleich, bond.ready false, keine Fenster.

### M14 Ehe ist dauerhaft, nur der Labor-Reset geht zurück
- Schritte: 1. Beide verheiratet. 2. Im Co-op-Reiter nach „Divorce“, „Break up“ oder Ähnlichem suchen. 3. `tools/mmapi.py a mp_lab_ask a 9`, `mp_lab_ask p 0`. 4. Reset nur auf a: `mp_lab_bond_reset`, 10 s warten, `mp_lab_marriage` auf a und b. 5. Reset auf b.
- Erwartet: Schritt 2: kein Eintrag. Schritt 3: „cannot ask out“ und „cannot propose“. Schritt 4: bond.v auf a um 1000000 höher, b zeigt noch "married", a bleibt "none" (der Stand von b gilt wegen niedrigerem v nicht), kein Toast. Schritt 5: beide "none", Gruß und Tagesgeschenk hören auf.

### M15 „Married“-Toast nur einmal, Name großgeschrieben
- Schritte: 1. Wie M9, `mp_lab_marriage` auf a zu Beginn und nach dem Kuss. 2. Danach `mp_lab_bond married` mit höherem v nur auf b (kein `mpb` an a), 5 s warten (Abgleich über mv). 3. Während der Zeremonie auf a den Spielernamen des Partners leeren (Ersatzname benutzt), Gruß am nächsten Morgen.
- Erwartet: Schritt 1: Toast „You and {} are married!“ je Seite genau einmal. Schritt 2: kein zweiter Toast auf a (bond.b war schon "married", v wird nur angeglichen). Schritt 3: steht der Ersatzname am Satzanfang, beginnt er groß („Your partner …“); mitten im Satz bleibt er klein („… your partner“).

### M16 Zeremonie während Menüs und Dialogen
- Schritte: 1. Wie M9, aber auf a das Menü so lange offen lassen, bis die Fenster beantwortet sind (Inventar offen), dann Menü schließen. 2. Menü bis nach 3 s offen halten (länger als 180 Bilder).
- Erwartet: Schritt 1: die Zeremonie wartet (show.ph "wait"), startet, sobald a frei ist; kein Abblenden mit offenem Menü. Schritt 2: nach 3 s Wartezeit wird die Zeremonie übersprungen: bond bleibt "married", Kuss oder Herz wie in Welle 1 (Rückfall), Toast genau einmal, show leer, kein Schwarzbild.

### M17 Zeremonie und Welt-Abgleich der Joinerin: kein Schwarzbild, keine eingefrorene Figur
- Schritte: 1. Reset, `mp_lab_bond engaged 0`, beide nebeneinander, b ist Joinerin. 2. Auf b gleich nach dem Beitritt oder dem Aufwachen (`mp_lab_marriage` auf b: world/`resync_wait` noch größer 0 oder Datei `mp_apply_world` im Sitzungsordner), Fenster mit `mp_lab_popup yes` auf a und b beantworten. 3. Wie 2, doch die Welt erst kommen lassen, wenn b schon schwarz ist (show.ph "out" oder "in"; Ankunft der Welt per `touch <Sitzungsordner>/mp_apply_world` mit gültiger `world_snapshot.json` auslösen). 4. Wie 3, dazu auf b `mp_lab_story` oder Schlafen am Bett starten, während die Welt gerade angewendet wird. Bilder: `tools/lab.sh shot b` alle 2 s.
- Erwartet: Schritt 2: show.ph bleibt "wait" (kein Abblenden), solange die Welt unterwegs ist; die Zeremonie startet erst danach, oder b fällt nach 3 s auf Kuss/Herz zurück (Welle 1), kein Schwarzbild. Schritt 3 und 4: show leer; sobald Reise, Szene und Schlaf vorbei sind, blendet das Bild wieder ein (kein Schwarz hängt, `restore` in `mp_lab_marriage` nur kurz belegt), die Figur ist frei (`obj_ari.fsm` Default), die Reise und die Szene behalten ihre eigene Überblendung (kein Aufblitzen mittendrin). Läuft die Szene lange, bleibt die Figur bis zu deren Ende in der Szene und wird nicht von der Zeremonie freigegeben. Toast „married“ genau einmal, bond "married" auf beiden.
- Ungeprüft (hier prüfen): ob die sofortige Reise des Welt-Abgleichs (`TAXI.taxi_player`, instant) die Figur `obj_ari` neu anlegt oder den Zustand Cutscene behält; ob `mp_world_apply_pending` (`resync_wait` größer 0) nach dem Beitritt zu lange wartet (Rückfall nach 3 s ist gewollt).

## Einrichtung per Doppelklick und Versionsabgleich (Zweig feat/winsetup, PLAN-NATIVE Punkt 11)

Alle Tests dieses Abschnitts: **noch nicht im Labor gelaufen.** Die Setup-Skripte wurden nur auf Linux mit PowerShell 7.7.0 auf
Syntax geprüft und in ihren Windows-freien Teilen (Spielordner aus `libraryfolders.vdf`, MOMI-Erfolgszeilen, Prüfsumme)
trocken gelaufen.

### V1 Gleiche Version: kein Hinweis
- Schritte: `tools/lab-up.sh` (a = Host, b = Joinerin, verbunden), 30 s warten. `tools/lab.sh log 200` auf a und b ansehen,
  `lab.sh shot a` und `lab.sh shot b`. Danach `~/.cache/mistria-lab/a/data/FieldsOfMistria/momi_mp/remote.json` (b: dasselbe) prüfen.
- Erwartet: `remote.json` jedes Spielers enthält beim Partner `"mver":"5.2.0-beta1"` (Feld `mv` ist der Paarstand-Zähler der Hochzeit, nicht die Version). Kein Toast im Bild, im Log keine Zeile
  „partner runs mod version“.

### V2 Verschiedene Version: ein Hinweis je Seite, Spiel läuft weiter
- Schritte: `tools/mmapi.py b mp_lab_fake_version 5.0.9` (b sendet jetzt 5.0.9, vergleicht aber mit der echten Konstante). 5 s warten.
  `lab.sh shot a`, `lab.sh log 50` auf a. Dann 30 s warten, noch einmal `lab.sh shot a`, Logzeilen zählen. Dann
  `tools/mmapi.py a mp_lab_fake_version 5.1.1`, 5 s warten, `lab.sh shot b` und Log b. Zum Schluss `tools/mmapi.py a mp_lab_where`
  und `tools/mmapi.py b mp_lab_where` (Spiel reagiert, Uhr läuft).
- Erwartet: Auf a erscheint genau einmal der Toast „Your co-op mod doesn't match <Name von b>'s. Install the same package on both
  PCs.“ (in der Toast-Box im Spielstil, nicht abgeschnitten). Log a: genau eine Zeile „partner runs mod version '5.0.9', ours is 5.2.0-beta1“,
  auch nach 30 s keine zweite. Auf b erscheint der Toast erst nach dem Fälschen auf a (a sendet 5.1.1), Log b: eine Zeile mit '5.1.1'.
  Vorher (nur b gefälscht) kein Toast auf b, weil a die echte 5.2.0-beta1 sendet. Beide Spieler laufen und handeln weiter (kein Block).
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK (Fotos).

### V3 Zurück auf die echte Version: kein neuer Hinweis, später anderer Wert wieder ein Hinweis
- Schritte: `tools/mmapi.py b mp_lab_fake_version ""` , 10 s warten, Log a prüfen. Dann `mp_lab_fake_version 5.0.8` auf b, 5 s warten.
- Erwartet: Beim Zurücksetzen kein Toast. Bei 5.0.8 (anderer Wert) ein zweiter Toast auf a.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK (Fotos).

### V4 Ältere Version ohne „mv“ (Partner sendet nichts)
- Schritte: Nur mit einem alten Paket auf einer Seite prüfbar (es sendet kein „mv“). Dann auf der neuen Seite Log und Bild ansehen.
- Erwartet: ungeprüft. Nach dem Code zählt ein fehlendes „mv“ als Abweichung (leerer Text ≠ „5.2.0-beta1“) und gibt den Toast und die
  Logzeile „partner runs mod version ''“.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): im Labor nicht prüfbar (braucht Bau ohne „mv“).

### V5 Hinweis wartet auf das Toast-Fenster
- Schritte: V2 wiederholen, aber `mp_lab_fake_version` setzen, während auf a ein Vollbildmenü offen ist (Esc, Journal).
- Erwartet: Der Toast erscheint nach dem Schließen des Menüs (nicht verloren, nicht doppelt). Ob das Toast-Menü beim offenen
  Journal fehlt, ist ungeprüft; sonst erscheint er sofort, und der Test zeigt nur „kein Absturz“.
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK (Fotos).

### W1 Setup.ps1 Trockenlauf auf Linux (Syntax und Teilfunktionen)
- Schritte: `~/.cache/pwsh/7.7.0/pwsh -NoProfile -Command '$e=$null;$t=$null;[void][System.Management.Automation.Language.Parser]::ParseFile("tools/windows/Setup.ps1",[ref]$t,[ref]$e);$e'` für Setup, Uninstall und Common.
- Erwartet: keine Fehler. (Am 05.12.2026 bestanden, Linux, PowerShell 7.7.0.)

### W2 Setup auf ihrem Windows-PC (nur dort möglich)
- Schritte: Paket mit `tools/package.sh upload` bauen. Auf ihrem PC entpacken, Fields of Mistria einmal gestartet und beendet,
  `Setup.bat` doppelklicken. Danach Spiel starten, Esc > Einstellungen > Co-op.
- Erwartet: Fenster zeigt 6 Schritte, „Fertig“, bleibt bis zur Taste offen. Backup-Ordner unter
  `%LOCALAPPDATA%\MistriaMultiplayer\backups\saves-<Datum>` mit den Spielständen. `<Spiel>\mods\Multiplayer` vorhanden.
  `%LOCALAPPDATA%\MistriaMultiplayer\momi-log.txt` enthält „Guessed Location: <Spielordner>“, „compile gate: OK“ und
  „1 mod(s) installed“. `mt-relay.exe` läuft ohne Fenster (Task-Manager), Verknüpfung „Mistria Co-op Helper“ im Autostart-Ordner
  (`shell:startup`). Im Spiel gibt es den Reiter „Co-op“, Status nicht „Co-op helper isn't running“.
  Ungeprüft (alles nur aus dem Code gelesen): ob die Windows-CLI von MOMI das Spiel selbst findet und ohne Tastenabfrage endet
  (`Console.ReadKey` bei umgeleiteter Eingabe wirft wie unter Linux), ob der Prozess `FieldsOfMistria` heißt (Spiel-läuft-Prüfung),
  ob die Zeile „Guessed Location“ unter Windows genauso ausgegeben wird, ob SmartScreen die Datei `mt-relay.exe` trotz
  `Unblock-File` beim Start prüft, ob ohne Firewall-Regel ihr Router mitspielt.
- Zweiter Lauf: `Setup.bat` noch einmal doppelklicken. Erwartet: MOMI wird nicht erneut geladen (Prüfsumme passt), Ergebnis gleich,
  kein zweites Relay, kein zweiter Autostart-Eintrag.
- Fehlerfall: Spiel laufen lassen, `Setup.bat` doppelklicken. Erwartet: rote Meldung „Fields of Mistria läuft noch“, nichts verändert.

### W3 Uninstall.bat auf ihrem Windows-PC
- Schritte: nach W2 `Uninstall.bat` doppelklicken, danach Spiel starten.
- Erwartet: Relay-Prozess weg, Autostart-Verknüpfung weg, `<Spiel>\mods\Multiplayer` weg, Reiter „Co-op“ nicht mehr im Spiel,
  Spielstände und Ordner `backups` unberührt. Ungeprüft: ob MOMI ohne Mods das Spiel wirklich zurücksetzt (sonst: Steam „Spieldateien überprüfen“).

## Über Steam verbinden (Zweig feat/steam)

Noch nicht im Labor gelaufen. Alles, was Steam selbst betrifft, geht nur mit zwei Steam-Konten auf zwei PCs (siehe
`docs/STEAM-TEST.md`); das Labor auf einem PC prüft nur, dass der UDP-Weg und das Menü unverändert sind.
Das Relay des Labors darf nie mit `--steam` laufen (ein zweiter Prozess würde sich bei Steam als das Spiel anmelden).

### S1 UDP-Weg unverändert (noch nicht im Labor gelaufen)
- Schritte: Labor wie bei A1/B1 hochfahren (Host a, Joiner b, IP und Code, Kästchen „Play over Steam“ aus). Zustände und
  Weltabbild wie in den Basistests prüfen.
- Erwartet: Verbindung, Weltabbild und Spielerzustände wie vor dem Zweig; `mp_status.json` von b `connected`; im Relay-Log
  keine Zeile `[STEAM]`; Relay-Tests `dotnet test` im Ordner `relay` grün.

### S2 Menü: Kästchen „Play over Steam“ (noch nicht im Labor gelaufen)
- Schritte: auf a im Co-op-Menü Host wählen, dann b Join. In beiden Menüs das Kästchen setzen und lösen; `mp_control.json`
  jeweils lesen (`steam`); bei gesetztem Kästchen sind Adresse und Port bei b ausgegraut („via Steam“), siehe SD-ST3 (ab Zweig feat/b48-steam; vorher verschwand die Zeile).
  Die Labor-Relays starten mit `host` und `join`, nicht mit `auto`: sie lesen das Kästchen nicht und melden sich nie bei Steam.
  Geprüft wird hier nur die Datei und die Menüzeile.
- Erwartet: `steam` in `mp_control.json` folgt dem Kästchen (`true`/`false`), `seq` steigt bei jeder Änderung, die IP-Zeile erscheint
  wieder, wenn das Kästchen gelöst ist; Aussehen wie die übrigen Kästchenzeilen. Ungeprüft: Optik im Spiel (Screenshot machen).

### S3 Meldung ohne Steam (im Labor gelaufen (06.12.2026), ohne Steam)
- Nur mit ausdrücklichem OK des Nutzers und nie, solange er spielt: braucht ein Relay im Modus `auto` (das Labor startet `host`/`join`),
  und die zweite Hälfte meldet sich wirklich als Fields of Mistria bei Steam an („spielt“ für alle Freunde).
- Schritte: Steam auf dem PC beenden. Im Labor b auf Join, Kästchen
  „Play over Steam“ setzen, Farm wählen; `mp_status.json` von b lesen. Danach Steam starten, aber keinen Freund im Spiel haben, und
  Farm erneut wählen.
- Erwartet: Ohne Steam meldet `mp_status.json` nach etwa 10 s `error` mit `detail: steam_off`, das Menü zeigt
  „Can't reach Steam. Start Steam, then choose your farm again.“. Mit Steam und ohne Freund im Spiel `steam_no_partner`
  („Can't find your partner on Steam. They need to be your Steam friend, with the game open.“). Das Relay versucht es danach
  weiter. Ungeprüft: Wortlaut im Spiel und ob der Text in die Zeile passt.
- Ergebnis 06.12.2026: OK ohne Steam (Labor-Relay `auto` mit Labor-HOME, Steam lädt nicht): `error`/`steam_off`, Text „Can't reach Steam. Start Steam. We'll connect as soon as it's up.“, IP-Zeile verschwindet mit dem Kästchen, Relay versucht weiter; Kästchen aus → wieder verbunden. Fall „Steam an, kein Freund“ braucht Steam.

### S4 Echtprobe zwischen zwei PCs (noch nicht gelaufen)
- Schritte: `docs/STEAM-TEST.md`, erst `steam-probe` (AppID 480), dann mit dem Spiel (AppID 2142790), dann Host/Join über Steam.
- Erwartet: Probe `RESULT: OK`; Beitritt über Steam lädt die Welt (Zeit notieren, Ziel unter 15 s); das Spiel zeigt auf dem PC mit Relay
  weiter „spielt Fields of Mistria“, und nach Spielende nicht länger als etwa zwei Minuten.
  Ungeprüft: alles an Steams Verhalten (siehe Liste in `docs/STEAM-TEST.md`).


### S5 Einladung über Steam (Zweig feat/steam-invite, im Labor gelaufen (06.12.2026), ohne Steam)
- Nur Regression im Labor: nichts davon darf sich bei Steam melden (das Labor-Relay läuft nie mit `--steam`). Prüfen: Co-op-Reiter bei Rolle Solo zeigt „Get Steam invites“ (ungetickt); bei Rolle host und Kästchen an die Zeile „Invite a Steam friend“, bei Kästchen aus nicht; Rolle join: keine Zeile. Tippen ohne Relay-Datei: Hinweis „Can't reach Steam. Check that Steam is running, then try again.“; mit `steam_friends.json` `{"rev":1,"friends":[]}`: „No Steam friends online“.
  Dateien in `lab.sh`-Ordner von Hand schreiben: `steam_friends.json` `{"rev":1,"friends":[{"name":"Anna","online":true,"playing":true}]}` – Liste zeigt „Anna (in game)“; Wahl schreibt `steam_invite_req.json` (`rev` 1, `index` 0, `seq`); `steam_invite_ack.json` `{"seq":<dieselbe>,"ok":true,"name":"Anna","why":""}` – Hinweis „Invite sent to Anna.“, ohne Antwort nach 5 s „Couldn't invite Anna. …“.
  Rolle off, Kästchen an: `mp_alive` entsteht und wird etwa alle 10 s neu geschrieben (ohne Kästchen nie). Statuszeile: ohne Kästchen „Playing solo“; mit Kästchen folgt sie `mp_status.json` (`state` idle, `role` off): `detail` `steam_waiting` → „Ready for Steam invites“, `steam_off` → „Can't reach Steam. …“, ohne `detail` → „Playing solo“, Relay aus → „Co-op helper isn't running“. `steam_invite.json` `{"seq":5,"from":"Max","token":true}`: Fenster „Join Max's farm?“ genau einmal; „Not now“ löscht die Datei (steht inzwischen eine andere `seq` darin, bleibt sie und ihr Fenster folgt), „Join“ setzt Rolle join und `mp_control.json` enthält `"invite":5`; ohne Token (`"token":false`) und ohne Code nennt das Fenster den Code und „Join“ öffnet erst das Code-Feld („Invite code (ask the host)“): Abbruch → nichts passiert, Rolle bleibt off; Code eingetippt → Code in der Co-op-Zeile, Rolle join, `"invite":5`. Datei vor „Join“ löschen (oder `seq` ändern): Hinweis „That invitation ran out. Ask your friend to invite you again.“, Rolle bleibt off. Relay (ohne gespeicherte Einladung) mit `"invite":5` bei Rolle join: Statuszeile zeigt denselben Text (`mp_status.json` state error, detail `invite_expired`). Rolle wechselt weg von join: kein `invite` mehr in der Datei.
- Erwartet: wie beschrieben, keine neue Zeile `failed` oder `runtime error` in `lab.sh log a|b 300`.
  Ungeprüft: alles im Spiel (Aussehen der Liste und des Fensters, Spaltenbreite, Namenslänge 16).
- Ergebnis 06.12.2026: Fehler, behoben. Ohne Steam: „Invite a Steam friend“ → „Can't reach Steam. Check that Steam is running, then try again.“; Solo mit Kästchen: `mp_alive`, Status `steam_off`. Einladung ohne Token und ohne Code: Fenster „You'll need …'s invite code.“, Join öffnet das Codefeld, Esc → Rolle bleibt off. Fehler 1: das E, das „Join“ antippt, stand als „e“ im Codefeld (3 von 3), der Code wurde abgewiesen; dasselbe bei jeder Co-op-Zeile, die man mit E öffnet („3e“); Fix 18bcbcd. Fehler 2: nach `invite_expired` blieb die Einladungsnummer in `mp_control.json`, auch nach Kästchen aus oder „Join a farm“; Fix 934a375. Danach: Codefeld leer, Join mit Code → `invite_expired` mit Text, Kästchen aus → verbunden.


## P3 Sofort-Sync: Haken statt Takt (Zweig feat/realtime, docs/PLAN-REALTIME.md)

Gilt für Quests, Museum, Welt-Fakten, NPC-Herzen und Geschenke, Heim und Deko, Abgabeboxen, Siegel. Die Spiel-Hooks markieren nur einen Bereich,
der vorhandene Poll macht Diff, Senden und Abgleich; der Zeittakt (60 Bilder, Fakten 180) bleibt als Netz. **Nichts davon ist im Spiel gelaufen.**

Vorbereitung: Zweig nur im Labor deployen (`tools/deploy.sh`), `tools/lab-up.sh`, `lab.sh cmd a|b "mmapi agent on"`. Zähler auf beiden zurücksetzen:
`tools/mmapi.py a mp_lab_probe true` und `tools/mmapi.py b mp_lab_probe true`.
Zeitmessung (Beispiel Gold-frei, Wert W lesen mit der Lesefunktion des jeweiligen Tests): in der Shell
`t0=$(date +%s%N); <Änderung auf a>; until [ "$(tools/mmapi.py b <Lesefunktion> ...)" = "$W" ]; do :; done; echo $(( ($(date +%s%N)-t0)/1000000 )) ms`.
Die Schleife über den Debug-Agenten misst nur auf etwa 0,1 bis 0,2 s genau; zählt die Reihenfolge, nicht die letzte Stelle. Jeden Test in beide
Richtungen (a nach b, b nach a) und je dreimal laufen lassen; Mittel und Höchstwert notieren.

Allgemein erwartet:
- Zeit bis die andere Seite es zeigt: etwa 0,1 bis 0,2 s im LAN (vorher bis 1 s, Fakten bis 3 s). Mehr als 0,5 s heißt: der Haken hat nicht gefeuert, der Zeittakt hat es gefunden.
- `mp_lab_probe` auf der ändernden Seite: der Zähler des Hooks steht auf mindestens 1 (`hook_quests`, `hook_museum`, `hook_fact`, `hook_npcs`, `hook_home`, `hook_boxes`, `hook_seals`),
  `ev_hook_<Bereich>` ist größer 0, und `ev_net_<Bereich>` bleibt 0. Steht die Änderung nur in `ev_net_*`, hat das Netz sie gefunden: Haken fehlt oder wird umgangen, aufschreiben, welcher.
- `fact_sig_mismatch` bleibt 0 (sonst liefern `T2R.read` und der Scan verschiedene Formen eines Fakts). `npc_hooks` ist true (false: NPC-Poll läuft alle 15 Bilder, das ist der Ersatzweg).
  `wrapped` meldet quest, t2, decor alle true.
- Kein zweites Ereignis mit demselben Inhalt auf der empfangenden Seite (kein Echo): `mp_lab_probe` dort zeigt für den Bereich weder `ev_hook_*` noch `ev_net_*` größer 0.
- Keine neue Zeile `failed` oder `runtime error` in `lab.sh log a|b 300`.

### P3.1 Quest annehmen, Etappe, abschließen
- Schritte: 1. `lab.sh cmd a "quest start repair_the_bridge"`; Zeit bis `mp_lab_story "" repair_the_bridge "" ""` auf b stage 0 zeigt. 2. `lab.sh cmd a "quest progress repair_the_bridge"`; Zeit bis b die nächste Etappe zeigt.
  3. Weiter bis zum Abschluss, Belohnungsfenster mit `lab.sh key a e` schließen; Zeit bis b done true zeigt. 4. Dasselbe von b nach a. 5. Einen Brief lesen (`mp_lab_read_letter museum_donation_wanted`), wieder Zeit bis b.
- Erwartet: etwa 0,1 bis 0,2 s je Schritt; `hook_quests` und `hook_quest_fact` größer 0 (der Fakt `quest_*_in_progress` markiert auch). Gold und Ansehen kommen wie bisher einmal (Gold G+100 nur einmal, siehe Story T1).
  Prüfen, dass ein Quest aus einem geladenen Spielstand (nicht in dieser Sitzung gestartet) ebenfalls meldet: Spiel auf a speichern, neu laden, Quest weiterführen; `wrapped.quest` bleibt true (neue Instanz, neuer Marker).

### P3.2 Museum: Spende
- Schritte: `lab.sh cmd a "add_set_items insect spring"`; `mp_lab_museum_basket luna_moth` auf a; `mp_lab_museum_donate` auf a; Zeit bis `mp_lab_museum luna_moth` auf b donated true zeigt. Dann von b nach a.
- Erwartet: etwa 0,1 bis 0,2 s; `hook_museum` größer 0 (MMAPI `museum.donate_item`) und `hook_museum_fact` größer 0 (Fakt `museum_donated_*`, der Ersatzweg). Ist nur `hook_museum_fact` größer 0, fehlt der MOMI-Seam: aufschreiben. Belohnung des Satzes nur einmal und nur beim Spender, wie Museum T1.

### P3.3 Welt-Fakten
- Schritte: Einen geteilten Fakt schreiben, z. B. `mp_lab_story`-Szene oder `lab.sh cmd a "..."` , der einen `T2R.write` auslöst (eine Szene sehen: `cutscene_seen_*`; ein Quest-Fakt aus P3.1). Zeit bis `mp_lab_fact <name>` auf b denselben Wert zeigt.
  Danach einen persönlichen Fakt (`gold`, `held_item`) ändern.
- Erwartet: geteilter Fakt nach etwa 0,1 bis 0,2 s (vorher bis 3 s), `hook_fact` größer 0, `ev_hook_facts` größer 0. Persönliche Fakten tauchen in keinem Zähler auf und kommen nicht an. Löschen eines Fakts (Wert undefined) kommt als Löschung an.
  Neuer Tag: viele Fakten auf einmal (mehr als 200 Namen) laufen über den Scan, kein Ruckeln über den Tageswechsel (`mp_lab_session` `job_us` für `facts_fast` unter 5 ms).

### P3.4 NPC-Herzen und Geschenk
- Schritte: `mp_lab_npc adeline` auf a und b (hp merken). `mp_lab_gift adeline coffee` auf b; Zeit bis `mp_lab_npc adeline` auf a die höhere hp und gift false zeigt. Dann Gespräch: `mp_lab_talk ryis` auf a; Zeit bis b spoken 1 zeigt.
- Erwartet: etwa 0,1 bis 0,2 s; `hook_npcs` größer 0 (Filter `npc.heart_points` und Ereignis `npc.gift_received`). Ein Gespräch ohne Herzenspunkte (zweites am selben Tag) ändert nur Flags: das findet erst das Netz (bis 1 s), das ist so gewollt.
  Mit `npc_hooks` false (altes MOMI) alle 15 Bilder (etwa 0,25 s).

### P3.5 Heim und Deko
- Schritte: Auf a Tapete oder Boden im Haus wechseln; Zeit bis `mp_lab_story`/Heimzustand auf b (Tapete sichtbar, `lab.sh shot b`). Haus aufrüsten, Hof erweitern (`lab.sh cmd a "farm expand"`), Obergeschoss kaufen.
- Erwartet: Tapete und Boden etwa 0,1 bis 0,2 s (`hook_home`); Hoferweiterung, Hausgröße, Obergeschoss, Fassade über den Skalarvergleich (`hook_home_scalar`), ebenfalls etwa 0,1 bis 0,2 s.

### P3.6 Abgabebox und Siegel (ui.menu_closed)
- Schritte: Quest mit Abgabebox starten (`quest start repair_the_bridge`, `quest progress ...`), auf a die Box füllen (`mp_lab_box repair_the_bridge ore_stone 60` oder per Hand) und das Menü schließen. Zeit bis `mp_lab_box` auf b gleich zeigt.
  Siegel: `mp_lab_seal` auf a, Menü schließen, Zeit bis b. Museumskorb: Menü schließen ohne zu spenden.
- Erwartet: etwa 0,1 bis 0,2 s nach dem Schließen (nicht nach dem Einlegen: Menüs pausieren wie im Solo); `menu_closed_<Art>` im Zähler zeigt die Art des geschlossenen Menüs (Annahme `Storage` für Box, Siegel, Korb:
  stimmt die Art nicht, den Namen hier eintragen). Offene Menüs lösen nichts aus; das Netz findet eine Box-Änderung spätestens nach 1 s.

### P3.7 Echo, Rolle aus, neues Spiel
- Schritte: Mit Rolle `off` (Titel, Solo) die Aktionen aus P3.1 bis P3.6 ausführen, danach `mp_lab_probe`; Spiel neu laden (Titel, Spielstand laden), danach `mp_lab_probe` (`wrapped` alle true, `install_*` zählt weiter).
  Joinerin: `mp_lab_resync` auf b; danach keine zweite Änderung auf a auslösen.
- Erwartet: Rolle aus: kein `hook_*`-Zähler steigt (die Haken tun nichts). Nach Neuladen sind die neuen Objekte wieder umhüllt. Nach dem Resync gibt es keinen Strom von Ereignissen von b zurück an a (`ev_*` auf b bleibt nach dem Anwenden 0).

### P3.8 Relay reagiert sofort (Punkt 5)
- Schritte: `lab.sh log a 300 | grep "File watcher"` (soll leer sein; sonst läuft das Relay im 50-ms-Takt). Last: eine Figur laufen lassen und die Zeit bis zur Anzeige beim Partner mit P3.1 vergleichen.
  Relay-CPU: `top -p <Relay-PID>` mit und ohne laufendes Spiel (nur das Labor-Relay, nie das Dienst-Relay). Bei `out.json` im synchronisierten Ordner oder Netzlaufwerk (Windows-Probe) dieselbe Messung.
- Erwartet: etwa 25 ms kürzer als vorher für alles (auch Figuren, Items, Gold); Relay-CPU nicht höher als vorher. Auf Windows ungeprüft: ob `FileSystemWatcher` jeden Schreibvorgang meldet (sonst greift der Takt von 100 ms, also bis 50 ms schlechter als vorher im Mittel).


## P4 Alles sofort (Zweig feat/realtime2, Basis release/5.2-beta2)

Erweitert P3 um Tiere, Truhen in anderen Räumen, Tische und Regale, Heirat, nativ geschriebene Fakten und das Relay (Flush, einfache Sendung des Joiners). **Nichts davon ist im Spiel gelaufen.**
Vorbereitung und Zeitmessung wie bei P3 (Schleife über den Debug-Agenten, etwa 0,1 bis 0,2 s genau, beide Richtungen, je dreimal, Mittel und Höchstwert notieren).
Erwartet für jeden Bereich: Zeit bis die andere Seite die Änderung zeigt höchstens etwa 0,15 s im LAN; `mp_lab_probe` auf der ändernden Seite zeigt den Zähler des Hooks (`hook_animals`, `hook_store`, `hook_subs`, `hook_fscan_start`) größer 0,
`ev_hook_<Bereich>` größer 0 und `ev_net_<Bereich>` bleibt 0. Steht die Änderung nur in `ev_net_*`, hat das Netz sie gefunden: Hook fehlt oder wird umgangen, aufschreiben, welcher.
Kein zweites Ereignis auf der empfangenden Seite (kein Echo). Keine neue Zeile `failed` oder `runtime error` in `lab.sh log a|b 300`. `mp_lab_probe` `stables`: `wrapped` gleich `total`.

### P4.1 Tiere: Kauf, Verkauf, Umzug, Pflege
- Schritte: `mp_lab_stable_build` und `mp_lab_animal_buy` auf a (Stallschlüssel aus `mp_lab_animals`); Zeit bis `mp_lab_animals` auf b das Tier zeigt. Dann `mp_lab_animal_do <idx> daycare`/`sell` und Umzug zwischen zwei Ställen im Spiel (Menü Animal), Namen oder Aussehen im Menü Animal ändern. Danach von b nach a.
- Erwartet: etwa 0,1 bis 0,2 s ab dem Hook (`install_stable` im Zähler nach dem ersten Poll, `hook_animals` bei Kauf, Verkauf, Umzug). Namen und Aussehen erscheinen nach dem Schließen des Menüs. Ist nur `ev_net_animals` gesetzt (Adoptionsmenü, Umzug), greift die Umhüllung von `register` nicht, `menu_closed_Adoption` muss dann den Hook liefern: aufschreiben, was fehlt.
  Neu gebauter Stall: vor dem ersten Tier bis zu 1 s ohne Umhüllung (der Poll holt sie nach), danach `stables.wrapped` gleich `total`.

### P4.2 Tiere: Füttern, Streicheln, Zuchtleckerli
- Schritte: Futter in den Trog (`mp_lab_manger_put`) auf a; Tier fressen lassen oder `mp_lab_animal_do <idx> feed`; Zeit bis `mp_lab_animals` auf b den Trog leer zeigt. Zuchtleckerli geben (Gespräch am Tier).
- Erwartet: Trog leeren (Hook `animal.heart_points`, `hook_animals`) etwa 0,1 bis 0,2 s; Futter in den Trog legen **nicht sofort** (Objekt-Interaktion, kein Hook): das Netz, bis etwa 1 s, so gewollt. Leckerli: nach dem Gesprächsende (`dialogue.conversation_finished`, `hook_animals`).
  Herzen und `has_eaten` kommen gar nicht an (wurden nie synchronisiert).

### P4.3 Truhen in anderen Räumen und Herstellen
- Schritte: Truhe in einem anderen Raum füllen (`mp_lab_chest_set`), beide in einem dritten Raum; am Werkstück auf a herstellen, dessen Zutaten aus dieser Truhe kommen; Zeit bis `mp_lab_chest_get` der Truhe auf b gleich zeigt. Mit dem Menü offen und nach dem Schließen messen.
- Erwartet: etwa 0,1 bis 0,2 s ab dem Zahlen der Zutaten (`hook_store` größer 0, Ereignisse `cslot`). Vorher bis 0,5 s plus Scheibe. `scan_storage` in `mp_lab_session` `job_us` im Tick des Hooks darf einmal über 2 ms liegen (voller Diff), im Mittel nicht.

### P4.4 Tische und Regale
- Schritte: Ding auf einen Tisch oder ein Regal legen (Item benutzen) auf a; Zeit bis `mp_lab_table` auf b gleich zeigt. Ding wieder abnehmen (Interaktion).
- Erwartet: Auflegen etwa 0,1 bis 0,2 s (`hook_subs` aus `items.use_guard`); Abnehmen ebenfalls, wenn `object.interact` den Vorgang durchläuft (ungeprüft); sonst findet es das 15-Bilder-Netz (bis etwa 0,25 s): in diesem Fall aufschreiben.

### P4.5 Heirat: Antwort, Kalender
- Schritte: M1/M2 (Ask Out, Antrag), auf der Antwortseite „Ja“; Zeit bis auf der Fragenden der Kalender aufgeht (Antrag „p“) beziehungsweise bis die Zeremonie startet.
- Erwartet: Kalender gleich im Tick nach dem Eintreffen der Antwort (vorher bis 0,5 s); alles andere wie in M1 bis M12, kein Doppelstart, „busy“ und „Not yet“ unverändert.

### P4.6 Nativ geschriebene Fakten
- Schritte: Gespräch mit einer Figur, dessen Ende einen Fakt schreibt (zum Beispiel ein einmaliges Gespräch), auf a; Zeit bis `mp_lab_fact <name>` auf b denselben Wert zeigt.
- Erwartet: `hook_fscan_start` größer 0, Fakt nach höchstens etwa 1 s (Scheibe von 60 Bildern), vorher bis 3 s. Nur teilweise sofort, das ist so gewollt; in `job_us` bleibt `fact_read` ein Aufruf pro Gesprächsende (kein Dauerlauf).

### P4.7 Relay: Flush, einfache Sendung, Empfang
- Schritte: Relay-Logs beider Seiten (`lab.sh log a|b 300`); ein Spiel starten, eine Figur laufen lassen; auf dem Joiner die gesendeten Zustände zählen (mit `strace -c -e trace=sendto -p <Relay-PID>` oder Relay-Log), Zahl der Sendungen je Sekunde gegen die Zahl der Änderungen von `out.json` (Ticks je Sekunde: 60 geteilt durch Intervall).
- Erwartet: Sendungen des Joiners gleich Ticks je Sekunde (nicht doppelt). Zeit bis zur Anzeige beim Partner (P4.1 bis P4.6) etwa 10 bis 25 ms kürzer als auf beta2 im selben Aufbau. Relay-CPU auf Linux nicht höher als beta2 (`top -p <PID>`, nur das Labor-Relay); auf Windows ungeprüft, ob `TriggerUpdate` bei Schnappschuss-Stücken die CPU merklich hebt.

### P4.8 Echo, Rolle aus, neues Spiel
- Schritte: wie P3.7 mit allen Aktionen aus P4.1 bis P4.6; Rolle `off`: danach `mp_lab_probe`. Joinerin: `mp_lab_resync`, danach keine Änderung auf a.
- Erwartet: Rolle aus: keine Zähler `hook_*` steigen, die Umhüllungen von `Stable` tun nichts. Nach dem Resync keine Rückflut von b nach a; die Zeichen (`dirty`) sind geleert (nach dem Resync läuft höchstens ein Poll je Bereich). Nach Neuladen des Spiels sind die neuen Ställe wieder umhüllt (`stables`).

### P4.9 Partner-Takt 1, 2, 3 (Glätte und Kosten) – das Labor entscheidet
- Schritte: a und b verbunden, beide auf der Farm. Für `n` in 1, 2, 3 auf b `mmapi.py b mp_lab_interval <n>` und auf a (beide Seiten gleich), kurz warten (5 s). Auf a `mmapi.py a mp_lab_ghost_rec true`, auf b eine feste Strecke laufen lassen (zum Beispiel 20 s hin und her mit `lab.sh key b ...` oder von Hand, jedes Mal dieselbe Strecke), dann `mmapi.py a mp_lab_ghost_rec false`; gleichzeitig `mmapi.py a mp_lab_session` vor und nach (setzt die Zähler zurück) für `perf.tick_us_avg`, `perf.tick_us_max`, `perf.job_us`.
  Danach dasselbe mit Läufer a und Aufzeichnung auf b. Zum Schluss `mp_lab_interval 3` auf beiden zurücksetzen (die Zahl steht in der Konfiguration).
- Erwartet und zu entscheiden: Je Intervall `step_cv` (Gleichmäßigkeit, kleiner ist besser), `hold_max_frames` (längster Stillstand der Figur beim Laufen), `step_max`, `frame_ms_max` und `perf.tick_us_avg/max`. Ein kleineres Intervall wird nur zum Standard, wenn `step_cv` und `hold_max_frames` deutlich besser sind
  (zum Beispiel `hold_max_frames` von 1 auf 0 oder `step_cv` um ein Drittel kleiner) und `tick_us_max` unter etwa 5 ms bleibt, `frame_ms_max` nicht höher als bei 3 und die Relay-CPU nicht merklich steigt. Die Zahlen unter MODLOG eintragen, `time_source_*` im Spiel ungeprüft (meldet `recording: false` und einen Fehler, wenn nicht).
- Ergebnis 07.12.2026 (Beta 4.5, b45-test2): OK, Takt 3 bleibt.


## Truhen überall (Zweig feat/chests-anywhere, docs/PLAN-CHESTS-ANYWHERE.md)

Alle Tests: noch nicht im Labor gelaufen. Voraussetzung: `tools/lab-up.sh` (a = Host, b = Joinerin, verbunden), MMAPI-Agent an, `furniture.place_guard`
im Paket (Manifest `requires_hooks`). Eine Truhe legt man auf zwei Arten: `lab.sh cmd <a|b> "grid write basic_wood_chest_light south"` (gleicher Weg
über `write_furniture_to_location`, also derselbe Wächter) oder echt per Taste: Truhe in die Leiste, `mmapi.py <a|b> mp_lab_use <slot> <dx> <dy>`.
`mp_lab_where` zeigt Ort und Zelle, `mp_lab_find_chest <r>` die nächste Truhe, `mp_lab_info <loc> <cx> <cy>` den Zellinhalt.

### CA1 Start: Truhen erkannt, Orte ergänzt, Farm unverändert (noch nicht im Labor gelaufen)
- Schritte: Spiel starten, `lab.sh log a 200`, nach `chests anywhere` suchen. Danach auf der Farm: Truhe in die Leiste, Vorschau über einer Zelle, die
  die Farm sonst ablehnt (Weg, Wand, Fels), dann über freiem Gras; platzieren auf Gras.
- Erwartet: eine Zeile `[MT] chests anywhere: C chests, N extra locations` (C etwa 53 von 62 Truhen mit `belongs_to_ari`: ohne Versandkiste, Abgabekiste, Stall-, Drachen-, Mimic-,
  Festtruhe, Kühlschränke und Eiskisten; N = gespeicherte Orte außer Dungeon, Geschichtsorten (Siegel, Priesterinnen-Räume, Geheimorte) und den schon erlaubten; ohne Mod-Fehler). Zahlen notieren. Farm: Platzieren auf Gras geht, auf Wegen, Wänden und Felsen nicht (Vorschau ist grün, beim Klick Veto mit Toast „Can't put a chest here.“; Cursor-Vorschau gleich wie in neuen Orten). Truhe steht auf Gras.

### CA2 Truhe beim Zimmermann (Haydens Farm) und in der Stadt setzen (im Labor gelaufen 07.12.2026)
- Schritte: a: `lab.sh cmd a "goto haydens_farm"` (zu Fuß, falls `goto` den Namen nicht kennt), freie Wiese ohne Baum und Haus. `grid write basic_wood_chest_light south`
  oder Truhe aus der Leiste. `mp_lab_find_chest 5` → `{cx,cy}`, `mp_lab_chest_set <cx> <cy> 0 turnip 5`, `mp_lab_chest_get <cx> <cy>`. Truhe öffnen (`e`), Gegenstand einlegen und herausnehmen.
  Dasselbe in der Stadt (`goto town`) auf freiem Platz.
- Erwartet: Truhe steht, lässt sich öffnen, Inhalt bleibt. Truhe aus der Leiste ist weg (je ein Stück). Danach zum Tagesende schlafen, am Morgen im selben Ort: Truhe samt Inhalt noch da.
- Ergebnis 07.12.2026: OK. Truhe auf Haydens Farm und in der Stadt gesetzt, Inhalt gesetzt und gelesen, nach Nacht und Neustart da.

### CA3 Hindernis: Baum, Hauswand, Felsen, Wasser (im Labor gelaufen 07.12.2026)
- Schritte: `goto town`. Truhe aus der Leiste, `mp_lab_count basic_wood_chest_light` merken. Platzieren (`mp_lab_use <slot> <dx> <dy>`) mit der Truhe (4x2 Zellen) über (1) einem Baum
  oder Stamm, (2) einer Hauswand, (3) einer halb auf Hindernis, halb frei liegenden Fläche, (4) Wasser. Jeweils 3 s warten.
- Erwartet: keine Truhe entsteht; der Toast „Can't put a chest here.“ erscheint höchstens einmal je 1,5 s; Anzahl der Truhen in der Leiste bleibt gleich (Veto verbraucht nichts);
  `mp_lab_info <loc> <cx> <cy>` über den Zellen zeigt keine Truhe. Fällt das Veto aus (Truhe steht auf Hindernis): Fehler, bitte Zellkoordinaten und Ort notieren.
- Ergebnis 07.12.2026: OK. Baum, Fels und halb belegte Fläche: keine Truhe, Anzahl in der Leiste gleich, Toast höchstens einmal je 1,5 s. Wasser: nicht gezielt geprüft.

### CA4 Türzone (noch nicht im Labor gelaufen)
- Schritte: `goto town`, neben der Tür eines Hauses (z. B. Hayden oder Ladentür) und neben einem Ortswechsel-Streifen (Kartenrand). Truhe so legen, dass ihr Rand 1, 2, 3 und 4 Zellen von der Tür
  oder der Übergangszone entfernt ist (`mp_lab_use` mit wachsendem `dx`).
- Erwartet: bis 3 Zellen Abstand Veto mit Toast, ab 4 Zellen Platzierung. Die Tür bleibt erreichbar, der Weg zum Ortswechsel auch. Offen: ob die Zone genügt, wenn ein Gespräch (NPC)
  seinen Zielpunkt dahinter hat.

### CA5 Alles Vorhandene bleibt wie vorher: Haus, Gewächshaus, Museum, Farm-Ablehnung (im Labor gelaufen 07.12.2026)
- Schritte: Truhe im eigenen Haus (`player_home`) auf Boden und auf Teppich, im Gewächshaus, im Mini-Museum: platzieren wie gewohnt. Auf der Farm auf Wegen und nicht begehbaren Zellen versuchen.
  Danach von dort in einen neuen Ort (Stadt) und zurück.
- Erwartet: gleiche Zellen werden abgelehnt wie ohne Mod (Farm, Haus: Regel „Placeable“, jetzt durch den Wächter; dort darf der Toast erscheinen). Wichtig: Truhe in der Stadt setzen, speichern, Spiel neu laden
  (Start auf der Farm): Truhe und Inhalt in der Stadt noch da (sonst greift die Regel beim Laden und wirft sie weg).
- Ergebnis 07.12.2026: Teilweise OK. Haus und Farm: Veto und Annahme gesehen; es gab keinen Vergleich ohne Mod, Gewächshaus und Museum nicht geprüft.

### CA6 NPC-Häuser nehmen Truhen, Dungeon und Ruinen nicht (im Labor gelaufen 07.12.2026)
- Schritte: In ein NPC-Haus (Allgemeinladen, Haydens Haus, Gasthaus) gehen, Truhe aus der Leiste, Vorschau und Platzieren. Dann im Dungeon und in `abandoned_mines` versuchen.
- Erwartet: Im Haus geht es (Wächter wie in neuen Orten: Kollision, Tür mit 3 Zellen Rand, sonst Toast); Dungeon und `abandoned_*`: Platzieren geht nicht (Spielregel „Ort nicht erlaubt“), kein Toast. Weiter bei CA13.
- Ergebnis 07.12.2026: OK für NPC-Haus (nimmt Truhen) und `abandoned_mines` (Platzieren abgelehnt, kein Toast). Dungeon nicht geprüft.

### CA7 Abgleich: a setzt in der Stadt, b ist woanders und kommt später (noch nicht im Labor gelaufen)
- Schritte: a: `goto town`, Truhe setzen, `mp_lab_chest_set <cx> <cy> 0 turnip 5`. b auf der Farm lassen; nach 5 s `mp_lab_where` auf beiden. Dann b: `goto town`, `mp_lab_find_chest 40`,
  `mp_lab_chest_get <cx> <cy>`. Danach b legt in der Stadt eine zweite Truhe, a prüft aus der Farm (zu a gehen wechselt Ort) und füllt einen Platz auf b's Truhe. b prüft.
- Erwartet: Truhe samt Inhalt erscheint bei b in der Stadt, auch wenn b beim Setzen in einem anderen Ort war; Inhaltsänderungen laufen in beide Richtungen (Einlagerungsabgleich `mp_scan_storage`);
  im Log von b `fspawn` ohne `fspawn failed`. Auf dem Weg zurück wird nichts doppelt angelegt.

### CA8 Beide setzen gleichzeitig auf dieselbe Zelle (noch nicht im Labor gelaufen)
- Schritte: a und b beide in der Stadt, beide legen im selben Moment eine Truhe auf dieselbe Zelle (zwei `lab.sh cmd`-Aufrufe unmittelbar nacheinander).
- Erwartet: genau eine Truhe bleibt (die zweite wird vom Spiel wegen belegter Zelle abgelehnt: `fspawn` gibt `false`), kein Spielfehler, keine Doppelzahlung; gleicher Zustand bei beiden.

### CA9 Nächte, Speichern, Neustart (im Labor gelaufen 07.12.2026)
- Schritte: Truhen in Stadt, Östliche Straße (`eastern_road`) und Haydens Farm, gefüllt. Beide schlafen (je zwei Nächte). Speichern, Spiel beenden, `lab.sh continue a`, `lab.sh continue b`.
- Erwartet: alle Truhen samt Inhalt da (Orte mit `reset_every_night` setzen nur Prioritätsobjekte neu); kein Gegenstand auf der Truhe oder in ihr; Log ohne Fehler beim Laden.
  Ungeprüft: ob ein Prioritätsobjekt (Baum, Fels) in der Truhe-Zelle neu erscheint, wenn ihr dort eine Truhe gelegt habt.
- Ergebnis 07.12.2026: OK. Truhen in Stadt und Haydens Farm samt Inhalt nach Nächten und Neustart da, kein Fehler beim Laden im Log. Ungeprüft: ob ein Prioritätsobjekt in der Truhe-Zelle neu erscheint.

### CA10 Solo spielt dasselbe (noch nicht im Labor gelaufen)
- Schritte: Rolle `off` (`lab.sh role a off`, kein Relay). CA1, CA2, CA3, CA4 mit a allein.
- Erwartet: gleiche Ergebnisse, keine Meldung zu Verbindung oder Partner, Toast „Can't put a chest here.“ erscheint auch im Solo. `mp_lab_where` ohne Fehler.

### CA11 Kochen und Bauen zahlen aus Truhen in jedem Ort (noch nicht im Labor gelaufen)
- Schritte: Truhe in der Stadt mit 5 Rüben füllen, Rezept mit Rüben am Herd im eigenen Haus kochen (Rüben nicht in der Tasche).
- Erwartet: Das Spiel zieht aus Truhen aller Orte (Recipe.gml:282-295); das war schon so, nur mit weniger Truhen. Prüfen und im MODLOG festhalten, ob das fühlbar zu viel ist.
  Kein Fehler, kein doppeltes Abziehen bei b (der Abgleich zahlt einmal).

### CA12 Allgemeinladen und Gasthaus wie die Dorfhäuser (noch nicht im Labor gelaufen)
- Schritte: Allgemeinladen betreten, Truhe setzen und füllen, hinausgehen, Tagesende, Speichern, `lab.sh continue a`, den Laden betreten. Dann dasselbe als b (Beitritt) und im Gasthaus.
- Erwartet: wie CA13 bis CA15. Im Dungeon und in `abandoned_mines`/`abandoned_pit` bleibt Platzieren ausgeschlossen. Ungeprüft: ob NPC-Zielpunkte oder Wege im Haus durch Truhen blockiert werden
  (Gespräche, Wege durch Türen, Festival-Umbauten).

### CA13 Truhe im Haus des Schreiners bleibt stehen (Dorfhäuser, noch nicht im Labor gelaufen)
Ablauf mit a allein (Solo, `lab.sh role a off`), Ort `landens_house_f1`, dann `landens_house_f2`. Zustand jeweils mit `mmapi.py a mp_lab_ichests` (`rooms` = stehende Truhen, `pending` = noch nicht eingesetzt,
`keep` = nicht eingesetzt, `saved` = Stand der letzten Speicherung).
- Schritte: `goto landens_house_f1`, Truhe setzen (Abstand zur Tür mindestens 4 Zellen), `mp_lab_find_chest 6`, `mp_lab_chest_set <cx> <cy> 0 turnip 5`. Hinausgehen, wieder hinein, `mp_lab_chest_get`.
- Erwartet: Truhe und Inhalt da, `rooms` = 1, `saved` leer (noch nicht gespeichert). Im Haus sieht man die Truhe, Rechtsklick öffnet sie.
- Danach `landens_house_f2` genauso; beide Stockwerke getrennt zählen.

### CA14 Speichern und Neuladen (im Labor gelaufen 07.12.2026)
- Schritte: Nach CA13 speichern (Bett oder Menü), `mp_lab_ichests` (`saved` hat beide Häuser), Spielstand neu laden (nicht Spiel beenden), `mp_lab_ichests` sofort, dann das Haus betreten.
- Erwartet: Nach dem Laden `pending` mit den Häusern, spätestens beim ersten Bild im Spiel `rooms` mit den Truhen (die Orte außerhalb werden sofort eingesetzt, das Haus, in dem man steht, nach dem Raumstart).
  Truhe sichtbar, Inhalt gleich, die Truhe ist einmal da (kein Doppel auf derselben Zelle, `rooms` = 1). Stand man im Haus beim Laden: Truhe sofort sichtbar und benutzbar.
- Ungeprüft, hier prüfen: ob `save.game_loaded` vor oder nach dem Aufbau der Gitter läuft (egal für das Ergebnis, aber im Log `[MT]` nach „interior chest not restored“ suchen: darf nicht stehen).
- Ergebnis 07.12.2026: OK. Nach dem Neuladen `pending`, dann `rooms` mit den Truhen, Inhalt gleich, kein Doppel, keine Zeile „interior chest not restored“.

### CA15 Tageswechsel und Spielneustart (noch nicht im Labor gelaufen)
- Schritte: Truhe mit Inhalt im Haus, schlafen (zwei Nächte), Haus betreten. Dann speichern, Spiel beenden, `lab.sh continue a`, Haus betreten.
- Erwartet: Truhe und Inhalt nach jeder Nacht da, und nach dem Neustart noch. `saved` ändert sich nur beim Speichern, nicht zwischen den Speicherungen. Mit zwei Speicherständen derselben Farm (alter Stand laden):
  die Truhen des Sidecars gelten für beide Stände, es entsteht kein Doppel (die Zelle ist schon belegt, wenn die Truhe schon stand).

### CA16 Der Spieler lädt den Stand, in dem er beim Laden im Haus steht (im Labor gelaufen 07.12.2026)
- Schritte: Im Haus des Schreiners speichern (Spielstand mit Truhe im selben Raum), Spiel neu starten, Fortsetzen.
- Erwartet: Spieler startet im Haus, Truhe nach höchstens einem Bild da, mit Bild (Renderer) und Inhalt; keine unsichtbare Truhe, die man nicht öffnen kann; Platzieren daneben geht.
- Ergebnis 07.12.2026: OK, aber anders als beschrieben (Entwurf, kein Fehler): Ein Spielstand außerhalb des Hauses wird beim Fortsetzen ins Haus verschoben (`mt_title_home_start`, MpTitle.gml, Absturzschutz); gespeichert wird nur zu Hause. Test: im Haus gespeicherten Stand fortsetzen, Truhe da und benutzbar.

### CA17 Partner sieht und benutzt die Truhe (noch nicht im Labor gelaufen)
- Schritte: a Host, b Beitretende, beide auf der Farm. a: `goto landens_house_f1`, Truhe setzen, füllen (`mp_lab_chest_set`). b: `goto landens_house_f1`, `mp_lab_find_chest 6`, `mp_lab_chest_get`.
  b ändert Platz 1, a liest. Danach b in einem anderen Ort, a ändert Platz 2, b kommt zurück und liest.
- Erwartet: b sieht die Truhe samt Inhalt, beide Änderungen bleiben (Platz 1 und 2). Auch wenn b erst nach a das Haus betritt oder gar nicht dort ist, wenn a die Truhe setzt (Eintritt später: Truhe da).

### CA18 Beitretende setzt eine Truhe, der Host speichert sie (im Labor gelaufen 07.12.2026)
- Schritte: b im Haus des Schreiners (a woanders), Truhe setzen, füllen. a: `goto landens_house_f1`, `mp_lab_ichests`. a speichert, Spiel beenden, `lab.sh continue a` (Host wie vorher), Haus betreten.
- Erwartet: Truhe bei a da (über `fspawn` mit `loc`), nach dem Neustart noch. `mp_lab_ichests` bei a zeigt sie in `saved`. Entfernt b die Truhe (Abbauen), verschwindet sie bei a ohne Gegenstandsverlust (Inhalt in b's Tasche).
- Ergebnis 07.12.2026: OK. Truhe der Beitretenden beim Host sichtbar, nach Speichern und Neustart des Hosts in `saved` und im Haus da.

### CA19 Welt-Abbild trägt die Häuser (noch nicht im Labor gelaufen)
- Schritte: a mit einer Truhe samt Inhalt in `landens_house_f1` und einer in `haydens_house`. b startet mit einem anderen Spielstand (ohne diese Truhen, mit eigener Truhe im Schreinerhaus) und tritt bei.
- Erwartet: Nach dem Abbild hat b dieselben zwei Truhen wie a und seine eigene im Haus ist weg (der Host gilt, wie bei den gespeicherten Orten). `mp_lab_ichests` bei b: `rooms` gleich bei a. b speichert und lädt: die Truhen bleiben.
  Ist die Welt von a ohne Haustruhen (Schlüssel `ichests` leer), werden die von b entfernt, ihr Inhalt geht mit der Welt von a verloren (so gewollt, wie Felder und Truhen der Farm).

### CA20 Spielstand ohne den Mod laden, danach mit dem Mod (noch nicht im Labor gelaufen)
- Schritte: Stand mit Haustruhen speichern. Spiel ohne Mod (oder Mod ausgeschaltet) starten, Stand laden, in den Häusern nachsehen, einen Tag schlafen, speichern. Dann wieder mit Mod laden.
- Erwartet: Ohne Mod keine Truhen in den Häusern, keine Fehler beim Laden. Die Datei `saves/<id>.json` im Mod-Ordner ist unverändert. Mit Mod sind die Truhen samt Inhalt wieder da.
  Hinweis: der Inhalt entspricht dem Stand der letzten Speicherung mit Mod. Was ohne Mod in der Zwischenzeit passiert (Truhe war ja nicht da), ändert nichts.

### CA21 Rollenwechsel schreibt keinen neueren Stand (noch nicht im Labor gelaufen)
- Schritte: Truhe in `landens_house_f1` setzen und füllen, NICHT speichern. Rolle wechseln (Solo, Host, neuer Code), Spiel beenden ohne zu speichern, `lab.sh continue a`.
- Erwartet: die Truhe ist weg (Stand der letzten Speicherung; die Datei eilt dem Spielstand nie voraus, sonst käme sie bei einem älteren Stand doppelt zurück). Danach dasselbe mit Speichern: Truhe da.

### CA22 Eingeschränkte Fälle (im Labor gelaufen 07.12.2026)
- Truhe auf einem belegten Platz (Möbel am Zielort geändert): der Eintrag bleibt als `keep` stehen und wird mit der nächsten Speicherung wieder geschrieben (nicht verloren).
- Truhe im Dungeon oder in `abandoned_mines` setzen: nicht möglich. Sidecar ohne Schlüssel `ichests` (alter Stand): keine Truhen, keine Fehler.
- Viele Truhen (je Haus drei, zehn Häuser): Speichern bleibt unmerklich (kein Ruckeln; die Suche läuft nur beim Speichern über die Haus-Gitter).
- Ergebnis 07.12.2026: Teilweise OK. `keep`: Sidecar mit doppelter Zelle (anderes Objekt) bearbeitet, Eintrag bleibt in `keep` und wird beim Speichern neu geschrieben. Alter Stand ohne `ichests`: keine Truhen, kein Fehler. Mine: Platzieren abgelehnt. Viele Truhen (zehn Häuser): nicht gelaufen.

## Anzeige „Partner verbunden“ im HUD (Zweig feat/indicator) – im Labor gelaufen (06.12.2026)

Was neu ist: ein kleiner Punkt mit Text unter dem Gold-Feld (rechts oben), `MpPresence.gml` `mp_indicator_*`, Kästchen „Show partner status“ im Co-op-Reiter.
Grün + Name der Partnerin: verbunden. Bernstein + „Reconnecting...“: Verbindung weg. Grau + „Waiting for partner“: Host ohne Gast. Grau + „Looking for the farm...“: Gast noch nicht verbunden.
Vorbereitung: nur im Labor (`tools/lab-up.sh`, a = Host, b = Gast). Screenshots mit `tools/lab.sh shot a|b <Datei>`; zu jedem Test beide Seiten, wo nichts anderes steht.

### CI1 Farbe und Text in allen vier Zuständen
- Schritte: a: `lab.sh role a host`, Welt laden, `lab.sh shot a ci1-a-wait.png` (Gast noch nicht da). b: `lab.sh role b join`, Welt laden; sofort `lab.sh shot b ci1-b-look.png`, dann nach der Verbindung beide Seiten `ci1-a-up.png`, `ci1-b-up.png`.
  Danach b: Relay der Partnerin beenden (`lab.sh relay b` stoppen, nur das Labor-Relay) und a und b nach 3 s fotografieren (`ci1-a-lost.png`, `ci1-b-lost.png`); Relay wieder starten, nach der Verbindung `ci1-a-back.png`.
- Erwartet: a vor dem Beitritt grau „Waiting for partner“; b beim Suchen grau „Looking for the farm...“; verbunden auf beiden grüner Punkt und der Name der anderen Figur (nicht „Partner“, sobald der Name da ist; vorher „Partner“);
  nach dem Abbruch (etwa 1,5 s plus Relay-Takt) auf der Seite, die den Abbruch sieht, bernsteinfarbener Punkt und „Reconnecting...“; nach dem Wiederverbinden wieder grün (zusammen mit dem Toast „Back with ...“).
  Das Feld sitzt rechtsbündig unter dem Gold-Feld, der Punkt ist rund (kein Quadrat), Text und Rahmen wie das Namensschild, nichts überlappt Gold, Essenz oder die Taschen-Symbole unten.
- Ergebnis 06.12.2026: OK. Grau „Waiting for partner“ beim Host ohne Gast, grün mit Namen verbunden, Relay der Joinerin weg → nach etwa 5 s Symbol weg und Bernstein, zurück mit „Back with …“.

### CI2 Wann es verschwindet
- Schritte: Verbunden (grün) und jeweils `lab.sh shot` im Zustand: Journal öffnen (Tab) und schließen; Karte; Einstellungen; ein Menü mit `hides_hud` (Truhe, Laden); Schlafen bis zum Tagesende-Bild und weiter in den neuen Tag; eine Szene `mp_lab_story`/Zwischensequenz;
  Ortswechsel mit Überblendung (Haus betreten und verlassen, Mine); Titelbild (Einstellungen, „Back to title“ und Spiel neu laden).
- Erwartet: Während Menüs, Journal, Tagesende, Zwischensequenz und Überblendung ist das Feld weg und blendet mit dem Gold-Feld wieder ein (nie allein stehen bleibend, nie über dem Menü). Auf dem Titelbild nie sichtbar.
  Nach dem Ortswechsel und nach dem Neuladen ist das Feld spätestens nach einem Moment wieder da (nicht doppelt: `lab.sh shot` zeigt genau ein Feld). In der Mine (eigene Welt je Spieler) bleibt es sichtbar und grün.
- Ergebnis 06.12.2026: OK. Weg bei Tagebuch, Karte, Einstellungen, Tagesende; nach dem Schließen und nach Ortswechsel wieder da, in der Mine grün sichtbar, genau einmal.

### CI3 Rolle Solo und Kästchen „Show partner status“
- Schritte: Rolle `off` (Co-op-Reiter, „Farm“ → Solo): kein Feld, auch nicht kurz. Wieder `host`: Feld erscheint. Co-op-Reiter: Zeile „Show partner status“ unter „Play over Steam“ (nur wenn die Rolle nicht Solo ist), Standard angehakt.
  Abhaken: Feld verschwindet sofort (ohne Neuladen); anhaken: kommt wieder. Spiel beenden und neu starten: Einstellung bleibt (Datei `momi_mp` Konfiguration des Mods: Schlüssel `show_status`). Alte Konfiguration ohne den Schlüssel: Standard angehakt.
- Erwartet: wie beschrieben; Kästchen sieht aus wie die anderen Kästchen-Zeilen (gleiche Höhe, Beschriftung nicht abgeschnitten); Solo-Spiel ohne Mod-Rolle zeigt nichts und hat keinen neuen Eintrag in `lab.sh log a 100`.
- Ergebnis 06.12.2026: OK. Kästchen aus → Feld sofort weg, `show_status: false` in der Konfiguration; an → wieder da. Solo: kein Feld.

### CI4 Größe, Auflösung, Kosten
- Schritte: Fenstergröße und Skalierung ändern (Einstellungen: Auflösung, UI-Größe), jeweils `lab.sh shot a`. Langer Partnername (16+ Zeichen, z. B. Name über `mp_lab`-Zustand setzen oder neue Figur) und die längste Zeile „Looking for the farm...“.
  Kosten: `tick_us` misst nur den Takt-Tick, nicht die Anzeige (sie läuft je Bild außerhalb davon): `tools/mmapi.py a mp_lab_session` vor und nach 2 Minuten nur als Gegenprobe (`tick_us`, `tick_us_max` unverändert), dazu Bilder pro Sekunde mit Feld und mit abgehaktem Kästchen vergleichen (gleiche Szene, 2 Minuten).
- Erwartet: Feld folgt dem Gold-Feld bei jeder Größe, bleibt in der rechten oberen Ecke, Text nie über den Rahmen (Namen auf 16 Zeichen gekürzt); Bilder pro Sekunde ohne messbaren Unterschied (die Anzeige arbeitet nur bei Änderung, je Bild eine Abfrage). Im Mod-Configs-Menü heißt der Schalter „Show partner status“ (nicht `show_status`).
  Keine neue Zeile `failed`, `runtime error` oder `invalid node` in `lab.sh log a|b 300`, auch nach mehrfachem Ortswechsel und „Back to title“ (das Feld hängt am HUD und wird mit ihm freigegeben).
- Ergebnis 06.12.2026: OK. 640x360: Feld rechtsbündig unter dem Gold-Feld; Name mit 20 Zeichen auf 16 gekürzt („…-Long“). Bildrate-Vergleich nicht gemessen.

## Schlanke Daten (Zweig feat/slimdata, `docs/PLAN-SLIMDATA.md`) – im Labor gelaufen (07.12.2026): SD1, SD3 bis SD6, SD8; SD2 und SD7 nicht

Was neu ist: `out.json` wird nur bei Änderung geschrieben (Herzschlag alle 500 ms), Ereignisse werden vom Partner quittiert (`ea`) und danach entfernt, der Weg ist eine kurze Liste statt Struktur (nur wenn der Partner `sv >= 2` meldet), `remote.json` wird vom Host nur bei geändertem Inhalt neu geschrieben, `read_text_file` je Takt, `json_parse` nur bei geändertem Text. Die Zeile `pf` im Host-Log und `partner_pf` in `mp_lab_session` zeigen die Messwerte.
Vorbereitung: Labor (`tools/lab-up.sh`, a = Host, b = Gast), beide Seiten auf dieser Fassung. Größe der Datei: `wc -c` auf `momi_mp/out.json` der jeweiligen Instanz; Messwerte: `tools/mmapi.py a mp_lab_session` (`pf`, `partner_pf`).

### SD1 Bytes je Takt vorher und nachher
- Schritte: zuerst Zweig `release/5.2-beta3` (Paket bauen und einspielen, nur im Labor), a und b verbunden, a läuft 30 s im Kreis, danach 30 s still. Je Phase `pf` (`by` = Bytes je Schreibvorgang, `wr` = Schreibvorgänge/s, `js` und `jp` in µs) notieren. Dann dasselbe mit dieser Fassung.
- Erwartet: Beta 3 (Vergleichswert): `wr` etwa 20, `by` mehrere KB, wachsend mit der Ereigniszahl. Neu: Laufen etwa 1,2 KB und `wr` etwa 20; still etwa 0,8 KB und `wr` etwa 2; `by` bleibt bei vielen alten Ereignissen klein (kein Wachsen mit der Spieldauer). `js` und `jp` sinken um eine Größenordnung; `pr` (Parse je Sekunde) beim stehenden Partner etwa 2.
  Beide Werte als Zahlen ins MODLOG übernehmen (Messung auf dem Labor-PC, nicht auf dem Rechner der Partnerin).
- Ergebnis 07.12.2026: Neu gemessen (Labor-PC, Beta 4.5): still `wr` 1,8 bis 2,9/s, `by` 881 bis 1136, `js` 34 bis 46 µs, `jp` 47 bis 87 µs, `pr` 1,4 bis 2/s; laufend `wr` 18 bis 20/s, `by` etwa 1150 bis 1310, `js` 37 bis 58 µs, `jp` 41 bis 45 µs. Die Vergleichsmessung mit Beta 3 nicht gelaufen.

### SD2 Ereignisse genau einmal (Relay-Neustart, Wiederverbinden, evsess-Wechsel)
- Schritte: a und b verbunden. a löst zehn Ereignisse aus (Truhe öffnen, Geschenk, Spende; Rolle b prüfen, dass jedes einmal ankommt). Dann nacheinander: (1) Relay von b beenden und nach 5 s wieder starten, in der Zwischenzeit weitere Ereignisse auf a, auch noch kurz nach dem Wiederverbinden, während die Weltkopie (1,75 MB, das Relay fordert sie bei jedem Verbinden an) unterwegs ist: sie müssen nach der Übernahme der Kopie auf b ankommen (der Host hält sie nach dem Bau einer Kopie 60 s lang, `mp_ev_hold`); (2) b trennen (`lab.sh role b off`) und wieder `join`; (3) Spiel b neu starten (neue `evsess` auf b), a löst weitere Ereignisse aus; (4) Spiel a neu starten (neue `evsess` auf a).
- Erwartet: jedes Ereignis wirkt auf b genau einmal (kein doppelter Toast, keine doppelte Spende/Truhe), keines fehlt. In `out.json` von a leert sich `evs` nach der Quittung (`ea` von b); bei getrenntem b bleibt es gefüllt (`evs` geht auf `[]` nur, solange gar kein Partner da ist, mit `evm` als Marke). Nach einer neuen `evsess` auf a liest b ab der ersten neuen Nummer, nach einer neuen `evsess` auf b quittiert b mit der neuen Sitzung und a kürzt nicht mit einer alten Quittung.

### SD3 Veralteter Partner wird weiter erkannt
- Schritte: a und b verbunden, b steht still (nur Herzschlag). Das Spiel von b mit `kill -STOP` auf die Instanz von b anhalten (nur die Labor-Instanz, PID aus `lab.sh status`), 20 s warten, mit `kill -CONT` fortsetzen. Zweiter Durchlauf: Relay von b beenden statt Spiel anhalten.
- Erwartet: auf a nach etwa 15 s (`MP_PARTNER_STALE_MS`) gilt b als veraltet (Anzeige „Reconnecting...“, Geist erstarrt oder weg, wie in Beta 3); ein stehender, aber lebender b (Herzschlag alle 500 ms) wird nie als veraltet erkannt. Die Figur von b auf a wird bei Stillstand nicht nach 3 s ausgeblendet (Geist-Zeitgrenze 180 Bilder wird vom Herzschlag gehalten).
- Ergebnis 07.12.2026: OK. Spiel von b angehalten: auf a gilt b nach 15 bis 18 s als weg, nach dem Fortsetzen wieder da; Relay beendet: nach etwa 9 s weg. Stehendes b über 3 Minuten wird nie als weg erkannt, Geist nach 7 s noch sichtbar.

### SD4 Szenen und Weltübernahme verlieren nichts
- Schritte: (1) Szene zusammen (`mp_lab_story`, zwei Szenen hintereinander, auch Überspringen) während a läuft und Ereignisse auslöst; (2) b tritt bei, a hält eine Weltkopie bereit (Weltübernahme von b läuft: Bild „waiting for the farm“); während der Übernahme löst a Ereignisse aus (Truhe, Geschenk); (3) Schlafen auf beiden bis zum neuen Tag mit Ereignissen kurz davor.
- Erwartet: Nach der Übernahme sind alle Ereignisse von a, die nach dem Stand der Weltkopie liegen, auf b angekommen (je genau einmal); in `out.json` von b fehlt `ea` solange die Weltkopie aussteht (`mp_world_apply_pending`), danach ist es wieder da. Szenen laufen auf beiden Seiten gleich ab, nichts bleibt hängen („waiting for partner“ endet). Beim Schlafen kommt der Schlafzustand (`mp_write_sleep_state`) an, b sieht den Schlaf von a.
- Ergebnis 07.12.2026: Teilweise OK. `ea` fehlt, solange die Weltkopie aussteht, und ist danach wieder da; Ereignisse des Hosts während der Kopie kamen je einmal an. Szenen und Schlafen nicht gelaufen: `mp_lab_trigger farm_introduction` stürzt im Spiel ab (siehe MODLOG, Std.gml:403).

### SD5 Geist läuft nach Stillstand ohne Sprung und Gleiten
- Schritte: b steht 5 s still (Herzschlag mit einer Wegprobe), geht dann los; a fotografiert die Figur von b in kurzem Abstand (`lab.sh shot a`) beim Losgehen. Dann b auf der Karte wechseln (Haus betreten) und zurück.
- Erwartet: Der Geist von b startet mit dem ersten echten Schritt ohne Gleiten aus der alten Stelle und ohne Sprung; kein Rückwärtslaufen, keine „Wegproben“-Lücke (`mp_buf` leer, `mp_play` -1 bei Lücke mit gleicher Position). Beim Ortswechsel kein Aufblitzen am alten Ort.
- Ergebnis 07.12.2026: OK. Erster Schritt halb (9,7), danach etwa 20 je 0,12 s, kein Rückwärtslaufen, kein Gleiten; beim Verlassen der Stadt wird die Figur unsichtbar.

### SD6 Uhr des Beitretenden
- Schritte: b tritt bei, während a die Tageszeit weiterlaufen lässt; nach 10 s `mp_lab_session` auf beiden: `clk` vergleichen. Zweimal wiederholen mit längerem Stillstand von a (nur Herzschlag).
- Erwartet: Die Uhr von b liegt nach dem Beitritt beim Wert von a (Abweichung wenige Sekunden, wie in Beta 3), sie wird nur bei neuem Text nachgezogen und hängt nie an einem alten `clk` aus dem Zwischenspeicher.
- Ergebnis 07.12.2026: OK. Uhr von b weicht nach dem Beitritt um 18 Einheiten von a ab.

### SD7 Gemischte Fassungen (Beta 3 und diese)
- Schritte: a mit dieser Fassung, b mit Beta 3 (und umgekehrt), beide verbunden, 2 Minuten spielen mit Ereignissen.
- Erwartet: keine Fehlermeldung (`failed`, `runtime error`) in `lab.sh log a|b 300`. Die neue Fassung schreibt für den Beta-3-Partner den Weg als Struktur (`sv` fehlt dort), liest beide Formen; Ereignisse kommen auch ohne Quittung an (Beta 3 quittiert nie, die Liste wächst bis zur Grenze 320, danach fallen die ältesten heraus wie bisher). Die Version-Warnung (`version_mismatch`) erscheint nur, wenn die Fassungen sich wirklich unterscheiden.
- Ergebnis 07.12.2026: Nicht prüfbar im Labor: beide Instanzen teilen ein Mod-Verzeichnis, Beta 3 ist abgelöst.

### SD8 Relay schreibt `remote.json` nur bei Änderung
- Schritte: a ist Host, b verbunden und still. Änderungszeit von `remote.json` auf a zweimal im Abstand von 5 s lesen (`stat -c %y`), danach b gehen lassen.
- Erwartet: Die Änderungszeit bleibt bei stehendem b etwa im 500-ms-Takt stehen (Herzschlag von b), nie 20-mal je Sekunde; sie bewegt sich nicht, wenn nur a (Host) schreibt. Ohne Datei (gelöscht) wird sie beim nächsten Takt neu angelegt.
- Ergebnis 07.12.2026: OK. Stehendes b: etwa 2 Änderungen/s; laufender Host etwa 2/s; b laufend 37 je 10 s; gelöschte Datei nach 0,1 s neu angelegt.

## Beta-4-Fehlerrunde (Zweig release/5.2-beta4, 06.12.2026) – im Labor gelaufen (06.12.2026): B7, B9, B24, B25; übrige noch nicht

Was neu ist: Härtung der Ereignis- und Geist-Verarbeitung, Anwesenheit aus dem Presence-Zustand statt aus der Datei, Anzeige „wartet im Bett“, Abschied auch bei „Exit to desktop“, Zeitgrenze für „Lost connection“, Fehlergrund im HUD, Relay-Härtung (siehe MODLOG). Vorbereitung wie oben: Labor (`tools/lab-up.sh`, a = Host, b = Gast), beide Seiten auf dieser Fassung.

### B1 Kaputtes Ereignis bringt den Takt nicht um
- Schritte: a und b verbunden. Auf a per MMAPI-Debug ein Ereignis ohne Pflichtfeld in die Liste legen: `mp_emit_event({ k: "hit", cx: 1, cy: 1, oid: 5 })` (kein `dmg`), direkt danach eine echte Truhenänderung auf a.
- Erwartet: b zeigt im Log einmal `progress ev_hit failed`, die Truhenänderung kommt trotzdem an, Geist und Anzeige von a laufen weiter. Ein `evs: null` oder ein Eintrag ohne `s`/`k` in `remote.json` (von Hand eingetragen, Datei danach wieder vom Relay überschrieben) führt zu keiner Zeile `runtime error`.

### B2 Lücke in der Ereignisliste holt eine neue Weltkopie
- Schritte: a und b verbunden, b öffnet ein Menü und bleibt darin (Pause). a gießt oder hackt mehr als 320 Felder (jedes Feld ein Ereignis). b schließt das Menü.
- Erwartet: Log von b zeigt `event gap from <pid>: <alt> -> <neu>` und gleich darauf `requesting world re-sync`; nach der Übernahme der Kopie sind alle Felder von a auch bei b nass bzw. gehackt. Beim Host (a mit angehaltenem b) nur die Log-Zeile, keine Anfrage.

### B3 Eigene Handlungen überleben die Weltkopie
- Schritte: b tritt bei (a hält die Kopie bereit, Bild „Joining ...“ steht noch nicht). Sobald `world snapshot written` im Log von a steht und bevor b die Kopie anwendet (b sitzt in einem Menü), nimmt b ein Schwert aus Truhenplatz 3 und gießt zwei Felder; dann Menü schließen, Kopie wird übernommen. Zweiter Durchlauf: dasselbe mit einer Truhenänderung im Takt vor dem Schlafen (Tageswechsel-Kopie).
- Erwartet: Nach der Übernahme ist Platz 3 bei b leer (Schwert nur im Rucksack), die zwei Felder sind nass; Log von b: `replayed N own events onto the world copy`. `evs` in `out.json` von b wird nicht geleert, bis a quittiert (`ea`). Im Snapshot von a stehen `joiner_ack` und `joiner_sess`.
- Ergebnis 07.12.2026: Fehler gefunden und behoben (def8508), danach OK. Ursache: `mp_ev_trim` kürzte auf der Joinerin ihre eigenen, vom Host schon quittierten Ereignisse, während die Weltkopie noch wartete; die Kopie kannte sie nicht (Schwert kam in Truhenplatz 3 zurück, Gießen verloren). Jetzt kürzt sie nicht, solange `mp_world_apply_pending()` gilt; Log `replayed 4 own events onto the world copy`, Platz 3 leer, Felder nass, gleich wie bei a.

### B4 Weltkopie kompakt
- Schritte: b tritt bei; danach `wc -c` und `head -c 200` auf `momi_mp/world_snapshot.json` von a; Zeit von `world snapshot written` im Log von a gegen Beta 3 vergleichen (Standbild beim Host).
- Erwartet: Die Datei ist eine Zeile ohne Einrückung und deutlich kleiner als in Beta 3 (1,75 MB); b übernimmt die Welt wie zuvor; der Ruckler beim Host beim Bau der Kopie ist kürzer.

### B5 Anwesenheit nur noch aus dem Presence-Zustand
- Schritte: a und b verbunden, b öffnet den Tagesabschluss (Eod) und wartet 20 s; `strace -e openat -p <PID b>` oder `tools/mmapi.py b mp_lab_session` (`jobs`: `partner_up`) beobachten. Dann das Relay von b hart beenden (`kill -STOP` auf die Relay-PID von b aus `lab.sh status`), 10 s warten.
- Erwartet: `mp_status.json` wird auf b nur noch alle 30 Bilder einmal geöffnet (nicht mehr je Takt). Nach dem Einfrieren des Relays wechselt die HUD-Anzeige von b auf „Reconnecting...“ und zugleich gilt die Partnerin als weg: der Eod-Knopf „Next Day“ wird frei, das Fenster pausiert wieder im Hintergrund, „Back to title“ führt ohne Nachfrage zum Titel. Danach `kill -CONT`.
- Ergebnis 07.12.2026: OK. Relay von b eingefroren: b `cur` 0 und `lost` true, Eod-Knopf auf a bleibt gesperrt (Host im Tagesabschluss gibt keine Kopie); nach dem Auftauen beide `cur` 1, `lost` false.

### B6 Steuerdatei neu schreiben ohne Sitzungswechsel
- Schritte: a und b verbunden. Auf a im Co-op-Menü den Haken „Play over Steam“ aus- und wieder einschalten, danach die Adresse neu bestätigen (gleicher Wert). Danach den Einladungscode auf a ändern.
- Erwartet: Bei Haken und Adresse kein zweiter Toast „... joined your farm“, HUD-Anzeige bleibt grün. Erst der neue Einladungscode startet die Sitzung neu (Relay verbindet neu, b fällt mit `wrong_code` heraus, Anzeige wechselt).
- Ergebnis 07.12.2026: Hälfte im Labor: Adresse und Code über `mp_lab_ctrl` bestätigt, `seq` 4, 5, 6 geschrieben, Relay-PID gleich, kein zweiter Toast, `cur` 1. Der Neustart des Relays bei neuem Code ist im Labor nicht prüfbar (feste Relays mit `--code`; der AutoRelay-Ablauf braucht den echten Start über das Spiel). Der Steam-Haken lässt sich ohne Steam nicht prüfen.

### B7 HUD-Anzeige zeigt, dass der Partner im Bett wartet
- Schritte: a und b verbunden, b ist weit weg auf der Karte. a geht ins Bett und wartet (Schlaf-Dialog bestätigen).
- Erwartet: Auf b wechselt die grüne HUD-Anzeige von „<Name a>“ auf „<Name a> is waiting in bed“ (Punkt bleibt grün). Steht a wieder auf, steht wieder nur der Name da. Stattdessen ohne Mod-Einstellung „Partner indicator“: nichts.
- Ergebnis 06.12.2026: OK. Host im Bett: Joinerin sieht grün „<Host> is waiting in bed“ und Toast „… went to bed.“; aufgestanden: nur der Name.

### B8 Partnerspiel eingefroren, Relay-Verbindung steht
- Schritte: a und b verbunden. Auf b das Spiel anhalten (`kill -STOP` auf den Spielprozess im Labor), Relay von b weiterlaufen lassen. 20 s warten, dann `kill -CONT`.
- Erwartet: Auf a nach ca. 15–17 s Toast „Lost connection to <b>. ...“, HUD-Anzeige gold „Reconnecting...“; nach `kill -CONT` innerhalb weniger Sekunden „Back with <b>.“ und wieder grün. Vorher blieb die Anzeige grün, solange nur das Relay von b lebte.
- Ergebnis 07.12.2026: OK. `kill -STOP` auf das Spiel von b: auf a `cur` 1 nach 15 s, 0 nach 18 s, HUD gold „Reconnecting...“; nach `kill -CONT` Toast „Back with ...“, grün (Bilder b8-frozen, b8-lost, b8-back). Zweiter Lauf: Relay von b beendet: a erkennt den Verlust nach etwa 9 s.

### B9 Beitritt scheitert: Grund wird im Spiel gezeigt
- Schritte: a hostet mit Code „abc“. b trägt Code „xyz“ ein und wählt die Farm. Danach auf a die Farm schließen (Rolle aus) und b erneut verbinden lassen.
- Erwartet: Auf b je ein Toast mit dem Text aus dem Co-op-Menü („Invite code doesn't match. ...“, später „Can't reach the farm. ...“), jeder Grund nur einmal, nicht alle 30 Frames erneut. HUD-Anzeige roter Punkt „Can't connect“; sobald die Verbindung steht, wieder grün mit Name.
- Ergebnis 06.12.2026: OK. Falscher Code: ein Toast „Invite code or co-op version doesn't match…“, unerreichbar: ein Toast „Can't reach the farm…“, HUD rot „Can't connect“, danach wieder grün. Neu gefunden und behoben (01610c1): kam der Host nach über einer Minute zurück, blieb „Can't reach <Host>'s farm anymore.“ offen oder kam nach dem Schließen eines Menüs noch, Esc darin führte zum Titel; jetzt schließt es sich mit „Back with …“.

### B10 Verbindung bleibt eine Minute weg
- Schritte: a und b verbunden. Auf a das Spiel hart beenden (`kill -KILL` im Labor, kein Verabschieden). 70 s warten. Dann a neu starten und wieder hosten.
- Erwartet: Auf b nach ca. 2 s Toast „Lost connection to <a>. ...“, gold „Reconnecting...“. Nach 60 s Popup „Can't reach <a>'s farm anymore.“ mit „Back to title“ / „Keep playing alone“ (nicht „closed the farm“). Umgekehrt (b stirbt) hört a nach 60 s „<b> left the farm.“ und beim Wiederkommen „<b> joined your farm.“ statt „Back with“.

### B11 Beenden zum Desktop verabschiedet sich
- Schritte: a und b verbunden. Auf a im Einstellungsmenü „Quit to desktop“ wählen.
- Erwartet: Das Spiel auf a schließt sich nach höchstens ca. 1–2 s (kein Hängen). Auf b sofort das Popup „<a> closed the farm.“ (nicht erst nach 60 s „Can't reach ...“). Umgekehrt (b beendet zum Desktop) hört a „<b> left the farm.“ statt „Lost connection“. Ohne Partner oder Rolle aus: Beenden wie im Grundspiel sofort.

### B12 Kaputter Partnerzustand legt die Geisterfigur nicht lahm
- Schritte: a und b verbunden. Im Labor in b's `momi_mp/remote.json`-Zulieferung (Relay-Testmodus) einmal `"held": 5` bzw. `"appearance": {"assets": null}` einschleusen, danach wieder normalen Zustand senden; gleichzeitig a eine Pflanze gießen.
- Erwartet: Auf b kein Absturz, ein Logeintrag `[MT] ghost ...` (höchstens dreimal), das Gießen von a kommt trotzdem an, die Figur von a läuft nach dem nächsten guten Zustand weiter.

### B13 Versandkiste der Gastspielerin ohne Host
- Schritte: b allein auf der übernommenen Farm (a hat die Farm geschlossen, b spielt weiter: „Keep playing alone“, Rolle noch „join“). b legt eine Rübe in die Versandkiste und geht schlafen.
- Erwartet: Im Tagesabschluss wird die Rübe verkauft und das Gold gutgeschrieben. Mit verbundenem Host dagegen wie bisher: nur a verkauft, b sieht kein doppeltes Gold.

### B14 Host ist mehrere Tage voraus
- Schritte: a hostet und schläft dreimal allein (b nicht verbunden). Dann tritt b mit ihrem alten Stand bei.
- Erwartet: b bekommt beim Übernehmen drei Tagesabschlüsse ihrer Figur (Post von drei Tagen, Ausdauer voll, Tageszähler wie bei a), danach a's Welt und Uhr. Vorher wurde nur ein Tag gerollt, Post und Quests der übrigen Tage fehlten.

### B15 Gebäude mit Innenraum bei abweichender Innenraumliste
- Schritte: a und b verbunden. a baut einen Hühnerstall (Innenraum). Dann im Labor auf b per Debug-Agent einen zusätzlichen Eintrag in `DYNAMIC_GRIDS` anlegen (Liste länger als bei a) und a einen zweiten Stall bauen lassen.
- Erwartet: Erster Stall erscheint bei b, Innenraum betretbar, gleicher `dyn_index` wie bei a. Zweiter Stall: Logzeile „bspawn: dyn index ... asking for a world copy“, kein Stall mit falschem Index, b bekommt kurz darauf die Weltkopie und damit den Stall.

### B16 Backup der eigenen Farm wird beim erneuten Beitritt erneuert
- Schritte: b tritt a bei (Backup entsteht), verlässt die Sitzung, spielt ihr Backup (eigene Farm) einen Tag weiter und speichert. Dann wieder a beitreten. Danach: b auf der übernommenen Welt (a's Farm) spielt, Spiel neu starten, Spielstand laden, erneut a beitreten.
- Erwartet: Erster Fall: Log „hard save written“, das Backup enthält den weitergespielten Tag. Zweiter Fall: Log „hard save kept“, das Backup bleibt b's eigene Farm (modsave `adopted: true`), nicht a's Welt.

### B17 Host ohne Einladungscode bekommt einen
- Schritte: Auf a den Einladungscode leer lassen (frische Konfiguration) und „Open my farm“ wählen. b versucht ohne Code beizutreten, dann mit dem angezeigten Code.
- Erwartet: Die Code-Zeile auf a zeigt sofort sechs Hex-Zeichen statt „not set“, der Code steht auch nach Neustart in der Konfiguration. b ohne Code: `wrong_code`; mit Code: verbunden.

### B18 Einladungscode löschen
- Schritte: Auf a (Host) die Code-Zeile antippen, „-“ eingeben, bestätigen. Dann auf b (Beitretende) dasselbe. Zusatz: auf beiden einen anderen Text eingeben.
- Erwartet (seit 7fcccca): Beim Host bleibt der Code stehen („-“ und „none“ ändern nichts: eine Farm ohne Code öffnet nicht). Bei der Beitretenden löschen „-“ und „none“ den Code (Zeile „not set“, Konfiguration leer). Jeder andere Text bleibt als Code stehen (zugeschnitten, höchstens 32 Zeichen).
- Ergebnis 07.12.2026: OK nach dem neuen Text: Host mit „-“ und „none“ behält den Code; Beitretende löscht ihn; anderer Text wird übernommen und zugeschnitten.

### B19 Ladetext bei einer Nachsynchronisation
- Schritte: b ist auf a's Farm. Im Labor eine Ereignislücke erzwingen (b 20 s mit `kill -STOP` anhalten, a reichlich gießen, `kill -CONT`), sodass b eine Weltkopie anfordert.
- Erwartet: Die Blende auf b zeigt „Catching up with <a>'s farm...“, nicht „Joining <a>'s farm...“. Beim ersten Beitritt weiterhin „Joining ...“, nach dem Schlafen „Waking up...“.

### B20 Texte: Verbindungsverlust, Hochzeitstag, Bettwarten
- Schritte: Verbindungsverlust herbeiführen (B10), einen Hochzeitstag erreichen (M-Tests), im Bett auf den Partner warten, einmal mit Tastatur und einmal mit Controller.
- Erwartet: „Lost connection to <Name>. Waiting for them to come back...“; „Today is your wedding day! Stand next to <Name> to begin.“; im Bett „Waiting for your partner... Interact or move to get up.“ ohne Tastenname (gilt für Controller gleichermaßen).

### B21 Geisterfigur: Zeichenfehler lässt den Bildschirm nicht schwarz
- Schritte: Im Labor per Debug-Agent `obj_mp_ghost.par` einmal auf `undefined` setzen, während die Partnerfigur sichtbar ist (erzwingt den Fehlerpfad im Draw).
- Erwartet: Eine Logzeile „ghost render failed“, das Bild bleibt sichtbar (Ziel zurück auf den Bildschirm), keine zweite Ausnahme aus dem Fehlerpfad; nach dem nächsten Zustand zeichnet die Figur wieder.

### B22 Tägliches Geschenk kommt nur einmal an
- Schritte: a und b verheiratet, neuer Morgen: b erhält a's Geschenk. Dann b's Spiel neu starten (Stand laden) und wieder beitreten, während a noch nicht neu gestartet hat (a's Ereignisliste enthält das Geschenk noch).
- Erwartet: Nach dem Neustart kein zweites „<a> left something for you.“ und kein zweites Item; am nächsten Tag kommt das Geschenk wieder. Modsave `bonds[].gr` trägt den Tag.

### B23 Belegter Port wird im Menü gemeldet
- Schritte: Auf dem Host-PC vor dem Spielstart ein anderes Programm an UDP 7777 binden (z. B. `nc -u -l 7777`). Spiel starten, Co-op-Menü, „Meine Farm öffnen“.
- Erwartet: Statuszeile zeigt den Text zu `status_port_busy` statt „Farm open, waiting…“; mp_status.json enthält `state: error, detail: port_busy`. Nach Freigabe des Ports und erneutem „Meine Farm öffnen“ (neue seq) öffnet die Farm normal.
  Hinweis: Ein Relay im festen Modus (`host --port ... --code ...`, wie es das Labor startet) löscht `mp_status.json` beim Beenden und meldet `port_busy` nicht; die Meldung kommt vom AutoRelay (Start nur mit Flags, liest `mp_control.json`). Im Labor deshalb den AutoRelay mit `--port`, `--dir` und `--code` starten.
- Ergebnis 07.12.2026: OK mit AutoRelay (Labor 2 allein): mit belegtem Port `state: error, detail: port_busy`, nach Freigabe und neuer `seq` `listening`.

### B24 Host ohne Steam sieht es in der Statuszeile
- Schritte: Auf dem Host-PC das Spiel ohne laufendes Steam starten (oder die Steam-Bibliothek unerreichbar machen, z. B. `--steam` mit falschem Pfad), Co-op-Menü, „Meine Farm öffnen“, kein Partner verbunden.
- Erwartet: Statuszeile zeigt den Text zu `status_hosting_steam_off` (Farm offen im Netz, Steam nicht erreichbar) statt „Farm open, waiting…“; mp_status.json enthält `state: listening, detail: steam_off`. Sobald Steam läuft, verschwindet `detail` und die Zeile zeigt wieder „waiting for your partner“; mit verbundenem LAN-Partner steht immer „On your farm with …“.
- Ergebnis 06.12.2026: OK ohne Steam. `listening`, `detail: steam_off`, Text „Farm open on your network. Steam isn't reachable…“; Kästchen aus → `detail` leer (97f550f bestätigt).

### B25 Statustexte beim Steam-Beitritt raten richtig
- Schritte: Beitritt über Steam, während der Partner sein Spiel noch nicht offen hat; danach Beitritt ohne laufendes Steam; danach einen beliebigen anderen Fehler (z. B. Relay-Sitzung bricht ab, `detail: relay_error`).
- Erwartet: Nacheinander die Texte zu `status_unreachable_steam` („partner's farm … their game is open“, keine Adresse erwähnt), `status_steam_off` („We'll connect as soon as it's up“) und `status_error` („Trying again…“); keiner fordert zum erneuten Wählen der Farm auf, da der Helfer selbst weiter versucht. mp_status.json trägt `detail: unreachable_steam` beim Steam-Fall.
- Ergebnis 06.12.2026: `steam_off`-Text OK (siehe S3). `unreachable_steam` und `relay_error` brauchen Steam bzw. ließen sich im Labor nicht auslösen.
## Co-op im Hauptmenü (Zweig feat/titlecoop, docs/PLAN-TITLE-COOP.md) – im Labor gelaufen (06.12.2026)

Was neu ist: Knopf „Co-op“ auf dem Titelbild (Platz von „Settings“, Settings/Credits/Exit rücken nach unten), `MpTitle.gml`. Ablauf: Co-op → „Open my farm“ / „Join a farm“ / „Back“ → Warteseite → „Continue“ / „New Game“ / „Load Game“ (nur bei mehr als einem Spielstand) / „Back“.
Vorbereitung: **nur im Labor** (`tools/lab-up.sh` stellt die Rollen selbst; für diese Tests Spiele frisch starten und NICHT auf die Rollen aus lab-up verlassen, die Rolle kommt hier vom Titel). Screenshots mit `tools/lab.sh shot a|b <Datei>`. Tasten mit `tools/lab.sh key <inst> <Taste>`. Der Klick auf „Co-op“ ist `tools/lab.sh coop <inst>` (960,654 bei 1920x1080, gemessen 06.12.2026; Continue 960,294, New Game 960,414, Knopfabstand 120). Im Labor fragt b bei jedem Beitritt nach der Adresse, weil „127.0.0.1“ als nicht gesetzt zählt (`lab.sh type b 127.0.0.1; lab.sh key b Return`); 127.0.0.2 ist im Labor nicht erreichbar (Antworten kommen von 127.0.0.1). Der MMAPI-Agent antwortet auf dem Titelbild nicht; Konfiguration für Titeltests bei gestopptem Spiel in `mistria_together.json` ändern.
Ein Relay je Seite muss laufen (a: host, b: join), sonst zeigt die Warteseite „Co-op helper isn't running“ (das ist TC6).

### TC1 Der Knopf ist da und die anderen Knöpfe stimmen noch
- Schritte: Spiel a frisch starten, Intro abwarten, `lab.sh shot a tc1-title.png`. Dann `lab.sh click a 960 294` (Continue) NICHT drücken; stattdessen Maus über jeden Knopf und Screenshot (`tc1-hover.png`).
- Erwartet: Reihenfolge Continue, New Game, Load Game (nur mit Spielständen), Co-op, Settings, Credits, Exit; gleicher Abstand, gleiche Breite und Schrift wie die anderen, Aufschrift „Co-op“; Hover-Rahmen wie bei den anderen. Continue und New Game stehen bei y=294 und y=414 (sieben Knöpfe: das Logo rückt 12 Zeilen hoch, `mt_title_fit`). In `lab.sh log a 50` steht „title: Co-op button inserted at line N“, keine Warnung „could not add“. Weitere Rückkehr zum Titelbild (Spiel → Menü → „Back to title“): der Knopf ist wieder da, genau einmal.
- Ergebnis 06.12.2026: Fehler, behoben. Reihenfolge, Breite, Schrift, Hover-Rahmen OK; „Exit“ war bei 1920x1080 unten abgeschnitten (sieben Knöpfe überschreiten die 270 Zeilen des Titel-Canvas), bei 1280x720 auch das Logo oben. Fix: `mt_title_fit` (683ce0e, 16929ac). Danach OK, Logzeile wie TC8.

### TC2 Tastatur und Controller
- Schritte: Titelbild, Maus nicht bewegen. `lab.sh key a Down` bis auf „Co-op“, `lab.sh shot a tc2-sel.png`, `lab.sh key a e`. Danach die Auswahl mit `Down`/`Up`, `Escape`.
- Erwartet: Die Auswahl läuft ohne Lücke durch alle Knöpfe (auch an „Co-op“ vorbei zu Settings und zurück), „Co-op“ trägt den Auswahlrahmen, `e` öffnet das Auswahlfenster „Co-op“ mit drei Knöpfen, `Escape` schließt es ohne Folgen (Rolle bleibt Solo, `lab.sh log a 30` ohne „role“-Zeile). Mit der Maus dasselbe per Klick.
- Ergebnis 06.12.2026: OK. `Down` läuft über alle sieben Knöpfe (mit Umbruch), `e` öffnet „Co-op“ mit Open my farm / Join a farm / Back, `Escape` schließt; keine „role“-Zeile, `mp_control.json` unverändert. Hinweis: direkt nach einem Mausklick auf „Co-op“ ist im Fenster nichts ausgewählt; erst `Down` wählt den ersten Eintrag.

### TC3 Host: Warten, Beitritt, Continue
- Schritte: a: `lab.sh coop a`, „Open my farm“ wählen (`Down`/`e` oder Klick). `lab.sh shot a tc3-a-wait.png`. b: Titelbild, „Co-op“, „Join a farm“; Adresse und Code stehen schon in den Co-op-Einstellungen von b (sonst TC4). `lab.sh shot b tc3-b-wait.png` und danach `tc3-a-joined.png`, `tc3-b-conn.png`.
  Auf beiden dann im Auswahlfenster „Continue“ (`tc3-a-choose.png`).
- Erwartet: a: „Waiting for your partner...“, wechselt nach dem Beitritt auf „Your partner joined.“ und das Fenster wird zur Auswahl Continue / New Game (/ Load Game) / Back. b: „Looking for the farm...“, dann „Connected to your partner's farm.“ und dieselbe Auswahl. „Continue“ lädt wie der Knopf auf dem Titelbild, im Spiel stehen beide verbunden (HUD-Punkt grün, `mp_status.json`: state connected, role host/join), b bekommt die Welt von a. Die Rolle ist nicht „Solo“ (Co-op-Reiter zeigt Open my farm / Join a farm).
- Backup des Hosts: vor dem Test die Backup-Dateien von a entfernen (Spielstand mit Ident 1000000001 und `backup_<id>_host.json` im Mod-Datenordner). Nach „Continue“ steht in `lab.sh log a 50` nach dem Laden „hard save written (activating host)“ (kein „hard save skipped“ mehr); die Ladeliste zeigt den Backup-Spielstand. Kein Speichern während des Ladebilds (Zeile kommt erst, wenn die Farm sichtbar ist).
- Ergebnis 06.12.2026: OK. a „Waiting for your partner...“ → „Your partner joined.“ + Auswahl; b „Looking for the farm...“ → „Connected to your partner's farm.“ + Auswahl; nach Continue beide verbunden (a listening/host/peers 1, b connected/join), b „world applied: 26/26 locations“ (in `gs.out`, nicht in log.txt), Log a „hard save written (activating host)“, Backup-Spielstand und Marker neu. Hinweis: die Seite von a bleibt auf „joined“, auch wenn die Partnerin wieder geht; der Host-Relay meldet „did not write a snapshot within 20s“, solange a noch auf dem Titel steht (im Spiel wird neu geliefert).

### TC4 Join ohne gespeicherte Adresse und ohne Code
- Schritte: Auf b Adresse und Code leeren (Co-op-Reiter oder Konfigurationsdatei von b), Titelbild, „Co-op“, „Join a farm“.
- Erwartet: Zuerst das Texteingabefenster „Host's address“ (Startwert leer; „127.0.0.1“ zählt als nicht gesetzt), nach Bestätigen das Fenster „Invite code (ask the host)“, danach die Warteseite. Beides ist danach gespeichert (Co-op-Reiter zeigt es). Mit Steam-Haken nur die Code-Abfrage. Mit schon gespeicherter Adresse und Code kommen keine Fenster. Abbruch: im Adress- oder Code-Fenster `Escape` (und getrennt: B, Klick neben das Fenster) → Fenster zu, Titelbild wie vorher, Rolle Solo, Konfiguration und `mp_control.json` unverändert (Adresse bleibt leer bzw. „127.0.0.1“, Code leer, kein Eintrag im Log). „Confirm“ bleibt gesperrt, solange das Feld leer ist.
- Host ohne Code: auf a den Code leeren, „Co-op“ → „Open my farm“. Erwartet: das Fenster „Invite code (tell your partner)“ vor der Warteseite; der Code steht danach im Co-op-Reiter von a. Mit b (gleicher Code) kommt die Verbindung zustande; mit gespeichertem Code kein Fenster.
- Ergebnis 06.12.2026: Fehler, behoben. Fenster, Reihenfolge und Speichern OK, „Confirm“ bleibt leer gesperrt (Return tut nichts). `Escape` schloss die Textfenster nicht (das Spiel nullt alle Tasten außer Enter, solange ein Textfeld Eingabe nimmt, Anchor.gml:194-201); Fix 16929ac: die Ask-Stufe liest Esc selbst und leert das Feld vorher. Danach: Esc im Adress- und im Codefenster (auch mit Text im Feld) → Fenster zu, Konfiguration und `mp_control.json` unverändert, keine Logzeile. Spielverhalten, nicht änderbar: Klick neben das Fenster mit Text im Feld zählt als Bestätigen (Await-Link von `text_input_popup`), die Taste B tippt ein „b“. Host ohne Code: Fenster „Invite code (tell your partner)“ (bis 3de49b0: „…; type - to clear“), danach Warteseite, Code in Konfiguration und Steuerdatei; b mit gleichem Code verbunden.

### TC5 Zurück ohne Nebenwirkung
- Schritte: a: „Co-op“ → „Open my farm“ → Warteseite → „Back“ (und getrennt: `Escape`, Klick neben das Fenster). Danach `lab.sh log a 50`, Inhalt von `mp_control.json`, Co-op-Reiter (Settings).
  Dasselbe in der Auswahl „Continue / New Game“ (Back dort) und im ersten Auswahlfenster („Back“).
- Erwartet: Titelbild wie vorher, Rolle wieder „Solo“ (Co-op-Reiter), Steuerdatei `role: off`, Relay wird `idle`, kein Laden, kein Fenster bleibt offen. „Co-op“ lässt sich sofort wieder öffnen. Solo-Test: Titel → „Continue“ ohne je „Co-op“ anzufassen: Rolle bleibt Solo, nichts vom neuen Ablauf zu sehen.
- Alte Weltkopie: b „Co-op“ → „Join a farm“ → „Connected“, a lädt zuerst (Continue), warten bis in `momi_mp` von b `mp_apply_world` und `world_snapshot.json` liegen, dann b „Back“. Erwartet: beide Dateien sind weg (`ls`); b danach solo „Continue“: kein Ladebild „Joining ...“, keine Backup-Speicherung im Log. Gegenprobe: b „Join a farm“ → „Continue“, während a schon im Spiel ist: die Kopie kommt frisch und wird genau einmal angewendet.
- Ergebnis 06.12.2026: OK. Back, Escape, Klick daneben auf Warteseite und erstem Fenster: `mode off`, Relay `idle`, Titel wie vorher, keine Logzeile; Back in der Auswahl ebenso. `mp_apply_world` und `world_snapshot.json` nach Back weg; Solo-Continue ohne „Joining“, ohne Backup-Zeile; Gegenprobe: genau ein weiteres „world applied“.

### TC6 Warteseite ohne Relay und bei Fehlern
- Schritte: Relay von b beenden (nur das Labor-Relay), b: „Co-op“ → „Join a farm“, 6 s warten, Screenshot. Dann Relay wieder starten. Weiter: a als Host ohne Gast lassen, b mit falschem Code.
- Erwartet: Ohne Relay nach etwa 3 s „Co-op helper isn't running“; wenn das Relay startet, wechselt der Text von selbst. Falscher Code: „Invite code doesn't match...“ auf b. Es erscheint nie „connected“ aus einer alten Sitzung (Status zählt nur, wenn seine Rolle zur gewählten passt).
- Joiner zuerst: a bleibt auf dem Titelbild ohne „Co-op“, b „Co-op“ → „Join a farm“. Erwartet: „Looking for the farm...“, nach etwa 5 s „Can't see the farm yet. Your partner needs to choose Open my farm...“ (nicht „Can't reach the farm. Check the address...“; der Co-op-Reiter von b zeigt weiter den Reiter-Text). Dann a „Open my farm“: b wechselt von selbst auf „Connected to your partner's farm.“ (bis zu etwa 15 s, Relay-Wiederholabstand).
- Port belegt: auf a den Co-op-Port vorher mit `nc -u -l 7777` (Labor-Port von a) belegen, dann a „Co-op“ → „Open my farm“. Erwartet: statt „Waiting for your partner...“ nach kurzer Zeit „Can't open the farm: the co-op port is already in use on this PC...“; `mp_status.json` von a: state error, detail port_busy; dasselbe Wort im Co-op-Reiter. `nc` beenden, „Back“, erneut „Open my farm“: wieder „Waiting for your partner...“. (Im Labor ohne `nc`: `python3 -c 'import socket,time;s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);s.bind(("0.0.0.0",7778));time.sleep(600)'` im Hintergrund, PID merken und nur diese beenden.)
- Ergebnis 06.12.2026: OK. Ohne Relay nach etwa 3 s „Co-op helper isn't running“, nach dem Relay-Start von selbst „Connected to your partner's farm.“ (a hostete). Falscher Code: „Invite code or co-op version doesn't match. Ask the host to check both, fix the code here, then choose your farm again.“, `detail wrong_code`, Joiner hört nach drei Abweisungen auf (Relay b: „The join code was refused several times; not trying again.“), Relay a dreimal „[NET] Rejected 127.0.0.1: wrong join code.“, der Code steht in keinem Log. Joiner zuerst: „Looking for the farm...“ → nach etwa 5 s „Can't see the farm yet. Your partner needs to choose Open my farm. If they already did, check the address in Settings > Co-op.“ (`detail unreachable`) → a „Open my farm“ → b innerhalb 1 s „Connected“. Port belegt: Text „Another program is using the co-op port. Close it, or change the port in Settings > Co-op, then open your farm again.“, `state error, detail port_busy`, Relay a „Port 7778 is already in use; the farm is not open.“; nach Back und Freigabe wieder „Waiting“/„joined“.

### TC7 New Game und Load Game mit gewählter Rolle
- Schritte: Wie TC3, in der Auswahl „New Game“ (beide). Dann zurück zum Titelbild, Load-Spielstände mehr als einer, „Co-op“ → … → „Load Game“.
- Erwartet: „New Game“ startet die Figurenwahl wie im Titel („Co-op“ ändert nichts daran), die Rolle bleibt bis ins Spiel (kein „role off“ im Log); Intro läuft bei beiden im Gleichschritt (PLAN joinflow). „Load Game“ öffnet die Ladeliste des Spiels; nach dem Laden steht die Rolle (die vom Titel gewählte gewinnt über die im Spielstand). Zurück aus der Ladeliste (Back der Liste): die Auswahl „Continue / New Game“ erscheint wieder.
- Ergebnis 06.12.2026: OK (nur bis zur Rollenwahl, ohne neuen Spielstand). „New Game“ auf a (Host) startet den Prolog (die Figurenwahl liegt im Spiel in der Prologszene), Rolle bleibt host (`mp_status.json` host/listening, keine „role off“-Zeile), kein neuer Spielstand in `saves/`; zurück per `mp_lab_to_title` (wie Spiel beenden: Rolle aus). „Load Game“ aus der Auswahl öffnet die Ladeliste, Esc/Back: die Auswahl „Your partner joined.“ steht wieder, Rolle host. Gleichschritt des Intros nicht geprüft (L-Tests).

### TC9 Host entscheidet, die Joinerin startet selbst (Zweig feat/title-hostdecides) – Labor 8 teilweise gelaufen (L1-L5), TC9c/e/f offen
- Neue Erwartung für TC3, TC6 „Joiner zuerst“ und TC7: b bekommt nie die Auswahl; statt „Connected to your partner's farm.“ steht auf b „Connected. Waiting for your partner to start the game...“ (nur Back), bis a seine Welt gestartet hat. Nur a wählt Continue / New Game / Load Game.
- TC9a: `lab.sh coop a`, „Open my farm“; `lab.sh coop b`, „Join a farm“. 40 s warten: b ohne Auswahl, kein `mp_apply_world` in `momi_mp` von b, im Relay-Log von a etwa alle 27 s „did not write a snapshot“ (Nachfrage der Joinerin alle 27 s). a „Continue“: b startet in wenigen Sekunden selbst (Continue, dann „Joining ...'s farm...“). `lab.sh log b 50`: „hard save written (activating join)“ vor dem Anwenden; `gs.out` von b genau ein „world applied“, auch 60 s später; Relay b „World snapshot complete“.
- TC9b: a „Load Game“, dann Escape: b wartet weiter. a „Continue“: b startet.
- TC9c: a „Back“ in der Auswahl: b zeigt wieder „Can't see the farm yet...“ und startet nicht; a öffnet die Farm neu: b zeigt den Wartetext und startet erst nach a's neuem Continue (keine alte Kopie).
- TC9d: b Escape auf der Warteseite: solo, `mp_control.json` mode off, `mp_apply_world` und `world_snapshot.json` weg.
- TC9e: a schon in der Welt, b tritt vom Titel bei: b startet wenige Sekunden nach der Verbindung.
- TC9f: nur `saves` von b beiseite legen: b bekommt New Game (Figurenwahl), Farmname dort mit a's Namen in grün und gesperrt (Tippen tut nichts; Name, Geburtstag, Outfit gehen; Outfit-Vorlage wechseln behält die Sperre), und übernimmt a's Welt nach day_zero; Karte und Load Game von b zeigen a's Farmnamen. Ordner danach zurück. Log: `title`/`customization` ohne Warnung.
- Ergebnis 06.12.2026 (Labor 8, Port 7785, Relays von Hand gestartet): TC9a OK (b wartet ohne Auswahl, startet nach a's Continue selbst, genau eine Weltkopie; Nachfrage-Takt zuerst 10 s: zweite Kopie, auf 27 s gestellt, danach eine). TC9b OK. TC9d OK (solo, mode off, kein `mp_apply_world`/`world_snapshot.json`/`mp_resync`). TC3/6/7: b startet nach a's Continue bzw. 2 s nach Start Game (New Game), Auswahl nie bei b. Regression Beitritt in der Welt OK (Rolle per `mp_lab_role`, nicht per Klick auf „Join a farm“).
- OFFEN: TC9c (Relay lief im Labor nach a's Back weiter, deshalb nie „Can't see the farm yet“; echtes Spiel stoppt das Relay), TC9e (a in der Welt, b vom Titel; nur der Beitritt in der Welt lief), TC9f (b ohne Spielstand) und der Klickpfad „Join a farm“. Nach b's Back stand `mp_status.json` noch auf „connected“ (Handrelay lief weiter), im echten Spiel zu prüfen.
- Gebaut 06.12.2026 (MpSaves.gml): Farmname im Weltkopie-Header, gesperrtes Feld, Co-op-Marken im Load-Menü; im Labor noch nicht gelaufen (SG1-SG8, TC9f). Dass die Weltkopie während der Figurenwahl wartet, belegt bisher nur der Code (`mp_world_game_is_busy`).
- TC9g: b hat einen Co-op-guest-Stand und einen neueren Solo-Stand: b startet mit dem Co-op-guest-Stand (nicht Continue), der Solo-Stand bleibt unberührt. b hat nur Solo-Stände: New Game mit gesperrtem Farmnamen, kein Solo-Stand wird überschrieben.
- Ergebnis 07.12.2026 (Labor 8, Port 7785, zwei echte Spielinstanzen, Relays von Hand): SG1-SG8 OK (SG5 nur Tastatur, Pad offen), TC9c OK (Relay von a per PID gestoppt, um den Stopp des echten Spiels nachzustellen), TC9e OK (Verbindung bis Weltkopie unter 5 s), TC9f OK, TC9g beide Teile OK (Co-op-guest-Stand gewinnt gegen den neueren Solo-Stand; nur Solo-Stände: New Game mit gesperrtem Namen, Hashes der Solo-Stände vor und nach gleich). Fund: die Zeilen-Marken fehlten zuerst, weil die Laufzeit kein `instanceof` kennt (Fix 87e24be, `[$ "text"]`). Beobachtet: erste Sicherung eines Joiners ist nur „Backup“, „Co-op guest“ erst nach dem ersten Tagesende; Stift-Symbol bleibt auf dem gesperrten Feld (Kosmetik); Einladungscode zeigt im Labor „undefined" (Handrelay).

### SG Spielstand-Marken und Farmname (Zweig feat/title-hostdecides, MpSaves.gml) – Labor offen
Marke = Textanhang hinter dem Namen im Load-Menü: „Co-op host“ / „Co-op guest“ / „Backup“, Header-Farbe; Quelle ist die MMAPI-Datei je Farm (`role`, `adopted`), Sicherungen an `save_ident` 1000000001/2.
- SG1: a/ mit Solo-, Host-, adoptiertem Stand und Sicherung: Load Game zeigt die drei Marken, Solo-Zeile unverändert; Bild mit langem Namen (ca. 143 px) neben der Uhr, kein Überlappen.
- SG2: Mod-Datei ohne `adopted` und `role` „join“: „Co-op guest“. Kaputtes JSON, JSON-Liste, fehlende Datei: keine Marke, kein Absturz.
- SG3: Host über Co-op > Load Game: Cursor auf der neuesten „Co-op host“-Zeile (und sichtbar); Reihenfolge unverändert. Normales Load Game: Cursor oben.
- SG4: Spielstand löschen: Liste neu aufgebaut, Marken bleiben.
- SG5: nur Tastatur, wenn möglich Pad: Marken nehmen nie den Fokus.
- SG6: b ohne Stand: Co-op > Join > Figurenwahl: Farmname von a in grün, Tippen tut nichts; danach auf b: Load zeigt a's Farmnamen und „Co-op guest“.
- SG7: b mit adoptiertem Stand und eigenem Farmnamen: nach der Kopie zeigen Karte und Load a's Namen; die Sicherung behält ihren.
- SG8: Host spielt Co-op > Settings > Back to title > Load Game: weiter „Co-op host“. Host wählt in der Welt Solo, zurück zum Titel: keine Marke. `world_snapshot.json` von b unlesbar vor der Figurenwahl: Feld bleibt bearbeitbar (der Name des Hosts ist unbekannt, die Weltkopie setzt ihn später, falls sie einen hat), kein Absturz.
- SG9: Gast-Sitzung, zurück zum Titel, New Game (ohne Neustart): `adopted` in der neuen Farm ist false, keine Marke „Co-op guest“.
- Ergebnis 08.12.2026 (v6/s49-hoststand, Labor 3, f0f2230; Bilder `docs/v6/s49/`): SG1, SG2 (auch ohne Altordner-Datei: keine Marke), SG3, SG4, SG5 (Tastatur), SG6 beide Hälften, SG8 (Teil) OK; SG7 nicht gelaufen (im Labor gleiche Farmnamen).
- Ergebnis 08.12.2026 (Labor 7, release/1.0 bei 4139fa2; Bilder `docs/v6/s02/`): SG1 OK (Backup, Co-op guest, Co-op host und Solo-Zeile unverändert, `sg1-load-top.png`, `sg1-load-mid.png`, `sg1-load-end.png`). SG2 OK (Mod-Datei ohne `adopted` mit `role` join: Co-op guest; kaputte oder fehlende Datei: keine Marke, kein Absturz, `sg2-top.png`, `sg2-end.png`). SG3 OK (Co-op > Load Game mit Tastatur: Cursor liegt auf der ersten, also neuesten, „Co-op host“-Zeile, `sg3-load-cursor.png`; mit Mausklick bleibt der Cursor aus, so ist das Spiel). SG4 OK (Löschen: Liste neu aufgebaut, Marken bleiben, `sg4-rowmenu.png`, `sg4-confirm.png`, `sg4-after.png`). SG5 nur Tastatur OK (Down, Down, e; Marken nehmen keinen Fokus), Pad offen. SG6 OK, erste Hälfte (b ohne Stand, Co-op > Join: nach dem überspringbaren Vorspann steht die Figurenwahl mit dem Farmnamen von a in Grün ohne Stift-Symbol, Klick und Tippen ändern nichts, `sg6-b-farm-locked.png`, `sg6-b-typed.png`); zweite Hälfte (Load auf b zeigt a's Namen und „Co-op guest“) nicht neu gelaufen, braucht ein Tagesende bei b. SG7 nicht neu gelaufen (b mit adoptiertem Stand, Labor 8 vom 07.12.2026 bleibt der Beleg). SG8 OK (Host über Co-op geladen, Einstellungen > Exit > Return to Main Menu > Close farm: Mod-Datei weiter `role` host, Load Game zeigt „Co-op host“, `sg8-host-after-title.png`; Solo-Weg über das normale Continue: Mod-Datei auf `role` off, keine Marke, `sg8b-solo-no-mark.png`, `sg8a-top.png`); unlesbare `world_snapshot.json` bei b nicht neu gelaufen.
- Lauf 08.12.2026 (v6/s04-notspeicher, Labor 6, ein Spiel, Notfall-Slot vorhanden): SG1 nur zum Teil (Zeilen „Co-op host“ und „Emergency“ nebeneinander, 35 Dateien einer Farm, nichts überlappt, Reihenfolge nach Zeit; Solo-, Gast- und Backup-Zeilen gibt es in dieser Farm nicht). SG3, SG8 (Co-op-Weg) und die Wahl „Continue“ des Hosts mit Notfall-Stand brauchen ein zweites Spiel (Speicherregel 8 GB). SG4 nicht gelaufen: die Löschabfrage ließ sich im Laborbildschirm nicht bedienen (Taste Entf dunkelt ab, kein sichtbares Fenster, Esc und Klick auf Back ohne Wirkung; 35 Dateien unverändert).
- Risiko: wählt a „New Game“, beantwortet sein Spiel eventuell schon im Prolog; b übernähme dann eine frühe Welt (prüfen).

### TC8 Hook-Zeitpunkt, Rückkehr, Mausrad und kleine Fenster
- Schritte: Frischer Start (Logos), `lab.sh log a 50` auf „title: watching“ und „inserted“; danach Spiel → „Back to title“ → Knopf prüfen; Titelbild bei 1280x720 (Spiel-Einstellung Fenstergröße) ansehen.
- Erwartet: „watching“ steht vor „inserted“; der Knopf erscheint erst, wenn die Knöpfe eingeblendet sind (kein Sprung der unteren Knöpfe während der Einblendung); bei kleiner Auflösung ragt die Knopfreihe nicht über den Rand. Fehlt der Knopf: Warnung im Log lesen („no menu or canvas in the hook“ = Hook liefert das Menü nicht, dann `ANCHOR.get_menu(Menu.Title)` in `mt_title_attach` verwenden).
- Ergebnis 06.12.2026: OK. Log a: „watching for the main menu“ → „column over by 12 rows (canvas 270); logo up 12, gaps closed by 0“ → „Co-op button inserted at line 3“; nach Rückkehr zum Titel genau einmal wieder. 1280x720 (b, `settings.window_x/y` in `settings.json`): „column over by 27 rows (canvas 240); logo up 7, gaps closed by 4“, alle sieben Knöpfe und das Logo im Bild (vorher ragten Logo-Oberkante und Exit heraus; Fix 16929ac).
## Partner auf der Karte (Zweig feat/mapmarker) – im Labor gelaufen (06.12.2026)

Was neu ist: Auf der Karte (Tagebuch, Taste `M`) steht die Figur der Partnerin als zweites kleines Spielersymbol (`spr_ui_generic_icon_npc_small_player`, grün getönt wie der Punkt der HUD-Anzeige) in dem Kartenpunkt, den das Spiel für ihren Ort wählt (`MpMap.gml`). Der Name erscheint auf einem Schild über dem Symbol, wenn die Maus darauf steht (Gamepad: immer).
Vorbereitung: `tools/lab-up.sh`, a = Host, b = Gast, verbunden, beide in der Welt. Screenshots mit `tools/lab.sh shot a|b <Datei>`; die Karte öffnet `tools/lab.sh key a m` (oder Tagebuch, Kartenseite). Jeder Test auf beiden Seiten (a sieht b, b sieht a).

### MM1 Beide draußen: Symbol am richtigen Punkt, Name beim Überfahren
- Schritte: beide auf der Farm, b etwa 10 Schritte von a entfernt. `lab.sh key a m`, `lab.sh shot a mm1-a.png`. Maus auf das grüne Symbol (von Hand), `lab.sh shot a mm1-a-hover.png`. Dasselbe auf b.
- Erwartet: Auf a stehen zwei Spielersymbole im selben Kartenpunkt nebeneinander (das eigene unverändert, das der Partnerin grün getönt, nichts überlappt). Mit der Maus darauf ein Schild mit dem Namen von b über dem Symbol; Maus weg: Schild weg. Das Symbol ist erkennbar ein Spielersymbol (nicht dunkel oder unleserlich durch die Tönung; sonst die Farbe in `mp_map_marker_build` ändern). Auf b dasselbe mit dem Namen von a.
- Ergebnis 06.12.2026: OK auf beiden Seiten. Zwei Symbole nebeneinander, das der Partnerin grün und lesbar, Name beim Überfahren, weg beim Wegziehen. Hinweis: das Schild hat wie alle Toasts links keinen Rand (Sprite des Spiels).

### MM2 Sie läuft, die Karte bleibt offen
- Schritte: a öffnet die Karte (Farm-Seite) und lässt sie offen. b läuft von der Farm Richtung Stadt (über die Kartenpunkt-Grenze), dann zurück. `lab.sh shot a` alle 2 s.
- Erwartet: Das Symbol von b wandert beim Überschreiten der Grenze in den anderen Kartenpunkt (höchstens etwa 1 s nach dem Schritt), die Symbole im alten Punkt rücken wieder zusammen (kein Loch). Keine Zeile `failed` in `lab.sh log a 100`.
- Ergebnis 06.12.2026: OK. Bei offener Karte wandert das Symbol mit (Farm → Stadt → Laden → Haus), alter Punkt rückt zusammen.

### MM3 Sie ist in einem Gebäude oder in einem anderen Gebiet
- Schritte: b betritt das Haus auf der Farm; a (draußen) öffnet die Karte. Dann b im Laden in der Stadt: a auf der Farm-Seite (kein Symbol), dann Tab/Pfeil zur Stadt-Seite. Dann b in der Mine (Dungeon).
- Erwartet: Haus: Symbol im Kartenpunkt des Hauses, so wie das eigene Symbol (Gegenprobe: a geht ins Haus, das eigene Symbol steht am selben Punkt). Stadt: auf der Farm-Seite kein Symbol, auf der Stadt-Seite im Punkt des Ladens. Mine: auf keiner Seite ein Symbol, kein Fehler.
- Ergebnis 06.12.2026: OK. Haus: Punkt des Hauses; Laden: Stadt-Seite im Ladenpunkt, Farm-Seite ohne Symbol; Mine: auf keiner Seite ein Symbol, kein Fehler.

### MM4 Tabwechsel und Neuöffnen
- Schritte: Karte öffnen, mehrmals zwischen den Seiten wechseln (Tabs, Pfeile, Pfeiltasten), zurück zur Seite mit b, Karte schließen und neu öffnen.
- Erwartet: Das Symbol ist nach jedem Wechsel sofort wieder da (genau eines, nicht doppelt) und weg, wenn die Seite b nicht zeigt. Nach dem Neuöffnen wieder da. Eigenes Symbol und Symbole der Dorfbewohner unverändert.
- Ergebnis 06.12.2026: OK. Seitenwechsel und Neuöffnen: genau ein Symbol, nur auf der Seite der Partnerin.

### MM5 Nicht verbunden und Solo
- Schritte: (a) Relay von b beenden (nur Labor-Relay), 3 s warten, Karte auf a öffnen. (b) b wieder verbinden, Karte offen lassen. (c) Rolle `off` (Solo) auf a, Karte öffnen, `lab.sh log a 100`.
- Erwartet: (a) kein Symbol von b. (b) Symbol erscheint nach der Verbindung (etwa 1 s), ohne die Karte neu zu öffnen. (c) Karte sieht aus wie ohne Mod, kein neuer Logeintrag.
- Ergebnis 06.12.2026: OK. Relay der Joinerin weg: Symbol und Tönung nach 5–15 s weg; zurück: Symbol ohne Neuöffnen; Solo: Karte wie ohne Mod.

### MM6 Schlafende, volle Kachel, Gamepad
- Schritte: b schläft (Tagesende-Bild); a öffnet die Karte. Dann drei Dorfbewohner im selben Punkt wie b (Stadt, Mittag): Karte auf a. Gamepad (falls vorhanden) an a.
- Erwartet: Schlafende: Symbol am Ort ihres Betts (letzter Ort). Volle Kachel: alle Symbole in einem sauberen Raster ohne Überlappung, Symbol von b als letztes. Gamepad: Name von b steht immer auf dem Schild.
- Ergebnis 06.12.2026: OK für Partnerin im Haus/Bett und volle Kachel (Laden mit Dorfbewohnern, sauberes Raster). Gamepad: im Labor keiner.

### MM7 Der Tab der Seite, auf der sie ist, leuchtet grün
- Schritte: b in der Stadt (Laden), a auf der Farm öffnet die Karte (Farm-Seite), `lab.sh shot a mm7-a.png`. Dann b in die Mine (Dungeon); `lab.sh shot a mm7-mine.png`. Dann b zurück auf die Farm; Karte auf a bleibt offen, `lab.sh shot a mm7-farm.png`. Dann Rolle `off` auf a, Karte neu öffnen.
- Erwartet: Farm-Seite offen, b in der Stadt: das Symbol im Stadt-Tab ist grün getönt (wie der Punkt der HUD-Anzeige), alle anderen Tabs wie im Spiel; auf der Stadt-Seite selbst Symbol im Laden-Punkt und der Stadt-Tab (ausgewählt) grün. Mine: der Narrows-Tab grün, kein Symbol auf einer Seite. b wieder auf der Farm: Stadt-Tab wieder normal (nicht zwei grüne Tabs), Farm-Tab grün. Solo: kein Tab getönt. Die Tönung muss bei halber Deckkraft eines nicht gewählten Tabs noch erkennbar sein; sonst ist die Farbe in `mp_map_tab_tint` zu ändern (nur die Farbe, kein Text).
- Ergebnis 06.12.2026: OK. Stadt-Tab grün und voll deckend, Mine → Narrows-Tab, zurück → Farm-Tab, nie zwei; Solo keine Tönung.

### MM8 Fehler im Beobachter nimmt Symbol und Tab-Tönung mit
- Schritte: Karte auf a offen, Symbol von b sichtbar. Relay von b beenden, `lab.sh log a 50` lesen. Ein kaputter Partnerstand (`x` als Text oder null) lässt sich im Labor ohne eine Hilfsfunktion nicht erzeugen; dieser Pfad ist nur im Code geprüft.
- Erwartet: Ohne Fehlerzeile: Symbol und Tab-Tönung weg, sobald `cur` != 1 (MM5a), Kartenpunkt rückt zusammen. Steht doch einmal `map marker failed` im Log, sind Symbol und Tönung im selben Bild weg (kein eingefrorenes Symbol am alten Punkt) und es gibt nur eine Fehlerzeile je Kartenbesuch; die Karte selbst läuft weiter.
- Ergebnis 06.12.2026: OK über eine MMAPI-Störung (`global.mp_map_q` per `set` auf einen Text): eine Zeile „map marker failed“ je Kartenbesuch, Symbol und Tönung im selben Bild weg, Karte läuft weiter.

## NPC-Sync: Dorfbewohner gleich bei beiden (Zweig feat/npcsync, `docs/PLAN-NPCSYNC.md`) – noch nicht im Labor gelaufen

Was neu ist: Der Host simuliert die Dorfbewohner, die Joinerin übernimmt. **S** (`ns`/`nk` in `out.json`): Ort, Zeitplanname und „angekommen“ aller 34 Bewohner, nur bei Änderung, bestätigt (Zeilen bleiben, bis die Joinerin sie quittiert); eine Vollliste (mit Namen) beim Start, nach einer Szene, nach Trennung. **P** (`np`): im selben Raum Position, Blick und Animation der Instanzen alle 100 ms, die Joinerin gleitet nach (Sprung ab 40 px). **H** (Ereignis `npt`): wer einen Bewohner anspricht oder beschenkt, hält ihn bei der Gegenseite an und dreht ihn zum Sprecher, bis das Gespräch zu Ende ist (oder 120 s). Schalter `npc_sync3` in `config` (Stand 4.8: Standard an; 4.5 bis 4.7 schrieben `npc_sync2`, das nicht mehr gelesen wird); nach fünf Fehlern schaltet sich der NPC-Sync selbst aus.
Hilfen (MMAPI-Debug, `tools/mmapi.py a|b …`): `mp_lab_npc_all` (alle Bewohner: `[i, loc, di, Zeitplan, angekommen, x, y, Zustand, Flags]`, Flags 1 folgt, 2 gehalten, 4 Instanz da), `mp_lab_npcs <Name|Nr>` (einer in voller Länge), `mp_lab_npc_stats` (Token, offene Zeilen, Adoptionen, Rücksetzungen, Halte, `nh/na/nw/nb`). `mp_lab_session` zeigt `pf` mit `nh` (Host-Scan und Probe, µs je Tick), `na` (Anwenden je frischem Text, µs), `nw` (Folgen je Bild, µs), `nb` (Bytes der NPC-Felder je Schreiben), `nr` (Rücksetzungen), `nd` (Adoptionen); der Host loggt die Zahlen der Partnerin in der Zeile „partner perf“.
Vorbereitung: Labor, a = Host, b = Joinerin, beide auf dieser Fassung. Vergleich a/b: beide Ausgaben von `mp_lab_npc_all` nebeneinander (Zeile für Zeile, `diff`).

### NS1 Gleiche Orte zu jeder Zeit, auch in verschiedenen Räumen
- Schritte: a auf der Farm, b in einem Haus. Drei Spieltage lang je zwei Stunden `clock jump 2 0`; nach jedem Sprung 5 s warten, `mp_lab_npc_all` auf a und b vergleichen.
- Erwartet: `loc`, `di`, Zeitplanname und „angekommen“ gleich bei allen 34 (Bewohner auf Reise dürfen einen Wegpunkt abweichen). Vorher (beta3.2): Orte weichen ab. `mp_lab_npc_stats` auf b: `adoptions` steigt nur um wenige je Sprung, im Ruhezustand (keine Sprünge, 2 Min) bleibt es bei 0 bis 2 je Minute.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. Tag 1-3 je 2 h `clock jump`: gleich nach Sprung/Tageswechsel bis 9 stehende Abweichungen nach 5 s, bei der nächsten Messung abgebaut; Tag 6 mit Nachmessung: 0 Abweichungen an jedem Sprung; Ruhe 1 min `adoptions` 0/min; Prüfer a und b `bad` 0, keine Absturzzeile. Tag 4 ungültig (Testtreiber: Konsolen-`new_day` während des 2:00-Umfallens, a und b auf verschiedenen Tagen).

### NS2 Positionen im selben Raum
- Schritte: a und b in Aldaria. 60 s lang alle 5 s `mp_lab_npc_all` auf a und b; Screenshot-Paar (`lab.sh shot`) bei einem gehenden Bewohner.
- Erwartet: je Bewohner Abstand höchstens 12 px (100 ms Probe plus Gleiten), kein Flackern. `mp_lab_npc_stats` b: `following` gleich Zahl der Bewohner im Raum, `resets` im Ruhezustand unter 6 je Minute (jeder Rücksetzer ist ein Bewohner, dessen Gehirn gegen das Folgen anlief), `adoptions` unter 2 je Minute.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): TEILWEISE (Review-Nachlauf 09.12.: zu mild als OK eingetragen). Stehend erfüllt: Stadt Samstag Mittag, 26 Bewohner max 0 px über 60 s, `following` = Instanzen = 26, `resets` 0, `adoptions` 0 im Ruhezustand. Gehend nicht erfüllt: max 9 px, aber ein Ausreißer 26 px beim abendlichen Auszug und im Tageslauf eine Runde mit 154 px (erwartet höchstens 12 px).

### NS3 Langsamer Rechner
- Schritte: b mit gedrosselter Bildrate (`gamescope -r 30`, oder wie in `lab.sh` vorgesehen). NS2 wiederholen.
- Erwartet: gleiches Ergebnis, die Abdrift wächst nicht. `nw` auf b (µs je Bild) unter 100.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): ROT (Review-Nachlauf 09.12.: vorher als OK mit Behelf eingetragen). Die Zahl `nw` ist rot, und eine Bildratengrenze gibt es im Labor nicht (`game_set_speed` über den Agenten nicht aufrufbar, Konsole `fps` liest nur); b 75 s per SIGSTOP/SIGCONT (17/16 ms) auf etwa halbe Bildrate gestottert (keine echte Bildratengrenze): 26 Bewohner max 6 px, dann 0, `resets` 0, Spiel lebt. ROT bleibt die Zahl: `nw` auf b im Mittel 306-440 µs je Bild bei 26 gefolgten Bewohnern (ungedrosselt gemessen), erwartet unter 100; offen mit K3 (Messfenster, `perf-lagen.sh` S06).

### NS4 Gespräch hält den Bewohner bei der Gegenseite
- Schritte: a und b in Aldaria, a spricht einen gehenden Bewohner an (Taste e). Danach b spricht einen anderen an.
- Erwartet: bei b bleibt der Bewohner binnen 0,5 s stehen, schaut zu a (`mp_lab_npcs <Name>`: `anim`/`card`, `hold` wahr, Zustand `Dummy`), nach Gesprächsende (`npt` mit `on` 0) läuft er bei beiden weiter, gleiche Position (12 px) nach 3 s, `hold` falsch. Gegenprobe b spricht, a sieht dasselbe. Er lässt sich auf der anderen Seite währenddessen nicht ansprechen.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. a spricht Adeline: bei b `hold` wahr, Phase HALT, Zustand Dummy; nach Gesprächsende bei beiden gleiche Stelle, `hold` falsch, Animation/Blick wieder gleich. Gegenprobe b spricht Celine: bei a dasselbe, a kann Celine währenddessen nicht ansprechen (e öffnet das Gespräch mit Hayden daneben).

### NS5 Geschenk in verschiedenen Räumen
- Schritte: b gibt in der Wirtschaft einem Bewohner ein Geschenk, a ist auf der Farm.
- Erwartet: `mp_lab_npcs <Name>` auf a zeigt `hold` während des Gesprächs (Bewohner steht in a als reine Daten: `brain_in` bleibt mindestens 30), danach freigegeben, Zeitplan läuft weiter; bei b kein Sprung, wenn das Gespräch endet. Ein Gespräch über 120 s (Fenster offen lassen): `hold` fällt nach 120 s von allein.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. b bei Henrietta (Haus), a auf der Farm: Gespräch hält sie bei a (`hold` wahr), nach 120 s offenem Fenster fällt `hold` von allein; danach Zeitplan bei a weiter. `mp_lab_gift` allein (ohne Gesprächsfenster) hält nicht (kein `npt`, erwartet).

### NS6 Briefe und Aktionen
- Schritte: einen Bewohner mit Brief-Aktion im Zeitplan beobachten (Uhr bis kurz davor, `clock jump`).
- Erwartet: der Brief kommt bei beiden genau einmal (Weltfakten laufen über `mp_prog_*`). Gilt als offen, bis es einmal gesehen ist: `schedule_reload` kann eine Aktion wiederholen oder überspringen.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): NICHT GELAUFEN. Kein Bewohner-Zeitplan mit Brief-Aktion gefunden (`assets/t2/Schedules` ohne letter/mail); bleibt offen wie im Plan.

### NS7 Rennen
- Schritte: a und b sprechen im selben 100-ms-Fenster denselben Bewohner an (`lab.sh key a e` und `key b e` in einem Aufruf).
- Erwartet: kein Absturz, kein festhängender Bewohner (NS8 danach grün). Zwei Gespräche sind erlaubt (bekanntes Restrisiko, kein Schutz im Plan).
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. Celine: beide Gespräche gleichzeitig offen (erlaubtes Restrisiko); Reina, Adeline, Juniper: ein Gespräch, bei der Gegenseite gehalten. Danach NS8 grün, beide Spiele leben, Prüfer b 0, keine Absturzzeile.

### NS8 Keine Festhänger
- Schritte: nach jedem Test NS2 bis NS7 `mp_lab_npc_all` auf a und b.
- Erwartet: kein Bewohner mit Flag 2 ohne laufendes Gespräch, keiner im Zustand `Dummy` außerhalb einer Szene, `holds` in `mp_lab_npc_stats` 0; `lab.sh cmd b "clock jump 0 20"` bewegt alle weiter.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK nach NS4, NS5, NS7, NS11, NS12: kein Flag 2 ohne Gespräch, kein Dummy außerhalb einer Szene auf b, `holds` 0/0; `clock jump 0 20` auf b, danach Prüfer 0. Während NS12 stand auf a (Host) Landen im Dummy (Spiel des Host, vom Sync nicht geschrieben), nach dem Verbinden nicht mehr.

### NS9 Beitritt in einen belegten Raum
- Schritte: a 30 s allein in Aldaria, dann b betritt Aldaria (Tür).
- Erwartet: binnen 2 s stehen alle Bewohner bei b auf 12 px (erste Vollprobe `np` mit Flag 1 beim Raumwechsel). Umgekehrt: b ist schon da, a kommt dazu: ebenso.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. Abends wenige Bewohner: b tritt ein: nach 2 s max 0 px, nach 4 s max 8 px; a tritt ein: 5 bzw. 6 px.

### NS10 Bewohner wechselt den Raum
- Schritte: a und b in Aldaria, ein Bewohner geht durch eine sichtbare Tür (z. B. in die Wirtschaft) und später wieder heraus.
- Erwartet: beide sehen ihn zur Tür gehen und verschwinden (bei b binnen 0,5 s nach a), kein Stehenbleiben an der Tür; beim Herauskommen erscheint er einmal. `adoptions` auf b steigt dabei um höchstens 2.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): TEILWEISE. Kein eigener Lauf; abgedeckt durch NS16 (S1 Tür-Pendel town/inn, 50 Runden, PASS) und NS17 (S2, PASS): kein Absturz, Prüfer 0, nur Proben an Tür/Rand verworfen. `adoptions` je Raumwechsel nicht einzeln gezählt.

### NS11 Szene
- Schritte: eine MIST-Szene mit dem Szenen-Gleichschritt starten (z. B. Beitritt zu einem Fest oder eine Cutscene mit Bewohnern).
- Erwartet: während der Szene kein Anpassen (`adoptions` unverändert, `following` 0, `live` falsch in `mp_lab_npc_stats` beider Seiten), nach der Szene neue Vollliste (`tok` neu, `ktok` auf b gleich), Bewohner danach gleich (NS1-Vergleich).
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. `repair_the_bridge_pt_2`: während der Szene `live` falsch auf beiden, `following` 0, `adoptions` 50 → 50; danach `tok` neu, `ktok` gleich; NS1-Vergleich: 1 Abweichung (Dell „angekommen“ 0/1 an derselben Stelle, bekannte Ankunftsabweichung), 0 stehend.

### NS12 Trennung
- Schritte: Relay von b trennen (oder `lab.sh role b off`), 2 Minuten spielen, wieder verbinden.
- Erwartet: keine festen Bewohner (NS8), `mp_lab_npc_stats` b: `live` falsch während der Trennung, `following` 0, nach dem Verbinden neue Vollliste (`tok` ≠ vorher), gleiche Orte.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): OK. Relay b getötet (genaue PID), 2 min mit Raumwechsel: b `live` falsch, `following` 0, `holds` 0; nach dem Verbinden `tok` neu und `ktok` gleich, 0 Abweichungen, max 4 px, NS8 grün.

### NS13 Messung
- Schritte: 5 Minuten Aldaria mit mindestens fünf gehenden Bewohnern, danach 5 Minuten still (Spieler stehen, Bewohner im Haus). `pf` und `partner_pf` aus `mp_lab_session` ablesen, `wc -c` auf `out.json` beider Seiten, Vergleich mit ausgeschaltetem Sync (Config `npc_sync3` auf false, Spiel neu starten).
- Erwartet (Schätzung, hier nicht gemessen): `nb` im Gehen etwa 100 bis 250 Byte, im Ruhezustand (gemeinsamer Raum) die Vollprobe alle 4 s, etwa 500 bis 600 Byte bei 20 Bewohnern; `nh` etwa 50 bis 110 µs je Tick (Host), `na` etwa 20 µs je frischem Text, `nw` etwa 40 µs je Bild (Joinerin); `ta` auf b steigt um höchstens 0,2 ms im Mittel; `wr` im Gehen bis etwa 10/s mehr als ohne.
  Zahlen ins MODLOG übernehmen; Messung auf dem Labor-PC, nicht auf dem Rechner der Partnerin. Wenn `ta` dort spürbar steigt: Schalter `npc_sync3` aus.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): GEMESSEN (Labor-PC, je 10 s gemittelt). Stadt 17 Uhr (5 → 0 gefolgt, 2 min): b `ta` 822 µs, `wr` 2,5/s, `by` 1150 B, `nw` 134 µs (max 545), `na` 29 µs; a `nh` 40 µs (max 85), `nb` 49 B (max 244). Still im Haus (1,5 min): `ta` 560, `nw` 0, `na` 3, `nh` 26, `nb` 4. Stadt 23 Uhr (2 gefolgt): `nw` 44, `nh` 32. Sync zur Laufzeit aus (`mp_lab_npc_off` statt Config und Neustart): `nh`/`nb`/`nw`/`na` 0, `ta` 1200 (Streuung größer als der Sync-Anteil). `out.json` a 1086 B, b 1488 B. 26 Bewohner Mittag: siehe NS3 (`nw` 306-440).

### NS14 Ankunft ohne Zurückspringen und ohne Blitz
- Schritte: a und b in Aldaria, `clock jump` bis mehrere Bewohner gleichzeitig ankommen und aufbrechen (Festraum, 20 und mehr). Danach Umkehrprobe: b allein in einem Raum, ihr Bewohner kommt vor dem des Hosts an (Host in anderem Raum, Bewohner mit weitem Weg).
- Erwartet: `adoptions` auf b steigt bei Ankunft/Aufbruch verfolgter Bewohner nicht (nur `schedule_reload`, kein Instanzwechsel, kein Blinken); ein bei b schon angekommener Bewohner wird nicht auf „unterwegs“ zurückgesetzt (kein 3-s-Zyklus, `mp_lab_npcs <Name>`: `arrived` bleibt wahr); kommt der des Hosts zuerst an und b allein im Raum ist, steht der Bewohner bei b auf dem Ziel und nicht mitten auf dem Weg. Gilt NS6 (doppelte Ankunftsaktionen) weiter als offen.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): TEILWEISE. Kein eigener Lauf mit Festraum; in NS1 (Sprünge) und dem Tageslauf (siehe Lauf) keine Rücksetzung angekommener Bewohner gesehen, `adoptions` nur nach Sprüngen und Tageswechseln. Festraum offen (Fest Sommer 28 im Labor nicht erreicht).

### NS15 Tür, Haltenachlass, Folgenende
- Schritte: (1) NS10 mit Blick auf Zustand: `mp_lab_npc_all` auf b nach dem Eintreten eines Bewohners; der Host verlässt danach den Raum. (2) a spricht einen Bewohner mit Tätigkeitsanimation an (essen, trinken), Gespräch beenden. (3) a löst eine Meldung mit Caldarus aus, ohne mit ihm zu sprechen (z. B. „kann hier nicht pflanzen“), b im Raum mit Caldarus. (4) Host verlässt den Raum, solange b einen Bewohner folgt (Unfollow), mehrmals, an Ecken.
- Erwartet: (1) kein Bewohner bleibt im Zustand `Dummy` (Flag 1 gesetzt, Zustand 5 oder wie `NpcState.Dummy`), er ist ansprechbar, nach dem Folgenende läuft er weiter. (2) Nach dem Gespräch hat der Bewohner bei b seine Animation und Blickrichtung wieder (`mp_lab_npcs`: `anim`). (3) Caldarus wird bei b nicht gehalten (`hold` falsch, `anim` bleibt `eyes_closed`). (4) Kein Absturz („crash“ im Log) nach dem Unfollow, Bewohner läuft von der letzten Host-Position weiter.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand efc4ff9/4c5ed86, Lauf `tests/lab/runs/2026-12-08-s33a.md`): TEILWEISE. (2) OK: Hemlock beim Trinken angesprochen, bei b gehalten (`sit`), danach `drink`, Blick 1 wieder wie bei a. (1) und (4) über NS16/NS17 (S1/S2 PASS, kein Absturz nach Unfollow). (3) Caldarus-Meldung NICHT GELAUFEN (Auslöser im Labor nicht gebaut).

### CK1 Uhr der Beitretenden geht nie zurück
- Schritte: Labor mit zwei Spielen, beide `lab.sh cmd <i> "goto town"`, `mmapi.py a|b mp_lab_clk on`; Fälle je bei `mp_lab_interval 3` und `6`: (1) Host öffnet 30 s das Inventar (Escape), Beitretende geht; (2) Beitretende öffnet 30 s, Host geht; (3) 10 mal schnell öffnen/schließen auf der einen Seite, die andere geht; (4) Host öffnet 100 s; (5) Beitretende stellt `mp_lab_interval` 3 -> 6 -> 3 um, während der Host geht. Danach `mmapi.py b mp_lab_clk take`.
- Erwartet: `back_n` 0 und `back_sum` 0 bei der Beitretenden in jedem Fall, `fwd_max` höchstens etwa 60 Spielsekunden, keine Zeile `t2` oder `schedule` im Spiellog, Bild max unter 100 ms, Abstand ihrer Uhr zu der des Host (`mp_lab_mine`, `clk`) zwischen etwa -30 und +40 Spielsekunden, nach dem Menü des Host läuft ihre Uhr weiter (`still` steigt dann nicht mehr).
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Abstand 3 und 6: `back_n` 0, `back_sum` 0, Abstand b minus a zwischen -27 und +10 Spielsekunden, `fwd_max` höchstens 58. Fälle 2 und 5 zuerst ungültig (Menü von a offen), wiederholt mit offenem Menü: OK. R12 (zwei `clock jump` auf 14:00 und 16:00, b in der Stadt und im Haus): kein Absturz, Uhren innerhalb 13 s, `back_n` 0.

### CK2 Tageswechsel und Schlaf mit Uhrhaltung
- Schritte: `nextday.sh` (Host springt auf 1:55, beide schlafen, beide Neuer Tag), danach 10 s in einem Raum stehen.
- Erwartet: Kalender bei beiden um einen Tag weiter, Uhren innerhalb weniger Spielsekunden gleich und laufend (`mp_lab_mine` zweimal im Abstand von 4 s), `CLOCK.time_stopped` bei der Beitretenden frei, kein Aufhängen im „Neuer Tag“-Menü; ein einmaliger Rückwärtsschritt vom Tageswechsel (`mp_joiner_day_tick`) ist gewollt.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Kalender und Uhren gleich, Tag zurück wie vorgesehen (`back_n` 3), keine Fehlerzeile.

## Questbelohnung für beide (Zweig feat/quest-loot) – im Labor gelaufen am 06.12.2026 (Stand 78344c7)

Vorher: `tools/deploy.sh`, `tools/lab-up.sh`, `mmapi agent on` auf a und b, beide wach auf der Farm. Eine Quest mit Gegenstandsbelohnung wählen (ihre Namen mit `mp_lab_story`), auf beiden aktiv. Abgabe mit `tools/mmapi.py a mp_lab_qturn <quest>`; Zählen mit `mp_lab_count`; Zähler `ql_sent`, `ql_got`, `ql_dup` in `mp_lab_session` (probe).

### QL1 Einer gibt ab
- Schritte: a `mp_lab_qturn`, 3 s warten, Popup auf a schließen.
- Erwartet: a bekommt die Belohnung einmal, b dieselben Gegenstände und Mengen einmal (Hinweis „finished a quest“), Gold nur einmal im gemeinsamen Beutel, Quest bei b ebenfalls abgeschlossen. `ql_sent` 1 auf a, `ql_got` 1 auf b.

### QL2 Beutel voll
- Schritte: `mp_lab_fill <item>` auf b, dann QL1.
- Erwartet: bei b fällt, was nicht passt, als Gegenstand vor ihre Füße (auch für a mit gefülltem Beutel), nichts geht verloren, kein Fehler im Log. Der Stapel gehört nur diesem Spieler (`mp_private`, ohne Sync-Id in `mp_lab_gids`): ein Partner daneben nimmt ihn nicht. Gilt auch für den Abgebenden mit vollem Beutel (Popup-Aufruf wird umhüllt).

### QL3 Beide gleichzeitig
- Schritte: dieselbe Quest, `mp_lab_qturn` auf a und b im Abstand unter 1 s.
- Erwartet: jeder bekommt die Belohnung genau einmal (`ql_dup` 1 auf mindestens einer Seite).

### QL4 Mehrstufig und Trennung
- Schritte: (1) Quest mit Zwischenbelohnung: Stufe abgeben. (2) b trennen (`lab.sh role b off`), a gibt ab, b wieder verbinden.
- Erwartet: (1) b bekommt die Zwischenbelohnung bei Stufenwechsel, die Abschlussbelohnung beim Abschluss, je einmal. (2) Trennung genau bei der Abgabe: ein Ereignis, das b verpasst, wird nach der Rückkehr nicht nachgeliefert (Grenze, wie bei anderen Einmal-Ereignissen); trennt b erst nach dem Senden (Sekunden danach), hat b die Belohnung einmal.

### QL5 Ausnahmen
- Schritte: Festival-Quest am Tagesende; Quest mit Goldbelohnung; alte Mod-Version bei b (falls vorhanden).
- Erwartet: Festival: kein `ql_sent`, jede Seite wie bisher. Gold: im gemeinsamen Beutel einmal, nicht doppelt. Alte Version: kein Absturz, b bekommt nichts extra.

Ergebnis 06.12.2026 (Labor 9, zwei echte Spiele; Belege im Sitzungs-Scratch):
- QL1/QL2 (a und b geben ab, Gold 100 einmal im Beutel 700 auf 800 auf beiden Seiten, Gegenstände einmal, Hinweis bei der Partnerseite): bestanden.
- QL2 (Beutel voll, Empfänger und Abgebender): Stapel liegt privat zu Füßen (ohne Sync-Id), Partner nimmt ihn nicht, nach Platzschaffen einmal aufgenommen, nichts verloren: bestanden.
- QL3 (gleichzeitig, `friday_at_the_sleeping_dragon_inn`): je ein `mixed_fruit_juice` pro Seite, `ql_dup` 1 auf beiden: bestanden.
- QL4 (1) mehrstufig (`the_dragonsworn_tablet`, Zwischenbelohnung 4 Ausrüstungen und Kosmetik je einmal bei b, Abschluss ohne Belohnung ohne Ereignis): bestanden. (2) Trennung bei der Abgabe: b bekommt nichts nachgeliefert (Grenze, nicht behoben); Trennen und Wiederverbinden gleich nach der Abgabe: einmal bei b: bestanden.
- QL6 Weltkopie (Überlauf-Stapel privat, b voll, a gibt `request_for_copper_beetle` ab): `mp_lab_resync` auf b, Stapel nach der Kopie noch da (andere Instanz-ID in `mp_lab_gids`), einmal aufgenommen, a unverändert: bestanden (Stand nach den Review-Fixes). Gleiches mit vollem Abgebenden (`request_for_hay`): bestanden. Gespeicherter Stapel eines anderen Raums: nicht im Labor gelaufen (Logik gleich, Raum verlassen fehlt).
- QL5 Festival und alte Mod-Version: nicht im Labor gelaufen (offen).

## Doppelte Quest-Szene bei der Beitretenden (Zweig hotfix/scene-double) – im Labor gelaufen (07.12.2026)

### SD1 Szene läuft nicht zweimal, wenn die Joinerin zuerst fertig ist
- Schritte: a und b verbunden. Auf a `quest start repair_the_beach_bridge`, beide `goto beach`. b läuft die Brückenszene durch (Klicks bis zum Ende), a startet erst danach (oder gar nicht, Host noch in der Szene).
- Erwartet: bei b genau ein `Running mist scene` für `repair_the_beach_bridge_pt_1`, im Log `[scene] skip repair_the_beach_bridge_pt_1 already played here`; b bleibt beweglich (Position ändert sich). Nach dem Ende der Szene bei a steht die Quest bei beiden auf Stufe 1, der Halt ist gelöst.
- Zusatz: beide gleichzeitig (`[scene] start ... both`, das Partnersignal wird mit `skip ... partner start, running here` verworfen); Weltkopie (`mp_lab_resync`) und Relay-Abbruch direkt nach dem Ende: keine zweite Szene.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Je Seite genau ein Szenenlauf, Zeile `[scene] skip`, Stufe 1, b bewegt sich. Die Varianten „Joinerin zuerst“ und „Host zuerst“ nicht getrennt gelaufen.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK mit „Joinerin zuerst“: b hält am Strand (`qh`), a kommt, `start … both`, je Seite ein Lauf von `repair_the_beach_bridge_pt_1`, Quest Etappe 1, beide beweglich; dazu `the_unusual_tree_pt_1` mit `mp_lab_resync` danach: keine zweite Runde.

## Beerenbüsche (Zweig hotfix/berry-double, Version 5.2.0-beta4.3.x, Labor 9 am 07.12.2026)
Vorbereitung: beide im Ort 27 (`mp_lab_goto 27`), a bei `mp_lab_stand 102 26`, b bei `mp_lab_stand 104 26`. Heidelbeerbusch bei Zelle (102,26), Wildbeerbusch (26,38). `mp_lab_bush <ort> list|info|ripe|pick <cx> <cy>` (MpLab.gml); gleichzeitig auslösen mit zwei `control.json`, die kurz hintereinander geschrieben werden (siehe MODLOG 07.12.2026).

### BB1 Ernte erreicht die Gegenseite, zweite Ernte abgelehnt
- Schritte: `ripe` auf a, 3 s warten; `pick` auf a; auf b `info` im 0,3-s-Takt, danach `pick` auf b. Dasselbe mit vertauschten Rollen und mit dem Wildbeerbusch.
- Erwartet: b zeigt `dc` 0 binnen 0,4 s (gemessen 0,12 bis 0,38 s), `pick` auf b meldet „not ripe“, Zahl der Beeren steigt nur bei a um 3. Vorher (ohne Fix): b blieb bei `dc` 28 und erntete nochmals.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK (Heidelbeere und Wildbeere, beide Rollen).

### BB2 Gleichzeitig ernten: einer gewinnt
- Schritte: `ripe` auf a, 3 s warten, `pick` auf a und b in derselben Sekunde (beide `control.json` zugleich), 6 s warten, Beeren zählen; 10 Runden.
- Erwartet: Host-Zähler steigt je Runde um 3, Joinerin um 0 (Host gewinnt, ihre Beeren werden zurückgegeben). Gemessen: 10 Runden, davon 4 mit zweimal „true“, nie doppelt. Im Host-Log „both harvested the crop at r102:26“ und „voided ... drops“.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. 10 Runden, nie doppelt.

### BB3 Raum später betreten
- Schritte: b in einen anderen Ort (32); a erntet den Busch in 27; b geht zurück nach 27, `info`, `pick`. Dann umgekehrt (a geht nach 32, b erntet, a kommt zurück).
- Erwartet: der Busch steht bei der Eintretenden auf `dc` 0 (Sprite „unreif“), `pick` meldet „not ripe“, kein Gewinn.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. `dc` 0 bei der Eintretenden, „not ripe“.

### BB4 Zwei Büsche kurz nacheinander und Wachstum
- Schritte: a erntet Heidelbeer- und Wildbeerbusch hintereinander, nach 1,5 s `info` auf b für beide. Später `ripe` auf a (Wachstum über `level_up_bush`), `info` auf b im 0,3-s-Takt.
- Erwartet: beide `dc` 0 bei b, `pick` „not ripe“; nach `ripe` wird `dc` 3 bei b binnen 0,3 s (gemessen 0,22 s).
- Offen: `ripe` auf dem Glühbeerbusch bricht im Spiel (Bushes.gml:167) bei der Laborhilfe ab, der Zustand wird trotzdem übertragen.
- Ergebnis 07.12.2026 (Labor Beta 4.5, Spur b45-hotfix, Stand c20f085, zwei echte Spiele): OK. Erster Versuch traf das Tagesende (wiederholt, OK).

## Offene Befunde auf Beta 4.5 (Zweig lab/b45-offen, Labor 4, 07.12.2026)

Basis c20f085 (5.2.0-beta4.5), Fixes bb5c245 (F1), 3fcf53c (F2), cd22f43 (F3), 6824f96 (F4). Bericht: `tests/lab/runs/2026-12-07-b45-offen.md`.

### F1 Joinerin stürzt nach `npc set_spouse` (Pathfinding.gml:125/135)
- Schritte: Host `npc set_spouse adeline`, Szene durchklicken, Host zur Farm, Joinerin geht auf 6:10 weiter; dazu Variante Laden (b neu starten).
- Erwartet: b lebt, höchstens eine Zeile „[MT] no map route“, Probe `map_path_none` 1.
- Ergebnis: ohne Fix stürzt b (`No path could be constructed`, Karte hat keine Kante Haus -> Stadt). Mit Fix `map_path_none` 1, b lebt, Laden-Variante 60 s ohne Absturz. Kein Absturz auch mit zusätzlich aufgespieltem 44de502 (Reina `npc set_spouse reina`, b landet auf roommate_schedule, keine „no map route“-Zeile). Nicht einzeln geprüft: `player give_child ellie`, `npc_sync` aus (der Haken ist allgemein).
- Offen: bei b steht Adeline bis zum Tageswechsel in der Stadt, bei a im Haus.

### F2 Wurf bei Weltabbild geht nicht verloren
- Schritte: `mp_lab_drop` 3 `basic_wood` bei a, Weltabbild über Esc-Menü, danach zwei weitere Abbilder und weitere Würfe.
- Erwartet: a und b zählen gleich. Gemessen: ohne Fix a=3 b=0; mit Fix a=3 b=3, Abbilder 2 und 3 a=3 b=3, +2 Würfe 5/5, Wurf des Hosts 6/6.

### F3 Geschenk-Rennen
- Schritte: Relay von b einfrieren (`kill -STOP`, unter 8 s), beide schenken demselben Dorfbewohner, auftauen, Herzen lesen.
- Erwartet: Herzen beider addiert, bei beiden gleich. Ohne Fix: der größere Wert gewinnt (ein Geschenk verloren). Mit Fix addieren sich beide; nacheinander geschenkt (ein Geschenk am Tag) unverändert.

### F4 Kauf über die gemeinsame Börse
- Schritte: beide kaufen gleichzeitig mehr, als die Börse trägt (Relay von b eingefroren).
- Erwartet: Börse nicht unter 0 gedrückt, kein Gold aus dem Nichts. Ohne Fix klemmt `set_gold` (Ari.gml:362) bei 0 und die Differenz fehlt bei der Gegenseite. Mit Fix hält der Host den Fehlbetrag als Schuld, neues Gold zahlt sie zuerst ab, die gesendete Börse ist Guthaben minus Schuld; bei a und b gleiches Gold.
- Ergebnis 07.12.2026 (b48s-diag, Zweig 4.8): OK. Börse 100, a gibt 80 aus, b 70 (Relay von b eingefroren, `player set_gold 20` auf a, `30` auf b); danach beide 0, Schuld 50; `set_gold 50` auf a: beide 0 (Schuld gezahlt), `set_gold 80`: beide 80.

### F5 Minenboden 10: Text nur für den ersten Spieler (DungeonRunner.gml:115)
- Nicht gebaut: Entwurfsfrage (jede Spielerin hat ihre eigene Mine). Offen.

### F6 Doppeltes Aufheben / Ernte beim schlafenden Host
- Doppeltes Aufheben: mit dem Laborhelfer nicht auszulösen (nicht reproduziert). Ernte bei schlafendem Host: kein reifes Beet vorhanden, im Labor nicht prüfbar.

### F7 Sprungkennungen nach Weltabbild (selten)
- Nicht versucht (selten, braucht viele Abbilder), offen.

### G1 Lose Stapel vermehren sich nicht bei Neuabgleich
- Schritte: beide im Spielerhaus (loc 66); `mp_lab_drop basic_wood 6 400` bei a (Stapel bei x ab 500, außerhalb der begehbaren Fläche), danach mindestens fünfmal `mp_lab_resync` bei b (je 14 s warten), Einheiten bei a und b zählen (`mp_lab_lost 66 basic_wood`: gespeichert plus liegend). Zweiter Durchlauf: b hält die Kopie mit Esc ausstehend, lässt `mp_lab_drop basic_wood 3 400` fallen, Esc zu. Dritter: `mp_lab_drop basic_wood 6 400` bei a und gleichzeitig `mp_lab_resync` bei b (Wurf im Flug), auf der Farm, dreimal.
- Erwartet: Einheiten gleich bei a und b und stabil; was die Joinerin beim Verschieben aufhebt (Rucksack b), fehlt gleichmäßig am Boden. Eigene 3 Stapel bleiben genau einmal. Farm, Flug: 6/12/18 bei beiden.
- Ergebnis 08.12.2026 (Labor 9, nach den Review-Befunden, Spielzeit mit `mp_lab_clock_stop 1` eingefroren): Haus 6 -> a 4/b 4 nach der ersten Kopie (zwei in b's Rucksack), danach sechs Neuabgleiche 4/4; Wurf bei ausstehender Kopie 7 -> 10/10, zwei weitere Neuabgleiche 10/10; Farm im Flug 6/12/18 bei beiden. Vor 4.7 (928f724): 6 -> a 12/b 6 -> 18/12 -> 24/18.
- Absturz-Regel (08.12.2026, Bericht `tests/lab/runs/2026-12-08-crash-take-item-void.json`): nie `mp_lab_take_item` aufrufen, solange Stapel außerhalb der begehbaren Fläche liegen (Haus, x ab 500): der Helfer stellt die Figur dorthin, das Spiel meldet „We are in the void“ im Dauerfeuer und stirbt mit „50 > 49 in clamp“. Vor dem Aufräumen im Haus die Stapel nicht per Helfer einsammeln, sondern Neustart oder nur Rucksack leeren.

### G2 Lose Stapel: Host nicht im Raum, mehrere Kopien
- Schritte: beide im Spielerhaus; a lässt `mp_lab_drop basic_wood 6 120` fallen, geht auf die Farm (32). b fordert dreimal `mp_lab_resync` an (je 10 s), geht auf die Farm und wieder ins Haus. `mp_lab_lost 66 basic_wood` bei a (Einträge mit Kennung) und bei b.
- Erwartet: gespeichert bei a bleibt 6 (kein Zwilling), b 6 liegend, `live` bei a nach b's Wiedereintritt 0.
- Befund vorher (Review 1, Befund 2): a 6 -> 12 -> 18 -> 24 gespeichert über drei Kopien, weil die Liste des Hosts nie eine Kennung bekam und b's neues `isp` im nicht aktuellen Raum nur über x/y verglichen wurde.
- Ergebnis 08.12.2026 (Labor 9): Kopie 1, 2, 3 und nach dem Wiedereintritt gespeichert 6, live 0 (bei a und b 6); Kennung `#0` je Stapel unverändert.

### G3 Lose Stapel: Host hebt auf, während b woanders ist, danach Kopie
- Schritte: beide im Spielerhaus bzw. auf der Farm; a lässt Holz fallen, b erhält eine Kopie und geht in eine andere Ortschaft (27), a hebt den Stapel auf (Rucksack a), b kommt zurück. Einheiten bei a und b, `mp_lab_lost` bei b.
- Erwartet: der Stapel verschwindet bei b genau einmal (`ipk` trifft den gespeicherten Eintrag über die Listenkennung), Rucksack a hat ihn, am Boden 0/0.
- Befund vorher (Review 1, Befund 1): b behielt 6 gespeichert, nach der Rückkehr lagen sie doppelt.
- Ergebnis 08.12.2026 (Labor 9): nach dem Aufheben a 0, b 0 (`stored` 0, `live` 0, `e` leer); nach der Rückkehr 0/0, Rucksack a 6.

### G4 Lose Stapel: Wurf im Flug gegen Kopie
- Schritte: (a) `mp_lab_drop basic_wood 6 120` bei a gleichzeitig mit `mp_lab_resync` bei b, Abstand 0 s und 0,4 s, Farm und Haus, b im Raum; dazu 66 mit Abstand 400. (b) `mp_lab_fly basic_wood x y` bei a zweimal auf denselben Fleck (zweiter Wurf gleichzeitig mit `mp_lab_resync`, 0, 0,3, 0,6 s), Fleck frei von Hindernissen (der Helfer wirft zufällig in Bäume und Möbel: ein Hindernis lenkt den Stapel zurück zur Werferin, dann hebt sie ihn auf; Wurf mit `wait_time` -300). Stapel pro Sekunde zählen.
- Erwartet: nie mehr als geworfen, a gleich b, auch nicht vorübergehend. Endwert entweder alle Stapel auf beiden oder gleichzeitig weg, wenn ein Spieler sie aufhebt (Rucksack a zählt sie).
- Befund vorher (b): a/b 2/3 am Ende (geratene Kennung `#0` gegen Host `#1`).
- Ergebnis 08.12.2026 (Labor 9): (a) 32/0: 6/6, 32/0,4: 6/6, 66/0: 6/6 dann 2/2 (vier aufgehoben), 66/0,4: 6/6, 66/0,4 mit 400: 6/6; Höchstwert nie über 6, nie b größer a. (b) 11 Läufe, am Ende 2/2 (7 Läufe) oder beide 0/0 mit 2 im Rucksack a (4 Läufe, Hindernis oder Magnet); Höchstwert nie über 2/2, nie Zwilling.

### G5 Lose Stapel: b wirft, während ihre Kopie aussteht (B3/F2)
- Schritte: b drückt Esc (Menü hält die Kopie), `mp_lab_resync` bei b, `mp_lab_drop basic_wood 3 400` bei b, Esc zu, 25 s zählen; Farm und Haus.
- Erwartet: der Wurf existiert genau einmal bei a und b (3/3), Rucksäcke 0.
- Ergebnis 08.12.2026 (Labor 9): Farm 3/3, Haus 3/3, Farm 3/3, Haus 3/3 (mit Abstand 400); mit Abstand 120 vier Läufe a gleich b (3/3, 0/0, 0/0, 2/2: aufgehoben, beide Seiten gleich); nie 6/3 oder 3/0.

### F16 Rest
- Grabungsfeld-Fehler, Gamepad TC9/SG5, Klickweg „Join a farm“, Stift am gesperrten Farmnamen: im Labor ohne Pad und ohne Windows nicht prüfbar.
- „Back with“ statt „joined“ nach Kaltstart: aus dem Code nicht ableitbar (MpPresence.gml 125-175: erster Zustand setzt keine Meldung, ein veralteter Statusstand wird abgefangen); Toasttext ist im Labor nicht lesbar, offen.
### Stresstest Neubau 2 (Zweig `feat/npcsync2`, `docs/PLAN-NPCSYNC2-ROOTCAUSE.md` Abschnitt 5 und 6.3) – noch nicht im Labor gelaufen

Skript: `tests/lab/npc-stress.sh [Lauf …]` fährt die Läufe der Reihe nach und schreibt je Lauf PASS, FAIL oder SKIP (fehlender
Parameter oder Zustand nicht erreicht) nach `summary.txt` im Belegordner (`OUT`, Vorgabe im Laborordner). Parameter per Umgebung:
`NPC`, `SCHED_A`/`SCHED_B` (zwei Zeitpläne des Bewohners, erstes Ziel in `ROOM_A` bzw. `ROOM_B`, Namen per Tab-Ergänzung von
`t2 schedule`), `ROOM_A`/`ROOM_B` (zwei Räume mit Tür dazwischen, Vorgabe `town`/`inn`, Namen per Tab-Ergänzung von `goto` prüfen),
`GIFT` (S10), `SCENE` (S11), `ACTIVITY` (A7), `REPS` (alle Wiederholungen, z. B. `REPS=2` als Probelauf), `REST` (Ruhe vor der
Endprüfung, 15 s). Vorbereitung: `tools/lab-up.sh`, Bewohner-Sync beim Host an (ab 5.2.0-beta4.8 Standard, Schalter „Sync villagers“; die Joinerin folgt dem Host).
Hilfen: `mp_lab_npc_check on|off|reset` (Prüfer jedes Bild am Ende von `mp_npc_frame`; liest `bad` mit Grund `why`, `guard` mit
`guard_why` = Eingriffe, die der Sync wegen einer Absturzbedingung ausgelassen hat, `done`/`refused` je Eingriff [place, follow,
setpos, hold, release], `shut` = zurückgehalten in Pause/Gespräch/Überblendung/Szene, `phases` = Bewohner je Phase [WEG, RAUS, REIN,
RAUM, HALT, SPIEL], `latent` = Tür-/Randdaten ohne Weg außer Sicht, zählt nicht als Fehler), `mp_lab_npc_hop <A> <B> <Bilder> <n>`
(Raumwechsel-Schleife) bzw. `mp_lab_npc_hop <A> <B> 1 1 <npc>` (geht in dem Bild nach A oder B, in dem die Daten des Bewohners dort
ankommen), `mp_lab_npc_all` hat jetzt Flag 8 (Ende des Folgens offen) und als zehnte Spalte die Phase.
Erfolg je Lauf: beide Spiele leben; kein `crash`, `assert`, `Location database mismatch`, `lost our path` oder Wegfindungs-`ERROR` im
Log, bei b auch kein `was trapped and will teleport`; `bad` 0 auf b (auf a nur berichtet: der Host-Sync schreibt nichts ins Spiel, eine
Falle dort ist die des Spiels, Labor 06.12.2026 S2); `fails` auf b unverändert, `off` falsch; NS8 (keine Phase HALT übrig) und NS1 (stehende Bewohner gleich nach `REST`).
Abbruchregel: stirbt ein Spiel oder steht ein Absturz im Log, sichert das Skript Logs, `mp_lab_npc_all`, `mp_lab_npc_check` und
`mp_lab_npcs <NPC>` und hört auf. Erst nach der Behebung von vorn.

Prüfpunkte zuerst (Annahmen über den Rust-Teil, im Code als `MP_NPC_ASSUME`): A1 `calculate_map_path` ab einem Eingangsknoten kehrt
zurück (keine Panik), sein erstes Teilstück kann im Nachbarraum liegen; A2 `t2_schedule_reload` führt keine Aktionen aus,
`schedule_prior_destination` danach wie nach `schedule_start`; A3 Zeitplanzeiten sind Uhrzeiten wie in `npcs_time_jump`; A4
`trellis_point_find_by_position` findet den Punkt, auf dem ein Bewohner steht. Bestätigt werden sie mit S1 und W2 (`guard_why` mit
„would jump“ beweist A1, kein `assert` im Log A4), S6 (A2, A3: keine doppelten Briefe, NS6) – vor den übrigen Läufen.

### NS16 S1 Tür-Pendel (L1, L2, L-N1, L-N3)
- Schritte: a und b in `ROOM_A`; auf a im Wechsel `t2 schedule <NPC> <SCHED_A>` und `<SCHED_B>`, je 20 s. 50 Durchgänge.
- Erwartet: Erfolgskriterium oben; `refused` bei follow/setpos nur, solange der Bewohner durch die Tür geht.

### NS17 S2 Host geht mit (L2, L-N1, L-N3)
- Schritte: wie NS16, a geht dem Bewohner nach (`goto <NPC>`, sobald dessen Daten auf a den Raum verlassen), dann zurück. 50.

### NS18 S3 Gegenläufig (L3, L-N12, L-N4)
- Schritte: a in `ROOM_A`, b in `ROOM_B`, beide `mp_lab_npc_hop` alle 3 s gegenläufig, 50 je Seite; der Bewohner pendelt dabei.

### NS19 S4 Eintritt beim Wechsel (L-N12, L-N3)
- Schritte: a auf der Farm, b in `ROOM_A`; b geht in dem Bild nach `ROOM_B`, in dem die Daten des Bewohners dort ankommen. 30.

### NS20 W4 Dicht hinter einem gefolgten Bewohner (L-N16)
- Schritte: wie NS19, aber a bleibt in `ROOM_A` (b folgt dem Bewohner dort, bevor sie ihm nachgeht). 30.
- Erwartet: keine Position aus dem alten Raum (`bad` 0, kein „Database mismatch“ über 40 px).

### NS21 S5 Trennen im Folgen (L-N1, L-N3, E7, W5)
- Schritte: a und b in `ROOM_A`; `lab.sh role a off`, 5 s, `role a host`; jede zweite Wiederholung genau dann, wenn auf a ein Bewohner
  im Dummy steht. 30.
- Erwartet: zusätzlich `ends_pending` in `mp_lab_npc_stats` auf b nach 2 s wieder 0, kein Bewohner bleibt im Dummy (NS8).

### NS22 S9 Gespräch beim Raumwechsel und Rennen (L-N4, NS7)
- Schritte: b spricht `NPC` an und lässt das Textfeld offen, a geht zur Farm und zurück (20); danach a und b sprechen ihn im selben
  Moment an (20).
- Erwartet: `talk partner gone` nie im Prüfer; SKIP, wenn kein Gespräch aufging (Position vor dem Bewohner von Hand prüfen).

### NS23 S10 Geschenk in zwei Räumen (L-N8, L-N5)
- Schritte: a auf der Farm, b schenkt `NPC` ein `GIFT` (das erste am Tag zählt). 10.

### NS24 W2 Umplanen im Nachbarraum der Joinerin
- Schritte: a auf der Farm, b in `ROOM_B`; a setzt `SCHED_A`/`SCHED_B` im 10-s-Wechsel, während der Bewohner in `ROOM_A` läuft. 20.
- Erwartet: `guard_why` darf „would jump“ zeigen (dann ist A1 bestätigt und der Wächter hat gegriffen), `bad` bleibt 0.

### NS25 A7 Aktivität (L-N7)
- Schritte: a und b in `ROOM_A`; `npc request_activity <NPC> <ACTIVITY>`, 15 s, `npc end_activity <NPC>`. 10.

### NS26 S11 Szene (L-N13, W5)
- Schritte: a und b in `ROOM_A`, `mp_lab_trigger <SCENE>` auf a, 60 s. 5.
- Erwartet: `shut` steigt während der Szene, `done` nicht; nach der Szene keine Positionen von vorher (NS1).

### NS27 S6 Zeitsprünge (L-N9, L4, L5, W2)
- Schritte: a und b in verschiedenen Räumen, a springt in 20-min-Schritten bis 24:00; neuer Tag; dasselbe im selben Raum; neuer Tag; b
  springt selbst (10).
- Erwartet: zusätzlich NS6 (Briefe genau einmal) von Hand prüfen.

### NS28 S7 Tageswechsel mitten im Gang (L-N10, L-N12, W6)
- Schritte: 23:50 auf a, `new_day 1` auf a; dreimal.
- Erwartet: binnen 30 s nach ihrem Tageswechsel `ktok` (b) gleich `tok` (a); vorher nimmt b keine Zeilen des neuen Tages an.

### NS29 S8 Beschleunigt (alles, L-N5)
- Schritte: `minutes_per_day 3` auf a und b, beide in `ROOM_A`, b wechselt alle 30 s den Raum, 20 Minuten; danach alter Wert zurück.
- Ergebnis 09.12.2026 (Labor 6, Spur s33a, Stand 4c5ed86, ganzer `npc-stress.sh`, `tests/lab/runs/2026-12-08-s33a.md`): ROT. Nach etwa 6 min stirbt b (Joinerin) im Spielcode: `failed to build fallback path for olric / 0` (`par_NPC.gml:503`, Wegfindung im Zustand Pathfinding, Ersatzweg nach Blockade durch einen anderen Bewohner). Olric stand bei b auf town (790.77, 1154.16), Zelle 98x144 liegt auf beiden Seiten mitten in einem belegten Block (kein lokaler Weg zum Ziel 712,984, auf a ebenso). Kurz vorher: b fiel um 2:00 um, Statusgespräch „fainted“ um 10:03, Folgenende (SETPOS) für Olric auf 712,987. Ursache nicht geklärt, Offline-Studie nötig; S8 bis dahin nicht wiederholen. Beleg `docs/v6/s33a/crash-s8-olric-fallback-path-b.txt`. Die übrigen 13 Läufe davor PASS. Nachlauf 09.12.2026 (9307329 und 234dbc1): Ursache Probe/Gleiten auf belegter Zelle (Türnische), danach Folgen-Ende ohne Schreiben; behoben, rot/grün über `mp_lab_npc_feed nps`. S8 danach dreimal PASS (zweimal voll 20 min, einmal REPS=3), Fallen-Teleports b 1 bis 5.

### NS30 Von Hand (ohne Skript)
- W3: b verabredet sich oder löst eine Gesprächsszene aus, a im Raum: der Bewohner steht in Phase SPIEL (`mp_lab_npc_all` Spalte 10 = 5),
  der Sync rührt ihn nicht an, kein Zeitlimit. L-N14, L-N15 bleiben ohne Lauf.

## Diag-Berichte (feat/diag-reports)

Im Labor gelaufen 07.12.2026 (Spur b48s-diag, Bericht `tests/lab/runs/2026-12-07-b48s-diag.md`): DG1 bis DG5 PASS, zwei Funde behoben (278fe14). Eigener Labor-Port, nie 7777; Spielprozesse nur über die genaue PID anhalten (SIGSTOP/SIGCONT) und wieder weiterlaufen lassen. Echtes Bildlag nur mit CPU-Last auf dem Kern des Spiels (`taskset` und Rechenlast), STOP/CONT erzeugt nur `hitch`. Nie `room_speed` setzen.

### DG1 Auswertung ohne Spiel
- Schritte: über `tools/mmapi.py` `mp_diag_eval` mit künstlichen Ringen aufrufen (je 10 Züge im Abstand von 500 ms): fa 30/ta 1000; fa 16; fa 30 mit Üblichwert 30; fm 300; ta 8000; nur 5 Züge fa 30.
- Erwartet: `["frame"]`; leer; leer (Üblichwert); `["hitch"]`; `["tick"]`; leer (zu wenige Züge).

### DG2 Ruckler
- Schritte: Joinerin (b) läuft 2 min, dann ihr Spielprozess 400 ms per SIGSTOP/SIGCONT anhalten.
- Erwartet: b `momi_mp/diag_out.json` Art `hitch`, Mod-Log `diag hitch: …`, `diag_reports/*-joiner-hitch.json` auf b und auf dem Host, Host-Relay-Log `[DIAG] partner report hitch:`. Inhalt prüfen: Zustand (`state`), `pf` mit Aufgaben-Zeiten, `mod_log` 50 Zeilen, `relay` Version.

### DG3 Dauerlag
- Schritte: Rechenlast auf den Kern von b legen (Spielprozess per `taskset` auf einen Kern, dort einen oder mehrere Rechenprozesse), 8 bis 10 s; danach noch einmal innerhalb von 2 min.
- Erwartet: ein Bericht `frame` (`sum` zeigt Bildzeit und teuerste Aufgaben), je Art kein zweiter innerhalb 2 min; nach dem Lauf wieder normal. Abwechselndes STOP/CONT zeigt nur `hitch`.
- Ergebnis 07.12.2026: OK (`frame`, `tick`, `hitch` je ein Bericht, zweiter je Art unterdrückt).

### DG4 Mod-Fehler
- Schritte: per `tools/mmapi.py` auf b `mp_prog_err("lab", "boom")` aufrufen, zweimal kurz hintereinander.
- Erwartet: ein Bericht `mod_error` mit `err` "lab: boom", `errs` zählt den Fehler (`lab` 1 beim ersten Aufruf), kein zweiter Bericht innerhalb 2 min.
- Ergebnis 07.12.2026: Fehler, behoben (278fe14): `errs` war leer, `mp_prog_err` zählte erst nach dem Bericht. Nachher `errs {lab:1}`. `mp_lab_diag_log warn|error` liefert Berichte `game_warn` und `game_error`.

### DG5 Keine Berichte bei Raum- und Tageswechsel, Schalter, Datenschutz
- Schritte: (a) beide Spieler wechseln den Raum und schlafen (Tageswechsel); (b) Config `diag_reports` auf false, Spiel neu starten, DG2 wiederholen; (c) alle Berichte beider Seiten mit grep nach dem Labor-Home-Pfad, der Labor-IP und dem Join-Code durchsuchen; (d) alter Host (r52b4) mit neuer Joinerin: DG2.
- Erwartet: (a) kein `hitch` im Raumwechsel (10 s Ruhe, Ladeblende) und kein Bericht beim Tageswechsel (Ruhe auch nach Kalenderwechsel); (b) weder `diag_out.json` noch Bericht; (c) keine Treffer; (d) eine Zeile „Malformed … dropped“ je Bericht im alten Host-Log, Sitzung bleibt verbunden, Bewegung läuft weiter. Zusatz: Relay von b neu starten, derselbe Bericht kommt nicht doppelt.
- Ergebnis 07.12.2026: (a) Fehler, behoben (278fe14): der Tageswechsel (Stillstand 1503 ms beim Aufwachen) löste `hitch` und `frame` aus, jetzt zählt ein Kalenderwechsel wie ein Raumwechsel; danach zwei Tageswechsel ohne Bericht. (b) OK (Schalter aus, Neustart, nichts gesendet). (c) OK (Pfad, Benutzername auch mit Leerzeichen, IP, Join-Code, Steam-Kennung; Dateien 5 bis 6,5 KB, Grenze 64 KB). (d) OK mit altem Host-Relay. Relay-Neustart OK.
- Offen war: ein Platz in `diag_out.json`; geschlossen in S03 (DG6).
- Messung: `ta` in `mp_lab_session` vorher/nachher auf einem ruhigen Hof, Anstieg höchstens 50 µs; Zahl ins MODLOG. Ergebnis 07.12.2026: `diag_feed` 54 µs im Mittel je 0,5-s-Zug (Spitze 91 µs), `ta` an 502 bis 523 gegen aus 513 (sauberes Paar): kein Anstieg.

### DG6 Zwei Mod-Berichte binnen 3 s
- Schritte: auf b `mp_lab_diag_log mod <text>` (Art `mod_error`), 0,3 s später das Spiel von b 0,45 s per SIGSTOP/SIGCONT anhalten (Art `hitch`); beide landen vor der nächsten Abfrage des Relays (3 s, Ruhezeit 1 s) in `diag_out.json`.
- Erwartet: `diag_out.json` ist eine Liste mit zwei Berichten (ein einzelner Bericht bleibt ein Objekt, damit ein älteres Relay ihn liest); b und der Host haben beide Berichte (Host 10 s versetzt wegen der Sendepause); die Datei ist danach weg.
- Prüfpunkt (Review S03): das letzte `pf.ms` jedes Berichts liegt nicht über `up_s * 1000 + 500` und die beiden Berichte tragen verschiedene Ringe (die Einträge der Liste sind fertiger Text, kein Objekt, das sich weiter ändert).
- Wiederholung 08.12.2026 nach dem Review: PASS, `mod_error` (`up_s` 105, letztes `pf.ms` 105422) und `hitch` (`up_s` 106, 106734) bei b und Host gleich; vorher trug der erste den Ring des zweiten.
- Ergebnis 08.12.2026 (s03, Labor 7): PASS, beide bei b 13:13:32, beim Host 13:13:32 und 13:13:42. Relay-Tests `TwoModReportsInOneFile…`, `AListThatWasNotDeletedInTime…` (rot vor der Änderung).

### DG7 Relay-Neustart, kein Doppelbericht
- Schritte: Relay von b beenden, `mp_lab_diag_log mod <text>` (Datei liegt unabgeholt), Relay starten, nach 8 s noch einmal neu starten.
- Erwartet: genau ein `mod_error`; nach beiden Starts je ein `relay_state` (gewollt), sonst nichts Neues.
- Ergebnis 08.12.2026: PASS (Berichte 27, 29 nach dem ersten, 30 nach dem zweiten Start).

### DG8 Zustand `npc_sync` im Bericht
- Erwartet: `state.npc_sync` im Bericht beider Rollen (Host: eigener Schalter `npc_sync3`, Joinerin: Wert des Hosts), Standard `true`.
- Ergebnis 08.12.2026: PASS, `true` bei Host und Joinerin. Der alte Schlüsselname `npc_sync2` kommt nicht mehr vor.

### DG9 Datenschutz mit allen Mustern
- Schritte: `mp_lab_diag_log error "ERROR … <SteamID> in <Heimpfad> <IP>"`, danach alle neuen Berichte beider Seiten nach Heimpfad, Benutzername, IP, Join-Code, `7656119` und Laborpfad durchsuchen; Relay-Test mit einer SteamID, die an einem Wort klebt (`id_7656…`).
- Erwartet: keine Treffer außer `~/…` (Heimpfad zu `~`); `<steamid>`, `x.x.x.x` im Text.
- Ergebnis 08.12.2026: PASS (22 neue Berichte). Relay-Test war rot (`\b` greift nicht an `_`), jetzt Regel `(?<!\d)7656119\d{10}(?!\d)`.

### DG10 Abnahme: Lag und ERROR-Zeile bei b liegen binnen 10 s beim Host
- Schritte: (a) `mp_lab_diag_log error …` auf b; (b) Spiel von b mit `taskset -a` auf einen Kern, dort 20 Rechenprozesse für 16 s (sechs reichen nur für `tick`).
- Erwartet: Bericht beim Host binnen 10 s; kein Heimpfad, keine IP, kein Join-Code, keine SteamID.
- Ergebnis 08.12.2026: PASS. (a) `game_error` bei b und Host im selben Sekundenschritt (13:14:29), (b) `frame` 7,8 s nach Beginn der Last beim Host (Bildzeit 24,7 ms gegen üblich 17,5 ms), danach `hitch` 10 s später (Sendepause). Belege `docs/v6/s03/`.

## Szenen nur gemeinsam, Quests gemeinsam (Zweig feat/b48-scenes, 5.2.0-beta4.8)

Alle Fälle: noch nicht im Labor gelaufen (Stand 07.12.2026). Plan: `docs/PLAN-SCENES-TOGETHER.md`. Voraussetzung: `tools/lab-up.sh` im eigenen Labor
(a = Host, b = Joinerin, verbunden), jeder Aufruf mit der Umgebung des eigenen Labors. Helfer: `mp_lab_intro` (neu: `qn` Zahl der Halten, `due` Liste
der fälligen Szenen, `sw` die Szene, die der Partner als „wartet“ sieht), `mp_lab_gate <szene>` (Antwort des Gates, nur lesend), `mp_lab_due <szene>`
(Anfrage wie ein Gespräch oder Siegel; `mp_lab_due <szene> direct` wie eine Schlüsseltür), `mp_lab_due_clear`, `mp_lab_trigger`, `mp_lab_scene`,
`mp_lab_qc <quest> [n]` (Zähler: `cur`, `needed`, `left`; mit n den eigenen Zähler erhöhen), `mp_lab_qturnin <quest>` (Etappe abgeben wie das Spiel).
Nach jedem Schritt `lab.sh log <a|b> 300 | grep -E "\[MT\]|\[scene\]|failed|error"`. Nie `farm_introduction` auslösen. Die Fälle G3, Q4 und Q5b
(Szene spielt allein ohne Verbindung) gelten ab 4.8 nicht mehr: erwartet wird ST2.

### ST1 Auslöser wartet, Partner kommt, Start auf beiden (Rückfall G1, G2, TP1, TP3)
- Schritte: G1 und G2 wie oben (`repair_the_bridge_pt_2`, a wartet, b anderer Ort), aber b kommt über das Angebot: 6 s warten, `lab.sh key b e` („Go there“).
- Erwartet: a Toast „Waiting for <Name von b> to arrive...“, `wait` gesetzt, a läuft frei (`mp_lab_where` ändert sich beim Laufen), Uhr von a läuft weiter.
  Nach der Ankunft von b Szene auf beiden, Log a „starts on both“, Log b „started with the partner“, danach `history: true` auf beiden, kein zweiter Start.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK in beiden Richtungen (Host zuerst, Joinerin zuerst). Hinweis „Waiting for <Name>…“, keine Szene allein, nach Ankunft Start auf beiden, je Seite genau ein `Running mist scene`.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK in beiden Richtungen. Joinerin zuerst (b wartet, a nimmt „Go there“, `r2-st1j-offer-a.png`) und Host zuerst (a wartet, b nimmt „Go there“, `r2-st1-a.png`, `r2-tp1-b.png`): a läuft frei, nach der Ankunft Start auf beiden, am Ende `seen` true und `fact` 1 auf beiden, je Seite ein „Running mist scene“. Ein Labor-Auslöser feuert nach dem Halten nicht von selbst neu: dafür ein zweites `mp_lab_trigger`.

### ST2 Ohne Verbindung wartet die Szene weiter (ersetzt G3, Q4)
- Schritte: (a) Relay von b über die PID aus der pid-Datei des eigenen Labors beenden, 8 s warten. Auf a `mp_lab_trigger beach_secret` (noch nicht gesehen).
  (b) Wie Q1 Schritt 1 bis 4 (a hält `museum_donation_wanted`), dann das Relay von b beenden, 10 s warten. (c) Relay von b wieder starten, b in den Raum von a.
- Erwartet: (a) keine Szene, Toast „<Name von b> is not connected. This scene waits until you're both here.“ (vor dem ersten Kontakt „Your partner is
  not connected. …“), `wait: "beach_secret"`, `mp_lab_gate beach_secret` → `gate: "wait"`, `partner: false`. (b) `qh` bleibt gesetzt, `qloc: -7777`, keine Szene,
  a läuft frei. (c) Szene startet auf beiden, Quest einmal weiter, Gold einmal.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK (a, b, c). Ohne Verbindung wartet die Szene mit Hinweis samt Namen (Fund F1: vorher „Your partner“, behoben in bbe73ce); nach dem Zurückkommen Start auf beiden.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK (a, c). Relay von b beendet: `mp_lab_gate` gibt `wait`, `partner` false, `wait` gesetzt, keine Szene (`r2-st2-notconnected-a.png`); nach etwa 15 s das Fenster „Play this scene alone?“ mit dem Text „isn't connected“ (`r2-st2-popup-notconnected-a.png`); Esc hält die Szene weiter. Relay neu gestartet, b im Raum: Start auf beiden, `seen` true auf beiden, je Seite ein Lauf. (b) Quest-Bereich ohne Verbindung nicht getrennt gelaufen.

### ST3 Ausweg: weggehen, später wiederkommen
- Schritte: a wartet wie ST1 (Auslöser) und wie Q1 (Quest-Bereich). a verlässt den Raum (`lab.sh cmd a "goto farm"`), kommt zurück.
- Erwartet: nach dem Verlassen `wait: ""`, `qn: 0`, Ziel der Quest wieder am echten Ort; kein Fenster, keine festgehaltene Figur. Beim Zurückkommen wieder
  der Hinweis, höchstens alle 10 s. Auf b verschwindet ein offenes Angebot innerhalb 1 s nach dem Verlassen.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK. Weggehen gibt frei (`wait` leer, Figur frei), Wiederkommen fragt erneut.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. a verlässt den Raum (`goto town`): `wait` leer, `solo_pop` false, `sw` leer, bei b `tp.shown` false (Angebot weg). Wiederkommen und neu warten: Fenster wieder nach 17 s (`r2-sw4c-second-a.png`, `r2-sw4c-second-b.png`).

### ST4 Fällige Szene: Gespräch oder Siegel wartet, startet später von selbst
- Schritte: b auf der Farm, a in der Stadt. `mmapi.py a mp_lab_due stone_refinery_pt_2` (oder eine andere ungesehene Szene ohne Auslöser). `mp_lab_intro` a.
  a geht aus dem Raum und zurück. Dann b in die Stadt (`goto town`), 3 s warten.
- Erwartet: keine Szene, Toast „Waiting for…“, `due` enthält die Szene mit `loc` der Stadt, `sw` gleich der Szene, b bekommt das Angebot. Nach dem
  Zurückkommen von a ein Hinweis (einmal je Besuch), kein Start. Sobald b im Raum steht und a frei ist (kein Menü, kein Gespräch): Start auf beiden
  innerhalb etwa 1 s, Log a „due scene … started“ und „starts on both“, danach `due` leer (undefined), `history: true` auf beiden.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK. Fällige Szene bleibt in `due`, startet beim Eintreffen des Partners auf beiden, danach `due` leer.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK (gestellt mit `mp_lab_due` auf b, Szene `repair_the_bridge_pt_2`): `due` mit `loc` 27, `mp_lab_gate` gibt `wait`, bei a keine Szene; kommt a in den Raum, Start auf beiden (`sc` gleich, bei a `hold` true), nach dem Ende `seen` true auf beiden. `due` danach leer; der Beleg ist nicht rein, weil ich vor dem Blick `mp_lab_due_clear` aufgerufen hatte.

### ST5 Fällige Szene übersteht Speichern und Laden, Solo spielt sie
- Schritte: Wie ST4 bis `due` gesetzt ist. Auf a schlafen oder `mp_lab_save_here`, zum Titel, „Continue“. `mp_lab_intro` a. Danach (b weiter weg)
  `mmapi.py a mp_lab_role off`, a betritt den Raum der Szene.
- Erwartet: Nach dem Laden steht die Szene wieder in `due` (Beidatei des Spielstands, Feld `due`). Mit Rolle Host kein Start. Mit Rolle aus startet sie
  beim Betreten des Raums allein, danach `due` leer. Ein Spielstand ohne `due` lädt wie bisher.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK (gestellt). `due` überlebt Speichern und Laden; mit Rolle aus startet sie allein beim Betreten.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): teilweise OK. `mp_lab_save_here` schreibt die Beidatei mit `due` (Feld mit `loc` 27 und Szene aus der Datei gelesen). Rolle aus bei b: `due` bleibt, b betritt den Raum, die Szene startet allein, danach `due` leer, `seen` true. Nicht gelaufen: Laden über den Titel (Continue) und das Wiederlesen im neuen Spiel. Fund am Rand: das Fenster „Play alone“ blieb nach dem Rollenwechsel offen (nur über den Laborbefehl erreichbar).

### ST6 Abgewiesenes Gespräch: Dorfbewohnerin bleibt nicht eingefroren
- Schritte: Eine Quest, deren Abgabe-Gespräch eine Szene startet (z. B. Herz-Quest mit Szene im Gespräch; `ryis_two_hearts`), auf a bis zur Abgabe bringen,
  b an anderem Ort. a spricht die Person an und gibt ab. 5 s beobachten, Bildschirmfoto.
- Erwartet: Gespräch endet normal, Toast „Waiting for…“, die Person läuft ihren Tagesplan weiter (Position ändert sich, ansprechbar), Szene in `due`.
  Kommt b in den Raum, startet die Szene auf beiden. Findet sich keine solche Quest, mit `mp_lab_due <szene>` bei offenem Gespräch nachstellen und als „nachgestellt“ vermerken.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK (nachgestellt mit `mp_lab_due` bei offenem Gespräch). Person läuft weiter, Szene in `due`, startet mit dem Partner auf beiden.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): nicht gelaufen. Es gibt keine echte, per Gespräch gestartete Quest-Szene und keinen Laborhelfer, der ein Gespräch öffnet (Bewohner `adeline`: `mp_lab_hearts` und `mp_lab_npc` laufen, die Herz-Szene startet nur aus dem Gespräch). Bleibt offen bis S38a.

### ST7 Mehrere Quest-Bereiche, fremdes Szenenende (Rückfall Q6, Q7c)
- Schritte: Wie Q1 (a hält). (a) Eine zweite Quest mit Quest-Bereich im selben Raum aktivieren, falls eine Paarung existiert. (b) b steht in einem Nachbarraum. Auf a `mp_lab_trigger` mit einer kurzen ungesehenen Szene, b kommt herein, beide spielen sie bis zum Ende,
  b geht sofort wieder hinaus (die gehaltene Quest-Szene darf dabei nicht starten: b verlässt den Raum vor dem Szenenende per `goto`, sobald `sc` leer ist).
- Erwartet: (a) `qn: 2`, beide warten, kein Flackern, Figur frei. (b) Nach dem Ende der anderen Szene steht die gehaltene Quest noch auf ihrer Etappe,
  Gold unverändert (`mp_lab_story`), Probe `qhold_veto` höchstens einmal; die Halte ist wieder da.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): nicht gelaufen (kein frischer Quest-Bereich-Halter mehr im Labor-Stand, siehe Lauf-Bericht).
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): nicht gelaufen (kein zweiter Halter im selben Raum; die Quest `museum_donation_wanted` hielt allein, `qn` 1).

### ST8 Fest-Morgen und Quest-Bereich mit handgesetztem Auslöser warten
- Schritte: (a) Festtag (`lab.sh cmd a "calendar …"` auf den Morgen des Frühlingsfests ab Jahr 2 oder per `mp_lab_trigger spring_festival_morning`), a geht
  allein auf den Hof, dann b dazu. (b) `mp_lab_gate hayden_four_hearts` auf a, wenn die Herz-Quest auf der Etappe mit der Szene steht und a im Bereich bei Haydens Hof ist.
- Erwartet: (a) allein Hinweis und keine Szene; zusammen Szene auf beiden, am selben Tag kein zweites Mal (`mp_lab_gate` → `played: true`). (b) `gate: "wait"`,
  ohne die Quest `gate: ""` (handgesetzter Auslöser ohne Quest-Bereich bleibt Ausnahme).
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): (b) OK: Herz-Quest `hayden_four_hearts` und `repair_the_beach_bridge` halten (`qh` gesetzt, `qloc` -7777, Figur frei), mit dem Partner Start auf beiden, Quest eine Etappe weiter, je Seite ein Lauf. (a) nur das Gate geprüft (Festmorgen `wait` mit b woanders), die Szene selbst mit beiden nicht gelaufen.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): (b) teilweise OK: ohne die Quest gibt `mp_lab_gate hayden_four_hearts` `""` (handgesetzter Auslöser bleibt Ausnahme); Quest-Bereich-Halt mit `museum_donation_wanted` belegt (SW4b: `qh` gesetzt, `qloc` -7777, `qn` 1, Szene mit dem Partner auf beiden). Festszenen: `spring_festival_setup` und `harvest_festival_dance` geben `wait`, `spring_festival_second_place` gibt `""`. (a) Fest-Morgen mit beiden Spielern nicht gelaufen.

### ST9 Siegel und Tagesende-Szene gemeinsam
- Schritte: (a) Siegel-Opfer auf a vervollständigen, b nicht im Siegelraum (oder `mp_lab_due break_water_seal`). Dann b in den Raum. (b) Dasselbe mit
  `dragon_tablet_pt_4` (beendet den Tag), nur wenn ein passender Stand vorhanden ist.
- Erwartet: (a) Opfergaben bleiben im Siegel, Szene fällig, Quest noch nicht weiter; mit b im Raum Szene auf beiden, Quest genau eine Etappe weiter
  (`due` trug die Quest in `q`), Welt bei beiden gleich (T4 Siegel). (b) Beide sehen die Szene, beide landen im Tagesende-Bild, der Tag wechselt einmal,
  kein Hängen auf „Waiting for…“. Fehlschlag hier ist ein Befund für die Merge-Spur (Risiko im Plan genannt).
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): (a) OK (nachgestellt mit `mp_lab_due break_water_seal` im Siegelraum, `q` leer): wartet bei b woanders, mit b im Raum Start auf beiden nach `water_seal`, je Seite ein Lauf. Quest-Etappe nicht geprüft. (b) nicht gelaufen (kein passender Stand).
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): nicht gelaufen. Die Ortsnummer des Siegelraums ist nicht bekannt (Raten riskiert den Absturz wie bei `beach_secret`); `dragon_tablet_pt_4` hat keinen passenden Stand.

### ST10 Direkt gestartete Story-Szene (Schlüsseltür, Ranken)
- Schritte: b an anderem Ort. `mmapi.py a mp_lab_due beach_secret direct`. Danach b in den Raum von a.
- Erwartet: keine Szene, `due` gesetzt, Log a „waits for the partner (due)“; mit b im Raum Start auf beiden. Direkt gestartete Szenen außerhalb von
  `MP_DIRECT_SCENES` (Rendezvous, Arena, Handwerks-Einführung) laufen wie bisher am Gate vorbei; nicht per Helfer auslösen.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK. Direkt gestartete Szene wartet in `due`, startet mit b im Raum auf beiden (`stone_refinery_pt_2` am Ort `mines_entry`). Regel: nie außerhalb ihres Orts anfordern (Absturz, Lauf-Bericht).
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK mit Vorbehalt. `mp_lab_due destroy_vines_eastern_road direct`: `due` gesetzt, Gate `wait`, a läuft frei; b kommt: Start auf beiden („Running mist scene“ a 10 auf 11, b 10 auf 11). Danach wirft das Spiel selbst `Std.gml:403` (Wegsuche der Szene von der Ankunftsstelle aus, auch beim ersten Versuch), Diagnose `mod_error` bei a; im Labor ein Standort-Artefakt, nicht vom Mod. Die Szene endete ohne Hänger.

### ST11 Ausnahmen bleiben frei
- Schritte: Mit verbundener b, b an anderem Ort: `mp_lab_gate` auf a für `sleep`, `dying`, `wedding`, `pet_arrival`, `bathhouse`, `full_restore`,
  `spring_festival_first_place`, `shooting_star_solo`; a geht ins Bett und schläft; a in der Mine `mp_lab_gate unlocking_the_mines_pt_2`.
- Erwartet: überall `gate: ""`; Bett und Nacht wie bisher (Bett-Warteregel, Traum-Szenen laufen), kein „Waiting for … to arrive“ beim Schlafen.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): OK. `mp_lab_gate` ist `""` für `sleep`, `dying`, `pet_arrival`, `full_restore`, `shooting_star_solo`, `spring_festival_first_place`, `bathhouse`; Bad läuft allein, Bett nur mit der Bett-Regel, kein Szenen-Hinweis beim Schlafen; Mine ausgenommen. `wedding` nicht gelaufen.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): teilweise OK. `mp_lab_gate` gibt `""` für `sleep`, `dying`, `wedding`, `pet_arrival`, `bathhouse`, `full_restore`, `spring_festival_first_place`, `shooting_star_solo` (b im Haus, a am anderen Ort). `unlocking_the_mines_pt_2` gibt außerhalb der Mine `wait`: die Ausnahme gilt nur in der Mine. Mine und Bett nicht gelaufen.

### ST12 Rückfall: Solo, Doppelstart, Gleichschritt
- Schritte: SD1 (keine zweite Runde bei der Joinerin), H1 (geteilte Folgen einmal), L9 bis L11 (Blättern, Auswahl, Überspringen), P10/J5 (Solo:
  `mp_lab_role off`, Auslöser- und Quest-Szene starten sofort, kein Hinweis), Q5a (Rolle aus löst jede Halte in 1 s).
- Erwartet: wie in den Einzelfällen.
- Ergebnis 08.12.2026 (Labor 2, Spur b48s-szenen, Stand 47160d2, zwei echte Spiele): teilweise OK: SD1, L6a, Q5a, P10/J5 und der Tageswechsel (einmal) liefen; H1, L9 bis L11 und Q5b nicht getrennt gelaufen.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): teilweise OK. SD1 (Allein-Szene a 1, b 0; mit beiden je ein Lauf), L6a, Solo ohne Rolle (`mp_lab_role off`: `the_unusual_tree_pt_1` startet sofort, `wait` leer, Gate `""`), Weggehen/Wiederkommen und Neu-Bewaffnen gelaufen. H1 und L9 bis L11 nicht getrennt gelaufen (die Szene lief mit E weitergeblättert; Auswahl im Museum mit Down und E).

### QS1 Hinweis beim Partner
- Schritte: `lab.sh cmd a "quest start request_for_berries_gold"`; 3 s; Bildschirmfoto b. Auf a `mp_lab_give wild_berries 5`, `mp_lab_qturnin request_for_berries_gold`; 3 s; Bildschirmfoto b.
  Danach b zum Titel und neu beitreten.
- Erwartet: b sieht „<Name von a> took on a quest: Request for Berries“ und „<Name von a> finished a quest: Request for Berries“, je einmal. Beim Beitritt und
  nach der Weltkopie am Morgen kein Hinweis. Mit Gegenstandsbelohnung (`request_for_berries`) nur „… You get the rewards too!“, nicht zusätzlich „finished“.

### QS2 Gold einmal, Gegenstände für beide (Rückfall QL, T6)
- Schritte: Gold G auf beiden notieren. QS1 mit `request_for_berries_gold` (40 Gold) durch a; dann `request_for_berries` (Rezeptrolle) durch b.
- Erwartet: Gold G+40 auf beiden, nicht G+80; Rezeptrolle bei beiden einmal; Quest `done: true` auf beiden, vom Brett verschwunden.

### QS3 Gemeinsamer Zähler: Monster
- Schritte: `lab.sh cmd a "quest start green_sapling_surprise"`; 3 s. `mp_lab_qc green_sapling_surprise` auf a und b (`left: 20`). `mp_lab_qc green_sapling_surprise 8` auf b,
  5 s, dann `… 7` auf a, 5 s, `mp_lab_qc` beide. Dann `… 5` auf b, 5 s, `mp_lab_qturnin green_sapling_surprise` auf b.
- Erwartet: nach b+8: `left: 12` auf beiden; nach a+7: `left: 5` auf beiden; nach b+5: `left: 0` auf beiden, das Questbuch zeigt 20/20. Abgabe durch b gelingt, Quest bei beiden
  erledigt, Belohnung einmal je Spieler. Kein Toast je Zählschritt.

### QS4 Zähler überlebt die Weltkopie am Morgen
- Schritte: QS3 bis `left: 12`. Beide schlafen, neuer Tag. `mp_lab_qc` auf b.
- Erwartet: `left: 12` auf beiden (vorher: b wieder 20). Danach b+3 → `left: 9` auf beiden (kein doppeltes Zählen nach der Kopie).

### QS5 Gemeinsamer Zähler: Verkauf
- Schritte: `quest start crown_request_crops` auf a. Beide legen Feldfrüchte in die Versandkiste (zusammen 12). Beide schlafen. `mp_lab_qc crown_request_crops` auf a und b.
- Erwartet: `left: 18` auf beiden (der Host verkauft die gemeinsame Kiste und zählt beide Beiträge). Bei 0 kann jeder abgeben.

### QS6 Beide geben dieselbe Etappe zugleich ab
- Schritte: `request_for_berries_gold` aktiv, a und b je 5 `wild_berries`, Gold G notieren. Relay von b per SIGSTOP auf die PID aus der pid-Datei anhalten,
  `mp_lab_qturnin request_for_berries_gold` auf a und auf b, SIGCONT. 10 s warten. `mp_lab_where`, `mp_lab_items` beider.
- Erwartet: Quest bei beiden erledigt. Gold G+40 auf beiden, nicht G+80. b hat ihre 5 Beeren wieder, a nicht. b sieht „<Name von a> turned in the same quest step just now.
  Your items and gold are back.“, Log b „turned in by both“. Ansehen am Tagesende einmal +20. Gegenprobe ohne Anhalten (a gibt ab, b 5 s später `mp_lab_qturnin`): b bekommt
  „not active“, nichts wird zurückgegeben.

### QS7 Ältere Gegenseite und Vertrauensgrenze
- Schritte: (a) Host 4.7, Joinerin 4.8 und umgekehrt: QS1 und QS3. (b) Auf b per `tools/mmapi.py` ein Ereignis `p_qc` mit fremdem Schlüssel, falscher Etappe, `d: -5`, `d: 100000`
  und `left: -1` an `mp_progress_apply_event` geben.
- Erwartet: (a) kein Fehler, kein Absturz; Zähler bleiben je Spieler wie in 4.7, Hinweise nur auf der 4.8-Seite. (b) nichts ändert sich außer bei `d: 100000`
  (auf 999 begrenzt, `left` nie unter 0).
- Hilfe für (b): `mp_lab_qc_ev <q> <st> <key> <d> <left>` (-999999 = Feld weglassen) gibt ein `p_qc`-Ereignis in `mp_progress_apply_event`. Ergebnis 07.12.2026: (b) PASS, (a) NOT_TESTABLE_LAB.

### QS8 Fest-Quest unverändert
- Schritte: Ein Sammelfest wie in den Fest-Fällen (T-Gruppe Dorfbewohner/Feste) durchspielen.
- Erwartet: keine Partner-Hinweise für die Fest-Quest, kein gemeinsamer Zähler, jede Maschine wertet ihr Ergebnis selbst; Stufe und Preis wie in 4.7.
- Ergebnis 07.12.2026 (b48s-quests): vor 05e8428 FAIL (Fest-Quest wurde der Partnerin kopiert), danach PASS; siehe `runs/2026-12-07-b48s-quests.md`.
- Ergebnis 08.12.2026 (s25): Fest-Quest bleibt persönlich (Zustand beider Seiten gemessen, kein Hinweis); die Fest-Quests selbst (Aufgabe 3) warten auf Tor E15.

### S26-TC1 bis S26-TC6 Gemeinsame Zähler und Kronen-Abklingzeit (S26)
- Hilfe: `mp_lab_qc <q> [n]` (Zähler), `mp_lab_qc_ev` (fremdes Ereignis einspeisen), `mp_lab_qtake <q> [cc]` (annehmen wie der Knopf am Brett: Kronen-Auftrag setzt die Abklingzeit auf 7),
  `mp_lab_cc [n]` (Abklingzeit lesen, mit n setzen), `mp_lab_qstat <q>` (jetzt mit `cc`), `mp_lab_qreset <q>` auf beiden und dann etwa 6 s warten, bevor `qtake` kommt (sonst hat die Abfrage das Verschwinden nicht gesehen und schickt keinen Start).
  Quest mit fünf Monstern: `malicious_mimics` (Ziel 5), mit zwanzig: `green_sapling_surprise`. Tageswechsel: Host `clock jump 25 55`, danach beide `Escape` und `e` abwechselnd, bis `cal` steigt (ein Aufstiegsfenster am Tagesende braucht `Escape`).
- S26-TC1: a nimmt `malicious_mimics` an, b erhöht ihren Zähler um 3 (`mp_lab_qc malicious_mimics 3`), 6 s warten, Tageswechsel. Erwartet: vorher bei beiden `left 2`, nach dem Morgen bei beiden wieder `left 2` (nicht 5), b: `needed = cur + 2`.
- S26-TC2: Beitrag beider addiert sich: `green_sapling_surprise`, b +8, a +7. Erwartet: `left 12`, dann `left 5` bei beiden; am Morgen `left 5`.
- S26-TC3: Wiederbeitritt: b-Relay über die PID aus `b/relay.pid` beenden, 8 s warten, b +2 (offline), Relay neu starten, 25 s warten. Erwartet: `left` vorher 5, danach 3 bei beiden (ihr Zuwachs zählt einmal, nicht doppelt).
- S26-TC4: fremde Werte auf b (`mp_lab_qc_ev q 0 <key> -999999 <left>`): `left` 999 und 1000000000000 ergeben `left 5` (Ziel), -1, falscher Schlüssel, falsche Etappe ändern nichts.
- S26-TC5: fremde Werte auf a (`… <d> -999999`): `d` -5, 0, falscher Schlüssel, falsche Etappe, unbekannte Quest ändern nichts; `d` 1 senkt `left` um 1; `d` 100000 setzt `left` auf 0 (nie darunter), b folgt.
- S26-TC6: Kronen-Abklingzeit für beide: beide `mp_lab_cc 0`. (a) b nimmt `crown_request_crops` mit `mp_lab_qtake` an, 5 s warten: `mp_lab_cc` auf a UND b = 7. (b) a nimmt `crown_request_monster_materials` an: b = 7. (c) Gegenprobe: a nimmt `malicious_mimics` oder `request_for_wood` an: beide bleiben 0.
- FQ2 (Fortschritt der Joinerin aus dem Alleinspiel): a nimmt `request_for_berries_gold` an, b-Relay beenden, b gibt ab (`mp_lab_give wild_berries 5`, `mp_lab_qturnin`), Relay neu starten, 30 s warten. Erwartet: Quest bei a erledigt, Gold gleich.
- S26-FH (Review-Nachlauf, Figur nach der Weltkopie): `mp_lab_fh_on true` auf b, Figurdatei mit 8 Erlegten (`monsters_killed: {mimic: 8}`, Datei im Datenordner von b), `malicious_mimics` aktiv bei beiden (`left 5`, b `cur 0`). `mp_lab_fh_feed <datei> true known <ep> "" malicious_mimics mimic_needed 5` auf b (läuft wie `mp_world_apply`: `mp_world_apply_figure`). Erwartet: b `cur 8 needed 13 left 5`, a unverändert (`left 5`). Ohne die Nachführung: b `cur 8 needed 5 left 0` (Quest sähe erfüllt aus).
- Grenze: Hat die Joinerin im Alleinspiel erlegt und das Spiel wurde danach neu gestartet, zählt dieser Zuwachs nicht für den gemeinsamen Zähler (die Weltkopie setzt ihre Basis neu); nie doppelt. Ein Offline-Zuwachs im selben Spielprozess (Relay-Neustart, TC3) zählt einmal, auch wenn danach eine Weltkopie kommt (Ereignis wird vor der Kopie nachgeliefert).
- Ergebnis 08.12.2026 (Labor 5, Spur s26, zwei echte Spiele): TC6 vor der Änderung rot (a nahm an, b `cc` null; Foto `rot-tc6-a-vor-fix.png`), danach (a), (b), (c) grün; TC1 bis TC5 grün, FQ2 grün. Bericht `runs/2026-12-08-s26.md`.

### TR1 bis TR4 Offenes Abgabefenster, Partner rückt die Quest weiter (S25)
- Hilfe: `mp_lab_qopen <q>` hält das lebende Quest-Objekt wie ein offenes Abgabefenster, `mp_lab_qclick` löst später die Abgabe darauf aus, `mp_lab_qstat <q>` liest Gold, Etappe, aktiv, erledigt.
- TR1: Quest mit zwei Etappen aktiv. b öffnet (`qopen`), a gibt Etappe 0 ab, b klickt (`qclick`). Erwartet: Etappe 1 bleibt Etappe 1, nichts wird übersprungen, kein Fenster „abgeschlossen“, Probe `quest_stale` 1.
- TR2: wie TR1 mit Abgabekiste (`repair_the_mill`): das Fenster hält den Knoten der Kiste, a rückt weiter, b klickt. Erwartet: kein Fehler `bad object undefined` (QuestLog.gml:108).
- TR3: Quest mit Gold und Gegenstand, b öffnet, a gibt ab und bekommt die Belohnung, b klickt. Erwartet: Gold einmal, b behält ihre Gegenstände, kein zweites Fenster mit Belohnung.
- TR4: beide geben dieselbe Etappe zugleich ab (wie QS6). Erwartet: Regel 4.8, die Abgabe des Hosts zählt; Gold einmal.
- Ergebnis 08.12.2026 (Labor 3, Spur s25): ohne die Änderung TR1 (Etappe übersprungen, Quest bei beiden erledigt), TR2 (Fehler) und TR3 (Gold 700 auf 740 auf 780, Beeren von b 5 auf 0) rot; mit ihr alle vier grün. Bericht `runs/2026-12-08-s25.md`.
- TR5 (Review): Hinweis bei veralteter Abgabe. b `qopen`, a gibt ab, b `qclick`. Erwartet: Toast "This quest step is already done. Nothing was handed in.", Probe `quest_stale` 1, nichts ausgezahlt.
- TR6 (Review): Etappe vom Netz prüfen. `mp_lab_qg_ev <quest> <st>` auf b mit 0, -1, "abc", 1.5, 99999, 4 (mehr als Etappen): Etappe bleibt, kein Fehler; mit 1 rückt sie vor. Rot ohne die Prüfung: 1.5 setzt Etappe 1.5, 99999 setzt Etappe 99999.
- Ergebnis 08.12.2026 (Labor 3, Review-Lauf auf dem gemergten Baum, zwei echte Spiele): TR5 grün (Bild gesehen, Probe 1). TR6 rot ohne Prüfung (Etappe 1.5 und 99999), grün mit. Regression auf demselben Stand: QL1 (a und b je 1 Gegenstand, `ql_sent` 1, `ql_got` 1), QL3 (je 1, `ql_dup` 1, `qown_settle` 1), QL4 (1) mehrstufig (Zwischenbelohnung 5 Stück bei b, Abschluss ohne Ereignis, Etappen 0 bis 2 bei b mit), QL4 (2) Trennung: b bekommt nichts nachgeliefert (bekannte Grenze, kein Fehler), Q1 (Warten, `qh` gesetzt, `qloc` -7777), Q2 (Szene auf beiden, Quest erledigt, Gold 700 auf 800 auf beiden), Q6 (fremde Szene, Quest bleibt Etappe 0, Gold gleich): bestanden. Nicht gelaufen: Q3, Q4, Q5, Q7, QL2, QL5, QL6, Story-Teil.

## Play over Steam als Standard (Zweig feat/b48-steam, Labor 8, Port 7785) – im Labor gelaufen (07.12.2026), ohne Steam

Alles per Screenshot und Dateien im Labor; das Labor-Relay läuft nie mit `--steam` und liest das Kästchen nicht (fester Modus `host`/`join`).
Der Auto-Relay mit Steam an wurde nicht gestartet (auf dem PC läuft echtes Steam); die Meldung SD-ST6 kam aus einer von Hand geschriebenen `mp_status.json`.
Der Schlüssel in `mistria_together.json` heißt jetzt `steam2` (alter Schlüssel `steam` wird beim nächsten Schreiben verworfen, wie `npc_sync2`).

### SD-ST1 Neue Konfiguration: Steam an
- Schritte: Konfigdatei löschen (Laborordner), Spiel starten, Co-op-Reiter in der Pause öffnen, `mp_control.json` lesen.
- Erwartet: Kästchen „Play over Steam“ (Rolle join) / „Get Steam invites“ (Rolle solo/host) gesetzt, `steam` true, `steam2` true in der Konfigdatei.
- Ergebnis 07.12.2026: Standard im Code true; Spiel b zeigte nach dem Start `steam2` true und gesetztes Kästchen. Mit gelöschter Konfigdatei nicht eigens gelaufen (offen, klein).

### SD-ST2 Alte Konfiguration mit `steam: false` wird einmal auf an gestellt
- Schritte: Konfig nur mit `"steam": false` (ohne `steam2`) schreiben, Spiel starten.
- Erwartet: Kästchen an, `steam2` true, der Schlüssel `steam` fehlt nach dem ersten Schreiben. Danach ausgeschaltet, Neustart: bleibt aus (`steam2` false).
- Ergebnis 07.12.2026: OK, mit der echten alten Laborkonfig und einer von Hand gebauten. Auswahl der Spielerin bleibt nach Neustart erhalten.

### SD-ST3 Steam an, Rolle join: Adresse und Port gesperrt
- Schritte: Rolle join, Steam an, Co-op-Reiter öffnen und nach unten scrollen.
- Erwartet: Zeilen „Host's address“ und „Port“ ausgegraut (Beschriftung und Wert halb durchsichtig) mit Wert „via Steam“, nicht anklickbar; Einladungscode bleibt bedienbar; darunter ein Satz „Address and port are not used over Steam.“.
- Ergebnis 07.12.2026: OK (Screenshots ev-steam-on-join-top, u6). Als Host bleibt der Port bedienbar (die UDP-Tür bindet ihn weiter).

### SD-ST4 Steam aus: Felder frei, Umschalten live
- Schritte: im Reiter das Kästchen lösen und wieder setzen, auch bei bestehender Verbindung.
- Erwartet: Adresse und Port sofort bearbeitbar, Hinweis weg; `mp_control.json` `steam` folgt, `seq` steigt; die Verbindung (Labor-Relay über IP) bleibt `connected`.
- Ergebnis 07.12.2026: OK. Mit Verbindung zur Host-Welt (b verbunden, `peers` 1): Steam gelöst, Adresszeile frei, `steam2` false, `steam` false, Status weiter `connected`.

### SD-ST5 Titel: „Join a farm“
- Erwartet: Steam an: nur Frage nach dem Code, keine Adresse; Steam aus: Frage nach der Adresse wie bisher.
- Ergebnis 07.12.2026: OK (Screenshots v3, ev-title-join-steam-off-asks-address). Die Einstellungs-Seite im Titel baut ihre Zeilen nicht live neu (vorhandenes Verhalten); im Spiel (Pause) tut sie es.

### SD-ST6 Steam nicht erreichbar: klare Meldung, keine Sackgasse
- Schritte: `mp_status.json` von Hand wiederholt schreiben (`state` error, `role` join, `detail` steam_off), Co-op-Reiter öffnen; danach „Play over Steam“ lösen.
- Erwartet: Statuszeile „Can't reach Steam. Start Steam to connect, or untick Play over Steam to use an address.“ (passt in die Zeile, gemessen 5 Zeilen); Kästchen bleibt bedienbar, nach Lösen sind Adresse und Port frei.
- Ergebnis 07.12.2026: OK (Screenshots ev-s3-steam-off-message-final, v6). Echter Auto-Relay und `steam_off` mit echtem Relay nicht gelaufen (offen, braucht Steam-Test).

### SD-ST7 Beitritt mit Steam aus über die Adresse (wie K1)
- Schritte: `lab-up.sh` (feste Relays, 127.0.0.1), a Host, b Join; Verbindung abwarten.
- Erwartet: `mp_status.json` b `connected`, `peers` 1, Weltkopie komplett („World snapshot complete“); Menü in der Pause zeigt „Status On Ari's farm“.
- Ergebnis 07.12.2026: OK. Hinweis: dieser Weg liest das Kästchen nicht; er belegt nur, dass der UDP-Weg unverändert ist.

Offen: Beitritt über echtes Steam (S4, `docs/STEAM-TEST.md`), `steam_no_partner`, Gamepad-Bedienung der gesperrten Zeilen.

### CC Continue im Co-op-Ablauf wählt unter den Co-op-host-Ständen (Zweig feat/coop-continue-picker, MpSaves.gml, MpTitle.gml)
Regel: Nach „Your partner joined.“ zeigt der Host „Continue“ nur, wenn mindestens ein Spielstand die Marke „Co-op host“ trägt. Genau einer: lädt direkt. Mehrere: Ladeliste mit nur diesen Zeilen (neueste zuerst, Cursor oben), „Back“ führt zur Auswahl. „New Game“ und „Load Game“ (alle Stände) unverändert. Außerhalb des Co-op-Ablaufs bleiben Continue und Load Game des Spiels wie im Original. Joinerin unverändert. Labor: `lab.sh coop a` (Down, e = Open my farm), `lab.sh coop b` (Down Down e, Adresse `127.0.0.1`), Relays von Hand (`MISTRIA_RELAY` auf ein gebautes Relay setzen, `lab.sh relay a host`, `lab.sh relay b join`).
- CC1: ein Co-op-host-Stand (Marken-Dateien der anderen beiseite): Auswahl mit Continue, Continue lädt ohne Liste den Stand (Spring 19, 6:40am, 700 Münzen). b startet danach selbst, beide in der Welt.
- CC2: drei Co-op-host-Stände plus zwei Solo-Stände (plus eine „Backup“-Zeile): Continue zeigt genau die drei Zeilen, neueste oben mit Cursor; Auswahl einer Zeile + „Load Game“ lädt sie als Host; „Back“ der Liste führt zur Auswahl; „Load Game“ dort zeigt wieder alle Zeilen. Löschen in der Liste (Delete): Datei weg, nach „Back“ zeigt „Load Game“ ohne die gelöschte Zeile (kein veralteter Eintrag).
- CC3: kein Stand mit Marke „Co-op host“: Auswahl ohne Continue (Cursor auf „New Game“), „Load Game“ zeigt alle Stände.
- CC4: Titel ohne Co-op-Ablauf: Load Game zeigt alle Zeilen (Backup, Co-op host, Solo), Solo-Zeile lädt; Continue lädt den neuesten Stand des Spiels (eine Sicherungszeile), nicht den neuesten Co-op-host-Stand.
- CC5: Tastatur: Cursor in der Liste auf der ersten Zeile, Down/Up bewegen, e öffnet „Load Game / Delete“, Escape = Back; nach Back steht der Cursor auf dem ersten Eintrag der Auswahl.
- Ergebnis 07.12.2026 (Labor 1, Port 7778, zwei echte Spielinstanzen, Relays von Hand; Bilder in scratchpad/coopcont): CC1 OK (`cc1-a-after-continue.png`, `cc1-a-loaded.png`, `cc1-b-loaded.png`), CC2 OK (zwei Läufe; zweite Zeile geladen: Spring 18, 460 Münzen, `cc2r-loaded-row2b.png`; Löschen: 2 Zeilen übrig, `cc2r-del-after.png`; danach alle Stände wieder 4 Zeilen ohne den gelöschten, `cc2r-afterdel-all-4.png`), CC3 OK (`cc3-a-choice.png`, `cc3-a-load-1.png`), CC4 OK (`cc4-load-1.png`, `cc4-solo-loaded.png`, `cc4-continue-loaded.png`), CC5 OK (Tastatur; Controller nicht geprüft, offen). Offen: Joinerin-Seite nur auf Regression gesehen (b startet nach a's Continue), nicht eigens neu getestet.
- CC6: der einzige Co-op-host-Stand ist beim Druck auf Continue nicht mehr im Spielverzeichnis des Spiels (Liste veraltet gegen die Dateiübersicht): zurück zur Auswahl, kein Absturz, kein Laden eines anderen Stands (Zweig `e9b0096` in `mt_title_continue`).
- Ergebnis 08.12.2026 (v6/s49-hoststand, Labor 3): CC1 bis CC4 OK, CC5 Tastatur OK (Pad offen), CC6 nicht herstellbar (Liste und Manifest bleiben im Speicher, wenn die Datei verschwindet).
- Ergebnis 08.12.2026 (Labor 7, Port 7784, release/1.0 bei 4139fa2, zwei echte Spielinstanzen, Relays von Hand; Bilder `docs/v6/s02/`): CC1 OK (ein Co-op-host-Stand: `cc1-a-choice.png`, nach Continue 3 s später in der Welt ohne Liste `cc1-a-after-continue.png`, Spring 17, 11:50am, 60 Münzen; b startete danach selbst, `cc1-b-after.png`). CC2 teilweise (Laden und Löschen belegt, Löschen in der gefilterten Dreier-Liste mit Back nur am 07.12.2026 auf dem Feature-Zweig; drei Co-op-host-Stände plus zwei Solo-Stände plus Sicherung: genau drei Zeilen, neueste oben mit Cursor `cc2-l3-picker.png`; erste Zeile geladen, a und b in der Welt `cc2-l3-a-loaded.png`, `cc2-l3-b.png`; Löschen der letzten Host-Zeile im Fenster mit Bestätigung, also ab einem Host-Stand und nicht in der Liste mit drei Zeilen: Datei weg, danach „Load Game“ ohne die Zeile `cc6-after-delete.png`). CC3 OK (nach dem Löschen: Auswahl ohne Continue, Cursor auf New Game, Load Game vorhanden `cc3-choice-no-continue.png`). CC4 OK (Titel ohne Co-op-Ablauf: alle Zeilen, `cc4-load-top.png`, `cc4-continue-loaded.png`). CC5 OK (Tastatur, Cursor oben, Down/Up, e öffnet Zeilenmenü, Escape = Back, `cc5-*.png`). CC6: über Spielwege unerreichbar, nicht gemessen: das Spiel löscht in `LoadMenu.gml:57-64` die Datei, baut den SaveManager neu und nimmt die Zeile aus `load_menu_data` in einem Schritt, und `mt_saves_filter_off` verwirft jede Zeile ohne Datei. Eine gelistete Host-Zeile ohne Manifest-Eintrag gibt es daher nicht; ein roter Lauf bräuchte einen Eingriff in `Setup.save_manager.manifest`. Der Zweig bleibt als Absicherung, und er entfernt jetzt die veraltete Zeile vor der Rückkehr zur Auswahl, damit Continue nicht wiederkehrt (gelesen, nicht gefahren). Controller (TC9, SG5) nicht prüfbar, offen. Beim Wechsel von b in die Welt nach a's Weg zum Titel blieb b einmal im Wartefenster „Connected. Waiting for your partner to start the game...“ und fiel nach rund 25 s ohne Meldung auf den Titel zurück (a stand schon wieder in der Welt, TC9e-Lage; nicht weiter verfolgt, als offener Fund an S49 gegeben). Review `MpPresence.gml` (Szenen-Anzeige) 08.12.2026: ohne Befund.

### SC1 Lose Stapel und Szenen im selben Raum
- Schritte: beide auf der Farm (`mp_lab_clock_stop 1`), a lässt `mp_lab_drop basic_wood 6 120` fallen. (1) b löst `mp_lab_unsee farm_introduction` + `mp_lab_trigger farm_introduction` aus (Szene nur bei b, Wahlfenster per Klick auf 1360,600 bzw. 650, sonst `e`). (2) dasselbe nur bei a. (3) beide `mp_lab_unsee repair_the_bridge_pt_2`, a `mp_lab_trigger repair_the_bridge_pt_2` (gemeinsame Szene, verlegt beide in die Stadt), danach beide `mp_lab_farm`. (4) b in der Szene (1), a nimmt währenddessen die Stapel auf (`mp_lab_take_item`, auf der Farm). Nach jedem Lauf zwei bis drei `mp_lab_resync` bei b. Zählen: `mp_lab_lost 32 basic_wood` bei a und b (gespeichert plus liegend), Rucksack `mp_lab_count`.
- Erwartet: a gleich b vor, während und nach der Szene, nach den Neuabgleichen stabil, nie Verlust, nie Zwilling. (4): beide 0, Rucksack a +6, kein Stapel kehrt nach der Szene zurück.
- Befund vorher (Review 2, Befund 1, nur aus dem Code): das Spiel legt die Stapel zu Szenenbeginn ab und zerstört sie; der Scan meldete `ipk`, die Gegenseite entfernte sie, nach der Szene kein `isp` mehr (Liste trägt jetzt `mp_gid`).
- Ergebnis 08.12.2026 (Labor 9, Fix abc50c3): (1) a 6/b 6 vor der Szene, in der Szene a live 6/b gespeichert 6, nach der Szene 6/6, nach zwei Neuabgleichen 6/6. (2) in der Szene a gespeichert 6/b live 6, danach 6/6, nach zwei Neuabgleichen 6/6. (3) in der Szene 6/6 gespeichert beide, nach der Rückkehr auf die Farm live 6/6, nach drei Neuabgleichen 6/6. (4) a nahm 6 auf, b gespeichert 0 schon in der Szene, danach und nach Neuabgleich 0/0, Rucksack a 6.


### AB1 Lose Stapel: Gebäudeabriss (Stall) räumt Innenstapel auf den Hof
- Schritte: `mp_lab_stable_build small_coop 100 52` bei a, `mp_lab_enter 100:52:1537`, `mp_lab_drop <Ding> 6 120` im Stall (Ding mit Abstand 120, sonst hebt die Figur es auf), zurück auf die Farm (`mp_lab_farm`), `mp_lab_plate` (Figur unter das Namensschild), `tools/lab.sh key a e`, Klick auf Remove (960,594), sofort `mp_lab_stand 70 50` (sonst hebt die Figur die zurückgestellten Stapel auf). Danach `mp_lab_ground <Ding>` und `mp_lab_gids` bei a und b, drei Neuabgleiche (`mp_lab_resync` bei b, je 14 s), Tageswechsel (`nextday.sh`, Uhr danach wieder mit `mp_lab_clock_stop 1` halten). Einmal als Host (a reißt ab), einmal als Joinerin (b reißt ab).
- Erwartet: sechs Stapel mit den alten Kennungen auf dem Hof bei a und b, stabil nach Neuabgleichen und Tageswechsel, nie Verlust, nie Zwilling.
- Befund vorher (Review 3, Befund A, aus dem Code): die Stapel erschienen nur beim Abreißenden, die Kennung wurde still übernommen, kein `isp`.
- Ergebnis 08.12.2026 (Labor 9, Fix b47-fix4): Host, Ton: Stall mit 6 Stapeln, nach dem Abriss a 6/b 6 auf dem Hof, drei Neuabgleiche 6/6 mit denselben sechs Kennungen (`80.1:...#0`). Joinerin, Faser: nach dem Abriss a 6/b 6 (`80.2:...#0`), drei Neuabgleiche 6/6 gleiche Kennungen, nach dem Tageswechsel 6/6 (Holz 150/150 am Boden daneben). Genaue Zahlen und Grenzen in `tests/lab/runs/2026-12-08-b47-fix4.md`.
- Hinweis: der Aufwach-Dialog nach `nextday.sh` muss weggeklickt sein, bevor eine Szene ausgelöst wird (sonst Absturz, Bericht `tests/lab/runs/2026-12-08-crash-farm-intro-open-dialog.json`).

### SC1 3b Lose Stapel: gemeinsame Szene, die im selben Raum endet
- Schritte: beide auf der Farm, a lässt `mp_lab_drop clay 6 120` fallen; beide `mp_lab_unsee the_unusual_tree_pt_1`, a `mp_lab_trigger the_unusual_tree_pt_1`; Dialog mit `e` und Klick auf 1360,550 durchklicken; danach drei Neuabgleiche.
- Erwartet: in der Szene beide gespeichert 6, nach der Szene beide liegend 6, stabil.
- Ergebnis 08.12.2026 (Labor 9): in der Szene a gespeichert 6/b gespeichert 6, nach der Szene a 6 liegend/b 6 liegend, nach drei Neuabgleichen 6/6.

### SC1 5 Lose Stapel: Szene mit Ortswechsel, die in einem Raum mit losen Stapeln endet
- Schritte (Skript `~/.cache/mistria-lab9/sc5.sh <Ding> drop|stand`): a geht nach Raum 27 (Bruecke), `mp_lab_drop <Ding> 6 120`, zurueck auf die Farm; beide auf der Farm (b mit Esc auf `pause` 0), beide `mp_lab_unsee repair_the_bridge_pt_2`, beide `mp_lab_evhold`, a `mp_lab_trigger repair_the_bridge_pt_2`, mit `e` durchklicken, bis `pause` 0. Danach `mp_lab_lost 27 <Ding>`, `mp_lab_count`, `mp_lab_evk isp` bei a und b. Variante `stand`: Stapel bei a mit `mp_lab_stand 137 90` und Abstand 120 genau auf den Endpunkt der Figur (tx 152, ty 92).
- Erwartet: kein `isp` mit Nummer ueber dem `evhold`-Stand nach Szenenende, a gleich b; Variante: Rucksack plus Boden gleich Ausgangsmenge plus Wurfmenge.
- Befund vorher (Review 4, Befund 1): `prev` war beim Raumbetritt mit laufender Szene `{}`, am Szenenende ein `isp` je Stapel.
- Ergebnis 08.12.2026 (Labor 9): mit Fix 6 Ton: kein `isp` nach dem Szenenende, a live 6/b live 6, nach drei Neuabgleichen (9/9 mit 3 weiteren) stabil; Variante 6 Faser am Endpunkt: Rucksack a 18 -> 24, Boden 0/0, kein `isp`. Kontrolllauf mit der Fassung 97d835b: 6 `isp` nach dem Szenenende.


## Umbenennung Mistria Together (Zweig feat/rename-550, 5.5.0)
Fälle L0 bis L15 stehen im Plan (`plans/rename-mistria-together.md`, Abschnitt 4.2); Ergebnisse je Lauf in `tests/lab/runs/2026-12-08-rename-550.md`. Windows-Fälle (L6, L7, L11, L12, L13) brauchen eine Windows-Maschine und sind dort einzutragen.
Namensprüfung vor jedem Release: `tools/check-names.sh all` (text, names), danach `tools/check-names.sh binary <Exes> <mt-relay.dll>`.

### SI Szenenanzeige: „‹Name› is in a cutscene“ (MpPresence.gml, `mp_indicator_kind`, Textschlüssel `ind_scene`)
Regel: Spielt die Gegenseite allein eine Szene (Feld `cs` nicht leer), zeigt die Marke oben rechts „‹Name› is in a cutscene“ in der Farbe des Zustands; steht man selbst in einer Szene, ist sie ausgeblendet. Nach dem Ende der Szene wieder der Name allein. Bricht die Verbindung ab, folgt nach der Verfallszeit (rund 15 s) „Reconnecting…“, nach dem Wiederverbinden wieder der Name.
- SI1: a und b auf der Farm im Haus; b startet allein `mp_lab_due bathhouse direct` (Einzelszene) und bleibt darin. Erwartet: bei a „‹Name› is in a cutscene“, bei b keine Marke (b steht selbst in der Szene).
- SI2: b beendet die Szene. Erwartet: bei a wieder der Name allein. Danach b's Relay anhalten: bei a nach rund 15 s „Reconnecting…“; Relay wieder starten: Name allein.
- Ergebnis 08.12.2026 (Labor 7, release/1.0 bei 4139fa2, zwei echte Spielinstanzen): SI1 OK (a zeigt „‹Name› is in a cutscene“ in Grün, b in der Badehaus-Szene ohne Marke, `si1-a-during.png`, `si1-b-during.png`). SI2 OK (nach der Szene bei a und b je der Name der Gegenseite allein, `si2-a-after.png`, `si2-b-after.png`; zweiter Lauf: Szene `si2b-a-scene.png`, nach der Szene `si2b-a-t6.png`, bei Verbindungsverlust „Reconnecting…“ in Gelb nach rund 15 s `si2b-a-t22.png`, nach dem Wiederverbinden wieder der Name `si2b-a-reconnected.png`). Text geprüft mit `design:ux-copy` und `ui-ux-pro-max`: Aufbau Name plus Zustand wie bei „Waiting for partner“ und „Reconnecting…“, ein Satz ohne Fachwort, passt in die Marke (Zeile, gemessen eine Zeile bei 1920x1080), Zustand steht im Text und nicht nur in der Farbe; keine Änderung nötig. Früherer Beleg: `tests/lab/runs/2026-12-07-b48s-szenen.md`.

## Notfall-Spielstand bei Absturz (v6/s04-notspeicher, Labor 6, Lauf 08.12.2026)
Hilfe: `mp_lab_crash dry` speichert sofort und gibt die Logzeile zurück, `mp_lab_crash crash` legt einen Partner-Schatten ohne Emitter an, dessen Step-Ereignis im nächsten Frame unbehandelt wirft (nur Labor). Den Fehlerdialog (zenity, Fenster „Error“) mit Return schließen. Lade-Menü: Titel, Knopf bei (960, 534). Konfigschlüssel `crash_save` (Standard an, nur Datei, kein Menü).

### CS1 Fehler in der Welt
- Schritte: im Hof Gold ändern (`player set_gold 8888`), `mp_lab_crash crash`, Fehlerdialog schließen, Spiel neu, Continue und Load-Menü ansehen.
- Erwartet: `game-<Hof>-1000000003.sav` neu (Zeit vor `error_log.json`), `emergency_save` in `error_log.json`, normaler Stand und Slot …001 unverändert (md5), Load-Menü zeigt den Eintrag mit Tag „Emergency“, Laden ergibt Gold 8888. Wiederholt nach Rückkehr zum Titel (`mp_lab_to_title`, Continue): schreibt wieder.
### CS2 Nicht speicherbar
- Schritte: `mp_lab_crash dry` während Schlafen (alle 0,4 s) und im Tagesende-Bild; Absturz bei offenem Pause-Menü.
- Erwartet: ohne Welt `skipped: not in the world`, bei Reise oder laufendem Skript `skipped: scene or script running`, keine Datei geändert; Pause-Menü speichert. Laden, Charaktererstellung, Weltkopie-Anwendung und Titel lassen sich im Labor nicht gezielt treffen (am Titel antwortet der Agent nicht): nur Quelltext.
### CS3 Joinerin und Host
- Schritte: `mp_lab_role join`, `mp_lab_crash dry`; `mp_lab_role host`, `mp_lab_crash dry` (md5 des Slots vor und nach jedem Schritt).
- Erwartet: Joinerin `skipped: joiner`, Slot unverändert; Host schreibt. Rolle kommt nach dem Laden aus der Begleitdatei.
### CS4 Wiedereintritt und Fehlschlag
- Schritte: Ordner `saves` mit `chmod a-w` sperren, `mp_lab_crash crash` (Fehler im Speichern) und `dry`; danach `chmod u+w` und `dry`. Ausnahme mitten im Speichern: `mp_lab_crash savefail` (macht ein Raster ungültig, `save_game` wirft, danach wird es hergestellt).
- Erwartet: keine Schleife; gesperrt `skipped: old slot not movable`, alter Slot gleich (md5), kein `.prev` übrig; frei `written`, genau eine Datei …1000000003. Ohne Verschieben meldete die erste Fassung hier fälschlich „written“ (alter Slot war noch da). `savefail`: `skipped: failed (…)`, alter Slot gleiche md5, kein `.prev`, kein halber neuer Slot.
### CS6 Notfall-Stand mit Truhe im NPC-Haus
- Schritte: Truhe in `landens_house_f1` (`basic_wood_chest_medium`) mit Rübe x5 füllen, regulär speichern, Rübe auf x7 ändern, `mp_lab_crash crash`, Dialog schließen, Spiel neu starten (Prozess, nicht nur Titel), Notfall-Slot laden; danach neu starten, regulären Stand laden.
- Erwartet: Begleitdatei: `ichests` Rübe 5, `emergency.ichests` Rübe 7; Notfall-Stand: Truhe mit Rübe x7, genau eine Truhe; regulärer Stand: Rübe x5; beide Schlüssel bleiben nach dem Laden erhalten.
### CS7 Zeitmessung regulärer Speicherstände
- Schritte: `mp_lab_savetime 12` (Labor-Speichern in Slot 1000000009, löscht ihn danach), 4 Läufe je Stand (2c8c7c3 plus nur diese Funktion gegen diesen Zweig), Rolle Host, im Hof.
- Erwartet: Median beider Stände unter 5 ms auseinander.
### CS5 Verkettung und Kosten
- Schritte: `error_log.json` eines Absturzes mit dem älteren ohne Notspeicher vergleichen (Schlüssel `context`, `game_state`, `player_state`); Dauer in der Logzeile.
- Erwartet: Schlüssel gleich plus `emergency_save`; Speichern 0,32 bis 0,36 s; Dialog erscheint danach. Schalter: `crash_save: false` in der Konfig, Neustart, `crash` → `skipped: switched off (config crash_save)`, Slot unverändert.


## Szenen-Warten: Ausweg „Play alone“ (v6/s05-szenen, Labor 7, Lauf 08.12.2026)
Regel: Nur die wartende Spielerin kann die Szene allein spielen, nie ein Zeitablauf, einmal je Szene. Fenster „Play this scene alone?“ erscheint, wenn sie 15 s frei im Raum steht (`MP_SCENESOLO_DEBOUNCE_US`), links „Keep waiting“ (Esc), rechts „Play alone“ (E); nach „Keep waiting“ kommt das Fenster in diesem Warten nicht wieder (ein Fenster pausiert das Spiel für beide; wer weggeht oder dessen Warten endet, wird beim nächsten Warten wieder gefragt). Der Host schaltet den Knopf mit der Regel `scene_solo` ab (seit S51 B1 die Regel des Hosts: `mp_lab_scene_rule on|off` wirkt nur als Host und schreibt `scene_solo` dauerhaft in dessen Konfiguration; bei der Joinerin ohne Wirkung). Zustand: `mp_lab_intro` (`solo`, `solo_pop`, `rule`, `sc`, `hold`, `wait`), `mp_lab_gate <Szene>`. Der Labor-Auslöser `mp_lab_trigger` wird nach „Play alone“ nicht von selbst neu gesetzt: ein zweites `mp_lab_trigger <Szene>` stellt die Szene an.
Fotos: `docs/v6/s05/` (im Hauptordner des Projekts). Lauf: `tests/lab/runs/2026-12-08-s05.md`.

### SW1 Kein Knopf ohne Fenster (rot vor der Änderung)
- Schritte: a steht am Auslöser von `repair_the_bridge_pt_2` und wartet (`mp_lab_unsee` auf beiden, `mp_lab_trigger`), b ist an anderem Ort (Haus oder Hof). 40 s warten, Bildschirmfoto a.
- Erwartet: nach 15 s bei a das Fenster „Play this scene alone?“ mit „Keep waiting“ und „Play alone“; ohne die Änderung nie (nur Weggehen).
- Ergebnis 08.12.2026: rot ohne Änderung (`sw1-red-a.png`: a wartet am Hofausgang, kein Fenster, nur Weggehen als Ausweg), grün mit Änderung (`sw1-green-a.png`, `sw7-wait70-a.png`: Fenster mit Name der Partnerin, „Keep waiting“ markiert).
### SW2 „Play alone“ spielt die Szene nur bei ihr, einmal
- Schritte: nach SW1 `lab.sh key a e`, danach ein zweites `mp_lab_trigger <Szene>` bei a, mit `e` durchklicken; b in der Zeit untätig. Danach `mp_lab_story <Szene> "" "" ""` und `mp_lab_intro` bei beiden; Log beider Seiten auf „Running mist scene“ zählen.
- Erwartet: bei a `solo` = Szene, Szene läuft (`sc` gesetzt); bei b `sc` leer, `hold` false; nach dem Ende `seen` true auf beiden, Szene genau einmal bei a und nullmal bei b.
- Ergebnis 08.12.2026 (Stand nach Fix close_callback): OK. `sc` bei a gesetzt, bei b leer; nach dem Ende `seen` true und `fact` 1 auf a und b, „Running mist scene: repair_the_bridge_pt_2“ je Log: a 1, b 0 (`sw2-alone-start-a.png`).
### SW3 „Keep waiting“ ist der Standard
- Schritte: bei offenem Fenster Esc bei a; danach 20 s warten; ein Neustart des Wartens (Regel aus/an) für die Wiederholung.
- Erwartet: Fenster zu, die Szene bleibt wartend (`sw` unverändert), kein Start; `solo_pop` false; kein neues Fenster in diesem Warten (`shown` bleibt true), erst nach Verlassen des Raums oder neuem Warten.
- Ergebnis 08.12.2026: FAIL_FIXED. Erste Fassung: Esc schloss das Fenster, aber ohne Knopf-Rückruf; `solo_pop` blieb true und das Fenster kam nie wieder. Fix: `close_callback` des Fensters räumt den Merker (`MpSceneTp.gml`). Danach OK: Esc, `solo_pop` false, `sw` unverändert, `solo` leer, Szene wartet weiter. Hinweis: das Teleport-Fenster („Later“) hat dieselbe Bauart (`mp_scene_tp_later` über den Knopf-Rückruf) und wurde nicht geändert; sein Esc-Verhalten im Mauszeiger-Modus ist nicht untersucht (im Lauf schloss Esc es bei b sauber, `open` false). Die Anzeige der Esc- und E-Symbole an den Knöpfen wechselt mit dem Eingabemodus (`sw6-offline-a.png` mit, `sw7-wait70-a.png` ohne Symbole).
### SW4 Alle drei Warteformen
- Schritte: je Form Fenster annehmen und die Szene mit zweitem `mp_lab_trigger` (Auslöser), `mp_lab_due <Szene>` (fällig) bzw. dem Quest-Bereich (`museum_donation_wanted`, `MP_QHOLD_LOC` -7777) starten.
- Erwartet: Szene läuft bei a, bei b keine Halte; Quest-Etappe und Gold ändern sich einmal auf beiden (nicht doppelt).
- Ergebnis 08.12.2026: OK in allen drei Formen (Auslöser, fällig, Quest-Bereich). Quest `museum_donation_wanted`: Gold +100 auf beiden, Quest auf beiden erledigt, kein Wiederholen bei b.
### SW2b „Play alone“ der Joinerin
- Schritte: wie SW2 mit vertauschten Rollen: b wartet am Auslöser, a (Host) ist an anderem Ort; b nimmt das Fenster an. Danach `mp_lab_intro` bei beiden.
- Erwartet: Szene läuft nur bei b; bei a keine Halte (`hold` false); Gold, Renown, Questetappe nach dem Ende auf beiden genau einmal geändert; `seen` true auf beiden; „Running mist scene“ b 1, a 0.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. b wartet, a an anderem Ort; Fenster bei b nach 17 s (`r2-sw2b-popup-b.png`), „Play alone“ (Rechts, dann E): `solo` bei b gesetzt, Szene läuft nur bei b (`sc` gesetzt, bei a `hold` false, `sc` leer), nach dem Ende `seen` true und `fact` 1 auf beiden.
- Nachlauf 08.12.2026 (Labor 7, zusammengeführter Stand, Relay von release/1.0), Quest-Szene `museum_donation_wanted` (Review-Befund 3): b im Museum wartet, a an anderem Ort, „Play alone“ (Rechts, Rechts, E; ein erstes Rechts fokussiert nur „Keep waiting“). Szene nur bei b (Zähler b 1, a 0). Quest auf beiden erledigt, `seen`/`fact` auf beiden, Gold 1550 auf 1650 auf beiden einmal, Renown nach dem Tageswechsel 54 auf 74 auf beiden einmal (b hatte den offenen Eintrag, a keinen; die Zahl wird als Differenz gesendet). OK.
### SW4b Alle drei Warteformen mit b als Wartender
- Schritte: SW4 mit b als Wartender (Auslöser, fällig, Quest-Bereich `museum_donation_wanted`).
- Erwartet: Quest-Etappe, Gold, Renown je genau einmal auf beiden, kein Wiederholen bei a.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK in allen drei Formen mit b als Wartender: Auslöser (ST1, SW2b), fällig (ST4), Quest-Bereich `museum_donation_wanted` (b im Museumseingang, `qh` gesetzt, `qloc` -7777, `qn` 1; a bekommt das Angebot, `r2-sw4b-offer-a.png`; Szene auf beiden, Gold 1550 auf 1650 auf beiden, Quest auf beiden erledigt, `fact` 1, `r2-sw4b-reward-a.png`). Renown: a hat 1 offenen Eintrag (`pending_renown_entries`), b 0; im Nachlauf bis zum Tageswechsel verfolgt (siehe SW2b).
### SW4c Fenster einmal je Warten
- Schritte: a wartet, Fenster mit Esc schließen, 200 s im Raum bleiben; danach Raum verlassen, wieder betreten, erneut warten.
- Erwartet: im ersten Warten kein zweites Fenster (`shown` true), die Uhr läuft weiter; nach neuem Warten wieder ein Fenster.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. Fenster bei a mit Esc geschlossen, 209 s im Raum: `wait` bleibt, `solo_pop` false, kein zweites Fenster; dann Raum verlassen, wiederkommen, neu warten: Fenster nach 17 s (`r2-sw4c-second-a.png`).
### SW4d Partnerin kommt zwischen Klick und Start
- Schritte: a klickt „Play alone“, die Partnerin betritt innerhalb von 30 Bildern den Raum (`mp_lab_gate <Szene>` direkt nach dem Klick).
- Erwartet: Gate sagt „go“ (nicht ""), die Szene startet auf beiden einmal.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. a hat „Play alone“ gewählt, b betritt danach den Raum: `mp_lab_gate` gibt `go`, die Szene startet auf beiden (bei b `hold` true), am Ende `seen` true und je Seite ein Lauf.
### SD1b Partnerin kommt während der Allein-Szene
- Schritte: b spielt allein (SW2b); während die Szene läuft, betritt a den Raum.
- Erwartet: a bekommt keine Halte mitten in der Szene, Herzen/Gold/Renown von b zählen nicht doppelt; Szene zählt in beiden Logs höchstens einmal je Spielerin, die sie spielt.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK in beiden Richtungen, nicht rot. Die Partnerin betritt den Raum, während die Allein-Szene läuft: keine Halte mitten in der Szene bei der Spielerin. Herzen: a 80 auf 90, b 80 auf 100 mitten in der Szene, danach beide 90; Gegenrichtung 90/90, dann 100/110, danach beide 100. Es zählt der höhere Wert einmal, nichts doppelt. Offen (Review-Befund 4, niedrig): ein Herzbonus, den die Allein-Spielerin kurz vor der Ankunft der Partnerin bekam und den der nächste Sendetakt noch nicht verschickt hat, wird beim Halten-Ende nur als gesendet markiert (`mp_scene_hold_end`); mit einem echten Herzbonus vor der Ankunft noch nicht gemessen. Spielt die Joinerin allein und der Host kommt dazu, beginnt bei ihr mitten in der Szene eine Halte (nur die Joinerin hält, der Host nie).
### TP6 Teleport-Fenster: Esc gibt den Merker frei
- Schritte: b bekommt das Fenster „Go there“, Esc, 130 s warten.
- Erwartet: `tp.p` leer nach Esc, danach ein Erinnerungs-Toast (Text), kein zweites Fenster.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. Esc bei b: `tp.open` false, `tp.shown` bleibt true, kein zweites Fenster; nach etwa 120 s ein Text-Toast (`r2-tp6-after-esc-b.png`, `r2-tp4-reminder-b.png`).
### SW5 Regel aus, Partnerin kommt, Verlassen
- Schritte: `mp_lab_scene_rule off` bei a: kein Fenster; Regel an, Partnerin kommt in den Raum: Fenster verschwindet, die Szene startet auf beiden (G2); a verlässt den Raum bei offenem Fenster.
- Erwartet: nie ein Fenster mit Regel aus; mit Partnerin im Raum kein Fenster (`_sc` leer); beim Weggehen schließt das Fenster und `solo` wird gelöscht.
- Ergebnis 08.12.2026: OK (Fenster erschien einmal fälschlich bei anwesender Partnerin, behoben mit `mp_scene_partner_here`-Prüfung; danach OK).
### SW6 Partnerin nicht verbunden
- Schritte: Relay von b beenden, a wartet an einem Auslöser.
- Erwartet: Fenster mit Text „<Name> isn't connected. If you play it alone, they won't see it.“ (Variante `scene_solo_body_off`; verbunden: „… isn't here yet. …“), „Play alone“ startet die Szene.
- Ergebnis 08.12.2026: OK (`sw6-offline-a.png`).
### SW7 Beobachtung: Warten über 60 s ohne Hinweis (alter Hänger)
- Schritte: a wartet, b frei auf der Farm; 70 s lang beobachten, Bildschirmfoto beider.
- Erwartet: zu keinem Zeitpunkt Warten ohne Hinweis: b bekommt „Waiting for you“ (nach 5 s), a das Fenster „Play this scene alone?“ (nach 15 s). Ein Warten über 60 s ohne Fenster oder Hinweis wäre ein Fund.
- Ergebnis 08.12.2026: OK, kein Fund. b: Fenster nach etwa 8 s (`tp.shown` true), a: nach etwa 24 s `solo_pop` true; bei 70 s beide Fenster offen (`sw7-wait70-a.png`, `sw7-wait70-b.png`).
### SW8 Rendezvous (E15: nur wer drin ist, sieht es)
- Schritte: `mp_lab_due <Name>_date direct` bei a, b spielt weiter.
- Erwartet: `*_date` läuft über `run_scene` ohne das Gate (nicht in `MP_DIRECT_SCENES`), b spielt weiter, die Szene hält b nicht an; alle anderen Szenen bleiben gemeinsam.
- Ergebnis 08.12.2026: nur teilweise geprüft. Der Start ging ohne Gate durch; im Labor warf die Szene (`beach_date`, Bewohner nicht im Raum, `Std.gml:272`), das ist kein Fehler des Mods. Ein Rendezvous mit echtem Bewohner und b im Nachbarraum steht aus (braucht Bewohner im Zielraum, Spieltest).
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): weiter teilweise. Alle sechs `*_date`-Szenen (`deep_woods_picnic_date`, `inn_meal_date`, `beach_date`, `gem_cutting_date`, `bathhouse_date`, `park_date`) geben `mp_lab_gate` = `go` (kein `wait`, kein Fenster). Der Start von `beach_date` warf wieder `Std.gml:272` (Bewohner nicht im Raum), nicht vom Mod. Mit echtem Bewohner und b im Nachbarraum nicht gelaufen. Das Gate `go` belegt die Date-Ausnahme (E15) nicht: Dates starten über `MIST.run_scene` (Dates.gml:249) am Gate vorbei. Nicht belegt, bis ein echter Bewohner im Zielraum getestet ist (Review-Befund 5).
### SW9 Neu-Bewaffnen mit echtem Auslöser (`mp_scene_rearm`)
- Schritte: eine Szene mit echter Auslöser-Definition (`the_unusual_tree_pt_1`), `mp_lab_unsee` auf beiden, b im Haus, a mit `mp_lab_trigger` auf dem Hof. Danach b auf den Hof (`mp_lab_farm`), kein zweites `mp_lab_trigger`. Dann mit `mp_lab_role off` die Gegenprobe.
- Erwartet: a wartet (`wait`, Gate `wait`); sobald b da ist, startet die Szene von selbst auf beiden (der Auslöser ist neu gesetzt), `hold` bei b, Ende mit `seen` true und `fact` 1 auf beiden. Ohne Rolle startet sie sofort, kein Hinweis.
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): OK. a `wait` = Szene, Gate `wait`; b kommt: innerhalb von 2 s `sc` gesetzt bei a (b `hold` true, `n` läuft gleich), Gate danach `""`, ohne zweiten Auslöser. Ende nach 24 Schritten, `seen` true und `fact` 1 auf beiden. Gegenprobe mit Rolle aus: `wait` leer, Gate `""`, `partner` false, die Szene startet sofort (`line` 12), nach dem Ende `seen` true.
### I9 Rauchtest Beitritt, Weltkopie, Laufen, Menü, eine Szene
- Ergebnis 08.12.2026 (Labor 7, Spur s05-szenen, Stand 42c87dc, zwei echte Spiele): teilweise. Beide Spiele verbunden (`tools/lab-up.sh`), Laufen, Menü (Esc) und mehrere Szenen auf beiden gelaufen; keine neue ERROR-Zeile vom Mod in beiden Logs (a: nur `steam.rs:46`; b: `steam.rs:46` und ein `mt_xf_herb`-Eintrag beim Laden des Labor-Stands, kein neuer). `tests/lab/inv.sh` gibt es noch nicht (S06). Beitritt über den Titel und die Weltkopie nicht neu gelaufen.

## Figur im Host-Stand (v6/s49-hoststand, Labor 3, Port 7780, Lauf 08.12.2026, Teilpaket 1)

Voraussetzung: Schalter `farmhand` an (`mp_lab_fh_on true` auf a und b). a = Host, b = Joinerin. Hilfsfunktionen in `mod/gml/MpLab.gml` (`mp_lab_fh_*`), Aufruf über `tools/mmapi.py`. Pfade für Figurdateien liegen im Datenordner der Instanz.
Die Fälle HS1 bis HS20 und ihre Vorgaben stehen in `docs/PLAN-HOSTSAVE.md` (Abschnitt Tests); hier steht, wie sie in Teilpaket 1 gefahren werden.

### HS0 Lesen und Anwenden
- Schritte: `mp_lab_fh_dump <pfad>` auf a, `mp_lab_fh_perturb`, `mp_lab_fh_same <pfad> ""` (erwartet: Abschnitte weichen ab), `mp_lab_fh_apply <pfad>`, `mp_lab_fh_same <pfad> ""`.
- Erwartet: nach dem Anwenden sind alle neun Abschnitte gleich (`day` darf durch Tasten des Tests abweichen). Dieselbe Datei auf b angewendet: Name und Aussehen von a.

### HS1 Beitritt lädt die Figur (laufendes Spiel)
- Schritte: Figur von a als Datei, Namen ändern, `mp_lab_fh_stage <datei> <Kennung von b> false` auf a (Kennung steht in `b/…/momi_mp/client_id.txt`), b startet neu und tritt bei.
- Erwartet: b trägt nach dem Beitritt Namen und Gegenstände der Host-Figur (`mp_lab_fh_same` auf b), im Spielprotokoll steht "figure from the host: ok=true".

### HS1T Beitritt über den Titel: der Host kennt die Joinerin noch nicht (`seen` falsch)
- Schritte: wie HS1, aber b tritt über den Titel (Co-op) bei. Mit `mp_lab_fh_feed <datei> false none <ep>` wird die Weltkopie ohne Kennung nachgestellt.
- Erwartet: `ran` falsch, `mp_fh_retry` gesetzt, `ep_applied` leer (die Epoche ist nicht verbraucht); nach der Nachfrage `seen` wahr und die Figur ist gesetzt. Nach drei Nachfragen ohne Kennung bleibt ihre eigene Figur und die Epoche ist verbraucht.

### HS9 Beidatei je Stand, Generation, Fingerabdruck
- Schritte: `mp_lab_fh_stage <datei> <kennung> true` auf a (Speichern), Spiel neu laden, `mp_lab_fh_state`.
- Erwartet: `.fh.json` und `.fh.1.json` neben dem Stand; nach dem Laden Zustand `new`, `stale` falsch. Zwei Stände desselben Tages: die Generation mit der nächstliegenden Uhr gilt (Offline: `tests/gml/farmhand.test.js`).

### HS10 Gefälschte Figur (Befunde H1, H2, H6)
- Schritte: `mp_lab_fh_forge <datei> <art>` mit art members, itemkey, bag0, bag11, armor3, mail, slotstr, namebad.
- Erwartet: members und itemkey: angenommen, im Ergebnis fehlt die Fälschung (`clean_members`, `clean_evil` falsch); bag0, bag11, armor3, mail, slotstr, namebad: abgelehnt mit Grund; kein Fehler im Protokoll.

### HS10A Fälschung beim Beitritt beendet die Sitzung (H2, H6)
- Schritte: auf b (Rolle join) `mp_lab_fh_feed <datei> true known <ep neu> bag0`.
- Erwartet: `leave` = "fh_leave" und nach einem Bild Rolle "off" mit Hinweis "Your character from the host's save could not be loaded…"; die eigene Figur von b unverändert (`mp_lab_fh_same` gegen ihre Sicherung).

### HS21 New Game und Titel setzen den Speicher der Figuren zurück (H4)
- Schritte: auf a `mp_lab_fh_stage <datei> <kennung> false` (Ablage hat 1 Eintrag), dann New Game (`lab.sh newgame a`) oder zurück zum Titel.
- Erwartet: `mp_lab_fh_state`: `figs` leer, `ident` neu bzw. leer.

### HS22 Speichern in der Rolle aus (Solo) und in der Rolle join (H5)
- Schritte: a mit Rolle off speichern (nach Stage): Beidatei entsteht. b mit Rolle join speichern: es entsteht keine Beidatei.
- Erwartet: wie beschrieben; die Beidatei von a enthält bei leerer Ablage `figs: []`.

### INV-NOMOD Stand mit Beidatei, Spiel ohne Mod (I5)
- Schritte: Stand mit `.fh.json` und `.fh.1.json` (nach HS9) sichern (SHA-256), `assets.zip` des Labors durch die Kopie ohne Mod ersetzen, Spiel starten, Continue; danach `assets.zip` des Mods zurück.
- Erwartet: Titel ohne Co-op-Eintrag, der Stand lädt, das Spiel läuft; alle Beidateien danach byte-gleich (SHA-256 vor und nach). Das Original-`assets.zip` nur zurückspielen, wenn der Hash vorher notiert ist.

### HS4 bis HS7, HS10, HS17 über den Transport (S49-2a, Paketart 6)
Beide Spiele laufen, a = Host, b = Joinerin, `farmhand` auf beiden an (`mmapi.py <a|b> mp_lab_fh_on true`, dann neu beitreten). Zustand: `mp_lab_fh2_state` (Host: `got`, `bad`, `why`, `max`, `seen`, `q`; Joinerin: `rev`, `ep4`, `fq`, `fa`). Abgelegte Figur des Hosts als Datei: `mp_lab_fh2_dump <pfad im Datenordner von a>`, Vergleich auf b mit `mp_lab_fh_same <pfad> ""`. Das Spiel schreibt nur in seinen eigenen Datenordner.
- HS4: b steht vor einer Truhe (`mp_lab_stand <cx> <cy>`, `w`, `e`), Gegenstand per Maus in den Beutel, 1 s später `kill -9` auf Spiel und Relay von b (genaue PIDs). Erwartet: `got` des Hosts stieg um das Paar, Gegenstand in der abgelegten Figur und nicht in der Truhe; nach dem Wiederbeitritt genau einmal bei ihr.
- HS5: Host mitten am Tag `kill -9`, beide neu. Erwartet: ihre Figur gleich der Figur-Datei des letzten Host-Stands, nichts doppelt.
- HS6: Host schläft zuerst, dann b. Erwartet: "Waiting for …" beim Host, bis `seen` ihren `fhr` erreicht; nach dem Nachtspeicher `.fh.json` neu und `.fh.1.json` = Vornacht; nach `morn` nur `.fh.json` ersetzt (SHA-256 je Sekunde mitschreiben), Fingerabdruck = Nachtstand.
- HS7: Host speichert am Tagebuch (Nachttisch) oder `mp_lab_fh2_journal`. Erwartet: `q` steigt, ihr `fa` folgt, Figur-Datei des Stands gleich ihrem Beutel.
- HS10: auf b `mp_lab_fh2_forge <art>` mit epoch, rev, section, type, item, slots, big. Erwartet: `bad` steigt, `why` nennt den Grund, `got` und die Prüfsumme der abgelegten Figur bleiben; big verlässt ihr Relay nicht.
- HS17: b nimmt etwas aus der Truhe, Host-Spiel `kill -9` (Relay des Hosts bleibt), Host neu und Continue. Erwartet: neue `ep4` beim Host, b fordert die Weltkopie an und hat danach die Figur des Host-Stands (Fenster bei b vorher schließen), Gegenstand nur in der Truhe, alte Teile `why` = "epoch", `seen` nicht über `max`.
- Ergebnis 08.12.2026: alle grün, HS17 nach zwei Korrekturen. Zahlen in `tests/lab/runs/2026-12-08-s49-2a.md`.
- Nachlauf 08.12.2026 (nach den Reviews): HS4 mit zwei Zeitpunkten fahren. Erst prüfen, dass der Griff ankam (Truhe beim Host ohne den Stapel), dann ablegen, dann `kill -9` nach 0,3 s und nach 1,5 s. 0,3 s: Verlust (nur der Beutel kam an), bekannte Grenze; 1,5 s: grün. HS6 auch mit "Host zuerst" fahren (nur a drückt weiter, b bleibt 15 s auf dem Tagesende-Bild): der Morgenstand ersetzt die neueste Generation genau einmal. HS7 mit Zeitablauf: Relay von b mit `kill -STOP` 3,5 s anhalten, dann `kill -CONT`; die Datei des Stands wird einmal ersetzt ("late answer written" im Mod-Log). Vor jedem Klick in die Truhe den Mauszeiger auf eine leere Stelle legen.
- Zweiter Nachlauf 08.12.2026: Zustand zeigt zusätzlich `bound` (Host), `out`, `lost`, `again` (Joinerin) und `fhg` (was der Host genommen hat). Nie zwei Aufrufer zugleich am Debug-Agenten einer Instanz.
- HS4b Ablegen in die Truhe: b hat einen Stapel, den es in der Truhe schon gibt, Truhe offen, Klick auf die Schnellablage (erster Knopf über dem Beutel, 1216 154), `kill -9` auf Spiel und Relay von b nach 0,3 bis 0,9 s, wieder beitreten. Erwartet: Summe aus ihrem Beutel und der Truhe wie vorher (entweder kam nichts an oder alles). Der Zustand "Truhe geändert, Paar noch nicht abgelegt" (`pend` wahr) dauert bis 0,35 s; ein Abbruch darin verdoppelt (bekannte Grenze, Bedingung f im MODLOG). Nachstellen: Relay von b mit `kill -STOP` anhalten, Schnellablage, `fh_out.json` von b löschen, `kill -CONT`, nach 1,5 s Spiel und Relay von b beenden.
- HS4c verworfenes Teil: Relay von b mit `kill -STOP` anhalten, `mp_lab_give` und `mp_lab_fh2_flush ""` auf b, `fh_out.json` von b löschen, `kill -CONT`. Erwartet: `out` von b steigt um 2, `got` des Hosts nicht; nach 5 bis 8 s `again` 1, alle 9 Abschnitte reisen neu, die abgelegte Figur hat den Gegenstand.
- HS6 mit spätem Morgen: nur a drückt weiter, b bleibt über 60 s auf dem Tagesende-Bild. Erwartet: `.fh.json` des Nachtstands bleibt, wie das Speichern sie schrieb (`morn` bleibt falsch); kommt b binnen 60 s, wird sie einmal ersetzt.
- HS10 zusätzlich `mp_lab_fh2_forge jump` (gültiges Teil mit Höchstzähler): `why` = "counter", `max` und `seen` bleiben, das nächste ehrliche Teil wird abgelegt.
- HS4 nach einem Abbruch zwischen Beutel und Werten (`pend` wahr beim Host): nach dem Wiederbeitritt `bad` unverändert und die abgelegte Figur gleich ihrem Beutel (ihr Zähler beginnt über dem liegengebliebenen Beutel).
- Ergebnis zweiter Nachlauf: grün; Zahlen in `tests/lab/runs/2026-12-08-s49-2a.md`, Abschnitt "Zweiter Nachlauf".

### S49-2b Titelablauf der Joinerin, temporärer Stand (MpFarmhandTitle.gml)
Beide Spiele, a = Host, b = Joinerin, `farmhand: true` in beiden `mistria_together.json` (erst nach einem Start des Spiels ändern, sonst setzt der Mod die Datei zurück). b tritt immer über den Titel bei: Co-op, Join a farm, Adresse `127.0.0.1`, dann `lab.sh relay b join`; mit `title_art: true` liegt Co-op bei (960, 678), Join a farm bei (960, 590). Zustand: `mp_lab_fht_state` (beide), Figur beim Host `mp_lab_fh2_dump <pfad im Datenordner von a>`, Vergleich auf b `mp_lab_fh_same <pfad> ""`. Zeile im Mod-Log von b: "title: her figure on the host is <state>, start <act>"; in `b/gs.out`: "figure from the host: ok=…", "figure: rest …".
- HS1 (frischer Hof): a Co-op, Open my farm; b tritt bei; a New Game (Szene mit Escape halten und e überspringen, Start Game). Erwartet: b "is new, start new", Erstellung frei, Farmname grün gesperrt; nach dem Start `temp.farm` = Kennung des neuen Hofs; nach der ersten Nacht `<hof>-autosave.fh.json` beim Host mit ihrer Figur; `inv.sh --lab --quick` I5 grün.
- HS2: ihre temporären Stände beiseite legen, beitreten. Erwartet: "is known, start new", Erstellung vorbelegt und gesperrt, danach `applied=8 failed=0`.
- HS3: ihren temporären Stand (Spielstand und Beidatei) sichern, `mp_lab_fh_dump` auf b (T), etwas in ihren Beutel, zwei Nächte, b beenden, die Sicherung zurück, `mp_lab_fh2_dump` auf a (H, vor ihrem Beitritt), beitreten, sofort `mp_lab_fh_same` gegen H und T. Erwartet: gleich H bis auf `home.save_position` und die Schreibweise von `core.status_effects`; `inv` ungleich T.
- HS8: Ausdauer von b unter dem Höchstwert, b beenden, `mp_lab_fht_unbed` auf a, a schläft drei Nächte allein (`clock jump 25 55`, e), b tritt bei. Erwartet: "rest true", Ausdauer voll, sie steht im Haus.
- HS11 ohne Steam: `client_id.txt` von b beiseite, auf a ein Menü offen lassen, b tritt bei. Erwartet: b "Your partner is choosing…", keine Rückfrage, solange das Menü offen ist, Weltkopien des Hosts alle 30 s (`world_snapshot.json` mitschreiben); Menü zu: Rückfrage mit den Namen, Antwort mit dem Namen: b lädt ihren Stand.
- Verbindung weg in Stufe `fh`: wie HS11 bis zur Rückfrage, dann das Relay von a per PID beenden. Erwartet: b zurück auf der Warteseite, Log "the link to the host was lost…", kein Spielstart.
- HS14, HS16: `mp_lab_fht_break struct|item` auf a, Figur-Dateien des Stands abschneiden oder beiseite legen; Ergebnisse in `tests/lab/runs/2026-12-08-s49-2b.md`.
- Schalter aus bei b: b tritt mit `farmhand: false` bei. Erwartet: ihr neuester temporärer Stand wird geladen (wie ein Gast-Stand vor S49-2b), kein New Game.
- Ergebnis 09.12.2026: alle grün, Zahlen in `tests/lab/runs/2026-12-08-s49-2b.md`, Abschnitt Nachlauf.

## Fest-Quests persönlich (S25 Aufgabe 3, Tor E15; Zweig v6/s25-fest, Labor 7)
Regel: Eine Fest-Quest (`mp_ql_is_festival`) gehört jeder Spielerin allein. Nichts davon wird gesendet oder übernommen: kein `p_qs`/`p_qg`/`p_qd`/`p_ql`/`p_qc`, keine Hinweise, keine Quest-Fakten (`quest_<q>_in_progress`, `quest_<q>_complete`), und die Weltkopie der Joinerin lässt ihre Fest-Quests (laufend und erledigt) stehen und bringt die des Hosts nicht mit. Quest: `the_spring_festival` (zwei Etappen, Zähler `spring_festival` je Spielerin). Beide Spiele laufen, a = Host, b = Joinerin; Zustand mit `mmapi.py <a|b> mp_lab_qstat the_spring_festival` und `mp_lab_fact quest_the_spring_festival_complete`.
### FQ1 Host schläft zuerst (Tagesende des Hosts)
- Schritte: `lab.sh cmd a "quest start the_spring_festival"` und dasselbe auf b (wie das Spiel am Festmorgen auf jeder Maschine). Auf b eine Etappe: `lab.sh cmd b "quest progress the_spring_festival"`. Auf a Tagesende der Quest nachstellen wie `Festivals.gml:307-310`: `quest progress` bis erledigt, dann `lab.sh cmd a "quest complete the_spring_festival"`. 5 s warten.
- Erwartet: b: Quest weiter aktiv (Etappe 1), nicht erledigt, Fakten `in_progress` true und `complete` false; kein Hinweis; a: erledigt, Fakten `in_progress` false, `complete` true. Ohne die Änderung (rot): die Fakten von a erreichen b (`complete` true, `in_progress` false).
- Ergebnis 08.12.2026 (Labor 7, zwei echte Spiele): grün. Ohne die Änderung (0269bac) rot: b Quest aktiv, Etappe 1, aber `in_progress` 0 und `complete` 1 (Fakten von a); mit der Änderung b Etappe 1, `in_progress` 1, `complete` 0, kein Hinweis, a erledigt (`fq1-*`, `fq1-ROT-*`).

### FQ1b Joinerin schläft zuerst
- Schritte: wie FQ1 mit vertauschten Rollen (b stellt das Tagesende nach).
- Erwartet: a: Quest aktiv, Fakten unberührt; b erledigt; kein Hinweis auf a.
- Ergebnis 08.12.2026: grün (a Etappe 1, Fakten 1/0 unberührt, b erledigt; `fq1b-*`). Rot ohne Änderung: beim Fall FQ4 sah man die Gegenrichtung (a: `in_progress` 0, `complete` 1 nach Abschluss von b).

### FQ3 Weltkopie lässt ihre Fest-Quest stehen
- Schritte: a und b haben die Quest, a eine Etappe weiter als b (`quest progress` auf a). `mmapi.py b mp_lab_resync`, 8 s warten (Weltkopie angenommen, Probe `world` im Log).
- Erwartet: b: Quest aktiv auf ihrer eigenen Etappe (nicht auf der von a), `mp_lab_qstat` unverändert; eine laufende Nicht-Fest-Quest von a (`quest start repair_the_mill`) steht nach der Kopie bei b. Ohne die Änderung (rot): b steht auf der Etappe von a.
- Ergebnis 08.12.2026: grün. Weltkopie angenommen (Datei `mp_apply_world` weg), b blieb auf Etappe 0 (a auf 1), die vorher bei b entfernte `repair_the_mill` kam mit der Kopie zurück. Rot ohne Änderung: b sprang auf Etappe 1 (`fq3-*`, `fq3-ROT-b.png`). Hinweis: ein offenes Quest-Fenster (Menü, Pause) hält die Kopie zurück; vor der Kopie schließen (ein `Escape`, ein zweites öffnet das Journal).

### FQ4 Weltkopie lässt ihre erledigte Fest-Quest stehen
- Schritte: b hat die Quest erledigt (`complete`), a hat sie aktiv. `mp_lab_resync` auf b.
- Erwartet: b: `done` true, nicht aktiv. Ohne die Änderung (rot): b hat sie aktiv und nicht erledigt.
- Ergebnis 08.12.2026: grün (b `done` true, nicht aktiv, a aktiv, Fakten von b 0/1 bleiben). Rot ohne Änderung: b aktiv auf Etappe 1, nicht erledigt (`fq4-*`, `fq4-ROT-b.png`).
- Nachlauf 08.12.2026 (Labor 7, zusammengeführter Stand: release/1.0 plus s05 plus s25-fest, Relay von release/1.0, Review-Befund 7): FQ1, FQ3, FQ4 grün. FQ1: b Etappe 1, Fakten `in_progress` 1 und `complete` 0, a erledigt (0 und 1). FQ3: b blieb auf Etappe 0 (a auf 1), Weltkopie angenommen (Relay-Log „World snapshot complete → apply requested“, keine Datei `mp_apply_world` danach). FQ4: b `done` true, nicht aktiv, a aktiv, Fakten von b 0/1 bleiben. FQ1b nicht neu gelaufen (Spiegel von FQ1).
### FQ5 Wiedereintritt der Joinerin am Festtag (offen, Review-Befund 6)
- Schritte: Joinerin hat am Festtag ihre Fest-Quest laufend, verlässt die Sitzung und tritt wieder bei (Weltkopie, Figur im Host-Stand S49).
- Erwartet: ihre Fest-Quest steht danach auf ihrer Etappe (nicht zurückgesetzt, nicht die des Hosts). Die Figur im Host-Stand trägt kein Questbuch; der temporäre Stand der Joinerin hält die Fest-Quest. Nicht gelaufen; mit dem offenen Fall „Laden über den Titel“ nachholen.

## Messlatte (S06, Zweig v6/s06-messlatte): `tests/lab/inv.sh` und `tests/lab/perf-lagen.sh`

Beide laufen mit der Laborumgebung (`MISTRIA_LAB`, `MISTRIA_LAB_HOME`, `MISTRIA_GAME`, `MISTRIA_LAB_PORT`, `MISTRIA_RELAY`) in jedem Labor; vorher das Labor sichern (`inv.sh --lab` ändert Stände und `assets.zip` des Labors, Letzteres stellt es mit SHA-256-Prüfung selbst zurück; `perf-lagen.sh` legt Spielstände an und verschiebt Zeit und Tag).
`MISTRIA_RELAY` ist das Relay, das der Lauf misst: aus dem Baum bauen (`dotnet build relay/MistriaTogether.Relay -c Release -p:UseSharedCompilation=false`), nicht ein altes aus der `env.sh`. Der Bericht von `perf-lagen.sh` nennt Commit, Mod-Version, ob der Mod im Labor dem Baum gleicht und das Relay (Name, SHA-256).
Offline-Tests der Urteilsteile: `python3 -I tests/lab/test_inv_check.py` (mit `labguard.sh`), `python3 -I tests/lab/test_perf_lagen.py` (auch über `inv.sh --selftest` bzw. `perf-lagen.sh --selftest`).
Regeln: Immer nur EIN Lauf je Labor. Ein zweiter Lauf, während ein erster noch läuft (auch ein hängengebliebener, `pgrep -af perf-lagen` prüfen), schickt die Figur mitten in die Lage des anderen; die Befunde-Spalte fängt das als "Ort nicht erreicht" ab, die Zahlen sind dann wertlos. Skripte in den Hintergrund nur als eigener Prozess, nicht als `&` in einer Shell, die endet.

### INV Invarianten-Lauf (`tests/lab/inv.sh [--lab] [--tree <Baum>] [--quick]`)
- Ohne `--lab`: I1 `tools/gmlcheck.sh`, I2 `dotnet test` (relay), I3 `make -C native/net test tsan fuzz-smoke` (`--quick`: nur `make test`).
- Mit `--lab` zuerst `labguard.sh` (Plan I6): alle fünf Variablen gesetzt, das Labor liegt unter `$HOME/.cache/mistria-lab*`, Spielordner nach Auflösung von Links im Labor, Port nicht 7777; sonst Abbruch mit Exit 2, bevor etwas angefasst wird. Dann (baut den Mod ins Labor, startet a und b mit `tools/lab-up.sh`, stoppt sie am Ende):
  - I9-K1 Rollen host/join, beide verbunden. I9-K2 b geht und tritt wieder bei: genau eine Weltkopie angekommen, `mp_apply_world` weg, `adopted`. I9-K3 b läuft 1,5 s (Zelle ändert sich), ihr Abbild bei a wandert. I9-K4 Esc öffnet das Menü (`pause` ungleich 0), Esc schließt es. I9-K5 Szene `the_unusual_tree_pt_1` (SW9): a löst aus, beide spielen sie, Überspringen, danach bei beiden im Verlauf.
  - I9-K1 setzt die Rollen über den Debug-Agenten, nicht über den Titel (Plan: "Beitritt über den Titel"). Offen: der Titel-Ablauf (Co-op, Join a farm, Lobby) wird in S51 umgebaut (B2: Titelkanal), ein Klickpfad dafür würde mit dem nächsten Merge brechen; TC9 (Klickpfad "Join a farm") ist in TESTS.md selbst noch offen. Er gehört in die Fälle LB1 ff. von S51.
  - INV-SOLO (I4): beide Rolle off, `mp_lab_prof` 12 s: nur `f_chests`, `f_pre`, `f_role` laufen (`mt_frame` kehrt danach zurück), beide Profile müssen `f_role` enthalten (sonst lief die Schleife nicht, kein falsches Grün bei stummem Agenten), `out.json` unverändert, ein Speichern in der Zeit übt den Haken `save.game_saving` ohne Rolle (die Beidatei schreibt er auch in Solo, mit "keine Figuren", MpFarmhand.gml:989: Absicht, kein Solo-Kriterium; ein erster Entwurf des Falls hielt sie für einen Fund und wurde deshalb verworfen); danach Rollen zurück und verbunden. Nicht geprüft: die Haken (Guards, Filter) einzeln; ein frischer Solo-Start ohne je eine Sitzung.
  - INV-ERROR: keine neue Fehlerzeile in `log.txt`, `mmapi.log`, `relay.out` (müssen vorhanden sein: eine fehlende Datei ist ein Befund) und im Modprotokoll von a und b; gezählt werden `ERROR`, `FATAL`, `panicked at`, `Unhandled exception`, `Traceback` und die gefangenen Fehler des Mods (`[MT] ... failed:`, `... error:`, `... exception`); dazu müssen die Fehlerzähler des Mods (`mp_lab_ver`, `errs`) leer sein. Erlaubt ist nur `steam.rs:46` (das Labor hat kein Steam).
  - INV-NOMOD (I5): Beidatei durch `mp_lab_fh_on true` und Speichern (gezählt wird nur, was dieses Speichern neu angelegt hat; der Schalter geht danach wieder aus), beide Spiele aus, SHA-256 der Stände und Beidateien, `assets.zip` gegen die Kopie ohne Mod (`assets.bak.zip`), Start, Continue (Titel ohne Co-op-Eintrag: Klick bei y 340 statt 294). Erwartet: Stand lädt (`Finished load` im Log), Spiel lebt, der MMAPI-Debug-Agent antwortet nicht, keine ERROR-Zeile, Hashes vorher = nachher; `assets.zip` danach SHA-256-gleich zurück, die Kopie mit Mod wird dann gelöscht. Bis dahin steht ihr Pfad in `$MISTRIA_LAB/INV-ASSETS-TAUSCH` (Rettung nach hartem Abbruch: darüber `assets.zip` zurückkopieren).
- Rote Gegenproben der Urteile: Offline in den Tests; an echten Daten: `inv_check.py solo` auf ein Profil einer Rolle-an-Lage nennt viele Jobs (rot), auf ein leeres, kaputtes oder `f_role`-loses Profil ebenfalls rot (vorher ein Traceback ohne Ausgabe und damit PASS); `inv_check.py errors` auf ein Log mit eingestreutem ERROR oder `[MT] ... failed:` meldet die Zeile, auf eine fehlende Datei ebenfalls; `labguard.sh` weist den echten Steam-Spielordner ab.

### PERF Lagen (`tests/lab/perf-lagen.sh [--lagen a,b] [--seconds N] [--ignore-gate]`)
- Regel: nie die Spielkonsole (`lab.sh cmd`) aus einem Messskript benutzen; sie bleibt nach Befehlen, die ein Menü öffnen, offen, und jede spätere Taste landet in ihrer Eingabezeile. Es gibt dafür `mp_lab_clock_jump`, `mp_lab_shop`, `mp_lab_mine_enter`, `mp_lab_monster`, `mp_lab_god`, `mp_lab_goto_name`, `mp_lab_at`, `mp_lab_find_field`, `mp_lab_tool_cycle`, `mp_lab_ver` (MpLab.gml). Und: `mp_lab_clock_stop true <Sekunden>` setzt die Uhr hart und zerstört die Tageszeit des Labors (das Labor lief danach mit Uhr über 26 h); `perf-lagen.sh` stoppt die Uhren nur und springt mit `mp_lab_clock_jump` (nur vorwärts).
- Misst bei b (Joinerin, K3) und a: Tick-Mittel, 99. Perzentil (aus der Zählung `tick_hist` des Mods, Stufen zu 100 µs), Tick-Maximum, Bild-Maximum, drei teuerste Jobs (`mp_lab_prof`; die Behälter `t_tick`, `read_state`, `write_state`, `scan_grid`, `t_progress`, `t_world`, `t_marriage` stehen in einer eigenen Spalte), dazu Last, verfügbaren Speicher, Auslagerung. Bricht ab (Exit 3), wenn die Auslagerung über null liegt oder mehr als zwei weitere Labore aktiv sind: Spielprozesse anderer Labore (Linux über `XDG_DATA_HOME`, Wine/Proton über Präfix oder je Prozess), die Windows-VM (qemu), Fuzz- oder TSan-Läufe. `PERF_MAX_SWAP_KB` und `PERF_MAX_OTHER_LABS` dürfen nur senken; höhere Werte machen den Lauf "NICHT VERGLEICHBAR". Auslagerung während der Lagen (Seiten ausgelagert oder Swap am Lagenende über null) macht ihn ebenfalls "NICHT VERGLEICHBAR".
- Aufbau-Prüfung je Lage (Sollwerte im Skript: `PLACE_`, `PAUSE_`, `MINOK_`): Ort am Ende (`mp_lab_at`), Pause (laufend, offen, egal) und wirksame Aktionen (werkzeug: Ernten, mindestens die halbe Sekundenzahl der Lage, wenigstens 10, nach einem Vorlauf, der das Feld mit mindestens 20 Pflanzen besät (mit 0,4 s Pause je Kachel: dichter säen nur 3 von 8 Aufrufen); mine: Fledermäuse; speichern: Stände; beitritt: wieder Joinerin und `adopted`; tageswechsel: Spielzeit über 18 Stunden weiter, Uhr am Vormittag). Weicht eine Lage ab, steht sie mit Befund im Bericht, der Lauf heißt "UNGÜLTIG" und endet mit Exit 4; fehlende Daten, ein Aufbau-Fehler oder ein stummer Agent zählen genauso. Offene Lagen (fest) stehen als "unvollständig" im Kopf.
- Lagen: hof, stadt (Uhr 11 bis 14 Uhr, Dorfbewohner-Sync bei a und b an, b mitten in der Stadt, kleines Rechteck; der Südrand führt zum Hof zurück, im Nordosten liegt ein Szenenauslöser), werkzeug (b steht, wo die meisten Kacheln hackbar sind; je Kachel Gießen, Reifen, Ernten, Säen im Kreis, damit jeder Durchgang den Zustand ändert), menue (30 s), laden (`mp_lab_shop hayden`), szene (SW9), wasser (Näherung: Strand), mine (Näherung: Mine, alle 6 s eine Fledermaus, Laufen, unverwundbar), fest (offen: kein Festtag-Aufbau im Labor bekannt), tageswechsel (Host springt mit `mp_lab_clock_jump 25 58`, mindestens 90 s Fenster), beitritt (Rolle off und join), speichern (`mp_lab_save_here`, legt je Aufruf einen Stand an; Labor danach zurückspielen).
- E21: "kein Tick über 8 ms" gilt nicht für tageswechsel und beitritt (Plan: außerhalb von Laden und Tageswechsel; "Laden" als Weltkopie laden gelesen, Annahme).
- Bericht: `tests/lab/runs/<datum>-perf.md` (ein zweiter Lauf am selben Tag bekommt `-2`). K3 rot = Mittel bei b über 2 ms (Exit 1); p99 unter 4 ms und Maximum unter 8 ms stehen als E21 daneben.

## Regeln des Hosts (S51 Paket B1; Zweig v6/s51-lobby, Labor 3, Port 7780, Lauf 08.12.2026)
Hilfen (MMAPI): `mp_lab_lobby` (Regeln hier, eigene und kopierte, Automat, gesendeter Block, Block des Partners roh und gelesen), `mp_lab_lobby_do rule <Schlüssel> <Wert>` (Host: wie die Zeile im Co-op-Reiter), `noblock true|state|false` (Verhalten eines älteren Hosts: true ohne Block und ohne Regeln im Kopf der Weltkopie, state nur ohne Block im Zustand), `fake <json>` (feindlicher Block, `"@big"` = 8192 Zeichen), `clear`; `mp_lab_scene_rule on|off` setzt jetzt die Regel des Hosts (nur als Host), ohne Argument liest es. Lauf: `tests/lab/runs/2026-12-08-s51.md`, Fotos `docs/v6/s51/`.

### LS1 Regel des Hosts gilt bei beiden
- Schritte: Konfig von b: `npc_sync3` und `scene_solo` auf false; a: beide an; Sitzung starten. `mp_lab_lobby` auf b; Co-op-Reiter von b ansehen und die gesperrten Zeilen antippen.
- Erwartet: bei b gelten an (`rule`, `scene_rule`), die Zeilen zeigen den Haken des Hosts (gesperrt, Hinweis „Only the host can change these.“), ein Tippen ändert nichts, b's eigene Konfig bleibt false.
- Ergebnis 08.12.2026: rot auf `dd7b378` (a stellt `scene_solo` aus, b liest weiter an; LS2 ebenso), grün mit dem Zweig: b `rule` an, `scene_rule` an, `own` false, Konfigdatei von b unverändert; Tippen auf die gesperrten Zeilen ändert nichts (`ls1-*`).

### LS2 Host ändert eine Regel in der Sitzung
- Schritte: `mp_lab_lobby_do rule scene_solo|npc <Wert>` auf a (und einmal ein echtes Tippen auf die Zeile), danach b lesen, so schnell der Agent geht.
- Erwartet: b hat den Wert und `seen` = `seq` des Hosts binnen eines Zustandstakts (unter 1 s).
- Ergebnis 08.12.2026: grün. Vier Umschaltungen (je `scene_solo` und `npc`, aus und an): schon die erste Messung von b nach dem Aufruf zeigte den Wert, 0,12 bis 0,22 s nach der Rückkehr des Aufrufs bei a; `seen` stieg um 1 je Änderung. Echtes Tippen auf „Allow Play alone“ bei a: Konfig geschrieben, b folgt.

### LS3 Älterer Host ohne Block
- Schritte: `mp_lab_lobby_do noblock true` auf a, b Rolle aus und wieder join.
- Erwartet: b Automat `legacy`, Regeln wie ohne Block (`scene_solo` aus, Dorfbewohner folgen `nsy`), keine Fehlerzeile, keine Regeln im Kopf der Weltkopie.
- Ergebnis 08.12.2026: grün (`st` legacy, `copy` = Vorgaben, `npc_enabled` an wegen `nsy`, `scene_rule` aus, kein „rules from the world copy“). Wechselt der Host mitten in der Sitzung auf „kein Block“, bleibt b in `seek` und hat die Vorgaben (gewollt, die `sid`-Bindung öffnet sich nicht).

- Nachlauf 08.12.2026 (Review-Befund: Anzeige): Host ohne Block (`noblock true`) und `mp_lab_npc_off` bei a: Joinerin `copy` leer (keine Regeln gelesen), Zeile „Sync villagers“ ohne Haken wie ihr Sync (`npc_enabled` aus), keine „Paused“-Notiz, nur „New: only the host can change this.“ (`ls3-legacy-host-sync-row-b.png`). Vorher zeigte sie Haken und „Paused“.

### LS4 Feindlicher Block
- Schritte: `mp_lab_lobby_do fake <json>` auf a mit unbekanntem Schlüssel, falschen Typen, `null`, 8192 Zeichen in Regel, `kick`, `rdy`, Zusatzfeld; `sid` und `seq` als `"@@nan$$"`, `"@@infinity$$"`, `"@i64@1$i64$"`, `-5`.
- Erwartet: b übernimmt nur Gültiges, Rest Vorgabe, keine Fehlerzeile, ihr eigener Block bleibt gültig.
- Ergebnis 08.12.2026: grün. Unbekannter Schlüssel fällt weg, falsche Typen und `null` werden Vorgabe, `kick` über 32 Zeichen leer, `rdy` Text = false. Die Texte bleiben beim Lesen Texte (die Engine wandelt sie nicht zurück): als `sid` ist der Block unlesbar (b `seek`, Vorgaben, schreibt keinen Block mehr), als `seq` wird 0 gelesen und b schreibt `seen` 0. Nie ein bereiter Zustand, keine neue Fehlerzeile bei b. `1e999` ließ sich im Labor nicht erzeugen (der Helfer `json_parse` bricht ab, „number out of range“, Fehler beim Aufrufer a); dafür gilt nur der Offline-Test von `mt_lobby_int`.

### LS5 Wiederbeitritt nach geänderter Regel
- Schritte: b Rolle aus, a stellt `npc` aus (und `scene_solo` an), b join.
- Erwartet: b hat den neuen Wert nach dem Beitritt, auch aus der Weltkopie (Kopf trägt `rules` und `sid`).
- Ergebnis 08.12.2026: grün. b: `npc` false, `scene_solo` true; Log b „rules from the world copy: npc=false scene_solo=true“ (beide Werte weichen von den Vorgaben ab) beim Anwenden der Weltkopie. Die Kopie wartete, bis ein offenes Fenster („I overslept…“) zu war.

### LS6 Solo ohne Rolle unverändert
- Schritte: b Rolle aus, 12 s beobachten.
- Erwartet: kein Block (`block` leer, Automat leer), `out.json` wird nicht geschrieben, Regeln = eigene Konfiguration.
- Ergebnis 08.12.2026: grün für diese Teile (Änderungszeit von `out.json` blieb stehen). Nicht gelaufen: ein ganzer Spieltag solo mit Zeitmessung gegen den alten Stand.

### LS7 Regel `scene_solo` vom Host („Play alone“, Pflichtpunkt B1)
- Schritte: b wartet am Auslöser von `repair_the_bridge_pt_2` (a auf der Farm, b im Haus), a stellt `scene_solo` aus, 28 s warten; dann an, 21 s warten, Rechts, Rechts, Rechts, E.
- Erwartet: aus: kein Fenster bei b; an: Fenster, „Play alone“ spielt die Szene nur bei b (a 0 Läufe, b 1), `seen` auf beiden.
- Ergebnis 08.12.2026: grün (`b1-*`, `sw2b-*`). Dazu ST1 (a wartet, b kommt): Szene auf beiden einmal, Logs „starts on both“ und „started with the partner“ je einmal. Hinweis: Fokus im Fenster: das erste Rechts fokussiert nichts sichtbar, „Keep waiting“ nach dem zweiten, „Play alone“ nach dem dritten; sechs `e` im Haus von b lösen das Bett aus (Fenster „Save your progress?“, mit Esc zu).

### LS8 Schalter „Sync villagers“ (Rückfall Dorfbewohner-Sync)
- Schritte: Regel `npc` aus und an über den Host; `mp_lab_npc_off` bei a (Selbstabschaltung); Co-op-Reiter von b.
- Erwartet: bei beiden `enabled` und `live` folgen; nach `mp_lab_npc_off` bleibt die Regel an, b `npc_enabled` aus, ihre Zeile zeigt „Paused: the host's villager sync has stopped.“
- Ergebnis 08.12.2026: grün (`ls-joiner-coop-tab-paused.png`).
### LS9 Joinerin ohne Host: letzte Regeln bleiben, ohne Block die Vorgaben
- Schritte: b verbunden, Regeln des Hosts an; Relay von a per PID beenden (Host weg), 8 s; dann b Rolle aus und join, solange a weg ist.
- Erwartet: Host weg mitten in der Sitzung: b behält die Regeln seines letzten Blocks (`rule`, `scene_rule` an, „Play alone“ bleibt möglich). Neuer Beitritt ohne Host (kein Block je gelesen): `copy` leer, Vorgaben, `scene_rule` aus. Beides ist die Regel aus `docs/PLAN-LOBBY.md` 4.2; offline: `tests/gml/lobbyrun.test.js`.
- Ergebnis 08.12.2026 (Labor 3, zwei echte Spiele): grün. Host weg: `partner_read` leer, `rule` und `scene_rule` bleiben an, `copy` = Regeln des Hosts. Rolle aus/join ohne Host: Automat `seek`, `copy` leer, `scene_rule` aus.
- Nachlauf 08.12.2026 (LS1, LS2, LS4, LS5, LS8 auf dem Stand nach dem Review): grün. LS1 mit eigener Konfig von b beide Regeln aus, Host an: `rule` und `scene_rule` an. LS2 Wert bei der ersten Messung da, `seen` 3 = `seq` 3. LS4 vier feindliche Blöcke (Typen, `@big`, `"@@nan$$"`/`"@@infinity$$"`, `seq` -5, Liste als Regeln): nur Gültiges übernommen, keine neue Fehlerzeile bei b. LS5: Weltkopie nach `mp_lab_resync` angenommen, Log „rules from the world copy: npc=true scene_solo=true“, `sid` passt (Fenster „I overslept…“ vorher mit e schließen). LS8: Haken an, Notiz „Paused: the host's villager sync has stopped.“ (`ls8-joiner-coop-tab-paused-final.png`). I9 (teilweise): Beitritt über Rolle und Relay, Weltkopie einmal, Menü, Szene `repair_the_bridge_pt_2` auf beiden je einmal („starts on both“), keine ERROR-Zeile in beiden Logs. Kosten (Mittelwert in Mikrosekunden, 40 s, Labor 3, ein Lauf je Stand, release/1.0 `0ee298c` gegen Zweig): a `read_state` 100 gegen 103, `write_state` 119 gegen 144; b `read_state` 139 gegen 187, `write_state` 108 gegen 124, `t_tick` 297 gegen 349 (a: 387 gegen 361). Bei 20 Takten je Sekunde unter 0,1 Prozent eines Bildes, im Rauschen der Einzelläufe; keine Zwischenspeicherung gebaut.

## Kanal auf dem Titel (S51 Paket B2; Zweig v6/s51-b2-titelkanal, Labor 4, Port 7781, Lauf 08.12.2026)
Der Titel hat keinen MMAPI-Debug-Agenten (er steppt im Spiel). Die Laborhelfer für den Titel laufen deshalb über eine Datei: `lab_title.json` im `momi_mp`-Ordner, einmal je Sekunde vom Titel-Takt gelesen, Antwort in `lab_title_out.json` (`op`: `title host|join|off`, `noblock <bool>`, `role join`, `dump`); Aufruf `s51b2-t.sh <a|b> <op> [a]` im Laborordner. In der Welt: `mp_lab_lobby_do title|nofilter` und `mp_lab_lobby` (neu: `title_peer`, `has_partner`, `partner_title`, `gates` mit `day_end`, `bed`, `connected`, `ghosts`, `errs`). Lauf: `tests/lab/runs/2026-12-08-s51-b2.md`, Fotos `docs/v6/s51-b2/`.

### LB8 Joinerin sitzt auf dem Titel, der Host in der Welt schläft
- Schritte: a Continue und Host, b Rolle join, Relay, bleibt auf dem Titel; `title join` bei b. a: `nofilter true` (Stand vor dem Filter), dann `nofilter false`. Danach in der Welt `clock jump 25 55`, im Bett schlafen, Tageswechsel.
- Erwartet: `global.mp_partner` bei a bleibt leer, Tagesende und Bett frei, kein Geist, keine Fehlerzeile.
- Ergebnis 08.12.2026: rot mit `nofilter` (Stand von vor B2): `has_partner` true (Titel-Zustand von b), `connected` true, `day_end` false, `bed` false, drei Fehlerzeilen „progress ghost failed: no such field location_id“. Grün mit Filter: `has_partner` false, `title_peer` gefüllt, `day_end` true, `bed` true, `connected` false, `errs` leer. Echter Tageswechsel bei a mit b etwa fünf Minuten auf dem Titel: das Bett zeigt das Fenster des Spiels „Go to sleep?“ (nicht das „Waiting“ des Mods, `lb8-host-bed-vanilla-popup-joiner-on-title.png`), Schlafen, `cal` 2073600 auf 2160000 in 12 s, kein Warten. Szenen-Warten nur mittelbar: Es hängt an `global.mp_partner`, das leer ist (keine echte Szene gelaufen).

### LB7 Gemischte Versionen
- Schritte: (1) a `noblock true` vor dem Relay (alter Host: kein Block, kein `sid` im Kopf), b `title join`. (2) a neu, b `noblock true` und `title join` (alte Joinerin).
- Erwartet: wie PLAN-LOBBY 1.5, keine Fehlerzeile.
- Ergebnis 08.12.2026: grün. (1) b bleibt `seek` (nach dem Nachlauf B2: `legacy`, sobald sie den Zustand des Hosts ohne Block liest), `out.json` entsteht nicht, bei a `has_partner` false, `title_peer` leer, `errs` leer. (2) b schreibt nichts, a ebenso unberührt. Ein alter Partner in der Welt kann den Titel-Zustand nicht sehen (nur ein neuer Host bekommt einen); was geschähe, zeigt das rote LB8.

### TT1 Titel gegen Titel (Nachlauf B2)
- Schritte: beide Spiele auf dem Titel, a `role host` und `title host`, b `role join` und `title join` (`lab_title.json`), Relays an.
- Erwartet: b liest den Block von a und geht von `seek` nach `gather`; a geht von `alone` nach `gather` (`here`).
- Ergebnis 08.12.2026 (Labor 5): rot mit dem Relay von vorher (a `alone`, b `seek`, nach 12 s unverändert, `remote.json` von b leer); grün mit der Änderung in `RelayHost.PushToAll`: a `gather` mit `here`, b `gather` (`sid` des Hosts), `out.json` von b 123 Byte, `remote.json` von b mit dem Titel-Block des Hosts, nach 14 s.

### LB7c Alte Joinerin in der Welt, neuer Host auf dem Titel (Nachlauf B2)
- Schritte: b in der Welt mit `noblock true` und `nofilter true` (Stand von vorher), a Titel-Lobby, Relays an.
- Erwartet: b zählt a nicht als Partner (Bett und Tagesende frei), keine Fehlerzeilen ohne Ende.
- Ergebnis 08.12.2026 (Labor 5): rot mit dem Mod von `458b834`: `has_partner` wahr, `partner_title` wahr, Bett und Tagesende gesperrt, 687 Fehlerzeilen „progress ghost“ nach 25 s und weiter steigend. Grün mit `mt_lobby_peer_is_old`: a schreibt vier Zustände, bevor der erste Zustand von b gelesen ist, dann nichts mehr; b sieht a bis zur Stale-Zeit (15 s), 302 Fehlerzeilen, danach `has_partner` falsch, Bett und Tagesende frei, die Zahl steigt nicht mehr. Grenze: bis zu 15 s Sicht, ein Rückruf ist über das Relay nicht möglich.

### TK1 Der Gruß (Fund B2)
- Schritte: neuer Host in der Welt, b auf dem Titel mit `title join`, Relay verbunden, b hat noch nie geschrieben.
- Erwartet: b liest den Block des Hosts und wechselt von `seek` nach `run`.
- Ergebnis 08.12.2026: grün. b `seek` → `run`, `sid` = die des Hosts, `seen` = `seq`; `out.json` von b 124 bis 140 Byte (`ti`, `lb`), 20 ms für das Lesen des Kopfes der Kopie (1,1 MB), einmal je Kopie. Ohne den Gruß wäre es nie passiert: das Relay des Hosts schickt Zustände nur an eine Sitzung, die schon einen gesendet hat (Messung: `remote.json` von b blieb bei der Datei vom Vortag).

### Rückfall B2 (Labor 4, beide Spiele in der Welt, Konfig von b: beide Regeln aus)
- LS1 grün (b `rule` an, `own` aus, `copy` vom Host). LS2 grün (vier Umschaltungen, jedes Mal bei der ersten Messung nach 1 s `seen` = `seq`). LS7 grün (Regel aus: 30 s ohne Fenster; an: Fenster; „Play alone“: `solo` bei b, Szene `repair_the_bridge_pt_2` nur bei b: „Running mist scene“ b 1, a 0, `seen` und `fact` 1 auf beiden). Rauchtest I9: Beitritt über Rolle und Relay (nicht über die Titel-Knöpfe), Weltkopie angenommen (zweimal; auf `bbff798` ohne B2 ebenso, Stand des Labors einen Tag zurück), Laufen (`tx` 100 → 118), Menü, eine Szene, keine neue ERROR-Zeile (nur `steam.rs:46`), kein `[MT] progress`.

Review B2 (08.12.2026): `lab_title.json` wird nur gelesen, wenn `debug_enabled` im Spiel gesetzt ist (offline `tests/gml/labtitle.test.js`: ohne Schalter weder lesen noch ausführen noch löschen; mit Schalter wird die Datei vor dem Parsen gelöscht). Im Spiel ohne Schalter nicht gefahren und im Labor nicht fahrbar: das Labor steuert über den Debug-Agenten, der denselben Schalter braucht (`tools/lab.sh start` setzt `debug_enabled`); belegt nur offline und durch den Code.

## S15 Windows-VM: Setup, Prüfen, Reparieren, Rückbau (Stand 08.12.2026)

Alle Fälle: **nicht gelaufen, VM** (Windows-VM belegt, Skripte `Setup.ps1`, `Setup-Shim.ps1`, „Koop reparieren“ und `Update-Einbauen.bat` noch nicht angepasst). Vorgabe für den Lauf: frische VM-Sicherung, Spiel einmal gestartet, Spiel geschlossen. Abnahme je Fall: spielbarer Zustand (Koop, oder solo mit klarem Hinweis), nie ein Spiel, das nicht startet. Linux-Gegenstück: `tests/tools/test_setup_linux.sh` (grün).

### W1 Install
- Schritte: `Setup.bat` im entpackten Paket. Danach Spiel starten, Koop-Menü öffnen.
- Erwartet: Original-DLL als `steam_api64_orig.dll` gesichert, Proxy und Netzteil liegen da, altes Relay aus dem Autostart genommen (Datei bleibt, Tor E3), Importprüfung der EXE gegen `native/expected-imports.txt` grün, `shim_state` der laufenden pid zeigt `net=up`.
- Ergebnis: nicht gelaufen, VM.

### W2 Install wiederholt
- Schritte: `Setup.bat` ein zweites Mal.
- Erwartet: keine Änderung an Dateien, Original nicht ein zweites Mal „gesichert“ (Proxy nicht als Original).
- Ergebnis: nicht gelaufen, VM.

### W3 Check
- Schritte: `Setup-Shim.ps1 -Action Check` bei heilem Einbau, dann nach Löschen des Proxys.
- Erwartet: heil: „in Ordnung“, Ausgang 0; Proxy fehlt: klare Meldung mit „Koop reparieren“, Ausgang ungleich 0, Spiel startet solo.
- Ergebnis: nicht gelaufen, VM.

### W4 Repair („Koop reparieren“, `-Action Check -Repair`)
- Schritte: „Dateien überprüfen“ in Steam (legt die Original-DLL zurück), Spiel starten (solo, Hinweis aus dem Mod), „Koop reparieren“ doppelklicken, Spiel starten.
- Erwartet: Hinweis „Der Koop-Teil fehlt …“ im Mod; nach der Reparatur Proxy wieder da, `net=up`, Koop geht. Ohne `steam_api64_orig.dll` aber mit bekanntem Original: Reparatur baut aus dem Original neu.
- Ergebnis: nicht gelaufen, VM.

### W5 Uninstall
- Schritte: `Uninstall.bat`; danach Dateivergleich mit dem Stand vor W1.
- Erwartet: Original-DLL zurück (SHA gleich `known-originals.txt`), Proxy, `net\`, `.mpold` und Marker weg; Spiel startet solo. Notweg ohne Skript: „Dateien überprüfen“.
- Ergebnis: nicht gelaufen, VM.

### W6 Smart App Control 0 (aus)
- Schritte: Registrierungswert `VerifiedAndReputablePolicyState` = 0 nachstellen, W1.
- Erwartet: Install ohne Rückfrage.
- Ergebnis: nicht gelaufen, VM.

### W7 Smart App Control 1 (Erzwingen)
- Schritte: Wert = 1 nachstellen, W1.
- Erwartet: Install bricht vor jeder Änderung ab, Meldung: Koop braucht hier eine signierte DLL; Spiel unverändert, startet solo. Danach hängt Tor E3 (Zertifikat oder Relay) an S55.
- Ergebnis: nicht gelaufen, VM.

### W8 Smart App Control 2 (Auswertung)
- Schritte: Wert = 2 nachstellen, W1, einmal „Nein“, einmal „Ja“.
- Erwartet: Rückfrage mit Hinweis, dass Windows später von selbst auf Erzwingen wechseln kann und das Spiel dann nicht startet. Nein: nichts verändert. Ja: Install wie W1.
- Ergebnis: nicht gelaufen, VM.

### W9 Quarantäne nachgestellt
- Schritte: W1; nach dem Kopieren innerhalb von 10 s die Proxy-DLL löschen (wie Defender), ebenso einmal das Netzteil.
- Erwartet: Nachprüfung nach 10 s findet die Lücke, legt das Original zurück, meldet verständlich (Defender, Ausnahme eintragen oder solo spielen); Spiel startet solo.
- Ergebnis: nicht gelaufen, VM.

### W10 Spiel-Update und Update-Einbauen.bat
- Schritte: unbekannte `steam_api64.dll` (SHA nicht in der Liste) unterlegen, W1; dann `Update-Einbauen.bat` mit einem neuen Paket.
- Erwartet: Setup weigert sich, nennt die SHA zum Weitergeben, ändert nichts. Update-Einbauen.bat baut das neue Paket ein und lässt Spielstände unberührt.
- Ergebnis: nicht gelaufen, VM.

### W11 steam_api64_orig.dll verändert
- Schritte: nach W1 die gesicherte `steam_api64_orig.dll` ändern; dann Check, Koop reparieren, Uninstall.
- Erwartet: Zustand BROKEN; Check meldet es; Reparatur und Uninstall brechen mit klarem Satz ab und überschreiben das Original nicht.
- Ergebnis: nicht gelaufen, VM.

### W12 Koop reparieren bei Smart App Control 1
- Schritte: W1 bei Wert 0, dann Wert = 1 nachstellen, Koop reparieren.
- Erwartet: Der Wert wird vor dem Einbau neu gelesen; Reparatur bricht vor jeder Änderung ab wie W7.
- Ergebnis: nicht gelaufen, VM.

### W13 Spiel-EXE mit geänderten Importen
- Schritte: EXE mit abweichender Importliste unterlegen (Plan 6.1), W1.
- Erwartet: Setup bricht vor jeder Änderung ab, Spiel unverändert.
- Ergebnis: nicht gelaufen, VM.

## Ladeteil Linux im Labor (S09 Rest; Zweig v6/s09-lab, Labor 4, Port 7781)

Skript: `tests/lab/ld1.sh [Läufe]` mit der Laborumgebung (`labguard.sh` prüft sie), nur Instanz a, kein Relay. Vorher das Labor sichern, danach zurückspielen (das Skript lässt die Testattrappe `mpnet-empty1.so` mit `net/current` aktiv im Labor liegen) und den Mod des Baums einbauen (`tools/deploy.sh`), dazu `make -C native/shim-spike libmpshim.so libmpshim_labfake.so libmpnet_empty.so`. Das Skript legt das leere Netzteil als `momi_mp/net/mpnet-empty1.so` mit `net/current` ab, startet über `tools/lab.sh` mit `MISTRIA_LAB_SHIM` und `MISTRIA_LAB_FAKE_STEAM=1` und beendet das Spiel nur über die eine Spiel-PID (aus `/proc`, über `XDG_DATA_HOME` des Labors bestimmt). Bericht: `$MISTRIA_LAB/ld1/report.md`.

### LD1: 20 Starts und Enden mit Ladeteil und leerem Netzteil
- Schritte: 20-mal: Start, warten bis zum Titel (`Main Theme` in `log.txt`), `shim_state` und Marker `net.running` lesen, Foto, SIGTERM an die Spiel-PID, Zeit bis zum Prozessende messen.
- Erwartet: 20 von 20: `shim_state` nennt die eigene PID und `net=up netv=empty1`, der Marker liegt während des Laufs und ist nach dem Ende weg, `fakenet.log` hat je Lauf ein `start` und ein `stop`, das Spiel ist höchstens 5 s nach dem Signal weg (Hängen = über 15 s), `net/last_good` nennt `empty1`, keine neue ERROR-Zeile in `log.txt` und im Modprotokoll, keine Fehlerzeile in `shim.log`, `quit request given` im `log.txt` und kein Core-Dump der Spiel-PID (`coredumpctl`).
- Ergebnis 08.12.2026: grün, 20 von 20 (dritte Serie mit Absturzprüfung nach den Reviews: Prozessende 275 bis 465 ms nach SIGTERM, Median 327 ms, Titel nach 9 bis 11 s; die zweite Serie war ebenfalls 20 von 20 mit 277 bis 372 ms, die erste prüfte das Modprotokoll nicht wirksam). Gegenproben rot, je ein Lauf: SIGABRT an die Spiel-PID -> `kein-Quit Absturz`; ERROR-Zeile in `log.txt` und Fehlerzeile im Modprotokoll -> `Fehlerzeilen`; `SLOW_MS=1` -> `langsam`; `HANG_MS=100` -> `HAENGT`; mit `ld1.sh --ld2`: Netzteil-Datei für die Gruppe schreibbar -> `net=load_failed`, alle vier Läufe rot. Bericht `tests/lab/runs/2026-12-08-s09-lab.md`.

### LD2: Zwei frühe Abbrüche in Folge schalten auf inactive, danach Rückweg
- Schritte: nach LD1 zweimal Start bis zum Titel und SIGKILL an die Spiel-PID (kein `Shutdown`), dritter Start, dann `make -C native/shim-spike shim-reset` mit dem `XDG_DATA_HOME` des Labors, vierter Start, SIGTERM.
- Erwartet: Start 1 und 2 `net=up`, Marker bleibt mit Treffer 0, dann 1; Start 3 `net=inactive`, das Spiel kommt solo bis zum Titel, kein `start` in `fakenet.log`; nach `shim-reset` ist der Marker weg und Start 4 meldet `net=up`, Ende sauber.
- Ergebnis 08.12.2026: grün (dreimal gelaufen, zuletzt mit Absturzprüfung). Fund daneben: `tools/lab.sh stop` beendet gamescope, nicht das Spiel; das Spiel ist erst nach 5,1 s weg, ohne `Shutdown`, der Marker bleibt. Zwei solche Enden unter 120 s schalten den dritten Start auf `inactive`; im Labor deshalb SIGTERM an die Spiel-PID oder den Marker des Labors löschen: `rm -f "$MISTRIA_LAB/a/data/FieldsOfMistria/momi_mp/net.running"` (für S17/S18). `make shim-reset` nur mit gesetztem `XDG_DATA_HOME` des Labors: ohne die Variable meint es den Ordner des echten Spiels.

## Herz-Szenen mit Holen der Partnerin: Stresslauf vor S27 (Spur s27a; Auflage der Gegenprüfung zu Tor E15; Labor 4, Port 7781)

Hintergrund: Nach E15 (b) wird die Partnerin bei jeder Herz-Szene per Teleport in einen Raum mit Dorfbewohnern im Szenen-Zustand geholt; Raumwechsel waren die Absturzstelle des Dorfbewohner-Syncs (`mistria-npcsync-full`), und der Szenen-Teleport (`MpSceneTp.gml`) lief für Herz-Szenen bisher nur mit Laborauslösern. Hier läuft er mit den echten Herz-Szenen (Quest-Bereich-Auslöser des Spiels, `mist run` nie).
Ablauf je Wiederholung (Skript `tests/lab/hh.py`): Herz-Stufe mit der Konsole `npc set_heart_level <npc> <stufe>`, Quest der Stufe mit `quest start <quest>` (der Brief-Weg über den Brief des Spiels ist derselbe Quest-Bereich-Auslöser; die Quest-Anforderungen der Vorgänger überspringt die Konsole), Szene und Quest beider Seiten zurücksetzen (`mp_lab_unsee`, `mp_lab_qreset`), beide Spiele verbunden, Dorfbewohner-Sync an. Der Auslöser ist der Eintritt der Wartenden in den Quest-Bereich (`goto <raum>`); die Partnerin steht je Fall woanders. Ende der Wiederholung: beide Spiele leben, Szene zu Ende (`sc` leer auf beiden), `seen` und Fakt je nach Fall, Zähler „Running mist scene“ je Seite, Logs beider Seiten ohne neue ERROR-, Absturz- oder Hängerzeile, kein Warten über 60 s ohne Fenster oder Hinweis.
Bewohner und Quests (aus `fiddle/letters.toml`, `fiddle/quests/heart_quests.toml`): Stufe 2: `hayden` (`a_get_together`, `haydens_house`), `celine` (`the_unusual_seed`, `celines_room`), `reina` (`pie_in_the_sky`, `inn`). Stufe 4: `adeline` (`a_rewarding_choice`, `adelines_office`), `celine` (`water_and_soil`, `celines_room`), `reina` (`shopping_buddy`, `general_store_store`). Stufe 6: `celine` (`a_change_of_greenery`, `celines_room`), `reina` (`farm_fresh_sous_chef`, `inn`), `hayden` (`real_fine_day`, `general_store_store`).
Gemessen je Wiederholung (vorher und nach der Szene, beide Seiten): Herzpunkte des Bewohners, Gold, Ansehen, Beutel, `seen` und Quest erledigt, dazu die Zähler `ok`, `fails`, `adoptions`, `resets`, `walked_out` aus `mp_lab_npc_stats`. `fails` darf nicht steigen (sonst rot), die Quest muss bei jeder, die die Szene sehen soll, erledigt sein (sonst rot). `ok` ist ein reines Host-Flag (`mp_npc_host_tick`, `MpNpc.gml`): auf der Joinerin steht es immer auf falsch.
**Nach S27 (Tor E15 b) ändern sich die Erwartungen aller HH-Fälle:** Szene und Holen bleiben gemeinsam (je Seite 1 Lauf, außer „Play alone“), aber `seen`, Quest erledigt und Herzpunkte ändern sich nur bei der Auslösenden (der Wartenden), bei der Partnerin bleiben sie unverändert. Lauf dafür: `HH_RULE=s27 tests/lab/hh.py <Fall>`; ohne die Variable gilt die Regel von heute (beide Seiten gleich). Wer „Auslösende“ ist, legt S27 fest; `hh.py` nimmt die Wartende.
Je Fall 5 Wiederholungen, die Bewohner reihum (1, 2, 3, 1, 2). Ein Fall ist rot, bis jede Wiederholung ein Ergebnis hat; Absturz, Hänger und Fehlstart sind rote Fälle mit Log-Auszug im Laufbericht `tests/lab/runs/2026-12-08-s27a.md`.

### HH1a Stufe 2, a löst aus, Partnerin auf dem Hof, Angebot angenommen
- Schritte: b auf dem Hof, a betritt den Quest-Bereich; 6 s warten, bei b „Go there“ (E).
- Erwartet: a Hinweis „Waiting for…“ und läuft frei, b bekommt das Fenster, steht nach „Go there“ frei neben a (nicht im Ausgang), Szene startet auf beiden einmal, beide Spiele leben, keine neue ERROR-Zeile.
- Ergebnis 08./09.12.2026: 5 von 5 grün (Labor 4, Stand ea4a4aa, zwei echte Spiele, Dorfbewohner-Sync an; hayden, celine, reina; Angebot nach 3,7 bis 4,8 s, Partnerin im selben Raum, Szene 58 bis 72 s, je Seite 1 Lauf). Bericht `tests/lab/runs/2026-12-08-s27a.md`.

### HH1b Stufe 2, b löst aus, Partnerin (a) auf dem Hof, Angebot angenommen
- Schritte: wie HH1a mit vertauschten Rollen.
- Erwartet: wie HH1a.
- Ergebnis 09.12.2026: 5 von 5 grün (wie HH1a mit b als Wartender; Angebot 4,7 bis 4,9 s, Szene 58 bis 75 s).
- Nachlauf 09.12.2026 mit Messung von Herzpunkten, Gold, Beutel, Sync-Zählern: 3 von 3 grün.

### HH2a Stufe 4, a löst aus, Partnerin auf dem Hof, Angebot angenommen
- Ergebnis 09.12.2026: 5 von 5 grün (adeline, celine, reina; Angebot 3,7 bis 4,9 s, Szene 52 bis 112 s).
- Nachlauf 09.12.2026 (mit Messung): 3 von 3 grün.

### HH2b Stufe 4, b löst aus, Partnerin auf dem Hof, Angebot angenommen
- Ergebnis 09.12.2026: 4 von 5 grün, 1 formal rot: Wiederholung 5 trug eine Zeile des Spiels (`Fish.gml:370`, Angelplatz), keine des Mods; alle anderen Prüfungen jener Wiederholung grün (adeline, celine, reina; Angebot 4,8 s, Szene 54 bis 115 s).
- Nachlauf 09.12.2026 (mit Messung, `Fish.gml:370` bleibt in `BENIGN`, trat nicht auf): 5 von 5 grün, `fails` 0 vor und nach.

### HH3a Stufe 6, a löst aus, Partnerin auf dem Hof, Angebot angenommen
- Ergebnis 09.12.2026: 4 von 5 grün, 1 formal rot: Wiederholung 3 trug dieselbe Spielzeile `Fish.gml:370`; sonst grün (celine, hayden, reina; Angebot 3,6 bis 4,9 s, Szene 141 bis 219 s).
- Nachlauf 09.12.2026 (mit Messung): 5 von 5 grün; Belohnung des Spiels (Kirsch-Cobbler, Honig-Curry) kam bei beiden Seiten je einmal, außer Wdh. 4 (nur a).

### HH3b Stufe 6, b löst aus, Partnerin auf dem Hof, Angebot angenommen
- Ergebnis 09.12.2026: 5 von 5 grün (Angebot 3,7 bis 4,8 s, Szene 139 bis 218 s).
- Nachlauf 09.12.2026 (mit Messung): 3 von 3 grün.

### HH4 Partnerin in der Mine (Stufe 4, Auslöser wechselt a/b)
- Schritte: die Partnerin steht in der Mine (`mp_lab_mine_enter`), die andere betritt den Quest-Bereich; 15 s beobachten.
- Erwartet: Mine ist eigener Raum je Spieler (Plan, Ausnahmenliste): Angebot erscheint nicht oder nur als Hinweis ohne Knopf, kein Teleport aus der Mine, kein Absturz; die Wartende wird nie festgehalten; nach dem Verlassen der Mine durch die Partnerin gilt HH1.
- Ergebnis 09.12.2026: 5 von 5 grün: in der Mine kein Angebot (`tp.shown` falsch, 12 s), die Partnerin wird nie bewegt; nach dem Verlassen der Mine Angebot nach 4,8 s, Annahme, Szene auf beiden. Beim ersten Besuch der Mine hielt das Lehrfenster „Tutorial: The Mines“ das Angebot zurück wie jedes Menü.
- **Nachlauf 09.12.2026: ROT, 6 von 12 grün.** 3 Mal lief die Szene nur bei der Geholten (Wartende über 120 s im Hinweis „Mia is in a cutscene“, danach per Fakt „gesehen“, nie selbst gespielt); 3 Mal kein Angebot in 30 s nach dem Verlassen der Mine (zwei davon vermutlich Lehrfenster). Ohne Mine in keiner von 62 Wiederholungen. Befund für S05/S27 (Live-Code `MpSceneTp.gml`, `MpIntro.gml`), Beleg im Bericht Abschnitt „Nachlauf“, Fotos `docs/v6/s27a/harness2/`.

### HH5 Partnerin im Menü (Stufe 2, Auslöser wechselt a/b)
- Schritte: die Partnerin hat das Inventar offen (Esc), die andere betritt den Quest-Bereich; 12 s beobachten, dann Menü schließen, auf das Fenster warten, „Go there“.
- Erwartet: solange das Menü offen ist kein Fenster (`tp.shown` false), nach dem Schließen nach etwa 6 s das Angebot, Annahme wie HH1; kein Absturz.
- Ergebnis 09.12.2026: 5 von 5 grün: bei offenem Menü kein Fenster (12 s, `tp.shown` falsch), nach dem Schließen Angebot nach 4,8 bis 6,0 s.
- Nachlauf 09.12.2026 (mit Messung): 5 von 5 grün (1 Wiederholung nicht gewertet: Quest einer anderen Stufe war aktiv geblieben).

### HH6 Angebot abgelehnt („Later“), Partnerin geht danach selbst hin (Stufe 6, Auslöser wechselt a/b)
- Schritte: wie HH1, aber Esc statt E; 10 s warten (keine Szene, kein Teleport), dann die Partnerin per `goto <raum>` in den Raum der Wartenden.
- Erwartet: Fenster schließt ohne Sprung, die Szene wartet weiter, nach der Ankunft der Partnerin Start auf beiden einmal.
- Ergebnis 09.12.2026: 5 von 5 grün: „Later“ gab keinen Sprung und keinen Start, die Wartende wartete weiter, nach `goto` der Partnerin Start auf beiden (Szene 140 bis 218 s).
- Nachlauf 09.12.2026 (mit Messung): 3 von 3 grün.

### HH7 „Play alone“ der Wartenden (Stufe 4, Auslöser wechselt a/b)
- Schritte: die Wartende nimmt nach etwa 15 s das Fenster „Play this scene alone?“ mit „Play alone“; die Partnerin bleibt auf dem Hof.
- Erwartet: Szene läuft nur bei der Wartenden (`Running mist scene` dort 1, bei der Partnerin 0), `seen` und Quest erledigt auf beiden, Herzpunkte vor und nach der Szene gelesen (die Szenen dieser Quests buchen heute keine); kein Absturz, die Partnerin wird nicht geholt.
- Ergebnis 09.12.2026: 5 von 5 grün: Fenster „Play alone“ nach 8,4 bis 9,5 s, Szene nur bei der Wartenden (1 Lauf, bei der Partnerin 0), `seen` und Quest auf beiden.
- Nachlauf 09.12.2026 (mit Messung): 4 von 4 grün; Herzpunkte, Gold, Beutel unverändert auf beiden Seiten.

## Eigener Titel und Splash (Zweig v6/s56-titel-rel, S56)
Lauf: `source <Labor>/s56-env.sh; tests/lab/tb.sh <TB1..TB8|all> <label>`; Bilder und `ergebnis.txt` landen in `<Labor>/tb-out/<label>/` (nicht im Repo, die Fotos zeigen Spielgrafik; `TB_OUT` aendert den Ort). Das Skript beurteilt die Bildschirmfotos mit `tests/lab/tb_img.py` (Abstand zu den Grafiken des Mods, 0 = gleich). Im Labor gilt der Schalter nur, wenn `title_art: true` in der Konfiguration steht (fehlt der Schluessel, ist er im Labor aus, damit die festen Klickstellen von `lab.sh` und der Start ohne Splash anderer Spuren nicht kippen).

### TB1 Start zeigt Splash, dann Titel mit Logo (und nur einmal je Start)
- Schritte: Schalter an, Spiel starten, Bilder im Abstand von etwa 0,5 s bis der Titel steht. Danach Klick auf Continue (960, 342; `lab.sh continue` zielt auf den Titel des Spiels, das eigene Logo schiebt die Knoepfe nach unten), Bild aus der Welt (muss kein Titel sein), dort `mp_lab_to_title`.
- Erwartet: Reihenfolge Ladebild, Splash (hoechstens 3 s zu sehen), Titel mit eigenem Hintergrund und Logo (Logo-Abstand <= 40). Zurueck auf dem Titel kein zweiter Splash (TB1b).

### TB2 Taste und Maus beenden den Splash sofort
- Schritte: Splash abwarten, dann Leertaste (Lauf 1), Mausklick (Lauf 2) beziehungsweise Shift links (Lauf 3: der Weg des Mods allein, das Spiel kennt Shift nicht als Ueberspringen).
- Erwartet: Titel nach hoechstens 2 s inklusive Bildaufnahme. Gamepad: nicht im Labor pruefbar (kein Pad); derselbe Weg wie die Taste (`gamepad_check_any`), siehe Plan S46.

### TB3 Schalter aus = Spieltitel
- Schritte: `title_art: false`, Spiel starten.
- Erwartet: kein Splash, Titel des Spiels (weder Splash- noch Mod-Hintergrund erkannt).

### TB3b Schalterzeile in den Einstellungen
- Schritte: Titel, Settings, Reiter Co-op, nach unten scrollen, Haken "Custom title screen" zweimal antippen.
- Erwartet: Zeile mit Hinweis "Splash and artwork. Applies next time the title opens." sichtbar; `title_art` in der Konfiguration wird false, dann wieder true.

### TB4 Co-op-Eintrag und Warteseite bleiben bedienbar
- Schritte: Titel, Klick auf Co-op, Auswahl "Open my farm", Einladungscode eintippen, Warteseite, Esc.
- Erwartet: Auswahlfenster und Warteseite oeffnen sich lesbar ueber dem eigenen Hintergrund, Zurueck zeigt den Titel mit Hintergrund.

### TB5 Ladezeit bis zum Titel
- Schritte: je dreimal Spiel ohne Mod (das unveraenderte Archiv des Spiels), Mod mit Schalter aus, Mod mit Schalter an und Splash sofort per Taste uebersprungen. Marken: "Entering main loop" im Spielprotokoll (Engine geladen) und "Co-op button inserted" im Mod-Protokoll (Titel bedienbar).
- Erwartet (S56-Anteil, Zeile `RESULT TB5-S56`): Schalter an gegen das Mod ohne S56 (`BASEDIR=<Mod ohne S56>`; ohne `BASEDIR` gegen Schalter aus, das erfasst die Atlasseite der Sprites nicht, weil sie bei aus ebenso geladen wird) hoechstens 1 s mehr bei Engine und bei Titel bedienbar, Splash per Taste uebersprungen (ein echter Start ist bis zu 2,5 s Splash laenger, gewollt).
- Planwort (Zeile `PLANWORT TB5`, keine Pass-Fail-Zeile): hoechstens 1 s laenger als ohne Mod. Wegen des Basis-Mods nicht erfuellt; Titel bedienbar ohne Mod nicht gemessen. Der Planbesitzer entscheidet, wie das Kriterium lautet; bis dahin gilt die Abnahme "TB1 bis TB5 gruen" nicht als eingetragen. Messwerte schwanken mit der Last der anderen Labore (Ausreisser ueber 1 s).

### TB6 Ein Spiel-Update bricht den Titelumbau: Spieltitel statt Absturz
- Schritte: Das Mod wird mit umbenanntem Feld `skip_in_progress` (Spiel-Update simuliert) eingespielt, einmal mit dem Stand ohne Schutz (`TB6_OLD`, Standard: der Commit "own title screen and splash") und einmal mit dem aktuellen, Spiel starten.
- Erwartet: alt = rot (Absturzfenster "no such field", Titel nie gebaut); neu = Spieltitel mit Co-op-Knopf, Spiel laeuft, Protokollzeile "the game's title menu changed".

### TB7 Ein Sprite fehlt: Spieltitel statt Fehler
- Schritte: Das Mod wird einmal ohne `spr_mt_title_logo`, einmal ohne `spr_mt_title_bg`, einmal ohne `spr_mt_title_splash` (Datei und Meta) eingespielt (Installer hat sie ausgelassen), Schalter an, Spiel starten.
- Erwartet: Spieltitel mit Co-op-Knopf, Spiel laeuft, kein Fehlerfenster, genau ein Hinweis im Mod-Protokoll ("sprites missing" oder "not used").

### TB8 Titelkanal von S51 B2 mit dem eigenen Titel
- Schritte: Schalter an; hinter dem Splash `dump` an `lab_title.json` (Antwort in `lab_title_out.json`), auf dem Titel `role host`, `title host`, `dump`, `title off`, `role off` (ein Spiel, kein Relay).
- Erwartet: jede Frage wird beantwortet (auch hinter dem Splash), nach `title host` zeigt `dump` den Lobby-Zustand, der Titel bleibt nach jedem Schritt der eigene Titel. Gegenstueck mit zwei Spielen (TT1, LB8) braucht ein Relay und bleibt den S51-Laeufen (B3) vorbehalten.

## Testmatrix und Laufzeug (S37, Zweig v6/s37-matrix)

Werkzeug: `tests/lab/fall.sh <key> <H|J|B|F> [--frisch] [--paket NAME]` (Kern `tests/lab/fall.py`), Serien mit Wiederaufnahme
`tests/lab/paket.sh inventur/<paket>.txt [H J B F]`, Matrix `python3 -I tests/lab/matrix.py` (schreibt `inventur/matrix.csv` und
`inventur/paket-a1.txt` bis `paket-c2.txt` aus der Inventur S36 und `inventur/ergebnis/*.csv`). Offline-Test der Prüfregeln:
`python3 -I tests/lab/test_fall.py`. Grundstand einmal anlegen: `fall.py --grund-sichern` (Saves von a und b nach `$MISTRIA_LAB/s37-grund`).
Konstellationen: H Host löst aus, Joinerin woanders; J umgekehrt; B beide im Raum; F Joinerin getrennt (ihr Relay per PID beendet), tritt danach bei.
Prüfregeln (Code in `fall.py`, je eine Funktion `regel_*`, offline in `test_fall.py`):
- Fehler: keine neue Zeile nach `inv_check.ERROR` (S06: ERROR, FATAL, panicked, Unhandled exception, Traceback, `[MT] … failed:`) in `gs.out`, `log.txt` und `relay.out` beider Seiten. Bekannte Würfe des Originalspiels (`VANILLA`) zählen nur nicht, wenn die Zeile keinen Rahmen aus `mistria_together_multiplayer/` (außer `MpLab.gml`) trägt.
- Tick: keine Meldung `diag tick:` des Mods im Fall (mit seiner Ruhe nach Raumwechsel und neuem Tag, `MpDiag.gml`), deren teuerster Job `MP_DIAG_TICK_MAX_US` (50 ms) erreicht. Meldungen, in denen alle Jobs klein bleiben (MX1 c: Tick 416 ms, jeder Job um 1 ms), sind ein Halt außerhalb der Arbeit des Mods und zählen nicht.
- Warten: jedes Warten zeigt binnen 60 s ab dem Auslösen einen Ausweg (Angebot bei der Partnerin oder „Play alone“).
- Szene je Seite so oft wie die Klasse (gemeinsam und „sieht zu“: 1/1, allein: 1/0). Merker „gesehen“: geteilt, aber bei 2-, 4-, 6-Herz-Szenen und Dates (`_two/_four/_six_hearts`, `_date`) und bei „allein“ nur bei der Auslösenden (E15 b, S27); bei 2-, 4-, 6-Herz-Szenen bleiben die Herzpunkte der Zuschauerin gleich. Bis S27 im Stand ist, sind diese Herz-Szenen deshalb rot (erwartet).
- Quest: Stand beider Seiten gleich, Etappe nicht übersprungen; persönliche Quest bei der Auslösenden erledigt und bei der Partnerin nicht; Gold einmal (gleich der Belohnung, bei `has_gold` Belohnung oder Belohnung minus Bedingung), Ansehen einmal nach dem Tagesende (jede gemeinsame Quest mit Ansehen endet den Tag; Zähler-Quests: halber Zähler, Tageswechsel, Rest, Abgabe, Tageswechsel); Belohnungsgegenstände bei beiden (auch in F nach dem Wiederbeitritt); ein Busch gibt einmal Ertrag.
- F: nach Wiederbeitritt gleicher Stand (persönliche Quest: nur Gold); scheitert der Wiederbeitritt, ist der Fall rot (Fund), nicht Labor.
- Kein neuer Absturzbericht des Mods (`momi_mp/crash_reports`).
Ein Grün heißt: keine Auffälligkeit bei diesen Regeln. Nicht geprüft werden Herzpunkte außer bei 2-, 4-, 6-Herz-Szenen, verbrauchte Gegenstände, Rezept- und Bastelrollen, Tiere, Kosmetik, Fakten außer „gesehen“ und Ansehen bei persönlichen Quests.

Ablauf: Grundstand je Fall frisch geladen; danach `adeline_quest_board` auf beiden als gesehen (sonst startet die Ankunftsszene bei jedem Betreten der Stadt, auch mitten in einem Fall). Konstellation: Auslösende in der Stadt oder im Raum der Szene, Partnerin auf der Farm (H, J) oder im selben Raum (B), auch bei Quests. Raum einer Szene: Ort der Inventur, sonst das Auslöseobjekt `obj_<ort>_*.gml` (Auslösende steht unter seiner Fläche), sonst die Stadt; nie der Ort von Beute oder entfernten Objekten (dort landet nur die Wirkung; `goto water_seal` ließ die Joinerin abstürzen, `enter_dungeon.gml:25`). Wirft der Start oder die Szene „Unexpected NpcId: <x>“ und ist `<x>` ein Wegpunkt aus `walk(…)` der Szene, fehlt dem Raum der Wegpunkt: `offen:Raum` (Laufzeug), kein Fund. Andere Würfe beim Start stehen mit Text im Log; rot, wenn ein Rahmen des Mods (außer `MpLab.gml`) zwischen Wurf und Szenen-Interpreter (`MistRuntime.gml`, `Callable.gml`) liegt oder kein Interpreter-Rahmen da ist, sonst `offen` (das Originalspiel wirft in den Schritten der Szene; `MpIntro.gml:93` reicht `run_scene` nur durch). Dieselbe Regel gilt für bekannte Würfe des Originalspiels in den Logs. Nie per Laborhelfer (Ergebnis `na`): `farm_introduction`, `prologue`, `day_zero`, Szenen der Art `debug` (nur im Durchlauf S41).
Ergebnisse: Spuren committen nur `inventur/ergebnis/<paket>.csv` und `funde/<paket>.md`. `matrix.csv` und `funde.md` erzeugt `python3 -I tests/lab/matrix.py` nach dem Merge in release/1.0 (im Merge-Ablauf unter `r60.lock`); je Zelle gilt das neueste Ergebnis (Spalte `zeit`). In jedem Fund steht der Stand (`+lokal`, wenn `mod/`, `fall.py` oder `paket.sh` nicht committet waren).
Automatisch auslösbar (vorab aus den Spieldaten gezählt, 09.12.2026, obere Grenze): a1 82 %, a2 90 %, a3 97 %, b1 und b2 100 %, b3 66 % (15 von 44: 13 Zähler nach Kategorie, 2 mit mehreren Zeilen; `mp_lab_qc` füllt nur die erste Zeile), b4 0 % (30 Brett-Annahmen, kein Laborhelfer), c1 98 %, c2 98 %. Für b3 und b4 greift das Abbruchkriterium: Frage an den Nutzer zu K6, nicht selbst geändert.

### MX1 Altfehler werden gefunden (Test zuerst)
- Schritte: je ein temporärer Arbeitsbaum mit zurückgeholtem Fehler (`git apply tests/lab/mx1/<a|b|c>-*.patch`, nichts committet), per `tools/deploy.sh` aus diesem Baum ins Labor:
  (a) Gate „seen“ in `mp_scene_gate` aus (Szene doppelt bei der Joinerin, vgl. SD1): `fall.sh s:repair_the_beach_bridge_pt_1 J --frisch`;
  (b) `mp_is_crop_like` nur Feldfrüchte (Beerenbusch doppelt, vgl. BB1): `fall.sh q:request_for_berries_gold B --frisch`;
  (c) Etappe ändert das lebende Quest-Objekt, Prüfung auf veraltetes Objekt aus (vgl. TR1/TR3): `fall.sh q:request_for_berries_gold H --frisch`.
- Erwartet: alter Stand rot mit dem passenden Grund, release/1.0 grün.
- Ergebnis 08.12.2026 (Labor 3, zwei echte Spiele): (a) rot „b: Szene 2-mal gelaufen, erwartet 1“; (b) rot „Busch gab 6 Stueck, erwartet hoechstens 3“
  (a 3, b 3); (c) rot „a: Gold +80, erwartet +40“, „b: Gold +80, erwartet +40“. Auf release/1.0 alle drei grün.
- Wiederholung 09.12.2026 nach den Reviews (Labor 3, Laufzeug 4705d33, Patches `tests/lab/mx1/*.patch`, Ergebniszeilen `tests/lab/mx1/ergebnis-2026-12-09.txt`): (a) rot „b: Szene 2-mal gelaufen, erwartet 1“ (199 s); (b) rot „Busch gab 6 Stueck, erwartet hoechstens 3“, Ernte a 3, b 3 (209 s); (c) rot „a: Gold +80, erwartet +40“, „b: Gold +80, erwartet +40“ (158 s). In (c) meldete die erste Tick-Regel zusätzlich einen Tick von 416 ms, bei dem jeder Job des Mods um 1 ms blieb; daraus die Regel „teuerster Job“ (Falsch-Alarm vermieden).

### MX2 Probe: zehn Quests und zehn Szenen in H, J, B, F (Abnahme S37)
- Schritte: `tests/lab/paket.sh inventur/probe-s37.txt` (Liste `inventur/probe-s37.txt`), Labor 3, Grundstand `s37-grund`, je Fall frisch geladen; rote Fälle wiederholt.
- Erwartet: alle 80 Zellen ohne Handgriff; mindestens vier von fünf Fällen automatisch auslösbar; Falsch-Alarme unter einem von zehn; Zähler- und Ansehens-Quests tragen über einen Tageswechsel.
- Ergebnis 09.12.2026 (Labor 3, zwei echte Spiele, drei Runden, 132 Fallläufe ohne Handgriff): 65 grün, 4 grün „nur Konsole“ (`the_shooting_star_festival`, Etappe `manual`), 5 rot, 6 offen. Automatisch auslösbar 18 von 20 Fällen (nicht: `deep_woods_picnic_date`, Spiel wirft ohne Bewohner im Raum; `the_shooting_star_festival` nur per Konsole). Falsch-Alarme 7 von 132 Läufen (5 %), alle im Laufzeug behoben (Tageswechsel: e neben dem Bett schlief eine zweite Nacht und „Level Up!“ schließt nur Escape; persönliche Quest beim Wiederbeitritt; Ankunftsszene `adeline_quest_board` lief beim Auslösen noch). Tageswechsel: jede Quest mit Ansehen endet jetzt den Tag, `crown_request_stone` und `green_sapling_surprise` mit zwei Tageswechseln grün in allen vier. Nach den Reviews (09.12.) Laufzeug, kein Fund: `destroy_vines_eastern_road` (Szene lief in der Stadt, Wegpunkt an der Oststraße), `march_two_hearts` H (Ankunftsszene des Grundstands startete zugleich mit dem Gruß); offen `break_water_seal` J (zweimal rot, Ursache nicht getrennt), `shooting_star_solo` F (Wiederbeitritt dreimal nicht verbunden). Von Hand gegengeprüft: `tall_dark_and_mysterious` H (Gold 900 bei b, Foto), `repair_the_beach_bridge_pt_1` H (Szene auf beiden, Fotos), `adeline_quest_board` B (`log.txt` je 1 Lauf, nur die Steam-Zeile vor dem Fall), `museum_donation_wanted` B (Gold 700 auf 800, Ansehen 52 auf 72, beide), `ryis_two_hearts` B (Foto zeigte die Ankunftsszene, daraus der Laufzeug-Fix). Funde: `tests/lab/funde/probe-s37.md`.
- Lauf 09.12.2026 nach den Reviews (Labor 3, Laufzeug 038df1c bis c702c16, Liste `inventur/probe-s37c.txt`, 83 Fallläufe ohne Handgriff, je Fall frisch geladen; Ergebnisse `inventur/ergebnis/probe-s37c.csv`, Funde `funde/probe-s37c.md`): 80 Zellen: 54 grün, 4 grün „nur Konsole“ (`the_shooting_star_festival`), 18 rot, 4 offen (`deep_woods_picnic_date`: das Spiel wirft in der Szene, `date_partner` fehlt ohne Date-System). Automatisch auslösbar 18 von 20 Fällen. Rot: 8 erwartet bis S27 (`ryis_two_hearts`, `march_two_hearts`: Merker auch bei der Zuschauerin, E15 b); 7 Tick bei der Joinerin nach dem Wiederbeitritt (337 bis 1144 ms, Meldung des Mods selbst) in F der Quests; `rice_ball_challenge` J zweimal Ansehen +0; `break_water_seal` J (dreimal über beide Läufe, kein Start, kein Ausweg); `shooting_star_solo` F (viermal kein Wiederbeitritt). `march_two_hearts` H lief ohne Hänger. Falsch-Alarme des Laufzeugs im Lauf: 1 von 83 (Fish.gml:411 des Originalspiels in `march_two_hearts` H, ausgenommen; die Zelle bleibt wegen des Merkers rot), dazu 2 Läufe `offen` bei `adeline_quest_board` J (eigener Merker kam vom Host zurück, behoben, dann grün). Werden die 7 Tick-Meldungen beim Wiederbeitritt als hinnehmbar entschieden, sind es 8 von 83 (9,6 %); mit `rice_ball_challenge` J als Laufzeug 10 von 83 (12 %). Zwischenlauf `probe-s37b` (abgebrochen, 21 Läufe auf älteren Ständen): 12 Falsch-Alarme des Laufzeugs, alle in `funde/probe-s37b.md` erklärt und behoben (Raum aus Beute-Ort, `goto water_seal` brachte die Joinerin zum Absturz: nie `goto` in einen Siegelraum; Wurfregel; Tutorial-Fenster). Fälle über den Tageswechsel: alle Quests mit Ansehen in H, J, B, F mit Tageswechsel, der Traum `full_restore` beim Einschlafen wird zu Ende gespielt. Von Hand gegengeprüft: das Tutorial-Fenster nach dem Traum (Fotos, Schließen nur über `mp_lab_popup`), der Tageswechsel durch den Traum (82 s, `full_restore` danach gesehen auf beiden).

## Raster: Haken statt Abfrage (S24a; Zweig v6/s24a-raster, Labor 6, Port 7783)

Der Raster-Scan läuft nur nach einem Haken (`mp_grid_mark`: Benutzen, Interaktion, Werkzeug `tool.targets`, Schwert, Zauber `spells.cast_done`,
Quests, Tiere, Heim, Truhenmenü), danach ein abschließender Vollscan. Kalt prüft alle 10 s eine Gegenprobe (Vollscan, schwerlastgetaktet, nicht in
einer Pause), und vor jedem Raumwechsel (`game.room_transition_pre`) läuft ein Vollscan des alten Raums. Was ein Vollscan auf kaltem Raster sendet,
hat kein Haken gemeldet: Fund (`grid_unmarked_check|leave|flush`, Logzeile `[MT] grid … found`, die ersten 40).
Zähler und Liste: `tools/mmapi.py <a|b> mp_lab_grid_check` (`unmarked`, `list`, `marks`, `checks`, `leave_scans`); `now` startet die Gegenprobe
sofort (nur kalt), `mute true|false|<Liste>` schaltet das Anheizen aller oder einzelner Haken ab (`tool,subs`), `reset` setzt zurück.
`mp_lab_cast growth|rain|breath` ruft `cast_spell` wie die Zaubertaste. Schalter: Konfigurationsschlüssel `grid_hooks` (aus = altes 30-Bilder-Netz).

### RH1 Jede Rasteränderung des Tages war vorher gemeldet
- Schritte: `tests/lab/rh1.sh` (beide Rollen, je ein Spieltag: Werkzeuge, Säen, Ernte, Truhe, Zauber; 12:00, 18:05; Kaltfenster 70 s; Raumwechsel;
  Tageswechsel). Rot-Proben: `--mute` (alle Haken stumm), `--only spell --mute-hooks spell`, `--only tools --mute-hooks subs,tool,sword`.
  Einzel-Haken: `--only tools --mute-hooks subs` (Werkzeug- und Schwert-Haken müssen allein tragen).
- Erwartet: je Rolle `unmarked` 0 auf der handelnden UND der empfangenden Seite, mindestens zwei Gegenproben; die Rot-Proben haben `unmarked` größer 0.
- Ergebnis 09.12.2026 (Review-Nachlauf): grün in beiden Rollen, beide Seiten 0; Rot-Proben rot (spell 11, Werkzeuge 50). Bericht `tests/lab/runs/2026-12-09-s24a.md`.

### RH2 Sofort-Sync des Rasters und der Truhe
- Schritte: `tests/lab/rh-sync.sh` (hacken, gießen, Truhe setzen, über das Menü füllen, aufheben; b→a und a→b).
- Erwartet: jeder Fall auf der anderen Seite unter 1 s (Grenze 3 s), `grid_unmarked` danach 0 auf beiden Seiten. SKIP: die Aktion wirkte auf der ändernden Seite nicht.
- Ergebnis 09.12.2026: grün, Zeiten im Bericht.

### RH3 Regression P3.5, P4.4, CA17 mit Raster-Haken
- Schritte: `tests/lab/rh-p.sh` (Tapete und Boden im Haus; Tisch stellen, Öllampe auflegen, über die Interaktion abnehmen; Truhe im Inn: a setzt und
  füllt, b ändert Platz 1, b geht weg, a ändert Platz 2, b kommt zurück).
- Erwartet: jeder Fall bei der anderen Seite unter 3 s, `grid_unmarked` 0 auf beiden Seiten.
- Ergebnis 09.12.2026: grün (Tapete 334 ms, Tisch 850/2165 ms, CA17 117–218 ms). Die Interaktion mit dem Tisch nimmt nichts ab; Abnehmen = Aufheben.

## Dorfbewohner-Name bei Maus (12.12.2026)

- Schritte (ein Spiel, Solo): Spiel a starten, Ort 84 (`mp_lab_goto 84`), `mp_lab_stand 147 117`, `mp_lab_npc_near elsie 40 -10` und `mp_lab_npc_near march -50 -10` (stehen still). `tools/lab.sh move a <sx> <sy>` auf die Bildschirmstelle aus `mp_lab_npc_screen` (sx, sy), `lab.sh shot a`. Dann Maus auf leeren Boden, dann Escape (Menü) bei Maus auf der Figur.
- Erwartet: Schild mit dem Namen nur bei Maus auf der Figur (`tag` true), weder auf leerem Boden noch bei offenem Menü. Im Koop zusätzlich: Maus auf Partnerin und Dorfbewohner übereinander, nur das Schild der Partnerin.
- Ergebnis 12.12.2026 (Labor 10, Solo): grün, siehe `runs/2026-12-11-names559.md`; Koop-Vorrang offen.
