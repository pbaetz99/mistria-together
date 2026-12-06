# Plan: Haus und Einrichtung für zwei

Stand 05.12.2026, nur Planung (Spielcode nur gelesen, nichts gestartet, nichts gebaut).
Kürzel: `REF` = `/home/baetz/.cache/mistria-ref/build-25915137/assets/gml/` (Spielcode, nur lesen), `Mod` = `mod/gml/`.

## Kurz gesagt (für euch beide)

Ihr habt **ein** Haus, auf dem Hof des Hosts. Das Haus selbst funktioniert schon ziemlich gut gemeinsam. Eine zweite Farm-Hütte als „ihr eigenes Haus“ geht in diesem Spiel nicht, ohne eure Spielstände zu gefährden. Der ehrliche Ersatz ist **ein eigenes Zimmer im gemeinsamen Haus**, und das gibt es fast schon durch die Betten (`feat/bed`).

**Empfehlung:** Erste Welle bauen (ca. 6–8 Stunden). Danach merkt ihr:

1. **Der Hausstil von außen (Stein, Holz usw.) ist bei beiden gleich.** Heute ändert der Kauf ihn nur beim Käufer.
2. **Teppiche, die einer legt oder aufnimmt, liegen sofort auch beim anderen** und überleben die Nacht.
3. **Ihr seht es, wenn der Partner das Haus ausbaut** („Partner upgraded the house.“), statt es später zu entdecken.
4. **Tapete und Boden** zeigt sich beim anderen sofort, wenn er im selben Raum steht (heute erst beim nächsten Betreten).

Zweite Welle: Gegenstände auf Tischen und Regalen live, Bauplan-Rollen für Brücke und Treppe auch für den Partner.

**Was nicht geht:** ein zweites Farmhaus, ein zweites Innenhaus oder ein fremdes Gebäude als „Zuhause“ von ihr. Eine Auswahl „own / shared“ im Co-op-Reiter wäre unwahr, deshalb gibt es sie nicht. Details unten.

---

## Abhängigkeiten zu laufender Arbeit

| Laufende Arbeit | Berührt |
|---|---|
| Bett / Doppelbett / Schlafen abbrechen (`feat/bed`, `Mod/MpDay.gml:166-219`) | Das „eigene Zimmer“ ist ein Bett (Punkt 6). Hier nichts doppelt bauen. |
| Heirat (`feat/marry`), Romanze (`feat/romance`) | Das Spiel nutzt „spouse“ in `REF scripts/GameplaySystems/Cycle/EndDay.gml` und `.../Data/Grid/GridActions/Interact.gml`. Ob ein Ehepartner-NPC das Haus oder das Bett belegt, ist **unbelegt**. Vor Punkt 6 mit dieser Arbeit abstimmen. |
| Koop-Intro / Szenen (`feat/intro`) | keine Überschneidung. |
| Eingebaut-Plan (`docs/PLAN-NATIVE.md`) | Text-Regeln dort gelten hier (MpLocale, eng.toml). |

---

## Entscheidungen (05.12.2026)

- **Ein Haus für beide. Kein zweites Haus, keine Auswahl „own / shared“ im Co-op-Reiter.** Die Wahl würde nichts ändern, was das Spiel zeigt. Eigenes Zimmer = eigenes Bett im Ost- oder Westflügel (Punkt 6), ohne neuen Code.
- **Der Host-Spielstand bleibt die Wahrheit.** Der Haus-Zustand bleibt in den vorhandenen Wegen (Snapshot, `p_hm`, Raum-Events). Keine neue Mod-Datei, kein modsave. Beide Spielstände bleiben ohne Mod ladbar, weil nur vorhandene Spielfelder gefüllt werden.
- **Bezahlt wird einmal, beim Käufer.** Der Partner bekommt nur das Ergebnis, nie eine zweite Rechnung (Tabelle „Doppelt gezählt?“ unten).
- **Neue Ereignisse tragen immer den Raum** (`loc`), wie die vorhandenen. So gelten sie auch, wenn der andere in einem anderen Raum steht (`Mod/MpMutations.gml:529-540`).
- **Texte** nur über `MpLocale.gml` und `eng.toml`, englisch, kurz, als Spiel-Hinweis (`create_notification`, wie `Mod/MpDay.gml:219`). Keine neue Oberfläche.

