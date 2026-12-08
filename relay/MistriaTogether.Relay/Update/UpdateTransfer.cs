using System.Security.Cryptography;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Update;

/// <summary>How a transfer sends: all packets of one call go out together (a host takes the session's write lock once). False = not sent, try again later.</summary>
public interface IUpdateLink
{
    Task<bool> SendAsync(IReadOnlyList<byte[]> packets, CancellationToken ct);
}

/// <summary>
/// One session's side of the update exchange (docs/PLAN-AUTOUPDATE.md section 6), both ways round: it offers the bundle in
/// update/offer when there is one, and it fetches a partner's bundle when that is newer than what is installed or staged.
/// The partner is asked for 32 pieces at a time, so state packets never wait behind megabytes of update.
/// Nothing a partner sends is trusted: the signature decides (UpdateBundle), this class only bounds traffic and disk.
/// </summary>
public sealed class UpdateTransfer
{
    public static readonly TimeSpan StartDelay = TimeSpan.FromSeconds(15);
    public static readonly TimeSpan RetryAfter = TimeSpan.FromSeconds(20);
    const int ChunkBytes = RelayLimits.UpdateChunkBytes;
    const long DiskMargin = 200L << 20; // what the download must leave free on her disk

    sealed class Download(UpdateOffer offer, FileStream part)
    {
        public readonly UpdateOffer Offer = offer;
        public readonly FileStream Part = part;
        public int Next, WinFrom, WinCount;
        public bool Awaiting, HeaderChecked;
        public DateTime LastGet, LastActivity;
        public int LoggedPercent;
    }

    readonly UpdateStore _store;
    readonly OfferSource? _source;
    readonly byte[]? _key;
    readonly IUpdateLink _link;
    readonly Func<bool> _bound, _snapshotBusy;
    readonly Func<DateTime> _clock;
    readonly Action<string> _log;
    readonly Func<string, long> _free;
    readonly SemaphoreSlim _gate = new(1, 1);
    readonly DateTime _connectedAt;
    readonly HashSet<string> _loggedOnce = [];
    UpdateOffer? _offer;
    Download? _download;
    string? _offeredId;
    string? _servedId;
    int _servedQuarter;
    DateTime _lastServed = DateTime.MinValue;

    public UpdateTransfer(UpdateStore store, OfferSource? source, byte[]? publicKey, IUpdateLink link, Func<bool> bound, Func<bool>? snapshotBusy = null,
        Func<DateTime>? clock = null, Action<string>? log = null, Func<string, long>? freeBytes = null)
    {
        _free = freeBytes ?? (path => new DriveInfo(Path.GetPathRoot(Path.GetFullPath(path))!).AvailableFreeSpace);
        _store = store;
        _source = source;
        _key = publicKey;
        _link = link;
        _bound = bound;
        _snapshotBusy = snapshotBusy ?? (() => false);
        _clock = clock ?? (() => DateTime.UtcNow);
        _log = log ?? RelayLogger.Info;
        _connectedAt = _clock();
    }

    /// <summary>True while a bundle is being fetched.</summary>
    public bool Downloading => _download is not null;

    void Say(string text) => _log("[UPDATE] " + text);

    void SayOnce(string text)
    {
        if (_loggedOnce.Add(text))
            Say(text);
    }

    static byte[] Json(IRelayMessage message) => RelayPacketCodec.EncodeJson(message);

    // ---------------------------------------------------------------- the clock tick of the session loop

    public async Task TickAsync(CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try
        {
            var now = _clock();
            await OfferAsync(ct);
            if (_download is { } d)
            {
                if (d.Awaiting && now - d.LastActivity >= RetryAfter)
                {
                    Say($"no answer for {RetryAfter.TotalSeconds:0} s, asking again for piece {d.Next}");
                    d.Awaiting = false;
                }
                if (!d.Awaiting)
                    await RequestAsync(d, now, ct);
            }
            else if (_offer is { } offer && now - _connectedAt >= StartDelay && _bound() && !_snapshotBusy())
                await StartAsync(offer, now, ct);
        }
        finally { _gate.Release(); }
    }

