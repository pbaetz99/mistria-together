# MODLOG – Mistria Multiplayer

Journal. Pfade, IDs, Formate, Fehlversuche, nächster Schritt.

## 05.12.2026

### Auftrag
- Nutzer: „Full features multiplayer mit eigenem savegame für mich und meine freundin“. Volle Freigabe, selbständig
  bis zum Ergebnis. Autor D3Ulo hat laut Nutzer den Ausbau erlaubt; nur privat, nichts hochladen.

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
  `log.txt`, `settings.json`, `momi_mp/` (Relay-Dateiaustausch), `mod_data/deulo_multiplayer`. Relay-Pfad nativ passt
  (`LocalApplicationData/FieldsOfMistria`), `--dir` nur im Labor nötig.
- Sicherungen vor dem ersten Mod-Start: `backups/saves-20261205-1941` (nur `steam_autocloud.vdf`, nie gespielt),
  `backups/settings.json`, Original-`assets.zip` unter `~/.cache/mistria-ref/orig-25915137/` und `assets.bak.zip` im Spielordner.

### Mod 802 „Multiplayer“ v4.2 (Manifest 0.3.4, MOMI ≥ 0.14.0)
- Entpackt: `upstream/mod-4.2/Multiplayer - Publish/` (gml/Mp*.gml, obj_mp_ghost.gml, fiddle/…/eng.toml).
- Hooks: ui.menu_opened, ui.menu_closed, local.missing.
- Relay: `upstream/relay` (C#/.NET 10, LiteNetLib UDP, Dateiaustausch mit dem Spiel über den Config-Ordner der Mods).
  Relay-Pfadsuche kennt Linux nicht → `--dir` setzen.
- Bekannte Fehler (Nexus, Stand 25.11.2026): Truhen-Desync (Gegenstände doppelt/weg), Nicht-Host hängt beim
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
- Root-Befehle ohne Passwort: `/etc/sudoers.d/99-baetz-nopasswd` (Wunsch des Nutzers 05.12.2026).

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
- `tools/package.sh` → `dist/Multiplayer` (Mod) + `dist/relay-windows/MomiMpRelay.exe`, `dist/relay-linux/MomiMpRelay`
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
- Relay des Hosts startet automatisch: Benutzerdienst `mistria-relay` (`~/.local/opt/mistria-relay/MomiMpRelay`, auto).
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
- Einmaliger Toast, Ersatzname am Satzanfang groß (`deulo_mp_partner_name_start`).
- Nicht gebaut: Kamera (folgt `obj_ari`), echte Hochzeitsszene, Fest, Tagesende, Trennen.
- Ungeprüft (nie im Spiel gelaufen): FMOD-Pfad und Schleife des Titels außerhalb einer Szene; Setzen von `MUSIC_PLAYER.requested_track` und ob `refresh()` ihn korrekt zurückgibt; `PlayerState.Cutscene`-Einfrieren und Freigeben außerhalb von MIST und ob Menüs währenddessen aufgehen; `__move_instant`-Muster und `calculate_local_path` als Prüfung; Kussreichweite des Gasts (48 px); Zeitpunkt von `mps`; Stabilität von `Game.unique_identifier` je Farm; ältere Hosts ohne `wid`/`mpn`; Ausgewogenheit des Geschenks, `LiveItem(...).serialize()`, `try_string_to_item_id`; ob `mp_world_is_busy` mit game_paused zuverlässig abbricht.
- Tests: `tests/lab/TESTS.md` „Heirat Welle 2“ M9 bis M16, alle noch nicht im Labor gelaufen.
