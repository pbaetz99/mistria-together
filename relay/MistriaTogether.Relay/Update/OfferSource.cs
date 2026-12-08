using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Update;

public sealed record OfferedBundle(string Id, long Seq, string Version, long Size, string Path, long Stamp);

/// <summary>
/// The bundle this relay hands to its partner: update/offer/bundle.mmpu, offered only when its signature holds.
/// Looked at again only when size or time of the file changed, and at most every 5 seconds.
/// </summary>
public sealed class OfferSource(UpdateStore store, byte[]? publicKey, Func<DateTime>? clock = null)
{
    static readonly TimeSpan CheckEvery = TimeSpan.FromSeconds(5);
    readonly object _gate = new();
    readonly Func<DateTime> _clock = clock ?? (() => DateTime.UtcNow);
    DateTime _checkedAt = DateTime.MinValue;
    long _stamp = -1;
    OfferedBundle? _current;

    public OfferedBundle? Current
    {
        get
        {
            lock (_gate)
                return _current;
        }
    }

    /// <summary>Looks at the offer file when due. <paramref name="force"/> skips the 5 second wait.</summary>
    public OfferedBundle? Refresh(bool force = false)
    {
        lock (_gate)
        {
            var now = _clock();
            if (!force && now - _checkedAt < CheckEvery)
                return _current;
            _checkedAt = now;
            var path = store.OfferFile;
            var info = new FileInfo(path);
            var stamp = info.Exists ? info.Length ^ info.LastWriteTimeUtc.Ticks : -1;
            if (stamp == _stamp)
                return _current;
            _stamp = stamp;
            _current = info.Exists ? Check(path, info.Length, stamp) : null;
            return _current;
        }
    }

    /// <summary>False when the file changed since <paramref name="bundle"/> was read, so a piece of it must not be sent.</summary>
    public bool StillCurrent(OfferedBundle bundle)
    {
        var info = new FileInfo(bundle.Path);
        return info.Exists && (info.Length ^ info.LastWriteTimeUtc.Ticks) == bundle.Stamp;
    }

    OfferedBundle? Check(string path, long length, long stamp)
    {
        try
        {
            if (UpdateBundle.VerifyFile(path, publicKey, out var header) is { } problem)
            {
                RelayLogger.Error($"[UPDATE] The bundle in the offer folder is not offered: {problem}.");
                return null;
            }
            var offered = new OfferedBundle(UpdateBundle.HashFile(path), header!.Manifest.Seq, header.Manifest.Version, length, path, stamp);
            RelayLogger.Info($"[UPDATE] offer seq {offered.Seq} ({offered.Version}), {length} bytes");
            return offered;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            _stamp = -1; // locked right now (being copied in): look again on the next round
            return null;
        }
    }
}
