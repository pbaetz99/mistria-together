# Momi Multiplayer Relay

mt-relay is a .NET 10 console relay for multiplayer state and world-snapshot data between Fields of Mistria game instances. It uses LiteNetLib for reliable ordered UDP transport and shared files for communication with the game.

## Requirements

- .NET SDK 10
- Windows, because the relay resolves the game's Local Application Data directory by default

## Build and Run

Build the solution:

```text
dotnet build MistriaTogether.slnx
```

Run automatic mode, which follows the game's `mp_control.json` file:

```text
dotnet run --project MistriaTogether.Relay/MistriaTogether.Relay.csproj
```

Run a host explicitly:

```text
dotnet run --project MistriaTogether.Relay/MistriaTogether.Relay.csproj -- host --port 7777
```

Run a client explicitly:

```text
dotnet run --project MistriaTogether.Relay/MistriaTogether.Relay.csproj -- join 192.168.1.5 --port 7777
```

Use `--code <c>` to set the join code. Host and joiner must use the same code. In automatic mode the code comes from the optional `join_code` string in `mp_control.json`, and `--code` overrides the file. **The relay refuses to host or join with no code or with the old default `momi-mp`**: it exits with status `code_needed` and the Co-op tab asks for an invite code. A code with fewer than 10 characters or fewer than 5 different ones is allowed but logged as weak (the Co-op tab offers "New invite code", which makes one like `k7m2-q9xr-t4vw`). Over UDP the code never goes out: the connect request carries only the protocol version (`momi-mp-udp/2`), and both sides prove the code with SRP-6a as the first thing in the session. A host with an older version cannot tell a new joiner's version from a wrong code, so the joiner then shows `wrong_code`; its text also names a different co-op version.

Guessing the code online is limited the same way on UDP and Steam by one `HandshakeGuard` per hosted session (`Networking/HandshakeGuard.cs`): a token bucket per sender (a Steam friend, a UDP IPv4 address or a whole IPv6 /64; burst 2, one more per second) and one for the whole host (burst 10, one more per 200 ms), spent only by a Hello or connection request, so a Bye, an Auth or a reconnect gives nothing back. Over the limit the host sends no answer, so a flood costs it nothing. Five wrong codes lock that sender for 30 s, then 2 min, 10 min, 1 h; 20 wrong codes from anyone within a minute, or 60 within an hour (a guesser who spreads out over many addresses), lock every sender by the same steps. A proven code clears both. An attacker with many addresses can keep the host locked; restart the session then. At most 8 UDP handshakes are pending (2 per address) and each ends after 10 s.

The joiner stops asking a host after 3 `wrong_code` answers (Steam: per host, so it moves on to the next friend; UDP: the one host) and shows the status until the code is fixed.

```text
dotnet run --project MistriaTogether.Relay/MistriaTogether.Relay.csproj -- host --port 7777 --code blue-heron
dotnet run --project MistriaTogether.Relay/MistriaTogether.Relay.csproj -- join 192.168.1.5 --port 7777 --code blue-heron
```

Use `--dir <path>` to override the relay directory or `--instance <id>` to target an instance-specific directory.

Only one relay runs per relay directory: a second start for the same directory exits at once with code 0 (named mutex). The Windows package is built without a console window (`OutputType=WinExe`, see `tools/package.sh`).

A host turns a joiner away with one reason byte (wrong code, session full or version mismatch). The joiner then reports `"state": "error"` with a fixed `detail` key in `mp_status.json` (`wrong_code`, `session_full`, `version_mismatch`, `code_needed`, `unreachable`, or `unreachable_steam` over Steam); after a wrong code it stops, otherwise it retries at most every 10 s; the mod shows the key as a sentence.

Help is available through `help`, `-h`, `--help`, or `/?`.

## Test Projects

The repository separates tests by speed and purpose.

### Unit Tests

Project: `MistriaTogether.Relay.Tests`

These tests run quickly and do not start network processes. They cover:

- Relay message parsing and typed records
- Control-file deserialization, including fractional JSON ports such as `7777.0`
- Packet encoding and decoding
- Invalid and truncated packet rejection
- Snapshot receiver validation and cleanup
- Status-file generation and cancellation
- Shared file reads, writes, retries, and temporary-file cleanup
- Directory and instance-name resolution

Run them with:

```text
dotnet test MistriaTogether.Relay.Tests/MistriaTogether.Relay.Tests.csproj
```

The unit project uses xUnit and Moq.

### Integration Tests

