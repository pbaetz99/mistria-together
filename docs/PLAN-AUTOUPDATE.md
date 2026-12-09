# Plan: Automatische Updates für ihren Rechner (signiertes Bündel über sein Relay)

Stand 06.12.2026. Nur Entwurf aus dem Code (Basis release/5.2-beta3 = 5.2.0-beta3.2), nichts gebaut außer zwei Probe-Builds zum Messen, nichts auf Windows getestet, kein Spiel, kein Labor, keine Ports. Alle Größen sind von heute gemessen (Relay `win-x64`, .NET 10.0.14, einzelne komprimierte Datei: 40 265 858 Byte; Mod-Ordner 192 KB, 13 Dateien).

## Kurz gesagt

Heute muss sie bei jedem Stand das Spiel schließen, das Relay von Hand beenden, `mods\Multiplayer` löschen und neu kopieren, MOMI starten und das Relay neu starten. Nach diesem Plan macht ihr Relay das selbst:

1. **Bei ihm** (ein Befehl nach dem Deploy): `tools/publish-update.sh` baut Mod und Windows-Relay, packt beides in **ein Bündel** (`.mmpu`) und **signiert es mit einem Ed25519-Schlüssel, der nur auf seinem PC liegt**. Das Bündel landet im Ordner `update/offer` seines Relays.
2. **Beim Verbinden** sagt sein Relay dem ihren: „Ich habe Stand `seq` 7“. Hat sie schon 7 oder mehr, passiert nichts.
3. **Sonst holt ihr Relay das Bündel** über die schon bestehende, angemeldete Verbindung: in Stücken von 900 Byte, immer nur 32 auf Anfrage (höchstens rund 290 KB/s), mit Fortsetzen nach einem Verbindungsabbruch. Das Spiel-Spiel läuft dabei ungestört weiter.
4. **Prüfen:** Ed25519-Signatur mit dem **im Relay fest eingebauten öffentlichen Schlüssel**, Hash jeder Datei, Stand strikt neuer als der installierte. Erst dann wird das Bündel „bereitgestellt“ (staged). Das Spiel zeigt: „Ein Update ist bereit. Es wird installiert, wenn du das Spiel schließt.“
5. **Installieren, sobald das Spiel zu ist** (20 Sekunden Ruhe): Mod-Ordner atomar tauschen (Sicherung bleibt), MOMI-CLI laufen lassen (beim ersten Mal selbst laden, SHA256 geprüft), danach das eigene Relay austauschen (laufende Exe umbenennen, neue an den Platz, neu starten). Bei **jedem** Fehler: Mod-Ordner zurück, altes Relay bleibt, alles steht in `relay.log`.
6. **Beim nächsten Spielstart** zeigt der Mod einmal: „Aktualisiert auf 5.2.0-beta4.“

Sie macht nichts außer das Spiel zu schließen. Erst-Installation bleibt `Setup.bat` bzw. die Handschritte aus `LIES-MICH.txt` (ein letztes Mal von Hand, mit dem ersten Paket, das dieses Relay enthält).

**Entschieden gegen** (Begründung in Abschnitt 2): GitHub als Verteiler (Plan unten als spätere Quelle offen gehalten), eigenen Updater-Prozess, Ed25519 über .NET (gibt es dort nicht), Neustart des Spiels durch das Relay (nie).

---

## 1. Ausgangslage (aus dem Code)

- **Relay:** `relay/MistriaTogether.Relay` (.NET 10, LiteNetLib, optional Steam). Ein Prozess je `mpDir` (`%LOCALAPPDATA%\FieldsOfMistria\momi_mp`), gesichert durch ein benanntes Mutex (`Program.AcquireSingleInstance`). `mpDir` ist der Ordner, den auch der Mod als `mp_dir()` benutzt (`out.json`, `remote.json`, `mp_status.json`, `relay.log`).
- **Pakete** (`RelayPacketKind`): `Json` (=1, `mp_msg`-Steuernachrichten und Spielzustand), `SnapshotChunk` (=2), `CrashReport` (=3). Unbekannte Arten und unbekannte `mp_msg` werden still verworfen (`RelayPacketCodec.TryDecode`, `RelayMessageParser.ParseControl`), ein altes Relay stört sich also nicht an neuen Nachrichten.
- **Kanal:** `ReliableOrdered`, Zustände und Schnappschüsse teilen sich dieselbe Reihenfolge. Schickte man 40 MB in einer Schleife wie beim Schnappschuss (`SendFile`), stünden alle Spielzustände minutenlang hinter den Update-Bytes. Darum zieht der Empfänger das Bündel **fensterweise** (Abschnitt 5).
- **Crash-Berichte** reisen schon als eigene Paketart von Relay zu Relay, mit Mindestabstand und nur von einer „gebundenen“ Sitzung (`session.PlayerId is not null`). Derselbe Schutz gilt hier.
- **Installation heute:** `tools/windows/Setup.ps1` + `Common.ps1`: Spiel über Steam-Registry, `libraryfolders.vdf` und `appmanifest_2142790.acf` finden, Spiel muss zu sein (`FieldsOfMistria*`), Mod nach `<Spiel>\mods\Multiplayer` kopieren, MOMI v0.18.0 (Windows-CLI, fester SHA256) nach `%LOCALAPPDATA%\MistriaMultiplayer\momi\` laden, mit leerer Eingabe laufen lassen, Protokoll auf `Guessed Location` = Spielordner, `compile gate: OK`, `mod(s) installed` prüfen (`Test-MomiLog`), Relay nach `%LOCALAPPDATA%\MistriaMultiplayer\mt-relay.exe` kopieren, Autostart-Verknüpfung dorthin.
- **Pakete** baut `tools/package.sh` nach `dist/` (Windows-Relay ohne Fenster, Windows-Relay mit Fenster, Linux-Relay, Mod-Ordner). Es prüft schon, dass `MT_VERSION` zu `mod/manifest.json` passt.
- **Ihre Installation** liegt entweder in `%LOCALAPPDATA%\MistriaMultiplayer` (Setup.bat) oder in einem Ordner, den sie selbst gewählt hat (`mt-relay.exe` + `mt-relay-mit-Fenster.exe`), dazu `<Spiel>\mods\Multiplayer` und MOMI v0.18.0.

## 2. Entscheidungen

| Frage | Entscheidung | Warum |
|---|---|---|
| Woher kommt das Update? | Von **seinem** Relay über die bestehende Verbindung. | Gewählter Weg. Keine neue Verbindung, keine Zugangsdaten, kein Server. Die Anmeldung (Beitrittscode / Steam-Handshake) ist schon da. |
| Wer vertraut wem? | **Die Signatur entscheidet, nicht die Verbindung.** Der Beitrittscode schützt nur vor Fremden und vor Plattenfüllen. | LiteNetLib ist unverschlüsselt, der Code kann durchsickern, sein Relay könnte kompromittiert sein. Fremder Code darf auf ihrem PC nie nur wegen „angemeldet“ laufen. |
| Signatur | **Ed25519 mit BouncyCastle** (`Ed25519Signer`), Paket `BouncyCastle.Cryptography` 2.6.2 liefert das Relay schon aus. | **.NET 10 hat kein Ed25519** (geprüft: in `System.Security.Cryptography.dll` stehen nur die Verbund-Verfahren ML-DSA+Ed25519, keine eigene Ed25519-Klasse). Eine neue Abhängigkeit wäre unnötig. |
| Öffentlicher Schlüssel | **Fest ins Relay eingebaut** (Ressource `Update/update-public.key`, ins Repo eingecheckt). Kein „beim ersten Start merken“. | Ein erster Start, der sich einen Schlüssel merkt, vertraut dem ersten Absender. Eingebaut ist der Schlüssel Teil des Programms, das sie selbst von Hand installiert hat; spätere Relays kommen signiert aus dem Bündel. |
| Privater Schlüssel | `~/.config/mistria-mp/update-signing.key`, nur auf seinem PC, Modus 600, **nie im Repo, nie in Proton Drive, nicht im PC-Backup** (Abschnitt 6). | Wer ihn hat, kann auf ihrem PC Programme ausführen. |
| Reihenfolge der Stände | Ganzzahl `seq`, von `publish-update.sh` je Veröffentlichung um 1 erhöht. Die Versions-Zeichenkette ist nur Anzeige. | „Strikt neuer“ ohne Zeichenketten-Vergleich („5.2.0-beta3.2“), erlaubt auch ein bewusstes Zurückgehen (neues `seq`, älterer Inhalt). Verhindert das Einspielen eines alten signierten Bündels. |
| Bündel | Eine Datei, eigenes schlichtes Format (Abschnitt 4), kein ZIP. | Kein Zip-Slip, keine Zip-Bomben, kein Fremdparser auf unvertrauten Daten; Format in rund 150 Zeilen prüfbar. |
| Fenster-Exe | Im Bündel liegt **nur die Exe ohne Fenster**. `mt-relay-mit-Fenster.exe` wird beim Installieren **abgeleitet**: Kopie mit Windows-Subsystem 2 → 3 (ein Wert im PE-Kopf), nur wenn die Datei neben dem Relay schon existiert. Einbauen darf **jede der beiden Exes**: Beide werden getauscht (soweit vorhanden), neu gestartet wird die, die lief (gleiche Art, Fenster bleibt Fenster). | Spart 40 MB je Update. Gemessen: die beiden Builds unterscheiden sich im Kopf nur an Byte 356 (Subsystem 2 gegen 3) und in der eingebetteten Verwaltungs-Assembly; der .NET-SDK setzt dasselbe Bit selbst, wenn er die Exe ohne Fenster baut. **Nicht auf Windows ausprobiert**, deshalb Rückfall: dasselbe Bündel kann die zweite Exe als eigene Datei tragen (Manifest-Feld), der Installer bleibt gleich. |
| MOMI | Aus `%LOCALAPPDATA%\MistriaMultiplayer\momi\ModsOfMistriaInstaller-cli.exe` (derselbe Ort wie Setup.ps1), sonst vom Relay geladen. URL und SHA256 stehen **im signierten Manifest**. | MOMI-Wechsel ohne neues Relay möglich; die Prüfsumme ist die Autorität, nicht der Download-Weg. |
| Installieren wann? | Nur wenn das Spiel **nicht läuft** (Prozess `FieldsOfMistria*` weg und `out.json`/`mp_control.json` seit 30 s nicht geschrieben), und das seit 20 s. | Die Mod-Dateien und `data.win` sind sonst in Benutzung. 20 s fangen „Spiel zu, gleich wieder auf“ ab. |
| Zwei Rollen | Der Austausch ist **symmetrisch**: wer eine `offer`-Datei hat, bietet an, wer ein niedrigeres `seq` hat, holt. Egal ob Host oder Beitretender. | Wechselt sie zum Host und er tritt bei, klappt es weiter. Kein rollenabhängiger Code. Angenommen wird nur von einer angemeldeten, gebundenen Sitzung. |
| Prozesse beenden | Das Relay beendet **nie** einen fremden Prozess, schon gar nicht nach Namen. Es beendet nur sich selbst und höchstens einen Prozess, den es selbst gestartet hat (Prozess-Objekt, nicht Name). | Die Windows-Skripte haben das gelernt. (`Stop-OwnRelay` in `Common.ps1` auf diesem Stand beendet noch nach Namen; das ist ein getrennter Punkt, siehe Abschnitt 14.) |

## 3. Ende-zu-Ende

```
sein PC                                    Verbindung (bestehend)                    ihr PC
-------                                    ----------------------                    ------
publish-update.sh
  package.sh (Mod + Relay win/linux)
  update-pack  -> bundle.mmpu (signiert)
  update-verify (eingebauter Schlüssel)
  cp -> <mpDir>/update/offer/bundle.mmpu
                                          upd_offer {id,seq,version,size}  ----->   seq > installiert?  nein: Ende
                                                                                     ja: 15 s warten, nicht während Schnappschuss
                                          <----- upd_get {id, from:0, count:32}
                                          UpdateChunk x32  ----------------------->  an incoming/<id>.part anhängen
                                          <----- upd_get {from:32 ...}   (mind. 100 ms Abstand)
                                          ...                                        nach dem 1. Fenster: Kopf + Signatur prüfen (früh abbrechen)
                                                                                     am Ende: SHA256 == id, Signatur, Datei-Hashes
                                                                                     -> staged/<id>.mmpu, mp_update.json: staged
                                                                                     Mod zeigt: "Ein Update ist bereit ..."
                                                                                     Spiel zu + 20 s Ruhe
                                                                                     Installation (Abschnitt 8)
                                                                                     Relay startet neu (--restarted)
                                                                                     mp_update.json: installed
                                                                                     nächster Spielstart: "Aktualisiert auf ..."
