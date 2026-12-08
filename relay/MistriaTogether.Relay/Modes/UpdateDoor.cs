using System.Collections.Concurrent;
using System.Text;
using System.Text.Json;
using LiteNetLib;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Modes;

/// <summary>The last real session (host or join) this relay ran: what the update door uses while the role is off.</summary>
public sealed record LastSession(string Mode, string Where, int Port, string Code);

/// <summary>
/// Update mode for role off (docs/PLAN-AUTOUPDATE.md, "Update ohne Spiel"): the title screen switches the relay off, so no
/// session carries updates. The door uses the last real session instead: a last host listens on its port, a last UDP joiner
/// asks that host every 2 minutes. Same join code and handshake as a game link, but only update traffic: no states, no world,
/// no status for the game. The game and the door never meet: each side drops the other's connection request (RelayListener.Screen).
/// </summary>
public sealed class UpdateDoor(UpdateKit kit, Func<string, int, string, IClientTransport>? transport = null,
    Func<TimeSpan, CancellationToken, Task>? delay = null)
{
    public const string AllowWeakFile = "allow_weak_door";

    public static readonly TimeSpan AskEvery = TimeSpan.FromMinutes(2), MaxWait = TimeSpan.FromMinutes(32);
    const string FileName = "last_session.json";
    readonly Func<string, int, string, IClientTransport> _transport = transport
        ?? ((host, port, key) => new LiteNetClientTransport(host, port, key, RelayProtocol.UpdateVersion));
    readonly Func<TimeSpan, CancellationToken, Task> _delay = delay ?? Task.Delay;

    /// <summary>Kept in update/ for the owner only (it holds the join code); never written to the log.</summary>
    public static void Remember(UpdateStore store, LastSession last)
    {
        // A start that cannot work (no code, join without an address) must not overwrite a session that did.
        if (!RelayProtocol.IsUsableCode(last.Code) || (last.Mode != "host" && last.Where.Trim().Length == 0))
            return;
        try
        {
            Directory.CreateDirectory(store.Root);
            var path = Path.Combine(store.Root, FileName);
            var tmp = path + ".tmp";
            File.Delete(tmp); // the create mode below applies to a new file only
            var options = new FileStreamOptions { Mode = FileMode.CreateNew, Access = FileAccess.Write };
            if (!OperatingSystem.IsWindows())
                options.UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite;
            using (var file = new FileStream(tmp, options))
                JsonSerializer.Serialize(file, last);
            File.Move(tmp, path, overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            RelayLogger.Error($"[UPDATE] Could not remember the last session: {ex.Message}");
        }
    }

    public static LastSession? Recall(UpdateStore store)
    {
        try
        {
            var last = JsonSerializer.Deserialize<LastSession>(File.ReadAllText(Path.Combine(store.Root, FileName)));
            return last is { Mode: not null, Where: not null, Code: not null, Port: > 0 and <= 65535 } ? last : null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException) { return null; }
    }

    /// <summary>Runs until <paramref name="ct"/> ends; returns at once when there is nothing to do. Never throws: its errors are not the game's.</summary>
    public async Task<int> RunAsync(CancellationToken ct)
    {
        try
        {
            // No code, no open port and no knocking: the door is only for the partner of the last session.
            if (Recall(kit.Store) is not { } last || !RelayProtocol.IsUsableCode(last.Code))
                return 0;
            var key = RelayProtocol.KeyFor(last.Code);
            if (last.Mode == "join" && last.Where.Length > 0 && !last.Where.Equals(RelayControl.SteamAddress, StringComparison.OrdinalIgnoreCase))
                return await AskAsync(_transport(last.Where, last.Port, key), ct);
            if (last.Mode != "host" && !File.Exists(kit.Store.OfferFile))
                return 0;
            // Open around the clock, a weak code would be guessed in days despite HandshakeGuard; the game only warns about it.
            // Temporary override by the host (file update/allow_weak_door): lets a partner on an old weak code still get the update.
            if (RelayProtocol.IsWeakCode(last.Code))
            {
                if (!File.Exists(Path.Combine(kit.Store.Root, AllowWeakFile)))
                {
                    RelayLogger.Info("[UPDATE] Join code is weak; no update door (choose a new invite code).");
                    return 0;
                }
                RelayLogger.Info("[UPDATE] Join code is weak, but update/" + AllowWeakFile + " allows the update door for now. Remove the file to close it.");
            }
            return await ListenAsync(last.Port, key, ct);
        }
        catch (OperationCanceledException) { return 0; }
        catch (Exception ex)
        {
            RelayLogger.Error($"[UPDATE] Update door: {ex.Message}");
            return 1;
        }
    }

    /// <summary>Only update traffic is looked at; states, snapshots, crash reports and anything else are dropped.</summary>
    internal static async Task HandleAsync(UpdateTransfer transfer, RelayPacket packet, CancellationToken ct)
    {
        if (packet.Kind == RelayPacketKind.UpdateChunk)
            await transfer.OnChunkAsync(packet, ct);
        else if (packet.Kind == RelayPacketKind.Json && RelayMessageParser.Parse(Encoding.UTF8.GetString(packet.Data)) is IUpdateControl control)
            await transfer.OnControlAsync(control, ct);
    }

    /// <summary>Wait before the next try: 2 minutes, doubled for each failure in a row, at most 32 minutes.</summary>
    internal static TimeSpan WaitAfter(int failures) =>
        TimeSpan.FromTicks(Math.Min(AskEvery.Ticks << Math.Clamp(failures - 1, 0, 10), MaxWait.Ticks));

    async Task<int> ListenAsync(int port, string key, CancellationToken ct)
    {
        var sessions = new ConcurrentDictionary<IRelayPeer, ClientSession>();
        var work = new ConcurrentBag<Task>();
        void OnConnected(IRelayPeer peer, string address)
        {
            var session = new ClientSession(peer);
            // Bound from the start: the handshake proved the code, and no player state ever comes on this link.
            var transfer = session.Update = kit.NewTransfer(new SessionUpdateLink(session), () => true);
            sessions[peer] = session;
            work.Add(Task.Run(() => UpdateKit.RunLoopAsync(transfer, session.Closed)));
            work.Add(Task.Run(() => ReadAsync(session)));
            RelayLogger.Info($"[UPDATE] + {address} (update door, updates only)");
        }
        void OnReceived(IRelayPeer peer, RelayPacket packet)
        {
            if (sessions.TryGetValue(peer, out var session) && !session.Inbox.Writer.TryWrite(packet))
                peer.Disconnect();
        }
        void OnDisconnected(IRelayPeer peer, PeerClosed closed)
        {
            if (sessions.TryRemove(peer, out var session))
                session.Dispose();
        }
        var listener = new RelayListener(key, OnConnected, OnReceived, OnDisconnected,
            hasRoom: () => sessions.Count < RelayLimits.MaxRemotePeers, guard: new HandshakeGuard(), version: RelayProtocol.UpdateVersion);
        var net = new NetManager(listener);
        // Nothing else restarts the door while the game stays closed, so a busy port is tried again instead of given up.
        for (var said = false; !net.Start(port); said = true)
        {
            if (!said)
                RelayLogger.Error($"[UPDATE] Port {port} is in use; the update door tries again every {AskEvery.TotalMinutes:0} min.");
            await _delay(AskEvery, ct);
        }
        RelayLogger.Info($"[UPDATE] Update door open on :{port} (role off, updates only).");
        try
        {
            while (!ct.IsCancellationRequested)
            {
                net.PollEvents();
                listener.Tick();
                await Task.Delay(10, ct);
            }
        }
        catch (OperationCanceledException) { }
        finally
        {
            net.Stop();
            foreach (var session in sessions.Values)
                session.Dispose();
            // The transfers let go of their download files before a game session opens them again (it resumes there).
            await Task.WhenAll(work);
            RelayLogger.Info("[UPDATE] Update door closed.");
        }
        return 0;
    }

    static async Task ReadAsync(ClientSession session)
    {
        try
        {
            await foreach (var packet in session.Inbox.Reader.ReadAllAsync(session.Closed))
                try
                {
                    await HandleAsync(session.Update!, packet, session.Closed);
                }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    RelayLogger.Error($"[UPDATE] Packet from {session.Peer.Address} failed: {ex.Message}");
                }
        }
        catch (OperationCanceledException) { }
    }

    async Task<int> AskAsync(IClientTransport transport, CancellationToken ct)
    {
        await using var _ = transport;
        var failures = 0;
        while (!ct.IsCancellationRequested)
        {
            IClientLink? link = null;
            try
            {
                await using var open = link = transport.Open();
                var peer = await open.ConnectAsync(ct);
                failures = 0;
                RelayLogger.Info("[UPDATE] Update link to the host is up (role off, updates only).");
                await FetchAsync(peer, open, ct);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested) { break; }
            catch (Exception)
            {
                failures++;
                RelayLogger.Info($"[UPDATE] No update link ({link?.Failure ?? "unreachable"}); next try in {WaitAfter(failures).TotalMinutes:0} min.");
            }
            if (link?.Final == true)
            {
                // The host refused the code a few times: guessing on is not ours to do. A new session (or code) starts afresh.
                RelayLogger.Error("[UPDATE] The join code was refused several times; no more update tries until the next session.");
                try { await Task.Delay(Timeout.Infinite, ct); } catch (OperationCanceledException) { }
                return 1;
            }
            try
            {
                await _delay(failures == 0 ? AskEvery : WaitAfter(failures), ct);
            }
            catch (OperationCanceledException) { break; }
        }
        return 0;
    }

    async Task FetchAsync(IRelayPeer peer, IClientLink open, CancellationToken ct)
    {
        var transfer = kit.NewTransfer(new PeerUpdateLink(peer), () => true);
        using var linkCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var loop = UpdateKit.RunLoopAsync(transfer, linkCts.Token);
        try
        {
            await foreach (var packet in open.Incoming.ReadAllAsync(ct))
                try
                {
                    await HandleAsync(transfer, packet, ct);
                }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    RelayLogger.Error($"[UPDATE] Packet from the host failed: {ex.Message}");
                }
        }
        finally
        {
            await linkCts.CancelAsync();
            await loop; // lets go of the download file, so the next link or game session resumes it
        }
    }
}
