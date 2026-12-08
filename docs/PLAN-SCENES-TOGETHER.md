# Szenen nur gemeinsam, Quests gemeinsam erledigt

Stand 07.12.2026, Zweig `feat/b48-scenes`, für 5.2.0-beta4.8. Gebaut und mit `tools/gmlcheck.sh` geprüft, **noch nicht im Labor gelaufen**
(Fälle ST1 bis ST12 und QS1 bis QS8 in `tests/lab/TESTS.md`). Kürzel: `Mod` = `mod/gml/`, `REF` = Spielcode der Referenz (Build 25915137,
Pfade ab `assets/gml/`), `FID` = Spieldaten der Referenz (`assets/fiddle/`). Zeilen unter „Vorher“ beziehen sich auf den Stand 8ec9f3c.

## Entscheidung (07.12.2026)

1. In einer Co-op-Sitzung startet keine Zwischensequenz für nur einen Spieler. Wer sie auslöst, sieht „Waiting for <Name> to arrive...“, bis
   beide im Raum sind; dann läuft sie auf beiden einmal. Der Wartende bleibt frei, der andere bekommt das Teleport-Angebot. Es gibt kein
   automatisches Allein-Abspielen, auch nicht ohne Verbindung. Solo-Spiel bleibt, wie es ist.
   Nachtrag v6/s05 (Tor E15): Ein Knopf „Play alone“ ist der ausdrückliche Ausweg. Nur die Wartende drückt ihn, nie ein Zeitablauf, einmal je Szene; der Host
   kann ihn mit der Regel `scene_solo` abschalten. Die Szene läuft dann nur bei ihr (`mp_scene_solo_is` in `MpIntro.gml`, Fenster in `MpSceneTp.gml`), die
   Szenen-Historie erreicht die Partnerin als gewohnter Fakt `cutscene_seen_<id>`: für sie startet sie nie noch einmal.
2. Quests werden gemeinsam erledigt: ein Questbuch, gemeinsamer Fortschritt je Etappe, ein Abschluss, Gegenstände für beide, Gold einmal,
   der Host entscheidet bei Zählern und gleichzeitigen Abgaben.

## Vorher (Stand 8ec9f3c)

Szenen, `Mod/MpIntro.gml`:

| Szenenart | Wie sie startet | Verhalten vorher | Beleg |
|---|---|---|---|
| Auslöser-Objekt (22 Szenen, z. B. `adeline_quest_board`) | `REF objects/meta/obj_cutscene_trigger.gml:21-24` | wartet, solange die Partnerin verbunden ist | `MpIntro.gml:99`, `:186-199` |
| Quest-Bereich (59 Szenen, Story und Herz-Szenen 2 bis 8) | `REF objects/characters/obj_ari.gml:1236-1281` | wartet, solange verbunden; nur eine Halte zugleich, eine zweite spielte allein | `MpIntro.gml:141-146`, `:249-253` |
| Dieselben, Partnerin nicht verbunden | | spielt allein (Rückfall G3 und Q4) | `MpIntro.gml:95`, `:197`, `:288` |
| Quest-Bereich mit handgesetztem Auslöser (7 Szenen, z. B. `repair_haydens_barn_pt_1`, `hayden_four_hearts`) | wie Quest-Bereich | spielte allein | `MpIntro.gml:88` |
| Wiederholbare Auslöser (8 Szenen: Festmorgen, Festaufbau ab Jahr 2) | Auslöser | spielte je Spieler allein | `MpIntro.gml:87` |
| Gespräch (letzte Aktion eines Gesprächs), Siegeltafel, Pferdestatue | `REF scripts/GameplaySystems/T2r.gml:1074-1079`, `REF objects/obj_seal_tablet.gml:85-88`, `REF objects/obj_horse_statue.gml:46` | spielte allein; zog die Partnerin nur mit, wenn sie im Raum war | `MpIntro.gml:97-99` |
| Direkt gestartet (`run_scene`): Schlüsseltür, Drachenschmiede, Feuer auf Ranken | `REF objects/obj_pq_door.gml:14`, `obj_pq_dragon_forge.gml:64`, `obj_fire_trigger.gml:12` | lief am Gate vorbei, immer allein, ohne die Partnerin | Gate hing nur an `request_scene` (`MpIntro.gml:51-57`) |
| Tagesende, Traum, Ohnmacht, Fest-Ergebnis, Rendezvous | siehe Ausnahmen | allein | `MpIntro.gml:85-89` |

