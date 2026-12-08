# Plan: Co-op als Eintrag im Hauptmenue

Stand 06.12.2026, Zweig `feat/titlecoop` (Basis release/5.2-beta3 plus Co-op-Reiter ohne Advanced-Schalter, Live-Version 5.2.0-beta3.1).
Nur Entwurf, es ist noch kein Code geaendert. Alle Spielverweise beziehen sich auf `build-25915137/assets/gml/scripts/UI/Anchor/`, MMAPI auf `momi-0.18.0/assets/gml/scripts/mmapi/`.

Auftrag: Co-op soll sich anfuehlen, als gehoere es zum Spiel, nicht wie eine Einstellungsseite.
Ablauf: Titel, Button "Co-op", Auswahl "Open my farm" oder "Join a farm", Warteseite, dann "Continue", "New Game" oder "Load Game", dann im Spiel.

## 0. Wichtigste Erkenntnis vorweg

**Der Mod-Takt laeuft im Titelraum nicht.** `deulo_multiplayer_frame` (MpBoot.gml) und der MMAPI-Installationslauf samt Debug-Agent haengen nur an `Game` begin_step (mmapi_events.gml:29; Kommentar in MpMenu.gml).
Die Annahme "der Takt laeuft auch im Titel" im Auftrag und in `PLAN-NATIVE.md:238-247` stimmt nicht und ist zu berichtigen.
Folge: Alles auf dem Titel muss an Anchor-Knoten haengen (think-Callback, Chain-Links) oder im `ui.menu_opened`-Hook sitzen. Es gibt keinen "Frame", in den man den Ablauf legen koennte.
Auch `deulo_mp_status_refresh` (Relay-Status lesen) wird auf dem Titel nicht von selbst aufgerufen. Der Wartebildschirm muss es selbst anstossen (Abschnitt 4).

## 1. Button zur Laufzeit ins Titelmenue einfuegen

### 1.1 Wann

- Hook `ui.menu_opened` (Kontext `{kind, menu}`). Der Mod hat ihn schon: `deulo_mp_on_menu_opened` in MpMenu.gml:721, Titelzweig ganz oben (setzt die Rolle beim Eintreffen auf "off"). Dort haengen wir ein.
- Beim Spielstart laeuft `TitleMenu.start()` (TitleMenu.gml:69) eine Chain: Logos nur beim ersten Start ausserhalb von Debug, dann `setup_background`, dann `setup_main_screen` (:172, Zeile 83 haengt es als `LinkId.Function` an). `setup_main_screen` wird spaet aus `self` gelesen. Es laesst sich also ersetzen: `menu.setup_main_screen = method(menu, ...)`.
- `button_root` wird erst in `setup_main_screen` angelegt (:350). Zwei Faelle:
  1. `button_root` existiert schon (Rueckkehr aus dem Spiel, Rueckkehr aus Load/Settings): sofort einfuegen.
  2. `button_root` existiert noch nicht (frischer Start): `setup_main_screen` umhuellen, das Original aufrufen, danach einen eigenen Link ans Ende der Chain haengen. Der Link darf erst laufen, wenn `allow_skipping = false` gesetzt ist (:420), also wenn die Einblendung fertig ist.
- Grund fuer das Warten: Die Einblend-Links backen `button_position` fest ein (:302, :327-341). Verschiebt man untere Buttons vorher, springen sie beim Einblenden zurueck.

### 1.2 Wohin

- Reihenfolge heute (vanilla, nach Vorhandensein der Spielstaende): Continue, New Game, Load Game (nur wenn Spielstaende da), Settings, Credits, Exit.
- Neu: **Co-op direkt nach Load Game**, ohne Spielstaende direkt nach New Game. Continue (y=340) und New Game (y=402) behalten ihre Koordinaten, `tools/lab.sh` bleibt dafuer gueltig.
- Settings, Credits, Exit rutschen um eine Buttonhoehe plus 6 px nach unten (`button.get_height() + 6`, :341), ca. 62 px bei 1080p. Das geschieht ueber eine eigene Ease (BackOut wie die Vanilla-Buttons, damit es nicht ruckelt) oder, einfacher, ein direktes `set_y`, weil nach der Einblendung nichts mehr animiert.
- `button_root.set_height(total_height)` (:411) und `update_width` neu rechnen und Co-op-Button wie die anderen mit `ANCHOR.nine_slice(self.button_root)` bauen (:299). Die Rezeptur wird nicht erfunden, sondern aus :299-341 uebernommen (ein Klon der Zeilen, mit unserem Text und Callback).
- Beschriftung: Schluessel `misc_local/mp_title_coop`, Text "Co-op". Der Mod hat dafuer den `local.missing`-Filter (neue Schluessel `misc_local/mp_*`), Text steht in `mod/fiddle/deulo_multiplayer_locale/eng.toml`.

