using System.Collections.Concurrent;
using MomiMpRelay.Models;
using MomiMpRelay.Modes;
using MomiMpRelay.Networking;
using MomiMpRelay.Status;
using MomiMpRelay.Steam;

namespace MomiMpRelay.Tests;

public sealed class SteamTransportTests
{
    const string Key = "momi-mp/abc";
    static readonly ISet<uint> GameApps = new HashSet<uint> { SteamWire.GameAppId };

    sealed class Pair
    {
        public readonly FakeSteamNetwork Net = new();
        public readonly FakeSteamApi Host, Joiner;

        public Pair()
        {
            Host = Net.Add(1, "Host", SteamWire.GameAppId);
            Joiner = Net.Add(2, "Joiner", SteamWire.GameAppId);
            Net.Befriend(Host, Joiner);
        }
    }

    sealed class HostHarness : IAsyncDisposable
    {
        public readonly ConcurrentQueue<IRelayPeer> Connected = new();
        public readonly ConcurrentQueue<RelayPacket> Received = new();
        public readonly ConcurrentQueue<PeerClosed> Disconnected = new();
        public bool Room = true;
        readonly CancellationTokenSource _cts = new();
        readonly Task _run;

        public HostHarness(FakeSteamApi api, string key = Key, TimeSpan? idle = null, ulong? pinned = null)
        {
            var listener = new SteamHostListener(new SteamRuntime(() => api, () => true), pinned, idleTimeout: idle);
            _run = listener.RunAsync(new PeerEvents((p, _) => Connected.Enqueue(p), (_, pk) => Received.Enqueue(pk), (_, c) => Disconnected.Enqueue(c)),
                key, () => Room, _cts.Token);
        }

        public async ValueTask DisposeAsync()
        {
            await _cts.CancelAsync();
            await _run;
        }
    }

    static SteamClientTransport Client(FakeSteamApi api, string key = Key, TimeSpan? connect = null, TimeSpan? idle = null) =>
        new(new SteamRuntime(() => api, () => true), key, GameApps, connectTimeout: connect ?? TimeSpan.FromSeconds(5), idleTimeout: idle);

    static async Task<bool> WaitAsync(Func<bool> condition, int ms = 5000)
    {
        for (var waited = 0; waited < ms; waited += 10)
        {
            if (condition())
                return true;
            await Task.Delay(10);
        }
        return condition();
    }

    [Fact]
    public async Task JoinerConnectsAndPacketsFlowBothWays()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        await using var transport = Client(pair.Joiner);
        await using var link = transport.Open();

        var peer = await link.ConnectAsync(CancellationToken.None);
        Assert.True(peer.ThrottlesStates);
        Assert.True(await WaitAsync(() => !host.Connected.IsEmpty));

        peer.Send(RelayPacketCodec.EncodeJson(new SnapshotRequest()));
        Assert.True(await WaitAsync(() => !host.Received.IsEmpty));
        Assert.Equal(RelayPacketKind.Json, host.Received.First().Kind);

