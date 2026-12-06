# Plan: Mehrspieler über Steam (Studie vom 05.12.2026, unterbrochen durch Neustart)

Unbelegte Punkte sind mit [unbelegt] markiert.

## Kurz
- Machbar: beide starten Steam, Spiel und Relay; Host stellt Host ein, sie stellt Join ein und lässt die Host-IP leer.
  Ihr Relay findet über Steam den Freund, der gerade Fields of Mistria spielt (`GetFriendGamePlayed` = 2142790), und
  verbindet sich über Steams Relaisserver (SDR). Keine IP, kein Port, kein VPN, kein Code. Kein Klick in der Freundesliste
  (Rich Presence „Join game“ braucht Einstellungen des Entwicklers).
- Beitritt langsamer: Steam sendet standardmäßig ~256 KB/s, Welt ~1,95 MB → ~8 s; Rate auf ~1 MiB/s anhebbar [unbelegt über SDR].
- Aufwand ~20–28 h, davon ein Vorab-Test über beide PCs (3–4 h), der entscheidet.
- Hauptrisiko: das Relay meldet sich als zweiter Prozess mit AppID 2142790 bei Steam an; Verhalten undokumentiert [unbelegt]
  (Spiel gilt evtl. als weiterlaufend). Rückfall: AppID 480 (Spacewar) [unbelegt: Nutzungsbedingungen].
- Testen braucht zwei Steam-Konten auf zwei PCs; das Labor auf einem PC reicht nicht.

## Befunde
- `libsteam_api.so` im Spielordner exportiert SteamNetworkingMessages002, SteamNetworkingSockets012, SteamFriends018,
  SteamMatchMaking009, SteamUser023, SteamUtils010, SteamApps009, `SteamAPI_InitFlat`, `SteamAPI_ManualDispatch_*`.
  Keine `steam_appid.txt` im Spielordner. Das Spiel nutzt selbst nur Apps, Screenshots, UserStats, Utils.
- ISteamNetworkingMessages passt (UDP-artig, Sitzungen automatisch, `AcceptSessionWithUser`, zuverlässig auf Kanal 0
  in Reihenfolge). SDR für P2P ohne Partner-Einstellung laut Doku („Steam will take care of everything else“).
- Nachrichten max. 512 KiB; Sendepuffer 512 KiB (`k_EResultLimitExceeded`); Weltstücke 900 B bleiben.
- Bibliothek: Steamworks.NET (MIT) auf eine SDK-Version pinnen, die zur Spiel-Bibliothek passt, und diese per
  `NativeLibrary`-Resolver aus dem Spielordner laden (nichts weitergeben) [unbelegt: Exportnamen, Windows-DLL-Version].
- Hinweis: `RelayClient.SendLoop` schickt `out.json` alle 50 ms; über Steam nur bei Änderung und max. 10/s senden.

## Entwurf
- Schnittstelle `IRelayPeer` (Send, Disconnect, Address) für `ClientSession`/`RelayTransport`; LiteNetLib-Adapter und
  Steam-Adapter (`SendMessageToUser`, Reliable | AutoRestartBrokenSession, Kanal 0; Empfang `RunCallbacks` +
  `ReceiveMessagesOnChannel(0)` → `RelayPacketCodec.TryDecode`). Codec, PeerGuards, SnapshotReceiver bleiben.
- `mp_control.json`: Join mit leerer IP oder "steam" = Steam; Host hört auf UDP und Steam. Freundesprüfung (`HasFriend`)
  reicht allein nicht (siehe „Anmeldung“). Steam erst bei Bedarf starten und wieder abmelden (Mode Off oder out.json 30 s alt).

## Schritte
1. Vorab-Test: Konsolenprogramm mit Steamworks.NET, Spiel-Bibliothek, AppID 2142790 bei laufendem Spiel; Freunde
   durchgehen, Nachrichten zwischen beiden PCs; Steam-Anzeige und Play/Stop beobachten. Bei Fehlschlag mit 480.
2. `IRelayPeer` + LiteNetLib-Adapter, alle Tests grün.
3. Steam-Transport (Lebenszyklus, Freunde-Annahme, Empfang, LimitExceeded, Rate, Größengrenze).
4. Freundessuche, leere IP = Steam, Host hört auf beiden Wegen.
5. Menü-Hinweis „leer lassen = über Steam“ [unbelegt: nimmt das Menü eine leere IP an], Status „über Steam verbunden mit <Name>“.
6. Unit-Tests mit Ersatz-Transport, Pakete, ANLEITUNG.
7. Echttest über zwei PCs.

## Anmeldung (Stand 06.12.2026, Sicherheitsprüfung)
- Der Join-Code geht nie über Steam. Beide Seiten beweisen ihn gegenseitig per PAKE (SRP-6a aus BouncyCastle.Cryptography 2.6.2,
  RFC-5054-Gruppe 2048 Bit, SHA-256; kein selbstgebautes Krypto): Hello(Nonce J) → Challenge(Salt, B) → Auth(A, M1) →
  Accept(M2). Salt und B sind je Hello frisch und hängen nicht vom Code ab; die SRP-Identität enthält beide SteamIDs. M1
  (Joiner) und M2 (Host) sind HMACs über Rollenlabel, beide SteamIDs, Nonce J, Salt, A und B, Vergleich mit `FixedTimeEquals`.
  Der Joiner vertraut nur einem Host, dessen M2 stimmt; der Host nimmt nur einen Joiner mit richtigem M1.
- Vor Accept wird nichts außer dem Handshake verarbeitet oder gesendet. Falscher Code = `wrong_code` wie auf UDP.
- Mehrere Freunde im Spiel: der Joiner probiert sie nacheinander (je Versuch eine Connect-Zeit), `--partner` allein, sonst
  zuerst der gemerkte (`steam_partner.txt` im mp-Ordner, gesetzt nach erfolgreicher Anmeldung), dann die übrigen.
- Offline raten geht nicht: weder ein Freund, der nur Hello schickt (Challenge enthält nichts, was ein Code-Tipp prüfen
  könnte), noch ein Mitschnitt. Jeder Tipp kostet einen Online-Versuch (Auth beim Host, oder bei einem falschen Host die
  Antwort des Joiners, je Versuch ein Tipp). Nach 5 falschen Auth in Folge beantwortet der Host die Hellos dieses Freundes
  30 s lang nur mit Reject (ohne Rechnen, ohne Logzeile). Das PBKDF2 mit festem Salt entfällt. Ein Hello kostet den Host zwei
  Potenzierungen (rund 10 ms); solange die letzte Challenge eines Freundes offen ist, bleibt ein Hello binnen 1 s unbeantwortet.

## Quellen
partner.steamgames.com/doc/sdk/api · /doc/api/ISteamNetworkingMessages · /doc/features/multiplayer/steamdatagramrelay ·
/doc/api/ISteamFriends · /doc/features/enhancedrichpresence · /doc/features/multiplayer/matchmaking ·
github.com/ValveSoftware/GameNetworkingSockets (steamnetworkingtypes.h, isteamnetworkingmessages.h) ·
github.com/rlabrecque/Steamworks.NET · github.com/Facepunch/Facepunch.Steamworks

Nicht geprüft (Abbruch): SDK-Lizenz, Steamworks.NET-Installationsdoku, Facepunch-Quellcode, Spacewar/Nutzungsbedingungen,
`MpMenu.gml` im Detail.