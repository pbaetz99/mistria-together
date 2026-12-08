using System.Text.Json;
using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// The host's side of Steam invites, run from the host listener's pump while Steam is up: rich presence ("Join Game" in
/// the friends list), the list of friends for the game's "Invite a Steam friend" row, and the invitations themselves.
/// The game only ever names a row of the list it was shown (SteamIDs do not survive GML's 64-bit-less numbers); the token
/// of an invitation lives in memory and in the invitation, in no file and no log line. Files: steam_friends.json (out),
/// steam_invite_req.json (in), steam_invite_ack.json (out).
/// </summary>
public sealed class SteamInviteHost(string mpDir, Func<long>? clock = null, Func<long>? unixSeconds = null, uint gameAppId = SteamWire.GameAppId)
{
    public const string FriendsFile = "steam_friends.json", RequestFile = "steam_invite_req.json", AckFile = "steam_invite_ack.json";
    public const int MaxFriends = 30, MaxRequestBytes = 512;
    const long ListEveryMs = 15_000, RequestEveryMs = 250, UnreadableGraceMs = 1_000;
    const string StatusText = "Hosting a farm";

    readonly Func<long> _now = clock ?? (() => Environment.TickCount64);
    readonly PendingTokens _tokens = new(clock);
    readonly List<ulong> _ids = [];
    string? _listKey; // null: nothing written yet, so even an empty list goes out once Steam is up (the game reads "no file" as "no Steam")
    long _rev = (unixSeconds ?? DateTimeOffset.UtcNow.ToUnixTimeSeconds)(), _nextList, _nextRequest, _unreadableSince;
    ISteamApi? _announced;

    string Path(string name) => System.IO.Path.Combine(mpDir, name);

    /// <summary>The valid token of an invited friend: their Hello is answered with a key made from it instead of the join code.</summary>
    public string? TokenFor(ulong friend) => _tokens.For(friend);

    /// <summary>The friend got in with their token: it stays their key for the rest of this host run (reconnects, no code needed).</summary>
    public void Joined(ulong friend, string token) => _tokens.Admit(friend, token);

    /// <summary>The friend failed their own token: it is void, the join code is their key again.</summary>
    public void Revoke(ulong friend) => _tokens.Revoke(friend);

    /// <summary>Files of an earlier run are void; so are its tokens (they never left memory).</summary>
    public void Start()
    {
        _tokens.Clear();
        DeleteFiles();
    }

    /// <summary>One turn of the pump: announce the farm when Steam came up, then keep the list and answer requests.</summary>
    public void Tick(ISteamApi api)
    {
        var now = _now();
        if (!ReferenceEquals(api, _announced))
        {
            _announced = api;
            api.SetRichPresence("connect", SteamInvite.Connect(api.MyId));
            api.SetRichPresence("status", StatusText);
            _nextList = 0;
        }
        if (now >= _nextList)
        {
            _nextList = now + ListEveryMs;
            PublishFriends(api);
        }
        if (now >= _nextRequest)
        {
            _nextRequest = now + RequestEveryMs;
            AnswerRequest(api);
        }
    }

    /// <summary>The door closes or the host ends: the farm is no longer joinable, nothing of ours stays behind.</summary>
    public void Stop(ISteamApi? api)
    {
        if (api is not null && ReferenceEquals(api, _announced))
            try
            {
                api.ClearRichPresence();
            }
            catch (Exception ex) { RelayLogger.Error($"[STEAM] Could not clear rich presence: {ex.Message}"); }
        _announced = null;
        _tokens.Clear();
        _ids.Clear();
        _listKey = null;
        DeleteFiles();
    }

    void PublishFriends(ISteamApi api)
    {
        // Those in the game first, then the others who are online; by name; the offline ones cannot use an invitation.
        var friends = api.Friends().Where(f => f.Online || f.GameAppId != 0)
            .OrderBy(f => f.GameAppId == gameAppId ? 0 : 1).ThenBy(f => SteamWire.CleanName(f.Name), StringComparer.OrdinalIgnoreCase)
            .ThenBy(f => f.Id).Take(MaxFriends).ToList();
        var key = string.Join('\n', friends.Select(f => $"{f.Id}|{SteamWire.CleanName(f.Name)}|{f.GameAppId == gameAppId}"));
        if (key == _listKey)
            return;
        _listKey = key;
        _rev++;
        _ids.Clear();
        _ids.AddRange(friends.Select(f => f.Id));
        Write(FriendsFile, new
        {
            rev = _rev,
            friends = friends.Select(f => new { name = SteamWire.CleanName(f.Name), online = true, playing = f.GameAppId == gameAppId }),
        });
    }

    void AnswerRequest(ISteamApi api)
    {
        var path = Path(RequestFile);
        if (!File.Exists(path))
            return;
        long rev = 0, index = -1, seq = 0;
        var parsed = false;
        var oversized = false;
        try
        {
            var bytes = File.ReadAllBytes(path);
            oversized = bytes.Length > MaxRequestBytes;
            if (!oversized)
            {
                using var doc = JsonDocument.Parse(bytes);
                var root = doc.RootElement;
                parsed = root.ValueKind == JsonValueKind.Object && Number(root, "rev", out rev) && Number(root, "index", out index) && Number(root, "seq", out seq);
            }
        }
        catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException) { }
        if (!parsed && !oversized)
        {
            // The game writes the file in two steps (create, then write): a read in between sees an empty or cut-off file.
            // Deleting it now would lose the request (on Linux the pending write lands on the unlinked inode), so it gets a moment.
            var now = _now();
            if (_unreadableSince == 0)
                _unreadableSince = now;
            if (now - _unreadableSince < UnreadableGraceMs)
                return;
        }
        _unreadableSince = 0;
        try
        {
            File.Delete(path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
        if (!parsed)
        {
            RelayLogger.Error("[STEAM] Ignored an unreadable invite request.");
            return;
        }
        if (rev != _rev || index < 0 || index >= _ids.Count)
        {
            Ack(seq, false, "", "stale");
            return;
        }
        var friend = _ids[(int)index];
        var name = SteamWire.CleanName(api.NameOf(friend));
        var token = _tokens.Issue(friend);
        if (api.InviteUserToGame(friend, SteamInvite.Connect(api.MyId, token)))
        {
            RelayLogger.Info($"[STEAM] Invited {name} to the farm.");
            Ack(seq, true, name, "");
            return;
        }
        _tokens.Revoke(friend);
        RelayLogger.Error($"[STEAM] Steam would not send the invitation to {name}.");
        Ack(seq, false, name, "steam");
    }

    static bool Number(JsonElement root, string name, out long value)
    {
        value = 0;
        return root.TryGetProperty(name, out var e) && e.ValueKind == JsonValueKind.Number && e.TryGetDouble(out var d)
            && d == Math.Floor(d) && Math.Abs(d) < 1e15 && (value = (long)d) == d;
    }

    void Ack(long seq, bool ok, string name, string why) => Write(AckFile, new { seq, ok, name, why });

    void Write(string file, object content) => SteamInvite.WriteJson(Path(file), content);

    void DeleteFiles()
    {
        foreach (var file in new[] { FriendsFile, RequestFile, AckFile })
            try
            {
                File.Delete(Path(file));
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }
}
