using System.Globalization;
using System.Security.Cryptography;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// The connect string of Steam invites: "momi1 &lt;host SteamID64&gt;" in the host's public rich presence (every friend sees
/// it, so no secret there), and "momi1 &lt;host&gt; &lt;token&gt;" in an invitation (<c>InviteUserToGame</c> delivers it only to the
/// invited friend). The text comes from outside and is parsed strictly.
/// </summary>
static class SteamInvite
{
    public const string Version = "momi1";
    public const int MaxChars = 255, TokenChars = 32;

    public static string Connect(ulong host, string? token = null) => token is null ? $"{Version} {host}" : $"{Version} {host} {token}";

    /// <summary>Writes a small JSON file next to the others through a temp file; false (and a log line) when the folder cannot be written.</summary>
    public static bool WriteJson(string path, object content)
    {
        try
        {
            File.WriteAllText(path + ".tmp", System.Text.Json.JsonSerializer.Serialize(content));
            File.Move(path + ".tmp", path, true);
            return true;
        }
        catch (Exception ex)
        {
            MistriaTogether.Relay.Logging.RelayLogger.Error($"[STEAM] Could not write {System.IO.Path.GetFileName(path)}: {ex.Message}");
            return false;
        }
    }

    /// <summary>128 random bits as 32 lowercase hex characters.</summary>
    public static string NewToken() => Convert.ToHexStringLower(RandomNumberGenerator.GetBytes(TokenChars / 2));

    /// <summary>Exactly "momi1 id" or "momi1 id token" (decimal id, 32 hex characters); anything else is refused.</summary>
    public static bool TryParse(string? text, out ulong host, out string? token)
    {
        host = 0;
        token = null;
        if (text is null || text.Length > MaxChars)
            return false;
        var parts = text.Split(' ');
        if (parts.Length is not (2 or 3) || parts[0] != Version
            || !ulong.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out host) || host == 0)
            return false;
        if (parts.Length == 2)
            return true;
        if (parts[2].Length != TokenChars || !parts[2].All(Uri.IsHexDigit))
            return false;
        token = parts[2].ToLowerInvariant();
        return true;
    }

    /// <summary>The launch command line of a game Steam started for "Join Game" (the connect string, maybe among other words).</summary>
    public static bool TryParseLaunchLine(string? line, out ulong host, out string? token)
    {
        host = 0;
        token = null;
        var words = (line ?? "").Split([' ', '\t', '"'], StringSplitOptions.RemoveEmptyEntries);
        var at = Array.IndexOf(words, Version);
        if (at < 0)
            return false;
        return TryParse(string.Join(' ', words.Skip(at).Take(3)), out host, out token)
            || TryParse(string.Join(' ', words.Skip(at).Take(2)), out host, out token);
    }
}

/// <summary>
/// The host's invitations: one token per invited friend, valid for ten minutes until its first join and from then on for the
/// rest of the host run (the guest's relay opens a new link with the same key on every reconnect, and an invited guest may
/// have no code at all). Bound to the friend's SteamID, so nobody else can use it. Memory only.
/// </summary>
sealed class PendingTokens(Func<long>? clock = null)
{
    public static readonly TimeSpan Life = TimeSpan.FromMinutes(10);
    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly Dictionary<ulong, (string Token, long Expires)> _tokens = [];

    /// <summary>A new token for this friend; an earlier one of theirs is void.</summary>
    public string Issue(ulong friend)
    {
        var token = SteamInvite.NewToken();
        lock (_tokens)
            _tokens[friend] = (token, _now() + (long)Life.TotalMilliseconds);
        return token;
    }

    /// <summary>The friend's token while it is valid, else null (expired ones are dropped).</summary>
    public string? For(ulong friend)
    {
        lock (_tokens)
        {
            if (!_tokens.TryGetValue(friend, out var entry))
                return null;
            if (_now() < entry.Expires)
                return entry.Token;
            _tokens.Remove(friend);
            return null;
        }
    }

    /// <summary>The friend got in with this token: it now outlives the ten minutes, until Clear or a new invitation.</summary>
    public void Admit(ulong friend, string token)
    {
        lock (_tokens)
            if (_tokens.TryGetValue(friend, out var entry) && entry.Token == token)
                _tokens[friend] = (token, long.MaxValue);
    }

    public void Revoke(ulong friend)
    {
        lock (_tokens)
            _tokens.Remove(friend);
    }

    public void Clear()
    {
        lock (_tokens)
            _tokens.Clear();
    }
}

/// <summary>
/// The invitations a guest got, kept by the relay (the token never reaches a file). The number is what the game sends back in
/// mp_control.json ("invite"); it rises with every invitation and survives a relay restart because it starts at the unix time.
/// The last few are kept: a second invitation may arrive while the player is still answering the popup of the first.
/// </summary>
sealed class InviteStore(Func<long>? clock = null, Func<long>? unixSeconds = null)
{
    public sealed record Entry(long Seq, ulong Host, string? Token, long Expires);
    const int Keep = 8;

    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly Func<long> _unix = unixSeconds ?? DateTimeOffset.UtcNow.ToUnixTimeSeconds;
    readonly object _gate = new();
    readonly Dictionary<long, Entry> _entries = [];
    long _last;
    string? _launchSeen;

    /// <summary>True once per distinct launch line: the line Steam started the game with stays the same for the whole run and must not re-open an answered invitation.</summary>
    public bool FirstSight(string launchLine)
    {
        lock (_gate)
        {
            if (_launchSeen == launchLine)
                return false;
            _launchSeen = launchLine;
            return true;
        }
    }

    public Entry Add(ulong host, string? token)
    {
        lock (_gate)
        {
            PruneLocked();
            while (_entries.Count >= Keep)
                _entries.Remove(_entries.Keys.Min());
            _last = Math.Max(_last + 1, _unix());
            return _entries[_last] = new Entry(_last, host, token, _now() + (long)PendingTokens.Life.TotalMilliseconds);
        }
    }

    /// <summary>The invitation with this number while it has not expired.</summary>
    public Entry? Get(long seq)
    {
        lock (_gate)
            return _entries.TryGetValue(seq, out var e) && _now() < e.Expires ? e : null;
    }

    /// <summary>Drops the invitations that have expired; true when the one with this number is gone.</summary>
    public bool Expire(long seq)
    {
        lock (_gate)
        {
            PruneLocked();
            return !_entries.ContainsKey(seq);
        }
    }

    void PruneLocked()
    {
        var now = _now();
        foreach (var seq in _entries.Where(e => now >= e.Value.Expires).Select(e => e.Key).ToList())
            _entries.Remove(seq);
    }
}
