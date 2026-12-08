using System.Net;
using System.Net.Sockets;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>A real host and a real client in one process, over a real UDP session (LiteNetLib), with a throwaway key.</summary>
public sealed class UpdateOverUdpTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    static int FreeUdpPort()
    {
        using var probe = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        return ((IPEndPoint)probe.Client.LocalEndPoint!).Port;
    }

    /// <summary>Time runs 20 times faster for the update code, so its 15 s start delay costs under a second.</summary>
    static Func<DateTime> Fast()
    {
        var start = DateTime.UtcNow;
        return () => start + (DateTime.UtcNow - start) * 20;
    }

    static async Task<bool> WaitAsync(Func<bool> condition, int seconds)
    {
        var until = DateTime.UtcNow.AddSeconds(seconds);
        while (DateTime.UtcNow < until)
        {
            if (condition())
                return true;
            await Task.Delay(50);
        }
        return condition();
    }

    async Task RunAsync(bool hostOffers)
    {
        var hostDir = _f.Dir("host");
        var clientDir = _f.Dir("client");
        var clock = Fast();
        var hostKit = UpdateKit.For(hostDir, _f.PublicKey, clock);
        var clientKit = UpdateKit.For(clientDir, _f.PublicKey, clock);
        var (offerKit, fetchKit) = hostOffers ? (hostKit, clientKit) : (clientKit, hostKit);
        var bundle = _f.QuickBundle(5, "5.0.0", 120_000);
        Directory.CreateDirectory(Path.GetDirectoryName(offerKit.Store.OfferFile)!);
        File.Copy(bundle, offerKit.Store.OfferFile);
        await File.WriteAllTextAsync(Path.Combine(hostDir, "out.json"), "{\"player_id\":\"host-player\",\"tick\":1}");
        await File.WriteAllTextAsync(Path.Combine(clientDir, "out.json"), "{\"player_id\":\"client-player\",\"tick\":1}");
        var port = FreeUdpPort();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(50));
        var host = new RelayHost(port, hostDir, Path.Combine(hostDir, "out.json"), Path.Combine(hostDir, "remote.json"), new StatusReporter(hostDir), joinCode: "udp-update-test-code", update: hostKit);
        var client = new RelayClient("127.0.0.1", port, clientDir, Path.Combine(clientDir, "out.json"), Path.Combine(clientDir, "remote.json"),
            new StatusReporter(clientDir), joinCode: "udp-update-test-code", update: clientKit);
        var hostTask = Task.Run(() => host.RunAsync(cts.Token));
        var clientTask = Task.Run(() => client.RunAsync(cts.Token));
        try
        {
            // the joiner asks for the world; an empty snapshot is enough to get the session going
            var request = Path.Combine(hostDir, "mp_snap_request");
            Assert.True(await WaitAsync(() => File.Exists(request), 20));
            await File.WriteAllBytesAsync(Path.Combine(hostDir, "world_snapshot.json"), []);
            await File.WriteAllTextAsync(Path.Combine(hostDir, "mp_snap_ready"), "ready");

            Assert.True(await WaitAsync(() => fetchKit.Store.Staged is not null, 40), "the bundle was not staged");

            var staged = fetchKit.Store.Staged!;
            Assert.Equal(5, staged.Seq);
            Assert.Equal(File.ReadAllBytes(bundle), File.ReadAllBytes(fetchKit.Store.StagedBundle(staged.Id)));
            Assert.Null(UpdateBundle.VerifyFile(fetchKit.Store.StagedBundle(staged.Id), _f.PublicKey, out _));
            // the normal state exchange kept working next to the update traffic
            Assert.True(await WaitAsync(() => File.Exists(Path.Combine(clientDir, "remote.json")) &&
                File.ReadAllText(Path.Combine(clientDir, "remote.json")).Contains("host-player"), 15));
        }
        finally
        {
            await cts.CancelAsync();
            await Task.WhenAny(Task.WhenAll(hostTask, clientTask), Task.Delay(5000));
        }
    }

    [Fact(Timeout = 90000)]
    public Task AHostsBundleReachesTheJoinerOverUdp() => RunAsync(hostOffers: true);

    [Fact(Timeout = 90000)]
    public Task AJoinersBundleReachesTheHostOverUdp() => RunAsync(hostOffers: false);
}
