using System.Net;
using System.Net.Sockets;
using System.Text.Json.Nodes;
using System.Threading.Channels;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>The update door (role off): updates only, same code and handshake, never the game's traffic.</summary>
public sealed class UpdateDoorTests : IDisposable
{
    const string Code = "door-test-code-1234";
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    static int FreeUdpPort()
    {
        using var probe = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        return ((IPEndPoint)probe.Client.LocalEndPoint!).Port;
    }

    static Func<DateTime> Fast()
    {
        var start = DateTime.UtcNow;
        return () => start + (DateTime.UtcNow - start) * 20;
    }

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

    static RelayPacket Decode(byte[] bytes)
    {
        Assert.True(RelayPacketCodec.TryDecode(bytes, out var packet));
        return packet;
    }

    [Fact(Timeout = 60000)]
    public async Task TwoDoorsPassABundleWithoutAnyGameFiles()
    {
        var hostDir = _f.Dir("host");
        var joinDir = _f.Dir("join");
        var clock = Fast();
        var hostKit = UpdateKit.For(hostDir, _f.PublicKey, clock);
        var joinKit = UpdateKit.For(joinDir, _f.PublicKey, clock);
        var bundle = _f.QuickBundle(7, "7.0.0", 60_000);
        Directory.CreateDirectory(Path.GetDirectoryName(hostKit.Store.OfferFile)!);
        File.Copy(bundle, hostKit.Store.OfferFile);
        var port = FreeUdpPort();
        UpdateDoor.Remember(hostKit.Store, new LastSession("host", "", port, Code));
        UpdateDoor.Remember(joinKit.Store, new LastSession("join", "127.0.0.1", port, Code));
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(50));
        var host = Task.Run(() => new UpdateDoor(hostKit).RunAsync(cts.Token));
        var join = Task.Run(() => new UpdateDoor(joinKit).RunAsync(cts.Token));
        try
        {
            Assert.True(await WaitAsync(() => joinKit.Store.Staged is not null, 40), "the bundle was not staged");
            Assert.Equal(7, joinKit.Store.Staged!.Seq);
            Assert.Equal(File.ReadAllBytes(bundle), File.ReadAllBytes(joinKit.Store.StagedBundle(joinKit.Store.Staged.Id)));
            // nothing of the game: no partner state, no world request, no status that says "connected"
            foreach (var dir in new[] { hostDir, joinDir })
                foreach (var name in new[] { "remote.json", "mp_snap_request", "mp_status.json", "world_snapshot.json" })
                    Assert.False(File.Exists(Path.Combine(dir, name)), $"{name} in {Path.GetFileName(dir)}");
        }
        finally
        {
            await cts.CancelAsync();
            await Task.WhenAll(host, join);
        }
        // closed: the port is free again for the game's host
        using var again = new UdpClient(new IPEndPoint(IPAddress.Any, port));
    }

    [Fact]
    public async Task OnlyUpdatePacketsAreActedOn()
    {
        var kit = UpdateKit.For(_f.Dir("door"), _f.PublicKey);
        Directory.CreateDirectory(Path.GetDirectoryName(kit.Store.OfferFile)!);
        File.Copy(_f.QuickBundle(3), kit.Store.OfferFile);
        var link = new QueueLink();
        var transfer = kit.NewTransfer(link, () => true);
        await transfer.TickAsync(default); // offers the bundle
        var offer = Assert.IsType<UpdateOffer>(RelayMessageParser.Parse(System.Text.Encoding.UTF8.GetString(Decode(Assert.Single(link.Sent)).Data)));
        link.Sent.Clear();

        var state = PlayerState.Parse("{\"player_id\":\"intruder\",\"tick\":1}")!;
        foreach (var bytes in new[]
                 {
                     RelayPacketCodec.EncodeJson(state), RelayPacketCodec.EncodeJson(new SnapshotRequest()),
                     RelayPacketCodec.EncodeCrashReport("err"u8, "log"u8), RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, 0, [1, 2, 3]),
                 })
            await UpdateDoor.HandleAsync(transfer, Decode(bytes), default);
        Assert.Empty(link.Sent);

        await UpdateDoor.HandleAsync(transfer, Decode(RelayPacketCodec.EncodeJson(new UpdateGet(offer.Id, 0, 2))), default);
        Assert.Equal(2, link.Sent.Count);
    }

    [Fact]
    public void TheGameAndTheDoorDropEachOthersRequestsWithoutAWord()
    {
        static RelayListener Listener(string version) => new("k", (_, _) => { }, (_, _) => { }, (_, _) => { }, version: version);
        var door = Listener(RelayProtocol.UpdateVersion);
        var game = Listener(RelayProtocol.UdpVersion);
        Assert.Equal((true, null), door.Screen("udp:1.1.1.1", RelayProtocol.UpdateVersion, true));
        Assert.Equal((false, null), door.Screen("udp:1.1.1.2", RelayProtocol.UdpVersion, true));
        Assert.Equal((false, null), game.Screen("udp:1.1.1.3", RelayProtocol.UpdateVersion, true));
        Assert.Equal((false, RejectReason.VersionMismatch), game.Screen("udp:1.1.1.4", "momi-mp-udp/1", true));
    }

    [Fact(Timeout = 60000)]
    public async Task AWrongCodeStopsTheDoorJoinerAfterThreeRefusals()
    {
        var hostKit = UpdateKit.For(_f.Dir("host"), _f.PublicKey);
        var joinKit = UpdateKit.For(_f.Dir("join"), _f.PublicKey);
        var port = FreeUdpPort();
        UpdateDoor.Remember(hostKit.Store, new LastSession("host", "", port, Code));
        UpdateDoor.Remember(joinKit.Store, new LastSession("join", "127.0.0.1", port, "another-code-5678"));
        var waits = new List<TimeSpan>();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(50));
        var host = Task.Run(() => new UpdateDoor(hostKit).RunAsync(cts.Token));
        // a little over a second between tries, so the host's rate limit does not turn a refusal into silence
        var joiner = new UpdateDoor(joinKit, delay: (wait, ct) => { lock (waits) waits.Add(wait); return Task.Delay(1100, ct); });
        var join = Task.Run(() => joiner.RunAsync(cts.Token));
        try
        {
            Assert.True(await WaitAsync(() => { lock (waits) return waits.Count == 2; }, 30));
            await Task.Delay(3000);
            lock (waits)
                Assert.Equal(2, waits.Count); // the third refusal was final: no fourth try
            Assert.False(join.IsCompleted); // it stays quiet until the role changes
        }
        finally { await cts.CancelAsync(); }
        Assert.Equal(1, await join);
        await host;
    }

    sealed class DeadLink : IClientLink
    {
        public ChannelReader<RelayPacket> Incoming => Channel.CreateUnbounded<RelayPacket>().Reader;
        public string? Failure => "unreachable";
        public Task<IRelayPeer> ConnectAsync(CancellationToken ct) => throw new TimeoutException();
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }

    sealed class DeadTransport : IClientTransport
    {
        public IClientLink Open() => new DeadLink();
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }

    [Fact]
    public async Task TheDoorJoinerBacksOffWhileTheHostIsAway()
    {
        var kit = UpdateKit.For(_f.Dir("join"), _f.PublicKey);
        UpdateDoor.Remember(kit.Store, new LastSession("join", "10.0.0.9", 7777, Code));
        var waits = new List<TimeSpan>();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        var door = new UpdateDoor(kit, (_, _, _) => new DeadTransport(), (wait, _) =>
        {
            waits.Add(wait);
            if (waits.Count == 7)
                cts.Cancel();
            return Task.CompletedTask;
        });
        Assert.Equal(0, await door.RunAsync(cts.Token));
        Assert.Equal(new[] { 2, 4, 8, 16, 32, 32, 32 }, waits.Select(w => (int)w.TotalMinutes));
    }

    [Theory]
    [InlineData("host", "", "")] // no code: no open port
    [InlineData("host", "", "farm1")] // a weak code would be guessed around the clock: no open port either
    [InlineData("join", "steam", Code)] // the Steam way needs the game
    [InlineData("join", "", Code)]
    public async Task NothingIsOpenedOrAskedWithoutCodeOrDirectWay(string mode, string where, string code)
    {
        var kit = UpdateKit.For(_f.Dir("door"), _f.PublicKey);
        var port = FreeUdpPort();
        UpdateDoor.Remember(kit.Store, new LastSession(mode, where, port, code));
        var asked = 0;
        var door = new UpdateDoor(kit, (_, _, _) => { asked++; return new DeadTransport(); });
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        Assert.Equal(0, await door.RunAsync(cts.Token));
        Assert.False(cts.IsCancellationRequested); // returned at once, nothing was listening
        Assert.Equal(0, asked);
        using var free = new UdpClient(new IPEndPoint(IPAddress.Any, port));
    }

    [Fact(Timeout = 20000)]
    public async Task ABusyPortIsTriedAgainUntilTheDoorOpens()
    {
        var kit = UpdateKit.For(_f.Dir("door"), _f.PublicKey);
        var port = FreeUdpPort();
        UpdateDoor.Remember(kit.Store, new LastSession("host", "", port, Code));
        var held = new UdpClient(new IPEndPoint(IPAddress.Any, port));
        var waits = 0;
        var door = new UpdateDoor(kit, delay: (_, ct) =>
        {
            if (Interlocked.Increment(ref waits) == 2)
                held.Dispose(); // the other program lets go after a while
            return Task.Delay(50, ct);
        });
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        var run = Task.Run(() => door.RunAsync(cts.Token));
        Assert.True(await WaitAsync(() =>
        {
            if (Volatile.Read(ref waits) < 2)
                return false;
            try { using var probe = new UdpClient(new IPEndPoint(IPAddress.Any, port)); return false; }
            catch (SocketException) { return true; } // the door holds the port now
        }, 10), "the door did not open after the port was free");
        Assert.False(run.IsCompleted);
        await cts.CancelAsync();
        Assert.Equal(0, await run);
        held.Dispose();
    }

    [Fact]
    public void TheLastSessionIsKeptForTheOwnerOnly()
    {
        var kit = UpdateKit.For(_f.Dir("door"), _f.PublicKey);
        Assert.Null(UpdateDoor.Recall(kit.Store));
        UpdateDoor.Remember(kit.Store, new LastSession("join", "10.0.0.2", 7777, Code));
        UpdateDoor.Remember(kit.Store, new LastSession("join", "10.0.0.3", 7778, Code));
        Assert.Equal(new LastSession("join", "10.0.0.3", 7778, Code), UpdateDoor.Recall(kit.Store));
        // a start that cannot work (code dialog confirmed empty, no address) keeps the good memory
        UpdateDoor.Remember(kit.Store, new LastSession("host", "", 7779, ""));
        UpdateDoor.Remember(kit.Store, new LastSession("join", " ", 7779, Code));
        Assert.Equal(new LastSession("join", "10.0.0.3", 7778, Code), UpdateDoor.Recall(kit.Store));
        if (!OperatingSystem.IsWindows())
            Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(Path.Combine(kit.Store.Root, "last_session.json")));
    }

    [Fact(Timeout = 20000)]
    public async Task AutoRelaySwitchesBetweenDoorAndGameAndRemembersTheSession()
    {
        var dir = _f.Dir("auto");
        var control = new RelayControl { Mode = "off", Seq = 1, JoinCode = Code, Port = 7790 };
        var events = new List<string>();
        var remembered = new List<LastSession>();
        var reporter = new StatusReporter(dir);
        async Task<int> Run(string what, CancellationToken ct)
        {
            lock (events) events.Add("start " + what);
            try { await Task.Delay(Timeout.Infinite, ct); } catch (OperationCanceledException) { }
            lock (events) events.Add("end " + what);
            return 0;
        }
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        var auto = new AutoRelay(7777, dir, Path.Combine(dir, "remote.json"), reporter,
            (_, _) => Task.FromResult<RelayControl?>(control),
            (_, _, _, ct) => Run("host", ct),
            (_, _, _, ct) => Run("join", ct),
            remember: remembered.Add, runIdle: ct => Run("door", ct));
        var run = auto.RunAsync(cts.Token);
        bool Saw(int count) { lock (events) return events.Count == count; }

        Assert.True(await WaitAsync(() => Saw(1), 5));
        await reporter.WriteOnceAsync(default);
        var status = JsonNode.Parse(File.ReadAllText(Path.Combine(dir, "mp_status.json")))!;
        Assert.Equal("idle", status["state"]!.GetValue<string>()); // the door is no partner
        Assert.Equal(0, status["peers"]!.GetValue<int>());

        control = new RelayControl { Mode = "host", Seq = 2, JoinCode = Code, Port = 7790 };
        Assert.True(await WaitAsync(() => Saw(3), 5));
        control = new RelayControl { Mode = "off", Seq = 3, JoinCode = Code, Port = 7790 };
        Assert.True(await WaitAsync(() => Saw(5), 5));
        await cts.CancelAsync();
        await run;

        lock (events)
            Assert.Equal(new[] { "start door", "end door", "start host", "end host", "start door", "end door" }, events);
        Assert.Equal(new LastSession("host", "", 7790, Code), Assert.Single(remembered));
    }

    [Fact(Timeout = 20000)]
    public async Task AHostLeftBehindByQuittingToTheDesktopBecomesTheDoorUntilTheGameReturns()
    {
        var dir = _f.Dir("auto");
        var control = new RelayControl { Mode = "host", Seq = 1, JoinCode = Code, Port = 7790 };
        var events = new List<string>();
        var gameRuns = true;
        async Task<int> Run(string what, CancellationToken ct)
        {
            lock (events) events.Add("start " + what);
            try { await Task.Delay(Timeout.Infinite, ct); } catch (OperationCanceledException) { }
            lock (events) events.Add("end " + what);
            return 0;
        }
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        var auto = new AutoRelay(7777, dir, Path.Combine(dir, "remote.json"), new StatusReporter(dir),
            (_, _) => Task.FromResult<RelayControl?>(control),
            (_, _, _, ct) => Run("host", ct),
            (_, _, _, ct) => Run("join", ct),
            runIdle: ct => Run("door", ct), game: new FakeProbe(() => Volatile.Read(ref gameRuns)), clock: Fast());
        var run = auto.RunAsync(cts.Token);
        bool Saw(int count) { lock (events) return events.Count == count; }

        Assert.True(await WaitAsync(() => Saw(1), 5));
        Volatile.Write(ref gameRuns, false); // quit to the desktop: the control file still says host
        Assert.True(await WaitAsync(() => Saw(3), 5));
        Volatile.Write(ref gameRuns, true);
        Assert.True(await WaitAsync(() => Saw(5), 5));
        await cts.CancelAsync();
        await run;

        lock (events)
            Assert.Equal(new[] { "start host", "end host", "start door", "end door", "start host", "end host" }, events);
    }
}
