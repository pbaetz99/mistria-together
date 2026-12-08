using System.Text;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Diag;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Tests;

public sealed class DiagCodecTests
{
    [Fact]
    public void RoundTripKeepsTheJson()
    {
        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeDiagReport("{\"a\":1}"u8), out var p));
        Assert.Equal(RelayPacketKind.DiagReport, p.Kind);
        Assert.Equal("{\"a\":1}", Encoding.UTF8.GetString(p.Data));
    }

    [Fact]
    public void EmptyAndOversizedAreRefused()
    {
        Assert.False(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeDiagReport([]), out _));
        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeDiagReport(new byte[RelayLimits.MaxDiagReportBytes]), out _));
        Assert.False(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeDiagReport(new byte[RelayLimits.MaxDiagReportBytes + 1]), out _));
    }

    [Fact]
    public void AnUnknownKindIsRefusedLikeAnOldRelayDoesWithKind5()
        => Assert.False(RelayPacketCodec.TryDecode([7, 1, 2], out _));

    [Fact]
    public void CrashDefaultsOfTheIntakeStayAndDiagOptionsApply()
    {
        var lines = new List<string>();
        var intake = new CrashIntake(lines.Add, TimeSpan.FromSeconds(5), "[DIAG]", "diag report");
        var gate = new IntervalGate(TimeSpan.FromSeconds(5));
        var t = DateTime.UtcNow;
        Assert.False(intake.Accept(gate, false, t, "x"));
        Assert.Contains("[DIAG] Dropped a diag report from x: no player bound yet", lines[0]);
        Assert.True(intake.Accept(gate, true, t, "x"));
        Assert.False(intake.Accept(gate, true, t.AddSeconds(1), "x"));
        Assert.True(intake.Accept(new IntervalGate(TimeSpan.FromSeconds(5)), true, t.AddSeconds(6), "y"));
    }
}

public sealed class DiagReportTests : IDisposable
{
    readonly string _root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
    readonly string _mp;
    DateTime _now = new(2026, 12, 6, 20, 0, 0, DateTimeKind.Utc);

    public DiagReportTests()
    {
        _mp = Path.Combine(_root, "momi_mp");
        Directory.CreateDirectory(_mp);
    }

    public void Dispose()
    {
        try { Directory.Delete(_root, true); } catch { }
    }

    string Reports => Path.Combine(_mp, "diag_reports");
    string OutPath => Path.Combine(_mp, "diag_out.json");
    string GameLog => Path.Combine(_root, "log.txt");
    string ModLog => Path.Combine(_root, "mod_data", "mistria_together", "logs", "mistria_together.log");
    DiagReporter New(string version = "5.2.0.0") => new(_mp, () => _now, () => version, _ => { });
    string[] Files() => Directory.Exists(Reports) ? Directory.GetFiles(Reports).Select(f => Path.GetFileName(f)!).Order().ToArray() : [];
    JsonObject Read(string file) => JsonNode.Parse(File.ReadAllText(Path.Combine(Reports, file)))!.AsObject();

    void Control(string json) => File.WriteAllText(Path.Combine(_mp, "mp_control.json"), json);

