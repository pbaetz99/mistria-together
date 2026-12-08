namespace MistriaTogether.Relay.Diag;

/// <summary>The raw values of the laptop state, as read; <see cref="DiagReporter"/> lets only fixed words and digits through. Null = not readable.</summary>
public readonly record struct EnvRaw(string? Sac, string? Av, string? Build);

public interface IEnvProbe
{
    EnvRaw Read();
}

/// <summary>
/// Windows only: Smart App Control (registry) and Windows build. Virus protection stays unknown (null): asking the Security Center
/// needs a hidden PowerShell child of an unsigned autostart relay, which security software flags; not run on Windows yet.
/// </summary>
public sealed class WindowsEnvProbe : IEnvProbe
{
    public EnvRaw Read() => new(Safe(ReadSac), null, Safe(() => Environment.OSVersion.Version.Build.ToString()));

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
}
