using MomiMpRelay.Models;

namespace MomiMpRelay.Logging;

public static class RelayLogger
{
    static readonly object Gate = new();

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
            writer.WriteLine($"[{DateTime.Now:HH:mm:ss}] {message}");
        }
    }
}
