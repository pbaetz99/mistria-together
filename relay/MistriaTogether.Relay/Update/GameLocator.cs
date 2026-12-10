using System.Diagnostics;
using System.Text.RegularExpressions;
using MistriaTogether.Relay.Legacy;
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

/// <summary>
/// A process named FieldsOfMistri* (Windows; on Linux /proc cuts the name to 15 characters) whose exe lies in the game folder: a lab copy of
/// the game elsewhere on the PC is not "the game is running" (it closed the update door, a download stopped at 50 %). Reading only, never ends one.
/// </summary>
public static class GameProcess
{
    public static bool Running(string? gameDir)
    {
        foreach (var process in Process.GetProcesses())
            using (process)
                try
                {
                    if (!process.ProcessName.StartsWith("FieldsOfMistri", StringComparison.OrdinalIgnoreCase))
                        continue;
                    // No game folder to compare with, or an exe path that cannot be read: it counts. Better to wait than to update under a running game.
                    if (gameDir is null || ExeOf(process) is not { } exe || IsInside(exe, gameDir))
                        return true;
                }
                catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception) { } // ended while we looked: not the game
        return false;
    }

    /// <summary>Whether <paramref name="exe"/> lies in <paramref name="gameDir"/> or below it (compared as full paths; the folder "Fields of Mistria lab" is not inside "Fields of Mistria").</summary>
    public static bool IsInside(string exe, string gameDir)
    {
        if (RelayExeNames.FullPath(exe) is not { } file || RelayExeNames.FullPath(gameDir) is not { } dir)
            return false;
        (file, dir) = (Resolved(file), Resolved(dir)); // /proc and the process list give the real path, a Steam library on another disk is often reached through a link
        var root = Path.TrimEndingDirectorySeparator(dir) + Path.DirectorySeparatorChar;
        return file.StartsWith(root, OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal);
    }

    /// <summary>The path with every link on the way (a symbolic link, a junction) replaced by its target; an unreadable part stays as it is.</summary>
    static string Resolved(string path)
    {
        var current = Path.GetPathRoot(path) ?? "";
        foreach (var part in path[current.Length..].Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, part);
            try
            {
                FileSystemInfo info = Directory.Exists(current) ? new DirectoryInfo(current) : new FileInfo(current);
                if (info.LinkTarget is not null && info.ResolveLinkTarget(true) is { } target)
                    current = target.FullName;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
        }
        return current;
    }

    static string? ExeOf(Process process)
    {
        try
        {
            return OperatingSystem.IsLinux() ? File.ResolveLinkTarget($"/proc/{process.Id}/exe", false)?.FullName : process.MainModule?.FileName;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or NotSupportedException or InvalidOperationException or System.ComponentModel.Win32Exception) { return null; }
    }
}

/// <summary>The real probe: a game process from the game's own folder, or the game's own files in the mp folder written within the last 30 s.</summary>
public sealed class GameProbe(string mpDir, Func<string?>? findGame = null) : IGameProbe
{
    readonly Func<bool> _files = SteamSetup.GameAlive(mpDir);

    public bool Running() => _files() || GameProcess.Running(findGame?.Invoke());
}
