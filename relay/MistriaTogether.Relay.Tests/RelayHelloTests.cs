using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading.Channels;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>The hello each relay sends after signing in, and updates that run before the game binds a player.</summary>
[Collection("Console")] // one test reads the console
public sealed class RelayHelloTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    static async Task<bool> WaitAsync(Func<bool> condition, int seconds)
    {
        var until = DateTime.UtcNow.AddSeconds(seconds);
        while (DateTime.UtcNow < until)
        {
            if (condition())
                return true;
            await Task.Delay(50);
        }
        return condition();
    }

    static int FreeUdpPort()
    {
        using var probe = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        return ((IPEndPoint)probe.Client.LocalEndPoint!).Port;
    }

    static RelayPacket Packet(byte[] encoded)
    {
        Assert.True(RelayPacketCodec.TryDecode(encoded, out var packet));
        return packet;
    }

    static RelayPacket Json(IRelayMessage message) => Packet(RelayPacketCodec.EncodeJson(message));

    static IRelayMessage? Parse(byte[] encoded) =>
        RelayPacketCodec.TryDecode(encoded, out var p) && p.Kind == RelayPacketKind.Json ? RelayMessageParser.Parse(Encoding.UTF8.GetString(p.Data)) : null;

    [Fact]
    public void AHelloSurvivesTheWireAndABadOneIsDropped()
    {
        var hello = new RelayHello("5.2.0-beta4.3.1", "5.2.0-beta4.3.1", 5, "Windows", "joiner");
        Assert.Equal(hello, Parse(RelayPacketCodec.EncodeJson(hello)));
        Assert.Null(RelayMessageParser.Parse("{\"mp_msg\":\"hello\",\"mod\":\"" + new string('x', 65) + "\",\"relay\":\"\",\"seq\":1,\"os\":\"Linux\",\"role\":\"host\"}"));
        Assert.Null(RelayMessageParser.Parse("{\"mp_msg\":\"hello\",\"mod\":\"a\",\"relay\":\"\",\"seq\":-1,\"os\":\"Linux\",\"role\":\"host\"}"));
        // What a relay without "hello" does with it: an unknown mp_msg parses to nothing and is dropped without a word.
        Assert.Null(RelayMessageParser.Parse("{\"mp_msg\":\"hello_from_the_future\",\"mod\":\"a\"}"));
    }

    [Fact]
    public void TheLogSaysVersionsAMismatchAndWhatAnUpdateChanged()
    {
        var info = new List<string>();
        var warn = new List<string>();
        var before = new RelayHello("5.2.0-beta4.3", "", 4, "Linux", "joiner");
        var now = new RelayHello("5.2.0-beta4.3.1", "5.2.0-beta4.3.1", 5, "Linux", "joiner");

        PartnerHello.Report("[HOST]", now, "5.2.0-beta4.3.1", null, info.Add, warn.Add);
        Assert.Equal(["[HOST] Partner: mod 5.2.0-beta4.3.1, relay seq 5 (5.2.0-beta4.3.1), Linux, joiner"], info);
        Assert.Empty(warn);

        info.Clear();
        PartnerHello.Report("[HOST]", before, "5.2.0-beta4.3.1", null, info.Add, warn.Add);
        Assert.Equal(["[HOST] MOD VERSIONS DIFFER: the partner runs mod 5.2.0-beta4.3, this PC runs 5.2.0-beta4.3.1."], warn);

        info.Clear();
        PartnerHello.Report("[HOST]", now, "5.2.0-beta4.3.1", before, info.Add, _ => { });
        Assert.Contains("[HOST] Partner now has seq 5 / version 5.2.0-beta4.3.1 (was seq 4 / 5.2.0-beta4.3).", info);
    }

    sealed class RecordingPeer : IRelayPeer
    {
        public readonly ConcurrentQueue<byte[]> Sent = new();
        public string Address => "fake-host";
        public bool IsConnected => true;
        public void Send(byte[] packet) => Sent.Enqueue(packet);
        public void Disconnect(RejectReason? reason = null) { }
    }

    sealed class FakeTransport : IClientTransport, IClientLink
    {
        public readonly Channel<RelayPacket> FromHost = Channel.CreateUnbounded<RelayPacket>();
        public readonly RecordingPeer Peer = new();
        public int Opened;
        public IClientLink Open() { Opened++; return this; }
        public ChannelReader<RelayPacket> Incoming => FromHost.Reader;
        public string? Failure => null;
        public Task<IRelayPeer> ConnectAsync(CancellationToken ct) => Task.FromResult<IRelayPeer>(Peer);
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }

    [Fact]
    public async Task TheJoinerSaysHelloOnceWithItsFirstState()
    {
        var dir = _f.Dir("joiner");
        var store = new UpdateStore(dir);
        store.SetInstalled(new InstalledUpdate(5, "5.2.0-beta4.3.1", new string('a', 64)));
        var outPath = Path.Combine(dir, "out.json");
        await File.WriteAllTextAsync(outPath, "{\"player_id\":\"p\",\"mver\":\"5.2.0-beta4.3.1\",\"tick\":1}");
        var transport = new FakeTransport();
        var client = new RelayClient("fake", 1, dir, outPath, Path.Combine(dir, "remote.json"), new StatusReporter(dir), "hello-test-code", transport,
            update: new UpdateKit(store, new OfferSource(store, _f.PublicKey), _f.PublicKey));
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        var run = client.RunAsync(cts.Token);

        Assert.True(await WaitAsync(() => transport.Peer.Sent.Any(p => Parse(p) is RelayHello), 5));
        await File.WriteAllTextAsync(outPath, "{\"player_id\":\"p\",\"mver\":\"5.2.0-beta4.3.1\",\"tick\":2}");
        Assert.True(await WaitAsync(() => transport.Peer.Sent.Count(p => Parse(p) is PlayerState) >= 2, 5));
        await cts.CancelAsync();
        await run;

        var hello = Assert.Single(transport.Peer.Sent.Select(Parse).OfType<RelayHello>());
        Assert.Equal(new RelayHello("5.2.0-beta4.3.1", "5.2.0-beta4.3.1", 5, OperatingSystem.IsWindows() ? "Windows" : "Linux", "joiner"), hello);
        Assert.Equal(1, transport.Opened); // the link stayed up
    }

    /// <summary>Neither side has a state (host at the title, joiner waiting for the world): the update still comes, but waits for a world copy.</summary>
    [Fact(Timeout = 30000)]
    public async Task AnUnboundJoinerFetchesTheUpdateButNotDuringAWorldCopy()
    {
        var dir = _f.Dir("unbound");
        var clock = new FakeClock();
        var kit = UpdateKit.For(dir, _f.PublicKey, clock.Read);
        var bundle = _f.QuickBundle(5, "5.0.0", 5000);
        var size = new FileInfo(bundle).Length;
        var transport = new FakeTransport();
        var client = new RelayClient("fake", 1, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), new StatusReporter(dir),
            "hello-test-code", transport, update: kit);
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(25));
        var run = client.RunAsync(cts.Token);
        bool Asked() => transport.Peer.Sent.Any(p => Parse(p) is UpdateGet);
        try
        {
            Assert.True(await WaitAsync(() => transport.Opened == 1, 5));
            await transport.FromHost.Writer.WriteAsync(Json(new SnapshotBegin("world_snapshot.json", 1, 1)));
            await transport.FromHost.Writer.WriteAsync(Json(new UpdateOffer(UpdateBundle.HashFile(bundle), 5, "5.0.0", size, UpdateOffer.ChunksFor(size))));
            clock.Advance(TimeSpan.FromSeconds(30));
            Assert.False(await WaitAsync(Asked, 2), "asked for update pieces during a world copy");

            await transport.FromHost.Writer.WriteAsync(Packet(RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, 0, [1])));
            await transport.FromHost.Writer.WriteAsync(Json(new SnapshotEnd("world_snapshot.json")));
            await transport.FromHost.Writer.WriteAsync(Json(new SnapshotDone()));
            Assert.True(await WaitAsync(Asked, 5), "no update request although the joiner is signed in");
            Assert.DoesNotContain(transport.Peer.Sent, p => Parse(p) is PlayerState); // never bound
        }
        finally
        {
            await cts.CancelAsync();
            await run;
        }
    }

    /// <summary>A real host and joiner over UDP: each logs the other's hello; the host's game sits at the title (no out.json, no world).</summary>
    [Fact(Timeout = 60000)]
    public async Task BothSidesLogTheHelloAndAHostAtTheTitleStillHandsOutItsUpdate()
    {
        var hostDir = _f.Dir("host");
        var clientDir = _f.Dir("client");
        var start = DateTime.UtcNow;
        DateTime Fast() => start + (DateTime.UtcNow - start) * 20;
        var hostKit = UpdateKit.For(hostDir, _f.PublicKey, Fast);
        var clientKit = UpdateKit.For(clientDir, _f.PublicKey, Fast);
        var bundle = _f.QuickBundle(5, "5.0.0", 60_000);
        Directory.CreateDirectory(Path.GetDirectoryName(hostKit.Store.OfferFile)!);
        File.Copy(bundle, hostKit.Store.OfferFile);
        var port = FreeUdpPort();
        var sink = new StringWriter();
        var (oldOut, oldErr) = (Console.Out, Console.Error);
        Console.SetOut(TextWriter.Synchronized(sink));
        Console.SetError(TextWriter.Synchronized(sink));
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(50));
        var host = new RelayHost(port, hostDir, Path.Combine(hostDir, "out.json"), Path.Combine(hostDir, "remote.json"), new StatusReporter(hostDir),
            joinCode: "udp-hello-test-code", update: hostKit);
        var client = new RelayClient("127.0.0.1", port, clientDir, Path.Combine(clientDir, "out.json"), Path.Combine(clientDir, "remote.json"),
            new StatusReporter(clientDir), joinCode: "udp-hello-test-code", update: clientKit);
        var hostTask = Task.Run(() => host.RunAsync(cts.Token));
        var clientTask = Task.Run(() => client.RunAsync(cts.Token));
        string Log() => sink.ToString();
        try
        {
            // Host at the title: no out.json, and the world request is never answered. The joiner is signed in, nothing more.
            Assert.True(await WaitAsync(() => clientKit.Store.Staged is not null, 40), "the bundle was not staged");
            Assert.Equal(5, clientKit.Store.Staged!.Seq);
            Assert.Contains("[UPDATE] partner has fetched 100 % of seq 5 (5.0.0)", Log());

            // Now both games run: the joiner's state binds her, and each relay says hello.
            await File.WriteAllTextAsync(Path.Combine(hostDir, "out.json"), "{\"player_id\":\"host-player\",\"mver\":\"5.2.0-b\",\"tick\":1}");
            await File.WriteAllTextAsync(Path.Combine(clientDir, "out.json"), "{\"player_id\":\"client-player\",\"mver\":\"5.2.0-a\",\"tick\":1}");
            Assert.True(await WaitAsync(() => Log().Contains("[HOST] Partner: mod 5.2.0-a") && Log().Contains("[CLIENT] Partner: mod 5.2.0-b"), 15), Log());
            Assert.Contains("[HOST] MOD VERSIONS DIFFER: the partner runs mod 5.2.0-a, this PC runs 5.2.0-b.", Log());
            Assert.Contains(", host", Log());
            Assert.Contains(", joiner", Log());
            Assert.DoesNotContain("host-player", Log().Split('\n').Where(l => l.Contains("Partner")).Aggregate("", (a, l) => a + l));
            Assert.DoesNotContain("[CLIENT] Reconnecting", Log());
        }
        finally
        {
            await cts.CancelAsync();
            await Task.WhenAny(Task.WhenAll(hostTask, clientTask), Task.Delay(5000));
            Console.SetOut(oldOut);
            Console.SetError(oldErr);
        }
    }
}
