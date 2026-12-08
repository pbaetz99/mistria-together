using System.Diagnostics;
using System.Text.RegularExpressions;
using MistriaTogether.Relay.Steam;

namespace MistriaTogether.Relay.Update;

/// <summary>Whether the game is running. Reading only; nothing here ever ends a process.</summary>
public interface IGameProbe
{
    bool Running();
}

/// <summary>
/// Where Fields of Mistria is installed: a translation of Find-GameDir in tools/windows/Common.ps1 (Steam folder, libraryfolders.vdf,
/// appmanifest_2142790.acf). Looked up again for every install, never trusted from an earlier run.
/// </summary>
public static partial class GameLocator
{
    public const string AppId = "2142790";

    /// <summary>The game folder: the explicit one when it exists, else the Steam library that holds the game's app manifest. Null when not found.</summary>
    public static string? Find(string? explicitDir, IEnumerable<string> steamRoots)
    {
        if (!string.IsNullOrWhiteSpace(explicitDir))
            return Directory.Exists(explicitDir) ? Path.GetFullPath(explicitDir) : null;
        var libraries = new List<string>();
        foreach (var root in steamRoots)
        {
            libraries.Add(root);
            libraries.AddRange(SteamLibrary.LibraryFolders(Path.Combine(root, "steamapps", "libraryfolders.vdf")));
        }
        foreach (var library in libraries.Distinct())
        {
            var apps = Path.Combine(library, "steamapps");
            string text;
            try
            {
                text = File.ReadAllText(Path.Combine(apps, $"appmanifest_{AppId}.acf"));
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { continue; }
            var dir = InstallDir().Match(text) is { Success: true } m ? m.Groups[1].Value : SteamLibrary.GameFolderName;
            var game = Path.Combine(apps, "common", dir);
            if (Directory.Exists(game))
                return game;
        }
        return null;
    }

    public static string? Find(string? explicitDir) =>
        Find(explicitDir ?? Environment.GetEnvironmentVariable("MOMI_GAME_DIR"), SteamLibrary.DefaultSteamRoots());

    [GeneratedRegex("\"installdir\"\\s+\"([^\"\\\\/]+)\"")]
    private static partial Regex InstallDir();
}

/// <summary>The real probe: a process named FieldsOfMistria*, or the game's own files in the mp folder written within the last 30 s.</summary>
public sealed class GameProbe(string mpDir) : IGameProbe
{
    readonly Func<bool> _files = SteamSetup.GameAlive(mpDir);

    public bool Running()
    {
        if (_files())
            return true;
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
}
