using System.Threading.Channels;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

/// <summary>RelayClient driven over a hand-held link: what the host sends is written straight into the channel.</summary>
public sealed class ClientLoopTests
{
    sealed class FakePeer : IRelayPeer
    {
        public string Address => "fake-host";
        public bool IsConnected => true;
        public void Send(byte[] packet) { }
        public void Disconnect(RejectReason? reason = null) { }
    }

    sealed class FakeTransport : IClientTransport, IClientLink
    {
        public readonly Channel<RelayPacket> FromHost = Channel.CreateUnbounded<RelayPacket>();
        public int Opened;
        public Exception? ConnectFails;

        public IClientLink Open() { Opened++; return this; }
        public ChannelReader<RelayPacket> Incoming => FromHost.Reader;
        public string? Failure => null;
        public Task<IRelayPeer> ConnectAsync(CancellationToken ct) =>
            ConnectFails is { } ex ? Task.FromException<IRelayPeer>(ex) : Task.FromResult<IRelayPeer>(new FakePeer());
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }

    static async Task<bool> WaitAsync(Func<bool> condition, int ms = 5000)
    {
        for (var waited = 0; waited < ms; waited += 20)
        {
            if (condition())
                return true;
            await Task.Delay(20);
        }
        return false;
    }

    static RelayPacket Json(IRelayMessage message)
    {
        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeJson(message), out var packet));
        return packet;
    }

    /// <summary>A socket error has no fixed status key; the game showed "Looking for the farm..." for good instead of an error.</summary>
    [Fact]
    public async Task AConnectErrorWithoutAKeyIsReportedAsUnreachable()
    {
        var dir = Directory.CreateTempSubdirectory("momi-client").FullName;
        try
        {
            var reporter = new StatusReporter(dir);
            var transport = new FakeTransport { ConnectFails = new IOException("no route") };
            var client = new RelayClient("fake", 1, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), reporter, "abc", transport);
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var run = client.RunAsync(cts.Token);

            Assert.True(await WaitAsync(() => transport.Opened >= 1));
            await Task.Delay(100);
            await reporter.WriteOnceAsync(CancellationToken.None);
            var status = System.Text.Json.Nodes.JsonNode.Parse(await File.ReadAllTextAsync(Path.Combine(dir, "mp_status.json")))!;
            await cts.CancelAsync();
            await run;

            Assert.Equal("error", status["state"]!.GetValue<string>());
            Assert.Equal("unreachable", status["detail"]!.GetValue<string>());
        }
        finally { Directory.Delete(dir, true); }
    }

    /// <summary>The snapshot comes as ~2300 chunks in a burst; a full inbox dropped the link, which asked for the snapshot again.</summary>
    [Fact]
    public async Task AFullInboxWaitsForTheReaderAndOnlyAStuckOneFails()
    {
        var inbox = Channel.CreateBounded<RelayPacket>(new BoundedChannelOptions(1) { FullMode = BoundedChannelFullMode.Wait });
        var packet = new RelayPacket(RelayPacketKind.Json, [1]);

        Assert.True(RelayInbox.Offer(inbox.Writer, packet, TimeSpan.FromMilliseconds(50), CancellationToken.None));
        var drain = Task.Run(async () => { await Task.Delay(50); return await inbox.Reader.ReadAsync(); });
        Assert.True(RelayInbox.Offer(inbox.Writer, packet, TimeSpan.FromSeconds(5), CancellationToken.None));
        await drain;
        Assert.False(RelayInbox.Offer(inbox.Writer, packet, TimeSpan.FromMilliseconds(50), CancellationToken.None));

        inbox.Writer.TryComplete();
        Assert.True(RelayInbox.Offer(inbox.Writer, packet, TimeSpan.FromMilliseconds(50), CancellationToken.None));
    }

    [Fact]
    public async Task APacketThatFailsIsLoggedAndTheLinkStaysUp()
    {
        var dir = Directory.CreateTempSubdirectory("momi-client").FullName;
        try
        {
            // A folder where the snapshot's .part file should go: the snap_begin throws when it opens the file.
            Directory.CreateDirectory(Path.Combine(dir, "world_snapshot.json.part"));
            var remote = Path.Combine(dir, "remote.json");
            var transport = new FakeTransport();
            var client = new RelayClient("fake", 1, dir, Path.Combine(dir, "out.json"), remote, new StatusReporter(dir), "abc", transport);
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var run = client.RunAsync(cts.Token);

            await transport.FromHost.Writer.WriteAsync(Json(new SnapshotBegin("world_snapshot.json", 1, 3)));
            await transport.FromHost.Writer.WriteAsync(Json(new RelayStateUpdate("{\"players\":[{\"player_id\":\"h\"}]}")));

            Assert.True(await WaitAsync(() => File.Exists(remote) && File.ReadAllText(remote).Contains("\"h\"")));
            Assert.Equal(1, transport.Opened);
            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }
}
