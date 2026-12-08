using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Crash;

/// <summary>Lets one call through per interval; the rest are refused. Also used to log a repeating line at most once per interval.</summary>
public sealed class IntervalGate(TimeSpan interval)
{
    readonly object _lock = new();
    DateTime? _last;

    /// <summary>True when <paramref name="interval"/> has passed since <paramref name="last"/>; a clock set back counts as passed, not as a wait until it catches up.</summary>
    public static bool Elapsed(DateTime last, DateTime now, TimeSpan interval) => now < last || now - last >= interval;

    public bool TryPass(DateTime now)
    {
        lock (_lock)
        {
            if (_last is { } last && !Elapsed(last, now, interval))
                return false;
            _last = now;
            return true;
        }
    }
}

/// <summary>
/// Receive-side gate for crash report packets: only from a session that has bound a player, at most one per
/// <see cref="RelayLimits.CrashReceiveMinInterval"/> per session and host-wide. Drops are logged once per interval.
/// </summary>
public sealed class CrashIntake(Action<string>? log = null, TimeSpan? interval = null, string tag = "[CRASH]", string what = "crash report")
{
    readonly IntervalGate _hostWide = new(interval ?? RelayLimits.CrashReceiveMinInterval), _dropLog = new(RelayLimits.CrashSendMinInterval);
    readonly Action<string> _log = log ?? RelayLogger.Info;

    public static IntervalGate NewSessionGate() => new(RelayLimits.CrashReceiveMinInterval);

    public bool Accept(IntervalGate session, bool bound, DateTime now, string from)
    {
        // Short-circuit: an unbound session uses up neither slot.
        if (bound && session.TryPass(now) && _hostWide.TryPass(now))
            return true;
        if (_dropLog.TryPass(now))
            _log($"{tag} Dropped a {what} from {from}: {(bound ? "too many in a row" : "no player bound yet")}. Further drops are not logged for a minute.");
        return false;
    }
}