        host.Connected.First().Send(RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, 0, [1, 2, 3]));
        var chunk = await link.Incoming.ReadAsync(new CancellationTokenSource(5000).Token);
        Assert.Equal(RelayPacketKind.SnapshotChunk, chunk.Kind);
    }

    [Fact]
    public async Task WrongJoinCodeIsTurnedAwayWithItsReason()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        await using var transport = Client(pair.Joiner, "momi-mp/wrong");
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("wrong_code", link.Failure);
        Assert.Empty(host.Connected);
    }

    [Fact]
    public async Task FullSessionIsTurnedAwayWithItsReason()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host) { Room = false };
        await using var transport = Client(pair.Joiner);
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("session_full", link.Failure);
    }

    [Fact]
    public async Task NoFriendInTheGameMeansNoPartner()
    {
        var pair = new Pair();
        pair.Host.GameApp = 0;
        await using var transport = Client(pair.Joiner, connect: TimeSpan.FromMilliseconds(300));
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("steam_no_partner", link.Failure);
    }

    [Fact]
    public async Task SteamThatCannotStartIsReported()
    {
        var runtime = new SteamRuntime(() => throw new IOException("Steam is not running."), () => true, retryAfter: TimeSpan.FromMilliseconds(50));
        await using var transport = new SteamClientTransport(runtime, Key, GameApps, connectTimeout: TimeSpan.FromMilliseconds(300));
        await using var link = transport.Open();

        var ex = await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("steam_off", link.Failure);
        Assert.Contains("Steam is not running", ex.Message);
    }

    [Fact]
    public async Task StrangersAreNotAnswered()
    {
        var pair = new Pair();
        var stranger = pair.Net.Add(3, "Stranger", SteamWire.GameAppId);
        await using var host = new HostHarness(pair.Host);

        stranger.Send(1, SteamWire.HelloPacket(Key));
        await Task.Delay(300);
        var inbound = new List<SteamInbound>();
        stranger.Pump(inbound);

        Assert.Empty(host.Connected);
        Assert.Empty(inbound);
    }

    [Fact]
    public async Task OnlyThePinnedPartnerMayJoin()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host, pinned: 99);
        await using var transport = Client(pair.Joiner, connect: TimeSpan.FromMilliseconds(500));
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Empty(host.Connected);
    }

    [Fact]
    public async Task ByeEndsTheSessionOnTheHost()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        var transport = Client(pair.Joiner);
        var link = transport.Open();
        await link.ConnectAsync(CancellationToken.None);

        await link.DisposeAsync();
        await transport.DisposeAsync();

        Assert.True(await WaitAsync(() => !host.Disconnected.IsEmpty));
        Assert.Equal("partner left", host.Disconnected.First().Reason);
        Assert.True(pair.Joiner.Disposed);
    }

    [Fact]
    public async Task SilentPartnerTimesOut()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host, idle: TimeSpan.FromMilliseconds(300));

        pair.Joiner.Send(1, SteamWire.HelloPacket(Key));

        Assert.True(await WaitAsync(() => !host.Connected.IsEmpty));
        Assert.True(await WaitAsync(() => !host.Disconnected.IsEmpty));
        Assert.Equal("timeout", host.Disconnected.First().Reason);
    }

    [Fact]
    public async Task HelloAgainReplacesTheOldSession()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        pair.Joiner.Send(1, SteamWire.HelloPacket(Key));
        Assert.True(await WaitAsync(() => host.Connected.Count == 1));

        pair.Joiner.Send(1, SteamWire.HelloPacket(Key));

        Assert.True(await WaitAsync(() => host.Connected.Count == 2));
        Assert.Single(host.Disconnected);
    }

    [Fact]
    public async Task FullSteamBufferIsWaitedOutAndOversizeIsDropped()
    {
        var net = new FakeSteamNetwork();
        var sender = net.Add(1, "A");
        var receiver = net.Add(2, "B", capacity: 400 * 1024);
        net.Befriend(sender, receiver);
        var peer = new SteamPeer(sender, 2, "B", (_, _) => { }, () => Environment.TickCount64, TimeSpan.FromSeconds(10));
        var got = 0;
        using var cts = new CancellationTokenSource();
        var drain = Task.Run(async () =>
        {
            var inbound = new List<SteamInbound>();
            while (!cts.IsCancellationRequested)
            {
                inbound.Clear();
                receiver.Pump(inbound);
                got += inbound.Count;
                await Task.Delay(20);
            }
        });

        for (var i = 0; i < 3; i++)
            peer.Send(new byte[300 * 1024]);
        peer.Send(new byte[SteamWire.MaxMessageBytes + 1]);
        Assert.True(await WaitAsync(() => got == 3));
        await cts.CancelAsync();
        await drain;

        Assert.Equal(3, got);
        Assert.True(receiver.LimitHits > 0);
        Assert.False(peer.IsClosed);
    }

    [Fact]
    public async Task RelayHostAndClientExchangeStatesOverSteam()
    {
        var root = Directory.CreateTempSubdirectory("momi-steam").FullName;
        try
        {
            var hostDir = Directory.CreateDirectory(Path.Combine(root, "host")).FullName;
            var clientDir = Directory.CreateDirectory(Path.Combine(root, "client")).FullName;
            var pair = new Pair();
            int port;
            using (var probe = new System.Net.Sockets.UdpClient(0))
                port = ((System.Net.IPEndPoint)probe.Client.LocalEndPoint!).Port;
            var host = new RelayHost(port, hostDir, Path.Combine(hostDir, "out.json"), Path.Combine(hostDir, "remote.json"),
                new StatusReporter(hostDir), "abc", new SteamHostListener(new SteamRuntime(() => pair.Host, () => true)));
            var client = new RelayClient("steam", port, clientDir, Path.Combine(clientDir, "out.json"), Path.Combine(clientDir, "remote.json"),
                new StatusReporter(clientDir), "abc", Client(pair.Joiner));
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            var runs = Task.WhenAll(host.RunAsync(cts.Token), client.RunAsync(cts.Token));

            File.WriteAllText(Path.Combine(hostDir, "out.json"), "{\"player_id\":\"host-player\",\"tick\":1}");
            File.WriteAllText(Path.Combine(clientDir, "out.json"), "{\"player_id\":\"client-player\",\"tick\":1}");

            Assert.True(await WaitAsync(() => Contains(Path.Combine(hostDir, "remote.json"), "client-player"), 15000));
            Assert.True(await WaitAsync(() => Contains(Path.Combine(clientDir, "remote.json"), "host-player"), 15000));
            await cts.CancelAsync();
            await runs;
        }
        finally { Directory.Delete(root, true); }
    }

    static bool Contains(string path, string text)
    {
        try
        {
            return File.Exists(path) && File.ReadAllText(path).Contains(text, StringComparison.Ordinal);
        }
        catch (IOException) { return false; }
    }
}
