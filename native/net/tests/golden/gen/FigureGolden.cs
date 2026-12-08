// figure.txt for native/net/tests/test_figure.c (plan S13, docs/PLAN-HOSTSAVE.md sections 3 and 5): packet kind 6 and the figure
// key as the relay itself makes them (RelayPacketCodec, FigureInbox, FigureKey). Words are hex ("-" empty, "null" absent), numbers
// or, for a key, its text. The Steam ids are stand-ins outside the range real accounts have (plan I8).
using System.Security.Cryptography;
using System.Text;
using MistriaTogether.Relay.Figure;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

static class FigureGolden
{
    static string Hex(ReadOnlySpan<byte> b) => b.IsEmpty ? "-" : Convert.ToHexString(b).ToLowerInvariant();
    static string HexS(string? s) => s is null ? "null" : Hex(Encoding.UTF8.GetBytes(s));
    static readonly DateTime T0 = new(2026, 12, 8, 20, 0, 0, DateTimeKind.Utc);
    const string Bound = "c:0123456789abcdef";
    static string Sec(int rev) => $"{{\"v\":1,\"ep\":\"cafe0001\",\"s\":\"inv\",\"rev\":{rev},\"cal\":0,\"f\":\"\",\"d\":{{}}}}";
    static RelayPacket Part(string json) => new(RelayPacketKind.FigurePart, Encoding.UTF8.GetBytes(json));

    public static void Write(string dir)
    {
        var tmp = Directory.CreateTempSubdirectory("figure-golden-").FullName;
        try { File.WriteAllText(Path.Combine(dir, "figure.txt"), Build(tmp)); }
        finally { Directory.Delete(tmp, true); }
    }

    // The game takes every file at once, so the verdict is never "the game does not take them" (that queue is not the net part's).
    static bool Take(FigureInbox inbox, string tmp, RelayPacket packet, string? key, DateTime now)
    {
        var ok = inbox.Accept(packet, key, now, "x");
        File.Delete(Path.Combine(tmp, FigureInbox.FileName));
        return ok;
    }