Quests, `Mod/MpProgress.gml`:

| Punkt | Vorher | Beleg |
|---|---|---|
| Questbuch, Etappe, Abschluss | geteilt: `p_qs`, `p_qg`, `p_qd`; die Gegenseite rückt ohne Belohnung nach | `:244-266`, `:309-357` |
| Gegenstandsbelohnung | beide (`p_ql`, Schlüssel je Quest, Etappe und Tag) | `:380-506` |
| Gold, Ansehen | eine gemeinsame Zahl, der Host führt sie (`p_nd`, `p_nb`) | `:113-211` |
| Anschlagbrett | ein Brett; ein angenommener Auftrag verschwindet bei beiden | `:304-307`, `:1084-1086` |
| Abgabekisten, Museum, Siegel | geteilt, Beiträge addieren sich | `:359-378`, `:510-603` |
| Zähler (verkaufen, besiegen; 34 Quests) | je Spieler; ihre Weltkopie am Morgen setzte ihren Stand zurück | `REF scripts/GameplaySystems/Quests/QuestLog.gml:254-277`, `:1071-1078` |
| Beide geben dieselbe Etappe zugleich ab | beide zahlen, beide bekommen Gold: Gold doppelt | `REF QuestLog.gml:72-196` |
| Hinweis beim Partner | nur bei Gegenständen („You get the rewards too!“) | `:500-504` |
| Fest-Quests | jede Maschine schließt ihre eigene ab; keine Beute an den Partner | `:390-395` |

## Regel 1: ein Gate für alle Szenen

`mp_scene_gate(sc)` antwortet für jeden Start, egal woher er kommt (`request_scene` und, für die benannten Story-Szenen, `run_scene`):

- `""` Ausnahme (unten) oder Solo: startet wie im Spiel.
- `"go"` Partnerin steht im selben Raum, ist wach und in keiner anderen Szene: startet hier und per `sgo` bei ihr.
- `"wait"` sonst, auch wenn sie nicht verbunden ist.
- `"seen"` hier schon gespielt: startet nicht noch einmal (unverändert aus 4.5).

Warten hat drei Formen, je nachdem, ob das Spiel die Szene von selbst wieder anfragt:

| Form | Für | Mechanik | Endet |
|---|---|---|---|
| Auslöser | Szenen mit Auslöser-Objekt | wird neu gesetzt, sobald die Partnerin da ist oder der Spieler den Bereich verlassen hat (`mp_scene_rearm`) | Raumwechsel |
| Halte | Quest-Bereich | das Ziel der Quest zeigt so lange auf einen Ort, den es nicht gibt; mehrere Halten zugleich (`mp_qhold_*`) | Bereich oder Raum verlassen, Etappe weiter, Rolle aus |
| Fällig | alles, was das Spiel nicht noch einmal anfragt: Gespräch, Siegel, Statue, Schlüsseltür, Feuer | die Szene wird mit ihrem Raum gemerkt, steht in der Beidatei des Spielstands (`due`) und wird vom Mod gestartet, sobald beide in diesem Raum stehen (`mp_scene_due_*`) | gespielt; im Solo-Spiel startet sie, sobald man den Raum betritt |

