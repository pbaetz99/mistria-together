using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// The host's Steam door as a switch: the host session keeps running (UDP peers stay) while the "Play over Steam" box is
/// ticked and unticked. Open starts a fresh inner listener (and so Steam), closed ends it and lets go of Steam.
/// </summary>
public sealed class SteamDoor(Func<IPeerListener> create, bool open) : IPeerListener
{
    readonly object _gate = new();
    bool _open = open;
    (PeerEvents Events, string Key, Func<bool> HasRoom, CancellationToken Ct)? _session;
    CancellationTokenSource? _innerCts;
    Task _inner = Task.CompletedTask;

    public async Task RunAsync(PeerEvents events, string key, Func<bool> hasRoom, CancellationToken ct)
    {
        lock (_gate)
        {
            _session = (events, key, hasRoom, ct);
            if (_open)
                StartLocked();
        }
        try
        {
            await Task.Delay(Timeout.Infinite, ct);
        }
        catch (OperationCanceledException) { }
        Task last;
        lock (_gate)
        {
            _session = null;
            StopLocked();
            last = _inner;
        }
        await last;
    }

    public void Set(bool open)
    {
        lock (_gate)
        {
            if (_open == open)
                return;
            _open = open;
            if (_session is null)
                return;
            if (open)
                StartLocked();
            else
                StopLocked();
        }
    }

    void StartLocked()
    {
        var (events, key, hasRoom, ct) = _session!.Value;
        var cts = _innerCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        var previous = _inner;
        // Steam is shut down by the old listener before the new one starts it again.
        _inner = Task.Run(async () =>
        {
            await previous;
            try
            {
                await create().RunAsync(events, key, hasRoom, cts.Token);
            }
            catch (OperationCanceledException) { }
            catch (Exception ex) { RelayLogger.Error($"[STEAM] Steam door ended: {ex.Message}"); }
            finally { cts.Dispose(); }
        });
        RelayLogger.Info("[STEAM] Steam door opened.");
    }

    void StopLocked()
    {
        if (_innerCts is null)
            return;
        try
        {
            _innerCts.Cancel();
        }
        catch (ObjectDisposedException) { }
        _innerCts = null;
        RelayLogger.Info("[STEAM] Steam door closed.");
    }
}
