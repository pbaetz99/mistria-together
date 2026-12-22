[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# How it works

> **Beta only:** the only version on offer is the 1.0 beta (1.0.0-beta11), see [Beta](Beta.md). Version 5.5 is outdated and no longer available. This page was written for 5.5; parts about the helper program, `Setup.bat`/`setup.sh` and 5.5 version numbers no longer apply.

A technical overview for the curious. You do not need any of this to play.

## The parts

```
 Host's PC                                      Partner's PC
┌──────────────────────┐                      ┌──────────────────────┐
│ Fields of Mistria     │                      │ Fields of Mistria     │
│  + Mistria Together   │                      │  + Mistria Together   │
│    mod (GML)          │                      │    mod (GML)          │
│        │ files        │                      │        │ files        │
│        ▼              │   Steam Networking   │        ▼              │
│ helper (mt-relay)  ◄──┼──────── or UDP ──────┼──► helper (mt-relay)  │
└──────────────────────┘                      └──────────────────────┘
```

- **The mod** is written in GML, the game's own scripting language. The community mod loader **MOMI** compiles it into your copy of the game. No game files are shipped.
- **The helper** (`mt-relay`, a small .NET program) runs in the background. The mod and the helper talk through small files in the game's data folder (`momi_mp`). The helper carries the data to the other PC.
- **Transport:** over **Steam Networking** (default, no ports to open) or over **UDP** on port 7777 for LAN or VPN play.

## The host is in charge

The host's game is the **authority** over the shared world. This is what keeps both screens the same and stops anything from counting twice.

### World copy

When the partner joins, and after each night, the host's game sends a **copy of the whole world**: farm, buildings, animals, chests, quests, facts, clock, weather and so on. The partner's game replaces its world with it. The partner's own character, inventory, skills and hearts are kept.

Before the first copy replaces anything, the partner's game saves a backup of the partner's own farm.

### Events

While you play, every change becomes a small **event**: a tile was watered, a crop harvested, a chest slot changed, an animal fed, a quest moved on. Events travel both ways, and each side applies the other's events to its world. Movement (players, villagers, animals outside) is sent as a stream of timestamped positions and played back smoothly a little behind real time.

### Request and receipt

Some actions must happen exactly once, even if both players act at the same moment. For these, the partner's game does not act on its own. It **asks** the host's game, and the host answers with a **receipt**:

- **Fish trap:** the partner asks to empty the trap. The host checks that the trap is ready and that the partner is next to it, marks the trap empty once, and lets the partner's game roll the catch. A second request for the same trap state gets nothing.
- **Feeding the partner's pet:** the treat is held back until the owner's game says yes. If the answer is no, the treat comes back.
- **Same quest step at once:** the host's turn-in counts; the partner gets items and gold back.
- **Last animal spot in a barn:** the host's purchase wins; the partner is refunded.
- **The same chest stack, a quest box, shrine offerings:** merged by the host, nothing doubles or disappears.

Repeated or late messages are recognized and ignored, so a slow or reconnecting network does not pay out twice.

### Per player on purpose

Some things belong to each player and are never copied over: inventory, tools, skills, hearts with villagers (since 5.5.8), learning quests, the mines, wishing well and fountain rewards.

## Connecting safely

- **Invite code:** the host's farm only opens with a code. The code itself is never sent; both sides prove they know it with a password-based handshake (SRP-6a).
- **Guessing is slowed down:** few attempts per second, and repeated wrong codes lock the sender out for growing times.
- **Steam friends only:** over Steam, only your Steam friends can reach your farm.
- Play by address on your home network or over a VPN. Do not open the co-op port to the internet.

## Version checks

Both games send their mod version, extension identity and game build with every state update. If they differ, the session does not start (since 5.5.8). The helpers keep talking so that an update can still arrive.

## Signed updates

- Every update is a package **signed** with the project's private key. The helper has the matching public key built in.
- Each package carries a **sequence number**. The helper only installs a package that is signed correctly and newer than what it has, so nobody can push an old or fake version.
- Packages come from this project's GitHub releases (since 5.5.8) or from the host's helper.
- Installing happens only while the game is closed. The helper keeps a journal and a backup of the old mod; if anything fails, it rolls back.
- Downloads from GitHub use HTTPS and only follow redirects to GitHub's own servers.

On Linux the helper does not install updates yet; you run `setup.sh` with the new package.

## Diagnostics

The mod watches its own performance with figures it collects anyway: long frames, slow mod ticks, its own errors. At most one report per kind every two minutes, and none in the first minute or right after a room change. The helper adds log excerpts and versions, removes private data (invite code, addresses, paths) and stores the report. The partner's helper sends its reports to the host only. Switch it off under *Settings → Co-op*.

## Logs

- `relay.log`: the helper's log, in the `momi_mp` folder of the game's data folder.
- Setup's log: `momi-log.txt` in the `MistriaMultiplayer` folder.

See [Troubleshooting](Troubleshooting.md) for the exact paths.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
