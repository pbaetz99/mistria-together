using System.Runtime.InteropServices;
using MomiMpRelay.Logging;
using Steamworks;

namespace MomiMpRelay.Steam;

/// <summary>The real thing: ISteamNetworkingMessages and friends through Steamworks.NET, in the game's own Steam library.</summary>
sealed class SteamworksApi : ISteamApi
{
    const int SendRateBytesPerSecond = 1024 * 1024;
    const int Channel = 0, ReceiveBatch = 64, MaxBatchesPerPump = 8;
    // Reliable, and a session Steam dropped (relay hiccup) is opened again by the next send.
    const int SendFlags = Constants.k_nSteamNetworkingSend_Reliable | Constants.k_nSteamNetworkingSend_AutoRestartBrokenSession;

    // Everything below runs under this lock: Steam's API is not meant to be called from two threads at once.
    readonly object _lock = new();
    readonly IntPtr[] _received = new IntPtr[ReceiveBatch];
    readonly Callback<SteamNetworkingMessagesSessionRequest_t> _request;
    readonly Callback<SteamNetworkingMessagesSessionFailed_t> _failed;
    bool _shutDown;

    SteamworksApi()
    {
        _request = Callback<SteamNetworkingMessagesSessionRequest_t>.Create(request =>
        {
            // Only friends get a session; for anyone else the request lapses and their messages are dropped.
            var id = request.m_identityRemote.GetSteamID64();
            if (SteamFriends.HasFriend(new CSteamID(id), EFriendFlags.k_EFriendFlagImmediate))
            {
                var identity = request.m_identityRemote;
                SteamNetworkingMessages.AcceptSessionWithUser(ref identity);
            }
            else
                RelayLogger.Info($"[STEAM] Ignored a session request from {id}: not a Steam friend.");
        });
        _failed = Callback<SteamNetworkingMessagesSessionFailed_t>.Create(f =>
            RelayLogger.Error($"[STEAM] Session with {f.m_info.m_identityRemote.GetSteamID64()} failed: {f.m_info.m_eEndReason} ({f.m_info.m_szEndDebug})"));
    }

    public static ISteamApi Create(string libraryPath, uint appId)
    {
        SteamLibrary.Install(libraryPath, typeof(SteamAPI).Assembly);
        SteamLibrary.SetAppId(appId);
        var result = SteamAPI.InitEx(out var message);
        if (result != ESteamAPIInitResult.k_ESteamAPIInitResult_OK)
            throw new IOException(result switch
            {
                ESteamAPIInitResult.k_ESteamAPIInitResult_NoSteamClient => "Steam is not running. Start Steam first.",
                ESteamAPIInitResult.k_ESteamAPIInitResult_VersionMismatch => "Steam and the game's Steam library do not match; update Steam.",
                _ => string.IsNullOrWhiteSpace(message) ? $"Steam refused to start ({result})." : message,
            });
        SteamNetworkingUtils.InitRelayNetworkAccess();
        RaiseSendRate();
        return new SteamworksApi();
    }

    /// <summary>
    /// Steam sends about 256 KB/s by default, which would make the 2 MB world take 8 s; ask for 1 MiB/s. Best effort: if Steam
    /// ignores it the snapshot is just slower (the probe prints the real speed).
    /// </summary>
    static void RaiseSendRate()
    {
        var value = Marshal.AllocHGlobal(sizeof(int));
        try
        {
            Marshal.WriteInt32(value, SendRateBytesPerSecond);
            foreach (var setting in new[] { ESteamNetworkingConfigValue.k_ESteamNetworkingConfig_SendRateMin, ESteamNetworkingConfigValue.k_ESteamNetworkingConfig_SendRateMax })
                if (!SteamNetworkingUtils.SetConfigValue(setting, ESteamNetworkingConfigScope.k_ESteamNetworkingConfig_Global, IntPtr.Zero,
                        ESteamNetworkingConfigDataType.k_ESteamNetworkingConfig_Int32, value))
                    RelayLogger.Error($"[STEAM] Steam did not take the send rate setting {setting}.");
        }
        finally { Marshal.FreeHGlobal(value); }
    }