```

## 4. Bündel-Format (`.mmpu`)

```
Byte 0      8   Magie "MMPUPD01"
Byte 8      4   manifestLen (u32 LE), 1 .. 65 536
Byte 12     N   Manifest (UTF-8 JSON, genau diese Bytes werden signiert)
Byte 12+N  64   Ed25519-Signatur über  "MMPU-v1\n" || Byte[0 .. 12+N)
Byte 76+N   .   Nutzdaten: die Dateien aus dem Manifest, in dessen Reihenfolge, aneinandergehängt
```

Die Signatur deckt Magie, Länge und Manifest ab (das vorangestellte `MMPU-v1\n` trennt diese Signatur von jeder anderen Verwendung des Schlüssels). Das Manifest wiederum nennt Größe und SHA256 **jeder** Datei: damit ist die ganze Datei beglaubigt, ohne sie als Ganzes signieren zu müssen.

Manifest:

```json
{
  "format": 1,
  "seq": 7,
  "version": "5.2.0-beta4",
  "created": "2026-12-07T10:00:00Z",
  "commit": "abc1234",
  "dryRun": false,
  "modTree": "<sha256 über die sortierten Zeilen 'pfad<TAB>sha256'>",
  "deriveWindowed": true,
  "files": [
    { "path": "mod/manifest.json",              "size": 412,      "sha256": "…" },
    { "path": "mod/gml/MpBoot.gml",             "size": 13040,    "sha256": "…" },
    { "path": "relay/mt-relay.exe",          "size": 40265858, "sha256": "…" }
  ],
  "momi": { "version": "0.18.0", "file": "ModsOfMistriaInstaller-cli.exe",
            "url": "https://github.com/Garethp/Mods-of-Mistria-Installer/releases/download/v0.18.0/ModsOfMistriaInstaller-cli.exe",
            "sha256": "db3351b4…" }
}
```

Prüfregeln (alle vor dem ersten Schreiben auf die Platte, Fehler = ganzes Bündel abgelehnt):

- Magie, `manifestLen` ≤ 64 KiB, Signatur gültig, `format` = 1.
- `seq` ≥ 1, `version` 1 bis 64 druckbare ASCII-Zeichen.
- **Pfadliste:** höchstens 500 Dateien, Summe der Größen ≤ 200 MiB, Pfad höchstens 200 Zeichen, nur `[A-Za-z0-9._ -]` und `/`, **erlaubt** ist `mod/<relativer Pfad>` und genau `relay/mt-relay.exe` (optional genau `relay/mt-relay-mit-Fenster.exe`). Abgelehnt: `..`, führender `/` oder `\`, `\`, `:`, leere Teile, Punkt oder Leerzeichen am Ende eines Teils, reservierte Windows-Namen (CON, NUL, COM1 …), doppelte Pfade auch ohne Beachtung der Groß-/Kleinschreibung.
- `mod/manifest.json` ist Pflicht, enthält `"name": "Multiplayer"` und `"version"` = Manifest-`version`.
- Länge der Datei = 76 + `manifestLen` + Summe der Größen; Hash jeder Datei stimmt (beim Entpacken, ein Durchgang).
- `momi.url` beginnt mit `https://github.com/`, `sha256` 64 Hex-Zeichen.
- `dryRun: true` heißt: alles vorbereiten und prüfen, **nichts austauschen** (Abschnitt 17).

