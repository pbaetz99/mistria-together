using System.Runtime.InteropServices;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Tests;

/// <summary>SteamworksApi against a fake flat API: what it calls, in which order. No Steam is touched.</summary>
public sealed unsafe class SteamShutdownTests
{
    static readonly List<string> Calls = [];
    static readonly ulong* Request = (ulong*)NativeMemory.AllocZeroed(SteamFlat.IdentityBytes); // a session request's identity
    static int _requests; // session requests the fake still hands out

    [Fact]
    public void LettingGoClosesEverySessionAndLetsTheCloseThroughBeforeShutdown()
    {
        lock (Calls)
        {
            Calls.Clear();
            var api = SteamworksApi.Create(new SteamFlat(Export), SteamWire.GameAppId);
            api.Send(42, [1]);

            api.Dispose();

            var close = Calls.IndexOf("close:42");
            var shutdown = Calls.IndexOf("shutdown");
            Assert.True(close >= 0 && shutdown > close, string.Join(",", Calls));
            Assert.Contains("frame", Calls[close..shutdown]);
        }
    }

    [Fact]
    public void ASessionRequestDuringTheCloseIsClosedNotLeftToLapse()
    {
        lock (Calls)
        {
            Calls.Clear();
            var api = SteamworksApi.Create(new SteamFlat(Export), SteamWire.GameAppId);
            api.Send(42, [1]);
            *Request = 77;
            _requests = 1;

            api.Dispose();

            var request = Calls.IndexOf("close:77");
            Assert.True(request > Calls.IndexOf("close:42") && request < Calls.IndexOf("shutdown"), string.Join(",", Calls));
        }
    }

    [Fact]
    public void LettingGoWithoutSessionsShutsDownAtOnce()
    {
        lock (Calls)
        {
            Calls.Clear();
            var api = SteamworksApi.Create(new SteamFlat(Export), SteamWire.GameAppId);

            api.Dispose();

            Assert.Equal(["shutdown"], Calls);
        }
    }

    static IntPtr Export(string name) => name switch
    {
        "SteamAPI_InitFlat" => (IntPtr)(delegate* unmanaged<byte*, int>)&Init,
        "SteamAPI_Shutdown" => (IntPtr)(delegate* unmanaged<void>)&Shutdown,
        "SteamAPI_GetHSteamPipe" => (IntPtr)(delegate* unmanaged<int>)&One,
        "SteamAPI_ManualDispatch_Init" => (IntPtr)(delegate* unmanaged<void>)&Nothing,
        "SteamAPI_ManualDispatch_RunFrame" => (IntPtr)(delegate* unmanaged<int, void>)&Frame,
        "SteamAPI_ManualDispatch_GetNextCallback" => (IntPtr)(delegate* unmanaged<int, SteamFlat.CallbackMsg*, byte>)&NoCallback,
        "SteamAPI_ManualDispatch_FreeLastCallback" => (IntPtr)(delegate* unmanaged<int, void>)&Free,
        "SteamAPI_SteamUser_v023" or "SteamAPI_SteamFriends_v018" or "SteamAPI_SteamApps_v009"
            or "SteamAPI_SteamNetworkingMessages_SteamAPI_v002" or "SteamAPI_SteamNetworkingUtils_SteamAPI_v004" => (IntPtr)(delegate* unmanaged<IntPtr>)&Interface,
        "SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess" => (IntPtr)(delegate* unmanaged<IntPtr, void>)&NothingFor,
        "SteamAPI_ISteamNetworkingUtils_SetConfigValue" => (IntPtr)(delegate* unmanaged<IntPtr, int, int, IntPtr, int, byte*, byte>)&SetConfig,
        "SteamAPI_SteamNetworkingIdentity_SetSteamID64" => (IntPtr)(delegate* unmanaged<byte*, ulong, void>)&SetId,
        "SteamAPI_ISteamNetworkingMessages_SendMessageToUser" => (IntPtr)(delegate* unmanaged<IntPtr, byte*, byte*, uint, int, int, int>)&SendOk,
        "SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser" => (IntPtr)(delegate* unmanaged<IntPtr, byte*, byte>)&Close,
        _ => IntPtr.Zero,
    };

    [UnmanagedCallersOnly] static int Init(byte* error) => 0;
    [UnmanagedCallersOnly] static void Shutdown() => Calls.Add("shutdown");
    [UnmanagedCallersOnly] static int One() => 1;
    [UnmanagedCallersOnly] static void Nothing() { }
    [UnmanagedCallersOnly] static void NothingFor(IntPtr self) { }
    [UnmanagedCallersOnly] static void Frame(int pipe) => Calls.Add("frame");
    [UnmanagedCallersOnly]
    static byte NoCallback(int pipe, SteamFlat.CallbackMsg* message)
    {
        if (_requests == 0)
            return 0;
        _requests--;
        *message = new SteamFlat.CallbackMsg { Id = SteamFlat.SessionRequestCallback, Param = (IntPtr)Request, Size = SteamFlat.IdentityBytes };
        return 1;
    }
    [UnmanagedCallersOnly] static void Free(int pipe) { }
    [UnmanagedCallersOnly] static IntPtr Interface() => 1;
    [UnmanagedCallersOnly] static byte SetConfig(IntPtr self, int setting, int scope, IntPtr target, int type, byte* value) => 1;
    [UnmanagedCallersOnly] static void SetId(byte* identity, ulong id) => *(ulong*)identity = id;
    [UnmanagedCallersOnly] static int SendOk(IntPtr self, byte* identity, byte* data, uint size, int flags, int channel) => 1;
    [UnmanagedCallersOnly] static byte Close(IntPtr self, byte* identity) { Calls.Add($"close:{*(ulong*)identity}"); return 1; }
}
