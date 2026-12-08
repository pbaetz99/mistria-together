using System.Net;
using LiteNetLib;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Networking;

/// <summary>The one byte a host rejects a connection with, so the joiner can tell the player why.</summary>
public enum RejectReason : byte
{
    WrongCode = 1,
    SessionFull = 2,
    /// <summary>The host speaks another handshake version (the co-op package differs between the two PCs).</summary>
    VersionMismatch = 3,
}

/// <summary>
/// The UDP side of a link, for the host and the joiner. The join code is never sent: the connection request carries only the
/// protocol version, and the join code is proved in the <see cref="SteamHandshake"/> (SRP-6a, ids 0) as the first thing on the
/// session, before any relay packet is looked at or any state is exchanged. The host screens requests through the
/// <see cref="HandshakeGuard"/> (per address and host-wide rate, escalating lockouts) and holds a connection that has not
/// proven the code for only <see cref="HandshakeMs"/> (at most 8 at once, 2 per address).
/// </summary>
sealed class RelayListener : INetEventListener
{
    const int MaxPending = 8, MaxPendingPerSender = 2, MaxHandshakeBytes = 512;
    public const long HandshakeMs = 10_000;

    sealed class Pending(long since, string sender)
    {
        public readonly long Since = since;
        public readonly string Sender = sender;
        public SteamHandshake.Host? Handshake;
        public bool Answered, Closed;
    }

    readonly Action<IRelayPeer, string> _connected;
    readonly Action<IRelayPeer, RelayPacket> _received;
    readonly Action<IRelayPeer, PeerClosed> _disconnected;
    readonly Action<IPEndPoint, System.Net.Sockets.SocketError> _networkError;
    readonly string _key;
    readonly Func<bool> _hasRoom;
    readonly HandshakeGuard _guard;
    readonly Func<long> _now;
    readonly bool _joiner;
    readonly string _version;
    // Host: connections that have not proven the code yet (events and Tick run on the poll thread).
    readonly Dictionary<NetPeer, Pending> _pending = [];
    // Joiner: the one handshake of this link; packets arrive on the receive thread, connect and disconnect on the poll thread.
    readonly object _gate = new();
    SteamHandshake.Joiner? _handshake;
    bool _authSent;
    volatile bool _accepted;
    volatile string? _localFailure;

    public RelayListener(
        string key,
        Action<IRelayPeer, string> connected,
        Action<IRelayPeer, RelayPacket> received,
        Action<IRelayPeer, PeerClosed> disconnected,
        Action<IPEndPoint, System.Net.Sockets.SocketError>? networkError = null,
        Func<bool>? hasRoom = null,
        HandshakeGuard? guard = null,
        Func<long>? clock = null,
        bool joiner = false,
        string version = RelayProtocol.UdpVersion)
    {
        _key = key;
        _version = version;
        _hasRoom = hasRoom ?? (() => true);
        _now = clock ?? (() => Environment.TickCount64);
        _guard = guard ?? new HandshakeGuard(_now);
        _joiner = joiner;
        _connected = connected;
        _received = received;
        _disconnected = disconnected;
        _networkError = networkError ?? ((endpoint, error) =>
            RelayLogger.Error($"[NET] {endpoint}: {error}"));
    }

    public int PendingCount => _pending.Count;

    public void OnPeerConnected(NetPeer peer)
    {
        if (!_joiner)
        {
            _pending[peer] = new Pending(_now(), SenderOf(peer));
            return;
        }
        var nonce = SteamHandshake.NewNonce();
        lock (_gate)
            _handshake = new SteamHandshake.Joiner(_key, 0, 0, nonce);
        LiteNetPeer.Of(peer).Send(SteamHandshake.HelloPacket(nonce));
    }

    public void OnPeerDisconnected(NetPeer peer, DisconnectInfo disconnectInfo)
    {
        // A connection that never proved the code was never announced, so nobody needs to hear that it ended.
        if (!_joiner && _pending.Remove(peer))
            return;
        _disconnected(LiteNetPeer.Of(peer), new PeerClosed(disconnectInfo.Reason.ToString(), StatusKeyFor(disconnectInfo) ?? _localFailure));
    }

