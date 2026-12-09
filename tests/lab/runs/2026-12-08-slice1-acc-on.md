# Abnahme Scheibe 1, Schalter an (08.12.2026)

Zweig `spike/ext-slice1`, Stand 09423f7 (5.5.1; beim Schreiben liegt f4b6640 der Parallelabnahme obenauf, nichts gepusht). Labor 3 (Port 7780), a = Host, b = Joinerin, zwei echte Spiele (Linux), Bereitstellung nur über `tools/deploy.sh` mit Labor-HOME.
Schalter "Extension (test)" an (`ext_test` true in der Konfig von a). Startstand der Paarläufe: `tests/lab/ext-slice1/start-state-ap8/`.
Fotos: `docs/ext-poc/slice1/acc-on-*.png` im Hauptordner des Projekts (nicht im Zweig), 55 Dateien, jedes angesehen.
Es wurde kein Code geändert.

## Ergebnis auf einen Blick

| Fall | Ergebnis | Messung |
|---|---|---|
| Solo, Schalter an | PASS | Brief, Szene 1, Tor, Dorf, echte Kistenabgabe, Vorarbeiter, Szene 2, Weg repariert (s01 bis s07); Stufe `fixed` wahr |
| AP1 K5 Kiste, echtes Menü | PASS | E auf die Kiste, Linksklick auf den Taschenplatz legt ein; die Kiste nimmt nur die nötige Menge; Partner sieht nach Neuöffnen den richtigen Stand (k5-*) |
| AP1 K6 gleichzeitig einlegen | PASS | beide legen gleichzeitig Holz und Stein ein: nichts verloren, nichts verdoppelt, Neuöffnen auf beiden gleich (k6-*); offenes Menü des Partners aktualisiert sich nicht live (bekannt, kein Fehler) |
| AP1 K7 nach Weltkopie | PASS | `mp_lab_resync` auf b, dann Abgabe und Vorarbeiter; Ansehen +10 genau einmal (52 auf 62 auf beiden) (k7-*) |
| B6 hello, Trennung mitten drin | PASS | b getrennt, Host schließt `mt_s1_hello` allein ab (Gold +50 einmal, `mt_s1_hello_done` gesetzt); nach Wiederverbinden holt b in unter 5 s auf: hello fertig, `together` aktiv, Gold 750 (nicht 800), Kristall je 1 |
| B6 together, Trennung mitten drin | PASS | Host schließt `mt_s1_together` allein ab (Gold 1050, `mt_s1_done`); b blieb getrennt auf Stufe 0, Gold 750. Nach Wiederverbinden binnen eines Messtakts (6 s): b fertig, Gold 1050 genau einmal (nicht 1350), Kristall 3, `err []`, Ansehen 62 auf beiden (b6-t-*) |
| B3 Joinerin ohne Erweiterung (id ""), Weltkopie | PASS | `mp_lab_ext_fake ""` auf b, dann `mp_lab_resync`: Host-Log `world copy not sent: the partner's extension is not ours`, Joinerin zeigt Abweichungs-Toast und verlässt die Sitzung (Rolle off), Gold und Welt von b unverändert (1050); keine `world_snapshot.json` angenommen |
| B3 Autosave der Joinerin bleibt ladbar | PASS | Autosave von b byte-gleich vor und nach dem Fehlversuch (sha 4629295b); b beendet, neu gestartet, "Continue": lädt ohne Fehler (`Errors=0`), Morgen von Tag 54 ("I overslept"), Gold 700, so wie beim Speichern |
| Rückrichtung, neue Joinerin gegen Host ohne Erweiterung (nachgestellt) | PASS (nachgestellt) | `mp_lab_ext_fake ""` auf a (Host meldet wie ein 5.5.0-Host kein `ext`): Host sendet keine Kopie (`world copy not sent`), b meldet `ext mismatch: partner ''`, verlässt die Sitzung, Welt unverändert. Zweimal gemessen, das zweite Mal nach 45 s Ruhe, damit keine Kopie des Beitritts dazwischen läuft |
| Schalterunterschied | nicht als eigener Fall | die Joinerin folgt immer dem Host-Fakt `mt_ext_on` (Code, `mp_ext_refresh`); ein Unterschied entsteht nur über die Erweiterungs-id, siehe B3 |

## Befunde

1. Behoben im Lauf, kein Fehler im Mod: `mp_lab_role` ohne Gewünschtes ist kein Abfrage-, sondern ein Setzbefehl; ein Aufruf ohne Wert hat beide Spiele auf Rolle off gestellt. Wiederhergestellt mit `lab.sh role a host` und `lab.sh role b join`. Kein Mod-Befund, aber eine Falle für das nächste Labor (`mp_lab_role` immer mit Wert).
2. AP5-Befund 1 (Joinerin bleibt nach Alleinabschluss von `together` auf Stufe 0) ist in diesem Lauf bei einer Trennung nicht mehr zu sehen: nach dem Wiederverbinden zieht `mp_exs_catchup` die Quest nach, ohne zweite Auszahlung.
3. Das Protokoll `gs.out` des Labors puffert: die Reihenfolge von Zeilen verschiedener Aufrufe ist verschoben (ein Beitritts-Weltstand erschien nach dem Abweichungs-Toast). Für die Reihenfolge das Zweitlauf-Verfahren (45 s Ruhe, Zeilenzahl vorher merken) nutzen.
4. Eine ältere Zeile in b's Log (`apply: copy skipped, the host's extension is not ours`) stammt aus einer früheren Sitzung eines anderen Laufs, hier nicht ausgelöst; sie belegt aber, dass der Anwendungsweg `mp_ext_snapshot_ok` real einmal durchlaufen wurde.

## Nicht geprüft (offen)

- Echter 5.5.0-Host (Binärstand ohne Erweiterung, `git archive 4ab804b`): nur nachgestellt über `mp_lab_ext_fake ""`; ein echtes Spiel mit alten Dateien braucht ein eigenes Spielverzeichnis (2,4 GB) und war bei dem Speicherstand der Maschine (mehrere Spuren laufen) nicht angezeigt. Offen: Host 5.5.0 sendet eine Weltkopie ohne `ext` im Kopf an eine neue Joinerin (Pfad `mp_ext_snapshot_ok`), wenn der Host das Feld nicht kennt.
- Fakten `mt_s1_done` und `mt_s1_hello_done` nach Speichern und Neuladen im Paar (nur Autosave-Ladung der Joinerin gemessen, Stand vor dem Abschluss).
- Windows, dritte Mitspielerin, Verbindungsabbruch genau im Zahlungsmoment (nur Trennung zwischen den Schritten).

## Zustand danach

Labor 3 aus den Sicherungen `backup-acc-on-*` wiederhergestellt (Datenordner a und b, `mistria-mods`, `assets.zip` wieder 6e4e437a; `diff -rq` leer). Beide Spiele und beide Relais beendet (`lab.sh stop`, nach PID). Keine Wildcard-Kills, kein Push, nichts veröffentlicht, kein Zweig außer `spike/ext-slice1` berührt.
