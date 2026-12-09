# Abnahme Scheibe 1, Schalter aus (08.12.2026)

Zweig `spike/ext-slice1`, Stand 09423f7 (5.5.1, nichts gepusht). Labor 5 (Port 7782), a = Host, b = Joinerin, zwei echte Spiele.
Schalter "Extension (test)" im Standard (aus), Konfigschlüssel `ext_test`. Bereitstellung nur über `tools/deploy.sh` mit Labor-HOME.
Fotos: `docs/ext-poc/slice1/acc-off-*.png` (Hauptordner des Projekts, nicht im Zweig), jedes angesehen.

## Ergebnis auf einen Blick

| Fall | Ergebnis | Messung |
|---|---|---|
| Solo, Schalter aus | PASS | Haus, Stadt, Torpunkt, Karte, leeres Dorf (Fotos s1 bis s9); `mp_lab_exs status` meldet aus, Fakt `mt_ext_on` fehlt, `mp_lab_exfg` nicht registriert; kein Brief, kein Tor, kein Karten-Reiter, keine Figuren, Tageswechsel gut |
| Co-op a und b, Schalter aus | PASS (mit Befund 1) | Stadt, Torpunkt, Karte, leeres Dorf auf a und b (k1-*); `mp_lab_dorf status` ohne Figuren; Tageswechsel zweimal (Befund 4), `err []` im Spielzustand |
| Z2 Enum-Tabellen | PASS | siehe unten |
| V2 Zustand 5.5.0 ohne Mod laden | lädt | siehe unten |
| V2 Zustand 5.5.1 (Schalter aus) ohne Mod laden | "Invalid Save" | siehe unten |
| K1 Titel, Continue | PASS nur über Umweg | Befund 1 |
| K2 (Co-op) Verbindung | PASS | Relay, Host und Joinerin verbunden, Anzeige "Your partner joined" |
| K3 Brettquest | PASS | `request_for_berries_gold` per Konsole gestartet, 5 Wildbeeren abgegeben, Quest fertig auf a und b (k3-quest) |
| K4 Tageswechsel | PASS | `clock jump 25 55`, Nachtauswertung, Aufwachen; Renown wird beim Tageswechsel gutgeschrieben (wie im Bericht b49) |
| K5 Spendenkiste | PASS | `repair_the_mill`, Kiste `town/repair_the_mill`, Einlage von a erscheint auf b (k5-box) |

Die Fehlerzähler "Errors=3/4 (calls)" in der Leiste stammen ausschließlich von meinen Laboraufrufen (siehe Fehler unten), nicht vom Mod.

## Z2: Aufzählungen Name nach Nummer

Mit einer Testfunktion (`MpZzProbe.gml`, nur Probe, nicht im Zweig) die Namenslisten `LocationId`, `ItemId`, `ObjectId`, `Store` aus dem laufenden Spiel gelesen, einmal in 5.5.0 (ohne zz_mt-Daten) und einmal in 5.5.1 (mit Daten, Schalter aus).

| Aufzählung | 5.5.0 | 5.5.1 | Verschoben | Neu am Ende |
|---|---|---|---|---|
| LocationId | 88 | 90 | 0 | zz_mt_dorf, zz_mt_dorf_laden |
| ItemId | 2733 | 2739 | 0 | zz_mt_barren, brot, eintopf, fisch, kraut, kristall |
| ObjectId | 1815 | 1817 | 0 | zz_mt_erz, zz_mt_kraut |
| Store | 17 | 19 | 0 | zz_mt_kraemer, zz_mt_schmied |

Jede 5.5.0-Liste ist ein unveränderter Anfang der 5.5.1-Liste: keine Vanilla-Nummer ist verrutscht, die Daten hängen hinten an. Die Fähigkeitszeichenkette `slice1:90.2739.1817.19` entspricht genau den neuen Längen und ist bei Schalter aus gleich. Rohlisten: privat, nicht im Zweig.

## V2: Stand ohne Mod laden (Kopie des Spiels ohne Mod, eigenes Labor, nichts repariert)

Je ein Autospeicherstand in einer Spielkopie ohne Mod, Titel, Continue.

| Stand | Hash vorher und nachher | Ergebnis |
|---|---|---|
| 5.5.0 (keine Erweiterung), Tag 25 Sommer | 3ff2276a, unverändert | lädt, Figur im Haus, 6:50 Uhr (Foto v2-s550-3), "Finished load in 0.63 s" |
| 5.5.1, Schalter aus, solo, Tag 54 | 78122345, unverändert | Popup "Invalid Save", Ladevorgang bricht nach "Loaded files" ab, kein Absturz (Foto v2-s551solo-2/3) |