Das Ziel jeder Datei bestimmt der **Installer**, nie das Bündel: `mod/*` geht unter `<Spiel>\mods\Multiplayer\`, die Relay-Exe an den Pfad des laufenden Prozesses. Das Bündel nennt keinen einzigen absoluten Pfad.

## 5. Signatur und Schlüssel

**Erzeugen (einmal):** `mt-relay update-keygen` (neue Betriebsart des Relays, dieselbe Exe, die es schon gibt) schreibt 32 Byte Seed als Base64 nach `~/.config/mistria-mp/update-signing.key` (Ordner 700, Datei 600, **bricht ab, wenn die Datei existiert**) und gibt den öffentlichen Schlüssel aus. `publish-update.sh --init` ruft das auf und schreibt den öffentlichen Schlüssel nach `relay/MistriaTogether.Relay/Update/update-public.key`. **Das Skript erzeugt den Schlüssel nie im Repo und lädt nie etwas hoch**; er selbst checkt die öffentliche Datei ein.

**Einbauen:** `MistriaTogether.Relay.csproj` bekommt `<EmbeddedResource Include="Update\update-public.key" Condition="Exists('Update\update-public.key')" />`. Fehlt die Datei, baut das Relay trotzdem, `UpdateKeys.Public` ist dann `null` und das Relay **lehnt jedes Bündel ab** („kein Schlüssel eingebaut“). Tests geben stattdessen einen Wegwerf-Schlüssel in den Konstruktor.

**Signieren:** `mt-relay update-pack --key <datei> --mod <ordner> --relay <exe> --seq N --version V --out <datei> [--dry-run]`. **Prüfen:** `mt-relay update-verify <datei>` (mit dem eingebauten Schlüssel; gibt `seq`, `version`, `id`, Größe aus; Exit-Code 0 nur bei gültigem Bündel). Beide Betriebsarten benutzen dieselbe Klasse `UpdateBundle`, die auch das Relay beim Empfangen benutzt: Schreiben und Lesen können nicht auseinanderlaufen.

**Pflege des Schlüssels:**
- Muss in die **Ausnahmen von `pc-backup`** (`~/.config/pc-backup/ausnahmen`: `~/.config/mistria-mp/`), sonst läge er in Proton Drive. (Das ist eine Änderung außerhalb dieses Repos und gehört ihm.)
- Verlust: neuer Schlüssel, neues Relay von Hand bei ihr einspielen (wie bisher). Kein Datenverlust, nur ein Handgriff.
- **Drehen ohne Handgriff** gibt es nicht (ein einziger fester Schlüssel). Bewusst weggelassen; wenn gewünscht: zwei eingebaute Schlüssel und ein `keyId` im Manifest.
- Kompromittiert er sich: sofort neuer Schlüssel, neues Paket, bei ihr einmal von Hand. Bis dahin kann jeder mit dem Schlüssel auf ihrem PC Programme ausführen, es gibt keinen Widerruf.

## 6. Protokoll

Zwei neue Bausteine, beide rückwärtsverträglich (ein altes Relay verwirft sie).

**Steuernachrichten** (JSON, `mp_msg`, in `RelayMessageParser.ParseControl` ergänzt):

| `mp_msg` | Felder | Richtung | Bedeutung |
|---|---|---|---|
| `upd_offer` | `id` (64 Hex, SHA256 der Bündeldatei), `seq`, `version`, `size`, `chunks` | Anbieter → Partner | Ich habe dieses Bündel. Beim Verbinden und wenn sich die Datei ändert. |
| `upd_get` | `id`, `from` (Stück-Nr.), `count` (1 bis 32) | Empfänger → Anbieter | Schick mir diese Stücke. Mehr als ein Fenster ist nie angefordert. |
| `upd_gone` | `id` | Anbieter → Empfänger | Dieses Bündel gibt es nicht mehr (neu veröffentlicht, Datei weg). Der Empfänger wartet auf das neue `upd_offer`. |

**Datenpaket:** neue Art `RelayPacketKind.UpdateChunk = 4`: `[4][id-Anfang 8 Byte][Stück-Nr. int32 LE][Daten ≤ 1024]` (gesendet werden 900, wie beim Schnappschuss; `RelayLimits.MaxSnapshotChunkBytes` gilt entsprechend). Der `id`-Anfang trennt verspätete Stücke eines alten Bündels von denen des neuen. Stück-Nr. < 0, leere Daten, zu große Daten: `TryDecode` verwirft das Paket wie bei Schnappschuss-Stücken.

**Ablauf beim Empfänger** (`UpdateTransfer`, eine Instanz je Sitzung, in `RelayHost.HandlePacket` und `RelayClient.ReceiveLoop` eingehängt, vor dem `Json`-Zweig):

1. `upd_offer` prüfen: Sitzung gebunden (hat einen Spielzustand geschickt); `id` 64 Hex; `size` 1 bis 200 MiB; `chunks` = ceil(`size`/900); `seq` **> installiertes `seq`** und > bereits bereitgestelltes; die Kennung steht nicht in der Sperrliste (3 gescheiterte Versuche). Sonst nur ein Logzeile und Ende.
2. 15 s nach dem Verbinden **und** nicht, solange ein Schnappschuss ankommt (`snap_begin` bis `snap_done`), beginnen.
3. `incoming/<id>.part` öffnen (ein anderes `.part` wird gelöscht). Länge auf ein Vielfaches von 900 abschneiden, `from` = Länge/900. Das ist das **Fortsetzen**: nach einem Abbruch (Verbindung, Neustart des Relays, Wechsel Host/Beitretender) macht ein neues `upd_offer` an derselben Stelle weiter. (`RelayFileStore.CleanupTemporaryFiles` löscht nur `*.part` direkt in `mpDir`; der Unterordner `update/incoming` bleibt, das ist so gewollt und wird getestet.)
4. `upd_get {id, from, count: 32}` senden. Stücke müssen **genau** in der erwarteten Reihenfolge kommen; falsche `id`, falsche Nummer, Stücke ohne offene Anfrage: verworfen, einmal je Sitzung geloggt. Sind die 32 da, nach **mindestens 100 ms** Abstand die nächste Anfrage. Kommt 20 s lang nichts, dieselbe Anfrage noch einmal.
5. Nach dem ersten Fenster (Kopf und Signatur sind da, weniger als 30 KB): `UpdateBundle.TryReadHeader` prüft Magie, Länge, Signatur, Manifest, `seq`/`version` gegen das Angebot. **Schlägt das fehl, wird nach 29 KB abgebrochen, statt 40 MB zu laden.**
6. Nach dem letzten Stück: Länge, SHA256 == `id`, dann der volle Lauf aus Abschnitt 4 (jeder Datei-Hash). Gelingt er: Datei nach `staged/<id>.mmpu` verschieben (atomar), `staged.json` schreiben, ein älteres Bereitgestelltes löschen, `mp_update.json` auf `staged` setzen. Sonst: Datei löschen, `seq`/`id` in die Sperrliste, loggen.

**Ablauf beim Anbieter:** liegt `update/offer/bundle.mmpu`, wird es **einmal je Änderung** (Größe + Zeitstempel) geprüft und gehasht (40 MB, unter 0,5 s) und nur angeboten, wenn die Signatur stimmt. Alle 5 s schaut `Tick` nach, ob sich die Datei geändert hat (dann neues `upd_offer`; ein laufender Abruf bekommt `upd_gone`). Auf `upd_get` liest er höchstens 32 Stücke ab `from` aus der Datei (geteilt geöffnet, wird sie ersetzt, kommt `upd_gone`) und sendet sie unter der Schreibsperre der Sitzung wie die Crash-Berichte. Anfragen über 32 oder für eine fremde `id`: verworfen.

**Grenzen** (neu in `RelayLimits`, in der README-Tabelle ergänzen): Bündel 200 MiB, Stück 900/1024 Byte, Fenster 32, Mindestabstand der Anfragen 100 ms (= höchstens rund 290 KB/s, 40 MB in 2,5 bis 5 Minuten je nach Laufzeit), ein Abruf je Sitzung, höchstens 3 Versuche je Bündel-`id`.

**Warum nicht den Schnappschuss-Weg:** der schickt alles in einer Schleife und blockiert dabei den Kanal; bei 40 MB wären Spielzustände minutenlang hinter den Update-Bytes. Das Fenster hält die Warteschlange bei höchstens 29 KB.

## 7. Wo ihre Dinge liegen

| Was | Woher das Relay es weiß |
|---|---|
| **Eigene Exe** | `Environment.ProcessPath`. Nur zulässig, wenn der Dateiname (ohne Endung) `mt-relay` ist (also nicht `dotnet`: so kann ein Entwicklerlauf nie sich selbst ersetzen). Ersetzt wird genau diese Datei: die Autostart-Verknüpfung (`Mistria Co-op Helper.lnk`) bleibt gültig, egal ob `%LOCALAPPDATA%\MistriaMultiplayer` oder ein selbst gewählter Ordner. Der Ordner muss beschreibbar sein (Probe vor dem Start). |
| **Fenster-Exe** | `mt-relay-mit-Fenster.exe` **im selben Ordner**, nur wenn sie dort liegt. |
| **Spielordner** | **Nicht** aus dem Eltern-Ordner von `mpDir` (das ist `%LOCALAPPDATA%\FieldsOfMistria`, der *Datenordner* des Spiels, nicht der Installationsordner). Neue Klasse `GameLocator`, eine Übersetzung von `Find-GameDir` aus `Common.ps1`: Steam-Pfad aus der Registry (`HKCU\Software\Valve\Steam\SteamPath`, **neu auch in `SteamLibrary.DefaultSteamRoots`**, das heute nur `ProgramFiles(x86)\Steam` kennt), `steamapps\libraryfolders.vdf` (vorhandenes `SteamLibrary.LibraryFolders`), `appmanifest_2142790.acf` (`installdir`), Prüfung, dass der Ordner existiert. Vorrang: `--game-dir` / `MOMI_GAME_DIR`. Das Ergebnis steht in `update/paths.json`, wird aber bei jeder Installation **neu bestimmt** und mit `Guessed Location` von MOMI verglichen. |
| **Mod-Ordner** | `<Spiel>\mods\Multiplayer`. Muss **schon existieren** und ein `manifest.json` mit `"name": "Multiplayer"` haben: das Relay legt nie einen Mod neu an (das ist die Ersteinrichtung, also `Setup.bat`). |
| **MOMI-CLI** | `%LOCALAPPDATA%\MistriaMultiplayer\momi\ModsOfMistriaInstaller-cli.exe` (derselbe Ort wie `Get-Momi` in `Common.ps1`). Passt der SHA256 aus dem Manifest: benutzen. Sonst laden (Abschnitt 8, Schritt 4). Wer von Hand eingerichtet hat, hat dort nichts, das Relay lädt MOMI dann einmal (etwa 130 MB, daher dauert das erste Update länger). |
| **Update-Daten** | `<mpDir>\update\` mit `offer\`, `incoming\`, `staged\`, `backup\`, `installed.json`, `install.json` (Journal), `attempts.json`, `paths.json`, `momi-<seq>.log`. Liegt in `mpDir`, also folgen Tests und Laborläufe mit `--dir` ganz von allein ihrem eigenen Ordner. **Seit 5.5.3:** `install.json` und der Zähler, der gilt, liegen neben der Exe in `<Programmordner>\update` (dort schreibt kein fehlerhafter Mod aus Versehen; ein böswilliger erreicht den Ordner per `..`, gemessen 09.12.2026, es schützt allein die Prüfung im Relay); `installed.json` im Datenordner wird nur noch mitgeschrieben, und ein Journal wird beim Wiederaufnehmen gegen selbst berechnete Pfade geprüft (MODLOG 09.12.2026, `UpdateJournalTrustTests`). |
| **Spiel läuft?** | Windows: ein Prozess, dessen Name mit `FieldsOfMistria` beginnt (wie `Assert-GameClosed`); **und/oder** `SteamSetup.GameAlive(mpDir)` (vorhanden: `out.json`/`mp_control.json` jünger als 30 s). Eines von beiden genügt für „läuft“. Nur lesen, nie beenden. |

## 8. Installation (Zustandsmaschine mit Journal)

`UpdateService` (ein Hintergrundlauf im Relay, wie `CrashReporter.RunAsync`) prüft alle 5 s. Ausgelöst wird, wenn **alle** gelten: bereitgestelltes Bündel da, `seq` > installiert, Relay läuft seit mindestens 30 s, Spiel seit 20 s nicht gelaufen, weniger als 3 Versuche für diese `id`. Beim Start des Relays gilt dasselbe, also installiert sich ein über Nacht bereitgestelltes Update beim nächsten Windows-Start.

Jeder Schritt schreibt zuerst das **Journal** `install.json` (`{ id, seq, step, backup, oldExe, oldSeq }`, über `.tmp` + Verschieben):

| # | Schritt | Fehler → Rückweg |
|---|---|---|
| P0 | **Vorprüfung:** Spielordner gefunden, `mods\Multiplayer` da, Schreibprobe (Datei anlegen und löschen) in `mods\`, im Ordner der Exe und in `update\`, freier Platz ≥ 2 × Bündel + 200 MB (+ 200 MB, wenn MOMI geladen werden muss), Bündel **noch einmal** voll geprüft (Signatur, `seq` > installiert), Spiel zu. | Nichts angefasst. `failed` mit Grund, eine Zählung. |
| P1 | **Entpacken in Nebenordner:** `mods\.Multiplayer.new-<seq>` (jede Datei beim Schreiben gehasht), Relay-Exe als `<exe>.new` im Ordner der Exe, abgeleitete Fenster-Exe als `…mit-Fenster.exe.new`. Gleiche Platte wie das Ziel, damit das Umbenennen atomar ist. | Nebenordner löschen. |
| P2 | **MOMI bereit:** Datei da und SHA256 stimmt, sonst nach `momi\<datei>.part` laden (nur `https`, nur `github.com` und `*.githubusercontent.com` über Weiterleitungen, höchstens 200 MB, SHA256 gegen das Manifest, dann verschieben). | Nichts angefasst (Download vor dem Tausch). |
| P3 | **Mod tauschen:** Ist `modTree` des Bündels gleich dem des installierten Ordners, **entfallen P3 und P4** (reine Relay-Änderung, kein MOMI-Lauf). Sonst: `mods\Multiplayer` → `mods\Multiplayer.bak-<oldSeq>` (ein älteres `.bak-*` wird gelöscht), `.new-<seq>` → `Multiplayer`. Zwei Umbenennungen, Journal vor und nach jeder. | Rückweg R. |
| P4 | **MOMI** mit leerer Eingabe (wie `Invoke-Momi`, höchstens 10 Minuten, Ausgabe nach `update\momi-<seq>.log`). Erfolg nur, wenn `Guessed Location` = Spielordner **und** `compile gate: OK` **und** `mod(s) installed` (`Test-MomiLog` 1:1). Die Rückgabe des Prozesses zählt nicht (MOMI endet mit leerer Eingabe mit einem harmlosen Fehler, wie unter Linux). | Rückweg R **mit** erneutem MOMI-Lauf für den alten Mod. |
| P5 | **Relay tauschen:** `<exe>` → `<exe>.old`, `<exe>.new` → `<exe>` (Windows erlaubt das Umbenennen einer laufenden Exe; bis zu 5 Versuche im Abstand von 1 s wegen Virenscanner). Dasselbe für die Fenster-Exe, falls vorhanden. | Zurückbenennen, dann R. |
| P6 | **Abschluss:** `installed.json` (`seq`, `version`, `id`, Zeit), `mp_update.json` auf `installed`, Journal auf `done`, bereitgestelltes Bündel löschen. `.bak-*` und `<exe>.old` **bleiben** als Notanker liegen (bis zum nächsten Update). | – |
| P7 | **Neustart** (Abschnitt 9). | – |

**Rückweg R:** neuen `mods\Multiplayer` löschen, `.bak-*` zurückbenennen, Nebenordner und `.new`-Dateien löschen, falls P4 schon lief: MOMI noch einmal mit dem alten Mod laufen lassen (nach bestem Wissen, Ergebnis in `relay.log`; das Spiel bleibt zu), `attempts.json` zählt hoch, `mp_update.json` auf `failed` (Grund, `seq`), Relay unverändert. Alles in `relay.log` mit `[UPDATE]`.

**Absturz mitten drin** (Strom weg, Relay beendet): beim Start liest `UpdateService` das Journal. Steht dort etwas anderes als `done`, läuft **zuerst** Rückweg R, bevor irgendetwas anderes passiert. War das Spiel schon gelaufen, wird nur der Ordner zurückgestellt; der MOMI-Lauf bleibt als „offen“ im Journal und wird nachgeholt, sobald das Spiel zu ist.

**Wiederholen:** höchstens 3 Versuche je `id`; danach wartet das Relay auf ein neueres `seq` (kein Dauerlauf, kein Dauer-MOMI).

**Das Spiel startet mitten in der Installation.** Der Dienst prüft alle 500 ms (nur Lesen):
- Vor P4 (Ordner tauschen, Entpacken): sofort abbrechen, Rückweg R (billig, nur Umbenennungen).
- **Während MOMI läuft:** MOMI wird **nicht** abgebrochen (halb geschriebenes `data.win` wäre schlimmer). Danach zählt das Ergebnis wie sonst; war es ein Erfolg, bleibt es dabei und steht als Warnung im Protokoll (`mp_update.json`: `game_started_during: true`); das Spiel, das mitten im Tausch startete, sollte sie einmal neu starten.
- Nach P4 (Relay tauschen): egal, das Spiel berührt die Relay-Exe nicht.
Mit diesem Zeitfenster rechnet der Plan nicht weg: es ist klein (MOMI braucht wenige Minuten, das Spiel braucht beim Start selbst einige Sekunden, bis es `data.win` liest, und sie hat es gerade geschlossen), aber nicht null. Der Rückweg bei Fehlern fängt Zerstörtes ab, nicht jeden unglücklichen Neustart. Steam selbst lässt sich nicht daran hindern, das Spiel zu starten.

**Spielstände** werden nie berührt (kein Lesen, kein Kopieren, kein Löschen). Nur `mods\Multiplayer`, `data.win` über MOMI und die Relay-Exen ändern sich.

## 9. Neustart des Relays (Windows)

Nach P6 beendet sich das Relay nicht einfach, sondern in dieser Reihenfolge (`UpdateService.Restart`):

1. Alle Sitzungen und Hintergrundläufe sauber beenden (der Abbruchtoken von `Program.Main`, derselbe Weg wie Strg+C), `mp_status.json` löschen. **Das Mutex wird freigegeben** (`Dispose`).
2. Neuen Prozess starten: `ProcessStartInfo { FileName = <ProcessPath>, WorkingDirectory = <Ordner>, UseShellExecute = true, Arguments = <ursprüngliche Argumente> + " --restarted <nonce>" }`. `UseShellExecute = true`, damit nichts geerbt wird und kein Fenster aufblitzt (die Exe hat keine Konsole). Das ist derselbe Pfad wie der der Autostart-Verknüpfung, also startet exakt die Datei, auf die auch Windows beim Anmelden zeigt.
3. Der neue Prozess nimmt das Mutex (bei `--restarted` mit Wartezeit bis 15 s, sonst wie bisher sofort), schreibt `update\restart_ok` mit der `nonce` und räumt `*.old` der **vorletzten** Generation auf. Das Relay mit dieser Zeile im Log heißt „gesund“.
4. Der alte Prozess wartet bis zu 20 s auf `restart_ok` mit seiner `nonce`.
   - **Da:** beendet sich (Exit 0).
   - **Nicht da** (neue Exe startet nicht oder hängt): den gestarteten Prozess **über seine Prozess-Nummer** (nicht nach Namen) beenden, falls er noch läuft, Relay-Exe zurückbenennen (`.old` → Originalname, die kaputte nach `.bad`), **Rückweg R für den Mod** (der Mod gehört zum Relay des Bündels; MOMI läuft dafür noch einmal), `failed` melden, das alte Relay mit `--restarted` erneut starten, beenden.

Beim Update eines Relays, das **von Hand mit Argumenten** gestartet wurde (`join`, `--dir …`), bleiben diese Argumente erhalten.

## 10. Was der Mod tut (nur lesen, eine Datei, drei Meldungen)

Das Relay schreibt atomar (`.tmp` + Verschieben, wie `StatusReporter`) `mp_update.json` in `mpDir`:

```json
{ "state": "staged|installing|installed|failed|dryrun_ok|idle",
  "seq": 7, "version": "5.2.0-beta4", "mod_changed": true,
  "progress": 42, "why": "", "game_started_during": false, "at": "2026-12-07T10:42:00Z" }
