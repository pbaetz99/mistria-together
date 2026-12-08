using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Crash;

/// <summary>
/// Watches the game's error_log.json (next to the momi_mp dir). A new crash is saved as own-* and held
/// until a session can send it to the partner, at most one per minute; the newest one wins.
/// crash_last.txt holds the last crash that was sent (or the one present at first run); crash_pending.txt
/// remembers an unsent one across restarts.
/// </summary>
public sealed class CrashReporter
{
    const string ErrorFile = "error_log.json", LogFile = "log.txt", StateFile = "crash_last.txt", PendingFile = "crash_pending.txt";
    static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(3);
    // The game may still be writing; a file touched a moment ago is read on a later poll.
    static readonly TimeSpan Settle = TimeSpan.FromSeconds(1);

    readonly string _mpDir, _errorPath, _logPath, _statePath, _pendingPath;
    readonly Func<DateTime> _utcNow;
    readonly object _gate = new();
    long? _handled;
    readonly Action<string> _logError;
    readonly IntervalGate _sendErrorLog = new(TimeSpan.FromMinutes(1));
    byte[]? _pending;
    long _pendingTicks;
    DateTime? _lastSent;

    public CrashReporter(string mpDir, Func<DateTime>? utcNow = null, Action<string>? logError = null)
    {
        _mpDir = mpDir;
        _utcNow = utcNow ?? (() => DateTime.UtcNow);
        _logError = logError ?? RelayLogger.Error;
        // A trailing separator on --dir would make GetParent return the mp dir itself.
        var dataDir = Directory.GetParent(Path.TrimEndingDirectorySeparator(Path.GetFullPath(mpDir)))?.FullName ?? mpDir;
        _errorPath = Path.Combine(dataDir, ErrorFile);
        _logPath = Path.Combine(dataDir, LogFile);
        _statePath = Path.Combine(mpDir, StateFile);
        _pendingPath = Path.Combine(mpDir, PendingFile);
    }

