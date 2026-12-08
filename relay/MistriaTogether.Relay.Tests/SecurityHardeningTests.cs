using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Channels;
using LiteNetLib;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

/// <summary>The handshake guard: rate, escalating lockouts, host-wide lock, bounded memory. Time is a fake clock.</summary>
[Collection("Console")] // one test reads the console
public sealed class HandshakeGuardTests
{
    const string Who = "steam:1", Other = "steam:2";

    sealed class Clock { public long Now; public long Read() => Now; }

    static (HandshakeGuard Guard, Clock Clock) NewGuard()
    {
        var clock = new Clock();
        return (new HandshakeGuard(clock.Read), clock);
    }

    static void Miss(HandshakeGuard guard, Clock clock, string sender, int times)
    {
        for (var i = 0; i < times; i++)
        {
            clock.Now += 1_001; // inside the rate, so only the lockout can answer
            Assert.Equal(GuardVerdict.Allow, guard.Begin(sender));
            guard.Failed(sender);
        }
    }

    [Fact]
    public void BurstIsTwoThenOneMorePerSecond()
    {
        var (guard, clock) = NewGuard();
        Assert.Equal(GuardVerdict.Allow, guard.Begin(Who));
        Assert.Equal(GuardVerdict.Allow, guard.Begin(Who));
        Assert.Equal(GuardVerdict.Drop, guard.Begin(Who));
        clock.Now += 999;
        Assert.Equal(GuardVerdict.Drop, guard.Begin(Who));
        clock.Now += 2;
        Assert.Equal(GuardVerdict.Allow, guard.Begin(Who));
    }

    [Fact]
    public void AMissGivesNothingBackToTheRate()
    {
        var (guard, _) = NewGuard();
        guard.Begin(Who);
        guard.Begin(Who);
        guard.Failed(Who);
        Assert.Equal(GuardVerdict.Drop, guard.Begin(Who)); // the old guard forgot the Hello on Bye or Auth
    }

    [Fact]
    public void AllSendersTogetherShareTheHostWideCap()
    {
        var (guard, clock) = NewGuard();
        var allowed = Enumerable.Range(0, 100).Count(i => guard.Begin("udp:10.0.0." + i) == GuardVerdict.Allow);
        Assert.Equal(HandshakeGuard.HostBurst, allowed);
        clock.Now += HandshakeGuard.HostRefillMs;
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:10.0.1.1"));
        Assert.Equal(GuardVerdict.Drop, guard.Begin("udp:10.0.1.2"));
    }

    [Fact]
    public void FiveMissesLockASenderAndTheLockoutsGrowToAnHourAndStay()
    {
        var (guard, clock) = NewGuard();
        foreach (var lockMs in new long[] { 30_000, 120_000, 600_000, 3_600_000, 3_600_000 })
        {
            Miss(guard, clock, Who, HandshakeGuard.MaxMisses);
            clock.Now += 1_001;
            Assert.Equal(GuardVerdict.Refuse, guard.Begin(Who));
            clock.Now += lockMs - 2_000;
            Assert.Equal(GuardVerdict.Refuse, guard.Begin(Who)); // still locked just before the end
            clock.Now += 1_500;
            Assert.Equal(GuardVerdict.Allow, guard.Begin(Who)); // and free just after it
        }
    }

    // The host's log says once that a sender is locked out (lab 06.12.2026: a lockout was invisible), never per attempt.
    [Fact]
    public void ALockoutIsLoggedOnceWithoutTheAttempts()
    {
        var (guard, clock) = NewGuard();
        var sink = new StringWriter();
        var oldErr = Console.Error;
        Console.SetError(TextWriter.Synchronized(sink));
        try
        {
            Miss(guard, clock, "udp:192.0.2.7", HandshakeGuard.MaxMisses - 1);
            Assert.DoesNotContain("locked out", sink.ToString());
            Miss(guard, clock, "udp:192.0.2.7", 1);
        }
        finally { Console.SetError(oldErr); }
        var lines = sink.ToString().Split('\n').Where(l => l.Contains("locked out")).ToList();
        Assert.Single(lines);
        Assert.Contains("udp:192.0.2.7 locked out for 30 s", lines[0]);
    }

