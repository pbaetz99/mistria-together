using System.Runtime.InteropServices;
using System.Text.Json;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

public sealed class SteamPartsTests
{
    [Fact]
    public void StateGatePassesChangesOnlyAndNoFasterThanTenPerSecond()
    {
        var gate = new StateSendGate(TimeSpan.FromMilliseconds(100));

        Assert.True(gate.ShouldSend("a", 1000));
        Assert.False(gate.ShouldSend("a", 1500)); // unchanged
        Assert.False(gate.ShouldSend("b", 1050)); // changed, but too soon
        Assert.True(gate.ShouldSend("b", 1100));
        Assert.False(gate.ShouldSend("b", 5000));
    }

    [Fact]
    public void StateGateWithoutGapPassesEveryChangeAndNoRepeat()
    {
        var gate = new StateSendGate(TimeSpan.Zero); // the UDP joiner: a watcher can fire twice for one write

        Assert.True(gate.ShouldSend("a", 1000));
        Assert.False(gate.ShouldSend("a", 1000));
        Assert.True(gate.ShouldSend("b", 1000));
        Assert.False(gate.ShouldSend("b", 9000));
    }

    sealed class FakePeer(bool throttles) : IRelayPeer
    {
        public string Address => "fake";
        public bool ThrottlesStates => throttles;
        public bool IsConnected => true;
        public void Send(byte[] packet) { }
        public void Disconnect(RejectReason? reason = null) { }
    }

    /// <summary>The UDP joiner got every host tick (20/s) even when the partner's state was unchanged; now only a change goes out, at once.</summary>
    [Fact]
    public void EverySessionGatesUnchangedStatesAndOnlySteamWaitsBetweenThem()
    {
        var udp = new ClientSession(new FakePeer(false));
        var steam = new ClientSession(new FakePeer(true));

        Assert.True(udp.Gate.ShouldSend("a", 1000));
        Assert.False(udp.Gate.ShouldSend("a", 1001));
        Assert.True(udp.Gate.ShouldSend("b", 1001));
        Assert.True(steam.Gate.ShouldSend("a", 1000));
        Assert.False(steam.Gate.ShouldSend("b", 1050));
        Assert.True(steam.Gate.ShouldSend("b", 1100));
    }

    [Fact]
    public void RuntimeStartsSteamOnlyWhenAskedAndWhileTheGameRuns()
    {
        var net = new FakeSteamNetwork();
        var api = net.Add(1, "Me");
        var created = 0;
        var alive = false;
        long now = 0;
        var runtime = new SteamRuntime(() => { created++; return api; }, () => alive, () => now,
            grace: TimeSpan.FromSeconds(60), retryAfter: TimeSpan.FromSeconds(3));

        Assert.Equal(0, created);                 // nothing happens at construction
        Assert.Null(runtime.Acquire());           // game not running: Steam stays untouched
        Assert.Equal(0, created);
        Assert.Contains("game", runtime.LastError);

        alive = true;
        now = 4000;
        Assert.Same(api, runtime.Acquire());
        Assert.Same(api, runtime.Acquire());
        Assert.Equal(1, created);
    }

    [Fact]
    public void RuntimeLetsGoOfSteamAfterTheGraceWithoutGame()
    {
        var net = new FakeSteamNetwork();
        var api = net.Add(1, "Me");
        var alive = true;
        long now = 0;
        var runtime = new SteamRuntime(() => api, () => alive, () => now, grace: TimeSpan.FromSeconds(60));
        var inbound = new List<SteamInbound>();
        Assert.Same(api, runtime.Poll(inbound));

        alive = false;
        now = 30_000;
        Assert.Same(api, runtime.Poll(inbound)); // inside the grace period
        Assert.False(api.Disposed);

        now = 62_000;
        Assert.Null(runtime.Poll(inbound));
        Assert.True(api.Disposed);
    }