    public ulong MyId { get { lock (_lock) return SteamUser.GetSteamID().m_SteamID; } }
    public string MyName { get { lock (_lock) return SteamWire.CleanName(SteamFriends.GetPersonaName()); } }

    public string RelayStatus
    {
        get
        {
            lock (_lock)
                return SteamNetworkingUtils.GetRelayNetworkStatus(out var status).ToString().Replace("k_ESteamNetworkingAvailability_", "") +
                       (string.IsNullOrEmpty(status.m_debugMsg) ? "" : $" ({status.m_debugMsg})");
        }
    }

    public IReadOnlyList<SteamFriend> Friends()
    {
        lock (_lock)
        {
            var count = SteamFriends.GetFriendCount(EFriendFlags.k_EFriendFlagImmediate);
            var friends = new List<SteamFriend>(Math.Max(count, 0));
            for (var i = 0; i < count; i++)
            {
                var id = SteamFriends.GetFriendByIndex(i, EFriendFlags.k_EFriendFlagImmediate);
                var app = SteamFriends.GetFriendGamePlayed(id, out var game) ? game.m_gameID.AppID().m_AppId : 0u;
                friends.Add(new SteamFriend(id.m_SteamID, SteamWire.CleanName(SteamFriends.GetFriendPersonaName(id)), app));
            }
            return friends;
        }
    }

    public string NameOf(ulong id)
    {
        lock (_lock)
            return SteamWire.CleanName(SteamFriends.GetFriendPersonaName(new CSteamID(id)));
    }

    public bool IsFriend(ulong id)
    {
        lock (_lock)
            return SteamFriends.HasFriend(new CSteamID(id), EFriendFlags.k_EFriendFlagImmediate);
    }

    public SteamSendResult Send(ulong to, byte[] data)
    {
        var identity = new SteamNetworkingIdentity();
        identity.SetSteamID64(to);
        var pinned = GCHandle.Alloc(data, GCHandleType.Pinned);
        try
        {
            EResult result;
            lock (_lock)
                result = _shutDown
                    ? EResult.k_EResultFail
                    : SteamNetworkingMessages.SendMessageToUser(ref identity, pinned.AddrOfPinnedObject(), (uint)data.Length, SendFlags, Channel);
            return result switch
            {
                EResult.k_EResultOK => SteamSendResult.Ok,
                EResult.k_EResultLimitExceeded => SteamSendResult.LimitExceeded,
                _ => Failed(result),
            };
        }
        finally { pinned.Free(); }
    }

    static SteamSendResult Failed(EResult result)
    {
        RelayLogger.Error($"[STEAM] Send failed: {result}");
        return SteamSendResult.Failed;
    }

    public void Pump(List<SteamInbound> inbound)
    {
        lock (_lock)
        {
            if (_shutDown)
                return;
            SteamAPI.RunCallbacks();
            for (var batch = 0; batch < MaxBatchesPerPump; batch++)
            {
                var count = SteamNetworkingMessages.ReceiveMessagesOnChannel(Channel, _received, _received.Length);
                for (var i = 0; i < count; i++)
                {
                    var message = SteamNetworkingMessage_t.FromIntPtr(_received[i]);
                    var bytes = new byte[message.m_cbSize];
                    Marshal.Copy(message.m_pData, bytes, 0, bytes.Length);
                    inbound.Add(new SteamInbound(message.m_identityPeer.GetSteamID64(), bytes));
                    SteamNetworkingMessage_t.Release(_received[i]);
                }
                if (count < _received.Length)
                    break;
            }
        }
    }

    public void Dispose()
    {
        lock (_lock)
        {
            if (_shutDown)
                return;
            _shutDown = true;
            _request.Dispose();
            _failed.Dispose();
            SteamAPI.Shutdown();
        }
    }
}
