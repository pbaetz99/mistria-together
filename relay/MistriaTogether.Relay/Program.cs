using System.Text;
using System.Text.Json;
using MistriaTogether.Relay.Configuration;
using MistriaTogether.Relay.Crash;
using MistriaTogether.Relay.Diag;
using MistriaTogether.Relay.FileSystem;
using MistriaTogether.Relay.Legacy;
using MistriaTogether.Relay.Logging;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Models;
using MistriaTogether.Relay.Networking;
using MistriaTogether.Relay.Status;
using MistriaTogether.Relay.Steam;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay;

static class Program
{
    const int DefaultPort = 7777;

    internal static async Task<int> Main(string[] args)
    {
        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
        {
            RelayLogger.Error($"[MT] Crashed: {(e.ExceptionObject as Exception)?.GetType().Name ?? "unknown error"}.");
            RelayLogger.FileOnly(e.ExceptionObject.ToString() ?? "");
        };
        bool noArgs = args.Length == 0;
        string firstArg = noArgs ? "" : args[0].ToLowerInvariant();
        if (firstArg is "help" or "-h" or "--help" or "/?")
        {
            PrintUsage();
            return 0;
        }

        if (UpdateCli.IsMode(firstArg))
            return UpdateCli.Run(firstArg, args[1..], Console.Out, Console.Error);

        bool firstIsFlag = !noArgs && args[0].StartsWith('-');
        string mode = (noArgs || firstIsFlag) ? "auto" : args[0].ToLowerInvariant();
        string? explicitDir = null;
        string? instanceId = null;
        string? connectHost = null;
        string? joinCode = null;
        int port = DefaultPort;
        int? portOverride = null; // an explicit --port wins over the port in mp_control.json (like --code)
        bool hostSteam = false;
        string? gameDir = null;
        ulong? partner = null;
        uint appId = SteamWire.GameAppId;

        for (int i = firstIsFlag ? 0 : 1; i < args.Length; i++)
        {
            if (args[i] == "--port" && i + 1 < args.Length)
            {
                if (!int.TryParse(args[++i], out var p) || p is < 1 or > 65535)
                    return Err($"--port needs a number from 1 to 65535, got '{args[i]}'.");
                portOverride = port = p;
            }
            else if (args[i] == "--dir" && i + 1 < args.Length)
                explicitDir = args[++i];
            else if (args[i] == "--code" && i + 1 < args.Length)
                joinCode = args[++i];
            else if (args[i] == "--instance" && i + 1 < args.Length)
                instanceId = args[++i];
            else if (args[i] is UpdateRestart.Flag or UpdateRestart.RenamedFlag && i + 1 < args.Length)
                i++; // read below (UpdateRestart.NonceOf); its value must not be taken for a host name
            else if (args[i] == "--steam")
                hostSteam = true;
            else if (args[i] == "--game-dir" && i + 1 < args.Length)
                gameDir = args[++i];
            else if (args[i] == "--partner")
            {
                if (i + 1 >= args.Length || !ulong.TryParse(args[++i], out var id) || id == 0)
                    return Err("--partner needs a SteamID64, digits only (e.g. 76561198000000000).");
                partner = id;
            }
            else if (args[i] == "--appid")
            {
                if (i + 1 >= args.Length || !uint.TryParse(args[++i], out var app) || app == 0)
                    return Err("--appid needs an app number (e.g. 480).");
                appId = app;
            }
            else if (mode == "join" && connectHost is null && !args[i].StartsWith('-'))
                connectHost = args[i];
        }

        var steamOptions = new SteamOptions(gameDir, partner, appId);
        if (mode == "steam-probe")
            return await SteamProbe.RunAsync(steamOptions, Console.Out);
        if (mode == "steam-exports")
            return SteamExports.Run(steamOptions, Console.Out);
        // "join" without an address, or "join steam", goes over Steam.
        if (mode == "join" && connectHost is null)
            connectHost = RelayControl.SteamAddress;

        string mpDir = explicitDir ?? (instanceId is not null
            ? RelayDirectories.InstanceDir(instanceId)
            : RelayDirectories.ResolveMpDir());
        RelayLogger.AttachFile(mpDir);
        // One relay per game folder. A second one (autostart plus a double-click) would fight over the same files
        // and be turned away by the host as "session full"; it leaves quietly instead.
        // A relay that was just replaced by an update waits for the old one to let go of the folder.
        var restartNonce = UpdateRestart.NonceOf(args);
        var handoffNonce = restartNonce ?? UpdateRestart.RenamedNonceOf(args); // after an update or after the rename: the one that started us waits for restart_ok
        var instance = InstanceLock.Acquire(mpDir, handoffNonce is null ? TimeSpan.Zero : TimeSpan.FromSeconds(15));
        if (instance is null)
        {
            RelayLogger.Info($"[MT] A relay is already running for {mpDir}; exiting.");
            return 0;
        }
        Directory.CreateDirectory(mpDir);
        RelayFileStore.CleanupTemporaryFiles(mpDir);
        // The install journal and the installed counter live next to the exe, not in the game's data folder: that keeps a faulty mod from damaging them by mistake.
        // It is no wall against a malicious mod: GML reaches outside the data folder with "<data folder>/../.." (lab 2026-12-09, tests/lab/runs/2026-12-09-553-sandbox.md).
        // What decides is what the relay checks (signature, own paths, own counter); a mod in the game runs with all rights of the user.
        var update = UpdateKit.For(mpDir, UpdateKeys.Public, safeDir: Environment.ProcessPath is { } own && UpdateInstaller.IsRelayExe(own)
            ? Path.Combine(Path.GetDirectoryName(own)!, "update") : null);
        // First actions after the lock, before anything new can fail: restart_ok, and (after an update only) the install is final.
        if (handoffNonce is not null)
        {
            UpdateRestart.WriteOk(update.Store, handoffNonce);
            if (restartNonce is not null)
                UpdateInstaller.MarkDone(update.Store);
            RelayLogger.Info($"[UPDATE] restart_ok written (relay {(restartNonce is not null ? "restarted after an update" : "handed over after the rename")}, seq {update.Store.InstalledSeq}).");
        }
        string outPath = Path.Combine(mpDir, "out.json");
        string remotePath = Path.Combine(mpDir, "remote.json");

        using var cts = new CancellationTokenSource();
        Console.CancelKeyPress += (_, e) => { e.Cancel = true; cts.Cancel(); };
        Console.WriteLine("┌─ Mistria Together Relay ─────────────────────────────────┐");
        Console.WriteLine($"│  mode : {mode,-51}│");
        Console.WriteLine($"│  port : {port,-51}│");
        Console.WriteLine($"│  dir  : {mpDir,-51}│");
        Console.WriteLine("└──────────────────────────────────────────────────────────┘");
        Console.WriteLine();
        RelayLogger.FileOnly($"[MT] Relay started: mode {mode}, port {port}, dir {mpDir}, pid {Environment.ProcessId}.");

        var reporter = new StatusReporter(mpDir);
        var statusTask = Task.Run(() => reporter.RunAsync(cts.Token), cts.Token);
        var crash = new CrashReporter(mpDir);
        var crashTask = Task.Run(() => crash.RunAsync(cts.Token), cts.Token);
        var diag = new DiagReporter(mpDir, relayVersion: () => update?.Store?.Installed?.Version is { Length: > 0 } v ? v : $"seq {update?.Store?.InstalledSeq ?? 0}", cliCode: joinCode, envProbe: OperatingSystem.IsWindows() ? new WindowsEnvProbe() : null);
        var diagTask = Task.Run(() => diag.RunAsync(cts.Token), cts.Token);
        var (service, installer, exePath) = StartUpdates(update, mpDir, gameDir, restartNonce is not null);
        var serviceTask = service is null ? Task.CompletedTask : Task.Run(async () =>
        {
            await service.RunAsync(cts.Token);
            if (service.RestartWanted)
                cts.Cancel(); // ends the relay; the restart follows below
        });
        // Updates from GitHub releases where the relay can install them; the host's offer stays as fallback.
        var gitHubTask = service is null ? Task.CompletedTask : Task.Run(() => new GitHubUpdates(update.Store, update.Key).RunAsync(cts.Token));
        // Mod data of the 4.x folder, rename to the new exe names, autostart care: in the background, every failure caught inside.
        var (upkeep, renamer) = StartUpkeep(update, mpDir, gameDir, exePath ?? Environment.ProcessPath, restartNonce is null && handoffNonce is null, diag);
        var upkeepTask = Task.Run(async () =>
        {
            await upkeep.RunAsync(cts.Token);
            if (upkeep.RenameReady is not null)
                cts.Cancel(); // ends the relay; the handover follows below
        });
        // Started by hand, Steam runs as long as the relay does; in auto mode it follows the game (SteamSetup.GameAlive).
        RelayHost NewHost(int hostPort, string code, IPeerListener? steam) =>
            new(portOverride ?? hostPort, mpDir, outPath, remotePath, reporter, joinCode ?? code, steam, crash, update);
        IPeerListener HostSteam(bool handStarted) => SteamSetup.Host(steamOptions, mpDir, handStarted ? () => true : SteamSetup.GameAlive(mpDir));
        // In auto mode the Steam box of the game opens and closes this door without restarting the host (UDP peers stay).
        SteamDoor? door = null;
        RelayClient NewClient(string hostName, int clientPort, string code, bool handStarted) =>
            hostName.Equals(RelayControl.SteamAddress, StringComparison.OrdinalIgnoreCase)
                ? new RelayClient(hostName, portOverride ?? clientPort, mpDir, outPath, remotePath, reporter, joinCode ?? code,
                    SteamSetup.Client(steamOptions, RelayProtocol.KeyFor(joinCode ?? code), mpDir, handStarted ? () => true : SteamSetup.GameAlive(mpDir)), crash, update, diag: diag)
                : new RelayClient(hostName, portOverride ?? clientPort, mpDir, outPath, remotePath, reporter, joinCode ?? code, null, crash, update, diag: diag);
        // The invitation the guest was shown (host, token) lives here, not in a file; the game names it by number.
        var invites = new InviteStore();
        var waitAlive = SteamSetup.GameAlive(mpDir);
        Task<int> NewInvitedClient(long invite, int clientPort, string code, CancellationToken token)
        {
            if (invites.Get(invite) is not { } entry)
            {
                // Ten minutes passed or the relay restarted: the game's status row says so, instead of a join to nobody in particular.
                RelayLogger.Error("[STEAM] That invitation ran out before the join started.");
                reporter.Set("error", "join", 0, "invite_expired");
                return Task.FromResult(0);
            }
            // Invited by a friend: the host is the one who sent it; their token is the key, the code only if there is none.
            return new RelayClient(RelayControl.SteamAddress, portOverride ?? clientPort, mpDir, outPath, remotePath, reporter, joinCode ?? code,
                SteamSetup.Client(steamOptions with { Partner = entry.Host }, RelayProtocol.KeyFor(entry.Token ?? joinCode ?? code), mpDir, waitAlive,
                    spareKey: entry.Token is null ? null : RelayProtocol.KeyFor(joinCode ?? code)), crash, update, tokenKey: entry.Token is not null, diag: diag).RunAsync(token);
        }
        var auto = new AutoRelay(port, mpDir, remotePath, reporter, ReadControlAsync,
            (modePort, code, steam, token) =>
            {
                door = new SteamDoor(() => HostSteam(false), steam);
                return NewHost(modePort, code, door).RunAsync(token);
            },
            (hostName, modePort, code, token) => NewClient(hostName, modePort, code, false).RunAsync(token),
            open => door?.Set(open),
            token => new SteamInviteListener(SteamSetup.Runtime(steamOptions, waitAlive), mpDir, invites, reporter).RunAsync(token),
            NewInvitedClient,
            // What the update door uses while the title has the role off: the session as it really ran (--port/--code win, as above).
            last => UpdateDoor.Remember(update.Store, last with { Port = portOverride ?? last.Port, Code = joinCode ?? last.Code }),
            new UpdateDoor(update).RunAsync, new GameProbe(mpDir, () => GameLocator.Find(gameDir)));

        int exitCode = 0;
        bool errored = false;
        try
        {
            exitCode = mode switch
            {
                "auto" => await auto.RunAsync(cts.Token),
                "host" => await NewHost(port, "", hostSteam ? HostSteam(true) : null).RunAsync(cts.Token),
                "join" => await NewClient(connectHost!, port, "", true).RunAsync(cts.Token),
                _ => Err($"Unknown mode '{mode}'."),
            };
        }
        catch (OperationCanceledException) { }
        catch (Exception ex) { errored = true; exitCode = 1; RelayLogger.Error($"Fatal: {ex.Message}"); RelayLogger.FileOnly(ex.ToString()); }
        finally
        {
            try
            {
                File.Delete(remotePath);
            }
            catch { }
            cts.Cancel();
            try
            {
                await Task.WhenAll(statusTask, crashTask, diagTask, serviceTask, gitHubTask, upkeepTask);
            }
            catch { }
            reporter.TryDelete();
            RelayLogger.Info("[MT] Stopped.");
        }

        if (noArgs && errored)
        {
            Console.WriteLine();
            Console.WriteLine("Press any key to close…");
            try
            {
                Console.ReadKey(true);
            }
            catch { }
        }
        if (service?.RestartWanted == true && installer is not null && exePath is not null)
        {
            instance.Dispose(); // the new relay needs the folder
            if (upkeep.RenameReady is { } ready && renamer is not null)
                renamer.Undo(ready); // the update replaces the old-named exe; a prepared copy of the old one must not be left behind
            return await RestartAfterUpdateAsync(update.Store, installer, exePath, args);
        }
        instance.Dispose();
        if (upkeep.RenameReady is { } plan && renamer is not null)
        {
            if (await renamer.HandoffAsync(plan, args))
                return 0;
            // Back to the old name: the same exe again, with the handover flag (so no "update installed" hint).
            try
            {
                UpdateRestart.Start(plan.OldExe, args, UpdateRestart.NewNonce(), UpdateRestart.RenamedFlag);
            }
            catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException)
            {
                RelayLogger.Error($"[MT] could not start the relay again after a failed rename: {ex.Message}");
                return 1;
            }
            return 1;
        }
        return exitCode;
    }

    /// <summary>The background upkeep. The rename only where it can work: Windows and a 4.x file name; the care only under the new one.</summary>
    static (Upkeep Upkeep, SelfRename? Rename) StartUpkeep(UpdateKit kit, string mpDir, string? gameDir, string? exe, bool plainStart, DiagReporter diag)
    {
        IAutostart? autostart = OperatingSystem.IsWindows() ? new WindowsAutostart() : null;
        var rename = autostart is null ? null : new SelfRename(kit.Store, autostart);
        var upkeep = new Upkeep(mpDir, kit.Store, new GameProbe(mpDir, () => GameLocator.Find(gameDir)), exe ?? "", plainStart, autostart, rename, note: diag.ReportState,
            modVersion: () => GameLocator.Find(gameDir) is { } game ? UpdateInstaller.ModVersionOf(game) : null);
        return (upkeep, rename);
    }

    /// <summary>
    /// The update service, only where it can work: Windows, a key built in, and this process is mt-relay.exe or mt-relay-mit-Fenster.exe (never "dotnet").
    /// Logs one line saying what it found, so the first real update starts from known paths.
    /// </summary>
    static (UpdateService? Service, UpdateInstaller? Installer, string? ExePath) StartUpdates(UpdateKit kit, string mpDir, string? gameDir, bool restarted)
    {
        var exe = Environment.ProcessPath;
        if (!OperatingSystem.IsWindows() || exe is null || UpdateKeys.Public is null
            || !UpdateInstaller.IsRelayExe(exe))
        {
            RelayLogger.Info($"[UPDATE] installing is off here (bundles are still passed on); key {(UpdateKeys.Public is null ? "missing" : "built in")}.");
            return (null, null, null);
        }
        var momi = new MomiRunner(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MistriaMultiplayer", "momi"));
        var probe = new GameProbe(mpDir, () => GameLocator.Find(gameDir));
        var installer = new UpdateInstaller(kit.Store, kit.Key, () => GameLocator.Find(gameDir), exe, probe, momi);
        var notice = new UpdateNotice(new WindowsDesktopNotice(), probe.Running);
        kit.Store.StatusWritten = notice.OnStatus;
        if (restarted)
            notice.OnRestarted(kit.Store.Status);
        RelayLogger.Info($"[UPDATE] ready: key {Convert.ToHexString(UpdateKeys.Public)[..8]}, exe {exe}, game {GameLocator.Find(gameDir) ?? "not found"}, seq {kit.Store.InstalledSeq}.");
        return (new UpdateService(kit.Store, installer, probe, ext: new ExtPackage(kit.Store, () => GameLocator.Find(gameDir), probe, momi)), installer, exe);
    }

    /// <summary>
    /// Starts the new relay and waits for its restart_ok. Without it the new process is ended by its process object (never by name),
    /// the old exe and mod come back, and the old relay starts again.
    /// </summary>
    static async Task<int> RestartAfterUpdateAsync(UpdateStore store, UpdateInstaller installer, string exePath, string[] args)
    {
        RelayLogger.Info("[UPDATE] restarting with the new relay.");
        var nonce = UpdateRestart.NewNonce();
        System.Diagnostics.Process? child = null;
        try
        {
            child = UpdateRestart.Start(exePath, args, nonce);
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException) { RelayLogger.Error($"[UPDATE] could not start the new relay: {ex.Message}"); }
        if (child is not null && await UpdateRestart.WaitOkAsync(store, nonce, TimeSpan.FromSeconds(20)))
        {
            RelayLogger.Info("[UPDATE] new relay is up.");
            return 0;
        }
        RelayLogger.Error("[UPDATE] restart_ok missing; going back to the old version.");
        try
        {
            if (child is { HasExited: false })
            {
                child.Kill();
                child.WaitForExit(5000); // the exe stays locked until the process is really gone, and the rollback renames it
            }
        }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        try
        {
            if (await installer.RollBackAfterBadRestartAsync("the new relay did not start", CancellationToken.None) is { } problem)
                RelayLogger.Error("[UPDATE] " + problem);
            UpdateRestart.Start(exePath, args, UpdateRestart.NewNonce());
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.ComponentModel.Win32Exception or InvalidOperationException)
        {
            RelayLogger.Error($"[UPDATE] rollback after a bad restart failed: {ex.Message}");
            return 1;
        }
        return 1;
    }

    static async Task<RelayControl?> ReadControlAsync(string path, CancellationToken ct)
    {
        for (int attempt = 0; attempt < 6; attempt++)
        {
            try
            {
                await using var fs = new FileStream(path, FileMode.Open, FileAccess.Read,
                    FileShare.ReadWrite | FileShare.Delete);
                return await JsonSerializer.DeserializeAsync<RelayControl>(fs, cancellationToken: ct);
            }
            catch (FileNotFoundException) { return null; }
            catch (DirectoryNotFoundException) { return null; }
            catch (JsonException) { return null; }
            catch (InvalidOperationException) { return null; }
            catch (IOException) { await Task.Delay(15, ct); }
            catch (UnauthorizedAccessException) { await Task.Delay(15, ct); }
        }
        return null;
    }

    static void PrintUsage()
    {
        Console.WriteLine("Usage:");
        Console.WriteLine("  mt-relay");
        Console.WriteLine("  mt-relay auto [--port N] [--dir <path>] [--code <c>]");
        Console.WriteLine("  mt-relay host [--port N] [--dir <path>] [--code <c>] [--steam]");
        Console.WriteLine("  mt-relay join [<ip>|steam] [--port N] [--dir <path>] [--code <c>]");
        Console.WriteLine("  mt-relay steam-probe [--appid 480] [--partner <steamid64>] [--game-dir <path>]");
        Console.WriteLine("  mt-relay steam-exports [--game-dir <path>]");
        Console.WriteLine("  mt-relay update-keygen | update-pack | update-verify   (publisher side, see tools/publish-update.sh)");
        Console.WriteLine();
        Console.WriteLine("--code <c>   : join code both sides must share; overrides join_code in mp_control.json");
        Console.WriteLine("--steam      : the host also takes friends over Steam (next to the UDP port)");
        Console.WriteLine("join         : without an address, or with 'steam', connects to the friend who is playing the game");
        Console.WriteLine("--game-dir   : folder of Fields of Mistria (its Steam library is used; found by itself in the usual places)");
        Console.WriteLine("--partner    : only this Steam account (SteamID64) may play with you");
        Console.WriteLine("steam-probe  : checks Steam between two PCs without the game (docs/STEAM-TEST.md)");
        Console.WriteLine("steam-exports: checks the game's Steam library for the functions the relay needs, without starting Steam");
        Console.WriteLine();
        Console.WriteLine("Default port : " + DefaultPort);
    }

    static int Err(string message)
    {
        Console.Error.WriteLine("Error: " + message);
        PrintUsage();
        return 1;
    }
}