---

## Wie das Haus im Spiel gebaut ist (Beleg)

- Sieben Orte zählen als Haus: `PlayerHome`, `West`, `East`, `North` und drei obere Räume (`UpperCentral`, `UpperWest`, `UpperEast`). Prüfung `is_home_location`: `REF scripts/GameplaySystems/Locations/Location.gml:152`, Nachbarn `:166-187`.
- Ausbau, Stock und Aussehen sind **globale Zahlen und Namen**, kein Gitter-Objekt: `DECOR.size_upgrade`, `DECOR.upper_floor`, `DECOR.variant` (`REF scripts/GameplaySystems/Decor.gml:49`), dazu Tapete und Boden je Raum (`Decor.gml:165-179`). Gespeichert im Spieler-Block (`REF scripts/Serialization/SaveGame.gml:117-123`, geladen `.../Cycle/LoadGame.gml:234-237,280-282`).
- Der Ausbau schaltet nur Wege-Flags im Gitter von `PlayerHome` um (`Decor.gml:349-375`). Die sichtbaren Wand-Ebenen und der Außen-Stil werden **beim Betreten des Raums** gesetzt (`Decor.gml:165-179`, Varianten `:458-519`).
- Kauf bei Ryis: Ausbau und Stock `REF objects/ledgers/obj_ryis_store.gml:110-125`, Stil `:167,239-240`. Preise in `REF fiddle/player_home.toml` (Large 5000 Gold + 500 Holz + 500 Stein; LargeWest 15000 + 20 Eisen; LargeWestEast 25000 + 20 Silber; Stock 50000 + Zutaten).
- Möbel sind Gitter-Objekte (`node_object_id`). **Teppiche liegen in eigenen Feldern** (`node_rug_id`, `node_rug_parent`): `REF scripts/GameplaySystems/Data/Grid/Furniture.gml:571-700`, `GridUtils.gml:109`. **Dinge auf Tischen** liegen im `child_grid` des Möbelstücks, gespeichert als `sub_grid_blob` (`REF .../Grid/Grid.gml:1266-1365`).
- Tapete und Boden benutzen: nur in Haus-Räumen (`REF scripts/GameplaySystems/Items/use_item.gml:63-69`, Ausführung `REF scripts/Player/AriFsm.gml:2692-2697`). Möbel stellen: `use_item.gml:87-96` (nur in `placeable_locations`). Möbel aufnehmen gibt das Teil als Gegenstand zurück (`REF .../GridActions/Pick.gml:381-521`).

## Wie der Mod das heute abdeckt

| Ding | Heute | Beleg |
|---|---|---|
| Ausbau, Stock, Farm-Erweiterung, Tapete, Boden | Ereignis `p_hm` bei Änderung, dazu Snapshot (Beitritt, jeder Morgen) | `Mod/MpProgress.gml:737-766`, Verteiler `:891`, Snapshot-Kopf `Mod/MpWorld.gml:85-95` |
| Möbel setzen / entfernen im aktuellen Raum | `fspawn`, `spawn`, `gone` | `Mod/MpMutations.gml:130-150` (Abtastung nur des eigenen Raums), `:565-615` |
| Möbel in einem Raum, in dem der andere nicht steht | gilt trotzdem, weil Ereignisse einen Raum tragen | `Mod/MpMutations.gml:529-540` |
| Truhen in anderen Räumen | `mp_scan_storage` alle 30 Bilder | `Mod/MpMutations.gml:255-275` |
| Betten, Doppelbett | eigene Logik | `Mod/MpDay.gml:166-219` |

---

## Lücken für zwei Spieler

### 1. Hausstil (`DECOR.variant`) wird nicht gesendet — **erste Welle**

