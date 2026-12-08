using System.Text;
using Org.BouncyCastle.Crypto.Parameters;
using Org.BouncyCastle.Crypto.Signers;

namespace MistriaTogether.Relay.Update;

/// <summary>
/// Ed25519 for update bundles (BouncyCastle: .NET has no Ed25519). The public key is built into the relay as the
/// resource "update-public.key"; without it every bundle is refused. The private key is a 32 byte seed in a file that
/// only the publisher's PC has and that is never overwritten (docs/PLAN-AUTOUPDATE.md section 5).
/// </summary>
public static class UpdateKeys
{
    public const string ResourceName = "update-public.key";
    const int KeyBytes = 32;

    /// <summary>The built-in public key, or null when this build has none.</summary>
    public static byte[]? Public { get; } = LoadEmbedded();

    public static string DefaultKeyPath =>
        Environment.GetEnvironmentVariable("MISTRIA_UPDATE_KEY") is { Length: > 0 } fromEnv
            ? fromEnv
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "mistria-mp", "update-signing.key");

    static byte[]? LoadEmbedded()
    {
        using var stream = typeof(UpdateKeys).Assembly.GetManifestResourceStream(ResourceName);
        if (stream is null)
            return null;
        using var reader = new StreamReader(stream, Encoding.UTF8);
        return TryDecode(reader.ReadToEnd());
    }

    public static byte[]? TryDecode(string text)
    {
        try
        {
            var bytes = Convert.FromBase64String(text.Trim());
            return bytes.Length == KeyBytes ? bytes : null;
        }
        catch (FormatException) { return null; }
    }

    /// <summary>Creates a new seed file (owner only) and returns the public key. Throws when the file exists: a key is never replaced.</summary>
    public static byte[] Generate(string path)
    {
        var dir = Path.GetDirectoryName(Path.GetFullPath(path))!;
        if (!Directory.Exists(dir))
        {
            if (OperatingSystem.IsWindows())
                Directory.CreateDirectory(dir);
            else
                Directory.CreateDirectory(dir, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        }
        var seed = new byte[KeyBytes];
        System.Security.Cryptography.RandomNumberGenerator.Fill(seed);
        var options = new FileStreamOptions { Mode = FileMode.CreateNew, Access = FileAccess.Write, Share = FileShare.None };
        if (!OperatingSystem.IsWindows())
            options.UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite;
        using (var file = new FileStream(path, options))
            file.Write(Encoding.ASCII.GetBytes(Convert.ToBase64String(seed) + "\n"));
        return PublicOf(seed);
    }

    public static byte[] ReadSeed(string path) =>
        TryDecode(File.ReadAllText(path)) ?? throw new InvalidDataException($"{path} does not hold a 32 byte Base64 key.");

    public static byte[] PublicOf(byte[] seed) => new Ed25519PrivateKeyParameters(seed, 0).GeneratePublicKey().GetEncoded();

    public static byte[] Sign(byte[] seed, byte[] message)
    {
        var signer = new Ed25519Signer();
        signer.Init(true, new Ed25519PrivateKeyParameters(seed, 0));
        signer.BlockUpdate(message, 0, message.Length);
        return signer.GenerateSignature();
    }

    /// <summary>False for a missing key, a wrong key, a changed message or any malformed input.</summary>
    public static bool Verify(byte[]? publicKey, byte[] message, byte[] signature)
    {
        if (publicKey is not { Length: KeyBytes } || signature.Length != 64)
            return false;
        try
        {
            var signer = new Ed25519Signer();
            signer.Init(false, new Ed25519PublicKeyParameters(publicKey, 0));
            signer.BlockUpdate(message, 0, message.Length);
            return signer.VerifySignature(signature);
        }
        catch (Exception) { return false; }
    }
}
