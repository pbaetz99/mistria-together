# Anleitung: zu zweit spielen

Du bist der Host. Deine Welt ist die gemeinsame Welt. Deine Mitspielerin (die Joinerin) spielt mit ihrer eigenen Figur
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

Stürzt das Spiel mit einem Fehlerfenster ab, schreibt der Mod vorher einen Notfall-Spielstand (Slot `game-<Hof>-1000000003.sav`, immer nur einer, der neueste). Er erscheint im Load-Menü als eigener Eintrag („Emergency“) und ersetzt nie den normalen Spielstand. Das gilt für den Host und für Einzelspiel; die Mitspielerin schreibt keinen. Schlägt das Notspeichern fehl, bleibt der vorherige Notfall-Stand unverändert. Abschalten: `"crash_save": false` in der Mod-Konfiguration. Bei einem Einfrieren oder Hängen kann nichts gespeichert werden.

## 3. MOMI und den Mod installieren

MOMI (Mods of Mistria Installer) ist ein Programm, das Mods ins Spiel einbaut. Du brauchst Version 0.18.0.

1. MOMI 0.18.0 laden: https://github.com/Garethp/Mods-of-Mistria-Installer/releases
   Linux: Datei `ModsOfMistriaInstaller-linux` (Fenster) oder `ModsOfMistriaInstaller-cli-linux` (Konsole).
   Windows: `ModsOfMistriaInstaller.exe` (Fenster) oder die `-cli`-Datei (Konsole).
2. Den Mod-Ordner `Multiplayer` an die richtige Stelle legen. Der Ordner muss direkt `Multiplayer` heißen, nicht
   verschachtelt.
   - Beide: den Ordner `Multiplayer` aus dem Paket (`dist/Multiplayer`) kopieren.
   - Linux: `~/mistria-mods/Multiplayer`
   - Windows (nicht getestet): `...\Fields of Mistria\mods\Multiplayer`, also neben `FieldsOfMistria.exe`.
3. MOMI starten und „Install“ klicken.
4. Spiel starten. In den Einstellungen muss der Reiter „Multiplayer“ da sein.

Nach jedem Spiel-Update fehlt der Mod meistens. Dann MOMI erneut starten.

Seit 5.5.5 gehört auch das Erweiterungspaket (`MistriaTogetherExt`, Ordner neben `Multiplayer`) dazu. Mit den Setup-Skripten kommt es
von selbst (`Setup.bat` / `setup.sh`; ohne: `-NoExt` / `--no-ext`, `-Ext` / `--ext` tun nichts mehr), mit `tools/deploy.sh --prod`
auch (`--no-ext` lässt es aus). Von Hand: `mod-ext/` als Ordner `MistriaTogetherExt` neben `Multiplayer` kopieren. Im Spiel bleibt der
Schalter „Extension (test)“ aus, bis ihr ihn einschaltet.
Setup, `deploy.sh --prod` und das Auto-Update erhalten ein eigenes Paket mit anderer Kennung oder mit der Baukasten-Datei
`BAUKASTEN.txt`. Das gilt auch für Baukasten-Pakete mit der voreingestellten Kennung `slice1`.

## 4. Relay starten

Das Relay ist ein kleines Hilfsprogramm. Es verbindet die beiden Spiele über das Netz. Es braucht keine
Eingaben, es folgt den Einstellungen im Spiel. Ihr startet es vor dem Spiel und lasst es offen, solange ihr spielt.

Das fertige Relay liegt im Paket `dist/`. Du brauchst dafür kein .NET.

- Linux: Im Ordner `dist/relay-linux` ein Terminal öffnen und `./mt-relay` eingeben. Startet es nicht, zuerst
  `chmod +x mt-relay` eingeben.
- Windows (nicht getestet): `dist\relay-windows\mt-relay.exe` doppelklicken. Es öffnet kein Fenster und läuft
  im Hintergrund. Beenden über den Task-Manager.

Ein zweiter Start (Autostart und Doppelklick) beendet sich gleich wieder still, es läuft immer nur ein Relay.

Das Relay nutzt den Netzkanal UDP Port 7777.

Stürzt eins der Spiele ab, schickt sein Relay `error_log.json` und das Ende von `log.txt` automatisch an den anderen
PC. Beide Rechner behalten eine Kopie (`own-…` und `partner-…`) in `momi_mp/crash_reports` (die neuesten 20).


Auf dem Host-PC (Linux) startet das Relay automatisch als Benutzerdienst `mistria-relay` (seit 05.12.2026,
`systemctl --user status mistria-relay`). Unter Windows: Verknüpfung zu `mt-relay.exe` in den Ordner `shell:startup`
legen.
## 5. Im Spiel einstellen

Das macht ihr einmal je Spielstand. Der Spielstand merkt sich „Farm“, „Invite code“ und „Host's address“. Beim
nächsten Mal genügt „Continue“, die Verbindung kommt von selbst.

Einstellungen, Reiter „Co-op“:

- **Farm**: anklicken und wählen.
  - Du: „Open my farm“.
  - Sie: „Join a farm“.
  - Allein spielen: „Solo“.
