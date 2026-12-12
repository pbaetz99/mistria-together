using System.Collections.Concurrent;
using System.Text.Json;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

/// <summary>Steam invitations, all against the fake Steam: nothing here starts the real one.</summary>
[Collection("Console")]
public sealed class SteamInviteTests
{
    const string Key = "momi-mp/abc";
    const ulong Host = 76561198000000001UL, Guest = 76561198000000002UL;
    static readonly string Token = new('a', 32);
    static readonly ISet<uint> GameApps = new HashSet<uint> { SteamWire.GameAppId };

    sealed class Clock
    {
        long _ms = 1_000_000;
        public long Now() => Interlocked.Read(ref _ms);
        public void Add(TimeSpan by) => Interlocked.Add(ref _ms, (long)by.TotalMilliseconds);
    }

    sealed class Scratch : IDisposable
    {
        public readonly string Dir = Directory.CreateTempSubdirectory("momi-invite").FullName;
        public string File(string name) => Path.Combine(Dir, name);
        public JsonElement Json(string name) => JsonDocument.Parse(System.IO.File.ReadAllText(File(name))).RootElement;
        public bool Has(string name) => System.IO.File.Exists(File(name));
        public void Dispose() => Directory.Delete(Dir, true);
    }

    sealed class World
    {
        public readonly FakeSteamNetwork Net = new();
        public readonly FakeSteamApi Host;
        public FakeSteamApi Guest { get; private set; }

        public World()
        {
            Host = Net.Add(SteamInviteTests.Host, "Host", SteamWire.GameAppId);
            Guest = Net.Add(SteamInviteTests.Guest, "Max", SteamWire.GameAppId);
            Net.Befriend(Host, Guest);
        }

        /// <summary>The guest's next try: a transport lets go of its Steam when it ends, so the next one logs in anew.</summary>
        public FakeSteamApi NextGuest()
        {
            Guest = Net.Add(SteamInviteTests.Guest, "Max", SteamWire.GameAppId);
            Net.Befriend(Host, Guest);
            return Guest;
        }
    }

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

    // ---- the connect string -------------------------------------------------------------------------

    [Fact]
    public void ConnectStringRoundTrips()
    {
        Assert.Equal($"momi1 {Host}", SteamInvite.Connect(Host));
        Assert.True(SteamInvite.TryParse(SteamInvite.Connect(Host), out var host, out var token));
        Assert.Equal(Host, host);
        Assert.Null(token);

        var fresh = SteamInvite.NewToken();
        Assert.Equal(32, fresh.Length);
        Assert.NotEqual(fresh, SteamInvite.NewToken());
        Assert.True(SteamInvite.TryParse(SteamInvite.Connect(Host, fresh), out host, out token));
        Assert.Equal((Host, fresh), (host, token));
        Assert.True(SteamInvite.TryParse($"momi1 {Host} {new string('A', 32)}", out _, out token));
        Assert.Equal(new string('a', 32), token);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("momi1")]
    [InlineData("momi2 76561198000000001")]
    [InlineData("MOMI1 76561198000000001")]
    [InlineData("momi1 abc")]
    [InlineData("momi1 0")]
    [InlineData("momi1 -5")]
    [InlineData("momi1 +5")]
    [InlineData("momi1 99999999999999999999999")]
    [InlineData("momi1 76561198000000001 short")]
    [InlineData("momi1 76561198000000001 zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz")]
    [InlineData("momi1 76561198000000001 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa extra")]
    [InlineData("momi1  76561198000000001")]
    [InlineData("momi1 76561198000000001\n")]
    public void ConnectStringGarbageIsRefused(string? text) => Assert.False(SteamInvite.TryParse(text, out _, out _));

    [Fact]
    public void ConnectStringThatIsTooLongIsRefused() =>
        Assert.False(SteamInvite.TryParse($"momi1 {Host} {Token}" + new string(' ', 250), out _, out _));

    [Theory]
    [InlineData("game.exe +connect momi1 76561198000000001", 76561198000000001UL, null)]
    [InlineData("\"C:\\a\\game.exe\" \"momi1 76561198000000001 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"", 76561198000000001UL, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")]
    [InlineData("momi1 76561198000000001 not-a-token", 76561198000000001UL, null)]
    public void LaunchLineWithOurConnectStringIsFound(string line, ulong host, string? token)
    {
        Assert.True(SteamInvite.TryParseLaunchLine(line, out var gotHost, out var gotToken));
        Assert.Equal((host, token), (gotHost, gotToken));
    }

    [Theory]
    [InlineData("")]
    [InlineData("game.exe -windowed")]
    [InlineData("game.exe momi1")]
    [InlineData("game.exe momi1 xyz")]
    public void LaunchLineWithoutOurConnectStringIsIgnored(string line) => Assert.False(SteamInvite.TryParseLaunchLine(line, out _, out _));

