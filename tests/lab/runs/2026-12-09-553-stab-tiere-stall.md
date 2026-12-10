# 09.12.2026 int/5.5.3-stab Tiere im Stall (Spur s553-lab-tiere-stall, Labor 6)

Stand int/5.5.3-stab bc8b3a1 (3d6a323 plus stab/5.5 bei adb616f), Mod per tools/deploy.sh aus diesem Baum. Zwei echte Spiele, a Host, b Joinerin, Port 7783. Kleiner Coop (100:52:1537) mit Huehnern, Gold per Konsole gesetzt, `mp_lab_animal_buy` und `mp_lab_animal_do`. Wettlauf: beide Aufrufe binnen etwa 1 ms (race.py), dazu das Relay der Joinerin per exakter PID mit `kill -STOP` angehalten und nach der Messung mit `kill -CONT` fortgesetzt (Versatz 0). Fotos in docs/ext-poc/553/.

| Fall | Ergebnis | Messwert |
|---|---|---|
| 1a Beide kaufen in den letzten Platz (3 von 4 belegt), a weiblich, b maennlich, je 500 | PASS | Einfrieren: a Sweetheart, b Monty, Gold 3100 beide. Nach 20 s: beide Sweetheart (Tier des Hosts), kein Monty, Gold 3100 auf a und b (b bekam seine 500 zurueck, Host behaelt). |
| 1b Dasselbe umgekehrt (a maennlich, b weiblich) | PASS | a Tango, b Alsie; nach 20 s beide Tango, Gold 3100 beide, vier Tiere im Coop. |
| 2a Beide streicheln dasselbe Tier gleichzeitig | PASS | hp 5, pat true auf a und b, auch nach dem Auftauen (+18 s) hp 5 (nicht 10). Ohne Anhalten (zweites Tier, Boo): ebenso hp 5. |
| 2b Beide fuettern dasselbe Tier gleichzeitig | PASS | hp 5, eat true auf a und b, nach dem Auftauen unveraendert hp 5. |
| 3a a streichelt, b fuettert dasselbe Tier im selben Bild | PASS | eingefroren a pat/hp5, b eat/hp5; nach dem Auftauen beide hp 10, pat und eat true. |
| 3b a fuettert, b streichelt (umgekehrt) | PASS | eingefroren a eat/hp5, b pat/hp5; nach dem Auftauen beide hp 10, pat und eat true. |

Vorbedingungen je Fall: Tiere frisch (hp 0, Flags false), beide Spieler im Spiel, Uhr angehalten (`mp_lab_clock_stop 1`), Tiere per `mp_lab_animal_buy` (Kosten 0) bzw. Kaeufe mit 500; Tiere aus dem letzten Lauf per `mp_lab_animal_do sell` entfernt. Messwert aus `mp_lab_animals` und Gold aus `mp_lab_where` auf a und b.

## Befunde
- Kein FAIL. Kein Fehler im Spiellog beider Seiten (nur "Checksums test failed", Laborstand).
- Die Logzeile `my adoption of ... is undone` wurde nicht gelesen: `log.txt` wird im Labor spaet geschrieben und enthielt sie nach dem Lauf nicht. Der Beleg ist der Zustand (Gold, Tier der Joinerin ersetzt).
- Laborbeobachtung (kein Modfehler): der erste `race.py`-Lauf nach dem Einfrieren meldete einmal "no animal" fuer eine Tier-Nummer, die kurz danach vom selben Aufruf gefunden wurde; nicht weiter verfolgt.

## Nicht geprueft
Echtes Spielen im Laden (Adoptionsmenue) und echtes Streicheln/Fuettern per Taste; Tier im Freien (out) mit Fuettern; Tageswechsel mit Flags; Windows; Joinerin kauft gegen Umzug/Geburt des Hosts in denselben Platz.

## Aufraeumen
Spiele und Relays per lab.sh stop beendet (keine Prozesse in Labor 6), restore-s553tiere.sh: "restore OK lab6", Vergleich leer. Labor 5 war mehrfach belegt (Kollision mit drei anderen Spuren); dort nur einmal deployt (gleicher Stand) und einmal `lab.sh stop`/Start versucht, danach verlassen.