- **Host's address** (nur bei „Join a farm“): die Adresse deines PCs. Im Heimnetz ist das die Adresse im lokalen
  Netz, übers Internet die VPN-Adresse (siehe Abschnitt 6).
- **Invite code** (beide): Denselben Code eintragen und im Fenster bestätigen. Legt ihr euch vorher fest.
- **Advanced**: zeigt Port und Sync interval. Normalerweise nicht nötig.

Kürzester Weg (direkt auf dem Titelbild, ohne Einstellungen):

1. Du: Spiel starten, „Co-op“ > „Open my farm“. Das Fenster zeigt „Waiting for your partner...“.
2. Sie: Spiel starten, „Co-op“ > „Join a farm“. Fehlen Adresse oder Code, fragt das Spiel danach. Dann „Looking for the farm...“.
3. Sobald sie verbunden ist, zeigt ihr Fenster „Connected. Waiting for your partner to start the game...“. Bei dir erscheint „Your partner joined.“,
   und nur du wählst „Continue“, „New Game“ oder „Load Game“ („Load Game“, wenn du mehr als einen Spielstand hast).
   „Continue“ siehst du nur, wenn du einen Co-op-Spielstand („Co-op host“) hast: bei einem lädt er direkt, bei mehreren wählst du aus einer Liste nur dieser Stände („Back“ geht zurück). Mit „Load Game“ siehst du alle Spielstände, so wird ein Solo-Hof zum ersten Mal Co-op.
   Sobald deine Welt läuft, startet ihr Spiel von selbst (ihr neuester Co-op-Spielstand, ohne einen ein neues Spiel) und sie landet in deiner Welt.
   Den Farmnamen bestimmst du: bei ihrer Figurenwahl steht dein Name, sie kann ihn nicht ändern. Im Menü „Load Game“ tragen Co-op-Spielstände den Zusatz „Co-op host“ oder „Co-op guest“.
   „Back“ bricht ab, danach spielt der jeweilige Spieler wieder „Solo“.

Der ältere Weg geht weiter:

1. Du: Spiel starten, „Continue“. Beim ersten Mal „Farm“ auf „Open my farm“ stellen.
2. Sie: Spiel starten, „Continue“. Beim ersten Mal „Farm“ auf „Join a farm“, dazu Host's address und Invite code.
3. Sie bekommt deine Welt. Das dauert kurz. Ihre Figur, ihr Inventar, ihre Werkzeuge und Fertigkeiten bleiben ihre.

Solange ihr verbunden seid, läuft die Uhr weiter, wenn einer mit Alt+Tab ein anderes Fenster wählt. Öffnet einer
ein Menü, bleibt die Uhr wie im Spiel allein bei beiden stehen.

Falscher Code: Bei ihr steht „Invite code doesn't match…“, und sie kommt nicht hinein.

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

Ihr geht beide schlafen. Wer zuerst im Bett liegt, sieht beim Tagesende „Waiting for <Name>...“ statt „Next Day“ und wartet,
bis der andere auch schläft. Wenn der andere sich hinlegt, kommt der Hinweis „<Name> went to bed.“. Wer um 2:00 Uhr noch wach ist, wird ohnmächtig und hat die üblichen Nachteile. Danach
startet der neue Tag bei beiden, und ihre Welt wird durch deine ersetzt.

- Ist einer nicht verbunden, wartet niemand.
- Die Versandkiste zahlt einmal, in die gemeinsame Kasse.
- Gegenstände am Boden bleiben über Nacht liegen, bei beiden.
- Ihr Spielstand wird nach jedem Tageswechsel automatisch gespeichert. Er enthält ihre Figur und eine Kopie der
  gemeinsamen Welt.
- Über dem anderen steht sein Name, solange ihr am selben Ort seid. Hinweise am Rand zeigen, wenn er kommt, geht
  oder die Verbindung verliert („Back with <Name>.“, wenn sie zurück ist).
- Der Host wird beim Zurückgehen zum Titelbild gefragt („Close the farm?“). Der Gast sieht „<Name> closed the farm.“
  und wählt „Back to title“ oder „Keep playing alone“. Das Spiel per „Quit to desktop“ zu beenden fragt nicht.
- Wer zum Titelbild zurückgeht, spielt danach erst einmal „Solo“. Beim Laden stellt der Spielstand die Rolle wieder her.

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
- Wartet deine Partnerin an einer Szene auf dich, bekommst du (wenn du frei bist) das Angebot „Go there“ und landest neben ihr; „Later“ erinnert nach 2 Minuten.
- Datum und Uhrzeit: bei beiden gleich.

Pro Spieler (getestet): Inventar, Werkzeuge, Fertigkeiten.

Pro Spieler (getestet): Mine. Jeder hat seine eigene, ihr seht euch dort nicht. Der Tag wechselt erst, wenn beide schlafen.

Nicht getestet:

