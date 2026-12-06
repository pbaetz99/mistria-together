using System.Threading.Channels;
using MomiMpRelay.Models;
using MomiMpRelay.Modes;
using MomiMpRelay.Networking;
using MomiMpRelay.Status;

namespace MomiMpRelay.Tests;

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

        public IClientLink Open() { Opened++; return this; }
        public ChannelReader<RelayPacket> Incoming => FromHost.Reader;
        public string? Failure => null;
        public Task<IRelayPeer> ConnectAsync(CancellationToken ct) => Task.FromResult<IRelayPeer>(new FakePeer());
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
