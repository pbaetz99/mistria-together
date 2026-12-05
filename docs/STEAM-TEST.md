# Steam-Probe: Verbindung über Steam testen

Stand 05.12.2026. Zweig `feat/steam`. Noch nie auf echten Rechnern gelaufen.

Ziel: herausfinden, ob zwei Steam-Freunde sich über Steam (Steams Relay-Netz) Nachrichten schicken können, ohne IP
und ohne Code. Der Test braucht das Spiel nicht. Er läuft zuerst als „Spacewar“ (AppID 480, Steams Testspiel),
danach als Fields of Mistria (AppID 2142790, das Spiel muss dafür geschlossen sein, siehe unten).

## Was ihr braucht

- Beide: Steam läuft und ist angemeldet. Ihr seid Steam-Freunde.
- Beide: das Relay-Programm aus dem Paket (`MomiMpRelay`), Linux: `relay-linux/MomiMpRelay`,
  Windows: `MomiMpRelay.exe` aus `Mistria-Multiplayer-Windows`. Das Paket baut `tools/package.sh` (Zweig `feat/steam`).
- Beide: ungefähr gleichzeitig starten (das Programm wartet bis zu einer Minute auf den anderen).
- Nicht auf dem Labor-PC starten, solange ein Labortest läuft (er benutzt Steam des Nutzers).

Das Programm lädt `libsteam_api.so` (Linux) bzw. `steam_api64.dll` (Windows) aus dem Spielordner von Fields of Mistria.
Es findet ihn selbst in den üblichen Steam-Ordnern. Sonst `--game-dir "<Pfad zum Spielordner>"` anhängen.

## Schritt 1: Probe als AppID 480 (ohne Spiel)

Linux (Terminal im Ordner mit `MomiMpRelay`):

    ./MomiMpRelay steam-probe --appid 480

Windows (PowerShell im Ordner mit `MomiMpRelay.exe`):

    Start-Process .\MomiMpRelay.exe -ArgumentList 'steam-probe','--appid','480' -Wait
    notepad steam-probe.txt

Die Windows-Datei hat kein Konsolenfenster: PowerShell kehrt sofort zurück und zeigt nichts an, ohne `-Wait` ist die
Datei dann noch leer. Der gesamte Text steht in `steam-probe.txt` im aktuellen Ordner (sonst im Temp-Ordner). Der Lauf
dauert bis zu etwa 5 Minuten (Warten auf den anderen PC); fertig ist er, wenn die Datei die Zeile `RESULT:` enthält.

Danach ist Steam bei jedem von euch kurz „Spacewar spielen“. Das ist gewollt und endet mit dem Programm.

## Schritt 2: Probe als Fields of Mistria (AppID 2142790)

Das Spiel dabei **nicht** starten. Gleicher Befehl ohne `--appid`:

    ./MomiMpRelay steam-probe                 (Linux)
    Start-Process .\MomiMpRelay.exe -ArgumentList 'steam-probe' -Wait   (Windows, danach notepad steam-probe.txt)

Danach der echte Weg: Spiel starten, Mod an. Eine hostet, eine tritt bei, mit Häkchen „Play over Steam“ im
Menü (Beitritt: Adresse leer lassen, sie wird nicht gebraucht). Ablauf: `tests/lab/TESTS.md`, Abschnitt
„Über Steam verbinden“, Test S4.

## Worauf ihr schaut

Die Ausgabe hat Zeilen mit `OK` oder `FAIL` und endet mit `RESULT: OK` oder `RESULT: FAILED`.

1. `Steam started. You are <Name>` – Steam wurde gefunden und angemeldet.
2. `Friend found` – die Freundin bzw. der Freund wird als „spielt App 480/2142790“ erkannt.
3. `Messages arrive ... after N s` – Steam hat die Verbindung aufgebaut. Merken: N Sekunden.
4. `Round trips: ... ms` – Ping hin und zurück. Gut: unter 80 ms. Zahlen notieren.
5. `One 512 KiB message arrived whole` – größte Nachricht des Relays, Zeit notieren.
6. `A 2000 KB burst ... KiB/s` – Tempo für die Welt-Übertragung. Gut: ab etwa 500 KiB/s. Die Zeile
   „send buffer was full N times“ ist normal, das Relay wartet dann kurz.
