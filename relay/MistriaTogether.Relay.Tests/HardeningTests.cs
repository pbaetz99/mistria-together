using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Collections.Concurrent;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Snapshots;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

public sealed class HardeningTests
{
    [Theory]
    [InlineData(null, "momi-mp")]
    [InlineData("", "momi-mp")]
    [InlineData("   ", "momi-mp")]
    [InlineData("abc123", "momi-mp/abc123")]
    [InlineData(" abc123 ", "momi-mp/abc123")]
    public void KeyForAppendsJoinCodeOnlyWhenSet(string? code, string expected) =>
        Assert.Equal(expected, RelayProtocol.KeyFor(code));

    [Fact]
    public void DifferentJoinCodesProduceDifferentKeys() =>
        Assert.NotEqual(RelayProtocol.KeyFor("right"), RelayProtocol.KeyFor("wrong"));

    [Theory]
    [InlineData("{\"mode\":\"host\",\"join_code\":\"s3cret\"}", "s3cret")]
    [InlineData("{\"mode\":\"host\"}", "")]
    [InlineData("{\"mode\":\"host\",\"join_code\":42}", "")]
    public void ControlFileReadsOptionalJoinCode(string json, string expected) =>
        Assert.Equal(expected, JsonSerializer.Deserialize<RelayControl>(json)!.JoinCode);

