using MomiMpRelay.Crash;
using System.Threading.Channels;
using LiteNetLib;
using MomiMpRelay.Models;

namespace MomiMpRelay.Networking;

sealed class ClientSession : IDisposable
{
    public readonly NetPeer Peer;
    public volatile string? PlayerId;

    public readonly Channel<IRelayMessage> Outbox = Channel.CreateBounded<IRelayMessage>(
        new BoundedChannelOptions(2) { FullMode = BoundedChannelFullMode.DropOldest });

    public readonly Channel<RelayPacket> Inbox = Channel.CreateBounded<RelayPacket>(
        new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
    public readonly SemaphoreSlim WriteLock = new(1, 1);
    public bool MismatchLogged;
    public readonly IntervalGate CrashGate = CrashIntake.NewSessionGate();
    // Never disposed: work that outlives the session must still be able to read the token.
    readonly CancellationTokenSource _closed = new();

    /// <summary>Cancelled when the session ends; stops its snapshot job and its read loop.</summary>
    public CancellationToken Closed => _closed.Token;

    public ClientSession(NetPeer peer) => Peer = peer;

    public bool Push(IRelayMessage message) => Outbox.Writer.TryWrite(message);

    public void Dispose()
    {
        _closed.Cancel();
        Inbox.Writer.TryComplete();
        Outbox.Writer.TryComplete();
        WriteLock.Dispose();
    }
}
