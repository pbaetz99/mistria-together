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
