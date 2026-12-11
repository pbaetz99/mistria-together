using System.IO.Compression;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Update;

public enum ExtResult { Nothing, Same, Installed, Foreign, Deferred, NoPin, NoNetwork, Invalid, Failed, GaveUp }

/// <summary>
/// The extension package that rides in the update bundle as mods/Multiplayer/_pkg/MistriaTogetherExt.zip (a zip, not a folder: MOMI reads every
/// folder below the mod, spike S1 10.12.2026). Installs it as its own mod mods/MistriaTogetherExt once the game is closed: unpack beside, old one into
/// the backup folder, rename, MOMI; when MOMI fails the old package (or none) comes back and MOMI runs for that. Every step is journaled (update/ext.json).
/// A package of another name is the player's own (Baukasten) and is never touched. Saves are never touched.
/// </summary>
public sealed partial class ExtPackage(UpdateStore store, Func<string?> findGame, IGameProbe game, IMomiRunner momi, IFileSwap? swap = null, Action<string>? log = null)
{
    public const string Name = "MistriaTogetherExt";
    const string BackupName = Name + ".bak";
    const string NewName = "." + Name + ".new";
    // Data only. What the package holds today; a new kind of file in mod-ext/ is refused until it is named here (a test packs the real mod-ext/).
    static readonly string[] DataEndings = [".json", ".toml", ".png", ".tmx", ".tsx", ".mist"];
    const string BaukastenMark = "BAUKASTEN.txt";   // every package the Baukasten builds carries it; the shipped one does not
    static readonly JsonSerializerOptions Web = new(JsonSerializerDefaults.Web);
    readonly IFileSwap _swap = swap ?? new FileSwap();
    readonly Action<string> _log = log ?? (text => Logging.RelayLogger.Info("[UPDATE] ext: " + text));
    bool _undoSaid;

    sealed record Plan(IReadOnlyList<(string Path, long Size, string Sha)> Files, string Tree, string Kennung);

    static string ModsDir(string gameDir) => Path.Combine(gameDir, "mods");
    static string ExtDir(string gameDir) => Path.Combine(ModsDir(gameDir), Name);
    static string NewDir(string gameDir) => Path.Combine(ModsDir(gameDir), NewName);
    static string BackupOf(string gameDir) => Path.Combine(UpdateInstaller.BackupDir(gameDir), BackupName);
    static string ZipOf(string gameDir) => Path.Combine(ModsDir(gameDir), "Multiplayer", "_pkg", Name + ".zip");

    // ---------------------------------------------------------------- the zip

    /// <summary>Null = fine. Reads every entry once: names that are plain data on Windows and Linux, no code, sizes as declared, the header and the manifest present.</summary>
    static string? Read(string zipPath, out Plan? plan)
    {
        plan = null;
        try
        {
            using var zip = ZipFile.OpenRead(zipPath);
            var entries = zip.Entries.Where(e => !e.FullName.EndsWith('/')).ToList();
            if (entries.Count is < 1 or > UpdateBundle.MaxFiles || entries.Any(e => e.Length > RelayLimits.MaxUpdateBundleBytes) || entries.Sum(e => e.Length) > RelayLimits.MaxUpdateBundleBytes)
                return "the package has no files or too many or too big";
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var files = new List<(string, long, string)>();
            string? manifest = null, header = null;
            foreach (var entry in entries.OrderBy(e => e.FullName, StringComparer.Ordinal))
            {
                if (!UpdateBundle.IsAllowedPath(UpdateBundle.ModPrefix + entry.FullName) || !DataEndings.Contains(System.IO.Path.GetExtension(entry.FullName), StringComparer.OrdinalIgnoreCase))
                    return $"entry not allowed: {entry.FullName}";
                if (!seen.Add(entry.FullName))
                    return $"entry twice: {entry.FullName}";
                using var sink = entry.FullName is "manifest.json" or HeaderPath ? new MemoryStream() : null;
                using var input = entry.Open();
                if (CopyHashed(input, sink, entry.Length, out var sha) is { } wrong)
                    return $"{wrong}: {entry.FullName}";
                files.Add((entry.FullName, entry.Length, sha));
                if (sink is not null)
                    (entry.FullName == "manifest.json" ? ref manifest : ref header) = System.Text.Encoding.UTF8.GetString(sink.ToArray());
            }
            if (!NameIsOurs(manifest) || KennungIn(header) is not { } kennung)
                return "manifest.json or fiddle/mt_ext/paket.toml is missing or does not name an extension package";
            plan = new Plan(files, UpdateBundle.ModTree(files.Select(f => (f.Item1, f.Item3))), kennung);
            return null;
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            return "the package cannot be read: " + ex.Message;
        }
    }

