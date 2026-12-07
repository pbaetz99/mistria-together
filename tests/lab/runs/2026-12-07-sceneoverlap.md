# Laborlauf 07.12.2026 – Partnerfigur in Szenen auf freiem Platz (Zweig hotfix/scene-partner-overlap)

Labor 2 (Port 7779), a = Host, b = Joinerin, zwei echte Spiele, Mod vom Zweig (Basis b33fd43). Messwerte über `mp_lab_ghost`
(`off` gewählter Versatz, `def_blocked` alter fester Platz wäre belegt, `hit` gewählter Platz überlappt einen Szenendarsteller),
Fotos beider Seiten angesehen. Fotos liegen in `/tmp/claude-1000/-home-baetz-ProtonDrive-Claude-Projekte-mistria-multiplayer/8e2238ac-c57c-42e9-960a-836f6907515e/scratchpad/sceneoverlap/`.

| Szene | Ort | Messung | Fotos |
|---|---|---|---|
| repair_the_inn_pt_2 | Stadtplatz, dann Gasthaus innen (23 Darsteller) | a: Platz rechts frei, dann `def_blocked` wahr beim Gehen (871,1792 / 798,1681 / 816,1672): Wechsel auf oben (0,-16), `hit` falsch; b gleich; im Gasthaus a (256,510) wechselt links/rechts | inn-a.png, inn2-a.png, inn-2-a.png, inn-4-b.png, post2-b.png |
| adeline_quest_board | Stadt | b: alter Platz links durch Adeline belegt, Geist steht rechts (off +16, `def_blocked` wahr, `hit` falsch); Figur geht y 1760 -> 1734 -> 1760, Wahl bleibt | aqb3-b.png, aqb3-a.png, aqb6-1-b.png |
| repair_the_bridge_pt_1 | Brücke im Freien | alter Platz nie belegt, Geist rechts (a) und links (b), `hit` falsch, Fotos ohne Überlappung | bridge1-b.png, bridge1s-12-a.png |
| jos_cooking_class | Gasthaus innen (Kochkurs) | Figur geht (246,308) -> (214,268) -> (140,232) -> (328,334): off +16, dann (0,+16) wenn beide Seiten besetzt (Gast links, Gast rechts am Tisch), `hit` falsch | josS-9-b.png, josS-13-a.png, josS-13-a-zoom.png |
| stinky_stamina_potion | Dells Kessel | alter Platz frei, kein Eingriff nötig, Fotos ohne Überlappung | stinky-a.png, stinky-b.png |

Gehen in der Szene (Neuwahl): inn pt_2, adeline_quest_board und jos_cooking_class (Figur wird vom Szenenskript bewegt).
Gewählter Platz ist in keiner der Messungen belegt (`hit` immer falsch).

## Befunde

- Absturz beider Spiele (`propery access on object without an instance`, `Mist/Std.gml:440`, `error_log.json` in
  `/tmp/claude-1000/-home-baetz-ProtonDrive-Claude-Projekte-mistria-multiplayer/8e2238ac-c57c-42e9-960a-836f6907515e/scratchpad/sceneoverlap/crash-goto-in-scene-a.json` und `-b.json`): ich hatte `goto farm` per Konsole gegeben, während `adeline_quest_board` lief.
  Das Szenenskript läuft im neuen Raum weiter und greift auf Darsteller zu, die es nicht mehr gibt. Regel: nie `goto` während einer Szene.
  Kein Fehler des Mods; Labor neu aufgesetzt.
- Auffällig, ungeklärt: b zeigte bei `repair_the_inn_pt_2` nach dem Ortswechsel ins Gasthaus noch lange die Position vom Stadtplatz
  (816,1672), während a schon im Gasthaus war; die Szene bei b lief erst weiter, als bei b selbst `e` gedrückt wurde. Nicht Teil dieses Fixes.
- Senkrechter Platz (0, +-16) steht optisch halb vor der eigenen Figur (jos_cooking_class, Foto josS-13-a-zoom.png).

## Zustand danach

Spiele beider Instanzen gestoppt, Port 7779 frei, Saves von a und b aus der Sicherung vor dem Lauf zurückgespielt (111 Dateien),
Mod im Labor 2 wieder der Zweig feat/crash-save (253147f). Die Sidecars unter `momi_mp/` wurden nicht zurückgespielt.
