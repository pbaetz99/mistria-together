using System.Threading.Channels;
using LiteNetLib;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Networking;

/// <summary>One remote player as the relay sees it: reliable, ordered packets, whatever carries them (UDP or Steam).</summary>
public interface IRelayPeer
{
    string Address { get; }

    /// <summary>True when the carrier wants player states only on change and at most 10 per second (Steam).</summary>
    bool ThrottlesStates => false;

    /// <summary>False once the link is gone; a crash report is only sent over a live link.</summary>
    bool IsConnected { get; }

    void Send(byte[] packet);

    /// <summary>Ends the link; with a reason the other side is told why (see <see cref="RejectReason"/>).</summary>
    void Disconnect(RejectReason? reason = null);
}

/// <summary>Why a peer went away: text for the log, and the fixed status key the joiner shows (or null).</summary>
public readonly record struct PeerClosed(string Reason, string? StatusKey);

/// <summary>Status: a fixed key the listener wants shown while it waits (e.g. steam_off), null once the trouble is over.</summary>
public sealed record PeerEvents(
    Action<IRelayPeer, string> Connected,
    Action<IRelayPeer, RelayPacket> Received,
    Action<IRelayPeer, PeerClosed> Disconnected,
    Action<string?>? Status = null,
    HandshakeGuard? Guard = null);

/// <summary>An extra way for a joiner to reach the host, next to UDP. Runs until cancelled, then lets go of its resources.</summary>
public interface IPeerListener
{
    Task RunAsync(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct);
}

/// <summary>One connection attempt of a joiner, and what arrives on it.</summary>
public interface IClientLink : IAsyncDisposable
{
    ChannelReader<RelayPacket> Incoming { get; }

    /// <summary>Fixed status key of the last problem (<see cref="RelayListener.StatusKeyFor(DisconnectReason, byte?)"/>), or null.</summary>
    string? Failure { get; }

    /// <summary>True when trying again cannot help (every host we may ask said the code is wrong, a few times over); <see cref="Failure"/> says why.</summary>
    bool Final => false;

    /// <summary>Throws when the host cannot be reached or turns us away; sets <see cref="Failure"/> first.</summary>
    Task<IRelayPeer> ConnectAsync(CancellationToken ct);
}

public interface IClientTransport : IAsyncDisposable
{
    IClientLink Open();
}

/// <summary>The LiteNetLib peer behind the seam. One wrapper per NetPeer, kept in NetPeer.Tag, so references compare.</summary>
sealed class LiteNetPeer(NetPeer peer) : IRelayPeer
{
    public static IRelayPeer Of(NetPeer peer) => (IRelayPeer)(peer.Tag ??= new LiteNetPeer(peer));

    public string Address => peer.Address.ToString();

    public bool IsConnected => peer.ConnectionState == ConnectionState.Connected;

    public void Send(byte[] packet)
    {
        peer.Send(packet, DeliveryMethod.ReliableOrdered);
        // Hand the packet to the socket now instead of at the next 15 ms library tick (asynchronous, cheap).
        peer.NetManager.TriggerUpdate();
    }

    public void Disconnect(RejectReason? reason = null)
    {
        if (reason is { } why)
            peer.Disconnect([(byte)why]);
        else
            peer.Disconnect();
    }
}
