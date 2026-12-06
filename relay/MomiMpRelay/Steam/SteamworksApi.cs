using System.Runtime.InteropServices;
using MomiMpRelay.Logging;

namespace MomiMpRelay.Steam;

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

    // Everything below runs under this lock: Steam's API is not meant to be called from two threads at once.
    readonly object _lock = new();
    readonly IntPtr[] _received = new IntPtr[ReceiveBatch];
    readonly SteamFlat _f;
    readonly IntPtr _user, _friends, _messages, _utils;
    readonly int _pipe;
    bool _shutDown;

    SteamworksApi(SteamFlat flat)
    {
        _f = flat;
        _pipe = flat.GetPipe();
        _user = flat.User();
        _friends = flat.Friends();
        _messages = flat.Messages();
        _utils = flat.Utils();
    }

    public static ISteamApi Create(string libraryPath, uint appId)
    {
        var flat = SteamFlat.Load(libraryPath);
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
                friends.Add(new SteamFriend(id, SteamWire.CleanName(Text(_f.FriendsGetPersonaNameOf(_friends, id))), app));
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

    public SteamSendResult Send(ulong to, byte[] data)
    {
        var identity = stackalloc byte[SteamFlat.IdentityBytes];
        _f.IdentitySetSteamId(identity, to);
        int result;
        lock (_lock)
            fixed (byte* bytes = data)
                result = _shutDown ? 2 : _f.MessagesSend(_messages, identity, bytes, (uint)data.Length, SendFlags, Channel);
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
                        inbound.Add(new SteamInbound(_f.IdentityGetSteamId(message + SteamFlat.MessageIdentity), bytes));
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
                            _f.MessagesAccept(_messages, identity);
                        else
                            RelayLogger.Info($"[STEAM] Ignored a session request from {id}: not a Steam friend.");
                        break;
                    case SteamFlat.SessionFailedCallback:
                        RelayLogger.Error($"[STEAM] Session with {_f.IdentityGetSteamId(identity)} failed: end reason {*(int*)(identity + SteamFlat.FailedEndReason)} ({Text(identity + SteamFlat.FailedEndText)})");
                        break;
                }
            }
            finally { _f.DispatchFree(_pipe); }
        }
    }

    public void Dispose()
    {
        lock (_lock)
        {
            if (_shutDown)
                return;
            _shutDown = true;
            _f.Shutdown();
        }
    }
}