    [Fact]
    public void RuntimeLetsGoOfSteamSoonAfterTheGameProcessIsGoneAndWaitsForIt()
    {
        var net = new FakeSteamNetwork();
        var api = net.Add(1, "Me");
        var created = 0;
        bool alive = true, process = true;
        long now = 0;
        var runtime = new SteamRuntime(() => { created++; return api; }, () => alive, () => now, grace: TimeSpan.FromSeconds(60),
            retryAfter: TimeSpan.FromSeconds(3), gameProcess: () => process, processGrace: TimeSpan.FromSeconds(5));
        var inbound = new List<SteamInbound>();
        Assert.Same(api, runtime.Poll(inbound));
        now = 1000;
        Assert.Same(api, runtime.Poll(inbound)); // process seen

        process = false; // closed; its files stay fresh for up to 30 s
        now = 2000;
        Assert.Same(api, runtime.Poll(inbound));
        now = 6000;
        Assert.Same(api, runtime.Poll(inbound)); // inside the 5 s against a missed look
        Assert.False(api.Disposed);

        now = 7000;
        Assert.Null(runtime.Poll(inbound));
        Assert.True(api.Disposed);

        // No new start while no game process runs, fresh files or not.
        for (now = 11_000; now < 40_000; now += 1000)
            Assert.Null(runtime.Poll(inbound));
        Assert.Equal(1, created);
        Assert.Equal("the game has closed", runtime.LastError);

        process = true;
        now += 3000;
        Assert.Same(api, runtime.Poll(inbound));
        Assert.Equal(2, created);
    }

    [Fact]
    public void RuntimeKeepsTheOldGraceWhileTheGameProcessRunsOrWasNeverSeen()
    {
        foreach (var process in new[] { true, false })
        {
            var net = new FakeSteamNetwork();
            var api = net.Add(1, "Me");
            var alive = true;
            long now = 0;
            var runtime = new SteamRuntime(() => api, () => alive, () => now, grace: TimeSpan.FromSeconds(60),
                gameProcess: () => process, processGrace: TimeSpan.FromSeconds(5));
            var inbound = new List<SteamInbound>();
            Assert.Same(api, runtime.Poll(inbound));

            alive = false; // a hanging game writes nothing; a process that cannot be seen counts as never seen
            for (now = 1000; now <= 60_000; now += 1000)
                Assert.Same(api, runtime.Poll(inbound));
            Assert.False(api.Disposed);

            now = 62_000;
            Assert.Null(runtime.Poll(inbound));
            Assert.True(api.Disposed);
        }
    }

    [Fact]
    public void RuntimeRetriesAfterAFailureOnlyAfterTheWait()
    {
        var created = 0;
        long now = 0;
        var runtime = new SteamRuntime(() => { created++; throw new IOException("no Steam"); }, () => true, () => now,
            retryAfter: TimeSpan.FromSeconds(3));

        Assert.Null(runtime.Acquire());
        now = 1000;
        Assert.Null(runtime.Acquire());
        Assert.Equal(1, created);
        now = 3500;
        Assert.Null(runtime.Acquire());
        Assert.Equal(2, created);
        Assert.Equal("no Steam", runtime.LastError);
    }

    [Fact]
    public void FriendFinderPrefersThePinnedPartnerThenAnyoneInTheGame()
    {
        SteamFriend[] friends = [new(1, "Idle", 0), new(2, "Other game", 480), new(3, "Playing", SteamWire.GameAppId)];
        var game = new HashSet<uint> { SteamWire.GameAppId };

        Assert.Equal(3UL, SteamFriendFinder.Pick(friends, game, null)!.Value.Id);
        Assert.Equal(1UL, SteamFriendFinder.Pick(friends, game, 1)!.Value.Id);
        Assert.Null(SteamFriendFinder.Pick(friends, game, 9));
        Assert.Equal(2UL, SteamFriendFinder.Pick(friends, new HashSet<uint> { 480 }, null)!.Value.Id);
        Assert.Null(SteamFriendFinder.Pick(friends.Take(2), game, null));
    }

