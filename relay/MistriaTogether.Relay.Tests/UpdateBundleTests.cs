using System.Buffers.Binary;
using MistriaTogether.Relay.Legacy;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class UpdateBundleTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    [Fact]
    public void PackedBundleVerifiesAndCarriesItsManifest()
    {
        var path = _f.QuickBundle(7, "1.2.3");

        Assert.Null(UpdateBundle.VerifyFile(path, _f.PublicKey, out var header));
        Assert.Equal(7, header!.Manifest.Seq);
        Assert.Equal("1.2.3", header.Manifest.Version);
        Assert.Equal(new FileInfo(path).Length, header.TotalLength);
        Assert.Contains(header.Manifest.Files, f => f.Path == "mod/gml/code.gml");
        Assert.Contains(header.Manifest.Files, f => f.Path == UpdateBundle.RelayExe);
    }

    [Fact]
    public void ModTreeInManifestMatchesTheFolderItWasPackedFrom()
    {
        var mod = _f.MakeMod("m", "1.0.0");
        var path = _f.Pack(mod, _f.MakeExe("r.exe"), 1, "1.0.0");

        UpdateBundle.VerifyFile(path, _f.PublicKey, out var header);

        Assert.Equal(UpdateBundle.ModTreeOfFolder(mod), header!.Manifest.ModTree);
    }

    [Fact]
    public void BundleSignedWithAnotherKeyIsRefused()
    {
        var path = _f.QuickBundle(2, seed: _f.OtherSeed);

        Assert.Equal("signature does not match", UpdateBundle.VerifyFile(path, _f.PublicKey, out var header));
        Assert.Null(header);
    }

    [Fact]
    public void WithoutABuiltInKeyEveryBundleIsRefused()
    {
        var path = _f.QuickBundle(2);

        Assert.NotNull(UpdateBundle.VerifyFile(path, null, out _));
    }

    [Theory]
    [InlineData(20)]   // inside the manifest
    [InlineData(-30)]  // inside the signature (counted from the header end)
    [InlineData(-1)]   // first byte of the data, a changed file
    [InlineData(-2)]   // last byte of the data
    public void AnyChangedByteIsRefused(int where)
    {
        var path = _f.QuickBundle(3);
        UpdateBundle.VerifyFile(path, _f.PublicKey, out var header);
        var bytes = File.ReadAllBytes(path);
        var index = where switch
        {
            >= 0 => where,
            -30 => header!.DataOffset - 30,
            -1 => header!.DataOffset,
            _ => bytes.Length - 1,
        };
        bytes[index] ^= 0x01;
        var tampered = Path.Combine(_f.Root, "tampered.mmpu");
        File.WriteAllBytes(tampered, bytes);

        Assert.NotNull(UpdateBundle.VerifyFile(tampered, _f.PublicKey, out _));
    }

    [Fact]
    public void TruncatedAndLongerFilesAreRefused()
    {
        var path = _f.QuickBundle(3);
        var bytes = File.ReadAllBytes(path);
        File.WriteAllBytes(Path.Combine(_f.Root, "short.mmpu"), bytes[..^5]);
        File.WriteAllBytes(Path.Combine(_f.Root, "long.mmpu"), [.. bytes, 0]);

        Assert.NotNull(UpdateBundle.VerifyFile(Path.Combine(_f.Root, "short.mmpu"), _f.PublicKey, out _));
        Assert.Equal("bundle file has the wrong length", UpdateBundle.VerifyFile(Path.Combine(_f.Root, "long.mmpu"), _f.PublicKey, out _));
    }

    [Fact]
    public void NotABundleIsRefused()
    {
        var junk = Path.Combine(_f.Root, "junk.mmpu");
        File.WriteAllBytes(junk, new byte[500]);

        Assert.Equal("not an update bundle", UpdateBundle.VerifyFile(junk, _f.PublicKey, out _));
    }

    [Fact]
    public void ManifestLengthOfZeroOrHugeIsNotABundle()
    {
        var zero = new byte[100];
        "MMPUPD01"u8.CopyTo(zero);
        var huge = (byte[])zero.Clone();
        BinaryPrimitives.WriteUInt32LittleEndian(huge.AsSpan(8), 1_000_000);

        Assert.Equal(-1, UpdateBundle.HeaderLength(zero));
        Assert.Equal(-1, UpdateBundle.HeaderLength(huge));
        Assert.Equal(0, UpdateBundle.HeaderLength(zero.AsSpan(0, 5)));
    }

    [Fact]
    public void HeaderAloneIsEnoughToCheckSignatureAndPromises()
    {
        var path = _f.QuickBundle(4, payloadBytes: 50_000);
        UpdateBundle.VerifyFile(path, _f.PublicKey, out var header);
        var prefix = File.ReadAllBytes(path)[..header!.DataOffset];

        Assert.Null(UpdateBundle.TryReadHeader(prefix, _f.PublicKey, out var read));
        Assert.Equal(4, read!.Manifest.Seq);
        Assert.Equal("bundle header is incomplete", UpdateBundle.TryReadHeader(prefix[..^1], _f.PublicKey, out _));
        Assert.Equal("signature does not match", UpdateBundle.TryReadHeader(prefix, _f.OtherPublic, out _));
    }

    [Fact]
    public void ExtractWritesEveryFileAndSkipsTheOnesNotWanted()
    {
        var path = _f.QuickBundle(5);
        UpdateBundle.VerifyFile(path, _f.PublicKey, out var header);
        var target = Path.Combine(_f.Root, "out");

        UpdateBundle.Extract(path, header!, f => f.Path.StartsWith("mod/") ? Path.Combine(target, f.Path[4..]) : null);

        Assert.True(File.Exists(Path.Combine(target, "manifest.json")));
        Assert.True(File.Exists(Path.Combine(target, "gml", "code.gml")));
        Assert.False(File.Exists(Path.Combine(target, LegacyNames.RelayExe)));
    }

    [Fact]
    public void ExtractThrowsWhenAFileChangedSinceTheCheck()
    {
        var path = _f.QuickBundle(5);
        UpdateBundle.VerifyFile(path, _f.PublicKey, out var header);
        var bytes = File.ReadAllBytes(path);
        bytes[^1] ^= 1;
        File.WriteAllBytes(path, bytes);

        Assert.Throws<InvalidDataException>(() => UpdateBundle.Extract(path, header!, f => Path.Combine(_f.Root, "x", f.Path)));
    }

    [Theory]
    [InlineData("mod/gml/a.gml", true)]
    [InlineData("mod/a b/c-d_e.toml", true)]
    [InlineData(LegacyNames.BundleRelayExe, true)]
    [InlineData(LegacyNames.BundleWindowedExe, true)]
    [InlineData("mod/../evil.dll", false)]
    [InlineData("mod/a/../b", false)]
    [InlineData("/mod/a", false)]
    [InlineData("mod//a", false)]
    [InlineData("mod/C:/a", false)]
    [InlineData("mod\\a", false)]
    [InlineData("mod/a:b", false)]
    [InlineData("mod/NUL", false)]
    [InlineData("mod/nul.txt", false)]
    [InlineData("mod/com1.gml", false)]
    [InlineData("mod/a.", false)]
    [InlineData("mod/a /b", false)]
    [InlineData("mod/ä.gml", false)]
    [InlineData("mod/", false)]
    [InlineData("relay/Other.exe", false)]
    [InlineData("other/a", false)]
    [InlineData("mods/a", false)]
    public void PathRules(string path, bool allowed) => Assert.Equal(allowed, UpdateBundle.IsAllowedPath(path));

    [Fact]
    public void OverlongPathIsNotAllowed() => Assert.False(UpdateBundle.IsAllowedPath("mod/" + new string('a', 200)));

    static BundleManifest Manifest(IEnumerable<BundleFile> files, long seq = 1, string version = "1.0", BundleMomi? momi = null) =>
        new(seq, version, "", "", false, new string('b', 64), true, files.ToList(),
            momi ?? new BundleMomi("1.0", "MOMI.exe", "https://github.com/x/y/MOMI.exe", new string('a', 64)));

    static BundleFile F(string path, long size = 1) => new(path, size, new string('c', 64));
    static readonly BundleFile[] Required = [F("mod/manifest.json"), F(UpdateBundle.RelayExe)];

    [Fact]
    public void ManifestRules()
    {
        Assert.Null(UpdateBundle.CheckManifest(Manifest(Required)));
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest(Required, seq: 0)));
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest(Required, version: "")));
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([F("mod/manifest.json")])));                  // exe missing
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([F(UpdateBundle.RelayExe)])));                // mod manifest missing
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([.. Required, F("mod/../x")])));              // traversal
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([.. Required, F("MOD/MANIFEST.JSON")])));     // twice, ignoring case
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([.. Required, F("mod/a"), F("mod/a/b")])));   // file and folder
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([.. Required, new BundleFile("mod/x", 1, "ABC")])));
    }

    [Fact]
    public void ManifestLimitsOnCountAndSize()
    {
        var many = Required.Concat(Enumerable.Range(0, UpdateBundle.MaxFiles - 1).Select(i => F($"mod/f{i}")));
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest(many)));                                       // 501 files

        var exactly = Required.Concat(Enumerable.Range(0, UpdateBundle.MaxFiles - 2).Select(i => F($"mod/f{i}")));
        Assert.Null(UpdateBundle.CheckManifest(Manifest(exactly)));                                       // 500 files

        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([F("mod/manifest.json", RelayLimits.MaxUpdateBundleBytes), F(UpdateBundle.RelayExe)])));
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest([F("mod/manifest.json", -1), F(UpdateBundle.RelayExe)])));
    }

    [Theory]
    [InlineData("http://github.com/x/MOMI.exe", "MOMI.exe")]
    [InlineData("https://evil.example/MOMI.exe", "MOMI.exe")]
    [InlineData("https://github.com.evil.example/MOMI.exe", "MOMI.exe")]
    [InlineData("https://github.com/x/MOMI.exe", "..\\MOMI.exe")]
    [InlineData("https://github.com/x/MOMI.exe", ".hidden")]
    [InlineData("https://github.com/x/MOMI.exe", "a/b.exe")]
    public void MomiEntryMustBeGithubAndASafeName(string url, string file) =>
        Assert.NotNull(UpdateBundle.CheckManifest(Manifest(Required, momi: new BundleMomi("1.0", file, url, new string('a', 64)))));

    [Fact]
    public void PackRefusesAMomiThatIsNotAcceptable()
    {
        var mod = _f.MakeMod("m", "1.0");
        var bad = new BundleMomi("1.0", "MOMI.exe", "https://evil.example/x", new string('a', 64));

        Assert.Throws<InvalidDataException>(() => _f.Pack(mod, _f.MakeExe("r.exe"), 1, "1.0", momi: bad));
    }

    [Fact]
    public void MomiWithAMissingFieldIsNotAcceptable() // a journal read back from disk may lack fields (ExtPackage)
    {
        Assert.False(UpdateBundle.MomiAcceptable(new BundleMomi("1.0", "MOMI.exe", null!, new string('a', 64))));
        Assert.False(UpdateBundle.MomiAcceptable(new BundleMomi(null!, "MOMI.exe", "https://github.com/x/y/MOMI.exe", new string('a', 64))));
    }

    [Fact]
    public void ModManifestMustNameTheMultiplayerModInTheBundlesVersion()
    {
        var wrongName = _f.MakeMod("a", "1.0");
        File.WriteAllText(Path.Combine(wrongName, "manifest.json"), "{\"name\":\"Other\",\"version\":\"1.0\"}");
        var wrongVersion = _f.MakeMod("b", "1.0");
        var unreadable = _f.MakeMod("c", "1.0");
        File.WriteAllText(Path.Combine(unreadable, "manifest.json"), "not json");

        Assert.Contains("Multiplayer", UpdateBundle.VerifyFile(_f.Pack(wrongName, _f.MakeExe("r.exe"), 1, "1.0"), _f.PublicKey, out _)!);
        Assert.Contains("Multiplayer", UpdateBundle.VerifyFile(_f.Pack(wrongVersion, _f.MakeExe("r.exe"), 1, "2.0"), _f.PublicKey, out _)!);
        Assert.Contains("unreadable", UpdateBundle.VerifyFile(_f.Pack(unreadable, _f.MakeExe("r.exe"), 1, "1.0"), _f.PublicKey, out _)!);
    }

    [Fact]
    public void WindowedVariantIsTheSameFileWithOneByteChanged()
    {
        var gui = _f.MakeFakePe("gui.exe");
        var target = Path.Combine(_f.Root, "console.exe");

        UpdateBundle.MakeWindowed(gui, target);

        var a = File.ReadAllBytes(gui);
        var b = File.ReadAllBytes(target);
        Assert.Equal(a.Length, b.Length);
        var differing = Enumerable.Range(0, a.Length).Where(i => a[i] != b[i]).ToList();
        Assert.Equal([0x80 + 24 + 68], differing);
        Assert.Equal(3, b[0x80 + 24 + 68]);
    }

    [Fact]
    public void WindowedVariantRefusesAnythingThatIsNotAWindowlessPe()
    {
        var console = _f.MakeFakePe("console.exe", subsystem: 3);
        var text = _f.MakeExe("text.exe");
        var target = Path.Combine(_f.Root, "t.exe");

        Assert.Throws<InvalidDataException>(() => UpdateBundle.MakeWindowed(console, target));
        Assert.Throws<InvalidDataException>(() => UpdateBundle.MakeWindowed(text, target));
        Assert.False(File.Exists(target));
        Assert.False(File.Exists(target + ".tmp"));
    }
}
