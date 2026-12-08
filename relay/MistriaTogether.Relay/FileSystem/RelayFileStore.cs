using System.Diagnostics;
using System.Text;
using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.FileSystem;

public static class RelayFileStore
{
    // The grace absorbs the coarse clocks behind file times and process start; real leftovers are minutes to days old.
    static readonly DateTime StaleBeforeUtc = Process.GetCurrentProcess().StartTime.ToUniversalTime() - TimeSpan.FromSeconds(2);

    /// <summary>Like ReadTextSharedAsync, but a file last written before this relay started (a leftover from an earlier session) reads as missing.</summary>
    public static Task<string?> ReadCurrentTextSharedAsync(string path, CancellationToken ct) =>
        File.GetLastWriteTimeUtc(path) < StaleBeforeUtc ? Task.FromResult<string?>(null) : ReadTextSharedAsync(path, ct);

    public static async Task<string?> ReadTextSharedAsync(string path, CancellationToken ct)
    {
        for (int attempt = 0; attempt < 6; attempt++)
        {
            try
            {
                using var fs = new FileStream(path, FileMode.Open, FileAccess.Read,
                    FileShare.ReadWrite | FileShare.Delete);
                using var sr = new StreamReader(fs, Encoding.UTF8);
                return await sr.ReadToEndAsync(ct);
            }
            catch (FileNotFoundException) { return null; }
            catch (DirectoryNotFoundException) { return null; }
            catch (IOException) { await Task.Delay(15, ct); }
            catch (UnauthorizedAccessException) { await Task.Delay(15, ct); }
        }
        return null;
    }

    public static async Task<byte[]?> ReadBytesSharedAsync(string path, CancellationToken ct)
    {
        for (int attempt = 0; attempt < 6; attempt++)
        {
            try
            {
                using var fs = new FileStream(path, FileMode.Open, FileAccess.Read,
                    FileShare.ReadWrite | FileShare.Delete);
                using var ms = new MemoryStream();
                await fs.CopyToAsync(ms, ct);
                return ms.ToArray();
            }
            catch (FileNotFoundException) { return null; }
            catch (DirectoryNotFoundException) { return null; }
            catch (IOException) { await Task.Delay(15, ct); }
            catch (UnauthorizedAccessException) { await Task.Delay(15, ct); }
        }
        return null;
    }

    public static async Task<bool> WriteRemoteAsync(string remotePath, string json,
        SemaphoreSlim writeLock, CancellationToken ct)
    {
        await writeLock.WaitAsync(ct);
        try
        {
            return await WriteRemoteLockedAsync(remotePath, json, ct);
        }
        finally { writeLock.Release(); }
    }

    /// <summary>The write itself; the caller holds the lock that keeps remote.json writers in order.</summary>
    public static async Task<bool> WriteRemoteLockedAsync(string remotePath, string json, CancellationToken ct)
    {
        var tmp = remotePath + ".tmp";
        try
        {
            await File.WriteAllTextAsync(tmp, json, ct);
            for (int attempt = 0; attempt < 6; attempt++)
            {
                try
                {
                    File.Move(tmp, remotePath, overwrite: true);
                    return true;
                }
                catch (IOException) when (attempt < 5) { await Task.Delay(15, ct); }
                catch (UnauthorizedAccessException) when (attempt < 5) { await Task.Delay(15, ct); }
            }
            try
            {
                await File.WriteAllTextAsync(remotePath, json, ct);
                return true;
            }
            catch (Exception ex)
            {
                RelayLogger.Error($"[RELAY] write remote.json fallback failed: {ex.Message}");
                return false;
            }
        }
        catch (Exception ex)
        {
            RelayLogger.Error($"[RELAY] write remote.json failed: {ex.Message}");
            return false;
        }
    }

    public static void CleanupTemporaryFiles(string directory)
    {
        try
        {
            foreach (var path in Directory.EnumerateFiles(directory, "*.tmp"))
                try
                {
                    File.Delete(path);
                }
                catch { }
            foreach (var path in Directory.EnumerateFiles(directory, "*.part"))
                try
                {
                    File.Delete(path);
                }
                catch { }
        }
        catch (Exception ex) { RelayLogger.Error($"[RELAY] temporary-file cleanup failed: {ex.Message}"); }
    }
}
