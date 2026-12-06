using System.Threading.Channels;
using LiteNetLib;
using MomiMpRelay.Logging;
using MomiMpRelay.Models;

namespace MomiMpRelay.Networking;

/// <summary>The UDP way to a host: today's behaviour, moved out of RelayClient unchanged.</summary>
sealed class LiteNetClientTransport(string host, int port, string key) : IClientTransport
{
    public IClientLink Open() => new LiteNetClientLink(host, port, key);
    public ValueTask DisposeAsync() => ValueTask.CompletedTask;
}

sealed class LiteNetClientLink : IClientLink
{
    readonly string _host, _key;
    readonly int _port;
    readonly Channel<RelayPacket> _incoming = Channel.CreateBounded<RelayPacket>(new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
    readonly TaskCompletionSource<IRelayPeer> _connected = new(TaskCreationOptions.RunContinuationsAsynchronously);
    readonly NetManager _net;
    readonly CancellationTokenSource _pollCts = new();
    Task? _poll;
    volatile string? _failure;

    public LiteNetClientLink(string host, int port, string key)
    {
        (_host, _port, _key) = (host, port, key);
        _net = new NetManager(new RelayListener(key,
            (peer, _) => _connected.TrySetResult(peer),
            (peer, packet) =>
            {
                if (!RelayInbox.Offer(_incoming.Writer, packet, RelayInbox.Stall, _pollCts.Token))
                {
                    RelayLogger.Error($"[CLIENT] Inbox stuck for {peer.Address}; letting go of the host.");
                    peer.Disconnect();
                }
            },
            (peer, closed) =>
            {
                _failure = closed.StatusKey;
                _incoming.Writer.TryComplete();
                _connected.TrySetException(new IOException($"Connection to {peer.Address} was closed: {closed.Reason}."));
            }))
        {
            // Packets go to the channel (thread-safe) from the receive thread instead of waiting for the next 10 ms poll.
            // Connect and disconnect stay on PollEvents, so their order against data is unchanged on that side.
            UnsyncedReceiveEvent = true,
        };
    }

    public ChannelReader<RelayPacket> Incoming => _incoming.Reader;
    public string? Failure => _failure;

    public async Task<IRelayPeer> ConnectAsync(CancellationToken ct)
    {
        _net.Start();
        RelayLogger.Info($"[CLIENT] Connecting to {_host}:{_port}…");
        _net.Connect(_host, _port, _key);
        _poll = Task.Run(async () =>
        {
            while (!_pollCts.IsCancellationRequested)
            {
                _net.PollEvents();
                try
                {
                    await Task.Delay(10, _pollCts.Token);
                }
                catch (OperationCanceledException) { }
            }
        }, _pollCts.Token);
        return await _connected.Task.WaitAsync(TimeSpan.FromSeconds(10), ct);
    }

    public async ValueTask DisposeAsync()
    {
        await _pollCts.CancelAsync();
        _net.Stop();
        if (_poll is not null)
            try
            {
                await _poll;
            }
            catch (OperationCanceledException) { }
    }
}