    [Fact]
    public void LibraryIsFoundInTheGameFolderAndInSteamLibraries()
    {
        var root = Directory.CreateTempSubdirectory("momi-lib").FullName;
        try
        {
            var steam = Path.Combine(root, "Steam");
            var other = Path.Combine(root, "Games");
            Directory.CreateDirectory(Path.Combine(steam, "steamapps"));
            var game = Directory.CreateDirectory(Path.Combine(other, "steamapps", "common", SteamLibrary.GameFolderName)).FullName;
            File.WriteAllText(Path.Combine(steam, "steamapps", "libraryfolders.vdf"),
                $"\"libraryfolders\"\n{{\n\t\"0\"\n\t{{\n\t\t\"path\"\t\t\"{other.Replace(@"\", @"\\")}\"\n\t}}\n}}");

            Assert.Null(SteamLibrary.FindLibrary(null, Path.Combine(root, "nowhere"), [steam]));
            File.WriteAllText(Path.Combine(game, SteamLibrary.FileName), "");

            Assert.Equal(Path.Combine(game, SteamLibrary.FileName), SteamLibrary.FindLibrary(null, null, [steam]));
            Assert.Equal(Path.Combine(game, SteamLibrary.FileName), SteamLibrary.FindLibrary(game, null, []));
            Assert.Equal(Path.Combine(game, SteamLibrary.FileName), SteamLibrary.FindLibrary(null, Path.Combine(game, "tools"), []));
        }
        finally { Directory.Delete(root, true); }
    }

