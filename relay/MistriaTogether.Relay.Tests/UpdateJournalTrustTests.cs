using System.Text.Json;
using MistriaTogether.Relay.Update;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Tests;

/// <summary>
/// The update folder in the game's data folder can be written by any mod in the game. These tests hold what such a mod may
/// write there (a journal, a counter, a staged entry) and what the relay must not do with it: delete, move or start anything
/// outside its own install. And that an install that really was interrupted, also one the 5.5.2 relay began, is still undone.
/// </summary>
public sealed class UpdateJournalTrustTests
{
    static InstallRig Rig()
    {
        var rig = new InstallRig();
        rig.OldTree = rig.ModTree();
        return rig;
    }

    static string DataDir(InstallRig rig) => Path.Combine(rig.MpDir, "update");
    static string DataJournal(InstallRig rig) => Path.Combine(DataDir(rig), "install.json");
    static string DataInstalled(InstallRig rig) => Path.Combine(DataDir(rig), "installed.json");
    static string OwnDir(InstallRig rig) => Path.Combine(rig.RelayDir, "update"); // next to the exe: the game cannot write there
    static string? StepIn(string file) => new UpdateStore("unused").ReadJson(file)?["step"]?.ToString();

    static string NewDirOf(string gameDir, long seq = 2) => Path.Combine(gameDir, "mods", $".Multiplayer.new-{seq}");
    static string BackupOf(string gameDir, long oldSeq = 0) => Path.Combine(UpdateInstaller.BackupDir(gameDir), $"Multiplayer.bak-{oldSeq}");

    /// <summary>A journal in the data folder, in the format the 5.5.2 installer writes, with any field replaced.</summary>
    static void Forge(InstallRig rig, string step, string? id = null, long seq = 2, long oldSeq = 0, string? gameDir = null, string? newDir = null,
        string? backup = null, string? exe = null, BundleMomi? momi = null)
    {
        gameDir ??= rig.GameDir;
        var journal = new InstallJournal(id ?? new string('c', 64), seq, "2.0.0", step, oldSeq, "1.0.0", "", gameDir, exe ?? rig.ExePath, backup,
            newDir ?? NewDirOf(gameDir, seq), true, momi ?? rig.F.Momi);
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(DataJournal(rig), JsonSerializer.Serialize(journal, new JsonSerializerOptions(JsonSerializerDefaults.Web)));
    }

    static string Victim(InstallRig rig, string name = "victim")
    {
        var dir = rig.F.Dir(name);
        File.WriteAllText(Path.Combine(dir, "precious.txt"), "do not lose");
        return dir;
    }

    /// <summary>The journal was put aside and logged, and nothing was deleted, moved or started.</summary>
    static void AssertPutAside(InstallRig rig)
    {
        Assert.False(File.Exists(DataJournal(rig)));
        Assert.True(File.Exists(DataJournal(rig) + ".bad"));
        Assert.Contains(rig.Log, line => line.Contains("not believed"));
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal(0, rig.Swap.Calls);
        Assert.Equal(rig.OldTree, rig.ModTree());
        Assert.Equal("old-relay", rig.Exe);
    }

    // ---------------------------------------------------------------- the attack picture

    [Fact]
    public async Task AJournalThatNamesAFolderOutsideAsTheNewModDeletesNothing()
    {
        using var rig = Rig();
        var victim = Victim(rig);
        Forge(rig, "extracting", newDir: victim);

        await rig.NewInstaller().RecoverAsync(default);

        Assert.True(File.Exists(Path.Combine(victim, "precious.txt")));
        AssertPutAside(rig);
    }

