using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Figure;

// The joiner's figure on its way to the host (docs/PLAN-HOSTSAVE.md section 5): packet kind 6, one section as UTF-8 JSON,
// joiner to host only, reliable and in order. The relay only carries and bounds it; what a part means is the mod's business
// (MpFarmhandNet.gml). Both files follow one rule, so neither side ever overwrites what the other has not read: the writer
// writes only while the file is absent (tmp, then moved into place), the reader takes the file and deletes it.

/// <summary>Under which key the host files what a joiner sends. The mod and its files see only this, never a SteamID.</summary>
public static class FigureKey
{
    /// <summary>
    /// Over Steam with a salt from the game ("fh_salt" in mp_control.json, 32 hex characters): "s:" + the first 32 hex characters of
    /// HMAC-SHA256(the 16 salt bytes, "steam:" + SteamID64). Without Steam "c:" + the installation id the joiner states (16 hex
    /// characters), the stand-in for the lab and the address way. Null: nothing to file a figure under. Over Steam the stated id
    /// is never the key (a partner could state another joiner's and overwrite her figure): no salt, no key.
    /// </summary>
    public static string? Of(ulong? steamId, string? playerId, string? saltHex)
    {
        if (steamId is { } id)
            return saltHex is { Length: 32 } && saltHex.All(Uri.IsHexDigit)
                ? "s:" + Convert.ToHexString(HMACSHA256.HashData(Convert.FromHexString(saltHex), Encoding.UTF8.GetBytes("steam:" + id)))[..32].ToLowerInvariant()
                : null;
        return playerId is { Length: 16 } && playerId.All(c => c is (>= '0' and <= '9') or (>= 'a' and <= 'f')) ? "c:" + playerId : null;
    }

    /// <summary>The game's salt for this farm, or null (the mod does not hand one over yet, or the file is unreadable).</summary>
    public static string? SaltOf(string mpDir)
    {
        try
        {
            return JsonNode.Parse(File.ReadAllText(Path.Combine(mpDir, "mp_control.json"))) is JsonObject o
                && o["fh_salt"] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException) { return null; }
    }
}

/// <summary>Host: takes kind 6 packets of the bound joiner (at most 4 a second after a burst) and hands them to the game as fh_in.json: { key, parts: [..] }.</summary>
public sealed class FigureInbox(string mpDir, Action<string>? log = null)
{
    public const string FileName = "fh_in.json";
    readonly string _path = Path.Combine(mpDir, FileName);
    readonly Action<string> _log = log ?? RelayLogger.Info;
    readonly object _gate = new();
    readonly Queue<(string Key, byte[] Json)> _held = new();
    readonly IntervalGate _dropLog = new(TimeSpan.FromMinutes(1));
    double _tokens = RelayLimits.FigureBurst;
    DateTime? _filled;

    public bool Accept(RelayPacket packet, string? peerKey, DateTime now, string from)
    {
        lock (_gate)
        {
            var why = Refusal(packet, peerKey, now);
            if (why is null)
            {
                _held.Enqueue((peerKey!, packet.Data));
                Flush();
                return true;
            }
            if (_dropLog.TryPass(now))
                _log($"[FIGURE] Dropped a figure part from {from}: {why}. Further drops are not logged for a minute.");
            return false;
        }
    }

    string? Refusal(RelayPacket packet, string? peerKey, DateTime now)
    {
        if (packet.Kind != RelayPacketKind.FigurePart || packet.Data.Length is 0 or > RelayLimits.MaxFigurePartBytes)
            return "not a figure part";
        if (peerKey is null)
            return "no player bound yet";
        // The rate comes first, so a flood costs no parsing.
        if (_filled is { } last && now > last)
            _tokens = Math.Min(RelayLimits.FigureBurst, _tokens + (now - last).TotalSeconds * RelayLimits.FigurePartsPerSecond);
        _filled = now;
        if (_tokens < 1)
            return "too many in a row";
        _tokens -= 1;
        try
        {
            if (JsonNode.Parse(packet.Data, documentOptions: new JsonDocumentOptions { MaxDepth = 16 }) is not JsonObject)
                return "not a JSON object";
        }
        catch (JsonException) { return "not a JSON object"; }
        return _held.Count >= RelayLimits.MaxFigureQueued ? "the game does not take them" : null;
    }

