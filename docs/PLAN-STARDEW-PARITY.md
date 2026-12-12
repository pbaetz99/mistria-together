# Plan: Koop wie in Stardew Valley (Lückenliste)

Stand 06.12.2026, Zweig `release/5.2-beta4` (live 5.2.0-beta3.3: Hotfix mit sechs Fixes aus der Review-Runde, siehe MODLOG.md auf `release/5.2-beta3`).
Ergänzt um die Aufgaben aus der Beta-4-Review-Runde (docs/PLAN-BETA4-REVIEW.md, Abschnitt 3).
Gelesen: MODLOG.md, docs/PLAN-NATIVE.md, relay/README.md, `mod/gml/*.gml` (Köpfe, Stichproben), die Zweige `feat/titlecoop`,
`feat/mapmarker`, `feat/steam-invite`, `feat/npcsync`, `feat/wedding-scene`, `feat/perf2` (Diff) und `feat/autoupdate`.
Aufwand ist geschätzt, nicht belegt: S unter 1 Tag, M 1 bis 3 Tage, L etwa 1 Woche, XL mehr. Wert gilt für zwei Spieler.

## Kurz gesagt (für euch beide)

Ziel: Es soll sich anfühlen wie Stardew im Koop: Titelmenü „Koop“, Freund einladen, ein gemeinsamer Hof, ein Beutel, gemeinsam schlafen,
gemeinsam Szenen sehen, die Dorfbewohner stehen für beide am selben Platz.

**Ehrlicher Stand:** Die Kernschleife ist gebaut. Im echten Spiel ist von 5.2 aber noch nichts gelaufen (nur Offline-Prüfung, siehe MODLOG.md),
und der Test auf zwei PCs mit Windows steht aus. Deshalb ist der erste Schritt kein neues Feature, sondern Testen.

**Empfehlung:** Erst alles Fertige zusammenführen und zu zweit ausprobieren, dann Festivals prüfen, dann die Dorfbewohner angleichen. Ihr merkt dann:

1. **Spiel starten, „Co-op“ im Titelmenü, fertig.** Kein Reiter im Journal, keine Technikzeilen (`feat/titlecoop`).
2. **Freund in Steam anklicken, „Einladen“.** Sie tritt über die Einladung bei, ohne Code (`feat/steam-invite`).
3. **Auf der Karte seht ihr, wo die andere ist** (`feat/mapmarker`).
4. **Die Dorfbewohner stehen und laufen bei beiden gleich.** Heute kann Elsie bei ihr woanders stehen als bei ihm. Das ist der größte Unterschied zu Stardew (`feat/npcsync`, nur Plan).
5. **Festivals gehen zu zweit.** Heute unbekannt, ob sie überhaupt sauber laufen.

**Was bewusst anders ist:** ein gemeinsamer Beutel, ein Haus für beide, Menüs pausieren beide, Story-Szenen gemeinsam (Abschnitt „Bewusst anders“).
**Was nicht geht:** ein zweites Farmhaus, Split-Screen, Kinder, die eingebaute Hochzeitsszene mit Spieler als Ehepartner (Abschnitt „Geht nicht“).

---

## Was schon wie Stardew ist (gebaut, offline geprüft, nicht im Spiel gelaufen)

| Stardew | Hier |
|---|---|
| Host-Welt, Gast tritt bei | Host-Spielstand ist der Hof; Weltkopie (etwa 2 MB) plus Ereignisse, Sofort-Sync für Tiere, Truhen, Tische, Heirat |
| Einladungscode, Wiederverbinden | Code; Rolle je Spielstand gemerkt; Ladebild beim Beitritt; Toasts bei Kommen und Gehen; Anzeige „Partner verbunden“ |
| Eigenes Inventar, Fertigkeiten, Post | je Spieler |
| Gemeinsame Truhen, Hausbau | Truhen in allen gespeicherten Orten, Dorfhaus-Truhen, Hausausbau und Einrichtung gleichen sich ab |
| Quests, Museum, Siegel, Tiere | geteilt (Spende der anderen leert den offenen Museumskorb). Questbelohnung: gibt einer ab, bekommen beide die Gegenstände (Ereignis `p_ql`); Gold und Ansehen bleiben einmal (gemeinsamer Beutel), Festival-Quests ausgenommen. Voller Beutel: der Rest fällt vor die Füße des Empfängers. Siehe MODLOG „feat/quest-loot“ |
| Tag endet, wenn alle im Bett sind | beide müssen schlafen, Doppelbett, gemeinsame Versandkiste |
| Name über dem Mitspieler, Kollision | gebaut (Name beim Zeigen, Spieler laufen nicht durcheinander) |
| Geschenke, Heirat unter Spielern | Geschenk, Kuss, Antrag, Bindung gebaut |
| Versionswarnung bei Mismatch, Absturzbericht | gebaut |

