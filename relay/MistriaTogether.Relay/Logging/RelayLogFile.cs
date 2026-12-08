using System.Text;

namespace MistriaTogether.Relay.Logging;

/// <summary>
/// Appends log lines to a file and keeps it small: past <c>maxBytes</c> the file becomes <c>&lt;path&gt;.1</c>
/// (the older one is replaced), so roughly the last 1-2 MB survive. Never throws; a locked file or a full disk just loses lines.
/// </summary>
public sealed class RelayLogFile
{
    public const long DefaultMaxBytes = 1024 * 1024;

    readonly string path;
    readonly long maxBytes;
    readonly object gate = new();

    public RelayLogFile(string path, long maxBytes = DefaultMaxBytes)
    {
        this.path = path;
        this.maxBytes = maxBytes;
    }

    public void Append(string line)
    {
        lock (gate)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
                if (!Roll())
                    return;
                // FileShare.ReadWrite: a second relay turned away as "already running" writes its one line here too.
                using var fs = new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.ReadWrite | FileShare.Delete);
                var bytes = Encoding.UTF8.GetBytes(line + Environment.NewLine);
                fs.Write(bytes, 0, bytes.Length);
            }
            catch { }
        }
    }

    /// <summary>False when the file is too big and cannot be rolled (e.g. .1 held open elsewhere): lines are dropped until it can, so it never grows past twice maxBytes.</summary>
    bool Roll()
    {
        var info = new FileInfo(path);
        if (!info.Exists || info.Length < maxBytes)
            return true;
        try
        {
            File.Move(path, path + ".1", overwrite: true);
            return true;
        }
        catch
        {
            return info.Length < 2 * maxBytes;
        }
    }
}