- Questbelohnung: Gibt einer eine Quest ab, bekommt die andere die Gegenstände ebenfalls (Gold einmal); was nicht in den Beutel passt, fällt vor die Füße.
- Quests, Anschlagbrett, Museum, Siegel, Ansehen: nur im Code geprüft.
- Tiere, Festivals: Festivals nur dokumentiert.
- Ehe, Abgabekisten, NPC-Positionen, Gebäude bauen.
- Truhen in Dorfhäusern (z. B. beim Zimmermann): gibt es nur mit dem Mod (noch nicht im Spiel getestet). Ohne Mod sind sie samt Inhalt nicht da,
  kommen mit dem Mod aber wieder. Sie werden mit dem Spielstand gesichert, aber erst beim Speichern: eine Truhe,
  die ihr nach dem letzten Speichern hingestellt habt, ist nach einem Absturz weg. Beim Zusammenspiel gilt die Welt
  des Hosts.

Alles, was hier nicht als getestet steht, ist nicht getestet.

## 9. Probleme

- **Kein Reiter „Co-op“:** MOMI erneut starten (Abschnitt 3). Prüfen, dass der Ordner direkt `Multiplayer`
  heißt.
- **Status „Co-op helper isn't running“:** Das Relay läuft nicht (Abschnitt 4).
- **Status „Can't reach the farm…“:** Stimmt Host's address? Läuft dein Spiel mit „Open my farm“? Ist UDP 7777 in
  der Firewall offen?
- **Die andere Figur fehlt:** Prüfe dasselbe wie oben.
- **Sie hat keine Welt:** Bis zu 20 Sekunden warten. Das Spiel fragt von selbst noch einmal nach.
- **Status „Invite code doesn't match…“:** Beide Codes vergleichen.
- **Nach einem Spiel-Update ist der Mod weg:** MOMI erneut starten (Abschnitt 3).
- **Steam hat Spielstände überschrieben:** Spiel vorher beenden. Dann die Sicherung aus Abschnitt 2 zurückkopieren.
  Linux: `cp -a ~/saves-sicherung/. ~/.local/share/FieldsOfMistria/saves/`. Windows (nicht getestet): den Ordner
  aus der Sicherung zurück in `%LocalAppData%\FieldsOfMistria\saves` kopieren.

## 10. Updates für sie veröffentlichen (ein Befehl)

Einmalig: `tools/publish-update.sh --init` erzeugt den Signierschlüssel (nur auf diesem PC, `~/.config/mistria-mp/update-signing.key`,
nie weitergeben, nie ins Repo) und schreibt den öffentlichen Teil nach `relay/MistriaTogether.Relay/Update/update-public.key`.
Diese Datei einchecken und danach ein neues Windows-Paket bauen und ihr einmal von Hand geben (`tools/package.sh`, Abschnitt 3 der
`LIES-MICH.txt`). Erst ein Relay mit diesem Schlüssel nimmt Updates an. Den Schlüssel sichern (Passwortmanager): ohne ihn lassen sich
keine Updates mehr veröffentlichen.

Danach bei jedem Stand:
1. `news_for` und `news_text` in `mod/fiddle/mt_locale/eng.toml` setzen (2 bis 6 Punkte, Spielersicht, Englisch, das Wichtigste zuerst,
   höchstens 11 Zeilen). Das Fenster "What's new" zeigt den Text beim ersten Start nach dem Update einmal. Es gibt es nur, wenn eine
   Spielerin etwas Neues sieht oder tut: sonst stiller Hotfix, `news_for` bleibt auf der Vorversion und der Befehl läuft mit
   `MT_NEWS_QUIET=1`. Punkte des alten Texts, die für jemanden noch gelten, der die Vorversion übersprungen hat, übernehmen, soweit die
   Zeilen reichen. Betrifft eine Änderung beide PCs, letzter Punkt: "Works best when you both have <Version>." `tools/check-news.sh`
   prüft das (`package.sh` ruft es auf).
2. `tools/deploy.sh --prod` und den Mod in deinem Spiel prüfen.
3. Alles committen (das Skript bricht bei unsauberem Arbeitsbaum ab).
4. `tools/publish-update.sh` (Probelauf ohne Einbau bei ihr: `--dry-run`).

Es prüft `gmlcheck` und `dotnet test`, baut das Paket, signiert, prüft das Bündel mit dem eingebauten Schlüssel und legt es in
`$MISTRIA_MP_DIR/update/offer` (Standard `~/.local/share/FieldsOfMistria/momi_mp`). Das Erweiterungspaket fährt als Zip im Mod mit
(`mod/_pkg/MistriaTogetherExt.zip`); das neue Relay baut es nach dem Neustart selbst ein (ein Relay vor 5.5.5 tauscht nur den Mod-Ordner). Mit `--out <ordner>`
wird das Bündel nur dorthin kopiert (Test), ohne eine Nummer zu verbrauchen. Dein Relay muss dafür laufen und dasselbe `momi_mp`
benutzen. Sie lädt es im Hintergrund, sobald sie mit dir verbunden ist, und baut es ein, wenn ihr Spiel 20 Sekunden zu ist; im Spiel
sieht sie zwei Meldungen. Der Ablauf steht in `docs/PLAN-AUTOUPDATE.md`, der Stand in `MODLOG.md`.