---

## A. Zusammenführen und glätten, damit es wie ein System wirkt

Reihenfolge ist Bau-Reihenfolge. Hier entsteht kein neues Feature, nur Integration.

### 1. Alles Gebaute im echten Spiel auf zwei PCs testen (auch Windows)
- **Was ihr seht:** Nichts Neues, aber ab dann ist jede weitere Zeile dieser Liste geprüft statt geraten.
- **Warum zuerst:** 5.2 lief nur offline (MODLOG.md, mehrere Einträge „Im Spiel ist nichts davon gelaufen“). Offen sind Namensschild, Tier-/Truhen-/Tischhaken, HUD-Anzeige, Windows (`TriggerUpdate`, `steam_api64.dll`).
- **Aufwand:** etwa ein Abend, Tests stehen in `tests/lab/TESTS.md`.
- **Risiko:** Das Labor war zuletzt belegt, weil ihr spielt. Der Test braucht ein freies Zeitfenster.

### 2. `feat/titlecoop` mergen (Co-op-Knopf im Titelmenü)
- **Stand:** 2 Commits, `MpTitle.gml` (292 Zeilen), Plan und Labortest dabei. Hängt an Anchor-Knoten, weil der Mod-Takt auf dem Titelbild nicht läuft.
- **Aufwand:** S (mergen, Konflikt wahrscheinlich nur in `MpMenu.gml` und `tests/lab/TESTS.md`, dann Labortest).
- **Wert:** hoch, es ist der erste Eindruck („Koop“ wie in Stardew).

### 3. `feat/mapmarker` mergen (Mitspieler auf der Karte)
- **Stand:** 2 Commits, `MpMap.gml` (121 Zeilen), eine Zeile in `MpMenu.gml`, Labortest dabei.
- **Aufwand:** S. **Wert:** mittel. Unbelegt: ob die Position im vom Spiel gewählten Hub zur Ortsangabe der anderen passt (Labortest).

### 4. `feat/steam-invite` mergen und gegen echtes Steam testen
- **Stand:** 3 Commits mit 24 Dateien, 2009 Zeilen: Plan, Relay (`SteamInvite*.cs`, Rich Presence, Einladungsruf), `MpInvite.gml`, Tests (`SteamInviteTests.cs`, 728 Zeilen). Gegen echtes Steam ist nichts gelaufen, die Tests nutzen einen Fake.
- **Aufwand:** M (mergen, dann Test mit zwei Steam-Konten; Plan: `docs/PLAN-STEAM-INVITE.md` auf dem Zweig).
- **Risiko:** Hängt an `steam_api64.dll` und an der Steam-Anmeldung des Relays mit der AppID des Spiels (MODLOG.md beta3, `docs/STEAM-TEST.md`). Der Code bleibt als Rückfall.
- **Wert:** hoch (kein Code tippen, wie „Freund einladen“ in Stardew).

### 5. `feat/perf2` fertigstellen
- **Stand:** Auf dem Zweig liegt kein Commit, nur ungespeicherte Änderungen im Arbeitsordner (`MpManager.gml`, `MpMutations.gml`, etwa 90 Zeilen). Inhalt nicht bewertet.
- **Aufwand:** S bis M (prüfen, committen, messen mit den `pf`-Werten).
- **Wert:** mittel, Ruckeln zerstört das „eingebaut“-Gefühl.

### 6. `feat/autoupdate`: Stand klären
- **Stand:** Der Zweig steht auf der Basis, ohne eigenen Commit und ohne Änderungen im Ordner. Es gibt keinen Code zu bewerten.
- **Offene Frage:** Soll ein Update von selbst über das Relay des Hosts kommen, oder reicht die Versionswarnung? Erst bei Bedarf bauen.
- **Aufwand:** unklar. **Wert:** mittel (Stardew braucht es nicht, Steam aktualisiert selbst).

