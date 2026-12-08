using System.Security.Cryptography;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Legacy;

/// <summary>The files and links one rename attempt changed, so that <see cref="SelfRename.Undo"/> can put every one of them back.</summary>
public sealed record RenamePlan(string OldExe, string NewExe, List<string> NewFiles, List<(string Link, string OldTarget)> Links)
{
    /// <summary>Targets that existed with other content: the old file was moved to <c>target.old</c> and comes back on undo.</summary>
    public List<string> Replaced { get; } = [];
}

/// <summary>
/// A relay that runs under a 4.x file name takes the new names: copies itself, bends the autostart links, and hands over to the copy
/// (plan: plans/rename-mistria-together.md, 3.3). Everything that can fail happens in <see cref="Prepare"/> while the relay still runs; a failure
/// there changes nothing that is left behind. The old exe is never deleted here. At most three attempts, counted before each one.
/// </summary>
public sealed class SelfRename(UpdateStore store, IAutostart autostart, Action<string>? log = null, Func<DateTime>? clock = null)
{
    public const int MaxAttempts = 3;
    public static readonly TimeSpan RetryAfter = TimeSpan.FromMinutes(10), HandoffWait = TimeSpan.FromSeconds(20);
    readonly Action<string> _log = log ?? (text => Logging.RelayLogger.Info("[UPDATE] " + text));
    readonly Func<DateTime> _clock = clock ?? (() => DateTime.UtcNow);
    string CounterFile => Path.Combine(store.Root, "rename.json");

    /// <summary>The counter belongs to the relay version that wrote it: a newer relay (maybe one that fixes the cause) starts at zero.</summary>
    string Version => store.Installed is { } i ? $"{i.Seq}:{i.Version}" : "";

    System.Text.Json.Nodes.JsonNode? Counter() => store.ReadJson(CounterFile) is { } node && node["version"]?.ToString() == Version ? node : null;

    public int Attempts => Counter()?["attempts"] is { } n && n.GetValueKind() == System.Text.Json.JsonValueKind.Number ? n.GetValue<int>() : 0;

    /// <summary>Copies, bends the links, reads them back. Null when it is not time, the tries are used up, or a step failed (then everything is undone).</summary>
    public RenamePlan? Prepare(string exePath)
    {
        var node = Counter();
        var attempts = Attempts;
        if (attempts >= MaxAttempts)
            return null;
        if (node?["last"]?.ToString() is { } last && DateTime.TryParse(last, null, System.Globalization.DateTimeStyles.RoundtripKind, out var at) && _clock() - at < RetryAfter)
            return null;
        // Counted before the attempt: one that kills the relay midway still uses up a try.
        store.WriteJson(CounterFile, new System.Text.Json.Nodes.JsonObject { ["attempts"] = attempts + 1, ["last"] = _clock().ToString("o"), ["version"] = Version });

        var dir = Path.GetDirectoryName(exePath)!;
        var from = RelayExeNames.Old.In(dir);
        var to = RelayExeNames.New.In(dir);
        // The relay keeps its kind: the one with a window becomes the one with a window.
        var windowedRun = Path.GetFileName(exePath).Equals(RelayExeNames.Old.Windowed, StringComparison.OrdinalIgnoreCase);
        var plan = new RenamePlan(exePath, windowedRun ? to.Windowed : to.Main, [], []);
        try
        {
            foreach (var (source, target) in new[] { (from.Main, to.Main), (from.Windowed, to.Windowed) })
                if (File.Exists(source))
                    Place(source, target, plan);
            if (!File.Exists(plan.NewExe))
                throw new IOException("the new exe is not there");
            var wanted = new List<(string Link, string Target)>();
            foreach (var link in autostart.LinksToOldExe(dir)) // a link without a file target (store app, installer link) is not among them
            {
                // The same kind where that exe exists here (a link from another folder may name one this folder never had), else the exe that takes over.
                var same = Path.GetFileName(link.Target).Equals(RelayExeNames.Old.Windowed, StringComparison.OrdinalIgnoreCase) ? to.Windowed : to.Main;
                var target = File.Exists(same) ? same : plan.NewExe;
                plan.Links.Add((link.Path, link.Target)); // listed first: a half done retarget is undone as well
                autostart.Retarget(link.Path, target);
                wanted.Add((link.Path, target));
            }
            var now = autostart.Links();
            foreach (var (link, target) in wanted)
                if (!File.Exists(target) || !now.Any(l => l.Path.Equals(link, StringComparison.OrdinalIgnoreCase) && RelayExeNames.FullPath(l.Target)?.Equals(target, StringComparison.OrdinalIgnoreCase) == true))
                    throw new IOException($"the autostart link {Path.GetFileName(link)} did not take the new target");
            _log($"rename: copy and {plan.Links.Count} autostart link(s) ready (try {attempts + 1} of {MaxAttempts})");
            return plan;
        }
        catch (Exception ex)
        {
            // Any failure (COM errors come in many types) means: stay as we are.
            _log($"rename: not possible this time ({ex.Message})");
            Undo(plan);
            return null;
        }
    }

