using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using LiteNetLib;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Tests;

/// <summary>
/// The C net part's UDP transport (native/net/udp_lnl.c, plan AP9) against the relay's real LiteNetLib listener and client, in both
/// roles, over loopback. native/net/tests/interop_udp.sh sets MOMI_C_UDP_PEER to the C test binary (ASan/UBSan), which plays host
/// (--peer host) or joiner (--peer join) in its own process, or a lossy forwarder (--proxy); without the variable these tests do nothing.
/// Every process is killed by the PID this class started, and every port is one that was free a moment ago.
/// </summary>
public sealed class CNetUdpTests
{
    const string Code = "udp-interop-code-1234";
    static readonly string Key = RelayProtocol.KeyFor(Code);
    static readonly string WrongKey = RelayProtocol.KeyFor("not-the-code-9999");
    static readonly string? Binary = Environment.GetEnvironmentVariable("MOMI_C_UDP_PEER");
    const int Big = 1 + RelayLimits.MaxJsonBytes;

    static int FreeUdpPort()
    {
        using var probe = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        return ((IPEndPoint)probe.Client.LocalEndPoint!).Port;
    }

    static byte[] Message(int length, int seed)
    {
        var bytes = new byte[length];
        new Random(seed).NextBytes(bytes);
        bytes[0] = (byte)RelayPacketKind.Json;
        return bytes;
    }

    static string Fnv(ReadOnlySpan<byte> data)
    {
        var h = 1469598103934665603UL;
        foreach (var b in data)
            h = (h ^ b) * 1099511628211UL;
        return h.ToString("x16");
    }

    static async Task<bool> WaitAsync(Func<bool> condition, int ms)
    {
        var until = Environment.TickCount64 + ms;
        while (Environment.TickCount64 < until)
        {
            if (condition())
                return true;
            await Task.Delay(20);
        }
        return condition();
    }

    /// <summary>One run of the C test binary; its output lines are collected, and it dies with the test.</summary>
    sealed class CProcess : IDisposable
    {
        readonly Process _p = new();
        readonly ConcurrentQueue<string> _lines = new();

        public CProcess(params string[] args)
        {
            _p.StartInfo = new ProcessStartInfo(Binary!)
            {
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
            };
            foreach (var a in args)
                _p.StartInfo.ArgumentList.Add(a);
            _p.OutputDataReceived += (_, e) => { if (e.Data is not null) _lines.Enqueue(e.Data); };
            _p.ErrorDataReceived += (_, e) => { if (e.Data is not null) _lines.Enqueue("stderr: " + e.Data); };
            _p.Start();
            _p.BeginOutputReadLine();
            _p.BeginErrorReadLine();
        }

        public string Log => string.Join("\n", _lines);
        public bool Has(string prefix) => _lines.Any(l => l.StartsWith(prefix, StringComparison.Ordinal));
        public string? Line(string prefix) => _lines.FirstOrDefault(l => l.StartsWith(prefix, StringComparison.Ordinal));
        public int Count(string prefix) => _lines.Count(l => l.StartsWith(prefix, StringComparison.Ordinal));

        public async Task Expect(string prefix, int ms = 10_000) =>
            Assert.True(await WaitAsync(() => Has(prefix), ms), $"no '{prefix}' from the C side:\n{Log}");

        public void Kill()
        {
            if (!_p.HasExited)
                _p.Kill();
            _p.WaitForExit(3000);
        }

        public async Task<int> ExitCode(int ms)
        {
            Assert.True(await WaitAsync(() => _p.HasExited, ms), $"the C side did not exit:\n{Log}");
            _p.WaitForExit();
            return _p.ExitCode;
        }

        public void Dispose()
        {
            Kill();
            _p.Dispose();
        }
    }

    static async Task<CProcess> CHost(int port, string? key = null, params string[] more)
    {
        var host = new CProcess(["--peer", "host", port.ToString(), key ?? Key, .. more]);
        await host.Expect("READY");
        return host;
    }

    static async Task<CProcess> Proxy(int listen, int target, int lossPercent, int seed)
    {
        var proxy = new CProcess("--proxy", listen.ToString(), target.ToString(), lossPercent.ToString(), seed.ToString());
        await proxy.Expect("READY");
        return proxy;
    }

