using System.Text;
using System.Text.RegularExpressions;
using MomiMpRelay.Crash;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;

namespace MomiMpRelay.Tests;

public sealed class CrashReportTests : IDisposable
{
    readonly string _root = Path.Combine(Path.GetTempPath(), "MomiMpRelay.Tests", Guid.NewGuid().ToString("N"));
    readonly string _mpDir;
    DateTime _now = new(2026, 12, 6, 20, 0, 0, DateTimeKind.Utc);

    public CrashReportTests()
    {
        _mpDir = Path.Combine(_root, "momi_mp");
        Directory.CreateDirectory(_mpDir);
    }

    public void Dispose()
    {
        try
        {
            Directory.Delete(_root, true);
        }
        catch { }
    }

    string ErrorPath => Path.Combine(_root, "error_log.json");
    CrashReporter NewReporter() => new(_mpDir, () => _now);

    void WriteCrash(string json, TimeSpan age)
    {
        File.WriteAllText(ErrorPath, json);
        File.SetLastWriteTimeUtc(ErrorPath, _now - age);
    }

    static CrashReportData Decode(byte[] packet)
    {
        Assert.True(RelayPacketCodec.TryDecode(packet, out var decoded));
        Assert.True(RelayPacketCodec.TryDecodeCrashReport(decoded, out var report));
        return report;
    }

    [Fact]
    public async Task OldCrashAtFirstRunIsNotSentButANewOneIsSentOnce()
    {
        WriteCrash("{\"report\":\"old\"}", TimeSpan.FromDays(2));
        var reporter = NewReporter();

        Assert.False(await reporter.PollAsync(default));
        Assert.False(reporter.TrySendPending(_ => true));

        _now += TimeSpan.FromMinutes(5);
        WriteCrash("{\"report\":\"new\"}", TimeSpan.FromSeconds(10));
        Assert.True(await reporter.PollAsync(default));
        Assert.False(await reporter.PollAsync(default));
        byte[]? sent = null;
        Assert.True(reporter.TrySendPending(p => { sent = p; return true; }));
        Assert.False(reporter.TrySendPending(_ => true));
        Assert.Equal("{\"report\":\"new\"}", Encoding.UTF8.GetString(Decode(sent!).Error));
    }

    [Fact]
    public async Task RestartDoesNotResendAHandledCrash()
    {
        var first = NewReporter();
        await first.PollAsync(default); // first run, no crash yet
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        Assert.True(await first.PollAsync(default));

        var restarted = NewReporter();

        Assert.False(await restarted.PollAsync(default));
        Assert.False(restarted.TrySendPending(_ => true));
    }

