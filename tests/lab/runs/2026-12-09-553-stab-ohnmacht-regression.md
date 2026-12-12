# 09.12.2026 int/5.5.3-stab Laborlauf Ohnmacht/Tod und Regression T1, T2, T6 (Spur s553-lab-ohnmacht-regression, Labor 7)

Stand int/5.5.3-stab bc8b3a1 (Mod aus diesem Baum, Release-Relay aus diesem Baum). Zwei echte Spiele, a Host, b Joinerin, Labor 7 (Port 7784), Spielstände aus dem Labor. Fotos in docs/ext-poc/553/ohnmacht-regression-*.jpg (links a, rechts b). Nichts ausgerollt, hochgeladen oder gepusht. Hinweis: um 09:15 hatten vier Spuren Labor 5 gleichzeitig belegt; diese Spur ist nach Labor 7 ausgewichen (siehe Board).

Messung: `out.json` (cal, clk, zz), `mp_lab_mine` (Uhr, Gesundheit, Ausdauer), `log.txt` (Zeilen `Clock.gml:17 jumping ...`). Wake-up-Muster der Fälle O1-O3: nach dem Fall nur `e` auf beiden Seiten, bis `cal` bei beiden gestiegen ist.

## Ergebnis

| Fall | Ergebnis | Messwert |
|---|---|---|
| O1 Ohnmacht bei verbundenem Partner (Uhr 1:55, beide fallen um 2:00 um) | PASS | `cal` 3196800 -> 3283200 bei a und b, Uhr nach dem Wecken 22019 / 21971 (6:07 / 5:59), kein `jumping ... to 10:00am` im Log beider Seiten, Gesundheit und Ausdauer 75. Fotos o1-* |
| O2 Host stirbt (20:00 zu Hause, `player set_health 0`, Klinik-Szene), b schläft | PASS | beide `cal` 3283200 -> 3369600, Uhr a 22014, b 22019 (6:07). Gesundheit a 75 (Strafe), b 100. Kein Sprung auf 10:00. Fotos o2-* |
| O3 Joinerin stirbt, a schläft | PASS | beide `cal` 3369600 -> 3456000, Uhr beide 22131 (6:08), b Gesundheit 75, a 100. Kein Sprung. Fotos o3-* |
| O4 Gegenprobe ohne Partner (a Rolle off, Tod) | PASS | a Uhr 36270 (10:04), Gesundheit 75, Log `jumping 6:00am to 10:00am`: wie im Solospiel. Fotos o4-* |
| T1 Titelzeile v5.5.3, Koop ohne Paket, Tageswechsel | PASS | Titel "Mistria Together v5.5.3" (t1-title-v553), Continue, Join, beide gleiche Uhr und Position nach Beitritt (36268, Zelle 14/14), Tageswechsel `cal` 3542400 -> 3628800 (+86400) bei beiden, Uhr 22025 beide (t1-*). Weitere Tageswechsel in O1-O3 und T2 |
| T2 Koop mit Baukasten-Beispielpaket | PASS | `mod-ext` per `deploy.sh --ext` ("2 mod(s) installed"). Kennung `slice1:90.2739.1817.19.2388191415` auf a und b gleich, Schalter an (`mp_lab_exs switch 1`), Dorf (`zz_mt_dorf`, Figur steht, `err` leer), Quest `mt_s1_hello` aktiv auf beiden (`st` 0), Ziel `zusammen` auf beiden. Tageswechsel per Ohnmacht (+86400, Uhr 22041/21997, kein 10:00-Sprung auch mit Paket). Speichern/Laden: Neustart beider Spiele, Continue: Kennung gleich, `day` 44, Quest aktiv, `err` [] (t2-*) |
| T6 Sommer-Laden: a lädt einen älteren Stand (Frühling 21 statt Sommer 15), b folgt | PASS (mit Einschränkung, siehe unten) | b folgt: `cal` 3628800 -> 1728000 bei beiden, Uhr 32143 / 32148, Gold 700 bei beiden, b steht frei auf Zelle 18/14 (a 14/14), Errors=0 auf beiden (t6a-04-b-follows) |
| T6 Kistenstapel gleichzeitig nehmen | PASS | Kiste Platz 0 Erz x30, beide klicken im selben Bild den Stapel (echtes Kistenmenü): a +30 (Stapel am Cursor, dann in den Beutel gelegt), b +0, Kiste bei beiden leer. Fotos t6b-* |

