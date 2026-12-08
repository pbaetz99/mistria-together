using System.Diagnostics;

namespace MistriaTogether.Relay.Diag;

/// <summary>The raw values of the laptop state, as read; <see cref="DiagReporter"/> lets only fixed words and digits through. Null = not readable.</summary>
public readonly record struct EnvRaw(string? Sac, string? Av, string? Build);

public interface IEnvProbe
{
    EnvRaw Read();
}

/// <summary>
/// Windows only: Smart App Control (registry), virus protection (Security Center), Windows build. Names of products are read here to
/// tell Defender from others and are never kept.
/// </summary>
public sealed class WindowsEnvProbe : IEnvProbe
{
    const string Script = "Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct | ForEach-Object { $_.displayName + [char]9 + $_.productState }";

    public EnvRaw Read() => new(Safe(ReadSac), Safe(ReadAv), Safe(() => Environment.OSVersion.Version.Build.ToString()));

    static string? Safe(Func<string?> read)
    {
        try { return read(); }
        catch (Exception) { return null; } // one unreadable value must not hide the other two
    }

    static string? ReadSac()
    {
        if (!OperatingSystem.IsWindows())
            return null;
        using var key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\CI\Policy");
        return key?.GetValue("VerifiedAndReputablePolicyState")?.ToString();
    }

    static string? ReadAv()
    {
        try
        {
            using var p = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe"), ["-NoProfile", "-NonInteractive", "-Command", Script])
            { RedirectStandardOutput = true, UseShellExecute = false, CreateNoWindow = true });
            if (p is null)
                return null;
            var output = p.StandardOutput.ReadToEndAsync();
            if (!p.WaitForExit(5_000))
            {
                p.Kill();
                return null;
            }
            return p.ExitCode == 0 ? ClassifyAv(output.Result) : null;
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException or IOException)
        {
            return null;
        }
    }

    /// <summary>Lines "name TAB productState". Active = state bits 0xF000 equal 0x1000. Any active product besides Defender = "fremd"; else Defender active = "defender"; else "keiner".</summary>
    public static string ClassifyAv(string output)
    {
        var defender = false;
        foreach (var line in output.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            var parts = line.TrimEnd('\r').Split('\t');
            if (parts.Length != 2 || !long.TryParse(parts[1], out var state) || (state & 0xF000) != 0x1000)
                continue;
            if (!parts[0].StartsWith("Windows Defender", StringComparison.OrdinalIgnoreCase) && !parts[0].StartsWith("Microsoft Defender", StringComparison.OrdinalIgnoreCase))
                return "fremd";
            defender = true;
        }
        return defender ? "defender" : "keiner";
    }
}
