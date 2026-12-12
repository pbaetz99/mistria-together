using System.Text.Json.Nodes;
using MistriaTogether.Relay.Legacy;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>A temp "Windows": game folder with an installed mod, relay folder with the running exe, the mp folder, and a staged bundle.</summary>
sealed class InstallRig : IDisposable
{
    public readonly UpdateFixture F = new();
    public readonly string GameDir, ModDir, RelayDir, ExePath, WindowedPath, MpDir;
    public readonly UpdateStore Store;
    public readonly FakeProbe Game = new();
    public readonly FakeMomi Momi = new();
    public FlakySwap Swap = new();
    public Func<string, long> Free = _ => long.MaxValue;
    public Func<string?> FindGame;
    public readonly List<string> Log = [];

    public InstallRig(string installedVersion = "1.0.0", RelayExeNames? family = null)
    {
        GameDir = F.Dir("game");
        ModDir = Path.Combine(GameDir, "mods", "Multiplayer");
        CopyDir(F.MakeMod("old-mod", installedVersion, 1000, 77), ModDir);
        RelayDir = F.Dir("relay");
        (ExePath, WindowedPath) = (family ?? RelayExeNames.Old).In(RelayDir);
        File.WriteAllText(ExePath, "old-relay");
        MpDir = F.Dir("mp");
        Store = new UpdateStore(MpDir, Path.Combine(RelayDir, "update")); // journal and counter next to the exe, as the relay does it
        FindGame = () => GameDir;
    }

    public UpdateInstaller NewInstaller(IFileSwap? swap = null) =>
        new(Store, F.PublicKey, FindGame, ExePath, Game, Momi, swap ?? Swap, Free, Log.Add);

    public StagedUpdate Stage(string bundle)
    {
        UpdateBundle.VerifyFile(bundle, F.PublicKey, out var header);
        var id = UpdateBundle.HashFile(bundle);
        Directory.CreateDirectory(Store.StagedDir);
        File.Copy(bundle, Store.StagedBundle(id), overwrite: true);
        var staged = new StagedUpdate(id, header!.Manifest.Seq, header.Manifest.Version);
        Store.SetStaged(staged);
        return staged;
    }

    public StagedUpdate StageNew(long seq = 2, string version = "2.0.0", bool dryRun = false, string? windowed = null, string? relayExe = null, bool newNames = false)
    {
        var mod = F.MakeMod($"new-mod-{seq}", version, 1500, (int)seq);
        return Stage(F.Pack(mod, relayExe ?? F.MakeExe($"new-{seq}.exe", $"new-relay-{seq}"), seq, version, dryRun: dryRun, windowed: windowed, newNames: newNames));
    }

    public string ModTree() => UpdateBundle.ModTreeOfFolder(ModDir);
    public string OldTree { get; set; } = "";
    public string Exe => File.ReadAllText(ExePath);

    public JsonObject Status() => JsonNode.Parse(File.ReadAllText(Path.Combine(MpDir, "mp_update.json")))!.AsObject();
    public string? JournalStep() => Store.ReadJson(Store.JournalFile)?["step"]?.GetValue<string>();

    public IEnumerable<string> Leftovers() =>
        Directory.EnumerateFileSystemEntries(Path.Combine(GameDir, "mods")).Concat(Directory.EnumerateFileSystemEntries(RelayDir))
            .Select(Path.GetFileName).Where(n => n!.Contains(".new") || n.EndsWith(".bad", StringComparison.Ordinal))!;

    public void AssertOldState()
    {
        Assert.Equal(OldTree, ModTree());
        Assert.Equal("old-relay", Exe);
        Assert.Empty(Leftovers());
    }

    public static void CopyDir(string from, string to)
    {
        Directory.CreateDirectory(to);
        foreach (var file in Directory.EnumerateFiles(from, "*", SearchOption.AllDirectories))
        {
            var target = Path.Combine(to, Path.GetRelativePath(from, file));
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            File.Copy(file, target);
        }
    }

    public void Dispose() => F.Dispose();
}

public sealed class UpdateInstallerTests
{
    static InstallRig Rig(string installed = "1.0.0")
    {
        var rig = new InstallRig(installed);
        rig.OldTree = rig.ModTree();
        return rig;
    }

