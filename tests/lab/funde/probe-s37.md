# Funde probe-s37

Nummern F-probe-s37-<n>; Verzeichnis: tests/lab/funde.md

## F-probe-s37-1 q:crown_request_stone J

- Gefunden 2026-12-08 22:15 von tests/lab/fall.py, Stand f60899c
- Etappe 0: Abgabe auf b geht nicht: not active
- Status: Falsch-Alarm des Laufzeugs, behoben (Tageswechsel: e neben dem Bett schlief eine zweite Nacht, das Fenster "Level Up!" schliesst nur Escape); Fall neu gelaufen

## F-probe-s37-2 q:the_shooting_star_festival F

- Gefunden 2026-12-08 22:54 von tests/lab/fall.py, Stand f60899c
- nach Wiederbeitritt ungleich: done a True, b False
- Status: Falsch-Alarm des Laufzeugs, behoben (Wiederbeitritt vergleicht bei persoenlichen Quests nur noch Gold); Fall neu gelaufen

## F-probe-s37-3 s:break_water_seal J

- Gefunden 2026-12-08 23:35 von tests/lab/fall.py, Stand f60899c
- a: Szene 0-mal gelaufen, erwartet 1
- b: Szene 0-mal gelaufen, erwartet 1
- a: Merker gesehen False, erwartet True
- Status (Review 09.12.2026): Verdacht Laufzeug (Ankunftsszene adeline_quest_board im Grundstand ungesehen); Grundstand traegt sie jetzt als gesehen; Lauf probe-s37b

## F-probe-s37-4 s:ryis_two_hearts B

- Gefunden 2026-12-09 00:02 von tests/lab/fall.py, Stand f60899c
- b: Szene 0-mal gelaufen, erwartet 1
- Status: Falsch-Alarm des Laufzeugs, behoben (die Ankunftsszene adeline_quest_board des Grundstands lief beim Ausloesen noch; das Laufzeug spielt sie jetzt erst zu Ende); Fall neu gelaufen: gruen

## F-probe-s37-5 s:shooting_star_solo H

- Gefunden 2026-12-09 00:12 von tests/lab/fall.py, Stand f60899c
- b: Merker gesehen True, erwartet False
- Status: Falsch-Alarm des Laufzeugs, behoben (die Ankunftsszene adeline_quest_board des Grundstands lief beim Ausloesen noch; das Laufzeug spielt sie jetzt erst zu Ende); Fall neu gelaufen: gruen

## F-probe-s37-6 s:shooting_star_solo J

- Gefunden 2026-12-09 00:14 von tests/lab/fall.py, Stand f60899c
- a: Merker gesehen True, erwartet False
- Status: Falsch-Alarm des Laufzeugs, behoben (die Ankunftsszene adeline_quest_board des Grundstands lief beim Ausloesen noch; das Laufzeug spielt sie jetzt erst zu Ende); Fall neu gelaufen: gruen

## F-probe-s37-7 s:destroy_vines_eastern_road H

- Gefunden 2026-12-09 00:22 von tests/lab/fall.py, Stand f60899c
- b: Szene 0-mal gelaufen, erwartet 1
- Status (Review 09.12.2026): Laufzeug, kein Fund. Die Szene lief in der Stadt, ihr Wegpunkt destroy_vines_ari liegt an der Oststrasse (Std.gml:36-43 wirft dann "Unexpected NpcId"); der Fehler stand auf der Auslöserseite (J: b, F: a), nicht auf der Partnerseite. Neu: Raum aus dem Auslöseobjekt, Stand am Auslöser; Lauf probe-s37b

## F-probe-s37-8 s:destroy_vines_eastern_road J

- Gefunden 2026-12-09 00:23 von tests/lab/fall.py, Stand f60899c
- b: neue Fehlerzeile: [MT] progress scene_due_start failed: "runtime error: Unexpected NpcId: destroy_vines_ari\nVM backtrace:\n   0: assets/gml/scripts/GameplaySystems/Mist/Std.gml:43\n   1: assets/gml/scripts/GameplaySystems/Mist/Std.gml:377\n   2: <callback 0x55a1f28bee98>\n   3: assets/gml/scripts/Utilities/Misc/function_execute_alt.gml:3\n   4: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:92\n   5: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n   6: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n   7: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n   8: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n   9: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  10: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:69\n  11: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n  12: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n  13: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n  14: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n  15: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  16: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:660\n  17: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:680\n  18: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:419\n  19: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:424\n  20: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:93\n  21: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:266\n  22: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  23: <callback 0x55a1f28beb50>\n  24: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  25: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:123\n  26: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  27: <callback 0x55a1f28beab0>\n  28: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  29: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:492\n  30: <callback 0x55a1f28bea38>\n  31: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:489\n  32: assets/gml/scripts/mistria_together_multiplayer/MpBoot.gml:61\n  33: assets/gml/scripts/mmapi/mmapi.gml:222\n  34: <callback 0x55a1f28be998>\n  35: assets/gml/scripts/mmapi/mmapi.gml:221\n  36: assets/gml/objects/Game.gml:571"
- a: Szene 0-mal gelaufen, erwartet 1
- Status (Review 09.12.2026): Laufzeug, kein Fund. Die Szene lief in der Stadt, ihr Wegpunkt destroy_vines_ari liegt an der Oststrasse (Std.gml:36-43 wirft dann "Unexpected NpcId"); der Fehler stand auf der Auslöserseite (J: b, F: a), nicht auf der Partnerseite. Neu: Raum aus dem Auslöseobjekt, Stand am Auslöser; Lauf probe-s37b

