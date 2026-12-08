using System.Text.Json;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Diag;

/// <summary>Writes diag reports to momi_mp/diag_reports/&lt;yyyyMMdd-HHmmss&gt;-&lt;role&gt;-&lt;kind&gt;.json. Names are made here from the time, the role and a fixed kind list, never from packet content.</summary>
public static class DiagReportStore
{
    public const string DirectoryName = "diag_reports";
    public const string Host = "host", Joiner = "joiner";
    static readonly string[] Kinds = ["frame", "hitch", "tick", "mod_error", "game_error", "game_warn", "relay_state", "env"];
    static readonly object Gate = new(); // own saves (poll loop) and partner saves (read loops) share the names

    public static string KindOf(string? kind) => Kinds.Contains(kind) ? kind! : "other";

    public static string? Save(string mpDir, string role, string? kind, ReadOnlySpan<byte> json, DateTime now)
    {
        try
        {
            lock (Gate)
            {
                var dir = Path.Combine(mpDir, DirectoryName);
                Directory.CreateDirectory(dir);
                var stem = $"{now:yyyyMMdd-HHmmss}-{role}-{KindOf(kind)}";
                var name = stem;
                for (var n = 1; File.Exists(Path.Combine(dir, name + ".json")); n++)
                    name = $"{stem}-{n}";
                var path = Path.Combine(dir, name + ".json");
                File.WriteAllBytes(path, json.ToArray());
                Prune(dir, role);
                return path;
            }
        }
        catch (Exception ex)
        {
            RelayLogger.Error($"[DIAG] Could not save diag report: {ex.Message}");
            return null;
        }
    }

    /// <summary>Saves a report packet from the partner as role "joiner" if it is a JSON object; logs one line. Nothing in it is interpreted beyond kind and sum.</summary>
    public static string? SavePartner(string mpDir, RelayPacket packet, DateTime now, Action<string>? log = null)
    {
        log ??= RelayLogger.Info;
        JsonObject? obj;
        try
        {
            obj = JsonNode.Parse(packet.Data, documentOptions: new JsonDocumentOptions { MaxDepth = 16 }) as JsonObject;
        }
        catch (JsonException) { obj = null; }
        if (obj is null)
        {
            log("[DIAG] Malformed diag report from the partner; dropped.");
            return null;
        }
        var kind = KindOf(obj["kind"] is JsonValue k && k.TryGetValue<string>(out var ks) ? ks : null);
        obj["role"] = Joiner;
        var path = Save(mpDir, Joiner, kind, JsonSerializer.SerializeToUtf8Bytes(obj), now);
        if (path is not null)
            log(Line("partner report", kind, obj));
        return path;
    }

    /// <summary>"[DIAG] &lt;what&gt; &lt;kind&gt;: &lt;sum&gt;", control characters as '?', cut to 160 characters of sum.</summary>
    public static string Line(string what, string kind, JsonObject obj)
    {
        var sum = obj["sum"] is JsonValue v && v.TryGetValue<string>(out var s) ? s : "";
        if (sum.Length > 160)
            sum = sum[..160];
        return $"[DIAG] {what} {kind}: {string.Concat(sum.Select(c => char.IsControl(c) ? '?' : c))}";
    }

    /// <summary>Keeps the newest reports of one role, so partner reports never push out own ones.</summary>
    static void Prune(string dir, string role)
    {
        var old = Directory.EnumerateFiles(dir, $"*-{role}-*.json")
            .OrderByDescending(f => Path.GetFileName(f), StringComparer.Ordinal)
            .Skip(RelayLimits.MaxKeptDiagReports)
            .ToList();
        foreach (var f in old)
        {
            try { File.Delete(f); } catch { }
        }
    }
}
