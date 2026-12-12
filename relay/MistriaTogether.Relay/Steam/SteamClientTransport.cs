using System.Threading.Channels;
using LiteNetLib;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// The joiner's way over Steam: tries the friends who are playing the game one after another (the explicit or remembered
/// partner first) and runs the <see cref="SteamHandshake"/> (a PAKE) with each; only a host that proves the join code is trusted,
/// and the first one that does is remembered. Owns the runtime, so Steam is let go of when the session ends.
/// </summary>
public sealed class SteamClientTransport(SteamRuntime runtime, string key, ISet<uint> appIds, ulong? pinnedPartner = null,
    Func<long>? clock = null, TimeSpan? connectTimeout = null, TimeSpan? idleTimeout = null, SteamPartnerPin? pin = null,
    string? spareKey = null) : IClientTransport
{
    // Lives as long as the session (not one link), so a friend who refused our code a few times is not asked again.
    readonly WrongCodeTally _tally = new();

    public IClientLink Open() => new SteamClientLink(runtime, key, appIds, pinnedPartner, clock ?? (() => Environment.TickCount64),
        connectTimeout ?? SteamWire.ConnectTimeout, idleTimeout ?? SteamWire.IdleTimeout, pin, spareKey, _tally);

    public ValueTask DisposeAsync()
    {
        runtime.Dispose();
        return ValueTask.CompletedTask;
    }
}

