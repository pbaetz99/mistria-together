using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Legacy;

/// <summary>
/// The background work of the rename release, never on the start path (plan: plans/rename-mistria-together.md, 3.3): copies the 4.x mod data,
/// and, once the game has been closed for 20 s and no install is going on, either prepares the rename of a relay that still runs under a
/// 4.x file name, or (under the new name) bends back autostart links that point to an old exe and, if started the plain way (not after an
/// update restart or the rename handover), then deletes the old exe files and, with none left, the 4.x mod data folder (step A). Every step is caught: whatever fails, the relay keeps running as it is. Nothing here is needed for co-op.
/// </summary>
public sealed class Upkeep(string mpDir, UpdateStore store, IGameProbe game, string exePath, bool plainStart, IAutostart? autostart, SelfRename? rename,
    Func<DateTime>? clock = null, Action<string>? log = null, Action<string>? note = null, Func<string?>? modVersion = null)
{
    public const string LinuxService = "mistria-relay-svc"; // tools/linux/common.sh RELAY_BIN
    public static readonly TimeSpan PollEvery = TimeSpan.FromSeconds(5), CopyEvery = TimeSpan.FromMinutes(1), CareEvery = TimeSpan.FromMinutes(5);
    readonly Func<DateTime> _clock = clock ?? (() => DateTime.UtcNow);
    readonly Action<string> _log = log ?? (text => Logging.RelayLogger.Info("[MT] " + text));
    DateTime? _startedAt, _closedSince;
    DateTime _nextCopy = DateTime.MinValue, _nextCare = DateTime.MinValue;
    LegacyCopyResult? _copy;
    int _relinked;
    bool _copiedOnce, _linksChecked;
    string? _lastNote;

    /// <summary>Set when a rename is ready: the caller shuts down and hands over (<see cref="SelfRename.HandoffAsync"/>).</summary>
    public RenamePlan? RenameReady { get; private set; }

    public async Task RunAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested && RenameReady is null)
        {
            try
            {
                Tick();
            }
            catch (Exception ex) { _log($"upkeep failed: {ex.Message}"); }
            try
            {
                await Task.Delay(PollEvery, ct); // outside the catch above: a Tick that always throws must not spin
            }
            catch (OperationCanceledException) { return; }
        }
    }

    public void Tick()
    {
        try
        {
            Work();
        }
        finally
        {
            Report();
        }
    }

    void Work()
    {
        var now = _clock();
        _startedAt ??= now;
        // A relay that came up after an update or the rename may be closed again within seconds: its links go back at once (a link write is harmless while the game runs).
        if (!plainStart && !_linksChecked && autostart is not null && RelayExeNames.Of(exePath) == RelayExeNames.New && Idle())
        {
            _linksChecked = true;
            Guarded("autostart links", () => BendLinks());
        }
        if (game.Running())
        {
            _closedSince = null;
            return;
        }
        _closedSince ??= now;
        // The first copy does not wait: a game that starts before the relay's first round would read a stale 4.x sidecar (plan 4.1, "Hin und Zurück").
        // Only the rename needs the quiet time.
        if (!_copiedOnce || (now - _closedSince >= UpdateService.GameClosedFor && now >= _nextCopy))
        {
            _copiedOnce = true;
            _nextCopy = now + CopyEvery;
            Guarded("copy of the 4.x mod data", () => _copy = LegacyModData.Run(DataRoot(), _clock, _log));
        }
        if (now - _closedSince < UpdateService.GameClosedFor || now - _startedAt < UpdateService.RelayAge)
            return;
        if (Idle())
        {
            var family = RelayExeNames.Of(exePath);
            if (family == RelayExeNames.Old && rename is not null)
                Guarded("rename", () => RenameReady = rename.Prepare(exePath));
            else if ((family == RelayExeNames.New || Path.GetFileName(exePath) == LinuxService) && now >= _nextCare) // never under "dotnet"
            {
                _nextCare = now + CareEvery;
                var exesBefore = OldExeLeft();
                if (family == RelayExeNames.New && autostart is not null)
                    Guarded("care", Care);
                // Step A: no 4.x relay next to us (and none removed just now, an old Setup.bat may have put it back with its mod),
                // a mod from the rename on (5.5) installed, and a fresh copy round that had nothing left to take.
                if (plainStart && !exesBefore && !OldExeLeft() && Renamed(modVersion?.Invoke()))
                    Guarded("removal of the 4.x mod data", () =>
                    {
                        _copy = LegacyModData.Run(DataRoot(), _clock, _log);
                        if (_copy is { Copied: 0, Pulled: 0, Failed: 0 })
                            LegacyModData.DeleteOld(DataRoot(), _log);
                    });
            }
        }
    }

    /// <summary>No install is going on and none is waiting: the exe files and the mod folder are nobody's right now.</summary>
    bool Idle()
    {
        return (store.JournalStep is null or "done" or "rolled_back") && !(store.Staged is { } staged && staged.Seq > store.InstalledSeq);
    }

    bool IsOldExe(string path)
    {
        var old = RelayExeNames.Old.In(Path.GetDirectoryName(exePath)!);
        var full = RelayExeNames.FullPath(path);
        return full is not null && (full.Equals(old.Main, StringComparison.OrdinalIgnoreCase) || full.Equals(old.Windowed, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>The mod writes to the new folder from 5.5.0 on; everything before (up to 5.2.0-beta4.x, the "4.x" of the plan) uses the old one.</summary>
    static bool Renamed(string? mod) => Version.TryParse(mod?.Split('-')[0], out var v) && v >= new Version(5, 5);

    string DataRoot() => Directory.GetParent(Path.TrimEndingDirectorySeparator(Path.GetFullPath(mpDir)))!.FullName;

    bool OldExeLeft()
    {
        var old = RelayExeNames.Old.In(Path.GetDirectoryName(exePath) ?? "");
        return File.Exists(old.Main) || File.Exists(old.Windowed);
    }

    /// <summary>A leftover link to an old exe is the trace of an old Setup.bat or of a hand setup: the old relay would start next to this one. False when our exe is not there.</summary>
    bool BendLinks()
    {
        var dir = Path.GetDirectoryName(exePath)!;
        var target = RelayExeNames.New.In(dir).Main; // the autostart starts the windowless one
        if (!File.Exists(target))
            return false;
        foreach (var link in autostart!.LinksToOldExe(dir))
        {
            autostart!.Retarget(link.Path, target);
            _relinked++;
            _log($"autostart link {Path.GetFileName(link.Path)} pointed to an old exe; bent back to the current one");
        }
        return true;
    }

    void Care()
    {
        if (!BendLinks() || !plainStart)
            return; // restarted after an update or handed over after the rename: the links go back to us, old exes are deleted only after a normal start
        var dir = Path.GetDirectoryName(exePath)!;
        var stillUsed = autostart!.Links().Any(l => IsOldExe(l.Target))
            || autostart.RunCommands().Any(c => c.Contains(LegacyNames.RelayStem, StringComparison.OrdinalIgnoreCase));
        if (stillUsed)
            return;
        var old = RelayExeNames.Old.In(dir);
        foreach (var exe in new[] { old.Main, old.Windowed })
            foreach (var file in new[] { exe, exe + ".old", exe + ".new", exe + ".bad" })
                if (File.Exists(file))
                    try
                    {
                        File.Delete(file);
                        _log($"removed {Path.GetFileName(file)}");
                    }
                    catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { } // in use: next round
    }

    void Guarded(string what, Action action)
    {
        try
        {
            action();
        }
        catch (Exception ex)
        {
            _log($"{what} failed: {ex.Message}");
        }
    }

    /// <summary>One line for the host (on a diag report, only when it changes): which name family runs, whether the old folder is still there, how often the rename was tried.</summary>
    void Report()
    {
        var family = RelayExeNames.Of(exePath) == RelayExeNames.Old ? "old" : "new";
        var oldFolder = Directory.Exists(Path.Combine(DataRoot(), "mod_data", LegacyNames.ModDataFolder));
        var text = $"exe={family} old_folder={(oldFolder ? "yes" : "no")} in_sync={(_copy is null ? "unknown" : _copy.InSync ? "yes" : "no")} rename_tries={rename?.Attempts ?? 0} relinked={_relinked}";
        if (text == _lastNote)
            return;
        _lastNote = text;
        _log("state: " + text);
        note?.Invoke(text);
    }
}
