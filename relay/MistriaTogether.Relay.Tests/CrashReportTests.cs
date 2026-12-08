using System.Text;
using System.Text.RegularExpressions;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Tests;

public sealed class CrashReportTests : IDisposable
{
    readonly string _root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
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
    public async Task RestartDoesNotResendACrashThatWasSent()
    {
        var first = NewReporter();
        await first.PollAsync(default); // first run, no crash yet
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        Assert.True(await first.PollAsync(default));
        Assert.True(first.TrySendPending(_ => true));

        var restarted = NewReporter();

        Assert.False(await restarted.PollAsync(default));
        Assert.False(restarted.TrySendPending(_ => true));
        Assert.False(File.Exists(Path.Combine(_mpDir, "crash_pending.txt")));
    }

    [Fact]
    public async Task ACrashNotSentBeforeARestartIsHeldAndSentAfterItWithoutASecondCopy()
    {
        var first = NewReporter();
        await first.PollAsync(default);
        var statePath = Path.Combine(_mpDir, "crash_last.txt");
        var before = File.ReadAllText(statePath);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await first.PollAsync(default);
        Assert.False(first.TrySendPending(_ => false));
        Assert.Equal(before, File.ReadAllText(statePath)); // not handled until sent

        var restarted = NewReporter();
        Assert.False(await restarted.PollAsync(default)); // held, not detected anew
        byte[]? sent = null;
        Assert.True(restarted.TrySendPending(p => { sent = p; return true; }));

        Assert.Equal("{\"report\":\"a\"}", Encoding.UTF8.GetString(Decode(sent!).Error));
        Assert.Single(Directory.GetFiles(Path.Combine(_mpDir, CrashReportStore.DirectoryName), "own-*.json"));
        Assert.NotEqual(before, File.ReadAllText(statePath));
        Assert.False(await NewReporter().PollAsync(default));
        Assert.False(NewReporter().TrySendPending(_ => true));
    }

    [Fact]
    public async Task APendingCrashWhoseFilesAreGoneIsDetectedAgainFromErrorLog()
    {
        var first = NewReporter();
        await first.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await first.PollAsync(default);
        foreach (var f in Directory.GetFiles(Path.Combine(_mpDir, CrashReportStore.DirectoryName)))
            File.Delete(f);

        var restarted = NewReporter();

        // The report on disk is gone, but error_log.json still holds the crash: it is not lost.
        Assert.True(await restarted.PollAsync(default));
        Assert.True(restarted.TrySendPending(_ => true));
    }

    [Fact]
    public async Task ARepeatingSendErrorIsLoggedOncePerMinute()
    {
        var lines = new List<string>();
        var reporter = new CrashReporter(_mpDir, () => _now, lines.Add);
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);

        for (var i = 0; i < 100; i++)
        {
            _now += TimeSpan.FromMilliseconds(50);
            Assert.False(reporter.TrySendPending(_ => throw new IOException("boom")));
        }
        Assert.Single(lines);
        _now += TimeSpan.FromMinutes(1);
        reporter.TrySendPending(_ => throw new IOException("boom"));
        Assert.Equal(2, lines.Count);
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
    public void OwnAndPartnerReportsArePrunedIndependently()
    {
        var start = new DateTime(2026, 12, 6, 12, 0, 0);
        for (var i = 0; i < 3; i++)
            CrashReportStore.Save(_mpDir, CrashReportStore.Own, [1], [2], start.AddMinutes(i));
        // A flood of partner reports keeps its own 20 and never touches the own ones.
        for (var i = 0; i < RelayLimits.MaxKeptCrashReports + 5; i++)
            CrashReportStore.Save(_mpDir, CrashReportStore.Partner, [1], [2], start.AddMinutes(10 + i));
        for (var i = 3; i < RelayLimits.MaxKeptCrashReports + 5; i++)
            CrashReportStore.Save(_mpDir, CrashReportStore.Own, [1], [2], start.AddMinutes(i));

        var dir = Path.Combine(_mpDir, "crash_reports");
        var own = Directory.GetFiles(dir, "own-*.json").Select(Path.GetFileName).ToList();
        var partner = Directory.GetFiles(dir, "partner-*.json").Select(Path.GetFileName).ToList();
        Assert.Equal(RelayLimits.MaxKeptCrashReports, own.Count);
        Assert.Equal(RelayLimits.MaxKeptCrashReports, partner.Count);
        Assert.DoesNotContain(own, n => n!.EndsWith("-20261206-120000.json")); // oldest own pruned
        Assert.Contains(own, n => n!.EndsWith("-20261206-122400.json"));
        Assert.Equal(2 * RelayLimits.MaxKeptCrashReports, Directory.GetFiles(dir, "*.log.txt").Length);
    }

