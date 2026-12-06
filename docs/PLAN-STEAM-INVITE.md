# Plan: Freunde über Steam einladen („Invite to game“ / „Join Game“)

Stand 06.12.2026, Zweig `feat/steam-invite` (Basis `release/5.2-beta3`, Version 5.2.0-beta3.1). Nur ein Plan, noch kein Code.
Baut auf `docs/PLAN-STEAM.md` (Transport, SRP-Handshake) und `docs/STEAM-TEST.md` (Zwei-PC-Probe) auf.

Wunsch des Nutzers: seine Partnerin per Steam einladen können, wie in anderen Spielen. Er klickt in der Freundesliste auf
„Zum Spiel einladen“, sie klickt „Beitreten“, ihr Spiel fragt „Join Max's farm?“, und sie ist verbunden, ohne Adresse und ohne Code abzutippen.

Kennzeichnung: **(ungeprüft)** heißt: kann nur der Zwei-PC-Test zeigen, hier nicht belegt. Alles ohne diese Marke ist aus dem Code
oder aus den Exporten der Steam-Bibliothek des Spiels (`nm -D`) belegt. Nichts davon wurde auf diesem PC gegen Steam gelaufen.

## Kurz gesagt

1. **Gastgeber-Relay** setzt, solange es mit Steam hostet, die Rich-Presence-Schlüssel `connect` und `status` und löscht sie beim Beenden.
   Der Wert von `connect` ist für alle Freunde sichtbar und enthält deshalb **kein Geheimnis** (nur Versionsmarke und seine SteamID).
2. **Einladen im Spiel:** im Co-op-Reiter eine Zeile „Invite a Steam friend“. Das Relay schreibt die Freundesliste in eine kleine Datei,
   das Spiel zeigt sie, die Wahl geht als Zeilennummer zurück, das Relay ruft `InviteUserToGame` auf. Die Einladung trägt eine
   **Einmal-Marke** (Token) im privaten Teil: nur die eingeladene Person bekommt sie, Steam liefert sie ihr zu.
3. **Ihre Seite:** ihr Relay hält Steam offen, solange ihr Spiel läuft (neuer Wartemodus bei Rolle „off“ und gesetztem Steam-Kästchen).
   Klickt sie auf Beitreten, kommt `GameRichPresenceJoinRequested_t` (Id 337) **in ihrem Relay** an. Das Relay legt `steam_invite.json` ab,
   das Spiel zeigt das Fenster „Join {}'s farm?“. „Join“ setzt Rolle join über Steam, festgelegt auf den Einladenden.
4. **Code:** Einladung aus dem Spiel (mit Token) braucht keinen Code. Der Weg über die Steam-Oberfläche (öffentliches `connect`, ohne Token)
   braucht den Code einmal. Ein „ohne Code für alle Freunde“-Modus entfällt (siehe Entscheidung E5). Der SRP-Handshake bleibt unverändert,
   nur das Geheimnis, aus dem sein Schlüssel kommt, ist je Gast der Code oder die Einmal-Marke.
5. **Kalter Start** (ihr Spiel ist zu): Steam startet es mit dem Connect-String, den die Mod nicht lesen kann. Rückfall: ihr Relay liest nach dem Start
   `GetLaunchCommandLine` (ungeprüft). Greift das nicht, klickt sie nach dem Start nochmal auf Beitreten (Spiel läuft dann, Weg wie in Punkt 3).

Aufwand: Phase 0 (Sondierung) 0,5 Tag, Phase 1 (Anzeige und Beitritt) 1,5 Tage, Phase 2 (Einladen im Spiel mit Token) 1 Tag, Phase 3 (Texte, Doku,
Zwei-PC-Test) 0,5 Tag plus Testzeit zu zweit.

## Entscheidungen auf einen Blick

| Nr | Frage | Entscheidung | Warum |
|----|-------|--------------|-------|
| E1 | Wer setzt Rich Presence? | Das Relay (nicht das Spiel, es gibt dort keinen Steam-Aufruf für die Mod) | Das Relay meldet sich schon als AppID 2142790 an. Wirkt „Join Game“ so? **(ungeprüft)** |
| E2 | Was steht in `connect`? | `momi1 <SteamID64 des Gastgebers>`, nie Code, nie Token | Der Wert ist für alle Freunde lesbar |
| E3 | Wie lädt der Nutzer im Spiel ein? | Neue Zeile im Co-op-Reiter, Liste über Datei, `InviteUserToGame` aus dem Relay | Nur das Relay hat Steam |
| E4 | Wie kommt die Antwort zu ihr? | Callback 337 im Wartemodus ihres Relays; Rückfall `GetLaunchCommandLine` | Callback geht an den Prozess mit Steam-Verbindung **(ungeprüft)**, ob das Relay als „Spiel“ zählt |
| E5 | Code? | Token pro Einladung (10 Minuten, einmal, an ihre SteamID gebunden). Ohne Token: Code wie heute. Kein Modus „ohne Code“ | Wer „Join Game“ klicken kann, wäre sonst jeder Freund des Gastgebers |
| E6 | Neue Einstellung? | Nein. Das vorhandene Steam-Kästchen gilt auch bei Rolle „off“ („Get Steam invites“) | Kleinste Änderung |
| E7 | Mehrere Steam-Sitzungen? | Nein. Eine Sitzung zur Zeit, der Wartemodus weicht, bevor join/host startet | Zwei `SteamAPI_Init` im selben Prozess brechen beim Shutdown |
| E8 | Lobbys? | Nein | Aufrufergebnisse (Call Results) sind nicht gebunden, Aufwand ohne Nutzen |
| E9 | Overlay-Einladung (Shift+Tab) | Nur als Versuch E1 im Test, nicht als Funktion | Das Spiel hat keinen Connect-String, das Relay hat kein Overlay **(ungeprüft)** |
| E10 | Protokolländerung? | Nein. Handshake-Bytes bleiben (Hello 17 Byte), nur die Schlüsselwahl auf dem Gastgeber ändert sich | Altes und neues Relay sprechen weiter miteinander |

