using System.Text;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Steam;

/// <summary>
/// Steam messages are connectionless, so the link is made here: Hello (with the join key) / Accept / Reject, Ping as
/// keep-alive, Bye. Everything below 0x10 is a normal relay packet (RelayPacketKind).
/// </summary>
static class SteamWire
{
    public const uint GameAppId = 2142790;
    /// <summary>k_cbMaxSteamNetworkingSocketsMessageSizeSend; the send buffer is the same size (LimitExceeded when full).</summary>
    public const int MaxMessageBytes = 512 * 1024;
    public const int MaxKeyBytes = 128;

    public const byte Hello = 0x10, Accept = 0x11, Reject = 0x12, Ping = 0x13, Bye = 0x14;

    public static readonly TimeSpan PingEvery = TimeSpan.FromSeconds(2);
    public static readonly TimeSpan IdleTimeout = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan ConnectTimeout = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan SendStall = TimeSpan.FromSeconds(10);

    public static byte[] Control(byte kind) => [kind];

    public static byte[] HelloPacket(string key) => [Hello, .. Encoding.UTF8.GetBytes(key)];

    public static byte[] RejectPacket(RejectReason reason) => [Reject, (byte)reason];

    /// <summary>The key in a Hello, or null when it is too long to be ours.</summary>
    public static string? KeyOf(byte[] hello) =>
        hello.Length - 1 > MaxKeyBytes ? null : Encoding.UTF8.GetString(hello, 1, hello.Length - 1);
}
