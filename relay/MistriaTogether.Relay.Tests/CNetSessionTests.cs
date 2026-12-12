using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

/// <summary>A fact that is skipped, not passed, when MOMI_C_SESSION is not set.</summary>
sealed class NeedsCSessionFactAttribute : FactAttribute
{
    public NeedsCSessionFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("MOMI_C_SESSION") is null)
            Skip = "MOMI_C_SESSION is not set (native/net/tests/interop_session.sh sets it)";
    }
}

/// <summary>
/// Mixed operation (plan S17): the C net part (native/net/session.c and net_main.c, started through mpnet_start by
/// native/net/tests/test_session --net DIR) against the relay's own RelayHost and RelayClient, over loopback, in both roles:
/// join, world copy, states both ways, leave, join again. The test plays both games through the files of the two folders.
/// </summary>
public sealed class CNetSessionTests
{
    const string Code = "mixed-session-code-1";
    static readonly string? Binary = Environment.GetEnvironmentVariable("MOMI_C_SESSION");

    static int FreeUdpPort()
    {
        using var probe = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        return ((IPEndPoint)probe.Client.LocalEndPoint!).Port;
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

    static string? Read(string dir, string name)
    {
        try { return File.ReadAllText(Path.Combine(dir, name)); }
        catch (IOException) { return null; }
    }

    static void Write(string dir, string name, string text)
    {
        var tmp = Path.Combine(dir, name + ".w");
        File.WriteAllText(tmp, text);
        File.Move(tmp, Path.Combine(dir, name), true);
    }

    static Task<bool> Has(string dir, string name, string needle, int ms = 10_000) =>
        WaitAsync(() => Read(dir, name)?.Contains(needle) == true, ms);

    /// <summary>The C net part on one folder; it stops when the folder gets a file "stop".</summary>
    sealed class CNet : IDisposable
    {
        readonly Process _p = new();
        readonly ConcurrentQueue<string> _lines = new();
        public readonly string Dir;

        public CNet(string dir)
        {
            Dir = dir;
            _p.StartInfo = new ProcessStartInfo(Binary!) { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false };
            _p.StartInfo.ArgumentList.Add("--net");
            _p.StartInfo.ArgumentList.Add(dir);
            _p.OutputDataReceived += (_, e) => { if (e.Data is not null) _lines.Enqueue(e.Data); };
            _p.ErrorDataReceived += (_, e) => { if (e.Data is not null) _lines.Enqueue(e.Data); };
            _p.Start();
            _p.BeginOutputReadLine();
            _p.BeginErrorReadLine();
        }

        public string Log => string.Join("\n", _lines);

        public async Task<int> StopAsync()
        {
            File.WriteAllText(Path.Combine(Dir, "stop"), "");
            Assert.True(await WaitAsync(() => _p.HasExited, 5000), $"the C side did not stop:\n{Log}");
            _p.WaitForExit();
            return _p.ExitCode;
        }

        public void Dispose()
        {
            if (!_p.HasExited)
                _p.Kill();
            _p.WaitForExit(3000);
            _p.Dispose();
        }
    }

    /// <summary>The host's game answers a world request in its folder with a world of the given filler.</summary>
    static async Task ServeWorld(string hostDir, char fill)
    {
        Assert.True(await WaitAsync(() => File.Exists(Path.Combine(hostDir, "mp_snap_request")), 15_000), "no world request at the host");
        var world = new string(fill, 250_000);
        Write(hostDir, "world_snapshot.json", world);
        Write(hostDir, "mp_snap_ready", "");
    }

    static async Task WorldArrives(string hostDir, string joinDir)
    {
        Assert.True(await WaitAsync(() => File.Exists(Path.Combine(joinDir, "mp_apply_world")), 15_000), "no world at the joiner");
        Assert.Equal(File.ReadAllBytes(Path.Combine(hostDir, "world_snapshot.json")), File.ReadAllBytes(Path.Combine(joinDir, "world_snapshot.json")));
        File.Delete(Path.Combine(joinDir, "mp_apply_world"));
    }

    [NeedsCSessionFact]
    public async Task CHostAndRelayJoiner()
    {
        var root = Directory.CreateTempSubdirectory("momi-mixed").FullName;
        var c = Directory.CreateDirectory(Path.Combine(root, "c-host")).FullName;
        var r = Directory.CreateDirectory(Path.Combine(root, "relay-join")).FullName;
        try
        {
            using var net = new CNet(c);
            var port = FreeUdpPort();
            Write(c, "mp_control.json", $"{{\"mode\":\"host\",\"port\":{port},\"join_code\":\"{Code}\",\"seq\":1}}");
            Assert.True(await Has(c, "mp_status.json", "\"state\":\"listening\""), net.Log);
            Write(c, "out.json", "{\"player_id\":\"c-host\",\"n\":1}");
            for (var round = 0; round < 2; round++)
            {
                using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(60));
                Write(r, "out.json", $"{{\"player_id\":\"relay-join\",\"n\":{round}}}");
                var client = new RelayClient("127.0.0.1", port, r, Path.Combine(r, "out.json"), Path.Combine(r, "remote.json"), new StatusReporter(r), Code);
                var run = client.RunAsync(cts.Token);
                await ServeWorld(c, round == 0 ? 'w' : 'v');
                await WorldArrives(c, r);
                Assert.True(await Has(c, "remote.json", $"\"player_id\":\"relay-join\",\"n\":{round}"), net.Log);
                Write(c, "out.json", $"{{\"player_id\":\"c-host\",\"n\":{10 + round}}}");
                Assert.True(await Has(r, "remote.json", $"\"n\":{10 + round}"), net.Log);
                Assert.DoesNotContain("relay-join", Read(r, "remote.json"));
                Write(r, "out.json", $"{{\"player_id\":\"relay-join\",\"n\":{20 + round}}}");
                Assert.True(await Has(c, "remote.json", $"\"n\":{20 + round}"), net.Log);
                await cts.CancelAsync();
                await run;
                File.Delete(Path.Combine(c, "mp_snap_request"));
                Assert.True(await Has(c, "mp_status.json", "\"peers\":0", 15_000), net.Log);
            }
            Assert.Equal(0, await net.StopAsync());
        }
        finally { Directory.Delete(root, true); }
    }

