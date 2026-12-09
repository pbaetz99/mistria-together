using System.Net;
using System.Security.Cryptography;
using System.Text;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class MomiLogTests
{
    const string Good = "Guessed Location: C:\\Games\\Fields of Mistria\ncompile gate: OK\n1 mod(s) installed\n";

    [Fact]
    public void AGoodLogPassesEvenWithOtherSlashesAndTrailingSeparators()
    {
        Assert.Null(MomiLog.Check(Good, "C:\\Games\\Fields of Mistria"));
        Assert.Null(MomiLog.Check(Good, "c:/games/fields of mistria/"));
    }

    [Fact]
    public void AnotherGameFolderIsRefused() => Assert.Contains("another game folder", MomiLog.Check(Good, "D:\\Other")!);

    [Fact]
    public void MissingGateOrMissingInstalledModsIsRefused()
    {
        Assert.Contains("compile gate", MomiLog.Check("Guessed Location: x\n1 mod(s) installed", "x")!);
        Assert.Contains("installed mods", MomiLog.Check("Guessed Location: x\ncompile gate: OK", "x")!);
    }

    [Fact]
    public void ASkippedModIsRefusedThoughTheGateSaysOk()
    {
        // From the Windows VM test of 06.12.2026 (bundle seq 3, mod with a GML syntax error).
        const string skipped = "Guessed Location: x\n! skipped mod 'mistria_together.multiplayer' v5.2.0-beta4.2: Compile Error … MpBoot.gml:125: parse error\n" +
            "compile gate: OK\n0 mod(s) installed, 1 skipped\n";
        Assert.Contains("skipped the mod", MomiLog.Check(skipped, "x")!);
        Assert.Contains("skipped the mod", MomiLog.Check("compile gate: OK\n1 mod(s) installed, 1 skipped", "x")!);
        Assert.Contains("installed mods", MomiLog.Check("compile gate: OK\n0 mod(s) installed", "x")!);
        Assert.Null(MomiLog.Check("compile gate: OK\n1 mod(s) installed, 0 skipped", "x"));
    }

    const string Foreign = "Guessed Location: x\n! skipped mod 'someone.cooltrees' v1.0: Compile Error … foo.gml:3: parse error\ncompile gate: OK\n";

    [Fact]
    public void ASkippedForeignModIsNoFailureWhenOurModWasInstalled()
    {
        var log = Foreign + "Installing Multiplayer 5.5.3 ...\n1 mod(s) installed, 1 skipped\n";
        Assert.Null(MomiLog.Check(log, "x"));
    }

    [Fact]
    public void ALineForOurModWithoutAnInstalledModInTheTotalIsAFailure() =>
        Assert.Contains("no installed mods", MomiLog.Check("compile gate: OK\nInstalling Multiplayer 5.5.3 ...\n0 mod(s) installed\n", "x")!);

    [Fact]
    public void OurModSkippedIsAFailureEvenIfForeignModsWereInstalled()
    {
        var log = "Guessed Location: x\n! skipped mod 'mistria_together.multiplayer' v5.5.3: Compile Error\ncompile gate: OK\n" +
            "Installing CoolTrees 1.0 ...\n1 mod(s) installed, 1 skipped\n";
        Assert.Contains("skipped the mod", MomiLog.Check(log, "x")!);
    }

    [Fact]
    public void ALogWithoutALineForOurModIsAFailure() =>
        Assert.Contains("no line for our mod", MomiLog.Check("compile gate: OK\nInstalling CoolTrees 1.0 ...\n1 mod(s) installed\n", "x")!);

    [Fact]
    public void TheExtensionPackageIsRequiredOnlyWhenItShouldBeBuiltIn()
    {
        var log = "compile gate: OK\nInstalling Multiplayer 5.5.3 ...\n1 mod(s) installed\n";
        Assert.Null(MomiLog.Check(log, "x"));
        Assert.Contains("extension package", MomiLog.Check(log, "x", withExt: true)!);
        Assert.Null(MomiLog.Check(log + "Installing MistriaTogetherExt 5.5.3 ...\n", "x", withExt: true));
        var extSkipped = "! skipped mod 'mistria_together.mistriatogetherext' v5.5.3: Compile Error\n" + log;
        Assert.Contains("skipped the mod", MomiLog.Check(extSkipped, "x")!);
    }

    [Fact]
    public void AMissingVisualCppRuntimeSaysStartTheGameOnceFromSteam()
    {
        // From the Windows VM test of 06.12.2026: a fresh Windows without the VC++ runtime.
        const string log = "Guessed Location: x\ncompile pass FAILED (exit -1073741515)\n";
        Assert.Contains("start Fields of Mistria once from Steam", MomiLog.Check(log, "x")!);
    }

    [Fact]
    public void NoLocationAndNoGateSaysMomiDidNotFindTheGame() =>
        Assert.Contains("did not find the game", MomiLog.Check("Could not find Fields of Mistria\n", "E:\\Games\\Fields of Mistria")!);

    [Fact]
    public void AMissingGuessedLocationLineIsNotAnError() => Assert.Null(MomiLog.Check("compile gate: OK\n1 mod(s) installed", "x"));
}