### 7. Kleine Dinge, die beim Testen mit auffallen sollten
- Aus der Review-Runde vom 06.12.2026 (Details und Labor-Nachweis je Punkt in docs/PLAN-BETA4-REVIEW.md, Abschnitt 3B):
  - K1 Truhen-Slot-Vorbedingung (`cslot` pv) im Spiel verifizieren, beide Seiten ändern zugleich.
  - K2 First-sight-Marken des Hosts im Modsave persistieren (Host-Neustart, kein doppeltes Ereignis).
  - K3 Geschenk bleibt offen, bis der Empfänger bestätigt (Ack), auch über einen Reconnect.
  - K4 UDP-Reconnect mit richtigem Code ersetzt den alten Link sofort (kein `session_full` nach Joiner-Neustart).
  - K5 Relay-Backoff kürzer, solange `unreachable` (Joiner klickt zuerst, Host öffnet später).
  - K6 Hosten ohne Code als bewusste Wahl („open to anyone“) im Titel-Flow.
  - K7 Freundeswahl für 30 Namen: Blättern oder Suche (`feat/steam-invite`).
  - K8 Nicht-Farb-Hinweis auf dem Karten-Tab, falls die Tönung mit 0,5 Alpha unlesbar ist (`feat/mapmarker`).
  - K9 Labor-Helfer: kaputten Partnerzustand einschleusen, damit B12 und MM8 ohne Handarbeit laufen.
  - K10 Einladungs-Popup nach Abbruch wieder anbieten (`inv_seen` zurücksetzen).
  - K11 `NewInvitedClient` im Relay testbar machen.
  - K12 Backup beim Titel-Beitritt: Save im ersten Frame nach der Blende prüfen, Marker nur bei Erfolg.
- Läden: ob Bestand und Tagesangebote bei beiden gleich sind. Nicht geprüft, Aufwand S zum Prüfen.
- Minen: bleiben je Spieler (Entscheidung im MODLOG), Monster und Funde werden nicht gemeinsam erlebt. Prüfen, dass „sie in der Mine, er auf dem Hof“ ohne Fehler läuft (die frühere Absturzstelle `T2r.gml:54` ist umgangen, im Labor gesehen).
- Wetter und Tageswechsel: durch die Host-Uhr schon gleich, im Test mitprüfen.

---

## B. Fehlende Features, nach Wert durch Aufwand

### 8. Festivals zu zweit prüfen, dann beheben
- **Heute:** nur dokumentiert, nie im Labor (MODLOG: „Nicht im Labor: ... Festivals“). Festival-Logik läuft je Rechner nach Kalender; `MpDay.gml` beendet nur ihr Festival am Tagesende (`festival_end_day`), `MpIntro.gml` lässt Festival-Ergebnisse nicht neu erscheinen.
- **Was ihr seht, wenn es klappt:** Beide gehen aufs Fest, Wettbewerb und Ergebnis laufen für beide ab, wie in Stardew.
- **Vorgehen:** Erst Test (S): ein Festival zu zweit durchspielen. Dann entscheiden, ob etwas gebaut werden muss (L: Wettbewerbe, Wertung, Preise teilen, Start gemeinsam statt je Rechner).
- **Wert:** hoch, große Inhalte. **Risiko:** unbekannt bis zum Test.

### 9. Dorfbewohner bei beiden gleich (Host führt)
- **Heute:** Zeitplan und Ort der Bewohner sind je Rechner getrennt (`_zone`, `_routine`, `_location` sind im Mod bewusst persönlich), dazu Zufall und bildratenabhängiges Gehen. Darum steht jemand bei ihr woanders.
- **Stand:** `feat/npcsync` enthält nur `docs/PLAN-NPCSYNC.md` (304 Zeilen, drei Ebenen: Zeitplan S, Position P, Halt H). Es gibt keinen Code.
- **Aufwand:** XL, größter Gewinn für „fühlt sich wie Stardew an“.
- **Risiko:** hoch. Viel Zustand, T2-Zeitpläne hinter nativer Schnittstelle, Probe im Labor nötig (Plan, Abschnitt 9). Vorher Punkt 1 abschließen, sonst baut man auf ungetestetem Grund.
- **Teilstufe M:** nur die Position im gemeinsamen Raum (Ebene P), ohne den ganzen Zeitplan zu übernehmen.

### 10. Eigene Hochzeitsszene
- **Heute:** Bindung gebaut (Antrag, Annahme, Bund), die Zeremonie ist die kleine Variante (Abblenden, Musik, Kuss).
- **Stand:** `feat/wedding-scene`: Spike belegt, dass eine Mod-Szene (Eintrag, Skript, Dialogdatei) geladen werden kann. Plan: `docs/PLAN-WEDDING-SCENE.md` auf dem Zweig, etwa 25 bis 32 h Trauung, 10 bis 14 h Empfang (Plan-Schätzung).
- **Wert:** mittel. Die Bindung zählt, die Zeremonie ist schön, aber keine Voraussetzung.
- **Aufwand:** M bis L.

### 11. Chat und Emotes
- **Heute:** fehlt. Sprachchat läuft ohnehin außerhalb des Spiels.
- **Machbar:** Voreinstellungen per Hotkey („Komm her“, „Ich bin fertig“) als Toast. Ein freies Textfeld (`text_input_popup`) pausiert das Spiel beider und taugt nicht für Echtzeit. Emote-Symbole über dem Geist per Hotkey zeichnen (das Spiel hat kein Emote-System).
- **Aufwand:** M. **Wert:** niedrig bis mittel.