### 1.3 Pilot (Tastatur und Gamepad)

- Pilot hat kein Einfuegen. Weg: `pilot.reset()`, dann alle Buttons in neuer Reihenfolge mit `add_to_pilot` (Node.gml:496) wieder eintragen und die vorherige Auswahl per `try_force_select` wiederherstellen.
- Die Pilot-Reihenfolge muss der sichtbaren Reihenfolge entsprechen, sonst springt der Fokus am Controller unerwartet. Das ist der Hauptpunkt fuer die Abnahme per Gamepad.

### 1.4 `refresh_expansion` und Sprachwechsel

- `refresh_expansion` aendert nur die GUI-Groesse (SettingsMenu.gml:478-480). Knoten sind relativ ausgerichtet, die Vanilla-Buttons passen sich an. Unser Button bekommt dieselbe Ausrichtung, also keine Sonderbehandlung. **Unbelegt**, ob die festen y-Werte der verschobenen Buttons dabei neu gerechnet werden. Test: GUI-Groesse in Settings aendern und zurueck zum Titel.
- Sprachwechsel (SettingsMenu.gml:1149-1151) ruft `language_refresh()` (Anchor.gml). Das loest alle Knoten mit Schluessel neu auf. Mit `set_key("misc_local/mp_title_coop")` (Node.gml:1007) wird unser Button mit aufgefrischt. Weil das Titelmenue beim Wechsel nicht offen ist (Settings sind ein eigenes Menue), reicht der Aufbau beim naechsten Oeffnen.
- Der Hook feuert bei jedem erneuten Oeffnen des Titels. Vor dem Einfuegen pruefen, ob unser Knoten schon da ist (Marker am Knoten), sonst entstehen doppelte Buttons.

## 2. Ablauf mit den Spiel-Popups

Zustandsautomat `_rt.tflow` mit den Zustaenden `idle`, `pick`, `ask`, `waiting`, `choose`, `go`, `load`. Getaktet wird vom think-Callback des Co-op-Buttons (`node.event_callbacks.think`, Anchor.gml:628-631), nicht vom Mod-Takt (Abschnitt 0). Der Knoten lebt, solange der Titel offen ist. Beim Verlassen des Titels setzt `deulo_mp_on_menu_opened` bzw. der Spielstart den Zustand auf `idle`.

### Stufe 0: Auswahl

- `create_options_popup` (anchor_utils.gml:467, gibt das Popup zurueck, `columns=1`), so wie SettingsMenu.gml:308-318 und wie der Rollen-Waehler in `deulo_mp_pick_role` (MpMenu.gml:221).
- Titel: "Co-op". Optionen: "Open my farm" (Host), "Join a farm" (Gast), "Back".
- Nach der Wahl: `deulo_mp_set_role("host"|"join")`. Das ist auf dem Titel gefahrlos (kein harter Speichervorgang ohne `obj_ari`).

### Stufe 1: Angaben fuer "Join" (nur wenn Eintraege fehlen)

- Adresse und Einladungscode kommen aus den gespeicherten Co-op-Einstellungen. Fehlt etwas, fragt `text_input_popup` (anchor_utils.gml:758) mit dem Text aus dem Spiel, vorbelegt mit dem Gespeicherten.
- Einschraenkung: `text_input_popup` laesst sich nicht abbrechen, jedes Schliessen mit nicht leerem Text geht weiter. Darum keine "Zurueck"-Erwartung in dieser Stufe, ein leerer Text wird als Abbruch behandelt (Rolle zurueck auf "off").
- Host braucht diese Stufe nicht. **Offene Frage**: ob ein Host ohne Einladungscode ueberhaupt starten darf (siehe Risiken).

### Stufe 2: Warteseite

- `popup_creator` mit `body_text`, `body` und `refresh_backplate_height` (wie der bestehende `mp_presence_popup` in MpPresence.gml), ein Button "Back".
- Der Text wird alle paar Frames aus dem Relay-Status neu gesetzt:
  - Host, Status `listening` (kein Partner): "Waiting for your partner..."
  - Gast, Status `connecting`: "Looking for the farm..."
  - Host, `connected`: "{} joined." (mit Partnername, siehe unten)
  - Gast, `connected`: "Connected to {}'s farm."
  - `error`: die `detail`-Zeile des Relays, darunter nur "Back".
