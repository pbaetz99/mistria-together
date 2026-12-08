# Beta-4-Review: Ergebnis, Hotfix-Entscheidung, Restliste bis „so gut wie Stardew“

Stand 06.12.2026, Zweig `release/5.2-beta4` (Basis df63098 = 5.2.0-beta3.2), nichts gepusht, nichts im Spiel gelaufen (Labor belegt).
Review-Runde auf Fable: vier Arbeitsbäume (`r52b4` Kern+Relay, `titlecoop`, `steaminvite`, `mapmarker`), jeder Befund erst
nachgeprüft, dann behoben oder abgelehnt. Zahlen: 65 bestätigte Befunde, 59 behoben (62 Commits einschließlich MODLOG und Doku),
5 in Aufgaben verschoben oder übersprungen (#4, #15, #19, #37, F6), 1 als falsch erkannt (F8); dazu 37 Meldungen schon bei der
Nachprüfung abgelehnt (Abschnitt 5). Offline-Prüfung überall grün: `tools/gmlcheck.sh`,
`dotnet build -c Release` ohne Warnung, `dotnet test` (r52b4: 245 Modul- + 17 Integrationstests; steaminvite: 279 + 17; titlecoop: 225 + 17).

Zu entscheiden: (a) Hotfix 5.2.0-beta3.3 jetzt (Abschnitt 2), (b) Reihenfolge der Restliste (Abschnitt 3), (c) Termin für den
Labor-Durchlauf (Abschnitt 4).

---

## 1. Was die Runde behoben hat (je Bereich, mit Commits)

### 1.1 Kern-Sync (GML, `release/5.2-beta4`)
| Befund | Commit |
|---|---|
| Ein kaputtes Partner-Ereignis wirft nicht mehr aus dem Frame-Hook | fa41ae8 |
| Joiner erkennt Lücke in der Ereignisliste des Hosts, holt frische Weltkopie | 08f6ae1 |
| Weltkopie behält die eigenen Aktionen des Joiners seit dem Bau | 64ae1d0 |
| Weltkopie kompakt statt pretty-printed | 8bb7b42 |
| HUD sagt „wartet im Bett“ | 5f17dd6 |
| `mp_partner_connected` nutzt den Präsenzzustand statt `mp_status.json` neu zu lesen | 1e8a765 (mit #18) |
| Empfangenes Gebäudeinneres nimmt den dyn-Index des Senders oder bittet um Weltkopie | fe4b0fa |
| Joiner rollt jeden verpassten Tag, nicht nur einen | af1fad8 |
| JSON-Paket 1 MiB statt 4 | d29ef0d |
| Nachsynchronisation hat eigenen Ladetext | c72d7b3 |
| Texte sagen, was als Nächstes passiert | dea403b (mit #28) |
| Geist: Fehlerpfad im Draw geht über `surface_set_target(SurfaceId.Screen)` zurück (Zusatzfund) | 6e0ca5a |
| gmlcalls lässt eine installierte Kopie des Mods nicht für sich selbst bürgen | 91c0317 |

### 1.2 Menü, HUD, Präsenz (GML)
| Befund | Commit |
|---|---|
| Kaputter Partnerzustand hält Geist und Partner-Ereignisse nicht an | d1f4c95 |
| Joiner behält Versandkisten-Verkauf, wenn kein Host in der Sitzung ist | 5e0a845 |
| „Quit to desktop“ verabschiedet sich beim Partner | da769bc |
| Verbindung eine Minute weg zählt als „Partner gegangen“ | 3e27450 |
| Gescheiterter Beitritt zeigt seinen Grund im Spiel | 4ae4a02 |
| Präsenz zählt Partner als weg, wenn sein Spiel keinen Zustand mehr sendet | c490629 |
| Präsenz überlebt ein Control-Rewrite mit gleicher Rolle und Code | 3aab60d |
| Backup: Beitritt von eigener Farm erneuert es, von übernommener Welt behält es | 9654355 |
| Farm ohne Einladungscode bekommt einen | e7c97ed |
| Code mit `-` oder `none` wieder löschbar | 4282715 |
| Tägliches Geschenk kommt auch beim Empfänger nur einmal je Tag an | 0b7df95 |

### 1.3 Relay (C#)
| Befund | Commit |
|---|---|
| Belegter Host-Port und abgestürzte Sitzung erscheinen als Fehler im Spiel | 3cdaa22 |
| Ein fehlschlagendes Paket wirft den Joiner nicht mehr vom Host; remote.json atomar | 192c07b |
| Connect-Fehler ohne Status-Schlüssel gilt als unreachable; Adresse getrimmt | a225ff4 |
| Snapshot-Datei zählt erst nach dem Umbenennen als fertig | b848fd3 |
| Joiner-Posteingang wartet bei einem Schub auf den Leser statt den Host zu droppen | cc6b7f9 |
| Zu frühe Snapshot-Anfrage wird nach der Lücke bedient statt verworfen | 4ffb7f4 |
| Ausgebliebener Snapshot (20 s) steht im Log, Anfrage zurückgenommen, alte ready-Datei zählt nicht | 112d5c3 |
| Steam-Ausfall beim Host steht im Co-op-Menü | af9c9b1 |
| `--port abc` ist ein Fehler, kein Absturz | 5cbd117 |
| snap_done braucht jede angekündigte Datei | 2b3788d |
| remote.json beim Host unter einem Lock gebaut, verglichen, geschrieben | 38c7914 |
| Statustexte passen zu Steam-Beitritt und eigenen Wiederholversuchen | 3715c99 |
| Partnerzustand an UDP-Joiner nur bei Änderung | a3d466b |
| `players`-Paket behält seinen Text bis in remote.json | 77142e8 |
| Joiner vergleicht out.json-Text vor dem Parsen | 3edcaf7 |
| MODLOG-Eintrag | 0a2dd7e |

Übersprungen mit Begründung: #37 (player_id-Release beim Trennen) – der ReadLoop endet schon beim Schließen der Sitzung; der echte Fall
ist der noch nicht ausgelaufene alte UDP-Link (SessionFull), siehe Aufgabe K4 in Abschnitt 3.

### 1.4 `feat/titlecoop` (Arbeitsbaum `titlecoop`)
| Befund | Commit |
|---|---|
| Host wurde nie nach einem Code gefragt, Joiner musste tippen | 47a1cb4 |
| Alter Weltkopie-Trigger überlebt „Back“ und greift beim nächsten Beitritt | 7325796 |
| „Join a farm“ nicht abbrechbar, Standardadresse wurde gespeichert | 6410944 |
| Host-Seite sagt „Waiting for your partner“, obwohl das Relay nicht binden kann | 1e9ba1b |
| Joiner, der zuerst klickt, bekommt eine Fehlermeldung, die der Adresse die Schuld gibt | 412cb71 |
| Host bekommt kein Backup, wenn Co-op vom Titel aus startet | 690a846 (+ 42b4180 Doku) |
| MODLOG | 7b13159 |

### 1.5 `feat/steam-invite` (Arbeitsbaum `steaminvite`)
| Befund | Commit |
|---|---|
| F1 Falscher Versuch gegen offenes Token entwertet es, kein Fehlversuch gezählt | 0b8ef5f |
| F2 Zugelassenes Token bleibt Schlüssel des Gasts für den ganzen Host-Lauf | ae70bd6 |
| F3 „Join“ ohne Code öffnet erst die Code-Eingabe | 59f84fe |
| F4 Abgelaufene Einladung: `invite_expired`, kein nackter Steam-Join, Toast im Spiel | f5c36d3 |
| F5 Ohne `steam_friends.json`: „Can't reach Steam …“ | 9a3e631 |
| F7 Wartemodus meldet `steam_waiting`/`steam_off` statt „Playing solo“ | e41ed19 |
| F9 Halb geschriebene `steam_invite_req.json` 1 s behalten | 1ef37d7 |
| F10 `InviteStore` hält bis 8, zweite Einladung entwertet die sichtbare nicht | c2d7af0 |
| F11 „Not now“ löscht nur die gezeigte `seq` | 1d7e77c |
| F12 Wartemodus wirft eine alte `steam_invite.json` vorher weg | e1a8e71 |
| MODLOG | 84c9a3f |

Nicht behoben: F6 (Freundesliste mit 30 Namen passt nicht in `create_options_popup` bei 426×240) → Aufgabe; F8 war falsch (siehe 5).

### 1.6 `feat/mapmarker` (Arbeitsbaum `mapmarker`)
| Befund | Commit |
|---|---|
| Partner-x/y/location_id ungeprüft; Marker bleibt nach einem Throw stehen | 283f646 |
| Partner auf anderer Kartenseite oder in der Mine hinterlässt keine Spur (Tab-Tönung) | 9431603 |
| MODLOG-Zweifel am Hook-Zeitpunkt durch Beleg ersetzt | 51e683a |

---

## 2. Live-relevant: Hotfix auf 5.2.0-beta3.x

Betrifft Code, den die beiden Spieler heute laufen lassen (5.2.0-beta3.2 = b01e8af). Alle GML- und Relay-Fixes aus 1.1–1.3 gelten
dort; aus den Feature-Zweigen nur 7325796 und 1e9ba1b (der Port-busy-Fall ist in r52b4 bereits 3cdaa22, also nur einmal nehmen).
`steam-invite` und `mapmarker` berühren keinen Live-Code.

**Empfehlung: Hotfix 5.2.0-beta3.3 jetzt, mit den sechs dringendsten Commits per Cherry-pick auf `release/5.2-beta3`:**

| Commit | Was es den Spielern erspart | Risiko |
|---|---|---|
| fa41ae8 | Ein kaputtes Ereignis legt den ganzen Mod-Takt lahm (Geist friert, nichts kommt mehr an) | gering, nur try/catch um einen Eintrag |
| d1f4c95 | Dasselbe für einen kaputten Partnerzustand | gering |
| 4ffb7f4 | Joiner hängt nach schnellem Reconnect ohne Welt | mittel (Relay-Zeitfenster), Unit-Test vorhanden |
| 192c07b | Ein schlechtes Paket trennt die Verbindung | gering, Unit-Test vorhanden |
| 0b7df95 | Doppeltes Tagesgeschenk nach Neustart | gering, Modsave-Feld `bonds[].gr` neu |
| 7325796 | Alte Weltkopie wird beim nächsten Beitritt angewendet (Datenverlust-Pfad) | gering |

Der Rest der Liste (alle übrigen 34 Commits aus 1.1–1.3) kommt mit `release/5.2-beta4` nach dem Labor-Durchlauf (Abschnitt 4),
nicht einzeln. Begründung: Sie ändern Texte, Präsenz-Logik und Snapshot-Protokoll zusammenhängend; einzeln gepickt entstehen
Mischstände, die niemand testet.

Gegenoption: gar kein Hotfix, alles mit Beta 4. Vertretbar nur, wenn der Labor-Durchlauf innerhalb weniger Tage stattfindet; die
beiden Crash-Fixes (fa41ae8, d1f4c95) sind reine Schutzhüllen und sollten nicht warten.

Vor dem Hotfix: `tools/gmlcheck.sh`, `dotnet build/test`, dann MODLOG-Zeile „5.2.0-beta3.3“. Nach dem Hotfix im Live-Spiel auf
Logzeilen `progress ev_* failed` und `ghost ...` achten (das sind die neuen Fehlerpfade).

---

## 3. Arbeitsliste bis „so gut wie Stardew“

Zusammengeführt aus `docs/PLAN-STARDEW-PARITY.md` (Punkte 1–12) und den Aufgaben aus dieser Runde. Aufwand S < 1 Tag, M 1–3 Tage,
L etwa 1 Woche, XL mehr. Reihenfolge = empfohlene Reihenfolge.

### A. Zusammenführen und beweisen
| # | Aufgabe | Zweig / Bereich | Aufwand | Das Labor muss zeigen |
|---|---|---|---|---|
| A1 | Hotfix 5.2.0-beta3.3 (Abschnitt 2) | release/5.2-beta3 | S | B1, B12, B22 live; kein neuer Logfehler in einer Spielsitzung |
| A2 | Labor-Durchlauf Beta 4 (Abschnitt 4) | release/5.2-beta4 | M (ein Abend je Hälfte) | Checkliste Abschnitt 4 komplett |
| A3 | `feat/titlecoop` auf Beta 4 mergen (Konflikt: Port-busy doppelt, `MpMenu.gml`, `TESTS.md`) | titlecoop → beta4 | S | TC3–TC6: Backup vom Titel, Code-Abfrage beide Rollen, Abbrechen, Port-busy-Text |
| A4 | `feat/mapmarker` auf Beta 4 mergen | mapmarker → beta4 | S | MM7 Tab-Tönung lesbar bei 0,5 Alpha, MM8 Marker weg nach Disconnect |
| A5 | `feat/steam-invite` mergen und gegen echtes Steam testen (zwei Konten) | steaminvite → beta4 | M | Einladung ohne Code, abgelaufene Einladung, Steam aus, 8 Einladungen hintereinander |
| A6 | `feat/perf2` sichten, committen oder verwerfen | perf2 | S–M | `pf`-Werte vor/nach, kein Tick > 10 ms außer Snapshot-Bau |
| A7 | `feat/autoupdate`: entscheiden (bauen oder Versionswarnung reicht) | – | ? | – |

### B. Aufgaben aus dieser Review-Runde (zu klein für einen Zweig, zu groß für die Runde)
| # | Aufgabe | Zweig / Bereich | Aufwand | Das Labor muss zeigen |
|---|---|---|---|---|
| K1 | #4 cslot-pv-Vorbedingung im Spiel verifizieren (offline nicht prüfbar) | beta4 / MpMutations | S | Truhen-Slot-Änderung beider Seiten zugleich, kein Verlust |
| K2 | #15 First-sight-evmarks des Hosts im Modsave persistieren | beta4 / MpProgress | M | Host-Neustart, Joiner-Ereignis vor dem Neustart wird nicht doppelt gesehen |
| K3 | #19 Geschenk bleibt offen, bis der Empfänger bestätigt (Ack) | beta4 / MpMarriage | M | Geschenk bei getrenntem Partner, Ankunft nach Reconnect genau einmal |
| K4 | UDP-Reconnect: neue Verbindung mit richtigem Code ersetzt den alten Link statt auf dessen Timeout zu warten (wie Steam-Hello) | relay / RelayHost, ClientSession | M | Joiner-Neustart innerhalb 5 s kommt sofort rein, kein `session_full` |
| K5 | Relay-Backoff kürzer, solange `unreachable` (MaxReconnectDelaySeconds 10) | relay / RelayClient | S | Joiner klickt zuerst, Host öffnet: Verbindung binnen weniger Sekunden |
| K6 | Hosten ohne Code als bewusste Wahl („open to anyone“) im Titel-Flow | titlecoop / MpTitle | S | Titel: Host wählt offen, Joiner kommt ohne Code |
| K7 | F6 Freundeswahl für 30 Namen (Blättern oder Suche) | steaminvite / MpInvite | M | 30 Freunde, davon 12 im Spiel: alle erreichbar bei 426×240 |
| K8 | Nicht-Farb-Hinweis auf dem Karten-Tab (Symbol oder Name beim Zeigen), falls MM7 die Tönung unlesbar zeigt | mapmarker / MpMap | S | MM7 mit Farbenblind-Filter lesbar |
| K9 | Labor-Helfer: kaputten Partnerzustand einschleusen (`x` als String), damit `mp_map_think`-catch und B12 reproduzierbar sind | tools / MpLab | S | B12, MM8 ohne Handarbeit an remote.json |
| K10 | `text_input_popup`-Abbruch bei Einladung: Datei und `inv_seen` zurücksetzen, sonst kommt das Popup bis zur nächsten Einladung nicht wieder | steaminvite / MpInvite | S | Einladung, Abbrechen, Co-op-Menü zeigt sie weiterhin |
| K11 | `Program.cs NewInvitedClient` testbar machen (F4 Relay-Seite hat keinen Test) | relay | S | Unit-Test grün |
| K12 | `mt_backup_due`: Save im ersten Frame nach der Blende prüfen; wenn zu früh, Marker nur bei Erfolg (heute: keine Wiederholung) | titlecoop / MpBoot | S | TC3-Logzeile „hard save written“ mit gültiger Datei |
| K13 | `PLAN-STARDEW-PARITY.md` fortschreiben (Tab-Tönung des Markers, diese Liste) | docs | S | – |

### C. Fehlende Features (nach Wert durch Aufwand)
| # | Aufgabe | Zweig / Bereich | Aufwand | Das Labor muss zeigen |
|---|---|---|---|---|
| F1 | Festivals zu zweit: erst Test, dann entscheiden | neu feat/festivals / MpDay, MpIntro | S Test, L Bau | Ein Festival je Saison zu zweit: Start, Wettbewerb, Ergebnis, Preis einmal, Tagesende |
| F2 | Dorfbewohner bei beiden gleich, Stufe Position (Ebene P) | feat/npcsync | M | Beide im selben Raum sehen den Bewohner am selben Platz, kein Gleiten |
| F3 | Dorfbewohner komplett (Zeitplan S, Halt H) | feat/npcsync | XL | Ein voller Tag, alle Bewohner an denselben Orten; Gespräch an derselben Stelle |
| F4 | Läden: Bestand und Tagesangebot gleich | neu / MpMutations | S Prüfung, M Bau | Beide kaufen das letzte Exemplar: nur einer bekommt es |
| F5 | Eigene Hochzeitsszene | feat/wedding-scene | M–L | M9–M17 mit der neuen Szene |
| F6 | Chat-Voreinstellungen und Emotes per Hotkey | neu | M | Toast beim Partner binnen 1 s, kein Pausieren |
| F7 | Spielerliste, Kick, Ping | – | S | – (niedriger Wert bei zwei Personen) |

Nicht gebaut werden (Engine-Grenzen, siehe PLAN-STARDEW-PARITY.md): zweites Farmhaus, Split-Screen, Kinder, eingebaute Hochzeitsszene
mit Spieler als Ehepartner, eigener Journal-Reiter, deutsche Spielsprache.

Empfohlene Reihenfolge: A1 → A2 → A3/A4 → K1, K4, K5 → A5 (mit K7, K10, K11) → F1 → A6 → F2 → F4 → F3 → F5 → Rest.

---

## 4. Checkliste für den vollen Labor-Durchlauf

Zwei PCs (einer Windows), beide Rollen je einmal tauschen. Jede Zeile wird mit Datum und „OK / Fehler + Logzeile“ abgehakt.
Die Kürzel verweisen auf `tests/lab/TESTS.md`.

**Grundlauf**
- [ ] Solo ohne aktivierten Mod: nichts sichtbar, kein neuer Wert im Spielstand (P10, J5, HU10, M7, CA10)
- [x] Titel → Co-op → Hosten → Beitritt mit Code, Ladebild, Ankunft (TC3–TC6, N1–N6, J1–J4, L8) — 06.12.2026: Fehler + Logzeile, behoben. Relay hostete nach frischem Start hinter dem Titel (`control -> host` aus dem letzten Lauf, Titel-Seite „Connected“ ohne Open my farm; 7ecdb97); E landete als „e“ in Co-op-Textfeldern („3e“; 18bcbcd); Host-Codefenster bot „type - to clear“ an (3de49b0); Fixes des Vorlaufs (16929ac, 683ce0e, 7c05b4f, 026190e, 9efe19c, 84a2242, 6bc1c6a) bestätigt. Ohne Labor-Lauf: N1 Schritt 4, N3, Intro-Gleichschritt aus L8.
- [ ] Beitritt über Steam-Einladung ohne Code, abgelaufene Einladung, Steam aus (S1–S4, steam-invite F3–F5) — 06.12.2026 nur ohne Steam: Fehler + Logzeile, behoben. `detail: invite_expired` blieb nach Kästchen aus/„Join a farm“ stehen (934a375); „e“ im Codefeld nach Join per E (18bcbcd); F5, S3 (`steam_off`) OK. Echter Steam-Weg (S1, S2, S4, Token) offen: braucht zwei PCs mit Steam.
- [x] HUD-Anzeige in allen Zuständen, „wartet im Bett“, Reconnecting, Fehlergrund (CI1–CI4, B7, B9) — 06.12.2026: Fehler + Logzeile, behoben. Popup „Can't reach … anymore.“ blieb nach Rückkehr des Hosts offen bzw. erschien noch nach dem Schließen des Tagebuchs (`mp_lab_presence`: `cur 1, closed true`; 01610c1). Sonst OK.
- [x] Partner auf der Karte, andere Seite, Mine (MM7, MM8) — 06.12.2026: OK (MM1–MM8, MM8 per MMAPI-Störung, eine Zeile „map marker failed“ je Besuch).

**Geteilte Systeme**
- [ ] Tagesende und Boden: beide schlafen, Versandkiste einmal, Gegenstände über Nacht, Doppelgold 2:00 (Tagesende T1–T3, Robustheit T6, B13)
- [ ] Story und Fortschritt: Quests, Brett, Abgabekisten, Ansehen, Briefe, Szenen-Historie (Story T1–T6, Q1–Q7, P3.1)
- [ ] Museum und Siegel (Museum T1–T5, P3.2, P3.6)
- [ ] Tiere und Haustiere (Tiere T1–T6, P4.1, P4.2)
- [ ] Dorfbewohner, Romanze, Festivals (Villagers T1–T6, P3.4)
- [ ] Hof und Wirtschaft: Truhen, Gebäude, Erweiterung, Haus, Deko, Läden, Wetter (Farm T1–T6, HU1–HU12, CA1–CA22, P4.3, P4.4, B15)
- [ ] Intro und Szenen gemeinsam (L1–L12, G1–G4, H1)
- [ ] Kollision und Namensschild (Kollision, P1–P6)
- [ ] Heirat unter Spielern: Antrag, Kalender, Zeremonie, Tagesgeschenk, Abbruch (M1–M17, P4.5, B20, B22)
- [ ] Sofort-Sync Echo, Rolle aus, neues Spiel (P3.7, P4.8)

**Lebenslauf eines Spielstands (neu, bisher in keiner Sektion)**
- [ ] Story-Progression: Spielstart bis erste Stadtszene zu zweit, erstes Siegel, erstes Quest-Kapitel abgeschlossen
- [ ] Saisonwechsel zu zweit: Frühling → Sommer, Pflanzen sterben einmal, Kalender gleich
- [ ] Ein Festival je Saison zu zweit (mindestens eines im ersten Durchlauf)
- [ ] Ehe über mehrere Tage: Hochzeitstag, Tagesgeschenk an drei Folgetagen, Neustart dazwischen
- [ ] Host ist drei Tage voraus, Joiner kommt zurück (B14)

**Robustheit**
- [ ] Reconnect: Relay-Drop, Spiel eingefroren, eine Minute weg, schneller Neustart (Robustheit T5, P4, B8, B10, SD2, SD3)
- [ ] Host beendet: Rückfrage, zum Desktop, Gast erfährt es, Gast spielt allein weiter (P7–P9, B11, B13)
- [ ] Gast geht: Host wird informiert, Host spielt weiter (P9)
- [ ] Weltkopie zur Unzeit, Rollenwechsel im Bett, Partner-Spiel endet (H1–H5, Robustheit T1–T4, B2–B4, B16, B19)
- [ ] Kaputte Daten: Ereignis, Partnerzustand, Geist-Draw (B1, B12, B21)
- [ ] Code-Verwaltung und Steuerdatei (B5, B6, B17, B18)
- [ ] Relay-Fehler sichtbar: Port belegt, Steam aus, Statustexte (B23–B25, N4) — 06.12.2026 teilweise: N4, B24, `steam_off` aus B25 OK; Sperre nach fünf falschen Codes fehlte im Log (Logzeile nur `[NET] Rejected 127.0.0.1: wrong join code.`; c5e5d92). B23 nur im Titel (TC6), `unreachable_steam`/`relay_error` offen.
- [ ] Versionsabgleich (V1–V5)
- [ ] Spielstand ohne Mod laden und wieder mit Mod (HU11, M5, CA20)

**Leistung**
- [ ] Kein Ruckler alle 3 s, Snapshot-Bau kürzer als Beta 3 (P2, B4, P4.9, SD1)
- [ ] Bytes je Takt, remote.json nur bei Änderung (SD1, SD8)

**Windows**
- [ ] Setup.ps1, Uninstall.bat, `steam_api64.dll`, Port-busy auf Windows (W2, W3, B23)

---

## 5. Bei der Nachprüfung abgelehnte Meldungen (nicht erneut melden)

### Kern + Relay
- Host-Neustart behält die Relay-Sitzung, Joiner synchronisiert nie neu und beide überspringen Ereignisse des anderen.
- EOD-Gate öffnet bei einem kurzen Status-Blip; Joiner spielt einen Tag voraus.
- Host wendet Gold/Ansehen-Deltas des Joiners ungeprüft an und wiederholt frühere nach einem Throw mitten in der Schleife.
- Drei `json_stringify` ganzer Grid-Arrays je Grid-Scan als Änderungssignatur.
- Offene Gold-Deltas werden beim Snapshot-Apply verworfen, wenn der Host die Sitzung noch nicht bestätigt hat.
- Rückgabe beim Doppel-Aufheben entfernt eine Einheit je Bodeneintrag, ignoriert Stapelgröße.
- Volle Ereignisliste wird in jedem out.json neu serialisiert, solange der Snapshot-Apply des Joiners offen ist.
- Snapshot-ev_seq-Marke übersprungen, wenn die Host-Sitzung unbekannt ist; Ereignisse dazwischen verloren.
- `sgo` wird gesendet, obwohl die lokale Szene nicht startete: Partner spielt die Szene und treibt die Quest allein voran.
- Entferntes `sgo` startet jede benannte Szene und treibt jede aktive Quest ohne Eignungsprüfung voran.
- Versions-Mismatch nur als Toast; abweichende Ereignis-/Snapshot-Formate werden trotzdem angewendet.
- „Waiting for {} to arrive...“ auch, wenn der Partner schläft oder in einer anderen Szene ist.
- `mpg` wendet jedes serialisierte Item vom Partner an.
- Labor-Befehle für Item/Gold/Rolle sind im Release-Build unabhängig vom Labor-Flag registriert.
- Hochzeitszeremonie bricht abrupt ab, wenn einer ein Menü öffnet.
- Geist-Draw rendert die Offscreen-Surface des lokalen Spielers jedes Bild neu.
- Namensschild bleibt 3 s über Pausenmenüs; Namensschild-Tick scannt jedes Bild alle Geister.
- Auto-Modus ignoriert eine geänderte mp_control.json, deren seq der des vorigen Laufs gleicht.
- Relay bemerkt ein totes Spiel nicht: altes out.json hält die Sitzung am Leben.
- Umbenenn-Fenster von mp_status.json lässt den Partner am Tagesende „weg“ aussehen.
- UDP-Joiner, der innerhalb 5 s neu startet, bekommt `session_full` (DisconnectTimeout 5000 ms) – kein Fehler, aber Grundlage für Aufgabe K4.
- Host-WriteLoop lässt ObjectDisposedException als unbeobachtete Task-Ausnahme entkommen.
- Verbindungsschlüssel trägt keine Protokollversion: verschiedene Relay-Builds verbinden und verwerfen Pakete still.
- Host-Peer-Zähler zählt Sitzungen, die nie einen Spieler gebunden haben.
- „Review scope note (ponytail)“ – keine Meldung.

### titlecoop
- „Back“ kehrt nicht zu Solo zurück: gemerkte Rolle greift beim nächsten Continue (Doku verspricht Solo).
- Auswahlseite nach dem Verbinden sagt nicht, dass beide dasselbe wählen müssen (Continue vs New Game).
- Titel-Zustandsautomat läuft jedes Bild ohne try/catch.

### steam-invite
- Sechs neue Steam-Exporte Pflicht: ein fehlender Name in steam_api64.dll schaltet den Steam-Weg ab.
- Jede Änderung der Freundesliste binnen 15 s macht den offenen Picker ungültig.
- „Invite sent“/„Couldn't invite“ still verworfen, wenn Menu.InfoToasts fehlt.
- Vor Steam-Start geschriebene Anfrage wird Minuten später beantwortet.
- LaunchCommandLine ignoriert die Rückgabelänge und liest bis NUL.
- Token wird vor der Raumprüfung verbraucht.
- Freundeslisten-Rev startet je Tür-Öffnung bei Unix-Sekunden, Index kann anderen Freund treffen.
- Ack-Datei wird nie gelöscht, seq kann nach Neustart wiederkehren.
- Steam-Schluckauf beim Host leert alle offenen Tokens.
- F8 Frame-Hook läuft auf dem Titel nicht: falsch, MMAPI ruft ihn jedes Bild auf; nur der Kommentar MpMenu.gml:741 ist veraltet.

### mapmarker
- „Marker found freed“-Prüfung hängt an `marked_for_death`, das ein rekursives Node-Free nie setzt.

---

## 6. Vollständigkeitsprüfung: was diese Runde nicht angesehen hat

Maßstab: Dateien, die in keinem Befund (behoben oder abgelehnt) vorkommen und von keinem Commit berührt wurden. Sie gelten als nicht gelesen.

**GML (`mod/gml/`)**: `MpChests.gml`, `MpCollide.gml`, `MpHooks.gml`, `MpHousing.gml`, `MpLocale.gml`, `MpProgress.gml` (nur über
die abgelehnte `sgo`-Meldung gestreift). Damit fehlt der Blick auf: Truhen-Registry und Slot-Konflikte, Kollision, die Hook-Installation
selbst, Haus/Deko-Abgleich, Lokalisierung, Quest/Museum-Logik im Detail.

**Relay (`relay/MistriaTogether.Relay/`)**: `Crash/*` (CrashReporter, CrashReportStore, IntervalGate), `Configuration/RelayDirectories.cs`,
`Logging/*`, `FileSystem/OutFileWatcher.cs`, `Networking/PeerGuards.cs`, `RelayListener.cs`, `RelayTransport.cs`, `StateSendGate.cs`,
`Status/StatusReporter.cs`, `Steam/*` außer `SteamClientTransport`, `SteamHostListener`, `SteamRuntime` (also Door, Exports, Flat,
FriendFinder, Handshake, Library, Output, PartnerPin, Peer, Probe, Setup, Wire, SteamworksApi, ISteamApi). Nicht geprüft:
Absturzbericht-Pfad, Log-Rotation, Watcher-Verhalten bei Dateisystem-Ereignisstürmen, Steam-P/Invoke-Grenzen.

**Werkzeuge**: `tools/deploy.sh`, `lab.sh`, `lab-up.sh`, `package.sh`, `mmapi.py` (nur `gmlcalls.py` und `gmlcheck.sh` berührt).
Kein Blick auf: Paketinhalt, Setup-Skripte für Windows, Labor-Skripte.

**Nicht abgedeckte Blickwinkel**: nichts im Spiel oder im Labor gelaufen; Windows gar nicht (TriggerUpdate, DLL-Exporte, Port-busy via
LiteNetLib auf Windows); echtes Steam gar nicht; Leistung nur per Code-Lesen, keine Messung; Festivals, Saisonwechsel, Läden, Post
inhaltlich nicht geprüft; Sicherheit des Relays gegen fremde Pakete nur am Rand (Peer-Zähler, Protokollversion abgelehnt); Kompatibilität
von Spielständen zwischen Beta 3 und Beta 4 (`bonds[].gr`, `adopted`) nicht geprüft; Barrierefreiheit nur für den Karten-Tab (Farbe allein).

Übersprungen und Risiken: Aufwandsangaben sind Schätzungen; die Zuordnung „nie geöffnet“ beruht auf Befunden und Commits, nicht auf
einem Leseprotokoll der Reviewer.
