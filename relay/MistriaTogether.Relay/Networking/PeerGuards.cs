using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Networking;

public enum BindResult
{
    Ok,
    /// <summary>The connection moved from its old id to a free one; the old id is released.</summary>
    Rebound,
    Invalid,
    Mismatch,
    Duplicate,
}

/// <summary>Binds each connection to one player_id at a time. player_id is opaque.</summary>
public sealed class PlayerBindings
{
    readonly object _gate = new();
    readonly Dictionary<string, object> _ownerById = new();
    readonly Dictionary<object, string> _idByOwner = new();

    public BindResult Bind(object owner, string? playerId)
    {
        if (string.IsNullOrWhiteSpace(playerId) || playerId.Length > RelayLimits.MaxPlayerIdChars)
            return BindResult.Invalid;
        lock (_gate)
        {
            var holder = _ownerById.GetValueOrDefault(playerId);
            var hasBound = _idByOwner.TryGetValue(owner, out var bound);
            if (hasBound && bound == playerId)
                return ReferenceEquals(holder, owner) ? BindResult.Ok : BindResult.Duplicate;
            // Someone else's id: a new connection is turned away, a bound one only loses this packet.
            if (holder is not null)
                return hasBound ? BindResult.Mismatch : BindResult.Duplicate;
            // A free id. For a bound connection this replaces a stale one (e.g. a leftover out.json sent first).
            var rebound = hasBound && ReleaseLocked(owner) is not null;
            _ownerById[playerId] = owner;
            _idByOwner[owner] = playerId;
            return rebound ? BindResult.Rebound : BindResult.Ok;
        }
    }

    /// <summary>The local player comes from our own out.json and is trusted: its id always wins.</summary>
    public void BindLocal(object owner, string playerId)
    {
        lock (_gate)
        {
            ReleaseLocked(owner);
            _ownerById[playerId] = owner;
            _idByOwner[owner] = playerId;
        }
    }

    /// <summary>Returns the released id, or null when the owner held none (or lost it to the local player).</summary>
    public string? Release(object owner)
    {
        lock (_gate)
            return ReleaseLocked(owner);
    }

    string? ReleaseLocked(object owner)
    {
        if (!_idByOwner.Remove(owner, out var id) ||
            !ReferenceEquals(_ownerById.GetValueOrDefault(id), owner))
            return null;
        _ownerById.Remove(id);
        return id;
    }
}

/// <summary>Snapshot rate limit: one snapshot at a time, and a minimum gap between them.</summary>
public sealed class SnapshotRequestGate(TimeSpan minInterval)
{
    readonly object _gate = new();
    bool _busy;
    DateTime? _last;

    public bool TryBegin(DateTime now)
    {
        lock (_gate)
        {
            if (_busy || (_last is { } last && now - last < minInterval))
                return false;
            _busy = true;
            return true;
        }
    }

    public void End(DateTime now)
    {
        lock (_gate)
        {
            _busy = false;
            _last = now;
        }
    }
}