Ursache (aus der Speicherdatei gelesen, zlib, 1,69 MB entpackt; nicht durch Gegenversuch bewiesen): Der 5.5.1-Stand enthält trotz Schalter aus 25 `zz_mt`-Stellen: Ortsblöcke `zz_mt_dorf` und `zz_mt_dorf_laden` (Kopfliste und Ortsabschnitte), je eine Zeile in Tabellen je Ort (`zz_mt_dorf`: 1, Kartenmarker `null`), Läden `zz_mt_kraemer`/`zz_mt_schmied` und `had_item_zz_mt_*` je Gegenstand. Das Vanilla-Spiel kennt diese Namen nicht und weist den Stand ab. Der 5.5.0-Stand enthält nichts davon. Die Warnung "Checksums test failed! Save has been tampered" erscheint bei beiden (Laborstände), sie ist also nicht die Ursache.
Der umgekehrte Weg (5.5.0-Stand in 5.5.1) lud im Lauf davor ohne Fehler. Der Co-op-Hoststand wurde nicht noch einmal ohne Mod geladen (gleiche Datenlage, 25 Treffer).

## Befunde

1. **Titelweg Co-op hängt, schalterunabhängig.** Mit dem Titelweg Co-op, Open my farm (a, Load Game, oberster Autospeicherstand) und Join a farm (b, "Connected. Waiting for your partner to start the game…") kommt die Weltkopie nie an. Ursache im Code: `MpWorld.gml`, `mp_world_tick`, hält die Anfrage, bis `global.mp_ext_partner_ok` aus einem Partnerzustand mit `ext` beurteilt ist (`MpExt.gml`, `mp_ext_partner_ok`, B3, a5ba8ac). Die Joinerin im Titel schreibt keinen Zustand, `MpTitle.gml` (`mt_title_wait_state`) hält sie bereit erst, wenn `mp_apply_world` existiert. Beide warten aufeinander. Umweg gemessen: b geht mit Back zurück und wählt Continue, dann kommt die Welt im Spiel an. Nicht behoben (Vorschlag: Joinerin im Titel schickt ihren `ext`-Schlüssel, oder der Host sendet die Kopie, sobald die Titel-Joinerin bekannt ist). Auch mit Schalter an zu erwarten, nicht gemessen.
2. **Stand 5.5.1 mit Schalter aus ist ohne Mod nicht ladbar** (V2). Das ist eine Tatsache der Datenlage (Orte, Läden, Gegenstände werden immer eingebaut), nicht ein Fehler der Schaltlogik. Wer den Mod ausbaut, verliert den Stand.
3. **Aufzählungen sicher** (Z2): Anhängen am Ende hat keine Vanilla-Nummer verschoben.
4. **Zwei Tageswechsel** durch mein Hilfsskript `nextday.sh` (E-Tasten liefen in die zweite Nacht, Tag 54 auf 56). Kein Mod-Befund.
5. **Renown und Brettquest:** Ruf und Gold der Brettquest kommen erst beim Tageswechsel an, wie schon im Bericht b49.
6. **Fremde Meldungen:** Heiratsmeldungen im Log sind unabhängig vom Schalter.

## Fehler bei meinen Laboraufrufen (kein Mod-Fehler)

- `mp_lab_role` ohne Argument setzt die Rolle auf aus (danach `lab.sh role a host`, `role b join`). Lesen über `mp_lab_legacy` oder `mp_lab_presence`.
- `mp_lab_dorf status` während der Nachtauswertung: Laufzeitfehler `MpExtDorf.gml:287` (kein `obj_ari`), ein Verstoß gegen meine Laborregel (kein Aufruf während der Nachtauswertung). Daher die Zähler "(calls)".
- `give_item` gibt es nicht, die Konsole nimmt `add_item <id> <n>`; falsche Ids (wood, stone statt `basic_wood`, `ore_stone`) und `mp_lab_story` mit einem statt vier Argumenten erzeugten Laufzeitfehler in meinen Aufrufen.
- Ohne `env.sh` in der Shell: "no answer from the agent".
- `tools/deploy.sh` (gmlcheck-Liste) brauchte für meine Probe einen Grund: nur in der privaten Kopie angepasst, nicht im Zweig.

## Nicht geprüft

- Windows; dritte Spielerin; Mischversion 5.5.0 gegen 5.5.1 im Netz; Fakten nach Speichern und Neuladen mit Schalter an.
- V2 mit dem Co-op-Hoststand ohne Mod (gleiche Datenlage).
- Ob die zz_mt-Orte oder die Gegenstandseinträge allein den Fehler auslösen (Gegenversuch mit abgeschnittenem Stand fehlt).

## Zustand danach

- Zweig `spike/ext-slice1`, Code unverändert, Stand vor diesem Bericht 09423f7. Nichts gepusht.
- Labor 5 zurückgespielt: `a/data`, `b/data`, `home/mistria-mods` und `assets.zip` (66880db1) gleich der Sicherung `backup-accoff`, Vergleich leer. Kein Spiel, kein Relay, kein gamescope aus Labor 5 läuft. Spielkopie ohne Mod gelöscht.
