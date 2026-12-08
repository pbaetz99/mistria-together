namespace MistriaTogether.Relay.Networking;

/// <summary>Lets a player state through only when it changed and the minimum gap has passed.</summary>
public sealed class StateSendGate(TimeSpan minGap)
{
    string? _last;
    long _lastSentMs = long.MinValue / 2;

    public bool ShouldSend(string raw, long nowMs)
    {
        lock (this)
        {
            if (raw == _last || nowMs - _lastSentMs < minGap.TotalMilliseconds)
                return false;
            _last = raw;
            _lastSentMs = nowMs;
            return true;
        }
    }
}
