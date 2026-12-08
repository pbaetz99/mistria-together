# Abnahme 5.5.1 ohne Erweiterungspaket (08.12.2026)

Zweig `spike/ext-slice1`, Code-Stand fc38a78 (5.5.1, nichts gepusht, Code unverändert). Labor 5 (Port 7782), a = Host, b = Joinerin, zwei echte Spiele.
Bereitstellung nur über `tools/deploy.sh` ohne `--ext` (MOMI: "1 mod(s) installed"). Fotos `docs/ext-poc/slice1/acc2-off-*.png` (Hauptordner des Projekts, nicht im Zweig), jedes angesehen.
Für die Mischversion: 5.5.0 aus `git archive 4ab804b` (Zweig feat/rename-550), eigene Spielkopie mit eigenem HOME und eigenem Relay (frisch gebaut), danach gelöscht.

## Ergebnis auf einen Blick

| Fall | Ergebnis | Messung |
|---|---|---|
| Titelweg Co-op, Load Game / Join a farm (K1, K2) | PASS | Host Open my farm, Joinerin "Connected…", Weltkopie kommt an, beide im Haus (t1-*) |
| Titelweg Co-op, Continue | PASS | Auswahl der Co-op-Host-Stände, Weltkopie bei b (t2-*) |
| Titelweg Co-op, New Game | PASS | Figur anlegen, Start, beide im Spiel (t3-*) |
| Solo | PASS | Haus, Stadt, Karte ohne Erweiterungs-Reiter (s1 bis s4) |
| Z2 Aufzählungen gleich Vanilla | PASS (siehe Grenze) | Ext-Kennung `none:88.2733.1815.17`: Längen 88/2733/1815/17 = Stand 5.5.0 |
| Almanach vollständig, keine Platzhalter | PASS | alle Reiter, Gekochte Gerichte bis zum Listenende ohne Zusatzeintrag (s5, s6) |
| Kochmenü ohne Platzhalter | PASS | Kopf und Ende der Liste (cooking-top, cooking-bottom), Desserts enden mit 37 Feldern, gleich dem r2-Foto ohne Paket |
| Neuer Stand: `recipe_unlocks` ohne `zz_mt` | PASS | Neuspiel-Stand 0 `zz_mt`, 0 `mt_ext` (1,22 MB entpackt); Autospeicherstand Tag 25 Sommer ebenfalls 0 (1,68 MB) |
| V2: Stand 5.5.1 ohne Paket lädt ohne Mod | PASS | Spielkopie mit Vanilla-Assets: Continue lädt den Neuspiel-Stand ("Finished load in 0.50 s"), Load Game den Stand Tag 25 ("Finished load in 0.60 s"), kein Fenster, Dateien unverändert (Hash gleich) |
| K3 Brettquest | PASS | `request_for_berries_gold` auf a und b erledigt (k3-*) |
| K4 Tageswechsel | PASS | `clock jump 25 55`, Nachtauswertung, Aufwachen auf beiden (t1-nextday-*) |
| K5 Spendenkiste | PASS | Einlage von a erscheint auf b (k5-box-*) |
| Mischversion 5.5.0-Host mit 5.5.1-Joinerin | kein Absturz, nicht spielbar zu zweit | siehe unten |
| Mischversion 5.5.1-Host mit 5.5.0-Joinerin | kein Absturz, nicht spielbar zu zweit | siehe unten |

## Mischversion (Titelweg, je 1 Lauf, Fotos mx550h-* und mx551h-*)

Richtung 1, Host 5.5.0, Joinerin 5.5.1:
- Der Host (5.5.0) fragt beim Open my farm zusätzlich nach einem Einladungscode (Laborcode eingegeben), danach "Your partner joined." mit drei Knöpfen (New Game, Load Game, Back).
- Load Game: die Weltkopie wird gesendet und von der 5.5.1-Joinerin angewendet (Relay: Snapshot 1,38 MB, "apply requested"). Beide stehen im Haus, `Errors=0` auf beiden.
- Danach fällt die Joinerin auf Rolle aus zurück (`mp_lab_role` meldet off, `mp_control.json` mode off). Ursache im Code: die 5.5.0-Zustände tragen keinen `ext`-Schlüssel, `mp_ext_partner_ok` (MpExt.gml) urteilt "falsch" und setzt die Rolle der Joinerin auf aus. Ein Hinweis-Toast war auf keinem Foto zu sehen (erstes Foto etwa 15 s nach dem Wechsel, danach sechs Fotos im Abstand von 1,5 s nach erneutem `role join`). Dort zeigt sie nur "Looking for the farm…".
- Der 5.5.0-Host zeigt dauerhaft "Reconnecting…" (`lost: true`), spielt solo weiter.

