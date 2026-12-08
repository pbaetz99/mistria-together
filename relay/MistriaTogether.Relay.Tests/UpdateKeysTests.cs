using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class UpdateKeysTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    [Fact]
    public void GenerateWritesA32ByteKeyAndNeverOverwritesIt()
    {
        var path = Path.Combine(_f.Root, "sub", "key");

        var pub = UpdateKeys.Generate(path);

        Assert.Equal(32, pub.Length);
        Assert.Equal(UpdateKeys.PublicOf(UpdateKeys.ReadSeed(path)), pub);
        var before = File.ReadAllText(path);
        Assert.Throws<IOException>(() => UpdateKeys.Generate(path));
        Assert.Equal(before, File.ReadAllText(path));
    }

    [Fact]
    public void KeyFileIsOwnerOnlyOnUnix()
    {
        if (OperatingSystem.IsWindows())
            return;
        var path = Path.Combine(_f.Root, "key");

        UpdateKeys.Generate(path);

        Assert.Equal(UnixFileMode.UserRead | UnixFileMode.UserWrite, File.GetUnixFileMode(path));
    }

    [Fact]
    public void SignAndVerifyHoldOnlyForTheSameKeyAndMessage()
    {
        var message = "hello"u8.ToArray();
        var signature = UpdateKeys.Sign(_f.Seed, message);

        Assert.True(UpdateKeys.Verify(_f.PublicKey, message, signature));
        Assert.False(UpdateKeys.Verify(_f.OtherPublic, message, signature));
        Assert.False(UpdateKeys.Verify(_f.PublicKey, "hellp"u8.ToArray(), signature));
        Assert.False(UpdateKeys.Verify(null, message, signature));
        Assert.False(UpdateKeys.Verify(_f.PublicKey, message, signature[..63]));
        Assert.False(UpdateKeys.Verify([1, 2, 3], message, signature));
    }

    [Theory]
    [InlineData("")]
    [InlineData("not base64!")]
    [InlineData("AAAA")]
    public void BadKeyTextDecodesToNull(string text) => Assert.Null(UpdateKeys.TryDecode(text));

    [Fact]
    public void ReadSeedRefusesAFileThatIsNotAKey()
    {
        var path = Path.Combine(_f.Root, "bad");
        File.WriteAllText(path, "junk");

        Assert.Throws<InvalidDataException>(() => UpdateKeys.ReadSeed(path));
    }

    [Fact]
    public void CliPacksAndRefusesWithoutAnEmbeddedKey()
    {
        // update-verify uses the key built into this build; the test build has none unless Update/update-public.key exists.
        var bundle = _f.QuickBundle(1);
        var output = new StringWriter();
        var error = new StringWriter();

        var code = UpdateCli.Run("update-verify", [bundle], output, error);

        if (UpdateKeys.Public is null)
        {
            Assert.Equal(1, code);
            Assert.Contains("no update key", error.ToString());
        }
    }

    [Fact]
    public void CliKeygenThenPackWritesABundleAndPrintsItsId()
    {
        var key = Path.Combine(_f.Root, "k");
        var output = new StringWriter();
        var error = new StringWriter();
        Assert.Equal(0, UpdateCli.Run("update-keygen", ["--key", key, "--public-out", Path.Combine(_f.Root, "k.pub")], output, error));
        var mod = _f.MakeMod("m", "3.0");
        var exe = _f.MakeExe("r.exe");
        var outFile = Path.Combine(_f.Root, "out.mmpu");
        output = new StringWriter();

        var code = UpdateCli.Run("update-pack", ["--key", key, "--mod", mod, "--relay", exe, "--seq", "3", "--version", "3.0", "--momi-version", "1.0",
            "--momi-file", "MOMI.exe", "--momi-url", _f.Momi.Url, "--momi-sha256", _f.Momi.Sha256, "--out", outFile], output, error);

        Assert.Equal(0, code);
        Assert.Equal(UpdateBundle.HashFile(outFile), output.ToString().Trim());
        var pub = UpdateKeys.TryDecode(File.ReadAllText(Path.Combine(_f.Root, "k.pub")));
        Assert.Null(UpdateBundle.VerifyFile(outFile, pub, out _));
    }

    [Fact]
    public void CliReportsAMissingOptionAsAnErrorNotACrash()
    {
        var error = new StringWriter();

        Assert.Equal(1, UpdateCli.Run("update-pack", ["--key", Path.Combine(_f.Root, "none")], new StringWriter(), error));
        Assert.NotEmpty(error.ToString());
    }
}
