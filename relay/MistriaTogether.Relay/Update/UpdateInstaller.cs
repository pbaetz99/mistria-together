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
    static readonly string[] OpenSteps = ["extracting", "mod_swapping", "mod_swapped", "momi_running", "momi_done", "exe_swapping", "restarting", "momi_pending"];
    bool _legacy;   // the journal in hand is the one from the data folder (an install the 5.5.2 relay began)
    bool _waitSaid;

    string JournalHome => _legacy ? store.LegacyJournalFile : store.JournalFile;

    /// <summary>
    /// The journal another run left behind, or null. Nothing in an unfinished one is taken as read: the game folder is the one found
    /// now, the folders are the ones this code chooses for that game folder and those counters, the exe is one of ours next to the
    /// running one. A journal that says otherwise is put aside as install.json.bad, and nothing is deleted, moved or started for it.
    /// </summary>
    InstallJournal? ReadJournal()
    {
        if (store.ReadJournal(out _legacy) is not { } node)
            return null;
        InstallJournal? journal;
        try
        {
            journal = node.Deserialize<InstallJournal>(JournalJson);
        }
        catch (JsonException) { journal = null; }
        if (journal is { Step: "done" or "rolled_back" })
            return journal; // finished: nothing is done with it
        if (journal is null)
            return PutAside(JournalHome, "it cannot be read");
        if (findGame() is not { } gameDir)
        {
            if (!_waitSaid)
                Say("an unfinished install is in the journal, but the game folder was not found; it waits until it is");
            _waitSaid = true;
            return null;
        }
        return Mismatch(journal, gameDir, out var own) is { } why ? PutAside(JournalHome, why) : own;
    }

    /// <summary>Null when the journal fits this install; <paramref name="own"/> then holds every path as computed here, none as written in the file.</summary>
    string? Mismatch(InstallJournal journal, string gameDir, out InstallJournal own)
    {
        var newDir = NewDirOf(gameDir, journal.Seq);
        var backup = BackupOf(gameDir, journal.OldSeq);
        var exe = string.IsNullOrEmpty(journal.Exe) ? exePath : journal.Exe;
        var ownDir = Path.GetDirectoryName(exePath)!;
        own = journal with { GameDir = gameDir, NewDir = newDir, Backup = journal.Backup is null ? null : backup, Exe = Path.Combine(ownDir, Path.GetFileName(exe)) };
        if (!UpdateIds.IsId(journal.Id) || journal.Seq < 1 || journal.OldSeq < 0 || !UpdateIds.IsVersion(journal.Version) || !OpenSteps.Contains(journal.Step))
            return "it is not complete";
        if (!SamePath(journal.GameDir, gameDir))
            return "it names another game folder";
        if (!SamePath(journal.NewDir, newDir))
            return "it names another folder for the new mod";
        if (journal.Backup is not null && !SamePath(journal.Backup, backup))
            return "it names another backup folder";
        if (!IsRelayExe(exe) || !SamePath(Path.GetDirectoryName(exe), ownDir))
            return "it names another program";
        if (IsLink(newDir) || IsLink(backup) || IsLink(BackupDir(gameDir)))
            return "a folder it names is a link";
        if (journal.Backup is not null && Directory.Exists(backup) && !IsOurMod(backup))
            return "its backup is not the Multiplayer mod";
        return null;
    }

    static bool SamePath(string? a, string? b) =>
        RelayExeNames.FullPath(a ?? "") is { } x && RelayExeNames.FullPath(b ?? "") is { } y
        && Path.TrimEndingDirectorySeparator(x).Equals(Path.TrimEndingDirectorySeparator(y), OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal);

    /// <summary>A symbolic link or junction (also one that points nowhere). What cannot be looked at counts as one: it is not touched.</summary>
    internal static bool IsLink(string path)
    {
        try
        {
            var info = new DirectoryInfo(path);
            return info.LinkTarget is not null || (info.Exists && info.Attributes.HasFlag(FileAttributes.ReparsePoint));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return true; }
    }

    InstallJournal? PutAside(string file, string why)
    {
        try
        {
            File.Move(file, file + ".bad", overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { UpdateStore.TryDelete(file); }
        Say($"the install journal {Path.GetFileName(file)} is not believed ({why}); it is put aside as {Path.GetFileName(file)}.bad, nothing was deleted, moved or started");
        return null;
    }

    const string NoJournal = "the install journal cannot be written (install.json next to the relay exe)";

    /// <summary>
    /// A step written before something is changed: null when the journal cannot be written. Then nothing may be changed, a rollback or a crash
    /// recovery could not find out where the install stood.
    /// </summary>
    InstallJournal? Advance(InstallJournal journal, string step)
    {
        var next = journal with { Step = step };
        // A journal from the data folder goes back there: the 5.5.2 relay, when it is the one in place again, reads it there.
        return store.WriteJson(JournalHome, (JsonObject)JsonSerializer.SerializeToNode(next, JournalJson)!) ? next : null;
    }

    /// <summary>A step where nothing is left to change (rollback, final marks): the write is tried, a failure is logged by the store.</summary>
    InstallJournal Step(InstallJournal journal, string step) => Advance(journal, step) ?? journal with { Step = step };

    /// <summary>
    /// Called by the new relay once it runs (restart_ok written): the install is final. Its own journal, and the one in the data
    /// folder when the 5.5.2 relay installed this relay; only that one word is changed.
    /// </summary>
    public static void MarkDone(UpdateStore store)
    {
        foreach (var file in new[] { store.JournalFile, store.LegacyJournalFile }.Distinct())
            if (store.ReadJson(file) is { } node && node["step"]?.ToString() == "restarting")
            {
                node["step"] = "done";
                store.WriteJson(file, node);
            }
    }

    // ---------------------------------------------------------------- install

    public async Task<InstallOutcome> InstallAsync(StagedUpdate staged, CancellationToken ct)
    {
        if (game.Running())
            return new InstallOutcome(InstallResult.Deferred, "the game is running");
        SeedIfIdle(); // before the counter is read: a number a mod put in the data folder must not decide
        var bundle = store.StagedBundle(staged.Id);

        // P0: checks. Nothing is touched until all of them pass.
        if (!IsRelayExe(exePath))
            return Fail(staged, $"this relay runs as {Path.GetFileName(exePath)}; only the relay exe replaces itself");
        if (UpdateBundle.VerifyFile(bundle, publicKey, out var header) is { } bad)
            return Fail(staged, "the staged bundle is not valid: " + bad);
        var manifest = header!.Manifest;
        if (manifest.Seq != staged.Seq)
            return Fail(staged, "the staged bundle is not the one that was announced");
        if (findGame() is not { } gameDir)
            return Fail(staged, "Fields of Mistria was not found (start the relay with --game-dir <folder>)");
        var modsDir = Path.Combine(gameDir, "mods");
        var modDir = Path.Combine(modsDir, "Multiplayer");
        if (!IsOurMod(modDir))
            return Fail(staged, "mods\\Multiplayer is missing or is not the Multiplayer mod (run Setup first)");
        var modChanged = UpdateBundle.ModTreeOfFolder(modDir) != manifest.ModTree;
        var needMomi = (modChanged || manifest.DryRun) && !momi.IsReady(manifest.Momi);
        var needed = 2 * new FileInfo(bundle).Length + Margin + (needMomi ? Margin : 0);
        foreach (var dir in new[] { modsDir, Path.GetDirectoryName(exePath)!, store.Root, store.Safe }) // Safe: the journal and the counter live there
            if (!CanWrite(dir))
                return Fail(staged, $"cannot write to {dir}");
        // Only now: the earlier failures name their own cause (no game folder, no write access). What counts as installed is the relay's own counter.
        if (store.Safe != store.Root && !store.Seeded)
            return Fail(staged, "this relay has no installed counter of its own yet (the counter in the data folder names another mod, or the file cannot be written); Setup repairs it");
        if (manifest.Seq <= store.InstalledSeq)
            return Fail(staged, "the staged bundle is not newer than what is installed");
        if (_free(modsDir) < needed || _free(store.Root) < needed)
            return Fail(staged, "not enough free disk space");
        Say($"preflight ok (write access exe/mods/update), installing seq {manifest.Seq}{(manifest.DryRun ? " (dry run)" : "")}");

        _legacy = false; // this install's journal is our own
        var journal = new InstallJournal(staged.Id, manifest.Seq, manifest.Version, "extracting", store.InstalledSeq,
            store.Installed?.Version ?? "", store.Installed?.Id ?? "", gameDir, exePath, null, NewDirOf(gameDir, manifest.Seq),
            modChanged, manifest.Momi);
        if (Advance(journal, "extracting") is not { } started)
            return Fail(staged, NoJournal);
        journal = started;
        if (!manifest.DryRun)
            store.WriteStatus("installing", manifest.Seq, manifest.Version, modChanged);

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
            var backup = BackupOf(gameDir, journal.OldSeq);
            TryDeleteDir(backup); // same name, same version as the working mod; older backups stay until the swap worked
            // A leftover that would not go (held by a virus scanner) must stop us before the journal names it as THE backup:
            // a rollback would put that half-deleted folder over the working mod.
            if (Directory.Exists(backup))
                return Abandon(journal, staged, $"an old backup could not be removed: {Path.GetFileName(backup)}");
            if (Advance(journal with { Backup = backup }, "mod_swapping") is not { } swapping)
                return Abandon(journal, staged, NoJournal);
            journal = swapping;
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
            if (Advance(journal, "mod_swapped") is not { } swapped)
                return await FailAsync(journal, staged, NoJournal, ct); // the rollback puts the backup back
            journal = swapped;
            Say($"mod swapped (backup {Path.GetFileName(backup)})");
            foreach (var dir in new[] { modsDir, backupDir }) // mods\ too: where relays before beta 4 left theirs (MOMI would read them)
                foreach (var old in Directory.GetDirectories(dir, "Multiplayer.bak-*"))
                    if (old != backup)
                        TryDeleteDir(old);

            // P4: MOMI builds the mod into data.win. Not interrupted when the game starts meanwhile.
            if (game.Running())
                return await DeferAsync(journal, "the game started", ct);
            if (Advance(journal, "momi_running") is not { } running)
                return await FailAsync(journal, staged, NoJournal, ct);
            journal = running;
            var logFile = Path.Combine(store.Root, $"momi-{manifest.Seq}.log");
            var problem = await momi.RunAsync(manifest.Momi, gameDir, logFile, ct);
            gameStarted = game.Running();
            if (problem is not null)
                return await FailAsync(journal, staged, problem, ct);
            if (Advance(journal, "momi_done") is not { } built)
                return await FailAsync(journal, staged, NoJournal, ct); // MOMI ran: the rollback runs it again for the old mod
            journal = built;
            Say("MOMI ok (compile gate OK, mods installed)" + (gameStarted ? "; the game started meanwhile, restart it once" : ""));
        }

        // P5: swap the relay exe (the running one can be renamed on Windows).
        try
        {
            // Stale .old files go first: once the journal says exe_swapping, a .old is taken to be this install's.
            File.Delete(mainPath + ".old");
            File.Delete(windowedPath + ".old");
            if (Advance(journal, "exe_swapping") is not { } swappingExe)
                return await FailAsync(journal, staged, NoJournal, ct);
            journal = swappingExe;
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
        // Without the "restarting" line a new relay that does not come up could not be rolled back: the exe swap is undone instead.
        if (Advance(journal, "restarting") is null)
            return await FailAsync(journal, staged, NoJournal, ct);
        store.WriteStatus("installed", manifest.Seq, manifest.Version, modChanged, gameStartedDuring: gameStarted);
        store.ClearStaged(staged.Id);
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

    /// <summary>
    /// The MOMI an undo runs. A journal in the data folder has no say in it: there it is the one the signed bundle names, or none.
    /// </summary>
    BundleMomi? MomiFor(InstallJournal journal) =>
        !_legacy ? journal.Momi
        : UpdateBundle.VerifyFile(store.StagedBundle(journal.Id), publicKey, out var header) is null && header!.Manifest.Seq == journal.Seq ? header.Manifest.Momi
        : null;

    async Task<string?> RunPendingMomiAsync(InstallJournal journal, CancellationToken ct)
    {
        if (MomiFor(journal) is not { } pinned)
        {
            Step(journal, "rolled_back");
            const string none = "MOMI was not run for the old mod, its signed bundle is gone (Setup.bat repairs it)";
            Say(none);
            return none;
        }
        var problem = await momi.RunAsync(pinned, journal.GameDir, Path.Combine(store.Root, $"momi-{journal.Seq}-undo.log"), ct);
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
        // Once this relay has state of its own, no relay of ours leaves an unfinished journal in the data folder.
        if (store.Seeded && store.ReadJson(store.LegacyJournalFile)?["step"]?.ToString() is not (null or "done" or "rolled_back"))
            PutAside(store.LegacyJournalFile, "this relay keeps its journal next to its exe");
        await UndoHalfDoneAsync(ct);
        SeedIfIdle();
    }

    /// <summary>With no install under way: takes over the counter of the data folder, once, if it names the installed mod (<see cref="UpdateStore.Seed"/>).</summary>
    void SeedIfIdle()
    {
        if (store.JournalStep is null or "done" or "rolled_back")
            store.Seed(findGame() is { } gameDir ? ModVersionOf(gameDir) : null);
    }

    internal static string? ModVersionOf(string gameDir)
    {
        try
        {
            var node = JsonNode.Parse(File.ReadAllText(Path.Combine(gameDir, "mods", "Multiplayer", "manifest.json")));
            return node?["name"]?.GetValue<string>() == "Multiplayer" ? node["version"]?.GetValue<string>() : null;
        }
        catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException or InvalidOperationException) { return null; }
    }

    async Task UndoHalfDoneAsync(CancellationToken ct)
    {
        if (ReadJournal() is not { } journal || journal.Step is "done" or "rolled_back" or "momi_pending")
            return;
        // The counter already at the journal's: both exes were swapped and only the last journal line is missing. Nothing is turned back.
        if (journal.Step == "restarting" || store.InstalledSeq >= journal.Seq)
        {
            Step(journal, "done");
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

    // The only two folders an install creates; a journal read back must name exactly these.
    static string NewDirOf(string gameDir, long seq) => Path.Combine(gameDir, "mods", $".Multiplayer.new-{seq}");
    static string BackupOf(string gameDir, long oldSeq) => Path.Combine(BackupDir(gameDir), $"Multiplayer.bak-{oldSeq}");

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

    internal static void TryDeleteDir(string path)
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
