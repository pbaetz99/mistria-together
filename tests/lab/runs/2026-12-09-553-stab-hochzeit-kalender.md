# 09.12.2026 int/5.5.3-stab Hochzeit und Kalender (Spur s553-lab-hochzeit-kalender)

Stand int/5.5.3-stab bc8b3a1. Zwei echte Spiele, a Host, b Joinerin, Mod aus dem Arbeitsbaum s553stab. Abkuerzungen: Antrag ueber `mp_lab_propose march` auf a und b gleichzeitig (derselbe Aufruf `process_proposal` wie am Szenenende), Vorbedingung `t2 write march_status dating` auf beiden, Tag im Kalender mit `mp_lab_cal_pick` und `mp_lab_popup yes`. Nichts ausgerollt, hochgeladen oder gepusht. Fotos: docs/ext-poc/553/hochzeit-kalender-*.jpg.

Hinweis zur Messbarkeit: Labor 5 war zeitweise mehrfach belegt (Spur szenen-quests spielte in denselben Spielen, deren Konsolen- und Tasteneingaben liefen zwischendurch mit, daher Wege in Minen und Siegel-Raeume und fremde Dialoge). Gemessen wurde nur an out.json, `mp_lab_npc` und den Protokollen beider Spiele; diese Werte sind eindeutig. Fall 6 lief danach allein in Labor 4.

| Fall | Ergebnis | Messung |
|---|---|---|
| F1 Antrag, nur der Host waehlt (Labor 5, Sommer 24) | PASS | a zeigt "Select Your Wedding Day", b zeigt keinen Kalender (f1-antrag-a-kalender-b-keiner). a waehlt +9 (Herbst 5), Bestaetigung "Fall 5": `wedding` a und b beide 5184000, Status fiance, fiance 20 auf beiden |
| F2 anderer Tag als der Standard (Labor 5) | PASS | Zweiter Antrag, a waehlt +6 (Herbst 2), Standard waere +5: `wedding` a und b beide 4924800 |
| F3 Hochzeitsmorgen | PASS | Nach 6 Naechten (clock jump 25 55, beide) Herbst 2 6:00: `Requesting wedding` genau 1 je Protokoll, `cs` wedding auf a und b zugleich (f3-hochzeitsmorgen-szene-beide), Szene endet, March Status spouse / spouse 20 auf beiden, Juniper ohne Status |
| F3b keine zweite Szene, kein anderer Braeutigam | PASS | `Requesting wedding` 1 und `Using Juniper` 0 und `runtime error` 0 in beiden Protokollen auch nach dem Folgetag; Juniper ohne Status |
| F4 Tageswechsel nach der Hochzeit | PASS | Herbst 4: Status spouse, `wedding` 4924800, beide Kalender gleich, kein neues `Requesting wedding` |
| F5 Speichern/Laden | PASS | Autosave, beide neu gestartet (lab-up, Host Continue): spouse 20, `wedding` 4924800 auf a und b, `Requesting wedding` 0, `Using Juniper` 0, `runtime error` 0 (kurzer Tageswechsel danach wegen Szenen der fremden Spur nur bis zum Siegel-Raum, ohne Folgen fuer die Hochzeit) |
| F6 Host bricht den Kalender mit Escape ab (Labor 4, frisch) | PASS | b ohne Kalender, a Escape: `wedding` a und b beide 2505600 = erster freier Tag (+5), Status fiance beide |
| F7 Kalender-Flag nach Fehler beim Aufbau (`mp_wed_own` in try/catch) | nicht gemessen | Es gibt keinen Laborweg, `spawn_calendar_ui` im eigenen Kalender scheitern zu lassen; der eigene Kalender (Spieler-Antrag) war nicht erreichbar: `mp_lab_ask a|p` meldet in Labor 4 und 5 "cannot ask out/propose" (Bund erst married, nach `mp_lab_bond_reset` none, Ring im Beutel, beide frei im Haus, trotzdem verweigert; Ursache in `mp_marriage_can_ask_out` nicht eingegrenzt, wohl `ari_can_talk` oder Abstand). Der Ablauf nach dem Fix (b zeigt bei Dorfbewohner-Antraegen keinen Kalender, F1/F2/F6) ist gruen |

## Funde
Keine Fehler im Mod. Nicht nachgestellt: Antrag der Joinerin in der Szene, Zeitversatz (Host bestaetigt vor dem Antrag der Joinerin), Spieler-Antrag mit eigenem Kalender, Windows.

## Aufraeumen
Labor 4: Spiele und Relays per exakter PID beendet, `restore-s553hk.sh`: "restore OK lab4", keine Prozesse. Labor 5: nicht zurueckgespielt (die Spur szenen-quests arbeitet dort in denselben Spielen weiter), von mir keine Prozesse beendet ausser dem Neustart um 09:40.
