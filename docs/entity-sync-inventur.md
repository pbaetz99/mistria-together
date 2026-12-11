# Inventur: Tiere und Weltentitäten, was heute synchron ist (Stand 5.5.5, 11.12.2026)

Grundlage: Spielcode (`assets/gml`, entpackt aus `assets.bak.zip`) und der Mod-Code dieses Zweigs (`mod/gml`). Belege sind Datei:Zeile im Mod
(Zeilen gelten für `fix/w11-rewards-555`). "Heute synchron": **ja** = Ereignis oder Weltkopie trägt es, **teil** = nur tageweise (Weltkopie
beim Tageswechsel) oder nur ein Teil des Zustands, **nein** = jede Seite hat ihr eigenes. Die Herkunft der Spalte "Beleg" ist gelesener Code;
"Labor" heißt: im Zwei-Spieler-Labor gespielt. Nicht belegt ist ausdrücklich so vermerkt.

Rahmen: Der Host ist maßgeblich. Die Joinerin übernimmt beim Tageswechsel seine ganze Welt (`MpDay.gml:252` zerstört ihre Tiere, `MpWorld.gml:444`
baut sie neu), im Lauf des Tages tragen Ereignisse (`mp_emit_event`) die Änderungen. Die Mine ist je Spielerin eigen (`MpManager.gml:168`).

## Tiere

| Entität | Heute synchron | Beleg / Bemerkung |
|---|---|---|
| Nutztier kaufen, verkaufen, Geburt, Umzug in den Stall | ja | `p_an` `p_ag`: `MpProgress.gml:1355`, `:1375` (Tierpension: `p_an` mit Pension, wird von port555 für 5.5 portiert) |
| Pflege: Name, Aussehen, Zufriedenheit, Zuchtfutter, Zuchtpartner, Festtier-Stufe | ja | `p_as`: `MpProgress.gml:1386` |
| Streicheln, Füttern, Herzpunkte, Produktionstage | ja | `astate`: `MpMutations.gml:649`, Haken `animal.heart_points` (`MpBoot.gml:143`) |
| Futtertrog (Manger) füllen/leeren | ja | `p_am`: `MpProgress.gml:1398` |
| Stalltür, Glocke (Tiere raus/rein) | ja | `bell`: `MpMutations.gml:667` |
| Tiere draußen: Laufen, Standort, Weide | **nein** | jede Seite lässt ihre Tiere lokal laufen (`obj_player_animal`, Zufallsbewegung in `AnimalFsm.gml`); nur Streicheln und Fressen reisen. Lücke bewusst offen, siehe unten |
| Tierprodukte (Eier, Milch) im Stall | teil | liegen als Bodenstapel im Stall-Raster (`MpWorld.gml:16` Weltkopie, Aufheben über `ipk`, `MpItems.gml:107`); Entstehung läuft auf dem Host im Tageswechsel |
| Brut, Brutkasten (`obj_incubator`, `Stable.incubating_fetuses`) | teil | Embryo und Geburt entstehen im Host-Tageswechsel, Geburt kommt als `p_an`; der Brutkasten-Zustand selbst kommt nur mit der Tageskopie, keine Zwischenmeldung. Nicht im Labor geprüft |
| Haustier (Katze/Hund, `PET`, `obj_pet`) | teilweise auf 5.5.6 | `port555` zeigt das Partner-Haustier (`MpPet.gml`, `obj_mp_pet.gml`) und leitet Streicheln an den Besitzer (`pet_pat`). Das Tier selbst bleibt je Speicherstand lokal; Füttern der Partnerin ist auf 5.5.6 nicht portiert |
| Reittier der Partnerin sichtbar | nein | der Geist (`obj_mp_ghost.gml`) kennt keinen Reitzustand; nur Ansicht, kein Spielwert |
| Tierfeste, Festtiere | teil | Festtier-Stufe in `p_as`; Fest selbst ist PROD 1 (P2) |
| Wildtiere/NPA (`obj_npa`, Vögel, Katzen im Dorf) | nein | rein Schmuck, kein Spielwert, eigene Zufallsbewegung |

