using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;

namespace MomiMpRelay.Steam;

/// <summary>
/// Mutual proof of the join code without sending it. Joiner: Hello(nonceJ). Host: Challenge(nonceH, MAC_host).
/// Joiner checks the host's MAC, answers Auth(MAC_joiner). Host checks it, then Accept. Each MAC is HMAC-SHA256 under a key
/// derived (HKDF) from the join key over a role label, both SteamIDs and both nonces, so neither side can be replayed or
/// reflected. Shortcut: no PAKE. Any Steam friend of the host can send Hello and so gets a host MAC to guess the code from
/// offline, with no capture needed; <see cref="KeyFor"/> stretches the code and the host throttles failed Auths, which
/// slows a guesser but does not stop one on a short code. Upgrade to a PAKE if codes ever protect more than a co-op world.
/// </summary>
static class SteamHandshake
{
    public const int NonceBytes = 16, MacBytes = 32;
    static readonly byte[] HostLabel = "momi-mp steam host"u8.ToArray(), JoinerLabel = "momi-mp steam joiner"u8.ToArray();

    public static byte[] NewNonce() => RandomNumberGenerator.GetBytes(NonceBytes);

    // Any friend can ask the host for a challenge, so the host MAC is an offline-guessing oracle for the code; the stretching
    // makes each guess cost ~0.1 s instead of two hashes. Once per session and side, never per Hello.
    const int StretchRounds = 300_000;

    public static byte[] KeyFor(string joinKey) =>
        Rfc2898DeriveBytes.Pbkdf2(Encoding.UTF8.GetBytes(joinKey), "momi-mp steam v1"u8, StretchRounds, HashAlgorithmName.SHA256, MacBytes);

    public static byte[] HelloPacket(byte[] joinerNonce) => [SteamWire.Hello, .. joinerNonce];
    public static byte[] ChallengePacket(byte[] hostNonce, byte[] hostMac) => [SteamWire.Challenge, .. hostNonce, .. hostMac];
    public static byte[] AuthPacket(byte[] joinerMac) => [SteamWire.Auth, .. joinerMac];

    public static bool IsHello(byte[] data) => data.Length == 1 + NonceBytes;
    public static bool IsChallenge(byte[] data) => data.Length == 1 + NonceBytes + MacBytes;
    public static bool IsAuth(byte[] data) => data.Length == 1 + MacBytes;

    public static byte[] HostMac(byte[] key, ulong joinerId, ulong hostId, byte[] joinerNonce, byte[] hostNonce) =>
        Mac(key, HostLabel, joinerId, hostId, joinerNonce, hostNonce);

    public static byte[] JoinerMac(byte[] key, ulong joinerId, ulong hostId, byte[] joinerNonce, byte[] hostNonce) =>
        Mac(key, JoinerLabel, joinerId, hostId, joinerNonce, hostNonce);

    public static bool Matches(byte[] expected, ReadOnlySpan<byte> given) => CryptographicOperations.FixedTimeEquals(expected, given);

    static byte[] Mac(byte[] key, byte[] label, ulong joinerId, ulong hostId, byte[] joinerNonce, byte[] hostNonce)
    {
        var ids = new byte[16];
        BinaryPrimitives.WriteUInt64BigEndian(ids, joinerId);
        BinaryPrimitives.WriteUInt64BigEndian(ids.AsSpan(8), hostId);
        byte[] input = [.. label, .. ids, .. joinerNonce, .. hostNonce];
        return HMACSHA256.HashData(key, input);
    }
}
