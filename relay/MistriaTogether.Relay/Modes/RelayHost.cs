using System.Collections.Concurrent;
using System.Text;
using System.Text.Json.Nodes;
using LiteNetLib;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Diag;
using MistriaTogether.Relay.Figure;
using MistriaTogether.Relay.FileSystem;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Modes;

public sealed class RelayHost
{
    const int ChunkBytes = RelayLimits.SnapshotChunkBytes;
    const int SnapshotTimeoutMs = 20_000;

    readonly int _port;
    readonly string _mpDir;
    readonly string _outPath;
    readonly string _remotePath;
    readonly StatusReporter _reporter;
    readonly string _key;
    readonly bool _codeUsable, _codeWeak;
    readonly CrashReporter? _crash;
    readonly IPeerListener? _extra;
    readonly UpdateKit? _update;

    /// <param name="extra">A second way in next to UDP (Steam); null keeps the host UDP-only as before.</param>
    public RelayHost(int port, string mpDir, string outPath, string remotePath, StatusReporter reporter, string? joinCode = null,
        IPeerListener? extra = null, CrashReporter? crash = null, UpdateKit? update = null)
    {
        _update = update;
        _crash = crash;
        _extra = extra;
        _key = RelayProtocol.KeyFor(joinCode);
        _codeUsable = RelayProtocol.IsUsableCode(joinCode);
        _codeWeak = RelayProtocol.IsWeakCode(joinCode);
        _port = port;
        _mpDir = mpDir;
        _outPath = outPath;
        _remotePath = remotePath;
        _reporter = reporter;
    }