## Was es schon gibt (belegt)

- Die Spiel-Bibliothek `libsteam_api.so` exportiert die nötigen Flat-API-Funktionen: Zugriff `SteamAPI_SteamFriends_v018` und
  `SteamAPI_SteamApps_v009` sowie die `ManualDispatch`-Funktionen (`nm -D`). Gebunden in `Steam/SteamFlat.cs` sind sie noch nicht; es
  fehlen `SetRichPresence`, `ClearRichPresence`, `InviteUserToGame`, `GetFriendPersonaState`, `GetLaunchCommandLine` und der Apps-Zugriff.
  Gebunden wird wie bisher mit `Fn("...")` aus der Bibliothek des Spiels. Auf Windows gilt `steam_api64.dll` (gleiche Namen, **ungeprüft**
  auf dieser Seite, weil die DLL hier nicht vorliegt).
- `SteamworksApi.RunCallbacks()` verteilt `ManualDispatch`-Rückrufe nach `callback.Id` (1251 nimmt Sitzungen von Freunden an, 1252 wird protokolliert).
  Id 337 kommt als neuer `case` dazu: `GameRichPresenceJoinRequested_t` = `CSteamID` (8 Byte) plus `char[256]`, zusammen 264 Byte.
- Das Relay hält Steam nur, solange das Spiel lebt (`SteamSetup.GameAlive`: `out.json` oder `mp_control.json` jünger als 30 s; Freigabe 60 s nach Spielende).
  Steam zählt das Relay als Teil des Spiels und beendet es mit dem Spiel (Befund in `STEAM-TEST.md`).
- Gastgeber: `SteamHostListener` (Hello, Auth, Ping, Bye, `Allowed()` = angepinnter Partner oder Freund) mit SRP-6a, Schlüssel `RelayProtocol.KeyFor(joinCode)`,
  Sperre nach 5 falschen Auth. Gast: `SteamClientLink` mit `SteamFriendFinder.Pick` (explizit `--partner`) und `SteamPartnerPin` (`steam_partner.txt`).
- Dateikanäle im Ordner `mp_dir()`: `mp_control.json` (Mod → Relay: `mode, ip, port, join_code, steam, seq`), `mp_status.json`, `out.json`, `remote.json`.
  Auslösedateien (`file_exists`/`file_delete`) wie in `MpWorld.gml` 540 bis 590.
- Mod: `MpPresence.gml` hat `mp_presence_popup` (Zurück = links, Interagieren = rechts), `mp_presence_closed_popup` (Sperre, wenn ein Menü offen ist) und
  `mp_presence_off()`; `MpBoot.gml` kehrt bei Rolle off früh zurück (`fc` zählt dann nicht, Zeitmessung nur mit `current_time()`).
  Listen: `create_options_popup`; Hinweise: `create_notification`. Texte: `eng.toml`.

## Ungeklärt: Verhalten von Steam (alles ungeprüft)

Diese Punkte entscheiden über das Gelingen und stehen deshalb in Phase 0 als Messung, bevor Oberfläche gebaut wird:

- U1 Erscheint „Join Game“ bei Freunden, wenn nur das Relay `connect` gesetzt hat, und „Invite to Game“ in der Freundesliste des Gastgebers?
- U2 Läuft die Rich Presence je Konto und App geteilt zwischen Spiel und Relay (zwei Prozesse, dieselbe AppID)? Das Spiel könnte eigene Werte setzen
  oder `ClearRichPresence` rufen und unsere damit überschreiben.
- U3 Kommt Id 337 im Relay an, wenn das Spiel läuft, weil Steam den Rückruf an alle Prozesse mit dieser AppID liefert, oder nur an einen (das Spiel)?
- U4 Liefert Steam bei einer Einladung (`InviteUserToGame`) den dort mitgegebenen Connect-String in 337, getrennt vom öffentlichen `connect`?
- U5 Kalter Start: gibt `GetLaunchCommandLine` im später gestarteten Relay die Kommandozeile zurück, mit der Steam das **Spiel** gestartet hat?
- U6 Wird `status` ohne `steam_display` in der Freundesliste als Text angezeigt?
- U7 Wie lange darf eine Einladung liegen (Steam-Toast, Chat-Eintrag), und wird sie ausgeliefert, wenn ihr Spiel erst später startet?

## Ablauf und Entscheidungen im Einzelnen

### 1. Rich Presence beim Gastgeber (Frage 1)

