using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

/// <summary>An in-memory Steam: friends, sessions that must be accepted, a send buffer that can run full.</summary>
sealed class FakeSteamNetwork
{
    readonly Dictionary<ulong, FakeSteamApi> _nodes = [];
    readonly List<(ulong From, ulong To, byte[] Data)> _wire = [];

    /// <summary>Everything that was ever sent, to look at what is on the wire.</summary>
    public IReadOnlyList<(ulong From, ulong To, byte[] Data)> Wire { get { lock (_wire) return [.. _wire]; } }

    internal void Record(ulong from, ulong to, byte[] data)
    {
        lock (_wire)
            _wire.Add((from, to, data.ToArray()));
    }

    public FakeSteamApi Add(ulong id, string name, uint gameApp = 0, int capacity = SteamWire.MaxMessageBytes)
    {
        var node = new FakeSteamApi(this, id, name, gameApp, capacity);
        _nodes[id] = node;
        return node;
    }

    public void Befriend(FakeSteamApi a, FakeSteamApi b)
    {
        a.Friend(b.MyId);
        b.Friend(a.MyId);
    }

    public FakeSteamApi? Node(ulong id) => _nodes.GetValueOrDefault(id);
}

sealed class FakeSteamApi(FakeSteamNetwork net, ulong id, string name, uint gameApp, int capacity) : ISteamApi
{
    readonly object _gate = new();
    readonly HashSet<ulong> _friends = [], _accepted = [];
    readonly Queue<SteamInbound> _queue = new();
    int _queuedBytes;

    public ulong MyId => id;
    public string MyName => name;
    public string RelayStatus => "Current";
    public uint GameApp { get; set; } = gameApp;
    public bool Disposed { get; private set; }
    public int Pumps { get; private set; }
    public int LimitHits { get; private set; }
    public bool Online { get; set; } = true;

    /// <summary>What the relay set as rich presence (a real Steam shows it to friends); cleared by ClearRichPresence.</summary>
    public Dictionary<string, string> Presence { get; } = [];
    public int PresenceClears { get; private set; }
    /// <summary>Every InviteUserToGame call; the answer it gets is <see cref="InviteResult"/>.</summary>
    public List<(ulong Friend, string Connect)> Invites { get; } = [];
    public bool InviteResult { get; set; } = true;
    public string LaunchLine { get; set; } = "";
    public event Action<ulong, string>? JoinRequested;
    readonly Queue<(ulong, string)> _joinRequests = new();

    /// <summary>A friend clicked "Join Game" or an invitation: Steam delivers it on the next pump.</summary>
    public void RaiseJoinRequested(ulong friend, string connect)
    {
        lock (_gate)
            _joinRequests.Enqueue((friend, connect));
    }

    public void SetRichPresence(string key, string value) => Presence[key] = value;

    public void ClearRichPresence()
    {
        PresenceClears++;
        Presence.Clear();
    }

    public bool InviteUserToGame(ulong friend, string connect)
    {
        Invites.Add((friend, connect));
        return InviteResult && _friends.Contains(friend);
    }

    public string LaunchCommandLine() => LaunchLine;

    public void Friend(ulong other) => _friends.Add(other);

    public IReadOnlyList<SteamFriend> Friends() =>
        _friends.Select(f => new SteamFriend(f, net.Node(f)!.MyName, net.Node(f)!.GameApp, net.Node(f)!.Online)).ToList();

    public string NameOf(ulong other) => net.Node(other)?.MyName ?? "?";
    public bool IsFriend(ulong other) => _friends.Contains(other);

    public SteamSendResult Send(ulong to, byte[] data)
    {
        if (Disposed || data.Length > SteamWire.MaxMessageBytes || net.Node(to) is not { } target)
            return SteamSendResult.Failed;
        net.Record(id, to, data);
        lock (_gate)
            _accepted.Add(to); // sending opens the session from our side, as in Steam
        return target.Enqueue(id, data) ? SteamSendResult.Ok : SteamSendResult.LimitExceeded;
    }

    bool Enqueue(ulong from, byte[] data)
    {
        lock (_gate)
        {
            if (_queuedBytes + data.Length > capacity)
            {
                LimitHits++;
                return false;
            }
            _queue.Enqueue(new SteamInbound(from, data.ToArray()));
            _queuedBytes += data.Length;
            return true;
        }
    }

    public void Pump(List<SteamInbound> inbound)
    {
        // Like the real API (kept until someone listens): a click that comes before the first subscriber is not lost.
        (ulong, string)[] joins = [];
        lock (_gate)
            if (JoinRequested is not null)
            {
                joins = _joinRequests.ToArray();
                _joinRequests.Clear();
            }
        foreach (var (friend, connect) in joins)
            JoinRequested?.Invoke(friend, connect);
        lock (_gate)
        {
            Pumps++;
            while (_queue.TryDequeue(out var message))
            {
                _queuedBytes -= message.Data.Length;
                // Like the real API: a session is accepted for friends only; others' messages vanish.
                if (_accepted.Contains(message.From) || _friends.Contains(message.From))
                    inbound.Add(message);
            }
        }
    }

    public void Dispose() => Disposed = true;
}