    public async Task<int> RunAsync(CancellationToken ct)
    {
        if (!_codeUsable)
        {
            // No code means anyone who can reach the port could join: do not listen at all. The mod shows "Set an invite code".
            RelayLogger.Error("[HOST] No join code set; not hosting. Set an invite code in the Co-op menu (or pass --code).");
            _reporter.Set("error", "host", 0, "code_needed");
            return 1;
        }
        if (_codeWeak)
            RelayLogger.Error("[HOST] Warning: the join code is short or simple and easy to guess. Use a longer one (New code in the Co-op menu).");
        var states = new ConcurrentDictionary<string, JsonObject>();
        var sessions = new ConcurrentDictionary<ClientSession, byte>();
        // Not disposed: snapshot and retry tasks outlive this method when the session ends (mode switch), and a disposed lock made
        // them log "Cannot access a disposed object". Without AvailableWaitHandle a SemaphoreSlim holds nothing that needs disposing.
        var writeLock = new SemaphoreSlim(1, 1);
        var snapshotLock = new SemaphoreSlim(1, 1);
        var bindings = new PlayerBindings();
        // Host-wide, so a reconnect does not reset it (there is only one remote slot).
        var snapshotGate = new SnapshotRequestGate(RelayLimits.SnapshotRequestMinInterval);
        var snapshotDropLogged = false;
        // A request that came too soon is served once the gap has passed: the joiner sends one per connect and then waits.
        ClientSession? snapshotPending = null;
        var crashIntake = new CrashIntake();
        var diagIntake = new CrashIntake(interval: RelayLimits.DiagReceiveMinInterval, tag: "[DIAG]", what: "diag report");
        var figures = new FigureInbox(_mpDir);
        figures.Clear(); // a file an earlier session left is not this partner's
        var hostToken = new object();
        string? hostPid = null;
        string? lastRemote = null;
        RelayHello? lastHello = null; // the partner's last hello, across reconnects: shows what an update changed
        string? detail = null; // what the Steam door wants shown while it waits (steam_off), see PeerEvents.Status
        // One for the whole session and for both doors (UDP and Steam), so a lockout survives a reconnect or a door closing and opening.
        var guard = new HandshakeGuard();
        void PushToAll(bool throttledOnly = false)
        {
            // Also to a session that has sent no state yet (PlayerId null: nothing to leave out): a joiner on the title writes nothing
            // before she has read the host's lobby state (docs/PLAN-LOBBY.md 3.2).
            foreach (var (session, _) in sessions)
            {
                if (throttledOnly && !session.Peer.ThrottlesStates)
                    continue;
                var json = BuildRemoteJson(states, session.PlayerId);
                if (!session.Gate.ShouldSend(json, Environment.TickCount64))
                    continue;
                if (!session.Push(new RelayStateUpdate(json)))
                    RelayLogger.Error($"[HOST] Outbox full for {session.Peer.Address}; state update dropped.");
            }
        }
        // remote.json holds only the partner: a change of the host's own out.json leaves it as it was, so it is not written again.
        // Built, compared and written under one lock: two states close together must reach the file in order.
        async Task WriteRemoteIfChanged(string? host, CancellationToken token)
        {
            await writeLock.WaitAsync(token);
            try
            {
                var json = BuildRemoteJson(states, host);
                if (json == lastRemote && File.Exists(_remotePath))
                    return;
                if (await RelayFileStore.WriteRemoteLockedAsync(_remotePath, json, token))
                    lastRemote = json;
            }
            finally { writeLock.Release(); }
        }
        void Refresh() => _reporter.Set("listening", "host", sessions.Count, detail);
        void OnConnected(IRelayPeer peer, string address)
        {
            if (sessions.Count >= RelayLimits.MaxRemotePeers)
            {
                RelayLogger.Error($"[HOST] Rejected {address}: session is full.");
                peer.Disconnect(RejectReason.SessionFull);
                return;
            }
            var session = new ClientSession(peer);
            sessions.TryAdd(session, 0);
            Refresh();
            RelayLogger.Info($"[HOST] + {address}");
            _ = Task.Run(() => WriteLoop(session, ct), ct);
            _ = Task.Run(() => ReadLoop(session, ct), ct);
            if (_update is { } kit)
            {
                // Signed in with the code is enough (like the update door): a host at the title never binds a player, the update must still go.
                session.Update = kit.NewTransfer(new SessionUpdateLink(session), () => true);
                _ = Task.Run(() => UpdateKit.RunLoopAsync(session.Update, session.Closed), ct);
            }
        }
        void OnReceived(IRelayPeer peer, RelayPacket packet)
        {
            var session = sessions.Keys.FirstOrDefault(s => s.Peer == peer);
            if (session is not null && !session.Inbox.Writer.TryWrite(packet))
            {
                RelayLogger.Error($"[HOST] Inbox full for {peer.Address}; disconnecting slow peer.");
                peer.Disconnect();
            }
        }
        void OnDisconnected(IRelayPeer peer, PeerClosed closed)
        {
            var session = sessions.Keys.FirstOrDefault(s => s.Peer == peer);
            if (session is null)
                return;
            session.Inbox.Writer.TryComplete();
            sessions.TryRemove(session, out _);
            session.Dispose();
            _reporter.PeerKey = null;
            Refresh();
            RelayLogger.Info($"[HOST] Disconnected {peer.Address}: {closed.Reason}");
        }
        bool HasRoom() => sessions.Count < RelayLimits.MaxRemotePeers;
        var listener = new RelayListener(_key, OnConnected, OnReceived, OnDisconnected, hasRoom: HasRoom, guard: guard);
        var net = new NetManager(listener);
        if (!net.Start(_port))
        {
            // Another program (or a second relay) holds the port; the game shows this instead of "farm open".
            RelayLogger.Error($"[HOST] Port {_port} is already in use; the farm is not open.");
            _reporter.Set("error", "host", 0, "port_busy");
            return 1;
        }
        using var pollCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var pollTask = Task.Run(async () =>
        {
            while (!pollCts.IsCancellationRequested)
            {
                net.PollEvents();
                listener.Tick();
                try
                {
                    await Task.Delay(10, pollCts.Token);
                }
                catch (OperationCanceledException)
                {
                }
            }
        }, pollCts.Token);
        var extraTask = _extra?.RunAsync(new PeerEvents(OnConnected, OnReceived, OnDisconnected, d => { detail = d; Refresh(); }, guard), _key, HasRoom, pollCts.Token);
        Refresh();
        RelayLogger.Info($"[HOST] Listening on :{_port}");
        using var outWatcher = new OutFileWatcher(_outPath);
        try
        {
            string? last = null;
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    var raw = await RelayFileStore.ReadCurrentTextSharedAsync(_outPath, ct);
                    if (raw is not null && raw != last)
                    {
                        last = raw;
                        var state = PlayerState.Parse(raw);
                        if (state is not null)
                        {
                            // A new local id (e.g. the game replacing an older mod's out.json) must not leave the old one as a ghost.
                            if (hostPid is not null && hostPid != state.PlayerId)
                                states.TryRemove(hostPid, out _);
                            hostPid = state.PlayerId;
                            bindings.BindLocal(hostToken, hostPid);
                            states[state.PlayerId] = state.Payload;
                            await WriteRemoteIfChanged(hostPid, ct);
                            PushToAll();
                        }
                    }
                }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    // One bad state must never end the session.
                    RelayLogger.Error($"[HOST] Local state update failed: {ex.Message}");
                }
                figures.Flush(); // the game took the last figure part: the next held one follows
                // A throttled (Steam) peer may have been held back by the 100 ms gap; the next due state goes out here.
                PushToAll(throttledOnly: true);
                // The host keeps its own crash reports (saved locally); only the joiner sends hers to the host.
                // Wakes at once when out.json changes; a throttled (Steam) peer keeps the 50 ms step for its gate.
                await outWatcher.WaitAsync(sessions.Keys.Any(s => s.Peer.ThrottlesStates), ct);
            }
        }
        catch (OperationCanceledException) { }
        finally
        {
            await pollCts.CancelAsync();
            try
            {
                await pollTask;
            }
            catch (OperationCanceledException)
            {
            }

            if (extraTask is not null)
                try
                {
                    await extraTask;
                }
                catch (OperationCanceledException) { }
                catch (Exception ex) { RelayLogger.Error($"[HOST] Steam listener ended: {ex.Message}"); }
            net.Stop();
            foreach (var (session, _) in sessions)
            {
                session.Dispose();
            }
        }
        return 0;

        async Task ReadLoop(ClientSession session, CancellationToken token)
        {
            try
            {
                await foreach (var packet in session.Inbox.Reader.ReadAllAsync(token))
                {
                    // Packets still queued from a closed session are stale; ReadAllAsync would keep draining them.
                    if (session.Closed.IsCancellationRequested)
                        break;
                    try
                    {
                        await HandlePacket(session, packet, token);
                    }
                    catch (OperationCanceledException) { throw; }
                    // Nothing a peer sends may take the read loop down.
                    catch (Exception ex) { RelayLogger.Error($"[HOST] Packet from {session.Peer.Address} failed: {ex.Message}"); }
                }
            }
            catch (OperationCanceledException) { }
            finally
            {
                // Released only here, after the last packet, so a queued state cannot re-bind a closed session.
                if (bindings.Release(session) is { } pid)
                    states.TryRemove(pid, out _);
            }
        }
        async Task HandlePacket(ClientSession session, RelayPacket packet, CancellationToken token)
        {
            if (packet.Kind == RelayPacketKind.CrashReport)
            {
                if (crashIntake.Accept(session.CrashGate, session.PlayerId is not null, DateTime.UtcNow, session.Peer.Address.ToString()))
                    CrashReportStore.SavePartner(_mpDir, packet, DateTime.Now);
                return;
            }
            if (packet.Kind == RelayPacketKind.DiagReport)
            {
                if (diagIntake.Accept(session.DiagGate, session.PlayerId is not null, DateTime.UtcNow, session.Peer.Address.ToString()))
                    DiagReportStore.SavePartner(_mpDir, packet, DateTime.Now);
                return;
            }
            if (packet.Kind == RelayPacketKind.FigurePart)
            {
                figures.Accept(packet, session.PeerKey, DateTime.UtcNow, session.Peer.Address.ToString());
                return;
            }
            if (packet.Kind == RelayPacketKind.UpdateChunk)
            {
                if (session.Update is { } receiver)
                    await receiver.OnChunkAsync(packet, token);
                return;
            }
            if (packet.Kind != RelayPacketKind.Json)
                return;
            var message = RelayMessageParser.Parse(Encoding.UTF8.GetString(packet.Data));
            if (message is IUpdateControl control)
            {
                if (session.Update is { } transfer)
                    await transfer.OnControlAsync(control, token);
                return;
            }
            if (message is RelayHello hello)
            {
                if (session.HelloLogged)
                    return;
                session.HelloLogged = true;
                PartnerHello.Report("[HOST]", hello, OwnMod(), lastHello);
                lastHello = hello;
                return;
            }
            if (message is SnapshotRequest)
            {
                RequestSnapshot(session, token);
                return;
            }
            if (message is not PlayerState state)
                return;
            switch (bindings.Bind(session, state.PlayerId))
            {
                case BindResult.Ok:
                    break;
                case BindResult.Rebound:
                    RelayLogger.Info($"[HOST] {session.Peer.Address} switched player_id '{RelayLogger.Untrusted(session.PlayerId)}' -> '{RelayLogger.Untrusted(state.PlayerId)}'.");
                    if (session.PlayerId is { } old)
                        states.TryRemove(old, out _);
                    break;
                case BindResult.Duplicate:
                    RelayLogger.Error($"[HOST] Rejected {session.Peer.Address}: player_id '{RelayLogger.Untrusted(state.PlayerId)}' is already in use.");
                    session.Peer.Disconnect();
                    return;
                default:
                    if (!session.MismatchLogged)
                    {
                        session.MismatchLogged = true;
                        RelayLogger.Error($"[HOST] Dropping packets from {session.Peer.Address}: invalid player_id or one held by another player (bound: '{RelayLogger.Untrusted(session.PlayerId)}').");
                    }
                    return;
            }
            // Set once per session: a player id stated later must not move the session onto another joiner's figure.
            // shortcut: a salt that arrives or changes after the first id is not picked up, upgrade with fh_salt (MODLOG, S49-2a).
            if (session.PeerKey is null && session.PlayerId != state.PlayerId)
                _reporter.PeerKey = session.PeerKey = FigureKey.Of((session.Peer as Steam.SteamPeer)?.Id, state.PlayerId, FigureKey.SaltOf(_mpDir));
            session.PlayerId = state.PlayerId;
            states[state.PlayerId] = state.Payload;
            if (hostPid is not null)
                await WriteRemoteIfChanged(hostPid, token);
            PushToAll();
            if (!session.HelloSent)
            {
                session.HelloSent = true;
                await RelayTransport.SendLockedAsync(session, PartnerHello.Own("host", HostState()?["mver"], _update?.Store), token);
            }
        }
        JsonObject? HostState() => hostPid is { } pid && states.TryGetValue(pid, out var own) ? own : null;
        string OwnMod() => PartnerHello.ModOf(HostState()?["mver"]);
        void RequestSnapshot(ClientSession session, CancellationToken token)
        {
            if (!snapshotGate.TryBegin(DateTime.UtcNow))
            {
                if (!snapshotDropLogged)
                    RelayLogger.Info($"[HOST] Snapshot request from {session.Peer.Address} came within {RelayLimits.SnapshotRequestMinInterval.TotalSeconds:0}s of the last one; dropped for now, served once the gap has passed.");
                snapshotDropLogged = true;
                // The first waiter arms the retry; a later one (a reconnect) takes its place and is the one served.
                if (Interlocked.Exchange(ref snapshotPending, session) is null)
                    _ = Task.Run(async () =>
                    {
                        await Task.Delay(RelayLimits.SnapshotRequestMinInterval, token);
                        if (Interlocked.Exchange(ref snapshotPending, null) is { } waiting && !waiting.Closed.IsCancellationRequested)
                            RequestSnapshot(waiting, token);
                    }, token);
                return;
            }
            snapshotDropLogged = false;
            // Off the read loop, so state packets keep flowing while the game builds the snapshot.
            _ = Task.Run(async () =>
            {
                try
                {
                    await SendSnapshot(session, session.Closed);
                }
                catch (OperationCanceledException) { }
                catch (Exception ex) { RelayLogger.Error($"[HOST] Snapshot for {session.Peer.Address} failed: {ex.Message}"); }
                finally { snapshotGate.End(DateTime.UtcNow); }
            }, token);
        }
        async Task SendSnapshot(ClientSession session, CancellationToken token)
        {
            byte[]? world;
            byte[]? terrain;
            await snapshotLock.WaitAsync(token);
            try
            {
                var request = Path.Combine(_mpDir, "mp_snap_request");
                var ready = Path.Combine(_mpDir, "mp_snap_ready");
                try
                {
                    File.Delete(ready);
                }
                catch { }
                await File.WriteAllTextAsync(request, "{}", token);
                var asked = File.GetLastWriteTimeUtc(request);
                var start = DateTime.UtcNow;
                // A ready file older than this request answers an earlier one the game finished late; it is not this world.
                while (!File.Exists(ready) || File.GetLastWriteTimeUtc(ready) < asked)
                {
                    if ((DateTime.UtcNow - start).TotalMilliseconds > SnapshotTimeoutMs)
                    {
                        RelayLogger.Error($"[HOST] The game did not write a snapshot within {SnapshotTimeoutMs / 1000}s; {session.Peer.Address} gets no world this time.");
                        try { File.Delete(request); } catch { }
                        return;
                    }
                    await Task.Delay(100, token);
                }
                try
                {
                    File.Delete(ready);
                }
                catch { }
                world = await RelayFileStore.ReadBytesSharedAsync(Path.Combine(_mpDir, "world_snapshot.json"), token);
                terrain = await RelayFileStore.ReadBytesSharedAsync(Path.Combine(_mpDir, "world_farm_terrain.bin"), token);
            }
            finally { snapshotLock.Release(); }
            if (world is null)
                return;
            if (world.Length > RelayLimits.MaxSnapshotFileBytes || terrain?.Length > RelayLimits.MaxSnapshotFileBytes)
            {
                RelayLogger.Error($"[HOST] Snapshot exceeds {RelayLimits.MaxSnapshotFileBytes} bytes per file; not sent.");
                return;
            }
            await SendFile(session, "world_snapshot.json", world, token);
            if (terrain is not null)
                await SendFile(session, "world_farm_terrain.bin", terrain, token);
            await RelayTransport.SendLockedAsync(session, new SnapshotDone(), token);
        }
        async Task SendFile(ClientSession session, string name, byte[] bytes, CancellationToken token)
        {
            var id = name == "world_snapshot.json" ? SnapshotFileId.World : SnapshotFileId.Terrain;
            var total = (bytes.Length + ChunkBytes - 1) / ChunkBytes;
            await RelayTransport.SendLockedAsync(session, new SnapshotBegin(name, total, bytes.Length), token);
            for (var i = 0; i < total; i++)
            {
                var offset = i * ChunkBytes;
                await RelayTransport.SendLockedSnapshotChunkAsync(session, id, i, bytes, offset, Math.Min(ChunkBytes, bytes.Length - offset), token);
            }
            await RelayTransport.SendLockedAsync(session, new SnapshotEnd(name), token);
        }
        static async Task WriteLoop(ClientSession session, CancellationToken token)
        {
            try
            {
                await foreach (var message in session.Outbox.Reader.ReadAllAsync(token))
                {
                    await RelayTransport.SendLockedAsync(session, message, token);
                }
            }
            catch (OperationCanceledException) { }
        }
    }

    internal static string BuildRemoteJson(ConcurrentDictionary<string, JsonObject> states, string? exclude)
    {
        var players = new JsonArray();
        foreach (var (pid, state) in states)
        {
            if (pid != exclude)
                players.Add(state.DeepClone());
        }
        return new JsonObject { ["players"] = players }.ToJsonString();
    }
}
