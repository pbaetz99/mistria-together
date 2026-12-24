[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# How it works

A technical overview of the 1.0 beta for the curious. You do not need any of this to play.

## The parts

```
 Host's PC                                  Joining player's PC
┌──────────────────────────┐              ┌──────────────────────────┐
│ Fields of Mistria        │              │ Fields of Mistria        │
│                          │              │                          │
│   mod (GML)              │              │   mod (GML)              │
│      │ shared memory     │              │      │ shared memory     │
│      ▼                   │    Steam     │      ▼                   │
│   network part (C)  ◄────┼──── or UDP ──┼───►  network part (C)    │
└──────────────────────────┘              └──────────────────────────┘
```

- **The mod** is written in GML, the game's own scripting language. The mod installer **MOMI** builds it into your copy of the game. No game files are shipped.
- **The network part** is a small library written in C. It runs **inside the game**, so there is no extra program. The mod and the network part talk through shared memory.
- **The loader** starts the network part together with the game. On Windows it is a `steam_api64.dll` that passes everything on to the original one. On Linux it is a library named in the Steam launch option.
- **Transport:** Steam's own networking (the default, no open ports), or UDP on port 7777 for a home network or VPN.

Up to 5.5 the network part was a separate helper program (`mt-relay`). It is gone in 1.0.

## The host is in charge

Both players change the world freely. When two things happen at once, the host's game decides. This keeps both screens the same and stops things from counting twice.

### World copy

When you join, and after each night, the host's game sends a **copy of the shared world**: farm, buildings, animals, chests, quests, clock, weather and so on. Your own character is not part of it.

### Events

While you play, every change is a small **event**: a tile was watered, a crop harvested, a chest slot changed. Events travel both ways. Movement is sent as a stream of positions and played back a little behind real time, so it looks smooth.

### Who gets it?

Some things must happen exactly once, even when both act in the same moment.

| Situation | What happens |
|---|---|
| Both pick the same crop, dig the same spot, break the same rock | One yield. The host's game decides who gets it. |
| Both grab the same item from the ground | One gets it. |
| Fish trap, bee house and other machines | The joining player's game asks, the host's game answers. |
| Both turn in the same quest step | The host's counts. The other gets items and gold back. |
| Both buy the last animal spot, or the same house upgrade | One purchase counts. The other gets the money back. |
| Both open the same chest | The host keeps it. The other sees a short note. |

Repeated or late messages are recognized and ignored.

### Compare and repair

The two games compare short checksums of the shared farm about every 15 seconds. If a part stays different, only **that part** is sent again. A full copy is only used at joining, in the morning, and when very much differs.

### After a lost connection

Both games go on. Changes made in the meantime are kept in a list and sent when the connection is back. A few cases can still go wrong, see [Known issues](Known-Issues.md).

## What belongs to each player

Bag, tools, skills, hearts (by default), seen scenes, dreams, dates, the shrine perks, the wishing well and similar things are your own. The joining player's character is kept with the host's save (in a folder next to it), recognized by the Steam account. See [Saves and backups](Saves-and-Backups.md).

## Connecting safely

- **The invite code is never sent.** Both sides prove that they know it (a password-based handshake in the style of SRP).
- **Guessing is slowed down** and locked out after repeated wrong codes.
- **Over Steam,** the connection is encrypted by Steam. **Over UDP,** the game encrypts what you play itself.
- **By default only invited friends** get in, and joining by address is closed.
- Play by address on your home network or over a VPN. Do not open the port to the internet.

## Version checks

Both games tell each other their versions. A different mod version or extension package stops the session. A different game version gives a warning, or stops the session if its content differs. See [Updates](Updates.md#same-version-for-both).

## Signed updates

- Every update is a package **signed** with the project's private key (Ed25519). The game has the matching public key built in.
- Each package has a **number**. Only a higher number than the installed one is accepted, so nobody can push an old version.
- Downloads use HTTPS and only GitHub's own servers.
- Installing happens while the game is closed: on Linux in the loader before the game starts, on Windows in a small helper that runs after the game closes.
- If the game then fails to start properly twice, the previous version comes back.

## Diagnostics

The mod watches for long freezes, crashes and its own errors. If you agreed to it, it writes a short report. User name, paths, addresses, Steam account and invite code are removed. The joining player's reports go to the host's PC. There is no upload to any server. See [Diagnostic reports](Troubleshooting.md#diagnostic-reports).

## Source code

The source of the mod, the network part and the installer scripts is in this repository, under GPL-3.0. How to build it, and what is left out: [SOURCE.md](../SOURCE.md). Where the logs are: [Which files to send](Troubleshooting.md#which-files-to-send).

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
