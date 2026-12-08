using System.Text.Json;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Legacy;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Update;

public enum InstallResult { Installed, DryRun, Deferred, Failed }

/// <summary>What one install attempt did. ModChanged: the mod folder was replaced (the mod then shows "Updated to ...").</summary>
public sealed record InstallOutcome(InstallResult Result, string Why = "", bool ModChanged = false, bool GameStartedDuring = false);

/// <summary>Renames a file or folder (with retries for a virus scanner that holds a file for a second). A seam for the tests.</summary>
public interface IFileSwap
{
    void Move(string from, string to);
}

public sealed class FileSwap(int tries = 5, TimeSpan? wait = null) : IFileSwap
{
    public void Move(string from, string to)
    {
        for (var attempt = 1; ; attempt++)
        {
            try
            {
                if (Directory.Exists(from))
                    Directory.Move(from, to);
                else
                    File.Move(from, to);
                return;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException && attempt < tries)
            {
                Thread.Sleep(wait ?? TimeSpan.FromSeconds(1));
            }
        }
    }
}

/// <summary>
/// The install journal (update/install.json). Written before every step, so a crash at any point can be undone.
/// Steps: extracting, mod_swapping, mod_swapped, momi_running, momi_done, exe_swapping, restarting, done, rolled_back, momi_pending.
/// </summary>
public sealed record InstallJournal(string Id, long Seq, string Version, string Step, long OldSeq, string OldVersion, string OldId, string GameDir,
    string Exe, string? Backup, string NewDir, bool ModChanged, BundleMomi Momi);

