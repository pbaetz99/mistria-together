using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;

namespace MistriaTogether.Relay.Models;

public static class RelayProtocol
{
    public const string ConnectionKey = "momi-mp";

    /// <summary>"momi-mp/" + code when a join code is set, else the bare key.</summary>
    public static string KeyFor(string? joinCode)
    {
        var code = joinCode?.Trim();
        return string.IsNullOrEmpty(code) ? ConnectionKey : ConnectionKey + "/" + code;
    }

    /// <summary>The first thing a UDP joiner says (the connection request): the protocol version, never the code. Both sides must match.</summary>
    public const string UdpVersion = "momi-mp-udp/2";

    /// <summary>The connection request of the update door (role off): same handshake, but only update traffic; a game host drops it.</summary>
    public const string UpdateVersion = "momi-mp-upd/2";

    /// <summary>Weak below this many characters; a generated code ("xxxx-xxxx-xxxx") and four short words both reach it.</summary>
    public const int StrongCodeChars = 10;

    /// <summary>False for an empty code or the bare default key: with it anyone who can reach the host could join, so neither side starts.</summary>
    public static bool IsUsableCode(string? joinCode)
    {
        var code = joinCode?.Trim();
        return !string.IsNullOrEmpty(code) && !code.Equals(ConnectionKey, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>A code that works but is easy to guess: short, or made of very few different characters. Warned about, never refused.</summary>
    public static bool IsWeakCode(string? joinCode)
    {
        var code = joinCode?.Trim() ?? "";
        return code.Length < StrongCodeChars || code.Distinct().Count() < 5;
    }
}

public enum RelayPacketKind : byte
{
    Json = 1,
    SnapshotChunk = 2,
    /// <summary>Crash report for the partner: int32 LE length of the error part, the error_log.json bytes, then the log tail.</summary>
    CrashReport = 3,
    /// <summary>A piece of an update bundle: 8 bytes of the bundle id, int32 LE piece number, then the data (see Update/UpdateTransfer).</summary>
    UpdateChunk = 4,
    /// <summary>Debug report of the joiner (diag_out.json plus log tails) for the host: the raw UTF-8 JSON, at most <see cref="RelayLimits.MaxDiagReportBytes"/>. An older relay drops the unknown kind.</summary>
    DiagReport = 5,
    /// <summary>One section of the joiner's figure for the host (Figure/FigureParts.cs): the raw UTF-8 JSON, at most <see cref="RelayLimits.MaxFigurePartBytes"/>, joiner to host only. An older relay drops the unknown kind.</summary>
    FigurePart = 6,
}

public readonly record struct RelayPacket(RelayPacketKind Kind, byte[] Data);

public enum SnapshotFileId : byte
{
    World = 1,
    Terrain = 2,
}

public readonly record struct SnapshotChunk(SnapshotFileId FileId, int Sequence, byte[] Data);

public readonly record struct CrashReportData(byte[] Error, byte[] Log);

public readonly record struct UpdateChunkData(byte[] IdPrefix, int Index, byte[] Data);

[JsonConverter(typeof(RelayControlJsonConverter))]
public sealed record RelayControl
{
    [JsonPropertyName("mode")]
    public string Mode { get; init; } = "off";

    [JsonPropertyName("ip")]
    public string Ip { get; init; } = "127.0.0.1";

    [JsonPropertyName("port")]
    public int Port
    {
        get; init;
    }

    [JsonPropertyName("join_code")]
    public string JoinCode { get; init; } = "";

    [JsonPropertyName("seq")]
    public long Seq
    {
        get; init;
    }

    /// <summary>The "Play over Steam" checkbox of the mod.</summary>
    [JsonPropertyName("steam")]
    public bool Steam { get; init; }

    /// <summary>The Steam invitation (number from steam_invite.json) this join answers; null for a normal join.</summary>
    [JsonPropertyName("invite")]
    public long? Invite { get; init; }

    public const string SteamAddress = "steam";

    /// <summary>A joiner goes over Steam when the box is ticked or the address is empty or the word "steam".</summary>
    public bool JoinsOverSteam => Steam || string.IsNullOrWhiteSpace(Ip) || Ip.Trim().Equals(SteamAddress, StringComparison.OrdinalIgnoreCase);
}

sealed class RelayControlJsonConverter : JsonConverter<RelayControl>
{
    public override RelayControl Read(ref Utf8JsonReader reader, Type typeToConvert,
        JsonSerializerOptions options)
    {
        using var document = JsonDocument.ParseValue(ref reader);
        var root = document.RootElement;

        return new RelayControl
        {
            Mode = root.TryGetProperty("mode", out var mode)
                ? mode.GetString() ?? "off"
                : "off",
            Ip = root.TryGetProperty("ip", out var ip)
                ? ip.GetString() ?? "127.0.0.1"
                : "127.0.0.1",
            JoinCode = root.TryGetProperty("join_code", out var code) && code.ValueKind == JsonValueKind.String
                ? code.GetString() ?? ""
                : "",
            Port = ReadInt(root, "port"),
            Seq = ReadLong(root, "seq"),
            Steam = root.TryGetProperty("steam", out var steam) && IsTrue(steam),
            Invite = ReadLong(root, "invite") is > 0 and var invite ? invite : null,
        };
    }

    public override void Write(Utf8JsonWriter writer, RelayControl value,
        JsonSerializerOptions options) => throw new NotSupportedException();

    // GML booleans can reach the file as 1 or 0.
    static bool IsTrue(JsonElement e) =>
        e.ValueKind == JsonValueKind.True || (e.ValueKind == JsonValueKind.Number && e.TryGetDouble(out var d) && d != 0);

    static int ReadInt(JsonElement root, string propertyName)
    {
        if (!root.TryGetProperty(propertyName, out var value))
            return 0;
        try
        {
            return value.GetInt32();
        }
        catch (FormatException) { return (int)value.GetDouble(); }
        catch (InvalidOperationException) { return 0; }
    }

    static long ReadLong(JsonElement root, string propertyName)
    {
        if (!root.TryGetProperty(propertyName, out var value))
            return 0;
        try
        {
            return value.GetInt64();
        }
        catch (FormatException) { return (long)value.GetDouble(); }
        catch (InvalidOperationException) { return 0; }
    }
}

public interface IRelayMessage
{
    string Identifier
    {
        get;
    }
    JsonObject ToJson();
}

public interface IMpControlMessage : IRelayMessage
{
    string MpMessage
    {
        get;
    }
}

public abstract record MpControlMessage : IMpControlMessage
{
    protected MpControlMessage(string mpMessage) => MpMessage = mpMessage;

    [JsonPropertyName("mp_msg")]
    public string MpMessage
    {
        get;
    }

    [JsonIgnore]
    public string Identifier => MpMessage;

    public JsonObject ToJson() =>
        JsonSerializer.SerializeToNode(this, GetType())!.AsObject();
}

public sealed record SnapshotRequest : MpControlMessage
{
    public SnapshotRequest() : base("snap_req") { }
}

public sealed record SnapshotDone : MpControlMessage
{
    public SnapshotDone() : base("snap_done") { }
}

public sealed record SnapshotBegin(
    [property: JsonPropertyName("name")] string Name,
    [property: JsonPropertyName("chunks")] int Chunks,
    [property: JsonPropertyName("bytes")] int Bytes) : MpControlMessage("snap_begin");

public sealed record SnapshotEnd(
    [property: JsonPropertyName("name")] string Name) : MpControlMessage("snap_end");

/// <summary>The three update messages (docs/PLAN-AUTOUPDATE.md section 6). An old relay drops them like any unknown mp_msg.</summary>
public interface IUpdateControl : IMpControlMessage { }

public sealed record UpdateOffer(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("seq")] long Seq,
    [property: JsonPropertyName("version")] string Version,
    [property: JsonPropertyName("size")] long Size,
    [property: JsonPropertyName("chunks")] int Chunks) : MpControlMessage("upd_offer"), IUpdateControl
{
    public static int ChunksFor(long size) => (int)((size + RelayLimits.UpdateChunkBytes - 1) / RelayLimits.UpdateChunkBytes);

    public bool IsValid() => UpdateIds.IsId(Id) && Seq >= 1 && UpdateIds.IsVersion(Version) &&
        Size is >= 1 and <= RelayLimits.MaxUpdateBundleBytes && Chunks == ChunksFor(Size);
}

public sealed record UpdateGet(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("from")] int From,
    [property: JsonPropertyName("count")] int Count) : MpControlMessage("upd_get"), IUpdateControl
{
    public bool IsValid() => UpdateIds.IsId(Id) && From >= 0 && Count is >= 1 and <= RelayLimits.UpdateWindowChunks;
}

