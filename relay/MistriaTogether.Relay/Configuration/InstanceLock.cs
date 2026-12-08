using System.Security.Cryptography;
using System.Text;

namespace MistriaTogether.Relay.Configuration;

/// <summary>
/// One relay per folder: a named mutex held by a thread of its own, so it can be let go of from anywhere (a mutex belongs to the
/// thread that took it, and an async Main moves between threads). The relay that restarts itself after an update lets go before
/// the new one starts, which then waits for it.
/// </summary>
public sealed class InstanceLock : IDisposable
{
    readonly ManualResetEventSlim _release = new(false);
    Thread? _holder;

    InstanceLock() { }

    /// <summary>Null when another relay holds the folder for longer than <paramref name="wait"/>.</summary>
    public static InstanceLock? Acquire(string mpDir, TimeSpan wait)
    {
        var path = Path.GetFullPath(mpDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (OperatingSystem.IsWindows())
            path = path.ToUpperInvariant();
        var name = Legacy.LegacyNames.MutexPrefix + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(path)))[..16];
        var result = new InstanceLock();
        using var answered = new ManualResetEventSlim(false);
        var got = false;
        result._holder = new Thread(() =>
        {
            using var mutex = new Mutex(false, name);
            try
            {
                got = mutex.WaitOne(wait);
            }
            catch (AbandonedMutexException) { got = true; } // the previous relay ended without letting go
            answered.Set();
            if (!got)
                return;
            result._release.Wait();
            mutex.ReleaseMutex();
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