    [Fact]
    public async Task InstallSwapsModRunsMomiReplacesExeAndKeepsBackups()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        var wasRunningWhenMomiRan = false;
        var foldersMomiSaw = Array.Empty<string>();
        rig.Momi.OnRun = _ =>
        {
            wasRunningWhenMomiRan = UpdateBundle.ModTreeOfFolder(rig.ModDir) != rig.OldTree;
            foldersMomiSaw = Directory.GetDirectories(Path.Combine(rig.GameDir, "mods")).Select(Path.GetFileName).ToArray()!;
        };

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.True(outcome.ModChanged);
        Assert.True(wasRunningWhenMomiRan);                       // MOMI saw the NEW mod
        Assert.Equal(["Multiplayer"], foldersMomiSaw);            // and no backup next to it (MOMI reads every folder in mods)
        Assert.Equal(1, rig.Momi.Runs);
        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Equal("old-relay", File.ReadAllText(rig.ExePath + ".old"));
        Assert.True(Directory.Exists(Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-0")));
        Assert.Contains("1.0.0", File.ReadAllText(Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-0", "manifest.json")));
        Assert.Contains("2.0.0", File.ReadAllText(Path.Combine(rig.ModDir, "manifest.json")));
        Assert.Equal(2, rig.Store.Installed!.Seq);
        Assert.Null(rig.Store.Staged);
        Assert.Equal("restarting", rig.JournalStep());
        Assert.Equal("installed", rig.Status()["state"]!.GetValue<string>());
        Assert.True(rig.Status()["mod_changed"]!.GetValue<bool>());
        Assert.Equal("2.0.0", rig.Status()["version"]!.GetValue<string>());
        Assert.Empty(rig.Leftovers());
    }

    [Fact]
    public async Task MarkDoneTurnsRestartingIntoDoneAndNothingElse()
    {
        using var rig = Rig();
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        UpdateInstaller.MarkDone(rig.Store);

        Assert.Equal("done", rig.JournalStep());
        UpdateInstaller.MarkDone(rig.Store);
        Assert.Equal("done", rig.JournalStep());
    }

    [Fact]
    public async Task AnOlderBackupIsReplacedByTheNewOne()
    {
        using var rig = Rig();
        Directory.CreateDirectory(Path.Combine(rig.GameDir, "mods", "Multiplayer.bak-41"));   // where relays before beta 4 put it
        Directory.CreateDirectory(Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-40"));

        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.False(Directory.Exists(Path.Combine(rig.GameDir, "mods", "Multiplayer.bak-41")));
        Assert.False(Directory.Exists(Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-40")));
        Assert.True(Directory.Exists(Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-0")));
    }

    [Fact]
    public async Task AFailedSwapKeepsTheOlderBackups()
    {
        using var rig = Rig();
        var older = Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-40");
        var legacy = Path.Combine(rig.GameDir, "mods", "Multiplayer.bak-41");
        Directory.CreateDirectory(older);
        Directory.CreateDirectory(legacy);
        rig.Swap = new FlakySwap { FailOnCall = 1 };               // a file in mods\Multiplayer is held open (VM test, 06.12.2026)

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        rig.AssertOldState();
        Assert.True(Directory.Exists(older));                      // the earlier anchor is still there
        Assert.True(Directory.Exists(legacy));
    }

    [Fact]
    public async Task AnOldBackupThatCannotBeRemovedStopsTheInstallAndNeverReplacesTheWorkingMod()
    {
        if (OperatingSystem.IsWindows())
            return;
        using var rig = Rig();
        var stuck = Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-0", "sub");
        Directory.CreateDirectory(stuck);
        File.WriteAllText(Path.Combine(stuck, "half.txt"), "half deleted");
        File.SetUnixFileMode(stuck, UnixFileMode.UserRead | UnixFileMode.UserExecute); // the folder cannot be emptied
        try
        {
            var staged = rig.StageNew();

            var outcome = await rig.NewInstaller().InstallAsync(staged, default);

            Assert.Equal(InstallResult.Failed, outcome.Result);
            Assert.Contains("old backup", outcome.Why);
            Assert.Equal(rig.OldTree, rig.ModTree());               // the working mod was not touched, nor replaced by the leftover
            Assert.Equal("old-relay", rig.Exe);
            Assert.Equal(0, rig.Momi.Runs);
            Assert.Equal("rolled_back", rig.JournalStep());
        }
        finally
        {
            File.SetUnixFileMode(stuck, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }
    }

    [Fact]
    public async Task WhenMomiFailsTheOldModAndExeComeBackAndMomiRunsForTheOldMod()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        // the first run (new mod) fails, the second (undo) succeeds
        rig.Momi.RunResult = "MOMI reports no successful compile gate";
        var runs = 0;
        rig.Momi.OnRun = _ => { if (++runs == 2) rig.Momi.RunResult = null; };

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("compile gate", outcome.Why);
        Assert.Equal(2, rig.Momi.Runs);
        rig.AssertOldState();
        Assert.Null(rig.Store.Installed);
        Assert.Equal("rolled_back", rig.JournalStep());
        Assert.Equal("failed", rig.Status()["state"]!.GetValue<string>());
        Assert.Equal(1, rig.Store.Attempts(staged.Id));
        Assert.NotNull(rig.Store.Staged);                          // kept for another try
    }

    [Fact]
    public async Task IfMomiCannotRebuildTheOldModEitherTheUndoStaysPendingAndRunsLater()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Momi.RunResult = "MOMI reports no successful compile gate";
        var installer = rig.NewInstaller();

        await installer.InstallAsync(staged, default);

        Assert.Equal("momi_pending", rig.JournalStep());
        rig.AssertOldState();

        rig.Momi.RunResult = null;
        var ran = await installer.CompletePendingAsync(default);

        Assert.True(ran);
        Assert.Equal("rolled_back", rig.JournalStep());
        Assert.False(await installer.CompletePendingAsync(default));
    }

    [Fact]
    public async Task AnUndoThatKeepsFailingIsGivenUpAfterThreeLaterTries()
    {
        using var rig = Rig();
        rig.Momi.RunResult = "MOMI reports no successful compile gate";
        var installer = rig.NewInstaller();
        await installer.InstallAsync(rig.StageNew(), default);
        Assert.Equal("momi_pending", rig.JournalStep());
        var runsBefore = rig.Momi.Runs;

        for (var i = 0; i < RelayLimits.MaxUpdateAttempts; i++)
            Assert.True(await installer.CompletePendingAsync(default));
        Assert.False(await installer.CompletePendingAsync(default));

        Assert.Equal(runsBefore + RelayLimits.MaxUpdateAttempts, rig.Momi.Runs);
        Assert.Equal("rolled_back", rig.JournalStep());
        Assert.False(await installer.CompletePendingAsync(default));
        Assert.Equal(runsBefore + RelayLimits.MaxUpdateAttempts, rig.Momi.Runs);
    }

    [Fact]
    public async Task APendingUndoWaitsWhileTheGameRuns()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Momi.RunResult = "MOMI reports no successful compile gate";
        rig.Momi.OnRun = _ => rig.Game.Value = true;               // the game starts while MOMI runs
        var installer = rig.NewInstaller();

        await installer.InstallAsync(staged, default);

        Assert.Equal("momi_pending", rig.JournalStep());
        Assert.Equal(1, rig.Momi.Runs);                            // no second run while the game is up
        Assert.False(await installer.CompletePendingAsync(default));
        rig.Game.Value = false;
        rig.Momi.RunResult = null;
        Assert.True(await installer.CompletePendingAsync(default));
        Assert.Equal(2, rig.Momi.Runs);
    }

    [Fact]
    public async Task ARunningGameDefersEverythingAndTouchesNothing()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Game.Value = true;

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Deferred, outcome.Result);
        rig.AssertOldState();
        Assert.Equal(0, rig.Momi.Runs);
        Assert.NotNull(rig.Store.Staged);
        Assert.Equal(0, rig.Store.Attempts(staged.Id));
    }

    // Running() is asked at: start (1), after unpacking (2), before the swap (3), after the mod moved to its backup (4),
    // before MOMI (5), after MOMI (6). The game appearing at any of the first five undoes everything; at the sixth it is noted.
    [Theory]
    [InlineData(2)]
    [InlineData(3)]
    [InlineData(4)]
    [InlineData(5)]
    public async Task AGameThatStartsDuringTheInstallBeforeMomiRollsEverythingBack(int callNumber)
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        FakeProbe probe = null!;
        probe = new FakeProbe(() => probe.Calls >= callNumber);

        var outcome = await new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, rig.ExePath, probe, rig.Momi, rig.Swap, rig.Free).InstallAsync(staged, default);

        Assert.Equal(InstallResult.Deferred, outcome.Result);
        rig.AssertOldState();
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Null(rig.Store.Installed);
        Assert.NotNull(rig.Store.Staged);
        Assert.Equal(0, rig.Store.Attempts(staged.Id));
        Assert.Equal("staged", rig.Status()["state"]!.GetValue<string>());
    }

    [Fact]
    public async Task AGameThatStartsWhileMomiRunsDoesNotInterruptItButIsReported()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        var calls = 0;
        var probe = new FakeProbe(() => ++calls >= 6);

        var outcome = await new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, rig.ExePath, probe, rig.Momi, rig.Swap, rig.Free).InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.True(outcome.GameStartedDuring);
        Assert.True(rig.Status()["game_started_during"]!.GetValue<bool>());
        Assert.Equal("new-relay-2", rig.Exe);
    }

