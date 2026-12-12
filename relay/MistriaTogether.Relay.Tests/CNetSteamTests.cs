using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net.Sockets;
using System.Text;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

/// <summary>A fact that is skipped, not passed, when MOMI_C_STEAM_PEER is not set.</summary>
sealed class NeedsCSteamPeerFactAttribute : FactAttribute
{
    public NeedsCSteamPeerFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("MOMI_C_STEAM_PEER") is null)
            Skip = "MOMI_C_STEAM_PEER is not set (native/net/tests/interop_steam.sh sets it)";
    }
}

/// <summary>
/// The C net part's Steam transport (native/net/steam.c, plan AP2/S12a) against the relay's real SteamHostListener and
/// SteamClientTransport, in both roles, over the lab double native/shim-spike/labfake_msgs.c: <see cref="BridgeSteamApi"/> speaks its
/// datagrams (AF_UNIX, one socket per node in a temp folder). native/net/tests/interop_steam.sh sets MOMI_C_STEAM_PEER to the C test
/// binary (ASan/UBSan), which runs one node with --peer host|join. No Steam, no real SteamIDs: the nodes are 1 and 2.
/// </summary>
public sealed class CNetSteamTests : IDisposable
{
    const string Key = "momi-mp/steam-bridge-1234", WrongKey = "momi-mp/not-the-code-99";
    const ulong CId = 1, CsId = 2;
    static readonly string? Binary = Environment.GetEnvironmentVariable("MOMI_C_STEAM_PEER");
    readonly string _dir = Directory.CreateTempSubdirectory("mpsb-").FullName;

    public void Dispose() => Directory.Delete(_dir, true);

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

    /// <summary>One node of the C test binary; its output lines are collected, and it dies with the test (by its own PID).</summary>
    sealed class CPeer : IDisposable
    {
        readonly Process _p = new();
        readonly ConcurrentQueue<string> _lines = new();

        public CPeer(IEnumerable<string> args)
        {
            _p.StartInfo = new ProcessStartInfo(Binary!) { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false };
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

        public async Task Expect(string prefix, int ms = 10_000) =>
            Assert.True(await WaitAsync(() => Has(prefix), ms), $"no '{prefix}' from the C side:\n{Log}");

        public async Task<int> ExitCode(int ms)
        {
            Assert.True(await WaitAsync(() => _p.HasExited, ms), $"the C side did not exit:\n{Log}");
            _p.WaitForExit();
            return _p.ExitCode;
        }

        public void Dispose()
        {
            try
            {
                _p.Kill();
            }
            catch (InvalidOperationException)
            {
                // it exited by itself
            }
            _p.WaitForExit(3000);
            _p.Dispose();
        }
    }

    async Task<CPeer> C(string role, string key, params string[] more)
    {
        var peer = new CPeer(["--peer", role, _dir, CId.ToString(), "CNode", key, "--friend", $"{CsId}:CsNode:{SteamWire.GameAppId}", "--seconds", "30", .. more]);
        try
        {
            await peer.Expect("READY");
        }
        catch
        {
            peer.Dispose();
            throw;
        }
        return peer;
    }

    BridgeSteamApi Cs() => new(_dir, CsId, "CsNode", new SteamFriend(CId, "CNode", SteamWire.GameAppId, true));

    static SteamClientTransport Client(BridgeSteamApi api, string key) =>
        new(new SteamRuntime(() => api, () => true), key, new HashSet<uint> { SteamWire.GameAppId }, connectTimeout: TimeSpan.FromSeconds(10));

    sealed class Host : IAsyncDisposable
    {
        public readonly ConcurrentQueue<IRelayPeer> Connected = new();
        public readonly ConcurrentQueue<RelayPacket> Received = new();
        public readonly ConcurrentQueue<PeerClosed> Closed = new();
        readonly CancellationTokenSource _cts = new();
        readonly Task _run;

        public Host(BridgeSteamApi api, string key, byte[]? greet)
        {
            var listener = new SteamHostListener(new SteamRuntime(() => api, () => true));
            _run = listener.RunAsync(new PeerEvents((p, _) => { Connected.Enqueue(p); if (greet is not null) p.Send(greet); },
                (_, pk) => Received.Enqueue(pk), (_, c) => Closed.Enqueue(c)), key, () => true, _cts.Token);
        }

        public async ValueTask DisposeAsync()
        {
            await _cts.CancelAsync();
            await _run; // a second call finds it done
        }
    }

    // ---------------------------------------------------------------- C host, relay joiner

