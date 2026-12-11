using System.Security.Cryptography;
using System.Text;
using MistriaTogether.Relay.Configuration;
using MistriaTogether.Relay.Legacy;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

/// <summary>Autostart links in memory. ReadBackLies: Retarget "works" but the link keeps its target (a COM save that did not stick).</summary>
sealed class FakeAutostart : IAutostart
{
    public readonly List<StartupLink> Items = [];
    public readonly List<string> Run = [];
    public bool ThrowOnRetarget, ReadBackLies;
    public int Retargets;

    public IReadOnlyList<StartupLink> Links() => [.. Items];
    public IReadOnlyList<string> RunCommands() => [.. Run];

    public void Retarget(string link, string target)
    {
        Retargets++;
        if (ThrowOnRetarget)
            throw new IOException("simulated: link is locked");
        if (ReadBackLies)
            return;
        var i = Items.FindIndex(l => l.Path == link);
        Items[i] = Items[i] with { Target = target };
    }
}

public sealed class RelayExeNamesTests
{
    [Theory]
    [InlineData(LegacyNames.RelayExe, true)]
    [InlineData(LegacyNames.WindowedExe, true)]
    [InlineData("mt-relay.exe", true)]
    [InlineData("MT-RELAY-mit-Fenster.EXE", true)]
    [InlineData("mt-relay", true)] // the Linux binary
    [InlineData("dotnet.exe", false)]
    [InlineData("mt-relay-old.exe", false)]
    public void BothFamiliesAreRelayExesAndNothingElseIs(string name, bool ok)
    {
        Assert.Equal(ok, RelayExeNames.Of(Path.Combine("x", name)) is not null);
        Assert.Equal(ok, UpdateInstaller.IsRelayExe(Path.Combine("x", name)));
    }

    [Fact]
    public void TheFamilyComesFromTheFileName()
    {
        Assert.Equal(RelayExeNames.Old, RelayExeNames.Of(Path.Combine("a", LegacyNames.WindowedExe)));
        Assert.Equal(RelayExeNames.New, RelayExeNames.Of(Path.Combine("a", "mt-relay.exe")));
        Assert.Equal(RelayExeNames.New, RelayExeNames.Of(Path.Combine("a", "mt-relay")));
    }
}

public sealed class LegacyBundleNamesTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    static BundleManifest Manifest(params string[] relayKeys) =>
        new(1, "1.0.0", "2026-12-08T00:00:00Z", "abc", false, new string('a', 64), false,
            [new BundleFile("mod/manifest.json", 1, new string('b', 64)), .. relayKeys.Select(k => new BundleFile(k, 1, new string('c', 64)))],
            new BundleMomi("1.0", "MOMI.exe", "https://github.com/example/momi/releases/download/1.0/MOMI.exe", new string('a', 64)));

    [Fact]
    public void ABundleWithNewKeysVerifiesAndCarriesThem()
    {
        var path = _f.Pack(_f.MakeMod("m", "1.0.0"), _f.MakeExe("r.exe"), 1, "1.0.0", windowed: _f.MakeExe("w.exe"), newNames: true);

        Assert.Null(UpdateBundle.VerifyFile(path, _f.PublicKey, out var header));
        Assert.Contains(header!.Manifest.Files, f => f.Path == UpdateBundle.NewRelayExe);
        Assert.Contains(header.Manifest.Files, f => f.Path == UpdateBundle.NewWindowedExe);
        Assert.DoesNotContain(header.Manifest.Files, f => f.Path == UpdateBundle.RelayExe);
    }

    [Fact]
    public void OneNameFamilyPerBundleAndTheMainExeIsRequired()
    {
        Assert.Null(UpdateBundle.CheckManifest(Manifest(UpdateBundle.RelayExe, UpdateBundle.WindowedExe)));
        Assert.Null(UpdateBundle.CheckManifest(Manifest(UpdateBundle.NewRelayExe)));
        Assert.Contains("not both", UpdateBundle.CheckManifest(Manifest(UpdateBundle.RelayExe, UpdateBundle.NewRelayExe)));
        Assert.Contains("not both", UpdateBundle.CheckManifest(Manifest(UpdateBundle.RelayExe, UpdateBundle.NewWindowedExe)));
        Assert.Contains("relay exe is missing", UpdateBundle.CheckManifest(Manifest(UpdateBundle.NewWindowedExe)));
        Assert.Contains("relay exe is missing", UpdateBundle.CheckManifest(Manifest()));
    }
}

public sealed class LegacyInstallFamilyTests
{
    static InstallRig Rig(RelayExeNames family)
    {
        var rig = new InstallRig("1.0.0", family);
        rig.OldTree = rig.ModTree();
        return rig;
    }

    [Theory]
    [InlineData(false, false)]
    [InlineData(false, true)]
    [InlineData(true, false)]
    [InlineData(true, true)]
    public async Task EveryExeFamilyInstallsEveryBundleFamily(bool runsAsNew, bool bundleHasNewKeys)
    {
        using var rig = Rig(runsAsNew ? RelayExeNames.New : RelayExeNames.Old);
        File.WriteAllText(rig.WindowedPath, "old-windowed");
        var staged = rig.StageNew(newNames: bundleHasNewKeys, windowed: rig.F.MakeExe("w.exe", "new-windowed"));

        var outcome = await rig.NewInstaller().InstallAsync(staged, default);

        Assert.Equal(InstallResult.Installed, outcome.Result);
        Assert.Equal("new-relay-2", rig.Exe);
        Assert.Equal("old-relay", File.ReadAllText(rig.ExePath + ".old"));
        Assert.Equal("new-windowed", File.ReadAllText(rig.WindowedPath));
        Assert.Equal("old-windowed", File.ReadAllText(rig.WindowedPath + ".old"));
        Assert.Empty(rig.Leftovers());
        // the other family's files are never created
        var other = (runsAsNew ? RelayExeNames.Old : RelayExeNames.New).In(rig.RelayDir);
        Assert.False(File.Exists(other.Main) || File.Exists(other.Windowed));
    }

    [Fact]
    public async Task ACrashUnderAnOldNamedExeIsUndoneByAnInstallerThatRunsUnderTheNewName()
    {
        using var rig = Rig(RelayExeNames.Old);
        var staged = rig.StageNew();
        rig.Swap = new FlakySwap { CrashOnCall = 4 }; // the new exe is not in place yet
        await Assert.ThrowsAsync<InvalidOperationException>(() => rig.NewInstaller().InstallAsync(staged, default));

        var newExe = RelayExeNames.New.In(rig.RelayDir).Main;
        var later = new UpdateInstaller(rig.Store, rig.F.PublicKey, rig.FindGame, newExe, rig.Game, rig.Momi, new FlakySwap(), rig.Free, rig.Log.Add);
        await later.RecoverAsync(default);

        rig.AssertOldState();
        Assert.False(File.Exists(newExe));
    }

