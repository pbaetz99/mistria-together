using System.Runtime.InteropServices;

namespace MistriaTogether.Relay.Steam;

/// <summary>The game's Steam library cannot be used (a function the relay needs is not in it). Permanent: retrying will not help.</summary>
public sealed class SteamUnsupportedException(string message) : IOException(message);

/// <summary>
/// The Steam "flat" C API, bound by hand to exactly the functions the relay calls, resolved by name from the game's own
/// library. Steamworks.NET is not used: its startup asks for every interface of its own SDK version (even ones the game's
/// older library lacks) and fails with a missing entry point. Every function the relay needs is requested in the
/// constructor, so one pass tells which are missing (<see cref="Probe"/>) and <see cref="Load"/> fails once, up front, naming them.
/// Layouts and constants were checked against Steamworks.NET 2024.8.0 (same SDK headers); x64 only.
/// </summary>
sealed unsafe class SteamFlat
{
    /// <summary>First field of Steam's callback message; the rest is what the pump needs: id and payload pointer.</summary>
    [StructLayout(LayoutKind.Sequential)]
    public struct CallbackMsg
    {
        public int User;
        public int Id;
        public IntPtr Param;
        public int Size;
    }

    public const int IdentityBytes = 136, RelayStatusBytes = 272, FriendGameInfoBytes = 24;
    /// <summary>Offsets in the structs Steam fills in (see the class comment).</summary>
    public const int MessageSize = 8, MessageIdentity = 16, RelayStatusDebugText = 16, FailedEndReason = 180, FailedEndText = 184;
    public const int SessionRequestCallback = 1251, SessionFailedCallback = 1252;
    /// <summary>GameRichPresenceJoinRequested_t: the friend's SteamID (8 bytes), then the connect string (char[256]).</summary>
    public const int JoinRequestedCallback = 337, JoinRequestedBytes = 264, JoinRequestedText = 8, RichPresenceValueChars = 256;

    readonly Func<string, IntPtr> _export;
    readonly List<string> _asked = [];
    readonly List<string> _missing = [];

    public readonly delegate* unmanaged<byte*, int> InitFlat;
    public readonly delegate* unmanaged<void> Shutdown;
    public readonly delegate* unmanaged<int> GetPipe;
    public readonly delegate* unmanaged<void> DispatchInit;
    public readonly delegate* unmanaged<int, void> DispatchRunFrame;
    public readonly delegate* unmanaged<int, CallbackMsg*, byte> DispatchNext;
    public readonly delegate* unmanaged<int, void> DispatchFree;
    public readonly delegate* unmanaged<IntPtr> User;
    public readonly delegate* unmanaged<IntPtr, ulong> UserGetSteamId;
    public readonly delegate* unmanaged<IntPtr> Friends;
    public readonly delegate* unmanaged<IntPtr, byte*> FriendsGetPersonaName;
    public readonly delegate* unmanaged<IntPtr, int, int> FriendsGetCount;
    public readonly delegate* unmanaged<IntPtr, int, int, ulong> FriendsGetByIndex;
    public readonly delegate* unmanaged<IntPtr, ulong, byte*, byte> FriendsGetGamePlayed;
    public readonly delegate* unmanaged<IntPtr, ulong, byte*> FriendsGetPersonaNameOf;
    public readonly delegate* unmanaged<IntPtr, ulong, int, byte> FriendsHasFriend;
    public readonly delegate* unmanaged<IntPtr, byte*, byte*, byte> FriendsSetRichPresence;
    public readonly delegate* unmanaged<IntPtr, void> FriendsClearRichPresence;
    public readonly delegate* unmanaged<IntPtr, ulong, byte*, byte> FriendsInviteUserToGame;
    public readonly delegate* unmanaged<IntPtr, ulong, int> FriendsGetPersonaState;
    public readonly delegate* unmanaged<IntPtr> Apps;
    public readonly delegate* unmanaged<IntPtr, byte*, int, int> AppsGetLaunchCommandLine;
    public readonly delegate* unmanaged<IntPtr> Messages;
    public readonly delegate* unmanaged<IntPtr, byte*, byte*, uint, int, int, int> MessagesSend;
    public readonly delegate* unmanaged<IntPtr, int, IntPtr*, int, int> MessagesReceive;
    public readonly delegate* unmanaged<IntPtr, byte*, byte> MessagesAccept;
    public readonly delegate* unmanaged<IntPtr, byte*, byte> MessagesClose;
    public readonly delegate* unmanaged<IntPtr> Utils;
    public readonly delegate* unmanaged<IntPtr, void> UtilsInitRelay;
    public readonly delegate* unmanaged<IntPtr, byte*, int> UtilsRelayStatus;
    public readonly delegate* unmanaged<IntPtr, int, int, IntPtr, int, byte*, byte> UtilsSetConfig;
    public readonly delegate* unmanaged<IntPtr, void> MessageRelease;
    public readonly delegate* unmanaged<byte*, ulong, void> IdentitySetSteamId;
    public readonly delegate* unmanaged<byte*, ulong> IdentityGetSteamId;

