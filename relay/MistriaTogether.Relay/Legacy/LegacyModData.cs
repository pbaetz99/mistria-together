namespace MistriaTogether.Relay.Legacy;

/// <summary>What one <see cref="LegacyModData.Run"/> found. OldFolder: the 4.x folder is still there; InSync: every file in it has a new twin that is not older.</summary>
public sealed record LegacyCopyResult(bool OldFolder, int Copied, int Pulled, int Failed)
{
    public bool InSync => Failed == 0;
}

/// <summary>
/// Copies what the mod itself did not take over from the 4.x mod data folder to the new one (plan: plans/rename-mistria-together.md, 2.3).
/// A missing target is copied. An old file that is NEWER than its twin means 4.x was played after the copy: the old one is taken and the
/// previous new one stays next to it as "name.pre-time". The age alone is not trusted: the game rewrites its config and its save files
/// whenever it starts, so a 5.x start before the first round makes an untouched copy look newer than the 4.x change. The relay therefore
/// remembers the content it last saw in sync (<see cref="StateFile"/>); a 4.x file that differs from that content, next to a new file
/// that still has it, is a 4.x change the new side never made, and wins whatever the ages say. Run never deletes (only <see cref="DeleteOld"/> does), and logs
/// are not copied. Runs only in the background, only while the game is closed; safe to run again.
/// </summary>
public static class LegacyModData
{
    public const string NewFolder = "mistria_together";
    public const string StateFile = ".legacy-sync.json"; // file name -> SHA-256 of the content both folders last had; "old:" + file name -> the 4.x file as last seen
    const string OldKey = "old:";
    const long HashLimit = 4 << 20; // shortcut: a bigger file never takes the content rule (mod data is a few KB), only the age rule
    static readonly TimeSpan Tolerance = TimeSpan.FromSeconds(2); // FAT keeps even seconds

    /// <summary><paramref name="dataRoot"/> is the folder that holds mod_data (the parent of the mp folder).</summary>
    public static LegacyCopyResult Run(string dataRoot, Func<DateTime>? now = null, Action<string>? log = null)
    {
        var modData = Path.Combine(dataRoot, "mod_data");
        var oldDir = Path.Combine(modData, LegacyNames.ModDataFolder);
        var newDir = Path.Combine(modData, NewFolder);
        if (!Directory.Exists(oldDir))
            return new LegacyCopyResult(false, 0, 0, 0);
        var stamp = (now ?? (() => DateTime.UtcNow))().ToString("yyyyMMdd-HHmmss");
        int copied = 0, pulled = 0, failed = 0;
        var statePath = Path.Combine(newDir, StateFile);
        var state = ReadState(statePath);
        var dirty = false;
        foreach (var source in Directory.EnumerateFiles(oldDir, "*", SearchOption.AllDirectories))
        {
            var rel = Path.GetRelativePath(oldDir, source);
            if (rel.StartsWith("logs" + Path.DirectorySeparatorChar, StringComparison.Ordinal) || source.EndsWith(".tmp", StringComparison.OrdinalIgnoreCase))
                continue;
            // The config is the one file named after the mod: <old>/<old>.json becomes <new>/<new>.json (and .json.bak).
            if (rel.StartsWith(LegacyNames.ModDataFolder + ".json", StringComparison.Ordinal))
                rel = NewFolder + rel[LegacyNames.ModDataFolder.Length..];
            var target = Path.Combine(newDir, rel);
            try
            {
                if (!File.Exists(target))
                {
                    var copy = CopyAcross(source, target);
                    copied++;
                    dirty |= Remember(state, rel, copy) | Remember(state, OldKey + rel, copy);
                    log?.Invoke($"took over {rel}");
                }
                else
                {
                    var byAge = File.GetLastWriteTimeUtc(source) - File.GetLastWriteTimeUtc(target) > Tolerance;
                    string? mine = null, theirs = null;
                    var byContent = false;
                    if (!byAge)
                    {
                        (mine, theirs) = (Hash(source), Hash(target));
                        if (mine is not null && mine == theirs)
                            dirty |= Remember(state, rel, mine);
                        else // only a 4.x file that changed since the round before counts: an old value the new side wrote back must not win
                            byContent = mine is not null && theirs is not null && state.TryGetValue(rel, out var known) && known == theirs
                                && !(state.TryGetValue(OldKey + rel, out var seen) && seen == mine);
                    }
                    if (byAge || byContent)
                    {
                        File.Move(target, $"{target}.pre-{stamp}", overwrite: true);
                        var copy = CopyAcross(source, target);
                        pulled++;
                        dirty |= Remember(state, rel, copy) | Remember(state, OldKey + rel, copy);
                        log?.Invoke(byAge
                            ? $"4.x changed {rel} later; took the newer one (the other is kept as .pre-{stamp})"
                            : $"4.x changed {rel} after the last copy and the new file was not changed since; took the 4.x one (the other is kept as .pre-{stamp})");
                    }
                    else if (theirs is not null)
                        dirty |= Remember(state, OldKey + rel, mine); // seen only once decided: an unreadable target or a failed move leaves the 4.x file undecided for the next round
                }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                failed++; // the mod or the game holds it right now: the next round tries again
                log?.Invoke($"could not take over {rel}: {ex.Message}");
            }
        }
        if (dirty)
            WriteState(statePath, state);
        return new LegacyCopyResult(true, copied, pulled, failed);
    }