    [Fact]
    public async Task ABadRestartRollsTheExeBackInItsOwnFamily()
    {
        using var rig = Rig(RelayExeNames.New);
        var staged = rig.StageNew(newNames: true);
        var installer = rig.NewInstaller();
        await installer.InstallAsync(staged, default);

        await installer.RollBackAfterBadRestartAsync("test", default);

        Assert.Equal("old-relay", rig.Exe);
        Assert.Equal("new-relay-2", File.ReadAllText(rig.ExePath + ".bad")); // the failed exe is kept for study, next to its own name
        Assert.Equal(rig.OldTree, rig.ModTree());
        var other = RelayExeNames.Old.In(rig.RelayDir);
        Assert.False(File.Exists(other.Main) || File.Exists(other.Main + ".bad"));
    }
}

public sealed class LegacyRestartFlagTests
{
    [Fact]
    public void TheRenamedNonceIsReadSeparatelyFromTheRestartedOne()
    {
        string[] args = ["--dir", "x", "--renamed", "abc"];
        Assert.Equal("abc", UpdateRestart.RenamedNonceOf(args));
        Assert.Null(UpdateRestart.NonceOf(args));
        Assert.Null(UpdateRestart.RenamedNonceOf(["--restarted", "abc"]));
        Assert.Null(UpdateRestart.RenamedNonceOf(["--renamed"]));
    }

    [Fact]
    public void TheCommandLineKeepsOneHandoffFlagOnly()
    {
        Assert.Equal("--dir x --renamed n2", UpdateRestart.CommandLine(["--dir", "x", "--restarted", "n1", "--renamed", "n0"], "n2", UpdateRestart.RenamedFlag));
        Assert.Equal("--dir x --restarted n2", UpdateRestart.CommandLine(["--dir", "x", "--renamed", "n0"], "n2"));
    }

    [Fact]
    public void TheNewRelayIsStartedWithoutTheShell()
    {
        // The shell shows an error dialog for an exe that cannot start (Windows, W7b) and the old relay hangs on it for ever; without it Start throws.
        var info = UpdateRestart.StartInfo("/x/mt-relay", ["--dir", "x"], "n1");
        Assert.False(info.UseShellExecute);
        Assert.Equal("--dir x --restarted n1", info.Arguments);
    }

    [Fact]
    public void AFileThatCannotBeStartedThrowsInsteadOfOpeningADialog()
    {
        using var dir = new UpdateFixture();
        var broken = Path.Combine(dir.Dir("relay"), "mt-relay-broken");
        File.WriteAllText(broken, "this is not a program");
        Assert.Throws<System.ComponentModel.Win32Exception>(() => UpdateRestart.Start(broken, [], "n1"));
    }
}

public sealed class LegacyInstanceLockTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    // The same hash as InstanceLock builds, to play a 4.x relay that holds only its own name.
    static string OldName(string dir)
    {
        var path = Path.GetFullPath(dir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (OperatingSystem.IsWindows())
            path = path.ToUpperInvariant();
        return LegacyNames.MutexPrefix + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(path)))[..16];
    }

    [Fact]
    public void ARelayThatHoldsOnlyTheOldNameKeepsTheNewOneOut()
    {
        var dir = _f.Dir("mp");
        var held = new ManualResetEventSlim();
        var release = new ManualResetEventSlim();
        var holder = new Thread(() =>
        {
            using var mutex = new Mutex(false, OldName(dir));
            mutex.WaitOne();
            held.Set();
            release.Wait();
            mutex.ReleaseMutex();
        });
        holder.Start();
        held.Wait();

        Assert.Null(InstanceLock.Acquire(dir, TimeSpan.FromMilliseconds(200)));

        release.Set();
        holder.Join();
        using var after = InstanceLock.Acquire(dir, TimeSpan.FromSeconds(2));
        Assert.NotNull(after);
    }

    [Fact]
    public async Task DisposeLetsGoOfBothNames()
    {
        var dir = _f.Dir("mp");
        var first = InstanceLock.Acquire(dir, TimeSpan.FromMilliseconds(100));
        Assert.NotNull(first);
        first!.Dispose();

        var oldHeldElsewhere = await Task.Run(() =>
        {
            using var mutex = new Mutex(false, OldName(dir));
            var got = mutex.WaitOne(TimeSpan.FromSeconds(2));
            if (got)
                mutex.ReleaseMutex();
            return got;
        });

        Assert.True(oldHeldElsewhere);
        using var again = InstanceLock.Acquire(dir, TimeSpan.FromSeconds(2));
        Assert.NotNull(again);
    }
}

public sealed class LegacyModDataTests : IDisposable
{
    readonly UpdateFixture _f = new();
    readonly string _root, _oldDir, _newDir;
    static readonly DateTime T0 = new(2026, 12, 8, 10, 0, 0, DateTimeKind.Utc);

    public LegacyModDataTests()
    {
        _root = _f.Dir("data");
        _oldDir = Path.Combine(_root, "mod_data", LegacyNames.ModDataFolder);
        _newDir = Path.Combine(_root, "mod_data", LegacyModData.NewFolder);
    }

    public void Dispose() => _f.Dispose();