Zustände einer Szene: *frei* → (Anfrage, Partnerin nicht im Raum) → *wartet* → (Partnerin im Raum) → *läuft auf beiden* → *gespielt*.
Aus *wartet* führt Weggehen zurück nach *frei* (Auslöser, Halte) oder lässt sie *fällig* stehen. Es gibt keinen Übergang *wartet* → *läuft allein*,
solange die Rolle Host oder Gast ist.

- Anzeige: Toast „Waiting for <Name> to arrive...“, ohne Verbindung „<Name> is not connected. This scene waits until you're both here.“
  (höchstens alle 10 s; bei einer fälligen Szene einmal je Besuch des Raums). Beim Partner das vorhandene Angebot „Waiting for you“ mit
  „Go there“ (`MpSceneTp.gml`), jetzt auch für fällige Szenen, solange der Wartende in deren Raum steht.
- Ausweg: Der Wartende ist nie festgehalten. Weggehen bricht ab, die Szene kommt beim nächsten Mal wieder.
- Uhr: Warten hält nichts an. Die Figur läuft, die Uhr läuft wie im Spiel; nur das Angebot beim Partner ist ein Fenster und pausiert wie jedes Menü.
- Keine Figur klemmt: Der Quest-Bereich wird gehalten, statt jede Anfrage abzuweisen (das Spiel setzt bei jeder Anfrage `set_idle_simple()`,
  `REF obj_ari.gml:1275`). Nach einem abgewiesenen Gespräch gibt der Mod die Dorfbewohnerin im nächsten Bild frei (das Spiel friert sie für die
  Szene ein, `REF T2r.gml:1077-1079`).
- Kein fremdes Auszahlen: Das Spiel merkt sich die Quest auch bei abgewiesener Szene und zahlt sie mit dem Ende irgendeiner Szene aus
  (`REF obj_ari.gml:1273`, `REF scripts/GameplaySystems/Mist/Mist.gml:518-523`). Für gehaltene Quests verhindert das `mp_qhold_vetoes` im
  `progress()`-Haken; bei einer fälligen Szene wird die Quest für den echten Start aufgehoben.

### Ausnahmen (starten weiter für einen Spieler)

| Szenen | Grund |
|---|---|
| Solo-Spiel (Rolle aus) | keine Sitzung; eine fällige Szene startet dort beim Betreten ihres Raums |
| `prologue`, `day_zero`, `farm_introduction`, `the_unusual_tree_pt_2`, `pet_dream`, `pet_arrival`, `bathhouse` | Einstieg und eigenes Haustier je Spieler, bezahltes Bad (unverändert) |
| Träume (`when_sleeping`: `full_restore`, `find_the_weathervane_setup`, `great_bird_0/1`) | laufen im Tagesende; die Nacht beginnt erst, wenn beide im Bett sind, damit ist niemand allein. Abweisen würde die Nacht stören |
| `sleep`, `dying` | eigenes Bett, eigene Ohnmacht; das Bett hat seine eigene Warteregel |
| `wedding`, `player_delivery`, `spouse_delivery`, `stork_delivery` | eigene Hochzeit, eigenes Kind; starten im Aufwachen, das danach abbricht (`REF scripts/GameplaySystems/Player/AriUtils.gml:85-103`) |
| Fest-Ergebnisse und Sternschnuppen-Abend (handgesetzter Auslöser ohne Quest-Bereich) | jeder Spieler hat sein eigenes Ergebnis und sein eigenes Rendezvous (`REF scripts/Festivals.gml:222-250`) |
| Rendezvous (`*_date`), Arena, Handwerks-Einführung | das Spiel startet sie mit `run_scene` und rechnet danach sofort ab (`REF scripts/Dates.gml:249-262`); abweisen ginge verloren |
| Alles in der Mine | Etagen sind je Spieler, es gibt dort keinen gemeinsamen Raum und keinen Teleport |
| Folgeszenen einer laufenden Szene | beide haben die Kette schon |

