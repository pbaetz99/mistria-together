using System.Text.Json.Nodes;
using MistriaTogether.Relay.Configuration;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class UpdateServiceTests
{
    static (UpdateService Service, FakeClock Clock) Make(InstallRig rig)
    {
        var clock = new FakeClock();
        return (new UpdateService(rig.Store, rig.NewInstaller(), rig.Game, clock.Read, _ => { }), clock);
    }

    [Fact]
    public async Task InstallsOnlyWhenTheRelayIs30SecondsOldAndTheGameHasBeenClosedFor20()
    {
        using var rig = new InstallRig();
        rig.OldTree = rig.ModTree();
        rig.StageNew();
        var (service, clock) = Make(rig);

        Assert.Null(await service.TickAsync(default));                   // t=0: closed just now
        clock.Advance(TimeSpan.FromSeconds(19));
        Assert.Null(await service.TickAsync(default));                   // 19 s closed
        clock.Advance(TimeSpan.FromSeconds(2));
        Assert.Null(await service.TickAsync(default));                   // 21 s closed, but the relay is only 21 s old
        clock.Advance(TimeSpan.FromSeconds(10));
        var outcome = await service.TickAsync(default);                  // 31 s

        Assert.Equal(InstallResult.Installed, outcome!.Result);
        Assert.True(service.RestartWanted);
    }

    [Fact]
    public async Task AGameThatShowsUpRestartsTheTwentySecondWait()
    {
        using var rig = new InstallRig();
        rig.StageNew();
        var (service, clock) = Make(rig);
        await service.TickAsync(default);
        clock.Advance(TimeSpan.FromSeconds(60));

        rig.Game.Value = true;
        Assert.Null(await service.TickAsync(default));
        rig.Game.Value = false;
        clock.Advance(TimeSpan.FromSeconds(19));
        Assert.Null(await service.TickAsync(default));
        clock.Advance(TimeSpan.FromSeconds(2));
        Assert.Null(await service.TickAsync(default));                   // the 20 s count began again when the game was last seen
        Assert.Equal(0, rig.Momi.Runs);
    }

    [Fact]
    public async Task AFailedInstallIsNotRetriedForAMinuteAndNotAfterThreeFailures()
    {
        using var rig = new InstallRig();
        var staged = rig.StageNew();
        rig.FindGame = () => null;
        var (service, clock) = Make(rig);
        await service.TickAsync(default);
        clock.Advance(TimeSpan.FromSeconds(31));

        Assert.Equal(InstallResult.Failed, (await service.TickAsync(default))!.Result);
        clock.Advance(TimeSpan.FromSeconds(30));
        Assert.Null(await service.TickAsync(default));
        clock.Advance(TimeSpan.FromSeconds(31));
        Assert.Equal(InstallResult.Failed, (await service.TickAsync(default))!.Result);
        clock.Advance(TimeSpan.FromSeconds(61));
        Assert.Equal(InstallResult.Failed, (await service.TickAsync(default))!.Result);
        clock.Advance(TimeSpan.FromSeconds(61));

        Assert.Null(await service.TickAsync(default));
        Assert.Equal(RelayLimits.MaxUpdateAttempts, rig.Store.Attempts(staged.Id));
        Assert.False(service.RestartWanted);
    }

    [Fact]
    public async Task NothingHappensWithoutANewerStagedBundle()
    {
        using var rig = new InstallRig();
        var (service, clock) = Make(rig);
        await service.TickAsync(default);
        clock.Advance(TimeSpan.FromSeconds(60));
        Assert.Null(await service.TickAsync(default));

        rig.Store.SetInstalled(new InstalledUpdate(2, "2.0.0", "x"));
        rig.StageNew(seq: 2, version: "2.0.0");
        Assert.Null(await service.TickAsync(default));
    }

    [Fact]
    public async Task ADryRunDoesNotAskForARestart()
    {
        using var rig = new InstallRig();
        rig.StageNew(dryRun: true);
        var (service, clock) = Make(rig);
        await service.TickAsync(default);
        clock.Advance(TimeSpan.FromSeconds(31));

        var outcome = await service.TickAsync(default);

        Assert.Equal(InstallResult.DryRun, outcome!.Result);
        Assert.False(service.RestartWanted);
    }

    [Fact]
    public async Task APendingUndoRunsOnceTheGameHasBeenClosedLongEnough()
    {
        using var rig = new InstallRig();
        rig.OldTree = rig.ModTree();
        rig.Momi.RunResult = "MOMI reports no successful compile gate";
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);
        Assert.Equal("momi_pending", rig.JournalStep());
        rig.Momi.RunResult = null;
        var runsBefore = rig.Momi.Runs;
        var (service, clock) = Make(rig);

        await service.TickAsync(default);
        Assert.Equal(runsBefore, rig.Momi.Runs);
        clock.Advance(TimeSpan.FromSeconds(21));
        await service.TickAsync(default);

        Assert.Equal(runsBefore + 1, rig.Momi.Runs);
        Assert.Equal("rolled_back", rig.JournalStep());
    }

    [Fact]
    public async Task RunRecoversAHalfDoneInstallBeforeAnythingElse()
    {
        using var rig = new InstallRig();
        rig.OldTree = rig.ModTree();
        var staged = rig.StageNew();
        rig.Swap = new FlakySwap { CrashOnCall = 3 };
        await Assert.ThrowsAsync<InvalidOperationException>(() => rig.NewInstaller().InstallAsync(staged, default));
        var service = new UpdateService(rig.Store, rig.NewInstaller(new FlakySwap()), rig.Game, new FakeClock().Read, _ => { });
        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(300));

        await service.RunAsync(cts.Token);

        rig.AssertOldState();
    }
}