public sealed class MomiDownloadTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    sealed class Fake(Func<HttpRequestMessage, HttpResponseMessage> answer) : HttpMessageHandler
    {
        public readonly List<Uri> Requested = [];
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Requested.Add(request.RequestUri!);
            return Task.FromResult(answer(request));
        }
    }

    static byte[] Content => Encoding.ASCII.GetBytes("pretend this is MOMI");
    static string Hash(byte[] bytes) => Convert.ToHexStringLower(SHA256.HashData(bytes));
    BundleMomi Momi(string url = "https://github.com/x/y/releases/download/1/MOMI.exe", byte[]? content = null) =>
        new("1.0", "MOMI.exe", url, Hash(content ?? Content));

    static HttpResponseMessage Ok(byte[] bytes) => new(HttpStatusCode.OK) { Content = new ByteArrayContent(bytes) };
    static HttpResponseMessage Redirect(string to) => new(HttpStatusCode.Found) { Headers = { Location = new Uri(to) } };
    string Dir => Path.Combine(_f.Root, "momi");

    [Fact]
    public async Task ADownloadWithTheRightHashIsStoredAndThenReady()
    {
        var runner = new MomiRunner(Dir, new Fake(_ => Ok(Content)));

        Assert.False(runner.IsReady(Momi()));
        Assert.Null(await runner.DownloadAsync(Momi(), default));

        Assert.True(runner.IsReady(Momi()));
        Assert.Equal(Content, File.ReadAllBytes(Path.Combine(Dir, "MOMI.exe")));
        Assert.False(File.Exists(Path.Combine(Dir, "MOMI.exe.part")));
    }

    [Fact]
    public async Task AWrongHashIsRefusedAndNothingStays()
    {
        var runner = new MomiRunner(Dir, new Fake(_ => Ok([1, 2, 3])));

        var problem = await runner.DownloadAsync(Momi(), default);

        Assert.Contains("checksum", problem);
        Assert.Empty(Directory.EnumerateFiles(Dir));
    }

    [Fact]
    public async Task RedirectsToGithubsOwnCdnAreFollowed()
    {
        var handler = new Fake(r => r.RequestUri!.Host == "github.com" ? Redirect("https://objects.githubusercontent.com/abc") : Ok(Content));

        Assert.Null(await new MomiRunner(Dir, handler).DownloadAsync(Momi(), default));
        Assert.Equal(2, handler.Requested.Count);
    }

    [Theory]
    [InlineData("https://evil.example/MOMI.exe")]
    [InlineData("http://objects.githubusercontent.com/x")]
    [InlineData("https://githubusercontent.com.evil.example/x")]
    [InlineData("https://notgithub.com/x")]
    public async Task ARedirectToAnotherHostOrToHttpIsRefusedWithoutAskingIt(string target)
    {
        var handler = new Fake(_ => Redirect(target));

        var problem = await new MomiRunner(Dir, handler).DownloadAsync(Momi(), default);

        Assert.Contains("not an allowed host", problem);
        Assert.Single(handler.Requested);
    }

    [Fact]
    public async Task EndlessRedirectsStop()
    {
        var handler = new Fake(_ => Redirect("https://github.com/loop"));

        Assert.Contains("too many redirects", await new MomiRunner(Dir, handler).DownloadAsync(Momi(), default));
    }

    [Fact]
    public async Task AnErrorStatusIsReported() =>
        Assert.Contains("HTTP 404", await new MomiRunner(Dir, new Fake(_ => new HttpResponseMessage(HttpStatusCode.NotFound))).DownloadAsync(Momi(), default));

    [Fact]
    public async Task ADownloadBiggerThanAllowedIsStoppedWhetherOrNotItAnnouncesItsSize()
    {
        var big = new byte[5000];
        var announced = new MomiRunner(Dir, new Fake(_ => Ok(big)), maxBytes: 1000);
        Assert.Contains("larger than expected", await announced.DownloadAsync(Momi(content: big), default));

        var unannounced = new MomiRunner(Dir, new Fake(_ => new HttpResponseMessage(HttpStatusCode.OK) { Content = new PushStreamContentOfUnknownLength(big) }), maxBytes: 1000);
        Assert.Contains("larger than expected", await unannounced.DownloadAsync(Momi(content: big), default));
        Assert.Empty(Directory.EnumerateFiles(Dir));
    }

    sealed class PushStreamContentOfUnknownLength(byte[] bytes) : HttpContent
    {
        protected override Task SerializeToStreamAsync(Stream stream, TransportContext? context) => stream.WriteAsync(bytes).AsTask();
        protected override bool TryComputeLength(out long length)
        {
            length = -1;
            return false;
        }
    }

    [Fact]
    public async Task ANonGithubUrlIsNeverRequested()
    {
        var handler = new Fake(_ => Ok(Content));

        Assert.Contains("not an allowed host", await new MomiRunner(Dir, handler).DownloadAsync(Momi("https://example.com/MOMI.exe"), default));
        Assert.Empty(handler.Requested);
    }
}