    string Put(string dir, string rel, string text, DateTime? at = null)
    {
        var path = Path.Combine(dir, rel);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, text);
        File.SetLastWriteTimeUtc(path, at ?? T0);
        return path;
    }

    [Fact]
    public void WithoutAnOldFolderNothingHappens()
    {
        var result = LegacyModData.Run(_root);

        Assert.False(result.OldFolder);
        Assert.False(Directory.Exists(_newDir));
    }

    [Fact]
    public void MissingFilesAreCopiedTheConfigGetsTheNewNameAndLogsAreSkipped()
    {
        Put(_oldDir, "slot1/state.json", "state");
        Put(_oldDir, LegacyNames.ModDataFolder + ".json", "cfg");
        Put(_oldDir, LegacyNames.ModDataFolder + ".json.bak", "cfg-bak");
        Put(_oldDir, "logs/relay.log", "log");
        Put(_oldDir, "slot1/half.tmp", "half");

        var result = LegacyModData.Run(_root);

        Assert.Equal(new LegacyCopyResult(true, 3, 0, 0), result);
        Assert.Equal("state", File.ReadAllText(Path.Combine(_newDir, "slot1", "state.json")));
        Assert.Equal("cfg", File.ReadAllText(Path.Combine(_newDir, LegacyModData.NewFolder + ".json")));
        Assert.Equal("cfg-bak", File.ReadAllText(Path.Combine(_newDir, LegacyModData.NewFolder + ".json.bak")));
        Assert.False(Directory.Exists(Path.Combine(_newDir, "logs")));
        Assert.False(File.Exists(Path.Combine(_newDir, "slot1", "half.tmp")));
        Assert.Equal(T0, File.GetLastWriteTimeUtc(Path.Combine(_newDir, "slot1", "state.json")));
    }

    [Fact]
    public void ANewerOldFileIsPulledAndThePreviousOneStaysAsPre()
    {
        Put(_oldDir, "a.json", "played-on-4x", T0.AddMinutes(5));
        var target = Put(_newDir, "a.json", "from-5x", T0);

        var result = LegacyModData.Run(_root, () => T0.AddHours(1));

        Assert.Equal(1, result.Pulled);
        Assert.Equal("played-on-4x", File.ReadAllText(target));
        Assert.Equal("from-5x", File.ReadAllText(target + ".pre-20261208-110000"));
    }

    [Fact]
    public void AGameThatRewroteTheCopyBeforeTheNextRoundDoesNotHideAChangeMadeOn4x()
    {
        var oldFile = Put(_oldDir, "a.json", "v1", T0);
        LegacyModData.Run(_root); // the first round: copy, and the content both sides share is remembered
        var target = Path.Combine(_newDir, "a.json");
        Put(_oldDir, "a.json", "played-on-4x", T0.AddMinutes(10)); // 4.x is played again
        File.WriteAllText(target, "v1"); // 5.x starts first and rewrites the same content: now the newer file
        File.SetLastWriteTimeUtc(target, T0.AddMinutes(20));

        var result = LegacyModData.Run(_root, () => T0.AddHours(1));

        Assert.Equal(1, result.Pulled);
        Assert.Equal("played-on-4x", File.ReadAllText(target));
        Assert.Equal("v1", File.ReadAllText(target + ".pre-20261208-110000"));
        Assert.Equal("played-on-4x", File.ReadAllText(oldFile));
    }

    [Fact]
    public void AChangeMadeOn5xStaysWhenTheOldFileIsOlderOrDiffersTooButHasNoNewerAge()
    {
        Put(_oldDir, "a.json", "v1", T0);
        Put(_oldDir, "b.json", "v1", T0);
        LegacyModData.Run(_root);
        var a = Path.Combine(_newDir, "a.json");
        var b = Path.Combine(_newDir, "b.json");
        File.WriteAllText(a, "chosen-on-5x"); // content changed on the new side
        File.SetLastWriteTimeUtc(a, T0.AddMinutes(20));
        Put(_oldDir, "a.json", "played-on-4x", T0.AddMinutes(10)); // 4.x changed too, but earlier
        File.WriteAllText(b, "chosen-on-5x");
        File.SetLastWriteTimeUtc(b, T0.AddMinutes(20));

        var result = LegacyModData.Run(_root);

        Assert.Equal(0, result.Pulled);
        Assert.Equal("chosen-on-5x", File.ReadAllText(a)); // both changed: the newer age keeps its old meaning
        Assert.Equal("chosen-on-5x", File.ReadAllText(b));
        Assert.Empty(Directory.EnumerateFiles(_newDir, "*.pre-*"));
    }

    [Fact]
    public void AnOldValueTheNewSideWroteBackIsNotTakenForAChangeMadeOn4x()
    {
        Put(_oldDir, "a.json", "v1", T0);
        LegacyModData.Run(_root); // in sync on v1
        var target = Path.Combine(_newDir, "a.json");
        Put(_oldDir, "a.json", "played-on-4x", T0.AddMinutes(10));
        File.WriteAllText(target, "chosen-on-5x"); // 5.x changed it later: the age keeps it, nothing is pulled, the 4.x file is seen
        File.SetLastWriteTimeUtc(target, T0.AddMinutes(20));
        Assert.Equal(0, LegacyModData.Run(_root).Pulled);
        File.WriteAllText(target, "v1"); // 5.x goes back to the value both once shared
        File.SetLastWriteTimeUtc(target, T0.AddMinutes(30));

        var result = LegacyModData.Run(_root);

        Assert.Equal(0, result.Pulled); // the 4.x file has not changed since the round before: it must not win now
        Assert.Equal("v1", File.ReadAllText(target));
        Assert.Empty(Directory.EnumerateFiles(_newDir, "*.pre-*"));
    }

    // The setup of both tests: 4.x was played after the copy and 5.x rewrote the same content later, so only the content rule can take the 4.x file.
    string ChangedOn4xAndRewrittenOn5x()
    {
        Put(_oldDir, "a.json", "v1", T0);
        LegacyModData.Run(_root);
        var target = Path.Combine(_newDir, "a.json");
        Put(_oldDir, "a.json", "played-on-4x", T0.AddMinutes(10));
        File.WriteAllText(target, "v1");
        File.SetLastWriteTimeUtc(target, T0.AddMinutes(20));
        return target;
    }

    [Fact]
    public void A4xChangeIsTakenInALaterRoundWhenTheTargetCouldNotBeReadInTheRoundThatSawIt()
    {
        var target = ChangedOn4xAndRewrittenOn5x();
        using (new FileStream(target, FileMode.Open, FileAccess.Read, FileShare.None)) // held: Hash(target) fails
            Assert.Equal(0, LegacyModData.Run(_root, () => T0.AddHours(1)).Pulled); // nothing was decided about the 4.x file in this round

        var result = LegacyModData.Run(_root, () => T0.AddHours(2));

        Assert.Equal(1, result.Pulled); // the 4.x file was not "seen" while it was undecided
        Assert.Equal("played-on-4x", File.ReadAllText(target));
        Assert.Equal("v1", File.ReadAllText(target + ".pre-20261208-120000"));
    }

    [Fact]
    public void A4xChangeIsTriedAgainWhenTheMoveToThePreCopyFailed()
    {
        var target = ChangedOn4xAndRewrittenOn5x();
        var blocked = target + ".pre-20261208-110000";
        Directory.CreateDirectory(blocked); // File.Move onto a directory fails
        var failed = LegacyModData.Run(_root, () => T0.AddHours(1));
        Assert.Equal(new LegacyCopyResult(true, 0, 0, 1), failed);
        Directory.Delete(blocked);

        var result = LegacyModData.Run(_root, () => T0.AddHours(2));

        Assert.Equal(new LegacyCopyResult(true, 0, 1, 0), result); // "the next round tries again" holds
        Assert.Equal("played-on-4x", File.ReadAllText(target));
        Assert.Equal("v1", File.ReadAllText(target + ".pre-20261208-120000"));
    }

    // Linux note: FileOpen with FileShare.ReadWrite|Delete next to a writer also works with a plain File.OpenRead here, so this test proves the
    // remembered hash only; the FileShare part of the read is provable on Windows only.
    [Fact]
    public void TheRememberedStateIsTheContentThatWasCopiedAndTheCopyIsHashedWithoutLockingOutTheGame()
    {
        var source = Put(_oldDir, "a.json", "v1", T0);
        using var game = new FileStream(source, FileMode.Open, FileAccess.ReadWrite, FileShare.ReadWrite | FileShare.Delete); // the game has it open for writing

        var result = LegacyModData.Run(_root);

        Assert.Equal(new LegacyCopyResult(true, 1, 0, 0), result);
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes("v1")));
        var state = System.Text.Json.JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(Path.Combine(_newDir, LegacyModData.StateFile)))!;
        Assert.Equal(hash, state["a.json"]);
        Assert.Equal(hash, state["old:a.json"]);
    }

    [Fact]
    public void WithoutARememberedStateOnlyTheAgeDecides()
    {
        Put(_oldDir, "a.json", "played-on-4x", T0.AddMinutes(10));
        var target = Put(_newDir, "a.json", "v1", T0.AddMinutes(20)); // no state file: nobody knows what was in sync

        var result = LegacyModData.Run(_root);

        Assert.Equal(0, result.Pulled);
        Assert.Equal("v1", File.ReadAllText(target));
        Assert.False(File.Exists(Path.Combine(_newDir, LegacyModData.StateFile + ".tmp")));
    }

    [Fact]
    public void AnOlderOrEqualOldFileLeavesTheNewOneAlone()
    {
        Put(_oldDir, "a.json", "old", T0);
        Put(_oldDir, "b.json", "old", T0.AddSeconds(1)); // within the FAT tolerance
        var a = Put(_newDir, "a.json", "new", T0.AddMinutes(1));
        var b = Put(_newDir, "b.json", "new", T0);

        var result = LegacyModData.Run(_root);

        Assert.Equal(new LegacyCopyResult(true, 0, 0, 0), result);
        Assert.Equal("new", File.ReadAllText(a));
        Assert.Equal("new", File.ReadAllText(b));
    }

    [Fact]
    public void NothingIsDeletedAndASecondRunChangesNothing()
    {
        Put(_oldDir, "a.json", "a");
        Put(_oldDir, "sub/b.json", "b");

        LegacyModData.Run(_root);
        var again = LegacyModData.Run(_root);

        Assert.Equal(new LegacyCopyResult(true, 0, 0, 0), again);
        Assert.True(File.Exists(Path.Combine(_oldDir, "a.json")));
        Assert.True(File.Exists(Path.Combine(_oldDir, "sub", "b.json")));
        Assert.Empty(Directory.EnumerateFiles(_newDir, "*.tmp", SearchOption.AllDirectories));
        Assert.Empty(Directory.EnumerateFiles(_newDir, "*.pre-*", SearchOption.AllDirectories));
    }

    [Fact]
    public void TheOldFolderGoesWhenEveryFileHasATwinThatIsEqualOrNotOlder()
    {
        Put(_oldDir, "saves/1.json", "same", T0.AddHours(1)); // equal content counts whatever the age
        Put(_oldDir, LegacyNames.ModDataFolder + ".json", "cfg-old");
        Put(_oldDir, "logs/" + LegacyNames.ModLogFile, "log");
        Put(_newDir, "saves/1.json", "same");
        Put(_newDir, LegacyModData.NewFolder + ".json", "cfg-new", T0.AddMinutes(1));

        Assert.True(LegacyModData.DeleteOld(_root));

        Assert.False(Directory.Exists(_oldDir));
        Assert.Equal("cfg-new", File.ReadAllText(Path.Combine(_newDir, LegacyModData.NewFolder + ".json")));
    }

    [Theory]
    [InlineData("missing")]
    [InlineData("older")]
    [InlineData("foreign-log")]
    public void TheOldFolderStaysWhenAnyFileHasNoEqualOrNewerTwin(string why)
    {
        Put(_oldDir, "a.json", "old", T0.AddHours(1));
        if (why != "missing")
            Put(_newDir, "a.json", why == "older" ? "new" : "old");
        if (why == "foreign-log")
            Put(_oldDir, "logs/notes.txt", "not ours");

        Assert.False(LegacyModData.DeleteOld(_root));

        Assert.True(File.Exists(Path.Combine(_oldDir, "a.json")));
    }

    [Fact]
    public void TheOldFolderStaysWhenItHoldsALink()
    {
        var outside = Put(_f.Dir("elsewhere"), "keep.json", "keep");
        Put(_oldDir, "a.json", "a");
        Put(_newDir, "a.json", "a");
        File.CreateSymbolicLink(Path.Combine(_oldDir, "link.json"), outside);

        Assert.False(LegacyModData.DeleteOld(_root));

        Assert.True(File.Exists(outside));
        Assert.True(File.Exists(Path.Combine(_oldDir, "a.json")));
    }

    [Fact]
    public void AnOldFolderThatIsItselfALinkIsLeftAlone()
    {
        var real = _f.Dir("real-old");
        Put(real, "a.json", "a");
        Put(_newDir, "a.json", "a");
        Directory.CreateDirectory(Path.GetDirectoryName(_oldDir)!);
        Directory.CreateSymbolicLink(_oldDir, real);

        Assert.False(LegacyModData.DeleteOld(_root));

        Assert.True(File.Exists(Path.Combine(real, "a.json")));
    }

    [Fact]
    public void ANewFolderThatIsALinkToTheOldOneDeletesNothing()
    {
        Put(_oldDir, "a.json", "a");
        Directory.CreateSymbolicLink(_newDir, _oldDir);

        Assert.False(LegacyModData.DeleteOld(_root));

        Assert.True(File.Exists(Path.Combine(_oldDir, "a.json")));
    }

    [Fact]
    public void ATwinThatIsALinkToTheOldFileDeletesNothing()
    {
        var old = Put(_oldDir, "saves/a.json", "a");
        Directory.CreateDirectory(Path.Combine(_newDir, "saves"));
        File.CreateSymbolicLink(Path.Combine(_newDir, "saves", "a.json"), old);

        Assert.False(LegacyModData.DeleteOld(_root));

        Assert.True(File.Exists(old));
    }

    [Fact]
    public void WithoutAnOldFolderThereIsNothingToDelete() => Assert.False(LegacyModData.DeleteOld(_root));
}