    [Fact]
    public async Task AJournalThatNamesAFolderOutsideAsTheBackupMovesNothingOverTheMod()
    {
        using var rig = Rig();
        var victim = Victim(rig);
        Forge(rig, "mod_swapped", backup: victim);

        await rig.NewInstaller().RecoverAsync(default);

        Assert.True(File.Exists(Path.Combine(victim, "precious.txt")));
        AssertPutAside(rig);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AJournalWithDotDotInAPathIsNotFollowedOutOfTheGameFolder(bool asNewDir)
    {
        using var rig = Rig();
        var victim = Victim(rig);
        var escape = Path.Combine(asNewDir ? Path.Combine(rig.GameDir, "mods") : UpdateInstaller.BackupDir(rig.GameDir), "..", "..", "victim");
        Assert.Equal(victim, Path.GetFullPath(escape));
        if (asNewDir)
            Forge(rig, "extracting", newDir: escape);
        else
            Forge(rig, "mod_swapped", backup: escape);

        await rig.NewInstaller().RecoverAsync(default);

        Assert.True(File.Exists(Path.Combine(victim, "precious.txt")));
        AssertPutAside(rig);
    }

    [Fact]
    public async Task AJournalThatNamesAnotherGameFolderTouchesNothingThere()
    {
        using var rig = Rig();
        var other = rig.F.Dir("other-game");
        var otherMod = Path.Combine(other, "mods", "Multiplayer");
        InstallRig.CopyDir(rig.F.MakeMod("their-mod", "7.0.0"), otherMod);
        InstallRig.CopyDir(rig.F.MakeMod("their-backup", "6.0.0"), BackupOf(other));
        var before = UpdateBundle.ModTreeOfFolder(otherMod);
        Forge(rig, "momi_running", gameDir: other, backup: BackupOf(other));

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal(before, UpdateBundle.ModTreeOfFolder(otherMod));
        Assert.True(Directory.Exists(BackupOf(other)));
        Assert.Null(rig.Momi.RanIn); // MOMI was not started for a folder the journal chose
        AssertPutAside(rig);
    }

    [Theory]
    [InlineData("mt-relay.exe")]
    [InlineData("notepad.exe")]
    public async Task AJournalThatNamesAnotherProgramTouchesNoFileNextToIt(string name)
    {
        using var rig = Rig();
        var other = rig.F.Dir("other-program");
        var names = (Legacy.RelayExeNames.Of(name) ?? Legacy.RelayExeNames.Old).In(other); // what the 5.5.2 rollback derives from the journal's exe
        File.WriteAllText(names.Main, "their-current");
        File.WriteAllText(names.Main + ".old", "their-old");
        File.WriteAllText(names.Main + ".new", "their-new");
        Forge(rig, "exe_swapping", exe: Path.Combine(other, name));

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("their-current", File.ReadAllText(names.Main));
        Assert.Equal("their-old", File.ReadAllText(names.Main + ".old"));
        Assert.Equal("their-new", File.ReadAllText(names.Main + ".new"));
        Assert.False(File.Exists(names.Main + ".bad"));
        AssertPutAside(rig);
    }

    [Fact]
    public async Task MomiIsTakenFromTheSignedBundleNeverFromAJournalInTheDataFolder()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        var theirs = new BundleMomi("6.6.6", "evil.exe", "https://github.com/evil/evil/releases/download/1/evil.exe", new string('b', 64));
        Forge(rig, "momi_running", id: staged.Id, momi: theirs); // every folder is the right one: only MOMI is forged

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal(1, rig.Momi.Runs);
        Assert.Equal(rig.F.Momi, rig.Momi.RanWith);
        Assert.Equal(rig.GameDir, rig.Momi.RanIn);
        Assert.Equal("rolled_back", StepIn(DataJournal(rig)));
    }

    [Fact]
    public async Task WithoutTheSignedBundleNoMomiIsRunForAJournalInTheDataFolder()
    {
        using var rig = Rig();
        Forge(rig, "momi_running", momi: new BundleMomi("6.6.6", "evil.exe", "https://github.com/evil/evil/releases/download/1/evil.exe", new string('b', 64)));

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal("rolled_back", StepIn(DataJournal(rig)));
        Assert.Contains("Setup", rig.Status()["why"]!.GetValue<string>());
    }