    [Fact]
    public void ALockoutIsPerSenderAndSurvivesTheSenderComingBack()
    {
        var (guard, clock) = NewGuard();
        Miss(guard, clock, Who, HandshakeGuard.MaxMisses);
        clock.Now += 1_001;
        Assert.Equal(GuardVerdict.Allow, guard.Begin(Other));
        // "Coming back" (a new connection, a new Hello) is just another Begin on the same guard: nothing was reset.
        for (var i = 0; i < 5; i++)
        {
            clock.Now += 1_001;
            Assert.Equal(GuardVerdict.Refuse, guard.Begin(Who));
        }
    }

    [Fact]
    public void AProvenCodeEndsTheSendersRoundsAndTheHostLock()
    {
        var (guard, clock) = NewGuard();
        Miss(guard, clock, Who, HandshakeGuard.MaxMisses);
        clock.Now += 31_000;
        guard.Succeeded(Who);
        Miss(guard, clock, Who, HandshakeGuard.MaxMisses);
        clock.Now += 1_001;
        Assert.Equal(GuardVerdict.Refuse, guard.Begin(Who));
        clock.Now += 31_000; // back to the first, 30 s round (it would be 2 min without the reset)
        Assert.Equal(GuardVerdict.Allow, guard.Begin(Who));
    }

    [Fact]
    public void MissesExpireAfterTheWindow()
    {
        var (guard, clock) = NewGuard();
        Miss(guard, clock, Who, HandshakeGuard.MaxMisses - 1);
        clock.Now += HandshakeGuard.MissWindowMs + 1;
        Miss(guard, clock, Who, 1);
        clock.Now += 1_001;
        Assert.Equal(GuardVerdict.Allow, guard.Begin(Who));
    }

    [Fact]
    public void ManySendersMissingLockTheWholeHostEscalatingUntilACodeIsProven()
    {
        var (guard, clock) = NewGuard();
        void Spread(int from)
        {
            for (var i = 0; i < HandshakeGuard.HostMissLimit; i++)
            {
                clock.Now += HandshakeGuard.HostRefillMs + 1; // 4 misses each at most, so no sender lock gets in the way
                var sender = "udp:" + (from + i % 5); // round robin: 4 misses each, and each sender stays inside its own rate
                Assert.Equal(GuardVerdict.Allow, guard.Begin(sender));
                guard.Failed(sender);
            }
        }
        Spread(0);
        Assert.Equal(GuardVerdict.Drop, guard.Begin("udp:fresh")); // silent for everyone
        clock.Now += 31_000;
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:fresh"));

        Spread(100); // the second time the lock is 2 min
        clock.Now += 31_000;
        Assert.Equal(GuardVerdict.Drop, guard.Begin("udp:fresh"));
        clock.Now += 100_000;
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:fresh"));

        Spread(200);
        guard.Succeeded("udp:friend"); // a proven code ends the host lock at once
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:another"));
    }

    [Fact]
    public void ASlowSpreadGuesserStayingUnderTheFastLimitStillLocksTheHost()
    {
        var (guard, clock) = NewGuard();
        // 10 wrong codes a minute from ever new addresses: far under 20 a minute, and no sender gets near its own 5.
        for (var i = 0; i < HandshakeGuard.HostSlowMissLimit; i++)
        {
            clock.Now += 6_000;
            Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:slow" + i));
            guard.Failed("udp:slow" + i);
        }
        clock.Now += 1_001;
        Assert.Equal(GuardVerdict.Drop, guard.Begin("udp:fresh"));
        clock.Now += 31_000;
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:fresh"));
    }

