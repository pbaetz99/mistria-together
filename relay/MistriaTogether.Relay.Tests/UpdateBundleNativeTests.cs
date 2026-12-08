using System.Text.Json;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class UpdateBundleNativeTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    string Native(long seq = 3, string version = "1.0.0", int abi = 1, bool net = true, bool loader = false, string? extraInMod = null)
    {
        var mod = _f.MakeMod($"nm-{seq}-{Guid.NewGuid():N}", version);
        if (extraInMod is not null)
            File.WriteAllText(Path.Combine(mod, extraInMod), "x");
        var path = Path.Combine(_f.Root, $"native-{seq}-{Guid.NewGuid():N}.mmpu");
        UpdateBundle.PackNative(_f.Seed, mod, net ? _f.MakeExe($"n-{Guid.NewGuid():N}.dll", "net-dll") : null,
            loader ? _f.MakeExe($"l-{Guid.NewGuid():N}.dll", "loader-dll") : null, seq, version, "abc1234", false, abi, _f.Momi, path);
        return path;
    }

    static JsonElement Manifest(string path)
    {
        var bytes = File.ReadAllBytes(path);
        var len = (int)BitConverter.ToUInt32(bytes, 8);
        return JsonDocument.Parse(bytes.AsMemory(12, len)).RootElement;
    }

    [Fact]
    public void NativeBundleHasFormat2AbiAndTheNativeFiles()
    {
        var m = Manifest(Native(abi: 7, loader: true));

        Assert.Equal(2, m.GetProperty("format").GetInt32());
        Assert.Equal(7, m.GetProperty("abi").GetInt32());
        Assert.False(m.TryGetProperty("deriveWindowed", out _));
        var paths = m.GetProperty("files").EnumerateArray().Select(f => f.GetProperty("path").GetString()).ToList();
        Assert.Contains("mod/manifest.json", paths);
        Assert.Contains("net/mpnet.dll", paths);
        Assert.Contains("loader/steam_api64.dll", paths);
        Assert.DoesNotContain(paths, p => p!.StartsWith("relay/"));
    }

    [Fact]
    public void NetAndLoaderAreOptional()
    {
        var paths = Manifest(Native(net: false)).GetProperty("files").EnumerateArray().Select(f => f.GetProperty("path").GetString()).ToList();

        Assert.DoesNotContain("net/mpnet.dll", paths);
        Assert.DoesNotContain("loader/steam_api64.dll", paths);
    }

    [Fact]
    public void ARelayThatOnlyKnowsFormat1RefusesIt()
    {
        var path = Native();

        var problem = UpdateBundle.VerifyFile(path, _f.PublicKey, out _);

        Assert.Equal("unsupported manifest format", problem);
    }

    [Fact]
    public void RelayPackerStaysFormat1()
    {
        var path = _f.QuickBundle(2);

        Assert.Equal(1, Manifest(path).GetProperty("format").GetInt32());
        Assert.Null(UpdateBundle.VerifyFile(path, _f.PublicKey, out _));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(65536)]
    [InlineData(-1)]
    public void AbiOutsideTheRangeIsNotPacked(int abi) =>
        Assert.Throws<InvalidDataException>(() => Native(abi: abi));

    [Fact]
    public void ARelayExeInANativeBundleIsNotPacked()
    {
        var m = new BundleManifest(1, "1.0.0", "", "", false, new string('b', 64),
            false, [new("mod/manifest.json", 1, new string('a', 64)), new(UpdateBundle.RelayExe, 1, new string('a', 64))], _f.Momi);

        Assert.StartsWith("path not allowed", UpdateBundle.CheckNative(m, 1));
    }

    [Fact]
    public void ModManifestIsRequiredAndPathsTooDeepAreRefused()
    {
        var noManifest = new BundleManifest(1, "1.0.0", "", "", false, new string('b', 64), false, [new("net/mpnet.dll", 1, new string('a', 64))], _f.Momi);
        var deep = new BundleManifest(1, "1.0.0", "", "", false, new string('b', 64), false,
            [new("mod/manifest.json", 1, new string('a', 64)), new("mod/a/b/c/d/e/f/g/h.txt", 1, new string('a', 64))], _f.Momi);

        Assert.Equal("mod/manifest.json is missing", UpdateBundle.CheckNative(noManifest, 1));
        Assert.StartsWith("path not allowed", UpdateBundle.CheckNative(deep, 1));
    }

    [Fact]
    public void SeqAboveEighteenDigitsAndAnOversizedModManifestAreNotPacked()
    {
        var h = new string('a', 64);
        BundleManifest M(long seq, long manifestSize) => new(seq, "1.0.0", "", "", false, new string('b', 64), false, [new("mod/manifest.json", manifestSize, h)], _f.Momi);

        Assert.Null(UpdateBundle.CheckNative(M(UpdateBundle.MaxNativeSeq, 1), 1));
        Assert.StartsWith("seq must be", UpdateBundle.CheckNative(M(UpdateBundle.MaxNativeSeq + 1, 1), 1));
        Assert.Null(UpdateBundle.CheckNative(M(1, UpdateBundle.MaxModManifestBytes), 1));
        Assert.Equal("mod/manifest.json is too big", UpdateBundle.CheckNative(M(1, UpdateBundle.MaxModManifestBytes + 1), 1));
    }

    [Theory]
    [InlineData("mod/COM0.txt")]
    [InlineData("mod/lpt0")]
    public void ReservedWindowsNamesZeroAreRefused(string path) => Assert.False(UpdateBundle.IsAllowedPath(path));

    [Fact]
    public void FilesThatFitOnlyWithoutTheHeadAreNotPacked()
    {
        var mod = _f.MakeMod($"big-{Guid.NewGuid():N}", "1.0.0");
        using (var big = File.Create(Path.Combine(mod, "big.bin")))
            big.SetLength(Models.RelayLimits.MaxUpdateBundleBytes - 400);   // sparse; the files add up under the limit, the head on top does not
        var path = Path.Combine(_f.Root, $"big-{Guid.NewGuid():N}.mmpu");

        var e = Assert.Throws<InvalidDataException>(() => UpdateBundle.PackNative(_f.Seed, mod, null, null, 1, "1.0.0", "", false, 1, _f.Momi, path));
        Assert.Equal("bundle is too big", e.Message);
        Assert.False(File.Exists(path));
    }

    [Fact]
    public void CliPacksNativeWithFormatOption()
    {
        var keyFile = Path.Combine(_f.Root, "k.key");
        File.WriteAllText(keyFile, Convert.ToBase64String(_f.Seed));
        var mod = _f.MakeMod("cli", "1.0.0");
        var net = _f.MakeExe("cli-net.dll");
        var outPath = Path.Combine(_f.Root, "cli.mmpu");
        var o = new StringWriter();

        var code = UpdateCli.Run("update-pack", ["--key", keyFile, "--format", "native", "--abi", "2", "--mod", mod, "--net", net, "--seq", "4", "--version", "1.0.0",
            "--momi-version", "1.0", "--momi-file", "MOMI.exe", "--momi-url", _f.Momi.Url, "--momi-sha256", _f.Momi.Sha256, "--out", outPath], o, new StringWriter());

        Assert.Equal(0, code);
        Assert.Equal(2, Manifest(outPath).GetProperty("format").GetInt32());
        Assert.Equal(2, Manifest(outPath).GetProperty("abi").GetInt32());
        Assert.Equal(UpdateBundle.HashFile(outPath), o.ToString().Trim());
    }
}
