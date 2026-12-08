# Perf-Lagen (tests/lab/perf-lagen.sh): Funktionstest 08.12.2026, KEINE Grundmessung

**Ergebnis: NICHT VERGLEICHBAR** (Labor 9). Grund: Abbruch übergangen (--ignore-gate): Auslagerung 4608208 kB > 0 kB: Messung auf einem auslagernden Host ist nicht belastbar; Speicher freimachen oder Messfenster ansagen. Die Zahlen zeigen nur, dass das Skript misst; sie sind keine Grundmessung.

Joinerin (b) ist die Messgröße von K3: Mittel unter 2 ms. p99 unter 4 ms und kein Tick über 8 ms sind der Vorschlag E21 (gilt erst nach Tor E21). Art: exakt = wie im Plan; näherung = Ersatzaufbau (Stern, Abweichung unter der Tabelle); offen = nicht gebaut. Ort = Ortsnummer des Spiels bei b am Ende der Lage, pause 0 = Spiel läuft, 4 = Dialog oder Menü offen.

## Joinerin (b)

| Lage | Art | s | Ort / pause am Ende | Tick Mittel ms | p99 ms | Tick max ms | Bild max ms | Ticks | drei teuerste Jobs (Mittel µs, Summe ms) | K3 | E21 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| hof | exakt | 20 | 32 / 0 | 0.76 | 4.00 | 11.79 | 33.38 | 407 | t_tick (592, 241), scan_grid (252, 103), f_npc (55, 68) | gruen | rot (p99, max) |
| stadt | exakt | 20 | 32 / 0 | 0.94 | 3.70 | 20.43 | 283.76 | 400 | t_tick (755, 302), scan_grid (253, 101), write_state (216, 87) | gruen | rot (max) |
| werkzeug | exakt | 20 | 32 / 0 | 2.23 | 5.10 | 5.19 | 33.11 | 396 | t_tick (2102, 832), scan_grid (1609, 637), sg_hps (588, 229) | rot | rot (p99) |
| menue | exakt | 20 | 32 / 4 | 0.75 | 3.30 | 15.18 | 33.78 | 410 | t_tick (555, 227), scan_grid (197, 81), t_progress (170, 70) | gruen | rot (max) |
| laden | exakt | 20 | 32 / 4 | 0.64 | 2.70 | 3.32 | 32.90 | 410 | t_tick (509, 209), scan_grid (185, 76), f_tags (37, 46) | gruen | gruen |
| szene | exakt | 20 | 32 / 5 | 0.81 | 3.30 | 20.28 | 35.69 | 410 | t_tick (648, 266), scan_grid (238, 98), write_state (168, 69) | gruen | rot (max) |
| wasser * | näherung | 20 | 10 / 0 | 0.70 | 2.20 | 2.44 | 32.96 | 403 | t_tick (577, 232), write_state (223, 90), f_npc (68, 82) | gruen | gruen |
| mine * | näherung | 20 | 25 / 0 | 0.72 | 1.70 | 10.20 | 36.53 | 423 | t_tick (566, 239), write_state (387, 164), f_npc (90, 114) | gruen | rot (max) |
| fest | offen | - | - | - | - | - | - | - | offen: kein Festtag-Aufbau im Labor bekannt (Kalender setzen und Festraum laden); Fall offen, siehe Bericht | - | - |
| tageswechsel | exakt | 90 | 66 / 0 | 1.31 | 2.50 | 414.24 | 1342.84 | 1737 | t_tick (1112, 1932), joiner_day (726, 1260), read_state (147, 256) | gruen | rot (max) |
| beitritt | exakt | 20 | 32 / 0 | 0.38 | 1.00 | 2.76 | 33.61 | 375 | t_tick (326, 122), f_npc (64, 72), read_state (149, 56) | gruen | gruen |
| speichern | exakt | 20 | 32 / 0 | 0.90 | 4.20 | 12.97 | 422.70 | 436 | t_tick (718, 313), scan_grid (298, 130), f_npc (82, 107) | gruen | rot (p99, max) |