- **Was ihr seht:** Einer kauft bei Ryis den neuen Look, der andere sieht von außen weiter die alte Hütte, auch nach dem Morgen-Snapshot.
- **Heute:** `p_hm` trägt `fx, hu, uf, wp, fl`, nicht den Stil (`Mod/MpProgress.gml:738-741`). Der Snapshot-Kopf hat ebenfalls kein `variant` (`Mod/MpWorld.gml:85-95`, keine Treffer in `MpWorld.gml`/`MpProgress.gml`). Das Spiel setzt `DECOR.variant` beim Kauf (`obj_ryis_store.gml:239`) und zeichnet den Stil beim Betreten (`Decor.gml:458-519`).
- **Bauen:**
  1. `mp_prog_home_state()` um `vr: DECOR.variant` erweitern.
  2. `mp_prog_on_home`: `if (_ev[$ "vr"] != undefined) { DECOR.variant = _ev.vr; }` (alte Spieler ohne Feld bleiben unberührt).
  3. Snapshot-Kopf in `mp_world_serialize` um `variant` ergänzen, in `mp_world_apply` beim Setzen von `upper_floor`/Böden mit setzen, mit `[$ ]`-Schutz für ältere Snapshots.
  4. Hinweis-Text aus Punkt 5.
- **Aufwand:** 1–1,5 h.
- **Risiko:** niedrig. Reiner Zahlenwert, keine Gegenstände.
- **Unbelegt:** ob der Außen-Stil auch im bereits geladenen Hof-Raum sofort wechselt (Decor setzt ihn nur im Raum-Aufbau). Annahme: erst beim nächsten Betreten, gleich wie Tapete.

### 2. Teppiche werden nicht live synchronisiert — **erste Welle**

- **Was ihr seht:** Einer legt einen Teppich oder nimmt ihn auf. Beim anderen ändert sich nichts bis zum nächsten Morgen, und wenn der andere im Raum etwas stellt, kann der Teppich wieder verschwinden.
- **Heute:** `mp_grid_snapshot` liest nur `node_object_id` (`Mod/MpMutations.gml:21-130`). Teppiche stehen in `node_rug_id` (`GridUtils.gml:109`), das ist nicht dabei. Im Snapshot (Morgen) sind sie dabei, weil das Spiel sie serialisiert (`Furniture.gml:571-700`). Es gibt keinen Teppich-Handler (`grep rug` in `Mod/*.gml` ohne Treffer).
- **Bauen:**
  1. Zweite Abtastung in `mp_scan_grid` (`Mod/MpMutations.gml:130-`): Teppich-Zellen als Mini-Signatur (`Zelle:Objekt-Id`), nur für Haus-Räume (`is_home_location`), im vorhandenen Bild-Takt.
  2. Neue Ereignisse `rspawn` / `rgone` mit `loc` und Zelle, in `mp_emit_*` und `mp_apply_event` neben `fspawn` / `gone`.
  3. Anwenden mit der **eigenen Schreibfunktion des Spiels** für Teppiche (den Namen liefert `Furniture.gml:571-700`, beim Bauen dort ablesen), nie `node_rug_id` direkt setzen.
  4. `rgone` löscht **ohne Item-Drop** (wie `gone`, `Mod/MpMutations.gml:572-573`). Der Aufnehmer hat das Item schon bekommen (`Pick.gml`).
  5. Danach `mp_grid_rebase()` wie bei den anderen Ereignissen, damit der Empfänger das Ereignis nicht als eigene Änderung zurücksendet.
- **Aufwand:** 3–4 h plus Lab-Test.
- **Risiko:** mittel. Ein Teppich liegt unter einem Möbel, und die Reihenfolge Teppich / Möbel im gleichen Bild kann stören. Eigene Änderung wird durch Rebase nicht zurückgespielt, das muss getestet werden (Echo).
- **Unbelegt:** wie die Schreibfunktion für Teppiche heißt und ob sie wie `write_node` einen `Furniture`-Knoten liefert. Ob der Teppich-Wert auch in `create_grid_object_serialization_data` steckt.

### 3. Dinge auf Tischen und Regalen live — **zweite Welle**

- **Was ihr seht:** Einer stellt eine Vase auf den Tisch. Der andere sieht sie erst am nächsten Morgen. Stellt der andere dazwischen etwas auf den Tisch, überschreibt der Snapshot es am Morgen.
- **Heute:** Der Tisch selbst kommt per `fspawn` (`MpMutations.gml:592-615`), der Inhalt des `child_grid` danach nicht mehr (`grep child_grid` im Mod: keine Treffer). Im Snapshot ist er dabei (`Grid.gml:1266-1365`).
- **Bauen:**
  1. Für Möbel mit `child_grid` eine Signatur je Möbel (Anzahl und Ids der Kind-Objekte) beim selben Scan wie Punkt 2.
  2. Ereignis `csub` mit `loc`, Möbel-Zelle, Kind-Liste. Anwenden über die Lade-Funktion des Spiels für Kind-Gitter (Kandidat: `load_objects` mit `sub_grid_blob`, wie `fspawn`).
  3. Aufnehmen vom Tisch: nur entfernen, nie droppen (Doppel-Effekt-Regel).
