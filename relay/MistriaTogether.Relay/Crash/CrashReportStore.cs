using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Crash;

/// <summary>Writes crash reports to momi_mp/crash_reports. File names are made here, never from packet content.</summary>
public static class CrashReportStore
{
    public const string DirectoryName = "crash_reports";
    public const string Own = "own";
    public const string Partner = "partner";
    const string LogSuffix = ".log.txt";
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
        Prune(dir, prefix);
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

    /// <summary>Keeps the newest reports of one prefix, so partner reports can never push out own ones; then removes logs left without a .json.</summary>
    static void Prune(string dir, string prefix)
    {
        // Same prefix: the names sort by their timestamp.
        var old = Directory.EnumerateFiles(dir, prefix + "-*.json")
            .OrderByDescending(f => Path.GetFileNameWithoutExtension(f), StringComparer.Ordinal)
            .Skip(RelayLimits.MaxKeptCrashReports)
            .ToList();
        foreach (var json in old)
            TryDelete(json);
        // Also takes the logs of the .json files just deleted. Safe under the save lock: a log whose .json is not written yet is never seen here.
        foreach (var log in Directory.EnumerateFiles(dir, "*" + LogSuffix).ToList())
            if (!File.Exists(log[..^LogSuffix.Length] + ".json"))
                TryDelete(log);
    }

    static void TryDelete(string file)
    {
        try
        {
            File.Delete(file);
        }
        catch { }
    }
}
