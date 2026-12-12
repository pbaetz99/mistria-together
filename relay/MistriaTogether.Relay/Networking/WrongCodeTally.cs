namespace MistriaTogether.Relay.Networking;

/// <summary>
/// How often each host (a SteamID, or 0 for the one UDP host) has said our join code is wrong (over Steam also: ended the
/// handshake in any way after our Auth, which gave them one guess at the code). A joiner keeps one for its
/// whole session, so a friend or host that refused <see cref="Max"/> times is not asked again until the code is changed
/// (a new code starts a new session and a new tally) or they accept us.
/// </summary>
public sealed class WrongCodeTally(int max = WrongCodeTally.DefaultMax)
{
    public const int DefaultMax = 3;
    readonly object _gate = new();
    readonly Dictionary<ulong, int> _counts = [];

    public int Max { get; } = max;

    /// <summary>Counts one more refusal; true once this host has reached the limit.</summary>
    public bool Record(ulong host)
    {
        lock (_gate)
            return (_counts[host] = _counts.GetValueOrDefault(host) + 1) >= Max;
    }

    public bool IsBlocked(ulong host)
    {
        lock (_gate)
            return _counts.GetValueOrDefault(host) >= Max;
    }

    public void Clear(ulong host)
    {
        lock (_gate)
            _counts.Remove(host);
    }

    public IReadOnlySet<ulong> Blocked()
    {
        lock (_gate)
            return _counts.Where(c => c.Value >= Max).Select(c => c.Key).ToHashSet();
    }
}
