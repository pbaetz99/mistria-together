using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Figure;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

// Packet kind 6 (S49 part 2a, docs/PLAN-HOSTSAVE.md section 5): one figure section of the joiner for the host.
public sealed class FigurePartTests : IDisposable
{
    readonly string _mp = Path.Combine(Path.GetTempPath(), "MistriaTogether.Relay.Tests", Guid.NewGuid().ToString("N"), "momi_mp");
    DateTime _now = new(2026, 12, 8, 20, 0, 0, DateTimeKind.Utc);
    readonly List<string> _log = [];
    const string Key = "c:0123456789abcdef";

    public FigurePartTests() => Directory.CreateDirectory(_mp);

    public void Dispose()
    {
        try { Directory.Delete(Path.GetDirectoryName(_mp)!, true); } catch { }
    }

    string In => Path.Combine(_mp, "fh_in.json");
    string Out => Path.Combine(_mp, "fh_out.json");
    FigureInbox Inbox() => new(_mp, _log.Add);
    FigureOutbox Outbox() => new(_mp, () => _now, _log.Add);
    static RelayPacket Part(string json) => new(RelayPacketKind.FigurePart, Encoding.UTF8.GetBytes(json));
    static string Sec(int rev) => $"{{\"v\":1,\"ep\":\"cafe0001\",\"s\":\"inv\",\"rev\":{rev},\"d\":{{}}}}";