    public async Task RunAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                await PollAsync(ct);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex) { RelayLogger.Error($"[CRASH] Watcher failed: {ex.Message}"); }
            try
            {
                await Task.Delay(PollInterval, ct);
            }
            catch (OperationCanceledException) { return; }
        }
    }

    /// <summary>One look at error_log.json. True when it held a crash not seen before.</summary>
    public async Task<bool> PollAsync(CancellationToken ct)
    {
        var handled = _handled ??= Startup();
        if (!File.Exists(_errorPath))
            return false;
        var written = File.GetLastWriteTimeUtc(_errorPath);
        if (written.Ticks <= handled || _utcNow() - written < Settle)
            return false;
        var error = await ReadAsync(_errorPath, tail: false, ct);
        if (error is not { Length: > 0 })
            return false; // still being written, or locked: next poll
        var log = LastLines(await ReadAsync(_logPath, tail: true, ct) ?? []);
        _handled = written.Ticks;
        var path = CrashReportStore.Save(_mpDir, CrashReportStore.Own, error, log, _utcNow().ToLocalTime());
        RelayLogger.Info($"[CRASH] own crash report saved: {path}");
        lock (_gate)
        {
            _pending = RelayPacketCodec.EncodeCrashReport(error, log);
            _pendingTicks = written.Ticks;
        }
        // Not handled until sent: a restart before that picks it up again.
        WritePending(written.Ticks, path);
        return true;
    }

    /// <summary>Hands the held report to <paramref name="send"/> (false = not connected, kept for later). A failing send never reaches the caller's loop.</summary>
    public bool TrySendPending(Func<byte[], bool> send)
    {
        lock (_gate)
        {
            var now = _utcNow();
            if (_pending is null || (_lastSent is { } last && !IntervalGate.Elapsed(last, now, RelayLimits.CrashSendMinInterval)))
                return false;
            try
            {
                if (!send(_pending))
                    return false;
            }
            catch (Exception ex)
            {
                if (_sendErrorLog.TryPass(now))
                    _logError($"[CRASH] Sending the crash report failed, will retry (further errors are not logged for a minute): {ex.Message}");
                return false;
            }
            _pending = null;
            _lastSent = now;
            WriteState(_pendingTicks);
            TryDelete(_pendingPath);
        }
        RelayLogger.Info("[CRASH] own crash report sent to the partner.");
        return true;
    }

    /// <summary>The remembered state, plus a crash saved but not yet sent before the last stop (held again, not detected anew).</summary>
    long Startup()
    {
        // An unreadable crash_last.txt (e.g. cut short by a power loss) must not make the first-run rule swallow an unsent crash.
        var state = ReadState();
        if (ReadPending(state ?? 0) is not { } pending)
            return state ?? InitState();
        lock (_gate)
        {
            _pending = pending.Packet;
            _pendingTicks = pending.Ticks;
        }
        RelayLogger.Info("[CRASH] An own crash report from before the restart is still unsent; holding it.");
        return pending.Ticks;
    }

    /// <summary>crash_pending.txt is the error_log.json time and the saved own report; null when absent, stale or its files are gone.</summary>
    (long Ticks, byte[] Packet)? ReadPending(long handled)
    {
        try
        {
            var lines = File.ReadAllLines(_pendingPath);
            if (lines.Length < 2 || !long.TryParse(lines[0], out var ticks) || ticks <= handled)
                return null;
            // Only the file name counts, whatever the file holds.
            var json = Path.Combine(_mpDir, CrashReportStore.DirectoryName, Path.GetFileName(lines[1]));
            var error = File.ReadAllBytes(json);
            if (error.Length is 0 or > RelayLimits.MaxCrashPartBytes)
                return null;
            var logPath = json[..^".json".Length] + ".log.txt";
            var log = File.Exists(logPath) ? File.ReadAllBytes(logPath) : [];
            return log.Length > RelayLimits.MaxCrashPartBytes ? null : (ticks, RelayPacketCodec.EncodeCrashReport(error, log));
        }
        catch { return null; }
    }

    void WritePending(long ticks, string? savedJson)
    {
        if (savedJson is null)
            return;
        try
        {
            File.WriteAllLines(_pendingPath, [ticks.ToString(), Path.GetFileName(savedJson)]);
        }
        catch (Exception ex) { RelayLogger.Error($"[CRASH] Could not remember the unsent crash report: {ex.Message}"); }
    }

    static void TryDelete(string path)
    {
        try
        {
            File.Delete(path);
        }
        catch { }
    }

    /// <summary>The first run counts an existing error_log.json as already handled.</summary>
    long InitState()
    {
        var ticks = File.Exists(_errorPath) ? File.GetLastWriteTimeUtc(_errorPath).Ticks : 0;
        WriteState(ticks);
        return ticks;
    }

    long? ReadState()
    {
        try
        {
            return long.TryParse(File.ReadAllText(_statePath).Trim(), out var ticks) ? ticks : null;
        }
        catch { return null; }
    }

    void WriteState(long ticks)
    {
        try
        {
            File.WriteAllText(_statePath, ticks.ToString());
        }
        catch (Exception ex) { RelayLogger.Error($"[CRASH] Could not remember the last crash: {ex.Message}"); }
    }

    /// <summary>Up to the cap from the start, or the last bytes with <paramref name="tail"/>; null when missing or locked.</summary>
    internal static async Task<byte[]?> ReadAsync(string path, bool tail, CancellationToken ct)
    {
        try
        {
            using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            var count = (int)Math.Min(fs.Length, RelayLimits.MaxCrashPartBytes);
            if (tail)
                fs.Seek(-count, SeekOrigin.End);
            var buffer = new byte[count];
            return buffer[..await fs.ReadAtLeastAsync(buffer, count, throwOnEndOfStream: false, ct)];
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
    }

    internal static byte[] LastLines(byte[] bytes, int lines = RelayLimits.CrashLogTailLines)
    {
        var end = bytes.Length > 0 && bytes[^1] == (byte)'\n' ? bytes.Length - 1 : bytes.Length;
        var seen = 0;
        for (var i = end - 1; i >= 0; i--)
            if (bytes[i] == (byte)'\n' && ++seen == lines)
                return bytes[(i + 1)..];
        return bytes;
    }
}
