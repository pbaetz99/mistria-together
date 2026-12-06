using System.Runtime.InteropServices;
using System.Text.Json;
using MomiMpRelay.Models;
using MomiMpRelay.Modes;
using MomiMpRelay.Networking;
using MomiMpRelay.Status;
using MomiMpRelay.Steam;

namespace MomiMpRelay.Tests;

public sealed class SteamPartsTests
{
    [Fact]
    public void StateGatePassesChangesOnlyAndNoFasterThanTenPerSecond()
    {
        var gate = new StateSendGate(TimeSpan.FromMilliseconds(100));

        Assert.True(gate.ShouldSend("a", 1000));
        Assert.False(gate.ShouldSend("a", 1500)); // unchanged
        Assert.False(gate.ShouldSend("b", 1050)); // changed, but too soon
        Assert.True(gate.ShouldSend("b", 1100));
        Assert.False(gate.ShouldSend("b", 5000));
    }

    [Fact]
    public void StateGateWithoutGapPassesEveryChangeAndNoRepeat()
    {
        var gate = new StateSendGate(TimeSpan.Zero); // the UDP joiner: a watcher can fire twice for one write

        Assert.True(gate.ShouldSend("a", 1000));
        Assert.False(gate.ShouldSend("a", 1000));
        Assert.True(gate.ShouldSend("b", 1000));
        Assert.False(gate.ShouldSend("b", 9000));
    }

    [Fact]
    public void RuntimeStartsSteamOnlyWhenAskedAndWhileTheGameRuns()
    {
        var net = new FakeSteamNetwork();
        var api = net.Add(1, "Me");
        var created = 0;
        var alive = false;
        long now = 0;
        var runtime = new SteamRuntime(() => { created++; return api; }, () => alive, () => now,
            grace: TimeSpan.FromSeconds(60), retryAfter: TimeSpan.FromSeconds(3));

        Assert.Equal(0, created);                 // nothing happens at construction
        Assert.Null(runtime.Acquire());           // game not running: Steam stays untouched
        Assert.Equal(0, created);
        Assert.Contains("game", runtime.LastError);

        alive = true;
        now = 4000;
        Assert.Same(api, runtime.Acquire());
        Assert.Same(api, runtime.Acquire());
        Assert.Equal(1, created);
    }

    [Fact]
    public void RuntimeLetsGoOfSteamAfterTheGraceWithoutGame()
    {
        var net = new FakeSteamNetwork();
        var api = net.Add(1, "Me");
        var alive = true;
        long now = 0;
        var runtime = new SteamRuntime(() => api, () => alive, () => now, grace: TimeSpan.FromSeconds(60));
        var inbound = new List<SteamInbound>();
        Assert.Same(api, runtime.Poll(inbound));

        alive = false;
        now = 30_000;
        Assert.Same(api, runtime.Poll(inbound)); // inside the grace period
        Assert.False(api.Disposed);

        now = 62_000;
        Assert.Null(runtime.Poll(inbound));
        Assert.True(api.Disposed);
    }

    [Fact]
    public void RuntimeRetriesAfterAFailureOnlyAfterTheWait()
    {
        var created = 0;
        long now = 0;
        var runtime = new SteamRuntime(() => { created++; throw new IOException("no Steam"); }, () => true, () => now,
            retryAfter: TimeSpan.FromSeconds(3));

        Assert.Null(runtime.Acquire());
        now = 1000;
        Assert.Null(runtime.Acquire());
        Assert.Equal(1, created);
        now = 3500;
        Assert.Null(runtime.Acquire());
        Assert.Equal(2, created);
        Assert.Equal("no Steam", runtime.LastError);
    }

    [Fact]
    public void FriendFinderPrefersThePinnedPartnerThenAnyoneInTheGame()
    {
        SteamFriend[] friends = [new(1, "Idle", 0), new(2, "Other game", 480), new(3, "Playing", SteamWire.GameAppId)];
        var game = new HashSet<uint> { SteamWire.GameAppId };

        Assert.Equal(3UL, SteamFriendFinder.Pick(friends, game, null)!.Value.Id);
        Assert.Equal(1UL, SteamFriendFinder.Pick(friends, game, 1)!.Value.Id);
        Assert.Null(SteamFriendFinder.Pick(friends, game, 9));
        Assert.Equal(2UL, SteamFriendFinder.Pick(friends, new HashSet<uint> { 480 }, null)!.Value.Id);
        Assert.Null(SteamFriendFinder.Pick(friends.Take(2), game, null));
    }