Project: `MistriaTogether.Relay.IntegrationTests`

These tests launch real relay processes and communicate over loopback UDP. They cover:

- LiteNetLib handshake and connection acceptance
- Bidirectional player-state exchange
- Client disconnect and reconnect behavior
- Complete raw-binary world and terrain snapshot transfer
- Player limit (a third player is rejected)
- Join code accept and reject
- Fresh snapshot request after a reconnect
- Player-id binding, rebinding to a free id, and unknown event kinds passing through
- A changed host player id replacing the old host state
- `out.json` files older than the relay process being ignored
- A disconnect with states still queued, and a state that cannot be re-serialized
- Snapshot rate limit across reconnects, and snapshot jobs cancelled on disconnect
- Host shutdown while a client is connected
- Client shutdown during snapshot preparation
- Rapid state updates converging to the final state

Run them separately with:

```text
dotnet test MistriaTogether.Relay.IntegrationTests/MistriaTogether.Relay.IntegrationTests.csproj
```

They are included in `MistriaTogether.slnx` and therefore run with the normal solution test command.

### Stress Tests

Project: `MistriaTogether.Relay.StressTests`

Note: these scenarios connect four or more clients and predate the two-player limit (`RelayLimits.MaxPlayers`); they fail until they are reduced to one client.

Stress tests launch multiple real relay clients and apply sustained rapid state updates, repeated reconnects, and higher client counts. They are deliberately excluded from `MistriaTogether.slnx` so routine builds and test runs remain fast and deterministic.

Run the stress profile explicitly:

```text
dotnet test MistriaTogether.Relay.StressTests/MistriaTogether.Relay.StressTests.csproj --filter Category=Stress
```

The default profile runs five scenarios:

- Four clients with 500 updates per client
- Five client reconnect cycles
- Eight clients with 2,000 updates per client
- Four clients while repeatedly locking their `remote.json` files to simulate slow filesystem consumers
- A 30-second two-client soak run with continuous state updates

Configure the profiles with environment variables:

```powershell
$env:MOMI_STRESS_CLIENTS = "8"
$env:MOMI_STRESS_UPDATES = "2000"
$env:MOMI_STRESS_RECONNECTS = "10"
$env:MOMI_STRESS_HIGH_CLIENTS = "12"
$env:MOMI_STRESS_HIGH_UPDATES = "5000"
$env:MOMI_STRESS_SLOW_CLIENTS = "6"
$env:MOMI_STRESS_SLOW_UPDATES = "1000"
$env:MOMI_STRESS_SOAK_SECONDS = "60"
dotnet test MistriaTogether.Relay.StressTests/MistriaTogether.Relay.StressTests.csproj --filter Category=Stress
```

The stress project is intended for occasional manual or scheduled runs. It is excluded from `MistriaTogether.slnx` so normal builds and test runs remain fast and deterministic.

## Project Structure

```text
MistriaTogether.slnx
README.md
REFACTOR_TODO.md
MistriaTogether.Relay/
  MistriaTogether.Relay.csproj
  Program.cs
  Configuration/
    RelayDirectories.cs
  FileSystem/
    RelayFileStore.cs
  Logging/
    RelayLogger.cs
  Crash/
    CrashReporter.cs
    CrashReportStore.cs
    IntervalGate.cs
  Models/
    RelayLimits.cs
    RelayMessages.cs
  Modes/
    AutoRelay.cs
    RelayClient.cs
    RelayHost.cs
  Networking/
    ClientSession.cs
    IRelayPeer.cs          (transport seam, LiteNetLib adapter)
    LiteNetClient.cs
    PeerGuards.cs
    RelayListener.cs
    RelayPacketCodec.cs
    RelayTransport.cs
    StateSendGate.cs
  Snapshots/
    SnapshotReceiver.cs
  Status/
    StatusReporter.cs
  Steam/                   (Steam transport, see "Steam transport")
MistriaTogether.Relay.Tests/
  MistriaTogether.Relay.Tests.csproj
  *Tests.cs
MistriaTogether.Relay.IntegrationTests/
  MistriaTogether.Relay.IntegrationTests.csproj
  RelayIntegrationTests.cs
MistriaTogether.Relay.StressTests/
  MistriaTogether.Relay.StressTests.csproj
  RelayStressTests.cs
```

## Runtime Design

### Game-to-relay files

Each game instance has a relay directory containing files such as:

