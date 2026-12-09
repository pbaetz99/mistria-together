# Stand Scheibe 1, Runde 2 (08.12.2026)

Kurz: Die Erweiterung ist jetzt ein eigenes, freiwilliges Paket (`MistriaTogetherExt`). Ohne das Paket verhält sich der Mod wie 5.5.0: keine Spur im Spiel, ein Stand lädt auch ohne Mod. Das Paket liegt im Bündel unter `extras/` und wird mit `--ext` (Linux) oder `-Ext` (Windows) eingerichtet.

Was jetzt gilt:

1. Titelweg Co-op (Host Load Game, Joinerin Join a farm) läuft in allen drei Fällen: Paket fehlt, Paket da mit Schalter aus, Paket da mit Schalter ein.
2. Fehlt das Paket, ist der Schalter "Extension (test)" grau und nennt den Grund. Almanach und Kochseite zeigen keine Zusatzeinträge (Gekochte Gerichte 166/166, mit Paket 166/168).
3. Ein Partner mit anderer Erweiterung bekommt keine Ereignisse; beide Seiten sehen den Hinweis zur Version. Wird die Erweiterung wieder gleich, fließen die Ereignisse wieder.
4. Offen, nur dokumentiert: Schalter ein, dann aus lässt Quests, Barren und Brett-Einträge bis zum nächsten Morgen stehen.

Nicht geprüft: Windows-Setup, ein echter Partner mit 5.5.0, Speichern mit Paket und Neuladen mit Paket.

Bericht: `tests/lab/runs/2026-12-08-slice1-r2.md`. Labor 5 ist zurückgesetzt.
