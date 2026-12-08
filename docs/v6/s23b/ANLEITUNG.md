# S23b: Mess-Abend zu zweit – Anleitung

Stand 08.12.2026. Vorbereitet, **Termin offen**. Der Mess-Proxy ist nie auf echtem Windows gelaufen (nur Wine und Proton-Labor).

## Für dich (Mitspielerin)

Die Datei, die du von mir bekommst, schreibt nur mit, wann das Spiel bei Steam nachfragt und ob es seine Datendatei noch
offen hält: Zahlen und Zeiten, kein Name, keine Steam-Nummer, kein Ordner deines PCs. Am Spiel, an der Mod und an deinem
Spielstand ändert sie nichts.

1. **Einbauen:** Klick in Steam mit rechts auf Fields of Mistria, wähle „Verwalten › Lokale Dateien durchsuchen“, häng dort an
   den Namen der Datei `steam_api64` ein `_orig` an (aus `steam_api64` wird `steam_api64_orig`) und kopiere meine Datei
   `steam_api64` in denselben Ordner. **Starte das Spiel noch nicht.**
2. **Prüfen und spielen:** Wir vergleichen zuerst zusammen zwei Prüfnummern (ich sage dir am Telefon, wie), damit sicher ist,
   dass genau meine Datei bei dir liegt; danach startest du das Spiel wie immer über Steam und spielst mit mir, bis ich sage,
   dass wir fertig sind.
3. **Schicken:** Beende das Spiel und schick mir die Datei `mt_measure` aus demselben Ordner.

Siehst du Endungen wie `.dll` oder `.log` hinter den Namen, lass sie stehen und tippe sie nicht selbst.

**Startet das Spiel nicht** oder meldet sich Windows mit einer Warnung: nichts bestätigen, den Rückbau machen und mir Bescheid
geben. Dein Spiel läuft danach wie vorher.

### Rückbau (am selben Abend)

Spiel beenden, dann im selben Ordner: `steam_api64` und `mt_measure` löschen und `steam_api64_orig` wieder in `steam_api64`
umbenennen. Damit ist alles wie vorher, auf deinem PC bleibt nichts zurück.

Klappt das Umbenennen nicht oder hat Steam das Spiel seit dem Einbau aktualisiert: nichts umbenennen, sondern in Steam
Rechtsklick auf das Spiel › „Eigenschaften › Installierte Dateien › Dateien auf Fehler überprüfen“. Steam legt seine eigene
Datei zurück; lösch danach noch `steam_api64_orig` und `mt_measure`.

## Für den Host (Vorbereitung und Ablauf)

- **Bauen:** `make -C native/shim-windows test`, die Datei ist `native/shim-windows/build/measure/steam_api64.dll`. Sie passt
  nur zur `steam_api64.dll` des Spiels, gegen die sie gebaut wurde (`DEPOT=`, SHA256 in `native/shim-windows/install/known-originals.txt`).
  Nach einem Spiel-Update zuerst neu bauen.
- **Vor der Übergabe, alle vier Punkte:**
  1. Wert von Smart App Control aus S55. Ist es an, lädt Windows die unsignierte DLL nicht: Termin so nicht möglich.
  2. Lauf in der Windows-VM: `measure\FieldsOfMistria.exe measure` und `measure\harness.exe foreign` aus `build/t` sind dort
     grün (Plan S23b). Vorher nicht
     übergeben: Mit erzwungenem CFG, mit dem Defender und mit dem `ExitProcess` von Windows lief die DLL noch nie.
  3. SHA256 der Datei, die sie bekommt, **vor** dem VM-Lauf im Laufbericht notieren und genau diese Datei übergeben: Ein neuer
     Bau trägt die Bauzeit und hat einen anderen SHA256.
  4. SHA256 ihrer Original-DLL (`steam_api64_orig.dll` nach Schritt 1) steht in `native/shim-windows/install/known-originals.txt`.
     Steht er dort nicht: Spiel nicht starten, Rückbau, gegen ihre Version neu bauen. (Diesen Abgleich macht sonst `Setup-Shim.ps1`.)
- **Am Termin, vor ihrem ersten Start (ihr Schritt 2):** beide Prüfnummern auf ihrem PC ablesen lassen und vergleichen, erst dann
  startet sie. Im Ordnerfenster des Spiels `powershell` in die Adresszeile tippen, Enter, dann
  `(Get-FileHash steam_api64.dll -Algorithm SHA256).Hash` (muss der notierte Wert aus Punkt 3 sein) und
  `(Get-FileHash steam_api64_orig.dll -Algorithm SHA256).Hash` (muss in `known-originals.txt` stehen, Punkt 4). Stimmt eine nicht:
  nicht starten, Rückbau.
