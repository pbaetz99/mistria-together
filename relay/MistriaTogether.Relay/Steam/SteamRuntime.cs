using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// Holds the one Steam connection of a relay session. Steam is started only when asked for and the game is running
/// (out.json is fresh), and let go of again once the game has been gone for a while: while it is up, Steam shows the
/// player as "playing" that app, which must not outlive the game.
/// </summary>
public sealed class SteamRuntime(Func<ISteamApi> create, Func<bool> gameAlive, Func<long>? clock = null,
    TimeSpan? grace = null, TimeSpan? retryAfter = null) : IDisposable
{
    readonly object _gate = new();
    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly long _graceMs = (long)(grace ?? TimeSpan.FromSeconds(60)).TotalMilliseconds;
    readonly long _retryMs = (long)(retryAfter ?? TimeSpan.FromSeconds(3)).TotalMilliseconds;
    ISteamApi? _api;
    long _lastAlive, _nextTry, _nextAliveCheck;
    string? _lastError, _lastLogged;
    bool _unsupported;

    public string? LastError { get { lock (_gate) return _lastError; } }

    /// <summary>The library cannot be used at all (already logged once); Steam stays off.</summary>
    public bool Unsupported { get { lock (_gate) return _unsupported; } }

    /// <summary>Steam itself refused to start (not: the game is not running yet); cleared once it is up.</summary>
    public bool SteamFailed { get { lock (_gate) return _lastLogged is not null; } }

    /// <summary>The live Steam connection, starting it if needed; null while that is not possible (see LastError).</summary>
    public ISteamApi? Acquire()
    {
        lock (_gate)
        {
            if (_api is not null)
                return _api;
            if (_unsupported)
                return null;
            var now = _now();
            if (now < _nextTry)
                return null;
            _nextTry = now + _retryMs;
            if (!gameAlive())
            {
                _lastError = "the game is not running (its out.json is stale)";
                return null;
            }
            try
            {
                _api = create();
                _lastAlive = now;
                _lastError = _lastLogged = null;
                RelayLogger.Info($"[STEAM] Connected to Steam as {_api.MyName}.");
            }
            catch (SteamUnsupportedException ex)
            {
                // The library itself is unusable: say so once and stay off, never retry.
                _unsupported = true;
                _lastError = ex.Message;
                RelayLogger.Error($"[STEAM] {ex.Message}");
            }
            catch (Exception ex)
            {
                // The same problem again every few seconds is logged once.
                if (ex.Message != _lastLogged)
                    RelayLogger.Error($"[STEAM] Could not start Steam: {ex.Message}");
                _lastLogged = _lastError = ex.Message;
            }
            return _api;
        }
    }

    /// <summary>One turn of the pump: lets go of Steam after the grace period without a game, then runs its callbacks.</summary>
    public ISteamApi? Poll(List<SteamInbound> inbound)
    {
        lock (_gate)
        {
            var now = _now();
            if (_api is not null && now >= _nextAliveCheck)
            {
                _nextAliveCheck = now + 1000;
                if (gameAlive())
                    _lastAlive = now;
                else if (now - _lastAlive > _graceMs)
                {
                    RelayLogger.Info("[STEAM] The game is gone; letting go of Steam.");
                    ReleaseLocked();
                }
            }
        }
        var api = Acquire();
        if (api is null)
            return null;
        lock (_gate)
            api.Pump(inbound);
        return api;
    }

    void ReleaseLocked()
    {
        var api = _api;
        _api = null;
        _nextTry = _now() + _retryMs;
        try
        {
            api?.Dispose();
        }
        catch (Exception ex) { RelayLogger.Error($"[STEAM] Shutdown: {ex.Message}"); }
    }

    public void Dispose()
    {
        lock (_gate)
            ReleaseLocked();
    }
}