    [Fact]
    public void TheSenderTableIsBoundedAndKeepsSendersWithMissesForAnHour()
    {
        var clock = new Clock();
        var guard = new HandshakeGuard(clock.Read, maxSenders: 8);
        for (var i = 0; i < 8; i++)
        {
            clock.Now += 6_000; // inside every rate; 8 misses stay far under the host limits
            Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:" + i));
            guard.Failed("udp:" + i);
        }
        clock.Now += 6_000;
        Assert.Equal(GuardVerdict.Drop, guard.Begin("udp:one-too-many")); // full of senders with a miss: they stay
        clock.Now += HandshakeGuard.ForgetAfterMs + 1;
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:one-too-many"));
    }

    [Fact]
    public void AFloodOfForgedAddressesCannotFillTheTableForAnHour()
    {
        var clock = new Clock();
        var guard = new HandshakeGuard(clock.Read, maxSenders: 8);
        for (var i = 0; i < 8; i++)
        {
            clock.Now += HandshakeGuard.HostRefillMs;
            Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:forged" + i));
        }
        clock.Now += HandshakeGuard.HostRefillMs;
        Assert.Equal(GuardVerdict.Drop, guard.Begin("udp:friend")); // still inside the idle time of the forged ones
        clock.Now += HandshakeGuard.IdleFreshMs + 1;
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:friend")); // they cost nothing to forget (their buckets are full again)
    }

    [Fact]
    public void ALockedSenderIsNotForgottenToMakeRoom()
    {
        var clock = new Clock();
        var guard = new HandshakeGuard(clock.Read, maxSenders: 8);
        Miss(guard, clock, Who, HandshakeGuard.MaxMisses);
        for (var i = 1; i < 8; i++)
        {
            clock.Now += HandshakeGuard.HostRefillMs;
            guard.Begin("udp:" + i);
        }
        clock.Now += HandshakeGuard.IdleFreshMs; // the fresh ones may go now; the locked one is still locked and stays
        Assert.Equal(GuardVerdict.Allow, guard.Begin("udp:new"));
        Assert.Equal(GuardVerdict.Refuse, guard.Begin(Who));
    }
}

public sealed class UdpSenderKeyTests
{
    [Theory]
    [InlineData("203.0.113.7", "udp:203.0.113.7")]
    [InlineData("::ffff:203.0.113.7", "udp:203.0.113.7")]
    [InlineData("2001:db8:1:2:aaaa:bbbb:cccc:dddd", "udp:2001:db8:1:2::")]
    [InlineData("2001:db8:1:2:1:2:3:4", "udp:2001:db8:1:2::")]
    public void AnAddressIsKeyedByItsIPv4AddressOrItsIPv6Network(string address, string key) =>
        Assert.Equal(key, RelayListener.SenderOf(IPAddress.Parse(address)));

    [Fact]
    public void OtherIPv6NetworksAreOtherSenders() =>
        Assert.NotEqual(RelayListener.SenderOf(IPAddress.Parse("2001:db8:1:2::1")), RelayListener.SenderOf(IPAddress.Parse("2001:db8:1:3::1")));
}

public sealed class WrongCodeTallyTests
{
    [Fact]
    public void ABlockedHostIsAskedNoMoreUntilItAcceptsUs()
    {
        var tally = new WrongCodeTally();
        Assert.False(tally.Record(7));
        Assert.False(tally.Record(7));
        Assert.False(tally.IsBlocked(7));
        Assert.True(tally.Record(7));
        Assert.True(tally.IsBlocked(7));
        Assert.False(tally.IsBlocked(8));
        Assert.Equal(new ulong[] { 7 }, tally.Blocked());
        tally.Clear(7);
        Assert.False(tally.IsBlocked(7));
        Assert.Empty(tally.Blocked());
    }
}

public sealed class CodePolicyTests
{
    [Theory]
    [InlineData(null, false)]
    [InlineData("", false)]
    [InlineData("   ", false)]
    [InlineData("momi-mp", false)] // the default key spelled out
    [InlineData("MOMI-MP", false)]
    [InlineData("abc", true)]
    [InlineData("a1b2-c3d4-e5f6", true)]
    public void AnEmptyOrDefaultCodeIsNotUsable(string? code, bool usable) => Assert.Equal(usable, RelayProtocol.IsUsableCode(code));

