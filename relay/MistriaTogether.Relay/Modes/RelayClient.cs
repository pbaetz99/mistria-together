using System.Text;
using System.Threading.Channels;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Diag;
using MistriaTogether.Relay.Figure;
using MistriaTogether.Relay.FileSystem;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Snapshots;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Modes;

public sealed class RelayClient
{
    const int MaxReconnectDelaySeconds = 10;
    readonly string _mpDir, _outPath, _remotePath; readonly StatusReporter _reporter; readonly string _key; readonly bool _codeUsable, _codeWeak;
    readonly IClientTransport _transport;
    readonly CrashReporter? _crash; readonly DiagReporter? _diag; readonly CrashIntake _crashIntake = new();
    readonly SemaphoreSlim _writeLock = new(1, 1);
    readonly UpdateKit? _update;
    readonly FigureOutbox _figures;
    volatile bool _stateSent; // the host knows our player id
    volatile bool _helloLogged; // the host's hello on this link
    volatile string _ownMod = ""; // "mver" of the last state we sent
    volatile SnapshotReceiver? _snapshot;
    public RelayClient(string host, int port, string mpDir, string outPath, string remotePath, StatusReporter reporter,
        string? joinCode = null, IClientTransport? transport = null, CrashReporter? crash = null, UpdateKit? update = null, bool tokenKey = false, DiagReporter? diag = null)
    {
        _diag = diag;
        _update = update;
        _crash = crash;
        _key = RelayProtocol.KeyFor(joinCode);
        _diag?.BeginSession($"{host}:{port}:{_key}"); // one RelayClient = one host; its queued reports stay with it
        _codeUsable = tokenKey || RelayProtocol.IsUsableCode(joinCode); // an invitation token is the key, no saved code needed
        _codeWeak = RelayProtocol.IsWeakCode(joinCode);
        _transport = transport ?? new LiteNetClientTransport(host, port, _key);
        _mpDir = mpDir;
        _outPath = outPath;
        _remotePath = remotePath;
        _reporter = reporter;
        _figures = new FigureOutbox(mpDir);
    }

    public async Task<int> RunAsync(CancellationToken ct)
    {
        await using var transport = _transport;
        if (!_codeUsable)
        {
            RelayLogger.Error("[CLIENT] No join code set; not connecting. Set the invite code in the Co-op menu (or pass --code).");
            _reporter.Set("error", "join", 0, "code_needed");
            return 1;
        }
        if (_codeWeak)
            RelayLogger.Error("[CLIENT] Warning: the join code is short or simple. Ask the host for a longer one.");
        var reconnectDelay = TimeSpan.FromSeconds(1);
        // Why the last attempt failed (RelayListener.StatusKeyFor). It stays on show while we keep retrying,
        // so a wrong code does not flicker back to "connecting".
        string? problem = null;
        while (!ct.IsCancellationRequested)
        {
            string? failure = null;
            var final = false;
            IClientLink? link = null;
            try
            {
                await using var open = link = transport.Open();
                ReportWaiting(problem);
                var peer = await open.ConnectAsync(ct);
                _reporter.Set("connected", "join", 1);
                RelayLogger.Info("[CLIENT] Connected!");
                reconnectDelay = TimeSpan.FromSeconds(1);
                problem = null;
                using var linkCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                // Every (re)connect needs a fresh world: events sent while we were away are lost.
                RelayTransport.Send(peer, new SnapshotRequest(), linkCts.Token);
                _stateSent = false;
                _helloLogged = false;
                var transfer = _update?.NewTransfer(new PeerUpdateLink(peer), () => true, () => _snapshot?.InProgress == true); // connected = code proven; a world copy still goes first
                var send = SendLoop(peer, linkCts.Token);
                var receive = ReceiveLoop(open.Incoming, transfer, linkCts.Token);
                var updating = transfer is null ? Task.CompletedTask : UpdateKit.RunLoopAsync(transfer, linkCts.Token);
                await Task.WhenAny(send, receive);
                await linkCts.CancelAsync();
                try
                {
                    await Task.WhenAll(send, receive, updating);
                }
                catch { }
                failure = open.Failure;
                final = open.Final;
            }
            catch (OperationCanceledException) { break; }
            catch (Exception ex)
            {
                RelayLogger.Error($"[CLIENT] {ex.Message}");
                // A failure without a fixed key (socket error, Steam exception) is "unreachable" to the game, not "connecting".
                failure = link?.Failure ?? "unreachable";
                final = link?.Final == true;
            }
            if (!ct.IsCancellationRequested)
            {
                problem = failure;
                ReportWaiting(problem);
                try
                {
                    File.Delete(_remotePath);
                }
                catch { }
                if (final)
                {
                    // Every host we may ask has said the code is wrong a few times: asking on would only be guessing.
                    RelayLogger.Error("[CLIENT] The join code was refused several times; not trying again. Fix the code, then choose your farm again.");
                    return 1;
                }
                RelayLogger.Info($"[CLIENT] Reconnecting in {reconnectDelay.TotalSeconds:0}s…");
                try
                {
                    await Task.Delay(reconnectDelay, ct);
                }
                catch (OperationCanceledException) { break; }
                reconnectDelay = TimeSpan.FromSeconds(Math.Min(reconnectDelay.TotalSeconds * 2, MaxReconnectDelaySeconds));
            }
        }
        return 0;
    }

