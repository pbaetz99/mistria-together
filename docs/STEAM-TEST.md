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

## Schritt 0: Passt die Steam-Bibliothek des Spiels? (kein Steam-Start)

Das Relay ruft 27 Funktionen aus der Steam-Bibliothek des Spiels auf. Dieser Befehl prüft, ob sie alle darin stehen,
ohne Steam zu starten (also auch bei laufendem Spiel unbedenklich). Beide Seiten, besonders Windows, denn
`steam_api64.dll` muss nicht dieselbe SDK-Version haben wie `libsteam_api.so`:

    ./MomiMpRelay steam-exports                 (Linux)
    Start-Process .\MomiMpRelay.exe -ArgumentList 'steam-exports' -Wait   (Windows, danach notepad steam-exports.txt)

Erwartet: letzte Zeile `RESULT: OK`. Bei `MISSING` bleibt Steam im Relay aus (eine Logzeile, keine Wiederholung);
den Text bitte zurückschicken. Auf dem Linux-PC (Build 25915137) ist das Ergebnis `RESULT: OK, all 27 functions`.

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
- Ob die für Linux und Windows getrennten Steam-Bibliotheken im Einzeldatei-Paket richtig geladen werden (Schritt 0 prüft die Namen).
- Ob Steam bei `SteamAPI_InitFlat` mit der Spiel-Bibliothek wirklich startet und Nachrichten/Freunde mit den von Hand
  gebundenen Strukturen stimmen (Offsets gegen Steamworks.NET 2024.8.0 und die Bibliothek geprüft, aber nie mit echtem Steam gelaufen).
- Ob ein Haken bei „Play over Steam“ während einer laufenden Sitzung die UDP-Verbindung wirklich stehen lässt
  (Test: Partner per IP verbunden, Haken an und aus, Partner darf nicht neu verbinden).
- Windows: Ausgabe nur in der Datei, nicht im Fenster.

## Anmeldung der echten Sitzung (neu, ungeprüft auf zwei PCs)

Beim Beitritt über Steam schickt das Relay den Join-Code nie, sondern beide Seiten beweisen ihn per Challenge-Response.
Prüfen, wenn die Sitzung steht:

- Richtiger Code: Beitritt klappt, im Relay-Log `Connecting to <Name>…`, danach liegt `steam_partner.txt` im mp-Ordner.
- Falscher Code auf einer Seite: Status „Einladungscode passt nicht“ (`wrong_code`), kein Spiel wird übernommen.
- Spielt noch ein dritter Freund Fields of Mistria, probiert der Beitritt ihn der Reihe nach (bis zu 10 s je Freund);
  der zuletzt erfolgreiche wird beim nächsten Mal zuerst versucht. `--partner` nimmt nur dieses Konto.

## Relay und Steam: das Relay gilt als Teil des Spiels (Befund vom Labor-PC, 06.12.2026)

Meldet sich das Relay mit der AppID des Spiels (2142790) bei Steam an, nimmt Steam es als Teil des laufenden Spiels auf.
Folge: Beendet man das Spiel, beendet Steam auch das Relay (Linux: systemd startet es nach 10 s neu). Das ist Steams
Verhalten, kein Fehler im Relay, und trifft nur Sitzungen, in denen „Play over Steam“ an ist (sonst fasst das Relay Steam nicht an).

- Was das Relay dagegen tut: Der Haken „Play over Steam“ aus schließt die Steam-Tür. Dabei beendet das Relay seine
  Steam-Verbindung ordentlich (`SteamAPI_Shutdown`), danach führt Steam es nicht mehr als „im Spiel“. Das gilt auch, wenn das
  Spiel länger als 60 s weg ist. Das Relay lässt Steam also nur los, wenn die Tür zu ist oder das Spiel weg war.
- Merken: Spiel zuerst beenden und dann den Haken ausschalten geht nicht, weil Steam das Relay vorher mitnimmt. Wer das
  Relay dauerhaft laufen lässt, schaltet „Play over Steam“ aus, bevor er das Spiel beendet.
- Das Aufräumen ist nur mit gespieltem Steam-Fake getestet (`ClosingTheSteamDoorShutsSteamDownAndOpeningStartsItAgain`).
  Ob Steam das Relay danach wirklich nicht mehr als „im Spiel“ zeigt, ist ungeprüft (auf diesem PC wurde Steam dafür nicht angefasst).

## Mehr Angaben

- `--partner <SteamID64>`: nur dieses Konto darf mitspielen (auch für die echte Sitzung).
- `--game-dir "<Pfad>"`: Spielordner, falls er nicht von selbst gefunden wird.