- Beim Start der Steam-Tür (`SteamHostListener` nach erfolgreichem Aufbau, also dort, wo das Relay schon `SteamAPI_Init` hat) setzt es
  `connect = "momi1 <MyId>"` und `status = "Hosting a farm"` (Englisch, kurz, nicht von Mod-Texten abhängig).
- Es löscht beide Schlüssel im `finally` des Listeners (dort werden schon Peers getrennt und die Runtime freigegeben) und beim Schließen der
  `SteamDoor` (Steam-Kästchen aus). `ClearRichPresence` löscht alle Schlüssel; das ist hier gewollt, weil das Relay der Einzige ist, der sie setzt
  (**U2 ungeprüft**: setzt das Spiel selbst welche, löscht das auch die).
- Ob „Join Game“ und „Invite to Game“ dadurch erscheinen: laut Steamworks-Doku bestimmt der Schlüssel `connect` den Eintrag „Join Game“ in der Freundesliste.
  Für „Invite to Game“ in der Liste des Gastgebers ist die Doku weniger klar. **(ungeprüft, U1)**
- Die Einladung aus dem Spiel (Punkt 2) hängt nicht von U1 ab; sie ist der verlässliche Weg. Rich Presence ist der Bonus „wie in anderen Spielen“.
- Wer mit Steam hostet, ist für Freunde als „beitretbar“ sichtbar. Beitritt gelingt trotzdem nur mit Code oder Token (SRP). Wer das nicht will,
  schaltet das Steam-Kästchen aus; ein eigener Schalter nur für die Anzeige wird nicht gebaut (E6).

### 2. Einladen im Spiel (Frage 2)

**Mod** (nur Rolle host mit Steam-Kästchen an, im Co-op-Reiter, gleiche Stelle wie die übrigen Zeilen):

1. Zeile „Invite a Steam friend“. Gedrückt öffnet sie `create_options_popup` mit den Namen aus `steam_friends.json`. Ohne Datei oder leer
   (Steam aus): Hinweis „No Steam friends online“ statt Liste.
2. Wahl schreibt `steam_invite_req.json` = `{"rev": <rev der Liste>, "index": <Zeile>, "seq": <hochzählend>}`. **Keine SteamID geht durch GML**:
   64-Bit-IDs verlieren in GML-Zahlen (Double) Stellen, deshalb Zeilennummer plus Listenstand.
3. Rückmeldung liest die Mod aus `steam_invite_ack.json` = `{"seq": n, "ok": true|false, "name": "Anna", "why": "..."}` (Abruf alle 500 ms über `current_time()`, höchstens 5 s)
   und zeigt „Invite sent to Anna.“ oder „Couldn't invite Anna. …“.

**Relay** (im Pump-Takt von `SteamHostListener`, ohne neuen Thread):

1. Alle 15 s `steam_friends.json` = `{"rev": n, "friends": [{"name": "...", "online": true, "playing": true}]}` aus `Friends()` (neu: `Online` aus `GetFriendPersonaState`).
   Reihenfolge: zuerst Freunde mit unserem Spiel, dann übrige Online-Freunde, Namen alphabetisch; höchstens 30 Einträge. `rev` steigt nur, wenn sich die Liste ändert.
   Namen durch `SteamWire.CleanName`. Offline-Freunde werden nicht gelistet (Einladung an Offline-Freunde ist bei Steam ohne Nutzen **(ungeprüft)**).
2. Findet es `steam_invite_req.json` (und löscht sie danach): `rev` muss zur letzten geschriebenen Liste passen, sonst `ack ok=false why=stale`.
   Dann erzeugt es einen Token (16 Zufallsbyte, `RandomNumberGenerator`), legt `{id, token, ablauf = jetzt + 10 min}` in einen Speicher
   (`Dictionary<ulong, PendingToken>`, je Freund höchstens ein Token, neuer überschreibt alten) und ruft
   `InviteUserToGame(id, "momi1 <MyId> <token hex>")`. Der Rückgabewert `false` (Steam aus, kein Freund) wird `ack ok=false`.
3. Der Token steht nur im Speicher des Relays und in der Steam-Einladung. Er steht in **keiner Datei** und im Log höchstens gekürzt (erste 4 Zeichen).

Warum der Token in der Einladung sicher genug ist: `InviteUserToGame` sendet den String nur an die eine eingeladene Person (anders als `connect`, das alle Freunde sehen).
Zusätzlich ist er an ihre SteamID gebunden, 10 Minuten gültig und nach dem ersten erfolgreichen Beitritt verbraucht. **(U4 ungeprüft)**

### 3. Ihre Seite (Frage 3)

**Wann hat ihr Relay Steam?** Nur bei laufendem Spiel (heutige Regel, bleibt). Neu: auch bei Rolle „off“, wenn das Steam-Kästchen an ist.
Dazu zwei kleine Dinge:

- Die Mod schreibt bei Rolle off und Steam-Kästchen an alle 10 s die Datei `mp_alive` (Zeitstempel, über `current_time()`; in `mp_presence_off()`).
  `SteamSetup.GameAlive` zählt sie zu den Lebenszeichen (`out.json`, `mp_control.json`, `mp_alive`). Ohne Steam-Kästchen wird sie nicht geschrieben:
  dann hält das Relay Steam wie bisher nicht und ihr Spiel zeigt nichts.
