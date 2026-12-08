namespace MistriaTogether.Relay.Legacy;

/// <summary>What one <see cref="LegacyModData.Run"/> found. OldFolder: the 4.x folder is still there; InSync: every file in it has a new twin that is not older.</summary>
public sealed record LegacyCopyResult(bool OldFolder, int Copied, int Pulled, int Failed)
{
    public bool InSync => Failed == 0;
}

/// <summary>
/// Copies what the mod itself did not take over from the 4.x mod data folder to the new one (plan: plans/rename-mistria-together.md, 2.3).
/// A missing target is copied. An old file that is NEWER than its twin means 4.x was played after the copy: the old one is taken and the
/// previous new one stays next to it as "name.pre-time". Nothing is ever deleted here, and logs are not copied. Runs only in the
/// background, only while the game is closed; safe to run again.
/// </summary>
public static class LegacyModData
{
    public const string NewFolder = "mistria_together";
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
                    CopyAcross(source, target);
                    copied++;
                    log?.Invoke($"took over {rel}");
                }
                else if (File.GetLastWriteTimeUtc(source) - File.GetLastWriteTimeUtc(target) > Tolerance)
                {
                    File.Move(target, $"{target}.pre-{stamp}", overwrite: true);
                    CopyAcross(source, target);
                    pulled++;
                    log?.Invoke($"4.x changed {rel} later; took the newer one (the other is kept as .pre-{stamp})");
                }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                failed++; // the mod or the game holds it right now: the next round tries again
                log?.Invoke($"could not take over {rel}: {ex.Message}");
            }
        }
        return new LegacyCopyResult(true, copied, pulled, failed);
    }

    /// <summary>Via a .tmp next to the target and a rename that never overwrites, so a half copy is never read and a file the mod just wrote wins.</summary>
    static void CopyAcross(string source, string target)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(target)!);
        var tmp = target + ".tmp";
        File.Copy(source, tmp, overwrite: true);
        File.SetLastWriteTimeUtc(tmp, File.GetLastWriteTimeUtc(source)); // the age travels with the file: it decides who is newer next time
        try
        {
            File.Move(tmp, target, overwrite: false);
        }
        catch
        {
            File.Delete(tmp);
            throw;
        }
    }
}
