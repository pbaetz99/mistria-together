using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

namespace MistriaTogether.Relay.Steam;

/// <summary>
/// Finds the game's own Steam library (never shipped with the relay), and tells it which app to run as. Nothing here talks to Steam.
/// </summary>
static partial class SteamLibrary
{
    public const string GameFolderName = "Fields of Mistria";
    public static string FileName => OperatingSystem.IsWindows() ? "steam_api64.dll" : "libsteam_api.so";

    /// <summary>
    /// The game folder (the one holding the Steam library): the explicit one, the relay's own folder and its parents, then
    /// every Steam library folder. Null when none has the library.
    /// </summary>
    public static string? FindLibrary(string? explicitDir, string? exeDir, IEnumerable<string> steamRoots)
    {
        var candidates = new List<string>();
        if (!string.IsNullOrWhiteSpace(explicitDir))
            candidates.Add(explicitDir);
        for (var dir = exeDir; dir is not null && candidates.Count < 8; dir = Path.GetDirectoryName(dir))
            candidates.Add(dir);
        foreach (var root in steamRoots)
        {
            candidates.Add(Path.Combine(root, "steamapps", "common", GameFolderName));
            foreach (var library in LibraryFolders(Path.Combine(root, "steamapps", "libraryfolders.vdf")))
                candidates.Add(Path.Combine(library, "steamapps", "common", GameFolderName));
        }
        return candidates.Select(dir => Path.Combine(dir, FileName)).FirstOrDefault(File.Exists);
    }

    /// <summary>The usual Steam install folders of this machine.</summary>
    public static IEnumerable<string> DefaultSteamRoots()
    {
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (OperatingSystem.IsWindows())
        {
            if (SteamPathFromRegistry() is { } fromRegistry)
                yield return fromRegistry;
            foreach (var variable in new[] { "ProgramFiles(x86)", "ProgramFiles" })
                if (Environment.GetEnvironmentVariable(variable) is { Length: > 0 } programs)
                    yield return Path.Combine(programs, "Steam");
        }
        else
        {
            yield return Path.Combine(home, ".local", "share", "Steam");
            yield return Path.Combine(home, ".steam", "steam");
            yield return Path.Combine(home, ".var", "app", "com.valvesoftware.Steam", ".local", "share", "Steam");
        }
    }

    /// <summary>Where Steam says it is installed (HKCU\Software\Valve\Steam\SteamPath); null when not set.</summary>
    [System.Runtime.Versioning.SupportedOSPlatform("windows")]
    static string? SteamPathFromRegistry()
    {
        try
        {
            using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam");
            return key?.GetValue("SteamPath") is string { Length: > 0 } path ? path.Replace('/', '\\') : null;
        }
        catch (Exception ex) when (ex is System.Security.SecurityException or UnauthorizedAccessException or IOException) { return null; }
    }

    /// <summary>The extra library folders listed in Steam's libraryfolders.vdf ("path" lines); empty when unreadable.</summary>
    public static IEnumerable<string> LibraryFolders(string vdfPath)
    {
        string text;
        try
        {
            text = File.ReadAllText(vdfPath);
        }
        catch (Exception) { yield break; }
        foreach (Match match in PathLine().Matches(text))
            yield return match.Groups[1].Value.Replace(@"\\", @"\");
    }

    [GeneratedRegex("\"path\"\\s+\"([^\"]+)\"")]
    private static partial Regex PathLine();

    /// <summary>
    /// The app Steam shows us as running. Read from the environment by the library at init; Steam only needs it when the
    /// process was not started by Steam itself.
    /// </summary>
    public static void SetAppId(uint appId)
    {
        var text = appId.ToString();
        foreach (var name in new[] { "SteamAppId", "SteamGameId" })
        {
            Environment.SetEnvironmentVariable(name, text);
            // The native library reads the C runtime's copy of the environment, which .NET does not update.
            if (OperatingSystem.IsWindows())
                _putenv_s(name, text);
            else
                setenv(name, text, 1);
        }
    }

    [DllImport("ucrtbase.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int _putenv_s(string name, string value);

    [DllImport("libc", CallingConvention = CallingConvention.Cdecl)]
    static extern int setenv(string name, string value, int overwrite);
}
