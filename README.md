# Mistria Multiplayer – Ausbau

Ziel: Den Nexus-Mod „Multiplayer“ für Fields of Mistria (Nexus 802, Autor D3Ulo) so ausbauen, dass zwei
Spieler einen gemeinsamen Spielstand vollständig zusammen spielen.

## Rechte

- Mod-Rechte auf Nexus (Stand 05.12.2026): Ändern, Ändern per KI und eigene Versionen nur mit Erlaubnis des
  Autors; Hochladen auf andere Seiten nie.
- Erlaubnis des Autors: vom Nutzer am 05.12.2026 gemeldet.
- Folge: nur privat nutzen, nichts veröffentlichen ohne neue Absprache mit dem Autor.

## Quellen

- Mod: https://www.nexusmods.com/fieldsofmistria/mods/802 (Download per Hand; der Quellcode steckt im Download).
- Relay: https://github.com/DeUloO/Fields-of-Multiplayer-Relay (ohne Lizenzdatei).
- Mod-Loader: MOMI (Mods of Mistria Installer) 0.18.0.

## Bekannt

- Läuft auf dem nativen Linux-Build: MOMI 0.18.0 installiert den Mod, der Reiter „Multiplayer“ erscheint im Spiel.
- Spieldaten unter Linux: `~/.local/share/FieldsOfMistria`. Das Relay (.NET 10, LiteNetLib/UDP) findet diesen
  Ordner selbst. Auf nativem Linux ist kein `--dir` nötig. `--dir` brauchen nur Proton-Nutzer.
- Jeder Spieler braucht eine eigene Kopie des Spiels, beide im gleichen Build.
- Netz: Heimnetz oder VPN (Tailscale/WireGuard). Keine offene Portweiterleitung.
- Entscheidungen und Lückenmatrix: `BESTANDSAUFNAHME.md`.

## Einrichten

Schritt für Schritt für beide Rechner: `ANLEITUNG.md`.