## Pflanzen, Bäume, Steine, Boden

| Entität | Heute synchron | Beleg / Bemerkung |
|---|---|---|
| Feldfrüchte (Wachstum, gegossen, geerntet), Beeren-/Sammelsträucher | ja | `mp_crop_sig` `MpMutations.gml:560`, Busch `:839` |
| Bäume, Steine, Stümpfe, Felsen (Schläge, Fällen) | ja | `hit` `:239`, `gone` `:262` |
| Neu gesetzte Objekte (Pflanzen, Möbel, Gebäude) | ja | `spawn` `:507`, `fspawn` `:499`, `bspawn` `:534` |
| Boden: bearbeitet, gegossen | ja | `tgk` `:134`, `tw` `:143` |
| Truhen, Bastelstationen (Inhalt, Fortschritt), Sprinkler-Essenz | ja | `cslot` `:306`, `cstate` `:331`, `estate` `:596` |
| Gras, Wuchs über Nacht, neue Sammelobjekte, Grabstellen | teil | entstehen im Host-Tageswechsel, Joinerin bekommt die Tageskopie (`MpWorld.gml:160` setzt die Grabstellenlisten zurück) |
| Gegenstände am Boden | ja | `isp` `MpItems.gml:59`, `ipk` `:107`; private Stapel (Questbeute, Belohnungen) bleiben bei der Besitzerin |
| Wetter (Regen, Sturm, Schnee) | teil | Weltkopie: `MpWorld.gml:115`; Wechsel im Lauf des Tages zählt als Rasteränderung, keine eigene Meldung. Blitze und Tropfen sind Schmuck |

## Weltzustand, Fallen, Orte

| Entität | Heute synchron | Beleg / Bemerkung |
|---|---|---|
| **Fischfalle am Strand** (`obj_fish_trap`, zwei Globals) | **Zustand ja; Aktion im Kandidaten hostautoritativ** | Zustand: `p_ft` + Weltkopie (`MpProgress.gml:995`), Labor 6 belegt Ködern/Leeren und Wiederverbindung. Kandidat `fix/w9-fishtrap-collect` (`73848a0`, `c6d6187`, `e693824`, `596d134`) leitet Ködern und Leeren der Joinerin an den Host; Offline geprüft, noch kein Zwei-Spieler-Lauf mit diesem Stand |
| Museum (Spenden) | ja | `p_mu`; **Belohnungen neu auch für die andere** (siehe W11) |
| Siegel-Opfer | ja | `p_sl`: `MpProgress.gml:963` |
| Quests und Questbeute | ja | `p_ql`: `MpProgress.gml:772` |
| Geld, Ansehen | ja | `p_nd/p_nb`; Ansehensstufen-Belohnungen läuft bei beiden lokal in `set_renown` (`:136`), jede Seite füllt ihre eigene Ansehenstruhe |
| Samstagsmarkt-Händler | teil | `MpDay.gml:257`, Tageswechsel |
| Wunschbrunnen, Weltbrunnen, Hühnerstatue | nein, bewusst | Zufallsbelohnung je Spielerin gegen eigenes Geld/Tagesmarke (`USED_WISHING_WELL`, `WORLD_FOUNTAINS` stehen im Spielerteil des Spielstands); doppelt vergeben wäre Münzfälschung |
| Fund- und Verlustbüro (`LOST_AND_FOUND`) | nein, bewusst | steht im Spielerteil des Spielstands (`SaveGame.gml`), je Spielerin |
| Mine, Monster, Truhen-Mimiks | nein, bewusst | die Mine ist je Spielerin eigen (`MpManager.gml:168`); außerhalb der Mine gibt es im Spiel keine Monster (`spawn_monster` wird nur in `build_dungeon_room.gml` aufgerufen) |
| Käfer, Fische, Fischschwärme | nein, bewusst | entstehen je Seite zufällig beim Betreten (`BugManager.gml`), Fänge sind persönliche Gegenstände |
| Sternschnuppen | nein, bewusst | Generatoren werden nur von Szenen erzeugt (`Std.gml:1353`), kein Spieleffekt im freien Spiel |
| Szenen-Requisiten (`PROPS`) | nein | gehören zur Szenenlogik (Szenen laufen gemeinsam, `MpIntro.gml`) |

