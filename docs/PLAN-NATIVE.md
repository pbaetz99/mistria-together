# Plan: Mehrspieler wie eingebaut

## Kurz gesagt (für euch beide)

Ziel: Der Koop soll sich wie ein Modus anfühlen, den das Spiel schon mitbringt, und nicht wie ein angebauter Mod. Heute muss man Dinge einrichten und ein schwarzes Fenster offen halten. Nach jedem Start muss man den Modus neu wählen und Technikzeilen lesen. Steht der Host im Menü oder wechselt er mit Alt+Tab, bleibt die Uhr stehen. Ein falscher Code endet in endlosem „Connecting...“.

**Empfehlung:** Zuerst die „erste Welle“ bauen. Sie bringt am meisten Gefühl von „eingebaut“ für etwa 11–13 Stunden Arbeit. Danach merkt ihr Folgendes:

1. **Ihr startet das Spiel und klickt „Continue“, mehr nicht.** Der Spielstand merkt sich, ob er Hof-Öffner oder Gast ist. Die Verbindung kommt von selbst, auch nach einem Abbruch.
2. **Die Uhr läuft weiter**, wenn der Host mit Alt+Tab ein anderes Fenster wählt.
3. **Ein falscher Code sagt klar, was los ist**, statt ewig zu suchen.
4. **Der Co-op-Reiter zeigt nur noch, was ihr braucht.** Technik verschwindet hinter „Advanced“, und die Texte sind in Spielersprache.
5. **Kein schwarzes Relay-Fenster mehr** auf ihrem PC, und kein Flackern, wenn das Relay doppelt gestartet wurde.

Danach folgt die zweite Welle: ein Ladebildschirm „Joining {Name}'s farm…“ statt eines harten Sprungs, Name über der Figur, Meldungen beim Kommen und Gehen, Einrichtung per Doppelklick auf ihrem Windows-PC und ein sauberes Beenden. Story-Szenen, Schlafen und das Ruckeln werden schon in anderen Zweigen bearbeitet. Hier kommen nur kleine Ergänzungen dazu.

**Was nicht geht:** Das Spiel kann das Relay nicht selbst starten. Ein eigener Reiter im Journal geht auch nicht, und Deutsch als Spielsprache gibt es nicht. Details stehen am Ende.

---

## Abhängigkeiten zu laufender Arbeit

| Laufende Arbeit | Berührt |
|---|---|
| Leistung (Sync-Intervall, Ruckeln) | Punkt 4 (Zeile „Sync interval“ entfällt später), Punkt 6, Punkt 8b |
| Koop-Intro im Gleichschritt, beide in Szenen sichtbar (`feat/intro`, docs/PLAN-INTRO-COOP.md) | Punkt 6 (Abblenden), Punkt 7 (Namensschild in Szenen ausblenden), Punkt 9 (Story-Toasts) |
| Bett / Doppelbett / Schlafen abbrechen (`feat/bed`) | Punkt 10 (Schlaf-Texte) |
| Romanze (`feat/romance`) | keine direkte Überschneidung |
| Steam-Freunde statt Code (docs/PLAN-STEAM.md) | Punkt 3 (Code-Meldung ist Übergang), Punkt 4 (IP/Code-Zeilen), Punkt 11 (Einrichtung) |

---

## Entscheidungen (05.12.2026)

- Menüs pausieren wie im Solo-Spiel, für beide (ihre Uhr folgt weiter der des Hosts, auch wenn sie pausiert ist).
  Nur die Pause bei Fensterwechsel (Pause on Unfocus) wird während einer Koop-Sitzung ausgeschaltet. Punkt 8 entfällt.
- Story-Szenen: Hinweis aus Punkt 9 ist ersetzt durch „Waiting for <Name>...“ und gemeinsames Abspielen (PLAN-INTRO-COOP.md, Entscheidung 5).

## Erste Welle: größter Effekt, wenig Arbeit

Die Reihenfolge ist zugleich die Bau-Reihenfolge.

### 1. Rolle je Spielstand merken, automatisch wieder verbinden
- **Was ihr seht:**
  - Nach dem Spielstart einfach „Continue“ klicken. Der Host hat seinen Hof wieder offen, sie ist automatisch wieder dabei.
  - Statt Off > Host > Join durchzuschalten, gibt es ein Auswahlfenster „Solo / Open my farm / Join a farm“. Sie ist dadurch nie mehr kurz „Host“.