- `AutoRelay` startet bei `mode = off`, `steam = true` und lebendem Spiel einen **Wartemodus** (`SteamInviteListener`): `SteamRuntime.Acquire`, Rückrufe pumpen,
  Sitzungsanfragen von Freunden annehmen (wie bisher Id 1251), auf `JoinRequested` warten. Er gibt Steam frei, wenn das Spiel weg ist oder die Rolle wechselt,
  und **bevor** `host` oder `join` ihre Sitzung öffnen (E7).

**Was kommt bei ihr an, an wen?** Klickt sie in Steam „Join Game“ oder die Einladung an, liefert Steam `GameRichPresenceJoinRequested_t` (Id 337) mit der SteamID des
Freundes und dem Connect-String. **Wohin genau, wenn Spiel und Relay beide „das Spiel“ sind: U3.** Das ist die größte Unbekannte; deshalb gibt es zwei Rückfälle.

Drei Wege, geordnet, alle landen im selben Zustand „Einladung liegt vor“:

| Weg | Wann | Zustand |
|-----|------|---------|
| A Rückruf 337 im Wartemodus | Spiel läuft, Relay hat Steam | Standardweg. Connect-String parsen (`momi1 <id> [<token>]`) |
| B `GetLaunchCommandLine` beim Öffnen des Wartemodus | Spiel war zu, Steam hat es mit dem Connect-String gestartet | Nur wenn die Zeile mit `momi1 ` beginnt (U5 ungeprüft) |
| C Sie klickt erneut „Join Game“, nachdem das Spiel läuft | A und B scheitern | Dann ist es wieder Weg A |

Sicherheit am Rand: Der Connect-String wird als **Eingabe von außen** behandelt (Länge höchstens 255, genau Versionsmarke `momi1`, ID als Dezimalzahl, Token genau 32 Hexzeichen,
sonst verwerfen). Er legt nie fest, **wer** der Gastgeber ist, ohne dass der Handshake das bestätigt: der SRP-Handshake bindet beide SteamIDs, und
das Relay prüft vorab, dass der absendende Freund aus dem Rückruf (`m_steamIDFriend`) und die ID im String gleich sind. Stimmt das nicht, wird die Einladung verworfen.
Nicht-Freunde: 337 kommt nur von Freunden; trotzdem prüft das Relay `IsFriend`.

**Das Fenster im Spiel:**

1. Relay schreibt `steam_invite.json` = `{"seq": n, "from": "Max", "token": true|false}` (Name über `NameOf` und `CleanName`; **kein Token in der Datei**).
   Es hält die Einladung (Gastgeber-ID, Token, Ablauf 10 min) im Speicher (`InviteStore` im `AutoRelay`).
2. Die Mod fragt bei Rolle off `steam_invite.json` alle 1000 ms ab (`current_time()`), nur wenn kein Menü offen ist (`mp_presence_closed_popup`). Gleiche Einladung (`seq`) nur einmal.
3. Fenster über `mp_presence_popup`: Titel „Join {}'s farm?“, Zurück „Not now“ (links), Interagieren „Join“ (rechts); Texte siehe unten.
4. „Not now“: Mod löscht `steam_invite.json`; Relay verwirft die Einladung, sobald die Datei fehlt.
5. „Join“: Mod setzt Rolle join, Steam an und schreibt `mp_control.json` wie heute, mit einem neuen Feld `"invite": <seq>`. Das Relay (`AutoRelay`) beendet den Wartemodus,
   startet die Join-Sitzung über Steam und nimmt **Gastgeber = ID der Einladung** (statt `SteamFriendFinder`), schlüsselt mit Token (falls da) oder Code.
   Nach erfolgreichem Accept wird die Gastgeber-ID in `steam_partner.txt` angepinnt (vorhandenes `SteamPartnerPin`).
   Ohne `invite` im `mp_control.json` ändert sich nichts am bisherigen Verhalten.
6. Hat die Einladung keinen Token und ist ihr Code-Feld leer, zeigt das Fenster den Zusatz „You'll need {}'s join code.“; nach „Join“ erscheint die vorhandene Meldung `wrong_code` samt Zeile zum Eintragen.

### 4. Code und Token (Entscheidung E5)

| Fall | Schlüsselquelle | Eingabe nötig |
|------|-----------------|---------------|
| Einladung aus dem Spiel (Token) | Token (128 Bit) statt Code | keine |
| „Join Game“ in Steam (öffentliches `connect`) | Code | Code einmal, danach gespeichert |
| Beitritt wie bisher (Adresse und Code oder Steam und Code) | Code | wie bisher |

- Host-Auswahl des Schlüssels: Der Gastgeber kennt die SteamID des Absenders schon beim Hello. Liegt für diese ID ein gültiger, unverbrauchter Token vor, wird dessen Schlüssel
  (`RelayProtocol.KeyFor(tokenHex)`) verwendet, sonst der des Codes. Ein Hello mit abgelaufenem Token fällt auf den Code zurück, nicht auf „ohne“.
  Der Token wird erst beim erfolgreichen Accept verbraucht; scheitert die Auth, bleibt er bis Ablauf (der Nutzer darf es erneut klicken). Die Sperre nach 5 falschen Auth gilt weiter, auch für Token-Versuche.