    [Fact]
    public async Task ALinkInPlaceOfTheNewModFolderIsNotFollowedOrRemoved()
    {
        using var rig = Rig();
        var victim = Victim(rig);
        if (!TryLink(NewDirOf(rig.GameDir), victim))
            return; // this system does not let the test create links
        Forge(rig, "extracting");

        await rig.NewInstaller().RecoverAsync(default);

        Assert.True(File.Exists(Path.Combine(victim, "precious.txt")));
        Assert.NotNull(new DirectoryInfo(NewDirOf(rig.GameDir)).LinkTarget);
        AssertPutAside(rig);
    }

    [Fact]
    public async Task ALinkInPlaceOfTheBackupIsNeverMovedOverTheMod()
    {
        using var rig = Rig();
        var theirs = rig.F.MakeMod("their-mod", "6.6.6"); // even a folder that looks like our mod
        Directory.CreateDirectory(UpdateInstaller.BackupDir(rig.GameDir));
        if (!TryLink(BackupOf(rig.GameDir), theirs))
            return;
        Forge(rig, "mod_swapped", backup: BackupOf(rig.GameDir));

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Null(new DirectoryInfo(rig.ModDir).LinkTarget);
        Assert.True(File.Exists(Path.Combine(theirs, "manifest.json")));
        AssertPutAside(rig);
    }

    static bool TryLink(string link, string target)
    {
        try
        {
            Directory.CreateSymbolicLink(link, target);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return false; }
    }

    [Fact]
    public async Task ABackupThatIsNotTheMultiplayerModIsNotMovedOverTheMod()
    {
        using var rig = Rig();
        Directory.CreateDirectory(BackupOf(rig.GameDir));
        File.WriteAllText(Path.Combine(BackupOf(rig.GameDir), "manifest.json"), "{\"name\":\"SomethingElse\"}");
        Forge(rig, "mod_swapped", backup: BackupOf(rig.GameDir));

        await rig.NewInstaller().RecoverAsync(default);

        AssertPutAside(rig);
    }

    [Theory]
    [InlineData("{\"step\":5,\"seq\":\"x\",\"id\":[1]}")]
    [InlineData("{\"step\":\"mod_swapped\"}")]
    [InlineData("{\"step\":\"mod_swapped\",\"id\":\"../../x\",\"seq\":2,\"version\":\"2.0.0\"}")]
    [InlineData("{\"step\":\"no_such_step\",\"seq\":2}")]
    public async Task AJournalThatIsNotOneIsPutAsideWithoutAnError(string text)
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(DataJournal(rig), text);

        UpdateInstaller.MarkDone(rig.Store);
        var installer = rig.NewInstaller();
        await installer.RecoverAsync(default);
        Assert.False(await installer.CompletePendingAsync(default));
        Assert.Null(await installer.RollBackAfterBadRestartAsync("test", default));