```

`progress` (0 bis 100) wird nur beim Laden geschrieben, höchstens alle 5 Sekunden und nur bei Änderung um 5 Punkte, damit die Schreibrate niedrig bleibt (`SLIMDATA`-Regel: nichts schreiben, wenn nichts passiert).

Der Mod (GML, `mp_presence_poll`, alle 30 Bilder, dieselbe Stelle wie die Verbindungs-Meldungen) liest die Datei mit `try_read_json_file` und zeigt je `(state, seq)` **einmal**:

| `state` | Meldung (neue Schlüssel in `eng.toml`) | Bedingung |
|---|---|---|
| `staged` | `update_ready_*` = „Update ready“ / „It installs when you close the game. Takes about a minute.“ | Datei neu für dieses `seq`. |
| `installing`, oder `installed` mit `game_started_during` und alter Version | `update_busy_*` = „Update is being installed“ / „Please close the game and wait about a minute.“ | gemerkt als `installing`. |
| `installed` | `update_done_*` = „Update installed“ / „You now have version {}.“ | `mod_changed` und `version` = `MT_VERSION`. Reine Relay-Updates bleiben still. |
| `failed` | `update_failed_*` = „The update did not work“ / „Your old version is kept. Please send relay.log.“ | Datei neu für dieses `seq`. |

Seit feat/update-popups sind das Spiel-Popups mit „OK“ statt Toasts (nie über Menü, Szene, Fade oder anderem Popup); unter Windows zeigt das Relay zusätzlich Desktop-Hinweise (`UpdateNotice.cs`).

„Schon gezeigt“ merkt sich der Mod in **seiner eigenen** Datei `update_seen.json` (`save_text_file`, ein Schreiber je Datei, das Relay schreibt dort nie). Die Meldung kommt über die vorhandene Warteschlange `mp_presence_toast`; weil die ein `{}` für den *Namen der Partnerin* füllt, bekommt sie eine kleine Schwester `mp_update_toast(_key, _arg)` mit `create_notification(ANCHOR.wrap_for_local(mt_tr(_key, [_arg])))`, nur wenn `ANCHOR.get_menu(Menu.InfoToasts) != undefined` (sonst nächster Versuch), wie `mp_version_check`. Die Version-Abweichung zwischen den Partnern meldet bereits `version_mismatch`; das bleibt.

## 11. Versionierung

- `seq` (Ganzzahl, strikt steigend) entscheidet. Gespeichert in ihrem `installed.json`; fehlt die Datei, gilt `0`.
- **Verhindert** Rückfall auf ein altes signiertes Bündel (Wiedereinspielen) und doppeltes Einspielen. **Erlaubt** bewusstes Zurückgehen: neues `seq`, älterer Inhalt.
- Die Zählerdatei `~/.config/mistria-mp/update-seq` erhöht `publish-update.sh` **erst nach** erfolgreichem Packen und Prüfen. Kein `--seq` von Hand (eine zu große Zahl würde spätere Updates blockieren).
- `version` ist die Anzeige und zugleich die Version des Mods (`manifest.json`, `MT_VERSION`, `package.sh` prüft die Übereinstimmung schon).
- **Erst-Installation und Setup.bat:** `package.sh` schreibt `update-seq.txt` mit dem `seq` des zeitgleich veröffentlichten Bündels ins Windows-Paket, `Setup.ps1` schreibt daraus `installed.json`. Damit holt ein frisch eingerichteter Rechner nicht sofort denselben Stand noch einmal.
- Mod und Relay eines Bündels gehören zusammen; die Relay-Schnittstelle zum Mod sind nur Dateien in `mpDir`. Wer nur das Relay ändert, veröffentlicht trotzdem ein volles Bündel (`modTree` gleich → kein MOMI-Lauf).

## 12. Veröffentlichen: `tools/publish-update.sh` (ein Befehl nach dem Deploy)

Reihenfolge, wie er arbeitet: `tools/deploy.sh --prod` (er testet den Mod im eigenen Spiel), danach **`tools/publish-update.sh`**. Dasselbe `mod/` aus demselben Stand.

```
publish-update.sh [--init] [--dry-run] [--out <ordner>]
```

1. Vorbedingungen: Arbeitsbaum sauber (`git status --porcelain` leer), `tools/gmlcheck.sh` ohne Fehler, `dotnet test` ohne Fehler, Schlüsseldatei vorhanden (sonst Hinweis auf `--init`), `Update/update-public.key` im Repo passt zum privaten Schlüssel.
2. `seq` = Zähler + 1 (noch nicht gespeichert).
3. `UPDATE_SEQ=<seq> tools/package.sh` (baut Mod und die Relays einmal; das Windows-Paket enthält `update-seq.txt`).
4. `dist/relay-linux/mt-relay update-pack …` mit Mod aus `dist/Multiplayer`, Relay `dist/relay-windows/mt-relay.exe`, MOMI-URL und SHA256 **aus `tools/windows/Common.ps1` gelesen** (`$MomiUrl`, `$MomiSha256`; eine einzige Quelle, keine zweite Kopie). Ausgabe `dist/update/bundle.mmpu`.
5. `update-verify dist/update/bundle.mmpu` (eingebauter Schlüssel!). Das fängt „Relay ohne oder mit anderem Schlüssel gebaut“ ab, **bevor** etwas ihr Relay erreicht, das dann alles ablehnen würde.
6. Atomar in den Anbieter-Ordner: `cp` nach `<mpDir>/update/offer/bundle.mmpu.tmp`, `mv` darüber. `<mpDir>` = `MISTRIA_MP_DIR` oder `~/.local/share/FieldsOfMistria/momi_mp`. (Welchen Ordner sein laufender Relay-Dienst wirklich benutzt, steht in dessen Dienstdatei und ist beim ersten echten Lauf **einmal zu prüfen**; dieser Plan fasst den Dienst nicht an.) Sein Relay bemerkt die neue Datei in höchstens 5 s und bietet sie an, **kein Neustart nötig**.
7. Zähler erhöhen, `last-published.json` (`seq`, `version`, `commit`, `id`) schreiben, `--out` statt Schritt 6 kopiert nur dorthin (für Tests).
8. Ausgabe: `seq`, `version`, `id`, Größe, „bei ihr, sobald sie das nächste Mal mit dir verbunden ist“.

`--dry-run` setzt `"dryRun": true` im Manifest (Abschnitt 17). Das alte Paket-Hochladen (`package.sh upload`) bleibt unverändert und nur für die Erst-Installation.

Zwei Punkte, die aus der Reihenfolge folgen: **Sie bekommt das Update nur, wenn sie mit ihm verbunden ist** (er hostet oder sie tritt ihm bei, sein Relay läuft), und es kommt **ohne sein Zutun an**, auch wenn er das Spiel nicht offen hat, solange sein Relay läuft und sie sich verbindet (eine Verbindung ohne laufendes Spiel gibt es allerdings nicht, siehe nächster Absatz). Im Alltag lädt sie also das Bündel **während sie spielt** und installiert **nach dem Schließen**.

Der Download braucht ein verbundenes Paar, weil die Verbindung nur steht, solange sein Spiel im Host-Modus ist. Wer ihr ein Update zustellen will, ohne zu spielen, lässt das Relay im Host-Modus laufen (Spiel offen oder Relay von Hand `host`), sie tritt bei, Spiel zu. Das ist kein neuer Zwang gegenüber heute.

## 13. Linux (seine Seite und ein Linux-Beitretender)

- **Seine Seite braucht nichts außer** Signieren (`update-pack`, `update-verify`, `update-keygen` in derselben Exe) und Anbieten/Ausliefern (`UpdateTransfer`, Abschnitt 6). Sein Relay installiert nichts.
- **Ein Linux-Relay als Empfänger** nutzt denselben `UpdateTransfer`-Code und **stellt bereit**, installiert aber nicht: `UpdateInstaller` ist nur unter Windows aktiv (`OperatingSystem.IsWindows()`). Was dort anders ist und später in `update/paths.json` stehen müsste: Mod-Ordner `~/mistria-mods/Multiplayer` (so legt es `deploy.sh` ab, MOMI sucht relativ zu `HOME`), MOMI-CLI `~/.local/opt/momi/v0.18.0/ModsOfMistriaInstaller-cli-linux` (kein Download dort, das gibt es nur in `deploy.sh`), eigene Exe ersetzen = `File.Move` darüber (kein `.old`-Trick nötig), Neustart über den Dienst (`systemctl --user restart`) statt eigenem Prozess, „läuft das Spiel?“ über `/proc`. Das Manifest hat bisher nur eine **Windows**-Relay-Datei; ein Linux-Empfänger bräuchte ein eigenes Bündel (`relay/MistriaTogether.Relay-linux`). Deshalb: **nicht Teil dieser Arbeit**, aber nichts im Entwurf verbaut es.

## 14. GitHub (zurückgestellt) und was nebenbei auffällt

Der Auftrag nannte zuerst „alles auf GitHub laden“. Der gewählte Weg ist sein PC, der Code liegt ohnehin im Git. Das Bündel-Format und die Prüfung sind **unabhängig vom Weg**: Eine spätere `GitHubUpdateSource` könnte dieselbe `.mmpu` als Release-Anhang laden (das Relay fragt `releases/latest` ab), und `UpdateBundle`/`UpdateInstaller` blieben unverändert. Vorteil wäre: Update auch ohne verbundenen Partner. Nachteile: Veröffentlichen heißt Hochladen (nichts Privates im Repo, aber ein öffentliches Release), Rate-Limit der API, eine eigene Netz-Schicht im Relay, die es heute nicht gibt (nur MOMI wird geladen). Nicht gebaut.

Nebenbei: `Common.ps1` `Stop-OwnRelay` beendet auf diesem Stand noch **nach Namen** (`Get-Process -Name 'mt-relay',…`). Das Relay selbst macht das nie, aber das Skript sollte wie die Windows-Skripte auf dem Zweig mit der Lehre nur Prozesse mit **vollem Pfad** beenden. Gehört nicht in diese Änderung, steht nur der Vollständigkeit halber hier.

## 15. Bedrohungen und was sie nicht schaffen

| Angriff / Panne | Folge | Schutz |
|---|---|---|
| Beitrittscode durchgesickert, Fremder verbindet sich als Host/Beitretender und bietet ein Bündel an | Keine Ausführung, Bündel wird abgelehnt (keine Signatur). Höchstens 29 KB Verkehr (frühe Kopf-Prüfung). | Signatur, früher Abbruch, Sperrliste, nur gebundene Sitzung. |
| Mann in der Mitte (LiteNetLib ist unverschlüsselt) | Kann nichts unterschieben, nur mitlesen oder stören. | Ed25519 über Manifest, SHA256 je Datei. |
| Sein Relay oder PC kompromittiert | Wer an `update-signing.key` kommt, kann ihr Programme schicken. Wer nur an sein Relay kommt, nicht. | Schlüssel nur dort, 600, nicht in Backup/Drive; Verlust-Plan Abschnitt 5. |
| Altes, gültig signiertes Bündel wird erneut angeboten | Wird abgelehnt (`seq` nicht größer). | `seq` > installiert. |
| Pfad-Tricks im Manifest (`..`, Laufwerke, `CON`) | Abgelehnt, bevor etwas geschrieben wird. | Pfadregeln Abschnitt 4. Ziel bestimmt der Installer. |
| Platte füllen | Begrenzt: ein Abruf, höchstens 200 MiB, Teil-Datei gelöscht bei Abbruch/Fehler. | `RelayLimits`, Vorprüfung freier Platz. |
| MOMI-Download manipuliert | SHA256 aus dem signierten Manifest stimmt nicht: wird nicht ausgeführt. | Prüfsumme, `https`, Host-Liste. |
| Stromausfall / Absturz mitten im Tausch | Beim nächsten Start Rückweg R. | Journal. |
| Neues Relay startet nicht | Altes beendet sich erst nach `restart_ok`; sonst Rückweg. | Abschnitt 9. |

Die Verbindung selbst bleibt unverschlüsselt wie bisher; dieser Plan verspricht Echtheit, keine Vertraulichkeit.

## 16. Änderungen am Code (für die Umsetzung)

Neu, alles unter `relay/MistriaTogether.Relay/Update/` (je Datei unter 400 Zeilen):

| Datei | Inhalt |
|---|---|
| `UpdateBundle.cs` | Manifest-Modell, Lesen/Schreiben/Prüfen, Pfadregeln, Entpacken mit Hash, `TryReadHeader`, Fenster-Exe-Ableitung (`MakeWindowed`). |
| `UpdateKeys.cs` | eingebauter öffentlicher Schlüssel, `Generate`, `Sign`, `Verify` (BouncyCastle `Ed25519Signer`). |
| `UpdateTransfer.cs` | Anbieten und Holen je Sitzung (Abschnitt 6), mit `IUpdateLink { Task<bool> SendAsync(byte[], CancellationToken) }` als Nahtstelle (Host: Schreibsperre der Sitzung, Beitretender: `RelayTransport`). |
| `UpdateStore.cs` | Pfade, `installed.json`, `staged.json`, `attempts.json`, `mp_update.json` (atomar), Aufräumen. |
| `UpdateInstaller.cs` | Zustandsmaschine P0 bis P6, Journal, Rückweg R, Wiederherstellung beim Start. Nahtstellen: `IGameProbe`, `IMomiRunner`, `IFileSwap`. |
| `GameLocator.cs` | Spielordner (Registry, vdf, acf), „läuft das Spiel?“. |
| `MomiRunner.cs` | laden, SHA256, ausführen, Protokoll prüfen. |
| `UpdateService.cs` | Hintergrundlauf (Auslöser, Entprellen, Wiederholungsgrenze), Neustart. |

Geändert (klein): `RelayMessages.cs` (`RelayPacketKind.UpdateChunk`, drei Steuer-Records, Parser), `RelayPacketCodec.cs` (Kodieren/Dekodieren/Grenzen), `RelayLimits.cs` (Konstanten), `RelayHost.cs` und `RelayClient.cs` (je rund 15 Zeilen: `UpdateTransfer` je Sitzung anlegen, Pakete weiterreichen, Tick), `Program.cs` (Betriebsarten `update-keygen`, `update-pack`, `update-verify`; `--restarted`; Dienst starten; Neustart nach dem `finally`; Mutex mit Wartezeit), `SteamLibrary.DefaultSteamRoots` (Registry-Wert), `MistriaTogether.Relay.csproj` (eingebettete Ressource), `README.md` (Tabelle der Grenzen), `tools/package.sh` (`UPDATE_SEQ`, `update-seq.txt`), `tools/windows/Setup.ps1` (`installed.json` schreiben), Mod (`mp_update_toast`, Abfrage in `mp_presence_poll`, drei Schlüssel in `eng.toml`), `docs/LIES-MICH-WINDOWS.txt` (ein Absatz: ab diesem Stand aktualisiert sich das von selbst), `MODLOG.md`. Neu: `tools/publish-update.sh`.

## 17. Testplan

### 17.1 Automatisch (im Relay-Testprojekt, Wegwerf-Schlüssel, temporäre Ordner, kein Netz, kein Spiel)

Alle Tests legen ihre Bäume unter `Path.GetTempPath()/MistriaTogether.Relay.Tests/<guid>` an (wie `CrashReportTests`) und räumen auf. Kein Test benutzt Port 7777/7778, `%LOCALAPPDATA%` oder echte Prozesse außer Punkt 7.

1. **`UpdateBundleTests`**
   - Hin und zurück: packen, lesen, alle Dateien gleich.
   - Falscher Schlüssel, ein Bit im Manifest, ein Bit in der Signatur, ein Bit in der Magie, abgeschnittene Datei, angehängte Bytes, `manifestLen` = 0 und riesig: abgelehnt.
   - Ein Bit in einer Nutzdatei: Signatur gültig, **Hash-Prüfung schlägt an**.
   - Pfade: `mod/../x`, `/etc/x`, `C:\x`, `mod\a`, `mod//a`, `mod/a.`, `mod/CON`, `mod/a` und `mod/A` (doppelt), 501 Dateien, Summe über 200 MiB, Pfad außerhalb von `mod/` und `relay/`, `relay/Fremd.exe`: jeweils abgelehnt.
   - `mod/manifest.json` fehlt oder `name`/`version` passen nicht.
   - `seq` im Angebot ≠ `seq` im Manifest.
   - `TryReadHeader` mit nur den ersten 29 KB: gültig → `true`, gefälscht → `false`.
   - `MakeWindowed` an einer künstlichen PE-Datei (Subsystem 2 → 3, nichts sonst verändert; keine PE-Datei → Fehler, Original unverändert).