    [Theory]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\"}", false)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":true}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"\"}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\" Steam \"}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":1}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":0}", false)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":\"yes\"}", false)]
    public void JoinerGoesOverSteamOnTheBoxOrAnEmptyOrSteamAddress(string json, bool expected) =>
        Assert.Equal(expected, JsonSerializer.Deserialize<RelayControl>(json)!.JoinsOverSteam);

    [Fact]
    public async Task AutoRelayStartsTheHostWithSteamWhenTheBoxIsTicked()
    {
        var dir = Directory.CreateTempSubdirectory("momi-auto-steam").FullName;
        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var seen = new TaskCompletionSource<bool>();
            var auto = new AutoRelay(7777, dir, Path.Combine(dir, "remote.json"), new StatusReporter(dir),
                (_, _) => Task.FromResult<RelayControl?>(new RelayControl { Mode = "host", Seq = 1, Steam = true }),
                (_, _, steam, _) => { seen.TrySetResult(steam); return Task.FromResult(0); },
                (_, _, _, _) => Task.FromResult(0));
            var run = auto.RunAsync(cts.Token);

            Assert.True(await seen.Task.WaitAsync(cts.Token));
            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public async Task ProbeBetweenTwoPcsPasses()
    {
        var net = new FakeSteamNetwork();
        var a = net.Add(1, "A", 480);
        var b = net.Add(2, "B", 480);
        net.Befriend(a, b);
        var options = new SteamOptions(AppId: 480);
        var outA = new StringWriter();
        var outB = new StringWriter();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(60));

        var runs = await Task.WhenAll(
            SteamProbe.RunAsync(a, options, outA, TimeSpan.FromSeconds(10), cts.Token),
            SteamProbe.RunAsync(b, options, outB, TimeSpan.FromSeconds(10), cts.Token));

        Assert.Equal([0, 0], runs);
        Assert.Contains("RESULT: OK", outA.ToString());
        Assert.Contains("burst", outA.ToString());
        Assert.Contains("RESULT: OK", outB.ToString());
    }

    [Fact]
    public async Task ProbeWithoutAFriendFailsClearly()
    {
        var net = new FakeSteamNetwork();
        var a = net.Add(1, "A", 480);
        var text = new StringWriter();

        var result = await SteamProbe.RunAsync(a, new SteamOptions(AppId: 480), text, TimeSpan.FromMilliseconds(300), CancellationToken.None);

        Assert.Equal(1, result);
        Assert.Contains("FAIL", text.ToString());
        Assert.Contains("RESULT: FAILED", text.ToString());
    }

    [DllImport("libc", EntryPoint = "getenv")]
    static extern IntPtr LibcGetenv(string name);

    [Fact]
    public void AppIdReachesTheNativeEnvironmentOnLinux()
    {
        if (!OperatingSystem.IsLinux())
            return;
        SteamLibrary.SetAppId(2142790);

        Assert.Equal("2142790", Marshal.PtrToStringUTF8(LibcGetenv("SteamAppId")));
        Assert.Equal("2142790", Marshal.PtrToStringUTF8(LibcGetenv("SteamGameId")));
    }

    [Fact]
    public void RuntimeDoesNotRetryALibraryThatLacksFunctions()
    {
        var created = 0;
        long now = 0;
        var runtime = new SteamRuntime(() => { created++; throw new SteamUnsupportedException("lacks X"); }, () => true, () => now,
            retryAfter: TimeSpan.FromSeconds(3));

        Assert.Null(runtime.Acquire());
        now = 10_000;
        Assert.Null(runtime.Acquire());
        now = 100_000;
        Assert.Null(runtime.Poll([]));
        Assert.Equal(1, created);
        Assert.Equal("lacks X", runtime.LastError);
    }

    [Fact]
    public void SteamFlatNamesWhatAForeignLibraryLacks()
    {
        var foreign = OperatingSystem.IsWindows() ? "kernel32.dll" : "libc.so.6";

        var functions = SteamFlat.Probe(foreign);
        var ex = Assert.Throws<SteamUnsupportedException>(() => SteamFlat.Load(foreign));

        Assert.NotEmpty(functions);
        Assert.All(functions, f => Assert.False(f.Present));
        Assert.Contains("SteamAPI_InitFlat", functions.Select(f => f.Name));
        Assert.Contains("lacks 33", ex.Message);
        Assert.Contains("steam-exports", ex.Message);
    }

    [Fact]
    public void SteamFlatFindsEverythingInTheGamesOwnLibrary()
    {
        // Needs the game installed; elsewhere there is nothing to check.
        var library = SteamLibrary.FindLibrary(null, null, SteamLibrary.DefaultSteamRoots());
        if (library is null)
            return;

        var missing = SteamFlat.Probe(library).Where(f => !f.Present).Select(f => f.Name).ToList();

        Assert.Empty(missing);
    }

    [Fact]
    public unsafe void SteamIdentityLayoutMatchesTheGamesOwnLibrary()
    {
        // Pure data helpers of the library: no Steam is started. Checks the layout the relay reads by offset.
        var library = SteamLibrary.FindLibrary(null, null, SteamLibrary.DefaultSteamRoots());
        if (library is null)
            return;
        var flat = SteamFlat.Load(library);
        var identity = stackalloc byte[SteamFlat.IdentityBytes];

        flat.IdentitySetSteamId(identity, 76561198000000001UL);

        Assert.Equal(76561198000000001UL, flat.IdentityGetSteamId(identity));
        Assert.Equal(16, *(int*)identity); // k_ESteamNetworkingIdentityType_SteamID
        Assert.Equal(8, *(int*)(identity + 4));
        Assert.Equal(76561198000000001UL, *(ulong*)(identity + 8));
    }

    [Fact]
    public void ExportsReportSaysWhichFunctionsAreMissing()
    {
        var text = new StringWriter();

        var code = SteamExports.Report([("A", true), ("B", false)], text);

        Assert.Equal(1, code);
        Assert.Contains("OK       A", text.ToString());
        Assert.Contains("MISSING  B", text.ToString());
        Assert.Contains("RESULT: FAILED, 1 of 2", text.ToString());
        Assert.Equal(0, SteamExports.Report([("A", true)], new StringWriter()));
    }

    /// <summary>An AutoRelay whose control file is a variable; counts how often a host or client session was started.</summary>
    sealed class AutoHarness : IAsyncDisposable
    {
        readonly string _dir = Directory.CreateTempSubdirectory("momi-auto-keep").FullName;
        readonly CancellationTokenSource _cts = new(TimeSpan.FromSeconds(20));
        readonly Task _run;
        public RelayControl? Control;
        public int Hosts, Clients;
        public readonly List<bool> SteamCalls = [];
        public readonly List<CancellationToken> Tokens = [];
        public Func<Task<int>> Session = () => Task.Delay(Timeout.Infinite).ContinueWith(_ => 0);

        public AutoHarness()
        {
            var auto = new AutoRelay(7777, _dir, Path.Combine(_dir, "remote.json"), new StatusReporter(_dir),
                (_, _) => Task.FromResult(Control),
                (_, _, _, token) => { Hosts++; Tokens.Add(token); return SessionUntilCancelled(token); },
                (_, _, _, token) => { Clients++; Tokens.Add(token); return SessionUntilCancelled(token); },
                SteamCalls.Add);
            _run = auto.RunAsync(_cts.Token);
        }

        Task<int> SessionUntilCancelled(CancellationToken token) => Session().WaitAsync(token).ContinueWith(_ => 0);

        /// <summary>Writes the control file (new seq) and waits until AutoRelay has looked at it.</summary>
        public async Task Write(RelayControl control, Func<bool>? done)
        {
            Control = control;
            for (var i = 0; done is not null && i < 200 && !done(); i++)
                await Task.Delay(25);
            await Task.Delay(150); // a wrong extra action would show up by now
        }

        public async ValueTask DisposeAsync()
        {
            await _cts.CancelAsync();
            await _run;
            Directory.Delete(_dir, true);
        }
    }

    [Fact]
    public async Task AutoRelayKeepsTheHostWhenOnlyTheSeqChanges()
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = "host", Seq = 1, JoinCode = "c" }, () => h.Hosts == 1);

        // Role restore on load / a tick of the Co-op box: same mode, port, code, only a new seq (and an unrelated address).
        await h.Write(new RelayControl { Mode = "host", Seq = 2, JoinCode = "c", Ip = "10.0.0.9" }, null);

        Assert.Equal(1, h.Hosts);
        Assert.False(h.Tokens[0].IsCancellationRequested);
        Assert.Empty(h.SteamCalls);
    }

    [Fact]
    public async Task AutoRelayOnlyMovesTheSteamDoorWhenTheSteamBoxChanges()
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = "host", Seq = 1 }, () => h.Hosts == 1);

        await h.Write(new RelayControl { Mode = "host", Seq = 2, Steam = true }, () => h.SteamCalls.Count == 1);
        await h.Write(new RelayControl { Mode = "host", Seq = 3, Steam = true }, null);
        await h.Write(new RelayControl { Mode = "host", Seq = 4, Steam = false }, () => h.SteamCalls.Count == 2);

        Assert.Equal(1, h.Hosts);
        Assert.False(h.Tokens[0].IsCancellationRequested);
        Assert.Equal([true, false], h.SteamCalls);
    }

    [Theory]
    [InlineData("host", 7777, "a", "host", 7778, "a")]
    [InlineData("host", 7777, "a", "host", 7777, "b")]
    [InlineData("host", 7777, "a", "join", 7777, "a")]
    [InlineData("join", 7777, "a", "off", 7777, "a")]
    public async Task AutoRelayRestartsWhenModePortOrCodeChanges(string mode1, int port1, string code1, string mode2, int port2, string code2)
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = mode1, Port = port1, JoinCode = code1, Ip = "10.0.0.2", Seq = 1 }, () => h.Hosts + h.Clients == 1);

        await h.Write(new RelayControl { Mode = mode2, Port = port2, JoinCode = code2, Ip = "10.0.0.2", Seq = 2 },
            () => h.Tokens[0].IsCancellationRequested);

        Assert.True(h.Tokens[0].IsCancellationRequested);
        Assert.Equal(mode2 == "off" ? 1 : 2, h.Hosts + h.Clients);
    }

    [Fact]
    public async Task AutoRelayRestartsAJoinerWhenTheAddressChangesButNotTheHost()
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = "join", Ip = "10.0.0.2", Seq = 1 }, () => h.Clients == 1);
        await h.Write(new RelayControl { Mode = "join", Ip = "10.0.0.3", Seq = 2 }, () => h.Clients == 2);

        Assert.Equal(2, h.Clients);
    }

    [Fact]
    public async Task AutoRelayStartsASessionThatEndedByItselfAgain()
    {
        await using var h = new AutoHarness();
        h.Session = () => Task.FromResult(1); // e.g. the port is busy
        await h.Write(new RelayControl { Mode = "host", Seq = 1 }, () => h.Hosts == 1);

        await h.Write(new RelayControl { Mode = "host", Seq = 2 }, () => h.Hosts == 2);

        Assert.Equal(2, h.Hosts);
    }

    [Fact]
    public async Task ClosingTheSteamDoorShutsSteamDownAndOpeningStartsItAgain()
    {
        // Steam counts the process as "in game" until SteamAPI_Shutdown; the door must end up there when it is closed.
        var net = new FakeSteamNetwork();
        var apis = new List<FakeSteamApi>();
        var door = new SteamDoor(() => new SteamHostListener(new SteamRuntime(() =>
        {
            var api = net.Add((ulong)(apis.Count + 1), "Host");
            apis.Add(api);
            return api;
        }, () => true)), open: true);
        using var cts = new CancellationTokenSource();
        var run = door.RunAsync(new PeerEvents((_, _) => { }, (_, _) => { }, (_, _) => { }), "k", () => true, cts.Token);

        await Until(() => apis.Count == 1);
        Assert.False(apis[0].Disposed);

        door.Set(false);
        await Until(() => apis[0].Disposed);
        Assert.True(apis[0].Disposed);

        door.Set(true);
        await Until(() => apis.Count == 2);
        Assert.False(apis[1].Disposed);

        await cts.CancelAsync();
        await run;
        Assert.True(apis[1].Disposed);
    }

    /// <summary>A host without Steam logged it and said nothing to the game; the menu kept showing "waiting for your partner".</summary>
    [Fact]
    public async Task HostListenerTellsTheGameWhenSteamIsOffAndWhenItIsBack()
    {
        var net = new FakeSteamNetwork();
        var fail = true;
        var runtime = new SteamRuntime(() => fail ? throw new IOException("Steam is not running.") : net.Add(1, "Host"), () => true,
            retryAfter: TimeSpan.FromMilliseconds(20));
        var shown = new List<string?>();
        using var cts = new CancellationTokenSource();
        var run = new SteamHostListener(runtime).RunAsync(
            new PeerEvents((_, _) => { }, (_, _) => { }, (_, _) => { }, s => { lock (shown) shown.Add(s); }), "k", () => true, cts.Token);

        await Until(() => shown.Count == 1);
        Assert.Equal(["steam_off"], shown);

        fail = false;
        await Until(() => shown.Count == 2);
        Assert.Equal(["steam_off", null], shown);

        await cts.CancelAsync();
        await run;
    }

    sealed class FakeDoorListener : IPeerListener
    {
        public int Started, Stopped;

        public async Task RunAsync(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct)
        {
            Interlocked.Increment(ref Started);
            try
            {
                await Task.Delay(Timeout.Infinite, ct);
            }
            catch (OperationCanceledException) { }
            Interlocked.Increment(ref Stopped);
        }
    }

    static async Task Until(Func<bool> condition)
    {
        for (var i = 0; i < 200 && !condition(); i++)
            await Task.Delay(10);
    }

    [Fact]
    public async Task SteamDoorOpensAndClosesTheListenerWhileTheSessionRuns()
    {
        var made = new List<FakeDoorListener>();
        var door = new SteamDoor(() => { var l = new FakeDoorListener(); made.Add(l); return l; }, open: false);
        using var cts = new CancellationTokenSource();
        var run = door.RunAsync(new PeerEvents((_, _) => { }, (_, _) => { }, (_, _) => { }), "k", () => true, cts.Token);

        await Task.Delay(100);
        Assert.Empty(made); // closed from the start: Steam is not touched

        door.Set(true);
        await Until(() => made.Count == 1 && made[0].Started == 1);
        door.Set(true); // no change
        door.Set(false);
        await Until(() => made[0].Stopped == 1);
        door.Set(true);
        await Until(() => made.Count == 2 && made[1].Started == 1);

        Assert.Equal(2, made.Count);
        Assert.Equal(1, made[0].Stopped);
        Assert.False(run.IsCompleted);

        await cts.CancelAsync();
        await run;
        Assert.Equal(1, made[1].Stopped);
    }
}
