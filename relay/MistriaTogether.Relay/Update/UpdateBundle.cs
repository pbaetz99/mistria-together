using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Update;

public sealed record BundleFile(string Path, long Size, string Sha256);

public sealed record BundleMomi(string Version, string File, string Url, string Sha256);

public sealed record BundleManifest(long Seq, string Version, string Created, string Commit, bool DryRun, string ModTree,
    bool DeriveWindowed, IReadOnlyList<BundleFile> Files, BundleMomi Momi);

/// <summary>A checked manifest and where the data starts. Only produced for a manifest whose signature held.</summary>
public sealed record BundleHeader(BundleManifest Manifest, int DataOffset)
{
    public long DataLength => Manifest.Files.Sum(f => f.Size);
    public long TotalLength => DataOffset + DataLength;
}

/// <summary>
/// The .mmpu update bundle: "MMPUPD01", u32 manifest length, manifest JSON, 64 byte Ed25519 signature, then the files
/// one after the other. The signature covers magic, length and manifest; the manifest holds size and SHA256 of every file.
/// A plain format on purpose (no zip: no zip-slip, no bombs). Writing and reading live here together so they cannot drift
/// apart (docs/PLAN-AUTOUPDATE.md section 4).
/// </summary>
public static partial class UpdateBundle
{
    public const string Magic = "MMPUPD01";
    public const int MaxManifestBytes = 64 * 1024;
    public const int MaxFiles = 500;
    public const int MaxPathChars = 200;
    public const string RelayExe = Legacy.LegacyNames.BundleRelayExe;
    public const string WindowedExe = Legacy.LegacyNames.BundleWindowedExe;
    // The keys of a bundle packed for relays that already know the new names (read by this relay, written from 5.5.1 on).
    public const string NewRelayExe = "relay/mt-relay.exe";
    public const string NewWindowedExe = "relay/mt-relay-mit-Fenster.exe";
    public const string ModPrefix = "mod/";
    const string SignDomain = "MMPU-v1\n";
    const int PreambleBytes = 12, SignatureBytes = 64;

    static readonly string[] Reserved = ["CON", "PRN", "AUX", "NUL", "COM0", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT0", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"];

    // ---------------------------------------------------------------- writing

    public static string Pack(byte[] seed, string modDir, string relayExe, string? windowedExe, long seq, string version, string commit,
        bool dryRun, BundleMomi momi, string outPath, DateTime? created = null, bool newNames = false)
    {
        var entries = new List<(string Path, string Source)>();
        foreach (var file in Directory.EnumerateFiles(modDir, "*", SearchOption.AllDirectories))
            entries.Add((ModPrefix + System.IO.Path.GetRelativePath(modDir, file).Replace('\\', '/'), file));
        entries.Sort((a, b) => string.CompareOrdinal(a.Path, b.Path));
        // 5.5.0 packs the 4.x keys (a 4.x relay refuses any other); a bundle for 5.5 relays only may use the new ones.
        entries.Add((newNames ? NewRelayExe : RelayExe, relayExe));
        if (windowedExe is not null)
            entries.Add((newNames ? NewWindowedExe : WindowedExe, windowedExe));
        var files = entries.Select(e => new BundleFile(e.Path, new FileInfo(e.Source).Length, HashFile(e.Source))).ToList();
        var modTree = ModTree(files.Where(f => f.Path.StartsWith(ModPrefix)).Select(f => (f.Path[ModPrefix.Length..], f.Sha256)));
        var manifest = new BundleManifest(seq, version, (created ?? DateTime.UtcNow).ToString("yyyy-MM-ddTHH:mm:ssZ"), commit, dryRun,
            modTree, windowedExe is null, files, momi);
        if (CheckManifest(manifest) is { } problem)
            throw new InvalidDataException(problem);

        var json = Encoding.UTF8.GetBytes(ManifestJson(manifest));
        var head = new byte[PreambleBytes + json.Length];
        Encoding.ASCII.GetBytes(Magic).CopyTo(head, 0);
        BinaryPrimitives.WriteUInt32LittleEndian(head.AsSpan(8), (uint)json.Length);
        json.CopyTo(head, PreambleBytes);
        var signature = UpdateKeys.Sign(seed, SignedBytes(head));

        var tmp = outPath + ".tmp";
        using (var output = File.Create(tmp))
        {
            output.Write(head);
            output.Write(signature);
            foreach (var entry in entries)
            {
                using var input = File.OpenRead(entry.Source);
                input.CopyTo(output);
            }
        }
        File.Move(tmp, outPath, overwrite: true);
        return HashFile(outPath);
    }

