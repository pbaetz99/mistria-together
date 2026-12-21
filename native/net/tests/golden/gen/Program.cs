// Golden files for native/net/tests/test_codec.c (and diag.txt for test_snapshot.c, test_crash.c, test_diag.c: see DiagGolden.cs) and test_bundle_golden.c (bundle.txt: .mmpu bundles packed by the C# packer), made by the C# relay itself: packet codec (RelayPacketCodec), relay
// messages (RelayMessageParser, control message JSON) and mp_control.json (RelayControl). Every value is hex or a number, so
// the C side reads lines with sscanf. "-" is an empty byte string. Run from this folder: dotnet run -c Release
using System.Reflection;
using System.Text;
using System.Text.Json;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Update;

var dir = args.Length > 0 ? args[0] : Path.Combine(AppContext.BaseDirectory, "../../../..");
static string Hex(ReadOnlySpan<byte> b) => b.IsEmpty ? "-" : Convert.ToHexString(b).ToLowerInvariant();
static string HexS(string? s) => s is null ? "null" : Hex(Encoding.UTF8.GetBytes(s));
static byte FileId(string? name) => name switch { "world_snapshot.json" => 1, "world_farm_terrain.bin" => 2, _ => 0 };

// ---- codec.txt: constants, encoders, decoder verdicts ----
var codec = new StringBuilder();
foreach (var k in Enum.GetValues<RelayPacketKind>()) codec.AppendLine($"const kind_{k} {(byte)k}");
foreach (var k in Enum.GetValues<SnapshotFileId>()) codec.AppendLine($"const file_{k} {(byte)k}");
foreach (var k in Enum.GetValues<RejectReason>()) codec.AppendLine($"const reject_{k} {(byte)k}");
var wire = typeof(RelayPacketCodec).Assembly.GetType("MistriaTogether.Relay.Steam.SteamWire")!;
foreach (var f in wire.GetFields(BindingFlags.Public | BindingFlags.Static).Where(f => f.IsLiteral && f.FieldType == typeof(byte)))
    codec.AppendLine($"const steam_{f.Name} {f.GetRawConstantValue()}");

var rnd = new Random(20261206);
byte[] Bytes(int n) { var b = new byte[n]; rnd.NextBytes(b); return b; }
const string Id = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

foreach (var json in new[] { "{\"value\":42}", "{\"players\": [{\"player_id\":\"j\", \"t\":1}]}", "{\"x\":\"\u00e9\"}" })
    codec.AppendLine($"enc_json {HexS(json)} {Hex(RelayPacketCodec.EncodeJson(new RelayStateUpdate(json)))}");
foreach (var (fid, seq, n) in new[] { (SnapshotFileId.Terrain, 17, 4), (SnapshotFileId.World, 0, 1), (SnapshotFileId.World, int.MaxValue, 900), (SnapshotFileId.Terrain, 3, 1024) })
{
    var data = Bytes(n);
    codec.AppendLine($"enc_snap {(byte)fid} {seq} {Hex(data)} {Hex(RelayPacketCodec.EncodeSnapshotChunk(fid, seq, data))}");
}
foreach (var (e, l) in new[] { (1, 0), (12, 11), (300, 2000) })
{
    var err = Bytes(e); var log = Bytes(l);
    codec.AppendLine($"enc_crash {Hex(err)} {Hex(log)} {Hex(RelayPacketCodec.EncodeCrashReport(err, log))}");
}
foreach (var json in new[] { "{\"a\":1}", "{\"kind\":\"frame\",\"sum\":\"\u00e9\"}" })
    codec.AppendLine($"enc_diag {HexS(json)} {Hex(RelayPacketCodec.EncodeDiagReport(Encoding.UTF8.GetBytes(json)))}");
foreach (var (id, idx, n) in new[] { (Id, 0, 900), ("ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100", 7, 1), (Id, int.MaxValue, 33) })
{
    var data = Bytes(n);
    codec.AppendLine($"enc_upd {id} {idx} {Hex(data)} {Hex(RelayPacketCodec.EncodeUpdateChunk(id, idx, data))}");
}

