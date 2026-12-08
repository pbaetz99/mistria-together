using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// The guest's wait mode: the game runs with role "off" and the Steam box on, and this holds the one Steam connection to hear
/// "Join Game" / an invitation from a friend (callback 337, or the command line Steam started the game with). The invitation
/// is kept in the <see cref="InviteStore"/> (its token never reaches a file) and shown to the player through steam_invite.json.
/// Owns the runtime; it ends before a host or join session opens their own (one SteamAPI_Init at a time).
/// </summary>
public sealed class SteamInviteListener : IDisposable
{
    public const string FileName = "steam_invite.json";
    const int PumpMs = 100;

    readonly SteamRuntime _runtime;
    readonly string _mpDir;
    readonly InviteStore _store;
    readonly StatusReporter? _reporter;
    string? _reported;
    readonly List<(ulong Friend, string Connect)> _joins = [];
    ISteamApi? _api;
    long _shown;

    internal SteamInviteListener(SteamRuntime runtime, string mpDir, InviteStore store, StatusReporter? reporter = null)
    {
        _runtime = runtime;
        _mpDir = mpDir;
        _store = store;
        _reporter = reporter;
    }

    string Path => System.IO.Path.Combine(_mpDir, FileName);

    public Task<int> RunAsync(CancellationToken ct) =>
        Task.Factory.StartNew(() => Loop(ct), CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);

    int Loop(CancellationToken ct)
    {
        var inbound = new List<SteamInbound>();
        DropFile(); // a relay that died mid-wait left its file: the game would show that invitation as new and "Join" would find no entry
        RelayLogger.Info("[STEAM] Waiting for invitations over Steam.");
        try
        {
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    inbound.Clear();
                    Step(_runtime.Poll(inbound));
                }
                catch (Exception ex) { RelayLogger.Error($"[STEAM] Invitation loop: {ex.Message}"); }
                if (_shown != 0 && _store.Expire(_shown))
                {
                    DropFile();
                    _shown = 0;
                }
                ct.WaitHandle.WaitOne(PumpMs);
            }
        }
        finally
        {
            Dispose();
        }
        return 0;
    }

    void Step(ISteamApi? current)
    {
        // The game's status row: can an invitation arrive at all (Steam up) or not (Steam not running, library missing, game not seen)?
        var detail = current is null ? "steam_off" : "steam_waiting";
        if (detail != _reported)
        {
            _reported = detail;
            _reporter?.Set("idle", "off", 0, detail);
        }
        if (!ReferenceEquals(current, _api))
        {
            if (_api is not null)
                _api.JoinRequested -= OnJoinRequested;
            _api = current;
            if (current is null)
                return;
            current.JoinRequested += OnJoinRequested;
            // Steam started the game for this very click: the invitation is in the command line, once.
            var line = current.LaunchCommandLine();
            if (SteamInvite.TryParseLaunchLine(line, out var host, out var token) && _store.FirstSight(line) && current.IsFriend(host))
                Offer(current, host, token);
        }
        if (_api is null)
            return;
        // Handled after the pump, not inside Steam's callback.
        var joins = _joins.ToArray();
        _joins.Clear();
        foreach (var (friend, connect) in joins)
            Handle(_api, friend, connect);
    }

    // Called from RunCallbacks on this same thread.
    void OnJoinRequested(ulong friend, string connect) => _joins.Add((friend, connect));

    void Handle(ISteamApi api, ulong friend, string connect)
    {
        // The string comes from outside: it must parse, name the friend who sent it, and that friend must be one of ours.
        if (!SteamInvite.TryParse(connect, out var host, out var token))
            RelayLogger.Error("[STEAM] Ignored a join request that is not ours.");
        else if (host != friend)
            RelayLogger.Error("[STEAM] Ignored a join request whose host is not its sender.");
        else if (!api.IsFriend(friend))
            RelayLogger.Error("[STEAM] Ignored a join request from someone who is not a friend.");
        else
            Offer(api, host, token);
    }

    void Offer(ISteamApi api, ulong host, string? token)
    {
        var entry = _store.Add(host, token);
        var name = SteamWire.CleanName(api.NameOf(host));
        if (SteamInvite.WriteJson(Path, new { seq = entry.Seq, from = name, token = token is not null }))
            _shown = entry.Seq;
        RelayLogger.Info($"[STEAM] {name} invited us to their farm{(token is null ? "" : " (with a token)")}.");
    }

    void DropFile()
    {
        try
        {
            File.Delete(Path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }

    /// <summary>Lets go of Steam and of our file.</summary>
    public void Dispose()
    {
        if (_api is not null)
            _api.JoinRequested -= OnJoinRequested;
        _api = null;
        if (_shown != 0)
            DropFile();
        _runtime.Dispose();
    }
}