- **Bauen:**
  - MMAPI-Speicherdaten je Spielstand nutzen: `mmapi_modsave_register(mod, save_fn, load_fn)` (`mmapi/mmapi_modsave.gml:24`, ausgelöst über `save.game_saving`/`save.game_loaded`, `:14-22, 143`).
  - Gespeichert werden Rolle, Join-Code und Host-IP. Der Join-Code steht heute global in der Mod-Konfiguration (`MpMenu.gml:38-43`).
  - Beim Laden die Rolle nur vormerken. Gesetzt wird sie erst in der Frame-Funktion, sobald `obj_ari` existiert. Sonst läuft die harte Speicherung beim Wechsel ins Leere (`MpMenu.gml:145-147, 255-260`).
  - `mt_hard_save` bekommt einen Parameter „nicht speichern“. Sonst erscheint bei jedem Laden ein Speicher-Toast.
  - Der Wechsel auf „Off“ speichert heute nicht, also dort ein Flag setzen.
  - Den Mode-Schalter (`MpMenu.gml:167-171`) ersetzen durch `create_options_popup` (`anchor_utils.gml:467`).
  - Bleibt wie es ist: das Zurücksetzen auf Off auf dem Titelbild (`MpBoot.gml:46-52`).
- **Aufwand:** 2–3 h für das Merken, dazu etwa 1 h für das Auswahlfenster (Schätzung, nicht belegt).
- **Risiko:**
  - Wer später allein spielt, wird automatisch verbunden. Die Rolle muss deshalb sichtbar bleiben (Statuszeile, Toast „Joining {}'s farm…“) und leicht abzuschalten sein.
  - Die Reihenfolge der MMAPI-Hooks lässt sich nicht nachlesen, weil der Aufruf im MOMI-Binary sitzt. **Unbelegt, Labortest nötig.**
- **Abhängigkeit:** Steht schon als nächste Version im Plan (MODLOG.md:130, „Mode merken“).

### 2. Uhr läuft weiter, wenn der Host das Fenster wechselt
- **Was ihr seht:** Ihre Uhr bleibt nicht mehr stehen, wenn er mit Alt+Tab ein anderes Fenster wählt.
- **Ursache:**
  - Die Uhr steht bei jeder Pause still (`Clock.gml:58`, `Pause.gml:4-9`).
  - „Pause on Unfocus“ ist standardmäßig an (`Settings.gml:68`, Wirkung in `Window.gml:37-53`).
  - Ihre Uhr kopiert seine ohne Bedingung (`MpManager.gml:186-192`).
- **Bauen (Option a):**
  - Solange eine Rolle aktiv und der Partner verbunden ist: das Flag `PauseStatus.WINDOW` jedes Bild wieder löschen (`Window.gml:36-66`). Die Einstellung selbst bleibt unberührt: das Spiel speichert bei jeder Einstellungsänderung die ganze Datei, ein nur für die Sitzung ausgeschalteter Wert landete dauerhaft auf der Platte (Lab 05.12.2026).
- **Aufwand:** etwa 1 h.
- **Risiko:**
  - Gering. Speichert das Spiel die Einstellungen während der Sitzung aus anderem Grund, bleibt „aus“ dauerhaft stehen. Das schadet nicht.
  - Die genaue Abfolge beim Fokusverlust ist im Labor **unbelegt**.
- **Offen, braucht eure Entscheidung:** Auch beim Öffnen von Inventar oder Journal des Hosts bleibt ihre Uhr stehen (`AnchorMenu.gml:34-36`). Ob Menüs im Koop pausieren sollen, ist eine Spielfrage. Die Lösung dafür ist Punkt 8b (zweite Welle).

### 3. Falscher Code: klare Meldung statt endlosem „Connecting...“
- **Was sie sieht:** „Invite code doesn't match. Ask the host for the code in their Co-op menu.“ Ist der Host nicht erreichbar: „Can't reach the farm. Check the address and that the host's game is open.“
- **Heute:**
  - Der Host lehnt still ab und schreibt das nur in seine Konsole (`RelayListener.cs:69-71`, `AcceptIfKey`).
  - Sie bekommt `connecting` mit „retrying in Ns“ (`RelayClient.cs:39, 72`).
  - Das Spiel zeigt Details nur bei `error` (`MpMenu.gml:343-346`).
- **Bauen:**
  - Der Host lehnt mit einem Grund-Byte ab (`Reject(data)`), sodass „falscher Code“ und „Sitzung voll“ (`RelayListener.cs:64-67`) unterscheidbar sind.
  - Der Client setzt bei `ConnectionRejected` `status: error` mit festem Schlüssel `wrong_code`. Die Mod übersetzt den Schlüssel über eng.toml.
  - Die Wartezeit zwischen Versuchen auf höchstens 10 s begrenzen (heute 1→30 s, `RelayClient.cs:32`).
  - Die Standard-Ziel-IP 127.0.0.1 (`MpMenu.gml:22`) erzeugt beim ersten Mal „unreachable“. Mit Punkt 1 wird die IP je Spielstand gemerkt.
- **Aufwand:** 2 h.
- **Risiko:** Gering. **Unbelegt:** ob LiteNetLib den Ablehnungsgrund so durchreicht.
- **Abhängigkeit:** Übergangslösung, bis Steam-Freunde den Code ersetzen (PLAN-STEAM.md:6).

### 4. Co-op-Reiter aufräumen und in Spielersprache
- **Was ihr seht:**
  - Ein Reiter „Co-op“ mit Status (mit Namen), Rolle und, nur beim Beitreten, „Host's address“ und „Invite code“.
  - Port und Sync interval stehen hinter „Advanced“.
  - Instance und Sync world sind nur im Labor sichtbar.
- **Heute:**
  - Acht Zeilen und vier Hinweise (`MpMenu.gml:501-524`), darunter „Needs mt-relay running.“ und „Instance: use p2…“ (eng.toml:32-35).
  - „Sync world“ aus macht das Beitreten kaputt (`MpDay.gml:15`).
  - Statustexte wie „Relay off“, „Connected (1 peer)“, „Error: {}“ (eng.toml:52-60).
- **Bauen:**
  - Kästchen „Advanced“. Instance und Sync world nur bei `debug_enabled` zeigen. Host-IP nur bei Rolle „Join“.
  - Neu zeichnen nach dem Umschalten mit den 5 Zeilen des Reiter-Handlers aus `SettingsMenu.gml:11-21`.
  - Texte in eng.toml nach der Tabelle unten tauschen, `note_relay`/`note_instance`/`note_join_code` entfernen.
  - Doppelten Titel „Multiplayer“ unter dem gleichnamigen Reiter streichen (`MpMenu.gml:508`).
- **Aufwand:** 1,5–2 h, dazu etwa 1 h für die Texte.
- **Risiko:**
  - Gering. Das MMAPI-Menü „Mod Configs“ zeigt weiter alles (eng.toml:62-68). Ob es bei euch installiert ist, ist **unbelegt**.
  - Breiten von 58–96 px (`MpMenu.gml:353-495`) erzwingen kurze Werte.
- **Abhängigkeit:** Die Leistungsarbeit legt den neuen Standard fürs Sync-Intervall fest (heute 3, `MpMenu.gml:33`, flüssig bei ihr erst bei 30). Danach fällt die Zeile ganz weg.

### 5. Relay unsichtbar und nur einmal
- **Was sie sieht:** Kein schwarzes Fenster mehr und kein Flackern von Status und Figur.
- **Heute:**
  - Das Relay ist ein Konsolenprogramm (`MistriaTogether.Relay.csproj:4`, ASCII-Banner `Program.cs:57-61`).
  - Die Windows-Anleitung empfiehlt Autostart *und* Doppelklick (LIES-MICH-WINDOWS.txt, Schritt 5).
  - Zwei Relays im Join-Modus: Das zweite wird mit „session full“ abgelehnt, versucht es weiter, löscht `remote.json` und überschreibt `mp_status.json` (`RelayClient.cs:72-76`).
- **Bauen:**
  - In `package.sh` den Windows-Build mit `-p:OutputType=WinExe` erzeugen. `Console.ReadKey` (`Program.cs:110`) steht schon in try/catch.
  - Eine benannte Mutex in `Program.cs` als Sperre gegen eine zweite Instanz.
  - Die Anleitung auf „nur Autostart“ ändern.
- **Aufwand:** etwa 2 h.
- **Risiko:** Gering. Ohne Fenster sind Relay-Fehler nur noch in der Statuszeile im Spiel sichtbar. Unter Windows ist das **nicht getestet**.
- Unter Linux ist es schon erledigt: Der Benutzerdienst `mistria-relay` läuft im Hintergrund (MODLOG.md, Eintrag 05.12.2026).

**Summe erste Welle: etwa 11–13 h.** Danach muss in einer normalen Sitzung niemand mehr ins Menü.

---

## Zweite Welle

### 6. Ladebildschirm beim Beitreten und jeden Morgen
- **Was sie sieht:**
  - Abblenden mit „Joining {name}'s farm…“, wieder einblenden, sobald die Welt da ist. Kein unerwartetes „Speichern abgeschlossen“.
  - Jeden Morgen „Waking up…“, statt dass die Welt mitten im Spiel ausgetauscht wird.
- **Heute:**
  - Die Welt kommt bis zu 20 s später (ANLEITUNG:147, `MpDay.gml:12`).
  - Sie wird in einem Frame angewendet (`MpWorld.gml:513-521`), danach folgt ein Sofort-Raumwechsel (`MpWorld.gml:452-475`, `set_instant(true)`).
  - Dazu erscheint ein Speicher-Toast (`MpWorld.gml:280` → `MpMenu.gml:276`).
  - Morgens wird die Welt mitten im Spiel getauscht (`MpDay.gml:155-163`).
- **Bauen:**
  - Zuerst `SCREEN_FADER.fade_out(FADE_SPEED_TRANSITION, callback)` (`ScreenFaderMenu.gml:34-50`) und die Welt im Callback anwenden.
  - Danach `set_instant(false)`, damit der Raumwechsel des Spiels selbst abblendet (`Taxi.gml:108-114`).
  - Der Text kommt als Knoten über dem Fader wie beim Speicherhinweis des Spiels (`LoadSequence.gml:64-72`, `AnchorLayer.AboveFader`) oder über `LOAD_SEQUENCE.start` (`LoadSequence.gml:23`).
  - Während der Wartezeit einen Toast über `create_notification` (`InfoToastsMenu.gml:121`) zeigen.
  - Den Speicher-Toast beim Beitritt unterdrücken.
- **Aufwand:** 3–4 h.
- **Risiko:**
  - Mittel. Ein Fehler beim Anwenden lässt den Bildschirm schwarz, deshalb das Einblenden in try/finally legen.
  - **Unbelegt:** ob das Spiel nach der Ankunft selbst wieder einblendet, und ob `create_notification` Mod-Text über `local.missing` annimmt (Muster `MpMenu.gml:557-560`).
- **Abhängigkeit:** Mit dem Koop-Intro abstimmen, ebenso mit `mp_world_is_busy` (`MpDay.gml:20-30`).

### 7. Partnerin mit Namen, Meldungen beim Kommen, Gehen und Verbindungsabbruch
- **Was ihr seht:**
  - Ein kurzes Namensschild, wenn die andere am selben Ort ist.
  - Die Toasts „{} joined your farm.“, „{} left the farm.“, „Lost connection to {}. Reconnecting…“ und „Back with {}“.
- **Heute:**
  - Der Name wird übertragen (`MpManager.gml:128`), aber nicht gezeigt (`obj_mp_ghost.gml:124-154`).
  - Die Figur verschwindet kommentarlos nach 180 Frames ohne Daten (`obj_mp_ghost.gml:38-41`).
  - Der Status wird nur bei offenem Einstellungsmenü gelesen (`MpMenu.gml:281-293`).
- **Bauen:**
  - Den Namen in `mp_update_ghost` speichern und im Draw mit `draw_text_with_color` zeichnen (`Anchor.gml:1208`). Farben nur aus der Spielpalette (`mmapi_bar.gml:40-44`).
  - Den Status in der Frame-Funktion abfragen. Bei Wechsel einen Toast über `create_notification` zeigen.
  - In der Doku „Mitspielerin“ bzw. den Namen statt „Geist“ schreiben (ANLEITUNG:146).
- **Aufwand:** 2–3 h für das Namensschild, dazu 1–2 h für die Toasts (Schätzung).
- **Risiko:**
  - Schrift, Skalierung und Lesbarkeit des Schilds sind **nicht getestet**.
  - In Szenen ausblenden.
- **Abhängigkeit:** Koop-Intro (beide Figuren in Szenen sichtbar).

### 8. Uhr auch bei Menüs des Hosts (Option b, nur wenn ihr das wollt)
- **Was ihr seht:** Ihre Uhr läuft weiter, wenn er Inventar oder Journal öffnet, wie in Stardew.
- **Bauen:**
  - Beim Host, solange nur ein Menü oder der Fensterfokus pausiert (keine Szene), die Uhr in der Mod-Frame-Funktion um `GAME_SECONDS_PER_FRAME` weiterzählen (Kopie von `Clock.gml:58`).
  - Ein Flag „Host pausiert“ mitsenden. Sie lässt dann ihre eigene Uhr laufen und springt nie zurück. Das Spiel selbst lehnt Rückwärtsschritte ab (`Clock.gml:42`).
- **Aufwand:** 2–3 h.
- **Risiko:**
  - Gering bis mittel. Ohnmacht um 2:00 wartet, bis keine Pause mehr aktiv ist (`Game.gml:814`).
  - **Unbelegt:** ob die Frame-Funktion während einer Pause läuft. `MpDay.gml:22` spricht dafür.
- **Abhängigkeit:** Leistungsarbeit (gleiche Frame-Funktion).

### 9. Story-Szenen: Hinweis, wenn sie nicht mitspielt
- **Was sie sieht:** Wo eine Szene nicht bei beiden läuft, wenigstens der Toast „{} watched a story event.“.
- **Heute:** Szenen werden still als gesehen übernommen, die Gegenstände kommen ohne Szene an (`MpWorld.gml:216-231`, `MpProgress.gml:461`).
- **Bauen:** Beim Übernehmen einer gesehenen Szene einen Toast zeigen. Einen Szenentitel gibt es im Spiel **unbelegt**, deshalb der allgemeine Text.
- **Aufwand:** etwa 1 h.
- **Abhängigkeit:** Die eigentliche Lösung (Szene bei beiden) läuft im Koop-Intro-Zweig. Nur ergänzen, was dort nicht abgedeckt ist.

### 10. Schlafen mit Namen
- **Was ihr seht:** „Waiting for {}…“ statt „Waiting...“, dazu der Toast „{} went to bed.“.
- **Heute:** `MpDay.gml:72`, eng.toml:41.
- **Aufwand:** unter 1 h.
- **Abhängigkeit:** `feat/bed` (Bett, Doppelbett, Abbrechen). Erst nach dem Zusammenführen einbauen.

### 11. Einrichtung auf ihrem Windows-PC per Doppelklick
- **Was sie sieht:** Einmal `Setup.bat` doppelklicken, danach ist nichts mehr sichtbar. Nach Spiel-Updates denselben Doppelklick wiederholen.
- **Heute:**
  - MOMI mit 200 MB und SmartScreen-Warnung (LIES-MICH:35-37).
  - MOMI nach jedem Update erneut ausführen (LIES-MICH:39).
  - Relay-Fenster und Firewall-Abfrage (LIES-MICH:44-45).
  - Autostart von Hand (LIES-MICH:48-51).
  - VERSION.txt von Hand vergleichen (LIES-MICH:92-93).
- **Bauen:**
  - `Setup.bat` ruft PowerShell mit `-ExecutionPolicy Bypass -File` auf, nur für diesen Prozess.
  - Das Skript findet das Spiel über `HKCU\Software\Valve\Steam\SteamPath` und `libraryfolders.vdf` (App 2142790).
  - Es sichert `%LOCALAPPDATA%\FieldsOfMistria\saves` mit Datum und kopiert nur den Ordner `Multiplayer` nach `<Spiel>\mods\`.
  - Es lädt MOMI 0.18.0 vom offiziellen GitHub-Release mit fester SHA256-Prüfung. MOMI wird nicht mitgeliefert, weil es über der 100-MB-Grenze von Proton Drive liegt.
  - Es führt die MOMI-CLI aus und prüft die Erfolgszeilen wie `deploy.sh`.
  - Es legt das Relay nach `%LOCALAPPDATA%\MistriaMultiplayer\`, erstellt eine Autostart-Verknüpfung und startet das Relay einmal.
  - `Unblock-File` nur auf das eigene Relay anwenden. Ein Deinstallationsskript gehört dazu.
  - Die Mod-Version im Handshake bzw. in `out.json` mitschicken. Bei Abweichung erscheint ein Hinweis im Spiel statt eines VERSION.txt-Vergleichs.
- **Ausdrücklich nicht:** Defender oder SmartScreen abschalten, Firewall-Regel für sie anlegen (sie verbindet nur nach außen), Steam-Startoptionen ändern, Registry außerhalb von HKCU anfassen, MOMI mitliefern.
- **Aufwand:** 4–6 h, dazu etwa 1 h für den Versionsabgleich (Schätzung).
- **Risiko:**
  - Hoch, weil kein Windows-Rechner zum Testen da ist. Wie die MOMI-CLI unter Windows das Spiel findet und mit der Tastenabfrage umgeht, ist **unbelegt**.
  - Ob ohne Firewall-Regel auch ihr Router mitspielt, ist **unbelegt**.
- **Abhängigkeit:** Punkt 5 (WinExe, Mutex) vorher. Steam-Plan prüfen, bevor viel Arbeit in den Weg über IP und Code fließt.

### 12. Sauberes Beenden
- **Was ihr seht:**
  - Der Host wird gefragt: „Close the farm? {} will be disconnected.“
  - Sie bekommt „{} closed the farm.“ mit „Back to title“ oder „Keep playing alone“.
- **Heute:**
  - Wer zum Titelbild geht, setzt still auf Off (`MpBoot.gml:46-52`).
  - Sie spielt dann in einer Kopie weiter, und ihr Fortschritt landet nur in ihrem Spielstand (ANLEITUNG:112).
- **Bauen:**
  - Für die Rückfrage `popup_creator` (`PopupMenu.gml:321`) nutzen.
  - Bei ihr ein Popup auslösen, wenn der Status von verbunden auf „Host weg“ wechselt. Das baut auf dem Status-Abfragen aus Punkt 7 auf.
- **Aufwand:** 2 h (Schätzung).
- **Risiko:** Gering bis mittel. Wo der Mod den Weg zum Titelbild abfangen kann, ist **nicht geprüft**.

### 13. Keine zusätzlichen Spielstände bei jedem Rollenwechsel
- **Was ihr seht:** Die Liste unter „Load Game“ wächst nicht.
- **Heute:** `exact_save_path(…, true, irandom(I32_MAX))` (`MpMenu.gml:266`, `SerdeUtils.gml:8-10`) legt bei jedem Wechsel eine neue `game-<id>-<zufall>.sav` an. Dass die Ladeliste dadurch wächst, ist **unbelegt** und nicht im Spiel geprüft.
- **Bauen:** Einen festen `save_ident` statt der Zufallszahl verwenden. Die eine Sicherung vor dem ersten Beitritt bleibt (`MpWorld.gml:280`).
- **Aufwand:** etwa 1 h, dazu ein Labortest.
- **Risiko:** Mittel, weil es um Spielstände geht. Vorher prüfen, dass die Sicherung vor dem Beitritt erhalten bleibt.

---

## Optional / später

- **Knopf „Co-op“ auf dem Titelbild.**
  - Gebaut in feat/titlecoop (docs/PLAN-TITLE-COOP.md). Berichtigung: Die Frame-Funktion läuft auf dem Titel NICHT (sie hängt an Game begin_step); der Knopf hängt an einem Anchor-Knoten (think-Callback), der auf `button_root` wartet. Rezept aus `TitleMenu.gml:299-312`.
  - Der Knopf öffnet ein Popup wie `TitleMenu.gml:402-408` und lädt dann wie „Continue“ (`TitleMenu.gml:357-362`).
  - Aufwand 5–8 h, mittleres Risiko: Tastatur- und Controller-Reihenfolge, Einblendung.
  - **Unbelegt:** wann MMAPI `ui.menu_opened` auslöst.
  - Nach Punkt 1 fast überflüssig, weil „Continue“ schon verbindet.
- **Eigenes Reitersymbol** statt des Gameplay-Symbols (`MpMenu.gml:543`). Gering, nur wenn es ein passendes Spielsymbol gibt.
- **Weitere Sprachen:**
  - Der Mechanismus funktioniert: `<lang>.toml` neben eng.toml, Rückfall auf Englisch (`MpLocale.gml:16-41`).
  - Etwa 1 h je Sprache. Sinnvoll erst, wenn ihr das Spiel in einer anderen Sprache spielt.
  - **Unbelegt:** ob MOMI neue Fiddle-Dateien für andere Sprachen als eng übernimmt.
- **Doku angleichen:** ANLEITUNG und LIES-MICH zitieren die Beschriftungen aus dem Spiel genau („Co-op“, „Invite code“), statt eigener Begriffe wie „Verbindungscode“, „Joinerin“ oder „Geist“. Das geht mit Punkt 4 einher.

---

## Was nicht geht, und warum

- **Das Spiel startet oder beendet das Relay nicht selbst.**
  - In den GML-Skripten von Spiel und MMAPI gibt es keine Funktion, die einen Prozess startet. Es gibt nur `steam_*`, `os_get_sha`, `os_get_version` und `environment_get_variable`. MMAPI vermerkt, dass sogar `draw_text` fehlt (`mmapi_bar.gml:49-52`).
  - Ersatz: Das Relay läuft dauerhaft im Hintergrund und folgt `mp_control.json` (`AutoRelay.cs:58-80`). Es tut nichts, solange die Rolle „Solo“ ist.
  - **Unbelegt:** ob das Spiel-Binary einen anderen Weg bietet (nicht untersucht, gesperrt).
  - Eine Steam-Startoption `wrapper %command%` ginge, müsste aber von Hand gesetzt werden. Nicht empfohlen.
- **Kein eigener Reiter im Journal bzw. Pausenmenü.** Journal-Reiter hängen an festen `Menu`-Werten (`JournalMenu.gml:25-47`, `fiddle/ui/journal_pages.toml`), und `spawn_menu` ist ein fester Switch (`Anchor.gml:90-138`). Der Co-op-Reiter bleibt in den Einstellungen (`MpMenu.gml:526-548`).
- **Kein Deutsch im Spiel.** Das Spiel kennt eng, spa, fra, jpn, kor, rus, zh-Hans und zh-Hant (`SettingsMenu.gml:1138-1143`). Die Sprachliste kommt aus der Engine (`SettingsMenu.gml:1175`). Wer auf Englisch spielt, empfindet englische Mod-Texte als eingebaut.
- **MOMI bleibt nötig.** Es lädt den Mod und muss nach Spiel-Updates erneut laufen (LIES-MICH:39). Punkt 11 macht daraus einen Doppelklick, entfernen lässt es sich nicht.
- **Ruckeln und Sync-Intervall** werden hier nicht gelöst. Das macht die Leistungsarbeit.

---

## Textvorschläge (Englisch wie im Spiel, `{}` = Name)

| Schlüssel (alt → neu) | Text |
|---|---|
| category / title | Co-op |
| subtitle | Play on one farm together. |
| row_mode → row_role | Farm: Solo / Open my farm / Join a farm |
| row_host_ip | Host's address |
| row_join_code | Invite code (Popup: „Invite code (ask the host)“) |
| status_relay_off | Co-op helper isn't running |
| status_hosting_waiting | Farm open, waiting for a friend |
| status_hosting | {} playing on your farm |
| status_connected_one | On {}'s farm |
| status_connecting | Looking for the farm… |
| neu: status_wrong_code | Invite code doesn't match. Ask the host for the code in their Co-op menu. |
| neu: status_unreachable | Can't reach the farm. Check the address and that the host's game is open. |
| neu: join_loading | Joining {}'s farm… |
| neu: toast_joined / toast_left | {} joined your farm. / {} left the farm. |
| neu: toast_reconnecting | Lost connection to {}. Reconnecting… |
| eod_waiting | Waiting for {}… |
| note_hard_save | A backup of your own farm is saved before you join. |
| note_relay, note_instance, note_join_code | entfernen bzw. hinter „Advanced“ |

---

Übersprungen: Ich habe nur die beiden Berichte, MODLOG.md:110-140 und die Zweig-Liste gelesen, keinen Code selbst geprüft und nichts gestartet. Die Zweige feat/bed, feat/intro und feat/romance sowie PLAN-STEAM.md habe ich über Zeile 6 hinaus nicht gelesen. Aufwände mit „Schätzung“ stammen von mir, nicht von den Analysten.

Risiken: Punkt 1 kann beim Alleinspielen ungewollt verbinden. Punkt 2 und Punkt 8 ändern das Pausenverhalten. Punkt 11 ist ohne Windows-Rechner ungetestet, und Punkt 13 betrifft Spielstände. Alle als unbelegt markierten Stellen brauchen einen Labortest.