public sealed class LegacySelfRenameTests : IDisposable
{
    readonly InstallRig _rig = new();
    readonly FakeAutostart _auto = new();
    readonly FakeClock _clock = new();
    readonly List<string> _log = [];
    readonly string _startup;

    public LegacySelfRenameTests()
    {
        _startup = _rig.F.Dir("startup");
        File.WriteAllText(_rig.ExePath, "old-relay");
    }

    public void Dispose() => _rig.Dispose();

    SelfRename Renamer() => new(_rig.Store, _auto, _log.Add, _clock.Read);
    string Link(string name, string target)
    {
        var path = Path.Combine(_startup, name);
        _auto.Items.Add(new StartupLink(path, target));
        return path;
    }

    [Fact]
    public void PrepareCopiesBendsTheLinksAndKeepsTheOldExe()
    {
        File.WriteAllText(_rig.WindowedPath, "old-windowed");
        var link = Link("relay.lnk", _rig.ExePath);
        var other = Link("other.lnk", Path.Combine(_startup, "something.exe"));
        var names = RelayExeNames.New.In(_rig.RelayDir);

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.NotNull(plan);
        Assert.Equal(names.Main, plan!.NewExe);
        Assert.Equal("old-relay", File.ReadAllText(names.Main));
        Assert.Equal("old-windowed", File.ReadAllText(names.Windowed));
        Assert.Equal(names.Main, _auto.Items.Single(l => l.Path == link).Target);
        Assert.Equal(Path.Combine(_startup, "something.exe"), _auto.Items.Single(l => l.Path == other).Target);
        Assert.Equal("old-relay", File.ReadAllText(_rig.ExePath));
        Assert.Equal(1, Renamer().Attempts);
    }