    /// <summary>Binds each function by name through <paramref name="export"/> (zero: missing); tests hand in their own.</summary>
    internal SteamFlat(Func<string, IntPtr> export)
    {
        _export = export;
        InitFlat = (delegate* unmanaged<byte*, int>)Fn("SteamAPI_InitFlat");
        Shutdown = (delegate* unmanaged<void>)Fn("SteamAPI_Shutdown");
        GetPipe = (delegate* unmanaged<int>)Fn("SteamAPI_GetHSteamPipe");
        DispatchInit = (delegate* unmanaged<void>)Fn("SteamAPI_ManualDispatch_Init");
        DispatchRunFrame = (delegate* unmanaged<int, void>)Fn("SteamAPI_ManualDispatch_RunFrame");
        DispatchNext = (delegate* unmanaged<int, CallbackMsg*, byte>)Fn("SteamAPI_ManualDispatch_GetNextCallback");
        DispatchFree = (delegate* unmanaged<int, void>)Fn("SteamAPI_ManualDispatch_FreeLastCallback");
        User = (delegate* unmanaged<IntPtr>)Fn("SteamAPI_SteamUser_v023");
        UserGetSteamId = (delegate* unmanaged<IntPtr, ulong>)Fn("SteamAPI_ISteamUser_GetSteamID");
        Friends = (delegate* unmanaged<IntPtr>)Fn("SteamAPI_SteamFriends_v018");
        FriendsGetPersonaName = (delegate* unmanaged<IntPtr, byte*>)Fn("SteamAPI_ISteamFriends_GetPersonaName");
        FriendsGetCount = (delegate* unmanaged<IntPtr, int, int>)Fn("SteamAPI_ISteamFriends_GetFriendCount");
        FriendsGetByIndex = (delegate* unmanaged<IntPtr, int, int, ulong>)Fn("SteamAPI_ISteamFriends_GetFriendByIndex");
        FriendsGetGamePlayed = (delegate* unmanaged<IntPtr, ulong, byte*, byte>)Fn("SteamAPI_ISteamFriends_GetFriendGamePlayed");
        FriendsGetPersonaNameOf = (delegate* unmanaged<IntPtr, ulong, byte*>)Fn("SteamAPI_ISteamFriends_GetFriendPersonaName");
        FriendsHasFriend = (delegate* unmanaged<IntPtr, ulong, int, byte>)Fn("SteamAPI_ISteamFriends_HasFriend");
        FriendsSetRichPresence = (delegate* unmanaged<IntPtr, byte*, byte*, byte>)Fn("SteamAPI_ISteamFriends_SetRichPresence");
        FriendsClearRichPresence = (delegate* unmanaged<IntPtr, void>)Fn("SteamAPI_ISteamFriends_ClearRichPresence");
        FriendsInviteUserToGame = (delegate* unmanaged<IntPtr, ulong, byte*, byte>)Fn("SteamAPI_ISteamFriends_InviteUserToGame");
        FriendsGetPersonaState = (delegate* unmanaged<IntPtr, ulong, int>)Fn("SteamAPI_ISteamFriends_GetFriendPersonaState");
        Apps = (delegate* unmanaged<IntPtr>)Fn("SteamAPI_SteamApps_v009");
        AppsGetLaunchCommandLine = (delegate* unmanaged<IntPtr, byte*, int, int>)Fn("SteamAPI_ISteamApps_GetLaunchCommandLine");
        Messages = (delegate* unmanaged<IntPtr>)Fn("SteamAPI_SteamNetworkingMessages_SteamAPI_v002");
        MessagesSend = (delegate* unmanaged<IntPtr, byte*, byte*, uint, int, int, int>)Fn("SteamAPI_ISteamNetworkingMessages_SendMessageToUser");
        MessagesReceive = (delegate* unmanaged<IntPtr, int, IntPtr*, int, int>)Fn("SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel");
        MessagesAccept = (delegate* unmanaged<IntPtr, byte*, byte>)Fn("SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser");
        MessagesClose = (delegate* unmanaged<IntPtr, byte*, byte>)Fn("SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser");
        Utils = (delegate* unmanaged<IntPtr>)Fn("SteamAPI_SteamNetworkingUtils_SteamAPI_v004");
        UtilsInitRelay = (delegate* unmanaged<IntPtr, void>)Fn("SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess");
        UtilsRelayStatus = (delegate* unmanaged<IntPtr, byte*, int>)Fn("SteamAPI_ISteamNetworkingUtils_GetRelayNetworkStatus");
        UtilsSetConfig = (delegate* unmanaged<IntPtr, int, int, IntPtr, int, byte*, byte>)Fn("SteamAPI_ISteamNetworkingUtils_SetConfigValue");
        MessageRelease = (delegate* unmanaged<IntPtr, void>)Fn("SteamAPI_SteamNetworkingMessage_t_Release");
        IdentitySetSteamId = (delegate* unmanaged<byte*, ulong, void>)Fn("SteamAPI_SteamNetworkingIdentity_SetSteamID64");
        IdentityGetSteamId = (delegate* unmanaged<byte*, ulong>)Fn("SteamAPI_SteamNetworkingIdentity_GetSteamID64");
    }

