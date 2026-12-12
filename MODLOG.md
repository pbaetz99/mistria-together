# MODLOG – Mistria Together

## 12.12.2026 - PROD 1 Welle 2 nach release/1.0 gemergt, dazu B-01 und B-14 (r60)

- Gemergt: `release/5.5` `afc69e6` (5.5.13 bis 5.5.15, `5412e66`), `v6/s12b-steam-echt` (`0a77939`), `v6/s17b-sitzung-steam` (`fa48717`), dann die Steam-Quelle `mp_steam_flat_source` im Produktbau (`c94d513`), `v6/s16b-speicherkanal` (`68e1b13`). Version bleibt `1.0.0-dev`, `news_past` bis 5.5.15.
- Konflikte: `mp_ev_person_once` als Vereinigung (`chat`, `ahold`, `ahans`); Dorfbewohner behalten die 1.0-Sperre auf belegten Zellen und gleiten wie 5.5.15, ein Gleitschritt auf eine belegte Zelle beendet das Gleiten (Review). `mp_scan_storage` läuft auch in der Mine.
- C-Netzteil meldet beim endgültigen Steam-Stopp `wrong_code` wie das Relay (5.5.15). SEC-18: Diagnose-Bereinigung entfernt verklebte Schlüssel, auch vor dem Kürzen; `check-all` enthält jetzt `fuzz-smoke` und den Windows-Lader unter Wine. `test_setup_linux.sh` erwartet den englischen Abbruchsatz.
- Geprüft: check-all grün (net mit Fuzz und Wine, shim-spike), dotnet 843+20, 417 GML-Tests, gmlcheck, check-news; Labor 7 `inv.sh --lab --quick` grün und Sortierkiste mit Host in der Mine ohne Verdopplung. Reviews ohne offene CRITICAL/HIGH. Bericht `tests/lab/runs/2026-12-12-prod1-merge-welle2.md`.
- Offen: Shutdown-Haken ruft nach Zeitüberschreitung von `net_stop` trotzdem das echte Shutdown (MEDIUM), echtes Steam (Abend B).

## 12.12.2026 - S12b echtes Steam im Spielprozess: Sperre beim Beenden, Steam-Quelle (Zweig v6/s12b-steam-echt, Labor 7)

- Shutdown-Hook (Linux und Windows): Netzteil stoppen, `steam_dead` setzen, `steam_mu` höchstens 200 ms, etwa 1 s Steam-Callbacks (neue Sitzungsanfragen geschlossen), dann echtes `SteamAPI_Shutdown`. Ohne `steam_mu` bleibt das echte Shutdown aus; ein zweites Shutdown erreicht Steam nie. Beenden dauert etwa 1 s länger.
- Neu `native/net/steam_flat.c`: Steam-Quelle über die Flat-API des Spiels, Callbacks aus dem Ring des Laders. Nur Steam-Freunde bekommen eine Sitzung. `net_main.c` schließt nach dem Transport die Sitzungen des Adapters; die Quelle hängt der S17b-Block ein (beim Merge eine Zeile: `g_steam_src = mp_steam_flat_source`).
- Tests zuerst rot: Harness `sd-calls`/`sd-slowcall` (Beenden während Aufrufen), `test_steam_flat` (Ring beim Stopp, 1252). check-all net und shim-spike, Wine, dotnet 843+20, Brücke 4/4, Fuzz 10 min, Labor 7 LD1 10/10 grün, Merge-Probe gegen S17b ohne Konflikt. code- und security-reviewer ohne CRITICAL/HIGH. Bericht `tests/lab/runs/2026-12-12-s12b.md` mit Ablaufzettel Abend B.
- Offen: echtes Steam (Abend B), Windows nur unter Wine.

## 12.12.2026 - S17b Sitzung über Steam (Zweig v6/s17b-sitzung-steam, Labor 10, nicht gemergt)

- Netzteil im Spiel kann jetzt über Steam: Steam-Tür beim Host, Warten auf Einladungen (`steam_waiting`/`steam_off`), Einladen über `steam_friends.json`/`steam_invite_req.json`/`steam_invite_ack.json`, Annehmen mit `invite`. Dateiformate wie im Relay (`SteamInviteHost`, `SteamInviteListener`), neuer Teil `native/net/sess_steam.c`.
- Beitrittsrecht über das Feld `join` in `mp_control.json`: `code` (Standard), `friends`, `invite` (auch das alte `partner`). Unter `invite` antwortet die Steam-Tür nur Eingeladenen und der gemerkten Partnerin (`mp_steam_host_rule`); die UDP-Tür öffnet nur bei `code`, sonst `invite_only`. Wechsel gilt beim nächsten Beitritt.
- REGEL M2 bleibt: bei einer Einladung ist das Token der erste Schlüssel, der Join-Code nur Ersatz.
- Mod: Statustexte für altes Relay, gestopptes und fehlendes Netzteil („Koop-Teil fehlt“) und `invite_only`; Laborhilfen `mp_lab_invite`, `mp_lab_accept`.
- Geprüft: `test_sess_steam` 131 (zuerst rot), check-all, Mischbetrieb C/C# über die Attrappe in beiden Rollen, dotnet 843, 355 GML-Tests, Labor 10 zu zweit (Beitritt, Trennen, Einladen, Annehmen, Wiederbeitritt). code-reviewer und security-reviewer ohne CRITICAL/HIGH. Bericht `tests/lab/runs/2026-12-12-s17b.md`.
- REGEL Labor Netzteil im Spiel: vor jedem Start `shim.starting` und `net.running` löschen (`lab.sh stop` zählt als frühes Ende) und ein altes `mp_control.json` mit Port 7777 ersetzen.
- Offen: Host-Einladung von der Titel-Warteseite, Einladungs-Popup beim Gast im Spiel, Lobby-Werte und Standard für `join`, echtes Steam (S12b).

## 12.12.2026 - S16b Speicherkanal: `chan=mem` Standard, Datei nur Rückfall (Zweig v6/s16b-speicherkanal, Labor 8)

- Mod und Netzteil sprechen über den Speicherkanal; Rückfall auf Dateien beim Start oder im Betrieb automatisch, als WARN im Modlog und `chan` im Status; `chan_file: true` erzwingt Dateien. Netzteil folgt dem Kanal des Mods (`chan_dual.c`), Linux-Ladeteil reicht das Kanalpaar weiter.
- Labor 8 zu zweit grün: Beitritt, Weltkopie, Zustandsstrom, Trennen, Rückfall im Betrieb, Speicher nicht verfügbar → Datei (Relay). Rundreise mem 100/135 ms, file 101/135 ms (Median/p95, je 60). Beenden mit Netzteil 457 ms (Median frisch), nach langer Sitzung über 1 s auch ohne Netzteil.
- Der Dateiweg ist abgegrenzt und fällt in 1.0.0 weg; Liste im Bericht `tests/lab/runs/2026-12-12-s16b.md`.

## 12.12.2026 - PROD 1 Welle 1 nach release/1.0 gemergt, Version 1.0.0-dev (r60)

- Gemergt in dieser Reihenfolge: `v6/merge-55` (`1208f55`), `v6/s17a-sitzung-udp` (`44f95b2`), `v6/s12a-steam-attrappe` (`07f0e03`), `v6/s23a-steam-gates` (`ed03fef`), `v6/beta-kanal` (`521073c`). Konflikte nur in `MODLOG.md` (beide Einträge behalten).
- `MT_VERSION` und beide `manifest.json` auf `1.0.0-dev`; `mt_ver_newer` und `version_tuple` (Baukasten) zählen eine führende 1 als 1000; `news_for` 1.0.0-dev, der 5.5.12-Text wanderte nach `news_5_5_12`.
- Geprüft: check-all, dotnet 843+20, 355 GML-Tests, Labor 7 inv.sh --lab --quick grün. Bericht `tests/lab/runs/2026-12-12-prod1-merge-welle1.md`. Offen: `Upkeep.Renamed()` kennt 1.0 nicht.

## 12.12.2026 - AP1 abgeschlossen: Nachmerge 5.5.11 und 5.5.12 in v6/merge-55 (Labor 7)

- Merge `release/5.5` `678512b` (`328098c`): Gast-Stand nur mit Host, Rezepte und Kosmetik gemeinsam, Truhen-Sperre, Sortierkiste, Wecken und Kochen gemeinsam. Konflikte: `docs/v6/merge-55-konflikte.md` (Nachmerge).
- „Share recipes and cosmetics“ ist die Lobby-Regel `unlocks` (Schlüssel `share_unlocks`, Standard an), das Feld `shu` in `out.json` entfällt (R2, wie `chests`). Truhen-Sperre bleibt fest (Host-Einstellungen 1.2).
- Joinerin am Titel: erst ihr temporärer Stand dieses Hofs (S49), sonst der Gast-Stand nach Farm-ID (5.5.11).
- I9-ERROR `mt_xf_herb`: alter Gast-Stand von b aus dem Erweiterungslauf vom 08.12., seit 5.5.11 lädt Continue ihn nicht mehr. inv.sh grün, Rauchfälle grün. Bericht `tests/lab/runs/2026-12-12-prod1-ap1.md`.
- REGEL Labor: `mp_lab_role off` auf einem Gast-Stand öffnet seit 5.5.11 den Hinweis „This is <Host>'s co-op farm“; er bleibt nach dem Wiederbeitritt offen und schluckt Tasten (`mp_lab_popup no` schließt ihn). Geht der Host vor ihr aus der Sitzung, muss sie zum Titel.
- REGEL Labor: nach `restore-*.sh` erst `tools/deploy.sh`, sonst läuft der Mod aus der Sicherung.

## 12.12.2026 - S17a Sitzungskern UDP: Review-Funde behoben, Abnahme (Zweig v6/s17a-sitzung-udp, kein Labor)

- Host nimmt ein eigenes `out.json` nur, wenn es ein Zustand mit gültiger `player_id` ist; sonst bleibt der letzte gute (wie `RelayHost`). Ein neuer Host-Start trägt keinen alten Zustand mit (`host_has` wird beim Ende gelöscht).
- Altes Relay auch bei Ordnern mit Umlauten erkannt: `plat_upper_invariant` (Windows `LCMapStringEx`, invariante Locale, neuer KERNEL32-Import), Golden-Wert aus .NET (`A433F560A616D79F` für `C:\Users\Jörg\…\momi_mp`). Stopp ohne Sperre löscht `remote.json` des alten Relays nicht mehr; die Zeile „old relay is running“ kommt einmal.
- Log-Flut durch den Partner gebremst: „switched player_id“, „already in use“, „State update not sent“, „players packet is over“, „Could not hand the partner's state“ höchstens einmal je Minute.
- Wiederholung: vom Ausgang abgelehnter Zustand (beide Rollen) geht im nächsten Takt erneut, fehlgeschlagenes Schreiben von `remote.json` nach 1 s. Port über 65535 fällt auf den Standardport (vorher abgeschnitten, 65536 = beliebiger Port). Verbindungs-Text wird vor `set_room` kopiert. `mp_control_parse` hält den Join-Code nicht mehr in einer eigenen Stapelkopie. `_Static_assert` auf einen Partner.
- Tests zuerst rot: `test_session` (M1, Log-Flut, Label, Port, Wiederholung), `test_codec` (Stapelsonde, Produktbau), `test_plat` unter Wine (Golden-Hash, altes Relay mit `ö` im Pfad über `mpnet_start`). `make check-all` grün, Mischbetrieb C/C# in beiden Rollen grün, `dotnet test` 703 grün, `fuzz_json` 2 min ohne Fund. Zwei Reviews (code-reviewer, security-reviewer): keine CRITICAL/HIGH, Nachträge eingearbeitet. Bericht `tests/lab/runs/2026-12-12-prod1-ap3.md`.
- Offen: S13-Funde b–d in `diag.c`, Rückschrittboden (Plan Z. 676), Großschreibung nur für Latein gegen echtes .NET belegt.

## 12.12.2026 - Sicherheit M2: Abbruch nach dem Auth zählt als Fehlversuch (Zweig v6/s12a-steam-attrappe, kein Labor)

- Die Joinerin zählt über Steam jeden Abbruch nach ihrem Auth als Fehlversuch beim Host (Schweigen bis zum Timeout, „full“, Version, Bye), nicht nur `wrong_code`. Vorher bekam ein bösartiger Freund je Beitrittsversuch einen Rateversuch am Code ohne Strike. Gleich in C (`joiner_give_up`) und C# (`GiveUp`); vorhandener Zähler, nach 3 ist Schluss.
- Der C-Host sagt „full“ jetzt schon beim Hello, wenn der Platz belegt ist, nicht erst nach dem Auth (sonst sperrte sich eine Freundin mit richtigem Code nach drei Versuchen).
- REGEL für S17: Der erste Schlüssel beim Beitritt ist das Einladungs-Token, der Ersatz der Code, nie umgekehrt; der Schlüsselwechsel nach `wrong_code` zählt nicht.
- Bericht: Nachtrag in `tests/lab/runs/2026-12-12-prod1-ap2.md`, dort auch die Übertragung auf 5.5.

## 12.12.2026 - AP2 S12a: Steam-Schicht ohne echtes Steam fertig (Zweig v6/s12a-steam-attrappe, kein Labor)

- **Sitzungen schließen vor dem Shutdown (Lehre aus dem Relay-SEGV, `fix/5512-relay-segv`):** `mp_steam_api` hat jetzt `close` (CloseSessionWithUser). Der Transport merkt sich jede Gegenstelle, an die er gesendet oder von der er gelesen hat (höchstens 64, eine volle Liste schließt eine nicht mehr benutzte, nie Partner, offene Herausforderung oder laufenden Versuch), und schließt beim Stopp alle nach den Byes. Test `stop_closes_every_session` (zuerst rot: 67 Fehler ohne den Fix).
- **C gegen C# über die Brücke:** `relay/MistriaTogether.Relay.Tests/CNetSteamTests.cs` (`BridgeSteamApi` spricht die Datagramme von `labfake_msgs.c`) gegen `SteamHostListener` und `SteamClientTransport` in beiden Rollen: 150–200 KB je Richtung, falscher Code in beide Richtungen, Verlassen. Start: `native/net/tests/interop_steam.sh`.
- Testfix: Der Zwei-Prozess-Test stoppte den Host, bevor er das letzte Bye der Joinerin las (im Produktbau 21 von 30 Läufen ohne `CLOSED 1 0`); jetzt 300 ms Wartezeit.
- REGEL für S12b: Der `SteamAPI_Shutdown`-Hook stoppt zuerst den Transport, schließt auch selbst angenommene Sitzungen und lässt Steams Callbacks etwa 1 s laufen, erst dann das echte Shutdown (`docs/v6-inprocess-c-shim.md`, `steam.h`).
- Bericht `tests/lab/runs/2026-12-12-prod1-ap2.md`.

## 12.12.2026 - S23a: Gates A0.3/A0.4 unter Linux mit echtem Steam (Zweig v6/s23a-steam-gates, Host-PC, Labor 7)

- Neu: Messteil `native/shim-spike/measure.c` (`libmtmeasure.so`, nur Log, kein Netzteil) und `make test-measure` (zuerst gebaut, dann Fälle normal/during, Zeichenprüfung des Logs). Direktstart `tools/s23a-start.sh` für das echte Spiel mit `LD_PRELOAD`, ohne Änderung am Spielordner und ohne Steam-Startoption.
- Gemessen am echten Spiel (Freigabe E19): Callbacks über die Pumpe grün (Hauptthread, je Pumpe bis `false`), elf unbekannte IDs ohne Fehler, erste Pumpe 9 s nach `InitFlat`, minimiert 60/s. Zehn Minuten Steam aus einem zweiten Thread grün (längster Aufruf 6,2 ms). Beenden während laufender Aufrufe rot: SIGSEGV im zweiten Thread während des echten `SteamAPI_Shutdown`.
- Nicht gemessen: 1251/1252/337 (kein Sender), Titel sichtbar, Pause, Overlay (am PC war kein Bildschirm aktiv; dann zeigt das Spiel 1 Bild/s und pumpt 1/s).
- Rückbau: Spielordner (SHA256) und `saves/` unverändert, Relay unberührt; der Mod trug beim Start nur seinen neuen Standardschlüssel `share_unlocks` ein. Bericht `tests/lab/runs/2026-12-12-s23a.md`.
- REGEL: Kein Steam-Aufruf eines Nicht-Spiel-Threads darf das echte `Shutdown` überlappen; die Sperre im Shutdown-Haken ist Pflicht (gemessen, nicht nur vorsichtig). Der Pumpen-Haken muss 1 s Lücke im Dauerbetrieb aushalten.
- REGEL Messung: `pgrep -x FieldsOfMistria` trifft auch Laborkopien; das echte Spiel über `readlink /proc/PID/exe` erkennen.

## 09.12.2026 - S24a Raster: Haken statt Abfrage (Zweig v6/s24a-raster, Labor 6)

- `scan_grid` läuft nur noch nach einem Haken (`mp_grid_mark` heizt 180 Bilder) plus ein abschließender Vollscan; das 30-Bilder-Netz ist weg. Kalt alle 10 s eine Gegenprobe (`mp_grid_check`, schwerlastgetaktet, nicht in Pausen) und ein Vollscan vor jedem Raumwechsel (`game.room_transition_pre`); ihre Treffer sind Funde (`grid_unmarked`, Logzeile `[MT] grid … found`).
- Haken: `tool.targets`, `player.sword_swing_guard`, `spells.cast_done` (Wachstum, Regen, Feueratem), Wetteränderung (die Joinerin folgt dem Host-Wetter mit `set_weather`, das gießt), `mp_hook_dirty` für `subs`/`store`/`quests`/`animals`/`home`. Schalter `grid_hooks` (Standard an; aus = altes Netz).
- RH1 grün in beiden Rollen, auf beiden Seiten 0; Rot-Proben je Haken; RH2/RH3 (P3.5, P4.4, CA17) grün. K3 (Lage werkzeug) offen: der heiße Takt bleibt, eigener Schritt (Plan S24a Teil 2). Bericht `tests/lab/runs/2026-12-09-s24a.md`.
- REGEL: eine Rasteränderung ohne Haken wird erst von der nächsten Gegenprobe (bis 10 s) oder beim Verlassen des Raums gesendet und zählt als Fund; neue Schreibwege des Spiels bekommen einen Haken (Muster `mp_grid_mark`).
- REGEL Labor: Tische nimmt die Interaktion nicht ab, nur das Aufheben (Pick). Nach mehreren RH1-Läufen ist die Tasche voll (`mp_lab_give` gibt dann 0): `mp_lab_unfill`.

## 09.12.2026 - S49-2b: ihr temporärer Stand, Titelablauf der Joinerin, Review-Nachlauf (Zweig v6/s49-2b-tempstand, Labor 4)

- Gebaut (d572028): `mod/gml/MpFarmhandTitle.gml`. Die Joinerin startet am Titel nach dem Zustand ihrer Figur beim Host: `known` ihren temporären Stand dieses Hofs (Name gleich) oder New Game mit vorbelegter, gesperrter Erstellung; `new` New Game frei; `none` ihr temporärer Stand dieses Hofs, sonst ihr neuester Gast-Stand (Brücke bis S50); `ask` wartet auf die Rückfrage beim Host; `bad` startet nicht. Merker `temp`/`farm` in ihrer Beidatei, Etikett "Co-op visit", Hinweis beim Laden allein, Ruheregel (Abschnitt 7 ohne Dorfbewohner). Haken in `MpTitle.gml` (Stufe `fh`), `MpSaves.gml`, `MpMenu.gml`, `MpFarmhand.gml`. Der Mod löscht nie einen Stand.
- Review-Nachlauf (Befunde 3, 5, 6, 7): Ein Hof, der nie aus einer Datei geladen wurde (Host-New-Game), meldet `new` statt `none` (`mp_fh_loaded`), und sein `farm` kommt vor dem ersten Speichern aus `exact_save_path`. Die Rückfrage beim Host öffnet nicht über einer Szene, einem Gespräch oder einem Menü (`hud_should_show`, `PAUSE_STATUS`); solange er nicht antwortet, fordert sie alle 30 s eine Kopie an (vorher 6 s). Stufe `fh` liest den Relay-Status wie die Warteseite; ist der Host weg, geht sie zur Warteseite zurück und startet nie ohne ihn. Offline-Tests für die Hakenfunktionen (`farmhandtitle.test.js`, `farmhand.test.js`), zuerst rot.
- Fund im Labor, behoben: mit `farmhand` aus bei ihr galten ihre temporären Stände nicht mehr als Gast-Stand, sie bekam New Game. Ohne Hof (`farm` fehlt) zählt ein temporärer Stand jetzt als Gast-Stand.
- Gemessen: Prüfung ihrer Figur beim Host je Weltkopie 2,3 ms im Mittel, 2,8 ms höchstens (20 Läufe, `mp_lab_fht_checkcost`). Figur-Datei 142 KB, Schreiben 1,5 ms je Speichern (vorher 1,3 ms).
- Regel: `mt_modsave_write` (Rollenwahl, kein Spielspeichern) schreibt beim Host mit `farmhand` an den Block `fh`, obwohl keine Figur-Datei entstand; der Hinweis `fh_none_host` beim nächsten Beitritt sagt dann trotzdem das Richtige. Nicht geändert.
- Regel Labor: eine von Hand geschriebene `mistria_together.json` ohne `__config_version` setzt der Mod beim Start auf die Vorgaben zurück (TB1 rot im ersten Lauf, `farmhand` und `title_art` aus). Erst starten lassen, dann Schlüssel ändern. `tests/lab/inv.sh` schaltet `farmhand` am Ende aus.
- Regel Labor: ein frischer Hof spielt am zweiten Morgen eine Story-Szene auf dem Hof; K2 bis K4 von `inv.sh` laufen dann rot (Szene hält beide). Szene einmal durchlaufen lassen, dann erneut.
- Bedingungen vor dem Einschalten von `farmhand` im Live-Betrieb, Fortsetzung: (i) der Host reicht die ganze Figur an jeden Titel-Zustand mit selbst gemeldetem `c:`-Schlüssel (`mp_title_peer`), vorher nur an einen Partner in der Sitzung; wer die Kennung kennt, bekommt die Figur. (j) `s:`-Identität mit Salz und die Steam-Fälle von HS11 fehlen (kein Steam im Labor). (k) Ohne S50 ist ihr alter Gast-Stand im Zustand `new`/`known` nicht mehr erreichbar (nicht gelöscht). (l) Der Hinweis `fh_bad_host` nennt keinen Ausweg; der Mod löscht nie selbst.
- REFINE LATER: ihr `last_bed_used` auf `undefined`, wenn das Bett fehlt; Hinweis "Laden allein" erst nach dem Aufwach-Dialog; nach der Antwort des Hosts sofort eine neue Kopie statt bis zu 30 s warten; die lange Warteseite (`title_wait_open`) deckt mit dem eigenen Titel den unteren Rand des Logos ab (S56).

## 09.12.2026 - S56 nach release/1.0 (Zweig v6/s56-titel-rel, neu aus release/1.0, nur die S56-Commits)

- Neuaufbau statt Merge: `v6/s56-titel` hatte 9 fremde Commits aus `stab/5.5` mitgebracht (Review HOCH 1). Der neue Zweig nimmt nur S56 (die drei S56-Commits per cherry-pick ohne die Belegfotos, dazu die `try`-Stelle in `mt_titleart_close` aus 70bc4c7). `stab/5.5` bringt den Rest ueber `merge55` nach `release/1.0`.
- Review MITTEL 2: `mt_titleart_close` faengt einen Fehler beim Freigeben der Hintergrundflaeche ab (der Schritt in das Spiel darf nicht daran haengen).
- Review MITTEL 3: TB4 und der Titelkanal von S51 B2 (neu TB8: `lab_title.json` hinter dem Splash und auf dem eigenen Titel) mit `title_art: true` gefahren; der Laborschluessel bleibt aus, solange er fehlt (feste Klickstellen anderer Spuren).
- Review MITTEL 4/7: TB5 misst den S56-Anteil gegen das Mod ohne S56 (`BASEDIR`), das Planwort steht als eigene Zeile `PLANWORT TB5` und wird nicht als gruen gemeldet; `TESTS.md` und `tb.sh` stimmen ueberein. Die Atlasseite der Sprites wird auch bei Schalter aus geladen, darum ist an gegen aus nicht der S56-Anteil.
- Review MITTEL 5: Vertrag zwischen `MpTitle.gml` (eine Zeile) und `MpTitleArt.gml` steht im Kopf der Datei, in `docs/v6/s56/spike.md` und im Plan (S49, S51, S56). Eigene `ui.menu_opened`-Registrierung waere von der Reihenfolge in `MpBoot.gml` abhaengig, nicht sicherer.
- Review NIEDRIG 8: neuer Fall TB7 (Sprite logo, bg oder splash fehlt: Spieltitel, Spiel laeuft, ein Protokollhinweis). NIEDRIG 9: Belegfotos nicht mehr im Repo (`tb.sh` schreibt nach `<Labor>/tb-out`).
- Fund beim Neubau: TB1b (kein zweiter Splash nach der Welt) war leer: `lab.sh continue` trifft mit dem eigenen Logo den Knopf nicht, das Spiel blieb auf dem Titel. Jetzt Klick auf Continue (960, 342) nach 4 s Einblenden, Bild aus der Welt muss kein Titel sein.
- Abgelehnt, MITTEL 4 (Grafiken): Die Sprites aus `art/title-final/` gehen auf ausdrueckliche Entscheidung des Nutzers vom 08.12.2026 in 5.5.1 (Plan S56, Stand 22:50), `stab/5.5` liefert dieselben Dateien schon aus. Die Freigabe im Spiel durch Nutzer und Mitspielerin bleibt als offener Punkt der Abnahme.

## 12.12.2026 – 5.5.15 zusammengeführt und abgenommen (Zweig int/5.5.15 ab release/5.5 10e0c3d)

- Gemergt: `fix/5515-chest`, `fix/5515-strike`, `fix/5515-feeder-npc` (Konflikt nur in MODLOG), Version 5.5.15 (`bc3587b`, `news_text` mit drei Zeilen, 5.5.14 in `news_past`).
- Review der Truhen-Folgecommits (code-reviewer und security-reviewer, Gesamtdiff): keine CRITICAL/HIGH. Behoben in `0738d04`, je mit Test: Truhe auch bei `mp_local_only()` zu (Joinerin einen Tag voraus), „stale“ auch wenn `csortr` kam und danach die Verbindung abbricht, „stale“ sperrt nicht mehr, wenn der Weltabgleich aus ist.
- Offen aus dem Review (bestand schon vorher): Herstellen aus Truhen prüft die ausstehende Kopie nicht (`mp_hook_craft_guard`); `mt_sortbox_stale` je Truhe statt ein Flag; Antwort `bad` fehlt bei fehlendem Raster/Mine.
- Geprüft: 202 GML-Tests, gmlcheck 52, check-names, check-news, `dotnet test` 799 + 18. Labor 9 zu zweit, Bericht `tests/lab/runs/2026-12-12-abnahme-5515.md`. Laborhelfer `mp_lab_mine_enter`.

## 12.12.2026 – Fehlversuch-Regel im Steam-Beitritt (Zweig fix/5515-strike ab release/5.5 10e0c3d)

- Wer als Steam-Gastgeber auftritt, bekam mit der Auth der Joinerin einen Online-Versuch auf den Beitrittscode und konnte danach schweigen, „voll“ melden oder auflegen, ohne dass es zählte. Jetzt zählt jedes Ende nach der Auth (`_stage == Stage.Auth` in `GiveUp`) wie ein falscher Code; drei Fehlversuche beenden wie bisher, ein bewiesener Accept löscht. Eigenes Steam weg und Abbruch durch die Spielerin laufen über `End`/`_stop`, zählen nicht.
- „Voll“ meldet der 5.5-Host schon beim Hello (`SteamHostListener`), also vor der Auth: zählt nicht. Nur der Wettlauf (Platz zwischen Hello und Auth vergeben) meldet „voll“ nach der Auth und zählt einmal.
- Review-Fund M1: nach drei Enden sagte das Spiel „nicht erreichbar“ und das Relay versuchte nichts mehr; jetzt meldet das gesperrte Ende `wrong_code` („Farm neu wählen“).
- Test `AnEndAfterOurAuthCountsAsAWrongCode` (Schweigen, voll, Bye) zuerst rot, dann grün; Relay 799 + 18 grün. Version unverändert, nicht gemergt.

## 12.12.2026 – 5.5.15 Futterautomat und Dorfbewohner im Labor (Zweig fix/5515-feeder-npc ab release/5.5 10e0c3d)

- **Futterautomat:** Tageswechsel mit Host in der Mine und Verbindungsabbruch bei offenem Menü gemessen, grün (Sperre fällt nach 6 s). Same-Slot-Abweichung nach Offline-Änderung bleibt rot, ist aber Truhen-Spur (dort mit `bd04899` behoben), hier kein Eingriff.
- **Dorfbewohner:** Gleiten ging durch Wände (bis 230 px, 15 kollidierbare Zellen). Jetzt prüft `mp_npc_glide_free` `GRID.node_collideable` (Start- und Zielzelle ausgenommen), Entscheidung einmal beim Start (`glf`), neue `mp_npc_glide_step`; Laborhilfe `mp_lab_glide_probe`. Sprünge über 240 px am Dorfeingang nicht reproduziert, im Design.
- Geprüft: 189 GML-Tests, gmlcheck 52, code-reviewer ohne CRITICAL/HIGH, Labor 9/10. Bericht `tests/lab/runs/2026-12-12-feeder-npc-5515.md`. Version unverändert, nicht gemergt.

## 12.12.2026 – Hotfix 5.5.14: Sortierkiste verdoppelte Gegenstände (Zweig fix/5514-sortbox-dup ab release/5.5 78d2bf6)

- **Ursache (im Labor belegt, rot):** Der Host verschiebt die Stapel der Sortierkiste beim `csort` der Joinerin, aber `mp_tick` rief `mp_scan_storage` in der Mine (`LocationId.Dungeon`) nicht auf. Die geänderten Slots (Sortierkiste und Zieltruhen in anderen Räumen) gingen nie als `cslot` an die Joinerin: Host 22 Rüben in der Zieltruhe, bei ihr noch 21 in der Kiste (+1), sie nahm sie heraus, 22 doppelt. Gleiches gilt für den schlafenden Host (`mp_local_only`, der Tageswechsel setzt die Signaturen zurück).
- **Fix:** `mp_scan_storage` läuft auch in der Mine (Truhen sind dort nie, wohl aber in anderen Räumen; betrifft ebenso Kochen/Bauen aus Truhen in der Mine). `mt_sortbox_on_request` sortiert nicht, solange `mp_local_only()` gilt: Antwort `csortr` busy, der Inhalt bleibt in der Kiste. Die Antwort `csortr` hebt ihre Wiederöffnen-Sperre nicht mehr auf (die Slots folgen ihr erst im nächsten Tick), nur noch der Zeitablauf (3 s).
- Geprüft: `tests/gml/sortboxdup5514.test.js` (rot, dann grün), 177 GML-Tests, gmlcheck 52. Labor 8 zu zweit: Host in der Mine, Joinerin sortiert: vorher doppelt, nachher bei beiden 22 und Kiste leer; Rauchtest Sortierkiste (Joinerin und Host im selben Raum) grün. Bericht `tests/lab/runs/2026-12-12-sortbox-dup-5514.md`.
- **Nachtrag (HIGH aus dem Sicherheitsreview):** Ein spätes `csort` (Trennung, mehr als 3 s Lag) konnte auf Slots laufen, die die Joinerin inzwischen geändert hatte. Jetzt: `csort` geht nur mit verbundenem Partner hinaus (sonst Hinweis `sortbox_late`, die Gegenstände bleiben); ihre Sperre gilt für jede Truhe und hält bis zur Antwort `csortr` (danach 1 s Nachlauf für die Slots), bis zur Trennung oder 15 s (`MT_SORTBOX_WAIT_MS`); bei Trennung oder Ablauf ohne Antwort werden ihre noch ungesendeten `csort` aus der Ereignisliste entfernt und sie bekommt den Hinweis. Eigener Hinweis `sortbox_asleep` für den schlafenden Host (`slp` in `csortr`). Offen: Host hat sortiert, Antwort geht verloren, sie nimmt die Gegenstände offline heraus (bis zur nächsten Weltkopie möglich); Host antwortet bei ungültiger Kiste gar nicht (15 s Sperre statt 3 s).
- Ähnliche Pfade: Truhen-Sperre (`cuse`) und Futterautomat laufen über Ereignisse beziehungsweise den Raum, in dem der Host steht; dieselbe Lücke gibt es dort nicht.

## 12.12.2026 – Version 5.5.13 (int/5.5.13)

Enthält: Futterautomat gesperrt und Inhalt für beide gleich (`fix/5513-feeder-lock`), Tier hochheben bei der Joinerin gilt für beide (`fix/5513-animal-pickup`), Dorfbewohner ohne Springen/Verschwinden (`fix/5513-npc-rooms`), Restpunkte Neusetzen und Gleiten (`fix/5513-rest`). 174 GML-Tests, gmlcheck 52, check-news grün. Labor zu zweit über alles offen.

## 12.12.2026 – Restpunkte vor der Abnahme: Bewohner ohne Instanz, Gleiten, Rolle nach Join (Zweig fix/5513-rest ab int/5.5.13 3eaf8ea, Version unverändert)

- **Bewohner ohne Instanz wurden alle 0,85 s neu gesetzt:** Blieb nach einem Place ein Unterschied zur Zeile des Hosts bestehen (angekommen am Zeitplanpunkt, aber in einem anderen Raum als beim Host), wiederholte `mp_npc_join_tick` den Place bei jedem Durchlauf. Fix: `mp_npc_state_sig`/`mp_npc_placed_same`, ein Place für dieselbe Zeile gilt als erledigt, solange ihr Bewohner genau so steht (nicht für gefolgte, R7a). Labor 10 in 30 s: 498 Sets vorher, 1 nachher (Zustände nicht Bild für Bild gleich, Bericht).
- **Gleiten durch Wände:** `mp_npc_glide` gleitet nur über freies Raster (`mp_npc_glide_free`), sonst wird direkt gesetzt wie vorher. Nur offline geprüft.
- **Rolle `off` nach „Join a farm“:** kein Fehler. Die drei `control -> off`-Zeilen sind Schreibzugriffe der Adress- und Code-Fragen im Titel (nachgestellt); der 60-s-Fall ohne Weltkopie endet wie gedacht mit „Back to title“ (Rolle bis zum Klick `join`). Laborhilfe `mp_lab_guest`, kein Code-Fix.
- Hilfen: `mp_npc_diff` (Unterschied zur Host-Zeile, aus `mp_npc_join_tick` herausgezogen, Verhalten gleich), Feld `diff` in `mp_lab_npcs`.
- Geprüft: zwei neue Tests (zuerst rot), 174 Offline-Tests, gmlcheck 52 Dateien, code-reviewer ohne CRITICAL/HIGH, Labor 8 und 10, Bericht `tests/lab/runs/2026-12-12-rest-5513.md`.
- Offen: der letzte Commit (kein Sig bei gefolgtem Bewohner) nur offline; ein Sprung mitten im Gleiten, wenn das Ziel hinter eine Ecke wandert; was im ersten Abnahmelauf b auf `off` brachte, bleibt unerklärt.

## 12.12.2026 – Dorfbewohner bei der Joinerin: keine Sprünge mehr beim Loslassen, Betreten und Warten (Zweig fix/5513-npc-rooms ab int/5.5.12, Version unverändert)

Rest aus 5.5.12 (R3, Sprung beim Betreten, Innenräume und Tageszeiten ungeprüft). Im Labor 10 mit `mp_lab_npc_rec` gemessen, jetzt mit den Schreibzugriffen des Syncs in `npc_ev.json`. Drei Ursachen:
- **Sprung beim Loslassen (189, 482 px):** Beim Ende des Folgens blieb `simulated_distance_traveled` auf der Strecke des eigenen Weges davor (`interrupt_npc` setzt ihn nicht zurück). Der nächste Pfadwechsel setzt die Instanz um diese Strecke weiter (`PathfindingUtils.gml:52`). Fix: `mp_npc_setpos` und der Beginn des Folgens setzen ihn auf 0.
- **Sprung beim Betreten (35 bis 132 px):** Ihr Bewohner und der des Hosts stehen auseinander, weil der Raum beim Host nur Daten war. Fix `mp_npc_glide`: zu Beginn des Folgens 4 px je Bild zur Stelle des Hosts (Lücken bis 240 px, größere werden gesetzt).
- **R3 (Bewohner verschwindet oder springt vor ihren Augen):** Ihr Bewohner lief noch zum gleichen Ziel, die Datensimulation des Hosts meldete „angekommen“, nach 3 s (mit Host im Raum 0,3 s) wurde er per Drop und Platzieren gesetzt. Fix `mp_npc_walks`/`mp_npc_grace`: ungefolgt, nicht angekommen, gleicher Tagesplan, Instanz da: 45 s Frist (`MP_NPC_GRACE_WALK_MS`).
- Geprüft: `tests/gml/npcplay.test.js` (zuerst rot), 160 Offline-Tests, `tools/gmlcheck.sh` 52 Dateien, code-reviewer ohne CRITICAL/HIGH (MEDIUM behoben). Labor 10 vorher/nachher: Sprünge über 6 px im Dorf morgens 2 bis 5 je Lauf → 0, Gasthaus 56 px → 0, abends 0; Bewohner per `PLACE` im Blick entfernt 1 bis 3 → 0. Bericht `tests/lab/runs/2026-12-12-npc-5513.md`.
- Offen: Einige Bewohner ohne Instanz werden alle 0,85 s erneut gesetzt (unsichtbar, Ursache nicht gefunden); Gleiten ohne Hindernisprüfung; Läden außer dem Gasthaus nicht im Labor.
## 12.12.2026 – Tier hochheben bei der Joinerin gilt für beide (Zweig fix/5513-animal-pickup ab int/5.5.12 678512b, Version unverändert)

- **Ursache:** Hoftiere draußen laufen auf dem Host (`anp`). Hob die Joinerin eines hoch, sah das nur sie; beim Host lief das Tier weiter, und der Host konnte dasselbe Tier gleichzeitig hochheben. Das Absetzen (`adrop`, 5.5.8) setzte nur die Stelle.
- **Fix (`MpMutations.gml`):** Die Joinerin meldet das Hochheben als `ahold`. Der Host entscheidet wie bei `ipq`/`ipa`: hält er das Tier selbst, antwortet er `ahans ok:false` und sie setzt es wieder ab (ohne `adrop`). Sonst hält er einen Anspruch (`mp_animal_claim`): seine Kopie wartet außerhalb des Bildes (wie das Spiel ein Tier ohne Halter parkt), fehlt in seiner `anp`-Liste, und ein Spielzeug wird frei. Der Anspruch endet mit `adrop` (Tier steht bei beiden an der Absetzstelle), beim Wegfall der Verbindung, wenn ihr Zustand das Tier nicht mehr zeigt (neues Feld `ah` in out.json, 3 s Schonfrist) und beim Rollenwechsel; dann steht das Tier wieder an seiner alten Stelle. Hebt der Host dasselbe Tier im selben Augenblick, gewinnt er. Hält der Host ein Tier, sieht sie es wie bisher mit seiner Figur mitlaufen.
- **Laborfund, behoben:** Verbindet sich die Joinerin neu, während sie ein Tier hält, zerstört die Weltkopie das Tier; der Zeichenaufruf am Spieler lief ins Leere („expired instance“, Spielabsturz). `mp_animal_hold_clear` lässt vorher los (Weltkopie, Tageswechsel, Tier verkauft/in die Pension, Adoption zurückgenommen).
- Laborhilfen: `mp_lab_animal_hold` (hoch/ab), Pose-Ausgabe mit `claim`, `held`, `vis`. Neue Host-Regel gibt es nicht (keine neue Koop-Regel, nur Abgleich).
- Prüfung: 160 Offline-Tests (neu 6 in `animalpose.test.js`, zuerst rot), gmlcheck 52, code-reviewer 2 Runden (ein HIGH: abgelehntes `adrop` ließ das Tier geparkt, behoben; danach keine CRITICAL/HIGH). Labor 7 zu zweit: Bericht `tests/lab/runs/2026-12-12-animpick-5513.md`.
## 12.12.2026 – Inhalt des Futterautomaten bei der Partnerin (Zweig fix/5513-feeder-lock, Version unverändert)

- **Gemessen (Labor 9, rot):** Einlegen beim Host kam bei der Joinerin nicht an und umgekehrt. Der Futterautomat liegt im Kindgitter der Plattform; weder `mp_scan_grid` noch `mp_scan_storage` (`mp_node_home` findet ihn nicht) noch `csub` (nur Objekt-Ids) trugen seine Slots.
- **Fix im vorhandenen Weg:** Die Truhenschleife von `mp_scan_node_state` ist jetzt `mp_chest_scan`; für Plattformen schickt sie die Slots des Futterautomaten als `cslot` mit `sub: true` (tx/ty/oid der Plattform, wie `estate` bei der Ocarina-Statue). Der Empfang ist `mp_apply_cslot` (aus `mp_apply_event` herausgezogen, Truhen unverändert) und leitet bei `sub` über `mp_feeder_child` um. Der Host behält das letzte Wort wie bei Truhen: die Sperre hält beide aus dem Menü, `mp_chest_slot_race` löst Entnahme-Rennen, Einlegen ist last-writer-wins.
- **Labor 9 grün:** Einlegen a→b, b→a, Entnehmen beider Seiten, Neustart beider (Host aus Spielstand, Joinerin aus Weltkopie): gleicher Inhalt. Bericht `tests/lab/runs/2026-12-12-feeder-5513.md`.
- Geprüft: 160 Offline-Tests (`feeder5513.test.js`, zuerst rot), gmlcheck 52, code-reviewer APPROVE (Filter auf die Plattform übernommen).

## 12.12.2026 – Futterautomat gesperrt, Pausen-Anzeige geklärt, Tischlampe und Abprall im Labor (Zweig fix/5513-feeder-lock ab int/5.5.12, Version unverändert)

- **Futterautomat:** Wie Truhe und Verkaufskiste über die `cuse`-Ansprüche gesperrt (Hinweis `chest_busy`, gleichzeitig: Host behält, Joinerin schließt). `mp_chest_lock_kind` kennt `ObjectId.AutoFeeder`. Laborfund: Das Menü des Futterautomaten hat kein `node` (`Interact.gml` setzt nur `set_inventories`), die erste Fassung sperrte darum nicht. Neu `mp_chest_lock_menu_node` (`MpChests.gml`): `node` oder der Futterautomat aus `STORAGE_NODES` über `inventory == left`, einmal je Menü.
- **Pausen-Anzeige:** kein Fehler. `pz` kommt nur vom offenen Tagebuch (`Menu.Journal`); im Truhenlabor lag die Truhe auf einem von der Laborsteuerung geöffneten Tagebuch. Keine Codeänderung.
- **Labor 9:** Futterautomat F1–F3 grün, Tischlampe (`csub`) beide Richtungen und Wurf mit Abprall grün. Neue Laborhilfen `mp_lab_feeder_put/open`, `mp_lab_table_put/lamp`. Bericht `tests/lab/runs/2026-12-12-feeder-5513.md`.
- **Offen:** Der Inhalt des Futterautomaten wird nach Codelage nicht live übertragen (Kindgitter der Plattform, kein `cslot`); nicht im Labor gemessen.
- Geprüft: 156 Offline-Tests, gmlcheck 52, code-reviewer ohne CRITICAL/HIGH.

## 12.12.2026 – Version 5.5.12 (int/5.5.12)

Enthält: gemeinsames Aufwachen und Kochzeit (`fix/5512-wake-cook`), Lampen/Kamine und Werfen/Aufheben (`fix/5512-items`), Dorfbewohner bei der Joinerin (`fix/5512-npc`), Bett lädt Energie und Leben (`fix/5512-bed-rest`), „… is cooking“ (`fix/5512-busy-label`), What's new mit OK und je verpasster Version (`fix/5512-news-chain`), Sortierkiste (`feat/5512-sort-chest`) samt Abbau-Fix, Truhen-Sperre (`fix/5512-chest-lock`), gemeinsame Freischaltungen als Host-Schalter (`feat/5512-shared-unlocks`), Relay-Absturz beim Loslassen von Steam (`fix/5512-relay-segv`). 154 GML-Tests, Relay 796+18, gmlcheck 52, check-news grün. Labor zu zweit über alles offen.

## 12.12.2026 – Relay stürzt beim Loslassen von Steam ab (SEGV), Zweig fix/5512-relay-segv ab int/5.5.12, Version unverändert

Live-Befund: `mistria-relay` (5.5.10) heute fünfmal mit `status=11/SEGV` beendet (00:11, 01:33, 01:55, 01:58, 04:01), systemd startete neu.
- **Ursache (Beleg aus Kern und Journal):** Der abstürzende Thread ist bei allen fünf ein Thread von `steamclient.so` (gleicher Stapel `+0x1958…` ← `+0x2edc3b7`), nicht der Relay-Code. Er ruft eine virtuelle Methode auf einem schon freigegebenen Objekt auf (Kern 04:01: Objekt liegt in einem freien glibc-tcache-Block, Schlüssel 1398-mal im Kern). Jeder Absturz kam höchstens 1,5 s nach `SteamAPI_Shutdown` („letting go of Steam“ oder „Steam door closed“), während eine Steam-Sitzung mit der Partnerin offen war oder gerade aufgebaut wurde. 25 Shutdowns ohne Sitzung: kein Absturz. Zwei weitere mit Sitzung: Steam-Assertions „Invalid pipe handle“/„PostConnectionStateMsg failed“, also derselbe Netz-Thread nach dem Shutdown.
- **Fix:** `SteamworksApi` merkt sich jede Gegenstelle (Senden, angenommene Anfrage, Empfang). Vor `SteamAPI_Shutdown` schließt es jede Sitzung (`CloseSessionWithUser`, neue Pflicht-Funktion, in Linux- und Windows-Bibliothek des Spiels vorhanden) und lässt Steam 1 s lang Frames laufen; neue Sitzungsanfragen in dieser Zeit und Anfragen von Nicht-Freunden werden geschlossen statt liegen gelassen. Shutdown läuft auch, wenn das Schließen scheitert.
- Geprüft: `SteamShutdownTests` (3, mit falscher Flat-API, zuerst rot), 796 + 18 Tests grün, Release-Bau linux-x64 und win-x64 ohne Warnungen, code-reviewer (keine CRITICAL/HIGH) und security-reviewer (HIGH „Anfrage während des Schließens“ behoben). Bericht im Projektordner: `tests/lab/runs/2026-12-12-relay-segv.md`.
- Offen: kein Nachstellen mit echter Steam-Sitzung (braucht zweites Steam-Konto, Nutzer spielte). Abnahme: Spiel mit verbundener Partnerin mehrmals schließen bzw. Steam-Häkchen abwählen, Journal auf SEGV und Assertions prüfen. Die 1 s ist geschätzt; ist die Partnerin nicht erreichbar, kann Steam länger nachlaufen.
## 12.12.2026 – Rezepte und Kosmetik gemeinsam, als Host-Schalter (Zweig feat/5512-shared-unlocks ab int/5.5.12, Version unverändert)

Nutzerwunsch: „rezepte und cosmetics etc sollen gemeinsam unlocked werden (schaltbar als host)“. Neue Zeile „Share recipes and cosmetics“ im Co-op-Menü, Standard an, gebaut wie „Allow chests anywhere“ (Konfig `share_unlocks`, Feld `shu` in out.json, die Joinerin folgt und sieht die Zeile gesperrt).
- Geteilt werden: gelernte Rezepte (Kochen, Basteln, Möbel; `recipe_unlocks`), Kleidung und Kosmetik (`cosmetic_unlocks`), Tier-Kosmetik und Tiervarianten, Haustier-Kosmetik und -Fell, Lieder. Sie liegen im eigenen ARI jeder Spielerin (eigener Spielstand), die Weltkopie trägt sie nicht.
- Weg (`MpUnlocks.gml`): Die Weltkopie trägt die Schlüssel des Hosts (`progress.unl`). Die Joinerin übernimmt sie und hält sie als Basis, ihre eigenen schickt sie mit der nächsten Abfrage (`p_ul`). Danach sendet jede Seite einmal je Sekunde, was neu ist. Mengen werden nur vereinigt, nie gekürzt. Schalter aus: keine Basis, kein Senden; wieder an: einmal alles in beide Richtungen.
- Nicht geteilt: Herzen, Fertigkeiten, Perks, Zauber, Date-Orte (je Spielerin seit 5.5.8) und das Verlobungsring-Rezept (der Antrag sperrt es wieder, AriUtils.gml:642).
- Doppelte Belohnungen: Die Spielprüfungen (`ari_has_recipe_anywhere`, `ari_has_cosmetic_anywhere` u. a.) sehen jetzt die gemeinsame Menge und geben keine zweite Rolle. Die Quest-Beute der Partnerin (`p_ql`) überspringt bekannte Rezeptrollen sowie Tier-, Haustier-, Fell- und Lied-Freischaltungen (`LiveItem.purchasable`).
- Geprüft: `tests/gml/unlocks.test.js` (zuerst rot), 122/122 Offline-Tests, gmlcheck 51 Dateien, Locale-TOML gültig. code-reviewer: keine CRITICAL/HIGH; MEDIUM (Basis lief ohne Partner weiter, Gelerntes während eines Abrisses ging erst mit der nächsten Kopie raus) und LOW (Fell-Schlüssel ohne Obergrenze) behoben. Labor 10: Bericht `tests/lab/runs/2026-12-12-unlocks-5512.md` im Projektordner.
- Laborhilfen: `mp_lab_unl` (has/learn/toggle/free), `mp_lab_save_here(true)` schreibt den Autosave, den der Gast-Beitritt lädt.

## 12.12.2026 – Abgebaute Sortierkiste nimmt Markierung und Namen mit (int/5.5.12)

Nutzerwunsch: Eine neue Truhe an der Stelle einer abgebauten Sortierkiste wurde wieder Sortierkiste (Markierung hing an der Zelle). Jetzt löscht der Grid-Scan beim „gone“ einer Truhe ihre Sortier-Markierung und ihren Namen (`mt_sorter_cell_gone`, `MpSorter.gml`) und schickt `csbox`/`clabel` aus an die Partnerin. Test `tests/gml/sortboxgone.test.js`; Labor offen (kommt mit der 5.5.12-Abnahme).

## 12.12.2026 – Truhen-Sperre wie in Stardew (Zweig fix/5512-chest-lock ab int/5.5.12, Version unverändert 5.5.11)

Nutzermeldung: „zwei spieler können nie gleichzeitig verkaufstruhe bzw die gleiche chest öffnet... seems like items are disappearing“.
- **Ursache (Labor belegt):** Truhenänderungen gehen als ganzer Slot (`cslot`, `MpMutations.gml`). `mp_chest_slot_race` fängt nur „beide nehmen vom selben Stapel“ ab. Legen beide gleichzeitig in denselben leeren Slot, überschreibt jede Seite den Slot der anderen. Beleg: a legt 5 Stein, b 5 Holz in Slot 2. Danach steht bei a Holz und bei b Stein, und a hat seine 5 Steine verloren. Bei offenen Truhen passiert das ständig, weil beide den ersten freien Slot füllen.
- **Fix:** Eine Truhe oder Verkaufskiste, die die Partnerin offen hat, öffnet nicht. Stattdessen kommt der vorhandene Hinweis „{} has this chest open. Try again in a moment.“ (`chest_busy`). Auf Wunsch der Koordination ist das auf den `cuse`-Ansprüchen der Sortierkiste gebaut (`mt_claims`), es gibt kein zweites Feld. Neu ist: Der Anspruch deckt auch die Verkaufskiste ab (`mp_chest_lock_kind`). Die Sperre gilt nur, solange die Partnerin da ist, und fällt bei Trennung oder veraltetem Zustand sofort (`mp_partner` undefined), nicht erst nach 15 s. Öffnen beide gleichzeitig, behält der Host die Truhe und das Menü der Joinerin schließt (`mp_chest_lock_tick`). Vor dem Freigeben (`cuse` aus) wird der Truhen-Scan geleert (`mp_grid_flush`), damit die letzten Slots vor der Freigabe ankommen. Sonst könnte die Partnerin auf alten Slots öffnen, weil der heiße Scan Truhen nur alle 9 Bilder ansieht.
- Geprüft: `tests/gml/chestlock.test.js` (zuerst rot), 147/147 Offline-Tests, gmlcheck 51 Dateien, code-reviewer zwei Runden ohne CRITICAL/HIGH (MEDIUM behoben: Flush-Reihenfolge, Fehler im Flush hält Freigabe und Sortierkiste nicht auf). Labor 8 zu zweit grün (Truhe und Verkaufskiste gesperrt, gleichzeitig: Host behält, nacheinander: Summen stimmen, Trennung: Sperre fällt). Bericht im Projektordner: `tests/lab/runs/2026-12-12-chestlock-5512.md`.
- Offen: Futterautomat (Storage-Menü ohne Truhenknoten) ist nicht gesperrt. Basteln aus Truhen ohne Menü läuft weiter über `mp_chest_slot_race`.
## 12.12.2026 – Sortierkiste (Zweig feat/5512-sort-chest ab int/5.5.9, Version unverändert 5.5.11)

Nutzerwunsch, Plan `plans/sort-chest-5.5.md` (E0–E2).
- E0: Sortierer aus `feat/p1-sorter` (`a0343c6`, `06af9c5`) übernommen. Konflikte in `MpMutations`/`MpWorld` nur auf die Sortierer-Zeilen gelöst (Chat und Farmhand gibt es auf 5.5 nicht). Eigene Namensprüfung `mt_sorter_label_bad` statt `mt_chat_bad`, Truhen-Scan per `mp_hook_dirty("store")` statt `mp_grid_mark`, `mt_text_popup` mit optionaler Breite.
- E1: In „Chest tools“ steht „Make sort chest“ bzw. „Stop sorting“. Beim Schließen verteilt die Sortierkiste ihren Inhalt auf die Truhen aller Räume, die den Gegenstand schon enthalten (erst gleicher Raum, dann größter Stapel). Volle Truhen geben an die nächste weiter, der Rest bleibt in der Kiste. Sortierkisten füllen sich nicht gegenseitig. Kern `mt_sortbox_move`/`mt_sortbox_targets_for` mit Offline-Tests (zuerst rot).
- Koop: Nur der Host verschiebt. Die Joinerin schickt `csort` nach `mp_grid_flush`, damit ihre eigenen `cslot` zuerst ankommen. Der Host antwortet mit `csortr` für ihren Hinweis. Eine Truhe, die jemand offen hat (`cuse` oder das eigene Menü), ist kein Ziel. Ist die Kiste selbst offen, gilt „busy“. Ihre Kiste bleibt bis zur Antwort (höchstens 3 s) zu (Review-Fund: Einlage und Verschiebung im selben Slot). Markierung über `csbox`, Weltkopie und Sidecar (`csbox`), Namensschild „Sort chest“.
- E2: Das Truhensymbol gilt als Kategorie (Vegetable/Fruit → `crop`, Flower, Fishing → `fishable`, Insects → `bugs`, Mining → `ore`, Forage → `forageable`), nach den Truhen, die den Gegenstand schon haben. Das Symbol geht als `cicon` zur Partnerin, die Weltkopie trägt es schon (Spiel-Serialisierung).
- Hinweise nur in `eng.toml`: „Sorted 24 items into 3 chests.“, Rest, nichts zu sortieren, Partnerin hat eine Truhe offen. Eine leere Kiste bleibt still.
- Laborfund (E0): „Close“ in „Chest tools“ beendete das Spiel, weil die Option keinen Callback hatte. Behoben. Die Knopftexte waren zu lang und heißen jetzt „Store bag items“, „Make sort chest“ und „Stop sorting“.
- Geprüft: 110 Offline-Tests, gmlcheck 51 Dateien, code-reviewer (keine CRITICAL/HIGH; MEDIUM Icon-Echo und Wiederöffnen behoben). Labor 9 zu zweit grün: Host sortiert, Joinerin sortiert, volle Zieltruhe, Truhe im Haus, Symbol als Kategorie und Symbol in beide Richtungen, Sortierkiste bzw. Zieltruhe bei der Partnerin offen. Bericht im Projektordner: `tests/lab/runs/2026-12-12-sortchest-5512.md`.
## 12.12.2026 – „What's new“ mit OK bestätigen, verpasste Versionen nacheinander (Zweig fix/5512-news-chain, für 5.5.12)

Nutzerwunsch: „whats new muss bestätigt werden nach update … wenn mehrere updates hintereinander geskippt, mehrere whatsnew anzeigen“. Der Merker `changelog_seen.json` wird jetzt erst bei OK geschrieben (vorher beim Öffnen); anders geschlossen kommt das Fenster beim nächsten Start wieder. Jede verpasste Version bekommt ein eigenes Fenster, älteste zuerst, höchstens 5 (`MT_CLOG_MAX`). Texte alter Versionen in `eng.toml`: `news_past` (Liste) und `news_5_5_X`. **Beim Release:** alte `news_for`/`news_text` als `news_<ver>` sichern und die Version an `news_past` anhängen. Ohne Merker (alte Installation) nur die aktuelle. Test `tests/gml/newschain.test.js`, 89 Offline-Tests, gmlcheck grün; Labor offen.
## 12.12.2026 – Anzeige „… is cooking“ statt „… is in a cutscene“ (Zweig fix/5512-busy-label, für 5.5.12)

Nutzerwunsch: „kochen usw.. wird immer als cutscene angezeigt soll als ... is cooking angezeigt werden“. Kochen, Schmieden und Holzarbeit laufen im Spiel als Szene `crafting` (`CraftingMenu.gml:963`), die Fertigkeit steht auf der Mist-Tafel (`skill`, Z. 959). Neu: Feld `csk` im Zustand (Fertigkeit während `crafting`), Anzeige „{} is cooking/smithing/woodworking/crafting“ (`mp_ind_craft_key`). Dazu: Die Pausen-Anzeige gilt jetzt für beide Richtungen (`pz` der Partnerin, passend zur Pause für beide). Test `tests/gml/craftlabel.test.js`, 87 Offline-Tests, gmlcheck grün; Labor offen.
## 12.12.2026 – Im Bett warten lädt Energie und Leben (Zweig fix/5512-bed-rest, für 5.5.12)

Nutzerwunsch: „alleine schlafen läd energie und level balken langsam auf wie in stardew“. Wer im Bett auf die Partnerin wartet, bekommt alle 2 s 2 % der maximalen Energie und des Lebens (mindestens 1), voll in unter 2 Minuten (`mp_bed_rest`, `MpDay.gml`). Direkt geschrieben statt über `set_stamina`/`set_health`, damit kein Heil-Blitz mit Ton alle 2 s; die Vitalsleiste wird mitgezogen. Test `tests/gml/bedrest.test.js`, 87 Offline-Tests, gmlcheck grün; Labor offen.
## 12.12.2026 – Dorfbewohner bei der Joinerin: kein Ruckeln, kein Hängen an Türen, kein Sprung beim Loslassen (Zweig fix/5512-npc ab int/5.5.9, Version unverändert)

Nutzermeldung: „npcs glitchen noch bei joiner etwas“. Im Labor 10 Bild für Bild gemessen, mit der neuen Laborhilfe `mp_lab_npc_rec` (schreibt `npc_rec.json`). Drei Ursachen:
- **Ruckeln:** Der Wiedergabetakt lief nach der rohen Schrittuhr des Spiels, und die kommt ungleichmäßig (33 ms, dann 3 ms). Die Bewohner des Hosts bewegen sich pro Bild gleich weit. Bei der Joinerin standen gefolgte Bewohner deshalb ein Bild still und machten im nächsten einen Doppelschritt, rund 99 Mal je 1000 Laufbilder (Host 0 bis 2). Fix `mp_npc_play_tick`: Der Takt läuft mit der geglätteten Bildzeit und wird höchstens 2 ms pro Bild zur Wanduhr gezogen. Ab 120 ms Abstand wird er sofort gesetzt.
- **Hängen an Türen:** Geht ein Bewohner des Hosts in eine Tür oder über den Rand, schickt der Host ihn nicht mehr. Bei ihr blieb er mit Laufanimation auf dem letzten Punkt stehen, bis die nächste volle Probe kam (gemessen 1,1 bis 3,9 s). Fix `mp_npc_probe_gone`: Fehlt ein vorher gesendeter Bewohner, wird die Probe sofort voll.
- **Sprung beim Loslassen:** Unterschied sich der Tagesplan, solange ein Bewohner gefolgt wurde und der Bewohner des Hosts lief, wurde das Setzen abgelehnt und gemerkt. Im Moment, in dem der Host den Raum verließ, wurde es als Drop und Platzieren nachgeholt, also als Sprung quer durch den Raum (gemessen 40, 72 und 487 px). Fix R7a: Ein gefolgter Bewohner übernimmt den Tagesplan des Hosts jetzt immer als reinen Zustand, auch wenn dessen Bewohner läuft (`docs/PLAN-NPCSYNC2-ROOTCAUSE.md` R7, Nachtrag).
- Geprüft: `tests/gml/npcplay.test.js` (zuerst rot), 91/91 Offline-Tests, `tools/gmlcheck.sh` 50 Dateien, code-reviewer ohne CRITICAL/HIGH (MEDIUM Anlaufphase des Takts behoben). Labor 10 vorher/nachher: Bericht `tests/lab/runs/2026-12-12-npc-5512.md` im Projektordner.
- Offen: Ein Bewohner in ihrem Raum, den keiner führt (Host woanders), wird nach 3 s Abweichung weiter wie bisher gesetzt, sichtbar als Sprung (R3). Betritt der Host ihren Raum, springen dort ihre eigenen Bewohner auf seine Stelle, wenn ihre Tätigkeiten auseinanderliefen (gemessen bis 323 px).
## 12.12.2026 – Lampen und Kamin für beide, Werfen und Aufheben ohne Verdopplung (Zweig fix/5512-items ab int/5.5.9, Version unverändert)

Nutzerwünsche: „items status.. zb fireplace on off sync“, „item throw und pickup zwischen spielern verbessern“.
- Gemessen vorher (Labor 4): Kamin wurde nicht abgeglichen. Ein geworfener Stapel kam erst nach der Landung beim Partner an, 1,3 bis 1,6 s nach dem Wurf, davon etwa 1 s Flugzeit, aber an derselben Stelle. Bei gleichzeitigem Aufheben bekamen ihn beide, der Joinerin wurde er danach wieder aus dem Rucksack genommen (Spiel-Log 3× „host picked up the same stack; gave back“).
- Schaltbare Objekte: alle 119 Objekte mit `interaction_turn_on` (Lampen, Kamine, Öfen, Kerzen, Feuerschalen, Lichterketten, Fenster, Schneekugeln, Blasenmaschinen, Thron) haben dasselbe Feld `is_on`. Neues Ereignis `lon` (`mp_lon_check`, `mp_apply_lon`): der Renderer wird aus `is_on` neu aufgebaut (Licht, Feuerton), Schaltgeräusch beim Partner. Nach einem Schalten der Joinerin schickt der Host seinen Stand zurück, er hat das letzte Wort. Auf Tischen zählt `is_on` in `mp_housing_sub_sig`, das vorhandene `csub` trägt es. `is_on` speichert das Spiel mit dem Objekt, Weltkopie und Neustart behalten es.
- Aufheben: Bei der Joinerin wartet der Magnet (`chase_player`) auf das Ja des Hosts (`ipq`/`ipa`). Der Host sagt nein, wenn er den Stapel selbst aufgehoben hat, sonst nimmt er seine Kopie weg wie bei ihrem Aufheben. Ein Stapel in der Luft bekommt die Kennung seines Landepunkts und geht sofort raus; prallt er ab, wird er an der echten Stelle neu gemeldet.
- Geprüft: `tests/gml/items5512.test.js` (zuerst rot), 97 Offline-Tests, gmlcheck 50, code-reviewer (keine CRITICAL/HIGH, Befunde behoben). Labor 4: Kamin a→b und b→a ≤ 0,2 s, nach Neustart und Weltkopie aus; Wurf beim Partner 0,23 bis 0,44 s nach dem Wurfbefehl am selben Fleck; Aufheben in beide Richtungen; 8× gleichzeitiges Aufheben, je genau eine bekam den Stapel, keine Rücknahme. Bericht `tests/lab/runs/2026-12-12-items-5512.md` im Projektordner.
## 12.12.2026 – Nachtrag: Figur steht hinter dem Morgenbild still (Zweig fix/5512-wake-cook, `801a10f`)

- Solange „Waiting for …“ steht und das Spiel nichts zeigt, wird die Figur wie beim Bett-Warten auf `PlayerState.Dummy` gesetzt, aber nur aus `Default` (eine Bemerkung oder Szene behält sie). `mp_wake_hold_free` gibt sie auf jedem Ende-Weg frei (beide bereit, Abbruch, Solo, Rest der Vornacht), aber nur, wenn dieses Warten sie gesperrt hat und sie noch `Dummy` ist. Die Tastenhilfe unten links (`GLYPH_GUIDE.canvas`) ist dabei aus und kommt mit dem Ende oder einer Spielanzeige zurück.
- Geprüft: 2 neue Offline-Tests (`mp_wake_lock_due`, `mp_wake_unlock_due`), 95/95 grün, gmlcheck 50. Labor 8: Bett zu zweit, beide Warten enden in 0,2 s. Bett plus Abbruch: Host im Warten, Taste rechts 1,5 s, keine Bewegung, keine Tastenhilfe. Nach dem Ende 122 px gelaufen. Danach restore.

## 12.12.2026 – Gemeinsam aufwachen ohne Zeitlimit, Kochen-Zeitsprung für beide (Zweig fix/5512-wake-cook ab int/5.5.9, für 5.5.12)

Nutzerwunsch: „waking up ist bei joinerin immernoch verzögert … gezwungenermassen gleichzeitig aufstehen und aufeinander warten“ und „cooking time skips booth“.
- Ursache Wecken: W10 hält nur bis zum Ende der Tageskette (`ew`). Danach wacht die Joinerin in ihrer eigenen Kopie auf. Erst dann fordert `mp_joiner_day_tick` die Weltkopie des Hosts an, denn während des Tagesendes sperrt `mp_world_is_busy` das. Die Kopie kam im Labor rund 3 s später und lief hinter „Waking up…“ ein, während der Host schon spielte. Dazu ließ W10 nach 180 s allein weiterlaufen.
- Fix (`MpDay.gml`): Ab `end_sequence` steht ein schwarzes „Waiting for …“ (`global.mp_wake`). Es bleibt nach dem Ende der Kette stehen, bis beide Morgen bereit sind. Neues Zustandsfeld `wr` (`MpManager.gml`) mit dem Tag, dessen Morgen bereit ist: beim Host der neue Tag, bei der Joinerin erst die angewandte Kopie dieses Tages. Ohne „Sync world“ ist sie sofort bereit.
- Wann das Warten endet: Es gibt kein Zeitlimit, solange die Verbindung steht. Bei Abbruch, Rolle Solo, fehlendem Partnerzustand (andere Erweiterung) oder Verlassen der Welt endet es sofort. Zeigt das Spiel etwas (Bemerkung nach Ohnmacht, Szene, Esc-Menü), wird das Bild ausgeblendet und kommt danach wieder. Ein Rest aus der Vornacht wird ersetzt.
- Kochen: `CraftingMenu.run_post_sequence` wird gewrappt (`mp_cook_hook_tick`, MpBoot). Bei Kochrezepten (`RecipeContext.Cooking`) springt die Joinerin nicht selbst, sondern sendet das Ereignis `cjmp {t, cal}` über die Ereignisliste (Quittung per `ea`, einmalig per `mp_ev_person_once`). Der Host springt nur am selben Tag, nur vorwärts und höchstens bis 2:00 (`mp_cook_jump_target`), also idempotent. Ihre Uhr folgt seiner. Kocht der Host, folgte sie schon vorher (unverändert). Ohne Partner springt sie lokal wie im Solo.
- Andere lokale Zeitsprünge, nicht umgesetzt:
  - Rezepte mit Dauer in anderen Werkstätten über denselben Pfad (`pay_component_costs`, falls dort eine Dauer steht)
  - Szenen-Ende `end_time_jump` (Mist.gml:947, cutscenes.toml)
  - Mist-Skriptfunktion `__clock_jump` (Std.gml:997)
  - Verschlafen um 10:00 (wird mit Partner schon verworfen, `mp_clock_jump`)
  - Laden eines Spielstands (`LoadGame.gml:59`)
  - Debug-Konsole
- Geprüft: Offline zuerst rot, danach 93/93 (`tests/gml/daywake.test.js` neu, 7 Tests), gmlcheck 50. `code-reviewer` meldete 1 HOCH (Joinerin ohne „Sync world“ blieb für immer schwarz) und 2 MITTEL (Rest-Hold blockiert die nächste Nacht; Partnerzustand fehlt), alle behoben. Eine Zeitgrenze für eine Kopie, die nie kommt, gibt es bewusst nicht (Nutzerwunsch): Ausweg sind Esc, Solo oder ein Abbruch.
- Labor 8 (Bericht `tests/lab/runs/2026-12-12-wake-cook-5512.md`): Bett, Ohnmacht und Abbruch sind grün, beide Wartebilder enden in derselben 0,2-s-Abfrage. Kochen der Joinerin und des Hosts ist grün. Laborfund: Der Wartetext lag hinter der schwarzen Fläche, behoben in `bd06ba8`. restore OK.
- Offen: nicht gemergt, Version unverändert. Hinweis-Glyphe und laufende Figur: erledigt im Nachtrag `801a10f`.

## 12.12.2026 – Alte Weltkopie blockiert Solo nicht mehr (für 5.5.11)

Laborfund 5.5.10-Abnahme (Fund 1): Solo-Continue lud ihr Backup als Joinerin und wandte ein `mp_apply_world` vom 08.12. aus einer abgebrochenen Sitzung an, danach nach 60 s zurück zum Titel. Fix: `mt_title_drop_stale_copy` löscht die Kopie einmal beim Aufbau des Titels, wenn kein Join-Ablauf läuft. Nebenbefund: „Your partner's farm didn't arrive“ beginnt jetzt groß. Test `tests/gml/stalecopy.test.js` (zuerst rot), 86 Offline-Tests, gmlcheck grün; Labor offen (pausiert).

Version 5.5.11 gesetzt (5.5.10 ging als einzelner Hotfix von release/5.5). Enthält dazu Einladen im Titel (feat/title-invite-5510) und den Pause-Fix für beide (cherry-pick `da53b1e`).

## 12.12.2026 – Pause: Zeit steht für beide, beide laufen (5.5.10)

Nutzerwunsch: Wer Esc drückt, hält die Zeit für beide an, die andere Figur bleibt beweglich. Beide senden `pz`, wenn ihr Esc-Menü offen ist (`mp_pause_menu_open`); der Host hält bei ihrem `pz` seine Uhr mit `mp_clk_hold` (wie die Joinerin bei ihm), ihre Uhr folgt seiner. Veraltete Partnerzustände zählen nicht (Filter in `mp_read_state`), ein Abbruch hält die Uhr nicht fest. Test `mp_pause_partner_says`, 68 Offline-Tests, gmlcheck grün; kein Labor (pausiert auf Nutzerwunsch).

## 12.12.2026 – Release 5.5.10 (Hotfix: Pause, Warten im Titel)
## 12.12.2026 – Steam-Freund direkt aus dem Titel einladen (Zweig feat/title-invite-5510 ab int/5.5.9, Version unverändert)

Nutzerwunsch: im Co-op-Titelmenü Spieler direkt einladen. Auf der Warteseite des Hosts („Waiting for your partner...“) steht mit „Play over Steam“ rechts neben „Back“ der Knopf „Invite a Steam friend“ (E/A). Er öffnet dieselbe Freundesliste wie Einstellungen → Co-op (`mp_invite_open`), die Wahl schreibt `steam_invite_req.json`.
- Im Titel gibt es kein Toast-Menü (Game.gml legt es erst in der Welt an) und kein Einstellungsmenü: `mp_invite_note` zeigt Hinweise in der Welt weiter als Toast, im Titel als Zeile unter dem Wartetext; die Liste bekommt dort ihren eigenen Pilot. `mt_title_wait_tick` ruft für den Host `mp_invite_ack_tick` (mt_frame läuft im Titel nicht).
- Laborfund: zwei Popups übereinander zeichnen sich verschränkt (Text der Warteseite lief durch die Liste). Die Warteseite blendet sich aus, solange die Liste oben liegt, und schließt sich erst danach (kommt die Partnerin währenddessen).
- Ohne „Play over Steam“ kein Knopf. Steam nicht erreichbar (keine `steam_friends.json`): Hinweis `invite_no_steam` wie im Spiel. Keine neuen Texte.
- Geprüft: `tests/gml/titleinvite.test.js` (zuerst rot), 83/83 Offline-Tests, `tools/gmlcheck.sh` 50 Dateien, code-reviewer (keine CRITICAL/HIGH; LOW: altes `inv_wait` nach Back behoben). Labor 10 nur Instanz a, Freundesliste und Antwort von Hand: Bericht `tests/lab/runs/2026-12-12-title-invite.md` im Projektordner. Kein echter Steam-Versand.
## 12.12.2026 – Pause des Hosts friert die Joinerin nicht mehr ein (für 5.5.10)

Einzelner Hotfix auf Nutzerwunsch („Sofort einzeln“): nur die beiden Fixes darunter (Pause des Hosts friert die Joinerin nicht ein; Warten im Titel hält Steam wach). Gast-Spielstand und Einladen im Titel kommen als 5.5.11. Offline geprüft, kein Labor für diesen Stand.

Live 01:56: GitHub-Release `v5.5.10-seq24` (Latest) und Proton vor dem Host-Einspielen (Nutzerwunsch); Sicherung `~/.local/share/MistriaMultiplayer/backups/vor-5.5.10-20261212-0155`, deploy --prod, Relay-Dienst getauscht (alt `.5.5.9.bak`). Inhalt zusätzlich: Pause hält die Zeit für beide an, beide laufen (`da53b1e`).

## 12.12.2026 – Pause des Hosts friert die Joinerin nicht mehr ein (5.5.10)

Nutzerwunsch (Quick Fix): „pause the game soll NICHT BEIDE freezen“. `mp_pause_wanted` gibt immer falsch zurück, die Joinerin bekommt die Menüpause des Hosts nicht mehr. Ein schon gehaltenes Flag wird weiter zurückgegeben (Tick und `mp_pause_release` unverändert). Die Uhr der Joinerin folgt weiter der des Hosts; steht sie in seinem Esc-Menü still, läuft auch bei ihr keine Zeit, sie kann sich aber bewegen. Offline grün, kein eigener Laborlauf.

## 12.12.2026 – Warten im Titel hält Steam wach (für 5.5.10)

Live-Fund: Host wählt im Titel „Open my farm“ und wartet auf die Partnerin; nach 90 s meldet das Relay „The game is gone; letting go of Steam“, weil im Titel weder out.json noch mp_alive geschrieben wird (`mt_frame` läuft dort nicht, `mp_alive_tick` nur in der Welt). Fix: `mt_title_tick` schreibt `mp_alive` alle 10 s, solange eine Rolle gewählt ist oder Steam an ist. Offline 76 Tests, gmlcheck grün; Labor im Rahmen der 5.5.10-Abnahme.

## 12.12.2026 – Release 5.5.11 (Gast-Spielstand nur mit Host, Einladen im Titel)

Enthält feat/guest-only-559: Gast-Spielstand startet nur beim Beitritt zum passenden Host (Farm-ID, alte Stände per exaktem Farmnamen übernommen), ohne Weltkopie nach 60 s zurück zum Titel ohne Speichern, kein Alleinspielen nach Verbindungsende. Labor 7 zu zweit grün (Bericht tests/lab/runs/2026-12-12-guest559.md).

## 12.12.2026 – Gast-Spielstand nur mit dem Host (Zweig feat/guest-only-559 ab int/5.5.9, Version unverändert)

Nutzerentscheidung: Die Joinerin spielt ihre Kopie der gemeinsamen Farm (Co-op-Gast-Spielstand, Sidecar `adopted`) nie allein. Eigene Solo-Farmen und die Host-Seite bleiben unverändert.
- Titel ohne „Join a farm“: Load Game zeigt keine Gast-Spielstände (`mt_saves_filter_off` filtert `Setup.load_menu_data`, MpSaves.gml). Continue lädt den neuesten sichtbaren Stand (eigener Tap-Callback, MpTitle.gml `mt_title_continue_hook`); gibt es nur Gast-Stände, sperrt das Spiel Continue selbst. Ein trotzdem geladener Gast-Stand wird in `enter_game` abgewiesen (`mt_title_guest_gate`): Hinweis „This is <Host>'s co-op farm. Join <Host> to play it.“, nichts wird geladen oder geschrieben.
- Beitritt: Sie startet nur den Gast-Stand der Farm des verbundenen Hosts (Sidecar-Feld `wid` = Spielstand-ID des Hosts, vom Titel aus seinem Zustand gelesen); sonst New Game. Anlass: Fall vom 12.12. 00:09 (Host auf neuer Farm schrieb keine Weltkopie, sie spielte allein in ihrem Gast-Stand einer alten Farm). Gast-Stände von vor 5.5.9 haben kein `wid`: Beim Beitritt startet der neueste davon, dessen Farmname genau dem Farmnamen des Hosts entspricht (aus dem Kopf seiner Weltkopie) und dessen Sidecar keinen anderen Host-Namen nennt; sobald Kopie und Host da sind, trägt `mt_guest_keep_wid` die Farm-ID sofort ins Sidecar, ab dann gilt die ID-Regel. Kein Treffer → New Game (Entscheidung Hauptsitzung 12.12.: ihre Figur steckt im Gast-Stand).
- In der Welt (`mt_guest_off_tick`, jedes Bild aus MpBoot): Gast-Stand mit Rolle Solo oder Host (Co-op-Tab, Versionssperre) oder ohne angewandte Weltkopie des Hosts, oder ohne dass der Host nach ihrem Laden je verbunden war, nach 60 s ab dem ersten Weltbild → Hinweis, dann Titel, ohne Speichern. „Host closed the farm“/„Can't reach“ haben nur noch „Back to title“ (auch Esc führt dorthin); kommt der Host im 60-s-Fenster zurück, bleibt sie. Vor dem Titel ihr Fortschritt per `mp_joiner_autosave`, aber nur nach einer Weltkopie dieser Sitzung und ohne offene Truhen-Slot-Änderung (`cslot`). Ihr eigenes Join-Backup gilt in der Welt nicht als Gast-Stand.
- Texte: `closed_alone` entfällt, `closed_body` = „Join again to keep playing.“, neu `guest_farm_title`, `guest_farm_body`, `guest_nocopy_body`. Sidecar: neu `host`, `wid`.
- Geprüft: `tests/gml/guestonly.test.js` (rot vor der Änderung), 59/59 Offline-Tests, `tools/gmlcheck.sh` 50 Dateien, code-reviewer (H1 Rolle Host, M1 `cslot`, M2 Speichern vor der Weltkopie behoben). Labor 7 zu zweit: Bericht `tests/lab/runs/2026-12-12-guest559.md` im Projektordner. Lab-Helfer `mp_lab_load_nth`.
- Nachtrag (`c17f923`, `0cb530f`): Farmnamen-Übernahme und „Host beim Laden weg“; Test zuerst rot (2 Fehlschläge), danach 60/60 Offline-Tests, gmlcheck 50, code-reviewer (HIGH: Hinweis ohne Weltkopie blieb bei verbundenem Host wirkungslos; MEDIUM: gleicher Standard-Farmname bei fremdem Host) behoben. Labor 7: alter Gast-Stand startet mit ihrer Figur und bekommt `wid`; Host beim Laden weg → Hinweis, Titel, 79 Gast-Dateien byte-gleich.

## 12.12.2026 – Release 5.5.9 (Hotfix: alles Fertige)

Nutzerwunsch: alles Fertige sofort als Hotfix. Enthalten: Studio auf der 5.5-Linie, Namen über Dorfbewohnern, Einstellungen (Diagnose-Häkchen Standard an, What's new), Stall-Abriss-Absturz, Steam-Einladung nur per bewusstem Join, Haustiere nebeneinander und Tagesplan, englische Pakete. Nicht enthalten: Gast-Spielstand nur mit Host (feat/guest-only-559), kommt als 5.5.10.

Live 00:53: Sicherung `~/.local/share/MistriaMultiplayer/backups/vor-5.5.9-20261212-0051`; deploy --prod; Relay-Dienst getauscht (alt `.5.5.8.bak`); `UPDATE_SEQ=23 tools/package.sh upload`; GitHub-Release `v5.5.9-seq23` (Latest). Kein Labortest auf Nutzerwunsch (jeder Teil einzeln im Labor geprüft), Setup.ps1 englisch ohne pwsh-Lauf.
## 12.12.2026 – Paket auf Englisch (Zweig feat/english-pkg-559 ab int/5.5.9, Version unverändert)

Auftrag: Alles, was eine fremde Spielerin im Download-Paket liest oder sieht, ist englisch. Neu: `docs/README-WINDOWS.txt` und `docs/README-LINUX.txt` (kurz, aktuell, passend zur Projektseite; ohne 4.x/5.2-Verlauf) ersetzen `LIES-MICH-*.txt`; im Paket heißen sie `README.txt`. `ANLEITUNG.md` (intern, deutsch) kommt nicht mehr nach `dist/`. `Setup.ps1`, `Uninstall.ps1`, `Common.ps1`, `setup.sh`, `uninstall.sh`, `common.sh`: alle Ausgaben, Rückfragen und Fehlertexte englisch (auch die Beschreibung der systemd-Unit und `VERSION.txt`: „Mod x, build y, Datum“). Kommentare bleiben deutsch. Der Verweis in den Fehlertexten zeigt auf `README.txt`.

Relay: kein deutscher Nutzertext gefunden (Fenster und `relay.log` waren schon englisch); der Dateiname `mt-relay-mit-Fenster.exe` bleibt, weil er Teil des Update-Bündels ist. Verhalten, Pfade, Dateinamen und Update-Logik unverändert. Geprüft: Relay-Tests 793 + 18, GML-Tests 64, `gmlcheck` 50, `bash -n`, `tests/tools/momi-foreign-selftest.sh`, `tools/package.sh` (ohne upload): beide ZIPs ohne deutschen Nutzertext (nur Kommentare). Nicht geprüft: PowerShell-Skripte (kein `pwsh` hier), Setup-Lauf unter Windows/Linux.
## 12.12.2026 – Haustiere stehen nicht mehr ineinander (Zweig fix/pets-559 ab int/5.5.9, Version unverändert)

Live-Meldung 5.5.8: Haustiere „buggen ineinander“, wirken doppelt oder unsichtbar. Ursache: Beide Spiele setzen ihr eigenes Tier auf denselben festen Platz (Körbchen, Napf, Job-Platz, Farmtür; obj_pet.gml `default_initialization`), und die Puppe des Partner-Tiers steht genau dort. Bei gleicher Tierart sieht man dann nur eins. Fix: `mp_pet_apart` setzt die Puppe 20 px neben das eigene Tier, wenn sie näher steht. Die Reichweite beim Streicheln und Füttern berücksichtigt diesen Versatz. Außerdem plant `mp_pet_retime` den Tag des Haustiers neu, wenn die Weltkopie die Uhr zurückstellt. Sonst bleibt ihr Tier nach einem abends verlassenen eigenen Stand den ganzen Tag im Haus. Test `tests/gml/pet.test.js`, Laborhilfen `mp_lab_pets` und `mp_lab_pet_put`. Labor 10: `tests/lab/runs/2026-12-12-pets559.md` (Farm, Haus, neuer Tag, Neustart, gleicher Platz, Streicheln und Füttern grün). Echte Sitzung: Die Weltkopie fehlte zunächst (Host ohne Spielfigur, „no snapshot within 20s“), dazu die Spur guest559.

## 12.12.2026 – Steam-Einladung nur mit „Join“ (Zweig fix/invite-accept-559 ab int/5.5.9, Version unverändert)

Meldung: Die Partnerin landete ohne Annehmen beim Host. Ursache: Das Fenster „Join {name}'s farm?“ (MpInvite.gml `mp_invite_off_tick`) springt mitten im Spiel auf, und das Spiel legt den rechten Knopf („Join“) auf Interact (E / Gamepad A, `PopupMenu.gml` create_button) und tippt den Knopf unter der Maus bei jedem Klick (`Anchor.gml` take_tap). Ein E für die Welt, ein Werkzeugklick oder der Klick, der das Spielfenster nach dem Annehmen im Steam-Fenster zurückholt, trat so bei. Relay und alle Steam-Wege (Overlay-Annahme und „Join Game“ = Callback 337, Start per Startzeile) schreiben nur `steam_invite.json`; beigetreten wird erst über `mp_invite_accept`.
Fix: „Join“ hat keine Taste mehr (E/A tippen ihn nie; der Gamepad-Cursor startet auf „Not now“), ist beim Erscheinen gesperrt und öffnet erst, wenn das Spielfenster `MP_INVITE_ARM_MS` (1 s) am Stück Fokus hatte; eine Bildlücke über 250 ms zählt als Fokusverlust, ein darüberliegendes oder schließendes Fenster hält die Sperre (`mp_invite_arm_at`/`mp_invite_arm_tick`). „Not now“, Esc und Klick daneben gehen sofort und treten nicht bei; Klick daneben verwirft die Einladung still (neu einladen lassen). Der Host erfährt eine Ablehnung weiterhin nicht (kein Weg vom wartenden Gast zum Host; Lobby kommt mit PROD 1). Tests: `tests/gml/invite.test.js` (vor dem Fix rot), Relay-Test `EveryWayInOnlyAsksTheGameAndJoinsNobodyUntilTheGameSaysJoin`. Kein Steam-Lauf im Labor, Bericht `tests/lab/runs/2026-12-12-invite559.md`.

## 12.12.2026 – Stall abreißen: Joinerin im Innenraum stürzte ab (fix/barn-remove-559)

Auftrag: „Reißt der Host einen Stall mit Tieren ab, zieht die Joinerin das nicht nach.“ Das Spiel verbietet den Abriss mit Tieren (`obj_farm_plate.gml:31`, Fenster „Building Occupied“); es zieht sie nicht um und löscht sie nicht. Im Labor 9 (11./12.12.2026) war das bei Host und Joinerin gleich: Abriss mit Tier wird verweigert, nach Verkauf oder Umzug des Tiers reißt der Host ab und das `gone`-Ereignis entfernt Gebäude, Innenraum und Bodenstapel auch bei der Joinerin, auch nach Wiederverbinden. Die gemeldete Abweichung war so nicht nachzustellen.

Gefunden und behoben wurde stattdessen: Stand die Joinerin beim Abriss im Innenraum des leeren Stalls, löschte `erase_object_node_data` den Eintrag in `DYNAMIC_GRIDS` (`GridUtils.gml:361`), und ihr Spiel stürzte beim Verlassen ab (`Game.gml:921: bad object undefined`, Beleg `tests/lab/runs/2026-12-11-barn559/41-vorher-absturz.txt`). Jetzt hält `mp_room_gone_enter/leave` (`MpMutations.gml`) den Innenraum, solange man darin steht oder hineinfährt, `mp_room_gone_tick` schickt die Spielerin auf die Farm und löscht den Eintrag erst danach (nur dasselbe Grid, kein fremdes nach Neuspiel). Gilt in beide Richtungen (Host im Stall, Joinerin reißt ab). Offline `tests/gml/roomgone.test.js` (zuerst rot), `gmlcheck` und 55 Tests grün; Labor 9: Joinerin im Stall, Host reißt ab, sie steht auf der Farm, kein Fehler, Zustand gleich. code-reviewer: eine MEDIUM-Lücke (Hineinfahren im Moment des Abrisses) geschlossen, im Spiel nicht eigens gespielt. Labor-Hilfe: `mp_lab_animals` meldet `rooms_gone` und `dyn_live`.

Nicht behoben, nur gesehen: Eine Joinerin mit Tier im Stall, das der Host nicht kennt (Ereignis noch unterwegs), könnte den Stall abreißen; `gone` löscht ihn dann beim Host samt Tier. Fenster ist ein Netz-Tick groß, nicht nachgestellt. Seitenfund (Labor 9, 12.12.): `MpMarriage.gml:66` warf einmal „bad binary op <callback> sub -100000“ beim Interagieren mit dem Geist des Partners (`60-seitenfund-marriage-error_log.json`), nicht untersucht.
## 12.12.2026 – Alles im Spiel einstellbar

Nutzerwunsch: Jede Einstellung soll im Spiel erreichbar sein. Bisher nur per Konfigurationsdatei: Diagnoseberichte (`diag_reports`) und das „What's new“-Fenster (`news_popup`). Beide jetzt als Häkchen unter Einstellungen > Co-op (MpMenu.gml, gleiche Zeilen wie „Custom title screen“). `sync_world` bleibt bewusst nur im Labor. Im Spiel noch nicht gesehen.

## 12.12.2026 – Dorfbewohner-Name bei Maus (Zweig feat/npc-names-559 ab int/5.5.9, Version unverändert)

Steht die Maus auf einem Dorfbewohner, zeigt das Spiel seinen Namen über dem Kopf (lokalisierter Name aus `NPC_PROTOTYPES[npc_id].name`), Solo und im Koop, nur lokal. Gleiches Schild wie beim Namen der Partnerin (Toastbox, eigene Schrift, gleiche Trefferbox `MP_NAMETAG_HOVER_*`); der Bau ist in `mp_nametag_make/_name/_at/_stale` herausgezogen und von beiden benutzt. `mp_npcname_tick` (MpPresence.gml, über `mp_npcname_safe` in MpBoot.gml, auch bei Rolle aus) macht je Bild einen einfachen Lauf über `par_NPC` mit Positionsvergleich; der vorderste Treffer (größtes y) gewinnt. Aus bei Pause (Menü, Dialog, Cutscene), gemeinsamer Szene, Gamepad und solange das Schild der Partnerin an ist (sie gewinnt). Kein Schalter: es gibt auch für ihr Schild keinen. Test `tests/gml/npcname.test.js`; Labor 10 allein: `tests/lab/runs/2026-12-11-names559.md`. Laborhilfen `mp_lab_npc_screen`, `mp_lab_npc_put`. Nicht im Koop gespielt.
## 11.12.2026 – DLC-Studio des Ext Kits auf 5.5 (Zweig feat/studio-559 ab int/5.5.9, Version unverändert)

- Aus PROD 1 (`feat/dlc-builder`: 9ecbcc8, 586d4a2, 45c0818, 391eb1a) nur die Werkzeuge übernommen, kein Spielmod-Code: `kit/studio.py`, `kit/studiodateien.py`, `baue_geprueft` (bauen.py), `erstelle_weitergabe` (einbau.py), Befehl `baukasten.py studio`, Abschnitt „Studio im Browser“ in `ext-kit/ANLEITUNG.md`, Test `tests/studio/test_workflow.py`. Die 5.5-Fassungen der Kit-Dateien unterschieden sich von PROD 1 nur um genau diese Änderungen, daher 1:1 übernommen.
- Sicherheit: Server bindet nur `127.0.0.1`, Host- und Token-Prüfung, nur Quelldateien aus fester Liste (keine Symlinks, nichts Generiertes), kein Netzzugriff. security-reviewer: kein CRITICAL/HIGH; offen bleiben M1 (Token nur gegen CSRF, unter Windows `allow_reuse_address`), M2 (gültiges TOML mit falschem Typ lähmt die Seite) und kleine LOW-Punkte (`$` statt `\Z` in den Namensmustern, Symlink `_weitergabe`).
- Geprüft: 2 HTTP-Tests über den echten Handler ohne Socket grün, Baukasten-Selbsttest 172/172, `tools/package-kit.sh` baut das ZIP (ohne `__pycache__`), Pyright ohne Befunde in den neuen Studio-Dateien (7 bestehende Befunde in bauen/einbau/baukasten, vor der Änderung identisch). Live im eingebauten Browser: Datei öffnen, ändern, speichern und prüfen, bauen, Weitergabe-ZIP (ohne Spielinhalte zu Recht abgelehnt, mit Prüfsummendatei erstellt und per Link geladen).

## 11.12.2026 – 5.5.8 auf dem Host und in Proton Drive (Paket seq 22, release/5.5 4ad43f6)

Live 23:40: Sicherung `~/.local/share/MistriaMultiplayer/backups/vor-5.5.8-20261211-2340` (saves, mod_data, Relay, Bündel seq 21); deploy --prod (50 Dateien); Dienst auf Relay 5.5.8 (alt `.5.5.7.bak`, meldet exe=new); `UPDATE_SEQ=22 tools/package.sh upload`, Proton geprüft (Windows und Linux: Mod 5.5.8, seq 22). Nutzer: Partnerin installiert von Hand aus Proton. Noch offen: ihr Diagnosebericht exe=new, dann `tools/publish-update.sh --github` (verbraucht seq 22, erstes GitHub-Release). Inhalt und Prüfung: Einträge darunter, Labor `tests/lab/runs/2026-12-11-abnahme-558.md`.

## 11.12.2026 – Fischfalle: Fang landet bei der Joinerin

Laborfund Abnahme 5.5.8: Leerte die Joinerin die gemeinsame Falle, führte der Host die Spielaktion aus und das Spiel legte den Fang ihm vor die Füße; zudem musste der Host selbst an der Falle stehen. Jetzt gibt der Host nur die Freigabe (Falle bereit, einmalige Freigabe je Zustand, leert den gemeinsamen Zustand) und schickt die Seltenheit mit; die Joinerin würfelt den Fang mit der Spiel-eigenen Aktion bei sich, er fällt ihr vor die Füße. Der Host darf woanders sein (nur ihr Ort Strand, draußen, ihre Nähe zur Falle wird geprüft). Ködern ebenso ohne Host vor Ort. Test `tests/gml/fishtrap-open.test.js`.

## 11.12.2026 – Andere Mod-Version spielt nicht mit

Nutzerwunsch: Bei unterschiedlicher Mod-Version kein gemeinsames Spiel. `mp_partner_same` (MpExt.gml) prüft jetzt Erweiterung **und** `mver`; dieselbe Sperre wie bei anderer Erweiterung: Joinerin bekommt den Hinweis „Your mod or game version doesn't match…“, verlässt die Sitzung und spielt allein weiter; der Host ignoriert ihren Zustand und schickt keine Weltkopie. Auf dem Titel nimmt sie keine Weltkopie an. Das Relay verbindet weiter, damit Updates (Host-Weg) bei ihr ankommen. Offline-Test `tests/gml/versionlock.test.js`. Gemischte Versionen (hpp-Rückfall bei den Herzen) spielen damit nicht mehr zusammen.

## 11.12.2026 – Version 5.5.8

Enthält: Herzen je Spielerin (feat/hearts-558), Schritt A neue Pfadnamen im Bündel und Altordner-Bereinigung (feat/step-a-558), Updates von GitHub-Releases (feat/gh-update-558), Update-Fortschritt im Spiel und auf dem Titel (Port Codex feat/update-door, fix/558-update-line), Hoftiere Absetzen/Spielzeug/Host-Uhr (feat/animals2-558), Codex-Fixes Fischfalle über Host (fix/w9-fishtrap-collect) und Pausenfreigabe (fix/w12-pause-release-556).

## 11.12.2026 – 5.5.8-Kandidat: Hoftiere, Feinschliff (Zweig feat/animals2-558 ab release/5.5, Version unverändert)

- Hochheben/Absetzen: Setzt die Joinerin ein Tier ab, meldet sie die Stelle als Ereignis `adrop` (Raum Farm, begehbare Stelle, Tier muss draußen sein); der Host stellt das Tier dorthin und schickt es in Wander. Bei ihr bleibt es bis zu 3 s (`MP_ANIMAL_DROP_MS`) dort stehen, bis seine Liste dieselbe Stelle zeigt (`MP_ANIMAL_DROP_PX`), statt zurückzuspringen. `adrop` steht in `mp_ev_person_once` (kein zweites Mal bei Weltkopie).
- Spielzeug (im Spiel geprüft, war kaputt): Lief ein Host-Tier auf einem Spielzeug (Wippe), stand die Wippe bei der Joinerin still und die Hühner schwebten daneben. Jetzt trägt die Pose `tx`, `ty`, `ti` (Spielzeugzelle, Bild); die Joinerin setzt das aktive Sprite und das Bild jedes Frame und lässt es ruhen, wenn kein Host-Tier mehr darauf ist (`mp_animal_toys_show`). Eigene Spielzeugnutzung der Joinerin wird wie bisher auf Wander gesetzt.
- Netzverzögerung: Die Joinerin stempelte jede Liste mit ihrer Ankunftszeit; Verzögerungsschwankungen machten daraus ungleiche Schritte (Stocken, dann Aufholen). Jetzt liegt jede Liste auf der Host-Uhr (`anp.t` plus nachgeführter Versatz, wie `poffset` in MpNpc.gml) und der Puffer ist über `MP_ANIMAL_PLAYBACK_MS` (240 statt 160 ms) einstellbar. Eine Liste darf bis Puffer minus 100 ms Listenabstand zu spät kommen.
- Prüfung: gmlcheck 50 Dateien, 27 Offline-Tests (neu: Absetzen, Spielzeug, Verzögerungsschwankung bis 130 ms: Schritt je Bild 1,57 bis 1,74 px statt 0,9 bis 11 px), code-reviewer (2 MEDIUM, 1 LOW behoben). Labor 7 mit `tc netem` nur auf Port 7784: Bericht `tests/lab/runs/2026-12-11-anim558.md` im Projektordner. Nichts gemergt, nichts ausgeliefert.
## 11.12.2026 – 5.5.8: Herzen je Spielerin (Zweig feat/hearts-558 ab release/5.5)

- Entscheidung des Nutzers vom 09.12.2026, Vorbild Stardew: Jede Spielerin hat eigene Herzen mit den Dorfbewohnern. Bisher glich `p_np` Herzpunkte, Geschenk- und Gesprächsflags ab, und der Snapshot setzte bei der Joinerin die Werte des Hosts.
- Lösung: Beide Seiten melden `hpp` in out.json. Ist die Partnerin 5.5.8 (oder nicht verbunden), gilt der neue Modus `mp_hearts_own` (`MpProgress.gml`). Dann wird `p_np` weder gesendet noch angewandt, und der Snapshot setzt keine Herzen mehr. Die Fakten `*_heart_level`, `most_liked_*`, `most_special_human` und `cutscene_seen_<npc>_<n>_hearts` bleiben je Spielerin. Herz-Szenen laufen allein ohne Warten auf die Partnerin (`mp_scene_solo`). Szenen-Herzpunkte in einer gemeinsamen Szene behält die Joinerin. Gespeichert wird im eigenen Spielstand wie die Lernquests (`1f6ffcb`).
- Gemeinsam bleiben `<npc>_status` (Dating, Verlobung, Ehe; bestehende Ehen und Romanzen unverändert), Quest- und Story-Fakten sowie die Historie der übrigen Szenen. Details stehen in `docs/PLAN-STARDEW-PARITY.md`.
- Gemischte Versionen: Ohne `hpp` auf der anderen Seite gilt das alte, gemeinsame Verhalten.
- Migration: Ein Koop-Stand der Joinerin ohne `hown` in der Mod-Datei übernimmt beim ersten Verbinden einmal die Herzen aus dem Snapshot des Hosts (die bisherigen gemeinsamen; der größere Wert gewinnt, damit nichts verloren geht). Danach behält sie ihre eigenen. Eine neue Joinerin startet mit ihren eigenen Herzen.
- Prüfung: `gmlcheck` 50 Dateien, 30 Offline-Tests (neu `hearts.test.js`), code-reviewer (ein MEDIUM behoben: Modus bleibt bei Verbindungsabbruch, sonst verlor ein 5.5.7-Partner Herz-Fakten; dazu Migration mit Maximum und Rücksetzen auf dem Titel). Labor 9: Migration, A beschenkt und B bleibt, Neustart mit Wiederverbinden, alles grün. Bericht `tests/lab/runs/2026-12-11-hearts558.md` im Projektordner. Nicht im Labor: Herz-Szene allein, gemischte Versionen.
- Version bleibt 5.5.7, die Integration in `int/5.5.8` hebt sie. Nichts gemergt, nichts ausgeliefert.
## 11.12.2026 – Updates von GitHub-Releases (Zweig feat/gh-update-558 ab int/5.5.8)

- Relay (`Update/GitHubUpdates.cs`): Wo es installieren kann (Windows), fragt es 2 min nach dem Start und dann stündlich `https://github.com/pbaetz99/mistria-together/releases/latest/download/offer.mmph` ab, also ohne API und ohne Token. Diese Angebotsdatei ist der signierte Kopf des Bündels. Ist ihre seq höher als die installierte oder bereitgelegte, lädt es `bundle.mmpu` (Größe laut signiertem Kopf, höchstens 200 MB, 30 min Zeitlimit, Fortschritt in `mp_update.json`). Dann prüft es wie beim Host-Weg: gleicher Kopf, volle Signatur, seq neuer. Erst danach legt es das Bündel nach staged; Installer und Neustart sind unverändert. Der Host-Weg bleibt als Rückfall.
- Sicherheit: Es lädt nur über HTTPS mit Standardport. Weiterleitungen folgt es nur zu github.com, objects.githubusercontent.com und release-assets.githubusercontent.com (dorthin leitet GitHub heute um, am 11.12.2026 geprüft). URLs mit signierten Parametern landen nicht im Log. Ein Bündel, das der Installer schon verworfen hat (Probelauf, 3 Fehlschläge), lädt es nicht stündlich neu. Über ein neueres bereitgelegtes Bündel legt es kein älteres. Während einer Installation fragt es nicht ab.
- `tools/publish-update.sh --github`: Erzeugt nach dem Signieren und Hochzählen den Release `v<version>-seq<n>` mit Bündel, `offer.mmph` und den Zips aus `package.sh`. Mit `--out` entsteht nur ein Test-Release (Probelauf-Bündel, Vorabversion, nie „latest“). `package.sh` baut zusätzlich `Mistria-Together-Windows.zip` und `-Linux.zip` und bricht ab, wenn ein lokaler Pfad im Relay steckt (PathMap).
- Neuer Befehl `mt-relay update-fetch --dir <mpDir> [--from <URL>]` für eine einzelne Abfrage.
- Geprüft: 792+18 Relay-Tests (11 neu), Build ohne Warnungen, gmlcheck. Ende-zu-Ende unter Linux: Ein Test-Release (seq 22, Probelauf) wurde mit dem eigenständigen Linux-Relay geholt und als „staged“ gemeldet (86 MB in 45 s, Zertifikate aus dem System). Die bereitgelegte Datei war byteweise gleich, die zweite Abfrage meldete „up to date“. Danach wurde der Test-Release samt Tag gelöscht. Im Repo liegt nur ein README-Commit, ohne den GitHub keinen Release anlegt. Zähler unverändert 21.
- security-reviewer und code-reviewer: Die Befunde hoch und mittel sind behoben. Offen bleiben: eine Statusanzeige „downloading“ nach einem Abbruch (wie beim Host-Weg) und der Tag des Releases, der auf den README-Commit zeigt (das Repo enthält keinen Quellcode). Windows ist nicht live geprüft.

## 11.12.2026 – Schritt A für 5.5.8: neue Bündel-Schlüssel, Altordner löschen (Zweig feat/step-a-558 ab release/5.5)

Nicht gemergt, nichts veröffentlicht, Version unverändert (macht int/5.5.8). Plan: plans/rename-mistria-together.md 2.3 Punkt 3 und 3.5.
- Bündel: `publish-update.sh` packt mit `--new-names` nur noch `relay/mt-relay.exe` und `-mit-Fenster.exe`. Relays ab 5.5.0 lesen beide Schlüssel, 4.x lehnt ab (Einbahnstraße). Der Ed25519-Signierschlüssel bleibt derselbe (Plan: nie neu erzeugen), `update-seq` unverändert.
- Sperre: Ohne `--out` bricht das Skript ab, wenn der neueste `*-joiner-relay_state*.json` in `<mpDir>/diag_reports` nicht mit `exe=new ` beginnt. Hunks für den Merge mit feat/gh-update-558: ein Block nach der Schlüsselprüfung, `--new-names` in der `update-pack`-Zeile.
- Relay (`LegacyModData.DeleteOld`, `Upkeep`): löscht `mod_data/<4.x-Name>`, wenn jede Datei einen Zwilling mit gleichem Inhalt oder nicht älterer Schreibzeit hat. Logs und .tmp brauchen keinen. Bedingungen: Start ohne Update-Neustart, Exe `mt-relay*` oder `mistria-relay-svc`, keine 4.x-Exe daneben (auch nicht in dieser Pflegerunde entfernt), eingebauter Mod ab 5.5 (die Altstände heißen 5.2.0-beta4.x), Spiel 20 s zu, kein Einbau, ein frischer Kopierlauf ohne Übernahme und Fehler. Jeder Link auf einer der beiden Seiten oder eine Nicht-Logdatei in `logs/` lässt den Ordner stehen. Meldung: `old_folder=no`.
- Geprüft: 781 Relay- und 18 Integrationstests, Build ohne Warnungen, gmlcheck 50 Dateien, security- und code-reviewer (2 HIGH, 3 MEDIUM behoben, Nachprüfung der HIGH-Fixes). Testbündel mit `--out` (seq 22 nur im Bündel, Zähler bleibt 21) von 5.5.7 (laufend) und 5.5.6 (.bak) per `update-verify` angenommen, von 5.2b4.9 abgelehnt (`path not allowed`).
## 11.12.2026 – Update-Stand auf dem Titel: eigene Zeile

Laborfund bei 16:9 (Labor 10, `tests/lab/runs/2026-12-11-wide-557.md`): „Mistria Together v5.5.7 - downloading update 42%“ bzw. „... update ready, close the game“ lief in der Versionszeile unter die Knopfspalte und wurde ab etwa dem 36. Zeichen verdeckt. Der Update-Stand steht jetzt in einer eigenen Zeile direkt über der Versionszeile („Downloading update N%“, „Update ready, close the game“), die Versionszeile bleibt unverändert. Nur `MpTitle.gml` (`mt_title_update_tick`, `mt_title_version` merkt die Zeile) und zwei Texte in `eng.toml`. 16:9 und 32:9 im Labor gespielt, `tools/gmlcheck.sh` grün.

## 11.12.2026 – Update-Stand auch auf dem Titel

Auf Wunsch des Nutzers: Auf dem Titel zeigt die Versionszeile „downloading update N%“ bzw. „update ready, close the game“ (liest `mp_update.json` alle 2 s). Liegt ein Update bereit (`staged`), öffnet sich einmal je Start das Fenster „Install the update first“: Spiel schließen, etwa eine Minute warten, neu starten. In der Welt bleiben Fortschritts-Toast und „Update ready“-Fenster (MpPresence.gml). Im Spiel noch nicht geprüft.

## 11.12.2026 – Update-Fortschritt im Spiel (Port von Codex feat/update-door)

Codex hatte es auf dem alten Zweig `feat/update-door` (vor der Umbenennung, nicht committet) gebaut. Übertragen auf 5.5.8: Während das Relay ein Update lädt (`mp_update.json` state downloading, progress), zeigt das Spiel einen Toast „Downloading update: N%“, beim Eintritt und dann je 10 %. Als Toast statt Popup, damit kein OK-Fenster je Schritt kommt. „Update ready“ sagt jetzt, dass sie das Spiel zum Installieren schließen soll, bevor sie weiterspielt. Im Spiel nicht geprüft.

## 11.12.2026 – Proton-Paket bereinigt

Auf Freigabe des Nutzers drei Altdateien (MpExtDorf.gml, obj_mp_dorf_gate.gml, obj_mp_foreman.gml, seit 09.12.) in Mistria-Together-Windows und -Linux in den Proton-Papierkorb verschoben (wiederherstellbar). Beide Pakete haben jetzt 50 gml wie mod/gml; Neuinstallation per Setup baut wieder ein.

## 11.12.2026 – 5.5.7 live (Update seq 21, release/5.5 dfe5763)

Live 19:58–20:05 auf Wunsch des Nutzers: Sicherung `~/.local/share/MistriaMultiplayer/backups/vor-5.5.7-20261211-1958`; deploy --prod; Bündel seq 21, ID 04c39b2a…76b7f, 63 Dateien, Relay-Tests 760+18; Dienst neu (alt `.5.5.6.bak`); Proton-Paket seq 21 geprüft. Inhalt: Hoftiere draußen vom Host geführt (Hühner, Kühe, Schafe im Labor belegt, tests/lab/runs/2026-12-11-anim555.md). Grenze: Hochheben wirkt nur bei der Joinerin.

## 11.12.2026 – 5.5.7: Hoftiere draußen laufen bei beiden gleich (Zweig feat/animals-555 ab int/5.5.6)

- Ursache: Jede Seite ließ die Tiere draußen mit eigener KI laufen (`AnimalFsm`), nur Kauf, Pflege und Glocke waren abgeglichen.
- Lösung (`MpMutations.gml`): Der Host schreibt für die Tiere draußen auf der Farm Position, Richtung und Animation in out.json (`anp`), nur wenn sich etwas ändert, höchstens alle 100 ms und nur, wenn die Partnerin auch auf der Farm ist. Die Joinerin spielt sie jedes Bild leicht verzögert ab wie die Dorfbewohner (`mp_npc_sample_play`) und pausiert dabei ihr eigenes Laufen, Grasen und Stehen; Streicheln, Hochheben und Spielzeug laufen weiter lokal. Kein Partner oder anderer Raum: alles wie bisher. Grundlage war der Kandidat feat/animal-sync-556, umgebaut von Sprüngen je Sync-Takt auf Abspielen je Bild.
- Laborfund behoben: Nach dem Loslassen hing der Automat der Joinerin in Pathfinding (Kopie der statischen `step`-Methode); jetzt wird die Überschreibung entfernt.
- Nachprüfung Kühe/Schafe/Hochheben: Bei „Glocke rein“ blieb bei der Joinerin manchmal ein Tier hängen (2 von 3 Runden), weil ein pausiertes Tier noch Wegfelder reserviert hielt (`PathfindingMeddler`). Jetzt gibt die Joinerin die Reservierungen frei, wenn der Host ein Tier übernimmt; danach 4 von 4 Runden plus Hochheben grün.
- Prüfung: gmlcheck 50 Dateien, 22 Offline-Tests (neu `animalpose.test.js`), code-reviewer (drei MEDIUM behoben). Labor 10: dieselben Hühner höchstens 1,6 px auseinander, kein Sprung, Streicheln und Glocke rein/raus auf beiden Seiten; Bericht `tests/lab/runs/2026-12-11-anim555.md` im Projektordner.
- Version 5.5.7 (manifest.json beider Mods, `MT_VERSION`, „What's new“, check-news OK). Nichts gemergt, nichts hochgeladen.
## 11.12.2026 – 5.5.6 live (Update seq 20, release/5.5 e5c3c29)

Live 18:59–19:10: Sicherung `~/.local/share/MistriaMultiplayer/backups/vor-5.5.6-20261211-1859`; `tools/deploy.sh --prod`; `tools/publish-update.sh` seq 20, ID 9501032b…39d2, 63 Dateien, Relay-Tests 760+18; Dienst auf neues Relay (alt `.5.5.5.bak`); `UPDATE_SEQ=20 tools/package.sh upload`. Inhalt: Koop-Paket W1–W13 und Haustier füttern. Labor: tests/lab/runs/2026-12-11-abnahme-556.md und -final-556.md. Offen: Altdateien im Proton-Paket (Freigabe), Hoftiere draußen.

## 11.12.2026 – 5.5.5 live (Update seq 19, release/5.5 decc59c)

Live 18:33–18:45: Sicherung `~/.local/share/MistriaMultiplayer/backups/vor-5.5.5-20261211-1833` (saves, mod_data, Bündel seq 18, Relay); alte dist-Paketordner gelöscht (sie trugen seit 09.12. MpExtDorf.gml, obj_mp_dorf_gate.gml, obj_mp_foreman.gml mit, die MOMI bei Neuinstallation scheitern ließen); `tools/deploy.sh --prod` (Mod + Erweiterung); `tools/publish-update.sh` seq 19, ID c77abcfa…3b3c, 54 Dateien; Dienst auf neues Relay (alt `.5.5.4.bak`); `UPDATE_SEQ=19 tools/package.sh upload`, Proton zeigt seq 19 / 5.5.5. Offen: die drei Altdateien liegen im Proton-Paket noch (Upload führt zusammen, löscht nicht), Papierkorb wartet auf Freigabe des Nutzers. Windows-VM: Update 5.5.4→5.5.5 belegt, Titel/What's new dort nicht (VM-GPU Code 43). Nächstes Bündel: seq 20 (5.5.6).

## 11.12.2026 – 5.5.5 VM-Update-Test (fix/555-vm)

- `tools/package.sh` bricht jetzt ab, wenn `Multiplayer` in `dist/` oder in den Paketordnern Dateien enthält, die `mod/` nicht (mehr) hat. Anlass: Im `dist/` von `release/5.5` lagen drei alte `.gml` vom 9.12.; `Setup.bat` aus diesem Paket baute den Mod in der Windows-VM nicht ein (MOMI übersprang ihn wegen doppelter Funktionen). Das Update-Bündel war nicht betroffen, es packt aus einer frischen Kopie.

## 11.12.2026 – Laborabnahme 5.5.6: Absturz beim Nachholen einer verpassten Szene (Zweig fix/556-lab ab int/5.5.6)

Nicht gemergt. Fund im Labor 6 (a Host, b Joinerin), Fall W4: der Host spielte `post_earth_seal`, die Joinerin war in der Stadt. Beim Betreten der Farm startete die Szene bei ihr ueber den Spielausloeser, und ihr Spiel brach ab: `no such field "q"` in `MpIntro.gml:129`.
- Ursache: `mp_scene_catchup_note` (`MpSceneCatchup.gml`) legte den Eintrag fuer die Nachhol-Szene ohne Feld `q` an. Der normale Anfragepfad (`mp_scene_request`) liest `_due.q`; ein GML-Struct kennt kein fehlendes Feld.
- Fix: Eintrag mit `q: undefined`. Test: `tests/gml/scenecatchup.test.js` (ohne den Fix rot).
- Geprueft: `tools/gmlcheck.sh` und `node --test tests/gml/*.test.js` gruen (11 Tests). Fall danach im Labor neu gespielt, Ergebnis im Bericht `tests/lab/runs/2026-12-11-abnahme-556.md`.

## 11.12.2026 – Laborabnahme 5.5.6: Partner-Haustier erscheint nicht (Zweig fix/556-lab)

- Fund im Labor 6: Im Haus sah keiner der beiden das Haustier der anderen. Diagnosebericht der Joinerin: `pet: type error, expected UserData, found <ip>`, tausendfach. Ursache: `mp_pet_remote` (`MpPet.gml`) rief `instance_exists` auf dem Ergebnis von `instance_find` auf; gibt es noch keine Puppe, ist das `undefined`, und `instance_exists(undefined)` wirft jedes Bild, die Puppe wird nie angelegt (und damit kein Streicheln).
- Fix: wie `b770ad9` auf dem Zweig test/w1-w6-lab (dort gefunden, nach 5.5 nicht uebernommen): erst `instance_number(obj_mp_pet) > 0` pruefen. Kein Offline-Test: der Testlader (`tests/gml/gml.js`) liest dieses `if` ueber mehrere Zeilen nicht.

## 11.12.2026 – Version 5.5.6 (int/5.5.6, Koop-Paket)

Version 5.5.6 in mod/manifest.json, mod-ext/manifest.json, MT_VERSION; „What's new“ neu (6 Punkte, check-news OK). Inhalt: Port der Codex-Koop-Fixes (feat/port-coop), gemeinsames Aufwachen (fix/w10-wake-555), Karte/Pause/Host-Hinweis (fix/w12-ui-555), Museums-Belohnung und Fischfalle (fix/w11-rewards-555), dazu die 5.5.5-Review-Fixes. Offen vor Ausgabe: Labor zu zweit über alles.

## 11.12.2026 – 5.5.5: Museumsbelohnung für beide, Fischfalle geteilt, Inventur der Tiere und Weltentitäten (Zweig fix/w11-rewards-555 ab int/5.5.5)

Nichts gepusht oder hochgeladen. Aufträge W11 und W9 der Koop-Wunschliste.
- W11: Schließt eine Spielerin einen Museumssatz ab, bekommt die andere dieselbe Belohnung (Kisten, Rollen, Kleidung), wenn ihre eigene Registrierung des Stücks den Satz schließt (`MpMuseum.gml`, `p_mu` trägt jetzt den Namen für den Hinweis). Teilfortschritt zahlt nichts, ein wiederholtes Ereignis zahlt nichts. Ein volles Gepäck legt den Rest vor ihre Füße, privat. Die anderen Meilensteinquellen (Ansehensstufen, Quests, Briefe) waren schon bei beiden; Siegel sind Weltfreischaltungen und zählen einmal. Inventar in `docs/entity-sync-inventur.md`.
- W9: Fischfalle am Strand war nirgends abgeglichen (zwei Globals ohne Ereignis und ohne Weltkopie). Jetzt `p_ft` plus Weltkopie (`MpProgress.gml`). Die Inventur listet alle Entitätsarten mit Beleg; größte offene Lücke: Tiere draußen laufen je Seite eigen (begründet offen).
- Prüfung: gmlcheck grün (42 Dateien). Labor 6 zu zweit: Museum 4 von 5 Stücken zahlt nichts, das fünfte legt der Partnerin Holzkiste und Kleidung vor die Füße (Gepäck voll), bei der Spenderin nichts auf dem Boden; Fischfalle A ködert, B sieht es nach 4 s, B leert, A sieht es; Weltkopie bei Wiederverbindung übernimmt den Stand. Labor 6 zurückgesetzt, keine Prozesse. Kein tests/gml auf der 5.5-Linie, die Offline-Tests liegen auf `fix/w11-rewards` (PROD 1).
## 11.12.2026 – W12 Kartenname, W13 Pause, W7 Host-Hinweis auf 5.5 (Zweig fix/w12-ui-555 ab int/5.5.5, Labor 10)

- W12 (`MpMap.gml`): Namensplatte mit der Maus ueber den Symbolen der Dorfbewohner, des Haustiers, der Kinder und der eigenen Figur (`mp_map_names`, gefunden ueber das Sprite des Symbols; unbekannte Dorfbewohner teilen das Fragezeichen und bleiben ohne Namen). Nur in einer Koop-Sitzung (wie ihr Marker), kein Hover am Pad (das Spiel hat keinen Pad-Cursor). `mp_map_plate` aus dem Marker herausgezogen.
- W13 (`MpPause.gml`, neu): Oeffnet der Host sein Buch (Esc, Inventar, Karte; nicht in Szene), sendet er `pz`; die Joinerin setzt das Menue-Pausenflag, solange es gilt (nicht in Szene, Tagesende, Bett), der HUD-Punkt zeigt "<Name> paused the game". Ihr eigenes Menue pausiert nur ihre Figur (das Spiel koppelt die Figur an `PAUSE_STATUS`), nichts Gemeinsames; ihr Flag geht bei Ende der Pause, Verbindungsverlust oder Rolle aus zurueck, ausser ein eigenes pausierendes Menue ist offen. Labor-Probe `mp_lab_pause`.
- W7: auf 5.5 gibt es keine `mt_rule`. Host-Einstellungen laufen ueber Konfig-Schluessel plus Statusfeld der Partnerin (`nsy`, `cha` von port555) und den Weltfakt (`ext_test`). host: Dorfbewohner synchron (`npc_sync3`), Truhen ueberall (`chests_anywhere`, port555), DLC/Erweiterung (`ext_test`). lokal: `show_status`, `title_art`, `sync_interval`, `port`, `host_ip`, `join_code`, `steam2`, `diag_reports`; Labor: `sync_world`, `instance`. Bei der Joinerin steht jetzt unter den Host-Zeilen "Set by the host. Only they can change these." (eine Notiz; die Zeile fuer Truhen ueberall bekommt sie, sobald port555 gemergt ist). Nicht gebaut: eine Regeltabelle (die gibt es erst mit der Lobby auf PROD 1).
- Tests: `tests/gml` neu auf 5.5 (nur `gml.js`, `pause.test.js`, `mapnames.test.js`, 9 gruen), `gmlcheck.sh` gruen. Labor 10 (a Host, b Joinerin, Relay i555): Host-Esc -> b `pz` true, Flag, Punkt "pause"; Host zu -> frei; Esc der Joinerin -> Host unberuehrt; Host-Esc bei ihrem offenen Menue und Schliessen -> Flag bleibt bis sie schliesst. Karte: Name "Celine" beim Ueberfahren, unbekannter Dorfbewohner ohne Platte. Fotos `docs/stab55/w12-555-*.png`. Labor per `restore.sh 10` zurueckgesetzt.
- Offen: Co-op-Tab zeigt die Notiz heute doppelt unter der Dorfbewohner-Zeile (bis die Truhen-Zeile da ist); Platte am oberen Kartenrand wird vom Seitenpfeil verdeckt.
## 11.12.2026 – 5.5.5 Review-Fixes (fix/555-review)

- Linux-Setup: `--no-ext` schreibt jetzt die Marke `update/no-ext` (sonst entfernt), und ein altes Erweiterungs-Journal `update/ext.json` wird gelöscht, wie in Setup.ps1. Vorher baute das Relay die Erweiterung trotz `--no-ext` ein, und ein offenes Journal konnte den Setup-Einbau zurückrollen.
- Relay: Ein fehlgeschlagener Erweiterungs-Einbau wird nach der Wartezeit erneut versucht statt erst beim nächsten Relay-Start; beim Aufgeben steht ein Hinweis auf Setup im Log. Relay-Tests 760 + 18 grün.
## 11.12.2026 – W10: beide wachen gleichzeitig auf (Zweig fix/w10-wake-555 ab int/5.5.5, Labor 8)

- Ursache: Jedes Spiel läuft nach „Next Day“ seine eigene Kette (Renown-Ablauf, Umbenennen-Fenster, Kalender) bis `EodMenu.end_sequence` (neuer Tag, Speichern, Aufwachen). Der Host spielt wegen seiner Verkäufe den Renown-Ablauf, die Joinerin nicht (ihr Behälter war leer) oder wer die Zusammenfassung überspringt ist früher durch. Das Tor am Knopf („Waiting for …“) gilt nur bis zum Tippen, danach liefen die Ketten ungebremst auseinander.
- Behoben (`MpDay.gml`): `end_sequence` des Menüs wird beim ersten Bild der Endseite überschrieben (`mp_eod_end_hook`). Wer zuerst am Ketten-Ende ist und dessen Partner noch schläft (zz, gleicher Tag), wartet auf schwarzem Bild mit „Waiting for …“, bis der Partner dasselbe Ende meldet (`ew` im Zustand, `MpManager.gml`) oder schon im neuen Tag ist, höchstens 180 s (`MP_EOD_HOLD_MS`). Ohne Partner, getrennt oder allein läuft es sofort durch. Der Wartebildschirm wird auch freigegeben, wenn das Menü anders schließt.
- Labor 8 (zwei echte Spiele, Host mit 10 Holz im Behälter): b tippt sofort, a liest die Zusammenfassung. b wartete 36 s mit „Waiting for Ari…“ (Protokoll `[MT] night: …`), danach beide `zz` aus und neuer Tag in derselben Sekunde (307,0 s im Messprotokoll). Labor zurückgesetzt, keine Prozesse.
- Review (code-reviewer): keine KRITISCH/HOCH; MITTEL 1 (Wartebild bei Menü-Ende ohne Freigabe) behoben, nicht neu im Labor gespielt; MITTEL 2 (AFK-Partner hält 180 s) bewusst so.
- W8 (Tageszusammenfassung gleich): der Host-Beleg (PROD 1 `24deae6`) kommt über den Port von `port555`. Hinzukommt eine Zeile, die bei PROD 1 fehlte: nach `build_receipt` muss die Seite bei der Joinerin geöffnet werden (`receipt_backplate.set_enabled(g != 0 || r != 0)`), sonst bleibt sie zu, während sie beim Host bei einem Verkauf von selbst aufgeht (PROD 1 `79f76b6`, im Labor gesehen: Joinerin zeigt die Host-Zeilen mit offener Seite). Der Renown-Ablauf beim „Next Day“ bleibt beim Host (die Joinerin bekommt keine Renown aus dem Host-Verkauf).
- Offen: kein Offline-Test auf 5.5 (`tests/gml` fehlt dort); auf PROD 1 stehen 4 Tests (`daywake.test.js`, WIP-Zweig `fix/w10-wake`).
## 11.12.2026 – 5.5.5: Koop-Fixes von Codex (PROD-1-Linie) übernommen (Zweig feat/port-coop ab int/5.5.5 0a5e02d)

Je ein Commit je Codex-Commit, Inhalt sinngemäß auf den 5.5-Stand (Relay-Netz über out.json/remote.json, keine Lobby, kein tests/gml). Nichts gepusht oder hochgeladen.
- W1 Werkzeuggeräusche (2ef24ac): `MpToolSound.gml`, Feld `snd` in out.json. W2 NPC flüssig (4ce9234): Proben mit Zeitstempel, Innenräume über `di`. W3 (d10fe6a): blockierte Szenenplätze verstecken die Partnerin statt sie zu teleportieren; Partner-Haustier als Puppe (`MpPet.gml`, `obj_mp_pet.gml`).
- W4/W5 (bb75396, 60aa2ea): Lern-Quests `jos_cooking_class`, `crafting_tutorial` je Spielerin, Belohnungsszenen zählen erst nach eigenem Abschluss, fünf Szenen werden nachgeholt (`MpSceneCatchup.gml`, Ereignis `scene_done`). Festival-Quests bleiben bei der Spielerin auch über die Weltkopie.
- W6 (205ced0): Host-Schalter "Allow chests anywhere" im Co-op-Menü, Konfigschlüssel `chests_anywhere`, Joinerin folgt dem Feld `cha` des Hosts (fehlt es: an). W8 (24deae6): Tagesbeleg des Hosts auf der Zusammenfassung der Joinerin, Prüfung der Netzdaten lokal statt über MpFarmhand. Tierpension (3707a2b) mit der 5.5-Adoptionsregel (`apend`). Haustier streicheln (5546ad3).
- Ausgelassen: Füttern fremder Haustiere (d947fdd), es braucht die Speicherplatz-Dateien und Prüfer der v6-Linie (MpSaveSlot, mt_fh_*).
- Laborfund: das Makro `obj_mp_pet` fehlte (gilt auch für die PROD-1-Linie), "installer failed" je Bild; behoben. Review: ein Fund (Feld `h` ungeprüft) behoben.
- Prüfung: gmlcheck grün (46 Dateien), Baukasten-Selbsttest 172/0, Relay unberührt. Labor 4: Geräusch a nach b, Haustier-Puppe bei b sichtbar, kein Fehler im Log. Nicht live geprüft: W2 bis W8 einzeln.

## 11.12.2026 – 5.5.5: Erweiterung kommt mit dem Update (Zweig feat/ext-autoupdate ab int/5.5.5 0885704)

Vorbereitet, nicht ausgerollt, nichts gepusht oder hochgeladen. Schritte S1, S3, S4 aus `plans/v554.md` (E1 Huckepack, E2 Schalter bleibt aus, E3 kein Schritt A).
- Spike S1 (Labor 5, MOMI 0.18): MOMI liest einen Ordner `_pkg/MistriaTogetherExt` im Mod auch ohne `manifest.json` mit und baut dessen Animationen und TOML in den Mod ein (33 TOML-, 23 Animationszeilen mehr). Ein Zip dort übergeht es, das Log ist gleich. Darum fährt das Paket als `mod/_pkg/MistriaTogetherExt.zip` im Bündel mit (nicht als Ordner mit `manifest.pkg.json`).
- Relay: `ExtPackage` (neu) packt das Zip nach dem Neustart neben den Mod (`mods/MistriaTogetherExt`), sobald das Spiel 20 s zu ist: Zip streng geprüft, Sicherung, Umbenennen, MOMI mit dem Pin des letzten fertigen Einbaus, Journal `update/ext.json`, Rückweg und Wiederaufnahme nach Absturz. Fremdes Paket (andere Kennung oder vom Baukasten gebaut, `BAUKASTEN.txt`) bleibt unberührt; Marke `update/no-ext` (Setup -NoExt) schaltet es ab.
- Relay: `Running()` zählt nur ein Spiel, das aus dem gefundenen Spielordner läuft (Links aufgelöst); gleiche Änderung für Steam (`SteamSetup`). Ein Laborspiel hält die Update-Tür nicht mehr zu.
- Werkzeuge: `publish-update.sh` packt das Zip; `--out` verbraucht keine Nummer mehr. `deploy.sh --prod` baut das Paket standardmäßig ein (`--no-ext`). `Setup.ps1`/`setup.sh`: Paket standardmäßig, `-NoExt`/`--no-ext`, `-Ext` ohne Wirkung. LIES-MICH und ANLEITUNG neu.
- Prüfung: gmlcheck grün, Build 0 Warnungen, Tests 760 + 18 grün, Baukasten-Selbsttest 172/0. Bündel mit `--out` gebaut und mit dem eingebauten Schlüssel geprüft (seq 18, 54 Dateien, Zip-Hash stimmt). Labor: nur MOMI-Läufe (Mod plus entpacktes Paket: beide eingebaut). Nicht geprüft: Installation durch ein echtes 5.5.3-Relay (Windows, VM S8), Spielstart mit Paket. Review: code-reviewer und security-reviewer, alle HOCH/MITTEL behoben.
## 10.12.2026 – 5.5.5: Fenster "What's new" beim ersten Start nach einem Update (Zweig feat/changelog-popup ab int/5.5.5, Plan `plans/changelog-popup.md`)

In `int/5.5.5` mit Version 5.5.5 in beiden Manifesten und im Mod. Der Stand ist noch nicht ausgerollt.
- Das Erweiterungspaket kommt im Auto-Update als Zip mit. Das Relay installiert es bei geschlossenem Spiel mit MOMI und stellt bei einem Fehler den vorherigen Paketstand wieder her. Eigene Baukasten-Pakete bleiben erhalten, auch mit der Kennung `slice1`.
- Das Host-Relay zählt nur Spielprozesse aus dem installierten Spielordner. Eine Laborkopie hält das Auto-Update nicht mehr auf.
- Neu: Auf dem Titelbild öffnet einmal je Version und PC ein Spiel-Popup "What's new in 5.5.5" mit OK-Knopf (`mt_changelog_tick` in MpTitle.gml). Es wartet 60 Bilder nach dem Intro, bis keine Taste, Maustaste oder Pad-Taste gedrückt ist, und kommt nie über einem anderen Popup, in Settings, Load, Credits oder während des Co-op-Ablaufs. Der Merker `changelog_seen.json` in `momi_mp` wird beim Öffnen geschrieben (Absturz ohne Dauerschleife); kaputter Merker = einmal zeigen; Neuinstallation (weder Merker noch `client_id.txt`) = still setzen, kein Fenster.
- Text in `mod/fiddle/mt_locale/eng.toml` (`news_for`, `news_title`, `news_text`, `news_menu`), Spielersicht: breite Monitore (21:9, 32:9), Erweiterungspaket bei jedem Einbau und Update, Brief-Beutel zahlt einmal, gleichzeitiges Basteln aus einer Truhe, dazu der Steam-Hotfix von 5.5.4. Der Punkt "Works best when you both have …" fehlt bewusst (Zeilenbudget; die Fixes wirken je PC).
- Wiederfinden: Eintrag "What's new" oben im Co-op-Menü der Einstellungen. Konfigschlüssel `news_popup` (im Labor ohne Schlüssel aus, sonst an).
- Nach dem Changelog entfällt im Spiel "Update installed", wenn der Merker schon die laufende Version trägt (`mp_update_tick`).
- Release: `tools/check-news.sh` (Selbsttest `--selftest`) prüft `news_for` gegen die Version, 2 bis 6 Punkte mit "- ", druckbares ASCII, höchstens 11 Zeilen bei etwa 29 Zeichen, Titel, keine Interna; `package.sh` ruft es auf, `MT_NEWS_QUIET=1` erlaubt den stillen Hotfix. Runbook: ANLEITUNG.md Abschnitt 10.
- Labor 6 (1280x720, 1920x1080, 3840x1080 headless): Fenster einmal nach Versionswechsel (alter und kaputter Merker), nicht bei gleichem Merker, nicht bei Neuinstallation (Merker still gesetzt), nicht bei `news_popup` aus; Schließen per Maus-OK, E, Esc und Klick daneben (Titel danach bedienbar, kein Continue ausgelöst); Eintrag im Co-op-Menü öffnet es, Esc schließt nur das Fenster; ohne `news_text` kein Fenster, Warnung im Log; "Update installed" mit Merker = Version unterdrückt (Gegenprobe zeigt es). Fotos `docs/stab55/changelog-popup-*.png`. Bei 720p (240 Zeilen) füllt der Text mit 11 Zeilen das Bild fast aus: das ist die Obergrenze.
- Befund: Enter schließt das Popup nicht (das Spiel bindet Enter nur in Textfeldern; alle Spiel-Popups verhalten sich so), E, Esc und Klick gehen. Pad nicht geprüft (ein virtuelles Pad per uinput wäre auch für das echte Spiel und Steam sichtbar).
- Prüfung: gmlcheck grün (41 Dateien), `check-news.sh --selftest` grün.
## 11.12.2026 – 5.5.4 live (Update seq 18, Zweig release/5.5 6c2b0d7)

Live 11.12.2026 13:14 bis 13:40: Sicherung saves, mod_data, Bündel seq 17 und Relay-Binär unter `~/.local/share/MistriaMultiplayer/backups/vor-5.5.4-20261210-2158`; `tools/deploy.sh --prod` (Mod 5.5.4, 1 mod installed); `tools/publish-update.sh` seq 18, ID be0983e9…9106, 51 Dateien; Dienst `mistria-relay` auf neues `mt-relay` (alt als `mistria-relay-svc.5.5.3.bak`), läuft; `UPDATE_SEQ=18 tools/package.sh upload`. Ein lokal am 10.12. 23:46 gebautes Paket (seq 18, nicht hochgeladen, nicht veröffentlicht) wurde dabei überschrieben. Rückweg: Bündel seq 17 und Relay aus der Sicherung, Mod aus 85bec15 per deploy; sie kommt nur mit seq >= 19 zurück. Nächstes Bündel: seq 19 (5.5.5).

## 10.12.2026 – 5.5.4 Hotfix (Zweig hotfix/5.5.4 ab release/5.5 85bec15)

Nur zwei Live-Funde vom Abend des 10.12. (Host-relay.log), per cherry-pick von stab/5.5 (c9c04e8, 4bcb70a), MODLOG-Konflikte: Release-Seite behalten, Einträge hier:
- Steam auf dem Titelbild: das Relay ließ Steam 90 s nach dem Titelbild los ("The game is gone"), obwohl das Spiel lief; Steam-Beitritt und Einladungen gingen erst mit geladener Welt. Der Mod schreibt jetzt `mp_alive` alle 10 s, sobald eine Rolle gesetzt ist (`mp_alive_tick`, MpInvite.gml/MpBoot.gml). LAN/IP war nie betroffen.
- Host-Relay: "Snapshot … failed: Cannot access a disposed object" nach Sitzungsende während einer Weltkopie; die beiden Sperren in `RelayHost.RunAsync` werden nicht mehr freigegeben. Nur eine Logzeile, kein Schaden.
- Baukasten: `animal` auch in der Sperrliste des Baukastens (bfc005c), Selbsttest war auf release/5.5 sonst 171/1.
- Version 5.5.4 (mod, mod-ext). Der bisher als 5.5.4 geplante Stand (`plans/v554.md`) heißt damit 5.5.5.
- Prüfung: gmlcheck grün (41 Dateien), Relay Release-Build 0 Warnungen, Tests 720 + 18 grün, Baukasten-Selbsttest 172/0. Kein Labor (Steam-Fix ändert nur, wann eine Datei geschrieben wird).
- Nicht enthalten: Kisten- und Brief-Fixes auf stab/5.5 (83096b8, 5cbaaff, 9e7c81d) kommen mit 5.5.5.

## 10.12.2026 – 5.5.3 live (Update seq 17, Zweig release/5.5 8e0b51a)

Live 10.12.2026 21:29 bis 21:40: Sicherung saves, mod_data, Bündel seq 16 und Relay-Binär unter `~/.local/share/MistriaMultiplayer/backups/vor-5.5.3-20261210-2129`; `tools/deploy.sh --prod` (Mod 5.5.3, 1 mod installed); `tools/publish-update.sh` seq 17, ID 06635815…2b52, 51 Dateien; Dienst `mistria-relay` auf neues `mt-relay` (alt als `mistria-relay-svc.5.5.2.bak`); `UPDATE_SEQ=17 tools/package.sh upload`, zurückgeholt: update-seq.txt 17 und VERSION.txt "Mod 5.5.3, Stand 8e0b51a" in beiden Ordnern. Zusätzlich übernommen: 3027673 (Absturz beim gleichzeitigen Basteln aus der Truhe, nur der Basteln-Teil; letter-purse geht nach 5.5.4), Platzhalter statt echter WLAN-Adresse in der LIES-MICH, `animal` in der Sperrliste. Host: `update/allow_weak_door` per tmpfiles-Regel dauerhaft (Nutzer: Code love_you muss immer passen). Kurzer Labortest von 3027673 auf rc nicht gefahren (Labor 8 auf stab belegt). Joinerin bekam um 21:30:54 das Angebot seq 17; Einbau bei ihr bis zum Eintrag nicht belegt. Rückweg: Bündel seq 16 und Relay-Binär aus der Sicherung, Mod aus e5e5130 per deploy; sie kommt nur mit seq >= 18 zurück.

### Vorbereitung (09.12.2026, Zweig int/5.5.3, ab release/5.5 e5e5130)

Vorbereitet, nicht ausgerollt, nichts hochgeladen, nichts gepusht. Gemergt mit `--no-ff` der Reihe nach: `feat/title-version` e935fc9, `fix/momi-foreign` 83be781, `fix/update-journal` 2d2e79b, `stab/5.5` e791323, `feat/ext-kit` 0694544. Version 5.5.3 in `mod/manifest.json`, `mod-ext/manifest.json` und `MT_VERSION`.

- Titel: Zeile "Mistria Together v<Version>" unten links über der MOMI-Zeile.
- Fixes aus `stab/5.5` seit 5.5.1: Joinerin folgt dem Host, wenn er einen älteren Stand lädt (Bett-Wartezeit, Aufstehen neben dem Bett); gleichzeitiges Nehmen desselben Kisten-Stapels verdoppelt ihn nicht mehr; Szenenverlauf (`mp_lab_unsee`).
- Weitere Fixes aus `stab/5.5` (e791323 bis adb616f, `--no-ff` in `int/5.5.3-stab`), aus Spielersicht:
  - Kaufen beide im selben Moment das letzte Tier in einen Stall, behält der Host sein Tier und die Joinerin bekommt ihr Geld zurück, statt dass beide zahlen und eines verschwindet.
  - Streicheln die eine und füttert die andere dasselbe Tier gleichzeitig, zählen beide Aktionen und beide Herzgewinne.
  - Streicheln oder füttern beide dasselbe Tier gleichzeitig, zählen die Herzen nur einmal, nicht doppelt.
  - Ohnmacht oder Tod kostet bei verbundener Partnerin nicht mehr den Vormittag: kein Sprung auf 10:00, die geteilte Uhr trifft nie nur eine.
  - Bietet die Joinerin die letzte Gabe am Siegel an, rückt die Quest vor (vorher blieb sie auf Stufe 1, die Drachen-Geschichte hing).
  - Ändert der Host die Abgabekiste, zeichnet die Joinerin ihr offenes Kistenmenü neu.
  - Ein Skip der Partnerin schließt das eigene offene Skip-Fenster zuerst; vorher stürzte die Joinerin bei gleichzeitigem Überspringen einer Szene ab.
  - Nach einem Antrag wählt nur der Host den Hochzeitstag, die Joinerin übernimmt ihn: beide Kalender enden auf demselben Tag, es gibt eine Hochzeit statt zwei.
  - Der eigene Hochzeitskalender gibt sein Flag auch frei, wenn der Aufbau fehlschlägt, damit spätere Kalender im Dorf nicht aus dem Takt geraten.
  - Laborhelfer `mp_lab_drop`/`mp_lab_fly` lehnen Kosmetik sowie Rezepte und Handwerksrollen ohne Daten ab (zwei Commits); kein Spielerweg, nur Laborschutz vor einem Absturz.
  - Nur Doku (a2847dd, adb616f): Laborvermerke zu Siegel und Hochzeit.
- Einrichtung und Update mit fremden Mods in MOMI (`fix/momi-foreign`): Auswertung je Mod, Linux-Entfernen lässt fremde Mods, Ledger und Profile liegen.
- Sicherheitskorrektur am Updater-Journal des Relays (`fix/update-journal`, Eintrag unten): das Relay ändert sich, der Dienst `mistria-relay` muss beim Rollout auf den neuen Bau gesetzt werden (Linux installiert nie selbst, das Verhalten bleibt gleich).
- Erweiterungs-Baukasten (`feat/ext-kit`): tabellengetriebene Laufzeit `mod/gml/MpExt*.gml` statt der festen Scheibe 1; `MpExtDorf.gml` bleibt gelöscht, die Laborwache für das Kürzel "scene" (verweigert bei offenem Textfeld/Popup/nicht Default, aus 561860f) steht in `MpExtLab.gml`. Baukasten verlangt Mistria Together 5.5.3 (`kit.json` `mod_min`).
- WICHTIG Kennung: die Erweiterungs-Kennung trägt jetzt einen Hash der Tabellen. 5.5.3 MIT Erweiterungspaket passt nicht zu 5.5.2 MIT Paket (Koop gesperrt, gleiche Regel wie bei verschiedenen Paketen). OHNE Paket spielen 5.5.2 und 5.5.3 zusammen.
- Nachlauf s553-fix (nach den Prüfungen von Labor, Windows-VM und Review):
  - Relay (Sicherheit, MITTEL): sobald das Relay einen eigenen Zähler hat, zählt nur er; `update/installed.json` im Datenordner kann ihn weder heben noch senken. Vorher fror ein dort gesetzter Riesenzähler Updates ein und hakte ein echt unterbrochenes Journal als fertig ab (Zeile `store.InstalledSeq >= journal.Seq`). Test zuerst rot: `AHugeCounterWrittenByAModDoesNotFreezeUpdates`, `AHugeCounterDoesNotHideARealInterruptedInstall`, `OnceTheRelayHasItsOwnCounter...`. Der Handeinbau bleibt: Setup entfernt den eigenen Zähler, wenn es das Relay ersetzt, bis dahin (noch nicht gesät) gilt der Datenordner und wird einmal übernommen. Abgelehnt: den höheren Zähler zusätzlich über eine Bündel-Kennung zu beglaubigen (Setup schreibt keine Kennung, der Weg über das Entfernen genügt). Bleibt offen: der allererste Start nach einem 5.5.2-Update übernimmt den Datenordner einmal ungeprüft.
  - MOMI-Urteil (MITTEL): Zeilen je Mod ersetzen die Summenzeile nicht mehr; sie muss zusätzlich mindestens einen eingebauten Mod nennen (`MomiLog.Check`, `Test-MomiLog`, `momi_check`; Selbsttests ergänzt, der PowerShell-Selbsttest ist hier nicht gelaufen, kein PowerShell). `MomiLog.ForeignSkipped` entfernt (nirgends benutzt; Setup meldet fremde ausgelassene Mods).
  - Baukasten-Laufzeit (MITTEL/NIEDRIG): ein unbrauchbarer Tabelleneintrag stoppt nicht mehr die anderen. Figur: Step-Ereignis und Spawn-Schritt je Figur in `try`, bei Fehler wird die Figur abgeschaltet (Instanz weg, einmal geloggt, `bad`), Fehlerliste auf 8 begrenzt wie in den anderen Teilen. Ziele: je Ziel ein `try` mit `dead`, und Board, Ziele, Szenen, Kisten laufen je in eigenem `try`.
  - MOMI "Aborted (core dumped)": kein Fehler im Einbau, aber echter Ballast: der erwartete Abbruch am Ende (Taste lesen ohne Eingabe) schrieb bei jedem `deploy.sh` ein Kernabbild von rund 300 MB. `deploy.sh` und `run_momi` rufen MOMI jetzt mit `ulimit -c 0` und ohne die Shell-Meldung auf. Unter Windows nur die harmlose ReadKey-Zeile in `momi-log.txt.err`.
  - Baukasten-Bau: sicherte beim Bauen seine eigenen Sicherungen mit (13 GB), behoben in da10c6d; das Kit wurde neu gepackt.
  - Abgelehnt: 5.5.2-Host mit 5.5.3-Joinerin MIT Paket zeigt über die Rollen-Abkürzung keine Meldung (Labor). Der Titelweg meldet es; die Abkürzung ist ein Laborweg, und der 5.5.2-Host kennt die Kennung nicht.
- Nachlauf s553-fix2 (Sicherheitsprüfung, Befunde HOCH/MITTEL/NIEDRIG):
  - Setup (HOCH): `Setup.ps1`/`setup.sh` entscheiden "neuerer Stand bleibt" nur noch am eigenen Zähler neben dem Programm; `installed.json` im Datenordner zählt dort nie (ein Mod konnte mit einer Riesenzahl die Reparatur lahmlegen).
  - Relay (MITTEL): `attempts.json` und `restart_ok` liegen neben der Exe (für ein 5.5.2-Relay schreibt das neue zusätzlich `restart_ok` im Datenordner, Fehler dort werden geschluckt); Zahlen falschen Typs zählen als 0 statt zu werfen (auch `rename.json`); JSON über 256 KB wird nicht gelesen. Erster Start nach 5.5.2: der Zähler des Datenordners wird nur übernommen, wenn seine `version` zum installierten Mod passt; ohne eigenen Zähler installiert das Relay nichts (Setup stellt ihn her).
  - Baukasten (MITTEL/HOCH/NIEDRIG): Paket-Prüfsumme und Kennung werden beim Einbau neu gerechnet; PNGs im Weitergabe-Paket auf IHDR/PLTE/tRNS/IDAT/IEND gekürzt, feste Zeitstempel; Fehlerbericht verbirgt Benutzername und Heimordner auch bei doppelten Rückstrichen, anderen Laufwerken, `\\?\` und `/run/media` (und sagt, dass `momi-log.txt` Spielordner und andere Mods nennt); `.zip` höchstens 204 MB, Bilder höchstens 8192 x 8192; Rückstrich in SHA256SUMS abgelehnt; Starter rufen Python mit `-I` und PowerShell mit vollem Pfad.
  - Mod (MITTEL): Pakete setzen nur Fakten mit dem eigenen `praefix` (`mp_exs_set_fact`), Brief-`anzahl` 1 bis 99.
  - Abgelehnt/offen: `fiddle/` auf `mt_ext/` beschränken (Gegenstände, Läden, Quests des Pakets leben dort, das ist der Zweck), `ersatz` (nur ein Sprite-Name, harmlos), Quest-Namen aus Tabellen (nicht geprüft), Labor-Instanzen teilen den Safe-Ordner (nur Labor), Randfälle von Uninstall/Setup (NIEDRIG 12); HOCH 2 (Sandbox-Annahme der GML-Dateizugriffe) bleibt ungeprüft, nur im Labor klärbar.
- Nachlauf s553-rc (Spur s553-rc, `int/5.5.3-rc` = `int/5.5.3-stab` plus `int/5.5.3`, Merge ohne Konflikte; Befunde der Reviews):
  - Paket-Vorwort (MITTEL): das Paket wählt sein `praefix` selbst, und es entscheidet, welche Fakten es setzt und welche Quests es startet. Eine Regel in Baukasten (Prüfung R01, Einbau beim Partner) und Mod (`mp_ext_header_ok`, sonst bleibt das Paket ruhig): Wörter aus a-z/0-9, getrennt und beendet durch `_`, mindestens 4 Zeichen, kein Anfang von `mt_ext_on`, kein erstes Wort, das das Spiel für Fakten, Quests und Figuren benutzt (Liste aus den Spielinhalten, in `common.py` und `MpExt.gml`, der Selbsttest vergleicht beide). Der Mod startet, befördert und legt aufs Brett nur Quests mit dem eigenen Vorwort (Brief, Gespräch, Ziel, Brett). Grenze: ein Szenen-Skript (`.mist`) des Pakets kann mit `write_world_fact` jeden Weltfakt schreiben, das prüft nichts (siehe Frage G in den Hinweisen). Nachtrag s553-rc2: Sperrliste um zwölf erste Wörter ergänzt, die der Spielcode selbst per `T2R.read/write` benutzt (`ari`, `child`, `date`, `gave`, `gift`, `pending`, `read`, `rjt`, `slept`, `spouse`, `stork`, `utero`), Selbsttest `praefix = child_0_`; Kit-Texte (Anleitung, LIES-MICH des Weitergabe-Pakets) sagen jetzt offen, dass Szenen, Gespräche und Tabellen den Spielstand beider frei ändern können (nur Pakete von vertrauten Menschen einbauen).
  - Updater (MITTEL): Journal-Schreibfehler sind nicht mehr still. `UpdateStore.WriteJson` meldet Erfolg, der Installer schreibt vor jedem Schritt, der etwas ändert, das Journal (`Advance`) und bricht bei Fehler ab (vor dem Entpacken: Fehlschlag ohne Änderung; mitten im Einbau: Rücknahme aus dem Speicherstand); `store.Safe` gehört zur Schreibprobe. Das neue Relay startet nicht mehr über die Shell (`UseShellExecute = false`); damit ist Punkt C (Fund W7b der Windows-VM) unter Windows NICHT behoben: die VM zeigt den Fehlerdialog trotzdem und hängt 3 min 21 s (Ursache: Fehlermodus ohne `SEM_FAILCRITICALERRORS`, `Program.cs`). Offen, kommt in 5.5.4: `SetErrorMode` und PE-Prüfung vor dem Start.
  - Doku (MITTEL, Sicherheit): die Ablage neben der Exe schützt vor fehlerhaften, nicht vor böswilligen Mods (GML erreicht den Ordner per `<Datenordner>/../..`, Labormessung 09.12.2026); Kommentare in `Program.cs`, `UpdateStore.cs`, `Setup.ps1` und `PLAN-AUTOUPDATE.md` berichtigt, in den LIES-MICH steht: ein fremder Mod ist ein Programm mit allen Rechten des Benutzers.
  - Hochzeit (NIEDRIG): hat der Host noch einen künftigen Hochzeitstag aus einer früheren Verlobung, sendet er bei ihrem Antrag trotzdem `wdd` (MpProgress.gml); `_g.cost` der Adoptionsstatistik wird mit `[$ ]` gelesen. `deploy.sh`: eigenes Log je Lauf.
  - Bekannte Grenzen: gemischt 5.5.2/5.5.3 verliert gleichzeitiges Streicheln und Füttern desselben Tiers einmal Herzen, und die Hochzeitstage können wie bisher auseinanderlaufen. Ein vorhandenes 5.5.2-Erweiterungspaket nach dem Auto-Update mit dem 5.5.3-Paket neu einbauen (`Setup.bat -Ext`, `deploy.sh --ext`); die Kennung des Beispielpakets ist neu.
  - Antwort G: ein `.mist`-Skript läuft in der Mist-VM des Spiels und kennt nur die rund 250 fest eingetragenen Funktionen von `Std.gml` (`create_function`), keine Datei-, Netz-, Prozess- oder Auswertungsfunktion und keinen Aufruf beliebiger GML-Funktionen. Es kann aber im Spiel viel: Weltfakten schreiben (`write_world_fact`), Gegenstände fallen lassen, Status und Leben setzen, versetzen (`__goto`), Szenen abbrechen. Ein Partner-Paket ist also kein Programm mit Rechten des Benutzers, aber mehr als reine Daten.
  - Übernommen von stab/5.5 (Spur s553-rc2, Ausnahme vom Einfrieren, Absturz oder Datenverlust, im Labor belegt, Konflikte nur in MODLOG.md, beide Seiten behalten): d3cff25 (Anfragebrett: veraltetes Annehmen bricht das Spiel ab, jetzt f6e840b), 7a442ff und 9255c8d (Haus-/Hofkauf der Joinerin geht verloren oder Gold fehlt, jetzt c854cdc und 593a978), cb405ed samt 42f6ae8 (Start einer schon laufenden Quest setzt den Zähler eines Spielers zurück, jetzt d7cd51f und d51b5f2). Nicht dabei: 83096b8 (Brief-Börse, kommt in 5.5.4). Der Hochzeitsblock bleibt wie im rc, mit dem Wächter `mp_npc_partner_ok`.
- Nicht enthalten: Schritt A (neue Bündel-Schlüssel, Altordner löschen) kommt in 5.5.4; die Code-Schicht (SDK, `plans/ext-sdk.md`) ist getrennt.
- Merge: einzige Konflikte `MODLOG.md` (beide Seiten behalten) und `mod/gml/MpExtDorf.gml` (Löschung behalten).
- Ungeprüft: alles unter Windows (Setup.ps1, Uninstall.ps1, Umstieg des Journals, Junctions); Erweiterungs-Laufzeit im Spiel nur über die Laborberichte der Zweige.

## 09.12.2026 – 5.5.3 (in Arbeit): Updater-Journal des Relays (Sicherheitskorrektur, Zweig fix/update-journal)

Befund: Journal `install.json` und Zähler `installed.json` des Auto-Updates lagen nur unter `<Spiel-Datenordner>/momi_mp/update`, also dort, wo jeder Mod im Spiel schreiben kann. Beim Relay-Start nahm `RecoverAsync` die Pfade aus dem Journal ungeprüft: ein gefälschtes Journal löschte einen beliebigen Ordner (`NewDir`), schob einen beliebigen Ordner über den Mod (`Backup`), arbeitete in einem fremden Spiel- oder Programmordner (`GameDir`, `Exe`) und gab MOMI-Datei und Prüfsumme vor; ein zurückgedrehtes `installed.json` ließ ein älteres, gültig signiertes Bündel wieder herein. Alle Punkte sind als Tests belegt (`UpdateJournalTrustTests`, vor der Korrektur 24 von 25 rot).

- Eigene Ablage: Journal und Zähler, die gelten, liegen neben der Exe in `<Programmordner>\update` (Windows: `%LOCALAPPDATA%\MistriaMultiplayer\update`), wohin ein fehlerhafter Mod nicht aus Versehen schreibt (ein böswilliger erreicht den Ordner per `..`, siehe Nachlauf s553-rc). `installed.json` im Datenordner wird weiter mitgeschrieben (Setup und Relays bis 5.5.2 lesen es); es gilt nur der Zähler in der eigenen Ablage, sobald das Relay einen hat; der Datenordner kann ihn weder heben noch senken (vorher galt der höhere: ein Mod dort fror Updates ein und hakte ein unterbrochenes Journal als fertig ab).
- Wiederaufnehmen: aus einem unfertigen Journal gilt nichts ungeprüft. Spielordner = der jetzt selbst gefundene; die Ordner für neuen Mod und Sicherung werden aus Spielordner und Zählern selbst berechnet (`mods\.Multiplayer.new-<seq>`, `momi-mp-backup\Multiplayer.bak-<alt>`) und müssen mit dem Journal übereinstimmen, keine Verknüpfungen, die Sicherung muss der Mod `Multiplayer` sein; die Exe muss eine der beiden Relay-Exen im eigenen Programmordner sein. Passt etwas nicht, wird das Journal als `install.json.bad` beiseitegelegt und geloggt ("is not believed"), und nichts wird gelöscht, verschoben oder gestartet. Wird der Spielordner gerade nicht gefunden, bleibt das Journal liegen und nichts passiert.
- Journal im Datenordner: wird nur noch gelesen, solange das Relay keinen eigenen Zähler hat (ein Update, das der 5.5.2-Updater begonnen hat), und dann mit denselben Prüfungen; MOMI kommt dabei aus dem signierten bereitgestellten Bündel, nie aus dem Journal (ohne Bündel läuft kein MOMI, Hinweis auf Setup.bat). Die Schritte werden dorthin zurückgeschrieben, damit ein wiederhergestelltes 5.5.2-Relay sie findet. Danach übernimmt das Relay den Zähler einmal in die eigene Ablage; ab da wird ein unfertiges Journal im Datenordner nur noch beiseitegelegt.
- Steht der Zähler schon auf dem Stand des Journals, gilt die Installation als fertig (Journal `done`), es wird nichts zurückgedreht.
- `staged.json`: die Kennung wird nur als 64 Hex-Zeichen angenommen (sie wird zum Dateinamen). Kaputte Werte in `install.json`, `installed.json` und `staged.json` werfen keine Ausnahme mehr (vorher beendete ein Journal mit falschem Typ das Relay beim Start mit `--restarted`).
- `Setup.ps1` löscht auch das Journal und (wenn es den Code ersetzt) den Zähler in der eigenen Ablage, `Uninstall.ps1` den Ordner; beides unter Windows noch nicht ausgeführt.
- Linux: das Relay installiert dort nie (`StartUpdates` nur unter Windows), liest also kein Journal und legt die eigene Ablage nicht an; der Dienst auf dem Host ändert sein Verhalten nicht, muss beim Rollout aber auf den neuen Bau gesetzt werden.
- Offen: (1) Beim allerersten Start von 5.5.3 nach einem Update durch 5.5.2 gilt der Zähler aus dem Datenordner einmal ungeprüft (nichts Älteres zum Vergleichen). (2) `Setup.ps1`/`setup.sh` entscheiden weiter anhand von `installed.json` im Datenordner, ob ein neuerer Stand bleibt: eine dort hochgesetzte Zahl hält Setup vom Ersetzen ab und sperrt Auto-Updates, solange die Datei so steht (kein Löschen, kein Start). (3) `attempts.json`, `rename.json`, `last_session.json`, `allow_weak_door` und `mp_update.json` liegen weiter im Datenordner: daraus folgen keine Pfade, Löschungen oder Prozessstarts, aber Updates lassen sich damit aufhalten und die Update-Tür umlenken (angenommen wird dort nur ein signiertes, neueres Bündel). (4) Junction unter Windows und der Umstieg 5.5.2 nach 5.5.3 auf echtem Windows sind nur als Unit-Test belegt.

## 09.12.2026 – 5.5.2 (live seit 09.12.2026, Update seq 16; Spur rel552, Zweig release/5.5)

Live 09.12.2026 01:43 bis 01:48 (Spur rel552-release, Stand 7754fa2 auf `release/5.5` = Merge `int/5.5.2-ext` 835b772; nichts gepusht, es gibt keinen Remote). Inhalt: 5.5.1 plus Test-Erweiterung Scheibe 1 hinter dem Schalter "Extension (test)" und als optionales Paket `MistriaTogetherExt` unter `extras/` (Einbau nur über `Setup.bat -Ext` bzw. `deploy.sh --ext`, nie per Auto-Update), dazu die Fixes 80a6dc3 und 561860f (siehe Eintrag "5.5.2 (in Arbeit)"). Draußen (kommt mit 5.5.3): `stab/5.5` ab e0257a5 (0d599c3, abe23fc), `feat/ext-kit`, neue Bündel-Schlüssel.
- Host-Relay-Dienst `mistria-relay` unverändert (Relay-Quelle gleich 5.5.1, `git diff 0030385..7754fa2 -- relay/` leer), nicht neu gestartet; aktiv seit 08.12.2026 23:42, Rolle off ohne Partner. Sein Binär ist nicht byte-gleich mit `mt-relay` im neuen Linux-Paket (3 Byte länger im Paket, neuer Bau aus gleicher Quelle); bewusst nicht getauscht, `update-verify` mit dem Dienst-Binär ist ok.
- `tools/deploy.sh --prod` ohne `--ext`: Mod 5.5.2 im Spiel ("1 mod(s) installed", Manifest 5.5.2, `MT_VERSION "5.5.2"` in den Assets), kein `MistriaTogetherExt` in `~/mistria-mods` und in den Assets. Vorher Sicherung von saves und mod_data (dazu das Bündel seq 15 als `bundle-seq15.mmpu`) unter `~/.local/share/MistriaMultiplayer/backups/vor-5.5.2-20261209-0143`.
- `tools/publish-update.sh` (ohne Schalter, alte Bündel-Schlüssel): seq 16, Version 5.5.2, Bündel-ID 5f2c6ca3…52b63, 51 Dateien, gmlcheck 41 Dateien, Tests 668 + 18 grün; `update-verify` ok mit dem laufenden Dienst-Binär, dem 5.5.0- und dem 4.9-Binär. Angebot in `momi_mp-persist/update/offer` (Link aus `/dev/shm` geprüft).
- `UPDATE_SEQ=16 tools/package.sh upload` nach Proton Drive `/my-files/Mistria-Together-Windows` und `/my-files/Mistria-Together-Linux`; zurückgeholt: update-seq.txt 16, VERSION.txt "Mod 5.5.2, Stand 7754fa2", SHA256 von `mt-relay.exe`, `Setup.ps1`, `Setup.bat` und Linux-`mt-relay` gleich lokal, `extras/MistriaTogetherExt/manifest.json` mit 5.5.2. Die Ordner waren beim Hochladen nicht geteilt (`sharing status` N/A); der Nutzer teilt selbst.
- Die Joinerin bekommt 5.5.2 per Auto-Update vom Host-Relay (jedes 4.x-, 5.5.0- und 5.5.1-Relay nimmt seq 16 an) oder per `Setup.bat` aus dem Paket; beides ohne Erweiterungspaket.
- Bekannte Grenzen: siehe Eintrag "5.5.2 (in Arbeit)" (Paket nur auf einem PC sperrt Koop auch bei Schalter aus; 5.5.1-Joinerin gegen Host mit Paket bleibt ohne Hinweis bei "Waiting"; Dorfbewohner-Abgleich nur bei gleicher Version; Stand mit Erweiterungsinhalt lädt ohne Paket nicht sicher). Nicht geprüft beim Ausrollen: eigene Host-Sitzung mit 5.5.2, Paket nicht probeinstalliert (Windows-VM W1-W5 lief vorher auf 835b772).
- Erweiterung einschalten (Sache des Nutzers, erst wenn beide 5.5.2 haben): Spiel auf beiden PCs zu, Spielstände beider sichern (Host: saves und mod_data wie oben). Joinerin: im entpackten seq-16-Paket `Setup.bat -Ext`. Host: `tools/deploy.sh --prod --ext` aus `release/5.5`. Danach beide den Schalter "Extension (test)" im Co-op-Menü. Paket immer auf beiden oder keinem.
- Rückweg auf 5.5.1 (Ziel 0030385; Spiel auf beiden PCs zu): Host: Relay-Dienst bleibt. Erweiterung war eingebaut: vorher `~/mistria-mods/MistriaTogetherExt` entfernen (Stände mit Erweiterungsinhalt aus der Sicherung oben nehmen). Mod per `tools/deploy.sh --prod` aus 0030385 (eigener Arbeitsbaum, detached). Hat die Joinerin 5.5.2 noch nicht, Angebot zurück auf seq 15: `bundle-seq15.mmpu` aus der Sicherung nach `momi_mp-persist/update/offer/bundle.mmpu` (über `.tmp` und `mv`), seq-Zähler bleibt 16. Hat sie 5.5.2, kommt sie nur mit höherer seq zurück: im 0030385-Arbeitsbaum `tools/publish-update.sh` (wird seq 17, alte Schlüssel) für das Auto-Update oder `UPDATE_SEQ=17 tools/package.sh upload` für Setup.bat; vorher bei ihr `mods\MistriaTogetherExt` löschen, falls eingebaut; nie ein Paket mit seq 16 oder kleiner (kept-Falle). Das nächste Bündel danach ist seq 18, sonst seq 17.

## 08.12.2026 - 5.5.2 (in Arbeit): 5.5.1 plus Test-Erweiterung Scheibe 1 (Zweig int/5.5.2-ext)

- Stand: Merge von `spike/ext-slice1` (5ed382d) und `stab/5.5` (4c1a6a7, 5.5.1 mit Autostart-Fix) auf `int/5.5.2-ext`; danach `stab/5.5` 8d87f83 (5.5.1 live, Update seq 15: Absturzschutz Titelbild 70bc4c7, LIES-MICH "Neu in 5.5.1", MODLOG) nachgezogen. Version 5.5.2 in `mod/manifest.json`, `mod-ext/manifest.json`, `MT_VERSION`; `tools/package.sh` bricht jetzt auch ab, wenn `mod-ext/manifest.json` eine andere Version hat. Buendel mit den ALTEN Schluesseln (kein `--new-names`), nichts ausgerollt.
- Nachlauf nach den drei Reviews (23:30): (1) `Setup.ps1`: die Schleifenvariable `$ext` ueberschrieb den Schalter `$Ext` (PowerShell ignoriert Gross-/Kleinschreibung), Setup.bat brach in Schritt 3 ab; jetzt `$suffix`. (2) Ein Partner OHNE `ext`-Feld (4.x bis 5.5.1) gilt fuer ein Spiel ohne Paket als gleich (`mp_ext_same`, an den drei Stellen: Zustand, Weltkopie, Titel-Urteil); der Host schickt die Weltkopie ohne Urteil, wenn er kein Paket hat (eine alte Titel-Joinerin schreibt keinen Zustand). Mit Paket bleibt so ein Partner gesperrt. (3) Die Joinerin uebernimmt den Fakt `mt_ext_on` vom Host auch als "aus" (fehlt er im Weltstand, wird er auf false geschrieben); `on` gilt nur mit Paket. (4) Titel-Zustand mit `zz: true`, der Host wartet am "Next Day" nicht auf eine Titel-Joinerin. (5) `deploy.sh --prod` ohne `--ext` erneuert ein vorhandenes Paket, statt es zu loeschen; Loeschen mit `"${EXT_DEST%/}"`. (6) Uninstall (Windows und Linux) warnt, wenn das Paket mit entfernt wird; Setup meldet, wenn `--ext` wegen eines neueren Auto-Update-Stands uebergangen wird. (7) LIES-MICH: Sperre bei ungleichem Paket (auch bei Schalter aus), 5.5.1-Partner, ausgelassenes Paket nach Spiel-Update.
- Abgelehnt: `requires_hooks` mit `game.title_entered` und `audio.music_selector` bleibt (beide stehen im Hook-Katalog von MOMI 0.18.0, `minInstallerVersion` ist 0.18.0). Paketkennung nur mit Listenlaengen (Standfeld in die Kennung: 5.5.3). `extras/` vor dem Kopieren leeren: `dist/` liegt in Proton Drive, `package.sh` loescht dort bewusst nichts.
- Bekannte Grenzen 5.5.2: Ein Paket auf nur einem PC sperrt das Koop-Spiel auch bei Schalter aus (die Kennung haengt am eingebauten Paket; bewusst, sonst koennten Weltkopien Orte nennen, die der andere nicht kennt). Ein 5.5.1-Spiel als Titel-Joinerin gegen einen Host MIT Paket bleibt bei "Waiting" (Code von 5.5.1). Dorfbewohner-Abgleich nur bei gleicher Version (`mp_npc_partner_ok`): 5.5.1 gegen 5.5.2 ohne ihn. (Der Stand "nicht gefahren" ist seit 09.12.2026 überholt, siehe Nachlauf.)

- Nachlauf 09.12.2026 (Spur s552b-fix, nach Laborlauf 552b `tests/lab/runs/2026-12-09-552b-lab.md` und Windows-Probe `2026-12-09-552b-win.md`): behoben 80a6dc3 (Dorf-Übergang ohne `player_direction`, die Figur landete nach dem Tor in der Wand; Prüfung `tests/lab/ext-map/check_arrival.py`, Regel: Übergänge am linken/rechten Kartenrand brauchen `player_direction`), 561860f (`mp_lab_dorf scene` hält die Sperre von `mp_extd_step` ein), Merge `stab/5.5` 8f883c4. Gefahren und bestanden: Titelweg mit echtem Paket auf beiden, Paket nur bei einem PC (Hinweis, kein Absturz), 5.5.1 gegen 5.5.2 in beide Richtungen, Setup.ps1 mit/ohne `-Ext`, Neuinstallation, Uninstall, Update 5.5.1 auf 5.5.2 (W1-W5) in echter Windows-PowerShell.
- `Errors=7` aus L1: kein Spielfehler. Der Zähler "Errors (calls)" im Overlay zählt Aufrufe von Debug-Funktionen, die ohne Paket nicht existieren (`mp_xf_state`, `mp_w_state`, nur von Laborhelfern gerufen). Im Alltag mit Schalter aus und ohne Paket steht er auf 0, auch nach dem Tageswechsel. Nichts geändert.
- Bekannte Grenzen (nicht behoben, begründet): (a) Ein 5.5.1-Spiel als Joinerin gegen einen 5.5.2-Host MIT Paket bekommt keinen Hinweis (bleibt bei "Connected. Waiting for your partner to start the game..."), der Host zeigt nur "Waiting for partner". 5.5.1 ist live und lässt sich nicht nachbessern; ein Host-Hinweis wäre neue Funktion, die den Titelweg anfasst. Abhilfe steht in LIES-MICH (beide dieselbe Version, Paket auf beiden oder keinem). (b) Der Hinweis bei Paket nur auf einer Seite erscheint als ein Toast; danach zeigt der Host nur noch "Waiting for partner". (c) Hält man beim Verlassen eines Hauses die Taste gedrückt, schreibt das Spiel während der Überblendung "We are in the void" ins Log; rein kosmetisch. (d) Ein Spielstand mit Erweiterungsgegenstand (`mt_xf_herb`) lädt ohne Paket im Lauf 552b ohne Absturz (der Gegenstand wird durch einen unbekannten ersetzt, Fehlerzeile im Log); frühere Läufe meldeten "Invalid Save" nach Quest-/Weltänderungen, LIES-MICH warnt weiter vor dem Laden ohne Paket. (e) Nicht gefahren: ein Paket, das MOMI nicht übersetzen kann; Setup 5.5.2 über einen per Auto-Update eingebauten 5.5.1-Stand (nur der Zweig mit höherer seq, W2b); echte Netzlaufzeiten (Labore liefen auf localhost); das Grafikkarten-Durchreichen der Test-VM meldet seit den Windows-Update-Neustarts Code 43, vor Läufen mit echtem Spiel dort erst wiederherstellen.

## 08.12.2026 – 5.5.1 (live seit 08.12.2026, Update seq 15; Spur rel551, Zweig release/5.5)

Live 08.12.2026 23:42 bis 23:47 (Spur rel551-release, Stand 70bc4c7 auf `release/5.5` = Merge `stab/5.5` 4c1a6a7; nichts gepusht, es gibt keinen Remote). Inhalt: Fixes von `stab/5.5` seit 5.5.0 (Station neben der Partnerin 2186c67, Gebaeude 404a113, Regen-Zauber der Joinerin f82311a), Titelbild und Splash S56 (546d322, 444a382, a90f096) und der Autostart-Fix (11d5369, e581396); ohne die Test-Erweiterung (`spike/ext-slice1` bleibt draussen, Nutzerentscheidung 23:20).
- Host-Relay-Dienst `mistria-relay` auf den neuen Linux-Build `mt-relay` gesetzt (alter als `mistria-relay-svc.5.5.0.bak` daneben; Banner „Mistria Together Relay“, `[UPDATE] ... key built in`, hb zaehlt, Rolle off ohne Partner). Der Dienst-Build ist byte-gleich mit `mt-relay` im Linux-Paket.
- `tools/deploy.sh --prod`: Mod 5.5.1 im Spiel („1 mod(s) installed“, ein Mod-Ordner `Multiplayer`, die drei S56-Sprites dabei). Vorher Sicherung von saves und mod_data unter `~/.local/share/MistriaMultiplayer/backups/vor-5.5.1-20261208-2343`.
- `tools/publish-update.sh`: seq 15, alte Buendel-Schluessel (ohne `--new-names`), Buendel-ID 37d4c818…3f40c, 39 Dateien, gmlcheck 29 Dateien, Tests 668 + 18 gruen; `update-verify` ok mit dem neuen Binaer, dem 5.5.0-Binaer und dem 4.9-Binaer. Das Angebot liegt dauerhaft in `momi_mp-persist/update/offer` (Link aus `/dev/shm` per tmpfiles), uebersteht also Neustarts.
- `UPDATE_SEQ=15 tools/package.sh upload` nach Proton Drive `/my-files/Mistria-Together-Windows` und `/my-files/Mistria-Together-Linux`; zurueckgeholt: update-seq.txt 15, VERSION.txt „Mod 5.5.1, Stand 70bc4c7“, SHA256 von `mt-relay.exe`, `Setup.ps1`, `Setup.bat` und Linux-`mt-relay` gleich lokal. Die Ordner waren beim Hochladen nicht geteilt (`sharing status` N/A); der Nutzer teilt selbst.
- Die Joinerin (noch 4.x, 5.5.0 nie installiert) installiert 5.5.1 von Hand mit `Setup.bat` aus `Mistria-Together-Windows`. Ein 4.x- oder 5.5.0-Relay nimmt das Buendel seq 15 auch per Auto-Update an. Kein Co-op im Mischbetrieb vor ihrem Setup.
- Nicht geprueft: S56-Titelgrafik unter Windows (kein VM-Lauf, siehe Eintrag 5.5.1 in Arbeit), Paket nicht probeinstalliert, eigene Host-Sitzung mit 5.5.1 vor dem Buendel.
- Rueckweg auf 5.5.0 (Spiel auf beiden PCs zu): Host: Angebot loeschen (`rm -f ~/.local/share/FieldsOfMistria/momi_mp-persist/update/offer/bundle.mmpu`); `systemctl --user stop mistria-relay`, `mistria-relay-svc` als `.5.5.1.bak` sichern, `.5.5.0.bak` zurueckkopieren, Dienst starten; Mod per `tools/deploy.sh --prod` aus 6c63c10 (eigener Arbeitsbaum, detached). Joinerin: hat sie 5.5.1, kommt sie nur mit hoeherer seq zurueck: im 6c63c10-Arbeitsbaum `tools/publish-update.sh` (wird seq 16, alte Schluessel) fuer das Auto-Update, oder `UPDATE_SEQ=16 tools/package.sh upload` fuer Setup.bat; nie ein Paket mit seq 14 oder 0 (kept-Falle). Das naechste Buendel danach ist seq 17, sonst seq 16. Spielstaende bei Bedarf aus der Sicherung oben.

## 08.12.2026 - 5.5.1 (in Arbeit): Fixes und Titelbild, ohne Erweiterung (Zweig fix/551-autostart, ab stab/5.5)

- Nutzerentscheidung 08.12.2026 23:20: 5.5.1 ohne die Test-Erweiterung (`spike/ext-slice1` bleibt draussen), nur die Fixes von `stab/5.5` seit 5.5.0 (Station neben der Partnerin 2186c67, Gebaeude 404a113, Regen-Zauber der Joinerin f82311a), Titelbild und Splash S56 und der Autostart-Fix. Bruecke wie 5.5.0: das Buendel traegt die alten Schluessel, jedes 4.x- und 5.5.0-Relay nimmt es per Auto-Update an.
- Autostart-Fix: Startet jemand nach 5.5 das alte 4.x-Setup.bat und spielt sofort, baut das Relay das Buendel nach Spielende ein und startet neu mit `--restarted` (nach der Umbenennung `--renamed`). Dieses Relay zaehlt nicht als normaler Start und fuehrte darum keine Pflege aus: die Autostart-Verknuepfung blieb auf der 4.x-Exe, ab der naechsten Anmeldung lief ein 4.x-Relay neben dem 5.5-Mod. Jetzt biegt `Upkeep` die Verknuepfungen auch dann auf die eigene Exe zurueck (Bedingung wie bisher: der Autostart startet dieses Relay); Alt-Exes loescht es weiter nur nach einem normalen Start, Run-Werte werden weiter nur gelesen.
- Test: `ARestartedRelayStillBendsALinkToTheOldExeBackToItselfButKeepsTheOldExes` (LegacyUpkeepTests) rot vor dem Fix (Verknuepfung blieb auf der Alt-Exe), gruen danach. Windows-VM nicht gefahren (Zeitrahmen), Windows-Pfad nur ueber die Test-Doubles (`FakeAutostart`).
- Nachbesserung nach dem Review (MITTEL 1): Ein neu gestartetes oder uebergebenes Relay (Namensfamilie neu) biegt Verknuepfungen jetzt schon am ersten Tick um, ohne Relay-Alter, Ruhezeit und Abfragetakt (Test `ARestartedRelayBendsALinkAtItsFirstTickEvenBeforeItsAge` rot vorher, gruen nachher). Alt-Exes loescht weiter nur der normale Start. Ein Relay unter altem Namen geht unveraendert den Umbenennungsweg.
- Bekannter Rest 5.5.1 (MITTEL 2, Review): Die Titelbild-Atlasseite `UIAtlas_1` und die drei PNGs sind nur unter Linux belegt (Labor und produktiver Start); unter Windows gab es keinen VM-Lauf mit diesen Commits. Nach ihrem Setup.bat den ersten Spielstart abwarten; Rueckweg: "Rueckweg auf 4.9" im Eintrag 5.5.0; der Schalter `title_art` (Einstellungen) schaltet nur den GML-Teil ab, die Atlasseite baut MOMI immer ein.

## 08.12.2026 - 5.5.1 (kommend), S56: eigener Titel und Splash (Zweig v6/s56-titel, ab stab/5.5)

- Weg (Spike): Das Spiel baut seinen Titel in `TitleMenu.gml` in einer Kette (`start()`: Studio-Logo, FMOD-Logo, dann `setup_background`, `setup_main_screen`). Der Hook `ui.menu_opened` kommt zwischen `spawn_menu` und `start()`; die Kette liest die beiden Methoden erst beim Ablauf, darum ersetzt `MpTitleArt.gml` sie auf dem Menue-Objekt (Original bleibt als `mt_art_*_orig`, Schalter aus = nichts wird ersetzt). Der Hintergrund ist ein Bildknoten auf eigener Leinwand hinter allem (bleibt auch hinter Settings und Load Game), der Splash ein Bildknoten plus schwarzer Grund als `LinkId.Await` vor dem Aufbau des Hauptbilds (also nach den Logos des Spiels, vor dem Menue), das Logo tauscht das Bild von `menu.logo` und waechst nach oben in den freien Streifen und behaelt seine Unterkante; der Streifen ist danach weg, `mt_title_fit` schliesst deshalb zwei Zeilen der Luecken zwischen den Knoepfen (Abstand 60 auf 56 Pixel im 960er-Bild, Continue sitzt etwa 24 Pixel tiefer, Exit gleich), die festen Klickstellen des Labors treffen die Knoepfe weiter.
- Sprites: MOMI nimmt PNG plus `.meta.toml` mit `atlas = "UI"` aus `mod/animations/UI/MistriaTogether/` und legt eine neue Seite `UIAtlas_1` an (die alte UI-Seite ist voll); `string_to_asset("spr_mt_title_bg")` findet sie. `sprite_add` aus Dateien gibt es in dieser Engine nicht (das Spiel benutzt es nirgends). `tools/make_title_art.py` skaliert nur (1920x1080 = 4 x 480x270, Logo 1200 breit, vormultipliziert); archiv waechst um etwa 9 MB, das Mod-Paket um 4,7 MB.
- Splash: 2,5 s mit 0,35 s Ein-/Ausblenden (`get_timer`, bildraten-unabhaengig), jede Taste, Maus oder Pad (`keyboard_check(vk_anykey) || mouse_check_button(mb_any) || gamepad_check_any()`, Flanke; eine beim Start gehaltene Taste zaehlt erst nach dem Loslassen) und die eigenen Ueberspringen-Tasten des Spiels beenden ihn sofort; `_rt.art_splash_done` = einmal je Start. Das Logo bekommt seine Groesse vor dem Co-op-Einschub in demselben Bild (`width`/`height` von Hand, die Anordnung des Spiels rechnet erst am Bildende).
- Schalter: Konfigurationsschluessel `title_art` (Standard an), Zeile "Custom title screen" im Co-op-Reiter (auch solo) mit Hinweis. Im Labor (MMAPI-Debug an) bedeutet ein fehlender Schluessel aus: `lab.sh continue/newgame/coop` klicken feste Stellen und andere Spuren duerfen nicht auf einen Splash warten; ein Titel-Test setzt `title_art: true`.
- Fallen: (1) `set_scale` markiert den Knoten nicht als veraendert (`cache_is_dirty` selbst setzen). (2) Der Co-op-Einschub (`mt_title_insert`) laeuft im selben Bild wie der Aufbau und liest die Logo-Hoehe: ohne direkt gesetzte Groesse rechnet `mt_title_fit` mit der Bildhoehe 479 und stapelt alle Knoepfe. (3) Der Titel hoert nicht auf den Debug-Agenten (der Rahmen laeuft dort nicht): Zustand nur ueber Bildschirmfotos und Mod-Protokoll.
- Absicherung nach dem Review (MITTEL 1): Haengt das Mod sich nicht ein, wenn `setup_background`, `setup_main_screen`, `on_close` oder `skip_in_progress` fehlen (Spiel-Update), und faellt jede spaeter vom Spiel gerufene Stelle bei einem Fehler auf den Spieltitel zurueck (Splash endet, Logo bleibt das des Spiels), statt das Spiel bei jedem Start abstuerzen zu lassen. Den Schalter erreicht man erst ueber den Titel, ein Absturz dort hiesse JSON von Hand bearbeiten.
- TB6 (neu): Update-Bruch simuliert (Feld `skip_in_progress` umbenannt): Stand 546d322 rot (Absturzfenster "no such field"), mit den Schutzstellen gruen (Spieltitel mit Co-op-Knopf, Spiel laeuft). TB2 zusaetzlich mit Shift links (eigener Weg des Mods), TB4 leert vorher das Mod-Protokoll. Zweitlauf TB1 bis TB5 nach der Aenderung gruen (Labor 4).
- TB5 ehrlich gelesen: Gruen ist der S56-Anteil (Schalter an gegen aus: Engine +0,09 s, Titel bedienbar +0,29 s, Grenze je 1 s; "an" mit per Taste uebersprungenem Splash gemessen, ein echter Start ist bis zu 2,5 s Splash laenger, das ist gewollt). Das Plankriterium "hoechstens 1 s laenger als ohne Mod" ist **rot, wegen des Basis-Mods** (schon vor S56 +1,47 s Engine-Ladezeit gegen ohne Mod, mit S56 +1,26 s); "Titel bedienbar" ohne Mod ist nicht gemessen. Zweitlauf nach den Schutzstellen unter Last anderer Labore (Median Engine/Titel): ohne Mod 6,41/-, Basis-Mod 8,99/10,49, S56 aus 8,63/10,48, S56 an 7,70/9,34: der S56-Anteil liegt im Rauschen (an nicht langsamer als aus), das Basis-Mod kostet +2,58 s Engine. Der Planbesitzer entscheidet: Kriterium auf den S56-Anteil umformulieren oder die Ladezeit des Mods als eigene Spur.
- Offen: Der Ablauf eines echten Starts (Studio- und FMOD-Logo, dann Splash, dann Einblenden) ist im Labor nicht gefahren: dort gilt `DEBUG_TOOLS` und das Spiel ueberspringt die Logos (`TitleMenu.gml` `start()`), nur durch Lesen geprueft (S46). Merge nach release/1.0: Konflikte in `MpMenu.gml` und `TESTS.md` von Hand; dort TB4 und die B-Faelle von S51 einmal mit `title_art: true` fahren. Das Labor kennt den ausgelieferten Standard (an) nicht: ohne Schluessel ist der Schalter im Labor aus. Splash erst bei der Rueckkehr aus dem Spiel, wenn `title_art` beim ersten Titel aus war und danach an wurde (Flagge nur bei an gesetzt). Pad mit wackelndem Stick (`gamepad_check_any` hat keine tote Zone) kann den Splash beenden. Aufloesungswechsel auf dem Titel rechnet die Logohoehe nicht neu bis zum naechsten Oeffnen. Atlasseite `UIAtlas_1` (9 MB) wird auch bei ausgeschaltetem Schalter geladen. Gamepad am echten Pad; Windows-Laptop und andere Aufloesungen (S46); Nachpatch, falls ein Spiel-Update `TitleMenu.gml` aendert (`setup_background`, `setup_main_screen`, `on_close`, `logo`).

Journal. Pfade, IDs, Formate, Fehlversuche, nächster Schritt.

## 09.12.2026 – S33a Dorfbewohner-Sync fertigstellen (Zweig v6/s33a-npc, Labor 6)

- Gebaut: F1 (Partnerwerte, die das Spiel nicht nehmen kann, werden in `mp_npc_do` bzw. beim Eingang der Probe abgewiesen: Blick 0-3, Animation Text, Raum bekannt, Zeitplanname Text), F2 (Folgenende nicht auf eine belegte Zelle), Laborhilfen `MpLabNpc2.gml`. Rot/grün im Labor, Bericht `tests/lab/runs/2026-12-08-s33a.md`.
- FUND: Blickrichtung außerhalb 0-3 beendet das Spiel nativ (`NpcAnimationHandler.gml:100`, an try/catch vorbei).
- FUND: town (790, 1154), Zelle 98x144, liegt auf beiden Seiten in einem belegten Block (Sitzplatz); von dort kein lokaler Weg.
- REGEL Labor (bis 09.12. 05:00): `npc-stress.sh S8` erst nach Offline-Studie des Absturzes `par_NPC.gml:503`. Studie erledigt im Review-Nachlauf (siehe unten), S8 wieder freigegeben.
- Review-Nachlauf 09.12.2026 (9307329): URSACHE S8 belegt am Spielcode: `par_NPC.gml:465-503` rechnet nach einer Blockade durch einen anderen Bewohner den Weg neu ab `owner.x/y`; liegt die Instanz in einer belegten Zelle, gibt es keinen Ersatzweg und `assert_neq` beendet das Spiel. Der Absturzort (790, 1154) liegt in der Türnische eines Hauses (Block 736-815 x 1120-1167, Zellen um die Tür frei). Gefolgt wird dorthin, weil Proben des Host beim Hineingehen in die Tür in belegten Zellen liegen und das Gleiten Ecken schneidet; endet das Folgen ohne Schreiben (ihr Raumwechsel, alle 30 s in S8), bleiben Daten und Instanz dort.
- FIX: Proben auf belegter Zelle werden nicht gefolgt (nur gezählt), Gleiten auf belegte Zelle nimmt die Probe. Rot/grün über `mp_lab_npc_feed nps` (`docs/v6/s33a/rot-review2-b.txt`).
- FUND: nach jedem künstlichen Folgen-Ende (Laborhilfe) springt ein gehender Bewohner binnen 1 s weit (balor 916,1300 -> 644,1056), auch von freier Zelle; Ursache nicht untersucht (REFINE LATER).
- REGEL Labor: kein Konsolen-`new_day` während des 2:00-Umfallens; Tageszusammenfassung „Next Day“ per `lab.sh click <i> 1775 1020`; am Festtag Gipfel betreten startet `shooting_star_solo` und beendet den Tag.
- Wiederherstellen: Labor 6 aus `~/.cache/mistria-lab6/backup-s33a`.
- REFINE LATER: `nw` (Folgen je Bild) 306-440 µs bei 26 Bewohnern; mit K3 messen (`perf-lagen.sh`, S06).

## 08.12.2026 – S51 Paket B2: Kanal auf dem Titel (Zweig v6/s51-b2-titelkanal, Labor 4)

- Gebaut: `MpLobbyUi.gml` (Titel-Zustand schreiben, Gegenstelle lesen, `mt_lobby_tick`), reiner Teil in `MpLobby.gml` (`mt_lobby_is_title`, `mt_lobby_split`, `mt_lobby_title_state`, `mt_lobby_peer_ev`, `mt_lobby_sig_of`), Filter in `mp_read_state` (Titel-Zustand mit `ti` = 1 ist kein Partner, liegt in `global.mp_title_peer`), eine Zeile in `mt_title_tick`. Offline 124 Tests (neu `tests/gml/lobbytitle.test.js`, 12 Fälle).
- FUND: Das Relay des Hosts schickt Zustände nur an Sitzungen, die selbst einen gesendet haben. Die Joinerin auf dem Titel sah deshalb nie einen Block. Lösung: Gruß aus `header.sid` der Weltkopie (PLAN-LOBBY 3.2). Alter Host: kein `sid`, kein Gruß.
- FUND Labor: `remote.json` vom letzten Mal macht die Joinerin zur `legacy`; `mt_lobby_title_open` löscht sie. Stale `out.json` einer alten Sitzung ignoriert das Relay (Datei älter als sein Start).
- REGEL Labor: der Titel hat keinen Debug-Agenten; Titel-Helfer laufen über `lab_title.json` (`s51b2-t.sh`). `tests/lab/runs/2026-12-08-s51-b2.md`.
- REFINE LATER: Der Titel-Zustand bleibt nach dem Weggehen bis zur Stale-Zeit (15 s) sichtbar, solange `mt_lobby_title_close` nicht gerufen wird (B3 ruft es beim Zurück und beim Start). Der Kopf der Weltkopie wird als ganze Datei gelesen (20 ms, einmal je Kopie); ein kleiner Kopf als eigene Datei im Relay wäre billiger (Relay-Kette, nicht B2). Szenen-Warten bei einer Titel-Partnerin nur mittelbar belegt (`mp_partner` leer).

## 08.12.2026 – S51 B2 Review-Nachlauf (Labor 5, Port 7782; Labor 4 gehörte s56)

- MITTEL 1 (Titel gegen Titel kommt nie zustande) behoben: `RelayHost.PushToAll` sendet auch an eine Sitzung ohne `PlayerId`. Test `HostSendsItsStateToAJoinerWhoHasSentNone` rot, grün; im Spiel TT1 rot (altes Relay) und grün. Das Netzteil braucht dasselbe (Anforderung S17, PLAN-LOBBY 3.2).
- MITTEL 2 (Host-Titelzustand trifft alte Joinerin) gemildert, nicht ausgeschlossen: `mt_lobby_peer_is_old`, `MT_LOBBY_QUIET_MS`. Grenze: bis 15 s Sicht, solange das Relay den letzten Zustand behält (LB7c).
- Belegfehler Plan/TESTS: der Satz „Schalter aus liest nichts“ aus dem Plan ist im Labor nicht fahrbar (Agent braucht den Schalter), nur offline belegt; Plan-Statuszeile angeglichen.
- Befunde 3 (Selbst-Unsichtbarmachen, entspricht dem Stecker ziehen), 4 (Kommentar `mp_title_peer`), 5 (Kommentar `mt_lobby_title_close`) in Kommentare; 6 (Laborhaken) kein Fix nötig.
- Regel Labor: ein Titel-Zustand lässt sich nicht zurückrufen; ein Test mit altem Leser braucht `nofilter true` und `noblock true` in der Welt.

## 08.12.2026 – v6/merge-stab55: stab/5.5 (a4db98a, 21 Fixes seit 4ab804b) in release/1.0 (dd7b378), noch nicht gemergt (Labor 7)

- Konflikte: MODLOG (beide Seiten), MpLab (beide Laborhelfer), `mp_hook_map_path`: im selben Ort bleibt die Bewohnerin im Raum stehen (v6, S07), bei einem Ortswechsel springen die Daten zum Ziel und ihr Körper im Raum wird entfernt (5.5, Hochzeitstag), nicht im Raum: kommt am Ziel an. Folge: der S07-Fall "im Raum, Ziel in anderem Ort" endet mit Ortswechsel statt Stehenbleiben (Probe `map_path_none`), kein Absturz.
- Im Spiel grün (zwei echte Spiele, Labor 7): I9, ST1, SW2b, Hochzeitsszene mit Wartefenster, Fenster-offen (Partnerin wartet, Start auf beiden nach dem Schließen), Wegsuche-Haken (Stadt/Haus, Hochzeitstag, vorher gelaufene Bewohnerin), FQ1, FQ1b. Bericht `tests/lab/runs/2026-12-08-merge55.md`, Fotos `docs/v6/merge55/`.
- REGEL Labor: nach `lab-up.sh` auf a zuerst `e` ("I overslept..."), erst dann Szene auslösen (Absturz ConversationDriver.gml:94); `mp_lab_goto` nie ohne Argument. `lab.sh shot` nur mit absolutem Pfad.
- REFINE LATER: Angebot "Play this scene alone? <Name> isn't here yet" erscheint auch bei einer Partnerin im Raum mit offenem Fenster.


## 08.12.2026 – S49 Teilpaket 1: Figur im Host-Stand (Zweig v6/s49-hoststand, Labor 3)

- Gebaut: `mod/gml/MpFarmhand.gml` (Prüfer, Lesen, Anwenden, Beidatei, Schnappschuss-Teil), Haken in `MpWorld.gml`, `MpBoot.gml`, `MpMenu.gml` (Schalter `farmhand`, Standard aus). Lauf und Fälle: `tests/lab/runs/2026-12-08-s49.md`, Fotos `docs/v6/s49/`.
- REGEL: `save.game_loaded` feuert am Anfang von `load_game`, VOR Kalender und Uhr; `save.game_saving` am Anfang von `save_game`, die Uhr läuft weiter. Fingerabdruck `fp` vergleicht nur `wcal`; Wahl der Generation im ersten Bild nach dem Laden (`mt_fh_settle` aus dem Bildtakt in MpBoot, `game.room_changed` feuert für den ersten Raum nicht).
- REGEL: kein `is_ptr` in GML (`typeof(v) == "ptr"`), das Makro heißt `GAME_VERSION` (nicht `GM_version`); `Inventory.deserialize` zählt `slot.updates` nicht hoch, Leiste und Rüstung zeichnen sich nur darauf neu (`mt_fh_touch`); `crown_cooldown` undefined = keiner.
- REGEL Labor: `try_read_json_file`/`save_text_file` nehmen nur absolute Pfade im Datenordner der Instanz (Datei in den Ordner der anderen Instanz kopieren); MMAPI-Agent: Argumente "true"/"false" werden Booleans (neuer mmapi.py).
- Messung (Figur 83 KB kompakt): Lesen 6 ms, Prüfen 2,5 bis 4 ms, Anwenden 7 ms, Schreiben der Beidatei 1 ms.
- Sicherung Labor 3: `backup-s49` in Labor 3 (a-data, b-data, mistria-mods, assets.zip); zurückgespielt, `diff -rq` leer, Zeit 15:00.
- Offen: siehe Laufbericht (Teilpaket 2). REFINE LATER: Beidatei kompakt statt eingerückt (140 KB statt ~87 KB; Buch = 86 %), Aussehen gegen Namenslisten prüfen, bei kaputter Figur am Beitritt zum Titel zurück.

- Prüfrunde 08.12.2026 (Commit db3845a): Befunde H1 bis H7, M1 bis M6 behoben (Einzelheiten im Laufbericht). Prüfer baut jede Struktur aus bekannten Feldern neu (H1), Anwenden mit Rückstellung (`mt_fh_undo`), Titelbeitritt: `seen` im Figurteil, ohne `seen` bis zu 3 neue Weltkopien im Abstand von 6 s, kaputte Figur -> Rolle aus mit Hinweis `fh_leave`, `mt_fh_reset` bei New Game und im Titel, Speichern in jeder Rolle außer join. Offline rot (23 von 34) dann grün (34 von 34).
- REGEL: `tools/gmlcalls.py` lehnt ein Spiel-Funktionsnamen ohne `()` als Wert ab; Namensmengen aus Spielfunktionen in einer anonymen Funktion aufrufen.
- Im Spiel NICHT gelaufen: Labor 3 scheiterte am NVIDIA-Treiberkonflikt (Kernelmodul 620.73, Bibliotheken 620.85, `vulkan: failed to find physical device`), kein Mod-Fehler. Labor 3 zurückgespielt (`diff -rq` gegen `backup-s49` leer). Nachholen nach dem Neustart: HS0, HS1, HS1T, HS9, HS10, HS10A, HS21, HS22, K1 bis K5, INV-NOMOD, SG1 bis SG8, CC1 bis CC6 (Laborhilfen `mp_lab_fh_forge`, `mp_lab_fh_feed`, `mp_lab_fh_reset`).
- REFINE LATER (abgelehnt oder verschoben): `gold_to_gain` höchstens 1000 in `mp_ql_item_sane`; zwei fehlgeschlagene Speicherungen verdrängen eine Generation; `required_tags` der Rüstung prüfen; `obj`-Regeln (song_overrides, pronouns, last_bed_used) nur nach Größe; Rückkehr zum Titel statt nur Rolle aus bei kaputter Figur (ihr Spiel behält die Weltkopie, sie darf nicht speichern, bis der temporäre Stand in Teilpaket 2 kommt); Beidatei bei jedem Solo-Speichern auch mit `figs: []`; `refresh_achievements`, Anzeige der Werte nach dem Anwenden.
- Prüfrunde 2 08.12.2026 (Commit bae4326): Befunde 1 bis 9 abgearbeitet (Einzelheiten im Laufbericht, Abschnitt Prüfrunde 2). Pflichtschlüssel je Abschnitt, Feldprüfung für Pronomen, Lieder, Glockenton, Quest-Fundstücke, Untergrenzen der Werte, kein stilles Weglassen mehr, Figur nur bei Rolle join, Hinweis "fh_stale". Im Spiel grün: HS0, HS1, HS10, HS10A in zwei Runden.
- BEDINGUNG vor dem Einschalten von `farmhand` im Live-Betrieb: (a) Befund 6, der Host kennt die Joinerin beim Titelbeitritt erst mit der zweiten Weltkopie; echter Fix braucht Beitritts-Handschlag oder Relay-Änderung; (b) Befund 7, Schlüssel `c:` ist selbst gemeldet, es braucht die `s:`-Identität aus S13; bis dahin nur Labor.
- REFINE LATER: Sichern und Löschen der Beidatei per Menü (Plan §11 Nr. 14 sagt: bleibt in 1.0); `mp_lab_fh_feed` mit `stale` wahr, damit der Hinweis im Spiel gemessen werden kann.
- REGEL Labor: `mp_lab_role` ohne Argument setzt die Rolle auf "off"; nie zum Lesen aufrufen.

## 08.12.2026 – S03 Diagnose-Berichte: Nachweis und Lücken (Zweig v6/s03-diag, Labor 7)

- Nachweis: DG1 bis DG5 liefen am 07.12.2026 (Tafel hatte recht, `TESTS.md` auf release/1.0 trägt die Ergebnisse). Neu DG6 bis DG10 gelaufen, alle PASS (`tests/lab/runs/2026-12-08-s03.md`, Belege `docs/v6/s03/`).
- Lücke geschlossen: `diag_out.json` ist eine Liste (bis 3 Berichte, `MP_DIAG_OUT_MAX`), ein einzelner Bericht bleibt ein Objekt. Relay nimmt beides und jeden (`seq`/`up_s`) nur einmal. SteamID-Muster ohne `\b` (`id_7656…` blieb stehen). `npc_sync` stand schon im Zustand (Konfigschlüssel `npc_sync3`).
- Messung: erzwungener Lag (20 Rechenprozesse auf dem Kern des Spiels, 16 s) -> `frame` beim Host 7,8 s nach Lastbeginn; ERROR-Zeile -> beim Host im selben Sekundenschritt. Sendepause 10 s je Joinerin hält den zweiten Bericht zurück.
- REGEL: Lag im Labor braucht 20 Rechenprozesse auf dem Kern (6 erzeugen nur `tick`); Affinität danach mit `taskset -a -p ffffff <PID>` zurücksetzen. Sicherung Labor 7: `backup-s03-a`, `backup-s03-b`, `backup-s03-mistria-mods` im Laborordner.

## 08.12.2026 – S07 GML-Hüllen gegen die Wegsuche-Abstürze (Zweig v6/s07-huellen, Labor 2)

- AP23 `mp_hook_map_path`: ohne Kartenweg im Raum des Spielers bleibt der Bewohner stehen (`ItineraryItem(start, start, 0)`), sonst springt er ans Ziel; in Szenen läuft die Wegsuche des Spiels; eine Logzeile je Bewohner und Tag. AP24 `mp_npc_inv` (nur Joinerin, jedes Bild): Default-Instanz mit Daten in einem anderen Raum (Pathfinding erst nach 61 Bildern, nicht ausgeblendet, keine Szene) wird auf Default gesetzt, Weg gelöscht, zerstört; Zähler nach Zustand und letztem Schreiber in `mp_lab_npc_stats`. AP25: `mp_lab_enter/goto/farm` antworten "not ready", solange `CALENDAR` fehlt.
- Rot und grün, beide Rollen, Fotos in `docs/v6/s07/`, Bericht `tests/lab/runs/2026-12-08-s07.md`. Kosten 32 us je Bild (`f_npcinv`, 22 Instanzen). Stresstest 12 von 14 bestanden; S1 und S9 fielen einmal durch (ohne Spur der Hülle) und bestanden beim Wiederholen, auch am Stand davor.
- Regeln: `mp_lab_wayfail` nie mit einer gesperrten oder rasterlosen Zelle im selben Raum (Absturz `cannot get to their destination`, par_NPC.gml:174, Spielverhalten, nicht die Kartenwegsuche); kein Laborbefehl, während die Nachtzusammenfassung steht.
- Wunschbrunnen-Absturz: Quelle `obj_wishing_well.gml:65` liest `CALENDAR.season()` vor dem Spielobjekt, kein Wegsuche-Fehler (K12 war falsch zugeordnet).
- Review-Nachtrag (Spur s07-fix, Labor 2, Stand d712d74): Host im Raum nachgemessen rot (`crash-rot4-a.txt`); S1 und S9 je fünfmal alt (b74bd96: je 4 von 5, die Ausfälle im ersten Lauf nach frischem Start) und neu (5 von 5): das Flackern gibt es auch ohne die Hülle, kein Befund dieses Schritts, offen für S33a. `mp_npc_inv` zählt nicht in der Pause und steht in `try`, der Haken fängt Namenssuche und Log. `f_npcinv` 41 us Mittel, 141 us Spitze (Gasthaus). Bericht Nachtrag in `tests/lab/runs/2026-12-08-s07.md`.
- REGEL: `tools/deploy.sh` nie ohne `source <labor>/env.sh` (sonst geht es in den Standardlabor-Ordner `~/.cache/mistria-lab`); passiert am 08.12.2026 10:35, dort Mod und `assets.zip` auf Stand d712d74 gesetzt (kein Spiel lief, keine Spielstände berührt).
- Offen: Absturz auf gesperrte Zelle im selben Raum (lokale Wegsuche, nicht gesehen im echten Spiel); Pathfinding-Zweig des Wächters nicht im Spiel ausgelöst; Windows nicht geprüft; die 27 nativen Rust-Panics sind mit GML nicht heilbar. Wiederherstellung Labor 2: `backup-s07` im Labor 2, Diff leer.

## 08.12.2026 – v6/s04-notspeicher: Notspeicher bei Absturz (Host-Stand), Schritt S04

- Quelle `feat/crash-save` (253147f) umbenannt (mt_/MT_) auf `feat/rename-550` übernommen: `MpCrashSave.gml`, Haken in `mt_install`, `es_busy` in `mt_modsave_data`, `mp_lab_crash`, Tests CS1 bis CS5.
- Beide offenen Fragen im Labor geklärt: `exception_state` ersetzt den Rückruf des Spiels, unser Rückruf ruft `create_world_error_context` zuerst auf (Verkettung, `error_log.json` hat dieselben Schlüssel plus `emergency_save`); `save_game` läuft im Rückruf (0,32 bis 0,36 s). Der Rückruf bleibt auch nach `mp_lab_to_title` und erneutem Laden wirksam.
- Neu gegenüber dem Zweig: Joinerin schreibt nichts Dauerhaftes (`skipped: joiner`, Plan S04 Aufgabe 3); Konfigschlüssel `crash_save` (Standard an); Tag „Emergency“ im Laden-Menü (`save_tag_emergency`); Erfolg wird am Slot geprüft: der alte Slot wird vorher zu `.prev` verschoben (das Spiel listet nur `.sav`) und kommt bei Fehlschlag zurück. Die erste Fassung meldete bei gesperrtem Ordner „written“, weil der alte Slot noch lag.
- Regel: `save_game` liefert nichts zurück und setzt `Game.last_serde_path` auf den Notfall-Slot. Im Absturzbericht steht `last_save_path` weiter der zuletzt gespeicherte reguläre Stand (der Bericht entsteht vor dem Notspeichern, gemessen: `…1326837064.sav`).
- Continue (Einzelspiel) lädt nach einem Absturz den Notfall-Stand (neuester Zeitstempel). Im Co-op zählt ein Notfall-Stand eines Hosts als Host-Stand (`mt_save_is_host`: Continue-Auswahl, Cursor). Offen: Entscheidung, ob Einzel-Continue ihn laden soll (S02/S49).
- Nachlauf der Befunde (08.12.2026, Labor 6): H1 alter Slot geht bei Ausnahme in `save_game` nicht mehr verloren (`mp_emergency_write`: alter Slot nach `.prev`, bei jedem Fehlschlag zurück, Rest `.prev` wird beim nächsten Lauf zurückgeholt, Begleitdatei-Schlüssel `emergency` wird zurückgenommen). H2 Notfall-Stand hat eigene Begleitdaten (`emergency` in der Begleitdatei: Truhen in NPC-Häusern, fällige Szenen) und lädt sie getrennt vom regulären Stand. `md5_file` gibt es in der Laufzeit nicht (nicht verwenden).
- Nicht erfasst: Einfrieren, native Abstürze; kein periodisches Speichern.
## 08.12.2026 – 5.5.0 (live seit 08.12.2026, Update seq 14; Umbenennung Mistria Together; Spur rel550, Zweig release/5.5)

Live 08.12.2026 (Spur rel550-release, Stand 410e01d auf `release/5.5`, eingefroren aus `stab/5.5`; `stab/5.5` bleibt Arbeitszweig; nichts gepusht, es gibt keinen Remote): Host-Relay-Dienst `mistria-relay` auf den neuen Linux-Build `mt-relay` gesetzt (Dateiname `mistria-relay-svc` und Unit bleiben, alter als `.5.2b4.9.bak` daneben; Banner „Mistria Together Relay“, `[MT] Relay started`, hb zählt), `tools/deploy.sh --prod` (Mod 5.5.0 im Spiel, „1 mod(s) installed“, ein Mod-Ordner `Multiplayer`), `tools/publish-update.sh` (seq 14, Bündel-ID 770ae6d8…b9b6, 32 Dateien, gmlcheck 28 Dateien, Tests 666 + 18 grün; `update-verify` ok mit dem neuen Binär und mit dem 4.9-Binär als Brücke), `UPDATE_SEQ=14 tools/package.sh upload` nach Proton Drive `/my-files/Mistria-Together-Windows` und `/my-files/Mistria-Together-Linux` (update-seq.txt 14, VERSION.txt „Mod 5.5.0, Stand 410e01d“, SHA256 von `mt-relay.exe`, `Setup.ps1`, `Setup.bat` in Proton gleich lokal).
- Die Joinerin installiert 5.5.0 von Hand mit `Setup.bat` aus dem neuen Ordner (Nutzerentscheidung, letztes Mal von Hand). Der neue Proton-Ordner ist nicht automatisch geteilt; der Nutzer teilt ihn selbst. Kein Co-op zwischen Host-Update und ihrem Setup.bat (Mischbetrieb 5.5/4.x im Spiel nie getestet). Altes entpacktes Paket und dessen Setup.bat nicht mehr benutzen (stuft still zurück, L12).
- Paket immer mit `UPDATE_SEQ` der Veröffentlichung hochladen: mit 0 oder einer kleineren Zahl hält `Setup.ps1` ihren 4.x-Stand für neuer (kept-Falle, VM-Fall L7 e2).
- Das Host-Angebot (`momi_mp/update/offer/bundle.mmpu`) liegt in `/dev/shm` und ist nach jedem Host-Neustart weg (auch das 4.9-Angebot war seit dem Neustart 15:58 weg). Bis 5.5.1 nach jedem Neustart neu hinlegen: `O=~/.local/share/FieldsOfMistria/momi_mp/update/offer; mkdir -p "$O" && cp <rel550>/dist/update/bundle.mmpu "$O/bundle.mmpu.tmp" && mv "$O/bundle.mmpu.tmp" "$O/bundle.mmpu"`. Nacharbeit: Angebot dauerhaft ablegen (tmpfiles-Zeile), nur mit Ja des Nutzers.
- Beobachtet: UDP 7777 ist bei Rolle off nicht gebunden (kein Fehler, das Relay bindet erst als Host). Das Relay meldet `state: exe=new old_folder=yes in_sync=unknown`: die Kopie der alten Mod-Daten wartet, weil `GameProbe` jeden FieldsOfMistria-Prozess zählt, auch die Laborspiele. Der Mod übernimmt die alten Daten beim ersten Lesen selbst (`MpLegacy.gml`), die Relay-Kopie holt nur spätere 4.x-Änderungen nach. Vor dem Deploy Sicherung von saves und mod_data unter `~/.local/share/MistriaMultiplayer/backups/vor-5.5.0-20261208-2112`.
- Nicht geprüft: echter Laptop (Defender/SmartScreen für die neue unsignierte `mt-relay.exe`, Firewall-Frage, geplante Aufgaben), Mischbetrieb im Spiel (L8 nur Relay-Ebene), L12 Runde 2, eigene Host-Sitzung mit 5.5.0 vor dem Bündel. Windows-VM: L6, L7, L11, L12 Runde 1, L13 Runde 2 PASS (auf ae33f2e bzw. 8efa625; bis 410e01d im Relay nur `LegacyModData.cs`, per Unit-Test).
- Rückweg auf 4.9 (Spiel auf beiden PCs zu): Host: Angebot löschen (`rm -f ~/.local/share/FieldsOfMistria/momi_mp/update/offer/bundle.mmpu`); den alten Mod-Datenordner sichern und die Daten aus `mod_data/mistria_together` dorthin zurückkopieren (saves/*.json, backup_*.json, `mistria_together.json` unter dem alten Dateinamen), sonst sieht 4.9 einen veralteten Stand; `systemctl --user stop mistria-relay`, `mistria-relay-svc` als `.5.5.0.bak` sichern, `.5.2b4.9.bak` zurückkopieren, Dienst starten; Mod per `tools/deploy.sh --prod` aus `release/5.2-beta4` (Arbeitsbaum r52b4). update-seq bleibt 14, das nächste Bündel ist seq 15. Joinerin: `Uninstall.bat` aus dem neuen Paket, dann `Setup.bat` aus dem alten Ordner `Mistria-Multiplayer-Windows` (seq 13); nie per Auto-Update-Bündel zurück (ein umbenanntes 5.5-Relay baut ein 4.9-Bündel als `mt-relay.exe` ein, danach ist das Auto-Update aus); ihre Mod-Daten sinngemäß zurückkopieren, falls sie unter 5.5 gespielt hat.

## 08.12.2026 – stab/5.5: Fehler "failed to make small_coop" beim Joiner nach dem Coop-Bau (Labor 10)

- Fehler: baut ein Spieler aus dem Bauplan das Gebaeude, steht beim anderen im Spielprotokoll `ERROR failed to make small_coop @ ...` (Grid.gml, load_objects), danach ein unnoetiger Welt-Neuabgleich ("bspawn: it does not fit here").
- Ursache: der Bauplan liegt als Fuellteppiche (`BlueprintFiller`, `node_rug_id`) auf jeder Zelle; beim Bauen entfernt das Spiel sie (`erase_rug_node`). `mp_scan_grid` sendete die Ereignisse in der Reihenfolge Objekt weg, Objekt neu (`bspawn`), erst danach Teppich weg (`rgone`, `mp_housing_diff`): beim Partner lagen die Teppiche noch, `write_building_to_location` scheiterte (can_write_object_on_node, Teppich auf der Zelle).
- Fix: `mp_housing_diff_gone` (MpHousing.gml) sendet die `rgone` vor den neuen Objekten (Aufruf in `mp_scan_grid`, MpMutations.gml); `mp_housing_diff` behaelt `rspawn` und Tische danach.
- Nur Anzeige und ein Neuabgleich, kein Absturz, kein Datenverlust (hotfix=false).

## 08.12.2026 – stab/5.5: Handeinrichtung unter Windows (Laborfall L13, Windows-VM)

- Fehler (VM-Lauf `win550-L13-r1`): (1) eine Hand-Verknüpfung im Autostart auf die 4.x-Exe im entpackten Paket (anderer Ordner) blieb nach der Umbenennung stehen: bei jeder Anmeldung die Windows-Abfrage zur heruntergeladenen Datei, und ein 4.x-Relay konnte neben dem neuen starten. (2) Setup.bat 5.5 löschte die Alt-Exe, obwohl ein HKCU-Run-Wert auf sie zeigte; der Wert zeigte danach ins Leere.
- Ursache: `SelfRename.Prepare` und `Upkeep.Care` verglichen das Verknüpfungsziel nur mit der Alt-Exe im eigenen Ordner; `Setup.ps1` sah Run-Werte nie an.
- Fix Relay (`AutostartExtensions.LinksToOldExe`, Autostart.cs; `RelayExeNames.Names`): Umbenennung und Pflege übernehmen auch Verknüpfungen auf eine Alt-Exe in einem anderen Ordner (Ziel: die eigene neue Exe; Fenster-Exe nur, wenn es sie hier gibt), aber nur, wenn der Autostart dieses Relay startet (eine Verknüpfung oder ein Run-Wert nennt eine seiner vier Exes). Ein von Hand aus einer anderen Kopie gestartetes Relay lässt die Verknüpfungen stehen, sonst zeigte der Autostart in einen Ordner, der später gelöscht wird. Das Relay schreibt weiter nie in die Registry.
- Fix Setup (`Remove-OldStartupLinks`, Common.ps1): entfernt jetzt auch HKCU-Run-Werte, die eine Relay-Exe beider Namensfamilien starten, und läuft in Setup.ps1 vor dem Löschen der Alt-Exe; gilt damit auch für Uninstall. Meldung „Alte Autostart-Einträge entfernt: N“.
- Grün: `dotnet test` 664 + 18 (4 neue Tests in LegacyRenameTests.cs, vorher rot), `gmlcheck.sh`, `check-names.sh` 0/0. Die PowerShell-Funktion lief einzeln in der Windows-VM (Windows PowerShell 5.1): alle drei Skripte parsen, drei Run-Werte auf Relay-Exes und eine Verknüpfung entfernt, fremde Werte (ähnlicher Name, anderes Programm, DWORD) und fremde Verknüpfung unberührt.
- Nicht geprüft: Setup.bat 5.5 als ganzer Lauf und die Umbenennung mit dem neuen Relay in der VM (Wiederholung von L13 steht aus, Paket und Bündel dafür sind neu gebaut, siehe `tests/lab/runs/win550-runbook.md`). Geplante Aufgaben prüft weiter niemand.

## 08.12.2026 – stab/5.5: Joinerin-Tageswechsel meldet "couldn't spawn a dig site"

- Fehler (joiner-dig-site-spawn-error): Archaeology-ERROR im Log der Joinerin an einzelnen Tageswechseln (Labor 8: 1 von 3 Tagen, Host nie), nur Meldung, kein Absturz.
- Ursache: `initialize_grid` hängt die Grabungs- und Sammelzellen des Raums bei jedem Aufruf an Listen, die die ganze Sitzung leben (GridInitialize.gml:10-27). Jede Weltkopie des Hosts baut die Gitter der Joinerin neu, die Listen wuchsen je Kopie um die ganze Liste (Labor: 24 statt 12 allgemeine, 10 statt 5 besondere Zellen in Raum 87). `spawn_dig_sites` wählte eine doppelte Zelle zweimal, der zweite Wurf trifft die belegte Fläche (Archaeology.gml:198). Sammelzellen zählten ebenso doppelt (weniger Fundstücke bei der Joinerin).
- Fix (`mp_initialize_grid`, MpWorld.gml): leert vor `initialize_grid` die Listen des Raums in `ARCHAEOLOGY` und `FORAGEABLES`; die drei Aufrufer (Weltkopie: Innenräume und Orte, Anbau-Ereignis in MpMutations.gml) nutzen sie.
- Grün: nach Neustart und Beitritt 12/5 Zellen auf beiden Seiten, nach 5 Tagen mit je einer Weltkopie unverändert 12/5, 0 Meldungen auf a und b. hotfix=false (kein Absturz, kein Datenverlust).
- Nicht geprüft: Verhalten auf echtem Windows; Fundstellen-Zahl im Vergleich zum Host über viele Tage.

## 08.12.2026 – stab/5.5: Joinerin-Uhr nach Rückgang des Hosts auf früheren Spielstand

- Fehler (joiner-clock-held-after-host-reload): Lädt der Host einen früheren Stand desselben Tages, hielt `mp_clk_hold` die Uhr der Joinerin, bis seine Zeit ihre eingeholt hatte (bis etwa 20 Spielstunden). Rot im Labor 8: Host 60 502 -> Laden -> 36 268, Joinerin blieb 60 795 über 60 s.
- Ursache: Die Halte-Regel ("nie zurück", 07.12.) kann einen Host-Ladevorgang nicht von einem veralteten Text oder einem Host-Menü unterscheiden.
- Fix (`mp_read_state`, MpManager.gml): Fällt `clk` des Hosts gegenüber seinem letzten Text um mehr als `MP_CLOCK_BACK` (5 Spielminuten; Hosts Uhr geht sonst nie zurück, veraltete Texte sind Sekunden alt), setzt sie `CLOCK.time` direkt zurück (wie `mp_joiner_day_tick`) und löst den Halt.
- Grün: Wiederholung 36 724/36 681 gleich nach dem Laden, danach beide laufen (39 000/38 995). Nachbar: Host-Uhr 20 s eingefroren, Joinerin hält (Rückwärtsschritte `back_n` 0 über 1 770 Bilder), danach läuft sie mit. hotfix=false (kein Absturz, kein Datenverlust).
- Nicht geprüft: Joinerin, die mit späterer Zeit als der Host neu beitritt (kein vorheriger Host-Text, Halt bleibt), Tagesrückgang des Hosts.

## 08.12.2026 – stab/5.5: Szenen-Takt nach Relay-Abriss der Joinerin

- Fix in `MpIntro.gml`: iadv-Schritte der Partnerin werden in `global.mp_scene.pend` gesammelt und im Lockstep-Tick einzeln angewendet (`mp_scene_drain_adv`), statt nur beim Eintreffen. Regel: Ereignisse, die ein Fenster nur einzeln annimmt, nie beim Eintreffen anwenden und sonst verwerfen. Labor 8 grün, Bericht `tests/lab/runs/2026-12-08-stab55.md`.
- Review-Nachbesserung: `mp_scene_drain_adv` läuft im `try` und verwirft bei Fehler den Kopf der Warteschlange (sonst wirft er jedes Bild neu); Überlauf ab `MP_SCENE_PEND_MAX` schreibt `[MT] scene pend full`. Regel: **nie eine Szene starten (mp_lab_due), solange "I overslept..." offen ist** (Spielabsturz `bad object undefined`, ConversationDriver.gml:94; Bericht in docs/crashhunt/stab55-scene-while-fainted-window-open-error_log.json).

## 08.12.2026 – Stabilisierungszweig stab/5.5 (Labor 8 und 10)

- Zweig `stab/5.5` ab `feat/rename-550` (4ab804b, enthält 4.9 mit `p_tibr`), Arbeitsbaum `stab55`, Version bleibt 5.5.0. Nur Labor 8 (Port 7785) und Labor 10 (Port 7787).
- Labor 10 angelegt: Reflink-Kopie von Labor 8 (Spielkopie, Mod-Ordner, Spielstände), `~/.cache/mistria-lab10/env.sh` mit Port 7787, eigenes `XDG_CACHE_HOME`. Relay beider Labore: `relay/MistriaTogether.Relay/bin/Release/net10.0/mt-relay` aus `stab55` (`dotnet build -c Release`).
- Rauch (beide Labore, `tools/deploy.sh` dann `tools/lab-up.sh`): Mod 5.5.0 auf beiden Seiten, a Host `listening`, b Joinerin `connected`, MMAPI-Kopfzeile Errors=0, beide im Haus, Sommer 1 / 700 Münzen. Einzige ERROR-Zeile im Spielprotokoll: Steam-Start im Labor (bekannt, harmlos).
- Sicherungen je Labor: `~/.cache/mistria-lab8|lab10/backup-stab55` (fortgeschrittener Stand Sommer 1 Jahr 1, Stufe 2, 700 Münzen, mit Mod 5.5.0) und `start-fresh` (frischer Hof Frühling 1, 6:30, 50 Münzen, Host-Spielstand von a nach b kopiert). Zurückspielen: `~/.cache/mistria-lab8/restore.sh <8|10> [backup-stab55|start-fresh]` (Spiele vorher mit `lab.sh stop`), prüft per `diff -rq`/`cmp`. Ältere Vor-5.5-Sicherung von Labor 8: `backup-vorher-beta4.8`.
- Laborhinweis: Titel „Co-op → Open my farm“ nutzt die Konfig-Port 7777 (Live-Relay!), im Labor nie anklicken; Rollen über `mp_lab_role`, Relays von Hand (`lab-up.sh`). Frischer Hof: Titel „New Game“ (960,402), Vorspann mit `e`, Antworten per Klick, „Start Game“ (1740,1022), danach `mp_lab_save_here`.

## 08.12.2026 – 5.5.0 Umbenennung, Nachlauf der Befunde (Zweig feat/rename-550, Labor 9)

- Gemergt: `fix/flaky-relay-test` (9f5e80e), `hotfix/tib-merge` (daa1d3a), `release/5.2-beta4` (4.9 live, Seq 13, in Hilfszweig mit `rename-mt.sh` umbenannt; einziger Code-Unterschied `p_tibr` in `mt_ev_person_once`, Version bleibt 5.5.0); Umbenennungsskript und `check-names.sh` danach grün (M5).
- Behoben: M1 (Verknüpfung ohne Ziel), M2 (Undo löscht nur eigene Dateien), M3 (Schreibzeit statt Dateiversion, Setup.ps1 nicht gelaufen), M4 (sofortige erste Kopie plus Inhaltsmerker `.legacy-sync.json`, e9d756d), L1 bis L6. L7 bleibt offen für Frage 13 (im Plan vermerkt).
- Prüfstand: `dotnet test` 658 + 18 grün (3 Läufe), `gmlcheck.sh` grün, `check-names.sh` text 0 / names 0.
- Labor 9 (L2, L10, L10b, L14): bestanden; Details in `tests/lab/runs/2026-12-08-rename-550.md`. Wiederherstellung: `~/.cache/mistria-lab9/backup-r550b`, Diff leer.
- Regel: Altänderung gewinnt über Inhalt, nicht nur über Alter; ein 5.5-Spiel, das vor dem Relay startet, liest einmal den alten Stand.
- Offen: alle Windows-Fälle (L6, L7, L11 bis L13, Setup.ps1, COM-Verknüpfung, HandoffAsync, Care).
- Nachlauf 2: 4.9 gemergt (795e17f), N2 und N3 behoben (zuletzt gesehener 4.x-Stand, Hash aus der Kopie mit FileShare.ReadWrite|Delete), dotnet test 660 + 18 grün (2 Läufe), Labor 9 L2, L10, L14 bestanden (`tests/lab/runs/2026-12-08-rename-550.md`, Rückspielung `backup-r550c`, Diff leer). N4 bis N6 im Plan vermerkt, nicht behoben.


## 08.12.2026 – 5.2.0-beta4.9 (live seit 08.12.2026, Update seq 13; Hotfix-Stapel; Spur b49, Zweig int/5.2-beta4.9)

Live 08.12.2026 (Spur b49-release, Stand 8987f14, `int/5.2-beta4.9` per `--ff-only` nach `release/5.2-beta4`, nichts gepusht): Host-Relay-Dienst `mistria-relay` auf den neuen Linux-Build gesetzt (alter als `.5.2b4.8.bak` daneben, UDP 7777 gebunden), `tools/deploy.sh --prod` (Mod 5.2.0-beta4.9 im Spiel installiert), `tools/publish-update.sh` (seq 13, Bündel-ID a98d5e93…2278, gmlcheck 27 Dateien, Tests 607 + 18 grün, `update-verify` ok), `UPDATE_SEQ=13 tools/package.sh upload` (VERSION.txt, update-seq.txt und Linux-Relay in Proton Drive gleich lokal, SHA geprüft). Nicht geprüft: Auto-Update bei der Joinerin, Windows. Beide PCs zusammen aktualisieren (Mischbetrieb 4.8/4.9 verliert bei gleichzeitigem Einlegen weiter). Rückweg auf 4.8: Relay-Binär aus `.5.2b4.8.bak` zurück, Mod aus Stand b54066e per `tools/deploy.sh --prod`, Bündel seq 12 neu veröffentlichen geht nicht rückwärts (seq nur aufwärts), also als seq 14 mit Stand 4.8.

Aufgebaut auf `release/5.2-beta4` (b54066e = 4.8 live), je `git merge --no-ff`, keine Konflikte. Version 5.2.0-beta4.9 (`manifest.json`, `MT_VERSION`; das Relay trägt keine eigene Versionsnummer). Inhalt:
- `hotfix/tib-merge` (ca52706): Abgabekisten verlieren keine gleichzeitigen Einlagen mehr. Die Joinerin schickt nur den Unterschied (`p_tibd`), der Host wendet ihn an und gibt zurück, was nicht passt (`p_tibr`). Einzelheiten und Messung oben im Abschnitt „Abgabekisten verlieren gleichzeitige Einlagen“, Bericht `tests/lab/runs/2026-12-08-tib-fix.md`. Review-Auflage (a) umgesetzt: `p_tibr` steht in `mp_ev_person_once` (`MpMutations.gml`), eine Rückgabe kommt bei Weltkopie-Wiederholung nicht zweimal. Auflage (b) (echtes Kistenmenü bei der Joinerin) ist erfüllt: Laborlauf TB-M, Bericht `tests/lab/runs/2026-12-08-b49.md`; die Anzeige im offenen Menü hinkt der Änderung des Partners 0,6 bis 2 s nach, die Daten stimmen.
- `fix/flaky-relay-test` (ec21362): `ClientSession.Dispose` entsorgte das `WriteLock`, ein wartender Sender hing, die Spieler-ID der Joinerin blieb bis zum Relay-Neustart gesperrt. Eine Zeile; erklärt auch den zeitabhängigen Test `DisconnectWithQueuedStatesNeverLocksOutThePlayerId`.
- Alt gegen neu: Ein Partner mit 4.8 legt weiter nach dem alten Weg ein (ganzer Kisteninhalt, `p_tib`); gleichzeitiges Legen verliert dann wie in 4.8. Der volle Schutz gilt erst, wenn beide 4.9 haben (Zustandsfeld `tibd`).
- Prüfstand: siehe Commit-Bericht dieser Spur (gmlcheck, `dotnet build -c Release`, `dotnet test`). Nicht geprüft: Windows, echtes altes 4.8-Binär, gleichzeitige Entnahme desselben Gegenstands aus demselben Platz.

## 08.12.2026 – 5.2.0-beta4.8 (live seit 08.12.2026, Update seq 12; Spur b48-int, Zweig int/5.2-beta4.8)

Live 08.12.2026 (Spur b48-release, Stand 77fca21, `int/5.2-beta4.8` per `--ff-only` nach `release/5.2-beta4`, nichts gepusht): Host-Relay-Dienst `mistria-relay` auf den neuen Linux-Build gesetzt (alter als `.5.2b4.7.bak` daneben, UDP 7777 gebunden), `tools/deploy.sh --prod`, `tools/publish-update.sh` (seq 12, Bündel-ID ad999390…3b54, gmlcheck und Tests grün), `UPDATE_SEQ=12 tools/package.sh upload` (VERSION.txt in Proton Drive gleich). Nicht geprüft: Auto-Update bei der Joinerin, Windows, echtes Steam-Relay. Rückweg: Abschnitt „Zurückrollen auf 4.7“.

Integrationsstand auf `release/5.2-beta4` (zuletzt gemergt b0edf7b, vorher 5f69914), je `git merge --no-ff`: `feat/b48-scenes` (576f113), dann `feat/b48-steam` (26cc8db). Version 5.2.0-beta4.8 (`manifest.json`, `MT_VERSION`). Inhalt:
- Dorfbewohner-Sync (npcsync2) standardmäßig an, mit Schalter „Sync villagers“ im Co-op-Menü (nur der Host schaltet); Konfigschlüssel `npc_sync3`.
- Szenen nie allein: in der Sitzung immer „Waiting for…“, kein Rückfall ohne Verbindung; Quests gemeinsam (`p_qc`, `qleft`).
- Teleport-Angebot an die wartende Partnerin, Anzeige „Partnerin in Zwischensequenz“.
- Diagnose-Berichte an den Host (Relay-Paketart 5, Schlüssel `diag_reports`, Standard an, keine Menüzeile).
- Play over Steam als Standard (Schlüssel `steam2`); Adresse und Port der Joinerin gesperrt, solange Steam an ist.
- „Continue“ im Co-op-Ablauf wählt unter den Co-op-host-Ständen (`feat/coop-continue-picker`, gemergt mit `--no-ff`; Konflikte nur MODLOG und TESTS, beide Seiten behalten).
- Rollout (Entscheidung des Nutzers): Play over Steam bleibt Standard. Der Host wird immer zuerst aktualisiert; die Joinerin bekommt 4.8 nur über das Auto-Update vom Host-Relay. Der Steam-Weg lief noch nie auf zwei echten PCs. Wer über eine Adresse verbindet, muss das Häkchen „Play over Steam“ zuerst entfernen (Adresse und Port sind sonst gesperrt; `docs/LIES-MICH-WINDOWS.txt`, `LIES-MICH-LINUX.txt` sagen es jetzt).
- Erwartung: Der Dorfbewohner-Sync geht auf beiden schon installierten PCs mit 4.8 von selbst an (der Schlüssel `npc_sync3` fehlt dort, fehlend = an; die alten Schlüssel `npc_sync`/`npc_sync2` werden nicht mehr gelesen). Abschalten: Schalter „Sync villagers“ beim Host. Der frühere Absatz „nach dem Update aus“ galt nur für `npc_sync2` und ist überholt.
- Nacharbeit (08.12.2026, Spur b48-polish, aus Merge- und Sicherheits-Review): Teleport-Angebot als Fenster nur einmal je Wartezeit, Erinnerungen als Toast, eine fällige Szene gilt nur als wartend, wenn der Fälligkeitsschritt sie im Raum warten sah (`mp_due_box.told`); `due` in der Beidatei steht bei Schreiben ohne Spielspeichern auf dem Stand des letzten Speicherns oder Ladens (`mp_scene_due_save(_live)`); ein fehlgeschlagener Start einer fälligen Szene nimmt den Eintrag und den halben Start zurück (`mp_scene_start_abort`; derselbe Fehler in `mp_scene_go_tick` bleibt, schon in 4.7); `mp_scene_due_fresh` gibt nur den Gesprächspartner frei und nur in der Phase SPIEL; `sgo` wird wie vom Gate geprüft (Zeichenkette, Ausnahmelisten, `when_sleeping`); Ort vor `mp_scene_tp_place` geprüft; `p_qc` weist NaN ab; Relay loggt eine verworfene `diag_out.json`; `eng.toml` `[mod_configs]` kennt `npc_sync3` und `diag_reports`.
- Konflikte: `MpMenu.gml` (Konfigstruktur trägt jetzt `steam2`, `npc_sync3`, `diag_reports`; Schalter und Diag-Funktion beide behalten), `eng.toml`, `MODLOG.md`, `tests/lab/TESTS.md` (beide Seiten behalten). Hinweis: Der Auftrag nannte `npc_sync2`, im Stand von release/5.2-beta4 heißt der Schlüssel `npc_sync3`; er bleibt so.
- Prüfstand: `tools/gmlcheck.sh` grün (27 Dateien, Aufrufe OK); `dotnet build -c Release` 0 Warnungen, 0 Fehler; `dotnet test` 607 + 18 grün (`DisconnectWithQueuedStatesNeverLocksOutThePlayerId` schlug im ersten Lauf fehl, im zweiten bestanden: bekannt zeitabhängig). Zusammenspiel gelesen; der Laborlauf folgte in b48-polish (nächster Punkt).
- Prüfstand nach dem Stapel-Fix-Merge: `tools/gmlcheck.sh` grün (27 Dateien), `dotnet build -c Release` 0 Warnungen, 0 Fehler, `dotnet test` 607 + 18 grün (erster Lauf, `DisconnectWithQueuedStatesNeverLocksOutThePlayerId` bestand). Im Labor nur die Wartefälle oben offen.
- Laborlauf b48-polish (08.12.2026, Labor 8, Stand c476546): Continue-Auswahl CC1 bis CC3 und CC5, Teleport-Angebot K3 (Host zuerst, Joinerin zuerst), fällige Szene ST4, Brett-Quest K5, Tageswechsel K8 ohne Modfehler; nicht gelaufen: CC4, K3 „Go there“-Sprung, ST6. Bericht `tests/lab/runs/2026-12-08-b48-polish.md`. Nachholen vor dem Ausrollen: ST6 (abgewiesenes Gespräch) und ein echter Wartefall der fälligen Szene (Partnerin in anderem Raum; erwartet: Bewohner läuft im nächsten Bild weiter, `due` und `sw` gesetzt, Fenster einmal, Szene startet auf beiden, sobald sie da ist), dazu einmal „Keep playing alone“ nach gespielter fälliger Szene und die Beidatei auf `due` ansehen. ST4 lief mit beiden im selben Raum und deckt `mp_scene_due_add`, `mp_scene_due_fresh`, den try-Zweig in `mp_scene_due_step`, `told` und `mp_scene_due_save(false)` nicht ab.
- REFINE LATER: `mp_scene_start_abort` (`MpIntro.gml:400-405`, `:475-483`) greift nur bei einem Wurf vor `START_SCENE` (`Mist.gml:321-365`), wo kaum etwas wirft. Wirft es danach (ab `Mist.gml:371`), existiert `runtime` schon und der Abbruch tut nichts; das Spiel räumt selbst auf und markiert die Szene als gespielt. Bei `begin_with_fade_out` liegt der Wurf im Fader-Callback, außerhalb des try. Der Eintrag wird in jedem gefangenen Fall entfernt (keine Schleife), die Szene ist dann aber still verloren, nur eine Logzeile. Im Labor nachstellen.
- Stapel-Fix `hotfix/b47-dup` (fe584dc), mit `--no-ff` gemergt (Konflikte nur `MpLab.gml`, `tests/lab/TESTS.md`, beide Seiten behalten): Er ist Teil von 4.8. Die Nachträge b47-fix bis b47-fix5 stehen hier statt im Abschnitt 4.7; die Version blieb dort 5.2.0-beta4.7, gilt jetzt als 4.8.
- Nachtrag Spur b47-fix (hotfix/b47-dup, Labor 9, nur Labor): lose Bodenstapel vermehrten sich bei jeder Neusynchronisation (Haus, Stapel jenseits der begehbaren Fläche: +6 je Weltkopie, auch in 4.6; Wurf im Flug bei Neuabgleich: Zwillinge auf beiden Seiten). Ursache: die Weltkopie trug keine Stapelkennung (mp_gid); die Joinerin baute die Stapel aus x/y neu, der Spielcode schiebt sie im Spielerhaus Richtung Raummitte (Grid.gml:520), ihr Scan vergab neue Kennungen aus der verschobenen Lage und meldete jeden Stapel als neues isp, der Host legte einen Zwilling an. Behebung (MpWorld.gml mp_world_lost_items/mp_world_load_lost, MpItems.gml mp_scan_items, MpMutations.gml isp-Zweig): die Kennung reist mit der Weltkopie und dem nachgespielten eigenen isp auf der Item-Liste (`items.mp_gid`), der Scan übernimmt sie still; fliegende Stapel gehen mit ihrer Landestelle (final_x/y) in die Kopie. Eigene Handlungen der Joinerin bei ausstehender Kopie (B3/F2) bleiben erhalten. Der Zweig „replayed … own events“ bleibt für isp/ipk stumm (mp_apply_event liefert dort immer false), das ist kein Fehler. Version bleibt 5.2.0-beta4.7.
- Nachtrag Spur b47-fix2 (08.12.2026, Labor 9, Review der Spur b47-fix, alle drei Befunde bestätigt und behoben): (1) Der Host hob einen Stapel auf, während die Joinerin woanders war: `ipk` im nicht aktuellen Raum fand den gespeicherten Eintrag nicht, weil die Kennung nur auf der Item-Liste hing; (2) die Item-Liste des Hosts bekam nie eine Kennung (eigene Stapel und `isp` im aktuellen Raum), die nächste Kopie hatte kein `g`, jede Kopie ergab einen Zwilling; (3) fliegende Stapel bekamen eine geratene Kennung (final_x/y, `#0`). Behebung: `mp_lost_gid(e)` (Eintrag, sonst Liste) in MpItems.gml; Scan setzt `items.mp_gid`; `isp` (aktuell und nicht aktuell) und `ipk` (beide Zweige) lesen Eintrag und Liste und setzen `live_list.mp_gid`/`abs_list.mp_gid`; fliegende Stapel ohne Kennung bleiben aus der Kopie (ihr `isp` nach der Landung ist jünger als `ev_seq` und wird nachgespielt, `mp_ev_hold`). Der Satz zu final_x/y oben gilt nicht mehr. Labor (TESTS.md G1 bis G5): Haus 6 -> 4/4 über sechs Neuabgleiche, Host nicht im Raum drei Kopien 6/6, Host hebt auf: 0/0, Wurf im Flug nie über der Wurfmenge, Wurf bei ausstehender Kopie genau einmal, Farm 6/12/18. Labor-Hilfen: `mp_lab_lost`, `mp_lab_clock_stop`, `mp_lab_fly` mit wait_time -300. REGEL: nie `mp_lab_take_item` (oder ein Aufräumen damit) aufrufen, solange Stapel außerhalb der begehbaren Fläche liegen: die Figur läuft in die Leere, Absturz „50 > 49 in clamp“ (tests/lab/runs/2026-12-08-crash-take-item-void.json). Beobachtung: ein Spieltag dauert rund 14 Minuten, um 2 Uhr hält der Tagesbericht Weltkopien an; Labor mit `mp_lab_clock_stop 1` einfrieren. Version bleibt 5.2.0-beta4.7.
- Nachtrag Spur b47-fix3 (08.12.2026, Labor 9, zweites Review, Befund 1): Szenen im selben Raum legen lose Stapel ab und zerstören sie (`Mist.gml:410-411`), stellen sie am Ende wieder her (:1180). Der Scan meldete sie als `ipk`, die Liste trug `mp_gid`, also kam nach der Szene kein `isp`: Stapel fehlte beim Partner. Fix abc50c3: (a) `MpItems.gml` Scan: ein in `GRID.lost_items` abgelegter Stapel (Kennung `mp_lost_gid`) gilt nicht als aufgehoben, alter Stand bleibt; (b) `MpMutations.gml` `ipk`: die Entfernung aus `lost_items` läuft auch im aktuellen Raum. Labor SC1 (1) Szene nur Joinerin, (2) nur Host, (3) beide, (4) Partner hebt während der Szene auf: a gleich b vor/während/nach, nach Neuabgleichen stabil, G1 und G2 erneut bestanden (`tests/lab/runs/2026-12-08-b47-fix3.md`). Gebäudeabriss (`obj_farm_plate.gml:170-176`) damals nicht im Labor nachgestellt und nicht behoben: der Scan übernahm die Listenkennung still (kein `isp`), der Partner bekam die zurückgesetzten Stapel nicht (behoben in b47-fix4). Offen (nicht angegangen): V1 (Stapel ohne Kennung im Stall/ungescannten Räumen), V2 (Marke `mp_picked_up` auch ohne Treffer), V3 (`mp_recv_pickup` nur beim Raumwechsel geleert).
- Nachtrag Spur b47-fix4 (08.12.2026, Labor 9, nur Labor, Befund A bis C des dritten Reviews): (A) Beim Abriss eines Gebäudes stellt `obj_farm_plate.gml:170-176` die Innenstapel (Stall/Haus, `d_grid.lost_items`) auf den Hof zurück; `restore_lost_items` baut obj_item ohne Zusammenführung. `MpItems.gml` übernahm die alte Kennung still, ohne `isp`, der Partner sah den Stapel nie. Fix: taucht mitten im Aufenthalt ein Stapel mit übernommener Kennung auf, die `mp_items_prev` nicht kennt, sendet der Scan `isp` mit der alten Kennung (nach Raumwechsel/Weltkopie ist `prev` undefined, dort kein Zwilling; die Aussage "nach Szene ist `prev` bekannt" galt nur fuer Szenen, die nach dem ersten Scan im Raum begannen, berichtigt in b47-fix5); im `isp`-Empfänger des aktuellen Raums gilt `already`, wenn `grid.lost_items` dieselbe Kennung hält (Partner hat den Stapel in einer Szene abgelegt). (B) Scan: die Kennungen der abgelegten Stapel werden einmal je Scan gesammelt (`_stored`, träge) statt je Stapel durchsucht. (C) Satz im Nachtrag b47-fix3 berichtigt (Abriss war nicht behoben). Neue Laborhelfer: `mp_lab_plate` (nächstes Namensschild, stellt die Figur darunter), `mp_lab_lost` kennt jetzt Stall-Innenräume (dyn). Labor AB1 (Abriss im Stall, Host und Joinerin, Nacht), SC1 1 bis 4 und 3b, G1, G2: a gleich b, nie Verlust, nie Zwilling (`tests/lab/runs/2026-12-08-b47-fix4.md`). Regeln: nie eine Szene auslösen, solange der Aufwach-Dialog nach `nextday.sh` offen ist (Absturz `tests/lab/runs/2026-12-08-crash-farm-intro-open-dialog.json`); `mp_lab_take_item` bleibt verboten, solange Stapel außerhalb der begehbaren Fläche liegen. Nicht geprüft: Basisstand ohne Fix (Kontrolllauf), Abriss mit Zwischenspeichern. Sicherung der Labor-9-Spielstände: `~/.cache/mistria-lab9/backup-b47fix4-a` und `-b`.
- Nachtrag Spur b47-fix5 (08.12.2026, Labor 9, nur Labor, viertes Review, Befund 1 bis 3): (1) `MpItems.gml` sendete `isp` auch am Ende von Szenen, die vor dem ersten Scan im Raum begannen (Szene mit Ortswechsel, Dates, Szenenstart in den ersten Frames): `prev` war `{}`, die vom Spiel wiederhergestellten Stapel galten als neu mit alter Kennung, ein `isp` je Bodenstapel; hebt die Partnerin einen Stapel vorher auf, baut ihr Empfaenger ihn neu (Zwilling). Fix: die abgelegten Stapel des aktuellen Raums (`GRID.lost_items`, Kennung `mp_lost_gid`) kommen in jedem Scan in `cur`, damit kennt `prev` sie immer; die `_stored`-Sammlung ist weg (der Abriss bleibt gedeckt: seine Stapel kommen aus `d_grid.lost_items`, nicht aus `GRID.lost_items`). (2) Der Kommentar `MpItems.gml:56` und der Satz im Nachtrag b47-fix4 sind berichtigt. (3) G2 aus b47-fix4 (12 -> 8 ohne Rucksackzaehlung) ist nicht belegt und bleibt offen. Labor SC1 5 (gemeinsame Szene `repair_the_bridge_pt_2`, Start Farm, Ende Bruecke mit 6 losen Stapeln): kein `isp` nach Szenenende (alte Fassung im Kontrolllauf: 6 `isp`), a gleich b; Variante Stapel am Endpunkt der Figur: Rucksack plus Boden gleich Wurfmenge (18 + 6 = 24, Boden 0/0). Regression SC1 1, 3b, AB1 (Host), G1 bestanden (`tests/lab/runs/2026-12-08-b47-fix5.md`). Neue Laborhelfer: `mp_lab_evhold` (haelt Ereignisse gegen die Bestaetigung der Partnerin, sonst sind `isp` nach dem Szenenende nicht mehr zu sehen), `mp_lab_evk`. Nicht geprueft: Date-Szene, Szenenstart in den ersten Frames, V1 bis V3. Sicherung der Labor-9-Spielstaende: `~/.cache/mistria-lab9/backup-b47fix5-a` und `-b` (zurueckgespielt, diff leer).

### Zurückrollen auf 4.7

- Vorher die Beidateien beider PCs auf offene fällige Szenen prüfen. `mod_data` liegt im Datenordner des Spiels, nicht im Spielordner (Windows: `%LOCALAPPDATA%\FieldsOfMistria\mod_data\mistria_together\saves`, Linux: entsprechend unter dem Datenordner des Spiels), und nur `*.json` zählt (die `.json.bak` von MMAPI ausnehmen): `grep -l '"due"' <Datenordner>/mod_data/mistria_together/saves/*.json` (Windows: `findstr /m "\"due\"" *.json` im Ordner). 4.7 kennt das Feld `due` nicht und schreibt die Beidatei beim nächsten Speichern ohne es neu; die Szene startet danach nie mehr (das Spiel fragt sie nicht noch einmal an, ein Schlüssel ist schon verbraucht). Erst gemeinsam oder solo zu Ende spielen, dann zurückrollen.
- Konfig: 4.7 liest `steam` und `npc_sync2`, beide fehlen nach 4.8, also beide aus. Nach erneutem Update beides wieder an; die eigene Wahl geht verloren.
- Eine 4.8-Joinerin gegen einen 4.7-Host verbindet nicht (Steam ist bei ihr Standard, seine Steam-Tür ist zu): Häkchen „Play over Steam“ entfernen und die Adresse nutzen.
- Update-Tür nach einem Steam-Beitritt: Die Update-Tür der Joinerin fragt den Host dann nicht mehr per UDP (`relay/MistriaTogether.Relay/Update/UpdateDoor.cs:76`), ein Hotfix oder Rückroll-Bündel erreicht sie nicht von selbst. Bei Steam als Standard der wichtigste Handgriff: Häkchen „Play over Steam“ entfernen und einmal per Adresse beitreten; danach kommt das Update an.

## 07.12.2026 – Bausteine des Dorfbewohner-Sync (Spur b48-int, vor dem Zusammenführen)

Gemergt in `release/5.2-beta4` (je `git merge --no-ff`, Basis 928f724 = 4.7):
- `feat/npcsync2` (c424288): Dorfbewohner-Sync neu gebaut (Phasen, ein Schreibweg `mp_npc_do`), Stresstest Runde 3 in Labor 5 bestanden (`tests/lab/runs/2026-12-06-npcsync2-stress.md`). Konflikte: `MpNpc.gml` ganz vom Neubau (der alte Sync mit `mp_npc_gone_here`, Reisefrist, alter Tür-Zweig entfällt); aus 4.7 bleiben `mp_npc_drop` (gleiche Fassung im Neubau, genutzt von `mp_roommate_reconcile`), `mp_lab_npt` und die Felder `act`/`spouse`/`roommate`/`nsched`/`ah`/`fsched`/`fstat` in `mp_lab_npcs`. `MpManager.gml` `mp_read_state`: Fassung von 4.7 (R12 `CLOCK.jump` und Uhr nie rückwärts). `MpBoot.gml`: Zeitmessung `f_npc` und Raumwechsel-Schleife des Labors beide. `MpLab.gml`: Laborhelfer beider Seiten (keine Namensgleichheit). `TESTS.md`, `MODLOG.md`: beide Seiten. `MpDay.gml`, `MpTitle.gml`, `MpHooks.gml` ohne Konflikt (Zweig-Fixes waren schon unter anderem Hash drin; Haken `calculate_map_path` unverändert).
- `feat/npcsync2-toggle` (1e1911d): Schalter „Sync villagers“ im Co-op-Menü, nur der Host schaltet, die Joinerin folgt seinem `nsy` (ausgegraut). Konflikt `MpManager.gml` Signatur (4.7 `_bob` plus Schalter).
- Danach: Bewohner-Sync standardmäßig an (Schlüssel `npc_sync3` fehlt = an, nur ein gespeichertes `false` schaltet ab; Selbstabschaltung nach `MP_NPC_FAIL_MAX` bleibt). Der Host schickt Zeilen und Proben nur an eine Joinerin mit derselben Mod-Version (`mver`, `mp_npc_partner_ok`): eine 4.7-Joinerin bekäme sonst mit von Hand gesetztem `npc_sync2: true` den alten Sync auf neue Zeilen. `mp_roommate_reconcile` vergisst das Folgen des Bewohners, den es neu setzt (wie `mp_npc_do_place`).
- Schlüssel: Die Lader von 4.5 bis 4.7 schrieben `npc_sync` (true) und `npc_sync2` (false) bei jedem Start in die Konfig, ohne dass jemand gewählt hatte. Darum liest 4.8 beide nicht mehr, sondern `npc_sync3` (fehlt oder kein Bool = an); beide alten Schlüssel fallen beim nächsten Schreiben weg. `MT_CONFIG_VERSION` bleibt (eine höhere Fassung würde IP, Port und Code verwerfen).
- Prüfstand: `tools/gmlcheck.sh` grün (25 Dateien, Aufrufe OK); Relay Release-Build 0 Warnungen, 0 Fehler; Tests 583 + 17 grün (ohne Wiederholung). Nicht im Labor gelaufen (Spuren b48-stress, b48-smoke).
- Rauchtest Spur b48-smoke (Labor 1, Stand 23aeed1): K1/K2/K3/K5, CK1/CK2, SD1, BB1, L6a, F3, F4, P8, Schalter und gemischte Versionen bestanden, kein Quelltext geändert; Bericht `tests/lab/runs/2026-12-07-b48-smoke.md`. Hinweis: Versionsstring noch 4.7, vor dem Ausliefern erhöhen, sonst gilt `mp_npc_partner_ok` für einen echten 4.7-Mitspieler als gleiche Version (harmlos, er schickt kein `nk`).
- Stresstest Spur b48-stress (Labor 5, Stand 23aeed1, zwei echte Spiele): S1-S11, W2, W4, A7 mit REPS 3, S8 20 Wiederholungen (etwa 12 min) und 15 min freies Spiel (neuer Lauf FREE in `npc-stress.sh`) bestanden, `fails` 0, Prüfer beim Host 0; Z1 (`npc set_spouse` samt Neustart der Joinerin und 6:10), Z2 (Haus nach Stadt ohne Kartenweg), Z3 (Hostsprung über 2 h), Z4 (Weltkopie beim Folgen), Z5 (Schalter aus und zur Laufzeit wieder an) bestanden. Tick der Joinerin im Mittel 0,37 ms an gegen 0,34 ms aus (Bildzeit 16,7 ms gleich); Tageswechsel der Joinerin 1,1 s mit und ohne Sync. Kein Quelltext des Mods geändert, zwei Testskript-Commits (7daf2d0, f5a6d30); Bericht `tests/lab/runs/2026-12-07-b48-stress.md`. Regel: `npc-stress.sh` nie bearbeiten, solange ein Lauf läuft.
- Spur b48-merge (08.12.2026, Labor 1, Stand 5f69914): Review-Befunde (mittel und höher) gegen Code und Spiel geprüft, drei bestätigt, einer zurückgenommen, einer dem Hauptlauf überlassen.
  - Befund Schlüssel (hoch, doppelt als `npc_sync_set`): bestätigt, behoben mit 206a422. Die Lader 4.5 bis 4.7 schreiben `npc_sync2: false` in jede Konfig; 4.8 liest nur noch `npc_sync3` (fehlt oder kein Bool = an, nur ein gespeichertes `false` schaltet ab). Labor: Kaltstart mit alter Konfig (`npc_sync2: false`) schrieb `npc_sync3: true`, Sync lief auf beiden Seiten; mit gespeichertem `npc_sync3: false` bleibt der Host aus, die Joinerin folgt (`enabled` false auf beiden), die Datei behält `false`.
  - Befund `nsy` unehrlich nach Selbstabschaltung: bestätigt, behoben mit 0dde7e2 (`mp_npc_host_sends()`). Labor mit dem neuen Helfer `mp_lab_npc_off` (9c46c0e): Rückgabe `false`, die Joinerin `enabled` false binnen 6 s, `following` 0, `adoptions` bleibt bei 28 (keine weitere Übernahme).
  - Befund Neu-Setzen je Gnadenfrist: Änderung 1fc0feb (einmal je Zeile) im Labor widerlegt und mit 5f69914 zurückgenommen. S3 (hemlock, REPS 3) scheiterte mit ihr 3 von 3 Mal (NS1: die Bewohnerin der Joinerin blieb im Gasthaus, beim Host stand sie angekommen in der Stadt), ohne sie 0 von 2 (Gegenprobe mit dem Zweig minus einer Zeile, danach auf dem Endstand S1 und S3 bestanden). Das wiederholte Setzen ist es, das die Joinerin angleicht; in b48-stress (S1-S11, 15 min Freispiel, `fails` 0) war es unschädlich. Bleibt in REFINE LATER: das Wiederholen sieht beim Host-Bewohner im Zwischenzustand (angekommen, Ort = Stadt, Zeitplanpunkt im Gasthaus) wie ein Respawn-Kreislauf aus, ein Schaden wurde nicht gemessen.
  - Befund Versionsstring: bewusst nicht angefasst, der Hauptlauf erhöht ihn mit dem Stapel-Fix aus `hotfix/b47-dup`. Solange er auf 4.7 steht, hält die `mver`-Sperre eine echte 4.7-Joinerin nicht ab (harmlos, sie schickt kein `nk`).
  - Prüfstand: `tools/gmlcheck.sh` grün (25 Dateien), Relay Release-Build 0 Warnungen, 0 Fehler, Tests grün.
  - Rauchtest Labor 1 (zwei echte Spiele, Sync an): K1 beide Spiele laufen, Sync live; K2 Joinerin über 40 s `t_tick` Mittel 360 µs, Höchstwert 926 µs (804 Takte), Bildzeit Mittel 16,7 ms, Höchstwert 42,6 ms; K5 keine neuen ERROR-Zeilen in beiden Spielprotokollen, Relay-Protokolle ohne Fehler (nur `steam.rs:46`, bekannt). Stresstest `npc-stress.sh` auf dem Endstand: S1 und S3 mit REPS 3 bestanden (`fails` 0, Prüfer beim Host 0, Fallen-Teleports 0); 10 min Freispiel (20 Schritte, Raumwechsel beider Seiten, Gespräche, Geschenke, ein Tageswechsel) bestanden, `bad` 0.
  - Regel: Nie `t2 schedule` mit einem unbekannten Zeitplannamen aufrufen (Rust-Panik `no entry found for key`, t2.rs:382, beendet das Spiel des Hosts; für hemlock heißt es `s/spring_saturday` und `summer_wednesday`) und nie in einer laufenden Szene (nach dem ersten `goto town` läuft `adeline_quest_board`). Kein Mod-Fehler: der erste S1-Lauf stürzte daran ab. Ein Lauf des Skripts beginnt auch nicht in der Szene: zuerst zu Ende klicken, dann starten.
  - Stand danach: Labor 1 gestoppt, Port 7778 frei, Saves, `mod_data`, `momi_mp` und `settings.json` beider Spiele aus `backup-b48-merge` zurückgespielt und verglichen (gleich). Nicht geprüft: echter Kaltstart auf dem Haupt-PC, Windows, Gamepad, zweiter PC.

## 07.12.2026 – Szenen nur gemeinsam, Quests gemeinsam (Spur b48s-design, Zweig feat/b48-scenes, für 4.8)

Entscheidung vom 07.12.2026: keine Zwischensequenz für nur einen Spieler, Quests werden gemeinsam erledigt. Plan `docs/PLAN-SCENES-TOGETHER.md`, Fälle ST1 bis ST12 und QS1 bis QS8 in `tests/lab/TESTS.md`. Gebaut, `tools/gmlcheck.sh` grün, **nicht im Labor gelaufen**.
- Gate (`MpIntro.gml` `mp_scene_gate`): in der Sitzung nur noch „go“, „wait“, „seen“ oder Ausnahme. Der Rückfall „ohne Verbindung allein“ (G3, Q4) ist weg; der Toast heißt dann `scene_waiting_off`.
- Drei Formen zu warten: Auslöser neu setzen (wie bisher), Quest-Bereich halten (jetzt eine Liste `global.mp_qhold_box.hs`, mehrere zugleich), sonst „fällig“ (`global.mp_due_box`, Beidatei-Feld `due` = `[{sc, loc, q}]`, `mp_scene_due_tick` vor der Rollenprüfung in `MpBoot.gml`). Fällig sind Starts, die das Spiel nicht wiederholt: Gespräch (`T2r.gml:1074`), Siegel, Statue und über den neuen Haken auf `MIST.run_scene` die Szenen in `MP_DIRECT_SCENES` (Schlüsseltür, Drachenschmiede, Ranken, zwei Geheimnisse).
- Neu im Gate: wiederholbare Auslöser (Festmorgen; „gespielt“ heißt dort `scenes_played_today`, `mp_scene_played`), Quest-Bereiche mit handgesetztem Auslöser, `dragon_tablet_pt_4`. Ausnahmen in `MP_LOCAL_SCENES`, `MP_SOLO_SCENES`, `MP_OWN_SCENES`, dazu Träume, Fest-Ergebnisse, Mine.
- Fallen: (1) Das Spiel nennt die Quest auch bei abgewiesener Szene (`obj_ari.gml:1273`) und zahlt sie mit dem nächsten Szenenende aus (`Mist.gml:518-523`): `mp_qhold_vetoes` im `progress()`-Haken (`MpHooks.gml`), nie für Fest-Quests (`Festivals.gml:309` ruft `progress()` in einer Schleife) und nie für eine Halte „schon gespielt“. (2) Nach einem abgewiesenen Gespräch friert das Spiel die Person ein (`T2r.gml:1077`): im nächsten Bild wieder frei, nur wenn beim Abweisen ein Textfenster offen war. (3) Der Haken auf `run_scene` muss den eigenen Aufruf aus `request_scene` durchlassen (`in_req`).
- Quests (`MpProgress.gml`): Hinweise `quest_partner_start/step/done` nur aus Live-Ereignissen; Zähler als eine Zahl beim Host (`p_qc` mit `d` von der Joinerin und `left` vom Host, `qleft` in der Weltkopie, Basis `_st.qc`); doppelte Abgabe: die des Hosts zählt, die Joinerin nimmt ihre zurück (`_st.qown`, 60 s, `mp_prog_qown_settle`, Toast `quest_both`).
- Neue Laborhelfer: `mp_lab_gate`, `mp_lab_due`, `mp_lab_due_clear`, `mp_lab_qc`, `mp_lab_qturnin`; `mp_lab_intro` zeigt `qn`, `due`, `sw`.
- Protokoll: neue Ereignisart `p_qc` und Snapshot-Feld `qleft`; eine 4.7-Gegenseite übergeht beides. Kein Relay-Update nötig.
- Nicht gebaut: Kronen-Wartezeit für beide, Fest-Quests (bleiben je Maschine), Nachholen von Szenen aus der Zeit vor 4.8.

## 07.12.2026 – Play over Steam als Standard (Spur b48-steam, feat/b48-steam auf 928f724, Labor 8)

- Neuer Konfigschluessel `steam2`, Standard an; der alte `steam` wird beim naechsten Schreiben verworfen, bestehende Konfigs springen so einmal auf an, danach zaehlt die Wahl (wie `npc_sync2`). Mod-Configs-Name `steam2` = "Play over Steam".
- Rolle join und Steam an: Zeilen Adresse und Port gesperrt (`mt_locked_row`: `set_soft_locked()`, Wert "via Steam"), ein Hinweissatz; Einladungscode bleibt. Host: Port bleibt frei. Steam aus: alles wie bisher. Meldung ohne Steam nennt jetzt den Ausweg (Kaestchen loesen).
- Lab: SD-ST1 bis SD-ST7 in TESTS.md, alle OK ohne echtes Steam (Labor-Relay liest das Kaestchen nicht, S3 per Hand geschriebener Status). Rest offen: echter Auto-Relay mit Steam, S4.
- Regel: mit Steam an nie einen Auto-Relay im Labor starten, solange auf dem PC echtes Steam laeuft.
- Risiko: Standard an laesst den Relay bei Solo-Spielern auf Einladungen warten (`mp_alive`), ohne Relay steht in der Statuszeile "helper isn't running".

## 07.12.2026 – 5.2.0-beta4.7 (Spur b45-merge)

Version 4.7, nicht 4.5: 4.5 (c20f085) und 4.6 (28084c3) sind laut Lagetafel schon live; `hotfix/b46` ist zuerst gemergt (die Labor-Cherry-Picks bb5c245/def8508 sind gleichen Inhalts wie 12b1be1/dd5d9ee, Git erkennt sie). Danach `lab/b45-offen`, `lab/b45-test1`, `lab/b45-test2` (`--no-ff`, Konflikte nur MODLOG/TESTS/MpLab: beide Seiten behalten).
- Aus den Labor-Zweigen neu gegenüber 4.6: 3fcf53c (Host quittiert nach dem Bau einer Weltkopie die Ereignisse der Joinerin nur bis zur Kopiemarke), cd22f43 (Herzpunkte beider Spielerinnen innerhalb der Sync-Zeit addieren sich), 6824f96 (zwei Käufe gegen einen Geldbeutel: Schuld beim Host), 44de502 (Joinerin stellt Ehepartner/Mitbewohner auf den Mitbewohner-Plan), 1f31fd3 (Keep playing alone bei noch „verbundenem“ Host), dazu Laborhilfen und Laborberichte.
- Review-Befunde: (1) `mp_hook_map_path` liefert bei verschiedenen Orten `ItineraryItem(_to, _to, 0)`: der Zweig „jumping/trapped and will teleport“ (PathfindingSubTree.gml:35-58) verschiebt die Figur, statt dem lokalen Weg des geladenen Raums Zielkoordinaten eines anderen Ortes zu geben (PathfindingUtils.gml:35-43); gleicher Ort bleibt `(_from, _to)`. Aus dem Code, im Labor nicht reproduziert. (2) 3fcf53c und def8508 stehen jetzt gemeinsam im Zweig (`mp_ev_trim` kehrt bei `mp_world_apply_pending()` zurück, auch bei aufgeschobener Weltkopie im Dungeon): kein weiterer Code. (3) Laborbericht sceneoverlap nennt keinen lokalen Scratchpad-Pfad mehr. (4) def8508 steht über `hotfix/b46` im Zweig: erledigt. (5) `mp_roommate_reconcile` läuft nur noch, wenn ein `*_status`-Fakt ankam oder eine Weltkopie angewendet wurde (`global.mp_roommate_due`), nicht alle 20 Takte; `is_roommate()` macht je Bewohner bis zu drei native Lesungen (Npc.gml:633-637), die Messung fehlt weiterhin, der Aufruf ist aber aus dem heißen Pfad.
- Abgelehnt: nichts; Befund 2 und 4 brauchten nur die Zusammenführung.
- Schlusstest Labor 1 (Port 7778, 07.12.2026, 4.7): Co-op über den Titel (Joinerin startet selbst, Welt einmal), Laufen/Menü 30 s/eine Szene (Tick im Mittel 0,70 ms, Uhr ohne Rücksprung), keine neuen ERROR-Zeilen (nur steam.rs:46 und Fehlaufrufe der eigenen Prüfhelfer). Kernfälle: F1 (`mp_lab_mappath`: Ersatzstück beginnt am Ziel, Strecke 0), Mitbewohner-Wechsel nach `npc set_spouse` binnen 10 s, F2 (Wurf des Hosts erscheint nach Neuabgleich bei b, nichts doppelt, 43/43), F3 (Relay-Sperre, +20 und +30 Herzpunkte, danach 50 auf beiden), F4 (zwei Käufe à 800 bei 1000 Gold in der Sperre, beide Gold 0, beide Tiere auf beiden), „Keep playing alone“ (Rolle off, b spielt weiter). Nicht ausgelöst: der Wiedereinspielzweig „replayed … own events“ (F2) und die Mitbewohner-Hotpath-Kosten (nicht gemessen).
- Beobachtungen ohne Änderung: bei `lab-up` wendet b die Welt zweimal an (der Schritt „sleep“ löst einen Neuabgleich aus); ein offener Dialog („I overslept…“) hält Weltkopien auf b an, bis er weggeklickt ist; im Labor-Raum wuchs die Zahl der Holzstapel um 6 je Neuabgleich, bis die Nacht darüber ging (danach stabil 43/43), Ursache nicht untersucht (MpItems/MpMutations unverändert gegenüber 4.6). Neuer Laborhelfer `mp_lab_mappath`.
- Offen/nicht geändert: ältere Planungsdokumente und Hilfsskripte enthalten Heimpfade der Referenz (docs/PLAN-*.md, tools/gmlcalls.py), nicht Teil der Befunde.

## 07.12.2026 – 5.2.0-beta4.6

Zwei Labor-Fixes auf 5.2.0-beta4.5 (c20f085), je `cherry-pick -x`, sofort live:
- def8508 (Spur b45-test1, B3): Die Joinerin kürzt ihre Ereignisliste nicht, solange eine Weltkopie aussteht; ihre eigenen Handlungen nach dem Bau der Kopie werden auf die Kopie nachgespielt (vorher gingen z. B. fallen gelassene Gegenstände verloren). MpMutations.gml `mp_ev_trim`.
- bb5c245 (Spur b45-offen, F1): Ein Bewohner ohne Kartenweg (Ehepartner im Haus, Zeitplan in der Stadt; der Karten-Graph hat keine Verbindung von player_home/Hof in die Stadt) kommt sofort an, statt die Joinerin bei jedem Neuladen um 6:10 abstürzen zu lassen (Pathfinding.gml:112). Haken auf `PATHFINDING.calculate_map_path` in MpHooks.gml, nur mit Rolle; baut dieselbe Antwort wie das Spiel bei leeren Wegen (Pathfinding.gml:140).

## 07.12.2026 – Labor Beta 4.5, Spur b45-hotfix

Stand c20f085, Labor 1 (Port 7778), zwei echte Spiele. Alle Fälle der fünf Hotfix-Zweige (CK1, CK2, R12, SD1, BB1 bis BB4, L6a), Schalter `npc_sync`/`npc_sync2`, Rauchtest K1 bis K5 und Regression Tagesende, Museum T1/T2, Siegel T3 bestanden, keine Korrektur nötig. Lag der Joinerin: `t_tick` 0,9 ms in Ruhe, Menü und Szene, 3,10 ms im Mittel bei Dauer-Werkzeugnutzung (Ziel 3 ms knapp verfehlt, Zweig maß 3,93 ms). Nicht prüfbar im Labor: Windows-Joinerin, Steam-Einladung. Bericht: `tests/lab/runs/2026-12-07-b45-hotfix.md`.

## 07.12.2026 – Labor Beta 4.5, Spur b45-test1 (Zweig lab/b45-test1)

Lauf: H2, H3, H4, B3, B5, B6, B8, B18, B23, CA2 bis CA22 (Auswahl), SD1 bis SD8 (Auswahl); Ergebnisse je Test in `tests/lab/TESTS.md`, Lauf in `tests/lab/runs/2026-12-07-b45-test1.md`.
- B3 Fehler, behoben (def8508): `mp_ev_trim` (MpMutations.gml) kürzte bei der Joinerin eigene Ereignisse, während die Weltkopie wartete; jetzt Rückkehr bei `mp_world_apply_pending()`. Live (c20f085) hat die Kürzung ohne Sperre: für 4.6 übernehmen.
- Regel: nie `farm_introduction` per `mp_lab_trigger` auslösen (Vanilla-Assert Std.gml:403 „we could not pathfind because: 1“, Absturz zweimal, im Haus und auf der Farm).
- Regel: Feste Relays (`host`/`join` mit `--code`) löschen `mp_status.json` beim Beenden und melden `port_busy` nicht; für B23 den AutoRelay mit `--port`, `--dir`, `--code` nutzen.
- Neue Laborhilfen: `mp_lab_where` (+`dyn`), `mp_lab_ctrl`, `mp_lab_save_here`.
- Offen: SD4 Szenenteil, CA22 viele Truhen, Beta-3-Vergleich in SD1/SD7 (Labor geteiltes Mod-Verzeichnis), B6 Relay-Neustart und Steam-Haken.

## 07.12.2026 – 5.2.0-beta4.5

Zusammengeführt (je `git merge --no-ff`, Basis b33fd43 = 5.2.0-beta4.4):
- `hotfix/scene-lag`: Nachbesserung Lag der Joinerin (heißer Scan ohne Signaturen ist kein Vollscan, Truhen/Pflanzen heiß nur alle 9 Bilder). Laborhilfe `mp_lab_fill` des Zweigs heißt hier `mp_lab_fill_farm`, weil `mp_lab_fill <item>` (quest-loot) den Namen schon trägt.
- `hotfix/clock-rewind`: Uhr der Joinerin geht nie rückwärts, sie wartet per Zeitstopp (CK1, CK2; Laborhilfe `mp_lab_clk`).
- `hotfix/scene-double`: eine hier schon gespielte Szene startet für die Joinerin nie ein zweites Mal (Gate „seen“ in MpIntro.gml, SD1).
- `hotfix/berry-double`: Beerenbusch-Ernte kommt bei der Gegenseite an, ein Busch wird nur einmal geerntet (BB1 bis BB4; `mp_lab_bush`, `mp_lab_goto`).
- `hotfix/scene-partner-overlap`: Partnerfigur steht in gemeinsamen Szenen auf freiem Platz (L6a; `mp_lab_unsee`).

Aus `feat/npcsync2` (nur Fixes am Live-Code, Bewohner-Sync selbst bleibt draußen), je `cherry-pick -x`:
- `5eb8c1c` (R12): springt die Uhr des Hosts am selben Tag mehr als 30 Spielminuten vor ihre, springt ihre Uhr mit `CLOCK.jump` (`npcs_time_jump`) statt `CLOCK.time =` (Absturz „Location database mismatch“ nach „clock jump“ des Hosts). Mit `clock-rewind` vereint: nie rückwärts, große Sprünge über `CLOCK.jump`, kleine Schritte direkt (MpManager.gml `mp_read_state`). Nur der Teil am Mod-Code, Plan-Doku bleibt im Zweig.
- `513111e`: Schalter des Bewohner-Syncs unter Konfig-Schlüssel `npc_sync2` (alte Installationen, die `npc_sync: true` geschrieben haben, starten aus). Nur MpMenu.gml/MpNpc.gml-Kommentar, Tests und Doku des Zweigs bleiben draußen.
- Schon in 5.2-beta4 vorhanden (gleiche Änderung unter anderem Hash): `3c4424d` (= 40a1256, ein Tag je verpasstem Tag), `ec03e8a` (= 39536fa), `77283a6` (= 4dfa69f), `b3c314c` (= ff101ff, Sync standardmäßig aus).
- Bewohner-Sync (`npc_sync2`) ist in diesem Zweig standardmäßig aus (fehlt der Schlüssel, ist er aus).

Nicht in diesem Stand (gehen nach v6): feat/scene-wait-teleport, feat/crash-save, feat/diag-reports, feat/coop-continue-picker, feat/scene-indicator, feat/linux-autoupdate, feat/partner-save-backup, feat/npcsync2(-toggle).

## 07.12.2026 – Partnerfigur in gemeinsamen Szenen auf freiem Platz (hotfix/scene-partner-overlap, Basis b33fd43)

- Fehler: In gemeinsamen Zwischensequenzen stand die Partnerfigur fest 16 px neben der eigenen (`obj_ari.x + mp_pair`) und steckte
  dort in Dorfbewohnern oder Wänden (Meldung: "zweiter Spieler glitcht in andere Figur").
- Fix (`mod/gml/MpCollide.gml` `mp_pair_offset`, aufgerufen aus `obj_mp_ghost.gml`; `MpIntro.gml` unberührt): Reihenfolge rechts, links, hinter
  (oben), vor (unten) im Abstand 16 px, dann dasselbe mit 32 px. Frei = kein `par_NPC`/`obj_cameo`/`par_animal` im Kasten 14 x 8 px um die Füße
  und kein Sperrknoten (`GRID.node_collideable`, wie `mp_safe_room_position_near`). Die Wahl bleibt für die Szene stehen; neu gewählt wird
  nur, wenn sich die eigene Figur bewegt hat (oder alle 15 Bilder) und der alte Platz belegt ist. Ist nichts frei, gilt der alte feste Platz.
  Kosten: höchstens 8 Kastenprüfungen über die NPC-Liste je Neuwahl, nur beim Szenenstart, bei Bewegung und alle 15 Bilder.
- Labor 2 (Port 7779), zwei echte Spiele, Belege in `tests/lab/runs/2026-12-07-sceneoverlap.md`: repair_the_inn_pt_2 (Stadtplatz und Gasthaus innen),
  adeline_quest_board, repair_the_bridge_pt_1, jos_cooking_class, stinky_stamina_potion; `hit` nie wahr, Platz wechselt beim Gehen.
- Regel: nie `goto` (Ortswechsel per Konsole) während eine Szene läuft: Absturz `propery access on object without an instance`
  (`Mist/Std.gml:440`, Szenenskript läuft im neuen Raum weiter). Fehler im Testablauf, nicht im Mod. Bericht im Laufdokument.
- Neue Laborhilfe `mp_lab_unsee <szene>` (Szene aus dem Verlauf nehmen, damit sie noch einmal läuft); `mp_lab_ghost` meldet jetzt
  `off`, `hit`, `solid`, `def_blocked`.
- REFINE LATER: der senkrechte Platz (0, +-16) steht optisch halb vor der eigenen Figur (Sprite höher als 16 px); größerer senkrechter
  Abstand wäre schöner, ist aber nur die letzte Wahl.

## 07.12.2026 – Continue im Co-op-Ablauf wählt unter den Co-op-host-Ständen (feat/coop-continue-picker, Basis b33fd43)
- Wunsch: „coop continue soll auch gamesaves gepickt werden können, aber nur mit coop tag“. Continue des Hosts nach „Your partner joined.“: ein Co-op-host-Stand lädt direkt, mehrere zeigen die Ladeliste des Spiels nur mit diesen Ständen, keiner: kein Continue. New Game und Load Game (alle Stände) unverändert, Titel außerhalb des Ablaufs und Joinerin unverändert.
- Umsetzung (f46a429, `MpSaves.gml`, `MpTitle.gml`): Die Liste `Setup.load_menu_data` wird beim Öffnen der Liste durch eine gefilterte Kopie ersetzt (`mt_saves_filter_on`) und beim Zurück, Abbruch und bei jeder neuen Auswahl wiederhergestellt (`mt_saves_filter_off`, wirft Einträge gelöschter Dateien raus). Keine eigene Oberfläche, keine neuen Texte. Marke je Stand aus der MMAPI-Datei (`mt_save_tag`).
- Labor 1 (Port 7778): CC1 bis CC5 OK, Belege in TESTS.md (Abschnitt CC).
- Abweichung: Hat der Host keinen Co-op-host-Stand, aber genau einen anderen Stand, bleibt „Load Game“ sichtbar (sonst käme er nie zu seinem Solo-Stand). Offen: Controller, Joinerin eigens.

## 07.12.2026 – 5.2.0-beta4.4

- Lag der Joinerin in Menüs und Zwischensequenzen behoben (Rasterscan lief bei Pause heiß).
- Titel-Co-op: nur der Host wählt Weiter/Neu/Laden, die Joinerin startet von selbst; Co-op-Spielstände markiert; Farmname vom Host.
- Questbelohnungen (Gegenstände) für beide, Überlauf landet privat vor den Füßen.
- Relay: Update-Download ohne 20-s-Stocken, Fenster-Relay baut Updates ein, Hinweisfenster nach vorn.

## 06.12.2026 – Spielstand-Marken und Farmname des Hosts (feat/title-hostdecides)

- Neu `MpSaves.gml`: Load Game zeigt „Co-op host“ / „Co-op guest“ / „Backup“ hinter dem Namen (MMAPI-Datei je Farm, Regel `mt_save_adopted` aus MpMenu geteilt), Cursor des Hosts im Co-op-Ablauf auf seiner neuesten Co-op-Zeile, Farmname-Feld der Joinerin gesperrt. `MpWorld.gml`: `farm_name` im Header, geprueft uebernommen (`mp_world_farm_name`). `MpTitle.gml`: Joinerin startet mit ihrem neuesten Co-op-guest-Stand, sonst New Game. Texte `save_tag_*` in eng.toml. Labor SG1-SG8, TC9f/g offen.

## 06.12.2026 – Titel-Co-op: Host entscheidet (feat/title-hostdecides)

- MpTitle.gml: Joinerin bekommt keine Auswahl mehr, wartet auf die Weltkopie des Hosts (`mp_apply_world`, Nachfrage alle 27 s per `mp_resync`, nie waehrend eine Anfrage im Host-Relay wartet) und startet dann selbst (Continue, sonst New Game). Neuer Text `title_wait_start`. Kein Relay-Wechsel. Labor TC9a-f offen.
## 06.12.2026 – feat/quest-loot: Questbelohnung für beide

- Ereignis `p_ql` `{key, from, its:[{it: LiveItem.serialize(), n}]}`, Schlüssel `Quest:Stufe|d:Tag`. Sender: `mp_hook_quest_progress` (liest vor dem Original `tasks[stage].reward_list`; NextStage sendet sofort, Complete hält zurück) und `mp_hook_quest_output` (Wrapper um `ActiveQuest.handle_progress_output`; liest bei Complete `quest.reward_list`, Tiers über `last_tier`, ein Ereignis). Die Belohnung selbst vergibt weiter das Spiel (Popup), der Mod liest nur mit.
- Empfang `mp_prog_on_quest_loot` (MpProgress.gml): Liste höchstens 24, Menge 1 bis 999, Item-Id bekannt (`UnknownItem` verworfen), Kosmetik nur wenn noch nicht vorhanden, je Eintrag try/catch, dann `ARI.give_item` (voller Beutel: Rest per `drop_item_stack` vor die Füße, wie beim Abgeber). `p_ql` steht in `mp_ev_person_once` (Weltkopie-Replay gibt nichts doppelt).
- Keine Mehrfachbelohnung: die p_qg/p_qd-Anwender der anderen vergeben nichts; der Schlüssel steht beim Abgeber und beim Empfänger in `global.mp_ql_seen`, gleichzeitige Abgabe beider gibt jedem genau einmal. Rest-Lücke: gibt B im Millisekundenfenster nach Eintreffen von A's Ereignis, aber vor p_qg ab, bekommt B doppelt.
- Je Belohnungsart: Gegenstände, Rezept-/Bauplanrollen, Tiers, Tier-/Spielerkosmetik an beide; Gold einmal (gemeinsamer Beutel, p_nd); Ansehen einmal (p_nb); Folgequest einmal (p_qs); LookupKey (Festival-Tierpreise) bleibt beim Abgeber; Festival-Quests ausgenommen (jede Seite schließt sie am Tagesende selbst ab); Quests, die ohne `handle_progress_output` enden (Ansehen-Quests, Siegeltafel), senden nichts.
- Trennung nach der Abgabe: das Ereignis bleibt in der Warteschlange und kommt bei Rückkehr in derselben Sitzung an; nach Neustart der anderen wird es übersprungen, dann entfällt es. Schläft die andere (kein Spieler im Raum), landet es in `lost_items` des Hauses, als privater Stapel (Markierung am Listenobjekt, die Weltkopie der Joinerin stellt solche Stapel wieder her). Alte Mod-Versionen ignorieren `p_ql` ohne Absturz und bekommen nichts.
- Labor-Helfer `mp_lab_qturn <quest>` (wie das NPC-Popup) und `mp_lab_fill <item>` (freie Plätze füllen). Fälle QL1-QL5 in tests/lab/TESTS.md, noch nicht gelaufen.

## 06.12.2026 – feat/scene-wait-teleport: Angebot „Go there“, solange die Partnerin an einer Szene wartet

- Neu `mod/gml/MpSceneTp.gml`; `out.json` bekommt `sw` (Szene, an der sie wartet, sonst "") und `swd` (dynamischer Innenraum); `sw` steht in der Signatur (sofort gesendet). Aufruf `mp_scene_tp_tick` in `mp_presence_poll`.
- Freie Mitspielerin (Idle-Test wie Heirat, nicht gesperrt, nicht schlafend, 5 s entprellt) bekommt das Zwei-Knopf-Fenster; „Go there“ prüft den Zustand der Partnerin neu, nimmt `goto_location_id(...).set_exact_position`, im Ankunfts-Rückruf freies Feld neben ihr (`mp_safe_room_position_near`), sonst der Spawn des Spiels. Ihr Warten endet über den vorhandenen Pfad (`mp_scene_partner_here`), kein neuer Ereignistyp. „Later“: Erinnerung nach 2 Minuten. Mine, dynamische Innenräume, Tiefwald ohne ThornyStairs: nur Hinweistext.
- Vertrauensgrenze: Ort muss in `LOCATIONS` stehen, Koordinaten Zahlen in 0..16384, Feld wird auf dem neuen Raster geprüft. Labor: TP1-TP5, noch nicht gelaufen.

## 06.12.2026 – feat/diag-reports: Debug-Berichte (Diag)

- Anlass: Mitspielerin hatte Lag, am Host blieben nur die Minuten-Zeilen „partner perf“ ohne Uhrzeit und ohne Aufschlüsselung. Jetzt Bericht mit Zeit, Zustand, Aufgaben-Zeiten und Log-Auszügen; Behebung bleibt von Hand.
- Mod (`MpDiag.gml`): kein neuer Prüfschritt je Bild; `mp_perf_due` ruft alle >= 500 ms `mp_diag_feed` mit den ohnehin gezogenen Zahlen, `mp_job_done` legt jede gemessene Aufgabe in `pf_x` (Ring von 12 Zügen, nur Aufgaben mit Max >= 300 µs). Arten: `frame` (5-s-Mittel > 22 ms und > 1,25 x eigener Üblichwert, mind. 8 Züge über >= 3,5 s), `hitch` (ein Bild > 250 ms), `tick` (Mittel > 5 ms oder ein Tick > 50 ms), `mod_error` (`mp_prog_err`). Ruhe: 60 s nach Rollenstart, 10 s nach Raumwechsel und beim Ladeblende; höchstens 1 je Art in 2 min. Datei `momi_mp/diag_out.json` (<= 32 KB), Mod-Logzeile `diag <art>: <kurz>`.
- Relay (`Diag/DiagReporter.cs`, `DiagReportStore.cs`): holt `diag_out.json` (je neue Schreibzeit einmal) und neue ERROR/WARN-Zeilen aus `log.txt` (`game_error`, `game_warn`; nur Zeilen `[<Tag> | …`, `[00]`-Startzeilen nur als Kontext, gleicher Text einmal), ergänzt Mod-Log (50 Zeilen), Spiel-Log (30), Zeit, Relay-Version, OS, Rolle, entfernt Home-Pfade, Benutzername, IPv4, Steam-IDs, IP und Code aus `mp_control.json`, kappt auf 64 KB (zuerst alte Mod-Log-Zeilen, dann Spiel-Log, dann halber pf-Ring), speichert `momi_mp/diag_reports/<JJJJMMTT-HHMMSS>-<host|joiner>-<art>.json` (je Rolle die neuesten 50). Relay: höchstens 1 je Art in 2 min, 10 je Stunde.
- Versand: nur die Joinerin, neue Paketart `DiagReport = 5` (rohes JSON <= 64 KB, höchstens 4 gehalten, 1 je 10 s, erst nach dem ersten Spielerzustand). Host: nur von gebundener Sitzung, 1 je 5 s je Sitzung und insgesamt, Datei als `joiner`, Relay-Log `[DIAG] partner report <art>: <kurz>`; eigene Berichte `[DIAG] own report …`, nie gesendet. Alter Host: unbekannte Art -> eine Zeile „Malformed … dropped“ je Bericht, Sitzung läuft weiter.
- Schalter: Config `diag_reports` (Standard an, keine Menüzeile); der Mod schreibt `diag` in `mp_control.json`, fehlt der Schlüssel, gilt „an“. Lesen: `tools/diag-summary.sh [-n N] [Ordner]`.
- Nicht gebaut: automatisches Beheben, Versand an andere Stellen als das Partner-Relay, Teil-Timer in `MpBoot`/`obj_mp_ghost` (kommen mit `hotfix/scene-lag` über `mp_job_done` von selbst in die Berichte). Schwellen sind erste Schätzungen.

## 06.12.2026 – 5.2.0-beta4.3.3

- Frisch gebaut (Build-Ordner geleert), sonst wie 4.3.2: zweiter Live-Test des automatischen Updates mit Popups und Desktop-Hinweisen bei der Mitspielerin.

## 06.12.2026 – 5.2.0-beta4.3.2

- Relay: Hallo mit Versionen beim Verbinden (im Relay-Log beider Seiten), Download-Fortschritt der Partnerin im Host-Log, Update auch ohne Weltkopie sobald angemeldet; Update-Tür mit dem gewählten Code (Schalterdatei update/allow_weak_door beim Host); der Host schickt seine eigenen Absturzberichte nicht mehr an die Partnerin.

## 06.12.2026 – feat/relay-hello: Hallo mit Versionen, Update-Fortschritt im Host-Log, Update auch ohne Spielstand

- Relay-Hallo (`mp_msg` `hello`: `mod` = `mver` aus out.json, `relay` = Version aus update/installed.json, `seq`, `os`, `role`), je Verbindung einmal mit dem ersten eigenen Zustand (Host: sobald der Zustand der Joinerin ankommt). Log je Seite: `[HOST] Partner: mod 5.2.0-beta4.3, relay seq 0, Linux, joiner`, bei anderer Mod-Version `MOD VERSIONS DIFFER …`, nach Wiederkehr mit neuem Stand `Partner now has seq 5 / version … (was seq 0 / …)`. Keine Spielernamen. Abwärtskompatibel ohne Aushandeln: alte Relays (beta4.x) werfen ein unbekanntes `mp_msg` wortlos weg (RelayMessageParser → null), Paket-Typ bleibt Json, also auch über Steam kein „Malformed“.
- Host-Log beim Ausliefern eines Bündels (`UpdateTransfer.ServeAsync`): `[UPDATE] partner has fetched 25|50|75|100 % of seq N (version)`, je Schwelle und Bündel einmal.
- Angebot und Download laufen, sobald die Gegenseite mit dem Code angemeldet ist (vorher erst nach dem ersten Spielerzustand; Host am Titel bot so nie an, live 18:41). Weltkopie hat weiter Vorrang (`_snapshotBusy`).
- Tests 573 + 17 grün. Loopback (eigene Ordner, Ports 17781–17783, weil 7781 von linupd belegt war): neu/neu Hallo in beiden Logs; neuer Host gegen altes Relay (r52b4) als Joinerin und alter Host gegen neue Joinerin bleiben verbunden, Zustände laufen beidseitig.

## 06.12.2026 – 5.2.0-beta4.3.1

- Nur Versionssprung, um das automatische Update auf ihrem PC im echten Betrieb zu prüfen (Mod und Relay inhaltlich wie 4.3).

## 06.12.2026 – 5.2.0-beta4.3

- Gemergt: fix/steam-release (Relay lässt Steam ~6 s nach dem Spielende los statt bis zu 90 s; behebt „Steam zeigt noch läuft“), feat/update-popups (Update-Popups im Spiel, Desktop-Hinweis auf Windows), feat/update-door (Updates ohne laufendes Spiel über eine reine Update-Tür, in der Windows-VM Ende zu Ende geprüft).

## 06.12.2026 – 5.2.0-beta4.2 (Hotfix Live-Absturz)

- Live-Absturz beim Host (17:37): Der Mod schrieb seine Sicherung beim Aktivieren der Rolle und den Autosave der Joinerin am aktuellen Ort; Continue betrat dann z. B. eastern_road, bevor CALENDAR existierte (obj_wishing_well.gml:65). Fix 4dfa69f: Mod-Spielstände nur noch mit Hausposition, vorhandene Stände außerhalb des Hauses starten im Haus. Im Labor 3 vorher/nachher nachgewiesen. Auch 5.2.0-beta3.x betroffen (kein Rückport, beide Spieler sind auf Beta 4).

## 06.12.2026 – hotfix/title-crash: Absturz beim Fortsetzen (obj_wishing_well.gml:65)

- Live beim Host: Titel, Co-op > Open my farm, Partnerin verbindet, Continue -> „Executing a swap to 'eastern_road'“ -> bad object `undefined` in obj_wishing_well.gml:65. Ursache: Die Mod-Sicherung (`mt_hard_save`, MpMenu.gml) und das Joiner-Autosave (`mp_joiner_autosave`, MpDay.gml) schrieben den Spielstand mit dem aktuellen Ort. Continue betritt den Raum des neuesten Stands, bevor `Game`/`CALENDAR` existieren (Setup.gml:349-366); außer im Haus liest dort ein Raumobjekt CALENDAR. Vanilla speichert nur im Haus.
- Fix: `mp_save_position` (MpDay.gml): im Haus der Platz, sonst `player_wake_position` (Bett). Am Titel prüft `mt_title_enter_game` (MpTitle.gml, umhüllt `enter_game` des Titelmenüs: Continue, Load Game, Autostart) den Stand; liegt er außerhalb des Hauses, startet er an `player_home_safe_position` (184, 244/308), Log „title: save starts at …, moved into the house“.
- Labor 3: vorher nachgestellt (Sicherung an der eastern_road, Absturz identisch), nachher Continue -> player_home, Spielstand geladen, Joinerin bekommt die Welt (26/26). Neue Sicherung an der eastern_road steht auf player_home (120,124). Auch 5.2.0-beta3.x schreibt so (seit der Basis 293aba0), dort ohne Titel-Co-op.
## 06.12.2026 – fix/steam-release: Steam lässt nach dem Spiel schneller los

- Steam zeigte das Spiel nach dem Beenden noch bis ~90 s als laufend (Relay hielt die Steam-API mit der App-ID des Spiels, bis die Dateien 30 s alt und dann 60 s Gnadenfrist um waren). Jetzt prüft `SteamRuntime` je Sekunde zusätzlich den Prozess `FieldsOfMistri*` (`SteamSetup.GameProcessRunning`, nur lesen): war er da und ist 5 s weg, lässt es Steam los (Rich Presence wird gelöscht) und startet Steam erst wieder, wenn ein Spielprozess läuft. Läuft der Prozess, oder wurde er nie gesehen, gilt die alte Regel (Dateien + 60 s). Gilt auch für das von Hand gestartete Relay, sobald es einen Spielprozess gesehen hat.
## 06.12.2026 – feat/update-popups: Update-Popups im Spiel, Hinweisfenster unter Windows

- Mod (`mp_update_tick`, MpPresence.gml): statt Toasts ein Spiel-Popup mit „OK“ (`misc_local/ok`), je (state, seq) einmal (`update_seen.json`), nur wenn `mp_presence_blocked()` nichts meldet (Menü, Szene, Bett, Fade, anderes Popup), sonst nächster Versuch nach 2 s. Schlüssel `update_{ready,busy,done,failed}_{title,body}` in eng.toml (die drei `toast_update*` sind weg). Neu: `installing` oder `installed` mit `game_started_during` und alter Version → „Update is being installed“ (gemerkt als `installing`).
- Relay (`UpdateNotice.cs`): unter Windows MessageBoxW auf eigenem Hintergrund-Thread (TOPMOST, SETFOREGROUND, Info), nie abgewartet, nicht ohne interaktive Sitzung (UserInteractive, Sitzung ≠ 0), nicht bei laufendem Spiel. „installing“ → Fenster „being installed“; Ende des Einbaus schließt es (EnumThreadWindows, Klasse #32770, WM_CLOSE); „failed“ → Fehlerfenster; „installed“ meldet das neu gestartete Relay (`--restarted`, liest mp_update.json), weil das alte endet. Angehängt über `UpdateStore.StatusWritten`.
- Tests: `UpdateNoticeTests` (Attrappe `FakeDesktop`), 551 + 17 grün; gmlcheck grün.
## 06.12.2026 – feat/update-door: Updates ohne laufendes Spiel

- Bei Rolle `off` (Titelbild, Spiel zu) öffnet das Relay eine Update-Tür (`Modes/UpdateDoor.cs`, PLAN-AUTOUPDATE.md Abschnitt 19): zuletzt Host lauscht mit dem letzten Code auf dem letzten Port, zuletzt Beitreter (direkte Verbindung) fragt alle 2 Minuten, bei Fehlern bis 32 Minuten Abstand. Nur Update-Pakete, keine Spielzustände, keine Weltkopie, `mp_status.json` bleibt `idle`.
- Letzte echte Sitzung in `update/last_session.json` (Modus 600 unter Linux, nie im Log).
- Eigene Anmeldekennung `momi-mp-upd/2`: Host im Spiel und Tür verwerfen die Anfrage der jeweils anderen Art wortlos.
- Linux-Dienst und Windows-Autostart unverändert.

## 06.12.2026 – 5.2.0-beta4.1 (Abend-Update, automatisch über das Relay)

- Gemergt nach dem frühen Abend-Build: lab/b4-robust, lab/b4-spiel-hof, lab/b4-spiel-mine (zwei Läufe, davon der erste lange Lauf des zusammengeführten Builds: 37 bestanden, 4 behoben, kein Absturz) und lab/b4-winvm (Befunde aus dem Windows-VM-Test W1–W5: ausgelassener Mod gilt nicht mehr als installiert, Setup stuft nach Auto-Update nicht zurück, Meldung bei fehlender VC++-Laufzeit, Warnung bei Smart App Control im Prüfmodus, Sicherung erst nach Tausch gelöscht).
- Erstes Update, das an die Mitspielerin automatisch über das Relay des Hosts geht (seq 2, signiert). Fallback: Setup.bat mit dem Paket aus Proton Drive.
- Dorfbewohner-Sync bleibt standardmäßig aus (Neubau auf feat/npcsync2).

## 06.12.2026 – lab/b4-winvm: Befunde aus dem Windows-VM-Test

Bericht des VM-Tests (Win11, Defender an, Smart App Control in Evaluierung): Setup, Update beta3.4 → beta4, Auto-Update seq 2.
- W1 (hoch): MOMI lässt einen Mod, der sich nicht übersetzen lässt, aus und schreibt trotzdem `compile gate: OK` und `0 mod(s) installed, 1 skipped`; Relay (`MomiLog.Check`), Setup (`Test-MomiLog`) und `tools/deploy.sh` (`momi_ok`, mit Selbstprüfung) werten jetzt nur noch mindestens einen eingebauten und keinen ausgelassenen Mod als Erfolg. Beim Auto-Update greift damit der normale Rückweg (alter Mod, MOMI für ihn), Setup sagt „MOMI hat den Mod ausgelassen …“.
- W2 (mittel): Setup.bat nach einem Auto-Update stufte still auf den Paketstand zurück. Ist die `seq` in `momi_mp\update\installed.json` höher als `update-seq.txt` des Pakets (und Mod und Relay sind da), bleiben Mod-Ordner, Relay und `installed.json`; Setup lässt nur MOMI laufen und sagt „Hier ist schon eine neuere Version vom automatischen Update …“.
- W3 (mittel): Endet MOMI mit `exit -1073741515` (0xC0000135, `VCRUNTIME140.dll` fehlt auf einem frischen Windows), sagen Setup und Relay jetzt „Spiel einmal über Steam starten und beenden, dann Setup.bat noch einmal“ statt nur „kein erfolgreicher Prüflauf“.
- W4 (niedrig): Intelligente App-Steuerung auf „Evaluierung“ (`VerifiedAndReputablePolicyState` = 2): Setup warnt gelb und läuft weiter (bei 1 bricht es wie bisher ab).
- W5 (niedrig): Das Auto-Update löschte ältere Sicherungen (`momi-mp-backup\Multiplayer.bak-*`, alte in `mods\`) schon vor dem Tausch des Mod-Ordners; schlug der Tausch fehl, war der Notanker weg. Jetzt erst nach gelungenem Tausch (vor MOMI); vorher nur eine gleichnamige Sicherung des laufenden Stands.

## 06.12.2026 – 5.2.0-beta4 (früher Abend-Build 06.12.2026)

Zweig `release/5.2-beta4`. Mit `--no-ff` gemergt, feste Stände der Laborspuren: lab/b4-windows 00faf42, lab/b4-tag 1a047e2, lab/b4-heirat 2d89247, lab/b4-robust 58aea7f, lab/b4-hof 6d6fde6, lab/b4-tiere 34fc95f, lab/b4-spiel-hof b9df33c, lab/b4-spiel-mine ff101ff.
- Konflikte: `MODLOG.md` (beide Seiten); `MpProgress.gml` (Anschlagbrett des Hosts dreimal unabhängig gebaut: ein `board`-Schlüssel mit `undefined`-Prüfung bleibt); `MpMenu.gml` (gleicher Code, Kommentar); `MpPresence.gml` („can't reach the farm“: 01610c1 schließt das Fenster bei der Rückkehr, offen oder noch ausstehend; aus 9b4f26c bleibt `mp_presence_alone`, das „Keep playing alone“ ignoriert, wenn der Partner schon zurück ist, für das Fenster „closed the farm“); `MpLab.gml` (Laborhelfer beider Seiten, `mp_lab_bag` war doppelt, die Fassung mit Platznummern bleibt); `MpItems.gml` (Doppel-Platzieren und Doppel-Ernte nebeneinander); `MpMutations.gml` (Gebäude des Hosts passt nicht: dieselbe Weltkopie-Anfrage zweimal gebaut, `mp_bspawn_missed` bleibt, es deckt besetzte Zelle und nicht übernommenes Gebäude ab); `MpNpc.gml` (`mp_npc_unfollow`: `mp_npc_drop` aus lab7 statt `instance_destroy`, `interrupt_npc` und der Tür-Zweig aus lab6 bleiben; keine neue Logik).
- Dorfbewohner-Sync standardmäßig aus (`npc_sync` fehlt = aus, `true` schaltet ihn ein): mit ihm stürzte das Spiel der Joinerin beim Raumwechsel in der Stadt ab; er wird neu gebaut und vorher unter Last geprüft. **L-N1** (Ursachenanalyse 06.12.2026): 311aff7 (lab6, Tür-Zweig in `mp_npc_unfollow` ruft `mp_npc_adopt(…, true, false)`) und 74ff5bb (lab8, `mp_npc_adopt` kehrt bei `_dloc && _w.ar == 0 && !_dsch` sofort zurück) heben sich gemeinsam auf, der lab6-Türabsturz ist mit eingeschaltetem Sync wieder möglich. Beide stehen textlich drin; nicht einschalten, bevor der Neubau das löst.
- Der Host kann den Einladungscode nicht mehr mit „-“ oder „none“ löschen (Review zu 3de49b0, eine Farm ohne Code öffnet nicht); Joiner dürfen weiter löschen.
- Version 5.2.0-beta4 in `manifest.json` und `MT_VERSION`.
- Update-Weg von 5.2.0-beta3.4 mit bestehendem Spielstand im Labor geprüft (`tests/lab/runs/2026-12-06-upgrade.md`), dabei Fixes 0e1b540 (erstes Beitreten nach dem Update behält die Sicherung der eigenen Farm) und 8cb438e (Farm ohne Code bekommt einen starken).
- Prüfstand: `tools/gmlcheck.sh` GML OK 24 Dateien, Aufruf-Prüfung OK; Relay Release-Build 0 Warnungen, 0 Fehler; Tests 539 Modul- und 17 Integrationstests grün.
- Offen: der zusammengeführte Stand ist als Ganzes nicht im Labor gelaufen (nur die einzelnen Spuren); gemischte Versionen, echter Steam-Weg, Windows (PowerShell nur statisch geprüft) und echtes Auto-Update nicht geprüft; Logzeile „we lost our path“ der Joinerin beim Raumwechsel aus der Stadt (kam vom Dorfbewohner-Sync); L-N1 und der Rest der Ursachenanalyse für den Neubau des Sync.

## 06.12.2026 – feat/npcsync2: Dorfbewohner-Sync neu gebaut (offline)

Zweig `feat/npcsync2` von `release/5.2-beta4`. Grundlage `docs/PLAN-NPCSYNC2-ROOTCAUSE.md` (Abschnitt 4 mit allen Änderungen aus 6,
Umsetzung in Abschnitt 7), Kurzfassung `docs/PLAN-NPCSYNC.md` Abschnitt 11.
- Vorab übernommen: Schalter `npc_sync` standardmäßig aus (Cherry-Pick des Labor-Commits ff101ff); im Labor per Konfig an.
- `MpNpc.gml`: Phasen je Bewohner (WEG, RAUS, REIN, RAUM, HALT, SPIEL), ein gesperrter Schreibweg `mp_npc_do`, Setzen wie der
  Zeitplantausch des Spiels mit Sprungprüfung, Host-Proben nur mit Daten im Raum und ohne Dummy, Proben mit Raum, Folgenende in einer
  Liste außerhalb des Sync-Zustands (auch nach dem Abschalten), Halte sofort lösen, Token je Host-Tag und Tagessperre bei der Joinerin.
  Die Laborflicken lab6/lab7/lab8 sind nicht übernommen, nur als Fälle gelesen.
- Stresstest: `mp_lab_npc_check` (Prüfer jedes Bild, Wächter-, Eingriffs- und Phasenzähler), `mp_lab_npc_hop` (Raumwechsel-Schleife,
  auch direkt hinter einem Bewohner), `tests/lab/npc-stress.sh` (Läufe NS16 bis NS30, PASS/FAIL je Lauf, Abbruch beim ersten Absturz).
  Skript nur gegen Attrappen von `lab.sh`/`mmapi.py` probiert (PASS-, FAIL- und Abbruchweg).
- Prüfpunkte vor allen übrigen Läufen (im Code `MP_NPC_ASSUME`): A1 Kartenweg ab Eingangsknoten, A2 `t2_schedule_reload`, A3
  Zeiteinheit der Zeitpläne, A4 Trellis-Suche nach Position.
- Prüfstand: `tools/gmlcheck.sh` grün (24 Dateien). **Im Spiel nicht gelaufen**, kein Labor, nichts gepusht, nicht zusammengeführt.

## 06.12.2026 – Labor Beta 4, Stufe Aufbau und Grundlauf

Labor a = Host, b = Joinerin, beide auf diesem Zweig; Relays ab der Mitte im Modus `auto` (Port 7778, HOME = Labor-Home, damit Steam nicht lädt). Ergebnisse je Test in `tests/lab/TESTS.md`, Checkliste in `docs/PLAN-BETA4-REVIEW.md` Abschnitt 4.
- Vorlauf (Commits 683ce0e bis 3780ede) im Labor bestätigt: Titel mit sieben Knöpfen, Esc in Titel- und Co-op-Textfeldern, leerer Code in der Spielstand-Datei (Continue behält den Code der Konfiguration), `steam_off` weg beim Abwählen, Kopie von vor der Host-Nacht übersprungen (Log „copy from day … skipped“), keine Interact-Glyphe auf dem Ladetext, Solo aus dem Reiter verabschiedet sich („… closed the farm.“), Kartenreiter-Tönung bei halber Deckkraft sichtbar.
- c5e5d92: fünf falsche Codes sperren den Absender 30 s, aber kein Log sagte es; jetzt eine Zeile je Sperre (`[NET] udp:… locked out for 30 s after 5 wrong join codes.`), nie der Code. Flut mit 15 Joinern: fünf Ablehnungen, eine Sperrzeile, dann Stille; der richtige Joiner kam nach 30 s.
- 3de49b0: das Host-Codefenster bot „type - to clear“ an, obwohl eine Farm ohne Code seit der Härtung nicht öffnet.
- 01610c1: kam der Host nach über einer Minute zurück, blieb „Can't reach …'s farm anymore.“ offen oder erschien noch, sobald ein Menü schloss; Esc darin heißt Back to title. Jetzt schließt die Rückkehr das Fenster und sagt „Back with …“. Laborfalle dazu: ein so stehengebliebenes Fenster hat b einmal per Esc zum Titel geschickt.
- 7ecdb97: nach einem frischen Spielstart stand im Titel noch `host`/`join` des letzten Laufs in `mp_control.json`; das Relay hostete bzw. war verbunden, die Titel-Seite der Joinerin sagte „Connected“, bevor der Host Open my farm gewählt hatte. Der Titel schreibt jetzt `off`.
- 18bcbcd: das E, das einen Knopf oder eine Co-op-Zeile antippt, landete im neuen Textfeld („e“ vor dem Einladungscode, „3e“ im Sync-Intervall); die Textfelder des Mods halten die ersten Bilder ihren Starttext. Gilt auch für 5.2.0-beta3.x (dort öffnen die Zeilen `text_input_popup` direkt).
- 934a375: nach `invite_expired` blieb die Einladungsnummer in der Steuerdatei, auch nach Steam-Kästchen aus oder „Join a farm“; beides verwirft sie jetzt.
- Laborfallen: in Einstellungen braucht es drei Esc bis zum Spiel (Kategorie → Tagebuch → zu); Mausrad über dem Spiel wechselt den Werkzeugplatz; `mp_lab_role off` mit verbundener Partnerin kehrt erst nach dem Abschied zurück (Ergebnis zeigt noch die alte Rolle); `lab.sh relay` startet feste Modi, die Rollenwechsel nicht folgen, für Rollen-, Code- und Steam-Tests das Relay mit `auto --port 7778` starten.
- Nicht im Labor: echter Steam-Weg (S1, S2, S4, Token-Beitritt, `unreachable_steam`), Gamepad (MM6), Bildrate mit/ohne HUD-Feld, Intro-Gleichschritt nach New Game, N3.

## 06.12.2026 – lab/b4-windows: Befunde der statischen Windows-Prüfung

- H1: Setup und Uninstall löschen alte, von Hand angelegte Autostart-Verknüpfungen auf `mt-relay*.exe` (nur die Verknüpfung).
- H2: Die Mod-Sicherung des Auto-Updates liegt in `<Spiel>\momi-mp-backup`, nicht mehr in `mods\`; Setup/Uninstall räumen alte `mods\Multiplayer.bak-*` vor MOMI weg.
- H3: Setup bricht bei eingeschalteter Intelligenter App-Steuerung (`VerifiedAndReputablePolicyState` = 1) mit Erklärung ab, nur lesend; Hinweis in LIES-MICH.
- M4: Fehlen „Guessed Location“ und „compile gate: OK“, melden Setup und Relay „MOMI findet das Spiel nicht“ (MOMI liest `libraryfolders.vdf` nicht).
- M5: Setup beendet das Relay vor dem Mod-Tausch und löscht Journal und `.old/.new/.bad`, damit kein Relay-Start Setup zurückrollt.
- M6: LIES-MICH, schneller Weg: Firewall-Abfrage für mt-relay zulassen, wenn sie selbst Host ist.
- M7: LIES-MICH-Abschnitt „Update von 5.2 beta 3.x“ mit Setup.bat; Versionsnummer nicht angehoben (offen, vor package.sh).
- L8–L11: Stop-OwnRelay wartet per `Wait-Process`; `libraryfolders.vdf`/`.acf` als UTF-8; Setup kopiert die Fenster-Exe nach `%LOCALAPPDATA%\MistriaMultiplayer`; Uninstall entfernt `momi_mp\update` und Exe-Reste.
- Prüfstand: Release-Build 0 Warnungen, Tests 539 + 17 Integration grün. PowerShell nur statisch geprüft (kein pwsh), unter Windows nicht gelaufen.

## 06.12.2026 – release/5.2-beta4: NPC-Sync zusammengeführt

`feat/npcsync` mit `--no-ff` nach `release/5.2-beta4`. Konflikte: `MpManager.gml` (Partner-Perf-Logzeile: beide Teile behalten; pf-Schlüssel `nf` war doppelt belegt, Fakten-Netz von perf2 behält `nf`, die Folgezeit des NPC-Sync heißt jetzt `nw`, auch in `MpNpc.gml` und im Lab-Stand), `MpMutations.gml` (Beta-4-Rumpf `mp_apply_one_event` mit `try` bleibt, das Ereignis `npt` hängt als eine Zeile darin), `MODLOG.md` und `tests/lab/TESTS.md` (beide Seiten behalten, Beta-4 oben). `MpBoot`, `MpMenu`, `MpLab` und `eng.toml` ließen sich selbst zusammenführen.
Prüfstand: `tools/gmlcheck.sh .` grün (24 Dateien), Relay Release-Build 0 Warnungen, Tests 537 + 17 Integration bestanden. **Im Spiel nicht gelaufen**, kein Labor, nichts gepusht.

## 06.12.2026 – release/5.2-beta4: Doku-Nachzug `nw`

M1, L1 und F1 (gleicher Befund): Lab-Schritte NS (`tests/lab/TESTS.md`, drei Stellen) und der npcsync-Eintrag hier nannten die Folgezeit noch `nf`; sie heißt `nw`, `nf` bleibt das Fakten-Netz. Nur Text, kein Code.

## 06.12.2026 – release/5.2-beta4: Review-Befunde zur Zusammenführung

- Einladung mit Token ohne gespeicherten Code: `RelayClient` bekommt `tokenKey` (der Token ist der Schlüssel), `NewInvitedClient` setzt es; die Statuszeile in `MpMenu.gml` meldet `code_needed` nicht, solange eine Einladung gewählt ist. Neuer Test `AnInvitedJoinerWithoutACodeStillTriesToConnect`.
- `Setup.ps1` setzt `installed.json` auf den Stand des Pakets (Seq 0 oder fehlende Datei: Datei löschen), weil es den Code des Pakets ohnehin ersetzt; vorher blieb eine höhere Zahl bei älterem Code stehen.
- `publish-update.sh` packt aus einer frischen Kopie von `mod/` (temporärer Ordner) statt aus `dist/Multiplayer`, damit gelöschte Mod-Dateien nicht im Bundle bleiben.
- Im Spiel und unter Windows nicht gelaufen (kein pwsh); `publish-update.sh` nicht ausgeführt (Schlüssel fehlt).

## 06.12.2026 – release/5.2-beta4: Härtung und Auto-Update zusammengeführt

Zwei Zweige mit --no-ff nach release/5.2-beta4: feat/sechard, dann feat/autoupdate (nach jedem Merge gmlcheck, Release-Build, Tests).
- Konflikte sechard: `IRelayPeer.cs` (`PeerEvents` trägt `Status` und `Guard`; Aufrufer mit Guard geben `null` für Status), `RelayHost.cs` (ein `HandshakeGuard` je Sitzung für beide Türen, `port_busy`-Rückgabe und Status-Detail der Steam-Tür bleiben; die Warnung „kein Code“ entfällt, weil der Host ohne Code gar nicht startet), `RelayClient.cs` (Fehler ohne festen Schlüssel = `unreachable`, dazu `Final` der Härtung), `SteamHostListener.cs` (Steam-Härtung über den Guard; ein falscher Einladungs-Token entwertet den Token und zählt nicht als Fehlversuch, sonst `guard.Failed`), `SteamClientTransport.cs` (Ersatzschlüssel der Einladung und `WrongCodeTally` zusammen), `HardeningTests.cs` (beide Testblöcke), `MpMenu.gml` (Statuszeile: `code_needed` nur mit Rolle host/join; Whitelist um `version_mismatch` ergänzt; Neuer-Code-Zeile, Code-Tipp, Steam-Kästchen auch im Solo, Einladungszeile), `eng.toml` (Schlüssel beider Seiten, `status_wrong_code` in der Fassung der Härtung), `relay/README.md`, `MODLOG.md`.
- Tests angepasst: `SteamTransportTests` (neues Argument), `SteamInviteTests` (Sperre nach fünf Fehlversuchen läuft jetzt gegen einen Guard mit Testuhr, sonst drosselt die Rate die Versuche vorher).
- Konflikte autoupdate: `RelayClient.cs` (Beta-4-Paketschleife mit `HandlePacket` behalten, `transfer` für `UpdateChunk` und `IUpdateControl` dort ergänzt), `Program.cs` (`update` an Host, beide Client-Wege und den Einladungs-Client), `docs/LIES-MICH-WINDOWS.txt`, `MODLOG.md` (beide Seiten).
- Tests angepasst: `UpdateOverUdpTests` (die Härtung startet ohne Einladungscode nicht, beide Seiten bekommen einen); vier Test-Warnungen des Update-Zweigs beseitigt (`await` statt `Wait`, ungenutztes Feld, `SetUnixFileMode` nur außerhalb Windows).
- Prüfstand: `tools/gmlcheck.sh` GML OK 23 Dateien, Aufruf-Prüfung OK; `dotnet build -c Release` 0 Warnungen; `dotnet test` nach sechard 353 Modul- und 17 Integrationstests, nach autoupdate 536 Modul- und 17 Integrationstests grün (Testattribute: Basis 171, Beta 4 plus 52, sechard plus 32, autoupdate dazu; keiner geht verloren).
- Im Spiel nicht gelaufen; der Update-Schlüssel (`update-public.key`) fehlt weiterhin.

## 06.12.2026 – release/5.2-beta4: Review-Befunde nach dem Merge

- F1: `mp_ich_tick` spült das Raster (`mp_grid_flush`) nur noch mit Partner-Rolle; im Solo bleibt es beim billigen `mp_grid_rebase`.
- F2: Die Wartetafel im Titel behandelt `unreachable_steam` wie `unreachable` (noch warten) und zeigt den neuen Text `title_wait_open_steam` ohne Adresshinweis.
- F3: `status_port_busy` verweist auf Settings > Co-op statt „here“ (Text steht auch auf der Titeltafel).
- Im Spiel nicht gelaufen.

## 06.12.2026 – release/5.2-beta4: Feature-Zweige zusammengeführt

Vier Zweige mit --no-ff nach release/5.2-beta4: feat/titlecoop, feat/mapmarker, feat/steam-invite, feat/perf2 (in dieser Reihenfolge, nach jedem Merge gmlcheck, Release-Build und Tests).
- Port belegt (titlecoop gegen 3cdaa22): beide Fassungen setzen `port_busy` in `RelayHost.RunAsync`; Beta-4-Fassung behalten (eine Stelle, ein Locale-Schlüssel `status_port_busy`, Beta-4-Text), `RelayHostTests` des titlecoop-Zweigs läuft weiter. In `eng.toml` bleibt auch `status_error` der Beta-4-Fassung („Trying again...“).
- `MpMenu.gml`: titlecoop (Weltkopie-Reste, `backup_due`) und Beta 4 beide behalten; Fehlerliste in `mt_status_format` um `port_busy`, `unreachable_steam` und `invite_expired` ergänzt; `_d` wird einmal gelesen.
- `AutoRelay.cs` (steam-invite): Trim der Adresse der Beta-4-Fassung und `invite`/`waits` im Vergleichstupel zusammen; Einladungsbeitritt nutzt die getrimmte Adresse nur im Normalfall.
- `eng.toml` (steam-invite): Beta-4-Text von `status_steam_off` plus `status_steam_waiting` und `status_invite_expired`.
- `MpMutations.gml` (perf2): Beta 4 hat den Ereignisrumpf in `mp_apply_one_event` ausgelagert (mit try/catch); `mp_grid_flush()` vor dem Anwenden eines Ereignisses auf der aktuellen Karte dort eingefügt, die Schleife bleibt die der Beta-4-Fassung.
- `MODLOG.md`, `tests/lab/TESTS.md`: beide Seiten behalten, neueste Beta-4-Zeilen oben.
- Prüfstand nach dem letzten Merge: `tools/gmlcheck.sh` GML OK 23 Dateien, Aufruf-Prüfung OK; `dotnet build -c Release` 0 Warnungen; `dotnet test` 301 Modul- und 17 Integrationstests grün (nach titlecoop und mapmarker 246 und 17, nach steam-invite 301 und 17). **Im Spiel nicht gelaufen.**

## 06.12.2026 – Beta-4-Fehlerrunde (Zweig release/5.2-beta4, Basis df63098 = 5.2.0-beta3.2)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh`, `dotnet build -c Release` ohne Warnung, `dotnet test`: 245 Modul-, 17 Integrationstests). **Im Spiel ist nichts davon gelaufen**, das Labor war belegt. 40 Befunde aus dem Review in je einem Commit (fa41ae8 bis 3715c99), vier gingen in Aufgaben oder wurden übersprungen (unten), Laborfälle B1 bis B25 in tests/lab/TESTS.md.

Kern-Sync (GML): ein kaputtes Partner-Ereignis oder ein kaputter Partnerzustand wirft nicht mehr aus dem Frame-Hook und hält Geist und Ereignisse nicht an; der Joiner erkennt eine Lücke in der Ereignisliste des Hosts und holt eine frische Weltkopie, die ihre eigenen Aktionen seit dem Bau behält; sie rollt jeden verpassten Tag, nicht nur einen; Verkauf aus der Versandkiste bleibt ihr ohne Host in der Sitzung; ein empfangenes Gebäudeinneres nimmt den dyn-Index des Senders oder bittet um eine Weltkopie; das tägliche Geschenk kommt je Tag einmal an (`bonds[].gr`); Beenden zum Desktop verabschiedet sich beim Partner; Weltkopie kompakt statt pretty-printed.

Menü, HUD, Texte: Anwesenheit läuft über den Präsenzzustand (überlebt ein Control-Rewrite, zählt den Partner nach einer Minute Stille als gegangen, HUD sagt „wartet im Bett“); ein gescheiterter Beitritt zeigt seinen Grund im Spiel; eine Farm ohne Code bekommt einen, `-` oder `none` löscht ihn wieder; Weltkopie hat eigenen Ladetext; Texte sagen, was als Nächstes passiert; neu `status_port_busy`, `status_hosting_steam_off`, `status_unreachable_steam`; `status_steam_off` und `status_error` fordern nicht mehr zum erneuten Wählen auf, der Helfer versucht selbst weiter.

Geist: `surface_reset_target()` ruft das Spiel nie auf, gmlcalls hatte es nur durchgelassen, weil eine installierte Kopie dieses Mods im MOMI-Referenzbaum lag (91c0317 schließt das). Der Fehlerpfad im Draw geht jetzt wie Display.gml:43 mit `surface_set_target(SurfaceId.Screen)` zurück auf den Bildschirm. Ungeprüft im Spiel.

Relay: JSON-Paket 1 MiB statt 4; UDP-Joiner bekommt den Partnerzustand nur bei Änderung; `players`-Paket behält seinen Text bis in remote.json; Joiner vergleicht out.json-Text vor dem Parsen; belegter Port und abgestürzte Sitzung erscheinen als Fehler im Spiel (`port_busy`, `relay_error`); ein fehlschlagendes Paket wirft den Joiner nicht mehr vom Host, remote.json wird atomar und beim Host unter einem Lock gebaut und geschrieben (MODLOG 546); Weltkopie-Dateien zählen erst nach dem Umbenennen als fertig, snap_done braucht jede angekündigte Datei; der Joiner-Posteingang wartet bei einem Schub bis 5 s auf den Leser; eine zu frühe Snapshot-Anfrage wird nach der 5-s-Lücke bedient statt verworfen (der Joiner fragt je Verbindung nur einmal); bleibt die Spiel-Antwort 20 s aus, steht es im Log und `mp_snap_request` wird zurückgenommen, eine ältere `mp_snap_ready` zählt nicht; `--port abc` ist ein Fehler, kein Absturz; Steam-Ausfall beim Host steht als `detail: steam_off` im Status, solange niemand über das Netz auf der Farm ist (PeerEvents.Status).

Übersprungen: #37 (Release der player_id beim Trennen): der ReadLoop endet schon beim Schließen der Sitzung, die Bindung ist Mikrosekunden später frei; der echte Fall „schneller Wiederbeitritt wird abgewiesen“ ist der noch nicht ausgelaufene alte Link (LiteNet-Timeout) und bräuchte „neue Verbindung mit richtigem Code ersetzt die alte“ wie beim Steam-Hello: eigene Aufgabe. Eigene Aufgaben außerdem: #4 (cslot-Vorbedingung nicht prüfbar), #15 (evmarks des Hosts brauchen Modsave), #19 (Geschenk offen bis zur Bestätigung).

## 06.12.2026 – Co-op im Hauptmenü: Review-Runde (Zweig feat/titlecoop)

Nur offline geprüft (`tools/gmlcheck.sh` GML OK 21 Dateien, `dotnet build -c Release` 0 Warnungen, `dotnet test` 225 Modul- und 17 Integrationstests grün). **Im Spiel ist nichts davon gelaufen** (Labor belegt). Sechs Befunde aus dem Review des Titel-Ablaufs, je ein Commit:
- Host ohne Einladungscode und Joiner mit Code konnten sich nie finden (das Relay schlüsselt die Verbindung auf den Code, `RelayProtocol.KeyFor`): „Open my farm“ fragt jetzt wie „Join a farm“ nach dem Code, wenn keiner gespeichert ist (`popup_join_code_host`). Beide Seiten haben damit immer einen Code.
- Die Texteingabefenster für Adresse und Code lassen sich mit Esc, B oder Klick daneben schließen (`manual_exit_listening = true`); dann wird nichts gespeichert und der Ablauf endet ohne Rolle. Die unberührte Vorgabe `127.0.0.1` wird nicht mehr als Startwert angeboten.
- Alte Weltkopie: Das Relay schreibt `world_snapshot.json` plus `mp_apply_world` in den Ordner des Joiners, auch wenn das Spiel noch auf dem Titel steht; „Back“ ließ beides liegen und der nächste Beitritt (Tage später, anderer Host) hätte die alte Welt übernommen. `mt_set_role` löscht beide Dateien, wenn eine Join-Sitzung beginnt oder endet (nicht beim Wiederherstellen der Rolle mit dem Spielstand).
- Backup des Hosts: Auf dem Titel gibt es noch keine Welt zu sichern; die Sicherung war still entfallen. Jetzt merkt sich `mt_set_role` die Schuld (`backup_due`) und `mt_backup_due` (aus dem Takt, MpBoot) schreibt sie im ersten Bild ohne Ladeblende oder Szene. Gilt auch für den Joiner (idempotent, `mp_world_apply` findet dann „backup exists“).
- Relay: `net.Start` lieferte bei belegtem Port false und der Host meldete trotzdem „listening“; die Warteseite zeigte dauerhaft „Waiting for your partner...“. Jetzt `error`/`port_busy`, Rückgabe 1 (AutoRelay startet beim nächsten Schreiben der Steuerdatei neu); Text `status_port_busy`, Unit-Test `RelayHostTests`.
- Joiner zuerst ist auf dem Titel der Normalfall: statt „Can't reach the farm. Check the address...“ sagt die Warteseite „Can't see the farm yet. Your partner needs to choose Open my farm...“ (`title_wait_open`, nur Titel, nur Joiner, nur bei `unreachable`). Der Reiter in den Einstellungen behält den alten Text. Nicht gemacht: Wiederholabstand des Relays (bis 10 s) kürzen; nach „Open my farm“ kann der Text bis zu etwa 15 s stehen bleiben.
- Live-relevant für 5.2.0-beta3.2 (Code, den beide gerade spielen): alte Weltkopie beim Rollenwechsel, `port_busy` im Relay. Alles andere betrifft nur den Titel-Ablauf dieses Zweigs.
- Tests: tests/lab/TESTS.md TC3 (Backup), TC4 (Host-Code, Abbruch), TC5 (alte Weltkopie), TC6 (Joiner zuerst, Port belegt).

## 06.12.2026 – Co-op im Hauptmenü (Zweig feat/titlecoop, Basis release/5.2-beta3 plus Co-op-Reiter ohne Advanced-Schalter, 5.2.0-beta3.1)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh`: GML OK 21 Dateien, Aufruf-Prüfung OK). **Im Spiel ist nichts davon gelaufen**: das Labor war belegt (ihr spielt gerade), kein Spielstart, kein MMAPI, kein Deploy.
Plan: docs/PLAN-TITLE-COOP.md. Code: `mod/gml/MpTitle.gml` (neu), kleine Haken in `MpMenu.gml` (Titelzweig von `mt_on_menu_opened`, `status_data` in `mt_status_refresh`, Textschlüssel `misc_local/mp_title_coop`), Felder `status_data`/`tflow` in `MpBoot.gml`, sechs Texte `title_*` in `eng.toml`, `lab.sh coop`.
- Neu auf dem Titelbild: Knopf „Co-op“ auf dem Platz von „Settings“. Co-op → „Open my farm“ / „Join a farm“ / „Back“ → Warteseite („Waiting for your partner...“ / „Looking for the farm...“, dann „Your partner joined.“ / „Connected to your partner's farm.“) → „Continue“ / „New Game“ / „Load Game“ (nur bei mehr als einem Spielstand) / „Back“ → Spiel. „Continue“ usw. tippen den echten Titelknopf an (`ANCHOR.tap_node`), Spielprüfungen und Ladeablauf bleiben die des Spiels.
- „Join a farm“ ohne gespeicherte Adresse oder ohne Code fragt mit den Texteingabefenstern des Spiels nach (dieselben Funktionen wie der Co-op-Reiter). Der Reiter in den Einstellungen bleibt für die Feineinstellungen.
- „Back“, Esc, B oder Klick daneben: Rolle zurück auf Solo, sonst nichts. Wer nie „Co-op“ drückt, merkt nichts.
- Technik: Der Mod-Takt läuft auf dem Titel nicht (nur Game begin_step). Ein Beobachter-Knoten unter der Titel-Leinwand (think-Callback) wartet auf `button_root` und `allow_skipping == false`, fügt den Knopf einmal ein (Zeile in `pilot.map` per `array_insert`, untere Knöpfe um Schritt 30 nach unten) und treibt danach den Ablauf (Popups folgen erst, wenn `ANCHOR.popup_is_open()` false ist). Die Warteseite liest `mp_status.json` alle 15 Bilder selbst (`mt_status_refresh`, jetzt mit `status_data`) und zählt den Status nur, wenn seine `role` zur Wahl passt. Ohne passenden Status nach 180 Bildern: „Co-op helper isn't running“.
- Klickkarte: „Co-op“ (960,526) ist **geschätzt** (Continue 340, New Game 402, Load Game 464, Schritt 62); mit `lab.sh shot` messen und `tools/lab.sh coop` nachtragen.
- Offen, nur im Spiel prüfbar: Zeitpunkt des Hooks `ui.menu_opened` gegenüber `setup_main_screen` (der Beobachter deckt beide Fälle ab, steht aber nicht belegt fest); ob `array_insert` auf `pilot.map` die Richtungssteuerung sauber hält; Knopfposition bei kleinen Auflösungen; Abbruchverhalten von Texteingabe (Steam-Tastatur) und Mehrfachauswahl; „New Game“ mit gewählter Rolle bis ins Spiel; ob „Continue“ einen Moment gesperrt ist (dann fragt die Auswahl nach 30 Bildern erneut). Tests: tests/lab/TESTS.md TC1 bis TC8.
- Berichtigt: PLAN-NATIVE.md behauptete, der Mod-Takt laufe auf dem Titel. Er läuft dort nicht.

## 06.12.2026 – Review-Runde Kartensymbol (Zweig feat/mapmarker, nur offline gebaut)

Drei Befunde aus der Gegenprüfung des Zweigs, je ein Commit, nichts im Spiel gelaufen (`tools/gmlcheck.sh` ok).
- Fix (283f646): `mp_map_partner` nimmt `x`/`y` nur als Zahlen (`is_real`); `location_id` nur, wenn sie die Tabellen des Spiels indiziert, sonst -1 (`mp_map_loc`). Grund: `remote.json` kommt vom Build der anderen Seite, JSON-null ist in dieser Engine nicht `undefined`, ein Text in `point_distance` wirft. Wirft der Beobachter doch, nimmt der `catch` jetzt Symbol und Tab-Tönung mit (`mp_map_marker_free`, eigener try); vorher blieb das Symbol für den Rest des Kartenbesuchs am alten Punkt stehen. Der Weltgeist (`MpManager.gml`, `state.x`) vertraut denselben Feldern weiterhin; das ist kein Befund dieses Zweigs.
- Neu (9431603): Der Tab der Kartenseite, auf der sie ist, bekommt sein Symbol grün getönt (`mp_map_tab_tint`, Farbe von `mp_indicator_color("up")`). Seite aus `LOCATIONS[id].map_location` (das Spiel ordnet jeden Innenraum seiner Seite zu, die Mine den Narrows). Damit sieht man von jeder Seite aus, wo sie ist, und in der Mine wenigstens den Narrows-Tab; vorher musste man alle Seiten durchblättern und konnte „sie ist in der Stadt“ nicht von „sie ist weg“ unterscheiden. `set_color` nur beim Wechsel, kein neuer Text. Tabs sterben mit dem Menü (`JournalMenu.reset` gibt den Canvas frei), darum kein Aufräumen beim Schließen. Bekannte Grenze: nur Farbe als Hinweis (UX-Regel „nicht nur Farbe“); ein Symbol oder Text auf dem Tab wäre eine eigene Aufgabe, erst wenn das Labor zeigt, dass die Tönung bei halber Deckkraft des nicht gewählten Tabs untergeht.
- Doku: die Frage zum Hook-Zeitpunkt aus der „Ungeprüft“-Zeile des Eintrags unten gestrichen, der Code belegt ihn (siehe dort).
- Labor: MM7 (Tab-Tönung, Mine, Rückweg, Solo) und MM8 (Fehlerpfad räumt auf) in `tests/lab/TESTS.md`. Ein kaputter Partnerstand lässt sich im Labor ohne Hilfsfunktion nicht erzeugen; dieser Pfad ist nur im Code geprüft.
- Live-relevant für 5.2.0-beta3.2: nichts, `MpMap.gml` gibt es nur in diesem Zweig.

## 06.12.2026 – Partner auf der Karte (Zweig feat/mapmarker, Basis release/5.2-beta3, nur offline gebaut)

- Wunsch: „man soll sich auf der minimap sehen“. Gemeint ist die Karte im Tagebuch (Taste M, `MapMenu.gml`); eine Minimap im HUD gibt es im Spiel nicht.
- Wie das Spiel Symbole setzt: keine Pixelkarte, sondern „Hubs“ je Kartenseite (`MAP_HUBS`). `MapMenu.find_hub_for(hubs, LocationPosition, pq, seite)` wählt den Hub: Außenhub nach Abstand zur Position, Innenräume über die Liste `locations` des Hubs. Das Spiel nimmt dasselbe für das eigene Symbol, Dorfbewohner, Haustier und Kinder. Die Symbole eines Hubs liegen in einem Raster (11 px je Platz) und werden bei jedem `select_location` neu gebaut (alle Hub-Knoten werden freigegeben).
- Änderung: neue Datei `mod/gml/MpMap.gml` und eine Zeile in `mt_on_menu_opened` (`MpMenu.gml`: `Menu.Map` ruft `mp_map_on_opened`).
  - Der Hook setzt einen Beobachterknoten (`ANCHOR.positional` auf `grid`) mit Think-Callback; er hängt am Menü und wird mit ihm freigegeben. Rolle `off`: es wird nichts angelegt.
  - Je Bild: `mp_map_hub` ruft `find_hub_for` mit dem Stand der Partnerin (`global.mp_partner`: `location_id`, `x`, `y`; nur wenn `mp_presence_state().cur == 1`). Ist der Hub ein anderer als der des Symbols, oder wurde das Symbol freigegeben (Seitenwechsel), wird es neu gebaut. Gebäude und andere Gebiete ergeben sich wie beim eigenen Symbol aus dem Hub; liegt sie nicht auf der gezeigten Seite, gibt es kein Symbol.
  - Symbol: `spr_ui_generic_icon_npc_small_player`, mit `mp_indicator_color("up")` (Grün der HUD-Anzeige) getönt. `mp_map_layout` legt die Symbole des Hubs wie das Spiel (`MapMenu.gml:199-236`) neu, mit dem Symbol der Partnerin als letztem; beim Entfernen rücken die anderen wieder zusammen.
  - Name: Schild wie das Namensschild (`spr_ui_hud_quest_toast_box`, COMMON_LUT, auf 16 Zeichen gekürzt) über dem Symbol, sichtbar solange die Maus darauf steht (`ANCHOR.point_in_node`, ohne Anchor-Hover, kein Hover-Ton, kein Fokuswechsel), am Gamepad immer.
- Je Bild wird nichts angelegt: LocationPosition des Wächters und die Prioritätsschlange (global.mp_map_q) werden wiederverwendet.
- Nicht gebaut: Einstellung zum Abschalten, Symbol der Partnerin in der Mine (die Mine hat keinen Kartenpunkt, auch nicht für das eigene Symbol), neue Texte (nur ihr Name).
- Geprüft: `tools/gmlcheck.sh` (Syntax und Aufrufe) ok. Im Spiel nichts gelaufen; Labortests `tests/lab/TESTS.md` MM1 bis MM6.
- Hook-Zeitpunkt geklärt (06.12.2026, Review): `ui.menu_opened` feuert nach dem Konstruktor. Beleg: derselbe Handler (`mt_on_menu_opened`) liest für `Menu.Settings` `_menu.categories` und ruft `_menu.create_category`, beides entsteht erst im Konstruktorrumpf (`SettingsMenu.gml:299`), und der Co-op-Tab läuft live in 5.2.0-beta3.x. Für `Menu.Map` sind `grid`, `find_hub_for` und `selected_location_id` also da; die Wache in `mp_map_on_opened` überspringt nichts.
- Ungeprüft: ob die Tönung das Symbol lesbar lässt (Grün mal Farbe des Symbols; Farbe nur in `mp_map_marker_build`); Lage des Schilds (`Align.TopOut`) und Tiefe gegenüber anderen Symbolen; ob die Trefferfläche des Symbols (`cache_bbox_*`) schon im ersten Bild stimmt; dass `children` eines Hub-Knotens nur Bewohner-Symbole enthält.

## 06.12.2026 – Steam-Einladung: Prüfrunde (Zweig feat/steam-invite, nur offline: `tools/gmlcheck.sh`, `dotnet build -c Release`, `dotnet test` 279 + 17)

**Im Spiel ist nichts gelaufen; Steam nie initialisiert.** Kein Punkt davon betrifft den Code, den ihr gerade spielt (5.2.0-beta3.2 hat keine Einladungsdateien).

Relay:
- Ein zugelassener Token bleibt für den ganzen Lauf des Gastgebers der Schlüssel des Gastes (`PendingTokens.Admit`): Neuverbinden nach Abbruch oder Neuladen braucht keinen Code mehr. Das ersetzt den Satz „Der Token ist nach dem Beitritt verbraucht“ im Eintrag darunter.
- Ein falscher Versuch gegen einen offenen Token verbraucht den Token (ein Freiversuch je Einladung) und zählt nicht als Fehlversuch; danach gilt der Code wie sonst.
- `InviteStore` hält bis zu 8 Einladungen: eine zweite Einladung macht die angezeigte nicht mehr ungültig; die Datei fällt nur weg, wenn die gezeigte Einladung abläuft.
- Wartemodus löscht ein altes `steam_invite.json` beim Start und meldet über `mp_status.json` (idle/off) `steam_waiting` oder `steam_off`.
- Eine halb geschriebene `steam_invite_req.json` bleibt eine Sekunde liegen statt sofort gelöscht zu werden.
- Eine abgelaufene Einladung beim Beitritt: Statuszeile `invite_expired` statt eines Beitritts „auf gut Glück“ über Steam.

Mod (`MpInvite.gml`, `MpMenu.gml`, `eng.toml`):
- „Invite a Steam friend“ ohne Relay-Datei: „Can't reach Steam. …“ statt „No Steam friends online“; die Liste kommt auch leer, sobald Steam läuft.
- Statuszeile bei Rolle Solo mit Kästchen: „Ready for Steam invites“ oder der Steam-aus-Hinweis.
- „Join“ ohne Code öffnet erst das Code-Feld; „Join“ bei verschwundener Einladung: „That invitation ran out. …“; „Not now“ löscht nur die gezeigte Einladung (`seq`).
- Labor-Block S5 in `tests/lab/TESTS.md` ergänzt (noch nicht gelaufen).

Nicht gemacht: Die Liste zeigt weiterhin höchstens 10 Freunde. Bei 240 Zeilen GUI-Höhe (Minspec) passen fünf Zeilen, bei Namen bis 16 Zeichen plus „(in game)“ zwei Spalten; 30 Einträge brauchen Blättern oder Suche (eigene Aufgabe). Der Haken „mp_alive nur im Spiel“ war falsch: MMAPI führt den Rahmen-Haken auch am Titelbild aus (Kommentar in `MpMenu.gml` ist veraltet).

## 06.12.2026 – Einladen über Steam (Zweig feat/steam-invite, Basis release/5.2-beta3, Plan `docs/PLAN-STEAM-INVITE.md`)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh`, `dotnet build -c Release`, `dotnet test`). **Steam wurde auf diesem PC nie initialisiert, im Spiel ist nichts gelaufen.** Das Steam-Kästchen bleibt aus; der IP-Weg ist unverändert.

Neu:
- Gastgeber (Rolle host, Steam an): Relay setzt Rich Presence `connect` ("momi1 <SteamID64>", kein Geheimnis) und `status`; in Steam steht bei Freunden „Join Game“. Zeile „Invite a Steam friend“ im Co-op-Reiter (Liste aus `steam_friends.json`, Wahl über Zeilennummer in `steam_invite_req.json`, Antwort `steam_invite_ack.json`); das Relay ruft `InviteUserToGame` mit „momi1 <ID> <Token>“. Token: 128 Bit, 10 Minuten, an den Freund gebunden, einmal nutzbar, nur im Speicher und in der Einladung (nie Datei oder Log). Der Gastgeber antwortet dem Hello dieses Freundes mit einem Schlüssel aus dem Token statt aus dem Code; kein Protokollwechsel.
- Gast (Rolle off, Kästchen „Get Steam invites“): Wartemodus im Relay (`SteamInviteListener`) nur solange das Spiel Lebenszeichen zeigt (`out.json`, `mp_control.json`, neu `mp_alive` alle 10 s aus `mp_presence_off`). Rückruf 337 oder die Startzeile von Steam (kalter Start) wird zu `steam_invite.json`; das Spiel fragt „Join {}'s farm?“. „Join“ setzt `invite` in `mp_control.json`, das Relay tritt mit dem Schlüssel der Einladung bei (Host fest angegeben) und merkt ihn sich (`steam_partner.txt`).
- Steam-Funktionen 27 auf 33 (`steam-exports`); fehlt eine, bleibt Steam aus mit einer Logzeile.
- Neue Mod-Datei `gml/MpInvite.gml` statt in `MpMenu.gml` (die Datei war schon bei 785 Zeilen); `mp_presence_blocked()` in `MpPresence.gml` ist die vorher doppelt geschriebene Bedingung des „Farm closed“-Fensters.
- Tests: `SteamInviteTests` (50 Fälle mit dem Fake: Presence setzen und löschen, Einladung, Rückruf zu Datei, Token-Regeln, Sperre nach 5 Fehlversuchen, kein Token in Log oder Datei, Wartemodus, `AutoRelay`); Mod-Seite im Labor-Block S5 (`tests/lab/TESTS.md`, noch nicht gelaufen).

Abweichungen und Folgen, bewusst:
- Der Token ist nach dem Beitritt verbraucht. Verbindet sie später neu (Abbruch, Spielstand neu laden), braucht sie den Einladungscode (der Gastgeber fällt auf den Code zurück). Wer einen gültigen Token hat, kann bis zu dessen Ablauf (10 Minuten) nicht mit dem Code beitreten.
- Der Mod-Text sagt „invite code“ (Wort des Mods), nicht „join code“.
- Ein Steam-Kästchen, das früher bei Rolle Solo schon an war, wirkt jetzt (Wartemodus). Kästchen aus: wie vorher.
- Die Liste im Spiel zeigt höchstens 10 Freunde (die Datei hat bis zu 30).

Ungeprüft (nur der Zwei-PC-Test klärt es, `docs/STEAM-TEST.md`): U1 „Join Game“ erscheint nur durch das Relay; U2 geteilte Rich Presence zwischen Spiel und Relay; U3 Rückruf 337 erreicht das Relay und nicht nur das Spiel; U4 Einladungstext kommt getrennt vom öffentlichen `connect` an; U5 `GetLaunchCommandLine` im Relay nach kaltem Start; U6 `status` ohne `steam_display`; U7 Haltbarkeit einer Einladung. Dazu: die 33 Namen in `steam_api64.dll` (nur die Linux-Bibliothek wurde mit `nm -D` geprüft), die Größe von `GameRichPresenceJoinRequested_t` (264 Byte), das Aussehen der Liste und des Fensters im Spiel.

## 06.12.2026 – Weniger Ruckler beim Laufen (Zweig feat/perf2, Basis release/5.2-beta3 = live 5.2.0-beta3.2)

`tools/gmlcheck.sh` ok; im Labor (P2, Test P5 in `tests/lab/TESTS.md`) gemessen, **im Spiel und auf zwei echten PCs nicht gelaufen**. Ziel: einzelne Sync-Ticks von 15 bis 32 ms und Bildzeit-Maxima von 30 bis 40 ms weg, ohne Sync zu verlieren.
- Weltfakten-Lauf (`t2_read_world`, ~11,7 ms, nicht teilbar): nur noch auf Anlass (Start +90 Bilder, Gespräch, Szene zu Ende, Tageswechsel, Weltkopie, Haken-Signal "bulk") oder als Netz alle 3000 Bilder (~50 s),
  das Netz nur im ruhigen Moment (Pause oder 30 Takte gleiche Position), spätestens nach 18000 Bildern. Funde des Netzes zählen als „Haken verpasst“: `pf.nf` (Funde/Läufe), Probes `fscan_*`/`ffound_*`, Namen in `mp_lab_probe.fnames`.
- Raster (`mp_scan_grid`) heiß/kalt (heiß: Pause oder 180 Bilder nach Truhen-/Unterbereichs-Signal, Tageswechsel; kalt: Netz alle 30 Takte), Truhen-Scan (`mp_scan_storage`) kalt nur alle 120 Takte, voller Lauf nur bei Marke, Anzahl-/Kalenderwechsel oder jedem 4. Takt. Vor dem Anwenden von Partner-Ereignissen und vor dem Füllen von Innentruhen ein
  Zwangs-Scan (`mp_grid_flush`), damit `mp_grid_rebase` keine eigene Änderung verschluckt.
- Nie zwei schwere Jobs im selben Bild (`mp_heavy_try`, Probe `heavy_deferred`); Aussehen (`ARI.animation_assets`) nur alle `MP_BEAT_MS`; neue Job-Zeiten `ws_json`, `ws_file`; Lab: `perf.frame_us_max`.
- Labor (120 s je Zelle, vorher → nachher): Tick-Maximum Farm laufen 20,3/22,7 → 14,6/11,3 ms, Farm stehen 14,3/15,7 → 2,9/2,8 ms, Tick-Mittel 4 bis 6 → 0,5 bis 1,3 ms. Was über 5 ms bleibt, ist der native Fakten-Lauf (~10 ms, unteilbar), einmal je Netzperiode im ruhigen Moment. Bild-Maximum im Labor 33 bis 47 ms mit und ohne Mod (Labor-Boden), das 20-ms-Ziel ist dort nicht prüfbar. Der kalte Raster-Scan wechselt Terrain-Prüfung und Knoten-Prüfung je Netz-Takt ab (je alle 60 Bilder), damit kein Tick beide zahlt. Änderungen kommen wie vorher an (Haken 0,1 bis 0,2 s, Gespräch 0,7 s, Platzierung/Truhe 0,1 bis 0,2 s); nativ ohne Haken 20 s im Labor. Risiko: Fakten, die nur das Netz findet, kommen bis 50 s (im Stand) oder 5 min (Dauerlauf) später.
## 06.12.2026 – Review-Fixes (Zweig feat/sechard)

- SH-2 → be693a0: Kommentar bei RejectForce sagt jetzt, dass beim Verwerfen nichts gesendet wird.
- SH-3 → ca4fb4d: Steam-Host antwortet einem gesperrten Freund nicht mehr (wie UDP), der Joiner zählt es nicht als wrong_code; Test angepasst.
- SH-4 → 4461bc0: Absender-Tabelle wird höchstens alle 5 s aufgeräumt (kein Test, Verhalten gleich; nur Kosten).
- SH-5 → ae2068c: TESTS.md N4 nennt den ausgelieferten Text.
Geprüft: gmlcheck, Build Release, dotnet test (277 + 17 grün). Nicht im Spiel gelaufen.

## 06.12.2026 – Sicherheit des Einladungscodes (Zweig feat/sechard, Basis release/5.2-beta3)

Nur offline gebaut und geprüft (`dotnet build -c Release`, `dotnet test`, `tools/gmlcheck.sh`). **Im Spiel und mit echtem Steam ist nichts davon gelaufen** (Steam nur über FakeSteamApi).
- Gemeinsame Bremse `HandshakeGuard` für UDP und Steam: Eimer je Absender (Burst 2, +1/s) und für den ganzen Host (Burst 10, +1/200 ms), nur von Hello/Verbindungsanfrage verbraucht, Bye/Auth/Wiederverbinden geben nichts zurück (das war die Lücke in SteamHostListener). Sperren je Absender (5 Fehlversuche) und für den Host (20 in 60 s): 30 s, 2 min, 10 min, 1 h; nur ein bewiesener Code räumt sie.
- UDP: Verbindungsanfrage trägt nur die Version `momi-mp-udp/2`; der Code wird per SRP-6a als erstes in der Sitzung bewiesen (vorher im Klartext). Höchstens 8 offene Handshakes, 10 s Frist. Gedrosselte oder gesperrte Anfragen bekommen keine Antwort.
- Kein Start ohne Code: leer oder `momi-mp` gibt Status `code_needed`, Co-op-Tab zeigt „Set an invite code first“. Schwacher Code (unter 10 Zeichen oder unter 5 verschiedene) bleibt erlaubt, mit Hinweis und Knopf „New invite code“ (Popup mit Code wie `k7m2-q9xr-t4vw`; der Zeichenvorrat gäbe 59 Bit, echt sind es höchstens etwa 32, weil GameMakers Zufall nur einen 32-Bit-Startwert hat).
- Steam-Joiner: nach 3 `wrong_code` von einem Host nimmt er diesen Host aus der Auswahl, bei UDP nach 3 vom einen Host; Status bleibt stehen.
- `tools/lab.sh relay` übergibt `--code` (`LAB_CODE`, sonst ein Laborcode). Neuer Labortest N4b.
Ungeprüft/Risiko: Ein stilles Verwerfen sieht für den Joiner wie „unreachable“ aus. Wer viele Adressen hat, kann die Host-Sperre dauernd halten. Alte Hosts lehnen die neue Versionszeichenkette als falschen Code ab (der Joiner zeigt `wrong_code`, der Text nennt auch eine andere Co-op-Version). GML nur per Syntax- und Aufrufprüfung geprüft (Popup, Tipp-Zeile, Code-Erzeugung nie im Spiel gelaufen); `current_time()` und `irandom` kommen im Mod schon vor.
## 06.12.2026 – Review-Fixes (Zweig feat/autoupdate)

- AU-1 (Relay-Update ließ `.Multiplayer.new-<seq>` liegen) → 8307749: mod/* wird ohne Mod-Änderung nicht entpackt; Test prüft das Fehlen des Ordners.
- AU-2 (MOMI-Download ohne Netz verbrauchte Versuche) → fd5534b: Netzfehler = Defer, kein Versuch, Bündel bleibt bereitgestellt, neuer Versuch nach 10 Minuten; Prüfsummenfehler zählen weiter.
- AU-6 (Wiederaufnahme mit fertiger Datei, FinishAsync wirft) → 36a4949: Abbruch ohne Versuchszählung statt Dauerschleife. Ohne Test (Dateisperre unter Linux nicht nachstellbar).

## 06.12.2026 – Selbst-Update (Zweig feat/autoupdate, Basis 5.2.0-beta3.2, Plan docs/PLAN-AUTOUPDATE.md)

Nur offline gebaut und geprüft (`dotnet build -c Release` ohne Warnungen, `dotnet test`: 403 Modul- und 17 Integrationstests, `tools/gmlcheck.sh`). **Weder Windows noch das Spiel noch ein echtes MOMI sind dabei gelaufen.**

Was es tut: Sein PC baut mit `tools/publish-update.sh` ein signiertes Bündel `.mmpu` (Mod, Windows-Relay, MOMI-Eintrag) und legt es nach `<mpDir>/update/offer/bundle.mmpu`. Sein Relay bietet es ihrem Relay an (`upd_offer`), ihres holt es in Fenstern zu 32 Stücken (`upd_get`, Paketart `UpdateChunk=4`) mit Wiederaufnahme, prüft Signatur (Ed25519), Hashes und `seq` (kein Zurückgehen) und legt es bereit. Eingebaut wird erst, wenn das Spiel 20 s zu ist: Mod-Ordner atomar tauschen (`.bak-<seq>` bleibt), MOMI laufen lassen (einmal mit SHA256-Prüfung geladen, falls es fehlt), laufende Exe umbenennen (`.old`), über den Autostart-Weg neu starten, Rückfall bei jedem Fehler. Ein Prozess wird nie über den Namen beendet. Der Mod zeigt drei Meldungen aus `mp_update.json` (`toast_update_ready`, `toast_updated`, `toast_update_failed`), je Stand einmal (`update_seen.json`). Das Linux-Relay reicht Bündel weiter und legt sie bereit, installiert nie.
Format `.mmpu`: Magic `MMPUPD01`, Länge, Manifest-JSON, 64 Byte Signatur über `MMPU-v1\n` plus Kopf, dann die Dateien. Erlaubt: `mod/<rel>`, `relay/mt-relay.exe`, `relay/mt-relay-mit-Fenster.exe`, höchstens 500 Dateien und 200 MiB, MOMI-URL nur `https://github.com/`. Alte Relays verwerfen die neuen Nachrichten still.
Dateien: `relay/MistriaTogether.Relay/Update/*` (Keys, Bundle, Store, OfferSource, Transfer, Installer, MomiRunner, GameLocator, Service, Cli, Kit), Änderungen in Codec, Host, Client, ClientSession, SnapshotReceiver, SteamLibrary (Registry-Wert), InstanceLock, Program (`update-keygen`, `update-pack`, `update-verify`, `--restarted`), `tools/publish-update.sh`, `tools/package.sh` und `Setup.ps1` (`update-seq.txt` wird zu `installed.json`), `MpPresence.gml` (`mp_update_tick`, auch im Solo-Spiel).
Gefunden durch die Tests: Das Journal wurde mit großen Anfangsbuchstaben geschrieben und mit kleinen gelesen; ein neu gestartetes Relay hätte den Einbau nie als fertig markiert. Behoben (beide Richtungen nutzen jetzt dieselben Web-Optionen).
Abweichung vom Plan: Der Fehlertext des Mods sagt nicht „Details are in relay.log“ (sie kann damit nichts anfangen); die Einzelheiten stehen im Log.

**Der öffentliche Schlüssel `relay/MistriaTogether.Relay/Update/update-public.key` gibt es noch nicht.** Ohne ihn lehnt jedes Relay alle Bündel ab, und `publish-update.sh` bricht ab. Einmal: `tools/publish-update.sh --init` (erzeugt den privaten Schlüssel unter `~/.config/mistria-mp/update-signing.key`, nur auf seinem PC), die öffentliche Datei einchecken, dann ein neues Paket bauen. Das erste Paket mit diesem Relay muss sie noch von Hand einspielen.

Ungeprüft (alles Windows oder echtes Spiel): echtes MOMI auf Windows (Ausgabe, Dauer, Exit-Code), Umbenennen der laufenden Exe und Neustart über Autostart, Virenscanner, der Dateien im Mod-Ordner festhält, ob `GameLocator` ihren Spielordner und ihre Exe findet (Steam-Registry, andere Bibliothek), die Spielprozess-Erkennung, `mpDir` seines Relay-Dienstes (Ziel von `publish-update.sh`, `MISTRIA_MP_DIR`), ob `%LOCALAPPDATA%\FieldsOfMistria\momi_mp` bei ihr der Ordner ist, den das Relay wählt (sonst holt sie das erste Bündel einmal doppelt), die Meldungen im Spiel. Stufenplan für den ersten echten Lauf: Abschnitt 18 des Plans.

## 06.12.2026 – NPC-Sync: Host führt, Dorfbewohner gleich bei beiden (Zweig feat/npcsync, Plan `docs/PLAN-NPCSYNC.md`)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh`: Syntax und Aufruf-Prüfung grün). **Im Spiel ist nichts davon gelaufen**, kein Labor, kein MMAPI, kein Upload, nichts gepusht oder gemerged. Tests NS1 bis NS13 stehen in `tests/lab/TESTS.md`.

Gebaut (`mod/gml/MpNpc.gml`, kleine Haken in `MpManager`, `MpMutations`, `MpBoot`, `MpMenu`, `MpLab`):
- **H Halt:** Ereignis `npt` (`n` Bewohner, `on` 1/0, `x`,`y` des Sprechers), nur zwischen Ständen mit gleicher `mver`. Der Absender fragt je Sync-Tick den Textbox-Treiber (`ANCHOR.get_menu(Menu.Textbox).driver.npc_owner`); Geschenke laufen im Spiel in ein Gespräch, sind also mit abgedeckt. Empfänger: Instanz im Raum geht per `change_state_instant` in `NpcState.Dummy` (kein Ansprechen, steht), dreht sich zum Sprecher; ohne Instanz bekommt das Gehirn `ticks_until_run >= 30` (steht als Daten). Freigabe bei `on` 0, nach 120 s, bei Szene, Trennung, Rolle aus.
- **S Zeitplan** (`ns` Host, `nk` Joinerin): Je Sync-Tick prüft der Host 6 Bewohner reihum (Ort, `dyn_index`, „angekommen“, Zeitplanname), nur bei Unterschied entsteht eine Zeile `[q, i, loc, x, y, ar, Name|0, di?]`. Zeilen bleiben, bis die Joinerin mit `nk` `[Token, höchstes q]` quittiert; eine neuere Zeile desselben Bewohners ersetzt die alte (höchstens 34 Zeilen). Ohne `nk` (ältere Fassung) oder mit falschem Token sendet der Host eine Vollliste (alle 34 mit Namen, höchstens alle 5 s). Die Joinerin merkt sich je Bewohner den Soll-Zustand und prüft 6 je Tick gegen ihre Daten; weicht einer länger ab als die Karenz (0,3 s Host im selben Raum, 3 s sichtbar, 6 s unsichtbar), übernimmt sie ihn wie ein Spielstand-Laden plus Zeitsprung: Instanz weg, `location_position`, `T2R.schedule_reload`, `interrupt_npc`.
- **P Position** (`np`): Nur wenn beide in derselben `location_id` sind. Der Host sendet alle 100 ms (zeitbasiert) nur bewegte oder geänderte Instanzen `[i, x, y, Blick, Animation?]`, alle 4 s und beim Raumwechsel eine volle Probe; die letzten zwei Proben bleiben 1 s im Text. Die Joinerin gleitet je Bild (Zeitkonstante 100 ms, Sprung ab 40 px), setzt Blick und Animation, hält ihr Gehirn an (`ticks_until_run >= 30`, Itinerary weg) und setzt einen Bewohner, der in `Pathfinding` gerät, nach `Default` zurück (Zähler `nr`). Ohne Probe für 8 s oder bei Raum-, Szenen- oder Weltwechsel folgt sie nicht mehr, ihre Bewohner laufen wieder selbst.
- **Messwerte:** `pf` bekommt `nh` (Host-Scan und Probe, µs je Tick), `na` (Anwenden), `nw` (Folgen je Bild, vor dem Merge `nf`), `nb` (Bytes der NPC-Felder je Schreiben, jede zehnte Ausgabe gemessen), `nr`, `nd`, nur wenn vorhanden; die Zeile „partner perf“ im Host-Log trägt sie mit.
- **Schalter** `npc_sync` in der Konfiguration (Standard an, kein Menü). Fünf Fehler in Folge schalten den NPC-Sync für die Sitzung ab (ein Log-Eintrag).
- Lab-Hilfen: `mp_lab_npc_all`, `mp_lab_npcs`, `mp_lab_npc_stats`.

Erwartete Kosten (**Schätzung aus den Formaten und der Zahl der Aufrufe, nicht gemessen**):
- Ruhe: im gemeinsamen Raum geht alle 4 s eine Vollprobe (alle Bewohner mit Animationsnamen, bei 20 Bewohnern etwa 500 bis 600 Byte, 1 s im Text, also etwa 150 bis 300 Byte/s im Stillstand) und löst ein Schreiben aus; in getrennten Räumen 0 Byte (kein Feld), außer `nk` von b, etwa 20 Byte je Schreiben von b (nicht in der Signatur, fährt mit).
- Zeitplanzeile: etwa 25 Byte ohne, 60 bis 75 mit Namen. Vollliste (Start, nach Szene, Trennung): etwa 3,5 KB, bis b quittiert (Sekundenbruchteile bis 1 s).
- Probe: etwa 16 Byte je bewegtem Bewohner (+ 7 mit Animation), plus Kopf; bei 5 Gehenden etwa 90 Byte je Probe, zwei Proben im Text, also 100 bis 250 Byte je Schreiben. Schreibvorgänge durch Proben: bis 10/s, wenn sich in diesem Raum etwas bewegt, sonst eines je 4 s (Vollprobe).
- Rechenzeit: Host Scan etwa 50 µs je Tick plus Probe etwa 60 µs je 100 ms; Joinerin Prüfung etwa 40 µs je Tick, Anwenden etwa 20 µs je frischem Text, Folgen etwa 40 µs je Bild bei 5 bis 20 Bewohnern im Raum (nur wenn sie folgt). Gegen die 3 bis 30 ms ihres Sync-Schritts sind das unter 1 Prozent; die Übernahme eines Bewohners (`adopt`, Instanz neu) etwa 100 µs.

Ungeprüft (alles Annahmen aus dem gelesenen Spiel-GML):
- Ob der Frame-Aufruf des Mods vor oder nach dem Schritt der Instanzen läuft. Läuft er davor, setzt der Spielschritt in `Default` noch ein Bild lang `Pathfinding` (A* wird einmal gerechnet); `nr` im Ruhezustand sagt, wie oft.
- Ob `npcs_on_step` das Gehirn der Joinerin trotz `ticks_until_run >= 30` weckt (`brain_dead` und `schedule_will_execute` setzen es auf 0). Dann kämpft ihr Gehirn gegen das Folgen; die Prüfung und Übernahme fängt es auf (Test NS2: `adoptions` im Ruhezustand gegen 0).
- `me.cardinality`/`me.animation` jeder `par_NPC`-Instanz (auch Kinder wie Tiere oder Cameos), `position` als Kopie von x/y, `me.set_cardinality`, `pathfinding_agent.clear_all_reservations`, `fsm.change_state_instant` aus dem Mod heraus.
- Ob die Animation der Joinerin aus `me.animation` allein stimmt (Laufen ohne `Pathfinding`): sonst läuft der Bewohner gleitend, aber ohne Schrittbild.
- `T2R.schedule_reload` bei laufender Aktion (doppelte oder fehlende Aktion), Briefe (NS6); Bewohner auf Reise zwischen Räumen zeigen bis zur Ankunft den Startort (kein Fortschrittswert `pg` gebaut).
- Ob `location_position.pos` eines laufenden Bewohners im Spiel nachgeführt wird (wenn nicht, ist die Position in einer Zeile veraltet; im selben Raum überschreibt P sie).

Ausgelassen: Fortschritt der Reise (`pg`), Aufholen mit schnellerem Gehen, periodische Sicherung der Zeilen (statt dessen Quittung und Vollliste bei Token-Wechsel), gemeinsame Zwischenfunktion mit `obj_mp_ghost` (eigene kleine Glättung), Versionsnummer nicht angehoben, kein Menüpunkt. Risiken: Flackern oder Dauerübernahmen, wenn ihr Gehirn gegen das Folgen läuft (Schalter `npc_sync` aus); Bewohner an Türen, deren Instanz erst mit der nächsten Zeile verschwindet (bis 2 s bei verlorener Zeile); zwei Gespräche mit demselben Bewohner im 100-ms-Fenster bleiben möglich.

## 06.12.2026 – Spike P0 im Labor gelaufen: Go mit Änderungen (Zweig feat/v6-shim)

Linux-Labor, Spielkopie, gamescope, Steam-Attrappe; zusätzlich ein Start im echten Steam-Linux-Runtime-4-Container (`_v2-entry-point`, Runtime nur lesend) und einer mit echter `libsteam_api.so` ohne Steam. Tabelle mit Belegen: `native/shim-spike/README.md`, Abschnitt „P0-Ergebnis 06.12.2026“.
Kurz: Shim lädt, auch im Container (`--ld-preloads`), `steam_unlock_achievement("mp|…")` trifft `SetAchievement` in 110 ns. **`buffer_get_address` liefert ein `ptr`-Userdata, keine Zahl**; jede Wandlung wirft, `string()` zeigt die Box, nicht die Daten. Der Pufferweg aus dem Plan fällt weg. Ersatz, gemessen: Shim hält einen festen `MOMI_MP_IN=`-Slot im Environment (`putenv` einmal, dann `memcpy`), GML liest mit `environment_get_variable`. 20 KB: Senden 4 bis 9 µs, Lesen 2 µs, 65 524 B gehen, 65 525 B werden verworfen. `SetAchievement` muss `false` zurückgeben: bei `true` ruft das Spiel nach jedem Aufruf `StoreStats`. Ohne laufendes Steam (`InitFlat` → Fehler) ruft das Spiel die Builtins nie, der Kanal ist tot. 10-Minuten-Lauf: 277 000 Nachrichten à 20 KB, 0 Fehler, 59,9 fps, RSS +117 MB in der ersten Minute, dann flach, Sprung +167 MB am Ende (unerklärt, `setenv`-Fassung).
Code: `shim.c` (`env|`, `dump|`, `direct|`, `ret|`, Adresse als `<user_data 0x…>`, StoreStats-Zähler, eigener Hex-Parser statt `strtoull`), Harness 42 Fälle, glibc-Grenze 2.34, `MpLab.gml` (`mp_lab_shim_cmd`, `_probe`, `_addr`, `_env_roundtrip`).
Nicht geprüft: Toast und Overlay mit echtem Steam, RSS der `putenv`-Fassung über 10 min, Mehrthread, Windows.
Plan auf P0-Stand gebracht: `docs/PLAN-V6-NETCODE.md` Kopf, Abschnitt 1, 3 (Rückweg über Environment-Slot, Pufferweg als verworfen), 4 (Containerbefund, glibc 2.34), 5 (Voraussetzung Steam läuft), 7, 8 (Ergebnis je Punkt) und 9 bis 12.
Konsistenzdurchgang am Plan (docs: v6 plan consistency fixes): Lazy-Init auch für `putenv` des Slots; Schritt 0 als erster Schritt von P1; Windows-Env-Slot-Größengrenze (etwa 32 767 Zeichen, nicht nachgeprüft) als offenes Risiko; Diagnose „Steam nicht gestartet“ über `shim_state` statt Rückgabewert; Zeitzahlen und glibc-Angabe mit Fassung beziehungsweise Beleg versehen. `native/shim-spike/README.md` bewusst nicht angefasst (Spike-Stand, der Plan verweist darauf).

## 06.12.2026 – Version 6: Plan für den Steam-Shim im Prozess, Linux-Spike und Windows-Skelett (Zweig feat/v6-shim)

Gebaut: `docs/PLAN-V6-NETCODE.md` neu gefasst (Kanal über den eingebauten String-Weg `SetAchievement`, Lader je Betriebssystem, Proton-Labor). `native/shim-spike/`: Linux-`LD_PRELOAD`-Shim mit Loopback-Kanal, Harness und Steam-Attrappe. `native/common/`: Kanal-Kern in C11. `native/shim-windows/`: `steam_api64`-Proxy, `.def`-Generator, Einrichtungsskizze, CI-Datei (nicht aktiv). `tools/lab.sh` lädt den Shim nur mit `MISTRIA_LAB_SHIM`; `MpLab.gml` hat `mp_lab_shim_roundtrip`.
Offline geprüft: `make -C native/shim-spike test` (32 Prüfungen je Modus, 0 Fehler, 1000 Round Trips mit 20 KB, im Mittel etwa 2,5 µs nur für Shim und Speicherkopie), Host-Test des Kanals mit ASan und UBSan, `gen_def.py`-Selbsttest, Proxy und Labor-DLL bauen als PE32+ unter `-Werror`, `tools/gmlcheck.sh` grün, `bash -n tools/lab.sh`.
Windows-Depot (06.12.2026, 05:27): `download_depot 2142790 2142791 4096513097437897078` über die Steam-Konsole; Steam lief dafür kurz auf einem Xvfb-Display, weil Xwayland ohne Monitor keine Ausgänge meldet und der Steam-Client dann kein Fenster öffnet. Ablage: `~/.cache/mistria-lab/windows-depot/` (627 MB, 8 Dateien: EXE, `steam_api64.dll`, SDL3, fmod, assets.zip). Befund: Die EXE importiert `steam_api64.dll` direkt (dieselben 26 Symbole wie unter Linux, jetzt in `native/expected-imports.txt`), keine DRM-Hülle sichtbar, `version.dll` wird nicht importiert (Rückfall nur über `winmm.dll`). Echte DLL: 1054 Exporte, Hash in `install/known-originals.txt`. Proxy mit der echten Exportliste gebaut: 1055 Exporte, 1051 Forwarder, nur KERNEL32-Import, 129 KB, alle 26 EXE-Importe abgedeckt. Nie unter Windows oder Wine gelaufen.
**Im Spiel ist nichts davon gelaufen.** Das Labor war belegt, kein Spielstart, kein Wine oder Proton.
Es fehlt: Beleg, dass `buffer_get_address` einen nutzbaren Zeiger liefert (sonst bleibt nur der 1-Bit-Rückweg, der für den Netcode nicht reicht); Preload im Steam-Container und `process_vm_*` dort; echte Rufzeit der Builtins; Windows-Depot (lädt die EXE `steam_api64.dll`, DRM-Hülle, echte Exportliste); Netzteil und Relay-Anbindung; Hash-Check beim Start; `Setup-Shim.ps1` ist nie ausgeführt oder geparst; ASan und Mehrthread-Test für den Linux-Shim; EULA-Rückfrage bei NPC Studio; Signierung.

## 06.12.2026 – Version 5.2.0-beta3 (Zweig release/5.2-beta3, Basis release/5.2-beta2 plus Hotfix e6ef09d = 5.2.0-beta2.1)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh` inklusive neuer Aufruf-Prüfung, `dotnet build -c Release`, `dotnet test`: 224 Modul-, 17 Integrationstests). **Im Spiel ist nichts davon gelaufen.** Das Labor war belegt (ihr spielt gerade), also kein Spielstart, kein MMAPI, kein Upload.
Zusammengeführt (`--no-ff`, in dieser Reihenfolge): feat/realtime2, feat/chests-anywhere, feat/indicator, feat/steamfix. Konflikte nur in MODLOG.md und tests/lab/TESTS.md (beide Seiten behalten), im Code keine.

Neu für euch beide:
- Alles sofort: Tiere (Kauf, Geburt, Verkauf, Umzug, Füttern, Streicheln), Truhen in anderen Räumen, Tische und Regale, Heirat und Gesprächsende-Fakten gleichen sich ohne das alte Warten ab (bis etwa 1 s statt bis 3 s). Das Relay sendet sofort und der Joiner schickt nur geänderte Zustände.
- Truhen in allen gespeicherten Orten, auch in den Dorfhäusern; sie bleiben im Spielstand und gehen mit der Welt zum Joiner. Kollisionen, Türen und Grabstellen verhindern das Aufstellen.
- Anzeige „Partner verbunden“ unter dem Gold (Punkt und Name), abschaltbar im Co-op-Menü („Co-op“-Schalter, Einstellung `show_status`).
- Steam: Das Relay nutzt eine eigene, von Hand gebundene Steam-Schnittstelle der Spiel-Bibliothek; der Haken „Play over Steam“ startet das Relay nicht mehr neu. Der Haken bleibt aus.
- Namensschild nur noch, wenn die Maus auf der Figur der Partnerin steht (Gamepad: wenn sie das Ziel der Interaktion ist) und etwa 3 s, wenn sie in der Nähe auftaucht. Es sitzt über dem Kopf, nicht mehr dauernd.
- Fix: Die Joinerin fragt die Welt nicht noch einmal an, solange schon eine Kopie auf das Anwenden wartet oder eine Szene sie festhält (das war der Weg in doppelte Ladebilder).
- Fix: Wartende Ereignisse werden nur bei echtem Wechsel von Rolle oder Einladungscode verworfen, nicht bei jedem Schreiben der Steuerdatei.
- Fix: `ds_grid_copy` (kommt im Spiel nirgends vor) in `mp_chests_patch` durch eine Schleife ersetzt. Grund: beta2 lieferte `variable_struct_names_count`, das diese Engine nicht hat; `gmlcheck.sh` prüft jetzt auch, dass jeder aufgerufene Name im Mod, im Spiel oder in MMAPI vorkommt (`tools/gmlcalls.py`, Ausnahmen mit Begründung in `tools/gmlcalls.allow`).
- Messwerte: Jede Seite schreibt Tick- und Bildzeiten sowie das Sync-Intervall als kurzes Feld „pf“ in ihren Zustand; der Host schreibt die der Partnerin einmal je Minute ins Log („partner perf: ...“). Damit sieht man, welche Seite ruckelt.

Doku: `docs/STEAM-TEST.md` beschreibt, dass Steam das Relay als Teil des Spiels aufnimmt, wenn es sich mit der AppID des Spiels anmeldet (Relay endet mit dem Spiel; systemd startet es nach 10 s neu). Schließt man die Steam-Tür (Haken aus), beendet das Relay Steam ordentlich; per Fake getestet.

Ungeprüft:
- Alles im Spiel: das Namensschild (ob es mittig über dem Kopf sitzt, ob die Trefferfläche für die Maus passt, ob das Gamepad-Ziel stimmt), die Tier-, Truhen-, Tisch- und Heiratshaken, die HUD-Anzeige, die Messwerte im Log.
- Ob Steam das Relay nach dem Schließen der Tür wirklich nicht mehr als „im Spiel“ führt (Steam wurde hier nicht angefasst).
- Windows: `TriggerUpdate` bei vielen kleinen Paketen, Steam-Bibliothek `steam_api64.dll`.
- `gmlcalls.py` kennt nur Namen, die irgendwo im Spiel oder in MMAPI stehen. Ein Name, der dort fehlt, aber in dieser Engine existiert, wird fälschlich gemeldet (dann in die Ausnahmeliste mit Begründung); ein Name, der im Spiel steht, aber in einem anderen Aufrufkontext nicht passt, wird nicht erkannt.
- Alle früheren offenen Punkte der Abschnitte „Alles sofort“, „Anzeige Partner verbunden“, „Truhen“ unten.

## 06.12.2026 – Alles sofort (Zweig feat/realtime2, Basis release/5.2-beta2)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh`, `dotnet build -c Release`, `dotnet test`: 209 Modul-, 17 Integrationstests). **Im Spiel ist nichts davon gelaufen.** Lab-Test: `tests/lab/TESTS.md` P4.
Gleiches Muster wie beta2: ein Hook setzt nur `_st.dirty[bereich]` (`mp_hook_dirty`), der vorhandene Poll macht Diff, Senden und Abgleich; Echo-Schutz, Flatterbremse, persönliche Filter, Zeittakt als Netz unverändert.
Die Zeichen stehen in `_st.dirty` und werden mit ihm geleert (Welt-Anwenden, Neuabgleich der Joinerin, Rollenwechsel). Neue Hooks nicht in `requires_hooks`.

- Tiere: `Stable.register/deregister` je Gebäude umhüllt (Marker `__mp_register`, die Umhüllung holt der Tier-Poll nach, `mp_hook_wrap_stable`); Kauf, Geburt, Verkauf, Umzug zwischen Ställen. MMAPI-Filter `animal.heart_points` (Füttern, Streicheln; der Tier-Poll sieht danach den Trog), `ui.menu_closed` für Animal, Adoption, SellAnimals. Der Tier-Poll läuft jetzt über `mp_prog_run` (Bereich „animals“) statt nur im 60-Bilder-Takt.
- Truhen in anderen Räumen: Hook `crafting.pay_component_costs` und `ui.menu_closed` (Crafting, CraftingSequence) setzen „store“; `mp_scan_storage` prüft dann in einem Tick alle Truhen (Neuabgleich-Prüfung plus voller Diff statt einer Scheibe).
- Tische und Regale: `items.use_guard` und jede Grid-Interaktion (`object.interact`, derselbe Override wie das Bett) setzen „subs“; `mp_housing_scan_subs` umgeht dann die 15-Bilder-Drossel.
- Heirat: nach jedem angewendeten Heiratsereignis läuft der 30-Bilder-Block (Kalender öffnen, Zeremonie) im selben Tick (`_m.poll` zurückgesetzt); die Ereignisse werden vor `mp_marriage_tick` angewendet.
- Fakten, die das Spiel nativ schreibt (Gesprächsende, `t2_write_world_fact`, vom `T2R.write`-Haken nicht gesehen): `dialogue.conversation_finished` setzt „fscan“; sobald kein Scan läuft, startet `mp_prog_fact_begin` sofort. Nur teilweise sofort: die Scheiben dauern weiter 60 Bilder (bis etwa 1 s statt bis 3 s).
- Relay: jedes `LiteNetPeer.Send` ruft danach `NetManager.TriggerUpdate()` (kein Warten auf den 15-ms-Takt der Bibliothek); der Joiner sendet nur noch geänderte Zustände (`StateSendGate(Zero)` statt Doppelsendung bei zwei Watcher-Ereignissen); Joiner-Link mit `UnsyncedReceiveEvent` (Pakete gehen aus dem Empfangsthread in den Kanal, ohne auf den 10-ms-Poll zu warten).
- Lab: `mp_lab_interval` (Sync-Intervall setzen), `mp_lab_ghost_rec` (Bild-für-Bild-Aufzeichnung der Partner-Figur über eine `time_source`, nichts läuft ohne Test), `stables` in `mp_lab_probe`.
- **Übersprungen**, mit Grund:
  - Partner-Takt: bleibt 3 (Standard); der Lab-Test P4.9 vergleicht 1, 2, 3 (Glätte und Tick-Kosten), die Zahlen entscheiden.
  - remote.json pro Bild lesen: Kosten je Bild und das Risiko, dass das Zurücksetzen lokale Änderungen verschluckt (PLAN-REALTIME.md strich es schon).
  - `UnsyncedReceiveEvent` am Host: `OnPeerConnected` läuft über `PollEvents`, ein Datenpaket könnte vor der Anmeldung der Sitzung ankommen.
  - Futter in den Trog legen: Objekt-Interaktion (`par_manger.gml`, `register_interaction`), kein Haken; das Netz (bis 1 s) trägt es, danach der Hook beim Fressen.
  - Herzen, Streicheln, `has_eaten` von Tieren: werden gar nicht synchronisiert (neues Feature, nicht Latenz).
  - Anwesenheit (`mp_status.json`, 1 s hoch/1,5 s runter): die Entprellung ist Absicht, `mpbye` meldet das Gehen schon sofort.
  - Szenenereignisse (`iadv`, `iskip`, `sgo`) laufen schon je Bild; der Verlustfall ist ein Korrektheitsproblem, kein Latenzproblem.
  - `T2R.update`-Hook für nativ geschriebene Fakten: unbekannte Aufrufhäufigkeit, das Gesprächsende-Zeichen deckt den häufigsten Fall.
- Ungeprüft: ob `object.interact` auch das Abnehmen von einem Tisch durchläuft; ob `time_source_create` im Laufzeitsystem des Spiels da ist; ob die Umhüllung `Stable.register` auch bei Aufrufen aus dem Adoptionsmenü greift (sonst fängt es `ui.menu_closed` Adoption); ob `crafting.pay_component_costs` für jede Werkbank feuert; Windows: ob `TriggerUpdate` bei vielen kleinen Paketen (Schnappschuss-Stücke) CPU-Last erzeugt.

## 06.12.2026 – Anzeige „Partner verbunden“ im HUD (Zweig feat/indicator, Basis release/5.2-beta2)

Nur offline gebaut (`tools/gmlcheck.sh`: 19 Dateien ok). **Im Spiel ist nichts davon gelaufen.** Lab-Test: `tests/lab/TESTS.md` CI1 bis CI4.

- Wunsch (Host): „irgendeine Verbindungsanzeige im Spiel, damit ich weiß, dass sie verbunden ist“. Bisher nur kurze Toasts (`MpPresence.gml`) und das Namensschild über der Figur; die Statuszeile steht nur im Co-op-Reiter.
- Was: Punkt und Text unter dem Gold-Feld (`InfoHudMenu`, `bottom_backplate`, rechtsbündig, 2 px Abstand): grün + Name der Partnerin (Ersatz „Partner“); bernstein + „Reconnecting...“; grau + „Waiting for partner“ (Host ohne Gast);
  grau + „Looking for the farm...“ (Gast noch nicht verbunden). Weg bei Rolle Solo, ohne HUD, bei Szenen (`PauseStatus.CUTSCENE`) und mit abgehakter Einstellung.
- Aufhängung: Kinder des Gold-Feldes im HUD des Spiels. Damit folgen Auflösung, Skalierung, Ein- und Ausblenden und jede HUD-Sperre (`hud_should_show`: Menüs mit `hides_hud`, Mist, Tagesende) ohne eigene Prüfung. Die Knoten
  werden mit dem HUD-Menü freigegeben (Ortswechsel, Titel); wir geben nie selbst frei (Anchor.gml:1692, unbekannter Knoten stürzt ab), sondern erkennen ein totes HUD an `anchor`, Menü-Identität, `freed` und `marked_for_death` und bauen neu.
  Ausblenden über `set_alpha(0)` statt `disable`, damit nichts in die Zeichenliste kommt, solange das HUD aus ist (`enable_node` prüft den Elternknoten nicht).
- Zustand: aus dem vorhandenen Status-Poll (`mp_presence_poll`, alle 30 Bilder, Datei `mp_status.json`): `cur` (entprellt: 1 s hoch, 1,5 s runter), `lost`, Rolle. `mp_indicator_tick` liest je Bild nur diese Felder und das HUD-Menü;
  Text, Farbe und Größe werden nur bei Änderung von Art oder Name gesetzt. Kein neuer Dateizugriff.
- Farben aus dem Spiel: grün 92/201/123 (`perk_vfx.stamina_flash`, fiddle/misc.toml:545), bernstein 255/206/74 (Gold-Zuwachs, InfoHudMenu.gml:362), grau 145/121/138 (Einstellungs-Trenner, SettingsMenu.gml:94).
  Platte `spr_ui_hud_quest_toast_box`, Schrift `COMMON_LUT`, Punkt aus zwei `spr_pixel_nine_slice`-Balken (5x3 und 3x5): keine neue Grafik.
- Einstellung: Kästchenzeile „Show partner status“ im Co-op-Reiter (nur bei Rolle ungleich Solo, unter „Play over Steam“), Schlüssel `show_status` in der Mod-Konfiguration, Standard an, fehlender Schlüssel gilt als an. Gleiche Zeilenart wie die übrigen (`mt_checkbox_row`).
- Texte (`eng.toml`): `row_show_status`, `ind_partner`, `ind_lost`, `ind_wait`, `ind_look`. „Looking for the farm...“ und „Reconnecting...“ wie die vorhandenen Texte (`status_connecting`, `toast_lost`).
- Geändert: `MpPresence.gml` (Abschnitt „connection indicator“, `mp_presence_off` blendet aus), `MpBoot.gml` (ein Aufruf je Bild), `MpMenu.gml` (Konfiguration, Zeile), `eng.toml`.
- Ungeprüft: ob `bottom_backplate` mit den Kindknoten wie erwartet ausgerichtet ist (`BottomOut`, `RightIn`) und ob die Platte bei Höhe 15 (ohne Essenz) das Taschen-Symbol berührt; `text.measure()` im selben Bild nach `set_text`;
  ob `PauseStatus.CUTSCENE` auch bei Gesprächen gesetzt ist (dann wäre das Feld dort weg, gewollt wäre nur Zwischensequenz); Aussehen des Punktes und der Farben auf dem Tag-Nacht-Filter (das Feld nutzt ihn nicht); Verhalten, wenn die Relay-Datei
  ganz fehlt (der Zustand bleibt dann beim letzten Wert: nur eine veraltete, nicht eine fehlende Datei zählt als Abbruch); Item-Toasts rechts unten kollidieren nicht (anderer Rand).
- Nächster Schritt: Labor CI1 bis CI4, danach in 5.2-beta3.

## 06.12.2026 – Sofort-Sync (Zweig feat/realtime, Basis release/5.2-beta, docs/PLAN-REALTIME.md)

Nur offline gebaut und geprüft (`tools/gmlcheck.sh`, `dotnet build -c Release`, `dotnet test`). **Im Spiel ist nichts davon gelaufen.** Lab-Test: `tests/lab/TESTS.md` P3.

- Prinzip: Spiel-Hooks setzen nur ein Zeichen (`_st.dirty[bereich]`, `_st.dfacts[name]`); `mp_progress_tick` führt dieselben Polls aus wie bisher, jetzt
  auch gleich nach dem Zeichen (`MP_HOOK_PASSES` = 2 Durchläufe). Diff, Senden, Abgleich, Echo-Schutz, Flatterbremse und Filter für persönliche Fakten sind unverändert.
  Der Zeittakt bleibt als Netz. Neue Datei `mod/gml/MpHooks.gml`.
- Punkt 0: Zähler `mp_lab_probe` (Hook-Treffer `hook_*`, Ereignisse aus Hook-Läufen `ev_hook_*`, aus dem Netz `ev_net_*`, `fact_sig_mismatch`, `npc_hooks`, `wrapped`).
- Punkt 1 Quests: `QUEST_LOG.start/complete` und je `ActiveQuest.progress` umhüllt (Marker je Instanz, Spiel legt sie je Ladung neu an: Game.gml:11-45; Quests aus dem Spielstand holt der Quest-Poll nach).
- Punkt 2 Museum: MMAPI `museum.donate_item`; Ersatz: `T2R.write` mit Präfix `museum_donated_` (Museum.gml:108).
- Punkt 3 Fakten: `T2R.write` umhüllt, Namen merken, Schnellweg liest nur diese Namen (`mp_prog_fact_fast`), der gescheibte Scan bleibt; vom Schnellweg gesendete Namen sind für den laufenden Scan „berührt“.
- Punkt 4 NPC: MMAPI-Filter `npc.heart_points` (nicht Ereignis, wie der Plan meinte) und Ereignis `npc.gift_received`; fehlt einer, läuft nur der NPC-Poll alle 15 Bilder.
- Punkt 5 Relay: `OutFileWatcher` (FileSystemWatcher auf `out.json`, wartet auf ein Signal, Zeitgrenze 100 ms; 50 ms bei Steam-Gegenstelle oder ohne Beobachter). Gelesen wird nach jedem Warten, Signal oder nicht.
- Punkt 6 (nur neue Ereignisse über das Netz) **übersprungen**: ihr spielt im LAN, der Plan hält es für Mittel-Risiko und beide Relays müssten gleichzeitig getauscht werden.
- Punkt 7 Heim: `DECOR.apply_wallpaper/apply_flooring/apply_house_upgrade` umhüllt; Hoferweiterung, Hausgröße, Obergeschoss, Fassade über Vergleich der vier Werte je Tick.
- Punkt 8 Boxen und Siegel: `ui.menu_closed` (Storage: Boxen, Museum, Siegel; QuestLog/Inbox: Quests).
- Nicht in `requires_hooks` aufgenommen: fehlt ein Seam im MOMI, soll die Mod trotzdem laden (der Zeittakt trägt dann).

## 06.12.2026 – Truhen in Dorfhäusern (Zweig feat/chests-anywhere, nur offline gebaut)

Wunsch: Truhen auch in den Häusern der Dorfbewohner, z. B. beim Zimmermann (`landens_house_f1`, `landens_house_f2`). Das Spiel speichert diese Orte nicht; also hält der Mod die Truhen selbst.
Im Spiel nichts gelaufen; Tests CA13 bis CA22 in tests/lab/TESTS.md, alle offen.

### Änderung
- `MP_CHESTS_NPC_INTERIORS = true`. Die Orte werden NICHT mehr serialisierbar gemacht (`mp_chests_patch` setzt `serializable` nicht mehr); sie bekommen nur die Truhen-Erlaubnis. Der Mod führt sie in `global.mp_ich_locs`.
- Ablage: der Sidecar des Mods je Spielstand (`mmapi_modsave`, Schlüssel `ichests`, wie `bonds`): je Ort die Einträge `{obj, invs}`, das ist genau das, was `create_grid_object_serialization_data` für `fspawn` liefert
  (Objekt, Zelle, Drehung, volle Belegung). Geschrieben bei jedem Speichern des Spiels (Hauptpfad `mt_modsave_data(true)`). Ohne Mod bleibt die Datei unberührt, die Truhen kommen mit dem Mod zurück.
- Der Sidecar eilt dem Spielstand nie voraus: der Rollenwechsel schreibt `mt_modsave_data(false)`, also den Stand der letzten Speicherung. Grund: nach einem Absturz mit älterem Spielstand kämen die Truhen samt Inhalt sonst doppelt.
  Nicht umgesetzt: „bei jeder Truhenänderung schreiben“ (siehe oben); die Änderung steht im Speicher und im Abgleich, in der Datei erst beim Speichern.
- Wiederherstellen: `mp_ich_tick` (jedes Bild, billig solange nichts wartet). Ein Ort wird gefüllt, sobald sein Gitter steht: ein Ort, in dem der Spieler nicht ist, sofort; der Ort des Spielers erst nach dem Raumstart
  (`node_counter > 0`), sonst bekäme der Knoten keinen Renderer. Eingesetzt über `grid.load_objects` (wie `fspawn`), mit `global.mp_chests_apply`, damit der Wächter nicht urteilt.
  Ein Gitter, das schon gefüllt wurde, wird nicht noch einmal gefüllt (`mp_ich_into` merkt das Gitterobjekt); ein neu gebautes Gitter (Laden) bekommt die Einträge erneut. Eine besetzte Zelle mit gleichem Objekt wird nicht doppelt belegt.
  Was nicht einsetzbar war (Zelle belegt, Objekt unbekannt), bleibt in `mp_ich_keep` und wird weiter mitgespeichert.
- Mehrspieler: `fspawn`/`gone`/`cslot` mit `loc` liefen schon für jedes Gitter außer dem Dungeon; der Host speichert über seinen Sidecar. Neu: Abschnitt `ichests` im Welt-Abbild (`mp_ich_snapshot_build/apply`): die Beitretende räumt
  die Haustruhen ab (Inhalt vorher geleert) und setzt die des Hosts ein, wie bei den gespeicherten Orten.
- Hilfsfunktion für das Labor: `mp_lab_ichests` (stehende, wartende, behaltene, gespeicherte Truhen je Haus).
- Doku: ANLEITUNG.md Abschnitt 8.

### Nicht geprüft
- Ob `save.game_loaded` (Lade-Funktion des Sidecars) vor oder nach dem Aufbau der Gitter läuft. Der Entwurf gilt für beide Fälle (Gitterobjekt-Merker); gefüllt wird erst, wenn ein Spieler da ist.
- Dass `GRIDS[i]` der NPC-Häuser vor dem ersten Betreten stehen (Annahme aus `LoadGame`: ein Gitter je Ort). Dass `load_objects` in ein Gitter, das nicht der Raum ist, Knoten und `STORAGE_NODES` richtig anlegt (`write_furniture_to_location`),
  und dass beim Betreten (`initialize_on_room_start`) der Renderer entsteht.
- Dass `mp_grid_rebase` nach dem Einsetzen im Raum des Spielers verhindert, dass der Abgleich die Truhe an den Partner schickt (sie kommt über den Sidecar des Partners ohnehin; ein doppeltes `fspawn` wird vom Empfänger abgelehnt, die Zelle ist belegt).
- Dass der Sidecar mit Truhen groß wird: je Truhe das Objekt und alle Plätze, etwa so groß wie ein `fspawn`-Ereignis; bei sehr vielen Truhen unbelegt.
- Dass `create_grid_object_serialization_data` für alle Truhenarten (auch bemalte, Variante) in Haus-Gittern ohne Fehler läuft; Fehler werden pro Truhe im Log gemeldet und die Truhe fehlt dann im Sidecar.
- Mehrere Spielstände derselben Farm teilen den Sidecar: lädt man einen älteren Stand, kommen die Truhen vom letzten Speichern (der Spielstand mit Truhe auf einer inzwischen entfernten Zelle: Eintrag bleibt als `keep`).

### Nachprüfung (Datenverlust)
- Neues Spiel nach einem geladenen Spielstand: das Neue Spiel läuft ohne Laden, `mp_ich_*` hielt die Truhen des vorigen Spielstands und hätte sie in die neuen Häuser und in dessen Sidecar geschrieben.
  Jetzt merkt `mp_ich_load` die Spielstand-Kennung (`Game.unique_identifier`, `Game.gml:283` setzt sie vor `load_game`/`new_game`); weicht sie ab, wird der Zustand vergessen (`mp_ich_check_save`).
- Räume, die der Lauf nicht kennt (nicht mehr geeignet, Spielstand vor dem Patch): ihre Einträge blieben nur im Speicher und fielen beim nächsten Speichern aus dem Sidecar; `mp_ich_records` reicht sie jetzt unverändert durch.
- Ein beschädigter Sidecar-Eintrag konnte in `mp_ich_put` werfen, jedes Bild neu, und den Rest des Bildhakens abschneiden; `mp_ich_put` und die Schleife in `mp_ich_tick` fangen das jetzt ab (der Eintrag bleibt für den nächsten Speicherstand erhalten).

## 06.12.2026 – Truhen überall (Zweig feat/chests-anywhere, auf release/5.2-beta, nur offline gebaut)

Wunsch: Truhen dürfen überall im Spiel stehen, nur nicht auf Kollisionsflächen (Bäume, Häuser) und nicht drinnen in Häusern, damit man eine Kiste z. B. beim Zimmermann abstellen kann.
Plan: docs/PLAN-CHESTS-ANYWHERE.md (Stand der Umsetzung am Ende). Im Spiel nichts gelaufen; Tests CA1 bis CA12 in tests/lab/TESTS.md, alle noch offen.

### Änderung
- Neu `mod/gml/MpChests.gml`: erkennt die Lager-Truhen (ohne Versandkiste, Abgabekiste, Stall-, Drachen-, Mimic-, Festtruhe, Kühlschränke, Eiskisten), hängt jeden gespeicherten Ort (nicht Dungeon,
  Siegel- und Geheimorte) an ihre `placeable_locations` und setzt die Regel (`rule_grid`) dauerhaft auf `None`. In den alten Orten (Farm, Häuser, Gewächshäuser, Museum) prüft der Wächter die alte Regel selbst
  (gleicher Aufruf wie das Spiel). Grund: das Raster gibt es nur einmal je Truhe, das Spiel wendet es aber auf das Gitter an, in das geschrieben wird (Laden, Welt-Abbild, Truhen des Partners), nicht auf den Raum des Spielers;
  eine dem Raum folgende Regel hätte Truhen in neuen Orten beim Laden verworfen, solange man auf der Farm steht.
- Neuer Hook `furniture.place_guard` (`requires_hooks` im Manifest): in den neuen Orten Veto, wenn eine Zelle des Fußabdrucks `node_collideable` ist, `NpcFarm`, `DigSite`, `DigSiteSpecial` oder `Unbreakable`
  trägt, oder der Fußabdruck mit 3 Zellen Rand eine Tür, einen Ortswechsel oder eine Leiter berührt. Toast „Can't put a chest here.“ (neuer Text `chest_blocked`).
- Mehrspieler: Truhen der anderen kommen über `fspawn` und werden nicht nach den lokalen Regeln beurteilt (`global.mp_chests_apply`); Abgleich von Ort und Inhalt lief schon für jeden Ort (`loc`, `di`, `mp_scan_storage`).
- Solo: gleiche Funktion (der Bildtakt läuft auch ohne Rolle).
- NPC-Häuser: Konstante `MP_CHESTS_NPC_INTERIORS`; seit dem Abschnitt „Truhen in Dorfhäusern“ `true` und über den Sidecar gelöst (das Speicherbar-Machen ist entfallen).

### Abweichung vom Auftragstext
- Der Auftrag las „innerhalb von NPC-Häusern über eine Konstante“; der Nutzerwunsch lautet „außer drinnen in Häusern“. Standard ist deshalb `false`, die Konstante kippt es mit einer Zeile.

### Nicht geprüft
- Dass `requires_hooks` mit `furniture.place_guard` vom Installer angenommen wird; dass ein Veto die Truhe nicht verbraucht; dass `collision_rectangle` mit einer Objektliste bei „nichts“ `undefined` liefert.
- Dass der Bildtakt früh genug läuft (die erste Truhe nach dem Laden), und dass die Orte der Spielwelt beim ersten Bild schon stehen.
- Ob `node_collideable` für Bäume, Mauern und Wasser in den neuen Orten gesetzt ist; ob Brücken, Stege und Engstellen zugestellt werden können; ob NPC-Wege dadurch hängen.
- Die Vorschau bleibt über Hindernissen grün, auch auf der Farm und in den Häusern (die Regel steht auf `None`; beim Klick Veto mit Toast, dort mit der alten Regel).
- Festival-Umbauten (Tische, Zelte) auf den Plätzen von Truhen; Prioritätsobjekte (`reset_every_night`), die in eine Truhen-Zelle zurückkehren.
- Gebaute Truhen ohne den Mod: lädt der Spielstand sie in einem Ort, der dort sonst nichts Platzierbares kennt, und was geschieht beim Aufnehmen.
- Kochen und Bauen zahlen aus Truhen aller Orte: mehr Truhen heißt mehr Zutaten in Reichweite (Balance).
- Speicher-Größe und Ladezeit mit der Konstante `true`.

## 06.12.2026 – Version 5.2.0-beta1 (Zweig release/5.2-beta, Live-Test von euch beiden)

Alles Brauchbare aus den acht Zweigen auf Stand 5.1.2, in dieser Reihenfolge: feat/smooth, presence, joinflow, questscene, housing,
marry, winsetup, steam. Alle 5.1.2-Fixes sind drin (Absturzschutz, Absturzbericht, relay.log). Gebaut und geprüft nur offline:
`tools/gmlcheck.sh` (Syntax), `dotnet test` (202 Modul-, 17 Integrationstests). **Im Spiel ist von den neuen Teilen nichts gelaufen.**

### Neu für euch
- Läuft ruhiger: kein Ruckeln mehr alle paar Sekunden.
- Die andere ist eine Person: Namensschild über ihr, Meldungen „joined your farm“, „left the farm“, „Lost connection“, „Back with ...“,
  am Tagesende „<Name> went to bed.“. Zurück zum Titel fragt der Host „Close the farm?“; die Gästin bekommt „<Name> closed the farm.“.
- Beitritt und jeder Morgen laufen hinter dem Ladebild („Joining ...'s farm...“, „Waking up...“), nicht mehr sichtbar.
- Story-Szenen in Quest-Bereichen warten, bis die andere da ist.
- Haus: Hoferweiterung, Obergeschoss, neue Fassade, Tapete, Boden, Teppiche und Dinge auf Tischen erscheinen auch bei der anderen;
  das Rezept kommt als Schriftrolle zur anderen.
- Heirat zwischen euch beiden: Ask Out, Antrag mit Ring, Hochzeit mit Abblenden und Kuss, Gruß am Morgen, kleines Tagesgeschenk. Nur wenn ihr es selbst anstoßt.
- Das Spiel meldet, wenn eure Mod-Stände nicht zusammenpassen (Feld `mver` in out.json; `mv` bleibt der Heirats-Zähler).
- Setup.bat / Uninstall.bat im Paket (richtet alles per Doppelklick ein). Das Paket hat zusätzlich `mt-relay-mit-Fenster.exe`: dasselbe Programm mit sichtbarem Fenster, zum Zusehen.
- Steam als zweiter Weg (Häkchen „Play over Steam“ im Co-op-Menü) ist eingebaut, aber **aus**. Wer es nicht anhakt, merkt nichts:
  Adresse, Port und Code laufen wie in 5.1.2 (gemerkte Adresse bleibt gültig). Nur nutzen, wenn ihr es bewusst testen wollt.

### Nicht geprüft (alles, siehe die Abschnitte der Zweige unten und tests/lab/TESTS.md)
- Heirat (Hochzeit, Musik, Kuss, Ring), Haus (Fassade, Teppiche, Tische), Ladebild-Beitritt, Szenen-Warten, Namensschild: nie im Spiel gelaufen.
- Setup.bat lief noch nie auf einem echten Windows. Für ein Update gilt der manuelle Weg in LIES-MICH.txt.
- Steam: nie mit echtem Steam getestet. Gemeinsam: Ladebild-Beitritt und Hochzeit zugleich (eine Prüfung ist eingebaut, nicht erprobt).
- Beim Zusammenführen gefunden und behoben: `mv` in out.json hieß zweimal (Heirats-Zähler und Mod-Version) und hätte dauerhaft die Versionswarnung gezeigt; die Version heißt jetzt `mver`.

### Worauf ihr achten sollt
- Vorher die Spielstände kopieren (%LOCALAPPDATA%\FieldsOfMistria\saves). Zurück auf 5.1.2: altes Paket wieder einspielen.
- Erscheint „Your co-op mod doesn't match“: einer hat noch den alten Stand. Beide `VERSION.txt` müssen „Mod 5.2.0-beta1“ zeigen.
- Schwarzbild, das nicht weggeht (Beitritt, Morgen, Hochzeit), oder ein Hänger beim Tagesende: Zeitpunkt aufschreiben, `relay.log` und den Absturzbericht (`momi_mp\crash_reports`) aufheben.
- Ruckelt es noch alle 3 Sekunden, oder wird es schlimmer: melden, mit Uhrzeit.

## 06.12.2026 – Ruckler alle 3 s (Zweig feat/smooth, auf release/5.1.2)

### Befund aus dem Code (Labor-Messung P1: Tick im Mittel 4 bis 5 ms, aber alle 3 s ein Tick von 20 bis 25 ms)
- `mp_prog_fact_poll` (alle 180 Bilder): `T2R.read_world()` (nativ plus ein GML-Parse je Fakt), dann je Fakt Namenstest, `mp_prog_sig`, zwei Struct-Schreibzugriffe,
  danach Vergleich und Löschprüfung, alles im selben Tick. Kosten wachsen mit der Zahl der Weltfakten (Tausende), das ist der Ausreißer. Nicht allein gemessen, nur aus Code und Takt geschlossen.
- Die 7 Abfragen (Quests, Kisten, Museum, Siegel, Dorfbewohner, Tiere, Haus) liefen alle im selben Tick (alle 60 Bilder); `mp_prog_npc_poll` (`NpcId.LEN` mal `json_stringify`) und
  `mp_prog_animal_poll` sind davon die größten. `mp_scan_storage` (alle 30 Bilder, alle Truhen der Welt mit `serialize` plus `json_stringify` je Platz) erklärt `mp_tick` max 5 bis 7 ms.
  Alle 30 Bilder liest außerdem `mt_unfocus_tick` die Statusdatei (`mp_partner_connected`), auf einem Tick-Bild.
- Pro Tick gleichbleibend (kein Ausreißer, nicht angefasst): `write_state` (JSON plus Datei schreiben), `read_state` (Datei lesen plus Parse), `mp_scan_grid`, `mp_scan_items`, `mp_scan_animals`, `mp_world_tick` (file_exists).

### Änderung
- Faktenabfrage in Scheiben (MpProgress.gml): `mp_prog_fact_begin` holt die Fakten einmal (`t2_read_world` roh, Rückfall `T2R.read_world`), `mp_prog_fact_step` parst, vergleicht und sendet
  eine Scheibe je Tick (Ziel: ein Durchgang in 60 Bildern, danach eine Löschprüfung der verschwundenen Namen, ebenfalls in Scheiben). Gleiche Ereignisse `p_fc`, gleiche Basislinie;
  Fakten, die während eines Durchgangs als Ereignis ankommen, lässt der Durchgang aus („touched“), damit nichts zurückgeschickt wird. Welt-Kopie und Pause der Joinerin verwerfen den Durchgang.
- Die 7 Abfragen laufen je auf einem eigenen Tick (Siebtel der Periode, `mp_prog_poll_due`); Periode und Reihenfolge unverändert.
- `mp_scan_storage`: jede Truhe weiter einmal je 30 Bilder, aber eine Scheibe der Liste je Tick; Neuaufbau der Liste weiter nur einmal je Periode.
- Statusdatei-Lesen (`partner_up`) auf Bildphase 7 statt 0 (nie mit dem Tick im selben Bild, solange das Intervall kein Teiler von 7 ist).
- Labor: `mp_lab_session` gibt unter `perf.job_us` den Höchstwert je Job zurück (`mp_job_done`, `mp_timed`), Test P2 in tests/lab/TESTS.md.
- Spätere Erkennung: ein geänderter Fakt wird nach bis zu 3 s plus etwa 1 s gesendet (vorher 3 s).

## 06.12.2026 – Version 5.1.2 (Zweig release/5.1.2)

### Was sich für die Spielerinnen ändert
- Weniger Abstürze und Hänger (feat/hardening, 7 Fixes): Welt-Kopie während des Laufens, im Stall oder Gebäude und bei
  fehlendem Gitter stürzt nicht mehr ab; offene Abgabekiste oder Lager schließt sich, wenn der Partner sie wegnimmt;
  Rollenwechsel im Bett lässt sie aufstehen; ein beendetes oder abgestürztes Spiel des Partners hält Tagesende, Bett
  und Uhr nicht mehr fest.
- Absturzberichte: stürzt das Spiel ab, schickt das Verbindungsprogramm den Bericht von allein an den Partner-PC
  (feat/crashreport; begrenzt und abgesichert, geht beim nächsten Verbinden raus).
- Verbindungsprogramm schreibt `relay.log` in `momi_mp` (feat/relaylog; rollt bei 1 MB, mit Start, Ende, Absturz).
- Merge ohne Konflikte; Program.cs trägt beides (Absturz-Handler und Log-Datei, `crash` an Host und Client).
- Versionsnummer in `mod/manifest.json` und `MpBoot.gml` (`mmapi_mod_declare`) jetzt 5.1.2.

### Vor dem Ausliefern im Labor (alle noch offen)
1. H1–H5 aus tests/lab/TESTS.md („Härtung“, feat/hardening).
2. Absturzbericht-Tests (im Labor, nur mit Scratch-Ordner und Scratch-Ports): Bericht der Joinerin kommt beim Host an und
   umgekehrt; Bericht bleibt bei getrenntem Partner liegen und geht beim Verbinden raus; kaputte crash_last.txt
   schluckt keinen Bericht; Begrenzung (nicht mehr als einer je Minute angenommen). In tests/lab/TESTS.md fehlt dafür
   noch ein Abschnitt; Unit- und Integrationstests: relay/MistriaTogether.Relay.Tests/CrashReportTests.cs.
3. N1–N6 (Eingebaut, Welle 1), noch nie im Labor gelaufen.
4. Danach: tools/deploy.sh --prod, tools/package.sh upload, VERSION.txt vergleichen lassen.

## 05.12.2026

### Auftrag
- Nutzer: „Full features multiplayer mit eigenem savegame für mich und meine freundin“. Volle Freigabe, selbständig
  bis zum Ergebnis. Nur privat, nichts hochladen.

### Spiel
- Fields of Mistria, Steam 2142790, Build 25915137, nativer Linux-Build:
  `~/.local/share/Steam/steamapps/common/Fields of Mistria/` mit `FieldsOfMistria` (ELF, Rust-Engine mit
  eingebettetem GML-Interpreter), `assets.zip` (635 MB: gml/, fiddle/ TOML, mist_scripts/, t2/, animations/ …),
  SDL3, FMOD. Kein GameMaker-`data.win` mehr.
- `um scan` erkennt die Engine nicht („Unknown native engine“) – falscher Weg, ignorieren.
- Nachschlagekopie der Spiel-Skripte (nicht im Projekt, nicht weitergeben): `~/.cache/mistria-ref/build-25915137/assets`
  (gml 6,3 MB, fiddle 3,8 MB, mist_scripts 2,5 MB, data_files 3,9 MB). Entpackt aus assets.zip; Ordner danach
  `chmod -R u+rwX`, sonst fehlen Rechte.
- Spielstände (nativ): `$XDG_DATA_HOME/FieldsOfMistria/saves` (sonst `~/.local/share/FieldsOfMistria/saves`); daneben
  `log.txt`, `settings.json`, `momi_mp/` (Relay-Dateiaustausch), `mod_data/<MMAPI-Modname>`. Relay-Pfad nativ passt
  (`LocalApplicationData/FieldsOfMistria`), `--dir` nur im Labor nötig.
- Sicherungen vor dem ersten Mod-Start: `backups/saves-20261205-1941` (nur `steam_autocloud.vdf`, nie gespielt),
  `backups/settings.json`, Original-`assets.zip` unter `~/.cache/mistria-ref/orig-25915137/` und `assets.bak.zip` im Spielordner.

### Ausgangsstand 4.2 (Mod „Multiplayer“, Manifest 0.3.4, MOMI ≥ 0.14.0)
- Entpackt: `upstream/mod-4.2/Multiplayer - Publish/` (gml/Mp*.gml, obj_mp_ghost.gml, fiddle/…/eng.toml).
- Hooks: ui.menu_opened, ui.menu_closed, local.missing.
- Relay: `upstream/relay` (C#/.NET 10, LiteNetLib UDP, Dateiaustausch mit dem Spiel über den Config-Ordner der Mods).
  Relay-Pfadsuche kennt Linux nicht → `--dir` setzen.
- Bekannte Fehler (Stand 25.11.2026): Truhen-Desync (Gegenstände doppelt/weg), Nicht-Host hängt beim
  neuen Tag, UI verschwindet beim neuen Tag für Nicht-Host, Absturz beim neuen Tag, vom Nicht-Host fallen
  gelassene Gegenstände unsichtbar, gepflanzte/geerntete Pflanzen von Spieler 2 nicht beim Host.
- Linux/Proton-Nutzer (Aug 2026): Relay unter Proton findet das Spiel nicht (getrennte Präfixe). Autor: Ordner
  über seinen Mod „MMAPI Mod Configs“ anzeigen lassen.

### MOMI v0.18.0 nativ unter Linux
- CLI `~/.local/opt/momi/v0.18.0/ModsOfMistriaInstaller-cli-linux` findet das Spiel selbst und installiert SOFORT –
  auch bei `--help` (schreibt `assets.zip` neu). Nur bewusst starten, Ausgabe in Datei, nicht in `head` pipen.
- Erfolgsmarken: `compile gate: OK`, `compile pass: N file(s) OK (momi-gml-check)`, `1 mod(s) installed`,
  `Completed. Press any key to exit.` Danach Ausnahme aus `Console.ReadKey` (stdin umgeleitet, Exit 134) – harmlos.
- Warnungen zu Funktionsnamen ohne Präfix `Multiplayer_` sind nur Warnungen.
- `tools/deploy.sh [checkout]`: rsync `mod/` → `~/mistria-mods/Multiplayer`, MOMI, prüft die Marken.
  Laufende Spiele vorher beenden (assets.zip wird überschrieben).

### Testlabor (`tools/lab.sh`)
- Xvfb geht nicht (sdl-backend window.rs:105). `gamescope --backend headless -W 1920 -H 1080` mit echter GPU geht,
  je Instanz eigenes `XDG_DATA_HOME` unter `~/.cache/mistria-lab/{a,b}`, eigenes X-DISPLAY und Wayland-Socket.
- Screenshot: `GAMESCOPE_WAYLAND_DISPLAY=<socket> gamescopectl screenshot` (ImageMagick `import -window` hängt).
- Eingabe: xdotool auf dem DISPLAY der Instanz, volle Koordinaten 1920x1080.
- Klickkarte: Titel „New Game“ (960,402); Namensstift (912,600); „Start Game“ (1748,1022). `e` = weiter/bestätigen;
  Escape in Zwischensequenz → „Skip cutscene“, `e` = Ja. Escape öffnet das Journal (genau einmal drücken):
  Einstellungs-Zahnrad (1756,912), Eintrag Multiplayer (446,826) im Spiel bzw. (446,918) im Titel, Zeile Mode (1290,678)
  schaltet Off → Host → Join. Laufen: xdotool keydown/keyup w/a/s/d.
- Root-Befehle ohne Passwort: `/etc/sudoers.d/99-<konto>-nopasswd` (Wunsch des Nutzers 05.12.2026).

### Stufe 0 bestätigt (05.12.2026, Mod 4.2 unverändert)
- Labor a = Host (Ari, Mistgrove Farm), b = Join (Mia), Relays host/join über 127.0.0.1:7777.
- Snapshot überträgt (Frühling 1: `world_snapshot.json` 1 743 401 B, `world_farm_terrain.bin` 113 712 B), beide sehen
  den Geist des anderen, Bewegung und Uhrzeit synchron (10:30 auf beiden).

### Entscheidungen (final)
- Nutzer = Host; der Host-Spielstand ist die gemeinsame Welt. Freundin tritt mit eigener Figur bei (eigenes Inventar,
  Fertigkeiten, Werkzeuge). Geld: eine gemeinsame Kasse, Host maßgeblich. Beziehungen geteilt, ein Ehepartner je
  Spielstand. Mine bleibt je Spieler. Verbindung: LAN oder Internet nur per VPN (Tailscale/WireGuard), keine
  Portweiterleitung.
- Vertrag zwischen den Zweigen: `join_code` in `mp_control.json` → Relay-Schlüssel `momi-mp/<code>`; `player_id` =
  zufällige 16-hex `client_id` in `momi_mp/client_id.txt`, Name separat; Relay reicht unbekannte Ereignisse durch
  (Fortschritt mit Präfix `p_`); Fortschritt in `mod/gml/MpProgress.gml`, Hooks mit `// MP_PROGRESS_HOOK`.

### Welle 1 zusammengeführt (Mod 5.0.0, Relay gehärtet)
- Zweige relay/core/progress/docs in main. Relay: 100 Unit- + 14 Integrationstests grün; Fable-Limit bis 08.12.,
  Relay-Fixes daher auf Opus.
- Labortests per MMAPI-Debug-Agent: `tools/lab-up.sh` (Start, Continue, Rollen mit Prüfung, Relays),
  `tools/mmapi.py <a|b> <fn|pfad> [args]` ruft `mp_lab_*` (mod/gml/MpLab.gml, nur mit `debug_enabled` in
  `mod_data/mmapi/mmapi.json`, das schreibt nur lab.sh) oder `global.__ari.modify_gold` u. Ä. auf.
- Spielkonsole im Labor: Start mit `--debug-tools=true`, F2. Nützlich: `add_item <name> [n]`, `clock jump <h> <m>`,
  `fulfill_requirement sleep` (Tag 1 sperrt Schlafen), `dungeon enter`. Mit Konsole liegt „Multiplayer“ in den
  Einstellungen tiefer (y 918 statt 826).
- `tools/gmlcheck.sh`: MOMIs eigener GML-Prüfer (`~/.net/ModsOfMistriaInstaller-cli-linux/*/momi-gml-check`), nur
  Syntax. `tools/deploy.sh` ruft ihn vor MOMI auf.

### Im Labor gefundene und behobene Fehler (05.12.2026)
- Fortschritt rief `mp_inventory_sig`, Core hatte sie umbenannt → wiederhergestellt.
- Joinerin nach Welt-Übernahme in Wand teleportiert (Prüfung kannte nur Objekte) → `node_collideable` mitprüfen.
- Relay: veraltete `out.json` band falsche ID / alter Host-Geist → Relay-Fixes 5–7.
- Joinerin ohne Welt, wenn der Host erst später hostet (Relay wartet nur 20 s) → Joinerin fragt alle 20 s nach.
- Gegenstand doppelt, wenn beide denselben Stapel aufheben → Host behält ihn, Joinerin gibt zurück (auch Münzen).
- Absturz der Joinerin (T2r.gml:54), wenn ihr Tag in der Mine wechselt → Mine gilt als beschäftigt, Mine wird nicht
  synchronisiert, Geist dort ausgeblendet.
- Hacke wirkt nur auf Erde/Boden (`can_hoe_node`), nicht auf Gras; Säen braucht `remove_item_at` im Blackboard;
  Gießen nur auf geraden Zellen (16-px-Kacheln).

### Im Labor bestätigt
- Bett-Hinweis Joinerin; Host schläft → beide neuer Tag, Autosave Joinerin; beide um 2:00 ohnmächtig → gleicher Tag.
- Hacken/Säen/Gießen/Wachstum beide Richtungen; Truhe gleichzeitig verschiedene Plätze; Gold; Herzpunkte;
  Join-Code im Auto-Modus (falscher Code abgewiesen); Mine getrennt.
- Nicht im Labor: Quests, Museum, Siegel, Ansehen, Tiere, Festivals (nur dokumentiert), Windows, echtes LAN, VPN,
  Gegenstände über Nacht am Boden.

### Paket für den zweiten PC
- `tools/package.sh` → `dist/Multiplayer` (Mod) + `dist/relay-windows/mt-relay.exe`, `dist/relay-linux/mt-relay`
  (eigenständig, ohne .NET, je ~37 MB) + ANLEITUNG.md. dist/ ist nicht im Git.

### Abend 05.12.2026: Freigabe und Labortrennung
- Freigegeben für den Abend: Mod-Stand 42b507f (Paket auf Proton Drive „Mistria-Multiplayer-Windows“, gleicher Stand im
  echten Spiel). Nicht mehr ändern, bis der Nutzer es freigibt.
- Labor getrennt: eigene Spielkopie unter `~/.cache/mistria-lab/home` (`tools/deploy.sh` ohne `--prod` installiert nur
  dorthin, MOMI läuft mit HOME=Laborordner und prüft „Guessed Location“), Labor-Relays auf Port 7778.
- Laborspiele meldeten sich bei Steam als laufendes Spiel und blockierten den echten Start. Das Spiel setzt seine AppID
  selbst (Rust-steamworks), `SteamAppId` wegzulassen reicht nicht (gameprocess_log: „adding PID … as a tracked process“).
  Lösung (05.12.2026): `lab.sh` startet das Laborspiel mit HOME=~/.cache/mistria-lab/home (dort kein ~/.steam) →
  „Failed to initialize Steam“, das Spiel läuft trotzdem, Steam führt es nicht. `MISTRIA_LAB_STEAM=1` schaltet das ab.
- Relay des Hosts startet automatisch: Benutzerdienst `mistria-relay` (`~/.local/opt/mistria-relay/MistriaTogether.Relay`, auto).
- Labortests: „Beide schlafen“ und „Versandkiste zahlt einmal“ bestanden (Gold 50 → 60 bei beiden); 36 offen.
- Labor-Hinweise: Frühling 7 Nacht Haustier-Traum bei beiden (Auswahl mit gehaltenem Klick 547,347, dann `e`; sie
  bekommt evtl. ein zweites Haustier, ungeprüft); Frühling 8 Haustier-Szene und Tutorial (Next 960,896 dann 1120,896);
  `lab-up.sh`-`e` kann den Bett-Dialog öffnen (Escape); Uhr der Joinerin steht während der Schlaf-Szenen des Hosts,
  `zz` wird erst mit dem Tagesende-Bild wahr; `shipping_bins()` meldet 9 Kisten; `mp_lab_farm` stellt beide an die Haustür.
- In Arbeit (nicht im Spiel): Zweig feat/bed (eigenes Bett, Doppelbett, Schlafen abbrechen), feat/romance (Geschenk,
  Kuss), Steam-Mehrspieler-Studie.

### Pause 05.12.2026 (Neustart des PCs) – so geht es weiter
1. Labor erst wieder starten, wenn der Nutzer nicht spielt (Laborspiele blockieren Steam). Vorher prüfen, ob das
   Spiel ohne `SteamAppId` startet (dann blockiert das Labor Steam nicht mehr).
2. Labortests fortsetzen: tests/lab/TESTS.md ab „Gegenstände über Nacht“ (2 von 38 bestanden). Mit `tools/lab-up.sh`,
   Agent auf Opus (Fable-Limit bis 08.12.2026).
3. Zweige zusammenführen und im Labor testen: feat/bed (Worktree ~/.cache/mistria-wt/bed: eigenes Bett, Doppelbett,
   Schlafen abbrechen) und feat/romance (Worktree ~/.cache/mistria-wt/romance: Geschenk und Kuss, Version 5.1.0).
4. Nächste Version: Mode merken (Host/Join nach Spielstart nicht neu setzen), Steam-Mehrspieler nach Studie planen.
5. Erst nach bestandenen Tests: `tools/deploy.sh --prod`, `tools/package.sh upload`, VERSION.txt vergleichen lassen.

### Labortests Runde 2 (05.12.2026 abends, ohne Steam)
- Bestanden: Beide schlafen, Versandkiste zahlt einmal, Gegenstände über Nacht (nach Fix), Story T1–T4, T6 bis Schritt 8.
- Fix 02bd1a0: Bodenliste des aktuellen Raums der Joinerin wurde jeden Morgen geleert. Ursache: ihr Morgen-Speichern lief
  vor dem Wiederbetreten des Raums; das Speichern leert die Bodenliste des aktuellen Raums (erwartet die Gegenstände als
  Objekte im Raum). Lösung: lokale Kopien zuerst weg, Liste über das Speichern behalten. Im Labor erneut bestanden.
- Fix 6768e96: angenommener Brett-Auftrag blieb beim anderen am Anschlagbrett (Neustart der Quest möglich) → beim
  Quest-Start entfernen wie Mist.gml:487-490. Syntax ok, noch nicht im Labor erneut getestet.
- Offen: Anschlagbretter würfeln je Spielstand eigene Aufträge (Host water_chestnuts, Joinerin berries_gold); Story T6
  braucht zwei `quest progress` (Kiste erst in Etappe 1); 29 Tests offen (Museum, Tiere, Dorf, Farm, Sitzung).
- Labor-Hinweise: Wurf vom Bett nach Osten landet in der Haus-Truhe; Konsolenbefehle 3 s Abstand (sonst bleibt F2 offen);
  Escape zum Überspringen von `mist run` kann verschluckt werden (mp_lab_story prüfen, wiederholen, dann `e`).
  Hilfsskripte des Testagenten in ~/.cache/mistria-lab: m.sh, wz.sh, nextday.sh, shots.sh.

### Partnerin als Person (Zweig feat/presence, 05.12.2026, nur offline gebaut)
- Was: Namensschild über der Partnerin (am selben Ort, nicht in Szenen), Meldungen „joined your farm“ / „left the farm“ /
  „Lost connection … Reconnecting...“ / „Back with …“ über die Meldungsleiste des Spiels, Tagesende „Waiting for <Name>...“
  plus „<Name> went to bed.“, sauberes Beenden: Host fragt „Close the farm?“, Gast bekommt „<Name> closed the farm.“
  mit „Back to title“ / „Keep playing alone“.
- Warum: Das Relay kann Verlassen und Verbindungsverlust nicht unterscheiden, und die Partnerin war bisher eine stumme Figur.
  Darum schickt das Zurück-zum-Titel-Menü ein eigenes Ereignis `mpbye`; ohne es (Absturz, „Quit to desktop“) gilt „Lost connection“.
- Wo: neu `mod/gml/MpPresence.gml` (Abfrage alle 30 Bilder, Schild je Bild nur bei laufender Rolle); Haken in `MpBoot.gml`
  (Bild), `MpMenu.gml` (Exit-Seite der Einstellungen wird beim Öffnen umgebogen, Solo fällt auf das Original zurück),
  `MpMutations.gml` (`mpbye`), `MpDay.gml` (Namen am Tagesende); Texte in `eng.toml`; Lesehilfe `mp_lab_presence` in `MpLab.gml`.
- Solo bleibt wie bisher (Rolle aus: nur ein billiger Aufräumaufruf). Das Relay ist unverändert.
- Stand: `tools/gmlcheck.sh` grün; Darstellung und Spielverhalten **ungeprüft**, Tests P1 bis P10 in `tests/lab/TESTS.md`,
  noch nicht im Labor gelaufen.

### Beitritt und Aufwachen hinter dem Schwarzbild (Zweig feat/joinflow, nur Syntax geprüft)
- Was: Die Joinerin übernimmt die Welt des Hosts nicht mehr sichtbar, sondern hinter dem Ladebild des Spiels
  (`LOAD_SEQUENCE`): „Joining <Name>'s farm...“ beim Beitritt, „Waking up...“ jeden Morgen. Danach Einblenden, sobald der
  Raumwechsel durch ist (`TAXI.is_traveling()`). Nichts während Szene, Figurenerstellung oder anderem Ausblenden. Jeder Fehlerweg
  und ein Zeitlimit von 900 Frames blenden wieder ein. Der Text steht in `eng.toml` (`join_loading`, `wake_loading`).
- Sicherung (Punkt 13): `mt_hard_save` schreibt ohne „Save complete“-Hinweis und je Rolle eine feste Datei
  (`game-<id>-1000000001.sav` Host, `...02.sav` Join), nur wenn sie und der Marker im Mod-Datenordner fehlen. Vorher kam bei jedem
  Rollenwechsel eine neue `game-<id>-<Zufallszahl>.sav` in die Laden-Liste (SerdeUtils.gml:8, SaveManager.gml:57-69); die Kennung muss
  nur aus Ziffern bestehen. Nie überschrieben, also kein Spielstand geht verloren.
- Wo: `MpWorld.gml` (Ablauf), `MpDay.gml` (`mp_world_is_busy`), `MpBoot.gml` (Tick), `MpMenu.gml` (Sicherung), Tests J1 bis S2 in `tests/lab/TESTS.md`.
- Ungeprüft: `file_exists` auf der Tresor-Datei, Text-Schlüssel mit `wrap_for_local` im Ladebild, Zeitpunkt des Raumwechsels, Szene mitten im Schwarzbild.
- Nach Gegenprüfung: Unter dem Schwarzbild wird erneut geprüft, ob das Spiel frei ist (Menü, Tür, Szene); sonst bleibt es schwarz, bis frei oder 900 Frames um sind (dann wird der Auslöser neu angelegt). Der Ladetext wird neu erzeugt, wenn `LoadSequence.finish` seinen Knoten schon freigegeben hat (LoadSequence.gml:48). Marker nur, wenn die `.sav` nach `save_game` da ist.

### Quest-Bereich-Szenen warten auf die Partnerin (Zweig feat/questscene, 05.12.2026, nur Quelltext, nichts im Spiel gelaufen)
- Was: Szenen, die über einen Quest-Bereich starten (`obj_ari.gml:1236-1281`), warten jetzt wie die Auslöser-Szenen
  („Waiting for {} to arrive...“, derselbe Text `scene_waiting`), und starten auf beiden, sobald die Partnerin im selben Raum ist.
  Ist niemand verbunden, laufen sie wie bisher sofort. `MP_LOCAL_SCENES`, Tagesende-Szenen, Mine, Wiederholbares bleiben Ausnahmen.
- Warum nicht einfach ablehnen: Die Quest-Prüfung läuft jedes Bild und bricht danach das Spieler-Update ab
  (`AriFsm.gml:157-159`, `4233-4235`, `quest_handle_queries` gibt `true` zurück). Eine abgelehnte Szene würde jedes Bild neu
  gefragt und der Spieler stünde fest.
- Wie (`MpIntro.gml`, Abschnitt „quest-area hold“): Wird die Szene abgelehnt, setzt `mp_qhold_begin` `cutscene_location` des
  Abfrageziels auf `-7777`. Die Prüfung (`obj_ari.gml:1248`) findet es dann nicht mehr, die Figur ist nach einem Bild wieder frei.
  `mp_qhold_release` setzt den Wert zurück. Das sind die einzigen zwei Stellen, die ihn schreiben.
- Freigabe, jeweils über `mp_qhold_release` (Prüfung `mp_qhold_tick`, jedes Bild, in `MpBoot.gml` VOR der Rollenprüfung, weil der Rahmen
  bei Rolle „off“ sonst früh zurückkehrt; die schweren Prüfungen alle 30 Bilder):
  Partnerin im Raum (dann feuert die Spiel-Prüfung im nächsten Bild von selbst, fragt das Tor erneut, „go“, `sgo` an beide;
  keine zweite Startlogik, die Quest-Bedingungen gelten weiter) · Partnerin weg/getrennt (spielt dann allein) · Figur verlässt den
  Bereich oder den Raum · irgendeine Szene läuft · Quest-Etappe weitergegangen · Tagesende · Rolle „off“ · Titelbild (kein `obj_ari`,
  `game.title_entered` gibt es im Spiel-GML nicht; der Rahmen-Haken erkennt es wie in `mt_frame`) · jeder Fehler im Tick ·
  Partnerinnen-Start (`mp_scene_go_tick`) · Fehler im Tor.
- Warum sicher: Das Ziel steckt in `QUESTS` (`Setup.gml:185`, einmal je Prozess, überlebt Titel und Neuladen), nicht im Spielstand.
  `SaveGame.gml:237-243` schreibt je aktiver Quest nur Name, Etappe und Blackboard, nie ein Abfrageziel. `MpProgress` liest nur
  `tasks.get(..).requirements`. Eine Wartezeit kann also nie in einen Spielstand gelangen. Der Merker liegt in `global.mp_qhold_box`,
  getrennt von `global.mp_scene` (das beim neuen Mist neu angelegt wird), und nie zwei Haltungen gleichzeitig.
- Nebenwirkung des Spiels, mitbehandelt: `quest_handle_queries` setzt `MIST.arbitrary_quest_to_progress` auch bei abgelehnter Szene
  (`obj_ari.gml:1273`). Mist zahlt das beim Ende der nächsten Szene aus (`Mist.gml:518-523`). Der Tick löscht es, solange es unsere Quest
  nennt; und wenn gerade eine Szene zu Ende ging (`MIST.last_cutscene`), wird gar nicht erst gewartet (Szene läuft wie bisher).
- Gate nur für die Quest-Prüfung selbst: Figur frei im Zustand `Default`/`MountDefault` (nur dort läuft die Prüfung), im Bereich,
  kein Textfeld offen. So wartet keine Szene, die zufällig dieselbe Kennung hat, aber aus einem Gespräch kommt.
- Szenen-Startwege, die NICHT warten können (nach Spiel-GML, nicht gebaut):
  - Gespräche (`T2r.gml:1075-1079`, `T2ActionId.Cutscene`): Nach dem Start wird der NPC sofort auf `Dummy` gesetzt, das Gespräch
    läuft weiter; eine Ablehnung ließe ihn eingefroren stehen und das Gespräch verbraucht.
  - Siegel-Abgabe (`obj_seal_tablet.gml:87`): Die Gegenstände sind vorher abgegeben (`drain`, Zeile 75), danach Szene und
    Quest-Fortschritt. Ablehnen verlöre die Abgabe.
  - Pferdestatue (`obj_horse_statue.gml:41-48`): Essenz (-100) ist bezahlt (41) und die Statue umgeschaltet, die Szene folgt (46) und das
    Reittier entsteht direkt danach (48); eine Ablehnung ließe beides ohne Szene stehen.
  - Siegel Endstufe (`obj_seal_tablet.gml:216`, `dragon_tablet_pt_2`): hier wäre Warten rein technisch möglich (nichts bezahlt, die Figur
    interagiert einfach später noch einmal), braucht aber ein eigenes Wiederanfragen; nicht gebaut.
  - Bad (`obj_bathhouse.gml:85`): gezahlt, `MP_SOLO_SCENES`. Schlafen (`Interact.gml:724`) und Aufwachen (`AriUtils.gml:87-101`,
    Hochzeit, Geburt): Tag schon gewechselt, `ends_day`/`when_sleeping` ohnehin Ausnahme.
  - Direkte `MIST.run_scene` (Dates.gml:249, Handwerk `CraftingMenu.gml:963`, Arena, `obj_fire_trigger`, `obj_pq_door`,
    `obj_pq_dragon_forge`, Tod `obj_ari.gml:1461`, Prolog, `day_zero`): gehen am umhüllten `request_scene` vorbei, das Tor sieht sie nie
    und sendet kein `sgo`. Gleichschritt der Zeilen gilt trotzdem, wenn beide dieselbe Szene laufen haben.
- Ungeprüft: (1) ob Gespräche jemals eine Szene starten, die zugleich Quest-Abfrageziel ist (die T2-Daten liegen nicht im Referenzordner);
  das Gate lässt sie deshalb nur im freien Spielerzustand ohne Textfeld warten. (2) Reihenfolge Rahmen-Haken gegen Spieler-Update und
  `MIST.on_step` im selben Bild. (3) Ob die Konsole `goto museum_entry` den Ort kennt (Test Q1). (4) Nichts davon lief im Spiel.
- Lab-Tests: `tests/lab/TESTS.md`, Abschnitt „Quest-Bereich-Szenen warten“ (Q1-Q7), Helfer `mp_lab_qtarget`, `mp_lab_intro` (`qh`, `qloc`).

## 05.12.2026 Haus und Deko (Zweig feat/housing, Basis release/5.1)

Gebaut nach docs/PLAN-HOUSING.md, nur offline: kein Labor, kein Spielstart, nur `tools/gmlcheck.sh` (grün). Alle Tests in
tests/lab/TESTS.md (HU1 bis HU12) stehen noch aus.

### Neu
- `mod/gml/MpHousing.gml` (neu, wegen der 800 Zeilen von MpMutations.gml): Hinweise, Rezept-Schriftrolle, Tapete/Boden sofort, Teppiche, Tisch-Inhalt.
- Fassade: `DECOR.variant` im p_hm-Ereignis (`vr`) und im Snapshot-Kopf (`home_variant`); wirkt beim nächsten Betreten des Hauses.
- Hinweis genau einer je p_hm (Priorität: Hof erweitert, Obergeschoss, Ausbau, neue Fassade). Texte in eng.toml (`house_*`, `farm_expanded`, `recipe_gift`).
- Rezept: FarmBridge bei Hoferweiterung, Stairs beim Obergeschoss, als Schriftrolle einmal an den Nicht-Käufer, nur wenn er das Rezept nicht kennt.
- Teppiche live: `rspawn`/`rgone` (Schlüssel „tlx:tly“); Anwenden erzeugt ohne Gegenstand, entfernt ohne Drop, danach Rebase (kein Echo).
  Dinge auf Tischen live: `csub` (Signatur von `child_grid.node_object_id`, alle 15 Bilder geprüft), Anwenden setzt die gespeicherte Signatur selbst.
- Labor: `mp_lab_house`, `mp_lab_rugs`, `mp_lab_rug_erase`, `mp_lab_table`, `mp_lab_table_erase`; `mp_lab_flags` um variant, floorings, Rezepte.

### Entscheidungen
- Rezept als Schriftrolle (`ItemId.CraftingScroll`), keine neue Menüzeile „eigen/geteilt“, kein zweites Haus. „Eigenes Zimmer = eigenes Bett“ nicht gebaut,
  nur Prüfung nach feat/bed (HU12), mit feat/marry abstimmen.
- Gezählt wird einmal: nur der Käufer zahlt; die Gegenseite erzeugt/entfernt ohne Kosten und ohne Drop.

### Ungeprüft / Grenzen
- Neuzeichnen der Fassade ohne Raumwechsel, `apply_wallpaper`/`apply_flooring` mitten im Raum, Renderer der Tischkinder nach csub/fspawn,
  Verhalten von `load_objects` bei Fehlern, erste Zelle gleich linke obere beim Teppich, volles Inventar bei der Schriftrolle, Treppenpaarung.
- Nicht erkannt: Drehung eines Teppichs (gleiche Zelle, gleiche Id) und Drehung von Dingen auf Tischen; gleichzeitiges Bearbeiten desselben
  Tisches ist „letzter gewinnt“. Kosten: ein `json_stringify(GRID.node_rug_id)` je Prüftakt in `mp_grid_nodes_kept`.

### Heirat der beiden Spieler (Zweig feat/marry, 05.12.2026, gebaut, nicht im Spiel getestet)
- Neu: `mod/gml/MpMarriage.gml`. Stand `mp_bond` (none, dating, engaged, married; Hochzeitstag als Tageszahl, Zähler v) liegt in der Zusatzdatei des Mods je Spielstand (nur wenn etwas gesetzt wurde), nicht als Weltfakt und nicht im Spielstand. Der Mod ruft nie `process_proposal`, `request_scene("wedding")`, `ARI.wedding_date` oder `<npc>_status` auf: Ein Spielstand ohne den Mod heiratet niemanden.
- Abgleich: Jede Änderung trägt v+1 und gilt nur, wenn v höher ist; `mb`/`mwd`/`mv` stehen in out.json, wer ein Ereignis verpasst oder einen älteren Spielstand lädt, übernimmt den höheren Stand des Partners. Ereignisse `mpq` (Frage), `mpr` (Antwort), `mpb` (Stand) ohne `p_`-Vorsatz, ersetzen die im Plan genannten `mpa/mpp/mpd/mpw`.
- Ablauf: Ask Out (leere Hand) → Rezeptrolle je Spieler einmal; Antrag mit Ring über „Discuss“ → Kalender des Spiels mit seinem Filter, `ARI.proposal_date` nur während des Filteraufrufs auf heute; der Ring (genau einer, `inventory.remove`) wird erst nach dem Tag verbraucht; Hochzeit am Tag oder später, der Host fragt, wenn beide nahe (96 px), wach und frei sind; zwei Ja, dann Ehe, Kuss und Toast. Gruß am Morgen, Zeile „Partner“ im Co-op-Reiter. Der Ring ist vom Geschenk ausgenommen.
- Abweichungen vom Plan: Bricht der Fragende den Kalender ab, bleibt der Stand „dating“ (nicht „engaged“ ohne Datum), der Antrag wird erneut gestellt. Kein Tagesgeschenk, keine Trennung; Zeremonie nur Fenster und Kuss.
- Ungeprüft: leere Hand auf Wurf am Geist frei; `giftable` des Rings (Ring ist trotzdem ausgenommen); Fenster und Kalender ohne Szene im Mod-Kontext; `ANCHOR.wrap_for_local` als Titel und Knopfschlüssel über `local.missing`; `hud_should_show` als Ruhe-Prüfung (Menüs ohne `hides_hud`); Geburtstag des Partners nicht gesperrt; Kuss während der Zeremonie; Ladereihenfolge der Zusatzdatei; ob `ARI.recipe_unlocks`-Sperre nach dem Antrag sichtbar wirkt.
- Tests: `tests/lab/TESTS.md` „Heirat“ M1–M8, Hilfen in `MpLab.gml`.

### Heirat Welle 2 (Zweig feat/marry, 06.12.2026, gebaut, nicht im Spiel getestet)
- Stand: Entscheidungen in `docs/PLAN-MARRY.md` („Entscheidungen (06.12.2026, Welle 2)“). Neu: `mod/gml/MpMarriageShow.gml`; geändert: `MpMarriage.gml`, `MpPartner.gml`, `MpManager.gml`, `MpBoot.gml`, `MpMenu.gml`, `MpLab.gml`, `eng.toml`. `gmlcheck.sh`: 16 Dateien ok.
- Zeremonie: Zustandsautomat wait, out, in, kiss, tail. Abblenden mit `SCREEN_FADER` (30 Bilder), Figur über `PlayerState.Cutscene` eingefroren, im Schwarzen setzt der Host sich neben den Partner (`PATHFINDING.calculate_local_path` als Prüfung, dann der Versatz wie `__move_instant`), Musik „Music/Events/Joined Light“ über `MUSIC_PLAYER.stop` und `requested_track`, Kuss im Spielzustand `Kissing`. Gleichlauf über `mps` (bereit) und `mpk`. Rückgabe von Bild, Figur und Musik in `mp_mar_show_end` auf jedem Ausgang (Zeit 25 s, Partner weg 1,5 s, Szene oder pausierendes Menü, Rolle „off“, Abbruch der Verbindung). Der Stand „married“ gilt schon ab dem „Ja“; der Toast kommt beim Kuss, spätestens am Ende.
- Tagesgeschenk: Das Spiel hat kein tägliches Geschenk für Ehepartner (nur Herzen, Jahrestagsgeschenke), der Mod nimmt das Getränke- und Süßes-Becken der Jahrestagssätze (9 Gegenstände). Einmal pro Tag und Spieler über `bond.gd`, nur verheiratet und verbunden, Ereignis `mpg` mit `dg`.
- Ehe dauerhaft; nur `mp_lab_bond_reset` (Labor) setzt zurück.
- Zeitablauf und „busy“ (Menü offen): Antwort `mpr` mit `bz`, erneute Frage am selben Tag nach 90 s (`MP_MAR_RETRY_FRAMES`); „Not yet“ gilt weiter bis zum nächsten Tag. Fenster, die offen bleiben, schließen sich nach ihrer Lebensdauer.
- Bindung: Einträge in der Zusatzdatei (`bonds`) je Partnername (`pn`) und Host-Spielstand (`wid` = `Game.unique_identifier`); fremde Einträge werden ignoriert und nie überschrieben; Welle-1-Daten ohne Schlüssel werden nicht übernommen. out.json trägt `mpn`, `wid`.
- Einmaliger Toast, Ersatzname am Satzanfang groß (`mt_partner_name_start`).
- Nicht gebaut: Kamera (folgt `obj_ari`), echte Hochzeitsszene, Fest, Tagesende, Trennen.
- Ungeprüft (nie im Spiel gelaufen): FMOD-Pfad und Schleife des Titels außerhalb einer Szene; Setzen von `MUSIC_PLAYER.requested_track` und ob `refresh()` ihn korrekt zurückgibt; `PlayerState.Cutscene`-Einfrieren und Freigeben außerhalb von MIST und ob Menüs währenddessen aufgehen; `__move_instant`-Muster und `calculate_local_path` als Prüfung; Kussreichweite des Gasts (48 px); Zeitpunkt von `mps`; Stabilität von `Game.unique_identifier` je Farm; ältere Hosts ohne `wid`/`mpn`; Ausgewogenheit des Geschenks, `LiveItem(...).serialize()`, `try_string_to_item_id`; ob `mp_world_is_busy` mit game_paused zuverlässig abbricht.
- Tests: `tests/lab/TESTS.md` „Heirat Welle 2“ M9 bis M16, alle noch nicht im Labor gelaufen.

### Einrichtung per Doppelklick und Versionsabgleich (Zweig feat/winsetup, 05.12.2026, PLAN-NATIVE Punkt 11)
- Was: `tools/windows/{Setup.bat,Setup.ps1,Uninstall.bat,Uninstall.ps1,Common.ps1}` (UTF-8 mit BOM, CRLF per `.gitattributes`).
  `tools/package.sh` legt sie in `Mistria-Multiplayer-Windows`; `docs/LIES-MICH-WINDOWS.txt` nennt `Setup.bat` zuerst, die
  Handschritte bleiben als Rückfall.
- Ablauf Setup: Spielordner über `HKCU\Software\Valve\Steam\SteamPath` + `libraryfolders.vdf` + `appmanifest_2142790.acf`
  (nur lesen); Spielstände kopieren nach `%LOCALAPPDATA%\MistriaMultiplayer\backups\saves-<Datum>` (Originale unberührt);
  `<Spiel>\mods\Multiplayer` ersetzen (nur dieser Ordner; MOMI nennt „mods“-Ordner im Spielordner als Ort); MOMI v0.18.0
  Windows-CLI (`ModsOfMistriaInstaller-cli.exe`, 137 MB) vom offiziellen Release laden, SHA256 fest im Skript
  (`db3351b4…76a9`, aus der GitHub-API `asset.digest`); MOMI mit umgeleiteter Eingabe laufen lassen, Zeilen wie `deploy.sh`
  prüfen (`compile gate: OK`, `mod(s) installed`, `Guessed Location` muss unser Spielordner sein); Relay nach
  `%LOCALAPPDATA%\MistriaMultiplayer\`, `Unblock-File` nur darauf, Autostart-Verknüpfung, einmal starten.
  Nicht getan: Defender/SmartScreen, Firewall, Steam-Startoptionen, Registry schreiben. Die `.bat` ruft
  `powershell -ExecutionPolicy Bypass -File` nur für diesen Prozess auf und endet mit `pause`.
- Uninstall: Relay stoppen, Verknüpfung und Relay löschen, `mods\Multiplayer` löschen, MOMI noch einmal laufen lassen
  (Spiel ohne Mod neu bauen), MOMI-Kopie löschen. Spielstände und `backups` bleiben.
- Warum MOMI-CLI statt GUI: die Windows-CLI hat 137 MB statt 207 MB und läuft ohne Fenster; `win-x86` wäre 32 Bit, nicht gewählt.
- Versionsabgleich: `MT_VERSION` (MpBoot.gml, gleich `manifest.json`, `package.sh` bricht sonst ab) geht als Feld `mver` (nicht `mv`: das ist der Zähler des Paarstands aus feat/marry)
  in jeden `out.json`-Stand (MpManager.gml, `mp_write_state`/`mp_write_sleep_state`); das Relay reicht den Stand unverändert
  weiter. `mp_version_check` (am Ende der Spielerschleife in `mp_read_state`, also im bestehenden Sync-Takt, nur ein
  String-Vergleich) zeigt einmal je Partner-Version und Sitzung den Toast `version_mismatch` (eng.toml). Fehlt `mver` (altes
  Paket), zählt das als Abweichung. Wartet ohne Toast-Menü oder ohne verbundenen Partner und versucht es im nächsten Tick;
  blockiert nie etwas. Lab-Hilfe: `mp_lab_fake_version` (MpLab.gml) fälscht die gesendete Version.
- Trockenlauf: PowerShell 7.7.0 (Linux, `~/.cache/pwsh`, SHA256 gegen GitHub-Digest geprüft). Syntax aller drei Skripte ok;
  `Find-GameDir` mit nachgebauter Steam-Bibliothek, `Test-MomiLog`, Prüfsummenvergleich laufen. Nicht prüfbar ohne Windows:
  Registry, Verknüpfung (COM), MOMI-Lauf, Startprozess. Labortests stehen in `tests/lab/TESTS.md` (V1–V5, W1–W3), alle noch offen.

### Über Steam verbinden (Zweig feat/steam, 05.12.2026, noch nicht im Labor und nicht auf echten Rechnern gelaufen)
- Nutzer: „lab unabhängig von Steam runnen und so“. Darum alles ohne Steam-Aufruf auf diesem PC gebaut und nur mit
  Attrappe getestet (`dotnet test`: 141 Modul-, 16 Integrationstests). Nichts hochgeladen, kein Paket gebaut.
- Naht: `IRelayPeer`/`IPeerListener`/`IClientTransport` um LiteNetLib; Steam ist eine zweite Verkehrsart daneben
  (`relay/MistriaTogether.Relay/Steam/`). Der Host lauscht auf UDP und Steam zugleich; der Beitritt nimmt Steam, wenn die Adresse
  leer ist oder `steam` heißt.
- Steam über `ISteamNetworkingMessages` (Steamworks.NET 2024.8.0), Bibliothek aus dem Spielordner, nie mitgeliefert.
  Zuverlässig, Kanal 0, nur Freunde; eigener Handschlag (Hello/Accept/Reject/Ping/Bye), Beitrittscode wie bei UDP.
  512 KiB je Nachricht, voller Sendepuffer wird abgewartet. `out.json` höchstens 10-mal je Sekunde und nur bei Änderung.
- Steam startet nur, wenn gebraucht und das Spiel lebt (out.json oder mp_control.json in den letzten 30 s); 60 s nach
  Ende wird beendet, damit das Spiel nicht in Steam „läuft“.
- Mod: Zeile „Play over Steam“ (vorhandene Kästchenzeile), Feld `steam` in `mp_control.json`; Adresszeile beim Beitritt
  weg, wenn angehakt. Das Menü nimmt eine leere Adresse nicht an, darum gibt es keinen Hinweis „leer lassen“.
- Probe: `mt-relay steam-probe` (AppID 480 oder 2142790); Anleitung `docs/STEAM-TEST.md`. Labortest `tests/lab/TESTS.md`, S1 bis S4.
- Ungeprüft: alles an Steams echtem Verhalten (Anmeldung als zweiter Prozess unter der Spiel-AppID, „spielt gerade“-Anzeige,
  Verbindung ohne Portfreigabe, Sendegeschwindigkeit, Steam nach Shutdown erneut starten, AppID über Umgebung, Steamworks-DLL je
  Betriebssystem im Einzeldatei-Paket), das Aussehen und der Wortlaut im Menü.
- Nächster Schritt: Paket mit `tools/package.sh`, `steam-probe` zu zweit (S4), dann Labortests S1 bis S3 nach dem Labor.

### Schlanke Daten (Zweig feat/slimdata, 06.12.2026, nur offline gebaut, nicht im Labor und nicht im Spiel gelaufen)
- Auftrag: `docs/PLAN-SLIMDATA.md`, Schritte 1 bis 5 und die Messung. Ziel: Bytes je Sync-Takt (`out.json`, `remote.json`) um eine Größenordnung senken, ohne Zuverlässigkeit oder Latenz zu opfern.
- Ereignisse: Quittung `ea: [evsess, seq]` im Zustand des Empfängers, der Absender kürzt die Liste (`mp_ev_trim`). Ohne Partner geht `evs: []` hinaus, die Warteschlange bleibt; `evm` (neueste Nummer) hält die Marke der ersten Lesung gleich der alten Bedeutung. `ea` fehlt, solange eine Weltkopie aussteht (`mp_world_apply_pending`), weil `mp_world_apply` die Marke auf `snapshot.ev_seq` senken kann.
- Schreiben nur bei Änderung: eine billige Signatur (ohne `t`, `clk`, `cal`, `pf`, Aussehen, `wfc`, Weg) entscheidet; Herzschlag alle 500 ms (`MP_BEAT_MS`) hält `t` für die Stale-Erkennung (15 s) und den Geist (180 Bilder). Ein reiner Herzschlag trägt nur die neueste Wegprobe.
- Weg: Fenster `MP_PATH_TICKS (6)` mal Takt als Listen `[i,x,y,z,c,an]`, nur wenn der Partner `sv >= 2` meldet, sonst Struktur; der Leser nimmt beide (`an` kann JSON-null sein, `is_nullish`). Geist bei Lücke der Bildnummer mit gleicher Position: `mp_buf` leeren, `mp_play = -1` (kein Gleiten, kein Sprung). Die „>30“-Regel des Plans wäre bei 500-ms-Herzschlag praktisch tot gewesen.
- Lesen: `read_text_file` je Takt, `json_parse` nur bei geändertem Text (`mp_remote_raw`); ein Parse-Fehler behält die alten Daten; die Uhr des Beitretenden (`CLOCK.time = clk`) läuft nur bei frischem Text.
- Relay-Host: `remote.json` nur neu geschrieben, wenn der gebaute JSON-Text sich vom zuletzt geschriebenen unterscheidet oder die Datei fehlt (`WriteRemoteIfChanged`); Test `RemoteWriteTests`.
- Messung `pf` (alle 500 ms, Host-Log und `mp_lab_session`): Takt µs (ta/tm), Bildzeit (fa/fm), Schreibvorgänge/s `wr`, Parse/s `pr`, Paare [Mittel, Max] für Bytes `by`, `json_stringify` `js`, Schreiben `fw`, Lesen `rd`, `json_parse` `jp`.
- Fassungsprüfung: nicht über `mver`, sondern über das Feld `sv: 2`; Version bleibt 5.2.0-beta3.
- Offline gemessen (Beispieldatei `out.json` vom Labor-PC, 36 Ereignisse, 60 Wegproben, minifiziert 7 786 B; der Plan nannte 20 851 B für den größeren Stand): neuer Lauftakt 1 233 B (18 Listenproben, `evs []`), stehender Herzschlag 808 B, Lauftakt im Strukturformat für Beta-3-Partner 1 683 B, mit 36 unquittierten Ereignissen 5 327 B, bei der Grenze von 320 Ereignissen 28 344 B. Je Sekunde: gehend 24,7 KB gegen 155,7 KB, stehend 1,6 KB gegen 155,7 KB (2 statt 20 Schreibvorgänge).
- Prüfung des Zweigs (Review): Das Relay fordert bei jedem Verbinden eine Weltkopie an, ohne dass die Mod es weiß (`mp_world_apply_pending` ist dann falsch). Quittierte der Beitretende in dieser Zeit neuere Ereignisse, kürzte der Host sie, und die Kopie senkte die Marke wieder: Ereignisse verloren. Jetzt kürzt der Host nach dem Bau einer Kopie 60 s lang nur bis zu deren Marke (`mp_ev_hold`, `MP_SNAP_HOLD_MS`).
- Bewusst nicht gebaut: Schritt 6 des Plans (selten ändernde Felder getrennt), tmpfs, null-Felder in `isp`, Ereignismenge. Bekannt und unverändert: der JSON-Bau im Relay-Host liegt außerhalb der Sperre (Rennen schon in Beta 3).
- Ungeprüft: alles im Spiel (GML nur durch `gmlcheck.sh` und Aufrufprüfung gegen die Spieldaten), Tick-Kosten und `pf`-Werte auf echten Rechnern, Verhalten gegen eine Beta-3-Partnerin, Weltübernahme mit ausstehender Quittung, Geist nach Stillstand. Labortests SD1 bis SD8 in `tests/lab/TESTS.md`, alle offen.

### 06.12.2026 – NPC-Sync Review-Fixes (Zweig feat/npcsync, nur gelesen und offline gebaut, nicht im Labor gelaufen)
- **B** (Absturzrisiko beim Unfollow): Folgen schreibt nur Host-Proben (`bx/by`) in `location_position.pos`, Unfollow setzt sie nochmals und löscht die Reservierungen. Commit „unfollow starts the brain from the host's last sample ...“.
- **NS-1** (Bewohner an der Tür bleibt in `Dummy`): `mp_npc_follow_one` setzt `Dummy` wie `Pathfinding` zurück (Marke `start_dummy_walk` weg, `move_spd` null, `Default`). Gleicher Commit.
- **A4** (`anim_speed` 0 nach Block): `anim_speed = 1` beim Zurücksetzen aus `Pathfinding`. Gleicher Commit.
- **E**, **NS-2**, **NS-3**, **NS-PERF-1** (Ankunft): `ar` zählt nur, wenn der Host voraus ist (lokal 0, Host 1) oder Ort wechselt; lokal 1, Host 0 wartet. Bei „angekommen“ steht der Bewohner auf der Hostposition. Verfolgte Bewohner im selben Ort bekommen nur `schedule_reload` und `interrupt_npc`, keine neue Instanz (zählt nicht als Adoption). Commit „arrival drift only when the host is ahead ...“.
- **NS-5** (Animation nach Halt): Halt merkt Animation und Blick, Loslassen setzt sie zurück. Commit „a hold gives the villager its animation and facing back“.
- **NS-6** (Caldarus): `npt` nur, wenn die Instanz hier existiert. Commit „talk event only for a villager that is here ...“.
- **A3**, **NS-PERF-4** (Doku): 34 statt 56 Bewohner, Ruhelast der Vollprobe richtiggestellt, Labortests NS14 und NS15. Commit „NpcId.LEN is 34 ...“.
- Offen: NS6 (doppelte Ankunftsaktionen) bleibt Laborfrage. Soft-Adoption (verfolgt, gleicher Ort) und Zurückhalten bei lokal vorne sind im Labor mit NS14 zu prüfen.

### 06.12.2026 – Szenen- und Menü-Lag der Beitretenden (Zweig hotfix/scene-lag, Labor 7)
- Befund: `mp_grid_is_hot()` (MpMutations.gml) hielt `game_paused()` (Menü, Szene, Ladebild) für heiß. Heiß heißt: jeder Takt `json_stringify` der Objekt-IDs und beider Geländeschichten (57k Zellen Hof, 97k Dorf) plus Listen. Im Labor je Takt 4,8 bis 5,6 ms in jeder Szene und bei offenem Menü statt 0,6 ms (Raster-Scan 3,0 bis 5,2 ms, davon sg_tsig 1,5 bis 2,8, sg_kept 1,9 bis 2,4). Dasselbe galt für `mp_scan_storage` (Truhen alle 30 Frames).
- Auch ohne Pause: nach jedem Werkzeugschlag 180 Frames heiß, Takt 4,4 ms (Gießkanne alle 2 s, Labor).
- Fix (2d171a2): Pause ist nicht mehr von sich aus heiß, ihr Ende heizt (`mp_grid_scan_due`); heiß nimmt die beiden großen Signaturen nur alle `MP_GRID_HOT_SIG_FRAMES` (9) Frames, Trefferpunkte, Truhen, Pflanzen weiter jeden Takt. Gemessen Joinerin: Pausenmenü 5,9 -> 0,75 ms, Szenen 4,8-5,6 -> 0,7-1,8 ms, heiß 4,4 -> 2,4 ms, Hof im Leerlauf 0,4-0,7 ms. Gelände (Hacke, Gießen) kam beim Host an.
- Regel: Nie eine Dauerlast (json_stringify großer Felder, Listenläufe) an `game_paused()` oder eine Szene hängen; Menüs melden ihre Änderungen über die Hooks.
- Messwerkzeug: `mp_lab_prof` (on/off/take, MpLab.gml) mit Teil-Timern über `mp_job_done`; Commits 7eaead9, 33e3942.
- Offen (REFINE LATER): `t2_read_world` (Faktennetz) ist ein einziger nativer Aufruf von 11 bis 15 ms alle 3000 Frames und nach jeder Szene; Kaltnetz alle 30 Frames noch 1,5 bis 2,8 ms je Hälfte; Schwimmen/Bad (Ort 84) im Labor nicht nachgestellt; 69 ms live nicht erreicht (Labor 5-6 ms, also Faktor mehr als 10 auf der Joinerin: Hofgröße, GC, Drosselung).

### 07.12.2026 – Szenen-Lag, Nachbesserung nach Review (Zweig hotfix/scene-lag, Labor 8)
- Fix 7c3efc4: `mp_scan_grid` setzt `mp_grid_scan_fc` nur noch bei einem Takt mit Signaturen (sonst übersprang `mp_grid_flush` nach einem Takt ohne Signaturen den Abgleich); `mp_scan_node_state(snap, _bulk)`: Truhen und Pflanzen heiß nur im 9-Frame-Takt, Trefferpunkte und Ess/Subs weiter jeden Takt.
- Test d305107: `mp_lab_fill_farm(truhen, pflanzen, items, radius)` (MpLab.gml) füllt einen Labor-Hof (20 Truhen, 156 Pflanzen, 150 Bodengegenstände gemessen).
- Zahlen (Labor 8, Beitretende, Hof gefüllt, avg us): `sg_nstate` heiß 1331 -> 501; Takt heiß 4,10 -> 3,93 ms (Ziel unter 3 ms verfehlt: `sg_hps` ca. 0,86 ms, `sg_kept`, `sg_tsig` bleiben); ruhig 1,08 ms; Pausenmenü 0,94 ms; Szene allein auf b 0,83 vorher, 1,34 nachher (Labor-Rauschen, n=400); `scan_items` 150 bis 180 us, nicht geändert. Das Labor ist auf 60 fps gedeckelt (frame_dt 16,67 ms), das Frame-Ziel hat darum keine Trennschärfe; die 69 ms live sind nicht nachgestellt.
- 2d171a2 plus diese Änderung ist nur eine Teillösung; der Nachweis steht live bei der Joinerin aus.
- Nicht belegt: gemeinsame Szene (`repair_the_bridge_pt_2` auf a, beide im Hof) zweimal ungültig, weil b noch in der vorigen Szene stand (pause 5); nicht wiederholt.
- Regel: `farm_introduction` nie auf b auslösen, solange ein Start-Tag-Gespräch („fainted“) läuft: Vanilla-Absturz ConversationDriver.gml:94, kein Mod-Fehler (Bericht: scratchpad `crash-b-0041-vanilla-conversation.json`, nicht ins Repo).
- REFINE LATER: ganze Raster als json-String je heißem Takt (Punkt 5); `t2_read_world` nativ 14 bis 15 ms Labor, ca. 100 ms bei ihr (Punkt 6: Zähler/Dirty-Rechtecke, Fakten erst lesen, wenn die Figur sich bewegt); `sg_hps` und `sg_kept` heiß.
- Sicherung/Rückstellung: Labor 8 gestoppt (PID), Saves aus `~/.cache/mistria-lab8/pre-scenelag2/{a,b}-saves` zurückgespielt und verglichen.

### 07.12.2026 – Uhr der Beitretenden lief rückwärts (Zweig hotfix/clock-rewind, Labor 7)
- Verdacht: Hängen der Windows-Beitretenden (Figur beim Host eingefroren, kein Absturzbericht, Relay schloss und verband neu). Befund im Labor: Der Verdacht auf Rückwärtssprünge der Uhr stimmt, das Hängen selbst ließ sich nicht nachstellen.
- Ursache: `mp_read_state` setzte `CLOCK.time = s.clk` bei jedem frischen Host-Text (und bei „gleicher Text wie zuvor“). Der Host-Text ist 0 bis 3 Frames alt, die lokale Uhr läuft in der Zwischenzeit weiter: Sägezahn. Auch bei offenem Menü des Hosts (Uhr steht) wurde sie bei jedem Herzschlag auf dessen älteren Wert zurückgesetzt. Die „Halte“-Prüfung (`mp_host_clk_seen`) hielt nichts.
- Messung vorher (Labor 7, `mp_lab_clk`, Joinerin, je 45 bis 120 s, Host/Joinerin gehen oder öffnen das Inventar): Intervall 3: 30 % der Bilder ein Schritt zurück (385 bis 2 436 Schritte je Fall, kleinster Schritt -4 bis -5 Spielsekunden, Summe -1 234 bis -7 808), Intervall 6: 217 bis 1 257 Schritte, bis -9/-10 Spielsekunden. Nach vorn je Herzschlag bis 58 Spielsekunden. Alle Fälle mit Host-Menü: weiter Rückwärtsschritte.
- Hängen nicht nachgestellt: rund 17 Minuten rückwärtslastiger Läufe vorher, 14 Minuten nachher, kein Hängen, keine `t2`/`schedule`-Zeile, Bild max 33 bis 68 ms, Takt max 12 bis 33 ms (einmalig 420 bis 537 ms im ersten Messfenster eines Laufs: Szenenladen vom Tageswechsel davor, kein Rückwärtseffekt). Also keine Aussage, ob der native Zeitplan (t2) bei rückwärts gesetzter Uhr hängt. Die Uhr nicht mehr rückwärts zu setzen nimmt die Möglichkeit.
- Fix (f0e9967): Die Uhr der Beitretenden geht nie zurück. Ist der Host-Text voraus (`s.clk > CLOCK.time`), wird sie gesetzt. Ist er gleich oder dahinter, hält sie mit dem Zeitstopp des Spiels (`CLOCK.time_stopped`), den `mp_clk_hold` setzt und freigibt; `global.mp_clk_held` merkt, dass der Stopp von der Mod stammt, ein vom Spiel gesetzter Stopp (Eod-Menü) wird nie von uns gelöst. Freigabe sobald sie nicht folgt: anderer Kalendertag, Host schläft (`zz`), eigenes Eod-Menü, Rolle aus/Host, kein Host-Text, `remote.json` weg. `mp_joiner_day_tick` (Tageswechsel, `npcs_time_jump`) und der Schlafsprung des Hosts bleiben unverändert.
- Messung nachher (gleiche Fälle, Intervall 3 und 6, dazu Joinerin stellt Intervall 3 -> 6 -> 3 um, während der Host geht): Rückwärtsschritte 0 in allen 11 Fällen (Bilder 3 180 bis 7 990 je Fall), Fehler im Spiellog 0, `still` (Uhr steht) 2 311 bis 7 792 je Fall, Abstand Joinerin minus Host -22 bis +38 Spielsekunden (unter einer Spielminute, etwa 0,3 s), `time_stopped` danach frei, Uhr läuft. Tageswechsel mit Schlafen beider (`nextday.sh`): Kalender bei beiden gleich weiter, Uhren 36 470/36 486 und laufen; in diesem Tagesfenster 1 Rückwärtsschritt der Joinerin von -91 Spielsekunden zusätzlich zum Tagesrücksetzen (beabsichtigt, `mp_joiner_day_tick`).
- Regel: Nie `CLOCK.time` aus einem Netztext zurücksetzen; nur vorwärts, sonst mit dem Zeitstopp des Spiels warten. Eine vom Spiel gesetzte Marke (`time_stopped` durch das Eod-Menü) nie selbst lösen.
- Messwerkzeug: `mp_lab_clk` (on/off/take, MpLab.gml): Schritte zurück, größter Schritt, Bilder mit Stillstand, längstes Bild.
- Ungeprüft: Windows-Beitretende (Labor ist Linux, Faktor mehr als 10 zur Live-Joinerin bei Bildzeit), das echte Hängen, Auswirkung des vielen Anhaltens (jedes Herzschlagintervall) auf Dinge, die an `time_stopped` hängen (nur Clock.update und Eod-Menü gefunden), Schlaf der Beitretenden vor dem Host ohne `zz`.
- Offen: Läuft das Spiel der Beitretenden live weiter hängend, ist die Uhr nicht die Ursache. Dann Hängen mit Log (`log.txt`, `t2`) auf ihrem Rechner aufzeichnen.

### 07.12.2026 – Doppelte Szene bei der Beitretenden (Zweig hotfix/scene-double, Labor 4)
- Meldung: Brückenszene am Fluss lief nur bei der Joinerin zweimal, danach stand sie fest (Ort 84, Spiel lief weiter). Host sah sie einmal.
- Ursache (im Labor nachgestellt, Strand-Brücke `repair_the_beach_bridge_pt_1`): `quest_handle_queries` (Spiel, obj_ari.gml:1237-1281) fragt die Quest-Szene jeden Frame an und prüft `scene_history` nie; es setzt dabei jeden Frame `set_idle_simple()` (daher das Festsitzen). Die Beitretenden-Sperre (`mp_scene_hold_*`, MpIntro.gml) lässt ihre Quest auf Stufe 0, bis der Host-Fortschritt kommt. Endet sie zuerst, fragt die Quest die Szene erneut an, `mp_scene_gate` hatte keinen Verlaufs-Test und sagte „go“ (Host steht noch in derselben Szene) -> zweiter Durchlauf.
- Fix: Gate-Antwort „seen“, wenn die Szene im Verlauf steht und (Auslöser hier oder Quest-Bereich frei). Dann `mp_scene_skip` (kein Start, Quest-Halt `mp_qhold_*` bis zum Fortschritt des Hosts, Halt endet, sobald Szene im Verlauf steht). Zusätzlich ein Logzeile je Start/Annahme/Überspringen: `[scene] start|adopt|skip <name> <warum>` (MpIntro.gml, MpWorld.gml `mp_adopt_scene`).
- Messung Labor 4 (zwei echte Spiele): vorher bei b zweiter `Running mist scene` nach Ende der ersten (ev/before-b-beachbridge.log, Bild before-b-second-play.png); nachher je Seite genau 1, b bewegt sich frei (tx 156 -> 174), nach Host-Ende Quest Stufe 1 und Halt gelöst. Reihenfolgen: Joinerin zuerst (T1), beide gleichzeitig (T3), Weltkopie und Relay-Abbruch direkt danach (T4), veralteter Auslöser nach spätem Fakt (skip auf beiden Seiten).
- Regel: Eine Szene, die lokal gelaufen ist oder läuft, wird nie durch Partnersignal, späten Fakt oder Quest-Abfrage neu gestartet (Name + Verlauf).
- Offen: Host-zuerst und „einer im Menü“ nur über den Code abgedeckt, nicht als eigener Lauf; Auslöser-Pfad vorher nicht gemessen (nur aus dem Code erschlossen).

### 07.12.2026 – Beerenbüsche ernten doppelt (Zweig hotfix/berry-double, Labor 9)
- Meldung (live 5.2.0-beta4.3.3): Nach der Ernte eines Beerenbuschs kann die Gegenseite ihn nochmals ernten, die Beeren fallen doppelt.
- Ursache: Ein Busch (`ObjectCategory.Bush`) trägt nur `day_count`; die Ernte setzt ihn auf 0 und wirft `count` Stück (`Interact.gml:223-250`, `day_count = 0` in Zeile 229, reif ab `day_count >= regrow_days`, Zeile 22-24). Büsche standen in keiner Sync-Liste (`mp_grid_snapshot` nahm nur `Crop`, `mp_scan_node_state` nur `snap.crops`), die Gegenseite blieb bei `day_count` 28 und durfte erneut ernten. Basislauf im Labor: Joinerin `dc` 28 nach 3 s.
- Fix (Commit „berry bush harvest reaches the partner“): `mp_is_crop_like` (Crop oder Bush) in `mp_grid_snapshot`, `mp_node_state_baseline_from`; `mp_scan_node_state` sendet für Büsche `cstate` mit `dc`; `mp_apply_bush_state` setzt `day_count` und das Sprite (auch in nicht aktuellen Räumen); die Ernte läuft durch `mp_harvest_race` (Host gewinnt, Beeren der Gegenseite werden entwertet).
- Zwei Fehler im Ernte-Rennen, die erst beim Büschetest auffielen (galten schon für Pflanzen): (1) `mp_harvest_drop` wurde in `mp_harvest_race` nicht nach Alter bereinigt, alte Drops der Gegenseite verbrauchten die Menge, ihre echten Beeren blieben (Lauf C3: Host +3 und Joinerin +3 bis +4); (2) Radius 48 px zu klein, Büsche streuen bis ca. 50 px (gemessen 50,6): jetzt `MP_HARVEST_RADIUS` 64.
- Messung (Labor 9, a Host, b Joinerin, Heidelbeerbusch): Zustand bei b nach 0,12 bis 0,38 s; Gleichzeitig-Rennen 10 Runden, 4 echte Doppeldrücke, Host +3, Joinerin 0, nie doppelt; Raum später betreten und Rückrichtung ok; Wildbeerbusch ok; zwei Büsche kurz nacheinander ok; Wachstum bei b nach 0,22 s. Belege: scratchpad `berry/` (`baseline-A.txt`, `fix-C1.txt`, `fix-C3d.txt`, `fix-D.txt`, `fix-E.txt`).
- Labor-Hilfen: `mp_lab_bush`, `mp_lab_goto` (MpLab.gml). Regel: Zwei `mmapi.py`-Aufrufe hintereinander sind 50 bis 100 ms auseinander, echte Gleichzeitigkeit nur mit zwei kurz hintereinander geschriebenen `control.json`.
- Rebase auf `hotfix/scene-lag` 33257c8 (heißer Takt 9 Frames, Knotenstand alle 9 Frames): Läufe D/E und Rennen C3e (8 Runden, 6 mit zweimal „true“) auf dem Rebase-Bau; Joinerin nie doppelt. Einmal (Runde 2) bekam der Host nur 2 statt 3 Beeren: Zweig „we took her drop already“ in `mp_harvest_race` (`ARI.inventory.remove`) zieht eine ab, obwohl er ihr Stück nicht genommen hatte; gilt auch für Pflanzen, offen.
- REFINE LATER: Glühbeerbusch `ripe` im Labor (Bushes.gml:167); Rennen nur Host gewinnt, die Joinerin sieht ihre Beeren erst nach ca. 0,7 s verschwinden (Item-Takt).
- 07.12.2026 Labor Beta 4.5, Spur b45-offen (lab/b45-offen, Basis c20f085): F1 Absturz Joinerin nach set_spouse (Haken auf calculate_map_path, bb5c245), F2 Wurf bei Weltabbild (3fcf53c), F3 Geschenk-Rennen addiert Herzen (cd22f43), F4 Kauf ueber die Boerse als Schuld des Hosts (6824f96) behoben und im Labor 4 bestaetigt; F5 Entwurf offen, F6/F7/F16-Rest im Labor nicht pruefbar. Alle vier Fixes liegen in Code, der auch live (b33fd43) steht. Bericht tests/lab/runs/2026-12-07-b45-offen.md.
- 2026-12-07 Labor Beta 4.5, Spur b45-test2: Funde und Commits: 44de502 (Joiner-Mitbewohnerabgleich, Absturz "No path could be constructed", liveRelevant), 1f31fd3 ("Keep playing alone" bei verbundenem Partner, liveRelevant), d751d3f/bc9f15c (nur Labor). PASS: Geschenk, P2/P5/P4.9, P7, P9, P10, V2/V3/V5. Nicht gelaufen (Zeit): Intro, Title, N3, QL5, W1, NS. Lauf: tests/lab/runs/2026-12-07-b45-test2.md
- 2026-12-07 Labor 4, Spur b48s-quests (feat/b48-scenes): QS1-QS7(b), Story T1/T2/T4-T6, Brett, Gegenstandsbelohnung, Hinweis, Etappenwechsel in Szene, Partner getrennt, Tageswechsel PASS; QS8 FAIL_FIXED 05e8428 (Fest-Quests nicht mehr synchronisiert, `mp_ql_is_festival`); Hilfe `mp_lab_qc_ev` (37e7caa, 1224ca9). Regeln: nie `player set_inventory_size` über 30 (Absturz InventoryMenu.gml:26), nie `quest start` für erledigte Quest. Bericht tests/lab/runs/2026-12-07-b48s-quests.md.
- 2026-12-07 Labor 7, Spur b48s-diag (feat/b48-scenes): Diag-Berichte DG1-DG5, game_warn/error, Datenschutz, Relay-Neustart, gemischte Versionen PASS; DG4 (errs leer) und DG5a (Tageswechsel loest hitch/frame aus) FAIL_FIXED 278fe14; bcb3561 entfernt Helfer mp_lab_diag_speed (room_speed ist schreibgeschuetzt, Spiel startete nicht); 78ab750 misst diag_feed (54 us je 0,5 s, ta an 502-523 gegen aus 513: kein Anstieg). K1/K2/K5, CK1, BB1, F3, F4 (Schuld 50), P8 PASS. Offen: ein Platz diag_out.json (Ueberschreiben binnen 3 s), Host-tick-Bericht beim Resync (t_world 351 ms), Joinerin-hitch 600 ms beim Weltabbild, Scrub zu kurz ohne folgendes /, kein echter Windows-Joiner. Bericht tests/lab/runs/2026-12-07-b48s-diag.md.
- 2026-12-08 Labor 2, Spur b48s-szenen (feat/b48-scenes): ST1-ST6, ST8(b), ST9(a) nachgestellt, ST10-ST12, TP1-TP4, TP5 (Tiefwald), L6a, SD1, Q5a PASS; ST2 FAIL_FIXED bbe73ce (Name im Hinweis, `in_req` bei Ausnahme), Goodbye-Fenster FAIL_FIXED c9de9c8 (Relay hält den Peer ~18 s), TP3 FAIL_FIXED 47160d2 (Ankunft auf Raumausgang warf in den Nachbarraum). Regeln: nie `stone_refinery_pt_2` außerhalb `mines_entry`, nie `goto`/Rollenwechsel in einer Szene, `mp_lab_role` immer mit Argument. Offen: ST7, ST9(b), ST8(a) beide, Q5b, TP5 Stall. Bericht tests/lab/runs/2026-12-07-b48s-szenen.md.
- 2026-12-08 Spur b48s-merge (feat/b48-scenes, Labor 2): Review-Befunde: (1) fällige Szenen blieben beim Wechsel zum Titel und New Game im selben Prozess stehen und starteten im neuen Spiel, behoben 4b29a83 (`mp_scene_due_load(undefined)` im Titel-Zweig, ersetzt den Vorschlag in MpTitle); (2) gehaltene Szene bei der Joinerin nahm einer Festquest den Fortschritt (Festquests werden nicht synchronisiert), behoben e347ff6 (`mp_scene_hold_copy` behält `quest_to_progress` bei Festquests); (3) war dieselbe Ursache wie (1). Relay-Tests 607 + 18 grün, gmlcheck OK. Rauchtest Labor 2: K1 (Weltkopie 26/26 einmal), K5 (nur der harmlose steam.rs-Fehler), Szene Host zuerst und Joinerin zuerst (Hinweis mit Namen, Angebot, Start auf beiden, je Seite ein Lauf), gemeinsame Quest-Abgabe (Gold einmal auf beiden, Hinweis bei b) PASS. Nicht im Labor prüfbar: der Titelweg (Agent antwortet am Titel nicht; nur gesehen, dass der Zweig ohne Fehler läuft), Festmorgen auf beiden. Absturzregeln (Vanilla, Testfehler): nie `beach_secret` ausserhalb des Strands anfordern (auch nicht per `mp_lab_due`), nie `goto` bei offenem Truhenmenü (StorageMenu.gml:5 expired instance). Version unverändert 5.2.0-beta4.7. Bericht: tests/lab/runs/2026-12-08-crash-beach-secret-offroom.txt (Absturzauszüge).
- 2026-12-08 Labor 4, Spur ext-poc (spike/ext-unlock): Erweiterungs-PoC Teil 1, Ziele 1-6 GEHT (Quest per Brief gestartet, eigene Szene setzt Fakt `mt_ext_unlocked`, Feld `ext` im Zustand, Schild bei beidseitigem ext). Regel: MOMI verdoppelt `[[...]]` in Mod-TOML, nur Inline-Arrays; Texte nur ueber Schluessel (`local.missing`-Haken). REFINE LATER: Partnermeldung zeigt Questnamen "MISSING". Bericht tests/lab/runs/2026-12-08-ext-poc.md.

### 08.12.2026 – Umbenennung in Mistria Together (Zweig feat/rename-550, 5.5.0)
- Code-Präfix `mt_`/`MT_`, Relay-Projekt `MistriaTogether.Relay`, Programm `mt-relay.exe`; Paketordner `Mistria-Together-*`. Wire-Namen, Dateikanal `momi_mp`, `mp_*` und `Mp*.gml` unverändert (alte Spiele sprechen weiter mit 5.5).
- Brücke: 5.5.0 packt das Update mit den alten Bündelnamen, damit das 4.7/4.8-Relay es noch annimmt; die Umbenennung der Exe macht das neue Relay danach selbst (Übergabe nach dem Herunterfahren, Autostart und Verknüpfungen werden mitgezogen, alte Exe bleibt, bis nichts mehr auf sie zeigt). Mod-Daten werden aus dem alten Ordner kopiert, nie gelöscht.
- Abweichung vom Plan: Übergabe nach dem Herunterfahren statt Übernahme im selben Prozess.
- Namensprüfung: `tools/check-names.sh` (text, names, binary, history); Umbenennungsskript `tools/rename-mt.sh`.
- Bericht und Laborfälle: `tests/lab/runs/2026-12-08-rename-550.md`.

### 08.12.2026 – Abgabekisten verlieren gleichzeitige Einlagen (Zweig hotfix/tib-merge nach 4.8, Labor 4)
- Meldung: Quest-Abgabekisten (repair_the_mill, repair_the_bridge) synchronisieren mit `p_tib`. Der Takt sendet den ganzen Kisteninhalt, die Gegenseite überschreibt ohne Schloss: bei gleichzeitigem Einlegen geht eine Einlage dauerhaft verloren.
- Gemessen vorher (zwei echte Spiele): a 20 Holz und b 30 Stein gleichzeitig: Kisten vertauscht (a nur Stein 30, b nur Holz 20), Rucksäcke trotzdem um 20 und 30 kleiner. a 10 Holz und b 7 Holz: a Kiste 7, b Kiste 10, nie 17, die Kisten bleiben verschieden.
- Fix (04d02a5, MpProgress.gml, MpManager.gml, MpLab.gml): Der Host ist die Instanz. Die Joinerin schickt nur den Unterschied gegen den letzten bestätigten Stand (`p_tibd`: Gegenstand mit Zahl, plus oder minus, Schlüssel ist die Gegenstandsmarke, Güte bleibt erhalten). Der Host wendet ihn an (`add`/`remove`), schickt zurück, was nicht passt (`p_tibr`, Joinerin bekommt es per `ARI.give_item`), und sendet immer die volle Kiste (`p_tib`), die die Joinerin übernimmt. Vor jedem Überschreiben durch den Host und vor dem Abgeben der Stufe schickt die Joinerin erst ihren offenen Unterschied. Stimmt die Etappe im Ereignis nicht mehr (Stufe geschlossen), kommt alles Positive zurück.
- Alt gegen neu: neues Zustandsfeld `tibd` (1 = kann `p_tibd`), wie `nsy`/`mver` gelesen. Joinerin mit neuem Stand und altem Host (kein `tibd`) sendet wie bisher das ganze `p_tib`; ein alter Joiner sendet an einen neuen Host das ganze `p_tib`, und der Host überschreibt wie in 4.8 (letzter Schreiber gewinnt, bekannte Lücke nur für diese Paarung).
- Messung nachher (Bericht `tests/lab/runs/2026-12-08-tib-fix.md`): T1 gleichzeitig 5/5 ohne Verlust, T2/T3 einzeln, T4 Kiste voll (b bekommt 9 Samen zurück) und Stufe schließt beim Legen (5 Holz zurück), T5 Abgabe (Gold einmal -1000, beide fertig), T6 halbe Kiste über Speichern und Neustart gleich, T7 nur im Nachbau (`mp_lab_tibd false`).
- Regel: Gemeinsam beschreibbare Inhalte nie als ganzen Zustand überschreiben, immer Unterschied gegen den letzten gemeinsamen Stand an die Instanz (Host) schicken. Nie tausende Stück auf einmal ins Labor geben (`give_item` über die Rucksackgröße wirft sie auf den Boden, ein `isp` über 1 MiB stoppt den Ereignisstrom).
- Ungeprüft: Kistenfenster auf dem Bildschirm, echtes altes 4.8-Binär (Windows), gleichzeitige Entnahme desselben Gegenstands (könnte doppelt in beide Rucksäcke gehen, kein Verlust).
- REFINE LATER: Hinweis (Toast) bei zurückgegebenen Gegenständen; zu große Ereignisse (`isp` > 1 MiB) zerlegen statt den Strom zu stoppen; Zusammenführung mit spike/ext-road (eigener Delta-Abgleich derselben Kisten, `tibc`).

### 08.12.2026 – Kartenseite (Taste M) für ein neues Gebiet (Zweig spike/ext-map, Labor 4)
- Eigener Reiter und eigene Seite (339x179, Raster alle 20 Pixel, Hubs aus Objektebene `MapHubs`) für `mt_testgebiet`; Platzhalter-Seite aus `tools/tiled_to_mistria.py`, Nachbarn über `mp_wayb_map_links` beim Öffnen des Menüs. Bericht `tests/lab/runs/2026-12-08-ext-map.md`, Fotos `docs/ext-poc/map-*.png`; M1 bis M7 gehen, `Errors=0`.
- Regel: nie `try_get` auf einem `Map()` des Spiels (nur `List` hat es); es warf, der `try/catch` schluckte es, und das Spiel stürzte bei `MapMenu.gml:474` ab (`tests/lab/tiled-wayb/crash/crash3-...json`).
- REFINE LATER: Reiter-Symbol aus dem Spiel statt des erzeugten; Reiterliste mehrerer neuer Gebiete gemeinsam schreiben; Nachbarn aus der Karte statt fest im Code; `kartenseite.png` live prüfen.
- 08.12.2026 Review-Nachlauf (Labor 4): `mp_wayb_map_links` versorgt jeden Reiter ohne Nachbareintrag statt nur `mt_testgebiet` (sonst Absturz bei jedem anderen Gebietsnamen, `gmlcheck` sieht das nicht); `check_converter.py` prüft Reiterliste gegen das Spiel und die Seitengröße; M1 bis M6 im Labor wiederholt, `Errors=0`, Fotos `docs/ext-poc/map2-*.png`. Regel: der Nachbareintrag gehört an den Reiter, nie an einen Ortsnamen. Labor-4-Hinweis: `a/data` und `b/data` liegen flach (ohne `FieldsOfMistria`), das Spiel schreibt aber nach `data/FieldsOfMistria`; für den Lauf wurde `data.pre-extmap` dorthin kopiert und danach der Zustand von vorher zurückgespielt.
- 2026-12-08 Labor 2, Spur ext-sprite (spike/ext-sprite): eigene Figurenbilder und Porträt laden. Ursache des früheren 'not found in archive': Meta ohne 'atlas' (MOMI überspringt das PNG). Porträt in 'PortraitsMisc' (Jahreszeiten-Atlanten sind nur zur Jahreszeit geladen). S1-S4 PASS, Errors=0. Format: docs/ext-poc/FIGUREN-FORMAT.md, Bericht tests/lab/runs/2026-12-08-ext-sprite.md.
- 2026-12-08 Labor 5, Spur ext-road (spike/ext-road, Basis 3af93d7): kaputte Straße am Stadtrand (Westweg zu den Engen) auf der Brücken-Spendenkiste des Spiels (TurnInBox am Trellis-Punkt `town/north_west_routine_entrance`): Sperre per Rechteck-Rückstoß und Platzhalter-Sprites, Spenden Stein/Holz je 20, Anzeige per Hinweis, Szene wartet auf beide (4.8-Tor), Fakt `mt_ext_road_fixed`. R1-R7 PASS (tests/lab/runs/2026-12-08-ext-road.md). Funde: p_tib verlor gleichzeitige Einlagen (Deltas statt Abbild, MpProgress.gml); Anmeldung von Quest/Brief muss auf `game.title_entered` (sonst verwirft der erste Ladevorgang sie, `Inbox.gml:139`), Haken im Manifest. Grenze: Spenden im Labor per Op `dep`, nicht über die Kisten-Oberfläche. Wiederherstellung Labor 5: `backup-extroad` (Spielstände, mod_data, Einstellungen, mistria-mods, assets.zip), verglichen, gleich. Keine neue Absturzregel.

## 08.12.2026 – Erweiterung Scheibe 1, AP0 Zusammenführung (Zweig spike/ext-slice1)

Arbeitsbaum `~/.cache/mistria-wt/slice1`, Basis feat/rename-550 (00f116e). Gemergt (je erst durch `rename-mt.sh`, `--no-ff`): spike/ext-poc2, ext-map, ext-full-a, ext-full-b, ext-sprite, ext-road (dessen `tibc` verworfen, es gilt `p_tibd/p_tibr`).
- H3: Umwandler schreibt `Triggers` als TrellisPoints; K1 gemessen, Punkt aus eigener Karte gleich auf a und b (Ort 88, 220, 219); Rückfall nicht nötig. Versatz Tmx zu Spiel (+12, -13).
- M2: alle `zz_mt_*`-Gegenstände und Prototypen, Läden in `MpExtLaden.gml`. `forageables.toml` und `locations.toml` entfernt (AP4 braucht die volle Spielliste). M7: Kistenprüfung vor Anforderungsprüfung. Anmeldung auf `game.title_entered`. Fähigkeit `slice1:89`.
- Regel: `mp_lab_goto` nimmt die Ortsnummer (Stadt 84, zz_mt_area 88), nie den Namen (sonst Errors=1 im HUD).
- Fehlversuch: ohne Rezept an `zz_mt_brot` meldet das Spiel beim Start einen Fehler; Rezept ergänzt.
- Rauchprobe Labor 5 grün (tests/lab/runs/2026-12-08-slice1-ap0.md), Labor 5 aus `backup-slice1` zurückgesetzt, Unterschied leer.
- REFINE LATER: Sammelplatz-Zahl Stadt a 32 gegen b 64 klären; Spenden über echte Kisten-Oberfläche; Z2 gegen Start ohne Erweiterung messen.
Arbeitsbaum `~/.cache/mistria-wt/slice1`, Basis feat/rename-550 (00f116e). Gemergt (je erst durch `rename-mt.sh`, `--no-ff`): spike/ext-poc2, ext-map, ext-full-a, ext-full-b, ext-sprite, ext-road (dessen `tibc` verworfen, es gilt `p_tibd/p_tibr`).

## 08.12.2026 – Erweiterung Scheibe 1, AP1 Straße und Beispieldorf (Zweig spike/slice1-ap1, Labor 3)

- Platzhalterkarte `zz_mt_dorf` (Tiled `art/gebiete/mt_dorf/`), Umwandler mit Zustandsebenen (`State_*`, `--state`, `--extra-tab`, schreibt `fiddle/world_mod.toml`), Tor in zwei Zuständen, Quest `mt_s1_road` (Stufe 1 Betreten-Szene, Stufe 2 `supplied_items` mit Kiste am Punkt `mt_road_box`), Bauleiterin, zwei Szenen über das 4.8-Tor. Code in `mod/gml/MpExtDorf.gml`, Einhaken je eine Zeile in MpBoot.gml und MpMenu.gml.
- Gemessen (zwei echte Spiele): K1 bis K9 bestanden, Bericht `tests/lab/runs/2026-12-08-slice1-ap1.md`, Fotos `docs/ext-poc/slice1/ap1-*.png`. Renown 52 auf 62 genau einmal, aber erst nach dem nächsten Schlafen.
- Regel: Nie E auf eine Abgabekiste, solange die Quest nicht auf ihrer Kistenstufe steht (Absturz `Interact.gml:754`, Bericht `docs/ext-poc/slice1/ap1-crash-turnin-box-wrong-stage.txt`). Lab-Reset (`mp_lab_dorf reset`) lässt eine Kiste stehen, wenn die Quest gerade nicht aktiv ist.
- Regel: Der Boden vor der Bauleiterin hat keine Kollision. Für "E auf Bauleiterin" bei 148/300 stehen und nach oben schauen, nicht höher gehen, sonst gewinnt die Kiste (132/251).
- Beobachtung: Der Host-Spielstand kennt den Renown-Eintrag der Joinerin nicht; lädt der Host nach dem Tageswechsel, ist ihr Renown weg (MpProgress, alte Regel).
- REFINE LATER: Tor körperlich sperren (Kollisionspatch Stadt); Lab-Op `reset` soll die Kiste immer entfernen; Bauleiterin eigenes Standbild; Renown-Eintrag auch beim Host anlegen, wenn die Joinerin allein abgibt.
- Labor 3: Sicherung `~/.cache/mistria-lab3/ap1-pre/lab3-pre-ap1.tar` und `assets.zip.pre-ap1`; zurückgespielt und verglichen (Diff leer), Spiele und Relays beendet.

## 08.12.2026 – Erweiterung Scheibe 1, AP2 Figuren-Baukasten (Zweig spike/slice1-ap2, Labor 2)

Basis spike/ext-slice1 (2497fca). Drei Figuren aus einer Tabelle: Bauleiterin, Krämerin, Dorfälteste (`MpExtFiguren.gml`, `obj_mt_figur.gml`, `mod/fiddle/mt_ext/figuren.toml`, Gespräche `mt_s1_figuren.c.toml`, Bilder `mod/animations/NPCs/Mt*`).
- Tagesplan als reine Funktion der Spieluhr (`mp_exfg_state`); Herzen und Geschenke als Fakten `mt_s1_<fid>_<hp|td|gd|choice>_<h|j>`, Tageswerte als Tagesnummer. Python-Gegenprobe `tests/lab/ext-slice1/check_figuren.py` (alle 1201 Minuten, keine gesperrten Felder).
- Regel: Figuren müssen im Kreis-Modus mit `circle_size` aus `fiddle_get("interaction/npcs")` laufen; der Bbox-Modus mit der Fußmaske wird von der echten Taste nicht getroffen.
- Regel: Der Geist der Partnerin ist ein Interagierbares; Prüfspieler nie auf denselben Punkt stellen (Labor-Op `tp <fid> [dx]`, a -20, b +20).
- Regel: nie `mp_lab_goto` bei offenem Gespräch oder Fenster (Absturz der Joinerin, `ap2-crash-goto-in-conversation.txt`).
- Regel: Tageswechsel (Uhr über 25:55) nur aus dem Bauernhaus (goto 66); im Testgebiet startet das Spiel eine Nachtszene und beide Spiele stürzen ab (`ap2-crash-nextday-in-area.txt`).
- Labor-Ops: `mp_lab_exfg status|pos|day|tp|talk|gift|hp|hold|near|reset`; `hold <item>` legt einen Stapel auf Platz 9, wenn die Leiste voll ist.
- Rauchprobe Labor 2: F1 bis F7 bestanden (tests/lab/runs/2026-12-08-slice1-ap2.md), Labor 2 aus `backup-ap2` zurückgesetzt, Unterschied leer.
- Ungeprüft: Windows, dritte Spielerin, echter Neustart der Joinerin, Zeilenwechsel ab Herz 2 bei Krämerin und Ältester.
- REFINE LATER: Stimmungsporträts, echte Stimme; gehende Figuren über gemeinsame Uhr auf den Pixel gleich; `plan_vor`, Wegpunkte über ein Teilstück hinaus.

## 08.12.2026 – Erweiterung Scheibe 1, AP3 Gegenstände und Läden (Zweig spike/slice1-ap3, Labor 7)

Basis spike/ext-slice1 (2497fca). Fünf `zz_mt_*`-Gegenstände, zwei Läden (`MpExtLaden.gml`, `stores.toml`), Rezeptrolle, Haus `zz_mt_dorf_laden`. Bericht tests/lab/runs/2026-12-08-slice1-ap3.md, Fälle L1 bis L7 grün (Windows, Speichern und Laden im Gebiet offen).
- Regel: Stände auf Gras unter dem gesperrten Hausumriss (`point + 56`), im Umriss keine Eingabe. Kein `game.room_changed` bei Neustart im selben Ort: `mp_xl_tick` in `mt_frame` legt Stände und Tür an.
- Regel: Ankunft an einer Tür liegt auf der dem `player_direction` der Tür entgegengesetzten Seite, 8 px dahinter. Innentür am unteren Rand: `player_direction 270`.
- Regel: Rezeptrolle kaufen setzt nur `recipes_created`; gelernt wird mit E halten auf der gehaltenen Rolle, je Spielerin. Beim Kauf freie Beutelplätze, sonst fällt die Rolle zu Boden. Gold ist gemeinsam.
- Regel: Uhr nie rückwärts stellen (Tageswechsel, Raumneuladen). G versendet den ganzen Stapel. `noone` gibt es hier nicht und `instance_exists(-4)` wirft: `undefined` prüfen.
- Ein zusätzlicher Ort verschiebt die Fähigkeit `slice1:<LocationId.LEN>` (jetzt 90) und `mp_lab_goto` (Haus 89). Beim Zusammenführen mit Paketen, die Orte anlegen, neu messen.
- Lab-Befund: `stash bin` zählt doppelt (Lab-Artefakt); b's Beutel im Labor-Stand enthält `unknown_item` auf Platz 10 (Ursache nicht untersucht).
- REFINE LATER: Läden ins Haus verlegen (Stand drinnen am Punkt `mt_laden_point`), eigenes Icon, Haus mit echtem Innen-Tileset, Speichern und Laden im Gebiet prüfen, Fehlerprotokoll von `mp_xl_tick` auf einmal begrenzen.


## 08.12.2026 – Erweiterung Scheibe 1, AP4 Welt (Zweig spike/slice1-ap4, Basis 2497fca)

Eigener Arbeitsbaum, Labor 6. Kraut, Erz, Monsterplatz, Ortsmusik, Licht, Fisch, Tiere im Gebiet `zz_mt_area` (Ort 88); Host setzt Kraut und Erz beim Tageswechsel (`mp_w_tick` in `MpExt.gml`). Bericht: tests/lab/runs/2026-12-08-slice1-ap4.md.
- Regel: `mp_lab_role` nie zum Lesen aufrufen (Setter, setzt beide Rollen aus).
- Regel: `noone` gibt es in der Mod-GML nicht, `undefined` nehmen.
- Regel: E/Escape ohne offenes Fenster öffnet Bett, Speichern oder Pausenmenü; nach "I overslept..." genau einmal E.
- Regel: Angeln braucht gehaltenen Druck (0,15 s); Biss-Fenster etwa 0,5 s.
- Befund: Die Gebietskarte hat keine Wasserfläche (Boden gid 2869), Auswerfen dort geht nicht; Fisch deshalb am Hof-Fluss (Ort 32). Fischtest mit `mp_w_force`.
- REFINE LATER: Fisch im Gebiet (Wasserebene), natürlicher Fang prüfen, Vogelverhalten, Windows, Samen L10.

## 08.12.2026 – Erweiterung Scheibe 1, Zusammenführung 2, AP7 Einzug, AP5 Dorf-Quests (Zweig spike/ext-slice1, Labor 5)

- Zusammenführung von `spike/slice1-ap1..ap4`, Rauchtest bestanden: `tests/lab/runs/2026-12-08-slice1-merge2.md`.
- AP7: Figuren, Läden und Weltpunkte stehen im Beispieldorf (`MP_EXT_HOME "zz_mt_dorf"`, Ort 89); Punkte aus einer Tabelle `PT` in `art/gebiete/mt_dorf/make_dorf.py`. Testgebiet `zz_mt_area` bleibt (sonst ändert sich die Fähigkeit `slice1:<LocationId.LEN>`). Bericht `2026-12-08-slice1-ap7.md`.
- AP5: vier Dorf-Quests, Brett mit Rückfall (Älteste `mt_s1_jobs_offer`), Brief 2 (`mt_s1_letter2`), Herz-Szene über `MIST.request_scene`, gemeinsame Quest an zwei Platten (Fakt `mt_s1_done`). Code in `MpExtStory.gml`. Bericht `2026-12-08-slice1-ap5.md`, Q1 bis Q7 bestanden.
- Laborbefehle neu: `mp_lab_exs done <quest>` (Quest als erledigt eintragen), `mp_lab_exs status` liefert `l2` = [Anzahl Brief 2, davon mit genommenem Anhang].
- Regel: Quests aus Mod-Dateien erst in `CONTENT_REGISTRY.quests` schieben (`mp_exs_known_quests`), sonst "Quest does not exist".
- Regel: Fiddle liest Mod-Dateien doppelt, Listen kommen doppelt an und werden nach `quest_parse_file` gekürzt.
- Regel: `reset` der Herz-Szene löst sie sofort wieder aus, solange Herzen und Uhrzeit passen; vorher Herzen auf 10 setzen oder außerhalb des Fensters zurücksetzen.
- Regel: Während der Nachtzusammenfassung keine E-Taste und keine Laboraufrufe senden (b schlief doppelt, a hing auf "Waiting for ...").
- Regel: Nach einem Tageswechsel genau einmal E; `nextday` nur aus dem Haus (goto 66).
- Befund: Getrennte Einzel-Fertigstellung von `together` wird nicht nachgeholt, naiver Fix zahlt die gemeinsame Kasse doppelt.
- REFINE LATER: Nachholen der gemeinsamen Quest nach Wiederverbinden; Platten-Aussehen; Q6-Ortsbedingung messen; Brett nur im Dorf zeigen; Vorlagen von einem Werkzeug lesen lassen; Windows; dritte Spielerin.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-merge2`.

## 08.12.2026 – Erweiterung Scheibe 1, AP6 Härtung (Zweig spike/ext-slice1, Labor 3)

- Bericht `tests/lab/runs/2026-12-08-slice1-ap6.md`, Fotos `docs/ext-poc/slice1/ap6-*`. Bestanden: M1 Kartenseite, S1 Schlafen/Laden im Dorf, S2 Beitritt mitten in Reparatur und Quests, S3 Weltkopie im Dorf, V1b andere Erweiterung (Meldung, Rolle aus). V1a (Joinerin ohne Erweiterung): Host geschützt, Befund unten. V2: Spielstand nach der Freischaltung ohne Mod gibt "Invalid Save", kein Absturz, nichts repariert.
- Korrektur: `mp_wayb_map_links` setzt das Dorf an die erste Stelle des Nord-Pfeils der Stadt, weitere zugefügte Reiter hängen östlich; vorher war das Dorf bei zwei zugefügten Reitern nicht durch Blättern erreichbar.
- Regel: Nach `lab-up` auf a und b je einmal E vor `goto`/`tp` ("I overslept..." sperrt auch die Weltkopie der Joinerin).
- Regel: Mischversion = eigene Spielkopie mit eigenem `assets.zip` und eigenem `MISTRIA_LAB_HOME`; `tools/deploy.sh <Checkout>` mit `git archive` des alten Stands.
- Regel: Titelmenü ohne Mod hat sechs Knöpfe (Continue bei y 340), mit Mod sieben (y 294).
- Befund: Der Host schickt einer Joinerin ohne Erweiterung trotzdem die Weltkopie; sie schreibt danach einen Spielstand, den ihr Stand nicht mehr lädt. `mver` ist gleich (5.5.0) und fängt es nicht ab.
- REFINE LATER: Host schickt keine Weltkopie an einen Zustand ohne passende Fähigkeit (`mp_ext_partner_ok` vor dem Ausliefern fragen); Gegenrichtung (neue Joinerin an altem Host) messen; Beitritt mitten in `mt_s1_together`; Joinerin nach der Weltkopie auf den Aufbaupunkt gesetzt (sichtbar, kein Fehler).
- Wiederherstellung Labor 3: `~/.cache/mistria-lab3/backup-ap6` (zurückgespielt, Vergleich leer).

## 08.12.2026 – Erweiterung Scheibe 1, AP8 Gesamtlauf (Zweig spike/ext-slice1, Labor 5)

- Bericht `tests/lab/runs/2026-12-08-slice1-ap8.md`, Album `docs/ext-poc/slice1/ALBUM.md`, Fotos `docs/ext-poc/slice1/ap8-*`. Kein Quellcode geändert.
- Strecke auf einem Mitspielstand direkt nach der Brücke (Tag 52 bis 57, fünf Tageswechsel): Brief, Straße, gemeinsame Reparatur, Szenen, Tor, Dorf, alle Figuren je Spielerin, Herz-Szene, Läden (Kauf, Ladenzeit), vier Dorf-Quests, Brett, Kraut, Erz, Kartenseite, Speichern, Neustart, Beitritt. Alles bestanden, `err` leer, Fehlerzähler nach Neustart 0.
- Ausgangsstand (M5): `tests/lab/ext-slice1/start-state-ap8/` mit Prüfsummen.
- Regel: `mp_lab_dorf q` nie auf eine aktive Quest (setzt sie auf Stufe 0).
- Regel: nach `nextday.sh` kein E am Bett (zweiter Tageswechsel).
- Regel: Teleport nur in begehbare Felder (Dorf y 283 bis 300; Stadt nach `goto 84` zuerst `mp_lab_dorf tp 97,1064`).
- Regel: Ladenstand braucht Blick auf den Stand (`w` antippen) und `mp_xl_shop near zz_mt_kraemer -6,22`.
- Regel: Klickpunkte aus Fotos verdoppeln (Foto halbe Größe); Gespräch mit "Goodbye" schließen.
- Befund: Fakten `mt_s1_done` und `mt_s1_hello_done` lesen nach echtem Abschluss falsch (nichts im Mod liest sie).
- REFINE LATER: Fakten-Abweichung klären; Name der Partnerin in den Hinweisen; Host schickt Weltkopie an Joinerin ohne Erweiterung (aus AP6); Briefkasten zu Fuß; Rückfall-Aufträge des Bretts; Beitritt mitten in `together` und Herz-Szene; Windows; dritte Spielerin.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-ap8` (zurückgespielt, Vergleich leer).

## 08.12.2026 – Erweiterung Scheibe 1, Befunde-Nachbesserung (Zweig spike/ext-slice1, Labor 5)

- Commits (eine je Befund, HEAD c730f98): f4fbc10 B2 Reste des Spikes raus; 44f30e1 B1 Schalter "Extension (test)", Standard aus (enthält B9, Platzhalter `[Ari]`); a5ba8ac B3 Weltkopie nur an Partnerin mit gleicher Erweiterung; cec8d02 B5 Fakt `mt_s1_road_fixed` im Laden; eb0e73b B8 Kennung mit ItemId/ObjectId/Store-Längen; b738671 B10 nur Host/Solo schreiben Tageswechsel-Welt und Schalter; c730f98 B6 nur Host/Solo entscheiden together/hello, Nachholen schreibt nur den Fakt.
- AP8-Befund Partnername: kein Fehler im Mod. Im AP8-Bericht waren die Namen a und b vertauscht (a = "Ari", b = "Mia"); die Hinweise nennen die Partnerin richtig (`mp_partner.name`).
- Fakten-Abweichung: Das Labor-Kommando `done` und der alte Spike-Weg schlossen Quests ohne den Fakt zu schreiben. Echte Schreiber sind nur der Dorf-Schritt (together), der Hello-Schritt und das Nachholen des Hosts. Messung: `done mt_s1_hello` nur auf b, danach lesen a und b den Fakt `mt_s1_hello_done` nach unter 4 s, Quest auf beiden erledigt. Der Schreiber wurde nicht aus dem Log bestätigt (Zeile "[MT] exs: catch-up" nicht in log.txt gefunden).
- Smoke Labor 5: Schalter aus (zwei Spiele, Stadt): kein Brief, kein Tor, kein Dorf-Reiter, kein Pfeil, Errors=0. Schalter ein: Brief und Tor da.
- Regel: "Kein Tor" bei Schalter aus nur in der Stadt prüfen (zu Hause wird das Tor nicht behandelt, der Test beweist dort nichts).
- Regel: `mmapi a global.mp_ext` geht nicht ("receiver unresolved"); nur registrierte `mp_lab_*` nutzen. env.sh in jeder Shell-Zeile laden.
- Nicht gemessen: Fakten nach Speichern und Neuladen; Windows; dritte Spielerin; Mischversion 5.5.0/5.5.1; B4 (Zusammenführen) nicht Teil dieses Auftrags.
- REFINE LATER: Fakten-Persistenz messen; Log-Zeile des Nachholens im Log finden.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-fixes` (zurückgespielt, Vergleich leer, assets.zip 66880db1, `ext_test` weg).

### 08.12.2026 – Laborlauf Beta 4.9 (int/5.2-beta4.9, Labor 8)
- Bericht `tests/lab/runs/2026-12-08-b49.md`: TB-M (echtes Kistenmenü, gleichzeitig, Rückgabe `tibd_back`/`tibr_got` 1/1), TB-1, RL-1 (17 Runden, kein "player_id already in use"), K1, K5, K8 bestanden; kein Mod-Fehler, nichts geändert.
- Befunde: Menüanzeige hinkt dem Partner 0,6 bis 2 s nach (Daten stimmen). Ansehen der Brett-Quest (+20) wird erst nach dem Tageswechsel-Autospeichern verbucht: Laden des Tageswechselstands zeigt 52 statt 72, gleich auf beiden Seiten; Vergleich mit dem Spiel allein offen.
- Regel Labor: `e` wählt in Caldarus-Gesprächen und Tutorials nichts, dort Mausklick (Antwort 1, Next, Close). Den Titelweg Co-op braucht gestartete Relays (`lab.sh relay`), sonst "Co-op helper isn't running". `log.txt` vor dem Neustart sichern.
- REFINE LATER: Ansehen vor dem Autospeichern verbuchen (falls das Spiel allein es auch anders macht).

### 08.12.2026 – release/1.0 angelegt (S01, Labor 7)
- `release/1.0` zweigt von `feat/rename-550` (5.5.0) ab, nicht von 4.8 (4.8 und 4.9 sind live). `feat/v6-ingame` wurde mit `tools/rename-mt.sh prefix` auf einem Hilfszweig umbenannt und eingemergt. Ein direkter Merge gab 31 Konflikte; der umbenannte Verzweigungspunkt wurde per `-s ours` in beide Seiten gemergt, danach blieben 3 echte Konflikte (`MpManager.gml`, `MpLab.gml`, `BESTANDSAUFNAHME.md`).
- Geprüft: gmlcheck 28 Dateien, check-names 0/0, `make -C native/net test`, `dotnet test` 662 + 18. Rauchtest Labor 7: Titel, Koop verbunden (Mod 5.5.0), Brettquest 1550 auf 1590 bei beiden, Tageswechsel, Errors=0, `sleep_gate` und `joiner_day` in `perf.job_us`.
- Befunde: der Tageswechsel lief zweimal (Sommer 10 auf 12), sehr wahrscheinlich blind gesendete `e` auf dem Bett ("Requesting sleep"), Laborartefakt, nicht weiter untersucht. Der Labor-Spielstand von b enthält `mt_xf_herb` (Rest des ext-Spikes): ERROR-Zeilen beim Laden, nicht aus `release/1.0`.
- Regel Labor: kein blindes `e` auf dem Bett; `Escape` ohne Popup öffnet das Inventar und friert die Uhr ein.
- REFINE LATER: `mp_lab_prof take` liefert "off" ohne vorheriges Einschalten (Jobs stehen trotzdem in `mp_lab_session`).

### 08.12.2026 – S25 Abgabe nur auf den gesehenen Stand (Zweig v6/s25-quests, Labor 3)
- Fehler: ein offenes Abgabefenster hält das Quest-Objekt; ein Partnerereignis veränderte oder löschte es (doppelte Auszahlung, Etappe übersprungen, `bad object undefined` an der gelöschten Kiste).
- Fix: `mp_prog_on_quest_stage` legt ein neues `ActiveQuest` an (Zähler übernommen), `mp_hook_quest_progress` weist veraltete Objekte oben ab (Probe `quest_stale`, `ProgressOutput.NextStage` ist ein sicherer Nichts-Tun).
- Gemessen rot/grün: `tests/lab/runs/2026-12-08-s25.md` (TR1 bis TR3 rot ohne Fix, alle grün mit Fix; TR4, QS1 bis QS6, QS8, NT1, NT2 bestanden). Laborhilfen `mp_lab_qopen`, `mp_lab_qclick`, `mp_lab_qstat`.
- Regel Labor: `mp_lab_clock_stop` und `mp_lab_role` immer mit Argument; abgeschlossene Quests nie neu starten, erst aus `completed` nehmen; nach Quests kommt je Spieler ein Abschlussfenster (Escape).
- Ungeprüft: Regression QL/Q, QS7(a), echte Gleichzeitigkeit. Fest-Quests (Aufgabe 3) warten auf Tor E15.
- REFINE LATER: Hinweis „same quest step“ wurde nicht fotografiert; Bild QS8 ersetzen.
- Review 08.12.2026: Befund 2 (stumme Abweisung) behoben: Toast `quest_stale` ("This quest step is already done. Nothing was handed in."), Bild gesehen. Befund 3 (Eingang `st` ungeprüft) behoben: ganze Zahl von 1 bis Etappenzahl, sonst nichts; rot gemessen (1.5, 99999), grün. Befund 1 (Regression) gemessen: QL1, QL3, QL4, Q1, Q2, Q6 grün (`tests/lab/TESTS.md`, TR5/TR6). Befund 4 bleibt REFINE LATER. Offen: Q3, Q4, Q5, Q7, QL2, QL5, QL6, Story-Teil, QS7(a).
- Hinweis: nach einer Weltkopie beim Wiederbeitritt zeigt ein noch offenes Abgabefenster ebenfalls "already done" (Objekt ersetzt, Etappe gleich); nichts geht verloren.

## 08.12.2026 S05 Szenen-Warten (Zweig v6/s05-szenen, aus release/1.0)
- TP2b-Fix (Ankunft am Raumausgang) war schon in release/1.0; Labor 7: b landet neben der Wartenden (TP3).
- Neu: Ausweg „Play alone“ (E15). Nur die Wartende, nie ein Zeitablauf, einmal je Szene; Regel `scene_solo` (Stand-in `mp_scene_rule()`, S51 verdrahtet). `mp_scene_gate` gibt für die gewählte Szene "" zurück; gleiche Ausnahme in `mp_scene_rearm`, `mp_qhold_step`, `mp_scene_due_step`. Kein neues Ereignis: die Historie geht als `cutscene_seen_<id>` zur Partnerin.
- Regel: Popup-Fenster nie auf den Knopf-Rückruf allein verlassen: Esc kann das Fenster ohne Rückruf schließen; `close_callback` des Fensters setzen (PopupMenu.gml `on_close`).
- Regel Labor: `mp_lab_scene_rule` nimmt `on`/`off`, nicht `true`/`false`; der Labor-Auslöser wird nach „Play alone“ mit einem zweiten `mp_lab_trigger` neu gesetzt.
- Review 08.12.2026 (Befunde 1, 3, 4, 6 behoben, Code nur gelesen, Labor wegen NVIDIA-Treiberkonflikt nicht startbar): Fenster „Play alone“ einmal je Warten (`shown`, wie Teleport; kein 180-s-Wiederholen), Gate prüft `partner_here` vor `solo`, Teleport-Fenster mit `close_callback`, `mp_scene_solo_tick` in try (`mp_prog_err("scene_solo")`). Befund 2 (Joinerin wartet) als Fälle SW2b, SW4b, SW4c, SW4d, SD1b, TP6 angelegt, nicht gelaufen. Befund 5: S51 B1 muss `mp_scene_rule()` auf `mt_rule("scene_solo")` umstellen, ohne Lobby-Block Vorgabe aus.
- REFINE LATER: Rendezvous mit echtem Bewohner testen; Regel `scene_solo` in den Lobby-Block (S51).
- Bericht: `tests/lab/runs/2026-12-08-s05.md`, Fälle SW1 bis SW8 in `tests/lab/TESTS.md`.
- Zweiter Lauf 08.12.2026 (Labor 7, Stand 42c87dc, keine Codeänderung, nichts rot): ST1 bis ST5, ST8(b), ST10 bis ST12 ganz oder teilweise, TP2, TP4, TP6, L6a, SW2b, SW4b bis SW4d, SD1b, Neu-Bewaffnen mit echtem Auslöser grün; Bericht `tests/lab/runs/2026-12-08-s05-lab.md`, Fotos `docs/v6/s05/r2-*`. Herzen und Gold zählen bei einer Partnerin, die mitten in die Szene kommt, nicht doppelt (beide Richtungen).
- Nicht gelaufen oder nur teilweise: ST6, ST7, ST9, TP5, TP2 (eigene Szene, Bett, Ladebild), ST11 (Mine, Bett), ST8(a), SW8 mit echtem Bewohner, ST12 H1 und L9 bis L11, I9 ohne `inv.sh`. Offen: Renown der Joinerin nach dem Tageswechsel (bei a ein offener Eintrag, bei b keiner).
- Regel Labor: nach dem Halten setzt `mp_lab_trigger` den Auslöser nicht neu (zweiter Aufruf), echte Auslöser starten von selbst; `l.sh shot` nur mit absolutem Pfad; im Fenster „Play alone“ nach einer Pfeiltaste Rechts, dann E.
- TP4 in `TESTS.md` korrigiert: die Erinnerung ist ein Text-Toast nach etwa 120 s, kein zweites Fenster.
- Review-Nachlauf 08.12.2026 (zusammengeführt mit release/1.0 und `v6/s25-fest`, Labor 7, Relay von release/1.0): Befund 1 behoben (Relay-Banner „Mistria Together Relay“, Fälle liefen erneut), Befund 3 behoben (SW2b mit Quest-Szene: Gold, Quest, Renown auf beiden einmal), Befund 2 als Bedingung für PROD 1 festgehalten (S51 Pflichtpunkt B1: `mp_scene_rule()` liest `scene_solo` vom Host, bis dahin lokale Vorgabe „an“), Befund 4 und 5 offen (niedrig, Fälle in TESTS.md). Regel Labor: im Fenster „Play alone“ Rechts, Rechts, E (das erste Rechts fokussiert nur „Keep waiting“); der Ordner `/tmp/mrg` mit `l.sh`/`m.sh` zeigt auf den zusammengeführten Baum.

## 08.12.2026 S25 Aufgabe 3: Fest-Quests persönlich (E15), Zweig v6/s25-fest
- Gelesen: Poll, drei Applier (`p_qs`, `p_qg`, `p_qd`), `p_qc`, `p_ql`-Sender und Hinweis lassen Fest-Quests schon aus (4.8, `mp_ql_is_festival`). Zwei Lücken gefunden, nur aus dem Code, nicht im Spiel gezeigt: (1) die Quest-Fakten `quest_<q>_in_progress` / `quest_<q>_complete` (`QuestLog.gml:18,39`) liefen als Weltfakten über `p_fc` zur Gegenseite; (2) die Weltkopie der Joinerin (`mp_progress_snapshot_apply`) räumte ihr Questbuch leer und startete die Fest-Quest des Hosts.
- Änderung (`MpProgress.gml`, 31 Zeilen): `mp_prog_personal_rule` zählt die zwei Fakten einer Fest-Quest als persönlich; die Weltkopie nimmt Fest-Quests aus `active`/`done` des Hosts nicht an und stellt ihre eigenen (laufende Objekte, erledigte mit Zeit) wieder her (`mp_prog_festival_keep`/`_restore`). Der Bau des Schnappschusses bleibt (ältere Joinerin-Stände ändern sich nicht).
- Fälle FQ1, FQ1b, FQ3, FQ4 in `tests/lab/TESTS.md`. NICHT im Spiel gelaufen: die Grafik fiel aus (NVIDIA-Kernelmodul 620.73 gegen Bibliothek 620.85, gamescope: "vulkan: failed to find physical device"; `nvidia-smi`: Driver/library version mismatch) bis mindestens 15:41; Neustart des Host-PCs nötig. Kein Mod-Fehler.
- Regel: nach einem Systemupdate zuerst `nvidia-smi` prüfen, bevor ein Labor hochgefahren wird.

## 08.12.2026 S25 Aufgabe 3, Laborlauf (Labor 7, nach dem Neustart des Host-PCs)
- FQ1, FQ1b, FQ3, FQ4 im Spiel gemessen: grün mit d6b6c2f, rot mit 0269bac (Fakten der anderen Seite erreichen die Fest-Quest; Weltkopie setzt Etappe und Erledigt um). Kein Fehler, keine Mod-Änderung außer der Laborhilfe `mp_lab_qreset(q)` (Quest samt Fakten zurücksetzen). Bericht: `tests/lab/runs/2026-12-08-s25fest.md`.
- Regel Labor: ein offenes Quest-Abschlussfenster hält die Weltkopie zurück (`mp_apply_world` bleibt liegen), vor `mp_lab_resync` mit einem `Escape` schließen.
- REFINE LATER: Fest-Quest über den echten Festtag und Laden über den Titel im Spieltest.
- Review-Nachlauf 08.12.2026: zusammengeführt mit release/1.0 und `v6/s05-szenen`; FQ1, FQ3, FQ4 auf dem zusammengeführten Stand mit dem Relay von release/1.0 grün (Befund 7), Überschrift korrigiert (Befund 8). Offen (Befund 6): FQ5 Wiedereintritt am Festtag.

## 08.12.2026 – S06 Messlatte (Zweig v6/s06-messlatte, Labor 9)

- Gebaut: `tests/lab/inv.sh` (I1 bis I3, mit `--lab` I9 K1 bis K5, INV-SOLO, INV-NOMOD, neue ERROR-Zeilen) und `tests/lab/perf-lagen.sh` (elf Lagen, fest offen; Abbruch bei Auslagerung über null oder mehr als zwei weiteren Laboren, `--ignore-gate` markiert "NICHT VERGLEICHBAR"). Urteilsteile in Python mit Offline-Tests (`tests/lab/test_*.py`). Mod: nur Labor-/Messhilfen (`tick_hist` in `mp_lab_prof`, `mp_lab_clock_jump`, `mp_lab_shop`, `mp_lab_mine_enter`, `mp_lab_monster`, `mp_lab_god`, `mp_lab_goto_name`).
- Lauf und Fälle: `tests/lab/runs/2026-12-08-s06.md`, Funktionstest der Lagen `tests/lab/runs/2026-12-08-perf-funktionstest.md`, Fotos `docs/v6/s06/`. Grundmessung NICHT gefahren (Messfenster fehlte); sie steht aus.
- REGEL: nie `lab.sh cmd` (Spielkonsole) in einem Messskript; nie `mp_lab_clock_stop true <Sekunden>` (harte Uhr zerstört die Tageszeit des Labors). Der Debug-Agent antwortet bei zu großen Ergebnissen `"<too-large>"` (darum Zählung statt Tickliste).
- REGEL (Review-Nachlauf 08.12.2026): Eine Lage ohne Soll-Prüfung ist kein Messwert. Die erste Fassung maß "stadt" auf dem Hof (b lief von der Ankunft im Süden der Stadt zurück zum Hof; im Nordosten der Stadt liegt ein Szenenauslöser) und "werkzeug" im Wald (feste Zelle, nie Saat verbraucht), beides mit grünem Bericht. Jetzt prüft jede Lage Ort, Pause, Uhr und wirksame Aktionen (`mp_lab_at`, `mp_lab_tool_cycle`, `mp_lab_find_field`); Abweichung = Befund, Lauf "UNGÜLTIG" (Exit 4).
- REGEL: Nie zwei Läufe im selben Labor gleichzeitig. Ein hängengebliebener Lauf von mir (als `&` in einer endenden Shell gestartet, lief weiter) schickte b während eines zweiten Laufs an den Strand; die Befunde-Spalte meldete es (Ort nicht erreicht), die Zahlen dieses Laufs sind verworfen.
- REGEL: Das Säen nimmt der Aufruf an (`UseItemSuccess.RemoveLater` = 2), die Pflanze steht erst im nächsten Bild; `mp_lab_info` direkt danach zeigt noch nichts. Hacken auf bereits bearbeiteter Erde schadet nicht.
- Messwerte nur als Funktionstest (kein Messfenster, 20 bis 30 s je Lage, Host lagert 6 bis 8 GB aus, vier weitere Labore und die VM aktiv): werkzeug 2,17 ms Mittel (rot gegen K3, jetzt mit belegtem Aufbau: 177 wirksame, 0 fehlgeschlagene Aufrufe in 30 s), stadt 1,03 ms; Tageswechsel Tick max 428 ms, Bild max 1,63 s (`joiner_day`).
- REFINE LATER: Lage Fest bauen; Wasser mit Schwimmen und Angeln; Mine mit Schwerthieben (`mp_lab_hit slash` gibt es, die Zielwahl fehlt); I9-K1 über den Titel (nach S51 B2); INV-SOLO mit den Haken einzeln und frischem Solo-Start; p99 mit feinerer Auflösung als 100 µs, falls E21 es braucht; Grundmessung in einem angesagten Messfenster, zweimal hintereinander unter 20 % Abweichung; Aufgabe 4 (Windows-`pf`) und 5 (`fact_read`) offen; Wetter je Lage (der Lagenlauf lief bei Regen) und Tageszeit je Lage stehen im Bericht (Spalte Uhr), aber nur `stadt` erzwingt eine Zeit.

### 08.12.2026 – stab/5.5 chest-menu-open-drop-item-duplicated (Labor 8)
- Nicht reproduziert in 6 Läufen (Esc/e/Tasche, Menü 75 s offen, Ursprungsablauf), nichts geändert; Bericht `tests/lab/runs/2026-12-08-stab55.md`. Nur Holz-Dupe einmal gesehen; Verdacht Replay-Verlust bei gekürzter Ereignisliste (siehe Bericht). Kein Absturz, kein Hotfix.

### 08.12.2026 – stab/5.5 joiner-clock Nachbesserung (Labor 8)
- Review: die Erkennung des Host-Rücksprungs ging verloren, wenn sie im Takt des neuen Host-Texts nicht folgte. Jetzt gegen ihre eigene Uhr (`s.clk < CLOCK.time - MP_CLOCK_BACK`), `_host_back` entfällt. Labor grün (Bericht `tests/lab/runs/2026-12-08-stab55.md`). Regel Labor: `mp_lab_clock_stop 1` auf der Joinerin hält nicht (das Spiel löscht `time_stopped` selbst).

### 08.12.2026 – stab/5.5 scene-host-alone-after-host-restart (Labor 8)
- Ursache: nach einem Host-Neustart auf einem früheren Stand hat die Joinerin die Szene noch in ihrem Verlauf; `mp_scene_go_tick` verwarf den Start des Hosts als "already played here". Jetzt trägt `sgo` das Feld `fresh` (für den Absender noch nicht gespielt) und der Empfänger spielt die Szene dann mit. Rot und grün im Labor (`tests/lab/runs/2026-12-08-stab55.md`). Kein Absturz, kein Hotfix.
- Nachbesserung nach Review: `fresh` zählt nur beim Empfang durch die Joinerin (`mp_is_host()` geprüft), damit eine Szene, die nur sie auslöst, beim Host nicht zur Wiederholung in der Wahrheitswelt wird. Labor 8 grün in beide Richtungen.

### 08.12.2026 - stab/5.5 joiner-quit-loses-chest-takes (Labor 8)
- Ursache: der Beutel der Joinerin steht nur in ihrem eigenen Spielstand, die Kiste gehört dem Host. Entnahme (oder Einlegen) kam beim Host sofort an, in ihren Stand aber erst beim nächsten Speichern; beendete sie vorher das Spiel, fehlten die Gegenstände (beim Einlegen wären sie doppelt). Jetzt setzt jedes ihrer `cslot`-Ereignisse `mp_chest_save_due`; `mp_chest_save_tick` (MpDay.gml, im Sync-Takt) speichert ihren Stand, sobald das Menü zu ist und der Host alle `cslot` bestätigt hat. Rot und grün im Labor (`tests/lab/runs/2026-12-08-stab55.md`). Kein Absturz; Datenverlust nur für Gegenstände, hotfix=false. Offen: Host beendet ohne Speichern nach Entnahme der Joinerin (Kiste wieder voll, Gegenstand auch bei ihr).

### 08.12.2026 - stab/5.5 joiner-rejoin-lands-in-day-end-summary (Labor 8)
- Kein Fehler, nichts geändert: der Host stand schon in seiner Ohnmacht (Uhr ab 2:00, Szene und Tutorial vor seinem Tagesende-Menü, `zz` noch false); die Joinerin springt auf 2:00, fällt um und wartet laut Schlafsperre, bis er sein Tagesende-Bild erreicht (dann sofort frei). Host wirklich wach bei 1:40: sie bleibt wach, Uhr gehalten. Bericht `tests/lab/runs/2026-12-08-stab55.md`.

### 08.12.2026 - stab/5.5 chest-menu-partner-slot-not-redrawn (Labor 8)
- Ursache: `Inventory.deserialize` setzt Gegenstand und Anzahl, zählt aber `slot.updates` nicht hoch; ein offenes Kistenmenü zeichnet einen Platz nur neu, wenn sein `InventorySubscriber` einen geänderten Zähler sieht. Die Daten der Joinerin stimmten, die Anzeige blieb bis zum Wiederöffnen alt.
- Fix: das cslot-Ereignis (MpMutations.gml) zählt `updates` des geänderten Platzes. Rein Anzeige, kein Absturz, kein Datenverlust (hotfix=false).

### 08.12.2026 - stab/5.5 joiner-harvest-full-bag-item-goes-to-host (Labor 8)
- Kein Mod-Fehler, nichts geändert: das Spiel wirft jede Ernte als Bodenstapel an der Pflanze (`drop_item` in Interact.gml), unabhängig vom Beutel; der Boden ist geteilt (Regel „Ernte und Fallgut gehen an den, dessen Spielfigur zuerst in Reichweite ist“). Bei vollem Beutel kann die Erntende ihn nicht aufnehmen, der Magnet der nahen Partnerin nimmt ihn.
- Nur Abhilfe-Idee (REFINE LATER, Designentscheidung): Fallgut eines Erntenden mit vollem Beutel einige Sekunden für ihn reservieren. Neuer Lab-Helfer `mp_lab_crop_ripe`.

### 08.12.2026 - stab/5.5 scene-partner-free-during-host-morning-scene (Labor 8)
- Kein Mod-Fehler, nichts geändert: der Traum `the_unusual_tree_pt_2` ist eine lokale Szene im Tagesende; auf dem echten Weg (beide im Bett) wartet die Joinerin auf dem Tagesende-Bild ("Waiting for ..."). Frei wird sie nur mit der Konsole `new_day` auf einem Spiel, die die Bett-Regel umgeht.

### 08.12.2026 - stab/5.5 scene-started-host-alone-while-joiner-has-popup-open (Labor 8)
- Ursache: der Host startete die Szene, obwohl bei der Joinerin ein Fenster (Tutorial, Menü) offen war; ihr Start (`mp_scene_go_tick`) wartet auf das geschlossene Fenster, zählte dabei aber seine 600 Bilder ab und verfiel nach 10 s, sie spielte die Szene nie.
- Fix: neues Zustandsfeld `pw` (Fenster offen, `mp_scene_blocked`), `mp_scene_partner_here` wertet eine Partnerin mit offenem Fenster als nicht da (Host wartet wie sonst, Trigger wird neu gesetzt); ein wartender Start zählt nicht herunter, solange ein Fenster offen ist, und verfällt, wenn die Partnerin die Szene schon verlassen hat. Kein Absturz, kein Datenverlust (hotfix=false).

### 08.12.2026 - stab/5.5 scene-joiner-held-on-last-line-after-host-end (Labor 8)
- Ursache: der letzte Tap, der eine Szene schliesst, ist kein Zeilenwechsel und wurde nicht als Schritt gesendet (`mp_scene_lockstep_tick` sendet `iadv` nur bei neuer Zeile); die Partnerin blieb auf der letzten Zeile, bis sie selbst tippte.
- Fix (MpIntro.gml): endet eine Szene ohne Ueberspringen, sendet `mp_scene_lockstep_tick` einen weiteren `iadv` mit n+1; er wartet in `pend` hinter den Schritten, die die Partnerin noch liest, und schliesst ihr Fenster. Ueberspringen laeuft weiter ueber `iskip`.
- Nicht behoben: Rueckstand der Joinerin hinter einem schnell tippenden Host (bis 2 Zeilen, holt in wenigen Sekunden auf); das Spiel nimmt pro Fenster einen Tap erst nach dem Einblenden.

### 08.12.2026 - stab/5.5 joiner-crash-pathfinding-agent-wedding-day (Labor 8)
- Regel: nie den Zweig "trapped and will teleport" (PathfindingSubTree.gml:50) fuer eine Instanz ohne Laufweg erreichen lassen; `move_along_path` auf einer Agentin ohne `itinerary` wirft `bad object undefined` (PathfindingAgent.gml:60).
- Ursache: `mp_hook_map_path` liefert ohne Kartenweg ein Ersatzstueck, das am Ziel beginnt; steht die Bewohnerin als Instanz im Raum der Joinerin (Hochzeitsmorgen: Mitbewohnerin zu Hause, Zeitplan schickt sie 6:20 in den Laden), nimmt das Spiel den Fade-Zweig und ruft die Agentin, die noch nie gelaufen ist.
- Fix (MpHooks.gml): im Kein-Weg-Fall wird eine Instanz ohne Laufweg per `mp_npc_drop` entfernt, das Springen der Daten bleibt; Hilfe `mp_lab_npc_walk` (MpLab.gml) fuer den Nachbau.

### 08.12.2026 - stab/5.5 Nachbesserung map-path-Haken nach Review (Labor 8)
- Regel: nie `instance_exists` auf das Ergebnis von `instance_find` (undefined, wirft); erst `instance_exists(<Objekt>)`, dann `instance_find`. Nie `mp_lab_npc_walk` ohne den Koerper mitzusetzen: Daten und Instanz an verschiedenen Orten stoppen das Spiel mit "Database mismatch" (PathfindingUtils.gml:8).
- Befund (Review): das Entfernen lief bei jedem Kein-Weg-Fall. Fix (MpHooks.gml): nur wenn das Spiel den Sprungzweig nimmt (`_from.location_id != _to.location_id && _to.location_id != CURRENT_LOCATION_ID`, gleiche Pruefung wie PathfindingSubTree.gml:35/48).
- Zweiter Fund aus dem Laborlauf: die Bedingung `itinerary == undefined` war falsch. Hat die Bewohnerin schon einen Laufweg (vorher im Raum gelaufen), nimmt das Spiel im Sprungzweig `move_along_path` und stoppt mit "Database mismatch" (Daten sind schon am Ziel). Jetzt wird die Instanz im Sprungfall immer entfernt (Absturzbericht: docs/crashhunt/stab55-map-path-hook-walking-villager-database-mismatch-error_log.json).

### 08.12.2026 - stab/5.5 wedding-scene-runs-host-alone-joiner-free (Labor 8)
- Regel: nie eine eigene Szene der Partnerin (`MP_OWN_SCENES`) mit einer Figur daneben laufen lassen, die frei geht; die lange Szene (Hochzeit, Geburt) steht hinter einem Fenster ohne Knopf.
- Ursache: `wedding` und die drei Geburtsszenen stehen in `MP_OWN_SCENES` (starten im Aufwachen des Betroffenen, laufen nur in seinem Spiel: die Szene braucht seinen Verlobten, bei der Gegenseite waere es Juniper); das Tor liess sie ohne jede Wartestelle bei der anderen Spielerin, die Minuten frei herumlief.
- Fix (MpIntro.gml, `mp_own_wait_tick`, Text in eng.toml): meldet die Partnerin `cs` in `MP_OWN_WAIT_SCENES`, oeffnet das Spiel ein Fenster "Waiting for <Name>..." ohne Knopf (kein Esc, kein Klick weg). Es schliesst mit dem Ende der Szene, ihrem Weggehen oder Abbruch, einer eigenen Szene oder nach 20 min.

### 08.12.2026 - stab/5.5 gift-goes-to-partner-when-standing-close (Labor 8)
- Regel: die Prompt-Wahl des Spiels (`find_nearest_interactable`) hat keine echte Vorrangstufe: `selection_priority` (Bewohner 1) schlaegt nur Kandidaten, die VOR dem Bewohner in der Liste stehen; die Liste folgt dem Alter der Instanzen. Eine Partnerfigur, die nach den Bewohnern entstand (Raumwechsel, dann kommt die Partnerin), steht dahinter und gewinnt allein durch geringeren Abstand.
- Ursache: `obj_mp_ghost` (Geben, Kuss, Fragen, Antrag) gewann gegen einen Bewohner in Reichweite (12 px) sobald sie spaeter entstanden und naeher dran war; G und E gingen dann an sie, nicht an den Bewohner.
- Fix (MpPartner.gml `mp_ghost_yields`, obj_mp_ghost.gml): jede Bedingung der Figur fragt zusaetzlich, ob die Wahl des Spiels ohne sie einen Kandidaten mit hoeherer `selection_priority` ergibt; dann gibt sie nach. Waehrend der Frage beantwortet sie sich selbst mit "gibt nach" (`mp_gy.busy`), so bleibt sie aus der Probewahl. Kein Bewohner in Reichweite: Figur bleibt Ziel wie vorher.
- Laborhelfer `mp_lab_pick_target` (MpLab.gml): Wahl des Spiels, Kandidatenfolge und Abstaende.

## 08.12.2026 merge55b: Nachlauf zum Merge stab/5.5 (Zweig v6/merge-stab55)
- `release/1.0` (5d9245c) hineingeholt. Review-Befunde B1 bis B8 bearbeitet, Bericht `tests/lab/runs/2026-12-08-merge55b.md`.
- Haken `mp_hook_map_path` wieder wie `release/1.0` (Bewohnerin bleibt im Raum, auch bei Ziel in anderem Ort): Hochzeitstag-Probe auf dem reinen Haken war grün (frische und vorher gelaufene Instanz), die Entfernung des Körpers war nicht nötig. Neu nur `!IN_NPC_TIME_JUMP` für den Zeitsprung am Szenenende.
- Uhr der Joinerin geht nur zurück, wenn der Uhrtext des Hosts selbst zurückgeht (Laden eines früheren Stands); eigene Sprünge der Joinerin werden gehalten (K4).
- "Play alone" erscheint nicht und gilt nicht, solange die Partnerin mit offenem Fenster im Raum steht; eigener Toast "Waiting for {} to close their window...".
- Labor: `mp_lab_npc_put` (Daten einer Bewohnerin setzen). Regeln: `mp_lab_npc_put` + Raumwechsel kann stoppen, `mist run wedding` nie in der Stadt, `mp_lab_role` und `mp_lab_goto` nie ohne Argument.
## 08.12.2026 S51 Paket B1: Regeln des Hosts (Zweig v6/s51-lobby, aus release/1.0 dd7b378)
- Gebaut: Regeltabelle um `scene_solo` erweitert (`def` aus ohne Block, `hdef` an für einen neuen Host, `cfg` = Schlüssel in der Konfiguration), `mt_rules_from_config` / `mt_rules_to_config` / `mt_rule_valid` (rein, 103 Offline-Tests grün). Neue Datei `MpLobbyRun.gml`: der eine Automat der Sitzung (Host: frisch und laufend, Joinerin: liest den Host-Block), `lb` im Zustand (`mp_write_state`, Schlafzustand), `rules` und `sid` im Kopf der Weltkopie, Anwenden vor dem ersten Takt. `MpMenu.gml`: `mt_rule(key)` (ein Abfragepunkt), `mt_rule_set(key, value)` (nur Host, schreibt die Konfig, hebt `seq`), Zeilen „Sync villagers“ und neu „Allow Play alone“ (bei der Joinerin gesperrt, Wert des Hosts, Notiz „Only the host can change these.“; „Paused: …“, wenn der Host-Sync gestoppt ist). `mp_scene_rule()` liest `mt_rule("scene_solo")`: ohne Block aus (Pflichtpunkt B1, Review S05). Rolle wechselt: Automat und kopierte Regeln werden verworfen.
- Entscheidungen: (1) Die kopierten Regeln der Joinerin bleiben stehen, solange der Host nicht erreichbar ist (sonst verschwände „Play alone“ genau dann, wenn „isn't connected“ gilt); sie werden bei Rollenwechsel, bei einem Host ohne Block und beim Lesen eines neuen Blocks überschrieben. (2) `nsy` bleibt als Ist-Zustand neben `rules.npc` (Plan F7, Zustimmung offen). (3) Vorgabe eines neuen Hosts für `scene_solo` ist an (E15), ohne Block aus. (4) Die `sid` steht im Kopf der Weltkopie, geprüft wird sie erst mit B3.
- Gemessen im Labor 3: `tests/lab/runs/2026-12-08-s51.md` (LS1 bis LS8, ST1, SW2b; LS1/LS2 vorher rot auf dd7b378). Labor 3 zurückgespielt.
- Regel Labor: feindliche Zahlen als Text (`"@@nan$$"`, `"@@infinity$$"`, `"@i64@1$i64$"`) bleiben beim Lesen Text; `1e999` lässt sich mit dem Helfer nicht senden (`json_parse` bricht ab). Im Fenster „Play alone“ Rechts, Rechts, Rechts, E.
- REFINE LATER: „(paused)“ als Zusatz hinter dem Zeilennamen statt als Notiz; Lobby-Bildschirm (B2 bis B6); Beitrittsrecht (B7); Co-op-Reiter nach `mt_menu_refresh` bei Regeländerung neu zeichnen (die Haken laufen live, die Notiz „Paused“ wird nur beim Öffnen gebaut); Zeile „Invite code: undefined“ im Labor von a ansehen.
- Review-Nachlauf 08.12.2026 (S51 B1, zwei Reviews, kein HOCH): Behoben: (1) Regeln ohne Host: Entscheidung statt Uneinheitlichkeit, jetzt in `docs/PLAN-LOBBY.md` 4.2 und Fall LS9 (Host weg mitten in der Sitzung: letzte Regeln bleiben; kein Block je gelesen oder älterer Host: Vorgaben, „Play alone“ aus; neu gegenüber dd7b378, wo die eigene Konfig der Joinerin zählte). (2) Offline-Test für den Klebecode: `tests/gml/lobbyrun.test.js` (9 Fälle, Stubs über `load(pfade, stubs)` in `tests/gml/gml.js`): Setzen, Rollenwechsel, Gast-Block beim Host, Kopf nur als Joinerin, Fangnetz. (3) Weltkopie setzt Regeln nur bei passender `sid` (oder noch keiner gelesenen). (4) `mt_lobby_run_peer` und `mt_lobby_run_block` fangen Würfe ab (`mp_prog_err("lobby", ...)`), Signatur dann leer. (5) Zeile „Sync villagers“ der Joinerin bei älterem Host ohne Block: Wert aus `nsy`, keine „Paused“-Notiz (`mt_rules_known`; `mp_rules` bleibt dafür leer, wenn der Host keinen Block sendet). (6) `mt_rule` mit unbekanntem Schlüssel schreibt einmal eine Logzeile; Kommentar „Nothing calls it yet“ entfernt; TESTS.md zu `mp_lab_scene_rule`. Abgelehnt: Zwischenspeicherung beim Lesen (Messung: unter 50 Mikrosekunden je Aufruf mehr, 20 Aufrufe je Sekunde; siehe TESTS.md LS9-Nachlauf), Laborschalter `mp_lab_noblock` und `mp_lab_lb_fake` aus dem Sendepfad nehmen (nur über den Debug-Agenten setzbar, der an `debug_enabled` hängt; gleiches Muster wie `mp_lab_mv`). „Invite code: undefined“: Der Wert steht als Text „undefined“ in der Labor-Konfig (`join_code`), kein Fehler des Codes; die Zeile wurde in diesem Zweig nicht angefasst.
- Offen für den Nutzer (F7): „nsy geht im Block auf“ ist nicht umgesetzt, `nsy` bleibt neben `rules.npc`; Zustimmung steht aus.

## 08.12.2026 S49-2a: ihre Figur reist in Abschnitten zum Host (Zweig v6/s49-2a-figurteil, aus release/1.0 bbff798)
- Gebaut: Relay-Paketart 6 `FigurePart` (nur Joinerin zum Host, 256 KiB, 4/s mit Vorrat 16), Dateiübergabe `momi_mp/fh_out.json` und `momi_mp/fh_in.json` (Regel: wer schreibt, schreibt nur, wenn die Datei fehlt; wer liest, nimmt und löscht), Statusfeld `peer_key`. Mod: `MpFarmhandNet.gml` (Sendeplan, Prüfung beim Host, Warten am Tagesende und beim Speichern), Laborhilfen `MpLabFh2.gml`.
- Gemessen im Labor 2: `tests/lab/runs/2026-12-08-s49-2a.md` (HS4, HS5, HS6, HS7, HS10, HS17 grün). Labor 2 zurückgespielt aus `~/.cache/mistria-lab2/backup-s49-2a` (`diff -rq` leer, `assets.zip` f1d4f159d6084604).
- Regel: nach einem Neustart des Hosts bekommt eine verbundene Joinerin von allein keine Weltkopie, wenn das Relay des Hosts weiterlief. Der Host nennt darum seine Epoche im Zustand (`fhe`); sieht sie eine andere, sendet sie nichts und fordert die Kopie an (`mt_fhn_stale`).
- Regel: Zähler eines Teils mit fremder Epoche nie für ein Warten zählen (`seen` erst nach der Epochenprüfung).
- Regel Labor: das Spiel schreibt nur in seinen Datenordner (Abzüge dorthin, dann kopieren); `mp_lab_give` löst keinen Besitzwechsel-Blick aus; ein offenes Fenster oder ein Dialog bei b hält die Weltkopie auf (vor jeder Messung schließen); der Debug-Agent antwortet im Titel nicht; `mp_lab_stand 17 13` + `w` + `e` im Hof-Haus trifft das Tagebuch, `14 13` das Bett.
- Offen: `fh_salt` in `mp_control.json` (Steam-Schlüssel `s:`), Hinweise B6, HS11, HS21 im Spiel, Reihenfolge der Relay-Protokolldateien mit S55.
- REFINE LATER: Buch (86 % der Figur, 6 ms je Lesen) nur bei geänderten Anzahlen senden und Listen vor dem Vergleich sortieren (reist sonst nach jedem Beitritt neu); das große Paket (8,2 ms) auf mehrere Bilder verteilen.
- Nachlauf nach den Reviews (08.12.2026 abends): zwei HOCH und fünf MITTEL behoben, Tests zuerst rot; Labor 2 erneut (HS4 zwei Zeitpunkte, HS6, HS7, HS10), Zahlen im Abschnitt "Nachlauf" von `tests/lab/runs/2026-12-08-s49-2a.md`, Rohdaten `docs/v6/s49-2a/fix-*`. Labor 2 wieder aus `backup-s49-2a` zurückgespielt (`diff -rq` leer).
- Regel: den Transport ihrer Figur erst nach erfolgreichem Anwenden starten. Sonst schickt das Verlassen (`bye`) ihre eigene Figur über die des Hosts.
- Regel: kein Teil der Partnerin darf allein einen Plattenschreibvorgang auslösen. Erlaubt ist einmal je Speichern des Hosts, in derselben Epoche: ihr Morgenstand in die Datei des Nachtstands, ihre späte Antwort in die Datei eines Tagebuch-Stands mit Zeitablauf.
- Regel: zwischen ihrem eigenen Tageswechsel und der Weltkopie des Hosts (`mp_local_only`) sendet sie nichts; sonst kommen Teile des neuen Tags vor ihrem Morgenstand an.
- Regel: `seen` nie am Beutel allein hochzählen; abgelegt wird erst das Paar.
- Grenze (gemessen): Absturz ihres Spiels zwischen Griff in die Truhe und abgelegtem Paar kostet den Gegenstand; das Fenster endet 0,2 bis 0,6 s nach dem Ablegen im Beutel. Ein Gegenstand am Mauszeiger ist beim Host schon aus der Truhe.
- Regel (Ansage der Hauptsitzung 19:38, nach dem Merge d156950 nachgeholt): über Steam ist die selbst gemeldete Kennung nie der Schlüssel (ohne Salz kein Schlüssel, Teile verworfen); der Schlüssel einer Verbindung steht mit der ersten Kennung fest und wandert bei einem Kennungswechsel nicht mit. Rot gezeigt: nach dem Wechsel lag ein Teil unter der fremden Kennung in `fh_in.json`. `c:` bleibt der Weg für Labor und Adresse und ist dort selbst gemeldet (Grenze b).
- Bedingungen vor dem Einschalten von `farmhand` und vor `fh_salt`: (a) die Gegenrichtung der Schlüsselregel (erst `s:` mit fremder Kennung, dann das Opfer unter `c:`) schließen, HS11; (b) `c:` ist selbst gemeldet: eine Gegenstelle kann unter fremder Kennung eine vorhandene Figur überschreiben und je Epoche bis zu zwei neue Figuren ablegen; (c) der Mod schreibt `fh_salt` noch nicht, über Steam hat darum niemand einen Schlüssel und ihre Teile werden verworfen; mit `fh_salt` ein Salz aufnehmen, das nach der ersten Kennung kommt oder wechselt (Hofwechsel des Hosts); (d) `peer_key` steht voll in `mp_status.json` und hat keinen Leser: Plan angleichen oder Feld weglassen; (e) Kosten eines Höchstpakets (4 je Sekunde zu 256 KiB) beim Host messen.
- Zweiter Nachlauf nach den Reviews (08.12.2026 nachts, Labor 2, zwei echte Spiele): Tests zuerst rot (11 neue in `tests/gml/farmhandnet.test.js`), Zahlen im Abschnitt "Zweiter Nachlauf" von `tests/lab/runs/2026-12-08-s49-2a.md`, Rohdaten `docs/v6/s49-2a/fix2-*`. Labor 2 wieder aus `backup-s49-2a` zurückgespielt (`diff -rq` leer).
- Regel: der Zähler eines Teils darf höchstens 1 000 000 über dem zuletzt abgelegten liegen (`MT_FHN_REV_STEP`). Ein gültiges Teil mit dem Höchstzähler fror die Figur sonst dauerhaft ein, auch über das Speichern hinweg.
- Regel: ein Fenster, das an einer Marke der Gegenstelle hängt, braucht eine eigene Zeitgrenze des Hosts. `morn` gilt nur 60 s nach dem Nachtspeichern (im Labor kam der Morgenstand nach 5,6 bis 7 s); ein `morn` danach schließt die Datei wie jedes andere Teil des neuen Tags.
- Regel: der Host wartet nur auf ihre Figur, wenn sein Relay ihr einen Schlüssel gebunden hat (`peer_key` in `mp_status.json`, gelesen wird nur, ob er da ist). Ohne Schlüssel (Steam ohne `fh_salt`) kann nichts ankommen; vorher wartete jedes Tagesende 5 s.
- Regel: sie zählt die Teile, die sie dem Relay übergibt (`out`), der Host nennt im Zustand, wie viele er genommen hat (`fhg`). Fehlt 5 s nach ihrer letzten Liste etwas, gilt jeder Abschnitt als nicht gesendet und alles reist neu, höchstens 5-mal je Epoche. Im Labor: Liste gelöscht, 7,5 s später neu gesendet, 10,7 s nach dem Verlust alles abgelegt. Ein Teil, das der Host nicht ablegt (`store full`, `figure too big`), zählt bei ihm nicht.
- Regel (aus dem Labor, rot dann grün): ihr Zähler nach einer Weltkopie beginnt über allem, was der Host in dieser Epoche genommen hat (`mt_fhn_copy_rev`), nicht nur über der abgelegten Figur. Endet ihr Spiel zwischen Beutel und Werten, bleibt der Beutel beim Host liegen; ihr nächstes Spiel benutzte denselben Zähler noch einmal, der neue Beutel wurde abgelehnt und der alte mit ihren neuen Werten abgelegt (abgelegt 0 Rüben, bei ihr 9).
- Regel Labor: nie zwei Aufrufer zugleich am Debug-Agenten einer Instanz (`mmapi.py` neben einem laufenden `poll.sh`): der zweite bekommt die Antwort des ersten. Schnellablage im Truhenfenster ist der erste Knopf über dem Beutel (1216, 154); der zweite Knopf über der Truhe öffnet "Crafting Storage". Steht der Host auf dem Tagesende-Bild, antworten die Truhen-Helfer mit einem Fehler und eine neu beigetretene Joinerin bekommt ihre Figur erst am Morgen.
- Grenze (gemessen, HS4b): beim Ablegen in eine Truhe mit der Schnellablage ändern sich Beutel und Truhe in einem Zug. Die Truhe war beim Host 0,2 bis 0,4 s nach dem Klick geändert, das Paar 0,5 bis 0,7 s danach abgelegt; dazwischen hält der Host den Gegenstand in der Truhe und in ihrer Figur. Sechs Abbrüche (0,3 bis 0,9 s) trafen das Fenster nicht (dreimal kam nichts an, dreimal alles). Geht ihr Paar verloren und endet ihr Spiel, bevor sie neu sendet, ist der Gegenstand doppelt (nachgestellt: 9 Rüben zu 18). Beim Ziehen mit der Maus reist das Paar schon beim Aufnehmen; dort droht Verlust, nicht Doppelung.
- Bedingungen vor dem Einschalten von `farmhand`, Fortsetzung: (f) Truhenänderung und Paar gehören zusammen: der Host soll ihre Truhenänderung erst mit dem Paar anwenden, das sie trägt (oder umgekehrt), sonst bleiben Verlust (Herausnehmen) und Doppelung (Ablegen) bei einem Absturz im Fenster; (g) `Drain` beim Verlassen schickt bis zu 32 Teile gegen einen Vorrat von 16, und nach `bye` sendet niemand neu; (h) Ablehnungen im Spiel-Log des Hosts drosseln (bis zu 4 Zeilen je Sekunde). Zu (d): `peer_key` hat jetzt einen Leser, der nur prüft, ob er da ist.
- REFINE LATER: Paar als ein Paket senden (schließt die 0,25 s zwischen Beutel und Werten); ihren ersten Blick auf `fhg` nicht als Ausgangswert nehmen, wenn der Zustand des Hosts beim Start fehlt; nach 5 Wiederholungen einen Hinweis zeigen (B6).
### 08.12.2026 - stab/5.5 animal-festival-joiner-ceremony-alone (Labor 8)
- Regel: nie eine Szene, die den Zustand der Spielerin liest (`get_small_animal_tier`: eigenes Tier), als gemeinsame Szene laufen lassen; sie gehoert in `MP_OWN_SCENES` und, wenn lang, in `MP_OWN_WAIT_SCENES`.
- Ursache: `the_animal_festival` stand in keiner der beiden Listen; die Abgabe der Joinerin bekam das Tor "go" (Host frei), ihr `sgo` ging ohne `fresh` (Szene stand schon im Verlauf), der Host ueberspringt sie als schon gespielt: sie lief nur bei ihr, ohne Wartefenster beim Host. Die Szene waehlt Platzierung und Texte nach dem eigenen Tier, jede Spielerin gibt ihres ab.
- Fix (MpIntro.gml): `the_animal_festival` in `MP_OWN_SCENES` und `MP_OWN_WAIT_SCENES`: beide Abgaben laufen nur im Spiel der Abgebenden, die andere steht hinter "Waiting for <Name>...".
- Laborhinweis: die Szene liest die Weltfakten `small_animal_festival_name` und `small_animal_festival_type` (setzt das Auswahlfenster am Stand); fehlen sie, stuerzen beide Spiele im Textfeld ab (Laboraufbau, kein Mod-Fehler).

### 08.12.2026 - stab/5.5 quest-both-toast-without-double-turn-in (Labor 8)
- Ursache: `mp_prog_qown_settle` zeigte den Hinweis `quest_both` immer, auch wenn nichts zurueckzugeben war: bei einer Etappe ohne Gegenstaende und Gold, die beide Spieler selbst weiterschalten (Szene ohne Halten, Brief), steht dort "Your items and gold are back" ohne Wirkung. Das Zurueckgeben selbst war richtig.
- Fix (MpProgress.gml): Hinweis nur, wenn `_rec.items` oder `_rec.gold` etwas zurueckgeben. Regel: ein Hinweis verspricht nie mehr, als die Funktion tut.

### 08.12.2026 - stab/5.5 ghost-adjacent-blocks-station-e (Labor 10)
- Regel: ein Ziel der Prompt-Wahl ohne E-Aktion (die Partnerfigur) darf kein Ziel mit E-Aktion verdraengen; `find_nearest_interactable` waehlt nur nach Abstand, der E-Druck geht dann ins Leere.
- Ursache: `obj_mp_ghost` hat nur Throw/SecondaryInteract; stand sie naeher als Kueche, Werkbank, Tuer oder Truhe, gewann sie die Wahl und E tat nichts.
- Fix (MpPartner.gml `mp_pick_takes_interact`, `mp_ghost_yields`): die Figur gibt auch nach, wenn die Wahl ohne sie eine verfuegbare E-Aktion hat. Preis: Kuss/Geben direkt an einer Station nicht mehr, die Station hat Vorrang.

### 08.12.2026 - stab/5.5 joiner-summon-rain-no-rain (Labor 8)
- Regel: ein Regenzauber der Joinerin gilt fuer sie bis zum Raumwechsel wie im Solospiel (Weather.on_room_start beendet ihn); der ruhige Host-Wert darf ihn nicht sofort ueberschreiben.
- Ursache: das Wetter-Nachziehen der Joinerin (`MpManager.gml`, Ende von `mp_read_state`) setzte `WEATHER.weather` zurueck auf den Host-Wert, sobald er abwich, auch mitten im Zauber (`WEATHER.under_spell`); das Giessen (`water_all`) lief vorher einmal und kam per Weltereignis an.
- Fix: das Nachziehen laesst sich waehrend `under_spell` aufschieben; Vorhersage (`wfc`) wird weiter uebernommen. Preis: der Host sieht den Regen der Joinerin nicht (Wetter bleibt Host-Wert), der Zauber des Hosts erscheint weiter bei beiden.
- Aufrufer: einzige Stelle, die der Joinerin das Wetter setzt (grep `set_weather` im Mod; MpWorld setzt nur beim Laden).

### 08.12.2026 – Abnahme Scheibe 1, Schalter aus (Zweig spike/ext-slice1, Labor 5)
- Bericht `tests/lab/runs/2026-12-08-slice1-acc-off.md`, Status `docs/ext-poc/STATUS-SLICE1-ACC-OFF.md`, Fotos `docs/ext-poc/slice1/acc-off-*.png` (Hauptordner, nicht im Zweig). Code unverändert.
- Schalter aus solo und Co-op: kein Brief, kein Tor, kein Dorf-Reiter, keine Figuren, Tageswechsel gut. Z2: LocationId 88 auf 90, ItemId 2733 auf 2739, ObjectId 1815 auf 1817, Store 17 auf 19, keine Vanilla-Nummer verschoben. K3 bis K5 bestanden.
- Befund 1: Titelweg Co-op hängt schalterunabhängig seit B3 (`mp_world_tick` wartet auf `mp_ext_partner_ok`, die Joinerin im Titel schreibt keinen Zustand, `mt_title_wait_state` wartet auf `mp_apply_world`). Umweg: b Back, dann Continue. Nicht behoben.
- Befund 2 (V2): Stand 5.5.1 mit Schalter aus ohne Mod geladen gibt "Invalid Save" (25 zz_mt-Stellen im Stand: Orte, Läden, had_item_*); Stand 5.5.0 lädt. Beide Dateien unverändert. Die Prüfsummenwarnung kommt bei beiden.
- Regeln Labor: `mp_lab_role` ohne Argument setzt aus; `mp_lab_dorf` nie während der Nachtauswertung; Konsole `add_item <id> <n>`; `mp_lab_story` braucht vier Argumente; `nextday.sh` kann zwei Nächte laufen.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-accoff` zurückgespielt, Vergleich leer, assets.zip 66880db1.
- REFINE LATER: Titel-Joinerin sendet `ext`-Schlüssel (oder Host sendet bei bekannter Titel-Joinerin); Abwehr, dass ein Stand mit Mod-Daten ohne Mod "Invalid Save" meldet (nur Hinweis ans Spielervolk).

### 08.12.2026 – Scheibe 1, Runde 2 (Zweig spike/ext-slice1, Labor 5): Erweiterung als eigenes, freiwilliges Paket
- Bericht `tests/lab/runs/2026-12-08-slice1-r2.md`, Status `docs/ext-poc/STATUS-SLICE1-R2.md`, Fotos `docs/ext-poc/slice1/r2-*.png` (Hauptordner, nicht im Zweig). Commits (eine je Befund): ebefd3d F1, 34add3e F2, d27e3a2 F6, a83e611 F7, f6c65a3 F3 bis F5, 8b9cf2f Auslieferung unter extras/. HEAD 8b9cf2f.
- Entscheidung: Paket MACHBAR (ja). MOMI 0.18 lädt einen zweiten, reinen Datenordner (`MistriaTogetherExt`) neben dem Hauptmod: "2 mod(s) installed", Compile-Tor OK. Ohne ihn "1 mod(s) installed", Aufzählungslängen 88/2733/1815/17 (Stand 5.5.0), Ext-Kennung "none:...". Mit ihm 90/2739/1817/19, Kennung "slice1:...".
- Paketmarke im Spiel: `fiddle_get("mt_ext/figuren")` (`mp_ext_pkg()`). Ohne Paket: Dorf-, Figuren- und Weltcode aus, Schalter "Extension (test)" grau mit Hinweis, `mt_ext_test_enabled()` falsch.
- Auslieferung: Paket liegt unter `extras/MistriaTogetherExt` (nicht im Mods-Ordner); Setup mit `--ext` (Linux) bzw. `-Ext` (Windows), Uninstall entfernt beide. `tools/deploy.sh --ext` für das Labor, ohne `--ext` wird der Paketordner entfernt.
- Regel: MOMI hat keine Abhängigkeitsangabe. Ein Paket ohne Hauptmod lädt als tote Daten; Uninstall muss beide entfernen.
- Regel: Ein Stand, der MIT Paket gespeichert wurde, meldet ohne Paket "Invalid Save" (zz_mt-Einträge). Ein Stand ohne Paket (0 zz_mt) lädt mit und ohne Mod (Test: Vanilla-Spiel lädt ihn, Log "Finished load", kein Fenster).
- Regel Labor: Bei abweichender Ext-Kennung setzt die Joinerin ihre Rolle auf aus; nach `mp_lab_ext_fake real` muss `lab.sh role b join` neu verbinden (out.json der Joinerin steht solange).
- Regel Labor: Ereignisse sichtbar machen mit `mp_lab_ev_spam 3` auf dem Host, dann `evs` in dessen `out.json` lesen.
- F9 (nur dokumentiert, nicht behoben): Schalter ein, dann aus: Quests, Barren und Brett-Einträge bleiben bis zum nächsten Morgen.
- F8/B11: Umbenennung Schritt A wandert nach 5.5.3 (Entscheidung 08.12.2026 23:30, keine Einbahnstrasse im Paket mit der Erweiterung; 5.5.2 packt mit den alten Buendel-Schluesseln); 5.5.1 nutzt die 4.x-Bündelschlüssel (Vermerk in `plans/rename-mistria-together.md`).
- Bekannte Grenzen: Ein Partner mit 5.5.0 wird vom Host der 5.5.1 nicht getrennt (der Host sendet nur keine Ereignisse); 5.5.0 und 5.5.1 sperren sich gegenseitig, auch ohne Paket; das Bündel aktualisiert das Paket nicht von selbst.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-r2` zurückgespielt (a-data, b-data, mistria-mods, assets.zip 66880db1), Vergleich leer.
- REFINE LATER: Paket-Version im Hauptmod prüfen (Hauptmod 5.5.1 mit altem Paket); Windows-Setup mit `-Ext` im echten Windows testen; Hinweis im Spiel, wenn nur das Paket ohne Hauptmod liegt (toter Ordner).

### 08.12.2026 – Abnahme 5.5.1 mit Ext-Paket (Zweig spike/ext-slice1, HEAD fc38a78, Labor 3)
- Bericht `tests/lab/runs/2026-12-08-slice1-acc2-on.md`, Status `docs/ext-poc/STATUS-SLICE1-ACC2-ON.md`, Fotos `docs/ext-poc/slice1/acc2-on-*.png` und `acc2-off-*.png` (Hauptordner).
- Ergebnis: Einspielen, Schalter aus (0 `zz_mt` im Protokoll), Schalter an, Titelweg Co-op, Brief (Abkürzung `mp_lab_dorf mail`), Szene 1, Tor, Reparatur mit echtem Truhenmenü (Kiste 20/20), Bauleiterin, Szene 2, Läden (Krämer kauft, Schmied um 16:30 geschlossen), Schlaf, Neuladen: bestanden. F6 und F2 bestanden (Host: "ext mismatch", "world copy not sent"; Stand der Joinerin byteweise gleich, Prüfsumme 711a0aac5229d88e).
- Regel Labor: `hold.sh` nimmt Sekunden (400 statt 0.4 hielt die Taste 6 Minuten); `mp_lab_role` nie ohne Wert (setzt aus).
- Regel Labor: Läden zum Stand mit `mp_xl_shop near <store> -6,22`, Taste hoch 0.25 s, dann E; Ansehen der Quest erscheint erst am Morgen danach.
- Regel Labor: Nachweis "Weltkopie gesendet" im Host-Spielprotokoll: "world snapshot written"; "world copy not sent" bei abweichender Ext-Kennung.
- Befunde (nur dokumentiert): Host zeigt nach F6 "Reconnecting..."/"Waiting for partner" ohne Grund; Brief-Anrede und Hinweisnamen vertauscht; Sprechername Foreman/Adeline wechselt; Uhr b 10 Minuten hinter a nach Neuverbindung (Spur stab55).
- Wiederherstellung Labor 3: `~/.cache/mistria-lab3/backup-acc2` zurückgespielt (a-data, b-data, mistria-mods, assets.zip 6e4e437a), Vergleich leer.
- REFINE LATER: Host-Hinweis bei Ext-Abweichung mit Grund; Brief natürlich abwarten; Schmied im offenen Zustand; Namen in Hinweisen auf Partner statt eigenen Namen.

### 08.12.2026 – Scheibe 1, Abnahme ohne Erweiterungspaket (Zweig spike/ext-slice1, Labor 5)
- Bericht `tests/lab/runs/2026-12-08-slice1-acc2-off.md`, Fotos `docs/ext-poc/slice1/acc2-off-*.png` (Hauptordner). Code fc38a78 unverändert.
- Bestanden: Titelweg Co-op dreimal (Load Game, Continue, New Game), Solo, Z2 (Längen 88/2733/1815/17), Almanach und Kochmenü ohne Platzhalter, neuer Stand 0 `zz_mt`, V2 (Vanilla-Spiel lädt Neuspiel- und Autospeicherstand ohne Paket, "Finished load"), K3 bis K5.
- Mischversion 5.5.0/5.5.1 beide Richtungen ohne Absturz, nicht zu zweit spielbar. Host 5.5.0: Joinerin 5.5.1 bekommt die Welt, fällt dann auf Rolle aus, Host "Reconnecting…". Host 5.5.1: Joinerin 5.5.0 wartet unbegrenzt auf "Connected. Waiting…".
- Regel Labor: Kochmenü ohne Küche per `mp_xl_shop cook` öffnen; E am Kamin zündet nur das Feuer. Vanilla-Kopie hat Titelknöpfe bei Load Game y 582.
- Regel Labor: zweite Spielkopie (eigenes HOME, eigener `MISTRIA_LAB`, gleicher Port 7782, Relay je Version) für Mischversionstests; 5.5.0 per `git archive 4ab804b`.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-r2` zurückgespielt (a-data, b-data, mistria-mods, assets.zip 66880db1), Vergleich leer.
- REFINE LATER: Versionshinweis für eine Titel-Joinerin mit anderer Version (Richtung Host 5.5.1, Joinerin 5.5.0); sichtbaren Hinweis beim Rückfall der 5.5.1-Joinerin prüfen.

### 08.12.2026 – Scheibe 1, Befund M1: Joinerin prüft den Host im Titel (Zweig spike/ext-slice1, Labor 5)
- Bericht `tests/lab/runs/2026-12-08-slice1-m1.md`, Status `docs/ext-poc/STATUS-SLICE1-M1.md`, Fotos `docs/ext-poc/slice1/m1-*.png` (Hauptordner, nicht im Zweig). Nur `MpTitle.gml`.
- Ursache: die Joinerin im Titel las nie die `remote.json` des Hosts; bei anderer Erweiterung wartete sie stumm oder nahm die Weltkopie. Jetzt: `mt_title_host_verdict` vergleicht `ext`; bei Abweichung Kopie löschen, Rolle aus (einmal), Text `ext_mismatch`; "bereit" erst nach gleichem `ext`.
- Gemessen: 5.5.0-Host gegen 5.5.1-Joinerin rot vor, grün nach der Änderung; Paket/ohne Paket in beide Richtungen Hinweis; gleiche Erweiterung spielt (mit und ohne Paket), Errors=0. 5.5.0-Joinerin gegen 5.5.1-Host bleibt stumm (nicht behebbar).
- Regeln Labor: Mischversionen in zweiter Laborkopie (`mistria-lab5x`, eigenes HOME, 5.5.0 aus `git archive 4ab804b`). `mp_lab_role` ohne Argument setzt aus, nie zum Lesen nutzen (Status aus mp_status.json). `show_debug_message` landet in `<labor>/<instanz>/gs.out`, nicht in log.txt. Labor-Relay bleibt nach Rolle aus "verbunden": Schleifen mit einer Marke schützen.
- Wiederherstellung Labor 5: `~/.cache/mistria-lab5/backup-m1` zurückgespielt, Vergleich leer, assets.zip 66880db1.
- REFINE LATER: Host-Hinweis, wenn eine Joinerin mit anderer Kennung beitritt (hilft auch gegen 5.5.0-Joinerinnen).

### 09.12.2026 - stab/5.5 Runde 8 Lange Sitzung (Labor 8, nichts am Code geaendert)
- Lauf: HEAD 41a8672 eingebaut, Start `backup-stab55`, 7 Naechte am Stueck (Sommer 1 bis 8) mit echten Tasten und Mausklicks (Axt, Schwert, Hacke, Giesskanne, Ernte, Gehen, Tuer, Bett), Laborbefehle nur zum Hinfuehren (`goto`, Aufstellen vor dem Ziel, Saat). Beide Spieler je Tag in 6 bis 8 Raeumen, Schlafen echt im Bett (a legt sich zuerst, dann b), Tagesende per "Next Day" angeklickt, Nacht ohne Laborbefehle.
- Regel (Laborfehler, kein Mod-Fehler): nie `goto` waehrend `adeline_quest_board` laeuft (Absturz "Unexpected NpcId: aqb_ari_at_board", Std.gml:43); die Szene vor jedem weiteren `goto` zu Ende klicken. Nie E druecken, solange ein Spieler im Bett auf die Partnerin wartet (E steht ihn auf, die Nacht beginnt dann erst um 2:00 durch Ohnmacht, danach "I overslept...", 10:00).
- Messwerte (Spiele plus Swap, 57 min Mess-Zeitraum, Rechner stark belegt): a 2893 -> 2940 MB, b 3048 -> 3050 MB; Relay 80 bis 95 MB; Spielprotokoll a 32 -> 84 KB, b 44 -> 120 KB; mod_data 2.0 MB, Spielstaende unveraendert. Bildzeit Maximum mitten am Tag 150 bis 670 ms (Raumwechsel), beim Tageswechsel 1.4 bis 1.6 s auf beiden Seiten, `tick_us` Mittel 420 bis 1260 us. Fehlerzeilen: a 0, b 2 (je einmal Fundstellen-Fehler Archaeology.gml:198 am Morgen von Tag 3 und 4, bereits bekannt). MMAPI-Kopfzeile Errors=0 bis zum Ende, kein Absturz, keine Abweichung zwischen a und b bei Uhr, Wetter, Geld, Pflanzen und Bodengegenstaenden.

### 09.12.2026 - stab/5.5 joiner-stuck-ahead-after-host-loads-older-save (Labor 8)
- Fehler: Laedt der Host mitten in der Sitzung einen aelteren Stand (Titel, Load Game), bleibt die Joinerin im spaeteren Tag mit eigener Uhr, beide zeigen "online".
- Ursache: `mp_joiner_day_tick` (MpDay.gml) las `host_cal < CALENDAR.time` immer als "eigene Ohnmacht, auf den Host warten"; ein zurueckgesetzter Host kam nie wieder auf ihren Tag.
- Fix: Ist der Host-Tag aelter als der zuletzt uebernommene Weltstand (`mp_synced_cal`), hat er einen frueheren Stand geladen: die Joinerin geht mit (Kalender, Uhr, neue Weltkopie), ohne Tage abzurollen und ohne Autosave ihres Standes. Eigene Ohnmacht (Host-Tag nicht aelter als `mp_synced_cal`) wartet weiter.

### 09.12.2026 - stab/5.5 joiner-left-lying-in-bed-after-host-reload (Labor 8)
- Fehler: Die Joinerin liegt im Bett-Warten (`global.mp_bed_wait`, "zw"), der Host laedt per Titel/Continue einen frueheren Stand desselben Tages: ihre Uhr geht mit dem Host zurueck (MpManager.gml, `MP_CLOCK_BACK`), sie liegt aber weiter im Bett, ohne Hinweis, bis sie sich bewegt.
- Ursache: Der Rueckgang der Uhr beendete das Bett-Warten nicht; das Warten galt der Nacht der Welt, die der Host verlassen hat, und endet sonst nur bei Partner im Bett/weg oder 1:50. Dazu: `mp_bed_wait_end` stellte sie nicht zurueck, sie blieb auf der von `mp_bed_side_tick` auf die Matratze geschobenen Stelle und steckte nach dem Aufstehen in der Bettkante fest.
- Fix: `mp_read_state` (MpManager.gml) beendet beim Uhr-Rueckgang das Bett-Warten (`mp_bed_wait_end`); `mp_bed_wait_end` (MpDay.gml) setzt sie vorher auf `player_wake_position()`. Weitere Aufrufer von `mp_bed_wait_end`: Aufstehen per Taste (mp_bed_wait_tick), Schlafen-los (mp_bed_wait_tick), Menue (MpMenu.gml:264): sie profitieren vom Zuruecksetzen.
- Nicht erreichbar im Labor: Host laedt einen Stand eines frueheren TAGES (Load Game): Verlaesst der Host den Titel laenger, gilt er als weg (`mp_partner_lets_bed_go`), die Joinerin schlaeft vorher ein; der Zweig `mp_joiner_day_tick` (Rewind) beendet das Warten nicht.

### 09.12.2026 - stab/5.5 Review-Befunde zu joiner-left-lying-in-bed-after-host-reload (Labor 8)
- Befund 3 (behoben): `mp_read_state` beendet das Bett-Warten beim Uhr-Rueckgang nur noch, wenn Dummy gelandet ist (`.seen`); sonst loescht `mp_bed_wait_end` das Warten, ohne sie zurueckzusetzen, und das spaete Dummy sperrt sie im Bett (Warnung in `mp_bed_wait_tick`).
- Befund 4 (behoben): `mp_bed_wait_end` setzt x/y nur, wenn die Aufwachstelle im aktuellen Raum liegt (ohne Bettknoten liefert `player_wake_position()` eine Stelle in PlayerHome).
- Befund 2 (Berichtigung): Der Versatz 6 px gilt nur im Einzelbett (`_off = Double ? 10 : 6`). Das erste Labor lief im Einzelbett. Jetzt auch im Doppelbett getestet (Labor 8, Doppelbett per `mp_lab_write basic_double_bed_walnut`): Joinerin liegt bei x=186 (Mitte 176 + 10), nach Host-Laden Stand 176/196, frei beweglich.
- Befund 1 (abgelehnt, gemessen): Aufwachen am Morgen nach gemeinsamer Nacht im Einzelbett mit dem Stand vor dieser Aenderung: Host steht bei x=114 (Mitte - 6), Joinerin bei x=150, y=124; beide laufen frei (d, a, w; s stoppt nach 1 px am Fussende wie im Solospiel). Kein Festhaengen, darum keine Rueckstellung in `mp_bed_side_tick` (die Verschiebung in x bleibt am Morgen stehen, ohne Folgen).
- Offen/unerklaert: Die Joinerin steht am Morgen bei x=150 statt 126 (Bettmitte + 6); etwas schiebt sie aus dem Bett (nicht untersucht, kein Fehler sichtbar).

### 09.12.2026 stab/5.5: scene-history-stays-false-for-joiner-after-midscene-rejoin (Laborwerkzeug, kein Mod-Fehler)
- Ursache: `mp_lab_unsee` entfernte nur den Verlaufseintrag, der Fakt `cutscene_seen_<id>` blieb 1. Das Szenenende (Mist.gml:1222) schreibt dann 1 auf 1, es entsteht kein Fakt-Ereignis, und `mp_prog_on_facts` (MpProgress.gml:1051) adoptiert die Szene bei der Joinerin nie. Im echten Spiel steht der Fakt vor dem ersten Spielen nicht (0 auf 1, wird gesendet).
- Beleg: Szene normal zuerst gespielt (Fakt 1 bei beiden), nur Verlauf entfernt: Mitte-Wiederverbinden gibt a history true, b history false (rot). Frischer Stand (Fakt 0), gleicher Ablauf: b history true (Kontrolle gruen, ohne Aenderung).
- Aenderung nur in `MpLab.gml`: `mp_lab_unsee` loescht auch den Fakt. Mit der Aenderung Ablauf Mitte-Wiederverbinden gruen (a und b history true, fact 1). Nichts im Mod-Code fuer Spielerinnen.

### 09.12.2026 - stab/5.5 chest-simultaneous-take-duplicates-stack (Labor 10)
- Ursache: ein `cslot`-Ereignis ueberschrieb den Platz beim Empfaenger blind (letzter Schreiber gewinnt). Nahmen beide im selben Moment aus demselben Platz, leerte jede Seite ihn selbst, und das Ereignis der anderen fand ihn schon leer: beide behielten den Stapel (aus 30 wurden 60).
- Fix: `cslot` traegt `fr` (der Platz vor der Aenderung des Senders, `mp_scan_node_state`); `mp_chest_slot_race` (MpItems.gml) erkennt, dass diese Seite denselben Platz eben auch verkleinert hat (`mp_chest_touch`, 10 s wie bei Bodenstapeln), und setzt den Platz auf `fr` minus beide Entnahmen. Reichte der Stapel nicht fuer beide, gibt die Joinerin den Ueberschuss zurueck (erst aus der Hand am Mauszeiger, dann aus dem Beutel), der Host behaelt, wie bei `mp_items_double_pickup`. Alles andere (Einlegen, anderer Gegenstand, kein `fr`) bleibt wie vorher.
- Regel: die Entnahme im Kistenmenue ist zweistufig (Klick auf den Platz legt den Stapel in die Hand, zweiter Klick in den Beutel); das Ereignis kommt nach dem ersten Klick, der Stapel liegt dann in `menu.left_menu.hand`, nicht im Beutel.
- Offen (REFINE LATER): gleichzeitiges Einlegen in denselben Platz verliert einen Gegenstand (beide setzen auf Stand+1, Labor: zwei Haende mit je 1 zurueck in die Kiste ergeben +1). Kein Absturz; Datenverlust nur Gegenstaende, hotfix=false.

### 09.12.2026 – Erweiterungs-Baukasten: Nachbesserung nach Prüfung und Gesamtprobe (Zweig feat/ext-kit, Labor 9)
- Mod (`mod/gml/MpExt*.gml`): kaputte Tabellenwerte (falsche Art, unbekannte Kennungen) lösen keinen Fehler mehr aus: Bedingungen, Musik, Tageswechsel je Gruppe, Monster- und Vogelgruppen je Gruppe, Läden (Öffnungszeiten), Türen (unbekanntes Ziel schaltet die Tür ab, nicht jedes Bild neu), Gespräche. Einmal im Spiel ein Hinweis (`ext_table_bad`), sonst nur Protokoll. `paket.toml` darf `kennung` tragen: sie hängt an die Erweiterungs-Kennung (anderes Bild oder andere Karte = andere Erweiterung).
- Baukasten: Regeln R36 bis R40 (Namen, Arten der Werte, Sprecher, Gegenstandsbild `spr_`, Tore), R26 auch für Kachelsätze und per Bildinhalt (neu gespeicherte Spielbilder), R13 für Bilder in .tsx, R17 Hinweis ohne Bilder, Gericht ohne Rezept (R24). Weitergeben bricht ohne geholte Spielinhalte ab und prüft jedes Bild im Paket gegen die Spielbilder. Einbau: strenge Prüfung von ERWEITERUNG.json und paket.toml, Format, eigener Sicherungsordner je Einbau, `manifest.json` schreibt das Werkzeug neu, Wiederherstellen-Name geprüft. Holen überschreibt nie einen fremden Ordner (vorige Fassung bleibt als `spielinhalte.alt`). Starter: Python-Suche liefert ein Feld (`return ,(@($exe) + $arg)`), kein Ziehen auf die .bat, kein `__pycache__`.
- Labor: Bericht `tests/lab/runs/2026-12-09-ext-kit-fix.md`. Fund: ein einziger unbekannter Monstername brach den ganzen Raum ab; je Gruppe abgesichert.
- Wiederherstellung Labor 9: `~/.cache/mistria-lab9/backup-extfix` zurückgespielt, Vergleich leer.

### 09.12.2026 - stab/5.5 animal-last-slot-race-second-purchase-lost (Labor 8)
- Ursache: kaufen beide gleichzeitig in den letzten freien Platz eines Stalls, verwirft jede Seite das Tier der anderen (`mp_prog_on_animal_new`: Stall voll, Rueckkehr ohne Folge); beide zahlen, jede behaelt nur ihr eigenes Tier, ein Resync des Joiners loescht dessen Tier.
- Fix: `mp_prog_adoption_yields` (MpProgress.gml). Die Host-Welt gilt: der Joiner nimmt seinen eigenen, dem Host noch nicht bekannten Kauf (noch nicht gesendet oder vor weniger als 15 s, heute gekauft laut GAME_STATS) zurueck, bekommt den Preis zurueck und nimmt das Tier des Hosts auf. Umzug und Geburt werden nie zurueckgenommen. Der Host aendert nichts. Das Laborwerkzeug `mp_lab_animal_buy` traegt den Kauf wie das Geschaeft in GAME_STATS ein.
- Regel Labor: gleichzeitige Kaeufe sind per Handaufruf kaum zu treffen (Ereignis kommt in unter einem Bild an); sicher geht es mit `kill -STOP` auf das Relay des Joiners (genaue PID), beide Kaeufe, dann `kill -CONT`.

### 09.12.2026 - stab/5.5 animal-pet-feed-simultaneous-state-swap (Labor 8)
- Ursache: das Ereignis `astate` trug alle Flags und die Herzpunkte absolut; `mp_apply_animal_state` ueberschrieb damit die eigene Aenderung. Streicheln durch die eine und Fuettern durch die andere Seite im selben Bild tauschte die Flags (je Seite nur die fremde Aktion), hp 5 statt 10, bis zum Tagesende.
- Fix (MpMutations.gml): ein Flag geht nur noch hinaus, wenn diese Seite es geaendert hat; Herzpunkte gehen mit ihrem Ausgangswert (`bh`) hinaus. Beim Anwenden zaehlt der absolute Wert nur, wenn die eigene Zahl noch auf `bh` steht, sonst wird der fremde Zuwachs aufgeschlagen (Obergrenze Herzstufe 10). Der Stand der Abfrage (`mp_animal_prev`) ist jetzt ein Abbild (`mp_animal_snap`) statt nur der Pruefzeichenkette.
- Regel Labor: gleichzeitige Aktionen sicher per `kill -STOP` auf das Relay des Joiners (genaue PID), beide Aufrufe, `kill -CONT`.

### 09.12.2026 - stab/5.5 joiner-loses-morning-after-host-death (Labor 8)
- Ursache: der Sprung auf 10:00 nach Tod oder Ohnmacht (AriUtils.gml:129) lief nur beim Host durch; die Uhr der Joinerin folgt der des Hosts, ihr eigener Sprung ging an der Host-Uhr verloren. Folge: Host stirbt, beide verlieren den Vormittag; Joinerin stirbt, keiner.
- Fix (MpDay.gml, MpBoot.gml): Wächter vor `CLOCK.jump` (jede neue Uhr, NewDay.gml:49), verwirft den Sprung auf 10:00 bei gesetztem `end_of_day_status` und verbundenem Partner. Ohne Partner wie im Solospiel.
- Regel Labor: `grep -q` auf /proc/PID/cmdline findet nichts (Binärdatei): mit `tr '\0' ' '` prüfen, dann per genauer PID beenden.

### 09.12.2026 - stab/5.5 water-seal-offer-quest-not-progressed (Labor 8)
- Ursache: bietet die Joinerin die letzte Gabe am Siegel an, nennt das Spiel die Quest erst nach `request_scene` (`MIST.arbitrary_quest_to_progress`, obj_seal_tablet.gml:87-88). Der `sgo`-Start ging davor ohne Quest an den Host (nur Quest-Bereichs-Szenen und wartende Szenen trugen sie), und ihre Haltung (`mp_scene_hold_tick`) verwirft die eigene Auszahlung: niemand zahlte die Quest, beide blieben auf Stufe 1. Bietet der Host an oder wartet die Szene (due), lief es.
- Fix (MpIntro.gml): ohne bekannte Quest sendet die Joinerin `sgo` einen Takt später (`mp_scene_late_tick`) mit der Quest, die das Spiel inzwischen genannt hat; der Host setzt sie wie bisher in `mp_scene_go_tick`. Laborwerkzeug `mp_lab_seal_offer` (MpLab.gml) bietet am Siegel der Stube an.
- Regel Labor: vor Laborbefehlen jedes Fenster schliessen ("I overslept...", Mine-Tutorial mit 14 Klicks auf Weiter bei a); `mp_lab_role ""` schaltet die Rolle ab, nie zum Lesen benutzen; die Spiegelung der Quests an b kommt erst nach dem Weltabgleich (Minuten nach dem Start).

### 09.12.2026 - stab/5.5 joiner-donation-box-not-redrawn-on-host-change (Labor 8)
- Ursache: `mp_prog_on_tib` (MpProgress.gml) setzt die Abgabekiste der Joinerin mit `Inventory.deserialize`, das `slot.updates` nicht zählt; ein offenes Kistenmenü zeichnet einen Platz nur bei geändertem Zähler (gleiche Lücke wie beim cslot, dort schon behoben). Die Daten stimmten, die Anzeige blieb bis zum Wiederöffnen alt.
- Fix: `mp_prog_on_tib` zählt `updates` jedes Platzes. Rein Anzeige, kein Absturz, kein Datenverlust (hotfix=false). Weitere `deserialize`-Aufrufer geprüft: fspawn/bspawn/Welt-Schnappschuss bauen neue Inventare für neue Objekte, der Siegel-Speicher wird nur im Beitritts-Schnappschuss gesetzt, beides ohne offenes Menü.

### 09.12.2026 - stab/5.5 joiner-crash-quest-board-scene-skip-both (Labor 8)
- Ursache: ein Skip des Partners (`want_skip`, MpIntro.gml) ruft `skip_current_cutscene` auch, wenn die Spielerin selbst das Skip-Fenster offen hat; drückt sie danach Yes, startet das Spiel einen zweiten Skip, dessen `fade_out` zuerst den Abschluss des ersten ausführt (`runtime` wird undefined) und dann seinen eigenen Rückruf `MIST.runtime.end_scene()` auf nichts (Mist.gml:1239): "bad object undefined", Absturz. Vanilla kann das nicht (Esc nur bei `skip_in_progress == false`).
- Fix: vor dem Skip des Partners wird ein offenes eigenes Skip-Fenster geschlossen (`MIST.skip_popup.close()`). Einziger Aufrufer von `skip_current_cutscene` im Mod. Absturz, kein Datenverlust; hotfix=true (Absturz der Joinerin bei gewöhnlicher Bedienung).

### 09.12.2026 - stab/5.5 joiner-crash-obj-item-started-in-collision-after-lab-drop-home (Labor 8)
- Ursache: Laborhelfer `mp_lab_drop cosmetic` baut ein `LiveItem(Cosmetic)` ohne Kosmetik-Daten; `obj_item.setup` wirft in `get_ui_icon` (`player_assets.get(undefined)`), bevor `started_in_collision` gesetzt ist, die halbfertige Instanz stürzt im nächsten Step ab. Kein Spielweg: echte Kosmetik-Stapel tragen `cosmetic`, der Mod überträgt sie unverändert (`LiveItem.serialize`), `MpProgress` setzt das Feld. Vanilla-Code (`drop_item`) ist derselbe Pfad; Ursache liegt allein im Laborhelfer.
- Fix: `mp_lab_bare_item` in MpLab.gml, `mp_lab_drop` und `mp_lab_fly` lehnen Kosmetik, Tierkosmetik und Haustierkosmetik ab. Regel: kein `drop_item`/`setup` mit einem Gegenstand, der Zusatzdaten braucht, ohne sie zu setzen. Kein Absturz im Spiel, kein Datenverlust, hotfix=false. Nachtrag 9481038: dieselben Helfer lehnen auch Rezept- und Handwerksrollen ohne Gegenstandsdaten ab (gleicher halbgebauter Stapel).

### 09.12.2026 - stab/5.5 villager-proposal-two-wedding-calendars-different-dates (Labor 8)
- Ursache: `process_proposal` (AriUtils.gml:623) läuft am Szenenende auf beiden Seiten und öffnet je einen Hochzeitskalender; der Mod kannte den Aufruf nicht, jede Seite wählte ein eigenes Datum in `ARI.wedding_date` (Host a 7, Joinerin b 8).
- Fix (MpMarriage.gml, Haken in MpMenu.gml und MpMutations.gml): nur der Host wählt. Die Joinerin schließt den Kalender mit dem Banner "select_your_wedding_day" (Tick, `mp_wed_cal_tick`), der Host sendet beim Schließen `wdd` mit seinem Tag, die Joinerin übernimmt ihn nur am Antragstag. Der eigene Kalender für den Spieler-Antrag ist per `mp_wed_own` ausgenommen. Kein Absturz, kein Datenverlust, hotfix=false.

### 09.12.2026 - stab/5.5 Review-Nachlauf zum Hochzeitskalender (Labor 8)
- Befund 1 behoben: `mp_mar_open_calendar` setzt `mp_wed_own` zurück, auch wenn der Aufbau wirft (try/catch mit throw; die GML-Prüfung kennt kein finally).
- Befund 2 abgelehnt: der Host sendet `wdd` erst nach Auswahl und Bestätigung eines Menschen, die Joinerin führt `process_proposal` am selben Szenenende aus, ein Puffer wäre ungeprüfter Code. Im Labor lag die Übernahme zuverlässig an. Wieder öffnen, falls es in der vollen Szene abweicht.
- Befund 3: Regelfrage für den v6-Heiratsplan (die Joinerin wählt ihren Hochzeitstag nicht selbst), keine Codeänderung.

### 09.12.2026 - stab/5.5 villager-wedding-twice-on-joiner-with-juniper-as-groom (Labor 8)
- Ursache: Folge der abweichenden Hochzeitstage (Host Tag 7, Joinerin Tag 8): die Hochzeit lief am Tag 7 beim Host, `ARI.fiance()` der Joinerin war nach deren Status `spouse` leer, am Tag 8 startete bei ihr `wake_up_sequence` die Szene nochmals ("no fiance, using Juniper"). Mit dem einen Hochzeitstag aus 82089ac/13b99b1 kann das nicht mehr entstehen; keine weitere Codeänderung.
- Grün (Stand 13b99b1, volle Strecke: Antrag, Host wählt Tag, fünf Nächte, Hochzeitsmorgen): beide Seiten starten die Szene am selben Morgen, beide enden ohne Fehler, am Folgetag keine zweite Hochzeit, March `spouse` auf beiden, Juniper unberührt, "Using Juniper" 0. Kein Absturz, kein Datenverlust (hotfix=false).
- Offen: weichen die Tage doch ab (der Host bestätigt vor `process_proposal` der Joinerin, `wdd` kommt nicht an), wiederholt sich der Ablauf; nicht nachgestellt.

### 09.12.2026 - stab/5.5 Review-Nachlauf Hochzeitstag (Labor 8)
- Befund 1 behoben (MpMarriage.gml): die Joinerin merkt sich `wdd` in `global.mp_wed_wdd` (mit dem Tag) und übernimmt es im Sync-Tick, sobald ihr `process_proposal` gelaufen ist (`ARI.proposal_date` = heute). Ein zu früher oder erneut gesendeter Tag geht nicht mehr verloren, eine Kopie von einem anderen Tag wird verworfen.
- Befund 2 behoben (MpProgress.gml): rechnet der Host nach der Tatsache "fiance" einen eigenen Tag, sendet er ihn als `wdd`; die Joinerin übernimmt ihn, auch wenn Geburtstage die ersten freien Tage verschieden machen.
- Befund 3 teilweise: Labor mit `mp_lab_propose` (Spieler-Szene nicht nachgestellt, die echte Antragsszene bleibt offen).
- Befund 4 abgelehnt: ein Sicherheitsnetz am Morgen wäre ungeprüfter Code, 1 und 2 beheben die Ursache.

### 09.12.2026 - int/5.5.3-stab Review-Nachlauf (Spur s553-stabfix, nur Code, kein Labor)
- Befund 1 übernommen: 95f616e von stab/5.5 per cherry-pick (Ausnahme vom Einfrieren, Spielstand-Schaden: abweichende Hochzeitstage), ohne Konflikte; Hochzeitsfall im Labor 8 grün (siehe oben).
- Befund 2 (gemischte Versionen im Rollout): `astate` sendet `pat`/`eat`/`out` wieder immer absolut (5.5.2 liest `ev.pat` mit Punkt und wirft bei fehlendem Feld), die geänderten Flags stehen zusätzlich in `ch` (MpMutations.gml, `mp_scan_animals` und `mp_apply_animal_state`); ohne `ch` (5.5.2-Sender) gelten alle drei als absolute Kopie. Hochzeitskalender: die Joinerin schließt ihren Kalender, und der Host sendet `wdd`, nur wenn `mver` des Partners gleich `MT_VERSION` ist (`mp_npc_partner_ok`, MpMarriage.gml, MpProgress.gml); sonst altes Verhalten (jede Seite wählt selbst, 5.5.2 kennt `wdd` nicht).
- Befund 3: `mp_prog_adoption_yields` liest `source`, `idx`, `day` des Statistikeintrags mit `[$ ]` (MpProgress.gml).
- Befund 4: der verspätete `sgo` einer Joinerin (`mp_scene_late_tick`) sendet `arbitrary_quest_to_progress` nur, wenn es sich seit `mp_scene_request` geändert hat (Wert in `late.a0` gemerkt, MpIntro.gml).
- Befund 5 (Verhalten, keine Änderung): das Laden eines Ohnmacht-Spielstands springt beim Laden auf 10:00, die Rolle ist dann noch aus, wie im Solospiel.
- deploy.sh: "DEPLOY FEHLGESCHLAGEN" trotz Einbau trat in Labor 5 auf, das zeitweise von drei Spuren zugleich belegt war. Ursache (wahrscheinlich): alle Einbauten schrieben ins selbe `mistria-deploy.log`, ein zweiter Lauf kürzte die Datei, der erste las ein Log mit Lücken ohne Summenzeile. Das Log ist jetzt je Lauf eigen (`mktemp`, Logs über 7 Tage werden gelöscht). Nicht nachgestellt; in Labor 7 allein lief derselbe Befehl mit "DEPLOY OK".
- Beobachtet: einmaliger Absturz "expired instance" in `obj_pet.gml:647` (Haustier getragen, Labor-Uhrsprung auf 1:55); Absturz im Spielcode, nicht ohne Mod nachgestellt, kein Eingriff.

### 09.12.2026 - stab/5.5 joiner-crash-stale-board-accept (Labor 8)
- Ursache: Nimmt der Partner einen Brett-Auftrag an, entfernt `mp_prog_board_drop` ihn aus `REQUEST_BOARD`, ein dort offenes Brett-Menue behaelt aber die Zeile und die Annehmen-Schaltflaeche; deren Spiel-Callback (QuestLogMenu.gml:385) ruft `REQUEST_BOARD.remove(find_lazy(...))` ohne Pruefung, `List.remove(-1)` bricht ab.
- Fix: `mp_prog_board_drop` ruft neu `mp_prog_board_menu_refresh` (MpProgress.gml): ein offenes Quest-Menue ausser dem Tagebuch baut die linke Liste neu wie die eigene Annahme des Spiels, die rechte Seite nur, wenn sie den weggenommenen Auftrag zeigt. Aufrufer von `mp_prog_board_drop`: Partner-Start und Welt-Schnappschuss (beide geprueft, `REQUEST_BOARD.remove` steht im Mod nur dort). Hilfe `mp_lab_board` (open, list, pick) in MpLab.gml.
- Absturz der Joinerin bei gewoehnlicher Bedienung (zwei am Brett), kein Datenverlust; hotfix=true.
- Vermutlich mit behoben, nicht eigens geprueft: Tali-/Stillwell-Brett mit veralteter Annahme (Quest-Neustart), gleiche Neuaufbau-Zeile.

### 09.12.2026 - stab/5.5 house-upgrade-lost-when-joiner-world-apply-pending (Labor 10)
- Ursache (zwei Stellen): (1) Eine Joinerin mit aufgeschobener Weltkopie ueberschreibt beim Anwenden Haus und Hof mit dem aelteren Stand des Hosts (Kopf `home_upgrade`, `upper_floor`, ...), `mp_world_replay_own` spielte nur Gitterereignisse nach, nicht ihr `p_hm`. (2) Vor der ersten Kopie (`_st.ready` false) und waehrend `mp_resync_wait` lief der Haus-Abgleich gar nicht: der Kauf erzeugte kein Ereignis, die Neu-Basis in `mp_progress_snapshot_apply` hielt ihn fuer den Hoststand.
- Fix: `mp_world_replay_own` wendet eigene `p_hm` ueber dem Ack nach dem Kopf an (`mp_prog_on_home(ev, true)`, nur Daten, kein Toast, keine Rezeptrolle); neu `mp_prog_home_tick` laeuft auch vor der ersten Kopie (nur wenn `mp_world_adopted`) und waehrend des Wartens auf die Kopie.
- Absturz kein, Datenverlust ja (bezahlter Ausbau ohne Wirkung); hotfix=true.

### 09.12.2026 - stab/5.5 Nachbesserung zu house-upgrade-lost (Review: Gold und Look vor der ersten Kopie, Labor 10)
- Befund 1 (hoch): Vor der ersten Weltkopie lief kein Gold-Abgleich, der Ryis-Kauf (`ARI.modify_gold`) ging nicht zum Host, die Kopie setzte das Gold auf den Hoststand: Ausbau umsonst. Fix: der Nicht-bereit-Zweig in `mp_progress_tick` tickt jetzt `mp_prog_num_tick("g")` vor dem Haus (nur bei `mp_world_adopted`).
- Befund 2 (niedrig): Der Look (`vr`, `wp`, `fl`) ist absolut und kommt vor der ersten Kopie aus ihrem alten Spielstand; er haette den neueren Look des Hosts zurueckgesetzt. Fix: `mp_prog_home_state(_pre)` sendet vor der ersten Kopie nur `fx`, `hu`, `uf`; `mp_prog_on_home` setzt `wp`/`fl` nur, wenn sie im Ereignis stehen, `mp_housing_show_look` bricht ohne `wp` ab.
- GML-Falle: eine `function() {}` im Aufruf faengt Argumente nicht ein (erster Lauf: Fehler `no such field _pre`); darum die benannte `mp_prog_home_poll_pre`.

### 09.12.2026 - stab/5.5 board-stale-accept-removes-wrong-entry (Labor 8)
- Befund war dieselbe Ursache wie joiner-crash-stale-board-accept: veraltete Annehmen-Zeile im Brett-Menue, `REQUEST_BOARD.remove(find_lazy(..))` (QuestLogMenu.gml:385) mit -1. Bei einem Restposten wählt `List.remove(-1)` mit count 1 `swap_remove(0)` und entfernt den falschen, einzigen Eintrag still statt abzubrechen.
- Kein neuer Code: der Neuaufbau aus d3cff25 (`mp_prog_board_menu_refresh`) verhindert schon die veraltete Zeile. Rot auf d3cff25^ plus Laborhilfe, gruen auf d3cff25 (Nachweis tests/lab/runs/2026-12-08-stab55.md). Fotos docs/stab55/r15/.

### 09.12.2026 - stab/5.5 quest-restart-resets-counter-unsynced (Labor 8)
- Befund: Ein erneutes `QUEST_LOG.start` einer laufenden Quest (veraltetes Tali-/Stillwell-/Brett-Menue, Renown-Folgequest, Inbox) ersetzt die `ActiveQuest` und setzt die Zaehlerziele (`blackboard`) dieser Seite neu; kein Sync-Ereignis, die andere Seite behaelt ihren Stand (Spielerfehler im Spiel, im Koop ein Desync).
- Fix: `mp_hook_quest_start` (MpHooks.gml) ignoriert den Start, wenn die Quest schon laeuft und die Rolle nicht `off` ist (Rueckgabe true wie das Spiel). Aufrufer von `QUEST_LOG.start`: Spiel (Festivals, T2r, Mist, QuestLog-Belohnung, QuestLogMenu, InboxMenu, Ari/Renown, LoadGame auf frischem QuestLog aus Game.gml) und Mod (`mp_prog_on_quest_start` prueft schon, Snapshot leert `active` vorher, MpLab); keiner braucht den Neustart einer laufenden Quest.
- Absturz kein, Datenverlust nein (Fortschritt der Seite springt zurueck); hotfix=true (klein, sicher).

### 09.12.2026 - stab/5.5 craft-concurrent-chest-pay-crashes-second-crafter (Labor 8, Absturz-Ausnahme fuer 5.5.3)
- craft-concurrent-chest-pay-crashes-second-crafter: `mp_hook_craft_guard` (guard `crafting.pay_component_costs`, Ctx `{context, item_id, quantity}`) legt ein Veto ein, wenn eine Item-Zutat nicht mehr zu bezahlen ist (Partnerin hat die geteilte Truhe zwischen OK und Schliessen der Ergebniskarte geleert); vorher Assertion "Failed to fulfill item component costs!" und Spielende. Folge: das Herstellen laeuft dann ohne Zahlung zu Ende (REFINE LATER: Rest bezahlen oder Ergebnis streichen). Absturz ja, Datenverlust nein; hotfix=true. Labor 8, rot/gruen in tests/lab/runs/2026-12-08-stab55.md.

### 10.12.2026 - feat/title-wide: Titelbild und Startbild auf breiten Bildschirmen (für 5.5.4)
- Befund (Nutzer, Monitor 5120x1440 = 32:9): Hintergrund und Startbild wurden auf volle Breite gezogen (`mt_titleart_cover`, max-Skalierung); bei 32:9 fehlte oben und unten je ein Viertel (Paar mit Laterne, Himmel, Schriftzug des Startbilds).
- Fix (e52fd92): `mt_titleart_fit(_node, _cover)`. Hintergrund ganz (min-Skalierung), dahinter neues Bild `spr_mt_title_bg_blur` (960x540, unscharf, 55 % Helligkeit, aus `tools/make_title_art.py`) mit Füll-Skalierung für die Seiten; Startbild ganz mit schwarzen Balken. Fehlt das neue Bild, bleibt wie bei den anderen der Spieltitel. Bei 16:9 unverändert (min = max).
- Labor 9, Instanz a, 2560x720 (`LAB_W`/`LAB_H` in `tools/lab.sh` neu): Startbild ganz mit Balken, Titel ganz mit unscharfen Seiten, Knöpfe und Logo mittig (Foto `docs/stab55/title-wide-32x9.png`). Nicht gefahren: 16:9 im Labor, 21:9, Windows.
- Laborfalle: Das Host-Relay hält jedes laufende `FieldsOfMistria` (auch ein Laborspiel) für das eigene Spiel und schließt dann die Update-Tür; am 10.12. brach so ein Download der Joinerin bei 50 % ab (lief danach weiter). Während ein Partner lädt, kein Laborspiel auf dem Host-PC starten.


## 12.12.2026 PROD-1-Beta 1, Paket P2: Beta-Kanal-Skripte (Zweig v6/beta-kanal ab release/1.0, Worktree ~/.cache/mistria-wt/betakanal)
- Gebaut: `tools/linux/beta.sh` (`on`, `off`, `restore <zeit>`, `status`), `tools/windows/Beta.ps1` (`-Action On/Off/Restore/Status`) mit `Beta-Einschalten.bat` und `Beta-Ausschalten.bat`. Gemeinsames Linux in `common.sh` (`shim_check_pkg`, `shim_put`, `shim_remove`, jetzt auch von `setup-shim.sh`/`uninstall-shim.sh` benutzt). Test `tests/tools/test_beta_linux.sh` (56 Prüfungen, Wegwerf-HOME, systemctl und 5.5-Setup als Attrappen).
- Regel: jeder Wechsel ist alles oder nichts. Vor jeder Änderung Prüfungen (Spiel zu, Paket, Importe, glibc, bei Windows DLL-Hash und Smart App Control), dann Sicherung `backups/vor-beta-<zeit>` bzw. `vor-55-<zeit>` mit Datei `DONE`; bei Fehler, Strg-C oder Abbruchsignal macht ein Rückbau (Marker, Lader, Mod, Weltkopie, Relay) den Stand vor dem Wechsel wieder her. Ein Relay-Prozess, der nach dem Ausschalten weiterläuft, bricht ohne Änderung ab.
- Abweichung vom Plan 2.5: `off` spielt das 5.5-Setup aus `zurueck/` zuerst, dann erst Lader weg, Weltkopie beiseite, Marker weg. Mit dem Lader zuerst bliebe bei einem Fehler im 5.5-Setup die Beta-Mod ohne Lader und Relay zurück (kein Netz).
- Entscheidung Ort des Netzteils: Linux bleibt `momi_mp/net` (der Lader `shim.c` liest nur dort, Änderung wäre Ladercode), Windows `%LOCALAPPDATA%\MistriaMultiplayer\net` (dort liest der Proxy). Nachteil Linux: der Ordner liegt im Datenbaum, den das Spiel beschreibt (Review M1, Verteidigung in der Tiefe, heute kein Schreibpfad mit fremdem Namen gefunden). Übergang: `beta on` löscht `momi_mp/net` vor dem Ablegen (alter Stand liegt in der Sicherung). Vor Beta 1 klären: Lader auf `<Daten>/momi/net` umziehen (Plan 1.1).
- Review: code-reviewer und security-reviewer, HIGH behoben (Strg-C beim Rückbau, Windows Rückbau nach Defender-Eingriff inkl. `Setup-Shim.ps1 -Action Uninstall` legt das Original zurück, Windows Rückbau im `finally`), MEDIUM/LOW zum Teil (Symlink-Sicherung, Lader-Zustandsdateien, Testschalter nur mit Wegwerf-HOME bzw. Wegwerf-Spielordner, Wiederherstellen nach unterbrochenem `restore`).
- Nicht geprüft: `Beta.ps1` nie ausgeführt oder geparst (kein pwsh), VM-Probe offen; `shellcheck` nicht vorhanden (nur `bash -n`). Offen: Journal für harte Abbrüche (SIGKILL, Stromausfall, Fenster zu), Hash des geparkten Originals (`steam_api64_orig.dll`), alte Autostart-Verknüpfungen werden bei `on` entfernt und beim Rückbau nicht wiederhergestellt, Texte von `common.sh`-Helfern (MOMI-Meldungen) noch deutsch.

### 12.12.2026 - fix/5515-chest: Truhen der Joinerin vor der ersten Weltkopie und nach verlorener Sortierantwort (fuer 5.5.15)
- Ursachen: (1) Vor der Weltkopie gilt `mp_local_only`, ihre Kistenaenderungen gehen nicht hinaus und die Kopie ersetzt sie (Labor: Stein aus der Kiste genommen, nach der Kopie wieder beim Host = verdoppelt). (2) Geht `csortr` bei einer Trennung verloren, bleibt ihre Sortierkiste veraltet. (3) Der Host antwortete auf eine ungueltige oder nicht mehr markierte Sortierkiste nicht, ihre Sperre lief 15 s.
- Fix: `mp_chest_lock_frozen` (MpChests.gml) sperrt Truhen bis die Kopie da ist (Hinweis `chest_frozen`) und Sortierkisten mit verlorener Antwort (`mt_sortbox_stale`, geleert in `mp_day_on_world_applied`, Kopie angefordert wenn die Verbindung zurueck ist); Host antwortet sofort mit `csortr` + `bad`.
- Geprueft: 194 Offline-Tests (`chest5515.test.js` zuerst rot), gmlcheck 52, check-news, code-/security-reviewer ohne CRITICAL/HIGH (MEDIUM behoben), Labor 8 (Bericht `tests/lab/runs/2026-12-12-chest-5515.md`, restore OK). Version unveraendert, nicht gemergt.