- `mp_control.json`: selects automatic host or join mode
- `out.json`: latest local player state
- `remote.json`: latest state for other players
- `mp_status.json`: relay heartbeat and connection status
- `mp_snap_request`: asks the host game to create a snapshot
- `mp_snap_ready`: signals that snapshot files are ready
- `world_snapshot.json`: JSON world snapshot
- `world_farm_terrain.bin`: binary terrain snapshot
- `mp_apply_world`: asks the client game to apply a completed snapshot

The default directory is under:

```text
%LOCALAPPDATA%\FieldsOfMistria\momi_mp
```

### Network protocol

LiteNetLib provides reliable ordered UDP delivery. Relay packets have a small binary discriminator:

- JSON packets contain typed relay messages encoded as UTF-8 JSON.
- Snapshot packets contain a typed file ID, sequence number, and raw binary bytes.
- Crash report packets contain the length of the error part, the game's `error_log.json` and the last 400 lines of `log.txt`.

Snapshot data is sent in MTU-safe chunks. The receiver validates ordering, expected chunk counts, byte totals, and complete multi-file transfer state before creating `mp_apply_world`.

### Crash reports

The relay watches `error_log.json` in the game data directory (the parent of `momi_mp`) every 3 s. A crash newer than the one remembered in `momi_mp/crash_last.txt` is saved as `own-<yyyyMMdd-HHmmss>.json` and `.log.txt` in `momi_mp/crash_reports` and sent to the partner as one reliable packet (error part plus log tail, 256 KiB each). The partner relay saves it as `partner-<timestamp>` and logs `[CRASH] partner crash report saved: <path>`. The first run treats an existing `error_log.json` as already handled. With no partner connected the report is held and sent on the next connect; at most one is sent per minute and the newest wins. A report counts as handled (`crash_last.txt`) only once it was sent; until then `crash_pending.txt` keeps it across relay restarts. Received reports are accepted only from a session that has sent its player state, at most one per minute per session and host-wide (extra ones are dropped, logged once a minute). The newest 20 `own-*` and 20 `partner-*` reports are kept, each pool on its own. Received reports are only written to disk, never read or run, and travel only over the existing session. The report contains the Windows user name (in paths) and the game settings; it goes to the partner PC only.

### Steam transport

Instead of IP and port, two friends can connect over Steam (`ISteamNetworkingMessages`, reliable, channel 0). The relay logic only sees `IRelayPeer` (`Networking/IRelayPeer.cs`); LiteNetLib and Steam are two carriers behind it.

- Host: `host --steam`, or the "Play over Steam" box in the game's Co-op menu (`steam: true` in `mp_control.json`). It listens on UDP and Steam at once.
- Joiner: `join` without an address, `join steam`, or the box in the menu. It finds the Steam friend who is playing app 2142790 (`--partner <steamid64>` pins one account).
- Steam messages have no connection, so `Steam/SteamWire.cs` adds one: Hello / Challenge / Auth / Accept / Reject(reason) / Ping / Bye, bytes `0x10..0x16`; relay packets stay below `0x10`. The join code never goes out: both sides prove it with a PAKE, SRP-6a from BouncyCastle.Cryptography (pinned 2.6.2, MIT), plus key-confirmation MACs bound to both SteamIDs (`Steam/SteamHandshake.cs`). A friend who sends Hello or records a handshake cannot test code guesses offline; each guess costs an online Auth, throttled by a lockout. Nothing else is processed before that. Wrong code and full session report like on UDP.
- Only Steam friends get a session. Messages are capped at 512 KiB (Steam's limit); a full send buffer (`LimitExceeded`) is waited out. A Steam peer gets `out.json` only on change and at most 10 per second (`StateSendGate`).
- The Steam library (`libsteam_api.so` / `steam_api64.dll`) is the game's own, found in `--game-dir`, `MOMI_GAME_DIR`, next to the relay, or in the Steam library folders. It is never shipped. Steamworks.NET is not used (its startup asks for interfaces the game's SDK lacks, e.g. `GetISteamGameSearch`): `Steam/SteamFlat.cs` binds the 33 flat-API functions the relay calls, by name, from that library. If one is missing the relay logs one line and Steam stays off (no retries). `mt-relay steam-exports` lists which of them a library has, without starting Steam (writes `steam-exports.txt` too).
- In auto mode the "Play over Steam" box only opens or closes the Steam door of the running host (`Steam/SteamDoor.cs`); UDP peers stay. A rewritten `mp_control.json` restarts the session only when mode, port, join code (host) or mode, address/Steam, port, join code (joiner) changed.
- Steam is started only when needed (the game runs: `out.json` or `mp_control.json` written within 30 s) and let go of 60 s after the game is gone, so the relay does not show as "playing" afterwards.
- Invitations (`docs/PLAN-STEAM-INVITE.md`, not yet run on two PCs): a hosting relay sets the rich-presence keys `connect` ("momi1 <SteamID64>", no secret) and `status`, so friends see "Join Game". `Steam/SteamInviteHost.cs` writes `steam_friends.json` (online friends, list `rev`), takes `steam_invite_req.json` (`rev`, `index`, `seq`: a row, never a SteamID) and answers in `steam_invite_ack.json`; it calls `InviteUserToGame` with "momi1 <SteamID64> <token>". The token (128 bits, 10 minutes, bound to that friend, used once) lives in memory and in the invitation only; the host answers that friend's Hello with a key made from it instead of the join code (no protocol change; a friend without a token still needs the code, and 5 wrong tries lock a friend out for 30 s).
- The guest side (`Steam/SteamInviteListener.cs`): with mode off and the Steam box ticked, while the game shows life (`out.json`, `mp_control.json` or `mp_alive` younger than 30 s), the relay holds Steam, accepts friends' session requests and waits for callback 337 (Join Game / invitation), or for the launch command line Steam started the game with. A valid string from a friend becomes `steam_invite.json` (`seq`, `from`, `token` as true/false; the token itself stays in memory). "Join" in the game writes `invite` (that `seq`) into `mp_control.json`; the relay then joins that host with the invitation's key and pins it (`steam_partner.txt`). The wait session ends before a host or join session opens.
- `mt-relay steam-probe` checks Steam between two PCs without the game; see `docs/STEAM-TEST.md`.

