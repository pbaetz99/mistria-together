using System.Globalization;
using System.Text;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// Steam messages are connectionless, so the link is made here: Hello / Challenge / Auth / Accept / Reject (see
/// <see cref="SteamHandshake"/>; the join code itself never goes out), Ping as keep-alive, Bye. Everything below 0x10 is a
/// normal relay packet (RelayPacketKind).
/// </summary>
static class SteamWire
{
    public const uint GameAppId = 2142790;
    /// <summary>k_cbMaxSteamNetworkingSocketsMessageSizeSend; the send buffer is the same size (LimitExceeded when full).</summary>
    public const int MaxMessageBytes = 512 * 1024;
    const int MaxNameChars = 32;

    public const byte Hello = 0x10, Accept = 0x11, Reject = 0x12, Ping = 0x13, Bye = 0x14, Challenge = 0x15, Auth = 0x16;

    public static readonly TimeSpan PingEvery = TimeSpan.FromSeconds(2);
    public static readonly TimeSpan IdleTimeout = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan ConnectTimeout = TimeSpan.FromSeconds(10);
    public static readonly TimeSpan SendStall = TimeSpan.FromSeconds(10);

    public static byte[] Control(byte kind) => [kind];

    public static byte[] RejectPacket(RejectReason reason) => [Reject, (byte)reason];

    /// <summary>A persona name is the other person's text: no control or format characters (log forging, bidi tricks), capped.</summary>
    public static string CleanName(string? name)
    {
        var clean = new StringBuilder();
        foreach (var c in name ?? "")
            if (char.GetUnicodeCategory(c) is not (UnicodeCategory.Control or UnicodeCategory.Format
                or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator))
                clean.Append(c);
        if (clean.Length > MaxNameChars)
            clean.Length = char.IsHighSurrogate(clean[MaxNameChars - 1]) ? MaxNameChars - 1 : MaxNameChars;
        return clean.ToString();
    }
}
