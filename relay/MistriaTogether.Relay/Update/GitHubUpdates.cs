using System.Net;
using System.Security.Cryptography;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Update;

/// <summary>
/// Fetches updates from the GitHub releases of pbaetz99/mistria-together (plans/github-updates.md). GitHub is only transport:
/// the offer file is the signed header of the bundle (<see cref="OfferAsset"/>), and the bundle is checked in full with the built-in
/// key before it is staged; the installer and the restart are the same as for a bundle from the host (which stays as fallback).
/// Plain release download URLs, no API and no token: one small request per hour does not come near any rate limit.
/// </summary>
public sealed class GitHubUpdates
{
    public const string DefaultBase = "https://github.com/pbaetz99/mistria-together/releases/latest/download/";
    public const string OfferAsset = "offer.mmph", BundleAsset = "bundle.mmpu";
    public static readonly TimeSpan FirstCheck = TimeSpan.FromMinutes(2), CheckEvery = TimeSpan.FromHours(1),
        OfferTimeout = TimeSpan.FromSeconds(30), BundleTimeout = TimeSpan.FromMinutes(30);
    // github.com redirects release assets to release-assets.githubusercontent.com (seen 11.12.2026); objects.* is the older target.
    static readonly string[] Hosts = ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"];
    const int MaxRedirects = 5;
    const int MaxOfferBytes = 12 + UpdateBundle.MaxManifestBytes + 64;
    const long DiskMargin = 200L << 20;

    readonly UpdateStore _store;
    readonly byte[]? _key;
    readonly string _base;
    readonly HttpClient _http;
    readonly Func<string, long> _free;
    readonly Action<string> _log;

    public GitHubUpdates(UpdateStore store, byte[]? key, string? baseUrl = null, HttpMessageHandler? handler = null,
        Func<string, long>? freeBytes = null, Action<string>? log = null)
    {
        _store = store;
        _key = key;
        _base = (baseUrl ?? DefaultBase).TrimEnd('/') + "/";
        // Redirects are followed by hand, so every hop is checked; no cookies, no proxy credentials of ours.
        _http = new HttpClient(handler ?? new SocketsHttpHandler { AllowAutoRedirect = false, UseCookies = false, ConnectTimeout = TimeSpan.FromSeconds(20) })
            { Timeout = Timeout.InfiniteTimeSpan };
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("mt-relay");
        _free = freeBytes ?? (path => new DriveInfo(Path.GetPathRoot(Path.GetFullPath(path))!).AvailableFreeSpace);
        _log = log ?? (text => Logging.RelayLogger.Info("[UPDATE] " + text));
    }

