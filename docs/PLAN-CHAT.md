# Chat zwischen beiden Spielern (S52)

Stand 08.12.2026. Code: `mod/gml/MpChat.gml`, Tests: `tests/gml/chat.test.js`, Laborlauf: `tests/lab/runs/2026-12-08-s52.md`.
Vorgaben: Plan v6 Abschnitt S52, Invariante I8, `docs/PLAN-HOSTSAVE.md` Abschnitt 3, Regel-Schalter nach `docs/PLAN-LOBBY.md` 4.1.

## Transport

- Ereignis `chat` über `mp_emit_event({ k: "chat", x: <Text> })`, keine eigene Paketart, kein Chat im Netzteil.
- Der Empfänger nimmt es in `mp_apply_one_event` (`MpMutations.gml`) an; `mp_ev_person_once` kennt `chat`, damit ein
  erneutes Abspielen der Ereignisse nach einer Weltkopie keine Nachricht doppelt zeigt.

## Eingabe

- Taste **T** in der Welt, solange die Figur frei läuft (`PlayerState.Default`, kein Popup, Spielkonsole zu).
- Zeile **„Send a message (T)“** im Co-op-Reiter (Einstellungen), darüber der Schalter **„Allow chat“**.
- Das Feld ist das Textfeld des Spiels wie beim Adressfeld (`mt_text_popup`), nur breiter (260 statt 120 UI-Pixel).
  Nur Enter bzw. der Knopf „Confirm“ schickt. Esc, die Zurück-Taste des Gamepads (B) oder jedes andere Schließen verwirft den
  Entwurf (das Spiel ruft den Rückruf bei jedem Schließen mit Text auf, `anchor_utils.gml:815`). Auf Steam Deck / Big Picture
  gibt es keinen Knopf; dort schickt das Schließen der Steam-Tastatur.
- **Gamepad: offen.** Die Zeile im Co-op-Reiter ist mit dem Gamepad erreichbar, das Textfeld braucht aber eine Tastatur
  (bzw. die Bildschirmtastatur von Steam). Prüfung mit echtem Gamepad und Steam Deck in S46.

## Anzeige

- Eingehende und eigene Nachrichten erscheinen als Hinweis-Toast des Spiels (`create_notification`):
  „Mia: …“ bzw. „You: …“. Höchstens 3 Chat-Toasts stehen zugleich am Bildschirm (ein Toast bleibt 240 Frames, etwa 4 s;
  das Spiel stapelt Toasts ohne Obergrenze), höchstens 3 warten (Szene, Laden). Was darüber hinausgeht, steht nur in Sitzung
  und Verlauf, nicht als Toast.
- Heißt die Gegenseite wie man selbst (gleich in jeder Schreibung) oder so, dass ihre Zeile wie das eigene Echo aussähe
  („You“), zeigt der Toast „Your partner“.
- Lange Wörter bricht der Toast mitten im Wort um (Labor: 120 × „W“ = 7 Zeilen, breiteste 144 von 149 px). Text in spitzen
  Klammern (`<c=red>`, `<b>`, `<3`) erscheint wörtlich, die Textsuche wertet ihn nicht aus.
- Ablehnungen sagen, was passiert ist und was zu tun ist („Message not sent: keep it to 120 characters.“ usw.).
  Solo sagt T nichts (dort ist T nur eine Taste).

## Grenzen (beide Seiten prüfen, der Empfänger traut dem Absender nicht)

| Grenze | Wert | Absender | Empfänger |
|---|---|---|---|
| Länge | 120 Zeichen (Zeichen, nicht Bytes) | Toast, nicht gesendet | still verworfen, Zähler |
| Zeichen | Positivliste: ASCII ohne Steuerzeichen, Latin-1 und Latin Extended-A (ohne weiches Trennzeichen), U+2010–U+2026 (Striche, Anführungszeichen, Aufzählungspunkt, Auslassung), €. Alles andere (Steuer- und Formatzeichen, Bidi, kombinierende Zeichen, Emoji, andere Schriften) ist abgelehnt, ebenso `</` (die Textsuche der Toasts macht daraus „MISSING“). Alle 342 erlaubten Zeichen haben in der Spielschrift eine Breite über 0 (Labor 08.12.2026) | Toast | verworfen |
| Rate | 5 Nachrichten je 10 s | Toast „sending too fast“ | 10 je 10 s (gestaute Verbindung liefert in einem Schub), Rest verworfen |
| Regel | Schalter `chat` im Lobby-Block (Host bestimmt; ein älterer Host ohne Block = aus) | Toast „Chat is off…“ | verworfen |
| Partner | muss verbunden sein | Toast „Can't chat: … isn't connected.“ | – |

Ins Log geht beim Empfänger nur der Grund und ein Zähler (1., 10., 100. und 1000. Verwerfung je Grund), nie Text oder Kennung.
Die Absender-Kennung der Gegenseite wird nur als `c:` plus 16 Hex-Zeichen übernommen, sonst `c:?`.

Erkennen, dass die Gegenseite weg ist (Relay aus, Partner auf dem Titel), dauert einige Sekunden (Labor: 7 s bzw. unter 25 s).
In dieser Zeit geht eine Nachricht noch in die Ereignisliste und erscheint als „You: …“.

## Verlauf

- Nur der Host schreibt, in `mod_data/<mod>/saves/<Stand>.chat.json` neben der Figurdatei des Stands (`MpFarmhand.gml`).
- Je Zeile `{ t, n, x, w }`: Zeit (Sekunden seit 1970, Ortszeit), Anzeigename, Text, `w` = wer schrieb (0 Host, 1 Gast;
  macht Zeilen bei gleichen Namen unterscheidbar). **Keine Kennung in der Datei.**
- In der Sitzung (nur Speicher, höchstens 50 Zeilen) trägt eine Zeile zusätzlich die Absender-Kennung: heute `c:<16 hex>`
  (Installationskennung), mit S12/S17 der Schlüssel `s:` nach `PLAN-HOSTSAVE.md` Abschnitt 3.
- Obergrenze 200 Zeilen; die 201. Zeile macht die volle Datei zu `<Stand>.chat.1.json` (die ältere davor fällt weg) und
  beginnt eine neue. Beim Lesen wird jede Zeile erneut geprüft (Länge, Zeichen, Typen).
- Geschrieben wird über `<Stand>.chat.json.tmp` und Umbenennen (wie `mt_fh_write`). Eine vorhandene, aber nicht lesbare Datei
  (abgeschnitten) wird beim ersten Schreiben zu `.chat.1.json` statt überschrieben.
- Der Verlauf geht nie in Diagnose- oder Absturzberichte, nie ins Log und nie ins Repo (I8). `.gitignore` und
  `tools/check-names.sh names` sperren `*.chat.json`, `*.chat.1.json` und die tmp-Datei.
- Außerhalb des Verlaufs: Wie jedes Ereignis steht eine Nachricht im Klartext in `momi_mp/out.json` (Absender) und
  `momi_mp/remote.json` (Empfänger), bis die Bestätigung sie kürzt; bricht die Verbindung vorher ab, bleibt sie dort liegen.
  Diese Dateien gehen nicht in Diagnose- oder Absturzberichte (`DiagReporter.cs`, `CrashReporter.cs`).

## Nicht dabei

Neue Paketart, Chat im Netzteil, Steam-Kennung `s:` (kommt mit S12/S17), Verlaufsansicht im Spiel, Gamepad-Texteingabe (S46),
eigener Stummschalter für die Joinerin (der Toast-Deckel begrenzt eine Flut auf 3 Toasts; den Chat abschalten kann der Host),
frei belegbare Taste statt T.
