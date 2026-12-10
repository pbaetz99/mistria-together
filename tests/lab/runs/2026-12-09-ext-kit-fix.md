# Labortest Erweiterungs-Baukasten, Nachbesserung (09.12.2026)

Spur extkit-fix, Zweig `feat/ext-kit`, Labor 9 (Port 7786), a = Host, b = Joinerin, zwei echte Spiele (gamescope). Bereitstellung mit `tools/deploy.sh --ext <Scratch-Checkout>`, nie `--prod`. Das Paket im Scratch-Checkout (`mod-ext/`) hatte absichtlich kaputte Tabellen, das `mod/` die neue Absicherung.

## Ergebnis

| Fall | Ergebnis | Beleg |
|---|---|---|
| Kennung mit Paket-Prüfsumme (`kennung` in paket.toml) | PASS | beide Spiele: `slice1:90.2739.1817.19.4043679988.abcdef123456` (Tabellen-Hash plus `.kennung`) |
| Laden `von = "acht"` (Text statt Zahl) | PASS | Log `ext: shop zz_mt_kraemer: von/bis must be numbers, using 0 and 24`, kein Absturz |
| Welt, Gruppe mit unbekanntem Objekt und `anzahl = "zwei"` | PASS | Log `welt: group kaputt1 FAILED ...`, die guten Gruppen schreiben weiter (`kraut 6 written`, `erz 2 written`) |
| Welt, Gruppe mit unbekanntem Monster | PASS nach Korrektur | vor der Korrektur brach ein Fehler den ganzen Raum ab (`room FAILED`, auch die guten Gruppen fehlten); nach der Korrektur `group kaputt2 FAILED`, die übrigen Gruppen spawnen, `room FAILED` 0 mal |
| Musik `spur = 5` (Zahl statt Text) | PASS | Regelfunktion (`mp_lab_exs music`) antwortet ohne Fehler (im Labor nur dieser Aufruf, wie bisher wirkt die Tabelle nur im Dungeon) |
| Tür mit unbekanntem Ziel und Text als Versatz | PASS | Log `doors: door kaputt switched off FAILED "Unexpected LocationId: no_such_place_xyz"`, die gute Tür `haus` bleibt, kein Absturz |
| Tageswechsel (beide schlafen) mit kaputten Tabellen | PASS | neuer Tag, Banner `Errors=0` auf a und b |
| Labor zurückgespielt | PASS | `restore OK lab9 extfix`, Unterschied zur Sicherung `backup-extfix` leer, keine Laborprozesse mehr |

Fotos: `docs/ext-kit/mod/fix-01-kaputte-tabellen.png` (Dorf mit Figur, Platten und Pflanzen bei kaputten Tabellen), `fix-02-tageswechsel.png` (Morgen nach dem Tageswechsel).

## Befund aus dieser Probe

Ein einziger unbekannter Monstername brach `mp_w_on_room` komplett ab. Behoben: je Monster- und Vogelgruppe ein eigenes try/catch in `mod/gml/MpExtWelt.gml`. Nicht abgesichert bleibt ein unbekannter Ortsname einer Gruppe (`string_to_location_id` vor dem try); die Prüfregel R16 fängt ihn schon im Baukasten.

## Nicht getestet

Hinweis-Toast `ext_table_bad` im Bild (im Labor nur im Log belegt), Dungeon-Musik, Windows.
