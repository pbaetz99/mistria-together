using System.Runtime.InteropServices;
using System.Text;
using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Steam;

/// <summary>The real thing: ISteamNetworkingMessages and friends through Steam's flat API (<see cref="SteamFlat"/>), in the game's own Steam library.</summary>
sealed unsafe class SteamworksApi : ISteamApi
{
    const int SendRateBytesPerSecond = 1024 * 1024;
    const int Channel = 0, ReceiveBatch = 64, MaxBatchesPerPump = 8;
    const int SendReliable = 8, SendAutoRestartBrokenSession = 32; // k_nSteamNetworkingSend_*
    // Reliable, and a session Steam dropped (relay hiccup) is opened again by the next send.
    const int SendFlags = SendReliable | SendAutoRestartBrokenSession;
    const int ResultOk = 1, ResultLimitExceeded = 25; // EResult
    const int FriendFlagImmediate = 4; // EFriendFlags
    const int ConfigSendRateMin = 10, ConfigSendRateMax = 11, ScopeGlobal = 1, TypeInt32 = 1; // ESteamNetworkingConfig*
    const int CloseDrainMs = 1000, CloseDrainStepMs = 20;

    // Everything below runs under this lock: Steam's API is not meant to be called from two threads at once.
    readonly object _lock = new();
    readonly IntPtr[] _received = new IntPtr[ReceiveBatch];
    readonly SteamFlat _f;
    readonly IntPtr _user, _friends, _apps, _messages, _utils;
    const int MaxEarlyJoins = 4;
    readonly HashSet<int> _traced = [];
    readonly HashSet<ulong> _peers = []; // everyone we may have a session with; closed before Steam is let go of
    readonly int _pipe;
    bool _shutDown, _presenceSet; // _presenceSet: we set rich presence, so we clear it before letting go

    SteamworksApi(SteamFlat flat)
    {
        _f = flat;
        _pipe = flat.GetPipe();
        _user = flat.User();
        _friends = flat.Friends();
        _apps = flat.Apps();
        _messages = flat.Messages();
        _utils = flat.Utils();
    }

    // A click that arrives in the very first pump comes before anyone could subscribe; it is kept (a few at most) until someone does.
    readonly List<(ulong, string)> _earlyJoins = [];
    Action<ulong, string>? _joinRequested;

    public event Action<ulong, string>? JoinRequested
    {
        add
        {
            (ulong, string)[] early;
            lock (_earlyJoins)
            {
                _joinRequested += value;
                early = [.. _earlyJoins];
                _earlyJoins.Clear();
            }
            foreach (var (friend, connect) in early)
                value?.Invoke(friend, connect);
        }
        remove
        {
            lock (_earlyJoins)
                _joinRequested -= value;
        }
    }

    public static ISteamApi Create(string libraryPath, uint appId) => Create(SteamFlat.Load(libraryPath), appId);

    internal static ISteamApi Create(SteamFlat flat, uint appId)
    {
        SteamLibrary.SetAppId(appId);
        var error = stackalloc byte[1024];
        var result = flat.InitFlat(error);
        if (result != 0)
        {
            var message = Marshal.PtrToStringUTF8((IntPtr)error);
            throw new IOException(result switch
            {
                2 => "Steam is not running. Start Steam first.",
                3 => "Steam and the game's Steam library do not match; update Steam.",
                _ => string.IsNullOrWhiteSpace(message) ? $"Steam refused to start (code {result})." : message,
            });
        }
        flat.DispatchInit(); // callbacks are fetched by Pump, not delivered behind our back
        var api = new SteamworksApi(flat);
        flat.UtilsInitRelay(api._utils);
        api.RaiseSendRate();
        return api;
    }

    /// <summary>
    /// Steam sends about 256 KB/s by default, which would make the 2 MB world take 8 s; ask for 1 MiB/s. Best effort: if Steam
    /// ignores it the snapshot is just slower (the probe prints the real speed).
    /// </summary>
    void RaiseSendRate()
    {
        var value = SendRateBytesPerSecond;
        foreach (var setting in new[] { ConfigSendRateMin, ConfigSendRateMax })
            if (_f.UtilsSetConfig(_utils, setting, ScopeGlobal, IntPtr.Zero, TypeInt32, (byte*)&value) == 0)
                RelayLogger.Error($"[STEAM] Steam did not take the send rate setting {setting}.");
    }

    public ulong MyId { get { lock (_lock) return _f.UserGetSteamId(_user); } }
    public string MyName { get { lock (_lock) return SteamWire.CleanName(Text(_f.FriendsGetPersonaName(_friends))); } }

    static string Text(byte* utf8) => Marshal.PtrToStringUTF8((IntPtr)utf8) ?? "";