## F-probe-s37-9 s:destroy_vines_eastern_road F

- Gefunden 2026-12-09 00:27 von tests/lab/fall.py, Stand f60899c
- a: neue Fehlerzeile: [MT] progress scene_due_start failed: "runtime error: Unexpected NpcId: destroy_vines_ari\nVM backtrace:\n   0: assets/gml/scripts/GameplaySystems/Mist/Std.gml:43\n   1: assets/gml/scripts/GameplaySystems/Mist/Std.gml:377\n   2: <callback 0x562c293fe6c8>\n   3: assets/gml/scripts/Utilities/Misc/function_execute_alt.gml:3\n   4: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:92\n   5: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n   6: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n   7: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n   8: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n   9: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  10: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:69\n  11: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n  12: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n  13: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n  14: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n  15: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  16: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:660\n  17: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:680\n  18: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:419\n  19: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:424\n  20: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:93\n  21: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:266\n  22: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  23: <callback 0x562c293fe380>\n  24: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  25: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:123\n  26: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  27: <callback 0x562c293fe2e0>\n  28: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  29: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:492\n  30: <callback 0x562c293fe268>\n  31: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:489\n  32: assets/gml/scripts/mistria_together_multiplayer/MpBoot.gml:61\n  33: assets/gml/scripts/mmapi/mmapi.gml:222\n  34: <callback 0x562c293fe1c8>\n  35: assets/gml/scripts/mmapi/mmapi.gml:221\n  36: assets/gml/objects/Game.gml:571"
- b: Szene 0-mal gelaufen, erwartet 1
- Status (Review 09.12.2026): Laufzeug, kein Fund. Die Szene lief in der Stadt, ihr Wegpunkt destroy_vines_ari liegt an der Oststrasse (Std.gml:36-43 wirft dann "Unexpected NpcId"); der Fehler stand auf der Auslöserseite (J: b, F: a), nicht auf der Partnerseite. Neu: Raum aus dem Auslöseobjekt, Stand am Auslöser; Lauf probe-s37b

## F-probe-s37-10 s:crafting_tutorial B

- Gefunden 2026-12-09 01:46 von tests/lab/fall.py, Stand f60899c
- b: Szene 0-mal gelaufen, erwartet 1
- Status: Falsch-Alarm des Laufzeugs, behoben (die Ankunftsszene adeline_quest_board des Grundstands lief beim Ausloesen noch; das Laufzeug spielt sie jetzt erst zu Ende); Fall neu gelaufen: gruen

## F-probe-s37-11 s:break_water_seal B

- Gefunden 2026-12-09 01:47 von tests/lab/fall.py, Stand f60899c
- b: Szene 0-mal gelaufen, erwartet 1
- Status: Falsch-Alarm des Laufzeugs, behoben (die Ankunftsszene adeline_quest_board des Grundstands lief beim Ausloesen noch; das Laufzeug spielt sie jetzt erst zu Ende); Fall neu gelaufen: gruen

## F-probe-s37-12 s:break_water_seal J

- Gefunden 2026-12-09 02:29 von tests/lab/fall.py, Stand f60899c
- a: Szene 0-mal gelaufen, erwartet 1
- b: Szene 0-mal gelaufen, erwartet 1
- a: Merker gesehen False, erwartet True
- Status: wie F-probe-s37-3

## F-probe-s37-13 s:destroy_vines_eastern_road H

- Gefunden 2026-12-09 02:50 von tests/lab/fall.py, Stand f60899c
- b: Szene 0-mal gelaufen, erwartet 1
- Status (Review 09.12.2026): Laufzeug, kein Fund. Die Szene lief in der Stadt, ihr Wegpunkt destroy_vines_ari liegt an der Oststrasse (Std.gml:36-43 wirft dann "Unexpected NpcId"); der Fehler stand auf der Auslöserseite (J: b, F: a), nicht auf der Partnerseite. Neu: Raum aus dem Auslöseobjekt, Stand am Auslöser; Lauf probe-s37b

## F-probe-s37-14 s:destroy_vines_eastern_road J

