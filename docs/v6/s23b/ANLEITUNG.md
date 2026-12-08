# S23b: Mess-Abend zu zweit – Anleitung

Stand 08.12.2026. Vorbereitet, **Termin offen**. Der Mess-Proxy ist nie auf echtem Windows gelaufen (nur Wine und Proton-Labor).

## Für dich (Mitspielerin)

Die Datei, die du von mir bekommst, schreibt nur mit, wann das Spiel bei Steam nachfragt und ob es seine Datendatei noch
offen hält: Zahlen und Zeiten, kein Name, keine Steam-Nummer, kein Ordner deines PCs. Am Spiel, an der Mod und an deinem
Spielstand ändert sie nichts.

1. **Einbauen:** Klick in Steam mit rechts auf Fields of Mistria, wähle „Verwalten › Lokale Dateien durchsuchen“, häng dort an
   den Namen der Datei `steam_api64` ein `_orig` an (aus `steam_api64` wird `steam_api64_orig`) und kopiere meine Datei
   `steam_api64` in denselben Ordner.
2. **Spielen:** Starte das Spiel wie immer über Steam und spiel mit mir, bis ich sage, dass wir fertig sind.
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
  2. Lauf in der Windows-VM: `measure\FieldsOfMistria.exe measure` aus `build/t` ist dort grün (Plan S23b). Vorher nicht
     übergeben: Mit erzwungenem CFG, mit dem Defender und mit dem `ExitProcess` von Windows lief die DLL noch nie.
  3. SHA256 der Datei, die sie bekommt, im Laufbericht notieren und am Termin auf ihrem PC gegenprüfen
     (`(Get-FileHash steam_api64.dll -Algorithm SHA256).Hash`).
  4. SHA256 ihrer Original-DLL (`steam_api64_orig.dll` nach Schritt 1) steht in `native/shim-windows/install/known-originals.txt`.
     Steht er dort nicht: Spiel nicht starten, Rückbau, gegen ihre Version neu bauen. (Diesen Abgleich macht sonst `Setup-Shim.ps1`.)
- **Liegt bei ihr schon `steam_api64_orig`** (Proxy aus S10b eingerichtet): zuerst `Setup-Shim.ps1 -Action Uninstall`, sonst
  scheitert das Umbenennen in Schritt 1, und der Rückbau ließe den Proxy abgeschaltet zurück. `steam_api64_orig` darf nie selbst
  der Mess-Proxy sein (er riefe sich dann selbst auf).
- **Übergabe:** als ZIP, weil Mail- und Chat-Dienste eine einzelne DLL oft sperren. Ob Windows die Datei wegen der
  Herkunftsmarkierung aus dem Internet anders behandelt, ist nicht geprüft (VM-Lauf).
- **Ablauf, je etwa eine Minute, Uhrzeit notieren** (das Log trägt nur beim Start eine Uhrzeit in UTC, danach Millisekunden):
  Titel › Spielstand laden (Ladebildschirm) › Pause-Menü › Fenster minimieren › Steam-Overlay öffnen (Umschalt+Tab) › Einladung
  über Steam annehmen (Callback 337) › über das Menü beenden. Zweiter Start: beenden über das Schließen-Kreuz.
- **Callback 1251 kommt in diesem Ablauf nicht vor:** Er entsteht nur, wenn die Host-Seite über Steam an ihren PC sendet. Der
  Mess-Proxy sendet nie; einen Sender gibt es erst bei der Echtprobe S4 mit der Live-Version (`docs/STEAM-TEST.md`); soll
  1251 gemessen werden, bleibt der Mess-Proxy dabei eingebaut. Fehlt `cb id=1251` im Log, heißt das „nicht gemessen“, nie „rot“.
- **Lesen:** Format im Kopf von `native/shim-windows/measure_proxy.c`. A0.3: Zeilen `cb id=1251|337`, `hb … calls= gap_max_us=`
  und `gap us=` je Phase. A0.7: Zeile `zip … handles= views=` (0 und 0 = `assets.zip` ist eine Sekunde nach dem Start frei) und
  die Reihenfolge `shutdown enter` (mit `thread=alive`), `shutdown done`, `detach` (mit `thread=gone`).
- **Keine Datei `mt_measure.log`:** Die DLL wurde nicht geladen (Windows hat sie blockiert) oder der Spielordner ist für das
  Spiel nicht beschreibbar. `initflat r=1`: Steam lief nicht oder `steam_api64_orig` fehlt (doppelte Endung `.dll.dll`?).
- **Nicht dabei:** Der Mess-Proxy ruft Steam nie selbst auf. Der aktive Teil von A0.4 (zehn Minuten Steam-Aufrufe aus einem
  zweiten Thread) und die Messung des Rückkanals auf echtem Windows brauchen einen eigenen Schritt.