    /// <summary>Starts the new exe with --renamed and waits for its restart_ok. Without it: process ended by its object, links and files back; false.</summary>
    public async Task<bool> HandoffAsync(RenamePlan plan, string[] args)
    {
        var nonce = UpdateRestart.NewNonce();
        System.Diagnostics.Process? child = null;
        try
        {
            child = UpdateRestart.Start(plan.NewExe, args, nonce, UpdateRestart.RenamedFlag);
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException) { _log($"rename: could not start the new exe: {ex.Message}"); }
        if (child is not null && await UpdateRestart.WaitOkAsync(store, nonce, HandoffWait))
        {
            UpdateStore.TryDelete(CounterFile);
            _log("rename: the relay runs under the new name now");
            return true;
        }
        _log("rename: the new exe did not come up; going back");
        try
        {
            if (child is { HasExited: false })
            {
                child.Kill();
                child.WaitForExit(5000);
            }
        }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        Undo(plan);
        return false;
    }

    /// <summary>
    /// Links back to what they were; then the files this attempt created are deleted and the ones it replaced come back from <c>.old</c>.
    /// If a link could not be put back it may still point to a new file, so nothing is deleted then.
    /// </summary>
    public void Undo(RenamePlan plan)
    {
        var linksBack = true;
        foreach (var (link, target) in plan.Links)
            try
            {
                autostart.Retarget(link, target);
            }
            catch (Exception ex)
            {
                // Failed, but a link that still has its old target (the change never happened) is as good as back.
                var untouched = false;
                try
                {
                    untouched = autostart.Links().Any(l => l.Path.Equals(link, StringComparison.OrdinalIgnoreCase) && l.Target.Equals(target, StringComparison.OrdinalIgnoreCase));
                }
                catch (Exception) { }
                if (!untouched)
                    linksBack = false;
                _log($"rename: could not put {Path.GetFileName(link)} back: {ex.Message}");
            }
        if (!linksBack)
            return;
        foreach (var file in plan.NewFiles)
            UpdateStore.TryDelete(file);
        foreach (var file in plan.Replaced)
            try
            {
                if (File.Exists(file + ".old"))
                    File.Move(file + ".old", file, overwrite: true);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { _log($"rename: could not restore {Path.GetFileName(file)}: {ex.Message}"); }
        var names = RelayExeNames.New.In(Path.GetDirectoryName(plan.OldExe)!);
        UpdateStore.TryDelete(names.Main + ".new"); // a copy that stopped halfway
        UpdateStore.TryDelete(names.Windowed + ".new");
    }

    /// <summary>
    /// Makes <paramref name="target"/> a copy of <paramref name="source"/> and records what changed in <paramref name="plan"/>. Equal content: untouched.
    /// A target that is newer than the source stays as it is (the older exe never pushes out a newer one). Other content: the old file is kept as <c>.old</c>.
    /// </summary>
    static void Place(string source, string target, RenamePlan plan)
    {
        var exists = File.Exists(target);
        if (exists && File.GetLastWriteTimeUtc(target) > File.GetLastWriteTimeUtc(source))
            return;
        var part = target + ".new";
        File.Copy(source, part, overwrite: true);
        if (exists && Hash(target) == Hash(part))
        {
            File.Delete(part);
            return;
        }
        if (exists)
        {
            File.Move(target, target + ".old", overwrite: true);
            plan.Replaced.Add(target);
        }
        else
            plan.NewFiles.Add(target);
        File.Move(part, target, overwrite: true);
    }

    static string Hash(string path)
    {
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        return Convert.ToHexString(SHA256.HashData(stream));
    }
}