    // ---------------------------------------------------------------- C host, relay joiner

    static async Task<(LiteNetClientLink Link, IRelayPeer Peer)> Join(int port, string? key = null, string version = RelayProtocol.UdpVersion, int ms = 15_000)
    {
        var link = new LiteNetClientLink("127.0.0.1", port, key ?? Key, version: version);
        using var cts = new CancellationTokenSource(ms);
        return (link, await link.ConnectAsync(cts.Token));
    }

    static async Task<RelayPacket> ReadPacket(LiteNetClientLink link, int ms)
    {
        using var cts = new CancellationTokenSource(ms);
        return await link.Incoming.ReadAsync(cts.Token);
    }

    static async Task EchoRoundTrip(LiteNetClientLink link, IRelayPeer peer, int ms)
    {
        var message = Message(Big, 41);
        peer.Send(message);
        var back = await ReadPacket(link, ms);
        Assert.Equal(RelayPacketKind.Json, back.Kind);
        Assert.Equal(Big - 1, back.Data.Length);
        Assert.Equal(Fnv(message.AsSpan(1)), Fnv(back.Data));
    }

    [Fact]
    public async Task CHost_RelayJoiner_connects_and_echoes_one_MiB()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        using var host = await CHost(port, null, "--echo");
        var (link, peer) = await Join(port);
        await using var _ = link;
        await host.Expect("CONNECTED");
        await EchoRoundTrip(link, peer, 20_000);
        Assert.Equal(1, host.Count("PACKET"));
        // a small one after a big one, in order
        peer.Send(Message(10, 1));
        Assert.Equal(9, (await ReadPacket(link, 5000)).Data.Length);
    }

    [Fact]
    public async Task CHost_wrong_version_is_answered_with_version_mismatch()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        using var host = await CHost(port);
        var link = new LiteNetClientLink("127.0.0.1", port, Key, version: "bogus-version/9");
        await using var _ = link;
        using var cts = new CancellationTokenSource(10_000);
        await Assert.ThrowsAnyAsync<Exception>(() => link.ConnectAsync(cts.Token));
        Assert.Equal("version_mismatch", link.Failure);
    }

    [Fact]
    public async Task CHost_without_room_says_session_full_and_with_a_wrong_code_says_wrong_code()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        using var full = await CHost(port, null, "--room", "0");
        var link = new LiteNetClientLink("127.0.0.1", port, Key);
        await using (link)
        {
            using var cts = new CancellationTokenSource(10_000);
            await Assert.ThrowsAnyAsync<Exception>(() => link.ConnectAsync(cts.Token));
            Assert.Equal("session_full", link.Failure);
        }
        var port2 = FreeUdpPort();
        using var host = await CHost(port2);
        var wrong = new LiteNetClientLink("127.0.0.1", port2, WrongKey);
        await using (wrong)
        {
            using var cts = new CancellationTokenSource(10_000);
            await Assert.ThrowsAnyAsync<Exception>(() => wrong.ConnectAsync(cts.Token));
            Assert.Equal("wrong_code", wrong.Failure);
        }
    }

    [Fact]
    public async Task CHost_locks_a_sender_for_30_seconds_after_five_wrong_codes()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        using var host = await CHost(port);
        for (var i = 0; i < 5; i++)
        {
            await Task.Delay(1100); // the sender's bucket refills one request per second
            var wrong = new LiteNetClientLink("127.0.0.1", port, WrongKey);
            await using var _ = wrong;
            using var cts = new CancellationTokenSource(10_000);
            await Assert.ThrowsAnyAsync<Exception>(() => wrong.ConnectAsync(cts.Token));
            Assert.Equal("wrong_code", wrong.Failure);
        }
        await Task.Delay(1100);
        var right = new LiteNetClientLink("127.0.0.1", port, Key);
        await using var __ = right;
        using var shortCts = new CancellationTokenSource(4000);
        await Assert.ThrowsAnyAsync<Exception>(() => right.ConnectAsync(shortCts.Token)); // dropped without a word, not answered
        Assert.False(host.Has("CONNECTED"), host.Log);
    }

    [Fact]
    public async Task CHost_RelayJoiner_one_MiB_survives_ten_percent_loss()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        var front = FreeUdpPort();
        using var host = await CHost(port, null, "--echo");
        using var proxy = await Proxy(front, port, 10, 5);
        var (link, peer) = await Join(front, ms: 25_000);
        await using var _ = link;
        await EchoRoundTrip(link, peer, 60_000);
    }

    [Fact]
    public async Task CHost_closing_ends_the_relay_joiner_and_the_relay_joiner_ending_is_seen()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        using var closer = await CHost(port, null, "--close-after", "1");
        var (link, peer) = await Join(port);
        await using (link)
        {
            peer.Send(Message(100, 3));
            Assert.True(await WaitAsync(() => !peer.IsConnected, 8000), closer.Log);
            Assert.Null(link.Failure); // an ordinary goodbye is no failure
        }
        var port2 = FreeUdpPort();
        using var host = await CHost(port2);
        var (link2, peer2) = await Join(port2);
        await using (link2)
        {
            await host.Expect("CONNECTED");
            peer2.Disconnect();
            await host.Expect("CLOSED 1 0", 8000);
        }
    }

    [Fact]
    public async Task CHost_that_dies_is_given_up_after_the_timeout()
    {
        if (Binary is null)
            return;
        var port = FreeUdpPort();
        var host = await CHost(port);
        var (link, peer) = await Join(port);
        await using var _ = link;
        await host.Expect("CONNECTED");
        host.Kill();
        host.Dispose();
        Assert.True(await WaitAsync(() => link.Failure is not null, 12_000), "the joiner never gave up the dead host");
        Assert.False(peer.IsConnected);
        Assert.Equal("unreachable", link.Failure);
    }

    // ---------------------------------------------------------------- relay host, C joiner

    sealed class RelayHostFixture : IDisposable
    {
        readonly ConcurrentQueue<IRelayPeer> _connected = new();
        readonly ConcurrentQueue<RelayPacket> _received = new();
        readonly ConcurrentQueue<string> _closed = new();
        readonly RelayListener _listener;
        readonly NetManager _net;
        readonly CancellationTokenSource _stop = new();
        readonly Task _poll;
        volatile bool _room = true;
        volatile bool _echo;
        volatile IRelayPeer? _last;

        public RelayHostFixture(bool echo, long clockScale = 1)
        {
            _echo = echo;
            var start = Environment.TickCount64;
            Func<long> fast = () => start + (Environment.TickCount64 - start) * clockScale;
            _listener = new RelayListener(Key, (p, _) => { _last = p; _connected.Enqueue(p); },
                (p, packet) =>
                {
                    _received.Enqueue(packet);
                    if (_echo)
                        p.Send([(byte)packet.Kind, .. packet.Data]);
                },
                (_, closed) => _closed.Enqueue(closed.Reason), hasRoom: () => _room, guard: new HandshakeGuard(fast));
            _net = new NetManager(_listener);
            Assert.True(_net.Start(IPAddress.Loopback, IPAddress.IPv6None, 0));
            _poll = Task.Run(async () =>
            {
                while (!_stop.IsCancellationRequested)
                {
                    _net.PollEvents();
                    _listener.Tick();
                    await Task.Delay(5);
                }
            });
        }

        public int Port => _net.LocalPort;
        public bool Room { set => _room = value; }
        public int Connected => _connected.Count;
        public int Received => _received.Count;
        public IReadOnlyCollection<string> Closed => _closed;
        public IRelayPeer? Last => _last;

        public void Dispose()
        {
            _stop.Cancel();
            _poll.Wait(2000);
            _net.Stop();
        }
    }

    static string WriteTemp(byte[] data)
    {
        var path = Path.GetTempFileName();
        File.WriteAllBytes(path, data);
        return path;
    }

    [Fact]
    public async Task RelayHost_CJoiner_connects_and_echoes_one_MiB()
    {
        if (Binary is null)
            return;
        using var host = new RelayHostFixture(echo: true);
        var message = Message(Big, 77);
        var file = WriteTemp(message);
        try
        {
            using var joiner = new CProcess("--peer", "join", "127.0.0.1", host.Port.ToString(), Key, "--send", file, "--close-after", "1", "--seconds", "40");
            Assert.Equal(0, await joiner.ExitCode(45_000));
            Assert.True(joiner.Has($"SENT {Big} {Fnv(message)}"), joiner.Log);
            Assert.True(joiner.Has($"PACKET {Big} {Fnv(message)}"), joiner.Log);
            Assert.Equal(1, host.Received);
            Assert.True(await WaitAsync(() => host.Closed.Count == 1, 8000), "the host did not see the joiner leave"); // C closed the link on purpose
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public async Task RelayHost_answers_the_C_joiner_with_the_reasons()
    {
        if (Binary is null)
            return;
        using var host = new RelayHostFixture(echo: false);
        using (var bogus = new CProcess("--peer", "join", "127.0.0.1", host.Port.ToString(), Key, "--version", "bogus-version/9", "--seconds", "20"))
        {
            Assert.Equal(0, await bogus.ExitCode(25_000));
            Assert.True(bogus.Has("CLOSED 5 "), bogus.Log); // MP_WHY_VERSION_MISMATCH
        }
        host.Room = false;
        using (var full = new CProcess("--peer", "join", "127.0.0.1", host.Port.ToString(), Key, "--seconds", "20"))
        {
            Assert.Equal(0, await full.ExitCode(25_000));
            Assert.True(full.Has("CLOSED 4 "), full.Log); // MP_WHY_SESSION_FULL
        }
        host.Room = true;
        Assert.Equal(0, host.Connected);
    }

    [Fact]
    public async Task RelayHost_wrong_code_is_final_on_the_third_try()
    {
        if (Binary is null)
            return;
        using var host = new RelayHostFixture(echo: false, clockScale: 50); // the guard's rate limit refills fast, the three tries are not dropped
        using var joiner = new CProcess("--peer", "join", "127.0.0.1", host.Port.ToString(), WrongKey, "--attempts", "3", "--seconds", "40");
        Assert.Equal(0, await joiner.ExitCode(45_000));
        Assert.Equal(2, joiner.Count("CLOSED 3 0")); // the first two tries may be repeated, the third is the last
        Assert.Equal(1, joiner.Count("CLOSED 3 1"));
        Assert.Equal(0, host.Connected);
    }

    [Fact]
    public async Task RelayHost_CJoiner_one_MiB_survives_ten_percent_loss()
    {
        if (Binary is null)
            return;
        using var host = new RelayHostFixture(echo: true);
        var front = FreeUdpPort();
        using var proxy = await Proxy(front, host.Port, 10, 9);
        var message = Message(Big, 78);
        var file = WriteTemp(message);
        try
        {
            using var joiner = new CProcess("--peer", "join", "127.0.0.1", front.ToString(), Key, "--send", file, "--close-after", "1", "--seconds", "100");
            Assert.Equal(0, await joiner.ExitCode(110_000));
            Assert.True(joiner.Has($"PACKET {Big} {Fnv(message)}"), joiner.Log);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public async Task RelayHost_ending_the_link_is_seen_by_the_C_joiner_and_a_dead_C_joiner_times_out()
    {
        if (Binary is null)
            return;
        using var host = new RelayHostFixture(echo: false);
        using (var joiner = new CProcess("--peer", "join", "127.0.0.1", host.Port.ToString(), Key, "--seconds", "30"))
        {
            await joiner.Expect("CONNECTED");
            Assert.True(await WaitAsync(() => host.Last is not null, 5000));
            host.Last!.Disconnect();
            await joiner.Expect("CLOSED 1 ", 8000); // MP_WHY_REMOTE
            Assert.Equal(0, await joiner.ExitCode(10_000));
        }
        var before = host.Closed.Count;
        var dying = new CProcess("--peer", "join", "127.0.0.1", host.Port.ToString(), Key, "--seconds", "60");
        await dying.Expect("CONNECTED");
        dying.Kill();
        dying.Dispose();
        Assert.True(await WaitAsync(() => host.Closed.Count > before, 12_000), "the host never gave up the dead joiner");
        Assert.Contains("Timeout", host.Closed.Last());
    }
}