    /// <summary>Writes the next held part once the game has taken the file before it.</summary>
    public void Flush()
    {
        lock (_gate)
        {
            try
            {
                if (_held.Count == 0 || File.Exists(_path))
                    return;
                var (key, json) = _held.Peek();
                var tmp = _path + ".tmp";
                using (var file = File.Create(tmp))
                {
                    file.Write(Encoding.UTF8.GetBytes($"{{\"key\":\"{key}\",\"parts\":["));
                    file.Write(json);
                    file.Write("]}"u8);
                }
                File.Move(tmp, _path);
                _held.Dequeue();
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                RelayLogger.Error($"[FIGURE] Could not hand a figure part to the game: {ex.Message}");
            }
        }
    }

    /// <summary>A new session starts clean: what an earlier one left for the game is not this partner's.</summary>
    public void Clear()
    {
        lock (_gate)
        {
            _held.Clear();
            try { File.Delete(_path); } catch { }
        }
    }
}

/// <summary>Joiner: takes the game's fh_out.json (a list of parts) once the list before it went out, and sends one part every 250 ms.</summary>
public sealed class FigureOutbox(string mpDir, Func<DateTime>? utcNow = null, Action<string>? log = null)
{
    public const string FileName = "fh_out.json";
    static readonly TimeSpan Garbage = TimeSpan.FromSeconds(2);
    readonly string _path = Path.Combine(mpDir, FileName);
    readonly Func<DateTime> _utcNow = utcNow ?? (() => DateTime.UtcNow);
    readonly Action<string> _log = log ?? RelayLogger.Info;
    readonly object _gate = new();
    readonly Queue<byte[]> _queue = new();
    DateTime? _lastSent;

    /// <summary>At most one part per call and per <see cref="RelayLimits.FigureSendMinInterval"/>; false = nothing went out (kept).</summary>
    public bool Pump(Func<byte[], bool> send)
    {
        lock (_gate)
        {
            Take();
            var now = _utcNow();
            if (_queue.Count == 0 || (_lastSent is { } last && !IntervalGate.Elapsed(last, now, RelayLimits.FigureSendMinInterval)))
                return false;
            if (!send(RelayPacketCodec.EncodeFigurePart(_queue.Peek())))
                return false;
            _queue.Dequeue();
            _lastSent = now;
            return true;
        }
    }

    /// <summary>The link is about to close (she leaves): everything held goes out at once. Returns how many parts went.</summary>
    public int Drain(Func<byte[], bool> send)
    {
        lock (_gate)
        {
            Take();
            var sent = 0;
            while (_queue.Count > 0 && send(RelayPacketCodec.EncodeFigurePart(_queue.Peek())))
            {
                _queue.Dequeue();
                sent++;
            }
            return sent;
        }
    }

    void Take()
    {
        try
        {
            if (_queue.Count > 0 || !File.Exists(_path))
                return;
            var info = new FileInfo(_path);
            JsonArray? list = null;
            if (info.Length is > 0 and <= RelayLimits.MaxFigureFileBytes)
                try
                {
                    list = JsonNode.Parse(File.ReadAllBytes(_path), documentOptions: new JsonDocumentOptions { MaxDepth = 17 }) as JsonArray;
                }
                catch (JsonException)
                {
                    // The game moves the finished file into place; a file that still does not parse after two seconds is not one of its lists.
                    if (_utcNow() - info.LastWriteTimeUtc < Garbage)
                        return;
                }
            File.Delete(_path);
            if (list is null)
            {
                _log("[FIGURE] fh_out.json was not a list of parts; dropped.");
                return;
            }
            foreach (var part in list.OfType<JsonObject>().Take(RelayLimits.MaxFigureQueued))
            {
                var bytes = JsonSerializer.SerializeToUtf8Bytes(part);
                if (bytes.Length <= RelayLimits.MaxFigurePartBytes)
                    _queue.Enqueue(bytes);
                else
                    _log($"[FIGURE] A figure part of {bytes.Length} bytes is over the {RelayLimits.MaxFigurePartBytes} byte limit; not sent.");
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            RelayLogger.Error($"[FIGURE] Could not take fh_out.json: {ex.Message}");
        }
    }
}
