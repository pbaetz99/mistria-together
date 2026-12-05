# Anleitung: zu zweit spielen

Er ist der Host (seine Welt). Sie ist die Joinerin (eigene Figur, seine Welt). Beide brauchen eine eigene
Kopie von Fields of Mistria auf Steam. Nur privat nutzen.

Mit „(in Arbeit)“ markierte Punkte werden gerade gebaut und können noch fehlen.

## 1. Vorbereitung auf beiden Rechnern

1. Spiel bei Steam kaufen und installieren, jeder auf seinem Konto.
2. Beide spielen denselben Build. Steam-Updates erst nach Absprache zulassen.
3. Das Spiel einmal starten und beenden, damit der Ordner mit den Spieldaten entsteht.
4. .NET-10-SDK installieren (nur zum Bauen des Relays; danach reicht die Laufzeit .NET 10).
   - Linux: Paket `dotnet-sdk` (Arch: `sudo pacman -S dotnet-sdk`), prüfen mit `dotnet --version`.
   - Windows: von https://dotnet.microsoft.com/download/dotnet/10.0 .

## 2. Sicherung der Spielstände (vor der ersten Sitzung)

Der Spielstand der Joinerin wird im Speicher durch die Host-Welt ersetzt. Der Tagesende-Autosave kann in ihren
Slot schreiben. Darum vorher kopieren:

- Linux: `cp -a ~/.local/share/FieldsOfMistria/saves ~/saves-sicherung`
- Windows: Ordner `%LocalAppData%\FieldsOfMistria\saves` im Explorer kopieren.

Auch der Host sichert seinen Ordner.

## 3. MOMI 0.18.0 und den Mod installieren

1. MOMI 0.18.0 laden: https://github.com/Garethp/Mods-of-Mistria-Installer/releases (Datei
   `ModsOfMistriaInstaller-linux` bzw. `ModsOfMistriaInstaller.exe` für das Fenster, `-cli` für die Konsole).
2. Mod-Ordner anlegen und den entpackten Mod hineinlegen. Der Ordner `Multiplayer` muss direkt im Mod-Ordner
   liegen, nicht verschachtelt.
   - Linux: `~/mistria-mods/Multiplayer`
   - Windows: Ordner `mods` im Spielordner, neben `FieldsOfMistria.exe`, also `...\Fields of Mistria\mods\Multiplayer`.
3. MOMI starten und „Install“ klicken (oder die CLI-Version starten).
4. Spiel starten: In den Einstellungen muss der Reiter „Multiplayer“ da sein.

Nach jedem Spiel-Update MOMI erneut laufen lassen.

## 4. Relay bauen und starten

Das Relay ist der Ordner `relay/` in diesem Projekt. In diesem Ordner:

```text
dotnet build MomiMpRelay.slnx
```

Host (er):

```text
dotnet run --project MomiMpRelay/MomiMpRelay.csproj -- host
```

Joinerin (sie), mit der Adresse des Hosts:

```text
dotnet run --project MomiMpRelay/MomiMpRelay.csproj -- join <ip-des-hosts>
```

Ohne Zusatz wartet das Relay im Modus „auto“ und folgt dem, was im Spiel eingestellt ist. Der Port ist 7777 (UDP),
änderbar mit `--port`. Auf nativem Linux und Windows findet das Relay den Spieldaten-Ordner selbst. `--dir <pfad>`
brauchen nur Sonderfälle wie Proton.

## 5. Verbindungscode (in Arbeit)

Beide geben im Reiter „Multiplayer“ denselben Code ein. Passt der Code nicht, verbindet das Relay nicht.
Alternativ lässt sich der Code beim Start mitgeben: `... -- host --code <code>` bzw. `... -- join <ip> --code <code>`.
Der Code überschreibt die Datei.

## 6. Netz

- Gleiches Heimnetz: Auf dem Host UDP 7777 in der Firewall freigeben, nur für das lokale Netz.
- Über das Internet: nur mit VPN (Tailscale oder WireGuard). Beide treten demselben VPN bei, die Joinerin nimmt die
  VPN-Adresse des Hosts als `<ip>`.
- Keine Portweiterleitung im Router. Die Verbindung ist nicht verschlüsselt.

## 7. Ablauf einer Sitzung

1. Host: Relay starten, Spiel starten, seinen Spielstand laden.
2. Joinerin: Relay starten, Spiel starten, ihren eigenen Charakter laden.
3. Beide prüfen im Reiter „Multiplayer“ den Code und verbinden.
4. Beim Beitritt bekommt sie die Welt des Hosts als Schnappschuss.
5. Zum Schluss erst das Spiel schließen, dann das Relay.

## 8. Schlafen

Nur der Host beendet den Tag (in Arbeit). Wenn beide müde sind, geht der Host schlafen. Danach übernimmt die
Joinerin die neue Welt automatisch.

## 9. Was ist gemeinsam, was nicht

Gemeinsam (Welt des Hosts):

- Welt, Farm, Truhen, Pflanzen, Tiere
- Geld (eine Kasse, in Arbeit)
- Quests, Museum (in Arbeit)
- Beziehungen und Herzen (in Arbeit)

Pro Spieler:

- Inventar und Werkzeuge
- Fertigkeiten
- Minen-Etagen

## 10. Probleme

- Kein Reiter „Multiplayer“: MOMI erneut laufen lassen, nach jedem Spiel-Update nötig. Prüfen, dass der Ordner
  direkt `Multiplayer` heißt und nicht verschachtelt ist.
- Geist (die andere Figur) nicht sichtbar: gleicher Verbindungscode, gleicher Spiel-Build, Relay läuft auf beiden,
  Firewall (UDP 7777) und VPN prüfen.
- Steam hat Spielstände überschrieben: Sicherung aus Schritt 2 zurückkopieren, Spiel vorher beenden.