    static string Build(string tmp)
    {
        var o = new StringBuilder();
        FigureInbox Inbox() => new(tmp, _ => { });
        o.AppendLine($"const kind_FigurePart {(byte)RelayPacketKind.FigurePart}");
        o.AppendLine($"const MaxFigurePartBytes {RelayLimits.MaxFigurePartBytes}");
        o.AppendLine($"const FigurePartsPerSecond {RelayLimits.FigurePartsPerSecond}");
        o.AppendLine($"const FigureBurst {RelayLimits.FigureBurst}");
        o.AppendLine($"const MaxFigureQueued {RelayLimits.MaxFigureQueued}");
        o.AppendLine($"const FigureSendMinInterval {(long)RelayLimits.FigureSendMinInterval.TotalMilliseconds}");

        // ---- the packet: encoder bytes, decoder verdicts ----
        foreach (var json in new[] { Sec(1), "{}", "{\"s\":\"id\",\"d\":{\"name\":\"é中\"}}" })
            o.AppendLine($"enc {HexS(json)} {Hex(RelayPacketCodec.EncodeFigurePart(Encoding.UTF8.GetBytes(json)))}");
        foreach (var p in new byte[][] { [6], [6, 0x7b, 0x7d], [6, 0], [7, 0x7b, 0x7d], [6, 0x5b, 0x5d] })
            o.AppendLine($"dec {Hex(p)} {(RelayPacketCodec.TryDecode(p, out _) ? 1 : 0)}");
        // sizes at the limit: the C side rebuilds {"d":"xx..x"} of that length; the hash pins the packet bytes
        foreach (var len in new[] { 8, RelayLimits.MaxFigurePartBytes - 1, RelayLimits.MaxFigurePartBytes, RelayLimits.MaxFigurePartBytes + 1 })
        {
            var json = Encoding.UTF8.GetBytes("{\"d\":\"" + new string('x', len - 8) + "\"}");
            var packet = RelayPacketCodec.EncodeFigurePart(json);
            var dec = RelayPacketCodec.TryDecode(packet, out _);
            var acc = Take(Inbox(), tmp, new RelayPacket(RelayPacketKind.FigurePart, json), Bound, T0);
            o.AppendLine($"size {len} {Hex(SHA256.HashData(packet))} {(dec ? 1 : 0)} {(acc ? 1 : 0)}");
        }

        // ---- what the host takes: one JSON object, at most 16 deep ----
        string Lists(int n) => "{\"d\":" + new string('[', n) + new string(']', n) + "}";
        string Objects(int n) => string.Concat(Enumerable.Repeat("{\"a\":", n - 1)) + "{}" + new string('}', n - 1);
        foreach (var json in new[]
                 {
                     Sec(1), "{}", " \t\r\n{\"a\":1}\n ", "{\"s\":", "[1,2]", "[]", "\"inv\"", "5", "null", "true", "", " ", "{\"a\":1}x", "{\"a\":1}{}",
                     "{\"a\":1,}", "{'a':1}", "/*c*/{}", "{\"a\":01}", "{\"a\":1,\"a\":2}", "{\"a\":\"\\u00e9\\ud83d\\ude00\"}", "{\"a\":\"\t\"}",
                     Lists(14), Lists(15), Lists(16), Lists(17), Objects(15), Objects(16), Objects(17), Objects(18),
                     "{\"d\":\"" + new string('[', 40) + "\"}", "{\"" + new string('{', 40) + "\":1}",
                 })
            o.AppendLine($"accept {HexS(json)} {(Take(Inbox(), tmp, Part(json), Bound, T0) ? 1 : 0)}");
        o.AppendLine($"unbound {HexS(Sec(1))} {(Take(Inbox(), tmp, Part(Sec(1)), null, T0) ? 1 : 0)}");
        o.AppendLine($"otherkind {HexS("{}")} {(Take(Inbox(), tmp, new RelayPacket(RelayPacketKind.DiagReport, "{}"u8.ToArray()), Bound, T0) ? 1 : 0)}");

        // ---- the rate: one inbox, <ms since the start> <what> <how many in a row> <how many it took> ----
        var one = Inbox();
        foreach (var (ms, what, count) in new[]
                 {
                     (0, "unbound", 3), (0, "other", 3), (0, "part", 100), (0, "part", 1), (1000, "part", 100), (1250, "part", 3), (1375, "part", 1),
                     (1500, "part", 1), (2000, "bad", 1), (2000, "part", 3), (10000, "unbound", 5), (10000, "part", 100), (9000, "part", 1),
                     (9250, "part", 5), (9125, "part", 1), (9375, "part", 1), (3600000, "bad", 16), (3600000, "part", 1), (3600250, "part", 2),
                 })
        {
            var taken = 0;
            for (var i = 0; i < count; i++)
            {
                var packet = what == "other" ? new RelayPacket(RelayPacketKind.DiagReport, "{}"u8.ToArray()) : Part(what == "bad" ? "{\"s\":" : Sec(i + 1));
                if (Take(one, tmp, packet, what == "unbound" ? null : Bound, T0 + TimeSpan.FromMilliseconds(ms)))
                    taken++;
            }
            o.AppendLine($"rate {ms} {what} {count} {taken}");
        }

        // ---- the key: <Steam id or -> <player id> <salt> <key or null> ----
        const string salt = "000102030405060708090a0b0c0d0e0f", id = "0123456789abcdef";
        foreach (var (steam, player, s) in new (ulong?, string?, string?)[]
                 {
                     (42, id, salt), (42, null, salt), (0, null, salt), (ulong.MaxValue, null, "AABBCCDDEEFF00112233445566778899"),
                     (1000000000000000007, null, "aAbBcCdDeEfF00112233445566778899"), (42, null, "ffffffffffffffffffffffffffffffff"),
                     (42, id, null), (42, id, ""), (42, id, "nothex"), (42, id, salt[..31]), (42, id, salt + "0"), (42, id, salt[..31] + "g"),
                     (42, id, " " + salt[..31]), (42, id, salt[..30] + "é"),
                     (null, id, null), (null, id, salt), (null, "fedcba9876543210", null), (null, "0123456789ABCDEF", null), (null, "host-player", null),
                     (null, null, null), (null, "", null), (null, id[..15], null), (null, id + "0", null), (null, id[..15] + "g", null), (null, id[..14] + "é", null),
                 })
            o.AppendLine($"key {(steam is { } v ? v.ToString() : "-")} {HexS(player)} {HexS(s)} {FigureKey.Of(steam, player, s) ?? "null"}");
        return o.ToString();
    }
}
