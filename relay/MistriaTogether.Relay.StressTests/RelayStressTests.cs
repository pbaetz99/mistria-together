using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text.Json;

namespace MistriaTogether.Relay.StressTests;

public sealed class RelayStressTests
{
    // The relay allows exactly one remote partner (RelayLimits.MaxRemotePeers = 1), so every
    // profile runs one host and one joiner.

    [Trait("Category", "Stress")]
    [Fact(Timeout = 180000)]
    public async Task JoinerSurvivesRapidStateUpdates()
    {
        var updateCount = ReadSetting("MOMI_STRESS_UPDATES", 500, 10, 10000);
        using var workspace = new StressWorkspace(1);
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player", 0);
        using var client = await JoinAsync(workspace, port, 0);

        await SendUpdatesAsync(workspace.ClientDirectories[0], "stress-player-0", updateCount);

        await AssertPartnerKeptUpAsync(workspace, host, "stress-player-0", updateCount - 1, TimeSpan.FromSeconds(30));
        Assert.False(client.HasExited);
    }

    [Trait("Category", "Stress")]
    [Fact(Timeout = 240000)]
    public async Task RepeatedClientReconnectsRemainHealthy()
    {
        var cycles = ReadSetting("MOMI_STRESS_RECONNECTS", 5, 2, 20);
        using var workspace = new StressWorkspace(1);
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player", 0);

        for (var cycle = 0; cycle < cycles; cycle++)
        {
            using var client = await JoinAsync(workspace, port, 0);
            // The host must really see the joiner (status is written every 500 ms) and its state.
            Assert.True(await WaitUntilAsync(
                () => HasPeerCountAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1),
                TimeSpan.FromSeconds(20)), host.Output);
            await WriteStateAsync(workspace.ClientDirectories[0], "stress-player-0", cycle);
            Assert.True(await WaitUntilAsync(
                () => HasPlayerTickAsync(Path.Combine(workspace.HostDirectory, "remote.json"), "stress-player-0", cycle),
                TimeSpan.FromSeconds(20)), host.Output);
            client.Dispose();
            Assert.True(await WaitUntilAsync(
                () => HasPeerCountAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 0),
                TimeSpan.FromSeconds(20)));
        }
    }

    [Trait("Category", "Stress")]
    [Fact(Timeout = 240000)]
    public async Task JoinerSurvivesSustainedUpdates()
    {
        var updateCount = ReadSetting("MOMI_STRESS_HIGH_UPDATES", 2000, 100, 20000);
        using var workspace = new StressWorkspace(1);
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player", 0);
        using var client = await JoinAsync(workspace, port, 0);

        await SendUpdatesAsync(workspace.ClientDirectories[0], "high-player-0", updateCount);

        await AssertPartnerKeptUpAsync(workspace, host, "high-player-0", updateCount - 1, TimeSpan.FromSeconds(45));
        Assert.False(client.HasExited);
    }

    [Trait("Category", "Stress")]
    [Fact(Timeout = 180000)]
    public async Task SlowFilesystemConsumersDoNotStopHostUpdates()
    {
        var updateCount = ReadSetting("MOMI_STRESS_SLOW_UPDATES", 500, 50, 5000);
        using var workspace = new StressWorkspace(1);
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player", 0);
        using var client = await JoinAsync(workspace, port, 0);

        // Both sides write while both remote.json files are locked by slow consumers.
        // (On Linux rename ignores the lock; the lock only bites on Windows.)
        var window = TimeSpan.FromSeconds(8);
        var clientUpdates = SendUpdatesAsync(workspace.ClientDirectories[0], "slow-source", updateCount);
        var hostUpdates = SendUpdatesAsync(workspace.HostDirectory, "host-player", updateCount);
        var locks = Task.WhenAll(
            LockRemoteFileRepeatedlyAsync(workspace.HostDirectory, window),
            LockRemoteFileRepeatedlyAsync(workspace.ClientDirectories[0], window));
        await Task.WhenAll(clientUpdates, hostUpdates, locks);

        await AssertPartnerKeptUpAsync(workspace, host, "slow-source", updateCount - 1, TimeSpan.FromSeconds(30));
        Assert.True(await WaitUntilAsync(
            () => HasPlayerTickAsync(Path.Combine(workspace.ClientDirectories[0], "remote.json"), "host-player", updateCount - 1),
            TimeSpan.FromSeconds(30)), host.Output);
        Assert.False(client.HasExited);
    }

    [Trait("Category", "Stress")]
    [Fact(Timeout = 300000)]
    public async Task RelayRemainsHealthyDuringSoakPeriod()
    {
        var seconds = ReadSetting("MOMI_STRESS_SOAK_SECONDS", 30, 10, 300);
        using var workspace = new StressWorkspace(1);
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player", 0);
        using var client = await JoinAsync(workspace, port, 0);

        var end = DateTime.UtcNow.AddSeconds(seconds);
        var tick = 0;
        while (DateTime.UtcNow < end)
        {
            await Task.WhenAll(
                WriteStateAsync(workspace.HostDirectory, "host-player", tick),
                WriteStateAsync(workspace.ClientDirectories[0], "soak-player-0", tick));
            tick++;
            await Task.Delay(50);
        }

        await AssertPartnerKeptUpAsync(workspace, host, "soak-player-0", tick - 1, TimeSpan.FromSeconds(30));
        Assert.True(await WaitUntilAsync(
            () => HasPlayerTickAsync(Path.Combine(workspace.ClientDirectories[0], "remote.json"), "host-player", tick - 1),
            TimeSpan.FromSeconds(30)), host.Output);
        Assert.False(client.HasExited);
        Assert.False(host.HasExited);
    }

    [Trait("Category", "Stress")]
    [Fact(Timeout = 180000)]
    public async Task SecondJoinerIsRejectedWhileFirstKeepsRunning()
    {
        var updateCount = ReadSetting("MOMI_STRESS_UPDATES", 500, 10, 10000);
        using var workspace = new StressWorkspace(2);
        var port = GetFreePort();
        using var host = RelayProcess.Start("host", port, workspace.HostDirectory);
        await WriteStateAsync(workspace.HostDirectory, "host-player", 0);
        using var first = await JoinAsync(workspace, port, 0);

        using var second = RelayProcess.Start("join", port, workspace.ClientDirectories[1], "127.0.0.1");
        Assert.True(await WaitUntilAsync(
            () => StatusIsAsync(Path.Combine(workspace.ClientDirectories[1], "mp_status.json"), "error", "session_full"),
            TimeSpan.FromSeconds(20)), second.Output);

        // The first joiner must keep working under load after the rejection.
        await SendUpdatesAsync(workspace.ClientDirectories[0], "stress-player-0", updateCount);
        await AssertPartnerKeptUpAsync(workspace, host, "stress-player-0", updateCount - 1, TimeSpan.FromSeconds(30));
        // The rejected joiner gets no world data.
        Assert.False(File.Exists(Path.Combine(workspace.ClientDirectories[1], "remote.json")));
        Assert.False(File.Exists(Path.Combine(workspace.ClientDirectories[1], "world_snapshot.json")));
        Assert.False(first.HasExited);
        Assert.False(host.HasExited);
    }

    static async Task<RelayProcess> JoinAsync(StressWorkspace workspace, int port, int index)
    {
        try
        {
            File.Delete(Path.Combine(workspace.HostDirectory, "mp_snap_request"));
        }
        catch { }
        var client = RelayProcess.Start("join", port, workspace.ClientDirectories[index], "127.0.0.1");
        try
        {
            await CompleteEmptySnapshotAsync(workspace.HostDirectory);
            return client;
        }
        catch
        {
            client.Dispose();
            throw;
        }
    }

    // The partner's last state reached the host, the host still counts exactly one peer, and the
    // relay never dropped the partner (a drop followed by a reconnect would otherwise pass).
    static async Task AssertPartnerKeptUpAsync(StressWorkspace workspace, RelayProcess host, string playerId, int lastTick, TimeSpan timeout)
    {
        Assert.True(await WaitUntilAsync(
            () => HasPlayerTickAsync(Path.Combine(workspace.HostDirectory, "remote.json"), playerId, lastTick),
            timeout), host.Output);
        Assert.True(await WaitUntilAsync(
            () => HasPeerCountAsync(Path.Combine(workspace.HostDirectory, "mp_status.json"), 1),
            TimeSpan.FromSeconds(10)), host.Output);
        Assert.DoesNotContain("[HOST] Disconnected", host.Output);
    }

    static async Task<bool> HasPlayerTickAsync(string path, string playerId, int tick)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            using var document = JsonDocument.Parse(await File.ReadAllTextAsync(path));
            return document.RootElement.GetProperty("players").EnumerateArray().Any(player =>
                player.GetProperty("player_id").GetString() == playerId && player.GetProperty("tick").GetInt32() == tick);
        }
        catch { return false; }
    }

    static async Task SendUpdatesAsync(string directory, string playerId, int count)
    {
        var path = Path.Combine(directory, "out.json");
        for (var tick = 0; tick < count; tick++)
            await File.WriteAllTextAsync(path, $"{{\"player_id\":\"{playerId}\",\"tick\":{tick}}}");
    }

    static async Task LockRemoteFileRepeatedlyAsync(string directory, TimeSpan duration)
    {
        var path = Path.Combine(directory, "remote.json");
        var end = DateTime.UtcNow + duration;
        while (DateTime.UtcNow < end)
        {
            if (File.Exists(path))
            {
                try
                {
                    await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read,
                        FileShare.None);
                    await Task.Delay(100);
                }
                catch (IOException) { }
            }
            await Task.Delay(50);
        }
    }

    static async Task WriteStateAsync(string directory, string playerId, int tick) =>
        await File.WriteAllTextAsync(Path.Combine(directory, "out.json"),
            $"{{\"player_id\":\"{playerId}\",\"tick\":{tick}}}");

    static async Task CompleteEmptySnapshotAsync(string directory)
    {
        var request = Path.Combine(directory, "mp_snap_request");
        Assert.True(await WaitUntilAsync(() => File.Exists(request), TimeSpan.FromSeconds(20)));
        await File.WriteAllBytesAsync(Path.Combine(directory, "world_snapshot.json"), []);
        await File.WriteAllTextAsync(Path.Combine(directory, "mp_snap_ready"), "ready");
    }

    static async Task<bool> HasPeerCountAsync(string path, int expected)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            using var document = JsonDocument.Parse(await File.ReadAllTextAsync(path));
            return document.RootElement.GetProperty("peers").GetInt32() == expected;
        }
        catch { return false; }
    }

    static async Task<bool> StatusIsAsync(string path, string state, string detail)
    {
        if (!File.Exists(path))
            return false;
        try
        {
            using var document = JsonDocument.Parse(await File.ReadAllTextAsync(path));
            var root = document.RootElement;
            return root.GetProperty("state").GetString() == state && root.GetProperty("detail").GetString() == detail;
        }
        catch { return false; }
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

    static Task<bool> WaitUntilAsync(Func<bool> condition, TimeSpan timeout) =>
        WaitUntilAsync(() => Task.FromResult(condition()), timeout);

    static int ReadSetting(string name, int fallback, int minimum, int maximum)
    {
        return int.TryParse(Environment.GetEnvironmentVariable(name), out var value)
            ? Math.Clamp(value, minimum, maximum)
            : fallback;
    }

    static int GetFreePort()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        return ((IPEndPoint)listener.LocalEndpoint).Port;
    }

    sealed class StressWorkspace : IDisposable
    {
        readonly string _root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.StressTests", Guid.NewGuid().ToString("N"));
        public string HostDirectory
        {
            get;
        }
        public IReadOnlyList<string> ClientDirectories
        {
            get;
        }

        public StressWorkspace(int clientCount)
        {
            HostDirectory = Path.Combine(_root, "host");
            Directory.CreateDirectory(HostDirectory);
            var directories = new List<string>();
            for (var index = 0; index < clientCount; index++)
            {
                var directory = Path.Combine(_root, $"client-{index}");
                Directory.CreateDirectory(directory);
                directories.Add(directory);
            }
            ClientDirectories = directories;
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
        readonly Process _process;
        readonly System.Text.StringBuilder _output = new();

        RelayProcess(Process process)
        {
            _process = process;
            process.OutputDataReceived += (_, e) => Append(e.Data);
            process.ErrorDataReceived += (_, e) => Append(e.Data);
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
        }

        public string Output
        {
            get { lock (_output) return _output.ToString(); }
        }

        void Append(string? line)
        {
            if (line is not null)
                lock (_output)
                    _output.AppendLine(line);
        }

        public bool HasExited => _process.HasExited;

        public static RelayProcess Start(string mode, int port, string directory, string? host = null)
        {
            var process = new Process
            {
                StartInfo = new ProcessStartInfo
                {
                    FileName = "dotnet",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                },
            };
            process.StartInfo.ArgumentList.Add(typeof(MistriaTogether.Relay.Models.RelayPacket).Assembly.Location);
            process.StartInfo.ArgumentList.Add(mode);
            if (host is not null)
                process.StartInfo.ArgumentList.Add(host);
            process.StartInfo.ArgumentList.Add("--port");
            process.StartInfo.ArgumentList.Add(port.ToString());
            process.StartInfo.ArgumentList.Add("--dir");
            process.StartInfo.ArgumentList.Add(directory);
            // The relay refuses to run without a join code.
            process.StartInfo.ArgumentList.Add("--code");
            process.StartInfo.ArgumentList.Add("stress-test-code-7d41");
            Assert.True(process.Start());
            return new RelayProcess(process);
        }

        public void Dispose()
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
    }
}
