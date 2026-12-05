using MomiMpRelay.Logging;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Crash;

/// <summary>Writes crash reports to momi_mp/crash_reports. File names are made here, never from packet content.</summary>
public static class CrashReportStore
{
    public const string DirectoryName = "crash_reports";
    public const string Own = "own";
    public const string Partner = "partner";
    // Own saves (watcher) and partner saves (read loops) run on different threads; one at a time keeps the names unique.
    static readonly object Gate = new();

    /// <summary>Saves &lt;prefix&gt;-&lt;yyyyMMdd-HHmmss&gt;.json and .log.txt; returns the .json path, or null on failure.</summary>
    public static string? Save(string mpDir, string prefix, ReadOnlySpan<byte> error, ReadOnlySpan<byte> log, DateTime now)
    {
        try
        {
            lock (Gate)
                return SaveLocked(mpDir, prefix, error, log, now);
        }
        catch (Exception ex)
        {
            RelayLogger.Error($"[CRASH] Could not save crash report: {ex.Message}");
            return null;
        }
    }

    static string SaveLocked(string mpDir, string prefix, ReadOnlySpan<byte> error, ReadOnlySpan<byte> log, DateTime now)
    {
        var dir = Path.Combine(mpDir, DirectoryName);
        Directory.CreateDirectory(dir);
        var stem = $"{prefix}-{now:yyyyMMdd-HHmmss}";
        var name = stem;
        for (var n = 1; File.Exists(Path.Combine(dir, name + ".json")); n++)
            name = $"{stem}-{n}";
        // The log first: a .json without its log is never visible.
        File.WriteAllBytes(Path.Combine(dir, name + ".log.txt"), log.ToArray());
        var path = Path.Combine(dir, name + ".json");
        File.WriteAllBytes(path, error.ToArray());
        Prune(dir);
        return path;
    }

    /// <summary>Validates and saves a crash report packet from the partner. Nothing in it is interpreted.</summary>
    public static string? SavePartner(string mpDir, RelayPacket packet, DateTime now)
    {
        if (!RelayPacketCodec.TryDecodeCrashReport(packet, out var report))
        {
            RelayLogger.Error("[CRASH] Malformed or oversized crash report from the partner; dropped.");
            return null;
        }
        var path = Save(mpDir, Partner, report.Error, report.Log, now);
        if (path is not null)
            RelayLogger.Info($"[CRASH] partner crash report saved: {path}");
        return path;
    }

    static void Prune(string dir)
    {
        // Names sort by their timestamp part, whatever the prefix.
        var old = Directory.EnumerateFiles(dir, "*.json")
            .OrderByDescending(f => Path.GetFileNameWithoutExtension(f)[(Path.GetFileNameWithoutExtension(f).IndexOf('-') + 1)..], StringComparer.Ordinal)
            .Skip(RelayLimits.MaxKeptCrashReports);
        foreach (var json in old)
            foreach (var file in new[] { json, Path.ChangeExtension(json, ".log.txt") })
                try
                {
                    File.Delete(file);
                }
                catch { }
    }
}