    public string RelayStatus
    {
        get
        {
            var status = stackalloc byte[SteamFlat.RelayStatusBytes];
            int availability;
            lock (_lock)
                availability = _f.UtilsRelayStatus(_utils, status);
            var debug = Text(status + SteamFlat.RelayStatusDebugText);
            return AvailabilityName(availability) + (debug.Length == 0 ? "" : $" ({debug})");
        }
    }

    static string AvailabilityName(int value) => value switch
    {
        -102 => "CannotTry", -101 => "Failed", -100 => "Previously", -10 => "Retrying", 0 => "Unknown", 1 => "NeverTried",
        2 => "Waiting", 3 => "Attempting", 100 => "Current", _ => value.ToString(),
    };

    public IReadOnlyList<SteamFriend> Friends()
    {
        lock (_lock)
        {
            var count = _f.FriendsGetCount(_friends, FriendFlagImmediate);
            var friends = new List<SteamFriend>(Math.Max(count, 0));
            var game = stackalloc byte[SteamFlat.FriendGameInfoBytes];
            for (var i = 0; i < count; i++)
            {
                var id = _f.FriendsGetByIndex(_friends, i, FriendFlagImmediate);
                // The first 8 bytes are the CGameID; its low 24 bits are the app.
                var app = _f.FriendsGetGamePlayed(_friends, id, game) != 0 ? (uint)(*(ulong*)game & 0xFFFFFF) : 0u;
                var online = _f.FriendsGetPersonaState(_friends, id) != 0; // EPersonaState 0 = offline
                friends.Add(new SteamFriend(id, SteamWire.CleanName(Text(_f.FriendsGetPersonaNameOf(_friends, id))), app, online));
            }
            return friends;
        }
    }

    public string NameOf(ulong id)
    {
        lock (_lock)
            return SteamWire.CleanName(Text(_f.FriendsGetPersonaNameOf(_friends, id)));
    }

    public bool IsFriend(ulong id)
    {
        lock (_lock)
            return _f.FriendsHasFriend(_friends, id, FriendFlagImmediate) != 0;
    }

    // Keys and connect strings are ours (ASCII); the zero byte ends the C string.
    static byte[] CString(string text) => Encoding.UTF8.GetBytes(text + "\0");

    public void SetRichPresence(string key, string value)
    {
        byte[] k = CString(key), v = CString(value);
        bool ok;
        lock (_lock)
        {
            fixed (byte* kp = k, vp = v)
                ok = !_shutDown && _f.FriendsSetRichPresence(_friends, kp, vp) != 0;
            _presenceSet |= ok;
        }
        if (!ok)
            RelayLogger.Error($"[STEAM] Steam did not take the rich presence key {key}.");
    }

    public void ClearRichPresence()
    {
        lock (_lock)
            if (!_shutDown)
            {
                _f.FriendsClearRichPresence(_friends);
                _presenceSet = false;
            }
    }

    public bool InviteUserToGame(ulong friend, string connect)
    {
        var text = CString(connect);
        lock (_lock)
            fixed (byte* bytes = text)
                return !_shutDown && _f.FriendsInviteUserToGame(_friends, friend, bytes) != 0;
    }

    public string LaunchCommandLine()
    {
        var line = stackalloc byte[1024];
        int length;
        lock (_lock)
            length = _shutDown ? 0 : _f.AppsGetLaunchCommandLine(_apps, line, 1024);
        return length > 0 ? Text(line) : "";
    }

    public SteamSendResult Send(ulong to, byte[] data)
    {
        var identity = stackalloc byte[SteamFlat.IdentityBytes];
        _f.IdentitySetSteamId(identity, to);
        int result;
        lock (_lock)
            fixed (byte* bytes = data)
            {
                result = _shutDown ? 2 : _f.MessagesSend(_messages, identity, bytes, (uint)data.Length, SendFlags, Channel);
                if (!_shutDown)
                    _peers.Add(to);
            }
        switch (result)
        {
            case ResultOk:
                return SteamSendResult.Ok;
            case ResultLimitExceeded:
                return SteamSendResult.LimitExceeded;
            default:
                RelayLogger.Error($"[STEAM] Send failed: EResult {result}");
                return SteamSendResult.Failed;
        }
    }

    public void Pump(List<SteamInbound> inbound)
    {
        lock (_lock)
        {
            if (_shutDown)
                return;
            RunCallbacks();
            fixed (IntPtr* received = _received)
                for (var batch = 0; batch < MaxBatchesPerPump; batch++)
                {
                    var count = _f.MessagesReceive(_messages, Channel, received, ReceiveBatch);
                    for (var i = 0; i < count; i++)
                    {
                        var message = (byte*)received[i];
                        var bytes = new byte[*(int*)(message + SteamFlat.MessageSize)];
                        Marshal.Copy(*(IntPtr*)message, bytes, 0, bytes.Length);
                        var from = _f.IdentityGetSteamId(message + SteamFlat.MessageIdentity);
                        _peers.Add(from);
                        inbound.Add(new SteamInbound(from, bytes));
                        _f.MessageRelease(received[i]);
                    }
                    if (count < ReceiveBatch)
                        break;
                }
        }
    }