public sealed record UpdateGone(
    [property: JsonPropertyName("id")] string Id) : MpControlMessage("upd_gone"), IUpdateControl
{
    public bool IsValid() => UpdateIds.IsId(Id);
}

/// <summary>
/// Sent once per connection by each relay to the other (the game never sees it): versions for the partner's relay.log.
/// An older relay drops it without a word like any unknown mp_msg, so it needs no handshake of its own.
/// </summary>
public sealed record RelayHello(
    [property: JsonPropertyName("mod")] string Mod,
    [property: JsonPropertyName("relay")] string Relay,
    [property: JsonPropertyName("seq")] long Seq,
    [property: JsonPropertyName("os")] string Os,
    [property: JsonPropertyName("role")] string Role) : MpControlMessage("hello")
{
    public bool IsValid() => Seq >= 0 && new[] { Mod, Relay, Os, Role }.All(t => t is { Length: <= 64 } && t.All(c => c is >= ' ' and <= '~'));
}

public static class UpdateIds
{
    /// <summary>64 lower-case hex characters (SHA256 of the bundle file).</summary>
    public static bool IsId(string? id) => id is { Length: 64 } && id.All(c => c is (>= '0' and <= '9') or (>= 'a' and <= 'f'));

    /// <summary>1 to 64 printable ASCII characters.</summary>
    public static bool IsVersion(string? version) => version is { Length: >= 1 and <= 64 } && version.All(c => c is >= ' ' and <= '~');
}