- **Aufwand:** 5–7 h.
- **Risiko:** mittel bis hoch. Kind-Gitter sind verschachtelt (`furniture_collect_children_with_depth`, `Pick.gml:542-554`), der Anwender muss die Tiefe ehren.
- **Unbelegt:** ob `fspawn` beim Möbelstück schon den *aktuellen* Kind-Inhalt mitträgt (`create_grid_object_serialization_data`). Das entscheidet, ob nur das Nachlegen fehlt oder auch das Setzen eines bestückten Tisches.

### 4. Tapete und Boden erscheinen im Raum nicht sofort — **erste Welle, klein**

- **Was ihr seht:** Ihr steht beide im Wohnzimmer. Einer legt neue Tapete. Beim anderen ändert sie sich erst nach Verlassen und Betreten.
- **Heute:** `mp_prog_on_home` tauscht nur die Datenstruktur (`MpProgress.gml:762-763`, Kommentar „new looks show on the next room entry“). Das Spiel setzt sie im Raum-Aufbau (`Decor.gml:178-179`).
- **Bauen:** Wenn der Empfänger in einem Haus-Raum steht und sich dessen Eintrag geändert hat, einmal `DECOR.apply_wallpaper(w.wallpaper, w.door_mold_sprite, false, w.infusion)` und `DECOR.apply_flooring(f.flooring, false, f.infusion)` aufrufen. **`return_*` bleibt `false`**, sonst fällt die alte Tapete als Gegenstand (`Decor.gml:212-232`) ein zweites Mal beim Partner. Das ist derselbe Aufruf wie im Raum-Aufbau (`Decor.gml:178-179`).
- **Aufwand:** 1,5–2 h.
- **Risiko:** niedrig bis mittel. `apply_*` arbeitet auf `CURRENT_LOCATION_ID` (`Decor.gml:212-214`), darum nur für den **aktuellen** Raum aufrufen und nie für andere. Antwortet `tset == undefined`, bleibt alles wie heute.
- **Unbelegt:** ob `apply_wallpaper` mitten im Spiel (nicht im Raum-Aufbau) sauber zeichnet. Im Lab prüfen.

### 5. Hinweis, wenn der Partner das Haus ändert — **erste Welle, klein**

- **Was ihr seht:** Beim Ausbau (Haus, Stock, Farm-Erweiterung, Stil) erscheint beim anderen ein Hinweis, z. B. „{Name} upgraded the house.“ Der neue Anbau ist beim nächsten Betreten da.
- **Heute:** kein Hinweis. Steht der andere gerade im Haus, ändern sich die Wege-Flags sofort (`Decor.gml:349-375`), die Wand-Ebenen erst beim nächsten Betreten (`Decor.gml:165-171`). Er läuft kurz mit alten Wänden, die Flags sind neu.
- **Bauen:** In `mp_prog_on_home` die Änderung zu vorher vergleichen und genau eine Meldung wählen (`MpLocale`, `create_notification`). Kein Teleport, kein erzwungenes Neuladen des Raums.
- **Aufwand:** 1 h (zusammen mit Punkt 1).
- **Risiko:** niedrig.
- **Unbelegt:** ob eine Figur in der neuen Zone eingeklemmt sein kann. Annahme: nein, weil die Flags nur Fläche öffnen (Zeile `Decor.gml:351-362`), nie schließen. Beim Wechsel zurück auf `Small` (Debug) nicht getestet.

### 6. „Eigenes Haus“ / eigenes Zimmer — nur als Bett

