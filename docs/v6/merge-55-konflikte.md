# Merge `release/5.5` (6c6efa7, 5.5.10) in `release/1.0` (a2ef186), Zweig `v6/merge-55` (AP1, 12.12.2026)

Regeln: `plans/prod1-release-fahrplan.md` Abschnitt 2 (R1 live abgenommenes 5.5-Verhalten gewinnt, R2 Ablage und Transport aus v6
gewinnen, R3 `relay/` gewinnt auf 5.5, R4 keine doppelten Baukasten-Ports). Merge-Basis `a4db98a`. 20 Dateien mit Konflikt (19 mit
zusammen 65 Konfliktstellen, eine Ändern/Löschen), dazu 7 Folgestellen ohne Konfliktmarker (unten). `feat/dlc-builder` ist in keiner der beiden Linien, R4 war hier
nicht berührt.

| Datei | Gewählt | Grund |
|---|---|---|
| `.gitignore` | beide | Chatverläufe (v6 S52) und Baukasten-Ordner (5.5) sind beide nötig; `__pycache__/` nur einmal |
| `MODLOG.md` (3) | beide | Einträge beider Linien bleiben untereinander |
| `docs/LIES-MICH-WINDOWS.txt` | 5.5 (gelöscht) | R1 englische Pakete; der v6-Satz zur Notfall-Sicherung fehlt in `docs/README-*.txt` (offen für die Doku zu 1.0) |
| `mod/fiddle/mt_locale/eng.toml` (4) | beide | Zeilen und Texte beider Linien; `lobby_rules_locked` mit dem 5.5-Text (live), Doppelzeilen entfernt; neue Regelzeile `chests_anywhere` unter `[mod_configs]` |
| `mod/gml/MpBoot.gml` | beide | Figur-Haken (S49) und Haustierfütterung (5.5) hängen beide an `save.game_saving/loaded` |
| `mod/gml/MpDay.gml` | beide | `mp_partner_lets_day_end`: erst Tagesbeleg der Joinerin (5.5), dann die Figur vor der Nacht (v6, `mt_fhn_day_ok`) |
| `mod/gml/MpIntro.gml` | beide | `mp_scene_solo_is` (v6 „Play alone“) und `mp_scene_late_tick` (5.5) sind verschiedene Funktionen |
| `mod/gml/MpLab.gml` | beide | Laborhelfer beider Linien; ein `mp_lab_register` (Folgestelle) |
| `mod/gml/MpManager.gml` (7) | beide | Zustandsfelder beider Linien (`lb`, `fh*` aus v6; `pet`, `anp`, `snd`, Tagesbeleg aus 5.5); Signaturen enthalten beide Teile; `cha` entfällt (R2, siehe MpMenu) |
| `mod/gml/MpMap.gml` (6) | beide | Pins und Zieltönung (v6, auch Solo) und Namensschilder der Spiel-Symbole (5.5, nur im Koop wie live); Erweiterungslinks (5.5) vor der Prüfung; Pins tragen `mt_map` und bekommen kein zweites Schild |
| `mod/gml/MpMenu.gml` (7) | gemischt | Konfiguration: Regeln über `mt_rules_from_config` (R2); `ext_test`, `diag_reports`, `news_popup` (5.5) und `grid_hooks`, `crash_save`, `farmhand` (v6) bleiben. Co-op-Reiter: Regelzeilen von v6 plus „Allow chests anywhere“ und die Zeilen What's new und Diagnose (R1). Der Hinweis „Set by the host“ steht für die Joinerin einmal unter dem Block (5.5), die Zeile unter „Play alone“ nur noch beim Host |
| `mod/gml/MpMutations.gml` (2) | beide | Ereignisliste und Handler: `chat` (v6) und `scene_done`, `pet_pat`, `ftrq`, `ftra`, `adrop` (5.5) |
| `mod/gml/MpNpc.gml` (2) | 5.5 + v6-Schutz | Wiedergabe mit Zeitstempeln und `di` (5.5, live) statt Glättung; die v6-Schutzregeln gegen belegte Zellen (Absturz par_NPC.gml:503, S33a S8) bleiben: Ende des Folgens mit `mp_npc_start_ok`, Zwischenposition auf belegter Zelle wird nicht geschrieben |
| `mod/gml/MpProgress.gml` (7) | 5.5 | `mp_prog_personal_quest` (Lernquests und Feste) ist die Obermenge von `mp_ql_is_festival` (v6); Tierfest-Fakten und `cutscene_seen_` je Spielerin (R1 Herzen je Spielerin) |
| `mod/gml/MpTitle.gml` | beide | Lobby-Tick (v6) und Versionszeile (5.5) |
| `mod/gml/MpTitleArt.gml` (add/add) | 5.5 + v6-Kommentar | 5.5 hat den unscharfen Rand für breite Bildschirme (live); der Vertragskommentar zu MpTitle (v6 S56) bleibt |
| `relay/…/UpdateBundle.cs` | 5.5 | R3; `MomiAcceptable` ersetzt `CheckMomi` (Folgestelle in `UpdateBundleNative.cs`) |
| `tests/lab/TESTS.md` (3) | v6 + 5.5-Abschnitt | S56-Fälle TB1–TB8 in der v6-Fassung (5.5 hatte die ältere Kopie TB1–TB6); Abschnitt „Dorfbewohner-Name bei Maus“ aus 5.5 |
| `tests/lab/tb.sh` (add/add) | v6 | neuere Fassung mit TB3b, TB7, TB8 und Ausgabe außerhalb des Repos |
| `tools/make_title_art.py` (add/add) | 5.5 | erzeugt das Sprite `spr_mt_title_bg_blur`, das MpTitleArt (5.5) prüft |