- **Liegt bei ihr schon `steam_api64_orig`** (Proxy aus S10b eingerichtet): zuerst `Setup-Shim.ps1 -Action Uninstall`, sonst
  scheitert das Umbenennen in Schritt 1, und der Rückbau ließe den Proxy abgeschaltet zurück. `steam_api64_orig` darf nie selbst
  der Mess-Proxy sein (er riefe sich dann selbst auf).
- **Übergabe:** als ZIP, weil Mail- und Chat-Dienste eine einzelne DLL oft sperren. Ob Windows die Datei wegen der
  Herkunftsmarkierung aus dem Internet anders behandelt, ist nicht geprüft (VM-Lauf).
- **Ablauf, je etwa eine Minute, Uhrzeit notieren** (das Log trägt nur beim Start eine Uhrzeit in UTC, danach Millisekunden):
  Titel › Spielstand laden (Ladebildschirm) › Pause-Menü › Fenster minimieren › Steam-Overlay öffnen (Umschalt+Tab) › Einladung
  über Steam annehmen (Callback 337) › über das Menü beenden. Zweiter Start: beenden über das Schließen-Kreuz.
- **Callbacks 1251 und 337 misst dieser Abend voraussichtlich nicht.** Mit der Live-Version führt das Relay den Steam-Verkehr,
  ein eigener Prozess (`relay/MistriaTogether.Relay/Steam/`: `SteamFlat.cs`, `SteamInviteListener.cs`); dort kommen 1251 und 337
  an. Ob Steam sie zusätzlich in die Pumpe des Spiels legt, ist nicht bekannt: Steht `cb id=1251` oder `cb id=337` im Log, kam
  der Callback auch im Spiel an; fehlt die Zeile, heißt das „nicht gemessen“, nie „rot“. Sicher messbar werden beide im
  Spielprozess erst mit dem Netzteil im Prozess (S12). Vom Gate A0.3 liefert der Abend damit die Abstände der Hook-Aufrufe.
- **Das Relay läuft an diesem Abend über den Mess-Proxy:** Es lädt die `steam_api64.dll` aus dem Spielordner. In jedem Prozess
  außer dem Spiel reicht der Mess-Proxy nur durch und schreibt nichts (Harness-Fall `foreign` im Ordner `measure`). Lässt sich
  `steam_api64` beim Rückbau nicht löschen, läuft das Relay noch: erst beenden.
- **Echtprobe S4 erst nach dem Rückbau:** S4 prüft die unveränderte Live-Version (`docs/STEAM-TEST.md`); mit eingebautem
  Mess-Proxy liefe ihr Relay über ihn, und für 1251 bringt er dort nichts.
- **Lesen:** Format im Kopf von `native/shim-windows/measure_proxy.c`. A0.3: Zeilen `cb id=1251|337`, `hb … calls= gap_max_us=`
  und `gap us=` je Phase. A0.7: Zeilen `zip … handles= views=` und die Reihenfolge `shutdown enter` (mit `thread=alive`), `shutdown done`, `detach` (mit `thread=gone`).
  Die erste `zip`-Zeile kommt eine Sekunde nach dem Laden der DLL (`at_ms` zählt ab dort, nicht ab dem Titel); 0 und 0 heißt,
  `assets.zip` ist frei. Danach fragt der Mess-Proxy alle 5 s weiter (solange etwas offen ist, je Sekunde) und schreibt nur, wenn
  sich die Antwort ändert: keine weitere `zip`-Zeile = bis zum Beenden nie wieder offen gesehen, auch nicht beim Laden des
  Spielstands. Es ist eine Stichprobe; ein Öffnen und Schließen zwischen zwei Abfragen sieht sie nicht.
- **Keine Datei `mt_measure.log`:** Die DLL wurde nicht geladen (Windows hat sie blockiert) oder der Spielordner ist für das
  Spiel nicht beschreibbar. `initflat r=1`: Steam lief nicht oder `steam_api64_orig` fehlt (doppelte Endung `.dll.dll`?).
- **Nicht dabei:** Der Mess-Proxy ruft Steam nie selbst auf. Der aktive Teil von A0.4 (zehn Minuten Steam-Aufrufe aus einem
  zweiten Thread) und die Messung des Rückkanals auf echtem Windows brauchen einen eigenen Schritt.