    // The process dies after the Nth rename: the next start undoes it from the journal.
    [Theory]
    [InlineData(1)]   // mod to backup
    [InlineData(2)]   // new mod into place
    [InlineData(3)]   // exe to .old
    [InlineData(4)]   // new exe into place (exe is missing at that moment)
    public async Task ACrashAtAnyRenameIsUndoneByTheNextStart(int crashOnCall)
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Swap = new FlakySwap { CrashOnCall = crashOnCall };

        await Assert.ThrowsAsync<InvalidOperationException>(() => rig.NewInstaller().InstallAsync(staged, default));
        await rig.NewInstaller(new FlakySwap()).RecoverAsync(default);

        rig.AssertOldState();
        Assert.Null(rig.Store.Installed);
        Assert.Equal("failed", rig.Status()["state"]!.GetValue<string>());
        Assert.Equal(1, rig.Store.Attempts(staged.Id));
        Assert.Contains(rig.JournalStep(), new[] { "rolled_back", "momi_pending" });
    }

    [Fact]
    public async Task ACrashWhileMomiRunsIsUndoneAndMomiRunsForTheOldMod()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Momi.OnRun = _ => throw new InvalidOperationException("simulated: the process died here");

        await Assert.ThrowsAsync<InvalidOperationException>(() => rig.NewInstaller().InstallAsync(staged, default));
        Assert.Equal("momi_running", rig.JournalStep());
        rig.Momi.OnRun = null;
        await rig.NewInstaller().RecoverAsync(default);

        rig.AssertOldState();
        Assert.Equal(2, rig.Momi.Runs);
        Assert.Equal("rolled_back", rig.JournalStep());
    }

    [Fact]
    public async Task ACrashWhileUnpackingLeavesNoUnpackedFilesBehindAfterRecovery()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Momi.Ready = false;
        rig.Momi.OnRun = null;
        rig.Momi.DownloadResult = null;
        var crashing = new CrashingMomi();

        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, rig.ExePath, rig.Game, crashing, rig.Swap, rig.Free).InstallAsync(staged, default));
        Assert.Equal("extracting", rig.JournalStep());
        Assert.NotEmpty(rig.Leftovers());

        await rig.NewInstaller().RecoverAsync(default);

        rig.AssertOldState();
        Assert.Equal(0, rig.Momi.Runs);                            // MOMI had not touched the game: nothing to rebuild
    }

    sealed class CrashingMomi : IMomiRunner
    {
        public bool IsReady(BundleMomi momi) => false;
        public Task<string?> DownloadAsync(BundleMomi momi, CancellationToken ct) => throw new InvalidOperationException("simulated: the process died here");
        public Task<string?> RunAsync(BundleMomi momi, string gameDir, string logFile, CancellationToken ct) => Task.FromResult<string?>(null);
    }

    [Fact]
    public async Task ARestartingJournalMeansTheNewRelayIsUpAndIsKept()
    {
        using var rig = Rig();
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("done", rig.JournalStep());
        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Equal(2, rig.Store.Installed!.Seq);
    }

    [Fact]
    public async Task ABadRestartRollsBackExeModAndInstalledSeq()
    {
        using var rig = Rig();
        rig.Store.SetInstalled(new InstalledUpdate(1, "1.0.0", "old-id"));
        var staged = rig.StageNew();
        var installer = rig.NewInstaller();
        await installer.InstallAsync(staged, default);

        var problem = await installer.RollBackAfterBadRestartAsync("the new relay did not come up", default);

        Assert.Null(problem);
        Assert.Equal(rig.OldTree, rig.ModTree());
        Assert.Equal("old-relay", rig.Exe);
        Assert.Equal(1, rig.Store.Installed!.Seq);
        Assert.Equal("failed", rig.Status()["state"]!.GetValue<string>());
        Assert.Equal(1, rig.Store.Attempts(staged.Id));
        Assert.Equal(2, rig.Momi.Runs);                            // once for the new mod, once for the old one
    }

    [Fact]
    public async Task ARenameThatFailsOnTheExeLeavesTheOldExeAndRollsTheModBack()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Swap = new FlakySwap { FailOnCall = 4 };               // the new exe cannot be moved into place

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        rig.AssertOldState();
        Assert.Null(rig.Store.Installed);
        Assert.False(File.Exists(rig.ExePath + ".old"));
    }

    [Fact]
    public async Task ARenameThatFailsOnTheModFolderChangesNothing()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Swap = new FlakySwap { FailOnCall = 1 };               // the running game keeps a file open

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        rig.AssertOldState();
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal(0, rig.Momi.Downloads);
    }

    [Fact]
    public async Task AnUpdateWithoutModChangesOnlyReplacesTheRelayAndNeverRunsMomi()
    {
        using var rig = Rig();
        var mod = rig.F.Dir("same-mod");
        InstallRig.CopyDir(rig.ModDir, mod);
        var staged = rig.Stage(rig.F.Pack(mod, rig.F.MakeExe("n.exe", "new-relay-9"), 9, "1.0.0"));
        rig.Momi.Ready = false;

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.False(outcome.ModChanged);
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal(0, rig.Momi.Downloads);
        Assert.Equal("new-relay-9", rig.Exe);
        Assert.Equal(rig.OldTree, rig.ModTree());
        Assert.False(Directory.Exists(Path.Combine(UpdateInstaller.BackupDir(rig.GameDir), "Multiplayer.bak-0")));
        Assert.False(Directory.Exists(Path.Combine(rig.GameDir, "mods", ".Multiplayer.new-9")));
        Assert.False(rig.Status()["mod_changed"]!.GetValue<bool>());
    }

    [Theory]
    [InlineData(LegacyNames.RelayExe, true)]
    [InlineData("momimprelay-MIT-fenster.EXE", true)]
    [InlineData(LegacyNames.WindowedStem, true)]
    [InlineData("dotnet.exe", false)]
    [InlineData(LegacyNames.RelayStem + "-old.exe", false)]
    public void TheNameRuleAcceptsExactlyTheTwoShippedExes(string name, bool ok) =>
        Assert.Equal(ok, UpdateInstaller.IsRelayExe(Path.Combine("x", name)));

    [Fact]
    public async Task TheWindowedRelayCanInstallAndReplacesBothExes()
    {
        using var rig = Rig();
        File.Copy(rig.F.MakeFakePe("old-gui.exe"), rig.WindowedPath);
        var newPe = rig.F.MakeFakePe("new-relay.exe");
        var staged = rig.StageNew(relayExe: newPe);
        var windowedRun = new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, rig.WindowedPath, rig.Game, rig.Momi, rig.Swap, rig.Free, rig.Log.Add);

        var outcome = await windowedRun.InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.Equal("old-relay", File.ReadAllText(rig.ExePath + ".old"));
        Assert.Equal(2, File.ReadAllBytes(rig.ExePath)[0x80 + 24 + 68]);
        Assert.Equal(3, File.ReadAllBytes(rig.WindowedPath)[0x80 + 24 + 68]);
        Assert.Equal(2, File.ReadAllBytes(rig.WindowedPath + ".old")[0x80 + 24 + 68]);
    }

    [Fact]
    public async Task TheWindowedRelayRunningAloneStillInstallsAndLeavesNoStrayFile()
    {
        using var rig = Rig();
        File.Delete(rig.ExePath);
        File.Copy(rig.F.MakeFakePe("old-gui.exe"), rig.WindowedPath);
        var staged = rig.StageNew(relayExe: rig.F.MakeFakePe("new-relay.exe"));
        var windowedRun = new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, rig.WindowedPath, rig.Game, rig.Momi, rig.Swap, rig.Free, rig.Log.Add);

        var outcome = await windowedRun.InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.False(File.Exists(rig.ExePath));
        Assert.False(File.Exists(rig.ExePath + ".new"));
        Assert.Equal(3, File.ReadAllBytes(rig.WindowedPath)[0x80 + 24 + 68]);
    }

    [Fact]
    public async Task ABadRestartOfTheWindowedRelayRollsBackBothExes()
    {
        using var rig = Rig();
        File.Copy(rig.F.MakeFakePe("old-gui.exe"), rig.WindowedPath);
        var staged = rig.StageNew(relayExe: rig.F.MakeFakePe("new-relay.exe"));
        var windowedRun = new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, rig.WindowedPath, rig.Game, rig.Momi, rig.Swap, rig.Free, rig.Log.Add);
        await windowedRun.InstallAsync(staged, default);

        await windowedRun.RollBackAfterBadRestartAsync("test", default);

        Assert.Equal("old-relay", File.ReadAllText(rig.ExePath));
        Assert.Equal(2, File.ReadAllBytes(rig.WindowedPath)[0x80 + 24 + 68]);
    }

    [Fact]
    public async Task TheWindowedRelayIsDerivedFromTheNewExeAndTheOldOneIsKept()
    {
        using var rig = Rig();
        File.Copy(rig.F.MakeFakePe("old-gui.exe"), rig.WindowedPath);
        var newPe = rig.F.MakeFakePe("new-relay.exe");
        var staged = rig.StageNew(relayExe: newPe);

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        var windowed = File.ReadAllBytes(rig.WindowedPath);
        Assert.Equal(3, windowed[0x80 + 24 + 68]);                 // console subsystem
        Assert.Equal(2, File.ReadAllBytes(rig.WindowedPath + ".old")[0x80 + 24 + 68]);
        Assert.Equal(2, File.ReadAllBytes(rig.ExePath)[0x80 + 24 + 68]);
    }

    [Fact]
    public async Task ABundledWindowedExeReplacesTheWindowedRelayAsIs()
    {
        using var rig = Rig();
        File.WriteAllText(rig.WindowedPath, "old-windowed");
        var staged = rig.StageNew(windowed: rig.F.MakeExe("bundled-windowed.exe", "bundled-windowed"));

        await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal("bundled-windowed", File.ReadAllText(rig.WindowedPath));
        Assert.Equal("old-windowed", File.ReadAllText(rig.WindowedPath + ".old"));
    }

    [Fact]
    public async Task WithoutAWindowedRelayOnDiskNoneIsCreated()
    {
        using var rig = Rig();
        var staged = rig.StageNew(relayExe: rig.F.MakeFakePe("n.exe"));

        await rig.NewInstaller().InstallAsync(staged, default);

        Assert.False(File.Exists(rig.WindowedPath));
    }

    [Fact]
    public async Task ADryRunUnpacksChecksAndReplacesNothing()
    {
        using var rig = Rig();
        var staged = rig.StageNew(dryRun: true);
        rig.Momi.Ready = false;

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.DryRun, outcome.Result);
        rig.AssertOldState();
        Assert.Equal(1, rig.Momi.Downloads);                       // proves the MOMI download path before a real update needs it
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal("dryrun_ok", rig.Status()["state"]!.GetValue<string>());
        Assert.Null(rig.Store.Staged);
        Assert.Null(rig.Store.Installed);
        Assert.True(rig.Store.Attempts(staged.Id) >= RelayLimits.MaxUpdateAttempts);
    }

    [Fact]
    public async Task AMomiDownloadThatFailsAbandonsTheInstallBeforeAnythingIsReplaced()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Momi.Ready = false;
        rig.Momi.DownloadResult = "MOMI download does not match its checksum; not run";

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        rig.AssertOldState();
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal("rolled_back", rig.JournalStep());
    }

    [Fact]
    public async Task AMomiDownloadWithoutNetworkKeepsTheBundleStagedAndCostsNoAttempt()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Momi.Ready = false;
        rig.Momi.DownloadResult = MomiRunner.DownloadFailed + "no route to host";

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Deferred, outcome.Result);
        rig.AssertOldState();
        Assert.Equal(0, rig.Store.Attempts(staged.Id));
        Assert.NotNull(rig.Store.Staged);
    }

    [Fact]
    public async Task AMissingMomiIsDownloadedOnceAndTheInstallGoesOn()
    {
        using var rig = Rig();
        rig.Momi.Ready = false;

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.Equal(1, rig.Momi.Downloads);
    }

    // ---------------------------------------------------------------- guards: nothing is touched when one fails

    [Fact]
    public async Task OnlyTheTwoRelayExesReplaceThemselves()
    {
        using var rig = Rig();
        var other = Path.Combine(rig.RelayDir, "dotnet.exe");
        File.WriteAllText(other, "dotnet");
        var staged = rig.StageNew();

        var outcome = await new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, other, rig.Game, rig.Momi, rig.Swap, rig.Free).InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("only the relay exe replaces itself", outcome.Why);
        Assert.Equal("dotnet", File.ReadAllText(other));
        Assert.Equal(rig.OldTree, rig.ModTree());
    }

    [Fact]
    public async Task AnUnsignedOrChangedStagedBundleIsRefusedAtInstallTime()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        var path = rig.Store.StagedBundle(staged.Id);
        var bytes = File.ReadAllBytes(path);
        bytes[^1] ^= 1;
        File.WriteAllBytes(path, bytes);

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("not valid", outcome.Why);
        rig.AssertOldState();
    }

    [Fact]
    public async Task ABundleNotNewerThanInstalledIsRefused()
    {
        using var rig = Rig();
        rig.Store.SetInstalled(new InstalledUpdate(5, "5.0.0", "x"));
        var staged = rig.StageNew(seq: 5, version: "5.0.0");

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("not newer", outcome.Why);
        rig.AssertOldState();
    }

    [Fact]
    public async Task WithoutTheGameFolderOrOurModNothingIsDone()
    {
        using var rig = Rig();
        var staged = rig.StageNew();

        rig.FindGame = () => null;
        Assert.Contains("was not found", (await rig.NewInstaller().InstallAsync(staged, default)).Why);

        rig.FindGame = () => rig.GameDir;
        File.WriteAllText(Path.Combine(rig.ModDir, "manifest.json"), "{\"name\":\"Other\"}");
        Assert.Contains("not the Multiplayer mod", (await rig.NewInstaller().InstallAsync(staged, default)).Why);

        Directory.Delete(rig.ModDir, true);
        Assert.Contains("is missing", (await rig.NewInstaller().InstallAsync(staged, default)).Why);
        Assert.Equal("old-relay", rig.Exe);
        Assert.Equal(0, rig.Momi.Runs);
    }

    [Fact]
    public async Task TooLittleDiskSpaceStopsBeforeAnythingIsUnpacked()
    {
        using var rig = Rig();
        rig.Free = _ => 1000;

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("disk space", outcome.Why);
        rig.AssertOldState();
    }

    [Fact]
    public async Task AFolderThatCannotBeWrittenStopsBeforeAnythingIsUnpacked()
    {
        if (OperatingSystem.IsWindows() || Environment.UserName == "root")
            return;
        using var rig = Rig();
        var staged = rig.StageNew();
        var relayDir = rig.RelayDir;
        File.SetUnixFileMode(relayDir, UnixFileMode.UserRead | UnixFileMode.UserExecute);
        try
        {
            var outcome = await rig.NewInstaller().InstallAsync(staged, default);

            Assert.Equal(InstallResult.Failed, outcome.Result);
            Assert.Contains("cannot write", outcome.Why);
            Assert.Equal(rig.OldTree, rig.ModTree());
        }
        finally
        {
            File.SetUnixFileMode(relayDir, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }
    }

    [Fact]
    public async Task ThreeFailuresDropTheStagedBundle()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.FindGame = () => null;
        var installer = rig.NewInstaller();

        await installer.InstallAsync(staged, default);
        await installer.InstallAsync(staged, default);
        Assert.NotNull(rig.Store.Staged);
        await installer.InstallAsync(staged, default);

        Assert.Equal(3, rig.Store.Attempts(staged.Id));
        Assert.Null(rig.Store.Staged);
    }

    [Fact]
    public async Task AnOldDotOldFileFromAnEarlierUpdateIsNeverRestored()
    {
        using var rig = Rig();
        File.WriteAllText(rig.ExePath + ".old", "ancient-relay");
        rig.Swap = new FlakySwap { FailOnCall = 4 };

        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal("old-relay", rig.Exe);
    }
}