7. Nur eine Seite (die mit der kleineren SteamID) führt die Tests aus und druckt Ping und Tempo. Die andere Seite
   meldet nur, dass sie geantwortet hat. Beide sollen `RESULT: OK` zeigen.

Zusätzlich in Steam ansehen und aufschreiben:

- Zeigt Steam bei dir „Spacewar“ bzw. „Fields of Mistria“ als „Spielt gerade“, solange die Probe läuft?
- Zeigt die Bibliothek bei Fields of Mistria „Spielen“ oder „Stoppen“, nachdem du das Spiel gestartet und das
  Relay mitgelaufen ist? Und nach Spielende: wie lange bleibt „Stoppen“ stehen?

## Was zurückschicken

1. Den Inhalt von `steam-probe.txt` (jeder von euch, beide Schritte), unverändert.
2. Betriebssystem und Steam-Version, je Seite.
3. Die zwei Antworten zur Steam-Anzeige oben.
4. Bei `FAIL`: nichts weiter probieren, den Text schicken. Einmal wiederholen darf man, wenn der andere zu spät dran war.

## Ungeprüft (alles an Steams Verhalten, nichts davon war hier testbar)

- Ob ein zweiter Prozess sich als AppID 480 bzw. 2142790 anmelden darf, während Steam läuft.
- Ob das Spiel dabei weiter als „läuft“ gilt und sich Steam-Anzeige und Spielstart nicht stören. Wenn der Spielstart
  mit „läuft schon“ hängt: Relay beenden und Spiel erneut starten.
- Ob die Verbindung ohne Portfreigabe (über Steams Relay-Netz) zustande kommt und wie lange sie braucht.
- Ob die Sendegeschwindigkeit auf 1 MiB/s angehoben werden kann (Einstellung, ohne Gewähr).
- Ob nach dem Beenden von Steam im Relay ein erneutes Starten im selben Prozess klappt.
- Ob die AppID über die Umgebung ankommt. Falls das Programm „Steam did not start“ meldet: im Ordner mit dem Programm
  eine Datei `steam_appid.txt` anlegen, darin nur `480` (Schritt 1) bzw. `2142790` (Schritt 2), und neu starten.
  Danach die Datei wieder löschen, sie kann sonst ein anderes Spiel falsch benennen.
- Ob die für Linux und Windows getrennten Steamworks-Dateien im Einzeldatei-Paket richtig geladen werden.
- Windows: Ausgabe nur in der Datei, nicht im Fenster.

## Anmeldung der echten Sitzung (neu, ungeprüft auf zwei PCs)

Beim Beitritt über Steam schickt das Relay den Join-Code nie, sondern beide Seiten beweisen ihn per Challenge-Response.
Prüfen, wenn die Sitzung steht:

- Richtiger Code: Beitritt klappt, im Relay-Log `Connecting to <Name>…`, danach liegt `steam_partner.txt` im mp-Ordner.
- Falscher Code auf einer Seite: Status „Einladungscode passt nicht“ (`wrong_code`), kein Spiel wird übernommen.
- Spielt noch ein dritter Freund Fields of Mistria, probiert der Beitritt ihn der Reihe nach (bis zu 10 s je Freund);
  der zuletzt erfolgreiche wird beim nächsten Mal zuerst versucht. `--partner` nimmt nur dieses Konto.

## Mehr Angaben

- `--partner <SteamID64>`: nur dieses Konto darf mitspielen (auch für die echte Sitzung).
- `--game-dir "<Pfad>"`: Spielordner, falls er nicht von selbst gefunden wird.
