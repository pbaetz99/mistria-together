using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;

namespace MistriaTogether.Relay.IntegrationTests;

public sealed class RelayIntegrationTests
{
    const string TestCode = "integration-test-code-4c1e";

    [Fact(Timeout = 60000)]
    public async Task HostAndClientExchangeStateAndClientCanReconnect()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        Assert.True(await WaitUntilAsync(() => File.Exists(Path.Combine(workspace.HostDirectory, "mp_status.json")), TimeSpan.FromSeconds(10)));
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        await WriteStateAsync(workspace.ClientDirectory, "client-player");
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(Path.Combine(workspace.HostDirectory, "remote.json"), "client-player"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(Path.Combine(workspace.ClientDirectory, "remote.json"), "host-player"), TimeSpan.FromSeconds(15)));
        client.Stop();
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 0), TimeSpan.FromSeconds(10)));
        using var reconnectedClient = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1), TimeSpan.FromSeconds(15)));
    }

    [Fact(Timeout = 60000)]
    public async Task CrashReportsGoFromTheJoinerToTheHostOnly()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        // Each side has its own game data dir (the parent of momi_mp) with its own error_log.json.
        var hostMp = workspace.CreateAdditionalDirectory(Path.Combine("hostdata", "momi_mp"));
        var clientMp = workspace.CreateAdditionalDirectory(Path.Combine("clientdata", "momi_mp"));
        // A report only counts from a session that has bound its player, so both sides have a state.
        await WriteStateAsync(hostMp, "host-player");
        await WriteStateAsync(clientMp, "client-player");
        using var host = RelayProcess.Start("host", port, hostMp);
        using var client = RelayProcess.Start("join", port, clientMp, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(hostMp, "mp_status.json"), 1), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        // The state file marks the first run done; only crashes after it count.
        Assert.True(await WaitUntilAsync(() => File.Exists(Path.Combine(hostMp, "crash_last.txt")) && File.Exists(Path.Combine(clientMp, "crash_last.txt")), TimeSpan.FromSeconds(10)));
        await File.WriteAllTextAsync(Path.Combine(workspace.PathOf("clientdata"), "log.txt"), "a\nb\nclient log\n");
        await File.WriteAllTextAsync(Path.Combine(workspace.PathOf("clientdata"), "error_log.json"), "{\"report\":\"client crashed\"}");
        await File.WriteAllTextAsync(Path.Combine(workspace.PathOf("hostdata"), "error_log.json"), "{\"report\":\"host crashed\"}");
        Assert.True(await WaitUntilAsync(() => CrashFileHasAsync(hostMp, "partner", ".json", "client crashed"), TimeSpan.FromSeconds(20)), host.Output + client.Output);
        // The host keeps its own report locally and never sends it to the joiner.
        Assert.True(await WaitUntilAsync(() => CrashFileHasAsync(hostMp, "own", ".json", "host crashed"), TimeSpan.FromSeconds(20)), host.Output + client.Output);
        await Task.Delay(TimeSpan.FromSeconds(3));
        Assert.False(await CrashFileHasAsync(clientMp, "partner", ".json", "host crashed"), host.Output + client.Output);
        Assert.True(await CrashFileHasAsync(hostMp, "partner", ".log.txt", "client log"));
        Assert.True(await CrashFileHasAsync(clientMp, "own", ".json", "client crashed"));
        Assert.Contains("[CRASH] partner crash report saved:", host.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task DiagReportsGoFromTheJoinerToTheHostOnly()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        var hostMp = workspace.CreateAdditionalDirectory(Path.Combine("hostdata", "momi_mp"));
        var clientMp = workspace.CreateAdditionalDirectory(Path.Combine("clientdata", "momi_mp"));
        await WriteStateAsync(hostMp, "host-player");
        await WriteStateAsync(clientMp, "client-player");
        // The reporter takes its role from the game's control file.
        await File.WriteAllTextAsync(Path.Combine(hostMp, "mp_control.json"), "{\"mode\":\"host\"}");
        await File.WriteAllTextAsync(Path.Combine(clientMp, "mp_control.json"), "{\"mode\":\"join\"}");
        using var host = RelayProcess.Start("host", port, hostMp);
        using var client = RelayProcess.Start("join", port, clientMp, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(hostMp, "mp_status.json"), 1), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        await File.WriteAllTextAsync(Path.Combine(clientMp, "diag_out.json"), "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"client lag\"}");
        await File.WriteAllTextAsync(Path.Combine(hostMp, "diag_out.json"), "{\"v\":1,\"seq\":1,\"kind\":\"tick\",\"sum\":\"host lag\"}");
        var reports = Path.Combine(hostMp, "diag_reports");
        Assert.True(await WaitUntilAsync(() => Task.FromResult(Directory.Exists(reports) && Directory.GetFiles(reports, "*-joiner-frame.json").Length == 1), TimeSpan.FromSeconds(30)), host.Output + client.Output);
        Assert.True(await WaitUntilAsync(() => Task.FromResult(Directory.GetFiles(reports, "*-host-tick.json").Length == 1), TimeSpan.FromSeconds(10)));
        await Task.Delay(TimeSpan.FromSeconds(3));
        Assert.Empty(Directory.GetFiles(Path.Combine(clientMp, "diag_reports"), "*-host-*.json"));
        Assert.Contains("[DIAG] partner report frame: client lag", host.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task FigurePartsGoFromTheJoinerToTheHostOnly()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        var hostMp = workspace.CreateAdditionalDirectory(Path.Combine("hostdata", "momi_mp"));
        var clientMp = workspace.CreateAdditionalDirectory(Path.Combine("clientdata", "momi_mp"));
        await WriteStateAsync(hostMp, "host-player");
        await WriteStateAsync(clientMp, "0123456789abcdef"); // an installation id: the host files her parts under c:<id>
        using var host = RelayProcess.Start("host", port, hostMp);
        using var client = RelayProcess.Start("join", port, clientMp, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(hostMp, "mp_status.json"), 1), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        Assert.True(await WaitUntilAsync(() => ContainsTextAsync(Path.Combine(hostMp, "mp_status.json"), "\"peer_key\":\"c:0123456789abcdef\""), TimeSpan.FromSeconds(10)), host.Output);
        // The wrong direction: a list in the host's folder is never sent.
        await File.WriteAllTextAsync(Path.Combine(hostMp, "fh_out.json"), "[{\"v\":1,\"s\":\"inv\",\"rev\":9,\"d\":{}}]");
        await File.WriteAllTextAsync(Path.Combine(clientMp, "fh_out.json"), "[{\"v\":1,\"s\":\"inv\",\"rev\":1,\"d\":{}},{\"v\":1,\"s\":\"core\",\"rev\":1,\"d\":{}}]");
        var hostIn = Path.Combine(hostMp, "fh_in.json");
        Assert.True(await WaitUntilAsync(() => ContainsTextAsync(hostIn, "\"s\":\"inv\""), TimeSpan.FromSeconds(10)), host.Output + client.Output);
        Assert.True(await ContainsTextAsync(hostIn, "\"key\":\"c:0123456789abcdef\""));
        File.Delete(hostIn); // the game took it: the second part follows in its own file
        Assert.True(await WaitUntilAsync(() => ContainsTextAsync(hostIn, "\"s\":\"core\""), TimeSpan.FromSeconds(10)), host.Output + client.Output);
        Assert.False(File.Exists(Path.Combine(clientMp, "fh_out.json")));
        await Task.Delay(TimeSpan.FromSeconds(1));
        Assert.True(File.Exists(Path.Combine(hostMp, "fh_out.json")));
        Assert.False(File.Exists(Path.Combine(clientMp, "fh_in.json")));
        // A player id stated later does not move the session onto another joiner's figure: its key stays.
        File.Delete(hostIn);
        await WriteStateAsync(clientMp, "fedcba9876543210");
        Assert.True(await WaitUntilAsync(() => Task.FromResult(host.Output.Contains("switched player_id")), TimeSpan.FromSeconds(10)), host.Output + client.Output);
        await File.WriteAllTextAsync(Path.Combine(clientMp, "fh_out.json"), "[{\"v\":1,\"s\":\"inv\",\"rev\":2,\"d\":{}}]");
        Assert.True(await WaitUntilAsync(() => ContainsTextAsync(hostIn, "\"rev\":2"), TimeSpan.FromSeconds(10)), host.Output + client.Output);
        Assert.True(await ContainsTextAsync(hostIn, "\"key\":\"c:0123456789abcdef\""), await File.ReadAllTextAsync(hostIn));
        Assert.DoesNotContain("0123456789abcdef", host.Output.Replace("player_id '0123456789abcdef'", ""));
    }

    [Fact(Timeout = 60000)]
    public async Task ClientReceivesCompleteBinaryWorldSnapshot()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        var requestPath = Path.Combine(workspace.HostDirectory, "mp_snap_request");
        Assert.True(await WaitUntilAsync(() => File.Exists(requestPath), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        var world = Encoding.UTF8.GetBytes("{\"world\":\"integration-test\"}");
        var terrain = Enumerable.Range(0, 4097).Select(value => (byte)(value % 251)).ToArray();
        await File.WriteAllBytesAsync(Path.Combine(workspace.HostDirectory, "world_snapshot.json"), world);
        await File.WriteAllBytesAsync(Path.Combine(workspace.HostDirectory, "world_farm_terrain.bin"), terrain);
        await File.WriteAllTextAsync(Path.Combine(workspace.HostDirectory, "mp_snap_ready"), "ready");
        Assert.True(await WaitUntilAsync(() => FilesEqualAsync(Path.Combine(workspace.ClientDirectory, "world_snapshot.json"), world), TimeSpan.FromSeconds(20)), host.Output + client.Output);
        Assert.True(await WaitUntilAsync(() => FilesEqualAsync(Path.Combine(workspace.ClientDirectory, "world_farm_terrain.bin"), terrain), TimeSpan.FromSeconds(20)));
        Assert.True(await WaitUntilAsync(() => File.Exists(Path.Combine(workspace.ClientDirectory, "mp_apply_world")), TimeSpan.FromSeconds(10)));
    }

    [Fact(Timeout = 60000)]
    public async Task HostRejectsPlayersBeyondTheLimit()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var clientOne = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        await WriteStateAsync(workspace.ClientDirectory, "client-one");
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(Path.Combine(workspace.HostDirectory, "remote.json"), "client-one"), TimeSpan.FromSeconds(15)));
        var secondDirectory = workspace.CreateAdditionalDirectory("client-two");
        await WriteStateAsync(secondDirectory, "client-two");
        using var clientTwo = RelayProcess.Start("join", port, secondDirectory, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => host.Output.Contains("session is full", StringComparison.Ordinal), TimeSpan.FromSeconds(15)), host.Output);
        Assert.True(await WaitUntilAsync(() => StatusIsAsync(Path.Combine(secondDirectory, "mp_status.json"), "error", "session_full"), TimeSpan.FromSeconds(15)), clientTwo.Output);
        await Task.Delay(1000);
        Assert.True(await StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1));
        Assert.False(await ContainsPlayerAsync(Path.Combine(workspace.HostDirectory, "remote.json"), "client-two"));
    }

    [Fact(Timeout = 60000)]
    public async Task JoinCodeMustMatch()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory, null, "--code", "right");
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using (var wrong = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1", "--code", "wrong"))
        using (var none = RelayProcess.Start("join", port, workspace.CreateAdditionalDirectory("no-code"), "127.0.0.1", "--code", ""))
        {
            Assert.True(await WaitUntilAsync(() => host.Output.Split("wrong join code").Length > 1, TimeSpan.FromSeconds(15)), host.Output);
            Assert.True(await StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 0));
            Assert.Contains("No join code set", none.Output);
            Assert.True(await WaitUntilAsync(() => Task.FromResult(none.HasExited), TimeSpan.FromSeconds(15)), none.Output);
            Assert.Equal(1, none.ExitCode);
            // The reason byte reaches the joiner, who reports it for the game to show.
            Assert.True(await WaitUntilAsync(() => StatusIsAsync(Path.Combine(workspace.ClientDirectory, "mp_status.json"), "error", "wrong_code"), TimeSpan.FromSeconds(15)), wrong.Output);
        }
        using var right = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1", "--code", "right");
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1), TimeSpan.FromSeconds(15)), host.Output + right.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task ClientReportsUnreachableHost()
    {
        using var workspace = new TestWorkspace();
        using var client = RelayProcess.Start("join", GetFreePort(), workspace.ClientDirectory, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => StatusIsAsync(Path.Combine(workspace.ClientDirectory, "mp_status.json"), "error", "unreachable"), TimeSpan.FromSeconds(30)), client.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task SecondRelayForTheSameFolderExitsQuietly()
    {
        using var workspace = new TestWorkspace();
        var status = Path.Combine(workspace.HostDirectory, "mp_status.json");
        using var first = RelayProcess.Start("host", GetFreePort(), workspace.HostDirectory);
        Assert.True(await WaitUntilAsync(() => File.Exists(status), TimeSpan.FromSeconds(10)), first.Output);
        using var second = RelayProcess.Start("join", GetFreePort(), workspace.HostDirectory, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => second.HasExited, TimeSpan.FromSeconds(15)), second.Output);
        Assert.Equal(0, second.ExitCode);
        Assert.Contains("already running", second.Output);
        Assert.False(first.HasExited);
        Assert.True(await WaitUntilAsync(() => StatusIsAsync(status, "listening", null), TimeSpan.FromSeconds(5)), first.Output);
        // A relay for another folder still starts.
        using var other = RelayProcess.Start("host", GetFreePort(), workspace.ClientDirectory);
        Assert.True(await WaitUntilAsync(() => File.Exists(Path.Combine(workspace.ClientDirectory, "mp_status.json")), TimeSpan.FromSeconds(10)), other.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task ClientRequestsFreshSnapshotAfterReconnect()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        var request = Path.Combine(workspace.HostDirectory, "mp_snap_request");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        using (var host = RelayProcess.Start("host", port, workspace.HostDirectory))
        {
            await CompleteEmptySnapshotAsync(workspace.HostDirectory);
            Assert.True(await WaitUntilAsync(() => File.Exists(Path.Combine(workspace.ClientDirectory, "mp_apply_world")), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        }
        File.Delete(request);
        using var restartedHost = RelayProcess.Start("host", port, workspace.HostDirectory);
        Assert.True(await WaitUntilAsync(() => File.Exists(request), TimeSpan.FromSeconds(40)), restartedHost.Output + client.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task HostRebindsJoinerToAFreePlayerIdButRejectsOneInUse()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        await WriteStateAsync(workspace.ClientDirectory, "first-id");
        var remote = Path.Combine(workspace.HostDirectory, "remote.json");
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(remote, "first-id"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        await WriteStateAsync(workspace.ClientDirectory, "host-player");
        Assert.True(await WaitUntilAsync(() => host.Output.Contains("Dropping packets", StringComparison.Ordinal), TimeSpan.FromSeconds(15)), host.Output);
        Assert.True(await ContainsPlayerAsync(remote, "first-id"));
        await File.WriteAllTextAsync(Path.Combine(workspace.ClientDirectory, "out.json"), "{\"player_id\":\"other-id\",\"tick\":2,\"events\":[{\"k\":\"p_new\"}]}");
        Assert.True(await WaitUntilAsync(() => ContainsTextAsync(remote, "p_new"), TimeSpan.FromSeconds(15)), host.Output);
        Assert.False(await ContainsPlayerAsync(remote, "first-id"), host.Output);
        Assert.False(host.HasExited);
    }

    [Fact(Timeout = 60000)]
    public async Task HostDropsItsOldStateWhenItsPlayerIdChanges()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-old");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        await WriteStateAsync(workspace.ClientDirectory, "client-player");
        var clientRemote = Path.Combine(workspace.ClientDirectory, "remote.json");
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(clientRemote, "host-old"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        await WriteStateAsync(workspace.HostDirectory, "host-new");
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(clientRemote, "host-new"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        Assert.False(await ContainsPlayerAsync(clientRemote, "host-old"), await File.ReadAllTextAsync(clientRemote));
    }

    // The lobby on the title (S51): a joiner on the title writes nothing until she has read the host's lobby state, so the host must send
    // it to a session that has not sent a state yet.
    [Fact(Timeout = 60000)]
    public async Task HostSendsItsStateToAJoinerWhoHasSentNone()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        await WriteStateAsync(workspace.HostDirectory, "host-player-2"); // a later state of the host, the way its heartbeat is
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(Path.Combine(workspace.ClientDirectory, "remote.json"), "host-player-2"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task OutJsonFromBeforeRelayStartIsNeverPublished()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        await WriteStaleStateAsync(workspace.HostDirectory, "stale-host");
        await WriteStaleStateAsync(workspace.ClientDirectory, "stale-client");
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        Assert.True(await WaitUntilAsync(() => StatusHasPeersAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        await Task.Delay(1500);
        var hostRemote = Path.Combine(workspace.HostDirectory, "remote.json");
        var clientRemote = Path.Combine(workspace.ClientDirectory, "remote.json");
        Assert.False(await ContainsPlayerAsync(hostRemote, "stale-client"), host.Output);
        Assert.False(await ContainsPlayerAsync(clientRemote, "stale-host"), client.Output);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        await WriteStateAsync(workspace.ClientDirectory, "client-player");
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(hostRemote, "client-player"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        Assert.True(await WaitUntilAsync(() => ContainsPlayerAsync(clientRemote, "host-player"), TimeSpan.FromSeconds(15)), host.Output + client.Output);
        Assert.False(await ContainsPlayerAsync(hostRemote, "stale-client"));
        Assert.False(await ContainsPlayerAsync(clientRemote, "stale-host"));
    }

    [Fact(Timeout = 60000)]
    public async Task HostSurvivesStateThatCannotBeReserialized()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory, null, "--code", "secret");
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var peer = await RawPeer.ConnectAsync(port, "secret");
        peer.SendJson("{\"player_id\":\"j\",\"name\":\"\\ud800\"}");
        await peer.PumpAsync(TimeSpan.FromMilliseconds(500));
        // The host game writes its next frame: the main loop rebuilds remote.json from every stored state.
        await File.WriteAllTextAsync(Path.Combine(workspace.HostDirectory, "out.json"), "{\"player_id\":\"host-player\",\"tick\":2}");
        await peer.PumpAsync(TimeSpan.FromMilliseconds(1500));
        Assert.False(host.HasExited, host.Output);
        peer.SendJson("{\"player_id\":\"j\",\"tick\":3}");
        var remote = Path.Combine(workspace.HostDirectory, "remote.json");
        Assert.True(await WaitUntilAsync(async () => { await peer.PumpAsync(TimeSpan.FromMilliseconds(20)); return await HasPlayerTickAsync(remote, "j", 3); }, TimeSpan.FromSeconds(10)), host.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task DisconnectWithQueuedStatesNeverLocksOutThePlayerId()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        var padding = new string('x', 900);
        // Each round leaves with a burst of states still queued in the host inbox (below its 256 cap).
        for (var round = 0; round < 5; round++)
        {
            var disconnects = CountOf(host.Output, "Disconnected");
            using (var peer = await RawPeer.ConnectAsync(port))
            {
                for (var tick = 0; tick < 200; tick++)
                    peer.SendJson($"{{\"player_id\":\"joiner\",\"tick\":{tick},\"pad\":\"{padding}\"}}", LiteNetLib.DeliveryMethod.Unreliable);
                peer.Flush();
                await Task.Delay(5);
            }
            Assert.True(await WaitUntilAsync(() => CountOf(host.Output, "Disconnected") > disconnects, TimeSpan.FromSeconds(10)), host.Output);
        }
        using var last = await RawPeer.ConnectAsync(port);
        last.SendJson("{\"player_id\":\"joiner\",\"tick\":999}");
        var remote = Path.Combine(workspace.HostDirectory, "remote.json");
        Assert.True(await WaitUntilAsync(async () => { await last.PumpAsync(TimeSpan.FromMilliseconds(20)); return await HasPlayerTickAsync(remote, "joiner", 999); }, TimeSpan.FromSeconds(10)), host.Output);
        Assert.DoesNotContain("already in use", host.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task SnapshotRateLimitSurvivesReconnectAndDisconnectCancelsTheJob()
    {
        const string SnapRequest = "{\"mp_msg\":\"snap_req\"}";
        const string DropLog = "of the last one; dropped";
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        var request = Path.Combine(workspace.HostDirectory, "mp_snap_request");
        var ready = Path.Combine(workspace.HostDirectory, "mp_snap_ready");
        using (var first = await RawPeer.ConnectAsync(port))
        {
            first.SendJson(SnapRequest);
            Assert.True(await WaitUntilAsync(async () => { await first.PumpAsync(TimeSpan.FromMilliseconds(20)); return File.Exists(request); }, TimeSpan.FromSeconds(10)), host.Output);
        }
        Assert.True(await WaitUntilAsync(() => host.Output.Contains("Disconnected", StringComparison.Ordinal), TimeSpan.FromSeconds(10)), host.Output);
        var disconnectedAt = DateTime.UtcNow;
        File.Delete(request);
        // The game finishes the snapshot late: a job whose peer is gone must not pick it up.
        await File.WriteAllTextAsync(ready, "ready");
        await Task.Delay(700);
        Assert.True(File.Exists(ready), "a snapshot job outlived its connection:\n" + host.Output);
        File.Delete(ready);

        using var second = await RawPeer.ConnectAsync(port);
        second.SendJson(SnapRequest);
        second.SendJson(SnapRequest);
        await second.PumpAsync(TimeSpan.FromMilliseconds(1000));
        Assert.False(File.Exists(request), "reconnecting reset the snapshot rate limit:\n" + host.Output);
        Assert.Equal(1, CountOf(host.Output, DropLog));

        await second.PumpAsync(disconnectedAt + TimeSpan.FromSeconds(5.5) - DateTime.UtcNow);
        second.SendJson(SnapRequest);
        Assert.True(await WaitUntilAsync(async () => { await second.PumpAsync(TimeSpan.FromMilliseconds(20)); return File.Exists(request); }, TimeSpan.FromSeconds(10)), host.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task ClientReportsReconnectAfterHostShutdown()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        host.Stop();
        Assert.True(await WaitUntilAsync(() => Task.FromResult(client.Output.Contains("Reconnecting", StringComparison.Ordinal)), TimeSpan.FromSeconds(40)), client.Output);
    }

    [Fact(Timeout = 60000)]
    public async Task ClientShutdownDuringSnapshotDoesNotLeaveProcessRunning()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        Assert.True(await WaitUntilAsync(() => File.Exists(Path.Combine(workspace.HostDirectory, "mp_snap_request")), TimeSpan.FromSeconds(15)));
        client.Stop();
        Assert.True(await WaitUntilAsync(() => client.HasExited, TimeSpan.FromSeconds(5)));
        Assert.False(File.Exists(Path.Combine(workspace.ClientDirectory, "mp_apply_world")));
    }

    [Fact(Timeout = 60000)]
    public async Task RapidStateUpdatesConvergeToLatestState()
    {
        using var workspace = new TestWorkspace();
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player");
        using var client = RelayProcess.Start("join", port, workspace.ClientDirectory, "127.0.0.1");
        await CompleteEmptySnapshotAsync(workspace.HostDirectory);
        for (var tick = 0; tick < 100; tick++)
            await File.WriteAllTextAsync(Path.Combine(workspace.ClientDirectory, "out.json"), $"{{\"player_id\":\"rapid-player\",\"tick\":{tick}}}");
        Assert.True(await WaitUntilAsync(() => ContainsTextAsync(Path.Combine(workspace.HostDirectory, "remote.json"), "rapid-player"), TimeSpan.FromSeconds(15)));
        Assert.True(await WaitUntilAsync(() => HasPlayerTickAsync(Path.Combine(workspace.HostDirectory, "remote.json"), "rapid-player", 99), TimeSpan.FromSeconds(15)));
    }

    static async Task WriteStateAsync(string directory, string playerId) => await File.WriteAllTextAsync(Path.Combine(directory, "out.json"), $"{{\"player_id\":\"{playerId}\",\"tick\":1}}");
    static async Task WriteStaleStateAsync(string directory, string playerId)
    {
        await WriteStateAsync(directory, playerId);
        File.SetLastWriteTimeUtc(Path.Combine(directory, "out.json"), DateTime.UtcNow.AddHours(-1));
    }
    static int CountOf(string text, string value) => text.Split(value).Length - 1;
    static async Task CompleteEmptySnapshotAsync(string directory)
    {
        var request = Path.Combine(directory, "mp_snap_request");
        Assert.True(await WaitUntilAsync(() => File.Exists(request), TimeSpan.FromSeconds(15)));
        await File.WriteAllBytesAsync(Path.Combine(directory, "world_snapshot.json"), []);
        await File.WriteAllTextAsync(Path.Combine(directory, "mp_snap_ready"), "ready");
    }
    static async Task<bool> ContainsTextAsync(string path, string value)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            return (await File.ReadAllTextAsync(path)).Contains(value, StringComparison.Ordinal);
        }
        catch (IOException) { return false; }
    }
    static async Task<bool> CrashFileHasAsync(string mpDir, string prefix, string extension, string text)
    {
        var dir = Path.Combine(mpDir, "crash_reports");
        if (!Directory.Exists(dir))
            return false;
        foreach (var file in Directory.GetFiles(dir, prefix + "-*" + extension))
            if (await ContainsTextAsync(file, text))
                return true;
        return false;
    }
    static Task<bool> ContainsPlayerAsync(string path, string value) => ContainsTextAsync(path, value);
    static async Task<bool> HasPlayerTickAsync(string path, string playerId, int tick)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            using var document = System.Text.Json.JsonDocument.Parse(await File.ReadAllTextAsync(path));
            foreach (var player in document.RootElement.GetProperty("players").EnumerateArray())
                if (player.GetProperty("player_id").GetString() == playerId && player.GetProperty("tick").GetInt32() == tick)
                    return true;
        }
        catch { }
        return false;
    }
    static async Task<bool> StatusHasPeersAsync(string path, int peers)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            return System.Text.Json.JsonDocument.Parse(await File.ReadAllTextAsync(path)).RootElement.GetProperty("peers").GetInt32() == peers;
        }
        catch { return false; }
    }
    static async Task<bool> StatusIsAsync(string path, string state, string? detail)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            var root = System.Text.Json.JsonDocument.Parse(await File.ReadAllTextAsync(path)).RootElement;
            var actual = root.GetProperty("detail");
            return root.GetProperty("state").GetString() == state
                && (actual.ValueKind == System.Text.Json.JsonValueKind.Null ? null : actual.GetString()) == detail;
        }
        catch { return false; }
    }
    static async Task<bool> FilesEqualAsync(string path, byte[] expected)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            var actual = await File.ReadAllBytesAsync(path);
            return actual.Length == expected.Length && actual.AsSpan().SequenceEqual(expected);
        }
        catch (IOException) { return false; }
    }
    static async Task<bool> WaitUntilAsync(Func<Task<bool>> condition, TimeSpan timeout)
    {
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline)
        {
            if (await condition())
                return true;
            await Task.Delay(50);
        }
        return await condition();
    }
    static Task<bool> WaitUntilAsync(Func<bool> condition, TimeSpan timeout) => WaitUntilAsync(() => Task.FromResult(condition()), timeout);
    static int GetFreePort()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        return ((IPEndPoint)listener.LocalEndpoint).Port;
    }

    sealed class TestWorkspace : IDisposable
    {
        readonly string _root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
        public string HostDirectory { get; } = "";
        public string ClientDirectory { get; } = "";
        public TestWorkspace()
        {
            HostDirectory = Path.Combine(_root, "host");
            ClientDirectory = Path.Combine(_root, "client");
            Directory.CreateDirectory(HostDirectory);
            Directory.CreateDirectory(ClientDirectory);
        }
        public string PathOf(string name) => Path.Combine(_root, name);
        public string CreateAdditionalDirectory(string name)
        {
            var path = Path.Combine(_root, name);
            Directory.CreateDirectory(path);
            return path;
        }
        public void Dispose()
        {
            try
            {
                Directory.Delete(_root, true);
            }
            catch { }
        }
    }

    sealed class RelayProcess : IDisposable
    {
        readonly Process _process; readonly StringBuilder _output = new();
        RelayProcess(Process process)
        {
            _process = process;
            _process.OutputDataReceived += (_, e) => { if (e.Data is not null) lock (_output) _output.AppendLine(e.Data); };
            _process.ErrorDataReceived += (_, e) => { if (e.Data is not null) lock (_output) _output.AppendLine(e.Data); };
        }
        public string Output
        {
            get
            {
                lock (_output)
                    return _output.ToString();
            }
        }
        public bool HasExited => _process.HasExited;
        public int ExitCode => _process.ExitCode;
        public static RelayProcess Start(string mode, int port, string directory, string? host = null, params string[] extra)
        {
            var process = new Process { StartInfo = new ProcessStartInfo { FileName = "dotnet", UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true } };
            process.StartInfo.ArgumentList.Add(typeof(MistriaTogether.Relay.Models.RelayPacket).Assembly.Location);
            process.StartInfo.ArgumentList.Add(mode);
            if (host is not null)
                process.StartInfo.ArgumentList.Add(host);
            process.StartInfo.ArgumentList.Add("--port");
            process.StartInfo.ArgumentList.Add(port.ToString());
            process.StartInfo.ArgumentList.Add("--dir");
            process.StartInfo.ArgumentList.Add(directory);
            foreach (var arg in extra)
                process.StartInfo.ArgumentList.Add(arg);
            // The relay refuses to run without a join code, so every test process gets one unless it brings its own.
            if (!extra.Contains("--code"))
            {
                process.StartInfo.ArgumentList.Add("--code");
                process.StartInfo.ArgumentList.Add(TestCode);
            }
            var relay = new RelayProcess(process);
            Assert.True(process.Start());
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
            return relay;
        }
        public void Stop()
        {
            if (_process.HasExited)
                return;
            try
            {
                _process.Kill(true);
            }
            catch (InvalidOperationException) { }
            _process.WaitForExit(5000);
        }
        public void Dispose() => Stop();
    }

    /// <summary>A bare LiteNetLib peer that sends hand-made relay packets, like a hostile or crashing joiner.</summary>
    sealed class RawPeer : IDisposable
    {
        readonly LiteNetLib.EventBasedNetListener _listener = new();
        readonly LiteNetLib.NetManager _net;
        readonly List<byte[]> _received = [];
        LiteNetLib.NetPeer _peer = null!;

        RawPeer() => _net = new(_listener);

        public static async Task<RawPeer> ConnectAsync(int port, string code = TestCode)
        {
            var raw = await ConnectUnprovenAsync(port, code, MistriaTogether.Relay.Models.RelayProtocol.UdpVersion);
            // Prove the code like a real joiner does: Hello, Challenge, Auth, then the host's own proof.
            var nonce = MistriaTogether.Relay.Steam.SteamHandshake.NewNonce();
            var handshake = new MistriaTogether.Relay.Steam.SteamHandshake.Joiner(MistriaTogether.Relay.Models.RelayProtocol.KeyFor(code), 0, 0, nonce);
            raw._peer.Send(MistriaTogether.Relay.Steam.SteamHandshake.HelloPacket(nonce), LiteNetLib.DeliveryMethod.ReliableOrdered);
            var accepted = false;
            Assert.True(await WaitUntilAsync(() =>
            {
                raw._net.PollEvents();
                foreach (var data in raw._received.ToArray())
                {
                    raw._received.Clear();
                    if (MistriaTogether.Relay.Steam.SteamHandshake.IsChallenge(data))
                        raw._peer.Send(handshake.Answer(data)!, LiteNetLib.DeliveryMethod.ReliableOrdered);
                    else if (data.Length > 0 && data[0] == MistriaTogether.Relay.Steam.SteamWire.Accept && handshake.HostProved(data))
                        accepted = true;
                }
                return accepted || raw._peer.ConnectionState != LiteNetLib.ConnectionState.Connected;
            }, TimeSpan.FromSeconds(10)));
            Assert.True(accepted, "the host did not accept the join code");
            return raw;
        }

        /// <summary>Connects with a version tag and sends nothing else: what a client that has not proven the code looks like.</summary>
        public static async Task<RawPeer> ConnectUnprovenAsync(int port, string code, string version)
        {
            var raw = new RawPeer();
            raw._listener.NetworkReceiveEvent += (_, reader, _, _) => { raw._received.Add(reader.GetRemainingBytes()); reader.Recycle(); };
            raw._net.Start();
            raw._peer = raw._net.Connect("127.0.0.1", port, version);
            Assert.True(await WaitUntilAsync(() =>
            {
                raw._net.PollEvents();
                return raw._peer.ConnectionState == LiteNetLib.ConnectionState.Connected;
            }, TimeSpan.FromSeconds(10)));
            return raw;
        }

        public void SendJson(string json, LiteNetLib.DeliveryMethod method = LiteNetLib.DeliveryMethod.ReliableOrdered)
        {
            var bytes = Encoding.UTF8.GetBytes(json);
            var packet = new byte[bytes.Length + 1];
            packet[0] = 1; // RelayPacketKind.Json
            bytes.CopyTo(packet, 1);
            _peer.Send(packet, method);
        }

        public async Task PumpAsync(TimeSpan duration)
        {
            var end = DateTime.UtcNow + duration;
            do
            {
                _net.PollEvents();
                await Task.Delay(10);
            }
            while (DateTime.UtcNow < end);
        }

        public void Flush() => _net.TriggerUpdate();

        // Stop sends a disconnect, so this is a graceful leave.
        public void Dispose() => _net.Stop();
    }
}
