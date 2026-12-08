using System.Text;
using System.Text.RegularExpressions;
using System.Text.Json;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Diag;

/// <summary>
/// Debug-report sender. Picks up the mod's diag_out.json (written when it saw a slow frame, a slow tick or an error) and new
/// ERROR/WARN lines of the game's log.txt, adds the mod log tail and versions, removes private data, caps the size, saves the
/// report in diag_reports and (joiner only) queues it for the host. The host never sends. Switched off by "diag": false in mp_control.json.
/// </summary>
public sealed partial class DiagReporter
{
    const string OutFile = "diag_out.json", ControlFile = "mp_control.json", LogFile = "log.txt";
    const int MaxGameLogRead = 256 * 1024, MaxContextLines = 60;
    static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(3), Settle = TimeSpan.FromSeconds(1), Stale = TimeSpan.FromMinutes(10);

    readonly string _mpDir, _outPath, _controlPath, _gameLogPath, _modLogPath, _legacyModLogPath;
    readonly Func<DateTime> _utcNow;
    readonly Func<string> _relayVersion;
    readonly Action<string> _logError;
    readonly object _gate = new();
    readonly Dictionary<string, IntervalGate> _kindGates = [];
    readonly List<(DateTime At, bool Game)> _times = [];
    readonly string _cliCode; // --code overrides join_code of mp_control.json, so the file alone does not name the code in use
    readonly Queue<byte[]> _queue = new();
    readonly IntervalGate _sendErrorLog = new(TimeSpan.FromMinutes(1));
    readonly HashSet<string> _seenGameLines = [];
    readonly HashSet<string> _takenReports = [];
    readonly List<string> _gameLines = [];
    readonly IEnvProbe? _envProbe;
    bool _envDone;             // one env report per start, set once it is saved (a blocked save is tried again)
    JsonObject? _envReport;    // the probe result, read once
    byte[]? _envBytes;         // saved, not yet sent: goes first, never pushed out of the queue, survives a change of host
    long _handledOut = -1, _logOffset = -1;
    DateTime? _lastSent;
    volatile bool _on = true;  // last switch state PollAsync read; off drops the queue and stops sending
    string? _session;          // the host the queued reports were made for

    public DiagReporter(string mpDir, Func<DateTime>? utcNow = null, Func<string>? relayVersion = null, Action<string>? logError = null, string? cliCode = null, IEnvProbe? envProbe = null)
    {
        _envProbe = envProbe;
        _mpDir = mpDir;
        _cliCode = cliCode ?? "";
        _utcNow = utcNow ?? (() => DateTime.UtcNow);
        _relayVersion = relayVersion ?? (() => "");
        _logError = logError ?? RelayLogger.Error;
        // A trailing separator on --dir would make GetParent return the mp dir itself.
        var dataDir = Directory.GetParent(Path.TrimEndingDirectorySeparator(Path.GetFullPath(mpDir)))?.FullName ?? mpDir;
        _outPath = Path.Combine(mpDir, OutFile);
        _controlPath = Path.Combine(mpDir, ControlFile);
        _gameLogPath = Path.Combine(dataDir, LogFile);
        _modLogPath = Path.Combine(dataDir, "mod_data", "mistria_together", "logs", "mistria_together.log");
        // A 4.x mod that still runs writes its log in the old folder; the report takes it while the new one does not exist.
        _legacyModLogPath = Path.Combine(dataDir, "mod_data", Legacy.LegacyNames.ModDataFolder, "logs", Legacy.LegacyNames.ModLogFile);
    }

