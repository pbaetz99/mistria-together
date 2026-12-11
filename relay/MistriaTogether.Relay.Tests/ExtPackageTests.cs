using System.IO.Compression;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>The extension package that rides in the update bundle as mods/Multiplayer/_pkg/MistriaTogetherExt.zip (spike S1: MOMI reads a folder there, not a zip).</summary>
public sealed class ExtPackageTests : IDisposable
{
    readonly InstallRig _rig = new();
    string ExtDir => Path.Combine(_rig.GameDir, "mods", "MistriaTogetherExt");
    string Zip => Path.Combine(_rig.ModDir, "_pkg", "MistriaTogetherExt.zip");
    string BackupDir => Path.Combine(_rig.GameDir, "momi-mp-backup");

    ExtPackage Pkg(IFileSwap? swap = null) => new(_rig.Store, _rig.FindGame, _rig.Game, _rig.Momi, swap ?? _rig.Swap, _rig.Log.Add);

    static Dictionary<string, string> Files(string kennung, int salt) => new()
    {
        ["manifest.json"] = "{\"name\":\"MistriaTogetherExt\",\"version\":\"5.5.5\"}",
        ["fiddle/mt_ext/paket.toml"] = $"format = 1\nname = \"{kennung}\"\nhome = \"zz_mt_dorf\"\n",
        ["fiddle/mt_ext/story.toml"] = "salt = " + salt,
        ["mist_scripts/a.mist"] = "x " + salt,
    };