/// <summary>
/// Installs a staged bundle (docs/PLAN-AUTOUPDATE.md section 8): unpack next to the target, swap the mod folder, run MOMI,
/// swap the relay exe. Every step is journaled; any failure puts the old state back. Windows is where it is wired in; the
/// logic itself only uses renames, so the tests run it on any system. Saves are never touched.
/// </summary>
public sealed class UpdateInstaller(UpdateStore store, byte[]? publicKey, Func<string?> findGame, string exePath, IGameProbe game, IMomiRunner momi,
    IFileSwap? fileSwap = null, Func<string, long>? freeBytes = null, Action<string>? log = null)
{
    const long Margin = 200L << 20;
    readonly IFileSwap _swap = fileSwap ?? new FileSwap();
    readonly Func<string, long> _free = freeBytes ?? (path => new DriveInfo(Path.GetPathRoot(Path.GetFullPath(path))!).AvailableFreeSpace);
    readonly Action<string> _log = log ?? (text => Logging.RelayLogger.Info("[UPDATE] " + text));

    /// <summary>Both shipped exes of either name family may run (and so install): the one without a window and the console copy for watching the log.</summary>
    public static bool IsRelayExe(string path) => RelayExeNames.Of(path) is not null;

    // The running exe is either of the two of its family; both are replaced, and the restart starts the one that ran (exePath).
    // A rollback takes the family of the exe the interrupted install ran as (journal.Exe), which may differ from the running one.
    static (string Main, string Windowed) PathsOf(string exe) => (RelayExeNames.Of(exe) ?? RelayExeNames.Old).In(Path.GetDirectoryName(exe)!);
    (string Main, string Windowed) PathsFor(InstallJournal journal) => PathsOf(string.IsNullOrEmpty(journal.Exe) ? exePath : journal.Exe);
    void Say(string text) => _log(text);

    // ---------------------------------------------------------------- journal

    static readonly JsonSerializerOptions JournalJson = new(JsonSerializerDefaults.Web);

    InstallJournal? ReadJournal() => store.ReadJson(store.JournalFile)?.Deserialize<InstallJournal>(JournalJson);

    InstallJournal Step(InstallJournal journal, string step)
    {
        var next = journal with { Step = step };
        store.WriteJson(store.JournalFile, (JsonObject)JsonSerializer.SerializeToNode(next, JournalJson)!);
        return next;
    }

    /// <summary>Called by the new relay once it runs (restart_ok written): the install is final.</summary>
    public static void MarkDone(UpdateStore store)
    {
        if (store.ReadJson(store.JournalFile) is { } node && node["step"]?.GetValue<string>() == "restarting")
        {
            node["step"] = "done";
            store.WriteJson(store.JournalFile, node);
        }
    }

    // ---------------------------------------------------------------- install

    public async Task<InstallOutcome> InstallAsync(StagedUpdate staged, CancellationToken ct)
    {
        if (game.Running())
            return new InstallOutcome(InstallResult.Deferred, "the game is running");
        var bundle = store.StagedBundle(staged.Id);

        // P0: checks. Nothing is touched until all of them pass.
        if (!IsRelayExe(exePath))
            return Fail(staged, $"this relay runs as {Path.GetFileName(exePath)}; only the relay exe replaces itself");
        if (UpdateBundle.VerifyFile(bundle, publicKey, out var header) is { } bad)
            return Fail(staged, "the staged bundle is not valid: " + bad);
        var manifest = header!.Manifest;
        if (manifest.Seq != staged.Seq || manifest.Seq <= store.InstalledSeq)
            return Fail(staged, "the staged bundle is not newer than what is installed");
        if (findGame() is not { } gameDir)
            return Fail(staged, "Fields of Mistria was not found (start the relay with --game-dir <folder>)");
        var modsDir = Path.Combine(gameDir, "mods");
        var modDir = Path.Combine(modsDir, "Multiplayer");
        if (!IsOurMod(modDir))
            return Fail(staged, "mods\\Multiplayer is missing or is not the Multiplayer mod (run Setup first)");
        var modChanged = UpdateBundle.ModTreeOfFolder(modDir) != manifest.ModTree;
        var needMomi = (modChanged || manifest.DryRun) && !momi.IsReady(manifest.Momi);
        var needed = 2 * new FileInfo(bundle).Length + Margin + (needMomi ? Margin : 0);
        foreach (var dir in new[] { modsDir, Path.GetDirectoryName(exePath)!, store.Root })
            if (!CanWrite(dir))
                return Fail(staged, $"cannot write to {dir}");
        if (_free(modsDir) < needed || _free(store.Root) < needed)
            return Fail(staged, "not enough free disk space");
        Say($"preflight ok (write access exe/mods/update), installing seq {manifest.Seq}{(manifest.DryRun ? " (dry run)" : "")}");

        var journal = new InstallJournal(staged.Id, manifest.Seq, manifest.Version, "extracting", store.InstalledSeq,
            store.Installed?.Version ?? "", store.Installed?.Id ?? "", gameDir, exePath, null, Path.Combine(modsDir, $".Multiplayer.new-{manifest.Seq}"),
            modChanged, manifest.Momi);
        if (!manifest.DryRun)
            store.WriteStatus("installing", manifest.Seq, manifest.Version, modChanged);
        journal = Step(journal, "extracting");

        // P1: unpack next to the targets, every file hashed while written.
        var (mainPath, windowedPath) = PathsOf(exePath);
        var windowedThere = File.Exists(windowedPath);
        var mainThere = File.Exists(mainPath); // the running exe is one of them; the other may not exist
        try
        {
            ClearNew(journal);
            UpdateBundle.Extract(bundle, header, file => file.Path switch
            {
                var p when p.StartsWith(UpdateBundle.ModPrefix, StringComparison.Ordinal) => !modChanged ? null : Path.Combine(journal.NewDir, p[UpdateBundle.ModPrefix.Length..].Replace('/', Path.DirectorySeparatorChar)),
                UpdateBundle.RelayExe or UpdateBundle.NewRelayExe => mainPath + ".new",
                UpdateBundle.WindowedExe or UpdateBundle.NewWindowedExe when windowedThere => windowedPath + ".new",
                _ => null,
            });
            if (windowedThere && manifest.DeriveWindowed)
                UpdateBundle.MakeWindowed(mainPath + ".new", windowedPath + ".new");
        }
        catch (Exception ex) when (ex is InvalidDataException or IOException or UnauthorizedAccessException)
        {
            return Abandon(journal, staged, "could not unpack: " + ex.Message);
        }
        Say($"extracted to {Path.GetFileName(journal.NewDir)}");
        if (game.Running())
            return Defer(journal, "the game started");

        // P2: MOMI ready (only when it will run, or in a dry run).
        if (needMomi)
        {
            Say("MOMI missing, downloading");
            if (await momi.DownloadAsync(manifest.Momi, ct) is { } downloadProblem)
                // No network is not a broken bundle: it stays staged and costs no attempt.
                return downloadProblem.StartsWith(MomiRunner.DownloadFailed, StringComparison.Ordinal)
                    ? Defer(journal, downloadProblem)
                    : Abandon(journal, staged, downloadProblem);
        }
        if (manifest.DryRun)
        {
            ClearNew(journal);
            store.ClearStaged(staged.Id);
            store.Exhaust(staged.Id);
            Step(journal, "done");
            store.WriteStatus("dryrun_ok", manifest.Seq, manifest.Version, modChanged);
            Say("dry run: nothing replaced");
            return new InstallOutcome(InstallResult.DryRun, "", modChanged);
        }
        if (game.Running())
            return Defer(journal, "the game started");

        // P3: swap the mod folder (two renames, a backup kept).
        var gameStarted = false;
        if (modChanged)
        {
            // Not in mods\: MOMI reads every folder there and would see two mods named Multiplayer. Same drive, so a rename.
            var backupDir = BackupDir(gameDir);
            var backup = Path.Combine(backupDir, $"Multiplayer.bak-{journal.OldSeq}");
            TryDeleteDir(backup); // same name, same version as the working mod; older backups stay until the swap worked
            // A leftover that would not go (held by a virus scanner) must stop us before the journal names it as THE backup:
            // a rollback would put that half-deleted folder over the working mod.
            if (Directory.Exists(backup))
                return Abandon(journal, staged, $"an old backup could not be removed: {Path.GetFileName(backup)}");
            journal = Step(journal with { Backup = backup }, "mod_swapping");
            try
            {
                Directory.CreateDirectory(backupDir);
                _swap.Move(modDir, backup);
                if (game.Running())
                    return await DeferAsync(journal, "the game started", ct);
                _swap.Move(journal.NewDir, modDir);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                return await FailAsync(journal, staged, "could not swap the mod folder: " + ex.Message, ct);
            }
            journal = Step(journal, "mod_swapped");
            Say($"mod swapped (backup {Path.GetFileName(backup)})");
            foreach (var dir in new[] { modsDir, backupDir }) // mods\ too: where relays before beta 4 left theirs (MOMI would read them)
                foreach (var old in Directory.GetDirectories(dir, "Multiplayer.bak-*"))
                    if (old != backup)
                        TryDeleteDir(old);

            // P4: MOMI builds the mod into data.win. Not interrupted when the game starts meanwhile.
            if (game.Running())
                return await DeferAsync(journal, "the game started", ct);
            journal = Step(journal, "momi_running");
            var logFile = Path.Combine(store.Root, $"momi-{manifest.Seq}.log");
            var problem = await momi.RunAsync(manifest.Momi, gameDir, logFile, ct);
            gameStarted = game.Running();
            if (problem is not null)
                return await FailAsync(journal, staged, problem, ct);
            journal = Step(journal, "momi_done");
            Say("MOMI ok (compile gate OK, mods installed)" + (gameStarted ? "; the game started meanwhile, restart it once" : ""));
        }

        // P5: swap the relay exe (the running one can be renamed on Windows).
        try
        {
            // Stale .old files go first: once the journal says exe_swapping, a .old is taken to be this install's.
            File.Delete(mainPath + ".old");
            File.Delete(windowedPath + ".old");
            journal = Step(journal, "exe_swapping");
            if (mainThere)
                SwapExe(mainPath);
            else
                UpdateStore.TryDelete(mainPath + ".new"); // only extracted as the source of the windowed copy
            if (windowedThere)
                SwapExe(windowedPath);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return await FailAsync(journal, staged, "could not replace the relay: " + ex.Message, ct);
        }
        Say("relay exe replaced (old one kept as .old)");

        // P6: done. The journal stays "restarting" until the new relay is up (MarkDone).
        store.SetInstalled(new InstalledUpdate(manifest.Seq, manifest.Version, staged.Id));
        store.WriteStatus("installed", manifest.Seq, manifest.Version, modChanged, gameStartedDuring: gameStarted);
        store.ClearStaged(staged.Id);
        Step(journal, "restarting");
        Say($"installed seq {manifest.Seq} ({manifest.Version})");
        return new InstallOutcome(InstallResult.Installed, "", modChanged, gameStarted);
    }

    void SwapExe(string target)
    {
        var old = target + ".old";
        _swap.Move(target, old);
        try
        {
            _swap.Move(target + ".new", target);
        }
        catch
        {
            _swap.Move(old, target); // put the old one back before anything else goes wrong
            throw;
        }
    }

    // ---------------------------------------------------------------- rollback

    /// <summary>Puts the pre-update state back from the journal: exe, mod folder, installed.json; MOMI runs again when it had run.</summary>
    public async Task<string?> RollBackAsync(InstallJournal journal, CancellationToken ct)
    {
        ClearNew(journal);
        if (journal.Step is "exe_swapping" or "restarting")
            foreach (var target in new[] { PathsFor(journal).Main, PathsFor(journal).Windowed })
            {
                var old = target + ".old";
                if (!File.Exists(old))
                    continue;
                if (File.Exists(target))
                {
                    var badFile = target + ".bad";
                    UpdateStore.TryDelete(badFile);
                    _swap.Move(target, badFile);
                }
                _swap.Move(old, target);
            }
        if (journal.Backup is not null && Directory.Exists(journal.Backup))
        {
            var modDir = Path.Combine(journal.GameDir, "mods", "Multiplayer");
            TryDeleteDir(modDir);
            _swap.Move(journal.Backup, modDir);
        }
        if (journal.Step == "restarting" || store.Installed?.Seq == journal.Seq)
        {
            if (journal.OldSeq > 0)
                store.SetInstalled(new InstalledUpdate(journal.OldSeq, journal.OldVersion, journal.OldId));
            else
                store.ClearInstalled();
        }
        var momiRan = journal.ModChanged && journal.Step is "momi_running" or "momi_done" or "exe_swapping" or "restarting" or "momi_pending";
        if (!momiRan)
        {
            Step(journal, "rolled_back");
            return null;
        }
        if (game.Running())
        {
            Step(journal, "momi_pending");
            Say("old mod restored; MOMI runs for it when the game is closed");
            return null;
        }
        return await RunPendingMomiAsync(journal, ct);
    }

    async Task<string?> RunPendingMomiAsync(InstallJournal journal, CancellationToken ct)
    {
        var problem = await momi.RunAsync(journal.Momi, journal.GameDir, Path.Combine(store.Root, $"momi-{journal.Seq}-undo.log"), ct);
        Step(journal, problem is null ? "rolled_back" : "momi_pending");
        Say(problem is null ? "old mod rebuilt by MOMI" : "MOMI could not rebuild the old mod: " + problem);
        return problem;
    }

    /// <summary>A rollback that waited for the game to close (journal momi_pending).</summary>
    public async Task<bool> CompletePendingAsync(CancellationToken ct)
    {
        if (ReadJournal() is not { Step: "momi_pending" } journal || game.Running())
            return false;
        // A MOMI that keeps failing must not be started every few seconds for ever.
        if (store.AddAttempt("undo-" + journal.Id) > RelayLimits.MaxUpdateAttempts)
        {
            Step(journal, "rolled_back");
            Say("MOMI could not rebuild the old mod after several tries; giving up (Setup.bat repairs it)");
            return false;
        }
        await RunPendingMomiAsync(journal, ct);
        return true;
    }

    /// <summary>At relay start: undoes an install the last run left half done. A "restarting" journal means this relay is the healthy new one.</summary>
    public async Task RecoverAsync(CancellationToken ct)
    {
        if (ReadJournal() is not { } journal || journal.Step is "done" or "rolled_back" or "momi_pending")
            return;
        if (journal.Step == "restarting")
        {
            MarkDone(store);
            return;
        }
        Say($"journal found at step {journal.Step}, rolling back");
        store.AddAttempt(journal.Id);
        var why = "the last install was interrupted";
        try
        {
            if (await RollBackAsync(journal, ct) is { } momiProblem)
                why += "; " + momiProblem;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            why = "rollback failed: " + ex.Message;
            Say(why);
        }
        store.WriteStatus("failed", journal.Seq, journal.Version, why: why);
    }

    // ---------------------------------------------------------------- helpers

    /// <summary>Where the mod backup of an update lives: next to mods\, never inside it. Setup.ps1 and Uninstall.ps1 use the same name.</summary>
    public static string BackupDir(string gameDir) => Path.Combine(gameDir, "momi-mp-backup");

    InstallOutcome Fail(StagedUpdate staged, string why)
    {
        Say("failed: " + why);
        var attempts = store.AddAttempt(staged.Id);
        store.WriteStatus("failed", staged.Seq, staged.Version, why: why);
        if (attempts >= RelayLimits.MaxUpdateAttempts)
            store.ClearStaged(staged.Id);
        return new InstallOutcome(InstallResult.Failed, why);
    }

    InstallOutcome Abandon(InstallJournal journal, StagedUpdate staged, string why)
    {
        ClearNew(journal);
        Step(journal, "rolled_back");
        return Fail(staged, why);
    }

    InstallOutcome Defer(InstallJournal journal, string why)
    {
        ClearNew(journal);
        Step(journal, "rolled_back");
        store.WriteStatus("staged", journal.Seq, journal.Version);
        Say("rolled back: " + why);
        return new InstallOutcome(InstallResult.Deferred, why);
    }

    async Task<InstallOutcome> DeferAsync(InstallJournal journal, string why, CancellationToken ct)
    {
        await RollBackAsync(journal, ct);
        store.WriteStatus("staged", journal.Seq, journal.Version);
        Say("rolled back: " + why);
        return new InstallOutcome(InstallResult.Deferred, why);
    }

    async Task<InstallOutcome> FailAsync(InstallJournal journal, StagedUpdate staged, string why, CancellationToken ct)
    {
        try
        {
            if (await RollBackAsync(journal, ct) is { } undo)
                why += "; " + undo;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            why += "; rollback failed: " + ex.Message;
        }
        return Fail(staged, why);
    }

    /// <summary>Rollback used by the restart code when the new relay did not come up.</summary>
    public async Task<string?> RollBackAfterBadRestartAsync(string why, CancellationToken ct)
    {
        if (ReadJournal() is not { Step: "restarting" } journal)
            return null;
        var problem = await RollBackAsync(journal, ct);
        store.AddAttempt(journal.Id);
        store.WriteStatus("failed", journal.Seq, journal.Version, why: why);
        return problem;
    }

    void ClearNew(InstallJournal journal)
    {
        TryDeleteDir(journal.NewDir);
        foreach (var target in new[] { PathsFor(journal).Main, PathsFor(journal).Windowed })
            UpdateStore.TryDelete(target + ".new");
    }

    static void TryDeleteDir(string path)
    {
        try
        {
            if (Directory.Exists(path))
                Directory.Delete(path, recursive: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }

    static bool IsOurMod(string modDir)
    {
        try
        {
            return JsonNode.Parse(File.ReadAllText(Path.Combine(modDir, "manifest.json")))?["name"]?.GetValue<string>() == "Multiplayer";
        }
        catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException or InvalidOperationException) { return false; }
    }

    static bool CanWrite(string dir)
    {
        try
        {
            Directory.CreateDirectory(dir);
            var probe = Path.Combine(dir, $".write-test-{Environment.ProcessId}");
            File.WriteAllText(probe, "x");
            File.Delete(probe);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return false; }
    }
}