2. **`UpdateKeysTests`:** `Generate` schreibt 32 Byte Base64, Modus 600 (nur Linux, sonst übersprungen), **überschreibt nie** (zweiter Aufruf Fehler), öffentlicher Schlüssel passt; ohne eingebauten Schlüssel (`Public == null`) lehnt `Verify` alles ab.
3. **`UpdateCodecTests`** (in die bestehenden `RelayPacketCodecTests`/`RelayMessageTests`): `UpdateChunk` hin und zurück, Grenzen (leer, > 1024, Stück-Nr. < 0), `upd_*` parsen, kaputte Felder (`count` 0 oder 33, `id` falsch lang) → `null`; ein alter Codepfad verwirft Art 4 nicht anders als eine unbekannte.
4. **`UpdateTransferTests`** (zwei `UpdateTransfer` über eine Speicher-Verbindung mit einstellbarem Abbruch):
   - Volle Übertragung von 300 KB: Datei gleich, `staged/<id>.mmpu` da, `mp_update.json` = `staged`.
   - **Fenster:** nie mehr als 32 Stücke unterwegs; Abstand ≥ 100 ms (mit eingespeister Uhr).
   - **Fortsetzen:** Verbindung nach Stück 40 trennen, neues `upd_offer`, es geht bei 40 weiter (Teil-Datei bleibt, wird nicht neu geladen); `.part` von `CleanupTemporaryFiles` im `mpDir` verschont.
   - `upd_gone` mitten im Abruf, danach neues Angebot: wechselt sauber, altes `.part` weg.
   - Verspätetes Stück mit fremdem `id`-Anfang, Stück außer der Reihe, Stück ohne offene Anfrage: verworfen, Zustand unverändert.
   - Gefälschtes Bündel mit richtiger Größe: Abbruch **nach dem ersten Fenster**, kein weiteres `upd_get`.
   - Richtige Hash-Summe, **falsche Signatur**: am Ende abgelehnt, `.part` weg, Sperrliste zählt.
   - Angebot mit `seq` ≤ installiert, `size` 0 oder > 200 MiB, `id` kein Hex, Sitzung nicht gebunden: nicht angenommen, kein `upd_get`.
   - Anbieter: Datei ohne gültige Signatur wird **nicht** angeboten; Datei wird zwischen zwei `upd_get` ersetzt → `upd_gone`; `upd_get` für fremde `id` oder `count` 33: ignoriert.