- Gefunden 2026-12-09 02:52 von tests/lab/fall.py, Stand f60899c
- b: neue Fehlerzeile: [MT] progress scene_due_start failed: "runtime error: Unexpected NpcId: destroy_vines_ari\nVM backtrace:\n   0: assets/gml/scripts/GameplaySystems/Mist/Std.gml:43\n   1: assets/gml/scripts/GameplaySystems/Mist/Std.gml:377\n   2: <callback 0x55b8e194e028>\n   3: assets/gml/scripts/Utilities/Misc/function_execute_alt.gml:3\n   4: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:92\n   5: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n   6: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n   7: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n   8: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n   9: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  10: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:69\n  11: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n  12: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n  13: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n  14: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n  15: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  16: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:660\n  17: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:680\n  18: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:419\n  19: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:424\n  20: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:93\n  21: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:266\n  22: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  23: <callback 0x55b8e194dce0>\n  24: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  25: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:123\n  26: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  27: <callback 0x55b8e194dc40>\n  28: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  29: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:492\n  30: <callback 0x55b8e194dbc8>\n  31: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:489\n  32: assets/gml/scripts/mistria_together_multiplayer/MpBoot.gml:61\n  33: assets/gml/scripts/mmapi/mmapi.gml:222\n  34: <callback 0x55b8e194db28>\n  35: assets/gml/scripts/mmapi/mmapi.gml:221\n  36: assets/gml/objects/Game.gml:571"
- a: Szene 0-mal gelaufen, erwartet 1
- Status (Review 09.12.2026): Laufzeug, kein Fund. Die Szene lief in der Stadt, ihr Wegpunkt destroy_vines_ari liegt an der Oststrasse (Std.gml:36-43 wirft dann "Unexpected NpcId"); der Fehler stand auf der Auslöserseite (J: b, F: a), nicht auf der Partnerseite. Neu: Raum aus dem Auslöseobjekt, Stand am Auslöser; Lauf probe-s37b

## F-probe-s37-15 s:destroy_vines_eastern_road F

- Gefunden 2026-12-09 02:55 von tests/lab/fall.py, Stand f60899c
- a: neue Fehlerzeile: [MT] progress scene_due_start failed: "runtime error: Unexpected NpcId: destroy_vines_ari\nVM backtrace:\n   0: assets/gml/scripts/GameplaySystems/Mist/Std.gml:43\n   1: assets/gml/scripts/GameplaySystems/Mist/Std.gml:377\n   2: <callback 0x56219f0e7848>\n   3: assets/gml/scripts/Utilities/Misc/function_execute_alt.gml:3\n   4: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:92\n   5: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n   6: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n   7: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n   8: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n   9: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  10: assets/gml/scripts/GameplaySystems/Mist/Callable.gml:69\n  11: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:580\n  12: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:418\n  13: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:367\n  14: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:313\n  15: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:237\n  16: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:660\n  17: assets/gml/scripts/GameplaySystems/Mist/MistRuntime.gml:680\n  18: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:419\n  19: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:424\n  20: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:93\n  21: assets/gml/scripts/GameplaySystems/Mist/Mist.gml:266\n  22: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  23: <callback 0x56219f0e7500>\n  24: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:84\n  25: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:123\n  26: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  27: <callback 0x56219f0e7460>\n  28: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:511\n  29: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:492\n  30: <callback 0x56219f0e73e8>\n  31: assets/gml/scripts/mistria_together_multiplayer/MpIntro.gml:489\n  32: assets/gml/scripts/mistria_together_multiplayer/MpBoot.gml:61\n  33: assets/gml/scripts/mmapi/mmapi.gml:222\n  34: <callback 0x56219f0e7348>\n  35: assets/gml/scripts/mmapi/mmapi.gml:221\n  36: assets/gml/objects/Game.gml:571"
- b: Szene 0-mal gelaufen, erwartet 1
- Status (Review 09.12.2026): Laufzeug, kein Fund. Die Szene lief in der Stadt, ihr Wegpunkt destroy_vines_ari liegt an der Oststrasse (Std.gml:36-43 wirft dann "Unexpected NpcId"); der Fehler stand auf der Auslöserseite (J: b, F: a), nicht auf der Partnerseite. Neu: Raum aus dem Auslöseobjekt, Stand am Auslöser; Lauf probe-s37b

## F-probe-s37-16 s:march_two_hearts H

- Gefunden 2026-12-09 03:05 von Hand aus drei Absturzberichten des Mods (a, 23:42, 01:50, 02:33), der Fall endete dreimal als Laborfehler "Szene nach 300 s nicht zu Ende"; seither prueft tests/lab/fall.py neue Absturzberichte (regel_absturz)
- a: nach dem Ende von march_two_hearts wechselt a in die Stadt, das Gespraech "greeting_ari" mit Olric startet und gleichzeitig die Ankunftsszene adeline_quest_board: ERROR t2.rs:241 "Conversation ... was already going on", das Spiel steht
- Bericht (Pfade bereinigt): docs/v6/s37/crash-march-two-hearts-H.json und .log.txt im Projektordner
- Status (Review 09.12.2026): Verdacht, nicht Absturz des Mods belegt: die Ankunftsszene des Grundstands startete zugleich mit dem Gruss; Grundstand traegt sie jetzt als gesehen; ein Lauf in probe-s37b
