# Mistria Multiplayer – Ausbau

Ziel: Den Nexus-Mod „Multiplayer“ für Fields of Mistria (Nexus 802, Autor D3Ulo) so ausbauen, dass zwei
Spieler einen gemeinsamen Spielstand vollständig zusammen spielen.

## Rechte

- Mod-Rechte auf Nexus (Stand 05.12.2026): Ändern, Ändern per KI und eigene Versionen nur mit Erlaubnis des
  Autors; Hochladen auf andere Seiten nie.
- Erlaubnis des Autors: vom Nutzer am 05.12.2026 gemeldet.
- Folge: nur privat nutzen, nichts veröffentlichen ohne neue Absprache mit dem Autor.

## Quellen

- Mod: https://www.nexusmods.com/fieldsofmistria/mods/802 (Download per Hand, liegt dann in `downloads/`;
  der Mod-Quellcode steckt laut Autor im Download).
- Relay: https://github.com/DeUloO/Fields-of-Multiplayer-Relay (Klon in `upstream/relay`, ohne Lizenzdatei).
- Mod-Loader: MOMI (Mods of Mistria Installer).

## Bekannt

- Relay: .NET 10, LiteNetLib/UDP, tauscht Dateien mit dem Spiel; sucht den Spielordner unter Windows-
  LocalAppData, unter Linux per `--dir` auf den Proton-Präfix zeigen.
- Lücke laut Autor: Teile der Oberwelt sind beim Mitspieler nicht offen/synchron, wenn er sie im eigenen
  Spielstand nicht freigeschaltet hat.
- Jeder Spieler braucht eine eigene Kopie des Spiels.
