namespace MistriaTogether.Relay.Update;

/// <summary>What a relay needs for the update exchange: its store, the bundle it offers, and the key that decides what it accepts.</summary>
public sealed record UpdateKit(UpdateStore Store, OfferSource Source, byte[]? Key, Func<DateTime>? Clock = null)
{
    /// <param name="clock">Only for tests that must not wait 15 real seconds.</param>
    /// <param name="safeDir">See <see cref="UpdateStore.Safe"/>.</param>
    public static UpdateKit For(string mpDir, byte[]? key, Func<DateTime>? clock = null, string? safeDir = null)
    {
        var store = new UpdateStore(mpDir, safeDir);
        return new UpdateKit(store, new OfferSource(store, key, clock), key, clock);
    }

    public UpdateTransfer NewTransfer(IUpdateLink link, Func<bool> bound, Func<bool>? snapshotBusy = null, Func<DateTime>? clock = null) =>
        new(Store, Source, Key, link, bound, snapshotBusy, clock ?? Clock);

    /// <summary>Sends and receives through <paramref name="transfer"/> until <paramref name="ct"/> ends, then lets go of the download file.</summary>
    public static async Task RunLoopAsync(UpdateTransfer transfer, CancellationToken ct)
    {
        try
        {
            while (!ct.IsCancellationRequested)
            {
                await transfer.TickAsync(ct);
                await Task.Delay(100, ct);
            }
        }
        catch (Exception ex) when (ex is OperationCanceledException or ObjectDisposedException) { }
        catch (Exception ex) { Logging.RelayLogger.Error($"[UPDATE] {ex.Message}"); }
        finally { transfer.Close(); }
    }
}
