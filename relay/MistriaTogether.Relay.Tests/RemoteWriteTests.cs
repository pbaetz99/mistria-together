using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

public sealed class RemoteWriteTests
{
    static async Task<bool> WaitAsync(Func<bool> condition, int ms = 5000)
    {
        for (var waited = 0; waited < ms; waited += 20)
        {
            if (condition())
                return true;
            await Task.Delay(20);
        }
        return false;
    }

    /// <summary>remote.json holds only the partner: when only the host's own out.json changes it stays untouched (it was rewritten 20 times a second).</summary>
    [Fact]
    public async Task HostLeavesRemoteJsonAloneWhenOnlyItsOwnStateChanged()
    {
        var dir = Directory.CreateTempSubdirectory("momi-remote").FullName;
        try
        {
            int port;
            using (var probe = new System.Net.Sockets.UdpClient(0))
                port = ((System.Net.IPEndPoint)probe.Client.LocalEndPoint!).Port;
            var outPath = Path.Combine(dir, "out.json");
            var remote = Path.Combine(dir, "remote.json");
            var host = new RelayHost(port, dir, outPath, remote, new StatusReporter(dir), "abc");
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            var run = host.RunAsync(cts.Token);

            File.WriteAllText(outPath, "{\"player_id\":\"host-player\",\"t\":1}");
            Assert.True(await WaitAsync(() => File.Exists(remote)));
            var old = new DateTime(2000, 1, 1, 0, 0, 0, DateTimeKind.Utc);
            File.SetLastWriteTimeUtc(remote, old);

            File.WriteAllText(outPath, "{\"player_id\":\"host-player\",\"t\":2}");
            await Task.Delay(700); // the watcher and the 100 ms net have long seen it
            Assert.Equal(old, File.GetLastWriteTimeUtc(remote));

            // The loop is alive and did read t=2 before: a missing file is written again, even though the content is the same.
            File.Delete(remote);
            File.WriteAllText(outPath, "{\"player_id\":\"host-player\",\"t\":3}");
            Assert.True(await WaitAsync(() => File.Exists(remote)));

            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }
}
