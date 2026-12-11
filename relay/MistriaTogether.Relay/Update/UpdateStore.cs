using System.Text.Json;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Logging;

namespace MistriaTogether.Relay.Update;

public sealed record StagedUpdate(string Id, long Seq, string Version);

public sealed record InstalledUpdate(long Seq, string Version, string Id);

/// <summary>
/// What the update code keeps in &lt;mpDir&gt;/update: offer/, incoming/, staged/, installed.json, attempts.json, and the
/// mp_update.json the mod reads (written atomically, only when it changes). Every mod in the game can write that folder, so what
/// decides over deleting, moving and starting (the install journal, the installed counter) is kept in <see cref="Safe"/>. That place
/// protects against a faulty mod, not against a malicious one (a mod's GML reaches it with ".."); the checks in <see cref="UpdateInstaller"/> are what holds.
/// </summary>
public sealed class UpdateStore
{
    readonly object _gate = new();
    readonly string _statusPath;
    string? _lastStatus;
    long _lastProgressAt;
    int _lastProgress = -100;

    /// <param name="safeDir">A folder only the relay writes (next to its exe). Without one (a relay that never installs, most tests) it is <see cref="Root"/>.</param>
    public UpdateStore(string mpDir, string? safeDir = null)
    {
        Root = Path.Combine(mpDir, "update");
        Safe = safeDir ?? Root;
        _statusPath = Path.Combine(mpDir, "mp_update.json");
    }

    public string Root { get; }

    /// <summary>Not in the game's data folder: a faulty mod does not land here by mistake. A malicious one can reach it with ".." (the game's file sandbox is a text prefix check).</summary>
    public string Safe { get; }
    public string OfferFile => Path.Combine(Root, "offer", "bundle.mmpu");
    public string IncomingDir => Path.Combine(Root, "incoming");
    public string StagedDir => Path.Combine(Root, "staged");
    public string JournalFile => Path.Combine(Safe, "install.json");

    /// <summary>The journal of the extension package install (<see cref="ExtPackage"/>); next to the exe like the install journal.</summary>
    public string ExtJournalFile => Path.Combine(Safe, "ext.json");

    /// <summary>Setup -NoExt leaves this mark: the package of a bundle is then not installed (a Setup without -NoExt removes it).</summary>
    public string NoExtFile => Path.Combine(Safe, "no-ext");

    /// <summary>Where relays up to 5.5.2 kept the journal.</summary>
    public string LegacyJournalFile => Path.Combine(Root, "install.json");
    /// <summary>The new relay says it came up here; the relay that started it waits here. The data folder's copy is only for a 5.5.2 relay (<see cref="LegacyRestartOkFile"/>).</summary>
    public string RestartOkFile => Path.Combine(Safe, "restart_ok");

    /// <summary>Where a relay up to 5.5.2 waits for restart_ok.</summary>
    public string LegacyRestartOkFile => Path.Combine(Root, "restart_ok");
    string InstalledFile => Path.Combine(Root, "installed.json"); // Setup and relays up to 5.5.2 read and write this one
    string SafeInstalledFile => Path.Combine(Safe, "installed.json");
    string StagedFile => Path.Combine(Root, "staged.json");
    string AttemptsFile => Path.Combine(Safe, "attempts.json"); // a mod that wrote "3" there would stop every update for ever
    public string StagedBundle(string id) => Path.Combine(StagedDir, id + ".mmpu");
    public string IncomingPart(string id) => Path.Combine(IncomingDir, id + ".part");

    public long InstalledSeq => Installed?.Seq ?? 0;

    /// <summary>
    /// The counter that counts. Once this relay keeps its own (<see cref="Seeded"/>) only that one does: the copy in the data folder can be
    /// written by any mod, so neither a number turned back nor a huge one there changes anything. Before that the data folder's counts
    /// (Setup or a relay up to 5.5.2 wrote it, and Setup removes the relay's own counter when it replaces the relay).
    /// </summary>
    public InstalledUpdate? Installed => ReadInstalled(Seeded ? SafeInstalledFile : InstalledFile);

    InstalledUpdate? ReadInstalled(string path) =>
        ReadJson(path) is { } node && node["seq"] is JsonValue seq && seq.TryGetValue<long>(out var value) && value > 0
            ? new InstalledUpdate(value, Text(node["version"]), Text(node["id"]))
            : null;

    static string Text(JsonNode? node) => node is JsonValue value && value.TryGetValue<string>(out var text) ? text : "";

    public void SetInstalled(InstalledUpdate value)
    {
        foreach (var file in new[] { InstalledFile, SafeInstalledFile }.Distinct())
            WriteInstalled(file, value);
    }

    void WriteInstalled(string file, InstalledUpdate value) =>
        WriteJson(file, new JsonObject { ["seq"] = value.Seq, ["version"] = value.Version, ["id"] = value.Id, ["at"] = DateTime.UtcNow.ToString("o") });

    /// <summary>True once this relay keeps its own counter: from then on a journal in the data folder is not believed any more.</summary>
    public bool Seeded => Safe != Root && File.Exists(SafeInstalledFile);