    [Theory]
    [InlineData(null, true)]
    [InlineData("", true)]
    [InlineData("secret", true)]
    [InlineData("123456789", true)] // 9 characters
    [InlineData("aaaaaaaaaaaa", true)] // long but one character
    [InlineData("abababababab", true)] // few different characters
    [InlineData("k7m2-q9xr-t4vw", false)]
    [InlineData("correct-horse-battery-staple", false)]
    public void ShortOrSimpleCodesAreWeak(string? code, bool weak) => Assert.Equal(weak, RelayProtocol.IsWeakCode(code));

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("momi-mp")]
    public async Task HostAndJoinerRefuseToRunWithoutACode(string? code)
    {
        var dir = Directory.CreateTempSubdirectory("momi-code-").FullName;
        try
        {
            var hostDir = Directory.CreateDirectory(Path.Combine(dir, "host")).FullName;
            var hostStatus = new StatusReporter(hostDir);
            var host = new RelayHost(0, hostDir, Path.Combine(hostDir, "out.json"), Path.Combine(hostDir, "remote.json"), hostStatus, code);
            Assert.Equal(1, await host.RunAsync(CancellationToken.None));
            await hostStatus.WriteOnceAsync(CancellationToken.None);
            Assert.Contains("code_needed", File.ReadAllText(Path.Combine(hostDir, "mp_status.json")));

            var clientDir = Directory.CreateDirectory(Path.Combine(dir, "client")).FullName;
            var clientStatus = new StatusReporter(clientDir);
            var client = new RelayClient("127.0.0.1", 1, clientDir, Path.Combine(clientDir, "out.json"), Path.Combine(clientDir, "remote.json"), clientStatus, code);
            Assert.Equal(1, await client.RunAsync(CancellationToken.None));
            await clientStatus.WriteOnceAsync(CancellationToken.None);
            Assert.Contains("code_needed", File.ReadAllText(Path.Combine(clientDir, "mp_status.json")));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public async Task AnInvitedJoinerWithoutACodeStillTriesToConnect()
    {
        var dir = Directory.CreateTempSubdirectory("momi-invcode-").FullName;
        try
        {
            var transport = new RefusedTransport();
            var reporter = new StatusReporter(dir);
            var client = new RelayClient("127.0.0.1", 1, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), reporter, "", transport, tokenKey: true);
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            await client.RunAsync(cts.Token);
            Assert.Equal(1, transport.Opened);
            await reporter.WriteOnceAsync(CancellationToken.None);
            Assert.DoesNotContain("code_needed", File.ReadAllText(Path.Combine(dir, "mp_status.json")));
        }
        finally { Directory.Delete(dir, true); }
    }

    sealed class RefusedLink : IClientLink
    {
        public ChannelReader<RelayPacket> Incoming => Channel.CreateUnbounded<RelayPacket>().Reader;
        public string? Failure => "wrong_code";
        public bool Final => true;
        public Task<IRelayPeer> ConnectAsync(CancellationToken ct) => throw new IOException("refused");
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }

    sealed class RefusedTransport : IClientTransport
    {
        public int Opened;
        public IClientLink Open()
        {
            Opened++;
            return new RefusedLink();
        }
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }

    [Fact]
    public async Task JoinerStopsRetryingOnceTheLinkIsFinal()
    {
        var dir = Directory.CreateTempSubdirectory("momi-final-").FullName;
        try
        {
            var transport = new RefusedTransport();
            var reporter = new StatusReporter(dir);
            var client = new RelayClient("127.0.0.1", 1, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), reporter, "a-usable-code", transport);
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            Assert.Equal(1, await client.RunAsync(cts.Token));
            Assert.Equal(1, transport.Opened);
            await reporter.WriteOnceAsync(CancellationToken.None);
            var status = File.ReadAllText(Path.Combine(dir, "mp_status.json"));
            Assert.Contains("wrong_code", status);
        }
        finally { Directory.Delete(dir, true); }
    }
}