    [NeedsCSteamPeerFact]
    public async Task CHost_RelayJoiner_connects_and_echoes_200_KB()
    {
        using var host = await C("host", Key, "--echo");
        await using var transport = Client(Cs(), Key);
        await using var link = transport.Open();
        using var cts = new CancellationTokenSource(15_000);
        var peer = await link.ConnectAsync(cts.Token);
        await host.Expect($"CONNECTED steam:CsNode {CsId}");

        var message = Message(200_000, 7); // more than three datagrams of the double
        peer.Send(message);
        var back = await link.Incoming.ReadAsync(cts.Token);
        Assert.Equal(RelayPacketKind.Json, back.Kind);
        Assert.Equal(Fnv(message.AsSpan(1)), Fnv(back.Data));
        await host.Expect($"PACKET 200000 {Fnv(message)}");

        await link.DisposeAsync(); // the joiner leaves: Bye ends it on the C host (why 1 = remote)
        await host.Expect("CLOSED 1 0");
    }

    [NeedsCSteamPeerFact]
    public async Task CHost_refuses_a_relay_joiner_with_the_wrong_code()
    {
        using var host = await C("host", Key);
        await using var transport = Client(Cs(), WrongKey);
        await using var link = transport.Open();
        using var cts = new CancellationTokenSource(15_000);
        await Assert.ThrowsAnyAsync<Exception>(() => link.ConnectAsync(cts.Token));
        Assert.Equal("wrong_code", link.Failure);
        Assert.False(host.Has("CONNECTED"));
    }

    // ---------------------------------------------------------------- relay host, C joiner

    [NeedsCSteamPeerFact]
    public async Task RelayHost_CJoiner_connects_and_packets_flow_both_ways()
    {
        var greet = Message(150_000, 3);
        await using var host = new Host(Cs(), Key, greet);
        var pkt = Path.Combine(_dir, "pkt");
        var mine = Message(70_000, 5);
        await File.WriteAllBytesAsync(pkt, mine);
        using var joiner = await C("join", Key, "--send", pkt, "--echo");

        // the joiner's own packet and the echo of the greeting arrive; then the host stops and its Bye ends the joiner (why 1 = remote)
        Assert.True(await WaitAsync(() => host.Received.Count >= 2, 15_000), joiner.Log);
        var want = new[] { Fnv(mine.AsSpan(1)), Fnv(greet.AsSpan(1)) }.Order();
        Assert.Equal(want, host.Received.Select(r => Fnv(r.Data)).Order());
        await host.DisposeAsync();
        Assert.Equal(0, await joiner.ExitCode(15_000));
        Assert.True(joiner.Has($"CONNECTED steam:CsNode {CsId}") && joiner.Has($"PACKET 150000 {Fnv(greet)}") && joiner.Has("CLOSED 1 0"), joiner.Log);
        Assert.Single(host.Connected);
    }

    [NeedsCSteamPeerFact]
    public async Task RelayHost_refuses_a_C_joiner_with_the_wrong_code()
    {
        await using var host = new Host(Cs(), Key, null);
        using var joiner = await C("join", WrongKey);
        Assert.Equal(0, await joiner.ExitCode(20_000));
        Assert.True(joiner.Has("CLOSED 3 0"), joiner.Log); // why 3 = wrong code
        Assert.Empty(host.Connected);
    }
}

/// <summary>
/// ISteamApi over the lab double's datagrams (native/shim-spike/labfake_msgs.c, header there): node socket &lt;dir&gt;/&lt;id&gt;;
/// 'M' 'S' type, sender u64 LE; type 1 a message part (total u32, offset u32, at most 60000 bytes), type 2 an invitation.
/// Like the double: messages from someone who is neither a friend nor written to are dropped; a full buffer on the first part is
/// LimitExceeded, later parts wait up to 2 s. Tests only.
/// </summary>
sealed class BridgeSteamApi : ISteamApi
{
    const int Header = 11, PartHeader = 19, PartMax = 60000, WaitMs = 2000;
    readonly string _dir;
    readonly Socket _socket = new(AddressFamily.Unix, SocketType.Dgram, ProtocolType.Unspecified);
    readonly object _gate = new();
    readonly SteamFriend[] _friends;
    readonly HashSet<ulong> _accepted = [];
    readonly byte[] _in = new byte[PartHeader + PartMax];
    MemoryStream? _message;
    ulong _messageFrom;
    uint _messageTotal;

