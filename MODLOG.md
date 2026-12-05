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
- Spielstände: noch unbekannt (Spiel noch nie gestartet).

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

### Nächster Schritt
- Workflow `mistria-mp-understand` liest Mod, Relay, Spielzustand und MOMI-Stand → Lückenmatrix.