/// <summary>The UDP door end to end over loopback on a free port (never the game's), with a fake clock on the host.</summary>
public sealed class UdpHandshakeTests : IDisposable
{
    const string Code = "udp-test-code-5e2a";
    long _now;
    readonly Func<long> _clock;
    readonly CancellationTokenSource _stop = new();
    readonly ConcurrentQueue<IRelayPeer> _connected = new();
    readonly ConcurrentQueue<RelayPacket> _received = new();
    readonly RelayListener _listener;
    readonly NetManager _host;
    readonly Task _poll;
    volatile bool _room = true;

    public UdpHandshakeTests()
    {
        _clock = () => Interlocked.Read(ref _now);
        _listener = new RelayListener(RelayProtocol.KeyFor(Code), (p, _) => _connected.Enqueue(p), (_, packet) => _received.Enqueue(packet),
            (_, _) => { }, hasRoom: () => _room, guard: new HandshakeGuard(_clock), clock: _clock);
        _host = new NetManager(_listener);
        Assert.True(_host.Start(IPAddress.Loopback, IPAddress.IPv6None, 0));
        _poll = Task.Run(async () =>
        {
            while (!_stop.IsCancellationRequested)
            {
                _host.PollEvents();
                _listener.Tick();
                await Task.Delay(5);
            }
        });
    }

    int Port => _host.LocalPort;
    void Advance(long ms) => Interlocked.Add(ref _now, ms);

    public void Dispose()
    {
        _stop.Cancel();
        _poll.Wait(2000);
        _host.Stop();
    }

    static async Task<bool> WaitAsync(Func<bool> condition, int ms = 5000)
    {
        for (var waited = 0; waited < ms; waited += 5)
        {
            if (condition())
                return true;
            await Task.Delay(5);
        }
        return condition();
    }

    async Task<(string? Failure, bool Connected)> JoinAsync(string code, int port = 0, WrongCodeTally? tally = null)
    {
        Advance(1_001); // one attempt a second is inside every limit
        await using var link = new LiteNetClientLink("127.0.0.1", port == 0 ? Port : port, RelayProtocol.KeyFor(code), tally);
        try
        {
            await link.ConnectAsync(CancellationToken.None);
            return (null, true);
        }
        catch (IOException)
        {
            return (link.Failure, false);
        }
    }

    [Fact]
    public async Task TheRightCodeConnectsAndTheWrongOneIsToldSo()
    {
        Assert.Equal((null, true), await JoinAsync(Code));
        Assert.True(await WaitAsync(() => _connected.Count == 1));
        Assert.Equal(("wrong_code", false), await JoinAsync("not-the-code-1234"));
        Assert.Single(_connected);
    }

    [Fact]
    public async Task ARoomWithNoSpaceSaysSessionFull()
    {
        _room = false;
        Assert.Equal(("session_full", false), await JoinAsync(Code));
        Assert.Empty(_connected);
    }

    [Fact]
    public async Task TheCodeNeverCrossesTheWireNotEvenItsHash()
    {
        await using var tap = new UdpTap(Port);
        Assert.Equal((null, true), await JoinAsync(Code, tap.Port));
        Assert.Equal(("wrong_code", false), await JoinAsync("another-wrong-code", tap.Port));
        Assert.NotEmpty(tap.Seen);
        foreach (var secret in new[] { Code, RelayProtocol.KeyFor(Code), "another-wrong-code", RelayProtocol.KeyFor("another-wrong-code") })
            foreach (var bytes in new[] { Encoding.UTF8.GetBytes(secret), SHA256.HashData(Encoding.UTF8.GetBytes(secret)) })
                Assert.DoesNotContain(tap.Seen, datagram => datagram.AsSpan().IndexOf(bytes) >= 0);
    }

