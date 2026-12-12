# PROD 1 Merge-Welle 2 nach release/1.0, dazu B-01 und B-14 (12.12.2026)

Worktree `~/.cache/mistria-wt/r60`, Zweig `release/1.0` ab `921b4cd`. Nicht gepusht, Version bleibt `1.0.0-dev`, kein Paket, kein Ausrollen.
Das echte Spiel lief nie (vor jedem Laborschritt geprüft), Dienst `mistria-relay`, `~/.local/share/FieldsOfMistria`, Port 7777 und Labor 6 unberührt.

## Commits (erste Elternlinie)

| Commit | Inhalt |
|---|---|
| `5412e66` | Merge `release/5.5` `afc69e6` (5.5.13 bis 5.5.15) |
| `0a77939` | Merge `v6/s12b-steam-echt` `db85085` (ohne Konflikt) |
| `fa48717` | Merge `v6/s17b-sitzung-steam` `2948c8a` |
| `c94d513` | `net_main.c` `#else`: `g_steam_src = mp_steam_flat_source` (Absprache ANSAGEN 14:40) |
| `68e1b13` | Merge `v6/s16b-speicherkanal` `d75586f` |
| `786ee40` | TST-01: `test_setup_linux.sh` erwartet „Sorry, that did not work“ |
| `14b0d8d` | Review-Fix Merge: Gleitschritt auf belegte Zelle beendet das Gleiten; doppelte Registrierung `mp_lab_npc_put` weg |
| `9c7740b` | Review-Fix Merge: C-Joinerin meldet beim endgültigen Steam-Stopp `wrong_code` wie das Relay (5.5.15 `dbc1af1`), Test zuerst rot |
| `b16e87b` | SEC-18: `mp_diag_scrub` entfernt verklebte Schlüssel (letzter Schlüsseldurchlauf bis nichts mehr fällt), Test zuerst rot, Fund im Korpus |
| `65c40c5` | B-14: `check-all` enthält `fuzz-smoke` und `../shim-windows` `make test` (Wine) |
| `a071f35` | SEC-18 Nachtrag aus dem Review: `mp_dg_secrets` (vor dem Kürzen) ebenso, Test zuerst rot |

## Konflikte und Auflösung

- Merge 1 (`release/5.5`): Versionszeilen (`MT_VERSION`, beide `manifest.json`) bleiben `1.0.0-dev`. `eng.toml`: `news_for` 1.0.0-dev, Text „Everything from 5.5.15 is included“, `news_past` bis 5.5.15, neu `news_5_5_15`, doppeltes `news_5_5_12` entfernt. `MpMutations.gml` `mp_ev_person_once`: Vereinigung (`chat` aus 1.0, `ahold`/`ahans` aus 5.5). `MpNpc.gml`: `mp_npc_do` behält die 1.0-Zähler `lw`/`lwf` und bekommt die 5.5-Laboraufzeichnung; `mp_npc_follow_one` behält die 1.0-Sperre (Ziel außerhalb des Rasters oder auf belegter Zelle) und gleitet danach wie 5.5.15. `MpLab.gml`: beide Registrierungen; das doppelte `mp_lab_mine_enter` aus 5.5 weg (1.0 hat die Bereitschaftsprüfung). `SteamTransportTests`: Prüfung `wrong_code` aus 5.5 übernommen. MODLOG: beide Einträge. MpChests, MpSorter, MpManager liefen ohne Konflikt; Lobby-Regeln (`chests`, `unlocks`) unverändert, kein `shu`.
- `mp_scan_storage` läuft auch in der Mine: `mod/gml/MpManager.gml:183` (außerhalb der `Dungeon`-Bedingung).
- Merge 3 (S17b): nur MODLOG und Registrierungen in `MpLab.gml` (beide behalten).
- Merge 4 (S16b): `native/net/Makefile` `WTESTS` mit `test_chan_dual` und `test_steam_flat`; MODLOG.

## Prüfungen (Stand `a071f35`)