    public BridgeSteamApi(string dir, ulong id, string name, params SteamFriend[] friends)
    {
        _dir = dir;
        MyId = id;
        MyName = name;
        _friends = friends;
        _socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.SendBuffer, 4 << 20);
        _socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReceiveBuffer, 4 << 20);
        _socket.Bind(new UnixDomainSocketEndPoint(Path.Combine(dir, id.ToString())));
        _socket.Blocking = false;
    }

    public ulong MyId { get; }
    public string MyName { get; }
    public string RelayStatus => "Current";
    public Dictionary<string, string> Presence { get; } = [];
    public event Action<ulong, string>? JoinRequested;

    public IReadOnlyList<SteamFriend> Friends() => _friends;
    public string NameOf(ulong id) => _friends.FirstOrDefault(f => f.Id == id).Name ?? "";
    public bool IsFriend(ulong id) => _friends.Any(f => f.Id == id);
    public void SetRichPresence(string key, string value) => Presence[key] = value;
    public void ClearRichPresence() => Presence.Clear();
    public string LaunchCommandLine() => "";

    byte[] Head(byte type, int extra)
    {
        var g = new byte[Header + extra];
        g[0] = (byte)'M';
        g[1] = (byte)'S';
        g[2] = type;
        BitConverter.TryWriteBytes(g.AsSpan(3), MyId);
        return g;
    }

    SocketError Datagram(ulong to, byte[] g, int length, bool wait)
    {
        var at = new UnixDomainSocketEndPoint(Path.Combine(_dir, to.ToString()));
        for (var waited = 0; ; waited += 10)
        {
            try
            {
                _socket.SendTo(g, 0, length, SocketFlags.None, at);
                return SocketError.Success;
            }
            catch (SocketException ex) when (ex.SocketErrorCode is SocketError.WouldBlock or SocketError.NoBufferSpaceAvailable)
            {
                if (!wait || waited >= WaitMs)
                    return ex.SocketErrorCode;
                Thread.Sleep(10);
            }
            catch (SocketException ex)
            {
                return ex.SocketErrorCode;
            }
        }
    }

    public SteamSendResult Send(ulong to, byte[] data)
    {
        if (data.Length == 0 || data.Length > SteamWire.MaxMessageBytes)
            return SteamSendResult.Failed;
        lock (_gate)
        {
            _accepted.Add(to); // sending opens the session from our side, as in Steam
            var g = Head(1, 8 + Math.Min(data.Length, PartMax));
            BitConverter.TryWriteBytes(g.AsSpan(Header), (uint)data.Length);
            for (var off = 0; off < data.Length;)
            {
                var take = Math.Min(data.Length - off, PartMax);
                BitConverter.TryWriteBytes(g.AsSpan(Header + 4), (uint)off);
                data.AsSpan(off, take).CopyTo(g.AsSpan(PartHeader));
                var r = Datagram(to, g, PartHeader + take, off != 0);
                if (r != SocketError.Success)
                    return off == 0 && r is SocketError.WouldBlock or SocketError.NoBufferSpaceAvailable ? SteamSendResult.LimitExceeded : SteamSendResult.Failed;
                off += take;
            }
            return SteamSendResult.Ok;
        }
    }

    public bool InviteUserToGame(ulong friend, string connect)
    {
        if (!IsFriend(friend))
            return false;
        var text = Encoding.ASCII.GetBytes(connect);
        var g = Head(2, text.Length);
        text.CopyTo(g, Header);
        lock (_gate)
            return Datagram(friend, g, g.Length, true) == SocketError.Success;
    }

    public void Pump(List<SteamInbound> inbound)
    {
        var joins = new List<(ulong, string)>();
        lock (_gate)
            while (_socket.Available > 0)
            {
                var n = _socket.Receive(_in);
                if (n < Header || _in[0] != 'M' || _in[1] != 'S')
                    continue;
                var from = BitConverter.ToUInt64(_in, 3);
                if (!IsFriend(from) && !_accepted.Contains(from))
                    continue; // Steam accepts sessions of friends only
                if (_in[2] == 2)
                {
                    joins.Add((from, Encoding.ASCII.GetString(_in, Header, n - Header)));
                    continue;
                }
                if (_in[2] != 1 || n < PartHeader)
                    continue;
                uint total = BitConverter.ToUInt32(_in, Header), off = BitConverter.ToUInt32(_in, Header + 4);
                if (off == 0)
                    (_message, _messageFrom, _messageTotal) = (new MemoryStream(), from, total);
                if (_message is null || from != _messageFrom || total != _messageTotal || off != _message.Length
                    || n - PartHeader > total - off || total == 0 || total > SteamWire.MaxMessageBytes)
                {
                    _message = null;
                    continue;
                }
                _message.Write(_in, PartHeader, n - PartHeader);
                if (_message.Length == total)
                {
                    inbound.Add(new SteamInbound(from, _message.ToArray()));
                    _message = null;
                }
            }
        foreach (var (from, connect) in joins)
            JoinRequested?.Invoke(from, connect);
    }

    public void Dispose() => _socket.Dispose();
}