- Warum nicht „angepinnt plus Freund reicht“: Dann könnte jeder Freund des Gastgebers per „Join Game“ ohne Geheimnis hinein. Der Token ist die Zustimmung des Gastgebers im Einzelfall.
  Ein Modus „Partnerin nie nach Code fragen“ wäre denkbar, aber nur als ausdrückliche Wahl des Gastgebers; **nicht Teil dieses Plans** (zurückgestellt).
- Der Token hat 128 Bit Zufall, der Handshake (SRP) macht Raten außerhalb des Netzes unmöglich; ein Mitschnitt der Einladung braucht Zugriff auf Steams Verkehr.
- Der Code geht weiter nie über Steam. Das gilt auch für den Token außerhalb der Einladung: er steht nicht in `connect`, nicht in Dateien, nicht im Log.

## Dateikanäle (Neu)

| Datei | Richtung | Inhalt | Wann gelöscht |
|-------|----------|--------|---------------|
| `steam_friends.json` | Relay → Mod | `{rev, friends[{name, online, playing}]}` | beim Beenden des Hostens, beim Start (veraltet) |
| `steam_invite_req.json` | Mod → Relay | `{rev, index, seq}` | Relay nach dem Lesen |
| `steam_invite_ack.json` | Relay → Mod | `{seq, ok, name, why}` | Mod nach dem Lesen, Relay beim Start |
| `steam_invite.json` | Relay → Mod | `{seq, from, token}` | Mod bei Antwort, Relay nach 10 min und beim Start |
| `mp_alive` | Mod → Relay | Zeitstempel (nur Dateizeit zählt) | nie (nur die Dateizeit ist wichtig) |
| `mp_control.json` | Mod → Relay | wie bisher plus `invite` (Zahl, optional) | wie bisher |

Alle Dateien klein, ohne Geheimnisse; sie liegen im bekannten `mp_dir()`. Das Relay prüft jede gelesene Datei (Länge, Typen) wie die vorhandenen Kanäle; Fehler heißt Datei ignorieren und löschen, nie abstürzen.

## Änderungen je Datei

Relay (`relay/MomiMpRelay`):

- `Steam/SteamFlat.cs`: Bindungen `SetRichPresence`, `ClearRichPresence`, `InviteUserToGame`, `GetFriendPersonaState`, `GetLaunchCommandLine`, Zugriff `SteamApps_v009`;
  Konstante `GameRichPresenceJoinRequestedCallback = 337`.
- `Steam/ISteamApi.cs`: `SetRichPresence(key, value)`, `ClearRichPresence()`, `InviteUserToGame(id, connect)`, `LaunchCommandLine()`, Ereignis `JoinRequested(ulong friend, string connect)`;
  `SteamFriend` bekommt `Online` (Standardwert false, damit bestehende Aufrufe weiter passen).
- `Steam/SteamworksApi.cs`: Umsetzung; `case 337` in `RunCallbacks` (Struktur 264 Byte, `CleanName` nicht nötig, der String wird geparst, nicht angezeigt).
- `Steam/SteamInvite.cs` (neu, klein): Connect-String bauen und parsen, `PendingTokens` (Ablauf, Einmalnutzung, Bindung), `InviteStore`. Rein, gut testbar.
- `Steam/SteamHostListener.cs`: Rich Presence setzen und löschen; Friends-Datei schreiben; Anfrage-Datei lesen und einladen; Schlüsselwahl je Hello (Token oder Code).
- `Steam/SteamInviteListener.cs` (neu): Wartemodus (Acquire, Pump, `JoinRequested` → `InviteStore` + `steam_invite.json`, Weg B beim Öffnen).
- `Steam/SteamClientTransport.cs`: bei Einladung den Gastgeber direkt wählen (statt `SteamFriendFinder`), Schlüssel aus Token oder Code; Pin nach Accept.
- `Steam/SteamSetup.cs`: `GameAlive` zählt `mp_alive`.
- `Modes/AutoRelay.cs`: Wartemodus bei `off` + `steam`; Wechsel Wartemodus → join/host sequenziell; `invite`-Feld auswerten.
- `Models/RelayMessages.cs`: `RelayControl.Invite` (optional) im `RelayControlJsonConverter`.
- `Program.cs`: nur die Verdrahtung des Wartemodus; keine neue Kommandozeile.
- Tests: `FakeSteam.cs` wächst mit der Schnittstelle (Rich-Presence-Wörterbuch, Einladungsliste, `RaiseJoinRequested`).

Mod (`mod/`, nur Spiel-Teil):

- `gml/MpMenu.gml`: Zeile „Invite a Steam friend“ (nur Rolle host + Steam an); das vorhandene Steam-Kästchen auch bei Rolle off, dort mit dem Text „Get Steam invites“;
  Hilfsfunktionen zum Lesen der Friends-Datei und Schreiben der Anfrage; `deulo_mp_write_control` schreibt `invite`, wenn gesetzt.
- `gml/MpPresence.gml`: in `mp_presence_off()` `mp_alive` schreiben und `steam_invite.json` abfragen; neues Fenster `mp_steam_invite_popup` (aus `mp_presence_popup`); Antwort-Hinweis aus `steam_invite_ack.json`.
- `fiddle/deulo_multiplayer_locale/eng.toml`: neue Texte (unten).
- Keine Änderung an `MpBoot.gml`, `manifest.json` oder Versionsmakro nötig (kein Protokollwechsel). Wer das Paket bauen will, beachtet `tools/package.sh` (Manifest und `DEULO_MP_VERSION` müssen gleich bleiben).