    public void OnNetworkReceive(NetPeer peer, NetPacketReader reader, byte channelNumber,
        DeliveryMethod deliveryMethod)
    {
        try
        {
            var proving = _joiner ? !_accepted : _pending.ContainsKey(peer);
            if (proving)
            {
                Prove(peer, reader.AvailableBytes <= MaxHandshakeBytes ? reader.GetRemainingBytes() : []);
                return;
            }
            if (reader.AvailableBytes > 1 + RelayLimits.MaxJsonBytes)
            {
                RelayLogger.Error($"[NET] Oversized packet ({reader.AvailableBytes} bytes) from {peer.Address}; dropped.");
                return;
            }
            var data = reader.GetRemainingBytes();
            if (RelayPacketCodec.TryDecode(data, out var packet))
                _received(LiteNetPeer.Of(peer), packet);
            else
                RelayLogger.Error($"[NET] Malformed or oversized packet from {peer.Address}; dropped.");
        }
        finally { reader.Recycle(); }
    }

    /// <summary>Everything on a link before the code is proven: only the handshake, in order, once.</summary>
    void Prove(NetPeer peer, byte[] data)
    {
        if (_joiner)
            AnswerHost(peer, data);
        else
            JudgeJoiner(peer, data);
    }

    void JudgeJoiner(NetPeer peer, byte[] data)
    {
        var pending = _pending[peer];
        if (pending.Closed)
            return; // told to go; whatever still arrives before the disconnect is ignored
        var sender = SenderOf(peer);
        if (data.Length > 0 && data[0] == SteamWire.Hello && SteamHandshake.IsHello(data) && pending.Handshake is null && !pending.Answered)
        {
            pending.Handshake = new SteamHandshake.Host(_key, 0, 0, data[1..]);
            LiteNetPeer.Of(peer).Send(SteamHandshake.ChallengePacket(pending.Handshake.Salt, pending.Handshake.Public));
            return;
        }
        if (data.Length > 0 && data[0] == SteamWire.Auth && SteamHandshake.IsAuth(data) && pending.Handshake is { } asked)
        {
            pending.Handshake = null; // one try per challenge
            pending.Answered = true;
            var confirmation = asked.Verify(data.AsSpan(1, SteamHandshake.ElementBytes), data.AsSpan(1 + SteamHandshake.ElementBytes));
            if (confirmation is null)
            {
                _guard.Failed(sender);
                Reject(peer, RejectReason.WrongCode);
                return;
            }
            _guard.Succeeded(sender);
            if (!_hasRoom())
            {
                Reject(peer, RejectReason.SessionFull);
                return;
            }
            _pending.Remove(peer);
            LiteNetPeer.Of(peer).Send(SteamHandshake.AcceptPacket(confirmation));
            _connected(LiteNetPeer.Of(peer), peer.Address.ToString());
            return;
        }
        RelayLogger.Error($"[NET] {peer.Address} sent something before proving the join code; disconnecting.");
        pending.Closed = true;
        peer.Disconnect();
    }

    void AnswerHost(NetPeer peer, byte[] data)
    {
        SteamHandshake.Joiner? handshake;
        bool sendAuth;
        lock (_gate)
            (handshake, sendAuth) = (_handshake, !_authSent);
        if (handshake is null || data.Length == 0)
            return;
        if (data[0] == SteamWire.Challenge && SteamHandshake.IsChallenge(data) && sendAuth)
        {
            if (handshake.Answer(data) is not { } auth)
            {
                Fail(peer, "wrong_code", $"{peer.Address} sent nonsense instead of a challenge; not trusting it.");
                return;
            }
            lock (_gate)
                _authSent = true;
            LiteNetPeer.Of(peer).Send(auth);
        }
        else if (data[0] == SteamWire.Accept && !sendAuth)
        {
            // The host's own proof: only someone who used the join code can make it.
            if (!handshake.HostProved(data))
            {
                Fail(peer, "wrong_code", $"{peer.Address} does not know our join code; not trusting it.");
                return;
            }
            _accepted = true;
            _connected(LiteNetPeer.Of(peer), peer.Address.ToString());
        }
    }

    void Fail(NetPeer peer, string statusKey, string why)
    {
        RelayLogger.Error($"[NET] {why}");
        _localFailure = statusKey;
        peer.Disconnect();
    }

    void Reject(NetPeer peer, RejectReason reason)
    {
        RelayLogger.Error($"[NET] Rejected {peer.Address}: {Describe(reason)}.");
        _pending[peer].Closed = true;
        peer.Disconnect([(byte)reason]);
    }

    static string SenderOf(NetPeer peer) => SenderOf(peer.Address);

