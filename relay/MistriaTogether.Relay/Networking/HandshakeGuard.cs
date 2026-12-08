using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Networking;

/// <summary>What the host does with a handshake that a sender wants to start.</summary>
public enum GuardVerdict
{
    Allow,
    /// <summary>Over the rate or the host is under attack: no answer at all, so a flood costs nothing.</summary>
    Drop,
    /// <summary>This sender is locked out after too many wrong codes: refuse it (cheap), without any hashing.</summary>
    Refuse,
}

/// <summary>
/// The host's defence against someone guessing the join code online, shared by the UDP and the Steam door (one per hosted
/// session, so closing and opening a door, or a reconnect, resets nothing). Senders are keys like "steam:7656..." or "udp:1.2.3.4".
/// <list type="bullet">
/// <item>Rate: a token bucket per sender (burst <see cref="SenderBurst"/>, one more per <see cref="SenderRefillMs"/>) and one for
/// the whole host (<see cref="HostBurst"/>, refilled every <see cref="HostRefillMs"/>). It is only ever spent by Hellos or
/// connection requests; a Bye, an Auth or a reconnect gives nothing back.</item>
/// <item>Lockout per sender: <see cref="MaxMisses"/> wrong codes lock that sender, for 30 s, then 2 min, 10 min, 1 h (it stays
/// at 1 h); only a proven code clears the rounds. A miss counts for <see cref="MissWindowMs"/>.</item>
/// <item>Lockout for the host: <see cref="HostMissLimit"/> wrong codes from anyone within <see cref="HostWindowMs"/>, or
/// <see cref="HostSlowMissLimit"/> within <see cref="HostSlowWindowMs"/> (a guesser who stays under the fast limit and spreads over
/// many addresses), lock every sender out, by the same escalating lengths; the next proven code clears it. Shortcut: someone with many addresses can keep
/// the host locked (the price of a code that cannot be guessed); the friend then has to wait or the host restarts the session.</item>
/// </list>
/// Everything is in memory and bounded: at <see cref="MaxSenders"/> senders that cost nothing to forget go (no miss, no lockout, and idle
/// for <see cref="IdleFreshMs"/>: their bucket is full again anyway, so a flood from forged addresses cannot fill the table), the
/// others after <see cref="ForgetAfterMs"/>; if none can go, a new sender is dropped.
/// </summary>
public sealed class HandshakeGuard(Func<long>? clock = null, int maxSenders = HandshakeGuard.MaxSenders)
{
    public const int SenderBurst = 2, HostBurst = 10, MaxMisses = 5, HostMissLimit = 20, HostSlowMissLimit = 60, MaxSenders = 4096;
    public const long SenderRefillMs = 1_000, HostRefillMs = 200, MissWindowMs = 600_000, HostWindowMs = 60_000, HostSlowWindowMs = 3_600_000, ForgetAfterMs = 3_600_000, IdleFreshMs = 5_000;
    static readonly long[] LockMs = [30_000, 120_000, 600_000, 3_600_000];

    sealed class Sender
    {
        public double Tokens = SenderBurst;
        public long Refilled, LastSeen, LastMiss, LockedUntil;
        public int Misses, Rounds;
    }

    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly object _gate = new();
    readonly Dictionary<string, Sender> _senders = [];
    double _hostTokens = HostBurst;
    long _nextSweep, _hostRefilled, _hostLockedUntil, _hostWindowStart, _hostSlowStart;
    int _hostMisses, _hostSlowMisses, _hostRounds;
    bool _started;

    /// <summary>Asked once per Hello (Steam) or connection request (UDP).</summary>
    public GuardVerdict Begin(string sender)
    {
        lock (_gate)
        {
            var now = _now();
            if (!_started)
                (_started, _hostRefilled) = (true, now);
            if (now < _hostLockedUntil)
                return GuardVerdict.Drop;
            var state = Find(sender, now);
            if (state is null)
                return GuardVerdict.Drop;
            state.LastSeen = now;
            state.Tokens = Math.Min(SenderBurst, state.Tokens + (now - state.Refilled) / (double)SenderRefillMs);
            state.Refilled = now;
            _hostTokens = Math.Min(HostBurst, _hostTokens + (now - _hostRefilled) / (double)HostRefillMs);
            _hostRefilled = now;
            if (state.Tokens < 1 || _hostTokens < 1)
                return GuardVerdict.Drop;
            state.Tokens--;
            _hostTokens--;
            return now < state.LockedUntil ? GuardVerdict.Refuse : GuardVerdict.Allow;
        }
    }

    /// <summary>The sender failed to prove the code.</summary>
    public void Failed(string sender)
    {
        lock (_gate)
        {
            var now = _now();
            if (Find(sender, now) is { } state)
            {
                if (now - state.LastMiss > MissWindowMs)
                    state.Misses = 0;
                state.LastMiss = now;
                if (++state.Misses >= MaxMisses)
                {
                    state.Misses = 0;
                    var lockMs = LockMs[Math.Min(state.Rounds++, LockMs.Length - 1)];
                    state.LockedUntil = now + lockMs;
                    // Once per lockout, not per attempt: the host can see why the friend is not let in (never the code).
                    RelayLogger.Error($"[NET] {sender} locked out for {lockMs / 1000} s after {MaxMisses} wrong join codes.");
                }
            }
            if (now - _hostWindowStart > HostWindowMs)
                (_hostWindowStart, _hostMisses) = (now, 0);
            if (now - _hostSlowStart > HostSlowWindowMs)
                (_hostSlowStart, _hostSlowMisses) = (now, 0);
            _hostSlowMisses++;
            if (++_hostMisses >= HostMissLimit || _hostSlowMisses >= HostSlowMissLimit)
            {
                (_hostMisses, _hostSlowMisses) = (0, 0);
                var lockMs = LockMs[Math.Min(_hostRounds++, LockMs.Length - 1)];
                _hostLockedUntil = now + lockMs;
                RelayLogger.Error($"[NET] Too many wrong join codes; nobody can join for {lockMs / 1000} s.");
            }
        }
    }

    /// <summary>The sender proved the code: their own lockouts and the host's end.</summary>
    public void Succeeded(string sender)
    {
        lock (_gate)
        {
            _senders.Remove(sender);
            (_hostMisses, _hostSlowMisses, _hostRounds, _hostLockedUntil) = (0, 0, 0, 0);
        }
    }

    static bool IsForgettable(Sender state, long now) =>
        now - state.LastSeen > ForgetAfterMs || (state is { Misses: 0, Rounds: 0 } && now - state.LastSeen > IdleFreshMs);

    Sender? Find(string sender, long now)
    {
        if (_senders.TryGetValue(sender, out var found))
            return found;
        if (_senders.Count >= maxSenders)
        {
            // One sweep per IdleFreshMs: nothing becomes forgettable sooner, and a flood of new senders must not cost a full pass each.
            if (now < _nextSweep)
                return null;
            _nextSweep = now + IdleFreshMs;
            foreach (var old in _senders.Where(s => now >= s.Value.LockedUntil && IsForgettable(s.Value, now)).Select(s => s.Key).ToList())
                _senders.Remove(old);
            if (_senders.Count >= maxSenders)
                return null;
        }
        return _senders[sender] = new Sender { Refilled = now, LastSeen = now };
    }
}