    IntPtr Fn(string name)
    {
        _asked.Add(name);
        var address = _export(name);
        if (address == IntPtr.Zero)
            _missing.Add(name);
        return address;
    }

    /// <summary>Every function the relay calls, with whether the library at <paramref name="libraryPath"/> exports it. Does not start Steam.</summary>
    public static IReadOnlyList<(string Name, bool Present)> Probe(string libraryPath)
    {
        var flat = Open(libraryPath);
        return flat._asked.Select(name => (name, !flat._missing.Contains(name))).ToList();
    }

    /// <summary>The functions bound, or <see cref="SteamUnsupportedException"/> naming the ones the game's library lacks.</summary>
    public static SteamFlat Load(string libraryPath)
    {
        var flat = Open(libraryPath);
        if (flat._missing.Count > 0)
            throw new SteamUnsupportedException(
                $"The game's Steam library ({Path.GetFileName(libraryPath)}) lacks {flat._missing.Count} function(s) the relay needs, first: {flat._missing[0]}. Steam stays off (check with: mt-relay steam-exports).");
        return flat;
    }

    static SteamFlat Open(string libraryPath)
    {
        try
        {
            var library = NativeLibrary.Load(libraryPath);
            return new SteamFlat(name => NativeLibrary.TryGetExport(library, name, out var address) ? address : IntPtr.Zero);
        }
        catch (Exception ex) when (ex is DllNotFoundException or BadImageFormatException)
        {
            throw new SteamUnsupportedException($"Cannot load the game's Steam library {libraryPath}: {ex.Message} Steam stays off.");
        }
    }
}