- **Was ihr seht:** Ihr schlaft in verschiedenen Betten, jeder in seinem Flügel. Wer aufwacht, wacht dort auf, wo er zuletzt geschlafen hat.
- **Heute:** `ARI.last_bed_used` ist je Spieler (`REF SaveGame.gml:191`, `LoadGame.gml:81`, benutzt `AriUtils.gml:290-296`). Das ist schon „mein Bett“. Doppelbett und Abbrechen regelt `feat/bed` (`Mod/MpDay.gml:166-219`).
- **Bauen:** Nichts im Mod. Zwei Betten stellen, im Ost- und Westflügel, die es erst nach `LargeWest` / `LargeWestEast` gibt (`player_home.toml`), oder zwei in einem Raum.
- **Aufwand:** 0 h (nur nach `feat/bed` im Lab prüfen, dass jeder in seinem Bett aufwacht).
- **Risiko:** niedrig.
- **Unbelegt:** Heirat (Spouse) und Bett-Zuweisung. Siehe Abhängigkeiten.

### 7. Baupläne für Brücke und Treppe gehen nur an den Käufer — **zweite Welle**

- **Was ihr seht:** Einer kauft die Farm-Erweiterung oder den Stock. Er bekommt die Bauplan-Rolle für „Farm Bridge“ oder „Stairs“. Der andere kann die Teile nicht bauen.
- **Heute:** `obj_ryis_store.gml:332-339` wirft die Rolle nur dem Spieler zu, der den Shop schließt, und nur wenn er das Rezept noch nicht hat (`ari_has_recipe_anywhere`). Im Mod keine Rezept-Synchronisation (`grep -i recipe` in `MpProgress.gml` nur ein Kommentar, Zeile 381).
- **Bauen:** Beim Anwenden von `p_hm` (`fx` oder `uf` neu wahr) dem Partner **einmal** die Rolle (`LiveItem(CraftingScroll, FarmBridge/Stairs)`) in den Rucksack legen, wenn er das Rezept nicht hat. Nicht als Poof, sondern ruhig, mit Hinweis.
- **Aufwand:** 1,5–2 h.
- **Risiko:** niedrig bis mittel (Doppel-Effekt: jeder hat dann eine Rolle, das ist Absicht, aber Spieler-Rezepte dürfen nicht doppelt gelernt werden).
- **Unbelegt:** ob es eine Funktion gibt, die ein Rezept direkt lernt (ohne Rolle). Rucksack voll: Verhalten offen.

---

## Doppelt gezählt? (beide Spiele führen denselben Spielcode aus)

| Wirkung | Käufer | Partner (nur Ereignis) | Ergebnis |
|---|---|---|---|
| Ausbau / Stock: Material | wird aus dem Käufer-Rucksack entfernt (`obj_ryis_store.gml:122-123`) | nichts | einmal |
| Ausbau: Wege-Flags | `apply_house_upgrade` (`:114`) | `apply_house_upgrade` nur bei `hu` größer als lokal (`MpProgress.gml:757`), Flags setzen ist idempotent | einmal wirksam |
| Gold | `modify_gold` beim Käufer, geht über den vorhandenen Gold-Weg | nichts | einmal (gleiches Muster wie sonstige Käufe) |
| Hausstil | Gold abbuchen (`obj_ryis_store.gml:240`) | nur `DECOR.variant` setzen | einmal. Kaufen beide gleichzeitig: beide zahlen, der Letzte gewinnt. Selten, wird hingenommen. |
| Tapete / Boden | alte Tapete fällt als Gegenstand (`Decor.gml:220-232`) | nur Daten tauschen. **`apply_*` mit `false`** | einmal |
| Möbel aufnehmen | Item kommt zum Aufnehmer (`Pick.gml`) | `gone` löscht ohne Drop (`MpMutations.gml:572-573`) | einmal |
| Teppich / Tisch-Inhalt aufnehmen | wie Möbel | `rgone` / `csub` nur entfernen | einmal |
| Bauplan-Rolle | Käufer (`obj_ryis_store.gml:332-339`) | Punkt 7: eine Rolle, nur wenn Rezept fehlt | absichtlich zweimal, je ein Spieler |

---

## Was nicht geht, und warum

