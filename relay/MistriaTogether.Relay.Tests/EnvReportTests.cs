using System.Text.Json.Nodes;
using MistriaTogether.Relay.Diag;

namespace MistriaTogether.Relay.Tests;

public sealed class EnvReportTests : IDisposable
{
    readonly string _root = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"));
    readonly string _mp;
    DateTime _now = new(2026, 12, 8, 20, 0, 0, DateTimeKind.Utc);

    sealed class FakeProbe(string? sac, string? av, string? build, bool boom = false) : IEnvProbe
    {
        public int Reads;
        public EnvRaw Read()
        {
            Reads++;
            return boom ? throw new InvalidOperationException("no registry") : new EnvRaw(sac, av, build);
        }
    }

    public EnvReportTests()
    {
        _mp = Path.Combine(_root, "momi_mp");
        Directory.CreateDirectory(_mp);
    }

    public void Dispose()
    {
        try { Directory.Delete(_root, true); } catch { }
    }

    DiagReporter New(IEnvProbe? probe) => new(_mp, () => _now, () => "5.2.0.0", _ => { }, envProbe: probe);
    void Control(string mode) => File.WriteAllText(Path.Combine(_mp, "mp_control.json"), $"{{\"mode\":\"{mode}\"}}");
    string[] Files() => Directory.Exists(Path.Combine(_mp, "diag_reports")) ? Directory.GetFiles(Path.Combine(_mp, "diag_reports")) : [];
    static JsonObject Json(string f) => JsonNode.Parse(File.ReadAllText(f))!.AsObject();

    [Fact]
    public async Task TheEnvReportHasExactlyTheThreeFieldsAndNothingElseGetsThrough()
    {
        Control("join");
        var r = New(new FakeProbe("2", "defender", "26100"));
        await r.PollAsync(default);
        var file = Assert.Single(Files());
        Assert.EndsWith("-joiner-env.json", file);
        var o = Json(file);
        Assert.Equal(["at", "av", "build", "kind", "role", "sac", "sum", "v"], o.Select(p => p.Key).Order().ToArray());
        Assert.Equal("2", (string?)o["sac"]);
        Assert.Equal("defender", (string?)o["av"]);
        Assert.Equal("26100", (string?)o["build"]);
    }

    [Theory]
    [InlineData("C:\\Users\\bob", "Kaspersky Internet Security", "10.0.26100 at 192.168.1.2")]
    [InlineData("7", "defender; extra", "26100\n7656119012345678901")]
    [InlineData("", "", "")]
    public async Task AnythingOutsideTheFixedValuesBecomesUnknown(string sac, string av, string build)
    {
        Control("join");
        await New(new FakeProbe(sac, av, build)).PollAsync(default);
        var o = Json(Assert.Single(Files()));
        Assert.Equal("unbekannt", (string?)o["sac"]);
        Assert.Equal("unbekannt", (string?)o["av"]);
        Assert.Equal("unbekannt", (string?)o["build"]);
        Assert.DoesNotContain("Kaspersky", o.ToJsonString());
    }

    [Fact]
    public async Task WithoutAProbeOrWithAMissingValueOrAFailingProbeEverythingIsUnknownWithoutACrash()
    {
        foreach (var probe in new IEnvProbe?[] { null, new FakeProbe(null, null, null), new FakeProbe(null, null, null, boom: true) })
        {
            Control("join");
            foreach (var f in Files()) File.Delete(f);
            _now += TimeSpan.FromHours(1);
            await New(probe).PollAsync(default);
            var o = Json(Assert.Single(Files()));
            Assert.Equal("unbekannt", (string?)o["sac"]);
            Assert.Equal("unbekannt", (string?)o["av"]);
        }
    }

    [Fact]
    public async Task AtMostOneEnvReportPerStartAndNoneForTheHostOrWhenReportsAreOff()
    {
        var probe = new FakeProbe("0", "keiner", "22631");
        Control("host");
        var host = New(probe);
        await host.PollAsync(default);
        Assert.Empty(Files());
        Assert.Equal(0, probe.Reads);

        Control("join");
        await host.PollAsync(default); // the control file named a joiner only now: still this start's one report
        for (var i = 0; i < 5; i++)
        {
            _now += TimeSpan.FromMinutes(3);
            await host.PollAsync(default);
        }
        Assert.Single(Files());
        Assert.Equal(1, probe.Reads);

        File.WriteAllText(Path.Combine(_mp, "mp_control.json"), "{\"mode\":\"join\",\"diag\":false}");
        foreach (var f in Files()) File.Delete(f);
        await New(probe).PollAsync(default);
        Assert.Empty(Files());
    }

    [Fact]
    public async Task TheJoinerQueuesTheEnvReportForTheHost()
    {
        Control("join");
        var r = New(new FakeProbe("1", "fremd", "26100"));
        await r.PollAsync(default);
        byte[]? sent = null;
        Assert.True(r.TrySendPending(p => { sent = p; return true; }));
        Assert.Contains("\"kind\":\"env\"", System.Text.Encoding.UTF8.GetString(sent!));
    }

    [Theory]
    [InlineData("", "keiner")]
    [InlineData("Windows Defender\t266240\n", "defender")]
    [InlineData("Windows Defender\t397568\nContoso AV\t266240\n", "fremd")]
    [InlineData("Contoso AV\t262144\nWindows Defender\t266240\n", "defender")]
    [InlineData("Contoso AV\t262144\n", "keiner")]
    [InlineData("Microsoft Defender Antivirus\t266240\r\n", "defender")]
    public void AntivirusIsClassifiedFromTheActiveProductsWithoutKeepingNames(string output, string expected)
        => Assert.Equal(expected, WindowsEnvProbe.ClassifyAv(output));
}
