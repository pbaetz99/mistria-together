using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Logging;

public static class RelayLogger
{
    static readonly object Gate = new();
    static volatile RelayLogFile? file;

    /// <summary>From now on every line also goes to relay.log in the mp dir (the WinExe has no console window to read).</summary>
    public static void AttachFile(string mpDir) => file = new RelayLogFile(Path.Combine(mpDir, "relay.log"));

    /// <summary>A line for relay.log only (stack traces), not for the console.</summary>
    public static void FileOnly(string message) => file?.Append(Stamp(message));

    public static void Info(string message) => Write(Console.Out, message);
    public static void Error(string message) => Write(Console.Error, message);

    /// <summary>Peer-controlled text for a log line: control characters become '?', capped at the player_id length.</summary>
    public static string Untrusted(string? value)
    {
        if (value is null)
            return "";
        var capped = value.Length > RelayLimits.MaxPlayerIdChars ? value[..RelayLimits.MaxPlayerIdChars] + "…" : value;
        return string.Concat(capped.Select(c => char.IsControl(c) ? '?' : c));
    }

    static void Write(TextWriter writer, string message)
    {
        lock (Gate)
        {
            try
            {
                writer.WriteLine($"[{DateTime.Now:HH:mm:ss}] {message}");
            }
            catch { } // a WinExe has no console; a closed stdout must not take the relay down
        }
        file?.Append(Stamp(message));
    }

    static string Stamp(string message) => $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {message}";
}
