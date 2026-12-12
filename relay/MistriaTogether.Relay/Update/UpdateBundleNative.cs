using System.Buffers.Binary;
using System.Text;
using System.Text.Json;
using MistriaTogether.Relay.Models;

namespace MistriaTogether.Relay.Update;

/// <summary>
/// The native bundle (manifest format 2) that the net part in the game process reads (native/net/bundle.c): the mod folder, the
/// net DLL and the loader DLL instead of the relay exes, and an "abi" number for the net part's interface. Same container,
/// same signature and same file rules as format 1. A relay that only knows format 1 refuses it as "unsupported manifest
/// format", so the relay packer stays the default and this one is chosen with update-pack --format native.
/// </summary>
public static partial class UpdateBundle
{
    public const string NetDll = "net/mpnet.dll";
    public const string LoaderDll = "loader/steam_api64.dll";
    public const int NativeFormat = 2, MaxPathParts = 8, MaxAbi = 65535, MaxModManifestBytes = 64 * 1024;
    public const long MaxNativeSeq = 999_999_999_999_999_999L;   // the net part parses staged-<seq> folder names with 18 digits

    public static string PackNative(byte[] seed, string modDir, string? netDll, string? loaderDll, long seq, string version, string commit,
        bool dryRun, int abi, BundleMomi momi, string outPath, DateTime? created = null)
    {
        var entries = new List<(string Path, string Source)>();
        foreach (var file in Directory.EnumerateFiles(modDir, "*", SearchOption.AllDirectories))
            entries.Add((ModPrefix + System.IO.Path.GetRelativePath(modDir, file).Replace('\\', '/'), file));
        entries.Sort((a, b) => string.CompareOrdinal(a.Path, b.Path));
        if (netDll is not null)
            entries.Add((NetDll, netDll));
        if (loaderDll is not null)
            entries.Add((LoaderDll, loaderDll));
        var files = entries.Select(e => new BundleFile(e.Path, new FileInfo(e.Source).Length, HashFile(e.Source))).ToList();
        var modTree = ModTree(files.Where(f => f.Path.StartsWith(ModPrefix)).Select(f => (f.Path[ModPrefix.Length..], f.Sha256)));
        var manifest = new BundleManifest(seq, version, (created ?? DateTime.UtcNow).ToString("yyyy-MM-ddTHH:mm:ssZ"), commit, dryRun, modTree,
            false, files, momi);
        if (CheckNative(manifest, abi) is { } problem)
            throw new InvalidDataException(problem);

        var json = Encoding.UTF8.GetBytes(NativeManifestJson(manifest, abi));
        if (PreambleBytes + json.Length + SignatureBytes + files.Sum(f => f.Size) > RelayLimits.MaxUpdateBundleBytes)   // the whole file, as the net part counts it
            throw new InvalidDataException("bundle is too big");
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

    /// <summary>The rules the net part applies to a native manifest (bundle.c), so that a bundle it would refuse is not made. Null = fine.</summary>
    public static string? CheckNative(BundleManifest m, int abi)
    {
        if (abi is < 1 or > MaxAbi)
            return $"abi must be 1 to {MaxAbi}";
        if (m.Seq is < 1 or > MaxNativeSeq)
            return $"seq must be 1 to {MaxNativeSeq}";
        if (!UpdateIds.IsVersion(m.Version))
            return "version must be 1 to 64 printable ASCII characters";
        if (m.Files.Count is < 1 or > MaxFiles)
            return $"a bundle holds 1 to {MaxFiles} files";
        if (m.Files.Any(f => f.Size < 0 || f.Size > RelayLimits.MaxUpdateBundleBytes) || m.Files.Sum(f => f.Size) > RelayLimits.MaxUpdateBundleBytes)
            return "bundle is too big";
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var file in m.Files)
        {
            var allowed = file.Path is NetDll or LoaderDll || (!file.Path.StartsWith("relay/", StringComparison.Ordinal) && IsAllowedPath(file.Path));
            if (!allowed || file.Path.Count(c => c == '/') + 1 > MaxPathParts)
                return $"path not allowed: {Shown(file.Path)}";
            if (!seen.Add(file.Path))
                return $"path twice: {Shown(file.Path)}";
        }
        if (m.Files.Any(f => seen.Any(other => other.StartsWith(f.Path + "/", StringComparison.OrdinalIgnoreCase))))
            return "a path is both a file and a folder";
        if (!seen.Contains(ModPrefix + "manifest.json"))
            return "mod/manifest.json is missing";
        if (m.Files.Any(f => f.Path == ModPrefix + "manifest.json" && f.Size > MaxModManifestBytes))
            return "mod/manifest.json is too big";
        return MomiAcceptable(m.Momi) ? null : "momi entry is not acceptable";
    }

    static string NativeManifestJson(BundleManifest m, int abi)
    {
        using var stream = new MemoryStream();
        using (var w = new Utf8JsonWriter(stream))
        {
            w.WriteStartObject();
            w.WriteNumber("format", NativeFormat);
            w.WriteNumber("seq", m.Seq);
            w.WriteString("version", m.Version);
            w.WriteString("created", m.Created);
            w.WriteString("commit", m.Commit);
            w.WriteBoolean("dryRun", m.DryRun);
            w.WriteString("modTree", m.ModTree);
            w.WriteNumber("abi", abi);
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
}