- Datenquelle: `mp_status.json` (Relay schreibt state idle/connecting/listening/connected/error, peers, detail, hb). `deulo_mp_status_refresh` (MpMenu.gml:443) liest es schon; wir ergaenzen minimal, dass die Rohwerte (state, peers, detail) im `_rt` liegen bleiben, damit der Titelzweig nicht noch einmal parst. Aufgerufen wird es vom think-Callback, mit demselben Intervall wie im Spiel.
- **Partnername**: das Relay liefert keinen. Der Name kommt im Spiel aus `mp_partner` (`mp_tick`). Auf dem Titel gibt es also nur den Ersatz "your partner" ("Your partner joined." / "Connected to your partner's farm."). Ehrlich so festhalten, nicht erfinden.
- Zurueck: Rolle auf "off" (`deulo_mp_set_role("off")`), Relay-Steuerdatei auf idle (`deulo_mp_write_control`), Zustand `idle`.
- Abbruch ohne Button (B-Taste, Escape, Klick daneben): am Popup `close_requested` pruefen. Ist es gesetzt und `phase != "go"`, gilt es als "Back".

### Stufe 3: Wahl, wenn bereit

- `MultipleChoicePopup(...).option(label, cb, args)` (anchor_utils.gml:1696) mit der Frage "Your partner joined." bzw. "Connected to the farm.".
- Optionen, nur wenn vorhanden: "Continue" (beim Host nur mit mindestens einem Co-op-host-Stand, siehe unten; bei der Joinerin gibt es keine Auswahl), "New Game", "Load Game" (nur bei mehr als einem Spielstand), "Back".
- Reihenfolge und Beschriftung wie im Titel, damit nichts Neues gelernt werden muss.

## 3. Continue, New Game, Load wie die Spiel-Buttons ausloesen

- Kein Spiellogik-Nachbau. Die Callback-Funktionen des Spiels bleiben unangetastet.
- `ANCHOR.tap_node(node)` (Anchor.gml) ist das programmatische Aequivalent eines Klicks. Die Vanilla-Buttons findet man ueber `node.text_label.get_local_key()`: `misc_local/continue`, `misc_local/new_game`, `misc_local/load_game`. Suche einmal beim Einfuegen, Ergebnis im `_rt` ablegen (nicht auf Namen oder Position verlassen).
- Zustand `go` setzen, bevor `tap_node` laeuft. Grund: `PopupMenu.on_close` und `close_callback` laufen synchron innerhalb von `close()`, vor dem Button-Callback. Ohne `go` wuerde unser eigener Abbruchzweig die Rolle zurueck auf "off" setzen.
- Continue: Das Spiel laedt den letzten Spielstand (`enter_game(LoadState.Load(...))`, TitleMenu.gml:362/510-529). Ob `patch_save` scheitert, erkennt man an `!LOAD_SEQUENCE.is_active()` nach dem Tap. Dann Rolle zuruecksetzen und die Wahl erneut zeigen.
- New Game: oeffnet die Charaktererstellung (:386, `LoadState.New`). Rolle bleibt wie gewaehlt. **Unbelegt und ungetestet** laut `PLAN-INTRO-COOP.md:128` ("Rolle auf dem Titel waehlen, dann New Game").
- Load Game: oeffnet `LoadMenu` (LoadMenu.gml:48 ruft `title_menu.enter_game`). Zurueck aus Load erkennen wir daran, dass `menu_target == Menu.Title` und `top_menu == undefined`. Dann Rolle weiter behalten und die Wahl erneut zeigen (Warteseite ist ja weiter aktiv) oder die Wahl schliessen, beides ist denkbar. Vorschlag: Wahl erneut oeffnen, weil die Verbindung steht.

## 4. Was mit der Rolle passiert

| Weg | Rolle |
|---|---|
| Title kommt auf (Hook) | "off" (bleibt wie heute) |
| Stufe 0 gewaehlt | "host" oder "join" |
| Back / Abbruch irgendwo | "off", Relay auf idle |
| Continue | bleibt; `deulo_mp_modsave_load` laesst die auf dem Titel gewaehlte Rolle gewinnen (MpMenu.gml:247) |
| New Game | bleibt; neuer Spielstand startet in der Rolle |
| Load Game | bleibt; gleiche Regel wie Continue |
| Fehlgeschlagener Start | "off" |

