using System.Security.Cryptography;
using System.Text;

namespace MistriaTogether.Relay.Configuration;

/// <summary>
/// One relay per folder: two named mutexes (the 4.x name first, then the new one, so a 4.x relay and a new one keep each other out)
/// held by a thread of its own, so they can be let go of from anywhere (a mutex belongs to the thread that took it, and an async
/// Main moves between threads). The relay that restarts itself after an update lets go before the new one starts, which then waits for it.
/// </summary>
public sealed class InstanceLock : IDisposable
{
    public const string MutexPrefix = @"Global\mt-relay-";
    readonly ManualResetEventSlim _release = new(false);
    Thread? _holder;

    InstanceLock() { }

    /// <summary>Null when another relay holds the folder for longer than <paramref name="wait"/>.</summary>
    public static InstanceLock? Acquire(string mpDir, TimeSpan wait)
    {
        var path = Path.GetFullPath(mpDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (OperatingSystem.IsWindows())
            path = path.ToUpperInvariant();
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(path)))[..16];
        var result = new InstanceLock();
        using var answered = new ManualResetEventSlim(false);
        var got = false;
        result._holder = new Thread(() =>
        {
            var taken = new List<Mutex>();
            try
            {
                got = true;
                foreach (var name in new[] { Legacy.LegacyNames.MutexPrefix + hash, MutexPrefix + hash })
                {
                    Mutex mutex;
                    try
                    {
                        mutex = new Mutex(false, name);
                    }
                    catch (Exception ex) when (ex is not OutOfMemoryException && taken.Count > 0)
                    {
                        // The new name is only a second lock: if it cannot be made, the old name alone still keeps 4.x relays out.
                        Logging.RelayLogger.Info($"[MT] Could not create the second instance lock ({ex.Message}); running with the first only.");
                        break;
                    }
                    try
                    {
                        if (!mutex.WaitOne(wait))
                        {
                            mutex.Dispose();
                            got = false;
                            break;
                        }
                    }
                    catch (AbandonedMutexException) { } // the previous relay ended without letting go: ours now
                    taken.Add(mutex);
                }
            }
            finally
            {
                answered.Set();
            }
            if (got)
                result._release.Wait();
            for (var i = taken.Count - 1; i >= 0; i--)
            {
                taken[i].ReleaseMutex();
                taken[i].Dispose();
            }
        }) { IsBackground = true, Name = "relay-instance-lock" };
        result._holder.Start();
        answered.Wait();
        if (got)
            return result;
        result._holder.Join();
        return null;
    }

    public void Dispose()
    {
        _release.Set();
        _holder?.Join(TimeSpan.FromSeconds(2));
    }
}
