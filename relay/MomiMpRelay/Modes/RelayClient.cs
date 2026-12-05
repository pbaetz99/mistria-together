using System.Text;
using System.Threading.Channels;
using LiteNetLib;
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
    const int PollMs = 50, MaxReconnectDelaySeconds = 10;
    readonly string _host, _mpDir, _outPath, _remotePath; readonly int _port; readonly StatusReporter _reporter; readonly string _key; readonly CrashReporter? _crash; readonly CrashIntake _crashIntake = new();
    public RelayClient(string host, int port, string mpDir, string outPath, string remotePath, StatusReporter reporter, string? joinCode = null, CrashReporter? crash = null)
    {
        _crash = crash;
        _key = RelayProtocol.KeyFor(joinCode);
        _host = host;
        _port = port;
        _mpDir = mpDir;
        _outPath = outPath;
        _remotePath = remotePath;
        _reporter = reporter;
    }

    public async Task<int> RunAsync(CancellationToken ct)
    {
        if (_key == RelayProtocol.ConnectionKey)
            RelayLogger.Error("[CLIENT] Warning: no join code set; connecting with the default key.");
        var reconnectDelay = TimeSpan.FromSeconds(1);
        // Why the last attempt failed (RelayListener.StatusKeyFor). It stays on show while we keep retrying,
        // so a wrong code does not flicker back to "connecting".
        string? problem = null;
        while (!ct.IsCancellationRequested)
        {
            string? failure = null;
            try
            {
                var incoming = Channel.CreateBounded<RelayPacket>(new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
                var connected = new TaskCompletionSource<NetPeer>(TaskCreationOptions.RunContinuationsAsynchronously);
                var net = new NetManager(new RelayListener(_key, (peer, _) => connected.TrySetResult(peer), (peer, packet) => { if (!incoming.Writer.TryWrite(packet)) { RelayLogger.Error($"[CLIENT] Inbox full for {peer.Address}; disconnecting slow peer."); peer.Disconnect(); } }, (peer, disconnect) => { failure = RelayListener.StatusKeyFor(disconnect); incoming.Writer.TryComplete(); connected.TrySetException(new IOException($"Connection to {peer.Address} was closed: {disconnect.Reason}.")); }));
                using var pollCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                Task? poll = null;
                try
                {
                    net.Start();
                    ReportWaiting(problem);
                    RelayLogger.Info($"[CLIENT] Connecting to {_host}:{_port}…");
                    net.Connect(_host, _port, _key);
                    poll = Task.Run(async () => { while (!pollCts.IsCancellationRequested) { net.PollEvents(); try { await Task.Delay(10, pollCts.Token); } catch (OperationCanceledException) { } } }, pollCts.Token);
                    var peer = await connected.Task.WaitAsync(TimeSpan.FromSeconds(10), ct);
                    _reporter.Set("connected", "join", 1);
                    RelayLogger.Info("[CLIENT] Connected!");
                    reconnectDelay = TimeSpan.FromSeconds(1);
                    problem = null;
                    using var link = CancellationTokenSource.CreateLinkedTokenSource(ct);
                    // Every (re)connect needs a fresh world: events sent while we were away are lost.
                    RelayTransport.Send(peer, new SnapshotRequest(), link.Token);
                    var send = SendLoop(peer, link.Token);
                    var receive = ReceiveLoop(incoming.Reader, link.Token);
                    await Task.WhenAny(send, receive);
                    await link.CancelAsync();
                    try
                    {
                        await Task.WhenAll(send, receive);
                    }
                    catch { }
                }
                finally { await pollCts.CancelAsync(); net.Stop(); if (poll is not null) try { await poll; } catch (OperationCanceledException) { } }
            }
            catch (OperationCanceledException) { break; }
            catch (Exception ex)
            {
                RelayLogger.Error($"[CLIENT] {ex.Message}");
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

    async Task SendLoop(NetPeer peer, CancellationToken ct)
    {
        var stateSent = false;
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
                if (state is not null)
                {
                    RelayTransport.Send(peer, state, ct);
                    stateSent = true;
                }
                // The host drops a crash report from a session that has not sent its player state yet.
                if (stateSent)
                    _crash?.TrySendPending(packet => RelayTransport.SendEncoded(peer, packet));
                await Task.Delay(PollMs, ct);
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