    [Fact]
    public void ALogWithoutItsJsonIsCleanedUp()
    {
        var dir = Path.Combine(_mpDir, "crash_reports");
        Directory.CreateDirectory(dir);
        File.WriteAllText(Path.Combine(dir, "own-20261201-100000.log.txt"), "orphan");

        CrashReportStore.Save(_mpDir, CrashReportStore.Partner, [1], [2], new DateTime(2026, 12, 6, 12, 0, 0));

        Assert.False(File.Exists(Path.Combine(dir, "own-20261201-100000.log.txt")));
        Assert.Single(Directory.GetFiles(dir, "*.log.txt"));
    }

    [Fact]
    public void CrashIntakeDropsUnboundSessionsAndAllowsOnePerMinutePerSessionAndHostWide()
    {
        var lines = new List<string>();
        var intake = new CrashIntake(lines.Add);
        var a = CrashIntake.NewSessionGate();
        var b = CrashIntake.NewSessionGate();

        // Unbound: dropped, and it does not use up the slot of a later bound packet.
        Assert.False(intake.Accept(a, false, _now, "x"));
        Assert.True(intake.Accept(a, true, _now, "x"));
        Assert.False(intake.Accept(a, true, _now.AddSeconds(10), "x")); // per session
        Assert.False(intake.Accept(b, true, _now.AddSeconds(10), "y")); // host-wide, e.g. after a reconnect
        Assert.True(intake.Accept(b, true, _now.AddSeconds(61), "y"));
    }

    [Fact]
    public void CrashIntakeLetsTwoHonestReportsSentAMinuteApartPassDespiteDelay()
    {
        var intake = new CrashIntake(_ => { });
        var session = CrashIntake.NewSessionGate();
        Assert.True(intake.Accept(session, true, _now.AddSeconds(2), "x")); // first one arrived late (resend)
        Assert.True(intake.Accept(session, true, _now.AddSeconds(60), "x"));
    }

    [Fact]
    public void ASetBackClockNeverBlocksTheGateOrTheSender()
    {
        var intake = new CrashIntake(_ => { });
        var session = CrashIntake.NewSessionGate();
        Assert.True(intake.Accept(session, true, _now, "x"));
        Assert.True(intake.Accept(session, true, _now.AddHours(-3), "x"));
    }

    [Fact]
    public async Task ASetBackClockStillLetsTheNextCrashBeSent()
    {
        var reporter = NewReporter();
        await reporter.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await reporter.PollAsync(default);
        Assert.True(reporter.TrySendPending(_ => true));
        _now = _now.AddSeconds(5);
        WriteCrash("{\"report\":\"b\"}", TimeSpan.FromSeconds(2));
        await reporter.PollAsync(default);
        _now = _now.AddHours(-5); // clock set back after the send
        Assert.True(reporter.TrySendPending(_ => true));
    }

    [Fact]
    public async Task AnUnreadableStateFileDoesNotSwallowAnUnsentCrash()
    {
        var first = NewReporter();
        await first.PollAsync(default);
        WriteCrash("{\"report\":\"a\"}", TimeSpan.FromSeconds(10));
        await first.PollAsync(default);
        File.WriteAllText(Path.Combine(_mpDir, "crash_last.txt"), ""); // cut short

        var restarted = NewReporter();
        Assert.False(await restarted.PollAsync(default)); // held, not new
        Assert.True(restarted.TrySendPending(_ => true));
    }

    [Fact]
    public void CrashIntakeLogsDropsAtMostOncePerMinute()
    {
        var lines = new List<string>();
        var intake = new CrashIntake(lines.Add);
        var session = CrashIntake.NewSessionGate();

        for (var i = 0; i < 50; i++)
            intake.Accept(session, false, _now.AddSeconds(i), "x");
        Assert.Single(lines);
        intake.Accept(session, false, _now.AddSeconds(61), "x");
        Assert.Equal(2, lines.Count);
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