    [Fact]
    public void RoundTripKeepsTheJson()
    {
        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeFigurePart("{\"s\":\"inv\"}"u8), out var p));
        Assert.Equal(RelayPacketKind.FigurePart, p.Kind);
        Assert.Equal("{\"s\":\"inv\"}", Encoding.UTF8.GetString(p.Data));
    }

    [Fact]
    public void EmptyAndOver256KiBAreRefused()
    {
        Assert.Equal(256 * 1024, RelayLimits.MaxFigurePartBytes);
        Assert.False(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeFigurePart([]), out _));
        Assert.True(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeFigurePart(new byte[RelayLimits.MaxFigurePartBytes]), out _));
        Assert.False(RelayPacketCodec.TryDecode(RelayPacketCodec.EncodeFigurePart(new byte[RelayLimits.MaxFigurePartBytes + 1]), out _));
    }

    [Fact]
    public void AnOlderPeerRefusesTheKindItDoesNotKnow()
    {
        // What a relay from before kind 6 does with it is what this one does with kind 7: the packet does not decode and is dropped.
        Assert.False(Enum.IsDefined((RelayPacketKind)7));
        Assert.False(RelayPacketCodec.TryDecode([7, (byte)'{', (byte)'}'], out _));
    }

    [Fact]
    public void AcceptedPartsReachTheFileInOrderWithThePeerKey()
    {
        var inbox = Inbox();
        Assert.True(inbox.Accept(Part(Sec(1)), Key, _now, "x"));
        Assert.True(inbox.Accept(Part(Sec(2)), Key, _now, "x"));
        var file = JsonNode.Parse(File.ReadAllText(In))!.AsObject();
        Assert.Equal(Key, file["key"]!.GetValue<string>());
        Assert.Equal(1, file["parts"]!.AsArray()[0]!["rev"]!.GetValue<int>()); // the first one went out at once
        Assert.Single(file["parts"]!.AsArray());

        // The game has not taken the file yet: the next part waits, nothing is overwritten.
        inbox.Flush();
        Assert.Single(JsonNode.Parse(File.ReadAllText(In))!["parts"]!.AsArray());
        File.Delete(In); // taken
        inbox.Flush();
        Assert.Equal(2, JsonNode.Parse(File.ReadAllText(In))!["parts"]!.AsArray()[0]!["rev"]!.GetValue<int>());
    }

    [Fact]
    public void MoreThanFourASecondIsDropped()
    {
        var inbox = Inbox();
        var taken = 0;
        for (var i = 0; i < 100; i++)
            if (inbox.Accept(Part(Sec(i + 1)), Key, _now, "x"))
                taken++;
        Assert.Equal(RelayLimits.FigureBurst, taken); // the burst a leave or a night may send
        _now += TimeSpan.FromSeconds(1);
        taken = 0;
        for (var i = 0; i < 100; i++)
            if (inbox.Accept(Part(Sec(i + 200)), Key, _now, "x"))
                taken++;
        Assert.Equal(4, taken);
        Assert.Single(_log, l => l.Contains("too many"));
        Assert.DoesNotContain(_log, l => l.Contains("0123456789abcdef"));
    }

    [Fact]
    public void WithoutABoundPlayerOrWithBrokenJsonNothingIsTaken()
    {
        var inbox = Inbox();
        Assert.False(inbox.Accept(Part(Sec(1)), null, _now, "x"));                       // no player bound: no key to file it under
        Assert.False(inbox.Accept(Part("{\"s\":"), Key, _now, "x"));                     // not JSON
        Assert.False(inbox.Accept(Part("[1,2]"), Key, _now, "x"));                       // not an object
        Assert.False(inbox.Accept(Part("{\"d\":" + new string('[', 17) + new string(']', 17) + "}"), Key, _now, "x")); // deeper than 16
        Assert.False(inbox.Accept(new RelayPacket(RelayPacketKind.DiagReport, "{}"u8.ToArray()), Key, _now, "x"));
        Assert.False(File.Exists(In));
    }

    [Fact]
    public void AFileNobodyTakesDoesNotGrowWithoutLimit()
    {
        var inbox = Inbox();
        var taken = 0;
        for (var i = 0; i < 200; i++)
        {
            _now += TimeSpan.FromSeconds(1);
            if (inbox.Accept(Part(Sec(i + 1)), Key, _now, "x"))
                taken++;
        }
        Assert.Equal(1 + RelayLimits.MaxFigureQueued, taken); // one in the file, the rest held
    }

    [Fact]
    public void TheJoinerTakesTheListAndSendsOnePartEvery250Ms()
    {
        File.WriteAllText(Out, $"[{Sec(1)},{Sec(2)},{Sec(3)}]");
        var outbox = Outbox();
        var sent = new List<byte[]>();
        Assert.True(outbox.Pump(p => { sent.Add(p); return true; }));
        Assert.False(File.Exists(Out)); // taken: the game writes the next list
        Assert.False(outbox.Pump(p => { sent.Add(p); return true; }));
        _now += TimeSpan.FromMilliseconds(250);
        Assert.True(outbox.Pump(p => { sent.Add(p); return true; }));
        File.WriteAllText(Out, $"[{Sec(4)}]");
        _now += TimeSpan.FromMilliseconds(250);
        Assert.True(outbox.Pump(p => { sent.Add(p); return true; }));
        Assert.True(File.Exists(Out)); // the third part was still held: the next list waits
        _now += TimeSpan.FromMilliseconds(250);
        Assert.True(outbox.Pump(p => { sent.Add(p); return true; }));
        Assert.False(File.Exists(Out)); // the list before went out whole, so the next one is taken
        Assert.Equal(4, sent.Count);
        Assert.True(RelayPacketCodec.TryDecode(sent[1], out var second));
        Assert.Equal(RelayPacketKind.FigurePart, second.Kind);
        Assert.Equal(2, JsonNode.Parse(second.Data)!["rev"]!.GetValue<int>());
    }

    [Fact]
    public void ASendThatFailsKeepsThePartAndALeaveSendsTheRestAtOnce()
    {
        File.WriteAllText(Out, $"[{Sec(1)},{Sec(2)},{Sec(3)}]");
        var outbox = Outbox();
        Assert.False(outbox.Pump(_ => false));
        var sent = new List<byte[]>();
        Assert.Equal(3, outbox.Drain(p => { sent.Add(p); return true; }));
        Assert.Equal(3, sent.Count);
    }

    [Fact]
    public void WhatIsNoListOrTooBigNeverGoesOut()
    {
        var outbox = Outbox();
        File.WriteAllText(Out, "{\"s\":\"inv\"}");
        Assert.False(outbox.Pump(_ => true));
        Assert.False(File.Exists(Out)); // not a list: gone, so the game's next list is not stuck behind it
        File.WriteAllText(Out, "[{\"s\":\"big\",\"d\":\"" + new string('x', RelayLimits.MaxFigurePartBytes) + "\"}," + Sec(7) + ",5]");
        var sent = new List<byte[]>();
        Assert.True(outbox.Pump(p => { sent.Add(p); return true; }));
        Assert.Single(sent);
        Assert.Contains("\"rev\":7", Encoding.UTF8.GetString(sent[0]));
        Assert.False(outbox.Pump(_ => true));
    }

    [Fact]
    public void TheKeyIsTheInstallationIdOrAnHmacOfTheSteamIdNeverTheIdItself()
    {
        Assert.Equal("c:0123456789abcdef", FigureKey.Of(null, "0123456789abcdef", null));
        Assert.Null(FigureKey.Of(null, "host-player", null));       // not an installation id
        Assert.Null(FigureKey.Of(null, "0123456789ABCDEF", null));
        Assert.Null(FigureKey.Of(null, null, null));
        var steamId = ulong.Parse("7656119" + "8000000042"); // built at run time: no id literal in the repo
        const string salt = "000102030405060708090a0b0c0d0e0f";
        var expected = "s:" + Convert.ToHexString(HMACSHA256.HashData(Convert.FromHexString(salt), Encoding.UTF8.GetBytes("steam:" + steamId)))[..32].ToLowerInvariant();
        var key = FigureKey.Of(steamId, "0123456789abcdef", salt);
        Assert.Equal(expected, key);
        Assert.DoesNotContain("7656119", key);
        // Over Steam the stated id is never the key: without a salt there is none, and her parts are dropped.
        Assert.Null(FigureKey.Of(steamId, "0123456789abcdef", null));
        Assert.Null(FigureKey.Of(steamId, "0123456789abcdef", "nothex"));
    }

    [Fact]
    public async Task TheStatusCarriesThePeerKeyWhileAPartnerIsBound()
    {
        var reporter = new StatusReporter(_mp);
        reporter.Set("listening", "host", 1);
        await reporter.WriteOnceAsync(default);
        Assert.Null(JsonNode.Parse(File.ReadAllText(Path.Combine(_mp, "mp_status.json")))!["peer_key"]);
        reporter.PeerKey = Key;
        await reporter.WriteOnceAsync(default);
        Assert.Equal(Key, JsonNode.Parse(File.ReadAllText(Path.Combine(_mp, "mp_status.json")))!["peer_key"]!.GetValue<string>());
    }

    [Fact]
    public void ADiagReportNeverCarriesAFigureKey()
    {
        var text = Diag.DiagReporter.Scrub("figure c:0123456789abcdef and s:00112233445566778899aabbccddeeff, tick 12", null);
        Assert.Equal("figure <key> and <key>, tick 12", text);
    }
}
