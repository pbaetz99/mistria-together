using System.Text;
using System.Threading.Channels;
using MomiMpRelay.Crash;
using MomiMpRelay.FileSystem;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;
using MomiMpRelay.Snapshots;
using MomiMpRelay.Status;

namespace MomiMpRelay.Modes;

public sealed class RelayClient
{
    const int MaxReconnectDelaySeconds = 10;
    readonly string _mpDir, _outPath, _remotePath; readonly StatusReporter _reporter; readonly string _key; readonly bool _codeUsable, _codeWeak;
    readonly IClientTransport _transport;
    readonly CrashReporter? _crash; readonly CrashIntake _crashIntake = new();
    public RelayClient(string host, int port, string mpDir, string outPath, string remotePath, StatusReporter reporter,
        string? joinCode = null, IClientTransport? transport = null, CrashReporter? crash = null)
    {
        _crash = crash;
        _key = RelayProtocol.KeyFor(joinCode);
        _codeUsable = RelayProtocol.IsUsableCode(joinCode);
        _codeWeak = RelayProtocol.IsWeakCode(joinCode);
        _transport = transport ?? new LiteNetClientTransport(host, port, _key);
        _mpDir = mpDir;
        _outPath = outPath;
        _remotePath = remotePath;
        _reporter = reporter;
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
                var send = SendLoop(peer, linkCts.Token);
                var receive = ReceiveLoop(open.Incoming, linkCts.Token);
                await Task.WhenAny(send, receive);
                await linkCts.CancelAsync();
                try
                {
                    await Task.WhenAll(send, receive);
                }
                catch { }
                failure = open.Failure;
                final = open.Final;
            }
            catch (OperationCanceledException) { break; }
            catch (Exception ex)
            {
                RelayLogger.Error($"[CLIENT] {ex.Message}");
                failure = link?.Failure;
                final = link?.Final == true;
                if (ex is TimeoutException)
                    failure ??= "unreachable";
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
        var stateSent = false;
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
                var state = raw is null ? null : PlayerState.Parse(raw);
                if (state is not null && gate.ShouldSend(raw!, Environment.TickCount64))
                {
                    RelayTransport.Send(peer, state, ct);
                    stateSent = true;
                }
                // The host drops a crash report from a session that has not sent its player state yet.
                if (stateSent)
                    _crash?.TrySendPending(packet => RelayTransport.SendEncoded(peer, packet));
                await outWatcher.WaitAsync(peer.ThrottlesStates, ct); // wakes when out.json changes, else after at most 100 ms
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex) { RelayLogger.Error($"[CLIENT] Send: {ex.Message}"); return; }
        }
    }

    async Task ReceiveLoop(ChannelReader<RelayPacket> messages, CancellationToken ct)
    {
        using var snap = new SnapshotReceiver(_mpDir);
        var crashGate = CrashIntake.NewSessionGate();
        try
        {
            await foreach (var packet in messages.ReadAllAsync(ct))
            {
                if (packet.Kind == RelayPacketKind.CrashReport)
                {
                    if (_crashIntake.Accept(crashGate, true, DateTime.UtcNow, "the host"))
                        CrashReportStore.SavePartner(_mpDir, packet, DateTime.Now);
                    continue;
                }
                if (packet.Kind == RelayPacketKind.SnapshotChunk)
                {
                    if (RelayPacketCodec.TryDecodeSnapshotChunk(packet, out var chunk))
                        await snap.HandleChunkAsync(chunk.FileId, chunk.Sequence, chunk.Data, ct);
                    continue;
                }
                if (packet.Kind != RelayPacketKind.Json)
                    continue;
                var message = RelayMessageParser.Parse(Encoding.UTF8.GetString(packet.Data));
                if (message is IMpControlMessage control)
                {
                    await snap.HandleAsync(control, ct);
                    continue;
                }
                if (message is RelayStateUpdate update)
                    await File.WriteAllTextAsync(_remotePath, update.ToJson().ToJsonString(), ct);
            }
        }
        catch (OperationCanceledException) { }
    }
}
