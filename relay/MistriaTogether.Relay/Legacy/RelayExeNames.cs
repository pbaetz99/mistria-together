namespace MistriaTogether.Relay.Legacy;

/// <summary>
/// The two exe name families a relay can run under: the 4.x names (until the relay renames itself, or on a machine where it
/// could not) and the Mistria Together names. Every file operation of the installer takes the family from the exe it works for.
/// </summary>
public sealed record RelayExeNames(string Main, string Windowed)
{
    public static readonly RelayExeNames Old = new(LegacyNames.RelayExe, LegacyNames.WindowedExe);
    public static readonly RelayExeNames New = new("mt-relay.exe", "mt-relay-mit-Fenster.exe");

    /// <summary>The family a path belongs to (by file name without extension, so the Linux binary counts as new); null for anything else, e.g. "dotnet".</summary>
    public static RelayExeNames? Of(string path)
    {
        var stem = Path.GetFileNameWithoutExtension(path);
        foreach (var family in new[] { Old, New })
            if (stem.Equals(Path.GetFileNameWithoutExtension(family.Main), StringComparison.OrdinalIgnoreCase)
                || stem.Equals(Path.GetFileNameWithoutExtension(family.Windowed), StringComparison.OrdinalIgnoreCase))
                return family;
        return null;
    }

    /// <summary>True when the file name of <paramref name="path"/> is the main or the windowed exe of this family, in whatever folder.</summary>
    public bool Names(string path) => FullPath(path) is { } full && Path.GetFileName(full) is var name
        && (name.Equals(Main, StringComparison.OrdinalIgnoreCase) || name.Equals(Windowed, StringComparison.OrdinalIgnoreCase));

    /// <summary>The full path, or null for an empty or unusable one (a shortcut can have no file target).</summary>
    public static string? FullPath(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
            return null;
        try
        {
            return Path.GetFullPath(path);
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException) { return null; }
    }

    /// <summary>The main and the windowed exe of this family in <paramref name="dir"/>.</summary>
    public (string Main, string Windowed) In(string dir) => (Path.Combine(dir, Main), Path.Combine(dir, Windowed));
}
