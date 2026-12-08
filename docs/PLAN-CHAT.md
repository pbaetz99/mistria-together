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
  Enter schickt, Esc verwirft.
- **Gamepad: offen.** Die Zeile im Co-op-Reiter ist mit dem Gamepad erreichbar, das Textfeld braucht aber eine Tastatur
  (bzw. die Bildschirmtastatur von Steam). Prüfung mit echtem Gamepad und Steam Deck in S46.

## Anzeige

- Eingehende und eigene Nachrichten erscheinen als Hinweis-Toast des Spiels (`create_notification`):
  „Mia: …“ bzw. „You: …“. Kann gerade kein Toast erscheinen (Szene, Laden), warten höchstens 8 in einer Schlange.
- Ablehnungen sagen, was passiert ist und was zu tun ist („Message not sent: keep it to 120 characters.“ usw.).
  Solo sagt T nichts (dort ist T nur eine Taste).

## Grenzen (beide Seiten prüfen, der Empfänger traut dem Absender nicht)

| Grenze | Wert | Absender | Empfänger |
|---|---|---|---|
| Länge | 120 Zeichen (Zeichen, nicht Bytes) | Toast, nicht gesendet | still verworfen, Zähler |
| Zeichen | keine Steuerzeichen (C0, DEL, C1), keine unsichtbaren Formatzeichen (Nullbreite, Bidi, Zeilen-/Absatztrenner, BOM, weiches Trennzeichen), keine Surrogate, keine Privatnutzung, keine Tag-Zeichen, kein `</` (die Textsuche der Toasts macht daraus „MISSING“) | Toast | verworfen |
| Rate | 5 Nachrichten je 10 s | Toast „sending too fast“ | 10 je 10 s (gestaute Verbindung liefert in einem Schub), Rest verworfen |
| Regel | Schalter `chat` im Lobby-Block (Host bestimmt; ein älterer Host ohne Block = aus) | Toast „Chat is off…“ | verworfen |
| Partner | muss verbunden sein | Toast „Can't chat: … isn't connected.“ | – |

Ins Log geht beim Empfänger nur der Grund und ein Zähler (erste und jede 100. Verwerfung), nie Text oder Kennung.

## Verlauf

- Nur der Host schreibt, in `mod_data/<mod>/saves/<Stand>.chat.json` neben der Figurdatei des Stands (`MpFarmhand.gml`).
- Je Zeile `{ t, n, x }`: Zeit (Sekunden seit 1970, Ortszeit), Anzeigename, Text. **Keine Kennung in der Datei.**
- In der Sitzung (nur Speicher, höchstens 50 Zeilen) trägt eine Zeile zusätzlich die Absender-Kennung: heute `c:<16 hex>`
  (Installationskennung), mit S12/S17 der Schlüssel `s:` nach `PLAN-HOSTSAVE.md` Abschnitt 3.
- Obergrenze 200 Zeilen; die 201. Zeile macht die volle Datei zu `<Stand>.chat.1.json` (die ältere davor fällt weg) und
  beginnt eine neue. Beim Lesen wird jede Zeile erneut geprüft (Länge, Zeichen, Typen).
- Der Verlauf geht nie in Diagnose- oder Absturzberichte, nie ins Log und nie ins Repo (I8).

## Nicht dabei

Neue Paketart, Chat im Netzteil, Steam-Kennung `s:` (kommt mit S12/S17), Verlaufsansicht im Spiel, Gamepad-Texteingabe (S46).