5. **`UpdateInstallerTests`** (Spielordner `game/` mit `steam_api64.dll` und altem `mods/Multiplayer`, Relay-Exe `app/mt-relay.exe` als Attrappe, **MOMI als Attrappe** `IMomiRunner`, Spiel-Prozess als `IGameProbe`):
   - **Erfolg:** neuer Mod-Ordner Byte für Byte wie im Bündel, `.bak-<seq>` hält den alten, Exe neu und `.old` hält die alte, `installed.json` und `mp_update.json` stimmen, Journal `done`, MOMI genau einmal gerufen.
   - **MOMI scheitert** (kein `compile gate: OK`, falsches `Guessed Location`, leere Ausgabe, Ausnahme, Zeitüberschreitung): Mod-Ordner **Byte für Byte wie vorher**, Exe unverändert, MOMI ein zweites Mal gerufen (für den alten Mod), `failed`, `attempts` +1.
   - **Spiel läuft beim Start:** nichts angefasst (Baum-Hash vorher = nachher), Zustand bleibt `staged`.
   - **Spiel erscheint** vor P3 / während P3 / nach P3 (Attrappe schaltet an einer Stelle um): vor MOMI Rückweg ohne MOMI-Lauf; währenddessen wird MOMI **nicht** abgebrochen, Ergebnis mit Warnung `game_started_during`.
   - **Absturz-Wiederherstellung:** Journal auf jedem Zwischenstand (`mod_swapping`, `mod_swapped`, `momi_running`, `exe_swapping`) künstlich zurücklassen; neuer `UpdateService` stellt den ursprünglichen Zustand her (Baum-Hash gleich) und holt den MOMI-Lauf nach, wenn das Spiel zu ist.
   - **Exe-Tausch scheitert** (Attrappe wirft beim zweiten `Move`): Zurückbenennen, Mod zurück, Exe unverändert.
   - **Relay-only:** gleicher `modTree` → weder Mod-Tausch noch MOMI-Lauf, Exe getauscht.
   - **Fenster-Exe:** nur ersetzt, wenn sie vorhanden war; Subsystem 3.
   - **Schutz:** Stand ≤ installiert, Spielordner nicht gefunden, `mods/Multiplayer` fehlt oder hat fremden `name`, Zielordner nicht beschreibbar (Linux: `chmod`), zu wenig Platz (Attrappe), Prozessname `dotnet` statt `mt-relay`/`mt-relay-mit-Fenster`: jeweils **nichts verändert** (Baum-Hash), klare Meldung.
   - **MOMI-Download** (`HttpMessageHandler`-Attrappe): richtiger Hash → verschoben; falscher Hash → gelöscht und nicht benutzt; vorhandene Datei mit richtigem Hash → kein Netz; Weiterleitung auf fremden Host → abgelehnt; Größe über 200 MB → abgebrochen.
   - **`dryRun`:** alles bis P2, nichts getauscht, Nebenordner weg, `installed.json` unverändert, `mp_update.json` = `dryrun_ok`.
   - **Wiederholungsgrenze:** nach 3 gescheiterten Versuchen für dieselbe `id` kein vierter.