/// <summary>MOMI as a shell script: runs only on Linux (Windows is where the real thing runs, and where this is unverified).</summary>
[Collection("process")]
public sealed class MomiProcessTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    string _sha = new('a', 64);

    string Script(string body)
    {
        var dir = _f.Dir("momi");
        var path = Path.Combine(dir, "MOMI.exe");
        File.WriteAllText(path, "#!/bin/sh\n" + body);
        _sha = UpdateBundle.HashFile(path);
        if (!OperatingSystem.IsWindows())
            File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
        return dir;
    }

    BundleMomi Momi => new("1.0", "MOMI.exe", "https://github.com/x", _sha);

    [Fact]
    public async Task AMomiThatDoesNotMatchItsChecksumIsNeverRun()
    {
        if (OperatingSystem.IsWindows())
            return;
        var marker = Path.Combine(_f.Root, "ran");
        var dir = Script($"touch '{marker}'\necho 'compile gate: OK'\necho '1 mod(s) installed'\n");
        File.AppendAllText(Path.Combine(dir, "MOMI.exe"), "# changed after it was checked\n");

        var problem = await new MomiRunner(dir).RunAsync(Momi, "/g", Path.Combine(_f.Root, "l"), default);

        Assert.Contains("checksum", problem);
        Assert.False(File.Exists(marker));
    }

    [Fact]
    public async Task ASuccessfulRunIsRecognisedFromItsOutputAndLogged()
    {
        if (OperatingSystem.IsWindows())
            return;
        var dir = Script("echo 'Guessed Location: /the/game'\necho 'compile gate: OK'\necho '1 mod(s) installed'\necho 'no key' >&2\ncat > /dev/null\n");
        var log = Path.Combine(_f.Root, "momi.log");

        var problem = await new MomiRunner(dir).RunAsync(Momi, "/the/game", log, default);

        Assert.Null(problem);
        Assert.Contains("compile gate: OK", File.ReadAllText(log));
        Assert.Contains("no key", File.ReadAllText(log));   // stderr is collected too
    }

    [Fact]
    public async Task ARunThatChoseAnotherFolderOrFailedTheGateIsAProblem()
    {
        if (OperatingSystem.IsWindows())
            return;
        var dir = Script("echo 'Guessed Location: /elsewhere'\necho 'compile gate: OK'\necho '1 mod(s) installed'\n");
        Assert.Contains("another game folder", await new MomiRunner(dir).RunAsync(Momi, "/the/game", Path.Combine(_f.Root, "l1"), default));

        dir = Script("echo 'compile gate: FAILED'\n");
        Assert.Contains("compile gate", await new MomiRunner(dir).RunAsync(Momi, "/the/game", Path.Combine(_f.Root, "l2"), default));
    }

    [Fact]
    public async Task AMomiThatNeverEndsIsStoppedAfterTheTimeout()
    {
        if (OperatingSystem.IsWindows())
            return;
        var dir = Script("sleep 30\n");

        var problem = await new MomiRunner(dir, runTimeout: TimeSpan.FromMilliseconds(500)).RunAsync(Momi, "/g", Path.Combine(_f.Root, "l"), default);

        Assert.Contains("did not finish in time", problem);
    }

    [Fact]
    public async Task AMissingMomiIsAProblemNotACrash()
    {
        var problem = await new MomiRunner(_f.Dir("empty")).RunAsync(Momi, "/g", Path.Combine(_f.Root, "l"), default);

        Assert.Contains("could not be started", problem);
    }
}