    [Fact]
    public void LibraryIsFoundInTheGameFolderAndInSteamLibraries()
    {
        var root = Directory.CreateTempSubdirectory("momi-lib").FullName;
        try
        {
            var steam = Path.Combine(root, "Steam");
            var other = Path.Combine(root, "Games");
            Directory.CreateDirectory(Path.Combine(steam, "steamapps"));
            var game = Directory.CreateDirectory(Path.Combine(other, "steamapps", "common", SteamLibrary.GameFolderName)).FullName;
            File.WriteAllText(Path.Combine(steam, "steamapps", "libraryfolders.vdf"),
                $"\"libraryfolders\"\n{{\n\t\"0\"\n\t{{\n\t\t\"path\"\t\t\"{other.Replace(@"\", @"\\")}\"\n\t}}\n}}");

            Assert.Null(SteamLibrary.FindLibrary(null, Path.Combine(root, "nowhere"), [steam]));
            File.WriteAllText(Path.Combine(game, SteamLibrary.FileName), "");

            Assert.Equal(Path.Combine(game, SteamLibrary.FileName), SteamLibrary.FindLibrary(null, null, [steam]));
            Assert.Equal(Path.Combine(game, SteamLibrary.FileName), SteamLibrary.FindLibrary(game, null, []));
            Assert.Equal(Path.Combine(game, SteamLibrary.FileName), SteamLibrary.FindLibrary(null, Path.Combine(game, "tools"), []));
        }
        finally { Directory.Delete(root, true); }
    }

    [Theory]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\"}", false)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":true}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"\"}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\" Steam \"}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":1}", true)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":0}", false)]
    [InlineData("{\"mode\":\"join\",\"ip\":\"10.0.0.2\",\"steam\":\"yes\"}", false)]
    public void JoinerGoesOverSteamOnTheBoxOrAnEmptyOrSteamAddress(string json, bool expected) =>
        Assert.Equal(expected, JsonSerializer.Deserialize<RelayControl>(json)!.JoinsOverSteam);

    [Fact]
    public async Task AutoRelayStartsTheHostWithSteamWhenTheBoxIsTicked()
    {
        var dir = Directory.CreateTempSubdirectory("momi-auto-steam").FullName;
        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var seen = new TaskCompletionSource<bool>();
            var auto = new AutoRelay(7777, dir, Path.Combine(dir, "remote.json"), new StatusReporter(dir),
                (_, _) => Task.FromResult<RelayControl?>(new RelayControl { Mode = "host", Seq = 1, Steam = true }),
                (_, _, steam, _) => { seen.TrySetResult(steam); return Task.FromResult(0); },
                (_, _, _, _) => Task.FromResult(0));
            var run = auto.RunAsync(cts.Token);

            Assert.True(await seen.Task.WaitAsync(cts.Token));
            await cts.CancelAsync();
            await run;
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public async Task ProbeBetweenTwoPcsPasses()
    {
        var net = new FakeSteamNetwork();
        var a = net.Add(1, "A", 480);
        var b = net.Add(2, "B", 480);
        net.Befriend(a, b);
        var options = new SteamOptions(AppId: 480);
        var outA = new StringWriter();
        var outB = new StringWriter();
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(60));

        var runs = await Task.WhenAll(
            SteamProbe.RunAsync(a, options, outA, TimeSpan.FromSeconds(10), cts.Token),
            SteamProbe.RunAsync(b, options, outB, TimeSpan.FromSeconds(10), cts.Token));

        Assert.Equal([0, 0], runs);
        Assert.Contains("RESULT: OK", outA.ToString());
        Assert.Contains("burst", outA.ToString());
        Assert.Contains("RESULT: OK", outB.ToString());
    }

    [Fact]
    public async Task ProbeWithoutAFriendFailsClearly()
    {
        var net = new FakeSteamNetwork();
        var a = net.Add(1, "A", 480);
        var text = new StringWriter();

        var result = await SteamProbe.RunAsync(a, new SteamOptions(AppId: 480), text, TimeSpan.FromMilliseconds(300), CancellationToken.None);

        Assert.Equal(1, result);
        Assert.Contains("FAIL", text.ToString());
        Assert.Contains("RESULT: FAILED", text.ToString());
    }

    [DllImport("libc", EntryPoint = "getenv")]
    static extern IntPtr LibcGetenv(string name);

    [Fact]
    public void AppIdReachesTheNativeEnvironmentOnLinux()
    {
        if (!OperatingSystem.IsLinux())
            return;
        SteamLibrary.SetAppId(2142790);

        Assert.Equal("2142790", Marshal.PtrToStringUTF8(LibcGetenv("SteamAppId")));
        Assert.Equal("2142790", Marshal.PtrToStringUTF8(LibcGetenv("SteamGameId")));
    }
}