    void RunCallbacks()
    {
        _f.DispatchRunFrame(_pipe);
        SteamFlat.CallbackMsg callback;
        while (_f.DispatchNext(_pipe, &callback) != 0)
        {
            try
            {
                var identity = (byte*)callback.Param; // both callbacks start with the other side's identity
                switch (callback.Id)
                {
                    case SteamFlat.SessionRequestCallback:
                        // Only friends get a session; for anyone else the request lapses and their messages are dropped.
                        var id = _f.IdentityGetSteamId(identity);
                        if (_f.FriendsHasFriend(_friends, id, FriendFlagImmediate) != 0)
                        {
                            _peers.Add(id);
                            _f.MessagesAccept(_messages, identity);
                        }
                        else
                        {
                            // Closed, not left to lapse: a pending request is a session too when Steam is let go of.
                            _f.MessagesClose(_messages, identity);
                            RelayLogger.Info($"[STEAM] Ignored a session request from {id}: not a Steam friend.");
                        }
                        break;
                    case SteamFlat.SessionFailedCallback:
                        RelayLogger.Error($"[STEAM] Session with {_f.IdentityGetSteamId(identity)} failed: end reason {*(int*)(identity + SteamFlat.FailedEndReason)} ({Text(identity + SteamFlat.FailedEndText)})");
                        break;
                    case SteamFlat.JoinRequestedCallback:
                        OnJoinRequested(callback);
                        break;
                    default:
                        // Phase 0 trace: which callbacks Steam hands this process, once per id.
                        if (_traced.Add(callback.Id))
                            RelayLogger.Info($"[STEAM] cb id={callback.Id} size={callback.Size}");
                        break;
                }
            }
            finally { _f.DispatchFree(_pipe); }
        }
    }

    void OnJoinRequested(SteamFlat.CallbackMsg callback)
    {
        // The size is Steam's word; read no further than it says, and never past the 256 characters of the string.
        var room = Math.Min(callback.Size - SteamFlat.JoinRequestedText, SteamFlat.RichPresenceValueChars);
        RelayLogger.Info($"[STEAM] cb id={callback.Id} size={callback.Size} (join requested)");
        if (room <= 0)
            return;
        var text = (byte*)callback.Param + SteamFlat.JoinRequestedText;
        var length = 0;
        while (length < room && text[length] != 0)
            length++;
        try
        {
            var friend = *(ulong*)callback.Param;
            var connect = Encoding.UTF8.GetString(text, length);
            Action<ulong, string>? handler;
            lock (_earlyJoins)
            {
                handler = _joinRequested;
                if (handler is null && _earlyJoins.Count < MaxEarlyJoins)
                    _earlyJoins.Add((friend, connect));
            }
            handler?.Invoke(friend, connect);
        }
        catch (Exception ex) { RelayLogger.Error($"[STEAM] Join request handler: {ex.Message}"); }
    }

    public void Dispose()
    {
        lock (_lock)
        {
            if (_shutDown)
                return;
            if (_presenceSet)
                _f.FriendsClearRichPresence(_friends); // a farm that is gone must not keep its "Join Game"
            try
            {
                CloseSessions();
            }
            finally
            {
                _shutDown = true;
                _f.Shutdown();
            }
        }
    }

    /// <summary>
    /// Steam's networking thread outlives SteamAPI_Shutdown: a session still open then is torn down against objects the
    /// shutdown freed, and steamclient.so crashes the relay (SEGV, 12.12.2026). So every session is closed first, and its
    /// close is let through (callbacks run, new requests closed) while the pipe is still there.
    /// </summary>
    void CloseSessions()
    {
        if (_peers.Count == 0)
            return;
        var identity = stackalloc byte[SteamFlat.IdentityBytes];
        foreach (var peer in _peers)
        {
            _f.IdentitySetSteamId(identity, peer);
            _f.MessagesClose(_messages, identity);
        }
        RelayLogger.Info($"[STEAM] Closed {_peers.Count} session(s) before letting go of Steam.");
        _peers.Clear();
        var until = Environment.TickCount64 + CloseDrainMs;
        SteamFlat.CallbackMsg callback;
        do
        {
            _f.DispatchRunFrame(_pipe);
            while (_f.DispatchNext(_pipe, &callback) != 0)
            {
                if (callback.Id == SteamFlat.SessionRequestCallback) // the partner, still sending, asks again
                    _f.MessagesClose(_messages, (byte*)callback.Param);
                _f.DispatchFree(_pipe);
            }
            Thread.Sleep(CloseDrainStepMs);
        }
        while (Environment.TickCount64 < until);
    }
}