    [Fact]
    public void TheWindowedRelayBecomesTheWindowedRelay()
    {
        File.WriteAllText(_rig.WindowedPath, "old-windowed");

        var plan = Renamer().Prepare(_rig.WindowedPath);

        Assert.Equal(RelayExeNames.New.In(_rig.RelayDir).Windowed, plan!.NewExe);
        Assert.True(File.Exists(plan.NewExe));
    }

    [Fact]
    public void AFailedReadBackUndoesLinksAndFilesAndStillCountsTheTry()
    {
        var link = Link("relay.lnk", _rig.ExePath);
        _auto.ReadBackLies = true;

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.Null(plan);
        Assert.Equal(_rig.ExePath, _auto.Items.Single(l => l.Path == link).Target);
        Assert.False(File.Exists(RelayExeNames.New.In(_rig.RelayDir).Main));
        Assert.Equal(1, Renamer().Attempts);
    }

    [Fact]
    public void ALinkThatCannotBeChangedLeavesEverythingAsItWas()
    {
        Link("relay.lnk", _rig.ExePath);
        _auto.ThrowOnRetarget = true;

        Assert.Null(Renamer().Prepare(_rig.ExePath));
        Assert.False(File.Exists(RelayExeNames.New.In(_rig.RelayDir).Main));
        Assert.True(File.Exists(_rig.ExePath));
    }

    [Fact]
    public void AtMostThreeTriesTenMinutesApart()
    {
        _auto.ThrowOnRetarget = true;
        Link("relay.lnk", _rig.ExePath);
        var renamer = Renamer();

        Assert.Null(renamer.Prepare(_rig.ExePath));
        Assert.Equal(1, renamer.Attempts);
        var before = _auto.Retargets;
        Assert.Null(renamer.Prepare(_rig.ExePath)); // too soon: no attempt at all
        Assert.Equal(before, _auto.Retargets);
        Assert.Equal(1, renamer.Attempts);

        for (var i = 0; i < 2; i++)
        {
            _clock.Advance(SelfRename.RetryAfter + TimeSpan.FromSeconds(1));
            renamer.Prepare(_rig.ExePath);
        }
        Assert.Equal(3, renamer.Attempts);
        _auto.ThrowOnRetarget = false;
        _clock.Advance(TimeSpan.FromHours(2));
        Assert.Null(renamer.Prepare(_rig.ExePath)); // used up, even though it would work now
        Assert.False(File.Exists(RelayExeNames.New.In(_rig.RelayDir).Main));
    }

    [Fact]
    public void AnOlderDifferentNewExeIsReplacedKeptAsOldAndComesBackOnUndo()
    {
        var names = RelayExeNames.New.In(_rig.RelayDir);
        File.WriteAllText(names.Main, "stale");
        File.SetLastWriteTimeUtc(names.Main, File.GetLastWriteTimeUtc(_rig.ExePath) - TimeSpan.FromHours(1));

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.Equal("old-relay", File.ReadAllText(names.Main));
        Assert.Contains(names.Main, plan!.Replaced);
        Assert.DoesNotContain(names.Main, plan.NewFiles);
        Assert.Equal("stale", File.ReadAllText(names.Main + ".old"));
        Renamer().Undo(plan);
        Assert.Equal("stale", File.ReadAllText(names.Main)); // never deleted: it was there before
        Assert.False(File.Exists(names.Main + ".old"));
        Assert.True(File.Exists(_rig.ExePath));
    }

    [Fact]
    public void ANewerNewExeIsNeverPushedOutByTheOlderOne()
    {
        var names = RelayExeNames.New.In(_rig.RelayDir);
        File.WriteAllText(names.Main, "newer-relay");
        File.SetLastWriteTimeUtc(names.Main, File.GetLastWriteTimeUtc(_rig.ExePath) + TimeSpan.FromHours(1));
        var link = Link("relay.lnk", _rig.ExePath);

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.Equal("newer-relay", File.ReadAllText(names.Main));
        Assert.Empty(plan!.NewFiles);
        Assert.Empty(plan.Replaced);
        Assert.False(File.Exists(names.Main + ".old"));
        Assert.Equal(names.Main, _auto.Items.Single(l => l.Path == link).Target);
        Renamer().Undo(plan);
        Assert.Equal("newer-relay", File.ReadAllText(names.Main)); // it was not ours to delete
    }

    [Fact]
    public void ALinkWithoutAFileTargetIsSkippedAndTheRenameGoesOn()
    {
        Link("store-app.lnk", "");
        Link("blank.lnk", "   ");
        var link = Link("relay.lnk", _rig.ExePath);

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.NotNull(plan);
        Assert.Single(plan!.Links);
        Assert.Equal(RelayExeNames.New.In(_rig.RelayDir).Main, _auto.Items.Single(l => l.Path == link).Target);
        Assert.Equal("", _auto.Items.First().Target);
    }

    [Fact]
    public void LinksToAnOldExeInAnotherFolderAreBentTooWhenTheAutostartStartsThisRelay()
    {
        // Hand setup next to Setup.bat (lab case L13): a second link starts the 4.x exe of the unpacked package at every logon.
        var elsewhere = _rig.F.Dir("downloads");
        var own = Link("relay.lnk", _rig.ExePath);
        var foreign = Link("by-hand.lnk", Path.Combine(elsewhere, RelayExeNames.Old.Main));
        var foreignWindowed = Link("by-hand-window.lnk", Path.Combine(elsewhere, RelayExeNames.Old.Windowed));
        var names = RelayExeNames.New.In(_rig.RelayDir);

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.NotNull(plan);
        Assert.Equal(names.Main, _auto.Items.Single(l => l.Path == own).Target);
        Assert.Equal(names.Main, _auto.Items.Single(l => l.Path == foreign).Target);
        Assert.Equal(names.Main, _auto.Items.Single(l => l.Path == foreignWindowed).Target); // no windowed exe here: a target that exists
        Renamer().Undo(plan!);
        Assert.Equal(Path.Combine(elsewhere, RelayExeNames.Old.Main), _auto.Items.Single(l => l.Path == foreign).Target);
    }