public sealed class UpdateRestartTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    [Fact]
    public void NonceIsReadFromTheRestartedArgument()
    {
        Assert.Equal("abc", UpdateRestart.NonceOf(["--dir", "x", "--restarted", "abc"]));
        Assert.Null(UpdateRestart.NonceOf(["--dir", "x"]));
        Assert.Null(UpdateRestart.NonceOf(["--restarted"]));
    }

    [Fact]
    public void CommandLineKeepsTheArgumentsReplacesAnOldNonceAndQuotesSpaces()
    {
        var line = UpdateRestart.CommandLine(["--dir", "C:\\My Games\\mp", "--restarted", "old", "--steam"], "new1");

        Assert.Equal("--dir \"C:\\My Games\\mp\" --steam --restarted new1", line);
    }

    [Fact]
    public void CommandLineQuotesEmbeddedQuotesAndEmptyArguments()
    {
        Assert.Equal("\"\" \"a\\\"b\" --restarted n", UpdateRestart.CommandLine(["", "a\"b"], "n"));
    }

    [Fact]
    public void NoncesAreRandom() => Assert.NotEqual(UpdateRestart.NewNonce(), UpdateRestart.NewNonce());

    [Fact]
    public async Task OnlyTheOwnNonceCountsAsComingUp()
    {
        var store = new UpdateStore(_f.Dir("mp"));

        Assert.False(await UpdateRestart.WaitOkAsync(store, "n1", TimeSpan.FromMilliseconds(300)));
        UpdateRestart.WriteOk(store, "other");
        Assert.False(await UpdateRestart.WaitOkAsync(store, "n1", TimeSpan.FromMilliseconds(300)));
        UpdateRestart.WriteOk(store, "n1");
        Assert.True(await UpdateRestart.WaitOkAsync(store, "n1", TimeSpan.FromSeconds(2)));
    }

    [Fact]
    public async Task ANonceThatAppearsWhileWaitingIsSeen()
    {
        var store = new UpdateStore(_f.Dir("mp"));
        var wait = UpdateRestart.WaitOkAsync(store, "late", TimeSpan.FromSeconds(5));
        await Task.Delay(400);

        UpdateRestart.WriteOk(store, "late");

        Assert.True(await wait);
    }
}

