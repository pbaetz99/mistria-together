using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

/// <summary>A real RelayHost on a free UDP port, with a joiner's link that only sends snapshot requests.</summary>
public sealed class HostSnapshotTests
{
    static async Task<bool> WaitAsync(Func<bool> condition, int ms)
    {
        for (var waited = 0; waited < ms; waited += 20)
        {
            if (condition())
                return true;
            await Task.Delay(20);
        }
        return false;
    }

    static int FreePort()
    {
        using var probe = new System.Net.Sockets.UdpClient(0);
        return ((System.Net.IPEndPoint)probe.Client.LocalEndPoint!).Port;
    }

    /// <summary>The second request within 5 s was dropped for good; the joiner (one request per connect) then waited for a world that never came.</summary>
    [Fact]
    public async Task ARequestThatCameTooSoonIsServedOnceTheGapHasPassed()
    {
        var dir = Directory.CreateTempSubdirectory("momi-snap").FullName;
        try
        {
            var port = FreePort();
            var request = Path.Combine(dir, "mp_snap_request");
            var host = new RelayHost(port, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), new StatusReporter(dir), "abc");
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            var run = host.RunAsync(cts.Token);
            await using var transport = new LiteNetClientTransport("127.0.0.1", port, RelayProtocol.KeyFor("abc"));
            await using var link = transport.Open();
            var peer = await link.ConnectAsync(cts.Token);

            RelayTransport.Send(peer, new SnapshotRequest(), cts.Token);
            Assert.True(await WaitAsync(() => File.Exists(request), 5000));
            File.Delete(request);
            await File.WriteAllBytesAsync(Path.Combine(dir, "world_snapshot.json"), []);
            await File.WriteAllTextAsync(Path.Combine(dir, "mp_snap_ready"), "ready");
            Assert.True(await WaitAsync(() => !File.Exists(Path.Combine(dir, "mp_snap_ready")), 5000)); // the first snapshot went out
            var served = DateTime.UtcNow;

            RelayTransport.Send(peer, new SnapshotRequest(), cts.Token);
            Assert.False(await WaitAsync(() => File.Exists(request), 1000)); // too soon: held back
            Assert.True(await WaitAsync(() => File.Exists(request), 8000)); // and served without another request
            Assert.True(DateTime.UtcNow - served >= RelayLimits.SnapshotRequestMinInterval - TimeSpan.FromMilliseconds(200));

            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }

    /// <summary>A ready file left over from an earlier request made the host ship whatever world file was lying there.</summary>
    [Fact]
    public async Task AReadyFileOlderThanTheRequestIsNotTakenForAnAnswer()
    {
        var dir = Directory.CreateTempSubdirectory("momi-snap").FullName;
        try
        {
            var port = FreePort();
            var request = Path.Combine(dir, "mp_snap_request");
            var ready = Path.Combine(dir, "mp_snap_ready");
            var host = new RelayHost(port, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), new StatusReporter(dir), "abc");
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            var run = host.RunAsync(cts.Token);
            await using var transport = new LiteNetClientTransport("127.0.0.1", port, RelayProtocol.KeyFor("abc"));
            await using var link = transport.Open();
            var peer = await link.ConnectAsync(cts.Token);

            RelayTransport.Send(peer, new SnapshotRequest(), cts.Token);
            Assert.True(await WaitAsync(() => File.Exists(request), 5000));
            await File.WriteAllBytesAsync(Path.Combine(dir, "world_snapshot.json"), []);
            await File.WriteAllTextAsync(ready, "stale");
            File.SetLastWriteTimeUtc(ready, DateTime.UtcNow.AddMinutes(-1));
            Assert.False(await WaitAsync(() => !File.Exists(ready), 1000)); // ignored, still waiting

            File.SetLastWriteTimeUtc(ready, DateTime.UtcNow);
            Assert.True(await WaitAsync(() => !File.Exists(ready), 5000)); // a fresh answer is taken

            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }
}