    [Fact]
    public void ARunValueForThisRelayCountsAsAutostartToo()
    {
        var foreign = Link("by-hand.lnk", Path.Combine(_rig.F.Dir("downloads"), RelayExeNames.Old.Main));
        _auto.Run.Add("\"" + _rig.ExePath + "\"");

        Assert.NotNull(Renamer().Prepare(_rig.ExePath));

        Assert.Equal(RelayExeNames.New.In(_rig.RelayDir).Main, _auto.Items.Single(l => l.Path == foreign).Target);
    }

    [Fact]
    public void ARelayStartedByHandDoesNotPullTheAutostartOverToItself()
    {
        // No link and no Run value starts this copy: the link belongs to the relay in the other folder.
        var target = Path.Combine(_rig.F.Dir("installed"), RelayExeNames.Old.Main);
        var link = Link("relay.lnk", target);

        var plan = Renamer().Prepare(_rig.ExePath);

        Assert.NotNull(plan);
        Assert.Empty(plan!.Links);
        Assert.Equal(target, _auto.Items.Single(l => l.Path == link).Target);
    }

    [Fact]
    public void TheTryCounterStartsOverForANewRelayVersion()
    {
        _auto.ThrowOnRetarget = true;
        Link("relay.lnk", _rig.ExePath);
        _rig.Store.SetInstalled(new InstalledUpdate(1, "5.5.0", "a"));
        var renamer = Renamer();
        for (var i = 0; i < SelfRename.MaxAttempts; i++)
        {
            renamer.Prepare(_rig.ExePath);
            _clock.Advance(SelfRename.RetryAfter + TimeSpan.FromSeconds(1));
        }
        Assert.Equal(SelfRename.MaxAttempts, renamer.Attempts);
        Assert.Null(renamer.Prepare(_rig.ExePath));

        _rig.Store.SetInstalled(new InstalledUpdate(2, "5.5.1", "b"));
        Assert.Equal(0, renamer.Attempts);
        _auto.ThrowOnRetarget = false;
        Assert.NotNull(renamer.Prepare(_rig.ExePath));
        Assert.Equal(1, renamer.Attempts);
    }

    [Fact]
    public void ATryCounterWithANumberThatIsNoIntCountsAsNoTriesInsteadOfThrowing()
    {
        _rig.Store.SetInstalled(new InstalledUpdate(1, "5.5.0", "a"));
        Directory.CreateDirectory(_rig.Store.Root);
        File.WriteAllText(Path.Combine(_rig.Store.Root, "rename.json"), "{\"version\":\"1:5.5.0\",\"attempts\":1e99}");

        Assert.Equal(0, Renamer().Attempts);
    }

    [Fact]
    public void WhenAnAutostartLinkCannotBePutBackNothingIsDeleted()
    {
        File.WriteAllText(_rig.WindowedPath, "old-windowed");
        var names = RelayExeNames.New.In(_rig.RelayDir);
        File.WriteAllText(names.Windowed, "stale-windowed");
        File.SetLastWriteTimeUtc(names.Windowed, File.GetLastWriteTimeUtc(_rig.WindowedPath) - TimeSpan.FromHours(1));
        Link("relay.lnk", _rig.ExePath);
        var renamer = Renamer();
        var plan = renamer.Prepare(_rig.ExePath)!;
        Assert.NotNull(plan);

        _auto.ThrowOnRetarget = true; // the COM save fails on the way back
        renamer.Undo(plan);

        Assert.True(File.Exists(names.Main)); // a link may still point to it
        Assert.Equal("old-windowed", File.ReadAllText(names.Windowed));
        Assert.Equal("stale-windowed", File.ReadAllText(names.Windowed + ".old"));
        Assert.Contains("could not put", string.Join("\n", _log));
    }
}

public sealed class LegacyUpkeepTests : IDisposable
{
    readonly InstallRig _rig = new();
    readonly FakeAutostart _auto = new();
    readonly FakeClock _clock = new();
    readonly List<string> _log = [], _notes = [];
    readonly string _dataRoot;

    public LegacyUpkeepTests() => _dataRoot = Directory.GetParent(_rig.MpDir)!.FullName;
    public void Dispose() => _rig.Dispose();

    string? _mod = "5.5.8";

    Upkeep Make(string exe, bool plainStart = true, SelfRename? rename = null, IAutostart? autostart = null) =>
        new(_rig.MpDir, _rig.Store, _rig.Game, exe, plainStart, autostart ?? _auto, rename, _clock.Read, _log.Add, _notes.Add, () => _mod);

    void Settle(Upkeep upkeep)
    {
        upkeep.Tick();
        _clock.Advance(TimeSpan.FromSeconds(60));
        upkeep.Tick();
    }

    string NewExe() => RelayExeNames.New.In(_rig.RelayDir).Main;
    RelayExeNames Old() => RelayExeNames.Old;

    [Fact]
    public void NothingHappensWhileTheGameRuns()
    {
        var oldData = Path.Combine(_dataRoot, "mod_data", LegacyNames.ModDataFolder, "a.json");
        Directory.CreateDirectory(Path.GetDirectoryName(oldData)!);
        File.WriteAllText(oldData, "a");
        _rig.Game.Value = true;
        var upkeep = Make(_rig.ExePath);

        upkeep.Tick();
        _clock.Advance(TimeSpan.FromMinutes(5));
        upkeep.Tick();

        Assert.False(Directory.Exists(Path.Combine(_dataRoot, "mod_data", LegacyModData.NewFolder)));
    }

    [Fact]
    public void TheFirstCopyRunsAtOnceWhenTheGameIsClosedButTheRenameWaits()
    {
        var oldData = Path.Combine(_dataRoot, "mod_data", LegacyNames.ModDataFolder, "a.json");
        Directory.CreateDirectory(Path.GetDirectoryName(oldData)!);
        File.WriteAllText(oldData, "played-on-4x");
        File.WriteAllText(_rig.ExePath, "old-relay");
        var upkeep = Make(_rig.ExePath, rename: new SelfRename(_rig.Store, _auto, _log.Add, _clock.Read));

        upkeep.Tick(); // the very first tick: no 20 s of quiet, no relay age

        Assert.Equal("played-on-4x", File.ReadAllText(Path.Combine(_dataRoot, "mod_data", LegacyModData.NewFolder, "a.json")));
        Assert.Null(upkeep.RenameReady);
        Assert.False(File.Exists(NewExe()));
    }