    // ---- tokens and the stored invitation -------------------------------------------------------------

    [Fact]
    public void TokenIsBoundToOneFriendExpiresUnusedAndOutlivesTheTenMinutesOnceAdmitted()
    {
        var clock = new Clock();
        var tokens = new PendingTokens(clock.Now);

        var first = tokens.Issue(Guest);
        Assert.Equal(first, tokens.For(Guest));
        Assert.Null(tokens.For(Host));                       // bound to the invited friend
        var second = tokens.Issue(Guest);
        Assert.NotEqual(first, second);
        Assert.Equal(second, tokens.For(Guest));             // a new one voids the old one

        tokens.Admit(Guest, first);
        clock.Add(PendingTokens.Life + TimeSpan.FromSeconds(1));
        Assert.Null(tokens.For(Guest));                      // a stale token admits nothing; the unused one expired

        var third = tokens.Issue(Guest);
        tokens.Admit(Guest, third);
        clock.Add(TimeSpan.FromHours(3));
        Assert.Equal(third, tokens.For(Guest));              // admitted: the key for the rest of the host run
        tokens.Clear();
        Assert.Null(tokens.For(Guest));

        tokens.Issue(Guest);
        tokens.Revoke(Guest);
        Assert.Null(tokens.For(Guest));
    }

    [Fact]
    public void StoredInvitationRisesExpiresAndSeesALaunchLineOnce()
    {
        var clock = new Clock();
        long unix = 5000;
        var store = new InviteStore(clock.Now, () => unix);

        var a = store.Add(Host, Token);
        var b = store.Add(Host, null);
        Assert.True(b.Seq > a.Seq);
        Assert.Equal(5000, a.Seq);                           // a restart keeps counting upwards: the time seeds it
        Assert.Equal(a, store.Get(a.Seq));                   // the one still on screen stays answerable when a second one arrives
        Assert.Equal(b, store.Get(b.Seq));

        Assert.False(store.Expire(b.Seq));
        clock.Add(PendingTokens.Life + TimeSpan.FromSeconds(1));
        Assert.Null(store.Get(b.Seq));
        Assert.True(store.Expire(b.Seq));

        var c = store.Add(Host, null);
        for (var i = 0; i < 10; i++)
            store.Add(Host, null);
        Assert.Null(store.Get(c.Seq));                       // only the last few are kept

        Assert.True(store.FirstSight("x"));
        Assert.False(store.FirstSight("x"));
        Assert.True(store.FirstSight("y"));
    }

    // ---- the host: rich presence, friend list, invitations -----------------------------------------------

    [Fact]
    public void HostSetsRichPresenceOnceAndClearsItOnStop()
    {
        using var dir = new Scratch();
        var w = new World();
        var invites = new SteamInviteHost(dir.Dir, new Clock().Now);

        invites.Tick(w.Host);
        invites.Tick(w.Host);

        Assert.Equal($"momi1 {Host}", w.Host.Presence["connect"]);
        Assert.Equal("Hosting a farm", w.Host.Presence["status"]);
        Assert.DoesNotContain(Key, w.Host.Presence.Values);

        invites.Stop(w.Host);
        Assert.Empty(w.Host.Presence);
        Assert.Equal(1, w.Host.PresenceClears);
        Assert.False(dir.Has(SteamInviteHost.FriendsFile));
    }

    [Fact]
    public void FriendListPutsPlayersFirstDropsTheOfflineCapsAtThirtyAndKeepsRevUntilItChanges()
    {
        using var dir = new Scratch();
        var w = new World();
        w.Net.Add(10, "Zed", 0);
        w.Net.Add(11, "Amy", 0);
        w.Net.Add(12, "Gone", 0).Online = false;
        w.Net.Add(13, "Bo\u202Eb", SteamWire.GameAppId);
        foreach (var id in new ulong[] { 10, 11, 12, 13 })
            w.Net.Befriend(w.Host, w.Net.Node(id)!);
        var clock = new Clock();
        var invites = new SteamInviteHost(dir.Dir, clock.Now, () => 100);

        invites.Tick(w.Host);
        var list = dir.Json(SteamInviteHost.FriendsFile);

        Assert.Equal(101, list.GetProperty("rev").GetInt64());
        var names = list.GetProperty("friends").EnumerateArray().Select(f => f.GetProperty("name").GetString()).ToList();
        Assert.Equal(["Bob", "Max", "Amy", "Zed"], names);
        Assert.Equal([true, true, false, false], list.GetProperty("friends").EnumerateArray().Select(f => f.GetProperty("playing").GetBoolean()));

        clock.Add(TimeSpan.FromSeconds(16));
        invites.Tick(w.Host);
        Assert.Equal(101, dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64()); // same list, same rev

        w.Net.Node(12)!.Online = true;
        clock.Add(TimeSpan.FromSeconds(16));
        invites.Tick(w.Host);
        Assert.Equal(102, dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64());

        for (ulong id = 100; id < 140; id++)
            w.Net.Befriend(w.Host, w.Net.Add(id, $"F{id}"));
        clock.Add(TimeSpan.FromSeconds(16));
        invites.Tick(w.Host);
        Assert.Equal(SteamInviteHost.MaxFriends, dir.Json(SteamInviteHost.FriendsFile).GetProperty("friends").GetArrayLength());
    }

