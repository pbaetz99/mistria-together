using MistriaTogether.Relay.Crash;
using System.Threading.Channels;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Networking;

sealed class ClientSession : IDisposable
{
    public readonly IRelayPeer Peer;
    public volatile string? PlayerId;

    public readonly Channel<IRelayMessage> Outbox = Channel.CreateBounded<IRelayMessage>(
        new BoundedChannelOptions(2) { FullMode = BoundedChannelFullMode.DropOldest });

    public readonly Channel<RelayPacket> Inbox = Channel.CreateBounded<RelayPacket>(
        new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
    public readonly SemaphoreSlim WriteLock = new(1, 1);
    /// <summary>The key her figure parts are filed under (Figure/FigureKey), set once with the first player id.</summary>
    public volatile string? PeerKey;
    public bool MismatchLogged;
    /// <summary>Our hello went out / the partner's was logged: once per session each.</summary>
    public bool HelloSent, HelloLogged;
    /// <summary>This session's side of the update exchange; null when the relay has no update support.</summary>
    public Update.UpdateTransfer? Update;
    public readonly IntervalGate CrashGate = CrashIntake.NewSessionGate();
    public readonly IntervalGate DiagGate = new(RelayLimits.DiagReceiveMinInterval);
    // Never disposed: work that outlives the session must still be able to read the token.
    readonly CancellationTokenSource _closed = new();

    /// <summary>Cancelled when the session ends; stops its snapshot job and its read loop.</summary>
    public CancellationToken Closed => _closed.Token;

    /// <summary>A state goes out only when it changed; a carrier that throttles (Steam) also waits at least 100 ms between two.</summary>
    public readonly StateSendGate Gate;

    public ClientSession(IRelayPeer peer)
    {
        Peer = peer;
        Gate = new StateSendGate(peer.ThrottlesStates ? TimeSpan.FromMilliseconds(100) : TimeSpan.Zero);
    }

    public bool Push(IRelayMessage message) => Outbox.Writer.TryWrite(message);

    public void Dispose()
    {
        _closed.Cancel();
        Inbox.Writer.TryComplete();
        Outbox.Writer.TryComplete();
        // WriteLock is not disposed: a sender may still be waiting on it, and Dispose does not wake it, which kept its read loop (and the player id) alive for good.
    }
}