    [Fact]
    public void TheFirstCopyNeverWaitsButANewerFileFromTheOldFolderIsPulledWithAPreCopy()
    {
        var oldData = Path.Combine(_dataRoot, "mod_data", LegacyNames.ModDataFolder, "a.json");
        var newData = Path.Combine(_dataRoot, "mod_data", LegacyModData.NewFolder, "a.json");
        Directory.CreateDirectory(Path.GetDirectoryName(oldData)!);
        Directory.CreateDirectory(Path.GetDirectoryName(newData)!);
        File.WriteAllText(oldData, "played-on-4x");
        File.WriteAllText(newData, "from-5x");
        File.SetLastWriteTimeUtc(newData, File.GetLastWriteTimeUtc(oldData) - TimeSpan.FromMinutes(5));

        Make(_rig.ExePath).Tick();

        Assert.Equal("played-on-4x", File.ReadAllText(newData));
        Assert.Single(Directory.EnumerateFiles(Path.GetDirectoryName(newData)!, "a.json.pre-*"));
    }

    [Fact]
    public void WhenQuietTheOldDataIsCopiedAndTheStateIsReportedOnceWhenItChanges()
    {
        var oldData = Path.Combine(_dataRoot, "mod_data", LegacyNames.ModDataFolder, "a.json");
        Directory.CreateDirectory(Path.GetDirectoryName(oldData)!);
        File.WriteAllText(oldData, "a");
        var upkeep = Make(_rig.ExePath);

        Settle(upkeep);
        upkeep.Tick();

        Assert.Equal("a", File.ReadAllText(Path.Combine(_dataRoot, "mod_data", LegacyModData.NewFolder, "a.json")));
        Assert.Contains("old_folder=yes in_sync=yes", _notes.Last());
        Assert.Equal(_notes.Distinct().Count(), _notes.Count);
    }

    [Fact]
    public void ARelayUnderAnOldNameAsksForTheRenameOnlyWhenNoInstallIsGoingOn()
    {
        var renamer = new SelfRename(_rig.Store, _auto, _log.Add, _clock.Read);
        var upkeep = Make(_rig.ExePath, rename: renamer);
        _rig.StageNew(); // an update is waiting: not idle
        Settle(upkeep);
        Assert.Null(upkeep.RenameReady);
        Assert.False(File.Exists(NewExe()));

        _rig.Store.SetInstalled(new InstalledUpdate(2, "2.0.0", "x"));
        _clock.Advance(TimeSpan.FromSeconds(10));
        upkeep.Tick();

        Assert.NotNull(upkeep.RenameReady);
        Assert.True(File.Exists(NewExe()));
    }

    [Fact]
    public void ARenameThatThrowsLeavesTheRelayRunning()
    {
        var upkeep = Make(_rig.ExePath, rename: new SelfRename(_rig.Store, new ThrowingAutostart(), _log.Add, _clock.Read));

        Settle(upkeep);

        Assert.Null(upkeep.RenameReady);
        Assert.False(File.Exists(NewExe()));
        Assert.True(File.Exists(_rig.ExePath));
    }

    [Fact]
    public async Task RunAsyncSurvivesAnAutostartThatThrowsEverywhere()
    {
        var upkeep = Make(NewExe(), autostart: new ThrowingAutostart());
        File.WriteAllText(NewExe(), "n");
        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(300));

