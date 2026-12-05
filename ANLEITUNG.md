# Anleitung: zu zweit spielen

Du bist der Host. Deine Welt ist die gemeinsame Welt. Deine Freundin (die Joinerin) spielt mit ihrer eigenen Figur
in deiner Welt. Ihr braucht jeder eine eigene Kopie von Fields of Mistria auf Steam. Nur privat nutzen.

**Stand: 05.12.2026.** Getestet wurde mit zwei Spielen auf einem einzigen PC. Ein Test über zwei echte Rechner
steht noch aus. Punkte mit „nicht getestet“ sind gebaut, aber noch nie in einem Test gelaufen. Den genauen Stand
findest du in `BESTANDSAUFNAHME.md`.

## 1. Vorbereitung auf beiden Rechnern

1. Spiel bei Steam kaufen und installieren, jeder auf seinem eigenen Konto.
2. Beide spielen dieselbe Version des Spiels (den gleichen Build). Steam-Updates erst nach Absprache zulassen.
3. Das Spiel einmal starten und wieder beenden. So entsteht der Ordner mit den Spielständen.

## 2. Sicherung der Spielstände (vor der ersten Sitzung)

Ein Spielstand ist eine gespeicherte Partie. Vor dem ersten Beitritt legt das Spiel bei ihr automatisch einen
festen Stand ihrer eigenen Welt an. Trotzdem vorher selbst kopieren, als Rückversicherung. Beide machen das.

- Linux: `cp -a ~/.local/share/FieldsOfMistria/saves ~/saves-sicherung`
- Windows (nicht getestet): Ordner `%LocalAppData%\FieldsOfMistria\saves` im Explorer kopieren.

## 3. MOMI und den Mod installieren

MOMI (Mods of Mistria Installer) ist ein Programm, das Mods ins Spiel einbaut. Du brauchst Version 0.18.0.

1. MOMI 0.18.0 laden: https://github.com/Garethp/Mods-of-Mistria-Installer/releases
   Linux: Datei `ModsOfMistriaInstaller-linux` (Fenster) oder `ModsOfMistriaInstaller-cli-linux` (Konsole).
   Windows: `ModsOfMistriaInstaller.exe` (Fenster) oder die `-cli`-Datei (Konsole).
2. Den Mod-Ordner `Multiplayer` an die richtige Stelle legen. Der Ordner muss direkt `Multiplayer` heißen, nicht
   verschachtelt.
   - Du: den Mod von Nexus Mods (Nummer 802) herunterladen und entpacken.
   - Sie: den Ordner `dist/Multiplayer` aus dem Paket kopiert bekommen.
   - Linux: `~/mistria-mods/Multiplayer`
   - Windows (nicht getestet): `...\Fields of Mistria\mods\Multiplayer`, also neben `FieldsOfMistria.exe`.
3. MOMI starten und „Install“ klicken.
4. Spiel starten. In den Einstellungen muss der Reiter „Multiplayer“ da sein.

Nach jedem Spiel-Update fehlt der Mod meistens. Dann MOMI erneut starten.

## 4. Relay starten

Das Relay ist ein kleines Hilfsprogramm. Es verbindet die beiden Spiele über das Netz. Es braucht keine
Eingaben, es folgt den Einstellungen im Spiel. Ihr startet es vor dem Spiel und lasst es offen, solange ihr spielt.

Das fertige Relay liegt im Paket `dist/`. Du brauchst dafür kein .NET.

- Linux: Im Ordner `dist/relay-linux` ein Terminal öffnen und `./MomiMpRelay` eingeben. Startet es nicht, zuerst
  `chmod +x MomiMpRelay` eingeben.
- Windows (nicht getestet): `dist\relay-windows\MomiMpRelay.exe` doppelklicken.

Das Relay nutzt den Netzkanal UDP Port 7777.


Auf dem Host-PC (Linux) startet das Relay automatisch als Benutzerdienst `mistria-relay` (seit 05.12.2026,
`systemctl --user status mistria-relay`). Unter Windows: Verknüpfung zu `MomiMpRelay.exe` in den Ordner `shell:startup`
legen.
## 5. Im Spiel einstellen

Das musst du bei jedem Spielstart tun, auch nach dem Laden deines Spielstands. Der Modus wird nicht gespeichert.
Den Verbindungscode dagegen speichert das Spiel.

Einstellungen, Reiter „Multiplayer“:

- **Mode** (Modus): Jeder Klick schaltet weiter: Off, Host, Join, Off.
  - Du: Host.
  - Sie: Join.
- **Host IP** (nur sie): die Adresse deines PCs. Im Heimnetz ist das die Adresse im lokalen Netz, übers Internet
  die VPN-Adresse (siehe Abschnitt 6).
- **Join code** (Verbindungscode, beide): Denselben Code eintragen und im Fenster bestätigen. Legt ihr euch
  vorher fest.

So läuft eine Sitzung ab:

1. Du: Relay starten, Spiel starten, deinen Spielstand laden, Modus auf Host stellen.
2. Sie: Relay starten, Spiel starten, ihren Spielstand laden, Modus auf Join stellen, Host IP und Code eintragen.
3. Sie bekommt deine Welt. Das dauert kurz. Ihre Figur, ihr Inventar, ihre Werkzeuge und Fertigkeiten bleiben ihre.
4. Zum Schluss erst das Spiel schließen, dann das Relay.