- **Zweites Farmhaus oder zweites Innenhaus:** Orte sind im Spiel eine feste Aufzählung (`LocationId`), aus `fiddle/locations.toml` erzeugt (`REF etc/magic_enums.meta.toml:164,207`), jeder Ort hängt an einem Raum aus einer TMX-Datei. Ein neuer Ort verschiebt die Nummern aller Orte danach, und Spielstände nennen Orte beim Namen (`last_bed_used`, `SaveGame.gml:191`). Ein Spielstand mit einem Ort, den das Spiel ohne Mod nicht kennt, kann beim Laden ohne Mod abstürzen. Dazu bräuchte die Farm eine neue Tür im Farm-TMX. Ob MOMI TMX oder `locations.toml` überhaupt ersetzen kann, ist **unbelegt**, und es gilt ohnehin: kein Risiko für Spielstände.
- **Anderes Gebäude als Zuhause von ihr:** Haus-Räume sind an `building = "player_home"` gebunden (`Location.gml:152`). Betten, Ausbau und Tapete prüfen das. Ein anderes Gebäude bekäme nichts davon.
- **Auswahl „own / shared“ im Co-op-Reiter:** ohne eigenes Haus gäbe es nichts zu wählen. Eine Zeile ohne Wirkung wäre eine Lüge in der Oberfläche.
- **Ausbau und Stock je Spieler getrennt:** `DECOR` ist eine einzige globale Struktur (`Decor.gml:49`), nicht pro Spieler.

---

## Textvorschläge (alle in `eng.toml` über `MpLocale`)

| Schlüssel | Text |
|---|---|
| `mp_house_upgraded` | `{name} upgraded the house.` |
| `mp_house_upper` | `{name} built the upper floor.` |
| `mp_house_look` | `{name} gave the house a new look.` |
| `mp_farm_expanded` | `{name} expanded the farm.` |
| `mp_recipe_gift` | `{name}'s expansion gave you a new recipe scroll.` |

Ein Hinweis je Änderung, kurz, ohne Ausrufezeichen. Fallback ohne Namen: „Your partner“.

---

## Tests (Plan, nichts gelaufen)

1. Zwei Instanzen, beide im Wohnzimmer: A kauft Stil, B sieht nach Betreten den Stil. Nach Morgen immer noch.
2. A legt Teppich im Westflügel, B steht im Wohnzimmer: nach Betreten des Westflügels liegt der Teppich. A nimmt ihn auf, B sieht ihn verschwinden, **ein** Item bei A, keins am Boden bei B.
3. Kein Echo: B stellt danach einen Stuhl, der Teppich bleibt.
4. Tapete im selben Raum: wechselt sofort bei B, **kein** zusätzliches Item.
5. Ausbau durch A: Gold einmal weniger, Material nur bei A, B hat Flags und Hinweis.
6. Solo-Lauf ohne Partner: nichts davon feuert (`mp_is_host`/Rolle aus).
7. Spielstand von A nach dem Spiel ohne Mod laden: lädt.

Die Lab-Tests gehören in `tests/lab/TESTS.md` (Abschnitt Haus/Deko, heute nur als Zeile geführt).

---

## Reihenfolge

1. **Welle 1 (6–8 h):** Punkt 1 + 5 (zusammen, 2–2,5 h), Punkt 4 (2 h), Punkt 2 (3–4 h).
2. **Welle 2 (7–9 h):** Punkt 3, Punkt 7.
3. **Kein Bau:** Punkt 6 (nur prüfen nach `feat/bed`).

## Offene Fragen

- Soll der Partner die Bauplan-Rolle (Punkt 7) als **Gegenstand** bekommen oder sollen wir das Rezept direkt freischalten, falls das Spiel das hergibt? Gegenstand ist sicherer, direkt ist schöner.
- Heirat: soll der Ehepartner-NPC ein Bett im Haus bekommen? Das hängt mit `feat/marry` zusammen und mit Punkt 6.

## Übersprungen / Risiken

Übersprungen: zweites Haus, Co-op-Zeile „own / shared“, Möbel-Zustände (Schalter), neue Spielstand-Dateien. Risiken: Teppich- und Kind-Gitter-Schreibfunktionen und `apply_wallpaper` mitten im Spiel sind nur gelesen, nicht erprobt (alles im Lab prüfen, Spielcode-Namen beim Bauen ablesen); Ob MOMI Orte oder Räume hinzufügen kann, ist nicht geprüft.