    async Task OfferAsync(CancellationToken ct)
    {
        if (_source is null || !_bound())
            return;
        var current = _source.Refresh();
        if (current?.Id == _offeredId)
            return;
        var packets = new List<byte[]>();
        if (_offeredId is not null)
            packets.Add(Json(new UpdateGone(_offeredId)));
        if (current is not null)
            packets.Add(Json(new UpdateOffer(current.Id, current.Seq, current.Version, current.Size, UpdateOffer.ChunksFor(current.Size))));
        if (packets.Count > 0 && !await _link.SendAsync(packets, ct))
            return; // not sent: the same change is tried again next tick
        _offeredId = current?.Id;
    }

    // ---------------------------------------------------------------- messages from the partner

    public async Task OnControlAsync(IUpdateControl message, CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try
        {
            switch (message)
            {
                case UpdateOffer offer:
                    OnOffer(offer);
                    break;
                case UpdateGone gone:
                    OnGone(gone);
                    break;
                case UpdateGet get:
                    await ServeAsync(get, ct);
                    break;
            }
        }
        finally { _gate.Release(); }
    }

    void OnOffer(UpdateOffer offer)
    {
        if (_key is null)
        {
            SayOnce("a partner offers an update, but this relay has no update key built in; ignored");
            return;
        }
        var have = Math.Max(_store.InstalledSeq, _store.Staged?.Seq ?? 0);
        if (offer.Seq <= have)
        {
            SayOnce($"offer seq {offer.Seq} is not newer than seq {have}; ignored");
            return;
        }
        if (_store.Attempts(offer.Id) >= RelayLimits.MaxUpdateAttempts)
        {
            SayOnce($"offer seq {offer.Seq} failed {RelayLimits.MaxUpdateAttempts} times before; ignored");
            return;
        }
        if (_download is { } d && d.Offer.Id != offer.Id)
        {
            if (offer.Seq <= d.Offer.Seq)
                return;
            Abort(d, "a newer offer came", countAttempt: false);
        }
        if (_download is not null)
            return; // the same bundle again
        _offer = offer;
        Say($"offer seq {offer.Seq} ({LogText(offer.Version)}) from the partner, {offer.Size} bytes: accepted");
    }

    void OnGone(UpdateGone gone)
    {
        if (_download is { } d && d.Offer.Id == gone.Id)
            Abort(d, "the partner no longer has this bundle", countAttempt: false);
        if (_offer?.Id == gone.Id)
            _offer = null;
    }

    static string LogText(string text) => RelayLogger.Untrusted(text);

    // ---------------------------------------------------------------- serving