Doku: `relay/README.md` (Abschnitt „Steam transport“), `tests/lab/TESTS.md` (neuer Block S5 „Einladung über Steam“, noch nicht gelaufen), `docs/STEAM-TEST.md` (Verweis auf die Schritte unten), `docs/LIES-MICH-WINDOWS.txt` (ein Satz: Steam-Kästchen auch bei „off“ setzen, um Einladungen zu bekommen).

## Texte im Spiel (Englisch, kurz, Verb zuerst)

| Stelle | Text |
|--------|------|
| Zeile Co-op (host) | „Invite a Steam friend“ |
| Titel der Liste | „Invite a friend“ |
| Eintrag spielt gerade | „{name} (in game)“ |
| Liste leer | „No Steam friends online“ |
| Hinweis nach Versand | „Invite sent to {name}.“ |
| Hinweis bei Fehler | „Couldn't invite {name}. Check that Steam is running.“; bei `stale`: „The list changed. Open it again.“ |
| Kästchen bei Rolle off | „Get Steam invites“ |
| Fenster Titel | „Join {name}'s farm?“ |
| Fenster Text | „{name} invited you over Steam. Your game will load their farm.“ |
| Zusatz ohne Token, ohne Code | „You'll need {name}'s join code.“ |
| Zurück / Interagieren | „Not now“ / „Join“ |

`{name}` kommt aus `CleanName`; die Mod kürzt auf die Breite der Zeile wie bei anderen Namen.

## Phasen

0. **Sondierung (0,5 Tag, ohne Oberfläche):** Relay-Spur für Steam-Ereignisse. Bindungen und `JoinRequested` bauen, jeden Rückruf mit Id und Größe protokollieren (`[STEAM] cb id=...`),
   Rich Presence setzen, `GetFriendRichPresence("connect")` des Gastgebers auf der anderen Seite auslesen, `GetLaunchCommandLine` beim Start protokollieren.
   Zuerst mit `steam-probe` (AppID 480, siehe `STEAM-TEST.md`), falls sich die Probe so erweitern lässt; sonst mit dem Spiel (AppID 2142790). Ausgang: U1 bis U7 beantwortet, **Entscheidung, welche Wege tragen**.
1. **Anzeige und Beitritt (1,5 Tage):** Rich Presence beim Gastgeber, Wartemodus, Callback, `steam_invite.json`, Fenster, `invite` im Beitritt, Pin. Tests mit Fake.
2. **Einladen im Spiel mit Token (1 Tag):** Friends-Datei, Anfrage und Ack, Token-Speicher, Schlüsselwahl im Host-Listener, Zeile im Menü.
3. **Texte, Doku, Zwei-PC-Test (0,5 Tag plus Testzeit):** `eng.toml`, README, TESTS.md S5, Test unten.

Reihenfolge ist wichtig: Fällt U3 negativ aus (Rückruf erreicht das Relay nicht), bleibt Weg B oder eine Einladung ohne Steam-Klick als Notlösung: die Einladung geht zusätzlich als
Nachricht über das bestehende `ISteamNetworkingMessages` (neues Byte 0x17 „Invite“ mit Token) an ihr Relay im Wartemodus. Das ist **nicht** Teil des Plans, solange A oder B tragen;
nur vermerkt, weil die Bytes 0x10 bis 0x16 belegt sind und 0x17 frei ist.

## Tests (ohne Steam, auf diesem PC erlaubt)

Relay mit dem Fake (`FakeSteamNetwork`, `FakeSteamApi`), keine echte Steam-Anmeldung, keine Ports 7777/7778, nur Scratch-Ordner und Scratch-Ports:

- Connect-String: bauen und parsen, Müll, zu lang, falsche Version, Token mit falscher Länge, ID nicht numerisch.
- Rich Presence: gesetzt beim Hosten, gelöscht beim Beenden, beim Schließen der Tür und bei Steam aus; nichts gesetzt ohne Steam.
- Friends-Datei: Reihenfolge, Obergrenze 30, `rev` steigt nur bei Änderung, Namen bereinigt.
- Einladung: Anfrage mit passendem `rev` ruft `InviteUserToGame` mit String ohne Code; falscher `rev` gibt `stale`; Rückgabe false gibt `ok=false`.
- Token: Einmalnutzung, Ablauf (Zeit-Fake), Bindung an die ID, neuer Token überschreibt alten, scheiternde Auth verbraucht ihn nicht, Sperre nach 5 greift auch hier, Token steht in keiner Datei und nicht im Log.
- Gastgeber nimmt Hello von der eingeladenen Person mit Token-Schlüssel an und mit falschem Schlüssel nicht; ohne Token gilt der Code wie bisher (Regression).
- Wartemodus: `JoinRequested` mit gültigem String schreibt `steam_invite.json`; ungültig oder ID ≠ Absender wird verworfen; Steam wird freigegeben, wenn das Spiel weg ist; kein Steam-Zugriff ohne `mp_alive`.
- `AutoRelay`: Wechsel Wartemodus → join mit `invite` nimmt den Gastgeber der Einladung; ohne `invite` unverändert.
- Mod: `tools/gmlcheck.sh /home/baetz/.cache/mistria-wt/steaminvite` (nur Funktionen, die Spiel oder MMAPI kennen, `current_time()` mit Klammern).
- Bau und Prüfung: `dotnet build -c Release` und `dotnet test` im Ordner `relay`; danach `dotnet publish` für `win-x64` und `linux-x64` (wie `tools/package.sh`).
- Labor (`tests/lab`): nur Regression (Rolle host/join über UDP unverändert); nichts davon meldet sich bei Steam. Das Labor-Relay darf nie mit `--steam` laufen.

