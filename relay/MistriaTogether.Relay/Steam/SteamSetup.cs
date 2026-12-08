using System.Diagnostics;
using MistriaTogether.Relay.Networking;

namespace MistriaTogether.Relay.Steam;

/// <summary>What the command line says about Steam.</summary>
public sealed record SteamOptions(string? GameDir = null, ulong? Partner = null, uint AppId = SteamWire.GameAppId);

/// <summary>Puts the Steam pieces together; the one place that knows the real library and the game's files.</summary>
public static class SteamSetup
{
    static readonly TimeSpan FreshOutJson = TimeSpan.FromSeconds(30);

    /// <summary>Steam is only started while the game is running: its out.json, mp_control.json or mp_alive (role off, Steam box on) was written lately.</summary>
    public static Func<bool> GameAlive(string mpDir) => () =>
        new[] { "out.json", "mp_control.json", "mp_alive" }.Any(name =>
            DateTime.UtcNow - File.GetLastWriteTimeUtc(Path.Combine(mpDir, name)) < FreshOutJson);

    /// <summary>A process named FieldsOfMistri* (Windows, and /proc on Linux, where the name is cut to 15 characters). Reading only, never ends one.</summary>
    public static bool GameProcessRunning()
    {
        foreach (var process in Process.GetProcesses())
            using (process)
                try
                {
                    if (process.ProcessName.StartsWith("FieldsOfMistri", StringComparison.OrdinalIgnoreCase))
                        return true;
                }
                catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { } // ended while we looked: not the game
        return false;
    }

    public static string LibraryPath(SteamOptions options) =>
        SteamLibrary.FindLibrary(options.GameDir ?? Environment.GetEnvironmentVariable("MOMI_GAME_DIR"),
            AppContext.BaseDirectory, SteamLibrary.DefaultSteamRoots())
        ?? throw new IOException($"Cannot find the game's Steam library ({SteamLibrary.FileName}). Start the relay with --game-dir <folder of Fields of Mistria>.");

    /// <summary>Not started yet: Steam is only touched when the runtime is first asked for it.</summary>
    public static SteamRuntime Runtime(SteamOptions options, Func<bool> gameAlive) =>
        new(() => SteamworksApi.Create(LibraryPath(options), options.AppId), gameAlive, gameProcess: GameProcessRunning);

    public static IPeerListener Host(SteamOptions options, string mpDir, Func<bool> gameAlive) =>
        new SteamHostListener(Runtime(options, gameAlive), options.Partner, invites: new SteamInviteHost(mpDir));

    public static IClientTransport Client(SteamOptions options, string key, string mpDir, Func<bool> gameAlive, string? spareKey = null) =>
        new SteamClientTransport(Runtime(options, gameAlive), key, new HashSet<uint> { SteamWire.GameAppId }, options.Partner,
            pin: new SteamPartnerPin(mpDir), spareKey: spareKey);
}