6. **`UpdateServiceTests`** (eingespeiste Uhr und Spiel-Attrappe): löst erst nach 20 s ohne Spiel aus; ein Spiel, das nach 10 s wieder startet, setzt den Zähler zurück; Relay-Start mit bereitgestelltem Bündel installiert nach 30 s; ein neueres bereitgestelltes `seq` ersetzt ein älteres; `restart_ok` mit falscher `nonce` zählt nicht.
7. **Prozess-Test (nur Linux/mac, übersprungen unter Windows):** Attrappen-MOMI als kleines Shell-Skript, das `Guessed Location`, `compile gate: OK`, `mod(s) installed` druckt (und eines, das nichts druckt) und über die echte `MomiRunner` mit umgeleiteter leerer Eingabe läuft; zeigt, dass Ausgabe/Fehlerausgabe/Ende ohne Tastendruck funktionieren.
8. **Integrationstest** (`MistriaTogether.Relay.IntegrationTests`, echtes LiteNetLib auf einem **vom System gewählten freien Port**, nicht 7777/7778): Host mit `offer/bundle.mmpu`, Beitretender mit Wegwerf-Schlüssel und eigenem `--dir`; nach dem Verbinden steht das Bündel im `staged` des Beitretenden. Gleichzeitig laufen Spielzustände weiter: `out.json` ändern, `remote.json` zieht innerhalb der üblichen Zeit nach (Beleg, dass die Fenster den Kanal nicht blockieren).
9. **Skripte/Rest:** `bash -n tools/publish-update.sh`, `shellcheck`, falls vorhanden. Trockenlauf von `publish-update.sh --out <ordner>` mit Wegwerf-Schlüssel (`MISTRIA_UPDATE_KEY`) und einem Wegwerf-`update-public.key`; danach `update-verify`. `pwsh`-Syntaxprüfung (`[System.Management.Automation.Language.Parser]::ParseFile`, nur parsen, keine Funktion ausführen) für `Setup.ps1`. `tools/gmlcheck.sh <worktree>` für die GML-Änderung.
10. **Vor dem Zusammenführen:** `dotnet build -c Release` und `dotnet test` im Ordner `relay`, `tools/gmlcheck.sh` für den Mod, `git status` sauber (keine Schlüssel-Datei, keine `dist`-Dateien).

Abdeckung: neue Dateien mindestens 80 % (Pflicht laut Repo-Regeln); die sicherheitsrelevanten (`UpdateBundle`, `UpdateKeys`, Pfadregeln, `UpdateTransfer`-Annahme) jeweils jede Verzweigung.

### 17.2 Trockenlauf auf Windows (Checkliste für das erste echte Update)

Ziel: **das erste echte Update bei ihr ist nicht der erste Versuch.** Zwei Stufen. Er sitzt bei beiden am Telefon oder per Bildschirm, sie muss nichts außer das Spiel schließen und, einmal, die Datei `relay.log` zeigen.

**Voraussetzung A (einmal, von Hand, wie bisher):** Sie spielt das **Paket mit dem ersten update-fähigen Relay** ein (Handschritte aus `LIES-MICH.txt` oder `Setup.bat`) und startet das Relay. Prüfen: `relay.log` zeigt `[UPDATE] ready: key <Kurzfassung>, exe <Pfad>, game <Pfad>, momi <vorhanden|fehlt>, seq 0`. Stimmen **Exe-Pfad, Spielordner und MOMI** nicht (z. B. Spielordner in einer anderen Bibliothek), hier abbrechen und `GameLocator` anpassen, bevor irgendetwas anderes geschieht.

**Stufe 1: Trockenlauf-Bündel** (`publish-update.sh --dry-run`, Manifest `dryRun: true`, `seq` N):

| Schritt | Er | Sie | Erwartet in `relay.log` (`[UPDATE]`) |
|---|---|---|---|
| 1 | Veröffentlicht, sein Relay läuft. | – | bei ihm: `offer seq N` |
| 2 | Hostet, sie tritt bei, beide spielen kurz. | spielt | bei ihr: `offer seq N … accepted`, danach `downloading 10 % … 100 %` (Fortschritt alle 10 %), `staged seq N` |
| 3 | Hält eine Weile die Verbindung offen. | Spiel mitten im Download kurz trennen (Netzwerk aus, 10 s, an). | `connection lost`, nach dem Wiederverbinden `resuming at chunk <Zahl > 0>` und **nicht** bei 0 |
| 4 | – | Mod zeigt im Spiel: „An update is ready. It installs when you close the game.“ | `mp_update.json` = `staged` |
| 5 | – | **Spiel schließen**, sonst nichts. | nach etwa 20 s: `game closed for 20 s, dry run`, `preflight ok (write access exe/mods/update, free <MB>)`, `extracted to <…>.new-N`, `momi <vorhanden|geladen, sha ok>`, `dry run: nothing replaced`, `dryrun_ok` |
| 6 | Prüft: `mods\Multiplayer` unverändert (Dateizeit), kein `.bak-*`, kein `.old`, keine `.new`, Exe unverändert, Spiel startet wie vorher. | Spiel startet und läuft wie vorher. | – |

Erst wenn Stufe 1 sauber ist (insbesondere: MOMI wurde gefunden oder geladen, Schreibproben ok, Wiederaufnahme geht), weiter. **Nicht von Stufe 1 gedeckt** (nur ein echter Lauf zeigt es): Umbenennen der laufenden Exe, Neustart des Relays, der echte MOMI-Lauf. Deshalb:

**Stufe 2: erstes echtes Update** (`publish-update.sh`, `seq` N+1; vorher von ihr/ihm: `saves`-Ordner kopiert, das alte Paket liegt unverändert bereit, **das ist der Rückfall von Hand**):