    const string HeaderPath = "fiddle/mt_ext/paket.toml";

    /// <summary>Copies at most <paramref name="size"/> bytes and says whether the entry held exactly that (a zip header can lie about its size).</summary>
    static string? CopyHashed(Stream input, Stream? sink, long size, out string sha)
    {
        using var hash = System.Security.Cryptography.IncrementalHash.CreateHash(System.Security.Cryptography.HashAlgorithmName.SHA256);
        var buffer = new byte[81920];
        long total = 0;
        int got;
        while ((got = input.Read(buffer, 0, buffer.Length)) > 0)
        {
            total += got;
            if (total > size)
                break;
            hash.AppendData(buffer, 0, got);
            sink?.Write(buffer, 0, got);
        }
        sha = Convert.ToHexStringLower(hash.GetHashAndReset());
        return total == size ? null : "size differs from the header";
    }

    static bool NameIsOurs(string? manifestJson)
    {
        try
        {
            return manifestJson is not null && JsonNode.Parse(manifestJson)?["name"]?.GetValue<string>() == Name;
        }
        catch (Exception ex) when (ex is JsonException or InvalidOperationException) { return false; }
    }

    static string? KennungIn(string? toml) => toml is not null && Kennung().Match(toml) is { Success: true } m ? m.Groups[1].Value : null;

    [GeneratedRegex(@"^\s*name\s*=\s*""([a-z0-9_]{1,32})""\s*(#.*)?$", RegexOptions.Multiline)]
    private static partial Regex Kennung();

    /// <summary>
    /// The folder is the shipped package: manifest and header agree on the name, and it is not one the Baukasten built (the Baukasten's default name is the
    /// shipped one's, "slice1", so the name alone cannot tell them apart). Anything else in mods\MistriaTogetherExt is the player's own.
    /// </summary>
    static bool IsOurs(string dir, string kennung)
    {
        try
        {
            return !File.Exists(Path.Combine(dir, BaukastenMark)) && NameIsOurs(File.ReadAllText(Path.Combine(dir, "manifest.json"))) && KennungIn(File.ReadAllText(Path.Combine(dir, "fiddle", "mt_ext", "paket.toml"))) == kennung;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return false; }
    }

    static void Extract(string zipPath, Plan plan, string target)
    {
        using var zip = ZipFile.OpenRead(zipPath);
        foreach (var (path, size, sha) in plan.Files)
        {
            var file = System.IO.Path.Combine(target, path.Replace('/', System.IO.Path.DirectorySeparatorChar));
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(file)!);
            using var input = zip.GetEntry(path)!.Open();
            string? wrong;
            string got;
            using (var sink = new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                wrong = CopyHashed(input, sink, size, out got);
            if (wrong is not null || got != sha)
                throw new InvalidDataException($"{path} changed while it was unpacked");
        }
    }

    // ---------------------------------------------------------------- journal and the MOMI pin

    JsonObject? Journal => store.ReadJson(store.ExtJournalFile);

    static bool Open(JsonObject? journal) => journal?["step"]?.ToString() is "extracting" or "swapping" or "momi";

    bool Write(string step, string tree, bool hadOld) =>
        store.WriteJson(store.ExtJournalFile, new JsonObject { ["step"] = step, ["tree"] = tree, ["hadOld"] = hadOld });

    /// <summary>The MOMI the last finished install ran with (the signed bundle named it). Without it there is nothing to trust to run.</summary>
    BundleMomi? PinOf()
    {
        if (store.ReadJson(store.JournalFile) is not { } node || node["step"]?.ToString() != "done")
            return null;
        try
        {
            return node["momi"].Deserialize<BundleMomi>(Web) is { } pin && UpdateBundle.MomiAcceptable(pin) ? pin : null;
        }
        catch (Exception ex) when (ex is JsonException or InvalidOperationException or ArgumentNullException) { return null; }
    }

    void Say(string text) => _log(text);

    // ---------------------------------------------------------------- install

