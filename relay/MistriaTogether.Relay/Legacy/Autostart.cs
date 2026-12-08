using System.Runtime.Versioning;

namespace MistriaTogether.Relay.Legacy;

public sealed record StartupLink(string Path, string Target);

/// <summary>The autostart entries of the current user (nothing machine-wide). A seam: the real one is COM and registry, the tests use a fake.</summary>
public interface IAutostart
{
    IReadOnlyList<StartupLink> Links();

    /// <summary>Points the link at <paramref name="target"/>; throws when it cannot.</summary>
    void Retarget(string link, string target);

    /// <summary>The command lines of HKCU\...\Run.</summary>
    IReadOnlyList<string> RunCommands();
}

public static class AutostartExtensions
{
    /// <summary>
    /// The autostart links to a 4.x relay exe that the relay in <paramref name="dir"/> takes over. Those to its own old exe, and with them
    /// those to a 4.x exe in any other folder: a hand-made link to the unpacked 4.x package would start that old relay at every logon.
    /// Only a relay that the autostart itself starts (a link or a Run value names one of its exes) takes links over; one started by hand
    /// from some other copy must not pull the autostart into its folder, which may be deleted later.
    /// </summary>
    public static List<StartupLink> LinksToOldExe(this IAutostart autostart, string dir)
    {
        var (old, current) = (RelayExeNames.Old.In(dir), RelayExeNames.New.In(dir));
        string[] mine = [old.Main, old.Windowed, current.Main, current.Windowed];
        var links = autostart.Links();
        var startsThisRelay = links.Any(l => RelayExeNames.FullPath(l.Target) is { } full && mine.Contains(full, StringComparer.OrdinalIgnoreCase))
            || autostart.RunCommands().Any(c => mine.Any(m => c.Contains(m, StringComparison.OrdinalIgnoreCase)));
        return startsThisRelay ? links.Where(l => RelayExeNames.Old.Names(l.Target)).ToList() : [];
    }
}

/// <summary>The Startup folder of the user (*.lnk through WScript.Shell, like tools/windows/Common.ps1) and HKCU Run. Only built on Windows.</summary>
[SupportedOSPlatform("windows")]
public sealed class WindowsAutostart : IAutostart
{
    static dynamic Shell() => Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell") ?? throw new PlatformNotSupportedException("WScript.Shell is missing"))!;

    public IReadOnlyList<StartupLink> Links()
    {
        var dir = Environment.GetFolderPath(Environment.SpecialFolder.Startup);
        var result = new List<StartupLink>();
        if (!Directory.Exists(dir))
            return result;
        var shell = Shell();
        foreach (var file in Directory.EnumerateFiles(dir, "*.lnk"))
            try
            {
                var target = (string)shell.CreateShortcut(file).TargetPath;
                if (!string.IsNullOrWhiteSpace(target)) // no file target (store app, installer link): not ours
                    result.Add(new StartupLink(file, target));
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Runtime.InteropServices.COMException or Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { } // not readable: not ours
        return result;
    }

    public void Retarget(string link, string target)
    {
        var shortcut = Shell().CreateShortcut(link);
        shortcut.TargetPath = target;
        shortcut.WorkingDirectory = Path.GetDirectoryName(target);
        shortcut.IconLocation = target + ",0";
        shortcut.Save();
    }

    public IReadOnlyList<string> RunCommands()
    {
        using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run");
        return key is null ? [] : key.GetValueNames().Select(n => key.GetValue(n)?.ToString() ?? "").ToList();
    }
}