    static string ManifestJson(BundleManifest m)
    {
        using var stream = new MemoryStream();
        using (var w = new Utf8JsonWriter(stream))
        {
            w.WriteStartObject();
            w.WriteNumber("format", 1);
            w.WriteNumber("seq", m.Seq);
            w.WriteString("version", m.Version);
            w.WriteString("created", m.Created);
            w.WriteString("commit", m.Commit);
            w.WriteBoolean("dryRun", m.DryRun);
            w.WriteString("modTree", m.ModTree);
            w.WriteBoolean("deriveWindowed", m.DeriveWindowed);
            w.WriteStartArray("files");
            foreach (var f in m.Files)
            {
                w.WriteStartObject();
                w.WriteString("path", f.Path);
                w.WriteNumber("size", f.Size);
                w.WriteString("sha256", f.Sha256);
                w.WriteEndObject();
            }
            w.WriteEndArray();
            w.WriteStartObject("momi");
            w.WriteString("version", m.Momi.Version);
            w.WriteString("file", m.Momi.File);
            w.WriteString("url", m.Momi.Url);
            w.WriteString("sha256", m.Momi.Sha256);
            w.WriteEndObject();
            w.WriteEndObject();
        }
        return Encoding.UTF8.GetString(stream.ToArray());
    }

    // ---------------------------------------------------------------- reading

    static byte[] SignedBytes(ReadOnlySpan<byte> head) => [.. Encoding.ASCII.GetBytes(SignDomain), .. head];

    /// <summary>Whole header length (preamble, manifest, signature) once the first 12 bytes are there; 0 = need more bytes; -1 = not a bundle.</summary>
    public static int HeaderLength(ReadOnlySpan<byte> prefix)
    {
        if (prefix.Length < PreambleBytes)
            return 0;
        if (!prefix[..8].SequenceEqual(Encoding.ASCII.GetBytes(Magic)))
            return -1;
        var length = BinaryPrimitives.ReadUInt32LittleEndian(prefix[8..]);
        return length is >= 1 and <= MaxManifestBytes ? PreambleBytes + (int)length + SignatureBytes : -1;
    }

    /// <summary>Checks magic, signature and manifest of the first bytes of a bundle. Null = fine, otherwise why not.</summary>
    public static string? TryReadHeader(ReadOnlySpan<byte> prefix, byte[]? publicKey, out BundleHeader? header)
    {
        header = null;
        var total = HeaderLength(prefix);
        if (total < 0)
            return "not an update bundle";
        if (total == 0 || prefix.Length < total)
            return "bundle header is incomplete";
        if (publicKey is null)
            return "no update key is built into this relay";
        var signedLength = total - SignatureBytes;
        if (!UpdateKeys.Verify(publicKey, SignedBytes(prefix[..signedLength]), prefix[signedLength..total].ToArray()))
            return "signature does not match";
        var manifest = ParseManifest(prefix[PreambleBytes..signedLength], out var problem);
        if (manifest is null)
            return problem;
        header = new BundleHeader(manifest, total);
        return null;
    }