sealed class SteamClientLink(SteamRuntime runtime, string key, ISet<uint> appIds, ulong? pinned, Func<long> clock,
    TimeSpan connectTimeout, TimeSpan idleTimeout, SteamPartnerPin? pin, string? spareKey, WrongCodeTally tally) : IClientLink
{
    enum Stage { Hello, Auth, Accepted }
    const int PumpMs = 5, FindEveryMs = 500;
    static readonly TimeSpan InboxStall = TimeSpan.FromSeconds(5);
    readonly Channel<RelayPacket> _incoming = Channel.CreateBounded<RelayPacket>(new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
    readonly TaskCompletionSource<IRelayPeer> _connected = new(TaskCreationOptions.RunContinuationsAsynchronously);
    readonly CancellationTokenSource _stop = new();
    Task? _pump;
    SteamPeer? _peer;
    Stage _stage;
    long _nextFind;
    SteamHandshake.Joiner? _handshake;
    readonly HashSet<ulong> _tried = [.. tally.Blocked()];
    string _key = key;
    string? _spareKey = spareKey; // an invited guest's join code: the token is void once the host restarted or invited them again
    string? _bestFailure; // what the friends we gave up on said; the most telling one is reported if none works
    volatile string? _failure;
    volatile bool _final;

    public ChannelReader<RelayPacket> Incoming => _incoming.Reader;
    public string? Failure => _failure;
    /// <summary>Every friend we could ask has refused our code several times: asking on is only guessing.</summary>
    public bool Final => _final;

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
        var connectMs = (long)connectTimeout.TotalMilliseconds;
        var idleMs = (long)idleTimeout.TotalMilliseconds;
        var deadline = clock() + connectMs;
        var preferred = pin?.Load();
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
                        End("unreachable_steam", "Steam went away.");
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
                    if (now >= _nextFind)
                    {
                        _nextFind = now + FindEveryMs;
                        if (SteamFriendFinder.Pick(api.Friends(), appIds, pinned, preferred, _tried) is { } friend)
                        {
                            RelayLogger.Info($"[STEAM] Connecting to {friend.Name}…");
                            _peer = new SteamPeer(api, friend.Id, friend.Name, (_, _) => { }, clock);
                            _stage = Stage.Hello;
                            var nonce = SteamHandshake.NewNonce();
                            _handshake = new SteamHandshake.Joiner(_key, api.MyId, friend.Id, nonce);
                            _peer.SendControl(SteamHandshake.HelloPacket(nonce));
                            deadline = now + connectMs;
                        }
                        else if (_bestFailure is not null || AllBlocked(api))
                        {
                            _final = AllBlocked(api);
                            End(_final ? "wrong_code" : _bestFailure ?? "wrong_code", "No Steam friend who plays the game knows our join code.");
                            return;
                        }
                        else if (now > deadline)
                        {
                            End("steam_no_partner", "No Steam friend is playing the game.");
                            return;
                        }
                    }
                }
                else if (_stage != Stage.Accepted && now > deadline)
                    GiveUp("unreachable_steam", $"{_peer.Address} did not answer in time.");
                foreach (var message in inbound)
                {
                    if (_peer is null || message.From != _peer.Id || message.Data.Length == 0)
                        continue;
                    _peer.MarkRx();
                    if (!Handle(api!, message.Data))
                        return;
                }
                if (_stage == Stage.Accepted && _peer is not null)
                {
                    if (now - _peer.LastRx > idleMs)
                    {
                        End("unreachable_steam", $"{_peer.Address} went silent.");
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
            End("unreachable_steam", $"Steam failed: {ex.Message}");
        }
        finally
        {
            _incoming.Writer.TryComplete();
        }
    }

    /// <summary>This friend is not our partner (or is gone): remember why, let go, and let the loop try the next one.</summary>
    void GiveUp(string statusKey, string why)
    {
        RelayLogger.Error($"[STEAM] {why}");
        if (statusKey == "wrong_code" && _spareKey is { } spare)
        {
            // Same host, the other key; the friend is not marked as tried.
            _key = spare;
            _spareKey = null;
            _peer!.Disconnect();
            _peer = null;
            _nextFind = 0;
            return;
        }
        if (_bestFailure is null || Rank(statusKey) > Rank(_bestFailure))
            _bestFailure = statusKey;
        if (statusKey == "wrong_code" || _stage == Stage.Auth) // our Auth was one guess at the code: any end now counts
            tally.Record(_peer!.Id);
        _tried.Add(_peer!.Id);
        _peer.Disconnect();
        _peer = null;
        _nextFind = 0;
    }

    bool AllBlocked(ISteamApi api)
    {
        var candidates = SteamFriendFinder.Candidates(api.Friends(), appIds, pinned).ToList();
        return candidates.Count > 0 && candidates.All(f => tally.IsBlocked(f.Id));
    }

    static int Rank(string statusKey) => statusKey switch { "wrong_code" => 3, "session_full" => 2, _ => 1 };

    /// <summary>False when the link is over.</summary>
    bool Handle(ISteamApi api, byte[] data)
    {
        var peer = _peer!;
        switch (data[0])
        {
            case SteamWire.Challenge when _stage == Stage.Hello && SteamHandshake.IsChallenge(data):
                if (_handshake!.Answer(data) is not { } auth)
                {
                    GiveUp("wrong_code", $"{peer.Address} sent nonsense instead of a challenge; not trusting it.");
                    return true;
                }
                _stage = Stage.Auth;
                peer.SendControl(auth);
                return true;
            case SteamWire.Accept when _stage == Stage.Auth:
                // The host's own proof: only someone who used the join code can make it.
                if (!_handshake!.HostProved(data))
                {
                    GiveUp("wrong_code", $"{peer.Address} does not know our join code; not trusting it.");
                    return true;
                }
                _stage = Stage.Accepted;
                tally.Clear(peer.Id);
                pin?.Save(peer.Id);
                _connected.TrySetResult(peer);
                return true;
            case SteamWire.Reject:
                var status = RelayListener.StatusKeyFor(DisconnectReason.ConnectionRejected, data.Length > 1 ? data[1] : null);
                if (_stage != Stage.Accepted)
                    GiveUp(status ?? "unreachable_steam", $"{peer.Address} turned us away.");
                else
                {
                    End(status, "The host turned us away.");
                    return false;
                }
                return true;
            case SteamWire.Bye:
                if (_stage != Stage.Accepted)
                {
                    GiveUp("unreachable_steam", $"{peer.Address} hung up.");
                    return true;
                }
                End(null, "The host left.");
                return false;
            case < 0x10 when _stage == Stage.Accepted:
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