Falscher oder fehlender Code: Dein Relay schreibt „wrong join code“, und sie kommt nicht hinein.

## 6. Netz

Es gibt zwei Wege.

- **Gleiches Heimnetz** (WLAN oder Kabel am selben Router): Auf deinem PC den Port UDP 7777 in der Firewall
  (Schutzprogramm für Verbindungen) für das lokale Netz freigeben. Nicht getestet: zwei echte Rechner im
  Heimnetz.
- **Übers Internet nur mit VPN.** Ein VPN verbindet eure PCs über einen verschlüsselten Tunnel, ohne dass ihr
  etwas am Router ändern müsst. Passende Programme sind Tailscale oder WireGuard. Nicht getestet. Für Tailscale:
  1. Tailscale auf beiden PCs installieren und mit demselben Konto anmelden. Oder du gibst dein Gerät für sie frei.
  2. Auf deinem PC die Tailscale-Adresse ablesen. Sie beginnt meist mit `100.`.
  3. Diese Adresse trägt sie im Spiel als „Host IP“ ein.

Keine Portweiterleitung im Router einrichten. Die Verbindung ist nicht verschlüsselt. Der Verbindungscode hält
Fremde im gleichen Netz ab, ersetzt aber kein VPN.

## 7. Schlafen und Tagesende

Ihr geht beide schlafen. Wer zuerst im Bett liegt, sieht beim Tagesende „Waiting...“ statt „Next Day“ und wartet,
bis der andere auch schläft. Wer um 2:00 Uhr noch wach ist, wird ohnmächtig und hat die üblichen Nachteile. Danach
startet der neue Tag bei beiden, und ihre Welt wird durch deine ersetzt.

- Ist einer nicht verbunden, wartet niemand.
- Die Versandkiste zahlt einmal, in die gemeinsame Kasse.
- Gegenstände am Boden bleiben über Nacht liegen, bei beiden.
- Ihr Spielstand wird nach jedem Tageswechsel automatisch gespeichert. Er enthält ihre Figur und eine Kopie der
  gemeinsamen Welt.
- Wer zum Titelbild zurückgeht, hat danach wieder Mode „Off“.

**Achtung:** Spielt sie später allein, landet alles nur in ihrem Spielstand. Deine Welt bleibt unverändert. Ihr
gemeinsamer Fortschritt steht im Spielstand des Hosts, also in deinem.

## 8. Was ist gemeinsam, was nicht

Getestet (zwei Spiele auf einem PC):

- Felder: Hacken, Gießen und Pflanzen sind bei beiden sichtbar. Pflanzen wachsen über Nacht weiter.
- Truhen: Ändert ihr verschiedene Plätze gleichzeitig, bleiben beide Änderungen. Ändert ihr denselben Platz
  gleichzeitig, gewinnt die letzte Änderung.
- Geld: eine gemeinsame Kasse. Beide sehen denselben Goldstand.
- Herzpunkte bei den Dorfbewohnern.
- Gegenstände am Boden: Heben beide gleichzeitig denselben Stapel auf, behält ihn der Host. Es entsteht kein Duplikat.
- Story-Szenen: Jeder sieht sie in seinem Spiel. Eine Szene, die du schon gesehen hast, gilt auch für sie als gesehen.
- Datum und Uhrzeit: bei beiden gleich.

Pro Spieler (getestet): Inventar, Werkzeuge, Fertigkeiten.

Pro Spieler (getestet): Mine. Jeder hat seine eigene, ihr seht euch dort nicht. Der Tag wechselt erst, wenn beide schlafen.

Nicht getestet:

- Quests, Anschlagbrett, Museum, Siegel, Ansehen: nur im Code geprüft.
- Tiere, Festivals: Festivals nur dokumentiert.
- Ehe, Abgabekisten, NPC-Positionen, Gebäude bauen.

Alles, was hier nicht als getestet steht, ist nicht getestet.

## 9. Probleme

- **Kein Reiter „Multiplayer“:** MOMI erneut starten (Abschnitt 3). Prüfen, dass der Ordner direkt `Multiplayer`
  heißt.
- **Status zeigt „not connected“:** Läuft das Relay auf beiden PCs? Ist der Code gleich? Stimmt die Host IP?
  Ist UDP 7777 in der Firewall offen?
- **Die andere Figur (der Geist) fehlt:** Prüfe dasselbe wie oben. Hast du den Modus nach dem Start neu gesetzt?
- **Sie hat keine Welt:** Bis zu 20 Sekunden warten. Das Spiel fragt von selbst noch einmal nach.
- **Falscher Code:** Dein Relay schreibt „wrong join code“. Beide Codes vergleichen.
- **Nach einem Spiel-Update ist der Mod weg:** MOMI erneut starten (Abschnitt 3).
- **Steam hat Spielstände überschrieben:** Spiel vorher beenden. Dann die Sicherung aus Abschnitt 2 zurückkopieren.
  Linux: `cp -a ~/saves-sicherung/. ~/.local/share/FieldsOfMistria/saves/`. Windows (nicht getestet): den Ordner
  aus der Sicherung zurück in `%LocalAppData%\FieldsOfMistria\saves` kopieren.
