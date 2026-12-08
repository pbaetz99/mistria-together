using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using Org.BouncyCastle.Crypto.Agreement.Srp;
using Org.BouncyCastle.Crypto.Digests;
using Org.BouncyCastle.Crypto.Parameters;
using Org.BouncyCastle.Crypto.Prng;
using Org.BouncyCastle.Math;
using Org.BouncyCastle.Security;
using Org.BouncyCastle.Utilities;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// Mutual proof of the join code without sending it, by SRP-6a (BouncyCastle, RFC 5054 2048-bit group, SHA-256), a PAKE:
/// Joiner: Hello(nonceJ). Host: Challenge(salt, B), both fresh and independent of any password guess. Joiner: Auth(A, M1).
/// Host checks M1, answers Accept(M2). Both sides then know the same secret only if both used the code, and each proves it by
/// a confirmation MAC (M1 joiner, M2 host) over role label, both SteamIDs, nonceJ, salt, A and B, so nothing can be replayed,
/// reflected or moved to another pair. Nothing a friend can record or provoke lets them test a guess offline; each guess costs
/// one online Auth, which the host throttles. Shortcut: an impostor host still gets one guess per joiner attempt (inherent to
/// every PAKE), and a Hello costs the host two modular exponentiations (~10 ms), so a Hello within 1 s of a friend's open challenge goes unanswered.
/// </summary>
static class SteamHandshake
{
    public const int NonceBytes = 16, SaltBytes = 16, MacBytes = 32, ElementBytes = 256;
    internal static readonly Srp6GroupParameters Group = Srp6StandardGroups.rfc5054_2048;

    public static byte[] NewNonce() => RandomNumberGenerator.GetBytes(NonceBytes);

    public static byte[] HelloPacket(byte[] joinerNonce) => [SteamWire.Hello, .. joinerNonce];
    public static byte[] ChallengePacket(byte[] salt, byte[] hostPublic) => [SteamWire.Challenge, .. salt, .. hostPublic];
    public static byte[] AuthPacket(byte[] joinerPublic, byte[] joinerMac) => [SteamWire.Auth, .. joinerPublic, .. joinerMac];
    public static byte[] AcceptPacket(byte[] hostMac) => [SteamWire.Accept, .. hostMac];

    public static bool IsHello(byte[] data) => data.Length == 1 + NonceBytes;
    public static bool IsChallenge(byte[] data) => data.Length == 1 + SaltBytes + ElementBytes;
    public static bool IsAuth(byte[] data) => data.Length == 1 + ElementBytes + MacBytes;
    public static bool IsAccept(byte[] data) => data.Length == 1 + MacBytes;

    public static bool Matches(byte[] expected, ReadOnlySpan<byte> given) => CryptographicOperations.FixedTimeEquals(expected, given);

    static SecureRandom Random() => new(new CryptoApiRandomGenerator());

    // The SteamIDs are part of the SRP identity too, so a verifier made for one pair is useless for any other.
    internal static byte[] Identity(ulong joinerId, ulong hostId) => Encoding.ASCII.GetBytes($"momi-mp steam {joinerId}>{hostId}");

    static byte[] Fixed(BigInteger value) => BigIntegers.AsUnsignedByteArray(ElementBytes, value);

    static byte[] Concat(params byte[][] parts) => [.. parts.SelectMany(p => p)];

    static byte[] Be(ulong value)
    {
        var bytes = new byte[8];
        BinaryPrimitives.WriteUInt64BigEndian(bytes, value);
        return bytes;
    }

    /// <summary>Everything both sides must agree on besides the secret.</summary>
    static byte[] Transcript(ulong joinerId, ulong hostId, byte[] joinerNonce, byte[] salt, byte[] a, byte[] b) =>
        Concat(Be(joinerId), Be(hostId), joinerNonce, salt, a, b);

    static byte[] Mac(byte[] secret, string label, byte[] transcript, byte[]? extra = null)
    {
        var key = HMACSHA256.HashData(secret, Concat("momi-mp steam key"u8.ToArray(), transcript));
        return HMACSHA256.HashData(key, Concat(Encoding.ASCII.GetBytes(label), transcript, extra ?? []));
    }

    /// <summary>The host's half, one per Hello.</summary>
    public sealed class Host
    {
        readonly Srp6Server _srp = new();
        readonly ulong _joinerId, _hostId;
        readonly byte[] _joinerNonce;
        public byte[] Salt { get; } = RandomNumberGenerator.GetBytes(SaltBytes);
        public byte[] Public { get; }

        public Host(string joinKey, ulong joinerId, ulong hostId, byte[] joinerNonce)
        {
            (_joinerId, _hostId, _joinerNonce) = (joinerId, hostId, joinerNonce);
            var generator = new Srp6VerifierGenerator();
            generator.Init(Group.N, Group.G, new Sha256Digest());
            var verifier = generator.GenerateVerifier(Salt, Identity(joinerId, hostId), Encoding.UTF8.GetBytes(joinKey));
            _srp.Init(Group.N, Group.G, verifier, new Sha256Digest(), Random());
            Public = Fixed(_srp.GenerateServerCredentials());
        }

        /// <summary>The host's confirmation (M2) when the joiner's M1 proves the code, else null.</summary>
        public byte[]? Verify(ReadOnlySpan<byte> joinerPublic, ReadOnlySpan<byte> joinerMac)
        {
            byte[] secret;
            try
            {
                secret = Fixed(_srp.CalculateSecret(new BigInteger(1, joinerPublic.ToArray())));
            }
            catch (Org.BouncyCastle.Crypto.CryptoException) { return null; } // A = 0 mod N and the like
            var transcript = Transcript(_joinerId, _hostId, _joinerNonce, Salt, joinerPublic.ToArray(), Public);
            var m1 = Mac(secret, "joiner", transcript);
            return Matches(m1, joinerMac) ? Mac(secret, "host", transcript, m1) : null;
        }
    }

    /// <summary>The joiner's half, one per friend tried.</summary>
    public sealed class Joiner(string joinKey, ulong joinerId, ulong hostId, byte[] joinerNonce)
    {
        byte[]? _expectedHostMac;

        /// <summary>The Auth packet for the host's Challenge, or null when the host's values are not valid group elements.</summary>
        public byte[]? Answer(byte[] challenge)
        {
            var salt = challenge[1..(1 + SaltBytes)];
            var hostPublic = challenge[(1 + SaltBytes)..];
            var srp = new Srp6Client();
            srp.Init(Group.N, Group.G, new Sha256Digest(), Random());
            try
            {
                var a = Fixed(srp.GenerateClientCredentials(salt, Identity(joinerId, hostId), Encoding.UTF8.GetBytes(joinKey)));
                var secret = Fixed(srp.CalculateSecret(new BigInteger(1, hostPublic)));
                var transcript = Transcript(joinerId, hostId, joinerNonce, salt, a, hostPublic);
                var m1 = Mac(secret, "joiner", transcript);
                _expectedHostMac = Mac(secret, "host", transcript, m1);
                return AuthPacket(a, m1);
            }
            catch (Org.BouncyCastle.Crypto.CryptoException) { return null; }
        }

        public bool HostProved(byte[] accept) => _expectedHostMac is { } expected && IsAccept(accept) && Matches(expected, accept.AsSpan(1));
    }
}
