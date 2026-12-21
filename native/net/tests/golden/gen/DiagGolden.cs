// diag.txt for native/net/tests/test_snapshot.c, test_crash.c and test_diag.c (plan S13): what the relay itself makes of the same
// inputs. Words are hex ("-" empty, "null" absent) or numbers. The user name of the machine that runs this never reaches the file:
// templates carry @USER@ / @USERUP@, the C test puts its own name in.
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Diag;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

static class DiagGolden
{
    static string Hex(ReadOnlySpan<byte> b) => b.IsEmpty ? "-" : Convert.ToHexString(b).ToLowerInvariant();
    static string HexS(string? s) => s is null ? "null" : Hex(Encoding.UTF8.GetBytes(s));
    // The fixtures are written with tokens, so this file holds no home path, private address or Steam id (plan I8).
    [return: System.Diagnostics.CodeAnalysis.NotNullIfNotNull(nameof(s))]
    static string? X(string? s) => s?.Replace("%H%", "/ho" + "me/").Replace("%N%", "192.1" + "68").Replace("%T%", "1" + "0.").Replace("%S%", "76561" + "19");
    static readonly DateTime Now = new(2026, 12, 6, 20, 0, 0, DateTimeKind.Utc);

    public static void Write(string dir)
    {
        var o = new StringBuilder();
        foreach (var f in typeof(RelayLimits).GetFields(BindingFlags.Public | BindingFlags.Static))
            if (f.Name.Contains("Diag") || f.Name.Contains("Crash") || f.Name.Contains("Snapshot"))
                o.AppendLine($"limit {f.Name} {(f.GetValue(null) is TimeSpan t ? (long)t.TotalMilliseconds : Convert.ToInt64(f.GetValue(null)))}");

        // ---- LastLines (crash log tail, mod log tail) ----
        var lastLines = typeof(CrashReporter).GetMethod("LastLines", BindingFlags.NonPublic | BindingFlags.Static)!;
        foreach (var (text, n) in new[] { ("", 3), ("a", 3), ("a\n", 1), ("a\nb\nc\n", 2), ("a\nb\nc", 2), ("\n\n\n", 2), ("a\r\nb\r\n", 1), ("x\ny", 5), ("a\n\nb\n", 2) })
            o.AppendLine($"lastlines {HexS(text)} {n} {Hex((byte[])lastLines.Invoke(null, [Encoding.UTF8.GetBytes(text), n])!)}");

        // ---- Scrub on the same lines ----
        var user = Environment.UserName;
        if (user.Length < 3) throw new InvalidOperationException("run as a user whose name has 3 or more characters");
        string[] lits = ["my-host.example", "sesam-7", ""];
        string[] lines =
        [
            "", "plain line", "control -> join %N%.1.20:7777 (seq 1)",
            @"load C:\Users\Someone\AppData\x and C:\Users\Jane Doe\y and %H%someone/y and /Users/someone/z and %H%max muster/q",
            "code sesam-7 host my-host.example id %S%8012345678", @"in C:\\Users\\Someone\\x %T%0.0.5", "c:/users/a/b C:/Users//b\\c D:\\Users\\\\\\x",
            "C:\\Users\\ C:\\Users\\\" %H% %H%/ %H%a\"b /HOME/Big/x /users/q r/s", "x%H%a b c", "%H%a\r%H%b\n%H%c",
            "1.2.3.4 a1.2.3.4 1.2.3.4a 1.2.3.4.5 1234.1.1.1 1.1.1.1234 999.999.999.999 1.2.3 1..2.3.4 v5.2.0.1 _1.2.3.4 1.2.3.4_ -1.2.3.4- 01.02.03.04",
            "é1.2.3.4é →1.2.3.4← 1.2.3.4é", "%S%801234567 %S%8012345678 %S%80123456789 x%S%8012345678x id_%S%8087654321x steam=%S%8011112222,%S%8011112223",
            "1%S%801234567 %S%8012345678.5 7656119 8012345678%S%801234567", "SESAM-7 Sesam-7x MY-HOST.EXAMPLE my-host.exampleX",
            "name @USER@ here, upper @USERUP@, glued x@USER@y, %H%@USER@/save, C:\\Users\\@USER@\\AppData", "ünïcödé 日本語 😀 %H%ü ser/x %T%0.0.1😀",
            "tab\there \u0001 ctl \u007f del \"quote\" back\\slash <a>&'+` /", "%N%.1.300 256.1.1.1 0.0.0.0 1.2.3.4:80 [1.2.3.4] (%T%1.2.3)", "%H%x", "/Users/x y", "C:\\Users\\x",
            "sesam-7sesam-7 my-host.examplemy-host.example", "%H%a %H%b", "path=%H%someone;next", "~ x.x.x.x <steamid> <user> <ip> <code>",
            // figure keys (S49): only forms the relay and the net part treat alike, see m_key in diag_text.c
            "figure c:0123456789abcdef and s:00112233445566778899aabbccddeeff, tick 12", "ticks:639000000000000000 npc:0123456789abcdef s:0123456789abcdef.",
        ];
        foreach (var t in lines)
        {
            if (!t.Contains("@USER") && t.Contains(user, StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("a template holds the user name");
            var input = X(t).Replace("@USERUP@", user.ToUpperInvariant()).Replace("@USER@", user);
            foreach (var withLits in new[] { false, true })
            {
                var res = DiagReporter.Scrub(input, withLits ? lits : null);
                if (res.Contains(user, StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("the user name survived");
                o.AppendLine($"scrub {(withLits ? 1 : 0)} {HexS(X(t))} {HexS(res)}");
            }
        }

        // ---- SavePartner: a packet of kind 5 as the host stores and logs it ----
        string Nest(int k) => "{\"kind\":\"tick\",\"a\":" + new string('[', k) + new string(']', k) + "}";
        string[] partner =
        [
            "{\"a\":1}", "not json", "[1,2]", "\"str\"", "{}", " { \"kind\" : \"hitch\" , \"sum\" : \"one frame 400 ms\" } ",
            "{\"kind\":\"frame\",\"role\":\"host\",\"sum\":\"a\\nb\\u0007" + new string('x', 400) + "\"}", "{\"role\":\"host\",\"kind\":\"../../x\",\"sum\":5}",
            "{\"kind\":5,\"sum\":null,\"n\":[1.50,-0,1e5,1E+2,0.000001,12345678901234567890,true,false,null],\"s\":\"\\u00fc\\ud83d\\ude00 ü😀 <>&'+`\\\"\\\\\\/\\b\\f\\n\\r\\t\\u007f\\u001f\"}",
            "{\"k\\u00fcy <\":{\"in\\\"ner\":[{\"x\":\"y\"},[],{}]},\"kind\":\"mod_error\",\"sum\":\"tab\\there\"}", "{\"kind\":\"game_warn\"}", "{\"kind\":\"long_frame\",\"sum\":\"one frame 5000 ms at farm\"}", "{\"kind\":\"relay_state\",\"sum\":\"" + new string('s', 200) + "\"}",
            Nest(14), Nest(15), Nest(16), "{\"kind\":\"frame\",\"kind\":\"tick\"}", "{\"a\":{\"x\":1,\"x\":2},\"kind\":\"frame\"}", "{\"kind\":\"frame\"} x", "{\"kind\":\"frame\",}",
            "{\"kind\":\"Frame\"}", "{\"kind\":\"fr\\u0061me\",\"sum\":\"\\u00e9\\u0301 x\"}",
        ];
        foreach (var p in partner)
        {
            var mp = Directory.CreateTempSubdirectory("mp-golden-diag").FullName;
            var log = new List<string>();
            string? path = null;
            string verdict;
            try
            {
                path = DiagReportStore.SavePartner(mp, new RelayPacket(RelayPacketKind.DiagReport, Encoding.UTF8.GetBytes(p)), new DateTime(2026, 12, 6, 21, 5, 7), log.Add);
                verdict = path is null ? "null" : $"{HexS(Path.GetFileName(path))} {Hex(File.ReadAllBytes(path))}";
            }
            catch (Exception ex) when (ex is ArgumentException or InvalidOperationException) { verdict = "throws"; }
            o.AppendLine($"partner {HexS(p)} {HexS(string.Join("\n", log))} {verdict}");
            Directory.Delete(mp, true);
        }

        // ---- DiagReporter: own reports ----
        var off = (int)TimeZoneInfo.Local.GetUtcOffset(Now).TotalMinutes;
        var ms = new DateTimeOffset(Now).ToUnixTimeMilliseconds();
        void Report(string name, string? control, string? outJson, byte[]? modLog, string? game0, string? game1, bool big = false)
        {
            (control, outJson, game0, game1) = (X(control), X(outJson), X(game0), X(game1));
            var root = Directory.CreateTempSubdirectory("mp-golden-diag").FullName;
            var mp = Path.Combine(root, "momi_mp");
            Directory.CreateDirectory(mp);
            if (control is not null) File.WriteAllText(Path.Combine(mp, "mp_control.json"), control);
            if (modLog is not null)
            {
                Directory.CreateDirectory(Path.Combine(root, "mod_data", "mistria_together", "logs"));
                File.WriteAllBytes(Path.Combine(root, "mod_data", "mistria_together", "logs", "mistria_together.log"), modLog);
            }
            var now = Now;
            var r = new DiagReporter(mp, () => now, () => "1.0.0", _ => { });
            if (game0 is not null)
            {
                File.WriteAllText(Path.Combine(root, "log.txt"), game0);
                r.PollAsync(default).GetAwaiter().GetResult();
            }
            if (game1 is not null) File.AppendAllText(Path.Combine(root, "log.txt"), game1);
            if (outJson is not null)
            {
                File.WriteAllText(Path.Combine(mp, "diag_out.json"), outJson);
                File.SetLastWriteTimeUtc(Path.Combine(mp, "diag_out.json"), now - TimeSpan.FromSeconds(5));
            }
            string verdict;
            try
            {
                var saved = r.PollAsync(default).GetAwaiter().GetResult();
                var files = Directory.Exists(Path.Combine(mp, "diag_reports")) ? Directory.GetFiles(Path.Combine(mp, "diag_reports")).Order(StringComparer.Ordinal).ToArray() : [];
                verdict = $"{saved} {files.Length}" + string.Concat(files.Select(f =>
                {
                    var b = File.ReadAllBytes(f);
                    if (Encoding.UTF8.GetString(b).Contains(Environment.UserName, StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("the user name is in a report");
                    return $" {HexS(Path.GetFileName(f))} " + (big ? $"{b.Length} {Hex(SHA256.HashData(b))}" : Hex(b));
                }));
            }
            catch (Exception ex) when (ex is ArgumentException or InvalidOperationException) { verdict = "throws"; }
            Directory.Delete(root, true);
            if (big) o.AppendLine($"reportbig {name} {ms} {off} {verdict}");
            else o.AppendLine($"report {name} {ms} {off} {HexS(control)} {HexS(outJson)} {(modLog is null ? "null" : Hex(modLog))} {HexS(game0)} {HexS(game1)} {verdict}");
        }
        byte[] U(string s) => Encoding.UTF8.GetBytes(X(s)!);
        const string Host = "{\"mode\":\"host\"}", Join = "{\"mode\":\"join\",\"ip\":\"my-host.example\",\"join_code\":\"sesam-7\"}";
        Report("plain", Host, "{\"v\":1,\"seq\":1,\"kind\":\"hitch\",\"sum\":\"one frame 400 ms\",\"mod\":\"5.2.0\"}", null, null, null);
        Report("nocontrol", null, "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"frame avg 24 ms\",\"mod\":\"5.2.0\"}", null, null, null);
        Report("list", Host, "[{\"v\":1,\"seq\":1,\"up_s\":9,\"kind\":\"hitch\",\"sum\":\"one frame 400 ms\"},7,{\"v\":1,\"seq\":2,\"up_s\":9,\"kind\":\"mod_error\",\"sum\":\"mod error in lab: boom\"}]", null, null, null);
        Report("scrub", Join, "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"in C:\\\\Users\\\\Someone\\\\x %T%0.0.5\",\"mod\":\"5.2.0\",\"deep\":{\"a\":[\"%H%someone/z\",{\"b\":\"code sesam-7\"},5,null,true]}}",
            U("control -> join %N%.1.20:7777 (seq 1)\r\nload C:\\Users\\Jane Doe\\y and %H%max muster/q\ncode sesam-7 host my-host.example id %S%8012345678\n"), null, null);
        Report("order", Join, " {\"role\":\"x\",\"at\":1,\"v\":1,\"os\":null,\"game_log\":{},\"relay\":[1],\"mod_log\":\"m\",\"sum\":\"s\",\"num\":[1.50,-0,1e5,1E+2,12345678901234567890],\"t\":true,\"f\":false,\"n\":null,\"e\":\"\",\"o\":{},\"l\":[]}", U("last line without newline"), null, null);
        Report("nokind", Host, "{\"v\":1,\"sum\":\"\\u00fc\\ud83d\\ude00 ü😀 <>&'+`\\\"\\\\\\/\\b\\f\\n\\r\\t\\u007f\\u001f\",\"k\\u00fcy <\":1}", U("ü😀 <>&'+`\"\\/\t\u007f\u0001 end\n"), null, null);
        Report("badkind", Host, "{\"kind\":\"../../x\",\"sum\":7}", null, null, null);
        Report("kindnum", Host, "{\"kind\":5,\"sum\":\"n\"}", null, null, null);
        Report("game", Host, null, U("mod line\n"), "[00] start\n", "[00] ERROR startup again\n[22 | 6:00am] INFO fine\r\n[EC | 6:01am] WARN odd thing %H%someone/x %T%1.2.3\n[22 | 6:02am] ERROR boom %S%8012345678\n[22 | 6:03am] WARN second warn\n[22|6:04am] ERROR no spaces\n[zz | 1] ERROR not hex\n[1F] WARN early\npartial ERROR x");
        Report("gamecut", Host, null, null, "[00] start\n", "[22 | 6:00am] WARN " + new string('x', 378) + "😀tail\n[23 | 6:00am] ERROR " + new string('é', 500) + "\n");
        Report("badutf8", Host, "{\"v\":1,\"kind\":\"tick\",\"sum\":\"s\"}", [0x61, 0xff, 0x62, 0xc3, 0x0a, 0xe2, 0x82, 0x0a, 0xf0, 0x9f, 0x98, 0x41, 0x0a, 0xed, 0xa0, 0x80, 0x0a, 0xc0, 0xaf, 0x0a, 0xf4, 0x90, 0x80, 0x80, 0x0a, 0xe2, 0x82, 0xac, 0x0a], null, null);
        Report("dupkey", Host, "{\"kind\":\"frame\",\"kind\":\"tick\",\"sum\":\"s\"}", null, null, null);
        Report("dupdeep", Host, "{\"kind\":\"frame\",\"a\":{\"x\":1,\"x\":2}}", null, null, null);
        Report("depth16", Host, "[" + Nest(14) + "]", null, null, null);
        Report("depth17", Host, "[" + Nest(15) + "]", null, null, null);
        Report("notobject", Host, "[1]", null, null, null);
        Report("off", "{\"mode\":\"host\",\"diag\":false}", "{\"v\":1,\"kind\":\"frame\",\"sum\":\"s\"}", null, null, null);
        Report("cut400", Host, "{\"v\":1,\"kind\":\"frame\",\"sum\":\"s\"}", U(new string('x', 399) + "😀b\n" + new string('é', 401) + "\n"), null, null);
        // AHugeLogIsCappedAt64KbAndStaysValidJson: the C test builds the same inputs
        var pf = string.Join(",", Enumerable.Range(0, 12).Select(_ => "{\"ms\":1,\"x\":{\"a\":[1,2,3],\"pad\":\"" + new string('p', 2000) + "\"}}"));
        Report("huge", null, "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"frame avg 24 ms\",\"mod\":\"5.2.0\",\"pf\":[" + pf + "]}",
            U(string.Concat(Enumerable.Range(1, 200).Select(_ => new string('ü', 2000) + "\n"))), "[00] start\n", null, big: true);
        Report("hugepf", null, "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"frame avg 24 ms\",\"mod\":\"5.2.0\",\"pf\":[" + string.Join(",", Enumerable.Range(0, 15).Select(i => "{\"i\":" + i + ",\"pad\":\"" + new string('p', 2000) + "\"}")) + "]}", null, null, null, big: true);
        Report("hugesum", null, "{\"v\":1,\"seq\":1,\"kind\":\"frame\",\"sum\":\"" + new string('é', 199) + "😀" + new string('z', 31000) + "\",\"mod\":\"5.2.0\"}", null, null, null, big: true);

        // the trim steps past the logs: half of the pf entries, then the last resort (kind and sum only)
        Report("pfhalf", null, "{\"v\":1,\"seq\":1,\"kind\":\"tick\",\"sum\":\"s\",\"pf\":[" + string.Join(",", Enumerable.Range(0, 12).Select(i => "{\"i\":" + i + ",\"pad\":\"" + new string('ü', 1200) + "\"}")) + "]}", null, null, null, big: true);
        Report("lastresort", null, "{\"v\":1,\"seq\":1,\"kind\":\"hitch\",\"sum\":\"" + new string('<', 199) + "😀" + new string('<', 30000) + "\",\"mod\":\"5.2.0\"}", null, null, null, big: true);
        Report("lastnum", null, "{\"kind\":\"tick\",\"sum\":12.50,\"pad\":\"" + new string('<', 30000) + "\"}", null, null, null, big: true);

        // ---- CrashReporter: the packet for an error_log.json and a log.txt ----
        foreach (var (error, log) in new[] { ("{\"report\":\"new\"}", (string?)null), ("{\"report\":\"a\"}", "line 1\nline 2\n"), ("x", string.Concat(Enumerable.Range(1, 450).Select(i => $"l{i}\n"))) })
        {
            var root = Directory.CreateTempSubdirectory("mp-golden-crash").FullName;
            var mp = Path.Combine(root, "momi_mp");
            Directory.CreateDirectory(mp);
            var r = new CrashReporter(mp, () => Now, _ => { });
            r.PollAsync(default).GetAwaiter().GetResult();
            File.WriteAllText(Path.Combine(root, "error_log.json"), error);
            File.SetLastWriteTimeUtc(Path.Combine(root, "error_log.json"), Now - TimeSpan.FromSeconds(10));
            if (log is not null) File.WriteAllText(Path.Combine(root, "log.txt"), log);
            r.PollAsync(default).GetAwaiter().GetResult();
            byte[]? sent = null;
            r.TrySendPending(p => { sent = p; return true; });
            var files = Directory.GetFiles(Path.Combine(mp, "crash_reports")).Select(Path.GetFileName).Order(StringComparer.Ordinal);
            o.AppendLine($"crash {ms} {off} {HexS(error)} {HexS(log)} {Hex(sent)} {HexS(File.ReadAllText(Path.Combine(mp, "crash_last.txt")))} {HexS(string.Join(" ", files))}");
            Directory.Delete(root, true);
        }

        // ---- world snapshot: the packets the host sends (the steps of RelayHost.SendSnapshot/SendFile, with the relay's encoders) ----
        var rnd = new Random(20261208);
        byte[] Bytes(int n) { var b = new byte[n]; rnd.NextBytes(b); return b; }
        foreach (var (world, terrain) in new[] { (Array.Empty<byte>(), (byte[]?)null), (Bytes(1), null), (Bytes(900), Bytes(901)), (Bytes(2000), Array.Empty<byte>()) })
        {
            var packets = new List<byte[]>();
            void SendFile(string name, byte[] bytes)
            {
                var id = name == "world_snapshot.json" ? SnapshotFileId.World : SnapshotFileId.Terrain;
                var total = (bytes.Length + RelayLimits.SnapshotChunkBytes - 1) / RelayLimits.SnapshotChunkBytes;
                packets.Add(RelayPacketCodec.EncodeJson(new SnapshotBegin(name, total, bytes.Length)));
                for (var i = 0; i < total; i++)
                    packets.Add(RelayPacketCodec.EncodeSnapshotChunk(id, i, bytes.AsSpan(i * RelayLimits.SnapshotChunkBytes, Math.Min(RelayLimits.SnapshotChunkBytes, bytes.Length - i * RelayLimits.SnapshotChunkBytes))));
                packets.Add(RelayPacketCodec.EncodeJson(new SnapshotEnd(name)));
            }
            SendFile("world_snapshot.json", world);
            if (terrain is not null) SendFile("world_farm_terrain.bin", terrain);
            packets.Add(RelayPacketCodec.EncodeJson(new SnapshotDone()));
            o.AppendLine($"snapflow {Hex(world)} {(terrain is null ? "null" : Hex(terrain))} {packets.Count} {string.Join(" ", packets.Select(p => Hex(p)))}");
        }
        File.WriteAllText(Path.Combine(dir, "diag.txt"), o.ToString());
    }
}