## Folgestellen ohne Konfliktmarker

| Datei | Änderung | Grund |
|---|---|---|
| `mod/gml/MpMenu.gml` | zweites `mt_title_art_enabled`/`mt_toggle_title_art` entfernt | Git hatte die Funktionen doppelt eingefügt |
| `mod/gml/MpMenu.gml`, `MpLobby.gml`, `MpChests.gml`, `MpManager.gml` | „Allow chests anywhere“ ist jetzt die Regel `chests` in `mt_rules_spec` (Konfigurationsschlüssel `chests_anywhere`, ohne Block an); `cha` und `mp_chests_rule_out` entfallen | R2: Lobby-Regeln laufen über `mt_rule` (S51). Verhalten wie 5.5: Standard an, Joinerin folgt dem Host, ein Host ohne Regel zählt als an |
| `mod/gml/MpLab.gml` | `mp_lab_npc_put` von 5.5 (relativ zum Spieler) heißt `mp_lab_npc_near` | gleicher Name in beiden Linien mit anderer Bedeutung; TESTS.md nachgezogen |
| `mod/gml/MpIntro.gml`, `MpMap.gml` | schließende Klammern nach „beide“ | Git teilte das Ende der Funktionen |
| `relay/…/UpdateBundleNative.cs` | `MomiAcceptable` statt `CheckMomi` | R3 |
| `tools/inventur.py`, `tests/lab/test_inventur.py` | Gate-Marke `mp_scene_solo(`, Herz-Szenen allein | 5.5 prüft Solo-Szenen über `mp_scene_solo` (Herz-Szenen allein, R1) |
| `tests/gml/lobby*.test.js` | erwartete Regeln mit `chests: true`, ein Fall für `chests_anywhere: false` | neue Regel |

## Nicht gemergt, weil nicht in `release/5.5`

`feat/guest-only-559` (Gast-Stand nur mit Host) ist nicht Vorfahr von `release/5.5` 6c6efa7, also nicht live. Der Fahrplan nennt es als
5.5.10-Verhalten; es kommt mit dem Nachmerge, sobald es auf `release/5.5` liegt.