## Befunde

1. **Absturz im Spiel (nicht Mod-Code), nur belegt, nicht behoben.** In einem Lauf mit Paket stürzte a ab: Meldung "expired instance" (Foto crash-pet-held). Backtrace `assets/gml/objects/obj_pet.gml:647` (Haustier-Zustand `Held`, Rückruf `held_animal_render_callback`, ruft `self.owner` auf), `PlayerAnimationRuntime.gml:553`, `obj_ari.gml:2215`. Ablauf: ich hatte auf a mehrmals `e` im Wohnraum gedrückt (hob das Haustier auf), dann `clock jump 25 55`; um 1:55 baut das Spiel das Haustier neu (`Pet initialized with enter_via_door`), das Alte läuft als abgelaufene Instanz im Rückruf der Spielerin weiter. Die Mod-Quellen enthalten kein `obj_pet`. Kein Fund gegen 5.5.3, aber ein Laborstolperer: im Labor `e` nicht neben dem Haustier drücken, wenn gleich Tagesende folgt. Ob ein echter Spieler dasselbe erreicht (Haustier tragen, Ohnmacht um 2:00), wurde nicht geprüft. Beleg: `a/data/FieldsOfMistria/error_log.json` (Kopie im Scratchpad der Spur).
2. **Laden eines Standes, der im Ohnmachtszustand gespeichert wurde, springt beim Laden noch auf 10:00.** Beim Laden von a (`log.txt`) steht `jumping 6:00am to 10:00am` und der Gesprächstext `fainted`, obwohl b gerade dem Spiel beigetreten war. Ursache laut Code: `mp_clock_guard_tick` (MpDay.gml:397) setzt den Wächter erst im Bildtakt (MpBoot.gml:84), der Ladevorgang ruft `wake_up_sequence` vorher; zusätzlich ist `mp_partner_connected()` (MpDay.gml:404) beim Laden noch nicht sicher wahr. Das ist der Ladepfad, nicht der gespielte Tag; b folgte danach der Uhr (36268 beide). Ob das gewollt ist, entscheidet der Auftraggeber; Aufwand klein (Wächter schon beim Laden setzen). Nicht behoben.
3. **Einschränkung T6 (Sommer-Laden):** a ging mit `mp_lab_to_title` zum Titel und lud dort mit dem einfachen "Load Game". Danach stehen beide Rollen auf "off" (`mp_lab_role`), b blieb stehen. Erst die Laborrolle `mp_lab_role host` / `join` (so setzt auch `lab-up.sh` die Rollen) ließ b dem Stand folgen. Das entspricht dem Verhalten der Titelführung (Host verlässt Partner, Spielerin muss neu beitreten); die frühere Messung "b folgt" ging also nur mit der Laborrolle, nicht ohne.
4. **Hinweis zur Messung:** auf a zählt das Spiel `Errors=1 (call)` nach meinem falschen Laboraufruf `mp_lab_chest_set ... copper_ore` (richtig: `ore_copper`; Fehler im Aufruf, nicht im Mod). Danach kein weiterer Fehler. Der Fehlaufruf leerte vorher Platz 0 der Labor-Kiste (13 Holz weg, nur Labor).
5. **deploy.sh meldet "DEPLOY FEHLGESCHLAGEN" bei erfolgreichem Einbau** (Labor 5, nicht Labor 7): `grep` in `momi_ok` (tools/deploy.sh:30) liest das MOMI-Log mit Binärbytes als Binärdatei, die Zeile `N mod(s) installed` wird dann nicht herausgelöst. Der Einbau war trotzdem vollständig ("1 mod(s) installed", assets.zip neu). Im Labor 7 lief derselbe Befehl mit "DEPLOY OK". Nur Hinweis, nicht untersucht.

Nicht geprüft: Tod in der Mine, Windows, Tod und Ohnmacht mit altem 5.5.2-Partner.

## Aufräumen

Spiele beider Seiten und Relays von Labor 7 per `lab.sh stop` beendet (keine Prozesse auf Port 7784), `restore-ohn.sh` in Labor 7: "restore OK lab7" (Vergleich mit dem Stand vor der Spur leer, Paket und Mod zurück). Labor 5 nicht benutzt außer einem Deploy des Mods bc8b3a1 und zwei Spielstarts um 09:15-09:17, danach nichts mehr angefasst.