    void ReportWaiting(string? problem) =>
        _reporter.Set(problem is null ? "connecting" : "error", "join", 0, problem);

    async Task SendLoop(IRelayPeer peer, CancellationToken ct)
    {
        // A state goes out only when out.json changed (a watcher event can fire twice for one write); Steam also waits
        // at least 100 ms between states (the plan's limit for that path).
        var gate = new StateSendGate(peer.ThrottlesStates ? TimeSpan.FromMilliseconds(100) : TimeSpan.Zero);
        using var outWatcher = new OutFileWatcher(_outPath);
        while (!ct.IsCancellationRequested)
        {
            try
            {
                var resync = Path.Combine(_mpDir, "mp_resync");
                if (File.Exists(resync))
                {
                    try
                    {
                        File.Delete(resync);
                    }
                    catch { }
                    RelayTransport.Send(peer, new SnapshotRequest(), ct);
                }
                var raw = await RelayFileStore.ReadCurrentTextSharedAsync(_outPath, ct);
                // The gate sees the text first: an unchanged out.json (most 100 ms rounds) is not parsed again.
                if (raw is not null && gate.ShouldSend(raw, Environment.TickCount64) && PlayerState.Parse(raw) is { } state)
                {
                    RelayTransport.Send(peer, state, ct);
                    _ownMod = PartnerHello.ModOf(state.Payload["mver"]);
                    if (!_stateSent)
                        RelayTransport.Send(peer, PartnerHello.Own("joiner", state.Payload["mver"], _update?.Store), ct);
                    _stateSent = true;
                }
                // The host drops a crash report from a session that has not sent its player state yet.
                if (_stateSent)
                {
                    _crash?.TrySendPending(packet => RelayTransport.SendEncoded(peer, packet));
                    _diag?.TrySendPending(packet => RelayTransport.SendEncoded(peer, packet));
                    _figures.Pump(packet => RelayTransport.SendEncoded(peer, packet)); // her figure for the host, one part every 250 ms
                }
                await outWatcher.WaitAsync(peer.ThrottlesStates, ct); // wakes when out.json changes, else after at most 100 ms
            }
            catch (OperationCanceledException) { break; }
            catch (Exception ex) { RelayLogger.Error($"[CLIENT] Send: {ex.Message}"); return; }
        }
        // She leaves (role off, back to the title): what the game still handed over goes out before the link closes.
        try
        {
            if (_stateSent && peer.IsConnected && _figures.Drain(packet => RelayTransport.SendEncoded(peer, packet)) > 0)
                await Task.Delay(250, CancellationToken.None);
        }
        catch (Exception ex) { RelayLogger.Error($"[CLIENT] Last figure parts: {ex.Message}"); }
    }

    async Task ReceiveLoop(ChannelReader<RelayPacket> messages, UpdateTransfer? transfer, CancellationToken ct)
    {
        using var snap = new SnapshotReceiver(_mpDir);
        _snapshot = snap;
        var crashGate = CrashIntake.NewSessionGate();
        try
        {
            await foreach (var packet in messages.ReadAllAsync(ct))
            {
                try
                {
                    await HandlePacket(snap, crashGate, transfer, packet, ct);
                }
                catch (OperationCanceledException) { throw; }
                // One packet that fails (a snapshot file the disk refuses, say) must not drop the link and force a reconnect.
                catch (Exception ex) { RelayLogger.Error($"[CLIENT] Packet from the host failed: {ex.Message}"); }
            }
        }
        catch (OperationCanceledException) { }
    }

    async Task HandlePacket(SnapshotReceiver snap, IntervalGate crashGate, UpdateTransfer? transfer, RelayPacket packet, CancellationToken ct)
    {
        if (packet.Kind == RelayPacketKind.CrashReport)
        {
            if (_crashIntake.Accept(crashGate, true, DateTime.UtcNow, "the host"))
                CrashReportStore.SavePartner(_mpDir, packet, DateTime.Now);
            return;
        }
        if (packet.Kind == RelayPacketKind.SnapshotChunk)
        {
            if (RelayPacketCodec.TryDecodeSnapshotChunk(packet, out var chunk))
                await snap.HandleChunkAsync(chunk.FileId, chunk.Sequence, chunk.Data, ct);
            return;
        }
        if (packet.Kind == RelayPacketKind.UpdateChunk)
        {
            if (transfer is not null)
                await transfer.OnChunkAsync(packet, ct);
            return;
        }
        if (packet.Kind != RelayPacketKind.Json)
            return;
        var message = RelayMessageParser.Parse(Encoding.UTF8.GetString(packet.Data));
        if (message is IUpdateControl updateControl)
        {
            if (transfer is not null)
                await transfer.OnControlAsync(updateControl, ct);
        }
        else if (message is RelayHello hello)
        {
            if (!_helloLogged)
                PartnerHello.Report("[CLIENT]", hello, _ownMod, null);
            _helloLogged = true;
        }
        else if (message is IMpControlMessage control)
            await snap.HandleAsync(control, ct);
        else if (message is RelayStateUpdate update)
            // Written like the host writes its remote.json: whole file, then moved into place, so the game never reads a half one.
            await RelayFileStore.WriteRemoteAsync(_remotePath, update.Json, _writeLock, ct);
    }
}