    /// <summary>
    /// At a start with no install under way and no counter of its own yet: the relay takes over what the data folder says (Setup
    /// or a relay up to 5.5.2 wrote it). Only this once; later the data folder cannot turn the counter back. Only a counter that names
    /// the mod that is installed (<paramref name="modVersion"/>, null when it is not known) is taken; any other claim is not believed
    /// and the relay stays without a counter of its own (it then installs nothing; Setup writes a fitting one).
    /// </summary>
    public void Seed(string? modVersion)
    {
        if (Safe == Root || Seeded || modVersion is null)
            return;
        var data = ReadInstalled(InstalledFile);
        if (data is not null && data.Version != modVersion)
        {
            RelayLogger.Error($"[UPDATE] installed.json names mod {data.Version}, the installed mod is {modVersion}; the counter is not taken over (Setup repairs it)");
            return;
        }
        WriteInstalled(SafeInstalledFile, data ?? new InstalledUpdate(0, "", ""));
    }

    /// <summary>
    /// The install journal that counts, and whether it is the one in the data folder: that one is only looked at until this relay has
    /// state of its own (an install the 5.5.2 relay began), and the installer checks every path in it.
    /// </summary>
    public JsonObject? ReadJournal(out bool legacy)
    {
        legacy = false;
        var own = ReadJson(JournalFile);
        if (own is not null || Safe == Root || Seeded)
            return own;
        legacy = true;
        return ReadJson(LegacyJournalFile);
    }

    /// <summary>The step of that journal; null when there is none.</summary>
    public string? JournalStep => ReadJournal(out _)?["step"]?.ToString();

    /// <summary>The staged bundle whose file still exists; null when none.</summary>
    public StagedUpdate? Staged
    {
        get
        {
            var node = ReadJson(StagedFile);
            // The id becomes a file name: only a real one (64 hex characters) is taken from a file a mod in the game can write.
            if (node is null || Text(node["id"]) is not { } id || !Models.UpdateIds.IsId(id) || node["seq"] is not JsonValue seq || !seq.TryGetValue<long>(out var value)
                || Text(node["version"]) is not { Length: > 0 } version || !File.Exists(StagedBundle(id)))
                return null;
            return new StagedUpdate(id, value, version);
        }
    }

    /// <summary>Downloads from GitHub land here, apart from incoming/ (a session download clears incoming/ of files not its own).</summary>
    public string GitHubDir => Path.Combine(Root, "github");

    /// <summary>
    /// Moves a fully checked bundle file into staged/ (an older staged bundle goes) and tells the mod. False, and the file deleted,
    /// when a bundle of the same or a higher seq got there first (host and GitHub download side by side).
    /// </summary>
    public bool Stage(string file, StagedUpdate value)
    {
        lock (_gate)
        {
            if (Staged is { } current && current.Seq >= value.Seq && current.Id != value.Id)
            {
                TryDelete(file);
                return false;
            }
            Directory.CreateDirectory(StagedDir);
            if (Staged is { } older && older.Id != value.Id)
                ClearStaged(older.Id);
            File.Move(file, StagedBundle(value.Id), overwrite: true);
            SetStaged(value);
            WriteStatus("staged", value.Seq, value.Version);
            return true;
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

    /// <summary>A number of tries from a file: anything that is not a whole number above 0 counts as none.</summary>
    static int Count(JsonNode? node) => node is JsonValue value && value.TryGetValue<int>(out var n) && n > 0 ? n : 0;

    public int Attempts(string id) => Count(ReadJson(AttemptsFile)?[id]);

    public int AddAttempt(string id)
    {
        lock (_gate)
        {
            var node = ReadJson(AttemptsFile) ?? new JsonObject();
            var count = Count(node[id]) + 1;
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
            node[id] = Math.Max(Count(node[id]), MistriaTogether.Relay.Models.RelayLimits.MaxUpdateAttempts);
            WriteJson(AttemptsFile, node);
        }
    }

    public void ClearInstalled()
    {
        TryDelete(InstalledFile);
        if (Seeded)
            WriteInstalled(SafeInstalledFile, new InstalledUpdate(0, "", "")); // kept, so a journal in the data folder stays unbelieved
    }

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

    /// <summary>No file of ours is bigger; a bigger one (a mod can write the data folder) is not read.</summary>
    const long MaxJsonBytes = 256 << 10;

    public JsonObject? ReadJson(string path)
    {
        try
        {
            if (new FileInfo(path).Length > MaxJsonBytes)
                return null;
            return JsonNode.Parse(File.ReadAllText(path)) as JsonObject;
        }
        catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException) { return null; }
    }

    /// <summary>False (and logged) when the file could not be written. Most callers do not need to care; the install journal does (<see cref="UpdateInstaller"/>).</summary>
    public bool WriteJson(string path, JsonObject json)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, json.ToJsonString());
            File.Move(tmp, path, overwrite: true);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            RelayLogger.Error($"[UPDATE] Could not write {Path.GetFileName(path)}: {ex.Message}");
            return false;
        }
    }

    public static void TryDelete(string path)
    {
        try { File.Delete(path); } catch { }
    }
}