    /// <summary>One look: installs or updates the package when the bundle brought one that differs. The caller makes sure the game has been closed for a while.</summary>
    public async Task<ExtResult> SyncAsync(CancellationToken ct)
    {
        if (findGame() is not { } gameDir)
            return ExtResult.Nothing;
        if (Open(Journal))
            return await RecoverAsync(ct) ? ExtResult.Nothing : ExtResult.Deferred;
        if (!File.Exists(ZipOf(gameDir)) || File.Exists(store.NoExtFile))
            return ExtResult.Nothing;
        if (Read(ZipOf(gameDir), out var plan) is { } bad)
        {
            Say("not installed: " + bad);
            return ExtResult.Invalid;
        }
        var ext = ExtDir(gameDir);
        var hadOld = Directory.Exists(ext);
        if (hadOld)
        {
            if (UpdateInstaller.IsLink(ext) || !IsOurs(ext, plan!.Kennung))
            {
                Say($"mods\\{Name} is not ours (another package name, or not a package); left alone");
                return ExtResult.Foreign;
            }
            if (UpdateBundle.ModTreeOfFolder(ext) == plan.Tree)
                return ExtResult.Same;
        }
        if (store.Attempts("ext-" + plan!.Tree) >= RelayLimits.MaxUpdateAttempts)
        {
            Say("gave up on this package after several failed tries; run Setup again to bring it in");
            return ExtResult.GaveUp;
        }
        if (game.Running())
            return ExtResult.Deferred;
        if (PinOf() is not { } pin)
        {
            Say("waits: no finished update here that names MOMI (Setup.bat brings the package in)");
            return ExtResult.NoPin;
        }
        if (!momi.IsReady(pin) && await momi.DownloadAsync(pin, ct) is { } downloadProblem)
        {
            // No network is a wait; anything else (wrong checksum, too big) is a failed try, or it would be downloaded again every minute.
            if (downloadProblem.StartsWith(MomiRunner.DownloadFailed, StringComparison.Ordinal))
            {
                Say("waits: " + downloadProblem);
                return ExtResult.NoNetwork;
            }
            store.AddAttempt("ext-" + plan.Tree);
            return Failed(downloadProblem);
        }
        return await InstallAsync(gameDir, plan, pin, hadOld, ct);
    }

    async Task<ExtResult> InstallAsync(string gameDir, Plan plan, BundleMomi pin, bool hadOld, CancellationToken ct)
    {
        var (ext, fresh, backup) = (ExtDir(gameDir), NewDir(gameDir), BackupOf(gameDir));
        if (UpdateInstaller.IsLink(UpdateInstaller.BackupDir(gameDir)) || UpdateInstaller.IsLink(fresh) || UpdateInstaller.IsLink(backup))
            return Failed("a folder it needs is a link");
        if (!Write("extracting", plan.Tree, hadOld))
            return Failed("the extension journal cannot be written");
        try
        {
            UpdateInstaller.TryDeleteDir(fresh);
            if (Directory.Exists(fresh)) // a file held by a virus scanner: what is left there would be built into the package
                throw new IOException("a leftover folder could not be removed: " + NewName);
            Extract(ZipOf(gameDir), plan, fresh);
        }
        catch (Exception ex) when (ex is InvalidDataException or IOException or UnauthorizedAccessException)
        {
            UpdateInstaller.TryDeleteDir(fresh);
            Write("rolled_back", plan.Tree, hadOld);
            return Failed("could not unpack: " + ex.Message);
        }
        if (game.Running())
            return Defer(gameDir, plan, hadOld);
        UpdateInstaller.TryDeleteDir(backup);
        store.AddAttempt("ext-" + plan.Tree); // counted from here: a game that showed up while unpacking costs no try
        if (Directory.Exists(backup) || !Write("swapping", plan.Tree, hadOld))
        {
            UpdateInstaller.TryDeleteDir(fresh);
            Write("rolled_back", plan.Tree, hadOld);
            return Failed("an old backup could not be removed, or the journal cannot be written");
        }
        try
        {
            Directory.CreateDirectory(UpdateInstaller.BackupDir(gameDir));
            if (hadOld)
                _swap.Move(ext, backup);
            if (game.Running())
                return await UndoAsync(gameDir, plan.Tree, hadOld, "swapping", ct) ? ExtResult.Deferred : ExtResult.Failed;
            _swap.Move(fresh, ext);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            await UndoAsync(gameDir, plan.Tree, hadOld, "swapping", ct);
            return Failed("could not swap the package folder: " + ex.Message);
        }
        if (game.Running())
            return await UndoAsync(gameDir, plan.Tree, hadOld, "swapping", ct) ? ExtResult.Deferred : ExtResult.Failed;
        if (!Write("momi", plan.Tree, hadOld))
        {
            await UndoAsync(gameDir, plan.Tree, hadOld, "swapping", ct);
            return Failed("the extension journal cannot be written");
        }
        var problem = await momi.RunAsync(pin, gameDir, Path.Combine(store.Root, "momi-ext.log"), ct);
        if (problem is not null)
        {
            var undone = await UndoAsync(gameDir, plan.Tree, hadOld, "momi", ct);
            Failed("MOMI: " + problem);
            return undone ? ExtResult.Failed : ExtResult.Deferred; // not undone yet: the journal stays open and the next look finishes it
        }
        Write("done", plan.Tree, hadOld);
        UpdateInstaller.TryDeleteDir(backup);
        Say($"package installed ({plan.Kennung})");
        return ExtResult.Installed;
    }

