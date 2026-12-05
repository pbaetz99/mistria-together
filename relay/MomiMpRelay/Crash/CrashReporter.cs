using MomiMpRelay.Logging;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Crash;

/// <summary>
/// Watches the game's error_log.json (next to the momi_mp dir). A new crash is saved as own-* and held
/// until a session can send it to the partner, at most one per minute; the newest one wins.
/// </summary>
public sealed class CrashReporter
{
    const string ErrorFile = "error_log.json", LogFile = "log.txt", StateFile = "crash_last.txt";
    static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(3);
    // The game may still be writing; a file touched a moment ago is read on a later poll.
    static readonly TimeSpan Settle = TimeSpan.FromSeconds(1);

    readonly string _mpDir, _errorPath, _logPath, _statePath;
    readonly Func<DateTime> _utcNow;
    readonly object _gate = new();
    long? _handled;
    byte[]? _pending;
    DateTime? _lastSent;

    public CrashReporter(string mpDir, Func<DateTime>? utcNow = null)
    {
        _mpDir = mpDir;
        _utcNow = utcNow ?? (() => DateTime.UtcNow);
        // A trailing separator on --dir would make GetParent return the mp dir itself.
        var dataDir = Directory.GetParent(Path.TrimEndingDirectorySeparator(Path.GetFullPath(mpDir)))?.FullName ?? mpDir;
        _errorPath = Path.Combine(dataDir, ErrorFile);
        _logPath = Path.Combine(dataDir, LogFile);
        _statePath = Path.Combine(mpDir, StateFile);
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
        var handled = _handled ??= ReadState() ?? InitState();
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
        WriteState(written.Ticks);
        var path = CrashReportStore.Save(_mpDir, CrashReportStore.Own, error, log, _utcNow().ToLocalTime());
        RelayLogger.Info($"[CRASH] own crash report saved: {path}");
        lock (_gate)
            _pending = RelayPacketCodec.EncodeCrashReport(error, log);
        return true;
    }

    /// <summary>Hands the held report to <paramref name="send"/> (false = not connected, kept for later). A failing send never reaches the caller's loop.</summary>
    public bool TrySendPending(Func<byte[], bool> send)
    {
        lock (_gate)
        {
            var now = _utcNow();
            if (_pending is null || (_lastSent is { } last && now - last < RelayLimits.CrashSendMinInterval))
                return false;
            try
            {
                if (!send(_pending))
                    return false;
            }
            catch (Exception ex)
            {
                RelayLogger.Error($"[CRASH] Sending the crash report failed, will retry: {ex.Message}");
                return false;
            }
            _pending = null;
            _lastSent = now;
        }
        RelayLogger.Info("[CRASH] own crash report sent to the partner.");
        return true;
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
    static async Task<byte[]?> ReadAsync(string path, bool tail, CancellationToken ct)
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

    static byte[] LastLines(byte[] bytes)
    {
        var end = bytes.Length > 0 && bytes[^1] == (byte)'\n' ? bytes.Length - 1 : bytes.Length;
        var seen = 0;
        for (var i = end - 1; i >= 0; i--)
            if (bytes[i] == (byte)'\n' && ++seen == RelayLimits.CrashLogTailLines)
                return bytes[(i + 1)..];
        return bytes;
    }
}