    [Fact]
    public async Task AutoRelayPassesJoinCodeFromControlFile()
    {
        var dir = Directory.CreateTempSubdirectory("momi-auto").FullName;
        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var seen = new TaskCompletionSource<(string Host, int Port, string Code)>();
            var auto = new AutoRelay(7777, dir, Path.Combine(dir, "remote.json"), new StatusReporter(dir),
                (_, _) => Task.FromResult<RelayControl?>(new RelayControl { Mode = "join", Ip = " 10.0.0.2 ", Seq = 1, JoinCode = "s3cret" }),
                (_, _, _, _) => Task.FromResult(0),
                (host, port, code, _) => { seen.TrySetResult((host, port, code)); return Task.FromResult(0); });
            var run = auto.RunAsync(cts.Token);

            var result = await seen.Task.WaitAsync(cts.Token);
            await cts.CancelAsync();
            await run;

            Assert.Equal(("10.0.0.2", 7777, "s3cret"), result);
        }
        finally { Directory.Delete(dir, true); }
    }

    static async Task<JsonObject> StatusAsync(StatusReporter reporter, string dir)
    {
        await reporter.WriteOnceAsync(CancellationToken.None);
        return JsonNode.Parse(await File.ReadAllTextAsync(Path.Combine(dir, "mp_status.json")))!.AsObject();
    }

    [Fact]
    public async Task AutoRelayReportsASessionThatDiedOfAnException()
    {
        var dir = Directory.CreateTempSubdirectory("momi-auto").FullName;
        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var reporter = new StatusReporter(dir);
            var auto = new AutoRelay(7777, dir, Path.Combine(dir, "remote.json"), reporter,
                (_, _) => Task.FromResult<RelayControl?>(new RelayControl { Mode = "host", Seq = 1 }),
                (_, _, _, _) => Task.FromException<int>(new IOException("boom")),
                (_, _, _, _) => Task.FromResult(0));
            var run = auto.RunAsync(cts.Token);

            await Task.Delay(300);
            var status = await StatusAsync(reporter, dir);
            await cts.CancelAsync();
            await run;

            Assert.Equal("error", status["state"]!.GetValue<string>());
            Assert.Equal("host", status["role"]!.GetValue<string>());
            Assert.Equal("relay_error", status["detail"]!.GetValue<string>());
        }
        finally { Directory.Delete(dir, true); }
    }

    sealed class StatusOnlyListener(string? key) : IPeerListener
    {
        public async Task RunAsync(PeerEvents events, string _, Func<bool> __, CancellationToken ct)
        {
            events.Status?.Invoke(key);
            try { await Task.Delay(Timeout.Infinite, ct); } catch (OperationCanceledException) { }
        }
    }

    [Theory]
    [InlineData("steam_off")]
    [InlineData(null)]
    public async Task HostShowsWhatItsSteamDoorReports(string? key)
    {
        var dir = Directory.CreateTempSubdirectory("momi-door").FullName;
        try
        {
            using var probe = new System.Net.Sockets.UdpClient(0);
            var port = ((System.Net.IPEndPoint)probe.Client.LocalEndPoint!).Port;
            probe.Dispose();
            var reporter = new StatusReporter(dir);
            var host = new RelayHost(port, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), reporter, "abc", new StatusOnlyListener(key));
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var run = host.RunAsync(cts.Token);

            JsonObject status;
            do status = await StatusAsync(reporter, dir);
            while (status["state"]!.GetValue<string>() != "listening" && !cts.IsCancellationRequested);
            await Task.Delay(100);
            status = await StatusAsync(reporter, dir);

            Assert.Equal("listening", status["state"]!.GetValue<string>());
            Assert.Equal(key, status["detail"]?.GetValue<string>());
            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public async Task HostReportsABusyPortInsteadOfAnOpenFarm()
    {
        var dir = Directory.CreateTempSubdirectory("momi-port").FullName;
        try
        {
            using var taken = new System.Net.Sockets.UdpClient(new System.Net.IPEndPoint(System.Net.IPAddress.Any, 0));
            var port = ((System.Net.IPEndPoint)taken.Client.LocalEndPoint!).Port;
            var reporter = new StatusReporter(dir);
            var host = new RelayHost(port, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), reporter, "abc");
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

            var exit = await host.RunAsync(cts.Token);
            var status = await StatusAsync(reporter, dir);

            Assert.Equal(1, exit);
            Assert.Equal("error", status["state"]!.GetValue<string>());
            Assert.Equal("port_busy", status["detail"]!.GetValue<string>());
        }
        finally { Directory.Delete(dir, true); }
    }

    static RelayListener NewListener(HandshakeGuard? guard = null, Func<long>? clock = null) =>
        new("momi-mp/right", (_, _) => { }, (_, _) => { }, (_, _) => { }, guard: guard, clock: clock);

    [Theory]
    [InlineData(true, RelayProtocol.UdpVersion, null, true)]
    [InlineData(true, "momi-mp/right", RejectReason.VersionMismatch, false)] // the old way of sending the code in the clear
    [InlineData(true, null, RejectReason.VersionMismatch, false)]
    [InlineData(false, RelayProtocol.UdpVersion, RejectReason.SessionFull, false)]
    [InlineData(false, "momi-mp/right", RejectReason.VersionMismatch, false)]
    public void ConnectionRequestIsScreenedForRoomThenVersion(bool hasRoom, string? version, RejectReason? expected, bool accepted)
    {
        var screened = NewListener().Screen("udp:1.2.3.4", version, hasRoom);
        Assert.Equal(expected, screened.Reason);
        Assert.Equal(accepted, screened.Accept);
    }

    [Fact]
    public void ConnectionRequestsAreRatedPerAddressAndForTheWholeHost()
    {
        var now = 0L;
        var listener = NewListener(new HandshakeGuard(() => now), () => now);
        Assert.True(listener.Screen("udp:1.1.1.1", RelayProtocol.UdpVersion, true).Accept);
        Assert.True(listener.Screen("udp:1.1.1.1", RelayProtocol.UdpVersion, true).Accept);
        var flooded = listener.Screen("udp:1.1.1.1", RelayProtocol.UdpVersion, true);
        Assert.False(flooded.Accept);
        Assert.Null(flooded.Reason); // dropped silently: a flood costs nothing
        Assert.True(listener.Screen("udp:2.2.2.2", RelayProtocol.UdpVersion, true).Accept); // another address is not affected

        // Many addresses together hit the host-wide cap.
        var accepted = Enumerable.Range(0, 40).Count(i => listener.Screen($"udp:9.9.9.{i}", RelayProtocol.UdpVersion, true).Accept);
        Assert.InRange(accepted, 1, HandshakeGuard.HostBurst);
    }

    [Theory]
    [InlineData(LiteNetLib.DisconnectReason.ConnectionRejected, (byte)RejectReason.WrongCode, "wrong_code")]
    [InlineData(LiteNetLib.DisconnectReason.ConnectionRejected, null, "wrong_code")]
    [InlineData(LiteNetLib.DisconnectReason.ConnectionRejected, (byte)RejectReason.SessionFull, "session_full")]
    [InlineData(LiteNetLib.DisconnectReason.ConnectionRejected, (byte)RejectReason.VersionMismatch, "version_mismatch")]
    [InlineData(LiteNetLib.DisconnectReason.RemoteConnectionClose, (byte)RejectReason.WrongCode, "wrong_code")]
    [InlineData(LiteNetLib.DisconnectReason.RemoteConnectionClose, (byte)RejectReason.SessionFull, "session_full")]
    [InlineData(LiteNetLib.DisconnectReason.ConnectionFailed, null, "unreachable")]
    [InlineData(LiteNetLib.DisconnectReason.Timeout, null, "unreachable")]
    [InlineData(LiteNetLib.DisconnectReason.HostUnreachable, null, "unreachable")]
    [InlineData(LiteNetLib.DisconnectReason.UnknownHost, null, "unreachable")]
    [InlineData(LiteNetLib.DisconnectReason.RemoteConnectionClose, null, null)]
    [InlineData(LiteNetLib.DisconnectReason.DisconnectPeerCalled, null, null)]
    public void DisconnectMapsToAFixedStatusKey(LiteNetLib.DisconnectReason reason, byte? code, string? expected) =>
        Assert.Equal(expected, RelayListener.StatusKeyFor(reason, code));

    [Fact]
    public void FirstStateBindsPlayerIdAndLaterIdHeldByAnotherOwnerIsRejected()
    {
        var bindings = new PlayerBindings();
        var host = new object();
        var other = new object();
        var peer = new object();
        bindings.BindLocal(host, "host-id");
        bindings.Bind(other, "other-id");

        Assert.Equal(BindResult.Ok, bindings.Bind(peer, "a1b2c3d4e5f60718"));
        Assert.Equal(BindResult.Ok, bindings.Bind(peer, "a1b2c3d4e5f60718"));
        Assert.Equal(BindResult.Mismatch, bindings.Bind(peer, "host-id"));
        Assert.Equal(BindResult.Mismatch, bindings.Bind(peer, "other-id"));
        Assert.Equal(BindResult.Ok, bindings.Bind(peer, "a1b2c3d4e5f60718"));
    }

    [Fact]
    public void LaterFreePlayerIdRebindsTheConnectionAndFreesTheOldId()
    {
        var bindings = new PlayerBindings();
        var peer = new object();
        bindings.Bind(peer, "stale-id");

        Assert.Equal(BindResult.Rebound, bindings.Bind(peer, "real-id"));
        Assert.Equal(BindResult.Ok, bindings.Bind(peer, "real-id"));
        Assert.Equal(BindResult.Ok, bindings.Bind(new object(), "stale-id"));
        Assert.Equal("real-id", bindings.Release(peer));
    }

    [Fact]
    public void RebindAfterLosingIdToLocalPlayerIsAPlainBind()
    {
        var bindings = new PlayerBindings();
        var host = new object();
        var peer = new object();
        bindings.Bind(peer, "shared-id");
        bindings.BindLocal(host, "shared-id");

        Assert.Equal(BindResult.Ok, bindings.Bind(peer, "own-id"));
        Assert.Equal(BindResult.Duplicate, bindings.Bind(new object(), "shared-id"));
    }

    [Fact]
    public void SecondPeerWithBoundPlayerIdIsRejectedUntilFirstReleases()
    {
        var bindings = new PlayerBindings();
        var first = new object();
        var second = new object();
        bindings.Bind(first, "same-id");

        Assert.Equal(BindResult.Duplicate, bindings.Bind(second, "same-id"));
        Assert.Equal("same-id", bindings.Release(first));
        Assert.Equal(BindResult.Ok, bindings.Bind(second, "same-id"));
    }

    [Theory]
    [InlineData("")]
    [InlineData(" ")]
    [InlineData(null)]
    public void EmptyPlayerIdIsInvalid(string? id) =>
        Assert.Equal(BindResult.Invalid, new PlayerBindings().Bind(new object(), id));

    [Fact]
    public void PlayerIdIsOpaqueUpToSixtyFourChars()
    {
        var bindings = new PlayerBindings();

        Assert.Equal(BindResult.Ok, bindings.Bind(new object(), "Name|Farm"));
        Assert.Equal(BindResult.Ok, bindings.Bind(new object(), new string('x', RelayLimits.MaxPlayerIdChars)));
        Assert.Equal(BindResult.Invalid, bindings.Bind(new object(), new string('y', RelayLimits.MaxPlayerIdChars + 1)));
    }

    [Fact]
    public void LocalPlayerIdWinsOverRemoteClaim()
    {
        var bindings = new PlayerBindings();
        var host = new object();
        var peer = new object();
        bindings.Bind(peer, "host-id");

        bindings.BindLocal(host, "host-id");

        Assert.Equal(BindResult.Duplicate, bindings.Bind(peer, "host-id"));
        Assert.Null(bindings.Release(peer));
        Assert.Equal(BindResult.Duplicate, bindings.Bind(new object(), "host-id"));
    }

    [Fact]
    public void SnapshotGateAllowsOneRequestPerIntervalAndNeverTwoAtOnce()
    {
        var gate = new SnapshotRequestGate(TimeSpan.FromSeconds(5));
        var t0 = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc);

        Assert.True(gate.TryBegin(t0));
        Assert.False(gate.TryBegin(t0.AddSeconds(60)));
        gate.End(t0.AddSeconds(60));
        Assert.False(gate.TryBegin(t0.AddSeconds(64)));
        Assert.True(gate.TryBegin(t0.AddSeconds(65)));
    }

    [Fact]
    public void RejectedSnapshotRequestDoesNotPoisonLaterOnes()
    {
        var gate = new SnapshotRequestGate(TimeSpan.FromSeconds(5));
        var t0 = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        Assert.True(gate.TryBegin(t0));
        gate.End(t0);

        Assert.False(gate.TryBegin(t0.AddSeconds(1)));
        Assert.False(gate.TryBegin(t0.AddSeconds(4.9)));
        Assert.True(gate.TryBegin(t0.AddSeconds(5)));
    }

    [Fact]
    public void UntrustedLogTextHasNoControlCharsAndIsCapped()
    {
        var text = RelayLogger.Untrusted("evil\n[12:00:00] fake\u001b[31m" + new string('x', 200));

        Assert.DoesNotContain(text, char.IsControl);
        Assert.StartsWith("evil?[12:00:00] fake?[31m", text);
        Assert.True(text.Length <= RelayLimits.MaxPlayerIdChars + 1, text);
        Assert.Equal("", RelayLogger.Untrusted(null));
        Assert.Equal("Name|Farm", RelayLogger.Untrusted("Name|Farm"));
    }

    [Fact]
    public void MaxPlayersIsHostPlusOneJoiner()
    {
        Assert.Equal(2, RelayLimits.MaxPlayers);
        Assert.Equal(1, RelayLimits.MaxRemotePeers);
    }

    [Fact]
    public void JsonPacketLimitIsOneMebibyte() => Assert.Equal(1 << 20, RelayLimits.MaxJsonBytes);

    [Fact]
    public void JsonPacketAtLimitDecodesAndOneByteOverIsRejected()
    {
        var packet = new byte[1 + RelayLimits.MaxJsonBytes + 1];
        packet[0] = (byte)RelayPacketKind.Json;

        Assert.True(RelayPacketCodec.TryDecode(packet.AsSpan(0, packet.Length - 1), out _));
        Assert.False(RelayPacketCodec.TryDecode(packet, out _));
    }

    [Fact]
    public void SnapshotChunkAtLimitDecodesAndOneByteOverIsRejected()
    {
        var atLimit = RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, 0, new byte[RelayLimits.MaxSnapshotChunkBytes]);
        var over = RelayPacketCodec.EncodeSnapshotChunk(SnapshotFileId.World, 0, new byte[RelayLimits.MaxSnapshotChunkBytes + 1]);

        Assert.True(RelayLimits.SnapshotChunkBytes <= RelayLimits.MaxSnapshotChunkBytes);
        Assert.True(RelayPacketCodec.TryDecode(atLimit, out _));
        Assert.False(RelayPacketCodec.TryDecode(over, out _));
    }

    [Theory]
    [InlineData("{")]
    [InlineData("[1,2,3]")]
    [InlineData("\"text\"")]
    [InlineData("null")]
    [InlineData("{\"player_id\":42}")]
    [InlineData("{\"player_id\":{}}")]
    [InlineData("{\"mp_msg\":7}")]
    [InlineData("{\"mp_msg\":\"snap_begin\",\"name\":5,\"chunks\":\"x\"}")]
    [InlineData("{\"mp_msg\":\"snap_begin\",\"chunks\":1e99}")]
    [InlineData("{\"players\":\"nope\",\"mp_msg\":[]}")]
    [InlineData("{\"player_id\":\"j\",\"name\":\"\\ud800\"}")]
    public void MalformedJsonNeverThrows(string json) =>
        Assert.Null(Record.Exception(() => RelayMessageParser.Parse(json)));

    [Theory]
    [InlineData("{\"player_id\":\"j\",\"name\":\"\\ud800\"}")]
    [InlineData("{\"player_id\":\"j\",\"\\ud800\":1}")]
    [InlineData("{\"player_id\":\"j\",\"a\":{\"\\ud800\":1}}")]
    public void StateThatCannotBeReserializedIsRejected(string json)
    {
        Assert.Null(RelayMessageParser.Parse(json));
        Assert.Null(PlayerState.Parse(json));
    }

    public static IEnumerable<object[]> PeerPayloads()
    {
        yield return ["{\"player_id\":\"j\",\"a\":{\"k\":1,\"k\":2}}"];
        yield return ["{\"player_id\":\"j\",\"a\":1,\"a\":2}"];
        yield return ["{\"player_id\":\"j\",\"name\":\"\\ud800\"}"];
        yield return ["{\"player_id\":\"j\",\"a\":{\"\\ud800\":1}}"];
        yield return ["{\"player_id\":\"j\",\"\\ud800\":1}"];
        yield return ["{\"player_id\":\"j\",\"n\":1e999999}"];
        yield return ["{\"player_id\":\"j\",\"d\":" + new string('[', 62) + new string(']', 62) + "}"];
        yield return ["{\"player_id\":\"j\",\"d\":" + new string('[', 63) + new string(']', 63) + "}"];
    }

    [Theory]
    [MemberData(nameof(PeerPayloads))]
    public void AcceptedStateAlwaysSurvivesTheHostRemoteBuild(string json)
    {
        if (RelayMessageParser.Parse(json) is not PlayerState state)
            return;
        var states = new ConcurrentDictionary<string, JsonObject> { ["j"] = state.Payload, ["h"] = new JsonObject { ["player_id"] = "h" } };

        Assert.Null(Record.Exception(() => RelayHost.BuildRemoteJson(states, "h")));
    }

    [Fact]
    public void DeeplyNestedJsonNeverThrows() =>
        Assert.Null(RelayMessageParser.Parse(new string('[', 5000)));

    [Fact]
    public void UnknownEventKindsPassThroughUnchanged()
    {
        const string json = "{\"player_id\":\"joiner\",\"name\":\"Ari\",\"events\":[{\"k\":\"p_quest\",\"s\":7,\"data\":{\"x\":[1,2,{\"y\":null}]}},{\"k\":\"brand_new_kind\"}]}";
        var state = Assert.IsType<PlayerState>(RelayMessageParser.Parse(json));
        var states = new ConcurrentDictionary<string, JsonObject> { [state.PlayerId] = state.Payload };

        var remote = RelayHost.BuildRemoteJson(states, "host");
        var roundTrip = Encoding.UTF8.GetString(RelayPacketCodec.EncodeJson(state).AsSpan(1));

        Assert.Equal("{\"players\":[" + json + "]}", remote);
        Assert.Equal(json, roundTrip);
    }

    [Theory]
    [InlineData("../evil.json")]
    [InlineData("/tmp/evil.json")]
    [InlineData("..\\evil.json")]
    [InlineData("sub/world_snapshot.json")]
    [InlineData("mp_control.json")]
    public async Task SnapshotReceiverNeverWritesOutsideItsTwoKnownFiles(string name)
    {
        var root = Directory.CreateTempSubdirectory("momi-snap").FullName;
        var mpDir = Directory.CreateDirectory(Path.Combine(root, "momi_mp")).FullName;
        try
        {
            using var receiver = new SnapshotReceiver(mpDir);

            await receiver.HandleAsync(new SnapshotBegin(name, 1, 3), CancellationToken.None);
            await receiver.HandleChunkAsync(SnapshotFileId.World, 0, [1, 2, 3], CancellationToken.None);
            await receiver.HandleAsync(new SnapshotEnd(name), CancellationToken.None);
            await receiver.HandleAsync(new SnapshotDone(), CancellationToken.None);

            Assert.Empty(Directory.GetFileSystemEntries(mpDir));
            Assert.Single(Directory.GetFileSystemEntries(root));
        }
        finally { Directory.Delete(root, true); }
    }

    [Fact]
    public async Task SnapshotReceiverRejectsOversizedFileAndNullNames()
    {
        var mpDir = Directory.CreateTempSubdirectory("momi-snap").FullName;
        try
        {
            using var receiver = new SnapshotReceiver(mpDir);
            var nullBegin = (SnapshotBegin)RelayMessageParser.ParseControl("{\"mp_msg\":\"snap_begin\",\"chunks\":1,\"bytes\":1}")!;
            var nullEnd = (SnapshotEnd)RelayMessageParser.ParseControl("{\"mp_msg\":\"snap_end\"}")!;

            await receiver.HandleAsync(new SnapshotBegin("world_snapshot.json", 1, RelayLimits.MaxSnapshotFileBytes + 1), CancellationToken.None);
            await receiver.HandleAsync(new SnapshotBegin("world_snapshot.json", 5, 4), CancellationToken.None);
            await receiver.HandleAsync(nullBegin, CancellationToken.None);
            await receiver.HandleAsync(nullEnd, CancellationToken.None);

            Assert.Empty(Directory.GetFileSystemEntries(mpDir));
        }
        finally { Directory.Delete(mpDir, true); }
    }
}