### Limits and peer validation

All caps are named constants in `Models/RelayLimits.cs`; the identity and rate-limit rules live in `Networking/PeerGuards.cs`.

| Limit | Value | Why |
|-------|-------|-----|
| Players | 2 (host + 1 joiner) | Two-player co-op; further connections are rejected. |
| `player_id` | 64 chars, opaque | Never parsed; any non-empty string up to the cap. |
| JSON packet | 1 MiB | A state carries at most 320 events (tens to hundreds of KB). |
| Snapshot chunk | 900 bytes sent, 1024 accepted | MTU-safe. |
| Snapshot file | 64 MiB each | The world snapshot is about the size of a save (single-digit MB). |
| Crash report | 256 KiB error part + 256 KiB log tail; 20 kept | Enough for a GML backtrace and context; bounds disk use. |
| Snapshot requests | 1 per 5 s per host (a reconnect does not reset it), never two at once | Building a snapshot stalls the host game. A dropped request is logged once; the game asks again. |
| Update bundle (`.mmpu`) | 200 MiB, 900-byte pieces, 32 pieces per request, 100 ms between requests, 3 tries per bundle | Signed bundles only (Ed25519, built-in key); see `docs/PLAN-AUTOUPDATE.md`. |

- Oversized or malformed packets are dropped and logged; they never reach the game files. The sender applies the same caps, so it never sends what the other side would reject.
- The first state a peer sends binds its `player_id` to that connection. A later state with another, free id moves the binding and removes the old id's state (for example when a leftover `out.json` was sent first). A state with an id held by another player (including the host) is dropped and logged. A second connection claiming an id that is already bound is disconnected.
- A state that parses but cannot be written back as JSON (for example a lone surrogate) is rejected.
- When the host's own `player_id` changes, its old state is removed.
- An `out.json` last written before the relay process started is a leftover from an earlier session and is ignored on both sides.
- A disconnect cancels that peer's snapshot job; packets still queued from it are discarded.
- The relay does not interpret event kinds: the state object is forwarded as-is, so new kinds pass through unchanged.
- A joiner requests a fresh world snapshot on every (re)connect, and again whenever the game writes `mp_resync`.
- Snapshot data from the network is only ever written to `world_snapshot.json` and `world_farm_terrain.bin` inside the relay directory; any other file name is rejected.

### Code ownership

- `Program.cs`: startup, argument parsing, directory selection, and mode selection
- `Modes`: host, client, and automatic-mode workflows
- `Networking`: LiteNetLib callbacks, sessions, transport, and packet codec
- `Models`: typed network and control-file messages
- `FileSystem`: shared-file access and atomic remote-state writes
- `Snapshots`: snapshot assembly, validation, and promotion
- `Status`: heartbeat status reporting
- `Logging`: synchronized process logging