Hinweis: `deulo_mp_set_role` auf dem Titel ist unkritisch, weil ohne `obj_ari` kein harter Speichervorgang ausgeloest wird (MpMenu.gml:183). Die Regel "Titel gewinnt" gilt nur fuer diesen Weg. Wird der Titel nicht benutzt, gilt die gespeicherte Rolle wie heute.

## 5. Text fuer die Oberflaeche (Englisch, wie das Spiel)

Neue Schluessel unter `misc_local/mp_*`:

| Schluessel | Text |
|---|---|
| `mp_title_coop` | Co-op |
| `mp_title_host` | Open my farm |
| `mp_title_join` | Join a farm |
| `mp_title_wait_host` | Waiting for your partner... |
| `mp_title_wait_join` | Looking for the farm... |
| `mp_title_joined` | {} joined. |
| `mp_title_connected` | Connected to {}'s farm. |
| `mp_title_partner` | your partner |
| `mp_title_error` | Could not connect. {} |
| `mp_title_back` | Back |

"Continue", "New Game", "Load Game" nehmen die Spielschluessel (`misc_local/continue` usw.), nicht neu uebersetzen.
Kurze Verben, keine Fachwoerter (kein "relay", kein "host/guest" in der Oberflaeche), Fehlertext sagt was los ist und was zu tun ist (Adresse pruefen, Partner muss zuerst oeffnen).
Nur Schrift, Palette, Sounds und Bausteine des Spiels. Keine eigenen Farben oder Grafiken.

## 6. Risiken

1. **Zeitpunkt von `ui.menu_opened`** ist nicht belegt: Feuert er vor oder nach `setup_main_screen`? Die Doppellogik in 1.1 deckt beides ab, muss aber im Labor ueberprueft werden (nach dem Umbau, nicht jetzt).
2. **Titelanimationen und Logos**: nur Einfuegen nach `allow_skipping = false`, sonst Sprung beim Einblenden. NPC-Studio- und FMOD-Logos laufen nur beim ersten Start ausserhalb von Debug. Der Button darf erst nach den Logos erscheinen. Ein Tastendruck beim Ueberspringen darf nicht in unseren Zustandsautomaten rutschen.
3. **Controller-Fokus**: Pilot neu aufbauen, Auswahl wiederherstellen. Nach dem Schliessen eines Popups muss der Fokus auf dem Co-op-Button landen, nicht auf Continue. Mit Gamepad testen.
4. **Rollenregel auf dem Titel**: siehe Abschnitt 4. Offen bleibt, was passiert, wenn man auf dem Titel "Host" waehlt, dann Continue auf einen Spielstand mit gespeicherter Rolle "join". Plan: die Titelwahl gewinnt (wie `deulo_mp_modsave_load` heute). Test noetig.
5. **Kein Partnername auf dem Titel** (nur "your partner"), siehe Stufe 2.
6. **Partner geht nach der Wahlseite**: nicht erkannt, solange die Wahl offen ist. Option: Status weiter lesen und bei `connected -> listening` auf die Warteseite zurueck. Nicht Teil der ersten Fassung, als Risiko vermerkt.
7. **Popup-Reihenfolge**: `ANCHOR.popup_is_open()` statt `get_menu(Menu.Popup)` verwenden (letzteres loest unter `DEBUG_ASSERTIONS` eine Pruefung aus).
8. **`text_input_popup` nicht abbrechbar** (Stufe 1). Leerer Text gilt als Abbruch.
9. **Relay muss laufen**. Ohne laufenden Dienst bleibt der Status auf `idle`. Dann nach kurzer Frist die Fehlerzeile zeigen, nicht ewig "Waiting...".
10. **Host ohne Einladungscode**: offene Frage fuer die Umsetzung, siehe Stufe 1.
11. **Reflow nach der Intro-Kaskade**: wenn das Spiel nach dem Einblenden noch einmal die Buttons neu setzt (z. B. nach `refresh_expansion`), muss unser Button mit. Test: GUI-Groesse aendern, Titel neu oeffnen.
12. **Kollision mit anderen Mods**, die ebenfalls Buttons einfuegen. Reihenfolge ueber den Marker am Knoten absichern.

## 7. `tools/lab.sh` anpassen