// decoder: hand-made edge cases from RelayPacketCodecTests plus seeded random packets around the headers
List<byte[]> packets =
[
    [],[0], [1], [4], [5], [255], [2], [2, 1], [2, 1, 0, 0, 0, 0], [2, 9, 0, 0, 0, 1, 4], [2, 1, 255, 255, 255, 255, 4],
    [2, 2, 17, 0, 0, 0, 7, 8], [3], [3, 1, 0, 0, 0], [3, 0, 0, 0, 0, 9], [3, 255, 255, 255, 255, 9], [3, 5, 0, 0, 0, 9],
    [3, 1, 0, 0, 0, 9], [3, 1, 0, 0, 0, 9, 10], [4, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 0], [4, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 0, 1],
    [4, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 128, 1], [1, 0x7b, 0x7d], [16], [0x12, 1],
];
byte[] kinds = [0, 1, 2, 2, 3, 3, 4, 4, 5, 16, 255];
for (var i = 0; i < 3000; i++)
{
    var p = Bytes(rnd.Next(0, 24));
    if (p.Length > 0) p[0] = kinds[rnd.Next(kinds.Length)];
    if (p.Length > 1 && p[0] == 2 && rnd.Next(3) > 0) p[1] = (byte)rnd.Next(0, 4);
    if (p.Length > 5 && p[0] == 3 && rnd.Next(3) > 0) { p[1] = (byte)rnd.Next(0, p.Length); p[2] = p[3] = 0; p[4] = (byte)(rnd.Next(2) * 255); }
    if (p.Length > 12 && p[0] == 4 && rnd.Next(2) > 0) p[12] = (byte)rnd.Next(0, 256);
    if (p.Length > 5 && p[0] == 2 && rnd.Next(2) > 0) p[5] = (byte)rnd.Next(0, 256);
    packets.Add(p);
}
// sizes at the limits (cheap to write as a length plus a filler byte, the C side rebuilds them)
foreach (var p in packets)
{
    var ok = RelayPacketCodec.TryDecode(p, out var pkt);
    string typed = "-";
    if (ok && pkt.Kind == RelayPacketKind.SnapshotChunk)
        typed = RelayPacketCodec.TryDecodeSnapshotChunk(pkt, out var c) ? $"snap {(byte)c.FileId} {c.Sequence} {c.Data.Length}" : "snap_bad";
    else if (ok && pkt.Kind == RelayPacketKind.CrashReport)
        typed = RelayPacketCodec.TryDecodeCrashReport(pkt, out var c) ? $"crash {c.Error.Length} {c.Log.Length}" : "crash_bad";
    else if (ok && pkt.Kind == RelayPacketKind.UpdateChunk)
        typed = RelayPacketCodec.TryDecodeUpdateChunk(pkt, out var c) ? $"upd {Hex(c.IdPrefix)} {c.Index} {c.Data.Length}" : "upd_bad";
    else if (ok) typed = $"json {pkt.Data.Length}";
    codec.AppendLine($"dec {Hex(p)} {(ok ? 1 : 0)} {typed}");
}
File.WriteAllText(Path.Combine(dir, "codec.txt"), codec.ToString());

// ---- msg.txt: RelayMessageParser.Parse verdicts and the JSON the relay sends for each control message ----
var msg = new StringBuilder();
string Describe(IRelayMessage? m) => m switch
{
    null => "none",
    SnapshotRequest => "snap_req",
    SnapshotDone => "snap_done",
    SnapshotBegin b => $"snap_begin {FileId(b.Name)} {b.Chunks} {b.Bytes}",
    SnapshotEnd e => $"snap_end {FileId(e.Name)}",
    UpdateOffer o => $"upd_offer {o.Id} {o.Seq} {HexS(o.Version)} {o.Size} {o.Chunks}",
    UpdateGet g => $"upd_get {g.Id} {g.From} {g.Count}",
    UpdateGone g => $"upd_gone {g.Id}",
    PlayerState s => $"state {HexS(s.PlayerId)}",
    RelayStateUpdate => "players",
    _ => throw new InvalidOperationException(m.GetType().Name),
};
var cases = new List<string>
{
    "{\"mp_msg\":\"snap_req\"}", "{\"mp_msg\":\"snap_done\"}", "{\"player_id\":\"p1\"}", "{\"players\":[]}", "{}", "not json",
    "{\"mp_msg\":\"unknown\"}", "{\"player_id\":\"p1\",\"x\":12}", "{\"x\":12}", "{\"player_id\":\" \"}", "{\"player_id\":\"\\u00a0\\u3000\\t\"}",
    "{\"player_id\":\"\\u200b\"}", "{\"player_id\":\"\"}", "{\"mp_msg\":null,\"player_id\":\"p\"}", "{\"mp_msg\":5,\"player_id\":\"p\"}",
    "{\"player_id\":5,\"players\":1}", "{\"players\":null,\"player_id\":null}", "{\"players\":1} ", "{\"players\":1,\"players\":2}",
    "{\"player_id\":\"p\",\"o\":{\"x\":1,\"x\":2}}", "{\"player_id\":\"p\",\"x\":1,\"x\":2}", "{\"player_id\":\"p\",\"s\":\"\\ud800\"}",
    "{\"players\":{\"a\":[1,2,{\"b\":null}]},\"t\":-1.5e3}", "[]", "{\"mp_msg\":\"snap_req\",\"player_id\":\"p\",\"players\":1}",
    "{\"mp_msg\":\"SNAP_REQ\"}", "{\"mp_msg\":\"snap_req\\u0000\"}", "{\"mp_msg\":\"\\u0073nap_req\"}", "{\"MP_MSG\":\"snap_req\"}",
    "{\"player_id\":\"\\ud83d\\ude00\"}", "{\"player_id\":\"p\\u0000\"}", "{\"pl\\u0061yers\":0}",
};
string[] ints = ["0", "1", "-1", "4", "3600", "4.0", "4e0", "-0", "2147483647", "2147483648", "-2147483648", "-2147483649",
    "9223372036854775807", "9223372036854775808", "-9223372036854775808", "-9223372036854775809", "null", "\"4\"", "true", "1E2", "0.5", "[]"];