    public async Task RunAsync(CancellationToken ct)
    {
        try
        {
            await Task.Delay(FirstCheck, ct);
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    await CheckAsync(ct);
                }
                catch (Exception ex) when (ex is not OperationCanceledException || !ct.IsCancellationRequested)
                {
                    _log($"GitHub check failed: {ex.Message}"); // offline, proxy, timeout: the host path still works, next try in an hour
                }
                await Task.Delay(CheckEvery, ct);
            }
        }
        catch (OperationCanceledException) { }
    }

    /// <summary>One look at GitHub; returns what happened ("staged", "up to date", "nothing published", or why not).</summary>
    public async Task<string> CheckAsync(CancellationToken ct)
    {
        if (_key is null)
            return Say("no update key built in; GitHub not asked");
        var head = new MemoryStream();
        using (var t = Timed(ct, OfferTimeout))
            if (!await FetchAsync(_base + OfferAsset, MaxOfferBytes, head, null, t.Token))
                return "nothing published";
        var offer = head.ToArray();
        if (UpdateBundle.TryReadHeader(offer, _key, out var header) is { } bad)
            return Say($"GitHub offer refused: {bad}");
        if (offer.Length != header!.DataOffset)
            return Say("GitHub offer refused: not exactly a bundle header");
        var (seq, version) = (header.Manifest.Seq, header.Manifest.Version);
        if (seq <= Math.Max(_store.InstalledSeq, _store.Staged?.Seq ?? 0))
            return "up to date";
        var mark = "gh-" + Convert.ToHexStringLower(SHA256.HashData(offer));
        if (_store.Attempts(mark) >= RelayLimits.MaxUpdateAttempts)
            return Say($"GitHub seq {seq} failed {RelayLimits.MaxUpdateAttempts} times before; ignored", once: true);
        // The installer counts by bundle id and clears staged after a dry run or its last failure: without this, the same bundle came again every hour.
        if (LastStaged(mark) is { } doneId && _store.Attempts(doneId) >= RelayLimits.MaxUpdateAttempts)
        {
            _store.Exhaust(mark);
            return Say($"GitHub seq {seq} was tried here already; ignored", once: true);
        }
        if (_store.JournalStep is not (null or "done" or "rolled_back"))
            return "an install is under way";
        if (header.TotalLength > RelayLimits.MaxUpdateBundleBytes)
            return Say($"GitHub seq {seq} refused: {header.TotalLength} bytes is too big");
        Directory.CreateDirectory(_store.GitHubDir);
        if (_free(_store.GitHubDir) < header.TotalLength + DiskMargin)
            return Say($"not enough free disk space for GitHub seq {seq}");

        var part = Path.Combine(_store.GitHubDir, "bundle.part");
        Say($"GitHub offers seq {seq} ({Logging.RelayLogger.Untrusted(version)}), {header.TotalLength} bytes: downloading");
        string? problem;
        try
        {
            await using (var file = new FileStream(part, FileMode.Create, FileAccess.Write, FileShare.None))
            using (var t = Timed(ct, BundleTimeout))
            {
                void Progress(long done)
                {
                    var percent = (int)(done * 100 / header.TotalLength);
                    if (_store.ProgressDue(percent, Environment.TickCount64))
                        _store.WriteStatus("downloading", seq, version, progress: percent);
                }
                if (!await FetchAsync(_base + BundleAsset, header.TotalLength, file, Progress, t.Token, exact: true))
                    return Say($"GitHub has the offer for seq {seq} but no bundle");
            }
            problem = Check(part, offer, seq, out var id);
            if (problem is null)
            {
                if (!_store.Stage(part, new StagedUpdate(id!, seq, version)))
                    return Say($"GitHub seq {seq} not staged: the same or a newer bundle is staged already");
                _store.WriteJson(LastStagedFile, new System.Text.Json.Nodes.JsonObject { ["mark"] = mark, ["id"] = id });
                return Say($"staged seq {seq} ({Logging.RelayLogger.Untrusted(version)}) from GitHub");
            }
        }
        finally { UpdateStore.TryDelete(part); }
        _store.AddAttempt(mark);
        return Say($"GitHub bundle seq {seq} refused: {problem}");
    }

    string LastStagedFile => Path.Combine(_store.Safe, "github.json");

    /// <summary>The bundle id the offer <paramref name="mark"/> brought last time; null when it was another offer.</summary>
    string? LastStaged(string mark) =>
        _store.ReadJson(LastStagedFile) is { } node && node["mark"]?.ToString() == mark && node["id"]?.ToString() is { } id && UpdateIds.IsId(id) ? id : null;

    /// <summary>The same checks as a bundle from the host: it is the bundle the offer named (same signed header), whole, signed, and newer.</summary>
    string? Check(string path, byte[] offer, long seq, out string? id)
    {
        id = null;
        var start = new byte[offer.Length];
        using (var read = File.OpenRead(path))
            if (read.Length < offer.Length || read.ReadAtLeast(start, offer.Length, throwOnEndOfStream: false) != offer.Length || !start.AsSpan().SequenceEqual(offer))
                return "the bundle is not the one the offer named";
        if (UpdateBundle.VerifyFile(path, _key, out var header) is { } problem)
            return problem;
        if (header!.Manifest.Seq != seq || seq <= _store.InstalledSeq)
            return "the bundle is not newer than what is installed";
        id = UpdateBundle.HashFile(path);
        return null;
    }

    static CancellationTokenSource Timed(CancellationToken ct, TimeSpan limit)
    {
        var t = CancellationTokenSource.CreateLinkedTokenSource(ct);
        t.CancelAfter(limit);
        return t;
    }

    /// <summary>
    /// GET over HTTPS to an allowed host only, redirects checked hop by hop, at most <paramref name="maxBytes"/> written.
    /// False on 404 (nothing published there). URLs are not logged: the redirect targets carry signed query strings.
    /// </summary>
    async Task<bool> FetchAsync(string url, long maxBytes, Stream target, Action<long>? progress, CancellationToken ct, bool exact = false)
    {
        var uri = new Uri(url);
        for (var hop = 0; ; hop++)
        {
            if (uri.Scheme != Uri.UriSchemeHttps || !Hosts.Contains(uri.IdnHost, StringComparer.OrdinalIgnoreCase) || !uri.IsDefaultPort)
                throw new InvalidDataException($"download from {uri.Scheme}://{uri.IdnHost} is not allowed");
            using var request = new HttpRequestMessage(HttpMethod.Get, uri);
            using var response = await _http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct);
            if ((int)response.StatusCode is 301 or 302 or 303 or 307 or 308)
            {
                if (hop >= MaxRedirects || response.Headers.Location is not { } next)
                    throw new InvalidDataException("too many or empty redirects");
                uri = new Uri(uri, next);
                continue;
            }
            if (response.StatusCode == HttpStatusCode.NotFound)
                return false;
            if (!response.IsSuccessStatusCode)
                throw new HttpRequestException($"GitHub answered {(int)response.StatusCode}");
            if (response.Content.Headers.ContentLength > maxBytes)
                throw new InvalidDataException("the file is bigger than announced");
            await using var body = await response.Content.ReadAsStreamAsync(ct);
            var buffer = new byte[81920];
            long done = 0;
            for (int n; (n = await body.ReadAsync(buffer, ct)) > 0;)
            {
                if ((done += n) > maxBytes)
                    throw new InvalidDataException("the file is bigger than announced");
                await target.WriteAsync(buffer.AsMemory(0, n), ct);
                progress?.Invoke(done);
            }
            if (exact && done != maxBytes)
                throw new IOException("the download ended early"); // a cut connection, not a bad bundle: not counted as a try
            return true;
        }
    }

    readonly HashSet<string> _said = [];

    string Say(string text, bool once = false)
    {
        if (!once || _said.Add(text))
            _log(text);
        return text;
    }
}
