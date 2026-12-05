using System.Threading.Channels;
using LiteNetLib;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Steam;

/// <summary>
/// The joiner's way over Steam: finds the friend who is playing the game (or the pinned one), says Hello with the join
/// key and waits for Accept or Reject. Owns the runtime, so Steam is let go of when the session ends.
/// </summary>
public sealed class SteamClientTransport(SteamRuntime runtime, string key, ISet<uint> appIds, ulong? pinnedPartner = null,
    Func<long>? clock = null, TimeSpan? connectTimeout = null, TimeSpan? idleTimeout = null) : IClientTransport
{
    public IClientLink Open() => new SteamClientLink(runtime, key, appIds, pinnedPartner, clock ?? (() => Environment.TickCount64),
        connectTimeout ?? SteamWire.ConnectTimeout, idleTimeout ?? SteamWire.IdleTimeout);

    public ValueTask DisposeAsync()
    {
        runtime.Dispose();
        return ValueTask.CompletedTask;
    }
}

sealed class SteamClientLink(SteamRuntime runtime, string key, ISet<uint> appIds, ulong? pinned, Func<long> clock,
    TimeSpan connectTimeout, TimeSpan idleTimeout) : IClientLink
{
    const int PumpMs = 5, FindEveryMs = 500;
    static readonly TimeSpan InboxStall = TimeSpan.FromSeconds(5);
    readonly Channel<RelayPacket> _incoming = Channel.CreateBounded<RelayPacket>(new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
    readonly TaskCompletionSource<IRelayPeer> _connected = new(TaskCreationOptions.RunContinuationsAsynchronously);
    readonly CancellationTokenSource _stop = new();
    Task? _pump;
    SteamPeer? _peer;
    volatile string? _failure;

    public ChannelReader<RelayPacket> Incoming => _incoming.Reader;
    public string? Failure => _failure;

    public async Task<IRelayPeer> ConnectAsync(CancellationToken ct)
    {
        _pump = Task.Factory.StartNew(Run, CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
        return await _connected.Task.WaitAsync(ct);
    }

    void End(string? statusKey, string why)
    {
        _failure = statusKey;
        RelayLogger.Error($"[STEAM] {why}");
        _connected.TrySetException(new IOException(why));
        _incoming.Writer.TryComplete();
    }

    void Run()
    {
        ISteamApi? api = null;
        var inbound = new List<SteamInbound>();
        var accepted = false;
        var connectMs = (long)connectTimeout.TotalMilliseconds;
        var idleMs = (long)idleTimeout.TotalMilliseconds;
        var deadline = clock() + connectMs;
        long nextFind = 0;
        try
        {
            while (!_stop.IsCancellationRequested)
            {
                inbound.Clear();
                var current = runtime.Poll(inbound);
                var now = clock();
                if (!ReferenceEquals(current, api))
                {
                    if (api is not null)
                    {
                        End("unreachable", "Steam went away.");
                        return;
                    }
                    api = current;
                }
                if (api is null)
                {
                    if (now > deadline)
                    {
                        End("steam_off", $"Steam is not available: {runtime.LastError ?? "no answer"}.");
                        return;
                    }
                }
                else if (_peer is null)
                {
                    if (now >= nextFind)
                    {
                        nextFind = now + FindEveryMs;
                        if (SteamFriendFinder.Pick(api.Friends(), appIds, pinned) is { } friend)
                        {
                            RelayLogger.Info($"[STEAM] Connecting to {friend.Name}…");
                            _peer = new SteamPeer(api, friend.Id, friend.Name, (_, _) => { }, clock);
                            _peer.SendControl(SteamWire.HelloPacket(key));
                            deadline = now + connectMs;
                        }
                        else if (now > deadline)
                        {
                            End("steam_no_partner", "No Steam friend is playing the game.");
                            return;
                        }
                    }
                }
                else if (!accepted && now > deadline)
                {
                    End("unreachable", $"{_peer.Address} did not answer in time.");
                    return;
                }
                foreach (var message in inbound)
                {
                    if (_peer is null || message.From != _peer.Id || message.Data.Length == 0)
                        continue;
                    _peer.MarkRx();
                    if (!Handle(message.Data, ref accepted))
                        return;
                }
                if (accepted && _peer is not null)
                {
                    if (now - _peer.LastRx > idleMs)
                    {
                        End("unreachable", $"{_peer.Address} went silent.");
                        return;
                    }
                    if (now - _peer.LastTx > (long)SteamWire.PingEvery.TotalMilliseconds)
                        _peer.SendControl(SteamWire.Control(SteamWire.Ping));
                }
                _stop.Token.WaitHandle.WaitOne(PumpMs);
            }
        }
        catch (Exception ex)
        {
            End("unreachable", $"Steam failed: {ex.Message}");
        }
        finally
        {
            _incoming.Writer.TryComplete();
        }
    }

    /// <summary>False when the link is over.</summary>
    bool Handle(byte[] data, ref bool accepted)
    {
        switch (data[0])
        {
            case SteamWire.Accept:
                if (!accepted)
                {
                    accepted = true;
                    _connected.TrySetResult(_peer!);
                }
                return true;
            case SteamWire.Reject:
                End(RelayListener.StatusKeyFor(DisconnectReason.ConnectionRejected, data.Length > 1 ? data[1] : null),
                    "The host turned us away.");
                return false;
            case SteamWire.Bye:
                End(null, "The host left.");
                return false;
            case < 0x10 when accepted:
                if (data.Length > 1 + RelayLimits.MaxJsonBytes)
                    RelayLogger.Error($"[STEAM] Oversized packet ({data.Length} bytes) from the host; dropped.");
                else if (RelayPacketCodec.TryDecode(data, out var packet))
                    return Deliver(packet);
                else
                    RelayLogger.Error("[STEAM] Malformed or oversized packet from the host; dropped.");
                return true;
            default:
                return true;
        }
    }

    // The ~2 MB snapshot arrives in a burst; the reader catches up, so the pump waits a little instead of dropping chunks.
    bool Deliver(RelayPacket packet)
    {
        if (_incoming.Writer.TryWrite(packet))
            return true;
        try
        {
            if (_incoming.Writer.WriteAsync(packet, _stop.Token).AsTask().Wait(InboxStall))
                return true;
        }
        catch (Exception) { return false; } // closed or cancelled: the link is over anyway
        End(null, "Inbox stuck; letting go of the host.");
        return false;
    }

    public async ValueTask DisposeAsync()
    {
        await _stop.CancelAsync();
        if (_pump is not null)
            await _pump;
        _peer?.Disconnect();
        _incoming.Writer.TryComplete();
    }
}