## Zwei-PC-Test (nur mit dem Nutzer, zwei Steam-Konten, zwei Spielkopien)

Nie auf dem PC des Nutzers starten, solange er spielt. Vorbereitung: beide Konten sind Steam-Freunde; PC A (Gastgeber, Nutzer) und PC B (sie, Windows); gleiche Paketversion auf beiden
(Ausgabe von `tools/package.sh`); Relays von Hand mit sichtbarem Fenster oder Log (`MomiMpRelay-mit-Fenster.exe`); Steam-Kästchen auf beiden an; ihr Code-Feld leer, außer wo vermerkt.
Bei jedem Schritt: Uhrzeit, Erwartetes, Beobachtetes in die Tabelle am Ende von `STEAM-TEST.md` schreiben.

**T0 Sondierung (Phase 0), mit `steam-probe --appid 480` oder dem Spiel**
1. A und B starten Steam und das Probe-Programm/Relay mit der Phase-0-Spur.
2. A setzt `connect = "momi1 <id>"`; B liest `GetFriendRichPresence("connect")` aus und protokolliert es (U1/U2).
3. B öffnet in Steam die Freundesliste, Rechtsklick auf A: gibt es „Join Game“? Bildschirmfoto. Gibt es bei A, Rechtsklick auf B, „Invite to Game“? Bildschirmfoto.
4. A ruft `InviteUserToGame(B, "momi1 <id> test")` auf; B klickt Einladung oder „Join Game“; B protokolliert Id und Inhalt jedes Rückrufs (U3/U4). Erwartung: Id 337 mit dem Connect-String.
5. B schließt das Probe-Programm, klickt „Join Game“ erneut, startet es, liest `GetLaunchCommandLine` (U5).

**T1 Anzeige beim Gastgeber (Phase 1)**
1. A: Spiel, Rolle host, Steam-Kästchen an, Farm laden. B: nur Steam, Spiel zu.
2. B sieht in Steam bei A „Join Game“ und den Text „Hosting a farm“ (U1, U6). Bildschirmfoto.
3. A stellt Rolle auf off oder das Kästchen aus. Innerhalb von etwa einer Minute verschwindet „Join Game“ bei B.
4. A bleibt im Spiel, verliert Steam (Steam beenden) und startet es neu: Anzeige kommt zurück oder bleibt aus; Beobachtung notieren.

**T2 Beitritt mit laufendem Spiel**
1. B startet das Spiel, Rolle off, Kästchen „Get Steam invites“ an, Relay läuft. Relay-Log zeigt Wartemodus offen (nach höchstens 40 s).
2. A hostet. B klickt in Steam „Join Game“ bei A.
3. Erwartung: im Log von B `cb id=337`, in B im Spiel erscheint „Join Max's farm?“ (Zeit bis zum Fenster notieren, Ziel unter 5 s).
4. B wählt „Not now“: nichts passiert, keine Verbindung. Dann erneut „Join Game“, B wählt „Join“: kein Code gespeichert, also Meldung wegen Code (Fall ohne Token). Code eintragen, erneut: Beitritt gelingt, Welt lädt (Zeit notieren, Ziel unter 15 s).

**T3 Beitritt bei geschlossenem Spiel (kalter Start)**
1. B beendet das Spiel (nach T2) und wartet, bis das Relay Steam freigibt (höchstens 2 Minuten). B darf nicht „spielt“ in Steam zeigen.
2. A hostet. B klickt „Join Game“. Steam startet das Spiel. Frage: erscheint nach dem Start das Fenster ohne weiteren Klick (Weg B, U5)? Zeit notieren.
3. Erscheint es nicht: B klickt nach dem Start nochmal „Join Game“; das Fenster muss kommen (Weg A). Das Ergebnis entscheidet, ob die Doku den Zwei-Klick-Satz braucht.

**T4 Einladung aus dem Spiel mit Token (Phase 2), ihr Code-Feld leer**
1. A: Spiel läuft, Rolle host, Steam an. B: Spiel läuft, Rolle off, Kästchen an.
2. A öffnet Co-op, „Invite a Steam friend“, wählt B. Erwartung: Hinweis „Invite sent to …“ bei A (unter 5 s); Steam zeigt B eine Einladung.
3. B nimmt die Einladung in Steam an. Erwartung: Fenster „Join Max's farm?“ **ohne** den Satz zum Code; „Join“ lädt die Welt ohne Eingabe. Zeit notieren.
4. Danach prüfen: `steam_partner.txt` bei B enthält die ID von A; keine Datei und kein Log enthält den Token (Suche nach seinem Anfang).
5. B klickt dieselbe Einladung nochmal (Verlauf der Steam-Chatnachricht): Beitritt scheitert oder fällt auf den Code zurück, nicht auf „ohne“.
6. A lädt B nochmal ein und wartet 11 Minuten, B nimmt erst dann an: Token abgelaufen, Beitritt nur mit Code.
7. Fehlerfälle: A beendet Steam und lädt ein: Hinweis „Couldn't invite …“; Liste ändert sich zwischen Öffnen und Wahl (zweites Konto kommt online): „The list changed.“

