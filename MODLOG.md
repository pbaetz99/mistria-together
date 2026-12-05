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

### Nächster Schritt
- Welle 1 (Workflow wf_1957dde8-fa4, Zweige wave1/{relay,core,progress,docs}) zusammenführen, deploy, Labor Stufe 1.
- Prüfen: Relay verwirft `mp_resync` innerhalb 5 s nach dem letzten Snapshot (Neuer-Tag-Pfad).