    public async Task RunAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                await PollAsync(ct);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex) { RelayLogger.Error($"[DIAG] Reporter failed: {ex.Message}"); }
            try
            {
                await Task.Delay(PollInterval, ct);
            }
            catch (OperationCanceledException) { return; }
        }
    }

    /// <summary>One look at diag_out.json and log.txt; returns the number of reports saved.</summary>
    public async Task<int> PollAsync(CancellationToken ct)
    {
        var control = ReadControl();
        var on = control?["diag"] is not JsonValue d || !d.TryGetValue<bool>(out var b) || b; // a missing key counts as on
        var modReports = TakeModReports();
        var gameKinds = await TakeGameLines(ct);
        _on = on;
        if (!on)
        {
            lock (_gate) { _queue.Clear(); _envBytes = null; } // switched off: nothing made before is sent later either
            return 0;
        }
        var saved = 0;
        if (!_envDone && control?["mode"] is JsonValue m && m.TryGetValue<string>(out var mode) && mode == "join")
        {
            _envReport ??= await Task.Run(EnvReport, ct);
            if (Emit((JsonObject)_envReport.DeepClone(), control, [], env: true))
            {
                _envDone = true;
                saved++;
            }
        }
        foreach (var modReport in modReports)
            if (Emit(modReport, control, await ModLogTail(ct)))
                saved++;
        foreach (var (kind, line) in gameKinds)
            if (Emit(new JsonObject { ["v"] = 1, ["kind"] = kind, ["sum"] = Cut(line, 200) }, control, await ModLogTail(ct)))
                saved++;
        return saved;
    }

    /// <summary>The laptop state: exactly sac, av and build, each a fixed word or digits, else "unbekannt". Never throws.</summary>
    JsonObject EnvReport()
    {
        EnvRaw raw;
        try { raw = _envProbe?.Read() ?? default; }
        catch (Exception ex) { _logError($"[DIAG] Reading the laptop state failed: {ex.Message}"); raw = default; }
        var sac = raw.Sac is "0" or "1" or "2" ? raw.Sac : "unbekannt";
        var av = raw.Av is "defender" or "fremd" or "keiner" ? raw.Av : "unbekannt";
        var build = raw.Build is { Length: >= 1 and <= 6 } b && b.All(char.IsAsciiDigit) ? b : "unbekannt";
        return new JsonObject { ["v"] = 1, ["kind"] = "env", ["sum"] = $"sac={sac} av={av} build={build}", ["sac"] = sac, ["av"] = av, ["build"] = build };
    }

    /// <summary>Queued reports for one host never go to another: a different target empties the queue; a reconnect to the same one keeps it. The env report is the exception: it is kept across hosts and goes to every host she joins.</summary>
    public void BeginSession(string target)
    {
        lock (_gate)
        {
            if (_session is not null && _session != target)
                _queue.Clear();
            _session = target;
        }
    }

    /// <summary>Hands the oldest held report to <paramref name="send"/> (false = not connected, kept). At most one per 10 s; a failing send never reaches the caller's loop.</summary>
    public bool TrySendPending(Func<byte[], bool> send)
    {
        lock (_gate)
        {
            var now = _utcNow();
            if (!_on || (_queue.Count == 0 && _envBytes is null) || (_lastSent is { } last && !IntervalGate.Elapsed(last, now, RelayLimits.DiagSendMinInterval)))
                return false;
            try
            {
                if (!send(RelayPacketCodec.EncodeDiagReport(_envBytes ?? _queue.Peek())))
                    return false;
            }
            catch (Exception ex)
            {
                if (_sendErrorLog.TryPass(now))
                    _logError($"[DIAG] Sending a diag report failed, will retry (further errors are not logged for a minute): {ex.Message}");
                return false;
            }
            if (_envBytes is not null)
                _envBytes = null;
            else
                _queue.Dequeue();
            _lastSent = now;
            return true;
        }
    }

    /// <summary>A one-line state of this relay (name family, old data folder, rename tries) as its own report kind, so the host can see where a partner stands.</summary>
    public void ReportState(string sum)
    {
        if (_on)
            Emit(new JsonObject { ["v"] = 1, ["kind"] = "relay_state", ["sum"] = sum }, ReadControl(), []);
    }

    JsonObject? ReadControl()
    {
        try
        {
            return JsonNode.Parse(File.ReadAllText(_controlPath)) as JsonObject;
        }
        catch { return null; }
    }

    /// <summary>The mod's reports if its file is new (by write time), settled and within the size cap: a JSON list of objects, or one object (older mods). Each (run, seq, up_s) is taken once.</summary>
    List<JsonObject> TakeModReports()
    {
        try
        {
            if (!File.Exists(_outPath))
                return [];
            var written = File.GetLastWriteTimeUtc(_outPath);
            var now = _utcNow();
            if (_handledOut < 0)
                _handledOut = now - written > Stale ? written.Ticks : 0; // a leftover of an earlier run is not news
            if (written.Ticks <= _handledOut || now - written < Settle)
                return [];
            var info = new FileInfo(_outPath);
            _handledOut = written.Ticks;
            if (info.Length > RelayLimits.MaxDiagModBytes)
                RelayLogger.Info($"[DIAG] Mod report dropped: {info.Length} bytes is over the {RelayLimits.MaxDiagModBytes} byte limit");
            if (info.Length is 0 or > RelayLimits.MaxDiagModBytes)
                return [];
            var bytes = File.ReadAllBytes(_outPath);
            // Taken: a relay restart must not report the same file again with a new time.
            if (File.GetLastWriteTimeUtc(_outPath) == written)
                File.Delete(_outPath);
            var parsed = JsonNode.Parse(bytes, documentOptions: new JsonDocumentOptions { MaxDepth = 16 });
            var all = parsed is JsonArray list ? list.OfType<JsonObject>().TakeLast(8).ToList() : parsed is JsonObject one ? [one] : [];
            // The mod may have rewritten the list (old reports plus a new one) between this read and the delete above.
            if (_takenReports.Count > 256)
                _takenReports.Clear();
            return all.Where(r => _takenReports.Add($"{r["run"]}/{r["seq"]}/{r["up_s"]}")).ToList();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return [];
        }
    }

    async Task<List<(string Kind, string Line)>> TakeGameLines(CancellationToken ct)
    {
        var result = new List<(string, string)>();
        try
        {
            if (!File.Exists(_gameLogPath))
                return result;
            using var fs = new FileStream(_gameLogPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            if (_logOffset < 0)
            {
                _logOffset = fs.Length; // first run: only what comes later
                return result;
            }
            var restarted = fs.Length < _logOffset;
            if (restarted)
                _logOffset = 0;
            var count = (int)Math.Min(fs.Length - _logOffset, MaxGameLogRead);
            if (count <= 0)
                return result;
            fs.Seek(fs.Length - count, SeekOrigin.Begin);
            var buffer = new byte[count];
            var read = await fs.ReadAtLeastAsync(buffer, count, throwOnEndOfStream: false, ct);
            _logOffset = fs.Length;
            var seenKinds = new HashSet<string>();
            foreach (var line in Encoding.UTF8.GetString(buffer, 0, read).Split('\n'))
            {
                if (GameLine().Match(line) is not { Success: true } m)
                    continue;
                var text = Scrub(Cut(line.TrimEnd('\r'), RelayLimits.DiagLineChars), null);
                _gameLines.Add(text);
                if (_gameLines.Count > RelayLimits.DiagGameLogLines)
                    _gameLines.RemoveAt(0);
                // "[00]" lines come from the start-up, before a day exists: context only.
                if (!m.Groups["day"].Success || !_seenGameLines.Add(m.Groups["text"].Value) || !seenKinds.Add(m.Groups["lvl"].Value))
                    continue;
                if (_seenGameLines.Count > 512)
                    _seenGameLines.Clear();
                result.Add((m.Groups["lvl"].Value == "ERROR" ? "game_error" : "game_warn", text));
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
        return result;
    }

    async Task<string[]> ModLogTail(CancellationToken ct)
    {
        var bytes = await CrashReporter.ReadAsync(!File.Exists(_modLogPath) && File.Exists(_legacyModLogPath) ? _legacyModLogPath : _modLogPath, tail: true, ct);
        if (bytes is not { Length: > 0 })
            return [];
        return Encoding.UTF8.GetString(CrashReporter.LastLines(bytes, RelayLimits.DiagModLogLines)).TrimEnd('\n')
            .Split('\n').Select(l => Cut(l.TrimEnd('\r'), RelayLimits.DiagLineChars)).ToArray();
    }

    bool Emit(JsonObject report, JsonObject? control, string[] modLog, bool env = false)
    {
        var now = _utcNow();
        var kind = DiagReportStore.KindOf(report["kind"] is JsonValue k && k.TryGetValue<string>(out var ks) ? ks : null);
        if (kind == "env" && !env)
            kind = "other"; // only the relay's own probe may make this kind
        lock (_gate)
        {
            _times.RemoveAll(t => now - t.At > TimeSpan.FromHours(1) || t.At > now);
            // The game's own WARN/ERROR lines have their own, smaller budget: changing texts must not starve the mod's frame/tick reports.
            var game = kind.StartsWith("game_", StringComparison.Ordinal);
            if (_times.Count(t => t.Game == game) >= (game ? RelayLimits.DiagMaxGamePerHour : RelayLimits.DiagMaxPerHour))
                return false;
            if (!_kindGates.TryGetValue(kind, out var gate))
                _kindGates[kind] = gate = new IntervalGate(RelayLimits.DiagKindMinInterval);
            if (!gate.TryPass(now))
                return false;
            _times.Add((now, game));
        }
        var joiner = control?["mode"] is JsonValue m && m.TryGetValue<string>(out var ms) && ms == "join";
        var literals = new[] { control?["ip"], control?["join_code"] }.Select(n => n is JsonValue v && v.TryGetValue<string>(out var s) ? s : "").Append(_cliCode).ToArray();
        report["kind"] = kind;
        if (env) // only its three fixed values leave the PC: no log lines, no version, and a scrub could change a fixed value
            return Finish(report, joiner, kind, now, env: true);
        ScrubTree(report, literals);
        report["mod_log"] = new JsonArray(modLog.Select(l => (JsonNode?)Scrub(l, literals)).ToArray());
        report["game_log"] = new JsonArray(_gameLines.Select(l => (JsonNode?)Scrub(l, literals)).ToArray());
        // After scrubbing, so the dotted version is not taken for an address.
        report["relay"] = _relayVersion();
        report["os"] = OperatingSystem.IsWindows() ? "Windows" : OperatingSystem.IsMacOS() ? "macOS" : "Linux";
        return Finish(report, joiner, kind, now);
    }

    bool Finish(JsonObject report, bool joiner, string kind, DateTime now, bool env = false)
    {
        report["role"] = joiner ? DiagReportStore.Joiner : DiagReportStore.Host;
        report["at"] = now.ToLocalTime().ToString("yyyy-MM-ddTHH:mm:sszzz");
        var bytes = Capped(report);
        var path = DiagReportStore.Save(_mpDir, joiner ? DiagReportStore.Joiner : DiagReportStore.Host, kind, bytes, now.ToLocalTime());
        if (path is null)
            return false;
        RelayLogger.Info(DiagReportStore.Line("own report", kind, report));
        if (joiner)
            lock (_gate)
            {
                if (env)
                {
                    _envBytes = bytes;
                    return true;
                }
                _queue.Enqueue(bytes);
                while (_queue.Count > RelayLimits.DiagMaxQueued)
                    _queue.Dequeue();
            }
        return true;
    }

    /// <summary>Trim order: oldest mod-log lines, game-log lines, half of the pf entries, the per-job part; last resort kind and sum only.</summary>
    static byte[] Capped(JsonObject report)
    {
        byte[] Bytes() => JsonSerializer.SerializeToUtf8Bytes(report);
        var bytes = Bytes();
        foreach (var key in new[] { "mod_log", "game_log", "pf" })
            while (bytes.Length > RelayLimits.MaxDiagReportBytes && report[key] is JsonArray { Count: > 0 } arr)
            {
                for (var i = Math.Max(1, arr.Count / 2); i > 0; i--)
                    arr.RemoveAt(0);
                bytes = Bytes();
            }
        if (bytes.Length > RelayLimits.MaxDiagReportBytes)
        {
            var keep = new JsonObject { ["v"] = 1, ["kind"] = report["kind"]?.DeepClone(), ["sum"] = Cut(report["sum"]?.ToString() ?? "", 200), ["role"] = report["role"]?.DeepClone(), ["at"] = report["at"]?.DeepClone(), ["trimmed"] = true };
            bytes = JsonSerializer.SerializeToUtf8Bytes(keep);
        }
        return bytes;
    }

    static void ScrubTree(JsonNode? node, string[] literals)
    {
        switch (node)
        {
            case JsonObject o:
                foreach (var key in o.Select(p => p.Key).ToList())
                    if (o[key] is JsonValue v && v.TryGetValue<string>(out var s))
                        o[key] = Scrub(s, literals);
                    else
                        ScrubTree(o[key], literals);
                break;
            case JsonArray a:
                for (var i = 0; i < a.Count; i++)
                    if (a[i] is JsonValue v && v.TryGetValue<string>(out var s))
                        a[i] = Scrub(s, literals);
                    else
                        ScrubTree(a[i], literals);
                break;
        }
    }

    /// <summary>Home paths, the user name, IPv4 addresses, Steam ids, and the ip and join code of mp_control.json.</summary>
    public static string Scrub(string text, string[]? literals)
    {
        var user = Environment.UserName;
        if (user.Length >= 3) // before the path rule: a name with a space must go whole
            text = text.Replace(user, "<user>", StringComparison.OrdinalIgnoreCase);
        text = HomePath().Replace(text, "~");
        text = Ipv4().Replace(text, "x.x.x.x");
        text = SteamId().Replace(text, "<steamid>");
        text = FigureKey().Replace(text, "<key>");
        if (literals is { Length: >= 2 })
        {
            if (literals[0].Length >= 3)
                text = text.Replace(literals[0], "<ip>", StringComparison.OrdinalIgnoreCase);
            foreach (var code in literals.Skip(1).Where(c => c.Length >= 3))
                text = text.Replace(code, "<code>", StringComparison.OrdinalIgnoreCase);
        }
        return text;
    }

    static string Cut(string s, int max) => s.Length > max ? s[..max] : s;

    [GeneratedRegex(@"(?i)(?:[A-Z]:[\\/]{1,2}Users[\\/]{1,2}[^\\/""\r\n]+|/home/[^/""\r\n]+|/Users/[^/""\r\n]+)")]
    private static partial Regex HomePath();
    [GeneratedRegex(@"\b(?:\d{1,3}\.){3}\d{1,3}\b")]
    private static partial Regex Ipv4();
    [GeneratedRegex(@"(?<!\d)7656119\d{10}(?!\d)")]
    private static partial Regex SteamId();
    // The figure keys of docs/PLAN-HOSTSAVE.md section 3 count like the SteamID itself.
    [GeneratedRegex(@"\b[sc]:(?:[0-9a-f]{32}|[0-9a-f]{16})\b")]
    private static partial Regex FigureKey();
    [GeneratedRegex(@"^\[(?:(?<day>[0-9A-Fa-f]+) \| [^\]]*|[0-9A-Fa-f]+)\].*?\b(?<lvl>ERROR|WARN)\b\s*(?<text>.*)$")]
    private static partial Regex GameLine();
}