        await upkeep.RunAsync(cts.Token); // returns on cancel, never throws
    }

    [Fact]
    public async Task ATickThatAlwaysThrowsDoesNotSpin()
    {
        var probe = new CountingThrowingProbe();
        var upkeep = new Upkeep(_rig.MpDir, _rig.Store, probe, NewExe(), true, _auto, null, _clock.Read, _log.Add, _notes.Add);
        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(400));

        await upkeep.RunAsync(cts.Token);

        Assert.Equal(1, probe.Calls); // one round, then the poll pause (5 s)
        Assert.Contains("upkeep failed", string.Join("\n", _log));
    }

    sealed class CountingThrowingProbe : IGameProbe
    {
        public int Calls;
        public bool Running() { Calls++; throw new InvalidOperationException("probe"); }
    }

    [Fact]
    public void ALinkWithoutAFileTargetDoesNotStopTheAutostartCare()
    {
        File.WriteAllText(NewExe(), "n");
        var old = Old().In(_rig.RelayDir);
        File.WriteAllText(old.Main, "o");
        _auto.Items.Add(new StartupLink(Path.Combine(_rig.F.Dir("startup"), "store-app.lnk"), ""));
        var upkeep = Make(NewExe());

        Settle(upkeep);

        Assert.DoesNotContain("failed", string.Join("\n", _log));
        Assert.False(File.Exists(old.Main)); // nothing points to it: the care went through to the end
    }

    sealed class ThrowingAutostart : IAutostart
    {
        public IReadOnlyList<StartupLink> Links() => throw new InvalidOperationException("com");
        public void Retarget(string link, string target) => throw new InvalidOperationException("com");
        public IReadOnlyList<string> RunCommands() => throw new InvalidOperationException("com");
    }

    [Fact]
    public void UnderTheNewNameOldLinksAreBentBackAndTheOldExesGoOnlyWhenNothingUsesThem()
    {
        File.WriteAllText(NewExe(), "n");
        var old = Old().In(_rig.RelayDir);
        File.WriteAllText(old.Main, "o");
        File.WriteAllText(old.Main + ".old", "oo");
        File.WriteAllText(old.Windowed, "w");
        var link = Path.Combine(_rig.F.Dir("startup"), "relay.lnk");
        _auto.Items.Add(new StartupLink(link, old.Main));
        _auto.Run.Add("\"" + old.Windowed + "\" --steam");
        var upkeep = Make(NewExe());

        Settle(upkeep);

        Assert.Equal(NewExe(), _auto.Items.Single().Target);
        Assert.True(File.Exists(old.Main)); // a Run value still names an old exe
        _auto.Run.Clear();
        _clock.Advance(Upkeep.CareEvery + TimeSpan.FromSeconds(1));
        upkeep.Tick();

        Assert.False(File.Exists(old.Main));
        Assert.False(File.Exists(old.Main + ".old"));
        Assert.False(File.Exists(old.Windowed));
        Assert.True(File.Exists(NewExe()));
    }

    [Fact]
    public void UnderTheNewNameALinkToAnOldExeInAnotherFolderIsBentOnlyWhenTheAutostartStartsThisRelay()
    {
        File.WriteAllText(NewExe(), "n");
        var startup = _rig.F.Dir("startup");
        var foreignTarget = Path.Combine(_rig.F.Dir("downloads"), Old().Main);
        _auto.Items.Add(new StartupLink(Path.Combine(startup, "by-hand.lnk"), foreignTarget));
        var upkeep = Make(NewExe());

        Settle(upkeep);

        Assert.Equal(foreignTarget, _auto.Items.Single().Target); // started by hand: not ours to take
        _auto.Items.Add(new StartupLink(Path.Combine(startup, "relay.lnk"), NewExe()));
        _clock.Advance(Upkeep.CareEvery + TimeSpan.FromSeconds(1));
        upkeep.Tick();

        Assert.All(_auto.Items, l => Assert.Equal(NewExe(), l.Target));
    }

    [Fact]
    public void ARelayThatWasNotStartedThePlainWayLeavesTheOldExesAlone()
    {
        File.WriteAllText(NewExe(), "n");
        var old = Old().In(_rig.RelayDir);
        File.WriteAllText(old.Main, "o");
        var upkeep = Make(NewExe(), plainStart: false);

        Settle(upkeep);

        Assert.True(File.Exists(old.Main));
        Assert.Equal(0, _auto.Retargets);
    }

    [Fact]
    public void ARestartedRelayStillBendsALinkToTheOldExeBackToItselfButKeepsTheOldExes()
    {
        // 4.x relay took the 5.5.1 bundle in a session; the relay that comes up afterwards is --restarted (or --renamed), so not a plain start.
        File.WriteAllText(NewExe(), "n");
        var old = Old().In(_rig.RelayDir);
        File.WriteAllText(old.Main, "o");
        var link = Path.Combine(_rig.F.Dir("startup"), "relay.lnk");
        _auto.Items.Add(new StartupLink(link, old.Main));
        var upkeep = Make(NewExe(), plainStart: false);

        Settle(upkeep);

        Assert.Equal(NewExe(), _auto.Items.Single().Target);
        Assert.True(File.Exists(old.Main)); // deleting old exes stays with the plain start
        _auto.Items[0] = _auto.Items[0] with { Target = NewExe() };
        _clock.Advance(Upkeep.CareEvery + TimeSpan.FromSeconds(1));
        upkeep.Tick();
        Assert.True(File.Exists(old.Main));
    }

    string OldData(string rel = "a.json")
    {
        var path = Path.Combine(_dataRoot, "mod_data", LegacyNames.ModDataFolder, rel);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, "a");
        return path;
    }

    void Quiet(Upkeep upkeep)
    {
        Settle(upkeep);
        _clock.Advance(UpdateService.RelayAge);
        upkeep.Tick();
    }

    [Fact]
    public void UnderTheNewNameAfterAPlainStartTheOldDataFolderGoesOnceItWasCopied()
    {
        File.Delete(_rig.ExePath);
        File.WriteAllText(NewExe(), "n");
        var oldData = OldData();
        var upkeep = Make(NewExe());

        Quiet(upkeep);

        Assert.False(Directory.Exists(Path.GetDirectoryName(oldData)));
        Assert.Equal("a", File.ReadAllText(Path.Combine(_dataRoot, "mod_data", LegacyModData.NewFolder, "a.json")));
        Assert.Contains("old_folder=no", _notes.Last());
    }

    [Fact]
    public void TheLinuxServiceBinaryRemovesTheOldDataFolderToo()
    {
        var oldData = OldData();
        var upkeep = Make(Path.Combine(_rig.F.Dir("opt"), Upkeep.LinuxService), autostart: null);

        Quiet(upkeep);

        Assert.False(File.Exists(oldData));
    }

    [Fact]
    public void AnOldExeTheCareRemovesKeepsTheFolderForThatRoundOnly()
    {
        File.WriteAllText(NewExe(), "n"); // the rig's 4.x exe is there, nothing starts it: care removes it in the first care round
        var oldData = OldData();
        var upkeep = Make(NewExe());

        Settle(upkeep);
        _clock.Advance(UpdateService.RelayAge);
        upkeep.Tick();
        Assert.False(File.Exists(_rig.ExePath));
        Assert.True(File.Exists(oldData));

        _clock.Advance(Upkeep.CareEvery + TimeSpan.FromSeconds(1));
        upkeep.Tick();
        Assert.False(File.Exists(oldData));
    }

    [Fact]
    public void A4xChangeTheCopyHasNotTakenYetIsTakenBeforeTheFolderCanGo()
    {
        File.Delete(_rig.ExePath);
        File.WriteAllText(NewExe(), "n");
        var oldData = OldData();
        var upkeep = Make(NewExe());
        upkeep.Tick(); // first copy; the next regular one is a minute away
        File.WriteAllText(oldData, "played-on-4x");
        File.SetLastWriteTimeUtc(oldData, DateTime.UtcNow.AddMinutes(10));
        _clock.Advance(UpdateService.RelayAge + TimeSpan.FromSeconds(1)); // quiet and old enough: the first care round, before that copy

        upkeep.Tick();

        Assert.Equal("played-on-4x", File.ReadAllText(Path.Combine(_dataRoot, "mod_data", LegacyModData.NewFolder, "a.json")));
        Assert.True(File.Exists(oldData)); // pulled in this round: the folder goes in the next one at the earliest
    }

    [Theory]
    [InlineData("old-exe")]
    [InlineData("restarted")]
    [InlineData("old-name")]
    [InlineData("game")]
    [InlineData("dotnet")]
    [InlineData("mod-4x")]
    [InlineData("mod-5.2")]
    [InlineData("mod-unknown")]
    public void TheOldDataFolderStaysWhileA4xRelayCouldStillComeBackOrTheGameRuns(string why)
    {
        File.WriteAllText(NewExe(), "n");
        if (why == "old-exe")
            _auto.Run.Add("\"" + _rig.ExePath + "\""); // still started at login, so care keeps it
        else
            File.Delete(_rig.ExePath);
        _mod = why switch { "mod-4x" => "4.8.0", "mod-5.2" => "5.2.0-beta4.9", "mod-unknown" => null, _ => _mod };
        var oldData = OldData();
        var exe = why switch { "old-name" => Old().In(_rig.RelayDir).Main, "dotnet" => Path.Combine(_rig.RelayDir, "dotnet"), _ => NewExe() };
        var upkeep = Make(exe, plainStart: why != "restarted");
        upkeep.Tick(); // first copy
        _rig.Game.Value = why == "game";

        Quiet(upkeep);

        Assert.True(File.Exists(oldData));
    }

    [Fact]
    public void ARestartedRelayBendsALinkAtItsFirstTickEvenBeforeItsAge()
    {
        // The relay may be closed again within the first seconds: the link must be right before the quiet time is up.
        File.WriteAllText(NewExe(), "n");
        var old = Old().In(_rig.RelayDir);
        File.WriteAllText(old.Main, "o");
        _auto.Items.Add(new StartupLink(Path.Combine(_rig.F.Dir("startup"), "relay.lnk"), old.Main));
        var upkeep = Make(NewExe(), plainStart: false);

        upkeep.Tick();

        Assert.Equal(NewExe(), _auto.Items.Single().Target);
        Assert.True(File.Exists(old.Main));
    }
}
