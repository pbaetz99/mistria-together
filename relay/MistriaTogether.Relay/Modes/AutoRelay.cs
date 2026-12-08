using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Modes;

public sealed class AutoRelay
{
    readonly int _defaultPort;
    readonly string _mpDir;
    readonly string _remotePath;
    readonly StatusReporter _reporter;
    readonly Func<string, CancellationToken, Task<RelayControl?>> _readControl;
    readonly Func<int, string, bool, CancellationToken, Task<int>> _runHost;
    readonly Func<string, int, string, CancellationToken, Task<int>> _runClient;
    readonly Action<bool>? _setSteam;
    readonly Func<CancellationToken, Task<int>>? _runWait;
    readonly Func<long, int, string, CancellationToken, Task<int>>? _runInvited;
    readonly Action<LastSession>? _remember;
    readonly Func<CancellationToken, Task<int>>? _runIdle;
    readonly IGameProbe? _game;
    readonly Func<DateTime> _clock;

    /// <param name="setSteam">Opens or closes the running host's Steam door; called when only the Steam box changed.</param>
    /// <param name="runWait">Role off with the Steam box ticked: listens for Steam invitations until the next change.</param>
    /// <param name="runInvited">A join that answers an invitation (the number the game read from steam_invite.json): port, code.</param>
    /// <param name="remember">Told about every real session started (UpdateDoor.Remember).</param>
    /// <param name="runIdle">Role off: the update door (UpdateDoor.RunAsync), next to the Steam wait when that runs too.</param>
    /// <param name="game">Host or join counts as off while the game has been closed 20 s (quit to the desktop keeps the role).</param>
    public AutoRelay(int defaultPort, string mpDir, string remotePath, StatusReporter reporter,
        Func<string, CancellationToken, Task<RelayControl?>> readControl,
        Func<int, string, bool, CancellationToken, Task<int>> runHost,
        Func<string, int, string, CancellationToken, Task<int>> runClient,
        Action<bool>? setSteam = null, Func<CancellationToken, Task<int>>? runWait = null,
        Func<long, int, string, CancellationToken, Task<int>>? runInvited = null,
        Action<LastSession>? remember = null, Func<CancellationToken, Task<int>>? runIdle = null,
        IGameProbe? game = null, Func<DateTime>? clock = null)
    {
        _game = game;
        _clock = clock ?? (() => DateTime.UtcNow);
        _remember = remember;
        _runIdle = runIdle;
        _defaultPort = defaultPort;
        _mpDir = mpDir;
        _remotePath = remotePath;
        _reporter = reporter;
        _readControl = readControl;
        _runHost = runHost;
        _runClient = runClient;
        _setSteam = setSteam;
        _runWait = runWait;
        _runInvited = runInvited;
    }

    public async Task<int> RunAsync(CancellationToken ct)
    {
        var path = Path.Combine(_mpDir, "mp_control.json");
        long lastSeq = -1;
        CancellationTokenSource? sessionCts = null;
        Task? sessionTask = null;
        // What the running session was started with. The mod rewrites the control file (new seq) on every tick of a box and
        // when it restores its role on load; unless something below changed, the partner must not be dropped for that.
        (string Mode, string Where, int Port, string Code, long Invite, bool Waits)? running = null;
        var runningSteam = false;
        var lastAway = false;
        var nextLook = DateTime.MinValue;
        DateTime? closedSince = null;

        // Same rule as UpdateService: looked at every 5 s, closed once it has been gone 20 s.
        bool GameAway()
        {
            if (_game is null)
                return false;
            var now = _clock();
            if (now >= nextLook)
            {
                nextLook = now + UpdateService.PollEvery;
                if (_game.Running())
                    closedSince = null;
                else
                    closedSince ??= now;
            }
            return closedSince is { } since && now - since >= UpdateService.GameClosedFor;
        }

        async Task TearDownAsync()
        {
            running = null;
            if (sessionCts is null)
                return;
            await sessionCts.CancelAsync();
            if (sessionTask is not null)
                try
                {
                    await sessionTask;
                }
                catch { }
            sessionCts.Dispose();
            sessionCts = null;
            sessionTask = null;
            try
            {
                File.Delete(_remotePath);
            }
            catch { }
        }

        _reporter.Set("idle", "off", 0);
        while (!ct.IsCancellationRequested)
        {
            // A session that died of an exception used to leave its last status (e.g. "listening") on show for good.
            if (sessionTask is { IsFaulted: true } died)
            {
                RelayLogger.Error($"[AUTO] Session ended: {died.Exception?.GetBaseException().Message}");
                _reporter.Set("error", running?.Mode ?? "off", 0, "relay_error");
                sessionTask = null;
            }
            var control = await _readControl(path, ct);
            var away = GameAway();
            if (control is { } value && (value.Seq != lastSeq || away != lastAway))
            {
                lastSeq = value.Seq;
                lastAway = away;
                // Only the title writes off; quitting to the desktop leaves host or join behind. With the game gone the
                // update door runs instead, and the session from the control file comes back with the game.
                var mode = away && (value.Mode is "host" or "join") ? "off" : value.Mode;
                var port = value.Port > 0 ? value.Port : _defaultPort;
                // A host ignores the address; a joiner's target is the address, or Steam.
                // A pasted address often carries a stray space; the socket would resolve "10.0.0.2 " as a host name and fail.
                var ip = value.Ip.Trim();
                var where = mode == "join" ? (value.JoinsOverSteam ? RelayControl.SteamAddress : ip) : "";
                var invite = mode == "join" && _runInvited is not null ? value.Invite ?? 0 : 0;
                var waits = value.Mode == "off" && value.Steam && _runWait is not null;
                var wanted = (mode, where, port, value.JoinCode, invite, waits);
                // A session that ended by itself (failed, port busy) is started again by the next write, as before.
                if (running == wanted && sessionTask is { IsCompleted: false })
                {
                    // Only the Steam box moved: open or close the Steam door; UDP peers stay.
                    if (mode == "host" && value.Steam != runningSteam)
                    {
                        runningSteam = value.Steam;
                        _setSteam?.Invoke(runningSteam);
                    }
                }
                else
                {
                    await TearDownAsync();
                    if (mode == "host")
                    {
                        _reporter.Set("listening", "host", 0);
                        sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                        sessionTask = _runHost(port, value.JoinCode, value.Steam, sessionCts.Token);
                        running = wanted;
                        _remember?.Invoke(new LastSession("host", "", port, value.JoinCode));
                        runningSteam = value.Steam;
                    }
                    else if (mode == "join")
                    {
                        _reporter.Set("connecting", "join", 0);
                        sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                        sessionTask = invite > 0
                            ? _runInvited!(invite, port, value.JoinCode, sessionCts.Token)
                            : _runClient(value.JoinsOverSteam ? RelayControl.SteamAddress : ip, port, value.JoinCode, sessionCts.Token);
                        running = wanted;
                        _remember?.Invoke(new LastSession("join", invite > 0 ? RelayControl.SteamAddress : where, port, value.JoinCode));
                    }
                    else
                    {
                        _reporter.Set("idle", "off", 0);
                        if (waits || _runIdle is not null)
                        {
                            sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                            sessionTask = Task.WhenAll(waits ? _runWait!(sessionCts.Token) : Task.CompletedTask,
                                _runIdle?.Invoke(sessionCts.Token) ?? Task.CompletedTask);
                            running = wanted;
                        }
                    }
                }
            }
            try
            {
                await Task.Delay(50, ct);
            }
            catch (OperationCanceledException) { break; }
        }
        await TearDownAsync();
        return 0;
    }
}