    /// <summary>The package as the bundle carries it. Returns the tree hash the installed folder must show.</summary>
    string PutZip(string kennung = "slice1", int salt = 1, Action<ZipArchive>? extra = null)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Zip)!);
        File.Delete(Zip);
        using (var zip = ZipFile.Open(Zip, ZipArchiveMode.Create))
        {
            foreach (var (path, text) in Files(kennung, salt))
                using (var w = new StreamWriter(zip.CreateEntry(path).Open()))
                    w.Write(text);
            extra?.Invoke(zip);
        }
        return TreeOf(Files(kennung, salt));
    }

    static string TreeOf(Dictionary<string, string> files) =>
        UpdateBundle.ModTree(files.Select(f => (f.Key, Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(f.Value))))));

    string PutInstalled(string kennung = "slice1", int salt = 0)
    {
        foreach (var (path, text) in Files(kennung, salt))
        {
            var target = Path.Combine(ExtDir, path.Replace('/', Path.DirectorySeparatorChar));
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            File.WriteAllText(target, text);
        }
        return UpdateBundle.ModTreeOfFolder(ExtDir);
    }

    /// <summary>What the relay learnt from the last install: MOMI as the signed bundle pinned it.</summary>
    void PutPin(string step = "done") => _rig.Store.WriteJson(_rig.Store.JournalFile, new JsonObject
    {
        ["step"] = step,
        ["momi"] = new JsonObject { ["version"] = _rig.F.Momi.Version, ["file"] = _rig.F.Momi.File, ["url"] = _rig.F.Momi.Url, ["sha256"] = _rig.F.Momi.Sha256 },
    });

    /// <summary>MOMI fails the build of the new package (odd runs) and builds the restored state fine (even runs).</summary>
    void MomiFailsTheBuildOnly() => _rig.Momi.OnRun = _ => _rig.Momi.RunResult = _rig.Momi.Runs % 2 == 1 ? "MOMI skipped the mod" : null;

    string? ExtJournalStep() => _rig.Store.ReadJson(_rig.Store.ExtJournalFile)?["step"]?.GetValue<string>();

    IEnumerable<string> Leftovers() =>
        Directory.EnumerateFileSystemEntries(Path.Combine(_rig.GameDir, "mods")).Select(Path.GetFileName).Where(n => n!.StartsWith('.'))
            .Concat(Directory.Exists(BackupDir) ? Directory.EnumerateFileSystemEntries(BackupDir).Select(Path.GetFileName) : [])!;

    [Fact]
    public async Task WithoutAPackageInTheModNothingHappens()
    {
        PutPin();
        Assert.Equal(ExtResult.Nothing, await Pkg().SyncAsync(default));
        Assert.Equal(0, _rig.Momi.Runs);
        Assert.False(Directory.Exists(ExtDir));
    }

    [Fact]
    public async Task SetupNoExtLeavesAMarkAndThenTheBundleBringsNoPackageIn()
    {
        PutZip();
        PutPin();
        File.WriteAllText(_rig.Store.NoExtFile, "no-ext");

        Assert.Equal(ExtResult.Nothing, await Pkg().SyncAsync(default));

        Assert.False(Directory.Exists(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
    }

    [Fact]
    public async Task APackageThatIsNotInstalledYetIsInstalledAndMomiRuns()
    {
        var tree = PutZip();
        PutPin();

        Assert.Equal(ExtResult.Installed, await Pkg().SyncAsync(default));

        Assert.Equal(tree, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(1, _rig.Momi.Runs);
        Assert.Equal(_rig.F.Momi, _rig.Momi.RanWith);
        Assert.Equal("done", ExtJournalStep());
        Assert.Empty(Leftovers());
        Assert.True(File.Exists(Zip)); // the zip stays in the mod: the mod's tree hash must keep matching the bundle's
    }

    [Fact]
    public async Task AnInstalledPackageThatIsTheSameIsLeftAlone()
    {
        PutZip(salt: 3);
        PutInstalled(salt: 3);
        PutPin();

        Assert.Equal(ExtResult.Same, await Pkg().SyncAsync(default));
        Assert.Equal(0, _rig.Momi.Runs);
    }

    [Fact]
    public async Task AnOlderPackageOfTheSameNameIsReplacedAndItsBackupGoes()
    {
        var tree = PutZip(salt: 2);
        PutInstalled(salt: 1);
        PutPin();

        Assert.Equal(ExtResult.Installed, await Pkg().SyncAsync(default));

        Assert.Equal(tree, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(1, _rig.Momi.Runs);
        Assert.Empty(Leftovers());
    }

    [Fact]
    public async Task APackageWithAnotherNameIsNotOursAndIsNotTouched()
    {
        PutZip("slice1");
        var theirs = PutInstalled("meine_welt", salt: 9);
        PutPin();

        Assert.Equal(ExtResult.Foreign, await Pkg().SyncAsync(default));

        Assert.Equal(theirs, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
        Assert.Contains(_rig.Log, l => l.Contains("not ours", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public async Task APackageTheBaukastenBuiltIsNotOursEvenWithTheSameName()
    {
        PutZip("slice1"); // the Baukasten's default name is the shipped one's
        var theirs = PutInstalled("slice1", salt: 9);
        File.WriteAllText(Path.Combine(ExtDir, "BAUKASTEN.txt"), "Erweiterung slice1, Fassung 3");
        theirs = UpdateBundle.ModTreeOfFolder(ExtDir);
        PutPin();

        Assert.Equal(ExtResult.Foreign, await Pkg().SyncAsync(default));

        Assert.Equal(theirs, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
    }

    [Fact]
    public async Task TheRealShippedPackageIsAcceptedAsItIs()
    {
        var root = AppContext.BaseDirectory;
        while (root is not null && !File.Exists(Path.Combine(root, "mod-ext", "manifest.json")))
            root = Path.GetDirectoryName(root);
        Assert.NotNull(root);
        Directory.CreateDirectory(Path.GetDirectoryName(Zip)!);
        ZipFile.CreateFromDirectory(Path.Combine(root!, "mod-ext"), Zip);
        PutPin();

        Assert.Equal(ExtResult.Installed, await Pkg().SyncAsync(default));
        Assert.Equal(UpdateBundle.ModTreeOfFolder(Path.Combine(root!, "mod-ext")), UpdateBundle.ModTreeOfFolder(ExtDir));
    }

    [Theory]
    [InlineData("MOMI download failed: no route", ExtResult.NoNetwork)]
    [InlineData("MOMI download does not match its checksum; not run", ExtResult.Failed)]
    public async Task ADownloadThatIsNoNetworkWaitsAnyOtherProblemIsAFailedTry(string problem, ExtResult expected)
    {
        PutZip();
        PutPin();
        _rig.Momi.Ready = false;
        _rig.Momi.DownloadResult = problem;

        Assert.Equal(expected, await Pkg().SyncAsync(default));
        Assert.False(Directory.Exists(ExtDir));
    }

    [Fact]
    public async Task AFolderWithoutHeaderIsNotOursEither()
    {
        PutZip();
        Directory.CreateDirectory(ExtDir);
        File.WriteAllText(Path.Combine(ExtDir, "manifest.json"), "{\"name\":\"MistriaTogetherExt\"}");
        PutPin();

        Assert.Equal(ExtResult.Foreign, await Pkg().SyncAsync(default));
        Assert.Equal(0, _rig.Momi.Runs);
    }

    [Fact]
    public async Task APackageBuiltWithTheDefaultNameIsLeftAlone()
    {
        PutZip();
        PutInstalled();
        File.WriteAllText(Path.Combine(ExtDir, "BAUKASTEN.txt"), "Baukasten");
        var theirs = UpdateBundle.ModTreeOfFolder(ExtDir);
        PutPin();

        Assert.Equal(ExtResult.Foreign, await Pkg().SyncAsync(default));
        Assert.Equal(theirs, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
    }

    [Fact]
    public async Task TheShippedExtensionCanBeInstalled()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null && !Directory.Exists(Path.Combine(dir.FullName, "mod-ext")))
            dir = dir.Parent;
        Assert.NotNull(dir);
        var source = Path.Combine(dir.FullName, "mod-ext");
        Directory.CreateDirectory(Path.GetDirectoryName(Zip)!);
        ZipFile.CreateFromDirectory(source, Zip);
        PutPin();

        Assert.Equal(ExtResult.Installed, await Pkg().SyncAsync(default));
        Assert.Equal(UpdateBundle.ModTreeOfFolder(source), UpdateBundle.ModTreeOfFolder(ExtDir));
    }

    [Fact]
    public async Task NothingIsDoneWhileTheGameRuns()
    {
        PutZip();
        PutPin();
        _rig.Game.Value = true;

        Assert.Equal(ExtResult.Deferred, await Pkg().SyncAsync(default));

        Assert.False(Directory.Exists(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
        Assert.Null(ExtJournalStep());
    }

    [Fact]
    public async Task WithoutAPinnedMomiNothingIsInstalled()
    {
        PutZip();

        Assert.Equal(ExtResult.NoPin, await Pkg().SyncAsync(default));

        Assert.False(Directory.Exists(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
    }

    [Fact]
    public async Task AMomiPinFromAnUnfinishedInstallIsNotBelieved()
    {
        PutZip();
        PutPin("momi_running");
        Assert.Equal(ExtResult.NoPin, await Pkg().SyncAsync(default));
    }

    [Fact]
    public async Task MomiFailsTheOldPackageComesBackAndMomiRunsForIt()
    {
        PutZip(salt: 2);
        var old = PutInstalled(salt: 1);
        PutPin();
        _rig.OldTree = _rig.ModTree();
        MomiFailsTheBuildOnly();

        Assert.Equal(ExtResult.Failed, await Pkg().SyncAsync(default));

        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(2, _rig.Momi.Runs); // the build, and the build for the restored state
        Assert.Equal("rolled_back", ExtJournalStep());
        Assert.Empty(Leftovers());
        Assert.Equal(_rig.OldTree, _rig.ModTree()); // the Multiplayer mod itself was never touched
    }

    [Fact]
    public async Task MomiFailsWithNoPackageBeforeThereIsNoneAfterwards()
    {
        PutZip();
        PutPin();
        _rig.OldTree = _rig.ModTree();
        MomiFailsTheBuildOnly();

        Assert.Equal(ExtResult.Failed, await Pkg().SyncAsync(default));

        Assert.False(Directory.Exists(ExtDir));
        Assert.Equal(2, _rig.Momi.Runs);
        Assert.Empty(Leftovers());
    }

    [Fact]
    public async Task AGameThatStartsDuringTheSwapPutsTheOldStateBackWithoutMomi()
    {
        PutZip(salt: 2);
        var old = PutInstalled(salt: 1);
        PutPin();
        var calls = 0;
        _rig.Game.Value = false;
        var probe = new FakeProbe(() => ++calls > 2); // free for the first looks, then "the game started"
        var pkg = new ExtPackage(_rig.Store, _rig.FindGame, probe, _rig.Momi, _rig.Swap, _rig.Log.Add);

        Assert.Equal(ExtResult.Deferred, await pkg.SyncAsync(default));

        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
        Assert.Empty(Leftovers());
    }

    [Fact]
    public async Task AfterThreeFailuresItGivesUp()
    {
        PutZip();
        PutPin();
        MomiFailsTheBuildOnly();
        for (var i = 0; i < RelayLimits.MaxUpdateAttempts; i++)
            Assert.Equal(ExtResult.Failed, await Pkg().SyncAsync(default));
        var runs = _rig.Momi.Runs;

        Assert.Equal(ExtResult.GaveUp, await Pkg().SyncAsync(default));
        Assert.Equal(runs, _rig.Momi.Runs);
    }

    [Fact]
    public async Task AUndoThatCannotRunMomiYetStaysOpenAndIsRetriedAtTheNextLook()
    {
        PutZip(salt: 2);
        var old = PutInstalled(salt: 1);
        PutPin();
        _rig.Momi.RunResult = "MOMI skipped the mod"; // the build fails, and so does the one for the old state
        Assert.Equal(ExtResult.Deferred, await Pkg().SyncAsync(default)); // not settled: the next look finishes it
        Assert.Equal("momi", ExtJournalStep());
        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));

        _rig.Momi.RunResult = null;
        Assert.Equal(ExtResult.Nothing, await Pkg().SyncAsync(default));

        Assert.Equal("rolled_back", ExtJournalStep());
        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));
    }

    [Theory]
    [InlineData("../evil.txt")]
    [InlineData("fiddle\\x.toml")]
    [InlineData("gml/run.exe")]
    [InlineData("gml/run.GML")]
    [InlineData("a/CON.txt")]
    public async Task APackageWithAnEntryThatIsNotPlainDataIsRefusedBeforeAnythingIsWritten(string entry)
    {
        PutZip(extra: z => { using var w = new StreamWriter(z.CreateEntry(entry).Open()); w.Write("x"); });
        PutPin();

        Assert.Equal(ExtResult.Invalid, await Pkg().SyncAsync(default));

        Assert.False(Directory.Exists(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs);
        Assert.False(File.Exists(Path.Combine(_rig.GameDir, "evil.txt")));
        Assert.Empty(Leftovers());
    }

    [Fact]
    public async Task APackageWithoutManifestOrHeaderIsRefused()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Zip)!);
        using (var zip = ZipFile.Open(Zip, ZipArchiveMode.Create))
            using (var w = new StreamWriter(zip.CreateEntry("fiddle/x.toml").Open()))
                w.Write("x");
        PutPin();

        Assert.Equal(ExtResult.Invalid, await Pkg().SyncAsync(default));
        Assert.False(Directory.Exists(ExtDir));
    }

    [Fact]
    public async Task ACrashBetweenTheTwoRenamesIsUndoneAtTheNextStart()
    {
        PutZip(salt: 2);
        var old = PutInstalled(salt: 1);
        PutPin();
        await Assert.ThrowsAsync<InvalidOperationException>(() => Pkg(new FlakySwap { CrashOnCall = 2 }).SyncAsync(default));
        Assert.False(Directory.Exists(ExtDir)); // the old one sits in the backup
        Assert.Equal("swapping", ExtJournalStep());

        await Pkg(new FlakySwap()).RecoverAsync(default);

        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(0, _rig.Momi.Runs); // MOMI had not run yet
        Assert.Equal("rolled_back", ExtJournalStep());
        Assert.Empty(Leftovers());
    }

    [Fact]
    public async Task ACrashWhileMomiRunsIsUndoneAndMomiRunsForTheOldPackage()
    {
        PutZip(salt: 2);
        var old = PutInstalled(salt: 1);
        PutPin();
        _rig.Momi.OnRun = _ => throw new InvalidOperationException("simulated: the process died here");
        await Assert.ThrowsAsync<InvalidOperationException>(() => Pkg().SyncAsync(default));
        Assert.Equal("momi", ExtJournalStep());
        _rig.Momi.OnRun = null;

        await Pkg().RecoverAsync(default);

        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));
        Assert.Equal(2, _rig.Momi.Runs);
        Assert.Equal("rolled_back", ExtJournalStep());
        Assert.Empty(Leftovers());
    }

    [Fact]
    public async Task ACrashWithNoPackageBeforeRemovesOnlyWhatWeInstalled()
    {
        PutZip();
        PutPin();
        _rig.Momi.OnRun = _ => throw new InvalidOperationException("simulated");
        await Assert.ThrowsAsync<InvalidOperationException>(() => Pkg().SyncAsync(default));
        _rig.Momi.OnRun = null;

        await Pkg().RecoverAsync(default);

        Assert.False(Directory.Exists(ExtDir));
        Assert.Equal(2, _rig.Momi.Runs);
    }

    [Fact]
    public async Task WaitingForTheGameOrForMomiNeverUsesUpTheTriesOfTheUndo()
    {
        PutZip(salt: 2);
        var old = PutInstalled(salt: 1);
        PutPin();
        _rig.Momi.OnRun = _ => throw new InvalidOperationException("simulated: the process died here");
        await Assert.ThrowsAsync<InvalidOperationException>(() => Pkg().SyncAsync(default));
        _rig.Momi.OnRun = null;
        File.Delete(_rig.Store.JournalFile); // no MOMI named: nothing can run yet
        for (var i = 0; i < 10; i++)
            Assert.Equal(ExtResult.Deferred, await Pkg().SyncAsync(default));
        Assert.Equal(1, _rig.Momi.Runs);

        PutPin();
        Assert.Equal(ExtResult.Nothing, await Pkg().SyncAsync(default));

        Assert.Equal(2, _rig.Momi.Runs);
        Assert.Equal("rolled_back", ExtJournalStep());
        Assert.Equal(old, UpdateBundle.ModTreeOfFolder(ExtDir));
    }

    [Fact]
    public async Task AStaleBackupDoesNotBringBackAPackageThatWasNotThereBefore()
    {
        PutZip();
        PutPin();
        Directory.CreateDirectory(Path.Combine(BackupDir, "MistriaTogetherExt.bak"));
        File.WriteAllText(Path.Combine(BackupDir, "MistriaTogetherExt.bak", "manifest.json"), "{}");
        _rig.Momi.OnRun = _ => throw new InvalidOperationException("simulated");
        await Assert.ThrowsAsync<InvalidOperationException>(() => Pkg().SyncAsync(default));
        _rig.Momi.OnRun = null;

        await Pkg().RecoverAsync(default);

        Assert.False(Directory.Exists(ExtDir));
    }

    [Fact]
    public async Task RecoveryLeavesAFolderAloneThatIsNotWhatTheJournalInstalled()
    {
        PutZip();
        PutPin();
        _rig.Momi.OnRun = _ => throw new InvalidOperationException("simulated");
        await Assert.ThrowsAsync<InvalidOperationException>(() => Pkg().SyncAsync(default));
        _rig.Momi.OnRun = null;
        File.WriteAllText(Path.Combine(ExtDir, "note.txt"), "she edited it meanwhile");
        var edited = UpdateBundle.ModTreeOfFolder(ExtDir);

        await Pkg().RecoverAsync(default);

        Assert.Equal(edited, UpdateBundle.ModTreeOfFolder(ExtDir));
    }

    [Fact]
    public async Task TheServiceSyncsOncePerStartAfterTheGameWasClosedLongEnough()
    {
        PutZip();
        PutPin();
        var clock = new FakeClock();
        var service = new UpdateService(_rig.Store, _rig.NewInstaller(), _rig.Game, clock.Read, _ => { }, Pkg());

        Assert.Null(await service.TickAsync(default));
        clock.Advance(TimeSpan.FromSeconds(31));
        Assert.Null(await service.TickAsync(default)); // the install finds nothing staged; the package is synced
        Assert.Equal(1, _rig.Momi.Runs);
        Assert.True(Directory.Exists(ExtDir));

        clock.Advance(TimeSpan.FromSeconds(31));
        Assert.Null(await service.TickAsync(default));
        Assert.Equal(1, _rig.Momi.Runs);
    }

    [Fact]
    public async Task AStagedUpdateGoesBeforeThePackage()
    {
        PutZip();
        PutPin();
        _rig.OldTree = _rig.ModTree();
        _rig.StageNew();
        var clock = new FakeClock();
        var service = new UpdateService(_rig.Store, _rig.NewInstaller(), _rig.Game, clock.Read, _ => { }, Pkg());
        await service.TickAsync(default);
        clock.Advance(TimeSpan.FromSeconds(31));

        var outcome = await service.TickAsync(default);

        Assert.Equal(InstallResult.Installed, outcome!.Result);
        Assert.False(Directory.Exists(ExtDir)); // after the restart, by the new relay
    }

    public void Dispose() => _rig.Dispose();
}
