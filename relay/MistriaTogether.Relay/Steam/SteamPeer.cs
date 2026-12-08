using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Steam;

/// <summary>The partner as an <see cref="IRelayPeer"/> over Steam messages.</summary>
sealed class SteamPeer : IRelayPeer
{
    readonly ISteamApi _api;
    readonly Action<SteamPeer, string> _onClosed;
    readonly TimeSpan _sendStall;
    readonly string _name;
    readonly Func<long> _clock;
    int _closed;
    long _lastRx, _lastTx;

    public SteamPeer(ISteamApi api, ulong id, string name, Action<SteamPeer, string> onClosed, Func<long> clock, TimeSpan? sendStall = null)
    {
        _api = api;
        Id = id;
        _name = name;
        _onClosed = onClosed;
        _sendStall = sendStall ?? SteamWire.SendStall;
        _clock = clock;
        _lastRx = _lastTx = clock();
    }

    public ulong Id { get; }
    public string Address => $"steam:{_name}";
    public bool ThrottlesStates => true;
    public bool IsClosed => Volatile.Read(ref _closed) != 0;
    public bool IsConnected => !IsClosed;
    public long LastRx => Interlocked.Read(ref _lastRx);
    public long LastTx => Interlocked.Read(ref _lastTx);

    public void MarkRx() => Interlocked.Exchange(ref _lastRx, _clock());

    /// <summary>Packets over 512 KiB cannot go out in one Steam message; the receiver would not take them either.</summary>
    public void Send(byte[] packet)
    {
        if (IsClosed)
            return;
        if (packet.Length > SteamWire.MaxMessageBytes)
        {
            RelayLogger.Error($"[STEAM] Outgoing packet is {packet.Length} bytes (Steam limit {SteamWire.MaxMessageBytes}); dropped.");
            return;
        }
        // shortcut: waits on a thread-pool thread while Steam drains its 512 KiB send buffer (the ~2 MB snapshot goes out
        // faster than that); upgrade to a send queue if more than one joiner ever shares a host.
        var deadline = Environment.TickCount64 + (long)_sendStall.TotalMilliseconds;
        while (!IsClosed)
        {
            switch (Transmit(packet))
            {
                case SteamSendResult.Ok:
                    return;
                case SteamSendResult.Failed:
                    RelayLogger.Error($"[STEAM] Send to {_name} failed; packet dropped.");
                    return;
            }
            if (Environment.TickCount64 > deadline)
            {
                RelayLogger.Error($"[STEAM] Steam's send buffer to {_name} stayed full for {_sendStall.TotalSeconds:0}s; closing the link.");
                Disconnect();
                return;
            }
            Thread.Sleep(2);
        }
    }

    /// <summary>One attempt, no waiting: Hello, Accept, Reject, Ping, Bye.</summary>
    public SteamSendResult SendControl(byte[] packet) => Transmit(packet);

    SteamSendResult Transmit(byte[] packet)
    {
        var result = _api.Send(Id, packet);
        if (result == SteamSendResult.Ok)
            Interlocked.Exchange(ref _lastTx, _clock());
        return result;
    }

    public void Disconnect(RejectReason? reason = null)
    {
        if (Interlocked.Exchange(ref _closed, 1) != 0)
            return;
        try
        {
            _api.Send(Id, reason is { } why ? SteamWire.RejectPacket(why) : SteamWire.Control(SteamWire.Bye));
        }
        catch (Exception) { } // a goodbye that cannot go out (Steam already gone) changes nothing
        _onClosed(this, reason is null ? "closed locally" : $"turned away ({reason})");
    }

    /// <summary>The partner is gone (Bye, silence): no goodbye to send.</summary>
    public void MarkGone(string why)
    {
        if (Interlocked.Exchange(ref _closed, 1) == 0)
            _onClosed(this, why);
    }
}