Neu im Gate gegenüber vorher: wiederholbare Auslöser (Festmorgen), Quest-Bereiche mit handgesetztem Auslöser, Gespräch, Siegel (auch
`dragon_tablet_pt_4`, das den Tag beendet), Statue, Schlüsseltür, Drachenschmiede, Ranken und Geheimnisse (`MP_DIRECT_SCENES`).

## Regel 2: Quests gemeinsam

- Unverändert: ein Questbuch, Etappe und Abschluss für beide, Gegenstände für beide, Gold als eine Zahl beim Host, ein Brett.
- Neu, Hinweis beim Partner: „<Name> took on a quest: …“, „… made progress on a quest: …“, „… finished a quest: …“. Nur aus Live-Ereignissen,
  nie beim Beitritt oder der Weltkopie; „finished“ entfällt, wenn gerade „You get the rewards too!“ kam.
- Neu, Zähler gehören beiden (`p_qc`): Was übrig ist, ist eine Zahl beim Host. Die Joinerin schickt ihren Zuwachs, der Host zieht ihn von seinem
  Ziel ab und schickt den Rest; sie setzt Ziel = eigener Zähler + Rest. Das Questbuch zeigt den gemeinsamen Stand von selbst
  (`REF scripts/UI/Anchor/Menus/QuestLogMenu.gml:555-584`). Die Weltkopie trägt den Rest mit (`qleft`), ihr Stand überlebt den Morgen. Verkauftes
  zählt wie bisher nur der Host (er verkauft die gemeinsame Kiste).
- Neu, eine Abgabe: Geben beide dieselbe Etappe ab, bevor sie voneinander hören, gilt die Abgabe des Hosts. Die Joinerin merkt sich ihre
  Abgabe (60 s) und nimmt sie zurück, wenn das Ereignis des Hosts für dieselbe Etappe kommt: Gegenstände und bezahltes Gold zurück, das
  erhaltene Gold zurück in den Topf, ihr Ansehens-Eintrag weg. Belohnungsgegenstände hat jeder einmal. Kein Sperrprotokoll, kein Warten beim Abgeben.
- Fest-Quests: wie bisher je Maschine, ohne Hinweis, ohne gemeinsamen Zähler (offene Ausnahme, nicht entschieden).

## Fälle

Szenen ST1 bis ST12, Quests QS1 bis QS8, Schritte in `tests/lab/TESTS.md`. Die alten Fälle G3 und Q4 (allein ohne Verbindung) und Q5b
gelten nicht mehr; ihre Erwartung steht jetzt in ST2.

## Offen und Risiken

- Nichts davon lief im Spiel. Am wenigsten sicher: das Freigeben der Dorfbewohnerin nach einem abgewiesenen Gespräch, der gemeinsame
  Tagesschluss durch `dragon_tablet_pt_4`, die Reihenfolge von Quest-Prüfung und Auszahlung im Bild nach einem Szenenende.
- Wer die Farm öffnet und allein spielt, sieht keine Story- und Fest-Szenen, bis der Partner da ist; dafür ist Solo da. Fest-Aufbau-Szenen
  starten zum Teil die Fest-Quest: ohne Partner am Festtag kein Fest für den Host.
- Eine fällige Szene hängt am Raum, in dem sie ausgelöst wurde. Ein neues Spiel ohne Laden räumt die Liste nicht (wie die Bindungen).
- Zwei Auslöser-Szenen im selben Raum: nur die letzte wird neu gesetzt; die andere kommt beim nächsten Betreten.
- Rücknahme der doppelten Abgabe gibt Gegenstände ohne Sterne zurück und kann bei fast leerem Geldbeutel einen Rest stehen lassen.
- Kronen-Wartezeit für beide: gebaut (S26, `mp_prog_on_quest_start` setzt `ARI.crown_cooldown = 7` bei einer Kronen-Quest des Partners; Fall S26-TC6, Labor 08.12.2026). „angenommen von“ im Questbuch, Nachholen von Szenen, die vor 4.8 allein liefen: nicht gebaut.