string[] names = ["\"world_snapshot.json\"", "\"world_farm_terrain.bin\"", "\"x\"", "null", "5", "\"\"", "\"World_snapshot.json\"",
    "\"\\u0077orld_snapshot.json\"", "\"world_snapshot.json \"", "{}"];
string[] ids = [$"\"{Id}\"", $"\"{Id.ToUpperInvariant()}\"", $"\"{Id[..63]}\"", $"\"{Id}0\"", $"\"{Id[..63]}g\"", "null", "5", "\"\"",
    $"\"\\u0030{Id[1..]}\""];
string[] versions = ["\"1.0\"", "\"\"", $"\"{new string('a', 64)}\"", $"\"{new string('a', 65)}\"", "\"\\u00e9\"", "\"\\u007f\"",
    "\"a\\t\"", "\"~ \"", "\" \"", "null", "1", "\"1.0+b<x>&'\\\"\\\\/`\""];
void Matrix(string kind, (string name, string[] variants, string good)[] fields)
{
    foreach (var (name, variants, _) in fields)
        foreach (var v in variants)
            cases.Add("{\"mp_msg\":\"" + kind + "\"" + string.Concat(fields.Select(f => ",\"" + f.name + "\":" + (f.name == name ? v : f.good))) + "}");
    cases.Add("{\"mp_msg\":\"" + kind + "\"}");
}
Matrix("snap_begin", [("name", names, names[0]), ("chunks", ints, "4"), ("bytes", ints, "3600")]);
Matrix("snap_end", [("name", names, names[1])]);
Matrix("upd_offer", [("id", ids, ids[0]), ("seq", ints, "3"), ("version", versions, versions[0]), ("size", [.. ints, "2000", "1800", "1801", "209715200", "209715201"], "2000"), ("chunks", [.. ints, "2", "3"], "3")]);
Matrix("upd_get", [("id", ids, ids[0]), ("from", ints, "0"), ("count", [.. ints, "32", "33"], "32")]);
Matrix("upd_gone", [("id", ids, ids[0])]);
foreach (var c in cases)
    msg.AppendLine($"parse {HexS(c)} {Describe(RelayMessageParser.Parse(c))}");

var odd = "1.0+b<x>&'\"\\/` ~";
foreach (var m in new IRelayMessage[] { new SnapshotRequest(), new SnapshotDone(), new SnapshotBegin("world_snapshot.json", 4, 3600),
             new SnapshotBegin("world_farm_terrain.bin", 0, 0), new SnapshotBegin("world_snapshot.json", int.MaxValue, int.MinValue),
             new SnapshotEnd("world_snapshot.json"), new SnapshotEnd("world_farm_terrain.bin"),
             new UpdateOffer(Id, 3, odd, 2000, 3), new UpdateOffer(Id, long.MaxValue, "1", 209715200, 233017), new UpdateGet(Id, 5, 32),
             new UpdateGone(Id) })
    msg.AppendLine($"enc {Describe(m)} {Hex(RelayPacketCodec.EncodeJson(m).AsSpan(1))}");
File.WriteAllText(Path.Combine(dir, "msg.txt"), msg.ToString());