    [NeedsCSessionFact]
    public async Task RelayHostAndCJoiner()
    {
        var root = Directory.CreateTempSubdirectory("momi-mixed").FullName;
        var r = Directory.CreateDirectory(Path.Combine(root, "relay-host")).FullName;
        var c = Directory.CreateDirectory(Path.Combine(root, "c-join")).FullName;
        try
        {
            using var net = new CNet(c);
            var port = FreeUdpPort();
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(90));
            var host = new RelayHost(port, r, Path.Combine(r, "out.json"), Path.Combine(r, "remote.json"), new StatusReporter(r), Code);
            var run = host.RunAsync(cts.Token);
            Write(r, "out.json", "{\"player_id\":\"relay-host\",\"n\":1}");
            Write(c, "out.json", "{\"player_id\":\"c-join\",\"n\":1}");
            var seq = 1;
            for (var round = 0; round < 2; round++)
            {
                Write(c, "mp_control.json", $"{{\"mode\":\"join\",\"ip\":\"127.0.0.1\",\"port\":{port},\"join_code\":\"{Code}\",\"seq\":{seq++}}}");
                Assert.True(await Has(c, "mp_status.json", "\"state\":\"connected\"", 15_000), net.Log);
                await ServeWorld(r, round == 0 ? 'x' : 'y');
                await WorldArrives(r, c);
                Write(r, "out.json", $"{{\"player_id\":\"relay-host\",\"n\":{10 + round}}}");
                Assert.True(await Has(c, "remote.json", $"\"n\":{10 + round}"), net.Log);
                Assert.DoesNotContain("c-join", Read(c, "remote.json"));
                Write(c, "out.json", $"{{\"player_id\":\"c-join\",\"n\":{20 + round}}}");
                Assert.True(await Has(r, "remote.json", $"\"n\":{20 + round}"), net.Log);
                // she leaves: role off ends the link, her remote.json goes
                Write(c, "mp_control.json", $"{{\"mode\":\"off\",\"seq\":{seq++}}}");
                Assert.True(await WaitAsync(() => !File.Exists(Path.Combine(c, "remote.json")), 5000), net.Log);
                File.Delete(Path.Combine(r, "mp_snap_request"));
            }
            Assert.Equal(0, await net.StopAsync());
            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(root, true); }
    }
}