- * wasser: Strand und Laufen am Wasser; Schwimmen und Angeln sind nicht gebaut
- * mine: Mine betreten, alle 6 s eine Fledermaus daneben, Laufen hin und her, unverwundbar; keine Schwerthiebe (kein sicherer Tastendruck bekannt), also Monster-KI ohne eigenen Angriff

## Host (a)

| Lage | Art | s | Ort / pause am Ende | Tick Mittel ms | p99 ms | Tick max ms | Bild max ms | Ticks | drei teuerste Jobs (Mittel µs, Summe ms) | K3 | E21 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| hof | exakt | 20 | 32 / 0 | 0.62 | 2.40 | 3.39 | 46.68 | 406 | t_tick (483, 196), scan_grid (170, 69), t_progress (101, 41) | gruen | gruen |
| stadt | exakt | 20 | 32 / 0 | 0.78 | 2.90 | 11.96 | 46.67 | 406 | t_tick (581, 236), scan_grid (174, 71), t_progress (158, 64) | gruen | rot (max) |
| werkzeug | exakt | 20 | 32 / 0 | 0.68 | 2.70 | 3.79 | 47.09 | 396 | t_tick (535, 212), scan_grid (171, 68), read_state (126, 50) | gruen | gruen |
| menue | exakt | 20 | 32 / 4 | 0.73 | 3.10 | 3.43 | 47.33 | 413 | t_tick (561, 232), scan_grid (189, 78), f_tags (51, 63) | gruen | gruen |
| laden | exakt | 20 | 32 / 4 | 0.69 | 2.60 | 12.81 | 46.89 | 414 | t_tick (501, 207), scan_grid (179, 74), t_progress (150, 62) | gruen | rot (max) |
| szene | exakt | 20 | 32 / 5 | 0.78 | 3.00 | 18.51 | 46.34 | 410 | t_tick (632, 259), scan_grid (236, 97), write_state (171, 70) | gruen | rot (max) |
| wasser * | näherung | 20 | 10 / 0 | 0.69 | 3.00 | 3.44 | 46.35 | 403 | t_tick (542, 218), scan_grid (197, 80), t_progress (113, 45) | gruen | gruen |
| mine * | näherung | 20 | 25 / 0 | 0.87 | 3.70 | 4.48 | 46.67 | 424 | t_tick (691, 293), scan_grid (229, 97), read_state (152, 64) | gruen | gruen |
| fest | offen | - | - | - | - | - | - | - | offen: kein Festtag-Aufbau im Labor bekannt (Kalender setzen und Festraum laden); Fall offen, siehe Bericht | - | - |
| tageswechsel | exakt | 90 | 66 / 0 | 0.96 | 4.20 | 387.95 | 1349.90 | 1790 | t_world (420, 753), t_tick (403, 722), t_progress (114, 203) | gruen | rot (p99, max) |
| beitritt | exakt | 20 | 32 / 0 | 0.69 | 3.20 | 4.47 | 47.04 | 413 | t_tick (547, 226), scan_grid (188, 78), write_state (126, 52) | gruen | gruen |
| speichern | exakt | 20 | 32 / 0 | 0.82 | 4.00 | 14.30 | 441.66 | 436 | t_tick (606, 264), scan_grid (214, 93), t_progress (178, 78) | gruen | rot (p99, max) |

## Host: Last, Speicher, Auslagerung je Lage

| Lage | Last 1 min | frei MB (verfügbar) | Auslagerung kB | ausgelagerte Seiten in der Lage |
|---|---|---|---|---|
| hof | 4.56 | 30618 | 4309828 | 842 |
| stadt | 5.74 | 25088 | 4309272 | 19 |
| werkzeug | 5.44 | 24781 | 4308484 | 0 |
| menue | 8.62 | 24371 | 4305272 | 0 |
| laden | 8.14 | 24678 | 4305012 | 0 |
| szene | 5.93 | 24781 | 4300372 | 0 |
| wasser | 5.54 | 24883 | 4299544 | 0 |
| mine | 6.96 | 19456 | 4625812 | 80278 |
| tageswechsel | 5.09 | 19149 | 4608340 | 0 |
| beitritt | 5.01 | 24474 | 4608208 | 0 |
| speichern | 5.96 | 19456 | 5092036 | 115884 |

Rote Lagen (K3): werkzeug