    static BundleManifest? ParseManifest(ReadOnlySpan<byte> json, out string? problem)
    {
        problem = null;
        try
        {
            using var doc = JsonDocument.Parse(json.ToArray());
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("format", out var format) || !format.TryGetInt32(out var f) || f != 1)
                return Fail("unsupported manifest format", out problem);
            var files = new List<BundleFile>();
            foreach (var e in root.GetProperty("files").EnumerateArray())
                files.Add(new BundleFile(e.GetProperty("path").GetString()!, e.GetProperty("size").GetInt64(), e.GetProperty("sha256").GetString()!));
            var momi = root.GetProperty("momi");
            var manifest = new BundleManifest(root.GetProperty("seq").GetInt64(), root.GetProperty("version").GetString()!,
                root.TryGetProperty("created", out var c) ? c.GetString() ?? "" : "", root.TryGetProperty("commit", out var cm) ? cm.GetString() ?? "" : "",
                root.TryGetProperty("dryRun", out var d) && d.ValueKind == JsonValueKind.True, root.GetProperty("modTree").GetString()!,
                root.TryGetProperty("deriveWindowed", out var dw) && dw.ValueKind == JsonValueKind.True, files,
                new BundleMomi(momi.GetProperty("version").GetString()!, momi.GetProperty("file").GetString()!, momi.GetProperty("url").GetString()!,
                    momi.GetProperty("sha256").GetString()!));
            problem = CheckManifest(manifest);
            return problem is null ? manifest : null;
        }
        catch (Exception ex) when (ex is JsonException or KeyNotFoundException or InvalidOperationException or FormatException or ArgumentException)
        {
            problem = "manifest is malformed";
            return null;
        }
    }

    static BundleManifest? Fail(string why, out string? problem)
    {
        problem = why;
        return null;
    }

    /// <summary>The rules of section 4 that need no file contents. Null = fine.</summary>
    public static string? CheckManifest(BundleManifest m)
    {
        if (m.Seq < 1)
            return "seq must be 1 or more";
        if (!UpdateIds.IsVersion(m.Version))
            return "version must be 1 to 64 printable ASCII characters";
        if (m.Files.Count is < 1 or > MaxFiles)
            return $"a bundle holds 1 to {MaxFiles} files";
        if (m.Files.Any(f => f.Size < 0 || f.Size > RelayLimits.MaxUpdateBundleBytes) || m.Files.Sum(f => f.Size) > RelayLimits.MaxUpdateBundleBytes)
            return "bundle is too big";
        if (m.Files.Any(f => !UpdateIds.IsId(f.Sha256)) || !UpdateIds.IsId(m.ModTree))
            return "a hash is not 64 lower-case hex characters";
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var file in m.Files)
        {
            if (!IsAllowedPath(file.Path))
                return $"path not allowed: {Shown(file.Path)}";
            if (!seen.Add(file.Path))
                return $"path twice: {Shown(file.Path)}";
        }
        // a name that is a file and also the folder of another file cannot be written
        if (m.Files.Any(f => seen.Any(other => other.StartsWith(f.Path + "/", StringComparison.OrdinalIgnoreCase))))
            return "a path is both a file and a folder";
        if (!seen.Contains(ModPrefix + "manifest.json"))
            return "mod/manifest.json is missing";
        var oldKeys = seen.Contains(RelayExe) || seen.Contains(WindowedExe);
        var newKeys = seen.Contains(NewRelayExe) || seen.Contains(NewWindowedExe);
        if (oldKeys && newKeys)
            return "a bundle carries one relay name family, not both";
        if (!seen.Contains(RelayExe) && !seen.Contains(NewRelayExe))
            return "the relay exe is missing";
        return MomiAcceptable(m.Momi) ? null : "momi entry is not acceptable";
    }

    /// <summary>The rules for the MOMI entry of a bundle; also for the one read back from the relay's own install journal (<see cref="ExtPackage"/>).</summary>
    public static bool MomiAcceptable(BundleMomi momi) =>
        momi is { Url: not null, File: not null, Sha256: not null, Version: not null } && // a journal read back may lack fields
        momi.Url.Length <= 300 && momi.Url.StartsWith("https://github.com/", StringComparison.Ordinal) && UpdateIds.IsId(momi.Sha256) &&
        momi.File.Length is >= 1 and <= 100 && momi.File.All(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '-' or '_') && !momi.File.StartsWith('.') &&
        UpdateIds.IsVersion(momi.Version);

    static string Shown(string value) => value.Length > 60 ? value[..60] + "…" : value;

    /// <summary>mod/&lt;relative path&gt; or the relay exes of one name family; every name safe on Windows and Linux.</summary>
    public static bool IsAllowedPath(string path)
    {
        if (path is RelayExe or WindowedExe or NewRelayExe or NewWindowedExe)
            return true;
        if (path.Length is 0 or > MaxPathChars || !path.StartsWith(ModPrefix, StringComparison.Ordinal))
            return false;
        if (!path.All(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '_' or ' ' or '-' or '/'))
            return false;
        foreach (var part in path.Split('/'))
        {
            if (part.Length == 0 || part.EndsWith('.') || part.EndsWith(' ') || part.StartsWith(' '))
                return false;
            var stem = part.Split('.')[0].TrimEnd(' ');
            if (Reserved.Contains(stem, StringComparer.OrdinalIgnoreCase))
                return false;
        }
        return path.Length > ModPrefix.Length;
    }

    /// <summary>The tree hash: SHA256 over the sorted lines "relative path TAB sha256 LF".</summary>
    public static string ModTree(IEnumerable<(string Path, string Sha256)> files)
    {
        var lines = files.OrderBy(f => f.Path, StringComparer.Ordinal).Select(f => f.Path + "\t" + f.Sha256 + "\n");
        return Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(string.Concat(lines))));
    }

    public static string ModTreeOfFolder(string dir) =>
        ModTree(Directory.EnumerateFiles(dir, "*", SearchOption.AllDirectories)
            .Select(f => (System.IO.Path.GetRelativePath(dir, f).Replace('\\', '/'), HashFile(f))));

    public static string HashFile(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexStringLower(SHA256.HashData(stream));
    }

    /// <summary>
    /// The whole check of a bundle file: header and signature, file length, the SHA256 of every file, and that mod/manifest.json
    /// names the Multiplayer mod in the bundle's version. Null = fine, otherwise why not. Writes nothing.
    /// </summary>
    public static string? VerifyFile(string path, byte[]? publicKey, out BundleHeader? header)
    {
        header = null;
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
            var problem = ReadHeader(stream, publicKey, out var read);
            if (problem is not null)
                return problem;
            if (stream.Length != read!.TotalLength)
                return "bundle file has the wrong length";
            byte[]? modManifest = null;
            foreach (var file in read.Manifest.Files)
            {
                using var sink = file.Path == ModPrefix + "manifest.json" ? new MemoryStream() : null;
                if (CopyChecked(stream, sink, file) is { } bad)
                    return bad;
                if (sink is not null)
                    modManifest = sink.ToArray();
            }
            if (CheckModManifest(modManifest, read.Manifest.Version) is { } wrong)
                return wrong;
            header = read;
            return null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return "cannot read the bundle: " + ex.Message; }
    }

    static string? ReadHeader(Stream stream, byte[]? publicKey, out BundleHeader? header)
    {
        header = null;
        var start = new byte[PreambleBytes];
        if (stream.ReadAtLeast(start, PreambleBytes, throwOnEndOfStream: false) < PreambleBytes)
            return "not an update bundle";
        var total = HeaderLength(start);
        if (total <= 0)
            return "not an update bundle";
        var head = new byte[total];
        start.CopyTo(head, 0);
        if (stream.ReadAtLeast(head.AsSpan(PreambleBytes), total - PreambleBytes, throwOnEndOfStream: false) < total - PreambleBytes)
            return "bundle header is incomplete";
        return TryReadHeader(head, publicKey, out header);
    }

    static string? CheckModManifest(byte[]? bytes, string version)
    {
        try
        {
            using var doc = JsonDocument.Parse(bytes!);
            if (doc.RootElement.GetProperty("name").GetString() != "Multiplayer" || doc.RootElement.GetProperty("version").GetString() != version)
                return "mod/manifest.json does not name the Multiplayer mod in this version";
            return null;
        }
        catch (Exception ex) when (ex is JsonException or KeyNotFoundException or InvalidOperationException or ArgumentNullException)
        {
            return "mod/manifest.json is unreadable";
        }
    }

    /// <summary>Reads <paramref name="file"/> from the stream, hashing it and copying it to <paramref name="sink"/> when given. Null = hash held.</summary>
    static string? CopyChecked(Stream stream, Stream? sink, BundleFile file)
    {
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[81920];
        for (var left = file.Size; left > 0;)
        {
            var got = stream.Read(buffer, 0, (int)Math.Min(buffer.Length, left));
            if (got == 0)
                return $"bundle ends inside {Shown(file.Path)}";
            hash.AppendData(buffer, 0, got);
            sink?.Write(buffer, 0, got);
            left -= got;
        }
        return Convert.ToHexStringLower(hash.GetHashAndReset()) == file.Sha256 ? null : $"hash of {Shown(file.Path)} does not match";
    }

    /// <summary>
    /// Writes the files of a bundle that <see cref="VerifyFile"/> accepted. <paramref name="targetFor"/> says where each goes
    /// (null = skip); a hash that fails the second time round throws InvalidDataException.
    /// </summary>
    public static void Extract(string path, BundleHeader header, Func<BundleFile, string?> targetFor)
    {
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        stream.Seek(header.DataOffset, SeekOrigin.Begin);
        foreach (var file in header.Manifest.Files)
        {
            var target = targetFor(file);
            if (target is null)
            {
                stream.Seek(file.Size, SeekOrigin.Current);
                continue;
            }
            Directory.CreateDirectory(System.IO.Path.GetDirectoryName(target)!);
            string? bad;
            using (var sink = new FileStream(target, FileMode.Create, FileAccess.Write, FileShare.None))
                bad = CopyChecked(stream, sink, file);
            if (bad is not null)
                throw new InvalidDataException(bad);
        }
    }

    // ---------------------------------------------------------------- windowed relay

    /// <summary>
    /// Copies a Windows exe and changes its subsystem from "Windows GUI" (2, no window) to "Windows console" (3, the
    /// "mit Fenster" variant). Nothing else in the file changes. Throws and leaves no copy when the file is not a PE exe in subsystem 2.
    /// </summary>
    public static void MakeWindowed(string source, string target)
    {
        var tmp = target + ".tmp";
        try
        {
            File.Copy(source, tmp, overwrite: true);
            using (var file = new FileStream(tmp, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
            {
                var dos = new byte[0x40];
                if (file.ReadAtLeast(dos, dos.Length, throwOnEndOfStream: false) < dos.Length || dos[0] != 'M' || dos[1] != 'Z')
                    throw new InvalidDataException("not a Windows program");
                var pe = BinaryPrimitives.ReadInt32LittleEndian(dos.AsSpan(0x3C));
                var head = new byte[96];
                if (pe < 0x40 || pe > file.Length - 200)
                    throw new InvalidDataException("not a Windows program");
                file.Seek(pe, SeekOrigin.Begin);
                if (file.ReadAtLeast(head, head.Length, throwOnEndOfStream: false) < head.Length || head[0] != 'P' || head[1] != 'E' || head[2] != 0 || head[3] != 0)
                    throw new InvalidDataException("not a Windows program");
                var optional = BinaryPrimitives.ReadUInt16LittleEndian(head.AsSpan(24));
                // Subsystem sits 68 bytes into the optional header (PE32 and PE32+), which starts after the 24 byte PE header.
                var subsystem = BinaryPrimitives.ReadUInt16LittleEndian(head.AsSpan(24 + 68));
                if (optional is not (0x10b or 0x20b) || subsystem != 2)
                    throw new InvalidDataException("program is not a windowless Windows program");
                file.Seek(pe + 24 + 68, SeekOrigin.Begin);
                file.Write([3, 0]);
            }
            File.Move(tmp, target, overwrite: true);
        }
        finally
        {
            try { File.Delete(tmp); } catch { }
        }
    }
}