- `continue` = 960,340 und `newgame` = 960,402 (lab.sh:90-91) bleiben, weil Co-op **unter** Load Game liegt und Continue/New Game nicht verschiebt.
- Settings, Credits und Exit verschieben sich um etwa 62 px. Kein Labor-Skript klickt sie heute (`lab-up.sh:11`, `tests/lab/TESTS.md` benutzen nur `continue` und `newgame`). Nichts zu aendern.
- Neu: `lab.sh coop` (Klick auf den Co-op-Button, y wird nach dem Umbau mit `lab.sh shot` bestimmt) und ein Debug-Agent-Eintrag, der die Rolle auf dem Titel setzt (`mp_lab_role` existiert schon). Der Ablauf Co-op, Host, Continue laesst sich auch ohne Klicks pruefen, wenn man `AUTO_START` (Setup.gml:411) nutzt.
- Nach dem Umbau Pflicht: einmal `lab.sh shot` auf dem Titel mit und ohne Spielstaende, Koordinaten ins MODLOG (Klickkarte) eintragen.
- Anmerkung: Der Debug-Agent laeuft auf dem Titel nicht (Abschnitt 0). `lab.sh role` geht nur im Spiel. Fuer den Titel bleibt Klicken.

## 8. Umsetzungsschritte und Aufwand

1. Button einfuegen, Verschieben, Pilot neu aufbauen, Hook fuer beide Zeitpunkte. Nur Anzeige, Klick macht nichts. (ca. 3 Stunden, davon die Haelfte Labor)
2. Stufe 0 und Rollenregel, Back. (ca. 1 Stunde)
3. Warteseite mit Statusanzeige und `deulo_mp_status_refresh`-Ergaenzung. (ca. 2 Stunden)
4. Wahlseite und die drei `tap_node`-Wege, Fehlerpfade. (ca. 2 Stunden)
5. Stufe 1 (Eingabe fuer fehlende Angaben). (ca. 1 Stunde)
6. Locale-Texte, `lab.sh`, MODLOG, ANLEITUNG (`ANLEITUNG.md:121-123`) und `PLAN-NATIVE.md:238-247` berichtigen. (ca. 1 Stunde)

Zusammen etwa ein Arbeitstag, davon der groesste Teil Labor, weil die Titelzeitpunkte nur im laufenden Spiel pruefbar sind.
Nach jedem Schritt `tools/gmlcheck.sh <worktree>` (Pruefung inklusive gmlcalls: nur Funktionen, die Spiel oder MMAPI kennen; `current_time()` mit Klammern).

## 9. Tests (Labor, spaeter)

1. Frischer Start mit Logos: Button erscheint erst nach der Einblendung, Continue und New Game unveraendert klickbar.
2. Rueckkehr aus dem Spiel (`execute_return_to_menu`): Button ist da, genau einmal.
3. Mit und ohne Spielstaende: Position (nach Load Game bzw. nach New Game), Continue/New Game ohne Verschiebung.
4. Gamepad: Fokusreihenfolge gleich der Sichtreihenfolge, B schliesst die Popups, Fokus kehrt zurueck.
5. Host: Waiting, Partner kommt, Wahl, Continue. Gast: Looking, Connected, Wahl, Continue.
6. Gast mit fehlender Adresse oder Code: Eingabefenster, vorbelegt, leerer Text bricht ab.
7. Back in jeder Stufe: Rolle "off", Relay idle, kein Dateirest in `mp_control.json`.
8. New Game mit gewaehlter Rolle (derzeit unbelegt) und Load Game mit Zurueck.
9. Sprache wechseln und GUI-Groesse aendern, danach Titel erneut oeffnen.
10. Relay nicht gestartet: Fehlerzeile nach Frist.

## 10. Bewusst nicht Teil dieser Fassung

- Partnername auf dem Titel (Relay liefert keinen), Erkennung "Partner weg nach der Wahl", eigene Grafik oder Animation, Entfernen des Settings-Reiters (bleibt fuer Feineinstellungen), Umbau des Pilots der Vanilla-Buttons ueber das Noetige hinaus.

## Umsetzung (06.12.2026)