    /// <summary>
    /// The guard's key for an address. An IPv6 network is a whole /64 to one subscriber, who can send from any address in it,
    /// so the key is the /64 (one address would be no limit at all); an IPv4-mapped address is the plain IPv4 one.
    /// </summary>
    public static string SenderOf(IPAddress address)
    {
        if (address.IsIPv4MappedToIPv6)
            address = address.MapToIPv4();
        if (address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetworkV6)
        {
            var bytes = address.GetAddressBytes();
            Array.Clear(bytes, 8, 8);
            address = new IPAddress(bytes);
        }
        return "udp:" + address;
    }

    /// <summary>Called from the host's poll loop: ends connections that have been holding a slot without proving the code.</summary>
    public void Tick()
    {
        if (_pending.Count == 0)
            return;
        var now = _now();
        foreach (var (peer, pending) in _pending.ToList())
            if (!pending.Closed && now - pending.Since > HandshakeMs)
            {
                RelayLogger.Error($"[NET] {peer.Address} did not prove the join code in time; disconnecting.");
                pending.Closed = true;
                peer.Disconnect();
            }
    }

    public void OnNetworkError(IPEndPoint endPoint, System.Net.Sockets.SocketError socketError) =>
        _networkError(endPoint, socketError);
    public void OnNetworkReceiveUnconnected(IPEndPoint remoteEndPoint, NetPacketReader reader,
        UnconnectedMessageType messageType) => reader.Recycle();
    public void OnNetworkLatencyUpdate(NetPeer peer, int latency)
    {
    }

    public void OnConnectionRequest(ConnectionRequest request)
    {
        string? version = null;
        try
        {
            version = request.Data.GetString();
        }
        catch { } // malformed request: treated as another version
        var (accept, reason) = Screen(SenderOf(request.RemoteEndPoint.Address), version, _hasRoom());
        if (accept)
        {
            request.Accept();
            return;
        }
        if (reason is { } why)
            RelayLogger.Error($"[NET] Rejected {request.RemoteEndPoint}: {Describe(why)}.");
        // A reason goes out as one byte. A drop sends nothing: RejectForce only makes the library forget the request, so a retry is screened again.
        // Reject([]) would reach the joiner as an empty rejection and count as wrong_code, so a flood could end the joiner for good.
        request.RejectForce(reason is { } code ? [(byte)code] : []);
    }

    static string Describe(RejectReason reason) => reason switch
    {
        RejectReason.SessionFull => "session is full",
        RejectReason.VersionMismatch => "another co-op version",
        _ => "wrong join code",
    };

    /// <summary>
    /// Whether a connection request is accepted, else why not. Over the rate, locked out or too many connections still
    /// proving the code: no reason, and no answer on the wire (the joiner runs into its timeout and reads "unreachable";
    /// nothing is logged for a flood, and a guesser learns nothing from it).
    /// </summary>
    public (bool Accept, RejectReason? Reason) Screen(string sender, string? version, bool hasRoom)
    {
        if (_guard.Begin(sender) != GuardVerdict.Allow)
            return (false, null);
        // The other kind of link (an update-only joiner at a game host, a game joiner at the update door) is dropped
        // without a word, like a closed port: no slot, no "another co-op version" on her screen.
        if (version != _version)
            return (false, version is RelayProtocol.UdpVersion or RelayProtocol.UpdateVersion ? null : RejectReason.VersionMismatch);
        if (!hasRoom)
            return (false, RejectReason.SessionFull);
        // One address cannot hold more than a couple of slots for the whole handshake time, or a trickle of requests would shut the door.
        return (_pending.Count < MaxPending && _pending.Values.Count(p => p.Sender == sender) < MaxPendingPerSender, null);
    }

    /// <summary>
    /// Fixed key the joiner reports as mp_status.json "detail" (the mod shows it as a sentence), or null when
    /// trying again is all it takes. A rejection without a reason byte comes from a wrong code.
    /// </summary>
    public static string? StatusKeyFor(DisconnectReason reason, byte? rejectCode) => (reason, rejectCode) switch
    {
        (_, (byte)RejectReason.SessionFull) => "session_full",
        (_, (byte)RejectReason.WrongCode) => "wrong_code",
        (_, (byte)RejectReason.VersionMismatch) => "version_mismatch",
        (DisconnectReason.ConnectionRejected, _) => "wrong_code",
        (DisconnectReason.ConnectionFailed or DisconnectReason.Timeout or DisconnectReason.HostUnreachable
            or DisconnectReason.NetworkUnreachable or DisconnectReason.UnknownHost, _) => "unreachable",
        _ => null,
    };

    public static string? StatusKeyFor(DisconnectInfo info) =>
        StatusKeyFor(info.Reason, info.AdditionalData is { } data && data.TryGetByte(out var code) ? code : null);
}