    [Fact]
    public void AnEmptyFriendListIsStillWrittenSoTheGameCanTellNoFriendsFromNoSteam()
    {
        using var dir = new Scratch();
        var alone = new FakeSteamNetwork().Add(Host, "Host", SteamWire.GameAppId);
        var invites = new SteamInviteHost(dir.Dir, new Clock().Now, () => 0);

        invites.Tick(alone);

        Assert.Equal(0, dir.Json(SteamInviteHost.FriendsFile).GetProperty("friends").GetArrayLength());
    }

    static void Request(Scratch dir, long rev, long index, long seq) =>
        File.WriteAllText(dir.File(SteamInviteHost.RequestFile), JsonSerializer.Serialize(new { rev, index, seq }));

    [Fact]
    public void InvitationGoesToTheChosenFriendWithATokenAndTheTokenStaysOutOfEveryFile()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        var invites = new SteamInviteHost(dir.Dir, clock.Now, () => 0);
        invites.Tick(w.Host);
        var rev = dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64();

        Request(dir, rev, 0, 7);
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);

        var (friend, connect) = Assert.Single(w.Host.Invites);
        Assert.Equal(Guest, friend);
        Assert.True(SteamInvite.TryParse(connect, out var host, out var token));
        Assert.Equal(Host, host);
        Assert.NotNull(token);
        Assert.Equal(token, invites.TokenFor(Guest));
        Assert.DoesNotContain(Key, connect);
        var ack = dir.Json(SteamInviteHost.AckFile);
        Assert.Equal((7, true, "Max"), (ack.GetProperty("seq").GetInt64(), ack.GetProperty("ok").GetBoolean(), ack.GetProperty("name").GetString()));
        Assert.False(dir.Has(SteamInviteHost.RequestFile));
        foreach (var file in Directory.GetFiles(dir.Dir))
            Assert.DoesNotContain(token, File.ReadAllText(file));
        Assert.DoesNotContain(w.Host.Presence.Values, v => v.Contains(token));
    }

    [Fact]
    public void StaleOrBrokenRequestsInviteNobody()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        var invites = new SteamInviteHost(dir.Dir, clock.Now, () => 0);
        invites.Tick(w.Host);
        var rev = dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64();

        Request(dir, rev - 1, 0, 1);                              // the list changed since
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);
        Assert.Equal("stale", dir.Json(SteamInviteHost.AckFile).GetProperty("why").GetString());

        Request(dir, rev, 99, 2);                                  // no such row
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);
        Assert.False(dir.Json(SteamInviteHost.AckFile).GetProperty("ok").GetBoolean());

        File.WriteAllText(dir.File(SteamInviteHost.RequestFile), new string('x', 5000));
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);
        Assert.False(dir.Has(SteamInviteHost.RequestFile));       // oversized: gone at once

        Assert.Empty(w.Host.Invites);
        Assert.Null(invites.TokenFor(Guest));
    }

    [Fact]
    public void ARequestCaughtMidWriteGetsAMomentAndIsAnsweredOnceItIsWhole()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        var invites = new SteamInviteHost(dir.Dir, clock.Now, () => 0);
        invites.Tick(w.Host);
        var rev = dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64();

        File.WriteAllText(dir.File(SteamInviteHost.RequestFile), "");  // created, not yet written
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);
        Assert.True(dir.Has(SteamInviteHost.RequestFile));        // kept, not deleted under the game's pen
        Request(dir, rev, 0, 9);                                  // the write lands
        clock.Add(TimeSpan.FromMilliseconds(300));
        invites.Tick(w.Host);
        Assert.Single(w.Host.Invites);
        Assert.Equal(9, dir.Json(SteamInviteHost.AckFile).GetProperty("seq").GetInt64());

        File.WriteAllText(dir.File(SteamInviteHost.RequestFile), "{not json");
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);
        Assert.True(dir.Has(SteamInviteHost.RequestFile));
        clock.Add(TimeSpan.FromSeconds(1.1));
        invites.Tick(w.Host);
        Assert.False(dir.Has(SteamInviteHost.RequestFile));       // still unreadable a second later: gone
        Assert.Single(w.Host.Invites);
    }

    [Fact]
    public void WhenSteamRefusesTheInvitationTheTokenIsVoidAndTheModIsTold()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        var invites = new SteamInviteHost(dir.Dir, clock.Now, () => 0);
        invites.Tick(w.Host);
        w.Host.InviteResult = false;

        Request(dir, dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64(), 0, 3);
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);

        var ack = dir.Json(SteamInviteHost.AckFile);
        Assert.False(ack.GetProperty("ok").GetBoolean());
        Assert.Equal("steam", ack.GetProperty("why").GetString());
        Assert.Null(invites.TokenFor(Guest));
    }

    [Fact]
    public void StopRemovesTheFilesAndTheTokens()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        var invites = new SteamInviteHost(dir.Dir, clock.Now, () => 0);
        invites.Tick(w.Host);
        Request(dir, dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64(), 0, 3);
        clock.Add(TimeSpan.FromSeconds(1));
        invites.Tick(w.Host);

        invites.Stop(w.Host);

        Assert.Empty(Directory.GetFiles(dir.Dir));
        Assert.Null(invites.TokenFor(Guest));
    }

    // ---- the host's door: which key a friend must prove ------------------------------------------------------

    sealed class InviteDoor : IAsyncDisposable
    {
        public readonly ConcurrentQueue<IRelayPeer> Connected = new();
        public readonly SteamInviteHost Invites;
        readonly CancellationTokenSource _cts = new();
        readonly Task _run;

        public InviteDoor(FakeSteamApi api, string dir, Func<long>? clock = null, HandshakeGuard? guard = null)
        {
            Invites = new SteamInviteHost(dir, clock);
            var listener = new SteamHostListener(new SteamRuntime(() => api, () => true), invites: Invites);
            _run = listener.RunAsync(new PeerEvents((p, _) => Connected.Enqueue(p), (_, _) => { }, (_, _) => { }, null, guard), Key, () => true, _cts.Token);
        }

        public async ValueTask DisposeAsync()
        {
            await _cts.CancelAsync();
            await _run;
        }
    }

    static SteamClientTransport Client(FakeSteamApi api, string key, ulong? partner = null) =>
        new(new SteamRuntime(() => api, () => true), key, GameApps, partner, connectTimeout: TimeSpan.FromSeconds(5));

    /// <summary>Asks the running host to invite the guest, and returns the token the invitation carried.</summary>
    static async Task<string> InviteGuest(World w, Scratch dir, Clock? clock = null)
    {
        Assert.True(await WaitAsync(() => dir.Has(SteamInviteHost.FriendsFile)));
        Request(dir, dir.Json(SteamInviteHost.FriendsFile).GetProperty("rev").GetInt64(), 0, 1);
        clock?.Add(TimeSpan.FromSeconds(1));
        Assert.True(await WaitAsync(() => w.Host.Invites.Count == 1));
        SteamInvite.TryParse(w.Host.Invites[0].Connect, out _, out var token);
        return token!;
    }

    [Fact]
    public async Task HostAnnouncesItselfOnlyWhileTheDoorIsOpen()
    {
        using var dir = new Scratch();
        var w = new World();
        await using (new InviteDoor(w.Host, dir.Dir))
            Assert.True(await WaitAsync(() => w.Host.Presence.ContainsKey("connect")));

        Assert.Empty(w.Host.Presence);
        Assert.True(w.Host.Disposed);
        Assert.False(dir.Has(SteamInviteHost.FriendsFile));
    }

    [Fact]
    public async Task InvitedFriendJoinsWithTheTokenAndWithoutTheCodeAndReconnectsWithTheSameTokenEvenHoursLater()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        await using var door = new InviteDoor(w.Host, dir.Dir, clock.Now);
        var token = await InviteGuest(w, dir, clock);

        await using (var transport = Client(w.Guest, RelayProtocol.KeyFor(token), Host))
        await using (var link = transport.Open())
            await link.ConnectAsync(CancellationToken.None);
        Assert.True(await WaitAsync(() => !door.Connected.IsEmpty));
        Assert.Equal(token, door.Invites.TokenFor(Guest));

        // The link broke (Wi-Fi blip, laptop asleep) and the client opens a new one with the key it was started with: no code needed, no wrong-code round.
        clock.Add(TimeSpan.FromHours(2));
        await using var again = Client(w.NextGuest(), RelayProtocol.KeyFor(token), Host);
        await using var second = again.Open();
        await second.ConnectAsync(CancellationToken.None);
        Assert.True(await WaitAsync(() => door.Connected.Count == 2));
    }

    [Fact]
    public async Task InvitedGuestWhoseRelayRestartedGetsInWithTheCodeAndNeverReachesAnotherHost()
    {
        using var dir = new Scratch();
        var w = new World();
        await using var door = new InviteDoor(w.Host, dir.Dir);
        var token = await InviteGuest(w, dir);
        await using (var first = Client(w.Guest, RelayProtocol.KeyFor(token), Host))
        await using (var link = first.Open())
            await link.ConnectAsync(CancellationToken.None);
        Assert.True(await WaitAsync(() => !door.Connected.IsEmpty));

        // The guest's relay restarted and lost the token: it joins with the code; the first try voids the token, the retry gets in.
        await using (var plain = Client(w.NextGuest(), Key, Host))
        await using (var failed = plain.Open())
            await Assert.ThrowsAsync<IOException>(() => failed.ConnectAsync(CancellationToken.None));
        await using var again = Client(w.NextGuest(), Key, Host);
        await using var second = again.Open();
        await second.ConnectAsync(CancellationToken.None);
        Assert.True(await WaitAsync(() => door.Connected.Count == 2));

        // Neither key is right: it gives up instead of looking for another host.
        await using var wrong = new SteamClientTransport(new SteamRuntime(() => w.NextGuest(), () => true), "momi-mp/x", GameApps, Host,
            connectTimeout: TimeSpan.FromSeconds(5), spareKey: "momi-mp/y");
        await using var bad = wrong.Open();
        await Assert.ThrowsAsync<IOException>(() => bad.ConnectAsync(CancellationToken.None));
    }

    [Fact]
    public async Task WhileATokenIsPendingTheFirstTryIsCheckedAgainstItAndAWrongOneVoidsItSoTheCodeOpensTheDoorNext()
    {
        using var dir = new Scratch();
        var w = new World();
        await using var door = new InviteDoor(w.Host, dir.Dir);
        var token = await InviteGuest(w, dir);

        // The guest sits in role join with the right code when the host invites them: that Hello is checked against the token.
        await using (var transport = Client(w.Guest, Key, Host))
        await using (var link = transport.Open())
            await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));

        Assert.Null(door.Invites.TokenFor(Guest));                // only they could fail their own token: it is void, not a miss
        Assert.Empty(door.Connected);
        await using (var again = Client(w.NextGuest(), Key, Host))
        await using (var second = again.Open())
            await second.ConnectAsync(CancellationToken.None);     // the next reconnect with the code gets in
        Assert.True(await WaitAsync(() => door.Connected.Count == 1));

        await using var stale = Client(w.NextGuest(), RelayProtocol.KeyFor(token), Host);
        await using var third = stale.Open();
        await Assert.ThrowsAsync<IOException>(() => third.ConnectAsync(CancellationToken.None)); // the voided token is just a wrong key
    }

    [Fact]
    public async Task AFriendWithoutATokenStillNeedsTheCodeAndAnExpiredTokenFallsBackToIt()
    {
        using var dir = new Scratch();
        var w = new World();
        var clock = new Clock();
        await using var door = new InviteDoor(w.Host, dir.Dir, clock.Now);
        var other = w.Net.Add(3, "Other", SteamWire.GameAppId);
        w.Net.Befriend(w.Host, other);

        await using (var transport = Client(other, Key, Host))
        await using (var link = transport.Open())
            await link.ConnectAsync(CancellationToken.None);       // no invitation: the code, as before

        var token = await InviteGuest(w, dir, clock);
        clock.Add(PendingTokens.Life + TimeSpan.FromSeconds(1));
        await using (var wrong = Client(w.NextGuest(), RelayProtocol.KeyFor(token), Host))
        await using (var late = wrong.Open())
            await Assert.ThrowsAsync<IOException>(() => late.ConnectAsync(CancellationToken.None));
        await using var viaCode = Client(w.NextGuest(), Key, Host);
        await using var link2 = viaCode.Open();
        await link2.ConnectAsync(CancellationToken.None);
    }

    [Fact]
    public async Task AnInvitedFriendGetsOneFreeGuessThenFiveWrongTriesLockThemOutLikeWrongCodes()
    {
        using var dir = new Scratch();
        var w = new World();
        long now = 1_000_000;                                        // the guard rates Hellos per second: step past it so each try counts as a wrong code
        await using var door = new InviteDoor(w.Host, dir.Dir, guard: new HandshakeGuard(() => Interlocked.Read(ref now)));
        await InviteGuest(w, dir);

        for (var i = 0; i < 6; i++)                                  // the first voids the token and is not counted
        {
            Interlocked.Add(ref now, 1_500);
            await using var bad = Client(w.NextGuest(), "momi-mp/guess" + i, Host);
            await using var link = bad.Open();
            await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        }

        Interlocked.Add(ref now, 1_500);
        await using var good = Client(w.NextGuest(), Key, Host);
        await using var locked = good.Open();
        await Assert.ThrowsAsync<IOException>(() => locked.ConnectAsync(CancellationToken.None));
        Assert.Empty(door.Connected);
    }

    // The token must not show up in a log line either (the logger writes to the console).
    [Fact]
    public async Task TokenIsInNoLogLine()
    {
        using var dir = new Scratch();
        var w = new World();
        var sink = new StringWriter();
        var (oldOut, oldErr) = (Console.Out, Console.Error);
        Console.SetOut(TextWriter.Synchronized(sink));
        Console.SetError(TextWriter.Synchronized(sink));
        string token;
        try
        {
            await using var door = new InviteDoor(w.Host, dir.Dir);
            token = await InviteGuest(w, dir);
            await using var transport = Client(w.Guest, RelayProtocol.KeyFor(token), Host);
            await using var link = transport.Open();
            await link.ConnectAsync(CancellationToken.None);
            w.Host.InviteResult = false;
        }
        finally
        {
            Console.SetOut(oldOut);
            Console.SetError(oldErr);
        }

        Assert.Contains("[STEAM] Invited Max", sink.ToString());
        Assert.DoesNotContain(token, sink.ToString());
    }

    // ---- the guest: wait mode --------------------------------------------------------------------------

    static SteamInviteListener Listener(FakeSteamApi api, Scratch dir, InviteStore? store = null, Func<bool>? alive = null,
        Func<long>? clock = null) =>
        new(new SteamRuntime(() => api, alive ?? (() => true), clock), dir.Dir, store ?? new InviteStore());

    [Fact]
    public async Task JoinRequestFromTheHostBecomesAnInvitationFileWithoutTheToken()
    {
        using var dir = new Scratch();
        var w = new World();
        var store = new InviteStore();
        using var cts = new CancellationTokenSource();
        var run = Listener(w.Guest, dir, store).RunAsync(cts.Token);

        w.Guest.RaiseJoinRequested(Host, SteamInvite.Connect(Host, Token));
        Assert.True(await WaitAsync(() => dir.Has(SteamInviteListener.FileName)));

        var file = dir.Json(SteamInviteListener.FileName);
        Assert.Equal("Host", file.GetProperty("from").GetString());
        Assert.True(file.GetProperty("token").GetBoolean());
        Assert.DoesNotContain(Token, File.ReadAllText(dir.File(SteamInviteListener.FileName)));
        var entry = store.Get(file.GetProperty("seq").GetInt64());
        Assert.Equal((Host, Token), (entry!.Host, entry.Token));

        await cts.CancelAsync();
        await run;
        Assert.True(w.Guest.Disposed);                              // Steam is let go of when the wait ends
        Assert.False(dir.Has(SteamInviteListener.FileName));
    }

    [Fact]
    public async Task EveryWayInOnlyAsksTheGameAndJoinsNobodyUntilTheGameSaysJoin()
    {
        // Steam's overlay "Accept", "Join Game" in the friends list (both callback 337) and a cold start by Steam (launch line):
        // each only writes the question for the game; the guest sends nothing to the host and no join starts on its own.
        using var dir = new Scratch();
        var w = new World();
        w.Guest.LaunchLine = "-steam " + SteamInvite.Connect(Host, Token);
        using var cts = new CancellationTokenSource();
        var run = Listener(w.Guest, dir).RunAsync(cts.Token);
        Assert.True(await WaitAsync(() => dir.Has(SteamInviteListener.FileName)));
        w.Guest.RaiseJoinRequested(Host, SteamInvite.Connect(Host, Token));
        w.Guest.RaiseJoinRequested(Host, SteamInvite.Connect(Host));
        await Task.Delay(300);
        await cts.CancelAsync();
        await run;
        Assert.DoesNotContain(w.Net.Wire, m => m.From == Guest);

        await using var h = new AutoHarness();
        var seq = 4242L;
        await h.Write(new RelayControl { Mode = "off", Seq = 1, Steam = true, Invite = seq }, () => h.Waits == 1);
        await h.Write(new RelayControl { Mode = "off", Seq = 2, Steam = true, Invite = seq }, null);
        Assert.Empty(h.Invited);                                     // the number alone, without "join", joins nobody
        Assert.Equal(0, h.Clients);
    }

    [Fact]
    public async Task StaleInvitationFileOfAnEarlierRunIsDroppedWhenTheWaitStarts()
    {
        using var dir = new Scratch();
        var w = new World();
        File.WriteAllText(dir.File(SteamInviteListener.FileName), """{"seq":1,"from":"Host","token":false}""");
        using var cts = new CancellationTokenSource();
        var run = Listener(w.Guest, dir).RunAsync(cts.Token);

        Assert.True(await WaitAsync(() => !dir.Has(SteamInviteListener.FileName)));
        await cts.CancelAsync();
        await run;
    }

    [Theory]
    [InlineData("garbage")]
    [InlineData("momi1 76561198000000099")]                         // names someone other than the sender
    [InlineData("momi1 76561198000000001 short")]
    public async Task BadJoinRequestsAreDropped(string connect)
    {
        using var dir = new Scratch();
        var w = new World();
        using var cts = new CancellationTokenSource();
        var run = Listener(w.Guest, dir).RunAsync(cts.Token);

        w.Guest.RaiseJoinRequested(Host, connect);
        await WaitAsync(() => w.Guest.Pumps > 3);
        await Task.Delay(300);

        Assert.False(dir.Has(SteamInviteListener.FileName));
        await cts.CancelAsync();
        await run;
    }

    [Fact]
    public async Task JoinRequestFromSomeoneWhoIsNotAFriendIsDropped()
    {
        using var dir = new Scratch();
        var w = new World();
        var stranger = w.Net.Add(50, "Stranger");
        using var cts = new CancellationTokenSource();
        var run = Listener(w.Guest, dir).RunAsync(cts.Token);

        w.Guest.RaiseJoinRequested(stranger.MyId, SteamInvite.Connect(stranger.MyId));
        await Task.Delay(500);

        Assert.False(dir.Has(SteamInviteListener.FileName));
        await cts.CancelAsync();
        await run;
    }

    [Fact]
    public async Task LaunchLineOfAColdStartIsAnInvitationOnceOnly()
    {
        using var dir = new Scratch();
        var w = new World();
        w.Guest.LaunchLine = $"game.exe momi1 {Host}";
        var store = new InviteStore();
        using var cts = new CancellationTokenSource();
        var run = Listener(w.Guest, dir, store).RunAsync(cts.Token);

        Assert.True(await WaitAsync(() => dir.Has(SteamInviteListener.FileName)));
        var first = dir.Json(SteamInviteListener.FileName);
        Assert.False(first.GetProperty("token").GetBoolean());
        await cts.CancelAsync();
        await run;

        // The same game run, a later wait session (Steam box toggled): the answered invitation does not come back.
        using var again = new CancellationTokenSource();
        var second = Listener(w.Guest, dir, store).RunAsync(again.Token);
        await Task.Delay(500);
        Assert.False(dir.Has(SteamInviteListener.FileName));
        await again.CancelAsync();
        await second;
    }

    [Fact]
    public async Task WaitModeTouchesSteamOnlyWhileTheGameShowsLifeAndLetsGoAfterwards()
    {
        using var dir = new Scratch();
        var w = new World();
        var created = 0;
        var alive = false;
        var clock = new Clock();
        var runtime = new SteamRuntime(() => { created++; return w.Guest; }, () => alive, clock.Now, grace: TimeSpan.FromSeconds(60), retryAfter: TimeSpan.FromMilliseconds(1));
        using var cts = new CancellationTokenSource();
        var run = new SteamInviteListener(runtime, dir.Dir, new InviteStore()).RunAsync(cts.Token);

        await Task.Delay(300);
        Assert.Equal(0, created);                                    // no sign of the game: no Steam

        alive = true;
        clock.Add(TimeSpan.FromSeconds(5));
        Assert.True(await WaitAsync(() => created == 1));

        alive = false;
        clock.Add(TimeSpan.FromSeconds(2));                          // lets the next alive check run
        await Task.Delay(300);
        clock.Add(TimeSpan.FromSeconds(120));
        Assert.True(await WaitAsync(() => w.Guest.Disposed));

        await cts.CancelAsync();
        await run;
    }

    [Fact]
    public async Task WaitModeTellsTheGameWhetherInvitationsCanArrive()
    {
        using var dir = new Scratch();
        var w = new World();
        var alive = false;
        var reporter = new StatusReporter(dir.Dir);
        var runtime = new SteamRuntime(() => w.Guest, () => alive, retryAfter: TimeSpan.FromMilliseconds(1));
        using var cts = new CancellationTokenSource();
        var run = new SteamInviteListener(runtime, dir.Dir, new InviteStore(), reporter).RunAsync(cts.Token);
        async Task<string?> Detail()
        {
            await reporter.WriteOnceAsync(CancellationToken.None);
            return dir.Json("mp_status.json").GetProperty("detail").GetString();
        }

        Assert.True(await WaitAsync(() => Detail().Result == "steam_off"));     // no Steam: the guest should start it
        alive = true;
        Assert.True(await WaitAsync(() => Detail().Result == "steam_waiting")); // Steam up: invitations can arrive
        Assert.Equal("off", dir.Json("mp_status.json").GetProperty("role").GetString());

        await cts.CancelAsync();
        await run;
    }

    [Fact]
    public void GameAliveCountsTheModsHeartbeatFileAndNothingStale()
    {
        using var dir = new Scratch();
        var alive = SteamSetup.GameAlive(dir.Dir);

        Assert.False(alive());
        File.WriteAllText(dir.File("mp_alive"), "1");
        Assert.True(alive());
        File.SetLastWriteTimeUtc(dir.File("mp_alive"), DateTime.UtcNow.AddMinutes(-5));
        Assert.False(alive());
    }

    // ---- AutoRelay: wait mode and invited joins --------------------------------------------------------------

    sealed class AutoHarness : IAsyncDisposable
    {
        readonly string _dir = Directory.CreateTempSubdirectory("momi-auto-invite").FullName;
        readonly CancellationTokenSource _cts = new(TimeSpan.FromSeconds(20));
        readonly Task _run;
        public RelayControl? Control;
        public int Waits, Clients;
        public readonly List<long> Invited = [];
        public readonly List<CancellationToken> Tokens = [];

        public AutoHarness(bool wait = true)
        {
            var auto = new AutoRelay(7777, _dir, Path.Combine(_dir, "remote.json"), new StatusReporter(_dir),
                (_, _) => Task.FromResult(Control),
                (_, _, _, token) => Until(token),
                (_, _, _, token) => { Clients++; Tokens.Add(token); return Until(token); },
                null,
                wait ? token => { Waits++; Tokens.Add(token); return Until(token); } : null,
                (invite, _, _, token) => { Invited.Add(invite); Tokens.Add(token); return Until(token); });
            _run = auto.RunAsync(_cts.Token);
        }

        static Task<int> Until(CancellationToken token) => Task.Delay(Timeout.Infinite, token).ContinueWith(_ => 0);

        public async Task Write(RelayControl control, Func<bool>? done)
        {
            Control = control;
            for (var i = 0; done is not null && i < 200 && !done(); i++)
                await Task.Delay(25);
            await Task.Delay(150);
        }

        public async ValueTask DisposeAsync()
        {
            await _cts.CancelAsync();
            await _run;
            Directory.Delete(_dir, true);
        }
    }

    [Fact]
    public async Task AutoRelayWaitsForInvitationsOnlyWithRoleOffAndTheSteamBoxAndKeepsWaitingOnAReWrite()
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = "off", Seq = 1 }, null);
        Assert.Equal(0, h.Waits);                                    // no Steam box: nothing waits

        await h.Write(new RelayControl { Mode = "off", Seq = 2, Steam = true }, () => h.Waits == 1);
        await h.Write(new RelayControl { Mode = "off", Seq = 3, Steam = true }, null);
        Assert.Equal(1, h.Waits);
        Assert.False(h.Tokens[0].IsCancellationRequested);

        await h.Write(new RelayControl { Mode = "off", Seq = 4, Steam = false }, () => h.Tokens[0].IsCancellationRequested);
        Assert.True(h.Tokens[0].IsCancellationRequested);            // the box off: Steam is let go of
    }

    [Fact]
    public async Task AutoRelayEndsTheWaitBeforeAnInvitedJoinStartsAndPassesTheInvitationNumber()
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = "off", Seq = 1, Steam = true }, () => h.Waits == 1);

        await h.Write(new RelayControl { Mode = "join", Seq = 2, Steam = true, Invite = 4242 }, () => h.Invited.Count == 1);

        Assert.True(h.Tokens[0].IsCancellationRequested);
        Assert.Equal([4242L], h.Invited);
        Assert.Equal(0, h.Clients);
    }

    [Fact]
    public async Task AutoRelayJoinsTheOldWayWithoutAnInvitationNumber()
    {
        await using var h = new AutoHarness();
        await h.Write(new RelayControl { Mode = "join", Seq = 1, Steam = true }, () => h.Clients == 1);
        await h.Write(new RelayControl { Mode = "join", Seq = 2, Steam = true }, null);

        Assert.Equal(1, h.Clients);
        Assert.Empty(h.Invited);
    }

    [Fact]
    public void ControlFileReadsTheInvitationNumberOnlyWhenItIsAPositiveNumber()
    {
        Assert.Equal(12, JsonSerializer.Deserialize<RelayControl>("""{"mode":"join","invite":12.0}""")!.Invite);
        Assert.Null(JsonSerializer.Deserialize<RelayControl>("""{"mode":"join"}""")!.Invite);
        Assert.Null(JsonSerializer.Deserialize<RelayControl>("""{"mode":"join","invite":0}""")!.Invite);
        Assert.Null(JsonSerializer.Deserialize<RelayControl>("""{"mode":"join","invite":"x"}""")!.Invite);
    }
}