    [Fact]
    public async Task ARequestWithoutTheCurrentVersionIsRefusedAsAnotherVersion()
    {
        // What an old joiner sends: the key with the code in it, in clear text.
        Assert.Equal("version_mismatch", await RawConnectResultAsync(RelayProtocol.KeyFor(Code)));
        Assert.Equal("version_mismatch", await RawConnectResultAsync("momi-mp-udp/1"));
        Assert.Empty(_connected);
    }

    async Task<string?> RawConnectResultAsync(string version)
    {
        Advance(1_001);
        var events = new EventBasedNetListener();
        string? key = null;
        var done = false;
        events.PeerDisconnectedEvent += (_, info) => { key = RelayListener.StatusKeyFor(info); done = true; };
        var net = new NetManager(events);
        net.Start();
        net.Connect("127.0.0.1", Port, version);
        Assert.True(await WaitAsync(() => { net.PollEvents(); return done; }));
        net.Stop();
        return key;
    }

    /// <summary>Connects with the current version (from this local address) and says whether the host let the connection in within a moment.</summary>
    async Task<bool> GetsInAsync(List<NetManager> nets, List<NetPeer> peers, string from = "127.0.0.1")
    {
        var net = new NetManager(new EventBasedNetListener());
        Assert.True(net.Start(IPAddress.Parse(from), IPAddress.IPv6None, 0));
        nets.Add(net);
        peers.Add(net.Connect("127.0.0.1", Port, RelayProtocol.UdpVersion));
        var peer = peers[^1];
        return await WaitAsync(() => { nets.ForEach(n => n.PollEvents()); return peer.ConnectionState == ConnectionState.Connected; }, 700);
    }

    [Fact]
    public async Task ARequestFloodFromOneAddressGetsNoAnswerAtAll()
    {
        // No time passes: the third request from 127.0.0.1 is over the burst of two.
        List<NetManager> nets = [];
        List<NetPeer> peers = [];
        var results = new List<bool>();
        for (var i = 0; i < 4; i++)
            results.Add(await GetsInAsync(nets, peers));
        Assert.Equal(new[] { true, true, false, false }, results);
        Assert.Equal(2, _listener.PendingCount);
        nets.ForEach(n => n.Stop());
    }

    [Fact]
    public async Task FiveWrongCodesLockOutThatAddressEvenForTheRightCodeAndThenItEnds()
    {
        for (var i = 0; i < HandshakeGuard.MaxMisses; i++)
            Assert.Equal(("wrong_code", false), await JoinAsync("guess-" + i));
        Advance(1_001);
        List<NetManager> nets = [];
        List<NetPeer> peers = [];
        Assert.False(await GetsInAsync(nets, peers)); // locked: not even a connection, so no hashing is spent on it
        Assert.Empty(_connected);
        nets.ForEach(n => n.Stop());
        Advance(31_000);
        Assert.Equal((null, true), await JoinAsync(Code));
    }

    [Fact]
    public async Task AJoinerWhoNeverProvesTheCodeIsLetGoAfterTheHandshakeTime()
    {
        Advance(1_001);
        var events = new EventBasedNetListener();
        var closed = false;
        events.PeerDisconnectedEvent += (_, _) => closed = true;
        var net = new NetManager(events);
        net.Start();
        net.Connect("127.0.0.1", Port, RelayProtocol.UdpVersion);
        Assert.True(await WaitAsync(() => { net.PollEvents(); return _listener.PendingCount == 1; }));
        Advance(RelayListener.HandshakeMs - 1);
        await Task.Delay(100);
        Assert.Equal(1, _listener.PendingCount);
        Advance(2);
        Assert.True(await WaitAsync(() => { net.PollEvents(); return closed && _listener.PendingCount == 0; }));
        Assert.Empty(_connected);
        net.Stop();
    }

