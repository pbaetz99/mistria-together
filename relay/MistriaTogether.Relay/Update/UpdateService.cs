using System.Diagnostics;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Update;

/// <summary>
/// The background run that installs a staged update: only when the relay has run 30 s, the game has been closed for 20 s,
/// the bundle is newer than what is installed and fewer than 3 tries failed. At start it first undoes an install the last run left half done.
/// With no update to install it looks, once per start, at the extension package the last bundle brought (<see cref="ExtPackage"/>).
/// </summary>
public sealed class UpdateService(UpdateStore store, UpdateInstaller installer, IGameProbe game, Func<DateTime>? clock = null, Action<string>? log = null, ExtPackage? ext = null)
{
    public static readonly TimeSpan PollEvery = TimeSpan.FromSeconds(5), RelayAge = TimeSpan.FromSeconds(30),
        GameClosedFor = TimeSpan.FromSeconds(20), RetryAfterFailure = TimeSpan.FromSeconds(60), RetryAfterNoNetwork = TimeSpan.FromMinutes(10);
    readonly Func<DateTime> _clock = clock ?? (() => DateTime.UtcNow);
    readonly Action<string> _log = log ?? (text => Logging.RelayLogger.Info("[UPDATE] " + text));
    DateTime? _startedAt, _closedSince;
    DateTime _nextTry = DateTime.MinValue, _nextExt = DateTime.MinValue;
    bool _extSettled;

    /// <summary>True after an install replaced the relay exe: the caller shuts down and restarts (UpdateRestart).</summary>
    public bool RestartWanted { get; private set; }

    public async Task RunAsync(CancellationToken ct)
    {
        await installer.RecoverAsync(ct);
        if (ext is not null)
            await ext.RecoverAsync(ct);
        while (!ct.IsCancellationRequested && !RestartWanted)
        {
            try
            {
                await TickAsync(ct);
                await Task.Delay(PollEvery, ct);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex)
            {
                // Whatever it was, the service keeps running: a dead service would leave her without updates until the next restart.
                _log($"update check failed: {ex.Message}");
                _nextTry = _clock() + RetryAfterFailure;
            }
        }
    }

    /// <summary>One look at the conditions; returns what the installer did, or null when it was not time.</summary>
    public async Task<InstallOutcome?> TickAsync(CancellationToken ct)
    {
        var now = _clock();
        _startedAt ??= now;
        if (game.Running())
        {
            _closedSince = null;
            return null;
        }
        _closedSince ??= now;
        if (now - _closedSince < GameClosedFor)
            return null;
        if (await installer.CompletePendingAsync(ct))
            return null;
        if (now - _startedAt < RelayAge || now < _nextTry)
            return null;
        if (store.Staged is not { } staged || staged.Seq <= store.InstalledSeq || store.Attempts(staged.Id) >= RelayLimits.MaxUpdateAttempts)
        {
            await SyncExtAsync(now, ct);
            return null;
        }
        _log($"game closed for {GameClosedFor.TotalSeconds:0} s, installing seq {staged.Seq}");
        var outcome = await installer.InstallAsync(staged, ct);
        if (outcome.Result == InstallResult.Failed)
            _nextTry = now + RetryAfterFailure;
        else if (outcome.Why.StartsWith(MomiRunner.DownloadFailed, StringComparison.Ordinal))
            _nextTry = now + RetryAfterNoNetwork;
        RestartWanted = outcome.Result == InstallResult.Installed;
        return outcome;
    }

    /// <summary>The package of the last bundle, once per start; a wait (game started, no network, no MOMI named yet) is looked at again later.</summary>
    async Task SyncExtAsync(DateTime now, CancellationToken ct)
    {
        if (ext is null || _extSettled || now < _nextExt)
            return;
        var result = await ext.SyncAsync(ct);
        // Failed is tried again too (a scanner holding a file a moment); the attempt counter ends it with GaveUp.
        if (result is ExtResult.Deferred or ExtResult.Failed or ExtResult.NoPin or ExtResult.NoNetwork)
            _nextExt = now + (result is ExtResult.Deferred or ExtResult.Failed ? RetryAfterFailure : RetryAfterNoNetwork);
        else
            _extSettled = true;
    }
}