    void ModReport(int seq, string kind = "frame", string sum = "frame avg 24 ms", string extra = "")
    {
        File.WriteAllText(OutPath, $"{{\"v\":1,\"seq\":{seq},\"kind\":\"{kind}\",\"sum\":\"{sum}\",\"mod\":\"5.2.0\"{extra}}}");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(5) + TimeSpan.FromMilliseconds(seq)); // each write is a new write time
    }

    // ---- store ----

    [Fact]
    public void StoreNamesComeFromTimeRoleAndAllowedKindOnly()
    {
        var path = DiagReportStore.Save(_mp, "joiner", "../../x", "{}"u8, new DateTime(2026, 12, 6, 21, 5, 7));
        Assert.Equal("20261206-210507-joiner-other.json", Path.GetFileName(path));
        var again = DiagReportStore.Save(_mp, "joiner", "hitch", "{}"u8, new DateTime(2026, 12, 6, 21, 5, 7));
        var twice = DiagReportStore.Save(_mp, "joiner", "hitch", "{}"u8, new DateTime(2026, 12, 6, 21, 5, 7));
        Assert.Equal("20261206-210507-joiner-hitch.json", Path.GetFileName(again));
        Assert.Equal("20261206-210507-joiner-hitch-1.json", Path.GetFileName(twice));
    }

    [Fact]
    public void PartnerReportIsSavedAsJoinerAndLoggedOnceWithoutControlChars()
    {
        var lines = new List<string>();
        var json = "{\"kind\":\"frame\",\"role\":\"host\",\"sum\":\"a\\nb\\u0007" + new string('x', 400) + "\"}";
        var path = DiagReportStore.SavePartner(_mp, new RelayPacket(RelayPacketKind.DiagReport, Encoding.UTF8.GetBytes(json)), _now, lines.Add);
        Assert.NotNull(path);
        Assert.EndsWith("-joiner-frame.json", path);
        Assert.Equal("joiner", JsonNode.Parse(File.ReadAllText(path!))!["role"]!.GetValue<string>());
        var line = Assert.Single(lines);
        Assert.StartsWith("[DIAG] partner report frame: a?b?", line);
        Assert.True(line.Length <= 200);
        Assert.DoesNotContain(line, c => char.IsControl(c));
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("[1,2]")]
    [InlineData("\"str\"")]
    public void PartnerReportThatIsNotAJsonObjectIsDropped(string text)
    {
        var lines = new List<string>();
        Assert.Null(DiagReportStore.SavePartner(_mp, new RelayPacket(RelayPacketKind.DiagReport, Encoding.UTF8.GetBytes(text)), _now, lines.Add));
        Assert.Empty(Files());
        Assert.Single(lines);
    }

    [Fact]
    public void PartnerReportsNeverPushOutOwnOnes()
    {
        DiagReportStore.Save(_mp, "host", "tick", "{}"u8, _now.AddDays(-9));
        for (var i = 0; i < RelayLimits.MaxKeptDiagReports + 10; i++)
            DiagReportStore.Save(_mp, "joiner", "frame", "{}"u8, _now.AddSeconds(i));
        Assert.Single(Files(), f => f.Contains("-host-"));
        Assert.Equal(RelayLimits.MaxKeptDiagReports, Files().Count(f => f.Contains("-joiner-")));
    }

    // ---- reporter ----

    [Fact]
    public async Task AModReportIsTakenOncePerSeqAndSavedLocally()
    {
        Control("{\"mode\":\"host\"}");
        var r = New();
        ModReport(1, "hitch", "one frame 400 ms");
        Assert.Equal(1, await r.PollAsync(default));
        Assert.Equal(0, await r.PollAsync(default));
        var f = Assert.Single(Files());
        Assert.EndsWith("-host-hitch.json", f);
        var j = Read(f);
        Assert.Equal("host", j["role"]!.GetValue<string>());
        Assert.Equal("5.2.0.0", j["relay"]!.GetValue<string>());
        Assert.NotNull(j["at"]);
    }

    [Fact]
    public async Task AFileTouchedASecondAgoWaitsAndOneOver32KbOrNotAnObjectIsIgnored()
    {
        var r = New();
        ModReport(1);
        File.SetLastWriteTimeUtc(OutPath, _now);
        Assert.Equal(0, await r.PollAsync(default));
        _now += TimeSpan.FromSeconds(2);
        Assert.Equal(1, await r.PollAsync(default));

        _now += TimeSpan.FromMinutes(3);
        ModReport(2, extra: ",\"pad\":\"" + new string('x', RelayLimits.MaxDiagModBytes) + "\"");
        Assert.Equal(0, await r.PollAsync(default));
        File.WriteAllText(OutPath, "[1]");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(5));
        Assert.Equal(0, await r.PollAsync(default));
    }

    [Fact]
    public async Task ReportCarriesTheLast50ModLogLines()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(ModLog)!);
        File.WriteAllLines(ModLog, Enumerable.Range(1, 120).Select(i => $"line {i}"));
        ModReport(1);
        await New().PollAsync(default);
        var lines = Read(Files()[0])["mod_log"]!.AsArray().Select(n => n!.GetValue<string>()).ToArray();
        Assert.Equal(RelayLimits.DiagModLogLines, lines.Length);
        Assert.Equal("line 120", lines[^1]);
        Assert.Equal("line 71", lines[0]);
    }

    [Fact]
    public async Task ReportTakesTheLogOfAnOldModOnlyWhileTheNewOneIsMissing()
    {
        var legacy = Path.Combine(_root, "mod_data", Legacy.LegacyNames.ModDataFolder, "logs", Legacy.LegacyNames.ModLogFile);
        Directory.CreateDirectory(Path.GetDirectoryName(legacy)!);
        File.WriteAllLines(legacy, ["from the old folder"]);
        ModReport(1);
        await New().PollAsync(default);
        var first = Files()[0];
        Assert.Equal("from the old folder", Read(first)["mod_log"]!.AsArray()[^1]!.GetValue<string>());

        Directory.CreateDirectory(Path.GetDirectoryName(ModLog)!);
        File.WriteAllLines(ModLog, ["from the new folder"]);
        ModReport(2);
        await New().PollAsync(default);
        Assert.Equal("from the new folder", Read(Files().Single(f => f != first))["mod_log"]!.AsArray()[^1]!.GetValue<string>());
    }

    [Fact]
    public async Task ScrubRemovesHomePathsIpsCodeSteamIdsButKeepsTheVersion()
    {
        Control("{\"mode\":\"join\",\"ip\":\"my-host.example\",\"join_code\":\"sesam-7\"}");
        Directory.CreateDirectory(Path.GetDirectoryName(ModLog)!);
        File.WriteAllLines(ModLog,
        [
            "control -> join 192.168.1.20:7777 (seq 1)",
            @"load C:\Users\Someone\AppData\x and C:\Users\Jane Doe\y and /home/someone/y and /Users/someone/z and /home/max muster/q",
            "code sesam-7 host my-host.example id 76561198012345678",
        ]);
        ModReport(1, sum: @"in C:\\Users\\Someone\\x 10.0.0.5");
        await New("5.2.0.1").PollAsync(default);
        var frame = Files().Single(f => f.EndsWith("-frame.json")); // a joiner also saves its env report
        var text = File.ReadAllText(Path.Combine(Reports, frame));
        foreach (var bad in new[] { "192.168.1.20", "Someone", "Doe", "someone", "muster", "sesam-7", "my-host.example", "76561198012345678", "10.0.0.5" })
            Assert.DoesNotContain(bad, text);
        Assert.Contains("x.x.x.x", text);
        Assert.Equal("5.2.0.1", Read(frame)["relay"]!.GetValue<string>());
    }

    [Fact]
    public async Task ASteamIdInAGameLogLineOrGluedToAWordIsScrubbed()
    {
        File.WriteAllLines(GameLog, ["[00] start"]);
        var r = New();
        await r.PollAsync(default);
        string[] ids = ["7656119" + "8012345678", "7656119" + "8087654321", "7656119" + "8011112222"]; // built, so the repo holds no id (I8)
        File.AppendAllLines(GameLog, [$"[22 | 6:00am] ERROR user {ids[0]} left", $"[22 | 6:01am] WARN id_{ids[1]}x and steam={ids[2]}"]);
        _now += TimeSpan.FromSeconds(10);
        await r.PollAsync(default);
        Assert.NotEmpty(Files());
        foreach (var f in Files())
        {
            var text = File.ReadAllText(Path.Combine(Reports, f));
            foreach (var id in ids)
                Assert.DoesNotContain(id, text);
        }
        Assert.Contains("steamid", File.ReadAllText(Path.Combine(Reports, Files()[0])));
    }

    [Fact]
    public async Task TwoModReportsInOneFileAreBothSavedAndAnOldSingleObjectStillWorks()
    {
        Control("{\"mode\":\"host\"}");
        File.WriteAllText(OutPath, "[{\"v\":1,\"seq\":1,\"up_s\":9,\"kind\":\"hitch\",\"sum\":\"one frame 400 ms\"},{\"v\":1,\"seq\":2,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"mod error in lab: boom\"}]");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(5));
        var r = New();
        Assert.Equal(2, await r.PollAsync(default));
        Assert.Contains(Files(), f => f.EndsWith("-host-hitch.json"));
        Assert.Contains(Files(), f => f.EndsWith("-host-mod_error.json"));
        Assert.False(File.Exists(OutPath)); // taken: a relay restart does not report them again
        ModReport(3, "frame");
        Assert.Equal(1, await r.PollAsync(default));
    }

    [Fact]
    public async Task AListThatWasNotDeletedInTimeIsNotReportedTwice()
    {
        Control("{\"mode\":\"host\"}");
        var one = "{\"v\":1,\"seq\":1,\"up_s\":9,\"kind\":\"hitch\",\"sum\":\"a\"}";
        var two = "{\"v\":1,\"seq\":2,\"up_s\":9,\"kind\":\"frame\",\"sum\":\"b\"}";
        var r = New();
        File.WriteAllText(OutPath, $"[{one}]");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(5));
        Assert.Equal(1, await r.PollAsync(default));
        // the mod rewrote the file with the old report and a new one between the relay's read and its delete
        File.WriteAllText(OutPath, $"[{one},{two}]");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(4));
        Assert.Equal(1, await r.PollAsync(default));
        Assert.Equal(2, Files().Length);
    }

    [Fact]
    public async Task ASameSeqAfterAGameRestartIsANewReport()
    {
        Control("{\"mode\":\"host\"}");
        var r = New();
        File.WriteAllText(OutPath, "{\"v\":1,\"run\":100,\"seq\":1,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"a\"}");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(5));
        Assert.Equal(1, await r.PollAsync(default));
        _now += TimeSpan.FromMinutes(5); // clears the per-kind rate gate
        File.WriteAllText(OutPath, "{\"v\":1,\"run\":200,\"seq\":1,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"a\"}");
        File.SetLastWriteTimeUtc(OutPath, _now - TimeSpan.FromSeconds(5));
        Assert.Equal(1, await r.PollAsync(default));
    }

    [Fact]
    public async Task ScrubAlsoRemovesTheCodeGivenOnTheCommandLine()
    {
        Control("{\"mode\":\"join\",\"ip\":\"my-host.example\",\"join_code\":\"file-code-1\"}");
        ModReport(1, sum: "boom cli-code-9 and file-code-1");
        await new DiagReporter(_mp, () => _now, () => "", _ => { }, cliCode: "cli-code-9").PollAsync(default);
        var text = File.ReadAllText(Path.Combine(Reports, Files()[0]));
        Assert.DoesNotContain("cli-code-9", text);
        Assert.DoesNotContain("file-code-1", text);
    }

    [Fact]
    public async Task AHugeLogIsCappedAt64KbAndStaysValidJson()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(ModLog)!);
        File.WriteAllLines(ModLog, Enumerable.Range(1, 200).Select(_ => new string('ü', 2000)));
        File.WriteAllLines(GameLog, ["[00] start"]);
        var pf = string.Join(",", Enumerable.Range(0, 12).Select(_ => "{\"ms\":1,\"x\":{\"a\":[1,2,3],\"pad\":\"" + new string('p', 2000) + "\"}}"));
        ModReport(1, extra: ",\"pf\":[" + pf + "]");
        await New().PollAsync(default);
        var bytes = File.ReadAllBytes(Path.Combine(Reports, Files()[0]));
        Assert.True(bytes.Length <= RelayLimits.MaxDiagReportBytes, bytes.Length.ToString());
        Assert.NotNull(JsonNode.Parse(bytes));
    }

    [Fact]
    public async Task GameLogErrorAndWarnLinesTriggerOnceAndStartupLinesNever()
    {
        File.WriteAllLines(GameLog, ["[00] ERROR early startup"]);
        var r = New();
        Assert.Equal(0, await r.PollAsync(default)); // first run starts at the end
        File.AppendAllLines(GameLog, ["[00] ERROR startup again", "[22 | 6:00am] INFO fine", "[EC | 6:01am] WARN odd thing"]);
        _now += TimeSpan.FromSeconds(10);
        Assert.Equal(1, await r.PollAsync(default));
        Assert.EndsWith("-host-game_warn.json", Assert.Single(Files()));
        File.AppendAllLines(GameLog, ["[22 | 6:05am] WARN odd thing"]); // same text: once
        _now += TimeSpan.FromMinutes(3);
        Assert.Equal(0, await r.PollAsync(default));
        File.AppendAllLines(GameLog, ["[22 | 6:06am] ERROR boom"]);
        Assert.Equal(1, await r.PollAsync(default));
        Assert.Contains(Files(), f => f.EndsWith("-host-game_error.json"));
    }

    [Fact]
    public async Task ARestartedGameLogIsReadFromTheStartWithoutStartupTriggers()
    {
        File.WriteAllText(GameLog, string.Concat(Enumerable.Repeat("[22 | 6:00am] INFO padding padding\n", 50)));
        var r = New();
        await r.PollAsync(default);
        File.WriteAllLines(GameLog, ["[00] ERROR start", "[01 | 6:00am] WARN new run"]);
        _now += TimeSpan.FromSeconds(10);
        Assert.Equal(1, await r.PollAsync(default));
    }

    [Fact]
    public async Task OnePerKindPerTwoMinutesAndTenPerHour()
    {
        var r = New();
        ModReport(1, "frame");
        Assert.Equal(1, await r.PollAsync(default));
        _now += TimeSpan.FromSeconds(30);
        ModReport(2, "frame");
        Assert.Equal(0, await r.PollAsync(default));
        ModReport(3, "tick");
        Assert.Equal(1, await r.PollAsync(default));

        var kinds = new[] { "frame", "tick", "hitch", "mod_error" };
        var saved = 2;
        for (var i = 0; i < 12; i++)
        {
            _now += TimeSpan.FromMinutes(2.1);
            ModReport(10 + i, kinds[i % 4]);
            saved += await r.PollAsync(default);
            if (_now - new DateTime(2026, 12, 6, 20, 0, 0, DateTimeKind.Utc) < TimeSpan.FromMinutes(59))
                Assert.True(saved <= RelayLimits.DiagMaxPerHour);
        }
        Assert.True(saved < 14);
    }

    [Fact]
    public async Task SwitchOffSavesNothingAndAMissingKeyCountsAsOn()
    {
        Control("{\"mode\":\"host\",\"diag\":false}");
        ModReport(1);
        Assert.Equal(0, await New().PollAsync(default));
        Assert.Empty(Files());
        Control("{\"mode\":\"host\"}");
        ModReport(2);
        Assert.Equal(1, await New().PollAsync(default));
    }

    [Fact]
    public async Task SwitchingReportsOffDropsWhatIsQueuedAndSendsNothingMore()
    {
        Control("{\"mode\":\"join\"}");
        var r = New();
        ModReport(1, "frame");
        await r.PollAsync(default);
        Control("{\"mode\":\"join\",\"diag\":false}");
        await r.PollAsync(default);
        Assert.False(r.TrySendPending(_ => true));
        Control("{\"mode\":\"join\"}");
        await r.PollAsync(default);
        Assert.False(r.TrySendPending(_ => true)); // the dropped report does not come back
    }

    [Fact]
    public async Task ReportsQueuedForOneHostNeverGoToAnother()
    {
        Control("{\"mode\":\"join\"}");
        var r = New();
        r.BeginSession("host-a");
        ModReport(1, "frame");
        await r.PollAsync(default);
        r.BeginSession("host-a"); // a reconnect to the same host keeps them
        r.BeginSession("host-b");
        Assert.True(r.TrySendPending(p => Encoding.UTF8.GetString(p).Contains("\"kind\":\"env\""))); // only the env report stays
        _now += TimeSpan.FromSeconds(11);
        Assert.False(r.TrySendPending(_ => true));
    }

    [Fact]
    public async Task OnlyTheJoinerQueuesAndSendsAtMostFourWithTenSecondsBetween()
    {
        Control("{\"mode\":\"host\"}");
        var host = New();
        ModReport(1);
        await host.PollAsync(default);
        Assert.False(host.TrySendPending(_ => true));

        Control("{\"mode\":\"join\"}");
        var r = New();
        var kinds = new[] { "frame", "tick", "hitch", "mod_error", "game_error" };
        for (var i = 0; i < 5; i++)
        {
            ModReport(10 + i, kinds[i]);
            await r.PollAsync(default);
        }
        var sent = new List<byte[]>();
        Assert.True(r.TrySendPending(_ => true)); // the env report of this start goes first
        _now += TimeSpan.FromSeconds(11);
        Assert.True(r.TrySendPending(p => { sent.Add(p); return true; }));
        Assert.False(r.TrySendPending(p => { sent.Add(p); return true; }));
        _now += TimeSpan.FromSeconds(11);
        Assert.True(r.TrySendPending(p => { sent.Add(p); return true; }));
        _now += TimeSpan.FromSeconds(11);
        Assert.True(r.TrySendPending(p => { sent.Add(p); return true; }));
        _now += TimeSpan.FromSeconds(11);
        Assert.True(r.TrySendPending(p => { sent.Add(p); return true; }));
        _now += TimeSpan.FromSeconds(11);
        Assert.False(r.TrySendPending(p => { sent.Add(p); return true; })); // 5 queued, oldest dropped, 4 sent
        Assert.Equal(4, sent.Count);
        Assert.True(RelayPacketCodec.TryDecode(sent[0], out var p0));
        Assert.Equal(RelayPacketKind.DiagReport, p0.Kind);
        Assert.Contains("\"role\":\"joiner\"", Encoding.UTF8.GetString(p0.Data));
    }

    [Fact]
    public async Task AFailingSendKeepsTheReportAndIsLoggedOncePerMinute()
    {
        Control("{\"mode\":\"join\"}");
        var errors = new List<string>();
        var r = new DiagReporter(_mp, () => _now, () => "", errors.Add);
        ModReport(1);
        await r.PollAsync(default);
        Assert.False(r.TrySendPending(_ => throw new IOException("down")));
        _now += TimeSpan.FromSeconds(20);
        Assert.False(r.TrySendPending(_ => throw new IOException("down")));
        Assert.Single(errors);
        Assert.False(r.TrySendPending(_ => false));
        Assert.True(r.TrySendPending(_ => true));
    }
}