    [Fact]
    public async Task OnlyEightConnectionsMayHoldASlotWithoutProvingTheCode()
    {
        List<NetManager> nets = [];
        List<NetPeer> peers = [];
        for (var i = 0; i < 8; i++)
        {
            Advance(1_001); // inside the rate, so only the cap can say no
            Assert.True(await GetsInAsync(nets, peers, "127.0.0." + (2 + i / 2))); // two per address
        }
        Advance(1_001);
        Assert.False(await GetsInAsync(nets, peers, "127.0.0.9"));
        Assert.Equal(8, _listener.PendingCount);
        nets.ForEach(n => n.Stop());
    }

    [Fact]
    public async Task OneAddressCannotHoldMoreThanTwoSlotsEvenWithinItsRate()
    {
        List<NetManager> nets = [];
        List<NetPeer> peers = [];
        Assert.True(await GetsInAsync(nets, peers, "127.0.0.2"));
        Advance(1_001);
        Assert.True(await GetsInAsync(nets, peers, "127.0.0.2"));
        Advance(1_001); // the bucket has a token again, but the address already holds two slots that never proved the code
        Assert.False(await GetsInAsync(nets, peers, "127.0.0.2"));
        Assert.True(await GetsInAsync(nets, peers, "127.0.0.3")); // others are not affected
        Assert.True(await WaitAsync(() => _listener.PendingCount == 3));
        nets.ForEach(n => n.Stop());
    }

    [Fact]
    public async Task OutOfTurnPacketsBeforeTheCodeIsProvenEndTheConnection()
    {
        Advance(1_001);
        var events = new EventBasedNetListener();
        var closed = false;
        events.PeerDisconnectedEvent += (_, _) => closed = true;
        var net = new NetManager(events);
        net.Start();
        var peer = net.Connect("127.0.0.1", Port, RelayProtocol.UdpVersion);
        Assert.True(await WaitAsync(() => { net.PollEvents(); return peer.ConnectionState == ConnectionState.Connected; }));
        peer.Send([1, (byte)'{', (byte)'}'], DeliveryMethod.ReliableOrdered); // a relay packet without the handshake first
        Assert.True(await WaitAsync(() => { net.PollEvents(); return closed; }));
        Assert.Empty(_received);
        Assert.Empty(_connected);
        net.Stop();
    }

    /// <summary>A UDP forwarder on loopback that keeps a copy of every datagram, both ways.</summary>
    sealed class UdpTap : IAsyncDisposable
    {
        readonly UdpClient _front = new(new IPEndPoint(IPAddress.Loopback, 0)), _back = new(new IPEndPoint(IPAddress.Loopback, 0));
        readonly IPEndPoint _host;
        readonly CancellationTokenSource _stop = new();
        readonly Task _a, _b;
        IPEndPoint? _client;
        public readonly ConcurrentQueue<byte[]> Seen = new();
        public int Port => ((IPEndPoint)_front.Client.LocalEndPoint!).Port;

        public UdpTap(int hostPort)
        {
            _host = new IPEndPoint(IPAddress.Loopback, hostPort);
            _a = Task.Run(async () =>
            {
                while (!_stop.IsCancellationRequested)
                    try
                    {
                        var got = await _front.ReceiveAsync(_stop.Token);
                        _client = got.RemoteEndPoint;
                        Seen.Enqueue(got.Buffer);
                        await _back.SendAsync(got.Buffer, _host);
                    }
                    catch (Exception) when (_stop.IsCancellationRequested) { }
                    catch (SocketException) { }
            });
            _b = Task.Run(async () =>
            {
                while (!_stop.IsCancellationRequested)
                    try
                    {
                        var got = await _back.ReceiveAsync(_stop.Token);
                        Seen.Enqueue(got.Buffer);
                        if (_client is { } client)
                            await _front.SendAsync(got.Buffer, client);
                    }
                    catch (Exception) when (_stop.IsCancellationRequested) { }
                    catch (SocketException) { }
            });
        }

        public async ValueTask DisposeAsync()
        {
            await _stop.CancelAsync();
            _front.Dispose();
            _back.Dispose();
            await Task.WhenAll(_a, _b).WaitAsync(TimeSpan.FromSeconds(2)).ConfigureAwait(false);
        }
    }
}