// ---- control.txt: mp_control.json as the relay reads it ----
var ctl = new StringBuilder();
var ctlCases = new List<string>
{
    "{\"ip\":\"127.0.0.1\",\"mode\":\"host\",\"port\":7777.0,\"seq\":2}", "{}", "{\"mode\":5}", "{\"mode\":null,\"ip\":null,\"join_code\":5}",
    "[]", "{\"mode\":\"host\",\"mode\":\"join\"}", "{\"ip\":\"steam\",\"steam\":1,\"invite\":5,\"join_code\":\"abc-def\"}",
    "{\"mode\":\"join\",\"ip\":\"\",\"join_code\":\"x\\u00e9\\ud83d\\ude00\"}", "{\"ip\":5}", "{\"join_code\":null}",
};
string[] nums = ["7777", "7777.9", "1e3", "2147483648", "-2147483649", "1e400", "-1e400", "\"5\"", "true", "false", "null", "-7777.9",
    "9223372036854775807", "9223372036854775808", "1e19", "-1e19", "12345678901234567890123", "1e-400", "0.0", "-0", "0.5", "-0.5",
    "1.5e2", "15e-1", "123456789012.75", "0e999999", "[1]", "{}", "100000000000000000000e-20", "2.5E+1"];
foreach (var n in nums)
    foreach (var field in new[] { "port", "seq", "invite", "steam" })
        ctlCases.Add("{\"" + field + "\":" + n + "}");
foreach (var c in ctlCases)
{
    string line;
    try
    {
        var r = JsonSerializer.Deserialize<RelayControl>(c);
        line = r is null ? "ex" : $"ok {HexS(r.Mode)} {HexS(r.Ip)} {HexS(r.JoinCode)} {r.Port} {r.Seq} {(r.Steam ? 1 : 0)} {r.Invite ?? 0}";
    }
    catch (JsonException) { line = "ex"; }
    ctl.AppendLine($"control {HexS(c)} {line}");
}
File.WriteAllText(Path.Combine(dir, "control.txt"), ctl.ToString());
// ---- bundle.txt: bundles made by UpdateBundle.Pack / PackNative with the test key (seed of 32 x 0x42, as in bundle_fixture.h) ----
{
    var seed = Enumerable.Repeat((byte)0x42, 32).ToArray();
    var work = Path.Combine(Path.GetTempPath(), "mp-golden-bundle-" + Environment.ProcessId);
    Directory.CreateDirectory(Path.Combine(work, "mod", "gml"));
    File.WriteAllText(Path.Combine(work, "mod", "manifest.json"), "{\"name\":\"Multiplayer\",\"version\":\"1.2.3\"}");
    File.WriteAllBytes(Path.Combine(work, "mod", "gml", "code.gml"), Bytes(5000));
    File.WriteAllBytes(Path.Combine(work, "net.dll"), Bytes(1500));
    File.WriteAllBytes(Path.Combine(work, "loader.dll"), Bytes(700));
    File.WriteAllBytes(Path.Combine(work, "relay.exe"), Bytes(900));
    File.WriteAllBytes(Path.Combine(work, "relay-w.exe"), Bytes(901));
    var momi = new BundleMomi("1.0", "MOMI.exe", "https://github.com/example/momi/releases/download/1.0/MOMI.exe", new string('a', 64));
    var mod = Path.Combine(work, "mod");
    var when = new DateTime(2026, 12, 8, 10, 0, 0, DateTimeKind.Utc);
    var bundle = new StringBuilder();
    bundle.AppendLine($"pub {Hex(UpdateKeys.PublicOf(seed))}");
    void Add(string name, int format, long seq, int abi, bool dry, string id, string file) =>
        bundle.AppendLine($"bundle {name} {format} {seq} {abi} {(dry ? 1 : 0)} {id} {Hex(File.ReadAllBytes(file))}");
    foreach (var (name, net, loader, dry, channel) in new[] { ("native_both", true, true, false, (string?)null), ("native_net", true, false, true, null),
                 ("native_mod_only", false, false, false, null), ("native_beta", true, true, false, "beta") })
    {
        var file = Path.Combine(work, name + ".mmpu");
        var id = UpdateBundle.PackNative(seed, mod, net ? Path.Combine(work, "net.dll") : null, loader ? Path.Combine(work, "loader.dll") : null, 11, "1.2.3", "abc", dry, 3, momi, file, when,
            channel);
        Add(name, 2, 11, 3, dry, id, file);
    }
    foreach (var (name, windowed) in new[] { ("relay_plain", false), ("relay_windowed", true) })
    {
        var file = Path.Combine(work, name + ".mmpu");
        var id = UpdateBundle.Pack(seed, mod, Path.Combine(work, "relay.exe"), windowed ? Path.Combine(work, "relay-w.exe") : null, 12, "1.2.3", "abc", false, momi, file, when);
        Add(name, 1, 12, 0, false, id, file);
    }
    File.WriteAllText(Path.Combine(dir, "bundle.txt"), bundle.ToString());
    Directory.Delete(work, true);
}
DiagGolden.Write(dir);
FigureGolden.Write(dir);
Console.WriteLine($"wrote codec.txt, msg.txt ({cases.Count} cases), control.txt ({ctlCases.Count} cases) to {Path.GetFullPath(dir)}");