| Schritt | Erwartet in `relay.log` / auf der Platte |
|---|---|
| 1. Wie Stufe 1, Schritte 1 bis 4. | `staged seq N+1`, Toast „An update is ready …“ |
| 2. Sie schließt das Spiel, **fasst nichts an**. | `game closed for 20 s, installing seq N+1` |
| 3. | `preflight ok`, `extracted`, `momi ok`, `mod swapped (backup Multiplayer.bak-<N>)` |
| 4. | `momi: Guessed Location <Spielordner>`, `compile gate: OK`, `mod(s) installed` (dauert wenige Minuten; **das Spiel in dieser Zeit nicht starten**) |
| 5. | `relay exe replaced (old kept as mt-relay.exe.old)`, `restarting` |
| 6. | Neuer Prozess: `Relay started … --restarted`, `[UPDATE] restart_ok`, im Task-Manager genau **eine** `mt-relay.exe` (und keine zweite) |
| 7. | `installed seq N+1 (5.2.0-beta4)`, `mp_update.json` = `installed` |
| 8. | Sie startet das Spiel: Toast „Updated to 5.2.0-beta4.“, Co-op-Menü zeigt die neue Version, beide sind verbunden ohne „mod doesn't match“. |
| 9. | Er prüft bei ihr (oder lässt es sich zeigen): `mods\Multiplayer` = neuer Stand, daneben `Multiplayer.bak-N`, neben der Exe `mt-relay.exe.old`, Autostart-Verknüpfung zeigt unverändert auf dieselbe Exe. Windows neu anmelden: das Relay startet von selbst, Version stimmt. |

**Fehlerübungen** (je einmal, ohne ihre Spielstände zu gefährden; sinnvoll **vor** dem Verlassen auf das Verfahren):
- **F1 (Rückweg bei MOMI-Fehler):** ein Bündel, dessen `momi.sha256` absichtlich falsch ist (nur zum Testen, signiert), → Erwartung: `momi sha mismatch, not run`, **nichts getauscht**, `failed`, Spiel startet wie vorher, `.bak` fehlt.
- **F2 (Spiel startet mitten drin):** Bündel bereitstellen, Spiel schließen, **nach „extracted“ sofort das Spiel über Steam starten** → Erwartung: `game started, rolled back`, Mod-Ordner wie vorher. Das ist die kritischste Probe; läuft sie schief, bleibt der Plan bei „Update nur mit offenem Hinweis, das Spiel nicht zu starten“.
- **F3 (Absturz):** während P4 das Relay im Task-Manager beenden → Erwartung: beim nächsten Start `journal found, rolling back`, `mods\Multiplayer` wie vorher, MOMI-Lauf nachgeholt, Spiel startet.
- **F4 (Neues Relay startet nicht):** Bündel mit einer Relay-Exe, die sofort endet (signiert, nur zum Testen) → Erwartung: nach 20 s `restart_ok missing`, Exe zurückbenannt, Mod zurück, altes Relay läuft, `failed`.

Wenn eine Übung nicht wie erwartet endet: **nicht** weitermachen, `relay.log` und `momi-<seq>.log` sichern, mit dem alten Paket von Hand zurück.

**Handrückweg jederzeit:** Spiel und Relay beenden (Task-Manager, Reiter „Details“, nur diese Exe), `mods\Multiplayer` löschen und `Multiplayer.bak-N` in `Multiplayer` umbenennen, `mt-relay.exe.old` über `mt-relay.exe` kopieren, MOMI einmal laufen lassen (wie `LIES-MICH.txt`).

## 18. Offene Punkte, Übersprungenes, Risiken

- **Nicht auf Windows geprüft:** Umbenennen der laufenden Exe (so dokumentiert, Virenscanner können eine Sekunde sperren: 5 Versuche), `UseShellExecute`-Neustart ohne Fensterblitz, Ableitung der Fenster-Exe per Subsystem-Wert, MOMI-CLI ohne Eingabe aus einem Prozess ohne Konsole. Deshalb Stufe 1 und die Fehlerübungen.
- **Zeitfenster „Spiel startet mitten in MOMI“** bleibt klein, aber offen (Abschnitt 8).
- **Der Schlüssel ist ein Einzelstück** ohne Widerruf und ohne Drehen ohne Handgriff (Abschnitt 5).
- **Offen für den Umsetzer:** welchen `mpDir` sein Relay-Dienst benutzt (Ziel von `publish-update.sh`); ob `HKCU\Software\Valve\Steam` bei ihr gesetzt ist (Setup.ps1 verlässt sich darauf, das Relay fällt sonst auf `libraryfolders.vdf` und `--game-dir` zurück).
- **Bewusst weggelassen:** GitHub-Quelle, Linux-Installer, Schlüssel-Drehen, Delta-Updates (40 MB sind bei höchstens 290 KB/s drei bis fünf Minuten, einmal je Veröffentlichung), Fortschrittsanzeige im Spiel, Update-Menü, Rückmeldung an ihn, ob sie installiert hat (steht in ihrem `relay.log`).
- **Verändert kein Spielstand**, kein Port-Test, kein Dienst, kein laufender Prozess bei der Planung.

## 19. Update ohne Spiel (Update-Tür, Stand 06.12.2026)

Vorher kam ein Update nur über eine laufende Spiel-Sitzung. Das Titelbild schaltet die Rolle bewusst auf `off` (die Farm soll nicht hinter dem Titel offen stehen), und bei `off` gab es keine Verbindung. Jetzt öffnet das Relay bei `off` eine **Update-Tür** (`relay/MistriaTogether.Relay/Modes/UpdateDoor.cs`), die nur Updates trägt.

- **Gedächtnis:** Startet `AutoRelay` eine echte Sitzung (host oder join) mit brauchbarem Code (beim Beitritt auch mit Adresse), schreibt es Rolle, Ziel, Port und Code nach `update/last_session.json` (unter Linux Modus 600, unter Windows im Benutzerordner; nie im Log). `--port`/`--code` von der Befehlszeile gehen vor, wie bei der Sitzung selbst.
- **Host-Seite** (zuletzt host, oder eine Datei in `update/offer`): lauscht auf dem Port der letzten Sitzung, nur wenn ein brauchbarer Code bekannt ist. Gleiche Anmeldung wie im Spiel (SRP-Handshake, `HandshakeGuard` mit Raten und Sperren, ein Platz). Danach gilt nur `upd_offer`/`upd_gone`/`upd_get` und Update-Stücke; Spielzustände, Weltkopie-Anfragen, Crash-Berichte und alles andere werden verworfen. Keine `remote.json`, keine Weltkopie, keine Präsenz.
- **Beitreter-Seite** (zuletzt join über die Adresse): fragt beim Start der Tür und danach alle 2 Minuten, solange die Verbindung fehlt; bei Fehlern in Folge 2, 4, 8, 16, 32 Minuten (höchstens 32). Bestehende Verbindung bleibt offen, neue Angebote kommen darüber. Hat der Host den Code dreimal abgelehnt (`WrongCodeTally`), fragt die Tür nicht mehr, bis eine neue Sitzung beginnt. Eingebaut wird wie bisher durch `UpdateService` (Spiel 20 s zu), auch wenn das Spiel gar nicht gestartet wurde.
- **Steam bleibt außen vor:** der Steam-Weg braucht das laufende Spiel; wer zuletzt über Steam beigetreten ist, fragt nicht.
- **Getrennt vom Spiel:** die Tür meldet sich mit `momi-mp-upd/2` an, das Spiel mit `momi-mp-udp/2`. Ein Host im Spiel verwirft die Anfrage der Tür, die Tür die eines Spiel-Beitreters, beide wortlos wie ein geschlossener Port (kein Platz belegt, keine Meldung „andere Version“).
- **Übergang:** wählt das Spiel host oder join, beendet `AutoRelay` die Tür (Port frei, Download-Datei geschlossen) und startet die Sitzung; ein angefangener Download macht dort an derselben Stelle weiter (`incoming/<id>.part`). Zurück auf dem Titel öffnet die Tür wieder. Beenden zum Desktop (oder ein Absturz) lässt host/join in `mp_control.json` stehen; ist das Spiel 20 s weg (`GameProbe`, dieselbe Regel wie `UpdateService`), behandelt `AutoRelay` die Rolle wie `off` und öffnet die Tür. Läuft das Spiel wieder, startet die Sitzung aus der Steuerdatei neu, bis der Titel `off` schreibt.
- **Status:** `mp_status.json` bleibt bei `idle`/`off`/0 Partnern; der Mod sieht keinen Partner.
- **Offener Port im Leerlauf (Host):** derselbe Schutz wie beim Spielen (Code nie im Klartext, Ratebremse, Sperren), aber jetzt auch, wenn kein Spiel läuft. Wer den Code hat, kann nur das signierte Bündel abholen oder eines anbieten; angenommen wird nur, was mit dem eingebauten Schlüssel signiert ist. Ohne bekannten Code kein offener Port, und auch nicht mit einem schwachen Code (unter 10 Zeichen oder weniger als 5 verschiedene; das Spiel warnt davor nur), der rund um die Uhr in Tagen zu erraten wäre.
- **Nicht gebaut:** Update-Beitreter an einem Host im Spiel (der Host verwirft sie; Updates kommen dann im Spiel oder sobald er zum Titel zurückkehrt); Tür ohne `mp_control.json` (frische Installation, bevor das Spiel einmal lief); Tür über Steam.
- **Geprüft 06.12.2026 ohne Spiel** (Labor 4 als Host unter Linux, Windows-VM als Beitreterin, Testbündel seq 12, 81 MB): beide auf `off`, Tür-Verbindung 1 s nach `off`, Download 5:33 min, Einbau 1 s nach dem Laden, neues Relay verbindet die Tür sofort wieder; Spiel-Beitritt an der Tür wortlos verworfen (keine `remote.json`, Status `idle`); falscher Code dreimal abgelehnt, danach fragt die Tür nicht mehr; fünf falsche Codes sperren die Adresse beim Host 30 s; danach normaler Beitritt in 1 s. Der Code steht in keinem Log.
