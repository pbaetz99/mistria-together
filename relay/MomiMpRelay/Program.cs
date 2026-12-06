using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using MomiMpRelay.Configuration;
using MomiMpRelay.Crash;
using MomiMpRelay.FileSystem;
using MomiMpRelay.Logging;
using MomiMpRelay.Modes;
using MomiMpRelay.Models;
using MomiMpRelay.Networking;
using MomiMpRelay.Status;
using MomiMpRelay.Steam;

namespace MomiMpRelay;

static class Program
{
    const int DefaultPort = 7777;

    internal static async Task<int> Main(string[] args)
    {
        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
        {
            RelayLogger.Error($"[MOMI-MP] Crashed: {(e.ExceptionObject as Exception)?.GetType().Name ?? "unknown error"}.");
            RelayLogger.FileOnly(e.ExceptionObject.ToString() ?? "");
        };
        bool noArgs = args.Length == 0;
        string firstArg = noArgs ? "" : args[0].ToLowerInvariant();
        if (firstArg is "help" or "-h" or "--help" or "/?")
        {
            PrintUsage();
            return 0;
        }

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
        var instance = AcquireSingleInstance(mpDir);
        if (instance is null)
        {
            RelayLogger.Info($"[MOMI-MP] A relay is already running for {mpDir}; exiting.");
            return 0;
        }
        Directory.CreateDirectory(mpDir);
        RelayFileStore.CleanupTemporaryFiles(mpDir);
        string outPath = Path.Combine(mpDir, "out.json");
        string remotePath = Path.Combine(mpDir, "remote.json");

        using var cts = new CancellationTokenSource();
        Console.CancelKeyPress += (_, e) => { e.Cancel = true; cts.Cancel(); };
        Console.WriteLine("┌─ MOMI Multiplayer Relay ─────────────────────────────────┐");
        Console.WriteLine($"│  mode : {mode,-51}│");
        Console.WriteLine($"│  port : {port,-51}│");
        Console.WriteLine($"│  dir  : {mpDir,-51}│");
        Console.WriteLine("└──────────────────────────────────────────────────────────┘");
        Console.WriteLine();
        RelayLogger.FileOnly($"[MOMI-MP] Relay started: mode {mode}, port {port}, dir {mpDir}, pid {Environment.ProcessId}.");

        var reporter = new StatusReporter(mpDir);
        var statusTask = Task.Run(() => reporter.RunAsync(cts.Token), cts.Token);
        var crash = new CrashReporter(mpDir);
        var crashTask = Task.Run(() => crash.RunAsync(cts.Token), cts.Token);
        // Started by hand, Steam runs as long as the relay does; in auto mode it follows the game (SteamSetup.GameAlive).
        RelayHost NewHost(int hostPort, string code, IPeerListener? steam) =>
            new(portOverride ?? hostPort, mpDir, outPath, remotePath, reporter, joinCode ?? code, steam, crash);
        IPeerListener HostSteam(bool handStarted) => SteamSetup.Host(steamOptions, mpDir, handStarted ? () => true : SteamSetup.GameAlive(mpDir));
        // In auto mode the Steam box of the game opens and closes this door without restarting the host (UDP peers stay).
        SteamDoor? door = null;
        RelayClient NewClient(string hostName, int clientPort, string code, bool handStarted) =>
            hostName.Equals(RelayControl.SteamAddress, StringComparison.OrdinalIgnoreCase)
                ? new RelayClient(hostName, portOverride ?? clientPort, mpDir, outPath, remotePath, reporter, joinCode ?? code,
                    SteamSetup.Client(steamOptions, RelayProtocol.KeyFor(joinCode ?? code), mpDir, handStarted ? () => true : SteamSetup.GameAlive(mpDir)), crash)
                : new RelayClient(hostName, portOverride ?? clientPort, mpDir, outPath, remotePath, reporter, joinCode ?? code, null, crash);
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
                    spareKey: entry.Token is null ? null : RelayProtocol.KeyFor(joinCode ?? code)), crash).RunAsync(token);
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
            NewInvitedClient);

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
                await Task.WhenAll(statusTask, crashTask);
            }
            catch { }
            reporter.TryDelete();
            RelayLogger.Info("[MOMI-MP] Stopped.");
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
        GC.KeepAlive(instance); // held until the process ends
        return exitCode;
    }

    /// <summary>
    /// A named mutex per relay folder (so lab instances and tests with their own --dir still run side by side).
    /// Taken on the main thread before the first await; null when another relay holds it.
    /// </summary>
    static Mutex? AcquireSingleInstance(string mpDir)
    {
        var path = Path.GetFullPath(mpDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        if (OperatingSystem.IsWindows())
            path = path.ToUpperInvariant();
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(path)))[..16];
        var mutex = new Mutex(false, @"Global\MomiMpRelay-" + hash);
        try
        {
            if (mutex.WaitOne(0))
                return mutex;
        }
        catch (AbandonedMutexException) { return mutex; } // the previous relay ended without letting go
        mutex.Dispose();
        return null;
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
        Console.WriteLine("  MomiMpRelay");
        Console.WriteLine("  MomiMpRelay auto [--port N] [--dir <path>] [--code <c>]");
        Console.WriteLine("  MomiMpRelay host [--port N] [--dir <path>] [--code <c>] [--steam]");
        Console.WriteLine("  MomiMpRelay join [<ip>|steam] [--port N] [--dir <path>] [--code <c>]");
        Console.WriteLine("  MomiMpRelay steam-probe [--appid 480] [--partner <steamid64>] [--game-dir <path>]");
        Console.WriteLine("  MomiMpRelay steam-exports [--game-dir <path>]");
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