    /// <summary>
    /// Step A (plan 2.3 point 3): removes the 4.x folder only when every file in it has a twin in the new folder with the same content or a
    /// write time that is not older; its logs (*.log*) and half writes (.tmp) need none. Anything else, a link anywhere (the folder itself
    /// included, on either side) or a file of unknown kind keeps the whole folder. True when it was removed. The caller makes sure the game is closed.
    /// </summary>
    public static bool DeleteOld(string dataRoot, Action<string>? log = null)
    {
        var modData = Path.Combine(dataRoot, "mod_data");
        var oldDir = Path.Combine(modData, LegacyNames.ModDataFolder);
        var newDir = Path.Combine(modData, NewFolder);
        if (!Directory.Exists(oldDir) || IsLink(new DirectoryInfo(modData)) || IsLink(new DirectoryInfo(oldDir)) || IsLink(new DirectoryInfo(newDir)))
            return false;
        var pending = new Stack<string>([oldDir]);
        while (pending.TryPop(out var dir))
            foreach (var entry in new DirectoryInfo(dir).EnumerateFileSystemInfos())
            {
                if (IsLink(entry))
                    return Keep(log, $"{entry.FullName} is a link");
                if (entry is DirectoryInfo sub)
                {
                    pending.Push(sub.FullName);
                    continue;
                }
                var rel = Path.GetRelativePath(oldDir, entry.FullName);
                if (rel.EndsWith(".tmp", StringComparison.OrdinalIgnoreCase))
                    continue;
                if (rel.StartsWith("logs" + Path.DirectorySeparatorChar, StringComparison.Ordinal))
                {
                    if (!entry.Name.Contains(".log", StringComparison.OrdinalIgnoreCase))
                        return Keep(log, $"{rel} is not a log");
                    continue;
                }
                if (rel.StartsWith(LegacyNames.ModDataFolder + ".json", StringComparison.Ordinal))
                    rel = NewFolder + rel[LegacyNames.ModDataFolder.Length..];
                var twin = Path.Combine(newDir, rel);
                if (!File.Exists(twin))
                    return Keep(log, $"{rel} has no copy yet");
                for (var at = twin; at.Length > newDir.Length; at = Path.GetDirectoryName(at)!) // a linked twin could be the old file itself
                    if (IsLink(File.Exists(at) ? new FileInfo(at) : new DirectoryInfo(at)))
                        return Keep(log, $"the copy of {rel} goes through a link");
                if (File.GetLastWriteTimeUtc(entry.FullName) - File.GetLastWriteTimeUtc(twin) > Tolerance
                    && (Hash(entry.FullName) is not { } mine || mine != Hash(twin)))
                    return Keep(log, $"{rel} is newer than its copy");
            }
        try
        {
            Directory.Delete(oldDir, recursive: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return Keep(log, ex.Message); // what is left still passes the same check next round
        }
        log?.Invoke("old 4.x mod data folder removed (every file had an up-to-date copy)");
        return true;
    }

    static bool IsLink(FileSystemInfo info) => info.Exists && (info.LinkTarget is not null || info.Attributes.HasFlag(FileAttributes.ReparsePoint));

    static bool Keep(Action<string>? log, string why)
    {
        log?.Invoke($"old 4.x mod data folder kept: {why}");
        return false;
    }

    static bool Remember(Dictionary<string, string> state, string rel, string? hash)
    {
        if (hash is null || (state.TryGetValue(rel, out var known) && known == hash))
            return false;
        state[rel] = hash;
        return true;
    }

    /// <summary>Null when the file is gone, locked or too big: the content rule then does not apply and the age decides. Opens like the game does (it may be writing).</summary>
    static string? Hash(string path)
    {
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            return stream.Length > HashLimit ? null : Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(stream));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
    }

    static Dictionary<string, string> ReadState(string path)
    {
        try
        {
            return System.Text.Json.JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(path)) ?? [];
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Text.Json.JsonException) { return []; }
    }

    static void WriteState(string path, Dictionary<string, string> state)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, System.Text.Json.JsonSerializer.Serialize(state));
            File.Move(tmp, path, overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { } // only a shortcut for the next round; the age rule still holds
    }

    /// <summary>Via a .tmp next to the target and a rename that never overwrites, so a half copy is never read and a file the mod just wrote wins. Returns the hash of what was copied (read from the copy, not from the files a running game may change).</summary>
    static string? CopyAcross(string source, string target)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(target)!);
        var tmp = target + ".tmp";
        File.Copy(source, tmp, overwrite: true);
        File.SetLastWriteTimeUtc(tmp, File.GetLastWriteTimeUtc(source)); // the age travels with the file: it decides who is newer next time
        try
        {
            var hash = Hash(tmp);
            File.Move(tmp, target, overwrite: false);
            return hash;
        }
        catch
        {
            File.Delete(tmp);
            throw;
        }
    }
}