public sealed class UpdateStoreTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();
    UpdateStore Store() => new(_f.Dir("mp"));
    string StatusPath => Path.Combine(_f.Root, "mp", "mp_update.json");

    [Fact]
    public void StatusFileHoldsEverythingTheModNeedsAndLeavesNoTempFile()
    {
        var store = Store();

        store.WriteStatus("installed", 7, "1.2.3", modChanged: true, why: "w", gameStartedDuring: true);

        var json = JsonNode.Parse(File.ReadAllText(StatusPath))!;
        Assert.Equal("installed", json["state"]!.GetValue<string>());
        Assert.Equal(7, json["seq"]!.GetValue<long>());
        Assert.Equal("1.2.3", json["version"]!.GetValue<string>());
        Assert.True(json["mod_changed"]!.GetValue<bool>());
        Assert.True(json["game_started_during"]!.GetValue<bool>());
        Assert.Equal("w", json["why"]!.GetValue<string>());
        Assert.NotNull(json["at"]);
        Assert.False(File.Exists(StatusPath + ".tmp"));
    }

    [Fact]
    public void TheSameStatusIsNotWrittenTwice()
    {
        var store = Store();
        store.WriteStatus("staged", 7, "1.2.3");
        File.WriteAllText(StatusPath, "MARK");

        store.WriteStatus("staged", 7, "1.2.3");
        Assert.Equal("MARK", File.ReadAllText(StatusPath));

        store.WriteStatus("installed", 7, "1.2.3");
        Assert.NotEqual("MARK", File.ReadAllText(StatusPath));
    }

    [Fact]
    public void ProgressIsWrittenAtMostEveryFivePointsAndFiveSecondsButAlwaysAt100()
    {
        var store = Store();

        Assert.True(store.ProgressDue(0, 10_000));
        Assert.False(store.ProgressDue(3, 20_000));     // under 5 points
        Assert.False(store.ProgressDue(10, 12_000));    // under 5 s
        Assert.True(store.ProgressDue(10, 16_000));
        Assert.True(store.ProgressDue(100, 16_100));    // the end is always written
    }

    [Fact]
    public void InstalledAndStagedAndAttemptsRoundTrip()
    {
        var store = Store();
        Assert.Equal(0, store.InstalledSeq);
        Assert.Null(store.Staged);

        var idx = new string('d', 64); // a staged id is the bundle's SHA256; anything else is not taken as a file name
        store.SetInstalled(new InstalledUpdate(3, "3.0", "id3"));
        Directory.CreateDirectory(store.StagedDir);
        File.WriteAllText(store.StagedBundle(idx), "x");
        store.SetStaged(new StagedUpdate(idx, 4, "4.0"));

        Assert.Equal(3, store.InstalledSeq);
        Assert.Equal(new StagedUpdate(idx, 4, "4.0"), store.Staged);
        Assert.Equal(1, store.AddAttempt(idx));
        Assert.Equal(2, store.AddAttempt(idx));
        store.Exhaust("other");
        Assert.Equal(RelayLimits.MaxUpdateAttempts, store.Attempts("other"));

        store.ClearStaged(idx);
        Assert.Null(store.Staged);
        store.ClearInstalled();
        Assert.Equal(0, store.InstalledSeq);
    }

    [Fact]
    public void StagedIsNullWhenItsFileIsGoneAndGarbageStateFilesAreIgnored()
    {
        var store = Store();
        store.SetStaged(new StagedUpdate("gone", 4, "4.0"));
        Assert.Null(store.Staged);

        Directory.CreateDirectory(store.Root);
        File.WriteAllText(Path.Combine(store.Root, "installed.json"), "{{{ not json");

        Assert.Equal(0, store.InstalledSeq);
    }
}

public sealed class InstanceLockTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    [Fact]
    public void OnlyOneRelayHoldsAFolderAndTheNextOneWaitsForLetGo()
    {
        var dir = _f.Dir("mp");

        using var first = InstanceLock.Acquire(dir, TimeSpan.FromMilliseconds(100));
        Assert.NotNull(first);
        Assert.Null(InstanceLock.Acquire(dir, TimeSpan.FromMilliseconds(200)));
        using var other = InstanceLock.Acquire(_f.Dir("mp2"), TimeSpan.FromMilliseconds(100));
        Assert.NotNull(other);

        first!.Dispose();
        using var again = InstanceLock.Acquire(dir, TimeSpan.FromSeconds(2));
        Assert.NotNull(again);
    }
}
