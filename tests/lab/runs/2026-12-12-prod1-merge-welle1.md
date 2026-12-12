# PROD 1: Merge Welle 1 nach release/1.0, 12.12.2026

Merge-Ort: Worktree `~/.cache/mistria-wt/r60` (Zweig `release/1.0`), Stand vorher `a2ef186`, nicht gepusht.

| Reihenfolge | Zweig | Merge-Commit | Konflikte |
|---|---|---|---|
| 1 | `v6/merge-55` `13dff50` (AP1) | `1208f55` | keine (Fast-Forward-nah: `a2ef186` ist Vorfahr, Konflikte stehen in `docs/v6/merge-55-konflikte.md`) |
| 2 | `v6/s17a-sitzung-udp` `8c14c6a` (AP3) | `44f95b2` | nur `MODLOG.md` (beide Einträge behalten) |
| 3 | `v6/s12a-steam-attrappe` `a55f12a` (AP2, M2) | `07f0e03` | nur `MODLOG.md` |
| 4 | `v6/s23a-steam-gates` `e12a2d0` | `ed03fef` | nur `MODLOG.md` |
| 5 | `v6/beta-kanal` `931e3f7` | `521073c` | nur `MODLOG.md` |

Die MODLOG-Konflikte waren reine Doppel-Einträge am Dateianfang; beide Seiten stehen jetzt untereinander, ohne Zeilenverlust (vom Reviewer gegen alle fünf Zweige gezählt).

## Version
`98a5043`: `MT_VERSION`, `mod/manifest.json`, `mod-ext/manifest.json` auf `1.0.0-dev`. `mt_ver_newer` zählt eine führende 1 als 1000, damit `1.0.0-dev` und `1.0.0` neuer sind als jede `5.5.x`. Test zuerst rot (`tests/gml/newschain.test.js`), dann grün. `check-news` verlangte `news_for` = Manifestversion: `news_for = "1.0.0-dev"` mit zwei Zeilen Platzhaltertext, der 5.5.12-Text liegt als `news_5_5_12` in `news_past`.
`ee24cd5` (Fund des Reviewers): `version_tuple` im Baukasten (`ext-kit/werkzeuge/kit/common.py`) hielt `1.0.0-dev` für älter als `mod_min` 5.5.3; gleiche Regel, Test `tests/studio/test_version.py` zuerst rot.

## Prüfungen (auf `ee24cd5`, Ausnahme Labor: Stand `98a5043`, danach nur Baukasten-Python)
- gmlcheck 64 Dateien, `node --test tests/gml/` 355/355, check-names, check-news (+ Selbsttest) grün
- `dotnet test`: Relay.Tests 843 grün (18 übersprungen, Interop mit C-Netz), IntegrationTests 20 grün
- `make -C native/net check-all` Exit 0 (test, tsan, win, test-win unter Wine, check-winapi, check-momi-pin)
- `tests/studio` 3 Tests grün
- Labor 7 (Port 7784), `tests/lab/inv.sh --lab --quick`: I1, I2, I3, I9-K1 bis K5, I4-SOLO, I9-ERROR, I5-NOMOD alle PASS; `restore-r10.sh`: restore OK, keine Prozesse. Belege `~/.cache/mistria-lab7/inv-20261212-141615`.
- code-reviewer über die Merge-Auflösungen: kein CRITICAL/HIGH, MEDIUM Baukasten (behoben), MEDIUM `Renamed()` im Relay (offen).

## Offen
- `relay/MistriaTogether.Relay/Legacy/Upkeep.cs:121` (`Renamed()`): `Version.TryParse("1.0.0") >= 5.5` ist false, das Löschen der 4.x-Moddaten läuft auf der 1.0-Linie nie. Nur relevant bei Umstieg 4.x direkt auf 1.0, nicht für die Beta.
- `mt_ver_newer`: `1.0.0-beta1` zählt neuer als `1.0.0` (nur Ziffern gelesen); Vorabnamen mit Zahl vermeiden.
- Platzhaltertext der Neuigkeiten für 1.0.0-dev ersetzen; Windows nicht geprüft.