    ExtResult Failed(string why)
    {
        Say("failed: " + why);
        return ExtResult.Failed;
    }

    ExtResult Defer(string gameDir, Plan plan, bool hadOld)
    {
        UpdateInstaller.TryDeleteDir(NewDir(gameDir));
        Write("rolled_back", plan.Tree, hadOld);
        Say("waits: the game started");
        return ExtResult.Deferred;
    }

    // ---------------------------------------------------------------- undo

    void Park(string dir, string parked, string gameDir)
    {
        UpdateInstaller.TryDeleteDir(parked);
        Directory.CreateDirectory(UpdateInstaller.BackupDir(gameDir));
        _swap.Move(dir, parked);
        UpdateInstaller.TryDeleteDir(parked);
    }

    /// <summary>At relay start: undoes an install the last run left half done. True when nothing is left open.</summary>
    public async Task<bool> RecoverAsync(CancellationToken ct)
    {
        if (Journal is not { } journal || !Open(journal))
            return true;
        if (findGame() is not { } gameDir)
            return false;
        var (tree, hadOld) = (journal["tree"]?.ToString() ?? "", journal["hadOld"] is JsonValue flag && flag.TryGetValue<bool>(out var was) && was);
        if (!_undoSaid)
            Say($"journal found at step {journal["step"]}, rolling back");
        _undoSaid = true;
        return await UndoAsync(gameDir, tree, hadOld, journal["step"]!.ToString(), ct);
    }

    /// <summary>Puts the old package (or none) back; MOMI runs again when it had run or may have. False when that has to wait (the game runs, MOMI failed).</summary>
    async Task<bool> UndoAsync(string gameDir, string tree, bool hadOld, string step, CancellationToken ct)
    {
        var (ext, backup, parked) = (ExtDir(gameDir), BackupOf(gameDir), Path.Combine(UpdateInstaller.BackupDir(gameDir), Name + ".failed"));
        UpdateInstaller.TryDeleteDir(NewDir(gameDir));
        try
        {
            if (UpdateInstaller.IsLink(backup) || UpdateInstaller.IsLink(parked))
                throw new IOException("a backup folder is a link");
            // What stands in mods\ is ours to remove only when it is what this journal installed; a folder she changed since stays.
            // Removed by a rename, not in place: a delete that stops halfway (a file held by a virus scanner) would leave a broken package behind.
            var oursNow = Directory.Exists(ext) && !UpdateInstaller.IsLink(ext) && !File.Exists(Path.Combine(ext, BaukastenMark)) && UpdateBundle.ModTreeOfFolder(ext) == tree;
            if (hadOld && Directory.Exists(backup))
            {
                if (oursNow)
                    Park(ext, parked, gameDir);
                if (!Directory.Exists(ext))
                    _swap.Move(backup, ext);
                else
                    Say($"mods\\{Name} is not what was installed; it stays, the old package is in {UpdateInstaller.BackupDir(gameDir)}");
            }
            else if (!hadOld && oursNow)
                Park(ext, parked, gameDir);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Say("could not put the old package back: " + ex.Message);
            return false;
        }
        if (step != "momi")
        {
            Write("rolled_back", tree, hadOld);
            return true;
        }
        if (game.Running() || PinOf() is not { } pin)
            return false; // the journal stays at "momi": the next look runs MOMI for the restored state
        // A MOMI that keeps failing must not be started every minute for ever. Only a run that really starts counts, not a wait.
        if (store.AddAttempt("ext-undo-" + tree) > RelayLimits.MaxUpdateAttempts)
        {
            Write("rolled_back", tree, hadOld);
            Say("the package was put back but MOMI could not rebuild after several tries; giving up (Setup.bat repairs it)");
            return true;
        }
        var problem = await momi.RunAsync(pin, gameDir, Path.Combine(store.Root, "momi-ext-undo.log"), ct);
        if (problem is not null)
        {
            Say("MOMI could not rebuild after the undo: " + problem);
            return false;
        }
        Write("rolled_back", tree, hadOld);
        return true;
    }
}