    async Task ServeAsync(UpdateGet get, CancellationToken ct)
    {
        var now = _clock();
        var current = _source?.Current;
        if (current is null || current.Id != get.Id || !_bound())
            return;
        var chunks = UpdateOffer.ChunksFor(current.Size);
        if (get.From + (long)get.Count > chunks || now - _lastServed < RelayLimits.UpdateServeMinInterval)
            return;
        _lastServed = now;
        if (!_source!.StillCurrent(current))
        {
            await _link.SendAsync([Json(new UpdateGone(current.Id))], ct);
            _source.Refresh(force: true);
            return;
        }
        var packets = new List<byte[]>(get.Count);
        try
        {
            await using var file = new FileStream(current.Path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            file.Seek((long)get.From * ChunkBytes, SeekOrigin.Begin);
            var buffer = new byte[ChunkBytes];
            for (var i = get.From; i < get.From + get.Count; i++)
            {
                var want = (int)Math.Min(ChunkBytes, current.Size - (long)i * ChunkBytes);
                await file.ReadExactlyAsync(buffer.AsMemory(0, want), ct);
                packets.Add(RelayPacketCodec.EncodeUpdateChunk(current.Id, i, buffer.AsSpan(0, want)));
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            SayOnce($"cannot read the offered bundle: {ex.Message}");
            return;
        }
        if (await _link.SendAsync(packets, ct))
            Served(current, get.From + get.Count, chunks);
    }

    /// <summary>The partner's download as the host sees it, at 25/50/75/100 %, each once per bundle (a repeated window says nothing new).</summary>
    void Served(OfferedBundle bundle, int upTo, int chunks)
    {
        if (_servedId != bundle.Id)
            (_servedId, _servedQuarter) = (bundle.Id, 0);
        var quarter = (int)((long)upTo * 4 / chunks);
        if (quarter <= _servedQuarter)
            return;
        _servedQuarter = quarter;
        Say($"partner has fetched {quarter * 25} % of seq {bundle.Seq} ({LogText(bundle.Version)})");
    }

    // ---------------------------------------------------------------- fetching

    async Task StartAsync(UpdateOffer offer, DateTime now, CancellationToken ct)
    {
        try
        {
            Directory.CreateDirectory(_store.IncomingDir);
            _store.ClearIncoming(except: offer.Id + ".part");
            var already = File.Exists(_store.IncomingPart(offer.Id)) ? new FileInfo(_store.IncomingPart(offer.Id)).Length : 0;
            if (_free(_store.IncomingDir) < Math.Max(offer.Size - already, 0) + DiskMargin)
            {
                SayOnce($"not enough free disk space for offer seq {offer.Seq}; not downloaded");
                _offer = null;
                return;
            }
            var part = new FileStream(_store.IncomingPart(offer.Id), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.Read);
            // Resume: keep whole pieces only (a file of exactly the offered size is complete; a longer one is not ours to trust).
            var keep = part.Length == offer.Size ? offer.Size : part.Length > offer.Size ? 0 : part.Length / ChunkBytes * ChunkBytes;
            part.SetLength(keep);
            part.Seek(keep, SeekOrigin.Begin);
            var download = new Download(offer, part) { Next = (int)((keep + ChunkBytes - 1) / ChunkBytes), LastActivity = now };
            _download = download;
            if (download.Next > 0)
                Say($"resuming at piece {download.Next} of {offer.Chunks}");
            if (download.Next >= offer.Chunks)
            {
                await FinishAsync(download);
                return;
            }
            await RequestAsync(download, now, ct);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Say($"cannot open the download file: {ex.Message}");
            if (_download is { } open)
                Abort(open, ex.Message, countAttempt: false);
            _offer = null;
        }
    }

    async Task RequestAsync(Download d, DateTime now, CancellationToken ct)
    {
        if (now - d.LastGet < RelayLimits.UpdateRequestMinInterval || !_bound())
            return;
        var count = Math.Min(RelayLimits.UpdateWindowChunks, d.Offer.Chunks - d.Next);
        if (!await _link.SendAsync([Json(new UpdateGet(d.Offer.Id, d.Next, count))], ct))
            return;
        d.WinFrom = d.Next;
        d.WinCount = count;
        d.Awaiting = true;
        d.LastGet = d.LastActivity = now;
    }

    public async Task OnChunkAsync(RelayPacket packet, CancellationToken ct)
    {
        if (!RelayPacketCodec.TryDecodeUpdateChunk(packet, out var chunk))
            return;
        await _gate.WaitAsync(ct);
        try
        {
            if (_download is not { Awaiting: true } d || !chunk.IdPrefix.AsSpan().SequenceEqual(Convert.FromHexString(d.Offer.Id.AsSpan(0, RelayLimits.UpdateIdPrefixBytes * 2))))
            {
                SayOnce("a piece nobody asked for arrived; dropped");
                return;
            }
            var last = d.Offer.Chunks - 1;
            var expected = chunk.Index == last ? (int)(d.Offer.Size - (long)last * ChunkBytes) : ChunkBytes;
            if (chunk.Index != d.Next || chunk.Index >= d.WinFrom + d.WinCount || chunk.Data.Length != expected)
            {
                SayOnce($"piece {chunk.Index} is out of order or the wrong size; dropped");
                return;
            }
            await d.Part.WriteAsync(chunk.Data, ct);
            d.Next++;
            d.LastActivity = _clock();
            Progress(d);
            if (d.Next == d.Offer.Chunks)
            {
                await FinishAsync(d);
                return;
            }
            if (d.Next < d.WinFrom + d.WinCount)
                return;
            d.Awaiting = false;
            await d.Part.FlushAsync(ct);
            if (!d.HeaderChecked && !CheckHeader(d))
                return;
            await RequestAsync(d, _clock(), ct); // refused until 100 ms have passed; the next tick asks then
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // Disk full or a locked file: this download ends, the session (and the game's traffic on it) goes on.
            if (_download is { } failed)
                Abort(failed, $"disk problem: {ex.Message}", countAttempt: false);
        }
        finally { _gate.Release(); }
    }

    void Progress(Download d)
    {
        var percent = (int)((long)d.Next * 100 / d.Offer.Chunks);
        if (percent / 10 > d.LoggedPercent / 10)
        {
            d.LoggedPercent = percent;
            Say($"downloading {percent / 10 * 10} %");
        }
        if (_store.ProgressDue(percent, Environment.TickCount64))
            _store.WriteStatus("downloading", d.Offer.Seq, d.Offer.Version, progress: percent);
    }

    /// <summary>
    /// As soon as the header is in the file (a few KB), its signature and its promises are checked, so a fake bundle costs
    /// a few KB of traffic, not its full size. False when the download was given up.
    /// </summary>
    bool CheckHeader(Download d)
    {
        var limit = 12 + UpdateBundle.MaxManifestBytes + 64;
        var prefix = new byte[(int)Math.Min(d.Part.Length, limit)];
        using (var read = new FileStream(d.Part.Name, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            read.ReadExactly(prefix);
        var total = UpdateBundle.HeaderLength(prefix);
        if (total == 0 || prefix.Length < total)
            return true; // header not complete yet: look again after the next window
        BundleHeader? header = null;
        var problem = total < 0 ? "not an update bundle" : UpdateBundle.TryReadHeader(prefix, _key, out header);
        if (problem is null && (header!.Manifest.Seq != d.Offer.Seq || header.Manifest.Version != d.Offer.Version || header.TotalLength != d.Offer.Size))
            problem = "the bundle does not hold what the offer promised";
        if (problem is not null)
        {
            Abort(d, problem, countAttempt: true);
            return false;
        }
        d.HeaderChecked = true;
        return true;
    }

    async Task FinishAsync(Download d)
    {
        await d.Part.FlushAsync();
        d.Part.Dispose();
        var path = _store.IncomingPart(d.Offer.Id);
        string? problem = null;
        BundleHeader? header = null;
        if (new FileInfo(path).Length != d.Offer.Size)
            problem = "the file has the wrong length";
        else if (UpdateBundle.HashFile(path) != d.Offer.Id)
            problem = "the bundle does not match its id";
        else
            problem = UpdateBundle.VerifyFile(path, _key, out header);
        if (problem is null && (header!.Manifest.Seq != d.Offer.Seq || header.Manifest.Seq <= _store.InstalledSeq))
            problem = "the bundle is not newer than what is installed";
        if (problem is not null)
        {
            Abort(d, problem, countAttempt: true);
            return;
        }
        Directory.CreateDirectory(_store.StagedDir);
        if (_store.Staged is { } older && older.Id != d.Offer.Id)
            _store.ClearStaged(older.Id);
        File.Move(path, _store.StagedBundle(d.Offer.Id), overwrite: true);
        _store.SetStaged(new StagedUpdate(d.Offer.Id, d.Offer.Seq, d.Offer.Version));
        _store.WriteStatus("staged", d.Offer.Seq, d.Offer.Version);
        _download = null;
        _offer = null;
        Say($"staged seq {d.Offer.Seq} ({LogText(d.Offer.Version)})");
    }

    void Abort(Download d, string why, bool countAttempt)
    {
        try { d.Part.Dispose(); } catch (IOException) { } // the buffered tail may not fit on a full disk
        UpdateStore.TryDelete(_store.IncomingPart(d.Offer.Id));
        if (countAttempt)
            _store.AddAttempt(d.Offer.Id);
        _download = null;
        _offer = null;
        Say($"download of seq {d.Offer.Seq} stopped: {why}");
    }

    /// <summary>Ends a download without deleting its file (the session is over); the next offer resumes it.</summary>
    public void Close()
    {
        _download?.Part.Dispose();
        _download = null;
    }
}