**T5 Wenn möglich: drittes Konto C (Freund von A)**
1. C klickt „Join Game“ bei A (öffentliches `connect`): C kommt ohne Code nicht hinein; fünf falsche Codes lösen die Sperre aus; A und B sind nicht betroffen.

**T6 Aufräumen bei Spielende**
1. B beendet das Spiel im Wartemodus: Relay gibt Steam spätestens nach 60 s frei, Steam zeigt B nicht mehr „spielt“; Relay endet oder wartet (wie bisher). Auf Windows und auf Linux prüfen, wenn beide vorhanden sind.
2. A beendet das Spiel: „Join Game“ bei A verschwindet innerhalb von etwa einer Minute (Steam beendet das Relay mit dem Spiel; Presence wird dann nicht von uns, sondern von Steam geräumt, U2).

**E1 Versuch Overlay** (nicht Teil der Funktion): A drückt im Spiel Shift+Tab, Freunde, Rechtsklick auf B: erscheint „Invite to Game“, und wenn ja, was bekommt B (kein Connect-String zu erwarten)? Nur notieren.

**Zurück zum alten Stand:** Relay und Mod der Vorversion einspielen; die neuen Dateien (`steam_*.json`, `mp_alive`) sind harmlos und können gelöscht werden.
Hilft das nicht: Steam-Kästchen aus; ohne Steam läuft alles wie bisher über UDP.

## Gesamtliste: Ungeprüft

1. U1 bis U7 oben (Steams Verhalten bei `connect`, geteilter Rich Presence, Ziel von Id 337, Einladungs-String in 337, `GetLaunchCommandLine` nach kaltem Start, `status` ohne Token, Haltbarkeit der Einladung).
2. Dass Steam das Relay (gleiche AppID, anderer Prozess) bei Rich Presence als „das Spiel“ behandelt, auch auf Windows; bisher belegt nur, dass es „spielt“ anzeigt (`STEAM-TEST.md`).
3. Namen der Flat-API-Funktionen in `steam_api64.dll` (hier nur Linux-Bibliothek geprüft) und die genaue Größe von `GameRichPresenceJoinRequested_t` (264 Byte laut Struktur, vor dem Einbau mit der Spur gegenprüfen).
4. Ob das Spiel selbst Rich Presence setzt oder löscht (Wechselwirkung mit unserem Eintrag).
5. Ob das Fenster im Spiel in die Zeile passt und wie es mit Zeitlupe, Zwischensequenzen und offenem Menü zusammenarbeitet (Sperre über `mp_presence_closed_popup`, Optik im Spiel prüfen, Bildschirmfoto).
6. Wie lange die Steam-Einladung beim Empfänger sichtbar bleibt (Token gilt 10 Minuten, Einladung kann kürzer oder länger leben).
7. Dass der Wartemodus das Beenden von Steam nicht verlangsamt und bei Rolle off keine Last erzeugt (Wartezeit der Pumpe zwei bis vier Mal je Sekunde reicht).

## Risiken, Rücknahme

- Rich Presence von zwei Prozessen (Spiel und Relay): bei Streit zeigt Steam, was zuletzt gesetzt wurde. Folge: „Join Game“ erscheint nicht oder verschwindet; die Einladung aus dem Spiel bleibt davon unberührt.
- Der Wartemodus hält Steam bei Rolle off offen; gleiche Regel wie heute für host/join (nur bei lebendem Spiel), deshalb kein neues Anmelderisiko. Er läuft nur mit Steam-Kästchen an.
- Nicht eingeladene Freunde sehen bei einem Gastgeber mit Steam „Join Game“. Beitritt braucht Code oder Token (SRP, Sperre nach 5). Wer das nicht will, schaltet das Kästchen aus.
- Kein Protokollwechsel: Relays beider Seiten dürfen verschiedene Versionen haben; fehlende neue Dateien werden ignoriert.

Zurückgestellt (nicht gebaut, jederzeit nachrüstbar): Modus „Partnerin ohne Code“ nach ausdrücklicher Wahl des Gastgebers, Einladung als Netzwerknachricht (0x17) als Notlösung für U3,
Lobbys, Steam-Overlay-Einladung, Friends-Liste mit Suche oder mehr als 30 Einträgen, Anzeige in Steams Freundesliste mit Lokalisierungsschlüssel (`steam_display`).

Übersprungen und Risiko (eine Zeile): kein Modus ohne Code, kein Notweg über 0x17, keine Lobbys, kein Overlay, keine eigene Anzeige-Einstellung; Risiko: alles an Steams Verhalten (U1 bis U7) ist nur im Zwei-PC-Test belegbar, deshalb steht Phase 0 vor jeder Oberfläche.