| Prüfung | Ergebnis |
|---|---|
| `make check-all` in `native/net` (jetzt inkl. `fuzz-smoke` und Windows-Lader unter Wine) | grün, rc=0; 11 Fuzz-Ziele je 30 s ohne Fund; Wine-Harness lief (shutdown, rollback, load, foreign, fake, forwarders) |
| `make check-all` in `native/shim-spike` | grün |
| `make fuzz-smoke` vor dem SEC-18-Fix | Fund `fuzz_diag` (Eingang aus dem Audit, im Korpus `sec18-glued-keys`, vor dem Fix Abbruch rc 77) |
| `dotnet test` | 843 + 20 übersprungen, Integration 20 |
| GML `node --test --test-isolation=none tests/gml/` | 417/417; `chest5515`, `feeder5513`, `sortboxdup5514`, `npcplay` zusammen 45 grün |
| `tools/gmlcheck.sh` | 65 Dateien grün |
| `tools/check-news.sh` | OK (1.0.0-dev, 2 Punkte) |
| `tools/check-names.sh` | rc 1: 3 Treffer `MomiMpRelay` (`native/net/README.md`, `net_main.c`, `tools/windows/Beta.ps1`), schon auf `921b4cd` so (Erkennung des alten Relays), nicht aus diesem Merge |
| `tests/tools/test_setup_linux.sh` | vorher 1 rot (TST-01), jetzt alle grün |
| `native/shim-windows` `make test` (TST-02) | baut und ist unter Wine grün; die doppelten Typen hatte schon S12b entfernt (`harness_win.c` nutzt `winapi.h`) |

## Labor 7 (Port 7784)

Sicherung `~/.cache/mistria-lab7/backup-merge2`, Rückbau `restore-merge2.sh`: „restore OK lab7 merge2“, keine Laborprozesse übrig.

- `tests/lab/inv.sh --lab --quick`: I1, I2, I3, I9-K1 bis K5, I4-SOLO, I9-ERROR, I5-NOMOD alle PASS. Belege `~/.cache/mistria-lab7/inv-20261212-194141`.
- Sortierkiste mit Host in der Mine (`lab-up.sh`, a = Host, b = Joinerin, Relay aus diesem Baum): b markiert die Kiste `66.:24:13` (13 Holz, 2 Stein, 21 Rüben) als Sortierkiste, a geht in die Mine (Ort 25, Tutorial weggeklickt), b öffnet die Kiste und schließt mit Esc. Ergebnis bei a und b gleich: Holz und Stein in der Farmtruhe `32.:98:43` (2 → 15 Holz, 1 → 3 Stein), in der Sortierkiste nur die 21 Rüben. Host-Log „sort chest for the partner: 15 moved, 21 left“. Erneutes Öffnen bei b: nur die Rüben, keine Verdopplung. **grün.** Fotos im Ordner `2026-12-12-prod1-merge-welle2/`.

## Reviews

- code-reviewer (Merge): keine CRITICAL/HIGH. Zwei MEDIUM behoben (`14b0d8d`): doppelte Registrierung `mp_lab_npc_put` mit falscher Beschreibung; das 5.5-Gleiten konnte einen Schritt auf eine belegte Zelle schreiben, an der die 1.0-Sperre vorbeiging (jetzt: Gleiten endet, gesetzt auf die geprüfte Stelle).
- security-reviewer (Merge): keine CRITICAL/HIGH. MEDIUM 2 behoben (`9c7740b`, C/C#-Gleichlauf beim Fehlgrund). MEDIUM 1 offen (siehe unten).
- code-reviewer (B-14-Commits): keine CRITICAL/HIGH; MEDIUM `mp_dg_secrets` behoben (`a071f35`).

## Offen

- Security MEDIUM 1 (vorhanden seit S12b, mit echtem Steam jetzt die Live-Verbindung): läuft `net_stop` im Shutdown-Haken länger als 500 ms, folgt trotzdem das echte `SteamAPI_Shutdown`, während die Partner-Sitzung offen ist (`native/shim-spike/shim.c:454-470`, `native/shim-windows/steam_api64_proxy.c:488-497`). Vorschlag: bei Zeitüberschreitung wie im 200-ms-Zweig ohne echtes Shutdown zurückkehren, mit Harness-Fall.
- Gleiten auf belegter Zelle (`14b0d8d`) nur offline geprüft, `mp_npc_follow_one` hat keinen Offline-Test; im Labor nicht gesehen.
- Ein altes `mp_control.json` wird beim Start einmal übernommen und trifft seit `c94d513` echtes Steam (bekannt aus S17b).
- Echtes Steam (Abend B, B-03), Windows nur unter Wine. C#-`DiagReporter.Scrub` hat eine andere Regel (genau 16/32 Hex mit `\b`), verklebte Schlüssel bleiben dort stehen; nicht geändert.
- Leere, nicht versionierte Datei `9` im Worktree (vom 08.12., nicht von hier), nicht angefasst.