/// <summary>
/// Starting the new relay after an install and finding out whether it came up (docs/PLAN-AUTOUPDATE.md section 9).
/// The new process writes update/restart_ok with the nonce it was given; the old one waits for that, and otherwise ends the
/// new one by its process object (never by name) and rolls back.
/// </summary>
public static class UpdateRestart
{
    public const string Flag = "--restarted";

    /// <summary>The handover of a relay that renamed itself: the same handshake as <see cref="Flag"/>, but it finishes no install and shows no "updated" hint.</summary>
    public const string RenamedFlag = "--renamed";

    public static string NewNonce() => Convert.ToHexStringLower(System.Security.Cryptography.RandomNumberGenerator.GetBytes(8));

    public static string? NonceOf(string[] args) => NonceAfter(args, Flag);

    public static string? RenamedNonceOf(string[] args) => NonceAfter(args, RenamedFlag);

    static string? NonceAfter(string[] args, string flag) => Array.IndexOf(args, flag) is var i and >= 0 && i + 1 < args.Length ? args[i + 1] : null;

    /// <summary>The original arguments (an old --restarted or --renamed pair removed) plus the new nonce behind <paramref name="flag"/>, as one command line.</summary>
    public static string CommandLine(string[] args, string nonce, string flag = Flag)
    {
        var kept = new List<string>();
        for (var i = 0; i < args.Length; i++)
            if (args[i] is Flag or RenamedFlag)
                i++;
            else
                kept.Add(args[i]);
        kept.Add(flag);
        kept.Add(nonce);
        return string.Join(' ', kept.Select(Quote));
    }

    static string Quote(string arg) =>
        arg.Length > 0 && arg.All(c => !char.IsWhiteSpace(c) && c != '"') ? arg : "\"" + arg.Replace("\"", "\\\"") + "\"";

    /// <summary>Not through the shell (UseShellExecute = false). This does NOT fix Windows W7b: an exe that cannot start still shows an error dialog and the old relay waits on it (VM 09.12.2026: dialog despite false, 3 min 21 s). Open, comes in 5.5.4: SetErrorMode / PE check.</summary>
    public static ProcessStartInfo StartInfo(string exePath, string[] args, string nonce, string flag = Flag) =>
        new(exePath) { WorkingDirectory = Path.GetDirectoryName(exePath)!, UseShellExecute = false, Arguments = CommandLine(args, nonce, flag) };

    public static Process? Start(string exePath, string[] args, string nonce, string flag = Flag) => Process.Start(StartInfo(exePath, args, nonce, flag));

    public static void WriteOk(UpdateStore store, string nonce)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(store.RestartOkFile)!);
        File.WriteAllText(store.RestartOkFile, nonce);
        if (store.LegacyRestartOkFile == store.RestartOkFile)
            return;
        try
        {
            Directory.CreateDirectory(store.Root);
            File.WriteAllText(store.LegacyRestartOkFile, nonce); // for the 5.5.2 relay that started this one; a mod can block it, then that relay rolls back
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }

    /// <summary>Waits until restart_ok holds this nonce. A file with another nonce does not count.</summary>
    public static async Task<bool> WaitOkAsync(UpdateStore store, string nonce, TimeSpan timeout, CancellationToken ct = default)
    {
        var until = DateTime.UtcNow + timeout;
        do
        {
            try
            {
                if (File.ReadAllText(store.RestartOkFile).Trim() == nonce)
                    return true;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
            await Task.Delay(250, ct);
        } while (DateTime.UtcNow < until);
        return false;
    }
}
