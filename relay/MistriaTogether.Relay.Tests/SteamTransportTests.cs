using System.Collections.Concurrent;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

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

        public HostHarness(FakeSteamApi api, string key = Key, TimeSpan? idle = null, ulong? pinned = null, Func<long>? clock = null, HandshakeGuard? guard = null)
        {
            var listener = new SteamHostListener(new SteamRuntime(() => api, () => true), pinned, clock, idle);
            _run = listener.RunAsync(new PeerEvents((p, _) => Connected.Enqueue(p), (_, pk) => Received.Enqueue(pk), (_, c) => Disconnected.Enqueue(c), null, guard),
                key, () => Room, _cts.Token);
        }

        public async ValueTask DisposeAsync()
        {
            await _cts.CancelAsync();
            await _run;
        }
    }

    static SteamClientTransport Client(FakeSteamApi api, string key = Key, TimeSpan? connect = null, TimeSpan? idle = null,
        ulong? partner = null, SteamPartnerPin? pin = null) =>
        new(new SteamRuntime(() => api, () => true), key, GameApps, partner, connectTimeout: connect ?? TimeSpan.FromSeconds(5),
            idleTimeout: idle, pin: pin);

    /// <summary>Host 1 and 3 (both in the game) and the joiner 2, all friends; joins the first friend in the list first.</summary>
    sealed class Trio
    {
        public readonly FakeSteamNetwork Net = new();
        public readonly FakeSteamApi A, B, Joiner;

        public Trio()
        {
            A = Net.Add(1, "A", SteamWire.GameAppId);
            Joiner = Net.Add(2, "Joiner", SteamWire.GameAppId);
            B = Net.Add(3, "B", SteamWire.GameAppId);
            Net.Befriend(A, Joiner);
            Net.Befriend(B, Joiner);
        }
    }

    /// <summary>A hand-driven end of the link: speaks the handshake step by step, so tests can replay and talk out of turn.</summary>
    sealed class RawPeer(FakeSteamApi api, ulong other)
    {
        readonly Queue<byte[]> _inbox = new();
        public readonly List<byte[]> Sent = [], Got = [];

        public void Send(byte[] data)
        {
            Sent.Add(data);
            api.Send(other, data);
        }

        public async Task<byte[]?> NextAsync(int ms = 3000)
        {
            for (var waited = 0; waited < ms; waited += 5)
            {
                var batch = new List<SteamInbound>();
                api.Pump(batch);
                foreach (var message in batch.Where(m => m.From == other))
                    _inbox.Enqueue(message.Data);
                if (_inbox.TryDequeue(out var data))
                {
                    Got.Add(data);
                    return data;
                }
                await Task.Delay(5);
            }
            return null;
        }

        /// <summary>Joiner side with the right (or any) key; the host's last word: Accept, Reject or null.</summary>
        public async Task<byte[]?> JoinAsync(string key, ulong me)
        {
            var nonce = SteamHandshake.NewNonce();
            var joiner = new SteamHandshake.Joiner(key, me, other, nonce);
            Send(SteamHandshake.HelloPacket(nonce));
            if (await NextAsync() is not { } challenge || challenge[0] != SteamWire.Challenge)
                return null;
            Send(joiner.Answer(challenge)!);
            return await NextAsync();
        }
    }

    /// <summary>An Auth with a valid-looking public value (2) and an all-zero proof.</summary>
    static byte[] ForgedAuth(bool zeroPublic = false)
    {
        var a = new byte[SteamHandshake.ElementBytes];
        a[^1] = (byte)(zeroPublic ? 0 : 2);
        return SteamHandshake.AuthPacket(a, new byte[SteamHandshake.MacBytes]);
    }

    static byte[] Chunk(int sequence) => RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, sequence, [1, 2, 3]);

    static void AssertNoCodeOnWire(FakeSteamNetwork net, params string[] keys)
    {
        Assert.NotEmpty(net.Wire);
        foreach (var key in keys)
            foreach (var secret in new[] { System.Text.Encoding.UTF8.GetBytes(key), System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(key)) })
                Assert.DoesNotContain(net.Wire, w => w.Data.AsSpan().IndexOf(secret) >= 0);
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
    public async Task WrongJoinCodeIsRefusedAndNeitherCodeTravels()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        await using var transport = Client(pair.Joiner, "momi-mp/wrong");
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("wrong_code", link.Failure);
        Assert.Empty(host.Connected);
        AssertNoCodeOnWire(pair.Net, Key, "momi-mp/wrong");
    }

    [Fact]
    public async Task HostWithAnotherCodeIsNotTrusted()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host, "momi-mp/other");
        await using var transport = Client(pair.Joiner);
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("wrong_code", link.Failure);
        Assert.Empty(host.Connected);
        AssertNoCodeOnWire(pair.Net, Key, "momi-mp/other");
    }

    [Fact]
    public async Task ForgedAuthIsRejectedAsWrongCode()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        var raw = new RawPeer(pair.Joiner, 1);

        raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
        Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
        raw.Send(ForgedAuth());
        Assert.Equal(SteamWire.RejectPacket(RejectReason.WrongCode), await raw.NextAsync());

        raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce())); // and a public value that is no group element at all
        Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
        raw.Send(ForgedAuth(zeroPublic: true));
        Assert.Equal(SteamWire.RejectPacket(RejectReason.WrongCode), await raw.NextAsync());
        Assert.Empty(host.Connected);
    }

    [Fact]
    public async Task ReplayedHandshakeIsRefusedByTheHost()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        var raw = new RawPeer(pair.Joiner, 1);
        Assert.Equal(SteamWire.Accept, (await raw.JoinAsync(Key, 2))![0]);
        var (oldHello, oldAuth) = (raw.Sent[0], raw.Sent[1]);
        raw.Send(SteamWire.Control(SteamWire.Bye));
        Assert.True(await WaitAsync(() => !host.Disconnected.IsEmpty));

        raw.Send(oldHello); // fresh host nonce, so the recorded Auth no longer fits
        Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
        raw.Send(oldAuth);
        Assert.Equal(SteamWire.RejectPacket(RejectReason.WrongCode), await raw.NextAsync());
        raw.Send(oldAuth); // and without a challenge pending it is not even answered
        Assert.Null(await raw.NextAsync(200));
        Assert.Single(host.Connected);
    }

    [Fact]
    public async Task ReplayedChallengeAndAcceptAreRefusedByTheJoiner()
    {
        var recorded = new Pair();
        byte[] oldChallenge, oldAccept;
        await using (var host = new HostHarness(recorded.Host))
        {
            var raw = new RawPeer(recorded.Joiner, 1);
            await raw.JoinAsync(Key, 2);
            (oldChallenge, oldAccept) = (raw.Got[0], raw.Got[1]);
        }

        var pair = new Pair(); // same ids and code, new session
        var fakeHost = new RawPeer(pair.Host, 2);
        await using var transport = Client(pair.Joiner);
        await using var link = transport.Open();
        var connecting = link.ConnectAsync(CancellationToken.None);
        Assert.NotNull(await fakeHost.NextAsync());
        fakeHost.Send(oldChallenge);
        Assert.Equal(SteamWire.Auth, (await fakeHost.NextAsync())![0]); // nobody can tell yet, but the host has to prove itself
        fakeHost.Send(oldAccept);

        await Assert.ThrowsAsync<IOException>(() => connecting);
        Assert.Equal("wrong_code", link.Failure);
    }

    [Fact]
    public async Task HostDropsDataBeforeTheJoinerHasProvenTheCode()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        var raw = new RawPeer(pair.Joiner, 1);
        var data = RelayPacketCodec.EncodeJson(new SnapshotRequest());

        raw.Send(data); // no handshake at all
        Assert.Null(await raw.NextAsync(200));
        raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
        Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
        raw.Send(data); // handshake under way, not finished
        Assert.Null(await raw.NextAsync(200));
        Assert.Empty(host.Received);
        Assert.Empty(host.Connected);
    }

    [Fact]
    public async Task JoinerDropsDataBeforeTheHostIsAccepted()
    {
        var pair = new Pair();
        var fakeHost = new RawPeer(pair.Host, 2);
        await using var transport = Client(pair.Joiner);
        await using var link = transport.Open();
        var connecting = link.ConnectAsync(CancellationToken.None);

        var hello = (await fakeHost.NextAsync())!;
        var handshake = new SteamHandshake.Host(Key, 2, 1, hello[1..]);
        fakeHost.Send(Chunk(1));                         // before the Challenge
        fakeHost.Send(SteamWire.Control(SteamWire.Accept)); // an Accept out of turn
        fakeHost.Send(SteamHandshake.ChallengePacket(handshake.Salt, handshake.Public));
        var auth = (await fakeHost.NextAsync())!;
        Assert.Equal(SteamWire.Auth, auth[0]);
        var confirmation = handshake.Verify(auth.AsSpan(1, SteamHandshake.ElementBytes), auth.AsSpan(1 + SteamHandshake.ElementBytes));
        Assert.NotNull(confirmation);
        fakeHost.Send(Chunk(2));                         // before the Accept
        await Task.Delay(100);
        Assert.False(connecting.IsCompleted);
        fakeHost.Send(SteamHandshake.AcceptPacket(confirmation!));
        fakeHost.Send(Chunk(3));

        await connecting;
        var first = await link.Incoming.ReadAsync(new CancellationTokenSource(5000).Token);
        Assert.True(RelayPacketCodec.TryDecodeSnapshotChunk(first, out var chunk));
        Assert.Equal(3, chunk.Sequence);
    }

    [Fact]
    public async Task SecondFriendIsTriedWhenTheFirstDoesNotKnowTheCode()
    {
        var trio = new Trio();
        await using var hostA = new HostHarness(trio.A, "momi-mp/other");
        await using var hostB = new HostHarness(trio.B);
        await using var transport = Client(trio.Joiner);
        await using var link = transport.Open();

        var peer = await link.ConnectAsync(CancellationToken.None);

        Assert.Equal("steam:B", peer.Address);
        Assert.Empty(hostA.Connected);
        Assert.Single(hostB.Connected);
        AssertNoCodeOnWire(trio.Net, Key, "momi-mp/other");
    }

    [Fact]
    public async Task SecondFriendIsTriedWhenTheFirstStaysSilent()
    {
        var trio = new Trio(); // A plays the game but runs no relay
        await using var hostB = new HostHarness(trio.B);
        await using var transport = Client(trio.Joiner, connect: TimeSpan.FromMilliseconds(600));
        await using var link = transport.Open();

        var peer = await link.ConnectAsync(CancellationToken.None);

        Assert.Equal("steam:B", peer.Address);
    }

    [Fact]
    public async Task NoFriendKnowingTheCodeReportsTheMostTellingReason()
    {
        var trio = new Trio();
        await using var hostA = new HostHarness(trio.A) { Room = false };
        await using var hostB = new HostHarness(trio.B, "momi-mp/other");
        await using var transport = Client(trio.Joiner);
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));

        Assert.Equal("wrong_code", link.Failure);
    }

    [Fact]
    public async Task ThePartnerWhoAuthenticatedIsRememberedAndPreferredNextTime()
    {
        var dir = Directory.CreateTempSubdirectory("momi-pin").FullName;
        try
        {
            var pin = new SteamPartnerPin(dir);
            var first = new Trio();
            first.A.GameApp = 0; // only B is playing
            await using (var hostB = new HostHarness(first.B))
            await using (var transport = Client(first.Joiner, pin: pin))
            await using (var link = transport.Open())
                await link.ConnectAsync(CancellationToken.None);
            Assert.Equal(3UL, pin.Load());

            var second = new Trio(); // A is listed first, but B is remembered
            await using var hostA = new HostHarness(second.A);
            await using var hostB2 = new HostHarness(second.B);
            await using var transport2 = Client(second.Joiner, pin: pin);
            await using var link2 = transport2.Open();
            var peer = await link2.ConnectAsync(CancellationToken.None);

            Assert.Equal("steam:B", peer.Address);
            Assert.Empty(hostA.Connected);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public async Task ExplicitPartnerBeatsTheRememberedOne()
    {
        var dir = Directory.CreateTempSubdirectory("momi-pin").FullName;
        try
        {
            var pin = new SteamPartnerPin(dir);
            pin.Save(3);
            var trio = new Trio();
            await using var hostA = new HostHarness(trio.A);
            await using var hostB = new HostHarness(trio.B);
            await using var transport = Client(trio.Joiner, partner: 1, pin: pin);
            await using var link = transport.Open();

            var peer = await link.ConnectAsync(CancellationToken.None);

            Assert.Equal("steam:A", peer.Address);
            Assert.Empty(hostB.Connected);
            Assert.Equal(1UL, pin.Load()); // and it is who we now remember
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void FriendPickOrderIsExplicitThenRememberedThenListed()
    {
        SteamFriend[] friends = [new(1, "A", SteamWire.GameAppId), new(2, "B", SteamWire.GameAppId), new(3, "C", 0)];

        Assert.Equal(1UL, SteamFriendFinder.Pick(friends, GameApps, null)!.Value.Id);
        Assert.Equal(2UL, SteamFriendFinder.Pick(friends, GameApps, null, preferred: 2)!.Value.Id);
        Assert.Equal(1UL, SteamFriendFinder.Pick(friends, GameApps, null, preferred: 3)!.Value.Id); // not playing: no preference
        Assert.Equal(2UL, SteamFriendFinder.Pick(friends, GameApps, null, tried: new HashSet<ulong> { 1 })!.Value.Id);
        Assert.Equal(3UL, SteamFriendFinder.Pick(friends, GameApps, 3, preferred: 2)!.Value.Id);
        Assert.Null(SteamFriendFinder.Pick(friends, GameApps, 3, tried: new HashSet<ulong> { 3 }));
        Assert.Null(SteamFriendFinder.Pick(friends, GameApps, null, tried: new HashSet<ulong> { 1, 2 }));
    }

    [Fact]
    public void PartnerPinSurvivesGarbageAndMissingFiles()
    {
        var dir = Directory.CreateTempSubdirectory("momi-pin").FullName;
        try
        {
            var pin = new SteamPartnerPin(dir);
            Assert.Null(pin.Load());
            File.WriteAllText(Path.Combine(dir, SteamPartnerPin.FileName), "not a number");
            Assert.Null(pin.Load());
            pin.Save(76561198000000000);
            Assert.Equal(76561198000000000UL, pin.Load());
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void PersonaNamesLoseControlCharactersAndAreCapped()
    {
        Assert.Equal("Bob[31m fake log", SteamWire.CleanName("Bob\u001b[31m\r\n fake\u202e log"));
        Assert.Equal(32, SteamWire.CleanName(new string('x', 200)).Length);
        Assert.Equal("", SteamWire.CleanName(null));
    }

    [Fact]
    public async Task HelloFloodFromAFriendIsRatedAndByeOrAuthGiveNothingBack()
    {
        var pair = new Pair();
        var now = 0L;
        await using var host = new HostHarness(pair.Host, clock: () => Interlocked.Read(ref now));
        var raw = new RawPeer(pair.Joiner, 1);
        for (var i = 0; i < 20; i++)
            raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
        Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
        Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
        Assert.Null(await raw.NextAsync(300)); // the burst is two; the other 18 cost the host nothing

        // The old guard forgot a friend's Hello on Bye or Auth, so alternating them was a free flood. Now it is not.
        for (var i = 0; i < 5; i++)
        {
            raw.Send(SteamWire.Control(SteamWire.Bye));
            raw.Send(ForgedAuth());
            raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
        }
        Assert.DoesNotContain(raw.Got.Skip(2), g => g[0] == SteamWire.Challenge);
        await raw.NextAsync(300);
        Assert.DoesNotContain(raw.Got.Skip(2), g => g[0] == SteamWire.Challenge);

        Interlocked.Add(ref now, 1_001); // a joiner who really starts over is answered again
        Assert.Equal(SteamWire.Accept, (await raw.JoinAsync(Key, 2))![0]);
    }

    [Fact]
    public async Task FriendGuessingTheCodeIsLockedOutAndTheLockoutGrows()
    {
        var pair = new Pair();
        var now = 0L;
        await using var host = new HostHarness(pair.Host, clock: () => Interlocked.Read(ref now));
        var raw = new RawPeer(pair.Joiner, 1);
        async Task Guesses(int count)
        {
            for (var guess = 0; guess < count; guess++)
            {
                Interlocked.Add(ref now, 1_001); // inside the rate, so only the lockout can hold the friend back
                raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
                Assert.Equal(SteamWire.Challenge, (await raw.NextAsync())![0]);
                raw.Send(ForgedAuth());
                Assert.Equal(SteamWire.RejectPacket(RejectReason.WrongCode), await raw.NextAsync());
            }
        }
        await Guesses(5);

        // Locked: no challenge to guess from, not even for the right code.
        Interlocked.Add(ref now, 1_001);
        var rejected = raw.Got.Count;
        Assert.Null(await raw.JoinAsync(Key, 2));
        Assert.Equal(rejected, raw.Got.Count); // silent, like UDP: the joiner must not tally it as wrong_code
        Assert.Empty(host.Connected);

        Interlocked.Add(ref now, 31_000); // first lockout: 30 s
        await Guesses(5);
        Interlocked.Add(ref now, 31_000); // second one is 2 min, so 31 s later it still holds
        Assert.Null(await raw.JoinAsync(Key, 2));
        Assert.Empty(host.Connected);

        Interlocked.Add(ref now, 120_000);
        Assert.Equal(SteamWire.Accept, (await raw.JoinAsync(Key, 2))![0]);
        Assert.Single(host.Connected);
    }

    [Fact]
    public async Task JoinerStopsAskingAHostThatRefusedTheCodeThreeTimes()
    {
        var pair = new Pair();
        var now = 0L;
        await using var host = new HostHarness(pair.Host, "momi-mp/other", clock: () => Interlocked.Read(ref now));
        await using var transport = Client(pair.Joiner, connect: TimeSpan.FromSeconds(3));
        int Hellos() => pair.Net.Wire.Count(w => w.To == 1 && w.Data[0] == SteamWire.Hello);

        for (var attempt = 1; attempt <= 3; attempt++)
        {
            Interlocked.Add(ref now, 1_001); // stay inside the host's rate, so only the wrong code is the problem
            await using var link = transport.Open();
            await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
            Assert.Equal("wrong_code", link.Failure);
            Assert.Equal(attempt == 3, link.Final);
        }
        var asked = Hellos();

        // The fourth link does not even say Hello again: it ends at once, final, with the same reason.
        await using var fourth = transport.Open();
        await Assert.ThrowsAsync<IOException>(() => fourth.ConnectAsync(CancellationToken.None));
        Assert.Equal("wrong_code", fourth.Failure);
        Assert.True(fourth.Final);
        Assert.Equal(asked, Hellos());
        Assert.Empty(host.Connected);
    }

    /// <summary>Security M2: a friend who got our Auth (one guess at the code) and then stays silent, says "full" or
    /// hangs up counts like a wrong code; after three such attempts the joiner stops asking them.</summary>
    [Theory]
    [InlineData("silence")]
    [InlineData("full")]
    [InlineData("bye")]
    public async Task AnEndAfterOurAuthCountsAsAWrongCode(string how)
    {
        var pair = new Pair();
        var evil = new RawPeer(pair.Host, 2);
        await using var transport = Client(pair.Joiner, connect: TimeSpan.FromMilliseconds(500));
        for (var attempt = 1; attempt <= 3; attempt++)
        {
            await using var link = transport.Open();
            var connect = link.ConnectAsync(CancellationToken.None);
            byte[]? hello;
            do hello = await evil.NextAsync(); // skips the joiner's Bye of the last attempt
            while (hello is not null && hello[0] != SteamWire.Hello);
            var hs = new SteamHandshake.Host(Key, 2, 1, hello![1..]);
            evil.Send(SteamHandshake.ChallengePacket(hs.Salt, hs.Public));
            Assert.Equal(SteamWire.Auth, (await evil.NextAsync())![0]);
            if (how == "full")
                evil.Send(SteamWire.RejectPacket(RejectReason.SessionFull));
            else if (how == "bye")
                evil.Send(SteamWire.Control(SteamWire.Bye));
            await Assert.ThrowsAsync<IOException>(() => connect);
            Assert.Equal(attempt == 3, link.Final);
            if (attempt == 3)
                Assert.Equal("wrong_code", link.Failure); // the relay stops for good: the game must say "choose your farm again"
        }
    }

    [Fact]
    public async Task ManyFriendsGuessingLockTheWholeHostAndAProvenCodeEndsIt()
    {
        var net = new FakeSteamNetwork();
        var hostApi = net.Add(1, "Host", SteamWire.GameAppId);
        var now = 0L;
        var guard = new HandshakeGuard(() => Interlocked.Read(ref now));
        await using var host = new HostHarness(hostApi, clock: () => Interlocked.Read(ref now), guard: guard);
        var raws = new List<RawPeer>();
        for (ulong id = 10; id < 14; id++)
        {
            var friend = net.Add(id, "F" + id, SteamWire.GameAppId);
            net.Befriend(hostApi, friend);
            raws.Add(new RawPeer(friend, 1));
        }
        // Four friends, five misses each stay under their own limit (the 5th locks them) but 20 misses lock the host.
        for (var round = 0; round < 5; round++)
            foreach (var raw in raws)
            {
                Interlocked.Add(ref now, 250); // the host-wide bucket refills every 200 ms
                raw.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
                if (await raw.NextAsync(500) is null)
                    continue;
                raw.Send(ForgedAuth());
                await raw.NextAsync(500);
            }
        Interlocked.Add(ref now, 5_000);
        var late = raws[0];
        late.Send(SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
        Assert.Null(await late.NextAsync(300)); // silent: not even a refusal to read
        Assert.Empty(host.Connected);
    }

    [Fact]
    public void ConfirmationsNeedTheSameCodeBothSteamIdsAndTheSameNonce()
    {
        var nonce = SteamHandshake.NewNonce();
        static byte[]? Run(SteamHandshake.Host host, SteamHandshake.Joiner joiner, out bool hostProved)
        {
            var auth = joiner.Answer(SteamHandshake.ChallengePacket(host.Salt, host.Public))!;
            var accept = host.Verify(auth.AsSpan(1, SteamHandshake.ElementBytes), auth.AsSpan(1 + SteamHandshake.ElementBytes));
            hostProved = accept is not null && joiner.HostProved(SteamHandshake.AcceptPacket(accept));
            return accept;
        }

        Assert.NotNull(Run(new(Key, 2, 1, nonce), new(Key, 2, 1, nonce), out var proved));
        Assert.True(proved);
        Assert.Null(Run(new(Key, 2, 1, nonce), new(Key + "x", 2, 1, nonce), out proved));   // the code
        Assert.Null(Run(new(Key, 2, 1, nonce), new(Key, 4, 1, nonce), out proved));        // the joiner's SteamID
        Assert.Null(Run(new(Key, 2, 1, nonce), new(Key, 2, 5, nonce), out proved));        // the host's SteamID
        Assert.Null(Run(new(Key, 2, 1, nonce), new(Key, 2, 1, SteamHandshake.NewNonce()), out proved)); // the Hello
        Assert.False(proved);
    }

    [Fact]
    public async Task HostChallengeLetsNoOneCheckAGuessOffline()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        var raw = new RawPeer(pair.Joiner, 1);
        var nonce = SteamHandshake.NewNonce();
        var wrong = new SteamHandshake.Joiner("momi-mp/wrong", 2, 1, nonce);
        var right = new SteamHandshake.Joiner(Key, 2, 1, nonce);

        raw.Send(SteamHandshake.HelloPacket(nonce));
        var challenge = (await raw.NextAsync())!;
        Assert.True(SteamHandshake.IsChallenge(challenge));
        var wrongAuth = wrong.Answer(challenge)!;
        Assert.NotNull(right.Answer(challenge));
        // The host has said nothing but salt and a public value. For the right guess and the wrong one alike, none of it
        // (nor any 32 bytes of it) is something that guess can check: no host proof is in the challenge to test against.
        foreach (var guess in new[] { wrong, right })
            for (var at = 1; at + SteamHandshake.MacBytes <= challenge.Length; at++)
                Assert.False(guess.HostProved([SteamWire.Accept, .. challenge[at..(at + SteamHandshake.MacBytes)]]));

        raw.Send(wrongAuth); // only when the joiner commits does the host answer, and a wrong guess learns nothing from it
        Assert.Equal(SteamWire.RejectPacket(RejectReason.WrongCode), await raw.NextAsync());
        Assert.Null(await raw.NextAsync(200));

        raw.Send(SteamHandshake.HelloPacket(nonce)); // same Hello again: nothing of the host's side repeats
        var again = (await raw.NextAsync())!;
        Assert.NotEqual(challenge[1..(1 + SteamHandshake.SaltBytes)], again[1..(1 + SteamHandshake.SaltBytes)]);
        Assert.NotEqual(challenge[(1 + SteamHandshake.SaltBytes)..], again[(1 + SteamHandshake.SaltBytes)..]);
        raw.Send(new SteamHandshake.Joiner(Key, 2, 1, nonce).Answer(again)!);
        Assert.Equal(SteamWire.Accept, (await raw.NextAsync())![0]);
    }

    [Fact]
    public void HostPublicValueHasNoAlgebraicTellForTheRightCode()
    {
        // B = k*v + g^b. If g^b were always a square (g of order q), B - k*v would be a square for the right code only, and
        // a few Hellos would let a friend sort a code list offline. With g a non-residue it is a square half the time either way.
        var (n, g) = (SteamHandshake.Group.N, SteamHandshake.Group.G);
        var k = Org.BouncyCastle.Crypto.Agreement.Srp.Srp6Utilities.CalculateK(new Org.BouncyCastle.Crypto.Digests.Sha256Digest(), n, g);
        var generator = new Org.BouncyCastle.Crypto.Agreement.Srp.Srp6VerifierGenerator();
        generator.Init(n, g, new Org.BouncyCastle.Crypto.Digests.Sha256Digest());
        var nonSquares = 0;
        for (var i = 0; i < 32; i++)
        {
            var host = new SteamHandshake.Host(Key, 2, 1, SteamHandshake.NewNonce());
            var v = generator.GenerateVerifier(host.Salt, SteamHandshake.Identity(2, 1), System.Text.Encoding.UTF8.GetBytes(Key));
            var b = new Org.BouncyCastle.Math.BigInteger(1, host.Public);
            var isSquare = b.Subtract(k.Multiply(v)).Mod(n).ModPow(n.Subtract(Org.BouncyCastle.Math.BigInteger.One).ShiftRight(1), n).Equals(Org.BouncyCastle.Math.BigInteger.One);
            nonSquares += isSquare ? 0 : 1;
        }
        Assert.InRange(nonSquares, 1, 31); // 2^-31 to miss either side by chance
    }

    [Fact]
    public async Task RecordedHandshakeConfirmsNoGuessOffline()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        await using var transport = Client(pair.Joiner);
        await using var link = transport.Open();
        await link.ConnectAsync(CancellationToken.None);

        byte[] Recorded(byte kind) => pair.Net.Wire.First(w => w.Data[0] == kind).Data;
        var (hello, challenge, auth, accept) = (Recorded(SteamWire.Hello), Recorded(SteamWire.Challenge), Recorded(SteamWire.Auth), Recorded(SteamWire.Accept));
        foreach (var guess in new[] { Key, "momi-mp/wrong" }) // a listener who has everything on the wire, and the right code too
        {
            var joiner = new SteamHandshake.Joiner(guess, 2, 1, hello[1..]);
            var own = joiner.Answer(challenge)!;
            Assert.NotEqual(auth, own);                     // the proof depends on the joiner's private value, which is not on the wire
            Assert.False(joiner.HostProved(accept));         // so neither the recorded host proof checks out for any guess
        }
        AssertNoCodeOnWire(pair.Net, Key);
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

        stranger.Send(1, SteamHandshake.HelloPacket(SteamHandshake.NewNonce()));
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

    /// <summary>Over Steam there is no address to check; the joiner's advice must be about the partner's game, not an address.</summary>
    [Fact]
    public async Task AHostThatNeverAnswersOverSteamIsUnreachableOverSteam()
    {
        var pair = new Pair();
        await using var transport = Client(pair.Joiner, connect: TimeSpan.FromMilliseconds(300));
        await using var link = transport.Open();

        await Assert.ThrowsAsync<IOException>(() => link.ConnectAsync(CancellationToken.None));
        Assert.Equal("unreachable_steam", link.Failure);
    }

    [Fact]
    public async Task SilentPartnerTimesOut()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host, idle: TimeSpan.FromMilliseconds(300));

        Assert.Equal(SteamWire.Accept, (await new RawPeer(pair.Joiner, 1).JoinAsync(Key, 2))![0]);

        Assert.True(await WaitAsync(() => !host.Connected.IsEmpty));
        Assert.True(await WaitAsync(() => !host.Disconnected.IsEmpty));
        Assert.Equal("timeout", host.Disconnected.First().Reason);
    }

    [Fact]
    public async Task HelloAgainReplacesTheOldSession()
    {
        var pair = new Pair();
        await using var host = new HostHarness(pair.Host);
        var raw = new RawPeer(pair.Joiner, 1);
        Assert.Equal(SteamWire.Accept, (await raw.JoinAsync(Key, 2))![0]);
        Assert.True(await WaitAsync(() => host.Connected.Count == 1));

        Assert.Equal(SteamWire.Accept, (await raw.JoinAsync(Key, 2))![0]);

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