public sealed class GameLocatorTests : IDisposable
{
    readonly UpdateFixture _f = new();
    public void Dispose() => _f.Dispose();

    string Library(string name, string installDir = "Fields of Mistria", bool createGame = true)
    {
        var lib = _f.Dir(name);
        var apps = Path.Combine(lib, "steamapps");
        Directory.CreateDirectory(apps);
        File.WriteAllText(Path.Combine(apps, "appmanifest_2142790.acf"), $"\"AppState\"\n{{\n\t\"installdir\"\t\t\"{installDir}\"\n}}");
        if (createGame)
            Directory.CreateDirectory(Path.Combine(apps, "common", installDir));
        return lib;
    }

    [Fact]
    public void TheExplicitFolderWinsAndMustExist()
    {
        var game = _f.Dir("explicit");

        Assert.Equal(game, GameLocator.Find(game, []));
        Assert.Null(GameLocator.Find(Path.Combine(_f.Root, "nope"), [Library("lib")]));
    }

    [Fact]
    public void TheGameIsFoundInTheSteamRootOrInAnotherLibraryListedInTheVdf()
    {
        var root = _f.Dir("steam");
        Directory.CreateDirectory(Path.Combine(root, "steamapps"));
        var second = Library("second", "My Mistria");
        File.WriteAllText(Path.Combine(root, "steamapps", "libraryfolders.vdf"), $"\"libraryfolders\"\n{{\n\"0\"\n{{\n\"path\"\t\t\"{second.Replace("\\", "\\\\")}\"\n}}\n}}");

        Assert.Equal(Path.Combine(second, "steamapps", "common", "My Mistria"), GameLocator.Find(null, [root]));
        var home = Library("home");
        Assert.Equal(Path.Combine(home, "steamapps", "common", "Fields of Mistria"), GameLocator.Find(null, [home]));
    }

    [Fact]
    public void AnInstallDirThatTriesToLeaveTheLibraryFallsBackToTheDefaultName()
    {
        var lib = Library("lib", "..\\..\\evil", createGame: false);
        Directory.CreateDirectory(Path.Combine(lib, "steamapps", "common", "Fields of Mistria"));

        Assert.Equal(Path.Combine(lib, "steamapps", "common", "Fields of Mistria"), GameLocator.Find(null, [lib]));
    }

    [Fact]
    public void NothingFoundIsNull() => Assert.Null(GameLocator.Find(null, [_f.Dir("empty")]));
}