## W11: Belohnungen für beide (Inventar der Quellen)

| Quelle | Belohnung | Stand |
|---|---|---|
| Museumssatz abgeschlossen (`donate_item_to_museum`) | Schatzkisten, Rezeptrollen, Kleidung (`museum_wings/*.toml`: nur `item`, `crafting_scroll`, `cosmetic`) | **war nur bei der Spenderin; jetzt auch bei der anderen**, wenn ihre Registrierung den Satz schließt (`MpMuseum.gml:29`) |
| Ansehensstufe | Münzen, Kleidung, Möbel (`renown.toml`) | schon bei beiden (je eigene Truhe, `set_renown`) |
| Quest-Abschluss | Gegenstände, Rollen, Kleidung | schon bei beiden (`p_ql`); Lernquests und Feste bleiben persönlich |
| Briefe mit Anhang | je Posteingang | schon bei beiden (jeder Posteingang bekommt den Brief, `Inbox.on_new_day` auf geteilten Fakten) |
| Szenen-Geschenke (Zauber, Mana, Gegenstände) | je Spielerin lokal | gelöst im Szenenabgleich (nicht Teil dieses Auftrags) |
| Siegel | Weltfreischaltung | einmal, geteilt (`p_sl`) |
| Hühnerstatue, Wunschbrunnen | Zufallspreis | bewusst je Spielerin |

## Gelöste Lücken in diesem Zweig und Kandidaten

1. **Fischfalle** geteilt (`p_ft`, Weltkopie). Größter Spielwert der gefundenen Lücken: vorher köderten beide je eine eigene Falle (doppelter Ertrag, doppelter Köderverbrauch).
2. **Museumsbelohnung für beide** (W11).
3. **Fischfallen-Aktionen** im separaten W9-Kandidaten hostautoritativ. Der Host beansprucht einen Fallen-Zustand nur einmal; der Hook-Installer umfasst Öffnen und Ködern. Offline-Regressionen prüfen Claim, Anfragegrenzen und Hook-Installation. Laufzeitabnahme fehlt.

## Offen, mit Begründung

- **Tiere draußen laufen lassen (gleicher Standort auf beiden Seiten).** Größte sichtbare Lücke bei Tieren, aber nur ein Host-Positionsstrom mit abgeschaltetem Lokalverhalten auf der Joinerin löst sie; das braucht Eingriffe in `AnimalFsm`, einen eigenen Takt (bis etwa 20 Tiere) und lange Laborläufe gegen Ruckeln. Ohne PROD-1-Netz (Takt, Platz im Paket) zu teuer für 5.5; für 1.0 vorgemerkt.
- Brutkasten-Zwischenstand (nur Tageskopie), Reitzustand der Partnerin, Wettereffekte in Echtzeit: kein Spielwert, nicht angefasst.
- Haustierfütterung auf 5.5.6 fehlt noch. Die separate Fütterungs-Implementierung liegt auf PROD1 (`d947fdd`), das pausiert bleibt; für einen 5.5-Port muss der per-Speicherstand-Quittungsweg gegen `mmapi_modsave` geprüft werden.
- Beim Beitritt gehen Museumsbelohnungen für Sätze, die schon vor dem Beitritt fertig waren, nicht nach; und was in einer Zeit ohne Verbindung fertig wurde, auch nicht (Weltkopie übernimmt nur den Stand). Absichtlich nicht mit Rückwirkung vergeben, damit kein neuer Beitritt einen Stapel Kisten auslöst; zur Entscheidung des Nutzers.
- Gleichzeitiges Leeren (Host plus Joinerin) im echten Spiel noch nicht abgenommen; der W9-Kandidat führt die Aktion am Host aus und schützt denselben Fallen-Zustand mit einem einmaligen Claim.