        AssertPutAside(rig);
    }

    [Fact]
    public async Task WhileTheGameFolderIsNotFoundAJournalIsKeptAndNothingIsDone()
    {
        using var rig = Rig();
        Forge(rig, "mod_swapped");
        rig.FindGame = () => null;

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("mod_swapped", StepIn(DataJournal(rig)));
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal(0, rig.Swap.Calls);
        Assert.False(File.Exists(Path.Combine(OwnDir(rig), "installed.json"))); // and it still counts at the next start

        rig.FindGame = () => rig.GameDir;
        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("rolled_back", StepIn(DataJournal(rig)));
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task ACounterTurnedBackInTheDataFolderDoesNotLetAnOlderSignedBundleIn(bool deleted)
    {
        using var rig = Rig();
        var older = rig.F.QuickBundle(1, "1.5.0"); // validly signed, but older than what is installed
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);
        UpdateInstaller.MarkDone(rig.Store);

        if (deleted)
            File.Delete(DataInstalled(rig));
        else
            File.WriteAllText(DataInstalled(rig), "{\"seq\":0,\"version\":\"\",\"id\":\"\"}");
        var staged = rig.Stage(older);
        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("not newer", outcome.Why);
        Assert.Equal(2, rig.Store.InstalledSeq);
        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Contains("2.0.0", File.ReadAllText(Path.Combine(rig.ModDir, "manifest.json")));
    }

    [Fact]
    public async Task OnceTheRelayHasItsOwnStateAJournalInTheDataFolderIsNotBelievedEvenWithTheRightFolders()
    {
        using var rig = Rig();
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);
        UpdateInstaller.MarkDone(rig.Store);
        await rig.NewInstaller().RecoverAsync(default); // a normal start
        var runs = rig.Momi.Runs;

        // As if the next install had died while the exe was swapped: the old exe (.old) and the old mod (the backup) are still on disk.
        Forge(rig, "exe_swapping", seq: 3, oldSeq: 0, backup: BackupOf(rig.GameDir));
        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Contains("2.0.0", File.ReadAllText(Path.Combine(rig.ModDir, "manifest.json")));
        Assert.Equal(2, rig.Store.InstalledSeq);
        Assert.Equal(runs, rig.Momi.Runs);
        Assert.True(File.Exists(DataJournal(rig) + ".bad"));
        Assert.Contains(rig.Log, line => line.Contains("not believed"));
    }

    [Fact]
    public void OnceTheRelayHasItsOwnCounterTheDataFolderCanNeitherRaiseNorLowerIt()
    {
        using var rig = Rig();
        rig.Store.SetInstalled(new InstalledUpdate(5, "5.0", "a"));

        foreach (var text in new[] { "{\"seq\":7,\"version\":\"7.0\",\"id\":\"b\"}", "{\"seq\":1,\"version\":5,\"id\":null}", "{\"seq\":1e99}", "{\"seq\":9223372036854775807}" })
        {
            File.WriteAllText(DataInstalled(rig), text);
            Assert.Equal(new InstalledUpdate(5, "5.0", "a"), rig.Store.Installed);
        }

        rig.Store.SetInstalled(new InstalledUpdate(4, "4.0", "c")); // the relay's own rollback
        Assert.Equal(4, rig.Store.InstalledSeq);
        rig.Store.ClearInstalled();
        Assert.Null(rig.Store.Installed);
        Assert.True(rig.Store.Seeded); // still its own state: a journal in the data folder stays unbelieved
    }

    [Fact]
    public void BeforeTheRelayHasItsOwnCounterTheDataFolderCountsAndIsTakenOverOnce()
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(DataInstalled(rig), "{\"seq\":7,\"version\":\"7.0\",\"id\":\"b\"}"); // Setup, or a relay up to 5.5.2, wrote it
        Assert.False(rig.Store.Seeded);
        Assert.Equal(7, rig.Store.InstalledSeq);

        rig.Store.Seed("7.0");
        File.WriteAllText(DataInstalled(rig), "{\"seq\":99}");

        Assert.True(rig.Store.Seeded);
        Assert.Equal(7, rig.Store.InstalledSeq);
    }

    [Fact]
    public async Task AHugeCounterWrittenByAModDoesNotFreezeUpdates()
    {
        using var rig = Rig();
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);
        UpdateInstaller.MarkDone(rig.Store);
        await rig.NewInstaller().RecoverAsync(default); // a normal start

        File.WriteAllText(DataInstalled(rig), "{\"seq\":4000000000,\"version\":\"9.9.9\",\"id\":\"\"}");
        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(seq: 3, version: "3.0.0"), default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.Equal(3, rig.Store.InstalledSeq);
    }

    [Fact]
    public async Task AHugeCounterDoesNotHideARealInterruptedInstall()
    {
        using var rig = Rig();
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);
        UpdateInstaller.MarkDone(rig.Store);
        await rig.NewInstaller().RecoverAsync(default);
        var staged = rig.StageNew(seq: 3, version: "3.0.0");
        rig.Swap = new FlakySwap { CrashOnCall = 3 };
        await Assert.ThrowsAsync<InvalidOperationException>(() => rig.NewInstaller().InstallAsync(staged, default));

        File.WriteAllText(DataInstalled(rig), "{\"seq\":4000000000,\"version\":\"9.9.9\",\"id\":\"\"}");
        await rig.NewInstaller(new FlakySwap()).RecoverAsync(default);

        Assert.Equal("rolled_back", rig.JournalStep()); // not ticked off as done
        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Contains("2.0.0", File.ReadAllText(Path.Combine(rig.ModDir, "manifest.json")));
        Assert.Equal(2, rig.Store.InstalledSeq);
    }

    [Fact]
    public void AStagedEntryWhoseIdIsAPathIsNoStagedBundle()
    {
        using var rig = Rig();
        var victim = Victim(rig);
        File.WriteAllText(Path.Combine(victim, "precious.mmpu"), "not ours");
        Directory.CreateDirectory(rig.Store.StagedDir);
        File.WriteAllText(Path.Combine(DataDir(rig), "staged.json"), "{\"id\":\"../../../victim/precious\",\"seq\":9,\"version\":\"9.0.0\"}");

        Assert.Null(rig.Store.Staged);
    }

    // ---------------------------------------------------------------- real interruptions are still undone

    /// <summary>The relay up to 5.5.2: journal and counter in the data folder, nothing next to the exe.</summary>
    static UpdateInstaller OldRelay(InstallRig rig, IFileSwap swap) =>
        new(new UpdateStore(rig.MpDir), rig.F.PublicKey, rig.FindGame, rig.ExePath, rig.Game, rig.Momi, swap, rig.Free, rig.Log.Add);

    [Fact]
    public async Task AnInstallTheOldRelayBeganAndThatDiedInTheExeSwapIsUndoneByTheNewRelay()
    {
        using var rig = Rig();
        File.WriteAllText(rig.WindowedPath, "old-windowed");
        var staged = rig.StageNew(windowed: rig.F.MakeExe("w.exe", "new-windowed"));
        // mod to backup, new mod, exe to .old, new exe; the process dies before the windowed exe is swapped
        await Assert.ThrowsAsync<InvalidOperationException>(() => OldRelay(rig, new FlakySwap { CrashOnCall = 5 }).InstallAsync(staged, default));
        Assert.Equal("new-relay-2", rig.Exe); // so the new relay is the one that starts next
        Assert.Equal("exe_swapping", StepIn(DataJournal(rig)));
        Assert.False(File.Exists(Path.Combine(OwnDir(rig), "install.json")));

        await rig.NewInstaller(new FlakySwap()).RecoverAsync(default);

        Assert.Equal(rig.OldTree, rig.ModTree());
        Assert.Equal("old-relay", rig.Exe);
        Assert.Equal("old-windowed", File.ReadAllText(rig.WindowedPath));
        Assert.DoesNotContain(rig.Leftovers(), name => name.Contains(".new"));
        Assert.Equal(2, rig.Momi.Runs);                            // once for the new mod, once for the old one
        Assert.Equal(rig.F.Momi, rig.Momi.RanWith);
        Assert.Equal("rolled_back", StepIn(DataJournal(rig)));      // where the old relay, back in place, reads it
        Assert.Equal("failed", rig.Status()["state"]!.GetValue<string>());
        Assert.Equal(1, rig.Store.Attempts(staged.Id));
        Assert.NotNull(rig.Store.Staged);                          // kept for another try
    }

    [Fact]
    public async Task AnInstallTheOldRelayFinishedIsMarkedDoneAndItsCounterIsTakenOver()
    {
        using var rig = Rig();
        Assert.Equal(InstallResult.Installed, (await OldRelay(rig, new FlakySwap()).InstallAsync(rig.StageNew(), default)).Result);
        Assert.Equal("restarting", StepIn(DataJournal(rig)));

        UpdateInstaller.MarkDone(rig.Store);                       // the new relay, started with --restarted
        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("done", StepIn(DataJournal(rig)));
        Assert.Equal("new-relay-2", rig.Exe);
        File.Delete(DataInstalled(rig));                           // from here on the data folder cannot turn the counter back
        Assert.Equal(2, rig.Store.InstalledSeq);
    }

    [Fact]
    public async Task TheJournalOfAnInstallLivesNextToTheExeAndACrashIsUndoneFromThere()
    {
        using var rig = Rig();
        var staged = rig.StageNew();
        rig.Swap = new FlakySwap { CrashOnCall = 3 };
        await Assert.ThrowsAsync<InvalidOperationException>(() => rig.NewInstaller().InstallAsync(staged, default));

        Assert.Equal("exe_swapping", StepIn(Path.Combine(OwnDir(rig), "install.json")));
        Assert.False(File.Exists(DataJournal(rig)));
        await rig.NewInstaller(new FlakySwap()).RecoverAsync(default);

        rig.AssertOldState();
        Assert.Equal(1, rig.Store.Attempts(staged.Id));
    }

    [Fact]
    public async Task ACrashRightAfterTheCounterWasRaisedCountsAsInstalledAndNothingIsTurnedBack()
    {
        using var rig = Rig();
        await rig.NewInstaller().InstallAsync(rig.StageNew(), default);
        // both exes were swapped and the counter written; the process died before the journal said "restarting"
        var journal = rig.Store.ReadJson(rig.Store.JournalFile)!;
        journal["step"] = "exe_swapping";
        rig.Store.WriteJson(rig.Store.JournalFile, journal);

        await rig.NewInstaller().RecoverAsync(default);

        Assert.Equal("done", rig.JournalStep());
        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Equal(2, rig.Store.InstalledSeq);
    }

    // ---------------------------------------------------------------- what else in the data folder must not decide (5.5.3 security review)

    static string OwnFile(InstallRig rig, string name) => Path.Combine(OwnDir(rig), name);

    [Fact]
    public void TheAttemptCounterLivesNextToTheExeAndTheDataFolderCannotFreezeAnUpdate()
    {
        using var rig = Rig();
        var id = new string('d', 64);
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(Path.Combine(DataDir(rig), "attempts.json"), "{\"" + id + "\":3}"); // a mod: "no more tries for this bundle"

        Assert.Equal(0, rig.Store.Attempts(id));
        Assert.Equal(1, rig.Store.AddAttempt(id));
        Assert.True(File.Exists(OwnFile(rig, "attempts.json")));
    }

    [Theory]
    [InlineData("{\"x\":\"three\"}")]
    [InlineData("{\"x\":1e99}")]
    [InlineData("{\"x\":-5}")]
    [InlineData("{\"x\":null}")]
    [InlineData("[1,2]")]
    public void AnAttemptCounterOfTheWrongTypeCountsAsNoTriesInsteadOfThrowing(string content)
    {
        using var rig = Rig();
        Directory.CreateDirectory(OwnDir(rig));
        File.WriteAllText(OwnFile(rig, "attempts.json"), content);

        Assert.Equal(0, rig.Store.Attempts("x"));
        Assert.Equal(1, rig.Store.AddAttempt("x"));
        rig.Store.Exhaust("x");
        Assert.Equal(RelayLimits.MaxUpdateAttempts, rig.Store.Attempts("x"));
    }

    [Fact]
    public void AHugeJsonFileInTheDataFolderIsNotReadIntoMemory()
    {
        using var rig = Rig();
        var path = Path.Combine(rig.F.Dir("big"), "x.json");
        using (var stream = File.Create(path))
        {
            stream.SetLength(64L << 20); // zeros: a read would fail on the first byte anyway; the size is what must be refused
        }

        Assert.Null(rig.Store.ReadJson(path));
        File.WriteAllText(path, "{\"a\":1}");
        Assert.NotNull(rig.Store.ReadJson(path));
    }

    [Fact]
    public async Task RestartOkIsWaitedForNextToTheExeAndAFolderOfThatNameInTheDataFolderDoesNotStopTheNewRelay()
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        Directory.CreateDirectory(Path.Combine(DataDir(rig), "restart_ok")); // a mod: the file cannot be written there

        UpdateRestart.WriteOk(rig.Store, "n1"); // must not throw

        Assert.True(await UpdateRestart.WaitOkAsync(rig.Store, "n1", TimeSpan.FromSeconds(2)));
        Directory.Delete(Path.Combine(DataDir(rig), "restart_ok"));
        UpdateRestart.WriteOk(rig.Store, "n2");
        Assert.Equal("n2", File.ReadAllText(Path.Combine(DataDir(rig), "restart_ok")).Trim()); // the 5.5.2 relay waits there
    }

    [Fact]
    public async Task ARestartOkWrittenInTheDataFolderDoesNotCountAsTheNewRelayComingUp()
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(Path.Combine(DataDir(rig), "restart_ok"), "n1"); // a mod that guessed the nonce

        Assert.False(await UpdateRestart.WaitOkAsync(rig.Store, "n1", TimeSpan.FromMilliseconds(400)));
    }

    [Fact]
    public void TheCounterOfTheDataFolderIsTakenOverOnlyWhenItNamesTheInstalledMod()
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(DataInstalled(rig), "{\"seq\":9000000000000,\"version\":\"9.9.9\",\"id\":\"\"}"); // a mod, before the first start

        rig.Store.Seed("1.0.0"); // the mod that is installed

        Assert.False(rig.Store.Seeded);
        rig.Store.Seed(null); // the game folder is not known: nothing is taken over either
        Assert.False(rig.Store.Seeded);
    }

    [Fact]
    public async Task WithoutACounterOfItsOwnTheRelayInstallsNothingInsteadOfTrustingTheDataFolder()
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(DataInstalled(rig), "{\"seq\":9000000000000,\"version\":\"9.9.9\",\"id\":\"\"}");
        var staged = rig.StageNew();

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("counter", outcome.Why);
        rig.AssertOldState();
    }

    [Fact]
    public async Task WhenTheOwnCounterCannotBeWrittenNothingIsInstalled()
    {
        using var rig = Rig();
        Directory.CreateDirectory(Path.Combine(OwnDir(rig), "installed.json")); // not a file: the write fails

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        rig.AssertOldState();
    }

    [Fact]
    public async Task WhenTheJournalCannotBeWrittenNothingIsInstalled()
    {
        using var rig = Rig();
        Directory.CreateDirectory(Path.Combine(OwnDir(rig), "install.json")); // not a file: every write of the journal fails

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("journal", outcome.Why);
        Assert.Equal(0, rig.Momi.Runs);
        Assert.Equal(0, rig.Swap.Calls);
        rig.AssertOldState();
    }

    [Fact]
    public async Task AJournalThatStopsBeingWritableMidInstallTurnsTheInstallBack()
    {
        using var rig = Rig();
        var journal = Path.Combine(OwnDir(rig), "install.json");
        rig.Momi.OnRun = _ => // MOMI is under way (mod swapped): from here every journal write fails
        {
            File.Delete(journal);
            if (!Directory.Exists(journal))
                Directory.CreateDirectory(journal);
        };

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Failed, outcome.Result);
        Assert.Contains("journal", outcome.Why);
        Assert.Equal("old-relay", rig.Exe); // the relay exe was not replaced without a journal that could undo it
        Assert.Equal(rig.OldTree, rig.ModTree());
        Assert.NotEqual(2, rig.Store.InstalledSeq);
    }

    [Fact]
    public async Task ARealCounterOfTheInstalledModIsTakenOverAndThenNoLongerBelievedInTheDataFolder()
    {
        using var rig = Rig();
        Directory.CreateDirectory(DataDir(rig));
        File.WriteAllText(DataInstalled(rig), "{\"seq\":1,\"version\":\"1.0.0\",\"id\":\"\"}"); // Setup, or the 5.5.2 relay
        await rig.NewInstaller().RecoverAsync(default);
        Assert.True(rig.Store.Seeded);
        File.WriteAllText(DataInstalled(rig), "{\"seq\":4000000000,\"version\":\"9.9.9\",\"id\":\"\"}");

        var outcome = await rig.NewInstaller().InstallAsync(rig.StageNew(), default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
    }
}