    [Fact]
    public async Task ACrashThatIsStillBeingWrittenWaits()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.Zero);

        Assert.False(await reporter.PollAsync(default));
        _now += TimeSpan.FromSeconds(3);
        Assert.True(await reporter.PollAsync(default));
    }

    [Fact]
    public async Task ReportIsKeptWhileDisconnectedAndSentAfterReconnect()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);

        Assert.False(reporter.TrySendPending(_ => false));
        Assert.False(reporter.TrySendPending(_ => false));
        Assert.True(reporter.TrySendPending(_ => true));
    }

    [Fact]
    public async Task AtMostOneReportPerMinuteAndTheNewestWins()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"first\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);
        Assert.True(reporter.TrySendPending(_ => true));

        _now += TimeSpan.FromSeconds(20);
        WriteCrash("{\"report\":\"second\"}", TimeSpan.FromSeconds(5));
        await reporter.PollAsync(default);
        _now += TimeSpan.FromSeconds(10);
        WriteCrash("{\"report\":\"third\"}", TimeSpan.FromSeconds(5));
        await reporter.PollAsync(default);
        Assert.False(reporter.TrySendPending(_ => true));

        _now += TimeSpan.FromSeconds(40);
        byte[]? sent = null;
        Assert.True(reporter.TrySendPending(p => { sent = p; return true; }));
        Assert.Equal("{\"report\":\"third\"}", Encoding.UTF8.GetString(Decode(sent!).Error));
        Assert.False(reporter.TrySendPending(_ => true));
    }

    [Fact]
    public async Task OwnCopyIsSavedWithTheLogTailCappedToLinesAndBytes()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        File.WriteAllText(Path.Combine(_root, "log.txt"), string.Join("\n", Enumerable.Range(1, 1000).Select(i => "line " + i)) + "\n");
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);
        byte[]? sent = null;
        reporter.TrySendPending(p => { sent = p; return true; });

        var log = Encoding.UTF8.GetString(Decode(sent!).Log).TrimEnd('\n').Split('\n');
        Assert.Equal(RelayLimits.CrashLogTailLines, log.Length);
        Assert.Equal("line 1000", log[^1]);
        Assert.Equal("line 601", log[0]);
        var saved = Directory.GetFiles(Path.Combine(_mpDir, CrashReportStore.DirectoryName));
        Assert.Matches(@"own-\d{8}-\d{6}\.json$", saved.Single(f => f.EndsWith(".json")));
        Assert.Single(saved, f => f.EndsWith(".log.txt"));
    }

    [Fact]
    public async Task HugeFilesAreCappedAndAMissingLogIsEmpty()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        WriteCrash(new string('x', RelayLimits.MaxCrashPartBytes * 2), TimeSpan.FromSeconds(10));
        File.WriteAllText(Path.Combine(_root, "log.txt"), new string('y', RelayLimits.MaxCrashPartBytes * 2));
        await reporter.PollAsync(default);
        byte[]? sent = null;
        reporter.TrySendPending(p => { sent = p; return true; });

        var report = Decode(sent!);
        Assert.Equal(RelayLimits.MaxCrashPartBytes, report.Error.Length);
        Assert.Equal(RelayLimits.MaxCrashPartBytes, report.Log.Length);

        File.Delete(Path.Combine(_root, "log.txt"));
        _now += TimeSpan.FromMinutes(5);
        WriteCrash("{\"report\":\"b\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);
        reporter.TrySendPending(p => { sent = p; return true; });
        Assert.Empty(Decode(sent!).Log);
    }

    [Fact]
    public void PartnerReportIsSavedUnderALocalSafeName()
    {
        var packet = RelayPacketCodec.EncodeCrashReport("{\"report\":\"..\\\\..\\\\evil\"}"u8, "log"u8);
        Assert.True(RelayPacketCodec.TryDecode(packet, out var decoded));

        var path = CrashReportStore.SavePartner(_mpDir, decoded, new DateTime(2026, 12, 6, 21, 30, 5));

        Assert.NotNull(path);
        Assert.Equal(Path.Combine(_mpDir, "crash_reports", "partner-20261206-213005.json"), path);
        Assert.Equal("{\"report\":\"..\\\\..\\\\evil\"}", File.ReadAllText(path));
        Assert.Equal("log", File.ReadAllText(Path.Combine(_mpDir, "crash_reports", "partner-20261206-213005.log.txt")));
        // The same second twice does not overwrite.
        Assert.EndsWith("partner-20261206-213005-1.json", CrashReportStore.SavePartner(_mpDir, decoded, new DateTime(2026, 12, 6, 21, 30, 5)));
    }

    [Theory]
    [InlineData(new byte[] { 0, 0, 0, 0, 1 })]
    [InlineData(new byte[] { 9, 0, 0, 0, 1 })]
    [InlineData(new byte[] { 1 })]
    public void MalformedPartnerReportIsDroppedAndWritesNothing(byte[] data)
    {
        Assert.Null(CrashReportStore.SavePartner(_mpDir, new RelayPacket(RelayPacketKind.CrashReport, data), DateTime.Now));
        Assert.Null(CrashReportStore.SavePartner(_mpDir, new RelayPacket(RelayPacketKind.Json, [1, 2, 3, 4, 5]), DateTime.Now));
        Assert.False(Directory.Exists(Path.Combine(_mpDir, "crash_reports")));
    }

    [Fact]
    public void OnlyTheNewestReportsAreKept()
    {
        var start = new DateTime(2026, 12, 6, 12, 0, 0);
        for (var i = 0; i < RelayLimits.MaxKeptCrashReports + 5; i++)
            CrashReportStore.Save(_mpDir, i % 2 == 0 ? CrashReportStore.Own : CrashReportStore.Partner, [1], [2], start.AddMinutes(i));

        var names = Directory.GetFiles(Path.Combine(_mpDir, "crash_reports"), "*.json").Select(Path.GetFileName).ToList();
        Assert.Equal(RelayLimits.MaxKeptCrashReports, names.Count);
        Assert.Equal(RelayLimits.MaxKeptCrashReports, Directory.GetFiles(Path.Combine(_mpDir, "crash_reports"), "*.log.txt").Length);
        Assert.DoesNotContain(names, n => Regex.IsMatch(n!, @"-20261206-12(0[0-4])00\.json"));
        Assert.Contains(names, n => n!.EndsWith("-20261206-122400.json"));
    }

    [Fact]
    public async Task AFailingSendKeepsTheReportAndDoesNotThrow()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);

        Assert.False(reporter.TrySendPending(_ => throw new ObjectDisposedException("session")));
        Assert.True(reporter.TrySendPending(_ => true));
    }

    [Fact]
    public async Task ATrailingSeparatorOnTheMpDirStillFindsTheGamesErrorLog()
    {
        var reporter = new CrashReporter(_mpDir + Path.DirectorySeparatorChar, () => _now);
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));

        Assert.True(await reporter.PollAsync(default));
    }

    [Fact]
    public void ParallelSavesNeverShareAName()
    {
        var at = new DateTime(2026, 12, 6, 12, 0, 0);
        Parallel.For(0, 10, _ => CrashReportStore.Save(_mpDir, CrashReportStore.Partner, [1], [2], at));

        Assert.Equal(10, Directory.GetFiles(Path.Combine(_mpDir, "crash_reports"), "*.json").Length);
    }
}