Gebaut in `mod/gml/MpTitle.gml`, abweichend vom Entwurf in zwei Punkten:
- Kein Umhuellen von `setup_main_screen`. Der Hook `ui.menu_opened` legt nur einen Beobachter-Knoten unter die Titel-Leinwand (think-Callback). Der wartet, bis `button_root` da ist und `allow_skipping` false ist, und fuegt den Knopf dann einmal ein. Das deckt beide moegliche Hook-Zeitpunkte ab.
- Der Knopf steht auf dem Platz von "Settings"; Settings, Credits und Exit ruecken einen Knopf nach unten. Continue und New Game behalten ihre Koordinaten. Er wird per `array_insert` in `pilot.map` eingefuegt (eine Zeile je Knopf), nicht per Neuaufbau.
- Ablauf: Co-op -> Auswahl (Open my farm / Join a farm / Back) -> bei "Join" ohne gespeicherte Adresse bzw. Code Texteingabe des Spiels -> Warteseite (Popup, Text folgt dem Relay-Status, nur wenn dessen `role` zur Wahl passt) -> Auswahl Continue / New Game / Load Game (Load nur bei mehr als einem Spielstand) / Back -> `ANCHOR.tap_node` auf den echten Knopf.
- Back und Esc ueberall: Rolle zurueck auf Solo (`deulo_mp_set_role("off")`), sonst keine Wirkung.
- Host entscheidet (06.12.2026, Zweig feat/title-hostdecides): Nur der Host bekommt Continue / New Game / Load Game. Die Joinerin bleibt auf der Warteseite („Connected. Waiting for your partner to start the game...“) und startet selbst (Continue, ohne Spielstand New Game), sobald die Weltkopie des Hosts auf der Platte liegt (`mp_apply_world`). Grund: sein Spiel beantwortet eine Weltanfrage nur in seiner Welt (`MpWorld.gml`, `obj_ari` da), die fertige Kopie ist also das Signal „Host-Welt laeuft“; `mp_status.json` und `remote.json` sagen darauf nichts. Bis dahin fragt sie alle 27 s per Datei `mp_resync` nach (die Relay-Anfrage des Hosts wartet 20 s, danach 5 s Pause; eine fruehere Nachfrage wuerde dort warten und nach dem Start eine zweite Weltkopie ausloesen, Labor 8 L2). Das heilt auch „Joiner kommt vor dem Host-Spielstand, bekommt keine Welt“. Kein Relay-Wechsel; aeltere Relays reichen (`mp_resync` und die Weltanfrage gibt es seit dem Baseline-Stand). Scheitert ihr Start (Popup kaputter Spielstand), kommt die alte Auswahl zurueck.
- Spielstand-Marken und Farmname (06.12.2026, `mod/gml/MpSaves.gml`): Das Load-Menue haengt hinter den Namen „Co-op host“, „Co-op guest“ oder „Backup“ (Quelle: die MMAPI-Datei je Farm mit `role`/`adopted`, gemeinsame Regel `deulo_mp_save_adopted`; Sicherungen am `save_ident`). Im Co-op-Ablauf steht der Cursor des Hosts auf seiner neuesten Co-op-host-Zeile (keine Sortierung). Der Host schreibt `farm_name` in den Header der Weltkopie; die Joinerin sperrt das Farmnamen-Feld der Figurenwahl auf diesen Namen und uebernimmt ihn beim Anwenden (`mp_world_farm_name`: String, getrimmt, nicht leer, hoechstens 40 Zeichen). Ihr Start nimmt ihren neuesten Co-op-guest-Stand, sonst New Game statt Continue, damit ihr Solo-Stand nicht ueberschrieben wird.
- Continue wählt unter Co-op-host-Ständen (07.12.2026, Zweig feat/coop-continue-picker): In der Host-Auswahl steht „Continue“ nur, wenn ein Stand die Marke „Co-op host“ trägt. Ein Stand: `enter_game(LoadState.Load(...))` direkt. Mehrere: `Setup.load_menu_data` wird gegen eine gefilterte Liste getauscht (`deulo_mp_saves_filter_on`) und die Ladeliste des Spiels geöffnet (Zeilen, Cursor, Löschen wie im Spiel; „Back“ zurück zur Auswahl). Zurückgetauscht wird beim Verlassen der Liste, beim Abbruch und vor jeder neuen Auswahl (`deulo_mp_saves_filter_off`, Einträge gelöschter Dateien fallen weg). „Load Game“ zeigt alle Stände (so wird ein Solo-Hof zum ersten Mal Co-op). Hat der Host keinen Co-op-host-Stand und nur einen anderen Stand, bleibt „Load Game“ sichtbar.
- Offen (Review 06.12.2026): TC9c/e/f, TC9g und SG1-SG8 stehen im Labor aus; siehe TESTS.md.
- Offen (nur im Spiel pruefbar): Hook-Zeitpunkt, Knopf-Koordinate y=526, Tastatur-/Pad-Reihenfolge, Abbruch der Texteingabe, New Game mit gewaehlter Rolle. Siehe tests/lab/TESTS.md, TC1 bis TC8.
