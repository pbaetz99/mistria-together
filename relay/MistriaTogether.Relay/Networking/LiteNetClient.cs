using System.Threading.Channels;
using LiteNetLib;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Networking;

/// <summary>The UDP way to a host. Remembers across attempts how often the host said the code is wrong.</summary>
sealed class LiteNetClientTransport(string host, int port, string key, string version = RelayProtocol.UdpVersion) : IClientTransport
{
    readonly WrongCodeTally _wrong = new();

    public IClientLink Open() => new LiteNetClientLink(host, port, key, _wrong, version);
    public ValueTask DisposeAsync() => ValueTask.CompletedTask;
}

sealed class LiteNetClientLink : IClientLink
{
    readonly string _host, _key, _version;
    readonly int _port;
    readonly Channel<RelayPacket> _incoming = Channel.CreateBounded<RelayPacket>(new BoundedChannelOptions(256) { FullMode = BoundedChannelFullMode.Wait });
    readonly TaskCompletionSource<IRelayPeer> _connected = new(TaskCreationOptions.RunContinuationsAsynchronously);
    readonly NetManager _net;
    readonly WrongCodeTally _tally;
    readonly CancellationTokenSource _pollCts = new();
    Task? _poll;
    volatile string? _failure;

    public LiteNetClientLink(string host, int port, string key, WrongCodeTally? tally = null, string version = RelayProtocol.UdpVersion)
    {
        (_host, _port, _key, _version) = (host, port, key, version);
        _tally = tally ?? new WrongCodeTally();
        _net = new NetManager(new RelayListener(key,
            (peer, _) =>
            {
                _tally.Clear(0);
                _connected.TrySetResult(peer);
            },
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
                if (_failure == "wrong_code")
                    _tally.Record(0);
                _incoming.Writer.TryComplete();
                _connected.TrySetException(new IOException($"Connection to {peer.Address} was closed: {closed.Reason}."));
            },
            joiner: true))
        {
            // Packets go to the channel (thread-safe) from the receive thread instead of waiting for the next 10 ms poll.
            // Connect and disconnect stay on PollEvents, so their order against data is unchanged on that side.
            UnsyncedReceiveEvent = true,
        };
    }

    public ChannelReader<RelayPacket> Incoming => _incoming.Reader;
    public string? Failure => _failure;
    public bool Final => _tally.IsBlocked(0);

    public async Task<IRelayPeer> ConnectAsync(CancellationToken ct)
    {
        _net.Start();
        RelayLogger.Info($"[CLIENT] Connecting to {_host}:{_port}…");
        _net.Connect(_host, _port, _version); // the code itself is proved inside the session, never sent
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
