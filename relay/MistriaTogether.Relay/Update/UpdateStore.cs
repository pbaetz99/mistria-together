using System.Text.Json;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Update;

public sealed record StagedUpdate(string Id, long Seq, string Version);

public sealed record InstalledUpdate(long Seq, string Version, string Id);

/// <summary>
/// What the update code keeps in &lt;mpDir&gt;/update: offer/, incoming/, staged/, installed.json, attempts.json, and the
/// mp_update.json the mod reads (written atomically, only when it changes).
/// </summary>
public sealed class UpdateStore
{
    readonly object _gate = new();
    readonly string _statusPath;
    string? _lastStatus;
    long _lastProgressAt;
    int _lastProgress = -100;

    public UpdateStore(string mpDir)
    {
        Root = Path.Combine(mpDir, "update");
        _statusPath = Path.Combine(mpDir, "mp_update.json");
    }

    public string Root { get; }
    public string OfferFile => Path.Combine(Root, "offer", "bundle.mmpu");
    public string IncomingDir => Path.Combine(Root, "incoming");
    public string StagedDir => Path.Combine(Root, "staged");
    public string JournalFile => Path.Combine(Root, "install.json");
    public string RestartOkFile => Path.Combine(Root, "restart_ok");
    string InstalledFile => Path.Combine(Root, "installed.json");
    string StagedFile => Path.Combine(Root, "staged.json");
    string AttemptsFile => Path.Combine(Root, "attempts.json");
    public string StagedBundle(string id) => Path.Combine(StagedDir, id + ".mmpu");
    public string IncomingPart(string id) => Path.Combine(IncomingDir, id + ".part");

    public long InstalledSeq => Installed?.Seq ?? 0;

    public InstalledUpdate? Installed
    {
        get
        {
            var node = ReadJson(InstalledFile);
            return node?["seq"] is { } seq && seq.GetValueKind() == JsonValueKind.Number
                ? new InstalledUpdate(seq.GetValue<long>(), node["version"]?.GetValue<string>() ?? "", node["id"]?.GetValue<string>() ?? "")
                : null;
        }
    }

    public void SetInstalled(InstalledUpdate value) =>
        WriteJson(InstalledFile, new JsonObject { ["seq"] = value.Seq, ["version"] = value.Version, ["id"] = value.Id, ["at"] = DateTime.UtcNow.ToString("o") });

    /// <summary>The staged bundle whose file still exists; null when none.</summary>
    public StagedUpdate? Staged
    {
        get
        {
            var node = ReadJson(StagedFile);
            if (node?["id"]?.GetValue<string>() is not { } id || node["seq"] is null || node["version"] is null || !File.Exists(StagedBundle(id)))
                return null;
            return new StagedUpdate(id, node["seq"]!.GetValue<long>(), node["version"]!.GetValue<string>());
        }
    }

    public void SetStaged(StagedUpdate value) =>
        WriteJson(StagedFile, new JsonObject { ["id"] = value.Id, ["seq"] = value.Seq, ["version"] = value.Version });

    public void ClearStaged(string id)
    {
        TryDelete(StagedBundle(id));
        if (ReadJson(StagedFile)?["id"]?.GetValue<string>() == id)
            TryDelete(StagedFile);
    }

    public int Attempts(string id) => ReadJson(AttemptsFile)?[id]?.GetValue<int>() ?? 0;

    public int AddAttempt(string id)
    {
        lock (_gate)
        {
            var node = ReadJson(AttemptsFile) ?? new JsonObject();
            var count = (node[id]?.GetValue<int>() ?? 0) + 1;
            node[id] = count;
            WriteJson(AttemptsFile, node);
            return count;
        }
    }

    /// <summary>No more tries for this bundle (a dry run is done with it; a failed one is not retried forever).</summary>
    public void Exhaust(string id)
    {
        lock (_gate)
        {
            var node = ReadJson(AttemptsFile) ?? new JsonObject();
            node[id] = Math.Max(node[id]?.GetValue<int>() ?? 0, MistriaTogether.Relay.Models.RelayLimits.MaxUpdateAttempts);
            WriteJson(AttemptsFile, node);
        }
    }

    public void ClearInstalled() => TryDelete(InstalledFile);

    /// <summary>Told (state, version) after each mp_update.json write; the Windows desktop hints listen here (UpdateNotice).</summary>
    public Action<string, string>? StatusWritten { get; set; }

    /// <summary>What mp_update.json says now; null when it is missing or broken.</summary>
    public JsonNode? Status => ReadJson(_statusPath);

    /// <summary>Writes mp_update.json for the mod. Same content is not written again; progress at most every 5 s and per 5 points.</summary>
    public void WriteStatus(string state, long seq, string version, bool modChanged = false, int progress = 0, string why = "", bool gameStartedDuring = false)
    {
        var json = new JsonObject
        {
            ["state"] = state, ["seq"] = seq, ["version"] = version, ["mod_changed"] = modChanged, ["progress"] = progress,
            ["why"] = why, ["game_started_during"] = gameStartedDuring,
        };
        lock (_gate)
        {
            // "at" is left out of the comparison on purpose: a write is only news when something else changed.
            var text = json.ToJsonString();
            if (text == _lastStatus)
                return;
            _lastStatus = text;
            json["at"] = DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ");
            WriteJson(_statusPath, json);
        }
        StatusWritten?.Invoke(state, version);
    }

    /// <summary>True when a download figure is worth writing now (SLIMDATA: nothing is written when nothing happened).</summary>
    public bool ProgressDue(int percent, long nowMs)
    {
        lock (_gate)
        {
            if ((percent < _lastProgress + 5 || nowMs - _lastProgressAt < 5000) && percent != 100)
                return false;
            _lastProgress = percent;
            _lastProgressAt = nowMs;
            return true;
        }
    }

    public void ClearIncoming(string? except = null)
    {
        if (!Directory.Exists(IncomingDir))
            return;
        foreach (var file in Directory.EnumerateFiles(IncomingDir))
            if (except is null || Path.GetFileName(file) != except)
                TryDelete(file);
    }

    public JsonObject? ReadJson(string path)
    {
        try
        {
            return JsonNode.Parse(File.ReadAllText(path)) as JsonObject;
        }
        catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException) { return null; }
    }

    public void WriteJson(string path, JsonObject json)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, json.ToJsonString());
            File.Move(tmp, path, overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            RelayLogger.Error($"[UPDATE] Could not write {Path.GetFileName(path)}: {ex.Message}");
        }
    }

    public static void TryDelete(string path)
    {
        try { File.Delete(path); } catch { }
    }
}