### 12. Spielerliste, Kick, Ping
- **Aufwand:** S. **Wert:** niedrig bei zwei Personen.

---

## Reihenfolge (Empfehlung)

1. Labor-Durchlauf Beta 4 (Checkliste in docs/PLAN-BETA4-REVIEW.md, Abschnitt 4), dann Testabend auf zwei PCs (Punkt 1), danach `titlecoop` und `mapmarker` mergen (2, 3). Hotfix 5.2.0-beta3.3 ist am 06.12.2026 ausgerollt.
2. Festivals im Test ansehen (8, nur S).
3. Steam-Einladung gegen echtes Steam (4).
4. `perf2` prüfen und committen (5).
5. NPC-Sync, erst Teilstufe Position, dann ganz (9).
6. Falls gewünscht: Hochzeitsszene (10), Chat/Emotes (11).

## Bewusst anders als Stardew

- **Ein gemeinsamer Beutel** statt getrennter Kassen (Entscheidung im MODLOG, Host maßgeblich).
- **Beide müssen schlafen**, damit der Tag endet.
- **Menüs pausieren beide wie solo.** Stardew lässt die Zeit im Menü laufen. Hier gilt die Entscheidung vom 05.12.2026 (PLAN-NATIVE.md); Preis: Wer im Inventar bleibt, stoppt die andere. Pause beim Fensterwechsel ist in der Sitzung aus.
- **Szenen sehen beide gemeinsam, die Story wartet auf beide** (`iadv`, `iskip`, `sgo`), statt privater Ereignisse je Spieler.
- **Herzen je Spielerin wie in Stardew (ab 5.5.8), der Beziehungsstatus bleibt aber gemeinsam.** Jede sammelt eigene Herzen durch Gespräch, Geschenk und Szenen-Herzpunkte. Ihre Herz-Szenen (`<npc>_<n>_hearts`) sieht sie allein. Die Werte liegen im eigenen Spielstand, auch bei der Joinerin. Gemeinsam bleiben `<npc>_status` (Dating, Verlobung, Ehe: ein Bewohner hat einen Partner je Welt, die Hochzeit läuft beim Host), Quest- und Story-Fakten sowie die übrigen gesehenen Szenen. Bei einer Partnerin mit 5.5.7 oder älter gilt das alte Verhalten mit gemeinsamen Herzen. Eine Joinerin mit Koop-Stand von vor 5.5.8 bekommt beim ersten Verbinden einmal die bisherigen gemeinsamen Herzen als Startwert (`hown` in der Mod-Datei je Spielstand).
- **Ein Haus für beide** statt einer Hütte je Gast.
- **Minen je Spieler.**
- **Verbindung nur über LAN, VPN (Tailscale/WireGuard) oder Steam und das Relay**, kein offener Server.

## Geht nicht (Engine-Grenzen) oder nicht empfohlen

- **Zweites Farmhaus oder eigene Hütte:** In der Engine ist kein zweiter Ort für das Haus möglich.
- **Netzwerk im Mod:** Mods haben keine Sockets, nur Dateien. Darum das externe Relay. Das Spiel kann das Relay nicht selbst starten.
- **Split-Screen:** ein Spiel je Prozess, praktisch nicht machbar. XL, Wert niedrig.
- **Kinder:** `Children.gml` hängt am NPC-Elternteil. Mit Spielerehepartner kaum machbar. XL, Wert niedrig.
- **Eingebaute Hochzeitsszene mit Spieler als Ehepartner:** Das Spiel bindet sie an NPC-Ehepartner; nur die eigene Szene (Punkt 10) ersetzt sie.
- **Einige GML-Funktionen fehlen** in dieser Engine (zum Beispiel `variable_struct_names_count`, `ds_grid_copy`); `tools/gmlcalls.py` prüft das.
- **Eigener Reiter im Journal, deutsche Spielsprache:** laut PLAN-NATIVE.md nicht möglich.
- **Kick/Bann, Spielerliste:** möglich, bei zwei Personen unnötig.

## Übersprungen und Risiken

- Nichts aus 5.2 lief im echten Spiel; Windows und echtes Steam sind ungeprüft.
- `perf2` nur als Diff-Größe gesehen, nicht bewertet; `autoupdate` hat keinen Code; `npcsync` ist ein Plan.
- Läden, Monster und Wettbewerbe der Festivals nicht geprüft; Aufwandszahlen sind Schätzungen.
