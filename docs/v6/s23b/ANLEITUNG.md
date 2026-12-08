# S23b: Mess-Abend zu zweit – Anleitung

Stand 08.12.2026. Vorbereitet, **Termin offen**. Der Mess-Proxy ist nie auf echtem Windows gelaufen (nur Wine und Proton-Labor).

## Für dich (Mitspielerin)

Die Datei, die du von mir bekommst, schreibt nur mit, wann das Spiel bei Steam nachfragt: Zahlen und Zeiten, kein Name,
keine Steam-Nummer, kein Ordner deines PCs. Am Spiel, an der Mod und an deinem Spielstand ändert sie nichts.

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

Klappt das Umbenennen nicht: in Steam Rechtsklick auf das Spiel › „Eigenschaften › Installierte Dateien › Dateien auf Fehler
überprüfen“. Steam legt seine eigene Datei zurück; lösch danach noch `steam_api64_orig` und `mt_measure`.

## Für den Host (Vorbereitung und Ablauf)

- **Bauen:** `make -C native/shim-windows test`, die Datei ist `native/shim-windows/build/measure/steam_api64.dll`. Sie passt
  nur zur `steam_api64.dll` des Spiels, gegen die sie gebaut wurde (`DEPOT=`, SHA256 in `native/shim-windows/install/known-originals.txt`).
  Nach einem Spiel-Update zuerst neu bauen.
- **Vorher prüfen:** Wert von Smart App Control aus S55. Ist es an, lädt Windows die unsignierte DLL nicht: Termin so nicht möglich.
- **Ablauf, je etwa eine Minute, Uhrzeit notieren** (das Log trägt nur beim Start eine Uhrzeit in UTC, danach Millisekunden):
  Titel › Spielstand laden (Ladebildschirm) › Pause-Menü › Fenster minimieren › Steam-Overlay öffnen (Umschalt+Tab) › Einladung
  über Steam annehmen (Callback 337) › über das Menü beenden. Zweiter Start: beenden über das Schließen-Kreuz.
- **Lesen:** Format im Kopf von `native/shim-windows/measure_proxy.c`. A0.3: Zeilen `cb id=1251|337`, `hb … calls= gap_max_us=`
  und `gap us=` je Phase. A0.7: Zeile `zip … handles= views=` (0 und 0 = `assets.zip` ist eine Sekunde nach dem Start frei) und
  die Reihenfolge `shutdown enter` (mit `thread=alive`), `shutdown done`, `detach` (mit `thread=gone`).
- **Keine Datei `mt_measure.log`:** Die DLL wurde nicht geladen (Windows hat sie blockiert) oder der Spielordner ist für das
  Spiel nicht beschreibbar. `initflat r=1`: Steam lief nicht oder `steam_api64_orig` fehlt (doppelte Endung `.dll.dll`?).
- **Nicht dabei:** Der Mess-Proxy ruft Steam nie selbst auf. Der aktive Teil von A0.4 (zehn Minuten Steam-Aufrufe aus einem
  zweiten Thread) und die Messung des Rückkanals auf echtem Windows brauchen einen eigenen Schritt.