Richtung 2, Host 5.5.1, Joinerin 5.5.0:
- Host lädt, "Your partner joined." erscheint schon beim Verbinden, Spiel läuft, Toast "Waiting for partner", `lost: false`.
- Die 5.5.0-Joinerin bleibt auf "Connected. Waiting for your partner to start the game…" (gemessen über etwa 1 Minute). Der Host sendet keine Weltkopie an sie. Kein Absturz, `Errors=0`.

Fazit: 5.5.0 und 5.5.1 spielen nicht zusammen (bekannte Grenze, hier gemessen), aber ohne Absturz und ohne Datenschaden an einem Stand. Die Rückmeldung an die Spielerin ist dünn (Befund 2).

## Befunde

1. Mischversion, Richtung 2: die 5.5.0-Joinerin wartet ohne Hinweis unbegrenzt. Nichts im Titel sagt "andere Version". Vorschlag (nicht gebaut): Host antwortet einer Titel-Joinerin mit unbekannter Version mit einem Versionshinweis.
2. Mischversion, Richtung 1: die Joinerin verlässt die Sitzung still, der Hinweis ("ext_mismatch") war nicht sichtbar. Möglich, dass er vor meinem ersten Foto kam. Nicht belegt, nicht ausgeschlossen.
3. Unerklärt: die Host-Seite zeigte in Richtung 2 drei Knöpfe (New Game, Load Game, Back), im Lauf davor mit 5.5.1-Joinerin vier (mit Continue). Nicht weiter verfolgt.
4. Z2-Grenze: in diesem Lauf nur die Längen und die Kennung geprüft. Die Namenslisten Punkt für Punkt stammen aus dem Lauf `slice1-acc-off`.
5. Beim Kochen öffnet die Taste E am Kamin das Feuer, nicht das Kochmenü. Das Kochmenü kam über `mp_xl_shop cook` (Debug-Aufruf, gleiche Seite wie im Spiel, `AdeptKitchen`).

## Fehler bei meinen Laboraufrufen (kein Mod-Fehler)

- E am Kamin zündete das Feuer, bevor ich das Kochmenü per Debug-Aufruf öffnete.
- `lab.sh cmd a "goto 84"` bewegte die Figur nicht, `goto town` ging.
- E am Bett öffnete "Go to sleep?" (Escape schloss es).
- `tib-box.py ... basic_wood 5` bewegte 0, weil kein Holz im Beutel war; mit `mp_lab_give` zuerst gelöst.
- Nach Neustart zeigte Continue "Reconnecting…", weil `mp_control.json` noch host sagte; `lab.sh role a off` löste es (unabhängig vom Paket).
- Titel-Koordinaten der Vanilla-Kopie sind andere (Load Game bei y 582 statt 534).

## Nicht geprüft

- Windows; dritte Spielerin; Mischversion über echtes Netz (nur Lab-Loopback); Mischversion nach dem Speichern und erneuten Laden.
- Ob der Mismatch-Hinweis in Richtung 1 kurz erscheint (siehe Befund 2).
- V2 mit einem Co-op-Hoststand ohne Mod.

## Zustand danach

- Zweig `spike/ext-slice1`, Code unverändert. Nichts gepusht.
- Labor 5 zurückgespielt: `a/data`, `b/data`, `home/mistria-mods` und `assets.zip` (66880db1) gleich der Sicherung `backup-r2`, Vergleich leer.
- Spielkopie ohne Mod und Spielkopie mit 5.5.0 gelöscht. Kein Spiel, kein Relay, kein gamescope aus Labor 5 läuft.