public sealed record PlayerState(string PlayerId, JsonObject Payload) : IRelayMessage
{
    public string Identifier => "player_id";
    public JsonObject ToJson() => Payload;

    public static PlayerState? Parse(string json)
    {
        try
        {
            var payload = JsonNode.Parse(json)?.AsObject();
            return payload is null ? null : Parse(payload);
        }
        catch { return null; }
    }

    public static PlayerState? Parse(JsonObject payload)
    {
        var playerId = payload["player_id"]?.GetValue<string>();
        if (string.IsNullOrWhiteSpace(playerId))
            return null;
        // Throws (the string callers return null) on JSON that parses but cannot be written back, e.g. a lone surrogate.
        _ = payload.ToJsonString();
        return new PlayerState(playerId, payload);
    }
}

/// <summary>The host's merged "players" packet, carried as the text it was built from: it is sent and written to remote.json verbatim.</summary>
public sealed record RelayStateUpdate(string Json) : IRelayMessage
{
    public string Identifier => "players";
    public JsonObject ToJson() => JsonNode.Parse(Json)!.AsObject();
}

public static class RelayMessageParser
{
    public static IRelayMessage? Parse(string json)
    {
        try
        {
            var node = JsonNode.Parse(json)?.AsObject();
            return node is null ? null : Parse(node, json);
        }
        catch { return null; }
    }

    public static IRelayMessage? Parse(JsonObject node) => Parse(node, null);

    static IRelayMessage? Parse(JsonObject node, string? raw)
    {
        if (node["mp_msg"] is not null)
            return ParseControl(node);
        if (node["player_id"] is not null)
            return PlayerState.Parse(node);
        if (node["players"] is not null)
            return new RelayStateUpdate(raw ?? node.ToJsonString());
        return null;
    }

    public static IMpControlMessage? ParseControl(string json)
    {
        try
        {
            var node = JsonNode.Parse(json)?.AsObject();
            return node is null ? null : ParseControl(node);
        }
        catch { return null; }
    }

    static IMpControlMessage? ParseControl(JsonObject node) => node["mp_msg"]?.GetValue<string>() switch
    {
        "snap_req" => node.Deserialize<SnapshotRequest>(),
        "snap_done" => node.Deserialize<SnapshotDone>(),
        "snap_begin" => node.Deserialize<SnapshotBegin>(),
        "snap_end" => node.Deserialize<SnapshotEnd>(),
        "upd_offer" => node.Deserialize<UpdateOffer>() is { } o && o.IsValid() ? o : null,
        "upd_get" => node.Deserialize<UpdateGet>() is { } g && g.IsValid() ? g : null,
        "upd_gone" => node.Deserialize<UpdateGone>() is { } d && d.IsValid() ? d : null,
        "hello" => node.Deserialize<RelayHello>() is { } h && h.IsValid() ? h : null,
        _ => null,
    };
}
