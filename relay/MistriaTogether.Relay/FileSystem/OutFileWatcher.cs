using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.FileSystem;

/// <summary>
/// Wakes the relay loops when out.json may have changed, instead of looking every 50 ms.
/// A watcher can miss or double events (buffer overflow, network or synced folders), so a wake-up is only a hint:
/// the caller reads the file after every wait, signalled or not, and a timeout is the net.
/// </summary>
public sealed class OutFileWatcher : IDisposable
{
    /// <summary>Wait when no watcher is running, or while a Steam peer needs its 100 ms gate served.</summary>
    public const int PollMs = 50;
    /// <summary>Longest wait with a running watcher.</summary>
    public const int FallbackMs = 100;

    readonly FileSystemWatcher? _watcher;
    // Count 1 at most: a burst of events (GML truncates, then writes) is one wake-up, not one read each.
    readonly SemaphoreSlim _signal = new(0, 1);

    public OutFileWatcher(string path)
    {
        try
        {
            var full = Path.GetFullPath(path);
            var watcher = new FileSystemWatcher(Path.GetDirectoryName(full)!, Path.GetFileName(full))
            {
                NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.Size | NotifyFilters.FileName | NotifyFilters.CreationTime,
                InternalBufferSize = 64 * 1024,
            };
            watcher.Changed += (_, _) => Signal();
            watcher.Created += (_, _) => Signal();
            watcher.Renamed += (_, _) => Signal();
            watcher.Error += (_, _) => Signal(); // missed events: look now, then carry on
            watcher.EnableRaisingEvents = true;
            _watcher = watcher;
        }
        catch (Exception ex)
        {
            // No watcher (folder missing, platform limit): the loops fall back to the old 50 ms look.
            RelayLogger.Error($"[RELAY] File watcher not available, polling every {PollMs} ms: {ex.Message}");
        }
    }

    public bool Watching => _watcher is { EnableRaisingEvents: true };

    internal void Signal()
    {
        try { _signal.Release(); }
        catch (SemaphoreFullException) { } // already pending
        catch (ObjectDisposedException) { }
    }

    /// <summary>Returns when the file changed or the time limit passed; true = a change was reported.</summary>
    public async Task<bool> WaitAsync(bool fastPoll, CancellationToken ct) =>
        await _signal.WaitAsync(Watching && !fastPoll ? FallbackMs : PollMs, ct);

    public void Dispose()
    {
        _watcher?.Dispose();
        _signal.Dispose();
    }
}
